package com.dutoo.dutoo.protocol

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class QrPairingPayloadTest {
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
    fun parseIpv4AndIpv6FromFixture() {
        val fixture = load()
        val uri = fixture.getJSONObject("uri")
        val expected = fixture.getJSONObject("parse").getJSONObject("ipv4")

        val ipv4 = QrPairingPayload.parse(uri.getString("ipv4")).getOrThrow()
        assertEquals(expected.getInt("version"), ipv4.version)
        assertEquals(expected.getString("address"), ipv4.address)
        assertEquals(expected.getInt("port"), ipv4.port)
        assertArrayEqualsHex(expected.getString("hostId"), ipv4.hostId)
        assertArrayEqualsHex(expected.getString("fp"), ipv4.fingerprint)
        assertArrayEqualsHex(expected.getString("qid"), ipv4.qid)
        assertArrayEqualsHex(expected.getString("token"), ipv4.token)
        assertEquals(expected.getInt("ttlSec"), ipv4.ttlSec)

        val ipv6 = QrPairingPayload.parse(uri.getString("ipv6")).getOrThrow()
        assertEquals("2001:db8::1", ipv6.address)
    }

    @Test
    fun parseErrorCasesFromFixture() {
        val errors = load().getJSONObject("errors")
        val wrongVersion =
            QrPairingPayload.parse(errors.getString("wrongVersion")).exceptionOrNull()
        assertTrue(wrongVersion is QrPairingPayload.ParseError.UnsupportedVersion)
        val missing = QrPairingPayload.parse(errors.getString("missingToken")).exceptionOrNull()
        assertTrue(missing is QrPairingPayload.ParseError.MissingOrInvalidField)
        val notPair =
            QrPairingPayload.parse(errors.getString("notPairScheme")).exceptionOrNull()
        assertTrue(notPair is QrPairingPayload.ParseError.NotDuetooPair)
    }

    @Test
    fun parseAcceptsDuetooPairHostWithoutDirectQueryPrefix() {
        val fixture = load()
        val ipv4 = fixture.getJSONObject("uri").getString("ipv4")
        val withHost = ipv4.replace("duetoo://pair?", "duetoo://pair/extra?")
        assertEquals(
            fixture.getJSONObject("parse").getJSONObject("ipv4").getString("address"),
            QrPairingPayload.parse(withHost).getOrThrow().address
        )
    }

    @Test
    fun parseRejectsMissingQueryAndInvalidFields() {
        val noQuery = QrPairingPayload.parse("duetoo://pair").exceptionOrNull()
        assertTrue(noQuery is QrPairingPayload.ParseError.MissingOrInvalidField)
        val fixture = load()
        val base = fixture.getJSONObject("uri").getString("ipv4")
        val badPort = QrPairingPayload.parse(base.replace("p=7100", "p=0")).exceptionOrNull()
        assertTrue(badPort is QrPairingPayload.ParseError.MissingOrInvalidField)
        val badId = QrPairingPayload.parse(base.replace("id=1112", "id=aa")).exceptionOrNull()
        assertTrue(badId is QrPairingPayload.ParseError.MissingOrInvalidField)
        val badToken = QrPairingPayload.parse(base.replace("t=ASNF", "t=***")).exceptionOrNull()
        assertTrue(badToken is QrPairingPayload.ParseError.MissingOrInvalidField)
    }

    @Test
    fun payloadEqualityHashCodeAndHexHelpers() {
        val fixture = load()
        val uri = fixture.getJSONObject("uri").getString("ipv4")
        val first = QrPairingPayload.parse(uri).getOrThrow()
        val second = QrPairingPayload.parse(uri).getOrThrow()
        assertEquals(first, second)
        assertEquals(first.hashCode(), second.hashCode())
        assertNotEquals(first, first.copy(port = first.port + 1))
        assertNull("nothex".decodeHex())
        assertNull("a".decodeHex())
        val built = QrPairingPayload.buildUri(
            QrPairingUriParams(
                address = "2001:db8::1",
                hostId = first.hostId,
                fingerprint = first.fingerprint,
                qid = first.qid,
                token = first.token
            )
        )
        assertTrue(built.contains("a=[2001:db8::1]"))
    }

    @Test
    fun buildUriRoundTrip() {
        val fixture = load()
        val keys = fixture.getJSONObject("keys")
        val qr = fixture.getJSONObject("qr")
        val derived = fixture.getJSONObject("derived")
        val built = QrPairingPayload.buildUri(
            QrPairingUriParams(
                address = "192.168.1.5",
                port = 7100,
                hostId = hex(keys.getString("hostId")),
                fingerprint = hex(derived.getString("fp")),
                qid = hex(qr.getString("qid")),
                token = hex(qr.getString("qrToken")),
                ttlSec = 90
            )
        )
        assertEquals(fixture.getJSONObject("uri").getString("ipv4"), built)
    }

    private fun assertArrayEqualsHex(expectedHex: String, actual: ByteArray) {
        assertEquals(expectedHex, actual.joinToString("") { "%02x".format(it) })
    }
}
