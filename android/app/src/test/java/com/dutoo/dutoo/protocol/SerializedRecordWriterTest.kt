package com.dutoo.dutoo.protocol

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.util.concurrent.CountDownLatch
import kotlin.concurrent.thread

class SerializedRecordWriterTest {
    private fun touchPlain(seed: Int) = ByteArray(13) { (seed + it).toByte() }

    @Test
    fun concurrentProducersKeepCountersStrictlyIncreasingOnTheWire() {
        val fixture = ReadyClientFixture()
        val out = ByteArrayOutputStream()
        val writer = SerializedRecordWriter { out }
        val producers = 8
        val perProducer = 250
        val start = CountDownLatch(1)
        val threads = (0 until producers).map { id ->
            thread {
                start.await()
                repeat(perProducer) {
                    writer.write { fixture.machine.sealTouchPacket(touchPlain(id)) }
                }
            }
        }
        start.countDown()
        threads.forEach { it.join() }

        var rest = out.toByteArray()
        var opened = 0
        while (rest.isNotEmpty()) {
            val decoded = EncryptedRecord.decode(rest) as EncryptedRecord.Decode.Touch
            fixture.host.open(
                EncryptedRecordKind.TOUCH,
                decoded.nonce,
                decoded.ciphertextAndTag
            )
            rest = rest.copyOfRange(decoded.consumed, rest.size)
            opened++
        }
        assertEquals(producers * perProducer, opened)
    }

    @Test
    fun writeReturnsFalseWithoutAStream() {
        var produced = false
        val writer = SerializedRecordWriter { null }

        val wrote = writer.write {
            produced = true
            byteArrayOf(1)
        }

        assertFalse(wrote)
        assertFalse(produced)
    }

    @Test
    fun writeReturnsFalseWhenSealingYieldsNothing() {
        val out = ByteArrayOutputStream()
        val writer = SerializedRecordWriter { out }

        assertFalse(writer.write { null })
        assertEquals(0, out.size())
    }

    @Test
    fun writeAllWritesFramesInOrder() {
        val out = ByteArrayOutputStream()
        val writer = SerializedRecordWriter { out }

        writer.writeAll(listOf(byteArrayOf(1, 2), byteArrayOf(3)))

        assertArrayEquals(byteArrayOf(1, 2, 3), out.toByteArray())
        assertTrue(writer.write { byteArrayOf(4) })
        assertArrayEquals(byteArrayOf(1, 2, 3, 4), out.toByteArray())
    }

    @Test
    fun writeAllWithoutAStreamIsANoOp() {
        SerializedRecordWriter { null }.writeAll(listOf(byteArrayOf(1)))
    }

    @Test
    fun writeFramesWritesTheBatchInOrderAndSkipsEmptyOrClosedStreams() {
        val out = ByteArrayOutputStream()
        val writer = SerializedRecordWriter { out }
        assertFalse(writer.writeFrames { emptyList() })
        assertTrue(writer.writeFrames { listOf(byteArrayOf(1), byteArrayOf(2, 3)) })
        assertArrayEquals(byteArrayOf(1, 2, 3), out.toByteArray())
        assertFalse(SerializedRecordWriter { null }.writeFrames { listOf(byteArrayOf(9)) })
    }
}
