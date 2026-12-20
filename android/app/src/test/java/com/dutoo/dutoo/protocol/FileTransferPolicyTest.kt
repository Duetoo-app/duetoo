package com.dutoo.dutoo.protocol

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FileTransferPolicyTest {
    @Test
    fun defaultOnAndToggle() {
        val store = InMemoryFileTransferSettingsStore()
        val record = TrustRecord(
            deviceId = byteArrayOf(1),
            devicePub = ByteArray(65) { 1 },
            name = "t",
            permission = DevicePermission.CONTROL,
            createdAt = 10
        )
        val settings = FileTransferSettings(store) { record }
        val device = byteArrayOf(1)
        assertTrue(settings.isEnabled(device))
        settings.setEnabled(false, device, TrustEpoch(10))
        assertFalse(settings.isEnabled(device))

        val registry = ControlPolicyRegistry()
        FileTransferPolicy.register(registry, settings)
        assertFalse(
            registry.allows(
                ControlCapabilityId.FILE_TRANSFER,
                ControlPolicyDirection.INBOUND,
                device,
                DevicePermission.VIEW_ONLY
            )
        )
        settings.setEnabled(true, device, TrustEpoch(10))
        assertTrue(
            registry.allows(
                ControlCapabilityId.FILE_TRANSFER,
                ControlPolicyDirection.OUTBOUND,
                device,
                DevicePermission.VIEW_ONLY
            )
        )
    }

    @Test
    fun staleEpochTreatedAsUnsetDefaultOn() {
        val store = InMemoryFileTransferSettingsStore()
        val record = TrustRecord(
            deviceId = byteArrayOf(1),
            devicePub = ByteArray(65) { 1 },
            name = "t",
            permission = DevicePermission.CONTROL,
            createdAt = 99
        )
        val settings = FileTransferSettings(store) { record }
        val device = byteArrayOf(1)
        settings.setEnabled(false, device, TrustEpoch(10))
        assertTrue(settings.isEnabled(device))
    }
}
