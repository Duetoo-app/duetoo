package com.dutoo.dutoo.protocol

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class ReverseCastInputTest {
    @Test
    fun controlStateRoundTripMatchesWireBytes() {
        val state = CastControlState(ReverseCastInputMode.STANDARD, ReverseCastInputReason.FALLBACK)
        val encoded = state.encode()
        assertTrue(encoded.contentEquals(byteArrayOf(0x01, 0x01)))
        assertEquals(state, CastControlState.decode(encoded))
        assertNull(CastControlState.decode(byteArrayOf(0x01)))
        assertNull(CastControlState.decode(byteArrayOf(0x7F, 0x00)))
    }

    @Test
    fun pointerKeyAndNavRoundTrip() {
        val pointer = CastPointerEvent(
            action = ReverseCastPointerAction.SCROLL,
            normX = 32768,
            normY = 16384,
            deltaX = -12,
            deltaY = 45,
            timestampMs = 0x01020304L
        )
        assertEquals(13, pointer.encode().size)
        assertEquals(pointer, CastPointerEvent.decode(pointer.encode()))
        assertNull(CastPointerEvent.decode(ByteArray(12)))

        val key = CastKeyEvent(
            action = ReverseCastKeyAction.TEXT,
            logicalKey = ReverseCastLogicalKey.NONE,
            modifiers = 0,
            text = "مرحبا Duetoo"
        )
        val encodedKey = key.encode()
        assertNotNull(encodedKey)
        assertEquals(key, CastKeyEvent.decode(encodedKey!!))

        val nav = CastNavAction(ReverseCastNavActionType.BACK)
        assertTrue(nav.encode().contentEquals(byteArrayOf(0x01)))
        assertEquals(nav, CastNavAction.decode(nav.encode()))
        assertNull(CastNavAction.decode(byteArrayOf(0x00)))
    }

    @Test
    fun routerSelectsEnhancedThenFallsBackToStandardAndGatesOnCastLive() {
        val router = ReverseCastInputRouter()
        // Cast not live -> OFF regardless of permissions.
        assertEquals(
            CastControlState(ReverseCastInputMode.OFF, ReverseCastInputReason.CAST_INACTIVE),
            router.update(
                castLive = false,
                userEnabled = true,
                accessibilityConnected = true,
                enhancedOptIn = true,
                enhancedAvailable = true
            )
        )
        // Cast live + enhanced available + opt-in -> ENHANCED.
        assertEquals(
            CastControlState(ReverseCastInputMode.ENHANCED, ReverseCastInputReason.USER),
            router.update(
                castLive = true,
                userEnabled = true,
                accessibilityConnected = true,
                enhancedOptIn = true,
                enhancedAvailable = true
            )
        )
        // Developer mode / ADB drops -> automatic FALLBACK to STANDARD.
        assertEquals(
            CastControlState(ReverseCastInputMode.STANDARD, ReverseCastInputReason.FALLBACK),
            router.update(
                castLive = true,
                userEnabled = true,
                accessibilityConnected = true,
                enhancedOptIn = true,
                enhancedAvailable = false
            )
        )
        // Accessibility off -> NEEDS_PERMISSION.
        assertEquals(
            CastControlState(ReverseCastInputMode.NEEDS_PERMISSION, ReverseCastInputReason.USER),
            router.update(
                castLive = true,
                userEnabled = true,
                accessibilityConnected = false,
                enhancedOptIn = false,
                enhancedAvailable = false
            )
        )
    }

    @Test
    fun handlerDispatchesOnlyWhenRouterActive() {
        val receivedPointers = ArrayList<CastPointerEvent>()
        val receivedKeys = ArrayList<CastKeyEvent>()
        val receivedNavs = ArrayList<CastNavAction>()
        val injector = object : ReverseCastInputInjector {
            override fun onPointer(event: CastPointerEvent) {
                receivedPointers.add(event)
            }

            override fun onKey(event: CastKeyEvent) {
                receivedKeys.add(event)
            }

            override fun onNav(action: CastNavAction) {
                receivedNavs.add(action)
            }

            override fun onCancelAll() = Unit
        }
        val handler = ReverseCastInputHandler(injector)
        val ctx = RecordingControlContext()
        handler.sessionDidNegotiate(
            NegotiatedCapability(
                ControlCapabilityId.REVERSE_CAST_INPUT,
                1,
                canSend = true,
                canReceive = true,
                peerParams = ByteArray(0)
            ),
            ctx
        )

        val ptrMsg = ControlMessage(
            0,
            ControlCapabilityId.REVERSE_CAST_INPUT,
            ReverseCastInputMessageType.POINTER_EVENT,
            0L,
            CastPointerEvent(ReverseCastPointerAction.DOWN, 1000, 2000, 0, 0, 1L).encode()
        )
        // Cast not live -> ignored.
        handler.handle(ptrMsg, ctx)
        assertTrue(receivedPointers.isEmpty())

        // Enable cast + standard control -> sends CONTROL_STATE(STANDARD) and accepts input.
        handler.updateState(
            castLive = true,
            userEnabled = true,
            accessibilityConnected = true,
            enhancedOptIn = false,
            enhancedAvailable = false
        )
        assertEquals(ReverseCastInputMode.STANDARD, handler.currentState.mode)
        assertTrue(ctx.sent.any { it.messageType == ReverseCastInputMessageType.CONTROL_STATE })

        handler.handle(ptrMsg, ctx)
        handler.handle(
            ControlMessage(
                0,
                ControlCapabilityId.REVERSE_CAST_INPUT,
                ReverseCastInputMessageType.NAV_ACTION,
                0L,
                CastNavAction(ReverseCastNavActionType.BACK).encode()
            ),
            ctx
        )
        handler.handle(
            ControlMessage(
                0,
                ControlCapabilityId.REVERSE_CAST_INPUT,
                ReverseCastInputMessageType.KEY_EVENT,
                0L,
                CastKeyEvent(ReverseCastKeyAction.TEXT, ReverseCastLogicalKey.NONE, 0, "ok").encode()!!
            ),
            ctx
        )
        assertEquals(1, receivedPointers.size)
        assertEquals(1, receivedNavs.size)
        assertEquals(1, receivedKeys.size)
    }

    @Test
    fun handlerLifecycleCancelAndPolicy() {
        var cancelled = 0
        val injector = object : ReverseCastInputInjector {
            override fun onPointer(event: CastPointerEvent) = Unit
            override fun onKey(event: CastKeyEvent) = Unit
            override fun onNav(action: CastNavAction) = Unit
            override fun onCancelAll() {
                cancelled++
            }
        }
        val handler = ReverseCastInputHandler(injector)
        val ctx = RecordingControlContext()
        handler.sessionDidNegotiate(
            NegotiatedCapability(
                ControlCapabilityId.REVERSE_CAST_INPUT,
                1,
                canSend = true,
                canReceive = true,
                peerParams = ByteArray(0)
            ),
            ctx
        )
        handler.updateState(
            castLive = true,
            userEnabled = true,
            accessibilityConnected = true,
            enhancedOptIn = false,
            enhancedAvailable = false
        )
        handler.handle(
            ControlMessage(
                0,
                ControlCapabilityId.REVERSE_CAST_INPUT,
                ReverseCastInputMessageType.POINTER_EVENT,
                0L,
                CastPointerEvent(ReverseCastPointerAction.CANCEL, 0, 0, 0, 0, 2L).encode()
            ),
            ctx
        )
        assertEquals(
            ControlHandleOutcome.UNSUPPORTED_TYPE,
            handler.handle(ControlMessage(0, ControlCapabilityId.REVERSE_CAST_INPUT, 0x99, 0L, ByteArray(0)), ctx)
        )
        assertEquals(
            ControlHandleOutcome.UNSUPPORTED_TYPE,
            handler.handle(ControlMessage(0, 0x9999, 1, 0L, ByteArray(0)), ctx)
        )
        handler.streamDidReset(2L, 0, ControlStreamOrigin.LOCAL)
        handler.stateDidChange(ControlStateChange.Policy(true), ctx)
        val registry = ControlPolicyRegistry()
        ReverseCastInputHandler.registerPolicy(registry)
        assertTrue(
            registry.allows(
                ControlCapabilityId.REVERSE_CAST_INPUT,
                ControlPolicyDirection.INBOUND,
                ByteArray(16),
                DevicePermission.VIEW_ONLY
            )
        )
        assertEquals(
            ReverseCastInputMode.OFF,
            handler.updateState(
                castLive = true,
                userEnabled = false,
                accessibilityConnected = true,
                enhancedOptIn = false,
                enhancedAvailable = false
            ).mode
        )
        handler.sessionDidClose(ControlCloseReason.UserDisconnect)
        assertEquals(ReverseCastInputMode.OFF, handler.currentState.mode)
        assertTrue(cancelled >= 2)
    }

    @Test
    fun messageEdgeCasesAndInvalidInputsReturnNull() {
        assertNull(CastKeyEvent(ReverseCastKeyAction.TEXT, ReverseCastLogicalKey.NONE, 0, "a".repeat(1025)).encode())
        assertNull(CastKeyEvent.decode(ByteArray(2)))
        assertNull(CastKeyEvent.decode(byteArrayOf(0x7F, 0, 0, 0, 0, 0)))
        assertNull(CastKeyEvent.decode(byteArrayOf(2, 0x7F, 0x7F, 0, 0, 0)))
        assertNull(CastKeyEvent.decode(byteArrayOf(2, 0, 0, 0, 0, 10)))
        assertNull(CastPointerEvent.decode(byteArrayOf(0x7F) + ByteArray(12)))
        assertNull(CastNavAction.decode(ByteArray(0)))
        assertNull(CastControlState.decode(byteArrayOf(0x01, 0x7F)))
        ReverseCastInputMode.values().forEach { assertEquals(it, ReverseCastInputMode.fromCode(it.code)) }
        ReverseCastInputReason.values().forEach { assertEquals(it, ReverseCastInputReason.fromCode(it.code)) }
        ReverseCastPointerAction.values().forEach { assertEquals(it, ReverseCastPointerAction.fromCode(it.code)) }
        ReverseCastKeyAction.values().forEach { assertEquals(it, ReverseCastKeyAction.fromCode(it.code)) }
        ReverseCastLogicalKey.values().forEach { assertEquals(it, ReverseCastLogicalKey.fromCode(it.code)) }
        ReverseCastNavActionType.values().forEach { assertEquals(it, ReverseCastNavActionType.fromCode(it.code)) }
    }

    @Test
    fun handlerAdvertisesTlvParamsIgnoresMalformedAndNotifiesHost() {
        val observedHosts = ArrayList<ByteArray?>()
        var injectedCount = 0
        val injector = object : ReverseCastInputInjector {
            override fun onPointer(event: CastPointerEvent) {
                injectedCount++
            }
            override fun onKey(event: CastKeyEvent) {
                injectedCount++
            }
            override fun onNav(action: CastNavAction) {
                injectedCount++
            }
            override fun onCancelAll() = Unit
        }
        val handler = ReverseCastInputHandler(injector) { observedHosts.add(it) }
        assertTrue(handler.descriptor.params.contentEquals(byteArrayOf(0x01, 0x01, 0x01, 0x02, 0x01, 0x00)))
        val ctx = RecordingControlContext()
        handler.sessionDidNegotiate(
            NegotiatedCapability(
                ControlCapabilityId.REVERSE_CAST_INPUT,
                1,
                canSend = true,
                canReceive = true,
                peerParams = ByteArray(0)
            ),
            ctx
        )
        assertEquals(1, observedHosts.size)
        assertNotNull(observedHosts[0])
        handler.updateState(
            castLive = true,
            userEnabled = true,
            accessibilityConnected = true,
            enhancedOptIn = false,
            enhancedAvailable = false
        )
        assertEquals(
            ControlHandleOutcome.HANDLED,
            handler.handle(
                ControlMessage(
                    flags = 0,
                    capabilityId = ControlCapabilityId.REVERSE_CAST_INPUT,
                    messageType = ReverseCastInputMessageType.POINTER_EVENT,
                    streamId = 0L,
                    body = ByteArray(2)
                ),
                ctx
            )
        )
        assertEquals(
            ControlHandleOutcome.HANDLED,
            handler.handle(
                ControlMessage(
                    flags = 0,
                    capabilityId = ControlCapabilityId.REVERSE_CAST_INPUT,
                    messageType = ReverseCastInputMessageType.KEY_EVENT,
                    streamId = 0L,
                    body = ByteArray(2)
                ),
                ctx
            )
        )
        assertEquals(
            ControlHandleOutcome.HANDLED,
            handler.handle(
                ControlMessage(
                    flags = 0,
                    capabilityId = ControlCapabilityId.REVERSE_CAST_INPUT,
                    messageType = ReverseCastInputMessageType.NAV_ACTION,
                    streamId = 0L,
                    body = ByteArray(0)
                ),
                ctx
            )
        )
        assertEquals(0, injectedCount)
        handler.sessionDidClose(ControlCloseReason.UserDisconnect)
        assertNull(observedHosts.last())
    }

    @Test
    fun consentStoreDefaultsViewOnlyAndClearsOnForget() {
        val store = InMemoryReverseCastInputConsentStore()
        val hostA = byteArrayOf(0x01, 0x02, 0x03)
        val hostB = byteArrayOf(0x04, 0x05, 0x06)
        assertNull(store.decision(hostA))
        assertFalse(store.isAllowed(hostA))
        store.setAllowed(hostA, true)
        assertTrue(store.isAllowed(hostA))
        assertFalse(store.isAllowed(hostB))
        store.setAllowed(hostA, false)
        assertEquals(false, store.decision(hostA))
        assertFalse(store.isAllowed(hostA))
        store.clear(hostA)
        assertNull(store.decision(hostA))
    }

    @Test
    fun sharedFixtureMessagesDecodeAndRoundTrip() {
        val fixture = loadFixtureFile("reverse-cast-input-v1.json")
        val root = JSONObject(fixture.readText())
        val messages = root.getJSONArray("messages")
        assertTrue(messages.length() >= 8)
        for (i in 0 until messages.length()) {
            val row = messages.getJSONObject(i)
            val name = row.getString("name")
            val frameBytes = hexToBytes(row.getString("hex"))
            val decoded = ControlMessage.decode(frameBytes) as ControlMessageDecode.Message
            assertEquals(name, ControlCapabilityId.REVERSE_CAST_INPUT, decoded.message.capabilityId)
            assertEquals(name, row.getInt("messageType"), decoded.message.messageType)
            val expected = row.getJSONObject("expected")
            when (decoded.message.messageType) {
                ReverseCastInputMessageType.CONTROL_STATE -> {
                    val state = CastControlState.decode(decoded.message.body)!!
                    assertEquals(name, expected.getInt("mode"), state.mode.code)
                    assertEquals(name, expected.getInt("reason"), state.reason.code)
                    assertTrue(name, state.encode().contentEquals(decoded.message.body))
                }
                ReverseCastInputMessageType.POINTER_EVENT -> {
                    val ptr = CastPointerEvent.decode(decoded.message.body)!!
                    assertEquals(name, expected.getInt("action"), ptr.action.code)
                    assertEquals(name, expected.getInt("normX"), ptr.normX)
                    assertEquals(name, expected.getInt("normY"), ptr.normY)
                    assertEquals(name, expected.getInt("deltaX"), ptr.deltaX)
                    assertEquals(name, expected.getInt("deltaY"), ptr.deltaY)
                    assertEquals(name, expected.getLong("timestampMs"), ptr.timestampMs)
                    assertTrue(name, ptr.encode().contentEquals(decoded.message.body))
                }
                ReverseCastInputMessageType.KEY_EVENT -> {
                    val key = CastKeyEvent.decode(decoded.message.body)!!
                    assertEquals(name, expected.getInt("action"), key.action.code)
                    assertEquals(name, expected.getInt("logicalKey"), key.logicalKey.code)
                    assertEquals(name, expected.getInt("modifiers"), key.modifiers)
                    assertEquals(name, expected.getString("text"), key.text)
                    assertTrue(name, key.encode()!!.contentEquals(decoded.message.body))
                }
                ReverseCastInputMessageType.NAV_ACTION -> {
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
