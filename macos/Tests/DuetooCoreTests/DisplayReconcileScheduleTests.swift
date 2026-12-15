import XCTest
@testable import DuetooCore

final class DisplayReconcileScheduleTests: XCTestCase {
    func test_skipsWhenNotStreaming() {
        var debouncer = DisplayReconcileDebouncer()
        XCTAssertEqual(
            debouncer.onEvent(
                now: Date(timeIntervalSince1970: 100),
                isStreaming: false
            ),
            .ignore
        )
    }

    func test_leadingEdgeWhenIdle() {
        var debouncer = DisplayReconcileDebouncer()
        XCTAssertEqual(
            debouncer.onEvent(
                now: Date(timeIntervalSince1970: 100),
                isStreaming: true
            ),
            .runNow
        )
        debouncer.markCompleted(at: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(
            debouncer.onEvent(
                now: Date(timeIntervalSince1970: 100.4),
                isStreaming: true
            ),
            .runNow
        )
    }

    func test_trailingFireKeepsLastBurstEvent() {
        var debouncer = DisplayReconcileDebouncer()
        let t0 = Date(timeIntervalSince1970: 100)
        XCTAssertEqual(debouncer.onEvent(now: t0, isStreaming: true), .runNow)
        debouncer.markCompleted(at: t0)

        let t1 = Date(timeIntervalSince1970: 100.1)
        guard case .scheduleTrailing(let fire1) = debouncer.onEvent(
            now: t1,
            isStreaming: true
        ) else {
            return XCTFail("expected trailing schedule")
        }
        XCTAssertEqual(fire1.timeIntervalSince1970, 100.1 + 0.35, accuracy: 0.001)

        // Later event in the same burst pushes the trailing deadline forward.
        let t2 = Date(timeIntervalSince1970: 100.2)
        guard case .scheduleTrailing(let fire2) = debouncer.onEvent(
            now: t2,
            isStreaming: true
        ) else {
            return XCTFail("expected trailing reschedule")
        }
        XCTAssertEqual(fire2.timeIntervalSince1970, 100.2 + 0.35, accuracy: 0.001)
        XCTAssertGreaterThan(fire2, fire1)

        XCTAssertFalse(debouncer.onTimer(now: fire1, isStreaming: true))
        XCTAssertTrue(debouncer.onTimer(now: fire2, isStreaming: true))
        debouncer.markCompleted(at: fire2)
        XCTAssertFalse(debouncer.hasPending)
    }

    func test_timerSkipsAndClearsWhenStreamingStopped() {
        var debouncer = DisplayReconcileDebouncer()
        let t0 = Date(timeIntervalSince1970: 100)
        XCTAssertEqual(debouncer.onEvent(now: t0, isStreaming: true), .runNow)
        debouncer.markCompleted(at: t0)

        let t1 = Date(timeIntervalSince1970: 100.1)
        guard case .scheduleTrailing(let fireAt) = debouncer.onEvent(
            now: t1,
            isStreaming: true
        ) else {
            return XCTFail("expected trailing schedule")
        }
        XCTAssertTrue(debouncer.hasPending)

        // Stop queued a trailing run; timer must not fire after Stop.
        XCTAssertFalse(debouncer.onTimer(now: fireAt, isStreaming: false))
        XCTAssertFalse(debouncer.hasPending)
        XCTAssertNil(debouncer.trailingFireAt)
    }
}
