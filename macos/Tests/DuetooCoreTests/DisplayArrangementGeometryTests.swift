import XCTest
@testable import DuetooCore

final class DisplayArrangementGeometryTests: XCTestCase {
    private let builtIn = DisplayArrangementGeometry.Anchor(
        id: 1,
        rect: .init(x: 0, y: 0, width: 1512, height: 982)
    )
    private let hdmi = DisplayArrangementGeometry.Anchor(
        id: 2,
        rect: .init(x: 1512, y: 0, width: 1920, height: 1080)
    )
    private let tabletSize = DisplayArrangementGeometry.Size(width: 1150, height: 760)

    func testTransformRoundTripAndEmptyFallback() {
        let empty = DisplayArrangementGeometry.makeTransform(
            for: [],
            canvasSize: .init(width: 800, height: 240)
        )
        XCTAssertEqual(empty.scale, 1)
        XCTAssertEqual(empty.offsetX, 400)
        XCTAssertEqual(empty.offsetY, 120)

        let transform = DisplayArrangementGeometry.makeTransform(
            for: [builtIn.rect, hdmi.rect],
            canvasSize: .init(width: 800, height: 240),
            padding: 20
        )
        let canvasBuiltIn = transform.toCanvas(builtIn.rect)
        let back = transform.toRealOrigin(canvasX: canvasBuiltIn.x, canvasY: canvasBuiltIn.y)
        XCTAssertEqual(back.x, 0, accuracy: 0.01)
        XCTAssertEqual(back.y, 0, accuracy: 0.01)
    }

    func testSnapAllFourEdgesAroundBuiltIn() {
        // Right
        let right = DisplayArrangementGeometry.snap(
            movingSize: tabletSize,
            targetOrigin: .init(x: 1700, y: 100),
            anchors: [builtIn]
        )
        XCTAssertEqual(right?.edge, .right)
        XCTAssertEqual(right?.originX, 1512)
        XCTAssertEqual(right?.anchorId, 1)

        // Left
        let left = DisplayArrangementGeometry.snap(
            movingSize: tabletSize,
            targetOrigin: .init(x: -1300, y: 80),
            anchors: [builtIn]
        )
        XCTAssertEqual(left?.edge, .left)
        XCTAssertEqual(left?.originX, -1150)

        // Top
        let top = DisplayArrangementGeometry.snap(
            movingSize: tabletSize,
            targetOrigin: .init(x: 150, y: -900),
            anchors: [builtIn]
        )
        XCTAssertEqual(top?.edge, .top)
        XCTAssertEqual(top?.originY, -760)

        // Bottom
        let bottom = DisplayArrangementGeometry.snap(
            movingSize: tabletSize,
            targetOrigin: .init(x: 150, y: 1100),
            anchors: [builtIn]
        )
        XCTAssertEqual(bottom?.edge, .bottom)
        XCTAssertEqual(bottom?.originY, 982)
    }

    func testSnapAvoidsOverlapWithAdjacentExternalMonitor() {
        // Dropping between built-in and HDMI would overlap HDMI; snap must pick a valid edge.
        let result = DisplayArrangementGeometry.snap(
            movingSize: tabletSize,
            targetOrigin: .init(x: 1512, y: 0),
            anchors: [builtIn, hdmi]
        )
        XCTAssertNotNil(result)
        let placed = DisplayArrangementGeometry.Rect(
            x: Double(result!.originX),
            y: Double(result!.originY),
            width: tabletSize.width,
            height: tabletSize.height
        )
        XCTAssertFalse(placed.overlaps(builtIn.rect))
        XCTAssertFalse(placed.overlaps(hdmi.rect))
    }

    func testSnapReturnsNilWithoutAnchors() {
        XCTAssertNil(
            DisplayArrangementGeometry.snap(
                movingSize: tabletSize,
                targetOrigin: .init(x: 0, y: 0),
                anchors: []
            )
        )
    }

    func testSavedPlacementRoundTripAndRestore() {
        let snapped = DisplayArrangementGeometry.snap(
            movingSize: tabletSize,
            targetOrigin: .init(x: 1512, y: 120),
            anchors: [builtIn]
        )!
        let saved = DisplayArrangementGeometry.makeSavedPlacement(
            snapped: snapped,
            anchors: [builtIn]
        )
        XCTAssertEqual(saved?.edge, .right)
        XCTAssertEqual(saved?.anchorDisplayId, 1)
        XCTAssertEqual(saved?.offsetAlongEdge, 120)

        let restored = DisplayArrangementGeometry.preferredOrigin(
            for: saved!,
            movingSize: tabletSize,
            anchors: [builtIn]
        )
        XCTAssertEqual(restored?.x, 1512)
        XCTAssertEqual(restored?.y, 120)

        // Unknown anchor falls back cleanly to first anchor
        let fallback = DisplayArrangementGeometry.SavedPlacement(
            edge: .bottom,
            anchorDisplayId: 999,
            offsetAlongEdge: 50
        )
        let fallbackOrigin = DisplayArrangementGeometry.preferredOrigin(
            for: fallback,
            movingSize: tabletSize,
            anchors: [builtIn]
        )
        XCTAssertEqual(fallbackOrigin?.y, 982)
        XCTAssertEqual(fallbackOrigin?.x, 50)
    }
}
