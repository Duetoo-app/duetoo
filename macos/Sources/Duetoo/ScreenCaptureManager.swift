import Foundation
import ScreenCaptureKit
import CoreMedia
import CoreVideo

class ScreenCaptureManager: NSObject {
    private let displayID: CGDirectDisplayID
    private var stream: SCStream?
    private var videoEncoder: VideoEncoder?
    private var startGeneration = 0
    private var stopRequested = false

    var onVideoFrame: ((Data) -> Void)?

    init(displayID: CGDirectDisplayID, profileLevel: CFString, frameRate: Int) {
        self.displayID = displayID
        super.init()

        let encoder = VideoEncoder()
        encoder.profileLevel = profileLevel
        encoder.expectedFrameRate = frameRate
        self.videoEncoder = encoder
    }

    func startCapture() throws {
        stopRequested = false
        startGeneration += 1
        let generation = startGeneration
        Task {
            do {
                try await setupAndStartCapture(generation: generation)
            } catch {
                print("Failed to start capture: \(error)")
            }
        }
    }

    private func setupAndStartCapture(generation: Int) async throws {
        // Get available content
        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )

        // Find our virtual display
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw CaptureError.displayNotFound
        }

        print("Found display: \(display.width)x\(display.height)")

        // Configure stream
        let config = SCStreamConfiguration()
        config.width = display.width
        config.height = display.height
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60) // 60 FPS max
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.showsCursor = true
        config.queueDepth = 3

        // Create filter for the display
        let filter = SCContentFilter(display: display, excludingWindows: [])

        // Create stream
        let stream = SCStream(filter: filter, configuration: config, delegate: self)

        // Add output
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)

        // Start capture
        try await stream.startCapture()

        // A stop/quit that arrived while start was in flight must win.
        if stopRequested || generation != startGeneration {
            do {
                try await stream.stopCapture()
            } catch {
                DuetooLog.log("Error stopping in-flight capture: \(error)")
            }
            return
        }

        self.stream = stream
        print("Screen capture started")
    }

    func stopCapture() async {
        stopRequested = true
        startGeneration += 1
        do {
            try await stream?.stopCapture()
            stream = nil
            DuetooLog.log("Screen capture stopped")
        } catch {
            DuetooLog.log("Error stopping capture: \(error)")
        }
    }

    enum CaptureError: Error {
        case displayNotFound
        case captureSetupFailed
    }
}

// MARK: - SCStreamOutput
extension ScreenCaptureManager: SCStreamOutput {
    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen else { return }

        // Encode frame
        videoEncoder?.encode(sampleBuffer: sampleBuffer) { [weak self] data in
            self?.onVideoFrame?(data)
        }
    }
}

// MARK: - SCStreamDelegate
extension ScreenCaptureManager: SCStreamDelegate {
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        print("Stream stopped with error: \(error)")
    }
}
