import Foundation

/// Decision returned by the capture/encode backpressure policy.
public enum CaptureBackpressureDecision: Equatable {
    /// Encode this sample immediately (an in-flight slot was free).
    case encodeNow
    /// Encode is busy; keep this sample as the newest pending (drop older).
    case keepAsPending
    /// Encode finished and a pending sample should start now.
    case encodePending
    /// Encode finished and nothing is pending.
    case idle
}

/// Pure backpressure for the capture→encode path (Spec 013 Decision 4).
///
/// At most one encode is in flight. When a new sample arrives while busy,
/// the older pending sample is dropped and the newest is kept. Never blocks
/// waiting for TCP.
public struct CaptureBackpressure: Equatable {
    public static let maxInFlight = 1

    private var inFlight = 0
    private var pending = false

    public init() {}

    public var inFlightCount: Int { inFlight }
    public var hasPending: Bool { pending }

    public mutating func onSampleArrived() -> CaptureBackpressureDecision {
        if inFlight < Self.maxInFlight {
            inFlight += 1
            return .encodeNow
        }
        pending = true
        return .keepAsPending
    }

    public mutating func onEncodeFinished() -> CaptureBackpressureDecision {
        if pending {
            pending = false
            // Still one in flight: the pending sample starts immediately.
            return .encodePending
        }
        inFlight = max(0, inFlight - 1)
        return .idle
    }
}
