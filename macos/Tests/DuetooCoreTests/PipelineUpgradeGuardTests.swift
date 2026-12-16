import XCTest
@testable import DuetooCore

final class PipelineUpgradeGuardTests: XCTestCase {
    func test_stopAllDuringUpgradePreventsReacquire() {
        XCTAssertFalse(PipelineUpgradeGuard.shouldReacquire(
            epochAtStart: 3,
            currentEpoch: 4,
            sourceStillBound: true
        ))
    }

    func test_stopAllThenRebindOfSameSourceStillPreventsStaleReacquire() {
        // Stop → Start re-binds primaryMirror before the old task resumes.
        XCTAssertFalse(PipelineUpgradeGuard.shouldReacquire(
            epochAtStart: 0,
            currentEpoch: 1,
            sourceStillBound: true
        ))
    }

    func test_sourceUnboundDuringUpgradePreventsReacquire() {
        XCTAssertFalse(PipelineUpgradeGuard.shouldReacquire(
            epochAtStart: 2,
            currentEpoch: 2,
            sourceStillBound: false
        ))
    }

    func test_normalUpgradeStillReacquires() {
        XCTAssertTrue(PipelineUpgradeGuard.shouldReacquire(
            epochAtStart: 2,
            currentEpoch: 2,
            sourceStillBound: true
        ))
    }

    func test_oldDisplayRemovedOnlyWithinSameEpoch() {
        XCTAssertTrue(PipelineUpgradeGuard.shouldRemoveOldDisplay(
            epochAtStart: 5,
            currentEpoch: 5
        ))
        XCTAssertFalse(PipelineUpgradeGuard.shouldRemoveOldDisplay(
            epochAtStart: 5,
            currentEpoch: 6
        ))
    }

    func test_unboundSourceInSameEpochStillRemovesOldDisplay() {
        XCTAssertFalse(PipelineUpgradeGuard.shouldReacquire(
            epochAtStart: 1,
            currentEpoch: 1,
            sourceStillBound: false
        ))
        XCTAssertTrue(PipelineUpgradeGuard.shouldRemoveOldDisplay(
            epochAtStart: 1,
            currentEpoch: 1
        ))
    }
}
