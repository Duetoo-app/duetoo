package com.dutoo.dutoo

/**
 * Maps display-screen lifecycle to the session lease model (Spec 011, Spec 020).
 *
 * The session lives in [SessionHolder], not in the Activity, so destroying the
 * Activity without finishing it (rotation, uiMode, density, locale, system
 * kill) is only a transient detach. Only a dismissed screen can end the
 * session at once, and only when no other lease holds it.
 *
 * Spec 024: a live reverse cast is a [SessionLeaseKind.CAST] lease. Use
 * [castActive] as the documented synonym for "destroy must not close the
 * socket"; [SessionLeasePolicy] already keeps the session when that lease
 * is held.
 */
object ReceiverExitPolicy {
    fun uiDismissed(isFinishing: Boolean, isTaskRemoved: Boolean): Boolean =
        isFinishing || isTaskRemoved

    /** True when a Spec 024 cast lease is holding the session. */
    fun castActive(leases: Set<SessionLeaseKind>): Boolean =
        SessionLeaseKind.CAST in leases
}
