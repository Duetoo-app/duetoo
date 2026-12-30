import Foundation

/// Spec 058 — Release metadata returned by `GET /v1/app/version`.
public struct AppReleaseInfo: Codable, Equatable, Sendable {
    public let platform: String
    public let latestVersion: String
    public let minSupportedVersion: String
    public let downloadUrl: String
    public let releaseNotesEn: String
    public let releaseNotesAr: String

    enum CodingKeys: String, CodingKey {
        case platform
        case latestVersion = "latest_version"
        case minSupportedVersion = "min_supported_version"
        case downloadUrl = "download_url"
        case releaseNotesEn = "release_notes_en"
        case releaseNotesAr = "release_notes_ar"
    }

    public init(
        platform: String,
        latestVersion: String,
        minSupportedVersion: String,
        downloadUrl: String,
        releaseNotesEn: String = "",
        releaseNotesAr: String = ""
    ) {
        self.platform = platform
        self.latestVersion = latestVersion
        self.minSupportedVersion = minSupportedVersion
        self.downloadUrl = downloadUrl
        self.releaseNotesEn = releaseNotesEn
        self.releaseNotesAr = releaseNotesAr
    }

    public func releaseNotes(for language: AppLanguage) -> String {
        language == .arabic && !releaseNotesAr.isEmpty ? releaseNotesAr : releaseNotesEn
    }
}

/// Spec 058 — Evaluated update action for the running app build.
public enum AppUpdateDecision: Equatable, Sendable {
    case upToDate
    case optionalUpdate(AppReleaseInfo)
    case forcedUpdate(AppReleaseInfo)
}

/// Spec 058 — Pure-Swift SemVer comparator and optional/forced update evaluator.
public enum AppVersionPolicy {
    public static func compareSemver(_ lhs: String, _ rhs: String) -> Int {
        let left = parseComponents(lhs)
        let right = parseComponents(rhs)
        let count = max(left.count, right.count, 3)
        for idx in 0..<count {
            let lVal = idx < left.count ? left[idx] : 0
            let rVal = idx < right.count ? right[idx] : 0
            if lVal != rVal {
                return lVal < rVal ? -1 : 1
            }
        }
        return 0
    }

    public static func evaluate(
        currentVersion: String,
        release: AppReleaseInfo
    ) -> AppUpdateDecision {
        if compareSemver(currentVersion, release.minSupportedVersion) < 0 {
            return .forcedUpdate(release)
        }
        if compareSemver(currentVersion, release.latestVersion) < 0 {
            return .optionalUpdate(release)
        }
        return .upToDate
    }

    private static func parseComponents(_ version: String) -> [Int] {
        let core = version.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "-", maxSplits: 1)
            .first
            .map(String.init) ?? version
        return core.split(separator: ".").map { Int($0) ?? 0 }
    }
}
