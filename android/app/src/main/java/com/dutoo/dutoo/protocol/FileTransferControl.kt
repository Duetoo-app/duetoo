package com.dutoo.dutoo.protocol

/**
 * Policy registration and optional handler slot for file transfer.
 * [handler] is wired when DisplayActivity (or tests) supplies platform sinks.
 */
object FileTransferControl {
    private val defaultStore = InMemoryFileTransferSettingsStore()
    var settings: FileTransferSettings = FileTransferSettings(defaultStore)

    var handler: FileTransferHandler? = null

    /** Seals and writes pending control frames after async consent / offer mutations. */
    @Volatile
    var pendingFlusher: (() -> Unit)? = null

    fun registerPolicy(registry: ControlPolicyRegistry) {
        FileTransferPolicy.register(registry, settings)
    }

    fun handlers(): List<ControlCapabilityHandler> = listOfNotNull(handler)

    fun flushPending() {
        pendingFlusher?.invoke()
    }
}
