package com.dutoo.dutoo.protocol

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class SharedKmTest {
    @Test
    fun messagesRoundTripAndRejectInvalidBytes() {
        val state = SharedKmState(SharedKmMode.READY_STANDARD, SharedKmStateReason.FALLBACK)
        assertEquals(state, SharedKmState.decode(state.encode()))
        assertNull(SharedKmState.decode(byteArrayOf(0x01)))
        assertNull(SharedKmState.decode(byteArrayOf(0x7F, 0x00)))
        assertNull(SharedKmState.decode(byteArrayOf(0x01, 0x7F)))
        assertTrue(SharedKmMode.READY_STANDARD.isReady)
        assertTrue(SharedKmMode.READY_ENHANCED.isReady)
        assertFalse(SharedKmMode.OFF.isReady)

        val enter = SharedKmEnter(SharedKmEdge.RIGHT, 32768, true)
        assertEquals(enter, SharedKmEnter.decode(enter.encode()))
        assertNull(SharedKmEnter.decode(byteArrayOf(0x01, 0x00)))
        assertNull(SharedKmEnter.decode(byteArrayOf(0x7F, 0x00, 0x00, 0x01)))

        val leave = SharedKmLeave(SharedKmEdge.LEFT, 1234, SharedKmLeaveReason.HOTKEY)
        assertEquals(leave, SharedKmLeave.decode(leave.encode()))
        assertNull(SharedKmLeave.decode(byteArrayOf(0x01)))
        assertNull(SharedKmLeave.decode(byteArrayOf(0x7F, 0x00, 0x00, 0x01)))
        assertNull(SharedKmLeave.decode(byteArrayOf(0x01, 0x00, 0x00, 0x7F)))

        val ptr = SharedKmPointerEvent(SharedKmPointerAction.RIGHT_CLICK, 100, 200, -5, 8, 999L)
        assertEquals(ptr, SharedKmPointerEvent.decode(ptr.encode()))
        assertNull(SharedKmPointerEvent.decode(ByteArray(12)))
        assertNull(SharedKmPointerEvent.decode(byteArrayOf(0x7F) + ByteArray(12)))

        SharedKmMode.values().forEach { assertEquals(it, SharedKmMode.fromCode(it.code)) }
        SharedKmStateReason.values().forEach { assertEquals(it, SharedKmStateReason.fromCode(it.code)) }
        SharedKmEdge.values().forEach { assertEquals(it, SharedKmEdge.fromCode(it.code)) }
        SharedKmLeaveReason.values().forEach { assertEquals(it, SharedKmLeaveReason.fromCode(it.code)) }
        SharedKmPointerAction.values().forEach { assertEquals(it, SharedKmPointerAction.fromCode(it.code)) }
    }

    @Test
    fun routerEnforcesConsentDisplayExclusionAndScreenLock() {
        val router = SharedKmRouter()
        assertEquals(
            SharedKmState(SharedKmMode.OFF, SharedKmStateReason.DISPLAY_ACTIVE),
            router.update(
                userEnabled = true,
                extendedDisplayActive = true,
                screenLocked = false,
                accessibilityConnected = true
            )
        )
        assertFalse(router.onEnter())
        assertEquals(
            SharedKmState(SharedKmMode.OFF, SharedKmStateReason.SCREEN_LOCKED),
            router.update(
                userEnabled = true,
                extendedDisplayActive = false,
                screenLocked = true,
                accessibilityConnected = true
            )
        )
        assertEquals(
            SharedKmState(SharedKmMode.NEEDS_PERMISSION, SharedKmStateReason.USER),
            router.update(
                userEnabled = true,
                extendedDisplayActive = false,
                screenLocked = false,
                accessibilityConnected = false
            )
        )
        assertEquals(
            SharedKmState(SharedKmMode.READY_STANDARD, SharedKmStateReason.USER),
            router.update(
                userEnabled = true,
                extendedDisplayActive = false,
                screenLocked = false,
                accessibilityConnected = true
            )
        )
        assertTrue(router.onEnter())
        assertTrue(router.focusedOnDevice)
        router.onLeave()
        assertFalse(router.focusedOnDevice)
    }

    @Test
    fun consentStoreDefaultsOffAndClearsOnForget() {
        val store = InMemorySharedKmConsentStore()
        val host = byteArrayOf(0x11, 0x22, 0x33)
        assertNull(store.decision(host))
        assertFalse(store.isAllowed(host))
        store.setAllowed(host, true)
        assertTrue(store.isAllowed(host))
        store.clear(host)
        assertNull(store.decision(host))
    }

    @Test
    fun handlerDispatchesWhenFocusedAndNotifiesOnLock() {
        val counts = IntArray(6)
        val receiver = object : SharedKmReceiver {
            override fun onEnter(enter: SharedKmEnter) { counts[0]++ }
            override fun onLeave(leave: SharedKmLeave) { counts[1]++ }
            override fun onPointer(event: SharedKmPointerEvent) { counts[2]++ }
            override fun onKey(event: CastKeyEvent) { counts[3]++ }
            override fun onNav(action: CastNavAction) { counts[4]++ }
            override fun onCancelAll() { counts[5]++ }
        }
        val hosts = ArrayList<ByteArray?>()
        val handler = SharedKmHandler(receiver) { hosts.add(it) }
        val ctx = RecordingControlContext()
        handler.sessionDidNegotiate(
            NegotiatedCapability(ControlCapabilityId.SHARED_KM, 1, true, true, ByteArray(0)),
            ctx
        )
        assertEquals(1, hosts.size)
        handler.updateState(
            userEnabled = true,
            extendedDisplayActive = false,
            screenLocked = false,
            accessibilityConnected = true
        )
        handler.handle(
            ControlMessage(
                0,
                ControlCapabilityId.SHARED_KM,
                SharedKmMessageType.KM_ENTER,
                0L,
                SharedKmEnter(SharedKmEdge.RIGHT, 1000).encode()
            ),
            ctx
        )
        assertEquals(1, counts[0])
        assertTrue(handler.focusedOnDevice)
        sendSampleInputs(handler, ctx)
        assertEquals(1, counts[2])
        assertEquals(1, counts[3])
        assertEquals(1, counts[4])
        assertEquals(1, counts[5])
        handler.updateState(
            userEnabled = true,
            extendedDisplayActive = false,
            screenLocked = true,
            accessibilityConnected = true
        )
        assertFalse(handler.focusedOnDevice)
        assertTrue(ctx.sent.any { it.messageType == SharedKmMessageType.KM_LEAVE })
        handler.sessionDidClose(ControlCloseReason.UserDisconnect)
        assertNull(hosts.last())
    }

    @Test
    fun handlerPolicyAndUnsupportedMessages() {
        var leaves = 0
        val receiver = object : SharedKmReceiver {
            override fun onEnter(enter: SharedKmEnter) = Unit
            override fun onLeave(leave: SharedKmLeave) { leaves++ }
            override fun onPointer(event: SharedKmPointerEvent) = Unit
            override fun onKey(event: CastKeyEvent) = Unit
            override fun onNav(action: CastNavAction) = Unit
            override fun onCancelAll() = Unit
        }
        val handler = SharedKmHandler(receiver)
        val ctx = RecordingControlContext()
        val registry = ControlPolicyRegistry()
        SharedKmHandler.registerPolicy(registry)
        assertTrue(
            registry.allows(
                ControlCapabilityId.SHARED_KM,
                ControlPolicyDirection.INBOUND,
                ByteArray(16),
                DevicePermission.VIEW_ONLY
            )
        )
        assertEquals(
            ControlHandleOutcome.UNSUPPORTED_TYPE,
            handler.handle(ControlMessage(0, 0x9999, 1, 0L, ByteArray(0)), ctx)
        )
        assertEquals(
            ControlHandleOutcome.UNSUPPORTED_TYPE,
            handler.handle(ControlMessage(0, ControlCapabilityId.SHARED_KM, 0x99, 0L, ByteArray(0)), ctx)
        )
        handler.handle(
            ControlMessage(
                0,
                ControlCapabilityId.SHARED_KM,
                SharedKmMessageType.KM_LEAVE,
                0L,
                SharedKmLeave(SharedKmEdge.RIGHT, 0, SharedKmLeaveReason.HOTKEY).encode()
            ),
            ctx
        )
        assertEquals(1, leaves)
        handler.streamDidReset(2L, 0, ControlStreamOrigin.LOCAL)
        handler.stateDidChange(ControlStateChange.Policy(true), ctx)
    }

    private fun sendSampleInputs(handler: SharedKmHandler, ctx: RecordingControlContext) {
        handler.handle(
            ControlMessage(
                0,
                ControlCapabilityId.SHARED_KM,
                SharedKmMessageType.KM_POINTER,
                0L,
                SharedKmPointerEvent(SharedKmPointerAction.MOVE, 100, 200, 1, 2, 5L).encode()
            ),
            ctx
        )
        handler.handle(
            ControlMessage(
                0,
                ControlCapabilityId.SHARED_KM,
                SharedKmMessageType.KM_POINTER,
                0L,
                SharedKmPointerEvent(SharedKmPointerAction.CANCEL, 0, 0, 0, 0, 6L).encode()
            ),
            ctx
        )
        handler.handle(
            ControlMessage(
                0,
                ControlCapabilityId.SHARED_KM,
                SharedKmMessageType.KM_KEY,
                0L,
                CastKeyEvent(ReverseCastKeyAction.TEXT, ReverseCastLogicalKey.NONE, 0, "ok").encode()!!
            ),
            ctx
        )
        handler.handle(
            ControlMessage(
                0,
                ControlCapabilityId.SHARED_KM,
                SharedKmMessageType.KM_NAV,
                0L,
                CastNavAction(ReverseCastNavActionType.BACK).encode()
            ),
            ctx
        )
    }

    @Test
    fun sharedFixtureMessagesDecodeAndRoundTrip() {
        val fixture = loadFixtureFile("shared-km-v1.json")
        val root = JSONObject(fixture.readText())
        val messages = root.getJSONArray("messages")
        assertTrue(messages.length() >= 10)
        for (i in 0 until messages.length()) {
            val row = messages.getJSONObject(i)
            val name = row.getString("name")
            val frameBytes = hexToBytes(row.getString("hex"))
            val decoded = ControlMessage.decode(frameBytes) as ControlMessageDecode.Message
            assertEquals(name, ControlCapabilityId.SHARED_KM, decoded.message.capabilityId)
            assertEquals(name, row.getInt("messageType"), decoded.message.messageType)
            val expected = row.getJSONObject("expected")
            when (decoded.message.messageType) {
                SharedKmMessageType.KM_STATE -> {
                    val state = SharedKmState.decode(decoded.message.body)!!
                    assertEquals(name, expected.getInt("mode"), state.mode.code)
                    assertEquals(name, expected.getInt("reason"), state.reason.code)
                    assertTrue(name, state.encode().contentEquals(decoded.message.body))
                }
                SharedKmMessageType.KM_ENTER -> {
                    val enter = SharedKmEnter.decode(decoded.message.body)!!
                    assertEquals(name, expected.getInt("edge"), enter.edge.code)
                    assertEquals(name, expected.getInt("entryNorm"), enter.entryNorm)
                    assertEquals(name, expected.getBoolean("cursorVisible"), enter.cursorVisible)
                    assertTrue(name, enter.encode().contentEquals(decoded.message.body))
                }
                SharedKmMessageType.KM_LEAVE -> {
                    val leave = SharedKmLeave.decode(decoded.message.body)!!
                    assertEquals(name, expected.getInt("edge"), leave.edge.code)
                    assertEquals(name, expected.getInt("exitNorm"), leave.exitNorm)
                    assertEquals(name, expected.getInt("reason"), leave.reason.code)
                    assertTrue(name, leave.encode().contentEquals(decoded.message.body))
                }
                SharedKmMessageType.KM_POINTER -> {
                    val ptr = SharedKmPointerEvent.decode(decoded.message.body)!!
                    assertEquals(name, expected.getInt("action"), ptr.action.code)
                    assertEquals(name, expected.getInt("normX"), ptr.normX)
                    assertEquals(name, expected.getInt("normY"), ptr.normY)
                    assertEquals(name, expected.getInt("deltaX"), ptr.deltaX)
                    assertEquals(name, expected.getInt("deltaY"), ptr.deltaY)
                    assertEquals(name, expected.getLong("timestampMs"), ptr.timestampMs)
                    assertTrue(name, ptr.encode().contentEquals(decoded.message.body))
                }
                SharedKmMessageType.KM_KEY -> {
                    val key = CastKeyEvent.decode(decoded.message.body)!!
                    assertEquals(name, expected.getString("text"), key.text)
                    assertTrue(name, key.encode()!!.contentEquals(decoded.message.body))
                }
                SharedKmMessageType.KM_NAV -> {
                    val nav = CastNavAction.decode(decoded.message.body)!!
                    assertEquals(name, expected.getInt("action"), nav.action.code)
                    assertTrue(name, nav.encode().contentEquals(decoded.message.body))
                }
            }
        }
    }

    private fun loadFixtureFile(name: String): File {
        var dir: File? = File(System.getProperty("user.dir") ?: ".")
        repeat(8) {
            val candidate = File(dir, "protocol/fixtures/$name")
            if (candidate.exists()) return candidate
            dir = dir?.parentFile
        }
        val alt = File("../../protocol/fixtures/$name")
        assertTrue("fixture $name not found", alt.exists())
        return alt
    }

    private fun hexToBytes(hex: String): ByteArray =
        ByteArray(hex.length / 2) { i ->
            hex.substring(i * 2, i * 2 + 2).toInt(16).toByte()
        }
}
