import XCTest
@testable import DuetooCore

final class TrustRecordDisplayModeTests: XCTestCase {
    func test_missingDisplayModeDecodesAsMirror() throws {
        let legacy = """
        [{"name":"Pad","devicePub":"AQ==","permission":0,\
        "createdAt":1,"deviceId":"Ag=="}]
        """.data(using: .utf8)!
        // Use base64 that JSON Codable expects for Data fields.
        let json = Data("""
        [{"name":"Pad","devicePub":"AQID","permission":1,\
        "createdAt":42,"deviceId":"AAEC"}]
        """.utf8)
        let records = TrustRecordCodec.decode(json)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0].displayMode, .mirror)
        XCTAssertEqual(records[0].permission, .control)
        XCTAssertEqual(records[0].name, "Pad")
        _ = legacy
    }

    func test_roundTripExtend() {
        let record = TrustRecord(
            deviceId: Data([1, 2, 3]),
            devicePub: Data(repeating: 9, count: 65),
            name: "MatePad",
            permission: .viewOnly,
            createdAt: 99,
            displayMode: .extend
        )
        let data = TrustRecordCodec.encode([record])
        let decoded = TrustRecordCodec.decode(data)
        XCTAssertEqual(decoded, [record])
        XCTAssertEqual(decoded[0].displayMode, .extend)
    }

    func test_badJsonAndBadPermissionDropped() {
        XCTAssertEqual(TrustRecordCodec.decode(Data("not-json".utf8)), [])
        let badPerm = Data("""
        [{"name":"X","devicePub":"AQ==","permission":99,\
        "createdAt":1,"deviceId":"Ag=="}]
        """.utf8)
        XCTAssertEqual(TrustRecordCodec.decode(badPerm), [])
    }

    func test_inMemoryStoreUpdateDisplayMode() throws {
        let store = InMemoryTrustedDeviceStore()
        let record = TrustRecord(
            deviceId: Data([1]),
            devicePub: Data(repeating: 1, count: 65),
            name: "Phone",
            permission: .control,
            createdAt: 1,
            displayMode: .mirror
        )
        try store.upsert(record)
        try store.updateDisplayMode(deviceId: Data([1]), displayMode: .extend)
        XCTAssertEqual(try store.get(deviceId: Data([1]))?.displayMode, .extend)
    }
}
