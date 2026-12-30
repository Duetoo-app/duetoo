import Foundation

/// Owns per-id teardown tracking plus optional retains until drain.
///
/// Used by `VirtualDisplayManager` so create→fail→retry can be tested without
/// CoreGraphics: a failed id stays pending (and retained) across a successful
/// retry for the same key until `release` / `drainAllRetained` / prune-gone.
///
/// Thread-safe: all reads and mutations of `ledger` and `retained` are
/// serialized by `lock` so cooperative teardown tasks cannot race with
/// main-thread poll timers or display reconfiguration callbacks (B1).
public final class VirtualDisplayTeardownController: @unchecked Sendable {
    private let lock = NSLock()
    private var _ledger = VirtualDisplayTeardownLedger()
    private var retained: [UInt32: AnyObject] = [:]

    public init() {}

    public var ledger: VirtualDisplayTeardownLedger {
        lock.lock()
        defer { lock.unlock() }
        return _ledger
    }

    public var retainedIDs: Set<UInt32> {
        lock.lock()
        defer { lock.unlock() }
        return Set(retained.keys)
    }

    public var pendingIDs: Set<UInt32> {
        lock.lock()
        defer { lock.unlock() }
        return _ledger.pendingIDs
    }

    public var pendingKeys: Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return _ledger.pendingKeys
    }

    public func trackFailure(
        displayID: UInt32,
        key: String,
        retain: AnyObject
    ) {
        lock.lock()
        defer { lock.unlock() }
        _ledger.track(displayID: displayID, key: key)
        if VirtualDisplayTeardownLedger.failureDisposition.retainUntilDrain {
            retained[displayID] = retain
        }
    }

    /// Ledger-only tracking (intentional remove / Stop). No retain — the
    /// caller has already dropped the CGVirtualDisplay (Bean Round 6 D-dead).
    public func trackPending(displayID: UInt32, key: String) {
        lock.lock()
        defer { lock.unlock() }
        _ledger.track(displayID: displayID, key: key)
    }

    /// Track an already-dropped orphan id until it leaves the online list.
    public func trackOrphan(displayID: UInt32, key: String? = nil) {
        lock.lock()
        defer { lock.unlock() }
        guard !_ledger.isPending(displayID: displayID) else { return }
        _ledger.track(
            displayID: displayID,
            key: key ?? "orphan-\(displayID)"
        )
    }

    public func markOwned(displayID: UInt32, key: String) {
        lock.lock()
        defer { lock.unlock() }
        _ledger.markOwned(displayID: displayID, key: key)
    }

    @discardableResult
    public func release(displayID: UInt32) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return retained.removeValue(forKey: displayID) != nil
    }

    public func drainAllRetained() {
        lock.lock()
        let dropped = retained
        retained.removeAll()
        lock.unlock()
        _ = dropped
    }

    public func drainPendingRetains() {
        lock.lock()
        let ids = _ledger.pendingIDs
        var dropped: [AnyObject] = []
        for id in ids {
            if let obj = retained.removeValue(forKey: id) {
                dropped.append(obj)
            }
        }
        lock.unlock()
        _ = dropped
    }

    @discardableResult
    public func prune(onlineDisplayIDs: Set<UInt32>) -> [UInt32] {
        lock.lock()
        let gone = _ledger.pruneConfirmedGone(onlineDisplayIDs: onlineDisplayIDs)
        var dropped: [AnyObject] = []
        for id in gone {
            if let obj = retained.removeValue(forKey: id) {
                dropped.append(obj)
            }
        }
        lock.unlock()
        _ = dropped
        return gone
    }
}
