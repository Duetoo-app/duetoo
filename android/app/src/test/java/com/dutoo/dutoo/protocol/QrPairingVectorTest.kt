package com.dutoo.dutoo.protocol

import org.json.JSONObject
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Test
import java.io.File

class QrPairingVectorTest {
    private fun load(): JSONObject {
        var dir = File("").absoluteFile
        repeat(8) {
            val candidate = File(dir, "protocol/fixtures/pairing-v2-qr.json")
            if (candidate.exists()) return JSONObject(candidate.readText())
            dir = dir.parentFile ?: return@repeat
        }
        val alt = File("../../protocol/fixtures/pairing-v2-qr.json")
        require(alt.exists()) { "pairing-v2-qr.json not found" }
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
    fun qrKeyProofFpMatchFixture() {
        val fixture = load()
        val keys = fixture.getJSONObject("keys")
        val qr = fixture.getJSONObject("qr")
        val derived = fixture.getJSONObject("derived")

        val qrKey = PairingCrypto.qrKey(
            hex(qr.getString("qrToken")),
            hex(keys.getString("nonceC")),
            hex(keys.getString("nonceH"))
        )
        assertEquals(derived.getString("qrKey"), qrKey.toHex())

        val proof = PairingCrypto.qrProof(
            qrKey,
            hex(keys.getString("transcript")),
            hex(qr.getString("qid")),
            hex(keys.getString("deviceId"))
        )
        assertEquals(derived.getString("proof"), proof.toHex())

        val fp = PairingCrypto.hostFingerprint(hex(keys.getString("hostPub")))
        assertEquals(derived.getString("fp"), fp.toHex())
    }

    @Test
    fun qrProofFrameBytesMatchFixture() {
        val fixture = load()
        val frames = fixture.getJSONObject("frames")
        val payloads = fixture.getJSONObject("payloads")
        val qr = fixture.getJSONObject("qr")
        val derived = fixture.getJSONObject("derived")

        val payload = AuthFrames.QrProof(
            hex(qr.getString("qid")),
            hex(derived.getString("proof"))
        ).encode()
        assertEquals(payloads.getString("QR_PROOF"), payload.toHex())

        val frame = AuthFrames.encode(
            AuthFrames.Frame(AuthFrames.Type.QR_PROOF, payload)
        )
        assertEquals(frames.getString("QR_PROOF"), frame.toHex())
    }

    @Test
    fun qrProofDecodeRejectsWrongSize() {
        assertNotNull(AuthFrames.QrProof.decode(hex(load().getJSONObject("payloads").getString("QR_PROOF"))))
        org.junit.Assert.assertNull(AuthFrames.QrProof.decode(ByteArray(39)))
    }

    private fun ByteArray.toHex(): String = joinToString("") { "%02x".format(it) }
}