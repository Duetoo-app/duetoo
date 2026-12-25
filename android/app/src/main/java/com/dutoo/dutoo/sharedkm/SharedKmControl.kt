package com.dutoo.dutoo.sharedkm

import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import com.dutoo.dutoo.AppHostTrust
import com.dutoo.dutoo.AppSessionHolder
import com.dutoo.dutoo.HostTrustEvent
import com.dutoo.dutoo.SessionLease
import com.dutoo.dutoo.SessionLeaseKind
import com.dutoo.dutoo.protocol.CastKeyEvent
import com.dutoo.dutoo.protocol.CastNavAction
import com.dutoo.dutoo.protocol.ControlCapabilityHandler
import com.dutoo.dutoo.protocol.ControlPolicyRegistry
import com.dutoo.dutoo.protocol.InMemorySharedKmConsentStore
import com.dutoo.dutoo.protocol.SharedKmConsentStore
import com.dutoo.dutoo.protocol.SharedKmEnter
import com.dutoo.dutoo.protocol.SharedKmHandler
import com.dutoo.dutoo.protocol.SharedKmLeave
import com.dutoo.dutoo.protocol.SharedKmPointerEvent
import com.dutoo.dutoo.protocol.SharedKmReceiver

/**
 * Process-wide bridge for Spec 026 Shared Keyboard & Mouse (`0x0032 SHARED_KM`).
 */
object SharedKmControl {
    @Volatile
    private var activeReceiver: SharedKmReceiver? = null

    @Volatile
    private var globalToggleEnabled: Boolean = false

    @Volatile
    private var userEnabled: Boolean = false

    @Volatile
    private var extendedDisplayActive: Boolean = false

    @Volatile
    private var screenLocked: Boolean = false

    @Volatile
    private var activeHostId: ByteArray? = null

    @Volatile
    private var consentStore: SharedKmConsentStore = InMemorySharedKmConsentStore()

    @Volatile
    private var appContext: Context? = null

    @Volatile
    private var companionLease: SessionLease? = null

    @Volatile
    private var initialized: Boolean = false

    @Volatile
    var activeHandler: SharedKmHandler? = null
        private set

    private val proxyReceiver = object : SharedKmReceiver {
        override fun onEnter(enter: SharedKmEnter) {
            activeReceiver?.onEnter(enter)
        }

        override fun onLeave(leave: SharedKmLeave) {
            activeReceiver?.onLeave(leave)
        }

        override fun onPointer(event: SharedKmPointerEvent) {
            activeReceiver?.onPointer(event)
        }

        override fun onKey(event: CastKeyEvent) {
            activeReceiver?.onKey(event)
        }

        override fun onNav(action: CastNavAction) {
            activeReceiver?.onNav(action)
        }

        override fun onCancelAll() {
            activeReceiver?.onCancelAll()
        }
    }

    fun ensureInitialized(context: Context) {
        if (initialized) return
        synchronized(this) {
            if (initialized) return
            val ctx = context.applicationContext
            appContext = ctx
            consentStore = PrefsSharedKmConsentStore(ctx)
            globalToggleEnabled = ctx
                .getSharedPreferences("settings", Context.MODE_PRIVATE)
                .getBoolean("shared_km_enabled", false)
            val keyguard = ctx.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
            screenLocked = keyguard?.isKeyguardLocked == true
            registerScreenLockReceiver(ctx)
            AppHostTrust.broadcaster.register(
                { event ->
                    when (event) {
                        is HostTrustEvent.Forgotten -> clearConsent(event.hostId)
                        is HostTrustEvent.Revoked -> clearConsent(event.hostId)
                        is HostTrustEvent.Paired -> Unit
                    }
                },
                "shared-km-consent"
            )
            initialized = true
        }
    }

    fun onAccessibilityConnected(receiver: SharedKmReceiver) {
        activeReceiver = receiver
        pushState()
    }

    fun onAccessibilityDisconnected() {
        activeReceiver = null
        pushState()
    }

    fun setExtendedDisplayActive(active: Boolean) {
        extendedDisplayActive = active
        if (active) {
            proxyReceiver.onCancelAll()
        }
        pushState()
    }

    fun setScreenLocked(locked: Boolean) {
        screenLocked = locked
        pushState()
    }

    fun isGlobalEnabled(context: Context): Boolean =
        context.applicationContext
            .getSharedPreferences("settings", Context.MODE_PRIVATE)
            .getBoolean("shared_km_enabled", false)

    fun setGlobalEnabled(context: Context, enabled: Boolean) {
        context.applicationContext
            .getSharedPreferences("settings", Context.MODE_PRIVATE)
            .edit()
            .putBoolean("shared_km_enabled", enabled)
            .apply()
        globalToggleEnabled = enabled
        activeHostId?.let { consentStore.setAllowed(it, enabled) }
        userEnabled = enabled
        pushState()
    }

    fun isAccessibilityConnected(): Boolean = activeReceiver != null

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
        SharedKmHandler.registerPolicy(registry)
        val handler = SharedKmHandler(
            receiver = proxyReceiver,
            onSessionHostChanged = { hostId -> onActiveHostChanged(hostId) }
        )
        activeHandler = handler
        pushState()
        return handlers + handler
    }

    private fun onActiveHostChanged(hostId: ByteArray?) {
        activeHostId = hostId?.copyOf()
        userEnabled = if (hostId != null) {
            globalToggleEnabled && consentStore.isAllowed(hostId)
        } else {
            false
        }
        pushState()
    }

    private fun registerScreenLockReceiver(ctx: Context) {
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_USER_PRESENT)
        }
        ctx.registerReceiver(
            object : BroadcastReceiver() {
                override fun onReceive(context: Context?, intent: Intent?) {
                    when (intent?.action) {
                        Intent.ACTION_SCREEN_OFF -> setScreenLocked(true)
                        Intent.ACTION_USER_PRESENT -> setScreenLocked(false)
                    }
                }
            },
            filter
        )
    }

    private fun pushState() {
        syncCompanionLease()
        activeHandler?.updateState(
            userEnabled = userEnabled,
            extendedDisplayActive = extendedDisplayActive,
            screenLocked = screenLocked,
            accessibilityConnected = activeReceiver != null
        )
    }

    fun disconnectFromNotification(context: Context) {
        proxyReceiver.onCancelAll()
        synchronized(this) {
            companionLease?.release()
            companionLease = null
        }
        AppSessionHolder.get(context.applicationContext).disconnect()
    }

    private fun syncCompanionLease() {
        val ctx = appContext ?: return
        val shouldHold = activeHostId != null && userEnabled && activeReceiver != null
        synchronized(this) {
            if (shouldHold && companionLease == null) {
                companionLease = AppSessionHolder.get(ctx).acquire(SessionLeaseKind.COMPANION)
                SharedKmForegroundService.start(ctx)
            } else if (!shouldHold && companionLease != null) {
                companionLease?.release()
                companionLease = null
                SharedKmForegroundService.stop(ctx)
            }
        }
    }
}
