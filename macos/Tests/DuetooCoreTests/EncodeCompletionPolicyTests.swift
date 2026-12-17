import XCTest
@testable import DuetooCore

final class EncodeCompletionPolicyTests: XCTestCase {
    private let frame = Data([0, 0, 0, 1, 0x65])

    func test_vtErrorStillCompletesWithEmptyPayload() {
        let payload = EncodeOutputPolicy.payload(
            status: -12_902,
            hasSampleBuffer: true,
            extracted: frame
        )
        XCTAssertTrue(payload.isEmpty)
        XCTAssertNotNil(EncodeOutputPolicy.skipReason(
            status: -12_902,
            hasSampleBuffer: true,
            extracted: frame
        ))
    }

    func test_droppedNilSampleBufferStillCompletesWithEmptyPayload() {
        let payload = EncodeOutputPolicy.payload(
            status: 0,
            hasSampleBuffer: false,
            extracted: Data()
        )
        XCTAssertTrue(payload.isEmpty)
        XCTAssertNotNil(EncodeOutputPolicy.skipReason(
            status: 0,
            hasSampleBuffer: false,
            extracted: Data()
        ))
    }

    func test_emptyExtractedDataStillCompletesWithoutPayload() {
        let payload = EncodeOutputPolicy.payload(
            status: 0,
            hasSampleBuffer: true,
            extracted: Data()
        )
        XCTAssertTrue(payload.isEmpty)
        XCTAssertNotNil(EncodeOutputPolicy.skipReason(
            status: 0,
            hasSampleBuffer: true,
            extracted: Data()
        ))
    }

    func test_successfulEncodeForwardsPayloadUntouched() {
        XCTAssertEqual(
            EncodeOutputPolicy.payload(
                status: 0,
                hasSampleBuffer: true,
                extracted: frame
            ),
            frame
        )
        XCTAssertNil(EncodeOutputPolicy.skipReason(
            status: 0,
            hasSampleBuffer: true,
            extracted: frame
        ))
    }

    func test_errorStatusWinsOverNonEmptyData() {
        XCTAssertTrue(EncodeOutputPolicy.payload(
            status: 1,
            hasSampleBuffer: false,
            extracted: frame
        ).isEmpty)
    }

    func test_skipReasonsDistinguishTheThreeCauses() {
        let reasons = [
            EncodeOutputPolicy.skipReason(
                status: 5, hasSampleBuffer: true, extracted: frame
            ),
            EncodeOutputPolicy.skipReason(
                status: 0, hasSampleBuffer: false, extracted: Data()
            ),
            EncodeOutputPolicy.skipReason(
                status: 0, hasSampleBuffer: true, extracted: Data()
            ),
        ].compactMap { $0 }
        XCTAssertEqual(Set(reasons).count, 3)
    }
}

final class EncodeCompletionSlotTests: XCTestCase {
    func test_completionRunsExactlyOnce() {
        let slot = EncodeCompletionSlot()
        var received: [Data] = []
        let token = slot.arm { received.append($0) }

        XCTAssertTrue(slot.complete(token: token, with: Data([1])))
        XCTAssertFalse(slot.complete(token: token, with: Data([2])))

        XCTAssertEqual(received, [Data([1])])
        XCTAssertFalse(slot.isArmed)
    }

    func test_completeWithoutArmDoesNothing() {
        let slot = EncodeCompletionSlot()
        XCTAssertFalse(slot.complete(token: 1, with: Data()))
    }

    func test_staleTokenCannotCompleteNewerFrame() {
        let slot = EncodeCompletionSlot()
        var received: [String] = []
        let first = slot.arm { _ in received.append("first") }
        let second = slot.arm { _ in received.append("second") }

        XCTAssertNotEqual(first, second)
        XCTAssertFalse(slot.complete(token: first, with: Data()))
        XCTAssertTrue(slot.isArmed)
        XCTAssertTrue(slot.complete(token: second, with: Data()))
        XCTAssertEqual(received, ["second"])
    }

    func test_tokensAreNeverZero() {
        let slot = EncodeCompletionSlot()
        XCTAssertNotEqual(slot.arm { _ in }, 0)
    }

    func test_emptyPayloadStillInvokesCompletion() {
        let slot = EncodeCompletionSlot()
        var called = false
        let token = slot.arm { data in
            called = true
            XCTAssertTrue(data.isEmpty)
        }
        XCTAssertTrue(slot.complete(token: token, with: Data()))
        XCTAssertTrue(called)
    }

    func test_rearmAfterCompletionWorks() {
        let slot = EncodeCompletionSlot()
        var count = 0
        for _ in 0..<3 {
            let token = slot.arm { _ in count += 1 }
            XCTAssertTrue(slot.complete(token: token, with: Data()))
        }
        XCTAssertEqual(count, 3)
    }
}

final class InFlightEncodeTrackerTests: XCTestCase {
    private let second: UInt64 = 1_000_000_000

    func test_finishAcceptsOnlyTheCurrentGenerationOnce() {
        var tracker = InFlightEncodeTracker()
        let generation = tracker.begin(nowNanos: 0)

        XCTAssertTrue(tracker.isActive)
        XCTAssertTrue(tracker.finish(generation: generation))
        XCTAssertFalse(tracker.finish(generation: generation))
        XCTAssertFalse(tracker.isActive)
    }

    func test_stalledOnlyAfterTimeoutWhileActive() {
        var tracker = InFlightEncodeTracker()
        XCTAssertFalse(tracker.isStalled(nowNanos: 10 * second))

        _ = tracker.begin(nowNanos: second)
        XCTAssertFalse(tracker.isStalled(nowNanos: second + 1_999_999_999))
        XCTAssertTrue(tracker.isStalled(nowNanos: 3 * second))
    }

    func test_defaultTimeoutIsTwoSeconds() {
        XCTAssertEqual(InFlightEncodeTracker.defaultTimeoutNanos, 2 * second)
    }

    func test_abandonedFrameLateCompletionIsIgnored() {
        var tracker = InFlightEncodeTracker()
        let stale = tracker.begin(nowNanos: 0)
        tracker.abandon()
        let fresh = tracker.begin(nowNanos: 5 * second)

        XCTAssertNotEqual(stale, fresh)
        XCTAssertFalse(tracker.finish(generation: stale))
        XCTAssertTrue(tracker.isActive)
        XCTAssertTrue(tracker.finish(generation: fresh))
    }

    func test_abandonWhenIdleKeepsTrackerIdle() {
        var tracker = InFlightEncodeTracker()
        tracker.abandon()
        XCTAssertFalse(tracker.isActive)
        XCTAssertFalse(tracker.isStalled(nowNanos: 100 * second))
    }
}
