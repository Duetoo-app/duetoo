package com.dutoo.dutoo.protocol

/** Sender-side priority classes (Spec 029 section 2.10): P0 legacy control first, P4 bulk last. */
enum class SendClass { LEGACY_CONTROL, TOUCH, REALTIME, INTERACTIVE, BULK }

/** Tunables for the scheduler. Every value is `[TUNE]` pending hardware tests H-029-05, 15 and 16. */
data class SendSchedulerConfig(
    val highWaterBytes: Int = 128 * 1024,
    val maxBulkRecordBytes: Int = 32 * 1024,
    val interactiveGuardMs: Long = 100,
    val bulkStarvationMs: Long = 250,
    val bulkGuardRealtimeMaxWaitMs: Long = 50
)

/** One record waiting for the socket. `byteCount` is what it will occupy on the wire. */
class ScheduledSend(
    val id: Int,
    val sendClass: SendClass,
    val byteCount: Int,
    val enqueuedAt: Long,
    expiresAfter: Long? = null,
    val payload: ByteArray = ByteArray(0)
) {
    val expiresAt: Long? = expiresAfter?.let { enqueuedAt + it }
}

/**
 * Decides which waiting record is handed to the socket next.
 *
 * Sealing assigns the AEAD counter, so it must happen at dequeue and never at enqueue
 * (Spec 015 V7, V9). [drain] makes that the only way to turn an item into bytes.
 */
class SendScheduler(private val config: SendSchedulerConfig = SendSchedulerConfig()) {
    private val queues = SendClass.values().associateWith { ArrayDeque<ScheduledSend>() }
    private var lastInteractiveGuard: Long? = null
    private var lastBulkGuard: Long? = null

    /** Items dropped because they expired before they were sealed. */
    var expiredCount = 0
        private set

    val waitingCount: Int get() = queues.values.sumOf { it.size }
    val isEmpty: Boolean get() = waitingCount == 0

    /** Returns false for a bulk record larger than the cap (a feature bug, never sent). */
    fun enqueue(item: ScheduledSend): Boolean {
        if (item.sendClass == SendClass.BULK && item.byteCount > config.maxBulkRecordBytes) return false
        queues.getValue(item.sendClass).addLast(item)
        return true
    }

    fun dequeue(now: Long, health: ControlLinkHealth, bulkTurn: (() -> Boolean)? = null): ScheduledSend? {
        purgeExpired(now)
        val urgent = pop(SendClass.LEGACY_CONTROL) ?: pop(SendClass.TOUCH)
        if (urgent != null) return urgent
        val realtimeHead = queues.getValue(SendClass.REALTIME).firstOrNull()
            ?: return pop(SendClass.INTERACTIVE) ?: takeBulk(health, bulkTurn)
        return dequeueUnderRealtime(now, realtimeHead, health, bulkTurn)
    }

    private fun dequeueUnderRealtime(
        now: Long,
        realtimeHead: ScheduledSend,
        health: ControlLinkHealth,
        bulkTurn: (() -> Boolean)?
    ): ScheduledSend? {
        if (interactiveGuardOpen(now)) {
            lastInteractiveGuard = now
            return pop(SendClass.INTERACTIVE)
        }
        val guardedBulk = if (bulkGuardOpen(now, realtimeHead)) takeBulk(health, bulkTurn) else null
        if (guardedBulk != null) {
            lastBulkGuard = now
            return guardedBulk
        }
        return pop(SendClass.REALTIME)
    }

    /** Dequeues and seals in one step so counter order equals wire order. */
    fun <T : Any> drain(
        now: Long,
        health: ControlLinkHealth,
        limit: Int = Int.MAX_VALUE,
        bulkTurn: (() -> Boolean)? = null,
        seal: (ScheduledSend) -> T?
    ): List<T> {
        val sealed = ArrayList<T>()
        while (sealed.size < limit) {
            val next = dequeue(now, health, bulkTurn) ?: break
            seal(next)?.let(sealed::add)
        }
        return sealed
    }

    private fun pop(sendClass: SendClass): ScheduledSend? = queues.getValue(sendClass).removeFirstOrNull()

    private fun purgeExpired(now: Long) {
        for (queue in queues.values) {
            val before = queue.size
            queue.removeAll { item -> item.expiresAt?.let { now >= it } ?: false }
            expiredCount += before - queue.size
        }
    }

    private fun interactiveGuardOpen(now: Long): Boolean {
        val head = queues.getValue(SendClass.INTERACTIVE).firstOrNull() ?: return false
        val last = lastInteractiveGuard
        return now - head.enqueuedAt >= config.interactiveGuardMs &&
            (last == null || now - last >= config.interactiveGuardMs)
    }

    private fun bulkGuardOpen(now: Long, realtimeHead: ScheduledSend): Boolean {
        val head = queues.getValue(SendClass.BULK).firstOrNull() ?: return false
        val last = lastBulkGuard
        return now - head.enqueuedAt >= config.bulkStarvationMs &&
            now - realtimeHead.enqueuedAt <= config.bulkGuardRealtimeMaxWaitMs &&
            (last == null || now - last >= config.bulkStarvationMs)
    }

    private fun takeBulk(health: ControlLinkHealth, bulkTurn: (() -> Boolean)?): ScheduledSend? {
        val videoAge = health.oldestUnconfirmedVideoSendAge
        val allowed = queues.getValue(SendClass.BULK).isNotEmpty() &&
            health.bytesInFlight < config.highWaterBytes &&
            (videoAge == null || videoAge < health.videoStallThreshold) &&
            (bulkTurn?.invoke() ?: true)
        return if (allowed) pop(SendClass.BULK) else null
    }
}

/** Maps a message to its scheduling class (Spec 029 section 2.10, "Class of a CTRL message"). */
object SendClassifier {
    fun classify(
        message: ControlMessage,
        priority: ControlPriority?,
        streamClass: SendClass?,
        realtimeStreamOpen: Boolean
    ): SendClass = when {
        message.capabilityId == ControlCapabilityId.CORE -> classifyCore(message, streamClass, realtimeStreamOpen)
        message.flags and ControlFlags.REALTIME != 0 && priority == ControlPriority.REALTIME -> SendClass.REALTIME
        message.flags and ControlFlags.FLOW_CONTROLLED != 0 -> SendClass.BULK
        message.flags and ControlFlags.END_STREAM != 0 &&
            (priority == ControlPriority.BULK || streamClass == SendClass.BULK) -> SendClass.BULK
        else -> SendClass.INTERACTIVE
    }

    private fun classifyCore(
        message: ControlMessage,
        streamClass: SendClass?,
        realtimeStreamOpen: Boolean
    ): SendClass = when {
        message.messageType == CoreMessageType.CREDIT && message.streamId == 0L ->
            if (realtimeStreamOpen) SendClass.REALTIME else SendClass.INTERACTIVE
        message.messageType in STREAM_BOUND && message.streamId != 0L -> streamClass ?: SendClass.INTERACTIVE
        else -> SendClass.INTERACTIVE
    }

    private val STREAM_BOUND = setOf(
        CoreMessageType.CREDIT,
        CoreMessageType.STREAM_RESET,
        CoreMessageType.STREAM_CLOSE,
        CoreMessageType.ERROR
    )
}
