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
        // Dirty-refresh must stay tiny so Extend capture does not show a
        // colored square (Mostafa MatePad bug / Bean-style probe leftover).
        XCTAssertEqual(frame.x, 4582)
        XCTAssertEqual(frame.y, 0)
        XCTAssertLessThanOrEqual(frame.width, 2)
        XCTAssertLessThanOrEqual(frame.height, 2)
    }

    func test_placementStartX_escalatesPastFailedLanding() {
        // Live log: requested 3432, macOS parked Extend at 1512 (on HDMI).
        // Retry must move past the failed landing, not repeat the same X.
        let first = DisplayArrangementPolicy.placementStartX(
            sessionAnchorMaxX: 3432,
            livePhysicalMaxX: 3432,
            attempt: 0
        )
        XCTAssertEqual(first, 3432)
        let retry = DisplayArrangementPolicy.placementStartX(
            sessionAnchorMaxX: 3432,
            livePhysicalMaxX: 3432,
            attempt: 1,
            lastFailedOriginX: 1512
        )
        XCTAssertGreaterThan(retry, 1512 + 1228)
        XCTAssertGreaterThanOrEqual(retry, 3432)
    }

    func test_releaseSibling_remainingPanelMustStayPastPhysical() {
        // Mostafa scramble: phone Mirror removed → Extend final=(1512,0)
        // while HDMI+builtin still occupy 0..<3432.
        let hdmi = DisplayArrangementPolicy.Rect(
            x: 0, y: 0, width: 1920, height: 1080
        )
        let builtin = DisplayArrangementPolicy.Rect(
            x: 1920, y: 98, width: 1512, height: 982
        )
        let scrambled = DisplayArrangementPolicy.Rect(
            x: 1512, y: 0, width: 1228, height: 800
        )
        let sessionAnchor = 3432
        XCTAssertFalse(
            DisplayArrangementPolicy.isAcceptableVirtualPlacement(
                panel: scrambled,
                sessionPhysicalAnchorMaxX: sessionAnchor,
                physical: [hdmi, builtin]
            ),
            "post-release Extend at 1512 overlaps HDMI — scramble"
        )
        let recovered = DisplayArrangementPolicy.Rect(
            x: 3432, y: 0, width: 1228, height: 800
        )
        XCTAssertTrue(
            DisplayArrangementPolicy.isAcceptableVirtualPlacement(
                panel: recovered,
                sessionPhysicalAnchorMaxX: sessionAnchor,
                physical: [hdmi, builtin]
            )
        )
    }

    func test_mirrorSource_mustNotBeIndependentExtendedDesktop() {
        // Spec 016 Mirror captures main; virtual must HW-mirror onto main so
        // the cursor cannot leave the built-in into an unseen region.
        XCTAssertEqual(
            DisplayArrangementPolicy.placement(forSourceKey: "primary-mirror"),
            .hardwareMirrorOfMain
        )
        XCTAssertEqual(
            DisplayArrangementPolicy.placement(
                forSourceKey: "mirror-aabbcc"
            ),
            .hardwareMirrorOfMain
        )
        XCTAssertEqual(
            DisplayArrangementPolicy.placement(
                forSourceKey: "extend-aabbcc"
            ),
            .independentExtend
        )
        let mainRect = DisplayArrangementPolicy.Rect(
            x: 0, y: 0, width: 1512, height: 982
        )
        XCTAssertTrue(
            DisplayArrangementPolicy.isAcceptableMirrorAttachment(
                mirrorsDisplayID: 1,
                mainDisplayID: 1,
                panelBounds: mainRect,
                mainBounds: mainRect
            )
        )
        XCTAssertFalse(
            DisplayArrangementPolicy.isAcceptableMirrorAttachment(
                mirrorsDisplayID: 0,
                mainDisplayID: 1,
                panelBounds: mainRect,
                mainBounds: mainRect
            )
        )
        XCTAssertTrue(
            DisplayArrangementPolicy.mirrorPanelIsCursorTrap(
                placement: .hardwareMirrorOfMain,
                isHardwareMirrored: false,
                originX: 3432,
                sessionPhysicalAnchorMaxX: 3432
            ),
            "independent Mirror past physical = cursor trap"
        )
        XCTAssertFalse(
            DisplayArrangementPolicy.mirrorPanelIsCursorTrap(
                placement: .hardwareMirrorOfMain,
                isHardwareMirrored: true,
                originX: 0,
                sessionPhysicalAnchorMaxX: 3432
            )
        )
    }

    /// Mostafa / HDMI-as-main: mirror member inactive is OK when
    /// CGDisplayMirrorsDisplay(panel) == main and bounds match main.
    func test_mirrorAttachment_externalMain_requiresMasterMatch() {
        let mainID: UInt32 = 3
        let mainRect = DisplayArrangementPolicy.Rect(
            x: 0, y: 0, width: 1920, height: 1080
        )
        let builtin = DisplayArrangementPolicy.Rect(
            x: 1920, y: 98, width: 1512, height: 982
        )
        XCTAssertEqual(builtin.x, 1920)
        XCTAssertTrue(
            DisplayArrangementPolicy.isAcceptableMirrorAttachment(
                mirrorsDisplayID: mainID,
                mainDisplayID: mainID,
                panelBounds: mainRect,
                mainBounds: mainRect
            ),
            "HW mirror of external main with matching bounds passes"
        )
        XCTAssertFalse(
            DisplayArrangementPolicy.isAcceptableMirrorAttachment(
                mirrorsDisplayID: 1,
                mainDisplayID: mainID,
                panelBounds: mainRect,
                mainBounds: mainRect
            ),
            "mirroring builtin while main is external must fail"
        )
        XCTAssertFalse(
            DisplayArrangementPolicy.isAcceptableMirrorAttachment(
                mirrorsDisplayID: mainID,
                mainDisplayID: mainID,
                panelBounds: DisplayArrangementPolicy.Rect(
                    x: 3432, y: 0, width: 1920, height: 1080
                ),
                mainBounds: mainRect
            ),
            "same main id but wrong origin is not attached"
        )
    }

    func test_mirrorAttachment_builtinMain_requiresMasterMatch() {
        let mainID: UInt32 = 1
        let mainRect = DisplayArrangementPolicy.Rect(
            x: 0, y: 0, width: 1512, height: 982
        )
        XCTAssertTrue(
            DisplayArrangementPolicy.isAcceptableMirrorAttachment(
                mirrorsDisplayID: mainID,
                mainDisplayID: mainID,
                panelBounds: mainRect,
                mainBounds: mainRect
            )
        )
        XCTAssertFalse(
            DisplayArrangementPolicy.isAcceptableMirrorAttachment(
                mirrorsDisplayID: 0,
                mainDisplayID: mainID,
                panelBounds: mainRect,
                mainBounds: mainRect
            ),
            "not mirroring anyone (0) fails"
        )
    }

    func test_mirrorAttachment_allowsSmallBoundsTolerance() {
        let mainID: UInt32 = 3
        let main = DisplayArrangementPolicy.Rect(
            x: 0, y: 0, width: 1920, height: 1080
        )
        let near = DisplayArrangementPolicy.Rect(
            x: 1, y: -1, width: 1920, height: 1080
        )
        let far = DisplayArrangementPolicy.Rect(
            x: 8, y: 0, width: 1920, height: 1080
        )
        XCTAssertTrue(
            DisplayArrangementPolicy.isAcceptableMirrorAttachment(
                mirrorsDisplayID: mainID,
                mainDisplayID: mainID,
                panelBounds: near,
                mainBounds: main
            )
        )
        XCTAssertFalse(
            DisplayArrangementPolicy.isAcceptableMirrorAttachment(
                mirrorsDisplayID: mainID,
                mainDisplayID: mainID,
                panelBounds: far,
                mainBounds: main
            )
        )
        let diag = DisplayArrangementPolicy.mirrorAttachmentDiagnostic(
            mirrorsDisplayID: mainID,
            mainDisplayID: mainID,
            panelBounds: far,
            mainBounds: main
        )
        XCTAssertTrue(diag.contains("mirrors=\(mainID)"))
        XCTAssertTrue(diag.contains("main=\(mainID)"))
        XCTAssertTrue(diag.contains("panelBounds="))
        XCTAssertTrue(diag.contains("mainBounds="))
    }

    func test_physicalPinsPreserved_detectsBuiltinShoveAndMissingHDMI() {
        let pins = [
            DisplayIdentityPolicy.PhysicalPin(
                vendorID: 0x410C,
                productID: 0xC330,
                serial: 3066,
                originX: 0,
                originY: 0,
                widthPoints: 1920,
                heightPoints: 1080,
                isBuiltin: false
            ),
            DisplayIdentityPolicy.PhysicalPin(
                vendorID: 0x0610,
                productID: 0xA059,
                serial: 4_251_086_178,
                originX: 1920,
                originY: 98,
                widthPoints: 1512,
                heightPoints: 982,
                isBuiltin: true
            ),
        ]
        // After failed arrange (live log): HDMI missing, builtin@0 as main.
        let scrambled = [
            DisplayIdentityPolicy.Snapshot(
                id: 1,
                isMain: true,
                isBuiltin: true,
                vendorID: 0x0610,
                productID: 0xA059,
                serial: 4_251_086_178,
                originX: 0,
                originY: 0,
                widthPoints: 1512,
                heightPoints: 982
            )
        ]
        XCTAssertFalse(
            DisplayArrangementPolicy.physicalPinsPreserved(
                pins: pins,
                live: scrambled
            )
        )
        let healthy = [
            DisplayIdentityPolicy.Snapshot(
                id: 3,
                isMain: true,
                isBuiltin: false,
                vendorID: 0x410C,
                productID: 0xC330,
                serial: 3066,
                originX: 0,
                originY: 0,
                widthPoints: 1920,
                heightPoints: 1080
            ),
            DisplayIdentityPolicy.Snapshot(
                id: 1,
                isMain: false,
                isBuiltin: true,
                vendorID: 0x0610,
                productID: 0xA059,
                serial: 4_251_086_178,
                originX: 1920,
                originY: 98,
                widthPoints: 1512,
                heightPoints: 982
            ),
        ]
        XCTAssertTrue(
            DisplayArrangementPolicy.physicalPinsPreserved(
                pins: pins,
                live: healthy
            )
        )
    }
}
