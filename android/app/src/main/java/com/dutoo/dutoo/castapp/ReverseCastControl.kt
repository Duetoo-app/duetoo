package com.dutoo.dutoo.castapp

import android.os.Build
import com.dutoo.dutoo.protocol.CapabilityDescriptor
import com.dutoo.dutoo.protocol.CapabilityRoles
import com.dutoo.dutoo.protocol.ControlCapabilityHandler
import com.dutoo.dutoo.protocol.ControlCloseReason
import com.dutoo.dutoo.protocol.ControlFeaturePolicy
import com.dutoo.dutoo.protocol.ControlHandleOutcome
import com.dutoo.dutoo.protocol.ControlHandlerContext
import com.dutoo.dutoo.protocol.ControlMessage
import com.dutoo.dutoo.protocol.ControlPolicyDirection
import com.dutoo.dutoo.protocol.ControlPolicyRegistry
import com.dutoo.dutoo.protocol.ControlPriority
import com.dutoo.dutoo.protocol.ControlStateChange
import com.dutoo.dutoo.protocol.ControlStreamOrigin
import com.dutoo.dutoo.protocol.NegotiatedCapability
import com.dutoo.dutoo.protocol.ReverseCastCapability
import com.dutoo.dutoo.protocol.ReverseCastMessageType

/**
 * Wires reverse-cast into ClientAuthMachine CAPS when the hardware probe
 * succeeds on API ≥ 29 (Spec 024 Decision 9 / §3.6.1).
 */
object ReverseCastControl {
    fun handlers(
        apiLevel: Int = Build.VERSION.SDK_INT,
        probe: EncoderProbe.Result = EncoderProbe.probe(),
        sharingEnabled: Boolean = true
    ): List<ControlCapabilityHandler> {
        val params = probe.toPhoneParams()
        val entry = ReverseCastCapability.phoneEntry(apiLevel, params, sharingEnabled)
            ?: return emptyList()
        val phoneParams = params ?: return emptyList()
        return listOf(ReverseCastHandler(phoneParams, entry.params))
    }

    fun registerPolicy(registry: ControlPolicyRegistry) {
        registry.register(ReverseCastCapability.id, ReverseCastFeaturePolicy)
    }

    /**
     * Merges reverse-cast into an existing handler list / registry when the
     * probe allows listing.
     */
    fun augment(
        handlers: List<ControlCapabilityHandler>,
        registry: ControlPolicyRegistry,
        apiLevel: Int = Build.VERSION.SDK_INT,
        probe: EncoderProbe.Result = EncoderProbe.probe(),
        sharingEnabled: Boolean = true
    ): Pair<List<ControlCapabilityHandler>, ControlPolicyRegistry> {
        val cast = handlers(apiLevel, probe, sharingEnabled)
        if (cast.isNotEmpty()) {
            registerPolicy(registry)
        }
        return handlers + cast to registry
    }
}

private object ReverseCastFeaturePolicy : ControlFeaturePolicy {
    override fun allows(
        direction: ControlPolicyDirection,
        deviceId: ByteArray,
        permission: Int
    ): Boolean = true
}

/**
 * Thin 029 capability handler: advertises SEND params; message routing is
 * completed in a later slice that drives [com.dutoo.dutoo.cast.ReverseCastController].
 */
class ReverseCastHandler(
    phoneParams: ReverseCastCapability.PhoneParams,
    encodedParams: ByteArray = phoneParams.encode()
) : ControlCapabilityHandler {
    override val descriptor: CapabilityDescriptor = CapabilityDescriptor(
        ReverseCastCapability.id,
        ReverseCastCapability.REVISION,
        CapabilityRoles.SEND,
        encodedParams,
        ControlPriority.REALTIME
    )

    var negotiated: NegotiatedCapability? = null
        private set

    override fun sessionDidNegotiate(
        capability: NegotiatedCapability,
        context: ControlHandlerContext
    ) {
        negotiated = capability
    }

    override fun handle(
        message: ControlMessage,
        context: ControlHandlerContext
    ): ControlHandleOutcome {
        return when (message.messageType) {
            ReverseCastMessageType.ACCEPT,
            ReverseCastMessageType.DECLINE,
            ReverseCastMessageType.STOP,
            ReverseCastMessageType.KEYFRAME_REQUEST,
            ReverseCastMessageType.STATS,
            ReverseCastMessageType.STATE,
            ReverseCastMessageType.LOCAL_VIDEO_SUSPEND -> {
                context.consumed(message.streamId, message.body.size.toLong())
                ControlHandleOutcome.HANDLED
            }
            else -> ControlHandleOutcome.UNSUPPORTED_TYPE
        }
    }

    override fun streamDidReset(
        streamId: Long,
        code: Int,
        origin: ControlStreamOrigin
    ) = Unit

    override fun stateDidChange(
        change: ControlStateChange,
        context: ControlHandlerContext
    ) = Unit

    override fun sessionDidClose(reason: ControlCloseReason) {
        negotiated = null
    }
}
