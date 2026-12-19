package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Test

class FileTransferLimitsTest {
    @Test
    fun defaultsMatchFixture() {
        val limits = FileTransferVectors.limits
        assertEquals(FileTransferLimits.maxFileSize, limits.getLong("maxFileSize"))
        assertEquals(FileTransferLimits.maxBatchFiles, limits.ftInt("maxBatchFiles"))
        assertEquals(FileTransferLimits.maxBatchTotalSize, limits.getLong("maxBatchTotalSize"))
        assertEquals(FileTransferLimits.maxNameBytes, limits.ftInt("maxNameBytes"))
        assertEquals(FileTransferLimits.maxConcurrentIncoming, limits.ftInt("maxConcurrentIncoming"))
        assertEquals(FileTransferLimits.maxPendingOffers, limits.ftInt("maxPendingOffers"))
        assertEquals(FileTransferLimits.promptTimeoutMs, limits.ftInt("promptTimeoutMs"))
        assertEquals(FileTransferLimits.declineWindowMs, limits.ftInt("declineWindowMs"))
        assertEquals(FileTransferLimits.declinesBeforeBlock, limits.ftInt("declinesBeforeBlock"))
        assertEquals(FileTransferLimits.freeSpaceReserveMin, limits.getLong("freeSpaceReserveMin"))
        assertEquals(FileTransferLimits.freeSpaceReservePercent, limits.ftInt("freeSpaceReservePercent"))
        assertEquals(FileTransferLimits.journalTtlMs, limits.ftInt("journalTtlMs"))
        assertEquals(FileTransferLimits.chunkSize, limits.ftInt("chunkSize"))
        assertEquals(FileTransferLimits.readAheadChunks, limits.ftInt("readAheadChunks"))
        assertEquals(FileTransferLimits.streamWindowTopUp, limits.getLong("streamWindowTopUp"))
        assertEquals(FileTransferLimits.connectionWindowTopUp, limits.getLong("connectionWindowTopUp"))
        assertEquals(FileTransferLimits.maxInflightUnwritten, limits.ftInt("maxInflightUnwritten"))
        assertEquals(FileTransferLimits.batchForgetMs, limits.ftInt("batchForgetMs"))
    }

    @Test
    fun freeSpaceReserve() {
        val twoGiB = 2L * 1024 * 1024 * 1024
        assertEquals(
            FileTransferLimits.freeSpaceNeeded(twoGiB),
            twoGiB + twoGiB / 20
        )
        assertEquals(
            FileTransferLimits.freeSpaceNeeded(100L * 1024 * 1024),
            100L * 1024 * 1024 + 64L * 1024 * 1024
        )
    }
}
