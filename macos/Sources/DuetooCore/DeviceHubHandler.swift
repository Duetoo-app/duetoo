import Foundation

/// Live UI state for a Mac-initiated feature launch tile.
public enum FeatureLaunchState: Equatable, Sendable {
    case idle
    case requesting(requestId: UInt32)
    case awaitingPermission(requestId: UInt32)
    case started
    case failed(String)
}

/// Spec 029 capability handler for `0x0040` (`deviceHub`) on macOS.
///
/// Receives `DEVICE_TELEMETRY` and `FEATURE_START_STATUS` updates from Android,
/// and sends `FEATURE_START_REQUEST` messages initiated from the Devices Hub UI.
public final class DeviceHubHandler: ControlCapabilityHandler {
    public static let capabilityId = ControlCapabilityId.deviceHub

    public private(set) var negotiated = false
    public private(set) var latestTelemetry: DeviceTelemetry?

    private var nextRequestId: UInt32 = 1
    private let onTelemetry: (Data, DeviceTelemetry) -> Void
    private let onFeatureStatus: (Data, FeatureStartStatus) -> Void
    private let onNegotiated: (Data, Bool) -> Void

    public var descriptor: CapabilityDescriptor {
        CapabilityDescriptor(
            id: Self.capabilityId,
            maxRevision: DeviceHubMessages.revision,
            roles: [.send, .receive],
            params: Data(),
            priority: .interactive
        )
    }

    public init(
        onTelemetry: @escaping (Data, DeviceTelemetry) -> Void = { _, _ in },
        onFeatureStatus: @escaping (Data, FeatureStartStatus) -> Void = { _, _ in },
        onNegotiated: @escaping (Data, Bool) -> Void = { _, _ in }
    ) {
        self.onTelemetry = onTelemetry
        self.onFeatureStatus = onFeatureStatus
        self.onNegotiated = onNegotiated
    }

    public static func registerPolicy(in registry: ControlPolicyRegistry) {
        registry.register(capabilityId: capabilityId, policy: DeviceHubFeaturePolicy())
    }

    public func sessionDidNegotiate(
        _ capability: NegotiatedCapability,
        context: ControlHandlerContext
    ) {
        negotiated = capability.id == Self.capabilityId
            && (capability.canSend || capability.canReceive)
        onNegotiated(context.deviceId, negotiated)
    }

    public func handle(
        _ message: ControlMessage,
        context: ControlHandlerContext
    ) -> ControlHandleOutcome {
        guard negotiated, message.capabilityId == Self.capabilityId else {
            return .handled
        }
        switch message.messageType {
        case DeviceHubMessageType.deviceTelemetry:
            guard let telemetry = DeviceTelemetry.decode(message.body) else {
                return .handled
            }
            latestTelemetry = telemetry
            onTelemetry(context.deviceId, telemetry)
            return .handled

        case DeviceHubMessageType.featureStartStatus:
            guard let status = FeatureStartStatus.decode(message.body) else {
                return .handled
            }
            onFeatureStatus(context.deviceId, status)
            return .handled

        default:
            return .unsupportedType
        }
    }

    /// Sends `FEATURE_START_REQUEST` to Android and returns the allocated `requestId`,
    /// or `nil` if the capability is not negotiated or send failed.
    public func requestFeatureStart(
        _ feature: DeviceHubFeature,
        context: ControlHandlerContext
    ) -> UInt32? {
        guard negotiated else { return nil }
        let reqId = nextRequestId
        nextRequestId &+= 1
        if nextRequestId == 0 { nextRequestId = 1 }
        let request = FeatureStartRequest(requestId: reqId, feature: feature)
        let result = context.send(DeviceHubMessages.featureStartRequest(request))
        guard case .queued = result else { return nil }
        return reqId
    }

    public func streamDidReset(
        streamId: UInt32,
        code: UInt16,
        origin: ControlStreamOrigin
    ) {}

    public func stateDidChange(
        _ change: ControlStateChange,
        context: ControlHandlerContext
    ) {}

    public func sessionDidClose(_ reason: ControlCloseReason) {
        negotiated = false
        latestTelemetry = nil
    }
}

private final class DeviceHubFeaturePolicy: ControlFeaturePolicy {
    func allows(
        direction: ControlPolicyDirection,
        deviceId: Data,
        permission: DevicePermission
    ) -> Bool {
        true
    }
}
