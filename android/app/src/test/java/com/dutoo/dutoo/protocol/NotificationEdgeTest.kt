package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.notifications.ActiveNotificationSource
import com.dutoo.dutoo.notifications.AppFilterMode
import com.dutoo.dutoo.notifications.AppFilterSettings
import com.dutoo.dutoo.notifications.ForwardGate
import com.dutoo.dutoo.notifications.InMemorySettingsStore
import com.dutoo.dutoo.notifications.ListenerAccessState
import com.dutoo.dutoo.notifications.NotificationAndroidCategory
import com.dutoo.dutoo.notifications.NotificationBridge
import com.dutoo.dutoo.notifications.NotificationHostSettings
import com.dutoo.dutoo.notifications.NotificationRateLimiter
import com.dutoo.dutoo.notifications.NotificationSink
import com.dutoo.dutoo.notifications.NotificationSnapshot
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class NotificationEdgeTest {
    @Test
    fun messageBodiesEqualsHashCodeAndDefaults() {
        val h1 = ByteArray(8) { 1 }
        val h2 = ByteArray(8) { 2 }
        val app1 = AppInfoBody(1, h1, "com.a", "App A")
        val app2 = AppInfoBody(1, ByteArray(8) { 1 }, "com.a", "App A")
        val app3 = AppInfoBody(2, h2, "com.b", "App B")
        assertEquals(app1, app2)
        assertEquals(app1.hashCode(), app2.hashCode())
        assertNotEquals(app1, app3)
        assertFalse(app1.equals("x"))

        val req1 = IconRequestBody(1, h1)
        val req2 = IconRequestBody(1, ByteArray(8) { 1 })
        val req3 = IconRequestBody(2, h2)
        assertEquals(req1, req2)
        assertEquals(req1.hashCode(), req2.hashCode())
        assertNotEquals(req1, req3)
        assertFalse(req1.equals("x"))

        val data1 = IconDataBody(1, h1, 1, byteArrayOf(9, 8))
        val data2 = IconDataBody(1, ByteArray(8) { 1 }, 1, byteArrayOf(9, 8))
        val data3 = IconDataBody(1, h1, 1, byteArrayOf(7))
        assertEquals(data1, data2)
        assertEquals(data1.hashCode(), data2.hashCode())
        assertNotEquals(data1, data3)
        assertFalse(data1.equals("x"))

        val stateBytes = NotificationMessages.encodeSourceState(
            NotificationSourceState.ACTIVE,
            NotificationContentMode.FULL
        )
        assertEquals(3, stateBytes.size)
    }

    @Test
    fun bridgeAccessToggleContentModeAndRemovePaths() {
        val deviceId = byteArrayOf(1, 2, 3, 4)
        val store = InMemorySettingsStore()
        store.setSettings(
            deviceId,
            NotificationHostSettings(
                featureEnabled = true,
                filter = AppFilterSettings(AppFilterMode.ALLOW_LIST, setOf("com.example.chat"))
            )
        )
        var nowMs = 1_700_000_000_000L
        val bridge = NotificationBridge(
            settingsStore = store,
            rateLimiter = NotificationRateLimiter(now = { nowMs }),
            now = { nowMs }
        )
        val sent = mutableListOf<ControlMessage>()
        val sink = object : NotificationSink {
            override fun send(message: ControlMessage): ControlSendResult {
                sent.add(message)
                return ControlSendResult.Queued
            }

            override fun requestStream(): Long = 2L
        }
        bridge.setActiveSource(object : ActiveNotificationSource {
            override fun activeEligible(
                gate: ForwardGate,
                settings: NotificationHostSettings
            ): List<NotificationSnapshot> = emptyList()
            override fun appLabel(packageName: String): String = "Chat"
            override fun appIconPng(packageName: String): ByteArray? = null
        })
        bridge.attachSink(deviceId, sink)
        bridge.onCapabilityEnabled(true, 0, 8_192)
        bridge.onChannelReady()

        // setAccessActive transitions ACTIVE -> LISTENER_DISCONNECTED -> ACTIVE
        bridge.setAccessActive(true)
        assertTrue(sent.any { it.messageType == NotificationMessageType.SOURCE_STATE })
        sent.clear()
        bridge.setAccessActive(false)
        assertTrue(sent.any { it.messageType == NotificationMessageType.SOURCE_STATE })
        bridge.setAccessActive(true)

        // setContentMode emits SOURCE_STATE
        sent.clear()
        bridge.setContentMode(NotificationContentMode.APP_NAME_ONLY)
        assertTrue(sent.any { it.messageType == NotificationMessageType.SOURCE_STATE })

        // Post then remove while sink ON sends REMOVE
        bridge.onSinkState(NotificationSinkState.ON, 0)
        val snap = NotificationSnapshot(
            key = "k-1",
            packageName = "com.example.chat",
            title = "Alice",
            text = "Hello",
            category = NotificationAndroidCategory.MESSAGE,
            postedAtMs = nowMs
        )
        bridge.onPosted(snap)
        sent.clear()
        bridge.onRemoved("k-1")
        assertTrue(sent.any { it.messageType == NotificationMessageType.REMOVE })

        // Remove when sink OFF does not send REMOVE
        bridge.onSinkState(NotificationSinkState.OFF, 0)
        sent.clear()
        bridge.onRemoved("k-2")
        assertFalse(sent.any { it.messageType == NotificationMessageType.REMOVE })

        // Remove when channel closed cleans up without sending
        bridge.onChannelFailedOrClosed()
        bridge.updateAccess(ListenerAccessState.FeatureOff)
        bridge.onRemoved("k-3")
        assertTrue(sent.isEmpty())
    }
}
