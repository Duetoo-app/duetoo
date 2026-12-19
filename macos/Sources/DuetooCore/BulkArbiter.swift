import Foundation

/// Cross-session fairness for bulk records (Spec 029 section 2.10, FR-029-38).
///
/// At most one bulk record is in flight across every session, and turns rotate
/// round-robin over the sessions that are asking. It changes no wire byte, so it can be
/// removed (O-16). A request that is not repeated within `requestTTL` stops counting, so
/// a session that became ineligible never blocks the others, and a holder that never
/// confirms loses its turn after `turnTimeout`.
public final class BulkArbiter {
    public private(set) var holder: Int?

    private let requestTTL: Int
    private let turnTimeout: Int
    private var order: [Int] = []
    private var requests: [Int: Int] = [:]
    private var holderSince = 0
    private var lastGranted: Int?
    private var nextId = 1

    public init(requestTTL: Int = 100, turnTimeout: Int = 1_000) {
        self.requestTTL = requestTTL
        self.turnTimeout = turnTimeout
    }

    public func register() -> Int {
        defer { nextId += 1 }
        order.append(nextId)
        return nextId
    }

    public func unregister(_ session: Int) {
        order.removeAll { $0 == session }
        requests.removeValue(forKey: session)
        if holder == session { holder = nil }
    }

    /// True when `session` may hand one bulk record to its socket now.
    public func acquire(session: Int, now: Int) -> Bool {
        guard order.contains(session) else { return false }
        if holder != nil, now - holderSince >= turnTimeout { holder = nil }
        requests[session] = now
        requests = requests.filter { now - $0.value <= requestTTL }
        guard holder == nil, nextRequester() == session else { return false }
        holder = session
        holderSince = now
        lastGranted = session
        requests.removeValue(forKey: session)
        return true
    }

    public func release(session: Int) {
        if holder == session { holder = nil }
    }

    private func nextRequester() -> Int? {
        let start = lastGranted.flatMap { order.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        let rotated = order[start...] + order[..<start]
        return rotated.first { requests[$0] != nil }
    }
}
