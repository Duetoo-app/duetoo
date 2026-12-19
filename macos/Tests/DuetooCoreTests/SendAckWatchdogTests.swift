import XCTest
@testable import DuetooCore

final class SendAckWatchdogTests: XCTestCase {
    func test_notTimedOut_beforeDeadline() {
        let watchdog = SendAckWatchdog(timeoutNanoseconds: 10_000_000_000)
        XCTAssertFalse(watchdog.isTimedOut(startedAt: 100, now: 100))
        XCTAssertFalse(
            watchdog.isTimedOut(startedAt: 0, now: 9_999_999_999)
        )
    }

    func test_timedOut_atOrAfterDeadline() {
        let watchdog = SendAckWatchdog(timeoutNanoseconds: 10_000_000_000)
        XCTAssertTrue(
            watchdog.isTimedOut(startedAt: 0, now: 10_000_000_000)
        )
        XCTAssertTrue(
            watchdog.isTimedOut(startedAt: 1_000, now: 11_000_000_001)
        )
    }

    func test_receiverTimedOut_effects_matchClosed() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        _ = lifecycle.handle(.receiverReady("r1"))

        XCTAssertEqual(
            lifecycle.handle(.receiverTimedOut("r1")),
            [.stopCapture, .removeVirtualDisplay, .keepListening]
        )
    }
}
