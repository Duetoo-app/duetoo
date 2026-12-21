package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

class FileTransferProtocolEdgeTest {
    private fun offer(
        name: String = "a.bin",
        mime: String = "application/octet-stream",
        size: Long = 10L
    ) = FileOffer(
        transferId = ByteArray(16) { 1 },
        batchId = ByteArray(8) { 2 },
        batchIndex = 0,
        batchCount = 1,
        batchTotalSize = size,
        fileSize = size,
        modifiedMillis = 123L,
        hashAlgo = 1,
        flags = 0,
        name = name,
        mime = mime
    )

    @Test
    fun messageEqualsHashCodeAndInvalidUtf8Mime() {
        val o1 = offer()
        val o2 = offer()
        val o3 = offer(name = "b.bin")
        assertEquals(o1, o2)
        assertEquals(o1.hashCode(), o2.hashCode())
        assertNotEquals(o1, o3)

        // Corrupt mime bytes to invalid UTF-8
        val encoded = o1.encode()
        encoded[encoded.size - 1] = 0xFF.toByte()
        assertNull(FileOffer.decode(encoded))

        val a1 = FileAccept(ByteArray(16) { 1 }, 0L, null)
        val a2 = FileAccept(ByteArray(16) { 1 }, 0L, null)
        val a3 = FileAccept(ByteArray(16) { 1 }, 4L, ByteArray(32) { 7 })
        val a4 = FileAccept(ByteArray(16) { 1 }, 4L, ByteArray(32) { 7 })
        assertEquals(a1, a2)
        assertEquals(a1.hashCode(), a2.hashCode())
        assertEquals(a3, a4)
        assertEquals(a3.hashCode(), a4.hashCode())
        assertNotEquals(a1, a3)
        assertFalse(a1.equals("x"))

        val f1 = FileFinish(10L, 1, ByteArray(32) { 9 })
        val f2 = FileFinish(10L, 1, ByteArray(32) { 9 })
        val f3 = FileFinish(11L, 1, ByteArray(32) { 9 })
        assertEquals(f1, f2)
        assertEquals(f1.hashCode(), f2.hashCode())
        assertNotEquals(f1, f3)
        assertFalse(f1.equals("x"))
    }

    @Test
    fun senderCancelResumePrefixAndFailureResult() {
        val payload = ByteArray(200) { it.toByte() }
        val source = MemoryFileSource(payload)
        val sender = FileTransferSender(
            files = listOf(Triple(source, "r.bin", "application/octet-stream")),
            batchId = ByteArray(8) { 4 },
            hasherFactory = FakeHasherFactory()
        )
        // Cancel before start is empty
        assertTrue(sender.cancel().isEmpty())

        val offerOut = sender.startNext(2L, 0L)!!
        val sentOffer = (offerOut[0] as FileTransferSender.Outbound.Offer).offer
        // Valid resume prefix hash
        val prefix = payload.copyOfRange(0, 64)
        val prefixHash = MessageDigest.getInstance("SHA-256").digest(prefix)
        val accept = FileAccept(sentOffer.transferId, 64L, prefixHash)
        val startOut = sender.handle(
            ControlMessage(0, ControlCapabilityId.FILE_TRANSFER, FileTransferMessageType.accept, 2L, accept.encode()!!),
            1L
        )
        assertEquals(listOf(FileTransferSender.Outbound.Start(FileStart(64L), 2L)), startOut)

        // Failed result marks sender Failed
        sender.handle(
            ControlMessage(
                ControlFlags.END_STREAM,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.result,
                2L,
                FileResult(FileTransferErrorCode.ioError).encode()
            ),
            2L
        )
        assertEquals(TransferState.Failed(FileTransferErrorCode.ioError), sender.state)

        // Cancel active sender resets stream
        val sender2 = FileTransferSender(
            files = listOf(Triple(source, "c.bin", "application/octet-stream")),
            hasherFactory = FakeHasherFactory()
        )
        sender2.startNext(4L, 0L)
        assertEquals(
            listOf(FileTransferSender.Outbound.Reset(4L, ControlErrorCode.CANCELLED_BY_USER)),
            sender2.cancel()
        )
        assertEquals(TransferState.Cancelled, sender2.state)
    }

    @Test
    fun senderResumeMismatchAndReadErrorFallbackToZero() {
        val payload = ByteArray(100) { 0x55 }
        val source = MemoryFileSource(payload)
        val sender = FileTransferSender(
            files = listOf(Triple(source, "m.bin", "application/octet-stream")),
            hasherFactory = FakeHasherFactory()
        )
        val sentOffer = (sender.startNext(2L, 0L)!![0] as FileTransferSender.Outbound.Offer).offer
        val wrongHash = ByteArray(32) { 0x01 }
        val startOut = sender.handle(
            ControlMessage(
                0,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.accept,
                2L,
                FileAccept(sentOffer.transferId, 32L, wrongHash).encode()!!
            ),
            1L
        )
        assertEquals(listOf(FileTransferSender.Outbound.Start(FileStart(0L), 2L)), startOut)

        // Read error during prefix probe also falls back to 0
        val failingSource = MemoryFileSource(payload).apply { failRead = true }
        val sender2 = FileTransferSender(
            files = listOf(Triple(failingSource, "e.bin", "application/octet-stream")),
            hasherFactory = FakeHasherFactory()
        )
        val offer2 = (sender2.startNext(4L, 0L)!![0] as FileTransferSender.Outbound.Offer).offer
        val startOut2 = sender2.handle(
            ControlMessage(
                0,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.accept,
                4L,
                FileAccept(offer2.transferId, 32L, wrongHash).encode()!!
            ),
            1L
        )
        assertEquals(listOf(FileTransferSender.Outbound.Start(FileStart(0L), 4L)), startOut2)
    }

    @Test
    fun receiverCancelBusyBadMessageCloseAndUnknownType() {
        val sink = MemoryFileSink()
        val prompter = RecordingPrompter()
        val journal = InMemoryJournalStore()
        val receiver = FileTransferReceiver(
            deviceId = byteArrayOf(9),
            peerParams = FileTransferParams.defaults,
            resumeNegotiated = true,
            sink = sink,
            hasherFactory = FakeHasherFactory(),
            freeSpace = FixedFreeSpace(Long.MAX_VALUE),
            prompter = prompter,
            journal = journal
        )
        // Unknown message type and cancel when idle
        assertTrue(
            receiver.handle(
                ControlMessage(0, ControlCapabilityId.FILE_TRANSFER, 0x99, 2L, ByteArray(0)),
                0L
            ).isEmpty()
        )
        assertTrue(receiver.cancel(0L).isEmpty())

        // Invalid offer body -> Reset
        val badOffer = receiver.handle(
            ControlMessage(0, ControlCapabilityId.FILE_TRANSFER, FileTransferMessageType.offer, 2L, ByteArray(2)),
            0L
        )
        assertEquals(listOf(FileTransferReceiver.Outbound.Reset(2L, ControlErrorCode.BAD_MESSAGE)), badOffer)

        // Accept first offer, then second offer gets busy decline
        receiver.handle(FileTransferCodec.offerMessage(2L, offer("one.bin", size = 50L)), 1L)
        receiver.resolvePrompt(ConsentDecision.ACCEPT, 2L, 2L)
        assertFalse(receiver.rateLimited)
        assertNull(receiver.lastResultCode)

        val busyOut = receiver.handle(FileTransferCodec.offerMessage(4L, offer("two.bin", size = 50L)), 3L)
        assertEquals(
            listOf(FileTransferReceiver.Outbound.Decline(FileDecline(FileTransferErrorCode.busy), 4L)),
            busyOut
        )

        // Cancel active transfer
        val cancelOut = receiver.cancel(4L)
        assertEquals(
            listOf(FileTransferReceiver.Outbound.Reset(2L, ControlErrorCode.CANCELLED_BY_USER)),
            cancelOut
        )
        assertTrue(sink.aborted)

        // sessionDidClose(keepPartial = false) aborts active
        receiver.handle(FileTransferCodec.offerMessage(6L, offer("three.bin", size = 50L)), 5L)
        receiver.resolvePrompt(ConsentDecision.ACCEPT, 6L, 6L)
        receiver.sessionDidClose(keepPartial = false)
        assertTrue(sink.aborted)
        assertNull(receiver.active)
    }
}
