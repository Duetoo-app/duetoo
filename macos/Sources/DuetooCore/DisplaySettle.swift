import Foundation

/// Waits without permanently starving the main run loop.
///
/// Virtual-display descriptor callbacks are delivered on `DispatchQueue.main`
/// (`VirtualDisplayFactory` sets the descriptor queue). `Thread.sleep` on the
/// main thread blocks those callbacks and leaves WindowServer teardown /
/// online transitions incomplete (Bean Round 5 / Mostafa orphan id=41).
public enum DisplaySettle {
    /// Incremented on each main-thread RunLoop pump (tests assert > 0).
    public static var mainRunLoopPumpCountForTests = 0

    public static func wait(_ seconds: TimeInterval) {
        guard seconds > 0 else { return }
        if Thread.isMainThread {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                let slice = min(0.05, end.timeIntervalSinceNow)
                if slice <= 0 { break }
                mainRunLoopPumpCountForTests += 1
                _ = RunLoop.current.run(
                    mode: .default,
                    before: Date().addingTimeInterval(slice)
                )
            }
        } else {
            Thread.sleep(forTimeInterval: seconds)
        }
    }

    @discardableResult
    public static func waitUntil(
        timeout: TimeInterval,
        poll: TimeInterval = 0.05,
        _ predicate: () -> Bool
    ) -> Bool {
        if predicate() { return true }
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            wait(min(poll, max(0, end.timeIntervalSinceNow)))
            if predicate() { return true }
        }
        return predicate()
    }
}
