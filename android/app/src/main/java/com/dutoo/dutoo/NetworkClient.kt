@file:Suppress("ReturnCount")

package com.dutoo.dutoo

import com.dutoo.dutoo.castapp.ReverseCastControl
import com.dutoo.dutoo.protocol.AuthIntent
import com.dutoo.dutoo.protocol.ClientAuthMachine
import com.dutoo.dutoo.protocol.ClientAuthState
import com.dutoo.dutoo.protocol.ClientAuthTimeoutPolicy
import com.dutoo.dutoo.protocol.ClipboardConsentStore
import com.dutoo.dutoo.protocol.ClipboardControl
import com.dutoo.dutoo.protocol.ClipboardIndicatorEvent
import com.dutoo.dutoo.protocol.ControlCapabilityHandler
import com.dutoo.dutoo.protocol.ControlMessage
import com.dutoo.dutoo.protocol.ControlPolicyRegistry
import com.dutoo.dutoo.protocol.ControlSendResult
import com.dutoo.dutoo.protocol.ControlUnavailable
import com.dutoo.dutoo.protocol.DeviceKeyStore
import com.dutoo.dutoo.protocol.DevicePermission
import com.dutoo.dutoo.protocol.FileSource
import com.dutoo.dutoo.protocol.FileTransferControl
import com.dutoo.dutoo.protocol.HostEventDispatcher
import com.dutoo.dutoo.protocol.HostEventSink
import com.dutoo.dutoo.protocol.HostPinStore
import com.dutoo.dutoo.protocol.HostStreamParser
import com.dutoo.dutoo.protocol.HostTransport
import com.dutoo.dutoo.protocol.InMemoryClipboardConsentStore
import com.dutoo.dutoo.protocol.NotificationControl
import com.dutoo.dutoo.protocol.PairingUiState
import com.dutoo.dutoo.protocol.PermissionPolicy
import com.dutoo.dutoo.protocol.QrPairingPayload
import com.dutoo.dutoo.protocol.SerializedRecordWriter
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.DataInputStream
import java.io.DataOutputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.net.SocketTimeoutException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import javax.net.SocketFactory

/**
 * TCP client. Production call sites must pass Keystore + Prefs stores via
 * [com.dutoo.dutoo.protocol.NetworkClients.production]. Soft stores are test-only.
 */
@Suppress("LongParameterList")
class NetworkClient(
    private val hostAndPort: String,
    private val deviceKeys: DeviceKeyStore,
    private val hostPins: HostPinStore,
    private val deviceName: String,
    private val scannedQr: QrPairingPayload? = null,
    private val authIntent: AuthIntent = AuthIntent.Manual,
    private val connectTimeoutMs: Int = CONNECT_TIMEOUT_MS,
    private val socketFactory: SocketFactory = SocketFactory.getDefault(),
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val hostTrust: HostTrustBroadcaster? = null,
    private val transport: HostTransport = HostTransport.WIFI,
    private val clipboardConsent: ClipboardConsentStore = InMemoryClipboardConsentStore(),
    private val onClipboardIndicate: (ClipboardIndicatorEvent) -> Unit = {},
    private val onClipboardPrompt: (ByteArray) -> Unit = {},
    private val clipboardPort: AndroidClipboardPort? = null
) {
    /** Expose store types for production-path assertions. */
    val deviceKeyStoreType: Class<out DeviceKeyStore> get() = deviceKeys.javaClass
    val hostPinStoreType: Class<out HostPinStore> get() = hostPins.javaClass

    private var socket: Socket? = null
    private var inputStream: DataInputStream? = null
    private var outputStream: DataOutputStream? = null
    private var auth: ClientAuthMachine? = null
    private val writer = SerializedRecordWriter { outputStream }
    private var controlFlushExecutor: java.util.concurrent.ExecutorService? = null

    @Volatile
    private var isConnected = false

    @Volatile
    private var closed = false

    @Volatile
    var pairingUi: PairingUiState? = null
        private set

    /** Link watchdog for S3; arms after the first DISPLAY_MODE keepalive. */
    val linkWatchdog = LinkWatchdog()

    suspend fun testConnection(): Boolean = withContext(Dispatchers.IO) {
        try {
            val (host, port) = parseHostPort()
            val testSocket = socketFactory.createSocket()
            testSocket.connect(InetSocketAddress(host, port), 5000)
            testSocket.close()
            true
        } catch (e: Exception) {
            false
        }
    }

    suspend fun connect(
        hello: HelloMessage,
        onConfigured: (HandshakeReply.Config) -> Unit,
        onVideoFrame: (ByteArray) -> Unit,
        onPairingUi: (PairingUiState) -> Unit = {}
    ) = withContext(Dispatchers.IO) {
        val (host, port) = parseHostPort()

        val opened = socketFactory.createSocket()
        try {
            opened.connect(InetSocketAddress(host, port), connectTimeoutMs)
        } catch (e: Exception) {
            opened.close()
            throw e
        }
        if (closed) {
            opened.close()
            return@withContext
        }
        opened.tcpNoDelay = true
        // Short read timeout so Connecting / WaitingForMac can expire cleanly.
        opened.soTimeout = 1_000
        val input = DataInputStream(opened.getInputStream())
        val output = DataOutputStream(opened.getOutputStream())
        synchronized(this) {
            if (closed) {
                opened.close()
                return@withContext
            }
            socket = opened
            inputStream = input
            outputStream = output
        }

        if (closed) {
            opened.close()
            return@withContext
        }
        val (handlers, registry) = makeControlSetup()
        val machine = ClientAuthMachine(
            keys = deviceKeys,
            pins = hostPins,
            deviceName = deviceName,
            hostAddress = host,
            scannedQr = scannedQr,
            authIntent = authIntent,
            controlHandlers = handlers,
            controlRegistry = registry
        )
        val flushExecutor = java.util.concurrent.Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "duetoo-ctrl-flush").apply { isDaemon = true }
        }
        val flusher: () -> Unit = {
            if (!flushExecutor.isShutdown) {
                flushExecutor.execute {
                    if (closed) return@execute
                    try {
                        writer.writeFrames { machine.sealPendingControl() }
                    } catch (e: Exception) {
                        android.util.Log.w("NetworkClient", "control flush failed", e)
                    }
                }
            }
        }
        val guard: (() -> Unit) -> Unit = { block -> machine.withControlLock(block) }
        val abortedBeforeAttach = synchronized(this) {
            if (closed) {
                true
            } else {
                auth = machine
                linkWatchdog.reset()
                controlFlushExecutor?.shutdownNow()
                controlFlushExecutor = flushExecutor
                FileTransferControl.attachSession(this, flusher, guard)
                ReverseCastControl.attachFlusher(this, flusher)
                DeviceHubControl.attachSession(this, flusher, guard)
                false
            }
        }
        if (abortedBeforeAttach) {
            flushExecutor.shutdownNow()
            FileTransferControl.clearSession(this)
            ReverseCastControl.clearSession(this)
            DeviceHubControl.clearSession(this)
            disconnect()
            return@withContext
        }
        val start = machine.start(hello.copy(version = 3))
        writeAll(start.framesToSend)
        start.ui?.let {
            pairingUi = it
            onPairingUi(it)
        }
        start.hostTrust?.let { hostTrust?.notify(it) }
        val waitStartedAt = clockMs()

        val parser = HostStreamParser()
        val chunk = ByteArray(64 * 1024)
        val emitUi = onPairingUi
        val emitConfigured = onConfigured
        val emitVideo = onVideoFrame
        val dispatcher = HostEventDispatcher(
            machine,
            object : HostEventSink {
                override fun send(frames: List<ByteArray>) = writeAll(frames)

                override fun onUi(ui: PairingUiState) {
                    pairingUi = ui
                    emitUi(ui)
                }

                override fun onConfigured(config: HandshakeReply.Config) {
                    isConnected = true
                    // Streaming reads can block longer once approved; keep a
                    // short poll so the link watchdog can fire (FR-020-20).
                    opened.soTimeout = 1_000
                    machine.currentHostId()?.let { id ->
                        val effectiveTransport = if (
                            host == "127.0.0.1" || host == "localhost" || host == "::1"
                        ) {
                            HostTransport.USB_CABLE
                        } else {
                            transport
                        }
                        hostPins.recordLastConnection(
                            id,
                            hostAndPort,
                            effectiveTransport,
                            clockMs()
                        )
                    }
                    emitConfigured(config)
                }

                override fun onVideoFrame(plain: ByteArray) {
                    linkWatchdog.onByteReceived(clockMs(), isKeepalive = false)
                    emitVideo(plain)
                }

                override fun flushControl() {
                    writer.writeFrames { machine.sealPendingControl() }
                }

                override fun onHostTrust(event: HostTrustEvent) {
                    hostTrust?.notify(event)
                }

                override fun onControlFrame(type: Int) {
                    val keepalive = type ==
                        com.dutoo.dutoo.protocol.AuthFrames.Type.DISPLAY_MODE &&
                        machine.isStreamingApproved()
                    linkWatchdog.onByteReceived(clockMs(), isKeepalive = keepalive)
                }
            }
        )
        fun drainPendingClipboard() {
            ClipboardFocusBridge.takePending()?.let { pending ->
                val clipHandler = ClipboardControl.sharedHandler
                val clipDisp = machine.controlDispatcher
                if (clipHandler != null && clipDisp != null) {
                    clipHandler.onFocusRead(
                        hostId = clipDisp.deviceId,
                        info = pending.info,
                        text = pending.text,
                        nowMs = pending.nowMs,
                        context = clipDisp
                    )
                    writer.writeFrames { machine.sealPendingControl() }
                }
            }
        }
        ClipboardFocusBridge.onPendingReady = {
            if (!closed) {
                kotlinx.coroutines.CoroutineScope(Dispatchers.IO).launch {
                    runCatching { drainPendingClipboard() }
                }
            }
        }
        try {
            while (!closed) {
                try {
                    drainPendingClipboard()
                    val count = inputStream!!.read(chunk)
                    if (count < 0) break
                    linkWatchdog.onByteReceived(clockMs(), isKeepalive = false)
                    val demux = parser.append(chunk.copyOf(count))
                    if (dispatcher.dispatch(demux.events) == HostEventDispatcher.Outcome.ABORT) {
                        disconnect()
                        return@withContext
                    }
                } catch (e: SocketTimeoutException) {
                    if (dispatcher.configured) {
                        if (linkWatchdog.isTimedOut(clockMs())) {
                            disconnect()
                            throw java.io.IOException("Link liveness timeout", e)
                        }
                        continue
                    }
                    if (ClientAuthTimeoutPolicy.shouldFail(
                            state = machine.currentState,
                            elapsedMs = clockMs() - waitStartedAt,
                            intent = authIntent
                        )
                    ) {
                        val timedOut = PairingUiState(
                            state = ClientAuthState.Failed,
                            message = ClientAuthTimeoutPolicy.TIMEOUT_MESSAGE,
                            hostAddress = host
                        )
                        pairingUi = timedOut
                        onPairingUi(timedOut)
                        disconnect()
                        throw java.io.IOException(
                            ClientAuthTimeoutPolicy.TIMEOUT_MESSAGE,
                            e
                        )
                    }
                } catch (e: Exception) {
                    if (isConnected && !closed) {
                        throw e
                    }
                    break
                }
            }
        } finally {
            ClipboardFocusBridge.onPendingReady = null
        }
    }

    /** Queues a feature message and sends whatever the channel releases (Spec 029). */
    fun sendControl(message: ControlMessage): ControlSendResult {
        val machine = auth ?: return ControlSendResult.Unavailable(ControlUnavailable.NOT_READY)
        val result = machine.sendControl(message)
        try {
            writer.writeFrames { machine.sealPendingControl() }
        } catch (_: java.io.IOException) {
            // The reader loop observes the broken socket and closes the session.
        }
        return result
    }

    /**
     * Offers local files over the negotiated file-transfer capability.
     * Each triple is (source, display name, mime type).
     */
    fun offerFiles(files: List<Triple<FileSource, String, String>>): Boolean {
        val machine = auth ?: return false
        val dispatcher = machine.controlDispatcher ?: return false
        val handler = FileTransferControl.handler ?: return false
        handler.offerFiles(files, dispatcher)
        try {
            writer.writeFrames { machine.sealPendingControl() }
        } catch (_: java.io.IOException) {
            return false
        }
        return true
    }

    private fun writeAll(frames: List<ByteArray>) = writer.writeAll(frames)

    fun writeTouch(event: TouchEvent) {
        if (!isConnected || closed || outputStream == null) return
        val permission = auth?.currentPermission ?: DevicePermission.VIEW_ONLY
        if (!PermissionPolicy.shouldSendTouches(permission)) return

        try {
            val buffer = ByteBuffer.allocate(13)
            buffer.order(ByteOrder.BIG_ENDIAN)

            buffer.put(
                when (event.type) {
                    TouchEventType.DOWN -> 0
                    TouchEventType.MOVE -> 1
                    TouchEventType.UP -> 2
                    TouchEventType.SCROLL -> 3
                    TouchEventType.RIGHT_DOWN -> 4
                    TouchEventType.RIGHT_UP -> 5
                    TouchEventType.PINCH -> 6
                }
            )

            buffer.putFloat(event.x)
            buffer.putFloat(event.y)
            buffer.putFloat(event.pressure)

            val machine = auth ?: return
            writer.write { machine.sealTouchPacket(buffer.array()) }
        } catch (e: Exception) {
            // Ignore send errors
        }
    }

    @Synchronized
    fun disconnect() {
        closed = true
        isConnected = false
        FileTransferControl.clearSession(this)
        controlFlushExecutor?.shutdownNow()
        controlFlushExecutor = null
        ReverseCastControl.clearSession(this)
        DeviceHubControl.clearSession(this)

        try {
            inputStream?.close()
            outputStream?.close()
            socket?.close()
        } catch (_: Exception) {
            // Ignore close errors — disconnect is idempotent.
        }

        socket = null
        inputStream = null
        outputStream = null
        auth?.onTransportClosed()
    }

    private fun makeControlSetup(): Pair<List<ControlCapabilityHandler>, ControlPolicyRegistry> {
        val port = clipboardPort
        val (clipboardHandlers, registry) = ClipboardControl.install(
            consent = clipboardConsent,
            isPinned = { id -> hostPins.lookup(id) != null },
            onIndicate = onClipboardIndicate,
            onPromptNeeded = onClipboardPrompt,
            onApply = { hostId, apply ->
                val ok = port?.writeText(apply.text, apply.clipId, apply.sensitive) ?: false
                ClipboardControl.sharedHandler?.applyWriteResult(
                    hostId,
                    ok,
                    apply.clipId,
                    apply.text
                )
            }
        )
        val notificationBridge = NotificationControl.getOrCreateBridge()
        val notificationHandlers =
            NotificationControl.install(registry, notificationBridge)
        FileTransferControl.registerPolicy(registry)
        val fileHandlers = FileTransferControl.handlers()
        DeviceHubControl.registerPolicy(registry)
        val deviceHubHandlers = DeviceHubControl.handlers(owner = this)
        val combined = clipboardHandlers + notificationHandlers + fileHandlers + deviceHubHandlers
        return ReverseCastControl.augment(
            handlers = combined,
            registry = registry,
            owner = this
        )
    }

    private fun parseHostPort(): Pair<String, Int> {
        val parts = hostAndPort.split(":")
        val host = parts[0]
        val port = if (parts.size > 1) parts[1].toIntOrNull() ?: 7100 else 7100
        return Pair(host, port)
    }

    companion object {
        const val CONNECT_TIMEOUT_MS = 3_000
    }
}
