package com.dutoo.dutoo.protocol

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
}
