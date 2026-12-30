package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

class FileTransferSenderTest {
    @Test
    fun offerAcceptChunkFinish() {
        val payload = ByteArray(40_000) { 0x41 }
        val source = MemoryFileSource(payload)
        val sender = FileTransferSender(
            files = listOf(Triple(source, "a.bin", "application/octet-stream")),
            batchId = ByteArray(8) { 3 },
            hasherFactory = FakeHasherFactory()
        )
        val offerOut = sender.startNext(2, 0)!!
        val offerItem = offerOut.first() as FileTransferSender.Outbound.Offer
        assertEquals(payload.size.toLong(), offerItem.offer.fileSize)
        val accept = FileAccept(offerItem.offer.transferId, 0, null)
        val startOut = sender.handle(
            ControlMessage(
                0,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.accept,
                2,
                accept.encode()!!
            ),
            1
        )
        assertEquals(listOf(FileTransferSender.Outbound.Start(FileStart(0), 2)), startOut)
        sender.onCredit(FileTransferLimits.chunkSize * 2L)
        val sent = ArrayList<Byte>()
        var finished: FileFinish? = null
        repeat(10) {
            sender.tick(2, false).forEach { item ->
                when (item) {
                    is FileTransferSender.Outbound.Data -> sent.addAll(item.chunk.toList())
                    is FileTransferSender.Outbound.Finish -> finished = item.finish
                    else -> Unit
                }
            }
            if (finished != null) return@repeat
            sender.onCredit(FileTransferLimits.chunkSize.toLong())
        }
        assertTrue(sent.toByteArray().contentEquals(payload))
        assertNotNull(finished)
        assertTrue(finished!!.sha256.contentEquals(MessageDigest.getInstance("SHA-256").digest(payload)))
        assertEquals(payload.size.toLong(), finished!!.totalSize)
    }

    @Test
    fun everyDataRecordFitsTheBulkRecordCap() {
        val payload = ByteArray(100_000) { 0x42 }
        val sender = FileTransferSender(
            files = listOf(Triple(MemoryFileSource(payload), "a.bin", "")),
            batchId = ByteArray(8) { 3 },
            hasherFactory = FakeHasherFactory()
        )
        val offer = sender.startNext(2, 0)!!.first() as FileTransferSender.Outbound.Offer
        sender.handle(
            ControlMessage(
                0,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.accept,
                2,
                FileAccept(offer.offer.transferId, 0, null).encode()!!
            ),
            1
        )
        var chunks = 0
        repeat(20) {
            sender.onCredit(FileTransferLimits.chunkSize * 2L)
            sender.tick(2, false).forEach { item ->
                if (item is FileTransferSender.Outbound.Data) {
                    val message = FileTransferCodec.dataMessage(item.streamId, item.chunk)!!
                    // A bulk record over the scheduler cap is silently refused at enqueue.
                    val recordBytes = message.encode().size + TransportCrypto.OVERHEAD + 8
                    assertTrue("record $recordBytes > cap", recordBytes <= 32 * 1024)
                    chunks++
                }
            }
        }
        assertTrue(chunks > 0)
    }

    @Test
    fun neverSendsBeyondCredit() {
        val payload = ByteArray(100) { 1 }
        val source = MemoryFileSource(payload)
        val sender = FileTransferSender(
            files = listOf(Triple(source, "a.bin", "")),
            hasherFactory = FakeHasherFactory()
        )
        val offer = sender.startNext(2, 0)!!.first() as FileTransferSender.Outbound.Offer
        sender.handle(
            ControlMessage(
                0,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.accept,
                2,
                FileAccept(offer.offer.transferId, 0, null).encode()!!
            ),
            1
        )
        assertTrue(
            sender.tick(2, false).none { it is FileTransferSender.Outbound.Data }
        )
        sender.onCredit(10)
        val dataCount = sender.tick(3, false).sumOf { item ->
            if (item is FileTransferSender.Outbound.Data) item.chunk.size else 0
        }
        assertTrue(dataCount <= 10)
    }

    @Test
    fun declineStopsBatch() {
        val a = MemoryFileSource(byteArrayOf(1))
        val b = MemoryFileSource(byteArrayOf(2))
        val sender = FileTransferSender(
            files = listOf(Triple(a, "a", ""), Triple(b, "b", "")),
            hasherFactory = FakeHasherFactory()
        )
        sender.startNext(2, 0)
        sender.handle(
            ControlMessage(
                ControlFlags.END_STREAM,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.decline,
                2,
                FileDecline(FileTransferErrorCode.declinedByUser).encode()
            ),
            1
        )
        assertEquals(TransferState.Declined, sender.state)
        assertNull(sender.startNext(4, 2))
    }

    @Test
    fun sourceChangedAbortsWithoutFinish() {
        val source = MemoryFileSource(ByteArray(10) { 1 })
        val sender = FileTransferSender(
            files = listOf(Triple(source, "a", "")),
            hasherFactory = FakeHasherFactory()
        )
        val offer = sender.startNext(2, 0)!!.first() as FileTransferSender.Outbound.Offer
        sender.handle(
            ControlMessage(
                0,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.accept,
                2,
                FileAccept(offer.offer.transferId, 0, null).encode()!!
            ),
            1
        )
        sender.onCredit(100)
        source.changed = true
        val out = sender.tick(2, false)
        assertTrue(
            out.any {
                it is FileTransferSender.Outbound.Reset &&
                    it.code == FileTransferErrorCode.sourceUnavailable
            }
        )
        assertFalse(out.any { it is FileTransferSender.Outbound.Finish })
    }

    @Test
    fun oversizedNeverOffered() {
        val source = MemoryFileSource(byteArrayOf(1))
        source.sizeOverride = FileTransferLimits.maxFileSize + 1
        val sender = FileTransferSender(
            files = listOf(Triple(source, "a", "")),
            hasherFactory = FakeHasherFactory(),
            peerMaxFileSize = FileTransferLimits.maxFileSize
        )
        assertNull(sender.startNext(2, 0))
    }
}
