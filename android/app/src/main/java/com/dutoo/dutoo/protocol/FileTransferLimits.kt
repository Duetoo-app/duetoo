package com.dutoo.dutoo.protocol

/** Tunable constants for Spec 021 file transfer (section 4.6). */
object FileTransferLimits {
    const val maxFileSize: Long = 4L * 1024 * 1024 * 1024
    const val maxBatchFiles = 100
    const val maxBatchTotalSize: Long = 16L * 1024 * 1024 * 1024
    const val maxNameBytes = 255
    const val maxMimeBytes = 127
    const val maxConcurrentIncoming = 1
    const val maxPendingOffers = 3
    const val promptTimeoutMs = 60_000
    const val declineWindowMs = 60_000
    const val declinesBeforeBlock = 3
    const val freeSpaceReserveMin: Long = 64L * 1024 * 1024
    const val freeSpaceReservePercent = 5
    const val journalTtlMs = 86_400_000
    const val chunkSize = 32_768

    /**
     * Largest chunk a sender reads per DATA record. A full [chunkSize] chunk plus the control
     * header, AEAD overhead and record prefix exceeds the scheduler's 32 KiB bulk record cap
     * and would be refused at enqueue. Receivers still accept [chunkSize].
     */
    const val senderChunkSize = 32_000
    const val readAheadChunks = 2
    const val streamWindowTopUp: Long = 512L * 1024
    const val connectionWindowTopUp: Long = 1024L * 1024
    const val maxInflightUnwritten = 1024 * 1024
    const val batchForgetMs = 600_000
    const val durableJournalIntervalBytes: Long = 4L * 1024 * 1024
    const val durableJournalIntervalMs = 2_000
    const val creditStallMs = 30_000
    const val maxUniqueSuffix = 999

    /** Bytes of free space the receiver needs before accepting [fileSize]. */
    fun freeSpaceNeeded(fileSize: Long): Long {
        val fivePercent = fileSize / 20
        val reserve = maxOf(fivePercent, freeSpaceReserveMin)
        return fileSize + reserve
    }
}
