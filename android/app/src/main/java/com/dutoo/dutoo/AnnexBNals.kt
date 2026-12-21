package com.dutoo.dutoo

/** Annex-B start-code helpers for AVC / HEVC parameter-set scans. */
internal object AnnexBNals {
    data class NalRange(val start: Int, val end: Int)

    fun nalRanges(data: ByteArray): List<NalRange> {
        val starts = mutableListOf<Int>()
        var index = 0
        while (index <= data.size - 4) {
            if (isStartCode(data, index)) {
                starts.add(index)
                index += 4
            } else {
                index++
            }
        }
        if (starts.isEmpty()) return emptyList()
        val ranges = mutableListOf<NalRange>()
        for (i in starts.indices) {
            val start = starts[i]
            val end = if (i + 1 < starts.size) starts[i + 1] else data.size
            ranges.add(NalRange(start, end))
        }
        return ranges
    }

    fun forEachNal(data: ByteArray, visit: (nal: ByteArray, typeAvc: Int, typeHevc: Int) -> Boolean) {
        for (range in nalRanges(data)) {
            val nal = data.copyOfRange(range.start + 4, range.end)
            if (nal.isEmpty()) continue
            val avcType = nal[0].toInt() and 0x1F
            val hevcType = (nal[0].toInt() shr 1) and 0x3F
            if (!visit(nal, avcType, hevcType)) return
        }
    }

    fun forEachNalWithStartCode(
        data: ByteArray,
        visit: (nalWithStart: ByteArray, typeHevc: Int) -> Boolean
    ) {
        for (range in nalRanges(data)) {
            val nalWithStart = data.copyOfRange(range.start, range.end)
            if (nalWithStart.size <= 4) continue
            val hevcType = (nalWithStart[4].toInt() shr 1) and 0x3F
            if (!visit(nalWithStart, hevcType)) return
        }
    }

    private fun isStartCode(data: ByteArray, index: Int): Boolean {
        return data[index] == 0.toByte() &&
            data[index + 1] == 0.toByte() &&
            data[index + 2] == 0.toByte() &&
            data[index + 3] == 1.toByte()
    }
}
