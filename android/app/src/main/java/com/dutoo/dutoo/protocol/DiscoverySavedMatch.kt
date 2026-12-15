package com.dutoo.dutoo.protocol

/**
 * Spec 017 — mark a discovered host as Saved only when TXT `id` matches a
 * pinned host **fingerprint** (`PairingCrypto.hostFingerprint(hostPub)`),
 * never the random `SavedHost.hostId` and never by display name alone.
 */
object DiscoverySavedMatch {
    fun isSaved(host: DiscoveredHost, pinnedFingerprintHex: Set<String>): Boolean {
        val id = host.hostIdHex?.trim()?.lowercase().orEmpty()
        if (id.isEmpty()) return false
        return pinnedFingerprintHex.any { it.equals(id, ignoreCase = true) }
    }

    fun pinnedFingerprintSet(hosts: List<SavedHost>): Set<String> =
        hosts.map { host ->
            PairingCrypto.hostFingerprint(host.hostPub).joinToString("") {
                "%02x".format(it)
            }
        }.toSet()
}
