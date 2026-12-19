import XCTest
@testable import DuetooCore

/// T-24-01: round trip of all 10 reverse-cast messages.
final class ReverseCastMessagesTests: XCTestCase {
    func test_requestRoundTrip() {
        let body = CastRequest(
            codecMask: 0x03,
            screenWidth: 1080,
            screenHeight: 2400,
            densityDpi: 480,
            sdkInt: 31,
            flags: 1
        )
        let message = ReverseCastMessages.request(streamId: 1, body: body)
        XCTAssertEqual(message.flags, [.mustUnderstand, .realtime])
        XCTAssertEqual(message.capabilityId, 0x0030)
        XCTAssertEqual(message.messageType, 1)
        XCTAssertEqual(CastRequest.decode(message.body), body)
        XCTAssertEqual(body.encode().count, 9)
    }

    func test_acceptRoundTrip() {
        let body = CastAccept(
            codec: .avc,
            maxPixels: 2_073_600,
            fps: 30,
            targetBps: 6_000_000,
            idrIntervalMs: 2000
        )
        let message = ReverseCastMessages.accept(streamId: 1, body: body)
        XCTAssertEqual(message.flags, [.realtime])
        XCTAssertEqual(CastAccept.decode(message.body), body)
        XCTAssertEqual(body.encode().count, 13)
    }

    func test_declineAndStopCarryEndStreamAndReason() {
        let decline = ReverseCastMessages.decline(
            streamId: 1,
            reason: ReverseCastReason.declinedByUser
        )
        XCTAssertEqual(decline.flags, [.realtime, .endStream])
        XCTAssertEqual(
            ReverseCastMessages.decodeReason(decline.body),
            ReverseCastReason.declinedByUser
        )
        let stop = ReverseCastMessages.stop(
            streamId: 1,
            reason: ReverseCastReason.userStopped
        )
        XCTAssertEqual(stop.flags, [.mustUnderstand, .realtime, .endStream])
        XCTAssertEqual(
            ReverseCastMessages.decodeReason(stop.body),
            ReverseCastReason.userStopped
        )
    }

    func test_configRejectsBadRotation() {
        var bytes = CastConfig(
            configSeq: 1,
            codec: .avc,
            width: 960,
            height: 2144,
            fps: 30,
            rotation: 90
        ).encode()
        bytes[8] = 0
        bytes[9] = 45
        XCTAssertNil(CastConfig.decode(bytes))
    }

    func test_configRoundTrip() {
        let body = CastConfig(
            configSeq: 2,
            codec: .hevc,
            width: 1664,
            height: 1000,
            fps: 30,
            rotation: 270,
            contentFlags: 1
        )
        let message = ReverseCastMessages.config(streamId: 3, body: body)
        XCTAssertEqual(message.flags, [.realtime])
        XCTAssertEqual(CastConfig.decode(message.body), body)
        XCTAssertTrue(body.isSingleApp)
    }

    func test_frameFragmentSizeBounds() {
        let header = CastFrameHeader(
            configSeq: 1,
            frameSeq: 0,
            ptsMs: 10,
            frameFlags: [.key, .last],
            fragIndex: 0
        )
        let ok = Data(count: 16_384)
        XCTAssertNotNil(
            ReverseCastMessages.frame(streamId: 1, header: header, data: ok)
        )
        let decoded = CastFrameHeader.decode(header.encode() + ok)
        XCTAssertEqual(decoded?.0, header)
        XCTAssertEqual(decoded?.1.count, 16_384)

        let tooBig = Data(count: 16_385)
        XCTAssertNil(
            ReverseCastMessages.frame(streamId: 1, header: header, data: tooBig)
        )
        XCTAssertNil(CastFrameHeader.decode(header.encode() + tooBig))
    }

    func test_frameFlagsReservedBitsIgnoredOnRead() {
        var body = CastFrameHeader(
            configSeq: 1,
            frameSeq: 4,
            ptsMs: 40,
            frameFlags: [.key, .last],
            fragIndex: 0
        ).encode()
        body[10] = 0xF3
        body.append(contentsOf: [0xAA])
        let decoded = CastFrameHeader.decode(body)
        XCTAssertEqual(decoded?.0.frameFlags, [.key, .last])
        XCTAssertEqual(decoded?.1, Data([0xAA]))
    }

    func test_keyframeRequestStateSuspendStats() {
        let kf = ReverseCastMessages.keyframeRequest(
            streamId: 1,
            configSeq: 3,
            reason: .decodeError
        )
        XCTAssertEqual(
            ReverseCastMessages.decodeKeyframeRequest(kf.body)?.reason,
            .decodeError
        )
        let state = ReverseCastMessages.state(streamId: 1, state: .pausedByUser)
        XCTAssertEqual(
            ReverseCastMessages.decodeState(state.body),
            .pausedByUser
        )
        let suspend = ReverseCastMessages.localVideoSuspend(
            streamId: 1,
            suspended: true
        )
        XCTAssertEqual(ReverseCastMessages.decodeSuspend(suspend.body), true)
        let stats = CastStats(
            framesPresented: 10,
            framesDropped: 1,
            decodeBacklogMs: 40,
            lastFrameSeq: 99
        )
        let message = ReverseCastMessages.stats(streamId: 1, body: stats)
        XCTAssertTrue(message.flags.isEmpty)
        XCTAssertEqual(CastStats.decode(message.body), stats)
    }

    func test_truncatedBodiesRejected() {
        XCTAssertNil(CastRequest.decode(Data([1, 2, 3])))
        XCTAssertNil(CastAccept.decode(Data(count: 12)))
        XCTAssertNil(CastConfig.decode(Data(count: 10)))
        XCTAssertNil(CastStats.decode(Data(count: 9)))
        XCTAssertNil(ReverseCastMessages.decodeReason(Data([1])))
        XCTAssertNil(CastAccept.decode(Data(
            [0] + [UInt8](repeating: 0, count: 12)
        )))
    }

    func test_unknownReasonCodesStillRoundTripAsUInt16() {
        let message = ReverseCastMessages.stop(streamId: 1, reason: 0x01FF)
        XCTAssertEqual(ReverseCastMessages.decodeReason(message.body), 0x01FF)
        XCTAssertFalse(ReverseCastReason.known.contains(0x01FF))
    }
}
