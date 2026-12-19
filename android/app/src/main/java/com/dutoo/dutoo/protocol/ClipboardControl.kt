package com.dutoo.dutoo.protocol

/**
 * Builds CLIPBOARD handler + policy on top of [DebugControl] (Spec 022).
 * Consent store is per-feature (decision S3); off until the user allows.
 */
object ClipboardControl {
    @Volatile
    var sharedHandler: ClipboardHandler? = null
        private set

    fun install(
        consent: ClipboardConsentStore,
        isPinned: (ByteArray) -> Boolean,
        onIndicate: (ClipboardIndicatorEvent) -> Unit = {},
        onPromptNeeded: (ByteArray) -> Unit = {},
        onApply: (ByteArray, ClipboardCommand.Apply) -> Unit = { _, _ -> }
    ): Pair<List<ControlCapabilityHandler>, ControlPolicyRegistry> {
        val handler = ClipboardHandler(
            consent = consent,
            onIndicate = onIndicate,
            onPromptNeeded = onPromptNeeded,
            onApply = onApply
        )
        sharedHandler = handler
        val registry = DebugControl.registry()
        ClipboardHandler.registerPolicy(registry, isPinned)
        return DebugControl.handlers() + handler to registry
    }
}
