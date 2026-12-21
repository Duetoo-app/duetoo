package com.dutoo.dutoo.notifications

/**
 * Spec 023 §3.1 access state machine (pure). UI and the listener report facts; this decides transitions.
 */
sealed class ListenerAccessState {
    object FeatureOff : ListenerAccessState()
    object NeedsAccess : ListenerAccessState()
    data class AccessGranted(val listenerConnected: Boolean = false) : ListenerAccessState()
    object Active : ListenerAccessState()
    data class Disconnected(
        val rebinding: Boolean,
        val attempts: Int = 0,
        val stuck: Boolean = false
    ) : ListenerAccessState()
}

data class RebindDecision(
    val shouldRequestRebind: Boolean,
    val delayMs: Long,
    val state: ListenerAccessState
)

object ListenerAccessMachine {
    const val MAX_REBIND_ATTEMPTS = 5
    const val INITIAL_BACKOFF_MS = 1_000L
    const val MAX_BACKOFF_MS = 30_000L

    fun turnOn(accessGranted: Boolean): ListenerAccessState =
        if (accessGranted) {
            ListenerAccessState.AccessGranted(listenerConnected = false)
        } else {
            ListenerAccessState.NeedsAccess
        }

    fun turnOff(): ListenerAccessState = ListenerAccessState.FeatureOff

    fun onAccessChanged(
        current: ListenerAccessState,
        accessGranted: Boolean,
        featureEnabled: Boolean
    ): ListenerAccessState {
        if (!featureEnabled) return ListenerAccessState.FeatureOff
        return when {
            !accessGranted -> ListenerAccessState.NeedsAccess
            current is ListenerAccessState.Active -> current
            current is ListenerAccessState.Disconnected -> current
            current is ListenerAccessState.AccessGranted -> current
            else -> ListenerAccessState.AccessGranted(listenerConnected = false)
        }
    }

    fun onListenerConnected(current: ListenerAccessState, featureEnabled: Boolean): ListenerAccessState {
        if (!featureEnabled) return ListenerAccessState.FeatureOff
        return when (current) {
            is ListenerAccessState.FeatureOff -> ListenerAccessState.FeatureOff
            is ListenerAccessState.NeedsAccess -> ListenerAccessState.NeedsAccess
            else -> ListenerAccessState.Active
        }
    }

    fun onListenerDisconnected(
        current: ListenerAccessState,
        featureEnabled: Boolean,
        accessGranted: Boolean
    ): RebindDecision {
        if (!featureEnabled) {
            return RebindDecision(false, 0L, ListenerAccessState.FeatureOff)
        }
        if (!accessGranted) {
            return RebindDecision(false, 0L, ListenerAccessState.NeedsAccess)
        }
        val attempts = when (current) {
            is ListenerAccessState.Disconnected -> current.attempts
            else -> 0
        }
        if (attempts >= MAX_REBIND_ATTEMPTS) {
            val stuck = ListenerAccessState.Disconnected(
                rebinding = false,
                attempts = attempts,
                stuck = true
            )
            return RebindDecision(false, 0L, stuck)
        }
        val nextAttempts = attempts + 1
        val delay = backoffMs(nextAttempts)
        val state = ListenerAccessState.Disconnected(
            rebinding = true,
            attempts = nextAttempts,
            stuck = false
        )
        return RebindDecision(true, delay, state)
    }

    fun showRestrictedSettingsHelp(
        accessGranted: Boolean,
        returnedFromSettings: Boolean
    ): Boolean = returnedFromSettings && !accessGranted

    fun backoffMs(attempt: Int): Long {
        if (attempt <= 0) return INITIAL_BACKOFF_MS
        var delay = INITIAL_BACKOFF_MS
        repeat(attempt - 1) {
            delay = (delay * 2).coerceAtMost(MAX_BACKOFF_MS)
        }
        return delay
    }

    fun isForwardingActive(state: ListenerAccessState): Boolean =
        state is ListenerAccessState.Active
}
