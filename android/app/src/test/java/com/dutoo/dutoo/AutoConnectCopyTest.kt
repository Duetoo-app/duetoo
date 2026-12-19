package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class AutoConnectCopyTest {
    @Test
    fun statusStringsAreHostAgnostic() {
        assertEquals("Looking for Desk…", AutoConnectCopy.lookingFor("Desk"))
        assertEquals("Connecting to Desk…", AutoConnectCopy.connectingTo("Desk"))
        assertEquals("Desk is not nearby", AutoConnectCopy.notNearby("Desk"))
        assertEquals(
            "Desk needs to be paired again",
            AutoConnectCopy.needsPairing("Desk")
        )
        assertTrue(AutoConnectCopy.firstPairNotice("Desk").contains("Desk"))
        assertEquals(AutoConnectCopy.PAUSED, "Paused. Tap Connect to resume.")
        assertEquals(
            AutoConnectCopy.IDENTITY_MISMATCH,
            "This is not the host you paired with"
        )
        assertEquals(AutoConnectCopy.RECONNECTING, "Reconnecting…")
    }
}
