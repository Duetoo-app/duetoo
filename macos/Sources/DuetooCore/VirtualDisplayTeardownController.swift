import Foundation

/// Owns per-id teardown tracking plus optional retains until drain.
///
/// Used by `VirtualDisplayManager` so create→fail→retry can be tested without
/// CoreGraphics: a failed id stays pending (and retained) across a successful
/// retry for the same key until `release` / `drainAllRetained` / prune-gone.
public final class VirtualDisplayTeardownController: @unchecked Sendable {
    public private(set) var ledger = VirtualDisplayTeardownLedger()
    private var retained: [UInt32: AnyObject] = [:]

    public init() {}

    public var retainedIDs: Set<UInt32> { Set(retained.keys) }
    public var pendingIDs: Set<UInt32> { ledger.pendingIDs }
    public var pendingKeys: Set<String> { ledger.pendingKeys }

    public func trackFailure(
        displayID: UInt32,
        key: String,
        retain: AnyObject
    ) {
        ledger.track(displayID: displayID, key: key)
        if VirtualDisplayTeardownLedger.failureDisposition.retainUntilDrain {
            retained[displayID] = retain
        }
    }

    /// Ledger-only tracking (intentional remove / Stop). No retain — the
    /// caller has already dropped the CGVirtualDisplay (Bean Round 6 D-dead).
    public func trackPending(displayID: UInt32, key: String) {
        ledger.track(displayID: displayID, key: key)
    }

    /// Track an already-dropped orphan id until it leaves the online list.
    public func trackOrphan(displayID: UInt32, key: String? = nil) {
        guard !ledger.isPending(displayID: displayID) else { return }
        ledger.track(
            displayID: displayID,
            key: key ?? "orphan-\(displayID)"
        )
    }

    public func markOwned(displayID: UInt32, key: String) {
        ledger.markOwned(displayID: displayID, key: key)
    }

    @discardableResult
    public func release(displayID: UInt32) -> Bool {
        retained.removeValue(forKey: displayID) != nil
    }

    public func drainAllRetained() {
        retained.removeAll()
    }

    public func drainPendingRetains() {
        for id in ledger.pendingIDs {
            _ = release(displayID: id)
        }
    }

    @discardableResult
    public func prune(onlineDisplayIDs: Set<UInt32>) -> [UInt32] {
        let gone = ledger.pruneConfirmedGone(onlineDisplayIDs: onlineDisplayIDs)
        for id in gone {
            _ = release(displayID: id)
        }
        return gone
    }
}
