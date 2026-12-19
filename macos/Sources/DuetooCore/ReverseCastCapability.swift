import Foundation

/// CAPS TLV params for capability `0x0030` (Spec 024 §3.2).
///
/// Decision-sheet fix: the phone `flags` bit0 `wantsRealtime` is dead (029
/// honours REALTIME from the sender descriptor). Only bit1 `singleAppCapable`
/// remains meaningful on the phone side.
public enum ReverseCastCapability {
    public static let id = ControlCapabilityId.reverseCast
    public static let revision: UInt8 = 1

    public static let codecAvc: UInt8 = 1
    public static let codecHevc: UInt8 = 2

    public static let tlvCodecMask: UInt8 = 0x01
    public static let tlvMaxPixels: UInt8 = 0x02
    public static let tlvMaxFps: UInt8 = 0x03
    public static let tlvFlags: UInt8 = 0x04
    public static let tlvStreamWindowKiB: UInt8 = 0x03
    public static let tlvMaxViewers: UInt8 = 0x04

    public static let phoneSingleAppCapable: UInt8 = 1 << 1
    public static let defaultStreamWindowKiB: UInt16 = 512
    public static let defaultMaxViewers: UInt8 = 2
    public static let minApiLevel = 29

    /// Phone (SEND) CAPS params.
    public struct PhoneParams: Equatable, Sendable {
        public var codecMask: UInt8
        public var maxPixels: UInt32
        public var maxFps: UInt8
        public var flags: UInt8

        public init(
            codecMask: UInt8,
            maxPixels: UInt32,
            maxFps: UInt8,
            flags: UInt8 = 0
        ) {
            self.codecMask = codecMask
            self.maxPixels = maxPixels
            self.maxFps = maxFps
            self.flags = flags
        }

        public var supportsAvc: Bool { codecMask & codecAvc != 0 }
        public var supportsHevc: Bool { codecMask & codecHevc != 0 }
        public var singleAppCapable: Bool {
            flags & phoneSingleAppCapable != 0
        }

        public func encode() -> Data {
            var data = Data()
            data.append(contentsOf: [tlvCodecMask, 1, codecMask])
            data.append(contentsOf: [tlvMaxPixels, 4])
            data.appendBigEndian(maxPixels)
            data.append(contentsOf: [tlvMaxFps, 1, maxFps])
            data.append(contentsOf: [tlvFlags, 1, flags])
            return data
        }

        public static func decode(_ params: Data) -> PhoneParams? {
            let tlvs = parseTlvs(params)
            guard let codec = tlvs[tlvCodecMask], codec.count == 1,
                  let pixels = tlvs[tlvMaxPixels], pixels.count == 4,
                  let fps = tlvs[tlvMaxFps], fps.count == 1,
                  let flags = tlvs[tlvFlags], flags.count == 1
            else { return nil }
            let maxPixels = UInt32(bigEndianBytes: [UInt8](pixels), at: 0)
            return PhoneParams(
                codecMask: codec[0],
                maxPixels: maxPixels,
                maxFps: fps[0],
                flags: flags[0]
            )
        }
    }

    /// Mac (RECEIVE) CAPS params.
    public struct HostParams: Equatable, Sendable {
        public var decodeCodecMask: UInt8
        public var maxPixels: UInt32
        public var streamWindowKiB: UInt16
        public var maxViewers: UInt8

        public init(
            decodeCodecMask: UInt8,
            maxPixels: UInt32,
            streamWindowKiB: UInt16 = defaultStreamWindowKiB,
            maxViewers: UInt8 = defaultMaxViewers
        ) {
            self.decodeCodecMask = decodeCodecMask
            self.maxPixels = maxPixels
            self.streamWindowKiB = streamWindowKiB
            self.maxViewers = maxViewers
        }

        public var supportsAvc: Bool { decodeCodecMask & codecAvc != 0 }
        public var supportsHevc: Bool { decodeCodecMask & codecHevc != 0 }

        public func encode() -> Data {
            var data = Data()
            data.append(contentsOf: [tlvCodecMask, 1, decodeCodecMask])
            data.append(contentsOf: [tlvMaxPixels, 4])
            data.appendBigEndian(maxPixels)
            data.append(contentsOf: [tlvStreamWindowKiB, 2])
            data.appendBigEndian(streamWindowKiB)
            data.append(contentsOf: [tlvMaxViewers, 1, maxViewers])
            return data
        }

        public static func decode(_ params: Data) -> HostParams? {
            let tlvs = parseTlvs(params)
            guard let codec = tlvs[tlvCodecMask], codec.count == 1,
                  let pixels = tlvs[tlvMaxPixels], pixels.count == 4,
                  let window = tlvs[tlvStreamWindowKiB], window.count == 2,
                  let viewers = tlvs[tlvMaxViewers], viewers.count == 1
            else { return nil }
            let maxPixels = UInt32(bigEndianBytes: [UInt8](pixels), at: 0)
            let streamWindow = UInt16(window[0]) << 8 | UInt16(window[1])
            return HostParams(
                decodeCodecMask: codec[0],
                maxPixels: maxPixels,
                streamWindowKiB: streamWindow,
                maxViewers: viewers[0]
            )
        }
    }

    /// Phone lists SEND only when API ≥ 29, a hardware encoder exists, and
    /// sharing is enabled.
    public static func phoneEntry(
        apiLevel: Int,
        params: PhoneParams?,
        sharingEnabled: Bool
    ) -> CapabilityEntry? {
        guard apiLevel >= minApiLevel,
              sharingEnabled,
              let params,
              params.supportsAvc || params.supportsHevc
        else { return nil }
        let encoded = params.encode()
        guard encoded.count <= CapabilityEntry.maxParams else { return nil }
        return CapabilityEntry(
            id: id,
            maxRevision: revision,
            roles: .send,
            params: encoded
        )
    }

    /// Mac lists RECEIVE only.
    public static func hostEntry(params: HostParams) -> CapabilityEntry? {
        guard params.supportsAvc || params.supportsHevc else { return nil }
        let encoded = params.encode()
        guard encoded.count <= CapabilityEntry.maxParams else { return nil }
        return CapabilityEntry(
            id: id,
            maxRevision: revision,
            roles: .receive,
            params: encoded
        )
    }

    public static func hostDescriptor(params: HostParams) -> CapabilityDescriptor? {
        guard let entry = hostEntry(params: params) else { return nil }
        return CapabilityDescriptor(
            id: entry.id,
            maxRevision: entry.maxRevision,
            roles: entry.roles,
            params: entry.params,
            priority: .realtime
        )
    }

    /// Unknown TLV types are ignored; missing mandatory TLVs disable the side.
    static func parseTlvs(_ params: Data) -> [UInt8: Data] {
        var result: [UInt8: Data] = [:]
        let bytes = [UInt8](params)
        var offset = 0
        while offset + 2 <= bytes.count {
            let type = bytes[offset]
            let length = Int(bytes[offset + 1])
            offset += 2
            guard offset + length <= bytes.count else { break }
            // First occurrence wins; later duplicates ignored.
            if result[type] == nil {
                result[type] = Data(bytes[offset..<(offset + length)])
            }
            offset += length
        }
        return result
    }
}
