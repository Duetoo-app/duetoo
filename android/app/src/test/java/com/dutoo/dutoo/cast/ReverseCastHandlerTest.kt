package com.dutoo.dutoo.cast

import com.dutoo.dutoo.castapp.ReverseCastHandler
import com.dutoo.dutoo.protocol.CastAccept
import com.dutoo.dutoo.protocol.CastConfig
import com.dutoo.dutoo.protocol.CastFrameHeader
import com.dutoo.dutoo.protocol.CastRequest
import com.dutoo.dutoo.protocol.CastStats
import com.dutoo.dutoo.protocol.ControlChannelState
import com.dutoo.dutoo.protocol.ControlCloseReason
import com.dutoo.dutoo.protocol.ControlHandleOutcome
import com.dutoo.dutoo.protocol.ControlHandlerContext
import com.dutoo.dutoo.protocol.ControlLinkHealth
import com.dutoo.dutoo.protocol.ControlMessage
import com.dutoo.dutoo.protocol.ControlSendResult
import com.dutoo.dutoo.protocol.NegotiatedCapability
import com.dutoo.dutoo.protocol.ReverseCastCapability
import com.dutoo.dutoo.protocol.ReverseCastCodec
import com.dutoo.dutoo.protocol.ReverseCastLiveState
import com.dutoo.dutoo.protocol.ReverseCastMessageType
import com.dutoo.dutoo.protocol.ReverseCastMessages
import com.dutoo.dutoo.protocol.ReverseCastReason
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ReverseCastHandlerTest {

    private class FakeContext : ControlHandlerContext {
        override val deviceId: ByteArray = ByteArray(16) { 1 }
        override val permission: Int = 1
        override val channelState: ControlChannelState = ControlChannelState.Ready
        override val now: Long = 1_000L
        override val linkHealth: ControlLinkHealth = ControlLinkHealth.IDLE

        var nextStreamId: Long = 10L
        val sent = mutableListOf<ControlMessage>()
        val consumedBytes = mutableListOf<Pair<Long, Long>>()
        val closedStreams = mutableListOf<Long>()

        override fun send(message: ControlMessage): ControlSendResult {
            sent.add(message)
            return ControlSendResult.Queued
        }

        override fun requestStream(): Long = nextStreamId++

        override fun closeStream(streamId: Long) {
            closedStreams.add(streamId)
        }

        override fun resetStream(streamId: Long, code: Int) = Unit

        override fun consumed(streamId: Long, bytes: Long) {
            consumedBytes.add(streamId to bytes)
        }

        override fun grantCredit(streamId: Long, bytes: Long) = Unit
    }

    private fun makeHandler(
        callbacks: ReverseCastHandler.Callbacks = ReverseCastHandler.Callbacks()
    ): Pair<ReverseCastHandler, FakeContext> {
        val params = ReverseCastCapability.PhoneParams(
            codecMask = ReverseCastCapability.CODEC_AVC,
            maxPixels = 2_073_600L,
            maxFps = 60
        )
        val handler = ReverseCastHandler(phoneParams = params, callbacks = callbacks)
        val ctx = FakeContext()
        val cap = NegotiatedCapability(
            id = ReverseCastCapability.id,
            revision = ReverseCastCapability.REVISION,
            canSend = true,
            canReceive = false,
            peerParams = ReverseCastCapability.HostParams(
                decodeCodecMask = ReverseCastCapability.CODEC_AVC,
                maxPixels = 2_073_600L
            ).encode()
        )
        handler.sessionDidNegotiate(cap, ctx)
        return handler to ctx
    }

    @Test
    fun inboundMessagesRouteToCallbacksAndConsumeCredits() {
        var accepted: CastAccept? = null
        var declined: Int? = null
        var stopped: Int? = null
        var keyframes = 0
        var lastStats: CastStats? = null
        var closed = false

        val (handler, ctx) = makeHandler(
            ReverseCastHandler.Callbacks(
                onAccept = { accepted = it },
                onDecline = { declined = it },
                onRemoteStop = { stopped = it },
                onKeyframeRequest = { keyframes += 1 },
                onStats = { lastStats = it },
                onSessionClosed = { closed = true }
            )
        )

        val accept = CastAccept(ReverseCastCodec.AVC, 2_073_600L, 30, 6_000_000L, 2000)
        assertEquals(
            ControlHandleOutcome.HANDLED,
            handler.handle(ReverseCastMessages.accept(10L, accept), ctx)
        )
        assertEquals(accept, accepted)

        handler.handle(ReverseCastMessages.keyframeRequest(10L, 1, 1), ctx)
        assertEquals(1, keyframes)

        val stats = CastStats(30, 1, 12, 42L)
        handler.handle(ReverseCastMessages.stats(10L, stats), ctx)
        assertEquals(stats, lastStats)

        handler.handle(
            ReverseCastMessages.decline(10L, ReverseCastReason.DECLINED_BY_USER),
            ctx
        )
        assertEquals(ReverseCastReason.DECLINED_BY_USER, declined)

        handler.handle(
            ReverseCastMessages.stop(10L, ReverseCastReason.VIEWER_CLOSED),
            ctx
        )
        assertEquals(ReverseCastReason.VIEWER_CLOSED, stopped)

        handler.sessionDidClose(ControlCloseReason.ConnectionLost)
        assertTrue(closed)
        assertEquals(5, ctx.consumedBytes.size)
    }

    @Test
    fun outboundRequestConfigFrameStateAndStopEncodeOnActiveStream() {
        val (handler, ctx) = makeHandler()
        val req = CastRequest(ReverseCastCapability.CODEC_AVC, 1080, 2400, 420, 34, 0)
        val streamId = handler.sendRequest(req)
        assertNotNull(streamId)
        assertEquals(1, ctx.sent.size)
        assertEquals(ReverseCastMessageType.REQUEST, ctx.sent[0].messageType)
        assertArrayEquals(req.encode(), ctx.sent[0].body)

        val cfg = CastConfig(1, ReverseCastCodec.AVC, 1080, 1920, 30, 0)
        assertTrue(handler.sendConfig(cfg))
        assertEquals(ReverseCastMessageType.CONFIG, ctx.sent[1].messageType)

        val payload = ByteArray(128) { it.toByte() }
        val sentFragments = handler.sendAccessUnit(1, 7L, 1234L, true, payload)
        assertEquals(1, sentFragments)
        assertEquals(ReverseCastMessageType.FRAME, ctx.sent[2].messageType)
        val decoded = CastFrameHeader.decode(ctx.sent[2].body)
        assertNotNull(decoded)
        assertEquals(7L, decoded!!.first.frameSeq)
        assertTrue(decoded.first.isKey)
        assertTrue(decoded.first.isLast)
        assertArrayEquals(payload, decoded.second)

        assertTrue(handler.sendState(ReverseCastLiveState.PAUSED_BY_USER))
        assertEquals(ReverseCastMessageType.STATE, ctx.sent[3].messageType)

        assertTrue(handler.sendStop(ReverseCastReason.USER_STOPPED))
        assertEquals(ReverseCastMessageType.STOP, ctx.sent[4].messageType)
        assertEquals(listOf(streamId!!), ctx.closedStreams)
    }
}
