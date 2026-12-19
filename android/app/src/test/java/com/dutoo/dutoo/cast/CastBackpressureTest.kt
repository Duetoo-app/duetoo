package com.dutoo.dutoo.cast

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-24-09 — drop-to-key and stall. */
class CastBackpressureTest {

    private fun frame(
        key: Boolean,
        at: Long,
        bytes: ByteArray = byteArrayOf(1)
    ) = CastBackpressure.QueuedFrame(key, at, bytes)

    @Test
    fun sendsImmediatelyWhenQueueEmptyAndHasCredit() {
        val bp = CastBackpressure()
        val d = bp.offer(frame(false, 0L), nowMs = 0L, hasCredit = true)
        assertTrue(d is CastBackpressure.Decision.Send)
    }

    @Test
    fun dropsWholeQueueToNextKeyWhenOverCount() {
        val bp = CastBackpressure(maxQueuedFrames = 2)
        // Without credit, frames fill the queue instead of sending.
        assertTrue(
            bp.offer(frame(false, 0L), 0L, false)
                is CastBackpressure.Decision.Enqueue
        )
        assertTrue(
            bp.offer(frame(false, 10L), 10L, false)
                is CastBackpressure.Decision.Enqueue
        )
        val third = bp.offer(frame(false, 20L), 20L, false)
        assertTrue(third is CastBackpressure.Decision.DropToKey)
        val drop = third as CastBackpressure.Decision.DropToKey
        assertTrue(drop.requestSync)
        assertTrue(bp.isAwaitingKey)
        assertEquals(0, bp.queuedCount)

        val held = bp.offer(frame(false, 30L), 30L, true)
        assertEquals(CastBackpressure.Decision.HoldForKey, held)
        val key = bp.offer(frame(true, 40L), 40L, true)
        assertTrue(key is CastBackpressure.Decision.Send)
        assertFalse(bp.isAwaitingKey)
    }

    @Test
    fun syncRequestRateLimitedTo500ms() {
        val bp = CastBackpressure(maxQueuedFrames = 1)
        bp.offer(frame(false, 0L), 0L, false)
        val first = bp.offer(frame(false, 1L), 1L, false)
            as CastBackpressure.Decision.DropToKey
        assertTrue(first.requestSync)
        // Still awaiting key: non-key frames are held, not re-requested.
        val held = bp.offer(frame(false, 100L), 100L, false)
        assertEquals(CastBackpressure.Decision.HoldForKey, held)
        // Key clears awaiting; next overflow within 500 ms suppresses sync.
        bp.offer(frame(true, 200L), 200L, false)
        val second = bp.offer(frame(false, 210L), 210L, false)
            as CastBackpressure.Decision.DropToKey
        assertFalse(second.requestSync)
        // After 500 ms the next drop may request again.
        bp.offer(frame(true, 800L), 800L, true)
        bp.offer(frame(false, 810L), 810L, false)
        val third = bp.offer(frame(false, 811L), 811L, false)
            as CastBackpressure.Decision.DropToKey
        assertTrue(third.requestSync)
    }

    @Test
    fun creditStarveThreeSecondsDropsToKey() {
        val bp = CastBackpressure()
        assertTrue(
            bp.offer(frame(false, 0L), 0L, false)
                is CastBackpressure.Decision.Enqueue
        )
        val starved = bp.offer(frame(false, 3_000L), 3_000L, false)
        assertTrue(starved is CastBackpressure.Decision.DropToKey)
    }

    @Test
    fun eightSecondStallWhileWaiting() {
        val bp = CastBackpressure()
        bp.onCreditExhausted(0L)
        bp.offer(frame(false, 0L), 0L, false)
        val stalled = bp.offer(frame(false, 8_000L), 8_000L, false)
        assertEquals(CastBackpressure.Decision.Stalled, stalled)
    }

    @Test
    fun ageOver200msDropsToKey() {
        val bp = CastBackpressure(maxQueuedFrames = 4, maxAgeMs = 200L)
        bp.offer(frame(false, 0L), 0L, false)
        val aged = bp.offer(frame(false, 201L), 201L, false)
        assertTrue(aged is CastBackpressure.Decision.DropToKey)
    }
}
