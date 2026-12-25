package com.dutoo.dutoo.castapp

import android.content.Context
import com.dutoo.dutoo.AppHostTrust
import com.dutoo.dutoo.HostTrustEvent
import com.dutoo.dutoo.PenStylusControl
import com.dutoo.dutoo.protocol.CastKeyEvent
import com.dutoo.dutoo.protocol.CastNavAction
import com.dutoo.dutoo.protocol.CastPointerEvent
import com.dutoo.dutoo.protocol.ControlCapabilityHandler
import com.dutoo.dutoo.protocol.ControlPolicyRegistry
import com.dutoo.dutoo.protocol.InMemoryReverseCastInputConsentStore
import com.dutoo.dutoo.protocol.ReverseCastInputConsentStore
import com.dutoo.dutoo.protocol.ReverseCastInputHandler
import com.dutoo.dutoo.protocol.ReverseCastInputInjector

/**
 * Process-wide bridge between [ReverseCastInputHandler] (`0x0031`),
 * [ScreenCastService] (`castLive`), [DuetooInputAccessibilityService],
 * and per-trusted-host consent storage (Spec 025 Decision D2=A).
 */
object ReverseCastInputControl {
    @Volatile
    private var activeService: ReverseCastInputInjector? = null

    @Volatile
    private var castLive: Boolean = false

    @Volatile
    private var userEnabled: Boolean = false

    @Volatile
    private var activeHostId: ByteArray? = null

    @Volatile
    private var consentStore: ReverseCastInputConsentStore = InMemoryReverseCastInputConsentStore()

    @Volatile
    private var initialized: Boolean = false

    @Volatile
    var activeHandler: ReverseCastInputHandler? = null
        private set

    private val proxyInjector = object : ReverseCastInputInjector {
        override fun onPointer(event: CastPointerEvent) {
            activeService?.onPointer(event)
        }

        override fun onKey(event: CastKeyEvent) {
            activeService?.onKey(event)
        }

        override fun onNav(action: CastNavAction) {
            activeService?.onNav(action)
        }

        override fun onCancelAll() {
            activeService?.onCancelAll()
        }
    }

    fun ensureInitialized(context: Context) {
        if (initialized) return
        synchronized(this) {
            if (initialized) return
            consentStore = PrefsReverseCastInputConsentStore(context.applicationContext)
            AppHostTrust.broadcaster.register(
                { event ->
                    when (event) {
                        is HostTrustEvent.Forgotten -> clearConsent(event.hostId)
                        is HostTrustEvent.Revoked -> clearConsent(event.hostId)
                        is HostTrustEvent.Paired -> Unit
                    }
                },
                "reverse-cast-input-consent"
            )
            initialized = true
        }
    }

    fun isAccessibilityConnected(): Boolean = activeService != null

    fun isUserEnabled(): Boolean = userEnabled

    fun hasConsentDecisionForActiveHost(): Boolean {
        val host = activeHostId ?: return false
        return consentStore.decision(host) != null
    }

    fun onAccessibilityConnected(service: ReverseCastInputInjector) {
        activeService = service
        pushState()
    }

    fun onAccessibilityDisconnected() {
        activeService = null
        pushState()
    }

    fun setCastLive(live: Boolean) {
        castLive = live
        pushState()
    }

    fun setUserEnabled(enabled: Boolean) {
        userEnabled = enabled
        pushState()
    }

    fun setUserEnabledForActiveHost(enabled: Boolean) {
        activeHostId?.let { consentStore.setAllowed(it, enabled) }
        userEnabled = enabled
        pushState()
    }

    fun clearConsent(hostId: ByteArray) {
        consentStore.clear(hostId)
        val current = activeHostId
        if (current != null && current.contentEquals(hostId)) {
            userEnabled = false
            pushState()
        }
    }

    fun augment(
        handlers: List<ControlCapabilityHandler>,
        registry: ControlPolicyRegistry
    ): List<ControlCapabilityHandler> {
        ReverseCastInputHandler.registerPolicy(registry)
        val handler = ReverseCastInputHandler(
            injector = proxyInjector,
            onSessionHostChanged = { hostId -> onActiveHostChanged(hostId) }
        )
        activeHandler = handler
        pushState()
        val withSharedKm = com.dutoo.dutoo.sharedkm.SharedKmControl.augment(handlers + handler, registry)
        val withWebcam = com.dutoo.dutoo.webcam.WebcamControl.augment(withSharedKm, registry)
        return PenStylusControl.augment(withWebcam, registry)
    }

    private fun onActiveHostChanged(hostId: ByteArray?) {
        activeHostId = hostId?.copyOf()
        userEnabled = if (hostId != null) consentStore.isAllowed(hostId) else false
        pushState()
    }

    private fun pushState() {
        activeHandler?.updateState(
            castLive = castLive,
            userEnabled = userEnabled,
            accessibilityConnected = activeService != null,
            enhancedOptIn = false,
            enhancedAvailable = false
        )
    }
}
