import Foundation

/// Status-menu / panel copy for Spec 012 pairing window countdown.
public enum PairingMenuTitles {
    /// "Pair New Device…" or "Pair New Device… (m:ss)" while the window is open.
    public static func pairNewDevice(remainingSeconds: UInt64) -> String {
        guard remainingSeconds > 0 else { return "Pair New Device…" }
        return String(
            format: "Pair New Device… (%d:%02d)",
            remainingSeconds / 60,
            remainingSeconds % 60
        )
    }

    /// Panel countdown label: "m:ss left".
    public static func panelCountdown(remainingSeconds: UInt64) -> String {
        String(
            format: "%d:%02d left",
            remainingSeconds / 60,
            remainingSeconds % 60
        )
    }
}
