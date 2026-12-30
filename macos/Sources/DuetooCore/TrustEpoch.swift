import Foundation

/// Identifies one pairing of a device: a re-pair of the same `deviceId`
/// after Forget gets a new epoch.
///
/// Derived from `TrustRecord.createdAt`. `HostSession.finishPairing` writes a
/// fresh `createdAt` on every pairing, while permission, display-mode and
/// auto-connect updates preserve it, so no codec change is needed.
public struct TrustEpoch: Hashable, Sendable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }
}

extension TrustRecord {
    /// The pairing this record belongs to.
    public var epoch: TrustEpoch {
        TrustEpoch(rawValue: createdAt)
    }
}

/// Decides whether a stored consent entry still applies.
///
/// Features store the epoch with every consent entry they grant and treat the
/// entry as unset when this returns false. A missed ``TrustChange`` hook is
/// then harmless: a re-paired device never inherits old consent.
public enum TrustEpochPolicy {
    /// True when the device is still trusted under the same pairing.
    public static func isCurrent(
        _ epoch: TrustEpoch,
        for record: TrustRecord?
    ) -> Bool {
        record?.epoch == epoch
    }
}

/// A consent value together with the epoch it was granted under.
public struct TrustEpochStamped<Value: Equatable & Sendable>: Equatable, Sendable {
    public let value: Value
    public let epoch: TrustEpoch

    public init(value: Value, epoch: TrustEpoch) {
        self.value = value
        self.epoch = epoch
    }

    /// The value if it was granted under the device's current pairing,
    /// otherwise nil ("unset", so the feature asks again).
    public func value(for record: TrustRecord?) -> Value? {
        TrustEpochPolicy.isCurrent(epoch, for: record) ? value : nil
    }
}
