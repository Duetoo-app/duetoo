package com.dutoo.dutoo

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * Phone home must scroll so connect controls are not clipped; tablet keeps
 * the two-column landscape composition. All view ids MainActivity uses must
 * exist in every variant.
 */
class HomeLayoutXmlTest {

    private val requiredIds = listOf(
        "logoImage",
        "taglineText",
        "hintText",
        "connectPanel",
        "ipInputLayout",
        "ipInput",
        "connectButton",
        "cableButton",
        "autoDiscoverButton",
        "scanQrButton",
        "savedHostsSection",
        "savedHostsList",
        "savedHostsEmpty",
        "statusLine",
        "progressBar"
    )

    private fun resDir(): File {
        val candidates = listOf(
            File("src/main/res"),
            File("app/src/main/res"),
            File("../app/src/main/res")
        )
        return candidates.firstOrNull { it.isDirectory }
            ?: error("Cannot find app/src/main/res from ${File(".").absolutePath}")
    }

    private fun read(relative: String): String {
        val file = File(resDir(), relative)
        assertTrue("Missing layout $relative at ${file.absolutePath}", file.isFile)
        return file.readText()
    }

    @Test
    fun phoneDefaultLayoutScrollsAndKeepsAllIds() {
        val xml = read("layout/activity_main.xml")
        assertTrue(
            "Phone layout must use ScrollView or NestedScrollView",
            xml.contains("ScrollView") || xml.contains("NestedScrollView")
        )
        assertTrue(
            "Phone layout must include cableButton",
            xml.contains("@+id/cableButton") || xml.contains("android:id=\"@+id/cableButton\"")
        )
        for (id in requiredIds) {
            assertTrue(
                "Phone layout missing @$id",
                xml.contains("@+id/$id") || xml.contains("@id/$id")
            )
        }
    }

    @Test
    fun tabletWideLayoutKeepsTwoColumnConnectPanel() {
        val tabletCandidates = listOf(
            "layout-sw600dp/activity_main.xml",
            "layout-w600dp/activity_main.xml",
            "layout-w600dp-land/activity_main.xml"
        )
        val existing = tabletCandidates.map { File(resDir(), it) }.filter { it.isFile }
        assertTrue(
            "Expected a tablet qualifier layout among $tabletCandidates",
            existing.isNotEmpty()
        )
        val xml = existing.first().readText()
        assertTrue(xml.contains("@+id/connectPanel"))
        assertTrue(
            "Tablet layout should keep a width-percent / two-column panel",
            xml.contains("layout_constraintWidth_percent") ||
                xml.contains("app:layout_constraintEnd_toStartOf=\"@id/connectPanel\"")
        )
        for (id in requiredIds) {
            assertTrue(
                "Tablet layout missing @$id",
                xml.contains("@+id/$id") || xml.contains("@id/$id")
            )
        }
    }

    @Test
    fun compactPhoneHeightUsesScrollableHome() {
        assertTrue(HomeLayoutPolicy.needsScrollableHome(smallestWidthDp = 360, heightDp = 640))
        assertTrue(HomeLayoutPolicy.needsScrollableHome(smallestWidthDp = 360, heightDp = 360))
        assertTrue(HomeLayoutPolicy.needsScrollableHome(smallestWidthDp = 411, heightDp = 891))
        assertFalse(HomeLayoutPolicy.needsScrollableHome(smallestWidthDp = 600, heightDp = 960))
        assertFalse(HomeLayoutPolicy.needsScrollableHome(smallestWidthDp = 800, heightDp = 1280))
    }

    @Test
    fun mainActivityIsNotForcedLandscapeInManifest() {
        val manifest = File(resDir().parentFile, "AndroidManifest.xml").readText()
        val mainBlock = Regex(
            """<activity[^>]*android:name="\.MainActivity"[^>]*>""",
            RegexOption.DOT_MATCHES_ALL
        ).find(manifest)?.value
            ?: error("MainActivity declaration not found")
        assertFalse(
            "MainActivity must not force landscape (phones clip in that mode)",
            mainBlock.contains("android:screenOrientation=\"landscape\"")
        )
        assertTrue(
            "DisplayActivity must stay landscape",
            manifest.contains(
                Regex(
                    """android:name="\.DisplayActivity"[\s\S]*?android:screenOrientation="landscape""""
                )
            )
        )
    }
}
