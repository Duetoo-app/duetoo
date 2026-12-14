import Foundation
import DuetooCore

/// Retries `adb reverse` per attached serial so phone + MatePad both tunnel.
final class ADBReverseKeeper {
    private let port: UInt16
    private let queue: DispatchQueue
    private var timer: DispatchSourceTimer?
    private var inFlight = false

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
        if inFlight { return }
        guard let adbPath = Self.resolveAdbPath() else { return }
        inFlight = true
        queue.async { [weak self] in
            defer { self?.inFlight = false }
            guard let self else { return }
            let listed = Self.runCapturing(
                adbPath: adbPath,
                arguments: AdbReversePlanner.devicesArguments()
            )
            let serials = AdbReversePlanner.parseSerials(devicesOutput: listed)
            let commands = AdbReversePlanner.reverseCommands(
                port: self.port,
                serials: serials
            )
            for args in commands {
                Self.runDetached(adbPath: adbPath, arguments: args)
            }
        }
    }

    private static func resolveAdbPath() -> String? {
        let candidates = [
            NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb",
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb"
        ]
        return candidates.first(where: {
            FileManager.default.isExecutableFile(atPath: $0)
        })
    }

    private static func runCapturing(adbPath: String, arguments: [String]) -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: adbPath)
        task.arguments = arguments
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()
        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            print("Could not list adb devices: \(error)")
            return ""
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func runDetached(adbPath: String, arguments: [String]) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: adbPath)
        task.arguments = arguments
        task.standardOutput = Pipe()
        task.standardError = Pipe()
        do {
            try task.run()
        } catch {
            print("Could not setup USB forwarding: \(error)")
        }
    }
}
