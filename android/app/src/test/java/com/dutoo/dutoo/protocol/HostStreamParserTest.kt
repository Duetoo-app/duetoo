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

    @Test
    fun parsesHackConfigAndIgnoresUnknownMagic() {
        val parser = HostStreamParser()
        val hack = byteArrayOf(
            0x48, 0x41, 0x43, 0x4B,
            0x00, 0x01,
            0x05, 0x00.toByte(),
            0x02, 0xD0.toByte(),
            0x64,
            0x1F,
            0x3C
        )
        val ok = parser.append(hack)
        val config = ok.handshake as HandshakeReply.Config
        assertEquals(1280, config.widthPx)
        assertEquals(720, config.heightPx)

        val junk = parser.append(byteArrayOf(0x00, 0x01, 0x02, 0x03))
        assertTrue(junk.controlFrames.isEmpty())
        assertTrue(junk.videoFrames.isEmpty())
    }

    @Test
    fun videoThenControlInOneChunkPreservesWireOrder() {
        val fixture = ReadyClientFixture()
        val chunk = fixture.vidf(byteArrayOf(1, 2, 3)) +
            fixture.sealedDaut(AuthFrames.Type.PERMISSION_UPDATE, byteArrayOf(1))

        val events = HostStreamParser().append(chunk).events

        assertEquals(2, events.size)
        assertTrue(events[0] is HostStreamParser.Event.Video)
        assertTrue(events[1] is HostStreamParser.Event.Control)
    }

    @Test
    fun controlVideoControlHackKeepWireOrder() {
        val fixture = ReadyClientFixture()
        val hack = byteArrayOf(
            0x48, 0x41, 0x43, 0x4B, 0x00, 0x03,
            0x05, 0x00, 0x02, 0xD0.toByte(), 0x64, 0x1F, 0x3C
        )
        val chunk = fixture.sealedDaut(AuthFrames.Type.DISPLAY_MODE, byteArrayOf(1)) +
            hack +
            fixture.vidf(byteArrayOf(5)) +
            fixture.sealedDaut(AuthFrames.Type.PERMISSION_UPDATE, byteArrayOf(0))

        val kinds = HostStreamParser().append(chunk).events.map { it::class.simpleName }

        assertEquals(listOf("Control", "Handshake", "Video", "Control"), kinds)
    }

    @Test
    fun orderSurvivesChunkSplitsInsideAFrame() {
        val fixture = ReadyClientFixture()
        val chunk = fixture.vidf(byteArrayOf(1, 2, 3)) +
            fixture.sealedDaut(AuthFrames.Type.PERMISSION_UPDATE, byteArrayOf(1))
        val parser = HostStreamParser()

        val events = parser.append(chunk.copyOfRange(0, 20)).events +
            parser.append(chunk.copyOfRange(20, chunk.size)).events

        assertEquals(
            listOf("Video", "Control"),
            events.map { it::class.simpleName }
        )
    }

    @Test
    fun videoCtrlAndDautKeepWireOrderInOneChunk() {
        val parser = HostStreamParser()
        val video = ByteBuffer.allocate(8 + 4).order(ByteOrder.BIG_ENDIAN)
            .putInt(0x56494446).putInt(4).put(byteArrayOf(1, 2, 3, 4)).array()
        val ctrl = ControlRecord.encode(ByteArray(TransportCrypto.NONCE_SIZE) { 1 }, ByteArray(30) { 2 })
        val daut = AuthFrames.encode(AuthFrames.Frame(AuthFrames.Type.PERMISSION_UPDATE, byteArrayOf(1)))
        val events = parser.append(video + ctrl + daut).events
        assertEquals(3, events.size)
        assertTrue(events[0] is HostStreamParser.Event.Video)
        val record = events[1] as HostStreamParser.Event.Ctrl
        assertEquals(TransportCrypto.NONCE_SIZE, record.nonce.size)
        assertEquals(30, record.ciphertextAndTag.size)
        assertTrue(events[2] is HostStreamParser.Event.Control)
    }

    @Test
    fun ctrlSplitAcrossChunksAndOutOfRangeLengthIsSkipped() {
        val parser = HostStreamParser()
        val ctrl = ControlRecord.encode(ByteArray(TransportCrypto.NONCE_SIZE), ByteArray(30))
        assertTrue(parser.append(ctrl.copyOfRange(0, 20)).events.isEmpty())
        assertEquals(1, parser.append(ctrl.copyOfRange(20, ctrl.size)).events.size)
        val oversized = ByteBuffer.allocate(8).order(ByteOrder.BIG_ENDIAN)
            .putInt(ControlRecord.MAGIC).putInt(ControlRecord.MAX_BLOB + 1).array()
        assertTrue(parser.append(oversized).events.none { it is HostStreamParser.Event.Ctrl })
    }
}
