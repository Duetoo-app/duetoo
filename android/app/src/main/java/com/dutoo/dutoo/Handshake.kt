package com.dutoo.dutoo

import java.nio.ByteBuffer
import java.nio.ByteOrder

data class AvcProfile(val profile: Int, val level: Int)

data class HelloMessage(
    val version: Int,
    val widthPx: Int,
    val heightPx: Int,
    val densityDpi: Int,
    val profiles: List<AvcProfile>
)

/** Spec 016 Phase C — HELLO/HACK profile_idc sentinel for HEVC Main. */
object StreamCodecIds {
    const val HEVC_PROFILE_IDC = 0x80
}

sealed class HandshakeReply {
    data class Config(
        val widthPx: Int,
        val heightPx: Int,
        val profile: Int,
        val level: Int,
        val fps: Int
    ) : HandshakeReply()

    data class Error(val code: Int) : HandshakeReply()
}

object Handshake {
    fun encodeHello(hello: HelloMessage): ByteArray {
        val count = hello.profiles.size.coerceIn(0, 255)
        val buffer = ByteBuffer.allocate(13 + count * 2).order(ByteOrder.BIG_ENDIAN)
        buffer.putInt(0x48454C4F)
        buffer.putShort(hello.version.toShort())
        buffer.putShort(hello.widthPx.toShort())
        buffer.putShort(hello.heightPx.toShort())
        buffer.putShort(hello.densityDpi.toShort())
        buffer.put(count.toByte())
        hello.profiles.take(count).forEach { profile ->
            buffer.put(profile.profile.toByte())
            buffer.put(profile.level.toByte())
        }
        return buffer.array()
    }

    fun decodeReply(bytes: ByteArray): HandshakeReply? {
        if (bytes.size < 8) return null
        val buffer = ByteBuffer.wrap(bytes).order(ByteOrder.BIG_ENDIAN)
        val magic = buffer.int
        return when (magic) {
            0x4841434B -> {
                if (bytes.size < 13) return null
                buffer.short // version
                val width = buffer.short.toInt() and 0xFFFF
                val height = buffer.short.toInt() and 0xFFFF
                val profile = buffer.get().toInt() and 0xFF
                val level = buffer.get().toInt() and 0xFF
                val fps = buffer.get().toInt() and 0xFF
                HandshakeReply.Config(width, height, profile, level, fps)
            }
            0x48455252 -> {
                buffer.short // version
                val code = buffer.short.toInt() and 0xFFFF
                HandshakeReply.Error(code)
            }
            else -> null
        }
    }
}

object AvcProfileMap {
    /** Android CodecProfileLevel constant to H.264 profile_idc, or null if we won't ask for it. */
    fun profileIdc(androidProfile: Int): Int? = when (androidProfile) {
        0x01, 0x10000 -> 66
        0x02 -> 77
        0x08, 0x80000 -> 100
        else -> null
    }

    fun levelIdc(androidLevel: Int): Int = when (androidLevel) {
        0x01 -> 10
        0x02, 0x04 -> 11
        0x08 -> 12
        0x10 -> 13
        0x20 -> 20
        0x40 -> 21
        0x80 -> 22
        0x100 -> 30
        0x200 -> 31
        0x400 -> 32
        0x800 -> 40
        0x1000 -> 41
        0x2000 -> 42
        0x4000 -> 50
        0x8000 -> 51
        0x10000 -> 52
        else -> 40
    }
}

object DecoderTuning {
    /**
     * Huawei's OMX.hisi.video.decoder.avc rejects KEY_LOW_LATENCY and fails
     * the whole configure. Ask for it only when this decoder advertises the
     * feature. API 29 and older have no such key.
     */
    fun lowLatency(sdkInt: Int, featureSupported: Boolean): Boolean {
        return sdkInt >= 30 && featureSupported
    }
}
