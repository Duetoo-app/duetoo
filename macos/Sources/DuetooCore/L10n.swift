import Foundation

/// Spec 056 — Apple-standard `.lproj` bundle localization resolver supporting instant
/// in-app AR/EN switching without requiring a macOS app restart.
public enum L10n {
    private static func languageBundle(for language: AppLanguage) -> Bundle? {
        #if SWIFT_PACKAGE
        if let path = Bundle.module.path(forResource: language.rawValue, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        #endif
        if let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        return nil
    }

    public static func string(_ key: String, language: AppLanguage) -> String {
        if let bundle = languageBundle(for: language) {
            let localized = bundle.localizedString(forKey: key, value: nil, table: "Localizable")
            if localized != key {
                return localized
            }
        }
        if language != .english, let fallback = languageBundle(for: .english) {
            return fallback.localizedString(forKey: key, value: key, table: "Localizable")
        }
        return key
    }

    /// Loads all key-value pairs from a language's `Localizable.strings` for CI parity tests.
    public static func allEntries(for language: AppLanguage) -> [String: String] {
        guard let bundle = languageBundle(for: language),
              let url = bundle.url(forResource: "Localizable", withExtension: "strings"),
              let dict = NSDictionary(contentsOf: url) as? [String: String]
        else {
            return [:]
        }
        return dict
    }
}
