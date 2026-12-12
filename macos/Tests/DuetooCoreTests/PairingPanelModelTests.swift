import XCTest
@testable import DuetooCore

final class PairingPanelModelTests: XCTestCase {
    func test_pairNewDeviceDefaultsToQrTab() {
        let model = PairingPanelModel.initial(reason: .pairNewDevice)
        XCTAssertEqual(model.tab, .scanQR)
        XCTAssertEqual(model.permission, .viewOnly)
        XCTAssertTrue(model.remember)
        XCTAssertTrue(model.startStreamingImmediately)
    }

    func test_incomingAcceptDefaultsToEnterCode() {
        let model = PairingPanelModel.initial(reason: .incomingAccept)
        XCTAssertEqual(model.tab, .enterCode)
    }

    func test_wrongCodeKeepsPanelSemantics() {
        var model = PairingPanelModel.initial(reason: .incomingAccept)
        model.codeDigits = "000000"
        model.applyWrongCode(remaining: 2)
        XCTAssertEqual(model.codeDigits, "")
        XCTAssertEqual(model.triesLeft, 2)
        XCTAssertEqual(model.errorText, "Code doesn't match — 2 tries left")
    }

    func test_invalidInputAndClearError() {
        var model = PairingPanelModel.initial(reason: .incomingAccept)
        model.applyInvalidInput()
        XCTAssertEqual(model.errorText, "Enter 6 digits")
        model.clearError()
        XCTAssertNil(model.errorText)
        XCTAssertNil(model.triesLeft)
    }

    func test_countdownFormatters() {
        var model = PairingPanelModel.initial(reason: .pairNewDevice)
        model.updateCountdown(remainingSeconds: 45)
        XCTAssertFalse(model.countdownText.isEmpty)
        model.updateQrCountdown(remainingSeconds: 90)
        XCTAssertEqual(model.qrCountdownText, "1:30")
        model.updateQrCountdown(remainingSeconds: 9)
        XCTAssertEqual(model.qrCountdownText, "0:09")
    }
}
