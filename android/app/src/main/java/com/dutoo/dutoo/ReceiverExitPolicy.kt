package com.dutoo.dutoo

/**
 * Decides whether a receiver lifecycle event should close the Mac socket.
 * Pure so unit tests cover finish / destroy / task-removed / config-change.
 */
object ReceiverExitPolicy {
    fun shouldCloseSocket(
        isFinishing: Boolean,
        isDestroyed: Boolean,
        isTaskRemoved: Boolean,
        isChangingConfigurations: Boolean
    ): Boolean {
        if (isChangingConfigurations) return false
        return isFinishing || isDestroyed || isTaskRemoved
    }
}
