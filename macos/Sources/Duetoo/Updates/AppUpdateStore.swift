import AppKit
import DuetooCore
import Foundation

/// Spec 058 — Checks `/v1/app/version` for optional/forced updates, reports pending
/// anonymous crashes to `/v1/crash/report`, and exports PII-free diagnostic logs.
@MainActor
final class AppUpdateStore: ObservableObject {
    static let shared = AppUpdateStore()

    @Published private(set) var decision: AppUpdateDecision = .upToDate
    @Published private(set) var isChecking = false

    let currentVersion: String
    private let apiBaseURL: URL?

    init() {
        self.currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        if let raw = ProcessInfo.processInfo.environment["DUETOO_LICENSING_API_URL"]
            ?? Bundle.main.object(forInfoDictionaryKey: "DuetooLicensingAPIURL") as? String,
           let url = URL(string: raw), !raw.isEmpty {
            self.apiBaseURL = url
        } else {
            self.apiBaseURL = nil
        }
    }

    func checkForUpdates() async {
        guard let base = apiBaseURL else { return }
        var components = URLComponents(
            url: base.appendingPathComponent("v1/app/version"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "platform", value: "macos"),
            URLQueryItem(name: "current_version", value: currentVersion)
        ]
        guard let url = components?.url else { return }
        isChecking = true
        defer { isChecking = false }

        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let info = try? JSONDecoder().decode(AppReleaseInfo.self, from: data)
        else {
            return
        }
        decision = AppVersionPolicy.evaluate(currentVersion: currentVersion, release: info)
    }

    func installCrashHandlerAndFlushPending() {
        NSSetUncaughtExceptionHandler { exception in
            AppUpdateStore.writePendingCrash(
                reason: exception.name.rawValue,
                detail: (exception.reason ?? "") + "\n" + exception.callStackSymbols.prefix(12).joined(separator: "\n")
            )
        }
        Task {
            await flushPendingCrashIfAny()
        }
    }

    private func flushPendingCrashIfAny() async {
        let fileURL = Self.pendingCrashFileURL()
        guard let data = try? Data(contentsOf: fileURL),
              let record = try? JSONDecoder().decode(PendingCrashRecord.self, from: data)
        else { return }
        try? FileManager.default.removeItem(at: fileURL)

        PostHogClient.shared.capture(
            .sessionStarted,
            properties: ["event_kind": "crash_recovered", "crash_reason": record.reason]
        )
        guard let base = apiBaseURL else { return }
        var req = URLRequest(url: base.appendingPathComponent("v1/crash/report"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 8
        let payload: [String: String] = [
            "host_id": TrialLicenseStore.shared.hostId,
            "platform": "macos",
            "app_version": record.appVersion,
            "os_version": record.osVersion,
            "reason": record.reason,
            "detail": record.detail
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        _ = try? await URLSession.shared.data(for: req)
    }

    /// Exports a PII-free diagnostic log file to `~/Downloads/Duetoo/` and reveals it in Finder.
    func exportDiagnosticLogs() -> URL? {
        guard let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = downloads.appendingPathComponent("Duetoo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = Int(Date().timeIntervalSince1970)
        let outURL = dir.appendingPathComponent("Duetoo-Diagnostics-\(stamp).txt")
        let osVer = ProcessInfo.processInfo.operatingSystemVersionString
        let report = """
        === Duetoo Diagnostic Report (PII-Free) ===
        Timestamp: \(ISO8601DateFormatter().string(from: Date()))
        App Version: \(currentVersion)
        macOS Version: \(osVer)
        Anonymous Host Hash: \(TrialLicenseStore.shared.hostId.prefix(16))...
        License State: \(TrialLicenseStore.shared.runtimeState)
        Screen Recording Granted: \(CGPreflightScreenCaptureAccess())
        """
        do {
            try report.write(to: outURL, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([outURL])
            return outURL
        } catch {
            return nil
        }
    }

    private struct PendingCrashRecord: Codable {
        let appVersion: String
        let osVersion: String
        let reason: String
        let detail: String
    }

    private nonisolated static func pendingCrashFileURL() -> URL {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Logs/Duetoo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("pending-crash.json")
    }

    private nonisolated static func writePendingCrash(reason: String, detail: String) {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let record = PendingCrashRecord(
            appVersion: version,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            reason: reason,
            detail: String(detail.prefix(1800))
        )
        if let data = try? JSONEncoder().encode(record) {
            try? data.write(to: pendingCrashFileURL(), options: .atomic)
        }
    }
}
