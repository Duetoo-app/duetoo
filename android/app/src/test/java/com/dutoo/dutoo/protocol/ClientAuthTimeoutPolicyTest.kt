package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Manual 125 s vs auto 8 s (FR-020-16 / T-K6). */
class ClientAuthTimeoutPolicyTest {
    @Test
    fun waitingForMacTimesOutAfterManualDeadline() {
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
    fun autoReconnectTimesOutAfterEightSeconds() {
        assertEquals(8_000L, ClientAuthTimeoutPolicy.AUTO_CHALLENGE_MS)
        assertFalse(
            ClientAuthTimeoutPolicy.shouldFail(
                state = ClientAuthState.WaitingForMac,
                elapsedMs = 7_999L,
                intent = AuthIntent.AutoReconnect
            )
        )
        assertTrue(
            ClientAuthTimeoutPolicy.shouldFail(
                state = ClientAuthState.WaitingForMac,
                elapsedMs = 8_000L,
                intent = AuthIntent.AutoReconnect
            )
        )
        assertFalse(
            ClientAuthTimeoutPolicy.shouldFail(
                state = ClientAuthState.WaitingForMac,
                elapsedMs = 8_000L,
                intent = AuthIntent.Manual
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

    @Test
    fun manualWaitIsOneHundredTwentyFiveSeconds() {
        assertEquals(125_000L, ClientAuthTimeoutPolicy.WAITING_FOR_HOST_MS)
        assertEquals(
            125_000L,
            ClientAuthTimeoutPolicy.waitingForHostMs(AuthIntent.Manual)
        )
        assertEquals(
            8_000L,
            ClientAuthTimeoutPolicy.waitingForHostMs(AuthIntent.AutoReconnect)
        )
    }
}
