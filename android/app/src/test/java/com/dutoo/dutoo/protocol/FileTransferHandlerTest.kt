package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.security.MessageDigest

class FileTransferHandlerTest {
    private lateinit var sink: MemoryFileSink
    private lateinit var prompter: RecordingPrompter
    private lateinit var journal: InMemoryJournalStore
    private lateinit var videoHealth: ToggleVideoHealth
    private lateinit var handler: FileTransferHandler
    private lateinit var context: RecordingControlContext

    @Before
    fun setUp() {
        sink = MemoryFileSink()
        prompter = RecordingPrompter()
        journal = InMemoryJournalStore()
        videoHealth = ToggleVideoHealth()
        val settings = FileTransferSettings(InMemoryFileTransferSettingsStore())
        handler = FileTransferHandler(
            settings = settings,
            sinkFactory = { sink },
            hasherFactory = FakeHasherFactory(),
            freeSpace = FixedFreeSpace(Long.MAX_VALUE),
            prompter = prompter,
            journal = journal,
            videoHealth = videoHealth,
            deviceLabel = "TestPhone"
        )
        context = RecordingControlContext(now = 1_000L)
    }

    private fun negotiate(canSend: Boolean = true, canReceive: Boolean = true) {
        val cap = NegotiatedCapability(
            id = ControlCapabilityId.FILE_TRANSFER,
            revision = 1,
            canSend = canSend,
            canReceive = canReceive,
            peerParams = FileTransferParams.defaults.encode()
        )
        handler.sessionDidNegotiate(cap, context)
    }

    private fun makeOffer(name: String, size: Long): FileOffer = FileOffer(
        transferId = ByteArray(16) { 0x11 },
        batchId = ByteArray(8) { 0x22 },
        batchIndex = 0,
        batchCount = 1,
        batchTotalSize = size,
        fileSize = size,
        modifiedMillis = 0,
        hashAlgo = 1,
        flags = 0,
        name = name,
        mime = "text/plain"
    )

    @Test
    fun descriptorAndAlwaysHealthyVideo() {
        assertEquals(ControlCapabilityId.FILE_TRANSFER, handler.descriptor.id)
        assertEquals(ControlPriority.BULK, handler.descriptor.priority)
        assertFalse(AlwaysHealthyVideo().isUnhealthy(5_000L))
    }

    @Test
    fun handleBeforeNegotiateAndUnsupportedType() {
        val offerMsg = FileTransferCodec.offerMessage(2, makeOffer("a.txt", 4))
        assertEquals(ControlHandleOutcome.HANDLED, handler.handle(offerMsg, context))
        val acceptMsg = ControlMessage(
            0,
            ControlCapabilityId.FILE_TRANSFER,
            FileTransferMessageType.accept,
            2,
            ByteArray(0)
        )
        assertEquals(ControlHandleOutcome.HANDLED, handler.handle(acceptMsg, context))
        val unknownMsg = ControlMessage(0, ControlCapabilityId.FILE_TRANSFER, 0x99, 2, ByteArray(0))
        assertEquals(ControlHandleOutcome.UNSUPPORTED_TYPE, handler.handle(unknownMsg, context))
    }

    @Test
    fun receiveHappyPathThroughPromptCallback() {
        negotiate()
        assertNotNull(handler.receiver)
        val payload = "hello world".toByteArray()
        val offer = makeOffer("hello.txt", payload.size.toLong())
        assertEquals(
            ControlHandleOutcome.HANDLED,
            handler.handle(FileTransferCodec.offerMessage(2, offer), context)
        )
        assertNotNull(prompter.lastRespond)
        prompter.lastRespond!!.invoke(ConsentDecision.ACCEPT)
        assertTrue(context.sent.any { it.messageType == FileTransferMessageType.accept })
        assertTrue(context.grantedCredits.any { it.first == 2L })

        val startMsg = ControlMessage(
            0,
            ControlCapabilityId.FILE_TRANSFER,
            FileTransferMessageType.start,
            2,
            FileStart(0).encode()
        )
        handler.handle(startMsg, context)
        val dataMsg = FileTransferCodec.dataMessage(2, payload)!!
        handler.handle(dataMsg, context)
        val digest = MessageDigest.getInstance("SHA-256").digest(payload)
        val finishMsg = ControlMessage(
            ControlFlags.END_STREAM,
            ControlCapabilityId.FILE_TRANSFER,
            FileTransferMessageType.finish,
            2,
            FileFinish(payload.size.toLong(), sha256 = digest).encode()!!
        )
        handler.handle(finishMsg, context)

        assertTrue(context.sent.any { it.messageType == FileTransferMessageType.result })
        assertEquals("hello.txt", sink.publishedName)
    }

    @Test
    fun receiveDeclineAndTimeoutPump() {
        negotiate()
        val offer = makeOffer("declined.txt", 10)
        handler.handle(FileTransferCodec.offerMessage(2, offer), context)
        prompter.lastRespond!!.invoke(ConsentDecision.DECLINE)
        assertTrue(context.sent.any { it.messageType == FileTransferMessageType.decline })

        context.sent.clear()
        val offer2 = makeOffer("timeout.txt", 10)
        handler.handle(FileTransferCodec.offerMessage(4, offer2), context)
        context.now = 1_000L + 120_000L
        handler.pump(context)
        assertTrue(context.sent.any { it.messageType == FileTransferMessageType.decline })
    }

    @Test
    fun offerFilesHappyPathAndPump() {
        negotiate()
        val payload = ByteArray(128) { 0x42 }
        val source = MemoryFileSource(payload)
        handler.offerFiles(listOf(Triple(source, "out.bin", "application/octet-stream")), context)
        assertNotNull(handler.sender)
        val offerMsg = context.sent.first { it.messageType == FileTransferMessageType.offer }
        val offer = FileOffer.decode(offerMsg.body)!!
        val streamId = offerMsg.streamId

        val acceptMsg = ControlMessage(
            0,
            ControlCapabilityId.FILE_TRANSFER,
            FileTransferMessageType.accept,
            streamId,
            FileAccept(offer.transferId, 0, null).encode()!!
        )
        handler.handle(acceptMsg, context)
        assertTrue(context.sent.any { it.messageType == FileTransferMessageType.start })

        handler.sender!!.onCredit(FileTransferLimits.chunkSize * 2L)
        handler.pump(context)
        assertTrue(context.sent.any { it.messageType == FileTransferMessageType.data })
        assertTrue(context.sent.any { it.messageType == FileTransferMessageType.finish })

        val resultMsg = ControlMessage(
            ControlFlags.END_STREAM,
            ControlCapabilityId.FILE_TRANSFER,
            FileTransferMessageType.result,
            streamId,
            FileResult(FileTransferErrorCode.ok).encode()
        )
        assertEquals(ControlHandleOutcome.HANDLED, handler.handle(resultMsg, context))
    }

    @Test
    fun offerFilesIgnoredWhenCannotSend() {
        negotiate(canSend = false, canReceive = true)
        val source = MemoryFileSource(ByteArray(10))
        handler.offerFiles(listOf(Triple(source, "no.bin", "application/octet-stream")), context)
        assertNull(handler.sender)
        assertTrue(context.sent.isEmpty())
    }

    @Test
    fun senderResetOutboundOnOfferTimeout() {
        negotiate()
        val source = MemoryFileSource(ByteArray(100))
        handler.offerFiles(listOf(Triple(source, "bad.bin", "application/octet-stream")), context)
        val offerMsg = context.sent.first { it.messageType == FileTransferMessageType.offer }
        context.now = 1_000L + 120_000L
        handler.pump(context)
        assertTrue(context.resetStreams.any { it.first == offerMsg.streamId })
    }

    @Test
    fun streamDidResetAndPolicyStateChange() {
        negotiate()
        val source = MemoryFileSource(ByteArray(10))
        handler.offerFiles(listOf(Triple(source, "a.bin", "application/octet-stream")), context)
        val streamId = handler.sender!!.streamId!!

        handler.handle(FileTransferCodec.offerMessage(4, makeOffer("in.txt", 10)), context)
        prompter.lastRespond!!.invoke(ConsentDecision.ACCEPT)

        handler.stateDidChange(ControlStateChange.Policy(false), context)
        assertTrue(
            context.resetStreams.any {
                it.first == streamId && it.second == ControlErrorCode.PERMISSION_REVOKED
            }
        )
        assertTrue(
            context.resetStreams.any {
                it.first == 4L && it.second == ControlErrorCode.PERMISSION_REVOKED
            }
        )

        handler.streamDidReset(streamId, ControlErrorCode.CANCELLED_BY_USER, ControlStreamOrigin.REMOTE)
        assertNull(handler.sender)

        handler.streamDidReset(999L, ControlErrorCode.PERMISSION_REVOKED, ControlStreamOrigin.LOCAL)
    }

    @Test
    fun stateDidChangeChannelFailedAndSessionCloseReasons() {
        negotiate()
        val source = MemoryFileSource(ByteArray(10))
        handler.offerFiles(listOf(Triple(source, "a.bin", "application/octet-stream")), context)
        handler.stateDidChange(
            ControlStateChange.Channel(ControlChannelState.Failed(ControlChannelFailure.VIOLATIONS)),
            context
        )
        assertNull(handler.sender)

        for (reason in listOf(
            ControlCloseReason.UserDisconnect,
            ControlCloseReason.PeerEnded,
            ControlCloseReason.ConnectionLost,
            ControlCloseReason.ChannelFailed(ControlChannelFailure.VIOLATIONS),
            ControlCloseReason.CryptoFailure,
            ControlCloseReason.Revoked
        )) {
            negotiate()
            handler.sessionDidClose(reason)
            assertNull(handler.sender)
        }
    }

    @Test
    fun receiverResetOutboundApplied() {
        negotiate()
        val offer = makeOffer("err.txt", 10)
        handler.handle(FileTransferCodec.offerMessage(2, offer), context)
        prompter.lastRespond!!.invoke(ConsentDecision.ACCEPT)
        handler.handle(
            ControlMessage(
                0,
                ControlCapabilityId.FILE_TRANSFER,
                FileTransferMessageType.start,
                2,
                ByteArray(0)
            ),
            context
        )
        assertTrue(context.resetStreams.any { it.first == 2L })
    }
}
