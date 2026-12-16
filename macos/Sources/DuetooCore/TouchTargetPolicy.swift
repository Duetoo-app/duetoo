import Foundation

/// Where a touch from a device may be injected (Spec 019 FR-019-16).
public enum TouchTargetDecision: Equatable, Sendable {
    case inject(displayID: UInt32)
    case drop
}

public enum TouchTargetPolicy {
    /// Input is only injected on the display bound to the sending device.
    public static func decide(
        deviceId: Data?,
        boundDisplayID: UInt32?
    ) -> TouchTargetDecision {
        guard deviceId != nil, let boundDisplayID else { return .drop }
        return .inject(displayID: boundDisplayID)
    }
}
