package com.dutoo.dutoo

import com.dutoo.dutoo.protocol.AuthFrames
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** T-K4 — every row of Spec 020 §4.5. */
class ConnectOutcomeTest {
    @Test
    fun tcpFailuresRetry() {
        for (obs in listOf(
            ConnectOutcome.Observation.TcpTimeout,
            ConnectOutcome.Observation.TcpRefused,
            ConnectOutcome.Observation.NoRoute
        )) {
            assertEquals(ConnectOutcome.Class.Retry, ConnectOutcome.classify(obs).classification)
        }
    }

    @Test
    fun connectedOk() {
        assertEquals(
            ConnectOutcome.Class.Connected,
            ConnectOutcome.classify(ConnectOutcome.Observation.ConnectedOk).classification
        )
    }

    @Test
    fun challengeSignatureIsIdentityMismatchHold() {
        val result = ConnectOutcome.classify(
            ConnectOutcome.Observation.ChallengeSignatureInvalid
        )
        assertEquals(ConnectOutcome.Class.HostIdentityMismatch, result.classification)
        assertEquals(ConnectOutcome.HoldReason.HostIdentityMismatch, result.holdReason)
    }

    @Test
    fun challengeTimeoutAndOfferNeedPairing() {
        assertEquals(
            ConnectOutcome.Class.NeedsPairing,
            ConnectOutcome.classify(ConnectOutcome.Observation.ChallengeTimeout).classification
        )
        assertEquals(
            ConnectOutcome.Class.NeedsPairing,
            ConnectOutcome.classify(ConnectOutcome.Observation.OfferForPinnedHost).classification
        )
    }

    @Test
    fun herrCodes() {
        assertEquals(
            ConnectOutcome.Class.NeedsPairing,
            ConnectOutcome.classify(
                ConnectOutcome.Observation.Herr(AuthFrames.Herr.PAIRING_DENIED)
            ).classification
        )
        val rate = ConnectOutcome.classify(
            ConnectOutcome.Observation.Herr(AuthFrames.Herr.RATE_LIMITED)
        )
        assertEquals(ConnectOutcome.Class.Retry, rate.classification)
        assertEquals(60_000L, rate.backoffFloorMs)
        val busy = ConnectOutcome.classify(
            ConnectOutcome.Observation.Herr(AuthFrames.Herr.BUSY)
        )
        assertEquals(60_000L, busy.backoffFloorMs)
        assertEquals(
            ConnectOutcome.HoldReason.TooManyReceivers,
            ConnectOutcome.classify(
                ConnectOutcome.Observation.Herr(AuthFrames.Herr.TOO_MANY_RECEIVERS)
            ).holdReason
        )
        assertEquals(
            ConnectOutcome.HoldReason.UnsupportedVersion,
            ConnectOutcome.classify(
                ConnectOutcome.Observation.Herr(AuthFrames.Herr.UNSUPPORTED_VERSION)
            ).holdReason
        )
    }

    @Test
    fun sessionEndReasons() {
        assertEquals(
            ConnectOutcome.Class.NeedsPairing,
            ConnectOutcome.classify(ConnectOutcome.Observation.SessionEnd(2)).classification
        )
        for (reason in listOf(1, 3)) {
            val result = ConnectOutcome.classify(ConnectOutcome.Observation.SessionEnd(reason))
            assertEquals(ConnectOutcome.Class.Held, result.classification)
            assertEquals(ConnectOutcome.HoldReason.HostEndedSession, result.holdReason)
        }
    }

    @Test
    fun streamingLossReconnectsNow() {
        for (obs in listOf(
            ConnectOutcome.Observation.EofWhileStreaming,
            ConnectOutcome.Observation.LivenessTimeout,
            ConnectOutcome.Observation.NetworkLostWhileStreaming
        )) {
            assertEquals(
                ConnectOutcome.Class.ReconnectNow,
                ConnectOutcome.classify(obs).classification
            )
        }
    }

    @Test
    fun userDisconnectHolds() {
        val result = ConnectOutcome.classify(ConnectOutcome.Observation.UserDisconnect)
        assertEquals(ConnectOutcome.Class.Held, result.classification)
        assertEquals(ConnectOutcome.HoldReason.UserDisconnected, result.holdReason)
        assertNull(
            ConnectOutcome.classify(ConnectOutcome.Observation.ConnectedOk).holdReason
        )
    }

    @Test
    fun authFailedOnceRetriesThenCapHolds() {
        assertEquals(
            ConnectOutcome.Class.Retry,
            ConnectOutcome.classify(ConnectOutcome.Observation.AuthFailedOnce).classification
        )
        val cap = ConnectOutcome.classify(ConnectOutcome.Observation.AuthFailedCap)
        assertEquals(ConnectOutcome.Class.Held, cap.classification)
        assertEquals(ConnectOutcome.HoldReason.Unreachable, cap.holdReason)
    }

    @Test
    fun unknownHerrRetries() {
        assertEquals(
            ConnectOutcome.Class.Retry,
            ConnectOutcome.classify(ConnectOutcome.Observation.Herr(0x99)).classification
        )
    }
}
