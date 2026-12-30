package com.dutoo.dutoo.notifications

import com.dutoo.dutoo.protocol.ControlFlags
import com.dutoo.dutoo.protocol.ControlMessage
import com.dutoo.dutoo.protocol.ControlSendResult
import com.dutoo.dutoo.protocol.NotificationMessageType
import com.dutoo.dutoo.protocol.NotificationMessages
import com.dutoo.dutoo.protocol.NotificationPostFlags
import com.dutoo.dutoo.protocol.NotificationSinkState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** T-23-10 / T-23-12 */
class NotificationBridgeTest {
    private val deviceId = byteArrayOf(1, 2, 3, 4)
    private lateinit var store: InMemorySettingsStore
    private var nowMs = 1_700_000_000_000L
    private lateinit var bridge: NotificationBridge
    private lateinit var sink: RecordingSink
    private lateinit var source: FakeSource

    @Before
    fun setUp() {
        store = InMemorySettingsStore()
        store.setSettings(
            deviceId,
            NotificationHostSettings(
                featureEnabled = true,
                filter = AppFilterSettings(AppFilterMode.ALLOW_LIST, setOf("com.example.chat"))
            )
        )
        nowMs = 1_700_000_000_000L
        bridge = NotificationBridge(
            settingsStore = store,
            rateLimiter = NotificationRateLimiter(now = { nowMs }),
            now = { nowMs }
        )
        sink = RecordingSink()
        source = FakeSource()
        bridge.setActiveSource(source)
        bridge.attachSink(deviceId, sink)
        bridge.onCapabilityEnabled(true, 0, 16_384)
        bridge.updateAccess(ListenerAccessState.Active)
        bridge.onChannelReady()
    }

    @Test
    fun sourceState_afterReady() {
        assertTrue(sink.messages.any { it.messageType == NotificationMessageType.SOURCE_STATE })
    }

    @Test
    fun noPost_beforeSinkOn() {
        bridge.onPosted(chatSnap())
        assertFalse(sink.messages.any { it.messageType == NotificationMessageType.POST })

        for (state in listOf(
            NotificationSinkState.OFF,
            NotificationSinkState.OS_DENIED,
            NotificationSinkState.ASK_PENDING,
            NotificationSinkState.UNAVAILABLE
        )) {
            sink.messages.clear()
            bridge.onSinkState(state, 0)
            bridge.onPosted(chatSnap(key = "k-$state"))
            assertFalse(
                "state=$state",
                sink.messages.any { it.messageType == NotificationMessageType.POST }
            )
        }
    }

    @Test
    fun appInfo_precedesFirstPost() {
        bridge.onSinkState(NotificationSinkState.ON, 0)
        sink.messages.clear()
        bridge.onPosted(chatSnap())
        val types = sink.messages.map { it.messageType }
        val appIdx = types.indexOf(NotificationMessageType.APP_INFO)
        val postIdx = types.indexOf(NotificationMessageType.POST)
        assertTrue(appIdx >= 0)
        assertTrue(postIdx >= 0)
        assertTrue(appIdx < postIdx)
    }

    @Test
    fun iconRequest_answeredOnce() {
        bridge.onSinkState(NotificationSinkState.ON, 0)
        bridge.onPosted(chatSnap())
        val appInfo = sink.messages.first { it.messageType == NotificationMessageType.APP_INFO }
        val decoded = NotificationMessages.decodeAppInfo(appInfo.body)!!
        sink.messages.clear()
        assertTrue(bridge.onIconRequest(decoded.appId, decoded.iconHash))
        assertEquals(1, sink.messages.count { it.messageType == NotificationMessageType.ICON_DATA })
        val icon = sink.messages.first { it.messageType == NotificationMessageType.ICON_DATA }
        assertTrue(icon.flags and ControlFlags.FLOW_CONTROLLED != 0)
        assertTrue(icon.flags and ControlFlags.END_STREAM != 0)
        assertTrue(icon.streamId % 2 == 1L)
        sink.messages.clear()
        assertFalse(bridge.onIconRequest(decoded.appId, decoded.iconHash))
        assertTrue(sink.messages.none { it.messageType == NotificationMessageType.ICON_DATA })
    }

    @Test
    fun sinkCleared_onClose() {
        bridge.onSinkState(NotificationSinkState.ON, 0)
        bridge.onChannelFailedOrClosed()
        assertFalse(bridge.canReadContent())
        bridge.onPosted(chatSnap())
        assertTrue(sink.messages.none { it.messageType == NotificationMessageType.POST })
    }

    @Test
    fun catchUp_paced_and_syncEnd() {
        source.active = listOf(
            chatSnap(key = "a", postedAtMs = nowMs - 1_000),
            chatSnap(key = "b", postedAtMs = nowMs - 500),
            chatSnap(key = "c", postedAtMs = nowMs)
        )
        sink.messages.clear()
        bridge.onSinkState(NotificationSinkState.ON, flags = 0x01) // WANT_CATCH_UP
        // First pace tick sends one catch-up post.
        assertEquals(1, sink.messages.count { it.messageType == NotificationMessageType.POST })
        nowMs += 100
        bridge.flush(nowMs)
        nowMs += 100
        bridge.flush(nowMs)
        nowMs += 100
        bridge.flush(nowMs)
        val posts = sink.messages.filter { it.messageType == NotificationMessageType.POST }
        assertEquals(3, posts.size)
        posts.forEach {
            val body = NotificationMessages.decodePost(it.body)!!
            assertTrue(body.flags and NotificationPostFlags.CATCH_UP != 0)
        }
        assertTrue(sink.messages.any { it.messageType == NotificationMessageType.SYNC_END })
        val sync = sink.messages.last { it.messageType == NotificationMessageType.SYNC_END }
        val ids = NotificationMessages.decodeSyncEnd(sync.body)!!
        assertEquals(3, ids.size)
    }

    @Test
    fun firstEnable_noCatchUpHistory_onlySyncEnd() {
        source.active = listOf(chatSnap())
        sink.messages.clear()
        bridge.onSinkState(NotificationSinkState.ON, flags = 0)
        assertTrue(sink.messages.none { it.messageType == NotificationMessageType.POST })
        assertTrue(sink.messages.any { it.messageType == NotificationMessageType.SYNC_END })
    }

    @Test
    fun catchUp_bounds() {
        source.active = (0 until 30).map { i ->
            chatSnap(key = "n$i", postedAtMs = nowMs - i * 1_000L)
        }
        // One older than 15 min
        source.active = source.active + chatSnap(
            key = "old",
            postedAtMs = nowMs - 16L * 60L * 1_000L
        )
        sink.messages.clear()
        bridge.onSinkState(NotificationSinkState.ON, flags = 0x01)
        repeat(25) {
            nowMs += 100
            bridge.flush(nowMs)
        }
        val posts = sink.messages.count { it.messageType == NotificationMessageType.POST }
        assertEquals(20, posts)
        assertFalse(
            sink.messages.filter { it.messageType == NotificationMessageType.POST }
                .any {
                    NotificationMessages.decodePost(it.body)!!.notifId ==
                        NotificationMessages.notifId("old")
                }
        )
    }

    @Test
    fun gateClosed_blocksContentRead() {
        store.setSettings(deviceId, NotificationHostSettings(featureEnabled = false))
        assertFalse(bridge.canReadContent())
    }

    @Test
    fun concurrentBinderAndIoAccessDoesNotThrowOrDeadlock() {
        val controlLock = Any()
        val lockingSink = object : NotificationSink {
            override fun send(message: ControlMessage): ControlSendResult {
                synchronized(controlLock) {
                    return ControlSendResult.Queued
                }
            }

            override fun requestStream(): Long {
                synchronized(controlLock) {
                    return 1L
                }
            }
        }
        bridge.attachSink(deviceId, lockingSink)
        bridge.onCapabilityEnabled(true, 0, 16_384)
        bridge.updateAccess(ListenerAccessState.Active)
        bridge.onChannelReady()
        bridge.onSinkState(NotificationSinkState.ON, flags = 0x01)

        val failures = java.util.concurrent.ConcurrentLinkedQueue<Throwable>()
        val threads = ArrayList<Thread>()
        // Binder-like threads: post/remove/updateAccess/keyFor
        repeat(3) { tid ->
            threads += Thread {
                try {
                    repeat(200) { i ->
                        val key = "0|com.example.chat|t$tid|$i"
                        bridge.onPosted(chatSnap(key = key, postedAtMs = nowMs + i))
                        bridge.keyFor(NotificationMessages.notifId(key))
                        if (i % 3 == 0) bridge.onRemoved(key)
                        if (i % 25 == 0) bridge.updateAccess(ListenerAccessState.Active)
                    }
                } catch (t: Throwable) {
                    failures.add(t)
                }
            }
        }
        // IO-like threads calling into NotificationBridge while holding controlLock (AB/BA test)
        repeat(2) { tid ->
            threads += Thread {
                try {
                    repeat(150) { i ->
                        synchronized(controlLock) {
                            when ((i + tid) % 4) {
                                0 -> bridge.onSinkState(NotificationSinkState.ON, flags = 0x01)
                                1 -> bridge.flush(nowMs + i * 100L)
                                2 -> bridge.onIconRequest(1, ByteArray(8))
                                3 -> {
                                    bridge.clearSink()
                                    bridge.attachSink(deviceId, lockingSink)
                                    bridge.onCapabilityEnabled(true, 0, 16_384)
                                    bridge.updateAccess(ListenerAccessState.Active)
                                    bridge.onChannelReady()
                                    bridge.onSinkState(NotificationSinkState.ON, flags = 0)
                                }
                            }
                        }
                    }
                } catch (t: Throwable) {
                    failures.add(t)
                }
            }
        }
        threads.forEach { it.start() }
        threads.forEach { it.join(10_000) }
        assertTrue(
            "threads should finish without deadlock",
            threads.all { !it.isAlive }
        )
        assertTrue(
            "unexpected concurrent failure: ${failures.firstOrNull()}",
            failures.isEmpty()
        )
    }

    @Test
    fun iconRequest_cleansPendingOnThrow_andIgnoresStaleSinkGeneration() {
        bridge.onSinkState(NotificationSinkState.ON, 0)
        bridge.onPosted(chatSnap())
        val appInfo = sink.messages.first { it.messageType == NotificationMessageType.APP_INFO }
        val decoded = NotificationMessages.decodeAppInfo(appInfo.body)!!

        // First call throws inside source.appIconPng — iconPending must be cleared so retry works.
        val throwingSource = object : ActiveNotificationSource {
            var shouldThrow = true
            override fun activeEligible(
                gate: ForwardGate,
                settings: NotificationHostSettings
            ): List<NotificationSnapshot> = emptyList()

            override fun appLabel(packageName: String): String = "Chat"

            override fun appIconPng(packageName: String): ByteArray {
                if (shouldThrow) error("boom")
                return source.appIconPng(packageName)
            }
        }
        bridge.setActiveSource(throwingSource)
        try {
            bridge.onIconRequest(decoded.appId, decoded.iconHash)
        } catch (_: IllegalStateException) {
            // Expected
        }
        throwingSource.shouldThrow = false
        sink.messages.clear()
        assertTrue(bridge.onIconRequest(decoded.appId, decoded.iconHash))

        // Simulate sink swap mid-flight: stale send completes after clearSink + attachSink.
        val newSink = RecordingSink()
        val swapSink = object : NotificationSink {
            override fun send(message: ControlMessage): ControlSendResult {
                if (message.messageType == NotificationMessageType.ICON_DATA) {
                    bridge.clearSink()
                    bridge.attachSink(deviceId, newSink)
                    bridge.onCapabilityEnabled(true, 0, 16_384)
                    bridge.updateAccess(ListenerAccessState.Active)
                    bridge.onChannelReady()
                    bridge.onSinkState(NotificationSinkState.ON, 0)
                }
                return ControlSendResult.Queued
            }

            override fun requestStream(): Long = 9L
        }
        bridge.clearSink()
        bridge.attachSink(deviceId, swapSink)
        bridge.onCapabilityEnabled(true, 0, 16_384)
        bridge.updateAccess(ListenerAccessState.Active)
        bridge.onChannelReady()
        bridge.onSinkState(NotificationSinkState.ON, 0)
        bridge.onPosted(chatSnap(key = "swap-1", title = "Before swap"))
        // Trigger ICON_DATA on swapSink; inside send(), bridge swaps to newSink before returning Queued.
        assertTrue(bridge.onIconRequest(decoded.appId, decoded.iconHash))
        // New sink should be unaffected by the stale in-flight icon completion.
        bridge.onPosted(chatSnap(key = "swap-2", title = "After swap"))
        val swapApp = NotificationMessages.decodeAppInfo(
            newSink.messages.first { it.messageType == NotificationMessageType.APP_INFO }.body
        )!!
        newSink.messages.clear()
        assertTrue(bridge.onIconRequest(swapApp.appId, swapApp.iconHash))
    }

    private fun chatSnap(
        key: String = "0|com.example.chat|tag|1",
        postedAtMs: Long = nowMs,
        title: String = "Hi"
    ) = NotificationSnapshot(
        key = key,
        packageName = "com.example.chat",
        title = title,
        text = "Yo",
        category = NotificationAndroidCategory.MESSAGE,
        postedAtMs = postedAtMs
    )

    private class RecordingSink : NotificationSink {
        val messages = ArrayList<ControlMessage>()
        private var nextStream = 1L
        override fun send(message: ControlMessage): ControlSendResult {
            messages += message
            return ControlSendResult.Queued
        }

        override fun requestStream(): Long {
            val id = nextStream
            nextStream += 2
            return id
        }
    }

    private class FakeSource : ActiveNotificationSource {
        var active: List<NotificationSnapshot> = emptyList()
        private val png = byteArrayOf(
            0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
            0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
            0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
            0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4.toByte(),
            0x89.toByte(), 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
            0x54, 0x78, 0x9C.toByte(), 0x63, 0x00, 0x01, 0x00, 0x00,
            0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4.toByte(), 0x00,
            0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE.toByte(),
            0x42, 0x60, 0x82.toByte()
        )

        override fun activeEligible(
            gate: ForwardGate,
            settings: NotificationHostSettings
        ): List<NotificationSnapshot> = active

        override fun appLabel(packageName: String): String = "Chat"

        override fun appIconPng(packageName: String): ByteArray = png
    }
}
