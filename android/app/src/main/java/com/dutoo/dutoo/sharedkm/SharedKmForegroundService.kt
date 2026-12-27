package com.dutoo.dutoo.sharedkm

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.dutoo.dutoo.MainActivity
import com.dutoo.dutoo.R

/**
 * Persistent `connectedDevice` foreground service keeping Spec 026 Shared Keyboard & Mouse
 * transparent and active even when the UI is swiped from Recents, with a 1-tap Disconnect action.
 */
class SharedKmForegroundService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_DISCONNECT -> {
                SharedKmControl.disconnectFromNotification(this)
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_STOP -> {
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
            else -> {
                ensureChannel()
                val notification = buildNotification()
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        startForeground(
                            NOTIFICATION_ID,
                            notification,
                            ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
                        )
                    } else {
                        startForeground(NOTIFICATION_ID, notification)
                    }
                } catch (e: SecurityException) {
                    android.util.Log.e("Duetoo", "SharedKmForegroundService startForeground denied", e)
                    stopSelf()
                    return START_NOT_STICKY
                }
                return START_STICKY
            }
        }
    }

    private fun ensureChannel() {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            getString(R.string.shared_km_notification_channel),
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val openPending = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val disconnectIntent = Intent(this, SharedKmForegroundService::class.java).apply {
            action = ACTION_DISCONNECT
        }
        val disconnectPending = PendingIntent.getService(
            this,
            1,
            disconnectIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(getString(R.string.shared_km_notification_title))
            .setContentText(getString(R.string.shared_km_notification_text))
            .setOngoing(true)
            .setContentIntent(openPending)
            .addAction(
                0,
                getString(R.string.shared_km_notification_disconnect),
                disconnectPending
            )
            .build()
    }

    companion object {
        private const val CHANNEL_ID = "duetoo_shared_km_v1"
        private const val NOTIFICATION_ID = 2601
        private const val ACTION_START = "com.dutoo.dutoo.sharedkm.START"
        private const val ACTION_STOP = "com.dutoo.dutoo.sharedkm.STOP"
        private const val ACTION_DISCONNECT = "com.dutoo.dutoo.sharedkm.DISCONNECT"

        fun start(context: Context) {
            val intent = Intent(context.applicationContext, SharedKmForegroundService::class.java)
                .apply { action = ACTION_START }
            runCatching {
                ContextCompat.startForegroundService(context.applicationContext, intent)
            }
        }

        fun stop(context: Context) {
            val intent = Intent(context.applicationContext, SharedKmForegroundService::class.java)
                .apply { action = ACTION_STOP }
            runCatching {
                context.applicationContext.stopService(intent)
            }
        }
    }
}
