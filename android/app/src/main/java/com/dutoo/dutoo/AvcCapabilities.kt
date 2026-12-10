package com.dutoo.dutoo

import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat

/**
 * H.264 profiles the device decoder actually advertises, in profile_idc form.
 * Empty is valid: the Mac then falls back to Baseline.
 */
object AvcCapabilities {
    fun decoderProfiles(): List<AvcProfile> {
        val codecs = MediaCodecList(MediaCodecList.REGULAR_CODECS)
        val found = LinkedHashMap<Pair<Int, Int>, AvcProfile>()
        for (info in codecs.codecInfos) {
            if (info.isEncoder) continue
            val capabilities = capabilitiesFor(info) ?: continue
            for (entry in capabilities.profileLevels) {
                val profile = AvcProfileMap.profileIdc(entry.profile) ?: continue
                val level = AvcProfileMap.levelIdc(entry.level)
                found[profile to level] = AvcProfile(profile, level)
            }
        }
        return found.values.toList()
    }

    private fun capabilitiesFor(info: MediaCodecInfo): MediaCodecInfo.CodecCapabilities? {
        return try {
            info.getCapabilitiesForType(MediaFormat.MIMETYPE_VIDEO_AVC)
        } catch (_: IllegalArgumentException) {
            null
        }
    }
}
