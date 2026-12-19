package com.dutoo.dutoo

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-K7 — arms after first keepalive; trips at 7 s silence. */
class LinkWatchdogTest {
    @Test
    fun unarmedNeverTimesOut() {
        val dog = LinkWatchdog()
        dog.onByteReceived(0L, isKeepalive = false)
        assertFalse(dog.isArmed)
        assertFalse(dog.isTimedOut(60_000L))
    }

    @Test
    fun armsOnKeepaliveAndTripsAtSevenSeconds() {
        val dog = LinkWatchdog()
        dog.onByteReceived(1_000L, isKeepalive = true)
        assertTrue(dog.isArmed)
        assertFalse(dog.isTimedOut(1_000L + 6_999L))
        assertTrue(dog.isTimedOut(1_000L + 7_000L))
    }

    @Test
    fun anyByteResetsSilenceOnceArmed() {
        val dog = LinkWatchdog()
        dog.onByteReceived(0L, isKeepalive = true)
        dog.onByteReceived(5_000L, isKeepalive = false)
        assertFalse(dog.isTimedOut(5_000L + 6_999L))
        assertTrue(dog.isTimedOut(5_000L + 7_000L))
    }

    @Test
    fun resetClearsArm() {
        val dog = LinkWatchdog()
        dog.onByteReceived(0L, isKeepalive = true)
        dog.reset()
        assertFalse(dog.isArmed)
        assertFalse(dog.isTimedOut(10_000L))
    }
}
