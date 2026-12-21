import XCTest
@testable import DuetooCore

final class DisplayPlanTests: XCTestCase {
    func testRetinaTabletBecomesHiDPIWithTheSamePixels() {
        let plan = DisplayPlan.matching(widthPx: 2560, heightPx: 1600)
        XCTAssertEqual(plan.logicalWidth, 1280)
        XCTAssertEqual(plan.logicalHeight, 800)
        XCTAssertEqual(plan.scale, 2)
        XCTAssertEqual(plan.pixelWidth, 2560)
        XCTAssertEqual(plan.pixelHeight, 1600)
    }

    func testPortraitPixelsAreTurnedLandscape() {
        let plan = DisplayPlan.matching(widthPx: 1600, heightPx: 2560)
        XCTAssertEqual(plan, DisplayPlan.matching(widthPx: 2560, heightPx: 1600))
    }

    func testSubRetinaPanelStaysOneToOne() {
        let plan = DisplayPlan.matching(widthPx: 1920, heightPx: 1080)
        XCTAssertEqual(plan.logicalWidth, 1920)
        XCTAssertEqual(plan.logicalHeight, 1080)
        XCTAssertEqual(plan.scale, 1)
    }

    func testMissingSizeFallsBackToHiDPI() {
        let plan = DisplayPlan.matching(widthPx: 0, heightPx: 0)
        XCTAssertEqual(plan, .fallback)
        XCTAssertEqual(plan.pixelWidth, 2560)
        XCTAssertEqual(plan.pixelHeight, 1600)
    }

    func testHugePanelKeepsAspectUnderThePixelCap() {
        let plan = DisplayPlan.matching(widthPx: 4000, heightPx: 2000)
        XCTAssertEqual(plan.pixelWidth, 2560)
        XCTAssertEqual(plan.pixelHeight, 1280)
        XCTAssertEqual(plan.scale, 2)
    }

    func test_sharpMatePadNotForcedTo2560() {
        let plan = DisplayPlan.matching(
            widthPx: 2800,
            heightPx: 1752,
            preset: .sharp
        )
        XCTAssertEqual(plan.pixelWidth, 2800)
        XCTAssertEqual(plan.pixelHeight, 1752)
        XCTAssertEqual(plan.scale, 2)
        XCTAssertEqual(plan.logicalWidth, 1400)
        XCTAssertEqual(plan.logicalHeight, 876)
    }

    func test_balancedStillCapsAt2560() {
        let plan = DisplayPlan.matching(
            widthPx: 2800,
            heightPx: 1752,
            preset: .balanced
        )
        XCTAssertEqual(plan.pixelWidth, 2560)
        // 1752 * 2560 / 2800 = 1601.828 → even = 1600
        XCTAssertEqual(plan.pixelHeight, 1600)
    }

    func test_energyCapsAt1920() {
        let plan = DisplayPlan.matching(
            widthPx: 2560,
            heightPx: 1600,
            preset: .energy
        )
        XCTAssertEqual(plan.pixelWidth, 1920)
        XCTAssertEqual(plan.pixelHeight, 1200)
        XCTAssertEqual(plan.scale, 1)
    }

    func test_sharpCapsAt3840() {
        let plan = DisplayPlan.matching(
            widthPx: 5000,
            heightPx: 3000,
            preset: .sharp
        )
        XCTAssertEqual(plan.pixelWidth, 3840)
        XCTAssertEqual(plan.pixelHeight, 2304)
    }

    func test_hidpiFromDensityDpi() {
        let plan = DisplayPlan.matching(
            widthPx: 1080,
            heightPx: 1920,
            preset: .balanced,
            densityDpi: 400
        )
        // long edge 1920 < 2000 but dpi ≥ 280 → scale 2
        XCTAssertEqual(plan.scale, 2)
        XCTAssertEqual(plan.pixelWidth, 1920)
        XCTAssertEqual(plan.pixelHeight, 1080)
    }
}
