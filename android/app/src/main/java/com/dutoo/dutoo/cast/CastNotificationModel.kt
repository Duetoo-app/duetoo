package com.dutoo.dutoo.cast

/**
 * Pure notification content for an active cast (Spec 024 §3.6.9 / T-24-20).
 */
object CastNotificationModel {
    const val CHANNEL_ID: String = "screen_sharing"
    const val CHANNEL_NAME: String = "Screen sharing"
    const val NOTIFICATION_ID: Int = 2401
    const val ACTION_STOP: String = "com.dutoo.dutoo.cast.STOP"
    const val ACTION_PAUSE: String = "com.dutoo.dutoo.cast.PAUSE"
    const val ACTION_RESUME: String = "com.dutoo.dutoo.cast.RESUME"
    const val POST_NOTIFICATIONS_API: Int = 33

    data class Content(
        val channelId: String,
        val notificationId: Int,
        val title: String,
        val text: String,
        val ongoing: Boolean,
        val autoCancel: Boolean,
        val showOnLockScreen: Boolean,
        val actions: List<Action>
    )

    data class Action(
        val actionId: String,
        val label: String
    )

    data class PermissionPlan(
        val needsRuntimePermission: Boolean,
        val denialBlocksCast: Boolean
    )

    fun content(macName: String, paused: Boolean): Content {
        val host = macName.ifBlank { "Mac" }
        val pauseAction = if (paused) {
            Action(ACTION_RESUME, "Resume")
        } else {
            Action(ACTION_PAUSE, "Pause")
        }
        return Content(
            channelId = CHANNEL_ID,
            notificationId = NOTIFICATION_ID,
            title = "Sharing this screen with $host",
            text = if (paused) "Paused" else "Sharing screen",
            ongoing = true,
            autoCancel = false,
            showOnLockScreen = true,
            actions = listOf(
                Action(ACTION_STOP, "Stop"),
                pauseAction
            )
        )
    }

    fun channelName(): String = CHANNEL_NAME

    /**
     * API 33+ needs POST_NOTIFICATIONS. Denial does not block the cast
     * (Decision O-6 default): the system indicator still shows.
     */
    fun permissionPlan(apiLevel: Int): PermissionPlan {
        return PermissionPlan(
            needsRuntimePermission = apiLevel >= POST_NOTIFICATIONS_API,
            denialBlocksCast = false
        )
    }
}
