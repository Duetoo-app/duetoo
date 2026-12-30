import Foundation
import CoreGraphics
import DuetooCore

// Mid-create abort + busy-retry paths push past the soft 500-line file cap.
// swiftlint:disable file_length

/// Owns per-source virtual display + capture/encode pipelines (Spec 014).
/// Call from the main thread (AppDelegate / menu / capture callbacks hop to main).
final class DisplayPipelineHub { // swiftlint:disable:this type_body_length
    private struct Pipeline {
        var displayID: CGDirectDisplayID
        /// Virtual panel id (may differ from capture id for Mirror→main).
        var virtualDisplayID: CGDirectDisplayID
        var capture: ScreenCaptureManager
        var plan: DisplayPlan
        var generation: Int
        var refresher: VirtualDisplayRefresher?
    }

    private let virtualDisplayManager: VirtualDisplayManager
    private let makeCapture: (
        _ displayID: CGDirectDisplayID,
        _ generation: Int,
        _ plan: DisplayPlan,
        _ codec: StreamCodec
    ) -> ScreenCaptureManager
    private let codecForSource: (
        _ sourceId: DisplaySourceID,
        _ bindings: [SessionDisplayBinding]
    ) -> StreamCodec
    private let sendVideo: (_ data: Data, _ deviceIds: [Data]) -> Void
    private let onAlert: (_ message: String) -> Void

    private(set) var binder = SessionDisplayBinder()
    private var pipelines: [DisplaySourceID: Pipeline] = [:]
    /// In-flight `startCapture` Tasks not yet stored in `pipelines` (MatePad:
    /// release between `startCapture()` and pipeline insert must still
    /// invalidate generation).
    private var pendingStarts: [DisplaySourceID: ScreenCaptureManager] = [:]
    private var deviceNames: [Data: String] = [:]
    private var sessionGeneration = 0
    private var lastStarveRestartAt: [DisplaySourceID: Date] = [:]

    init(
        virtualDisplayManager: VirtualDisplayManager,
        makeCapture: @escaping (
            CGDirectDisplayID, Int, DisplayPlan, StreamCodec
        ) -> ScreenCaptureManager,
        codecForSource: @escaping (
            DisplaySourceID, [SessionDisplayBinding]
        ) -> StreamCodec = { _, _ in .avc },
        sendVideo: @escaping (Data, [Data]) -> Void,
        onAlert: @escaping (String) -> Void
    ) {
        self.virtualDisplayManager = virtualDisplayManager
        self.makeCapture = makeCapture
        self.codecForSource = codecForSource
        self.sendVideo = sendVideo
        self.onAlert = onAlert
    }

    var isActive: Bool { !pipelines.isEmpty }
    var extendCapReached: Bool {
        binder.extendCount >= DisplayModePolicy.maxExtendDisplays
    }

    func displayID(for deviceId: Data) -> CGDirectDisplayID? {
        guard let binding = binder.binding(for: deviceId) else { return nil }
        return pipelines[binding.sourceId]?.displayID
    }

    func sourceId(for deviceId: Data) -> DisplaySourceID? {
        binder.binding(for: deviceId)?.sourceId
    }

    func rememberDeviceName(_ name: String, for deviceId: Data) {
        deviceNames[deviceId] = name
    }

    func bindReady(
        deviceId: Data,
        mode: DisplayMode,
        plan: DisplayPlan,
        deviceName: String
    ) -> SessionDisplayBinder.BindResult {
        deviceNames[deviceId] = deviceName
        let result = binder.bind(
            deviceId: deviceId,
            mode: mode,
            plan: plan,
            canReceiveVideo: true
        )
        apply(effects: result.effects)
        if let reason = result.refusalReason {
            onAlert(reason)
        }
        return result
    }

    func setMode(
        deviceId: Data,
        to mode: DisplayMode,
        plan: DisplayPlan
    ) -> SessionDisplayBinder.ModeSwitchResult {
        let result = binder.setMode(deviceId: deviceId, to: mode, plan: plan)
        if result.accepted {
            apply(effects: result.effects)
        } else if let reason = result.refusalReason {
            onAlert(reason)
        }
        return result
    }

    func release(deviceId: Data) {
        let hex = deviceId.map { String(format: "%02x", $0) }.joined()
        DuetooLog.log(
            "DisplayPipelineHub.release device=\(hex) " +
            "remainingBindings=\(binder.readyReceiverCount) " +
            "pipelines=\(pipelines.count)"
        )
        ActiveDisplayCatalog.logInventory("pre-release-\(hex.prefix(8))")
        let result = binder.release(deviceId: deviceId)
        apply(effects: result.effects)
        deviceNames.removeValue(forKey: deviceId)
        // After a sibling leaves, re-resolve Mirror capture by identity
        // (main may have moved) and log Extend panel placement for Mostafa.
        revalidateRemainingCaptureTargets()
        _ = virtualDisplayManager.reconcileAfterReconfiguration()
        ActiveDisplayCatalog.logInventory("post-release-\(hex.prefix(8))")
    }

    /// Mirror must track `isMain` by identity after arrange; Extend placement
    /// is logged for diagnostics. Called after release and display reconfig.
    func revalidateRemainingCaptureTargets() {
        let snaps = ActiveDisplayCatalog.snapshots()
        let mainID = DisplayIdentityPolicy.mirrorCaptureDisplayID(snaps)
            .map { CGDirectDisplayID($0) }
        for (sourceId, pipeline) in pipelines {
            if sourceId.isMirrorSource, let mainID, pipeline.displayID != mainID {
                DuetooLog.log(
                    "Mirror capture drift \(sourceId.raw): " +
                    "stored=\(pipeline.displayID) mainNow=\(mainID) — restarting"
                )
                restartCapture(for: sourceId, reason: "main-identity-drift")
                continue
            }
            if !sourceId.isMirrorSource {
                let bounds = CGDisplayBounds(pipeline.virtualDisplayID)
                DuetooLog.log(
                    "Extend placement check \(sourceId.raw) " +
                    "virtual=\(pipeline.virtualDisplayID) " +
                    String(
                        format: "bounds=(%.0f,%.0f %.0fx%.0f)",
                        bounds.origin.x,
                        bounds.origin.y,
                        bounds.size.width,
                        bounds.size.height
                    )
                )
            }
        }
    }

    func stopAll() async {
        for pipeline in pipelines.values {
            pipeline.refresher?.stop()
        }
        let captures = pipelines.values.map(\.capture)
        pipelines.removeAll()
        binder = SessionDisplayBinder()
        for capture in captures {
            await capture.stopCapture()
        }
        await MainActor.run {
            virtualDisplayManager.removeAllDisplays()
        }
    }

    func requestKeyframe(for sourceId: DisplaySourceID) {
        pipelines[sourceId]?.capture.requestKeyFrame()
    }

    private func apply(effects: [SessionDisplayBinder.Effect]) {
        for effect in effects {
            switch effect {
            case .acquireSource(let sourceId, let plan):
                acquire(sourceId: sourceId, plan: plan)
            case .upgradeSource(let sourceId, let plan):
                upgrade(sourceId: sourceId, plan: plan)
            case .releaseSource(let sourceId):
                releaseSource(sourceId)
            case .requestKeyframe(let sourceId):
                requestKeyframe(for: sourceId)
            case .stopStreamingIfIdle, .notifyMode:
                break
            }
        }
    }

    private func acquire(
        sourceId: DisplaySourceID,
        plan: DisplayPlan,
        busyAttempts: Int = 0
    ) {
        if pipelines[sourceId] != nil {
            upgrade(sourceId: sourceId, plan: plan)
            return
        }
        guard isSourceBound(sourceId) else {
            DuetooLog.log(
                "Skip acquire \(sourceId.raw) — source no longer bound"
            )
            return
        }
        let name = displayName(for: sourceId)
        let created = virtualDisplayManager.createDisplayDetailed(
            key: sourceId.raw,
            name: name,
            width: plan.logicalWidth,
            height: plan.logicalHeight,
            scale: plan.scale
        )
        if created.status.shouldRetryAcquire {
            scheduleBusyAcquireRetry(
                sourceId: sourceId,
                plan: plan,
                name: name,
                busyAttempts: busyAttempts
            )
            return
        }
        guard let displayID = created.displayID else {
            let detail = created.failureReason ?? "unknown error"
            DuetooLog.log("Failed virtual display for \(name): \(detail)")
            onAlert("Failed to create virtual display for \(name): \(detail)")
            return
        }
        startPipelineIfStillOwned(
            sourceId: sourceId,
            plan: plan,
            name: name,
            displayID: displayID
        )
    }

    /// Busy create → retry when exclusive gate is idle (Round 8 B1).
    private func scheduleBusyAcquireRetry(
        sourceId: DisplaySourceID,
        plan: DisplayPlan,
        name: String,
        busyAttempts: Int
    ) {
        _ = DisplayPipelineBusyRetry.enqueue(
            sourceStillBound: isSourceBound(sourceId),
            afterBusyAttempts: busyAttempts,
            handlers: DisplayPipelineBusyRetry.Handlers(
                scheduleWhenIdle: { [weak self] work in
                    DuetooLog.log(
                        "Virtual display create busy for \(name) — " +
                        "retry when gate idle"
                    )
                    self?.virtualDisplayManager.whenCreateIdle(work)
                },
                onRetry: { [weak self] in
                    self?.acquire(
                        sourceId: sourceId,
                        plan: plan,
                        busyAttempts: busyAttempts + 1
                    )
                },
                onGiveUp: { [weak self] in
                    DuetooLog.log(
                        "Virtual display still busy for \(name) — giving up"
                    )
                    self?.onAlert(
                        "Failed to create virtual display for \(name): still busy"
                    )
                },
                onSkipUnbound: {
                    DuetooLog.log(
                        "Skip busy-retry \(name) — source no longer bound"
                    )
                }
            )
        )
    }

    private func isSourceBound(_ sourceId: DisplaySourceID) -> Bool {
        DisplayPipelineAcquirePolicy.shouldAcquire(
            sourceStillBound: binder.allBindings().contains {
                $0.sourceId == sourceId
            }
        )
    }

    private func startPipelineIfStillOwned(
        sourceId: DisplaySourceID,
        plan: DisplayPlan,
        name: String,
        displayID: CGDirectDisplayID
    ) {
        guard isSourceReadyForCapture(
            sourceId: sourceId,
            displayID: displayID,
            name: name
        ) else {
            return
        }
        ActiveDisplayCatalog.logInventory("acquire-\(sourceId.raw)")
        if !sourceId.isMirrorSource {
            restoreSavedPlacementIfNeeded(
                sourceId: sourceId,
                displayID: displayID,
                plan: plan
            )
        }
        let captureID = sourceId.isMirrorSource
            ? ActiveDisplayCatalog.mirrorCaptureID()
            : displayID
        DuetooLog.log(
            "Capture target \(sourceId.raw) virtual=\(displayID) " +
            "capture=\(captureID) " +
            "(mirrorUsesMain=\(sourceId.isMirrorSource))"
        )
        startPipeline(
            sourceId: sourceId,
            displayID: captureID,
            virtualDisplayID: displayID,
            plan: plan,
            bounceSiblings: true
        )
    }

    /// Restores the user's last dragged arrangement position for an Extend device.
    /// Falls back silently to the default placement if no position is saved.
    private func restoreSavedPlacementIfNeeded(
        sourceId: DisplaySourceID,
        displayID: CGDirectDisplayID,
        plan: DisplayPlan
    ) {
        guard let deviceId = binder.allBindings()
            .first(where: { $0.sourceId == sourceId })?.deviceId,
              let saved = SavedDisplayPlacementStore.load(for: deviceId)
        else { return }
        let anchors = ActiveDisplayCatalog.snapshots()
            .filter { $0.role != .duetooVirtual }
            .map {
                DisplayArrangementGeometry.Anchor(
                    id: $0.id,
                    rect: DisplayArrangementGeometry.Rect(
                        x: Double($0.originX),
                        y: Double($0.originY),
                        width: Double($0.widthPoints),
                        height: Double($0.heightPoints)
                    )
                )
            }
        guard !anchors.isEmpty else { return }
        let bounds = CGDisplayBounds(displayID)
        let movingWidth = bounds.size.width > 0 ? Double(bounds.size.width) : Double(plan.logicalWidth)
        let movingHeight = bounds.size.height > 0 ? Double(bounds.size.height) : Double(plan.logicalHeight)
        guard let origin = DisplayArrangementGeometry.preferredOrigin(
            for: saved,
            movingSize: DisplayArrangementGeometry.Size(width: movingWidth, height: movingHeight),
            anchors: anchors
        ) else { return }
        let dx = abs(Double(origin.x) - Double(bounds.origin.x))
        let dy = abs(Double(origin.y) - Double(bounds.origin.y))
        guard dx >= 1 || dy >= 1 else { return }
        let moved = virtualDisplayManager.moveDisplay(
            displayID: displayID,
            originX: origin.x,
            originY: origin.y
        )
        DuetooLog.log(
            "Restored saved placement \(sourceId.raw) id=\(displayID) " +
            "edge=\(saved.edge.rawValue) anchor=\(saved.anchorDisplayId) " +
            "origin=(\(origin.x),\(origin.y)) ok=\(moved)"
        )
    }

    /// Device still bound + virtual still owned (Bean Round 7 mid-create disconnect).
    private func isSourceReadyForCapture(
        sourceId: DisplaySourceID,
        displayID: CGDirectDisplayID,
        name: String
    ) -> Bool {
        let stillBound = binder.allBindings().contains {
            $0.sourceId == sourceId
        }
        let stillOwned = virtualDisplayManager.displayID(for: sourceId.raw)
            .map { UInt32($0) }
        guard DisplayPipelineAcquirePolicy.shouldBindCapture(
            sourceStillBound: stillBound,
            createdDisplayID: UInt32(displayID),
            stillOwnedDisplayID: stillOwned
        ) else {
            DuetooLog.log(
                "Abort capture for \(name): virtual id=\(displayID) " +
                "bound=\(stillBound) owned=\(stillOwned as Any) " +
                "(released mid-create)"
            )
            if stillOwned != nil {
                virtualDisplayManager.removeDisplay(key: sourceId.raw)
            }
            return false
        }
        return true
    }

    private func displayName(for sourceId: DisplaySourceID) -> String {
        if sourceId.isPrimaryMirror || sourceId.isMirrorSource {
            if sourceId.isPrimaryMirror {
                return DisplayModePolicy.primaryDisplayName
            }
            let deviceId = binder.allBindings()
                .first { $0.sourceId == sourceId }?.deviceId
            let deviceName = deviceId.flatMap { deviceNames[$0] } ?? "Device"
            return "Duetoo Mirror (\(deviceName))"
        }
        let deviceId = binder.allBindings()
            .first { $0.sourceId == sourceId }?.deviceId
        let deviceName = deviceId.flatMap { deviceNames[$0] } ?? "Device"
        return DisplayModePolicy.extendDisplayName(deviceName: deviceName)
    }

    private func startPipeline(
        sourceId: DisplaySourceID,
        displayID: CGDirectDisplayID,
        virtualDisplayID: CGDirectDisplayID,
        plan: DisplayPlan,
        bounceSiblings: Bool
    ) {
        sessionGeneration += 1
        let generation = sessionGeneration
        let codec = codecForSource(sourceId, binder.allBindings())
        let capture = makeCapture(displayID, generation, plan, codec)
        let routeSource = sourceId
        let needsRefresh = VirtualDisplayRefreshPolicy.needsArtificialRefresh(
            sourceIsMirror: sourceId.isMirrorSource
        )
        capture.onVideoFrame = { [weak self] data in
            DispatchQueue.main.async {
                self?.fanOut(data: data, sourceId: routeSource)
            }
        }
        if needsRefresh {
            capture.enableStarveWatchdog()
            capture.onCaptureStarved = { [weak self] in
                DispatchQueue.main.async {
                    self?.restartCapture(for: routeSource, reason: "starved")
                }
            }
        }
        // Re-check after gate/deferred release may have run (Mostafa 0.8s disconnect).
        guard isSourceReadyForCapture(
            sourceId: sourceId,
            displayID: virtualDisplayID,
            name: sourceId.raw
        ) else {
            return
        }
        bindCaptureOrAbort(
            BindCaptureRequest(
                sourceId: sourceId,
                displayID: displayID,
                virtualDisplayID: virtualDisplayID,
                plan: plan,
                generation: generation,
                capture: capture,
                needsRefresh: needsRefresh,
                bounceSiblings: bounceSiblings
            )
        )
    }

    private struct BindCaptureRequest {
        let sourceId: DisplaySourceID
        let displayID: CGDirectDisplayID
        let virtualDisplayID: CGDirectDisplayID
        let plan: DisplayPlan
        let generation: Int
        let capture: ScreenCaptureManager
        let needsRefresh: Bool
        let bounceSiblings: Bool
    }

    private func bindCaptureOrAbort(_ request: BindCaptureRequest) {
        pendingStarts[request.sourceId] = request.capture
        do {
            try request.capture.startCapture()
            // Back-key / force-stop can land between bind and first encode.
            guard isSourceReadyForCapture(
                sourceId: request.sourceId,
                displayID: request.virtualDisplayID,
                name: request.sourceId.raw
            ) else {
                if pendingStarts[request.sourceId] === request.capture {
                    pendingStarts.removeValue(forKey: request.sourceId)
                }
                request.capture.invalidatePendingStart()
                Task { await request.capture.stopCapture() }
                return
            }
            var refresher: VirtualDisplayRefresher?
            if request.needsRefresh {
                let panelRefresher = VirtualDisplayRefresher(
                    displayID: request.virtualDisplayID
                )
                panelRefresher.start()
                refresher = panelRefresher
            }
            pipelines[request.sourceId] = Pipeline(
                displayID: request.displayID,
                virtualDisplayID: request.virtualDisplayID,
                capture: request.capture,
                plan: request.plan,
                generation: request.generation,
                refresher: refresher
            )
            if pendingStarts[request.sourceId] === request.capture {
                pendingStarts.removeValue(forKey: request.sourceId)
            }
            DuetooLog.log(
                "Pipeline acquired \(request.sourceId.raw) " +
                "\(request.plan.pixelWidth)x\(request.plan.pixelHeight) " +
                "display=\(request.displayID)"
            )
            if request.bounceSiblings {
                restartSiblingCaptures(except: request.sourceId)
            }
        } catch {
            if pendingStarts[request.sourceId] === request.capture {
                pendingStarts.removeValue(forKey: request.sourceId)
            }
            virtualDisplayManager.removeDisplay(key: request.sourceId.raw)
            onAlert("Failed to start capture: \(error)")
        }
    }

    private func restartCapture(for sourceId: DisplaySourceID, reason: String) {
        guard let pipeline = pipelines[sourceId] else { return }
        if reason == "starved" {
            let last = lastStarveRestartAt[sourceId] ?? .distantPast
            let gap = Date().timeIntervalSince(last)
            if gap < VirtualDisplayRefreshPolicy.restartCooldownSeconds {
                return
            }
            lastStarveRestartAt[sourceId] = Date()
        }
        let displayID = pipeline.displayID
        let virtualID = pipeline.virtualDisplayID
        let plan = pipeline.plan
        let old = pipeline.capture
        pipeline.refresher?.stop()
        pipelines.removeValue(forKey: sourceId)
        DuetooLog.log(
            "Restarting capture \(sourceId.raw) reason=\(reason) " +
            "display=\(displayID)"
        )
        Task {
            await old.stopCapture()
            await MainActor.run {
                guard self.binder.allBindings().contains(where: {
                    $0.sourceId == sourceId
                }) else { return }
                guard self.pipelines[sourceId] == nil else { return }
                self.startPipeline(
                    sourceId: sourceId,
                    displayID: displayID,
                    virtualDisplayID: virtualID,
                    plan: plan,
                    bounceSiblings: false
                )
            }
        }
    }

    private func restartSiblingCaptures(except sourceId: DisplaySourceID) {
        let siblings = pipelines.filter { $0.key != sourceId }
        guard !siblings.isEmpty else { return }
        for (id, pipeline) in siblings {
            let displayID = pipeline.displayID
            let virtualID = pipeline.virtualDisplayID
            let plan = pipeline.plan
            let old = pipeline.capture
            pipeline.refresher?.stop()
            pipelines.removeValue(forKey: id)
            DuetooLog.log(
                "Restarting sibling capture \(id.raw) display=\(displayID)"
            )
            Task {
                await old.stopCapture()
                await MainActor.run {
                    guard self.binder.allBindings().contains(where: {
                        $0.sourceId == id
                    }) else { return }
                    guard self.pipelines[id] == nil else { return }
                    self.startPipeline(
                        sourceId: id,
                        displayID: displayID,
                        virtualDisplayID: virtualID,
                        plan: plan,
                        bounceSiblings: false
                    )
                }
            }
        }
    }

    private func upgrade(sourceId: DisplaySourceID, plan: DisplayPlan) {
        guard let existing = pipelines[sourceId] else {
            acquire(sourceId: sourceId, plan: plan)
            return
        }
        guard MultiClientDisplayPolicy.shouldUpgrade(from: existing.plan, to: plan) else {
            existing.capture.requestKeyFrame()
            return
        }
        let capture = existing.capture
        existing.refresher?.stop()
        pipelines.removeValue(forKey: sourceId)
        Task {
            await capture.stopCapture()
            await MainActor.run {
                self.virtualDisplayManager.removeDisplay(key: sourceId.raw)
                self.acquire(sourceId: sourceId, plan: plan)
            }
        }
    }

    private func releaseSource(_ sourceId: DisplaySourceID) {
        // Pending start first — may not be in pipelines yet (MatePad race).
        if let pending = pendingStarts.removeValue(forKey: sourceId) {
            pending.invalidatePendingStart()
            Task { await pending.stopCapture() }
        }
        if let pipeline = pipelines.removeValue(forKey: sourceId) {
            pipeline.refresher?.stop()
            let capture = pipeline.capture
            // Invalidate generation synchronously so in-flight setupAndStart
            // cannot bind/encode after release (MatePad Round 8).
            capture.invalidatePendingStart()
            Task {
                await capture.stopCapture()
            }
        }
        // Always drop the virtual — mid-create release previously no-oped when
        // pipelines[] was empty, then create still started capture (Bean R7).
        virtualDisplayManager.removeDisplay(key: sourceId.raw)
        DuetooLog.log("Pipeline released \(sourceId.raw)")
    }

    private func fanOut(data: Data, sourceId: DisplaySourceID) {
        // Drop frames if the device unbound between bind and encode (Back-key).
        guard binder.allBindings().contains(where: { $0.sourceId == sourceId })
        else {
            return
        }
        let ids = VideoRoutePlan.sessionDeviceIds(
            for: sourceId,
            bindings: binder.allBindings()
        )
        guard !ids.isEmpty else { return }
        sendVideo(data, ids)
    }
}
