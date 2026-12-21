@file:Suppress("LongParameterList", "ReturnCount")

package com.dutoo.dutoo.protocol

/**
 * Android focus-read policy (Spec 022 FR-022-25 / T-22-12).
 * Read only on focus gained or while focused; description-first; at most once/sec.
 */
object ClipboardFocusPolicy {
    data class Decision(
        val readDescription: Boolean,
        val readContent: Boolean
    )

    fun decide(
        hasFocus: Boolean,
        focusGained: Boolean,
        lastReadAtMs: Long?,
        nowMs: Long,
        previousTimestampMs: Long?,
        currentTimestampMs: Long?,
        minIntervalMs: Long = ClipboardTiming.DEFAULTS.focusReadMinIntervalMs
    ): Decision {
        if (!hasFocus && !focusGained) {
            return Decision(readDescription = false, readContent = false)
        }
        if (lastReadAtMs != null && nowMs - lastReadAtMs < minIntervalMs) {
            return Decision(readDescription = false, readContent = false)
        }
        if (!focusGained && !hasFocus) {
            return Decision(readDescription = false, readContent = false)
        }
        // Description first.
        if (previousTimestampMs != null &&
            currentTimestampMs != null &&
            previousTimestampMs == currentTimestampMs
        ) {
            return Decision(readDescription = true, readContent = false)
        }
        return Decision(readDescription = true, readContent = true)
    }
}
