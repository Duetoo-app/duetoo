import XCTest
@testable import DuetooCore

final class LocalizationCopyCoverageTests: XCTestCase {
    func testControlCenterCopyEnglishAndArabicAllStringsNonEmpty() {
        for lang in AppLanguage.allCases {
            let copy = ControlCenterCopy(language: lang)
            for tab in ControlCenterTab.allCases {
                XCTAssertFalse(copy.tabTitle(tab).isEmpty)
            }
            let values: [String] = [
                copy.displaysTitle, copy.displayModeTitle, copy.displayModeSubtitle,
                copy.sharpnessTitle, copy.sharpnessFooterOn, copy.sharpnessFooterOff,
                copy.sharedClipboardTitle, copy.sharedClipboardSubtitle,
                copy.fileDropTitle, copy.fileDropSubtitle,
                copy.notificationsTitle, copy.notificationsSubtitle,
                copy.zeroTapTitle, copy.zeroTapSubtitle,
                copy.devicesTitle, copy.devicesSubtitle, copy.pairDeviceButton,
                copy.pairingCountdown(45), copy.useAsWebcamMenu, copy.requestNotificationsMenu,
                copy.switchToViewOnlyMenu, copy.allowTouchControlMenu, copy.showPairingQrMenu,
                copy.disconnectMenu, copy.forgetDeviceMenu, copy.otherPairedDevicesHeader,
                copy.readyToConnectSubtitle, copy.inspectButton, copy.connectButton,
                copy.noPairedDevicesTitle, copy.noPairedDevicesBody, copy.showQrCodeButton,
                copy.fileDropTabSubtitle, copy.noFileDropTargetsTitle, copy.noFileDropTargetsBody,
                copy.chooseFilesButton, copy.releaseToSend("MatePad"),
                copy.dropFilesHereHint, copy.enableFileDropHint,
                copy.clipboardTitle, copy.clipboardSubtitle,
                copy.pauseClipboardTitle, copy.pauseClipboardSubtitle,
                copy.perDeviceClipboardHeader, copy.clipboardEmptyState,
                copy.settingsTitle, copy.settingsSubtitle,
                copy.qualityPresetTitle, copy.qualityPresetSubtitle,
                copy.autoStartDisplayTitle, copy.autoStartDisplaySubtitle,
                copy.latencyProbeTitle, copy.latencyProbeSubtitle,
                copy.macPermissionsTitle, copy.macPermissionsGranted, copy.macPermissionsNeeded,
                copy.hostEndpointTitle, copy.listeningPortFallback,
                copy.aboutDuetooButton, copy.quitDuetooButton
            ]
            XCTAssertTrue(values.allSatisfy { !$0.isEmpty })
        }
    }

    func testOnboardingCopyEnglishAndArabicAllStringsNonEmpty() {
        for lang in AppLanguage.allCases {
            let copy = OnboardingCopy(language: lang)
            let values: [String] = [
                copy.welcomeEyebrow, copy.welcomeTitleLine1, copy.welcomeTitleLine2,
                copy.welcomeSubtitle, copy.trustZeroCloud, copy.trustWifiUsb,
                copy.trustNoGms, copy.macLabel, copy.androidLabel,
                copy.permissionsTitleLine1, copy.permissionsTitleLine2, copy.permissionsSubtitle,
                copy.permissionOnBadge, copy.openSystemSettingsButton,
                copy.enabledCountText(1), copy.pairingEyebrow, copy.pairingTitle,
                copy.pairingSubtitle, copy.connectedTitle, copy.readyWifiLabel,
                copy.readyUsbLabel, copy.startPairingButton,
                copy.superpowersEyebrow, copy.superpowersTitle, copy.superpowersTrustFooter,
                copy.readyTitle, copy.readySubtitle, copy.menuBarLabel,
                copy.setUpLaterButton, copy.skipForNowButton, copy.backButton,
                copy.getStartedButton, copy.continueButton, copy.nextButton,
                copy.almostDoneButton, copy.openControlCenterButton,
                copy.languageSettingTitle, copy.languageSettingSubtitle,
                copy.welcomeGuideButton, copy.setupPermissionsButton
            ]
            XCTAssertTrue(values.allSatisfy { !$0.isEmpty })
            XCTAssertEqual(copy.powerCards.count, 4)

            for kind in OnboardingPermissionKind.allCases {
                XCTAssertFalse(copy.permissionTitle(kind).isEmpty)
                XCTAssertFalse(copy.permissionExplanation(kind).isEmpty)
                XCTAssertFalse(copy.permissionBreadcrumb(kind).isEmpty)
            }
            XCTAssertNil(copy.permissionTip(.screenRecording))
            XCTAssertNotNil(copy.permissionTip(.accessibility))

            for mode in OnboardingPairingMode.allCases {
                XCTAssertFalse(copy.pairingModeLabel(mode).isEmpty)
                XCTAssertEqual(copy.pairingSteps(for: mode).count, 3)
            }
        }
    }

    func testAppLanguageMetadataAndToggle() {
        XCTAssertEqual(AppLanguage.english.toggled, .arabic)
        XCTAssertEqual(AppLanguage.arabic.toggled, .english)
        XCTAssertTrue(AppLanguage.arabic.isRTL)
        XCTAssertFalse(AppLanguage.english.isRTL)
        XCTAssertEqual(AppLanguage.english.displayName, "English")
        XCTAssertEqual(AppLanguage.arabic.displayName, "العربية")
        XCTAssertEqual(AppLanguage.english.switchButtonLabel, "العربية")
        XCTAssertEqual(AppLanguage.arabic.switchButtonLabel, "EN")
        XCTAssertEqual(AppLanguage.resolve(storedCode: "ar", preferredLanguages: ["en-US"]), .arabic)
        XCTAssertEqual(AppLanguage.resolve(storedCode: nil, preferredLanguages: ["ar-EG"]), .arabic)
        XCTAssertEqual(AppLanguage.resolve(storedCode: nil, preferredLanguages: ["en-US"]), .english)
    }
}
