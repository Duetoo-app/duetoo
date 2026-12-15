package com.dutoo.dutoo.protocol

/**
 * One resolved `_duetoo._tcp` host (Spec 017).
 * [displayName] is for UI; [endpoint] (`host:port`) is the TCP connect target.
 */
data class DiscoveredHost(
    val displayName: String,
    val host: String,
    val port: Int,
    val hostIdHex: String? = null,
    val txtVersion: Int? = null,
    val instanceName: String = ""
) {
    val endpoint: String get() = "$host:$port"

    companion object {
        const val KEY_DISPLAY_NAME = "dn"
        const val KEY_HOST_ID = "id"
        const val KEY_VERSION = "v"

        fun displayName(
            txt: Map<String, String>,
            instanceName: String,
            endpoint: String
        ): String {
            val dn = txt[KEY_DISPLAY_NAME]?.trim().orEmpty()
            if (dn.isNotEmpty()) return dn
            val instance = instanceName.trim()
            if (instance.isNotEmpty()) return instance
            return endpoint
        }

        fun fromResolved(
            host: String,
            port: Int,
            instanceName: String,
            txt: Map<String, String>
        ): DiscoveredHost {
            val endpoint = "$host:$port"
            val version = txt[KEY_VERSION]?.toIntOrNull()
            val id = txt[KEY_HOST_ID]?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }
            return DiscoveredHost(
                displayName = displayName(txt, instanceName, endpoint),
                host = host,
                port = port,
                hostIdHex = id,
                txtVersion = version,
                instanceName = instanceName
            )
        }

        /** Stable sort: display name, then endpoint. Dedupes by endpoint. */
        fun uniqueSorted(hosts: List<DiscoveredHost>): List<DiscoveredHost> =
            hosts
                .distinctBy { it.endpoint }
                .sortedWith(
                    compareBy(String.CASE_INSENSITIVE_ORDER) { host: DiscoveredHost ->
                        host.displayName
                    }.thenBy { host: DiscoveredHost -> host.endpoint }
                )

        fun attributesToTxt(attributes: Map<String, ByteArray>?): Map<String, String> {
            if (attributes.isNullOrEmpty()) return emptyMap()
            val out = LinkedHashMap<String, String>()
            for ((key, bytes) in attributes) {
                out[key] = bytes.toString(Charsets.UTF_8)
            }
            return out
        }
    }
}
