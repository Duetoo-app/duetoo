@file:Suppress("ReturnCount")

package com.dutoo.dutoo.protocol

/** Android `ControlCapabilityHandler` for `0x0034 PEN_STYLUS` (Spec 028). */
class PenStylusHandler(
    private val onConfigChanged: (PenConfig) -> Unit = {}
) : ControlCapabilityHandler {
    override val descriptor = CapabilityDescriptor(
        id = ControlCapabilityId.PEN_STYLUS,
        maxRevision = 1,
        roles = CapabilityRoles.ALL,
        params = byteArrayOf(0x01, 0x01, PenFeatureMask.ALL.toByte()),
        priority = ControlPriority.INTERACTIVE
    )

    var negotiated: NegotiatedCapability? = null
        private set
    var currentConfig: PenConfig = PenConfig(enabled = true, palmRejection = true)
        private set

    private var context: ControlHandlerContext? = null

    override fun sessionDidNegotiate(
        capability: NegotiatedCapability,
        context: ControlHandlerContext
    ) {
        this.negotiated = capability
        this.context = context
    }

    override fun handle(
        message: ControlMessage,
        context: ControlHandlerContext
    ): ControlHandleOutcome {
        if (message.capabilityId != ControlCapabilityId.PEN_STYLUS) {
            return ControlHandleOutcome.UNSUPPORTED_TYPE
        }
        this.context = context
        return when (message.messageType) {
            PenStylusMessageType.PEN_CONFIG -> {
                val config = PenConfig.decode(message.body)
                    ?: return ControlHandleOutcome.HANDLED
                currentConfig = config
                onConfigChanged(config)
                ControlHandleOutcome.HANDLED
            }
            else -> ControlHandleOutcome.UNSUPPORTED_TYPE
        }
    }

    override fun streamDidReset(streamId: Long, code: Int, origin: ControlStreamOrigin) = Unit

    override fun stateDidChange(change: ControlStateChange, context: ControlHandlerContext) {
        this.context = context
    }

    override fun sessionDidClose(reason: ControlCloseReason) {
        negotiated = null
        context = null
        currentConfig = PenConfig(enabled = true, palmRejection = true)
    }

    fun sendPenEvent(event: PenEvent): Boolean {
        val ctx = context ?: return false
        if (negotiated == null || !currentConfig.enabled) return false
        val result = ctx.send(
            ControlMessage(
                flags = 0,
                capabilityId = ControlCapabilityId.PEN_STYLUS,
                messageType = PenStylusMessageType.PEN_EVENT,
                streamId = 0L,
                body = event.encode()
            )
        )
        return result == ControlSendResult.Queued
    }

    companion object {
        private val POLICY = object : ControlFeaturePolicy {
            override fun allows(
                direction: ControlPolicyDirection,
                deviceId: ByteArray,
                permission: Int
            ): Boolean = true
        }

        fun registerPolicy(registry: ControlPolicyRegistry) {
            registry.register(ControlCapabilityId.PEN_STYLUS, POLICY)
        }
    }
}
