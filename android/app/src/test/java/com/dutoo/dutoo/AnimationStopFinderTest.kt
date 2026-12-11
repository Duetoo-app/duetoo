package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Stop-frame choice is derived from GIF frame distances to the static lockup
 * (mean absolute RGB after compositing both on #101114). See
 * brand/derived/animation-playback.json and brand/analyze_animation_stop.py.
 */
class AnimationStopFinderTest {
    @Test
    fun stopFrameIsEndOfConnectedHoldBeforeReturn() {
        val scores = AnimationPlayback.deliveredOnInkScores
        assertEquals(100, scores.size)
        assertEquals(84, AnimationStopFinder.stopFrameIndex(scores))
        assertEquals(
            AnimationPlayback.STOP_FRAME,
            AnimationStopFinder.stopFrameIndex(scores)
        )
    }

    @Test
    fun plateauEpsilonDoesNotAdvanceIntoReturnFrames() {
        val scores = AnimationPlayback.deliveredOnInkScores
        for (eps in listOf(0.05, 0.1, 0.25, 0.5, 1.0, 2.0)) {
            assertEquals(
                "eps=$eps",
                84,
                AnimationStopFinder.stopFrameIndex(scores, plateauEpsilon = eps)
            )
        }
    }

    @Test
    fun playbackUsesOnlyFramesThroughStop() {
        assertEquals(84, AnimationPlayback.STOP_FRAME)
        assertEquals(85, AnimationPlayback.frameCountThroughStop)
        assertEquals(2130, AnimationPlayback.PLAYBACK_END_MS)
        assertTrue(AnimationPlayback.STOP_FRAME < AnimationPlayback.TOTAL_FRAMES - 1)
        assertEquals(
            2100,
            AnimationPlayback.frameStartMs(AnimationPlayback.STOP_FRAME)
        )
        assertEquals(
            AnimationPlayback.PLAYBACK_END_MS,
            AnimationPlayback.frameStartMs(AnimationPlayback.STOP_FRAME) +
                AnimationPlayback.DEFAULT_DURATIONS_MS[AnimationPlayback.STOP_FRAME]
        )
    }

    @Test
    fun holdFrameIsSeamlessWithStaticSoSettleNeedsNoCrossfade() {
        // Frame 84 vs static on ink: mean abs ≈ 0.25 ≪ 1.0
        assertFalse(
            AnimationStopFinder.shouldCrossfadeToStatic(
                holdFrameScore = AnimationPlayback.holdFrameScoreOnInk
            )
        )
        assertEquals(
            BrandLockupSettle.SWAP,
            BrandLockup.settleMode(
                holdFrameScore = AnimationPlayback.holdFrameScoreOnInk
            )
        )
    }

    @Test
    fun largeHoldMismatchWouldRequestCrossfade() {
        assertTrue(AnimationStopFinder.shouldCrossfadeToStatic(holdFrameScore = 5.0))
        assertEquals(
            BrandLockupSettle.CROSSFADE,
            BrandLockup.settleMode(holdFrameScore = 5.0)
        )
    }

    @Test
    fun reducedMotionStillSkipsAnimation() {
        assertEquals(
            BrandLockupMode.STATIC,
            BrandLockup.modeFor(animatorDurationScale = 0f)
        )
    }
}
