package com.dutoo.dutoo

import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * Every R.id.* referenced by MainActivity / DisplayActivity must exist in
 * every layout variant of the matching activity XML (layout/, layout-sw600dp/,
 * and any other layout-* qualifiers). Prevents tablet NPE regressions like
 * missing saved hosts views on MatePad (sw600dp).
 */
class ActivityLayoutIdsTest {

    private fun resDir(): File {
        val candidates = listOf(
            File("src/main/res"),
            File("app/src/main/res"),
            File("../app/src/main/res")
        )
        return candidates.firstOrNull { it.isDirectory }
            ?: error("Cannot find app/src/main/res from ${File(".").absolutePath}")
    }

    private fun sourceRoot(): File {
        val candidates = listOf(
            File("src/main/java"),
            File("app/src/main/java"),
            File("../app/src/main/java")
        )
        return candidates.firstOrNull { it.isDirectory }
            ?: error("Cannot find app/src/main/java from ${File(".").absolutePath}")
    }

    private fun idsReferencedIn(relativeKotlin: String): Set<String> {
        val file = File(sourceRoot(), relativeKotlin)
        assertTrue("Missing source $relativeKotlin", file.isFile)
        val text = file.readText()
        val regex = Regex("""R\.id\.([A-Za-z_][A-Za-z0-9_]*)""")
        return regex.findAll(text).map { it.groupValues[1] }.toSet()
    }

    private fun layoutVariants(baseName: String): List<File> {
        val res = resDir()
        val dirs = res.listFiles()
            ?.filter { it.isDirectory && it.name.startsWith("layout") }
            ?: emptyList()
        return dirs.map { File(it, "$baseName.xml") }.filter { it.isFile }
    }

    private fun assertIdsPresent(layoutFile: File, ids: Set<String>) {
        val xml = layoutFile.readText()
        for (id in ids) {
            assertTrue(
                "Layout ${layoutFile.relativeTo(resDir())} missing @$id " +
                    "(required by activity findViewById)",
                xml.contains("@+id/$id") || xml.contains("@id/$id")
            )
        }
    }

    @Test
    fun mainActivityIdsExistInEveryLayoutVariant() {
        val ids = idsReferencedIn("com/dutoo/dutoo/MainActivity.kt")
        assertTrue(ids.contains("savedHostsSection"))
        assertTrue(ids.contains("savedHostsList"))
        assertTrue(ids.contains("savedHostsEmpty"))
        val variants = layoutVariants("activity_main")
        assertTrue("Expected activity_main layout variants", variants.isNotEmpty())
        assertTrue(
            "Expected layout-sw600dp/activity_main.xml for tablets",
            variants.any { it.parentFile?.name == "layout-sw600dp" }
        )
        for (file in variants) {
            assertIdsPresent(file, ids)
        }
    }

    @Test
    fun displayActivityIdsExistInEveryLayoutVariant() {
        val ids = idsReferencedIn("com/dutoo/dutoo/DisplayActivity.kt")
        assertTrue(ids.contains("pairingCountdownText"))
        assertTrue(ids.contains("viewOnlyChip"))
        assertTrue(ids.contains("displayModeChip"))
        val variants = layoutVariants("activity_display")
        assertTrue("Expected activity_display layout variants", variants.isNotEmpty())
        for (file in variants) {
            assertIdsPresent(file, ids)
        }
    }
}
