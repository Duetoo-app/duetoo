import XCTest
@testable import DuetooCore

final class OnboardingFlowModelTests: XCTestCase {
    func testInitialStateStartsAtWelcome() {
        let model = OnboardingFlowModel()
        XCTAssertEqual(model.step, .welcome)
        XCTAssertFalse(model.canGoBack)
        XCTAssertFalse(model.isLastStep)
        XCTAssertEqual(model.progressFraction, 0.0, accuracy: 0.001)
        XCTAssertEqual(model.pairingMode, .wifi)
        XCTAssertNil(model.pairedDeviceName)
    }

    func testAdvanceAndGoBackTraverseAllSteps() {
        var model = OnboardingFlowModel()
        model.advance()
        XCTAssertEqual(model.step, .trial)
        XCTAssertTrue(model.canGoBack)

        model.advance()
        XCTAssertEqual(model.step, .permissions)

        model.advance()
        XCTAssertEqual(model.step, .pairing)

        model.advance()
        XCTAssertEqual(model.step, .superpowers)

        model.advance()
        XCTAssertEqual(model.step, .ready)
        XCTAssertTrue(model.isLastStep)
        XCTAssertEqual(model.progressFraction, 1.0, accuracy: 0.001)

        // Advancing past ready stays on ready.
        model.advance()
        XCTAssertEqual(model.step, .ready)

        model.goBack()
        XCTAssertEqual(model.step, .superpowers)
    }

    func testPermissionSnapshotActiveMissingOrder() {
        var snapshot = OnboardingPermissionSnapshot(screenRecording: false, accessibility: false)
        XCTAssertFalse(snapshot.allGranted)
        XCTAssertEqual(snapshot.grantedCount, 0)
        XCTAssertEqual(snapshot.activeMissingPermission, .screenRecording)

        snapshot.screenRecording = true
        XCTAssertFalse(snapshot.allGranted)
        XCTAssertEqual(snapshot.grantedCount, 1)
        XCTAssertEqual(snapshot.activeMissingPermission, .accessibility)

        snapshot.accessibility = true
        XCTAssertTrue(snapshot.allGranted)
        XCTAssertEqual(snapshot.grantedCount, 2)
        XCTAssertNil(snapshot.activeMissingPermission)
    }

    func testAutoAdvancesOnceWhenBothPermissionsGranted() {
        var model = OnboardingFlowModel(step: .permissions)

        let partial = model.updatePermissions(
            OnboardingPermissionSnapshot(screenRecording: true, accessibility: false)
        )
        XCTAssertFalse(partial)
        XCTAssertEqual(model.step, .permissions)

        let bothGranted = model.updatePermissions(
            OnboardingPermissionSnapshot(screenRecording: true, accessibility: true)
        )
        XCTAssertTrue(bothGranted)
        XCTAssertEqual(model.step, .pairing)
        XCTAssertTrue(model.hasAutoAdvancedFromPermissions)

        // Navigating back to permissions should not force-bounce the user away again.
        model.goTo(.permissions)
        let secondPoll = model.updatePermissions(
            OnboardingPermissionSnapshot(screenRecording: true, accessibility: true)
        )
        XCTAssertFalse(secondPoll)
        XCTAssertEqual(model.step, .permissions)
    }

    func testSkipPermissionsAndSkipPairing() {
        var model = OnboardingFlowModel(step: .permissions)
        model.skipPermissions()
        XCTAssertEqual(model.step, .pairing)

        model.skipPairing()
        XCTAssertEqual(model.step, .superpowers)
    }

    func testMarkDevicePairedNormalizesEmptyName() {
        var model = OnboardingFlowModel(step: .pairing)
        model.markDevicePaired(name: "   ")
        XCTAssertEqual(model.pairedDeviceName, "Android Device")

        model.markDevicePaired(name: "Galaxy Tab S9")
        XCTAssertEqual(model.pairedDeviceName, "Galaxy Tab S9")
    }

    func testPersistencePolicy() {
        XCTAssertTrue(OnboardingPersistencePolicy.shouldShowOnLaunch(completedFlag: false))
        XCTAssertFalse(OnboardingPersistencePolicy.shouldShowOnLaunch(completedFlag: true))
    }

    func testMetadataAndURLsExist() {
        for step in OnboardingStep.allCases {
            XCTAssertFalse(step.title.isEmpty)
        }
        for kind in OnboardingPermissionKind.allCases {
            XCTAssertFalse(kind.title.isEmpty)
            XCTAssertFalse(kind.explanation.isEmpty)
            XCTAssertFalse(kind.settingsBreadcrumb.isEmpty)
            XCTAssertTrue(kind.settingsURLString.hasPrefix("x-apple.systempreferences:"))
        }
        for mode in OnboardingPairingMode.allCases {
            XCTAssertFalse(mode.label.isEmpty)
        }
        XCTAssertNil(OnboardingPermissionKind.screenRecording.settingsTip)
        XCTAssertNotNil(OnboardingPermissionKind.accessibility.settingsTip)
    }
}
