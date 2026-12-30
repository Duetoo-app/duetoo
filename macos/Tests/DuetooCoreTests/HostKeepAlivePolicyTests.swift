import XCTest
@testable import DuetooCore

/// Spec 020 S3 / T-S10 (policy half): idle DISPLAY_MODE keepalive decision.
final class HostKeepAlivePolicyTests: XCTestCase {
    func test_idleTwoSecondsSends() {
        XCTAssertTrue(
            HostKeepAlivePolicy.shouldSend(
                streaming: true,
                cryptoReady: true,
                lastOutboundNanos: 1_000_000_000,
                now: 1_000_000_000 + HostKeepAlivePolicy.idleNanos
            )
        )
    }

    func test_notYetIdleDoesNotSend() {
        XCTAssertFalse(
            HostKeepAlivePolicy.shouldSend(
                streaming: true,
                cryptoReady: true,
                lastOutboundNanos: 1_000_000_000,
                now: 1_000_000_000 + HostKeepAlivePolicy.idleNanos - 1
            )
        )
    }

    func test_requiresStreamingAndCrypto() {
        XCTAssertFalse(
            HostKeepAlivePolicy.shouldSend(
                streaming: false,
                cryptoReady: true,
                lastOutboundNanos: 0,
                now: HostKeepAlivePolicy.idleNanos * 2
            )
        )
        XCTAssertFalse(
            HostKeepAlivePolicy.shouldSend(
                streaming: true,
                cryptoReady: false,
                lastOutboundNanos: 0,
                now: HostKeepAlivePolicy.idleNanos * 2
            )
        )
    }

    func test_nilLastOutboundDoesNotSend() {
        XCTAssertFalse(
            HostKeepAlivePolicy.shouldSend(
                streaming: true,
                cryptoReady: true,
                lastOutboundNanos: nil,
                now: HostKeepAlivePolicy.idleNanos * 2
            )
        )
    }
}
