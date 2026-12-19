package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.atomic.AtomicInteger

/** T-K16 — Paired / Revoked / Forgotten; observers once; throwing isolated. */
class HostTrustEventTest {
    @Test
    fun notifiesInRegistrationOrderOnce() {
        val broadcaster = HostTrustBroadcaster()
        val order = mutableListOf<String>()
        broadcaster.register({ order += "a-${it::class.simpleName}" }, "a")
        broadcaster.register({ order += "b-${it::class.simpleName}" }, "b")
        val id = byteArrayOf(1, 2, 3)
        broadcaster.notify(HostTrustEvent.Paired(id))
        broadcaster.notify(HostTrustEvent.Revoked(id))
        broadcaster.notify(HostTrustEvent.Forgotten(id))
        assertEquals(
            listOf(
                "a-Paired",
                "b-Paired",
                "a-Revoked",
                "b-Revoked",
                "a-Forgotten",
                "b-Forgotten"
            ),
            order
        )
        assertEquals(listOf("a", "b"), broadcaster.registeredNames())
    }

    @Test
    fun throwingObserverDoesNotStopLaterOnes() {
        val broadcaster = HostTrustBroadcaster()
        val seen = AtomicInteger()
        broadcaster.register({ throw IllegalStateException("boom") }, "bad")
        broadcaster.register({ seen.incrementAndGet() }, "good")
        broadcaster.notify(HostTrustEvent.Forgotten(byteArrayOf(9)))
        assertEquals(1, seen.get())
    }

    @Test
    fun registerIsIdempotentPerInstance() {
        val broadcaster = HostTrustBroadcaster()
        val observer = HostTrustObserver { }
        broadcaster.register(observer, "one")
        broadcaster.register(observer, "two")
        assertEquals(listOf("one"), broadcaster.registeredNames())
    }

    @Test
    fun equalityUsesHostIdBytes() {
        val id = byteArrayOf(1, 2)
        assertEquals(HostTrustEvent.Paired(id), HostTrustEvent.Paired(id.copyOf()))
        assertEquals(HostTrustEvent.Revoked(id), HostTrustEvent.Revoked(id.copyOf()))
        assertEquals(HostTrustEvent.Forgotten(id), HostTrustEvent.Forgotten(id.copyOf()))
        assertTrue(HostTrustEvent.Revoked(id).hostIdBytes.contentEquals(id))
        assertTrue(HostTrustEvent.Forgotten(id).hostIdBytes.contentEquals(id))
    }

    @Test
    fun unregisterStopsNotifications() {
        val broadcaster = HostTrustBroadcaster()
        val seen = AtomicInteger()
        val observer = HostTrustObserver { seen.incrementAndGet() }
        broadcaster.register(observer, "one")
        broadcaster.unregister(observer)
        broadcaster.notify(HostTrustEvent.Paired(byteArrayOf(1)))
        assertEquals(0, seen.get())
    }
}
