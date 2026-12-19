package com.dutoo.dutoo.protocol

/**
 * A flow-control window in body bytes (Spec 029 section 2.6).
 *
 * The receiver of a direction owns the window; the sender spends it with [consume] and
 * the receiver (or a `CREDIT` message) refills it with [grow].
 */
class CreditWindow(initial: Long) {
    var available: Long = minOf(initial, MAX_WINDOW)
        private set

    /** How many more bytes the window can take before it hits the ceiling. */
    val headroom: Long get() = MAX_WINDOW - available

    /** Spends credit; refuses (and changes nothing) when it would overdraw. */
    fun consume(bytes: Long): Boolean {
        val allowed = bytes <= available
        if (allowed) available -= bytes
        return allowed
    }

    /** Adds credit; refuses (and changes nothing) when it would overflow. */
    fun grow(bytes: Long): Boolean {
        val allowed = bytes <= headroom
        if (allowed) available += bytes
        return allowed
    }

    companion object {
        /** No window may exceed 2^31 - 1 bytes. */
        const val MAX_WINDOW = 0x7FFF_FFFFL
    }
}
