@file:Suppress("CyclomaticComplexMethod", "ReturnCount")

package com.dutoo.dutoo.notifications

import com.dutoo.dutoo.protocol.NotificationCategory
import com.dutoo.dutoo.protocol.NotificationContentMode
import com.dutoo.dutoo.protocol.NotificationPostFlags

/** Content-free drop reasons for counters (FR-023-10 / FR-023-60). */
enum class DropReason {
    GATE_CLOSED,
    SYSTEM_EXCLUSION,
    ONGOING,
    FOREGROUND_SERVICE,
    GROUP_SUMMARY,
    LOCAL_ONLY,
    CATEGORY,
    SILENT,
    APP_FILTER,
    SECRET,
    RATE_LIMIT,
    DUPLICATE
}

data class ForwardPayload(
    val key: String,
    val packageName: String,
    val title: String,
    val text: String,
    val postedAtMs: Long,
    val flags: Int,
    val category: Int,
    val conversation: Boolean
)

sealed class ForwardDecision {
    data class Forward(val payload: ForwardPayload) : ForwardDecision()
    data class Drop(val reason: DropReason) : ForwardDecision()
}

/**
 * Gate inputs checked before any mapped content is required (FR-023-02).
 * [featureEnabled] is the per-Mac master switch; access/channel/capability/sink are session flags.
 */
data class ForwardGate(
    val featureEnabled: Boolean = false,
    val accessActive: Boolean = false,
    val channelReady: Boolean = false,
    val capabilityEnabled: Boolean = false,
    val sinkOn: Boolean = false
) {
    val isOpen: Boolean
        get() = featureEnabled && accessActive && channelReady && capabilityEnabled && sinkOn
}

/**
 * Spec 023 §3.3 pipeline. First match wins. Gate can be evaluated without a snapshot.
 */
object NotificationForwardPolicy {
    private val EXCLUDED_PACKAGES = setOf("android", "com.android.systemui")
    private val EXCLUDED_CATEGORIES = setOf(
        NotificationAndroidCategory.PROGRESS,
        NotificationAndroidCategory.TRANSPORT,
        NotificationAndroidCategory.SERVICE,
        NotificationAndroidCategory.SYSTEM,
        NotificationAndroidCategory.STATUS
    )

    const val GENERIC_PRIVATE_TITLE = ""
    const val GENERIC_PRIVATE_TEXT = "Notification"

    /** Gate-only check — no notification content required. */
    fun evaluateGate(gate: ForwardGate): ForwardDecision {
        if (!gate.isOpen) return ForwardDecision.Drop(DropReason.GATE_CLOSED)
        return ForwardDecision.Forward(
            ForwardPayload("", "", "", "", 0L, 0, NotificationCategory.OTHER, false)
        )
    }

    fun evaluate(
        gate: ForwardGate,
        snapshot: NotificationSnapshot,
        settings: NotificationHostSettings
    ): ForwardDecision {
        if (!gate.isOpen) return ForwardDecision.Drop(DropReason.GATE_CLOSED)

        if (snapshot.ownPackage || snapshot.packageName in EXCLUDED_PACKAGES) {
            return ForwardDecision.Drop(DropReason.SYSTEM_EXCLUSION)
        }

        when {
            snapshot.ongoing -> return ForwardDecision.Drop(DropReason.ONGOING)
            snapshot.fgs -> return ForwardDecision.Drop(DropReason.FOREGROUND_SERVICE)
            snapshot.groupSummary -> return ForwardDecision.Drop(DropReason.GROUP_SUMMARY)
            snapshot.localOnly -> return ForwardDecision.Drop(DropReason.LOCAL_ONLY)
        }

        val category = snapshot.category
        if (category != null && category in EXCLUDED_CATEGORIES) {
            return ForwardDecision.Drop(DropReason.CATEGORY)
        }

        var flags = 0
        val silent = snapshot.importance <= NotificationImportance.LOW
        if (silent) {
            if (!settings.includeSilent) return ForwardDecision.Drop(DropReason.SILENT)
            flags = flags or NotificationPostFlags.SILENT
        }

        if (!settings.filter.allows(snapshot.packageName)) {
            return ForwardDecision.Drop(DropReason.APP_FILTER)
        }

        var title = snapshot.title
        var text = snapshot.text

        when (snapshot.visibility) {
            NotificationVisibility.SECRET -> return ForwardDecision.Drop(DropReason.SECRET)
            NotificationVisibility.PRIVATE -> {
                if (settings.hidePrivate) {
                    title = snapshot.publicTitle ?: GENERIC_PRIVATE_TITLE
                    text = snapshot.publicText ?: GENERIC_PRIVATE_TEXT
                    flags = flags or NotificationPostFlags.REDACTED
                }
            }
        }

        if (settings.contentMode == NotificationContentMode.APP_NAME_ONLY) {
            title = ""
            text = ""
            flags = flags or NotificationPostFlags.REDACTED
        }

        if (snapshot.conversation) {
            flags = flags or NotificationPostFlags.CONVERSATION
        }

        return ForwardDecision.Forward(
            ForwardPayload(
                key = snapshot.key,
                packageName = snapshot.packageName,
                title = title,
                text = text,
                postedAtMs = snapshot.postedAtMs,
                flags = flags,
                category = mapCategory(category),
                conversation = snapshot.conversation
            )
        )
    }

    private fun mapCategory(category: String?): Int = when (category) {
        NotificationAndroidCategory.MESSAGE -> NotificationCategory.MESSAGE
        NotificationAndroidCategory.EMAIL -> NotificationCategory.EMAIL
        NotificationAndroidCategory.CALL -> NotificationCategory.CALL
        NotificationAndroidCategory.ALARM,
        NotificationAndroidCategory.EVENT,
        NotificationAndroidCategory.REMINDER -> NotificationCategory.REMINDER
        NotificationAndroidCategory.SOCIAL -> NotificationCategory.SOCIAL
        else -> NotificationCategory.OTHER
    }
}
