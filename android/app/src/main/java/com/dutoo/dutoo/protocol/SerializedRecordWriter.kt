package com.dutoo.dutoo.protocol

import java.io.OutputStream

/**
 * Device to host single serialization point. Sealing assigns the AEAD counter,
 * so a record must be sealed and written by the same caller before the next
 * record is sealed (Spec 029 section 2.10, rule 5).
 */
class SerializedRecordWriter(private val output: () -> OutputStream?) {
    private val lock = Any()

    /** Seals via [produce] and writes the record; false when nothing was written. */
    fun write(produce: () -> ByteArray?): Boolean = synchronized(lock) {
        val stream = output() ?: return false
        val bytes = produce() ?: return false
        stream.write(bytes)
        stream.flush()
        true
    }

    /** Seals a batch via [produce] and writes it in order; false when nothing was written. */
    fun writeFrames(produce: () -> List<ByteArray>): Boolean = synchronized(lock) {
        val stream = output() ?: return false
        val frames = produce()
        if (frames.isEmpty()) return false
        for (frame in frames) stream.write(frame)
        stream.flush()
        true
    }

    /** Writes already-built frames in order. */
    fun writeAll(frames: List<ByteArray>) = synchronized(lock) {
        val stream = output() ?: return
        for (frame in frames) {
            stream.write(frame)
        }
        stream.flush()
    }
}
