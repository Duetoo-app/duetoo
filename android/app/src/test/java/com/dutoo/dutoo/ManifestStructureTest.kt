package com.dutoo.dutoo

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * T-24-21: AndroidManifest structure for reverse cast (Spec 024).
 *
 * Parses the XML text like [HomeLayoutXmlTest] — no source greps of Kotlin.
 */
class ManifestStructureTest {

    private fun manifestFile(): File {
        val candidates = listOf(
            File("src/main/AndroidManifest.xml"),
            File("app/src/main/AndroidManifest.xml"),
            File("../app/src/main/AndroidManifest.xml")
        )
        return candidates.firstOrNull { it.isFile }
            ?: error("Cannot find AndroidManifest.xml from ${File(".").absolutePath}")
    }

    private fun manifest(): String = manifestFile().readText()

    @Test
    fun declaresMediaProjectionForegroundService() {
        val xml = manifest()
        val serviceBlock = Regex(
            """<service[^>]*android:name="\.castapp\.ScreenCastService"[^>]*/>""",
            RegexOption.DOT_MATCHES_ALL
        ).find(xml)?.value
            ?: Regex(
                """<service[^>]*android:name="\.castapp\.ScreenCastService"[^>]*>[\s\S]*?</service>""",
                RegexOption.DOT_MATCHES_ALL
            ).find(xml)?.value
            ?: error("ScreenCastService declaration not found")

        assertTrue(
            "ScreenCastService must set foregroundServiceType=mediaProjection",
            serviceBlock.contains("android:foregroundServiceType=\"mediaProjection\"")
        )
        assertTrue(
            "ScreenCastService must be exported=false",
            serviceBlock.contains("android:exported=\"false\"")
        )
    }

    @Test
    fun declaresRequiredCastPermissions() {
        val xml = manifest()
        assertTrue(
            xml.contains("android.permission.FOREGROUND_SERVICE\"")
        )
        assertTrue(
            xml.contains("android.permission.FOREGROUND_SERVICE_MEDIA_PROJECTION\"")
        )
        assertTrue(
            xml.contains("android.permission.POST_NOTIFICATIONS\"")
        )
    }

    @Test
    fun doesNotDeclareForbiddenPermissions() {
        val xml = manifest()
        assertFalse(
            "SYSTEM_ALERT_WINDOW must not be declared (Spec 024 §3.6.9)",
            xml.contains("SYSTEM_ALERT_WINDOW")
        )
        assertFalse(
            "RECORD_AUDIO must not be declared for reverse cast",
            xml.contains("RECORD_AUDIO")
        )
        assertFalse(
            "READ_EXTERNAL_STORAGE must not be declared for reverse cast",
            xml.contains("READ_EXTERNAL_STORAGE")
        )
        assertFalse(
            "WRITE_EXTERNAL_STORAGE must not be declared for reverse cast",
            xml.contains("WRITE_EXTERNAL_STORAGE")
        )
        assertFalse(
            "MANAGE_EXTERNAL_STORAGE must not be declared for reverse cast",
            xml.contains("MANAGE_EXTERNAL_STORAGE")
        )
    }
}
