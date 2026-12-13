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
                .init(key: "primary-mirror", x: 1512, y: 0),
                .init(key: "extend-a", x: 1512 + 1150, y: 0),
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
        XCTAssertEqual(origins[0].x, 1512)
        XCTAssertEqual(origins[1].x, 1512 + 1000)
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
}
