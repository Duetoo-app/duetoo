package com.dutoo.dutoo.protocol

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ControlMessageTest {
    @Test
    fun fixtureMessagesRoundTripByteExact() {
        for (row in ControlVectors.rows("messages")) {
            val name = row.getString("name")
            val message = ControlMessage(
                row.getInt("flags"),
                row.getInt("capabilityId"),
                row.getInt("messageType"),
                row.getLong("streamId"),
                row.hex("bodyHex")
            )
            assertEquals(name, ControlMessageDecode.Message(message), ControlMessage.decode(row.hex("hex")))
            if (row.hex("hex")[1].toInt() and 0xF0 == 0) {
                assertArrayEquals(name, row.hex("hex"), message.encode())
            }
        }
    }

    @Test
    fun reservedFlagBitsAreIgnoredOnReceiveAndSentAsZero() {
        val row = ControlVectors.rows("messages")
            .first { it.getString("name") == "reserved-flag-bits-ignored" }
        val decoded = ControlMessage.decode(row.hex("hex")) as ControlMessageDecode.Message
        assertEquals(ControlFlags.FLOW_CONTROLLED, decoded.message.flags)
        assertEquals(0x02, decoded.message.encode()[1].toInt())
    }

    @Test
    fun unknownHeaderVersionIsReported() {
        val hex = ControlVectors.hex(ControlVectors.root.getString("messageUnsupportedRevision"))
        assertEquals(ControlMessageDecode.UnsupportedRevision(2), ControlMessage.decode(hex))
    }

    @Test
    fun shortOrEmptyPlaintextIsMalformed() {
        val rows = ControlVectors.root.getJSONArray("messageMalformed")
        for (i in 0 until rows.length()) {
            assertEquals(
                ControlMessageDecode.Malformed,
                ControlMessage.decode(ControlVectors.hex(rows.getString(i)))
            )
        }
    }

    @Test
    fun bodyLimitIsHeaderPlusBodyWithinSixtyFourKiB() {
        val ok = ControlMessage(0, 0x10, 1, 1, ByteArray(ControlMessage.MAX_BODY))
        assertEquals(ControlRecord.MAX_PLAINTEXT, ok.encode().size)
        assertEquals(ControlMessageDecode.Message(ok), ControlMessage.decode(ok.encode()))
        assertEquals(ControlMessageDecode.Malformed, ControlMessage.decode(ok.encode() + byteArrayOf(0)))
    }

    @Test
    fun streamIdParityFollowsOpener() {
        assertTrue(ControlStreamId.isHostInitiated(2))
        assertTrue(ControlStreamId.isHostInitiated(4))
        assertFalse(ControlStreamId.isHostInitiated(1))
        assertTrue(ControlStreamId.isDeviceInitiated(1))
        assertTrue(ControlStreamId.isDeviceInitiated(3))
        assertFalse(ControlStreamId.isDeviceInitiated(0))
        assertFalse(ControlStreamId.isHostInitiated(0))
    }

    @Test
    fun pingPongTokenBodies() {
        assertArrayEquals(byteArrayOf(0, 0, 0, 42), ControlMessage.ping(42).body)
        assertEquals(CoreMessageType.PONG, ControlMessage.pong(42).messageType)
        assertEquals(ControlCapabilityId.CORE, ControlMessage.pong(42).capabilityId)
        assertEquals(7L, ControlCoreBody.token(ControlMessage.ping(7).body))
        assertNull(ControlCoreBody.token(byteArrayOf(1, 2, 3)))
    }

    @Test
    fun coreMessagesAreMustUnderstand() {
        val messages = listOf(
            ControlMessage.ping(1),
            ControlMessage.pong(1),
            ControlMessage.credit(0, 1),
            ControlMessage.streamReset(1, 1),
            ControlMessage.streamClose(1),
            ControlMessage.error(1, 1, 1, 0, "")
        )
        for (message in messages) {
            assertTrue(message.flags and ControlFlags.MUST_UNDERSTAND != 0)
        }
    }

    @Test
    fun creditBodyBounds() {
        assertEquals(524_288L, ControlCoreBody.credit(ControlMessage.credit(3, 524_288).body))
        assertEquals(0x7FFF_FFFFL, ControlCoreBody.credit(byteArrayOf(0x7F, -1, -1, -1)))
        assertNull(ControlCoreBody.credit(byteArrayOf(0, 0, 0, 0)))
        assertNull(ControlCoreBody.credit(byteArrayOf(0x80.toByte(), 0, 0, 0)))
        assertNull(ControlCoreBody.credit(byteArrayOf(0, 0, 1)))
    }

    @Test
    fun errorBodyRoundTripAndLimits() {
        val error = ControlErrorBody(ControlErrorCode.NOT_PERMITTED, 0x11, 1, "x")
        assertEquals(error, ControlErrorBody.decode(error.encode()))
        val long = ControlErrorBody(1, 1, 1, "a".repeat(90))
        assertEquals(64, ControlErrorBody.decode(long.encode())!!.detail.length)
        assertNull(ControlErrorBody.decode(byteArrayOf(0, 1, 0, 1, 0, 1, 5, 65)))
        assertNull(ControlErrorBody.decode(byteArrayOf(0, 1)))
        assertNull(ControlErrorBody.decode(byteArrayOf(0, 1, 0, 1, 0, 1, 1, -1)))
    }

    @Test
    fun errorMessageCarriesStreamAndBody() {
        val message = ControlMessage.error(ControlErrorCode.STREAM_CLOSED, 0x10, 2, 5, "gone")
        assertEquals(5L, message.streamId)
        assertEquals(CoreMessageType.ERROR, message.messageType)
        assertEquals("gone", ControlErrorBody.decode(message.body)!!.detail)
    }

    @Test
    fun streamResetBody() {
        val message = ControlMessage.streamReset(5, 0x000A)
        assertEquals(0x000A, ControlCoreBody.code(message.body))
        assertNull(ControlCoreBody.code(byteArrayOf(1)))
    }

    @Test
    fun messagesWithEqualContentAreEqualAndHashAlike() {
        val a = ControlMessage(2, 0x10, 1, 5, byteArrayOf(1))
        val b = ControlMessage(2, 0x10, 1, 5, byteArrayOf(1))
        assertEquals(a, b)
        assertEquals(a.hashCode(), b.hashCode())
        assertFalse(a == ControlMessage(2, 0x10, 1, 5, byteArrayOf(2)))
        assertFalse(a == ControlMessage(2, 0x10, 1, 6, byteArrayOf(1)))
        assertFalse(a.equals("not a message"))
    }
}
