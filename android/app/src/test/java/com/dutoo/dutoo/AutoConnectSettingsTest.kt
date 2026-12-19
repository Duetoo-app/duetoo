package com.dutoo.dutoo

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-K10 — per-host and global flags, needsPairing, default on after pairing. */
class AutoConnectSettingsTest {
    @Test
    fun defaultOnAfterPairing() {
        val store = InMemoryAutoConnectSettings()
        assertFalse(store.isHostEnabled("aa"))
        store.markPaired("aa")
        assertTrue(store.isHostEnabled("aa"))
        assertTrue(AutoConnectSettingsPolicy.shouldAutoConnect(store, "aa"))
    }

    @Test
    fun globalOffBlocks() {
        val store = InMemoryAutoConnectSettings()
        store.markPaired("aa")
        store.setGlobalEnabled(false)
        assertFalse(AutoConnectSettingsPolicy.shouldAutoConnect(store, "aa"))
    }

    @Test
    fun perHostOffBlocks() {
        val store = InMemoryAutoConnectSettings()
        store.markPaired("aa")
        store.setHostEnabled("aa", false)
        assertFalse(AutoConnectSettingsPolicy.shouldAutoConnect(store, "aa"))
    }

    @Test
    fun needsPairingBlocksUntilCleared() {
        val store = InMemoryAutoConnectSettings()
        store.markPaired("aa")
        store.setNeedsPairing("aa", true)
        assertFalse(AutoConnectSettingsPolicy.shouldAutoConnect(store, "aa"))
        store.setNeedsPairing("aa", false)
        assertTrue(AutoConnectSettingsPolicy.shouldAutoConnect(store, "aa"))
    }

    @Test
    fun oneTimeNoticeFlag() {
        val store = InMemoryAutoConnectSettings()
        assertFalse(store.noticeShown())
        store.setNoticeShown(true)
        assertTrue(store.noticeShown())
    }
}
