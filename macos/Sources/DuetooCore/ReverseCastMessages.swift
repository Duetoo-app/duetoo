// swiftlint:disable file_length
import Foundation

/// Message types for capability `0x0030` (Spec 024 §3.3).
public enum ReverseCastMessageType {
    public static let request: UInt16 = 0x0001
    public static let accept: UInt16 = 0x0002
    public static let decline: UInt16 = 0x0003
    public static let config: UInt16 = 0x0004
    public static let frame: UInt16 = 0x0005
    public static let keyframeRequest: UInt16 = 0x0006
    public static let state: UInt16 = 0x0007
    public static let stop: UInt16 = 0x0008
    public static let localVideoSuspend: UInt16 = 0x0009
    public static let stats: UInt16 = 0x000A
}

/// Reason codes in the REVERSE_CAST range (`refCap = 0x0030`, ≥ `0x0100`).
public enum ReverseCastReason {
    public static let declinedByUser: UInt16 = 0x0101
    public static let viewerBusy: UInt16 = 0x0102
    public static let unsupportedCodec: UInt16 = 0x0103
    public static let decoderFailed: UInt16 = 0x0104
    public static let projectionRevoked: UInt16 = 0x0105
    public static let encoderFailed: UInt16 = 0x0106
    public static let stalled: UInt16 = 0x0107
    public static let thermalShutdown: UInt16 = 0x0108
    public static let configMismatch: UInt16 = 0x0109
    public static let viewerClosed: UInt16 = 0x010A
    public static let userStopped: UInt16 = 0x010B
    public static let osConsentDenied: UInt16 = 0x010C
    public static let screenUnavailable: UInt16 = 0x010D
    public static let acceptTimeout: UInt16 = 0x010E
    public static let sessionEnded: UInt16 = 0x010F

    public static let known: Set<UInt16> = [
        declinedByUser, viewerBusy, unsupportedCodec, decoderFailed,
        projectionRevoked, encoderFailed, stalled, thermalShutdown,
        configMismatch, viewerClosed, userStopped, osConsentDenied,
        screenUnavailable, acceptTimeout, sessionEnded
    ]
}

/// Codec ids on the wire (CAST_ACCEPT / CAST_CONFIG).
public enum ReverseCastCodec: UInt8, Equatable, Sendable {
    case avc = 1
    case hevc = 2
}

/// CAST_STATE body values.
public enum ReverseCastLiveState: UInt8, Equatable, Sendable {
    case live = 1
    case pausedByUser = 2
    case contentHidden = 3
    case screenOff = 4
}

/// KEYFRAME_REQUEST reason byte.
public enum ReverseCastKeyframeReason: UInt8, Equatable, Sendable {
    case start = 1
    case decodeError = 2
    case resume = 3
    case windowShown = 4
}

/// Frame header flags on CAST_FRAME. Reserved bits are ignored on receive.
public struct CastFrameFlags: OptionSet, Equatable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue & Self.knownMask
    }

    static let knownMask: UInt8 = 0x03

    public static let key = CastFrameFlags(rawValue: 1)
    public static let last = CastFrameFlags(rawValue: 2)
}

/// CAST_REQUEST body (phone → Mac, opens the cast stream).
public struct CastRequest: Equatable, Sendable {
    public static let size = 9

    public var codecMask: UInt8
    public var screenWidth: UInt16
    public var screenHeight: UInt16
    public var densityDpi: UInt16
    public var sdkInt: UInt8
    public var flags: UInt8

    public init(
        codecMask: UInt8,
        screenWidth: UInt16,
        screenHeight: UInt16,
        densityDpi: UInt16,
        sdkInt: UInt8,
        flags: UInt8 = 0
    ) {
        self.codecMask = codecMask
        self.screenWidth = screenWidth
        self.screenHeight = screenHeight
        self.densityDpi = densityDpi
        self.sdkInt = sdkInt
        self.flags = flags
    }

    public var singleAppChooserAvailable: Bool { flags & 1 != 0 }

    public func encode() -> Data {
        var data = Data([codecMask])
        data.appendBigEndian(screenWidth)
        data.appendBigEndian(screenHeight)
        data.appendBigEndian(densityDpi)
        data.append(sdkInt)
        data.append(flags)
        return data
    }

    public static func decode(_ body: Data) -> CastRequest? {
        guard body.count == size else { return nil }
        let bytes = [UInt8](body)
        return CastRequest(
            codecMask: bytes[0],
            screenWidth: UInt16(bytes[1]) << 8 | UInt16(bytes[2]),
            screenHeight: UInt16(bytes[3]) << 8 | UInt16(bytes[4]),
            densityDpi: UInt16(bytes[5]) << 8 | UInt16(bytes[6]),
            sdkInt: bytes[7],
            flags: bytes[8]
        )
    }
}

/// CAST_ACCEPT body (Mac → phone, on the phone-opened stream).
public struct CastAccept: Equatable, Sendable {
    public static let size = 13

    public var codec: ReverseCastCodec
    public var maxPixels: UInt32
    public var fps: UInt8
    public var targetBps: UInt32
    public var idrIntervalMs: UInt16
    public var flags: UInt8

    public init(
        codec: ReverseCastCodec,
        maxPixels: UInt32,
        fps: UInt8,
        targetBps: UInt32,
        idrIntervalMs: UInt16,
        flags: UInt8 = 0
    ) {
        self.codec = codec
        self.maxPixels = maxPixels
        self.fps = fps
        self.targetBps = targetBps
        self.idrIntervalMs = idrIntervalMs
        self.flags = flags
    }

    public func encode() -> Data {
        var data = Data([codec.rawValue])
        data.appendBigEndian(maxPixels)
        data.append(fps)
        data.appendBigEndian(targetBps)
        data.appendBigEndian(idrIntervalMs)
        data.append(flags)
        return data
    }

    public static func decode(_ body: Data) -> CastAccept? {
        guard body.count == size else { return nil }
        let bytes = [UInt8](body)
        guard let codec = ReverseCastCodec(rawValue: bytes[0]) else { return nil }
        return CastAccept(
            codec: codec,
            maxPixels: UInt32(bigEndianBytes: bytes, at: 1),
            fps: bytes[5],
            targetBps: UInt32(bigEndianBytes: bytes, at: 6),
            idrIntervalMs: UInt16(bytes[10]) << 8 | UInt16(bytes[11]),
            flags: bytes[12]
        )
    }
}

/// CAST_CONFIG body (phone → Mac) before frames and on size/rotation change.
public struct CastConfig: Equatable, Sendable {
    public static let size = 11

    public var configSeq: UInt16
    public var codec: ReverseCastCodec
    public var width: UInt16
    public var height: UInt16
    public var fps: UInt8
    public var rotation: UInt16
    public var contentFlags: UInt8

    public init(
        configSeq: UInt16,
        codec: ReverseCastCodec,
        width: UInt16,
        height: UInt16,
        fps: UInt8,
        rotation: UInt16,
        contentFlags: UInt8 = 0
    ) {
        self.configSeq = configSeq
        self.codec = codec
        self.width = width
        self.height = height
        self.fps = fps
        self.rotation = rotation
        self.contentFlags = contentFlags
    }

    public var isSingleApp: Bool { contentFlags & 1 != 0 }

    public func encode() -> Data {
        var data = Data()
        data.appendBigEndian(configSeq)
        data.append(codec.rawValue)
        data.appendBigEndian(width)
        data.appendBigEndian(height)
        data.append(fps)
        data.appendBigEndian(rotation)
        data.append(contentFlags)
        return data
    }

    public static func decode(_ body: Data) -> CastConfig? {
        guard body.count == size else { return nil }
        let bytes = [UInt8](body)
        guard let codec = ReverseCastCodec(rawValue: bytes[2]) else { return nil }
        let rotation = UInt16(bytes[8]) << 8 | UInt16(bytes[9])
        guard [0, 90, 180, 270].contains(rotation) else { return nil }
        return CastConfig(
            configSeq: UInt16(bytes[0]) << 8 | UInt16(bytes[1]),
            codec: codec,
            width: UInt16(bytes[3]) << 8 | UInt16(bytes[4]),
            height: UInt16(bytes[5]) << 8 | UInt16(bytes[6]),
            fps: bytes[7],
            rotation: rotation,
            contentFlags: bytes[10]
        )
    }
}

/// Fixed header of a CAST_FRAME fragment (13 bytes) plus access-unit data.
public struct CastFrameHeader: Equatable, Sendable {
    public static let size = 13
    public static let maxFragmentData = 16_384
    public static let maxAccessUnit = 2_000_000

    public var configSeq: UInt16
    public var frameSeq: UInt32
    public var ptsMs: UInt32
    public var frameFlags: CastFrameFlags
    public var fragIndex: UInt16

    public init(
        configSeq: UInt16,
        frameSeq: UInt32,
        ptsMs: UInt32,
        frameFlags: CastFrameFlags,
        fragIndex: UInt16
    ) {
        self.configSeq = configSeq
        self.frameSeq = frameSeq
        self.ptsMs = ptsMs
        self.frameFlags = frameFlags
        self.fragIndex = fragIndex
    }

    public var isKey: Bool { frameFlags.contains(.key) }
    public var isLast: Bool { frameFlags.contains(.last) }

    public func encode() -> Data {
        var data = Data()
        data.appendBigEndian(configSeq)
        data.appendBigEndian(frameSeq)
        data.appendBigEndian(ptsMs)
        data.append(frameFlags.rawValue)
        data.appendBigEndian(fragIndex)
        return data
    }

    public static func decode(_ body: Data) -> (CastFrameHeader, Data)? {
        guard body.count >= size else { return nil }
        let dataLen = body.count - size
        guard dataLen <= maxFragmentData else { return nil }
        let bytes = [UInt8](body.prefix(size))
        let header = CastFrameHeader(
            configSeq: UInt16(bytes[0]) << 8 | UInt16(bytes[1]),
            frameSeq: UInt32(bigEndianBytes: bytes, at: 2),
            ptsMs: UInt32(bigEndianBytes: bytes, at: 6),
            frameFlags: CastFrameFlags(rawValue: bytes[10]),
            fragIndex: UInt16(bytes[11]) << 8 | UInt16(bytes[12])
        )
        return (header, Data(body.suffix(from: size)))
    }
}

/// CAST_STATS body (Mac → phone, 1 Hz, on the cast stream).
public struct CastStats: Equatable, Sendable {
    public static let size = 10

    public var framesPresented: UInt16
    public var framesDropped: UInt16
    public var decodeBacklogMs: UInt16
    public var lastFrameSeq: UInt32

    public init(
        framesPresented: UInt16,
        framesDropped: UInt16,
        decodeBacklogMs: UInt16,
        lastFrameSeq: UInt32
    ) {
        self.framesPresented = framesPresented
        self.framesDropped = framesDropped
        self.decodeBacklogMs = decodeBacklogMs
        self.lastFrameSeq = lastFrameSeq
    }

    public func encode() -> Data {
        var data = Data()
        data.appendBigEndian(framesPresented)
        data.appendBigEndian(framesDropped)
        data.appendBigEndian(decodeBacklogMs)
        data.appendBigEndian(lastFrameSeq)
        return data
    }

    public static func decode(_ body: Data) -> CastStats? {
        guard body.count == size else { return nil }
        let bytes = [UInt8](body)
        return CastStats(
            framesPresented: UInt16(bytes[0]) << 8 | UInt16(bytes[1]),
            framesDropped: UInt16(bytes[2]) << 8 | UInt16(bytes[3]),
            decodeBacklogMs: UInt16(bytes[4]) << 8 | UInt16(bytes[5]),
            lastFrameSeq: UInt32(bigEndianBytes: bytes, at: 6)
        )
    }
}

/// Builds CTRL messages for capability `0x0030` with the required flags.
public enum ReverseCastMessages {
    public static let capabilityId = ControlCapabilityId.reverseCast

    public static func request(
        streamId: UInt32,
        body: CastRequest
    ) -> ControlMessage {
        ControlMessage(
            flags: [.mustUnderstand, .realtime],
            capabilityId: capabilityId,
            messageType: ReverseCastMessageType.request,
            streamId: streamId,
            body: body.encode()
        )
    }

    public static func accept(
        streamId: UInt32,
        body: CastAccept
    ) -> ControlMessage {
        ControlMessage(
            flags: [.realtime],
            capabilityId: capabilityId,
            messageType: ReverseCastMessageType.accept,
            streamId: streamId,
            body: body.encode()
        )
    }

    public static func decline(
        streamId: UInt32,
        reason: UInt16
    ) -> ControlMessage {
        ControlMessage(
            flags: [.realtime, .endStream],
            capabilityId: capabilityId,
            messageType: ReverseCastMessageType.decline,
            streamId: streamId,
            body: reasonBody(reason)
        )
    }

    public static func config(
        streamId: UInt32,
        body: CastConfig
    ) -> ControlMessage {
        ControlMessage(
            flags: [.realtime],
            capabilityId: capabilityId,
            messageType: ReverseCastMessageType.config,
            streamId: streamId,
            body: body.encode()
        )
    }

    public static func frame(
        streamId: UInt32,
        header: CastFrameHeader,
        data: Data
    ) -> ControlMessage? {
        guard data.count <= CastFrameHeader.maxFragmentData else { return nil }
        var body = header.encode()
        body.append(data)
        return ControlMessage(
            flags: [.flowControlled, .realtime],
            capabilityId: capabilityId,
            messageType: ReverseCastMessageType.frame,
            streamId: streamId,
            body: body
        )
    }

    public static func keyframeRequest(
        streamId: UInt32,
        configSeq: UInt16,
        reason: ReverseCastKeyframeReason
    ) -> ControlMessage {
        var body = Data()
        body.appendBigEndian(configSeq)
        body.append(reason.rawValue)
        return ControlMessage(
            flags: [.realtime],
            capabilityId: capabilityId,
            messageType: ReverseCastMessageType.keyframeRequest,
            streamId: streamId,
            body: body
        )
    }

    public static func state(
        streamId: UInt32,
        state: ReverseCastLiveState
    ) -> ControlMessage {
        ControlMessage(
            flags: [.realtime],
            capabilityId: capabilityId,
            messageType: ReverseCastMessageType.state,
            streamId: streamId,
            body: Data([state.rawValue])
        )
    }

    public static func stop(
        streamId: UInt32,
        reason: UInt16
    ) -> ControlMessage {
        ControlMessage(
            flags: [.mustUnderstand, .realtime, .endStream],
            capabilityId: capabilityId,
            messageType: ReverseCastMessageType.stop,
            streamId: streamId,
            body: reasonBody(reason)
        )
    }

    public static func localVideoSuspend(
        streamId: UInt32,
        suspended: Bool
    ) -> ControlMessage {
        ControlMessage(
            flags: [.realtime],
            capabilityId: capabilityId,
            messageType: ReverseCastMessageType.localVideoSuspend,
            streamId: streamId,
            body: Data([suspended ? 1 : 0])
        )
    }

    public static func stats(
        streamId: UInt32,
        body: CastStats
    ) -> ControlMessage {
        // FR-024-34: CAST_STATS rides the phone-opened cast stream (no MU/RT).
        ControlMessage(
            flags: [],
            capabilityId: capabilityId,
            messageType: ReverseCastMessageType.stats,
            streamId: streamId,
            body: body.encode()
        )
    }

    public static func decodeReason(_ body: Data) -> UInt16? {
        guard body.count == 2 else { return nil }
        return UInt16(body[0]) << 8 | UInt16(body[1])
    }

    public static func decodeKeyframeRequest(
        _ body: Data
    ) -> (configSeq: UInt16, reason: ReverseCastKeyframeReason)? {
        guard body.count == 3,
              let reason = ReverseCastKeyframeReason(rawValue: body[2])
        else { return nil }
        let seq = UInt16(body[0]) << 8 | UInt16(body[1])
        return (seq, reason)
    }

    public static func decodeState(_ body: Data) -> ReverseCastLiveState? {
        guard body.count == 1 else { return nil }
        return ReverseCastLiveState(rawValue: body[0])
    }

    public static func decodeSuspend(_ body: Data) -> Bool? {
        guard body.count == 1, body[0] <= 1 else { return nil }
        return body[0] == 1
    }

    private static func reasonBody(_ reason: UInt16) -> Data {
        var data = Data()
        data.appendBigEndian(reason)
        return data
    }
}
