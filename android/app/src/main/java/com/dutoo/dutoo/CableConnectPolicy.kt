package com.dutoo.dutoo

/**
 * Clear cable-connect states for the home screen (Spec 018).
 *
 * Pure so unit tests do not need sockets or framework stubs.
 */
enum class CableConnectState {
    HIDDEN,
    READY,
    DEBUGGING_OFF,
    PROBING,
    TUNNEL_CLOSED,
    CONNECTING
}

data class CableConnectDecision(
    val state: CableConnectState,
    val buttonVisible: Boolean,
    val statusMessageKey: String?
)

object CableConnectPolicy {
    /** Decision D8 — short TCP probe before blaming the tunnel. */
    const val PROBE_TIMEOUT_MS = 400L

    fun fromButtonDecision(decision: CableButtonDecision): CableConnectState {
        if (!decision.buttonVisible) return CableConnectState.HIDDEN
        return if (decision.assumeAdbEnabled) {
            CableConnectState.READY
        } else {
            CableConnectState.DEBUGGING_OFF
        }
    }

    fun onCableTapped(
        button: CableButtonDecision,
        tunnelOpen: Boolean?
    ): CableConnectDecision {
        if (!button.buttonVisible) {
            return CableConnectDecision(
                state = CableConnectState.HIDDEN,
                buttonVisible = false,
                statusMessageKey = null
            )
        }
        if (!button.assumeAdbEnabled) {
            return CableConnectDecision(
                state = CableConnectState.DEBUGGING_OFF,
                buttonVisible = true,
                statusMessageKey = "cable_debugging"
            )
        }
        return when (tunnelOpen) {
            null -> CableConnectDecision(
                state = CableConnectState.PROBING,
                buttonVisible = true,
                statusMessageKey = null
            )
            false -> CableConnectDecision(
                state = CableConnectState.TUNNEL_CLOSED,
                buttonVisible = true,
                statusMessageKey = "cable_tunnel"
            )
            true -> CableConnectDecision(
                state = CableConnectState.CONNECTING,
                buttonVisible = true,
                statusMessageKey = null
            )
        }
    }

    fun problemForState(state: CableConnectState): CableProblem? {
        return when (state) {
            CableConnectState.DEBUGGING_OFF -> CableProblem.DEBUGGING_OFF
            CableConnectState.TUNNEL_CLOSED -> CableProblem.TUNNEL_CLOSED
            else -> null
        }
    }
}
