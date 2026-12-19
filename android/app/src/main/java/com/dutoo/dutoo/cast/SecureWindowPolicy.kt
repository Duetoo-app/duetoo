package com.dutoo.dutoo.cast

/**
 * Which Duetoo screens set FLAG_SECURE during a cast (Spec 024 §3.6.10).
 */
object SecureWindowPolicy {
    enum class Screen {
        HOME,
        DISPLAY,
        PAIRING_OVERLAY,
        QR_SCANNER,
        SETUP
    }

    /**
     * Pairing overlay and QR scanner are always secured so a SAS / QR
     * never relays through a cast. [castActive] is part of the seam for
     * screens that may only lock while sharing; it never relaxes the
     * always-secure screens.
     */
    @Suppress("UNUSED_PARAMETER")
    fun shouldSecure(screen: Screen, castActive: Boolean): Boolean {
        return when (screen) {
            Screen.PAIRING_OVERLAY,
            Screen.QR_SCANNER -> true
            Screen.HOME,
            Screen.DISPLAY,
            Screen.SETUP -> false
        }
    }
}
