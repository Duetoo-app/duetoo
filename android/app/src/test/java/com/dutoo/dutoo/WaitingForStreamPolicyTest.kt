package com.dutoo.dutoo

import com.dutoo.dutoo.protocol.ClientAuthState
import com.dutoo.dutoo.protocol.PairingUiState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WaitingForStreamPolicyTest {

    @Test
    fun overlayDelayMatchesProtocolConstant() {
        assertEquals(700L, PairingUiState.WAITING_FOR_STREAM_OVERLAY_MS)
    }

    @Test
    fun showAfterHackOnlyAfterDelayWithoutFrames() {
        assertFalse(
            WaitingForStreamPolicy.shouldShowAfterHack(
                millisSinceConfigured = 0,
                receivedVideoFrame = false
            )
        )
        assertFalse(
            WaitingForStreamPolicy.shouldShowAfterHack(
                millisSinceConfigured = 699,
                receivedVideoFrame = false
            )
        )
        assertTrue(
            WaitingForStreamPolicy.shouldShowAfterHack(
                millisSinceConfigured = 700,
                receivedVideoFrame = false
            )
        )
        assertFalse(
            WaitingForStreamPolicy.shouldShowAfterHack(
                millisSinceConfigured = 700,
                receivedVideoFrame = true
            )
        )
    }

    @Test
    fun approvedShowsWaitingBeforeStreamConfig() {
        assertTrue(
            WaitingForStreamPolicy.shouldShowOnApproved(
                state = ClientAuthState.Approved,
                streamConfigured = false,
                receivedVideoFrame = false
            )
        )
        assertFalse(
            WaitingForStreamPolicy.shouldShowOnApproved(
                state = ClientAuthState.Approved,
                streamConfigured = true,
                receivedVideoFrame = false
            )
        )
        assertFalse(
            WaitingForStreamPolicy.shouldShowOnApproved(
                state = ClientAuthState.Code,
                streamConfigured = false,
                receivedVideoFrame = false
            )
        )
    }
}
