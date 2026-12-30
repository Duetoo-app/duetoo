import XCTest
@testable import DuetooCore

final class AppVersionPolicyTests: XCTestCase {
    private let release = AppReleaseInfo(
        platform: "macos",
        latestVersion: "1.2.0",
        minSupportedVersion: "1.1.0",
        downloadUrl: "https://github.com/Duetoo-app/duetoo/releases/latest/download/Duetoo.dmg",
        releaseNotesEn: "Critical fix",
        releaseNotesAr: "تحديث مهم"
    )

    func testForcedUpdateWhenBelowMinimumSupported() {
        XCTAssertEqual(
            AppVersionPolicy.evaluate(currentVersion: "1.0.9", release: release),
            .forcedUpdate(release)
        )
    }

    func testOptionalUpdateWhenBetweenMinAndLatest() {
        XCTAssertEqual(
            AppVersionPolicy.evaluate(currentVersion: "1.1.0", release: release),
            .optionalUpdate(release)
        )
        XCTAssertEqual(
            AppVersionPolicy.evaluate(currentVersion: "1.1.5", release: release),
            .optionalUpdate(release)
        )
    }

    func testUpToDateWhenAtOrAboveLatest() {
        XCTAssertEqual(
            AppVersionPolicy.evaluate(currentVersion: "1.2.0", release: release),
            .upToDate
        )
        XCTAssertEqual(
            AppVersionPolicy.evaluate(currentVersion: "1.3.0", release: release),
            .upToDate
        )
    }

    func testSemverComparisonHandlesDifferentSegmentCounts() {
        XCTAssertEqual(AppVersionPolicy.compareSemver("1.0", "1.0.0"), 0)
        XCTAssertEqual(AppVersionPolicy.compareSemver("1.2.10", "1.2.2"), 1)
        XCTAssertEqual(AppVersionPolicy.compareSemver("1.0.0-beta", "1.0.1"), -1)
    }
}
