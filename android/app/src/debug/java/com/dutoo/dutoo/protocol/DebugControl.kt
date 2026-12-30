package com.dutoo.dutoo.protocol

/** Debug builds register the sink so hardware checks can exercise the channel. */
object DebugControl {
    fun handlers(): List<ControlCapabilityHandler> = listOf(DebugSinkHandler())

    fun registry(): ControlPolicyRegistry = ControlPolicyRegistry().also(DebugSinkHandler::registerPolicy)
}
