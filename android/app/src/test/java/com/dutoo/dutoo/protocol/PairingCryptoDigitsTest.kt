package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PairingCryptoDigitsTest {
    @Test
    fun normalizeArabicIndicDigits() {
        // Arabic-Indic ٠١٢٣٤٥ → 012345
        assertEquals("012345", PairingCrypto.normalizeSasDigits("٠١٢٣٤٥"))
        assertTrue(PairingCrypto.sasMatches("٠١٢٣٤٥", 12_345))

        // Extended Arabic-Indic ۰۱۲۳۴۵
        assertEquals("012345", PairingCrypto.normalizeSasDigits("۰۱۲۳۴۵"))

        assertEquals("000042", PairingCrypto.normalizeSasDigits("٠٠٠ ٠٤٢"))
        assertTrue(PairingCrypto.sasMatches("٠٠٠ ٠٤٢", 42))

        assertNull(PairingCrypto.normalizeSasDigits("12ab45"))
        assertFalse(PairingCrypto.sasMatches("abcdef", 42))
        assertFalse(PairingCrypto.sasMatches("000043", 42))
        assertTrue(PairingCrypto.sasMatches("000 042", 42))
    }
}
