import Cocoa
import DuetooCore

/// Spec 013 capture wiring kept out of the main AppDelegate body for
/// SwiftLint type/function length gates.
extension AppDelegate {
    func makeScreenCapture(
        displayID: CGDirectDisplayID,
        generation: Int
    ) -> ScreenCaptureManager {
        let capture = ScreenCaptureManager(
            displayID: displayID,
            profileLevel: chosenProfile.videoToolboxLevel,
            frameRate: CaptureQueueConfig.targetFrameRate,
            latencyProbeEnabled: latencyProbeEnabled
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
            guard let self, self.isStreaming else { return }
            self.screenCaptureManager?.revalidateDisplayBind()
        }
    }
}
