package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class FileBatchTest {
    @Test
    fun batchRules() {
        val tracker = FileBatchTracker()
        val device = byteArrayOf(1)
        val batch = ByteArray(8) { 2 }
        val first = FileOffer(
            transferId = ByteArray(16) { 1 },
            batchId = batch,
            batchIndex = 0,
            batchCount = 2,
            batchTotalSize = 20,
            fileSize = 10,
            modifiedMillis = 0,
            hashAlgo = 1,
            flags = 0,
            name = "a",
            mime = ""
        )
        assertNull(tracker.validateOffer(device, first, 0))
        tracker.markAccepted(device, batch, 1)
        val second = first.copy(
            transferId = ByteArray(16) { 3 },
            batchIndex = 1,
            name = "b"
        )
        assertNull(tracker.validateOffer(device, second, 2))
        val badIndex = first.copy(
            transferId = ByteArray(16) { 4 },
            batchId = ByteArray(8) { 9 },
            batchIndex = 1,
            batchCount = 2,
            batchTotalSize = 10,
            fileSize = 5,
            name = "c"
        )
        assertEquals(FileTransferErrorCode.batchViolation, tracker.validateOffer(device, badIndex, 3))
    }
}
