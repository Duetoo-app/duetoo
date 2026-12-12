package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.AvcProfile
import com.dutoo.dutoo.HandshakeReply
import com.dutoo.dutoo.HelloMessage
import org.json.JSONObject
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class ClientAuthMachineTest {
    private fun load(): JSONObject {
        var dir = File("").absoluteFile
        repeat(8) {
            val candidate = File(dir, "protocol/fixtures/pairing-v2.json")
            if (candidate.exists()) return JSONObject(candidate.readText())
            dir = dir.parentFile ?: return@repeat
        }
        val alt = File("../../protocol/fixtures/pairing-v2.json")
        require(alt.exists()) { "pairing-v2.json not found" }
        return JSONObject(alt.readText())
    }

    private fun hex(s: String): ByteArray {
        val out = ByteArray(s.length / 2)
        for (i in out.indices) {
            out[i] = s.substring(i * 2, i * 2 + 2).toInt(16).toByte()
        }
        return out
    }

    private fun vectorKeys(): SoftDeviceKeyStore {
        val v = load()
        val keys = v.getJSONObject("keys")
        val ids = v.getJSONObject("ids")
        return SoftDeviceKeyStore(
            deviceId = hex(ids.getString("deviceId")),
            privateKey = hex(keys.getString("devicePriv"))
        )
    }

    @Test
    fun startSendsHelloV2AndIdent() {
        val machine = ClientAuthMachine(
            SoftDeviceKeyStore(),
            InMemoryHostPinStore(),
            "MatePad",
            "10.0.0.1"
        )
        val out = machine.start(
            HelloMessage(1, 1920, 1200, 240, listOf(AvcProfile(100, 40)))
        )
        assertEquals(2, out.framesToSend.size)
        assertEquals(0x48, out.framesToSend[0][0].toInt() and 0xFF)
        assertEquals(0x00.toByte(), out.framesToSend[0][4])
        assertEquals(0x02.toByte(), out.framesToSend[0][5])
        val ident = AuthFrames.decode(out.framesToSend[1]) as AuthFrames.Decode.Ok
        assertEquals(AuthFrames.Type.IDENT, ident.frame.type)
        assertEquals(ClientAuthState.WaitingForMac, out.ui?.state)
    }

    @Test
    fun offerProducesRevealAndCodeUi() {
        val v = load()
        val name = v.getJSONObject("ids").getString("name")
        val machine = ClientAuthMachine(
            vectorKeys(),
            InMemoryHostPinStore(),
            name,
            "10.0.0.5"
        )
        machine.start(HelloMessage(2, 100, 100, 160, emptyList()))
        val offerPayload = hex(v.getJSONObject("payloads").getString("OFFER"))
        val out = machine.onControlFrame(
            AuthFrames.Frame(AuthFrames.Type.OFFER, offerPayload)
        )
        assertEquals(1, out.framesToSend.size)
        val reveal = AuthFrames.decode(out.framesToSend[0]) as AuthFrames.Decode.Ok
        assertEquals(AuthFrames.Type.REVEAL, reveal.frame.type)
        assertEquals(ClientAuthState.Code, out.ui?.state)
        assertTrue(out.ui!!.sasFormatted.isNotBlank())
        assertEquals(
            v.getJSONObject("ids").getString("hostName"),
            out.ui!!.hostName
        )
    }

    @Test
    fun trustedReconnectChallengeProofAuthOk() {
        val v = load()
        val keysJson = v.getJSONObject("keys")
        val ids = v.getJSONObject("ids")
        val pins = InMemoryHostPinStore()
        pins.pin(
            hex(ids.getString("hostId")),
            hex(keysJson.getString("hostPub")),
            ids.getString("hostName")
        )
        val machine = ClientAuthMachine(
            vectorKeys(),
            pins,
            ids.getString("name"),
            "10.0.0.5"
        )
        val begun = machine.start(HelloMessage(2, 100, 100, 160, emptyList()))
        val identFrame = AuthFrames.decode(begun.framesToSend[1]) as AuthFrames.Decode.Ok
        val ident = AuthFrames.Ident.decode(identFrame.frame.payload)!!
        val nonceH = PairingCrypto.randomBytes(32)
        val hostChallengeMsg = PairingCrypto.HOST_REAUTH +
            ident.nonceC + nonceH +
            hex(ids.getString("deviceId")) +
            hex(ids.getString("hostId"))
        val hostSig = PairingCrypto.sign(
            hex(keysJson.getString("hostPriv")),
            hostChallengeMsg
        )
        val challengePayload = hex(ids.getString("hostId")) + nonceH + hostSig
        val challenged = machine.onControlFrame(
            AuthFrames.Frame(AuthFrames.Type.CHALLENGE, challengePayload)
        )
        assertEquals(1, challenged.framesToSend.size)
        val proof = AuthFrames.decode(challenged.framesToSend[0]) as AuthFrames.Decode.Ok
        assertEquals(AuthFrames.Type.PROOF, proof.frame.type)

        val authOk = machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.AUTH_OK,
                byteArrayOf(DevicePermission.CONTROL.toByte(), 1)
            )
        )
        assertEquals(ClientAuthState.Approved, authOk.ui?.state)
        assertEquals(DevicePermission.CONTROL, machine.currentPermission)
        assertFalse(authOk.ui!!.showViewOnlyChip)
    }

    @Test
    fun permissionUpdateAndSessionEndAndCancel() {
        val machine = ClientAuthMachine(
            SoftDeviceKeyStore(),
            InMemoryHostPinStore(),
            "Tab",
            "1.1.1.1"
        )
        machine.start(HelloMessage(2, 100, 100, 160, emptyList()))
        val perm = machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.PERMISSION_UPDATE,
                byteArrayOf(DevicePermission.CONTROL.toByte())
            )
        )
        assertEquals(DevicePermission.CONTROL, machine.currentPermission)
        assertFalse(perm.ui!!.showViewOnlyChip)

        val end = machine.onControlFrame(
            AuthFrames.Frame(AuthFrames.Type.SESSION_END, byteArrayOf(2))
        )
        assertTrue(end.abort)
        assertEquals(ClientAuthState.Failed, end.ui?.state)
        assertTrue(end.ui!!.message.contains("trusted"))

        val cancelMachine = ClientAuthMachine(
            SoftDeviceKeyStore(),
            InMemoryHostPinStore(),
            "Tab",
            "1.1.1.1"
        )
        val cancelled = cancelMachine.cancel()
        assertTrue(cancelled.abort)
        assertEquals(ClientAuthState.Failed, cancelled.ui?.state)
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

        val declined = machine.onHerr(AuthFrames.Herr.PAIRING_DENIED)
        assertEquals(ClientAuthState.Declined, declined.ui?.state)
        val expired = machine.onHerr(AuthFrames.Herr.PAIRING_EXPIRED)
        assertEquals(ClientAuthState.Expired, expired.ui?.state)
        val locked = machine.onHerr(AuthFrames.Herr.TOO_MANY_ATTEMPTS)
        assertEquals(ClientAuthState.TooManyAttempts, locked.ui?.state)
    }

    @Test
    fun onHackMarksApproved() {
        val machine = ClientAuthMachine(
            SoftDeviceKeyStore(),
            InMemoryHostPinStore(),
            "Tab",
            "1.2.3.4"
        )
        machine.start(HelloMessage(2, 100, 100, 160, emptyList()))
        val out = machine.onHack(
            HandshakeReply.Config(1920, 1080, 100, 40, 30)
        )
        assertEquals(ClientAuthState.Approved, out.ui?.state)
        assertNotNull(out.configured)
    }

    @Test
    fun acceptWithBadMacFails() {
        val v = load()
        val machine = ClientAuthMachine(
            vectorKeys(),
            InMemoryHostPinStore(),
            v.getJSONObject("ids").getString("name"),
            "10.0.0.5"
        )
        machine.start(HelloMessage(2, 100, 100, 160, emptyList()))
        machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.OFFER,
                hex(v.getJSONObject("payloads").getString("OFFER"))
            )
        )
        val badAccept = ByteArray(98) { 0x11 }
        val out = machine.onControlFrame(
            AuthFrames.Frame(AuthFrames.Type.ACCEPT, badAccept)
        )
        assertTrue(out.abort)
        assertEquals(ClientAuthState.Failed, out.ui?.state)
    }

    @Test
    fun hostPinStoreRoundTrip() {
        val pins = InMemoryHostPinStore()
        val hostId = ByteArray(16) { it.toByte() }
        val hostPub = ByteArray(65) { 0x04 }
        pins.pin(hostId, hostPub, "Desk Mac")
        val looked = pins.lookup(hostId)
        assertNotNull(looked)
        assertEquals("Desk Mac", looked!!.second)
        assertArrayEquals(hostPub, looked.first)
        pins.forget(hostId)
        assertTrue(pins.lookup(hostId) == null)
        pins.pin(hostId, hostPub, "Desk Mac")
        pins.forgetAll()
        assertTrue(pins.lookup(hostId) == null)
    }

    @Test
    fun viewOnlySuppressesSendPolicy() {
        assertTrue(!PermissionPolicy.shouldSendTouches(DevicePermission.VIEW_ONLY))
        assertTrue(PermissionPolicy.shouldSendTouches(DevicePermission.CONTROL))
    }
}
