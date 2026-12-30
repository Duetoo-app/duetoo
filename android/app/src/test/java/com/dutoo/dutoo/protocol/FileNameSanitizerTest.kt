package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class FileNameSanitizerTest {
    @Test
    fun sharedVectors() {
        for (row in FileTransferVectors.sanitizer) {
            val input = if (row.has("inputCodepoints")) {
                val arr = row.getJSONArray("inputCodepoints")
                buildString {
                    for (index in 0 until arr.length()) {
                        appendCodePoint(arr.getInt(index))
                    }
                }
            } else {
                row.ftStr("input")
            }
            assertEquals(
                row.ftStr("output"),
                FileNameSanitizer.sanitize(input)
            )
        }
    }

    @Test
    fun idempotent() {
        val samples = listOf(
            "../../../etc/passwd",
            ".bashrc",
            "CON",
            "a:b*c?.txt",
            "report\u202Egpj.exe",
            "café.txt",
            ""
        )
        for (sample in samples) {
            val once = FileNameSanitizer.sanitize(sample)
            assertEquals(FileNameSanitizer.sanitize(once), once)
        }
    }

    @Test
    fun properties() {
        val samples = listOf(
            "a/b\\c",
            "..",
            ".hidden",
            "x\u0000y",
            "あ".repeat(200)
        )
        for (sample in samples) {
            val out = FileNameSanitizer.sanitize(sample)
            assertFalse(out.contains("/"))
            assertFalse(out.contains("\\"))
            assertFalse(out.contains("\u0000"))
            assertNotEquals("..", out)
            assertFalse(out.startsWith("."))
            assertTrue(out.isNotEmpty())
            assertTrue(out.toByteArray(Charsets.UTF_8).size <= 255)
        }
    }

    @Test
    fun uniqueness() {
        val existing = setOf(
            "report.pdf",
            "report (1).pdf",
            "report (2).pdf"
        )
        assertEquals(
            "report (3).pdf",
            FileNameSanitizer.uniqueName("report.pdf", existing)
        )
        assertEquals(
            "notes (1)",
            FileNameSanitizer.uniqueName("notes", setOf("notes"))
        )
    }

    @Test
    fun riskClassification() {
        for (row in FileTransferVectors.risk) {
            val name = row.ftStr("name")
            assertEquals(
                row.ftBool("risky"),
                FileNameSanitizer.isRiskyExecutable(name)
            )
        }
    }
}
