package com.dutoo.dutoo.notifications

import android.content.ComponentName
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import com.dutoo.dutoo.protocol.NotificationControl

/**
 * Thin adapter: gate check BEFORE reading content (FR-023-02). Mapping stays minimal.
 */
class DuetooNotificationListenerService : NotificationListenerService() {
    override fun onListenerConnected() {
        NotificationControl.getOrCreateBridge().updateAccess(ListenerAccessState.Active)
    }

    override fun onListenerDisconnected() {
        val bridge = NotificationControl.bridge() ?: return
        val decision = ListenerAccessMachine.onListenerDisconnected(
            ListenerAccessState.Active,
            featureEnabled = true,
            accessGranted = true
        )
        bridge.updateAccess(decision.state)
        if (decision.shouldRequestRebind) {
            requestRebind(ComponentName(this, DuetooNotificationListenerService::class.java))
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val bridge = NotificationControl.bridge() ?: return
        // FR-023-02: discard before reading any content when the gate is closed.
        if (!bridge.canReadContent()) return
        bridge.onPosted(StatusBarNotificationMapper.map(sbn, packageName))
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val bridge = NotificationControl.bridge() ?: return
        if (!bridge.canReadContent()) return
        bridge.onRemoved(sbn.key)
    }
}

/** Maps framework SBN → plain [NotificationSnapshot]. Branching stays in the gated policy. */
internal object StatusBarNotificationMapper {
    fun map(sbn: StatusBarNotification, ownPackage: String): NotificationSnapshot {
        val n = sbn.notification
        val extras = n.extras
        val title = extras?.getCharSequence("android.title")?.toString().orEmpty()
        val text = extras?.getCharSequence("android.text")?.toString().orEmpty()
        val publicVersion = n.publicVersion
        val publicTitle = publicVersion?.extras?.getCharSequence("android.title")?.toString()
        val publicText = publicVersion?.extras?.getCharSequence("android.text")?.toString()
        val flags = n.flags
        return NotificationSnapshot(
            key = sbn.key,
            packageName = sbn.packageName.orEmpty(),
            title = title,
            text = text,
            flags = flags,
            category = n.category,
            importance = sbn.notification.channelId?.let { 3 } ?: 3,
            visibility = n.visibility,
            publicTitle = publicTitle,
            publicText = publicText,
            postedAtMs = sbn.postTime,
            ongoing = flags and android.app.Notification.FLAG_ONGOING_EVENT != 0,
            fgs = flags and android.app.Notification.FLAG_FOREGROUND_SERVICE != 0,
            groupSummary = flags and android.app.Notification.FLAG_GROUP_SUMMARY != 0,
            localOnly = flags and android.app.Notification.FLAG_LOCAL_ONLY != 0,
            ownPackage = sbn.packageName == ownPackage,
            conversation = false
        )
    }
}
