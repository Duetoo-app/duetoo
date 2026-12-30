package com.dutoo.dutoo.webcam

import android.Manifest
import android.content.pm.PackageManager
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AlertDialog
import androidx.core.content.ContextCompat
import com.dutoo.dutoo.R
import com.dutoo.dutoo.protocol.WebcamDeclineReason
import com.dutoo.dutoo.protocol.WebcamRequest

/**
 * Reusable foreground UI prompter for Spec 027 Webcam consent + `CAMERA` permission.
 * Attached by whichever Activity (`MainActivity` or `DisplayActivity`) is currently resumed.
 */
class WebcamConsentPrompter(
    private val activity: ComponentActivity
) : WebcamControl.UiPrompter {
    private var pendingRequest: Pair<ByteArray, WebcamRequest>? = null

    private val cameraPermissionLauncher = activity.registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        val pending = pendingRequest ?: return@registerForActivityResult
        pendingRequest = null
        if (granted) {
            showConsentDialog(pending.first, pending.second)
        } else {
            WebcamControl.declineRequest(WebcamDeclineReason.NO_PERMISSION)
        }
    }

    fun attach() {
        WebcamControl.ensureInitialized(activity)
        WebcamControl.uiPrompter = this
    }

    fun detach() {
        if (WebcamControl.uiPrompter === this) {
            WebcamControl.uiPrompter = null
        }
    }

    override fun promptCameraConsent(hostId: ByteArray, request: WebcamRequest) {
        activity.runOnUiThread {
            val granted = ContextCompat.checkSelfPermission(
                activity,
                Manifest.permission.CAMERA
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                pendingRequest = hostId.copyOf() to request
                cameraPermissionLauncher.launch(Manifest.permission.CAMERA)
                return@runOnUiThread
            }
            showConsentDialog(hostId, request)
        }
    }

    private fun showConsentDialog(hostId: ByteArray, request: WebcamRequest) {
        if (activity.isFinishing || activity.isDestroyed) {
            WebcamControl.declineRequest(WebcamDeclineReason.USER_DENIED)
            return
        }
        AlertDialog.Builder(activity)
            .setTitle(R.string.webcam_consent_title)
            .setMessage(R.string.webcam_consent_message)
            .setPositiveButton(R.string.webcam_allow_once) { _, _ ->
                WebcamControl.approveRequest(hostId, request, remember = false)
            }
            .setNeutralButton(R.string.webcam_always_allow) { _, _ ->
                WebcamControl.approveRequest(hostId, request, remember = true)
            }
            .setNegativeButton(R.string.webcam_decline) { _, _ ->
                WebcamControl.declineRequest(WebcamDeclineReason.USER_DENIED)
            }
            .setOnCancelListener {
                WebcamControl.declineRequest(WebcamDeclineReason.USER_DENIED)
            }
            .show()
    }
}
