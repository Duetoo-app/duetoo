import Foundation
import DuetooCore
import Darwin

/// Bounded teardown helpers that must not depend on starved MainActor Tasks
/// inside a nested `NSApp.terminate` runloop.
enum HostTeardown {
    static func stopCaptureBounded(
        _ capture: ScreenCaptureManager?,
        timeoutSeconds: Double = HostTerminationPolicy.captureStopTimeoutSeconds
    ) {
        guard let capture else { return }
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            await capture.stopCapture()
            done.signal()
        }
        _ = done.wait(timeout: .now() + timeoutSeconds)
    }

    /// Snapshot AppDelegate-owned refs on the main queue with a short bound.
    static func snapshotOnMain(
        timeoutSeconds: Double = 0.5,
        work: @escaping () -> Void
    ) {
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.main.async {
            work()
            done.signal()
        }
        _ = done.wait(timeout: .now() + timeoutSeconds)
    }

    static func scheduleGCDWatchdog(
        seconds: Double = HostTerminationPolicy.watchdogSeconds,
        fire: @escaping () -> Void
    ) {
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) {
            // Prefer GCD main over Task/@MainActor so nested AppKit runloops
            // still deliver the watchdog.
            DispatchQueue.main.async(execute: fire)
        }
    }

    static func exitProcess() -> Never {
        Darwin.exit(0)
    }
}
