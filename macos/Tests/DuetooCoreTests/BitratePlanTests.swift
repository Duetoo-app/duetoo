import XCTest
@testable import DuetooCore

final class BitratePlanTests: XCTestCase {
    func test_sharpMatePadClass_isAbout25Mbps() {
        // 2560×1600@60 × 0.12 = 29_491_200, clamped to USB ceil 35M → ~29.5M
        // Spec table: ~25 Mbps class at 0.10–0.12 bpp; with 0.12 → ~29.5M.
        let bps = BitratePlan.targetBps(
            pixelWidth: 2560,
            pixelHeight: 1600,
            fps: 60,
            preset: .sharp,
            link: .usb
        )
        XCTAssertGreaterThanOrEqual(bps, 25_000_000)
        XCTAssertLessThanOrEqual(bps, 35_000_000)
        XCTAssertEqual(bps, 29_491_200)
    }

    func test_energy1080p_isLowBand() {
        // 1920×1080@30 × 0.06 × 1.0 = 3_732_480 → floor 8 Mbps on USB
        let bps = BitratePlan.targetBps(
            pixelWidth: 1920,
            pixelHeight: 1080,
            fps: 30,
            preset: .energy,
            link: .usb
        )
        XCTAssertEqual(bps, 8_000_000)
    }

    func test_wifiApplies075MultiplierAndCeil() {
        let usb = BitratePlan.targetBps(
            pixelWidth: 2560,
            pixelHeight: 1600,
            fps: 60,
            preset: .sharp,
            link: .usb
        )
        let wifi = BitratePlan.targetBps(
            pixelWidth: 2560,
            pixelHeight: 1600,
            fps: 60,
            preset: .sharp,
            link: .wifi
        )
        XCTAssertLessThan(wifi, usb)
        XCTAssertLessThanOrEqual(wifi, 20_000_000)
        // 29_491_200 * 0.75 = 22_118_400 → ceil 20M
        XCTAssertEqual(wifi, 20_000_000)
    }

    func test_dataRateLimitsBytesPerSecond() {
        XCTAssertEqual(
            BitratePlan.dataRateLimitBytesPerSecond(averageBps: 10_000_000),
            1_250_000
        )
    }

    func test_hevcUsesLowerBppThanAvc() {
        let avc = BitratePlan.targetBps(
            pixelWidth: 1920,
            pixelHeight: 1080,
            fps: 60,
            preset: .sharp,
            link: .usb,
            codec: .avc
        )
        let hevc = BitratePlan.targetBps(
            pixelWidth: 1920,
            pixelHeight: 1080,
            fps: 60,
            preset: .sharp,
            link: .usb,
            codec: .hevc
        )
        XCTAssertLessThan(hevc, avc)
        XCTAssertGreaterThanOrEqual(hevc, LinkKind.usb.absoluteFloorBps)
    }

    func test_qualityPresetDefaultsAndPersistence() {
        XCTAssertEqual(QualityPreset.default, .balanced)
        XCTAssertEqual(QualityPreset.sharp.bpp, 0.12, accuracy: 0.0001)
        XCTAssertEqual(QualityPreset.energy.longEdgeCap, 1920)
        XCTAssertEqual(QualityPreset.sharp.longEdgeCap, 3840)
        XCTAssertEqual(QualityPreset.energy.fps, 30)
        XCTAssertEqual(QualityPreset.energy.menuTitle, "Energy")
        XCTAssertEqual(QualityPreset.balanced.menuTitle, "Balanced")
        XCTAssertEqual(QualityPreset.sharp.menuTitle, "Sharp")
        XCTAssertEqual(QualityPreset.balanced.fps, 60)
        XCTAssertEqual(QualityPreset.balanced.bpp, 0.09, accuracy: 0.0001)
        let defaults = UserDefaults(suiteName: "BitratePlanTests.\(UUID().uuidString)")!
        XCTAssertEqual(QualityPreset.load(from: defaults), .balanced)
        QualityPreset.sharp.persist(to: defaults)
        XCTAssertEqual(QualityPreset.load(from: defaults), .sharp)
        defaults.set("bogus", forKey: QualityPreset.userDefaultsKey)
        XCTAssertEqual(QualityPreset.load(from: defaults), .balanced)
    }

    func test_linkKindFromDeviceTransport() {
        XCTAssertEqual(LinkKind(.usbCable), .usb)
        XCTAssertEqual(LinkKind(.wifi), .wifi)
    }
}
