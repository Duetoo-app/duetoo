import Foundation

/// Pure send-ack liveness policy: if a broadcast send does not complete
/// within `timeoutNanoseconds`, the receiver is treated as timed out.
public struct SendAckWatchdog: Equatable {
    public var timeoutNanoseconds: UInt64

    public init(timeoutNanoseconds: UInt64 = 10_000_000_000) {
        self.timeoutNanoseconds = timeoutNanoseconds
    }

    /// True when `now` is at least `timeoutNanoseconds` after `startedAt`
    /// (monotonic nanosecond ticks from the host clock).
    public func isTimedOut(startedAt: UInt64, now: UInt64) -> Bool {
        now &- startedAt >= timeoutNanoseconds
    }
}
