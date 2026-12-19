import XCTest
@testable import DuetooCore

private final class RecordingHandler: ControlCapabilityHandler {
    let descriptor: CapabilityDescriptor
    var negotiated: [NegotiatedCapability] = []
    var handled: [ControlMessage] = []
    var resets: [(UInt32, UInt16, ControlStreamOrigin)] = []
    var changes: [ControlStateChange] = []
    var closes: [ControlCloseReason] = []
    var outcome: ControlHandleOutcome = .handled
    var onHandle: ((ControlMessage) -> Void)?

    init(id: UInt16, roles: CapabilityRoles = [.send, .receive], priority: ControlPriority = .interactive) {
        descriptor = CapabilityDescriptor(
            id: id, maxRevision: 1, roles: roles, params: Data([7]), priority: priority
        )
    }

    func sessionDidNegotiate(_ capability: NegotiatedCapability, context: ControlHandlerContext) {
        negotiated.append(capability)
    }

    func handle(_ message: ControlMessage, context: ControlHandlerContext) -> ControlHandleOutcome {
        handled.append(message)
        onHandle?(message)
        return outcome
    }

    func streamDidReset(streamId: UInt32, code: UInt16, origin: ControlStreamOrigin) {
        resets.append((streamId, code, origin))
    }

    func stateDidChange(_ change: ControlStateChange, context: ControlHandlerContext) {
        changes.append(change)
    }

    func sessionDidClose(_ reason: ControlCloseReason) {
        closes.append(reason)
    }
}

private final class TogglePolicy: ControlFeaturePolicy {
    var allowed = true
    var seen: [(ControlPolicyDirection, Data, DevicePermission)] = []

    func allows(direction: ControlPolicyDirection, deviceId: Data, permission: DevicePermission) -> Bool {
        seen.append((direction, deviceId, permission))
        return allowed
    }
}

final class ControlDispatcherTests: XCTestCase {
    private let deviceId = Data(repeating: 9, count: 16)
    private var clock = 0
    private var registry = ControlPolicyRegistry()
    private var policy = TogglePolicy()
    private var handler = RecordingHandler(id: 0x10)

    override func setUp() {
        clock = 0
        registry = ControlPolicyRegistry()
        policy = TogglePolicy()
        handler = RecordingHandler(id: 0x10)
        registry.register(capabilityId: 0x10, policy: policy)
    }

    private func makeDispatcher(
        side: ControlSide = .host,
        extra: [ControlCapabilityHandler] = []
    ) -> ControlDispatcher {
        ControlDispatcher(
            side: side,
            deviceId: deviceId,
            permission: .control,
            registry: registry,
            handlers: [handler] + extra,
            clock: { [unowned self] in self.clock }
        )
    }

    private func peerCaps(_ entries: [CapabilityEntry] = []) -> Data {
        let all = [CapabilityEntry.core(), CapabilityEntry(id: 0x10, maxRevision: 1, roles: [.send, .receive], params: Data([1, 2]))] + entries
        return ControlMessage(
            flags: [.mustUnderstand], capabilityId: 1, messageType: 1,
            body: CapsMessage(entries: all).encode() ?? Data()
        ).encode()
    }

    private func readyHost(extra: [ControlCapabilityHandler] = [], peer: [CapabilityEntry] = []) -> ControlDispatcher {
        let dispatcher = makeDispatcher(extra: extra)
        dispatcher.start()
        _ = dispatcher.drainOutbound()
        dispatcher.receive(peerCaps(peer))
        _ = dispatcher.drainOutbound()
        return dispatcher
    }

    private func inbound(_ message: ControlMessage) -> Data { message.encode() }

    // MARK: send classes and link health (T-29-11, T-29-23)

    func test_sendClassUsesTheDescriptorAndTheNamedStreamsCapability() {
        let realtime = RecordingHandler(id: 0x11, priority: .realtime)
        let bulk = RecordingHandler(id: 0x12, priority: .bulk)
        registry.register(capabilityId: 0x11, policy: policy)
        registry.register(capabilityId: 0x12, policy: policy)
        let entries = [
            CapabilityEntry(id: 0x11, maxRevision: 1, roles: [.send, .receive]),
            CapabilityEntry(id: 0x12, maxRevision: 1, roles: [.send, .receive])
        ]
        let dispatcher = readyHost(extra: [realtime, bulk], peer: entries)
        let flags: ControlFlags = [.realtime, .flowControlled]
        let realtimeStream = dispatcher.requestStream()
        let bulkStream = dispatcher.requestStream()
        XCTAssertEqual(dispatcher.send(ControlMessage(flags: flags, capabilityId: 0x11, messageType: 1, streamId: realtimeStream, body: Data([1]))), .queued)
        XCTAssertEqual(dispatcher.send(ControlMessage(flags: [.flowControlled], capabilityId: 0x12, messageType: 1, streamId: bulkStream, body: Data([1]))), .queued)
        XCTAssertEqual(dispatcher.sendClass(for: ControlMessage(flags: flags, capabilityId: 0x11, messageType: 1, streamId: realtimeStream)), .realtime)
        XCTAssertEqual(dispatcher.sendClass(for: ControlMessage(flags: flags, capabilityId: 0x12, messageType: 1, streamId: bulkStream)), .bulk)
        XCTAssertEqual(dispatcher.sendClass(for: .credit(streamId: bulkStream, bytes: 1)), .bulk)
        XCTAssertEqual(dispatcher.sendClass(for: .credit(streamId: realtimeStream, bytes: 1)), .realtime)
        XCTAssertEqual(dispatcher.sendClass(for: .credit(streamId: 0, bytes: 1)), .realtime)
        XCTAssertEqual(dispatcher.sendClass(for: .credit(streamId: 99, bytes: 1)), .interactive)
        XCTAssertEqual(dispatcher.sendClass(for: .ping(token: 1)), .interactive)
        dispatcher.closeStream(realtimeStream)
        dispatcher.resetStream(realtimeStream, code: 1)
        XCTAssertEqual(dispatcher.sendClass(for: .credit(streamId: 0, bytes: 1)), .interactive)
    }

    func test_linkHealthDefaultsToIdleAndFollowsTheProvider() {
        let dispatcher = makeDispatcher()
        XCTAssertEqual(dispatcher.linkHealth, .idle)
        var health = ControlLinkHealth.idle
        health.bytesInFlight = 42
        dispatcher.linkHealthProvider = { health }
        XCTAssertEqual(dispatcher.linkHealth.bytesInFlight, 42)
    }

    // MARK: registry (T-29-21)

    func test_registryDeniesByDefaultAndAlwaysAllowsCore() {
        let empty = ControlPolicyRegistry()
        XCTAssertTrue(empty.allows(capabilityId: ControlCapabilityId.core, direction: .inbound, deviceId: deviceId, permission: .viewOnly))
        XCTAssertFalse(empty.allows(capabilityId: 0x10, direction: .inbound, deviceId: deviceId, permission: .control))
        XCTAssertTrue(registry.allows(capabilityId: 0x10, direction: .outbound, deviceId: deviceId, permission: .viewOnly))
        XCTAssertEqual(policy.seen.last?.0, .outbound)
        XCTAssertEqual(policy.seen.last?.1, deviceId)
        XCTAssertEqual(policy.seen.last?.2, .viewOnly)
    }

    func test_localCapsListCoreAndEveryHandler() {
        let dispatcher = makeDispatcher(extra: [RecordingHandler(id: 0x11)])
        dispatcher.start()
        let sent = dispatcher.drainOutbound()
        let caps = CapsMessage.decode(sent[0].body)
        XCTAssertEqual(caps?.entries.map(\.id), [1, 0x10, 0x11])
        XCTAssertEqual(caps?.entries[1].params, Data([7]))
    }

    // MARK: negotiation and routing

    func test_negotiationCallsHandlersWithPeerParamsAndReadyState() {
        let dispatcher = readyHost()
        XCTAssertEqual(handler.negotiated.map(\.id), [0x10])
        XCTAssertEqual(handler.negotiated.first?.peerParams, Data([1, 2]))
        XCTAssertEqual(handler.changes, [.channel(.ready)])
        XCTAssertEqual(dispatcher.channelState, .ready)
    }

    func test_handlerWithoutAMatchingPeerCapabilityIsNotNegotiated() {
        let other = RecordingHandler(id: 0x11)
        _ = readyHost(extra: [other])
        XCTAssertTrue(other.negotiated.isEmpty)
        XCTAssertEqual(other.changes, [.channel(.ready)])
    }

    func test_inboundMessagesRouteToTheirHandlerOnly() {
        let other = RecordingHandler(id: 0x11)
        registry.register(capabilityId: 0x11, policy: TogglePolicy())
        let dispatcher = readyHost(extra: [other], peer: [CapabilityEntry(id: 0x11, maxRevision: 1, roles: [.send, .receive])])
        dispatcher.receive(inbound(ControlMessage(capabilityId: 0x11, messageType: 3, body: Data([1]))))
        XCTAssertEqual(other.handled.count, 1)
        XCTAssertTrue(handler.handled.isEmpty)
    }

    func test_peerPongAndErrorAreAbsorbedWithoutReachingHandlers() {
        let dispatcher = readyHost()
        dispatcher.receive(ControlMessage.pong(token: 1).encode())
        dispatcher.receive(ControlMessage.error(
            code: ControlErrorCode.cancelledByUser, refCapability: 0x10, refType: 1, streamId: 0, detail: ""
        ).encode())
        XCTAssertTrue(handler.handled.isEmpty)
        XCTAssertTrue(dispatcher.drainOutbound().isEmpty)
        XCTAssertEqual(dispatcher.channelState, .ready)
    }

    func test_unsupportedTypeIsRejectedOnlyWhenMustUnderstandOrOpeningAStream() {
        let dispatcher = readyHost()
        handler.outcome = .unsupportedType
        dispatcher.receive(inbound(ControlMessage(capabilityId: 0x10, messageType: 99)))
        XCTAssertTrue(dispatcher.drainOutbound().isEmpty)
        dispatcher.receive(inbound(ControlMessage(flags: [.mustUnderstand], capabilityId: 0x10, messageType: 99)))
        let first = dispatcher.drainOutbound()
        XCTAssertEqual(ControlErrorBody.decode(first[0].body)?.code, ControlErrorCode.unsupportedType)
        dispatcher.receive(inbound(ControlMessage(capabilityId: 0x10, messageType: 99, streamId: 1)))
        let second = dispatcher.drainOutbound()
        XCTAssertEqual(second[0].streamId, 1)
        XCTAssertEqual(ControlErrorBody.decode(second[0].body)?.code, ControlErrorCode.unsupportedType)
        XCTAssertEqual(handler.resets.map(\.0), [1])
    }

    func test_handlerCanReplyThroughItsContextDuringHandle() {
        let dispatcher = readyHost()
        handler.onHandle = { [unowned dispatcher] _ in
            XCTAssertEqual(
                dispatcher.send(ControlMessage(capabilityId: 0x10, messageType: 2, body: Data([5]))),
                .queued
            )
        }
        dispatcher.receive(inbound(ControlMessage(capabilityId: 0x10, messageType: 1)))
        let out = dispatcher.drainOutbound()
        XCTAssertEqual(out.map(\.messageType), [2])
    }

    func test_contextSendReportsUnavailableForNonNegotiatedCapabilities() {
        let dispatcher = readyHost()
        XCTAssertEqual(
            dispatcher.send(ControlMessage(capabilityId: 0x20, messageType: 1)),
            .unavailable(.notNegotiated)
        )
    }

    func test_contextStreamHelpersDelegateToTheChannel() {
        let dispatcher = readyHost()
        let id = dispatcher.requestStream()
        XCTAssertEqual(id, 2)
        XCTAssertEqual(dispatcher.send(ControlMessage(capabilityId: 0x10, messageType: 1, streamId: id, body: Data([1]))), .queued)
        _ = dispatcher.drainOutbound()
        dispatcher.closeStream(id)
        XCTAssertEqual(dispatcher.drainOutbound().map(\.messageType), [CoreMessageType.streamClose])
        dispatcher.receive(inbound(ControlMessage(capabilityId: 0x10, messageType: 1, streamId: 1, body: Data(count: 10))))
        dispatcher.consumed(streamId: 1, bytes: 0)
        dispatcher.grantCredit(streamId: 0, bytes: 100)
        XCTAssertEqual(dispatcher.drainOutbound().map(\.messageType), [CoreMessageType.credit])
        dispatcher.resetStream(1, code: ControlErrorCode.cancelledByUser)
        XCTAssertEqual(handler.resets.last?.2, .local)
        XCTAssertEqual(dispatcher.deviceId, deviceId)
        XCTAssertEqual(dispatcher.permission, .control)
        clock = 42
        XCTAssertEqual(dispatcher.now, 42)
    }

    func test_tickDrivesTheHalfCloseBackstop() {
        let dispatcher = readyHost()
        dispatcher.receive(inbound(ControlMessage(flags: [.endStream], capabilityId: 0x10, messageType: 1, streamId: 1)))
        _ = dispatcher.drainOutbound()
        clock = 10_000
        dispatcher.tick()
        XCTAssertEqual(dispatcher.drainOutbound().map(\.messageType), [CoreMessageType.streamClose])
    }

    // MARK: policy re-evaluation (T-29-12, T-29-21)

    func test_reevaluatePolicyResetsOpenStreamsAndNotifiesOnce() {
        let dispatcher = readyHost()
        dispatcher.receive(inbound(ControlMessage(capabilityId: 0x10, messageType: 1, streamId: 1)))
        _ = dispatcher.drainOutbound()
        handler.changes.removeAll()
        policy.allowed = false

        dispatcher.reevaluatePolicy()
        let out = dispatcher.drainOutbound()

        XCTAssertEqual(out.map(\.messageType), [CoreMessageType.streamReset])
        XCTAssertEqual(ControlCoreBody.code(out[0].body), ControlErrorCode.permissionRevoked)
        XCTAssertEqual(handler.changes, [.policy(allowed: false)])
        XCTAssertEqual(handler.resets.last?.1, ControlErrorCode.permissionRevoked)
        dispatcher.reevaluatePolicy(capabilityId: 0x10)
        XCTAssertTrue(dispatcher.drainOutbound().isEmpty)
        XCTAssertEqual(handler.changes, [.policy(allowed: false)])

        dispatcher.receive(inbound(ControlMessage(capabilityId: 0x10, messageType: 1, streamId: 3)))
        XCTAssertEqual(ControlErrorBody.decode(dispatcher.drainOutbound()[0].body)?.code, ControlErrorCode.notPermitted)

        policy.allowed = true
        dispatcher.reevaluatePolicy()
        XCTAssertEqual(handler.changes.last, .policy(allowed: true))
    }

    func test_permissionDidChangeReevaluatesAndNotifiesHandlers() {
        let dispatcher = readyHost()
        handler.changes.removeAll()
        dispatcher.permissionDidChange(old: .control, new: .viewOnly)
        XCTAssertEqual(dispatcher.permission, .viewOnly)
        XCTAssertEqual(handler.changes, [.permission(old: .control, new: .viewOnly)])
        XCTAssertEqual(policy.seen.last?.2, .viewOnly)
    }

    func test_reevaluatingOneUnknownCapabilityIsHarmless() {
        let dispatcher = readyHost()
        dispatcher.reevaluatePolicy(capabilityId: 0x99)
        XCTAssertTrue(dispatcher.drainOutbound().isEmpty)
    }

    // MARK: close reasons (T-29-20)

    func test_sessionDidCloseIsDeliveredExactlyOnce() {
        let dispatcher = readyHost()
        dispatcher.sessionWillClose(.peerEnded)
        dispatcher.sessionDidClose()
        dispatcher.sessionDidClose()
        dispatcher.sessionWillClose(.revoked)
        XCTAssertEqual(handler.closes, [.peerEnded])
    }

    func test_revokedTakesPrecedenceAndResetsLiveStreams() {
        let dispatcher = readyHost()
        dispatcher.receive(inbound(ControlMessage(capabilityId: 0x10, messageType: 1, streamId: 1)))
        _ = dispatcher.drainOutbound()
        dispatcher.sessionWillClose(.connectionLost)
        dispatcher.sessionWillClose(.revoked)
        dispatcher.sessionWillClose(.peerEnded)
        dispatcher.sessionDidClose()
        XCTAssertEqual(handler.closes, [.revoked])
        XCTAssertEqual(handler.resets.last?.1, ControlErrorCode.permissionRevoked)
    }

    func test_closeWithoutAReasonIsConnectionLost() {
        let dispatcher = readyHost()
        dispatcher.sessionDidClose()
        XCTAssertEqual(handler.closes, [.connectionLost])
    }

    func test_channelFailureTellsHandlersOnceAndTheLaterCloseDoesNotRepeat() {
        let dispatcher = makeDispatcher()
        dispatcher.start()
        clock = 5_000
        dispatcher.tick()
        XCTAssertEqual(handler.closes, [.channelFailed(.capsTimeout)])
        XCTAssertEqual(handler.changes, [.channel(.failed(.capsTimeout))])
        dispatcher.sessionWillClose(.peerEnded)
        dispatcher.sessionDidClose()
        XCTAssertEqual(handler.closes, [.channelFailed(.capsTimeout)])
    }

    func test_orderIndependenceOfRevokeAndStreamReset() {
        let dispatcher = readyHost()
        dispatcher.receive(inbound(ControlMessage(capabilityId: 0x10, messageType: 1, streamId: 1)))
        dispatcher.resetStream(1, code: ControlErrorCode.permissionRevoked)
        dispatcher.sessionWillClose(.revoked)
        dispatcher.sessionDidClose()
        XCTAssertEqual(handler.closes, [.revoked])
        XCTAssertEqual(handler.resets.count, 1)
    }

    func test_remoteStreamResetReachesTheOwningHandler() {
        let dispatcher = readyHost()
        dispatcher.receive(inbound(ControlMessage(capabilityId: 0x10, messageType: 1, streamId: 1)))
        dispatcher.receive(inbound(ControlMessage.streamReset(streamId: 1, code: ControlErrorCode.cancelledByUser)))
        XCTAssertEqual(handler.resets.count, 1)
        XCTAssertEqual(handler.resets[0].0, 1)
        XCTAssertEqual(handler.resets[0].1, ControlErrorCode.cancelledByUser)
        XCTAssertEqual(handler.resets[0].2, .remote)
    }
}
