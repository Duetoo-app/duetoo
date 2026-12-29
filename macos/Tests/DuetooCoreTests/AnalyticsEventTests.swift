import XCTest
@testable import DuetooCore

final class AnalyticsEventTests: XCTestCase {
    func testConsentPolicyRequiresEnabledAndKey() {
        XCTAssertTrue(AnalyticsConsentPolicy.shouldSend(enabledFlag: true, apiKey: "phc_test123"))
        XCTAssertFalse(AnalyticsConsentPolicy.shouldSend(enabledFlag: false, apiKey: "phc_test123"))
        XCTAssertFalse(AnalyticsConsentPolicy.shouldSend(enabledFlag: true, apiKey: nil))
        XCTAssertFalse(AnalyticsConsentPolicy.shouldSend(enabledFlag: true, apiKey: "   "))
    }

    func testPayloadSetsAnonymousPersonProfileOff() {
        let payload = AnalyticsEventPayload(
            apiKey: "phc_test123",
            event: .onboardingStarted,
            anonymousHostId: "sha256_host",
            properties: ["lang": "ar"]
        )
        XCTAssertEqual(payload.event, "onboarding_started")
        XCTAssertEqual(payload.distinctId, "sha256_host")
        XCTAssertEqual(payload.properties["$process_person_profile"], "false")
        XCTAssertEqual(payload.properties["lang"], "ar")
    }
}
