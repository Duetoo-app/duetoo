import Foundation

/// Message type IDs for capability `0x0033 WEBCAM_MIC` (Spec 027).
public enum WebcamMessageType {
    public static let camRequest: UInt16 = 0x01
    public static let camAccept: UInt16 = 0x02
    public static let camDecline: UInt16 = 0x03
    public static let camConfig: UInt16 = 0x04
    public static let camVideoFrame: UInt16 = 0x05
    public static let camAudioFrame: UInt16 = 0x06
    public static let camStop: UInt16 = 0x07
}

public enum WebcamFacing: UInt8, Equatable, Sendable {
    case rear = 0
    case front = 1

    public var toggled: WebcamFacing {
        self == .rear ? .front : .rear
    }
}

public enum WebcamCodec: UInt8, Equatable, Sendable {
    case avc = 1
    case hevc = 2
}

public enum WebcamDeclineReason: UInt8, Equatable, Sendable {
    case userDenied = 0
    case cameraBusy = 1
    case noPermission = 2
    case unsupported = 3
}

public enum WebcamStopReason: UInt8, Equatable, Sendable {
    case user = 0
    case appClosed = 1
    case cameraError = 2
    case disconnect = 3
}

public enum WebcamOrientationLock: UInt8, Equatable, Sendable {
    case auto = 0
    case landscape = 1
    case portrait = 2
}

public struct WebcamRequest: Equatable, Sendable {
    public let facing: WebcamFacing
    public let width: UInt16
    public let height: UInt16
    public let fps: UInt8
    public let audioEnabled: Bool
    public let codecMask: UInt8

    public init(
        facing: WebcamFacing = .rear,
        width: UInt16 = 1920,
        height: UInt16 = 1080,
        fps: UInt8 = 30,
        audioEnabled: Bool = false,
        codecMask: UInt8 = 0x03
    ) {
        self.facing = facing
        self.width = width
        self.height = height
        self.fps = fps
        self.audioEnabled = audioEnabled
        self.codecMask = codecMask
    }

    public func encode() -> Data {
        var data = Data(capacity: 8)
        data.append(facing.rawValue)
        appendU16(width, to: &data)
        appendU16(height, to: &data)
        data.append(fps)
        data.append(audioEnabled ? 1 : 0)
        data.append(codecMask)
        return data
    }

    public static func decode(_ data: Data) -> WebcamRequest? {
        guard data.count >= 8 else { return nil }
        let bytes = [UInt8](data)
        guard let facing = WebcamFacing(rawValue: bytes[0]) else { return nil }
        return WebcamRequest(
            facing: facing,
            width: readU16(bytes, at: 1),
            height: readU16(bytes, at: 3),
            fps: bytes[5],
            audioEnabled: bytes[6] != 0,
            codecMask: bytes[7]
        )
    }
}

public struct WebcamAccept: Equatable, Sendable {
    public let codec: WebcamCodec
    public let width: UInt16
    public let height: UInt16
    public let fps: UInt8
    public let rotation: UInt16
    public let audioEnabled: Bool

    public init(
        codec: WebcamCodec,
        width: UInt16,
        height: UInt16,
        fps: UInt8,
        rotation: UInt16,
        audioEnabled: Bool = false
    ) {
        self.codec = codec
        self.width = width
        self.height = height
        self.fps = fps
        self.rotation = rotation
        self.audioEnabled = audioEnabled
    }

    public func encode() -> Data {
        var data = Data(capacity: 9)
        data.append(codec.rawValue)
        appendU16(width, to: &data)
        appendU16(height, to: &data)
        data.append(fps)
        appendU16(rotation, to: &data)
        data.append(audioEnabled ? 1 : 0)
        return data
    }

    public static func decode(_ data: Data) -> WebcamAccept? {
        guard data.count >= 9 else { return nil }
        let bytes = [UInt8](data)
        guard let codec = WebcamCodec(rawValue: bytes[0]) else { return nil }
        return WebcamAccept(
            codec: codec,
            width: readU16(bytes, at: 1),
            height: readU16(bytes, at: 3),
            fps: bytes[5],
            rotation: readU16(bytes, at: 6),
            audioEnabled: bytes[8] != 0
        )
    }
}

public struct WebcamDecline: Equatable, Sendable {
    public let reason: WebcamDeclineReason

    public init(reason: WebcamDeclineReason) { self.reason = reason }

    public func encode() -> Data { Data([reason.rawValue]) }

    public static func decode(_ data: Data) -> WebcamDecline? {
        guard let first = data.first,
              let reason = WebcamDeclineReason(rawValue: first)
        else { return nil }
        return WebcamDecline(reason: reason)
    }
}

public struct WebcamConfig: Equatable, Sendable {
    public let facing: WebcamFacing
    public let torch: Bool
    public let zoomX100: UInt16
    public let orientationLock: WebcamOrientationLock

    public init(
        facing: WebcamFacing,
        torch: Bool = false,
        zoomX100: UInt16 = 100,
        orientationLock: WebcamOrientationLock = .auto
    ) {
        self.facing = facing
        self.torch = torch
        self.zoomX100 = zoomX100
        self.orientationLock = orientationLock
    }

    public func encode() -> Data {
        var data = Data(capacity: 5)
        data.append(facing.rawValue)
        data.append(torch ? 1 : 0)
        appendU16(zoomX100, to: &data)
        data.append(orientationLock.rawValue)
        return data
    }

    public static func decode(_ data: Data) -> WebcamConfig? {
        guard data.count >= 5 else { return nil }
        let bytes = [UInt8](data)
        guard let facing = WebcamFacing(rawValue: bytes[0]),
              let lock = WebcamOrientationLock(rawValue: bytes[4])
        else { return nil }
        return WebcamConfig(
            facing: facing,
            torch: bytes[1] != 0,
            zoomX100: readU16(bytes, at: 2),
            orientationLock: lock
        )
    }
}

public struct WebcamVideoFrame: Equatable, Sendable {
    public let seq: UInt32
    public let ptsMs: UInt32
    public let isKeyframe: Bool
    public let annexB: Data

    public init(seq: UInt32, ptsMs: UInt32, isKeyframe: Bool, annexB: Data) {
        self.seq = seq
        self.ptsMs = ptsMs
        self.isKeyframe = isKeyframe
        self.annexB = annexB
    }

    public func encode() -> Data {
        var data = Data(capacity: 9 + annexB.count)
        appendU32(seq, to: &data)
        appendU32(ptsMs, to: &data)
        data.append(isKeyframe ? 1 : 0)
        data.append(annexB)
        return data
    }

    public static func decode(_ data: Data) -> WebcamVideoFrame? {
        guard data.count >= 9 else { return nil }
        let bytes = [UInt8](data)
        return WebcamVideoFrame(
            seq: readU32(bytes, at: 0),
            ptsMs: readU32(bytes, at: 4),
            isKeyframe: (bytes[8] & 0x01) != 0,
            annexB: Data(bytes[9...])
        )
    }
}

public struct WebcamAudioFrame: Equatable, Sendable {
    public let seq: UInt32
    public let ptsMs: UInt32
    public let opusPayload: Data

    public init(seq: UInt32, ptsMs: UInt32, opusPayload: Data) {
        self.seq = seq
        self.ptsMs = ptsMs
        self.opusPayload = opusPayload
    }

    public func encode() -> Data {
        var data = Data(capacity: 8 + opusPayload.count)
        appendU32(seq, to: &data)
        appendU32(ptsMs, to: &data)
        data.append(opusPayload)
        return data
    }

    public static func decode(_ data: Data) -> WebcamAudioFrame? {
        guard data.count >= 8 else { return nil }
        let bytes = [UInt8](data)
        return WebcamAudioFrame(
            seq: readU32(bytes, at: 0),
            ptsMs: readU32(bytes, at: 4),
            opusPayload: Data(bytes[8...])
        )
    }
}

public struct WebcamStop: Equatable, Sendable {
    public let reason: WebcamStopReason

    public init(reason: WebcamStopReason) { self.reason = reason }

    public func encode() -> Data { Data([reason.rawValue]) }

    public static func decode(_ data: Data) -> WebcamStop? {
        guard let first = data.first,
              let reason = WebcamStopReason(rawValue: first)
        else { return nil }
        return WebcamStop(reason: reason)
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
