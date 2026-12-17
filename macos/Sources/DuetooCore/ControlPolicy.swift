import Foundation

/// Per-capability answer to "may this be handled for this device right now?".
///
/// Anything asynchronous or per-conversation (a consent prompt, an accept timer)
/// belongs inside the capability handler, not here. May be re-asked at any time.
public protocol ControlFeaturePolicy: AnyObject {
    func allows(
        direction: ControlPolicyDirection,
        deviceId: Data,
        permission: DevicePermission
    ) -> Bool
}

/// Maps capability ids to policies. No policy means deny; core is always allowed.
public final class ControlPolicyRegistry {
    private var policies: [UInt16: ControlFeaturePolicy] = [:]

    public init() {}

    public func register(capabilityId: UInt16, policy: ControlFeaturePolicy) {
        policies[capabilityId] = policy
    }

    public func allows(
        capabilityId: UInt16,
        direction: ControlPolicyDirection,
        deviceId: Data,
        permission: DevicePermission
    ) -> Bool {
        if capabilityId == ControlCapabilityId.core { return true }
        return policies[capabilityId]?.allows(
            direction: direction,
            deviceId: deviceId,
            permission: permission
        ) ?? false
    }
}

/// Why a handler's session ended (Spec 029 section 2.11), delivered exactly once.
public enum ControlCloseReason: Equatable, Sendable {
    case userDisconnect
    case peerEnded
    case connectionLost
    case channelFailed(ControlChannelFailure)
    case cryptoFailure
    case revoked
}

public enum ControlStateChange: Equatable, Sendable {
    case permission(old: DevicePermission, new: DevicePermission)
    case policy(allowed: Bool)
    case channel(ControlChannelState)
}

public enum ControlPriority: Equatable, Sendable {
    case bulk
    case interactive
    case realtime
}

/// What a feature registers: its capability entry plus its local scheduling class.
public struct CapabilityDescriptor: Equatable, Sendable {
    public var id: UInt16
    public var maxRevision: UInt8
    public var roles: CapabilityRoles
    public var params: Data
    public var priority: ControlPriority

    public init(
        id: UInt16,
        maxRevision: UInt8,
        roles: CapabilityRoles,
        params: Data = Data(),
        priority: ControlPriority
    ) {
        self.id = id
        self.maxRevision = maxRevision
        self.roles = roles
        self.params = params
        self.priority = priority
    }

    var entry: CapabilityEntry {
        CapabilityEntry(id: id, maxRevision: maxRevision, roles: roles, params: params)
    }
}

public enum ControlHandleOutcome: Equatable, Sendable {
    case handled
    case unsupportedType
}

/// What a handler may do. `send` never blocks and never seals.
public protocol ControlHandlerContext: AnyObject {
    var deviceId: Data { get }
    var permission: DevicePermission { get }
    var channelState: ControlChannelState { get }
    var now: Int { get }
    var linkHealth: ControlLinkHealth { get }
    func send(_ message: ControlMessage) -> ControlSendResult
    func requestStream() -> UInt32
    func closeStream(_ streamId: UInt32)
    func resetStream(_ streamId: UInt32, code: UInt16)
    func consumed(streamId: UInt32, bytes: UInt32)
    func grantCredit(streamId: UInt32, bytes: UInt32)
}

/// The plug-in seam: features register one of these per capability id.
public protocol ControlCapabilityHandler: AnyObject {
    var descriptor: CapabilityDescriptor { get }
    func sessionDidNegotiate(_ capability: NegotiatedCapability, context: ControlHandlerContext)
    func handle(_ message: ControlMessage, context: ControlHandlerContext) -> ControlHandleOutcome
    func streamDidReset(streamId: UInt32, code: UInt16, origin: ControlStreamOrigin)
    func stateDidChange(_ change: ControlStateChange, context: ControlHandlerContext)
    func sessionDidClose(_ reason: ControlCloseReason)
}
