import Foundation

/// Routes channel actions to capability handlers and owns policy re-evaluation
/// and the typed close reason. Pure and single-threaded: the owner serializes
/// calls and drains `drainOutbound()` into its send scheduler.
public final class ControlDispatcher: ControlHandlerContext {
    public let deviceId: Data
    public private(set) var permission: DevicePermission
    public var channelState: ControlChannelState { channel.state }
    public var now: Int { clock() }
    public let channel: ControlChannel
    /// Owner-supplied snapshot of the send accounting; idle until the owner sets it.
    public var linkHealthProvider: () -> ControlLinkHealth = { .idle }
    public var linkHealth: ControlLinkHealth { linkHealthProvider() }
    /// Most recent round-trip latency in milliseconds measured via core `PING`/`PONG`.
    public private(set) var lastRttMs: Int?

    private let registry: ControlPolicyRegistry
    private let handlers: [UInt16: ControlCapabilityHandler]
    private let clock: () -> Int
    private var outbox: [ControlMessage] = []
    private var policyState: [UInt16: Bool] = [:]
    private var pendingClose: ControlCloseReason?
    private var closeDelivered = false
    private var pumping = false
    private var nextPingToken: UInt32 = 1
    private var pendingPings: [UInt32: Int] = [:]

    public init(
        side: ControlSide,
        deviceId: Data,
        permission: DevicePermission,
        registry: ControlPolicyRegistry,
        handlers: [ControlCapabilityHandler],
        config: ControlChannelConfig = .standard,
        clock: @escaping () -> Int
    ) {
        self.deviceId = deviceId
        self.permission = permission
        self.registry = registry
        self.clock = clock
        self.handlers = Dictionary(
            uniqueKeysWithValues: handlers.map { ($0.descriptor.id, $0) }
        )
        let entries = handlers.map { $0.descriptor }.sorted { $0.id < $1.id }.map(\.entry)
        channel = ControlChannel(
            side: side,
            localCaps: CapsMessage(entries: [.core()] + entries),
            config: config
        )
        for id in self.handlers.keys {
            policyState[id] = isEnabled(id)
        }
        channel.policyAllows = { [unowned self] capability, direction in
            self.registry.allows(
                capabilityId: capability,
                direction: direction,
                deviceId: self.deviceId,
                permission: self.permission
            )
        }
    }

    // MARK: Owner API

    public func start() {
        channel.start(now: clock())
        pump()
    }

    public func receive(_ plaintext: Data) {
        channel.receive(plaintext, now: clock())
        pump()
    }

    public func tick() {
        channel.tick(now: clock())
        pump()
    }

    /// Queues a core `PING` to measure round-trip latency when the channel is ready.
    @discardableResult
    public func sendPing() -> ControlSendResult {
        guard channel.state == .ready else { return .unavailable(.notReady) }
        let token = nextPingToken
        nextPingToken &+= 1
        if nextPingToken == 0 { nextPingToken = 1 }
        let sentAt = clock()
        // Keep bounded to avoid unbounded growth if peer drops pongs.
        if pendingPings.count >= 8 {
            pendingPings.removeAll()
        }
        pendingPings[token] = sentAt
        channel.sendPing(token: token)
        pump()
        return .queued
    }

    /// Messages the channel wants sent, in order; the owner schedules and seals them.
    public func drainOutbound() -> [ControlMessage] {
        defer { outbox.removeAll() }
        return outbox
    }

    /// Look up a registered capability handler (Spec 021 File Drop send path).
    public func capabilityHandler(id: UInt16) -> ControlCapabilityHandler? {
        handlers[id]
    }

    /// Send-side credit still available on `streamId` (0 when unknown).
    public func sendCreditAvailable(streamId: UInt32) -> UInt32 {
        channel.streams[streamId]?.sendWindow.available ?? 0
    }

    /// Re-asks the policy (one capability, or all) and resets streams that lost access.
    public func reevaluatePolicy(capabilityId: UInt16? = nil) {
        let ids = capabilityId.map { [$0] } ?? handlers.keys.sorted()
        for id in ids where handlers[id] != nil {
            let allowed = isEnabled(id)
            guard policyState[id] != allowed else { continue }
            policyState[id] = allowed
            if !allowed {
                channel.resetStreams(
                    capabilityId: id,
                    code: ControlErrorCode.permissionRevoked
                )
                pump()
            }
            handlers[id]?.stateDidChange(.policy(allowed: allowed), context: self)
        }
        pump()
    }

    public func permissionDidChange(old: DevicePermission, new: DevicePermission) {
        permission = new
        for id in handlers.keys.sorted() {
            handlers[id]?.stateDidChange(.permission(old: old, new: new), context: self)
        }
        reevaluatePolicy()
    }

    /// Records why the session is ending; `.revoked` wins and resets live streams.
    public func sessionWillClose(_ reason: ControlCloseReason) {
        guard !closeDelivered else { return }
        if reason == .revoked, pendingClose != .revoked {
            pendingClose = .revoked
            channel.resetAllStreams(code: ControlErrorCode.permissionRevoked)
            pump()
        } else if pendingClose == nil {
            pendingClose = reason
        }
    }

    /// Delivers `sessionDidClose` to every handler, exactly once per session.
    public func sessionDidClose() {
        deliverClose(pendingClose ?? .connectionLost)
    }

    // MARK: ControlHandlerContext

    public func send(_ message: ControlMessage) -> ControlSendResult {
        let result = channel.send(message, now: clock())
        pump()
        return result
    }

    public func requestStream() -> UInt32 { channel.allocateStreamId() }

    /// The scheduling class the owner must use for `message` (Spec 029 section 2.10).
    public func sendClass(for message: ControlMessage) -> SendClass {
        SendClassifier.classify(
            message,
            priority: handlers[message.capabilityId]?.descriptor.priority,
            streamClass: channel.streams[message.streamId].map(streamClass),
            realtimeStreamOpen: channel.streams.values.contains(where: isRealtimeStream)
        )
    }

    private func streamClass(_ stream: ControlStream) -> SendClass {
        switch handlers[stream.capabilityId]?.descriptor.priority {
        case .realtime where stream.realtime: return .realtime
        case .bulk, .realtime: return .bulk
        default: return .interactive
        }
    }

    private func isRealtimeStream(_ stream: ControlStream) -> Bool {
        stream.realtime && handlers[stream.capabilityId]?.descriptor.priority == .realtime
    }

    public func closeStream(_ streamId: UInt32) {
        channel.closeStream(streamId)
        pump()
    }

    public func resetStream(_ streamId: UInt32, code: UInt16) {
        channel.resetStream(streamId, code: code)
        pump()
    }

    public func consumed(streamId: UInt32, bytes: UInt32) {
        channel.consumed(streamId: streamId, bytes: bytes)
        pump()
    }

    public func grantCredit(streamId: UInt32, bytes: UInt32) {
        channel.grantCredit(streamId: streamId, bytes: bytes)
        pump()
    }

    // MARK: Action loop

    private func isEnabled(_ id: UInt16) -> Bool {
        [ControlPolicyDirection.inbound, .outbound].contains {
            registry.allows(
                capabilityId: id,
                direction: $0,
                deviceId: deviceId,
                permission: permission
            )
        }
    }

    private func pump() {
        guard !pumping else { return }
        pumping = true
        defer { pumping = false }
        var batch = channel.drain()
        while !batch.isEmpty {
            batch.forEach(apply)
            batch = channel.drain()
        }
    }

    private func apply(_ action: ControlAction) {
        switch action {
        case .send(let message):
            outbox.append(message)
        case .deliver(let message):
            let outcome = handlers[message.capabilityId]?.handle(message, context: self)
            if outcome == .unsupportedType { channel.rejectUnsupportedType(message) }
        case .negotiated(let negotiation):
            for id in negotiation.capabilities.keys.sorted() {
                guard let capability = negotiation.capabilities[id] else { continue }
                handlers[id]?.sessionDidNegotiate(capability, context: self)
            }
        case .stateChanged(let state):
            stateDidChange(state)
        case .streamReset(let id, let capabilityId, let code, let origin):
            handlers[capabilityId]?.streamDidReset(streamId: id, code: code, origin: origin)
        case .pong(let token):
            recordPong(token: token)
        case .peerError:
            break
        }
    }

    private func recordPong(token: UInt32) {
        if let sentAt = pendingPings.removeValue(forKey: token) {
            lastRttMs = max(0, clock() - sentAt)
        }
    }

    private func stateDidChange(_ state: ControlChannelState) {
        for id in handlers.keys.sorted() {
            handlers[id]?.stateDidChange(.channel(state), context: self)
        }
        if case .failed(let failure) = state {
            deliverClose(.channelFailed(failure))
        }
    }

    private func deliverClose(_ reason: ControlCloseReason) {
        guard !closeDelivered else { return }
        closeDelivered = true
        for id in handlers.keys.sorted() {
            handlers[id]?.sessionDidClose(reason)
        }
    }
}
