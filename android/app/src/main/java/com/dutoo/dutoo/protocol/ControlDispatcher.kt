package com.dutoo.dutoo.protocol

/**
 * Routes channel actions to capability handlers and owns policy re-evaluation and the
 * typed close reason. Pure and single-threaded: the owner serializes calls and drains
 * [drainOutbound] into its send scheduler.
 */
@Suppress("LongParameterList")
class ControlDispatcher(
    side: ControlSide,
    override val deviceId: ByteArray,
    permission: Int,
    private val registry: ControlPolicyRegistry,
    handlers: List<ControlCapabilityHandler>,
    config: ControlChannelConfig = ControlChannelConfig(),
    private val clock: () -> Long
) : ControlHandlerContext {
    override var permission: Int = permission
        private set
    override val channelState: ControlChannelState get() = channel.state
    override val now: Long get() = clock()

    /** Owner-supplied snapshot of the send accounting; idle until the owner sets it. */
    var linkHealthProvider: () -> ControlLinkHealth = { ControlLinkHealth.IDLE }
    override val linkHealth: ControlLinkHealth get() = linkHealthProvider()

    val channel: ControlChannel
    private val handlers: Map<Int, ControlCapabilityHandler> = handlers.associateBy { it.descriptor.id }
    private val outbox = ArrayList<ControlMessage>()
    private val policyState = HashMap<Int, Boolean>()
    private var pendingClose: ControlCloseReason? = null
    private var closeDelivered = false
    private var pumping = false

    init {
        val entries = handlers.map { it.descriptor }.sortedBy { it.id }.map { it.entry }
        channel = ControlChannel(side, CapsMessage(listOf(CapabilityEntry.core()) + entries), config)
        this.handlers.keys.forEach { policyState[it] = isEnabled(it) }
        channel.policyAllows = { capability, direction ->
            registry.allows(capability, direction, this.deviceId, this.permission)
        }
    }

    // region owner API

    fun start() {
        channel.start(clock())
        pump()
    }

    fun receive(plaintext: ByteArray) {
        channel.receive(plaintext, clock())
        pump()
    }

    fun tick() {
        channel.tick(clock())
        pump()
    }

    /** Messages the channel wants sent, in order; the owner schedules and seals them. */
    fun drainOutbound(): List<ControlMessage> {
        val out = ArrayList(outbox)
        outbox.clear()
        return out
    }

    /** Re-asks the policy (one capability, or all) and resets streams that lost access. */
    fun reevaluatePolicy(capabilityId: Int? = null) {
        val ids = if (capabilityId == null) handlers.keys.sorted() else listOf(capabilityId)
        ids.filter { it in handlers }.forEach(::reevaluate)
        pump()
    }

    private fun reevaluate(id: Int) {
        val allowed = isEnabled(id)
        if (policyState[id] == allowed) return
        policyState[id] = allowed
        if (!allowed) {
            channel.resetStreams(id, ControlErrorCode.PERMISSION_REVOKED)
            pump()
        }
        handlers[id]?.stateDidChange(ControlStateChange.Policy(allowed), this)
    }

    fun permissionDidChange(old: Int, new: Int) {
        permission = new
        handlers.keys.sorted().forEach { handlers[it]?.stateDidChange(ControlStateChange.Permission(old, new), this) }
        reevaluatePolicy()
    }

    /** Records why the session is ending; `Revoked` wins and resets live streams. */
    fun sessionWillClose(reason: ControlCloseReason) {
        if (closeDelivered) return
        if (reason == ControlCloseReason.Revoked && pendingClose != ControlCloseReason.Revoked) {
            pendingClose = ControlCloseReason.Revoked
            channel.resetAllStreams(ControlErrorCode.PERMISSION_REVOKED)
            pump()
        } else if (pendingClose == null) {
            pendingClose = reason
        }
    }

    /** Delivers `sessionDidClose` to every handler, exactly once per session. */
    fun sessionDidClose() {
        deliverClose(pendingClose ?: ControlCloseReason.ConnectionLost)
    }

    // endregion

    // region handler context

    override fun send(message: ControlMessage): ControlSendResult =
        channel.send(message, clock()).also { pump() }

    override fun requestStream(): Long = channel.allocateStreamId()

    /** The scheduling class the owner must use for [message] (Spec 029 section 2.10). */
    fun sendClass(message: ControlMessage): SendClass = SendClassifier.classify(
        message,
        handlers[message.capabilityId]?.descriptor?.priority,
        channel.streams[message.streamId]?.let(::streamClass),
        channel.streams.values.any(::isRealtimeStream)
    )

    private fun streamClass(stream: ControlStream): SendClass =
        when (handlers[stream.capabilityId]?.descriptor?.priority) {
            ControlPriority.REALTIME -> if (stream.realtime) SendClass.REALTIME else SendClass.BULK
            ControlPriority.BULK -> SendClass.BULK
            else -> SendClass.INTERACTIVE
        }

    private fun isRealtimeStream(stream: ControlStream): Boolean =
        stream.realtime && handlers[stream.capabilityId]?.descriptor?.priority == ControlPriority.REALTIME

    override fun closeStream(streamId: Long) {
        channel.closeStream(streamId)
        pump()
    }

    override fun resetStream(streamId: Long, code: Int) {
        channel.resetStream(streamId, code)
        pump()
    }

    override fun consumed(streamId: Long, bytes: Long) {
        channel.consumed(streamId, bytes)
        pump()
    }

    override fun grantCredit(streamId: Long, bytes: Long) {
        channel.grantCredit(streamId, bytes)
        pump()
    }

    // endregion

    private fun isEnabled(id: Int): Boolean = ControlPolicyDirection.values().any {
        registry.allows(id, it, deviceId, permission)
    }

    private fun pump() {
        if (pumping) return
        pumping = true
        try {
            var batch = channel.drain()
            while (batch.isNotEmpty()) {
                batch.forEach(::apply)
                batch = channel.drain()
            }
        } finally {
            pumping = false
        }
    }

    private fun apply(action: ControlAction) {
        when (action) {
            is ControlAction.Send -> outbox.add(action.message)
            is ControlAction.Deliver -> {
                val outcome = handlers[action.message.capabilityId]?.handle(action.message, this)
                if (outcome == ControlHandleOutcome.UNSUPPORTED_TYPE) channel.rejectUnsupportedType(action.message)
            }
            is ControlAction.Negotiated -> action.negotiation.capabilities.keys.sorted().forEach { id ->
                action.negotiation.capabilities[id]?.let { handlers[id]?.sessionDidNegotiate(it, this) }
            }
            is ControlAction.StateChanged -> stateDidChange(action.state)
            is ControlAction.StreamReset ->
                handlers[action.capabilityId]?.streamDidReset(action.streamId, action.code, action.origin)
            is ControlAction.Pong, is ControlAction.PeerError -> Unit
        }
    }

    private fun stateDidChange(state: ControlChannelState) {
        handlers.keys.sorted().forEach { handlers[it]?.stateDidChange(ControlStateChange.Channel(state), this) }
        if (state is ControlChannelState.Failed) deliverClose(ControlCloseReason.ChannelFailed(state.failure))
    }

    private fun deliverClose(reason: ControlCloseReason) {
        if (closeDelivered) return
        closeDelivered = true
        handlers.keys.sorted().forEach { handlers[it]?.sessionDidClose(reason) }
    }
}
