import XCTest
@testable import DuetooCore

final class ClipboardConsentTests: XCTestCase {
    private let deviceId = Data(repeating: 0x22, count: 16)

    func test_modeMapsToStateBits() {
        XCTAssertEqual(
            ClipboardConsent.macState(mode: .off, permission: .control),
            []
        )
        XCTAssertEqual(
            ClipboardConsent.macState(mode: .macToDevice, permission: .control),
            [.sending]
        )
        XCTAssertEqual(
            ClipboardConsent.macState(mode: .deviceToMac, permission: .control),
            [.accepting]
        )
        XCTAssertEqual(
            ClipboardConsent.macState(mode: .both, permission: .control),
            [.sending, .accepting]
        )
    }

    func test_viewOnlyForcesMacAcceptingOff() {
        let bits = ClipboardConsent.macState(mode: .both, permission: .viewOnly)
        XCTAssertEqual(bits, [.sending])
        XCTAssertFalse(bits.contains(.accepting))
    }

    func test_androidPermissionGate() {
        XCTAssertEqual(
            ClipboardConsent.androidState(allowed: true, permission: .viewOnly),
            [.accepting]
        )
        XCTAssertEqual(
            ClipboardConsent.androidState(allowed: true, permission: .control),
            [.sending, .accepting]
        )
        XCTAssertEqual(
            ClipboardConsent.androidState(allowed: false, permission: .control),
            []
        )
    }

    func test_dataMinimizationRequiresPeerAccepting() {
        XCTAssertFalse(
            ClipboardConsent.maySend(local: [.sending], peer: nil)
        )
        XCTAssertFalse(
            ClipboardConsent.maySend(local: [.sending], peer: [])
        )
        XCTAssertTrue(
            ClipboardConsent.maySend(local: [.sending], peer: [.accepting])
        )
        XCTAssertFalse(
            ClipboardConsent.maySend(local: [], peer: [.accepting])
        )
    }

    func test_storeDefaultsOffAndForgetClears() {
        let store = InMemoryClipboardConsentStore()
        let record = TrustRecord(
            deviceId: deviceId,
            devicePub: Data(count: 65),
            name: "Pad",
            permission: .control,
            createdAt: 9
        )
        XCTAssertEqual(store.mode(for: deviceId, record: record), .off)
        store.setMode(.both, for: deviceId, epoch: record.epoch)
        XCTAssertEqual(store.mode(for: deviceId, record: record), .both)
        store.remove(deviceId: deviceId)
        XCTAssertEqual(store.mode(for: deviceId, record: record), .off)
    }

    func test_epochMismatchTreatsAsOff() {
        let store = InMemoryClipboardConsentStore()
        let first = TrustRecord(
            deviceId: deviceId,
            devicePub: Data(count: 65),
            name: "Pad",
            permission: .control,
            createdAt: 1
        )
        store.setMode(.macToDevice, for: deviceId, epoch: first.epoch)
        let rePaired = TrustRecord(
            deviceId: deviceId,
            devicePub: Data(count: 65),
            name: "Pad",
            permission: .control,
            createdAt: 2
        )
        XCTAssertEqual(store.mode(for: deviceId, record: rePaired), .off)
    }
}
