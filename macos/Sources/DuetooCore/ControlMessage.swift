import Foundation

/// Message header flags (Spec 029 section 2.2). Reserved bits are ignored.
public struct ControlFlags: OptionSet, Equatable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue & Self.knownMask
    }

    static let knownMask: UInt8 = 0x0F

    public static let endStream = ControlFlags(rawValue: 1)
    public static let flowControlled = ControlFlags(rawValue: 2)
    public static let mustUnderstand = ControlFlags(rawValue: 4)
    public static let realtime = ControlFlags(rawValue: 8)
}

/// Core message types (capability 1).
public enum CoreMessageType {
    public static let caps: UInt16 = 1
    public static let ping: UInt16 = 2
    public static let pong: UInt16 = 3
    public static let error: UInt16 = 4
    public static let credit: UInt16 = 5
    public static let streamReset: UInt16 = 6
    public static let streamClose: UInt16 = 7
}

/// Stream id parity: the host opens even ids, the device odd ids.
public enum ControlStreamId {
    public static func isHostInitiated(_ id: UInt32) -> Bool {
        id != 0 && id % 2 == 0
    }

    public static func isDeviceInitiated(_ id: UInt32) -> Bool {
        id % 2 == 1
    }
}

/// Outcome of parsing one decrypted CTRL plaintext.
public enum ControlMessageDecode: Equatable, Sendable {
    case message(ControlMessage)
    case unsupportedRevision(UInt8)
    case malformed
}

/// One message inside a CTRL record (Spec 029 section 2.2).
public struct ControlMessage: Equatable, Sendable {
    public static let headerVersion: UInt8 = 1
    public static let headerSize = 10
    public static let maxBody = ControlRecord.maxPlaintext - headerSize

    public var flags: ControlFlags
    public var capabilityId: UInt16
    public var messageType: UInt16
    public var streamId: UInt32
    public var body: Data

    public init(
        flags: ControlFlags = [],
        capabilityId: UInt16,
        messageType: UInt16,
        streamId: UInt32 = 0,
        body: Data = Data()
    ) {
        self.flags = flags
        self.capabilityId = capabilityId
        self.messageType = messageType
        self.streamId = streamId
        self.body = body
    }

    public func encode() -> Data {
        var data = Data([Self.headerVersion, flags.rawValue])
        data.appendBigEndian(capabilityId)
        data.appendBigEndian(messageType)
        data.appendBigEndian(streamId)
        data.append(body)
        return data
    }

    public static func decode(_ plaintext: Data) -> ControlMessageDecode {
        let bytes = [UInt8](plaintext)
        guard bytes.count >= headerSize,
              bytes.count <= ControlRecord.maxPlaintext
        else { return .malformed }
        guard bytes[0] == headerVersion else {
            return .unsupportedRevision(bytes[0])
        }
        return .message(ControlMessage(
            flags: ControlFlags(rawValue: bytes[1]),
            capabilityId: UInt16(bytes[2]) << 8 | UInt16(bytes[3]),
            messageType: UInt16(bytes[4]) << 8 | UInt16(bytes[5]),
            streamId: UInt32(bigEndianBytes: bytes, at: 6),
            body: Data(bytes[headerSize...])
        ))
    }
}

/// Body of a core `ERROR`.
public struct ControlErrorBody: Equatable, Sendable {
    public static let maxDetail = 64

    public var code: UInt16
    public var refCapability: UInt16
    public var refType: UInt16
    public var detail: String

    public init(
        code: UInt16,
        refCapability: UInt16,
        refType: UInt16,
        detail: String
    ) {
        self.code = code
        self.refCapability = refCapability
        self.refType = refType
        self.detail = detail
    }

    public func encode() -> Data {
        var data = Data()
        data.appendBigEndian(code)
        data.appendBigEndian(refCapability)
        data.appendBigEndian(refType)
        let text = Self.truncated(detail)
        data.append(UInt8(text.count))
        data.append(text)
        return data
    }

    public static func decode(_ body: Data) -> ControlErrorBody? {
        let bytes = [UInt8](body)
        guard bytes.count >= 7 else { return nil }
        let length = Int(bytes[6])
        guard length <= maxDetail, bytes.count == 7 + length,
              let text = String(
                  data: Data(bytes[7...]),
                  encoding: .utf8
              )
        else { return nil }
        return ControlErrorBody(
            code: UInt16(bytes[0]) << 8 | UInt16(bytes[1]),
            refCapability: UInt16(bytes[2]) << 8 | UInt16(bytes[3]),
            refType: UInt16(bytes[4]) << 8 | UInt16(bytes[5]),
            detail: text
        )
    }

    private static func truncated(_ text: String) -> Data {
        var data = Data()
        for character in text {
            let encoded = Data(String(character).utf8)
            if data.count + encoded.count > maxDetail { break }
            data.append(encoded)
        }
        return data
    }
}

/// Readers for the fixed bodies of core messages.
public enum ControlCoreBody {
    public static func token(_ body: Data) -> UInt32? {
        body.count == 4 ? UInt32(bigEndianBytes: [UInt8](body), at: 0) : nil
    }

    /// Credit in 1 ... 2^31 - 1.
    public static func credit(_ body: Data) -> UInt32? {
        guard let value = token(body), (1...0x7FFF_FFFF).contains(value) else {
            return nil
        }
        return value
    }

    public static func code(_ body: Data) -> UInt16? {
        let bytes = [UInt8](body)
        guard bytes.count == 2 else { return nil }
        return UInt16(bytes[0]) << 8 | UInt16(bytes[1])
    }
}

extension ControlMessage {
    public static func ping(token: UInt32) -> ControlMessage {
        core(CoreMessageType.ping, body: bigEndian(token))
    }

    public static func pong(token: UInt32) -> ControlMessage {
        core(CoreMessageType.pong, body: bigEndian(token))
    }

    public static func credit(streamId: UInt32, bytes: UInt32) -> ControlMessage {
        core(CoreMessageType.credit, streamId: streamId, body: bigEndian(bytes))
    }

    public static func streamReset(
        streamId: UInt32,
        code: UInt16
    ) -> ControlMessage {
        var body = Data()
        body.appendBigEndian(code)
        return core(CoreMessageType.streamReset, streamId: streamId, body: body)
    }

    public static func streamClose(streamId: UInt32) -> ControlMessage {
        core(CoreMessageType.streamClose, streamId: streamId)
    }

    public static func error(
        code: UInt16,
        refCapability: UInt16,
        refType: UInt16,
        streamId: UInt32,
        detail: String
    ) -> ControlMessage {
        let body = ControlErrorBody(
            code: code,
            refCapability: refCapability,
            refType: refType,
            detail: detail
        )
        return core(
            CoreMessageType.error,
            streamId: streamId,
            body: body.encode()
        )
    }

    private static func core(
        _ type: UInt16,
        streamId: UInt32 = 0,
        body: Data = Data()
    ) -> ControlMessage {
        ControlMessage(
            flags: [.mustUnderstand],
            capabilityId: ControlCapabilityId.core,
            messageType: type,
            streamId: streamId,
            body: body
        )
    }

    private static func bigEndian(_ value: UInt32) -> Data {
        var data = Data()
        data.appendBigEndian(value)
        return data
    }
}
