package com.dutoo.dutoo.protocol

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DeviceHubTest {

    @Test
    fun featureStartRequestRoundTripAndWireBytes() {
        val req = FeatureStartRequest(0x01020304L, DeviceHubFeature.REVERSE_CAST)
        val encoded = req.encode()
        assertArrayEquals(byteArrayOf(0x01, 0x02, 0x03, 0x04, 0x02), encoded)
        assertEquals(req, FeatureStartRequest.decode(encoded))
        assertNull(FeatureStartRequest.decode(byteArrayOf(0, 0, 0, 1)))
        assertNull(FeatureStartRequest.decode(byteArrayOf(0, 0, 0, 1, 99)))
    }

    @Test
    fun featureStartStatusRoundTripAndTruncation() {
        val status = FeatureStartStatus(
            requestId = 42L,
            feature = DeviceHubFeature.NOTIFICATIONS,
            status = FeatureStartStatusCode.AWAITING_PERMISSION,
            detail = "Approve on device"
        )
        val encoded = status.encode()
        assertEquals(status, FeatureStartStatus.decode(encoded))

        val longDetail = "é".repeat(50)
        val truncated = FeatureStartStatus(
            requestId = 7L,
            feature = DeviceHubFeature.FILE_DROP,
            status = FeatureStartStatusCode.DENIED,
            detail = longDetail
        )
        val decoded = FeatureStartStatus.decode(truncated.encode())
        assertNotNull(decoded)
        assertTrue(decoded!!.detail.toByteArray(Charsets.UTF_8).size <= FeatureStartStatus.MAX_DETAIL_BYTES)
    }

    @Test
    fun deviceTelemetryRoundTripAndWireBytes() {
        val telemetry = DeviceTelemetry(
            formFactor = DeviceFormFactor.TABLET,
            batteryPercent = 84,
            isCharging = true,
            modelName = "MatePad",
            screenWidthPx = 2560,
            screenHeightPx = 1600,
            orientation = DeviceOrientation.LANDSCAPE
        )
        val encoded = telemetry.encode()
        assertEquals(4 + 7 + 5, encoded.size)
        assertEquals(2, encoded[0].toInt() and 0xFF)
        assertEquals(84, encoded[1].toInt() and 0xFF)
        assertEquals(1, encoded[2].toInt() and 0xFF)
        assertEquals(7, encoded[3].toInt() and 0xFF)
        assertEquals(DeviceOrientation.LANDSCAPE.wireValue, encoded[encoded.size - 1].toInt() and 0xFF)
        assertEquals(telemetry, DeviceTelemetry.decode(encoded))

        // Legacy payload without display dimensions decodes cleanly
        val legacy = byteArrayOf(2, 84, 1, 3, 0x54, 0x61, 0x62)
        assertEquals(
            DeviceTelemetry(DeviceFormFactor.TABLET, 84, true, "Tab", 0, 0, DeviceOrientation.UNKNOWN),
            DeviceTelemetry.decode(legacy)
        )

        val unknownBattery = DeviceTelemetry(
            formFactor = DeviceFormFactor.PHONE,
            batteryPercent = null,
            isCharging = false,
            modelName = "",
            screenWidthPx = 1080,
            screenHeightPx = 2400,
            orientation = DeviceOrientation.PORTRAIT
        )
        assertEquals(unknownBattery, DeviceTelemetry.decode(unknownBattery.encode()))
        assertNull(DeviceTelemetry.decode(byteArrayOf(1, 101, 0, 0)))
    }

    @Test
    fun deviceHubHandlerReceivesRequestAndEmitsStatusAndTelemetry() {
        val registry = ControlPolicyRegistry()
        DeviceHubHandler.registerPolicy(registry)

        var negotiatedCalled = false
        var receivedRequest: FeatureStartRequest? = null
        val handler = DeviceHubHandler(
            onNegotiated = { negotiatedCalled = true },
            onFeatureStartRequest = { _, req -> receivedRequest = req }
        )

        val dispatcher = ControlDispatcher(
            side = ControlSide.DEVICE,
            deviceId = byteArrayOf(0x11, 0x22),
            permission = DevicePermission.CONTROL,
            registry = registry,
            handlers = listOf(handler),
            clock = { 1000L }
        )
        dispatcher.start()
        dispatcher.drainOutbound()

        val hostCaps = CapsMessage(
            listOf(
                CapabilityEntry.core(),
                CapabilityEntry(
                    id = ControlCapabilityId.DEVICE_HUB,
                    maxRevision = 1,
                    roles = CapabilityRoles.ALL
                )
            )
        )
        val capsMsg = ControlMessage(
            ControlFlags.MUST_UNDERSTAND,
            ControlCapabilityId.CORE,
            CoreMessageType.CAPS,
            0L,
            hostCaps.encode()!!
        )
        dispatcher.receive(capsMsg.encode())
        dispatcher.drainOutbound()
        assertTrue(negotiatedCalled)

        val req = FeatureStartRequest(99L, DeviceHubFeature.REVERSE_CAST)
        dispatcher.receive(DeviceHubMessages.featureStartRequest(req).encode())
        assertEquals(req, receivedRequest)

        val statusRes = handler.sendFeatureStatus(
            FeatureStartStatus(99L, DeviceHubFeature.REVERSE_CAST, FeatureStartStatusCode.AWAITING_PERMISSION)
        )
        assertEquals(ControlSendResult.Queued, statusRes)

        val telRes = handler.sendTelemetry(
            DeviceTelemetry(DeviceFormFactor.TABLET, 84, false, "MatePad Pro")
        )
        assertEquals(ControlSendResult.Queued, telRes)

        val out = dispatcher.drainOutbound()
        assertEquals(2, out.size)
        assertEquals(DeviceHubMessageType.FEATURE_START_STATUS, out[0].messageType)
        assertEquals(DeviceHubMessageType.DEVICE_TELEMETRY, out[1].messageType)
    }
}
