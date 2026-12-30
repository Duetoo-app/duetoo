@file:Suppress("ReturnCount")

package com.dutoo.dutoo.protocol

import java.util.concurrent.ThreadLocalRandom

sealed class ClipboardCommand {
    data class SendState(val bits: Int) : ClipboardCommand()
    data class SendText(val clipId: Long, val flags: Int, val text: ByteArray) : ClipboardCommand() {
        override fun equals(other: Any?) =
            other is SendText && clipId == other.clipId && flags == other.flags &&
                text.contentEquals(other.text)

        override fun hashCode() = 31 * (31 * clipId.hashCode() + flags) + text.contentHashCode()
    }

    data class Reply(val clipId: Long, val result: Int, val streamId: Long) : ClipboardCommand()
    data class Apply(val text: ByteArray, val clipId: Long, val sensitive: Boolean) : ClipboardCommand() {
        override fun equals(other: Any?) =
            other is Apply && clipId == other.clipId && sensitive == other.sensitive &&
                text.contentEquals(other.text)

        override fun hashCode() =
            31 * (31 * clipId.hashCode() + sensitive.hashCode()) + text.contentHashCode()
    }

    data class Indicate(val event: ClipboardIndicatorEvent) : ClipboardCommand()
    data class WakeAt(val atMs: Long) : ClipboardCommand()
}

sealed class ClipboardEngineInput {
    data class SessionReady(val localState: Int, val peerMaxTextBytes: Int) : ClipboardEngineInput()
    data class PeerState(val bits: Int) : ClipboardEngineInput()
    data class LocalStateChanged(val bits: Int) : ClipboardEngineInput()
    data class PermissionChanged(val permission: Int) : ClipboardEngineInput()
    data class LocalChange(
        val info: ClipDescriptionInfo,
        val text: ClipboardReadResult?,
        val nowMs: Long
    ) : ClipboardEngineInput()

    data class Tick(val nowMs: Long) : ClipboardEngineInput()
    data class RemoteText(
        val clipId: Long,
        val flags: Int,
        val text: ByteArray,
        val streamId: Long,
        val nowMs: Long
    ) : ClipboardEngineInput()

    data class RemoteResult(val clipId: Long, val result: Int) : ClipboardEngineInput()
    data class WriteCompleted(val ok: Boolean, val clipId: Long, val text: ByteArray) : ClipboardEngineInput()
    object Close : ClipboardEngineInput()
}

data class ClipboardEngineConfig(
    val timing: ClipboardTiming = ClipboardTiming.DEFAULTS,
    val requireControlToAccept: Boolean = false,
    val useOwnMarker: Boolean = true,
    val useContentEquality: Boolean = true,
    val useClipIdDedupe: Boolean = true,
    val useConflictLocalWins: Boolean = true
)

/** Per-peer clipboard sync engine (Spec 022). Pure; clock injected via inputs. */
class ClipboardSyncEngine(
    private val config: ClipboardEngineConfig = ClipboardEngineConfig(),
    private var permission: Int = DevicePermission.CONTROL,
    private val clipIdGenerator: () -> Long = { ThreadLocalRandom.current().nextLong() }
) {
    private var localState = 0
    private var peerState: Int? = null
    private var peerMaxTextBytes = ClipboardLimits.DEFAULT_MAX_TEXT_BYTES
    private var ready = false
    private var closed = false

    private var baselineTimestamp: Long? = null
    private var lastSeenTimestamp: Long? = null
    private var ownClipIdHex: String? = null
    private var lastAppliedText: ByteArray? = null
    private var lastSentText: ByteArray? = null
    private val recentClipIds = ArrayDeque<Long>()

    private var pendingText: ByteArray? = null
    private var pendingSince: Long? = null
    private var lastChangeAt: Long? = null
    private var lastSendAt: Long? = null
    private var inboundTokens = config.timing.inboundBurst
    private var inboundRefillAt: Long? = null

    val isSendingNeeded: Boolean
        get() = ready && !closed &&
            ClipboardStateBits.sending(localState) &&
            peerState?.let { ClipboardStateBits.accepting(it) } == true

    fun handle(input: ClipboardEngineInput): List<ClipboardCommand> {
        if (closed) return emptyList()
        return when (input) {
            is ClipboardEngineInput.SessionReady -> onReady(input.localState, input.peerMaxTextBytes)
            is ClipboardEngineInput.PeerState -> {
                peerState = input.bits
                emptyList()
            }
            is ClipboardEngineInput.LocalStateChanged -> {
                localState = input.bits
                if (ready) listOf(ClipboardCommand.SendState(input.bits)) else emptyList()
            }
            is ClipboardEngineInput.PermissionChanged -> {
                permission = input.permission
                emptyList()
            }
            is ClipboardEngineInput.LocalChange -> onLocal(input)
            is ClipboardEngineInput.Tick -> onTick(input.nowMs)
            is ClipboardEngineInput.RemoteText -> onRemote(input)
            is ClipboardEngineInput.RemoteResult ->
                listOf(ClipboardCommand.Indicate(ClipboardIndicatorEvent.Result(input.result)))
            is ClipboardEngineInput.WriteCompleted -> {
                if (input.ok) {
                    ownClipIdHex = ClipboardPolicy.clipIdHex(input.clipId)
                    lastAppliedText = input.text
                }
                emptyList()
            }
            ClipboardEngineInput.Close -> {
                closed = true
                pendingText = null
                lastAppliedText = null
                lastSentText = null
                emptyList()
            }
        }
    }

    private fun onReady(local: Int, peerMax: Int): List<ClipboardCommand> {
        ready = true
        localState = local
        peerMaxTextBytes = minOf(peerMax, ClipboardLimits.HARD_MAX_TEXT_BYTES)
        return listOf(ClipboardCommand.SendState(local))
    }

    private fun onLocal(input: ClipboardEngineInput.LocalChange): List<ClipboardCommand> {
        val ts = input.info.timestampMs
        if (baselineTimestamp == null) {
            baselineTimestamp = ts
            lastSeenTimestamp = ts
            return emptyList()
        }
        if (ts != null && ts == lastSeenTimestamp) return emptyList()
        lastSeenTimestamp = ts

        if (config.useOwnMarker &&
            ClipboardPolicy.isOwnClip(input.info.extras, ownClipIdHex)
        ) {
            return emptyList()
        }
        ClipboardPolicy.precheck(input.info)?.let {
            return listOf(ClipboardCommand.Indicate(ClipboardIndicatorEvent.Skipped(it)))
        }
        val textResult = input.text ?: return emptyList()
        when (textResult) {
            ClipboardReadResult.Unreadable ->
                return listOf(
                    ClipboardCommand.Indicate(
                        ClipboardIndicatorEvent.Skipped(ClipboardSkipReason.UNREADABLE)
                    )
                )
            ClipboardReadResult.NotText ->
                return listOf(
                    ClipboardCommand.Indicate(
                        ClipboardIndicatorEvent.Skipped(ClipboardSkipReason.NOT_PLAIN_TEXT)
                    )
                )
            is ClipboardReadResult.Text -> {
                ClipboardPolicy.checkText(textResult.utf8, peerMaxTextBytes)?.let {
                    return listOf(ClipboardCommand.Indicate(ClipboardIndicatorEvent.Skipped(it)))
                }
                val sameContent = textResult.utf8.contentEquals(lastAppliedText) ||
                    textResult.utf8.contentEquals(lastSentText)
                if (config.useContentEquality && sameContent) {
                    return listOf(
                        ClipboardCommand.Indicate(
                            ClipboardIndicatorEvent.Skipped(ClipboardSkipReason.CONTENT_EQUAL)
                        )
                    )
                }
                pendingText = textResult.utf8
                if (pendingSince == null) pendingSince = input.nowMs
                lastChangeAt = input.nowMs
                return wakeCommands(input.nowMs)
            }
        }
    }

    private fun onTick(nowMs: Long): List<ClipboardCommand> {
        val text = pendingText ?: return emptyList()
        val since = pendingSince ?: nowMs
        val quiet = nowMs - (lastChangeAt ?: nowMs)
        val waited = nowMs - since
        val quietEnough = quiet >= config.timing.debounceMs
        val maxWait = waited >= config.timing.maxWaitMs
        if (!quietEnough && !maxWait) return wakeCommands(nowMs)
        lastSendAt?.let {
            if (nowMs - it < config.timing.minSendIntervalMs) {
                return listOf(ClipboardCommand.WakeAt(it + config.timing.minSendIntervalMs))
            }
        }
        if (!ClipboardConsent.maySend(localState, peerState)) {
            pendingText = null
            pendingSince = null
            return emptyList()
        }
        pendingText = null
        pendingSince = null
        lastChangeAt = null
        lastSendAt = nowMs
        lastSentText = text
        val clipId = clipIdGenerator()
        return listOf(
            ClipboardCommand.SendText(clipId, 0, text),
            ClipboardCommand.Indicate(
                ClipboardIndicatorEvent.Synced(ClipboardDirection.DEVICE_TO_MAC, text.size)
            )
        )
    }

    private fun onRemote(input: ClipboardEngineInput.RemoteText): List<ClipboardCommand> {
        refillInbound(input.nowMs)
        if (inboundTokens <= 0) {
            return listOf(
                ClipboardCommand.Reply(
                    input.clipId,
                    ClipboardResultCode.RATE_LIMITED,
                    input.streamId
                )
            )
        }
        inboundTokens -= 1
        if (config.useClipIdDedupe && recentClipIds.contains(input.clipId)) {
            return listOf(
                ClipboardCommand.Reply(input.clipId, ClipboardResultCode.DUPLICATE, input.streamId)
            )
        }
        rememberClipId(input.clipId)
        if (!ClipboardConsent.mayApply(localState, permission, config.requireControlToAccept)) {
            return listOf(
                ClipboardCommand.Reply(
                    input.clipId,
                    ClipboardResultCode.NOT_ACCEPTING,
                    input.streamId
                )
            )
        }
        if (config.useConflictLocalWins && pendingText != null) {
            return listOf(
                ClipboardCommand.Reply(
                    input.clipId,
                    ClipboardResultCode.SUPERSEDED,
                    input.streamId
                )
            )
        }
        if (input.text.isEmpty() || !ClipboardMessages.isValidUtf8(input.text)) {
            return listOf(
                ClipboardCommand.Reply(input.clipId, ClipboardResultCode.INVALID, input.streamId)
            )
        }
        if (input.text.size > ClipboardLimits.HARD_MAX_TEXT_BYTES) {
            return listOf(
                ClipboardCommand.Reply(input.clipId, ClipboardResultCode.TOO_LARGE, input.streamId)
            )
        }
        val sensitive = (input.flags and 1) == 1
        return listOf(
            ClipboardCommand.Apply(input.text, input.clipId, sensitive),
            ClipboardCommand.Reply(input.clipId, ClipboardResultCode.APPLIED, input.streamId),
            ClipboardCommand.Indicate(
                ClipboardIndicatorEvent.Synced(ClipboardDirection.MAC_TO_DEVICE, input.text.size)
            )
        )
    }

    private fun wakeCommands(nowMs: Long): List<ClipboardCommand> {
        val debounceAt = (lastChangeAt ?: nowMs) + config.timing.debounceMs
        val maxAt = (pendingSince ?: nowMs) + config.timing.maxWaitMs
        return listOf(ClipboardCommand.WakeAt(minOf(debounceAt, maxAt)))
    }

    private fun refillInbound(nowMs: Long) {
        val rate = maxOf(config.timing.inboundPerSecond, 1)
        if (inboundRefillAt == null) {
            inboundRefillAt = nowMs
            return
        }
        val elapsed = nowMs - (inboundRefillAt ?: nowMs)
        val add = (elapsed * rate / 1_000).toInt()
        if (add > 0) {
            inboundTokens = minOf(config.timing.inboundBurst, inboundTokens + add)
            inboundRefillAt = nowMs
        }
    }

    private fun rememberClipId(clipId: Long) {
        recentClipIds.addLast(clipId)
        while (recentClipIds.size > 8) recentClipIds.removeFirst()
    }
}
