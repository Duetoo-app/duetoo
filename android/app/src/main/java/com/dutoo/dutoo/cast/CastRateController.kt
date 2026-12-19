package com.dutoo.dutoo.cast

/**
 * Sender bitrate adaptation (Spec 024 §3.6.6 / FR-024-24).
 *
 * ≥3 drops in 5 s → ×0.75 (floor 2 Mbps). 15 s without drops → +10%
 * toward target. High decode backlog from CAST_STATS can lower early.
 */
class CastRateController(
    private val targetBps: Int,
    private val floorBps: Int = 2_000_000,
    private val dropWindowMs: Long = 5_000L,
    private val dropThreshold: Int = 3,
    private val raiseIdleMs: Long = 15_000L,
    private val backlogTriggerMs: Int = 120
) {
    data class Decision(
        val bitrateBps: Int,
        val changed: Boolean
    )

    private var currentBps = targetBps
    private val dropTimes = ArrayDeque<Long>()
    private var lastDropMs: Long = Long.MIN_VALUE / 2
    private var lastChangeMs: Long = 0L

    val bitrateBps: Int get() = currentBps

    fun onDrop(nowMs: Long): Decision {
        dropTimes.addLast(nowMs)
        lastDropMs = nowMs
        prune(nowMs)
        if (dropTimes.size >= dropThreshold) {
            return lower(nowMs)
        }
        return Decision(currentBps, changed = false)
    }

    fun onStats(decodeBacklogMs: Int, nowMs: Long): Decision {
        if (decodeBacklogMs >= backlogTriggerMs) {
            return lower(nowMs)
        }
        return tick(nowMs)
    }

    fun tick(nowMs: Long): Decision {
        prune(nowMs)
        if (dropTimes.isEmpty() &&
            nowMs - lastDropMs >= raiseIdleMs &&
            currentBps < targetBps
        ) {
            val raised = minOf(
                targetBps,
                (currentBps * 1.10).toInt()
            )
            if (raised != currentBps) {
                currentBps = raised
                lastChangeMs = nowMs
                return Decision(currentBps, changed = true)
            }
        }
        return Decision(currentBps, changed = false)
    }

    private fun lower(nowMs: Long): Decision {
        val next = maxOf(floorBps, (currentBps * 0.75).toInt())
        if (next == currentBps) {
            return Decision(currentBps, changed = false)
        }
        currentBps = next
        lastChangeMs = nowMs
        dropTimes.clear()
        return Decision(currentBps, changed = true)
    }

    private fun prune(nowMs: Long) {
        while (dropTimes.isNotEmpty() &&
            nowMs - dropTimes.first() > dropWindowMs
        ) {
            dropTimes.removeFirst()
        }
    }
}
