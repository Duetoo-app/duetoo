package com.dutoo.dutoo

/**
 * Pulls VIDF frames out of a TCP byte stream. A bad magic is skipped one
 * byte at a time until the next real header, so one corrupt read cannot
 * desynchronize the rest of the connection.
 */
class VideoFrameBuffer {
    private var data = ByteArray(0)

    fun append(chunk: ByteArray): List<ByteArray> {
        if (chunk.isEmpty()) return emptyList()
        data += chunk
        val frames = ArrayList<ByteArray>()
        while (true) {
            val frame = nextFrame() ?: break
            frames.add(frame)
        }
        return frames
    }

    private fun nextFrame(): ByteArray? {
        var index = 0
        while (index + 8 <= data.size) {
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
            val end = index + 8 + size
            if (data.size < end) {
                if (index > 0) data = data.copyOfRange(index, data.size)
                return null
            }
            val payload = data.copyOfRange(index + 8, end)
            data = data.copyOfRange(end, data.size)
            return payload
        }
        if (data.size > 3) {
            data = data.copyOfRange(data.size - 3, data.size)
        }
        return null
    }

    private fun readU32(offset: Int): Int {
        return ((data[offset].toInt() and 0xFF) shl 24) or
            ((data[offset + 1].toInt() and 0xFF) shl 16) or
            ((data[offset + 2].toInt() and 0xFF) shl 8) or
            (data[offset + 3].toInt() and 0xFF)
    }

    private companion object {
        const val VIDF = 0x56494446
        const val MAX_FRAME = 10_000_000
    }
}
