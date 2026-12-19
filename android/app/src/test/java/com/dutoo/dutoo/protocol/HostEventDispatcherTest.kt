package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.HandshakeReply
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.IOException

class HostEventDispatcherTest {
    private class RecordingSink : HostEventSink {
        val sent = ArrayList<ByteArray>()
        val uis = ArrayList<PairingUiState>()
        val configs = ArrayList<HandshakeReply.Config>()
        val videos = ArrayList<ByteArray>()
        var flushes = 0

        override fun send(frames: List<ByteArray>) {
            sent.addAll(frames)
        }

        override fun onUi(ui: PairingUiState) {
            uis.add(ui)
        }

        override fun onConfigured(config: HandshakeReply.Config) {
            configs.add(config)
        }

        override fun onVideoFrame(plain: ByteArray) {
            videos.add(plain)
        }

        override fun flushControl() {
            flushes++
        }
    }

    private val config = HandshakeReply.Config(1280, 720, 100, 31, 60)

    @Test
    fun configuredAfterHackAndVideoIsDelivered() {
        val fixture = ReadyClientFixture()
        val sink = RecordingSink()
        val dispatcher = HostEventDispatcher(fixture.machine, sink)

        val outcome = dispatcher.dispatch(
            listOf(
                HostStreamParser.Event.Handshake(config),
                HostStreamParser.Event.Video(
                    fixture.vidf(byteArrayOf(9, 8, 7)).copyOfRange(8, 8 + 12 + 3 + 16)
                )
            )
        )

        assertEquals(HostEventDispatcher.Outcome.CONTINUE, outcome)
        assertTrue(dispatcher.configured)
        assertEquals(listOf(config), sink.configs)
        assertEquals(1, sink.videos.size)
        assertArrayEquals(byteArrayOf(9, 8, 7), sink.videos[0])
    }

    @Test
    fun secondHackDoesNotReconfigure() {
        val fixture = ReadyClientFixture()
        val sink = RecordingSink()
        val dispatcher = HostEventDispatcher(fixture.machine, sink)

        dispatcher.dispatch(listOf(HostStreamParser.Event.Handshake(config)))
        dispatcher.dispatch(listOf(HostStreamParser.Event.Handshake(config)))

        assertEquals(1, sink.configs.size)
    }

    @Test
    fun videoBeforeConfiguredIsDropped() {
        val fixture = ReadyClientFixture()
        val sink = RecordingSink()
        val dispatcher = HostEventDispatcher(fixture.machine, sink)

        dispatcher.dispatch(
            listOf(HostStreamParser.Event.Video(ByteArray(40)))
        )

        assertFalse(dispatcher.configured)
        assertTrue(sink.videos.isEmpty())
    }

    @Test
    fun undecryptableVideoThrows() {
        val fixture = ReadyClientFixture()
        val dispatcher = HostEventDispatcher(fixture.machine, RecordingSink())
        dispatcher.dispatch(listOf(HostStreamParser.Event.Handshake(config)))

        try {
            dispatcher.dispatch(listOf(HostStreamParser.Event.Video(ByteArray(40))))
            fail("expected IOException")
        } catch (expected: IOException) {
            assertEquals("video decrypt failed", expected.message)
        }
    }

    @Test
    fun hostErrorReplyPublishesUiThenThrows() {
        val fixture = ReadyClientFixture()
        val sink = RecordingSink()
        val dispatcher = HostEventDispatcher(fixture.machine, sink)

        try {
            dispatcher.dispatch(
                listOf(
                    HostStreamParser.Event.Handshake(
                        HandshakeReply.Error(AuthFrames.Herr.PAIRING_DENIED)
                    )
                )
            )
            fail("expected IOException")
        } catch (expected: IOException) {
            assertEquals(
                AuthFrames.herrMessage(AuthFrames.Herr.PAIRING_DENIED),
                expected.message
            )
        }
        assertEquals(ClientAuthState.Declined, sink.uis.last().state)
    }

    @Test
    fun hackBeforeTransportReadyAborts() {
        val machine = ClientAuthMachine(
            SoftDeviceKeyStore(),
            InMemoryHostPinStore(),
            "Tab",
            "1.1.1.1"
        )
        val sink = RecordingSink()
        val dispatcher = HostEventDispatcher(machine, sink)

        val outcome = dispatcher.dispatch(
            listOf(HostStreamParser.Event.Handshake(config))
        )

        assertEquals(HostEventDispatcher.Outcome.ABORT, outcome)
        assertFalse(dispatcher.configured)
        assertTrue(sink.configs.isEmpty())
    }

    @Test
    fun abortingControlFrameStopsLaterEvents() {
        val fixture = ReadyClientFixture()
        val sink = RecordingSink()
        val dispatcher = HostEventDispatcher(fixture.machine, sink)
        dispatcher.dispatch(listOf(HostStreamParser.Event.Handshake(config)))
        val end = fixture.sealedDaut(AuthFrames.Type.SESSION_END, byteArrayOf(2))
        val events = HostStreamParser().append(end).events +
            HostStreamParser.Event.Video(ByteArray(40))

        val outcome = dispatcher.dispatch(events)

        assertEquals(HostEventDispatcher.Outcome.ABORT, outcome)
        assertEquals(ClientAuthState.Failed, sink.uis.last().state)
        assertTrue(sink.videos.isEmpty())
    }

    @Test
    fun controlFrameWritesFramesAndPublishesUi() {
        val fixture = ReadyClientFixture()
        val sink = RecordingSink()
        val dispatcher = HostEventDispatcher(fixture.machine, sink)
        val update = fixture.sealedDaut(
            AuthFrames.Type.PERMISSION_UPDATE,
            byteArrayOf(DevicePermission.CONTROL.toByte())
        )

        dispatcher.dispatch(HostStreamParser().append(update).events)

        assertEquals(DevicePermission.CONTROL, fixture.machine.currentPermission)
        assertEquals(DevicePermission.CONTROL, sink.uis.last().permission)
        assertTrue(sink.sent.isEmpty())
    }

    @Test
    fun videoFollowedBySealedControlInOneChunkOpensBothInOrder() {
        val fixture = ReadyClientFixture()
        val sink = RecordingSink()
        val dispatcher = HostEventDispatcher(fixture.machine, sink)
        dispatcher.dispatch(listOf(HostStreamParser.Event.Handshake(config)))
        val chunk = fixture.vidf(byteArrayOf(4, 5, 6)) +
            fixture.sealedDaut(
                AuthFrames.Type.PERMISSION_UPDATE,
                byteArrayOf(DevicePermission.CONTROL.toByte())
            )

        val outcome = dispatcher.dispatch(HostStreamParser().append(chunk).events)

        assertEquals(HostEventDispatcher.Outcome.CONTINUE, outcome)
        assertEquals(1, sink.videos.size)
        assertArrayEquals(byteArrayOf(4, 5, 6), sink.videos[0])
        assertEquals(DevicePermission.CONTROL, fixture.machine.currentPermission)
    }

    @Test
    fun videoFollowedByDisplayModeInOneChunkOpensBothInOrder() {
        val fixture = ReadyClientFixture()
        val sink = RecordingSink()
        val dispatcher = HostEventDispatcher(fixture.machine, sink)
        dispatcher.dispatch(listOf(HostStreamParser.Event.Handshake(config)))
        val chunk = fixture.vidf(byteArrayOf(1)) +
            fixture.sealedDaut(AuthFrames.Type.DISPLAY_MODE, byteArrayOf(1)) +
            fixture.vidf(byteArrayOf(2))

        dispatcher.dispatch(HostStreamParser().append(chunk).events)

        assertEquals(2, sink.videos.size)
        assertEquals(1, sink.uis.last().displayMode)
    }

    @Test
    fun ctrlRecordsAreOpenedInWireOrderAndFlushedAfterwards() {
        val hello = com.dutoo.dutoo.HelloMessage(3, 100, 100, 160, listOf(CapabilityGate.controlEntry()))
        val fixture = ReadyClientFixture(hello)
        val sink = RecordingSink()
        val dispatcher = HostEventDispatcher(fixture.machine, sink)
        val caps = CapsMessage(listOf(CapabilityEntry.core())).encode()!!
        val capsRecord = ControlRecord.decode(
            fixture.ctrl(ControlMessage(ControlFlags.MUST_UNDERSTAND, 1, CoreMessageType.CAPS, 0, caps))
        ) as ControlRecord.Decode.Record

        val outcome = dispatcher.dispatch(
            listOf(
                HostStreamParser.Event.Handshake(config),
                HostStreamParser.Event.Ctrl(capsRecord.nonce, capsRecord.ciphertextAndTag)
            )
        )

        assertEquals(HostEventDispatcher.Outcome.CONTINUE, outcome)
        assertEquals(1, sink.flushes)
    }

    @Test
    fun tamperedCtrlAbortsTheDispatch() {
        val hello = com.dutoo.dutoo.HelloMessage(3, 100, 100, 160, listOf(CapabilityGate.controlEntry()))
        val fixture = ReadyClientFixture(hello)
        val sink = RecordingSink()
        val dispatcher = HostEventDispatcher(fixture.machine, sink)
        dispatcher.dispatch(listOf(HostStreamParser.Event.Handshake(config)))
        val decoded = ControlRecord.decode(fixture.ctrl(ControlMessage.ping(1))) as ControlRecord.Decode.Record
        decoded.ciphertextAndTag[0] = (decoded.ciphertextAndTag[0].toInt() xor 1).toByte()
        val outcome = dispatcher.dispatch(
            listOf(HostStreamParser.Event.Ctrl(decoded.nonce, decoded.ciphertextAndTag))
        )
        assertEquals(HostEventDispatcher.Outcome.ABORT, outcome)
    }
}
