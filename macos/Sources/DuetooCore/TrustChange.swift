import Foundation

/// A change to what the Mac trusts about a paired device.
///
/// One event type for every feature (file drop, clipboard, notifications,
/// reverse cast, capability channel) so none of them wires its own Forget
/// cleanup. Spec 020 §4.12.
public enum TrustChange: Equatable, Sendable {
    /// The device was forgotten: record deleted (or deletion attempted) and
    /// denylisted. Raised on intent, so it also fires when the Keychain
    /// delete throws or the device is offline.
    case forgotten(deviceId: Data)
    /// The device's control permission changed while it stays trusted.
    case permissionChanged(
        deviceId: Data,
        from: DevicePermission,
        to: DevicePermission
    )
    /// The per-device auto-connect switch changed. Reserved: the switch
    /// itself ships with the per-device auto-connect slice of Spec 020.
    case autoConnectChanged(deviceId: Data, enabled: Bool)

    /// The device this change is about.
    public var deviceId: Data {
        switch self {
        case .forgotten(let deviceId),
             .permissionChanged(let deviceId, _, _),
             .autoConnectChanged(let deviceId, _):
            return deviceId
        }
    }
}

/// Receives ``TrustChange`` events from a ``TrustChangeBroadcaster``.
///
/// Observers run synchronously on the network queue, so `trustDidChange`
/// must be idempotent, must not throw, and must not block: no Keychain I/O
/// (`UserDefaults` and in-memory work are fine). Feature observers purge or
/// reset their own consent store; they never edit `TrustRecord`.
public protocol TrustChangeObserver: AnyObject {
    func trustDidChange(_ change: TrustChange)
}
