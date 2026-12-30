import Foundation

/// Spec 050 — Supported in-app languages for instant AR/EN switching on macOS.
public enum AppLanguage: String, CaseIterable, Equatable, Sendable {
    case english = "en"
    case arabic = "ar"

    public static let userDefaultsKey = "duetoo.appLanguage"

    public var isRTL: Bool {
        self == .arabic
    }

    public var displayName: String {
        switch self {
        case .english: return "English"
        case .arabic: return "العربية"
        }
    }

    /// Label shown on the quick switcher button to flip to the other language.
    public var switchButtonLabel: String {
        switch self {
        case .english: return "العربية"
        case .arabic: return "EN"
        }
    }

    public var toggled: AppLanguage {
        self == .english ? .arabic : .english
    }

    /// Resolves the initial language from persisted preference or system preferred languages.
    public static func resolve(
        storedCode: String?,
        preferredLanguages: [String]
    ) -> AppLanguage {
        if let storedCode, let exact = AppLanguage(rawValue: storedCode) {
            return exact
        }
        if let first = preferredLanguages.first?.lowercased(),
           first == "ar" || first.hasPrefix("ar-") || first.hasPrefix("ar_") {
            return .arabic
        }
        return .english
    }
}
