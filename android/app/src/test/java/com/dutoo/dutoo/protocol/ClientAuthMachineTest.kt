package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.AvcProfile
import com.dutoo.dutoo.HandshakeReply
import com.dutoo.dutoo.HelloMessage
import org.json.JSONObject
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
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

    private fun loadTransport(): JSONObject {
        var dir = File("").absoluteFile
        repeat(8) {
            val candidate = File(dir, "protocol/fixtures/transport-v3.json")
            if (candidate.exists()) return JSONObject(candidate.readText())
            dir = dir.parentFile ?: return@repeat
        }
        val alt = File("../../protocol/fixtures/transport-v3.json")
        require(alt.exists()) { "transport-v3.json not found" }
        return JSONObject(alt.readText())
    }

    private fun completeCrypto(machine: ClientAuthMachine): ClientAuthOutput {
        val aead = loadTransport().getJSONObject("aead")
        return machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.CRYPTO_ON,
                hex(aead.getString("cryptoOnHostPayload"))
            )
        )
    }

    private fun completeCryptoReconnect(machine: ClientAuthMachine): ClientAuthOutput {
        val aead = loadTransport().getJSONObject("aead")
        return machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.CRYPTO_ON,
                hex(aead.getString("reconnectCryptoOnHostPayload"))
            )
        )
    }

    /** Machine with vector ephC + nonceC so OFFER/ACCEPT KATs apply. */
    private fun vectorMachine(
        pins: HostPinStore = InMemoryHostPinStore()
    ): ClientAuthMachine {
        val v = load()
        val keys = v.getJSONObject("keys")
        val ids = v.getJSONObject("ids")
        return ClientAuthMachine(
            keys = vectorKeys(),
            pins = pins,
            deviceName = ids.getString("name"),
            hostAddress = "10.0.0.5",
            ephemeralFactory = {
                hex(keys.getString("ephCPriv")) to hex(keys.getString("ephCPub"))
            },
            nonceFactory = { hex(ids.getString("nonceC")) }
        )
    }

    /** Cryptographically valid ACCEPT for the vector transcript/session key. */
    private fun vectorAcceptPayload(
        permission: Int = 0,
        trusted: Boolean = true
    ): ByteArray {
        val v = load()
        val keys = v.getJSONObject("keys")
        val derived = v.getJSONObject("derived")
        val transcript = hex(derived.getString("transcript"))
        val sessionKey = hex(derived.getString("sessionKeyK"))
        val mac = PairingCrypto.acceptMac(sessionKey, transcript, permission, trusted)
        val hostMsg = PairingCrypto.HOST_SIG + transcript +
            byteArrayOf(permission.toByte(), if (trusted) 1 else 0)
        val hostSig = PairingCrypto.sign(hex(keys.getString("hostPriv")), hostMsg)
        return mac + hostSig + byteArrayOf(
            permission.toByte(),
            if (trusted) 1 else 0
        )
    }

    private fun completeVectorOffer(machine: ClientAuthMachine): ClientAuthOutput {
        val v = load()
        machine.start(HelloMessage(3, 100, 100, 160, emptyList()))
        return machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.OFFER,
                hex(v.getJSONObject("payloads").getString("OFFER"))
            )
        )
    }

    @Test
    fun startSendsHelloV3AndIdent() {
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
        assertEquals(0x03.toByte(), out.framesToSend[0][5])
        val ident = AuthFrames.decode(out.framesToSend[1]) as AuthFrames.Decode.Ok
        assertEquals(AuthFrames.Type.IDENT, ident.frame.type)
        assertEquals(ClientAuthState.WaitingForMac, out.ui?.state)
    }

    @Test
    fun offerProducesRevealAndCodeUi() {
        val machine = vectorMachine()
        val out = completeVectorOffer(machine)
        assertEquals(1, out.framesToSend.size)
        val reveal = AuthFrames.decode(out.framesToSend[0]) as AuthFrames.Decode.Ok
        assertEquals(AuthFrames.Type.REVEAL, reveal.frame.type)
        assertEquals(ClientAuthState.Code, out.ui?.state)
        assertTrue(out.ui!!.sasFormatted.isNotBlank())
        assertEquals(
            load().getJSONObject("ids").getString("hostName"),
            out.ui!!.hostName
        )
    }

    @Test
    fun trustedReconnectChallengeProofAuthOk() {
        val v = load()
        val keysJson = v.getJSONObject("keys")
        val ids = v.getJSONObject("ids")
        val t = loadTransport()
        val pins = InMemoryHostPinStore()
        pins.pin(
            hex(ids.getString("hostId")),
            hex(keysJson.getString("hostPub")),
            ids.getString("hostName")
        )
        val machine = ClientAuthMachine(
            keys = vectorKeys(),
            pins = pins,
            deviceName = ids.getString("name"),
            hostAddress = "10.0.0.5",
            ephemeralFactory = {
                hex(keysJson.getString("ephCPriv")) to hex(keysJson.getString("ephCPub"))
            },
            nonceFactory = { hex(ids.getString("nonceC")) }
        )
        machine.start(HelloMessage(3, 100, 100, 160, emptyList()))
        val nonceH = hex(ids.getString("nonceH"))
        val hostChallengeMsg = PairingCrypto.HOST_REAUTH +
            hex(ids.getString("nonceC")) + nonceH +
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
        assertEquals(ClientAuthState.WaitingForMac, authOk.ui?.state)
        assertEquals(DevicePermission.CONTROL, machine.currentPermission)
        assertFalse(authOk.ui!!.showViewOnlyChip)

        val keyOfferPayload = hex(t.getJSONObject("frames").getString("KEY_OFFER"))
        val offerDecoded = AuthFrames.decode(keyOfferPayload) as AuthFrames.Decode.Ok
        val keyOffer = machine.onControlFrame(offerDecoded.frame)
        assertEquals(1, keyOffer.framesToSend.size)
        val confirm = AuthFrames.decode(keyOffer.framesToSend[0]) as AuthFrames.Decode.Ok
        assertEquals(AuthFrames.Type.KEY_CONFIRM, confirm.frame.type)
        val cryptoOn = completeCryptoReconnect(machine)
        assertEquals(1, cryptoOn.framesToSend.size)
        assertTrue(machine.isTransportReady)

        val hack = machine.onHack(HandshakeReply.Config(1920, 1080, 100, 40, 30))
        assertFalse(hack.abort)
        assertEquals(ClientAuthState.Approved, hack.ui?.state)
        assertNotNull(hack.configured)
    }

    @Test
    fun keyOfferSignatureMitmFails() {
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
            keys = vectorKeys(),
            pins = pins,
            deviceName = ids.getString("name"),
            hostAddress = "10.0.0.5",
            ephemeralFactory = {
                hex(keysJson.getString("ephCPriv")) to hex(keysJson.getString("ephCPub"))
            },
            nonceFactory = { hex(ids.getString("nonceC")) }
        )
        machine.start(HelloMessage(3, 100, 100, 160, emptyList()))
        val nonceH = hex(ids.getString("nonceH"))
        val hostChallengeMsg = PairingCrypto.HOST_REAUTH +
            hex(ids.getString("nonceC")) + nonceH +
            hex(ids.getString("deviceId")) +
            hex(ids.getString("hostId"))
        val hostSig = PairingCrypto.sign(
            hex(keysJson.getString("hostPriv")),
            hostChallengeMsg
        )
        machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.CHALLENGE,
                hex(ids.getString("hostId")) + nonceH + hostSig
            )
        )
        machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.AUTH_OK,
                byteArrayOf(DevicePermission.CONTROL.toByte(), 1)
            )
        )
        // MITM: valid attacker P-256 ephH + signature over the real ephH.
        // Must fail signature verify (not ECDH on an invalid curve point).
        val t = loadTransport()
        val offerBytes = hex(t.getJSONObject("frames").getString("KEY_OFFER"))
        val offerDecoded = AuthFrames.decode(offerBytes) as AuthFrames.Decode.Ok
        val real = TransportFrames.KeyOffer.decode(offerDecoded.frame.payload)!!
        val (_, attackerEph) = PairingCrypto.generateEphemeral()
        assertEquals(65, attackerEph.size)
        assertEquals(0x04.toByte(), attackerEph[0])
        // Prove the attacker point is a valid curve point (ECDH would succeed).
        val (_, deviceEphPriv) = PairingCrypto.generateEphemeral()
        val z = PairingCrypto.ecdh(deviceEphPriv, attackerEph)
        assertEquals(32, z.size)
        val swapped = TransportFrames.KeyOffer(attackerEph, real.hostSig).encode()
        val out = machine.onControlFrame(
            AuthFrames.Frame(AuthFrames.Type.KEY_OFFER, swapped)
        )
        assertTrue(out.abort)
        assertEquals("KEY_OFFER signature", out.ui?.message)
        assertFalse(machine.isTransportReady)
    }

    @Test
    fun keyOfferMitmSignatureCheckIsWhatRejects() {
        val t = loadTransport()
        val ids = t.getJSONObject("ids")
        val keysJson = load().getJSONObject("keys")
        val offerBytes = hex(t.getJSONObject("frames").getString("KEY_OFFER"))
        val offerDecoded = AuthFrames.decode(offerBytes) as AuthFrames.Decode.Ok
        val real = TransportFrames.KeyOffer.decode(offerDecoded.frame.payload)!!
        val (_, attackerEph) = PairingCrypto.generateEphemeral()
        val offerMsg = PairingCrypto.keyOfferMessage(
            hex(ids.getString("nonceC")),
            hex(ids.getString("nonceH")),
            hex(ids.getString("deviceId")),
            hex(ids.getString("hostId")),
            attackerEph
        )
        // Wrong-key / wrong-message signature must not verify.
        assertFalse(
            PairingCrypto.verify(
                hex(keysJson.getString("hostPub")),
                offerMsg,
                real.hostSig
            )
        )
        // Same attacker point is ECDH-valid (mutation would pass ECDH without verify).
        val (devicePriv, _) = PairingCrypto.generateEphemeral()
        assertEquals(32, PairingCrypto.ecdh(devicePriv, attackerEph).size)
    }

    @Test
    fun permissionUpdateAndSessionEndAndCancel() {
        val machine = vectorMachine()
        completeVectorOffer(machine)
        machine.onControlFrame(
            AuthFrames.Frame(AuthFrames.Type.ACCEPT, vectorAcceptPayload())
        )
        completeCrypto(machine)
        val v = loadTransport()
        val ids = v.getJSONObject("ids")
        val kRoot = TransportCrypto.rootFromSessionKey(
            hex(ids.getString("sessionKeyK")),
            hex(ids.getString("transcript"))
        )
        val host = TransportCrypto.SessionCryptoState(
            TransportCrypto.schedule(kRoot),
            roleIsHost = true,
            kRoot = kRoot
        )
        val (nonce, ct) = host.seal(
            EncryptedRecordKind.CONTROL,
            byteArrayOf(DevicePermission.CONTROL.toByte()),
            AuthFrames.Type.PERMISSION_UPDATE
        )
        val perm = machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.PERMISSION_UPDATE,
                EncryptedRecord.encodeSealedDautPayload(nonce, ct)
            )
        )
        assertEquals(DevicePermission.CONTROL, machine.currentPermission)
        assertFalse(perm.ui!!.showViewOnlyChip)

        val (endNonce, endCt) = host.seal(
            EncryptedRecordKind.CONTROL,
            byteArrayOf(2),
            AuthFrames.Type.SESSION_END
        )
        val end = machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.SESSION_END,
                EncryptedRecord.encodeSealedDautPayload(endNonce, endCt)
            )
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
        machine.start(HelloMessage(3, 100, 100, 160, emptyList()))
        val out = machine.onHerr(AuthFrames.Herr.PAIRING_CLOSED)
        assertEquals(ClientAuthState.Failed, out.ui?.state)
        assertTrue(out.ui?.message?.contains("isn't accepting new devices") == true)
        assertTrue(out.abort)

        val declined = machine.onHerr(AuthFrames.Herr.PAIRING_DENIED)
        assertEquals(ClientAuthState.Declined, declined.ui?.state)
        val expired = machine.onHerr(AuthFrames.Herr.PAIRING_EXPIRED)
        assertEquals(ClientAuthState.Expired, expired.ui?.state)
        val locked = machine.onHerr(AuthFrames.Herr.TOO_MANY_ATTEMPTS)
        assertEquals(ClientAuthState.TooManyAttempts, locked.ui?.state)
    }

    @Test
    fun outOfStateHackAborts() {
        val machine = ClientAuthMachine(
            SoftDeviceKeyStore(),
            InMemoryHostPinStore(),
            "Tab",
            "1.2.3.4"
        )
        machine.start(HelloMessage(3, 100, 100, 160, emptyList()))
        val out = machine.onHack(
            HandshakeReply.Config(1920, 1080, 100, 40, 30)
        )
        assertTrue(out.abort)
        assertEquals(ClientAuthState.Failed, out.ui?.state)
        assertTrue(out.configured == null)
    }

    @Test
    fun hackAllowedAfterSuccessfulAccept() {
        val pins = InMemoryHostPinStore()
        val machine = vectorMachine(pins)
        completeVectorOffer(machine)
        val accepted = machine.onControlFrame(
            AuthFrames.Frame(AuthFrames.Type.ACCEPT, vectorAcceptPayload())
        )
        assertFalse(accepted.abort)
        assertEquals(ClientAuthState.Approved, accepted.ui?.state)
        completeCrypto(machine)
        assertTrue(machine.isTransportReady)

        val hack = machine.onHack(HandshakeReply.Config(1920, 1080, 100, 40, 30))
        assertFalse(hack.abort)
        assertEquals(ClientAuthState.Approved, hack.ui?.state)
        assertNotNull(hack.configured)
    }

    @Test
    fun outOfStateAuthOkAborts() {
        val machine = ClientAuthMachine(
            SoftDeviceKeyStore(),
            InMemoryHostPinStore(),
            "Tab",
            "1.2.3.4"
        )
        machine.start(HelloMessage(3, 100, 100, 160, emptyList()))
        val out = machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.AUTH_OK,
                byteArrayOf(DevicePermission.CONTROL.toByte(), 1)
            )
        )
        assertTrue(out.abort)
        assertEquals(ClientAuthState.Failed, out.ui?.state)
    }

    @Test
    fun acceptWithBadMacFails() {
        val machine = vectorMachine()
        completeVectorOffer(machine)
        val badAccept = ByteArray(98) { 0x11 }
        val out = machine.onControlFrame(
            AuthFrames.Frame(AuthFrames.Type.ACCEPT, badAccept)
        )
        assertTrue(out.abort)
        assertEquals(ClientAuthState.Failed, out.ui?.state)
    }

    @Test
    fun pinMismatchOnOfferRejects() {
        val v = load()
        val ids = v.getJSONObject("ids")
        val keys = v.getJSONObject("keys")
        val pins = InMemoryHostPinStore()
        val otherPub = ByteArray(65) { 0x04 }
        otherPub[0] = 0x04
        pins.pin(
            hex(ids.getString("hostId")),
            otherPub,
            "Impostor Mac"
        )
        val machine = vectorMachine(pins)
        machine.start(HelloMessage(3, 100, 100, 160, emptyList()))
        val out = machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.OFFER,
                hex(v.getJSONObject("payloads").getString("OFFER"))
            )
        )
        assertTrue(out.abort)
        assertEquals(ClientAuthState.Failed, out.ui?.state)
        assertTrue(
            out.ui!!.message.contains("not the host you paired", ignoreCase = true)
        )
        // Existing pin must not change.
        val looked = pins.lookup(hex(ids.getString("hostId")))!!
        assertArrayEquals(otherPub, looked.first)
        assertEquals("Impostor Mac", looked.second)
        // Vector hostPub must not have been written.
        assertFalse(looked.first.contentEquals(hex(keys.getString("hostPub"))))
    }

    @Test
    fun acceptTrustedPinsWhenNoExistingPin() {
        val v = load()
        val ids = v.getJSONObject("ids")
        val keys = v.getJSONObject("keys")
        val pins = InMemoryHostPinStore()
        val machine = vectorMachine(pins)
        completeVectorOffer(machine)
        val out = machine.onControlFrame(
            AuthFrames.Frame(AuthFrames.Type.ACCEPT, vectorAcceptPayload(trusted = true))
        )
        assertFalse(out.abort)
        assertEquals(ClientAuthState.Approved, out.ui?.state)
        val looked = pins.lookup(hex(ids.getString("hostId")))
        assertNotNull(looked)
        assertArrayEquals(hex(keys.getString("hostPub")), looked!!.first)
        assertEquals(ids.getString("hostName"), looked.second)
    }

    @Test
    fun acceptTrustedDoesNotOverwriteExistingPin() {
        val v = load()
        val ids = v.getJSONObject("ids")
        val keys = v.getJSONObject("keys")
        val pins = InMemoryHostPinStore()
        val hostId = hex(ids.getString("hostId"))
        val hostPub = hex(keys.getString("hostPub"))
        // Same pub as offer so onOffer succeeds; we then verify pin is not re-written
        // with a different name / that a concurrent different pin is preserved.
        pins.pin(hostId, hostPub, "Original Name")
        val machine = vectorMachine(pins)
        completeVectorOffer(machine)
        val out = machine.onControlFrame(
            AuthFrames.Frame(AuthFrames.Type.ACCEPT, vectorAcceptPayload(trusted = true))
        )
        assertFalse(out.abort)
        assertEquals(ClientAuthState.Approved, out.ui?.state)
        val looked = pins.lookup(hostId)!!
        assertArrayEquals(hostPub, looked.first)
        // Must keep original pin metadata — never overwrite.
        assertEquals("Original Name", looked.second)
    }

    @Test
    fun acceptTrustedAbortsWhenExistingPinPubDiffers() {
        val v = load()
        val ids = v.getJSONObject("ids")
        val keys = v.getJSONObject("keys")
        val pins = InMemoryHostPinStore()
        val hostId = hex(ids.getString("hostId"))
        val hostPub = hex(keys.getString("hostPub"))
        // Pin same hostId with matching pub first so OFFER is allowed, then
        // swap the stored pin to a different pub before ACCEPT (simulates race /
        // corrupted store between OFFER and ACCEPT).
        pins.pin(hostId, hostPub, "Desk")
        val machine = vectorMachine(pins)
        completeVectorOffer(machine)
        val otherPub = ByteArray(65) { i -> if (i == 0) 0x04 else 0xAA.toByte() }
        pins.pin(hostId, otherPub, "Desk")
        val out = machine.onControlFrame(
            AuthFrames.Frame(AuthFrames.Type.ACCEPT, vectorAcceptPayload(trusted = true))
        )
        assertTrue(out.abort)
        assertEquals(ClientAuthState.Failed, out.ui?.state)
        assertTrue(
            out.ui!!.message.contains("not the host you paired", ignoreCase = true)
        )
        val looked = pins.lookup(hostId)!!
        assertArrayEquals(otherPub, looked.first)
        assertFalse(looked.first.contentEquals(hostPub))
    }

    @Test
    fun outOfStateOfferAborts() {
        val machine = vectorMachine()
        completeVectorOffer(machine) // now in Code
        val v = load()
        val out = machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.OFFER,
                hex(v.getJSONObject("payloads").getString("OFFER"))
            )
        )
        assertTrue(out.abort)
        assertEquals(ClientAuthState.Failed, out.ui?.state)
    }

    @Test
    fun outOfStateAcceptAborts() {
        val machine = vectorMachine()
        machine.start(HelloMessage(3, 100, 100, 160, emptyList()))
        // Still WaitingForMac — ACCEPT before OFFER/Code must fail.
        val out = machine.onControlFrame(
            AuthFrames.Frame(AuthFrames.Type.ACCEPT, vectorAcceptPayload())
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

    private fun loadQr(): JSONObject {
        var dir = File("").absoluteFile
        repeat(8) {
            val candidate = File(dir, "protocol/fixtures/pairing-v2-qr.json")
            if (candidate.exists()) return JSONObject(candidate.readText())
            dir = dir.parentFile ?: return@repeat
        }
        return JSONObject(File("../../protocol/fixtures/pairing-v2-qr.json").readText())
    }

    @Test
    fun qrOfferNeverEntersTypedCodeState() {
        val qrFixture = loadQr()
        val qr = QrPairingPayload.parse(qrFixture.getJSONObject("uri").getString("ipv4"))
            .getOrThrow()
        val machine = ClientAuthMachine(
            vectorKeys(),
            InMemoryHostPinStore(),
            load().getJSONObject("ids").getString("name"),
            "10.0.0.5",
            scannedQr = qr,
            ephemeralFactory = {
                val keys = load().getJSONObject("keys")
                hex(keys.getString("ephCPriv")) to hex(keys.getString("ephCPub"))
            },
            nonceFactory = { hex(load().getJSONObject("ids").getString("nonceC")) }
        )
        machine.start(HelloMessage(3, 100, 100, 160, emptyList()))
        val out = machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.OFFER,
                hex(load().getJSONObject("payloads").getString("OFFER"))
            )
        )
        assertNotEquals(
            "QR scan must not fall into typed OTP UI",
            ClientAuthState.Code,
            out.ui?.state
        )
        assertEquals(ClientAuthState.WaitingForMac, out.ui?.state)
        assertTrue(out.ui?.sasFormatted.isNullOrEmpty())
    }

    @Test
    fun qrOfferSendsRevealAndQrProofFrames() {
        val qrFixture = loadQr()
        val qr = QrPairingPayload.parse(qrFixture.getJSONObject("uri").getString("ipv4"))
            .getOrThrow()
        val machine = ClientAuthMachine(
            vectorKeys(),
            InMemoryHostPinStore(),
            load().getJSONObject("ids").getString("name"),
            "10.0.0.5",
            scannedQr = qr,
            ephemeralFactory = {
                val keys = load().getJSONObject("keys")
                hex(keys.getString("ephCPriv")) to hex(keys.getString("ephCPub"))
            },
            nonceFactory = { hex(load().getJSONObject("ids").getString("nonceC")) }
        )
        machine.start(HelloMessage(3, 100, 100, 160, emptyList()))
        val out = machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.OFFER,
                hex(load().getJSONObject("payloads").getString("OFFER"))
            )
        )
        assertEquals(2, out.framesToSend.size)
        val reveal = AuthFrames.decode(out.framesToSend[0]) as AuthFrames.Decode.Ok
        assertEquals(AuthFrames.Type.REVEAL, reveal.frame.type)
        val qrFrame = AuthFrames.decode(out.framesToSend[1]) as AuthFrames.Decode.Ok
        assertEquals(AuthFrames.Type.QR_PROOF, qrFrame.frame.type)
        val expectedProof = qrFixture.getJSONObject("frames").getString("QR_PROOF")
        assertEquals(expectedProof, out.framesToSend[1].toHex())
        assertEquals(ClientAuthState.WaitingForMac, out.ui?.state)
        val hostName = load().getJSONObject("ids").getString("hostName")
        assertTrue(out.ui!!.message.contains("accept", ignoreCase = true))
        assertTrue(out.ui!!.message.contains(hostName))
    }

    @Test
    fun qrPathAcceptsWhileWaitingForMac() {
        val qrFixture = loadQr()
        val qr = QrPairingPayload.parse(qrFixture.getJSONObject("uri").getString("ipv4"))
            .getOrThrow()
        val machine = ClientAuthMachine(
            vectorKeys(),
            InMemoryHostPinStore(),
            load().getJSONObject("ids").getString("name"),
            "10.0.0.5",
            scannedQr = qr,
            ephemeralFactory = {
                val keys = load().getJSONObject("keys")
                hex(keys.getString("ephCPriv")) to hex(keys.getString("ephCPub"))
            },
            nonceFactory = { hex(load().getJSONObject("ids").getString("nonceC")) }
        )
        machine.start(HelloMessage(3, 100, 100, 160, emptyList()))
        machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.OFFER,
                hex(load().getJSONObject("payloads").getString("OFFER"))
            )
        )
        val accepted = machine.onControlFrame(
            AuthFrames.Frame(AuthFrames.Type.ACCEPT, vectorAcceptPayload())
        )
        assertEquals(ClientAuthState.Approved, accepted.ui?.state)
        assertFalse(accepted.abort)
    }

    @Test
    fun displayModeNotifyUpdatesUi() {
        val approved = vectorMachine()
        completeVectorOffer(approved)
        val accepted = approved.onControlFrame(
            AuthFrames.Frame(AuthFrames.Type.ACCEPT, vectorAcceptPayload())
        )
        assertEquals(ClientAuthState.Approved, accepted.ui?.state)
        completeCrypto(approved)

        val v = loadTransport()
        val ids = v.getJSONObject("ids")
        val kRoot = TransportCrypto.rootFromSessionKey(
            hex(ids.getString("sessionKeyK")),
            hex(ids.getString("transcript"))
        )
        val host = TransportCrypto.SessionCryptoState(
            TransportCrypto.schedule(kRoot),
            roleIsHost = true,
            kRoot = kRoot
        )
        val (mNonce, mCt) = host.seal(
            EncryptedRecordKind.CONTROL,
            byteArrayOf(AuthFrames.DisplayMode.MIRROR.toByte()),
            AuthFrames.Type.DISPLAY_MODE
        )
        val mirror = approved.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.DISPLAY_MODE,
                EncryptedRecord.encodeSealedDautPayload(mNonce, mCt)
            )
        )
        assertEquals(ClientAuthState.Approved, mirror.ui?.state)
        assertEquals(AuthFrames.DisplayMode.MIRROR, mirror.ui?.displayMode)

        val (eNonce, eCt) = host.seal(
            EncryptedRecordKind.CONTROL,
            byteArrayOf(AuthFrames.DisplayMode.EXTEND.toByte()),
            AuthFrames.Type.DISPLAY_MODE
        )
        val extend = approved.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.DISPLAY_MODE,
                EncryptedRecord.encodeSealedDautPayload(eNonce, eCt)
            )
        )
        assertEquals(ClientAuthState.Approved, extend.ui?.state)
        assertEquals(AuthFrames.DisplayMode.EXTEND, extend.ui?.displayMode)

        // Cleartext DISPLAY_MODE after CRYPTO_ON fails closed.
        val cleartext = approved.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.DISPLAY_MODE,
                byteArrayOf(AuthFrames.DisplayMode.MIRROR.toByte())
            )
        )
        assertTrue(cleartext.abort)
    }

    @Test
    fun autoReconnectOfferAbortsNeedsPairingWithoutSas() {
        val pins = InMemoryHostPinStore()
        val v = load()
        val keys = v.getJSONObject("keys")
        val ids = v.getJSONObject("ids")
        pins.pin(
            hex(ids.getString("hostId")),
            hex(keys.getString("hostPub")),
            ids.getString("hostName")
        )
        val machine = ClientAuthMachine(
            keys = vectorKeys(),
            pins = pins,
            deviceName = ids.getString("name"),
            hostAddress = "10.0.0.5",
            authIntent = AuthIntent.AutoReconnect,
            ephemeralFactory = {
                hex(keys.getString("ephCPriv")) to hex(keys.getString("ephCPub"))
            },
            nonceFactory = { hex(ids.getString("nonceC")) }
        )
        machine.start(HelloMessage(3, 100, 100, 160, emptyList()))
        val out = machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.OFFER,
                hex(v.getJSONObject("payloads").getString("OFFER"))
            )
        )
        assertTrue(out.abort)
        assertEquals(ClientAuthState.Failed, out.ui?.state)
        assertTrue(out.ui?.message?.contains("paired again") == true)
        assertTrue(out.ui?.sasFormatted.isNullOrEmpty())
        // Pin untouched.
        assertNotNull(pins.lookup(hex(ids.getString("hostId"))))
    }

    @Test
    fun waitingForStreamOverlayTimingConstant() {
        assertEquals(700L, PairingUiState.WAITING_FOR_STREAM_OVERLAY_MS)
    }

    @Test
    fun pairingClientCopyIsHostAgnostic() {
        assertTrue(PairingClientCopy.waitingForHost("").contains("host"))
        assertTrue(PairingClientCopy.waitingForHost("Desk").contains("Desk"))
        assertTrue(PairingClientCopy.enterCodeOn("").contains("host"))
        assertEquals(PairingClientCopy.NOT_PINNED_HOST, "This is not the host you paired with")
        assertEquals(PairingClientCopy.NOT_QR_HOST, "This is not the host from the QR code")
    }

    private fun ByteArray.toHex(): String = joinToString("") { "%02x".format(it) }
}
