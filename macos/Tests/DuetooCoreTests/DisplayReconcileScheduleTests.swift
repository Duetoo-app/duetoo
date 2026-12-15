import XCTest
@testable import DuetooCore

final class DisplayReconcileScheduleTests: XCTestCase {
    func test_skipsWhenNotStreaming() {
        XCTAssertFalse(
            DisplayReconcileSchedule.shouldRun(
                isStreaming: false,
                now: Date(timeIntervalSince1970: 100),
                lastRanAt: nil
            )
        )
    }

    func test_runsWhenStreamingAndNeverRan() {
        XCTAssertTrue(
            DisplayReconcileSchedule.shouldRun(
                isStreaming: true,
                now: Date(timeIntervalSince1970: 100),
                lastRanAt: nil
            )
        )
    }

    func test_debouncesWithinMinInterval() {
        let last = Date(timeIntervalSince1970: 100)
        XCTAssertFalse(
            DisplayReconcileSchedule.shouldRun(
                isStreaming: true,
                now: Date(timeIntervalSince1970: 100.2),
                lastRanAt: last
            )
        )
        XCTAssertTrue(
            DisplayReconcileSchedule.shouldRun(
                isStreaming: true,
                now: Date(timeIntervalSince1970: 100.4),
                lastRanAt: last
            )
        )
    }

    func test_prefersSessionScopedConfigureOption() {
        XCTAssertEqual(
            DisplayReconcileSchedule.preferredConfigureOptionRaw,
            DisplayReconcileSchedule.forSessionRaw
        )
        XCTAssertNotEqual(
            DisplayReconcileSchedule.preferredConfigureOptionRaw,
            DisplayReconcileSchedule.permanentlyRaw
        )
    }
}
