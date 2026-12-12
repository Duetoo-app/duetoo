import Foundation
import ScreenCaptureKit
import CoreMedia
import CoreVideo

/// Screen capture with a serialized start/stop generation so a stop that
/// arrives while start is in flight always wins and clears `stream`.
final class ScreenCaptureManager: NSObject, @unchecked Sendable {
    private let displayID: CGDirectDisplayID
    private var stream: SCStream?
    private var videoEncoder: VideoEncoder?
    private var startGeneration = 0
    private var stopRequested = false
    private let state = NSLock()

    var onVideoFrame: ((Data) -> Void)?
    var onCaptureFailed: ((Error) -> Void)?
    var onStreamStoppedWithError: ((Error) -> Void)?

    init(displayID: CGDirectDisplayID, profileLevel: CFString, frameRate: Int) {
        self.displayID = displayID
        super.init()
        let encoder = VideoEncoder()
        encoder.profileLevel = profileLevel
        encoder.expectedFrameRate = frameRate
        self.videoEncoder = encoder
    }

    func startCapture() throws {
        state.lock()
        stopRequested = false
        startGeneration += 1
        let generation = startGeneration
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
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw CaptureError.displayNotFound
        }
        print("Found display: \(display.width)x\(display.height)")

        let config = SCStreamConfiguration()
        config.width = display.width
        config.height = display.height
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.showsCursor = true
        config.queueDepth = 3

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
        try await stream.startCapture()

        state.lock()
        let shouldAbandon = stopRequested || generation != startGeneration
        state.unlock()
        if shouldAbandon {
            do {
                try await stream.stopCapture()
            } catch {
                DuetooLog.log("Error stopping in-flight capture: \(error)")
            }
            return
        }
        state.lock()
        self.stream = stream
        state.unlock()
        print("Screen capture started")
    }

    func stopCapture() async {
        state.lock()
        stopRequested = true
        startGeneration += 1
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
    }

    enum CaptureError: Error {
        case displayNotFound
        case captureSetupFailed
    }
}

extension ScreenCaptureManager: SCStreamOutput {
    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen else { return }
        videoEncoder?.encode(sampleBuffer: sampleBuffer) { [weak self] data in
            self?.onVideoFrame?(data)
        }
    }
}

extension ScreenCaptureManager: SCStreamDelegate {
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        print("Stream stopped with error: \(error)")
        onStreamStoppedWithError?(error)
    }
}
