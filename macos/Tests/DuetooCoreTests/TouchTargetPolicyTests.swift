import XCTest
@testable import DuetooCore

final class TouchTargetPolicyTests: XCTestCase {
    func test_boundDeviceInjectsOnItsDisplay() {
        XCTAssertEqual(
            TouchTargetPolicy.decide(deviceId: Data([1]), boundDisplayID: 42),
            .inject(displayID: 42)
        )
    }

    func test_unboundOrNilDeviceDropsInput() {
        XCTAssertEqual(
            TouchTargetPolicy.decide(deviceId: Data([1]), boundDisplayID: nil),
            .drop
        )
        XCTAssertEqual(
            TouchTargetPolicy.decide(deviceId: nil, boundDisplayID: 42),
            .drop
        )
        XCTAssertEqual(
            TouchTargetPolicy.decide(deviceId: nil, boundDisplayID: nil),
            .drop
        )
    }
}
