import XCTest
@testable import DuetooCore

final class PairingPolicyTests: XCTestCase {
    func testWindowOpenExpireClose() {
        let policy = PairingPolicy()
        let now: UInt64 = 10_000_000_000
        XCTAssertFalse(policy.windowSnapshot(now: now).isOpen)
        policy.openWindow(now: now)
        XCTAssertTrue(policy.windowSnapshot(now: now).isOpen)
        XCTAssertEqual(policy.windowSnapshot(now: now).remainingSeconds, 120)
        let expired = now + 121_000_000_000
        XCTAssertFalse(policy.windowSnapshot(now: expired).isOpen)
    }

    func testOnePendingClaim() {
        let policy = PairingPolicy()
        let now: UInt64 = 1
        policy.openWindow(now: now)
        let keepA = NSObject()
        let keepB = NSObject()
        let a = ObjectIdentifier(keepA)
        let b = ObjectIdentifier(keepB)
        XCTAssertTrue(policy.tryClaimPending(session: a, now: now))
        XCTAssertFalse(policy.tryClaimPending(session: b, now: now))
        policy.clearPending(session: a)
        XCTAssertTrue(policy.tryClaimPending(session: b, now: now))
    }

    func testLockoutDoublesAndCaps() {
        let policy = PairingPolicy()
        let now: UInt64 = 0
        policy.recordCodeLockout(keys: ["ip"], now: now)
        XCTAssertTrue(policy.isBlocked(key: "ip", now: now + 30_000_000_000))
        XCTAssertFalse(policy.isBlocked(key: "ip", now: now + 61_000_000_000))
        policy.recordCodeLockout(keys: ["ip"], now: now + 61_000_000_000)
        // second lockout = 120s
        XCTAssertTrue(
            policy.isBlocked(key: "ip", now: now + 61_000_000_000 + 100_000_000_000)
        )
    }

    func testConnectionBudget() {
        let budget = ConnectionBudget(
            limits: PairingLimits(
                maxUnauthenticatedSockets: 2,
                maxUnauthenticatedPerAddress: 1
            )
        )
        XCTAssertTrue(budget.tryAdmit(address: "a"))
        XCTAssertFalse(budget.tryAdmit(address: "a"))
        XCTAssertTrue(budget.tryAdmit(address: "b"))
        XCTAssertFalse(budget.tryAdmit(address: "c"))
        budget.release(address: "a")
        XCTAssertTrue(budget.tryAdmit(address: "c"))
    }
}
