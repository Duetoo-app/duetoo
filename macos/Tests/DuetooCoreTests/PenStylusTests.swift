import XCTest
import DuetooCore

final class PenStylusTests: XCTestCase {
    func test_penEventRoundTripAndNormalization() {
        let event = PenEvent(
            action: .down,
            toolType: .pen,
            buttons: PenButtonMask.primaryBarrel,
            normX: 32768,
            normY: 65535,
            pressure: 32768,
            tiltX: -45,
            tiltY: 90,
            timestampMs: 0x01020304
        )
        let encoded = event.encode()
        XCTAssertEqual(encoded.count, PenEvent.wireSize)
        XCTAssertEqual(PenEvent.decode(encoded), event)
        XCTAssertEqual(event.normalizedX, 32768.0 / 65535.0, accuracy: 0.0001)
        XCTAssertEqual(event.normalizedY, 1.0, accuracy: 0.0001)
        XCTAssertEqual(event.normalizedPressure, 32768.0 / 65535.0, accuracy: 0.0001)
        XCTAssertEqual(event.normalizedTiltX, -0.5, accuracy: 0.0001)
        XCTAssertEqual(event.normalizedTiltY, 1.0, accuracy: 0.0001)
        XCTAssertTrue(event.action.isContact)
        XCTAssertFalse(event.action.isHover)
        XCTAssertTrue(PenAction.hoverEnter.isHover)
        XCTAssertTrue(PenAction.hoverMove.isHover)
    }

    func test_penEventRejectsMalformedWireBytes() {
        XCTAssertNil(PenEvent.decode(Data(repeating: 0, count: 14)))
        XCTAssertNil(PenEvent.decode(Data(repeating: 0, count: 16)))
        var badAction = Data(repeating: 0, count: 15)
        badAction[0] = 99
        XCTAssertNil(PenEvent.decode(badAction))
        var badTool = Data(repeating: 0, count: 15)
        badTool[1] = 2
        XCTAssertNil(PenEvent.decode(badTool))
        var badTiltX = Data(repeating: 0, count: 15)
        badTiltX[9] = UInt8(bitPattern: Int8(91))
        XCTAssertNil(PenEvent.decode(badTiltX))
        var badTiltY = Data(repeating: 0, count: 15)
        badTiltY[10] = UInt8(bitPattern: Int8(-91))
        XCTAssertNil(PenEvent.decode(badTiltY))
    }

    func test_penConfigRoundTripAndRejectsMalformed() {
        let on = PenConfig(enabled: true, palmRejection: true)
        XCTAssertEqual(on.encode(), Data([1, 1]))
        XCTAssertEqual(PenConfig.decode(on.encode()), on)
        let off = PenConfig(enabled: false, palmRejection: false)
        XCTAssertEqual(off.encode(), Data([0, 0]))
        XCTAssertEqual(PenConfig.decode(off.encode()), off)
        XCTAssertNil(PenConfig.decode(Data([1])))
        XCTAssertNil(PenConfig.decode(Data([2, 0])))
        XCTAssertNil(PenConfig.decode(Data([0, 2])))
    }

    func test_handlerLifecycleAndPermissionGate() {
        var received: [PenEvent] = []
        var releases: [Data] = []
        let handler = PenStylusHandler(
            onPenEvent: { _, event in received.append(event) },
            onRelease: { deviceId in releases.append(deviceId) }
        )
        XCTAssertEqual(handler.descriptor.id, ControlCapabilityId.penStylus)
        XCTAssertEqual(handler.descriptor.params, Data([0x01, 0x01, PenFeatureMask.all]))

        let ctx = FakePenControlContext(deviceId: Data([7, 8, 9]))
        XCTAssertFalse(handler.sendConfig(PenConfig(enabled: true, palmRejection: true), context: ctx))
        negotiate(handler, context: ctx)
        XCTAssertEqual(ctx.sent.count, 1)
        XCTAssertEqual(PenConfig.decode(ctx.sent[0].body), PenConfig(enabled: true, palmRejection: true))

        let sample = samplePenEvent()
        let msg = ControlMessage(
            capabilityId: ControlCapabilityId.penStylus,
            messageType: PenStylusMessageType.penEvent,
            body: sample.encode()
        )
        XCTAssertEqual(handler.handle(msg, context: ctx), .handled)
        XCTAssertEqual(received, [sample])

        // Spec 028 D3=A: View-only mode drops pen events and releases active stroke.
        ctx.permission = .viewOnly
        handler.stateDidChange(.permission(old: .control, new: .viewOnly), context: ctx)
        XCTAssertEqual(releases.count, 1)
        XCTAssertEqual(PenConfig.decode(ctx.sent.last?.body ?? Data()), PenConfig(enabled: false, palmRejection: true))
        XCTAssertEqual(handler.handle(msg, context: ctx), .handled)
        XCTAssertEqual(received.count, 1)

        handler.sessionDidClose(.userDisconnect)
        XCTAssertEqual(releases.count, 2)
        XCTAssertNil(handler.negotiated)
    }

    func test_handlerHandlesMalformedUnknownAndReset() {
        let handler = PenStylusHandler(onPenEvent: { _, _ in })
        let ctx = FakePenControlContext(deviceId: Data([1]))
        negotiate(handler, context: ctx)

        handler.stateDidChange(.policy(allowed: true), context: ctx)
        let malformed = ControlMessage(
            capabilityId: ControlCapabilityId.penStylus,
            messageType: PenStylusMessageType.penEvent,
            body: Data([0x01])
        )
        XCTAssertEqual(handler.handle(malformed, context: ctx), .handled)
        let wrongCap = ControlMessage(
            capabilityId: ControlCapabilityId.core,
            messageType: PenStylusMessageType.penEvent,
            body: samplePenEvent().encode()
        )
        XCTAssertEqual(handler.handle(wrongCap, context: ctx), .unsupportedType)
        let unknownType = ControlMessage(
            capabilityId: ControlCapabilityId.penStylus,
            messageType: 0x0099,
            body: Data()
        )
        XCTAssertEqual(handler.handle(unknownType, context: ctx), .unsupportedType)
        handler.streamDidReset(streamId: 2, code: 0, origin: .local)
    }

    private func negotiate(_ handler: PenStylusHandler, context: ControlHandlerContext) {
        handler.sessionDidNegotiate(
            NegotiatedCapability(
                id: ControlCapabilityId.penStylus,
                revision: 1,
                canSend: true,
                canReceive: true,
                peerParams: Data([0x01, 0x01, PenFeatureMask.all])
            ),
            context: context
        )
    }

    private func samplePenEvent() -> PenEvent {
        PenEvent(
            action: .down,
            toolType: .eraser,
            buttons: PenButtonMask.secondaryBarrel,
            normX: 1000,
            normY: 2000,
            pressure: 40000,
            tiltX: 10,
            tiltY: -20,
            timestampMs: 500
        )
    }

    func test_policyEnforcesControlOnInboundAndAllowsOutboundConfig() {
        let registry = ControlPolicyRegistry()
        PenStylusHandler.registerPolicy(in: registry)
        let dev = Data([1, 2, 3])
        XCTAssertTrue(
            registry.allows(
                capabilityId: ControlCapabilityId.penStylus,
                direction: .inbound,
                deviceId: dev,
                permission: .control
            )
        )
        XCTAssertFalse(
            registry.allows(
                capabilityId: ControlCapabilityId.penStylus,
                direction: .inbound,
                deviceId: dev,
                permission: .viewOnly
            )
        )
        XCTAssertTrue(
            registry.allows(
                capabilityId: ControlCapabilityId.penStylus,
                direction: .outbound,
                deviceId: dev,
                permission: .viewOnly
            )
        )
    }
}

final class PenStylusFixtureTests: XCTestCase {
    func test_sharedFixtureMessagesDecodeAndRoundTrip() throws {
        let rows = try loadFixtureRows()
        XCTAssertGreaterThanOrEqual(rows.count, 7)
        for row in rows {
            try verifyFixtureRow(row)
        }
    }

    private func loadFixtureRows() throws -> [[String: Any]] {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        var fixtureUrl: URL?
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("protocol/fixtures/pen-stylus-v1.json")
            if FileManager.default.fileExists(atPath: candidate.path) {
                fixtureUrl = candidate
                break
            }
            dir = dir.deletingLastPathComponent()
        }
        let path = try XCTUnwrap(fixtureUrl)
        let data = try Data(contentsOf: path)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try XCTUnwrap(root["messages"] as? [[String: Any]])
    }

    private func verifyFixtureRow(_ row: [String: Any]) throws {
        let name = row["name"] as? String ?? "?"
        let bytes = decodeHex(row["hex"] as? String ?? "")
        guard case .message(let msg) = ControlMessage.decode(bytes) else {
            return XCTFail("decode failed for \(name)")
        }
        XCTAssertEqual(msg.capabilityId, ControlCapabilityId.penStylus, name)
        XCTAssertEqual(Int(msg.messageType), row["messageType"] as? Int ?? -1, name)
        let expected = try XCTUnwrap(row["expected"] as? [String: Any])
        switch msg.messageType {
        case PenStylusMessageType.penEvent:
            let event = try XCTUnwrap(PenEvent.decode(msg.body), name)
            XCTAssertEqual(Int(event.action.rawValue), expected["action"] as? Int, name)
            XCTAssertEqual(Int(event.toolType.rawValue), expected["toolType"] as? Int, name)
            XCTAssertEqual(Int(event.buttons), expected["buttons"] as? Int, name)
            XCTAssertEqual(Int(event.normX), expected["normX"] as? Int, name)
            XCTAssertEqual(Int(event.normY), expected["normY"] as? Int, name)
            XCTAssertEqual(Int(event.pressure), expected["pressure"] as? Int, name)
            XCTAssertEqual(Int(event.tiltX), expected["tiltX"] as? Int, name)
            XCTAssertEqual(Int(event.tiltY), expected["tiltY"] as? Int, name)
            XCTAssertEqual(Int(event.timestampMs), expected["timestampMs"] as? Int, name)
            XCTAssertEqual(event.encode(), msg.body, name)
        case PenStylusMessageType.penConfig:
            let config = try XCTUnwrap(PenConfig.decode(msg.body), name)
            XCTAssertEqual(config.enabled, expected["enabled"] as? Bool, name)
            XCTAssertEqual(config.palmRejection, expected["palmRejection"] as? Bool, name)
            XCTAssertEqual(config.encode(), msg.body, name)
        default:
            XCTFail("unexpected messageType for \(name)")
        }
    }

    private func decodeHex(_ hex: String) -> Data {
        var data = Data()
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2)
            if let byte = UInt8(hex[idx..<next], radix: 16) {
                data.append(byte)
            }
            idx = next
        }
        return data
    }
}

private final class FakePenControlContext: ControlHandlerContext {
    let deviceId: Data
    var permission: DevicePermission = .control
    var channelState: ControlChannelState = .off
    var linkHealth: ControlLinkHealth = .idle
    var now: Int = 1000
    var sent: [ControlMessage] = []

    init(deviceId: Data) {
        self.deviceId = deviceId
    }

    func send(_ message: ControlMessage) -> ControlSendResult {
        sent.append(message)
        return .queued
    }

    func requestStream() -> UInt32 { 2 }
    func consumed(streamId: UInt32, bytes: UInt32) {}
    func grantCredit(streamId: UInt32, bytes: UInt32) {}
    func resetStream(_ streamId: UInt32, code: UInt16) {}
    func closeStream(_ streamId: UInt32) {}
}
