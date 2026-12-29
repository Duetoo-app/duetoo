import XCTest
@testable import DuetooCore

final class TrialLicenseEntityTests: XCTestCase {
    func testEvaluateTrialActiveAndExpired() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let trial = TrialLicenseEntity.localTrial(
            email: "USER@Example.com",
            hostId: "host_hash_1234567890",
            now: now,
            days: 7
        )
        XCTAssertEqual(trial.customerEmail, "user@example.com")
        XCTAssertTrue(trial.features.reverseCastControl)
        XCTAssertEqual(LicenseEvaluator.evaluate(trial, now: now), .trialActive(daysLeft: 7))

        let after3Days = now.addingTimeInterval(3.2 * 86_400)
        XCTAssertEqual(LicenseEvaluator.evaluate(trial, now: after3Days), .trialActive(daysLeft: 4))

        let after8Days = now.addingTimeInterval(8 * 86_400)
        let expired = LicenseEvaluator.evaluate(trial, now: after8Days)
        XCTAssertEqual(expired, .expired(plan: .trial7d))
        XCTAssertFalse(expired.isUsable)
    }

    func testEvaluateBetaAndPaidPlans() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let beta = TrialLicenseEntity.localBeta(email: "beta@duetoo.app", hostId: "host_1234567890123456", now: now)
        let betaState = LicenseEvaluator.evaluate(beta, now: now)
        XCTAssertEqual(betaState, .betaActive(daysLeft: 14))
        XCTAssertTrue(betaState.isUsable)
        XCTAssertNotNil(betaState.badgeText(language: .arabic))
        XCTAssertNotNil(betaState.badgeText(language: .english))

        let standard = TrialLicenseEntity(
            licenseId: "lic_1",
            customerEmail: "buyer@duetoo.app",
            plan: .standard,
            issuedAt: now,
            expiresAt: nil,
            boundHostId: "host_1234567890123456"
        )
        XCTAssertFalse(standard.features.reverseCastControl)
        XCTAssertEqual(LicenseEvaluator.evaluate(standard, now: now), .paidActive(plan: .standard))
    }

    func testEmailValidation() {
        XCTAssertTrue(LicenseEvaluator.isValidEmail("mostafa@duetoo.app"))
        XCTAssertFalse(LicenseEvaluator.isValidEmail("not-an-email"))
        XCTAssertFalse(LicenseEvaluator.isValidEmail("a@b"))
        XCTAssertFalse(LicenseEvaluator.isValidEmail("a b@duetoo.app"))
    }
}
