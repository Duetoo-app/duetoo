package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SavedHostsPresenterTest {
    private fun host(idByte: Int, connectedAt: Long, name: String): SavedHost {
        val id = ByteArray(16) { if (it == 0) idByte.toByte() else 0 }
        return SavedHost(
            hostId = id,
            hostPub = ByteArray(65) { 0x04 },
            hostName = name,
            lastAddress = "10.0.0.$idByte:7100",
            lastTransport = HostTransport.WIFI,
            lastConnectedAt = connectedAt
        )
    }

    @Test
    fun rowsSortByMostRecentlyConnected() {
        val rows = SavedHostsPresenter.rows(
            listOf(
                host(1, 1_000L, "Older"),
                host(2, 9_000L, "Newest"),
                host(3, 5_000L, "Middle")
            )
        )
        assertEquals(3, rows.size)
        assertEquals("Newest", rows[0].displayName)
        assertEquals("Middle", rows[1].displayName)
        assertEquals("Older", rows[2].displayName)
        assertTrue(rows[0].lastConnectedAt > rows[1].lastConnectedAt)
    }

    @Test
    fun inMemoryStoreListAndForgetOne() {
        val store = InMemoryHostPinStore()
        val idA = ByteArray(16) { 0x0A }
        val idB = ByteArray(16) { 0x0B }
        val pub = ByteArray(65) { 0x04 }
        store.pin(idA, pub, "Host A")
        store.pin(idB, pub, "Host B")
        store.recordLastConnection(idA, "192.168.1.1:7100", HostTransport.WIFI, 100L)
        store.recordLastConnection(idB, "192.168.1.2:7100", HostTransport.USB_CABLE, 200L)
        assertEquals(2, store.list().size)
        store.forget(idA)
        assertEquals(1, store.list().size)
        assertEquals("Host B", store.list().single().hostName)
    }

    @Test
    fun savedHostDisplayNameUsesAliasWhenPresent() {
        val withAlias = SavedHost(
            hostId = ByteArray(16) { 0x01 },
            hostPub = ByteArray(65),
            hostName = "Bonjour name",
            alias = "  My iPad  ",
            lastAddress = "192.168.0.2:7100",
            lastTransport = HostTransport.USB_CABLE,
            lastConnectedAt = 42L
        )
        assertEquals("  My iPad  ", withAlias.displayName())
        val bare = withAlias.copy(alias = null)
        assertEquals("Bonjour name", bare.displayName())
        val blankAlias = withAlias.copy(alias = "   ")
        assertEquals("Bonjour name", blankAlias.displayName())
    }

    @Test
    fun savedHostEqualsAndHashCodeUseByteArrayContent() {
        val id = ByteArray(16) { 0x02 }
        val a = host(2, 10L, "A")
        val same = a.copy()
        val different = a.copy(hostName = "B")
        assertEquals(a, same)
        assertEquals(a.hashCode(), same.hashCode())
        assertNotEquals(a, different)
        assertNotEquals(a, Any())
    }

    @Test
    fun rowsUseDashWhenAddressMissingAndLabelUsbCable() {
        val row = SavedHostsPresenter.rows(
            listOf(
                SavedHost(
                    hostId = ByteArray(16),
                    hostPub = ByteArray(65),
                    hostName = "Cable host",
                    lastAddress = "",
                    lastTransport = HostTransport.USB_CABLE,
                    lastConnectedAt = 1L
                )
            )
        ).single()
        assertTrue(row.subtitle.startsWith("— · USB cable"))
    }

    @Test
    fun maxThirtyTwoHostsEvictsOldest() {
        val store = InMemoryHostPinStore()
        val pub = ByteArray(65) { 0x04 }
        repeat(SavedHostsPresenter.MAX_SAVED_HOSTS + 1) { index ->
            val id = ByteArray(16) { if (it == 0) index.toByte() else 0 }
            store.pin(id, pub, "Host $index")
            store.recordLastConnection(id, "10.0.0.$index:7100", HostTransport.WIFI, index.toLong())
        }
        assertEquals(SavedHostsPresenter.MAX_SAVED_HOSTS, store.list().size)
        assertTrue(store.list().none { it.hostName == "Host 0" })
    }
}
