import XCTest
@testable import DuetooCore

/// T-24-02: TLV encode/decode and listing rules.
final class ReverseCastCapabilityTests: XCTestCase {
    func test_phoneParamsRoundTripAndSize() {
        let params = ReverseCastCapability.PhoneParams(
            codecMask: 0x03,
            maxPixels: 2_073_600,
            maxFps: 30,
            flags: ReverseCastCapability.phoneSingleAppCapable
        )
        let encoded = params.encode()
        XCTAssertEqual(encoded.count, 15)
        XCTAssertEqual(ReverseCastCapability.PhoneParams.decode(encoded), params)
        XCTAssertTrue(params.supportsAvc)
        XCTAssertTrue(params.supportsHevc)
        XCTAssertTrue(params.singleAppCapable)
    }

    func test_hostParamsRoundTripAndSize() {
        let params = ReverseCastCapability.HostParams(
            decodeCodecMask: 0x01,
            maxPixels: 2_073_600,
            streamWindowKiB: 512,
            maxViewers: 2
        )
        let encoded = params.encode()
        XCTAssertEqual(encoded.count, 16)
        XCTAssertEqual(ReverseCastCapability.HostParams.decode(encoded), params)
    }

    func test_unknownTlvIgnoredMissingMandatoryDisables() {
        var phone = ReverseCastCapability.PhoneParams(
            codecMask: 1,
            maxPixels: 100,
            maxFps: 30
        ).encode()
        phone.append(contentsOf: [0x7F, 2, 0xAA, 0xBB])
        XCTAssertNotNil(ReverseCastCapability.PhoneParams.decode(phone))

        // Drop maxFps TLV → disabled.
        let incomplete = Data([0x01, 1, 1, 0x02, 4, 0, 0, 0, 100, 0x04, 1, 0])
        XCTAssertNil(ReverseCastCapability.PhoneParams.decode(incomplete))
    }

    func test_paramLenMustNotExceedSixteen() {
        let params = ReverseCastCapability.PhoneParams(
            codecMask: 1,
            maxPixels: 1,
            maxFps: 30
        )
        XCTAssertLessThanOrEqual(
            params.encode().count,
            CapabilityEntry.maxParams
        )
        XCTAssertLessThanOrEqual(
            ReverseCastCapability.HostParams(
                decodeCodecMask: 1,
                maxPixels: 1
            ).encode().count,
            CapabilityEntry.maxParams
        )
    }

    func test_phoneNotListedBelowApi29OrWithoutEncoder() {
        let params = ReverseCastCapability.PhoneParams(
            codecMask: 1,
            maxPixels: 1000,
            maxFps: 30
        )
        XCTAssertNil(
            ReverseCastCapability.phoneEntry(
                apiLevel: 28,
                params: params,
                sharingEnabled: true
            )
        )
        XCTAssertNil(
            ReverseCastCapability.phoneEntry(
                apiLevel: 31,
                params: nil,
                sharingEnabled: true
            )
        )
        XCTAssertNil(
            ReverseCastCapability.phoneEntry(
                apiLevel: 31,
                params: ReverseCastCapability.PhoneParams(
                    codecMask: 0,
                    maxPixels: 1000,
                    maxFps: 30
                ),
                sharingEnabled: true
            )
        )
        XCTAssertNil(
            ReverseCastCapability.phoneEntry(
                apiLevel: 31,
                params: params,
                sharingEnabled: false
            )
        )
        let entry = ReverseCastCapability.phoneEntry(
            apiLevel: 29,
            params: params,
            sharingEnabled: true
        )
        XCTAssertEqual(entry?.roles, .send)
        XCTAssertEqual(entry?.id, 0x0030)
    }

    func test_hostListsReceiveOnly() {
        let entry = ReverseCastCapability.hostEntry(
            params: .init(decodeCodecMask: 1, maxPixels: 2_073_600)
        )
        XCTAssertEqual(entry?.roles, .receive)
        let descriptor = ReverseCastCapability.hostDescriptor(
            params: .init(decodeCodecMask: 3, maxPixels: 2_073_600)
        )
        XCTAssertEqual(descriptor?.priority, .realtime)
        XCTAssertEqual(descriptor?.roles, .receive)
    }

    func test_wantsRealtimeBitIsNotRequired() {
        // Decision-sheet §4 item 3: bit0 wantsRealtime is dead.
        let params = ReverseCastCapability.PhoneParams(
            codecMask: 1,
            maxPixels: 100,
            maxFps: 30,
            flags: 0
        )
        XCTAssertNotNil(ReverseCastCapability.PhoneParams.decode(params.encode()))
        XCTAssertFalse(params.singleAppCapable)
    }
}
