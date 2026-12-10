package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class StreamFramingTest {
    @Test
    fun badMagicResyncsOntoTheNextFrame() {
        val payload = byteArrayOf(9, 8, 7)
        val buffer = VideoFrameBuffer()
        val frames = buffer.append(byteArrayOf(0x11, 0x22) + vidf(payload))
        assertEquals(1, frames.size)
        assertArrayEquals(payload, frames[0])
    }

    @Test
    fun frameSplitAcrossReadsStillAssembles() {
        val payload = byteArrayOf(1, 2, 3, 4, 5)
        val packet = vidf(payload)
        val buffer = VideoFrameBuffer()
        assertEquals(0, buffer.append(packet.copyOfRange(0, 3)).size)
        val frames = buffer.append(packet.copyOfRange(3, packet.size))
        assertEquals(1, frames.size)
        assertArrayEquals(payload, frames[0])
    }

    @Test
    fun twoFramesInOneRead() {
        val buffer = VideoFrameBuffer()
        val frames = buffer.append(vidf(byteArrayOf(1)) + vidf(byteArrayOf(2, 3)))
        assertEquals(2, frames.size)
        assertEquals(1, frames[0].size)
        assertEquals(2, frames[1][0].toInt())
    }

    @Test
    fun pillarboxIgnoresTheSideBars() {
        val fit = VideoLayout.fit(2000, 1000, 1600, 1000)
        assertEquals(200, fit.left)
        assertEquals(0, fit.top)
        assertEquals(1600, fit.width)
        assertEquals(1000, fit.height)
        assertNull(VideoLayout.normalized(50f, 10f, fit))
        val center = VideoLayout.normalized(1000f, 500f, fit)
        assertEquals(0.5f, center!!.first, 0.02f)
        assertEquals(0.5f, center.second, 0.02f)
    }

    @Test
    fun letterboxIgnoresTheTopAndBottomBars() {
        val fit = VideoLayout.fit(1000, 1000, 1600, 1000)
        assertEquals(0, fit.left)
        assertTrue(fit.top > 0)
        assertNull(VideoLayout.normalized(10f, 1f, fit))
        val mapped = VideoLayout.normalized(0f, fit.top.toFloat(), fit)
        assertEquals(0f, mapped!!.first, 0.001f)
        assertEquals(0f, mapped.second, 0.001f)
    }

    private fun vidf(payload: ByteArray): ByteArray {
        val size = payload.size
        return byteArrayOf(
            0x56, 0x49, 0x44, 0x46,
            ((size shr 24) and 0xFF).toByte(),
            ((size shr 16) and 0xFF).toByte(),
            ((size shr 8) and 0xFF).toByte(),
            (size and 0xFF).toByte()
        ) + payload
    }

    private fun assertArrayEquals(expected: ByteArray, actual: ByteArray) {
        org.junit.Assert.assertArrayEquals(expected, actual)
    }

    private fun assertTrue(value: Boolean) {
        org.junit.Assert.assertTrue(value)
    }
}

private operator fun ByteArray.plus(other: ByteArray): ByteArray {
    val out = ByteArray(size + other.size)
    System.arraycopy(this, 0, out, 0, size)
    System.arraycopy(other, 0, out, size, other.size)
    return out
}
