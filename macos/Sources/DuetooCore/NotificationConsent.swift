import Foundation

/// Per-device Mac consent for Android notifications (Spec 023 D9).
public enum NotificationConsent: Equatable, Sendable {
    /// Default: show the one-time Allow / Not now prompt.
    case ask
    case on
    case off
}

/// How much notification text the Mac shows (Spec 023 §4.1).
public enum NotificationPreviewMode: Equatable, Sendable {
    case always
    case hideContent
    case appNameOnly
}

/// Injectable store for consent, mute list, and preview mode.
public protocol NotificationPreferences: AnyObject {
    func consent(
        for deviceId: Data,
        record: TrustRecord?
    ) -> NotificationConsent
    func setConsent(
        _ consent: NotificationConsent,
        for deviceId: Data,
        epoch: TrustEpoch
    )
    func mutedPackages(for deviceId: Data) -> Set<String>
    func mute(package: String, deviceId: Data)
    func unmute(package: String, deviceId: Data)
    func previewMode(for deviceId: Data) -> NotificationPreviewMode
    func setPreviewMode(
        _ mode: NotificationPreviewMode,
        for deviceId: Data
    )
    func remove(deviceId: Data)
}

/// In-memory preferences (tests and non-persistent hosts).
public final class InMemoryNotificationPreferences: NotificationPreferences {
    private var consents: [Data: TrustEpochStamped<NotificationConsent>] = [:]
    private var mutes: [Data: Set<String>] = [:]
    private var previews: [Data: NotificationPreviewMode] = [:]

    public init() {}

    public func consent(
        for deviceId: Data,
        record: TrustRecord?
    ) -> NotificationConsent {
        guard let stamped = consents[deviceId],
              let value = stamped.value(for: record)
        else { return .ask }
        return value
    }

    public func setConsent(
        _ consent: NotificationConsent,
        for deviceId: Data,
        epoch: TrustEpoch
    ) {
        consents[deviceId] = TrustEpochStamped(
            value: consent,
            epoch: epoch
        )
    }

    public func mutedPackages(for deviceId: Data) -> Set<String> {
        mutes[deviceId] ?? []
    }

    public func mute(package: String, deviceId: Data) {
        var set = mutes[deviceId] ?? []
        set.insert(package)
        mutes[deviceId] = set
    }

    public func unmute(package: String, deviceId: Data) {
        mutes[deviceId]?.remove(package)
    }

    public func previewMode(for deviceId: Data) -> NotificationPreviewMode {
        previews[deviceId] ?? .always
    }

    public func setPreviewMode(
        _ mode: NotificationPreviewMode,
        for deviceId: Data
    ) {
        previews[deviceId] = mode
    }

    public func remove(deviceId: Data) {
        consents.removeValue(forKey: deviceId)
        mutes.removeValue(forKey: deviceId)
        previews.removeValue(forKey: deviceId)
    }
}

/// 029 policy for `0x0020`: trusted + consent on/ask; `on` needs OS usable.
public final class NotificationFeaturePolicy: ControlFeaturePolicy {
    private let preferences: NotificationPreferences
    private let trustRecord: (Data) -> TrustRecord?
    private let osUsable: () -> Bool

    public init(
        preferences: NotificationPreferences,
        trustRecord: @escaping (Data) -> TrustRecord?,
        osUsable: @escaping () -> Bool
    ) {
        self.preferences = preferences
        self.trustRecord = trustRecord
        self.osUsable = osUsable
    }

    public func allows(
        direction: ControlPolicyDirection,
        deviceId: Data,
        permission: DevicePermission
    ) -> Bool {
        _ = direction
        _ = permission
        guard let record = trustRecord(deviceId) else { return false }
        switch preferences.consent(for: deviceId, record: record) {
        case .off:
            return false
        case .ask:
            return true
        case .on:
            return osUsable()
        }
    }
}

/// Clears notification prefs on Forget (Spec 023 FR-023-30).
public final class NotificationForgetObserver: TrustChangeObserver {
    private let preferences: NotificationPreferences
    private let onForgotten: ((Data) -> Void)?

    public init(
        preferences: NotificationPreferences,
        onForgotten: ((Data) -> Void)? = nil
    ) {
        self.preferences = preferences
        self.onForgotten = onForgotten
    }

    public func trustDidChange(_ change: TrustChange) {
        guard case .forgotten(let deviceId) = change else { return }
        preferences.remove(deviceId: deviceId)
        onForgotten?(deviceId)
    }
}
