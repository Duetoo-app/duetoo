package com.dutoo.dutoo.notifications

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.util.Log
import com.dutoo.dutoo.protocol.NotificationControl

/**
 * Ensures Android binds [DuetooNotificationListenerService] when access is already
 * granted in system settings (for example after an app update, force-stop, or OEM kill).
 */
object NotificationListenerRebind {
    private const val TAG = "DuetooNotifSvc"
    private const val ENABLED_LISTENERS_KEY = "enabled_notification_listeners"

    fun isAccessGranted(context: Context): Boolean {
        val appContext = context.applicationContext
        val component = ComponentName(appContext, DuetooNotificationListenerService::class.java)
        return Settings.Secure.getString(appContext.contentResolver, ENABLED_LISTENERS_KEY)
            .orEmpty()
            .split(':')
            .any { entry ->
                entry == component.flattenToString() || entry == component.flattenToShortString()
            }
    }

    fun ensureBoundIfGranted(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
        val bridge = NotificationControl.getOrCreateBridge()
        if (bridge.gate().accessActive) return
        val appContext = context.applicationContext
        val component = ComponentName(appContext, DuetooNotificationListenerService::class.java)
        if (!isAccessGranted(appContext)) return
        try {
            val pm = appContext.packageManager
            pm.setComponentEnabledSetting(
                component,
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP
            )
            pm.setComponentEnabledSetting(
                component,
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP
            )
            NotificationListenerService.requestRebind(component)
            Log.i(TAG, "toggled component and requested rebind for enabled listener")
        } catch (e: SecurityException) {
            Log.w(TAG, "rebind failed", e)
        } catch (e: IllegalArgumentException) {
            Log.w(TAG, "rebind failed", e)
        }
    }
}
