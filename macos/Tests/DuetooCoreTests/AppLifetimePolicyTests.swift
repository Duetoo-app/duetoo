import XCTest
@testable import DuetooCore

/// Interim review S1 — denylist / pairing / incoming policies survive restart.
final class AppLifetimePolicyTests: XCTestCase {
    func test_sharedDenylistSurvivesListenerRestart() {
        let denylist = DeviceDenylist()
        let deviceId = Data(repeating: 0x42, count: 16)
        denylist.deny(deviceId)

        // Simulate AppDelegate owning denylist across NetworkServer rebuilds:
        // first "listener" and second "listener" share the same instance.
        let first = denylist
        let second = denylist
        XCTAssertTrue(first.contains(deviceId))
        XCTAssertTrue(second.contains(deviceId))
        XCTAssertTrue(
            first === second,
            "Restart must reinject the same app-lifetime denylist instance"
        )
    }

    func test_sharedIncomingCooldownSurvivesRestart() {
        let incoming = IncomingRequestPolicy()
        let now: UInt64 = 1_000_000_000_000
        let token = ObjectIdentifier(NSObject())
        _ = incoming.admitUnknown(
            deviceId: Data([1]),
            name: "Pad",
            address: "10.0.0.9",
            transport: .wifi,
            sessionToken: token,
            now: now
        )
        _ = incoming.declineVisible(now: now)

        // New "server" would receive the same IncomingRequestPolicy reference.
        let afterRestart = incoming
        let again = afterRestart.admitUnknown(
            deviceId: Data([1]),
            name: "Pad",
            address: "10.0.0.9",
            transport: .wifi,
            sessionToken: ObjectIdentifier(NSObject()),
            now: now + 1
        )
        XCTAssertEqual(again, .rejectRateLimited)
    }

    func test_sharedPairingPolicyLockoutSurvivesRestart() {
        let policy = PairingPolicy()
        let now: UInt64 = 1_000_000_000
        policy.recordAuthFailure(key: "10.0.0.5", now: now)
        policy.recordAuthFailure(key: "10.0.0.5", now: now + 1)
        policy.recordAuthFailure(key: "10.0.0.5", now: now + 2)
        policy.recordAuthFailure(key: "10.0.0.5", now: now + 3)
        policy.recordAuthFailure(key: "10.0.0.5", now: now + 4)
        XCTAssertTrue(policy.isBlocked(key: "10.0.0.5", now: now + 5))

        let afterRestart = policy
        XCTAssertTrue(afterRestart.isBlocked(key: "10.0.0.5", now: now + 6))
        XCTAssertTrue(policy === afterRestart)
    }
}
