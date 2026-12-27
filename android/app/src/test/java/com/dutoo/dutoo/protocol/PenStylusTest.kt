package com.dutoo.dutoo.protocol

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class PenStylusTest {

    @Test
    fun `pen event round trip and malformed rejections`() {
        val event = PenEvent(
            action = PenAction.MOVE,
            toolType = PenToolType.PEN,
            buttons = PenButtonMask.PRIMARY_BARREL,
            normX = 32768,
            normY = 16384,
            pressure = 50000,
            tiltX = -45,
            tiltY = 90,
            timestampMs = 0x01020304L
        )
        val encoded = event.encode()
        assertEquals(PenEvent.WIRE_SIZE, encoded.size)
        assertEquals(event, PenEvent.decode(encoded))
        assertTrue(PenAction.DOWN.isContact)
        assertTrue(PenAction.MOVE.isContact)
        assertFalse(PenAction.UP.isContact)
        assertTrue(PenAction.HOVER_ENTER.isHover)
        assertTrue(PenAction.HOVER_MOVE.isHover)
        assertFalse(PenAction.HOVER_EXIT.isHover)

        assertNull(PenEvent.decode(ByteArray(14)))
        assertNull(PenEvent.decode(ByteArray(16)))
        val badAction = ByteArray(15).also { it[0] = 99 }
        assertNull(PenEvent.decode(badAction))
        val badTool = ByteArray(15).also { it[1] = 2 }
        assertNull(PenEvent.decode(badTool))
        val badTiltX = ByteArray(15).also { it[9] = 91.toByte() }
        assertNull(PenEvent.decode(badTiltX))
        val badTiltY = ByteArray(15).also { it[10] = (-91).toByte() }
        assertNull(PenEvent.decode(badTiltY))
    }

    @Test
    fun `pen config round trip and malformed rejections`() {
        val on = PenConfig(enabled = true, palmRejection = true)
        assertEquals(on, PenConfig.decode(on.encode()))
        val off = PenConfig(enabled = false, palmRejection = false)
        assertEquals(off, PenConfig.decode(off.encode()))
        assertNull(PenConfig.decode(byteArrayOf(1)))
        assertNull(PenConfig.decode(byteArrayOf(2, 0)))
        assertNull(PenConfig.decode(byteArrayOf(0, 2)))
    }

    @Test
    fun `palm rejection gate suppresses finger during hover contact and 250ms cooldown`() {
        val gate = PalmRejectionGate(cooldownMs = 250L)
        assertFalse(gate.shouldSuppressFingerTouch(nowMs = 100L))

        gate.onStylusAction(PenAction.HOVER_ENTER, nowMs = 100L)
        assertTrue(gate.stylusActive)
        assertTrue(gate.shouldSuppressFingerTouch(nowMs = 150L))

        gate.onStylusAction(PenAction.DOWN, nowMs = 200L)
        assertTrue(gate.shouldSuppressFingerTouch(nowMs = 250L))

        gate.onStylusAction(PenAction.UP, nowMs = 300L)
        assertFalse(gate.stylusActive)
        assertTrue(gate.shouldSuppressFingerTouch(nowMs = 300L))
        assertTrue(gate.shouldSuppressFingerTouch(nowMs = 549L))
        assertFalse(gate.shouldSuppressFingerTouch(nowMs = 550L))

        gate.onStylusAction(PenAction.HOVER_MOVE, nowMs = 600L)
        gate.enabled = false
        assertFalse(gate.shouldSuppressFingerTouch(nowMs = 610L))

        gate.enabled = true
        gate.onStylusAction(PenAction.CANCEL, nowMs = 700L)
        assertTrue(gate.shouldSuppressFingerTouch(nowMs = 800L))
        gate.reset()
        assertFalse(gate.shouldSuppressFingerTouch(nowMs = 800L))
    }

    @Test
    fun `pen tilt math converts polar to cartesian and normalizes pressure`() {
        assertEquals(0 to 0, PenTiltMath.polarToCartesian(0f, 0f))
        assertEquals(0 to 0, PenTiltMath.polarToCartesian(Float.NaN, 0f))
        val right = PenTiltMath.polarToCartesian((Math.PI / 4.0).toFloat(), (Math.PI / 2.0).toFloat())
        assertEquals(45 to 0, right)
        val top = PenTiltMath.polarToCartesian((Math.PI / 4.0).toFloat(), 0f)
        assertEquals(0 to -45, top)
        val bottom = PenTiltMath.polarToCartesian((Math.PI / 4.0).toFloat(), Math.PI.toFloat())
        assertEquals(0 to 45, bottom)

        assertEquals(0, PenTiltMath.normalizePressure(Float.NaN))
        assertEquals(0, PenTiltMath.normalizePressure(-0.5f))
        assertEquals(32768, PenTiltMath.normalizePressure(0.5f))
        assertEquals(65535, PenTiltMath.normalizePressure(1.5f))
        assertEquals(0, PenTiltMath.normalizeCoord(Float.NaN))
        assertEquals(65535, PenTiltMath.normalizeCoord(1f))
    }

    @Test
    fun `pen move coalescer throttles 240Hz bursts but passes state button and tool changes`() {
        val coalescer = PenMoveCoalescer(intervalMs = 16L)
        fun sample(
            action: PenAction,
            ts: Long,
            buttons: Int = 0,
            tool: PenToolType = PenToolType.PEN
        ) = PenEvent(action, tool, buttons, 1000, 2000, 30000, 0, 0, ts)

        // Non-move always passes immediately.
        assertTrue(coalescer.shouldSend(sample(PenAction.DOWN, 100L)))
        // 240 Hz burst (every 4 ms): only 104ms, 120ms pass; 108/112/116 throttled.
        assertTrue(coalescer.shouldSend(sample(PenAction.MOVE, 104L)))
        assertFalse(coalescer.shouldSend(sample(PenAction.MOVE, 108L)))
        assertFalse(coalescer.shouldSend(sample(PenAction.MOVE, 112L)))
        // Barrel button press during throttled window passes immediately!
        assertTrue(
            coalescer.shouldSend(
                sample(PenAction.MOVE, 114L, buttons = PenButtonMask.PRIMARY_BARREL)
            )
        )
        assertFalse(
            coalescer.shouldSend(
                sample(PenAction.MOVE, 118L, buttons = PenButtonMask.PRIMARY_BARREL)
            )
        )
        // Tool flip to ERASER during throttled window passes immediately!
        assertTrue(
            coalescer.shouldSend(
                sample(
                    PenAction.HOVER_MOVE,
                    120L,
                    buttons = PenButtonMask.PRIMARY_BARREL,
                    tool = PenToolType.ERASER
                )
            )
        )
        // After 16 ms elapses, next move passes.
        assertTrue(
            coalescer.shouldSend(
                sample(
                    PenAction.HOVER_MOVE,
                    136L,
                    buttons = PenButtonMask.PRIMARY_BARREL,
                    tool = PenToolType.ERASER
                )
            )
        )
        // UP passes immediately and resets window.
        assertTrue(coalescer.shouldSend(sample(PenAction.UP, 140L)))
        coalescer.reset()
        assertTrue(coalescer.shouldSend(sample(PenAction.MOVE, 141L)))
    }

    @Test
    fun `handler lifecycle and config gating`() {
        val configs = mutableListOf<PenConfig>()
        val handler = PenStylusHandler(onConfigChanged = { configs.add(it) })
        val ctx = FakePenContext()
        val sample = PenEvent(
            action = PenAction.DOWN,
            toolType = PenToolType.PEN,
            buttons = 0,
            normX = 1000,
            normY = 2000,
            pressure = 30000,
            tiltX = 5,
            tiltY = -5,
            timestampMs = 100L
        )
        assertFalse(handler.sendPenEvent(sample))

        handler.sessionDidNegotiate(
            NegotiatedCapability(
                id = ControlCapabilityId.PEN_STYLUS,
                revision = 1,
                canSend = true,
                canReceive = true,
                peerParams = byteArrayOf(0x01, 0x01, PenFeatureMask.ALL.toByte())
            ),
            ctx
        )
        assertTrue(handler.sendPenEvent(sample))
        assertEquals(1, ctx.sent.size)

        val disableMsg = ControlMessage(
            flags = 0,
            capabilityId = ControlCapabilityId.PEN_STYLUS,
            messageType = PenStylusMessageType.PEN_CONFIG,
            streamId = 0L,
            body = PenConfig(enabled = false, palmRejection = true).encode()
        )
        assertEquals(ControlHandleOutcome.HANDLED, handler.handle(disableMsg, ctx))
        assertEquals(1, configs.size)
        assertFalse(handler.sendPenEvent(sample))

        val malformed = ControlMessage(
            flags = 0,
            capabilityId = ControlCapabilityId.PEN_STYLUS,
            messageType = PenStylusMessageType.PEN_CONFIG,
            streamId = 0L,
            body = byteArrayOf(9)
        )
        assertEquals(ControlHandleOutcome.HANDLED, handler.handle(malformed, ctx))
        val wrongCap = ControlMessage(
            flags = 0,
            capabilityId = ControlCapabilityId.CORE,
            messageType = PenStylusMessageType.PEN_CONFIG,
            streamId = 0L,
            body = byteArrayOf(1, 1)
        )
        assertEquals(ControlHandleOutcome.UNSUPPORTED_TYPE, handler.handle(wrongCap, ctx))
        val unknownType = ControlMessage(
            flags = 0,
            capabilityId = ControlCapabilityId.PEN_STYLUS,
            messageType = 0x0099,
            streamId = 0L,
            body = ByteArray(0)
        )
        assertEquals(ControlHandleOutcome.UNSUPPORTED_TYPE, handler.handle(unknownType, ctx))

        handler.streamDidReset(2L, 0, ControlStreamOrigin.REMOTE)
        handler.stateDidChange(ControlStateChange.Policy(true), ctx)
        handler.sessionDidClose(ControlCloseReason.UserDisconnect)
        assertNull(handler.negotiated)
        assertTrue(handler.currentConfig.enabled)

        val registry = ControlPolicyRegistry()
        PenStylusHandler.registerPolicy(registry)
        assertTrue(
            registry.allows(
                ControlCapabilityId.PEN_STYLUS,
                ControlPolicyDirection.OUTBOUND,
                ByteArray(4),
                1
            )
        )
    }

    @Test
    fun `shared fixture pen-stylus-v1 decodes and round trips`() {
        val file = locateFixture()
        assertNotNull("protocol/fixtures/pen-stylus-v1.json missing", file)
        val root = JSONObject(file!!.readText())
        val messages = root.getJSONArray("messages")
        assertTrue(messages.length() >= 7)

        for (i in 0 until messages.length()) {
            val row = messages.getJSONObject(i)
            val name = row.getString("name")
            val bytes = decodeHex(row.getString("hex"))
            val decoded = ControlMessage.decode(bytes) as ControlMessageDecode.Message
            val msg = decoded.message
            assertEquals(name, ControlCapabilityId.PEN_STYLUS, msg.capabilityId)
            assertEquals(name, row.getInt("messageType"), msg.messageType)
            val expected = row.getJSONObject("expected")
            when (msg.messageType) {
                PenStylusMessageType.PEN_EVENT -> {
                    val event = PenEvent.decode(msg.body)!!
                    assertEquals(name, expected.getInt("action"), event.action.wire)
                    assertEquals(name, expected.getInt("toolType"), event.toolType.wire)
                    assertEquals(name, expected.getInt("buttons"), event.buttons)
                    assertEquals(name, expected.getInt("normX"), event.normX)
                    assertEquals(name, expected.getInt("normY"), event.normY)
                    assertEquals(name, expected.getInt("pressure"), event.pressure)
                    assertEquals(name, expected.getInt("tiltX"), event.tiltX)
                    assertEquals(name, expected.getInt("tiltY"), event.tiltY)
                    assertEquals(name, expected.getLong("timestampMs"), event.timestampMs)
                    assertTrue(name, msg.body.contentEquals(event.encode()))
                }
                PenStylusMessageType.PEN_CONFIG -> {
                    val cfg = PenConfig.decode(msg.body)!!
                    assertEquals(name, expected.getBoolean("enabled"), cfg.enabled)
                    assertEquals(name, expected.getBoolean("palmRejection"), cfg.palmRejection)
                    assertTrue(name, msg.body.contentEquals(cfg.encode()))
                }
                else -> error("unexpected messageType $name")
            }
        }
    }

    private fun locateFixture(): File? {
        var dir: File? = File(System.getProperty("user.dir") ?: ".")
        repeat(8) {
            val candidate = File(dir, "protocol/fixtures/pen-stylus-v1.json")
            if (candidate.exists()) return candidate
            dir = dir?.parentFile
        }
        return null
    }

    private fun decodeHex(hex: String): ByteArray =
        ByteArray(hex.length / 2) { idx ->
            hex.substring(idx * 2, idx * 2 + 2).toInt(16).toByte()
        }

    private class FakePenContext : ControlHandlerContext {
        override val deviceId: ByteArray = byteArrayOf(1, 2, 3, 4)
        override val permission: Int = 1
        override val channelState: ControlChannelState = ControlChannelState.Off
        override val now: Long = 1000L
        override val linkHealth: ControlLinkHealth = ControlLinkHealth.IDLE
        val sent = mutableListOf<ControlMessage>()

        override fun send(message: ControlMessage): ControlSendResult {
            sent.add(message)
            return ControlSendResult.Queued
        }

        override fun requestStream(): Long = 2L
        override fun closeStream(streamId: Long) = Unit
        override fun resetStream(streamId: Long, code: Int) = Unit
        override fun consumed(streamId: Long, bytes: Long) = Unit
        override fun grantCredit(streamId: Long, bytes: Long) = Unit
    }
}
