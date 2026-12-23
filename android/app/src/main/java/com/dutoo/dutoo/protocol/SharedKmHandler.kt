@file:Suppress("ReturnCount")

package com.dutoo.dutoo.protocol

/** Seam implemented by the Android cursor overlay + gesture injector for Spec 026. */
interface SharedKmReceiver {
    fun onEnter(enter: SharedKmEnter)
    fun onLeave(leave: SharedKmLeave)
    fun onPointer(event: SharedKmPointerEvent)
    fun onKey(event: CastKeyEvent)
    fun onNav(action: CastNavAction)
    fun onCancelAll()
}

/** Android `ControlCapabilityHandler` for `0x0032 SHARED_KM` (Spec 026). */
class SharedKmHandler(
    private val receiver: SharedKmReceiver,
    private val onSessionHostChanged: ((ByteArray?) -> Unit)? = null
) : ControlCapabilityHandler {
    override val descriptor = CapabilityDescriptor(
        id = ControlCapabilityId.SHARED_KM,
        maxRevision = 1,
        roles = CapabilityRoles.ALL,
        params = byteArrayOf(0x01, 0x01, 0x01, 0x02, 0x01, 0x00),
        priority = ControlPriority.INTERACTIVE
    )

    private val router = SharedKmRouter()
    private var context: ControlHandlerContext? = null

    val currentState: SharedKmState
        get() = router.currentState

    val focusedOnDevice: Boolean
        get() = router.focusedOnDevice

    var negotiated: NegotiatedCapability? = null
        private set

    override fun sessionDidNegotiate(capability: NegotiatedCapability, context: ControlHandlerContext) {
        this.negotiated = capability
        this.context = context
        onSessionHostChanged?.invoke(context.deviceId)
        sendState(router.currentState, context)
    }

    override fun handle(message: ControlMessage, context: ControlHandlerContext): ControlHandleOutcome {
        if (message.capabilityId != ControlCapabilityId.SHARED_KM) {
            return ControlHandleOutcome.UNSUPPORTED_TYPE
        }
        this.context = context
        return when (message.messageType) {
            SharedKmMessageType.KM_ENTER -> handleEnter(message.body)
            SharedKmMessageType.KM_LEAVE -> handleLeave(message.body)
            SharedKmMessageType.KM_POINTER -> handlePointer(message.body)
            SharedKmMessageType.KM_KEY -> handleKey(message.body)
            SharedKmMessageType.KM_NAV -> handleNav(message.body)
            else -> ControlHandleOutcome.UNSUPPORTED_TYPE
        }
    }

    private fun handleEnter(body: ByteArray): ControlHandleOutcome {
        val enter = SharedKmEnter.decode(body) ?: return ControlHandleOutcome.HANDLED
        if (router.onEnter()) {
            receiver.onEnter(enter)
        }
        return ControlHandleOutcome.HANDLED
    }

    private fun handleLeave(body: ByteArray): ControlHandleOutcome {
        val leave = SharedKmLeave.decode(body) ?: return ControlHandleOutcome.HANDLED
        router.onLeave()
        receiver.onLeave(leave)
        return ControlHandleOutcome.HANDLED
    }

    private fun handlePointer(body: ByteArray): ControlHandleOutcome {
        if (!router.focusedOnDevice) return ControlHandleOutcome.HANDLED
        val event = SharedKmPointerEvent.decode(body) ?: return ControlHandleOutcome.HANDLED
        if (event.action == SharedKmPointerAction.CANCEL) {
            receiver.onCancelAll()
        } else {
            receiver.onPointer(event)
        }
        return ControlHandleOutcome.HANDLED
    }

    private fun handleKey(body: ByteArray): ControlHandleOutcome {
        if (!router.focusedOnDevice) return ControlHandleOutcome.HANDLED
        val event = CastKeyEvent.decode(body) ?: return ControlHandleOutcome.HANDLED
        receiver.onKey(event)
        return ControlHandleOutcome.HANDLED
    }

    private fun handleNav(body: ByteArray): ControlHandleOutcome {
        if (!router.focusedOnDevice) return ControlHandleOutcome.HANDLED
        val action = CastNavAction.decode(body) ?: return ControlHandleOutcome.HANDLED
        receiver.onNav(action)
        return ControlHandleOutcome.HANDLED
    }

    override fun streamDidReset(streamId: Long, code: Int, origin: ControlStreamOrigin) = Unit

    override fun stateDidChange(change: ControlStateChange, context: ControlHandlerContext) {
        this.context = context
    }

    override fun sessionDidClose(reason: ControlCloseReason) {
        receiver.onCancelAll()
        router.onLeave()
        router.update(
            userEnabled = false,
            extendedDisplayActive = false,
            screenLocked = false,
            accessibilityConnected = false
        )
        negotiated = null
        context = null
        onSessionHostChanged?.invoke(null)
    }

    fun updateState(
        userEnabled: Boolean,
        extendedDisplayActive: Boolean,
        screenLocked: Boolean,
        accessibilityConnected: Boolean
    ): SharedKmState {
        val prev = router.currentState
        val wasFocused = router.focusedOnDevice
        val next = router.update(
            userEnabled = userEnabled,
            extendedDisplayActive = extendedDisplayActive,
            screenLocked = screenLocked,
            accessibilityConnected = accessibilityConnected
        )
        val ctx = context
        if (!next.mode.isReady) {
            receiver.onCancelAll()
        }
        if (wasFocused && !next.mode.isReady) {
            if (ctx != null && negotiated != null) {
                val leaveReason = if (screenLocked) {
                    SharedKmLeaveReason.SCREEN_LOCKED
                } else {
                    SharedKmLeaveReason.DISCONNECT
                }
                sendLeave(SharedKmLeave(SharedKmEdge.RIGHT, 0, leaveReason), ctx)
            }
        }
        if (ctx != null && negotiated != null && next != prev) {
            FileTransferControl.withControlGuard {
                sendState(next, ctx)
            }
            FileTransferControl.flushPending()
        }
        return next
    }

    private fun sendState(state: SharedKmState, ctx: ControlHandlerContext) {
        ctx.send(
            ControlMessage(
                flags = 0,
                capabilityId = ControlCapabilityId.SHARED_KM,
                messageType = SharedKmMessageType.KM_STATE,
                streamId = 0L,
                body = state.encode()
            )
        )
    }

    private fun sendLeave(leave: SharedKmLeave, ctx: ControlHandlerContext) {
        FileTransferControl.withControlGuard {
            ctx.send(
                ControlMessage(
                    flags = 0,
                    capabilityId = ControlCapabilityId.SHARED_KM,
                    messageType = SharedKmMessageType.KM_LEAVE,
                    streamId = 0L,
                    body = leave.encode()
                )
            )
        }
        FileTransferControl.flushPending()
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
            registry.register(ControlCapabilityId.SHARED_KM, POLICY)
        }
    }
}
