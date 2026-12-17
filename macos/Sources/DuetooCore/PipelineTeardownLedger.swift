import Foundation

/// What async work that resumed after `stopCapture()` may still do.
public struct PipelineResumeDecision: Equatable, Sendable {
    public var mayAcquire: Bool
    public var mayRemoveDisplay: Bool

    public init(mayAcquire: Bool, mayRemoveDisplay: Bool) {
        self.mayAcquire = mayAcquire
        self.mayRemoveDisplay = mayRemoveDisplay
    }
}

/// Teardown bookkeeping for `DisplayPipelineHub` (Spec 019 BUG-4).
///
/// Tracks the lifecycle epoch and which captures are mid-stop so that
/// `stopAll()` can invalidate in-flight upgrades/restarts and wait for the
/// captures they were stopping.
public struct PipelineTeardownLedger<ID: Hashable> {
    public private(set) var epoch = 0
    public private(set) var pendingStops: Set<ID> = []

    public init() {}

    /// Registers a capture being stopped; returns the epoch it started in.
    @discardableResult
    public mutating func beginStop(_ id: ID) -> Int {
        pendingStops.insert(id)
        return epoch
    }

    public mutating func finishStop(_ id: ID) {
        pendingStops.remove(id)
    }

    /// Called by `stopAll()`. Returns the stops it must still wait for.
    public mutating func invalidateAll() -> Set<ID> {
        epoch += 1
        return pendingStops
    }

    public func resumeDecision(
        epochAtStart: Int,
        sourceStillBound: Bool,
        sourceAlreadyRunning: Bool,
        oldDisplayStillCurrent: Bool
    ) -> PipelineResumeDecision {
        PipelineResumeDecision(
            mayAcquire: PipelineUpgradeGuard.shouldReacquire(
                epochAtStart: epochAtStart,
                currentEpoch: epoch,
                sourceStillBound: sourceStillBound,
                sourceAlreadyRunning: sourceAlreadyRunning
            ),
            mayRemoveDisplay: PipelineUpgradeGuard.shouldRemoveOldDisplay(
                epochAtStart: epochAtStart,
                currentEpoch: epoch,
                oldDisplayStillCurrent: oldDisplayStillCurrent
            )
        )
    }
}
