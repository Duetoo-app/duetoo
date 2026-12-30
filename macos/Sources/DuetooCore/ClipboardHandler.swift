import Foundation

/// Feature policy: CLIPBOARD allowed only for trusted (remembered) sessions.
public final class ClipboardFeaturePolicy: ControlFeaturePolicy {
    private let hasTrustRecord: (Data) -> Bool

    public init(hasTrustRecord: @escaping (Data) -> Bool) {
        self.hasTrustRecord = hasTrustRecord
    }

    public func allows(
        direction: ControlPolicyDirection,
        deviceId: Data,
        permission: DevicePermission
    ) -> Bool {
        hasTrustRecord(deviceId)
    }
}

/// 029 `ControlCapabilityHandler` for CLIPBOARD (Spec 022).
///
/// One instance may serve multiple sessions when each call uses
/// `context.deviceId`; typical wiring is one handler per `HostSession`.
public final class ClipboardHandler: ControlCapabilityHandler {
    public let descriptor = ClipboardParams.descriptor

    private let hub: ClipboardHub
    private let trustRecord: (Data) -> TrustRecord?
    private let onIndicate: (Data, ClipboardIndicatorEvent) -> Void
    private var peerMaxByDevice: [Data: Int] = [:]
    private var negotiatedDevices: Set<Data> = []
    private var openStreams: [Data: UInt32] = [:]

    public init(
        hub: ClipboardHub,
        trustRecord: @escaping (Data) -> TrustRecord? = { _ in nil },
        onIndicate: @escaping (Data, ClipboardIndicatorEvent) -> Void = { _, _ in }
    ) {
        self.hub = hub
        self.trustRecord = trustRecord
        self.onIndicate = onIndicate
    }

    public static func registerPolicy(
        in registry: ControlPolicyRegistry,
        hasTrustRecord: @escaping (Data) -> Bool
    ) {
        registry.register(
            capabilityId: ControlCapabilityId.clipboard,
            policy: ClipboardFeaturePolicy(hasTrustRecord: hasTrustRecord)
        )
    }

    public func sessionDidNegotiate(
        _ capability: NegotiatedCapability,
        context: ControlHandlerContext
    ) {
        let deviceId = context.deviceId
        let usable = capability.isUsable
        if usable {
            negotiatedDevices.insert(deviceId)
        } else {
            negotiatedDevices.remove(deviceId)
            return
        }
        let peerMax = ClipboardParams.decodeMaxTextBytes(capability.peerParams)
        peerMaxByDevice[deviceId] = peerMax
        let events = hub.attach(
            deviceId: deviceId,
            record: trustRecord(deviceId),
            permission: context.permission,
            peerMaxTextBytes: peerMax
        )
        execute(events, context: context)
    }

    public func handle(
        _ message: ControlMessage,
        context: ControlHandlerContext
    ) -> ControlHandleOutcome {
        let deviceId = context.deviceId
        guard negotiatedDevices.contains(deviceId) else { return .handled }
        switch message.messageType {
        case ClipboardMessageType.state:
            guard let bits = ClipboardMessages.decodeState(message.body) else {
                return .handled
            }
            execute(hub.peerState(bits, deviceId: deviceId), context: context)
            return .handled
        case ClipboardMessageType.text:
            return handleText(message, context: context)
        case ClipboardMessageType.result:
            guard let decoded = ClipboardMessages.decodeResult(message.body) else {
                return .handled
            }
            onIndicate(deviceId, .result(decoded.result))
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
        openStreams = openStreams.filter { $0.value != streamId }
    }

    public func stateDidChange(
        _ change: ControlStateChange,
        context: ControlHandlerContext
    ) {
        let deviceId = context.deviceId
        switch change {
        case .permission(_, let new):
            execute(hub.setPermission(new, deviceId: deviceId), context: context)
        case .channel(let state):
            if case .ready = state {
                break
            }
            onIndicate(deviceId, .channelUnavailable)
        case .policy:
            break
        }
    }

    public func sessionDidClose(_ reason: ControlCloseReason) {
        // HostSession closes per connection; detach all engines this handler attached
        // when the owner tears down. NetworkServer also calls hub.detach on forget.
        for deviceId in negotiatedDevices {
            hub.detach(deviceId: deviceId)
        }
        negotiatedDevices.removeAll()
        peerMaxByDevice.removeAll()
        openStreams.removeAll()
    }

    public func detachDevice(_ deviceId: Data) {
        hub.detach(deviceId: deviceId)
        negotiatedDevices.remove(deviceId)
        peerMaxByDevice.removeValue(forKey: deviceId)
        openStreams.removeValue(forKey: deviceId)
    }

    private func handleText(
        _ message: ControlMessage,
        context: ControlHandlerContext
    ) -> ControlHandleOutcome {
        let deviceId = context.deviceId
        guard let decoded = ClipboardMessages.decodeText(message.body) else {
            return .handled
        }
        if message.streamId != 0 {
            context.consumed(
                streamId: message.streamId,
                bytes: UInt32(message.body.count)
            )
        }
        let events = hub.remoteText(
            deviceId: deviceId,
            clipId: decoded.clipId,
            flags: decoded.flags,
            text: decoded.text,
            streamId: message.streamId,
            now: context.now
        )
        for event in events {
            if case .command(_, .apply(let text, let clipId, let concealed)) = event {
                _ = hub.applyWrite(
                    deviceId: deviceId,
                    text: text,
                    clipId: clipId,
                    concealed: concealed
                )
            }
        }
        execute(events, context: context)
        return .handled
    }

    private func execute(
        _ events: [ClipboardHubEvent],
        context: ControlHandlerContext
    ) {
        let deviceId = context.deviceId
        for event in events {
            switch event {
            case .indicate(let id, let indicator):
                onIndicate(id ?? deviceId, indicator)
            case .command(let id, let command):
                guard id == deviceId || matchesRelay(id, command) else {
                    // Relay sends for other devices are executed by the owning
                    // session's poll/send path via hub events on that device.
                    continue
                }
                run(command, context: context)
            }
        }
    }

    private func matchesRelay(_ id: Data, _ command: ClipboardCommand) -> Bool {
        if case .sendText = command { return false }
        return true
    }

    private func run(_ command: ClipboardCommand, context: ControlHandlerContext) {
        switch command {
        case .sendState(let bits):
            dropIfNeeded(context.send(ClipboardMessages.controlState(bits)))
        case .sendText(let clipId, let flags, let text):
            sendText(clipId: clipId, flags: flags, text: text, context: context)
        case .reply(let clipId, let result, let streamId):
            dropIfNeeded(
                context.send(
                    ClipboardMessages.controlResult(
                        clipId: clipId,
                        result: result,
                        streamId: streamId
                    )
                )
            )
        case .apply, .wakeAt:
            break
        case .indicate(let indicator):
            onIndicate(context.deviceId, indicator)
        }
    }

    private func sendText(
        clipId: UInt64,
        flags: UInt8,
        text: Data,
        context: ControlHandlerContext
    ) {
        let streamId: UInt32
        if ClipboardMessages.requiresStream(textByteCount: text.count) {
            streamId = context.requestStream()
            openStreams[context.deviceId] = streamId
        } else {
            streamId = 0
        }
        let message = ClipboardMessages.controlText(
            clipId: clipId,
            flags: flags,
            text: text,
            streamId: streamId
        )
        dropIfNeeded(context.send(message))
        if streamId != 0 {
            context.closeStream(streamId)
            openStreams[context.deviceId] = nil
        }
    }

    private func dropIfNeeded(_ result: ControlSendResult) {
        // FR-022-33: deferred/unavailable ⇒ drop, never retry.
        _ = result
    }
}
