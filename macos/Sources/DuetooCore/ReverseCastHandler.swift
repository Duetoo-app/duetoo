import Foundation

/// Spec 029 capability handler for `0x0030` (logic only; UI via session effects).
public final class ReverseCastHandler: ControlCapabilityHandler {
    public static let capabilityId = ControlCapabilityId.reverseCast

    private let consentStore: CastConsentStore
    private let hostParams: ReverseCastCapability.HostParams
    private let trustEpoch: () -> TrustEpoch
    private let onEffects: (Data, [ReverseCastSession.Effect]) -> Void

    private var negotiated = false
    private var peerParams: ReverseCastCapability.PhoneParams?
    private var sessions: [Data: ReverseCastSession] = [:]
    private var macInitiatedDeadlines: [Data: Int] = [:]
    private var activeCount = 0

    public var descriptor: CapabilityDescriptor {
        ReverseCastCapability.hostDescriptor(params: hostParams)
            ?? CapabilityDescriptor(
                id: Self.capabilityId,
                maxRevision: 1,
                roles: .receive,
                params: Data(),
                priority: .realtime
            )
    }

    public init(
        consentStore: CastConsentStore,
        hostParams: ReverseCastCapability.HostParams,
        trustEpoch: @escaping () -> TrustEpoch = { TrustEpoch(rawValue: 0) },
        onEffects: @escaping (Data, [ReverseCastSession.Effect]) -> Void = { _, _ in }
    ) {
        self.consentStore = consentStore
        self.hostParams = hostParams
        self.trustEpoch = trustEpoch
        self.onEffects = onEffects
    }

    public static func registerPolicy(in registry: ControlPolicyRegistry) {
        registry.register(capabilityId: capabilityId, policy: ReverseCastFeaturePolicy())
    }

    public func sessionDidNegotiate(
        _ capability: NegotiatedCapability,
        context: ControlHandlerContext
    ) {
        negotiated = capability.id == Self.capabilityId && capability.canReceive
        peerParams = ReverseCastCapability.PhoneParams.decode(capability.peerParams)
    }

    // swiftlint:disable:next cyclomatic_complexity
    public func handle(
        _ message: ControlMessage,
        context: ControlHandlerContext
    ) -> ControlHandleOutcome {
        guard negotiated, message.capabilityId == Self.capabilityId else {
            return .handled
        }
        var session = sessions[context.deviceId] ?? ReverseCastSession()
        let effects: [ReverseCastSession.Effect]
        switch message.messageType {
        case ReverseCastMessageType.request:
            effects = handleRequest(message, context: context, session: &session)
        case ReverseCastMessageType.config:
            guard let config = CastConfig.decode(message.body) else {
                return .handled
            }
            effects = session.handleConfig(config, nowMs: context.now)
        case ReverseCastMessageType.frame:
            guard let parsed = CastFrameHeader.decode(message.body) else {
                return .handled
            }
            context.consumed(
                streamId: message.streamId,
                bytes: UInt32(message.body.count)
            )
            effects = session.handleFrame(
                header: parsed.0,
                data: parsed.1,
                nowMs: context.now
            )
        case ReverseCastMessageType.state:
            guard let state = ReverseCastMessages.decodeState(message.body) else {
                return .handled
            }
            effects = session.handleState(state)
        case ReverseCastMessageType.stop:
            let reason = ReverseCastMessages.decodeReason(message.body)
                ?? ReverseCastReason.sessionEnded
            effects = session.handleStop(reason: reason)
        case ReverseCastMessageType.localVideoSuspend:
            guard let suspended = ReverseCastMessages.decodeSuspend(message.body)
            else { return .handled }
            effects = session.handleLocalSuspend(suspended)
        default:
            return .unsupportedType
        }
        apply(effects, to: &session, context: context, streamId: message.streamId)
        sessions[context.deviceId] = session
        return .handled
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
        for deviceId in Array(sessions.keys) {
            var session = sessions[deviceId] ?? ReverseCastSession()
            let effects = session.sessionClosed()
            onEffects(deviceId, effects)
            sessions[deviceId] = session
        }
        sessions.removeAll()
        activeCount = 0
        negotiated = false
    }

    public func clearConsent(deviceId: Data) {
        consentStore.clear(deviceId: deviceId)
    }

    /// Marks the next incoming `CastRequest` from `deviceId` (within `ttlMs`) as
    /// already approved because the Mac user initiated Reverse Cast from the Devices Hub.
    public func preauthorizeMacInitiatedRequest(
        deviceId: Data,
        nowMs: Int,
        ttlMs: Int = 30_000
    ) {
        macInitiatedDeadlines[deviceId] = nowMs + ttlMs
    }

    public func userAccepted(
        deviceId: Data,
        remember: Bool,
        context: ControlHandlerContext
    ) {
        guard var session = sessions[deviceId],
              case .asking(let streamId, let request, _) = session.state
        else { return }
        if remember {
            consentStore.save(
                deviceId: deviceId,
                epoch: trustEpoch(),
                consent: .allowed
            )
        }
        let accept = makeAccept(for: request)
        let result = session.userShow(
            accept: accept,
            remember: remember,
            nowMs: context.now
        )
        apply(result.effects, to: &session, context: context, streamId: streamId)
        sessions[deviceId] = session
    }

    public func userDeclined(deviceId: Data, context: ControlHandlerContext) {
        guard var session = sessions[deviceId] else { return }
        let effects = session.userDecline(nowMs: context.now)
        apply(effects, to: &session, context: context, streamId: 0)
        sessions[deviceId] = session
    }

    private func handleRequest(
        _ message: ControlMessage,
        context: ControlHandlerContext,
        session: inout ReverseCastSession
    ) -> [ReverseCastSession.Effect] {
        guard let request = CastRequest.decode(message.body) else { return [] }
        let macPreauthorized: Bool
        if let deadline = macInitiatedDeadlines.removeValue(forKey: context.deviceId) {
            macPreauthorized = context.now <= deadline
        } else {
            macPreauthorized = false
        }
        // If a previous attempt was left waiting in asking/accepted (never went live),
        // reset it so a fresh cast request is not silently declined as already casting.
        switch session.state {
        case .asking, .ended:
            session = ReverseCastSession()
        case .accepted:
            activeCount = max(0, activeCount - 1)
            session = ReverseCastSession()
        case .idle, .live:
            break
        }
        let stored: CastConsent = macPreauthorized
            ? .allowed
            : consentStore.load(
                deviceId: context.deviceId,
                epoch: trustEpoch()
            )
        let decision = CastConsentPolicy.decide(
            stored: stored,
            activeViewers: activeCount,
            maxViewers: Int(hostParams.maxViewers),
            alreadyCastingThisDevice: session.state != .idle
        )
        let accept = makeAccept(for: request)
        return session.handleRequest(
            streamId: message.streamId,
            request: request,
            consent: decision,
            accept: accept,
            nowMs: context.now
        )
    }

    private func makeAccept(for request: CastRequest) -> CastAccept {
        let codec = CastQualityPlan.chooseCodec(
            phoneMask: request.codecMask,
            hostMask: hostParams.decodeCodecMask
        )
        let streamCodec: StreamCodec = codec == .hevc ? .hevc : .avc
        let target = CastQualityPlan.target(
            screenWidth: Int(request.screenWidth),
            screenHeight: Int(request.screenHeight),
            preset: QualityPreset.current(),
            link: .wifi,
            codec: streamCodec,
            macToPhoneVideoActive: true,
            hostMaxPixels: Int(hostParams.maxPixels)
        )
        return CastAccept(
            codec: codec,
            maxPixels: UInt32(target.maxPixels),
            fps: UInt8(target.fps),
            targetBps: UInt32(target.targetBps),
            idrIntervalMs: 2000
        )
    }

    // swiftlint:disable:next cyclomatic_complexity
    private func apply(
        _ effects: [ReverseCastSession.Effect],
        to session: inout ReverseCastSession,
        context: ControlHandlerContext,
        streamId: UInt32
    ) {
        let sid: UInt32 = {
            switch session.state {
            case .asking(let id, _, _), .accepted(let id, _), .live(let id, _):
                return id
            default:
                return streamId
            }
        }()
        for effect in effects {
            switch effect {
            case .sendAccept(let body):
                _ = context.send(ReverseCastMessages.accept(streamId: sid, body: body))
                activeCount += 1
            case .sendDecline(let reason):
                _ = context.send(
                    ReverseCastMessages.decline(streamId: sid, reason: reason)
                )
            case .sendStop(let reason):
                _ = context.send(
                    ReverseCastMessages.stop(streamId: sid, reason: reason)
                )
                activeCount = max(0, activeCount - 1)
            case .sendKeyframeRequest(let reason):
                let seq: UInt16
                if case .live(_, let config) = session.state {
                    seq = config.configSeq
                } else {
                    seq = 1
                }
                _ = context.send(
                    ReverseCastMessages.keyframeRequest(
                        streamId: sid,
                        configSeq: seq,
                        reason: reason
                    )
                )
            case .grantCredit(let bytes):
                context.grantCredit(streamId: sid, bytes: bytes)
                context.grantCredit(streamId: 0, bytes: bytes)
            case .withholdCredit:
                break
            case .closeWindow:
                activeCount = max(0, activeCount - 1)
            default:
                break
            }
        }
        onEffects(context.deviceId, effects)
    }
}

private final class ReverseCastFeaturePolicy: ControlFeaturePolicy {
    func allows(
        direction: ControlPolicyDirection,
        deviceId: Data,
        permission: DevicePermission
    ) -> Bool {
        // View-only devices may cast (S4 / F10).
        true
    }
}
