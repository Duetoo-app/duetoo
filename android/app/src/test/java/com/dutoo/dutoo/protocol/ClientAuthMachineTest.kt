package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.AvcProfile
import com.dutoo.dutoo.HelloMessage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ClientAuthMachineTest {
    @Test
    fun startSendsHelloV2AndIdent() {
        val keys = SoftDeviceKeyStore()
        val pins = InMemoryHostPinStore()
        val machine = ClientAuthMachine(keys, pins, "MatePad", "10.0.0.1")
        val out = machine.start(
            HelloMessage(1, 1920, 1200, 240, listOf(AvcProfile(100, 40)))
        )
        assertEquals(2, out.framesToSend.size)
        // HELLO magic
        assertEquals(0x48, out.framesToSend[0][0].toInt() and 0xFF)
        assertEquals(0x00.toByte(), out.framesToSend[0][4])
        assertEquals(0x02.toByte(), out.framesToSend[0][5])
        val ident = AuthFrames.decode(out.framesToSend[1]) as AuthFrames.Decode.Ok
        assertEquals(AuthFrames.Type.IDENT, ident.frame.type)
        assertEquals(ClientAuthState.WaitingForMac, out.ui?.state)
    }

    @Test
    fun herrMapsToPlainLanguage() {
        val machine = ClientAuthMachine(
            SoftDeviceKeyStore(),
            InMemoryHostPinStore(),
            "Tab",
            "1.2.3.4"
        )
        machine.start(HelloMessage(2, 100, 100, 160, emptyList()))
        val out = machine.onHerr(AuthFrames.Herr.PAIRING_CLOSED)
        assertEquals(ClientAuthState.Failed, out.ui?.state)
        assertTrue(out.ui?.message?.contains("Pair New Device") == true)
        assertTrue(out.abort)
    }

    @Test
    fun viewOnlySuppressesSendPolicy() {
        assertTrue(!PermissionPolicy.shouldSendTouches(DevicePermission.VIEW_ONLY))
        assertTrue(PermissionPolicy.shouldSendTouches(DevicePermission.CONTROL))
    }
}
