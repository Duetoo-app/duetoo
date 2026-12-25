import Foundation

/// Message type IDs for capability `0x0032 SHARED_KM` (Spec 026).
public enum SharedKmMessageType {
    public static let kmState: UInt16 = 0x01
    public static let kmEnter: UInt16 = 0x02
    public static let kmLeave: UInt16 = 0x03
    public static let kmPointer: UInt16 = 0x04
    public static let kmKey: UInt16 = 0x05
    public static let kmNav: UInt16 = 0x06
}

public enum SharedKmMode: UInt8, Equatable, Sendable {
    case off = 0
    case readyStandard = 1
    case readyEnhanced = 2
    case needsPermission = 3

    public var isReady: Bool {
        self == .readyStandard || self == .readyEnhanced
    }
}

public enum SharedKmStateReason: UInt8, Equatable, Sendable {
    case user = 0
    case fallback = 1
    case displayActive = 2
    case screenLocked = 3
}

public struct SharedKmState: Equatable, Sendable {
    public let mode: SharedKmMode
    public let reason: SharedKmStateReason

    public init(mode: SharedKmMode, reason: SharedKmStateReason) {
        self.mode = mode
        self.reason = reason
    }

    public func encode() -> Data {
        Data([mode.rawValue, reason.rawValue])
    }

    public static func decode(_ data: Data) -> SharedKmState? {
        guard data.count >= 2 else { return nil }
        let bytes = [UInt8](data)
        guard let mode = SharedKmMode(rawValue: bytes[0]),
              let reason = SharedKmStateReason(rawValue: bytes[1])
        else { return nil }
        return SharedKmState(mode: mode, reason: reason)
    }
}

public enum SharedKmEdge: UInt8, Equatable, Sendable {
    case left = 0
    case right = 1
    case top = 2
    case bottom = 3

    public var opposite: SharedKmEdge {
        switch self {
        case .left: return .right
        case .right: return .left
        case .top: return .bottom
        case .bottom: return .top
        }
    }
}

public enum SharedKmLeaveReason: UInt8, Equatable, Sendable {
    case edgeReturn = 0
    case hotkey = 1
    case disconnect = 2
    case screenLocked = 3
    case watchdog = 4
}

public struct SharedKmEnter: Equatable, Sendable {
    public let edge: SharedKmEdge
    public let entryNorm: UInt16
    public let cursorVisible: Bool

    public init(edge: SharedKmEdge, entryNorm: UInt16, cursorVisible: Bool = true) {
        self.edge = edge
        self.entryNorm = entryNorm
        self.cursorVisible = cursorVisible
    }

    public func encode() -> Data {
        var data = Data(capacity: 4)
        data.append(edge.rawValue)
        appendU16(entryNorm, to: &data)
        data.append(cursorVisible ? 1 : 0)
        return data
    }

    public static func decode(_ data: Data) -> SharedKmEnter? {
        guard data.count >= 4 else { return nil }
        let bytes = [UInt8](data)
        guard let edge = SharedKmEdge(rawValue: bytes[0]) else { return nil }
        return SharedKmEnter(
            edge: edge,
            entryNorm: readU16(bytes, at: 1),
            cursorVisible: bytes[3] != 0
        )
    }
}

public struct SharedKmLeave: Equatable, Sendable {
    public let edge: SharedKmEdge
    public let exitNorm: UInt16
    public let reason: SharedKmLeaveReason

    public init(edge: SharedKmEdge, exitNorm: UInt16, reason: SharedKmLeaveReason) {
        self.edge = edge
        self.exitNorm = exitNorm
        self.reason = reason
    }

    public func encode() -> Data {
        var data = Data(capacity: 4)
        data.append(edge.rawValue)
        appendU16(exitNorm, to: &data)
        data.append(reason.rawValue)
        return data
    }

    public static func decode(_ data: Data) -> SharedKmLeave? {
        guard data.count >= 4 else { return nil }
        let bytes = [UInt8](data)
        guard let edge = SharedKmEdge(rawValue: bytes[0]),
              let reason = SharedKmLeaveReason(rawValue: bytes[3])
        else { return nil }
        return SharedKmLeave(
            edge: edge,
            exitNorm: readU16(bytes, at: 1),
            reason: reason
        )
    }
}

public enum SharedKmPointerAction: UInt8, Equatable, Sendable {
    case move = 0
    case down = 1
    case up = 2
    case cancel = 3
    case scroll = 4
    case rightClick = 5
}

public struct SharedKmPointerEvent: Equatable, Sendable {
    public let action: SharedKmPointerAction
    public let normX: UInt16
    public let normY: UInt16
    public let deltaX: Int16
    public let deltaY: Int16
    public let timestampMs: UInt32

    public init(
        action: SharedKmPointerAction,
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

    public static func decode(_ data: Data) -> SharedKmPointerEvent? {
        guard data.count >= 13 else { return nil }
        let bytes = [UInt8](data)
        guard let action = SharedKmPointerAction(rawValue: bytes[0]) else { return nil }
        return SharedKmPointerEvent(
            action: action,
            normX: readU16(bytes, at: 1),
            normY: readU16(bytes, at: 3),
            deltaX: Int16(bitPattern: readU16(bytes, at: 5)),
            deltaY: Int16(bitPattern: readU16(bytes, at: 7)),
            timestampMs: readU32(bytes, at: 9)
        )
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
