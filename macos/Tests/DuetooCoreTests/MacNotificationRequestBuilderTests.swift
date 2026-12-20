import XCTest
@testable import DuetooCore

/// T-23-15: request builder + sanitizer tables.
final class MacNotificationRequestBuilderTests: XCTestCase {
    private let deviceId = Data([0xAB, 0xCD])
    private let app = NotificationAppInfo(
        appId: 1,
        packageName: "com.example.chat",
        label: "Chat",
        iconHash: Data(repeating: 1, count: 8)
    )

    func test_identifierThreadSubtitleAndPassiveFlags() {
        let request = MacNotificationRequestBuilder.build(
            notifId: 0x1122_3344_5566_7788,
            flags: [.catchUp],
            title: "Hi",
            text: "Yo",
            app: app,
            deviceId: deviceId,
            deviceName: "Pad",
            preview: .always
        )
        XCTAssertEqual(
            request.identifier,
            "duetoo.android.abcd.1122334455667788"
        )
        XCTAssertEqual(
            request.threadIdentifier,
            "abcd.com.example.chat"
        )
        XCTAssertEqual(request.subtitle, "Chat · Pad")
        XCTAssertEqual(request.title, "Hi")
        XCTAssertEqual(request.body, "Yo")
        XCTAssertEqual(request.interruptionLevel, .passive)
    }

    func test_silentAndUpdateArePassive() {
        for flags: AndroidNotificationPostFlags in [[.silent], [.update]] {
            let request = MacNotificationRequestBuilder.build(
                notifId: 1,
                flags: flags,
                title: "T",
                text: "B",
                app: app,
                deviceId: deviceId,
                deviceName: "Pad",
                preview: .always
            )
            XCTAssertEqual(request.interruptionLevel, .passive)
        }
        let live = MacNotificationRequestBuilder.build(
            notifId: 1,
            flags: [],
            title: "T",
            text: "B",
            app: app,
            deviceId: deviceId,
            deviceName: "Pad",
            preview: .always
        )
        XCTAssertEqual(live.interruptionLevel, .active)
    }

    func test_previewHideAndAppNameOnly() {
        let hide = MacNotificationRequestBuilder.build(
            notifId: 1,
            flags: [],
            title: "Secret",
            text: "Body",
            app: app,
            deviceId: deviceId,
            deviceName: "Pad",
            preview: .hideContent
        )
        XCTAssertEqual(hide.title, "Chat")
        XCTAssertEqual(hide.body, "Notification")

        let appOnly = MacNotificationRequestBuilder.build(
            notifId: 1,
            flags: [],
            title: "Secret",
            text: "Body",
            app: app,
            deviceId: deviceId,
            deviceName: "Pad",
            preview: .appNameOnly
        )
        XCTAssertEqual(appOnly.title, "Chat")
        XCTAssertEqual(appOnly.body, "")
    }

    func test_emptyTitleFallsBackToAppLabel() {
        let request = MacNotificationRequestBuilder.build(
            notifId: 1,
            flags: [],
            title: "",
            text: "Body",
            app: app,
            deviceId: deviceId,
            deviceName: "Pad",
            preview: .always
        )
        XCTAssertEqual(request.title, "Chat")
    }

    func test_sanitizerStripsControlsBidiAndCaps() {
        let controls = "Hi\u{0001}there\u{009F}"
        XCTAssertEqual(
            NotificationSanitizer.sanitizeTitle(controls),
            "Hithere"
        )

        let bidi = "a\u{202E}b\u{2066}c\u{2069}d"
        XCTAssertEqual(
            NotificationSanitizer.sanitizeTitle(bidi),
            "abcd"
        )

        let newlines = "a\n\n\n\n\nb"
        XCTAssertEqual(
            NotificationSanitizer.sanitizeBody(newlines),
            "a\n\n\nb"
        )

        let longTitle = String(repeating: "x", count: 200)
        XCTAssertEqual(
            NotificationSanitizer.sanitizeTitle(longTitle).count,
            120
        )
        let longBody = String(repeating: "y", count: 500)
        XCTAssertEqual(
            NotificationSanitizer.sanitizeBody(longBody).count,
            400
        )
    }

    func test_sanitizerPreservesArabicAndEmoji() {
        let arabic = "مرحبا"
        let emoji = "Hello 👋🌍"
        XCTAssertEqual(
            NotificationSanitizer.sanitizeTitle(arabic),
            arabic
        )
        XCTAssertEqual(
            NotificationSanitizer.sanitizeBody(emoji),
            emoji
        )
    }

    func test_builderIsDeterministic() {
        let a = MacNotificationRequestBuilder.build(
            notifId: 9,
            flags: [.update],
            title: "T",
            text: "B",
            app: app,
            deviceId: deviceId,
            deviceName: "Pad",
            preview: .always
        )
        let b = MacNotificationRequestBuilder.build(
            notifId: 9,
            flags: [.update],
            title: "T",
            text: "B",
            app: app,
            deviceId: deviceId,
            deviceName: "Pad",
            preview: .always
        )
        XCTAssertEqual(a, b)
    }
}
