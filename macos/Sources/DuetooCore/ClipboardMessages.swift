import Foundation

/// CLIPBOARD capability message types (Spec 022, id `0x0011`).
public enum ClipboardMessageType {
    public static let state: UInt16 = 1
    public static let text: UInt16 = 2
    public static let result: UInt16 = 3
}

/// Result codes for `CLIP_RESULT` (Spec 022 §2.2).
public enum ClipboardResultCode: UInt8, Equatable, Sendable {
    case applied = 0
    case notAccepting = 1
    case duplicate = 2
    case superseded = 3
    case tooLarge = 4
    case invalid = 5
    case rateLimited = 6
    case writeFailed = 7
    case unavailable = 8
}

/// Consent / availability bits announced in `CLIP_STATE`.
public struct ClipboardStateBits: OptionSet, Equatable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue & 0x03
    }

    public static let sending = ClipboardStateBits(rawValue: 1)
    public static let accepting = ClipboardStateBits(rawValue: 2)
}

/// Hard limits and CAPS params for CLIPBOARD revision 1.
public enum ClipboardLimits {
    public static let hardMaxTextBytes = 32_000
    /// Max UTF-8 text bytes that fit in an interactive (stream 0) body:
    /// 4,096 − 8 (`clipId`) − 1 (`flags`).
    public static let inlineTextMaxBytes = 4_087
    public static let defaultMaxTextBytes = 32_000
    public static let paramsTlvTypeMaxText: UInt8 = 0x01
}

/// Decoded / encoded CLIPBOARD bodies.
public enum ClipboardMessages {
    public static func encodeState(_ bits: ClipboardStateBits) -> Data {
        Data([bits.rawValue])
    }

    public static func decodeState(_ body: Data) -> ClipboardStateBits? {
        guard body.count == 1 else { return nil }
        return ClipboardStateBits(rawValue: body[body.startIndex])
    }

    public static func encodeText(
        clipId: UInt64,
        flags: UInt8,
        text: Data
    ) -> Data {
        var data = Data()
        data.appendBigEndian(clipId)
        data.append(flags & 0x01)
        data.append(text)
        return data
    }

    public static func decodeText(
        _ body: Data
    ) -> (clipId: UInt64, flags: UInt8, text: Data)? {
        guard body.count >= 9 else { return nil }
        let bytes = [UInt8](body)
        let clipId = UInt64(bigEndianBytes: bytes, at: 0)
        let flags = bytes[8] & 0x01
        return (clipId, flags, Data(bytes[9...]))
    }

    public static func encodeResult(
        clipId: UInt64,
        result: ClipboardResultCode
    ) -> Data {
        var data = Data()
        data.appendBigEndian(clipId)
        data.append(result.rawValue)
        return data
    }

    public static func decodeResult(
        _ body: Data
    ) -> (clipId: UInt64, result: ClipboardResultCode)? {
        guard body.count == 9 else { return nil }
        let bytes = [UInt8](body)
        let clipId = UInt64(bigEndianBytes: bytes, at: 0)
        guard let result = ClipboardResultCode(rawValue: bytes[8]) else {
            return nil
        }
        return (clipId, result)
    }

    /// True when text length requires a flow-controlled stream.
    public static func requiresStream(textByteCount: Int) -> Bool {
        textByteCount > ClipboardLimits.inlineTextMaxBytes
    }

    /// Build a `ControlMessage` for `CLIP_TEXT` (stream id set by caller for large).
    public static func controlText(
        clipId: UInt64,
        flags: UInt8,
        text: Data,
        streamId: UInt32
    ) -> ControlMessage {
        let body = encodeText(clipId: clipId, flags: flags, text: text)
        var messageFlags: ControlFlags = []
        if streamId != 0 {
            messageFlags = [.flowControlled, .endStream]
        }
        return ControlMessage(
            flags: messageFlags,
            capabilityId: ControlCapabilityId.clipboard,
            messageType: ClipboardMessageType.text,
            streamId: streamId,
            body: body
        )
    }

    public static func controlState(_ bits: ClipboardStateBits) -> ControlMessage {
        ControlMessage(
            capabilityId: ControlCapabilityId.clipboard,
            messageType: ClipboardMessageType.state,
            body: encodeState(bits)
        )
    }

    public static func controlResult(
        clipId: UInt64,
        result: ClipboardResultCode,
        streamId: UInt32
    ) -> ControlMessage {
        ControlMessage(
            capabilityId: ControlCapabilityId.clipboard,
            messageType: ClipboardMessageType.result,
            streamId: streamId,
            body: encodeResult(clipId: clipId, result: result)
        )
    }
}

/// CAPS params TLV for CLIPBOARD (`maxTextBytes`).
public enum ClipboardParams {
    public static func encode(
        maxTextBytes: UInt32 = UInt32(ClipboardLimits.defaultMaxTextBytes)
    ) -> Data {
        let capped = min(maxTextBytes, UInt32(ClipboardLimits.hardMaxTextBytes))
        var data = Data([ClipboardLimits.paramsTlvTypeMaxText, 4])
        data.appendBigEndian(capped)
        return data
    }

    /// Peer-advertised accept limit, capped by the hard max. Empty/unknown ⇒ default.
    public static func decodeMaxTextBytes(_ params: Data) -> Int {
        let bytes = [UInt8](params)
        var offset = 0
        var found: UInt32?
        while offset + 2 <= bytes.count {
            let type = bytes[offset]
            let length = Int(bytes[offset + 1])
            offset += 2
            guard offset + length <= bytes.count else { break }
            if type == ClipboardLimits.paramsTlvTypeMaxText, length == 4 {
                found = UInt32(bigEndianBytes: bytes, at: offset)
            }
            offset += length
        }
        let value = found ?? UInt32(ClipboardLimits.defaultMaxTextBytes)
        return Int(min(value, UInt32(ClipboardLimits.hardMaxTextBytes)))
    }

    public static var descriptor: CapabilityDescriptor {
        CapabilityDescriptor(
            id: ControlCapabilityId.clipboard,
            maxRevision: 1,
            roles: [.send, .receive],
            params: encode(),
            priority: .interactive
        )
    }
}

extension UInt64 {
    init(bigEndianBytes bytes: [UInt8], at offset: Int) {
        var value: UInt64 = 0
        for index in 0..<8 {
            value = (value << 8) | UInt64(bytes[offset + index])
        }
        self = value
    }
}
