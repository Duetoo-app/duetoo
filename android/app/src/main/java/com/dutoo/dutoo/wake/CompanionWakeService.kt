@file:Suppress("ReturnCount")

package com.dutoo.dutoo.wake

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import com.dutoo.dutoo.DisplayActivity
import com.dutoo.dutoo.MainActivity
import com.dutoo.dutoo.R
import com.dutoo.dutoo.protocol.KeystoreDeviceKeyStore
import com.dutoo.dutoo.protocol.PrefsHostPinStore
import com.dutoo.dutoo.protocol.WakeProtocol
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Spec 060 — Lightweight background UDP wake listener (`duetoo-wake/v1`, port 45889).
 * Sleeps in blocking socket.receive() with near-zero battery usage until a paired Desktop
 * sends a signed WAKE_REQUEST.
 */
class CompanionWakeService : Service() {

    private val running = AtomicBoolean(false)
    private var socket: DatagramSocket? = null
    private var listenThread: Thread? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannels(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!WakePreferences(this).isBackgroundWakeEnabled) {
            stopSelf()
            return START_NOT_STICKY
        }
        startAsForeground()
        startUdpListenerIfNeeded()
        return START_STICKY
    }

    override fun onDestroy() {
        running.set(false)
        runCatching { socket?.close() }
        socket = null
        listenThread?.interrupt()
        listenThread = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun startAsForeground() {
        val openIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val notif = NotificationCompat.Builder(this, CHANNEL_STANDBY)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Duetoo")
            .setContentText("Ready for instant reconnect from your computer")
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .setContentIntent(openIntent)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIF_ID_STANDBY,
                notif,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
            )
        } else {
            startForeground(NOTIF_ID_STANDBY, notif)
        }
    }

    private fun startUdpListenerIfNeeded() {
        if (!running.compareAndSet(false, true)) return
        listenThread = Thread({
            val sock = runCatching {
                DatagramSocket(null).apply {
                    reuseAddress = true
                    broadcast = true
                    bind(InetSocketAddress(WakeProtocol.DEFAULT_UDP_PORT))
                }
            }.getOrNull()
            if (sock == null) {
                running.set(false)
                return@Thread
            }
            socket = sock
            val buf = ByteArray(2048)
            while (running.get()) {
                val packet = DatagramPacket(buf, buf.size)
                try {
                    sock.receive(packet)
                    val json = String(packet.data, packet.offset, packet.length, Charsets.UTF_8)
                    val senderIp = packet.address.hostAddress ?: ""
                    handleIncomingWakePayload(applicationContext, json, senderIp)
                } catch (_: Exception) {
                    if (!running.get()) break
                }
            }
        }, "duetoo-wake-udp").apply {
            isDaemon = true
            start()
        }
    }

    companion object {
        const val CHANNEL_STANDBY = "duetoo_wake_standby"
        const val CHANNEL_REQUESTS = "duetoo_wake_requests"
        const val NOTIF_ID_STANDBY = 6001
        const val NOTIF_ID_REQUEST = 6002

        private val replayCache = WakeProtocol.ReplayCache()
        private val replyExecutor = Executors.newSingleThreadExecutor()

        fun startIfConfigured(context: Context) {
            if (!WakePreferences(context).isBackgroundWakeEnabled) return
            val savedHosts = PrefsHostPinStore(context).list()
            if (savedHosts.isEmpty()) return
            val intent = Intent(context, CompanionWakeService::class.java)
            runCatching {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            }
        }

        fun ensureChannels(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val nm = context.getSystemService(NotificationManager::class.java) ?: return
            nm.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_STANDBY,
                    "Duetoo Standby",
                    NotificationManager.IMPORTANCE_MIN
                ).apply { setShowBadge(false) }
            )
            nm.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_REQUESTS,
                    "Duetoo Reconnect Requests",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Alerts when a paired computer requests to reconnect"
                    enableVibration(true)
                }
            )
        }

        fun handleIncomingWakePayload(
            context: Context,
            json: String,
            sourceIp: String,
            viaUsb: Boolean = false
        ) {
            val req = WakeProtocol.parseRequest(json) ?: return
            val replyIp = sourceIp.ifBlank { req.hostIp }
            val connectHostIp = if (viaUsb) "127.0.0.1" else req.hostIp.ifBlank { replyIp }
            val localDeviceIdHex = runCatching {
                KeystoreDeviceKeyStore(context).deviceId().joinToString("") { "%02x".format(it) }
            }.getOrNull() ?: return
            val savedHosts = PrefsHostPinStore(context).list()

            when (
                val result = WakeProtocol.verifyRequest(
                    req = req,
                    localDeviceIdHex = localDeviceIdHex,
                    savedHosts = savedHosts,
                    replayCache = replayCache
                )
            ) {
                is WakeProtocol.VerificationResult.IgnoredWrongDevice,
                is WakeProtocol.VerificationResult.IgnoredExpiredOrReplay -> return

                is WakeProtocol.VerificationResult.NotPaired -> {
                    sendUdpReply(replyIp, req.replyPort, WakeProtocol.encodeNack(req.requestId, "not_paired"))
                    return
                }

                is WakeProtocol.VerificationResult.InvalidSignature -> {
                    sendUdpReply(replyIp, req.replyPort, WakeProtocol.encodeNack(req.requestId, "invalid_signature"))
                    return
                }

                is WakeProtocol.VerificationResult.Verified -> {
                    val autoApprove = WakePreferences(context).isAutoApproveEnabled(req.hostFp)
                    sendUdpReply(
                        replyIp,
                        req.replyPort,
                        WakeProtocol.encodeAck(req.requestId, localDeviceIdHex, autoApprove)
                    )
                    if (autoApprove) {
                        sendUdpReply(
                            replyIp,
                            req.replyPort,
                            WakeProtocol.encodeDecision(req.requestId, "allow")
                        )
                        launchAutoReconnect(context, req, connectHostIp)
                    } else {
                        presentWakePrompt(context, req, connectHostIp, replyIp, result.savedHost.hostId)
                    }
                }
            }
        }

        private fun presentWakePrompt(
            context: Context,
            req: WakeProtocol.WakeRequest,
            connectHostIp: String,
            replyIp: String,
            hostIdBytes: ByteArray
        ) {
            ensureChannels(context)
            val hostIdHex = hostIdBytes.joinToString("") { "%02x".format(it) }

            val sheetIntent = Intent(context, ReconnectPromptActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                putExtra(ReconnectPromptActivity.EXTRA_REQUEST_ID, req.requestId)
                putExtra(ReconnectPromptActivity.EXTRA_HOST_FP, req.hostFp)
                putExtra(ReconnectPromptActivity.EXTRA_HOST_ID_HEX, hostIdHex)
                putExtra(ReconnectPromptActivity.EXTRA_HOST_NAME, req.hostName)
                putExtra(ReconnectPromptActivity.EXTRA_HOST_OS, req.hostOs)
                putExtra(ReconnectPromptActivity.EXTRA_HOST_IP, connectHostIp)
                putExtra(ReconnectPromptActivity.EXTRA_REPLY_IP, replyIp)
                putExtra(ReconnectPromptActivity.EXTRA_HOST_PORT, req.hostPort)
                putExtra(ReconnectPromptActivity.EXTRA_REPLY_PORT, req.replyPort)
                putExtra(ReconnectPromptActivity.EXTRA_REQUESTED_MODE, req.requestedMode)
            }

            fun showHeadsUpNotification() {
                val contentPi = PendingIntent.getActivity(
                    context,
                    10,
                    sheetIntent,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
                )

                fun actionPi(action: String, code: Int): PendingIntent {
                    val i = Intent(context, WakeActionReceiver::class.java).apply {
                        this.action = action
                        putExtras(sheetIntent.extras ?: android.os.Bundle())
                    }
                    return PendingIntent.getBroadcast(
                        context,
                        code,
                        i,
                        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
                    )
                }

                val notif = NotificationCompat.Builder(context, CHANNEL_REQUESTS)
                    .setSmallIcon(R.mipmap.ic_launcher)
                    .setContentTitle("${req.hostName} wants to reconnect")
                    .setContentText("Tap Allow to connect via Duetoo")
                    .setPriority(NotificationCompat.PRIORITY_HIGH)
                    .setCategory(NotificationCompat.CATEGORY_CALL)
                    .setAutoCancel(true)
                    .setTimeoutAfter(25_000L)
                    .setContentIntent(contentPi)
                    .addAction(0, "Allow", actionPi(WakeActionReceiver.ACTION_ALLOW, 11))
                    .addAction(0, "Disallow", actionPi(WakeActionReceiver.ACTION_DISALLOW, 12))
                    .addAction(0, "Forget", actionPi(WakeActionReceiver.ACTION_FORGET, 13))
                    .build()

                val nm = context.getSystemService(NotificationManager::class.java)
                nm?.notify(NOTIF_ID_REQUEST, notif)
            }

            // Tier 2 (Optional O+ Connect style via TYPE_ACCESSIBILITY_OVERLAY — zero SYSTEM_ALERT_WINDOW):
            if (WakeOverlaySheet.showIfAccessibilityAvailable(
                    req = req,
                    connectHostIp = connectHostIp,
                    replyIp = replyIp,
                    hostIdBytes = hostIdBytes,
                    onFallbackNotification = { showHeadsUpNotification() }
                )
            ) {
                return
            }

            // Tier 1 (Zero extra permissions default): High-priority Heads-Up Notification
            showHeadsUpNotification()
        }

        fun launchAutoReconnect(
            context: Context,
            req: WakeProtocol.WakeRequest,
            connectHostIp: String
        ) {
            val endpoint = "$connectHostIp:${req.hostPort}"
            val intent = Intent(context, DisplayActivity::class.java).apply {
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
                )
                putExtra(DisplayActivity.EXTRA_HOST, endpoint)
                putExtra(
                    DisplayActivity.EXTRA_AUTH_INTENT,
                    com.dutoo.dutoo.protocol.AuthIntent.AutoReconnect.name
                )
                putExtra(DisplayActivity.EXTRA_RETURN_TO_BACKGROUND, req.requestedMode == "companion")
            }
            runCatching { context.startActivity(intent) }
        }

        fun sendUdpReply(hostIp: String, replyPort: Int, payload: ByteArray) {
            if (hostIp.isBlank() || replyPort <= 0) return
            replyExecutor.execute {
                runCatching {
                    DatagramSocket().use { sock ->
                        val addr = InetAddress.getByName(hostIp)
                        sock.send(DatagramPacket(payload, payload.size, addr, replyPort))
                    }
                }
            }
        }
    }
}
