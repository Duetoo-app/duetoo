@file:Suppress("LongParameterList")

package com.dutoo.dutoo.cast

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-24-10 — thermal / battery policy. */
class CastThermalPolicyTest {

    private fun input(
        status: Int = CastThermalPolicy.STATUS_NONE,
        powerSave: Boolean = false,
        battery: Int = 50,
        charging: Boolean = false,
        fps: Int = 30,
        bitrate: Int = 6_000_000,
        longEdge: Int = 1920
    ) = CastThermalPolicy.Input(
        thermalStatus = status,
        powerSave = powerSave,
        batteryPercent = battery,
        charging = charging,
        currentFps = fps,
        currentBitrateBps = bitrate,
        longEdge = longEdge
    )

    @Test
    fun noneLeavesSettings() {
        val d = CastThermalPolicy.decide(input())
        assertEquals(CastThermalPolicy.Action.NONE, d.action)
        assertEquals(30, d.fps)
        assertEquals(6_000_000, d.bitrateBps)
        assertFalse(d.stopReasonThermal)
    }

    @Test
    fun lightAndModerateThrottle() {
        for (status in listOf(
            CastThermalPolicy.STATUS_LIGHT,
            CastThermalPolicy.STATUS_MODERATE
        )) {
            val d = CastThermalPolicy.decide(input(status = status))
            assertEquals(CastThermalPolicy.Action.THROTTLE_LIGHT, d.action)
            assertEquals(20, d.fps)
            assertEquals(4_500_000, d.bitrateBps)
        }
    }

    @Test
    fun severeCapsFpsAndLongEdge() {
        val d = CastThermalPolicy.decide(
            input(status = CastThermalPolicy.STATUS_SEVERE)
        )
        assertEquals(CastThermalPolicy.Action.THROTTLE_SEVERE, d.action)
        assertEquals(15, d.fps)
        assertEquals(1280, d.maxLongEdge)
        assertTrue(d.showUserWarning)
    }

    @Test
    fun criticalAndWorseStop() {
        for (status in listOf(
            CastThermalPolicy.STATUS_CRITICAL,
            CastThermalPolicy.STATUS_EMERGENCY,
            CastThermalPolicy.STATUS_SHUTDOWN
        )) {
            val d = CastThermalPolicy.decide(input(status = status))
            assertEquals(CastThermalPolicy.Action.STOP_THERMAL, d.action)
            assertTrue(d.stopReasonThermal)
        }
    }

    @Test
    fun powerSaveCapsFpsAt15() {
        val d = CastThermalPolicy.decide(input(powerSave = true))
        assertEquals(15, d.fps)
    }

    @Test
    fun lowBatteryWarnsWithoutStopping() {
        val d = CastThermalPolicy.decide(
            input(battery = 9, charging = false)
        )
        assertEquals(CastThermalPolicy.Action.WARN_LOW_BATTERY, d.action)
        assertTrue(d.showUserWarning)
        assertFalse(d.stopReasonThermal)
    }

    @Test
    fun lowBatteryWhileChargingIsQuiet() {
        val d = CastThermalPolicy.decide(
            input(battery = 5, charging = true)
        )
        assertEquals(CastThermalPolicy.Action.NONE, d.action)
        assertFalse(d.showUserWarning)
    }
}
