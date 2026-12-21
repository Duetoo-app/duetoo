import Foundation

/// Status-menu / panel copy for Spec 012 pairing window countdown.
public enum PairingMenuTitles {
    /// Idle: "Pair New Device…". While the wait window is open (Spec 017):
    /// "Waiting for new device… (m:ss)".
    public static func pairNewDevice(remainingSeconds: UInt64) -> String {
        guard remainingSeconds > 0 else { return "Pair New Device…" }
        return String(
            format: "Waiting for new device… (%d:%02d)",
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
