package com.dutoo.dutoo.wake

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.dutoo.dutoo.protocol.WakeProtocol

/**
 * Spec 060 — Exported receiver strictly limited to signed USB ADB wake broadcasts
 * (`com.dutoo.dutoo.ACTION_WAKE_RECONNECT`). Every payload is verified with P-256 ECDSA
 * against `SavedHost.hostPub` before any UI or trust action is taken.
 *
 * Notification actions (`Allow`, `Disallow`, `Forget`) are handled exclusively by the
 * non-exported [WakeActionReceiver] so third-party apps cannot forge them.
 */
class WakeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_WAKE_RECONNECT) return
        val payloadB64 = intent.getStringExtra("payload") ?: return
        val viaUsb = intent.getBooleanExtra("via_usb", false)
        val bytes = WakeProtocol.decodeBase64Url(payloadB64) ?: return
        val json = String(bytes, Charsets.UTF_8)
        CompanionWakeService.handleIncomingWakePayload(context, json, "", viaUsb = viaUsb)
    }

    companion object {
        const val ACTION_WAKE_RECONNECT = "com.dutoo.dutoo.ACTION_WAKE_RECONNECT"
    }
}
