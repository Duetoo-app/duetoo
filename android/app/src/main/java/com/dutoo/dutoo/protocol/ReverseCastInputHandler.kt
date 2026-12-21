@file:Suppress("ReturnCount")

package com.dutoo.dutoo.protocol

/** Seam implemented by the Android Accessibility / Enhanced input injector (Spec 025). */
interface ReverseCastInputInjector {
    fun onPointer(event: CastPointerEvent)
    fun onKey(event: CastKeyEvent)
    fun onNav(action: CastNavAction)
    fun onCancelAll()
}

/** Android `ControlCapabilityHandler` for `0x0031 REVERSE_CAST_INPUT` (Spec 025). */
class ReverseCastInputHandler(
    private val injector: ReverseCastInputInjector
) : ControlCapabilityHandler {
    override val descriptor = CapabilityDescriptor(
        id = ControlCapabilityId.REVERSE_CAST_INPUT,
        maxRevision = 1,
        roles = CapabilityRoles.ALL,
        params = ByteArray(0),
        priority = ControlPriority.INTERACTIVE
    )

    private val router = ReverseCastInputRouter()
    private var context: ControlHandlerContext? = null

    val currentState: CastControlState
        get() = router.currentState

    var negotiated: NegotiatedCapability? = null
        private set

    override fun sessionDidNegotiate(capability: NegotiatedCapability, context: ControlHandlerContext) {
        this.negotiated = capability
        this.context = context
        sendState(router.currentState, context)
    }

    override fun handle(message: ControlMessage, context: ControlHandlerContext): ControlHandleOutcome {
        if (message.capabilityId != ControlCapabilityId.REVERSE_CAST_INPUT) {
            return ControlHandleOutcome.UNSUPPORTED_TYPE
        }
        this.context = context
        if (!router.currentState.mode.isInteractive) {
            return ControlHandleOutcome.HANDLED
        }
        return when (message.messageType) {
            ReverseCastInputMessageType.POINTER_EVENT -> {
                CastPointerEvent.decode(message.body)?.let { event ->
                    if (event.action == ReverseCastPointerAction.CANCEL) {
                        injector.onCancelAll()
                    } else {
                        injector.onPointer(event)
                    }
                }
                ControlHandleOutcome.HANDLED
            }
            ReverseCastInputMessageType.KEY_EVENT -> {
                CastKeyEvent.decode(message.body)?.let(injector::onKey)
                ControlHandleOutcome.HANDLED
            }
            ReverseCastInputMessageType.NAV_ACTION -> {
                CastNavAction.decode(message.body)?.let(injector::onNav)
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
        injector.onCancelAll()
        router.update(
            castLive = false,
            userEnabled = false,
            accessibilityConnected = false,
            enhancedOptIn = false,
            enhancedAvailable = false
        )
        negotiated = null
        context = null
    }

    fun updateState(
        castLive: Boolean,
        userEnabled: Boolean,
        accessibilityConnected: Boolean,
        enhancedOptIn: Boolean,
        enhancedAvailable: Boolean
    ): CastControlState {
        val prev = router.currentState
        val next = router.update(
            castLive = castLive,
            userEnabled = userEnabled,
            accessibilityConnected = accessibilityConnected,
            enhancedOptIn = enhancedOptIn,
            enhancedAvailable = enhancedAvailable
        )
        if (!next.mode.isInteractive && prev.mode.isInteractive) {
            injector.onCancelAll()
        }
        val ctx = context
        if (ctx != null && negotiated != null && next != prev) {
            FileTransferControl.withControlGuard {
                sendState(next, ctx)
            }
            FileTransferControl.flushPending()
        }
        return next
    }

    private fun sendState(state: CastControlState, ctx: ControlHandlerContext) {
        ctx.send(
            ControlMessage(
                flags = 0,
                capabilityId = ControlCapabilityId.REVERSE_CAST_INPUT,
                messageType = ReverseCastInputMessageType.CONTROL_STATE,
                streamId = 0L,
                body = state.encode()
            )
        )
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
            registry.register(ControlCapabilityId.REVERSE_CAST_INPUT, POLICY)
        }
    }
}
