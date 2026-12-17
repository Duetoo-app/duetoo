import Foundation

/// Touch coalescing isolated per session key (Spec 019 BUG-3).
///
/// Each key owns its own `TouchCoalescer`, so one device's drag can never
/// replace or merge with another device's pending move, and a drain only
/// returns the events that key sent.
public final class KeyedTouchCoalescer<Key: Hashable> {
    private var perKey: [Key: TouchCoalescer] = [:]
    private let lock = NSLock()

    public init() {}

    public var trackedKeyCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return perKey.count
    }

    public func add(_ events: [TouchEvent], for key: Key) {
        guard !events.isEmpty else { return }
        lock.lock()
        let coalescer = perKey[key] ?? TouchCoalescer()
        perKey[key] = coalescer
        lock.unlock()
        coalescer.add(events)
    }

    public func drain(for key: Key) -> [TouchEvent] {
        lock.lock()
        let coalescer = perKey[key]
        lock.unlock()
        return coalescer?.drain() ?? []
    }

    /// Releases the key's state. Drain first if queued events must still run.
    public func remove(_ key: Key) {
        lock.lock()
        perKey.removeValue(forKey: key)
        lock.unlock()
    }
}
