import Foundation

/// Per-device display mode (Spec 014).
public enum DisplayMode: UInt8, Equatable, Sendable {
    case mirror = 0
    case extend = 1

    public var label: String {
        switch self {
        case .mirror: return "Mirror"
        case .extend: return "Extend"
        }
    }
}

/// Opaque id for a capture/encode display source.
public struct DisplaySourceID: Hashable, Sendable, Equatable {
    public let raw: String

    public init(raw: String) {
        self.raw = raw
    }

    public static let primaryMirror = DisplaySourceID(raw: "primary-mirror")

    public static func extend(deviceId: Data) -> DisplaySourceID {
        let hex = deviceId.map { String(format: "%02x", $0) }.joined()
        return DisplaySourceID(raw: "extend-\(hex)")
    }

    /// Spec 016 Phase D — per-session Mirror encode source.
    public static func mirror(deviceId: Data) -> DisplaySourceID {
        let hex = deviceId.map { String(format: "%02x", $0) }.joined()
        return DisplaySourceID(raw: "mirror-\(hex)")
    }

    public var isPrimaryMirror: Bool { self == .primaryMirror }

    /// True for shared primary Mirror or per-session Mirror sources.
    public var isMirrorSource: Bool {
        isPrimaryMirror || raw.hasPrefix("mirror-")
    }
}

public struct SessionDisplayBinding: Equatable, Sendable {
    public var deviceId: Data
    public var mode: DisplayMode
    public var sourceId: DisplaySourceID
    public var plan: DisplayPlan
    public var canReceiveVideo: Bool

    public init(
        deviceId: Data,
        mode: DisplayMode,
        sourceId: DisplaySourceID,
        plan: DisplayPlan,
        canReceiveVideo: Bool
    ) {
        self.deviceId = deviceId
        self.mode = mode
        self.sourceId = sourceId
        self.plan = plan
        self.canReceiveVideo = canReceiveVideo
    }
}
