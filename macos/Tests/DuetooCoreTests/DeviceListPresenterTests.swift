import XCTest
@testable import DuetooCore

final class DeviceListPresenterTests: XCTestCase {
    func testSortsPendingConnectedTrustedThenByName() {
        let connected = [
            ConnectedDeviceSnapshot(
                deviceId: Data([2]),
                name: "Zebra",
                address: "1.1.1.1",
                transport: .wifi,
                permission: .control,
                isPending: false
            ),
            ConnectedDeviceSnapshot(
                deviceId: Data([1]),
                name: "Pending Tab",
                address: "2.2.2.2",
                transport: .usbCable,
                permission: .viewOnly,
                isPending: true
            ),
        ]
        let trusted = [
            TrustRecord(
                deviceId: Data([3]),
                devicePub: Data(repeating: 1, count: 65),
                name: "Alpha Offline",
                permission: .viewOnly,
                createdAt: 0
            ),
            TrustRecord(
                deviceId: Data([2]),
                devicePub: Data(repeating: 2, count: 65),
                name: "Zebra",
                permission: .control,
                createdAt: 0
            ),
        ]
        let rows = DeviceListPresenter.rows(connected: connected, trusted: trusted)
        XCTAssertEqual(rows.map(\.name), ["Pending Tab", "Zebra", "Alpha Offline"])
        XCTAssertEqual(rows.map(\.status.label), [
            "Pending approval",
            "Connected",
            "Trusted"
        ])
        XCTAssertEqual(rows[0].actions, [.enterCode, .reject])
        XCTAssertTrue(rows[1].actions.contains(.disconnect))
        XCTAssertTrue(rows[1].actions.contains(.forget))
        XCTAssertFalse(rows[2].actions.contains(.disconnect))

        XCTAssertEqual(rows[0].subtitle, "Pending approval…")
        XCTAssertEqual(rows[1].subtitle, "Connected · Control · Mirror")
        XCTAssertEqual(rows[2].subtitle, "Trusted · Offline · View only · Mirror")
        XCTAssertTrue(rows[1].actions.contains(.setExtend))
        XCTAssertTrue(rows[2].actions.contains(.setExtend))
    }

    func test_modeActionsAndExtendCap() {
        let connected = [
            ConnectedDeviceSnapshot(
                deviceId: Data([1]),
                name: "Pad",
                address: "1.1.1.1",
                transport: .usbCable,
                permission: .control,
                isPending: false,
                displayMode: .extend
            )
        ]
        let rows = DeviceListPresenter.rows(
            connected: connected,
            trusted: [],
            extendCapReached: true
        )
        XCTAssertEqual(rows[0].subtitle, "Connected · Control · Extend")
        XCTAssertTrue(rows[0].actions.contains(.setMirror))
        XCTAssertFalse(rows[0].actions.contains(.setExtend))

        let mirrorAtCap = DeviceListPresenter.rows(
            connected: [
                ConnectedDeviceSnapshot(
                    deviceId: Data([2]),
                    name: "Phone",
                    address: "2.2.2.2",
                    transport: .wifi,
                    permission: .viewOnly,
                    isPending: false,
                    displayMode: .mirror
                )
            ],
            trusted: [],
            extendCapReached: true
        )
        XCTAssertFalse(mirrorAtCap[0].actions.contains(.setExtend))
        XCTAssertFalse(mirrorAtCap[0].actions.contains(.setMirror))
    }


    func testEmptyList() {
        XCTAssertTrue(DeviceListPresenter.rows(connected: [], trusted: []).isEmpty)
    }

    func testSortsSameStatusByNameCaseInsensitive() {
        let trusted = [
            TrustRecord(
                deviceId: Data([1]),
                devicePub: Data(repeating: 1, count: 65),
                name: "beta",
                permission: .viewOnly,
                createdAt: 0
            ),
            TrustRecord(
                deviceId: Data([2]),
                devicePub: Data(repeating: 2, count: 65),
                name: "Alpha",
                permission: .control,
                createdAt: 0
            ),
        ]
        let rows = DeviceListPresenter.rows(connected: [], trusted: trusted)
        XCTAssertEqual(rows.map(\.name), ["Alpha", "beta"])
        XCTAssertEqual(rows[0].subtitle, "Trusted · Offline · Control · Mirror")
        XCTAssertEqual(rows[1].subtitle, "Trusted · Offline · View only · Mirror")
    }

    /// T-23-17: notification actions for trusted/connected, not pending.
    func test_notificationActionsForTrustedAndConnectedNotPending() {
        let connected = [
            ConnectedDeviceSnapshot(
                deviceId: Data([1]),
                name: "Live",
                address: "1.1.1.1",
                transport: .wifi,
                permission: .control,
                isPending: false
            ),
            ConnectedDeviceSnapshot(
                deviceId: Data([2]),
                name: "Pending",
                address: "2.2.2.2",
                transport: .usbCable,
                permission: .viewOnly,
                isPending: true
            ),
        ]
        let trusted = [
            TrustRecord(
                deviceId: Data([3]),
                devicePub: Data(repeating: 1, count: 65),
                name: "Offline",
                permission: .viewOnly,
                createdAt: 0
            )
        ]
        let rows = DeviceListPresenter.rows(
            connected: connected,
            trusted: trusted
        )
        let live = rows.first { $0.name == "Live" }!
        let pending = rows.first { $0.name == "Pending" }!
        let offline = rows.first { $0.name == "Offline" }!

        XCTAssertTrue(live.actions.contains(.setNotificationsOn))
        XCTAssertTrue(live.actions.contains(.setNotificationsOff))
        XCTAssertTrue(
            live.actions.contains(.setNotificationPreview(.hideContent))
        )
        XCTAssertTrue(live.actions.contains(.showMutedApps))

        XCTAssertTrue(offline.actions.contains(.setNotificationsOn))
        XCTAssertTrue(offline.actions.contains(.showMutedApps))

        XCTAssertFalse(pending.actions.contains(.setNotificationsOn))
        XCTAssertFalse(pending.actions.contains(.showMutedApps))
        XCTAssertEqual(pending.actions, [.enterCode, .reject])
    }
}

