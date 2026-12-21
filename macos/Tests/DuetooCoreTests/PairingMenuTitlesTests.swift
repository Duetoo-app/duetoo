import XCTest
@testable import DuetooCore

final class PairingMenuTitlesTests: XCTestCase {
    func test_pairNewDeviceFormatsCountdown() {
        XCTAssertEqual(
            PairingMenuTitles.pairNewDevice(remainingSeconds: 0),
            "Pair New Device…"
        )
        XCTAssertEqual(
            PairingMenuTitles.pairNewDevice(remainingSeconds: 41),
            "Waiting for new device… (0:41)"
        )
        XCTAssertEqual(
            PairingMenuTitles.pairNewDevice(remainingSeconds: 125),
            "Waiting for new device… (2:05)"
        )
    }

    func test_panelCountdownFormats() {
        XCTAssertEqual(
            PairingMenuTitles.panelCountdown(remainingSeconds: 0),
            "0:00 left"
        )
        XCTAssertEqual(
            PairingMenuTitles.panelCountdown(remainingSeconds: 61),
            "1:01 left"
        )
    }
}
