package com.dutoo.dutoo.protocol

import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FileTransferResumeTest {
    @Test
    fun resumeAcceptsMatchingJournalWithoutPrompt() {
        val sink = MemoryFileSink()
        sink.bytes = "hello".toByteArray(Charsets.UTF_8)
        sink.durableOffset = 5
        val journal = InMemoryJournalStore()
        val transferId = ByteArray(16) { 1 }
        val batchId = ByteArray(8) { 2 }
        val deviceId = byteArrayOf(9)
        journal.upsert(
            FileTransferJournalEntry(
                deviceId = deviceId,
                transferId = transferId,
                batchId = batchId,
                batchIndex = 0,
                batchCount = 1,
                batchTotalSize = 10,
                sanitizedName = "a.bin",
                fileSize = 10,
                bytesDurable = 5,
                createdAtMs = 0
            )
        )
        val prompter = RecordingPrompter()
        val receiver = FileTransferReceiver(
            deviceId = deviceId,
            peerParams = FileTransferParams.defaults,
            resumeNegotiated = true,
            sink = sink,
            hasherFactory = FakeHasherFactory(),
            freeSpace = FixedFreeSpace(Long.MAX_VALUE),
            prompter = prompter,
            journal = journal
        )
        val offer = FileOffer(
            transferId = transferId,
            batchId = batchId,
            batchIndex = 0,
            batchCount = 1,
            batchTotalSize = 10,
            fileSize = 10,
            modifiedMillis = 0,
            hashAlgo = 1,
            flags = FileOffer.RESUME_FLAG,
            name = "a.bin",
            mime = ""
        )
        val out = receiver.handle(FileTransferCodec.offerMessage(2, offer), 1)
        assertNull(prompter.lastRespond)
        assertTrue(
            out.any {
                it is FileTransferReceiver.Outbound.Accept &&
                    it.streamId == 2L &&
                    it.accept.resumeOffset == 5L
            }
        )
    }

    @Test
    fun forgetDeletesJournal() {
        val journal = InMemoryJournalStore()
        val deviceId = byteArrayOf(1)
        journal.upsert(
            FileTransferJournalEntry(
                deviceId = deviceId,
                transferId = ByteArray(16) { 1 },
                batchId = ByteArray(8) { 2 },
                batchIndex = 0,
                batchCount = 1,
                batchTotalSize = 1,
                sanitizedName = "a",
                fileSize = 1,
                bytesDurable = 0,
                createdAtMs = 0
            )
        )
        val receiver = FileTransferReceiver(
            deviceId = deviceId,
            peerParams = FileTransferParams.defaults,
            resumeNegotiated = true,
            sink = MemoryFileSink(),
            hasherFactory = FakeHasherFactory(),
            freeSpace = FixedFreeSpace(Long.MAX_VALUE),
            prompter = RecordingPrompter(),
            journal = journal
        )
        receiver.forgetDevice()
        assertTrue(journal.loadAll().isEmpty())
    }
}
