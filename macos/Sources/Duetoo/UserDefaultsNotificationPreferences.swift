import DuetooCore
import Foundation

/// Persists Spec 023 notification prefs in `UserDefaults` (not Keychain).
final class UserDefaultsNotificationPreferences: NotificationPreferences {
    private let defaults: UserDefaults
    private let prefix = "duetoo.notifications."

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func consent(
        for deviceId: Data,
        record: TrustRecord?
    ) -> NotificationConsent {
        guard let stamped = loadConsent(deviceId),
              let value = stamped.value(for: record)
        else { return .ask }
        return value
    }

    func setConsent(
        _ consent: NotificationConsent,
        for deviceId: Data,
        epoch: TrustEpoch
    ) {
        let payload: [String: Any] = [
            "consent": encodeConsent(consent),
            "epoch": epoch.rawValue
        ]
        defaults.set(payload, forKey: consentKey(deviceId))
    }

    func mutedPackages(for deviceId: Data) -> Set<String> {
        Set(defaults.stringArray(forKey: muteKey(deviceId)) ?? [])
    }

    func mute(package: String, deviceId: Data) {
        var set = mutedPackages(for: deviceId)
        set.insert(package)
        defaults.set(Array(set).sorted(), forKey: muteKey(deviceId))
    }

    func unmute(package: String, deviceId: Data) {
        var set = mutedPackages(for: deviceId)
        set.remove(package)
        defaults.set(Array(set).sorted(), forKey: muteKey(deviceId))
    }

    func previewMode(for deviceId: Data) -> NotificationPreviewMode {
        switch defaults.string(forKey: previewKey(deviceId)) {
        case "hideContent": return .hideContent
        case "appNameOnly": return .appNameOnly
        default: return .always
        }
    }

    func setPreviewMode(
        _ mode: NotificationPreviewMode,
        for deviceId: Data
    ) {
        let value: String
        switch mode {
        case .always: value = "always"
        case .hideContent: value = "hideContent"
        case .appNameOnly: value = "appNameOnly"
        }
        defaults.set(value, forKey: previewKey(deviceId))
    }

    func remove(deviceId: Data) {
        defaults.removeObject(forKey: consentKey(deviceId))
        defaults.removeObject(forKey: muteKey(deviceId))
        defaults.removeObject(forKey: previewKey(deviceId))
    }

    private func loadConsent(
        _ deviceId: Data
    ) -> TrustEpochStamped<NotificationConsent>? {
        guard let payload = defaults.dictionary(forKey: consentKey(deviceId)),
              let raw = payload["consent"] as? String,
              let consent = decodeConsent(raw)
        else { return nil }
        let epochRaw: UInt64
        if let value = payload["epoch"] as? UInt64 {
            epochRaw = value
        } else if let number = payload["epoch"] as? NSNumber {
            epochRaw = number.uint64Value
        } else {
            return nil
        }
        return TrustEpochStamped(
            value: consent,
            epoch: TrustEpoch(rawValue: epochRaw)
        )
    }

    private func consentKey(_ id: Data) -> String {
        prefix + "consent." + id.hexString
    }

    private func muteKey(_ id: Data) -> String {
        prefix + "mute." + id.hexString
    }

    private func previewKey(_ id: Data) -> String {
        prefix + "preview." + id.hexString
    }

    private func encodeConsent(_ consent: NotificationConsent) -> String {
        switch consent {
        case .ask: return "ask"
        case .on: return "on"
        case .off: return "off"
        }
    }

    private func decodeConsent(_ raw: String) -> NotificationConsent? {
        switch raw {
        case "ask": return .ask
        case "on": return .on
        case "off": return .off
        default: return nil
        }
    }
}

private extension Data {
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
