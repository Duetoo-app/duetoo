import Foundation

/// Mac sender back-off when video looks unhealthy (Spec 021 section 4.4).
public struct TransferPacer: Equatable, Sendable {
    public var pauseUntilMs: Int = 0
    public var currentPauseMs: Int = 1_000
    public var healthySinceMs: Int?

    public init() {}

    /// Whether a DATA send is allowed at `now`.
    public mutating func allowSend(now: Int, videoUnhealthy: Bool) -> Bool {
        if videoUnhealthy {
            healthySinceMs = nil
            if now >= pauseUntilMs {
                pauseUntilMs = now + currentPauseMs
                currentPauseMs = min(currentPauseMs * 2, 4_000)
            }
            return false
        }
        if now < pauseUntilMs { return false }
        if healthySinceMs == nil { healthySinceMs = now }
        if let since = healthySinceMs, now - since >= 3_000 {
            currentPauseMs = 1_000
        }
        return true
    }
}

/// Round-robin fairness: at most one bulk record across devices at a time.
public struct BulkRoundRobin: Equatable, Sendable {
    public private(set) var order: [Data] = []
    public private(set) var lastGranted: Data?

    public init() {}

    public mutating func register(_ deviceId: Data) {
        if !order.contains(deviceId) { order.append(deviceId) }
    }

    public mutating func unregister(_ deviceId: Data) {
        order.removeAll { $0 == deviceId }
        if lastGranted == deviceId { lastGranted = nil }
    }

    /// Pick the next device that is ready (predicate), or nil.
    public mutating func next(ready: (Data) -> Bool) -> Data? {
        guard !order.isEmpty else { return nil }
        let start = lastGranted.flatMap { order.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        for offset in 0..<order.count {
            let index = (start + offset) % order.count
            let device = order[index]
            if ready(device) {
                lastGranted = device
                return device
            }
        }
        return nil
    }
}
