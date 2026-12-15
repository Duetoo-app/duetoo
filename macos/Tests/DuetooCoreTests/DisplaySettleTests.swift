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

    /// RunLoop pump on main lets nested GCD main work run (Bean Round 6).
    func test_wait_onMainPumpsRunLoopAllowingNestedWork() {
        let exp = expectation(description: "nested main work")
        var nested = false
        DispatchQueue.main.async {
            nested = true
            exp.fulfill()
        }
        DisplaySettle.wait(0.2)
        wait(for: [exp], timeout: 0.5)
        XCTAssertTrue(nested)
    }
}
