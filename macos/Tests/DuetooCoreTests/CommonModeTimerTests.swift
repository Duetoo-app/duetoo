import XCTest
@testable import DuetooCore

final class CommonModeTimerTests: XCTestCase {
    func test_requiredModesIncludeCommon() {
        XCTAssertTrue(
            CommonModeTimer.requiredModes.contains(.common),
            "Pairing refresh timers must run in .common so NSMenu tracking does not freeze them"
        )
        XCTAssertFalse(
            CommonModeTimer.requiredModes.contains(.default),
            "Do not rely on .default alone — it pauses during menu event tracking"
        )
    }

    func test_scheduleRepeatingAddsTimerToCommonMode() {
        let loop = RunLoop.current
        let timer = CommonModeTimer.scheduleRepeating(
            every: 60,
            on: loop
        ) { _ in }
        defer { timer.invalidate() }

        let common = CFRunLoopMode(RunLoop.Mode.common.rawValue as CFString)
        XCTAssertTrue(
            CFRunLoopContainsTimer(loop.getCFRunLoop(), timer, common),
            "Timer must be registered for RunLoop.Mode.common"
        )
    }
}
