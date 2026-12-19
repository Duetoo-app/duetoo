package com.dutoo.dutoo.protocol

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-24-01: round trip of all 10 reverse-cast messages. */
class ReverseCastMessagesTest {
    @Test
    fun requestRoundTrip() {
        val body = CastRequest(
            codecMask = 0x03,
            screenWidth = 1080,
            screenHeight = 2400,
            densityDpi = 480,
            sdkInt = 31,
            flags = 1
        )
        val message = ReverseCastMessages.request(1, body)
        assertEquals(
            ControlFlags.MUST_UNDERSTAND or ControlFlags.REALTIME,
            message.flags
        )
        assertEquals(0x0030, message.capabilityId)
        assertEquals(1, message.messageType)
        assertEquals(body, CastRequest.decode(message.body))
        assertEquals(9, body.encode().size)
    }

    @Test
    fun acceptRoundTrip() {
        val body = CastAccept(
            codec = ReverseCastCodec.AVC,
            maxPixels = 2_073_600,
            fps = 30,
            targetBps = 6_000_000,
            idrIntervalMs = 2000
        )
        val message = ReverseCastMessages.accept(1, body)
        assertEquals(ControlFlags.REALTIME, message.flags)
        assertEquals(body, CastAccept.decode(message.body))
        assertEquals(13, body.encode().size)
    }

    @Test
    fun declineAndStopCarryEndStreamAndReason() {
        val decline = ReverseCastMessages.decline(
            1,
            ReverseCastReason.DECLINED_BY_USER
        )
        assertEquals(
            ControlFlags.REALTIME or ControlFlags.END_STREAM,
            decline.flags
        )
        assertEquals(
            ReverseCastReason.DECLINED_BY_USER,
            ReverseCastMessages.decodeReason(decline.body)
        )
        val stop = ReverseCastMessages.stop(
            1,
            ReverseCastReason.USER_STOPPED
        )
        assertEquals(
            ControlFlags.MUST_UNDERSTAND or ControlFlags.REALTIME or
                ControlFlags.END_STREAM,
            stop.flags
        )
        assertEquals(
            ReverseCastReason.USER_STOPPED,
            ReverseCastMessages.decodeReason(stop.body)
        )
    }

    @Test
    fun configRejectsBadRotation() {
        val bytes = CastConfig(
            configSeq = 1,
            codec = ReverseCastCodec.AVC,
            width = 960,
            height = 2144,
            fps = 30,
            rotation = 90
        ).encode()
        bytes[8] = 0
        bytes[9] = 45
        assertNull(CastConfig.decode(bytes))
    }

    @Test
    fun configRoundTrip() {
        val body = CastConfig(
            configSeq = 2,
            codec = ReverseCastCodec.HEVC,
            width = 1664,
            height = 1000,
            fps = 30,
            rotation = 270,
            contentFlags = 1
        )
        val message = ReverseCastMessages.config(3, body)
        assertEquals(ControlFlags.REALTIME, message.flags)
        assertEquals(body, CastConfig.decode(message.body))
        assertTrue(body.isSingleApp)
    }

    @Test
    fun frameFragmentSizeBounds() {
        val header = CastFrameHeader(
            configSeq = 1,
            frameSeq = 0,
            ptsMs = 10,
            frameFlags = CastFrameFlags.KEY or CastFrameFlags.LAST,
            fragIndex = 0
        )
        val ok = ByteArray(16_384)
        assertNotNull(
            ReverseCastMessages.frame(1, header, ok)
        )
        val decoded = CastFrameHeader.decode(header.encode() + ok)
        assertEquals(header, decoded?.first)
        assertEquals(16_384, decoded?.second?.size)

        val tooBig = ByteArray(16_385)
        assertNull(ReverseCastMessages.frame(1, header, tooBig))
        assertNull(CastFrameHeader.decode(header.encode() + tooBig))
    }

    @Test
    fun frameFlagsReservedBitsIgnoredOnRead() {
        val body = CastFrameHeader(
            configSeq = 1,
            frameSeq = 4,
            ptsMs = 40,
            frameFlags = CastFrameFlags.KEY or CastFrameFlags.LAST,
            fragIndex = 0
        ).encode() + byteArrayOf(0xAA.toByte())
        body[10] = 0xF3.toByte()
        val decoded = CastFrameHeader.decode(body)
        assertEquals(
            CastFrameFlags.KEY or CastFrameFlags.LAST,
            decoded?.first?.frameFlags
        )
        assertArrayEquals(byteArrayOf(0xAA.toByte()), decoded?.second)
    }

    @Test
    fun keyframeRequestStateSuspendStats() {
        val kf = ReverseCastMessages.keyframeRequest(
            1,
            3,
            ReverseCastKeyframeReason.DECODE_ERROR
        )
        assertEquals(
            ReverseCastKeyframeReason.DECODE_ERROR,
            ReverseCastMessages.decodeKeyframeRequest(kf.body)?.second
        )
        val state = ReverseCastMessages.state(
            1,
            ReverseCastLiveState.PAUSED_BY_USER
        )
        assertEquals(
            ReverseCastLiveState.PAUSED_BY_USER,
            ReverseCastMessages.decodeState(state.body)
        )
        val suspend = ReverseCastMessages.localVideoSuspend(1, true)
        assertEquals(true, ReverseCastMessages.decodeSuspend(suspend.body))
        val stats = CastStats(
            framesPresented = 10,
            framesDropped = 1,
            decodeBacklogMs = 40,
            lastFrameSeq = 99
        )
        val message = ReverseCastMessages.stats(1, stats)
        assertEquals(0, message.flags)
        assertEquals(stats, CastStats.decode(message.body))
    }

    @Test
    fun truncatedBodiesRejected() {
        assertNull(CastRequest.decode(byteArrayOf(1, 2, 3)))
        assertNull(CastAccept.decode(ByteArray(12)))
        assertNull(CastConfig.decode(ByteArray(10)))
        assertNull(CastStats.decode(ByteArray(9)))
        assertNull(ReverseCastMessages.decodeReason(byteArrayOf(1)))
        assertNull(
            CastAccept.decode(
                byteArrayOf(0) + ByteArray(12)
            )
        )
    }

    @Test
    fun unknownReasonCodesStillRoundTripAsUInt16() {
        val message = ReverseCastMessages.stop(1, 0x01FF)
        assertEquals(0x01FF, ReverseCastMessages.decodeReason(message.body))
        assertFalse(ReverseCastReason.KNOWN.contains(0x01FF))
    }
}
