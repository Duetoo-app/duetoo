import Foundation

/// Per-device cast consent (Spec 024 Decision 5 / S3).
public enum CastConsent: Equatable, Sendable {
    case unset
    case allowed
    case denied
}

/// Persists cast consent keyed by device id + trust epoch.
public protocol CastConsentStore: AnyObject {
    func load(deviceId: Data, epoch: TrustEpoch) -> CastConsent
    func save(deviceId: Data, epoch: TrustEpoch, consent: CastConsent)
    func clear(deviceId: Data)
}

/// In-memory store for tests.
public final class InMemoryCastConsentStore: CastConsentStore {
    private var values: [String: (epoch: TrustEpoch, consent: CastConsent)] = [:]

    public init() {}

    public func load(deviceId: Data, epoch: TrustEpoch) -> CastConsent {
        let key = deviceId.map { String(format: "%02x", $0) }.joined()
        guard let row = values[key], row.epoch == epoch else { return .unset }
        return row.consent
    }

    public func save(deviceId: Data, epoch: TrustEpoch, consent: CastConsent) {
        let key = deviceId.map { String(format: "%02x", $0) }.joined()
        values[key] = (epoch, consent)
    }

    public func clear(deviceId: Data) {
        let key = deviceId.map { String(format: "%02x", $0) }.joined()
        values.removeValue(forKey: key)
    }
}

/// Pure ask/allow/deny + viewer-limit policy.
public enum CastConsentPolicy {
    public enum Decision: Equatable, Sendable {
        case allow
        case deny(UInt16)
        case ask
    }

    public static func decide(
        stored: CastConsent,
        activeViewers: Int,
        maxViewers: Int,
        alreadyCastingThisDevice: Bool
    ) -> Decision {
        if alreadyCastingThisDevice || activeViewers >= maxViewers {
            return .deny(ReverseCastReason.viewerBusy)
        }
        switch stored {
        case .allowed: return .allow
        case .denied: return .deny(ReverseCastReason.declinedByUser)
        case .unset: return .ask
        }
    }
}
