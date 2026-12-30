import XCTest
@testable import DuetooCore

/// T-23-13: consent tri-state, ask-once, Forget, policy, availability.
final class NotificationConsentTests: XCTestCase {
    private let deviceId = Data(repeating: 0x23, count: 16)
    private var prefs: InMemoryNotificationPreferences!

    override func setUp() {
        prefs = InMemoryNotificationPreferences()
    }

    func test_defaultConsentIsAsk() {
        XCTAssertEqual(
            prefs.consent(for: deviceId, record: makeRecord()),
            .ask
        )
    }

    func test_askOnceTransitionsAndEpochStamp() {
        let record = makeRecord(createdAt: 10)
        prefs.setConsent(.on, for: deviceId, epoch: record.epoch)
        XCTAssertEqual(
            prefs.consent(for: deviceId, record: record),
            .on
        )
        prefs.setConsent(.off, for: deviceId, epoch: record.epoch)
        XCTAssertEqual(
            prefs.consent(for: deviceId, record: record),
            .off
        )
        // Re-pair with new epoch clears effective consent.
        let rePaired = makeRecord(createdAt: 99)
        XCTAssertEqual(
            prefs.consent(for: deviceId, record: rePaired),
            .ask
        )
    }

    func test_forgetObserverClearsPrefs() {
        let record = makeRecord()
        prefs.setConsent(.on, for: deviceId, epoch: record.epoch)
        prefs.mute(package: "com.chat", deviceId: deviceId)
        prefs.setPreviewMode(.hideContent, for: deviceId)

        var forgotten: Data?
        let observer = NotificationForgetObserver(
            preferences: prefs,
            onForgotten: { forgotten = $0 }
        )
        observer.trustDidChange(.forgotten(deviceId: deviceId))

        XCTAssertEqual(forgotten, deviceId)
        XCTAssertEqual(
            prefs.consent(for: deviceId, record: record),
            .ask
        )
        XCTAssertTrue(prefs.mutedPackages(for: deviceId).isEmpty)
        XCTAssertEqual(prefs.previewMode(for: deviceId), .always)
    }

    func test_policyRequiresTrustedConsentOnAndOsUsable() {
        let record = makeRecord()
        var osUsable = true
        let policy = NotificationFeaturePolicy(
            preferences: prefs,
            trustRecord: { [deviceId] id in
                id == deviceId ? record : nil
            },
            osUsable: { osUsable }
        )

        XCTAssertTrue(
            policy.allows(
                direction: .inbound,
                deviceId: deviceId,
                permission: .viewOnly
            ),
            "ask allows channel for SOURCE_STATE / prompt"
        )

        prefs.setConsent(.off, for: deviceId, epoch: record.epoch)
        XCTAssertFalse(
            policy.allows(
                direction: .inbound,
                deviceId: deviceId,
                permission: .control
            )
        )

        prefs.setConsent(.on, for: deviceId, epoch: record.epoch)
        XCTAssertTrue(
            policy.allows(
                direction: .inbound,
                deviceId: deviceId,
                permission: .viewOnly
            )
        )
        osUsable = false
        XCTAssertFalse(
            policy.allows(
                direction: .inbound,
                deviceId: deviceId,
                permission: .viewOnly
            )
        )

        XCTAssertFalse(
            policy.allows(
                direction: .inbound,
                deviceId: Data(repeating: 0x99, count: 16),
                permission: .control
            ),
            "untrusted device denied"
        )
    }

    func test_availabilityWithoutBundleIsUnusable() {
        XCTAssertEqual(
            NotificationAvailability.status(bundleIdentifier: nil),
            .unusable
        )
        XCTAssertEqual(
            NotificationAvailability.status(bundleIdentifier: ""),
            .unusable
        )
        XCTAssertEqual(
            NotificationAvailability.status(
                bundleIdentifier: "com.apple.dt.xctest.tool"
            ),
            .unusable
        )
        XCTAssertEqual(
            NotificationAvailability.status(
                bundleIdentifier: "com.dutoo.dutoo"
            ),
            .usable
        )
    }

    private func makeRecord(createdAt: UInt64 = 1) -> TrustRecord {
        TrustRecord(
            deviceId: deviceId,
            devicePub: Data(repeating: 2, count: 65),
            name: "Phone",
            permission: .viewOnly,
            createdAt: createdAt
        )
    }
}
