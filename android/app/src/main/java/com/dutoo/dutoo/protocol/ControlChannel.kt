package com.dutoo.dutoo.protocol

enum class ControlSide { HOST, DEVICE }

/** Tunable bounds for one channel (Spec 029 section 2.9, all `[TUNE]`). */
@Suppress("LongParameterList")
class ControlChannelConfig(
    val capsTimeoutMs: Long = 5_000,
    val halfCloseGraceMs: Long = 5_000,
    val violationLimit: Int = 5,
    val violationWindowMs: Long = 30_000,
    val deniedLimit: Int = 3,
    val deniedWindowMs: Long = 60_000,
    val rateBurst: Int = 50,
    val ratePerSecond: Int = 100,
    val rateErrorIntervalMs: Long = 1_000,
    val maxNonFlowBody: Int = 4_096
)

enum class ControlChannelFailure(val label: String) {
    CAPS_TIMEOUT("capsTimeout"),
    CORE_MISSING("coreMissing"),
    CORE_PARAMS("coreParams"),
    VIOLATIONS("violations")
}

sealed class ControlChannelState {
    object Off : ControlChannelState()
    object AwaitPeerCaps : ControlChannelState()
    object Ready : ControlChannelState()
    data class Failed(val failure: ControlChannelFailure) : ControlChannelState()
}

enum class ControlStreamOrigin { LOCAL, REMOTE }

enum class ControlPolicyDirection { INBOUND, OUTBOUND }

enum class ControlUnavailable(val label: String) {
    NOT_READY("notReady"),
    FAILED("failed"),
    NOT_NEGOTIATED("notNegotiated"),
    NOT_PERMITTED("notPermitted"),
    QUEUE_FULL("queueFull"),
    NO_CREDIT("noCredit"),
    STREAM_LIMIT("streamLimit"),
    INVALID("invalid")
}

sealed class ControlSendResult {
    object Queued : ControlSendResult()
    data class Unavailable(val reason: ControlUnavailable) : ControlSendResult()
}

/** Everything the channel asks its owner to do, in order. */
sealed class ControlAction {
    class Send(val message: ControlMessage) : ControlAction()
    class Deliver(val message: ControlMessage) : ControlAction()
    class Pong(val token: Long) : ControlAction()
    class PeerError(val body: ControlErrorBody, val streamId: Long) : ControlAction()
    class StreamReset(
        val streamId: Long,
        val capabilityId: Int,
        val code: Int,
        val origin: ControlStreamOrigin
    ) : ControlAction()
    class Negotiated(val negotiation: ControlNegotiation) : ControlAction()
    class StateChanged(val state: ControlChannelState) : ControlAction()
}

internal class ControlStream(
    val capabilityId: Int,
    val realtime: Boolean,
    val sendWindow: CreditWindow,
    val receiveWindow: CreditWindow,
    val openedLocally: Boolean
) {
    var localOpen = true
    var remoteOpen = true
    var remoteClosedAt: Long? = null
    var unread = 0L

    val slotHeld: Boolean get() = localOpen || remoteOpen
}

/** Integer token bucket: 1000 units per message, refilled by elapsed time. */
internal class TokenBucket(burst: Int, private val perSecond: Int) {
    private val capacity = burst * UNIT
    private var tokens = capacity
    private var lastMs: Long? = null

    fun take(now: Long): Boolean {
        lastMs?.let { tokens = minOf(capacity, tokens + maxOf(0L, now - it) * perSecond) }
        lastMs = now
        val allowed = tokens >= UNIT
        if (allowed) tokens -= UNIT
        return allowed
    }

    private companion object {
        const val UNIT = 1_000L
    }
}

/**
 * Pure per-session control channel state machine (Spec 029 sections 2.4 to 2.9).
 *
 * It performs no I/O and reads no clock: the owner feeds decrypted plaintext and the
 * current time in milliseconds, then drains the resulting actions. Not thread safe; the
 * owner serializes access (the session queue).
 */
class ControlChannel(
    val side: ControlSide,
    val localCaps: CapsMessage,
    val config: ControlChannelConfig = ControlChannelConfig()
) {
    var policyAllows: (Int, ControlPolicyDirection) -> Boolean = { _, _ -> true }
    var state: ControlChannelState = ControlChannelState.Off
        internal set
    var negotiation: ControlNegotiation? = null
        internal set

    val localParams: ControlCoreParams = localCaps.entries
        .firstOrNull { it.id == ControlCapabilityId.CORE }
        ?.let { ControlCoreParams.decode(it.params) } ?: ControlCoreParams.DEFAULTS

    internal var peerCore = ControlCoreParams.DEFAULTS
    internal val streams = HashMap<Long, ControlStream>()
    internal var highestPeerId = 0L
    internal var highestLocalSent = 0L
    internal var nextLocalId = if (side == ControlSide.HOST) 2L else 1L
    internal var connectionSend = CreditWindow(0)
    internal var connectionReceive = CreditWindow(0)
    internal val bucket = TokenBucket(config.rateBurst, config.ratePerSecond)
    internal val violations = ArrayList<Long>()
    internal val denials = HashMap<Int, List<Long>>()
    internal var capsDeadline: Long? = null
    internal var sentRevisionError = false
    internal var lastRateErrorAt: Long? = null
    internal var lastOpenedStream: Long? = null
    internal val actions = ArrayList<ControlAction>()

    internal val isFailed: Boolean get() = state is ControlChannelState.Failed

    /** Returns and clears the pending actions. */
    fun drain(): List<ControlAction> {
        val out = ArrayList(actions)
        actions.clear()
        return out
    }

    /** Host sends `CAPS`; the device waits for the host's. */
    fun start(now: Long) {
        if (state != ControlChannelState.Off) return
        state = ControlChannelState.AwaitPeerCaps
        if (side == ControlSide.HOST) {
            capsDeadline = now + config.capsTimeoutMs
            sendCaps()
        }
    }

    fun violationCount(now: Long): Int {
        pruneViolations(now)
        return violations.size
    }

    fun streamIsRealtime(streamId: Long): Boolean? = streams[streamId]?.realtime

    /** Reserves the next id of this side's parity (host even, device odd). */
    fun allocateStreamId(): Long {
        val id = nextLocalId
        nextLocalId += 2
        return id
    }

    fun sendPing(token: Long) {
        if (state == ControlChannelState.Ready) actions.add(ControlAction.Send(ControlMessage.ping(token)))
    }

    /** Advances timers: the `CAPS` timeout and the half-close backstop. */
    fun tick(now: Long) {
        val deadline = capsDeadline
        if (state == ControlChannelState.AwaitPeerCaps && deadline != null && now >= deadline) {
            fail(ControlChannelFailure.CAPS_TIMEOUT)
        }
        if (state != ControlChannelState.Ready) return
        val due = streams.filter { (_, stream) ->
            val closedAt = stream.remoteClosedAt
            stream.localOpen && closedAt != null && now - closedAt >= config.halfCloseGraceMs
        }
        due.keys.sorted().forEach { closeStream(it) }
    }

    internal fun sendCaps() {
        actions.add(
            ControlAction.Send(
                ControlMessage(
                    ControlFlags.MUST_UNDERSTAND,
                    ControlCapabilityId.CORE,
                    CoreMessageType.CAPS,
                    0,
                    localCaps.encode() ?: ByteArray(0)
                )
            )
        )
    }

    internal fun fail(failure: ControlChannelFailure) {
        if (isFailed) return
        state = ControlChannelState.Failed(failure)
        actions.add(ControlAction.StateChanged(state))
    }
}
