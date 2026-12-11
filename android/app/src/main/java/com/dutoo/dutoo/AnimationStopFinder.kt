package com.dutoo.dutoo

/**
 * Finds where the delivered lockup GIF should stop for a one-shot home intro:
 * the last frame of the connected hold, before the loop returns to the start.
 *
 * [scoresToStatic] is a per-frame distance to the static lockup (lower = closer).
 * The stop index is the right edge of the plateau around the global minimum.
 */
object AnimationStopFinder {
    const val DEFAULT_PLATEAU_EPSILON = 0.5
    const val DEFAULT_SEAMLESS_THRESHOLD = 1.0

    fun stopFrameIndex(
        scoresToStatic: DoubleArray,
        plateauEpsilon: Double = DEFAULT_PLATEAU_EPSILON
    ): Int {
        require(scoresToStatic.isNotEmpty()) { "scores must not be empty" }
        var best = 0
        var minScore = scoresToStatic[0]
        for (i in 1 until scoresToStatic.size) {
            if (scoresToStatic[i] < minScore) {
                minScore = scoresToStatic[i]
                best = i
            }
        }
        var left = best
        while (left > 0 && scoresToStatic[left - 1] <= minScore + plateauEpsilon) {
            left -= 1
        }
        var right = best
        while (
            right < scoresToStatic.lastIndex &&
            scoresToStatic[right + 1] <= minScore + plateauEpsilon
        ) {
            right += 1
        }
        return right
    }

    fun shouldCrossfadeToStatic(
        holdFrameScore: Double,
        seamlessThreshold: Double = DEFAULT_SEAMLESS_THRESHOLD
    ): Boolean = holdFrameScore > seamlessThreshold
}
