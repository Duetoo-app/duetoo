package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.notifications.AppFilterMode
import com.dutoo.dutoo.notifications.AppFilterSettings
import com.dutoo.dutoo.notifications.InMemorySettingsStore
import com.dutoo.dutoo.notifications.ListenerAccessState
import com.dutoo.dutoo.notifications.NotificationBridge
import com.dutoo.dutoo.notifications.NotificationHostSettings
import com.dutoo.dutoo.notifications.NotificationRateLimiter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class NotificationCapabilityHandlerTest {
    private lateinit var bridge: NotificationBridge
    private lateinit var handler: NotificationCapabilityHandler
    private lateinit var context: RecordingControlContext
    private var nowMs = 1_700_000_000_000L

    @Before
    fun setUp() {
        val store = InMemorySettingsStore()
        store.setSettings(
            byteArrayOf(1, 2, 3, 4),
            NotificationHostSettings(
                featureEnabled = true,
                filter = AppFilterSettings(AppFilterMode.ALL_EXCEPT, emptySet())
            )
        )
        bridge = NotificationBridge(
            settingsStore = store,
            rateLimiter = NotificationRateLimiter(now = { nowMs }),
            now = { nowMs }
        )
        bridge.updateAccess(ListenerAccessState.Active)
        handler = NotificationCapabilityHandler(bridge)
        context = RecordingControlContext(now = nowMs)
    }

    private fun negotiate(flags: Int = NotificationParamFlags.SINK or NotificationParamFlags.DISMISS_BACK) {
        val cap = NegotiatedCapability(
            id = ControlCapabilityId.NOTIFICATIONS,
            revision = 1,
            canSend = true,
            canReceive = true,
            peerParams = NotificationParams(flags, maxIconBytes = 8_192).encode()
        )
        handler.sessionDidNegotiate(cap, context)
    }

    @Test
    fun negotiateAndControlFactory() {
        val registry = ControlPolicyRegistry()
        val handlers = NotificationControl.install(registry, bridge)
        assertEquals(1, handlers.size)
        assertSame(bridge, NotificationControl.bridge())
        assertEquals(1, NotificationControl.handlers().size)
        assertTrue(
            registry.allows(
                ControlCapabilityId.NOTIFICATIONS,
                ControlPolicyDirection.OUTBOUND,
                context.deviceId,
                DevicePermission.VIEW_ONLY
            )
        )
        assertEquals(ControlCapabilityId.NOTIFICATIONS, handler.descriptor.id)

        negotiate()
        assertTrue(context.sent.any { it.messageType == NotificationMessageType.SOURCE_STATE })
    }

    @Test
    fun handleSinkStateIconRequestAndBadMessages() {
        negotiate()
        context.sent.clear()

        val sinkState = ControlMessage(
            0,
            ControlCapabilityId.NOTIFICATIONS,
            NotificationMessageType.SINK_STATE,
            0L,
            NotificationMessages.encodeSinkState(NotificationSinkState.ON, 0)
        )
        assertEquals(ControlHandleOutcome.HANDLED, handler.handle(sinkState, context))

        val iconReq = ControlMessage(
            0,
            ControlCapabilityId.NOTIFICATIONS,
            NotificationMessageType.ICON_REQUEST,
            0L,
            NotificationMessages.encodeIconRequest(1, ByteArray(8) { 1 })!!
        )
        assertEquals(ControlHandleOutcome.HANDLED, handler.handle(iconReq, context))

        // Bad payloads produce BAD_MESSAGE errors
        for (type in listOf(
            NotificationMessageType.SINK_STATE,
            NotificationMessageType.ICON_REQUEST,
            NotificationMessageType.DISMISS_REQUEST
        )) {
            context.sent.clear()
            val bad = ControlMessage(0, ControlCapabilityId.NOTIFICATIONS, type, 0L, byteArrayOf(0xFF.toByte()))
            assertEquals(ControlHandleOutcome.HANDLED, handler.handle(bad, context))
            assertEquals(1, context.sent.size)
            assertEquals(CoreMessageType.ERROR, context.sent[0].messageType)
        }
    }

    @Test
    fun handleDismissRequestEnabledAndDisabled() {
        // Dismiss-back disabled
        negotiate(flags = NotificationParamFlags.SINK)
        context.sent.clear()
        val dismiss = ControlMessage(
            0,
            ControlCapabilityId.NOTIFICATIONS,
            NotificationMessageType.DISMISS_REQUEST,
            0L,
            NotificationMessages.encodeNotifId(1234L)
        )
        assertEquals(ControlHandleOutcome.HANDLED, handler.handle(dismiss, context))
        assertEquals(1, context.sent.size)
        assertEquals(CoreMessageType.ERROR, context.sent[0].messageType)

        // Dismiss-back enabled
        negotiate(flags = NotificationParamFlags.SINK or NotificationParamFlags.DISMISS_BACK)
        context.sent.clear()
        assertEquals(ControlHandleOutcome.HANDLED, handler.handle(dismiss, context))
        assertTrue(context.sent.isEmpty())
    }

    @Test
    fun handleWrongDirectionWrongCapabilityAndUnsupportedType() {
        negotiate()
        val wrongCap = ControlMessage(
            0,
            ControlCapabilityId.CLIPBOARD,
            NotificationMessageType.SINK_STATE,
            0L,
            ByteArray(0)
        )
        assertEquals(ControlHandleOutcome.UNSUPPORTED_TYPE, handler.handle(wrongCap, context))

        for (type in listOf(
            NotificationMessageType.SOURCE_STATE,
            NotificationMessageType.APP_INFO,
            NotificationMessageType.ICON_DATA,
            NotificationMessageType.POST,
            NotificationMessageType.REMOVE,
            NotificationMessageType.SYNC_END
        )) {
            context.sent.clear()
            val msg = ControlMessage(0, ControlCapabilityId.NOTIFICATIONS, type, 0L, ByteArray(0))
            assertEquals(ControlHandleOutcome.HANDLED, handler.handle(msg, context))
            assertEquals(1, context.sent.size)
            assertEquals(CoreMessageType.ERROR, context.sent[0].messageType)
        }

        val unknown = ControlMessage(0, ControlCapabilityId.NOTIFICATIONS, 0x77, 0L, ByteArray(0))
        assertEquals(ControlHandleOutcome.UNSUPPORTED_TYPE, handler.handle(unknown, context))
    }

    @Test
    fun stateDidChangeStreamResetAndClose() {
        context.channelState = ControlChannelState.Off
        negotiate()
        context.sent.clear()

        handler.stateDidChange(ControlStateChange.Channel(ControlChannelState.Ready), context)
        assertTrue(context.sent.any { it.messageType == NotificationMessageType.SOURCE_STATE })

        handler.stateDidChange(
            ControlStateChange.Channel(ControlChannelState.Failed(ControlChannelFailure.VIOLATIONS)),
            context
        )
        handler.stateDidChange(ControlStateChange.Channel(ControlChannelState.Off), context)
        handler.stateDidChange(ControlStateChange.Policy(false), context)
        handler.stateDidChange(ControlStateChange.Policy(true), context)
        handler.stateDidChange(
            ControlStateChange.Permission(DevicePermission.CONTROL, DevicePermission.VIEW_ONLY),
            context
        )
        handler.streamDidReset(2L, 0, ControlStreamOrigin.REMOTE)
        handler.sessionDidClose(ControlCloseReason.UserDisconnect)
    }
}
