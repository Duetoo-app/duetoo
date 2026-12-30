package com.dutoo.dutoo.protocol

import org.json.JSONObject
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.File

class TransportCryptoFailureTest {
    private fun load(): JSONObject {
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

    private fun hex(s: String): ByteArray {
        val out = ByteArray(s.length / 2)
        for (i in out.indices) {
            out[i] = s.substring(i * 2, i * 2 + 2).toInt(16).toByte()
        }
        return out
    }

    private fun session(): Pair<ByteArray, TransportCrypto.SessionCryptoState> {
        val v = load()
        val ids = v.getJSONObject("ids")
        val kRoot = TransportCrypto.rootFromSessionKey(
            hex(ids.getString("sessionKeyK")),
            hex(ids.getString("transcript"))
        )
        val state = TransportCrypto.SessionCryptoState(
            TransportCrypto.schedule(kRoot),
            roleIsHost = true,
            kRoot = kRoot
        )
        return kRoot to state
    }

    @Test
    fun badTagFailsOpen() {
        val (_, host) = session()
        val (nonce, ct) = host.seal(EncryptedRecordKind.VIDEO, byteArrayOf(1, 2, 3))
        ct[ct.lastIndex] = (ct[ct.lastIndex].toInt() xor 0x01).toByte()
        val device = TransportCrypto.SessionCryptoState(
            TransportCrypto.schedule(session().first),
            roleIsHost = false,
            kRoot = session().first
        )
        try {
            device.open(EncryptedRecordKind.VIDEO, nonce, ct)
            fail("bad tag should fail")
        } catch (_: Exception) {
            assertTrue(true)
        }
    }

    @Test
    fun wrongCounterFailsOpen() {
        val (kRoot, host) = session()
        val device = TransportCrypto.SessionCryptoState(
            TransportCrypto.schedule(kRoot),
            roleIsHost = false,
            kRoot = kRoot
        )
        host.seal(EncryptedRecordKind.VIDEO, byteArrayOf(1))
        val (nonce, ct) = host.seal(EncryptedRecordKind.VIDEO, byteArrayOf(2))
        try {
            device.open(EncryptedRecordKind.VIDEO, nonce, ct)
            fail("wrong counter should fail")
        } catch (_: Exception) {
            assertTrue(true)
        }
    }

    @Test
    fun shortCiphertextFailsOpen() {
        try {
            TransportCrypto.openChaChaPoly(
                ByteArray(32),
                ByteArray(12),
                ByteArray(8),
                ByteArray(0)
            )
            fail("short ciphertext should fail")
        } catch (_: Exception) {
            assertTrue(true)
        }
    }

    @Test
    fun oversizePlaintextRejected() {
        val (_, host) = session()
        try {
            host.seal(
                EncryptedRecordKind.VIDEO,
                ByteArray(TransportCrypto.MAX_PLAINTEXT + 1)
            )
            fail("oversize should fail")
        } catch (_: Exception) {
            assertTrue(true)
        }
    }

    @Test
    fun postZeroizeSealFails() {
        val (_, host) = session()
        host.zeroize()
        assertTrue(host.schedule().keyHostToDevice.all { it.toInt() == 0 })
        try {
            host.seal(EncryptedRecordKind.VIDEO, byteArrayOf(1))
            fail("post-zeroize seal should fail")
        } catch (_: Exception) {
            assertTrue(true)
        }
    }

    @Test
    fun recvCounterExhaustedFailsOpen() {
        val (_, host) = session()
        host.zeroize()
        try {
            host.open(
                EncryptedRecordKind.VIDEO,
                ByteArray(TransportCrypto.NONCE_SIZE),
                ByteArray(TransportCrypto.TAG_SIZE)
            )
            fail("exhausted recv counter should fail open")
        } catch (e: IllegalStateException) {
            assertTrue(e.message?.contains("nonce exhausted") == true)
        }
    }

    @Test
    fun sealedCryptoOnRoundTrip() {
        val (kRoot, host) = session()
        val device = TransportCrypto.SessionCryptoState(
            TransportCrypto.schedule(kRoot),
            roleIsHost = false,
            kRoot = kRoot
        )
        val sealed = host.sealConfirm(
            TransportFrames.CryptoOn(
                TransportCrypto.SUITE_CHACHA,
                TransportCrypto.ROLE_HOST
            ).plaintext()
        )
        val opened = device.openConfirm(sealed)
        assertArrayEquals(
            TransportFrames.CryptoOn(
                TransportCrypto.SUITE_CHACHA,
                TransportCrypto.ROLE_HOST
            ).plaintext(),
            opened
        )
    }

    @Test
    fun aeadUnavailableBelowApi28() {
        assertFalse(TransportCrypto.isAeadAvailable(26))
        assertFalse(TransportCrypto.isAeadAvailable(27))
        assertTrue(TransportCrypto.isAeadAvailable(28))
    }

    @Test
    fun cryptoOnUnexpectedFails() {
        val machine = ClientAuthMachine(
            SoftDeviceKeyStore(),
            InMemoryHostPinStore(),
            "phone",
            "10.0.0.1"
        )
        val out = machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.CRYPTO_ON,
                ByteArray(30)
            )
        )
        assertTrue(out.abort)
    }

    @Test
    fun keyOfferUnexpectedFails() {
        val machine = ClientAuthMachine(
            SoftDeviceKeyStore(),
            InMemoryHostPinStore(),
            "phone",
            "10.0.0.1"
        )
        val out = machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.KEY_OFFER,
                ByteArray(129)
            )
        )
        assertTrue(out.abort)
    }
}
