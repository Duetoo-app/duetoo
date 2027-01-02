@file:Suppress("ComplexCondition", "ReturnCount")

package com.dutoo.dutoo.protocol

import org.json.JSONObject
import java.util.Base64
import kotlin.math.abs

/**
 * Spec 060 — Platform-agnostic Desktop-Initiated Reconnect & Mobile Wake Protocol (`duetoo-wake/v1`).
 * Pure JVM Kotlin (no Android framework deps) so it is 100% unit-testable.
 */
object WakeProtocol {
    const val VERSION = 1
    const val DEFAULT_UDP_PORT = 45889
    const val MAX_CLOCK_SKEW_MS = 60_000L

    data class WakeRequest(
        val requestId: String,
        val timestampMs: Long,
        val hostFp: String,
        val hostName: String,
        val hostOs: String,
        val hostIp: String,
        val hostPort: Int,
        val replyPort: Int,
        val targetDeviceId: String,
        val requestedMode: String,
        val sigB64: String
    )

    sealed class VerificationResult {
        data class Verified(val savedHost: SavedHost) : VerificationResult()
        object IgnoredWrongDevice : VerificationResult()
        object IgnoredExpiredOrReplay : VerificationResult()
        object NotPaired : VerificationResult()
        object InvalidSignature : VerificationResult()
    }

    class ReplayCache(private val maxEntries: Int = 64) {
        private val seen = LinkedHashSet<String>()

        @Synchronized
        fun markAndCheckDuplicate(requestId: String): Boolean {
            if (seen.contains(requestId)) return true
            if (seen.size >= maxEntries) {
                val first = seen.iterator().next()
                seen.remove(first)
            }
            seen.add(requestId)
            return false
        }
    }

    fun canonicalMessage(req: WakeRequest): ByteArray {
        val canonical = listOf(
            "duetoo-wake-v1",
            req.requestId,
            req.timestampMs.toString(),
            req.hostFp.lowercase(),
            req.targetDeviceId.lowercase(),
            req.hostIp.trim(),
            req.hostPort.toString(),
            req.replyPort.toString(),
            req.requestedMode
        ).joinToString("\n")
        return canonical.toByteArray(Charsets.UTF_8)
    }

    fun parseRequest(jsonText: String): WakeRequest? {
        return try {
            val obj = JSONObject(jsonText)
            if (obj.optInt("v", 0) != VERSION) return null
            if (obj.optString("type") != "wake_request") return null
            val requestId = obj.optString("request_id").trim()
            val hostFp = obj.optString("host_fp").trim().lowercase()
            val targetDeviceId = obj.optString("target_device_id").trim().lowercase()
            val sigB64 = obj.optString("sig_b64").trim()
            val hostPort = obj.optInt("host_port", 0)
            val replyPort = obj.optInt("reply_port", 0)
            if (requestId.isEmpty() || hostFp.isEmpty() || targetDeviceId.isEmpty() ||
                sigB64.isEmpty() || hostPort <= 0 || replyPort <= 0
            ) {
                return null
            }
            WakeRequest(
                requestId = requestId,
                timestampMs = obj.optLong("timestamp_ms", 0L),
                hostFp = hostFp,
                hostName = obj.optString("host_name", "Desktop"),
                hostOs = obj.optString("host_os", "macos"),
                hostIp = obj.optString("host_ip", ""),
                hostPort = hostPort,
                replyPort = replyPort,
                targetDeviceId = targetDeviceId,
                requestedMode = obj.optString("requested_mode", "companion"),
                sigB64 = sigB64
            )
        } catch (_: Exception) {
            null
        }
    }

    fun verifyRequest(
        req: WakeRequest,
        localDeviceIdHex: String,
        savedHosts: List<SavedHost>,
        nowMs: Long = System.currentTimeMillis(),
        replayCache: ReplayCache? = null
    ): VerificationResult {
        if (!req.targetDeviceId.equals(localDeviceIdHex, ignoreCase = true)) {
            return VerificationResult.IgnoredWrongDevice
        }
        if (abs(nowMs - req.timestampMs) > MAX_CLOCK_SKEW_MS) {
            return VerificationResult.IgnoredExpiredOrReplay
        }

        val matchedHost = savedHosts.firstOrNull { host ->
            val fpHex = PairingCrypto.hostFingerprint(host.hostPub)
                .joinToString("") { "%02x".format(it) }
            fpHex.equals(req.hostFp, ignoreCase = true)
        } ?: return VerificationResult.NotPaired

        val sigBytes = decodeBase64Url(req.sigB64)
            ?: return VerificationResult.InvalidSignature

        val ok = PairingCrypto.verify(
            publicUncompressed = matchedHost.hostPub,
            message = canonicalMessage(req),
            rawSig = sigBytes
        )
        if (!ok) return VerificationResult.InvalidSignature

        // Spec 062: Only mark replay cache AFTER signature verification succeeds
        // so unauthenticated spoofed packets cannot poison valid request IDs.
        if (replayCache != null && replayCache.markAndCheckDuplicate(req.requestId)) {
            return VerificationResult.IgnoredExpiredOrReplay
        }
        return VerificationResult.Verified(matchedHost)
    }

    fun encodeAck(requestId: String, deviceIdHex: String, autoApproved: Boolean): ByteArray =
        JSONObject()
            .put("v", VERSION)
            .put("type", "wake_ack")
            .put("request_id", requestId)
            .put("device_id", deviceIdHex.lowercase())
            .put("auto_approved", autoApproved)
            .toString()
            .toByteArray(Charsets.UTF_8)

    fun encodeNack(requestId: String, reason: String): ByteArray =
        JSONObject()
            .put("v", VERSION)
            .put("type", "wake_nack")
            .put("request_id", requestId)
            .put("reason", reason)
            .toString()
            .toByteArray(Charsets.UTF_8)

    fun encodeDecision(requestId: String, decision: String): ByteArray =
        JSONObject()
            .put("v", VERSION)
            .put("type", "wake_decision")
            .put("request_id", requestId)
            .put("decision", decision)
            .toString()
            .toByteArray(Charsets.UTF_8)

    fun decodeBase64Url(input: String): ByteArray? =
        try {
            Base64.getUrlDecoder().decode(input)
        } catch (_: Exception) {
            null
        }

    fun encodeBase64Url(bytes: ByteArray): String =
        Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
}
