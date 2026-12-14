import XCTest
@testable import DuetooCore

final class VirtualDisplayRefreshPolicyTests: XCTestCase {
    func test_tickIntervalIsThirtyHertz() {
        XCTAssertEqual(
            VirtualDisplayRefreshPolicy.tickIntervalSeconds,
            1.0 / 30.0,
            accuracy: 0.0001
        )
    }

    func test_isCaptureStarved() {
        XCTAssertFalse(
            VirtualDisplayRefreshPolicy.isCaptureStarved(
                secondsSinceLastImage: 0.5,
                threshold: 3.0
            )
        )
        XCTAssertTrue(
            VirtualDisplayRefreshPolicy.isCaptureStarved(
                secondsSinceLastImage: 3.0,
                threshold: 3.0
            )
        )
        XCTAssertTrue(
            VirtualDisplayRefreshPolicy.isCaptureStarved(
                secondsSinceLastImage: 4.0
            )
        )
    }

    func test_restartCooldown() {
        XCTAssertEqual(
            VirtualDisplayRefreshPolicy.restartCooldownSeconds,
            5.0,
            accuracy: 0.01
        )
    }

    func test_onlyExtendNeedsArtificialRefresh() {
        XCTAssertFalse(
            VirtualDisplayRefreshPolicy.needsArtificialRefresh(
                isPrimaryMirror: true
            )
        )
        XCTAssertTrue(
            VirtualDisplayRefreshPolicy.needsArtificialRefresh(
                isPrimaryMirror: false
            )
        )
        XCTAssertFalse(
            VirtualDisplayRefreshPolicy.needsArtificialRefresh(
                sourceIsMirror: true
            )
        )
        XCTAssertTrue(
            VirtualDisplayRefreshPolicy.needsArtificialRefresh(
                sourceIsMirror: false
            )
        )
    }
}
