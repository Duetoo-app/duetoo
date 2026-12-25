import Foundation

/// Message type ids under capability `0x0034 PEN_STYLUS` (Spec 028).
public enum PenStylusMessageType {
    public static let penEvent: UInt16 = 0x0001
    public static let penConfig: UInt16 = 0x0002
}

/// Stylus action over `0x0034 PEN_STYLUS`.
public enum PenAction: UInt8, Equatable, Sendable {
    case hoverEnter = 0
    case hoverMove = 1
    case hoverExit = 2
    case down = 3
    case move = 4
    case up = 5
    case cancel = 6

    public var isContact: Bool {
        self == .down || self == .move
    }

    public var isHover: Bool {
        self == .hoverEnter || self == .hoverMove
    }
}

/// Active stylus tool tip.
public enum PenToolType: UInt8, Equatable, Sendable {
    case pen = 0
    case eraser = 1
}

/// Barrel button bitmask for `PenEvent.buttons`.
public enum PenButtonMask {
    public static let primaryBarrel: UInt8 = 0x01
    public static let secondaryBarrel: UInt8 = 0x02
}

/// Feature flags advertised in `0x0034` TLV `0x01`.
public enum PenFeatureMask {
    public static let pressure: UInt8 = 0x01
    public static let tilt: UInt8 = 0x02
    public static let hover: UInt8 = 0x04
    public static let eraser: UInt8 = 0x08
    public static let all: UInt8 = pressure | tilt | hover | eraser
}

/// One stylus sample sent from Android to Host (`0x0001 PEN_EVENT`, 15 bytes big-endian).
public struct PenEvent: Equatable, Sendable {
    public static let wireSize = 15

    public var action: PenAction
    public var toolType: PenToolType
    public var buttons: UInt8
    public var normX: UInt16
    public var normY: UInt16
    public var pressure: UInt16
    public var tiltX: Int8
    public var tiltY: Int8
    public var timestampMs: UInt32

    public init(
        action: PenAction,
        toolType: PenToolType,
        buttons: UInt8 = 0,
        normX: UInt16,
        normY: UInt16,
        pressure: UInt16,
        tiltX: Int8,
        tiltY: Int8,
        timestampMs: UInt32
    ) {
        self.action = action
        self.toolType = toolType
        self.buttons = buttons
        self.normX = normX
        self.normY = normY
        self.pressure = pressure
        self.tiltX = max(-90, min(90, tiltX))
        self.tiltY = max(-90, min(90, tiltY))
        self.timestampMs = timestampMs
    }

    public var normalizedX: Double {
        Double(normX) / Double(UInt16.max)
    }

    public var normalizedY: Double {
        Double(normY) / Double(UInt16.max)
    }

    /// Linear 0.0...1.0 pressure passthrough (Spec 028 D4=A).
    public var normalizedPressure: Double {
        Double(pressure) / Double(UInt16.max)
    }

    /// Tilt X normalized to -1.0...1.0 for CoreGraphics `tabletEventTiltX`.
    public var normalizedTiltX: Double {
        Double(tiltX) / 90.0
    }

    /// Tilt Y normalized to -1.0...1.0 for CoreGraphics `tabletEventTiltY`.
    public var normalizedTiltY: Double {
        Double(tiltY) / 90.0
    }

    public func encode() -> Data {
        var data = Data()
        data.reserveCapacity(Self.wireSize)
        data.append(action.rawValue)
        data.append(toolType.rawValue)
        data.append(buttons)
        data.appendBigEndian(normX)
        data.appendBigEndian(normY)
        data.appendBigEndian(pressure)
        data.append(UInt8(bitPattern: tiltX))
        data.append(UInt8(bitPattern: tiltY))
        data.appendBigEndian(timestampMs)
        return data
    }

    public static func decode(_ data: Data) -> PenEvent? {
        guard data.count == wireSize else { return nil }
        let bytes = [UInt8](data)
        guard let action = PenAction(rawValue: bytes[0]),
              let toolType = PenToolType(rawValue: bytes[1])
        else { return nil }
        let tiltX = Int8(bitPattern: bytes[9])
        let tiltY = Int8(bitPattern: bytes[10])
        guard (-90...90).contains(tiltX), (-90...90).contains(tiltY) else {
            return nil
        }
        return PenEvent(
            action: action,
            toolType: toolType,
            buttons: bytes[2],
            normX: UInt16(bytes[3]) << 8 | UInt16(bytes[4]),
            normY: UInt16(bytes[5]) << 8 | UInt16(bytes[6]),
            pressure: UInt16(bytes[7]) << 8 | UInt16(bytes[8]),
            tiltX: tiltX,
            tiltY: tiltY,
            timestampMs: UInt32(bigEndianBytes: bytes, at: 11)
        )
    }
}

/// Host → Android configuration message (`0x0002 PEN_CONFIG`, 2 bytes).
public struct PenConfig: Equatable, Sendable {
    public static let wireSize = 2

    public var enabled: Bool
    public var palmRejection: Bool

    public init(enabled: Bool, palmRejection: Bool) {
        self.enabled = enabled
        self.palmRejection = palmRejection
    }

    public func encode() -> Data {
        Data([enabled ? 1 : 0, palmRejection ? 1 : 0])
    }

    public static func decode(_ data: Data) -> PenConfig? {
        guard data.count == wireSize else { return nil }
        let bytes = [UInt8](data)
        guard bytes[0] <= 1, bytes[1] <= 1 else { return nil }
        return PenConfig(enabled: bytes[0] == 1, palmRejection: bytes[1] == 1)
    }
}
