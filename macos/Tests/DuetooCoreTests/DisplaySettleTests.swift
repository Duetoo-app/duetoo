import XCTest
@testable import DuetooCore

final class DisplaySettleTests: XCTestCase {
    func test_waitUntil_succeedsWhenPredicateBecomesTrue() {
        var ticks = 0
        let ok = DisplaySettle.waitUntil(timeout: 1.0, poll: 0.01) {
            ticks += 1
            return ticks >= 3
        }
        XCTAssertTrue(ok)
        XCTAssertGreaterThanOrEqual(ticks, 3)
    }

    func test_waitUntil_timesOutWhenPredicateNeverTrue() {
        let ok = DisplaySettle.waitUntil(timeout: 0.05, poll: 0.01) {
            false
        }
        XCTAssertFalse(ok)
    }

    func test_wait_zeroIsNoOpAndShortWaitReturns() {
        DisplaySettle.wait(0)
        let start = Date()
        DisplaySettle.wait(0.02)
        XCTAssertGreaterThanOrEqual(
            Date().timeIntervalSince(start),
            0.01
        )
    }

    func test_waitUntil_immediateTrueDoesNotSpin() {
        var ticks = 0
        let ok = DisplaySettle.waitUntil(timeout: 1.0, poll: 0.05) {
            ticks += 1
            return true
        }
        XCTAssertTrue(ok)
        XCTAssertEqual(ticks, 1)
    }

    /// Discriminating: Thread.sleep alone must not drain main GCD; DisplaySettle
    /// must pump the RunLoop (Bean Round 7/8 NB4). Assert immediately after
    /// `DisplaySettle.wait` — before any `wait(for:)` (XCTest pumps main).
    func test_wait_onMainPumpsRunLoopAllowingNestedWork() {
        DisplaySettle.mainRunLoopPumpCountForTests = 0
        var nestedAfterSleep = false
        var nestedAfterSettle = false
        DispatchQueue.main.async {
            nestedAfterSleep = true
        }
        Thread.sleep(forTimeInterval: 0.15)
        XCTAssertFalse(
            nestedAfterSleep,
            "Thread.sleep must not run main-queue blocks"
        )
        let pumpsBefore = DisplaySettle.mainRunLoopPumpCountForTests
        DispatchQueue.main.async {
            nestedAfterSettle = true
        }
        DisplaySettle.wait(0.2)
        // Bean Round 8 NB4: must be true here, without wait(for:).
        XCTAssertTrue(
            nestedAfterSettle,
            "DisplaySettle.wait must pump main so nested GCD ran"
        )
        XCTAssertGreaterThan(
            DisplaySettle.mainRunLoopPumpCountForTests,
            pumpsBefore
        )
    }

    func test_wait_offMainThreadUsesSleepPath() {
        let exp = expectation(description: "bg wait")
        DispatchQueue.global(qos: .userInitiated).async {
            let start = Date()
            DisplaySettle.wait(0.05)
            XCTAssertGreaterThanOrEqual(
                Date().timeIntervalSince(start),
                0.04
            )
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }
}
