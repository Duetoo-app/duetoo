import XCTest
@testable import DuetooCore

final class AbrControllerTests: XCTestCase {
    func test_stepDownTwentyPercent_respectsFloor() {
        var abr = AbrController(
            targetBps: 20_000_000,
            floorBps: 5_000_000,
            ceilBps: 20_000_000
        )
        abr.stepDown(nowNs: 1_000)
        XCTAssertEqual(abr.currentBps, 16_000_000)
        for _ in 0..<20 {
            abr.stepDown(nowNs: 2_000)
        }
        XCTAssertEqual(abr.currentBps, 5_000_000)
    }

    func test_stepUpTenPercent_afterHealthyInterval() {
        var abr = AbrController(
            targetBps: 10_000_000,
            floorBps: 5_000_000,
            ceilBps: 20_000_000
        )
        abr.stepDown(nowNs: 0)
        XCTAssertEqual(abr.currentBps, 8_000_000)
        abr.onHealthy(nowNs: 1)
        abr.onHealthy(nowNs: AbrController.recoverIntervalNs)
        // First healthy sets since; second after interval steps up.
        abr.onHealthy(nowNs: AbrController.recoverIntervalNs + 1)
        XCTAssertEqual(abr.currentBps, 8_800_000)
    }

    func test_makeUsesBitratePlanTarget() {
        let abr = AbrController.make(
            pixelWidth: 1920,
            pixelHeight: 1080,
            fps: 60,
            preset: .balanced,
            link: .wifi
        )
        let expected = BitratePlan.targetBps(
            pixelWidth: 1920,
            pixelHeight: 1080,
            fps: 60,
            preset: .balanced,
            link: .wifi
        )
        XCTAssertEqual(abr.currentBps, expected)
        XCTAssertEqual(abr.floorBps, 5_000_000)
    }

    func test_markUnhealthyResetsRecoverTimer() {
        var abr = AbrController(
            targetBps: 10_000_000,
            floorBps: 5_000_000,
            ceilBps: 20_000_000
        )
        abr.stepDown(nowNs: 0)
        abr.onHealthy(nowNs: 1)
        abr.markUnhealthy()
        abr.onHealthy(nowNs: AbrController.recoverIntervalNs + 100)
        // After reset, one healthy call only arms the timer — no step yet.
        XCTAssertEqual(abr.currentBps, 8_000_000)
    }
}
