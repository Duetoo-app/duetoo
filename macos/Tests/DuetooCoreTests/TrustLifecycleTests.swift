import XCTest
@testable import DuetooCore

final class TrustLifecycleTests: XCTestCase {
    private let deviceId = Data(repeating: 0x31, count: 16)
    private var store: InMemoryTrustedDeviceStore!
    private var denylist: DeviceDenylist!
    private var broadcaster: TrustChangeBroadcaster!
    private var observer: RecordingObserver!
    private var lifecycle: TrustLifecycle!

    override func setUp() {
        store = InMemoryTrustedDeviceStore()
        denylist = DeviceDenylist()
        broadcaster = TrustChangeBroadcaster()
        observer = RecordingObserver()
        broadcaster.register(observer, name: "recorder")
        lifecycle = TrustLifecycle(
            store: store,
            denylist: denylist,
            broadcaster: broadcaster
        )
    }

    func test_forgetDeletesDeniesAndRaisesForgottenOnce() throws {
        try store.upsert(makeRecord())

        let deleted = lifecycle.forget(deviceId: deviceId)

        XCTAssertTrue(deleted)
        XCTAssertNil(try store.get(deviceId: deviceId))
        XCTAssertTrue(denylist.contains(deviceId))
        XCTAssertEqual(observer.received, [.forgotten(deviceId: deviceId)])
    }

    func test_forgetRunsStoreDeleteAndDenylistBeforeObserversSeeTheEvent() throws {
        try store.upsert(makeRecord())
        var denylistedAtNotify: Bool?
        var recordGoneAtNotify: Bool?
        let probe = RecordingObserver { [unowned self] _ in
            denylistedAtNotify = denylist.contains(deviceId)
            recordGoneAtNotify = (try? store.get(deviceId: deviceId)) == nil
        }
        broadcaster.register(probe, name: "probe")

        _ = lifecycle.forget(deviceId: deviceId)

        XCTAssertEqual(denylistedAtNotify, true)
        XCTAssertEqual(recordGoneAtNotify, true)
    }

    func test_forgetOfOfflineDeviceWithNoRecordStillRaisesForgotten() {
        let deleted = lifecycle.forget(deviceId: deviceId)

        XCTAssertTrue(deleted)
        XCTAssertTrue(denylist.contains(deviceId))
        XCTAssertEqual(observer.received, [.forgotten(deviceId: deviceId)])
    }

    func test_forgetRaisesEvenWhenKeychainDeleteThrows() throws {
        try store.upsert(makeRecord())
        store.deleteFails = true

        let deleted = lifecycle.forget(deviceId: deviceId)

        XCTAssertFalse(deleted)
        XCTAssertNotNil(try store.get(deviceId: deviceId))
        XCTAssertTrue(denylist.contains(deviceId))
        XCTAssertEqual(observer.received, [.forgotten(deviceId: deviceId)])
    }

    func test_forgetWithUnavailableStoreFailsClosedAndStillRaises() {
        store.markUnavailable()

        let deleted = lifecycle.forget(deviceId: deviceId)

        XCTAssertFalse(deleted)
        XCTAssertTrue(denylist.contains(deviceId))
        XCTAssertEqual(observer.received, [.forgotten(deviceId: deviceId)])
    }

    func test_setPermissionPersistsAndRaisesFromStoredPermission() throws {
        try store.upsert(makeRecord(permission: .viewOnly))

        let changed = lifecycle.setPermission(
            deviceId: deviceId,
            to: .control,
            livePermission: nil
        )

        XCTAssertTrue(changed)
        XCTAssertEqual(try store.get(deviceId: deviceId)?.permission, .control)
        XCTAssertEqual(observer.received, [
            .permissionChanged(deviceId: deviceId, from: .viewOnly, to: .control)
        ])
    }

    func test_setPermissionPrefersLivePermissionAsFrom() throws {
        try store.upsert(makeRecord(permission: .viewOnly))

        _ = lifecycle.setPermission(
            deviceId: deviceId,
            to: .viewOnly,
            livePermission: .control
        )

        XCTAssertEqual(observer.received, [
            .permissionChanged(deviceId: deviceId, from: .control, to: .viewOnly)
        ])
        XCTAssertEqual(try store.get(deviceId: deviceId)?.permission, .viewOnly)
    }

    func test_setPermissionToSameValueRaisesNothing() throws {
        try store.upsert(makeRecord(permission: .control))

        let changed = lifecycle.setPermission(
            deviceId: deviceId,
            to: .control,
            livePermission: .control
        )

        XCTAssertFalse(changed)
        XCTAssertTrue(observer.received.isEmpty)
    }

    func test_setPermissionForUnrememberedLiveSessionRaisesWithoutStore() throws {
        let changed = lifecycle.setPermission(
            deviceId: deviceId,
            to: .viewOnly,
            livePermission: .control
        )

        XCTAssertTrue(changed)
        XCTAssertNil(try store.get(deviceId: deviceId))
        XCTAssertEqual(observer.received, [
            .permissionChanged(deviceId: deviceId, from: .control, to: .viewOnly)
        ])
    }

    func test_setPermissionForUnknownOfflineDeviceDoesNothing() {
        let changed = lifecycle.setPermission(
            deviceId: deviceId,
            to: .control,
            livePermission: nil
        )

        XCTAssertFalse(changed)
        XCTAssertTrue(observer.received.isEmpty)
    }

    func test_setPermissionStillRaisesWhenStoreWriteFails() throws {
        try store.upsert(makeRecord(permission: .viewOnly))
        store.markUnavailable()

        let changed = lifecycle.setPermission(
            deviceId: deviceId,
            to: .control,
            livePermission: .viewOnly
        )

        XCTAssertTrue(changed)
        XCTAssertEqual(observer.received, [
            .permissionChanged(deviceId: deviceId, from: .viewOnly, to: .control)
        ])
    }

    func test_setPermissionKeepsTheTrustEpoch() throws {
        let record = makeRecord(permission: .viewOnly)
        try store.upsert(record)

        _ = lifecycle.setPermission(
            deviceId: deviceId,
            to: .control,
            livePermission: nil
        )

        XCTAssertEqual(try store.get(deviceId: deviceId)?.epoch, record.epoch)
    }

    private func makeRecord(
        permission: DevicePermission = .viewOnly
    ) -> TrustRecord {
        TrustRecord(
            deviceId: deviceId,
            devicePub: Data(repeating: 0x32, count: 65),
            name: "Pad",
            permission: permission,
            createdAt: 500
        )
    }
}
