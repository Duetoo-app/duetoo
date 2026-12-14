import Foundation

/// Caps, defaults, and naming for Spec 014 display modes.
public enum DisplayModePolicy {
    public static let maxReadyReceivers = 4
    public static let maxExtendDisplays = 3
    public static let defaultMode: DisplayMode = .mirror
    public static let primaryDisplayName = "Duetoo"
    public static let maxVirtualDisplayNameLength = 32

    public static let extendCapReason =
        "Maximum of \(maxExtendDisplays) Extend displays reached"
    public static let readyReceiverCapReason =
        "Maximum of \(maxReadyReceivers) ready receivers reached"

    public static func resolve(stored: DisplayMode?) -> DisplayMode {
        stored ?? defaultMode
    }

    public static func canAcceptReadyReceiver(currentCount: Int) -> Bool {
        currentCount < maxReadyReceivers
    }

    public struct CapDecision: Equatable, Sendable {
        public var isAllowed: Bool
        public var refusalReason: String?

        public static let allowed = CapDecision(isAllowed: true, refusalReason: nil)

        public static func refused(_ reason: String) -> CapDecision {
            CapDecision(isAllowed: false, refusalReason: reason)
        }
    }

    public static func canSwitchToExtend(currentExtendCount: Int) -> CapDecision {
        if currentExtendCount < maxExtendDisplays {
            return .allowed
        }
        return .refused(extendCapReason)
    }

    public static func canSwitchToMirror(currentExtendCount: Int) -> Bool {
        _ = currentExtendCount
        return true
    }

    public static func extendDisplayName(deviceName: String) -> String {
        let prefix = "Duetoo · "
        let budget = max(0, maxVirtualDisplayNameLength - prefix.count)
        let trimmed: String
        if deviceName.count <= budget {
            trimmed = deviceName
        } else if budget <= 1 {
            trimmed = String(deviceName.prefix(budget))
        } else {
            trimmed = String(deviceName.prefix(budget - 1)) + "…"
        }
        return prefix + trimmed
    }
}
