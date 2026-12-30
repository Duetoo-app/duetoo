package com.dutoo.dutoo

import android.media.MediaCodecList
import android.media.MediaFormat

/** Adapter: probe MediaCodec for HEVC decode (Spec 016 Phase C). */
object HevcDecoderProbe {
    fun isAvailable(): Boolean {
        val codecs = MediaCodecList(MediaCodecList.REGULAR_CODECS)
        for (info in codecs.codecInfos) {
            if (info.isEncoder) continue
            try {
                info.getCapabilitiesForType(MediaFormat.MIMETYPE_VIDEO_HEVC)
                return true
            } catch (_: IllegalArgumentException) {
                // not HEVC
            }
        }
        return false
    }
}
