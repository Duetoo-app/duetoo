import Foundation
import ScreenCaptureKit
import CoreMedia
import CoreVideo
import DuetooCore

// Generation abort checkpoints + encode path exceed the soft 500-line cap.
// swiftlint:disable file_length

/// Screen capture with a serialized start/stop generation so a stop that
/// arrives while start is in flight always wins and clears `stream`.
///
/// Spec 013: sample handling and encode run on a dedicated queue (never
/// main), `queueDepth` comes from `CaptureQueueConfig`, and a pure
/// `CaptureBackpressure` policy keeps at most one encode in flight.
final class ScreenCaptureManager: NSObject, @unchecked Sendable { // swiftlint:disable:this type_body_length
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
    /// Spec 016 — capture output size (plan pixels). Nil = display native.
    private let capturePixelWidth: Int?
    private let capturePixelHeight: Int?
    private var abr: AbrController?
    private var lastAbrTickNs: UInt64 = 0

    var onVideoFrame: ((Data) -> Void)?
    var onCaptureFailed: ((Error) -> Void)?
    var onStreamStoppedWithError: ((Error) -> Void)?
    /// Fired on the main queue when hot-plug invalidates the virtual bind.
    var onDisplayBindInvalid: (() -> Void)?
    /// Optional sink for periodic probe snapshots (debug / QA).
    var onLatencySnapshot: (([LatencyStage: LatencyStageStats]) -> Void)?
    /// Fired when no image-bearing SC sample arrives for the starve threshold.
    var onCaptureStarved: (() -> Void)?

    private var lastImageAt: Date = .distantPast
    private var starveTimer: DispatchSourceTimer?
    private var starveArmed = false

    init(
        displayID: CGDirectDisplayID,
        profileLevel: CFString,
        frameRate: Int,
        latencyProbeEnabled: Bool = false,
        capturePixelWidth: Int? = nil,
        capturePixelHeight: Int? = nil,
        averageBitRate: Int = 10_000_000,
        streamCodec: StreamCodec = .avc,
        abr: AbrController? = nil
    ) {
        self.displayID = displayID
        self.capturePixelWidth = capturePixelWidth
        self.capturePixelHeight = capturePixelHeight
        self.abr = abr
        self.sampleHandlerQueue = DispatchQueue(
            label: CaptureQueueConfig.sampleHandlerQueueLabel,
            qos: .userInteractive
        )
        self.probe = LatencyProbe(enabled: latencyProbeEnabled)
        super.init()
        let encoder = VideoEncoder(ownerQueue: sampleHandlerQueue)
        encoder.profileLevel = profileLevel
        encoder.expectedFrameRate = frameRate
        encoder.averageBitRate = averageBitRate
        encoder.streamCodec = streamCodec
        self.videoEncoder = encoder
    }

    /// Spec 016 Phase B — notify ABR of send/backpressure stress.
    func noteEncodeBackpressure() {
        sampleHandlerQueue.async { [weak self] in
            guard let self else { return }
            let now = DispatchTime.now().uptimeNanoseconds
            self.abr?.stepDown(nowNs: now)
            if let bps = self.abr?.currentBps {
                self.videoEncoder?.updateAverageBitRate(bps)
            }
        }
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

    /// Synchronously invalidate any in-flight start so setup cannot bind or
    /// encode after release (MatePad Round 8 — do not wait for async stop).
    func invalidatePendingStart() {
        cursorStreamer?.stop()
        cursorStreamer = nil
        hideBakedCursor = false
        state.lock()
        decision.requestStop()
        state.unlock()
    }

    private func setupAndStartCapture(generation: Int) async throws {
        // Abort before SC work if release already invalidated this start
        // (MatePad: Capture bind / samples landed after Screen capture stopped).
        if abortSetupIfInvalidated(
            generation: generation,
            stage: "before-SCShareableContent"
        ) {
            return
        }
        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )
        if abortSetupIfInvalidated(
            generation: generation,
            stage: "after-SCShareableContent"
        ) {
            return
        }
        let display = try resolveShareableDisplay(in: content)
        if abortSetupIfInvalidated(
            generation: generation,
            stage: "before-SCStream-config"
        ) {
            return
        }
        let stream = try makeConfiguredStream(for: display, content: content)
        // MatePad: release → "Screen capture stopped" then bind ~0.4–1.3s later.
        // Check generation immediately before bind log + startCapture.
        if abortSetupIfInvalidated(
            generation: generation,
            stage: "before-startCapture"
        ) {
            return
        }
        logCaptureBind(display: display)
        try await stream.startCapture()
        try await publishOrAbandonStartedStream(stream, generation: generation)
    }

    private func resolveShareableDisplay(
        in content: SCShareableContent
    ) throws -> SCDisplay {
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
        return display
    }

    private func makeConfiguredStream(
        for display: SCDisplay,
        content: SCShareableContent
    ) throws -> SCStream {
        let config = makeStreamConfig(for: display)
        activeDisplayForConfig = display
        let excluding = CastViewerRegistry.shared.scWindows(from: content)
        let filter = SCContentFilter(
            display: display,
            excludingWindows: excluding
        )
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(
            self,
            type: .screen,
            sampleHandlerQueue: sampleHandlerQueue
        )
        return stream
    }

    private func publishOrAbandonStartedStream(
        _ stream: SCStream,
        generation: Int
    ) async throws {
        // Check-and-assign must be one locked section (Bean Round 2 AC-5).
        state.lock()
        let abandon = !decision.shouldPublish(generation: generation)
        if !abandon {
            decision.markPublished(generation: generation)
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
        if starveWatchdogEnabled {
            armStarveWatchdog()
        }
        startCursorPlaneStreamer()
        print("Screen capture started (queueDepth=\(CaptureQueueConfig.queueDepth))")
    }

    private func startCursorPlaneStreamer() {
        cursorStreamer?.stop()
        state.lock()
        hideBakedCursor = false
        state.unlock()
        let streamer = CursorPlaneStreamer(displayID: displayID)
        streamer.onPeerCursorPlaneConfirmed = { [weak self, weak streamer] in
            guard let self, let streamer, self.cursorStreamer === streamer else { return }
            self.setSeparateCursorPlane(active: true)
        }
        streamer.onPeerCursorPlaneLost = { [weak self, weak streamer] in
            guard let self, let streamer, self.cursorStreamer === streamer else { return }
            self.setSeparateCursorPlane(active: false)
        }
        streamer.start()
        cursorStreamer = streamer
    }

    private func setSeparateCursorPlane(active: Bool) {
        state.lock()
        let changed = (hideBakedCursor != active)
        hideBakedCursor = active
        let activeStream = stream
        let display = activeDisplayForConfig
        state.unlock()
        guard changed, let display else { return }
        let updated = makeStreamConfig(for: display)
        Task {
            try? await activeStream?.updateConfiguration(updated)
        }
    }

    /// Enable only for virtual-panel capture (Extend). Main-display Mirror
    /// can Idle for long stretches without being broken.
    private var starveWatchdogEnabled = false
    private var cursorStreamer: CursorPlaneStreamer?
    private var activeDisplayForConfig: SCDisplay?
    private var hideBakedCursor = false

    func enableStarveWatchdog() {
        starveWatchdogEnabled = true
    }

    private func armStarveWatchdog() {
        sampleHandlerQueue.async { [weak self] in
            guard let self else { return }
            self.lastImageAt = Date()
            self.starveArmed = true
            self.starveTimer?.cancel()
            let timer = DispatchSource.makeTimerSource(queue: self.sampleHandlerQueue)
            timer.schedule(
                deadline: .now() + 0.5,
                repeating: 0.5,
                leeway: .milliseconds(100)
            )
            timer.setEventHandler { [weak self] in
                self?.checkStarve()
            }
            self.starveTimer = timer
            timer.resume()
        }
    }

    private func disarmStarveWatchdog() {
        sampleHandlerQueue.async { [weak self] in
            self?.starveArmed = false
            self?.starveTimer?.cancel()
            self?.starveTimer = nil
        }
    }

    private func checkStarve() {
        guard starveArmed else { return }
        let elapsed = Date().timeIntervalSince(lastImageAt)
        guard VirtualDisplayRefreshPolicy.isCaptureStarved(
            secondsSinceLastImage: elapsed
        ) else { return }
        starveArmed = false
        starveTimer?.cancel()
        starveTimer = nil
        DuetooLog.log(
            "Capture starved \(String(format: "%.1f", elapsed))s " +
            "display=\(displayID)"
        )
        DispatchQueue.main.async { [weak self] in
            self?.onCaptureStarved?()
        }
    }

    func requestKeyFrame() {
        videoEncoder?.requestKeyFrame()
    }

    func stopCapture() async {
        cursorStreamer?.stop()
        cursorStreamer = nil
        hideBakedCursor = false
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
        disarmStarveWatchdog()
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

    private func abortSetupIfInvalidated(generation: Int, stage: String) -> Bool {
        state.lock()
        let abort = !decision.shouldContinueSetup(generation: generation)
        state.unlock()
        if abort {
            DuetooLog.log(
                "Capture start aborted (\(stage)) display=\(displayID) " +
                "generation=\(generation)"
            )
        }
        return abort
    }

    private func logCaptureBind(display: SCDisplay) {
        let pixelW = CGDisplayPixelsWide(displayID)
        let pixelH = CGDisplayPixelsHigh(displayID)
        DuetooLog.log(
            "Capture bind id=\(displayID) sc=\(display.width)x\(display.height) " +
            "cgPixels=\(pixelW)x\(pixelH)"
        )
    }

    private func makeStreamConfig(for display: SCDisplay) -> SCStreamConfiguration {
        let pixelW = CGDisplayPixelsWide(displayID)
        let pixelH = CGDisplayPixelsHigh(displayID)
        let config = SCStreamConfiguration()
        // Spec 016: prefer negotiated plan size when set (Mirror per-session /
        // Sharp native). Else CG pixels; SC can report stale sizes after un-mirror.
        if let planW = capturePixelWidth, let planH = capturePixelHeight,
           planW > 0, planH > 0 {
            config.width = planW
            config.height = planH
        } else {
            config.width = pixelW > 0 ? pixelW : display.width
            config.height = pixelH > 0 ? pixelH : display.height
        }
        DuetooLog.log("Capture config \(config.width)x\(config.height)")
        let fps = videoEncoder?.expectedFrameRate
            ?? CaptureQueueConfig.targetFrameRate
        config.minimumFrameInterval = CMTime(
            value: 1,
            timescale: CMTimeScale(fps)
        )
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        state.lock()
        let shouldHideCursor = hideBakedCursor
        state.unlock()
        config.showsCursor = !shouldHideCursor
        config.queueDepth = CaptureQueueConfig.queueDepth
        return config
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

    private var samplesSeen: Int = 0
    private var samplesWithImage: Int = 0

    private func handleSample(_ sampleBuffer: CMSampleBuffer) {
        state.lock()
        let accept = decision.shouldAcceptFrames()
        state.unlock()
        guard accept else { return }

        samplesSeen += 1
        let status: Int
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(
            sampleBuffer,
            createIfNecessary: false
        ) as? [NSDictionary],
           let raw = attachments.first?[SCStreamFrameInfo.status] as? NSNumber {
            status = raw.intValue
        } else {
            status = -1
        }
        let hasImage = CMSampleBufferGetImageBuffer(sampleBuffer) != nil
        if hasImage {
            samplesWithImage += 1
            lastImageAt = Date()
        }
        if samplesSeen == 1 || (hasImage && samplesWithImage == 1) ||
            samplesSeen % 600 == 0 {
            DuetooLog.log(
                "SC sample#\(samplesSeen) status=\(status) " +
                "image=\(hasImage) withImage=\(samplesWithImage) " +
                "display=\(displayID)"
            )
        }
        // Idle/blank SC frames often have no image buffer. Taking an encode
        // slot for those permanently stalls backpressure (inFlight never
        // clears) after the first real frame — phone freezes on one frame.
        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        DevicePreviewCache.shared.recordPixelBuffer(imageBuffer, for: displayID)
        let decision = backpressure.onSampleArrived()
        switch decision {
        case .encodeNow:
            startEncode(sampleBuffer)
        case .keepAsPending:
            // Prefer dropping over retaining SC samples. Holding even a
            // CMSampleBufferCreateCopy has stalled VT on some virtual panels
            // (inFlight stuck at 1 after frame #1). Fresh frames resume when
            // the in-flight encode completes.
            pendingSample = nil
            backpressure.dropNewestWhileBusy()
            // Spec 016 Phase B — drop pressure → ABR step down.
            applyAbrStress()
        case .encodePending, .idle:
            break
        }
    }

    private func applyAbrStress() {
        let now = DispatchTime.now().uptimeNanoseconds
        guard var controller = abr else { return }
        controller.stepDown(nowNs: now)
        abr = controller
        videoEncoder?.updateAverageBitRate(controller.currentBps)
    }

    private func applyAbrHealthy() {
        let now = DispatchTime.now().uptimeNanoseconds
        guard var controller = abr else { return }
        let before = controller.currentBps
        controller.onHealthy(nowNs: now)
        abr = controller
        if controller.currentBps != before {
            videoEncoder?.updateAverageBitRate(controller.currentBps)
        }
    }

    private func startEncode(_ sampleBuffer: CMSampleBuffer) {
        encodesStarted += 1
        let started = encodesStarted
        captureInterval = probe.beginInterval(stage: .captureToEncode)
        // Deep-copy before hopping off the SC callback so VT always sees a
        // live pixel buffer even if encode is async on encoderQueue.
        let retained = copySampleBuffer(sampleBuffer) ?? sampleBuffer
        videoEncoder?.encode(sampleBuffer: retained) { [weak self] data in
            self?.sampleHandlerQueue.async {
                self?.handleEncoded(data, started: started)
            }
        }
    }

    private var encodesStarted: Int = 0
    private var encodesFinished: Int = 0

    private func copySampleBuffer(_ sampleBuffer: CMSampleBuffer) -> CMSampleBuffer? {
        var copy: CMSampleBuffer?
        let status = CMSampleBufferCreateCopy(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sampleBuffer,
            sampleBufferOut: &copy
        )
        guard status == noErr else { return nil }
        return copy
    }

    private func handleEncoded(_ data: Data, started: Int) {
        encodesFinished += 1
        state.lock()
        let accept = decision.shouldAcceptFrames()
        state.unlock()
        guard accept else {
            _ = backpressure.onEncodeFinished()
            return
        }
        if let token = captureInterval {
            probe.endInterval(token)
            captureInterval = nil
        }
        if !data.isEmpty {
            framesEncoded += 1
            if framesEncoded == 1 || framesEncoded % 120 == 0 {
                DuetooLog.log(
                    "Encoded frame #\(framesEncoded) bytes=\(data.count) " +
                    "display=\(displayID) started=\(started) " +
                    "finished=\(encodesFinished)"
                )
            }
            if probe.isEnabled, framesEncoded % 300 == 0 {
                let snap = probe.snapshot()
                onLatencySnapshot?(snap)
            }
            let sendToken = probe.beginInterval(stage: .encodeToSend)
            onVideoFrame?(data)
            probe.endInterval(sendToken)
            // Spec 016 Phase B — successful encode ticks ABR recovery.
            applyAbrHealthy()
        } else if encodesFinished <= 5 || encodesFinished % 120 == 0 {
            DuetooLog.log(
                "Encode empty started=\(started) finished=\(encodesFinished) " +
                "display=\(displayID)"
            )
        }

        switch backpressure.onEncodeFinished() {
        case .encodePending:
            if let pending = pendingSample {
                pendingSample = nil
                startEncode(pending)
            } else {
                DuetooLog.log(
                    "Pending sample missing after encode — clearing slot " +
                    "display=\(displayID)"
                )
                backpressure.abandonPendingEncode()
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
