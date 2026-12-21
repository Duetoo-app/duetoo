@file:Suppress("ReturnCount")

package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.notifications.NotificationBridge
import com.dutoo.dutoo.notifications.NotificationSink

/**
 * Android `ControlCapabilityHandler` for `0x0020 NOTIFICATIONS` (SOURCE|ICONS).
 * Wires negotiated control context into [NotificationBridge].
 */
class NotificationCapabilityHandler(
    private val bridge: NotificationBridge
) : ControlCapabilityHandler {
    override val descriptor: CapabilityDescriptor
        get() = DESCRIPTOR

    private var negotiated = false
    private var dismissBack = false

    override fun sessionDidNegotiate(capability: NegotiatedCapability, context: ControlHandlerContext) {
        negotiated = capability.isUsable
        val params = NotificationParams.decode(capability.peerParams)
            ?: NotificationParams()
        dismissBack = params.flags and NotificationParamFlags.DISMISS_BACK != 0
        val peerHasSink = params.flags and NotificationParamFlags.SINK != 0
        val enabled = negotiated && peerHasSink
        bridge.attachSink(context.deviceId, ContextSink(context))
        bridge.onCapabilityEnabled(
            enabled,
            params.flags,
            params.maxIconBytes ?: NotificationParams.DEFAULT_MAX_ICON_BYTES
        )
        if (context.channelState is ControlChannelState.Ready) {
            bridge.onChannelReady()
        }
    }

    override fun handle(message: ControlMessage, context: ControlHandlerContext): ControlHandleOutcome {
        if (message.capabilityId != CAPABILITY_ID) return ControlHandleOutcome.UNSUPPORTED_TYPE
        return when (message.messageType) {
            NotificationMessageType.SINK_STATE -> {
                val body = NotificationMessages.decodeSinkState(message.body) ?: return bad(context, message)
                bridge.onSinkState(body.state, body.flags)
                ControlHandleOutcome.HANDLED
            }
            NotificationMessageType.ICON_REQUEST -> {
                val body = NotificationMessages.decodeIconRequest(message.body)
                    ?: return bad(context, message)
                bridge.onIconRequest(body.appId, body.iconHash)
                ControlHandleOutcome.HANDLED
            }
            NotificationMessageType.DISMISS_REQUEST -> {
                if (!dismissBack) {
                    context.send(
                        ControlMessage.error(
                            ControlErrorCode.NOT_PERMITTED,
                            CAPABILITY_ID,
                            message.messageType,
                            0L,
                            "dismiss_back_off"
                        )
                    )
                    return ControlHandleOutcome.HANDLED
                }
                val id = NotificationMessages.decodeNotifId(message.body) ?: return bad(context, message)
                // Adapter cancels via key map; bridge exposes keyFor for the service.
                bridge.keyFor(id)
                ControlHandleOutcome.HANDLED
            }
            NotificationMessageType.SOURCE_STATE,
            NotificationMessageType.APP_INFO,
            NotificationMessageType.ICON_DATA,
            NotificationMessageType.POST,
            NotificationMessageType.REMOVE,
            NotificationMessageType.SYNC_END -> {
                context.send(
                    ControlMessage.error(
                        NotificationErrorCode.DIRECTION,
                        CAPABILITY_ID,
                        message.messageType,
                        0L,
                        "direction"
                    )
                )
                ControlHandleOutcome.HANDLED
            }
            else -> ControlHandleOutcome.UNSUPPORTED_TYPE
        }
    }

    override fun streamDidReset(streamId: Long, code: Int, origin: ControlStreamOrigin) = Unit

    override fun stateDidChange(change: ControlStateChange, context: ControlHandlerContext) {
        when (change) {
            is ControlStateChange.Channel -> when (change.state) {
                is ControlChannelState.Ready -> bridge.onChannelReady()
                is ControlChannelState.Failed -> bridge.onChannelFailedOrClosed()
                else -> Unit
            }
            is ControlStateChange.Policy -> {
                if (!change.allowed) bridge.onCapabilityEnabled(false, 0, null)
            }
            else -> Unit
        }
    }

    override fun sessionDidClose(reason: ControlCloseReason) {
        bridge.onChannelFailedOrClosed()
        negotiated = false
        dismissBack = false
    }

    private fun bad(context: ControlHandlerContext, message: ControlMessage): ControlHandleOutcome {
        context.send(
            ControlMessage.error(
                ControlErrorCode.BAD_MESSAGE,
                CAPABILITY_ID,
                message.messageType,
                0L,
                "bad_message"
            )
        )
        return ControlHandleOutcome.HANDLED
    }

    private class ContextSink(private val context: ControlHandlerContext) : NotificationSink {
        override fun send(message: ControlMessage): ControlSendResult {
            var result: ControlSendResult = ControlSendResult.Unavailable(ControlUnavailable.NOT_READY)
            FileTransferControl.withControlGuard {
                result = context.send(message)
            }
            if (result == ControlSendResult.Queued) {
                FileTransferControl.flushPending()
            }
            return result
        }
        override fun requestStream(): Long {
            var streamId = 0L
            FileTransferControl.withControlGuard {
                streamId = context.requestStream()
            }
            return streamId
        }
    }

    companion object {
        const val CAPABILITY_ID = ControlCapabilityId.NOTIFICATIONS

        val DESCRIPTOR = CapabilityDescriptor(
            CAPABILITY_ID,
            1,
            CapabilityRoles.ALL,
            NotificationParams(NotificationParamFlags.SOURCE or NotificationParamFlags.ICONS).encode(),
            ControlPriority.INTERACTIVE
        )

        private val POLICY = object : ControlFeaturePolicy {
            // Consent/trust live on the Mac; phone side allows once the user enabled the feature.
            override fun allows(
                direction: ControlPolicyDirection,
                deviceId: ByteArray,
                permission: Int
            ): Boolean = true
        }

        fun registerPolicy(registry: ControlPolicyRegistry) {
            registry.register(CAPABILITY_ID, POLICY)
        }
    }
}

/** Factory used by [com.dutoo.dutoo.NetworkClient] alongside DebugControl. */
object NotificationControl {
    @Volatile
    private var sharedBridge: NotificationBridge? = null

    fun bridge(): NotificationBridge? = sharedBridge

    fun setBridge(bridge: NotificationBridge) {
        sharedBridge = bridge
    }

    fun handlers(bridge: NotificationBridge = requireBridge()): List<ControlCapabilityHandler> =
        listOf(NotificationCapabilityHandler(bridge))

    fun registerPolicies(registry: ControlPolicyRegistry) {
        NotificationCapabilityHandler.registerPolicy(registry)
    }

    fun getOrCreateBridge(): NotificationBridge {
        sharedBridge?.let { return it }
        val store = com.dutoo.dutoo.notifications.InMemorySettingsStore()
        val bridge = NotificationBridge(
            settingsStore = DefaultEnabledSettingsStore(store),
            rateLimiter = com.dutoo.dutoo.notifications.NotificationRateLimiter(
                now = { System.currentTimeMillis() }
            )
        )
        sharedBridge = bridge
        return bridge
    }

    private class DefaultEnabledSettingsStore(
        private val delegate: com.dutoo.dutoo.notifications.InMemorySettingsStore
    ) : com.dutoo.dutoo.notifications.SettingsStore {
        private val hasExplicit = HashSet<String>()

        override fun settings(deviceId: ByteArray): com.dutoo.dutoo.notifications.NotificationHostSettings {
            val k = deviceId.joinToString("") { b -> "%02x".format(b) }
            if (k in hasExplicit) return delegate.settings(deviceId)
            return com.dutoo.dutoo.notifications.NotificationHostSettings(
                featureEnabled = true,
                filter = com.dutoo.dutoo.notifications.AppFilterSettings(
                    mode = com.dutoo.dutoo.notifications.AppFilterMode.ALL_EXCEPT,
                    packages = emptySet()
                )
            )
        }

        override fun setSettings(
            deviceId: ByteArray,
            settings: com.dutoo.dutoo.notifications.NotificationHostSettings
        ) {
            hasExplicit.add(deviceId.joinToString("") { b -> "%02x".format(b) })
            delegate.setSettings(deviceId, settings)
        }

        override fun remove(deviceId: ByteArray) {
            hasExplicit.remove(deviceId.joinToString("") { b -> "%02x".format(b) })
            delegate.remove(deviceId)
        }
    }

    fun install(registry: ControlPolicyRegistry, bridge: NotificationBridge): List<ControlCapabilityHandler> {
        sharedBridge = bridge
        registerPolicies(registry)
        return handlers(bridge)
    }

    private fun requireBridge(): NotificationBridge =
        sharedBridge ?: error("NotificationControl.setBridge required before handlers()")
}
