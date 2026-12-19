@file:Suppress("ReturnCount", "ComplexCondition")

package com.dutoo.dutoo.protocol

import java.nio.ByteBuffer

/**
 * CAPS TLV params for capability `0x0030` (Spec 024 §3.2).
 *
 * Decision-sheet fix: the phone `flags` bit0 `wantsRealtime` is dead (029
 * honours REALTIME from the sender descriptor). Only bit1 `singleAppCapable`
 * remains meaningful on the phone side.
 */
object ReverseCastCapability {
    val id: Int = ControlCapabilityId.REVERSE_CAST
    const val REVISION: Int = 1

    const val CODEC_AVC: Int = 1
    const val CODEC_HEVC: Int = 2

    const val TLV_CODEC_MASK: Int = 0x01
    const val TLV_MAX_PIXELS: Int = 0x02
    const val TLV_MAX_FPS: Int = 0x03
    const val TLV_FLAGS: Int = 0x04
    const val TLV_STREAM_WINDOW_KIB: Int = 0x03
    const val TLV_MAX_VIEWERS: Int = 0x04

    const val PHONE_SINGLE_APP_CAPABLE: Int = 1 shl 1
    const val DEFAULT_STREAM_WINDOW_KIB: Int = 512
    const val DEFAULT_MAX_VIEWERS: Int = 2
    const val MIN_API_LEVEL: Int = 29

    /** Phone (SEND) CAPS params. */
    data class PhoneParams(
        val codecMask: Int,
        val maxPixels: Long,
        val maxFps: Int,
        val flags: Int = 0
    ) {
        val supportsAvc: Boolean get() = codecMask and CODEC_AVC != 0
        val supportsHevc: Boolean get() = codecMask and CODEC_HEVC != 0
        val singleAppCapable: Boolean
            get() = flags and PHONE_SINGLE_APP_CAPABLE != 0

        fun encode(): ByteArray {
            val buffer = ByteBuffer.allocate(15)
            buffer.put(TLV_CODEC_MASK.toByte())
                .put(1)
                .put(codecMask.toByte())
            buffer.put(TLV_MAX_PIXELS.toByte())
                .put(4)
                .putInt(maxPixels.toInt())
            buffer.put(TLV_MAX_FPS.toByte())
                .put(1)
                .put(maxFps.toByte())
            buffer.put(TLV_FLAGS.toByte())
                .put(1)
                .put(flags.toByte())
            return buffer.array()
        }

        companion object {
            fun decode(params: ByteArray): PhoneParams? {
                val tlvs = parseTlvs(params)
                val codec = tlvs[TLV_CODEC_MASK] ?: return null
                val pixels = tlvs[TLV_MAX_PIXELS] ?: return null
                val fps = tlvs[TLV_MAX_FPS] ?: return null
                val flags = tlvs[TLV_FLAGS] ?: return null
                if (codec.size != 1 || pixels.size != 4 ||
                    fps.size != 1 || flags.size != 1
                ) {
                    return null
                }
                return PhoneParams(
                    codec[0].toInt() and 0xFF,
                    readU32(pixels, 0),
                    fps[0].toInt() and 0xFF,
                    flags[0].toInt() and 0xFF
                )
            }
        }
    }

    /** Mac (RECEIVE) CAPS params. */
    data class HostParams(
        val decodeCodecMask: Int,
        val maxPixels: Long,
        val streamWindowKiB: Int = DEFAULT_STREAM_WINDOW_KIB,
        val maxViewers: Int = DEFAULT_MAX_VIEWERS
    ) {
        val supportsAvc: Boolean get() = decodeCodecMask and CODEC_AVC != 0
        val supportsHevc: Boolean get() = decodeCodecMask and CODEC_HEVC != 0

        fun encode(): ByteArray {
            val buffer = ByteBuffer.allocate(16)
            buffer.put(TLV_CODEC_MASK.toByte())
                .put(1)
                .put(decodeCodecMask.toByte())
            buffer.put(TLV_MAX_PIXELS.toByte())
                .put(4)
                .putInt(maxPixels.toInt())
            buffer.put(TLV_STREAM_WINDOW_KIB.toByte())
                .put(2)
                .putShort(streamWindowKiB.toShort())
            buffer.put(TLV_MAX_VIEWERS.toByte())
                .put(1)
                .put(maxViewers.toByte())
            return buffer.array()
        }

        companion object {
            fun decode(params: ByteArray): HostParams? {
                val tlvs = parseTlvs(params)
                val codec = tlvs[TLV_CODEC_MASK] ?: return null
                val pixels = tlvs[TLV_MAX_PIXELS] ?: return null
                val window = tlvs[TLV_STREAM_WINDOW_KIB] ?: return null
                val viewers = tlvs[TLV_MAX_VIEWERS] ?: return null
                if (codec.size != 1 || pixels.size != 4 ||
                    window.size != 2 || viewers.size != 1
                ) {
                    return null
                }
                return HostParams(
                    codec[0].toInt() and 0xFF,
                    readU32(pixels, 0),
                    readU16(window, 0),
                    viewers[0].toInt() and 0xFF
                )
            }
        }
    }

    /**
     * Phone lists SEND only when API ≥ 29, a hardware encoder exists, and
     * sharing is enabled.
     */
    fun phoneEntry(
        apiLevel: Int,
        params: PhoneParams?,
        sharingEnabled: Boolean
    ): CapabilityEntry? {
        if (apiLevel < MIN_API_LEVEL || !sharingEnabled || params == null) {
            return null
        }
        if (!params.supportsAvc && !params.supportsHevc) return null
        val encoded = params.encode()
        if (encoded.size > CapabilityEntry.MAX_PARAMS) return null
        return CapabilityEntry(
            id,
            REVISION,
            CapabilityRoles.SEND,
            encoded
        )
    }

    /** Mac lists RECEIVE only. */
    fun hostEntry(params: HostParams): CapabilityEntry? {
        if (!params.supportsAvc && !params.supportsHevc) return null
        val encoded = params.encode()
        if (encoded.size > CapabilityEntry.MAX_PARAMS) return null
        return CapabilityEntry(
            id,
            REVISION,
            CapabilityRoles.RECEIVE,
            encoded
        )
    }

    fun hostDescriptor(params: HostParams): CapabilityDescriptor? {
        val entry = hostEntry(params) ?: return null
        return CapabilityDescriptor(
            entry.id,
            entry.maxRevision,
            entry.roles,
            entry.params,
            ControlPriority.REALTIME
        )
    }

    /** Unknown TLV types are ignored; missing mandatory TLVs disable the side. */
    internal fun parseTlvs(params: ByteArray): Map<Int, ByteArray> {
        val result = LinkedHashMap<Int, ByteArray>()
        var offset = 0
        while (offset + 2 <= params.size) {
            val type = params[offset].toInt() and 0xFF
            val length = params[offset + 1].toInt() and 0xFF
            offset += 2
            if (offset + length > params.size) break
            // First occurrence wins; later duplicates ignored.
            if (type !in result) {
                result[type] = params.copyOfRange(offset, offset + length)
            }
            offset += length
        }
        return result
    }
}
