import Foundation
import CoreGraphics
import DuetooCore

/// Owns per-source virtual display + capture/encode pipelines (Spec 014).
/// Call from the main thread (AppDelegate / menu / capture callbacks hop to main).
final class DisplayPipelineHub {
    private struct Pipeline {
        var displayID: CGDirectDisplayID
        var capture: ScreenCaptureManager
        var plan: DisplayPlan
        var generation: Int
    }

    private let virtualDisplayManager: VirtualDisplayManager
    private let makeCapture: (
        _ displayID: CGDirectDisplayID,
        _ generation: Int
    ) -> ScreenCaptureManager
    private let sendVideo: (_ data: Data, _ deviceIds: [Data]) -> Void
    private let onAlert: (_ message: String) -> Void

    private(set) var binder = SessionDisplayBinder()
    private var pipelines: [DisplaySourceID: Pipeline] = [:]
    private var deviceNames: [Data: String] = [:]
    private var sessionGeneration = 0

    init(
        virtualDisplayManager: VirtualDisplayManager,
        makeCapture: @escaping (CGDirectDisplayID, Int) -> ScreenCaptureManager,
        sendVideo: @escaping (Data, [Data]) -> Void,
        onAlert: @escaping (String) -> Void
    ) {
        self.virtualDisplayManager = virtualDisplayManager
        self.makeCapture = makeCapture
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
        let result = binder.release(deviceId: deviceId)
        apply(effects: result.effects)
        deviceNames.removeValue(forKey: deviceId)
    }

    func stopAll() async {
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
        // Mirror: capture + touch the built-in desktop (virtual panel stays for
        // Displays list / covering plan only). Capturing two CGVirtualDisplays
        // with ScreenCaptureKit starves Complete frames on the older stream.
        // Extend: capture the virtual panel itself.
        let captureID = sourceId.isPrimaryMirror
            ? CGMainDisplayID()
            : displayID
        DuetooLog.log(
            "Capture target \(sourceId.raw) virtual=\(displayID) " +
            "capture=\(captureID)"
        )
        startPipeline(
            sourceId: sourceId,
            displayID: captureID,
            plan: plan,
            bounceSiblings: true
        )
    }

    private func displayName(for sourceId: DisplaySourceID) -> String {
        if sourceId.isPrimaryMirror {
            return DisplayModePolicy.primaryDisplayName
        }
        let deviceId = binder.allBindings()
            .first { $0.sourceId == sourceId }?.deviceId
        let deviceName = deviceId.flatMap { deviceNames[$0] } ?? "Device"
        return DisplayModePolicy.extendDisplayName(deviceName: deviceName)
    }

    private func startPipeline(
        sourceId: DisplaySourceID,
        displayID: CGDirectDisplayID,
        plan: DisplayPlan,
        bounceSiblings: Bool
    ) {
        sessionGeneration += 1
        let generation = sessionGeneration
        let capture = makeCapture(displayID, generation)
        let routeSource = sourceId
        capture.onVideoFrame = { [weak self] data in
            DispatchQueue.main.async {
                self?.fanOut(data: data, sourceId: routeSource)
            }
        }
        do {
            try capture.startCapture()
            pipelines[sourceId] = Pipeline(
                displayID: displayID,
                capture: capture,
                plan: plan,
                generation: generation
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

    private func restartSiblingCaptures(except sourceId: DisplaySourceID) {
        let siblings = pipelines.filter { $0.key != sourceId }
        guard !siblings.isEmpty else { return }
        for (id, pipeline) in siblings {
            let displayID = pipeline.displayID
            let plan = pipeline.plan
            let old = pipeline.capture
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
