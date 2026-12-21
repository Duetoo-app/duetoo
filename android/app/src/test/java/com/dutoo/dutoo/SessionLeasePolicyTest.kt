package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SessionLeasePolicyTest {

    private val none = emptySet<SessionLeaseKind>()

    @Test
    fun uiDismissedWithNothingHoldingClosesAtOnce() {
        val decision = SessionLeasePolicy.decide(
            leases = none,
            observerAttached = false,
            uiDismissed = true
        )
        assertEquals(
            SessionLeaseDecision.Close(SessionCloseCause.UiDismissed),
            decision
        )
    }

    @Test
    fun detachedWithinGraceKeepsAndReportsRemaining() {
        assertEquals(
            SessionLeaseDecision.KeepForGrace(30_000L),
            SessionLeasePolicy.decide(none, observerAttached = false, detachedForMs = 0)
        )
        assertEquals(
            SessionLeaseDecision.KeepForGrace(1L),
            SessionLeasePolicy.decide(none, observerAttached = false, detachedForMs = 29_999)
        )
    }

    @Test
    fun detachedForFullGraceCloses() {
        val expected = SessionLeaseDecision.Close(SessionCloseCause.DetachedGrace)
        assertEquals(
            expected,
            SessionLeasePolicy.decide(none, observerAttached = false, detachedForMs = 30_000)
        )
        assertEquals(
            expected,
            SessionLeasePolicy.decide(none, observerAttached = false, detachedForMs = 90_000)
        )
    }

    @Test
    fun graceIsConfigurable() {
        assertEquals(
            SessionLeaseDecision.KeepForGrace(500L),
            SessionLeasePolicy.decide(
                none,
                observerAttached = false,
                detachedForMs = 500,
                graceMs = 1_000
            )
        )
    }

    @Test
    fun defaultGraceIsThirtySeconds() {
        assertEquals(30_000L, SessionLeasePolicy.DETACHED_GRACE_MS)
    }

    @Test
    fun attachedObserverKeepsSessionForever() {
        assertEquals(
            SessionLeaseDecision.Keep,
            SessionLeasePolicy.decide(
                none,
                observerAttached = true,
                detachedForMs = 10 * 60_000L
            )
        )
    }

    @Test
    fun everyLeaseKindKeepsSessionPastGraceAndWhenUiDismissed() {
        for (kind in SessionLeaseKind.values()) {
            val decision = SessionLeasePolicy.decide(
                leases = setOf(kind),
                observerAttached = false,
                detachedForMs = 10 * 60_000L,
                uiDismissed = true
            )
            assertEquals("lease $kind must keep the session", SessionLeaseDecision.Keep, decision)
        }
    }

    @Test
    fun userDisconnectClosesRegardlessOfLeasesAndObserver() {
        assertEquals(
            SessionLeaseDecision.Close(SessionCloseCause.UserDisconnect),
            SessionLeasePolicy.decide(
                leases = SessionLeaseKind.values().toSet(),
                observerAttached = true,
                userDisconnect = true
            )
        )
    }

    @Test
    fun hostEndedClosesRegardlessOfLeases() {
        assertEquals(
            SessionLeaseDecision.Close(SessionCloseCause.HostEnded),
            SessionLeasePolicy.decide(
                leases = setOf(SessionLeaseKind.CAST),
                observerAttached = true,
                endedByHost = true
            )
        )
    }

    @Test
    fun revokedClosesRegardlessOfLeasesAndWinsOverHostEnded() {
        assertEquals(
            SessionLeaseDecision.Close(SessionCloseCause.Revoked),
            SessionLeasePolicy.decide(
                leases = setOf(SessionLeaseKind.TRANSFER),
                observerAttached = true,
                endedByHost = true,
                revoked = true
            )
        )
    }

    @Test
    fun userDisconnectWinsOverRevokedAndHostEnded() {
        assertEquals(
            SessionLeaseDecision.Close(SessionCloseCause.UserDisconnect),
            SessionLeasePolicy.decide(
                leases = none,
                observerAttached = false,
                userDisconnect = true,
                endedByHost = true,
                revoked = true
            )
        )
    }

    @Test
    fun shouldCloseMirrorsDecision() {
        assertTrue(
            SessionLeasePolicy.shouldClose(none, observerAttached = false, uiDismissed = true)
        )
        assertFalse(SessionLeasePolicy.shouldClose(none, observerAttached = true))
        assertFalse(
            SessionLeasePolicy.shouldClose(
                none,
                observerAttached = false,
                detachedForMs = 1
            )
        )
    }

    @Test
    fun everyCloseCauseMapsToAnEndReason() {
        assertEquals(SessionEndReason.UserDisconnect, SessionCloseCause.UserDisconnect.endReason)
        assertEquals(SessionEndReason.UiDismissed, SessionCloseCause.UiDismissed.endReason)
        assertEquals(SessionEndReason.DetachedGrace, SessionCloseCause.DetachedGrace.endReason)
        assertEquals(SessionEndReason.HostClosed, SessionCloseCause.HostEnded.endReason)
        assertEquals(SessionEndReason.HostClosed, SessionCloseCause.Revoked.endReason)
    }

    @Test
    fun liveEndpointIsPresentOnlyWhileTheSessionIsLive() {
        val endpoint = SessionEndpoint("10.0.0.2:7100")
        val config = HandshakeReply.Config(1, 1, 100, 31, 60)
        val ui = com.dutoo.dutoo.protocol.PairingUiState()
        assertEquals(endpoint, SessionState.Connecting(endpoint).liveEndpoint)
        assertEquals(endpoint, SessionState.Authenticating(endpoint, ui).liveEndpoint)
        assertEquals(endpoint, SessionState.Streaming(endpoint, config, 0, null).liveEndpoint)
        assertEquals(null, SessionState.Idle.liveEndpoint)
        assertEquals(null, SessionState.Ended(SessionEndReason.HostClosed).liveEndpoint)
    }
}
