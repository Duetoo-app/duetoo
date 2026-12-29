@file:Suppress("ReturnCount")

package com.dutoo.dutoo.protocol

import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ThreadLocalRandom

/** Feature policy: CLIPBOARD allowed when the host is pinned (trusted). */
class ClipboardFeaturePolicy(
    private val isPinned: (ByteArray) -> Boolean
) : ControlFeaturePolicy {
    override fun allows(direction: ControlPolicyDirection, deviceId: ByteArray, permission: Int) =
        isPinned(deviceId)
}

/**
 * 029 `ControlCapabilityHandler` for CLIPBOARD on Android (Spec 022).
 * Uses `context.deviceId` (Mac host id) per call.
 */
class ClipboardHandler(
    private val consent: ClipboardConsentStore,
    private val onIndicate: (ClipboardIndicatorEvent) -> Unit = {},
    private val onPromptNeeded: (ByteArray) -> Unit = {},
    private val onApply: (ByteArray, ClipboardCommand.Apply) -> Unit = { _, _ -> },
    private val clipIdGenerator: () -> Long = { ThreadLocalRandom.current().nextLong() }
) : ControlCapabilityHandler {
    override val descriptor: CapabilityDescriptor get() = ClipboardParams.descriptor

    private val engines = ConcurrentHashMap<String, ClipboardSyncEngine>()
    private val negotiated = ConcurrentHashMap.newKeySet<String>()

    companion object {
        fun registerPolicy(registry: ControlPolicyRegistry, isPinned: (ByteArray) -> Boolean) {
            registry.register(
                ControlCapabilityId.CLIPBOARD,
                ClipboardFeaturePolicy(isPinned)
            )
        }

        private fun key(id: ByteArray) = id.joinToString("") { "%02x".format(it) }
    }

    override fun sessionDidNegotiate(capability: NegotiatedCapability, context: ControlHandlerContext) {
        val hostKey = key(context.deviceId)
        if (!capability.isUsable) {
            negotiated.remove(hostKey)
            return
        }
        negotiated.add(hostKey)
        val peerMax = ClipboardParams.decodeMaxTextBytes(capability.peerParams)
        val engine = ClipboardSyncEngine(clipIdGenerator = clipIdGenerator)
        engines[hostKey] = engine
        val allowed = consent.allowed(context.deviceId) == true
        val local = ClipboardConsent.androidState(allowed, context.permission)
        execute(engine.handle(ClipboardEngineInput.SessionReady(local, peerMax)), context)
    }

    override fun handle(message: ControlMessage, context: ControlHandlerContext): ControlHandleOutcome {
        val hostKey = key(context.deviceId)
        if (!negotiated.contains(hostKey)) return ControlHandleOutcome.HANDLED
        val engine = engines[hostKey] ?: return ControlHandleOutcome.HANDLED
        return when (message.messageType) {
            ClipboardMessageType.STATE -> {
                val bits = ClipboardMessages.decodeState(message.body)
                    ?: return ControlHandleOutcome.HANDLED
                if (bits != 0 && consent.allowed(context.deviceId) == null) {
                    onPromptNeeded(context.deviceId)
                    onIndicate(ClipboardIndicatorEvent.PromptNeeded)
                }
                execute(engine.handle(ClipboardEngineInput.PeerState(bits)), context)
                ControlHandleOutcome.HANDLED
            }
            ClipboardMessageType.TEXT -> handleText(engine, message, context)
            ClipboardMessageType.RESULT -> {
                val decoded = ClipboardMessages.decodeResult(message.body)
                    ?: return ControlHandleOutcome.HANDLED
                onIndicate(ClipboardIndicatorEvent.Result(decoded.second))
                ControlHandleOutcome.HANDLED
            }
            else -> ControlHandleOutcome.UNSUPPORTED_TYPE
        }
    }

    override fun streamDidReset(streamId: Long, code: Int, origin: ControlStreamOrigin) = Unit

    override fun stateDidChange(change: ControlStateChange, context: ControlHandlerContext) {
        val engine = engines[key(context.deviceId)] ?: return
        when (change) {
            is ControlStateChange.Permission -> {
                val allowed = consent.allowed(context.deviceId) == true
                val bits = ClipboardConsent.androidState(allowed, change.new)
                execute(engine.handle(ClipboardEngineInput.PermissionChanged(change.new)), context)
                execute(engine.handle(ClipboardEngineInput.LocalStateChanged(bits)), context)
            }
            is ControlStateChange.Channel -> {
                if (change.state !is ControlChannelState.Ready) {
                    onIndicate(ClipboardIndicatorEvent.ChannelUnavailable)
                }
            }
            is ControlStateChange.Policy -> Unit
        }
    }

    override fun sessionDidClose(reason: ControlCloseReason) {
        engines.values.forEach { it.handle(ClipboardEngineInput.Close) }
        engines.clear()
        negotiated.clear()
    }

    fun setAllowed(hostId: ByteArray, allowed: Boolean, context: ControlHandlerContext?) {
        consent.setAllowed(hostId, allowed)
        val engine = engines[key(hostId)] ?: return
        val bits = ClipboardConsent.androidState(
            allowed,
            context?.permission ?: DevicePermission.CONTROL
        )
        val cmds = engine.handle(ClipboardEngineInput.LocalStateChanged(bits))
        if (context != null) execute(cmds, context)
    }

    fun onFocusRead(
        hostId: ByteArray,
        info: ClipDescriptionInfo,
        text: ClipboardReadResult?,
        nowMs: Long,
        context: ControlHandlerContext
    ) {
        val engine = engines[key(hostId)] ?: return
        val cmds = engine.handle(ClipboardEngineInput.LocalChange(info, text, nowMs)) +
            engine.handle(
                ClipboardEngineInput.Tick(nowMs + ClipboardTiming.DEFAULTS.debounceMs)
            )
        execute(cmds, context)
    }

    fun applyWriteResult(hostId: ByteArray, ok: Boolean, clipId: Long, text: ByteArray) {
        engines[key(hostId)]?.handle(ClipboardEngineInput.WriteCompleted(ok, clipId, text))
    }

    private fun handleText(
        engine: ClipboardSyncEngine,
        message: ControlMessage,
        context: ControlHandlerContext
    ): ControlHandleOutcome {
        val decoded = ClipboardMessages.decodeText(message.body)
            ?: return ControlHandleOutcome.HANDLED
        if (message.streamId != 0L) {
            context.consumed(message.streamId, message.body.size.toLong())
        }
        val cmds = engine.handle(
            ClipboardEngineInput.RemoteText(
                decoded.first,
                decoded.second,
                decoded.third,
                message.streamId,
                context.now
            )
        )
        execute(cmds, context)
        return ControlHandleOutcome.HANDLED
    }

    private fun execute(commands: List<ClipboardCommand>, context: ControlHandlerContext) {
        for (command in commands) {
            when (command) {
                is ClipboardCommand.SendState ->
                    drop(context.send(ClipboardMessages.controlState(command.bits)))
                is ClipboardCommand.SendText -> sendText(command, context)
                is ClipboardCommand.Reply ->
                    drop(
                        context.send(
                            ClipboardMessages.controlResult(
                                command.clipId,
                                command.result,
                                command.streamId
                            )
                        )
                    )
                is ClipboardCommand.Apply -> {
                    onApply(context.deviceId, command)
                    onIndicate(
                        ClipboardIndicatorEvent.Synced(
                            ClipboardDirection.MAC_TO_DEVICE,
                            command.text.size
                        )
                    )
                }
                is ClipboardCommand.Indicate -> onIndicate(command.event)
                is ClipboardCommand.WakeAt -> Unit
            }
        }
    }

    private fun sendText(command: ClipboardCommand.SendText, context: ControlHandlerContext) {
        val streamId = if (ClipboardMessages.requiresStream(command.text.size)) {
            context.requestStream()
        } else {
            0L
        }
        drop(
            context.send(
                ClipboardMessages.controlText(
                    command.clipId,
                    command.flags,
                    command.text,
                    streamId
                )
            )
        )
        if (streamId != 0L) context.closeStream(streamId)
    }

    private fun drop(@Suppress("UNUSED_PARAMETER") result: ControlSendResult) {
        // FR-022-33: unavailable ⇒ drop, never retry.
    }
}
