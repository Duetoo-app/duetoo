import XCTest
@testable import DuetooCore

final class DisplayReconcilePolicyTests: XCTestCase {
    func test_mirrorIndependentPastPhysical_isIssue() {
        let issues = DisplayReconcilePolicy.issues(
            expected: [
                .init(key: "mirror-phone", placement: .hardwareMirrorOfMain)
            ],
            live: [
                .init(
                    displayID: 29,
                    serial: 2,
                    isActive: true,
                    isHardwareMirrored: false,
                    originX: 3432,
                    key: "mirror-phone"
                )
            ],
            sessionPhysicalAnchorMaxX: 3432
        )
        XCTAssertEqual(
            issues,
            [.mirrorNotHardwareMirrored(key: "mirror-phone")]
        )
        XCTAssertEqual(
            DisplayReconcilePolicy.actions(for: issues),
            [.rearrange, .logInventory, .refreshDeviceMenu]
        )
    }

    func test_teardownPending_whileSystemSettingsStillShowsPanel() {
        let issues = DisplayReconcilePolicy.issues(
            expected: [],
            live: [
                .init(
                    displayID: 28,
                    serial: 5,
                    isActive: true,
                    isHardwareMirrored: false,
                    originX: 3432,
                    key: "extend-pad"
                )
            ],
            pendingTeardownKeys: ["extend-pad"]
        )
        XCTAssertEqual(issues, [.teardownPending(key: "extend-pad")])
        XCTAssertTrue(DisplayReconcilePolicy.hasPendingTeardown(issues: issues))
    }

    func test_healthyMirrorAttachment_andExtend_noIssues() {
        let issues = DisplayReconcilePolicy.issues(
            expected: [
                .init(key: "mirror-phone", placement: .hardwareMirrorOfMain),
                .init(key: "extend-pad", placement: .independentExtend),
            ],
            live: [
                .init(
                    displayID: 29,
                    serial: 2,
                    isActive: true,
                    isHardwareMirrored: true,
                    originX: 0,
                    key: "mirror-phone"
                ),
                .init(
                    displayID: 28,
                    serial: 5,
                    isActive: true,
                    isHardwareMirrored: false,
                    originX: 3432,
                    key: "extend-pad"
                ),
            ],
            sessionPhysicalAnchorMaxX: 3432
        )
        XCTAssertTrue(issues.isEmpty)
    }

    func test_orphanVirtual_andMissingExpected() {
        let issues = DisplayReconcilePolicy.issues(
            expected: [
                .init(key: "extend-pad", placement: .independentExtend)
            ],
            live: [
                .init(
                    displayID: 99,
                    serial: 9,
                    isActive: true,
                    isHardwareMirrored: false,
                    originX: 4000,
                    key: nil
                )
            ]
        )
        XCTAssertTrue(issues.contains(.orphanVirtual(displayID: 99)))
        XCTAssertTrue(issues.contains(.missingExpected(key: "extend-pad")))
    }
}
