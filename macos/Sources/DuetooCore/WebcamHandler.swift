import Foundation

/// Mac `ControlCapabilityHandler` for `0x0033 WEBCAM_MIC` (Spec 027).
public final class WebcamHandler: ControlCapabilityHandler {
    public static let capabilityId = ControlCapabilityId.webcamMic

    public var descriptor: CapabilityDescriptor {
        CapabilityDescriptor(
            id: Self.capabilityId,
            maxRevision: 1,
            roles: [.send, .receive],
            // TLV 0x01 codecs = AVC|HEVC (0x03), TLV 0x02 cameras = Rear|Front (0x03).
            params: Data([0x01, 0x01, 0x03, 0x02, 0x01, 0x03]),
            priority: .realtime
        )
    }

    public private(set) var negotiated: NegotiatedCapability?
    public let session = WebcamSession()
    private var deviceId: Data?
    private let onEffects: (Data, [WebcamSessionEffect]) -> Void

    public init(onEffects: @escaping (Data, [WebcamSessionEffect]) -> Void) {
        self.onEffects = onEffects
    }

    public static func registerPolicy(in registry: ControlPolicyRegistry) {
        registry.register(capabilityId: capabilityId, policy: AlwaysAllowWebcamPolicy())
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
        case WebcamMessageType.camAccept:
            if let accept = WebcamAccept.decode(message.body) {
                emit(session.onAccept(accept), for: context.deviceId)
            }
            return .handled
        case WebcamMessageType.camDecline:
            if let decline = WebcamDecline.decode(message.body) {
                emit(session.onDecline(decline.reason), for: context.deviceId)
            }
            return .handled
        case WebcamMessageType.camVideoFrame, WebcamMessageType.camAudioFrame:
            if message.streamId > 0 {
                context.consumed(
                    streamId: message.streamId,
                    bytes: UInt32(message.body.count)
                )
            }
            handleMediaFrame(message, deviceId: context.deviceId)
            return .handled
        case WebcamMessageType.camStop:
            if let stop = WebcamStop.decode(message.body) {
                emit(session.stop(reason: stop.reason), for: context.deviceId)
            }
            return .handled
        default:
            return .unsupportedType
        }
    }

    private func handleMediaFrame(_ message: ControlMessage, deviceId: Data) {
        if message.messageType == WebcamMessageType.camVideoFrame {
            if let frame = WebcamVideoFrame.decode(message.body) {
                emit(session.onVideoFrame(frame), for: deviceId)
            }
        } else if let frame = WebcamAudioFrame.decode(message.body) {
            emit(session.onAudioFrame(frame), for: deviceId)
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
        let effects = session.stop(reason: .disconnect)
        if let deviceId, !effects.isEmpty {
            onEffects(deviceId, effects)
        }
        negotiated = nil
        deviceId = nil
    }

    @discardableResult
    public func sendRequest(_ request: WebcamRequest, context: ControlHandlerContext) -> Bool {
        guard session.beginRequest(request) else { return false }
        return send(type: WebcamMessageType.camRequest, body: request.encode(), context: context)
    }

    @discardableResult
    public func sendConfig(_ config: WebcamConfig, context: ControlHandlerContext) -> Bool {
        guard session.updateConfig(config) else { return false }
        return send(type: WebcamMessageType.camConfig, body: config.encode(), context: context)
    }

    @discardableResult
    public func sendStop(_ reason: WebcamStopReason, context: ControlHandlerContext) -> Bool {
        let effects = session.stop(reason: reason)
        if let deviceId, !effects.isEmpty {
            onEffects(deviceId, effects)
        }
        return send(type: WebcamMessageType.camStop, body: WebcamStop(reason: reason).encode(), context: context)
    }

    private func emit(_ effects: [WebcamSessionEffect], for deviceId: Data) {
        if !effects.isEmpty {
            onEffects(deviceId, effects)
        }
    }

    private func send(type: UInt16, body: Data, context: ControlHandlerContext) -> Bool {
        context.send(
            ControlMessage(capabilityId: Self.capabilityId, messageType: type, body: body)
        ) == .queued
    }
}

private final class AlwaysAllowWebcamPolicy: ControlFeaturePolicy {
    func allows(
        direction: ControlPolicyDirection,
        deviceId: Data,
        permission: DevicePermission
    ) -> Bool {
        _ = (direction, deviceId, permission)
        return true
    }
}
