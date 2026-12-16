import XCTest
@testable import DuetooCore

/// Spec 019 BUG-2 end to end at policy level: backpressure + stall watchdog.
final class EncodeFrameGateTests: XCTestCase {
    private let second: UInt64 = 1_000_000_000

    private func startFrame(
        _ gate: inout EncodeFrameGate,
        at now: UInt64
    ) -> UInt64? {
        guard case .encode(let generation, _) = gate.onSample(nowNanos: now) else {
            return nil
        }
        return generation
    }

    func test_idleGateEncodesFirstSample() {
        var gate = EncodeFrameGate()
        guard case .encode(_, let recovered) = gate.onSample(nowNanos: 0) else {
            return XCTFail("expected encode")
        }
        XCTAssertFalse(recovered)
        XCTAssertEqual(gate.inFlightCount, 1)
    }

    func test_busyGateDropsSamplesUntilFrameFinishes() {
        var gate = EncodeFrameGate()
        let generation = startFrame(&gate, at: 0)
        XCTAssertEqual(gate.onSample(nowNanos: second / 10), .drop)
        XCTAssertEqual(gate.inFlightCount, 1)

        XCTAssertEqual(
            gate.onEncodeFinished(generation: generation ?? 0),
            .finished(.idle)
        )
        XCTAssertNotNil(startFrame(&gate, at: second / 5))
    }

    func test_droppedOrFailedEncodeStillFinishesAndStreamContinues() {
        var gate = EncodeFrameGate()
        let generation = startFrame(&gate, at: 0) ?? 0
        // VT error / nil sample / empty data all complete with empty payload;
        // the gate only sees "finished".
        _ = gate.onEncodeFinished(generation: generation)

        XCTAssertEqual(gate.inFlightCount, 0)
        guard case .encode = gate.onSample(nowNanos: second / 30) else {
            return XCTFail("next sample must encode after a dropped frame")
        }
    }

    func test_neverCompletingEncodeRecoversAfterTimeout() {
        var gate = EncodeFrameGate()
        let stuck = startFrame(&gate, at: 0) ?? 0
        XCTAssertEqual(gate.onSample(nowNanos: 1 * second), .drop)

        guard case .encode(let fresh, let recovered) =
                gate.onSample(nowNanos: 3 * second) else {
            return XCTFail("stalled encode must recover on the next sample")
        }
        XCTAssertTrue(recovered)
        XCTAssertNotEqual(fresh, stuck)
        XCTAssertEqual(gate.inFlightCount, 1)
    }

    func test_lateCompletionOfAbandonedFrameDoesNotReleaseNewerSlot() {
        var gate = EncodeFrameGate()
        let stuck = startFrame(&gate, at: 0) ?? 0
        let fresh = startFrame(&gate, at: 3 * second) ?? 0

        XCTAssertEqual(gate.onEncodeFinished(generation: stuck), .stale)
        XCTAssertEqual(gate.inFlightCount, 1)
        XCTAssertEqual(gate.onSample(nowNanos: 3 * second + 1), .drop)
        XCTAssertEqual(gate.onEncodeFinished(generation: fresh), .finished(.idle))
    }

    func test_shortEncodeIsNeverTreatedAsStalled() {
        var gate = EncodeFrameGate()
        _ = startFrame(&gate, at: 0)
        XCTAssertEqual(gate.onSample(nowNanos: 1_999_999_999), .drop)
    }

    func test_resetMakesPriorCompletionStaleAndFreesGate() {
        var gate = EncodeFrameGate()
        let generation = startFrame(&gate, at: 0) ?? 0

        gate.reset()

        XCTAssertEqual(gate.inFlightCount, 0)
        XCTAssertEqual(gate.onEncodeFinished(generation: generation), .stale)
        XCTAssertNotNil(startFrame(&gate, at: second))
    }

    func test_abandonPendingEncodeFreesTheSlot() {
        var gate = EncodeFrameGate()
        _ = startFrame(&gate, at: 0)
        gate.abandonPendingEncode()
        XCTAssertEqual(gate.inFlightCount, 0)
    }

    func test_neverMoreThanOneEncodeInFlight() {
        var gate = EncodeFrameGate()
        var encoded = 0
        for step in 0..<50 {
            if case .encode = gate.onSample(nowNanos: UInt64(step) * second / 600) {
                encoded += 1
            }
        }
        XCTAssertEqual(encoded, 1)
        XCTAssertLessThanOrEqual(gate.inFlightCount, CaptureBackpressure.maxInFlight)
    }
}
