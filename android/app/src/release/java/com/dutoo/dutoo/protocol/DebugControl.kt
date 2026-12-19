package com.dutoo.dutoo.protocol

/** Release builds register no debug capabilities: `CAPS` never lists `0xFF01`. */
object DebugControl {
    fun handlers(): List<ControlCapabilityHandler> = emptyList()

    fun registry(): ControlPolicyRegistry = ControlPolicyRegistry()
}
