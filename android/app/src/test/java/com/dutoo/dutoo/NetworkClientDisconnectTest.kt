package com.dutoo.dutoo

import com.dutoo.dutoo.protocol.InMemoryHostPinStore
import com.dutoo.dutoo.protocol.SoftDeviceKeyStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.InputStream
import java.io.OutputStream
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

class NetworkClientDisconnectTest {

    @Test
    fun disconnectCausesServerEofAndIsIdempotent() = runBlocking {
        val server = ServerSocket(0)
        val port = server.localPort
        val configured = CountDownLatch(1)
        val sawEof = CountDownLatch(1)
        val serverFailed = AtomicBoolean(false)

        val acceptThread = startAckThenWaitForEof(server, sawEof, serverFailed)
        val client = testClient("127.0.0.1:$port")
        val reader = launch(Dispatchers.IO) {
            client.connect(
                hello = sampleHello(),
                onConfigured = { configured.countDown() },
                onVideoFrame = { }
            )
        }

        assertTrue("handshake should complete", configured.await(5, TimeUnit.SECONDS))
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
        // Client is blocked in readHandshake(); disconnect must close the
        // socket without leaking it across a later Activity recreation.
        client.disconnect()
        client.disconnect()
        assertTrue("server must see EOF", sawEof.await(5, TimeUnit.SECONDS))
        withTimeout(5_000) { reader.join() }
        acceptThread.join(5_000)
    }

    private fun testClient(hostAndPort: String): NetworkClient = NetworkClient(
        hostAndPort = hostAndPort,
        deviceKeys = SoftDeviceKeyStore(),
        hostPins = InMemoryHostPinStore(),
        deviceName = "TestDevice"
    )

    private fun sampleHello(): HelloMessage = HelloMessage(
        version = 1,
        widthPx = 1280,
        heightPx = 720,
        densityDpi = 160,
        profiles = listOf(AvcProfile(100, 31))
    )

    private fun startAckThenWaitForEof(
        server: ServerSocket,
        sawEof: CountDownLatch,
        serverFailed: AtomicBoolean
    ): Thread {
        val thread = Thread {
            try {
                server.use { listening ->
                    listening.soTimeout = 5000
                    listening.accept().use { peer ->
                        serveHandshakeThenAwaitEof(peer, sawEof)
                    }
                }
            } catch (error: Exception) {
                serverFailed.set(true)
                error.printStackTrace()
                sawEof.countDown()
            }
        }
        thread.isDaemon = true
        thread.start()
        return thread
    }

    private fun serveHandshakeThenAwaitEof(peer: Socket, sawEof: CountDownLatch) {
        val input = peer.getInputStream()
        val output = peer.getOutputStream()
        drainHello(input)
        writeHackAck(output)
        val buffer = ByteArray(64)
        while (true) {
            val count = input.read(buffer)
            if (count < 0) {
                sawEof.countDown()
                return
            }
        }
    }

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

    private fun writeHackAck(output: OutputStream) {
        val ack = byteArrayOf(
            0x48, 0x41, 0x43, 0x4B,
            0x00, 0x01,
            0x05, 0x00.toByte(),
            0x02, 0xD0.toByte(),
            0x64,
            0x1F,
            0x3C
        )
        output.write(ack)
        output.flush()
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
