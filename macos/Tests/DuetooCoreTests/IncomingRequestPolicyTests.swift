import XCTest
@testable import DuetooCore

final class IncomingRequestPolicyTests: XCTestCase {
    private var policy: IncomingRequestPolicy!
    private let now: UInt64 = 1_000_000_000_000

    override func setUp() {
        policy = IncomingRequestPolicy()
    }

    private var retainedTokens: [NSObject] = []

    private func token() -> ObjectIdentifier {
        let owner = NSObject()
        retainedTokens.append(owner)
        return ObjectIdentifier(owner)
    }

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

    func test_acceptPromotesQueued() {
        let first = token()
        let second = token()
        _ = policy.admitUnknown(
            deviceId: Data([1]), name: "A", address: "1.1.1.1",
            transport: .wifi, sessionToken: first, now: now
        )
        XCTAssertTrue(policy.hasVisiblePrompt)
        _ = policy.admitUnknown(
            deviceId: Data([2]), name: "B", address: "1.1.1.2",
            transport: .wifi, sessionToken: second, now: now
        )
        let accepted = policy.acceptVisible(now: now)
        XCTAssertEqual(accepted?.name, "A")
        XCTAssertEqual(policy.visiblePrompt?.name, "B")
        XCTAssertEqual(policy.queuedCount, 0)
    }

    func test_declineStreakDoublesCooldown() {
        let tok = token()
        _ = policy.admitUnknown(
            deviceId: Data([3]), name: "C", address: "3.3.3.3",
            transport: .wifi, sessionToken: tok, now: now
        )
        _ = policy.declineVisible(now: now)
        // After cooldown elapses, decline again to double.
        let later = now + 61_000_000_000
        _ = policy.admitUnknown(
            deviceId: Data([3]), name: "C", address: "3.3.3.3",
            transport: .wifi, sessionToken: token(), now: later
        )
        _ = policy.declineVisible(now: later)
        let blocked = policy.admitUnknown(
            deviceId: Data([3]), name: "C", address: "3.3.3.3",
            transport: .wifi, sessionToken: token(), now: later + 61_000_000_000
        )
        XCTAssertEqual(blocked, .rejectRateLimited)
    }

    func test_removeVisibleOrQueued() {
        let first = token()
        let second = token()
        _ = policy.admitUnknown(
            deviceId: Data([1]), name: "A", address: "1.1.1.1",
            transport: .wifi, sessionToken: first, now: now
        )
        _ = policy.admitUnknown(
            deviceId: Data([2]), name: "B", address: "1.1.1.2",
            transport: .wifi, sessionToken: second, now: now
        )
        policy.remove(sessionToken: second, now: now)
        XCTAssertEqual(policy.queuedCount, 0)
        policy.remove(sessionToken: first, now: now)
        XCTAssertNil(policy.visiblePrompt)
    }

    func test_recordApprovedClearsCooldown() {
        let tok = token()
        _ = policy.admitUnknown(
            deviceId: Data([9]), name: "X", address: "9.9.9.9",
            transport: .wifi, sessionToken: tok, now: now
        )
        _ = policy.declineVisible(now: now)
        policy.recordApproved(address: "9.9.9.9", deviceId: Data([9]))
        let again = policy.admitUnknown(
            deviceId: Data([9]), name: "X", address: "9.9.9.9",
            transport: .wifi, sessionToken: token(), now: now + 1
        )
        XCTAssertEqual(again, .showPrompt)
    }

    func test_tickExpiresQueuedEntries() {
        let first = token()
        let second = token()
        _ = policy.admitUnknown(
            deviceId: Data([1]), name: "A", address: "1.1.1.1",
            transport: .wifi, sessionToken: first, now: now
        )
        _ = policy.admitUnknown(
            deviceId: Data([2]), name: "B", address: "1.1.1.2",
            transport: .wifi, sessionToken: second, now: now
        )
        // First tick expires visible A and promotes queued B.
        let firstExpired = policy.tick(now: now + 31_000_000_000)
        XCTAssertEqual(firstExpired.count, 1)
        XCTAssertEqual(policy.visiblePrompt?.name, "B")
        // Second tick expires promoted B (fresh 30s deadline from promote).
        let secondExpired = policy.tick(now: now + 62_000_000_000)
        XCTAssertEqual(secondExpired.count, 1)
        XCTAssertNil(policy.visiblePrompt)
        XCTAssertEqual(policy.queuedCount, 0)
    }

    // MARK: - Spec 019 BUG-1 (prune dead sessions)

    private func admit(
        _ id: UInt8,
        token: ObjectIdentifier,
        at time: UInt64? = nil
    ) -> IncomingAdmission {
        policy.admitUnknown(
            deviceId: Data([id]),
            name: "D\(id)",
            address: "10.0.0.\(id)",
            transport: .wifi,
            sessionToken: token,
            now: time ?? now
        )
    }

    func test_pruneDeadVisiblePromotesNextLive() {
        let dead = token()
        let live = token()
        XCTAssertEqual(admit(1, token: dead), .showPrompt)
        XCTAssertEqual(admit(2, token: live), .enqueue)

        let removed = policy.pruneDead(liveTokens: [live], now: now + 1)

        XCTAssertEqual(removed.map(\.sessionToken), [dead])
        XCTAssertEqual(policy.visiblePrompt?.sessionToken, live)
        XCTAssertEqual(policy.queuedCount, 0)
    }

    func test_pruneSkipsDeadQueuedEntries() {
        let deadVisible = token()
        let deadQueued = token()
        let liveQueued = token()
        _ = admit(1, token: deadVisible)
        _ = admit(2, token: deadQueued)
        _ = admit(3, token: liveQueued)

        policy.pruneDead(liveTokens: [liveQueued], now: now + 1)

        XCTAssertEqual(policy.visiblePrompt?.sessionToken, liveQueued)
        XCTAssertEqual(policy.queuedCount, 0)
    }

    func test_pruneWithNothingLiveClearsVisibleSlot() {
        _ = admit(1, token: token())
        policy.pruneDead(liveTokens: [], now: now + 1)
        XCTAssertNil(policy.visiblePrompt)
        XCTAssertEqual(admit(2, token: token(), at: now + 2), .showPrompt)
    }

    func test_pruneKeepsLiveEntriesUntouched() {
        let first = token()
        let second = token()
        _ = admit(1, token: first)
        _ = admit(2, token: second)

        let removed = policy.pruneDead(liveTokens: [first, second], now: now + 1)

        XCTAssertTrue(removed.isEmpty)
        XCTAssertEqual(policy.visiblePrompt?.sessionToken, first)
        XCTAssertEqual(policy.queuedCount, 1)
    }

    func test_disconnectDoesNotRecordDeclineCooldown() {
        _ = admit(9, token: token())
        policy.pruneDead(liveTokens: [], now: now + 1)

        XCTAssertEqual(admit(9, token: token(), at: now + 2), .showPrompt)
    }

    func test_declineStillRecordsCooldownForContrast() {
        _ = admit(9, token: token())
        _ = policy.declineVisible(now: now + 1)

        XCTAssertEqual(
            admit(9, token: token(), at: now + 2),
            .rejectRateLimited
        )
    }

    /// Android waits 125 s (ClientAuthTimeoutPolicy.WAITING_FOR_HOST_MS); the
    /// Mac may queue a device 90 s and then prompt for 30 s.
    func test_macQueueWaitPlusPromptFitsAndroidWaitBudget() {
        let limits = PairingLimits.default
        let macWorstCase = limits.incomingQueueWaitSeconds
            + limits.incomingPromptTimeoutSeconds
        XCTAssertLessThanOrEqual(macWorstCase + 5, 125)
    }
}
