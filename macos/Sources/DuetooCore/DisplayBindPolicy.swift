import Foundation

/// Outcome of binding capture to the Duetoo virtual display (FR-001).
public enum DisplayBindOutcome: Equatable {
    case accept
    case rejectMissing
}

/// Outcome of a display hot-plug while streaming (Decision 6).
public enum DisplayHotPlugOutcome: Equatable {
    case continueCapture
    case stopStreaming
}

/// Pure display-bind / hot-plug policy (Spec 013 FR-001, FR-008).
///
/// Never falls back to “first available display.” Capture must target the
/// exact Duetoo virtual display ID or fail closed.
public enum DisplayBindPolicy {
    public static func bind(
        expectedVirtualID: UInt32,
        availableDisplayIDs: [UInt32]
    ) -> DisplayBindOutcome {
        if availableDisplayIDs.contains(expectedVirtualID) {
            return .accept
        }
        return .rejectMissing
    }

    public static func onHotPlug(
        expectedVirtualID: UInt32,
        availableDisplayIDs: [UInt32]
    ) -> DisplayHotPlugOutcome {
        if availableDisplayIDs.contains(expectedVirtualID) {
            return .continueCapture
        }
        return .stopStreaming
    }
}
