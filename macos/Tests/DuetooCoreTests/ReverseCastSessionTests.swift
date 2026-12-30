import XCTest
@testable import DuetooCore

/// T-24-12
final class ReverseCastSessionTests: XCTestCase {
    private let request = CastRequest(
        codecMask: 1,
        screenWidth: 1080,
        screenHeight: 1920,
        densityDpi: 400,
        sdkInt: 31
    )
    private let accept = CastAccept(
        codec: .avc,
        maxPixels: 2_073_600,
        fps: 30,
        targetBps: 5_000_000,
        idrIntervalMs: 2000
    )

    func test_askAllowDenyBusy() {
        var session = ReverseCastSession()
        let ask = session.handleRequest(
            streamId: 1,
            request: request,
            consent: .ask,
            accept: accept,
            nowMs: 0
        )
        XCTAssertEqual(ask, [.promptUser])
        let shown = session.userShow(accept: accept, remember: true, nowMs: 10)
        XCTAssertTrue(shown.effects.contains(.sendAccept(accept)))
        XCTAssertTrue(shown.effects.contains(.openWindow))

        session = ReverseCastSession()
        let denied = session.handleRequest(
            streamId: 1,
            request: request,
            consent: .deny(ReverseCastReason.declinedByUser),
            accept: accept,
            nowMs: 0
        )
        XCTAssertEqual(denied, [.sendDecline(ReverseCastReason.declinedByUser)])

        session = ReverseCastSession()
        _ = session.handleRequest(
            streamId: 1, request: request, consent: .allow,
            accept: accept, nowMs: 0
        )
        let busy = session.handleRequest(
            streamId: 3, request: request, consent: .allow,
            accept: accept, nowMs: 1
        )
        XCTAssertEqual(busy, [.sendDecline(ReverseCastReason.viewerBusy)])
    }

    func test_configThenFrameAndCreditRule() throws {
        var session = ReverseCastSession()
        _ = session.handleRequest(
            streamId: 1, request: request, consent: .allow,
            accept: accept, nowMs: 0
        )
        let config = CastConfig(
            configSeq: 1, codec: .avc, width: 960, height: 1920,
            fps: 30, rotation: 0
        )
        let configEffects = session.handleConfig(config, nowMs: 5)
        XCTAssertTrue(configEffects.contains(.updateWindow(config)))
        XCTAssertTrue(configEffects.contains(.sendKeyframeRequest(.start)))

        // 600 KB frame with credit grants per fragment must complete.
        let payload = Data(count: 600_000)
        let parts = try XCTUnwrap(
            CastFrameFragmenter.fragments(
                configSeq: 1, frameSeq: 0, ptsMs: 0, isKey: true,
                accessUnit: payload
            )
        )
        var sawFrame = false
        for (header, data) in parts {
            let effects = session.handleFrame(
                header: header, data: data, nowMs: 20
            )
            if effects.contains(where: {
                if case .presentFrame = $0 { return true }
                return false
            }) {
                sawFrame = true
            }
            XCTAssertTrue(effects.contains(where: {
                if case .grantCredit = $0 { return true }
                return false
            }))
        }
        XCTAssertTrue(sawFrame)

        session.setDecodeBacklog(3)
        let withheld = session.handleFrame(
            header: CastFrameHeader(
                configSeq: 1, frameSeq: 1, ptsMs: 1,
                frameFlags: [.last], fragIndex: 0
            ),
            data: Data([1]),
            nowMs: 30
        )
        // Non-key jump after seq 0 expecting 1 — actually frameSeq 1 is ok.
        XCTAssertTrue(withheld.contains(.withholdCredit))
    }

    func test_windowClosedAndAcceptTimeout() {
        var session = ReverseCastSession()
        _ = session.handleRequest(
            streamId: 1, request: request, consent: .allow,
            accept: accept, nowMs: 0
        )
        let closed = session.windowClosed()
        XCTAssertTrue(closed.contains(.sendStop(ReverseCastReason.viewerClosed)))
        XCTAssertTrue(closed.contains(.closeWindow))

        session = ReverseCastSession()
        _ = session.handleRequest(
            streamId: 1, request: request, consent: .allow,
            accept: accept, nowMs: 0
        )
        let timed = session.tick(nowMs: ReverseCastSession.acceptTimeoutMs)
        XCTAssertTrue(timed.contains(.sendStop(ReverseCastReason.acceptTimeout)))
    }

    func test_localSuspendEffect() {
        var session = ReverseCastSession()
        XCTAssertEqual(
            session.handleLocalSuspend(true),
            [.suspendLocalVideo(true)]
        )
    }
}
