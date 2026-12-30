package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class FileTransferStateAndPresenterTest {
    private fun snap(
        state: TransferState,
        size: Long = 100L,
        transferred: Long = 50L,
        direction: ControlPolicyDirection = ControlPolicyDirection.INBOUND
    ) = TransferSnapshot(
        transferId = ByteArray(16) { 1 },
        streamId = 2L,
        sanitizedName = "doc.pdf",
        fileSize = size,
        bytesTransferred = transferred,
        state = state,
        direction = direction,
        batchIndex = 0,
        batchCount = 1
    )

    @Test
    fun transferSnapshotProgressEqualsAndHashCode() {
        val zeroDone = snap(TransferState.Completed, size = 0L, transferred = 0L)
        assertEquals(1.0, zeroDone.progress, 0.0001)
        val zeroPending = snap(TransferState.Interrupted, size = 0L, transferred = 0L)
        assertEquals(0.0, zeroPending.progress, 0.0001)

        val a = snap(TransferState.Transferring, size = 100L, transferred = 50L)
        val b = snap(TransferState.Transferring, size = 100L, transferred = 50L)
        val c = snap(TransferState.Completed, size = 100L, transferred = 100L)
        assertEquals(0.5, a.progress, 0.0001)
        assertEquals(a, b)
        assertEquals(a.hashCode(), b.hashCode())
        assertNotEquals(a, c)
        assertFalse(a.equals("other"))
    }

    @Test
    fun presenterAllStatesAndSpeedFormats() {
        val snapshots = listOf(
            snap(TransferState.Offered),
            snap(TransferState.AwaitingConsent),
            snap(TransferState.Accepted),
            snap(TransferState.Transferring),
            snap(TransferState.Verifying),
            snap(TransferState.Completed, direction = ControlPolicyDirection.INBOUND),
            snap(TransferState.Completed, direction = ControlPolicyDirection.OUTBOUND),
            snap(TransferState.Declined),
            snap(TransferState.Cancelled),
            snap(TransferState.Interrupted),
            snap(TransferState.Failed(FileTransferErrorCode.noSpace)),
            snap(TransferState.Failed(FileTransferErrorCode.fileTooLarge)),
            snap(TransferState.Failed(FileTransferErrorCode.hashMismatch)),
            snap(TransferState.Failed(FileTransferErrorCode.sizeMismatch)),
            snap(TransferState.Failed(FileTransferErrorCode.sourceUnavailable)),
            snap(TransferState.Failed(FileTransferErrorCode.ioError))
        )
        val rows = TransferListPresenter.rows(snapshots)
        assertEquals("Offered", rows[0].subtitle)
        assertEquals("Waiting…", rows[1].subtitle)
        assertEquals("Transferring…", rows[2].subtitle)
        assertEquals("Transferring…", rows[3].subtitle)
        assertEquals("Verifying…", rows[4].subtitle)
        assertEquals("Done", rows[5].subtitle)
        assertTrue(rows[5].canReveal)
        assertFalse(rows[6].canReveal)
        assertFalse(rows[5].canCancel)
        assertEquals("Declined", rows[7].subtitle)
        assertEquals("Cancelled", rows[8].subtitle)
        assertEquals("Interrupted", rows[9].subtitle)
        assertEquals("Out of space", rows[10].subtitle)
        assertEquals("File too large", rows[11].subtitle)
        assertEquals("Failed — send again", rows[12].subtitle)
        assertEquals("Failed — send again", rows[13].subtitle)
        assertEquals("File changed while sending", rows[14].subtitle)
        assertEquals("Failed", rows[15].subtitle)

        assertEquals(
            "2.5 MB/s",
            TransferListPresenter.rows(listOf(snap(TransferState.Transferring)), 2_500_000.0)[0].subtitle
        )
        assertEquals(
            "42 KB/s",
            TransferListPresenter.rows(listOf(snap(TransferState.Transferring)), 42_000.0)[0].subtitle
        )
        assertEquals(
            "512 B/s",
            TransferListPresenter.rows(listOf(snap(TransferState.Transferring)), 512.0)[0].subtitle
        )
    }

    @Test
    fun fileDropTargetRowEqualsAndHashCode() {
        val r1 = FileDropTargetRow(byteArrayOf(1, 2), "Phone", true, "Drop files here")
        val r2 = FileDropTargetRow(byteArrayOf(1, 2), "Phone", true, "Drop files here")
        val r3 = FileDropTargetRow(byteArrayOf(3, 4), "Phone", false, "Files Off")
        assertEquals(r1, r2)
        assertEquals(r1.hashCode(), r2.hashCode())
        assertNotEquals(r1, r3)
        assertFalse(r1.equals("nope"))
    }
}
