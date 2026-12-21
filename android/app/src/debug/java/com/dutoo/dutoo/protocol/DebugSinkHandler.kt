package com.dutoo.dutoo.protocol

import java.nio.ByteBuffer

/** Message types of the debug sink capability (`0xFF01`, Decision 10). */
object DebugSinkMessage {
    const val PUSH = 1
    const val ECHO = 2
    const val ECHO_REPLY = 3
    const val STATS = 4
    const val STATS_REPLY = 5
}

private object DebugSinkPolicy : ControlFeaturePolicy {
    override fun allows(direction: ControlPolicyDirection, deviceId: ByteArray, permission: Int) = true
}

/**
 * Debug-only capability for tests and hardware checks: counts pushed bytes with flow
 * control, echoes small bodies and reports totals. Not present in release builds.
 */
class DebugSinkHandler : ControlCapabilityHandler {
    override val descriptor: CapabilityDescriptor get() = DESCRIPTOR

    var receivedBytes = 0L
        private set

    override fun sessionDidNegotiate(capability: NegotiatedCapability, context: ControlHandlerContext) = Unit

    override fun handle(message: ControlMessage, context: ControlHandlerContext): ControlHandleOutcome {
        when (message.messageType) {
            DebugSinkMessage.PUSH -> {
                receivedBytes += message.body.size
                context.consumed(message.streamId, message.body.size.toLong())
            }
            DebugSinkMessage.ECHO -> context.send(reply(DebugSinkMessage.ECHO_REPLY, message.body))
            DebugSinkMessage.STATS -> {
                val total = ByteBuffer.allocate(Long.SIZE_BYTES).putLong(receivedBytes).array()
                context.send(reply(DebugSinkMessage.STATS_REPLY, total))
            }
            else -> return ControlHandleOutcome.UNSUPPORTED_TYPE
        }
        return ControlHandleOutcome.HANDLED
    }

    override fun streamDidReset(streamId: Long, code: Int, origin: ControlStreamOrigin) = Unit

    override fun stateDidChange(change: ControlStateChange, context: ControlHandlerContext) = Unit

    override fun sessionDidClose(reason: ControlCloseReason) = Unit

    private fun reply(type: Int, body: ByteArray) = ControlMessage(0, CAPABILITY_ID, type, 0, body)

    companion object {
        const val CAPABILITY_ID = 0xFF01
        val DESCRIPTOR = CapabilityDescriptor(
            CAPABILITY_ID,
            1,
            CapabilityRoles.ALL,
            ByteArray(0),
            ControlPriority.BULK
        )

        fun registerPolicy(registry: ControlPolicyRegistry) = registry.register(CAPABILITY_ID, DebugSinkPolicy)
    }
}
