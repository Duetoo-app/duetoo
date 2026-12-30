import XCTest
@testable import DuetooCore

final class HostTerminationPolicyTests: XCTestCase {
    func test_appKitQuit_usesReplyExitKind() {
        var policy = HostTerminationPolicy()
        XCTAssertEqual(
            policy.begin(.appKitQuit),
            .start(path: .appKitQuit, exitKind: .replyToTerminate)
        )
    }

    func test_unixSignal_usesProcessExitKind() {
        var policy = HostTerminationPolicy()
        XCTAssertEqual(
            policy.begin(.unixSignal),
            .start(path: .unixSignal, exitKind: .processExit)
        )
        XCTAssertEqual(
            HostTerminationPolicy.exitKind(for: .unixSignal),
            .processExit
        )
    }

    func test_begin_isIdempotent_whileInProgress() {
        var policy = HostTerminationPolicy()
        _ = policy.begin(.unixSignal)
        XCTAssertEqual(policy.begin(.appKitQuit), .alreadyInProgress)
        XCTAssertEqual(policy.begin(.unixSignal), .alreadyInProgress)
        XCTAssertTrue(policy.isInProgress)
    }

    func test_markComplete_thenBegin_isAlreadyCompleted() {
        var policy = HostTerminationPolicy()
        _ = policy.begin(.appKitQuit)
        policy.markComplete()
        XCTAssertTrue(policy.isComplete)
        XCTAssertFalse(policy.isInProgress)
        XCTAssertEqual(policy.begin(.unixSignal), .alreadyCompleted)
    }

    func test_watchdogAndCaptureTimeouts_areBounded() {
        XCTAssertEqual(HostTerminationPolicy.watchdogSeconds, 3)
        XCTAssertEqual(HostTerminationPolicy.captureStopTimeoutSeconds, 2)
        XCTAssertLessThanOrEqual(
            HostTerminationPolicy.watchdogSeconds,
            5
        )
    }

    func test_hostTerminating_lifecycle_isIdempotentWithPolicy() {
        var lifecycle = StreamLifecycle()
        _ = lifecycle.handle(.startRequested)
        XCTAssertEqual(
            lifecycle.handle(.hostTerminating),
            [
                .stopCapture,
                .removeVirtualDisplay,
                .closeReceiverSockets,
                .allowExit
            ]
        )
        // Second hostTerminating after complete is allowExit only.
        XCTAssertEqual(lifecycle.handle(.hostTerminating), [.allowExit])

        var policy = HostTerminationPolicy()
        _ = policy.begin(.unixSignal)
        policy.markComplete()
        XCTAssertEqual(policy.begin(.unixSignal), .alreadyCompleted)
    }
}
