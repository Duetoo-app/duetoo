package com.dutoo.dutoo

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class HandshakeTest {
    @Test
    fun helloMatchesTheMacFixture() {
        val hello = HelloMessage(
            version = 1,
            widthPx = 2560,
            heightPx = 1600,
            densityDpi = 280,
            profiles = listOf(
                AvcProfile(100, 40),
                AvcProfile(77, 31)
            )
        )
        val bytes = Handshake.encodeHello(hello)
        assertArrayEquals(
            byteArrayOf(
                0x48, 0x45, 0x4C, 0x4F,
                0x00, 0x01,
                0x0A, 0x00,
                0x06, 0x40,
                0x01, 0x18,
                0x02,
                0x64, 0x28,
                0x4D, 0x1F
            ),
            bytes
        )
    }

    @Test
    fun ackCarriesChosenSizeProfileAndFps() {
        val ack = byteArrayOf(
            0x48, 0x41, 0x43, 0x4B,
            0x00, 0x01,
            0x0A, 0x00,
            0x06, 0x40,
            0x64,
            0x28,
            0x3C
        )
        val config = Handshake.decodeReply(ack) as HandshakeReply.Config
        assertEquals(2560, config.widthPx)
        assertEquals(1600, config.heightPx)
        assertEquals(100, config.profile)
        assertEquals(40, config.level)
        assertEquals(60, config.fps)
    }

    @Test
    fun unsupportedVersionIsAnError() {
        val error = byteArrayOf(
            0x48, 0x45, 0x52, 0x52,
            0x00, 0x01,
            0x00, 0x01
        )
        val reply = Handshake.decodeReply(error) as HandshakeReply.Error
        assertEquals(1, reply.code)
    }

    @Test
    fun androidProfileConstantsMapToProfileIdc() {
        assertEquals(66, AvcProfileMap.profileIdc(0x01))
        assertEquals(66, AvcProfileMap.profileIdc(0x10000))
        assertEquals(77, AvcProfileMap.profileIdc(0x02))
        assertEquals(100, AvcProfileMap.profileIdc(0x08))
        assertEquals(100, AvcProfileMap.profileIdc(0x80000))
        assertNull(AvcProfileMap.profileIdc(0x04))
        assertEquals(10, AvcProfileMap.levelIdc(0x01))
        assertEquals(11, AvcProfileMap.levelIdc(0x02))
        assertEquals(11, AvcProfileMap.levelIdc(0x04))
        assertEquals(12, AvcProfileMap.levelIdc(0x08))
        assertEquals(13, AvcProfileMap.levelIdc(0x10))
        assertEquals(20, AvcProfileMap.levelIdc(0x20))
        assertEquals(21, AvcProfileMap.levelIdc(0x40))
        assertEquals(22, AvcProfileMap.levelIdc(0x80))
        assertEquals(30, AvcProfileMap.levelIdc(0x100))
        assertEquals(31, AvcProfileMap.levelIdc(0x200))
        assertEquals(32, AvcProfileMap.levelIdc(0x400))
        assertEquals(40, AvcProfileMap.levelIdc(0x800))
        assertEquals(41, AvcProfileMap.levelIdc(0x1000))
        assertEquals(42, AvcProfileMap.levelIdc(0x2000))
        assertEquals(50, AvcProfileMap.levelIdc(0x4000))
        assertEquals(51, AvcProfileMap.levelIdc(0x8000))
        assertEquals(52, AvcProfileMap.levelIdc(0x10000))
        assertEquals(40, AvcProfileMap.levelIdc(0x9999))
    }

    @Test
    fun lowLatencyOnlyWhenTheDecoderSupportsIt() {
        assertTrue(DecoderTuning.lowLatency(30, featureSupported = true))
        assertTrue(!DecoderTuning.lowLatency(30, featureSupported = false))
        assertTrue(!DecoderTuning.lowLatency(29, featureSupported = true))
    }
}
