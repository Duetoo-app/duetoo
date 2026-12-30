package com.dutoo.dutoo.protocol

/** Test / fallback device key using software EC keys. */
class SoftDeviceKeyStore(
    private val deviceId: ByteArray = PairingCrypto.randomBytes(16),
    private val privateKey: ByteArray = PairingCrypto.generateEphemeral().first
) : DeviceKeyStore {
    private val pub: ByteArray = PairingCrypto.publicFromPrivate(privateKey)

    override fun deviceId(): ByteArray = deviceId
    override fun publicKey(): ByteArray = pub
    override fun sign(message: ByteArray): ByteArray =
        PairingCrypto.sign(privateKey, message)
}

class InMemoryHostPinStore : HostPinStore {
    private data class Entry(
        val hostPub: ByteArray,
        val hostName: String,
        val lastAddress: String = "",
        val lastTransport: HostTransport = HostTransport.WIFI,
        val lastConnectedAt: Long = 0L,
        val alias: String? = null
    )

    private val pins = LinkedHashMap<String, Entry>()

    private fun key(hostId: ByteArray) = hostId.joinToString("") { "%02x".format(it) }

    override fun pin(hostId: ByteArray, hostPub: ByteArray, hostName: String) {
        val k = key(hostId)
        val prior = pins[k]
        evictIfNeeded(updatingKey = k, isNew = !pins.containsKey(k))
        pins[k] = Entry(
            hostPub = hostPub,
            hostName = hostName,
            lastAddress = prior?.lastAddress.orEmpty(),
            lastTransport = prior?.lastTransport ?: HostTransport.WIFI,
            lastConnectedAt = prior?.lastConnectedAt ?: 0L,
            alias = prior?.alias
        )
    }

    override fun recordLastConnection(
        hostId: ByteArray,
        address: String,
        transport: HostTransport,
        connectedAtMillis: Long
    ) {
        val k = key(hostId)
        val e = pins[k] ?: return
        pins[k] = e.copy(
            lastAddress = address,
            lastTransport = transport,
            lastConnectedAt = connectedAtMillis
        )
    }

    override fun lookup(hostId: ByteArray): Pair<ByteArray, String>? {
        val e = pins[key(hostId)] ?: return null
        return e.hostPub to e.hostName
    }

    override fun list(): List<SavedHost> =
        pins.map { (hex, e) ->
            val id = hex.decodeHex()!!
            SavedHost(
                hostId = id,
                hostPub = e.hostPub,
                hostName = e.hostName,
                lastAddress = e.lastAddress,
                lastTransport = e.lastTransport,
                lastConnectedAt = e.lastConnectedAt,
                alias = e.alias
            )
        }

    override fun forget(hostId: ByteArray) {
        pins.remove(key(hostId))
    }

    override fun forgetAll() {
        pins.clear()
    }

    private fun evictIfNeeded(updatingKey: String, isNew: Boolean) {
        if (!isNew) return
        if (pins.size < SavedHostsPresenter.MAX_SAVED_HOSTS) return
        val victim = pins.entries
            .filter { it.key != updatingKey }
            .minByOrNull { it.value.lastConnectedAt }
            ?.key ?: return
        pins.remove(victim)
    }
}
