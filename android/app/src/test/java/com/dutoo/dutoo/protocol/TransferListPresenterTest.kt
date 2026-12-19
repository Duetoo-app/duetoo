package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.protocol.FileDropTargetsPresenter.DeviceDropTarget
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TransferListPresenterTest {
    @Test
    fun rowsAndTargets() {
        val snap = TransferSnapshot(
            transferId = ByteArray(16) { 1 },
            streamId = 2,
            sanitizedName = "a.pdf",
            fileSize = 100,
            bytesTransferred = 50,
            state = TransferState.Transferring,
            direction = ControlPolicyDirection.INBOUND,
            batchIndex = 0,
            batchCount = 1
        )
        val rows = TransferListPresenter.rows(listOf(snap), speedBytesPerSec = 2_000_000.0)
        assertEquals(0.5, rows.first().progress, 0.001)
        assertTrue(rows.first().subtitle.contains("MB/s"))

        val targets = FileDropTargetsPresenter.rows(
            listOf(
                DeviceDropTarget(byteArrayOf(1), "MatePad", true, true),
                DeviceDropTarget(byteArrayOf(2), "realme", true, true),
                DeviceDropTarget(byteArrayOf(3), "Old", false, true)
            )
        )
        assertEquals("All devices", targets.first().title)
        assertTrue(targets.any { it.detail.contains("Update Duetoo") })
    }
}
