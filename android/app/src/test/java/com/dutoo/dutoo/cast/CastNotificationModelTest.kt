package com.dutoo.dutoo.cast

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-24-20 — notification model. */
class CastNotificationModelTest {

    @Test
    fun contentIncludesMacNameAndActions() {
        val live = CastNotificationModel.content("Studio Mac", paused = false)
        assertEquals(CastNotificationModel.CHANNEL_ID, live.channelId)
        assertEquals(CastNotificationModel.NOTIFICATION_ID, live.notificationId)
        assertEquals(
            "Sharing this screen with Studio Mac",
            live.title
        )
        assertTrue(live.ongoing)
        assertFalse(live.autoCancel)
        assertTrue(live.showOnLockScreen)
        assertEquals(2, live.actions.size)
        assertEquals(CastNotificationModel.ACTION_STOP, live.actions[0].actionId)
        assertEquals("Stop", live.actions[0].label)
        assertEquals(CastNotificationModel.ACTION_PAUSE, live.actions[1].actionId)
    }

    @Test
    fun pausedSwapsToResume() {
        val paused = CastNotificationModel.content("Mac", paused = true)
        assertEquals("Paused", paused.text)
        assertEquals(
            CastNotificationModel.ACTION_RESUME,
            paused.actions[1].actionId
        )
    }

    @Test
    fun channelNameStable() {
        assertEquals("Screen sharing", CastNotificationModel.channelName())
    }

    @Test
    fun api33PermissionPaths() {
        val old = CastNotificationModel.permissionPlan(32)
        assertFalse(old.needsRuntimePermission)
        val api33 = CastNotificationModel.permissionPlan(33)
        assertTrue(api33.needsRuntimePermission)
        assertFalse(api33.denialBlocksCast)
    }
}
