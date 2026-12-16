import Foundation

/// Serialises Start after Stop (Spec 019, Bean round 4).
///
/// While a teardown is in flight a Start request is parked, and replayed once
/// the last teardown finishes, so a new session can never share the hub or
/// displays that the old session's teardown is still removing.
public struct DeferredStartGate<Request: Equatable> {
    public enum Decision: Equatable {
        case startNow
        case deferred
    }

    public private(set) var teardownsInFlight = 0
    public private(set) var pendingStart: Request?

    public init() {}

    public var isTearingDown: Bool { teardownsInFlight > 0 }

    public mutating func beginTeardown() {
        teardownsInFlight += 1
    }

    /// The latest parked request wins.
    public mutating func requestStart(_ request: Request) -> Decision {
        guard isTearingDown else { return .startNow }
        pendingStart = request
        return .deferred
    }

    /// A newer Stop supersedes a Start that was waiting for teardown.
    public mutating func cancelPendingStart() {
        pendingStart = nil
    }

    /// Returns the parked Start once no teardown remains.
    public mutating func endTeardown() -> Request? {
        teardownsInFlight = max(0, teardownsInFlight - 1)
        guard !isTearingDown else { return nil }
        defer { pendingStart = nil }
        return pendingStart
    }
}
