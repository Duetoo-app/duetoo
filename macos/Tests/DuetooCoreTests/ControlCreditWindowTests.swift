import XCTest
@testable import DuetooCore

final class ControlCreditWindowTests: XCTestCase {
    func test_consumeSpendsAndRefusesOverdraft() {
        var window = CreditWindow(262_144)
        XCTAssertTrue(window.consume(262_144))
        XCTAssertEqual(window.available, 0)
        XCTAssertFalse(window.consume(1))
        XCTAssertEqual(window.available, 0)
    }

    func test_growAddsUpToTheWindowCeiling() {
        var window = CreditWindow(5)
        XCTAssertTrue(window.grow(10))
        XCTAssertEqual(window.available, 15)
        XCTAssertEqual(window.headroom, CreditWindow.maxWindow - 15)
        XCTAssertFalse(window.grow(CreditWindow.maxWindow))
        XCTAssertEqual(window.available, 15)
        XCTAssertTrue(window.grow(CreditWindow.maxWindow - 15))
        XCTAssertEqual(window.available, CreditWindow.maxWindow)
        XCTAssertEqual(window.headroom, 0)
    }

    func test_initialValueIsClampedToTheCeiling() {
        XCTAssertEqual(CreditWindow(UInt32.max).available, CreditWindow.maxWindow)
    }
}
