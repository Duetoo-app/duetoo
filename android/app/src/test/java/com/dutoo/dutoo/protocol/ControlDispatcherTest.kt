package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

private class RecordingHandler(id: Int, priority: ControlPriority = ControlPriority.INTERACTIVE) :
    ControlCapabilityHandler {
    override val descriptor = CapabilityDescriptor(
        id,
        1,
        CapabilityRoles.ALL,
        byteArrayOf(7),
        priority
    )
    val negotiated = ArrayList<NegotiatedCapability>()
    val handled = ArrayList<ControlMessage>()
    val resets = ArrayList<Triple<Long, Int, ControlStreamOrigin>>()
    val changes = ArrayList<ControlStateChange>()
    val closes = ArrayList<ControlCloseReason>()
    var outcome = ControlHandleOutcome.HANDLED
    var onHandle: ((ControlMessage) -> Unit)? = null

    override fun sessionDidNegotiate(capability: NegotiatedCapability, context: ControlHandlerContext) {
        negotiated.add(capability)
    }

    override fun handle(message: ControlMessage, context: ControlHandlerContext): ControlHandleOutcome {
        handled.add(message)
        onHandle?.invoke(message)
        return outcome
    }

    override fun streamDidReset(streamId: Long, code: Int, origin: ControlStreamOrigin) {
        resets.add(Triple(streamId, code, origin))
    }

    override fun stateDidChange(change: ControlStateChange, context: ControlHandlerContext) {
        changes.add(change)
    }

    override fun sessionDidClose(reason: ControlCloseReason) {
        closes.add(reason)
    }
}

private class TogglePolicy : ControlFeaturePolicy {
    var allowed = true
    val seen = ArrayList<Triple<ControlPolicyDirection, ByteArray, Int>>()

    override fun allows(direction: ControlPolicyDirection, deviceId: ByteArray, permission: Int): Boolean {
        seen.add(Triple(direction, deviceId, permission))
        return allowed
    }
}

class ControlDispatcherTest {
    private val deviceId = ByteArray(16) { 9 }
    private var clock = 0L
    private var registry = ControlPolicyRegistry()
    private var policy = TogglePolicy()
    private var handler = RecordingHandler(0x10)

    @Before
    fun setUp() {
        clock = 0
        registry = ControlPolicyRegistry()
        policy = TogglePolicy()
        handler = RecordingHandler(0x10)
        registry.register(0x10, policy)
    }

    private fun makeDispatcher(
        side: ControlSide = ControlSide.HOST,
        extra: List<ControlCapabilityHandler> = emptyList()
    ) = ControlDispatcher(
        side,
        deviceId,
        DevicePermission.CONTROL,
        registry,
        listOf(handler) + extra
    ) { clock }

    private fun peerCaps(entries: List<CapabilityEntry> = emptyList()): ByteArray {
        val all = listOf(
            CapabilityEntry.core(),
            CapabilityEntry(0x10, 1, CapabilityRoles.ALL, byteArrayOf(1, 2))
        ) + entries
        val body = CapsMessage(all).encode()!!
        return ControlMessage(ControlFlags.MUST_UNDERSTAND, 1, 1, 0, body).encode()
    }

    private fun readyHost(
        extra: List<ControlCapabilityHandler> = emptyList(),
        peer: List<CapabilityEntry> = emptyList()
    ): ControlDispatcher {
        val dispatcher = makeDispatcher(extra = extra)
        dispatcher.start()
        dispatcher.drainOutbound()
        dispatcher.receive(peerCaps(peer))
        dispatcher.drainOutbound()
        return dispatcher
    }

    private fun msg(cap: Int, type: Int, stream: Long = 0, flags: Int = 0, body: ByteArray = ByteArray(0)) =
        ControlMessage(flags, cap, type, stream, body).encode()

    @Test
    fun registryDeniesByDefaultAndAlwaysAllowsCore() {
        val empty = ControlPolicyRegistry()
        val inbound = ControlPolicyDirection.INBOUND
        assertTrue(empty.allows(ControlCapabilityId.CORE, inbound, deviceId, DevicePermission.VIEW_ONLY))
        assertTrue(!empty.allows(0x10, ControlPolicyDirection.INBOUND, deviceId, DevicePermission.CONTROL))
        assertTrue(registry.allows(0x10, ControlPolicyDirection.OUTBOUND, deviceId, DevicePermission.VIEW_ONLY))
        assertEquals(ControlPolicyDirection.OUTBOUND, policy.seen.last().first)
        assertTrue(policy.seen.last().second.contentEquals(deviceId))
        assertEquals(DevicePermission.VIEW_ONLY, policy.seen.last().third)
    }

    @Test
    fun localCapsListCoreAndEveryHandler() {
        val dispatcher = makeDispatcher(extra = listOf(RecordingHandler(0x11)))
        dispatcher.start()
        val caps = CapsMessage.decode(dispatcher.drainOutbound()[0].body)
        assertEquals(listOf(1, 0x10, 0x11), caps!!.entries.map { it.id })
        assertTrue(caps.entries[1].params.contentEquals(byteArrayOf(7)))
    }

    @Test
    fun negotiationCallsHandlersWithPeerParamsAndReadyState() {
        val dispatcher = readyHost()
        assertEquals(listOf(0x10), handler.negotiated.map { it.id })
        assertTrue(handler.negotiated[0].peerParams.contentEquals(byteArrayOf(1, 2)))
        assertEquals(listOf<ControlStateChange>(ControlStateChange.Channel(ControlChannelState.Ready)), handler.changes)
        assertEquals(ControlChannelState.Ready, dispatcher.channelState)
    }

    @Test
    fun handlerWithoutAMatchingPeerCapabilityIsNotNegotiated() {
        val other = RecordingHandler(0x11)
        readyHost(extra = listOf(other))
        assertTrue(other.negotiated.isEmpty())
        assertEquals(1, other.changes.size)
    }

    @Test
    fun inboundMessagesRouteToTheirHandlerOnly() {
        val other = RecordingHandler(0x11)
        registry.register(0x11, TogglePolicy())
        val dispatcher = readyHost(
            extra = listOf(other),
            peer = listOf(CapabilityEntry(0x11, 1, CapabilityRoles.ALL))
        )
        dispatcher.receive(msg(0x11, 3, body = byteArrayOf(1)))
        assertEquals(1, other.handled.size)
        assertTrue(handler.handled.isEmpty())
    }

    @Test
    fun peerPongAndErrorAreAbsorbedWithoutReachingHandlers() {
        val dispatcher = readyHost()
        dispatcher.receive(ControlMessage.pong(1).encode())
        dispatcher.receive(ControlMessage.error(ControlErrorCode.CANCELLED_BY_USER, 0x10, 1, 0, "").encode())
        assertTrue(handler.handled.isEmpty())
        assertTrue(dispatcher.drainOutbound().isEmpty())
        assertEquals(ControlChannelState.Ready, dispatcher.channelState)
    }

    @Test
    fun unsupportedTypeIsRejectedOnlyWhenMustUnderstandOrOpeningAStream() {
        val dispatcher = readyHost()
        handler.outcome = ControlHandleOutcome.UNSUPPORTED_TYPE
        dispatcher.receive(msg(0x10, 99))
        assertTrue(dispatcher.drainOutbound().isEmpty())
        dispatcher.receive(msg(0x10, 99, flags = ControlFlags.MUST_UNDERSTAND))
        val first = dispatcher.drainOutbound()
        assertEquals(ControlErrorCode.UNSUPPORTED_TYPE, ControlErrorBody.decode(first[0].body)!!.code)
        dispatcher.receive(msg(0x10, 99, stream = 1))
        val second = dispatcher.drainOutbound()
        assertEquals(1L, second[0].streamId)
        assertEquals(ControlErrorCode.UNSUPPORTED_TYPE, ControlErrorBody.decode(second[0].body)!!.code)
        assertEquals(listOf(1L), handler.resets.map { it.first })
    }

    @Test
    fun handlerCanReplyThroughItsContextDuringHandle() {
        val dispatcher = readyHost()
        handler.onHandle = {
            assertEquals(
                ControlSendResult.Queued,
                dispatcher.send(ControlMessage(0, 0x10, 2, 0, byteArrayOf(5)))
            )
        }
        dispatcher.receive(msg(0x10, 1))
        assertEquals(listOf(2), dispatcher.drainOutbound().map { it.messageType })
    }

    @Test
    fun contextSendReportsUnavailableForNonNegotiatedCapabilities() {
        val dispatcher = readyHost()
        assertEquals(
            ControlSendResult.Unavailable(ControlUnavailable.NOT_NEGOTIATED),
            dispatcher.send(ControlMessage(0, 0x20, 1, 0))
        )
    }

    @Test
    fun contextStreamHelpersDelegateToTheChannel() {
        val dispatcher = readyHost()
        val id = dispatcher.requestStream()
        assertEquals(2L, id)
        assertEquals(
            ControlSendResult.Queued,
            dispatcher.send(ControlMessage(0, 0x10, 1, id, byteArrayOf(1)))
        )
        dispatcher.drainOutbound()
        dispatcher.closeStream(id)
        assertEquals(listOf(CoreMessageType.STREAM_CLOSE), dispatcher.drainOutbound().map { it.messageType })
        dispatcher.receive(msg(0x10, 1, stream = 1, body = ByteArray(10)))
        dispatcher.consumed(1, 0)
        dispatcher.grantCredit(0, 100)
        assertEquals(listOf(CoreMessageType.CREDIT), dispatcher.drainOutbound().map { it.messageType })
        dispatcher.resetStream(1, ControlErrorCode.CANCELLED_BY_USER)
        assertEquals(ControlStreamOrigin.LOCAL, handler.resets.last().third)
        assertTrue(dispatcher.deviceId.contentEquals(deviceId))
        assertEquals(DevicePermission.CONTROL, dispatcher.permission)
        clock = 42
        assertEquals(42L, dispatcher.now)
    }

    @Test
    fun tickDrivesTheHalfCloseBackstop() {
        val dispatcher = readyHost()
        dispatcher.receive(msg(0x10, 1, stream = 1, flags = ControlFlags.END_STREAM))
        dispatcher.drainOutbound()
        clock = 10_000
        dispatcher.tick()
        assertEquals(listOf(CoreMessageType.STREAM_CLOSE), dispatcher.drainOutbound().map { it.messageType })
    }

    @Test
    fun reevaluatePolicyResetsOpenStreamsAndNotifiesOnce() {
        val dispatcher = readyHost()
        dispatcher.receive(msg(0x10, 1, stream = 1))
        dispatcher.drainOutbound()
        handler.changes.clear()
        policy.allowed = false

        dispatcher.reevaluatePolicy()
        val out = dispatcher.drainOutbound()

        assertEquals(listOf(CoreMessageType.STREAM_RESET), out.map { it.messageType })
        assertEquals(ControlErrorCode.PERMISSION_REVOKED, ControlCoreBody.code(out[0].body))
        assertEquals(listOf<ControlStateChange>(ControlStateChange.Policy(false)), handler.changes)
        assertEquals(ControlErrorCode.PERMISSION_REVOKED, handler.resets.last().second)
        dispatcher.reevaluatePolicy(0x10)
        assertTrue(dispatcher.drainOutbound().isEmpty())
        assertEquals(1, handler.changes.size)

        dispatcher.receive(msg(0x10, 1, stream = 3))
        assertEquals(
            ControlErrorCode.NOT_PERMITTED,
            ControlErrorBody.decode(dispatcher.drainOutbound()[0].body)!!.code
        )

        policy.allowed = true
        dispatcher.reevaluatePolicy()
        assertEquals(ControlStateChange.Policy(true), handler.changes.last())
    }

    @Test
    fun permissionDidChangeReevaluatesAndNotifiesHandlers() {
        val dispatcher = readyHost()
        handler.changes.clear()
        dispatcher.permissionDidChange(DevicePermission.CONTROL, DevicePermission.VIEW_ONLY)
        assertEquals(DevicePermission.VIEW_ONLY, dispatcher.permission)
        assertEquals(
            listOf<ControlStateChange>(
                ControlStateChange.Permission(DevicePermission.CONTROL, DevicePermission.VIEW_ONLY)
            ),
            handler.changes
        )
        assertEquals(DevicePermission.VIEW_ONLY, policy.seen.last().third)
    }

    @Test
    fun reevaluatingOneUnknownCapabilityIsHarmless() {
        val dispatcher = readyHost()
        dispatcher.reevaluatePolicy(0x99)
        assertTrue(dispatcher.drainOutbound().isEmpty())
    }

    @Test
    fun sessionDidCloseIsDeliveredExactlyOnce() {
        val dispatcher = readyHost()
        dispatcher.sessionWillClose(ControlCloseReason.PeerEnded)
        dispatcher.sessionDidClose()
        dispatcher.sessionDidClose()
        dispatcher.sessionWillClose(ControlCloseReason.Revoked)
        assertEquals(listOf<ControlCloseReason>(ControlCloseReason.PeerEnded), handler.closes)
    }

    @Test
    fun revokedTakesPrecedenceAndResetsLiveStreams() {
        val dispatcher = readyHost()
        dispatcher.receive(msg(0x10, 1, stream = 1))
        dispatcher.drainOutbound()
        dispatcher.sessionWillClose(ControlCloseReason.ConnectionLost)
        dispatcher.sessionWillClose(ControlCloseReason.Revoked)
        dispatcher.sessionWillClose(ControlCloseReason.PeerEnded)
        dispatcher.sessionDidClose()
        assertEquals(listOf<ControlCloseReason>(ControlCloseReason.Revoked), handler.closes)
        assertEquals(ControlErrorCode.PERMISSION_REVOKED, handler.resets.last().second)
    }

    @Test
    fun everyCloseReasonIsDeliveredAsGiven() {
        val reasons = listOf(
            ControlCloseReason.UserDisconnect,
            ControlCloseReason.PeerEnded,
            ControlCloseReason.ConnectionLost,
            ControlCloseReason.CryptoFailure
        )
        reasons.forEach { reason ->
            handler = RecordingHandler(0x10)
            registry.register(0x10, policy)
            val dispatcher = readyHost()
            dispatcher.sessionWillClose(reason)
            dispatcher.sessionDidClose()
            assertEquals(listOf<ControlCloseReason>(reason), handler.closes)
        }
    }

    @Test
    fun closeWithoutAReasonIsConnectionLost() {
        val dispatcher = readyHost()
        dispatcher.sessionDidClose()
        assertEquals(listOf<ControlCloseReason>(ControlCloseReason.ConnectionLost), handler.closes)
    }

    @Test
    fun channelFailureTellsHandlersOnceAndTheLaterCloseDoesNotRepeat() {
        val dispatcher = makeDispatcher()
        dispatcher.start()
        clock = 5_000
        dispatcher.tick()
        val failure = ControlChannelFailure.CAPS_TIMEOUT
        assertEquals(listOf<ControlCloseReason>(ControlCloseReason.ChannelFailed(failure)), handler.closes)
        assertEquals(
            listOf<ControlStateChange>(ControlStateChange.Channel(ControlChannelState.Failed(failure))),
            handler.changes
        )
        dispatcher.sessionWillClose(ControlCloseReason.PeerEnded)
        dispatcher.sessionDidClose()
        assertEquals(1, handler.closes.size)
    }

    @Test
    fun orderIndependenceOfRevokeAndStreamReset() {
        val dispatcher = readyHost()
        dispatcher.receive(msg(0x10, 1, stream = 1))
        dispatcher.resetStream(1, ControlErrorCode.PERMISSION_REVOKED)
        dispatcher.sessionWillClose(ControlCloseReason.Revoked)
        dispatcher.sessionDidClose()
        assertEquals(listOf<ControlCloseReason>(ControlCloseReason.Revoked), handler.closes)
        assertEquals(1, handler.resets.size)
    }

    @Test
    fun remoteStreamResetReachesTheOwningHandler() {
        val dispatcher = readyHost()
        dispatcher.receive(msg(0x10, 1, stream = 1))
        dispatcher.receive(ControlMessage.streamReset(1, ControlErrorCode.CANCELLED_BY_USER).encode())
        assertEquals(1, handler.resets.size)
        assertEquals(Triple(1L, ControlErrorCode.CANCELLED_BY_USER, ControlStreamOrigin.REMOTE), handler.resets[0])
    }

    @Test
    fun sendClassUsesTheDescriptorAndTheNamedStreamsCapability() {
        val realtime = RecordingHandler(0x11, ControlPriority.REALTIME)
        val bulk = RecordingHandler(0x12, ControlPriority.BULK)
        registry.register(0x11, policy)
        registry.register(0x12, policy)
        val entries = listOf(
            CapabilityEntry(0x11, 1, CapabilityRoles.ALL),
            CapabilityEntry(0x12, 1, CapabilityRoles.ALL)
        )
        val dispatcher = readyHost(listOf(realtime, bulk), entries)
        val flags = ControlFlags.REALTIME or ControlFlags.FLOW_CONTROLLED
        val realtimeStream = dispatcher.requestStream()
        val bulkStream = dispatcher.requestStream()
        val first = ControlMessage(flags, 0x11, 1, realtimeStream, byteArrayOf(1))
        val second = ControlMessage(ControlFlags.FLOW_CONTROLLED, 0x12, 1, bulkStream, byteArrayOf(1))
        assertEquals(ControlSendResult.Queued, dispatcher.send(first))
        assertEquals(ControlSendResult.Queued, dispatcher.send(second))
        assertEquals(SendClass.REALTIME, dispatcher.sendClass(first))
        assertEquals(SendClass.BULK, dispatcher.sendClass(second))
        assertEquals(SendClass.BULK, dispatcher.sendClass(ControlMessage.credit(bulkStream, 1)))
        assertEquals(SendClass.REALTIME, dispatcher.sendClass(ControlMessage.credit(realtimeStream, 1)))
        assertEquals(SendClass.REALTIME, dispatcher.sendClass(ControlMessage.credit(0, 1)))
        assertEquals(SendClass.INTERACTIVE, dispatcher.sendClass(ControlMessage.credit(99, 1)))
        assertEquals(SendClass.INTERACTIVE, dispatcher.sendClass(ControlMessage.ping(1)))
        dispatcher.resetStream(realtimeStream, 1)
        assertEquals(SendClass.INTERACTIVE, dispatcher.sendClass(ControlMessage.credit(0, 1)))
    }

    @Test
    fun linkHealthDefaultsToIdleAndFollowsTheProvider() {
        val dispatcher = makeDispatcher()
        assertEquals(ControlLinkHealth.IDLE, dispatcher.linkHealth)
        dispatcher.linkHealthProvider = { ControlLinkHealth.IDLE.copy(bytesInFlight = 42) }
        assertEquals(42, dispatcher.linkHealth.bytesInFlight)
    }
}
