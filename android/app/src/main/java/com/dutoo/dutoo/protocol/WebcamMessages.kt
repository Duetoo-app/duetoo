@file:Suppress("ReturnCount")

package com.dutoo.dutoo.protocol

import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Message type IDs for capability `0x0033 WEBCAM_MIC` (Spec 027). */
object WebcamMessageType {
    const val CAM_REQUEST: Int = 0x01
    const val CAM_ACCEPT: Int = 0x02
    const val CAM_DECLINE: Int = 0x03
    const val CAM_CONFIG: Int = 0x04
    const val CAM_VIDEO_FRAME: Int = 0x05
    const val CAM_AUDIO_FRAME: Int = 0x06
    const val CAM_STOP: Int = 0x07
}

enum class WebcamFacing(val code: Int) {
    REAR(0),
    FRONT(1);

    fun toggled(): WebcamFacing = if (this == REAR) FRONT else REAR

    companion object {
        fun fromCode(code: Int): WebcamFacing? = values().firstOrNull { it.code == code }
    }
}

enum class WebcamCodec(val code: Int) {
    AVC(1),
    HEVC(2);

    companion object {
        fun fromCode(code: Int): WebcamCodec? = values().firstOrNull { it.code == code }
    }
}

enum class WebcamDeclineReason(val code: Int) {
    USER_DENIED(0),
    CAMERA_BUSY(1),
    NO_PERMISSION(2),
    UNSUPPORTED(3);

    companion object {
        fun fromCode(code: Int): WebcamDeclineReason? = values().firstOrNull { it.code == code }
    }
}

enum class WebcamStopReason(val code: Int) {
    USER(0),
    APP_CLOSED(1),
    CAMERA_ERROR(2),
    DISCONNECT(3);

    companion object {
        fun fromCode(code: Int): WebcamStopReason? = values().firstOrNull { it.code == code }
    }
}

enum class WebcamOrientationLock(val code: Int) {
    AUTO(0),
    LANDSCAPE(1),
    PORTRAIT(2);

    companion object {
        fun fromCode(code: Int): WebcamOrientationLock? = values().firstOrNull { it.code == code }
    }
}

data class WebcamRequest(
    val facing: WebcamFacing = WebcamFacing.REAR,
    val width: Int = 1920,
    val height: Int = 1080,
    val fps: Int = 30,
    val audioEnabled: Boolean = false,
    val codecMask: Int = 0x03
) {
    fun encode(): ByteArray = ByteBuffer.allocate(8)
        .order(ByteOrder.BIG_ENDIAN)
        .put(facing.code.toByte())
        .putShort(width.toShort())
        .putShort(height.toShort())
        .put(fps.toByte())
        .put(if (audioEnabled) 1.toByte() else 0.toByte())
        .put(codecMask.toByte())
        .array()

    companion object {
        fun decode(data: ByteArray): WebcamRequest? {
            if (data.size < 8) return null
            val facing = WebcamFacing.fromCode(data[0].toInt() and 0xFF) ?: return null
            val buf = ByteBuffer.wrap(data, 1, 7).order(ByteOrder.BIG_ENDIAN)
            return WebcamRequest(
                facing = facing,
                width = buf.short.toInt() and 0xFFFF,
                height = buf.short.toInt() and 0xFFFF,
                fps = buf.get().toInt() and 0xFF,
                audioEnabled = buf.get().toInt() != 0,
                codecMask = buf.get().toInt() and 0xFF
            )
        }
    }
}

data class WebcamAccept(
    val codec: WebcamCodec,
    val width: Int,
    val height: Int,
    val fps: Int,
    val rotation: Int,
    val audioEnabled: Boolean = false
) {
    fun encode(): ByteArray = ByteBuffer.allocate(9)
        .order(ByteOrder.BIG_ENDIAN)
        .put(codec.code.toByte())
        .putShort(width.toShort())
        .putShort(height.toShort())
        .put(fps.toByte())
        .putShort(rotation.toShort())
        .put(if (audioEnabled) 1.toByte() else 0.toByte())
        .array()

    companion object {
        fun decode(data: ByteArray): WebcamAccept? {
            if (data.size < 9) return null
            val codec = WebcamCodec.fromCode(data[0].toInt() and 0xFF) ?: return null
            val buf = ByteBuffer.wrap(data, 1, 8).order(ByteOrder.BIG_ENDIAN)
            return WebcamAccept(
                codec = codec,
                width = buf.short.toInt() and 0xFFFF,
                height = buf.short.toInt() and 0xFFFF,
                fps = buf.get().toInt() and 0xFF,
                rotation = buf.short.toInt() and 0xFFFF,
                audioEnabled = buf.get().toInt() != 0
            )
        }
    }
}

data class WebcamDecline(val reason: WebcamDeclineReason) {
    fun encode(): ByteArray = byteArrayOf(reason.code.toByte())

    companion object {
        fun decode(data: ByteArray): WebcamDecline? {
            if (data.isEmpty()) return null
            val reason = WebcamDeclineReason.fromCode(data[0].toInt() and 0xFF) ?: return null
            return WebcamDecline(reason)
        }
    }
}

data class WebcamConfig(
    val facing: WebcamFacing,
    val torch: Boolean = false,
    val zoomX100: Int = 100,
    val orientationLock: WebcamOrientationLock = WebcamOrientationLock.AUTO
) {
    fun encode(): ByteArray = ByteBuffer.allocate(5)
        .order(ByteOrder.BIG_ENDIAN)
        .put(facing.code.toByte())
        .put(if (torch) 1.toByte() else 0.toByte())
        .putShort(zoomX100.toShort())
        .put(orientationLock.code.toByte())
        .array()

    companion object {
        fun decode(data: ByteArray): WebcamConfig? {
            if (data.size < 5) return null
            val facing = WebcamFacing.fromCode(data[0].toInt() and 0xFF) ?: return null
            val buf = ByteBuffer.wrap(data, 1, 4).order(ByteOrder.BIG_ENDIAN)
            val torch = buf.get().toInt() != 0
            val zoom = buf.short.toInt() and 0xFFFF
            val lock = WebcamOrientationLock.fromCode(buf.get().toInt() and 0xFF) ?: return null
            return WebcamConfig(facing, torch, zoom, lock)
        }
    }
}

data class WebcamVideoFrame(
    val seq: Long,
    val ptsMs: Long,
    val isKeyframe: Boolean,
    val annexB: ByteArray
) {
    fun encode(): ByteArray = ByteBuffer.allocate(9 + annexB.size)
        .order(ByteOrder.BIG_ENDIAN)
        .putInt(seq.toInt())
        .putInt(ptsMs.toInt())
        .put(if (isKeyframe) 1.toByte() else 0.toByte())
        .put(annexB)
        .array()

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is WebcamVideoFrame) return false
        return seq == other.seq && ptsMs == other.ptsMs &&
            isKeyframe == other.isKeyframe && annexB.contentEquals(other.annexB)
    }

    override fun hashCode(): Int {
        var r = seq.hashCode()
        r = 31 * r + ptsMs.hashCode()
        r = 31 * r + isKeyframe.hashCode()
        return 31 * r + annexB.contentHashCode()
    }

    companion object {
        fun decode(data: ByteArray): WebcamVideoFrame? {
            if (data.size < 9) return null
            val buf = ByteBuffer.wrap(data, 0, 9).order(ByteOrder.BIG_ENDIAN)
            val seq = buf.int.toLong() and 0xFFFF_FFFFL
            val pts = buf.int.toLong() and 0xFFFF_FFFFL
            val key = (buf.get().toInt() and 0x01) != 0
            return WebcamVideoFrame(seq, pts, key, data.copyOfRange(9, data.size))
        }
    }
}

data class WebcamAudioFrame(
    val seq: Long,
    val ptsMs: Long,
    val opusPayload: ByteArray
) {
    fun encode(): ByteArray = ByteBuffer.allocate(8 + opusPayload.size)
        .order(ByteOrder.BIG_ENDIAN)
        .putInt(seq.toInt())
        .putInt(ptsMs.toInt())
        .put(opusPayload)
        .array()

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is WebcamAudioFrame) return false
        return seq == other.seq && ptsMs == other.ptsMs &&
            opusPayload.contentEquals(other.opusPayload)
    }

    override fun hashCode(): Int {
        var r = seq.hashCode()
        r = 31 * r + ptsMs.hashCode()
        return 31 * r + opusPayload.contentHashCode()
    }

    companion object {
        fun decode(data: ByteArray): WebcamAudioFrame? {
            if (data.size < 8) return null
            val buf = ByteBuffer.wrap(data, 0, 8).order(ByteOrder.BIG_ENDIAN)
            val seq = buf.int.toLong() and 0xFFFF_FFFFL
            val pts = buf.int.toLong() and 0xFFFF_FFFFL
            return WebcamAudioFrame(seq, pts, data.copyOfRange(8, data.size))
        }
    }
}

data class WebcamStop(val reason: WebcamStopReason) {
    fun encode(): ByteArray = byteArrayOf(reason.code.toByte())

    companion object {
        fun decode(data: ByteArray): WebcamStop? {
            if (data.isEmpty()) return null
            val reason = WebcamStopReason.fromCode(data[0].toInt() and 0xFF) ?: return null
            return WebcamStop(reason)
        }
    }
}
