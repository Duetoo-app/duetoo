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

    public init() {}

    public var inFlightCount: Int { 0 }

    public mutating func onSample(nowNanos: UInt64) -> SampleDecision {
        .drop
    }

    public mutating func onEncodeFinished(generation: UInt64) -> FinishDecision {
        .stale
    }

    public mutating func abandonPendingEncode() {}

    /// Capture stopped: forget everything; late completions become stale.
    public mutating func reset() {}
}
