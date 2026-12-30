import XCTest
@testable import DuetooCore

final class ClipboardPollingPolicyTests: XCTestCase {
    func test_timerOnlyWhenDeviceQualifies() {
        XCTAssertFalse(
            ClipboardPollingPolicy.shouldRunTimer(
                paused: false,
                devices: [(.off, true, false)]
            )
        )
        XCTAssertFalse(
            ClipboardPollingPolicy.shouldRunTimer(
                paused: false,
                devices: [(.macToDevice, false, false)]
            )
        )
        XCTAssertTrue(
            ClipboardPollingPolicy.shouldRunTimer(
                paused: false,
                devices: [(.macToDevice, true, false)]
            )
        )
        XCTAssertFalse(
            ClipboardPollingPolicy.shouldRunTimer(
                paused: true,
                devices: [(.macToDevice, true, false)]
            )
        )
        XCTAssertFalse(
            ClipboardPollingPolicy.shouldRunTimer(
                paused: false,
                devices: [(.macToDevice, true, true)]
            )
        )
    }

    func test_changeCountGateAndTypesBeforeString() {
        XCTAssertFalse(
            ClipboardPollingPolicy.shouldReadContents(
                previousChangeCount: 3,
                currentChangeCount: 3
            )
        )
        XCTAssertTrue(
            ClipboardPollingPolicy.shouldReadContents(
                previousChangeCount: 3,
                currentChangeCount: 4
            )
        )
        XCTAssertFalse(
            ClipboardPollingPolicy.shouldReadString(afterTypePrecheck: .sensitive)
        )
        XCTAssertTrue(
            ClipboardPollingPolicy.shouldReadString(afterTypePrecheck: nil)
        )
    }
}
