import Foundation

/// Classified outcome of one `adb reverse` refresh cycle (Spec 018).
public enum UsbTunnelHealth: Equatable, Sendable {
    case healthy
    case adbMissing
    case noDevices
    case reverseFailed
}

/// Pure classification for USB reverse refresh results.
public enum UsbTunnelHealthPolicy {
    /// Per-command wait budget when running `adb reverse` (Decision D6).
    public static let processTimeoutSeconds: TimeInterval = 3

    public static func classify(
        adbFound: Bool,
        serialCount: Int,
        reverseExitCodes: [Int32]
    ) -> UsbTunnelHealth {
        if !adbFound { return .adbMissing }
        if serialCount == 0 {
            // Unscoped fallback may still be attempted; treat zero devices
            // as noDevices unless a reverse somehow reported success alone.
            if reverseExitCodes.isEmpty { return .noDevices }
            if reverseExitCodes.allSatisfy({ $0 == 0 }) { return .healthy }
            return .noDevices
        }
        if reverseExitCodes.isEmpty { return .reverseFailed }
        if reverseExitCodes.contains(where: { $0 != 0 }) {
            return .reverseFailed
        }
        return .healthy
    }

    /// Whether the keeper should keep retrying on the short schedule.
    public static func shouldRetry(_ health: UsbTunnelHealth) -> Bool {
        switch health {
        case .healthy:
            return false
        case .adbMissing, .noDevices, .reverseFailed:
            return true
        }
    }
}
