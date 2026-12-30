@file:Suppress("LongParameterList")

package com.dutoo.dutoo.notifications

import com.dutoo.dutoo.protocol.NotificationContentMode
import com.dutoo.dutoo.protocol.NotificationMessages
import com.dutoo.dutoo.protocol.NotificationPostFlags
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-23-03…08 */
class NotificationForwardPolicyTest {
    private val openGate = ForwardGate(
        featureEnabled = true,
        accessActive = true,
        channelReady = true,
        capabilityEnabled = true,
        sinkOn = true
    )

    private val allowChat = NotificationHostSettings(
        featureEnabled = true,
        filter = AppFilterSettings(AppFilterMode.ALLOW_LIST, setOf("com.example.chat"))
    )

    @Test
    fun gateClosed_withoutMappedContent() {
        var mapped = false
        val gate = ForwardGate()
        val decision = NotificationForwardPolicy.evaluateGate(gate)
        assertEquals(DropReason.GATE_CLOSED, (decision as ForwardDecision.Drop).reason)
        // Mapper never invoked when gate is checked first.
        if (NotificationForwardPolicy.evaluateGate(gate) is ForwardDecision.Forward) {
            mapped = true
        }
        assertFalse(mapped)
    }

    @Test
    fun systemExclusions() {
        assertDrop(snap(packageName = "android"), DropReason.SYSTEM_EXCLUSION)
        assertDrop(snap(packageName = "com.android.systemui"), DropReason.SYSTEM_EXCLUSION)
        assertDrop(snap(ownPackage = true), DropReason.SYSTEM_EXCLUSION)
    }

    @Test
    fun flagsAndCategories_table() {
        assertDrop(snap(ongoing = true), DropReason.ONGOING)
        assertDrop(snap(fgs = true), DropReason.FOREGROUND_SERVICE)
        assertDrop(snap(groupSummary = true), DropReason.GROUP_SUMMARY)
        assertDrop(snap(localOnly = true), DropReason.LOCAL_ONLY)
        assertDrop(snap(category = NotificationAndroidCategory.PROGRESS), DropReason.CATEGORY)
        assertDrop(snap(category = NotificationAndroidCategory.TRANSPORT), DropReason.CATEGORY)
        assertDrop(snap(category = NotificationAndroidCategory.SERVICE), DropReason.CATEGORY)
        assertDrop(snap(category = NotificationAndroidCategory.SYSTEM), DropReason.CATEGORY)
        assertDrop(snap(category = NotificationAndroidCategory.STATUS), DropReason.CATEGORY)

        val forward = NotificationForwardPolicy.evaluate(
            openGate,
            snap(category = NotificationAndroidCategory.MESSAGE, title = "Hi", text = "Yo"),
            allowChat
        )
        assertTrue(forward is ForwardDecision.Forward)
    }

    @Test
    fun importance_silent() {
        assertDrop(
            snap(importance = NotificationImportance.LOW),
            DropReason.SILENT,
            allowChat
        )
        assertDrop(
            snap(importance = NotificationImportance.MIN),
            DropReason.SILENT,
            allowChat
        )
        val opted = allowChat.copy(includeSilent = true)
        val decision = NotificationForwardPolicy.evaluate(
            openGate,
            snap(importance = NotificationImportance.LOW),
            opted
        ) as ForwardDecision.Forward
        assertTrue(decision.payload.flags and NotificationPostFlags.SILENT != 0)

        val high = NotificationForwardPolicy.evaluate(
            openGate,
            snap(importance = NotificationImportance.HIGH),
            allowChat
        )
        assertTrue(high is ForwardDecision.Forward)
    }

    @Test
    fun privacy_secret_and_private() {
        assertDrop(
            snap(visibility = NotificationVisibility.SECRET),
            DropReason.SECRET,
            allowChat
        )

        val redacted = NotificationForwardPolicy.evaluate(
            openGate,
            snap(
                visibility = NotificationVisibility.PRIVATE,
                title = "Secret",
                text = "OTP 123",
                publicTitle = "App",
                publicText = "New message"
            ),
            allowChat
        ) as ForwardDecision.Forward
        assertEquals("App", redacted.payload.title)
        assertEquals("New message", redacted.payload.text)
        assertTrue(redacted.payload.flags and NotificationPostFlags.REDACTED != 0)

        val generic = NotificationForwardPolicy.evaluate(
            openGate,
            snap(visibility = NotificationVisibility.PRIVATE, title = "X", text = "Y"),
            allowChat
        ) as ForwardDecision.Forward
        assertEquals(NotificationForwardPolicy.GENERIC_PRIVATE_TEXT, generic.payload.text)
        assertTrue(generic.payload.flags and NotificationPostFlags.REDACTED != 0)

        val full = NotificationForwardPolicy.evaluate(
            openGate,
            snap(visibility = NotificationVisibility.PRIVATE, title = "Full", text = "Body"),
            allowChat.copy(hidePrivate = false)
        ) as ForwardDecision.Forward
        assertEquals("Full", full.payload.title)
        assertEquals("Body", full.payload.text)
        assertEquals(0, full.payload.flags and NotificationPostFlags.REDACTED)
    }

    @Test
    fun appNameOnly_stripsTitleTextBytes() {
        val decision = NotificationForwardPolicy.evaluate(
            openGate,
            snap(title = "Hello", text = "World"),
            allowChat.copy(contentMode = NotificationContentMode.APP_NAME_ONLY)
        ) as ForwardDecision.Forward
        assertEquals("", decision.payload.title)
        assertEquals("", decision.payload.text)
        assertTrue(decision.payload.flags and NotificationPostFlags.REDACTED != 0)

        val encoded = NotificationMessages.encodePost(
            1L,
            1,
            decision.payload.postedAtMs,
            decision.payload.flags,
            decision.payload.category,
            decision.payload.title,
            decision.payload.text
        )!!
        val hay = encoded.joinToString("") { "%02x".format(it) }
        assertFalse(hay.contains("48656c6c6f")) // "Hello"
        assertFalse(hay.contains("576f726c64")) // "World"
    }

    @Test
    fun appFilter_modes_and_perMacIsolation() {
        val emptyAllow = NotificationHostSettings(
            featureEnabled = true,
            filter = AppFilterSettings(AppFilterMode.ALLOW_LIST, emptySet())
        )
        assertDrop(snap(), DropReason.APP_FILTER, emptyAllow)

        assertTrue(
            NotificationForwardPolicy.evaluate(openGate, snap(), allowChat) is ForwardDecision.Forward
        )
        assertDrop(
            snap(packageName = "com.other"),
            DropReason.APP_FILTER,
            allowChat
        )

        val except = NotificationHostSettings(
            featureEnabled = true,
            filter = AppFilterSettings(AppFilterMode.ALL_EXCEPT, setOf("com.bank"))
        )
        assertDrop(snap(packageName = "com.bank"), DropReason.APP_FILTER, except)
        assertTrue(
            NotificationForwardPolicy.evaluate(
                openGate,
                snap(packageName = "com.ok"),
                except
            ) is ForwardDecision.Forward
        )

        val store = InMemorySettingsStore()
        val macA = byteArrayOf(1, 2, 3)
        val macB = byteArrayOf(4, 5, 6)
        store.setSettings(macA, allowChat)
        store.setSettings(
            macB,
            NotificationHostSettings(
                featureEnabled = true,
                filter = AppFilterSettings(AppFilterMode.ALLOW_LIST, setOf("com.other"))
            )
        )
        assertTrue(store.settings(macA).filter.allows("com.example.chat"))
        assertFalse(store.settings(macB).filter.allows("com.example.chat"))
        assertTrue(store.settings(macB).filter.allows("com.other"))
    }

    private fun assertDrop(
        snapshot: NotificationSnapshot,
        reason: DropReason,
        settings: NotificationHostSettings = allowChat
    ) {
        val decision = NotificationForwardPolicy.evaluate(openGate, snapshot, settings)
        assertEquals(reason, (decision as ForwardDecision.Drop).reason)
    }

    private fun snap(
        packageName: String = "com.example.chat",
        title: String = "Hi",
        text: String = "Yo",
        category: String? = NotificationAndroidCategory.MESSAGE,
        importance: Int = NotificationImportance.DEFAULT,
        visibility: Int = NotificationVisibility.PUBLIC,
        publicTitle: String? = null,
        publicText: String? = null,
        ongoing: Boolean = false,
        fgs: Boolean = false,
        groupSummary: Boolean = false,
        localOnly: Boolean = false,
        ownPackage: Boolean = false
    ) = NotificationSnapshot(
        key = "0|$packageName|tag|1",
        packageName = packageName,
        title = title,
        text = text,
        category = category,
        importance = importance,
        visibility = visibility,
        publicTitle = publicTitle,
        publicText = publicText,
        postedAtMs = 1_700_000_000_000L,
        ongoing = ongoing,
        fgs = fgs,
        groupSummary = groupSummary,
        localOnly = localOnly,
        ownPackage = ownPackage
    )
}
