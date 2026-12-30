package com.dutoo.dutoo.protocol

/** What a send handed to the socket is, for in-flight accounting. */
enum class SendKind { VIDEO, BULK, OTHER }

/** Read-only view of the send accounting; the only input to [ControlLinkHealth]. */
interface LinkAccounting {
    val bytesInFlight: Int
    val bulkBytesInFlight: Int
    fun oldestUnconfirmedVideoSendAge(now: Long): Long?
    fun writerQueueAge(now: Long): Long?
}

/** Snapshot a feature pacer reads through `context.linkHealth`. Ages are milliseconds. */
data class ControlLinkHealth(
    val oldestUnconfirmedVideoSendAge: Long?,
    val bytesInFlight: Int,
    val bulkBytesInFlight: Int,
    val writerQueueAge: Long?,
    val videoStallThreshold: Long
) {
    companion object {
        const val DEFAULT_VIDEO_STALL_THRESHOLD = 500L

        val IDLE = ControlLinkHealth(null, 0, 0, null, DEFAULT_VIDEO_STALL_THRESHOLD)

        fun from(
            accounting: LinkAccounting,
            now: Long,
            videoStallThreshold: Long = DEFAULT_VIDEO_STALL_THRESHOLD
        ) = ControlLinkHealth(
            accounting.oldestUnconfirmedVideoSendAge(now),
            accounting.bytesInFlight,
            accounting.bulkBytesInFlight,
            accounting.writerQueueAge(now),
            videoStallThreshold
        )
    }
}

/**
 * Tracks bytes handed to the socket and not yet confirmed, plus the unwritten-record
 * queue. Not thread-safe; the owner serializes calls.
 */
class SendAccountingLedger : LinkAccounting {
    private class Entry(val bytes: Int, val kind: SendKind, val handedOffAt: Long)

    private val inFlight = HashMap<Long, Entry>()
    private val queued = HashMap<Long, Long>()
    private var nextToken = 1L

    override val bytesInFlight: Int get() = inFlight.values.sumOf { it.bytes }

    override val bulkBytesInFlight: Int
        get() = inFlight.values.filter { it.kind == SendKind.BULK }.sumOf { it.bytes }

    override fun oldestUnconfirmedVideoSendAge(now: Long): Long? =
        inFlight.values.filter { it.kind == SendKind.VIDEO }.minOfOrNull { it.handedOffAt }?.let { now - it }

    override fun writerQueueAge(now: Long): Long? = queued.values.minOrNull()?.let { now - it }

    fun didHandOff(bytes: Int, kind: SendKind, now: Long): Long =
        allocateToken().also { inFlight[it] = Entry(bytes, kind, now) }

    fun didConfirm(token: Long) {
        inFlight.remove(token)
    }

    fun didQueue(now: Long): Long = allocateToken().also { queued[it] = now }

    fun didWrite(token: Long) {
        queued.remove(token)
    }

    private fun allocateToken(): Long = nextToken++
}
