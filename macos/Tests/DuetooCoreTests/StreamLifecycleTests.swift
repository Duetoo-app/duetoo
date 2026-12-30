import XCTest
@testable import DuetooCore

final class StreamLifecycleTests: XCTestCase {
    func test_lastReadyReceiverClosed_whileStreaming_stopsCaptureAndRemovesDisplay() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        _ = lifecycle.handle(.receiverReady("r1"))

        XCTAssertEqual(
            lifecycle.handle(.receiverClosed("r1")),
            [.stopCapture, .removeVirtualDisplay, .keepListening]
        )
    }

    func test_oneOfTwoReceiversClosed_keepsStreaming() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        _ = lifecycle.handle(.receiverReady("r1"))
        _ = lifecycle.handle(.receiverReady("r2"))

        XCTAssertEqual(lifecycle.handle(.receiverClosed("r1")), [])
        XCTAssertEqual(
            lifecycle.handle(.receiverClosed("r2")),
            [.stopCapture, .removeVirtualDisplay, .keepListening]
        )
    }

    /// Symptom 3: second/new session mid-stream needs an IDR so the joiner
    /// is not stuck on "waiting for the host to start streaming".
    func test_secondReceiverReadyWhileStreaming_requestsKeyframe() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        XCTAssertEqual(
            lifecycle.handle(.receiverReady("phone")),
            [.requestKeyframe]
        )
        XCTAssertEqual(
            lifecycle.handle(.receiverReady("matepad")),
            [.requestKeyframe]
        )
    }

    func test_receiverReadyBeforeStreaming_doesNotRequestKeyframe() {
        var lifecycle = StreamLifecycle()
        XCTAssertEqual(lifecycle.handle(.receiverReady("early")), [])
    }

    func test_receiverTimedOut_whileStreaming_stopsCaptureAndRemovesDisplay() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        _ = lifecycle.handle(.receiverReady("r1"))

        XCTAssertEqual(
            lifecycle.handle(.receiverTimedOut("r1")),
            [.stopCapture, .removeVirtualDisplay, .keepListening]
        )
    }

    func test_unreadyConnectionClosed_doesNotStopStreaming() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        // Socket never completed HELLO — never marked ready.
        XCTAssertEqual(lifecycle.handle(.receiverClosed("unready")), [])
    }

    func test_receiverClosed_whileNotStreaming_isNoOp() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.receiverReady("r1"))

        XCTAssertEqual(lifecycle.handle(.receiverClosed("r1")), [])
    }

    func test_receiverReady_beforeStartRequested_thenCloseDoesNotStop() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.receiverReady("r1"))
        XCTAssertEqual(lifecycle.handle(.receiverClosed("r1")), [])

        _ = lifecycle.handle(.receiverReady("r2"))
        _ = lifecycle.handle(.startRequested)
        XCTAssertEqual(
            lifecycle.handle(.receiverClosed("r2")),
            [.stopCapture, .removeVirtualDisplay, .keepListening]
        )
    }

    func test_hostTerminating_whileStreaming_tearsDownSynchronouslyThenAllowsExit() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        _ = lifecycle.handle(.receiverReady("r1"))

        XCTAssertEqual(
            lifecycle.handle(.hostTerminating),
            [
                .stopCapture,
                .removeVirtualDisplay,
                .closeReceiverSockets,
                .allowExit
            ]
        )
    }

    func test_hostTerminating_whileIdle_allowsExitWithoutEffects() {
        var lifecycle = StreamLifecycle()
        XCTAssertEqual(lifecycle.handle(.hostTerminating), [.allowExit])
    }

    func test_teardown_isIdempotent() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        _ = lifecycle.handle(.receiverReady("r1"))

        XCTAssertEqual(
            lifecycle.handle(.stopRequested),
            [
                .stopCapture,
                .removeVirtualDisplay,
                .closeReceiverSockets,
                .keepListening
            ]
        )
        XCTAssertEqual(lifecycle.handle(.stopRequested), [])
        XCTAssertEqual(lifecycle.handle(.hostTerminating), [.allowExit])
    }

    func test_afterAutoStop_listenerKeepsRunning_andMenuStartWorksAgain() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        _ = lifecycle.handle(.receiverReady("r1"))

        XCTAssertEqual(
            lifecycle.handle(.receiverClosed("r1")),
            [.stopCapture, .removeVirtualDisplay, .keepListening]
        )
        XCTAssertEqual(lifecycle.handle(.startRequested), [])

        _ = lifecycle.handle(.receiverReady("r2"))
        XCTAssertEqual(
            lifecycle.handle(.receiverClosed("r2")),
            [.stopCapture, .removeVirtualDisplay, .keepListening]
        )
    }
}
