package com.dutoo.dutoo

/**
 * Android mirror of Mac `TrustChange` (FR-020-94).
 *
 * Per-host stores subscribe through [HostTrustObserver]. `Paired` and
 * `Forgotten` reset consent to "ask"; `Revoked` clears consent but keeps
 * the pin.
 */
sealed class HostTrustEvent {
    data class Paired(val hostId: ByteArray) : HostTrustEvent() {
        override fun equals(other: Any?): Boolean =
            other is Paired && hostId.contentEquals(other.hostId)

        override fun hashCode(): Int = hostId.contentHashCode()
    }

    data class Revoked(val hostId: ByteArray) : HostTrustEvent() {
        override fun equals(other: Any?): Boolean =
            other is Revoked && hostId.contentEquals(other.hostId)

        override fun hashCode(): Int = hostId.contentHashCode()
    }

    data class Forgotten(val hostId: ByteArray) : HostTrustEvent() {
        override fun equals(other: Any?): Boolean =
            other is Forgotten && hostId.contentEquals(other.hostId)

        override fun hashCode(): Int = hostId.contentHashCode()
    }

    val hostIdBytes: ByteArray
        get() = when (this) {
            is Paired -> hostId
            is Revoked -> hostId
            is Forgotten -> hostId
        }
}

fun interface HostTrustObserver {
    fun onHostTrustEvent(event: HostTrustEvent)
}

/**
 * Synchronous broadcaster (registration order). A throwing observer is
 * isolated and does not stop later observers.
 */
class HostTrustBroadcaster {
    private data class Entry(val name: String, val observer: HostTrustObserver)

    private val lock = Any()
    private val entries = mutableListOf<Entry>()

    fun register(observer: HostTrustObserver, name: String) {
        synchronized(lock) {
            if (entries.any { it.observer === observer }) return
            entries += Entry(name, observer)
        }
    }

    fun unregister(observer: HostTrustObserver) {
        synchronized(lock) {
            entries.removeAll { it.observer === observer }
        }
    }

    fun registeredNames(): List<String> = synchronized(lock) {
        entries.map { it.name }
    }

    fun notify(event: HostTrustEvent) {
        val snapshot = synchronized(lock) { entries.toList() }
        for (entry in snapshot) {
            try {
                entry.observer.onHostTrustEvent(event)
            } catch (_: Throwable) {
                // Isolated: never stop revocation or later observers.
            }
        }
    }
}
