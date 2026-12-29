import Foundation

/// Builds `adb reverse` argv so multiple USB devices each get a tunnel.
///
/// Unscoped `adb reverse` fails with "more than one device/emulator" when
/// phone + MatePad are both attached — the client then shows tunnel-closed.
public enum AdbReversePlanner {
    public static func devicesArguments() -> [String] {
        ["devices", "-l"]
    }

    public static func parseSerials(devicesOutput: String) -> [String] {
        devicesOutput
            .split(whereSeparator: \.isNewline)
            .compactMap { line -> String? in
                let parts = line.split(whereSeparator: \.isWhitespace)
                guard parts.count >= 2 else { return nil }
                let serial = String(parts[0])
                let state = String(parts[1])
                guard state == "device", serial != "List" else { return nil }
                return serial
            }
    }

    public static func reverseArguments(port: UInt16, serial: String) -> [String] {
        ["-s", serial, "reverse", "tcp:\(port)", "tcp:\(port)"]
    }

    public static func unscopedReverseArguments(port: UInt16) -> [String] {
        ["reverse", "tcp:\(port)", "tcp:\(port)"]
    }

    public static func listReverseArguments(serial: String) -> [String] {
        ["-s", serial, "reverse", "--list"]
    }

    /// Spec 052 — Grants Android 10+ background clipboard read so Android → Mac copy
    /// works seamlessly like Apple Universal Clipboard without switching back to Duetoo.
    public static func clipboardBackgroundGrantArguments(
        serial: String,
        packageName: String = "com.dutoo.dutoo"
    ) -> [String] {
        [
            "-s",
            serial,
            "shell",
            "appops",
            "set",
            packageName,
            "READ_CLIPBOARD_IN_BACKGROUND",
            "allow"
        ]
    }

    /// True when `adb reverse --list` shows a tcp forward for `port`.
    public static func reverseListContains(
        port: UInt16,
        listOutput: String
    ) -> Bool {
        let needle = "tcp:\(port)"
        return listOutput
            .split(whereSeparator: \.isNewline)
            .contains { line in
                line.contains(needle)
            }
    }

    /// One argv list per device. Falls back to unscoped when none listed
    /// (cable not enumerated yet / single-device race).
    public static func reverseCommands(port: UInt16, serials: [String]) -> [[String]] {
        if serials.isEmpty {
            return [unscopedReverseArguments(port: port)]
        }
        return serials.map { reverseArguments(port: port, serial: $0) }
    }

    /// Summarize a refresh after devices + reverse exit codes are known.
    public static func healthAfterRefresh(
        adbFound: Bool,
        serials: [String],
        reverseExitCodes: [Int32]
    ) -> UsbTunnelHealth {
        UsbTunnelHealthPolicy.classify(
            adbFound: adbFound,
            serialCount: serials.count,
            reverseExitCodes: reverseExitCodes
        )
    }
}
