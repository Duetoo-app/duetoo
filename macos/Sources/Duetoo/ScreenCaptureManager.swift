import Foundation
import ScreenCaptureKit
import CoreMedia
import CoreVideo
import DuetooCore

/// Screen capture with a serialized start/stop generation so a stop that
/// arrives while start is in flight always wins and clears `stream`.
///
/// Spec 013: sample handling and encode run on a dedicated queue (never
/// main), `queueDepth` comes from `CaptureQueueConfig`, and a pure
/// `CaptureBackpressure` policy keeps at most one encode in flight.
final class ScreenCaptureManager: NSObject, @unchecked Sendable {
    private let displayID: CGDirectDisplayID
    private var stream: SCStream?
    private var videoEncoder: VideoEncoder?
    private var decision = CaptureStartDecision()
    private let state = NSLock()

    /// Dedicated capture→encode owner queue (Decision 2). Never main.
    let sampleHandlerQueue: DispatchQueue

    private var backpressure = CaptureBackpressure()
    private var pendingSample: CMSampleBuffer?
    private var captureInterval: LatencyIntervalToken?
    private var probe: LatencyProbe
    private var framesEncoded: Int = 0

    var onVideoFrame: ((Data) -> Void)?
    var onCaptureFailed: ((Error) -> Void)?
    var onStreamStoppedWithError: ((Error) -> Void)?
    /// Fired on the main queue when hot-plug invalidates the virtual bind.
    var onDisplayBindInvalid: (() -> Void)?
    /// Optional sink for periodic probe snapshots (debug / QA).
    var onLatencySnapshot: (([LatencyStage: LatencyStageStats]) -> Void)?

    init(
        displayID: CGDirectDisplayID,
        profileLevel: CFString,
        frameRate: Int,
        latencyProbeEnabled: Bool = false
    ) {
        self.displayID = displayID
        self.sampleHandlerQueue = DispatchQueue(
            label: CaptureQueueConfig.sampleHandlerQueueLabel,
            qos: .userInteractive
        )
        self.probe = LatencyProbe(enabled: latencyProbeEnabled)
        super.init()
        let encoder = VideoEncoder(ownerQueue: sampleHandlerQueue)
        encoder.profileLevel = profileLevel
        encoder.expectedFrameRate = frameRate
        self.videoEncoder = encoder
    }

    /// Current ScreenCaptureKit queue depth (Decision 3).
    static var configuredQueueDepth: Int { CaptureQueueConfig.queueDepth }

    func startCapture() throws {
        state.lock()
        let generation = decision.beginStart()
        state.unlock()
        Task {
            do {
                try await setupAndStartCapture(generation: generation)
            } catch {
                print("Failed to start capture: \(error)")
                onCaptureFailed?(error)
            }
        }
    }

    private func setupAndStartCapture(generation: Int) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )
        let availableIDs = content.displays.map(\.displayID)
        let bind = DisplayBindPolicy.bind(
            expectedVirtualID: displayID,
            availableDisplayIDs: availableIDs
        )
        guard bind == .accept,
              let display = content.displays.first(where: {
                  $0.displayID == displayID
              }) else {
            throw CaptureError.displayNotFound
        }
        print("Found display: \(display.width)x\(display.height) id=\(displayID)")

        let config = SCStreamConfiguration()
        config.width = display.width
        config.height = display.height
        config.minimumFrameInterval = CMTime(
            value: 1,
            timescale: CMTimeScale(CaptureQueueConfig.targetFrameRate)
        )
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.showsCursor = true
        // Spec 013 Decision 3: bound capture-side buffering (~33 ms @ 60 Hz).
        config.queueDepth = CaptureQueueConfig.queueDepth

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(
            self,
            type: .screen,
            sampleHandlerQueue: sampleHandlerQueue
        )
        try await stream.startCapture()

        // Check-and-assign must be one locked section (Bean Round 2 AC-5).
        state.lock()
        let abandon = !decision.shouldPublish(generation: generation)
        if !abandon {
            self.stream = stream
        }
        state.unlock()
        if abandon {
            do {
                try await stream.stopCapture()
            } catch {
                DuetooLog.log("Error stopping in-flight capture: \(error)")
            }
            return
        }
        print("Screen capture started (queueDepth=\(CaptureQueueConfig.queueDepth))")
    }

    func requestKeyFrame() {
        videoEncoder?.requestKeyFrame()
    }

    func stopCapture() async {
        state.lock()
        decision.requestStop()
        let active = stream
        state.unlock()
        do {
            try await active?.stopCapture()
            DuetooLog.log("Screen capture stopped")
        } catch {
            DuetooLog.log("Error stopping capture: \(error)")
        }
        // Always clear, even when stopCapture throws.
        state.lock()
        stream = nil
        state.unlock()
        sampleHandlerQueue.async { [weak self] in
            self?.pendingSample = nil
            self?.backpressure = CaptureBackpressure()
            self?.captureInterval = nil
        }
    }

    /// Re-validate that the virtual display is still shareable (Decision 6).
    func revalidateDisplayBind() {
        Task { [weak self] in
            guard let self else { return }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(
                    false,
                    onScreenWindowsOnly: true
                )
                let ids = content.displays.map(\.displayID)
                let outcome = DisplayBindPolicy.onHotPlug(
                    expectedVirtualID: self.displayID,
                    availableDisplayIDs: ids
                )
                if outcome == .stopStreaming {
                    DuetooLog.log(
                        "Hot-plug: virtual display \(self.displayID) missing — stopping"
                    )
                    DispatchQueue.main.async { [weak self] in
                        self?.onDisplayBindInvalid?()
                    }
                }
            } catch {
                DuetooLog.log("Hot-plug revalidate failed: \(error)")
                DispatchQueue.main.async { [weak self] in
                    self?.onDisplayBindInvalid?()
                }
            }
        }
    }

    /// Probe snapshot for debug logging (no-op when probe disabled).
    func latencySnapshot() -> [LatencyStage: LatencyStageStats] {
        var result: [LatencyStage: LatencyStageStats] = [:]
        sampleHandlerQueue.sync {
            result = probe.snapshot()
        }
        return result
    }

    enum CaptureError: Error {
        case displayNotFound
        case captureSetupFailed
    }

    // MARK: - Encode pipeline (capture queue only)

    private func handleSample(_ sampleBuffer: CMSampleBuffer) {
        let decision = backpressure.onSampleArrived()
        switch decision {
        case .encodeNow:
            startEncode(sampleBuffer)
        case .keepAsPending:
            pendingSample = sampleBuffer
        case .encodePending, .idle:
            break
        }
    }

    private func startEncode(_ sampleBuffer: CMSampleBuffer) {
        captureInterval = probe.beginInterval(stage: .captureToEncode)
        videoEncoder?.encode(sampleBuffer: sampleBuffer) { [weak self] data in
            self?.sampleHandlerQueue.async {
                self?.handleEncoded(data)
            }
        }
    }

    private func handleEncoded(_ data: Data) {
        if let token = captureInterval {
            probe.endInterval(token)
            captureInterval = nil
        }
        framesEncoded += 1
        if probe.isEnabled, framesEncoded % 300 == 0 {
            let snap = probe.snapshot()
            onLatencySnapshot?(snap)
        }

        let sendToken = probe.beginInterval(stage: .encodeToSend)
        onVideoFrame?(data)
        probe.endInterval(sendToken)

        switch backpressure.onEncodeFinished() {
        case .encodePending:
            if let pending = pendingSample {
                pendingSample = nil
                startEncode(pending)
            }
        case .idle, .encodeNow, .keepAsPending:
            break
        }
    }
}

extension ScreenCaptureManager: SCStreamOutput {
    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen else { return }
        handleSample(sampleBuffer)
    }
}

extension ScreenCaptureManager: SCStreamDelegate {
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        print("Stream stopped with error: \(error)")
        onStreamStoppedWithError?(error)
    }
}
