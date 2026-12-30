import Foundation
import DuetooCore

/// Runs the pasteboard timer only while the hub says so (Spec 022 §2.6).
final class ClipboardPoller {
    private let hub: ClipboardHub
    private let onEvents: ([ClipboardHubEvent]) -> Void
    private var timer: Timer?
    private let interval: TimeInterval

    init(
        hub: ClipboardHub,
        interval: TimeInterval = 0.5,
        onEvents: @escaping ([ClipboardHubEvent]) -> Void
    ) {
        self.hub = hub
        self.interval = interval
        self.onEvents = onEvents
    }

    func sync() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.sync()
            }
            return
        }
        if hub.shouldPoll {
            start()
        } else {
            stop()
        }
    }

    func start() {
        guard timer == nil else { return }
        let scheduled = CommonModeTimer.scheduleRepeating(every: interval) { [weak self] _ in
            self?.tick()
        }
        scheduled.tolerance = 0.1
        timer = scheduled
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        let now = Int(Date().timeIntervalSince1970 * 1000)
        let events = hub.poll(now: now) + hub.tick(now: now)
        if !events.isEmpty {
            onEvents(events)
        }
        sync()
    }
}
