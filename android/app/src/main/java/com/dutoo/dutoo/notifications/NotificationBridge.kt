@file:Suppress("LongParameterList", "UnusedPrivateProperty", "ReturnCount")

package com.dutoo.dutoo.notifications

import com.dutoo.dutoo.protocol.ControlFlags
import com.dutoo.dutoo.protocol.ControlMessage
import com.dutoo.dutoo.protocol.ControlSendResult
import com.dutoo.dutoo.protocol.NotificationContentMode
import com.dutoo.dutoo.protocol.NotificationMessageType
import com.dutoo.dutoo.protocol.NotificationMessages
import com.dutoo.dutoo.protocol.NotificationParamFlags
import com.dutoo.dutoo.protocol.NotificationPostFlags
import com.dutoo.dutoo.protocol.NotificationSinkState
import com.dutoo.dutoo.protocol.NotificationSourceState
import java.util.LinkedHashMap

/** Outbound sink set by the 029 handler when the channel is Ready; cleared on close/Failed. */
interface NotificationSink {
    fun send(message: ControlMessage): ControlSendResult
    fun requestStream(): Long
}

/** Supplies active notifications and app metadata for catch-up / APP_INFO / icons. */
interface ActiveNotificationSource {
    fun activeEligible(gate: ForwardGate, settings: NotificationHostSettings): List<NotificationSnapshot>
    fun appLabel(packageName: String): String
    fun appIconPng(packageName: String): ByteArray?
}

data class AppSessionInfo(
    val appId: Int,
    val packageName: String,
    val label: String,
    val iconHash: ByteArray
)

/**
 * Process-wide bridge between the listener and the control channel (FR-023-15…18).
 * Pure of Android framework types.
 */
class NotificationBridge(
    private val settingsStore: SettingsStore,
    private val rateLimiter: NotificationRateLimiter,
    private val now: () -> Long = { System.currentTimeMillis() },
    private val ownPackageName: String = "com.dutoo.dutoo",
    private val maxCatchUp: Int = 20,
    private val catchUpMaxAgeMs: Long = 15L * 60L * 1_000L,
    private val catchUpPaceMs: Long = 100L,
    private val maxSyncIds: Int = 100,
    private val maxApps: Int = 256,
    private val maxIconRequests: Int = 64
) {
    @Volatile
    private var sink: NotificationSink? = null

    @Volatile
    private var deviceId: ByteArray = ByteArray(0)

    @Volatile
    private var channelReady: Boolean = false

    @Volatile
    private var capabilityEnabled: Boolean = false

    @Volatile
    private var accessActive: Boolean = false

    @Volatile
    private var sourceStateCode: Int = NotificationSourceState.OFF_BY_USER

    @Volatile
    private var sinkState: Int = NotificationSinkState.OFF

    @Volatile
    private var wantCatchUp: Boolean = false

    @Volatile
    private var contentMode: Int = NotificationContentMode.FULL

    @Volatile
    private var source: ActiveNotificationSource? = null

    @Volatile
    private var maxIconBytes: Int = 16_384

    private var nextAppId = 1
    private val appByPackage = LinkedHashMap<String, AppSessionInfo>()
    private val packageByAppId = HashMap<Int, String>()
    private val keyByNotifId = LinkedHashMap<Long, String>(16, 0.75f, true)
    private val iconSent = HashSet<String>()
    private val iconPending = HashSet<String>()
    private var lastCatchUpSendMs = 0L
    private val catchUpQueue = ArrayList<ForwardPayload>()
    private var catchUpActive = false
    private var syncEndPending = false

    fun attachSink(deviceId: ByteArray, sink: NotificationSink) {
        this.deviceId = deviceId.copyOf()
        this.sink = sink
    }

    fun clearSink() {
        sink = null
        channelReady = false
        capabilityEnabled = false
        sinkState = NotificationSinkState.OFF
        wantCatchUp = false
        catchUpQueue.clear()
        catchUpActive = false
        syncEndPending = false
        appByPackage.clear()
        packageByAppId.clear()
        nextAppId = 1
        iconSent.clear()
        iconPending.clear()
        keyByNotifId.clear()
    }

    fun setActiveSource(source: ActiveNotificationSource?) {
        this.source = source
    }

    fun setAccessActive(active: Boolean) {
        accessActive = active
        if (!active && sourceStateCode == NotificationSourceState.ACTIVE) {
            sourceStateCode = NotificationSourceState.LISTENER_DISCONNECTED
        } else if (active) {
            sourceStateCode = NotificationSourceState.ACTIVE
        }
        if (channelReady && capabilityEnabled) emitSourceState()
    }

    /** Maps [ListenerAccessState] into SOURCE_STATE + gate access bit. */
    fun updateAccess(state: ListenerAccessState) {
        sourceStateCode = when (state) {
            is ListenerAccessState.FeatureOff -> NotificationSourceState.OFF_BY_USER
            is ListenerAccessState.NeedsAccess -> NotificationSourceState.ACCESS_NOT_GRANTED
            is ListenerAccessState.AccessGranted -> NotificationSourceState.LISTENER_DISCONNECTED
            is ListenerAccessState.Active -> NotificationSourceState.ACTIVE
            is ListenerAccessState.Disconnected -> NotificationSourceState.LISTENER_DISCONNECTED
        }
        accessActive = state is ListenerAccessState.Active
        if (channelReady && capabilityEnabled) emitSourceState()
    }

    fun onCapabilityEnabled(enabled: Boolean, @Suppress("UNUSED_PARAMETER") peerFlags: Int, maxIconBytes: Int?) {
        capabilityEnabled = enabled
        if (maxIconBytes != null && maxIconBytes > 0) this.maxIconBytes = maxIconBytes
        if (enabled && channelReady) emitSourceState()
    }

    fun onChannelReady() {
        channelReady = true
        if (capabilityEnabled) emitSourceState()
    }

    fun onChannelFailedOrClosed() {
        clearSink()
    }

    fun onSinkState(state: Int, flags: Int) {
        sinkState = state
        wantCatchUp = flags and 0x01 != 0
        if (isGateOpen() && wantCatchUp) {
            beginCatchUp()
        } else if (isGateOpen() && !wantCatchUp) {
            // First enable: SYNC_END with current set only (no history posts).
            sendSyncEndOnly()
        }
    }

    fun setContentMode(mode: Int) {
        contentMode = mode
        if (channelReady && capabilityEnabled) emitSourceState()
    }

    /**
     * FR-023-02: may the listener read notification content?
     * Must be checked before any mapper runs.
     */
    fun canReadContent(): Boolean = isGateOpen()

    fun gate(): ForwardGate = ForwardGate(
        featureEnabled = settings().featureEnabled,
        accessActive = accessActive,
        channelReady = channelReady,
        capabilityEnabled = capabilityEnabled,
        sinkOn = sinkState == NotificationSinkState.ON
    )

    fun isGateOpen(): Boolean = gate().isOpen

    fun keyFor(notifId: Long): String? = keyByNotifId[notifId]

    fun onPosted(snapshot: NotificationSnapshot) {
        if (!canReadContent()) return
        val settings = settings()
        val decision = NotificationForwardPolicy.evaluate(gate(), snapshot, settings.copy(contentMode = contentMode))
        if (decision is ForwardDecision.Drop) return
        val payload = (decision as ForwardDecision.Forward).payload
        val notifId = NotificationMessages.notifId(payload.key)
        when (val limited = rateLimiter.evaluatePost(notifId, payload)) {
            is NotificationRateLimiter.LimitDecision.Allow ->
                sendPost(limited.payload, notifId, update = limited.update, catchUp = false)
            is NotificationRateLimiter.LimitDecision.Coalesce -> Unit
            is NotificationRateLimiter.LimitDecision.Drop -> Unit
        }
    }

    fun onRemoved(key: String) {
        val notifId = NotificationMessages.notifId(key)
        if (!rateLimiter.allowRemove(notifId)) return
        if (sink == null || !channelReady || !capabilityEnabled) {
            keyByNotifId.remove(notifId)
            rateLimiter.evictTracked(notifId)
            return
        }
        if (sinkState != NotificationSinkState.ON) {
            keyByNotifId.remove(notifId)
            rateLimiter.evictTracked(notifId)
            return
        }
        val body = NotificationMessages.encodeNotifId(notifId)
        sink?.send(
            ControlMessage(
                0,
                CAPABILITY_ID,
                NotificationMessageType.REMOVE,
                0L,
                body
            )
        )
        keyByNotifId.remove(notifId)
        rateLimiter.evictTracked(notifId)
    }

    fun flush(nowMs: Long = now()) {
        for ((notifId, payload) in rateLimiter.flush(nowMs)) {
            sendPost(payload, notifId, update = true, catchUp = false)
        }
        paceCatchUp(nowMs)
    }

    fun onIconRequest(appId: Int, iconHash: ByteArray): Boolean {
        if (!capabilityEnabled || sink == null) return false
        val pkg = packageByAppId[appId] ?: return false
        val info = appByPackage[pkg] ?: return false
        if (!info.iconHash.contentEquals(iconHash)) return false
        val token = "$appId:${iconHash.joinToString("") { "%02x".format(it) }}"
        if (token in iconSent || token in iconPending) return false
        if (iconSent.size + iconPending.size >= maxIconRequests) return false
        val png = source?.appIconPng(pkg) ?: return false
        if (png.size > maxIconBytes) return false
        val hash = NotificationMessages.iconHash(png)
        if (!hash.contentEquals(iconHash)) return false
        val body = NotificationMessages.encodeIconData(
            appId,
            iconHash,
            NotificationMessages.ICON_FORMAT_PNG,
            png,
            maxIconBytes
        ) ?: return false
        val streamId = sink!!.requestStream()
        if (streamId == 0L) return false
        iconPending.add(token)
        val result = sink!!.send(
            ControlMessage(
                ControlFlags.FLOW_CONTROLLED or ControlFlags.END_STREAM,
                CAPABILITY_ID,
                NotificationMessageType.ICON_DATA,
                streamId,
                body
            )
        )
        iconPending.remove(token)
        if (result is ControlSendResult.Queued) {
            iconSent.add(token)
            return true
        }
        return false
    }

    fun localParams(): ByteArray =
        NotificationParamsSource.encode(NotificationParamFlags.SOURCE or NotificationParamFlags.ICONS)

    private fun settings(): NotificationHostSettings =
        if (deviceId.isEmpty()) {
            NotificationHostSettings()
        } else {
            settingsStore.settings(deviceId)
        }

    private fun emitSourceState() {
        val out = sink ?: return
        val state = when {
            !settings().featureEnabled -> NotificationSourceState.OFF_BY_USER
            else -> sourceStateCode
        }
        val body = NotificationMessages.encodeSourceState(state, contentMode, 0)
        out.send(
            ControlMessage(0, CAPABILITY_ID, NotificationMessageType.SOURCE_STATE, 0L, body)
        )
    }

    private fun ensureAppInfo(packageName: String): AppSessionInfo? {
        appByPackage[packageName]?.let { return it }
        if (nextAppId > maxApps) return null
        val label = source?.appLabel(packageName) ?: packageName
        val png = source?.appIconPng(packageName)
        val hash = if (png != null) NotificationMessages.iconHash(png) else ByteArray(8)
        val appId = nextAppId++
        val info = AppSessionInfo(appId, packageName, label, hash)
        appByPackage[packageName] = info
        packageByAppId[appId] = packageName
        val body = NotificationMessages.encodeAppInfo(appId, hash, packageName, label) ?: return null
        sink?.send(
            ControlMessage(0, CAPABILITY_ID, NotificationMessageType.APP_INFO, 0L, body)
        )
        return info
    }

    private fun sendPost(
        payload: ForwardPayload,
        notifId: Long,
        update: Boolean,
        catchUp: Boolean
    ) {
        val out = sink ?: return
        if (sinkState != NotificationSinkState.ON) return
        val app = ensureAppInfo(payload.packageName) ?: return
        var flags = payload.flags
        if (update) flags = flags or NotificationPostFlags.UPDATE
        if (catchUp) flags = flags or NotificationPostFlags.CATCH_UP
        val body = NotificationMessages.encodePost(
            notifId,
            app.appId,
            payload.postedAtMs,
            flags,
            payload.category,
            payload.title,
            payload.text
        ) ?: return
        out.send(
            ControlMessage(0, CAPABILITY_ID, NotificationMessageType.POST, 0L, body)
        )
        keyByNotifId[notifId] = payload.key
        trimKeyMap()
    }

    private fun beginCatchUp() {
        val src = source ?: run {
            sendSyncEndOnly()
            return
        }
        val settings = settings().copy(contentMode = contentMode)
        val gate = gate()
        val nowMs = now()
        val eligible = src.activeEligible(gate, settings)
            .asSequence()
            .filter { nowMs - it.postedAtMs <= catchUpMaxAgeMs }
            .sortedByDescending { it.postedAtMs }
            .mapNotNull { snap ->
                when (val d = NotificationForwardPolicy.evaluate(gate, snap, settings)) {
                    is ForwardDecision.Forward -> d.payload
                    is ForwardDecision.Drop -> null
                }
            }
            .take(maxCatchUp)
            .toList()
            .asReversed() // oldest first for pacing
        catchUpQueue.clear()
        catchUpQueue.addAll(eligible)
        catchUpActive = true
        syncEndPending = true
        lastCatchUpSendMs = 0L
        paceCatchUp(nowMs)
    }

    private fun paceCatchUp(nowMs: Long) {
        if (!catchUpActive) return
        if (sinkState != NotificationSinkState.ON) return
        while (catchUpQueue.isNotEmpty()) {
            if (lastCatchUpSendMs != 0L && nowMs - lastCatchUpSendMs < catchUpPaceMs) return
            val payload = catchUpQueue.removeAt(0)
            val notifId = NotificationMessages.notifId(payload.key)
            sendPost(payload, notifId, update = false, catchUp = true)
            rateLimiter.rememberSent(
                notifId,
                payload.packageName,
                NotificationRateLimiter.ContentFingerprint(payload.title, payload.text, payload.flags)
            )
            lastCatchUpSendMs = nowMs
        }
        catchUpActive = false
        if (syncEndPending) {
            syncEndPending = false
            sendSyncEndOnly()
        }
    }

    private fun sendSyncEndOnly() {
        val out = sink ?: return
        if (sinkState != NotificationSinkState.ON) return
        val settings = settings().copy(contentMode = contentMode)
        val gate = gate()
        val ids = source?.activeEligible(gate, settings)
            ?.asSequence()
            ?.mapNotNull { snap ->
                when (NotificationForwardPolicy.evaluate(gate, snap, settings)) {
                    is ForwardDecision.Forward -> NotificationMessages.notifId(snap.key)
                    is ForwardDecision.Drop -> null
                }
            }
            ?.take(maxSyncIds)
            ?.toList()
            ?.toLongArray()
            ?: longArrayOf()
        val body = NotificationMessages.encodeSyncEnd(ids) ?: return
        out.send(
            ControlMessage(0, CAPABILITY_ID, NotificationMessageType.SYNC_END, 0L, body)
        )
    }

    private fun trimKeyMap() {
        while (keyByNotifId.size > 256) {
            val oldest = keyByNotifId.entries.iterator().next()
            keyByNotifId.remove(oldest.key)
        }
    }

    companion object {
        const val CAPABILITY_ID = 0x0020
    }
}

/** Local CAPS params helper (SOURCE|ICONS) without pulling Android types. */
internal object NotificationParamsSource {
    fun encode(flags: Int): ByteArray = byteArrayOf(0x01, 0x01, flags.toByte())
}
