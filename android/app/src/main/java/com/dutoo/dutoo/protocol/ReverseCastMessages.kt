package com.dutoo.dutoo.protocol

import java.nio.ByteBuffer

/** Message types for capability `0x0030` (Spec 024 §3.3). */
object ReverseCastMessageType {
    const val REQUEST = 0x0001
    const val ACCEPT = 0x0002
    const val DECLINE = 0x0003
    const val CONFIG = 0x0004
    const val FRAME = 0x0005
    const val KEYFRAME_REQUEST = 0x0006
    const val STATE = 0x0007
    const val STOP = 0x0008
    const val LOCAL_VIDEO_SUSPEND = 0x0009
    const val STATS = 0x000A
}

/** Reason codes in the REVERSE_CAST range (`refCap = 0x0030`, ≥ `0x0100`). */
object ReverseCastReason {
    const val DECLINED_BY_USER = 0x0101
    const val VIEWER_BUSY = 0x0102
    const val UNSUPPORTED_CODEC = 0x0103
    const val DECODER_FAILED = 0x0104
    const val PROJECTION_REVOKED = 0x0105
    const val ENCODER_FAILED = 0x0106
    const val STALLED = 0x0107
    const val THERMAL_SHUTDOWN = 0x0108
    const val CONFIG_MISMATCH = 0x0109
    const val VIEWER_CLOSED = 0x010A
    const val USER_STOPPED = 0x010B
    const val OS_CONSENT_DENIED = 0x010C
    const val SCREEN_UNAVAILABLE = 0x010D
    const val ACCEPT_TIMEOUT = 0x010E
    const val SESSION_ENDED = 0x010F

    val KNOWN: Set<Int> = setOf(
        DECLINED_BY_USER, VIEWER_BUSY, UNSUPPORTED_CODEC, DECODER_FAILED,
        PROJECTION_REVOKED, ENCODER_FAILED, STALLED, THERMAL_SHUTDOWN,
        CONFIG_MISMATCH, VIEWER_CLOSED, USER_STOPPED, OS_CONSENT_DENIED,
        SCREEN_UNAVAILABLE, ACCEPT_TIMEOUT, SESSION_ENDED
    )
}

/** Codec ids on the wire (CAST_ACCEPT / CAST_CONFIG). */
object ReverseCastCodec {
    const val AVC = 1
    const val HEVC = 2

    fun isKnown(raw: Int): Boolean = raw == AVC || raw == HEVC
}

/** CAST_STATE body values. */
object ReverseCastLiveState {
    const val LIVE = 1
    const val PAUSED_BY_USER = 2
    const val CONTENT_HIDDEN = 3
    const val SCREEN_OFF = 4

    fun isKnown(raw: Int): Boolean =
        raw in LIVE..SCREEN_OFF
}

/** KEYFRAME_REQUEST reason byte. */
object ReverseCastKeyframeReason {
    const val START = 1
    const val DECODE_ERROR = 2
    const val RESUME = 3
    const val WINDOW_SHOWN = 4

    fun isKnown(raw: Int): Boolean =
        raw in START..WINDOW_SHOWN
}

/** Frame header flags on CAST_FRAME. */
object CastFrameFlags {
    const val KEY = 1
    const val LAST = 2
    const val KNOWN_MASK = KEY or LAST
}

/** CAST_REQUEST body (phone → Mac, opens the cast stream). */
data class CastRequest(
    val codecMask: Int,
    val screenWidth: Int,
    val screenHeight: Int,
    val densityDpi: Int,
    val sdkInt: Int,
    val flags: Int = 0
) {
    val singleAppChooserAvailable: Boolean
        get() = flags and 1 != 0

    fun encode(): ByteArray = ByteBuffer.allocate(SIZE)
        .put(codecMask.toByte())
        .putShort(screenWidth.toShort())
        .putShort(screenHeight.toShort())
        .putShort(densityDpi.toShort())
        .put(sdkInt.toByte())
        .put(flags.toByte())
        .array()

    companion object {
        const val SIZE = 9

        fun decode(body: ByteArray): CastRequest? {
            if (body.size != SIZE) return null
            return CastRequest(
                body[0].toInt() and 0xFF,
                readU16(body, 1),
                readU16(body, 3),
                readU16(body, 5),
                body[7].toInt() and 0xFF,
                body[8].toInt() and 0xFF
            )
        }
    }
}

/** CAST_ACCEPT body (Mac → phone, on the phone-opened stream). */
data class CastAccept(
    val codec: Int,
    val maxPixels: Long,
    val fps: Int,
    val targetBps: Long,
    val idrIntervalMs: Int,
    val flags: Int = 0
) {
    fun encode(): ByteArray = ByteBuffer.allocate(SIZE)
        .put(codec.toByte())
        .putInt(maxPixels.toInt())
        .put(fps.toByte())
        .putInt(targetBps.toInt())
        .putShort(idrIntervalMs.toShort())
        .put(flags.toByte())
        .array()

    companion object {
        const val SIZE = 13

        fun decode(body: ByteArray): CastAccept? {
            if (body.size != SIZE) return null
            val codec = body[0].toInt() and 0xFF
            if (!ReverseCastCodec.isKnown(codec)) return null
            return CastAccept(
                codec,
                readU32(body, 1),
                body[5].toInt() and 0xFF,
                readU32(body, 6),
                readU16(body, 10),
                body[12].toInt() and 0xFF
            )
        }
    }
}

/** CAST_CONFIG body (phone → Mac) before frames and on size/rotation change. */
data class CastConfig(
    val configSeq: Int,
    val codec: Int,
    val width: Int,
    val height: Int,
    val fps: Int,
    val rotation: Int,
    val contentFlags: Int = 0
) {
    val isSingleApp: Boolean get() = contentFlags and 1 != 0

    fun encode(): ByteArray = ByteBuffer.allocate(SIZE)
        .putShort(configSeq.toShort())
        .put(codec.toByte())
        .putShort(width.toShort())
        .putShort(height.toShort())
        .put(fps.toByte())
        .putShort(rotation.toShort())
        .put(contentFlags.toByte())
        .array()

    companion object {
        const val SIZE = 11
        private val VALID_ROTATIONS = setOf(0, 90, 180, 270)

        fun decode(body: ByteArray): CastConfig? {
            if (body.size != SIZE) return null
            val codec = body[2].toInt() and 0xFF
            if (!ReverseCastCodec.isKnown(codec)) return null
            val rotation = readU16(body, 8)
            if (rotation !in VALID_ROTATIONS) return null
            return CastConfig(
                readU16(body, 0),
                codec,
                readU16(body, 3),
                readU16(body, 5),
                body[7].toInt() and 0xFF,
                rotation,
                body[10].toInt() and 0xFF
            )
        }
    }
}

/** Fixed header of a CAST_FRAME fragment (13 bytes) plus access-unit data. */
data class CastFrameHeader(
    val configSeq: Int,
    val frameSeq: Long,
    val ptsMs: Long,
    val frameFlags: Int,
    val fragIndex: Int
) {
    val isKey: Boolean get() = frameFlags and CastFrameFlags.KEY != 0
    val isLast: Boolean get() = frameFlags and CastFrameFlags.LAST != 0

    fun encode(): ByteArray = ByteBuffer.allocate(SIZE)
        .putShort(configSeq.toShort())
        .putInt(frameSeq.toInt())
        .putInt(ptsMs.toInt())
        .put((frameFlags and CastFrameFlags.KNOWN_MASK).toByte())
        .putShort(fragIndex.toShort())
        .array()

    companion object {
        const val SIZE = 13
        const val MAX_FRAGMENT_DATA = 16_384
        const val MAX_ACCESS_UNIT = 2_000_000

        fun decode(body: ByteArray): Pair<CastFrameHeader, ByteArray>? {
            if (body.size < SIZE) return null
            val dataLen = body.size - SIZE
            if (dataLen > MAX_FRAGMENT_DATA) return null
            val header = CastFrameHeader(
                readU16(body, 0),
                readU32(body, 2),
                readU32(body, 6),
                body[10].toInt() and 0xFF and CastFrameFlags.KNOWN_MASK,
                readU16(body, 11)
            )
            return header to body.copyOfRange(SIZE, body.size)
        }
    }
}

/** CAST_STATS body (Mac → phone, 1 Hz, on the cast stream). */
data class CastStats(
    val framesPresented: Int,
    val framesDropped: Int,
    val decodeBacklogMs: Int,
    val lastFrameSeq: Long
) {
    fun encode(): ByteArray = ByteBuffer.allocate(SIZE)
        .putShort(framesPresented.toShort())
        .putShort(framesDropped.toShort())
        .putShort(decodeBacklogMs.toShort())
        .putInt(lastFrameSeq.toInt())
        .array()

    companion object {
        const val SIZE = 10

        fun decode(body: ByteArray): CastStats? {
            if (body.size != SIZE) return null
            return CastStats(
                readU16(body, 0),
                readU16(body, 2),
                readU16(body, 4),
                readU32(body, 6)
            )
        }
    }
}

/** Builds CTRL messages for capability `0x0030` with the required flags. */
object ReverseCastMessages {
    val capabilityId: Int = ControlCapabilityId.REVERSE_CAST

    fun request(streamId: Long, body: CastRequest): ControlMessage =
        ControlMessage(
            ControlFlags.MUST_UNDERSTAND or ControlFlags.REALTIME,
            capabilityId,
            ReverseCastMessageType.REQUEST,
            streamId,
            body.encode()
        )

    fun accept(streamId: Long, body: CastAccept): ControlMessage =
        ControlMessage(
            ControlFlags.REALTIME,
            capabilityId,
            ReverseCastMessageType.ACCEPT,
            streamId,
            body.encode()
        )

    fun decline(streamId: Long, reason: Int): ControlMessage =
        ControlMessage(
            ControlFlags.REALTIME or ControlFlags.END_STREAM,
            capabilityId,
            ReverseCastMessageType.DECLINE,
            streamId,
            reasonBody(reason)
        )

    fun config(streamId: Long, body: CastConfig): ControlMessage =
        ControlMessage(
            ControlFlags.REALTIME,
            capabilityId,
            ReverseCastMessageType.CONFIG,
            streamId,
            body.encode()
        )

    fun frame(
        streamId: Long,
        header: CastFrameHeader,
        data: ByteArray
    ): ControlMessage? {
        if (data.size > CastFrameHeader.MAX_FRAGMENT_DATA) return null
        val body = header.encode() + data
        return ControlMessage(
            ControlFlags.FLOW_CONTROLLED or ControlFlags.REALTIME,
            capabilityId,
            ReverseCastMessageType.FRAME,
            streamId,
            body
        )
    }

    fun keyframeRequest(
        streamId: Long,
        configSeq: Int,
        reason: Int
    ): ControlMessage {
        val body = ByteBuffer.allocate(3)
            .putShort(configSeq.toShort())
            .put(reason.toByte())
            .array()
        return ControlMessage(
            ControlFlags.REALTIME,
            capabilityId,
            ReverseCastMessageType.KEYFRAME_REQUEST,
            streamId,
            body
        )
    }

    fun state(streamId: Long, state: Int): ControlMessage =
        ControlMessage(
            ControlFlags.REALTIME,
            capabilityId,
            ReverseCastMessageType.STATE,
            streamId,
            byteArrayOf(state.toByte())
        )

    fun stop(streamId: Long, reason: Int): ControlMessage =
        ControlMessage(
            ControlFlags.MUST_UNDERSTAND or ControlFlags.REALTIME or
                ControlFlags.END_STREAM,
            capabilityId,
            ReverseCastMessageType.STOP,
            streamId,
            reasonBody(reason)
        )

    fun localVideoSuspend(
        streamId: Long,
        suspended: Boolean
    ): ControlMessage =
        ControlMessage(
            ControlFlags.REALTIME,
            capabilityId,
            ReverseCastMessageType.LOCAL_VIDEO_SUSPEND,
            streamId,
            byteArrayOf(if (suspended) 1 else 0)
        )

    fun stats(streamId: Long, body: CastStats): ControlMessage =
        // FR-024-34: CAST_STATS rides the phone-opened cast stream (no MU/RT).
        ControlMessage(
            0,
            capabilityId,
            ReverseCastMessageType.STATS,
            streamId,
            body.encode()
        )

    fun decodeReason(body: ByteArray): Int? =
        if (body.size == 2) readU16(body, 0) else null

    fun decodeKeyframeRequest(body: ByteArray): Pair<Int, Int>? {
        if (body.size != 3) return null
        val reason = body[2].toInt() and 0xFF
        if (!ReverseCastKeyframeReason.isKnown(reason)) return null
        return readU16(body, 0) to reason
    }

    fun decodeState(body: ByteArray): Int? {
        if (body.size != 1) return null
        val state = body[0].toInt() and 0xFF
        return state.takeIf { ReverseCastLiveState.isKnown(it) }
    }

    fun decodeSuspend(body: ByteArray): Boolean? {
        if (body.size != 1) return null
        val value = body[0].toInt() and 0xFF
        if (value > 1) return null
        return value == 1
    }

    private fun reasonBody(reason: Int): ByteArray =
        ByteBuffer.allocate(2).putShort(reason.toShort()).array()
}
