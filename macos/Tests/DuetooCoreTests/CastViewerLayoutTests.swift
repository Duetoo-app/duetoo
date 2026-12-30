import XCTest
@testable import DuetooCore

/// T-24-14
final class CastViewerLayoutTests: XCTestCase {
    func test_initialFitAndBackingScale() {
        let screen = CastViewerLayout.Screen(
            visible: .init(x: 0, y: 0, width: 1440, height: 900),
            backingScale: 2
        )
        let frame = CastViewerLayout.initialFrame(
            streamWidth: 1080,
            streamHeight: 2400,
            screen: screen
        )
        XCTAssertLessThanOrEqual(frame.width, screen.visible.width * 0.85)
        XCTAssertLessThanOrEqual(frame.height, screen.visible.height * 0.85)
        XCTAssertLessThanOrEqual(frame.width, 1080 / 2)
        XCTAssertGreaterThanOrEqual(
            min(frame.width, frame.height),
            CastViewerLayout.minimumShortEdge - 0.1
        )
    }

    func test_rotationKeepsCenterAndLongEdge() {
        let current = CastViewerLayout.Rect(
            x: 100, y: 100, width: 400, height: 800
        )
        let visible = CastViewerLayout.Rect(
            x: 0, y: 0, width: 1440, height: 900
        )
        let next = CastViewerLayout.resizeKeepingLongEdge(
            current: current,
            streamWidth: 2400,
            streamHeight: 1080,
            visible: visible
        )
        XCTAssertEqual(next.height, current.height, accuracy: 0.01)
        XCTAssertEqual(next.centerY, current.centerY, accuracy: 1.0)
    }

    func test_actualPixels() {
        let size = CastViewerLayout.actualPixelsSize(
            streamWidth: 1080,
            streamHeight: 2400,
            backingScale: 2
        )
        XCTAssertEqual(size.width, 540)
        XCTAssertEqual(size.height, 1200)
    }

    func test_constrainWindowSizePreservesViewportAspectAndFixedChrome() {
        let chromeW = 36.0
        let chromeH = 84.0
        let constrained = CastViewerLayout.constrainWindowSize(
            proposed: (width: 536, height: 900),
            chrome: (width: chromeW, height: chromeH),
            streamWidth: 1080,
            streamHeight: 2400
        )
        let videoW = constrained.width - chromeW
        let videoH = constrained.height - chromeH
        XCTAssertEqual(videoW / videoH, 1080.0 / 2400.0, accuracy: 0.001)
    }
}
