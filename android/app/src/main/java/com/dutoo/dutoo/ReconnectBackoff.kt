package com.dutoo.dutoo

/**
 * Backoff schedule for auto-connect retries (FR-020-14).
 *
 * Steps: 1, 2, 4, 8, 15, 30, then 60 s, with ±20% jitter from [random01].
 */
object ReconnectBackoff {
    val STEPS_MS: LongArray = longArrayOf(
        1_000L,
        2_000L,
        4_000L,
        8_000L,
        15_000L,
        30_000L,
        60_000L
    )

    const val JITTER_FRACTION = 0.20
    const val RATE_LIMIT_FLOOR_MS = 60_000L
    const val MAX_FAILURES_BEFORE_HOLD = 8

    /**
     * Delay for zero-based [attempt] index. [random01] must be in `[0, 1]`.
     * [floorMs] raises the delay (used for rate-limited / busy).
     */
    fun delayMs(attempt: Int, random01: Double, floorMs: Long = 0L): Long {
        require(random01 in 0.0..1.0) { "random01 must be in [0, 1]" }
        val index = attempt.coerceIn(0, STEPS_MS.lastIndex)
        val base = STEPS_MS[index]
        val jitterSpan = base * JITTER_FRACTION
        val jittered = (base - jitterSpan + random01 * (2.0 * jitterSpan)).toLong()
        return maxOf(jittered, floorMs)
    }
}
