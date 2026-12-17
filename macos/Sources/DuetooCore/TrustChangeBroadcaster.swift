import Foundation

/// Fan-out of ``TrustChange`` events to feature observers.
///
/// Delivery is synchronous, in registration order, on the caller's thread
/// (the network queue in the app). Observers are held weakly so a feature
/// that goes away never leaks or receives events. A change in the observer
/// list during delivery applies from the next event on.
///
/// Observers are contractually non-blocking. The broadcaster cannot preempt a
/// slow one, but it reports any observer that exceeds the threshold so a
/// blocking observer is visible in the log instead of silently stalling the
/// Mac. One observer never prevents the others from running.
public final class TrustChangeBroadcaster: @unchecked Sendable {
    /// Called with the observer name, the change and the elapsed nanoseconds.
    public typealias SlowObserverHandler = (String, TrustChange, UInt64) -> Void

    private struct Entry {
        weak var observer: TrustChangeObserver?
        var name: String
    }

    private let lock = NSLock()
    private var entries: [Entry] = []
    private let clock: () -> UInt64
    private let slowThreshold: UInt64
    private let onSlowObserver: SlowObserverHandler?

    /// - Parameters:
    ///   - clock: monotonic nanoseconds; injected so tests control time.
    ///   - slowObserverThresholdNanos: delivery longer than this is reported.
    ///   - onSlowObserver: sink for slow-observer reports.
    public init(
        clock: @escaping () -> UInt64 = { DispatchTime.now().uptimeNanoseconds },
        slowObserverThresholdNanos: UInt64 = 50_000_000,
        onSlowObserver: SlowObserverHandler? = nil
    ) {
        self.clock = clock
        self.slowThreshold = slowObserverThresholdNanos
        self.onSlowObserver = onSlowObserver
    }

    /// Names of live observers in delivery order.
    public var registeredNames: [String] {
        lock.lock()
        defer { lock.unlock() }
        return entries.filter { $0.observer != nil }.map(\.name)
    }

    /// Registers an observer. Registering the same instance again only
    /// updates its name and keeps its position.
    public func register(_ observer: TrustChangeObserver, name: String) {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll { $0.observer == nil }
        if let index = entries.firstIndex(where: { $0.observer === observer }) {
            entries[index].name = name
        } else {
            entries.append(Entry(observer: observer, name: name))
        }
    }

    /// Stops delivery to an observer. Unknown observers are ignored.
    public func unregister(_ observer: TrustChangeObserver) {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll { $0.observer == nil || $0.observer === observer }
    }

    /// Delivers `change` to every live observer, in registration order.
    public func notify(_ change: TrustChange) {
        for (observer, name) in liveObservers() {
            let started = clock()
            observer.trustDidChange(change)
            let elapsed = clock() &- started
            if elapsed > slowThreshold {
                onSlowObserver?(name, change, elapsed)
            }
        }
    }

    private func liveObservers() -> [(TrustChangeObserver, String)] {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll { $0.observer == nil }
        return entries.compactMap { entry in
            entry.observer.map { ($0, entry.name) }
        }
    }
}
