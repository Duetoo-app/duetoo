import XCTest
@testable import DuetooCore

/// Mostafa hand-test: two USB devices need per-serial `adb reverse`.
final class AdbReversePlannerTests: XCTestCase {
    func test_parseSerialsSkipsUnauthorizedAndHeader() {
        let output = """
        List of devices attached
        6034df18               device usb:1-1 product:RMX3840 model:RMX3840
        5QCUN25802G09187       device usb:0-1 product:TXZ-W09 model:TXZ_W09
        emulator-5554          offline
        deadbeef               unauthorized
        """
        XCTAssertEqual(
            AdbReversePlanner.parseSerials(devicesOutput: output),
            ["6034df18", "5QCUN25802G09187"]
        )
    }

    func test_parseSerialsEmptyWhenNone() {
        let output = "List of devices attached\n\n"
        XCTAssertEqual(AdbReversePlanner.parseSerials(devicesOutput: output), [])
    }

    func test_reverseArgumentsIncludeSerial() {
        XCTAssertEqual(
            AdbReversePlanner.reverseArguments(port: 7100, serial: "6034df18"),
            ["-s", "6034df18", "reverse", "tcp:7100", "tcp:7100"]
        )
    }

    func test_devicesListArguments() {
        XCTAssertEqual(AdbReversePlanner.devicesArguments(), ["devices", "-l"])
    }

    func test_commandsForTwoDevicesArePerSerial() {
        let cmds = AdbReversePlanner.reverseCommands(
            port: 7100,
            serials: ["6034df18", "5QCUN25802G09187"]
        )
        XCTAssertEqual(cmds.count, 2)
        XCTAssertEqual(cmds[0][0], "-s")
        XCTAssertEqual(cmds[0][1], "6034df18")
        XCTAssertEqual(cmds[1][1], "5QCUN25802G09187")
        XCTAssertFalse(
            cmds.contains(where: { $0.first == "reverse" }),
            "Unscoped reverse must not be used when serials are known"
        )
    }

    func test_commandsFallbackUnscopedWhenNoSerials() {
        let cmds = AdbReversePlanner.reverseCommands(port: 7100, serials: [])
        XCTAssertEqual(cmds, [["reverse", "tcp:7100", "tcp:7100"]])
    }

    func test_clipboardBackgroundGrantArguments() {
        XCTAssertEqual(
            AdbReversePlanner.clipboardBackgroundGrantArguments(serial: "6034df18"),
            [
                "-s",
                "6034df18",
                "shell",
                "appops",
                "set",
                "com.dutoo.dutoo",
                "READ_CLIPBOARD_IN_BACKGROUND",
                "allow"
            ]
        )
    }
}
