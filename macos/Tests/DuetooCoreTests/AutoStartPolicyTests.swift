import XCTest
@testable import DuetooCore

final class AutoStartPolicyTests: XCTestCase {
    func test_approvedOnIdleStarts() {
        XCTAssertEqual(
            AutoStartPolicy.decide(
                trigger: .codeOrQrApproved,
                startStreamingImmediately: true,
                isStreaming: false
            ),
            .start
        )
    }

    func test_approvedOffDoesNotStart() {
        XCTAssertEqual(
            AutoStartPolicy.decide(
                trigger: .codeOrQrApproved,
                startStreamingImmediately: false,
                isStreaming: false
            ),
            .none
        )
    }

    func test_trustedReconnectOffDoesNotStart() {
        XCTAssertEqual(
            AutoStartPolicy.decide(
                trigger: .trustedReconnect,
                startStreamingImmediately: false,
                isStreaming: false
            ),
            .none
        )
    }

    func test_trustedReconnectOnStarts() {
        XCTAssertEqual(
            AutoStartPolicy.decide(
                trigger: .trustedReconnect,
                startStreamingImmediately: true,
                isStreaming: false
            ),
            .start
        )
    }

    func test_alreadyStreamingIsNone() {
        XCTAssertEqual(
            AutoStartPolicy.decide(
                trigger: .codeOrQrApproved,
                startStreamingImmediately: true,
                isStreaming: true
            ),
            .none
        )
    }

    func test_unapprovedNeverStarts() {
        XCTAssertEqual(
            AutoStartPolicy.decide(
                trigger: .unapproved,
                startStreamingImmediately: true,
                isStreaming: false
            ),
            .none
        )
    }
}
