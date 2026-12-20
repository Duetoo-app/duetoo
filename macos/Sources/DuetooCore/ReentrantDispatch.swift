import Foundation

/// Serial-queue helpers that tolerate nested ownership of the same queue.
///
/// Plain `DispatchQueue.sync` traps with `EXC_BREAKPOINT` when the queue is
/// already owned by the current thread ("dispatch_sync called on queue already
/// owned by current thread"). Wave 2 Spec 022 hit that when the status-menu
/// Clipboard path called `setClipboardMode` → sync UI notify →
/// `readyClientHellos` → another `queue.sync` on the network queue.
public enum ReentrantDispatch {
    /// Run `work` on `queue`, inlining when the caller already owns it.
    public static func sync(
        on queue: DispatchQueue,
        key: DispatchSpecificKey<UInt8>,
        execute work: () -> Void
    ) {
        if DispatchQueue.getSpecific(key: key) != nil {
            work()
        } else {
            queue.sync(execute: work)
        }
    }

    /// Same as `sync`, returning a value.
    public static func sync<T>(
        on queue: DispatchQueue,
        key: DispatchSpecificKey<UInt8>,
        execute work: () throws -> T
    ) rethrows -> T {
        if DispatchQueue.getSpecific(key: key) != nil {
            return try work()
        }
        return try queue.sync(execute: work)
    }

    /// Hop a UI/device-list callback off the caller's queue before it runs.
    public static func asyncNotify(
        _ callback: (() -> Void)?,
        on queue: DispatchQueue = .main
    ) {
        guard let callback else { return }
        queue.async(execute: callback)
    }
}
