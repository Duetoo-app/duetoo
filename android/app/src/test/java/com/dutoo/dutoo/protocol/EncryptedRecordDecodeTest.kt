package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class EncryptedRecordDecodeTest {
    @Test
    fun needMoreWhenTooShort() {
        assertEquals(EncryptedRecord.Decode.NeedMore, EncryptedRecord.decode(ByteArray(3)))
        assertEquals(
            EncryptedRecord.Decode.NeedMore,
            EncryptedRecord.decode(
                byteArrayOf(0x56, 0x49, 0x44, 0x46, 0x00, 0x00)
            )
        )
    }

    @Test
    fun rejectUnknownMagicAndBadSizes() {
        assertEquals(
            EncryptedRecord.Decode.Reject,
            EncryptedRecord.decode(byteArrayOf(0x00, 0x00, 0x00, 0x01))
        )
        val vidHdr = ByteArray(8)
        vidHdr[0] = 0x56
        vidHdr[1] = 0x49
        vidHdr[2] = 0x44
        vidHdr[3] = 0x46
        // size = 1 (under OVERHEAD)
        vidHdr[7] = 1
        assertEquals(EncryptedRecord.Decode.Reject, EncryptedRecord.decode(vidHdr))
    }

    @Test
    fun videoAndTouchRoundTrip() {
        val nonce = ByteArray(TransportCrypto.NONCE_SIZE) { 1 }
        val ct = ByteArray(TransportCrypto.TAG_SIZE + 4) { 2 }
        val video = EncryptedRecord.encodeVideo(nonce, ct)
        val v = EncryptedRecord.decode(video) as EncryptedRecord.Decode.Video
        assertEquals(video.size, v.consumed)
        assertTrue(v.nonce.contentEquals(nonce))
        assertTrue(v.ciphertextAndTag.contentEquals(ct))

        val touch = EncryptedRecord.encodeTouch(nonce, ct)
        val t = EncryptedRecord.decode(touch) as EncryptedRecord.Decode.Touch
        assertEquals(touch.size, t.consumed)
        assertTrue(t.nonce.contentEquals(nonce))
        assertTrue(t.ciphertextAndTag.contentEquals(ct))
    }

    @Test
    fun sealedDautPayloadRoundTrip() {
        val nonce = ByteArray(TransportCrypto.NONCE_SIZE) { 3 }
        val ct = ByteArray(TransportCrypto.TAG_SIZE) { 4 }
        val sealed = EncryptedRecord.encodeSealedDautPayload(nonce, ct)
        val pair = EncryptedRecord.decodeSealedDautPayload(sealed)!!
        assertTrue(pair.first.contentEquals(nonce))
        assertTrue(pair.second.contentEquals(ct))
        assertNull(EncryptedRecord.decodeSealedDautPayload(ByteArray(4)))
    }

    @Test
    fun keyConfirmAndCryptoOnDecode() {
        val eph = ByteArray(TransportFrames.EPH_PUBLIC_SIZE) { 5 }
        val sig = ByteArray(TransportFrames.SIGNATURE_SIZE) { 6 }
        val encoded = TransportFrames.KeyConfirm(eph, sig).encode()
        val decoded = TransportFrames.KeyConfirm.decode(encoded)!!
        assertTrue(decoded.ephC.contentEquals(eph))
        assertTrue(decoded.deviceSig.contentEquals(sig))
        assertNull(TransportFrames.KeyConfirm.decode(ByteArray(10)))

        val crypto = TransportFrames.CryptoOn(
            TransportCrypto.SUITE_CHACHA,
            TransportCrypto.ROLE_HOST
        )
        val plain = crypto.plaintext()
        val round = TransportFrames.CryptoOn.decodePlaintext(plain)!!
        assertEquals(crypto.suiteId, round.suiteId)
        assertEquals(crypto.role, round.role)
        assertNull(TransportFrames.CryptoOn.decodePlaintext(ByteArray(1)))
    }
}
