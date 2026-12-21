import Foundation

/// Message types for the Spec 029 `deviceHub` capability (`0x0040`).
public enum DeviceHubMessageType {
    public static let featureStartRequest: UInt16 = 0x0001
    public static let featureStartStatus: UInt16 = 0x0002
    public static let deviceTelemetry: UInt16 = 0x0003
}

/// Features that Mac can launch on demand on a connected Android device.
public enum DeviceHubFeature: UInt8, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case extendDisplay = 1
    case reverseCast = 2
    case fileDrop = 3
    case sharedClipboard = 4
    case notifications = 5

    public var id: UInt8 { rawValue }

    public var title: String {
        switch self {
        case .extendDisplay: return "Extend Display"
        case .reverseCast: return "Reverse Cast"
        case .fileDrop: return "File Drop"
        case .sharedClipboard: return "Shared Clipboard"
        case .notifications: return "Notifications"
        }
    }

    public var systemImage: String {
        switch self {
        case .extendDisplay: return "macbook.and.ipad"
        case .reverseCast: return "rectangle.inset.filled.and.person.filled"
        case .fileDrop: return "doc.on.doc"
        case .sharedClipboard: return "clipboard"
        case .notifications: return "bell.badge"
        }
    }
}

/// Status replies from Android in response to `FEATURE_START_REQUEST`.
public enum FeatureStartStatusCode: UInt8, Equatable, Sendable {
    case started = 1
    case awaitingPermission = 2
    case denied = 3
    case unavailable = 4
    case alreadyActive = 5
}

/// Hardware form factor reported by the paired Android device.
public enum DeviceFormFactor: UInt8, Equatable, Sendable {
    case unknown = 0
    case phone = 1
    case tablet = 2
}

/// Current screen orientation reported by the paired Android device.
public enum DeviceOrientation: UInt8, Equatable, Sendable {
    case unknown = 0
    case portrait = 1
    case landscape = 2
}

/// Mac → Android request to launch a feature (and prompt for permission if needed).
public struct FeatureStartRequest: Equatable, Sendable {
    public var requestId: UInt32
    public var feature: DeviceHubFeature

    public init(requestId: UInt32, feature: DeviceHubFeature) {
        self.requestId = requestId
        self.feature = feature
    }

    public func encode() -> Data {
        var data = Data()
        data.appendBigEndian(requestId)
        data.append(feature.rawValue)
        return data
    }

    public static func decode(_ data: Data) -> FeatureStartRequest? {
        guard data.count == 5 else { return nil }
        let bytes = [UInt8](data)
        let requestId = UInt32(bigEndianBytes: bytes, at: 0)
        guard let feature = DeviceHubFeature(rawValue: bytes[4]) else { return nil }
        return FeatureStartRequest(requestId: requestId, feature: feature)
    }
}

/// Android → Mac status update for a Mac-initiated feature launch.
public struct FeatureStartStatus: Equatable, Sendable {
    public static let maxDetailBytes = 64

    public var requestId: UInt32
    public var feature: DeviceHubFeature
    public var status: FeatureStartStatusCode
    public var detail: String

    public init(
        requestId: UInt32,
        feature: DeviceHubFeature,
        status: FeatureStartStatusCode,
        detail: String = ""
    ) {
        self.requestId = requestId
        self.feature = feature
        self.status = status
        self.detail = detail
    }

    public func encode() -> Data {
        let utf8 = DeviceHubMessages.truncateUtf8(detail, maxBytes: Self.maxDetailBytes)
        var data = Data()
        data.appendBigEndian(requestId)
        data.append(feature.rawValue)
        data.append(status.rawValue)
        data.append(UInt8(utf8.count))
        data.append(utf8)
        return data
    }

    public static func decode(_ data: Data) -> FeatureStartStatus? {
        guard data.count >= 7 else { return nil }
        let bytes = [UInt8](data)
        let requestId = UInt32(bigEndianBytes: bytes, at: 0)
        guard let feature = DeviceHubFeature(rawValue: bytes[4]),
              let status = FeatureStartStatusCode(rawValue: bytes[5])
        else { return nil }
        let detailLen = Int(bytes[6])
        guard detailLen <= maxDetailBytes, bytes.count == 7 + detailLen else { return nil }
        let detail: String
        if detailLen == 0 {
            detail = ""
        } else {
            guard let parsed = String(
                bytes: bytes[7..<(7 + detailLen)],
                encoding: .utf8
            ) else { return nil }
            detail = parsed
        }
        return FeatureStartStatus(
            requestId: requestId,
            feature: feature,
            status: status,
            detail: detail
        )
    }
}

/// Android → Mac periodic hardware telemetry (model, form factor, battery, display).
public struct DeviceTelemetry: Equatable, Sendable {
    public static let maxModelBytes = 64

    public var formFactor: DeviceFormFactor
    /// Battery percentage `0...100`, or `nil` if unavailable.
    public var batteryPercent: Int?
    public var isCharging: Bool
    public var modelName: String
    /// Current display width in pixels (`0` if unreported by older clients).
    public var screenWidthPx: Int
    /// Current display height in pixels (`0` if unreported by older clients).
    public var screenHeightPx: Int
    /// Current display orientation (`portrait`, `landscape`, or `unknown`).
    public var orientation: DeviceOrientation

    public init(
        formFactor: DeviceFormFactor,
        batteryPercent: Int?,
        isCharging: Bool,
        modelName: String,
        screenWidthPx: Int = 0,
        screenHeightPx: Int = 0,
        orientation: DeviceOrientation = .unknown
    ) {
        self.formFactor = formFactor
        self.batteryPercent = batteryPercent.map { min(max($0, 0), 100) }
        self.isCharging = isCharging
        self.modelName = modelName
        self.screenWidthPx = max(0, min(screenWidthPx, Int(UInt16.max)))
        self.screenHeightPx = max(0, min(screenHeightPx, Int(UInt16.max)))
        self.orientation = orientation
    }

    public func encode() -> Data {
        let utf8 = DeviceHubMessages.truncateUtf8(modelName, maxBytes: Self.maxModelBytes)
        var data = Data()
        data.append(formFactor.rawValue)
        let rawBattery: UInt8 = batteryPercent.map { UInt8(min(max($0, 0), 100)) } ?? 0xFF
        data.append(rawBattery)
        data.append(isCharging ? 1 : 0)
        data.append(UInt8(utf8.count))
        data.append(utf8)
        data.appendBigEndian(UInt16(screenWidthPx))
        data.appendBigEndian(UInt16(screenHeightPx))
        data.append(orientation.rawValue)
        return data
    }

    public static func decode(_ data: Data) -> DeviceTelemetry? {
        guard data.count >= 4 else { return nil }
        let bytes = [UInt8](data)
        let formFactor = DeviceFormFactor(rawValue: bytes[0]) ?? .unknown
        let rawBattery = bytes[1]
        let batteryPercent: Int?
        if rawBattery == 0xFF {
            batteryPercent = nil
        } else if rawBattery <= 100 {
            batteryPercent = Int(rawBattery)
        } else {
            return nil
        }
        let isCharging = bytes[2] != 0
        let modelLen = Int(bytes[3])
        let baseLen = 4 + modelLen
        guard modelLen <= maxModelBytes,
              bytes.count == baseLen || bytes.count == baseLen + 5
        else { return nil }
        let modelName: String
        if modelLen == 0 {
            modelName = ""
        } else {
            guard let parsed = String(
                bytes: bytes[4..<baseLen],
                encoding: .utf8
            ) else { return nil }
            modelName = parsed
        }
        let widthPx: Int
        let heightPx: Int
        let orientation: DeviceOrientation
        if bytes.count == baseLen + 5 {
            widthPx = Int((UInt16(bytes[baseLen]) << 8) | UInt16(bytes[baseLen + 1]))
            heightPx = Int((UInt16(bytes[baseLen + 2]) << 8) | UInt16(bytes[baseLen + 3]))
            orientation = DeviceOrientation(rawValue: bytes[baseLen + 4]) ?? .unknown
        } else {
            widthPx = 0
            heightPx = 0
            orientation = .unknown
        }
        return DeviceTelemetry(
            formFactor: formFactor,
            batteryPercent: batteryPercent,
            isCharging: isCharging,
            modelName: modelName,
            screenWidthPx: widthPx,
            screenHeightPx: heightPx,
            orientation: orientation
        )
    }
}

/// Pure geometry calculator for the Devices Hub dynamic hardware bezel preview.
public struct DeviceBezelMetrics: Equatable, Sendable {
    public var screenWidth: Double
    public var screenHeight: Double
    public var bezelPadding: Double
    public var outerCornerRadius: Double
    public var innerCornerRadius: Double
    public var isPortrait: Bool

    public var outerWidth: Double { screenWidth + bezelPadding * 2 }
    public var outerHeight: Double { screenHeight + bezelPadding * 2 }

    public init(
        screenWidth: Double,
        screenHeight: Double,
        bezelPadding: Double,
        outerCornerRadius: Double,
        innerCornerRadius: Double,
        isPortrait: Bool
    ) {
        self.screenWidth = screenWidth
        self.screenHeight = screenHeight
        self.bezelPadding = bezelPadding
        self.outerCornerRadius = outerCornerRadius
        self.innerCornerRadius = innerCornerRadius
        self.isPortrait = isPortrait
    }

    /// Computes a realistic bezel sized to fit inside `maxWidth` × `maxHeight`,
    /// using real screen dimensions when available or standard phone (`9:19.5`)
    /// and tablet (`16:10`) fallback proportions.
    public static func compute(
        formFactor: DeviceFormFactor,
        screenWidthPx: Int,
        screenHeightPx: Int,
        orientation: DeviceOrientation,
        maxWidth: Double = 200,
        maxHeight: Double = 148
    ) -> DeviceBezelMetrics {
        let aspect = resolvedAspectRatio(
            formFactor: formFactor,
            screenWidthPx: screenWidthPx,
            screenHeightPx: screenHeightPx,
            orientation: orientation
        )
        let isPortrait = aspect < 1.0
        let bezelPadding: Double = formFactor == .phone ? 5.0 : 6.0
        let availW = max(24, maxWidth - bezelPadding * 2)
        let availH = max(24, maxHeight - bezelPadding * 2)

        let screenW: Double
        let screenH: Double
        if availW / availH > aspect {
            screenH = availH
            screenW = availH * aspect
        } else {
            screenW = availW
            screenH = availW / aspect
        }

        let outerCorner: Double = formFactor == .phone ? 18.0 : 13.0
        let innerCorner: Double = max(6.0, outerCorner - bezelPadding * 0.85)
        return DeviceBezelMetrics(
            screenWidth: screenW.rounded(),
            screenHeight: screenH.rounded(),
            bezelPadding: bezelPadding,
            outerCornerRadius: outerCorner,
            innerCornerRadius: innerCorner,
            isPortrait: isPortrait
        )
    }

    /// Returns width/height ratio clamped to sensible hardware bounds (`0.40 ... 2.50`).
    public static func resolvedAspectRatio(
        formFactor: DeviceFormFactor,
        screenWidthPx: Int,
        screenHeightPx: Int,
        orientation: DeviceOrientation
    ) -> Double {
        if screenWidthPx > 0, screenHeightPx > 0 {
            let shortSide = Double(min(screenWidthPx, screenHeightPx))
            let longSide = Double(max(screenWidthPx, screenHeightPx))
            let raw: Double
            switch orientation {
            case .portrait:
                raw = shortSide / longSide
            case .landscape:
                raw = longSide / shortSide
            case .unknown:
                raw = Double(screenWidthPx) / Double(screenHeightPx)
            }
            return min(max(raw, 0.40), 2.50)
        }
        switch formFactor {
        case .phone:
            return orientation == .landscape ? (19.5 / 9.0) : (9.0 / 19.5)
        case .tablet, .unknown:
            return orientation == .portrait ? (10.0 / 16.0) : (16.0 / 10.0)
        }
    }
}

/// ControlMessage factories for capability `0x0040`.
public enum DeviceHubMessages {
    public static let capabilityId = ControlCapabilityId.deviceHub
    public static let revision: UInt8 = 1

    public static func featureStartRequest(
        _ request: FeatureStartRequest
    ) -> ControlMessage {
        ControlMessage(
            flags: [],
            capabilityId: capabilityId,
            messageType: DeviceHubMessageType.featureStartRequest,
            streamId: 0,
            body: request.encode()
        )
    }

    public static func featureStartStatus(
        _ status: FeatureStartStatus
    ) -> ControlMessage {
        ControlMessage(
            flags: [],
            capabilityId: capabilityId,
            messageType: DeviceHubMessageType.featureStartStatus,
            streamId: 0,
            body: status.encode()
        )
    }

    public static func deviceTelemetry(
        _ telemetry: DeviceTelemetry
    ) -> ControlMessage {
        ControlMessage(
            flags: [],
            capabilityId: capabilityId,
            messageType: DeviceHubMessageType.deviceTelemetry,
            streamId: 0,
            body: telemetry.encode()
        )
    }

    static func truncateUtf8(_ text: String, maxBytes: Int) -> Data {
        var out = Data()
        for scalar in text.unicodeScalars {
            let bytes = Data(String(scalar).utf8)
            if out.count + bytes.count > maxBytes { break }
            out.append(bytes)
        }
        return out
    }
}
