import Foundation

/// Spec 051 — Privacy-first anonymous analytics event catalog for PostHog.
/// Strictly excludes PII, filenames, clipboard text, notifications, IP addresses, or screen content.
public enum AnalyticsEventName: String, CaseIterable, Equatable, Sendable {
    case onboardingStarted = "onboarding_started"
    case onboardingLanguageToggled = "onboarding_language_toggled"
    case trialStarted = "trial_started"
    case betaActivated = "beta_activated"
    case permScreenGranted = "perm_screen_granted"
    case permAccessibilityGranted = "perm_accessibility_granted"
    case firstDevicePaired = "first_device_paired"
    case onboardingCompleted = "onboarding_completed"
    case sessionStarted = "session_started"
    case fileDropCompleted = "file_drop_completed"
    case upgradeCtaClicked = "upgrade_cta_clicked"
    case licenseActivated = "license_activated"
}

/// Spec 051 — PostHog capture payload builder with privacy enforcement.
public struct AnalyticsEventPayload: Codable, Equatable, Sendable {
    public let apiKey: String
    public let event: String
    public let distinctId: String
    public let properties: [String: String]

    enum CodingKeys: String, CodingKey {
        case apiKey = "api_key"
        case event
        case distinctId = "distinct_id"
        case properties
    }

    public init(
        apiKey: String,
        event: AnalyticsEventName,
        anonymousHostId: String,
        properties: [String: String] = [:]
    ) {
        self.apiKey = apiKey
        self.event = event.rawValue
        self.distinctId = anonymousHostId
        var merged = properties
        merged["$process_person_profile"] = "false"
        self.properties = merged
    }
}

/// Spec 051 — Consent policy for anonymous diagnostics (opt-out toggle in Settings).
public enum AnalyticsConsentPolicy {
    public static let enabledUserDefaultsKey = "duetoo.analyticsEnabled"

    public static func shouldSend(enabledFlag: Bool, apiKey: String?) -> Bool {
        guard enabledFlag, let apiKey else { return false }
        return !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
