import XCTest
@testable import DuetooCore

/// Ordering contract for `DisplayPipelineHub.stopAll()` (Spec 019 B1): the
/// epoch is bumped before the first suspension, so a resume that runs while
/// captures are still stopping can no longer re-acquire.
@MainActor
final class PipelineStopCoordinatorTests: XCTestCase {
    private typealias Coordinator = PipelineStopCoordinator<String>

    /// Suspends until `open()` is called. Locked because async closures may
    /// run off the main actor.
    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var waiters: [CheckedContinuation<Void, Never>] = []
        private var isOpen = false

        func wait() async {
            await withCheckedContinuation { continuation in
                lock.lock()
                if isOpen {
                    lock.unlock()
                    continuation.resume()
                } else {
                    waiters.append(continuation)
                    lock.unlock()
                }
            }
        }

        func open() {
            lock.lock()
            isOpen = true
            let pending = waiters
            waiters = []
            lock.unlock()
            pending.forEach { $0.resume() }
        }
    }

    private final class EventLog: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [String] = []

        var events: [String] {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }

        func record(_ event: String) {
            lock.lock()
            storage.append(event)
            lock.unlock()
        }
    }

    private func decision(
        _ coordinator: Coordinator,
        epochAtStart: Int
    ) -> PipelineResumeDecision {
        coordinator.resumeDecision(
            epochAtStart: epochAtStart,
            sourceStillBound: true,
            sourceAlreadyRunning: false,
            oldDisplayStillCurrent: true
        )
    }

    func test_stopAllBumpsEpochBeforeFirstSuspension() async {
        let coordinator = Coordinator()
        let gate = Gate()
        let tracked = coordinator.track("a") { await gate.wait() }

        let teardown = Task { await coordinator.stopAll(stopping: []) {} }
        await Task.yield()

        XCTAssertEqual(coordinator.ledger.epoch, 1)
        gate.open()
        await teardown.value
        _ = await tracked.task.value
    }

    func test_resumeWhileCapturesStillStoppingMayNotAcquire() async {
        let coordinator = Coordinator()
        let gate = Gate()
        let tracked = coordinator.track("a") { await gate.wait() }
        let teardown = Task {
            await coordinator.stopAll(stopping: [{ await gate.wait() }]) {}
        }
        await Task.yield()

        let racing = decision(coordinator, epochAtStart: tracked.epochAtStart)

        XCTAssertFalse(racing.mayAcquire)
        XCTAssertFalse(racing.mayRemoveDisplay)
        gate.open()
        await teardown.value
    }

    func test_stopAllWaitsForMidStopCaptureBeforeFinalize() async {
        let coordinator = Coordinator()
        let gate = Gate()
        let log = EventLog()
        coordinator.track("a") {
            await gate.wait()
            log.record("midStopDone")
        }

        let teardown = Task {
            await coordinator.stopAll(
                stopping: [{ log.record("captureStopped") }]
            ) { log.record("finalize") }
        }
        await Task.yield()
        XCTAssertFalse(log.events.contains("finalize"))
        gate.open()
        await teardown.value

        XCTAssertEqual(log.events.last, "finalize")
        XCTAssertTrue(log.events.contains("midStopDone"))
        XCTAssertTrue(log.events.contains("captureStopped"))
    }

    func test_finishedStopLeavesNothingPending() async {
        let coordinator = Coordinator()
        let tracked = coordinator.track("a") {}
        await tracked.task.value

        XCTAssertTrue(coordinator.ledger.pendingStops.isEmpty)
        var finalized = false
        await coordinator.stopAll(stopping: []) { finalized = true }
        XCTAssertTrue(finalized)
    }

    func test_resumeStartedAfterStopAllIsUnaffectedByOldEpoch() async {
        let coordinator = Coordinator()
        await coordinator.stopAll(stopping: []) {}
        let fresh = coordinator.track("b") {}

        XCTAssertTrue(decision(coordinator, epochAtStart: fresh.epochAtStart).mayAcquire)
    }

    // MARK: - Bounded teardown (device failure H-019-08)

    func test_captureStopThatNeverCompletesDoesNotBlockFinalize() async {
        let coordinator = Coordinator()
        let gate = Gate()
        let log = EventLog()
        let teardown = Task {
            await coordinator.stopAll(
                stopping: [{ await gate.wait() }],
                stopTimeout: 0.05,
                onStage: { log.record("\($0)") }
            ) { log.record("finalize") }
        }
        try? await Task.sleep(nanoseconds: 400_000_000)

        XCTAssertTrue(log.events.contains("finalize"))
        XCTAssertTrue(
            log.events.contains("captureStopped(index: 0, timedOut: true)")
        )
        gate.open()
        await teardown.value
    }

    func test_midStopThatNeverCompletesDoesNotBlockFinalize() async {
        let coordinator = Coordinator()
        let gate = Gate()
        let log = EventLog()
        coordinator.track("stuck") { await gate.wait() }
        let teardown = Task {
            await coordinator.stopAll(
                stopping: [],
                stopTimeout: 0.05,
                onStage: { log.record("\($0)") }
            ) { log.record("finalize") }
        }
        try? await Task.sleep(nanoseconds: 400_000_000)

        XCTAssertTrue(log.events.contains("finalize"))
        XCTAssertTrue(log.events.contains("midStopsResolved(timedOut: 1)"))
        gate.open()
        await teardown.value
    }

    func test_stagesAreReportedInOrderOnTheHappyPath() async {
        let coordinator = Coordinator()
        let log = EventLog()
        coordinator.track("a") {}

        await coordinator.stopAll(
            stopping: [{}, {}],
            onStage: { log.record("\($0)") }
        ) { log.record("finalize") }

        XCTAssertEqual(log.events, [
            "began(captures: 2, midStops: 1)",
            "captureStopped(index: 0, timedOut: false)",
            "captureStopped(index: 1, timedOut: false)",
            "midStopsResolved(timedOut: 0)",
            "finalized",
            "finalize"
        ])
    }
}
