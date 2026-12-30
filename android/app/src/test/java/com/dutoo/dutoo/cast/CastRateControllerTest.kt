package com.dutoo.dutoo.cast

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-24-09 — rate control steps and floor. */
class CastRateControllerTest {

    @Test
    fun threeDropsInFiveSecondsLowersBy25Percent() {
        val rc = CastRateController(targetBps = 8_000_000)
        rc.onDrop(0L)
        rc.onDrop(100L)
        val d = rc.onDrop(200L)
        assertTrue(d.changed)
        assertEquals(6_000_000, d.bitrateBps)
    }

    @Test
    fun floorIsTwoMbps() {
        val rc = CastRateController(targetBps = 2_500_000)
        rc.onDrop(0L)
        rc.onDrop(1L)
        val d = rc.onDrop(2L)
        assertEquals(2_000_000, d.bitrateBps)
        rc.onDrop(10L)
        rc.onDrop(11L)
        val again = rc.onDrop(12L)
        assertEquals(2_000_000, again.bitrateBps)
        assertFalse(again.changed)
    }

    @Test
    fun raisesTenPercentAfterFifteenQuietSeconds() {
        val rc = CastRateController(targetBps = 8_000_000)
        rc.onDrop(0L)
        rc.onDrop(1L)
        rc.onDrop(2L)
        assertEquals(6_000_000, rc.bitrateBps)
        val raised = rc.tick(15_000L + 2L)
        assertTrue(raised.changed)
        assertEquals(6_600_000, raised.bitrateBps)
    }

    @Test
    fun statsBacklogLowersEarly() {
        val rc = CastRateController(targetBps = 8_000_000)
        val d = rc.onStats(decodeBacklogMs = 200, nowMs = 0L)
        assertTrue(d.changed)
        assertEquals(6_000_000, d.bitrateBps)
    }
}
