package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-K2 — backoff schedule, jitter bounds, floor. */
class ReconnectBackoffTest {
    @Test
    fun stepsMatchSpec() {
        assertEquals(
            longArrayOf(1_000, 2_000, 4_000, 8_000, 15_000, 30_000, 60_000).toList(),
            ReconnectBackoff.STEPS_MS.toList()
        )
    }

    @Test
    fun midpointJitterIsBase() {
        assertEquals(1_000L, ReconnectBackoff.delayMs(0, random01 = 0.5))
        assertEquals(60_000L, ReconnectBackoff.delayMs(6, random01 = 0.5))
        assertEquals(60_000L, ReconnectBackoff.delayMs(99, random01 = 0.5))
    }

    @Test
    fun jitterStaysWithinTwentyPercent() {
        val base = 8_000L
        val low = ReconnectBackoff.delayMs(3, random01 = 0.0)
        val high = ReconnectBackoff.delayMs(3, random01 = 1.0)
        assertEquals((base * 0.8).toLong(), low)
        assertEquals((base * 1.2).toLong(), high)
        assertTrue(low < base && high > base)
    }

    @Test
    fun floorRaisesDelay() {
        assertEquals(
            60_000L,
            ReconnectBackoff.delayMs(0, random01 = 0.5, floorMs = 60_000L)
        )
    }

    @Test
    fun maxFailuresConstant() {
        assertEquals(8, ReconnectBackoff.MAX_FAILURES_BEFORE_HOLD)
    }
}
