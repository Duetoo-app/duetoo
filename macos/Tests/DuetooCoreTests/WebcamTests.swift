import XCTest
import DuetooCore

final class WebcamTests: XCTestCase {
    private let deviceId = Data([0x10, 0x20, 0x30, 0x40])

    func test_messagesRoundTripAndRejectInvalidBytes() {
        XCTAssertEqual(WebcamFacing.rear.toggled, .front)
        XCTAssertEqual(WebcamFacing.front.toggled, .rear)

        let req = WebcamRequest(facing: .rear, width: 1920, height: 1080, fps: 30, audioEnabled: false, codecMask: 3)
        XCTAssertEqual(WebcamRequest.decode(req.encode()), req)
        XCTAssertNil(WebcamRequest.decode(Data([0, 1])))
        XCTAssertNil(WebcamRequest.decode(Data([9, 0, 0, 0, 0, 30, 0, 1])))

        let acc = WebcamAccept(codec: .avc, width: 1920, height: 1080, fps: 30, rotation: 90, audioEnabled: false)
        XCTAssertEqual(WebcamAccept.decode(acc.encode()), acc)
        XCTAssertNil(WebcamAccept.decode(Data([1, 2])))
        XCTAssertNil(WebcamAccept.decode(Data([9, 0, 0, 0, 0, 30, 0, 0, 0])))

        let dec = WebcamDecline(reason: .cameraBusy)
        XCTAssertEqual(WebcamDecline.decode(dec.encode()), dec)
        XCTAssertNil(WebcamDecline.decode(Data()))
        XCTAssertNil(WebcamDecline.decode(Data([0x99])))

        let cfg = WebcamConfig(facing: .front, torch: true, zoomX100: 150, orientationLock: .landscape)
        XCTAssertEqual(WebcamConfig.decode(cfg.encode()), cfg)
        XCTAssertNil(WebcamConfig.decode(Data([1])))
        XCTAssertNil(WebcamConfig.decode(Data([1, 0, 0, 100, 0x99])))

        let vid = WebcamVideoFrame(seq: 1, ptsMs: 1000, isKeyframe: true, annexB: Data([0, 0, 0, 1, 0x67]))
        XCTAssertEqual(WebcamVideoFrame.decode(vid.encode()), vid)
        XCTAssertNil(WebcamVideoFrame.decode(Data([1, 2, 3])))

        let aud = WebcamAudioFrame(seq: 2, ptsMs: 20, opusPayload: Data([0xFC, 0xFF]))
        XCTAssertEqual(WebcamAudioFrame.decode(aud.encode()), aud)
        XCTAssertNil(WebcamAudioFrame.decode(Data([1, 2])))

        let stop = WebcamStop(reason: .user)
        XCTAssertEqual(WebcamStop.decode(stop.encode()), stop)
        XCTAssertNil(WebcamStop.decode(Data()))
        XCTAssertNil(WebcamStop.decode(Data([0x99])))
    }

    func test_handlerLifecycleStreamingDeclineAndClose() {
        var collected: [WebcamSessionEffect] = []
        let handler = WebcamHandler { _, effects in collected.append(contentsOf: effects) }
        XCTAssertEqual(handler.descriptor.id, ControlCapabilityId.webcamMic)
        let registry = ControlPolicyRegistry()
        WebcamHandler.registerPolicy(in: registry)
        XCTAssertTrue(
            registry.allows(
                capabilityId: ControlCapabilityId.webcamMic,
                direction: .inbound,
                deviceId: deviceId,
                permission: .viewOnly
            )
        )
        let ctx = FakeWebcamContext(deviceId: deviceId)
        let capId = ControlCapabilityId.webcamMic
        handler.sessionDidNegotiate(
            NegotiatedCapability(id: capId, revision: 1, canSend: true, canReceive: true, peerParams: Data()),
            context: ctx
        )
        XCTAssertFalse(handler.sendConfig(WebcamConfig(facing: .front), context: ctx))
        XCTAssertTrue(handler.sendRequest(WebcamRequest(), context: ctx))
        XCTAssertFalse(handler.sendRequest(WebcamRequest(), context: ctx))

        let acc = WebcamAccept(codec: .avc, width: 1920, height: 1080, fps: 30, rotation: 0)
        _ = handler.handle(
            ControlMessage(capabilityId: capId, messageType: WebcamMessageType.camAccept, body: acc.encode()),
            context: ctx
        )
        XCTAssertTrue(handler.sendConfig(WebcamConfig(facing: .front, torch: true), context: ctx))
        let vid = WebcamVideoFrame(seq: 1, ptsMs: 10, isKeyframe: true, annexB: Data([1, 2]))
        let aud = WebcamAudioFrame(seq: 1, ptsMs: 20, opusPayload: Data([3, 4]))
        _ = handler.handle(
            ControlMessage(capabilityId: capId, messageType: WebcamMessageType.camVideoFrame, body: vid.encode()),
            context: ctx
        )
        _ = handler.handle(
            ControlMessage(capabilityId: capId, messageType: WebcamMessageType.camAudioFrame, body: aud.encode()),
            context: ctx
        )
        XCTAssertEqual(collected.count, 3)
        XCTAssertTrue(handler.sendStop(.user, context: ctx))
        XCTAssertEqual(handler.session.state, .idle)
    }

    func test_handlerHandlesDeclineStopAndClose() {
        var collected: [WebcamSessionEffect] = []
        let handler = WebcamHandler { _, effects in collected.append(contentsOf: effects) }
        let ctx = FakeWebcamContext(deviceId: deviceId)
        let capId = ControlCapabilityId.webcamMic
        handler.sessionDidNegotiate(
            NegotiatedCapability(id: capId, revision: 1, canSend: true, canReceive: true, peerParams: Data()),
            context: ctx
        )
        _ = handler.handle(
            ControlMessage(
                capabilityId: capId,
                messageType: WebcamMessageType.camDecline,
                body: WebcamDecline(reason: .userDenied).encode()
            ),
            context: ctx
        )
        _ = handler.handle(
            ControlMessage(
                capabilityId: capId,
                messageType: WebcamMessageType.camStop,
                body: WebcamStop(reason: .cameraError).encode()
            ),
            context: ctx
        )
        let acc = WebcamAccept(codec: .hevc, width: 1280, height: 720, fps: 30, rotation: 0)
        _ = handler.handle(
            ControlMessage(capabilityId: capId, messageType: WebcamMessageType.camAccept, body: acc.encode()),
            context: ctx
        )
        handler.streamDidReset(streamId: 2, code: 0, origin: .local)
        handler.stateDidChange(.policy(allowed: true), context: ctx)
        handler.sessionDidClose(.userDisconnect)
        XCTAssertEqual(collected.last, .closePreview(.disconnect))
    }

    func test_handlerIgnoresMalformedAndIdleFrames() {
        var collected: [WebcamSessionEffect] = []
        let handler = WebcamHandler { _, effects in collected.append(contentsOf: effects) }
        let ctx = FakeWebcamContext(deviceId: deviceId)
        let capId = ControlCapabilityId.webcamMic
        XCTAssertEqual(
            handler.handle(ControlMessage(capabilityId: 0x9999, messageType: 1, body: Data()), context: ctx),
            .unsupportedType
        )
        XCTAssertEqual(
            handler.handle(ControlMessage(capabilityId: capId, messageType: 0x99, body: Data()), context: ctx),
            .unsupportedType
        )
        for msgType in [
            WebcamMessageType.camAccept, WebcamMessageType.camDecline,
            WebcamMessageType.camVideoFrame, WebcamMessageType.camAudioFrame, WebcamMessageType.camStop
        ] {
            XCTAssertEqual(
                handler.handle(ControlMessage(capabilityId: capId, messageType: msgType, body: Data()), context: ctx),
                .handled
            )
        }
        let vid = WebcamVideoFrame(seq: 1, ptsMs: 10, isKeyframe: false, annexB: Data([1]))
        let aud = WebcamAudioFrame(seq: 1, ptsMs: 10, opusPayload: Data([1]))
        _ = handler.handle(
            ControlMessage(capabilityId: capId, messageType: WebcamMessageType.camVideoFrame, body: vid.encode()),
            context: ctx
        )
        _ = handler.handle(
            ControlMessage(capabilityId: capId, messageType: WebcamMessageType.camAudioFrame, body: aud.encode()),
            context: ctx
        )
        XCTAssertTrue(collected.isEmpty)
    }
}

final class WebcamFixtureTests: XCTestCase {
    func test_sharedFixtureMessagesDecodeAndRoundTrip() throws {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        var fixtureUrl: URL?
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("protocol/fixtures/webcam-mic-v1.json")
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
        XCTAssertGreaterThanOrEqual(rows.count, 7)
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
        XCTAssertEqual(msg.capabilityId, ControlCapabilityId.webcamMic, name)
        XCTAssertEqual(Int(msg.messageType), row["messageType"] as? Int ?? -1, name)
        let expected = try XCTUnwrap(row["expected"] as? [String: Any])
        switch msg.messageType {
        case WebcamMessageType.camRequest:
            let req = try XCTUnwrap(WebcamRequest.decode(msg.body), name)
            XCTAssertEqual(Int(req.width), expected["width"] as? Int, name)
            XCTAssertEqual(req.encode(), msg.body, name)
        case WebcamMessageType.camAccept:
            let acc = try XCTUnwrap(WebcamAccept.decode(msg.body), name)
            XCTAssertEqual(Int(acc.rotation), expected["rotation"] as? Int, name)
            XCTAssertEqual(acc.encode(), msg.body, name)
        case WebcamMessageType.camDecline:
            let dec = try XCTUnwrap(WebcamDecline.decode(msg.body), name)
            XCTAssertEqual(Int(dec.reason.rawValue), expected["reason"] as? Int, name)
            XCTAssertEqual(dec.encode(), msg.body, name)
        case WebcamMessageType.camConfig:
            let cfg = try XCTUnwrap(WebcamConfig.decode(msg.body), name)
            XCTAssertEqual(cfg.torch, expected["torch"] as? Bool, name)
            XCTAssertEqual(cfg.encode(), msg.body, name)
        case WebcamMessageType.camVideoFrame:
            let vid = try XCTUnwrap(WebcamVideoFrame.decode(msg.body), name)
            XCTAssertEqual(vid.isKeyframe, expected["isKeyframe"] as? Bool, name)
            XCTAssertEqual(vid.encode(), msg.body, name)
        case WebcamMessageType.camAudioFrame:
            let aud = try XCTUnwrap(WebcamAudioFrame.decode(msg.body), name)
            XCTAssertEqual(Int(aud.ptsMs), expected["ptsMs"] as? Int, name)
            XCTAssertEqual(aud.encode(), msg.body, name)
        case WebcamMessageType.camStop:
            let stop = try XCTUnwrap(WebcamStop.decode(msg.body), name)
            XCTAssertEqual(Int(stop.reason.rawValue), expected["reason"] as? Int, name)
            XCTAssertEqual(stop.encode(), msg.body, name)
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

private final class FakeWebcamContext: ControlHandlerContext {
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
