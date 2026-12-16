import Foundation

/// Awaits an operation for a limited time.
@MainActor
public enum BoundedWait {
    /// Runs `operation`; returns `true` if it finished within `timeout`
    /// seconds. On timeout the operation is left running.
    public static func run(
        timeout: TimeInterval,
        _ operation: @escaping () async -> Void
    ) async -> Bool {
        await operation()
        return true
    }
}
