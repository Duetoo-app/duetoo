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
    private val lock = Any()

    private var sink: NotificationSink? = null
    private var sinkGeneration: Long = 0L
    private var deviceId: ByteArray = ByteArray(0)
    private var channelReady: Boolean = false
    private var capabilityEnabled: Boolean = false
    private var accessActive: Boolean = false
    private var sourceStateCode: Int = NotificationSourceState.OFF_BY_USER
    private var sinkState: Int = NotificationSinkState.OFF
    private var wantCatchUp: Boolean = false
    private var contentMode: Int = NotificationContentMode.FULL
    private var source: ActiveNotificationSource? = null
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

    private data class PendingSend(
        val sink: NotificationSink,
        val messages: List<ControlMessage>
    )

    private data class AppMeta(
        val label: String,
        val iconHash: ByteArray
    )

    private data class PostWork(
        val payload: ForwardPayload,
        val notifId: Long,
        val update: Boolean,
        val catchUp: Boolean,
        val gen: Long,
        val needApp: Boolean,
        val source: ActiveNotificationSource?
    )

    private data class IconReservation(
        val token: String,
        val pkg: String,
        val gen: Long,
        val sink: NotificationSink,
        val source: ActiveNotificationSource?,
        val maxBytes: Int
    )

    private data class CatchUpSnapshot(
        val gen: Long,
        val source: ActiveNotificationSource,
        val gate: ForwardGate,
        val settings: NotificationHostSettings
    )

    private data class FlushBatch(
        val gen: Long,
        val source: ActiveNotificationSource?,
        val items: List<Triple<Long, ForwardPayload, Boolean>>, // (notifId, payload, catchUp)
        val missingPackages: Set<String>,
        val sendSyncEnd: Boolean
    )

    fun attachSink(deviceId: ByteArray, sink: NotificationSink) {
        synchronized(lock) {
            this.deviceId = deviceId.copyOf()
            this.sink = sink
            sinkGeneration += 1
        }
    }

    fun clearSink() {
        synchronized(lock) {
            sink = null
            sinkGeneration += 1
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
    }

    fun setActiveSource(source: ActiveNotificationSource?) {
        synchronized(lock) {
            this.source = source
        }
    }

    fun setAccessActive(active: Boolean) {
        val pending = synchronized(lock) {
            accessActive = active
            if (!active && sourceStateCode == NotificationSourceState.ACTIVE) {
                sourceStateCode = NotificationSourceState.LISTENER_DISCONNECTED
            } else if (active) {
                sourceStateCode = NotificationSourceState.ACTIVE
            }
            if (channelReady && capabilityEnabled) buildSourceStateLocked() else null
        }
        dispatch(pending)
    }

    /** Maps [ListenerAccessState] into SOURCE_STATE + gate access bit. */
    fun updateAccess(state: ListenerAccessState) {
        val pending = synchronized(lock) {
            sourceStateCode = when (state) {
                is ListenerAccessState.FeatureOff -> NotificationSourceState.OFF_BY_USER
                is ListenerAccessState.NeedsAccess -> NotificationSourceState.ACCESS_NOT_GRANTED
                is ListenerAccessState.AccessGranted -> NotificationSourceState.LISTENER_DISCONNECTED
                is ListenerAccessState.Active -> NotificationSourceState.ACTIVE
                is ListenerAccessState.Disconnected -> NotificationSourceState.LISTENER_DISCONNECTED
            }
            accessActive = state is ListenerAccessState.Active
            if (channelReady && capabilityEnabled) buildSourceStateLocked() else null
        }
        dispatch(pending)
    }

    fun onCapabilityEnabled(
        enabled: Boolean,
        @Suppress("UNUSED_PARAMETER") peerFlags: Int,
        maxIconBytes: Int?
    ) {
        val pending = synchronized(lock) {
            capabilityEnabled = enabled
            if (maxIconBytes != null && maxIconBytes > 0) this.maxIconBytes = maxIconBytes
            if (enabled && channelReady) buildSourceStateLocked() else null
        }
        dispatch(pending)
    }

    fun onChannelReady() {
        val pending = synchronized(lock) {
            channelReady = true
            if (capabilityEnabled) buildSourceStateLocked() else null
        }
        dispatch(pending)
    }

    fun onChannelFailedOrClosed() {
        clearSink()
    }

    fun onSinkState(state: Int, flags: Int) {
        val action = synchronized(lock) {
            sinkState = state
            wantCatchUp = flags and 0x01 != 0
            if (isGateOpenLocked() && wantCatchUp) {
                true to sinkGeneration
            } else if (isGateOpenLocked() && !wantCatchUp) {
                false to sinkGeneration
            } else {
                null
            }
        } ?: return
        if (action.first) {
            beginCatchUp(action.second)
        } else {
            // First enable: SYNC_END with current set only (no history posts).
            sendSyncEndOnly(action.second)
        }
    }

    fun setContentMode(mode: Int) {
        val pending = synchronized(lock) {
            contentMode = mode
            if (channelReady && capabilityEnabled) buildSourceStateLocked() else null
        }
        dispatch(pending)
    }

    /**
     * FR-023-02: may the listener read notification content?
     * Must be checked before any mapper runs.
     */
    fun canReadContent(): Boolean = isGateOpen()

    fun gate(): ForwardGate = synchronized(lock) { gateLocked() }

    fun isGateOpen(): Boolean = synchronized(lock) { isGateOpenLocked() }

    fun keyFor(notifId: Long): String? = synchronized(lock) { keyByNotifId[notifId] }

    fun onPosted(snapshot: NotificationSnapshot) {
        val work = synchronized(lock) {
            if (!isGateOpenLocked()) return
            val s = settingsLocked()
            val g = gateLocked()
            val decision = NotificationForwardPolicy.evaluate(
                g,
                snapshot,
                s.copy(contentMode = contentMode)
            )
            if (decision is ForwardDecision.Drop) return
            val payload = (decision as ForwardDecision.Forward).payload
            val notifId = NotificationMessages.notifId(payload.key)
            val limited = rateLimiter.evaluatePost(notifId, payload)
            if (limited !is NotificationRateLimiter.LimitDecision.Allow) return
            PostWork(
                payload = limited.payload,
                notifId = notifId,
                update = limited.update,
                catchUp = false,
                gen = sinkGeneration,
                needApp = !appByPackage.containsKey(limited.payload.packageName),
                source = source
            )
        }
        val fetched = if (work.needApp) fetchAppMeta(work.source, work.payload.packageName) else null
        val pending = synchronized(lock) {
            if (sinkGeneration != work.gen || sinkState != NotificationSinkState.ON) return@synchronized null
            val out = sink ?: return@synchronized null
            val messages = ArrayList<ControlMessage>(2)
            val app = ensureAppInfoLocked(work.payload.packageName, fetched, messages)
                ?: return@synchronized null
            buildPostMessage(work.payload, work.notifId, app.appId, work.update, work.catchUp)
                ?.let { messages += it }
            if (messages.isEmpty()) return@synchronized null
            keyByNotifId[work.notifId] = work.payload.key
            trimKeyMapLocked()
            PendingSend(out, messages)
        }
        dispatch(pending)
    }

    fun onRemoved(key: String) {
        val notifId = NotificationMessages.notifId(key)
        val pending = synchronized(lock) {
            if (!rateLimiter.allowRemove(notifId)) return
            val out = sink
            val shouldSend = out != null &&
                channelReady &&
                capabilityEnabled &&
                sinkState == NotificationSinkState.ON
            val send = if (shouldSend) {
                val body = NotificationMessages.encodeNotifId(notifId)
                PendingSend(
                    out!!,
                    listOf(
                        ControlMessage(0, CAPABILITY_ID, NotificationMessageType.REMOVE, 0L, body)
                    )
                )
            } else {
                null
            }
            keyByNotifId.remove(notifId)
            rateLimiter.evictTracked(notifId)
            send
        }
        dispatch(pending)
    }

    fun flush(nowMs: Long = now()) {
        val batch = synchronized(lock) {
            val items = ArrayList<Triple<Long, ForwardPayload, Boolean>>()
            for ((notifId, payload) in rateLimiter.flush(nowMs)) {
                items += Triple(notifId, payload, false)
            }
            val (catchUpItems, sendSyncEnd) = drainCatchUpLocked(nowMs)
            items.addAll(catchUpItems)
            val missing = items
                .map { it.second.packageName }
                .filter { !appByPackage.containsKey(it) }
                .toSet()
            FlushBatch(
                gen = sinkGeneration,
                source = source,
                items = items,
                missingPackages = missing,
                sendSyncEnd = sendSyncEnd
            )
        }
        val fetched = HashMap<String, AppMeta>(batch.missingPackages.size)
        for (pkg in batch.missingPackages) {
            fetched[pkg] = fetchAppMeta(batch.source, pkg)
        }
        val pending = if (batch.items.isNotEmpty()) {
            synchronized(lock) {
                if (sinkGeneration != batch.gen || sinkState != NotificationSinkState.ON) {
                    return@synchronized null
                }
                val out = sink ?: return@synchronized null
                val messages = ArrayList<ControlMessage>(batch.items.size * 2)
                for ((notifId, payload, catchUp) in batch.items) {
                    val app = ensureAppInfoLocked(
                        payload.packageName,
                        fetched[payload.packageName],
                        messages
                    ) ?: continue
                    val update = !catchUp
                    buildPostMessage(payload, notifId, app.appId, update, catchUp)?.let {
                        messages += it
                        keyByNotifId[notifId] = payload.key
                        trimKeyMapLocked()
                    }
                }
                if (messages.isEmpty()) null else PendingSend(out, messages)
            }
        } else {
            null
        }
        dispatch(pending)
        if (batch.sendSyncEnd) {
            sendSyncEndOnly(batch.gen)
        }
    }

    fun onIconRequest(appId: Int, iconHash: ByteArray): Boolean {
        val reservation = synchronized(lock) {
            val out = sink ?: return false
            if (!capabilityEnabled) return false
            val pkg = packageByAppId[appId] ?: return false
            val info = appByPackage[pkg] ?: return false
            if (!info.iconHash.contentEquals(iconHash)) return false
            val token = "$appId:${iconHash.joinToString("") { "%02x".format(it) }}"
            if (token in iconSent || token in iconPending) return false
            if (iconSent.size + iconPending.size >= maxIconRequests) return false
            iconPending.add(token)
            IconReservation(token, pkg, sinkGeneration, out, source, maxIconBytes)
        }
        var succeeded = false
        try {
            val png = reservation.source?.appIconPng(reservation.pkg) ?: return false
            if (png.size > reservation.maxBytes) return false
            val hash = NotificationMessages.iconHash(png)
            if (!hash.contentEquals(iconHash)) return false
            val body = NotificationMessages.encodeIconData(
                appId,
                iconHash,
                NotificationMessages.ICON_FORMAT_PNG,
                png,
                reservation.maxBytes
            ) ?: return false
            val streamId = reservation.sink.requestStream()
            if (streamId == 0L) return false
            val result = reservation.sink.send(
                ControlMessage(
                    ControlFlags.FLOW_CONTROLLED or ControlFlags.END_STREAM,
                    CAPABILITY_ID,
                    NotificationMessageType.ICON_DATA,
                    streamId,
                    body
                )
            )
            succeeded = result is ControlSendResult.Queued
            return succeeded
        } finally {
            synchronized(lock) {
                iconPending.remove(reservation.token)
                if (succeeded && sinkGeneration == reservation.gen) {
                    iconSent.add(reservation.token)
                }
            }
        }
    }

    fun localParams(): ByteArray =
        NotificationParamsSource.encode(NotificationParamFlags.SOURCE or NotificationParamFlags.ICONS)

    private fun gateLocked(): ForwardGate = ForwardGate(
        featureEnabled = settingsLocked().featureEnabled,
        accessActive = accessActive,
        channelReady = channelReady,
        capabilityEnabled = capabilityEnabled,
        sinkOn = sinkState == NotificationSinkState.ON
    )

    private fun isGateOpenLocked(): Boolean = gateLocked().isOpen

    private fun settingsLocked(): NotificationHostSettings =
        if (deviceId.isEmpty()) {
            NotificationHostSettings()
        } else {
            settingsStore.settings(deviceId.copyOf())
        }

    private fun buildSourceStateLocked(): PendingSend? {
        val out = sink ?: return null
        val state = when {
            !settingsLocked().featureEnabled -> NotificationSourceState.OFF_BY_USER
            else -> sourceStateCode
        }
        val body = NotificationMessages.encodeSourceState(state, contentMode, 0)
        return PendingSend(
            out,
            listOf(
                ControlMessage(0, CAPABILITY_ID, NotificationMessageType.SOURCE_STATE, 0L, body)
            )
        )
    }

    private fun fetchAppMeta(src: ActiveNotificationSource?, packageName: String): AppMeta {
        val label = src?.appLabel(packageName) ?: packageName
        val png = src?.appIconPng(packageName)
        val hash = if (png != null) NotificationMessages.iconHash(png) else ByteArray(8)
        return AppMeta(label, hash)
    }

    private fun ensureAppInfoLocked(
        packageName: String,
        fetched: AppMeta?,
        messages: MutableList<ControlMessage>
    ): AppSessionInfo? {
        appByPackage[packageName]?.let { return it }
        if (nextAppId > maxApps || fetched == null) return null
        val appId = nextAppId++
        val info = AppSessionInfo(appId, packageName, fetched.label, fetched.iconHash)
        appByPackage[packageName] = info
        packageByAppId[appId] = packageName
        val body = NotificationMessages.encodeAppInfo(
            appId,
            fetched.iconHash,
            packageName,
            fetched.label
        ) ?: return null
        messages += ControlMessage(0, CAPABILITY_ID, NotificationMessageType.APP_INFO, 0L, body)
        return info
    }

    private fun buildPostMessage(
        payload: ForwardPayload,
        notifId: Long,
        appId: Int,
        update: Boolean,
        catchUp: Boolean
    ): ControlMessage? {
        var flags = payload.flags
        if (update) flags = flags or NotificationPostFlags.UPDATE
        if (catchUp) flags = flags or NotificationPostFlags.CATCH_UP
        val body = NotificationMessages.encodePost(
            notifId,
            appId,
            payload.postedAtMs,
            flags,
            payload.category,
            payload.title,
            payload.text
        ) ?: return null
        return ControlMessage(0, CAPABILITY_ID, NotificationMessageType.POST, 0L, body)
    }

    @Suppress("CyclomaticComplexMethod")
    private fun beginCatchUp(expectedGen: Long) {
        val snapshot = synchronized(lock) {
            if (sinkGeneration != expectedGen) return
            val src = source ?: run {
                return@synchronized null
            }
            CatchUpSnapshot(
                gen = expectedGen,
                source = src,
                gate = gateLocked(),
                settings = settingsLocked().copy(contentMode = contentMode)
            )
        }
        if (snapshot == null) {
            sendSyncEndOnly(expectedGen)
            return
        }
        val nowMs = now()
        val eligible = snapshot.source.activeEligible(snapshot.gate, snapshot.settings)
            .asSequence()
            .filter { nowMs - it.postedAtMs <= catchUpMaxAgeMs }
            .sortedByDescending { it.postedAtMs }
            .mapNotNull { snap ->
                when (val d = NotificationForwardPolicy.evaluate(snapshot.gate, snap, snapshot.settings)) {
                    is ForwardDecision.Forward -> d.payload
                    is ForwardDecision.Drop -> null
                }
            }
            .take(maxCatchUp)
            .toList()
            .asReversed() // oldest first for pacing
        val batch = synchronized(lock) {
            if (sinkGeneration != snapshot.gen || !isGateOpenLocked()) return
            catchUpQueue.clear()
            catchUpQueue.addAll(eligible)
            catchUpActive = true
            syncEndPending = true
            lastCatchUpSendMs = 0L
            val (catchUpItems, sendSyncEnd) = drainCatchUpLocked(nowMs)
            val missing = catchUpItems
                .map { it.second.packageName }
                .filter { !appByPackage.containsKey(it) }
                .toSet()
            FlushBatch(snapshot.gen, source, catchUpItems, missing, sendSyncEnd)
        }
        val fetched = HashMap<String, AppMeta>(batch.missingPackages.size)
        for (pkg in batch.missingPackages) {
            fetched[pkg] = fetchAppMeta(batch.source, pkg)
        }
        val pending = if (batch.items.isNotEmpty()) {
            synchronized(lock) {
                if (sinkGeneration != batch.gen || sinkState != NotificationSinkState.ON) {
                    return@synchronized null
                }
                val out = sink ?: return@synchronized null
                val messages = ArrayList<ControlMessage>(batch.items.size * 2)
                for ((notifId, payload, catchUp) in batch.items) {
                    val app = ensureAppInfoLocked(
                        payload.packageName,
                        fetched[payload.packageName],
                        messages
                    ) ?: continue
                    buildPostMessage(payload, notifId, app.appId, false, catchUp)?.let {
                        messages += it
                        keyByNotifId[notifId] = payload.key
                        trimKeyMapLocked()
                    }
                }
                if (messages.isEmpty()) null else PendingSend(out, messages)
            }
        } else {
            null
        }
        dispatch(pending)
        if (batch.sendSyncEnd) {
            sendSyncEndOnly(batch.gen)
        }
    }

    private fun drainCatchUpLocked(nowMs: Long): Pair<List<Triple<Long, ForwardPayload, Boolean>>, Boolean> {
        if (!catchUpActive || sinkState != NotificationSinkState.ON) {
            return emptyList<Triple<Long, ForwardPayload, Boolean>>() to false
        }
        val ready = ArrayList<Triple<Long, ForwardPayload, Boolean>>()
        while (catchUpQueue.isNotEmpty()) {
            if (lastCatchUpSendMs != 0L && nowMs - lastCatchUpSendMs < catchUpPaceMs) {
                return ready to false
            }
            val payload = catchUpQueue.removeAt(0)
            val notifId = NotificationMessages.notifId(payload.key)
            rateLimiter.rememberSent(
                notifId,
                payload.packageName,
                NotificationRateLimiter.ContentFingerprint(payload.title, payload.text, payload.flags)
            )
            lastCatchUpSendMs = nowMs
            ready += Triple(notifId, payload, true)
        }
        catchUpActive = false
        val shouldSyncEnd = syncEndPending
        syncEndPending = false
        return ready to shouldSyncEnd
    }

    private fun sendSyncEndOnly(expectedGen: Long) {
        val snapshot = synchronized(lock) {
            if (sinkGeneration != expectedGen || sink == null || sinkState != NotificationSinkState.ON) {
                return
            }
            val src = source
            Triple(src, gateLocked(), settingsLocked().copy(contentMode = contentMode))
        }
        val ids = snapshot.first?.activeEligible(snapshot.second, snapshot.third)
            ?.asSequence()
            ?.mapNotNull { snap ->
                when (NotificationForwardPolicy.evaluate(snapshot.second, snap, snapshot.third)) {
                    is ForwardDecision.Forward -> NotificationMessages.notifId(snap.key)
                    is ForwardDecision.Drop -> null
                }
            }
            ?.take(maxSyncIds)
            ?.toList()
            ?.toLongArray()
            ?: longArrayOf()
        val body = NotificationMessages.encodeSyncEnd(ids) ?: return
        val pending = synchronized(lock) {
            if (sinkGeneration != expectedGen || sinkState != NotificationSinkState.ON) {
                return@synchronized null
            }
            val out = sink ?: return@synchronized null
            PendingSend(
                out,
                listOf(
                    ControlMessage(0, CAPABILITY_ID, NotificationMessageType.SYNC_END, 0L, body)
                )
            )
        }
        dispatch(pending)
    }

    private fun dispatch(pending: PendingSend?) {
        if (pending == null) return
        for (message in pending.messages) {
            pending.sink.send(message)
        }
    }

    private fun trimKeyMapLocked() {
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
