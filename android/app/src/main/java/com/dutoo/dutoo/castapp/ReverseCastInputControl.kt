package com.dutoo.dutoo.castapp

import com.dutoo.dutoo.protocol.CastKeyEvent
import com.dutoo.dutoo.protocol.CastNavAction
import com.dutoo.dutoo.protocol.CastPointerEvent
import com.dutoo.dutoo.protocol.ControlCapabilityHandler
import com.dutoo.dutoo.protocol.ControlPolicyRegistry
import com.dutoo.dutoo.protocol.ReverseCastInputHandler
import com.dutoo.dutoo.protocol.ReverseCastInputInjector

/**
 * Process-wide bridge between [ReverseCastInputHandler] (`0x0031`),
 * [ScreenCastService] (`castLive`), and [DuetooInputAccessibilityService].
 */
object ReverseCastInputControl {
    @Volatile
    private var activeService: ReverseCastInputInjector? = null

    @Volatile
    private var castLive: Boolean = false

    @Volatile
    private var userEnabled: Boolean = true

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

    fun isAccessibilityConnected(): Boolean = activeService != null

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

    fun augment(
        handlers: List<ControlCapabilityHandler>,
        registry: ControlPolicyRegistry
    ): List<ControlCapabilityHandler> {
        ReverseCastInputHandler.registerPolicy(registry)
        val handler = ReverseCastInputHandler(proxyInjector)
        activeHandler = handler
        pushState()
        return handlers + handler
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
