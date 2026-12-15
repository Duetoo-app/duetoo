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

    func test_sessionCodecIsPerSourceNotLastNegotiated() {
        let hevcDevice = Data([0x01])
        let avcDevice = Data([0x02])
        let hevcSource = MirrorEncodePolicy.sourceId(for: hevcDevice, mode: .mirror)
        let avcSource = MirrorEncodePolicy.sourceId(for: avcDevice, mode: .mirror)
        XCTAssertNotEqual(hevcSource, avcSource)

        let bindings = [
            SessionDisplayBinding(
                deviceId: hevcDevice,
                mode: .mirror,
                sourceId: hevcSource,
                plan: .fallback,
                canReceiveVideo: true
            ),
            SessionDisplayBinding(
                deviceId: avcDevice,
                mode: .mirror,
                sourceId: avcSource,
                plan: .fallback,
                canReceiveVideo: true
            )
        ]
        // Last negotiated was HEVC (global bug); per-source map must still
        // give AVC to the AVC-only device.
        let codecs: [Data: StreamCodec] = [
            hevcDevice: .hevc,
            avcDevice: .avc
        ]
        XCTAssertEqual(
            SessionCodecPolicy.codec(
                for: hevcSource,
                bindings: bindings,
                codecsByDevice: codecs,
                fallback: .hevc
            ),
            .hevc
        )
        XCTAssertEqual(
            SessionCodecPolicy.codec(
                for: avcSource,
                bindings: bindings,
                codecsByDevice: codecs,
                fallback: .hevc
            ),
            .avc
        )
    }

    func test_sharedSourcePrefersAvcWhenMixed() {
        let a = Data([0x0A])
        let b = Data([0x0B])
        let source = DisplaySourceID.primaryMirror
        let bindings = [
            SessionDisplayBinding(
                deviceId: a,
                mode: .mirror,
                sourceId: source,
                plan: .fallback,
                canReceiveVideo: true
            ),
            SessionDisplayBinding(
                deviceId: b,
                mode: .mirror,
                sourceId: source,
                plan: .fallback,
                canReceiveVideo: true
            )
        ]
        let codecs: [Data: StreamCodec] = [a: .hevc, b: .avc]
        XCTAssertEqual(
            SessionCodecPolicy.codec(
                for: source,
                bindings: bindings,
                codecsByDevice: codecs
            ),
            .avc
        )
    }

    func test_unknownBindingFallsBackToAvcNotLastGlobalHevc() {
        let device = Data([0xCC])
        let source = DisplaySourceID.extend(deviceId: device)
        let bindings = [
            SessionDisplayBinding(
                deviceId: device,
                mode: .extend,
                sourceId: source,
                plan: .fallback,
                canReceiveVideo: true
            )
        ]
        // Hub must not inherit a prior HEVC global when this device never negotiated.
        XCTAssertEqual(
            SessionCodecPolicy.codec(
                for: source,
                bindings: bindings,
                codecsByDevice: [:],
                fallback: .avc
            ),
            .avc
        )
    }
}
