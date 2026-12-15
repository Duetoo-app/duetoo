import Foundation

/// Policy for keeping CGVirtualDisplay content dirty so ScreenCaptureKit
/// keeps emitting Complete frames (Spec 014 Extend starvation).
public enum VirtualDisplayRefreshPolicy {
    /// How often to force a compositor dirty region on a virtual panel.
    public static let tickIntervalSeconds: TimeInterval = 1.0 / 30.0

    /// After this many seconds without an image-bearing SC sample, capture
    /// is considered starved and should be restarted. Keep above a few
    /// refresher ticks so we do not flap-restart on brief Idle gaps.
    public static let starveThresholdSeconds: TimeInterval = 3.0

    /// Minimum gap between starve-driven capture restarts.
    public static let restartCooldownSeconds: TimeInterval = 5.0

    /// Edge length of the dirty-refresh overlay in points. Must stay tiny so
    /// Extend VIDF does not show a colored square on the tablet.
    public static let refreshPixelSize = 2

    /// Maximum window alpha for the dirty overlay (nearly invisible).
    public static let refreshMaxAlpha: Double = 0.02

    /// Colored pulsing overlays are forbidden in production capture.
    public static let refreshUsesVisibleColors = false

    public static func isCaptureStarved(
        secondsSinceLastImage: TimeInterval,
        threshold: TimeInterval = starveThresholdSeconds
    ) -> Bool {
        secondsSinceLastImage >= threshold
    }

    /// Mirror captures the built-in display (always dirty). Extend captures
    /// a virtual panel and needs an artificial refresh.
    public static func needsArtificialRefresh(
        isPrimaryMirror: Bool
    ) -> Bool {
        // Extend virtual panels need artificial refresh; Mirror captures main.
        !isPrimaryMirror
    }

    /// Spec 016 Phase D — per-session Mirror sources also capture main.
    public static func needsArtificialRefresh(sourceIsMirror: Bool) -> Bool {
        !sourceIsMirror
    }
}
