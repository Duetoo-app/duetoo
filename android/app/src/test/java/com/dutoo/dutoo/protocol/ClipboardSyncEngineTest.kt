package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ClipboardSyncEngineTest {
    private val both = ClipboardStateBits.ACCEPTING or ClipboardStateBits.SENDING

    private fun desc(
        ts: Long?,
        mimeTypes: List<String> = listOf("text/plain"),
        extras: Map<String, Any?> = emptyMap(),
        hasUri: Boolean = false,
        hasIntent: Boolean = false
    ) = ClipDescriptionInfo(mimeTypes, extras, ts, hasUri, hasIntent)

    private fun readyEngine(
        config: ClipboardEngineConfig = ClipboardEngineConfig(),
        localState: Int = both,
        peerState: Int = both,
        peerMax: Int = ClipboardLimits.DEFAULT_MAX_TEXT_BYTES,
        nextId: () -> Long = { 42L }
    ): ClipboardSyncEngine {
        val engine = ClipboardSyncEngine(config = config, clipIdGenerator = nextId)
        engine.handle(ClipboardEngineInput.SessionReady(localState, peerMax))
        engine.handle(ClipboardEngineInput.PeerState(peerState))
        return engine
    }

    @Test
    fun commandEqualsAndHashCode() {
        val s1 = ClipboardCommand.SendText(1L, 0, "hi".toByteArray())
        val s2 = ClipboardCommand.SendText(1L, 0, "hi".toByteArray())
        val s3 = ClipboardCommand.SendText(2L, 0, "hi".toByteArray())
        assertEquals(s1, s2)
        assertEquals(s1.hashCode(), s2.hashCode())
        assertNotEquals(s1, s3)

        val a1 = ClipboardCommand.Apply("hi".toByteArray(), 1L, true)
        val a2 = ClipboardCommand.Apply("hi".toByteArray(), 1L, true)
        val a3 = ClipboardCommand.Apply("no".toByteArray(), 1L, true)
        assertEquals(a1, a2)
        assertEquals(a1.hashCode(), a2.hashCode())
        assertNotEquals(a1, a3)
    }

    @Test
    fun readyStateAndSendingNeeded() {
        val engine = ClipboardSyncEngine()
        assertFalse(engine.isSendingNeeded)
        assertEquals(emptyList<ClipboardCommand>(), engine.handle(ClipboardEngineInput.LocalStateChanged(both)))
        val readyCmds = engine.handle(
            ClipboardEngineInput.SessionReady(both, ClipboardLimits.HARD_MAX_TEXT_BYTES + 100)
        )
        assertEquals(listOf(ClipboardCommand.SendState(both)), readyCmds)
        assertFalse(engine.isSendingNeeded)

        engine.handle(ClipboardEngineInput.PeerState(both))
        assertTrue(engine.isSendingNeeded)

        val stateCmds = engine.handle(ClipboardEngineInput.LocalStateChanged(ClipboardStateBits.ACCEPTING))
        assertEquals(listOf(ClipboardCommand.SendState(ClipboardStateBits.ACCEPTING)), stateCmds)
        assertFalse(engine.isSendingNeeded)

        engine.handle(ClipboardEngineInput.Close)
        assertFalse(engine.isSendingNeeded)
        assertEquals(emptyList<ClipboardCommand>(), engine.handle(ClipboardEngineInput.Tick(999L)))
    }

    @Test
    fun localChangeBaselineDebounceMaxWaitAndRateLimit() {
        val timing = ClipboardTiming(debounceMs = 300, maxWaitMs = 1_000, minSendIntervalMs = 500)
        var id = 10L
        val engine = readyEngine(config = ClipboardEngineConfig(timing = timing), nextId = { id++ })

        // First change establishes baseline without sending
        assertTrue(
            engine.handle(
                ClipboardEngineInput.LocalChange(
                    desc(100L),
                    ClipboardReadResult.Text("base".toByteArray()),
                    100L
                )
            ).isEmpty()
        )
        // Same timestamp ignored
        assertTrue(
            engine.handle(
                ClipboardEngineInput.LocalChange(
                    desc(100L),
                    ClipboardReadResult.Text("dup".toByteArray()),
                    150L
                )
            ).isEmpty()
        )

        // New change schedules wake at debounce
        val wake1 = engine.handle(
            ClipboardEngineInput.LocalChange(
                desc(200L),
                ClipboardReadResult.Text("one".toByteArray()),
                200L
            )
        )
        assertEquals(listOf(ClipboardCommand.WakeAt(500L)), wake1)
        // Tick before debounce returns wake
        assertEquals(listOf(ClipboardCommand.WakeAt(500L)), engine.handle(ClipboardEngineInput.Tick(400L)))

        // Tick at debounce sends
        val sent = engine.handle(ClipboardEngineInput.Tick(500L))
        assertEquals(2, sent.size)
        assertEquals(ClipboardCommand.SendText(10L, 0, "one".toByteArray()), sent[0])
        assertEquals(
            ClipboardCommand.Indicate(ClipboardIndicatorEvent.Synced(ClipboardDirection.DEVICE_TO_MAC, 3)),
            sent[1]
        )

        // Second change within minSendInterval defers send
        engine.handle(ClipboardEngineInput.LocalChange(desc(600L), ClipboardReadResult.Text("two".toByteArray()), 600L))
        val deferred = engine.handle(ClipboardEngineInput.Tick(900L))
        assertEquals(listOf(ClipboardCommand.WakeAt(1_000L)), deferred)
        val sent2 = engine.handle(ClipboardEngineInput.Tick(1_000L))
        assertTrue(sent2.any { it is ClipboardCommand.SendText })

        // Continuous edits trigger maxWait
        engine.handle(
            ClipboardEngineInput.LocalChange(
                desc(2_000L),
                ClipboardReadResult.Text("a".toByteArray()),
                2_000L
            )
        )
        engine.handle(
            ClipboardEngineInput.LocalChange(
                desc(2_800L),
                ClipboardReadResult.Text("ab".toByteArray()),
                2_800L
            )
        )
        val sentMax = engine.handle(ClipboardEngineInput.Tick(3_000L))
        assertTrue(sentMax.any { it is ClipboardCommand.SendText })
    }

    @Test
    fun localChangeSkipsOwnClipPrecheckReadResultAndContentEqual() {
        val engine = readyEngine()
        engine.handle(ClipboardEngineInput.LocalChange(desc(1L), null, 1L))
        engine.handle(ClipboardEngineInput.WriteCompleted(true, 99L, "applied".toByteArray()))
        engine.handle(ClipboardEngineInput.WriteCompleted(false, 100L, "ignored".toByteArray()))

        // Own clip marker ignored
        val ownExtras = mapOf(ClipboardPolicy.EXTRA_DUETOO_CLIP to ClipboardPolicy.clipIdHex(99L))
        assertTrue(engine.handle(ClipboardEngineInput.LocalChange(desc(2L, extras = ownExtras), null, 2L)).isEmpty())

        // Precheck failure (sensitive)
        val sensExtras = mapOf(ClipboardPolicy.EXTRA_IS_SENSITIVE to true)
        val sensCmds = engine.handle(ClipboardEngineInput.LocalChange(desc(3L, extras = sensExtras), null, 3L))
        assertEquals(
            listOf(ClipboardCommand.Indicate(ClipboardIndicatorEvent.Skipped(ClipboardSkipReason.SENSITIVE))),
            sensCmds
        )

        // Null text ignored
        assertTrue(engine.handle(ClipboardEngineInput.LocalChange(desc(4L), null, 4L)).isEmpty())

        // Unreadable and NotText
        assertEquals(
            listOf(ClipboardCommand.Indicate(ClipboardIndicatorEvent.Skipped(ClipboardSkipReason.UNREADABLE))),
            engine.handle(ClipboardEngineInput.LocalChange(desc(5L), ClipboardReadResult.Unreadable, 5L))
        )
        assertEquals(
            listOf(ClipboardCommand.Indicate(ClipboardIndicatorEvent.Skipped(ClipboardSkipReason.NOT_PLAIN_TEXT))),
            engine.handle(ClipboardEngineInput.LocalChange(desc(6L), ClipboardReadResult.NotText, 6L))
        )

        // Empty text check failure
        assertEquals(
            listOf(ClipboardCommand.Indicate(ClipboardIndicatorEvent.Skipped(ClipboardSkipReason.EMPTY))),
            engine.handle(ClipboardEngineInput.LocalChange(desc(7L), ClipboardReadResult.Text(ByteArray(0)), 7L))
        )

        // Content equal to lastAppliedText
        assertEquals(
            listOf(
                ClipboardCommand.Indicate(
                    ClipboardIndicatorEvent.Skipped(ClipboardSkipReason.CONTENT_EQUAL)
                )
            ),
            engine.handle(
                ClipboardEngineInput.LocalChange(
                    desc(8L),
                    ClipboardReadResult.Text("applied".toByteArray()),
                    8L
                )
            )
        )
    }

    @Test
    fun tickDropsPendingWhenConsentWithdrawn() {
        val engine = readyEngine()
        engine.handle(ClipboardEngineInput.LocalChange(desc(1L), null, 1L))
        engine.handle(ClipboardEngineInput.LocalChange(desc(10L), ClipboardReadResult.Text("drop".toByteArray()), 10L))
        engine.handle(ClipboardEngineInput.PeerState(0))
        assertTrue(engine.handle(ClipboardEngineInput.Tick(500L)).isEmpty())
    }

    @Test
    fun remoteTextHappyPathDedupeRateLimitAndRefill() {
        val timing = ClipboardTiming(inboundPerSecond = 2, inboundBurst = 2)
        val engine = readyEngine(config = ClipboardEngineConfig(timing = timing))

        val ok = engine.handle(ClipboardEngineInput.RemoteText(1L, 1, "secret".toByteArray(), 0L, 1_000L))
        assertEquals(ClipboardCommand.Apply("secret".toByteArray(), 1L, true), ok[0])
        assertEquals(ClipboardCommand.Reply(1L, ClipboardResultCode.APPLIED, 0L), ok[1])
        assertEquals(
            ClipboardCommand.Indicate(ClipboardIndicatorEvent.Synced(ClipboardDirection.MAC_TO_DEVICE, 6)),
            ok[2]
        )

        // Duplicate clipId
        val dup = engine.handle(ClipboardEngineInput.RemoteText(1L, 0, "secret".toByteArray(), 0L, 1_000L))
        assertEquals(listOf(ClipboardCommand.Reply(1L, ClipboardResultCode.DUPLICATE, 0L)), dup)

        // Burst exhausted -> rate limited
        val limited = engine.handle(ClipboardEngineInput.RemoteText(2L, 0, "next".toByteArray(), 0L, 1_000L))
        assertEquals(listOf(ClipboardCommand.Reply(2L, ClipboardResultCode.RATE_LIMITED, 0L)), limited)

        // Refill after 1 second
        val refilled = engine.handle(ClipboardEngineInput.RemoteText(2L, 0, "next".toByteArray(), 0L, 2_000L))
        assertTrue(refilled.any { it is ClipboardCommand.Apply })
    }

    @Test
    fun remoteTextRejectionsAndRemoteResult() {
        val engine = readyEngine(
            config = ClipboardEngineConfig(requireControlToAccept = true),
            localState = both
        )
        engine.handle(ClipboardEngineInput.PermissionChanged(DevicePermission.VIEW_ONLY))
        assertEquals(
            listOf(ClipboardCommand.Reply(1L, ClipboardResultCode.NOT_ACCEPTING, 0L)),
            engine.handle(ClipboardEngineInput.RemoteText(1L, 0, "hi".toByteArray(), 0L, 100L))
        )

        engine.handle(ClipboardEngineInput.PermissionChanged(DevicePermission.CONTROL))
        // Pending local change causes SUPERSEDED
        engine.handle(ClipboardEngineInput.LocalChange(desc(1L), null, 1L))
        engine.handle(ClipboardEngineInput.LocalChange(desc(2L), ClipboardReadResult.Text("local".toByteArray()), 2L))
        assertEquals(
            listOf(ClipboardCommand.Reply(2L, ClipboardResultCode.SUPERSEDED, 0L)),
            engine.handle(ClipboardEngineInput.RemoteText(2L, 0, "remote".toByteArray(), 0L, 100L))
        )

        // Clear pending by ticking
        engine.handle(ClipboardEngineInput.Tick(1_000L))

        // Invalid UTF-8 / empty
        assertEquals(
            listOf(ClipboardCommand.Reply(3L, ClipboardResultCode.INVALID, 0L)),
            engine.handle(ClipboardEngineInput.RemoteText(3L, 0, ByteArray(0), 0L, 2_000L))
        )
        assertEquals(
            listOf(ClipboardCommand.Reply(4L, ClipboardResultCode.INVALID, 0L)),
            engine.handle(ClipboardEngineInput.RemoteText(4L, 0, byteArrayOf(0xFF.toByte()), 0L, 2_000L))
        )

        // Too large
        val huge = ByteArray(ClipboardLimits.HARD_MAX_TEXT_BYTES + 1) { 'a'.code.toByte() }
        assertEquals(
            listOf(ClipboardCommand.Reply(5L, ClipboardResultCode.TOO_LARGE, 0L)),
            engine.handle(ClipboardEngineInput.RemoteText(5L, 0, huge, 0L, 3_000L))
        )

        // RemoteResult
        assertEquals(
            listOf(ClipboardCommand.Indicate(ClipboardIndicatorEvent.Result(ClipboardResultCode.APPLIED))),
            engine.handle(ClipboardEngineInput.RemoteResult(5L, ClipboardResultCode.APPLIED))
        )
    }

    @Test
    fun recentClipIdsEvictsOldestBeyondEight() {
        val timing = ClipboardTiming(inboundPerSecond = 20, inboundBurst = 20)
        val engine = readyEngine(config = ClipboardEngineConfig(timing = timing))
        for (i in 1L..10L) {
            val res = engine.handle(ClipboardEngineInput.RemoteText(i, 0, "t$i".toByteArray(), 0L, 1_000L))
            assertTrue(res.any { it is ClipboardCommand.Apply })
        }
        // Clip 1 was evicted, so re-sending clip 1 is applied again
        val res = engine.handle(ClipboardEngineInput.RemoteText(1L, 0, "t1".toByteArray(), 0L, 1_000L))
        assertTrue(res.any { it is ClipboardCommand.Apply })
    }
}
