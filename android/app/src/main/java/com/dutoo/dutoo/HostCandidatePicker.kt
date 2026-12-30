package com.dutoo.dutoo

import com.dutoo.dutoo.protocol.DiscoveredHost
import com.dutoo.dutoo.protocol.DiscoverySavedMatch
import com.dutoo.dutoo.protocol.HostTransport
import com.dutoo.dutoo.protocol.PairingCrypto
import com.dutoo.dutoo.protocol.SavedHost

/**
 * Picks which pinned host to auto-connect (FR-020-04, FR-020-05, FR-020-07).
 *
 * Matches by TXT fingerprint only. Prefers IPv4. With several matches, only
 * the latest [SavedHost.lastConnectedAt] wins; a tie yields none (chooser).
 */
object HostCandidatePicker {
    data class Candidate(
        val hostId: ByteArray,
        val hostName: String,
        val endpoint: String,
        val fingerprintHex: String
    ) {
        override fun equals(other: Any?): Boolean {
            if (this === other) return true
            if (other !is Candidate) return false
            return hostId.contentEquals(other.hostId) &&
                hostName == other.hostName &&
                endpoint == other.endpoint &&
                fingerprintHex == other.fingerprintHex
        }

        override fun hashCode(): Int {
            var result = hostId.contentHashCode()
            result = 31 * result + hostName.hashCode()
            result = 31 * result + endpoint.hashCode()
            result = 31 * result + fingerprintHex.hashCode()
            return result
        }
    }

    fun pick(
        pinned: List<SavedHost>,
        discovered: List<DiscoveredHost>
    ): Candidate? {
        if (pinned.isEmpty() || discovered.isEmpty()) return null
        val matched = pinned.mapNotNull { host ->
            val fp = fingerprintHex(host)
            val match = discovered.firstOrNull { discoveredHost ->
                DiscoverySavedMatch.isSaved(discoveredHost, setOf(fp)) &&
                    isConnectableAddress(discoveredHost.host)
            } ?: return@mapNotNull null
            host to match
        }
        if (matched.isEmpty()) return null
        val latest = matched.maxOf { it.first.lastConnectedAt }
        val winners = matched.filter { it.first.lastConnectedAt == latest }
        if (winners.size != 1) return null
        val (host, discoveredHost) = winners.single()
        return Candidate(
            hostId = host.hostId,
            hostName = host.displayName(),
            endpoint = discoveredHost.endpoint,
            fingerprintHex = fingerprintHex(host)
        )
    }

    /**
     * Fast-path endpoint from the most recent Wi-Fi pin, or null when unsafe
     * (USB, loopback, blank, or recorded under a different network id).
     */
    fun fastPathEndpoint(
        pinned: List<SavedHost>,
        currentNetworkId: String?,
        recordedNetworkId: String?
    ): Candidate? {
        if (currentNetworkId == null || recordedNetworkId == null) return null
        if (currentNetworkId != recordedNetworkId) return null
        val host = pinned
            .filter {
                it.lastTransport == HostTransport.WIFI &&
                    it.lastAddress.isNotBlank() &&
                    !isLoopback(it.lastAddress)
            }
            .maxByOrNull { it.lastConnectedAt }
            ?: return null
        val endpoint = normalizeEndpoint(host.lastAddress)
        return Candidate(
            hostId = host.hostId,
            hostName = host.displayName(),
            endpoint = endpoint,
            fingerprintHex = fingerprintHex(host)
        )
    }

    /**
     * True for IPv4 or hostnames. IPv6 literals are rejected because
     * `host:port` splitting cannot carry a scope id (FR-020-04).
     */
    fun isConnectableAddress(host: String): Boolean {
        if (host.contains(':')) return false
        return host.isNotBlank()
    }

    /** @deprecated Use [isConnectableAddress]. */
    fun preferIpv4(host: String): Boolean = isConnectableAddress(host)

    fun isLoopback(address: String): Boolean {
        val host = address.substringBefore(':').trim()
        return host == "127.0.0.1" || host == "localhost" || host == "::1"
    }

    fun normalizeEndpoint(address: String): String {
        val trimmed = address.trim()
        return if (trimmed.contains(':')) trimmed else "$trimmed:7100"
    }

    private fun fingerprintHex(host: SavedHost): String =
        PairingCrypto.hostFingerprint(host.hostPub).joinToString("") {
            "%02x".format(it)
        }
}
