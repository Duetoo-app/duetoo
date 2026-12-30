import XCTest
import DuetooCore

final class ReverseCastInputTests: XCTestCase {
    func test_controlStateRoundTripAndRejectsShort() {
        let state = CastControlState(mode: .standard, reason: .fallback)
        let encoded = state.encode()
        XCTAssertEqual(encoded, Data([0x01, 0x01]))
        XCTAssertEqual(CastControlState.decode(encoded), state)
        XCTAssertNil(CastControlState.decode(Data([0x01])))
        XCTAssertNil(CastControlState.decode(Data([0x99, 0x00])))
    }

    func test_pointerEventRoundTripAndScrollDeltas() {
        let event = CastPointerEvent(
            action: .scroll,
            normX: 32768,
            normY: 16384,
            deltaX: -12,
            deltaY: 45,
            timestampMs: 0x01020304
        )
        let encoded = event.encode()
        XCTAssertEqual(encoded.count, 13)
        XCTAssertEqual(CastPointerEvent.decode(encoded), event)
        XCTAssertNil(CastPointerEvent.decode(Data(repeating: 0, count: 12)))
    }

    func test_keyEventRoundTripWithArabicUtf8() {
        let event = CastKeyEvent(
            action: .text,
            logicalKey: .none,
            modifiers: 0,
            text: "مرحبا Duetoo"
        )
        let encoded = event.encode()
        XCTAssertNotNil(encoded)
        XCTAssertEqual(CastKeyEvent.decode(encoded!), event)
        XCTAssertNil(CastKeyEvent.decode(Data([0x02, 0x00])))
    }

    func test_navActionRoundTrip() {
        let nav = CastNavAction(action: .back)
        let encoded = nav.encode()
        XCTAssertEqual(encoded, Data([0x01]))
        XCTAssertEqual(CastNavAction.decode(encoded), nav)
        XCTAssertNil(CastNavAction.decode(Data([0x00])))
    }

    func test_castInputMapperConvertsAppKitOriginAndLetterbox() {
        // 16:10 stream inside a wider 200x100 view => pillarboxed: video rect x in [20, 180], y in [0, 100].
        // AppKit origin is bottom-left: y=100 is top (normY=0), y=0 is bottom (normY=65535).
        let topLeft = CastInputMapper.map(
            viewX: 20,
            viewY: 100,
            viewWidth: 200,
            viewHeight: 100,
            streamWidth: 160,
            streamHeight: 100,
            clampToBounds: false
        )
        XCTAssertEqual(topLeft?.normX, 0)
        XCTAssertEqual(topLeft?.normY, 0)

        let bottomRight = CastInputMapper.map(
            viewX: 180,
            viewY: 0,
            viewWidth: 200,
            viewHeight: 100,
            streamWidth: 160,
            streamHeight: 100,
            clampToBounds: false
        )
        XCTAssertEqual(bottomRight?.normX, 65535)
        XCTAssertEqual(bottomRight?.normY, 65535)

        // Click in left pillarbox returns nil when not clamping, and clamps to x=0 when clamping.
        XCTAssertNil(
            CastInputMapper.map(
                viewX: 5,
                viewY: 50,
                viewWidth: 200,
                viewHeight: 100,
                streamWidth: 160,
                streamHeight: 100,
                clampToBounds: false
            )
        )
        let clamped = CastInputMapper.map(
            viewX: 5,
            viewY: 50,
            viewWidth: 200,
            viewHeight: 100,
            streamWidth: 160,
            streamHeight: 100,
            clampToBounds: true
        )
        XCTAssertEqual(clamped?.normX, 0)
        XCTAssertEqual(clamped?.normY, 32768)
    }

    func test_handlerGatesSendingUntilControlStateIsActive() {
        var states: [CastControlState] = []
        let handler = ReverseCastInputHandler { _, state in
            states.append(state)
        }
        let ctx = FakeControlContext(deviceId: Data([1, 2, 3, 4]))
        handler.sessionDidNegotiate(
            NegotiatedCapability(
                id: ControlCapabilityId.reverseCastInput,
                revision: 1,
                canSend: true,
                canReceive: true,
                peerParams: Data()
            ),
            context: ctx
        )
        // Before CONTROL_STATE(standard), sending pointer is dropped.
        XCTAssertFalse(
            handler.sendPointer(
                CastPointerEvent(action: .down, normX: 100, normY: 200, deltaX: 0, deltaY: 0, timestampMs: 1),
                context: ctx
            )
        )
        XCTAssertTrue(ctx.sent.isEmpty)

        // Receive CONTROL_STATE(standard).
        let stateMsg = ControlMessage(
            capabilityId: ControlCapabilityId.reverseCastInput,
            messageType: ReverseCastInputMessageType.controlState,
            body: CastControlState(mode: .standard, reason: .user).encode()
        )
        XCTAssertEqual(handler.handle(stateMsg, context: ctx), .handled)
        XCTAssertEqual(states.last?.mode, .standard)

        // Now pointer, key, and nav send cleanly.
        XCTAssertTrue(
            handler.sendPointer(
                CastPointerEvent(action: .down, normX: 100, normY: 200, deltaX: 0, deltaY: 0, timestampMs: 2),
                context: ctx
            )
        )
        XCTAssertTrue(handler.sendNav(CastNavAction(action: .home), context: ctx))
        XCTAssertTrue(
            handler.sendKey(
                CastKeyEvent(action: .text, logicalKey: .none, modifiers: 0, text: "hi"),
                context: ctx
            )
        )
        XCTAssertEqual(ctx.sent.count, 3)

        handler.sessionDidClose(.userDisconnect)
        XCTAssertEqual(states.last?.mode, .off)
    }

    func test_handlerLifecycleDescriptorPolicyAndInvalidMessages() {
        var states: [CastControlState] = []
        let handler = ReverseCastInputHandler { _, state in
            states.append(state)
        }
        XCTAssertEqual(handler.descriptor.id, ControlCapabilityId.reverseCastInput)
        XCTAssertEqual(handler.descriptor.maxRevision, 1)
        XCTAssertEqual(handler.descriptor.priority, .interactive)

        let registry = ControlPolicyRegistry()
        ReverseCastInputHandler.registerPolicy(in: registry)
        XCTAssertTrue(
            registry.allows(
                capabilityId: ControlCapabilityId.reverseCastInput,
                direction: .inbound,
                deviceId: Data([1, 2, 3, 4]),
                permission: .viewOnly
            )
        )

        let ctx = FakeControlContext(deviceId: Data([9, 8, 7, 6]))
        // Inactive key & nav return false.
        XCTAssertFalse(
            handler.sendKey(
                CastKeyEvent(action: .text, logicalKey: .none, modifiers: 0, text: "a"),
                context: ctx
            )
        )
        XCTAssertFalse(handler.sendNav(CastNavAction(action: .back), context: ctx))
        handler.streamDidReset(streamId: 2, code: 0, origin: .local)
        handler.stateDidChange(.policy(allowed: true), context: ctx)
        handler.sessionDidClose(.userDisconnect)
        XCTAssertEqual(handler.controlState.mode, .off)
        XCTAssertTrue(states.isEmpty)
    }

    func test_handlerRejectsInvalidCapabilityTypeAndMalformedControlState() {
        var states: [CastControlState] = []
        let handler = ReverseCastInputHandler { _, state in states.append(state) }
        let ctx = FakeControlContext(deviceId: Data([9, 8, 7, 6]))
        XCTAssertEqual(
            handler.handle(
                ControlMessage(capabilityId: 0x9999, messageType: 1, body: Data()),
                context: ctx
            ),
            .unsupportedType
        )
        XCTAssertEqual(
            handler.handle(
                ControlMessage(
                    capabilityId: ControlCapabilityId.reverseCastInput,
                    messageType: 0x99,
                    body: Data()
                ),
                context: ctx
            ),
            .unsupportedType
        )
        XCTAssertEqual(
            handler.handle(
                ControlMessage(
                    capabilityId: ControlCapabilityId.reverseCastInput,
                    messageType: ReverseCastInputMessageType.controlState,
                    body: Data([0x01])
                ),
                context: ctx
            ),
            .handled
        )
        XCTAssertTrue(states.isEmpty)
    }

    func test_handlerRejectsOverlongKeyText() {
        let handler = ReverseCastInputHandler { _, _ in }
        let ctx = FakeControlContext(deviceId: Data([9, 8, 7, 6]))
        handler.sessionDidNegotiate(
            NegotiatedCapability(
                id: ControlCapabilityId.reverseCastInput,
                revision: 1,
                canSend: true,
                canReceive: true,
                peerParams: Data()
            ),
            context: ctx
        )
        _ = handler.handle(
            ControlMessage(
                capabilityId: ControlCapabilityId.reverseCastInput,
                messageType: ReverseCastInputMessageType.controlState,
                body: CastControlState(mode: .standard, reason: .user).encode()
            ),
            context: ctx
        )
        XCTAssertFalse(
            handler.sendKey(
                CastKeyEvent(
                    action: .text,
                    logicalKey: .none,
                    modifiers: 0,
                    text: String(repeating: "x", count: 1025)
                ),
                context: ctx
            )
        )
    }

    func test_castInputMapperLetterboxedTopBottomAndInvalidDimensions() {
        // Invalid dimensions return nil.
        XCTAssertNil(
            CastInputMapper.map(
                viewX: 10, viewY: 10, viewWidth: 0, viewHeight: 100,
                streamWidth: 100, streamHeight: 100, clampToBounds: true
            )
        )
        XCTAssertNil(
            CastInputMapper.map(
                viewX: 10, viewY: 10, viewWidth: 100, viewHeight: 100,
                streamWidth: 0, streamHeight: 100, clampToBounds: true
            )
        )
        // Narrower view (100x200) with wider stream (200x100) => letterboxed y in [75, 125].
        let center = CastInputMapper.map(
            viewX: 50, viewY: 100, viewWidth: 100, viewHeight: 200,
            streamWidth: 200, streamHeight: 100, clampToBounds: false
        )
        XCTAssertEqual(center?.normX, 32768)
        XCTAssertEqual(center?.normY, 32768)
        // Outside letterbox top bar returns nil unless clamping.
        XCTAssertNil(
            CastInputMapper.map(
                viewX: 50, viewY: 190, viewWidth: 100, viewHeight: 200,
                streamWidth: 200, streamHeight: 100, clampToBounds: false
            )
        )
        let clampedTop = CastInputMapper.map(
            viewX: 50, viewY: 190, viewWidth: 100, viewHeight: 200,
            streamWidth: 200, streamHeight: 100, clampToBounds: true
        )
        XCTAssertEqual(clampedTop?.normY, 0)
    }
}

final class ReverseCastInputFixtureTests: XCTestCase {
    func test_sharedFixtureMessagesDecodeAndRoundTrip() throws {
        let rows = try loadFixtureRows()
        XCTAssertGreaterThanOrEqual(rows.count, 8)
        for row in rows {
            try verifyFixtureRow(row)
        }
    }

    private func loadFixtureRows() throws -> [[String: Any]] {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        var fixtureUrl: URL?
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("protocol/fixtures/reverse-cast-input-v1.json")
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
        XCTAssertEqual(msg.capabilityId, ControlCapabilityId.reverseCastInput, name)
        XCTAssertEqual(Int(msg.messageType), row["messageType"] as? Int ?? -1, name)
        let expected = try XCTUnwrap(row["expected"] as? [String: Any])
        switch msg.messageType {
        case ReverseCastInputMessageType.controlState:
            let state = try XCTUnwrap(CastControlState.decode(msg.body), name)
            XCTAssertEqual(Int(state.mode.rawValue), expected["mode"] as? Int, name)
            XCTAssertEqual(Int(state.reason.rawValue), expected["reason"] as? Int, name)
            XCTAssertEqual(state.encode(), msg.body, name)
        case ReverseCastInputMessageType.pointerEvent:
            let ptr = try XCTUnwrap(CastPointerEvent.decode(msg.body), name)
            XCTAssertEqual(Int(ptr.action.rawValue), expected["action"] as? Int, name)
            XCTAssertEqual(Int(ptr.normX), expected["normX"] as? Int, name)
            XCTAssertEqual(Int(ptr.normY), expected["normY"] as? Int, name)
            XCTAssertEqual(Int(ptr.deltaX), expected["deltaX"] as? Int, name)
            XCTAssertEqual(Int(ptr.deltaY), expected["deltaY"] as? Int, name)
            XCTAssertEqual(Int(ptr.timestampMs), expected["timestampMs"] as? Int, name)
            XCTAssertEqual(ptr.encode(), msg.body, name)
        case ReverseCastInputMessageType.keyEvent:
            let key = try XCTUnwrap(CastKeyEvent.decode(msg.body), name)
            XCTAssertEqual(Int(key.action.rawValue), expected["action"] as? Int, name)
            XCTAssertEqual(Int(key.logicalKey.rawValue), expected["logicalKey"] as? Int, name)
            XCTAssertEqual(Int(key.modifiers), expected["modifiers"] as? Int, name)
            XCTAssertEqual(key.text, expected["text"] as? String, name)
            XCTAssertEqual(key.encode(), msg.body, name)
        case ReverseCastInputMessageType.navAction:
            let nav = try XCTUnwrap(CastNavAction.decode(msg.body), name)
            XCTAssertEqual(Int(nav.action.rawValue), expected["action"] as? Int, name)
            XCTAssertEqual(nav.encode(), msg.body, name)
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

private final class FakeControlContext: ControlHandlerContext {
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
