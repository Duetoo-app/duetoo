import XCTest
@testable import DuetooCore

final class ControlMessageTests: XCTestCase {
    private var vectors: ControlVectors!

    override func setUpWithError() throws {
        vectors = try ControlVectors.load()
    }

    func test_fixtureMessagesRoundTripByteExact() throws {
        for row in vectors.rows("messages") {
            let name = row.str("name")
            let message = ControlMessage(
                flags: ControlFlags(rawValue: UInt8(row.int("flags"))),
                capabilityId: UInt16(row.int("capabilityId")),
                messageType: UInt16(row.int("messageType")),
                streamId: UInt32(row.int("streamId")),
                body: row.hex("bodyHex")
            )
            XCTAssertEqual(
                ControlMessage.decode(row.hex("hex")),
                .message(message),
                name
            )
            if row.hex("hex")[1] & 0xF0 == 0 {
                XCTAssertEqual(message.encode(), row.hex("hex"), name)
            }
        }
    }

    func test_reservedFlagBitsAreIgnoredOnReceiveAndSentAsZero() throws {
        let row = try XCTUnwrap(
            vectors.rows("messages").first { $0.str("name") == "reserved-flag-bits-ignored" }
        )
        guard case .message(let message) = ControlMessage.decode(row.hex("hex")) else {
            return XCTFail("expected message")
        }
        XCTAssertEqual(message.flags, [.flowControlled])
        XCTAssertEqual(message.encode()[1], 0x02)
    }

    func test_unknownHeaderVersionIsReported() {
        XCTAssertEqual(
            ControlMessage.decode(vectors.string("messageUnsupportedRevision").hexData),
            .unsupportedRevision(2)
        )
    }

    func test_shortOrEmptyPlaintextIsMalformed() {
        for hex in (vectors.root["messageMalformed"] as? [String] ?? []) {
            XCTAssertEqual(ControlMessage.decode(hex.hexData), .malformed, hex)
        }
    }

    func test_bodyLimitIsHeaderPlusBodyWithinSixtyFourKiB() {
        let ok = ControlMessage(
            capabilityId: 0x10, messageType: 1, streamId: 1,
            body: Data(count: ControlMessage.maxBody)
        )
        XCTAssertEqual(ok.encode().count, ControlRecord.maxPlaintext)
        XCTAssertEqual(ControlMessage.decode(ok.encode()), .message(ok))
        let tooBig = ok.encode() + Data([0])
        XCTAssertEqual(ControlMessage.decode(tooBig), .malformed)
    }

    func test_streamIdParityFollowsOpener() {
        XCTAssertTrue(ControlStreamId.isHostInitiated(2))
        XCTAssertTrue(ControlStreamId.isHostInitiated(4))
        XCTAssertFalse(ControlStreamId.isHostInitiated(1))
        XCTAssertTrue(ControlStreamId.isDeviceInitiated(1))
        XCTAssertTrue(ControlStreamId.isDeviceInitiated(3))
        XCTAssertFalse(ControlStreamId.isDeviceInitiated(0))
        XCTAssertFalse(ControlStreamId.isHostInitiated(0))
    }

    // MARK: core bodies

    func test_pingPongTokenBodies() {
        XCTAssertEqual(ControlMessage.ping(token: 42).body, Data([0, 0, 0, 42]))
        XCTAssertEqual(ControlMessage.pong(token: 42).messageType, CoreMessageType.pong)
        XCTAssertEqual(ControlMessage.pong(token: 42).capabilityId, ControlCapabilityId.core)
        XCTAssertEqual(ControlCoreBody.token(ControlMessage.ping(token: 7).body), 7)
        XCTAssertNil(ControlCoreBody.token(Data([1, 2, 3])))
    }

    func test_coreMessagesAreMustUnderstand() {
        let messages: [ControlMessage] = [
            .ping(token: 1), .pong(token: 1), .credit(streamId: 0, bytes: 1),
            .streamReset(streamId: 1, code: 1), .streamClose(streamId: 1),
            .error(code: 1, refCapability: 1, refType: 1, streamId: 0, detail: "")
        ]
        for message in messages {
            XCTAssertTrue(message.flags.contains(.mustUnderstand))
        }
    }

    func test_creditBodyBounds() {
        XCTAssertEqual(ControlCoreBody.credit(ControlMessage.credit(streamId: 3, bytes: 524_288).body), 524_288)
        XCTAssertEqual(ControlCoreBody.credit(Data([0x7F, 0xFF, 0xFF, 0xFF])), 0x7FFF_FFFF)
        XCTAssertNil(ControlCoreBody.credit(Data([0, 0, 0, 0])))
        XCTAssertNil(ControlCoreBody.credit(Data([0x80, 0, 0, 0])))
        XCTAssertNil(ControlCoreBody.credit(Data([0, 0, 1])))
    }

    func test_errorBodyRoundTripAndLimits() throws {
        let error = ControlErrorBody(
            code: ControlErrorCode.notPermitted,
            refCapability: 0x11,
            refType: 1,
            detail: "x"
        )
        XCTAssertEqual(ControlErrorBody.decode(error.encode()), error)
        let long = ControlErrorBody(code: 1, refCapability: 1, refType: 1, detail: String(repeating: "a", count: 90))
        XCTAssertEqual(ControlErrorBody.decode(long.encode())?.detail.utf8.count, 64)
        XCTAssertNil(ControlErrorBody.decode(Data([0, 1, 0, 1, 0, 1, 5, 65])))
        XCTAssertNil(ControlErrorBody.decode(Data([0, 1])))
        var invalidUtf8 = Data([0, 1, 0, 1, 0, 1, 1])
        invalidUtf8.append(0xFF)
        XCTAssertNil(ControlErrorBody.decode(invalidUtf8))
    }

    func test_errorMessageCarriesStreamAndBody() {
        let message = ControlMessage.error(
            code: ControlErrorCode.streamClosed, refCapability: 0x10, refType: 2,
            streamId: 5, detail: "gone"
        )
        XCTAssertEqual(message.streamId, 5)
        XCTAssertEqual(message.messageType, CoreMessageType.error)
        XCTAssertEqual(ControlErrorBody.decode(message.body)?.detail, "gone")
    }

    func test_streamResetBody() {
        let message = ControlMessage.streamReset(streamId: 5, code: 0x000A)
        XCTAssertEqual(ControlCoreBody.code(message.body), 0x000A)
        XCTAssertNil(ControlCoreBody.code(Data([1])))
    }
}
