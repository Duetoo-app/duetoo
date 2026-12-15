import Foundation

/// Pure start/stop publish decision for ScreenCaptureManager.
/// Check-and-assign must use this under one lock so stop cannot slip between.
///
/// MatePad Round 8: `SCStream.startCapture` can deliver samples before the
/// post-start publish check. Call `shouldContinueSetup` **before** bind /
/// `startCapture`, and only emit frames while `shouldAcceptFrames` is true.
public struct CaptureStartDecision: Equatable {
    public var stopRequested: Bool
    public var startGeneration: Int
    /// Generation last successfully published (0 = none).
    public var publishedGeneration: Int

    public init(
        stopRequested: Bool = false,
        startGeneration: Int = 0,
        publishedGeneration: Int = 0
    ) {
        self.stopRequested = stopRequested
        self.startGeneration = startGeneration
        self.publishedGeneration = publishedGeneration
    }

    public mutating func beginStart() -> Int {
        stopRequested = false
        publishedGeneration = 0
        startGeneration += 1
        return startGeneration
    }

    public mutating func requestStop() {
        stopRequested = true
        startGeneration += 1
        publishedGeneration = 0
    }

    /// Whether setup may continue (before SC bind / stream.startCapture).
    public func shouldContinueSetup(generation: Int) -> Bool {
        !stopRequested && generation == startGeneration
    }

    /// Whether a newly started stream for `generation` should be published.
    public func shouldPublish(generation: Int) -> Bool {
        shouldContinueSetup(generation: generation)
    }

    public mutating func markPublished(generation: Int) {
        guard shouldPublish(generation: generation) else { return }
        publishedGeneration = generation
    }

    /// Sample / encode path — false after stop or abandoned start.
    public func shouldAcceptFrames() -> Bool {
        !stopRequested && publishedGeneration != 0
            && publishedGeneration == startGeneration
    }
}
