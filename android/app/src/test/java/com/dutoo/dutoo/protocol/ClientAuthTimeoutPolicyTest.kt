package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Mostafa hand-test: Android must not sit on Connecting forever. */
class ClientAuthTimeoutPolicyTest {
    @Test
    fun waitingForMacTimesOutAfterDeadline() {
        assertFalse(
            ClientAuthTimeoutPolicy.shouldFail(
                state = ClientAuthState.WaitingForMac,
                elapsedMs = ClientAuthTimeoutPolicy.WAITING_FOR_HOST_MS - 1
            )
        )
        assertTrue(
            ClientAuthTimeoutPolicy.shouldFail(
                state = ClientAuthState.WaitingForMac,
                elapsedMs = ClientAuthTimeoutPolicy.WAITING_FOR_HOST_MS
            )
        )
    }

    @Test
    fun connectingTimesOutAfterDeadline() {
        assertTrue(
            ClientAuthTimeoutPolicy.shouldFail(
                state = ClientAuthState.Connecting,
                elapsedMs = ClientAuthTimeoutPolicy.WAITING_FOR_HOST_MS
            )
        )
    }

    @Test
    fun approvedAndCodeDoNotUseConnectingTimeout() {
        assertFalse(
            ClientAuthTimeoutPolicy.shouldFail(
                state = ClientAuthState.Approved,
                elapsedMs = ClientAuthTimeoutPolicy.WAITING_FOR_HOST_MS * 2
            )
        )
        assertFalse(
            ClientAuthTimeoutPolicy.shouldFail(
                state = ClientAuthState.Code,
                elapsedMs = ClientAuthTimeoutPolicy.WAITING_FOR_HOST_MS * 2
            )
        )
    }

    /** Spec 019 FR-019-06: Mac queue wait (90 s) + prompt (30 s) + margin. */
    @Test
    fun waitingForHostCoversMacQueuePlusPrompt() {
        assertTrue(ClientAuthTimeoutPolicy.WAITING_FOR_HOST_MS >= 120_000L)
        assertEquals(125_000L, ClientAuthTimeoutPolicy.WAITING_FOR_HOST_MS)
    }

    @Test
    fun waitingForMacSurvivesTheOldSixtySecondDeadline() {
        assertFalse(
            ClientAuthTimeoutPolicy.shouldFail(
                state = ClientAuthState.WaitingForMac,
                elapsedMs = 60_000L
            )
        )
        assertFalse(
            ClientAuthTimeoutPolicy.shouldFail(
                state = ClientAuthState.WaitingForMac,
                elapsedMs = 120_000L
            )
        )
        assertTrue(
            ClientAuthTimeoutPolicy.shouldFail(
                state = ClientAuthState.WaitingForMac,
                elapsedMs = 125_000L
            )
        )
    }
}
