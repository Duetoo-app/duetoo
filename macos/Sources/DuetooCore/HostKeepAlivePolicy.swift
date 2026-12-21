import Foundation

/// Decides when a streaming host session should emit the idle
/// `DISPLAY_MODE` keepalive (Spec 020 FR-020-20 / D5-B).
///
/// Pure: adapters pass the last outbound activity time and the current
/// clock. Keepalive is sent only after crypto is ready and the session
/// has been idle for ``idleNanos``.
public enum HostKeepAlivePolicy {
    /// 2 seconds of silence on the session before a keepalive.
    public static let idleNanos: UInt64 = 2_000_000_000

    /// Whether a sealed `DISPLAY_MODE` keepalive should be sent now.
    public static func shouldSend(
        streaming: Bool,
        cryptoReady: Bool,
        lastOutboundNanos: UInt64?,
        now: UInt64
    ) -> Bool {
        guard streaming, cryptoReady else { return false }
        guard let last = lastOutboundNanos else {
            // No outbound yet after streaming — treat as idle from `now`.
            return false
        }
        return now &- last >= idleNanos
    }
}
