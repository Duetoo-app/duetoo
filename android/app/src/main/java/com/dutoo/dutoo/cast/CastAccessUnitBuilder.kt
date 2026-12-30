package com.dutoo.dutoo.cast

/**
 * Keeps encoder CODEC_CONFIG (CSD) and prepends it to KEY access units
 * when the encoder does not (Spec 024 §3.3 / §3.6.5).
 */
class CastAccessUnitBuilder {
    private var config: ByteArray? = null

    fun onCodecConfig(csd: ByteArray) {
        config = csd.copyOf()
    }

    fun clear() {
        config = null
    }

    fun configBytes(): ByteArray? = config?.copyOf()

    /**
     * Builds one Annex-B access unit. KEY frames without embedded CSD
     * get the cached config prepended.
     */
    fun build(isKey: Boolean, encoded: ByteArray): ByteArray {
        if (!isKey) return encoded.copyOf()
        val csd = config ?: return encoded.copyOf()
        if (startsWith(encoded, csd)) return encoded.copyOf()
        val out = ByteArray(csd.size + encoded.size)
        System.arraycopy(csd, 0, out, 0, csd.size)
        System.arraycopy(encoded, 0, out, csd.size, encoded.size)
        return out
    }

    private fun startsWith(data: ByteArray, prefix: ByteArray): Boolean {
        if (prefix.size > data.size) return false
        for (i in prefix.indices) {
            if (data[i] != prefix[i]) return false
        }
        return true
    }
}
