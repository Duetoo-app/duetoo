import Foundation

/// Capture→encode admission gate: backpressure (one in flight) plus the
/// stall watchdog, as one pure decision unit (Spec 019 BUG-2).
public struct EncodeFrameGate: Equatable {
    public enum SampleDecision: Equatable {
        case encode(generation: UInt64, recoveredStall: Bool)
        case drop
    }

    public enum FinishDecision: Equatable {
        case stale
        case finished(CaptureBackpressureDecision)
    }

    private var backpressure = CaptureBackpressure()
    private var tracker = InFlightEncodeTracker()

    public init() {}

    public var inFlightCount: Int { backpressure.inFlightCount }

    /// Admits or drops a sample. A stalled in-flight encode is abandoned
    /// first, so the stream recovers on the next sample (no Stop/Start).
    public mutating func onSample(nowNanos: UInt64) -> SampleDecision {
        let recovered = recoverIfStalled(nowNanos: nowNanos)
        switch backpressure.onSampleArrived() {
        case .encodeNow:
            let generation = tracker.begin(nowNanos: nowNanos)
            return .encode(generation: generation, recoveredStall: recovered)
        case .keepAsPending:
            backpressure.dropNewestWhileBusy()
            return .drop
        case .encodePending, .idle:
            return .drop
        }
    }

    public mutating func onEncodeFinished(generation: UInt64) -> FinishDecision {
        guard tracker.finish(generation: generation) else { return .stale }
        return .finished(backpressure.onEncodeFinished())
    }

    public mutating func abandonPendingEncode() {
        backpressure.abandonPendingEncode()
    }

    /// Capture stopped: forget everything; late completions become stale.
    public mutating func reset() {
        tracker.abandon()
        backpressure = CaptureBackpressure()
    }

    private mutating func recoverIfStalled(nowNanos: UInt64) -> Bool {
        guard backpressure.inFlightCount > 0,
              tracker.isStalled(nowNanos: nowNanos) else { return false }
        reset()
        return true
    }
}
