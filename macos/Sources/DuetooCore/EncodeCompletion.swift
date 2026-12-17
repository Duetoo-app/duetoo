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
        skipReason(
            status: status,
            hasSampleBuffer: hasSampleBuffer,
            extracted: extracted
        ) == nil ? extracted : Data()
    }

    /// Human-readable reason when the output carries no frame, else nil.
    public static func skipReason(
        status: Int32,
        hasSampleBuffer: Bool,
        extracted: Data
    ) -> String? {
        if status != 0 { return "encoder error status=\(status)" }
        if !hasSampleBuffer { return "frame dropped by encoder" }
        if extracted.isEmpty { return "encoder output had no data" }
        return nil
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

    /// Arms the slot for the next frame. A previously armed completion that
    /// never fired is abandoned (its token becomes stale).
    public func arm(_ completion: @escaping (Data) -> Void) -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        nextToken &+= 1
        if nextToken == 0 { nextToken = 1 }
        armedToken = nextToken
        self.completion = completion
        return nextToken
    }

    /// Runs the armed completion once. Returns false for stale or repeated
    /// tokens. The completion runs outside the lock.
    @discardableResult
    public func complete(token: UInt64, with data: Data) -> Bool {
        lock.lock()
        guard let pending = completion, armedToken == token else {
            lock.unlock()
            return false
        }
        completion = nil
        armedToken = 0
        lock.unlock()
        pending(data)
        return true
    }
}

/// Generation-based watchdog for the single in-flight encode.
///
/// If the encoder never reports back, the capture side abandons the frame,
/// bumps the generation and keeps streaming; the abandoned frame's late
/// completion is rejected by `finish`.
public struct InFlightEncodeTracker: Equatable {
    public static let defaultTimeoutNanos: UInt64 = 2_000_000_000

    private var generation: UInt64 = 0
    private var startedAt: UInt64?

    public init() {}

    public var isActive: Bool { startedAt != nil }

    /// Marks a new encode in flight and returns its generation.
    public mutating func begin(nowNanos: UInt64) -> UInt64 {
        generation &+= 1
        startedAt = nowNanos
        return generation
    }

    /// True when `generation` is the frame currently in flight.
    public mutating func finish(generation finished: UInt64) -> Bool {
        guard startedAt != nil, finished == generation else { return false }
        startedAt = nil
        return true
    }

    public func isStalled(
        nowNanos: UInt64,
        timeoutNanos: UInt64 = InFlightEncodeTracker.defaultTimeoutNanos
    ) -> Bool {
        guard let startedAt else { return false }
        return nowNanos &- startedAt >= timeoutNanos
    }

    /// Gives up on the in-flight frame; its late completion becomes stale.
    public mutating func abandon() {
        guard startedAt != nil else { return }
        generation &+= 1
        startedAt = nil
    }
}
