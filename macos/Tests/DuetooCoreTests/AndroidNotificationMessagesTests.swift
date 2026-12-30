import XCTest
@testable import DuetooCore

final class AndroidNotificationMessagesTests: XCTestCase {
    private var vectors: NotificationVectors!

    override func setUpWithError() throws {
        vectors = try NotificationVectors.load()
    }

    func test_paramsRoundTripAndRejectOversize() throws {
        for row in vectors.rows("params") {
            let name = row.str("name")
            let hex = row.hex("hex")
            if row.bool("reject") {
                XCTAssertNil(
                    AndroidNotificationParams.decode(hex),
                    name
                )
                continue
            }
            let decoded = try XCTUnwrap(
                AndroidNotificationParams.decode(hex),
                name
            )
            XCTAssertEqual(
                decoded.flags.rawValue,
                UInt8(row.int("flags")),
                name
            )
            if row["maxIconBytes"] is NSNull || row["maxIconBytes"] == nil {
                XCTAssertNil(decoded.maxIconBytes, name)
            } else {
                XCTAssertEqual(
                    decoded.maxIconBytes,
                    UInt16(row.int("maxIconBytes")),
                    name
                )
            }
        }
    }

    func test_sourceAndSinkState() {
        let source = AndroidNotificationMessages.encodeSourceState(
            state: .active,
            contentMode: .full
        )
        let decoded = AndroidNotificationMessages.decodeSourceState(source)
        XCTAssertEqual(decoded?.0, .active)
        XCTAssertEqual(decoded?.1, .full)

        let sink = AndroidNotificationMessages.encodeSinkState(
            state: .on,
            flags: 1
        )
        let sinkDecoded = AndroidNotificationMessages.decodeSinkState(sink)
        XCTAssertEqual(sinkDecoded?.0, .on)
        XCTAssertEqual(sinkDecoded?.1, 1)
    }

    func test_postRoundTripAndNotifId() {
        let body = AndroidNotificationMessages.encodePost(
            notifId: 0x1122_3344_5566_7788,
            appId: 1,
            postedAtMs: 1_700_000_000_000,
            flags: [],
            category: .message,
            title: "Hi",
            text: "Yo"
        )
        let decoded = AndroidNotificationMessages.decodePost(body!)
        XCTAssertEqual(decoded?.title, "Hi")
        XCTAssertEqual(decoded?.text, "Yo")
        XCTAssertEqual(decoded?.category, .message)

        let id = AndroidNotificationMessages.notifId(
            forKey: "0|com.example.chat|tag|42"
        )
        XCTAssertEqual(id, 0x5e84_1c2e_8b90_b182)
    }

    func test_syncEndRejectsOverLimit() {
        let ids = (0..<101).map { UInt64($0) }
        XCTAssertNil(AndroidNotificationMessages.encodeSyncEnd(ids: ids))
    }

    func test_truncateUtf8AppendsEllipsis() {
        let long = String(repeating: "a", count: 300)
        let truncated = AndroidNotificationMessages.truncateUtf8(
            long,
            maxBytes: 256
        )
        XCTAssertTrue(truncated.hasSuffix("…"))
        XCTAssertLessThanOrEqual(
            Data(truncated.utf8).count,
            256
        )
    }
}
