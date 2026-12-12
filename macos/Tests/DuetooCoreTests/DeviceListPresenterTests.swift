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
    }

    func testEmptyList() {
        XCTAssertTrue(DeviceListPresenter.rows(connected: [], trusted: []).isEmpty)
    }
}
