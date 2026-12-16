import XCTest
@testable import DuetooCore

final class CaptureBackpressureTests: XCTestCase {
    func test_idle_acceptsSample_forImmediateEncode() {
        var policy = CaptureBackpressure()
        XCTAssertEqual(policy.onSampleArrived(), .encodeNow)
        XCTAssertEqual(policy.inFlightCount, 1)
        XCTAssertFalse(policy.hasPending)
    }

    func test_busy_keepsNewestAsPending_dropsOlderPending() {
        var policy = CaptureBackpressure()
        XCTAssertEqual(policy.onSampleArrived(), .encodeNow)
        XCTAssertEqual(policy.onSampleArrived(), .keepAsPending)
        XCTAssertEqual(policy.onSampleArrived(), .keepAsPending)
        XCTAssertEqual(policy.inFlightCount, 1)
        XCTAssertTrue(policy.hasPending)
    }

    func test_encodeFinished_withPending_startsNextEncode() {
        var policy = CaptureBackpressure()
        _ = policy.onSampleArrived()
        _ = policy.onSampleArrived()
        XCTAssertEqual(policy.onEncodeFinished(), .encodePending)
        XCTAssertEqual(policy.inFlightCount, 1)
        XCTAssertFalse(policy.hasPending)
    }

    func test_encodeFinished_withoutPending_goesIdle() {
        var policy = CaptureBackpressure()
        _ = policy.onSampleArrived()
        XCTAssertEqual(policy.onEncodeFinished(), .idle)
        XCTAssertEqual(policy.inFlightCount, 0)
        XCTAssertFalse(policy.hasPending)
    }

    func test_neverUnbounded_inFlightCappedAtOne() {
        var policy = CaptureBackpressure()
        XCTAssertEqual(CaptureBackpressure.maxInFlight, 1)
        for _ in 0..<20 {
            _ = policy.onSampleArrived()
        }
        XCTAssertLessThanOrEqual(policy.inFlightCount, CaptureBackpressure.maxInFlight)
        XCTAssertTrue(policy.hasPending)
    }

    func test_serializedCalls_remainConsistent() {
        // Pure value type: repeated serialize-style mutation must not grow
        // unbounded and must drain to idle after finishing pending work.
        var policy = CaptureBackpressure()
        _ = policy.onSampleArrived()
        _ = policy.onSampleArrived()
        XCTAssertEqual(policy.onEncodeFinished(), .encodePending)
        XCTAssertEqual(policy.onEncodeFinished(), .idle)
        XCTAssertEqual(policy.inFlightCount, 0)
        XCTAssertFalse(policy.hasPending)
    }

    func test_abandonPendingEncode_freesStuckInFlightSlot() {
        var policy = CaptureBackpressure()
        _ = policy.onSampleArrived()
        _ = policy.onSampleArrived()
        XCTAssertEqual(policy.onEncodeFinished(), .encodePending)
        policy.abandonPendingEncode()
        XCTAssertEqual(policy.inFlightCount, 0)
        XCTAssertFalse(policy.hasPending)
        XCTAssertEqual(policy.onSampleArrived(), .encodeNow)
    }

    func test_dropNewestWhileBusy_completionReturnsIdle() {
        var policy = CaptureBackpressure()
        XCTAssertEqual(policy.onSampleArrived(), .encodeNow)
        XCTAssertEqual(policy.onSampleArrived(), .keepAsPending)
        policy.dropNewestWhileBusy()
        XCTAssertFalse(policy.hasPending)
        XCTAssertEqual(policy.onEncodeFinished(), .idle)
        XCTAssertEqual(policy.inFlightCount, 0)
    }

    /// Spec 019 FR-019-10: a dropped/failed encode still finishes the frame,
    /// so the next sample encodes (no permanent freeze).
    func test_droppedFrameReleasesSlotAndNextSampleEncodes() {
        var policy = CaptureBackpressure()
        XCTAssertEqual(policy.onSampleArrived(), .encodeNow)
        XCTAssertEqual(policy.onSampleArrived(), .keepAsPending)
        policy.dropNewestWhileBusy()

        XCTAssertEqual(policy.onEncodeFinished(), .idle)
        XCTAssertEqual(policy.inFlightCount, 0)
        XCTAssertEqual(policy.onSampleArrived(), .encodeNow)
    }

    func test_neverFinishedEncodeKeepsDroppingUntilReset() {
        var policy = CaptureBackpressure()
        _ = policy.onSampleArrived()
        for _ in 0..<5 {
            XCTAssertEqual(policy.onSampleArrived(), .keepAsPending)
            policy.dropNewestWhileBusy()
        }
        policy = CaptureBackpressure()
        XCTAssertEqual(policy.onSampleArrived(), .encodeNow)
    }
}
