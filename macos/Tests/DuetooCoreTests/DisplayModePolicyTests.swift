import XCTest
@testable import DuetooCore

final class DisplayModePolicyTests: XCTestCase {
    func test_defaultModeIsMirror() {
        // Spec 014 Decision 1 (Mostafa-approved): new devices default Mirror.
        // Conflict: Mostafa now expects Extend-first — keep Mirror per spec;
        // stored Extend must still win on reconnect.
        XCTAssertEqual(DisplayModePolicy.defaultMode, .mirror)
        XCTAssertEqual(DisplayModePolicy.resolve(stored: nil), .mirror)
        XCTAssertEqual(DisplayModePolicy.resolve(stored: .extend), .extend)
        XCTAssertEqual(DisplayModePolicy.resolve(stored: .mirror), .mirror)
    }

    func test_readyReceiverCapIsFour() {
        XCTAssertEqual(DisplayModePolicy.maxReadyReceivers, 4)
        XCTAssertTrue(DisplayModePolicy.canAcceptReadyReceiver(currentCount: 3))
        XCTAssertFalse(DisplayModePolicy.canAcceptReadyReceiver(currentCount: 4))
        XCTAssertFalse(DisplayModePolicy.canAcceptReadyReceiver(currentCount: 5))
    }

    func test_extendCapIsThree_primaryDoesNotCount() {
        XCTAssertEqual(DisplayModePolicy.maxExtendDisplays, 3)
        XCTAssertTrue(DisplayModePolicy.canSwitchToExtend(currentExtendCount: 0).isAllowed)
        XCTAssertTrue(DisplayModePolicy.canSwitchToExtend(currentExtendCount: 2).isAllowed)
        let refused = DisplayModePolicy.canSwitchToExtend(currentExtendCount: 3)
        XCTAssertFalse(refused.isAllowed)
        XCTAssertEqual(refused.refusalReason, DisplayModePolicy.extendCapReason)
    }

    func test_mirrorAlwaysAllowedRegardlessOfExtendCap() {
        XCTAssertTrue(
            DisplayModePolicy.canSwitchToMirror(currentExtendCount: 3)
        )
    }

    func test_virtualDisplayNames() {
        XCTAssertEqual(DisplayModePolicy.primaryDisplayName, "Duetoo")
        XCTAssertEqual(
            DisplayModePolicy.extendDisplayName(deviceName: "MatePad"),
            "Duetoo · MatePad"
        )
        let long = String(repeating: "A", count: 40)
        let named = DisplayModePolicy.extendDisplayName(deviceName: long)
        XCTAssertLessThanOrEqual(named.count, 32)
        XCTAssertTrue(named.hasPrefix("Duetoo · "))
        XCTAssertTrue(DisplaySourceID.primaryMirror.isPrimaryMirror)
        XCTAssertFalse(
            DisplaySourceID.extend(deviceId: Data([1])).isPrimaryMirror
        )
    }
}

