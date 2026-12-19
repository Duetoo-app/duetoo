package com.dutoo.dutoo.protocol

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FileTransferMessagesTest {
    @Test
    fun errorCodesMatchFixture() {
        val codes = FileTransferVectors.codes
        assertEquals(FileTransferErrorCode.ok, codes.ftInt("ok"))
        assertEquals(FileTransferErrorCode.declinedByUser, codes.ftInt("declined_by_user"))
        assertEquals(FileTransferErrorCode.fileTooLarge, codes.ftInt("file_too_large"))
        assertEquals(FileTransferErrorCode.noSpace, codes.ftInt("no_space"))
        assertEquals(FileTransferErrorCode.busy, codes.ftInt("busy"))
        assertEquals(FileTransferErrorCode.rateLimited, codes.ftInt("rate_limited"))
        assertEquals(FileTransferErrorCode.hashMismatch, codes.ftInt("hash_mismatch"))
        assertEquals(FileTransferErrorCode.ioError, codes.ftInt("io_error"))
        assertEquals(FileTransferErrorCode.sourceUnavailable, codes.ftInt("source_unavailable"))
        assertEquals(FileTransferErrorCode.sizeMismatch, codes.ftInt("size_mismatch"))
        assertEquals(FileTransferErrorCode.batchViolation, codes.ftInt("batch_violation"))
        assertEquals(FileTransferErrorCode.resumeRejected, codes.ftInt("resume_rejected"))
        assertEquals(FileTransferErrorCode.filesDisabled, codes.ftInt("files_disabled"))
    }

    @Test
    fun offerRoundTripMatchesFixture() {
        val row = FileTransferVectors.messages.getJSONObject("offer")
        val body = row.ftHex("bodyHex")
        val offer = FileOffer.decode(body)
        assertNotNull(offer)
        assertArrayEquals(body, offer!!.encode())
        assertEquals(0, offer.batchIndex)
        assertEquals(1, offer.batchCount)
        assertEquals(4_200_000L, offer.fileSize)
        assertEquals(1, offer.hashAlgo)
        assertEquals("report.pdf", offer.name)
        assertEquals("application/pdf", offer.mime)
        assertFalse(offer.resumeOfEarlierAttempt)
    }

    @Test
    fun offerBounds() {
        val base = FileOffer(
            transferId = ByteArray(16) { 1 },
            batchId = ByteArray(8) { 2 },
            batchIndex = 0,
            batchCount = 1,
            batchTotalSize = 10,
            fileSize = 10,
            modifiedMillis = 0,
            hashAlgo = 1,
            flags = 0,
            name = "a",
            mime = ""
        )
        assertNotNull(FileOffer.decode(base.encode()))

        var bad = base.copy(name = "")
        assertNull(FileOffer.decode(bad.encode()))

        bad = base.copy(name = "a".repeat(256))
        assertNull(FileOffer.decode(bad.encode()))

        bad = base.copy(mime = "m".repeat(128))
        assertNull(FileOffer.decode(bad.encode()))

        bad = base.copy(batchCount = 0)
        assertNull(FileOffer.decode(bad.encode()))

        bad = base.copy(batchCount = 101)
        assertNull(FileOffer.decode(bad.encode()))

        bad = base.copy(batchIndex = 1, batchCount = 1)
        assertNull(FileOffer.decode(bad.encode()))

        bad = base.copy(hashAlgo = 2)
        assertNull(FileOffer.decode(bad.encode()))

        var truncated = base.encode()
        assertNull(FileOffer.decode(truncated.copyOf(truncated.size - 1)))

        val trailing = base.encode() + byteArrayOf(0)
        assertNull(FileOffer.decode(trailing))
    }

    @Test
    fun acceptWithAndWithoutPrefixHash() {
        val acceptRow = FileTransferVectors.messages.getJSONObject("accept")
        val accept = FileAccept.decode(acceptRow.ftHex("bodyHex"))
        assertEquals(0L, accept?.resumeOffset)
        assertNull(accept?.prefixHash)

        val resumeRow = FileTransferVectors.messages.getJSONObject("acceptResume")
        val resume = FileAccept.decode(resumeRow.ftHex("bodyHex"))
        assertEquals(resumeRow.getLong("resumeOffset"), resume?.resumeOffset)
        assertArrayEquals(resumeRow.ftHex("prefixHashHex"), resume?.prefixHash)
        assertArrayEquals(resumeRow.ftHex("bodyHex"), resume?.encode())

        val id = ByteArray(16) { 9 }
        assertNull(FileAccept(id, 1, null).encode())
        assertNull(FileAccept(id, 0, ByteArray(32) { 1 }).encode())
    }

    @Test
    fun dataBounds() {
        assertNull(FileTransferCodec.encodeData(ByteArray(0)))
        assertNotNull(FileTransferCodec.encodeData(byteArrayOf(1)))
        assertNotNull(FileTransferCodec.encodeData(ByteArray(32_768) { 1 }))
        assertNull(FileTransferCodec.encodeData(ByteArray(32_769) { 1 }))
    }

    @Test
    fun finishAndResultRoundTrip() {
        val finishRow = FileTransferVectors.messages.getJSONObject("finish")
        val finish = FileFinish.decode(finishRow.ftHex("bodyHex"))
        assertEquals(finishRow.getLong("totalSize"), finish?.totalSize)
        assertArrayEquals(finishRow.ftHex("sha256Hex"), finish?.sha256)
        assertArrayEquals(finishRow.ftHex("bodyHex"), finish?.encode())

        val emptyRow = FileTransferVectors.messages.getJSONObject("finishEmpty")
        assertArrayEquals(
            emptyRow.ftHex("sha256Hex"),
            FileFinish.decode(emptyRow.ftHex("bodyHex"))?.sha256
        )

        val ok = FileResult.decode(FileTransferVectors.messages.getJSONObject("resultOk").ftHex("bodyHex"))
        assertEquals(0, ok?.code)

        val mismatch = FileResult.decode(
            FileTransferVectors.messages.getJSONObject("resultHashMismatch").ftHex("bodyHex")
        )
        assertEquals(FileTransferErrorCode.hashMismatch, mismatch?.code)
    }

    @Test
    fun declineAndStart() {
        val decline = FileDecline.decode(FileTransferVectors.messages.getJSONObject("decline").ftHex("bodyHex"))
        assertEquals(FileTransferErrorCode.declinedByUser, decline?.code)

        val start = FileStart.decode(FileTransferVectors.messages.getJSONObject("start").ftHex("bodyHex"))
        assertEquals(0L, start?.offset)

        val resumeRow = FileTransferVectors.messages.getJSONObject("startResume")
        val resume = FileStart.decode(resumeRow.ftHex("bodyHex"))
        assertEquals(resumeRow.getLong("offset"), resume?.offset)
    }

    @Test
    fun invalidUtf8NameRejected() {
        val body = FileTransferVectors.messages.getJSONObject("offer").ftHex("bodyHex").copyOf()
        body[56] = 0xFF.toByte()
        assertNull(FileOffer.decode(body))
    }
}

class FileTransferParamsTest {
    @Test
    fun tlvRoundTrip() {
        val params = FileTransferVectors.params
        val decoded = FileTransferParams.decode(params.ftHex("defaultsHex"))
        assertEquals(params.getLong("maxFileSize"), decoded.maxFileSize)
        assertEquals(params.ftInt("maxConcurrentIncoming"), decoded.maxConcurrentIncoming)
        assertEquals(params.ftInt("featureFlags"), decoded.featureFlags)
        assertTrue(decoded.resumeSupported)
        assertEquals(16, decoded.encode().size)
        assertArrayEquals(params.ftHex("defaultsHex"), decoded.encode())
    }

    @Test
    fun unknownTagSkippedAndMissingDefaults() {
        val empty = FileTransferParams.decode(ByteArray(0))
        assertEquals(FileTransferParams.defaults, empty)

        val withUnknown = FileTransferParams.decode(
            FileTransferVectors.params.ftHex("unknownTagSkippedHex")
        )
        assertEquals(FileTransferParams.defaults, withUnknown)

        val oversize = FileTransferParams.decode(FileTransferVectors.params.ftHex("oversizeHex"))
        assertEquals(FileTransferParams.defaults.maxFileSize, oversize.maxFileSize)
    }

    @Test
    fun duplicateTagKeepsFirst() {
        val data = byteArrayOf(0x02, 1, 3, 0x02, 1, 9)
        val params = FileTransferParams.decode(data)
        assertEquals(3, params.maxConcurrentIncoming)
    }
}
