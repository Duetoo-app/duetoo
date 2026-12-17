package com.dutoo.dutoo

/**
 * Decides whether a receiver lifecycle event should close the Mac socket.
 * Destroy always closes — Activity recreation must not leak the old socket
 * (manifest only handles a subset of configChanges).
 */
object ReceiverExitPolicy {
    fun shouldCloseSocket(
        isFinishing: Boolean,
        isDestroyed: Boolean,
        isTaskRemoved: Boolean = false,
        @Suppress("UNUSED_PARAMETER") isChangingConfigurations: Boolean = false
    ): Boolean {
        // isChangingConfigurations is intentionally ignored: onDestroy must
        // always close so a recreated Activity does not leave a second socket.
        if (isDestroyed) return true
        return isFinishing || isTaskRemoved
    }

    fun uiDismissed(isFinishing: Boolean, isTaskRemoved: Boolean): Boolean = false
}
