package com.dutoo.dutoo.protocol

/**
 * Spec 017 — mark a discovered host as Saved only when TXT `id` matches a
 * pinned host fingerprint (never by display name alone).
 */
object DiscoverySavedMatch {
    fun isSaved(host: DiscoveredHost, pinnedHostIdHex: Set<String>): Boolean {
        val id = host.hostIdHex?.trim()?.lowercase().orEmpty()
        if (id.isEmpty()) return false
        return pinnedHostIdHex.any { it.equals(id, ignoreCase = true) }
    }

    fun pinnedIdSet(hosts: List<SavedHost>): Set<String> =
        hosts.map { host ->
            host.hostId.joinToString("") { "%02x".format(it) }
        }.toSet()
}
