package com.dutoo.dutoo.protocol

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Test
import java.io.File

class DisplayModeFixtureTest {
    @Test
    fun displayModeVectors_byteExact() {
        val json = loadFixture()
        assertEquals(12, json.getJSONObject("types").getInt("DISPLAY_MODE"))
        assertEquals(0, json.getJSONObject("modes").getInt("mirror"))
        assertEquals(1, json.getJSONObject("modes").getInt("extend"))

        val payloads = json.getJSONObject("payloads")
        val frames = json.getJSONObject("frames")

        val mirrorPayload = AuthFrames.DisplayModeNotify(AuthFrames.DisplayMode.MIRROR).encode()
        assertEquals(payloads.getString("DISPLAY_MODE_MIRROR"), mirrorPayload.toHex())
        val extendPayload = AuthFrames.DisplayModeNotify(AuthFrames.DisplayMode.EXTEND).encode()
        assertEquals(payloads.getString("DISPLAY_MODE_EXTEND"), extendPayload.toHex())

        assertEquals(
            frames.getString("DISPLAY_MODE_MIRROR"),
            AuthFrames.encodeDisplayMode(AuthFrames.DisplayMode.MIRROR).toHex()
        )
        assertEquals(
            frames.getString("DISPLAY_MODE_EXTEND"),
            AuthFrames.encodeDisplayMode(AuthFrames.DisplayMode.EXTEND).toHex()
        )

        val decodedMirror = AuthFrames.decode(
            frames.getString("DISPLAY_MODE_MIRROR").hexToBytes()
        ) as AuthFrames.Decode.Ok
        assertEquals(AuthFrames.Type.DISPLAY_MODE, decodedMirror.frame.type)
        assertNotNull(AuthFrames.DisplayModeNotify.decode(decodedMirror.frame.payload))
        assertEquals(
            AuthFrames.DisplayMode.MIRROR,
            AuthFrames.DisplayModeNotify.decode(decodedMirror.frame.payload)!!.mode
        )
    }

    private fun loadFixture(): JSONObject {
        var dir = File(System.getProperty("user.dir") ?: ".")
        repeat(8) {
            val candidate = File(dir, "protocol/fixtures/display-mode-v1.json")
            if (candidate.exists()) return JSONObject(candidate.readText())
            dir = dir.parentFile ?: return@repeat
        }
        val alt = File("../../protocol/fixtures/display-mode-v1.json")
        require(alt.exists()) { "display-mode-v1.json not found" }
        return JSONObject(alt.readText())
    }

    private fun ByteArray.toHex(): String =
        joinToString("") { b -> "%02x".format(b) }

    private fun String.hexToBytes(): ByteArray {
        require(length % 2 == 0)
        return ByteArray(length / 2) { i ->
            substring(i * 2, i * 2 + 2).toInt(16).toByte()
        }
    }
}
