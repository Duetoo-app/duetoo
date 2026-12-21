import XCTest
@testable import DuetooCore

/// Spec 029 slice 5: T-29-11 (scheduler, class table, seal at dequeue).
final class SendSchedulerTests: XCTestCase {
    private let idle = ControlLinkHealth.idle
    private var scheduler = SendScheduler()

    override func setUp() {
        scheduler = SendScheduler()
    }

    private func item(
        _ id: Int,
        _ sendClass: SendClass,
        bytes: Int = 100,
        at time: Int = 0,
        expiresAfter: Int? = nil
    ) -> ScheduledSend {
        ScheduledSend(
            id: id, sendClass: sendClass, byteCount: bytes,
            enqueuedAt: time, expiresAfter: expiresAfter
        )
    }

    private func drainIds(now: Int, health: ControlLinkHealth? = nil) -> [Int] {
        var ids: [Int] = []
        while let next = scheduler.dequeue(now: now, health: health ?? idle) { ids.append(next.id) }
        return ids
    }

    // MARK: priority and gating

    func test_strictPriorityAcrossClassesAndFifoWithinAClass() {
        for (id, sendClass) in [
            (1, SendClass.bulk), (2, .interactive), (3, .realtime), (4, .touch),
            (5, .legacyControl), (6, .interactive), (7, .realtime)
        ] {
            XCTAssertTrue(scheduler.enqueue(item(id, sendClass)))
        }
        XCTAssertEqual(drainIds(now: 1), [5, 4, 3, 7, 2, 6, 1])
        XCTAssertTrue(scheduler.isEmpty)
    }

    func test_bulkWaitsWhileAnythingAboveItWaits() {
        _ = scheduler.enqueue(item(1, .bulk))
        _ = scheduler.enqueue(item(2, .realtime))
        XCTAssertEqual(scheduler.dequeue(now: 1, health: idle)?.id, 2)
        XCTAssertEqual(scheduler.dequeue(now: 1, health: idle)?.id, 1)
    }

    func test_bulkIsHeldAtTheHighWaterMark() {
        _ = scheduler.enqueue(item(1, .bulk))
        var health = idle
        health.bytesInFlight = SendSchedulerConfig.standard.highWaterBytes
        XCTAssertNil(scheduler.dequeue(now: 1, health: health))
        health.bytesInFlight = SendSchedulerConfig.standard.highWaterBytes - 1
        XCTAssertEqual(scheduler.dequeue(now: 1, health: health)?.id, 1)
    }

    func test_interactiveAndRealtimeAreNotGatedByHighWaterOrVideoHealth() {
        _ = scheduler.enqueue(item(1, .interactive))
        _ = scheduler.enqueue(item(2, .realtime))
        var health = idle
        health.bytesInFlight = 10_000_000
        health.oldestUnconfirmedVideoSendAge = 10_000
        XCTAssertEqual(drainIds(now: 1, health: health), [2, 1])
    }

    func test_bulkRecordsOverTheCapAreRefusedAtEnqueue() {
        XCTAssertTrue(scheduler.enqueue(item(1, .bulk, bytes: 32 * 1024)))
        XCTAssertFalse(scheduler.enqueue(item(2, .bulk, bytes: 32 * 1024 + 1)))
        XCTAssertEqual(scheduler.waitingCount, 1)
    }

    func test_bulkIsHeldWhenTheOldestVideoSendIsStalled() {
        _ = scheduler.enqueue(item(1, .bulk))
        var health = idle
        health.oldestUnconfirmedVideoSendAge = health.videoStallThreshold
        XCTAssertNil(scheduler.dequeue(now: 1, health: health))
        health.oldestUnconfirmedVideoSendAge = health.videoStallThreshold - 1
        XCTAssertEqual(scheduler.dequeue(now: 1, health: health)?.id, 1)
    }

    func test_bulkTurnIsAskedOnlyAfterLocalGatingPasses() {
        _ = scheduler.enqueue(item(1, .bulk))
        var asked = 0
        var blocked = idle
        blocked.bytesInFlight = 1_000_000
        XCTAssertNil(scheduler.dequeue(now: 1, health: blocked, bulkTurn: { asked += 1; return true }))
        XCTAssertEqual(asked, 0)
        XCTAssertNil(scheduler.dequeue(now: 1, health: idle, bulkTurn: { asked += 1; return false }))
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(scheduler.waitingCount, 1)
        XCTAssertEqual(scheduler.dequeue(now: 1, health: idle, bulkTurn: { true })?.id, 1)
    }

    func test_withoutAnArbiterTheOrderIsIdenticalToAnAlwaysYesArbiter() {
        func order(_ turn: (() -> Bool)?) -> [Int] {
            let local = SendScheduler()
            for (id, sendClass) in [(1, SendClass.bulk), (2, .interactive), (3, .bulk), (4, .realtime)] {
                _ = local.enqueue(ScheduledSend(id: id, sendClass: sendClass, byteCount: 10, enqueuedAt: 0))
            }
            var ids: [Int] = []
            while let next = local.dequeue(now: 1, health: .idle, bulkTurn: turn) { ids.append(next.id) }
            return ids
        }
        XCTAssertEqual(order(nil), order({ true }))
    }

    // MARK: starvation guards

    func test_p3GuardAllowsOneInteractiveItemPer100msUnderABusyRealtimeQueue() {
        for id in 100..<140 { _ = scheduler.enqueue(item(id, .realtime)) }
        _ = scheduler.enqueue(item(1, .interactive, at: 0))
        _ = scheduler.enqueue(item(2, .interactive, at: 0))
        XCTAssertEqual(scheduler.dequeue(now: 99, health: idle)?.id, 100)
        XCTAssertEqual(scheduler.dequeue(now: 100, health: idle)?.id, 1)
        XCTAssertEqual(scheduler.dequeue(now: 150, health: idle)?.id, 101)
        XCTAssertEqual(scheduler.dequeue(now: 199, health: idle)?.id, 102)
        XCTAssertEqual(scheduler.dequeue(now: 200, health: idle)?.id, 2)
    }

    func test_bulkStarvationGuardGrantsOneRecordPer250msWhenRealtimeIsFresh() {
        _ = scheduler.enqueue(item(100, .realtime, at: 250))
        _ = scheduler.enqueue(item(101, .realtime, at: 250))
        _ = scheduler.enqueue(item(1, .bulk, at: 0))
        _ = scheduler.enqueue(item(2, .bulk, at: 0))
        XCTAssertEqual(scheduler.dequeue(now: 249, health: idle)?.id, 100)
        XCTAssertEqual(scheduler.dequeue(now: 250, health: idle)?.id, 1)
        XCTAssertEqual(scheduler.dequeue(now: 300, health: idle)?.id, 101)
        _ = scheduler.enqueue(item(110, .realtime, at: 500))
        XCTAssertEqual(scheduler.dequeue(now: 500, health: idle)?.id, 2)
    }

    func test_bulkStarvationGuardDoesNotFireWhenRealtimeItselfIsWaitingLong() {
        _ = scheduler.enqueue(item(100, .realtime, at: 0))
        _ = scheduler.enqueue(item(1, .bulk, at: 0))
        XCTAssertEqual(scheduler.dequeue(now: 300, health: idle)?.id, 100)
    }

    // MARK: seal at dequeue and expiry

    func test_sealingHappensAtDequeueSoCounterOrderEqualsWireOrder() {
        _ = scheduler.enqueue(item(30, .interactive))
        _ = scheduler.enqueue(item(10, .realtime))
        _ = scheduler.enqueue(item(20, .legacyControl))
        var counter = 0
        var sealed: [(id: Int, counter: Int)] = []
        let wire = scheduler.drain(now: 1, health: idle) { send -> Int? in
            counter += 1
            sealed.append((send.id, counter))
            return send.id
        }
        XCTAssertEqual(wire, [20, 10, 30])
        XCTAssertEqual(sealed.map(\.id), wire)
        XCTAssertEqual(sealed.map(\.counter), [1, 2, 3])
    }

    func test_expiredItemsAreDroppedBeforeSealingAndConsumeNoCounter() {
        _ = scheduler.enqueue(item(1, .interactive, at: 0, expiresAfter: 50))
        _ = scheduler.enqueue(item(2, .interactive, at: 0))
        var counter = 0
        let wire = scheduler.drain(now: 60, health: idle) { send -> Int? in
            counter += 1
            return send.id
        }
        XCTAssertEqual(wire, [2])
        XCTAssertEqual(counter, 1)
        XCTAssertEqual(scheduler.expiredCount, 1)
    }

    func test_drainLimitStopsAfterTheRequestedNumberOfItems() {
        for id in 1...5 { _ = scheduler.enqueue(item(id, .interactive)) }
        let first = scheduler.drain(now: 1, health: idle, limit: 2) { $0.id }
        XCTAssertEqual(first, [1, 2])
        XCTAssertEqual(scheduler.waitingCount, 3)
    }

    func test_aSealerThatDeclinesDropsTheItemWithoutBlockingTheQueue() {
        _ = scheduler.enqueue(item(1, .interactive))
        _ = scheduler.enqueue(item(2, .interactive))
        let wire = scheduler.drain(now: 1, health: idle) { $0.id == 1 ? nil : $0.id }
        XCTAssertEqual(wire, [2])
    }

    // MARK: class table (T-29-11)

    private func classify(
        _ message: ControlMessage,
        priority: ControlPriority? = .interactive,
        streamClass: SendClass? = nil,
        realtimeStreamOpen: Bool = false
    ) -> SendClass {
        SendClassifier.classify(
            message, priority: priority, streamClass: streamClass,
            realtimeStreamOpen: realtimeStreamOpen
        )
    }

    func test_realtimeFlagIsHonoredOnlyForARealtimeDescriptor() {
        let message = ControlMessage(flags: [.realtime], capabilityId: 0x10, messageType: 1, streamId: 2)
        XCTAssertEqual(classify(message, priority: .realtime), .realtime)
        XCTAssertEqual(classify(message, priority: .interactive), .interactive)
        let flow = ControlMessage(flags: [.realtime, .flowControlled], capabilityId: 0x10, messageType: 1, streamId: 2)
        XCTAssertEqual(classify(flow, priority: .realtime), .realtime)
        XCTAssertEqual(classify(flow, priority: .bulk), .bulk)
    }

    func test_flowControlledWithoutRealtimeIsBulkAndPlainMessagesAreInteractive() {
        let flow = ControlMessage(flags: [.flowControlled], capabilityId: 0x10, messageType: 1, streamId: 2)
        XCTAssertEqual(classify(flow, priority: .bulk), .bulk)
        XCTAssertEqual(classify(ControlMessage(capabilityId: 0x10, messageType: 1), priority: .bulk), .interactive)
    }

    func test_coreMessagesNamingAStreamFollowThatStreamsClass() {
        for message in [
            ControlMessage.credit(streamId: 4, bytes: 10),
            ControlMessage.streamReset(streamId: 4, code: 1),
            ControlMessage.streamClose(streamId: 4)
        ] {
            XCTAssertEqual(classify(message, priority: nil, streamClass: .bulk), .bulk)
            XCTAssertEqual(classify(message, priority: nil, streamClass: .realtime), .realtime)
            XCTAssertEqual(classify(message, priority: nil, streamClass: nil), .interactive)
        }
    }

    func test_connectionCreditIsRealtimeOnlyWhileARealtimeStreamIsOpen() {
        let credit = ControlMessage.credit(streamId: 0, bytes: 10)
        XCTAssertEqual(classify(credit, priority: nil, realtimeStreamOpen: true), .realtime)
        XCTAssertEqual(classify(credit, priority: nil, realtimeStreamOpen: false), .interactive)
    }

    func test_endStreamOnBulkCapabilityStaysBulkSoFinishNeverOvertakesData() {
        let finish = ControlMessage(flags: [.endStream], capabilityId: 0x10, messageType: 6, streamId: 2)
        XCTAssertEqual(classify(finish, priority: .bulk), .bulk)
        XCTAssertEqual(classify(finish, priority: nil, streamClass: .bulk), .bulk)
        XCTAssertEqual(classify(finish, priority: .interactive), .interactive)
    }

    func test_pingPongCapsAndStreamlessErrorsAreInteractive() {
        XCTAssertEqual(classify(.ping(token: 1), priority: nil), .interactive)
        XCTAssertEqual(classify(.pong(token: 1), priority: nil), .interactive)
    }
}
