package com.dutoo.dutoo.protocol

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WakeProtocolTest {

    private fun makeSignedRequest(
        hostKp: Pair<ByteArray, ByteArray>,
        targetDeviceIdHex: String,
        timestampMs: Long,
        requestId: String = "req-100"
    ): WakeProtocol.WakeRequest {
        val fpHex = PairingCrypto.hostFingerprint(hostKp.second)
            .joinToString("") { "%02x".format(it) }
        val unsigned = WakeProtocol.WakeRequest(
            requestId = requestId,
            timestampMs = timestampMs,
            hostFp = fpHex,
            hostName = "Mostafa's Mac",
            hostOs = "macos",
            hostIp = "192.168.1.42",
            hostPort = 45888,
            replyPort = 51234,
            targetDeviceId = targetDeviceIdHex,
            requestedMode = "companion",
            sigB64 = ""
        )
        val sig = PairingCrypto.sign(hostKp.first, WakeProtocol.canonicalMessage(unsigned))
        return unsigned.copy(sigB64 = WakeProtocol.encodeBase64Url(sig))
    }

    @Test
    fun verifiedSignatureSucceedsAndReplayIsRejected() {
        val kp = PairingCrypto.generateEphemeral()
        val deviceIdHex = "1122334455667788"
        val nowMs = 1_800_000_000_000L
        val savedHost = SavedHost(
            hostId = byteArrayOf(1, 2, 3, 4),
            hostPub = kp.second,
            hostName = "Mostafa's Mac"
        )
        val req = makeSignedRequest(kp, deviceIdHex, nowMs)
        val cache = WakeProtocol.ReplayCache()

        val first = WakeProtocol.verifyRequest(req, deviceIdHex, listOf(savedHost), nowMs + 2_000L, cache)
        assertTrue(first is WakeProtocol.VerificationResult.Verified)

        // Same requestId replayed must be rejected
        val replay = WakeProtocol.verifyRequest(req, deviceIdHex, listOf(savedHost), nowMs + 3_000L, cache)
        assertEquals(WakeProtocol.VerificationResult.IgnoredExpiredOrReplay, replay)
    }

    @Test
    fun wrongDeviceAndClockSkewAreIgnored() {
        val kp = PairingCrypto.generateEphemeral()
        val nowMs = 1_800_000_000_000L
        val savedHost = SavedHost(byteArrayOf(1, 2), kp.second, "Mac")
        val req = makeSignedRequest(kp, "aabbccdd", nowMs)

        assertEquals(
            WakeProtocol.VerificationResult.IgnoredWrongDevice,
            WakeProtocol.verifyRequest(req, "11223344", listOf(savedHost), nowMs)
        )
        assertEquals(
            WakeProtocol.VerificationResult.IgnoredExpiredOrReplay,
            WakeProtocol.verifyRequest(req, "aabbccdd", listOf(savedHost), nowMs + 65_000L)
        )
    }

    @Test
    fun unknownHostReturnsNotPairedAndTamperedReturnsInvalidSignature() {
        val kp = PairingCrypto.generateEphemeral()
        val nowMs = 1_800_000_000_000L
        val req = makeSignedRequest(kp, "aabbccdd", nowMs)

        assertEquals(
            WakeProtocol.VerificationResult.NotPaired,
            WakeProtocol.verifyRequest(req, "aabbccdd", emptyList(), nowMs)
        )

        val savedHost = SavedHost(byteArrayOf(1, 2), kp.second, "Mac")
        val tampered = req.copy(hostPort = 49999)
        assertEquals(
            WakeProtocol.VerificationResult.InvalidSignature,
            WakeProtocol.verifyRequest(tampered, "aabbccdd", listOf(savedHost), nowMs)
        )
    }

    @Test
    fun replyPacketsEncodeExpectedJson() {
        val ack = JSONObject(String(WakeProtocol.encodeAck("r1", "AABB", true)))
        assertEquals("wake_ack", ack.getString("type"))
        assertEquals(true, ack.getBoolean("auto_approved"))

        val nack = JSONObject(String(WakeProtocol.encodeNack("r1", "not_paired")))
        assertEquals("wake_nack", nack.getString("type"))
        assertEquals("not_paired", nack.getString("reason"))

        val dec = JSONObject(String(WakeProtocol.encodeDecision("r1", "forgotten")))
        assertEquals("wake_decision", dec.getString("type"))
        assertEquals("forgotten", dec.getString("decision"))

        val rawJson = """{"v":1,"type":"wake_request","request_id":"r1","timestamp_ms":100,""" +
            """"host_fp":"abcd","host_name":"WinPC","host_os":"windows","host_ip":"10.0.0.5",""" +
            """"host_port":45888,"reply_port":51000,"target_device_id":"1122",""" +
            """"requested_mode":"companion","sig_b64":"AAAA"}"""
        val parsed = WakeProtocol.parseRequest(rawJson)
        assertNotNull(parsed)
        assertEquals("windows", parsed?.hostOs)
    }
}
