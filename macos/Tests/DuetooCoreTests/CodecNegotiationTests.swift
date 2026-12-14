import XCTest
@testable import DuetooCore

final class CodecNegotiationTests: XCTestCase {
    private func hello(profiles: [AvcProfile]) -> HelloMessage {
        HelloMessage(
            version: 3,
            widthPx: 1920,
            heightPx: 1080,
            densityDpi: 320,
            profiles: profiles
        )
    }

    func test_prefersHevcWhenBothSupport() {
        let h = hello(profiles: [
            AvcProfile(profile: 100, level: 40),
            AvcProfile(profile: StreamCodec.hevcProfileIdc, level: 1)
        ])
        XCTAssertTrue(CodecNegotiation.helloSupportsHevc(h))
        XCTAssertEqual(
            CodecNegotiation.choose(hello: h, hostSupportsHevc: true),
            .hevc
        )
    }

    func test_fallsBackToAvcWhenDeviceLacksHevc() {
        let h = hello(profiles: [AvcProfile(profile: 100, level: 40)])
        XCTAssertEqual(
            CodecNegotiation.choose(hello: h, hostSupportsHevc: true),
            .avc
        )
    }

    func test_fallsBackToAvcWhenHostLacksHevc() {
        let h = hello(profiles: [
            AvcProfile(profile: StreamCodec.hevcProfileIdc, level: 1)
        ])
        XCTAssertEqual(
            CodecNegotiation.choose(hello: h, hostSupportsHevc: false),
            .avc
        )
    }

    func test_negotiateAckUsesHevcSentinel() {
        let h = hello(profiles: [
            AvcProfile(profile: 100, level: 40),
            AvcProfile(profile: StreamCodec.hevcProfileIdc, level: 1)
        ])
        let reply = Handshake.negotiate(
            h,
            preset: .sharp,
            hostSupportsHevc: true
        )
        guard case .ack(let ack) = reply else {
            return XCTFail("expected ack")
        }
        XCTAssertEqual(ack.profile, StreamCodec.hevcProfileIdc)
        XCTAssertEqual(ack.fps, 60)
    }

    func test_negotiateEnergyUses30Fps() {
        let h = hello(profiles: [AvcProfile(profile: 100, level: 40)])
        let reply = Handshake.negotiate(
            h,
            preset: .energy,
            hostSupportsHevc: false
        )
        guard case .ack(let ack) = reply else {
            return XCTFail("expected ack")
        }
        XCTAssertEqual(ack.fps, 30)
        XCTAssertEqual(ack.profile, 100)
    }

    func test_avcProfilesStripsHevcSentinel() {
        let h = hello(profiles: [
            AvcProfile(profile: 100, level: 40),
            AvcProfile(profile: StreamCodec.hevcProfileIdc, level: 1)
        ])
        let avc = CodecNegotiation.avcProfiles(from: h)
        XCTAssertEqual(avc.count, 1)
        XCTAssertEqual(avc[0].profile, 100)
    }
}
