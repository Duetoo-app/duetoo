package com.dutoo.dutoo.protocol

/**
 * Pure decisions for client-side pairing waits so Connecting / WaitingForMac
 * never hang forever when the host never answers (multi-device busy, etc.).
 */
object ClientAuthTimeoutPolicy {
    /**
     * The Mac may hold a queued device up to 90 s and then show its prompt for
     * 30 s (`PairingLimits`), so the client waits 120 s plus a 5 s margin.
     */
    const val WAITING_FOR_HOST_MS: Long = 125_000L

    const val TIMEOUT_MESSAGE: String =
        "Timed out waiting for the host. Try again."

    fun shouldFail(state: ClientAuthState, elapsedMs: Long): Boolean {
        if (elapsedMs < WAITING_FOR_HOST_MS) return false
        return when (state) {
            ClientAuthState.Connecting,
            ClientAuthState.WaitingForMac -> true
            else -> false
        }
    }
}
