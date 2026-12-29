import XCTest
@testable import DuetooCore

final class AppLanguageTests: XCTestCase {
    func testResolvePrefersStoredCode() {
        XCTAssertEqual(
            AppLanguage.resolve(storedCode: "ar", preferredLanguages: ["en-US"]),
            .arabic
        )
        XCTAssertEqual(
            AppLanguage.resolve(storedCode: "en", preferredLanguages: ["ar-EG"]),
            .english
        )
    }

    func testResolveFallsBackToPreferredLanguages() {
        XCTAssertEqual(
            AppLanguage.resolve(storedCode: nil, preferredLanguages: ["ar-EG", "en-US"]),
            .arabic
        )
        XCTAssertEqual(
            AppLanguage.resolve(storedCode: nil, preferredLanguages: ["ar"]),
            .arabic
        )
        XCTAssertEqual(
            AppLanguage.resolve(storedCode: nil, preferredLanguages: ["en-US"]),
            .english
        )
        XCTAssertEqual(
            AppLanguage.resolve(storedCode: "invalid", preferredLanguages: []),
            .english
        )
    }

    func testLanguagePropertiesAndToggle() {
        XCTAssertFalse(AppLanguage.english.isRTL)
        XCTAssertTrue(AppLanguage.arabic.isRTL)
        XCTAssertEqual(AppLanguage.english.toggled, .arabic)
        XCTAssertEqual(AppLanguage.arabic.toggled, .english)
        XCTAssertEqual(AppLanguage.english.switchButtonLabel, "العربية")
        XCTAssertEqual(AppLanguage.arabic.switchButtonLabel, "EN")
    }

    func testOnboardingCopyHasCompleteArabicAndEnglishTranslations() {
        let en = OnboardingCopy(language: .english)
        let ar = OnboardingCopy(language: .arabic)

        XCTAssertNotEqual(en.welcomeTitleLine1, ar.welcomeTitleLine1)
        XCTAssertNotEqual(en.permissionsTitleLine1, ar.permissionsTitleLine1)
        XCTAssertNotEqual(en.pairingTitle, ar.pairingTitle)
        XCTAssertNotEqual(en.readyTitle, ar.readyTitle)
        XCTAssertEqual(en.powerCards.count, 4)
        XCTAssertEqual(ar.powerCards.count, 4)
        XCTAssertEqual(en.pairingSteps(for: .wifi).count, 3)
        XCTAssertEqual(ar.pairingSteps(for: .usbCable).count, 3)
        XCTAssertNotNil(ar.permissionTip(.accessibility))
        XCTAssertNil(ar.permissionTip(.screenRecording))
        XCTAssertFalse(ar.enabledCountText(1).isEmpty)
        XCTAssertFalse(en.enabledCountText(1).isEmpty)

        let ccEn = ControlCenterCopy(language: .english)
        let ccAr = ControlCenterCopy(language: .arabic)
        for tab in ControlCenterTab.allCases {
            XCTAssertNotEqual(ccEn.tabTitle(tab), ccAr.tabTitle(tab))
        }
        XCTAssertNotEqual(ccEn.settingsTitle, ccAr.settingsTitle)
        XCTAssertNotEqual(ccEn.fileDropTitle, ccAr.fileDropTitle)
        XCTAssertNotEqual(ccEn.clipboardTitle, ccAr.clipboardTitle)
    }
}
