import XCTest
@testable import DuetooCore

final class StreamLifecycleTests: XCTestCase {
    func test_lastReadyReceiverClosed_whileStreaming_stopsCaptureAndRemovesDisplay() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        _ = lifecycle.handle(.receiverReady("r1"))

        let effects = lifecycle.handle(.receiverClosed("r1"))

        XCTAssertTrue(effects.contains(.stopCapture))
        XCTAssertTrue(effects.contains(.removeVirtualDisplay))
        XCTAssertTrue(effects.contains(.keepListening))
    }

    func test_oneOfTwoReceiversClosed_keepsStreaming() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        _ = lifecycle.handle(.receiverReady("r1"))
        _ = lifecycle.handle(.receiverReady("r2"))

        let effects = lifecycle.handle(.receiverClosed("r1"))

        XCTAssertTrue(effects.isEmpty)
        let later = lifecycle.handle(.receiverClosed("r2"))
        XCTAssertTrue(later.contains(.stopCapture))
        XCTAssertTrue(later.contains(.removeVirtualDisplay))
    }

    func test_receiverTimedOut_whileStreaming_stopsCaptureAndRemovesDisplay() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        _ = lifecycle.handle(.receiverReady("r1"))

        let effects = lifecycle.handle(.receiverTimedOut("r1"))

        XCTAssertTrue(effects.contains(.stopCapture))
        XCTAssertTrue(effects.contains(.removeVirtualDisplay))
        XCTAssertTrue(effects.contains(.keepListening))
    }

    func test_unreadyConnectionClosed_doesNotStopStreaming() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        // Socket never completed HELLO — never marked ready.
        let effects = lifecycle.handle(.receiverClosed("unready"))

        XCTAssertTrue(effects.isEmpty)
    }

    func test_receiverClosed_whileNotStreaming_isNoOp() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.receiverReady("r1"))

        let effects = lifecycle.handle(.receiverClosed("r1"))

        XCTAssertTrue(effects.isEmpty)
    }

    func test_hostTerminating_whileStreaming_tearsDownSynchronouslyThenAllowsExit() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        _ = lifecycle.handle(.receiverReady("r1"))

        let effects = lifecycle.handle(.hostTerminating)

        XCTAssertEqual(
            effects,
            [
                .stopCapture,
                .removeVirtualDisplay,
                .closeReceiverSockets,
                .allowExit
            ]
        )
        XCTAssertFalse(effects.contains(.keepListening))
    }

    func test_hostTerminating_whileIdle_allowsExitWithoutEffects() {
        var lifecycle = StreamLifecycle()

        let effects = lifecycle.handle(.hostTerminating)

        XCTAssertEqual(effects, [.allowExit])
    }

    func test_teardown_isIdempotent() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        _ = lifecycle.handle(.receiverReady("r1"))

        let first = lifecycle.handle(.stopRequested)
        XCTAssertTrue(first.contains(.stopCapture))
        XCTAssertTrue(first.contains(.removeVirtualDisplay))
        XCTAssertTrue(first.contains(.closeReceiverSockets))
        XCTAssertTrue(first.contains(.keepListening))

        let second = lifecycle.handle(.stopRequested)
        XCTAssertTrue(second.isEmpty)

        let third = lifecycle.handle(.hostTerminating)
        XCTAssertEqual(third, [.allowExit])
    }

    func test_afterAutoStop_listenerKeepsRunning_andMenuStartWorksAgain() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        _ = lifecycle.handle(.receiverReady("r1"))

        let autoStop = lifecycle.handle(.receiverClosed("r1"))
        XCTAssertTrue(autoStop.contains(.keepListening))
        XCTAssertTrue(autoStop.contains(.stopCapture))

        let restart = lifecycle.handle(.startRequested)
        XCTAssertTrue(restart.isEmpty)

        _ = lifecycle.handle(.receiverReady("r2"))
        let again = lifecycle.handle(.receiverClosed("r2"))
        XCTAssertTrue(again.contains(.stopCapture))
        XCTAssertTrue(again.contains(.keepListening))
    }
}
