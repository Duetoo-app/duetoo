import XCTest
@testable import DuetooCore

final class TrustEpochTests: XCTestCase {
    private let deviceId = Data(repeating: 0x21, count: 16)

    func test_epochIsDerivedFromCreatedAt() {
        let record = makeRecord(createdAt: 42)
        XCTAssertEqual(record.epoch, TrustEpoch(rawValue: 42))
    }

    func test_entryIsCurrentOnlyForTheSameEpoch() {
        let record = makeRecord(createdAt: 100)
        XCTAssertTrue(TrustEpochPolicy.isCurrent(record.epoch, for: record))
        XCTAssertFalse(
            TrustEpochPolicy.isCurrent(TrustEpoch(rawValue: 99), for: record)
        )
    }

    func test_entryIsNotCurrentWhenRecordIsGone() {
        XCTAssertFalse(
            TrustEpochPolicy.isCurrent(TrustEpoch(rawValue: 1), for: nil)
        )
    }

    func test_stampedValueIsUnsetAfterForgetAndRePairWithNewEpoch() {
        let first = makeRecord(createdAt: 100)
        let granted = TrustEpochStamped(value: "allow", epoch: first.epoch)
        XCTAssertEqual(granted.value(for: first), "allow")

        XCTAssertNil(granted.value(for: nil))

        let rePaired = makeRecord(createdAt: 200)
        XCTAssertNil(granted.value(for: rePaired))
    }

    func test_permissionAndDisplayModeUpdatesKeepTheEpoch() throws {
        let store = InMemoryTrustedDeviceStore()
        let record = makeRecord(createdAt: 7)
        try store.upsert(record)
        let epoch = record.epoch

        try store.updatePermission(deviceId: deviceId, permission: .control)
        try store.updateDisplayMode(deviceId: deviceId, displayMode: .extend)

        let current = try store.get(deviceId: deviceId)
        XCTAssertEqual(current?.epoch, epoch)
        XCTAssertTrue(TrustEpochPolicy.isCurrent(epoch, for: current))
    }

    func test_epochSurvivesKeychainCodecRoundTrip() {
        let record = makeRecord(createdAt: 123_456_789)
        let decoded = TrustRecordCodec.decode(TrustRecordCodec.encode([record]))
        XCTAssertEqual(decoded.first?.epoch, record.epoch)
    }

    private func makeRecord(createdAt: UInt64) -> TrustRecord {
        TrustRecord(
            deviceId: deviceId,
            devicePub: Data(repeating: 0x22, count: 65),
            name: "Pad",
            permission: .viewOnly,
            createdAt: createdAt
        )
    }
}
