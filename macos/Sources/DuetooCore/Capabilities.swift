import Foundation

/// Capability ids of the Spec 029 registry. Feature specs append here.
public enum ControlCapabilityId {
    public static let core: UInt16 = 0x0001
    public static let fileTransfer: UInt16 = 0x0010
    public static let clipboard: UInt16 = 0x0011
    public static let notifications: UInt16 = 0x0020
    public static let reverseCast: UInt16 = 0x0030
    public static let reverseCastInput: UInt16 = 0x0031
    public static let sharedKm: UInt16 = 0x0032
    public static let webcamMic: UInt16 = 0x0033
    public static let penStylus: UInt16 = 0x0034
    public static let deviceHub: UInt16 = 0x0040
    public static let debugSink: UInt16 = 0xFF01
}

/// Core `ERROR` codes. Codes from `0x0100` belong to the capability in `refCap`.
public enum ControlErrorCode {
    public static let unsupportedCapability: UInt16 = 0x0001
    public static let unsupportedType: UInt16 = 0x0002
    public static let badMessage: UInt16 = 0x0003
    public static let notPermitted: UInt16 = 0x0004
    public static let flowControlViolation: UInt16 = 0x0005
    public static let streamLimit: UInt16 = 0x0006
    public static let rateLimited: UInt16 = 0x0007
    public static let tooLarge: UInt16 = 0x0008
    public static let unsupportedRevision: UInt16 = 0x0009
    public static let cancelledByUser: UInt16 = 0x000A
    public static let permissionRevoked: UInt16 = 0x000B
    public static let resourceUnavailable: UInt16 = 0x000C
    public static let internalFailure: UInt16 = 0x000D
    public static let streamClosed: UInt16 = 0x000E
}

/// What a peer announced about the session it is opening.
public enum SessionKind: Equatable, Sendable {
    case display
    case companion
}

/// Additive HELLO profile-list sentinels (Spec 029 section 2.1).
///
/// Old hosts skip unknown profile ids, so these never alter HACK.
public enum CapabilityGate {
    public static let controlProfileId: UInt8 = 0x81
    public static let sessionKindProfileId: UInt8 = 0x82
    public static let firstSentinel: UInt8 = 0x80
    public static let companionLevel: UInt8 = 1
    public static let currentControlRevision: UInt8 = 1

    /// The HELLO entry that offers the control channel.
    public static func controlEntry(
        revision: UInt8 = currentControlRevision
    ) -> AvcProfile {
        AvcProfile(profile: controlProfileId, level: revision)
    }

    /// Offered control revision, or nil when absent or zero.
    public static func helloControlRevision(_ hello: HelloMessage) -> UInt8? {
        guard let entry = hello.profiles.first(where: {
            $0.profile == controlProfileId
        }), entry.level > 0 else { return nil }
        return entry.level
    }

    /// Reserved: only level 1 means a companion session.
    public static func helloSessionKind(_ hello: HelloMessage) -> SessionKind {
        let isCompanion = hello.profiles.contains {
            $0.profile == sessionKindProfileId && $0.level == companionLevel
        }
        return isCompanion ? .companion : .display
    }

    /// Real AVC profiles only: every sentinel (>= 0x80) is stripped.
    public static func avcProfiles(from hello: HelloMessage) -> [AvcProfile] {
        hello.profiles.filter { $0.profile < firstSentinel }
    }
}

/// Which side may originate messages of a capability.
public struct CapabilityRoles: OptionSet, Equatable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let send = CapabilityRoles(rawValue: 1)
    public static let receive = CapabilityRoles(rawValue: 2)
}

/// One advertised capability inside `CAPS`.
public struct CapabilityEntry: Equatable, Sendable {
    public static let maxParams = 16

    public var id: UInt16
    public var maxRevision: UInt8
    public var roles: CapabilityRoles
    public var params: Data

    public init(
        id: UInt16,
        maxRevision: UInt8,
        roles: CapabilityRoles,
        params: Data = Data()
    ) {
        self.id = id
        self.maxRevision = maxRevision
        self.roles = roles
        self.params = params
    }

    /// The mandatory core entry with this side's receive windows.
    public static func core(
        params: ControlCoreParams = .defaults
    ) -> CapabilityEntry {
        CapabilityEntry(
            id: ControlCapabilityId.core,
            maxRevision: 1,
            roles: [.send, .receive],
            params: params.encode()
        )
    }
}

/// Receive windows a side grants its peer (core entry params).
public struct ControlCoreParams: Equatable, Sendable {
    public static let defaults = ControlCoreParams(
        connectionWindow: 262_144,
        streamWindow: 131_072,
        maxOpenStreams: 8
    )
    static let size = 9

    public var connectionWindow: UInt32
    public var streamWindow: UInt32
    public var maxOpenStreams: UInt8

    public init(
        connectionWindow: UInt32,
        streamWindow: UInt32,
        maxOpenStreams: UInt8
    ) {
        self.connectionWindow = connectionWindow
        self.streamWindow = streamWindow
        self.maxOpenStreams = maxOpenStreams
    }

    public func encode() -> Data {
        var data = Data()
        data.appendBigEndian(connectionWindow)
        data.appendBigEndian(streamWindow)
        data.append(maxOpenStreams)
        return data
    }

    public static func decode(_ data: Data) -> ControlCoreParams? {
        guard data.count == size else { return nil }
        let bytes = [UInt8](data)
        return ControlCoreParams(
            connectionWindow: UInt32(bigEndianBytes: bytes, at: 0),
            streamWindow: UInt32(bigEndianBytes: bytes, at: 4),
            maxOpenStreams: bytes[8]
        )
    }
}

/// The sealed capability announcement (Spec 029 section 2.3).
public struct CapsMessage: Equatable, Sendable {
    public static let maxEntries = 32
    public static let maxEncodedSize = 1024

    public var entries: [CapabilityEntry]

    public init(entries: [CapabilityEntry]) {
        self.entries = entries
    }

    /// Nil when any entry is out of range (a local programming error).
    public func encode() -> Data? {
        guard (1...Self.maxEntries).contains(entries.count) else { return nil }
        var data = Data([UInt8(entries.count)])
        for entry in entries {
            guard entry.maxRevision > 0,
                  !entry.roles.isEmpty,
                  entry.params.count <= CapabilityEntry.maxParams
            else { return nil }
            data.appendBigEndian(entry.id)
            data.append(entry.maxRevision)
            data.append(entry.roles.rawValue)
            data.append(UInt8(entry.params.count))
            data.append(entry.params)
        }
        return data.count <= Self.maxEncodedSize ? data : nil
    }

    public static func decode(_ data: Data) -> CapsMessage? {
        let bytes = [UInt8](data)
        guard (1...maxEncodedSize).contains(bytes.count) else { return nil }
        let count = Int(bytes[0])
        guard (1...maxEntries).contains(count) else { return nil }
        var offset = 1
        var entries: [CapabilityEntry] = []
        var seen = Set<UInt16>()
        for _ in 0..<count {
            guard bytes.count - offset >= 5 else { return nil }
            let id = UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
            let revision = bytes[offset + 2]
            let roles = CapabilityRoles(rawValue: bytes[offset + 3] & 3)
            let paramLength = Int(bytes[offset + 4])
            offset += 5
            guard revision > 0,
                  !roles.isEmpty,
                  paramLength <= CapabilityEntry.maxParams,
                  bytes.count - offset >= paramLength,
                  seen.insert(id).inserted
            else { return nil }
            entries.append(CapabilityEntry(
                id: id,
                maxRevision: revision,
                roles: roles,
                params: Data(bytes[offset..<(offset + paramLength)])
            ))
            offset += paramLength
        }
        return offset == bytes.count ? CapsMessage(entries: entries) : nil
    }
}

/// One capability both sides announced.
public struct NegotiatedCapability: Equatable, Sendable {
    public var id: UInt16
    public var revision: UInt8
    public var canSend: Bool
    public var canReceive: Bool
    public var peerParams: Data

    public init(
        id: UInt16,
        revision: UInt8,
        canSend: Bool,
        canReceive: Bool,
        peerParams: Data
    ) {
        self.id = id
        self.revision = revision
        self.canSend = canSend
        self.canReceive = canReceive
        self.peerParams = peerParams
    }

    /// False when neither side may originate anything (receive-only both).
    public var isUsable: Bool { canSend || canReceive }
}

public enum ControlNegotiationFailure: Error, Equatable, Sendable {
    case coreMissing
    case coreParams
}

/// Result of intersecting two `CAPS` messages.
public struct ControlNegotiation: Equatable, Sendable {
    /// Non-core capabilities only; core is implicit and mandatory.
    public var capabilities: [UInt16: NegotiatedCapability]
    public var peerCore: ControlCoreParams

    public init(
        capabilities: [UInt16: NegotiatedCapability],
        peerCore: ControlCoreParams
    ) {
        self.capabilities = capabilities
        self.peerCore = peerCore
    }
}

/// Pure intersection of local and peer capabilities.
public enum CapabilityNegotiator {
    public static func negotiate(
        local: CapsMessage,
        peer: CapsMessage
    ) -> Result<ControlNegotiation, ControlNegotiationFailure> {
        guard let peerCoreEntry = peer.entries.first(where: {
            $0.id == ControlCapabilityId.core
        }) else { return .failure(.coreMissing) }
        guard let peerCore = ControlCoreParams.decode(peerCoreEntry.params) else {
            return .failure(.coreParams)
        }
        let peerById = Dictionary(
            uniqueKeysWithValues: peer.entries.map { ($0.id, $0) }
        )
        var negotiated: [UInt16: NegotiatedCapability] = [:]
        for entry in local.entries {
            guard let other = peerById[entry.id] else { continue }
            guard entry.id != ControlCapabilityId.core else { continue }
            negotiated[entry.id] = NegotiatedCapability(
                id: entry.id,
                revision: min(entry.maxRevision, other.maxRevision),
                canSend: entry.roles.contains(.send)
                    && other.roles.contains(.receive),
                canReceive: entry.roles.contains(.receive)
                    && other.roles.contains(.send),
                peerParams: other.params
            )
        }
        return .success(
            ControlNegotiation(capabilities: negotiated, peerCore: peerCore)
        )
    }
}

extension Data {
    mutating func appendBigEndian(_ value: UInt16) {
        append(UInt8(value >> 8))
        append(UInt8(value & 0xFF))
    }

    mutating func appendBigEndian(_ value: UInt64) {
        for shift in stride(from: 56, through: 0, by: -8) {
            append(UInt8((value >> UInt64(shift)) & 0xFF))
        }
    }

    mutating func appendBigEndian(_ value: UInt32) {
        for shift in stride(from: 24, through: 0, by: -8) {
            append(UInt8((value >> UInt32(shift)) & 0xFF))
        }
    }
}

extension UInt32 {
    init(bigEndianBytes bytes: [UInt8], at offset: Int) {
        self = (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }
}
