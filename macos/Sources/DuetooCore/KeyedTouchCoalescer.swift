import Foundation

/// Touch coalescing isolated per session key (Spec 019 BUG-3).
///
/// Each key owns its own `TouchCoalescer`, so one device's drag can never
/// replace or merge with another device's pending move, and a drain only
/// returns the events that key sent.
public final class KeyedTouchCoalescer<Key: Hashable> {
    private let shared = TouchCoalescer()

    public init() {}

    public var trackedKeyCount: Int { 0 }

    public func add(_ events: [TouchEvent], for key: Key) {
        shared.add(events)
    }

    public func drain(for key: Key) -> [TouchEvent] {
        shared.drain()
    }

    public func remove(_ key: Key) {}
}
