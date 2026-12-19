import Foundation

/// Whether the Mac can drive `UNUserNotificationCenter` (Spec 023 §4.1).
public enum NotificationAvailabilityStatus: Equatable, Sendable {
    case usable
    case unusable
}

/// Bundle-presence check. Never calls `UNUserNotificationCenter`.
public enum NotificationAvailability {
    /// Returns `.unusable` when there is no app bundle (e.g. `swift test`).
    public static func status(
        bundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> NotificationAvailabilityStatus {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else {
            return .unusable
        }
        // XCTest / swiftpm tool bundles are not the Mac app.
        if bundleIdentifier.hasPrefix("com.apple.")
            || bundleIdentifier.contains("xctest")
            || bundleIdentifier.hasSuffix(".xctest")
        {
            return .unusable
        }
        return .usable
    }

    public static func isUsable(
        bundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> Bool {
        status(bundleIdentifier: bundleIdentifier) == .usable
    }
}
