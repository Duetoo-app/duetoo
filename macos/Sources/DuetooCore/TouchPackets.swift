import Foundation

public struct TouchEvent: Equatable {
    public enum EventType: UInt8, Equatable {
        case down = 0
        case move = 1
        case up = 2
        case scroll = 3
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
            guard let type = TouchEvent.EventType(rawValue: typeByte),
                  x >= 0, x <= 1, y >= 0, y <= 1 else {
                continue
            }
            events.append(TouchEvent(
                type: type,
                x: Double(x),
                y: Double(y),
                pressure: Double(pressure)
            ))
        }
        return TouchParse(events: events, leftover: Data(bytes[offset...]))
    }

    private static func readFloat(_ bytes: [UInt8], _ offset: Int) -> Float {
        let bits = (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
        return Float(bitPattern: bits)
    }
}
