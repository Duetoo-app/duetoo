import XCTest
@testable import DuetooCore

/// Mostafa hand-test: first (phone) size must not lock a larger MatePad stream.
final class MultiClientDisplayPolicyTests: XCTestCase {
    func test_coveringPrefersLargestPixelPlan() {
        let phone = DisplayPlan.matching(widthPx: 1080, heightPx: 2400)
        let matePad = DisplayPlan.matching(widthPx: 2800, heightPx: 1752)
        let covered = MultiClientDisplayPolicy.covering([phone, matePad])
        XCTAssertEqual(covered, matePad)
        XCTAssertGreaterThan(
            covered.pixelWidth * covered.pixelHeight,
            phone.pixelWidth * phone.pixelHeight
        )
    }

    func test_coveringEmptyFallsBack() {
        XCTAssertEqual(MultiClientDisplayPolicy.covering([]), .fallback)
    }

    func test_coveringSingleClientUsesThatPlan() {
        let phone = DisplayPlan.matching(widthPx: 1080, heightPx: 2400)
        XCTAssertEqual(MultiClientDisplayPolicy.covering([phone]), phone)
    }

    func test_shouldUpgradeWhenRequiredIsLarger() {
        let phone = DisplayPlan.matching(widthPx: 1080, heightPx: 2400)
        let matePad = DisplayPlan.matching(widthPx: 2800, heightPx: 1752)
        XCTAssertTrue(
            MultiClientDisplayPolicy.shouldUpgrade(from: phone, to: matePad)
        )
        XCTAssertFalse(
            MultiClientDisplayPolicy.shouldUpgrade(from: matePad, to: phone),
            "Never shrink / never upscale a small capture onto a big screen"
        )
        XCTAssertFalse(
            MultiClientDisplayPolicy.shouldUpgrade(from: matePad, to: matePad)
        )
    }

    func test_plansFromHellosMatchCovering() {
        let hellos = [
            HelloMessage(
                version: 2,
                widthPx: 1080,
                heightPx: 2400,
                densityDpi: 480,
                profiles: []
            ),
            HelloMessage(
                version: 2,
                widthPx: 2800,
                heightPx: 1752,
                densityDpi: 280,
                profiles: []
            )
        ]
        let plan = MultiClientDisplayPolicy.plan(coveringHellos: hellos)
        let matePad = DisplayPlan.matching(widthPx: 2800, heightPx: 1752)
        XCTAssertEqual(plan, matePad)
    }

    /// Spec 014: Mirror covering ignores Extend HELLO sizes.
    func test_coveringMirrorHellosIgnoresExtendPlans() {
        let phone = DisplayPlan.matching(widthPx: 1080, heightPx: 2400)
        let matePad = DisplayPlan.matching(widthPx: 2800, heightPx: 1752)
        let covered = MultiClientDisplayPolicy.covering(
            mirrorPlans: [phone],
            extendPlansIgnored: [matePad]
        )
        XCTAssertEqual(covered, phone)
    }
}

