import DuetooCore
import Foundation

/// Spec 051 — Privacy-first anonymous PostHog HTTP capture client.
/// Never sends PII, filenames, clipboard content, notifications, or screen frames.
@MainActor
final class PostHogClient: ObservableObject {
    static let shared = PostHogClient()

    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: AnalyticsConsentPolicy.enabledUserDefaultsKey)
        }
    }

    private let apiKey: String?
    private let hostURL: URL

    init() {
        if UserDefaults.standard.object(forKey: AnalyticsConsentPolicy.enabledUserDefaultsKey) == nil {
            self.isEnabled = true
        } else {
            self.isEnabled = UserDefaults.standard.bool(forKey: AnalyticsConsentPolicy.enabledUserDefaultsKey)
        }
        self.apiKey = ProcessInfo.processInfo.environment["DUETOO_POSTHOG_API_KEY"]
            ?? Bundle.main.object(forInfoDictionaryKey: "DuetooPostHogAPIKey") as? String
        let rawHost = ProcessInfo.processInfo.environment["DUETOO_POSTHOG_HOST"]
            ?? Bundle.main.object(forInfoDictionaryKey: "DuetooPostHogHost") as? String
            ?? "https://eu.i.posthog.com"
        self.hostURL = URL(string: rawHost) ?? URL(string: "https://eu.i.posthog.com")!
    }

    func capture(_ event: AnalyticsEventName, properties: [String: String] = [:]) {
        guard AnalyticsConsentPolicy.shouldSend(enabledFlag: isEnabled, apiKey: apiKey),
              let key = apiKey
        else { return }

        var props = properties
        props["app_version"] = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        props["lang"] = AppLanguageStore.shared.language.rawValue

        let payload = AnalyticsEventPayload(
            apiKey: key,
            event: event,
            anonymousHostId: TrialLicenseStore.shared.hostId,
            properties: props
        )
        let endpoint = hostURL.appendingPathComponent("capture/")
        Task.detached(priority: .utility) {
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.timeoutInterval = 5
            request.httpBody = try? JSONEncoder().encode(payload)
            _ = try? await URLSession.shared.data(for: request)
        }
    }
}
