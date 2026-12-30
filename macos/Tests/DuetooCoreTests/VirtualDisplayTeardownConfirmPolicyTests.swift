import XCTest
@testable import DuetooCore

final class VirtualDisplayTeardownConfirmPolicyTests: XCTestCase {
    func test_schedulePoll_onlyWhenPending() {
        XCTAssertFalse(
            VirtualDisplayTeardownConfirmPolicy.shouldSchedulePoll(
                pendingCount: 0
            )
        )
        XCTAssertTrue(
            VirtualDisplayTeardownConfirmPolicy.shouldSchedulePoll(
                pendingCount: 1
            )
        )
    }

    func test_continuePolling_untilTimeoutOrEmpty() {
        XCTAssertTrue(
            VirtualDisplayTeardownConfirmPolicy.shouldContinuePolling(
                elapsed: 1,
                pendingCount: 2,
                timeout: 8
            )
        )
        XCTAssertFalse(
            VirtualDisplayTeardownConfirmPolicy.shouldContinuePolling(
                elapsed: 9,
                pendingCount: 2,
                timeout: 8
            )
        )
        XCTAssertFalse(
            VirtualDisplayTeardownConfirmPolicy.shouldContinuePolling(
                elapsed: 1,
                pendingCount: 0,
                timeout: 8
            )
        )
    }

    func test_controller_pruneAfterLeavingOnline_matchesConfirmPolicy() {
        let controller = VirtualDisplayTeardownController()
        controller.trackPending(displayID: 58, key: "mirror-a")
        XCTAssertTrue(
            VirtualDisplayTeardownConfirmPolicy.shouldSchedulePoll(
                pendingCount: controller.pendingIDs.count
            )
        )
        XCTAssertTrue(
            controller.prune(onlineDisplayIDs: [58]).isEmpty,
            "still online — not confirmed"
        )
        XCTAssertEqual(
            controller.prune(onlineDisplayIDs: []),
            [58],
            "gone from online — confirm"
        )
        XCTAssertFalse(
            VirtualDisplayTeardownConfirmPolicy.shouldContinuePolling(
                elapsed: 0.5,
                pendingCount: controller.pendingIDs.count
            )
        )
    }
}
