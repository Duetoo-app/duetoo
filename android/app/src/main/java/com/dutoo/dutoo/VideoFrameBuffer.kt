package com.dutoo.dutoo

/**
 * Pulls VIDF frames out of a TCP byte stream using a reusable byte buffer to
 * avoid per-chunk array reallocations and GC pressure at 60 fps. A bad magic
 * is skipped one byte at a time until the next real header, so one corrupt
 * read cannot desynchronize the rest of the connection.
 */
class VideoFrameBuffer {
    private var buf = ByteArray(INITIAL_CAPACITY)
    private var readPos = 0
    private var writePos = 0

    fun append(chunk: ByteArray): List<ByteArray> {
        if (chunk.isEmpty()) return emptyList()
        ensureCapacity(chunk.size)
        System.arraycopy(chunk, 0, buf, writePos, chunk.size)
        writePos += chunk.size

        val frames = ArrayList<ByteArray>()
        while (true) {
            val frame = nextFrame() ?: break
            frames.add(frame)
        }
        if (readPos == writePos) {
            readPos = 0
            writePos = 0
        }
        return frames
    }

    private fun ensureCapacity(incoming: Int) {
        val unread = writePos - readPos
        if (buf.size - writePos >= incoming) return
        if (buf.size - unread >= incoming) {
            System.arraycopy(buf, readPos, buf, 0, unread)
            readPos = 0
            writePos = unread
            return
        }
        var nextCap = maxOf(buf.size * 2, INITIAL_CAPACITY)
        while (nextCap < unread + incoming) {
            nextCap *= 2
        }
        val grown = ByteArray(nextCap)
        System.arraycopy(buf, readPos, grown, 0, unread)
        buf = grown
        readPos = 0
        writePos = unread
    }

    private fun nextFrame(): ByteArray? {
        var index = readPos
        while (index + HEADER_SIZE <= writePos) {
            val magic = readU32(index)
            if (magic != VIDF) {
                index++
                continue
            }
            val size = readU32(index + 4)
            if (size <= 0 || size > MAX_FRAME) {
                index++
                continue
            }
            val end = index + HEADER_SIZE + size
            if (writePos < end) {
                readPos = index
                return null
            }
            val payload = buf.copyOfRange(index + HEADER_SIZE, end)
            readPos = end
            return payload
        }
        val remaining = writePos - index
        if (remaining > TAIL_KEEP) {
            readPos = writePos - TAIL_KEEP
        } else {
            readPos = index
        }
        return null
    }

    private fun readU32(offset: Int): Int {
        return ((buf[offset].toInt() and 0xFF) shl 24) or
            ((buf[offset + 1].toInt() and 0xFF) shl 16) or
            ((buf[offset + 2].toInt() and 0xFF) shl 8) or
            (buf[offset + 3].toInt() and 0xFF)
    }

    private companion object {
        const val INITIAL_CAPACITY = 128 * 1024
        const val HEADER_SIZE = 8
        const val TAIL_KEEP = 3
        const val VIDF = 0x56494446
        const val MAX_FRAME = 10_000_000
    }
}
