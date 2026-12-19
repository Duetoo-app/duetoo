package com.dutoo.dutoo

/**
 * Maps display-screen lifecycle to the session lease model (Spec 011, Spec 020).
 *
 * The session lives in [SessionHolder], not in the Activity, so destroying the
 * Activity without finishing it (rotation, uiMode, density, locale, system
 * kill) is only a transient detach. Only a dismissed screen can end the
 * session at once, and only when no other lease holds it.
 */
object ReceiverExitPolicy {
    fun uiDismissed(isFinishing: Boolean, isTaskRemoved: Boolean): Boolean =
        isFinishing || isTaskRemoved
}
