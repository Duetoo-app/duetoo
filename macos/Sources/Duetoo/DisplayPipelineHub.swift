import Foundation
import CoreGraphics
import DuetooCore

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
        virtualDisplayManager.removeAllDisplays()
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

    private func acquire(sourceId: DisplaySourceID, plan: DisplayPlan) {
        if pipelines[sourceId] != nil {
            upgrade(sourceId: sourceId, plan: plan)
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
        guard let displayID = created.displayID else {
            let detail = created.failureReason ?? "unknown error"
            DuetooLog.log("Failed virtual display for \(name): \(detail)")
            onAlert("Failed to create virtual display for \(name): \(detail)")
            return
        }
        // Create settles on the main RunLoop — release can defer-remove the
        // panel before we get here; never start a pipeline on a gone virtual.
        let stillOwned = virtualDisplayManager.displayID(for: sourceId.raw)
            .map { UInt32($0) }
        guard DisplayPipelineAcquirePolicy.shouldStartPipeline(
            createdDisplayID: UInt32(displayID),
            stillOwnedDisplayID: stillOwned
        ) else {
            DuetooLog.log(
                "Abort pipeline for \(name): virtual id=\(displayID) " +
                "no longer owned after create (released mid-settle)"
            )
            return
        }
        // Mirror: capture the main workspace display (may be HDMI when it is
        // main — Spec 013 interaction). Virtual panel stays for Displays list.
        // Extend: capture the Duetoo virtual panel (vendor 0x544F).
        ActiveDisplayCatalog.logInventory("acquire-\(sourceId.raw)")
        // Spec 016 Phase D: per-session Mirror also captures main workspace.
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
        do {
            try capture.startCapture()
            var refresher: VirtualDisplayRefresher?
            if needsRefresh {
                let panelRefresher = VirtualDisplayRefresher(
                    displayID: virtualDisplayID
                )
                panelRefresher.start()
                refresher = panelRefresher
            }
            pipelines[sourceId] = Pipeline(
                displayID: displayID,
                virtualDisplayID: virtualDisplayID,
                capture: capture,
                plan: plan,
                generation: generation,
                refresher: refresher
            )
            DuetooLog.log(
                "Pipeline acquired \(sourceId.raw) " +
                "\(plan.pixelWidth)x\(plan.pixelHeight) display=\(displayID)"
            )
            if bounceSiblings {
                // A new SCStream often starves existing virtual-display streams
                // of Complete frames — bounce siblings so Mirror keeps encoding.
                restartSiblingCaptures(except: sourceId)
            }
        } catch {
            virtualDisplayManager.removeDisplay(key: sourceId.raw)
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
        guard let pipeline = pipelines.removeValue(forKey: sourceId) else { return }
        pipeline.refresher?.stop()
        let capture = pipeline.capture
        Task {
            await capture.stopCapture()
        }
        virtualDisplayManager.removeDisplay(key: sourceId.raw)
        DuetooLog.log("Pipeline released \(sourceId.raw)")
    }

    private func fanOut(data: Data, sourceId: DisplaySourceID) {
        let ids = VideoRoutePlan.sessionDeviceIds(
            for: sourceId,
            bindings: binder.allBindings()
        )
        guard !ids.isEmpty else { return }
        sendVideo(data, ids)
    }
}
