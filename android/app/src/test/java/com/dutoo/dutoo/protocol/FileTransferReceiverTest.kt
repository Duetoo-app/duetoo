package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.security.MessageDigest

class FileTransferReceiverTest {
    private lateinit var sink: MemoryFileSink
    private lateinit var prompter: RecordingPrompter
    private lateinit var journal: InMemoryJournalStore
    private lateinit var receiver: FileTransferReceiver

    @Before
    fun setUp() {
        sink = MemoryFileSink()
        prompter = RecordingPrompter()
        journal = InMemoryJournalStore()
        receiver = FileTransferReceiver(
            deviceId = byteArrayOf(9),
            peerParams = FileTransferParams.defaults,
            resumeNegotiated = true,
            sink = sink,
            hasherFactory = FakeHasherFactory(),
            freeSpace = FixedFreeSpace(Long.MAX_VALUE),
            prompter = prompter,
            journal = journal
        )
    }

    @Test
    fun happyPathZeroByte() {
        val offer = makeOffer("empty.bin", 0)
        assertTrue(receiver.handle(FileTransferCodec.offerMessage(2, offer), 0).isEmpty())
        val acceptOut = receiver.resolvePrompt(ConsentDecision.ACCEPT, 2, 1)
        assertTrue(acceptOut.any { it is FileTransferReceiver.Outbound.Accept })
        receiver.handle(
            ControlMessage(
                0,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.start,
                2,
                FileStart(0).encode()
            ),
            2
        )
        val digest = MessageDigest.getInstance("SHA-256").digest(ByteArray(0))
        val finish = FileFinish(0, sha256 = digest)
        val result = receiver.handle(
            ControlMessage(
                ControlFlags.END_STREAM,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.finish,
                2,
                finish.encode()!!
            ),
            3
        )
        assertEquals(FileTransferReceiver.Outbound.Result(FileResult(0), 2), result.last())
        assertEquals("empty.bin", sink.publishedName)
    }

    @Test
    fun happyPathChunksAndCreditAfterWrite() {
        val chunk0 = FileTransferVectors.messages.getJSONObject("dataChunk0").ftHex("bodyHex")
        val chunk1 = FileTransferVectors.messages.getJSONObject("dataChunk1").ftHex("bodyHex")
        val finishBody = FileTransferVectors.messages.getJSONObject("finish").ftHex("bodyHex")
        val size = (chunk0.size + chunk1.size).toLong()
        val offer = makeOffer("sample.bin", size)
        receiver.handle(FileTransferCodec.offerMessage(2, offer), 0)
        receiver.resolvePrompt(ConsentDecision.ACCEPT, 2, 1)
        receiver.handle(
            ControlMessage(
                0,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.start,
                2,
                FileStart(0).encode()
            ),
            2
        )
        val c0 = receiver.handle(FileTransferCodec.dataMessage(2, chunk0)!!, 3)
        assertEquals(listOf(FileTransferReceiver.Outbound.GrantCredit(2, chunk0.size.toLong())), c0)
        val c1 = receiver.handle(FileTransferCodec.dataMessage(2, chunk1)!!, 4)
        assertEquals(listOf(FileTransferReceiver.Outbound.GrantCredit(2, chunk1.size.toLong())), c1)
        val done = receiver.handle(
            ControlMessage(
                ControlFlags.END_STREAM,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.finish,
                2,
                finishBody
            ),
            5
        )
        assertEquals(listOf(FileTransferReceiver.Outbound.Result(FileResult(0), 2)), done)
        assertEquals("sample.bin", sink.publishedName)
        val expected = chunk0 + chunk1
        val actualDigest = MessageDigest.getInstance("SHA-256").digest(sink.bytes)
        val expectedDigest = MessageDigest.getInstance("SHA-256").digest(expected)
        assertTrue(actualDigest.contentEquals(expectedDigest))
    }

    @Test
    fun fileTooLargeAndNoSpaceAndBusy() {
        val large = makeOffer("big.bin", FileTransferLimits.maxFileSize + 1)
        var out = receiver.handle(FileTransferCodec.offerMessage(2, large), 0)
        assertEquals(
            FileTransferReceiver.Outbound.Decline(FileDecline(FileTransferErrorCode.fileTooLarge), 2),
            out.first()
        )

        receiver = FileTransferReceiver(
            deviceId = byteArrayOf(9),
            peerParams = FileTransferParams.defaults,
            resumeNegotiated = false,
            sink = sink,
            hasherFactory = FakeHasherFactory(),
            freeSpace = FixedFreeSpace(10),
            prompter = prompter,
            journal = journal
        )
        out = receiver.handle(FileTransferCodec.offerMessage(2, makeOffer("a", 100)), 0)
        assertEquals(
            FileTransferReceiver.Outbound.Decline(FileDecline(FileTransferErrorCode.noSpace), 2),
            out.first()
        )
    }

    @Test
    fun declineTimeoutAndRateLimit() {
        val offer = makeOffer("a.pdf", 10)
        receiver.handle(FileTransferCodec.offerMessage(2, offer), 0)
        val timed = receiver.tick(FileTransferLimits.promptTimeoutMs.toLong())
        assertEquals(
            FileTransferReceiver.Outbound.Decline(FileDecline(FileTransferErrorCode.declinedByUser), 2),
            timed.first()
        )
        for (index in 0 until 3) {
            val stream = 4L + index * 2
            receiver.handle(
                FileTransferCodec.offerMessage(
                    stream,
                    makeOffer("x$index.bin", 1L, batchIndex = 0)
                ),
                1000L + index
            )
            receiver.resolvePrompt(ConsentDecision.DECLINE, stream, 1000L + index)
        }
        val blocked = receiver.handle(
            FileTransferCodec.offerMessage(20, makeOffer("z.bin", 1L)),
            2000L
        )
        assertEquals(
            FileTransferReceiver.Outbound.Decline(FileDecline(FileTransferErrorCode.rateLimited), 20),
            blocked.first()
        )
    }

    @Test
    fun hashMismatchAbortsPartial() {
        val payload = "hello".toByteArray(Charsets.UTF_8)
        val offer = makeOffer("h.txt", payload.size.toLong())
        receiver.handle(FileTransferCodec.offerMessage(2, offer), 0)
        receiver.resolvePrompt(ConsentDecision.ACCEPT, 2, 1)
        receiver.handle(
            ControlMessage(
                0,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.start,
                2,
                FileStart(0).encode()
            ),
            2
        )
        receiver.handle(FileTransferCodec.dataMessage(2, payload)!!, 3)
        val bad = FileFinish(payload.size.toLong(), sha256 = ByteArray(32) { 7 })
        val out = receiver.handle(
            ControlMessage(
                ControlFlags.END_STREAM,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.finish,
                2,
                bad.encode()!!
            ),
            4
        )
        assertEquals(
            listOf(FileTransferReceiver.Outbound.Result(FileResult(FileTransferErrorCode.hashMismatch), 2)),
            out
        )
        assertTrue(sink.aborted)
        assertNull(sink.publishedName)
    }

    @Test
    fun autoAcceptsAndNotifiesWhenAskBeforeSavingIsOff() {
        var publishedName: String? = null
        val autoReceiver = FileTransferReceiver(
            deviceId = byteArrayOf(9),
            peerParams = FileTransferParams.defaults,
            resumeNegotiated = false,
            sink = sink,
            hasherFactory = FakeHasherFactory(),
            freeSpace = FixedFreeSpace(100_000_000L),
            prompter = prompter,
            journal = journal,
            askBeforeSaving = { false }
        ).also {
            it.onFilePublished = { name, _ -> publishedName = name }
        }
        val payload = "auto".toByteArray(Charsets.UTF_8)
        val offer = makeOffer("note.txt", payload.size.toLong())
        val acceptOut = autoReceiver.handle(FileTransferCodec.offerMessage(2, offer), 0)
        assertTrue(acceptOut.first() is FileTransferReceiver.Outbound.Accept)
        assertNull(prompter.lastRespond)

        autoReceiver.handle(
            ControlMessage(
                0,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.start,
                2,
                FileStart(0).encode()
            ),
            1
        )
        autoReceiver.handle(FileTransferCodec.dataMessage(2, payload)!!, 2)
        val digest = MessageDigest.getInstance("SHA-256").digest(payload)
        val finishOut = autoReceiver.handle(
            ControlMessage(
                ControlFlags.END_STREAM,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.finish,
                2,
                FileFinish(payload.size.toLong(), sha256 = digest).encode()!!
            ),
            3
        )
        assertEquals(
            listOf(FileTransferReceiver.Outbound.Result(FileResult(0), 2)),
            finishOut
        )
        assertEquals("note.txt", publishedName)
    }

    private fun makeOffer(
        name: String,
        size: Long,
        batchIndex: Int = 0,
        batchCount: Int = 1
    ): FileOffer = FileOffer(
        transferId = ByteArray(16) { 1 },
        batchId = ByteArray(8) { 2 },
        batchIndex = batchIndex,
        batchCount = batchCount,
        batchTotalSize = size,
        fileSize = size,
        modifiedMillis = 0,
        hashAlgo = 1,
        flags = 0,
        name = name,
        mime = ""
    )
}
