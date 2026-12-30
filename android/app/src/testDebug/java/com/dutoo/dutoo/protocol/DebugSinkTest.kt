package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Spec 029 slice 5: the debug-only `0xFF01` sink (Decision 10, H-029-05). */
class DebugSinkTest {
    private val sink = DebugSinkHandler()
    private var clock = 0L

    private fun readyDispatcher(): ControlDispatcher {
        val registry = ControlPolicyRegistry()
        DebugSinkHandler.registerPolicy(registry)
        val dispatcher = ControlDispatcher(
            ControlSide.HOST,
            ByteArray(16) { 1 },
            DevicePermission.CONTROL,
            registry,
            listOf(sink)
        ) { clock }
        dispatcher.start()
        dispatcher.drainOutbound()
        val caps = CapsMessage(listOf(CapabilityEntry.core(), DebugSinkHandler.DESCRIPTOR.entry)).encode()!!
        dispatcher.receive(ControlMessage(ControlFlags.MUST_UNDERSTAND, 1, 1, 0, caps).encode())
        dispatcher.drainOutbound()
        return dispatcher
    }

    @Test
    fun descriptorIsTheDebugIdWithBulkPriority() {
        assertEquals(0xFF01, DebugSinkHandler.DESCRIPTOR.id)
        assertEquals(ControlPriority.BULK, DebugSinkHandler.DESCRIPTOR.priority)
        assertEquals(DebugSinkHandler.DESCRIPTOR, sink.descriptor)
    }

    @Test
    fun echoRepliesWithTheSameBody() {
        val dispatcher = readyDispatcher()
        dispatcher.receive(ControlMessage(0, 0xFF01, DebugSinkMessage.ECHO, 0, byteArrayOf(1, 2, 3)).encode())
        val out = dispatcher.drainOutbound()
        assertEquals(1, out.size)
        assertEquals(DebugSinkMessage.ECHO_REPLY, out[0].messageType)
        assertTrue(byteArrayOf(1, 2, 3).contentEquals(out[0].body))
    }

    @Test
    fun pushedBytesAreCountedAndCreditIsReturned() {
        val dispatcher = readyDispatcher()
        repeat(2) {
            dispatcher.receive(
                ControlMessage(ControlFlags.FLOW_CONTROLLED, 0xFF01, DebugSinkMessage.PUSH, 1, ByteArray(20_000)).encode()
            )
        }
        assertFalse(dispatcher.drainOutbound().none { it.messageType == CoreMessageType.CREDIT })
        assertEquals(40_000L, sink.receivedBytes)
        dispatcher.receive(ControlMessage(0, 0xFF01, DebugSinkMessage.STATS, 0, ByteArray(0)).encode())
        val stats = dispatcher.drainOutbound().first { it.messageType == DebugSinkMessage.STATS_REPLY }
        assertTrue(byteArrayOf(0, 0, 0, 0, 0, 0, 0x9C.toByte(), 0x40).contentEquals(stats.body))
    }

    @Test
    fun unknownTypesAreUnsupportedAndLifecycleCallbacksAreHarmless() {
        val dispatcher = readyDispatcher()
        val outcome = sink.handle(ControlMessage(0, 0xFF01, 0x77, 0, ByteArray(0)), dispatcher)
        assertEquals(ControlHandleOutcome.UNSUPPORTED_TYPE, outcome)
        sink.sessionDidClose(ControlCloseReason.ConnectionLost)
        sink.streamDidReset(1, 1, ControlStreamOrigin.REMOTE)
        sink.stateDidChange(ControlStateChange.Policy(true), dispatcher)
        sink.sessionDidNegotiate(NegotiatedCapability(0xFF01, 1, true, true, ByteArray(0)), dispatcher)
    }
}
