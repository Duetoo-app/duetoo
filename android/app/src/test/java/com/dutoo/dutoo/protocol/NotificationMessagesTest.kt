@file:Suppress("LongMethod")

package com.dutoo.dutoo.protocol

import org.json.JSONObject
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** T-23-01 / T-23-02: codecs + shared fixture round-trip. */
class NotificationMessagesTest {
    @Test
    fun params_tlv_roundTrip_and_unknownTagIgnored() {
        val fixture = loadFixture()
        val params = fixture.getJSONArray("params")
        for (i in 0 until params.length()) {
            val row = params.getJSONObject(i)
            val hex = row.getString("hex")
            val bytes = hex.hexToBytes()
            if (row.optBoolean("reject", false)) {
                assertNull(row.getString("name"), NotificationParams.decode(bytes))
                continue
            }
            val decoded = NotificationParams.decode(bytes)
            assertNotNull(row.getString("name"), decoded)
            assertEquals(row.getInt("flags"), decoded!!.flags)
            if (row.isNull("maxIconBytes")) {
                assertNull(decoded.maxIconBytes)
            } else {
                assertEquals(row.getInt("maxIconBytes"), decoded.maxIconBytes)
            }
        }
    }

    @Test
    fun messages_fixture_decode_and_reencode() {
        val fixture = loadFixture()
        val messages = fixture.getJSONArray("messages")
        for (i in 0 until messages.length()) {
            val row = messages.getJSONObject(i)
            val type = row.getInt("type")
            val bytes = row.getString("hex").hexToBytes()
            when (type) {
                NotificationMessageType.SOURCE_STATE -> {
                    val body = NotificationMessages.decodeSourceState(bytes)!!
                    val fields = row.getJSONObject("fields")
                    assertEquals(fields.getInt("state"), body.state)
                    assertEquals(fields.getInt("contentMode"), body.contentMode)
                    val encoded = NotificationMessages.encodeSourceState(
                        body.state,
                        body.contentMode,
                        body.flags
                    )
                    assertTrue(bytes.startsWith(encoded))
                }
                NotificationMessageType.SINK_STATE -> {
                    val body = NotificationMessages.decodeSinkState(bytes)!!
                    val fields = row.getJSONObject("fields")
                    assertEquals(fields.getInt("state"), body.state)
                    assertEquals(fields.getInt("flags"), body.flags)
                    assertArrayEquals(
                        bytes.copyOf(2),
                        NotificationMessages.encodeSinkState(body.state, body.flags)
                    )
                }
                NotificationMessageType.APP_INFO -> {
                    val body = NotificationMessages.decodeAppInfo(bytes)!!
                    val fields = row.getJSONObject("fields")
                    assertEquals(fields.getInt("appId"), body.appId)
                    assertEquals(fields.getString("packageName"), body.packageName)
                    assertEquals(fields.getString("label"), body.label)
                    assertEquals(fields.getString("iconHashHex"), body.iconHash.toHex())
                    assertArrayEquals(
                        bytes,
                        NotificationMessages.encodeAppInfo(
                            body.appId,
                            body.iconHash,
                            body.packageName,
                            body.label
                        )
                    )
                }
                NotificationMessageType.ICON_REQUEST -> {
                    val body = NotificationMessages.decodeIconRequest(bytes)!!
                    assertArrayEquals(
                        bytes,
                        NotificationMessages.encodeIconRequest(body.appId, body.iconHash)
                    )
                }
                NotificationMessageType.ICON_DATA -> {
                    val body = NotificationMessages.decodeIconData(bytes)!!
                    assertArrayEquals(
                        bytes,
                        NotificationMessages.encodeIconData(
                            body.appId,
                            body.iconHash,
                            body.format,
                            body.png
                        )
                    )
                }
                NotificationMessageType.POST -> {
                    val body = NotificationMessages.decodePost(bytes)!!
                    val fields = row.getJSONObject("fields")
                    assertEquals(fields.getString("notifIdHex"), body.notifId.toULongHex())
                    assertEquals(fields.getInt("appId"), body.appId)
                    assertEquals(fields.getLong("postedAtMs"), body.postedAtMs)
                    assertEquals(fields.getInt("flags"), body.flags)
                    assertEquals(fields.getInt("category"), body.category)
                    assertEquals(fields.getString("title"), body.title)
                    assertEquals(fields.getString("text"), body.text)
                    val encoded = NotificationMessages.encodePost(
                        body.notifId,
                        body.appId,
                        body.postedAtMs,
                        body.flags,
                        body.category,
                        body.title,
                        body.text
                    )!!
                    assertArrayEquals(bytes, encoded)
                    row.optString("mustNotContainHex", "").takeIf { it.isNotEmpty() }?.let { needle ->
                        val hay = encoded.toHex()
                        assertFalse(hay.contains(needle))
                    }
                }
                NotificationMessageType.REMOVE, NotificationMessageType.DISMISS_REQUEST -> {
                    val id = NotificationMessages.decodeNotifId(bytes)!!
                    assertArrayEquals(bytes, NotificationMessages.encodeNotifId(id))
                }
                NotificationMessageType.SYNC_END -> {
                    val ids = NotificationMessages.decodeSyncEnd(bytes)!!
                    val expected = row.getJSONObject("fields").getJSONArray("idsHex")
                    assertEquals(expected.length(), ids.size)
                    for (j in 0 until expected.length()) {
                        assertEquals(expected.getString(j), ids[j].toULongHex())
                    }
                    assertArrayEquals(bytes, NotificationMessages.encodeSyncEnd(ids))
                }
                else -> error("unexpected type $type")
            }
        }
    }

    @Test
    fun malformed_rejected() {
        val malformed = loadFixture().getJSONArray("malformed")
        for (i in 0 until malformed.length()) {
            val row = malformed.getJSONObject(i)
            val type = row.getInt("type")
            val bytes = row.getString("hex").hexToBytes()
            val ok = when (type) {
                NotificationMessageType.SOURCE_STATE ->
                    NotificationMessages.decodeSourceState(bytes) != null
                NotificationMessageType.APP_INFO ->
                    NotificationMessages.decodeAppInfo(bytes) != null
                NotificationMessageType.ICON_DATA ->
                    NotificationMessages.decodeIconData(bytes) != null
                NotificationMessageType.POST ->
                    NotificationMessages.decodePost(bytes) != null
                NotificationMessageType.SYNC_END ->
                    NotificationMessages.decodeSyncEnd(bytes) != null
                else -> true
            }
            assertFalse(row.getString("name"), ok)
        }
    }

    @Test
    fun notifId_matches_fixture() {
        val row = loadFixture().getJSONObject("notifId")
        assertEquals(
            row.getString("hex"),
            NotificationMessages.notifId(row.getString("key")).toULongHex()
        )
    }

    @Test
    fun truncateUtf8_codePointBoundary() {
        val long = "a".repeat(300)
        val truncated = NotificationMessages.truncateUtf8(long, 256)
        assertTrue(truncated.toByteArray(Charsets.UTF_8).size <= 256)
        assertTrue(truncated.endsWith("…"))
    }

    private fun loadFixture(): JSONObject {
        var dir = File(System.getProperty("user.dir") ?: ".")
        repeat(8) {
            val candidate = File(dir, "protocol/fixtures/notifications-v1.json")
            if (candidate.exists()) return JSONObject(candidate.readText())
            dir = dir.parentFile ?: return@repeat
        }
        val alt = File("../../protocol/fixtures/notifications-v1.json")
        require(alt.exists()) { "notifications-v1.json not found" }
        return JSONObject(alt.readText())
    }

    private fun ByteArray.toHex(): String =
        joinToString("") { b -> "%02x".format(b) }

    private fun ByteArray.startsWith(prefix: ByteArray): Boolean {
        if (prefix.size > size) return false
        for (i in prefix.indices) if (this[i] != prefix[i]) return false
        return true
    }

    private fun String.hexToBytes(): ByteArray {
        if (isEmpty()) return ByteArray(0)
        require(length % 2 == 0)
        return ByteArray(length / 2) { i ->
            substring(i * 2, i * 2 + 2).toInt(16).toByte()
        }
    }

    private fun Long.toULongHex(): String =
        "%016x".format(this)
}
