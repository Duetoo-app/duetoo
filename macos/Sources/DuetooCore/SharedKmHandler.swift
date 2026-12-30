import Foundation

/// Mac `ControlCapabilityHandler` for `0x0032 SHARED_KM` (Spec 026).
public final class SharedKmHandler: ControlCapabilityHandler {
    public static let capabilityId = ControlCapabilityId.sharedKm

    public var descriptor: CapabilityDescriptor {
        CapabilityDescriptor(
            id: Self.capabilityId,
            maxRevision: 1,
            roles: [.send, .receive],
            params: Data([0x01, 0x01, 0x03, 0x02, 0x01, 0x00]),
            priority: .interactive
        )
    }

    public private(set) var negotiated: NegotiatedCapability?
    public private(set) var remoteState = SharedKmState(mode: .off, reason: .user)
    private var deviceId: Data?
    private let onStateChanged: (Data, SharedKmState) -> Void
    private let onRemoteLeave: (Data, SharedKmLeave) -> Void

    public init(
        onStateChanged: @escaping (Data, SharedKmState) -> Void,
        onRemoteLeave: @escaping (Data, SharedKmLeave) -> Void = { _, _ in }
    ) {
        self.onStateChanged = onStateChanged
        self.onRemoteLeave = onRemoteLeave
    }

    public static func registerPolicy(in registry: ControlPolicyRegistry) {
        registry.register(capabilityId: capabilityId, policy: AlwaysAllowSharedKmPolicy())
    }

    public func sessionDidNegotiate(
        _ capability: NegotiatedCapability,
        context: ControlHandlerContext
    ) {
        negotiated = capability
        deviceId = context.deviceId
    }

    public func handle(
        _ message: ControlMessage,
        context: ControlHandlerContext
    ) -> ControlHandleOutcome {
        guard message.capabilityId == Self.capabilityId else { return .unsupportedType }
        switch message.messageType {
        case SharedKmMessageType.kmState:
            guard let state = SharedKmState.decode(message.body) else { return .handled }
            remoteState = state
            onStateChanged(context.deviceId, state)
            return .handled
        case SharedKmMessageType.kmLeave:
            guard let leave = SharedKmLeave.decode(message.body) else { return .handled }
            onRemoteLeave(context.deviceId, leave)
            return .handled
        default:
            return .unsupportedType
        }
    }

    public func streamDidReset(streamId: UInt32, code: UInt16, origin: ControlStreamOrigin) {
        _ = (streamId, code, origin)
    }

    public func stateDidChange(_ change: ControlStateChange, context: ControlHandlerContext) {
        _ = (change, context)
    }

    public func sessionDidClose(_ reason: ControlCloseReason) {
        _ = reason
        let closed = SharedKmState(mode: .off, reason: .user)
        remoteState = closed
        if let deviceId {
            onStateChanged(deviceId, closed)
        }
        negotiated = nil
        deviceId = nil
    }

    @discardableResult
    public func sendEnter(_ enter: SharedKmEnter, context: ControlHandlerContext) -> Bool {
        guard remoteState.mode.isReady else { return false }
        return send(type: SharedKmMessageType.kmEnter, body: enter.encode(), context: context)
    }

    @discardableResult
    public func sendLeave(_ leave: SharedKmLeave, context: ControlHandlerContext) -> Bool {
        send(type: SharedKmMessageType.kmLeave, body: leave.encode(), context: context)
    }

    @discardableResult
    public func sendPointer(_ event: SharedKmPointerEvent, context: ControlHandlerContext) -> Bool {
        guard remoteState.mode.isReady else { return false }
        return send(type: SharedKmMessageType.kmPointer, body: event.encode(), context: context)
    }

    @discardableResult
    public func sendKey(_ event: CastKeyEvent, context: ControlHandlerContext) -> Bool {
        guard remoteState.mode.isReady, let body = event.encode() else { return false }
        return send(type: SharedKmMessageType.kmKey, body: body, context: context)
    }

    @discardableResult
    public func sendNav(_ action: CastNavAction, context: ControlHandlerContext) -> Bool {
        guard remoteState.mode.isReady else { return false }
        return send(type: SharedKmMessageType.kmNav, body: action.encode(), context: context)
    }

    private func send(type: UInt16, body: Data, context: ControlHandlerContext) -> Bool {
        context.send(
            ControlMessage(capabilityId: Self.capabilityId, messageType: type, body: body)
        ) == .queued
    }
}

private final class AlwaysAllowSharedKmPolicy: ControlFeaturePolicy {
    func allows(
        direction: ControlPolicyDirection,
        deviceId: Data,
        permission: DevicePermission
    ) -> Bool {
        _ = (direction, deviceId, permission)
        return true
    }
}
