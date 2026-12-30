@file:Suppress("Filename", "MatchingDeclarationName", "ReturnCount", "ComplexCondition")

package com.dutoo.dutoo.protocol

/** Batch-scoped consent tracking (Spec 021 section 3.4). */
class FileBatchTracker {
    data class OpenBatch(
        var batchId: ByteArray,
        var deviceId: ByteArray,
        var batchCount: Int,
        var batchTotalSize: Long,
        var nextIndex: Int,
        var runningSize: Long,
        var lastMessageMs: Long,
        var accepted: Boolean,
        var closed: Boolean
    )

    private val batches = HashMap<BatchKey, OpenBatch>()

    fun forgetExpired(now: Long) {
        val filtered = batches.filterValues { batch ->
            !batch.closed && now - batch.lastMessageMs < FileTransferLimits.batchForgetMs
        }
        batches.clear()
        batches.putAll(filtered)
    }

    fun clearSession() {
        batches.clear()
    }

    fun validateOffer(deviceId: ByteArray, offer: FileOffer, now: Long): Int? {
        forgetExpired(now)
        val key = key(deviceId, offer.batchId)
        val existing = batches[key]
        if (existing != null) {
            val batch = existing
            if (batch.closed || !batch.accepted) {
                return FileTransferErrorCode.batchViolation
            }
            if (offer.batchIndex != batch.nextIndex ||
                offer.batchIndex >= batch.batchCount ||
                offer.batchCount != batch.batchCount ||
                offer.batchTotalSize != batch.batchTotalSize
            ) {
                batch.closed = true
                return FileTransferErrorCode.batchViolation
            }
            val nextSize = batch.runningSize + offer.fileSize
            if (nextSize > batch.batchTotalSize) {
                batch.closed = true
                return FileTransferErrorCode.batchViolation
            }
            batch.nextIndex += 1
            batch.runningSize = nextSize
            batch.lastMessageMs = now
            if (batch.nextIndex >= batch.batchCount) batch.closed = true
            return null
        }
        if (offer.batchIndex != 0) {
            return FileTransferErrorCode.batchViolation
        }
        batches[key] = OpenBatch(
            batchId = offer.batchId,
            deviceId = deviceId,
            batchCount = offer.batchCount,
            batchTotalSize = offer.batchTotalSize,
            nextIndex = 1,
            runningSize = offer.fileSize,
            lastMessageMs = now,
            accepted = false,
            closed = false
        )
        return null
    }

    fun markAccepted(deviceId: ByteArray, batchId: ByteArray, now: Long) {
        batches[key(deviceId, batchId)]?.let { batch ->
            batch.accepted = true
            batch.lastMessageMs = now
        }
    }

    fun close(deviceId: ByteArray, batchId: ByteArray) {
        batches[key(deviceId, batchId)]?.closed = true
    }

    fun isAccepted(deviceId: ByteArray, batchId: ByteArray): Boolean {
        val batch = batches[key(deviceId, batchId)] ?: return false
        return batch.accepted && !batch.closed || batch.accepted
    }

    fun needsPrompt(deviceId: ByteArray, batchId: ByteArray): Boolean {
        val batch = batches[key(deviceId, batchId)] ?: return true
        return !batch.accepted
    }

    fun openBatch(deviceId: ByteArray, batchId: ByteArray): OpenBatch? =
        batches[key(deviceId, batchId)]

    private data class BatchKey(val deviceId: ByteArray, val batchId: ByteArray) {
        override fun equals(other: Any?): Boolean =
            other is BatchKey &&
                deviceId.contentEquals(other.deviceId) &&
                batchId.contentEquals(other.batchId)

        override fun hashCode(): Int = deviceId.contentHashCode() * 31 + batchId.contentHashCode()
    }

    private fun key(deviceId: ByteArray, batchId: ByteArray) = BatchKey(deviceId, batchId)
}
