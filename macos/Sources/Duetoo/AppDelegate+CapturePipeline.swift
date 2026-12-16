import Cocoa
import DuetooCore

/// Spec 013 capture wiring kept out of the main AppDelegate body for
/// SwiftLint type/function length gates.
extension AppDelegate {
    func makeScreenCapture(
        displayID: CGDirectDisplayID,
        generation: Int,
        plan: DisplayPlan,
        codec: StreamCodec
    ) -> ScreenCaptureManager {
        let link = preferredLinkKind()
        let fps = qualityPreset.fps
        let bps = BitratePlan.targetBps(
            pixelWidth: plan.pixelWidth,
            pixelHeight: plan.pixelHeight,
            fps: fps,
            preset: qualityPreset,
            link: link,
            codec: codec
        )
        let abr = AbrController.make(
            pixelWidth: plan.pixelWidth,
            pixelHeight: plan.pixelHeight,
            fps: fps,
            preset: qualityPreset,
            link: link,
            codec: codec
        )
        DuetooLog.log(
            "Capture encode plan=\(plan.pixelWidth)x\(plan.pixelHeight) " +
            "preset=\(qualityPreset.rawValue) link=\(link) " +
            "codec=\(codec) bps=\(bps) fps=\(fps)"
        )
        let capture = ScreenCaptureManager(
            displayID: displayID,
            profileLevel: chosenProfile.videoToolboxLevel,
            frameRate: fps,
            latencyProbeEnabled: latencyProbeEnabled,
            capturePixelWidth: plan.pixelWidth,
            capturePixelHeight: plan.pixelHeight,
            averageBitRate: bps,
            streamCodec: codec,
            abr: abr
        )
        let onFail: (Error) -> Void = { [weak self] _ in
            Task { @MainActor in self?.handleCaptureFailure(generation: generation) }
        }
        capture.onCaptureFailed = onFail
        capture.onStreamStoppedWithError = onFail
        capture.onDisplayBindInvalid = { [weak self] in
            Task { @MainActor in
                self?.handleHotPlugBindInvalid(generation: generation)
            }
        }
        capture.onLatencySnapshot = { snap in
            Self.logLatencySnapshot(snap)
        }
        return capture
    }

    /// Prefer USB when any connected client is on cable; else Wi‑Fi.
    func preferredLinkKind() -> LinkKind {
        let rows = networkServer?.deviceRows() ?? []
        for row in rows {
            if row.status == .connected, row.transport == .usbCable {
                return .usb
            }
        }
        return .wifi
    }

    static func logLatencySnapshot(_ snap: [LatencyStage: LatencyStageStats]) {
        guard let c2e = snap[.captureToEncode],
              let e2s = snap[.encodeToSend] else { return }
        DuetooLog.log(
            "latencyProbe capture→encode p50=\(Int(c2e.p50))ms " +
            "p95=\(Int(c2e.p95))ms encode→send p50=\(Int(e2s.p50))ms " +
            "p95=\(Int(e2s.p95))ms"
        )
    }

    @MainActor
    func handleCaptureFailure(generation: Int) {
        guard generation == sessionGeneration else { return }
        routeLifecycle(.stopRequested)
    }

    @MainActor
    func handleHotPlugBindInvalid(generation: Int) {
        guard generation == sessionGeneration, isStreaming else { return }
        routeLifecycle(.stopRequested)
        HostSupport.showHotPlugStopAlert()
    }

    @objc func toggleLatencyProbe() {
        latencyProbeEnabled.toggle()
        UserDefaults.standard.set(
            latencyProbeEnabled,
            forKey: CaptureQueueConfig.latencyProbeUserDefaultsKey
        )
        updateMenu()
        DuetooLog.log(
            "latencyProbe \(latencyProbeEnabled ? "enabled" : "disabled") " +
            "(applies on next Start Streaming)"
        )
    }

    func observeDisplayConfigurationChanges() {
        screenParamsObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleDisplayConfigurationChange() }
        }
    }

    func handleDisplayConfigurationChange() {
        let now = Date()
        switch displayReconcileDebouncer.onEvent(
            now: now,
            isStreaming: isStreaming
        ) {
        case .ignore:
            return
        case .runNow:
            displayReconcileTrailingWork?.cancel()
            displayReconcileTrailingWork = nil
            runDisplayReconcile(at: now)
        case .scheduleTrailing(let fireAt):
            displayReconcileTrailingWork?.cancel()
            let delay = max(0, fireAt.timeIntervalSince(now))
            let work = DispatchWorkItem { [weak self] in
                self?.fireTrailingDisplayReconcile()
            }
            displayReconcileTrailingWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func fireTrailingDisplayReconcile() {
        let now = Date()
        guard displayReconcileDebouncer.onTimer(
            now: now,
            isStreaming: isStreaming
        ) else { return }
        runDisplayReconcile(at: now)
    }

    private func runDisplayReconcile(at now: Date) {
        displayReconcileDebouncer.markCompleted(at: now)
        let issues = virtualDisplayManager?
            .reconcileAfterReconfiguration() ?? []
        if !issues.isEmpty {
            DuetooLog.log(
                "Display reconfiguration: issues=\(issues.count) " +
                "streaming=\(isStreaming)"
            )
        }
        screenCaptureManager?.revalidateDisplayBind()
        pipelineHub?.revalidateRemainingCaptureTargets()
        updateMenu()
    }
}
