import Foundation

public struct TouchEvent: Equatable {
    public enum EventType: UInt8, Equatable {
        case down = 0
        case move = 1
        case up = 2
        case scroll = 3
        case rightDown = 4
        case rightUp = 5
        case pinch = 6
    }

    public var type: EventType
    public var x: Double
    public var y: Double
    public var pressure: Double

    public init(type: EventType, x: Double, y: Double, pressure: Double) {
        self.type = type
        self.x = x
        self.y = y
        self.pressure = pressure
    }
}

public struct TouchParse: Equatable {
    public var events: [TouchEvent]
    public var leftover: Data
}

public enum TouchPackets {
    public static let size = 13
    /// Max abs SCROLL `y` / PINCH `pressure` accepted (avoids Int32 trap).
    public static let maxScrollDelta: Double = 1_000_000

    public static func parse(_ data: Data) -> TouchParse {
        let bytes = [UInt8](data)
        var events: [TouchEvent] = []
        var offset = 0
        while offset + size <= bytes.count {
            let typeByte = bytes[offset]
            let x = readFloat(bytes, offset + 1)
            let y = readFloat(bytes, offset + 5)
            let pressure = readFloat(bytes, offset + 9)
            offset += size
            guard let type = TouchEvent.EventType(rawValue: typeByte) else {
                continue
            }
            guard coordinatesValid(type: type, x: x, y: y, pressure: pressure) else {
                continue
            }
            let clamped = clampAxes(type: type, x: x, y: y, pressure: pressure)
            events.append(TouchEvent(
                type: type,
                x: Double(clamped.x),
                y: Double(clamped.y),
                pressure: Double(clamped.pressure)
            ))
        }
        return TouchParse(events: events, leftover: Data(bytes[offset...]))
    }

    private struct ClampedAxes {
        var x: Float
        var y: Float
        var pressure: Float
    }

    /// SCROLL may carry a signed delta in `y` outside 0…1 (Spec 018 / M3).
    /// PINCH keeps centroid in x,y and signed scale delta in pressure.
    private static func coordinatesValid(
        type: TouchEvent.EventType,
        x: Float,
        y: Float,
        pressure: Float
    ) -> Bool {
        guard x.isFinite, y.isFinite, pressure.isFinite else { return false }
        switch type {
        case .scroll:
            return true
        case .down, .move, .up, .rightDown, .rightUp, .pinch:
            return x >= 0 && x <= 1 && y >= 0 && y <= 1
        }
    }

    private static func clampAxes(
        type: TouchEvent.EventType,
        x: Float,
        y: Float,
        pressure: Float
    ) -> ClampedAxes {
        let limit = Float(maxScrollDelta)
        switch type {
        case .scroll:
            return ClampedAxes(
                x: x,
                y: min(max(y, -limit), limit),
                pressure: pressure
            )
        case .pinch:
            return ClampedAxes(
                x: x,
                y: y,
                pressure: min(max(pressure, -limit), limit)
            )
        case .down, .move, .up, .rightDown, .rightUp:
            return ClampedAxes(x: x, y: y, pressure: pressure)
        }
    }

    private static func readFloat(_ bytes: [UInt8], _ offset: Int) -> Float {
        let bits = (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
        return Float(bitPattern: bits)
    }
}
