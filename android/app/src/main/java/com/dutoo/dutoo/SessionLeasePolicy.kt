package com.dutoo.dutoo

/** Why [SessionLeasePolicy] decided to close. */
enum class SessionCloseCause {
    UserDisconnect,
    Revoked,
    HostEnded,
    UiDismissed,
    DetachedGrace;

    /** The reason the session reports when it closes for this cause. */
    val endReason: SessionEndReason
        get() = when (this) {
            UserDisconnect -> SessionEndReason.UserDisconnect
            UiDismissed -> SessionEndReason.UiDismissed
            DetachedGrace -> SessionEndReason.DetachedGrace
            Revoked, HostEnded -> SessionEndReason.HostClosed
        }
}

sealed interface SessionLeaseDecision {
    object Keep : SessionLeaseDecision

    /** Nothing holds the session; it closes in [remainingMs] unless something attaches. */
    data class KeepForGrace(val remainingMs: Long) : SessionLeaseDecision

    data class Close(val cause: SessionCloseCause) : SessionLeaseDecision
}

/**
 * Pure rule for how long an Android session stays open (Spec 020 §4.11.3).
 * Replaces the lifecycle inputs of the old `ReceiverExitPolicy`.
 */
object SessionLeasePolicy {
    const val DETACHED_GRACE_MS: Long = 30_000L

    @Suppress("LongParameterList")
    fun decide(
        leases: Set<SessionLeaseKind>,
        observerAttached: Boolean,
        userDisconnect: Boolean = false,
        endedByHost: Boolean = false,
        revoked: Boolean = false,
        detachedForMs: Long = 0L,
        uiDismissed: Boolean = false,
        graceMs: Long = DETACHED_GRACE_MS
    ): SessionLeaseDecision {
        closeCause(userDisconnect, revoked, endedByHost)?.let {
            return SessionLeaseDecision.Close(it)
        }
        if (observerAttached || leases.isNotEmpty()) return SessionLeaseDecision.Keep
        if (uiDismissed) return SessionLeaseDecision.Close(SessionCloseCause.UiDismissed)
        val remaining = graceMs - detachedForMs
        return if (remaining <= 0L) {
            SessionLeaseDecision.Close(SessionCloseCause.DetachedGrace)
        } else {
            SessionLeaseDecision.KeepForGrace(remaining)
        }
    }

    private fun closeCause(
        userDisconnect: Boolean,
        revoked: Boolean,
        endedByHost: Boolean
    ): SessionCloseCause? = when {
        userDisconnect -> SessionCloseCause.UserDisconnect
        revoked -> SessionCloseCause.Revoked
        endedByHost -> SessionCloseCause.HostEnded
        else -> null
    }

    @Suppress("LongParameterList")
    fun shouldClose(
        leases: Set<SessionLeaseKind>,
        observerAttached: Boolean,
        userDisconnect: Boolean = false,
        endedByHost: Boolean = false,
        revoked: Boolean = false,
        detachedForMs: Long = 0L,
        uiDismissed: Boolean = false,
        graceMs: Long = DETACHED_GRACE_MS
    ): Boolean = decide(
        leases,
        observerAttached,
        userDisconnect,
        endedByHost,
        revoked,
        detachedForMs,
        uiDismissed,
        graceMs
    ) is SessionLeaseDecision.Close
}
