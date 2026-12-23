package com.dutoo.dutoo.protocol

/**
 * Per-trusted-host consent store for Spec 025 remote control (Decision D2=A).
 *
 * Defaults to `false` (View only) for every newly trusted host and is cleared
 * when that host is forgotten or revoked.
 */
interface ReverseCastInputConsentStore {
    /** Returns `true` if allowed, `false` if View only, or `null` if not yet decided. */
    fun decision(hostId: ByteArray): Boolean?

    /** Returns `true` only when the user explicitly allowed control for [hostId]. */
    fun isAllowed(hostId: ByteArray): Boolean = decision(hostId) == true

    fun setAllowed(hostId: ByteArray, allowed: Boolean)

    fun clear(hostId: ByteArray)
}

/** Pure in-memory implementation used by unit tests and default runtime fallback. */
class InMemoryReverseCastInputConsentStore : ReverseCastInputConsentStore {
    private val decisions = HashMap<String, Boolean>()

    override fun decision(hostId: ByteArray): Boolean? = decisions[key(hostId)]

    override fun setAllowed(hostId: ByteArray, allowed: Boolean) {
        decisions[key(hostId)] = allowed
    }

    override fun clear(hostId: ByteArray) {
        decisions.remove(key(hostId))
    }

    private fun key(hostId: ByteArray): String =
        hostId.joinToString("") { "%02x".format(it) }
}
