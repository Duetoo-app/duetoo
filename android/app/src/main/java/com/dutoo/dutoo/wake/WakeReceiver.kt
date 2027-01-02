package com.dutoo.dutoo.wake

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.dutoo.dutoo.DisplayActivity
import com.dutoo.dutoo.protocol.PrefsHostPinStore
import com.dutoo.dutoo.protocol.WakeProtocol

/**
 * Spec 060 — Handles both:
 * 1) USB ADB fast-path wake broadcasts (`com.dutoo.dutoo.ACTION_WAKE_RECONNECT`) — wakes app even if force-stopped.
 * 2) Direct Heads-Up Notification actions (`Allow`, `Disallow`, `Forget`).
 */
class WakeReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_WAKE_RECONNECT -> {
                val payloadB64 = intent.getStringExtra("payload") ?: return
                val viaUsb = intent.getBooleanExtra("via_usb", false)
                val bytes = WakeProtocol.decodeBase64Url(payloadB64) ?: return
                val json = String(bytes, Charsets.UTF_8)
                CompanionWakeService.handleIncomingWakePayload(context, json, "", viaUsb = viaUsb)
            }

            ACTION_ALLOW -> {
                dismissWakeNotification(context)
                val requestId = intent.getStringExtra(ReconnectPromptActivity.EXTRA_REQUEST_ID).orEmpty()
                val replyIp = intent.getStringExtra(ReconnectPromptActivity.EXTRA_REPLY_IP).orEmpty()
                val replyPort = intent.getIntExtra(ReconnectPromptActivity.EXTRA_REPLY_PORT, 0)
                val hostIp = intent.getStringExtra(ReconnectPromptActivity.EXTRA_HOST_IP).orEmpty()
                val hostPort = intent.getIntExtra(ReconnectPromptActivity.EXTRA_HOST_PORT, 7100)
                val mode = intent.getStringExtra(ReconnectPromptActivity.EXTRA_REQUESTED_MODE) ?: "companion"

                if (requestId.isNotEmpty()) {
                    CompanionWakeService.sendUdpReply(
                        replyIp,
                        replyPort,
                        WakeProtocol.encodeDecision(requestId, "allow")
                    )
                }
                val endpoint = "${hostIp.ifBlank { replyIp }}:$hostPort"
                val connectIntent = Intent(context, DisplayActivity::class.java).apply {
                    addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
                    )
                    putExtra(DisplayActivity.EXTRA_HOST, endpoint)
                    putExtra(
                        DisplayActivity.EXTRA_AUTH_INTENT,
                        com.dutoo.dutoo.protocol.AuthIntent.Manual.name
                    )
                    putExtra(DisplayActivity.EXTRA_RETURN_TO_BACKGROUND, mode == "companion")
                }
                runCatching { context.startActivity(connectIntent) }
            }

            ACTION_DISALLOW -> {
                dismissWakeNotification(context)
                val requestId = intent.getStringExtra(ReconnectPromptActivity.EXTRA_REQUEST_ID).orEmpty()
                val replyIp = intent.getStringExtra(ReconnectPromptActivity.EXTRA_REPLY_IP).orEmpty()
                val replyPort = intent.getIntExtra(ReconnectPromptActivity.EXTRA_REPLY_PORT, 0)
                if (requestId.isNotEmpty()) {
                    CompanionWakeService.sendUdpReply(
                        replyIp,
                        replyPort,
                        WakeProtocol.encodeDecision(requestId, "declined")
                    )
                }
            }

            ACTION_FORGET -> {
                dismissWakeNotification(context)
                val requestId = intent.getStringExtra(ReconnectPromptActivity.EXTRA_REQUEST_ID).orEmpty()
                val hostFp = intent.getStringExtra(ReconnectPromptActivity.EXTRA_HOST_FP).orEmpty()
                val hostIdHex = intent.getStringExtra(ReconnectPromptActivity.EXTRA_HOST_ID_HEX).orEmpty()
                val replyIp = intent.getStringExtra(ReconnectPromptActivity.EXTRA_REPLY_IP).orEmpty()
                val replyPort = intent.getIntExtra(ReconnectPromptActivity.EXTRA_REPLY_PORT, 0)

                decodeHex(hostIdHex)?.let { PrefsHostPinStore(context).forget(it) }
                if (hostFp.isNotEmpty()) {
                    WakePreferences(context).clearHost(hostFp)
                }
                if (requestId.isNotEmpty()) {
                    CompanionWakeService.sendUdpReply(
                        replyIp,
                        replyPort,
                        WakeProtocol.encodeDecision(requestId, "forgotten")
                    )
                }
            }
        }
    }

    private fun dismissWakeNotification(context: Context) {
        val nm = context.getSystemService(NotificationManager::class.java)
        nm?.cancel(CompanionWakeService.NOTIF_ID_REQUEST)
    }

    private fun decodeHex(hex: String): ByteArray? {
        if (hex.isEmpty() || hex.length % 2 != 0) return null
        return runCatching {
            ByteArray(hex.length / 2) { i ->
                hex.substring(i * 2, i * 2 + 2).toInt(16).toByte()
            }
        }.getOrNull()
    }

    companion object {
        const val ACTION_WAKE_RECONNECT = "com.dutoo.dutoo.ACTION_WAKE_RECONNECT"
        const val ACTION_ALLOW = "com.dutoo.dutoo.ACTION_WAKE_ALLOW"
        const val ACTION_DISALLOW = "com.dutoo.dutoo.ACTION_WAKE_DISALLOW"
        const val ACTION_FORGET = "com.dutoo.dutoo.ACTION_WAKE_FORGET"
    }
}
