import Foundation

/// Mac `ControlCapabilityHandler` for `0x0034 PEN_STYLUS` (Spec 028).
public final class PenStylusHandler: ControlCapabilityHandler {
    public static let capabilityId = ControlCapabilityId.penStylus

    public var descriptor: CapabilityDescriptor {
        CapabilityDescriptor(
            id: Self.capabilityId,
            maxRevision: 1,
            roles: [.send, .receive],
            params: Data([0x01, 0x01, PenFeatureMask.all]),
            priority: .interactive
        )
    }

    public private(set) var negotiated: NegotiatedCapability?
    public private(set) var lastConfig = PenConfig(enabled: true, palmRejection: true)
    private var deviceId: Data?
    private let onPenEvent: (Data, PenEvent) -> Void
    private let onRelease: (Data) -> Void

    public init(
        onPenEvent: @escaping (Data, PenEvent) -> Void,
        onRelease: @escaping (Data) -> Void = { _ in }
    ) {
        self.onPenEvent = onPenEvent
        self.onRelease = onRelease
    }

    public static func registerPolicy(in registry: ControlPolicyRegistry) {
        registry.register(capabilityId: capabilityId, policy: PenStylusPolicy())
    }

    public func sessionDidNegotiate(
        _ capability: NegotiatedCapability,
        context: ControlHandlerContext
    ) {
        negotiated = capability
        deviceId = context.deviceId
        let config = PenConfig(
            enabled: InputGate.allows(context.permission),
            palmRejection: lastConfig.palmRejection
        )
        _ = sendConfig(config, context: context)
    }

    public func handle(
        _ message: ControlMessage,
        context: ControlHandlerContext
    ) -> ControlHandleOutcome {
        guard message.capabilityId == Self.capabilityId else {
            return .unsupportedType
        }
        switch message.messageType {
        case PenStylusMessageType.penEvent:
            guard InputGate.allows(context.permission),
                  let event = PenEvent.decode(message.body)
            else {
                return .handled
            }
            onPenEvent(context.deviceId, event)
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
        guard case .permission(_, let newPermission) = change else { return }
        let allowed = InputGate.allows(newPermission)
        if !allowed {
            onRelease(context.deviceId)
        }
        let config = PenConfig(
            enabled: allowed,
            palmRejection: lastConfig.palmRejection
        )
        _ = sendConfig(config, context: context)
    }

    public func sessionDidClose(_ reason: ControlCloseReason) {
        _ = reason
        if let deviceId {
            onRelease(deviceId)
        }
        negotiated = nil
        deviceId = nil
    }

    @discardableResult
    public func sendConfig(
        _ config: PenConfig,
        context: ControlHandlerContext
    ) -> Bool {
        lastConfig = config
        guard negotiated != nil else { return false }
        let result = context.send(
            ControlMessage(
                capabilityId: Self.capabilityId,
                messageType: PenStylusMessageType.penConfig,
                body: config.encode()
            )
        )
        return result == .queued
    }
}

private final class PenStylusPolicy: ControlFeaturePolicy {
    func allows(
        direction: ControlPolicyDirection,
        deviceId: Data,
        permission: DevicePermission
    ) -> Bool {
        _ = deviceId
        switch direction {
        case .inbound:
            return InputGate.allows(permission)
        case .outbound:
            return true
        }
    }
}
