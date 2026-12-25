package com.dutoo.dutoo.protocol

/**
 * Per-trusted-host camera consent store for Spec 027 (Decision D4=A).
 * Defaults to `null` (prompt user on first request) and clears on Forget/Revoke.
 */
interface WebcamConsentStore {
    fun alwaysAllow(hostId: ByteArray): Boolean
    fun setAlwaysAllow(hostId: ByteArray, allow: Boolean)
    fun clear(hostId: ByteArray)
}

/** Pure in-memory consent store for unit tests and default fallback. */
class InMemoryWebcamConsentStore : WebcamConsentStore {
    private val map = HashMap<String, Boolean>()

    override fun alwaysAllow(hostId: ByteArray): Boolean = map[key(hostId)] == true

    override fun setAlwaysAllow(hostId: ByteArray, allow: Boolean) {
        map[key(hostId)] = allow
    }

    override fun clear(hostId: ByteArray) {
        map.remove(key(hostId))
    }

    private fun key(hostId: ByteArray): String =
        hostId.joinToString("") { "%02x".format(it) }
}
