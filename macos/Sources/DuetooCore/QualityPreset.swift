import Foundation

/// Host quality preset (Spec 016 Decision 6). Balanced is the default.
public enum QualityPreset: String, Equatable, Sendable, CaseIterable {
    case energy
    case balanced
    case sharp

    public static let `default`: QualityPreset = .balanced

    /// UserDefaults key for last chosen preset (Decision 7: next start).
    public static let userDefaultsKey = "duetoo.qualityPreset"

    /// H.264 bits-per-pixel-per-frame targets (Decision 1).
    public var bpp: Double {
        switch self {
        case .energy: return 0.06
        case .balanced: return 0.09
        case .sharp: return 0.12
        }
    }

    /// Long-edge pixel cap (Decision 2). Sharp matches native up to 3840.
    public var longEdgeCap: Int {
        switch self {
        case .energy: return 1920
        case .balanced: return 2560
        case .sharp: return 3840
        }
    }

    /// Default encode fps for this preset.
    public var fps: Int {
        switch self {
        case .energy: return 30
        case .balanced, .sharp: return 60
        }
    }

    public var menuTitle: String {
        switch self {
        case .energy: return "Energy"
        case .balanced: return "Balanced"
        case .sharp: return "Sharp"
        }
    }

    public static func load(from defaults: UserDefaults = .standard) -> QualityPreset {
        guard let raw = defaults.string(forKey: userDefaultsKey),
              let preset = QualityPreset(rawValue: raw) else {
            return .default
        }
        return preset
    }

    public func persist(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.userDefaultsKey)
    }

    /// Test / HostSession override; `nil` uses `load()`.
    public static var runtimeOverride: QualityPreset?

    public static func current() -> QualityPreset {
        runtimeOverride ?? load()
    }
}

/// Link kind for bitrate ceilings (Spec 016 Decision 1 / 3).
public enum LinkKind: Equatable, Sendable {
    case usb
    case wifi

    public init(_ transport: DeviceTransport) {
        switch transport {
        case .usbCable: self = .usb
        case .wifi, .thisMac: self = .wifi
        }
    }

    /// Absolute bitrate ceiling in bits/sec.
    public var absoluteCeilBps: Int {
        switch self {
        case .usb: return 35_000_000
        case .wifi: return 20_000_000
        }
    }

    /// Absolute bitrate floor in bits/sec.
    public var absoluteFloorBps: Int {
        switch self {
        case .usb: return 8_000_000
        case .wifi: return 5_000_000
        }
    }

    /// Multiplier applied to the preset target before clamp.
    public var targetMultiplier: Double {
        switch self {
        case .usb: return 1.0
        case .wifi: return 0.75
        }
    }
}
