import Foundation

/// Collapses pointer moves that are still waiting to be injected.
/// A drag that arrives late should jump to the newest point instead of
/// replaying every stale step. Downs, ups, and scrolls stay in order.
public final class TouchCoalescer {
    private var pending: [TouchEvent] = []
    private let lock = NSLock()

    public init() {}

    public func add(_ events: [TouchEvent]) {
        lock.lock()
        defer { lock.unlock() }
        for event in events {
            if event.type == .move, let last = pending.indices.last, pending[last].type == .move {
                pending[last] = event
            } else {
                pending.append(event)
            }
        }
    }

    public func drain() -> [TouchEvent] {
        lock.lock()
        defer { lock.unlock() }
        let events = pending
        pending.removeAll(keepingCapacity: true)
        return events
    }
}
