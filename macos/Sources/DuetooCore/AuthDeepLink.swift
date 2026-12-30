import Foundation

/// Spec 054 — Parsed result of a `duetoo://auth` deep-link callback from the web SSO flow.
public enum AuthDeepLinkResult: Equatable, Sendable {
    case token(String)
    case error(String)
    case ignored
}

/// Spec 054 — Pure-Swift builder & parser for Web-to-App SSO deep links (`duetoo://auth`).
public enum AuthDeepLink {
    public static let scheme = "duetoo"
    public static let authHost = "auth"
    public static let defaultWebAuthBaseURL = "https://duetoo-landing.vercel.app/auth"

    public static func buildWebAuthURL(
        baseURLString: String = defaultWebAuthBaseURL,
        hostId: String,
        language: AppLanguage
    ) -> URL? {
        guard var components = URLComponents(string: baseURLString) else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "host_id", value: hostId),
            URLQueryItem(name: "lang", value: language.rawValue),
            URLQueryItem(name: "redirect", value: "\(scheme)://\(authHost)")
        ]
        return components.url
    }

    public static func parse(_ url: URL) -> AuthDeepLinkResult {
        guard url.scheme?.lowercased() == scheme,
              url.host?.lowercased() == authHost,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else {
            return .ignored
        }
        let items = components.queryItems ?? []
        if let token = items.first(where: { $0.name == "token" })?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !token.isEmpty {
            return .token(token)
        }
        if let err = items.first(where: { $0.name == "error" })?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !err.isEmpty {
            return .error(err)
        }
        return .ignored
    }
}
