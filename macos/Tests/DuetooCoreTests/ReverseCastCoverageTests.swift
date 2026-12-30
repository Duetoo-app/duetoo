import XCTest
@testable import DuetooCore

final class ReverseCastCoverageTests: XCTestCase {
    private let deviceId = Data(repeating: 0x33, count: 16)

    // MARK: - CastDecoderPlan

    func test_castDecoderPlan_actionAndOnConfig() {
        let base = CastDecoderPlan.State(
            codec: .avc,
            width: 1080,
            height: 1920,
            sps: Data([1, 2]),
            pps: Data([3, 4]),
            vps: nil
        )
        XCTAssertEqual(CastDecoderPlan.action(current: nil, incoming: base), .recreate)
        XCTAssertEqual(CastDecoderPlan.action(current: base, incoming: base), .keep)
        var diff = base
        diff.codec = .hevc
        XCTAssertEqual(CastDecoderPlan.action(current: base, incoming: diff), .recreate)
        diff = base; diff.width = 720
        XCTAssertEqual(CastDecoderPlan.action(current: base, incoming: diff), .recreate)
        diff = base; diff.height = 1280
        XCTAssertEqual(CastDecoderPlan.action(current: base, incoming: diff), .recreate)
        diff = base; diff.sps = Data([9])
        XCTAssertEqual(CastDecoderPlan.action(current: base, incoming: diff), .recreate)
        diff = base; diff.pps = Data([9])
        XCTAssertEqual(CastDecoderPlan.action(current: base, incoming: diff), .recreate)
        diff = base; diff.vps = Data([5])
        XCTAssertEqual(CastDecoderPlan.action(current: base, incoming: diff), .recreate)

        XCTAssertEqual(
            CastDecoderPlan.onConfig(current: nil, codec: .avc, width: 1080, height: 1920),
            .recreate
        )
        XCTAssertEqual(
            CastDecoderPlan.onConfig(current: base, codec: .avc, width: 1080, height: 1920),
            .flushOnly
        )
        XCTAssertEqual(
            CastDecoderPlan.onConfig(current: base, codec: .hevc, width: 1080, height: 1920),
            .recreate
        )
        XCTAssertEqual(
            CastDecoderPlan.onConfig(current: base, codec: .avc, width: 720, height: 1920),
            .recreate
        )
        XCTAssertEqual(
            CastDecoderPlan.onConfig(current: base, codec: .avc, width: 1080, height: 1280),
            .recreate
        )
    }

    // MARK: - ReverseCastSession

    func test_reverseCastSession_edgeCasesAndDecodeErrors() {
        var session = ReverseCastSession()
        let req = CastRequest(codecMask: 1, screenWidth: 1080, screenHeight: 1920, densityDpi: 400, sdkInt: 33)
        let accept = CastAccept(codec: .avc, maxPixels: 2_073_600, fps: 30, targetBps: 4_000_000, idrIntervalMs: 2000)
        let cfg = CastConfig(configSeq: 1, codec: .avc, width: 1080, height: 1920, fps: 30, rotation: 0, contentFlags: 0)

        XCTAssertTrue(session.userShow(accept: accept, remember: false, nowMs: 0).effects.isEmpty)
        XCTAssertTrue(session.userDecline(nowMs: 0).isEmpty)
        XCTAssertTrue(session.tick(nowMs: 100).isEmpty)
        XCTAssertTrue(session.handleConfig(cfg, nowMs: 100).isEmpty)
        XCTAssertTrue(session.handleState(.pausedByUser).isEmpty)
        XCTAssertTrue(session.handleStop(reason: ReverseCastReason.userStopped).isEmpty)
        XCTAssertTrue(session.sessionClosed().isEmpty)
        XCTAssertTrue(session.noteDecodeError(nowMs: 100).isEmpty)

        _ = session.handleRequest(streamId: 1, request: req, consent: .ask, accept: accept, nowMs: 100)
        let declined = session.userDecline(nowMs: 110)
        XCTAssertTrue(declined.contains(.sendDecline(ReverseCastReason.declinedByUser)))
        XCTAssertTrue(declined.contains(.closeWindow))

        _ = session.handleRequest(streamId: 2, request: req, consent: .ask, accept: accept, nowMs: 200)
        let timedOut = session.tick(nowMs: 200 + ReverseCastSession.askTimeoutMs)
        XCTAssertTrue(timedOut.contains(.sendDecline(ReverseCastReason.declinedByUser)))

        _ = session.handleRequest(streamId: 3, request: req, consent: .ask, accept: accept, nowMs: 1_000)
        let shown = session.userShow(accept: accept, remember: true, nowMs: 1_010)
        XCTAssertTrue(shown.remember)
        XCTAssertTrue(shown.effects.contains(.openWindow))

        _ = session.handleConfig(cfg, nowMs: 1_020)
        XCTAssertEqual(session.handleState(.pausedByUser), [.showState(.pausedByUser)])

        XCTAssertTrue(session.noteDecodeError(nowMs: 1_050).isEmpty)
        let kf = session.noteDecodeError(nowMs: 1_020 + ReverseCastSession.keyframeMinIntervalMs)
        XCTAssertEqual(kf, [.sendKeyframeRequest(.decodeError)])

        var stopped = false
        for i in 0..<ReverseCastSession.decodeErrorLimit {
            let eff = session.noteDecodeError(nowMs: 1_020 + ReverseCastSession.keyframeMinIntervalMs + 10 + i)
            if eff.contains(.sendStop(ReverseCastReason.decoderFailed)) {
                stopped = true
                break
            }
        }
        XCTAssertTrue(stopped)

        _ = session.handleRequest(streamId: 4, request: req, consent: .allow, accept: accept, nowMs: 5_000)
        _ = session.handleConfig(cfg, nowMs: 5_010)
        let stopEff = session.handleStop(reason: ReverseCastReason.userStopped)
        XCTAssertEqual(stopEff, [.closeWindow])

        _ = session.handleRequest(streamId: 5, request: req, consent: .allow, accept: accept, nowMs: 6_000)
        let closeEff = session.sessionClosed()
        XCTAssertEqual(closeEff, [.closeWindow])
    }

    // MARK: - ReverseCastHandler

    func test_reverseCastHandler_fullFlowAndErrorBranches() {
        let store = InMemoryCastConsentStore()
        var recordedEffects: [(Data, [ReverseCastSession.Effect])] = []
        let handler = ReverseCastHandler(
            consentStore: store,
            hostParams: .init(decodeCodecMask: 3, maxPixels: 2_073_600),
            trustEpoch: { TrustEpoch(rawValue: 2) },
            onEffects: { id, e in recordedEffects.append((id, e)) }
        )
        let ctx = TestControlContext(deviceId: deviceId, permission: .viewOnly, now: { 1_000 })

        let reqMsg = ReverseCastMessages.request(
            streamId: 1,
            body: CastRequest(codecMask: 3, screenWidth: 1080, screenHeight: 1920, densityDpi: 400, sdkInt: 33)
        )
        XCTAssertEqual(handler.handle(reqMsg, context: ctx), .handled)
        handler.streamDidReset(streamId: 1, code: 0, origin: .remote)
        handler.stateDidChange(.policy(allowed: true), context: ctx)

        let phoneParams = ReverseCastCapability.PhoneParams(codecMask: 3, maxPixels: 2_073_600, maxFps: 30)
        handler.sessionDidNegotiate(
            NegotiatedCapability(
                id: ControlCapabilityId.reverseCast,
                revision: 1,
                canSend: false,
                canReceive: true,
                peerParams: phoneParams.encode()
            ),
            context: ctx
        )

        XCTAssertEqual(
            handler.handle(
                ControlMessage(capabilityId: ControlCapabilityId.reverseCast, messageType: 0xEE, body: Data()),
                context: ctx
            ),
            .unsupportedType
        )

        for t in [
            ReverseCastMessageType.config,
            ReverseCastMessageType.frame,
            ReverseCastMessageType.state,
            ReverseCastMessageType.localVideoSuspend
        ] {
            XCTAssertEqual(
                handler.handle(
                    ControlMessage(capabilityId: ControlCapabilityId.reverseCast, messageType: t, streamId: 1, body: Data()),
                    context: ctx
                ),
                .handled
            )
        }

        XCTAssertEqual(handler.handle(reqMsg, context: ctx), .handled)
        handler.userDeclined(deviceId: deviceId, context: ctx)
        XCTAssertTrue(ctx.sent.contains { $0.messageType == ReverseCastMessageType.decline })

        ctx.sent.removeAll()
        XCTAssertEqual(handler.handle(reqMsg, context: ctx), .handled)
        handler.userAccepted(deviceId: deviceId, remember: true, context: ctx)
        XCTAssertEqual(store.load(deviceId: deviceId, epoch: TrustEpoch(rawValue: 2)), .allowed)
        XCTAssertTrue(ctx.sent.contains { $0.messageType == ReverseCastMessageType.accept })

        let cfg = CastConfig(configSeq: 1, codec: .hevc, width: 1080, height: 1920, fps: 30, rotation: 0, contentFlags: 0)
        XCTAssertEqual(
            handler.handle(ReverseCastMessages.config(streamId: 1, body: cfg), context: ctx),
            .handled
        )
        XCTAssertTrue(ctx.sent.contains { $0.messageType == ReverseCastMessageType.keyframeRequest })

        let hdr = CastFrameHeader(
            configSeq: 1,
            frameSeq: 1,
            ptsMs: 10,
            frameFlags: [.key, .last],
            fragIndex: 0
        )
        let frameMsg = ReverseCastMessages.frame(streamId: 1, header: hdr, data: Data([0x00, 0x00, 0x00, 0x01, 0x65]))!
        XCTAssertEqual(handler.handle(frameMsg, context: ctx), .handled)
        XCTAssertFalse(ctx.consumedBytes.isEmpty)

        XCTAssertEqual(
            handler.handle(ReverseCastMessages.state(streamId: 1, state: .pausedByUser), context: ctx),
            .handled
        )
        XCTAssertEqual(
            handler.handle(ReverseCastMessages.localVideoSuspend(streamId: 1, suspended: true), context: ctx),
            .handled
        )

        XCTAssertEqual(
            handler.handle(ReverseCastMessages.stop(streamId: 1, reason: ReverseCastReason.userStopped), context: ctx),
            .handled
        )

        XCTAssertEqual(handler.handle(reqMsg, context: ctx), .handled)
        handler.sessionDidClose(.peerEnded)
        XCTAssertFalse(recordedEffects.isEmpty)
    }
}
