import Foundation

/// Per-device Mac clipboard mode (Spec 022 Decision 1). Default: off.
public enum ClipboardMode: UInt8, Equatable, Sendable, CaseIterable {
    case off = 0
    case macToDevice = 1
    case deviceToMac = 2
    case both = 3

    public var includesMacToDevice: Bool {
        self == .macToDevice || self == .both
    }

    public var includesDeviceToMac: Bool {
        self == .deviceToMac || self == .both
    }

    public var label: String {
        switch self {
        case .off: return "Off"
        case .macToDevice: return "Mac → device"
        case .deviceToMac: return "Device → Mac"
        case .both: return "Both"
        }
    }
}

/// Derives `CLIP_STATE` bits and the data-minimization send gate.
public enum ClipboardConsent {
    /// Mac side: view-only never accepts device→Mac (Decision 8 / S4).
    public static func macState(
        mode: ClipboardMode,
        permission: DevicePermission
    ) -> ClipboardStateBits {
        var bits: ClipboardStateBits = []
        if mode.includesMacToDevice { bits.insert(.sending) }
        if mode.includesDeviceToMac, permission == .control {
            bits.insert(.accepting)
        }
        return bits
    }

    /// Android side: view-only never sends; allow gates both bits.
    public static func androidState(
        allowed: Bool,
        permission: DevicePermission
    ) -> ClipboardStateBits {
        guard allowed else { return [] }
        var bits: ClipboardStateBits = [.accepting]
        if permission == .control { bits.insert(.sending) }
        return bits
    }

    /// Content may leave only when we send and the peer accepts (FR-022-10).
    public static func maySend(
        local: ClipboardStateBits,
        peer: ClipboardStateBits?
    ) -> Bool {
        guard local.contains(.sending), let peer, peer.contains(.accepting) else {
            return false
        }
        return true
    }

    public static func mayApply(
        local: ClipboardStateBits,
        permission: DevicePermission,
        requireControl: Bool
    ) -> Bool {
        guard local.contains(.accepting) else { return false }
        if requireControl, permission != .control { return false }
        return true
    }
}

/// Per-device consent store (Decision 6 / S3). Epoch-stamped; mismatch ⇒ unset.
public protocol ClipboardConsentStore: AnyObject {
    func mode(for deviceId: Data, record: TrustRecord?) -> ClipboardMode
    func setMode(
        _ mode: ClipboardMode,
        for deviceId: Data,
        epoch: TrustEpoch
    )
    func remove(deviceId: Data)
}

/// In-memory consent for tests and as a Core default.
public final class InMemoryClipboardConsentStore: ClipboardConsentStore {
    private var entries: [Data: TrustEpochStamped<ClipboardMode>] = [:]

    public init() {}

    public func mode(for deviceId: Data, record: TrustRecord?) -> ClipboardMode {
        entries[deviceId]?.value(for: record) ?? .off
    }

    public func setMode(
        _ mode: ClipboardMode,
        for deviceId: Data,
        epoch: TrustEpoch
    ) {
        if mode == .off {
            entries.removeValue(forKey: deviceId)
        } else {
            entries[deviceId] = TrustEpochStamped(value: mode, epoch: epoch)
        }
    }

    public func remove(deviceId: Data) {
        entries.removeValue(forKey: deviceId)
    }
}
