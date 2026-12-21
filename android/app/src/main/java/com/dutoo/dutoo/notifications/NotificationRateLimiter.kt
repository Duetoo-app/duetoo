@file:Suppress("LongParameterList", "ReturnCount")

package com.dutoo.dutoo.notifications

/**
 * Spec 023 §3.4 dedupe / coalescing / rate limits. All clocks come from [now]; never blocks.
 */
class NotificationRateLimiter(
    private val now: () -> Long,
    private val coalesceWindowMs: Long = 1_000,
    private val crossKeyWindowMs: Long = 2_000,
    private val perAppRatePerSec: Double = 2.0,
    private val perAppBurst: Double = 6.0,
    private val globalRatePerSec: Double = 5.0,
    private val globalBurst: Double = 20.0,
    private val maxTrackedIds: Int = 256
) {
    data class ContentFingerprint(
        val title: String,
        val text: String,
        val flags: Int
    )

    data class PendingUpdate(
        val notifId: Long,
        val packageName: String,
        val fingerprint: ContentFingerprint,
        val payload: ForwardPayload,
        val scheduledAtMs: Long
    )

    sealed class LimitDecision {
        data class Allow(val payload: ForwardPayload, val update: Boolean) : LimitDecision()
        data class Coalesce(val pending: PendingUpdate) : LimitDecision()
        data class Drop(val reason: DropReason) : LimitDecision()
    }

    private data class SentRecord(
        val fingerprint: ContentFingerprint,
        val packageName: String,
        val title: String,
        val text: String,
        val sentAtMs: Long
    )

    private data class Bucket(var tokens: Double, var updatedAtMs: Long)

    private val lastSent = LinkedHashMap<Long, SentRecord>(16, 0.75f, true)
    private val pendingById = HashMap<Long, PendingUpdate>()
    private val perApp = HashMap<String, Bucket>()
    private var global = Bucket(globalBurst, 0L)
    private val dropCounts = HashMap<DropReason, Int>()

    fun dropCount(reason: DropReason): Int = dropCounts[reason] ?: 0

    fun trackedCount(): Int = lastSent.size

    fun containsTracked(notifId: Long): Boolean = lastSent.containsKey(notifId)

    fun touchTracked(notifId: Long) {
        lastSent[notifId]
    }

    fun evictTracked(notifId: Long) {
        lastSent.remove(notifId)
        pendingById.remove(notifId)
    }

    fun rememberSent(notifId: Long, packageName: String, fingerprint: ContentFingerprint) {
        val t = now()
        lastSent[notifId] = SentRecord(
            fingerprint,
            packageName,
            fingerprint.title,
            fingerprint.text,
            t
        )
        trimTracked()
    }

    fun evaluatePost(notifId: Long, payload: ForwardPayload): LimitDecision {
        val t = now()
        val fingerprint = ContentFingerprint(payload.title, payload.text, payload.flags)
        val previous = lastSent[notifId]
        if (previous != null && previous.fingerprint == fingerprint) {
            return drop(DropReason.DUPLICATE)
        }

        if (previous == null) {
            val cross = lastSent.values.firstOrNull {
                it.packageName == payload.packageName &&
                    it.title == payload.title &&
                    it.text == payload.text &&
                    t - it.sentAtMs <= crossKeyWindowMs
            }
            if (cross != null) return drop(DropReason.DUPLICATE)
        }

        if (previous != null && t - previous.sentAtMs < coalesceWindowMs) {
            val pending = PendingUpdate(
                notifId,
                payload.packageName,
                fingerprint,
                payload,
                previous.sentAtMs + coalesceWindowMs
            )
            pendingById[notifId] = pending
            return LimitDecision.Coalesce(pending)
        }

        if (!consumeBuckets(payload.packageName, t)) {
            return drop(DropReason.RATE_LIMIT)
        }

        val update = previous != null
        rememberSent(notifId, payload.packageName, fingerprint)
        return LimitDecision.Allow(payload, update)
    }

    /** Trailing-edge flush of coalesced updates whose window has elapsed. */
    fun flush(nowMs: Long = now()): List<Pair<Long, ForwardPayload>> {
        val ready = pendingById.values.filter { nowMs >= it.scheduledAtMs }.toList()
        val out = ArrayList<Pair<Long, ForwardPayload>>()
        for (pending in ready) {
            pendingById.remove(pending.notifId)
            if (!consumeBuckets(pending.packageName, nowMs)) {
                count(DropReason.RATE_LIMIT)
                continue
            }
            rememberSent(pending.notifId, pending.packageName, pending.fingerprint)
            out += pending.notifId to pending.payload
        }
        return out
    }

    /** Removals are never dropped for the global bucket but stay within the tracked set. */
    fun allowRemove(notifId: Long): Boolean {
        if (!lastSent.containsKey(notifId) && !pendingById.containsKey(notifId)) return false
        pendingById.remove(notifId)
        return true
    }

    private fun consumeBuckets(packageName: String, t: Long): Boolean {
        refill(global, t, globalRatePerSec, globalBurst)
        val app = perApp.getOrPut(packageName) { Bucket(perAppBurst, t) }
        refill(app, t, perAppRatePerSec, perAppBurst)
        if (global.tokens < 1.0 || app.tokens < 1.0) return false
        global.tokens -= 1.0
        app.tokens -= 1.0
        return true
    }

    private fun refill(bucket: Bucket, t: Long, rate: Double, burst: Double) {
        if (bucket.updatedAtMs == 0L) {
            bucket.updatedAtMs = t
            bucket.tokens = burst
            return
        }
        val elapsed = (t - bucket.updatedAtMs).coerceAtLeast(0L) / 1_000.0
        bucket.tokens = (bucket.tokens + elapsed * rate).coerceAtMost(burst)
        bucket.updatedAtMs = t
    }

    private fun trimTracked() {
        while (lastSent.size > maxTrackedIds) {
            val oldest = lastSent.entries.iterator().next()
            lastSent.remove(oldest.key)
            pendingById.remove(oldest.key)
        }
    }

    private fun drop(reason: DropReason): LimitDecision {
        count(reason)
        return LimitDecision.Drop(reason)
    }

    private fun count(reason: DropReason) {
        dropCounts[reason] = (dropCounts[reason] ?: 0) + 1
    }
}
