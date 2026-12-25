package com.dutoo.dutoo.webcam

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import androidx.core.content.ContextCompat
import com.dutoo.dutoo.AppHostTrust
import com.dutoo.dutoo.HostTrustEvent
import com.dutoo.dutoo.protocol.ControlCapabilityHandler
import com.dutoo.dutoo.protocol.ControlPolicyRegistry
import com.dutoo.dutoo.protocol.InMemoryWebcamConsentStore
import com.dutoo.dutoo.protocol.WebcamConfig
import com.dutoo.dutoo.protocol.WebcamConsentStore
import com.dutoo.dutoo.protocol.WebcamDeclineReason
import com.dutoo.dutoo.protocol.WebcamDeviceDelegate
import com.dutoo.dutoo.protocol.WebcamHandler
import com.dutoo.dutoo.protocol.WebcamRequest
import com.dutoo.dutoo.protocol.WebcamStopReason

/** Process-wide bridge for Spec 027 Android Webcam (`0x0033 WEBCAM_MIC`). */
object WebcamControl {
    interface UiPrompter {
        fun promptCameraConsent(hostId: ByteArray, request: WebcamRequest)
    }

    @Volatile
    private var appContext: Context? = null

    @Volatile
    private var activeHostId: ByteArray? = null

    @Volatile
    private var consentStore: WebcamConsentStore = InMemoryWebcamConsentStore()

    @Volatile
    private var initialized: Boolean = false

    @Volatile
    var uiPrompter: UiPrompter? = null

    @Volatile
    var activeHandler: WebcamHandler? = null
        private set

    private val delegate = object : WebcamDeviceDelegate {
        override fun onCameraRequested(hostId: ByteArray, request: WebcamRequest) {
            val ctx = appContext ?: return
            activeHostId = hostId.copyOf()
            val hasCameraPerm = ContextCompat.checkSelfPermission(
                ctx,
                Manifest.permission.CAMERA
            ) == PackageManager.PERMISSION_GRANTED
            val prompter = uiPrompter
            if (!hasCameraPerm) {
                if (prompter != null) {
                    prompter.promptCameraConsent(hostId, request)
                } else {
                    activeHandler?.sendDecline(WebcamDeclineReason.NO_PERMISSION)
                }
                return
            }
            if (consentStore.alwaysAllow(hostId)) {
                WebcamForegroundService.start(ctx, request)
                return
            }
            if (prompter != null) {
                prompter.promptCameraConsent(hostId, request)
            } else {
                activeHandler?.sendDecline(WebcamDeclineReason.USER_DENIED)
            }
        }

        override fun onConfigChanged(config: WebcamConfig) {
            val ctx = appContext ?: return
            WebcamForegroundService.updateConfig(ctx, config)
        }

        override fun onRemoteStop(reason: WebcamStopReason) {
            activeHostId = null
            val ctx = appContext ?: return
            WebcamForegroundService.stop(ctx)
        }

        override fun onSessionClosed() {
            activeHostId = null
            val ctx = appContext ?: return
            WebcamForegroundService.stop(ctx)
        }
    }

    fun ensureInitialized(context: Context) {
        if (initialized) return
        synchronized(this) {
            if (initialized) return
            appContext = context.applicationContext
            consentStore = PrefsWebcamConsentStore(context.applicationContext)
            AppHostTrust.broadcaster.register(
                { event ->
                    when (event) {
                        is HostTrustEvent.Forgotten -> revokeHost(event.hostId)
                        is HostTrustEvent.Revoked -> revokeHost(event.hostId)
                        is HostTrustEvent.Paired -> Unit
                    }
                },
                "webcam-consent"
            )
            initialized = true
        }
    }

    private fun revokeHost(hostId: ByteArray) {
        consentStore.clear(hostId)
        val current = activeHostId
        if (current != null && current.contentEquals(hostId)) {
            activeHostId = null
            appContext?.let { WebcamForegroundService.stop(it) }
        }
    }

    fun approveRequest(hostId: ByteArray, request: WebcamRequest, remember: Boolean) {
        activeHostId = hostId.copyOf()
        if (remember) {
            consentStore.setAlwaysAllow(hostId, true)
        }
        val ctx = appContext ?: return
        WebcamForegroundService.start(ctx, request)
    }

    fun declineRequest(reason: WebcamDeclineReason = WebcamDeclineReason.USER_DENIED) {
        activeHostId = null
        activeHandler?.sendDecline(reason)
    }

    fun augment(
        handlers: List<ControlCapabilityHandler>,
        registry: ControlPolicyRegistry
    ): List<ControlCapabilityHandler> {
        WebcamHandler.registerPolicy(registry)
        val handler = WebcamHandler(delegate)
        activeHandler = handler
        return handlers + handler
    }
}
