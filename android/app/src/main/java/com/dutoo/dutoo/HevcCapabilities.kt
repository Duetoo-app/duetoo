package com.dutoo.dutoo

/**
 * Spec 016 Phase C — HELLO HEVC capability advertisement (pure).
 * Device probing lives in [HevcDecoderProbe] (adapter, not gated).
 */
object HevcCapabilities {
    /** HELLO profile entry when HEVC decode is available. */
    fun helloProfileOrNull(available: Boolean): AvcProfile? {
        return if (available) {
            AvcProfile(StreamCodecIds.HEVC_PROFILE_IDC, 1)
        } else {
            null
        }
    }
}
