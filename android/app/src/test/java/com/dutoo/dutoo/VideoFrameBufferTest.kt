package com.dutoo.dutoo

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer

class VideoFrameBufferTest {

    private fun frame(payload: ByteArray): ByteArray =
        ByteBuffer.allocate(8 + payload.size)
            .putInt(0x56494446)
            .putInt(payload.size)
            .put(payload)
            .array()

    @Test
    fun `parses valid frames skips bad magic and invalid sizes and handles empty chunks`() {
        val buffer = VideoFrameBuffer()
        assertTrue(buffer.append(ByteArray(0)).isEmpty())

        val badSize = ByteBuffer.allocate(8).putInt(0x56494446).putInt(0).array()
        val payload = byteArrayOf(1, 2, 3, 4)
        val combined = byteArrayOf(0x00, 0x01, 0x02) + badSize + frame(payload)
        val out = buffer.append(combined)
        assertEquals(1, out.size)
        assertArrayEquals(payload, out[0])

        // Incomplete trailing garbage (> 3 bytes) compacts down to 3-byte tail
        assertTrue(buffer.append(byteArrayOf(9, 8, 7, 6, 5)).isEmpty())
    }

    @Test
    fun `compacts unread tail and grows beyond initial 128KB capacity`() {
        val buffer = VideoFrameBuffer()
        // First push a 100 KB frame + partial 10 KB of next frame so readPos > 0 & unread > 0
        val p1 = ByteArray(100_000) { 0x11 }
        val p2 = ByteArray(40_000) { 0x22 }
        val f2 = frame(p2)
        val firstChunk = frame(p1) + f2.copyOfRange(0, 10_000)
        val firstOut = buffer.append(firstChunk)
        assertEquals(1, firstOut.size)
        assertArrayEquals(p1, firstOut[0])

        // Appending remaining 30 KB triggers compaction path (buf.size - writePos < incoming, fits after compact)
        val secondOut = buffer.append(f2.copyOfRange(10_000, f2.size))
        assertEquals(1, secondOut.size)
        assertArrayEquals(p2, secondOut[0])

        // Appending a 200 KB frame triggers buffer growth beyond 128 KB
        val huge = ByteArray(200_000) { 0x33 }
        val thirdOut = buffer.append(frame(huge))
        assertEquals(1, thirdOut.size)
        assertArrayEquals(huge, thirdOut[0])
    }
}
