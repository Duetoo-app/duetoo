package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ControlCreditWindowTest {
    @Test
    fun consumeSpendsAndRefusesOverdraft() {
        val window = CreditWindow(262_144)
        assertTrue(window.consume(262_144))
        assertEquals(0L, window.available)
        assertFalse(window.consume(1))
        assertEquals(0L, window.available)
    }

    @Test
    fun growAddsUpToTheWindowCeiling() {
        val window = CreditWindow(5)
        assertTrue(window.grow(10))
        assertEquals(15L, window.available)
        assertEquals(CreditWindow.MAX_WINDOW - 15, window.headroom)
        assertFalse(window.grow(CreditWindow.MAX_WINDOW))
        assertEquals(15L, window.available)
        assertTrue(window.grow(CreditWindow.MAX_WINDOW - 15))
        assertEquals(CreditWindow.MAX_WINDOW, window.available)
        assertEquals(0L, window.headroom)
    }

    @Test
    fun initialValueIsClampedToTheCeiling() {
        assertEquals(CreditWindow.MAX_WINDOW, CreditWindow(0xFFFF_FFFFL).available)
    }
}
