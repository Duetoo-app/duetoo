import Foundation

/// Retries `adb reverse` so a cable plugged in after launch still tunnels.
final class ADBReverseKeeper {
    private let port: UInt16
    private let queue: DispatchQueue
    private var timer: DispatchSourceTimer?
    private var reverseTask: Process?

    init(port: UInt16, queue: DispatchQueue) {
        self.port = port
        self.queue = queue
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 2)
        timer.setEventHandler { [weak self] in
            self?.refresh()
        }
        self.timer = timer
        timer.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    private func refresh() {
        if reverseTask?.isRunning == true { return }
        let candidates = [
            NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb",
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb"
        ]
        guard let adbPath = candidates.first(where: {
            FileManager.default.isExecutableFile(atPath: $0)
        }) else {
            return
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: adbPath)
        task.arguments = ["reverse", "tcp:\(port)", "tcp:\(port)"]
        do {
            try task.run()
            reverseTask = task
        } catch {
            print("Could not setup USB forwarding: \(error)")
        }
    }
}
