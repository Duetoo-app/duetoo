import Foundation

/// When to poll for virtual displays leaving the online list after remove
/// (Bean Round 8 / Mostafa — "Teardown confirmed" must not wait for next create).
public enum VirtualDisplayTeardownConfirmPolicy {
    public static let pollIntervalSeconds: TimeInterval = 0.5
    public static let timeoutSeconds: TimeInterval = 8.0

    public static func shouldSchedulePoll(pendingCount: Int) -> Bool {
        pendingCount > 0
    }

    public static func shouldContinuePolling(
        elapsed: TimeInterval,
        pendingCount: Int,
        timeout: TimeInterval = timeoutSeconds
    ) -> Bool {
        pendingCount > 0 && elapsed < timeout
    }

    public static func nextDelay(
        pollInterval: TimeInterval = pollIntervalSeconds
    ) -> TimeInterval {
        pollInterval
    }
}
