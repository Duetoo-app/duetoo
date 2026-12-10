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
}
