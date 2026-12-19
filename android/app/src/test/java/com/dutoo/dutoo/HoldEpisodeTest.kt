package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HoldEpisodeTest {
    @Test
    fun hostAbsentSixtySecondsStartsNewEpisode() {
        var now = 0L
        val episode = HoldEpisode(clock = { now })
        episode.onProcessStart()
        val first = episode.currentEpisodeId()
        episode.onHostSeen("aa", now = 0L)
        now = 60_000L
        episode.onHostAbsentTick(now)
        assertTrue(episode.currentEpisodeId() > first)
        assertFalse(episode.isHeld("aa"))
    }

    @Test
    fun networkChangeClearsTransientHolds() {
        val episode = HoldEpisode(clock = { 1L })
        episode.onProcessStart()
        episode.hold("aa", ConnectOutcome.HoldReason.UserDisconnected)
        episode.markNeedsPairing("bb", persist = true)
        episode.onNetworkChanged("net-2")
        assertFalse(episode.isHeld("aa"))
        assertTrue(episode.needsPairing("bb"))
    }

    @Test
    fun clearNeedsPairingRemovesFlag() {
        val episode = HoldEpisode(clock = { 1L })
        episode.markNeedsPairing("aa", persist = true)
        episode.clearNeedsPairing("aa")
        assertFalse(episode.needsPairing("aa"))
        assertFalse(episode.isHeld("aa"))
    }

    @Test
    fun failureCountTracksAndResets() {
        val episode = HoldEpisode(clock = { 1L })
        assertEquals(1, episode.recordFailure("aa"))
        assertEquals(2, episode.recordFailure("aa"))
        assertEquals(2, episode.failureCount("aa"))
        episode.resetFailures("aa")
        assertEquals(0, episode.failureCount("aa"))
    }

    @Test
    fun oneShotMarksUsed() {
        val episode = HoldEpisode(clock = { 1L })
        assertFalse(episode.oneShotUsed("aa"))
        episode.markOneShotUsed("aa")
        assertTrue(episode.oneShotUsed("aa"))
        episode.clearHold("aa")
        assertFalse(episode.oneShotUsed("aa"))
    }
}
