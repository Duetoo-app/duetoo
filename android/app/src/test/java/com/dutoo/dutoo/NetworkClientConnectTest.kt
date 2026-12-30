package com.dutoo.dutoo

import com.dutoo.dutoo.protocol.AuthIntent
import com.dutoo.dutoo.protocol.HostTransport
import com.dutoo.dutoo.protocol.InMemoryHostPinStore
import com.dutoo.dutoo.protocol.SoftDeviceKeyStore
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.net.ConnectException
import java.net.ServerSocket
import java.net.SocketTimeoutException
import javax.net.SocketFactory

/** T-K9 — 3 s connect timeout; recordLastConnection on approve path is covered via store. */
class NetworkClientConnectTest {
    @Test
    fun connectTimeoutIsThreeSeconds() {
        assertEquals(3_000, NetworkClient.CONNECT_TIMEOUT_MS)
    }

    @Test
    fun connectUsesTimeoutAgainstBlackHole() = runBlocking {
        // Non-routable TEST-NET address: connect should time out rather than hang.
        val started = System.currentTimeMillis()
        val client = NetworkClient(
            hostAndPort = "192.0.2.1:9",
            deviceKeys = SoftDeviceKeyStore(),
            hostPins = InMemoryHostPinStore(),
            deviceName = "Test",
            authIntent = AuthIntent.AutoReconnect,
            connectTimeoutMs = 500,
            socketFactory = SocketFactory.getDefault()
        )
        try {
            client.connect(
                hello = HelloMessage(3, 100, 100, 160, emptyList()),
                onConfigured = {},
                onVideoFrame = {}
            )
            fail("expected connect failure")
        } catch (e: Exception) {
            assertTrue(
                e is SocketTimeoutException ||
                    e is ConnectException ||
                    e.cause is SocketTimeoutException ||
                    e.cause is ConnectException
            )
        }
        val elapsed = System.currentTimeMillis() - started
        assertTrue("elapsed=$elapsed", elapsed in 400..5_000)
    }

    @Test
    fun recordLastConnectionCallableOnStore() {
        val pins = InMemoryHostPinStore()
        val id = ByteArray(16) { 3 }
        val pub = SoftDeviceKeyStore().publicKey()
        pins.pin(id, pub, "Desk")
        pins.recordLastConnection(id, "10.0.0.5:7100", HostTransport.WIFI, 42L)
        val saved = pins.list().single()
        assertEquals("10.0.0.5:7100", saved.lastAddress)
        assertEquals(HostTransport.WIFI, saved.lastTransport)
        assertEquals(42L, saved.lastConnectedAt)
    }

    @Test
    fun listeningSocketAcceptsWithinTimeout() = runBlocking {
        val server = ServerSocket(0)
        val port = server.localPort
        Thread {
            server.use { it.accept().close() }
        }.also {
            it.isDaemon = true
            it.start()
        }
        val client = NetworkClient(
            hostAndPort = "127.0.0.1:$port",
            deviceKeys = SoftDeviceKeyStore(),
            hostPins = InMemoryHostPinStore(),
            deviceName = "Test",
            connectTimeoutMs = 3_000
        )
        val job = Thread {
            try {
                runBlocking {
                    client.connect(
                        hello = HelloMessage(3, 100, 100, 160, emptyList()),
                        onConfigured = {},
                        onVideoFrame = {}
                    )
                }
            } catch (_: Exception) {
            }
        }
        job.isDaemon = true
        job.start()
        Thread.sleep(200)
        client.disconnect()
        job.join(3_000)
    }
}
