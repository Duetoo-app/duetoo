import XCTest
@testable import DuetooCore

final class UsbTunnelHealthTests: XCTestCase {
    func test_adbMissing() {
        XCTAssertEqual(
            UsbTunnelHealthPolicy.classify(
                adbFound: false,
                serialCount: 1,
                reverseExitCodes: []
            ),
            .adbMissing
        )
    }

    func test_noDevices() {
        XCTAssertEqual(
            UsbTunnelHealthPolicy.classify(
                adbFound: true,
                serialCount: 0,
                reverseExitCodes: []
            ),
            .noDevices
        )
    }

    func test_healthyWhenAllExitsZero() {
        XCTAssertEqual(
            UsbTunnelHealthPolicy.classify(
                adbFound: true,
                serialCount: 2,
                reverseExitCodes: [0, 0]
            ),
            .healthy
        )
    }

    func test_reverseFailedOnNonZero() {
        XCTAssertEqual(
            UsbTunnelHealthPolicy.classify(
                adbFound: true,
                serialCount: 2,
                reverseExitCodes: [0, 1]
            ),
            .reverseFailed
        )
    }

    func test_shouldRetryUnhealthyOnly() {
        XCTAssertFalse(UsbTunnelHealthPolicy.shouldRetry(.healthy))
        XCTAssertTrue(UsbTunnelHealthPolicy.shouldRetry(.adbMissing))
        XCTAssertTrue(UsbTunnelHealthPolicy.shouldRetry(.noDevices))
        XCTAssertTrue(UsbTunnelHealthPolicy.shouldRetry(.reverseFailed))
    }

    func test_processTimeoutDefault() {
        XCTAssertEqual(UsbTunnelHealthPolicy.processTimeoutSeconds, 3, accuracy: 0.001)
    }

    func test_plannerHealthAfterRefresh() {
        XCTAssertEqual(
            AdbReversePlanner.healthAfterRefresh(
                adbFound: true,
                serials: ["a"],
                reverseExitCodes: [0]
            ),
            .healthy
        )
    }

    func test_reverseListContainsPort() {
        let list = """
        UsbFfs tcp:7100 tcp:7100
        UsbFfs tcp:5037 tcp:5037
        """
        XCTAssertTrue(
            AdbReversePlanner.reverseListContains(port: 7100, listOutput: list)
        )
        XCTAssertFalse(
            AdbReversePlanner.reverseListContains(port: 7101, listOutput: list)
        )
    }

    func test_listReverseArguments() {
        XCTAssertEqual(
            AdbReversePlanner.listReverseArguments(serial: "abc"),
            ["-s", "abc", "reverse", "--list"]
        )
    }
}
