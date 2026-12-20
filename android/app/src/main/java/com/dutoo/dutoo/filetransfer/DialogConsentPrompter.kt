package com.dutoo.dutoo.filetransfer

import android.app.Activity
import androidx.appcompat.app.AlertDialog
import com.dutoo.dutoo.R
import com.dutoo.dutoo.protocol.ConsentDecision
import com.dutoo.dutoo.protocol.ConsentPrompter
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Accept/Decline dialog for incoming file offers. Shown as a separate dialog
 * window so taps do not leak through the immersive surface to the host
 * (Spec 021 H-021-08).
 */
class DialogConsentPrompter(
    private val activityProvider: () -> Activity?
) : ConsentPrompter {
    private var dialog: AlertDialog? = null
    private val responded = AtomicBoolean(false)

    override fun prompt(
        deviceLabel: String,
        sanitizedNames: List<String>,
        fileCount: Int,
        totalSize: Long,
        risky: Boolean,
        now: Long,
        respond: (ConsentDecision) -> Unit
    ) {
        responded.set(false)
        val activity = activityProvider() ?: run {
            respond(ConsentDecision.DECLINE)
            return
        }
        activity.runOnUiThread {
            cancelPromptUnlocked()
            val host = activityProvider() ?: run {
                respond(ConsentDecision.DECLINE)
                return@runOnUiThread
            }
            val names = sanitizedNames.joinToString(", ")
            val sizeLabel = formatSize(host, totalSize)
            val message = if (risky) {
                host.getString(
                    R.string.file_offer_risky_message,
                    deviceLabel,
                    names,
                    fileCount,
                    sizeLabel
                )
            } else {
                host.getString(
                    R.string.file_offer_message,
                    deviceLabel,
                    names,
                    fileCount,
                    sizeLabel
                )
            }
            val shown = AlertDialog.Builder(host)
                .setTitle(R.string.file_offer_title)
                .setMessage(message)
                .setCancelable(false)
                .setPositiveButton(R.string.file_offer_accept) { _, _ ->
                    deliver(ConsentDecision.ACCEPT, respond)
                }
                .setNegativeButton(R.string.file_offer_decline) { _, _ ->
                    deliver(ConsentDecision.DECLINE, respond)
                }
                .create()
            shown.setCanceledOnTouchOutside(false)
            dialog = shown
            shown.show()
        }
    }

    override fun cancelPrompt() {
        activityProvider()?.runOnUiThread { cancelPromptUnlocked() }
            ?: cancelPromptUnlocked()
    }

    private fun cancelPromptUnlocked() {
        dialog?.dismiss()
        dialog = null
    }

    private fun deliver(decision: ConsentDecision, respond: (ConsentDecision) -> Unit) {
        if (!responded.compareAndSet(false, true)) return
        dialog = null
        // Run sink creation and socket flush off the UI thread to avoid NetworkOnMainThreadException.
        Thread({ respond(decision) }, "file-consent-respond").start()
    }

    private fun formatSize(activity: Activity, bytes: Long): String {
        if (bytes < 1024) return activity.getString(R.string.file_size_bytes, bytes)
        val kb = bytes / 1024.0
        if (kb < 1024) {
            return activity.getString(R.string.file_size_kb, kb)
        }
        val mb = kb / 1024.0
        if (mb < 1024) {
            return activity.getString(R.string.file_size_mb, mb)
        }
        return activity.getString(R.string.file_size_gb, mb / 1024.0)
    }
}
