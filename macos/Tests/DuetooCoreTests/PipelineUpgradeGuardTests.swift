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

/// Review findings: a release + re-bind of the same source inside one epoch.
final class PipelineUpgradeGuardRebindTests: XCTestCase {
    func test_rebindDuringUpgradeDoesNotReacquireOverRunningSource() {
        XCTAssertFalse(PipelineUpgradeGuard.shouldReacquire(
            epochAtStart: 1,
            currentEpoch: 1,
            sourceStillBound: true,
            sourceAlreadyRunning: true
        ))
    }

    func test_rebindDuringUpgradeDoesNotRemoveNewSessionsDisplay() {
        XCTAssertFalse(PipelineUpgradeGuard.shouldRemoveOldDisplay(
            epochAtStart: 1,
            currentEpoch: 1,
            oldDisplayStillCurrent: false
        ))
    }
}

final class PipelineTeardownLedgerTests: XCTestCase {
    private typealias Ledger = PipelineTeardownLedger<String>

    private func decision(
        _ ledger: Ledger,
        epochAtStart: Int,
        bound: Bool = true,
        running: Bool = false,
        displayCurrent: Bool = true
    ) -> PipelineResumeDecision {
        ledger.resumeDecision(
            epochAtStart: epochAtStart,
            sourceStillBound: bound,
            sourceAlreadyRunning: running,
            oldDisplayStillCurrent: displayCurrent
        )
    }

    func test_normalUpgradeResumeMayAcquireAndRemoveOldDisplay() {
        var ledger = Ledger()
        let start = ledger.beginStop("capture-A")
        ledger.finishStop("capture-A")

        XCTAssertEqual(
            decision(ledger, epochAtStart: start),
            PipelineResumeDecision(mayAcquire: true, mayRemoveDisplay: true)
        )
    }

    func test_stopAllDuringUpgradeBlocksAcquireAndDisplayRemoval() {
        var ledger = Ledger()
        let start = ledger.beginStop("capture-A")

        _ = ledger.invalidateAll()

        XCTAssertEqual(
            decision(ledger, epochAtStart: start),
            PipelineResumeDecision(mayAcquire: false, mayRemoveDisplay: false)
        )
    }

    func test_invalidateAllReturnsMidTeardownStopsToWaitFor() {
        var ledger = Ledger()
        ledger.beginStop("capture-A")
        ledger.beginStop("capture-B")
        ledger.finishStop("capture-B")

        let toAwait = ledger.invalidateAll()

        XCTAssertEqual(toAwait, ["capture-A"])
        XCTAssertEqual(ledger.epoch, 1)
    }

    func test_finishAfterInvalidateClearsPendingStop() {
        var ledger = Ledger()
        ledger.beginStop("capture-A")
        _ = ledger.invalidateAll()
        ledger.finishStop("capture-A")
        XCTAssertTrue(ledger.pendingStops.isEmpty)
    }

    func test_releasedSourceBlocksAcquireButStillRemovesOwnDisplay() {
        var ledger = Ledger()
        let start = ledger.beginStop("capture-A")

        XCTAssertEqual(
            decision(ledger, epochAtStart: start, bound: false),
            PipelineResumeDecision(mayAcquire: false, mayRemoveDisplay: true)
        )
    }

    func test_rebindWithRunningPipelineBlocksAcquireAndNewDisplayRemoval() {
        var ledger = Ledger()
        let start = ledger.beginStop("capture-A")

        XCTAssertEqual(
            decision(ledger, epochAtStart: start, running: true, displayCurrent: false),
            PipelineResumeDecision(mayAcquire: false, mayRemoveDisplay: false)
        )
    }

    func test_restartAfterStopAllThenNewSessionStaysBlocked() {
        var ledger = Ledger()
        let start = ledger.beginStop("capture-A")
        _ = ledger.invalidateAll()
        _ = ledger.invalidateAll()

        XCTAssertFalse(decision(ledger, epochAtStart: start).mayAcquire)
    }
}
