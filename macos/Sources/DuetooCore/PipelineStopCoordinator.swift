import Foundation

/// Main-actor owner of the teardown ledger and the captures being stopped
/// (Spec 019 BUG-4, review B1).
///
/// Being `@MainActor` is the contract: the epoch bump in `stopAll` and every
/// ledger / task-table mutation happen on the main actor, with no suspension
/// before the bump, so a resume that runs next on main already sees the new
/// epoch.
/// Progress markers of `PipelineStopCoordinator.stopAll`, for device logs.
public enum PipelineStopStage: Equatable, Sendable {
    case began(captures: Int, midStops: Int)
    case captureStopped(index: Int, timedOut: Bool)
    case midStopsResolved(timedOut: Int)
    case finalized
}

@MainActor
public final class PipelineStopCoordinator<ID: Hashable> {
    public private(set) var ledger = PipelineTeardownLedger<ID>()
    private var stopTasks: [ID: Task<Void, Never>] = [:]

    public init() {}

    /// Runs `stop` on a task `stopAll` can wait for; returns the epoch it
    /// started in.
    @discardableResult
    public func track(
        _ id: ID,
        stop: @escaping () async -> Void
    ) -> (task: Task<Void, Never>, epochAtStart: Int) {
        let epochAtStart = ledger.beginStop(id)
        let task = Task { [weak self] in
            await stop()
            self?.ledger.finishStop(id)
            self?.stopTasks.removeValue(forKey: id)
        }
        stopTasks[id] = task
        return (task, epochAtStart)
    }

    public func resumeDecision(
        epochAtStart: Int,
        sourceStillBound: Bool,
        sourceAlreadyRunning: Bool,
        oldDisplayStillCurrent: Bool
    ) -> PipelineResumeDecision {
        ledger.resumeDecision(
            epochAtStart: epochAtStart,
            sourceStillBound: sourceStillBound,
            sourceAlreadyRunning: sourceAlreadyRunning,
            oldDisplayStillCurrent: oldDisplayStillCurrent
        )
    }

    /// Stops every capture, waits for stops already in flight, then runs
    /// `finalize` (e.g. removing the virtual displays).
    ///
    /// ScreenCaptureKit can leave `stopCapture` pending for tens of seconds,
    /// so each wait is bounded by `stopTimeout`: teardown always reaches
    /// `finalize`, and a stop that later completes is simply ignored.
    public func stopAll(
        stopping captureStops: [() async -> Void],
        stopTimeout: TimeInterval = 3,
        onStage: (PipelineStopStage) -> Void = { _ in },
        finalize: () -> Void
    ) async {
        let midStop = ledger.invalidateAll().compactMap { stopTasks[$0] }
        onStage(.began(captures: captureStops.count, midStops: midStop.count))
        for (index, captureStop) in captureStops.enumerated() {
            let finished = await Self.awaitBounded(stopTimeout, captureStop)
            onStage(.captureStopped(index: index, timedOut: !finished))
        }
        var timedOut = 0
        for task in midStop {
            let finished = await Self.awaitBounded(stopTimeout) {
                await task.value
            }
            if !finished { timedOut += 1 }
        }
        onStage(.midStopsResolved(timedOut: timedOut))
        finalize()
        onStage(.finalized)
    }

    /// Runs `operation`; returns `false` if it has not finished after
    /// `timeout` seconds (the operation is left running).
    private static func awaitBounded(
        _ timeout: TimeInterval,
        _ operation: @escaping () async -> Void
    ) async -> Bool {
        await withCheckedContinuation { continuation in
            let once = ResumeOnce(continuation)
            Task {
                await operation()
                once.resume(returning: true)
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                once.resume(returning: false)
            }
        }
    }
}

private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Bool, Never>?

    init(_ continuation: CheckedContinuation<Bool, Never>) {
        self.continuation = continuation
    }

    func resume(returning value: Bool) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}
