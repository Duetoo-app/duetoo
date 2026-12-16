import XCTest
@testable import DuetooCore

/// Ordering contract for `DisplayPipelineHub.stopAll()` (Spec 019 B1): the
/// epoch is bumped before the first suspension, so a resume that runs while
/// captures are still stopping can no longer re-acquire.
@MainActor
final class PipelineStopCoordinatorTests: XCTestCase {
    private typealias Coordinator = PipelineStopCoordinator<String>

    /// Suspends until `open()` is called.
    private final class Gate {
        private var waiters: [CheckedContinuation<Void, Never>] = []
        private var isOpen = false

        func wait() async {
            if isOpen { return }
            await withCheckedContinuation { waiters.append($0) }
        }

        func open() {
            isOpen = true
            let pending = waiters
            waiters = []
            pending.forEach { $0.resume() }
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
        var events: [String] = []
        coordinator.track("a") {
            await gate.wait()
            events.append("midStopDone")
        }

        let teardown = Task {
            await coordinator.stopAll(
                stopping: [{ events.append("captureStopped") }]
            ) { events.append("finalize") }
        }
        await Task.yield()
        XCTAssertFalse(events.contains("finalize"))
        gate.open()
        await teardown.value

        XCTAssertEqual(events.last, "finalize")
        XCTAssertTrue(events.contains("midStopDone"))
        XCTAssertTrue(events.contains("captureStopped"))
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
}
