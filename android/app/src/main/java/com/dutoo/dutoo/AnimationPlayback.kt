package com.dutoo.dutoo

/**
 * Playback bounds for the delivered home lockup GIF.
 *
 * Derived by brand/analyze_animation_stop.py from frame distances to the
 * static lockup (see brand/derived/animation-playback.json). Do not hand-edit
 * STOP_FRAME — re-run the analyzer after replacing brand/source/animation.gif.
 */
object AnimationPlayback {
    const val TOTAL_FRAMES: Int = 100
    const val STOP_FRAME: Int = 84
    const val frameCountThroughStop: Int = STOP_FRAME + 1
    const val PLAYBACK_END_MS: Int = 2130
    const val holdFrameScoreOnInk: Double = 0.249426
    const val TOTAL_DURATION_MS: Int = 2500

    /** Per-frame mean-abs RGB vs static after composite on #101114. */
    val deliveredOnInkScores: DoubleArray = doubleArrayOf(
        20.863163, 20.712500, 20.461876, 20.222466, 20.009583,
        19.805426, 19.602274, 19.209373, 18.849060, 18.543581,
        18.278000, 18.059658, 17.879772, 17.721382, 17.590252,
        17.484606, 17.398874, 17.323330, 17.259914, 17.210840,
        17.172594, 17.134182, 17.104019, 17.086403, 17.067503,
        17.051723, 17.037891, 17.026661, 17.018568, 17.012966,
        17.009764, 17.007421, 17.006468, 17.055603, 16.602493,
        15.436737, 13.954102, 12.328145, 10.744015, 9.249503,
        7.820019, 6.639275, 5.536833, 4.657205, 3.893933,
        3.201544, 2.644975, 2.416965, 2.299694, 2.120821,
        1.853832, 1.728495, 1.537268, 1.314827, 1.183318,
        1.062641, 0.996978, 0.964547, 0.936179, 0.749180,
        0.610111, 0.511638, 0.428980, 0.365024, 0.322623,
        0.290241, 0.269065, 0.260246, 0.253696, 0.250416,
        0.249659, 0.249426, 0.249426, 0.249426, 0.249426,
        0.249426, 0.249426, 0.249426, 0.249426, 0.249426,
        0.249426, 0.249426, 0.249426, 0.249426, 0.249426,
        10.094043, 15.956905, 18.824936, 20.183271, 20.617416,
        20.790754, 20.851889, 20.858477, 20.863539, 20.858555,
        20.865509, 20.867550, 20.868340, 20.862991, 20.863110
    )

    /** Cumulative start time (ms) for each GIF frame. */
    fun frameStartMs(index: Int, durationsMs: IntArray = DEFAULT_DURATIONS_MS): Int {
        require(index in durationsMs.indices)
        var t = 0
        for (i in 0 until index) t += durationsMs[i]
        return t
    }

    /**
     * Delivered GIF durations alternate 30/20 ms (sum 2500). Kept explicit so
     * Movie seeking and AnimationDrawable timing match the file.
     */
    val DEFAULT_DURATIONS_MS: IntArray = intArrayOf(
        30, 20, 30, 20, 30, 20, 30, 20, 30, 20,
        30, 20, 30, 20, 30, 20, 30, 20, 30, 20,
        30, 20, 30, 20, 30, 20, 30, 20, 30, 20,
        30, 20, 30, 20, 30, 20, 30, 20, 30, 20,
        30, 20, 30, 20, 30, 20, 30, 20, 30, 20,
        30, 20, 30, 20, 30, 20, 30, 20, 30, 20,
        30, 20, 30, 20, 30, 20, 30, 20, 30, 20,
        30, 20, 30, 20, 30, 20, 30, 20, 30, 20,
        30, 20, 30, 20, 30, 20, 30, 20, 30, 20,
        30, 20, 30, 20, 30, 20, 30, 20, 30, 20
    )
}
