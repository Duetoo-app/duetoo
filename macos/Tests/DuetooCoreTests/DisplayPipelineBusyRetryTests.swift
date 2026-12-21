import XCTest
@testable import DuetooCore

final class DisplayPipelineBusyRetryTests: XCTestCase {
    func test_action_skipUnbound() {
        XCTAssertEqual(
            DisplayPipelineBusyRetry.action(
                sourceStillBound: false,
                afterBusyAttempts: 0
            ),
            .skipUnbound
        )
    }

    func test_action_scheduleWhenIdleWithinBudget() {
        XCTAssertEqual(
            DisplayPipelineBusyRetry.action(
                sourceStillBound: true,
                afterBusyAttempts: 0
            ),
            .scheduleWhenIdle
        )
    }

    func test_action_giveUpWhenBudgetExhausted() {
        let budget = DisplayPipelineAcquirePolicy.busyRetryBudget(
            afterBusyAttempts: 0
        )
        XCTAssertEqual(
            DisplayPipelineBusyRetry.action(
                sourceStillBound: true,
                afterBusyAttempts: budget
            ),
            .giveUp
        )
    }

    func test_enqueue_usesWhenIdleNotBareAsync() {
        let gate = VirtualDisplayOperationGate()
        XCTAssertTrue(gate.beginExclusive())
        var scheduled = false
        var retried = false
        let action = DisplayPipelineBusyRetry.enqueue(
            sourceStillBound: true,
            afterBusyAttempts: 0,
            handlers: DisplayPipelineBusyRetry.Handlers(
                scheduleWhenIdle: { work in
                    scheduled = true
                    gate.whenIdle(work)
                },
                onRetry: { retried = true },
                onGiveUp: {},
                onSkipUnbound: {}
            )
        )
        XCTAssertEqual(action, .scheduleWhenIdle)
        XCTAssertTrue(scheduled)
        XCTAssertFalse(retried, "must not run while exclusive")
        _ = gate.endExclusive()
        XCTAssertTrue(retried, "whenIdle must fire on endExclusive")
    }
}
