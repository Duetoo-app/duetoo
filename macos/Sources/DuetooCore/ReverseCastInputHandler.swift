import Foundation

/// Mac `ControlCapabilityHandler` for `0x0031 REVERSE_CAST_INPUT` (Spec 025).
public final class ReverseCastInputHandler: ControlCapabilityHandler {
    public static let capabilityId = ControlCapabilityId.reverseCastInput

    public var descriptor: CapabilityDescriptor {
        CapabilityDescriptor(
            id: Self.capabilityId,
            maxRevision: 1,
            roles: [.send, .receive],
            params: Data(),
            priority: .interactive
        )
    }

    public private(set) var negotiated: NegotiatedCapability?
    public private(set) var controlState = CastControlState(
        mode: .off,
        reason: .castInactive
    )
    private var deviceId: Data?
    private let onControlStateChanged: (Data, CastControlState) -> Void

    public init(
        onControlStateChanged: @escaping (Data, CastControlState) -> Void
    ) {
        self.onControlStateChanged = onControlStateChanged
    }

    public static func registerPolicy(in registry: ControlPolicyRegistry) {
        registry.register(
            capabilityId: capabilityId,
            policy: AlwaysAllowCastInputPolicy()
        )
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
        guard message.capabilityId == Self.capabilityId else {
            return .unsupportedType
        }
        switch message.messageType {
        case ReverseCastInputMessageType.controlState:
            guard let state = CastControlState.decode(message.body) else {
                return .handled
            }
            controlState = state
            onControlStateChanged(context.deviceId, state)
            return .handled
        default:
            return .unsupportedType
        }
    }

    public func streamDidReset(
        streamId: UInt32,
        code: UInt16,
        origin: ControlStreamOrigin
    ) {
        _ = (streamId, code, origin)
    }

    public func stateDidChange(
        _ change: ControlStateChange,
        context: ControlHandlerContext
    ) {
        _ = (change, context)
    }

    public func sessionDidClose(_ reason: ControlCloseReason) {
        _ = reason
        let closed = CastControlState(mode: .off, reason: .castInactive)
        controlState = closed
        if let deviceId {
            onControlStateChanged(deviceId, closed)
        }
        negotiated = nil
        deviceId = nil
    }

    @discardableResult
    public func sendPointer(
        _ event: CastPointerEvent,
        context: ControlHandlerContext
    ) -> Bool {
        guard controlState.mode.isInteractive else { return false }
        let result = context.send(
            ControlMessage(
                capabilityId: Self.capabilityId,
                messageType: ReverseCastInputMessageType.pointerEvent,
                body: event.encode()
            )
        )
        return result == .queued
    }

    @discardableResult
    public func sendKey(
        _ event: CastKeyEvent,
        context: ControlHandlerContext
    ) -> Bool {
        guard controlState.mode.isInteractive,
              let body = event.encode()
        else { return false }
        let result = context.send(
            ControlMessage(
                capabilityId: Self.capabilityId,
                messageType: ReverseCastInputMessageType.keyEvent,
                body: body
            )
        )
        return result == .queued
    }

    @discardableResult
    public func sendNav(
        _ action: CastNavAction,
        context: ControlHandlerContext
    ) -> Bool {
        guard controlState.mode.isInteractive else { return false }
        let result = context.send(
            ControlMessage(
                capabilityId: Self.capabilityId,
                messageType: ReverseCastInputMessageType.navAction,
                body: action.encode()
            )
        )
        return result == .queued
    }
}

private final class AlwaysAllowCastInputPolicy: ControlFeaturePolicy {
    func allows(
        direction: ControlPolicyDirection,
        deviceId: Data,
        permission: DevicePermission
    ) -> Bool {
        _ = (direction, deviceId, permission)
        return true
    }
}
