package com.dutoo.dutoo.cast

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-24-19 — FLAG_SECURE policy. */
class SecureWindowPolicyTest {

    @Test
    fun pairingAndQrAlwaysSecure() {
        for (active in listOf(false, true)) {
            assertTrue(
                SecureWindowPolicy.shouldSecure(
                    SecureWindowPolicy.Screen.PAIRING_OVERLAY,
                    active
                )
            )
            assertTrue(
                SecureWindowPolicy.shouldSecure(
                    SecureWindowPolicy.Screen.QR_SCANNER,
                    active
                )
            )
        }
    }

    @Test
    fun otherScreensNotSecuredByDefault() {
        for (screen in listOf(
            SecureWindowPolicy.Screen.HOME,
            SecureWindowPolicy.Screen.DISPLAY,
            SecureWindowPolicy.Screen.SETUP
        )) {
            assertFalse(
                SecureWindowPolicy.shouldSecure(screen, castActive = true)
            )
            assertFalse(
                SecureWindowPolicy.shouldSecure(screen, castActive = false)
            )
        }
    }
}
