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
        await withCheckedContinuation { continuation in
            let once = ResumeOnce(continuation)
            Task {
                await operation()
                once.resume(returning: true)
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                once.resume(returning: false)
            }
        }
    }
}

private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Bool, Never>?

    init(_ continuation: CheckedContinuation<Bool, Never>) {
        self.continuation = continuation
    }

    func resume(returning value: Bool) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}
