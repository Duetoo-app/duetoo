package com.dutoo.dutoo.protocol

/**
 * Per-capability answer to "may this be handled for this device right now?".
 *
 * Anything asynchronous or per-conversation (a consent prompt, an accept timer) belongs
 * inside the capability handler, not here. May be re-asked at any time.
 */
interface ControlFeaturePolicy {
    fun allows(direction: ControlPolicyDirection, deviceId: ByteArray, permission: Int): Boolean
}

/** Maps capability ids to policies. No policy means deny; core is always allowed. */
class ControlPolicyRegistry {
    private val policies = HashMap<Int, ControlFeaturePolicy>()

    fun register(capabilityId: Int, policy: ControlFeaturePolicy) {
        policies[capabilityId] = policy
    }

    fun allows(
        capabilityId: Int,
        direction: ControlPolicyDirection,
        deviceId: ByteArray,
        permission: Int
    ): Boolean = capabilityId == ControlCapabilityId.CORE ||
        policies[capabilityId]?.allows(direction, deviceId, permission) ?: false
}

/** Why a handler's session ended (Spec 029 section 2.11), delivered exactly once. */
sealed class ControlCloseReason {
    object UserDisconnect : ControlCloseReason()
    object PeerEnded : ControlCloseReason()
    object ConnectionLost : ControlCloseReason()
    data class ChannelFailed(val failure: ControlChannelFailure) : ControlCloseReason()
    object CryptoFailure : ControlCloseReason()
    object Revoked : ControlCloseReason()
}

sealed class ControlStateChange {
    data class Permission(val old: Int, val new: Int) : ControlStateChange()
    data class Policy(val allowed: Boolean) : ControlStateChange()
    data class Channel(val state: ControlChannelState) : ControlStateChange()
}

enum class ControlPriority { BULK, INTERACTIVE, REALTIME }

/** What a feature registers: its capability entry plus its local scheduling class. */
class CapabilityDescriptor(
    val id: Int,
    val maxRevision: Int,
    val roles: Int,
    val params: ByteArray = ByteArray(0),
    val priority: ControlPriority
) {
    internal val entry: CapabilityEntry get() = CapabilityEntry(id, maxRevision, roles, params)
}

enum class ControlHandleOutcome { HANDLED, UNSUPPORTED_TYPE }

/** What a handler may do. `send` never blocks and never seals. */
interface ControlHandlerContext {
    val deviceId: ByteArray
    val permission: Int
    val channelState: ControlChannelState
    val now: Long
    val linkHealth: ControlLinkHealth

    fun send(message: ControlMessage): ControlSendResult
    fun requestStream(): Long
    fun closeStream(streamId: Long)
    fun resetStream(streamId: Long, code: Int)
    fun consumed(streamId: Long, bytes: Long)
    fun grantCredit(streamId: Long, bytes: Long)
}

/** The plug-in seam: features register one of these per capability id. */
interface ControlCapabilityHandler {
    val descriptor: CapabilityDescriptor

    fun sessionDidNegotiate(capability: NegotiatedCapability, context: ControlHandlerContext)
    fun handle(message: ControlMessage, context: ControlHandlerContext): ControlHandleOutcome
    fun streamDidReset(streamId: Long, code: Int, origin: ControlStreamOrigin)
    fun stateDidChange(change: ControlStateChange, context: ControlHandlerContext)
    fun sessionDidClose(reason: ControlCloseReason)
}
