import Foundation
import DuetooCore

/// Retries `adb reverse` per attached serial so phone + MatePad both tunnel.
final class ADBReverseKeeper {
    private let port: UInt16
    private let queue: DispatchQueue
    private var timer: DispatchSourceTimer?
    private var inFlight = false
    private var grantedClipboardSerials: Set<String> = []
    private(set) var lastHealth: UsbTunnelHealth = .noDevices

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
        inFlight = true
        queue.async { [weak self] in
            defer { self?.inFlight = false }
            guard let self else { return }
            guard let adbPath = Self.resolveAdbPath() else {
                self.lastHealth = .adbMissing
                print("adb not found; skipping USB forwarding")
                return
            }
            let listed = Self.runCapturing(
                adbPath: adbPath,
                arguments: AdbReversePlanner.devicesArguments(),
                timeout: UsbTunnelHealthPolicy.processTimeoutSeconds
            )
            let serials = AdbReversePlanner.parseSerials(devicesOutput: listed.stdout)
            self.grantBackgroundClipboardIfNeeded(adbPath: adbPath, serials: serials)
            let commands = AdbReversePlanner.reverseCommands(
                port: self.port,
                serials: serials
            )
            var codes: [Int32] = []
            for args in commands {
                let result = Self.runCapturing(
                    adbPath: adbPath,
                    arguments: args,
                    timeout: UsbTunnelHealthPolicy.processTimeoutSeconds
                )
                codes.append(result.exitCode)
            }
            let health = AdbReversePlanner.healthAfterRefresh(
                adbFound: true,
                serials: serials,
                reverseExitCodes: codes
            )
            self.lastHealth = health
            if health != .healthy {
                print("USB tunnel health: \(health)")
            }
        }
    }

    private func grantBackgroundClipboardIfNeeded(adbPath: String, serials: [String]) {
        let attached = Set(serials)
        grantedClipboardSerials = grantedClipboardSerials.intersection(attached)
        for serial in serials where !grantedClipboardSerials.contains(serial) {
            let result = Self.runCapturing(
                adbPath: adbPath,
                arguments: AdbReversePlanner.clipboardBackgroundGrantArguments(serial: serial),
                timeout: UsbTunnelHealthPolicy.processTimeoutSeconds
            )
            grantedClipboardSerials.insert(serial)
            if result.exitCode == 0 {
                DuetooLog.log("Granted READ_CLIPBOARD_IN_BACKGROUND for USB device \(serial)")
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

    private struct ProcessResult {
        var stdout: String
        var exitCode: Int32
    }

    private static func runCapturing(
        adbPath: String,
        arguments: [String],
        timeout: TimeInterval
    ) -> ProcessResult {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: adbPath)
        task.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        task.standardOutput = outPipe
        task.standardError = errPipe
        do {
            try task.run()
        } catch {
            print("Could not run adb \(arguments): \(error)")
            return ProcessResult(stdout: "", exitCode: -1)
        }
        let deadline = Date().addingTimeInterval(timeout)
        while task.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if task.isRunning {
            task.terminate()
            task.waitUntilExit()
            return ProcessResult(stdout: "", exitCode: -1)
        }
        task.waitUntilExit()
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        let stdout = String(data: data, encoding: .utf8) ?? ""
        return ProcessResult(stdout: stdout, exitCode: task.terminationStatus)
    }
}
