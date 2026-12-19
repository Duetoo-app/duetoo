import Foundation

/// The single place that revokes or changes trust and raises the matching
/// ``TrustChange``.
///
/// Forget order (Spec 020 §4.12.1): denylist and delete the record first, then
/// notify observers. The caller sends `SESSION_END` afterwards, so a throwing
/// store or a slow observer can never keep a revoked device connected.
public final class TrustLifecycle {
    private let store: TrustedDeviceStore
    private let denylist: DeviceDenylist
    private let broadcaster: TrustChangeBroadcaster

    public init(
        store: TrustedDeviceStore,
        denylist: DeviceDenylist,
        broadcaster: TrustChangeBroadcaster
    ) {
        self.store = store
        self.denylist = denylist
        self.broadcaster = broadcaster
    }

    /// Forgets a device and raises ``TrustChange/forgotten(deviceId:)`` once.
    ///
    /// Works for offline devices and unknown ids. The event is raised on
    /// intent, even if the Keychain delete throws (fail closed: the denylist
    /// already blocks the device).
    ///
    /// - Returns: true only when the record is confirmed gone.
    @discardableResult
    public func forget(deviceId: Data) -> Bool {
        denylist.deny(deviceId)
        var deleted = false
        do {
            try store.delete(deviceId: deviceId)
            deleted = try store.get(deviceId: deviceId) == nil
        } catch {
            deleted = false
        }
        broadcaster.notify(.forgotten(deviceId: deviceId))
        return deleted
    }

    /// Persists a permission change and raises
    /// ``TrustChange/permissionChanged(deviceId:from:to:)`` when it differs.
    ///
    /// - Parameters:
    ///   - livePermission: permission of a connected session, which is what is
    ///     enforced right now; used as `from` when present.
    /// - Returns: true when an event was raised.
    @discardableResult
    public func setPermission(
        deviceId: Data,
        to permission: DevicePermission,
        livePermission: DevicePermission?
    ) -> Bool {
        let record = try? store.get(deviceId: deviceId)
        if let record, record.permission != permission {
            try? store.updatePermission(deviceId: deviceId, permission: permission)
        }
        guard let from = livePermission ?? record?.permission,
              from != permission else {
            return false
        }
        broadcaster.notify(.permissionChanged(
            deviceId: deviceId,
            from: from,
            to: permission
        ))
        return true
    }
}
