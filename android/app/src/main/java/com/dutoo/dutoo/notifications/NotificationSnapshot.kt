package com.dutoo.dutoo.notifications

/**
 * Plain snapshot of a status-bar notification for the gated filter pipeline.
 * Produced by a thin Android mapper; contains no framework types.
 */
data class NotificationSnapshot(
    val key: String,
    val packageName: String,
    val title: String,
    val text: String,
    val flags: Int = 0,
    val category: String? = null,
    val importance: Int = NotificationImportance.DEFAULT,
    val visibility: Int = NotificationVisibility.PUBLIC,
    val publicTitle: String? = null,
    val publicText: String? = null,
    val postedAtMs: Long,
    val ongoing: Boolean = false,
    val fgs: Boolean = false,
    val groupSummary: Boolean = false,
    val localOnly: Boolean = false,
    val ownPackage: Boolean = false,
    val conversation: Boolean = false
)

/** Android-compatible importance levels (no framework dependency). */
object NotificationImportance {
    const val NONE = 0
    const val MIN = 1
    const val LOW = 2
    const val DEFAULT = 3
    const val HIGH = 4
    const val MAX = 5
}

/** Android-compatible visibility levels. */
object NotificationVisibility {
    const val SECRET = -1
    const val PRIVATE = 0
    const val PUBLIC = 1
}

/** Android category string constants used by the forward policy. */
object NotificationAndroidCategory {
    const val PROGRESS = "progress"
    const val TRANSPORT = "transport"
    const val SERVICE = "service"
    const val SYSTEM = "system"
    const val STATUS = "status"
    const val MESSAGE = "msg"
    const val EMAIL = "email"
    const val CALL = "call"
    const val ALARM = "alarm"
    const val EVENT = "event"
    const val REMINDER = "reminder"
    const val SOCIAL = "social"
}
