package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class ClipboardHandlerTest {
    private lateinit var consent: InMemoryClipboardConsentStore
    private lateinit var indicated: MutableList<ClipboardIndicatorEvent>
    private lateinit var prompted: MutableList<ByteArray>
    private lateinit var applied: MutableList<ClipboardCommand.Apply>
    private lateinit var handler: ClipboardHandler
    private lateinit var context: RecordingControlContext

    @Before
    fun setUp() {
        consent = InMemoryClipboardConsentStore()
        indicated = mutableListOf()
        prompted = mutableListOf()
        applied = mutableListOf()
        handler = ClipboardHandler(
            consent = consent,
            onIndicate = { indicated.add(it) },
            onPromptNeeded = { prompted.add(it) },
            onApply = { _, cmd -> applied.add(cmd) },
            clipIdGenerator = { 77L }
        )
        context = RecordingControlContext(now = 1_000L)
    }

    private fun negotiate(usable: Boolean = true) {
        val cap = NegotiatedCapability(
            id = ControlCapabilityId.CLIPBOARD,
            revision = 1,
            canSend = usable,
            canReceive = usable,
            peerParams = ClipboardParams.encode(ClipboardLimits.DEFAULT_MAX_TEXT_BYTES)
        )
        handler.sessionDidNegotiate(cap, context)
    }

    @Test
    fun policyRegistrationAndDescriptor() {
        val registry = ControlPolicyRegistry()
        val pinnedHost = byteArrayOf(1, 2, 3, 4)
        ClipboardHandler.registerPolicy(registry) { it.contentEquals(pinnedHost) }
        assertTrue(registry.allows(ControlCapabilityId.CLIPBOARD, ControlPolicyDirection.OUTBOUND, pinnedHost, 0))
        assertFalse(registry.allows(ControlCapabilityId.CLIPBOARD, ControlPolicyDirection.OUTBOUND, byteArrayOf(9), 0))
        assertEquals(ControlCapabilityId.CLIPBOARD, handler.descriptor.id)
    }

    @Test
    fun unusableNegotiationAndHandleBeforeNegotiate() {
        negotiate(usable = false)
        assertTrue(context.sent.isEmpty())
        val stateMsg = ClipboardMessages.controlState(ClipboardStateBits.SENDING)
        assertEquals(ControlHandleOutcome.HANDLED, handler.handle(stateMsg, context))
    }

    @Test
    fun peerStatePromptsWhenUnsetAndInvalidBodiesIgnored() {
        negotiate()
        assertEquals(1, context.sent.size)

        val peerState = ClipboardMessages.controlState(ClipboardStateBits.SENDING or ClipboardStateBits.ACCEPTING)
        assertEquals(ControlHandleOutcome.HANDLED, handler.handle(peerState, context))
        assertEquals(1, prompted.size)
        assertTrue(indicated.contains(ClipboardIndicatorEvent.PromptNeeded))

        // Invalid bodies for STATE, TEXT, RESULT
        assertEquals(
            ControlHandleOutcome.HANDLED,
            handler.handle(
                ControlMessage(0, ControlCapabilityId.CLIPBOARD, ClipboardMessageType.STATE, 0L, ByteArray(0)),
                context
            )
        )
        assertEquals(
            ControlHandleOutcome.HANDLED,
            handler.handle(
                ControlMessage(0, ControlCapabilityId.CLIPBOARD, ClipboardMessageType.TEXT, 0L, ByteArray(0)),
                context
            )
        )
        assertEquals(
            ControlHandleOutcome.HANDLED,
            handler.handle(
                ControlMessage(0, ControlCapabilityId.CLIPBOARD, ClipboardMessageType.RESULT, 0L, ByteArray(0)),
                context
            )
        )
        assertEquals(
            ControlHandleOutcome.UNSUPPORTED_TYPE,
            handler.handle(ControlMessage(0, ControlCapabilityId.CLIPBOARD, 0x7F, 0L, ByteArray(0)), context)
        )
    }

    @Test
    fun handleRemoteTextAndResultAndConsumedStream() {
        consent.setAllowed(context.deviceId, true)
        negotiate()

        val smallText = ClipboardMessages.controlText(11L, 0, "hello".toByteArray(), 0L)
        assertEquals(ControlHandleOutcome.HANDLED, handler.handle(smallText, context))
        assertEquals(1, applied.size)
        assertEquals(11L, applied[0].clipId)
        assertTrue(context.sent.any { it.messageType == ClipboardMessageType.RESULT })
        assertTrue(context.consumedRecords.isEmpty())

        val streamedText = ClipboardMessages.controlText(12L, 1, "streamed".toByteArray(), 4L)
        assertEquals(ControlHandleOutcome.HANDLED, handler.handle(streamedText, context))
        assertEquals(listOf(4L to streamedText.body.size.toLong()), context.consumedRecords)

        val resultMsg = ClipboardMessages.controlResult(12L, ClipboardResultCode.APPLIED, 0L)
        assertEquals(ControlHandleOutcome.HANDLED, handler.handle(resultMsg, context))
        assertTrue(indicated.contains(ClipboardIndicatorEvent.Result(ClipboardResultCode.APPLIED)))
    }

    @Test
    fun setAllowedOnFocusReadAndApplyWriteResult() {
        negotiate()
        handler.handle(ClipboardMessages.controlState(ClipboardStateBits.ACCEPTING), context)
        handler.setAllowed(context.deviceId, true, context)
        handler.setAllowed(context.deviceId, true, null)
        assertTrue(context.sent.any { it.messageType == ClipboardMessageType.STATE })

        val info1 = ClipDescriptionInfo(listOf("text/plain"), emptyMap(), 100L, false, false)
        val info2 = ClipDescriptionInfo(listOf("text/plain"), emptyMap(), 200L, false, false)
        // Baseline
        handler.onFocusRead(context.deviceId, info1, ClipboardReadResult.Text("base".toByteArray()), 100L, context)
        // Small text: first focus read queues pending, second at +400ms (same ts) triggers debounce send
        context.sent.clear()
        handler.onFocusRead(context.deviceId, info2, ClipboardReadResult.Text("hi".toByteArray()), 500L, context)
        handler.onFocusRead(context.deviceId, info2, ClipboardReadResult.Text("hi".toByteArray()), 900L, context)
        assertTrue(context.sent.any { it.messageType == ClipboardMessageType.TEXT && it.streamId == 0L })

        // Large text (> stream threshold) opens and closes a stream
        context.sent.clear()
        val largeBytes = ByteArray(ClipboardLimits.INLINE_TEXT_MAX_BYTES + 10) { 'x'.code.toByte() }
        val info3 = ClipDescriptionInfo(listOf("text/plain"), emptyMap(), 3_000L, false, false)
        handler.onFocusRead(context.deviceId, info3, ClipboardReadResult.Text(largeBytes), 3_000L, context)
        handler.onFocusRead(context.deviceId, info3, ClipboardReadResult.Text(largeBytes), 3_500L, context)
        assertTrue(context.sent.any { it.messageType == ClipboardMessageType.TEXT && it.streamId != 0L })
        assertTrue(context.closedStreams.isNotEmpty())

        handler.applyWriteResult(context.deviceId, true, 77L, "hi".toByteArray())
        // Unknown host no-ops
        handler.onFocusRead(byteArrayOf(9, 9), info1, null, 1_000L, context)
        handler.setAllowed(byteArrayOf(9, 9), false, context)
    }

    @Test
    fun stateDidChangeStreamResetAndClose() {
        consent.setAllowed(context.deviceId, true)
        negotiate()
        context.sent.clear()

        handler.stateDidChange(
            ControlStateChange.Permission(DevicePermission.CONTROL, DevicePermission.VIEW_ONLY),
            context
        )
        assertTrue(context.sent.any { it.messageType == ClipboardMessageType.STATE })

        handler.stateDidChange(
            ControlStateChange.Channel(ControlChannelState.Failed(ControlChannelFailure.VIOLATIONS)),
            context
        )
        assertTrue(indicated.contains(ClipboardIndicatorEvent.ChannelUnavailable))

        indicated.clear()
        handler.stateDidChange(ControlStateChange.Channel(ControlChannelState.Ready), context)
        assertTrue(indicated.isEmpty())

        handler.stateDidChange(ControlStateChange.Policy(false), context)
        handler.streamDidReset(2L, 0, ControlStreamOrigin.REMOTE)
        handler.sessionDidClose(ControlCloseReason.UserDisconnect)
        // After close, stateDidChange is a no-op
        context.sent.clear()
        handler.stateDidChange(
            ControlStateChange.Permission(DevicePermission.VIEW_ONLY, DevicePermission.CONTROL),
            context
        )
        assertTrue(context.sent.isEmpty())
    }
}
