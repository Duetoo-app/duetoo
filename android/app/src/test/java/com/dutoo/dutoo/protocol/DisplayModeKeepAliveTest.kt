package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.HelloMessage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * T-K12 — repeated sealed DISPLAY_MODE (keepalive) leaves permission,
 * Approved and chip unchanged and does not re-emit UI.
 */
class DisplayModeKeepAliveTest {
    @Test
    fun repeatedDisplayModeDoesNotReEmitUi() {
        val fixture = ReadyClientFixture(
            hello = HelloMessage(3, 100, 100, 160, emptyList())
        )
        val machine = fixture.machine
        fun displayModeFrame(mode: Int): AuthFrames.Frame {
            val (nonce, sealed) = fixture.host.seal(
                EncryptedRecordKind.CONTROL,
                byteArrayOf(mode.toByte()),
                AuthFrames.Type.DISPLAY_MODE
            )
            return AuthFrames.Frame(
                AuthFrames.Type.DISPLAY_MODE,
                EncryptedRecord.encodeSealedDautPayload(nonce, sealed)
            )
        }
        val first = machine.onControlFrame(displayModeFrame(AuthFrames.DisplayMode.MIRROR))
        assertEquals(ClientAuthState.Approved, first.ui!!.state)
        assertEquals(AuthFrames.DisplayMode.MIRROR, first.ui!!.displayMode)
        val permission = first.ui!!.permission
        val keepalive = machine.onControlFrame(displayModeFrame(AuthFrames.DisplayMode.MIRROR))
        assertNull(keepalive.ui)
        assertEquals(ClientAuthState.Approved, machine.currentState)
        assertEquals(permission, machine.currentPermission)
        assertTrue(machine.isStreamingApproved())
    }
}
