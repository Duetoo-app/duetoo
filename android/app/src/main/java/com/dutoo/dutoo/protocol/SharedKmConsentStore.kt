package com.dutoo.dutoo.protocol

/** Per-trusted-host consent store for Spec 026 Shared Keyboard & Mouse (defaults to `false`). */
interface SharedKmConsentStore {
    fun decision(hostId: ByteArray): Boolean?
    fun isAllowed(hostId: ByteArray): Boolean = decision(hostId) == true
    fun setAllowed(hostId: ByteArray, allowed: Boolean)
    fun clear(hostId: ByteArray)
}

/** In-memory consent store for unit tests and default fallback. */
class InMemorySharedKmConsentStore : SharedKmConsentStore {
    private val map = HashMap<String, Boolean>()

    override fun decision(hostId: ByteArray): Boolean? = map[key(hostId)]

    override fun setAllowed(hostId: ByteArray, allowed: Boolean) {
        map[key(hostId)] = allowed
    }

    override fun clear(hostId: ByteArray) {
        map.remove(key(hostId))
    }

    private fun key(hostId: ByteArray): String =
        hostId.joinToString("") { "%02x".format(it) }
}
