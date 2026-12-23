@file:Suppress("ReturnCount")

package com.dutoo.dutoo.protocol

/** Pure helpers for LAN `/24` fallback discovery when mDNS multicast is blocked by a router. */
object LanSubnetProbe {
    const val DEFAULT_PORT = 7100

    /** Extracts `"a.b.c."` from an IPv4 address like `"192.168.1.24"`, or `null` if invalid. */
    fun ipv4Prefix(localIp: String?): String? {
        if (localIp.isNullOrBlank()) return null
        val parts = localIp.trim().split('.')
        if (parts.size != 4) return null
        val octets = parts.map { it.toIntOrNull() ?: return null }
        if (octets.any { it !in 0..255 }) return null
        if (octets[0] == 127 || octets[0] == 0) return null
        return "${octets[0]}.${octets[1]}.${octets[2]}."
    }

    /** Returns candidate host IPs `.1`..`.254` on the same `/24` subnet, excluding [localIp]. */
    fun candidates(localIp: String): List<String> {
        val prefix = ipv4Prefix(localIp) ?: return emptyList()
        return (1..254)
            .map { "$prefix$it" }
            .filter { it != localIp }
    }

    /** Builds a [DiscoveredHost], enriching display name and hostId from [pinned] if `lastAddress` matches. */
    fun toDiscoveredHost(
        host: String,
        port: Int = DEFAULT_PORT,
        pinned: List<SavedHost> = emptyList()
    ): DiscoveredHost {
        val endpoint = "$host:$port"
        val match = pinned.firstOrNull { it.lastAddress == endpoint || it.lastAddress.startsWith("$host:") }
        return if (match != null) {
            DiscoveredHost(
                displayName = match.displayName(),
                host = host,
                port = port,
                hostIdHex = match.hostId.joinToString("") { "%02x".format(it) },
                instanceName = match.hostName
            )
        } else {
            DiscoveredHost(
                displayName = "Mac on Wi-Fi ($host)",
                host = host,
                port = port,
                instanceName = endpoint
            )
        }
    }
}
