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
