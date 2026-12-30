import XCTest
@testable import DuetooCore

final class LocalizationBundleTests: XCTestCase {
    func testEnglishAndArabicTablesHaveExactKeyParityAndNonEmptyValues() {
        let en = L10n.allEntries(for: .english)
        let ar = L10n.allEntries(for: .arabic)

        XCTAssertFalse(en.isEmpty, "en.lproj/Localizable.strings should load entries")
        XCTAssertEqual(
            Set(en.keys),
            Set(ar.keys),
            "en.lproj and ar.lproj must contain the exact same localization keys"
        )

        for (key, enVal) in en {
            XCTAssertFalse(enVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty EN value for \(key)")
            let arVal = ar[key] ?? ""
            XCTAssertFalse(arVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty AR value for \(key)")
        }
    }

    func testDynamicLookupSwitchesBetweenEnglishAndArabic() {
        XCTAssertEqual(L10n.string("pairing.title.default", language: .english), "Pair a device")
        XCTAssertEqual(L10n.string("pairing.title.default", language: .arabic), "اقتران جهاز")
        XCTAssertEqual(L10n.string("pairing.tab.scan_qr", language: .arabic), "مسح كود QR")
    }
}
