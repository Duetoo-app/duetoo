package com.dutoo.dutoo

/**
 * Android link liveness watchdog (FR-020-20, FR-020-21).
 *
 * Arms only after the first keepalive byte is seen, so a host that never
 * sends keepalives is never killed on an idle Mirror. Trips after [timeoutMs]
 * of silence once armed.
 */
class LinkWatchdog(
    private val timeoutMs: Long = TIMEOUT_MS
) {
    private var armed = false
    private var lastByteAtMs: Long? = null

    val isArmed: Boolean get() = armed

    /** Any received byte resets the silence clock; the first keepalive arms. */
    fun onByteReceived(nowMs: Long, isKeepalive: Boolean = false) {
        lastByteAtMs = nowMs
        if (isKeepalive) armed = true
    }

    /** True when armed and silence has exceeded [timeoutMs]. */
    fun isTimedOut(nowMs: Long): Boolean {
        if (!armed) return false
        val last = lastByteAtMs ?: return false
        return nowMs - last >= timeoutMs
    }

    fun reset() {
        armed = false
        lastByteAtMs = null
    }

    companion object {
        const val TIMEOUT_MS = 7_000L
    }
}
