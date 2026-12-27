package com.dutoo.dutoo.protocol

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class WebcamTest {
    @Test
    fun messagesRoundTripAndRejectInvalidBytes() {
        assertEquals(WebcamFacing.FRONT, WebcamFacing.REAR.toggled())
        assertEquals(WebcamFacing.REAR, WebcamFacing.FRONT.toggled())

        val req = WebcamRequest(WebcamFacing.REAR, 1920, 1080, 30, false, 3)
        assertEquals(req, WebcamRequest.decode(req.encode()))
        assertNull(WebcamRequest.decode(byteArrayOf(0, 1)))
        assertNull(WebcamRequest.decode(byteArrayOf(9, 0, 0, 0, 0, 30, 0, 1)))

        val acc = WebcamAccept(WebcamCodec.AVC, 1920, 1080, 30, 90, false)
        assertEquals(acc, WebcamAccept.decode(acc.encode()))
        assertNull(WebcamAccept.decode(byteArrayOf(1, 2)))
        assertNull(WebcamAccept.decode(byteArrayOf(9, 0, 0, 0, 0, 30, 0, 0, 0)))

        val dec = WebcamDecline(WebcamDeclineReason.CAMERA_BUSY)
        assertEquals(dec, WebcamDecline.decode(dec.encode()))
        assertNull(WebcamDecline.decode(ByteArray(0)))
        assertNull(WebcamDecline.decode(byteArrayOf(0x7F)))

        val cfg = WebcamConfig(WebcamFacing.FRONT, true, 150, WebcamOrientationLock.LANDSCAPE)
        assertEquals(cfg, WebcamConfig.decode(cfg.encode()))
        assertNull(WebcamConfig.decode(byteArrayOf(1)))
        assertNull(WebcamConfig.decode(byteArrayOf(1, 0, 0, 100, 0x7F)))

        val vid = WebcamVideoFrame(1L, 1000L, true, byteArrayOf(0, 0, 0, 1, 0x67))
        assertEquals(vid, WebcamVideoFrame.decode(vid.encode()))
        assertEquals(vid.hashCode(), WebcamVideoFrame.decode(vid.encode())!!.hashCode())
        assertNull(WebcamVideoFrame.decode(byteArrayOf(1, 2, 3)))

        val aud = WebcamAudioFrame(2L, 20L, byteArrayOf(0xFC.toByte(), 0xFF.toByte()))
        assertEquals(aud, WebcamAudioFrame.decode(aud.encode()))
        assertEquals(aud.hashCode(), WebcamAudioFrame.decode(aud.encode())!!.hashCode())
        assertNull(WebcamAudioFrame.decode(byteArrayOf(1, 2)))

        val stop = WebcamStop(WebcamStopReason.USER)
        assertEquals(stop, WebcamStop.decode(stop.encode()))
        assertNull(WebcamStop.decode(ByteArray(0)))
        assertNull(WebcamStop.decode(byteArrayOf(0x7F)))

        WebcamFacing.values().forEach { assertEquals(it, WebcamFacing.fromCode(it.code)) }
        WebcamCodec.values().forEach { assertEquals(it, WebcamCodec.fromCode(it.code)) }
        WebcamDeclineReason.values().forEach { assertEquals(it, WebcamDeclineReason.fromCode(it.code)) }
        WebcamStopReason.values().forEach { assertEquals(it, WebcamStopReason.fromCode(it.code)) }
        WebcamOrientationLock.values().forEach { assertEquals(it, WebcamOrientationLock.fromCode(it.code)) }
    }

    @Test
    fun consentStoreDefaultsFalseAndClears() {
        val store = InMemoryWebcamConsentStore()
        val host = byteArrayOf(0x0A, 0x0B, 0x0C)
        assertFalse(store.alwaysAllow(host))
        store.setAlwaysAllow(host, true)
        assertTrue(store.alwaysAllow(host))
        store.clear(host)
        assertFalse(store.alwaysAllow(host))
    }

    @Test
    fun handlerDispatchesRequestsConfigStopAndSendsFrames() {
        val counts = IntArray(4)
        val delegate = object : WebcamDeviceDelegate {
            override fun onCameraRequested(hostId: ByteArray, request: WebcamRequest) { counts[0]++ }
            override fun onConfigChanged(config: WebcamConfig) { counts[1]++ }
            override fun onRemoteStop(reason: WebcamStopReason) { counts[2]++ }
            override fun onSessionClosed() { counts[3]++ }
        }
        val handler = WebcamHandler(delegate)
        val ctx = RecordingControlContext()
        val registry = ControlPolicyRegistry()
        WebcamHandler.registerPolicy(registry)
        assertTrue(
            registry.allows(
                ControlCapabilityId.WEBCAM_MIC,
                ControlPolicyDirection.INBOUND,
                ByteArray(16),
                DevicePermission.VIEW_ONLY
            )
        )
        assertFalse(handler.sendStop(WebcamStopReason.USER))
        handler.sessionDidNegotiate(
            NegotiatedCapability(ControlCapabilityId.WEBCAM_MIC, 1, true, true, ByteArray(0)),
            ctx
        )
        handler.handle(
            ControlMessage(
                0,
                ControlCapabilityId.WEBCAM_MIC,
                WebcamMessageType.CAM_REQUEST,
                0L,
                WebcamRequest().encode()
            ),
            ctx
        )
        handler.handle(
            ControlMessage(
                0,
                ControlCapabilityId.WEBCAM_MIC,
                WebcamMessageType.CAM_CONFIG,
                0L,
                WebcamConfig(WebcamFacing.FRONT, true).encode()
            ),
            ctx
        )
        handler.handle(
            ControlMessage(
                0,
                ControlCapabilityId.WEBCAM_MIC,
                WebcamMessageType.CAM_STOP,
                0L,
                WebcamStop(WebcamStopReason.USER).encode()
            ),
            ctx
        )
        assertEquals(1, counts[0])
        assertEquals(1, counts[1])
        assertEquals(1, counts[2])
        assertTrue(handler.sendAccept(WebcamAccept(WebcamCodec.AVC, 1920, 1080, 30, 0)))
        assertTrue(handler.sendDecline(WebcamDeclineReason.CAMERA_BUSY))
        assertTrue(handler.sendVideoFrame(WebcamVideoFrame(1L, 10L, true, byteArrayOf(1, 2))))
        assertTrue(handler.sendAudioFrame(WebcamAudioFrame(1L, 20L, byteArrayOf(3, 4))))
        assertTrue(handler.sendStop(WebcamStopReason.USER))
        assertEquals(
            ControlHandleOutcome.UNSUPPORTED_TYPE,
            handler.handle(ControlMessage(0, 0x9999, 1, 0L, ByteArray(0)), ctx)
        )
        assertEquals(
            ControlHandleOutcome.UNSUPPORTED_TYPE,
            handler.handle(ControlMessage(0, ControlCapabilityId.WEBCAM_MIC, 0x99, 0L, ByteArray(0)), ctx)
        )
        handler.streamDidReset(2L, 0, ControlStreamOrigin.LOCAL)
        handler.stateDidChange(ControlStateChange.Policy(true), ctx)
        handler.sessionDidClose(ControlCloseReason.UserDisconnect)
        assertEquals(1, counts[3])
    }

    @Test
    fun sharedFixtureMessagesDecodeAndRoundTrip() {
        val fixture = loadFixtureFile("webcam-mic-v1.json")
        val root = JSONObject(fixture.readText())
        val messages = root.getJSONArray("messages")
        assertTrue(messages.length() >= 7)
        for (i in 0 until messages.length()) {
            val row = messages.getJSONObject(i)
            val name = row.getString("name")
            val decoded = ControlMessage.decode(hexToBytes(row.getString("hex"))) as ControlMessageDecode.Message
            assertEquals(name, ControlCapabilityId.WEBCAM_MIC, decoded.message.capabilityId)
            assertEquals(name, row.getInt("messageType"), decoded.message.messageType)
            val expected = row.getJSONObject("expected")
            when (decoded.message.messageType) {
                WebcamMessageType.CAM_REQUEST -> {
                    val req = WebcamRequest.decode(decoded.message.body)!!
                    assertEquals(name, expected.getInt("width"), req.width)
                    assertTrue(name, req.encode().contentEquals(decoded.message.body))
                }
                WebcamMessageType.CAM_ACCEPT -> {
                    val acc = WebcamAccept.decode(decoded.message.body)!!
                    assertEquals(name, expected.getInt("rotation"), acc.rotation)
                    assertTrue(name, acc.encode().contentEquals(decoded.message.body))
                }
                WebcamMessageType.CAM_DECLINE -> {
                    val dec = WebcamDecline.decode(decoded.message.body)!!
                    assertEquals(name, expected.getInt("reason"), dec.reason.code)
                    assertTrue(name, dec.encode().contentEquals(decoded.message.body))
                }
                WebcamMessageType.CAM_CONFIG -> {
                    val cfg = WebcamConfig.decode(decoded.message.body)!!
                    assertEquals(name, expected.getBoolean("torch"), cfg.torch)
                    assertTrue(name, cfg.encode().contentEquals(decoded.message.body))
                }
                WebcamMessageType.CAM_VIDEO_FRAME -> {
                    val vid = WebcamVideoFrame.decode(decoded.message.body)!!
                    assertEquals(name, expected.getBoolean("isKeyframe"), vid.isKeyframe)
                    assertTrue(name, vid.encode().contentEquals(decoded.message.body))
                }
                WebcamMessageType.CAM_AUDIO_FRAME -> {
                    val aud = WebcamAudioFrame.decode(decoded.message.body)!!
                    assertEquals(name, expected.getLong("ptsMs"), aud.ptsMs)
                    assertTrue(name, aud.encode().contentEquals(decoded.message.body))
                }
                WebcamMessageType.CAM_STOP -> {
                    val stop = WebcamStop.decode(decoded.message.body)!!
                    assertEquals(name, expected.getInt("reason"), stop.reason.code)
                    assertTrue(name, stop.encode().contentEquals(decoded.message.body))
                }
            }
        }
    }

    private fun loadFixtureFile(name: String): File {
        var dir: File? = File(System.getProperty("user.dir") ?: ".")
        repeat(8) {
            val candidate = File(dir, "protocol/fixtures/$name")
            if (candidate.exists()) return candidate
            dir = dir?.parentFile
        }
        val alt = File("../../protocol/fixtures/$name")
        assertTrue("fixture $name not found", alt.exists())
        return alt
    }

    private fun hexToBytes(hex: String): ByteArray =
        ByteArray(hex.length / 2) { i ->
            hex.substring(i * 2, i * 2 + 2).toInt(16).toByte()
        }
}
