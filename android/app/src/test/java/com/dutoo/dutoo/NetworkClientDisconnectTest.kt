package com.dutoo.dutoo

import com.dutoo.dutoo.castapp.EncoderProbe
import com.dutoo.dutoo.castapp.ReverseCastControl
import com.dutoo.dutoo.protocol.ControlCloseReason
import com.dutoo.dutoo.protocol.ControlHandlerContext
import com.dutoo.dutoo.protocol.ControlMessage
import com.dutoo.dutoo.protocol.ControlSendResult
import com.dutoo.dutoo.protocol.ControlStreamOrigin
import com.dutoo.dutoo.protocol.DeviceHubHandler
import com.dutoo.dutoo.protocol.DeviceHubMessages
import com.dutoo.dutoo.protocol.FileTransferControl
import com.dutoo.dutoo.protocol.InMemoryHostPinStore
import com.dutoo.dutoo.protocol.NegotiatedCapability
import com.dutoo.dutoo.protocol.SoftDeviceKeyStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.InputStream
import java.net.ServerSocket
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

class NetworkClientDisconnectTest {

    @Test
    fun disconnectCausesServerEofAndIsIdempotent() = runBlocking {
        val server = ServerSocket(0)
        val port = server.localPort
        val helloReceived = CountDownLatch(1)
        val sawEof = CountDownLatch(1)
        val serverFailed = AtomicBoolean(false)

        // Spec 012: HACK before Mac authentication aborts the client. This test
        // only asserts disconnect closes the TCP socket (idempotently).
        val acceptThread = Thread {
            try {
                server.use { listening ->
                    listening.soTimeout = 5000
                    listening.accept().use { peer ->
                        val input = peer.getInputStream()
                        drainHello(input)
                        helloReceived.countDown()
                        val buffer = ByteArray(64)
                        while (true) {
                            val count = input.read(buffer)
                            if (count < 0) {
                                sawEof.countDown()
                                break
                            }
                        }
                    }
                }
            } catch (error: Exception) {
                serverFailed.set(true)
                error.printStackTrace()
                helloReceived.countDown()
                sawEof.countDown()
            }
        }
        acceptThread.isDaemon = true
        acceptThread.start()

        val client = testClient("127.0.0.1:$port")
        val reader = launch(Dispatchers.IO) {
            try {
                client.connect(
                    hello = sampleHello(),
                    onConfigured = { },
                    onVideoFrame = { }
                )
            } catch (_: Exception) {
                // Disconnect / early close may surface as IOException.
            }
        }

        assertTrue(
            "server should receive HELLO",
            helloReceived.await(5, TimeUnit.SECONDS)
        )
        assertTrue("server thread should stay healthy", !serverFailed.get())

        client.disconnect()
        client.disconnect() // second call must not throw

        assertTrue("server must see EOF after disconnect", sawEof.await(5, TimeUnit.SECONDS))
        withTimeout(5_000) { reader.join() }
        acceptThread.join(5_000)
    }

    @Test
    fun disconnectDuringHandshakeDoesNotLeaveSocketOpen() = runBlocking {
        val server = ServerSocket(0)
        val port = server.localPort
        val helloReceived = CountDownLatch(1)
        val sawEof = CountDownLatch(1)

        val acceptThread = Thread {
            try {
                server.use { listening ->
                    listening.soTimeout = 5000
                    listening.accept().use { peer ->
                        val input = peer.getInputStream()
                        // Wait until HELLO arrives, then hold the ACK so the
                        // client is blocked inside readHandshake().
                        drainHello(input)
                        helloReceived.countDown()
                        val buffer = ByteArray(64)
                        while (true) {
                            val count = input.read(buffer)
                            if (count < 0) {
                                sawEof.countDown()
                                break
                            }
                        }
                    }
                }
            } catch (error: Exception) {
                error.printStackTrace()
                helloReceived.countDown()
                sawEof.countDown()
            }
        }
        acceptThread.isDaemon = true
        acceptThread.start()

        val client = testClient("127.0.0.1:$port")
        val reader = launch(Dispatchers.IO) {
            try {
                client.connect(
                    hello = sampleHello(),
                    onConfigured = { },
                    onVideoFrame = { }
                )
            } catch (_: Exception) {
                // Disconnect mid-handshake may surface as IOException.
            }
        }

        assertTrue(
            "server should receive HELLO before ACK",
            helloReceived.await(5, TimeUnit.SECONDS)
        )
        // Client is blocked waiting for host frames; disconnect must close the
        // socket without leaking it across a later Activity recreation.
        client.disconnect()
        client.disconnect()
        assertTrue("server must see EOF", sawEof.await(5, TimeUnit.SECONDS))
        withTimeout(5_000) { reader.join() }
        acceptThread.join(5_000)
    }

    @Test
    fun staleClientDisconnectPreservesNewerSessionControlOwnership() {
        val ownerA = Any()
        val ownerB = Any()
        val flusherA: () -> Unit = {}
        val flusherB: () -> Unit = {}
        val guardA: (() -> Unit) -> Unit = { it() }
        val guardB: (() -> Unit) -> Unit = { it() }
        val fakeProbe = EncoderProbe.Result(
            avc = EncoderProbe.CodecInfo(
                name = "fake.avc",
                mime = "video/avc",
                maxWidth = 1280,
                maxHeight = 720,
                widthAlignment = 16,
                heightAlignment = 16,
                maxFps = 30,
                cbrSupported = true
            ),
            hevc = null,
            probed = true
        )

        try {
            val hubA = DeviceHubControl.handlers(owner = ownerA).first() as DeviceHubHandler
            FileTransferControl.attachSession(ownerA, flusherA, guardA)
            ReverseCastControl.handlers(apiLevel = 30, probe = fakeProbe, owner = ownerA)
            ReverseCastControl.attachFlusher(ownerA, flusherA)
            DeviceHubControl.attachSession(ownerA, flusherA, guardA)

            // Negotiate handler A so telemetry starts for owner A.
            val cap = NegotiatedCapability(
                id = DeviceHubMessages.CAPABILITY_ID,
                revision = DeviceHubMessages.REVISION,
                canSend = true,
                canReceive = true,
                peerParams = ByteArray(0)
            )
            val ctx = fakeControlContext()
            hubA.sessionDidNegotiate(cap, ctx)
            assertTrue("telemetry should start for A", DeviceHubControl.isTelemetryRunningForTests())

            // Session B takes over all three control singletons.
            val hubB = DeviceHubControl.handlers(owner = ownerB).first() as DeviceHubHandler
            FileTransferControl.attachSession(ownerB, flusherB, guardB)
            ReverseCastControl.handlers(apiLevel = 30, probe = fakeProbe, owner = ownerB)
            val reverseHandlerB = ReverseCastControl.activeHandler
            ReverseCastControl.attachFlusher(ownerB, flusherB)
            DeviceHubControl.attachSession(ownerB, flusherB, guardB)
            hubB.sessionDidNegotiate(cap, ctx)
            assertTrue("telemetry should run for B", DeviceHubControl.isTelemetryRunningForTests())

            // Stale session A disconnects and closes its handler — B must stay intact.
            FileTransferControl.clearSession(ownerA)
            ReverseCastControl.clearSession(ownerA)
            DeviceHubControl.clearSession(ownerA)
            hubA.sessionDidClose(ControlCloseReason.ConnectionLost)

            assertSame(flusherB, FileTransferControl.pendingFlusher)
            assertSame(guardB, FileTransferControl.controlGuard)
            assertSame(flusherB, ReverseCastControl.pendingFlusher)
            assertSame(reverseHandlerB, ReverseCastControl.activeHandler)
            assertSame(flusherB, DeviceHubControl.pendingFlusher)
            assertSame(guardB, DeviceHubControl.controlGuard)
            assertSame(hubB, DeviceHubControl.activeHandler)
            assertTrue("telemetry for B must remain active", DeviceHubControl.isTelemetryRunningForTests())

            // Session B disconnects — everything clears cleanly and telemetry stops.
            FileTransferControl.clearSession(ownerB)
            ReverseCastControl.clearSession(ownerB)
            DeviceHubControl.clearSession(ownerB)

            assertNull(FileTransferControl.pendingFlusher)
            assertNull(FileTransferControl.controlGuard)
            assertNull(ReverseCastControl.pendingFlusher)
            assertNull(ReverseCastControl.activeHandler)
            assertNull(DeviceHubControl.pendingFlusher)
            assertNull(DeviceHubControl.controlGuard)
            assertNull(DeviceHubControl.activeHandler)
            assertFalse("telemetry for B must stop", DeviceHubControl.isTelemetryRunningForTests())
        } finally {
            FileTransferControl.clearSession(ownerA)
            FileTransferControl.clearSession(ownerB)
            ReverseCastControl.clearSession(ownerA)
            ReverseCastControl.clearSession(ownerB)
            DeviceHubControl.clearSession()
        }
    }

    @Test
    fun disconnectBeforeConnectPreventsLateControlAttachment() = runBlocking {
        val sentinelOwner = Any()
        val sentinelFlusher: () -> Unit = {}
        val sentinelGuard: (() -> Unit) -> Unit = { it() }
        FileTransferControl.attachSession(sentinelOwner, sentinelFlusher, sentinelGuard)
        ReverseCastControl.attachFlusher(sentinelOwner, sentinelFlusher)
        DeviceHubControl.attachSession(sentinelOwner, sentinelFlusher, sentinelGuard)

        try {
            val server = ServerSocket(0)
            val port = server.localPort
            val acceptThread = Thread {
                try {
                    server.use { listening ->
                        listening.soTimeout = 2000
                        listening.accept().close()
                    }
                } catch (_: Exception) {
                }
            }
            acceptThread.isDaemon = true
            acceptThread.start()

            val closedClient = testClient("127.0.0.1:$port")
            closedClient.disconnect()
            closedClient.connect(
                hello = sampleHello(),
                onConfigured = {},
                onVideoFrame = {}
            )
            acceptThread.join(2000)

            assertSame(sentinelFlusher, FileTransferControl.pendingFlusher)
            assertSame(sentinelGuard, FileTransferControl.controlGuard)
            assertSame(sentinelFlusher, ReverseCastControl.pendingFlusher)
            assertSame(sentinelFlusher, DeviceHubControl.pendingFlusher)
            assertSame(sentinelGuard, DeviceHubControl.controlGuard)
        } finally {
            FileTransferControl.clearSession(sentinelOwner)
            ReverseCastControl.clearSession(sentinelOwner)
            DeviceHubControl.clearSession()
        }
    }

    private fun fakeControlContext(): ControlHandlerContext = object : ControlHandlerContext {
        override val deviceId: ByteArray = byteArrayOf(1, 2, 3, 4)
        override val permission: Int = 0
        override val channelState = com.dutoo.dutoo.protocol.ControlChannelState.Ready
        override val now: Long = 0L
        override val linkHealth = com.dutoo.dutoo.protocol.ControlLinkHealth.IDLE
        override fun send(message: ControlMessage): ControlSendResult = ControlSendResult.Queued
        override fun requestStream(): Long = 1L
        override fun closeStream(streamId: Long) = Unit
        override fun resetStream(streamId: Long, code: Int) = Unit
        override fun grantCredit(streamId: Long, bytes: Long) = Unit
        override fun consumed(streamId: Long, bytes: Long) = Unit
    }

    private fun testClient(hostAndPort: String): NetworkClient = NetworkClient(
        hostAndPort = hostAndPort,
        deviceKeys = SoftDeviceKeyStore(),
        hostPins = InMemoryHostPinStore(),
        deviceName = "TestDevice"
    )

    private fun sampleHello(): HelloMessage = HelloMessage(
        version = 3,
        widthPx = 1280,
        heightPx = 720,
        densityDpi = 160,
        profiles = listOf(AvcProfile(100, 31))
    )

    private fun drainHello(input: InputStream) {
        val header = ByteArray(13)
        readFully(input, header)
        var remaining = header[12].toInt() and 0xFF
        remaining *= 2
        while (remaining > 0) {
            val skip = ByteArray(remaining)
            val n = input.read(skip)
            if (n < 0) error("EOF in HELLO profiles")
            remaining -= n
        }
    }

    private fun readFully(input: InputStream, buffer: ByteArray) {
        var filled = 0
        while (filled < buffer.size) {
            val n = input.read(buffer, filled, buffer.size - filled)
            if (n < 0) error("EOF before HELLO")
            filled += n
        }
    }
}
