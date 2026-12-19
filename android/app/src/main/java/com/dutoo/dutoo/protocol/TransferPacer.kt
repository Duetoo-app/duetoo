package com.dutoo.dutoo.protocol

/** Mac sender back-off when video looks unhealthy (Spec 021 section 4.4). */
data class TransferPacer(
    var pauseUntilMs: Long = 0,
    var currentPauseMs: Int = 1_000,
    var healthySinceMs: Long? = null
) {
    /** Whether a DATA send is allowed at [now]. */
    fun allowSend(now: Long, videoUnhealthy: Boolean): Boolean {
        if (videoUnhealthy) {
            healthySinceMs = null
            if (now >= pauseUntilMs) {
                pauseUntilMs = now + currentPauseMs
                currentPauseMs = minOf(currentPauseMs * 2, 4_000)
            }
            return false
        }
        if (now < pauseUntilMs) return false
        if (healthySinceMs == null) healthySinceMs = now
        val since = healthySinceMs
        if (since != null && now - since >= 3_000) {
            currentPauseMs = 1_000
        }
        return true
    }
}

/** Round-robin fairness: at most one bulk record across devices at a time. */
class BulkRoundRobin {
    private val order = ArrayList<ByteArray>()
    var lastGranted: ByteArray? = null
        private set

    fun register(deviceId: ByteArray) {
        if (order.none { it.contentEquals(deviceId) }) {
            order.add(deviceId.copyOf())
        }
    }

    fun unregister(deviceId: ByteArray) {
        order.removeAll { it.contentEquals(deviceId) }
        if (lastGranted?.contentEquals(deviceId) == true) {
            lastGranted = null
        }
    }

    fun next(ready: (ByteArray) -> Boolean): ByteArray? {
        if (order.isEmpty()) return null
        val start = lastGranted?.let { granted ->
            order.indexOfFirst { it.contentEquals(granted) }.let { idx ->
                if (idx < 0) 0 else idx + 1
            }
        } ?: 0
        for (offset in order.indices) {
            val index = (start + offset) % order.size
            val device = order[index]
            if (ready(device)) {
                lastGranted = device
                return device
            }
        }
        return null
    }
}
