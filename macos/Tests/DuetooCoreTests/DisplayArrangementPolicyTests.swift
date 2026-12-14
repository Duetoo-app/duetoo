import XCTest
@testable import DuetooCore

final class DisplayArrangementPolicyTests: XCTestCase {
    func test_origins_placePanelsToTheRightOfBuiltIn() {
        let panels = [
            DisplayArrangementPolicy.PanelSize(
                key: "primary-mirror",
                logicalWidth: 1150,
                logicalHeight: 516
            ),
            DisplayArrangementPolicy.PanelSize(
                key: "extend-a",
                logicalWidth: 1228,
                logicalHeight: 800
            ),
        ]
        let origins = DisplayArrangementPolicy.origins(
            builtInWidthPoints: 1512,
            panels: panels
        )
        XCTAssertEqual(
            origins,
            [
                .init(key: "primary-mirror", x: Int32(1512), y: 0),
                .init(key: "extend-a", x: Int32(1512 + 1150), y: 0),
            ]
        )
    }

    func test_origins_orderPrimaryBeforeExtendEvenIfInputReversed() {
        let panels = [
            DisplayArrangementPolicy.PanelSize(
                key: "extend-z",
                logicalWidth: 800,
                logicalHeight: 600
            ),
            DisplayArrangementPolicy.PanelSize(
                key: "primary-mirror",
                logicalWidth: 1000,
                logicalHeight: 500
            ),
        ]
        let origins = DisplayArrangementPolicy.origins(
            builtInWidthPoints: 1512,
            panels: panels
        )
        XCTAssertEqual(origins.map(\.key), ["primary-mirror", "extend-z"])
        XCTAssertEqual(origins[0].x, Int32(1512))
        XCTAssertEqual(origins[1].x, Int32(1512 + 1000))
    }

    func test_originsAreToTheRight() {
        XCTAssertTrue(
            DisplayArrangementPolicy.originsAreToTheRight(
                builtInWidthPoints: 1512,
                panelOriginXs: [1512, 2662]
            )
        )
        XCTAssertFalse(
            DisplayArrangementPolicy.originsAreToTheRight(
                builtInWidthPoints: 1512,
                panelOriginXs: [-1228, 1512]
            )
        )
    }

    func test_independentPanelRequiresActiveAndNotHWMirror() {
        XCTAssertTrue(
            DisplayArrangementPolicy.isIndependentPanel(
                isActive: true,
                isHardwareMirrored: false
            )
        )
        XCTAssertFalse(
            DisplayArrangementPolicy.isIndependentPanel(
                isActive: false,
                isHardwareMirrored: true
            )
        )
        XCTAssertFalse(
            DisplayArrangementPolicy.isIndependentPanel(
                isActive: true,
                isHardwareMirrored: true
            )
        )
        XCTAssertFalse(
            DisplayArrangementPolicy.isIndependentPanel(
                isActive: false,
                isHardwareMirrored: false
            )
        )
    }

    func test_origins_usePhysicalAnchorPastHDMIAndBuiltin() {
        let panels = [
            DisplayArrangementPolicy.PanelSize(
                key: "extend-a",
                logicalWidth: 1228,
                logicalHeight: 800
            )
        ]
        let origins = DisplayArrangementPolicy.origins(
            anchorMaxX: 3148 + 1512,
            panels: panels
        )
        XCTAssertEqual(origins.first?.x, Int32(3148 + 1512))
        XCTAssertTrue(
            DisplayArrangementPolicy.originsAreToTheRight(
                anchorMaxX: 3148 + 1512,
                panelOriginXs: [3148 + 1512]
            )
        )
        XCTAssertFalse(
            DisplayArrangementPolicy.originsAreToTheRight(
                anchorMaxX: 3148 + 1512,
                panelOriginXs: [1920]
            )
        )
    }

    func test_wellPlacedAmongPhysical_rejectsOverlapWithHDMI() {
        let hdmi = DisplayArrangementPolicy.Rect(
            x: 0, y: 0, width: 1920, height: 1080
        )
        let builtin = DisplayArrangementPolicy.Rect(
            x: 1920, y: 98, width: 1512, height: 982
        )
        let overlapping = DisplayArrangementPolicy.Rect(
            x: 1800, y: 0, width: 1228, height: 800
        )
        let clear = DisplayArrangementPolicy.Rect(
            x: 3432, y: 0, width: 1228, height: 800
        )
        XCTAssertTrue(
            DisplayArrangementPolicy.rectsOverlap(overlapping, hdmi)
        )
        XCTAssertFalse(
            DisplayArrangementPolicy.isWellPlacedAmongPhysical(
                panel: overlapping,
                physical: [hdmi, builtin]
            )
        )
        XCTAssertTrue(
            DisplayArrangementPolicy.isWellPlacedAmongPhysical(
                panel: clear,
                physical: [hdmi, builtin]
            )
        )
    }

    func test_acceptablePlacement_rejectsGapBetweenHDMIAndBuiltin() {
        // After OS shove: HDMI | virtual-in-gap | builtin — overlap-only
        // would pass; session anchor still requires past original maxX.
        let hdmi = DisplayArrangementPolicy.Rect(
            x: 0, y: 0, width: 1920, height: 1080
        )
        let builtinShoved = DisplayArrangementPolicy.Rect(
            x: 3070, y: 98, width: 1512, height: 982
        )
        let gapVirtual = DisplayArrangementPolicy.Rect(
            x: 1920, y: 0, width: 1150, height: 516
        )
        let sessionAnchor = 3432 // HDMI+builtin before any Duetoo virtual
        XCTAssertTrue(
            DisplayArrangementPolicy.isWellPlacedAmongPhysical(
                panel: gapVirtual,
                physical: [hdmi, builtinShoved]
            ),
            "gap has no overlap — overlap-only is insufficient"
        )
        XCTAssertFalse(
            DisplayArrangementPolicy.isAcceptableVirtualPlacement(
                panel: gapVirtual,
                sessionPhysicalAnchorMaxX: sessionAnchor,
                physical: [hdmi, builtinShoved]
            )
        )
        // Must clear the shoved laptop too — 3432 overlaps builtin@3070.
        let stillOverlapsBuiltin = DisplayArrangementPolicy.Rect(
            x: 3432, y: 0, width: 1150, height: 516
        )
        XCTAssertFalse(
            DisplayArrangementPolicy.isAcceptableVirtualPlacement(
                panel: stillOverlapsBuiltin,
                sessionPhysicalAnchorMaxX: sessionAnchor,
                physical: [hdmi, builtinShoved]
            )
        )
        let pastLivePhysical = DisplayArrangementPolicy.Rect(
            x: 4582, y: 0, width: 1228, height: 800
        )
        XCTAssertTrue(
            DisplayArrangementPolicy.isAcceptableVirtualPlacement(
                panel: pastLivePhysical,
                sessionPhysicalAnchorMaxX: sessionAnchor,
                physical: [hdmi, builtinShoved]
            )
        )
    }

    func test_refreshWindowFrame_usesCocoaScreenFrame() {
        let screen = DisplayArrangementPolicy.Rect(
            x: 4582, y: 0, width: 1228, height: 800
        )
        let frame = DisplayArrangementPolicy.refreshWindowFrame(
            screenFrame: screen
        )
        XCTAssertEqual(frame.x, 4582 + 24)
        XCTAssertEqual(frame.y, 0 + 24)
        XCTAssertEqual(frame.width, 320)
        XCTAssertEqual(frame.height, 180)
    }
}
