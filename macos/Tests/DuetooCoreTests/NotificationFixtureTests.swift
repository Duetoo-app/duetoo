import XCTest
@testable import DuetooCore

final class NotificationFixtureTests: XCTestCase {
    private var vectors: NotificationVectors!

    override func setUpWithError() throws {
        vectors = try NotificationVectors.load()
    }

    func test_messagesDecodeAndReencodeByteExact() throws {
        for row in vectors.rows("messages") {
            let name = row.str("name")
            let type = UInt16(row.int("type"))
            let hex = row.hex("hex")
            switch type {
            case AndroidNotificationMessageType.sourceState:
                let decoded = try XCTUnwrap(
                    AndroidNotificationMessages.decodeSourceState(hex),
                    name
                )
                let fields = row["fields"] as? [String: Any] ?? [:]
                XCTAssertEqual(
                    decoded.0.rawValue,
                    UInt8(fields["state"] as? Int ?? -1),
                    name
                )
                let encoded = AndroidNotificationMessages.encodeSourceState(
                    state: decoded.0,
                    contentMode: decoded.1,
                    flags: decoded.2
                )
                XCTAssertEqual(encoded, Data(hex.prefix(3)), name)

            case AndroidNotificationMessageType.sinkState:
                let decoded = try XCTUnwrap(
                    AndroidNotificationMessages.decodeSinkState(hex),
                    name
                )
                let encoded = AndroidNotificationMessages.encodeSinkState(
                    state: decoded.0,
                    flags: decoded.1
                )
                XCTAssertEqual(encoded, Data(hex.prefix(2)), name)

            case AndroidNotificationMessageType.appInfo:
                let decoded = try XCTUnwrap(
                    AndroidNotificationMessages.decodeAppInfo(hex),
                    name
                )
                let encoded = try XCTUnwrap(
                    AndroidNotificationMessages.encodeAppInfo(
                        appId: decoded.appId,
                        iconHash: decoded.iconHash,
                        packageName: decoded.packageName,
                        label: decoded.label
                    ),
                    name
                )
                XCTAssertEqual(encoded, hex, name)

            case AndroidNotificationMessageType.iconRequest:
                let decoded = try XCTUnwrap(
                    AndroidNotificationMessages.decodeIconRequest(hex),
                    name
                )
                let encoded = try XCTUnwrap(
                    AndroidNotificationMessages.encodeIconRequest(
                        appId: decoded.0,
                        iconHash: decoded.1
                    ),
                    name
                )
                XCTAssertEqual(encoded, hex, name)

            case AndroidNotificationMessageType.iconData:
                let decoded = try XCTUnwrap(
                    AndroidNotificationMessages.decodeIconData(hex),
                    name
                )
                let encoded = try XCTUnwrap(
                    AndroidNotificationMessages.encodeIconData(
                        appId: decoded.appId,
                        iconHash: decoded.iconHash,
                        format: decoded.format,
                        png: decoded.png
                    ),
                    name
                )
                XCTAssertEqual(encoded, hex, name)

            case AndroidNotificationMessageType.post:
                let decoded = try XCTUnwrap(
                    AndroidNotificationMessages.decodePost(hex),
                    name
                )
                let encoded = try XCTUnwrap(
                    AndroidNotificationMessages.encodePost(
                        notifId: decoded.notifId,
                        appId: decoded.appId,
                        postedAtMs: decoded.postedAtMs,
                        flags: decoded.flags,
                        category: decoded.category,
                        title: decoded.title,
                        text: decoded.text
                    ),
                    name
                )
                XCTAssertEqual(encoded, hex, name)
                if let forbidden = row["mustNotContainHex"] as? String {
                    let needle = forbidden.hexData
                    XCTAssertNil(
                        hex.range(of: needle),
                        "\(name) must not contain \(forbidden)"
                    )
                }

            case AndroidNotificationMessageType.remove,
                 AndroidNotificationMessageType.dismissRequest:
                let id = try XCTUnwrap(
                    AndroidNotificationMessages.decodeNotifId(hex),
                    name
                )
                XCTAssertEqual(
                    AndroidNotificationMessages.encodeNotifId(id),
                    hex,
                    name
                )

            case AndroidNotificationMessageType.syncEnd:
                let ids = try XCTUnwrap(
                    AndroidNotificationMessages.decodeSyncEnd(hex),
                    name
                )
                let encoded = try XCTUnwrap(
                    AndroidNotificationMessages.encodeSyncEnd(ids: ids),
                    name
                )
                XCTAssertEqual(encoded, hex, name)

            default:
                XCTFail("unknown type \(type) in \(name)")
            }
        }
    }

    func test_malformedRejected() throws {
        for row in vectors.rows("malformed") {
            let name = row.str("name")
            let type = UInt16(row.int("type"))
            let hex = row.hex("hex")
            switch type {
            case AndroidNotificationMessageType.post:
                XCTAssertNil(
                    AndroidNotificationMessages.decodePost(hex),
                    name
                )
            case AndroidNotificationMessageType.syncEnd:
                XCTAssertNil(
                    AndroidNotificationMessages.decodeSyncEnd(hex),
                    name
                )
            case AndroidNotificationMessageType.appInfo:
                XCTAssertNil(
                    AndroidNotificationMessages.decodeAppInfo(hex),
                    name
                )
            case AndroidNotificationMessageType.iconData:
                XCTAssertNil(
                    AndroidNotificationMessages.decodeIconData(hex),
                    name
                )
            case AndroidNotificationMessageType.sourceState:
                XCTAssertNil(
                    AndroidNotificationMessages.decodeSourceState(hex),
                    name
                )
            default:
                XCTFail("unhandled malformed \(name)")
            }
        }
    }

    func test_notifIdAndPngFixture() throws {
        let notif = vectors.root["notifId"] as? [String: Any] ?? [:]
        let key = notif["key"] as? String ?? ""
        let expected = (notif["hex"] as? String ?? "").hexData
        let value = AndroidNotificationMessages.notifId(forKey: key)
        var bytes = Data()
        for shift in stride(from: 56, through: 0, by: -8) {
            bytes.append(UInt8((value >> shift) & 0xff))
        }
        XCTAssertEqual(bytes, expected)

        let png = (vectors.root["png1x1Hex"] as? String ?? "").hexData
        XCTAssertEqual(
            NotificationIconValidator.validate(
                png: png,
                expectedHash: nil,
                maxIconBytes: 16_384
            ),
            .success(png)
        )
    }
}
