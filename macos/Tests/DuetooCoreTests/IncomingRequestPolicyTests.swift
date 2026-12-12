import XCTest
@testable import DuetooCore

final class IncomingRequestPolicyTests: XCTestCase {
    private var policy: IncomingRequestPolicy!
    private let now: UInt64 = 1_000_000_000_000

    override func setUp() {
        policy = IncomingRequestPolicy()
    }

    private func token() -> ObjectIdentifier { ObjectIdentifier(NSObject()) }

    func test_pausedRejectsWithAdmission() {
        policy.setPaused(true)
        let result = policy.admitUnknown(
            deviceId: Data([1]),
            name: "Pad",
            address: "10.0.0.1",
            transport: .wifi,
            sessionToken: token(),
            now: now
        )
        XCTAssertEqual(result, .rejectPaused)
        XCTAssertNil(policy.visiblePrompt)
    }

    func test_showPromptThenEnqueueThenBusy() {
        XCTAssertEqual(
            policy.admitUnknown(
                deviceId: Data([1]), name: "A", address: "1.1.1.1",
                transport: .wifi, sessionToken: token(), now: now
            ),
            .showPrompt
        )
        XCTAssertEqual(
            policy.admitUnknown(
                deviceId: Data([2]), name: "B", address: "1.1.1.2",
                transport: .wifi, sessionToken: token(), now: now
            ),
            .enqueue
        )
        XCTAssertEqual(
            policy.admitUnknown(
                deviceId: Data([3]), name: "C", address: "1.1.1.3",
                transport: .wifi, sessionToken: token(), now: now
            ),
            .enqueue
        )
        XCTAssertEqual(
            policy.admitUnknown(
                deviceId: Data([4]), name: "D", address: "1.1.1.4",
                transport: .wifi, sessionToken: token(), now: now
            ),
            .enqueue
        )
        XCTAssertEqual(
            policy.admitUnknown(
                deviceId: Data([5]), name: "E", address: "1.1.1.5",
                transport: .wifi, sessionToken: token(), now: now
            ),
            .rejectBusy
        )
        XCTAssertEqual(policy.queuedCount, 3)
    }

    func test_declineStartsCooldown() {
        let tok = token()
        _ = policy.admitUnknown(
            deviceId: Data([9]), name: "X", address: "9.9.9.9",
            transport: .wifi, sessionToken: tok, now: now
        )
        _ = policy.declineVisible(now: now)
        let again = policy.admitUnknown(
            deviceId: Data([9]), name: "X", address: "9.9.9.9",
            transport: .wifi, sessionToken: token(), now: now + 1
        )
        XCTAssertEqual(again, .rejectRateLimited)
    }

    func test_globalPromptRateLimit() {
        for i in 0..<6 {
            let result = policy.admitUnknown(
                deviceId: Data([UInt8(i)]),
                name: "N\(i)",
                address: "10.0.0.\(i)",
                transport: .wifi,
                sessionToken: token(),
                now: now + UInt64(i)
            )
            if i == 0 {
                XCTAssertEqual(result, .showPrompt)
            } else {
                // Visible still held; subsequent go to queue until full, then we
                // accept to free the prompt slot for rate counting.
                if result == .enqueue || result == .showPrompt {
                    _ = policy.acceptVisible(now: now + UInt64(i))
                }
            }
        }
        // Force six shown by accepting between admits.
        policy = IncomingRequestPolicy()
        for i in 0..<6 {
            XCTAssertEqual(
                policy.admitUnknown(
                    deviceId: Data([UInt8(i + 10)]),
                    name: "R\(i)",
                    address: "8.8.8.\(i)",
                    transport: .wifi,
                    sessionToken: token(),
                    now: now + UInt64(i)
                ),
                .showPrompt
            )
            _ = policy.acceptVisible(now: now + UInt64(i))
        }
        XCTAssertEqual(
            policy.admitUnknown(
                deviceId: Data([99]),
                name: "Over",
                address: "8.8.8.99",
                transport: .wifi,
                sessionToken: token(),
                now: now + 10
            ),
            .rejectRateLimited
        )
    }

    func test_timeoutEmitsExpiredEntry() {
        let tok = token()
        _ = policy.admitUnknown(
            deviceId: Data([7]), name: "T", address: "7.7.7.7",
            transport: .usbCable, sessionToken: tok, now: now
        )
        let expired = policy.tick(now: now + 31_000_000_000)
        XCTAssertEqual(expired.count, 1)
        XCTAssertNil(policy.visiblePrompt)
    }
}
