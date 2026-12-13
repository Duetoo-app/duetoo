import XCTest
@testable import DuetooCore

final class DisplayBindPolicyTests: XCTestCase {
    func test_matchingID_isAccepted() {
        let outcome = DisplayBindPolicy.bind(
            expectedVirtualID: 42,
            availableDisplayIDs: [7, 42, 99]
        )
        XCTAssertEqual(outcome, .accept)
    }

    func test_missingID_isRejected_neverPicksFirst() {
        let outcome = DisplayBindPolicy.bind(
            expectedVirtualID: 42,
            availableDisplayIDs: [7, 99]
        )
        XCTAssertEqual(outcome, .rejectMissing)
        XCTAssertNotEqual(outcome, .accept)
    }

    func test_emptyAvailable_isRejected() {
        let outcome = DisplayBindPolicy.bind(
            expectedVirtualID: 42,
            availableDisplayIDs: []
        )
        XCTAssertEqual(outcome, .rejectMissing)
    }

    func test_hotPlug_matchingStillValid_continues() {
        let outcome = DisplayBindPolicy.onHotPlug(
            expectedVirtualID: 42,
            availableDisplayIDs: [1, 42, 3]
        )
        XCTAssertEqual(outcome, .continueCapture)
    }

    func test_hotPlug_missingVirtual_stopsStreaming() {
        let outcome = DisplayBindPolicy.onHotPlug(
            expectedVirtualID: 42,
            availableDisplayIDs: [1, 3]
        )
        XCTAssertEqual(outcome, .stopStreaming)
    }

    func test_hotPlug_emptyAvailable_stopsStreaming() {
        let outcome = DisplayBindPolicy.onHotPlug(
            expectedVirtualID: 42,
            availableDisplayIDs: []
        )
        XCTAssertEqual(outcome, .stopStreaming)
    }
}
