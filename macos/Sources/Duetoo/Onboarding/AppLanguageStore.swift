import DuetooCore
import SwiftUI

/// Spec 050 — Shared observable language state for instant AR/EN switching across macOS windows.
@MainActor
final class AppLanguageStore: ObservableObject {
    static let shared = AppLanguageStore()

    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: AppLanguage.userDefaultsKey)
        }
    }

    init() {
        let stored = UserDefaults.standard.string(forKey: AppLanguage.userDefaultsKey)
        self.language = AppLanguage.resolve(
            storedCode: stored,
            preferredLanguages: Locale.preferredLanguages
        )
    }

    var copy: OnboardingCopy {
        OnboardingCopy(language: language)
    }

    var controlCenterCopy: ControlCenterCopy {
        ControlCenterCopy(language: language)
    }

    var layoutDirection: LayoutDirection {
        language.isRTL ? .rightToLeft : .leftToRight
    }

    var locale: Locale {
        Locale(identifier: language.rawValue)
    }

    func t(_ key: String) -> String {
        L10n.string(key, language: language)
    }

    func toggle() {
        withAnimation(.easeInOut(duration: 0.2)) {
            language = language.toggled
        }
    }
}
