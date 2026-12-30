import Foundation

/// Message type IDs for capability `0x0031 REVERSE_CAST_INPUT` (Spec 025).
public enum ReverseCastInputMessageType {
    public static let controlState: UInt16 = 0x01
    public static let pointerEvent: UInt16 = 0x02
    public static let keyEvent: UInt16 = 0x03
    public static let navAction: UInt16 = 0x04
}

public enum ReverseCastInputMode: UInt8, Equatable, Sendable {
    case off = 0
    case standard = 1
    case enhanced = 2
    case needsPermission = 3

    public var isInteractive: Bool {
        self == .standard || self == .enhanced
    }
}

public enum ReverseCastInputReason: UInt8, Equatable, Sendable {
    case user = 0
    case fallback = 1
    case castInactive = 2
}

public struct CastControlState: Equatable, Sendable {
    public let mode: ReverseCastInputMode
    public let reason: ReverseCastInputReason

    public init(mode: ReverseCastInputMode, reason: ReverseCastInputReason) {
        self.mode = mode
        self.reason = reason
    }

    public func encode() -> Data {
        Data([mode.rawValue, reason.rawValue])
    }

    public static func decode(_ data: Data) -> CastControlState? {
        guard data.count >= 2 else { return nil }
        let bytes = [UInt8](data)
        guard let mode = ReverseCastInputMode(rawValue: bytes[0]),
              let reason = ReverseCastInputReason(rawValue: bytes[1])
        else { return nil }
        return CastControlState(mode: mode, reason: reason)
    }
}

public enum ReverseCastPointerAction: UInt8, Equatable, Sendable {
    case down = 0
    case move = 1
    case up = 2
    case cancel = 3
    case scroll = 4
}

public struct CastPointerEvent: Equatable, Sendable {
    public let action: ReverseCastPointerAction
    public let normX: UInt16
    public let normY: UInt16
    public let deltaX: Int16
    public let deltaY: Int16
    public let timestampMs: UInt32

    public init(
        action: ReverseCastPointerAction,
        normX: UInt16,
        normY: UInt16,
        deltaX: Int16,
        deltaY: Int16,
        timestampMs: UInt32
    ) {
        self.action = action
        self.normX = normX
        self.normY = normY
        self.deltaX = deltaX
        self.deltaY = deltaY
        self.timestampMs = timestampMs
    }

    public func encode() -> Data {
        var data = Data(capacity: 13)
        data.append(action.rawValue)
        appendU16(normX, to: &data)
        appendU16(normY, to: &data)
        appendU16(UInt16(bitPattern: deltaX), to: &data)
        appendU16(UInt16(bitPattern: deltaY), to: &data)
        appendU32(timestampMs, to: &data)
        return data
    }

    public static func decode(_ data: Data) -> CastPointerEvent? {
        guard data.count >= 13 else { return nil }
        let bytes = [UInt8](data)
        guard let action = ReverseCastPointerAction(rawValue: bytes[0]) else { return nil }
        return CastPointerEvent(
            action: action,
            normX: readU16(bytes, at: 1),
            normY: readU16(bytes, at: 3),
            deltaX: Int16(bitPattern: readU16(bytes, at: 5)),
            deltaY: Int16(bitPattern: readU16(bytes, at: 7)),
            timestampMs: readU32(bytes, at: 9)
        )
    }
}

public enum ReverseCastKeyAction: UInt8, Equatable, Sendable {
    case down = 0
    case up = 1
    case text = 2
}

public enum ReverseCastLogicalKey: UInt16, Equatable, Sendable {
    case none = 0
    case enter = 1
    case backspace = 2
    case tab = 3
    case escape = 4
    case arrowUp = 5
    case arrowDown = 6
    case arrowLeft = 7
    case arrowRight = 8
    case deleteForward = 9
    case space = 10
}

public struct CastKeyEvent: Equatable, Sendable {
    public let action: ReverseCastKeyAction
    public let logicalKey: ReverseCastLogicalKey
    public let modifiers: UInt8
    public let text: String

    public init(
        action: ReverseCastKeyAction,
        logicalKey: ReverseCastLogicalKey,
        modifiers: UInt8,
        text: String
    ) {
        self.action = action
        self.logicalKey = logicalKey
        self.modifiers = modifiers
        self.text = text
    }

    public func encode() -> Data? {
        let utf8 = Data(text.utf8)
        guard utf8.count <= 1024 else { return nil }
        var data = Data(capacity: 6 + utf8.count)
        data.append(action.rawValue)
        appendU16(logicalKey.rawValue, to: &data)
        data.append(modifiers)
        appendU16(UInt16(utf8.count), to: &data)
        data.append(utf8)
        return data
    }

    public static func decode(_ data: Data) -> CastKeyEvent? {
        guard data.count >= 6 else { return nil }
        let bytes = [UInt8](data)
        guard let action = ReverseCastKeyAction(rawValue: bytes[0]),
              let key = ReverseCastLogicalKey(rawValue: readU16(bytes, at: 1))
        else { return nil }
        let mods = bytes[3]
        let len = Int(readU16(bytes, at: 4))
        guard data.count >= 6 + len else { return nil }
        let textBytes = Data(bytes[6..<(6 + len)])
        guard let text = String(data: textBytes, encoding: .utf8) else { return nil }
        return CastKeyEvent(action: action, logicalKey: key, modifiers: mods, text: text)
    }
}

public enum ReverseCastNavActionType: UInt8, Equatable, Sendable {
    case back = 1
    case home = 2
    case recents = 3
    case notifications = 4
}

public struct CastNavAction: Equatable, Sendable {
    public let action: ReverseCastNavActionType

    public init(action: ReverseCastNavActionType) {
        self.action = action
    }

    public func encode() -> Data {
        Data([action.rawValue])
    }

    public static func decode(_ data: Data) -> CastNavAction? {
        guard let first = data.first,
              let action = ReverseCastNavActionType(rawValue: first)
        else { return nil }
        return CastNavAction(action: action)
    }
}

private func appendU16(_ value: UInt16, to data: inout Data) {
    data.append(UInt8((value >> 8) & 0xFF))
    data.append(UInt8(value & 0xFF))
}

private func appendU32(_ value: UInt32, to data: inout Data) {
    data.append(UInt8((value >> 24) & 0xFF))
    data.append(UInt8((value >> 16) & 0xFF))
    data.append(UInt8((value >> 8) & 0xFF))
    data.append(UInt8(value & 0xFF))
}

private func readU16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
    (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
}

private func readU32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
    (UInt32(bytes[offset]) << 24)
        | (UInt32(bytes[offset + 1]) << 16)
        | (UInt32(bytes[offset + 2]) << 8)
        | UInt32(bytes[offset + 3])
}
