package com.dutoo.dutoo.protocol

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer

class ControlRecordTest {
    private fun state(isHost: Boolean) = TransportCrypto.SessionCryptoState(
        ControlVectors.schedule(),
        isHost,
        ByteArray(32) to ByteArray(32)
    )

    private val otherKinds = listOf(
        EncryptedRecordKind.VIDEO,
        EncryptedRecordKind.TOUCH,
        EncryptedRecordKind.CONTROL
    )

    private fun nonceAt(bytes: ByteArray, offset: Int) = bytes.copyOfRange(offset, offset + 12)

    private fun record(length: Int, payload: Int): ByteArray =
        "CTRL".toByteArray() + ByteBuffer.allocate(4).putInt(length).array() + ByteArray(payload)

    @Test
    fun encodeDecodeRoundTrip() {
        val nonce = ByteArray(12)
        val ct = ByteArray(26) { 7 }
        val wire = ControlRecord.encode(nonce, ct)
        assertArrayEquals("CTRL".toByteArray(), wire.copyOfRange(0, 4))
        val decoded = ControlRecord.decode(wire) as ControlRecord.Decode.Record
        assertArrayEquals(nonce, decoded.nonce)
        assertArrayEquals(ct, decoded.ciphertextAndTag)
        assertEquals(wire.size, decoded.consumed)
    }

    @Test
    fun partialRecordsNeedMore() {
        assertEquals(ControlRecord.Decode.NeedMore, ControlRecord.decode(ByteArray(0)))
        assertEquals(ControlRecord.Decode.NeedMore, ControlRecord.decode("CTR".toByteArray()))
        assertEquals(ControlRecord.Decode.NeedMore, ControlRecord.decode("CTRL".toByteArray()))
        val wire = ControlRecord.encode(ByteArray(12), ByteArray(40))
        assertEquals(
            ControlRecord.Decode.NeedMore,
            ControlRecord.decode(wire.copyOfRange(0, wire.size - 1))
        )
    }

    @Test
    fun lengthBoundaries() {
        assertEquals(ControlRecord.Decode.Reject, ControlRecord.decode(record(37, 37)))
        assertTrue(ControlRecord.decode(record(38, 38)) is ControlRecord.Decode.Record)
        assertTrue(ControlRecord.decode(record(65_564, 65_564)) is ControlRecord.Decode.Record)
        assertEquals(ControlRecord.Decode.Reject, ControlRecord.decode(record(65_565, 0)))
        assertEquals(ControlRecord.Decode.Reject, ControlRecord.decode(record(-1, 0)))
    }

    @Test
    fun oversizeLengthRejectsBeforeBufferingTheBody() {
        assertEquals(
            ControlRecord.Decode.Reject,
            ControlRecord.decode("CTRL".toByteArray() + byteArrayOf(0x00, 0x10, 0x00, 0x00))
        )
    }

    @Test
    fun otherMagicIsRejected() {
        assertEquals(
            ControlRecord.Decode.Reject,
            ControlRecord.decode("VIDF".toByteArray() + ByteArray(60))
        )
    }

    @Test
    fun hostToDeviceFixtureOpensInOrderOnDeviceState() {
        val device = state(false)
        for (row in ControlVectors.rows("hostToDevice")) {
            val name = row.getString("name")
            val wire = row.hex("wireHex")
            val plain = when (row.getString("kind")) {
                "VIDF" -> {
                    device.open(EncryptedRecordKind.VIDEO, nonceAt(wire, 8), wire.copyOfRange(20, wire.size))
                }
                "CTRL" -> {
                    val d = ControlRecord.decode(wire) as ControlRecord.Decode.Record
                    device.open(EncryptedRecordKind.CTRL, d.nonce, d.ciphertextAndTag)
                }
                else -> {
                    val frame = (AuthFrames.decode(wire) as AuthFrames.Decode.Ok).frame
                    device.open(
                        EncryptedRecordKind.CONTROL,
                        nonceAt(frame.payload, 0),
                        frame.payload.copyOfRange(12, frame.payload.size),
                        frame.type
                    )
                }
            }
            assertArrayEquals(name, row.hex("plaintextHex"), plain)
        }
    }

    @Test
    fun sealingReproducesTheFixtureBytes() {
        val host = state(true)
        val rows = ControlVectors.rows("hostToDevice")
        host.seal(EncryptedRecordKind.VIDEO, rows[0].hex("plaintextHex"))
        val (nonce, ct) = host.seal(EncryptedRecordKind.CTRL, rows[1].hex("plaintextHex"))
        assertArrayEquals(rows[1].hex("wireHex"), ControlRecord.encode(nonce, ct))
    }

    @Test
    fun deviceToHostFixtureOpensOnHostState() {
        val host = state(true)
        for (row in ControlVectors.rows("deviceToHost")) {
            val wire = row.hex("wireHex")
            if (row.getString("kind") == "ETCH") {
                host.open(EncryptedRecordKind.TOUCH, nonceAt(wire, 6), wire.copyOfRange(18, wire.size))
            } else {
                val d = ControlRecord.decode(wire) as ControlRecord.Decode.Record
                val plain = host.open(EncryptedRecordKind.CTRL, d.nonce, d.ciphertextAndTag)
                assertArrayEquals(row.hex("plaintextHex"), plain)
            }
        }
    }

    @Test
    fun ctrlRecordDoesNotOpenAsAnyOtherKind() {
        for (other in otherKinds) {
            val (nonce, ct) = state(true).seal(EncryptedRecordKind.CTRL, byteArrayOf(1, 2, 3))
            assertThrows(Exception::class.java) { state(false).open(other, nonce, ct) }
        }
    }

    @Test
    fun otherKindsDoNotOpenAsCtrl() {
        for (kind in otherKinds) {
            val (nonce, ct) = state(true).seal(kind, byteArrayOf(1, 2, 3))
            assertThrows(Exception::class.java) {
                state(false).open(EncryptedRecordKind.CTRL, nonce, ct)
            }
        }
    }

    @Test
    fun ctrlRecordIsBoundToItsDirection() {
        val (nonce, ct) = state(true).seal(EncryptedRecordKind.CTRL, byteArrayOf(1))
        assertThrows(Exception::class.java) { state(true).open(EncryptedRecordKind.CTRL, nonce, ct) }
    }

    @Test
    fun ctrlAadIsTagPlusDirection() {
        assertArrayEquals(
            "CTRL".toByteArray() + byteArrayOf(0),
            TransportCrypto.aad(EncryptedRecordKind.CTRL, TransportDirection.HOST_TO_DEVICE)
        )
        assertArrayEquals(
            "CTRL".toByteArray() + byteArrayOf(1),
            TransportCrypto.aad(EncryptedRecordKind.CTRL, TransportDirection.DEVICE_TO_HOST)
        )
    }

    @Test
    fun counterIsSharedAcrossRecordKinds() {
        val sender = state(true)
        val receiver = state(false)
        val video = sender.seal(EncryptedRecordKind.VIDEO, byteArrayOf(1))
        val ctrl = sender.seal(EncryptedRecordKind.CTRL, byteArrayOf(2))
        val video2 = sender.seal(EncryptedRecordKind.VIDEO, byteArrayOf(3))
        assertThrows(Exception::class.java) {
            receiver.open(EncryptedRecordKind.CTRL, ctrl.first, ctrl.second)
        }
        receiver.open(EncryptedRecordKind.VIDEO, video.first, video.second)
        receiver.open(EncryptedRecordKind.CTRL, ctrl.first, ctrl.second)
        receiver.open(EncryptedRecordKind.VIDEO, video2.first, video2.second)
    }
}
