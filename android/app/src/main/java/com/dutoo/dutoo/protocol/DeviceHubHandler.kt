package com.dutoo.dutoo.protocol

/**
 * Spec 029 capability handler for `0x0040` (`DEVICE_HUB`) on Android.
 *
 * Receives `FEATURE_START_REQUEST` from Mac and emits `FEATURE_START_STATUS`
 * and `DEVICE_TELEMETRY` messages back over the control channel.
 */
class DeviceHubHandler(
    private val onNegotiated: (ByteArray) -> Unit = {},
    private val onFeatureStartRequest: (ByteArray, FeatureStartRequest) -> Unit = { _, _ -> },
    private val onSessionClosed: () -> Unit = {}
) : ControlCapabilityHandler {

    @Volatile
    var negotiated: NegotiatedCapability? = null
        private set

    @Volatile
    private var activeContext: ControlHandlerContext? = null

    override val descriptor: CapabilityDescriptor = CapabilityDescriptor(
        id = DeviceHubMessages.CAPABILITY_ID,
        maxRevision = DeviceHubMessages.REVISION,
        roles = CapabilityRoles.ALL,
        params = ByteArray(0),
        priority = ControlPriority.INTERACTIVE
    )

    override fun sessionDidNegotiate(
        capability: NegotiatedCapability,
        context: ControlHandlerContext
    ) {
        if (capability.id != DeviceHubMessages.CAPABILITY_ID) return
        negotiated = capability
        activeContext = context
        onNegotiated(context.deviceId)
    }

    override fun handle(
        message: ControlMessage,
        context: ControlHandlerContext
    ): ControlHandleOutcome {
        if (negotiated == null || message.capabilityId != DeviceHubMessages.CAPABILITY_ID) {
            return ControlHandleOutcome.HANDLED
        }
        activeContext = context
        return when (message.messageType) {
            DeviceHubMessageType.FEATURE_START_REQUEST -> {
                val request = FeatureStartRequest.decode(message.body)
                    ?: return ControlHandleOutcome.HANDLED
                onFeatureStartRequest(context.deviceId, request)
                ControlHandleOutcome.HANDLED
            }
            else -> ControlHandleOutcome.UNSUPPORTED_TYPE
        }
    }

    fun sendFeatureStatus(status: FeatureStartStatus): ControlSendResult {
        val ctx = activeContext ?: return ControlSendResult.Unavailable(ControlUnavailable.NOT_READY)
        if (negotiated == null) return ControlSendResult.Unavailable(ControlUnavailable.NOT_READY)
        return ctx.send(DeviceHubMessages.featureStartStatus(status))
    }

    fun sendTelemetry(telemetry: DeviceTelemetry): ControlSendResult {
        val ctx = activeContext ?: return ControlSendResult.Unavailable(ControlUnavailable.NOT_READY)
        if (negotiated == null) return ControlSendResult.Unavailable(ControlUnavailable.NOT_READY)
        return ctx.send(DeviceHubMessages.deviceTelemetry(telemetry))
    }

    override fun streamDidReset(streamId: Long, code: Int, origin: ControlStreamOrigin) = Unit

    override fun stateDidChange(change: ControlStateChange, context: ControlHandlerContext) = Unit

    override fun sessionDidClose(reason: ControlCloseReason) {
        negotiated = null
        activeContext = null
        onSessionClosed()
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
            registry.register(DeviceHubMessages.CAPABILITY_ID, POLICY)
        }
    }
}
