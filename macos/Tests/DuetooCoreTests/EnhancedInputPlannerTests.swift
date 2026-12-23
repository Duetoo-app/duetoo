import XCTest
import DuetooCore

final class EnhancedInputPlannerTests: XCTestCase {
    func test_policyShowsBannerOnlyWhenAdbDetectedAndNotYetOptedIn() {
        let standard = CastControlState(mode: .standard, reason: .user)
        let noAdb = EnhancedInputModePolicy.evaluate(
            standardState: standard,
            adbSerial: nil,
            enhancedOptIn: false,
            bannerDismissed: false
        )
        XCTAssertEqual(noAdb.effectiveMode, .standard)
        XCTAssertEqual(noAdb.route, .standardWire)
        XCTAssertFalse(noAdb.showOfferBanner)

        let withAdb = EnhancedInputModePolicy.evaluate(
            standardState: standard,
            adbSerial: "5QCUN25802G09187",
            enhancedOptIn: false,
            bannerDismissed: false
        )
        XCTAssertEqual(withAdb.effectiveMode, .standard)
        XCTAssertEqual(withAdb.route, .standardWire)
        XCTAssertTrue(withAdb.showOfferBanner)

        let dismissed = EnhancedInputModePolicy.evaluate(
            standardState: standard,
            adbSerial: "5QCUN25802G09187",
            enhancedOptIn: false,
            bannerDismissed: true
        )
        XCTAssertFalse(dismissed.showOfferBanner)
    }

    func test_policyActivatesEnhancedAndFallsBackToStandardWhenAdbDrops() {
        let standard = CastControlState(mode: .standard, reason: .user)
        let active = EnhancedInputModePolicy.evaluate(
            standardState: standard,
            adbSerial: "SERIAL123",
            enhancedOptIn: true,
            bannerDismissed: false
        )
        XCTAssertEqual(active.effectiveMode, .enhanced)
        XCTAssertEqual(active.route, .enhancedAdb(serial: "SERIAL123"))
        XCTAssertFalse(active.showOfferBanner)

        // Cable unplugged or Developer Mode disabled -> seamless fallback to Standard!
        let fallback = EnhancedInputModePolicy.evaluate(
            standardState: standard,
            adbSerial: nil,
            enhancedOptIn: true,
            bannerDismissed: false
        )
        XCTAssertEqual(fallback.effectiveMode, .standard)
        XCTAssertEqual(fallback.route, .standardWire)
        XCTAssertFalse(fallback.showOfferBanner)
    }

    func test_policyNeverInjectsWhenCastIsOff() {
        let off = CastControlState(mode: .off, reason: .castInactive)
        let result = EnhancedInputModePolicy.evaluate(
            standardState: off,
            adbSerial: "SERIAL123",
            enhancedOptIn: true,
            bannerDismissed: false
        )
        XCTAssertEqual(result.effectiveMode, .off)
        XCTAssertEqual(result.route, .none)
        XCTAssertFalse(result.showOfferBanner)
    }

    func test_policyAllowsEnhancedEvenWhenAccessibilityNotGranted() {
        let needsPerm = CastControlState(mode: .needsPermission, reason: .user)
        let active = EnhancedInputModePolicy.evaluate(
            standardState: needsPerm,
            adbSerial: "SERIAL123",
            enhancedOptIn: true,
            bannerDismissed: false
        )
        XCTAssertEqual(active.effectiveMode, .enhanced)
        XCTAssertEqual(active.route, .enhancedAdb(serial: "SERIAL123"))

        // If ADB drops and Accessibility was never enabled -> degrades cleanly to needsPermission.
        let dropped = EnhancedInputModePolicy.evaluate(
            standardState: needsPerm,
            adbSerial: nil,
            enhancedOptIn: true,
            bannerDismissed: false
        )
        XCTAssertEqual(dropped.effectiveMode, .needsPermission)
        XCTAssertEqual(dropped.route, .none)
    }

    func test_commandBuilderProducesExactAdbArguments() {
        let tap = AdbInputCommandBuilder.tap(
            serial: "S1",
            normX: 32768,
            normY: 65535,
            screenWidth: 1000,
            screenHeight: 2000
        )
        XCTAssertEqual(tap, ["-s", "S1", "shell", "input", "tap", "500", "1999"])

        let swipe = AdbInputCommandBuilder.swipe(
            serial: "S1",
            fromNormX: 0,
            fromNormY: 0,
            toNormX: 65535,
            toNormY: 65535,
            durationMs: 180,
            screenWidth: 1000,
            screenHeight: 2000
        )
        XCTAssertEqual(swipe, ["-s", "S1", "shell", "input", "swipe", "0", "0", "999", "1999", "180"])

        XCTAssertEqual(
            AdbInputCommandBuilder.nav(serial: "S1", action: .back),
            ["-s", "S1", "shell", "input", "keyevent", "4"]
        )
        XCTAssertEqual(
            AdbInputCommandBuilder.nav(serial: "S1", action: .home),
            ["-s", "S1", "shell", "input", "keyevent", "3"]
        )
        XCTAssertEqual(
            AdbInputCommandBuilder.key(
                serial: "S1",
                event: CastKeyEvent(action: .down, logicalKey: .enter, modifiers: 0, text: "")
            ),
            ["-s", "S1", "shell", "input", "keyevent", "66"]
        )
        XCTAssertEqual(
            AdbInputCommandBuilder.key(
                serial: "S1",
                event: CastKeyEvent(action: .text, logicalKey: .none, modifiers: 0, text: "hello world")
            ),
            ["-s", "S1", "shell", "input", "text", "hello%sworld"]
        )
        // Non-ASCII text returns nil so caller falls back to standard wire (which handles full UTF-8/Arabic).
        XCTAssertNil(
            AdbInputCommandBuilder.key(
                serial: "S1",
                event: CastKeyEvent(action: .text, logicalKey: .none, modifiers: 0, text: "مرحبا")
            )
        )
    }

    func test_commandBuilderHandlesNavNotificationsAndShellEscaping() {
        XCTAssertEqual(
            AdbInputCommandBuilder.nav(serial: "S1", action: .recents),
            ["-s", "S1", "shell", "input", "keyevent", "187"]
        )
        XCTAssertEqual(
            AdbInputCommandBuilder.nav(serial: "S1", action: .notifications),
            ["-s", "S1", "shell", "cmd", "statusbar", "expand-notifications"]
        )
        XCTAssertEqual(
            AdbInputCommandBuilder.key(
                serial: "S1",
                event: CastKeyEvent(action: .text, logicalKey: .none, modifiers: 0, text: "a$b")
            ),
            ["-s", "S1", "shell", "input", "text", "a\\$b"]
        )
    }

    func test_adbSerialMatcherMatchesUniqueDeviceAndRejectsAmbiguousOrUnrelated() {
        let matepad = AdbDeviceDescriptor(serial: "5QCUN25802G09187", model: "TXZ-W09")
        let realme = AdbDeviceDescriptor(serial: "R58M12345", model: "RMX3840")
        let attached = [matepad, realme]

        XCTAssertEqual(
            AdbSerialMatcher.match(deviceName: "TXZ-W09", attached: attached),
            "5QCUN25802G09187"
        )
        XCTAssertEqual(
            AdbSerialMatcher.match(deviceName: "Realme RMX3840", attached: attached),
            "R58M12345"
        )
        // Wi-Fi-only device with unrelated USB devices attached must never match!
        XCTAssertNil(
            AdbSerialMatcher.match(deviceName: "Pixel 9 Pro", attached: attached)
        )
        // Ambiguous duplicate models must never guess serials.first!
        let dupA = AdbDeviceDescriptor(serial: "SER_A", model: "RMX3840")
        let dupB = AdbDeviceDescriptor(serial: "SER_B", model: "RMX3840")
        XCTAssertNil(
            AdbSerialMatcher.match(deviceName: "RMX3840", attached: [dupA, dupB])
        )
        XCTAssertNil(AdbSerialMatcher.match(deviceName: "", attached: attached))
    }
}
