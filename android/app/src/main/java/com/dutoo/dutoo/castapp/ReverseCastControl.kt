package com.dutoo.dutoo.castapp

import android.os.Build
import com.dutoo.dutoo.protocol.CapabilityDescriptor
import com.dutoo.dutoo.protocol.CapabilityRoles
import com.dutoo.dutoo.protocol.CastAccept
import com.dutoo.dutoo.protocol.CastConfig
import com.dutoo.dutoo.protocol.CastFrameFragmenter
import com.dutoo.dutoo.protocol.CastRequest
import com.dutoo.dutoo.protocol.CastStats
import com.dutoo.dutoo.protocol.ControlCapabilityHandler
import com.dutoo.dutoo.protocol.ControlCloseReason
import com.dutoo.dutoo.protocol.ControlFeaturePolicy
import com.dutoo.dutoo.protocol.ControlHandleOutcome
import com.dutoo.dutoo.protocol.ControlHandlerContext
import com.dutoo.dutoo.protocol.ControlMessage
import com.dutoo.dutoo.protocol.ControlPolicyDirection
import com.dutoo.dutoo.protocol.ControlPolicyRegistry
import com.dutoo.dutoo.protocol.ControlPriority
import com.dutoo.dutoo.protocol.ControlSendResult
import com.dutoo.dutoo.protocol.ControlStateChange
import com.dutoo.dutoo.protocol.ControlStreamOrigin
import com.dutoo.dutoo.protocol.NegotiatedCapability
import com.dutoo.dutoo.protocol.ReverseCastCapability
import com.dutoo.dutoo.protocol.ReverseCastMessageType
import com.dutoo.dutoo.protocol.ReverseCastMessages
import com.dutoo.dutoo.protocol.ReverseCastReason

/**
 * Wires reverse-cast into ClientAuthMachine CAPS when the hardware probe
 * succeeds on API ≥ 29 (Spec 024 Decision 9 / §3.6.1).
 */
object ReverseCastControl {
    @Volatile
    var activeHandler: ReverseCastHandler? = null

    @Volatile
    var pendingFlusher: (() -> Unit)? = null

    private var activeOwner: Any? = null

    @Synchronized
    fun attachFlusher(owner: Any, flusher: () -> Unit) {
        activeOwner = owner
        pendingFlusher = flusher
    }

    @Synchronized
    fun clearSession(owner: Any) {
        if (activeOwner !== owner) return
        activeOwner = null
        pendingFlusher = null
        activeHandler = null
    }

    fun flushPending() {
        pendingFlusher?.invoke()
    }

    fun handlers(
        apiLevel: Int = Build.VERSION.SDK_INT,
        probe: EncoderProbe.Result? = null,
        sharingEnabled: Boolean = true,
        owner: Any? = null
    ): List<ControlCapabilityHandler> {
        if (!sharingEnabled || apiLevel < ReverseCastCapability.MIN_API_LEVEL) {
            return emptyList()
        }
        val resolved = probe ?: EncoderProbe.probe()
        val params = resolved.toPhoneParams()
        val entry = ReverseCastCapability.phoneEntry(apiLevel, params, sharingEnabled)
            ?: return emptyList()
        val phoneParams = params ?: return emptyList()
        val handler = ReverseCastHandler(phoneParams, entry.params)
        synchronized(this) {
            activeHandler = handler
            if (owner != null) activeOwner = owner
        }
        return listOf(handler)
    }

    fun registerPolicy(registry: ControlPolicyRegistry) {
        registry.register(ReverseCastCapability.id, ReverseCastFeaturePolicy)
    }

    /**
     * Merges reverse-cast into an existing handler list / registry when the
     * probe allows listing.
     */
    @Suppress("LongParameterList")
    fun augment(
        handlers: List<ControlCapabilityHandler>,
        registry: ControlPolicyRegistry,
        apiLevel: Int = Build.VERSION.SDK_INT,
        probe: EncoderProbe.Result? = null,
        sharingEnabled: Boolean = true,
        owner: Any? = null
    ): Pair<List<ControlCapabilityHandler>, ControlPolicyRegistry> {
        val cast = handlers(apiLevel, probe, sharingEnabled, owner)
        if (cast.isNotEmpty()) {
            registerPolicy(registry)
            return ReverseCastInputControl.augment(handlers + cast, registry) to registry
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
 * Spec 029 capability handler for reverse cast (`0x0030`, SEND role).
 * Routes inbound Mac messages to [callbacks] and sends outbound request/config/frame/state/stop.
 */
class ReverseCastHandler(
    phoneParams: ReverseCastCapability.PhoneParams,
    encodedParams: ByteArray = phoneParams.encode(),
    @Volatile var callbacks: Callbacks = Callbacks()
) : ControlCapabilityHandler {

    data class Callbacks(
        val onAccept: (CastAccept) -> Unit = {},
        val onDecline: (Int) -> Unit = {},
        val onRemoteStop: (Int) -> Unit = {},
        val onKeyframeRequest: () -> Unit = {},
        val onStats: (CastStats) -> Unit = {},
        val onLocalSuspend: (Boolean) -> Unit = {},
        val onSessionClosed: () -> Unit = {}
    )

    override val descriptor: CapabilityDescriptor = CapabilityDescriptor(
        ReverseCastCapability.id,
        ReverseCastCapability.REVISION,
        CapabilityRoles.SEND,
        encodedParams,
        ControlPriority.REALTIME
    )

    @Volatile
    var negotiated: NegotiatedCapability? = null
        private set

    @Volatile
    private var context: ControlHandlerContext? = null

    @Volatile
    var activeStreamId: Long? = null
        private set

    override fun sessionDidNegotiate(
        capability: NegotiatedCapability,
        context: ControlHandlerContext
    ) {
        negotiated = capability
        this.context = context
    }

    override fun handle(
        message: ControlMessage,
        context: ControlHandlerContext
    ): ControlHandleOutcome {
        this.context = context
        val outcome = when (message.messageType) {
            ReverseCastMessageType.ACCEPT -> {
                CastAccept.decode(message.body)?.let { callbacks.onAccept(it) }
                ControlHandleOutcome.HANDLED
            }
            ReverseCastMessageType.DECLINE -> {
                val reason = ReverseCastMessages.decodeReason(message.body)
                    ?: ReverseCastReason.DECLINED_BY_USER
                activeStreamId = null
                callbacks.onDecline(reason)
                ControlHandleOutcome.HANDLED
            }
            ReverseCastMessageType.STOP -> {
                val reason = ReverseCastMessages.decodeReason(message.body)
                    ?: ReverseCastReason.VIEWER_CLOSED
                activeStreamId = null
                callbacks.onRemoteStop(reason)
                ControlHandleOutcome.HANDLED
            }
            ReverseCastMessageType.KEYFRAME_REQUEST -> {
                callbacks.onKeyframeRequest()
                ControlHandleOutcome.HANDLED
            }
            ReverseCastMessageType.STATS -> {
                CastStats.decode(message.body)?.let { callbacks.onStats(it) }
                ControlHandleOutcome.HANDLED
            }
            ReverseCastMessageType.LOCAL_VIDEO_SUSPEND -> {
                ReverseCastMessages.decodeSuspend(message.body)?.let {
                    callbacks.onLocalSuspend(it)
                }
                ControlHandleOutcome.HANDLED
            }
            ReverseCastMessageType.STATE -> ControlHandleOutcome.HANDLED
            else -> ControlHandleOutcome.UNSUPPORTED_TYPE
        }
        if (outcome == ControlHandleOutcome.HANDLED) {
            context.consumed(message.streamId, message.body.size.toLong())
        }
        return outcome
    }

    fun sendRequest(request: CastRequest): Long? {
        val ctx = context ?: return null
        val streamId = ctx.requestStream()
        val res = ctx.send(ReverseCastMessages.request(streamId, request))
        if (res != ControlSendResult.Queued) return null
        activeStreamId = streamId
        ReverseCastControl.flushPending()
        return streamId
    }

    fun sendConfig(config: CastConfig): Boolean {
        val ctx = context ?: return false
        val streamId = activeStreamId ?: return false
        val ok = ctx.send(ReverseCastMessages.config(streamId, config)) == ControlSendResult.Queued
        if (ok) ReverseCastControl.flushPending()
        return ok
    }

    fun sendAccessUnit(
        configSeq: Int,
        frameSeq: Long,
        ptsMs: Long,
        isKey: Boolean,
        accessUnit: ByteArray
    ): Int {
        val ctx = context ?: return 0
        val streamId = activeStreamId ?: return 0
        val frags = CastFrameFragmenter.fragments(
            configSeq = configSeq,
            frameSeq = frameSeq,
            ptsMs = ptsMs,
            isKey = isKey,
            accessUnit = accessUnit
        ) ?: return 0
        var count = 0
        for ((header, chunk) in frags) {
            val msg = ReverseCastMessages.frame(streamId, header, chunk)
            if (msg != null) {
                val res = ctx.send(msg)
                if (res == ControlSendResult.Queued) {
                    count += 1
                } else {
                    android.util.Log.w(
                        "ReverseCastControl",
                        "sendAccessUnit dropped frag=${header.fragIndex} frame=$frameSeq res=$res"
                    )
                    break
                }
            }
        }
        if (count > 0) ReverseCastControl.flushPending()
        return count
    }

    fun sendState(liveState: Int): Boolean {
        val ctx = context ?: return false
        val streamId = activeStreamId ?: return false
        val ok = ctx.send(ReverseCastMessages.state(streamId, liveState)) == ControlSendResult.Queued
        if (ok) ReverseCastControl.flushPending()
        return ok
    }

    fun sendStop(reason: Int): Boolean {
        val ctx = context ?: return false
        val streamId = activeStreamId ?: return false
        activeStreamId = null
        val ok = ctx.send(ReverseCastMessages.stop(streamId, reason)) == ControlSendResult.Queued
        ctx.closeStream(streamId)
        ReverseCastControl.flushPending()
        return ok
    }

    override fun streamDidReset(
        streamId: Long,
        code: Int,
        origin: ControlStreamOrigin
    ) {
        if (activeStreamId == streamId) {
            activeStreamId = null
            callbacks.onRemoteStop(ReverseCastReason.SESSION_ENDED)
        }
    }

    override fun stateDidChange(
        change: ControlStateChange,
        context: ControlHandlerContext
    ) = Unit

    override fun sessionDidClose(reason: ControlCloseReason) {
        negotiated = null
        activeStreamId = null
        context = null
        callbacks.onSessionClosed()
    }
}
