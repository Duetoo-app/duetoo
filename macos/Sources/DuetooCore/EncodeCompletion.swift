import Foundation

/// Decides what a VideoToolbox output callback means for the in-flight frame.
///
/// Every submitted frame must finish exactly once or capture backpressure
/// keeps its single in-flight slot forever (Spec 019 BUG-2).
public enum EncodeOutputPolicy {
    /// Payload to hand to the frame's completion. Empty means "frame produced
    /// nothing to send"; it still releases the backpressure slot.
    public static func payload(
        status: Int32,
        hasSampleBuffer: Bool,
        extracted: Data
    ) -> Data {
        extracted
    }

    /// Human-readable reason when the output carries no frame, else nil.
    public static func skipReason(
        status: Int32,
        hasSampleBuffer: Bool,
        extracted: Data
    ) -> String? {
        nil
    }
}

/// Exactly-once completion bookkeeping for one in-flight encode.
///
/// `arm` returns a token that travels with the frame (VT source refcon). A
/// completion for any token other than the armed one is ignored, so a late
/// callback can never release a newer frame's slot.
public final class EncodeCompletionSlot {
    private let lock = NSLock()
    private var armedToken: UInt64 = 0
    private var nextToken: UInt64 = 0
    private var completion: ((Data) -> Void)?

    public init() {}

    public var isArmed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return completion != nil
    }

    public func arm(_ completion: @escaping (Data) -> Void) -> UInt64 {
        0
    }

    @discardableResult
    public func complete(token: UInt64, with data: Data) -> Bool {
        false
    }
}

/// Generation-based watchdog for the single in-flight encode.
///
/// If the encoder never reports back, the capture side abandons the frame,
/// bumps the generation and keeps streaming; the abandoned frame's late
/// completion is rejected by `finish`.
public struct InFlightEncodeTracker: Equatable {
    public static let defaultTimeoutNanos: UInt64 = 2_000_000_000

    public init() {}

    public var isActive: Bool { false }

    public mutating func begin(nowNanos: UInt64) -> UInt64 {
        0
    }

    public mutating func finish(generation: UInt64) -> Bool {
        false
    }

    public func isStalled(
        nowNanos: UInt64,
        timeoutNanos: UInt64 = InFlightEncodeTracker.defaultTimeoutNanos
    ) -> Bool {
        false
    }

    public mutating func abandon() {}
}
