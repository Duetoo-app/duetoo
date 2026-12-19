import XCTest
@testable import DuetooCore

/// Spec 029 slice 5: T-29-23 and the bulk arbiter, T-29-22.
final class ControlLinkHealthTests: XCTestCase {
    func test_snapshotFollowsVideoSendAndConfirmEvents() {
        let ledger = SendAccountingLedger()
        XCTAssertEqual(ControlLinkHealth(accounting: ledger, now: 0).oldestUnconfirmedVideoSendAge, nil)
        let first = ledger.didHandOff(bytes: 1_000, kind: .video, now: 100)
        let second = ledger.didHandOff(bytes: 2_000, kind: .video, now: 140)
        var health = ControlLinkHealth(accounting: ledger, now: 200)
        XCTAssertEqual(health.oldestUnconfirmedVideoSendAge, 100)
        XCTAssertEqual(health.bytesInFlight, 3_000)
        XCTAssertEqual(health.bulkBytesInFlight, 0)
        ledger.didConfirm(first)
        health = ControlLinkHealth(accounting: ledger, now: 200)
        XCTAssertEqual(health.oldestUnconfirmedVideoSendAge, 60)
        XCTAssertEqual(health.bytesInFlight, 2_000)
        ledger.didConfirm(second)
        health = ControlLinkHealth(accounting: ledger, now: 200)
        XCTAssertNil(health.oldestUnconfirmedVideoSendAge)
        XCTAssertEqual(health.bytesInFlight, 0)
    }

    func test_bulkBytesAreCountedInFlightAndSeparately() {
        let ledger = SendAccountingLedger()
        let bulk = ledger.didHandOff(bytes: 30_000, kind: .bulk, now: 0)
        _ = ledger.didHandOff(bytes: 500, kind: .other, now: 0)
        let health = ControlLinkHealth(accounting: ledger, now: 10)
        XCTAssertEqual(health.bytesInFlight, 30_500)
        XCTAssertEqual(health.bulkBytesInFlight, 30_000)
        XCTAssertNil(health.oldestUnconfirmedVideoSendAge)
        ledger.didConfirm(bulk)
        XCTAssertEqual(ControlLinkHealth(accounting: ledger, now: 10).bulkBytesInFlight, 0)
    }

    func test_confirmingAnUnknownTokenIsIgnored() {
        let ledger = SendAccountingLedger()
        ledger.didConfirm(99)
        XCTAssertEqual(ControlLinkHealth(accounting: ledger, now: 0).bytesInFlight, 0)
    }

    func test_writerQueueAgeTracksTheOldestUnwrittenRecord() {
        let ledger = SendAccountingLedger()
        XCTAssertNil(ControlLinkHealth(accounting: ledger, now: 0).writerQueueAge)
        let first = ledger.didQueue(now: 10)
        _ = ledger.didQueue(now: 30)
        XCTAssertEqual(ControlLinkHealth(accounting: ledger, now: 50).writerQueueAge, 40)
        ledger.didWrite(first)
        XCTAssertEqual(ControlLinkHealth(accounting: ledger, now: 50).writerQueueAge, 20)
    }

    func test_thresholdComesFromTheBuilderAndIdleIsEmpty() {
        let health = ControlLinkHealth(accounting: SendAccountingLedger(), now: 0, videoStallThreshold: 250)
        XCTAssertEqual(health.videoStallThreshold, 250)
        XCTAssertEqual(ControlLinkHealth.idle.bytesInFlight, 0)
        XCTAssertEqual(ControlLinkHealth.idle.videoStallThreshold, 500)
    }
}

final class BulkArbiterTests: XCTestCase {
    func test_onlyOneBulkRecordIsInFlightAcrossSessions() {
        let arbiter = BulkArbiter()
        let a = arbiter.register()
        let b = arbiter.register()
        XCTAssertTrue(arbiter.acquire(session: a, now: 0))
        XCTAssertFalse(arbiter.acquire(session: b, now: 0))
        XCTAssertEqual(arbiter.holder, a)
        arbiter.release(session: a)
        XCTAssertTrue(arbiter.acquire(session: b, now: 1))
    }

    func test_turnsRotateRoundRobinWhenBothKeepAsking() {
        let arbiter = BulkArbiter()
        let a = arbiter.register()
        let b = arbiter.register()
        var order: [Int] = []
        for time in 0..<6 {
            for session in [a, b] where arbiter.acquire(session: session, now: time) {
                order.append(session)
                arbiter.release(session: session)
            }
        }
        XCTAssertEqual(order, [a, b, a, b, a, b, a, b, a, b, a, b])
    }

    func test_aSessionThatDoesNotAskIsSkippedNotBlocking() {
        let arbiter = BulkArbiter()
        let a = arbiter.register()
        let silent = arbiter.register()
        let c = arbiter.register()
        _ = silent
        XCTAssertTrue(arbiter.acquire(session: a, now: 1000))
        arbiter.release(session: a)
        XCTAssertTrue(arbiter.acquire(session: c, now: 1001))
        XCTAssertEqual(arbiter.holder, c)
    }

    func test_aWaitingSessionGetsTheNextTurnBeforeTheReleasingOneAsksAgain() {
        let arbiter = BulkArbiter()
        let a = arbiter.register()
        let b = arbiter.register()
        XCTAssertTrue(arbiter.acquire(session: a, now: 0))
        XCTAssertFalse(arbiter.acquire(session: b, now: 1))
        arbiter.release(session: a)
        XCTAssertFalse(arbiter.acquire(session: a, now: 2))
        XCTAssertTrue(arbiter.acquire(session: b, now: 3))
    }

    func test_aStalledHolderLosesItsTurnAfterTheTimeout() {
        let arbiter = BulkArbiter(requestTTL: 100, turnTimeout: 1_000)
        let a = arbiter.register()
        let b = arbiter.register()
        XCTAssertTrue(arbiter.acquire(session: a, now: 0))
        XCTAssertFalse(arbiter.acquire(session: b, now: 999))
        XCTAssertTrue(arbiter.acquire(session: b, now: 1_000))
        XCTAssertEqual(arbiter.holder, b)
    }

    func test_unregisteringTheHolderFreesTheTurn() {
        let arbiter = BulkArbiter()
        let a = arbiter.register()
        let b = arbiter.register()
        XCTAssertTrue(arbiter.acquire(session: a, now: 0))
        arbiter.unregister(a)
        XCTAssertNil(arbiter.holder)
        XCTAssertTrue(arbiter.acquire(session: b, now: 1))
    }

    func test_releaseFromANonHolderIsIgnoredAndUnknownSessionsNeverAcquire() {
        let arbiter = BulkArbiter()
        let a = arbiter.register()
        XCTAssertTrue(arbiter.acquire(session: a, now: 0))
        arbiter.release(session: 999)
        XCTAssertEqual(arbiter.holder, a)
        XCTAssertFalse(arbiter.acquire(session: 999, now: 1))
    }
}
