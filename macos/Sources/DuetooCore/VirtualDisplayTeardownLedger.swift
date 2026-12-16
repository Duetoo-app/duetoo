import Foundation

/// Tracks Duetoo virtual displays awaiting WindowServer teardown by **display
/// id** (not session key). A successful retry for the same key must not erase
/// a prior failed id (Mostafa orphan id=41 while retry owned id=42).
public struct VirtualDisplayTeardownLedger: Equatable, Sendable {
    /// displayID → source key (for logging / reconcile).
    public private(set) var pendingByDisplayID: [UInt32: String]

    public init(pendingByDisplayID: [UInt32: String] = [:]) {
        self.pendingByDisplayID = pendingByDisplayID
    }

    public var pendingIDs: Set<UInt32> { Set(pendingByDisplayID.keys) }
    public var pendingKeys: Set<String> { Set(pendingByDisplayID.values) }

    public func isPending(displayID: UInt32) -> Bool {
        pendingByDisplayID[displayID] != nil
    }

    public func key(for displayID: UInt32) -> String? {
        pendingByDisplayID[displayID]
    }

    public mutating func track(displayID: UInt32, key: String) {
        pendingByDisplayID[displayID] = key
    }

    /// New successful panel — clear only this id, never other failed ids.
    public mutating func markOwned(displayID: UInt32, key _: String) {
        pendingByDisplayID.removeValue(forKey: displayID)
    }

    /// Drop tracking only after the id has left the **online** display list.
    @discardableResult
    public mutating func pruneConfirmedGone(
        onlineDisplayIDs: Set<UInt32>
    ) -> [UInt32] {
        let gone = pendingByDisplayID.keys
            .filter { !onlineDisplayIDs.contains($0) }
            .sorted()
        for id in gone {
            pendingByDisplayID.removeValue(forKey: id)
        }
        return gone
    }

    public struct FailureDisposition: Equatable, Sendable {
        public var retainUntilDrain: Bool
        public var releaseImmediately: Bool

        public init(retainUntilDrain: Bool, releaseImmediately: Bool) {
            self.retainUntilDrain = retainUntilDrain
            self.releaseImmediately = releaseImmediately
        }
    }

    /// Keep the CGVirtualDisplay retain until reconcile drain / explicit
    /// release so WS teardown is not started and then forgotten.
    public static let failureDisposition = FailureDisposition(
        retainUntilDrain: true,
        releaseImmediately: false
    )
}
