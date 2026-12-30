package com.dutoo.dutoo

/** Host-agnostic status copy for auto-connect (FR-020-51). */
object AutoConnectCopy {
    fun lookingFor(name: String): String = "Looking for $name…"

    fun connectingTo(name: String): String = "Connecting to $name…"

    fun notNearby(name: String): String = "$name is not nearby"

    const val PAUSED = "Paused. Tap Connect to resume."

    fun needsPairing(name: String): String = "$name needs to be paired again"

    const val IDENTITY_MISMATCH = "This is not the host you paired with"

    const val RECONNECTING = "Reconnecting…"

    fun firstPairNotice(name: String): String =
        "This tablet will connect to $name automatically. " +
            "You can turn this off in Saved hosts."
}
