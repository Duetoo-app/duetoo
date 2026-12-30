package com.dutoo.dutoo

/**
 * Process-scoped [HostTrustBroadcaster] (Spec 020 FR-020-94).
 * Tracked layer — features register observers at startup.
 */
object AppHostTrust {
    val broadcaster = HostTrustBroadcaster()
}
