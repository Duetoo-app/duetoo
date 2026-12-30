package com.dutoo.dutoo.protocol

/** Splits an access unit into CAST_FRAME fragments (phone side). */
object CastFrameFragmenter {
    val maxFragmentData: Int = CastFrameHeader.MAX_FRAGMENT_DATA

    fun fragments(
        configSeq: Int,
        frameSeq: Long,
        ptsMs: Long,
        isKey: Boolean,
        accessUnit: ByteArray
    ): List<Pair<CastFrameHeader, ByteArray>>? {
        if (accessUnit.size > CastFrameHeader.MAX_ACCESS_UNIT) return null
        if (accessUnit.isEmpty()) {
            val header = CastFrameHeader(
                configSeq,
                frameSeq,
                ptsMs,
                flags(isKey = isKey, isLast = true),
                fragIndex = 0
            )
            return listOf(header to ByteArray(0))
        }
        val result = ArrayList<Pair<CastFrameHeader, ByteArray>>()
        var offset = 0
        var index = 0
        while (offset < accessUnit.size) {
            val end = minOf(offset + maxFragmentData, accessUnit.size)
            val chunk = accessUnit.copyOfRange(offset, end)
            val last = end == accessUnit.size
            val header = CastFrameHeader(
                configSeq,
                frameSeq,
                ptsMs,
                flags(isKey = isKey, isLast = last),
                fragIndex = index
            )
            result.add(header to chunk)
            offset = end
            index += 1
        }
        return result
    }

    private fun flags(isKey: Boolean, isLast: Boolean): Int {
        var result = 0
        if (isKey) result = result or CastFrameFlags.KEY
        if (isLast) result = result or CastFrameFlags.LAST
        return result
    }
}
