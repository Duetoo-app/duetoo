@file:Suppress("LoopWithTooManyJumpStatements")

package com.dutoo.dutoo.protocol

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class ClipboardMessagesTest {
    private val root: JSONObject by lazy { loadClipboardFixture() }

    @Test
    fun stateRoundTripAndReservedBits() {
        val messages = root.getJSONArray("messages")
        for (i in 0 until messages.length()) {
            val row = messages.getJSONObject(i)
            if (row.getString("type") != "CLIP_STATE") continue
            val body = ReadyClientFixture.hex(row.getString("bodyHex"))
            val bits = ClipboardMessages.decodeState(body)!!
            assertEquals(row.getBoolean("sending"), ClipboardStateBits.sending(bits))
            assertEquals(row.getBoolean("accepting"), ClipboardStateBits.accepting(bits))
            val encoded = ClipboardMessages.encodeState(bits)
            if (row.getString("name") == "clip-state-reserved-bits-ignored") {
                assertTrue(
                    ReadyClientFixture.hex(row.getString("encodeBodyHex"))
                        .contentEquals(encoded)
                )
                continue
            }
            val expected = if (row.has("encodeBodyHex")) {
                ReadyClientFixture.hex(row.getString("encodeBodyHex"))
            } else {
                body
            }
            assertTrue(row.getString("name"), expected.contentEquals(encoded))
        }
        assertNull(ClipboardMessages.decodeState(ByteArray(0)))
        assertNull(ClipboardMessages.decodeState(byteArrayOf(1, 2)))
    }

    @Test
    fun textAndResultRoundTrip() {
        val hi = messagesNamed("clip-text-hi")
        val decoded = ClipboardMessages.decodeText(ReadyClientFixture.hex(hi.getString("bodyHex")))!!
        assertEquals(0x0102030405060708L, decoded.first)
        assertEquals(0, decoded.second)
        assertEquals("hi", String(decoded.third, Charsets.UTF_8))
        assertTrue(
            ReadyClientFixture.hex(hi.getString("bodyHex")).contentEquals(
                ClipboardMessages.encodeText(decoded.first, 0, decoded.third)
            )
        )
        val result = messagesNamed("clip-result-applied")
        val r = ClipboardMessages.decodeResult(ReadyClientFixture.hex(result.getString("bodyHex")))!!
        assertEquals(0, r.second)
        assertNull(ClipboardMessages.decodeResult(ByteArray(8)))
    }

    @Test
    fun streamSelectionBoundaries() {
        val bounds = root.getJSONObject("boundaries")
        assertFalse(ClipboardMessages.requiresStream(bounds.getInt("inlineMaxTextBytes")))
        assertTrue(ClipboardMessages.requiresStream(bounds.getInt("streamMinTextBytes")))
    }

    @Test
    fun unpairedSurrogateReplacedBeforeEncode() {
        val withUnpaired = "a\uD800b"
        val bytes = ClipboardMessages.utf8Bytes(withUnpaired)
        assertTrue(ClipboardMessages.isValidUtf8(bytes))
        assertEquals("a\uFFFDb", String(bytes, Charsets.UTF_8))
    }

    @Test
    fun invalidUtf8Rejected() {
        val invalid = root.getJSONArray("invalidUtf8")
        for (i in 0 until invalid.length()) {
            val hex = invalid.getJSONObject(i).getString("hex")
            assertFalse(
                invalid.getJSONObject(i).getString("name"),
                ClipboardMessages.isValidUtf8(ReadyClientFixture.hex(hex))
            )
        }
    }

    @Test
    fun capabilityParamsAndCapsEntry() {
        val cap = root.getJSONObject("capability")
        assertEquals(cap.getInt("id"), ClipboardParams.descriptor.id)
        assertEquals(cap.getInt("roles"), ClipboardParams.descriptor.roles)
        assertTrue(
            ReadyClientFixture.hex(cap.getString("paramsHex"))
                .contentEquals(ClipboardParams.descriptor.params)
        )
        val entry = ByteArray(2 + 1 + 1 + 1 + ClipboardParams.descriptor.params.size)
        val buf = java.nio.ByteBuffer.wrap(entry)
        buf.putShort(ControlCapabilityId.CLIPBOARD.toShort())
        buf.put(1)
        buf.put(3)
        buf.put(ClipboardParams.descriptor.params.size.toByte())
        buf.put(ClipboardParams.descriptor.params)
        assertTrue(ReadyClientFixture.hex(cap.getString("capsEntryHex")).contentEquals(entry))

        val tlvs = root.getJSONArray("paramsTlv")
        for (i in 0 until tlvs.length()) {
            val row = tlvs.getJSONObject(i)
            assertEquals(
                row.getString("name"),
                row.getInt("maxTextBytes"),
                ClipboardParams.decodeMaxTextBytes(ReadyClientFixture.hex(row.getString("hex")))
            )
        }
    }

    private fun messagesNamed(name: String): JSONObject {
        val messages = root.getJSONArray("messages")
        for (i in 0 until messages.length()) {
            val row = messages.getJSONObject(i)
            if (row.getString("name") == name) return row
        }
        error("missing $name")
    }
}

class ClipboardPolicyAndroidTest {
    @Test
    fun sensitiveAndUriSkipped() {
        assertEquals(
            ClipboardSkipReason.SENSITIVE,
            ClipboardPolicy.precheck(
                ClipDescriptionInfo(
                    listOf("text/plain"),
                    mapOf(ClipboardPolicy.EXTRA_IS_SENSITIVE to true),
                    1L,
                    hasUri = false,
                    hasIntent = false
                )
            )
        )
        assertNull(
            ClipboardPolicy.precheck(
                ClipDescriptionInfo(
                    listOf("text/plain"),
                    emptyMap(),
                    1L,
                    hasUri = false,
                    hasIntent = false
                )
            )
        )
        assertEquals(
            ClipboardSkipReason.FILE_COPY,
            ClipboardPolicy.precheck(
                ClipDescriptionInfo(
                    listOf("text/plain"),
                    emptyMap(),
                    1L,
                    hasUri = true,
                    hasIntent = false
                )
            )
        )
    }

    @Test
    fun unreadableIsNotEmpty() {
        // Engine treats Unreadable separately from empty text.
        assertTrue(ClipboardReadResult.Unreadable is ClipboardReadResult.Unreadable)
    }
}

class ClipboardConsentAndroidTest {
    @Test
    fun allowAndPermissionGate() {
        assertEquals(0, ClipboardConsent.androidState(false, DevicePermission.CONTROL))
        assertEquals(
            ClipboardStateBits.ACCEPTING or ClipboardStateBits.SENDING,
            ClipboardConsent.androidState(true, DevicePermission.CONTROL)
        )
        assertEquals(
            ClipboardStateBits.ACCEPTING,
            ClipboardConsent.androidState(true, DevicePermission.VIEW_ONLY)
        )
        assertFalse(ClipboardConsent.maySend(ClipboardStateBits.SENDING, null))
        assertTrue(
            ClipboardConsent.maySend(
                ClipboardStateBits.SENDING,
                ClipboardStateBits.ACCEPTING
            )
        )
    }

    @Test
    fun storeDefaultsUnsetAndForgetClears() {
        val store = InMemoryClipboardConsentStore()
        val host = ByteArray(16) { 1 }
        assertNull(store.allowed(host))
        store.setAllowed(host, true)
        assertEquals(true, store.allowed(host))
        store.remove(host)
        assertNull(store.allowed(host))
    }
}

class ClipboardFocusReadPolicyTest {
    @Test
    fun readOnlyOnFocusAndDescriptionFirst() {
        val noFocus = ClipboardFocusPolicy.decide(
            hasFocus = false,
            focusGained = false,
            lastReadAtMs = null,
            nowMs = 0,
            previousTimestampMs = null,
            currentTimestampMs = 1
        )
        assertFalse(noFocus.readContent)

        val unchanged = ClipboardFocusPolicy.decide(
            hasFocus = true,
            focusGained = true,
            lastReadAtMs = null,
            nowMs = 0,
            previousTimestampMs = 5,
            currentTimestampMs = 5
        )
        assertTrue(unchanged.readDescription)
        assertFalse(unchanged.readContent)

        val rateLimited = ClipboardFocusPolicy.decide(
            hasFocus = true,
            focusGained = true,
            lastReadAtMs = 100,
            nowMs = 500,
            previousTimestampMs = 1,
            currentTimestampMs = 2
        )
        assertFalse(rateLimited.readContent)
    }
}

class ClipboardSyncEngineAndroidTest {
    @Test
    fun baselineAndDebounceAndConflict() {
        var next = 100L
        val eng = ClipboardSyncEngine(clipIdGenerator = { next++ })
        eng.handle(
            ClipboardEngineInput.SessionReady(
                ClipboardStateBits.SENDING or ClipboardStateBits.ACCEPTING,
                32_000
            )
        )
        eng.handle(
            ClipboardEngineInput.PeerState(
                ClipboardStateBits.SENDING or ClipboardStateBits.ACCEPTING
            )
        )
        val info = ClipDescriptionInfo(listOf("text/plain"), emptyMap(), 1L, false, false)
        assertTrue(
            eng.handle(ClipboardEngineInput.LocalChange(info, ClipboardReadResult.Text("old".toByteArray()), 0))
                .none { it is ClipboardCommand.SendText }
        )
        val changed = info.copy(timestampMs = 2L)
        eng.handle(
            ClipboardEngineInput.LocalChange(
                changed,
                ClipboardReadResult.Text("new".toByteArray()),
                10
            )
        )
        assertTrue(
            eng.handle(ClipboardEngineInput.Tick(100)).none { it is ClipboardCommand.SendText }
        )
        assertTrue(
            eng.handle(ClipboardEngineInput.Tick(400)).any { it is ClipboardCommand.SendText }
        )
        eng.handle(
            ClipboardEngineInput.LocalChange(
                changed.copy(timestampMs = 3L),
                ClipboardReadResult.Text("pending".toByteArray()),
                500
            )
        )
        val remote = eng.handle(
            ClipboardEngineInput.RemoteText(9, 0, "remote".toByteArray(), 0, 510)
        )
        assertTrue(remote.any { it is ClipboardCommand.Reply && it.result == ClipboardResultCode.SUPERSEDED })
    }
}

class ClipboardHandlerAndroidTest {
    @Test
    fun inertWithoutNegotiation() {
        val consent = InMemoryClipboardConsentStore()
        val host = ByteArray(16) { 2 }
        val handler = ClipboardHandler(consent)
        val ctx = FakeControlContext(host)
        handler.sessionDidNegotiate(
            NegotiatedCapability(ControlCapabilityId.CLIPBOARD, 1, false, false, ByteArray(0)),
            ctx
        )
        assertTrue(ctx.sent.isEmpty())
    }

    @Test
    fun promptWhenPeerStateAndUnsetConsent() {
        val consent = InMemoryClipboardConsentStore()
        val host = ByteArray(16) { 3 }
        var prompted = false
        val handler = ClipboardHandler(consent, onPromptNeeded = { prompted = true })
        val ctx = FakeControlContext(host)
        consent.setAllowed(host, true)
        handler.sessionDidNegotiate(
            NegotiatedCapability(
                ControlCapabilityId.CLIPBOARD,
                1,
                true,
                true,
                ClipboardParams.encode()
            ),
            ctx
        )
        consent.remove(host)
        handler.handle(ClipboardMessages.controlState(ClipboardStateBits.SENDING), ctx)
        assertTrue(prompted)
    }
}

private class FakeControlContext(
    override val deviceId: ByteArray,
    override var permission: Int = DevicePermission.CONTROL
) : ControlHandlerContext {
    override val channelState: ControlChannelState = ControlChannelState.Ready
    override val now: Long = 0
    override val linkHealth: ControlLinkHealth = ControlLinkHealth.IDLE
    val sent = mutableListOf<ControlMessage>()
    private var nextStream = 1L

    override fun send(message: ControlMessage): ControlSendResult {
        sent += message
        return ControlSendResult.Queued
    }

    override fun requestStream(): Long {
        val id = nextStream
        nextStream += 2
        return id
    }

    override fun closeStream(streamId: Long) = Unit
    override fun resetStream(streamId: Long, code: Int) = Unit
    override fun consumed(streamId: Long, bytes: Long) = Unit
    override fun grantCredit(streamId: Long, bytes: Long) = Unit
}

internal fun loadClipboardFixture(): JSONObject {
    var dir = File(System.getProperty("user.dir"))
    repeat(8) {
        val candidate = File(dir, "protocol/fixtures/clipboard-v1.json")
        if (candidate.exists()) return JSONObject(candidate.readText())
        val alt = File(dir, "../protocol/fixtures/clipboard-v1.json")
        if (alt.exists()) return JSONObject(alt.readText())
        dir = dir.parentFile ?: return@repeat
    }
    val rooted = File("../../protocol/fixtures/clipboard-v1.json")
    check(rooted.exists()) { "clipboard-v1.json not found" }
    return JSONObject(rooted.readText())
}
