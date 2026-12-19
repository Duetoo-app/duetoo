package com.dutoo.dutoo

import com.dutoo.dutoo.protocol.QrPairingPayload
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class QrScanPolicyTest {

    @Test
    fun scanButtonHiddenWithoutCamera() {
        assertTrue(QrScanPolicy.shouldShowScanButton(hasCameraFeature = true))
        assertFalse(QrScanPolicy.shouldShowScanButton(hasCameraFeature = false))
    }

    @Test
    fun parseFailuresMapToNotDuetooCopy() {
        assertEquals(
            QrScanPolicy.NOT_DUETOO_PAIRING_CODE,
            QrScanPolicy.messageForParseFailure(QrPairingPayload.ParseError.NotDuetooPair)
        )
        assertEquals(
            QrScanPolicy.NOT_DUETOO_PAIRING_CODE,
            QrScanPolicy.messageForParseFailure(QrPairingPayload.ParseError.UnsupportedVersion)
        )
        assertEquals(
            QrScanPolicy.NOT_DUETOO_PAIRING_CODE,
            QrScanPolicy.messageForParseFailure(
                QrPairingPayload.ParseError.MissingOrInvalidField("t")
            )
        )
        assertEquals(
            QrScanPolicy.NOT_DUETOO_PAIRING_CODE,
            QrScanPolicy.messageForParseFailure(null)
        )
    }

    @Test
    fun confirmMessageNamesHostEndpoint() {
        val message = QrScanPolicy.confirmPairMessage(
            address = "192.168.1.10",
            port = 7100,
            hostIdHex = "aabbccddeeff0011"
        )
        assertTrue(message.contains("192.168.1.10:7100"))
        assertTrue(message.contains("aabbccdd"))
    }

    @Test
    fun hostEndpointLabelFormatsAddressAndPort() {
        assertEquals("10.0.0.5:7100", QrScanPolicy.hostEndpointLabel("10.0.0.5", 7100))
    }
}
