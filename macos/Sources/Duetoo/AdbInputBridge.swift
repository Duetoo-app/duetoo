import DuetooCore
import Foundation

/// Optional Developer Mode (ADB) input injector & live health monitor (Spec 025 Phase 2).
/// Runs only while a Reverse Cast viewer is open; falls back cleanly when ADB is absent.
final class AdbInputBridge {
    private let pollQueue = DispatchQueue(label: "com.dutoo.adb-input-poll")
    private let execQueue = DispatchQueue(label: "com.dutoo.adb-input-exec")
    private var timer: DispatchSourceTimer?
    private var lastDevices: [AdbDeviceDescriptor] = []
    private var modelCache: [String: String] = [:]
    private var downNorm: (x: UInt16, y: UInt16)?
    private var downTimeMs: UInt32 = 0
    private var lastScrollTimeMs: UInt32 = 0

    var onAttachedDevicesChanged: (([AdbDeviceDescriptor]) -> Void)?

    func startMonitoring() {
        pollQueue.async { [weak self] in
            guard let self, self.timer == nil else { return }
            let source = DispatchSource.makeTimerSource(queue: self.pollQueue)
            source.schedule(deadline: .now(), repeating: 2.0)
            source.setEventHandler { [weak self] in
                self?.pollOnce()
            }
            self.timer = source
            source.resume()
        }
    }

    func stopMonitoring() {
        pollQueue.async { [weak self] in
            self?.timer?.cancel()
            self?.timer = nil
            self?.modelCache.removeAll()
            self?.publishDevices([])
        }
        execQueue.async { [weak self] in
            self?.downNorm = nil
        }
    }

    func isOptedIn(for deviceId: Data) -> Bool {
        UserDefaults.standard.bool(forKey: Self.optInKey(deviceId))
    }

    func setOptedIn(_ enabled: Bool, for deviceId: Data) {
        UserDefaults.standard.set(enabled, forKey: Self.optInKey(deviceId))
    }

    static func clearOptIn(for deviceId: Data) {
        UserDefaults.standard.removeObject(forKey: optInKey(deviceId))
    }

    func sendPointer(
        _ event: CastPointerEvent,
        serial: String,
        screenWidth: Int,
        screenHeight: Int
    ) {
        execQueue.async { [weak self] in
            guard let self, let adbPath = Self.resolveAdbPath() else { return }
            switch event.action {
            case .down:
                self.downNorm = (event.normX, event.normY)
                self.downTimeMs = event.timestampMs
            case .move:
                break
            case .cancel:
                self.downNorm = nil
            case .up:
                self.dispatchUp(
                    event: event,
                    serial: serial,
                    adbPath: adbPath,
                    screenWidth: screenWidth,
                    screenHeight: screenHeight
                )
            case .scroll:
                self.dispatchScroll(
                    event: event,
                    serial: serial,
                    adbPath: adbPath,
                    screenWidth: screenWidth,
                    screenHeight: screenHeight
                )
            }
        }
    }

    private func dispatchUp(
        event: CastPointerEvent,
        serial: String,
        adbPath: String,
        screenWidth: Int,
        screenHeight: Int
    ) {
        guard let start = downNorm else { return }
        downNorm = nil
        let dx = abs(Int(event.normX) - Int(start.x))
        let dy = abs(Int(event.normY) - Int(start.y))
        let duration = Int(event.timestampMs &- downTimeMs)
        let args: [String]
        if dx < 600 && dy < 600 {
            if duration >= 450 {
                args = AdbInputCommandBuilder.swipe(
                    serial: serial,
                    fromNormX: start.x,
                    fromNormY: start.y,
                    toNormX: start.x,
                    toNormY: start.y,
                    durationMs: max(450, min(2000, duration)),
                    screenWidth: screenWidth,
                    screenHeight: screenHeight
                )
            } else {
                args = AdbInputCommandBuilder.tap(
                    serial: serial,
                    normX: event.normX,
                    normY: event.normY,
                    screenWidth: screenWidth,
                    screenHeight: screenHeight
                )
            }
        } else {
            args = AdbInputCommandBuilder.swipe(
                serial: serial,
                fromNormX: start.x,
                fromNormY: start.y,
                toNormX: event.normX,
                toNormY: event.normY,
                durationMs: max(80, min(1500, duration)),
                screenWidth: screenWidth,
                screenHeight: screenHeight
            )
        }
        Self.runAdb(adbPath: adbPath, arguments: args)
    }

    private func dispatchScroll(
        event: CastPointerEvent,
        serial: String,
        adbPath: String,
        screenWidth: Int,
        screenHeight: Int
    ) {
        if event.timestampMs &- lastScrollTimeMs < 110 { return }
        lastScrollTimeMs = event.timestampMs
        let shiftX = Int(event.deltaX) * 260
        let shiftY = Int(event.deltaY) * 260
        let endX = UInt16(max(0, min(65535, Int(event.normX) + shiftX)))
        let endY = UInt16(max(0, min(65535, Int(event.normY) + shiftY)))
        let args = AdbInputCommandBuilder.swipe(
            serial: serial,
            fromNormX: event.normX,
            fromNormY: event.normY,
            toNormX: endX,
            toNormY: endY,
            durationMs: 110,
            screenWidth: screenWidth,
            screenHeight: screenHeight
        )
        Self.runAdb(adbPath: adbPath, arguments: args)
    }

    /// Returns `true` if handled via ADB, or `false` if caller should fall back to UTF-8 wire.
    func sendKey(_ event: CastKeyEvent, serial: String) -> Bool {
        guard let args = AdbInputCommandBuilder.key(serial: serial, event: event) else {
            return false
        }
        execQueue.async {
            guard let adbPath = Self.resolveAdbPath() else { return }
            Self.runAdb(adbPath: adbPath, arguments: args)
        }
        return true
    }

    func sendNav(_ action: CastNavAction, serial: String) {
        let args = AdbInputCommandBuilder.nav(serial: serial, action: action.action)
        execQueue.async {
            guard let adbPath = Self.resolveAdbPath() else { return }
            Self.runAdb(adbPath: adbPath, arguments: args)
        }
    }

    private func pollOnce() {
        guard let adbPath = Self.resolveAdbPath() else {
            publishDevices([])
            return
        }
        let stdout = Self.runCapturing(adbPath: adbPath, arguments: AdbReversePlanner.devicesArguments())
        let serials = AdbReversePlanner.parseSerials(devicesOutput: stdout)
        let activeSet = Set(serials)
        modelCache = modelCache.filter { activeSet.contains($0.key) }
        let devices: [AdbDeviceDescriptor] = serials.map { serial in
            let model: String
            if let cached = modelCache[serial] {
                model = cached
            } else {
                let raw = Self.runCapturing(
                    adbPath: adbPath,
                    arguments: ["-s", serial, "shell", "getprop", "ro.product.model"]
                ).trimmingCharacters(in: .whitespacesAndNewlines)
                modelCache[serial] = raw
                model = raw
            }
            return AdbDeviceDescriptor(serial: serial, model: model)
        }
        publishDevices(devices)
    }

    private func publishDevices(_ devices: [AdbDeviceDescriptor]) {
        if devices == lastDevices { return }
        lastDevices = devices
        DispatchQueue.main.async { [weak self] in
            self?.onAttachedDevicesChanged?(devices)
        }
    }

    private static func optInKey(_ deviceId: Data) -> String {
        let hex = deviceId.map { String(format: "%02x", $0) }.joined()
        return "duetoo.enhancedControl.\(hex)"
    }

    private static func resolveAdbPath() -> String? {
        let candidates = [
            NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb",
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func runAdb(adbPath: String, arguments: [String]) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: adbPath)
        proc.arguments = arguments
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
    }

    private static func runCapturing(adbPath: String, arguments: [String]) -> String {
        let proc = Process()
        let out = Pipe()
        proc.executableURL = URL(fileURLWithPath: adbPath)
        proc.arguments = arguments
        proc.standardOutput = out
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }
}
