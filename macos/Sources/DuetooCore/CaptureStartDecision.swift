import Foundation

/// Pure start/stop publish decision for ScreenCaptureManager.
/// Check-and-assign must use this under one lock so stop cannot slip between.
public struct CaptureStartDecision: Equatable {
    public var stopRequested: Bool
    public var startGeneration: Int

    public init(stopRequested: Bool = false, startGeneration: Int = 0) {
        self.stopRequested = stopRequested
        self.startGeneration = startGeneration
    }

    public mutating func beginStart() -> Int {
        stopRequested = false
        startGeneration += 1
        return startGeneration
    }

    public mutating func requestStop() {
        stopRequested = true
        startGeneration += 1
    }

    /// Whether a newly started stream for `generation` should be published.
    public func shouldPublish(generation: Int) -> Bool {
        !stopRequested && generation == startGeneration
    }
}
