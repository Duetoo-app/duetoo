package com.dutoo.dutoo

/**
 * Episode and hold bookkeeping for auto-connect (FR-020-11, FR-020-12).
 *
 * A new episode starts when the pinned host has been absent ≥ 60 s, the
 * default network id changes, or the process starts. Holds are in memory.
 */
class HoldEpisode(
    private val clock: () -> Long,
    private val hostAbsentMs: Long = HOST_ABSENT_MS
) {
    private var episodeId: Long = 0L
    private var networkId: String? = null
    private var hostLastSeenAt: Long? = null
    private val holds = mutableMapOf<String, ConnectOutcome.HoldReason>()
    private val needsPairing = mutableSetOf<String>()
    private val oneShotUsed = mutableSetOf<String>()
    private val failureCounts = mutableMapOf<String, Int>()

    fun currentEpisodeId(): Long = episodeId

    fun onProcessStart() {
        episodeId += 1
        clearTransient()
    }

    fun onNetworkChanged(newNetworkId: String?) {
        if (newNetworkId != networkId) {
            networkId = newNetworkId
            beginEpisode()
        }
    }

    fun onHostSeen(hostKey: String, now: Long = clock()) {
        val last = hostLastSeenAt
        if (last != null && now - last >= hostAbsentMs) {
            beginEpisode()
        }
        hostLastSeenAt = now
        failureCounts.remove(hostKey)
    }

    fun onHostAbsentTick(now: Long = clock()) {
        val last = hostLastSeenAt ?: return
        if (now - last >= hostAbsentMs) {
            beginEpisode()
            hostLastSeenAt = null
        }
    }

    fun hold(hostKey: String, reason: ConnectOutcome.HoldReason) {
        holds[hostKey] = reason
    }

    fun clearHold(hostKey: String) {
        holds.remove(hostKey)
        failureCounts.remove(hostKey)
        oneShotUsed.remove(hostKey)
    }

    fun holdReason(hostKey: String): ConnectOutcome.HoldReason? = holds[hostKey]

    fun isHeld(hostKey: String): Boolean = holds.containsKey(hostKey)

    fun markNeedsPairing(hostKey: String, persist: Boolean) {
        if (persist) needsPairing.add(hostKey)
        holds[hostKey] = ConnectOutcome.HoldReason.PairingDenied
        oneShotUsed.add(hostKey)
    }

    fun clearNeedsPairing(hostKey: String) {
        needsPairing.remove(hostKey)
        holds.remove(hostKey)
        oneShotUsed.remove(hostKey)
    }

    fun needsPairing(hostKey: String): Boolean = needsPairing.contains(hostKey)

    fun markOneShotUsed(hostKey: String) {
        oneShotUsed.add(hostKey)
    }

    fun oneShotUsed(hostKey: String): Boolean = oneShotUsed.contains(hostKey)

    fun recordFailure(hostKey: String): Int {
        val next = (failureCounts[hostKey] ?: 0) + 1
        failureCounts[hostKey] = next
        return next
    }

    fun failureCount(hostKey: String): Int = failureCounts[hostKey] ?: 0

    fun resetFailures(hostKey: String) {
        failureCounts.remove(hostKey)
    }

    private fun beginEpisode() {
        episodeId += 1
        clearTransient()
    }

    private fun clearTransient() {
        holds.clear()
        oneShotUsed.clear()
        failureCounts.clear()
        // needsPairing persists across episodes until a successful manual pair.
    }

    companion object {
        const val HOST_ABSENT_MS = 60_000L
    }
}
