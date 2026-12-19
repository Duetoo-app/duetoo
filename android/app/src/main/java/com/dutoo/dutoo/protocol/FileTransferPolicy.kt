package com.dutoo.dutoo.protocol

/** 029 policy seam for `FILE_TRANSFER` (Spec 021 section 7.4). */
class FileTransferPolicy(private val settings: FileTransferSettings) : ControlFeaturePolicy {
    override fun allows(direction: ControlPolicyDirection, deviceId: ByteArray, permission: Int): Boolean =
        settings.isEnabled(deviceId)

    companion object {
        fun register(registry: ControlPolicyRegistry, settings: FileTransferSettings) {
            registry.register(ControlCapabilityId.FILE_TRANSFER, FileTransferPolicy(settings))
        }
    }
}
