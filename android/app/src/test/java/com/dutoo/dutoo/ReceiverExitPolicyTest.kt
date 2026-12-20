package com.dutoo.dutoo

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Spec 011 receiver-exit cases, now routed through the Spec 020 session
 * lease: the Activity only reports whether the user dismissed the screen; the
 * [SessionHolder] decides whether the socket closes.
 */
class ReceiverExitPolicyTest {

    @Test
    fun finishingDismissesTheDisplay() {
        assertTrue(ReceiverExitPolicy.uiDismissed(isFinishing = true, isTaskRemoved = false))
    }

    @Test
    fun taskRemovedDismissesTheDisplay() {
        assertTrue(ReceiverExitPolicy.uiDismissed(isFinishing = false, isTaskRemoved = true))
    }

    @Test
    fun destroyWithoutFinishingIsATransientDetachSoRecreateKeepsTheSession() {
        // Rotation, uiMode, density, locale or a system kill destroy the
        // Activity without finishing it. The holder owns the socket now, so
        // the session survives for the detached grace instead of closing.
        assertFalse(ReceiverExitPolicy.uiDismissed(isFinishing = false, isTaskRemoved = false))
    }

    @Test
    fun idleLifecycleKeepsTheSession() {
        assertFalse(ReceiverExitPolicy.uiDismissed(isFinishing = false, isTaskRemoved = false))
    }

    @Test
    fun dismissedDisplayWithNoLeaseClosesTheSessionLikeToday() {
        val dismissed = ReceiverExitPolicy.uiDismissed(isFinishing = true, isTaskRemoved = false)
        assertTrue(
            SessionLeasePolicy.shouldClose(
                leases = emptySet(),
                observerAttached = false,
                uiDismissed = dismissed
            )
        )
    }

    @Test
    fun dismissedDisplayWithALeaseKeepsTheSession() {
        val dismissed = ReceiverExitPolicy.uiDismissed(isFinishing = true, isTaskRemoved = false)
        assertFalse(
            SessionLeasePolicy.shouldClose(
                leases = setOf(SessionLeaseKind.CAST),
                observerAttached = false,
                uiDismissed = dismissed
            )
        )
    }

    @Test
    fun castActiveHelperMatchesCastLease() {
        assertTrue(ReceiverExitPolicy.castActive(setOf(SessionLeaseKind.CAST)))
        assertFalse(ReceiverExitPolicy.castActive(emptySet()))
        assertFalse(
            ReceiverExitPolicy.castActive(setOf(SessionLeaseKind.TRANSFER))
        )
    }

    @Test
    fun destroyWithCastActiveKeepsSessionDocumentedForT24_18() {
        // Spec 024 / T-24-18: destroy+finish while castActive must not
        // close the socket. SessionHolder already models this as a CAST
        // lease; castActive is the documented synonym for that check.
        val dismissed = ReceiverExitPolicy.uiDismissed(
            isFinishing = true,
            isTaskRemoved = false
        )
        val leases = setOf(SessionLeaseKind.CAST)
        assertTrue(ReceiverExitPolicy.castActive(leases))
        assertFalse(
            SessionLeasePolicy.shouldClose(
                leases = leases,
                observerAttached = false,
                uiDismissed = dismissed
            )
        )
    }
}
