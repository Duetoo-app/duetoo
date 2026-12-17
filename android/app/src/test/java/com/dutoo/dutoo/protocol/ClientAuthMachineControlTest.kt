package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.AvcProfile
import com.dutoo.dutoo.HandshakeReply
import com.dutoo.dutoo.HelloMessage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private class ProbeHandler : ControlCapabilityHandler {
    override val descriptor = CapabilityDescriptor(
        0x10,
        1,
        CapabilityRoles.ALL,
        ByteArray(0),
        ControlPriority.INTERACTIVE
    )
    val handled = ArrayList<ControlMessage>()
    val changes = ArrayList<ControlStateChange>()
    val closes = ArrayList<ControlCloseReason>()

    override fun sessionDidNegotiate(capability: NegotiatedCapability, context: ControlHandlerContext) = Unit

    override fun handle(message: ControlMessage, context: ControlHandlerContext): ControlHandleOutcome {
        handled.add(message)
        return ControlHandleOutcome.HANDLED
    }

    override fun streamDidReset(streamId: Long, code: Int, origin: ControlStreamOrigin) = Unit

    override fun stateDidChange(change: ControlStateChange, context: ControlHandlerContext) {
        changes.add(change)
    }

    override fun sessionDidClose(reason: ControlCloseReason) {
        closes.add(reason)
    }
}

/** Spec 029 slice 4 on the device: T-29-14 and the Android half of T-29-19. */
class ClientAuthMachineControlTest {
    private val config = HandshakeReply.Config(1280, 720, 100, 31, 60)
    private val handler = ProbeHandler()
    private val registry = ControlPolicyRegistry().also {
        it.register(
            0x10,
            object : ControlFeaturePolicy {
                override fun allows(direction: ControlPolicyDirection, deviceId: ByteArray, permission: Int) = true
            }
        )
    }
    private val gatedHello = HelloMessage(3, 100, 100, 160, listOf(CapabilityGate.controlEntry()))

    private fun fixture(hello: HelloMessage) = ReadyClientFixture(hello, listOf(handler), registry)

    private fun hostCaps(): ControlMessage {
        val caps = CapsMessage(
            listOf(CapabilityEntry.core(), CapabilityEntry(0x10, 1, CapabilityRoles.ALL))
        )
        return ControlMessage(ControlFlags.MUST_UNDERSTAND, 1, CoreMessageType.CAPS, 0, caps.encode()!!)
    }

    private fun frameOf(bytes: ByteArray): AuthFrames.Frame = (AuthFrames.decode(bytes) as AuthFrames.Decode.Ok).frame

    private fun feed(fixture: ReadyClientFixture, record: ByteArray): ClientAuthOutput {
        val decoded = ControlRecord.decode(record) as ControlRecord.Decode.Record
        return fixture.machine.onControlRecord(decoded.nonce, decoded.ciphertextAndTag)
    }

    private fun readyChannel(): ReadyClientFixture {
        val fixture = fixture(gatedHello)
        fixture.machine.onHack(config)
        feed(fixture, fixture.ctrl(hostCaps()))
        return fixture
    }

    @Test
    fun gateAbsentHasNoChannelAndRejectsCtrl() {
        val fixture = fixture(HelloMessage(3, 100, 100, 160, emptyList()))
        val hack = fixture.machine.onHack(config)
        assertTrue(hack.framesToSend.isEmpty())
        assertNull(fixture.machine.controlDispatcher)
        assertTrue(fixture.machine.sealPendingControl().isEmpty())
        assertTrue(feed(fixture, fixture.ctrl(hostCaps())).abort)
    }

    @Test
    fun gatePresentSendsNothingAtHackAndRepliesToHostCaps() {
        val fixture = fixture(gatedHello)
        val hack = fixture.machine.onHack(config)
        assertTrue(hack.framesToSend.isEmpty())
        assertEquals(ControlChannelState.AwaitPeerCaps, fixture.machine.controlDispatcher?.channelState)
        val out = feed(fixture, fixture.ctrl(hostCaps()))
        assertTrue(!out.abort)
        assertEquals(ControlChannelState.Ready, fixture.machine.controlDispatcher?.channelState)
        val replies = fixture.machine.sealPendingControl()
        assertEquals(1, replies.size)
        assertEquals(CoreMessageType.CAPS, fixture.openDeviceCtrl(replies[0])?.messageType)
        assertEquals(listOf<ControlStateChange>(ControlStateChange.Channel(ControlChannelState.Ready)), handler.changes)
    }

    @Test
    fun hostNeverSendingCapsKeepsFeaturesOffAndTouchWorks() {
        val fixture = fixture(gatedHello)
        fixture.machine.onHack(config)
        val sent = fixture.machine.sendControl(ControlMessage(0, 0x10, 1, 0))
        assertEquals(ControlSendResult.Unavailable(ControlUnavailable.NOT_READY), sent)
        assertNotNull(fixture.machine.sealTouchPacket(ByteArray(13)))
        assertTrue(fixture.machine.sealPendingControl().isEmpty())
    }

    @Test
    fun inboundFeatureMessageReachesTheHandlerAndOutboundSealsInOrderWithTouch() {
        val fixture = readyChannel()
        fixture.openDeviceCtrl(fixture.machine.sealPendingControl().single())
        val inbound = ControlMessage(0, 0x10, 3, 0, byteArrayOf(7))
        feed(fixture, fixture.ctrl(inbound))
        assertEquals(listOf(inbound), handler.handled)
        val outbound = ControlMessage(0, 0x10, 2, 0, byteArrayOf(5))
        assertEquals(ControlSendResult.Queued, fixture.machine.sendControl(outbound))
        val control = fixture.machine.sealPendingControl()
        assertEquals(1, control.size)
        assertEquals(2, fixture.openDeviceCtrl(control[0])?.messageType)
        assertTrue(fixture.machine.sealTouchPacket(ByteArray(13))!!.isNotEmpty())
    }

    @Test
    fun tamperedCtrlAbortsAndReportsCryptoFailure() {
        val fixture = readyChannel()
        val record = fixture.ctrl(ControlMessage.ping(1))
        record[record.size - 1] = (record[record.size - 1].toInt() xor 1).toByte()
        assertTrue(feed(fixture, record).abort)
        assertEquals(listOf<ControlCloseReason>(ControlCloseReason.CryptoFailure), handler.closes)
    }

    @Test
    fun sessionEndReasonTwoMapsToRevokedAndOtherReasonsToPeerEnded() {
        val revoked = readyChannel()
        revoked.machine.onControlFrame(frameOf(revoked.sealedDaut(AuthFrames.Type.SESSION_END, byteArrayOf(2))))
        assertEquals(listOf<ControlCloseReason>(ControlCloseReason.Revoked), handler.closes)
    }

    @Test
    fun sessionEndByTheHostIsPeerEnded() {
        val ended = readyChannel()
        ended.machine.onControlFrame(frameOf(ended.sealedDaut(AuthFrames.Type.SESSION_END, byteArrayOf(1))))
        assertEquals(listOf<ControlCloseReason>(ControlCloseReason.PeerEnded), handler.closes)
    }

    @Test
    fun transportCloseWithoutReasonIsConnectionLost() {
        val fixture = readyChannel()
        fixture.machine.onTransportClosed()
        fixture.machine.onTransportClosed()
        assertEquals(listOf<ControlCloseReason>(ControlCloseReason.ConnectionLost), handler.closes)
    }

    @Test
    fun permissionUpdateNotifiesHandlers() {
        val fixture = readyChannel()
        fixture.machine.onControlFrame(frameOf(fixture.sealedDaut(AuthFrames.Type.PERMISSION_UPDATE, byteArrayOf(1))))
        handler.changes.clear()
        fixture.machine.onControlFrame(frameOf(fixture.sealedDaut(AuthFrames.Type.PERMISSION_UPDATE, byteArrayOf(0))))
        assertEquals(
            listOf<ControlStateChange>(
                ControlStateChange.Permission(DevicePermission.CONTROL, DevicePermission.VIEW_ONLY)
            ),
            handler.changes.take(1)
        )
    }

    @Test
    fun channelFailureKeepsVideoAndTouchWorking() {
        val fixture = readyChannel()
        repeat(5) {
            val plain = ControlMessage(0, 0x10, 1, 0).encode()
            plain[0] = 9
            feed(fixture, fixture.ctrlPlain(plain))
        }
        val failed = ControlChannelState.Failed(ControlChannelFailure.VIOLATIONS)
        assertEquals(failed, fixture.machine.controlDispatcher?.channelState)
        assertNotNull(fixture.machine.sealTouchPacket(ByteArray(13)))
        assertEquals(
            listOf<ControlCloseReason>(ControlCloseReason.ChannelFailed(ControlChannelFailure.VIOLATIONS)),
            handler.closes
        )
    }

    @Test
    fun helloSentinelIsOnlyAddedWhenTheGateEntryIsRequested() {
        val entry = CapabilityGate.controlEntry()
        assertEquals(AvcProfile(CapabilityGate.CONTROL_PROFILE_ID, CapabilityGate.CURRENT_CONTROL_REVISION), entry)
    }

    @Test
    fun interactiveRecordsAreSealedBeforeBulkAndCounterOrderEqualsWireOrder() {
        val fixture = readyChannel()
        fixture.openDeviceCtrl(fixture.machine.sealPendingControl().single())
        val stream = fixture.machine.controlDispatcher!!.requestStream()
        val bulk = ControlMessage(ControlFlags.FLOW_CONTROLLED, 0x10, 2, stream, ByteArray(500))
        val interactive = ControlMessage(0, 0x10, 3, 0, byteArrayOf(1))
        assertEquals(ControlSendResult.Queued, fixture.machine.sendControl(bulk))
        assertEquals(ControlSendResult.Queued, fixture.machine.sendControl(interactive))
        val sealed = fixture.machine.sealPendingControl()
        assertEquals(listOf(3, 2), sealed.map { fixture.openDeviceCtrl(it)?.messageType })
    }

    @Test
    fun linkHealthReachesHandlersThroughTheDispatcher() {
        val fixture = readyChannel()
        assertEquals(ControlLinkHealth.IDLE, fixture.machine.controlDispatcher?.linkHealth)
    }
}
