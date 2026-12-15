package com.dutoo.dutoo.protocol

import org.json.JSONObject
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.File

class TransportVectorTest {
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

    @Test
    fun firstPairScheduleMatchesFixture() {
        val v = load()
        val ids = v.getJSONObject("ids")
        val derived = v.getJSONObject("derived")
        val kRoot = TransportCrypto.rootFromSessionKey(
            hex(ids.getString("sessionKeyK")),
            hex(ids.getString("transcript"))
        )
        assertArrayEquals(hex(derived.getString("kRootFirstPair")), kRoot)
        val schedule = TransportCrypto.schedule(kRoot)
        assertArrayEquals(
            hex(derived.getString("keyHostToDevice")),
            schedule.keyHostToDevice
        )
        assertArrayEquals(
            hex(derived.getString("keyDeviceToHost")),
            schedule.keyDeviceToHost
        )
        assertArrayEquals(
            hex(derived.getString("nonceSaltHostToDevice")),
            schedule.nonceSaltHostToDevice
        )
        assertArrayEquals(
            hex(derived.getString("nonceSaltDeviceToHost")),
            schedule.nonceSaltDeviceToHost
        )
    }

    @Test
    fun reconnectScheduleMatchesFixture() {
        val v = load()
        val keys = v.getJSONObject("keys")
        val ids = v.getJSONObject("ids")
        val derived = v.getJSONObject("derived")
        val z = PairingCrypto.ecdh(
            hex(keys.getString("ephHPriv")),
            hex(keys.getString("ephCPub"))
        )
        assertArrayEquals(hex(keys.getString("ecdhZ")), z)
        val kRoot = TransportCrypto.rootFromReconnectEcdh(
            z,
            hex(ids.getString("nonceC")),
            hex(ids.getString("nonceH")),
            hex(ids.getString("deviceId")),
            hex(ids.getString("hostId"))
        )
        assertArrayEquals(hex(derived.getString("kRootReconnect")), kRoot)
    }

    @Test
    fun sealOpenAndFramesMatchFixture() {
        val v = load()
        val ids = v.getJSONObject("ids")
        val derived = v.getJSONObject("derived")
        val plain = v.getJSONObject("plaintexts")
        val aead = v.getJSONObject("aead")
        val frames = v.getJSONObject("frames")
        val kRoot = TransportCrypto.rootFromSessionKey(
            hex(ids.getString("sessionKeyK")),
            hex(ids.getString("transcript"))
        )
        val schedule = TransportCrypto.schedule(kRoot)
        val host = TransportCrypto.SessionCryptoState(schedule, roleIsHost = true, kRoot = kRoot)
        val device = TransportCrypto.SessionCryptoState(schedule, roleIsHost = false, kRoot = kRoot)

        val (vidNonce, vidCt) = host.seal(
            EncryptedRecordKind.VIDEO,
            hex(plain.getString("vidfAnnexB"))
        )
        assertArrayEquals(hex(aead.getString("vidfNonce0")), vidNonce)
        assertArrayEquals(hex(aead.getString("vidfCiphertextAndTag")), vidCt)
        assertArrayEquals(
            hex(frames.getString("VIDF_ENCRYPTED")),
            EncryptedRecord.encodeVideo(vidNonce, vidCt)
        )
        val opened = device.open(EncryptedRecordKind.VIDEO, vidNonce, vidCt)
        assertArrayEquals(hex(plain.getString("vidfAnnexB")), opened)

        val (touchNonce, touchCt) = device.seal(
            EncryptedRecordKind.TOUCH,
            hex(plain.getString("touch13"))
        )
        assertArrayEquals(hex(aead.getString("touchNonce0")), touchNonce)
        assertArrayEquals(hex(aead.getString("touchCiphertextAndTag")), touchCt)
        assertArrayEquals(
            hex(frames.getString("ETCH_ENCRYPTED")),
            EncryptedRecord.encodeTouch(touchNonce, touchCt)
        )
        assertArrayEquals(
            hex(plain.getString("touch13")),
            host.open(EncryptedRecordKind.TOUCH, touchNonce, touchCt)
        )

        // permission uses host send counter 1 after video
        val (permNonce, permCt) = host.seal(
            EncryptedRecordKind.CONTROL,
            hex(plain.getString("permissionUpdate")),
            AuthFrames.Type.PERMISSION_UPDATE
        )
        assertArrayEquals(hex(aead.getString("permissionNonce1")), permNonce)
        assertArrayEquals(hex(aead.getString("permissionCiphertextAndTag")), permCt)
        assertArrayEquals(
            hex(frames.getString("PERMISSION_UPDATE_ENCRYPTED")),
            AuthFrames.encode(
                AuthFrames.Frame(
                    AuthFrames.Type.PERMISSION_UPDATE,
                    EncryptedRecord.encodeSealedDautPayload(permNonce, permCt)
                )
            )
        )
        assertEquals(derived.getString("kRootFirstPair").length, 64)
    }

    @Test
    fun tamperReplayWrongKeyFailClosed() {
        val v = load()
        val ids = v.getJSONObject("ids")
        val plain = v.getJSONObject("plaintexts")
        val kRoot = TransportCrypto.rootFromSessionKey(
            hex(ids.getString("sessionKeyK")),
            hex(ids.getString("transcript"))
        )
        val schedule = TransportCrypto.schedule(kRoot)
        val host = TransportCrypto.SessionCryptoState(schedule, roleIsHost = true, kRoot = kRoot)
        val device = TransportCrypto.SessionCryptoState(schedule, roleIsHost = false, kRoot = kRoot)
        val (nonce, ct) = host.seal(
            EncryptedRecordKind.VIDEO,
            hex(plain.getString("vidfAnnexB"))
        )
        val flipped = ct.copyOf()
        flipped[0] = (flipped[0].toInt() xor 1).toByte()
        try {
            device.open(EncryptedRecordKind.VIDEO, nonce, flipped)
            fail("tamper should fail")
        } catch (_: Exception) {
            assertTrue(true)
        }

        val badSchedule = schedule.copy(
            keyHostToDevice = ByteArray(32) { 9 }
        )
        val wrong = TransportCrypto.SessionCryptoState(badSchedule, roleIsHost = false, kRoot = kRoot)
        try {
            wrong.open(EncryptedRecordKind.VIDEO, nonce, ct)
            fail("wrong key should fail")
        } catch (_: Exception) {
            assertTrue(true)
        }

        // Fresh device for replay after successful open on another instance.
        val device2 = TransportCrypto.SessionCryptoState(schedule, roleIsHost = false, kRoot = kRoot)
        device2.open(EncryptedRecordKind.VIDEO, nonce, ct)
        try {
            device2.open(EncryptedRecordKind.VIDEO, nonce, ct)
            fail("replay should fail")
        } catch (_: Exception) {
            assertTrue(true)
        }
        assertFalse(nonce.contentEquals(ByteArray(12)))
    }

    @Test
    fun cryptoOnAndKeyFramesMatch() {
        val v = load()
        val frames = v.getJSONObject("frames")
        val aead = v.getJSONObject("aead")
        assertArrayEquals(
            hex(frames.getString("CRYPTO_ON_HOST")),
            AuthFrames.encode(
                AuthFrames.Frame(
                    AuthFrames.Type.CRYPTO_ON,
                    hex(aead.getString("cryptoOnHostPayload"))
                )
            )
        )
        assertArrayEquals(
            hex(frames.getString("CRYPTO_ON_DEVICE")),
            AuthFrames.encode(
                AuthFrames.Frame(
                    AuthFrames.Type.CRYPTO_ON,
                    hex(aead.getString("cryptoOnDevicePayload"))
                )
            )
        )
    }
}
