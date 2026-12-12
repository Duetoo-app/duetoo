package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.HandshakeReply
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder

class HostStreamParserTest {
    @Test
    fun demuxInterleavedVidfAndDaut() {
        val parser = HostStreamParser()
        val daut = AuthFrames.encode(
            AuthFrames.Frame(AuthFrames.Type.PERMISSION_UPDATE, byteArrayOf(1))
        )
        val videoPayload = byteArrayOf(1, 2, 3, 4)
        val vidf = ByteBuffer.allocate(8 + videoPayload.size).order(ByteOrder.BIG_ENDIAN)
            .putInt(0x56494446)
            .putInt(videoPayload.size)
            .put(videoPayload)
            .array()
        val combined = daut + vidf
        // Split mid-stream
        val mid = combined.size / 2
        val first = parser.append(combined.copyOfRange(0, mid))
        val second = parser.append(combined.copyOfRange(mid, combined.size))
        val controls = first.controlFrames + second.controlFrames
        val videos = first.videoFrames + second.videoFrames
        assertEquals(1, controls.size)
        assertEquals(AuthFrames.Type.PERMISSION_UPDATE, controls[0].type)
        assertEquals(1, videos.size)
        assertTrue(videos[0].contentEquals(videoPayload))
    }

    @Test
    fun parsesHerr() {
        val parser = HostStreamParser()
        val herr = ByteBuffer.allocate(8).order(ByteOrder.BIG_ENDIAN)
            .putInt(0x48455252)
            .putShort(2)
            .putShort(3)
            .array()
        val result = parser.append(herr)
        val err = result.handshake as HandshakeReply.Error
        assertEquals(3, err.code)
    }
}
