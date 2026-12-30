import XCTest
@testable import DuetooCore

/// T-24-05
final class CastQualityPlanTests: XCTestCase {
    func test_fpsCappedAt30AndPixelCap() {
        let target = CastQualityPlan.target(
            screenWidth: 1080,
            screenHeight: 2400,
            preset: .sharp,
            link: .wifi,
            codec: .avc,
            macToPhoneVideoActive: false
        )
        XCTAssertEqual(target.fps, 30)
        XCTAssertLessThanOrEqual(target.maxPixels, 2_073_600)
        XCTAssertGreaterThan(target.targetBps, 0)
    }

    func test_downlinkReductionAndRescale() {
        let full = CastQualityPlan.target(
            screenWidth: 1080,
            screenHeight: 1920,
            preset: .balanced,
            link: .usb,
            codec: .avc,
            macToPhoneVideoActive: false
        )
        let reduced = CastQualityPlan.target(
            screenWidth: 1080,
            screenHeight: 1920,
            preset: .balanced,
            link: .usb,
            codec: .avc,
            macToPhoneVideoActive: true
        )
        XCTAssertLessThan(reduced.targetBps, full.targetBps)
        let rescaled = CastQualityPlan.rescaleBps(
            targetBps: 6_000_000,
            acceptedPixels: 2_000_000,
            finalPixels: 1_000_000
        )
        XCTAssertEqual(rescaled, 3_000_000)
    }

    func test_hevcOptionalPreferAvcByDefault() {
        XCTAssertEqual(
            CastQualityPlan.chooseCodec(phoneMask: 3, hostMask: 3),
            .avc
        )
        XCTAssertEqual(
            CastQualityPlan.chooseCodec(
                phoneMask: 3, hostMask: 3, preferHevc: true
            ),
            .hevc
        )
    }
}
