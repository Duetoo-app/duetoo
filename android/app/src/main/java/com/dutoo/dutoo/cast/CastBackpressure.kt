@file:Suppress("ReturnCount")

package com.dutoo.dutoo.cast

/**
 * Cast sender drop / stall policy (Spec 024 §3.6.6 / FR-024-24).
 *
 * Never drops a lone P-frame: when the queue or credit budget breaks,
 * drop everything queued and wait for the next KEY.
 */
class CastBackpressure(
    private val maxQueuedFrames: Int = 2,
    private val maxAgeMs: Long = 200L,
    private val creditStarveMs: Long = 3_000L,
    private val stallMs: Long = 8_000L,
    private val syncRequestMinIntervalMs: Long = 500L
) {
    data class QueuedFrame(
        val isKey: Boolean,
        val enqueuedAtMs: Long,
        val payload: ByteArray
    )

    sealed class Decision {
        data class Enqueue(val frame: QueuedFrame) : Decision()
        data class Send(val frame: QueuedFrame) : Decision()
        data class DropToKey(
            val droppedCount: Int,
            val requestSync: Boolean
        ) : Decision()
        object HoldForKey : Decision()
        object Stalled : Decision()
        object Ignore : Decision()
    }

    private val queue = ArrayDeque<QueuedFrame>()
    private var awaitingKey = false
    private var creditExhaustedSinceMs: Long? = null
    private var lastSyncRequestMs: Long = -syncRequestMinIntervalMs
    private var dropEvents = 0

    val queuedCount: Int get() = queue.size
    val isAwaitingKey: Boolean get() = awaitingKey
    val dropEventCount: Int get() = dropEvents

    fun onCreditAvailable() {
        creditExhaustedSinceMs = null
    }

    fun onCreditExhausted(nowMs: Long) {
        if (creditExhaustedSinceMs == null) {
            creditExhaustedSinceMs = nowMs
        }
    }

    fun offer(frame: QueuedFrame, nowMs: Long, hasCredit: Boolean): Decision {
        if (!hasCredit) onCreditExhausted(nowMs) else onCreditAvailable()

        val starvedFor = creditExhaustedSinceMs?.let { nowMs - it } ?: 0L
        if (starvedFor >= stallMs &&
            (queue.isNotEmpty() || awaitingKey)
        ) {
            return Decision.Stalled
        }

        if (awaitingKey) {
            if (!frame.isKey) return Decision.HoldForKey
            awaitingKey = false
            queue.clear()
            return if (hasCredit) {
                Decision.Send(frame)
            } else {
                queue.addLast(frame)
                Decision.Enqueue(frame)
            }
        }

        val ageExceeded = queue.any { nowMs - it.enqueuedAtMs > maxAgeMs }
        val countExceeded = queue.size >= maxQueuedFrames
        val creditStarved = starvedFor >= creditStarveMs
        if (countExceeded || ageExceeded || creditStarved) {
            return dropToKey(nowMs)
        }

        if (queue.isEmpty() && hasCredit) {
            return Decision.Send(frame)
        }
        queue.addLast(frame)
        return Decision.Enqueue(frame)
    }

    fun pollSend(nowMs: Long, hasCredit: Boolean): Decision {
        if (!hasCredit) {
            onCreditExhausted(nowMs)
            val starvedFor = nowMs - (creditExhaustedSinceMs ?: nowMs)
            if (starvedFor >= stallMs && queue.isNotEmpty()) {
                return Decision.Stalled
            }
            if (starvedFor >= creditStarveMs && queue.isNotEmpty()) {
                return dropToKey(nowMs)
            }
            return Decision.Ignore
        }
        onCreditAvailable()
        if (awaitingKey || queue.isEmpty()) return Decision.Ignore
        val next = queue.removeFirst()
        return Decision.Send(next)
    }

    fun noteKeySent() {
        awaitingKey = false
    }

    private fun dropToKey(nowMs: Long): Decision {
        val dropped = queue.count { !it.isKey }
        queue.clear()
        awaitingKey = true
        dropEvents += 1
        val request = nowMs - lastSyncRequestMs >= syncRequestMinIntervalMs
        if (request) lastSyncRequestMs = nowMs
        return Decision.DropToKey(dropped, request)
    }
}
