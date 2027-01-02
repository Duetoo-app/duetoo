import Foundation

/// Spec 061 — Platform-agnostic 16-byte binary UDP Separate Cursor Plane protocol (`duetoo-cursor/v1`).
/// Enables Apple Sidecar-style 0-lag 120Hz cursor rendering decoupled from video encode/decode latency.
public enum CursorPlaneConstants {
    public static let magic: [UInt8] = [0x44, 0x54, 0x43, 0x52] // "DTCR"
    public static let version: UInt8 = 1
    public static let packetSize = 16
    public static let defaultUdpPort: UInt16 = 45890
}

public enum CursorPlaneShape: UInt8, Equatable, Sendable {
    case arrow = 0
    case iBeam = 1
    case pointingHand = 2
}

public struct CursorPlanePacket: Equatable, Sendable {
    public let visible: Bool
    public let shape: CursorPlaneShape
    public let normX: Double
    public let normY: Double
    public let seq: UInt32
    public let sessionTag: UInt16

    public init(
        visible: Bool,
        shape: CursorPlaneShape = .arrow,
        normX: Double,
        normY: Double,
        seq: UInt32,
        sessionTag: UInt16 = 0
    ) {
        self.visible = visible
        self.shape = shape
        self.normX = min(max(normX, 0.0), 1.0)
        self.normY = min(max(normY, 0.0), 1.0)
        self.seq = seq
        self.sessionTag = sessionTag
    }

    public func encode() -> Data {
        var bytes = [UInt8](repeating: 0, count: CursorPlaneConstants.packetSize)
        bytes[0] = CursorPlaneConstants.magic[0]
        bytes[1] = CursorPlaneConstants.magic[1]
        bytes[2] = CursorPlaneConstants.magic[2]
        bytes[3] = CursorPlaneConstants.magic[3]
        bytes[4] = CursorPlaneConstants.version

        let visBit: UInt8 = visible ? 0x01 : 0x00
        let shapeBits: UInt8 = (shape.rawValue & 0x07) << 1
        bytes[5] = visBit | shapeBits

        let qx = UInt16((normX * 65535.0).rounded())
        let qy = UInt16((normY * 65535.0).rounded())
        bytes[6] = UInt8(qx >> 8)
        bytes[7] = UInt8(qx & 0xFF)
        bytes[8] = UInt8(qy >> 8)
        bytes[9] = UInt8(qy & 0xFF)

        bytes[10] = UInt8((seq >> 24) & 0xFF)
        bytes[11] = UInt8((seq >> 16) & 0xFF)
        bytes[12] = UInt8((seq >> 8) & 0xFF)
        bytes[13] = UInt8(seq & 0xFF)
        bytes[14] = UInt8((sessionTag >> 8) & 0xFF)
        bytes[15] = UInt8(sessionTag & 0xFF)

        return Data(bytes)
    }

    public static func decode(_ data: Data) -> CursorPlanePacket? {
        guard data.count >= CursorPlaneConstants.packetSize else { return nil }
        let bytes = [UInt8](data.prefix(CursorPlaneConstants.packetSize))
        guard bytes[0] == CursorPlaneConstants.magic[0],
              bytes[1] == CursorPlaneConstants.magic[1],
              bytes[2] == CursorPlaneConstants.magic[2],
              bytes[3] == CursorPlaneConstants.magic[3],
              bytes[4] == CursorPlaneConstants.version
        else { return nil }

        let flags = bytes[5]
        let visible = (flags & 0x01) != 0
        let shape = CursorPlaneShape(rawValue: (flags >> 1) & 0x07) ?? .arrow
        let qx = (UInt16(bytes[6]) << 8) | UInt16(bytes[7])
        let qy = (UInt16(bytes[8]) << 8) | UInt16(bytes[9])
        let seq = (UInt32(bytes[10]) << 24)
            | (UInt32(bytes[11]) << 16)
            | (UInt32(bytes[12]) << 8)
            | UInt32(bytes[13])
        let sessionTag = (UInt16(bytes[14]) << 8) | UInt16(bytes[15])

        return CursorPlanePacket(
            visible: visible,
            shape: shape,
            normX: Double(qx) / 65535.0,
            normY: Double(qy) / 65535.0,
            seq: seq,
            sessionTag: sessionTag
        )
    }

    /// Wrap-safe sequence ordering check so out-of-order UDP packets never cause cursor jumps.
    public static func isNewer(incoming: UInt32, lastAccepted: UInt32) -> Bool {
        let delta = Int32(bitPattern: incoming &- lastAccepted)
        return delta > 0
    }
}
