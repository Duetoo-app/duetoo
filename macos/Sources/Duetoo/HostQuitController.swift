import Cocoa
import Foundation
import DuetooCore

/// Owns signal vs AppKit quit paths so AppDelegate stays under SwiftLint limits.
final class HostQuitController {
    private var policy = HostTerminationPolicy()
    private let lock = NSLock()
    private(set) var isTerminating = false
    private var didReply = false

    struct Snapshot {
        var capture: ScreenCaptureManager?
        var display: VirtualDisplayManager?
        var server: NetworkServer?
    }

    var onSnapshotAndMark: (() -> Snapshot)?
    var onAppKitTeardown: (() async -> Void)?
    var onWatchdogForce: (() -> Void)?

    func installSignals() -> [DispatchSourceSignal] {
        HostSignals.installTerminateHandlers { [weak self] in
            self?.handleUnixSignal()
        }
    }

    func beginAppKitQuit() -> NSApplication.TerminateReply {
        switch begin(.appKitQuit) {
        case .alreadyInProgress, .alreadyCompleted:
            return .terminateLater
        case .start:
            break
        }
        isTerminating = true
        HostTeardown.scheduleGCDWatchdog { [weak self] in
            self?.forceReplyIfNeeded()
        }
        DispatchQueue.main.async { [weak self] in
            Task { @MainActor in
                await self?.runAppKitTeardown()
            }
        }
        return .terminateLater
    }

    private func handleUnixSignal() {
        switch begin(.unixSignal) {
        case .alreadyCompleted, .alreadyInProgress:
            HostTeardown.exitProcess()
        case .start:
            break
        }
        isTerminating = true
        var snap = Snapshot()
        HostTeardown.snapshotOnMain {
            snap = self.onSnapshotAndMark?() ?? Snapshot()
        }
        HostTeardown.stopCaptureBounded(snap.capture)
        snap.display?.removeDisplay()
        snap.server?.stop()
        markComplete()
        didReply = true
        DuetooLog.log("Unix signal teardown complete; exiting")
        HostTeardown.exitProcess()
    }

    @MainActor
    private func runAppKitTeardown() async {
        await onAppKitTeardown?()
        markComplete()
        reply()
    }

    private func forceReplyIfNeeded() {
        guard isTerminating, !didReply else { return }
        DuetooLog.log("Terminate watchdog: forcing display removal + exit reply")
        onWatchdogForce?()
        markComplete()
        reply()
    }

    private func reply() {
        guard !didReply else { return }
        didReply = true
        NSApp.reply(toApplicationShouldTerminate: true)
    }

    private func begin(
        _ path: TerminationPath
    ) -> HostTerminationPolicy.BeginResult {
        lock.lock()
        defer { lock.unlock() }
        return policy.begin(path)
    }

    private func markComplete() {
        lock.lock()
        policy.markComplete()
        lock.unlock()
    }
}
