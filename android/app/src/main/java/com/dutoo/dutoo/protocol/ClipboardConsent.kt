package com.dutoo.dutoo.protocol

/**
 * Android clipboard allow per pinned host (Spec 022 §2.4). Unset ⇒ off.
 * Cleared on Forget; each feature keeps its own store (decision S3).
 */
interface ClipboardConsentStore {
    /** null = unset (treated as off). */
    fun allowed(hostId: ByteArray): Boolean?
    fun setAllowed(hostId: ByteArray, allowed: Boolean)
    fun remove(hostId: ByteArray)
}

class InMemoryClipboardConsentStore : ClipboardConsentStore {
    private val entries = HashMap<String, Boolean>()

    private fun key(hostId: ByteArray) = hostId.joinToString("") { "%02x".format(it) }

    override fun allowed(hostId: ByteArray): Boolean? = entries[key(hostId)]

    override fun setAllowed(hostId: ByteArray, allowed: Boolean) {
        entries[key(hostId)] = allowed
    }

    override fun remove(hostId: ByteArray) {
        entries.remove(key(hostId))
    }
}

/** Derives `CLIP_STATE` bits and the data-minimization send gate. */
object ClipboardConsent {
    fun androidState(allowed: Boolean, permission: Int): Int {
        if (!allowed) return 0
        var bits = ClipboardStateBits.ACCEPTING
        if (permission == DevicePermission.CONTROL) {
            bits = bits or ClipboardStateBits.SENDING
        }
        return bits
    }

    fun macState(mode: Int, permission: Int): Int {
        // mode: 0 off, 1 macToDevice, 2 deviceToMac, 3 both
        var bits = 0
        if (mode == 1 || mode == 3) bits = bits or ClipboardStateBits.SENDING
        if ((mode == 2 || mode == 3) && permission == DevicePermission.CONTROL) {
            bits = bits or ClipboardStateBits.ACCEPTING
        }
        return bits
    }

    fun maySend(local: Int, peer: Int?): Boolean =
        ClipboardStateBits.sending(local) &&
            peer != null &&
            ClipboardStateBits.accepting(peer)

    fun mayApply(local: Int, permission: Int, requireControl: Boolean): Boolean {
        if (!ClipboardStateBits.accepting(local)) return false
        if (requireControl && permission != DevicePermission.CONTROL) return false
        return true
    }
}

/** Tunable timing constants (Spec 022 §2.6). */
data class ClipboardTiming(
    val pollIntervalMs: Long = 500,
    val debounceMs: Long = 300,
    val maxWaitMs: Long = 2_000,
    val minSendIntervalMs: Long = 500,
    val inboundPerSecond: Int = 5,
    val inboundBurst: Int = 10,
    val focusReadMinIntervalMs: Long = 1_000
) {
    companion object {
        val DEFAULTS = ClipboardTiming()
    }
}
