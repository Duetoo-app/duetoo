package com.dutoo.dutoo

import com.dutoo.dutoo.protocol.QrPairingPayload

/**
 * Pure helpers for QR scanner UX (visibility, parse-error copy, confirm copy).
 * Keeps Activity code thin and unit-testable (Spec 012 Rev 2 FR-091).
 */
object QrScanPolicy {
    const val NOT_DUETOO_PAIRING_CODE = "This QR code is not a Duetoo pairing code"

    fun shouldShowScanButton(hasCameraFeature: Boolean): Boolean = hasCameraFeature

    fun messageForParseFailure(error: Throwable?): String = when (error) {
        is QrPairingPayload.ParseError.NotDuetooPair,
        is QrPairingPayload.ParseError.UnsupportedVersion,
        is QrPairingPayload.ParseError.MissingOrInvalidField,
        null -> NOT_DUETOO_PAIRING_CODE
        else -> NOT_DUETOO_PAIRING_CODE
    }

    fun hostEndpointLabel(address: String, port: Int): String = "$address:$port"

    fun confirmPairMessage(address: String, port: Int, hostIdHex: String): String {
        val endpoint = hostEndpointLabel(address, port)
        val shortId = if (hostIdHex.length >= 8) hostIdHex.take(8) else hostIdHex
        return if (shortId.isNotEmpty()) {
            "Pair with $endpoint ($shortId…)?"
        } else {
            "Pair with $endpoint?"
        }
    }
}
