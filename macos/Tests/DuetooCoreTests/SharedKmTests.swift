import XCTest
import DuetooCore

final class SharedKmTests: XCTestCase {
    private let screen = HostScreenBounds(minX: 0, minY: 0, maxX: 1920, maxY: 1080)
    private let deviceA = Data([0xAA, 0xBB, 0xCC, 0xDD])

    func test_messagesRoundTripAndRejectInvalidBytes() {
        let state = SharedKmState(mode: .readyStandard, reason: .fallback)
        XCTAssertEqual(SharedKmState.decode(state.encode()), state)
        XCTAssertNil(SharedKmState.decode(Data([0x01])))
        XCTAssertNil(SharedKmState.decode(Data([0x99, 0x00])))
        XCTAssertTrue(SharedKmMode.readyStandard.isReady)
        XCTAssertTrue(SharedKmMode.readyEnhanced.isReady)
        XCTAssertFalse(SharedKmMode.off.isReady)

        XCTAssertEqual(SharedKmEdge.left.opposite, .right)
        XCTAssertEqual(SharedKmEdge.right.opposite, .left)
        XCTAssertEqual(SharedKmEdge.top.opposite, .bottom)
        XCTAssertEqual(SharedKmEdge.bottom.opposite, .top)

        let enter = SharedKmEnter(edge: .right, entryNorm: 32768, cursorVisible: true)
        XCTAssertEqual(SharedKmEnter.decode(enter.encode()), enter)
        XCTAssertNil(SharedKmEnter.decode(Data([0x01, 0x00])))
        XCTAssertNil(SharedKmEnter.decode(Data([0x99, 0x00, 0x00, 0x01])))

        let leave = SharedKmLeave(edge: .left, exitNorm: 1234, reason: .hotkey)
        XCTAssertEqual(SharedKmLeave.decode(leave.encode()), leave)
        XCTAssertNil(SharedKmLeave.decode(Data([0x01])))
        XCTAssertNil(SharedKmLeave.decode(Data([0x01, 0x00, 0x00, 0x99])))

        let ptr = SharedKmPointerEvent(
            action: .rightClick, normX: 100, normY: 200, deltaX: -5, deltaY: 8, timestampMs: 999
        )
        XCTAssertEqual(SharedKmPointerEvent.decode(ptr.encode()), ptr)
        XCTAssertNil(SharedKmPointerEvent.decode(Data(repeating: 0, count: 12)))
        XCTAssertNil(SharedKmPointerEvent.decode(Data([0x99] + Array(repeating: 0, count: 12))))
    }

    func test_edgeControllerRequiresDwellOrPushThenCrossesAndReturns() {
        let ctrl = SharedKmEdgeController(dwellThresholdMs: 120, pushThresholdPx: 24)
        let target = SharedKmTarget(deviceId: deviceA, edge: .right, mode: .readyStandard)

        // Small push before dwell -> arming only.
        XCTAssertTrue(
            ctrl.onHostMouseMoved(
                x: 1920, y: 540, deltaX: 5, deltaY: 0, nowMs: 1000, screen: screen, targets: [target]
            ).isEmpty
        )
        XCTAssertNil(ctrl.activeDeviceId())
        XCTAssertNil(ctrl.currentCursorNorm())

        // Dwell >= 120ms triggers crossing!
        let enterEffects = ctrl.onHostMouseMoved(
            x: 1920, y: 540, deltaX: 2, deltaY: 0, nowMs: 1150, screen: screen, targets: [target]
        )
        XCTAssertEqual(ctrl.activeDeviceId(), deviceA)
        XCTAssertEqual(enterEffects.count, 2)
        XCTAssertEqual(enterEffects[0], .captureHostInput(lockX: 1920, lockY: 540))
        XCTAssertEqual(
            enterEffects[1],
            .sendEnter(deviceId: deviceA, enter: SharedKmEnter(edge: .right, entryNorm: 32768))
        )

        // Move right onto Android -> emits move pointer.
        let moveEffects = ctrl.onHostMouseMoved(
            x: 1920, y: 540, deltaX: 10, deltaY: -5, nowMs: 1170, screen: screen, targets: [target]
        )
        XCTAssertEqual(moveEffects.count, 1)
        XCTAssertNotNil(ctrl.currentCursorNorm())

        // Move left past 0 -> crosses return edge back to Mac!
        let returnEffects = ctrl.onHostMouseMoved(
            x: 1920, y: 540, deltaX: -50, deltaY: 0, nowMs: 1200, screen: screen, targets: [target]
        )
        XCTAssertEqual(ctrl.state, .onHost)
        XCTAssertEqual(returnEffects.count, 2)
        if case .sendLeave(let id, let leave) = returnEffects[0] {
            XCTAssertEqual(id, deviceA)
            XCTAssertEqual(leave.reason, .edgeReturn)
        } else {
            XCTFail("expected sendLeave")
        }
    }

    func test_edgeControllerCoversLeftTopBottomAndExtendedDisplaySuppression() {
        let ctrl = SharedKmEdgeController(dwellThresholdMs: 120, pushThresholdPx: 10)
        // Extended Display active suppresses Shared KM (Spec 026 D4=A).
        let suppressed = SharedKmTarget(
            deviceId: deviceA, edge: .left, mode: .readyStandard, isExtendedDisplayActive: true
        )
        XCTAssertTrue(
            ctrl.onHostMouseMoved(
                x: 0, y: 540, deltaX: -30, deltaY: 0, nowMs: 100, screen: screen, targets: [suppressed]
            ).isEmpty
        )
        XCTAssertTrue(ctrl.forceReturn(reason: .hotkey, screen: screen).isEmpty)

        // Left edge cross + return.
        let leftTarget = SharedKmTarget(deviceId: deviceA, edge: .left, mode: .readyStandard)
        let leftEnter = ctrl.onHostMouseMoved(
            x: 0, y: 540, deltaX: -30, deltaY: 0, nowMs: 200, screen: screen, targets: [leftTarget]
        )
        XCTAssertEqual(leftEnter.count, 2)
        let leftLeave = ctrl.onHostMouseMoved(
            x: 0, y: 540, deltaX: 30, deltaY: 0, nowMs: 220, screen: screen, targets: [leftTarget]
        )
        XCTAssertEqual(leftLeave.count, 2)

        // Top edge cross + panic hotkey return (notifyPeer = false).
        let topTarget = SharedKmTarget(deviceId: deviceA, edge: .top, mode: .readyStandard)
        XCTAssertEqual(
            ctrl.onHostMouseMoved(
                x: 960, y: 0, deltaX: 0, deltaY: -30, nowMs: 300, screen: screen, targets: [topTarget]
            ).count,
            2
        )
        XCTAssertEqual(ctrl.forceReturn(reason: .hotkey, screen: screen, notifyPeer: false).count, 1)

        // Bottom edge cross + return.
        let bottomTarget = SharedKmTarget(deviceId: deviceA, edge: .bottom, mode: .readyStandard)
        XCTAssertEqual(
            ctrl.onHostMouseMoved(
                x: 960, y: 1080, deltaX: 0, deltaY: 30, nowMs: 400, screen: screen, targets: [bottomTarget]
            ).count,
            2
        )
        XCTAssertEqual(
            ctrl.onHostMouseMoved(
                x: 960, y: 1080, deltaX: 0, deltaY: -30, nowMs: 420, screen: screen, targets: [bottomTarget]
            ).count,
            2
        )
    }

    func test_handlerLifecyclePolicyAndGuards() {
        let handler = SharedKmHandler(onStateChanged: { _, _ in })
        XCTAssertEqual(handler.descriptor.id, ControlCapabilityId.sharedKm)
        let registry = ControlPolicyRegistry()
        SharedKmHandler.registerPolicy(in: registry)
        XCTAssertTrue(
            registry.allows(
                capabilityId: ControlCapabilityId.sharedKm,
                direction: .inbound,
                deviceId: deviceA,
                permission: .viewOnly
            )
        )
        let ctx = FakeKmContext(deviceId: deviceA)
        let move = SharedKmPointerEvent(action: .move, normX: 0, normY: 0, deltaX: 0, deltaY: 0, timestampMs: 1)
        let key = CastKeyEvent(action: .text, logicalKey: .none, modifiers: 0, text: "a")
        XCTAssertFalse(handler.sendEnter(SharedKmEnter(edge: .right, entryNorm: 0), context: ctx))
        XCTAssertFalse(handler.sendPointer(move, context: ctx))
        XCTAssertFalse(handler.sendKey(key, context: ctx))
        XCTAssertFalse(handler.sendNav(CastNavAction(action: .back), context: ctx))
        let capId = ControlCapabilityId.sharedKm
        XCTAssertEqual(
            handler.handle(ControlMessage(capabilityId: 0x9999, messageType: 1, body: Data()), context: ctx),
            .unsupportedType
        )
        XCTAssertEqual(
            handler.handle(ControlMessage(capabilityId: capId, messageType: 0x99, body: Data()), context: ctx),
            .unsupportedType
        )
        XCTAssertEqual(
            handler.handle(
                ControlMessage(capabilityId: capId, messageType: SharedKmMessageType.kmState, body: Data([1])),
                context: ctx
            ),
            .handled
        )
        XCTAssertEqual(
            handler.handle(
                ControlMessage(capabilityId: capId, messageType: SharedKmMessageType.kmLeave, body: Data([1])),
                context: ctx
            ),
            .handled
        )
    }

    func test_handlerSendingAndClose() {
        var states: [SharedKmState] = []
        var leaves: [SharedKmLeave] = []
        let handler = SharedKmHandler(
            onStateChanged: { _, state in states.append(state) },
            onRemoteLeave: { _, leave in leaves.append(leave) }
        )
        let ctx = FakeKmContext(deviceId: deviceA)
        let capId = ControlCapabilityId.sharedKm
        handler.sessionDidNegotiate(
            NegotiatedCapability(id: capId, revision: 1, canSend: true, canReceive: true, peerParams: Data()),
            context: ctx
        )
        let readyBody = SharedKmState(mode: .readyStandard, reason: .user).encode()
        _ = handler.handle(
            ControlMessage(capabilityId: capId, messageType: SharedKmMessageType.kmState, body: readyBody),
            context: ctx
        )
        XCTAssertTrue(handler.sendEnter(SharedKmEnter(edge: .right, entryNorm: 100), context: ctx))
        XCTAssertTrue(handler.sendLeave(SharedKmLeave(edge: .right, exitNorm: 100, reason: .hotkey), context: ctx))
        let move = SharedKmPointerEvent(action: .move, normX: 1, normY: 2, deltaX: 0, deltaY: 0, timestampMs: 1)
        let key = CastKeyEvent(action: .text, logicalKey: .none, modifiers: 0, text: "ok")
        XCTAssertTrue(handler.sendPointer(move, context: ctx))
        XCTAssertTrue(handler.sendKey(key, context: ctx))
        XCTAssertTrue(handler.sendNav(CastNavAction(action: .home), context: ctx))
        let leaveBody = SharedKmLeave(edge: .right, exitNorm: 0, reason: .screenLocked).encode()
        _ = handler.handle(
            ControlMessage(capabilityId: capId, messageType: SharedKmMessageType.kmLeave, body: leaveBody),
            context: ctx
        )
        XCTAssertEqual(leaves.count, 1)
        handler.streamDidReset(streamId: 2, code: 0, origin: .local)
        handler.stateDidChange(.policy(allowed: true), context: ctx)
        handler.sessionDidClose(.userDisconnect)
        XCTAssertEqual(states.last?.mode, .off)
    }
}

final class SharedKmFixtureTests: XCTestCase {
    func test_sharedFixtureMessagesDecodeAndRoundTrip() throws {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        var fixtureUrl: URL?
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("protocol/fixtures/shared-km-v1.json")
            if FileManager.default.fileExists(atPath: candidate.path) {
                fixtureUrl = candidate
                break
            }
            dir = dir.deletingLastPathComponent()
        }
        let path = try XCTUnwrap(fixtureUrl)
        let data = try Data(contentsOf: path)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let rows = try XCTUnwrap(root["messages"] as? [[String: Any]])
        XCTAssertGreaterThanOrEqual(rows.count, 10)
        for row in rows {
            try verifyRow(row)
        }
    }

    private func verifyRow(_ row: [String: Any]) throws {
        let name = row["name"] as? String ?? "?"
        let bytes = decodeHex(row["hex"] as? String ?? "")
        guard case .message(let msg) = ControlMessage.decode(bytes) else {
            return XCTFail("decode failed for \(name)")
        }
        XCTAssertEqual(msg.capabilityId, ControlCapabilityId.sharedKm, name)
        XCTAssertEqual(Int(msg.messageType), row["messageType"] as? Int ?? -1, name)
        let expected = try XCTUnwrap(row["expected"] as? [String: Any])
        switch msg.messageType {
        case SharedKmMessageType.kmState:
            let state = try XCTUnwrap(SharedKmState.decode(msg.body), name)
            XCTAssertEqual(Int(state.mode.rawValue), expected["mode"] as? Int, name)
            XCTAssertEqual(Int(state.reason.rawValue), expected["reason"] as? Int, name)
            XCTAssertEqual(state.encode(), msg.body, name)
        case SharedKmMessageType.kmEnter:
            let enter = try XCTUnwrap(SharedKmEnter.decode(msg.body), name)
            XCTAssertEqual(Int(enter.edge.rawValue), expected["edge"] as? Int, name)
            XCTAssertEqual(Int(enter.entryNorm), expected["entryNorm"] as? Int, name)
            XCTAssertEqual(enter.cursorVisible, expected["cursorVisible"] as? Bool, name)
            XCTAssertEqual(enter.encode(), msg.body, name)
        case SharedKmMessageType.kmLeave:
            let leave = try XCTUnwrap(SharedKmLeave.decode(msg.body), name)
            XCTAssertEqual(Int(leave.edge.rawValue), expected["edge"] as? Int, name)
            XCTAssertEqual(Int(leave.exitNorm), expected["exitNorm"] as? Int, name)
            XCTAssertEqual(Int(leave.reason.rawValue), expected["reason"] as? Int, name)
            XCTAssertEqual(leave.encode(), msg.body, name)
        case SharedKmMessageType.kmPointer:
            let ptr = try XCTUnwrap(SharedKmPointerEvent.decode(msg.body), name)
            XCTAssertEqual(Int(ptr.action.rawValue), expected["action"] as? Int, name)
            XCTAssertEqual(Int(ptr.normX), expected["normX"] as? Int, name)
            XCTAssertEqual(Int(ptr.normY), expected["normY"] as? Int, name)
            XCTAssertEqual(Int(ptr.deltaX), expected["deltaX"] as? Int, name)
            XCTAssertEqual(Int(ptr.deltaY), expected["deltaY"] as? Int, name)
            XCTAssertEqual(Int(ptr.timestampMs), expected["timestampMs"] as? Int, name)
            XCTAssertEqual(ptr.encode(), msg.body, name)
        case SharedKmMessageType.kmKey:
            let key = try XCTUnwrap(CastKeyEvent.decode(msg.body), name)
            XCTAssertEqual(key.text, expected["text"] as? String, name)
            XCTAssertEqual(key.encode(), msg.body, name)
        case SharedKmMessageType.kmNav:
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

private final class FakeKmContext: ControlHandlerContext {
    let deviceId: Data
    var permission: DevicePermission = .control
    var channelState: ControlChannelState = .off
    var linkHealth: ControlLinkHealth = .idle
    var now: Int = 1000
    var sent: [ControlMessage] = []

    init(deviceId: Data) { self.deviceId = deviceId }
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
