@file:Suppress("NestedBlockDepth", "LoopWithTooManyJumpStatements")

package com.dutoo.dutoo.castapp

import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.os.Build
import com.dutoo.dutoo.protocol.ReverseCastCapability

/**
 * Hardware encoder probe for reverse-cast CAPS (Spec 024 §3.6.5).
 *
 * Cached once per process. Software-only / `c2.android.*` encoders are ignored.
 */
object EncoderProbe {
    data class CodecInfo(
        val name: String,
        val mime: String,
        val maxWidth: Int,
        val maxHeight: Int,
        val widthAlignment: Int,
        val heightAlignment: Int,
        val maxFps: Int,
        val cbrSupported: Boolean
    ) {
        val maxPixels: Long get() = maxWidth.toLong() * maxHeight.toLong()
    }

    data class Result(
        val avc: CodecInfo?,
        val hevc: CodecInfo?,
        val probed: Boolean
    ) {
        val hasHardwareEncoder: Boolean get() = avc != null || hevc != null

        val codecMask: Int
            get() {
                var mask = 0
                if (avc != null) mask = mask or ReverseCastCapability.CODEC_AVC
                if (hevc != null) mask = mask or ReverseCastCapability.CODEC_HEVC
                return mask
            }

        val maxPixels: Long
            get() {
                val candidates = listOfNotNull(avc?.maxPixels, hevc?.maxPixels)
                if (candidates.isEmpty()) return 0L
                return candidates.maxOrNull()!!.coerceAtMost(CastEncodePixelCap.POLICY_CAP)
            }

        val maxFps: Int
            get() {
                val candidates = listOfNotNull(avc?.maxFps, hevc?.maxFps)
                if (candidates.isEmpty()) return 0
                return candidates.maxOrNull()!!.coerceAtMost(30)
            }

        val alignment: Int
            get() {
                val a = avc?.widthAlignment ?: hevc?.widthAlignment ?: 16
                return if (a <= 0) 16 else a
            }

        fun toPhoneParams(
            singleAppCapable: Boolean = Build.VERSION.SDK_INT >= 34
        ): ReverseCastCapability.PhoneParams? {
            if (!hasHardwareEncoder) return null
            val flags = if (singleAppCapable) {
                ReverseCastCapability.PHONE_SINGLE_APP_CAPABLE
            } else {
                0
            }
            return ReverseCastCapability.PhoneParams(
                codecMask = codecMask,
                maxPixels = maxPixels,
                maxFps = maxFps.coerceAtLeast(1),
                flags = flags
            )
        }
    }

    @Volatile
    private var cached: Result? = null

    fun probe(force: Boolean = false): Result {
        cached?.takeIf { !force }?.let { return it }
        val result = scan()
        cached = result
        return result
    }

    fun clearCacheForTests() {
        cached = null
    }

    private fun scan(): Result {
        val codecs = MediaCodecList(MediaCodecList.REGULAR_CODECS)
        var avc: CodecInfo? = null
        var hevc: CodecInfo? = null
        for (info in codecs.codecInfos) {
            if (!info.isEncoder) continue
            if (isSoftwareOnly(info)) continue
            if (info.name.startsWith("c2.android.", ignoreCase = true)) continue
            for (type in info.supportedTypes) {
                when (type.lowercase()) {
                    MediaFormat.MIMETYPE_VIDEO_AVC.lowercase() -> {
                        if (avc == null) {
                            avc = describe(info, MediaFormat.MIMETYPE_VIDEO_AVC)
                        }
                    }
                    MediaFormat.MIMETYPE_VIDEO_HEVC.lowercase() -> {
                        if (hevc == null) {
                            hevc = describe(info, MediaFormat.MIMETYPE_VIDEO_HEVC)
                        }
                    }
                }
            }
        }
        return Result(avc = avc, hevc = hevc, probed = true)
    }

    private fun isSoftwareOnly(info: MediaCodecInfo): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            return info.isSoftwareOnly
        }
        val name = info.name.lowercase()
        return name.startsWith("omx.google.") ||
            name.startsWith("c2.android.") ||
            name.contains(".sw.") ||
            name.contains("android.software")
    }

    private fun describe(info: MediaCodecInfo, mime: String): CodecInfo? {
        val caps = try {
            info.getCapabilitiesForType(mime)
        } catch (_: IllegalArgumentException) {
            return null
        }
        val video = caps.videoCapabilities ?: return null
        val widths = video.supportedWidths
        val heights = video.supportedHeights
        val maxW = widths.upper
        val maxH = heights.upper
        if (maxW <= 0 || maxH <= 0) return null
        val maxFps = try {
            video.getSupportedFrameRatesFor(maxW, maxH).upper.toInt().coerceAtLeast(1)
        } catch (_: IllegalArgumentException) {
            30
        }
        val encoderCaps = caps.encoderCapabilities
        val cbr = encoderCaps?.isBitrateModeSupported(
            MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_CBR
        ) == true
        return CodecInfo(
            name = info.name,
            mime = mime,
            maxWidth = maxW,
            maxHeight = maxH,
            widthAlignment = video.widthAlignment.coerceAtLeast(1),
            heightAlignment = video.heightAlignment.coerceAtLeast(1),
            maxFps = maxFps,
            cbrSupported = cbr
        )
    }
}

/** Policy pixel cap shared with [com.dutoo.dutoo.cast.CastEncodePlan.DEFAULT_PIXEL_CAP]. */
internal object CastEncodePixelCap {
    const val POLICY_CAP: Long = 2_073_600L
}
