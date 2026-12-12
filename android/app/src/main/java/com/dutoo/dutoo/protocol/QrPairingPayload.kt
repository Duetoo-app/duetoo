package com.dutoo.dutoo.protocol

import java.util.Base64

/** Parsed `duetoo://pair?…` URI (Spec 012 Rev 2 FR-086). */
data class QrPairingPayload(
    val version: Int,
    val address: String,
    val port: Int,
    val hostId: ByteArray,
    val fingerprint: ByteArray,
    val qid: ByteArray,
    val token: ByteArray,
    val ttlSec: Int
) {
    sealed class ParseError : Exception() {
        object NotDuetooPair : ParseError()
        object UnsupportedVersion : ParseError()
        data class MissingOrInvalidField(val field: String) : ParseError()
    }

    companion object {
        fun buildUri(
            address: String,
            port: Int = 7100,
            hostId: ByteArray,
            fingerprint: ByteArray,
            qid: ByteArray,
            token: ByteArray,
            ttlSec: Int = 90
        ): String {
            val a = if (address.contains(":") && !address.startsWith("[")) {
                "[$address]"
            } else {
                address
            }
            val t = base64Url(token)
            return "duetoo://pair?v=2&a=$a&p=$port" +
                "&id=${hostId.toHex()}&fp=${fingerprint.toHex()}" +
                "&qid=${qid.toHex()}&t=$t&e=$ttlSec"
        }

        fun parse(uri: String): Result<QrPairingPayload> {
            if (uri.startsWith("duetoo://pair?")) {
                return parseQuery(uri)
            }
            val schemeOk = uri.startsWith("duetoo://")
            if (!schemeOk) {
                return Result.failure(ParseError.NotDuetooPair)
            }
            val afterScheme = uri.removePrefix("duetoo://")
            val host = afterScheme.substringBefore('?').substringBefore('/')
            if (host != "pair" && !afterScheme.startsWith("pair?")) {
                return Result.failure(ParseError.NotDuetooPair)
            }
            return parseQuery(uri)
        }

        private fun parseQuery(uri: String): Result<QrPairingPayload> {
            val qIndex = uri.indexOf('?')
            if (qIndex < 0) {
                return Result.failure(ParseError.MissingOrInvalidField("query"))
            }
            val query = uri.substring(qIndex + 1)
            val map = mutableMapOf<String, String>()
            for (part in query.split('&')) {
                val kv = part.split('=', limit = 2)
                if (kv.size == 2) {
                    map[kv[0]] = kv[1]
                }
            }
            val vStr = map["v"] ?: return Result.failure(ParseError.MissingOrInvalidField("v"))
            val version = vStr.toIntOrNull()
                ?: return Result.failure(ParseError.MissingOrInvalidField("v"))
            if (version != 2) {
                return Result.failure(ParseError.UnsupportedVersion)
            }
            val address = map["a"]?.takeIf { it.isNotEmpty() }
                ?: return Result.failure(ParseError.MissingOrInvalidField("a"))
            val pStr = map["p"] ?: return Result.failure(ParseError.MissingOrInvalidField("p"))
            val port = pStr.toIntOrNull()
                ?: return Result.failure(ParseError.MissingOrInvalidField("p"))
            if (port <= 0 || port >= 65536) {
                return Result.failure(ParseError.MissingOrInvalidField("p"))
            }
            val hostId = map["id"]?.decodeHex()
                ?: return Result.failure(ParseError.MissingOrInvalidField("id"))
            if (hostId.size != 16) {
                return Result.failure(ParseError.MissingOrInvalidField("id"))
            }
            val fp = map["fp"]?.decodeHex()
                ?: return Result.failure(ParseError.MissingOrInvalidField("fp"))
            if (fp.size != 16) {
                return Result.failure(ParseError.MissingOrInvalidField("fp"))
            }
            val qid = map["qid"]?.decodeHex()
                ?: return Result.failure(ParseError.MissingOrInvalidField("qid"))
            if (qid.size != 8) {
                return Result.failure(ParseError.MissingOrInvalidField("qid"))
            }
            val tB64 = map["t"] ?: return Result.failure(ParseError.MissingOrInvalidField("t"))
            val token = decodeBase64Url(tB64)
                ?: return Result.failure(ParseError.MissingOrInvalidField("t"))
            if (token.size != 16) {
                return Result.failure(ParseError.MissingOrInvalidField("t"))
            }
            val ttlSec = map["e"]?.toIntOrNull() ?: 90
            val cleanedAddress = if (address.startsWith("[") && address.endsWith("]")) {
                address.substring(1, address.length - 1)
            } else {
                address
            }
            return Result.success(
                QrPairingPayload(
                    version = version,
                    address = cleanedAddress,
                    port = port,
                    hostId = hostId,
                    fingerprint = fp,
                    qid = qid,
                    token = token,
                    ttlSec = ttlSec
                )
            )
        }

        private fun base64Url(data: ByteArray): String =
            Base64.getUrlEncoder().withoutPadding().encodeToString(data)

        private fun decodeBase64Url(value: String): ByteArray? {
            return try {
                val pad = (4 - value.length % 4) % 4
                val padded = value + "=".repeat(pad)
                Base64.getUrlDecoder().decode(padded)
            } catch (_: IllegalArgumentException) {
                null
            }
        }
    }

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is QrPairingPayload) return false
        return version == other.version &&
            address == other.address &&
            port == other.port &&
            hostId.contentEquals(other.hostId) &&
            fingerprint.contentEquals(other.fingerprint) &&
            qid.contentEquals(other.qid) &&
            token.contentEquals(other.token) &&
            ttlSec == other.ttlSec
    }

    override fun hashCode(): Int {
        var result = version
        result = 31 * result + address.hashCode()
        result = 31 * result + port
        result = 31 * result + hostId.contentHashCode()
        result = 31 * result + fingerprint.contentHashCode()
        result = 31 * result + qid.contentHashCode()
        result = 31 * result + token.contentHashCode()
        result = 31 * result + ttlSec
        return result
    }
}

internal fun ByteArray.toHex(): String = joinToString("") { "%02x".format(it) }

internal fun String.decodeHex(): ByteArray? {
    val cleaned = trim()
    if (cleaned.isEmpty() || cleaned.length % 2 != 0) return null
    return try {
        ByteArray(cleaned.length / 2) { i ->
            cleaned.substring(i * 2, i * 2 + 2).toInt(16).toByte()
        }
    } catch (_: NumberFormatException) {
        null
    }
}