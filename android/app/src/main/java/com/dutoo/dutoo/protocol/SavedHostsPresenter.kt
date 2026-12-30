package com.dutoo.dutoo.protocol

enum class HostTransport {
    WIFI,
    USB_CABLE
}

data class SavedHost(
    val hostId: ByteArray,
    val hostPub: ByteArray,
    val hostName: String,
    val lastAddress: String = "",
    val lastTransport: HostTransport = HostTransport.WIFI,
    val lastConnectedAt: Long = 0L,
    val alias: String? = null
) {
    fun displayName(): String = alias?.takeIf { it.isNotBlank() } ?: hostName

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is SavedHost) return false
        return hostId.contentEquals(other.hostId) &&
            hostPub.contentEquals(other.hostPub) &&
            hostName == other.hostName &&
            lastAddress == other.lastAddress &&
            lastTransport == other.lastTransport &&
            lastConnectedAt == other.lastConnectedAt &&
            alias == other.alias
    }

    override fun hashCode(): Int {
        var result = hostId.contentHashCode()
        result = 31 * result + hostPub.contentHashCode()
        result = 31 * result + hostName.hashCode()
        result = 31 * result + lastAddress.hashCode()
        result = 31 * result + lastTransport.hashCode()
        result = 31 * result + lastConnectedAt.hashCode()
        result = 31 * result + (alias?.hashCode() ?: 0)
        return result
    }
}

data class SavedHostRow(
    val hostIdHex: String,
    val displayName: String,
    val subtitle: String,
    val lastConnectedAt: Long,
    val reconnectAddress: String
)

object SavedHostsPresenter {
    const val MAX_SAVED_HOSTS = 32

    fun rows(hosts: List<SavedHost>): List<SavedHostRow> =
        hosts
            .sortedByDescending { it.lastConnectedAt }
            .map { host ->
                val transportLabel = when (host.lastTransport) {
                    HostTransport.WIFI -> "Wi‑Fi"
                    HostTransport.USB_CABLE -> "USB cable"
                }
                val address = host.lastAddress.ifBlank { "—" }
                SavedHostRow(
                    hostIdHex = host.hostId.joinToString("") { "%02x".format(it) },
                    displayName = host.displayName(),
                    subtitle = "$address · $transportLabel",
                    lastConnectedAt = host.lastConnectedAt,
                    reconnectAddress = host.lastAddress
                )
            }
}
