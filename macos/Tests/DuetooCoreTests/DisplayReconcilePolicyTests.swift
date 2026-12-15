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

    /// Failed create/retry left CG id=41 while retry owns id=42 — reconcile
    /// must ask the owner to release the orphan, not only log it.
    func test_orphanVirtual_actionsIncludeRelease() {
        let issues: [DisplayReconcilePolicy.Issue] = [
            .orphanVirtual(displayID: 41)
        ]
        let actions = DisplayReconcilePolicy.actions(for: issues)
        XCTAssertTrue(
            actions.contains(.releaseOrphan(displayID: 41)),
            "orphan must be released, not only logged"
        )
        XCTAssertTrue(actions.contains(.logInventory))
    }

    func test_teardownPending_actionsIncludeDrain() {
        let issues: [DisplayReconcilePolicy.Issue] = [
            .teardownPending(key: "mirror-pad")
        ]
        let actions = DisplayReconcilePolicy.actions(for: issues)
        XCTAssertTrue(
            actions.contains(.drainPendingTeardowns),
            "pending teardown must drop retained CGVirtualDisplay"
        )
    }

    func test_healthyMirror_inactiveHardwareMirror_noIssue() {
        // Mirrors of main (external or builtin) report active=false in CG.
        let issues = DisplayReconcilePolicy.issues(
            expected: [
                .init(key: "mirror-pad", placement: .hardwareMirrorOfMain)
            ],
            live: [
                .init(
                    displayID: 39,
                    serial: 2,
                    isActive: false,
                    isHardwareMirrored: true,
                    originX: 0,
                    key: "mirror-pad"
                )
            ],
            sessionPhysicalAnchorMaxX: 3432
        )
        XCTAssertTrue(issues.isEmpty)
    }
}
