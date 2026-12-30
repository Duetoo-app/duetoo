import XCTest
@testable import DuetooCore

final class LicenseKeyFormatterTests: XCTestCase {
    func testNormalizeUppercasesAndTrims() {
        XCTAssertEqual(
            LicenseKeyFormatter.normalize("  duetoo-ab12-cd34-ef56 \n"),
            "DUETOO-AB12-CD34-EF56"
        )
    }

    func testPlausibleKeyValidation() {
        XCTAssertTrue(LicenseKeyFormatter.isPlausibleKey("DUETOO-ABCD-1234-EF56"))
        XCTAssertTrue(LicenseKeyFormatter.isPlausibleKey("pro_founder_2026"))
        XCTAssertFalse(LicenseKeyFormatter.isPlausibleKey("short"))
        XCTAssertFalse(LicenseKeyFormatter.isPlausibleKey("DUETOO WITH SPACES"))
        XCTAssertFalse(LicenseKeyFormatter.isPlausibleKey("DUETOO!@#$%"))
    }
}
