@file:Suppress("CyclomaticComplexMethod", "LoopWithTooManyJumpStatements")

package com.dutoo.dutoo.protocol

import java.text.Normalizer
import java.util.UUID

/** Shared Spec 021 section 7.1 name sanitizer (receiver-enforced). */
object FileNameSanitizer {
    private val reserved: Set<String> = buildSet {
        addAll(listOf("CON", "PRN", "AUX", "NUL"))
        for (index in 1..9) {
            add("COM$index")
            add("LPT$index")
        }
    }

    private val riskyExtensions = setOf(
        "app", "pkg", "dmg", "command", "sh", "scpt", "jar", "apk", "exe", "bat"
    )

    /** Sanitizes a peer-supplied name hint into a safe final basename. */
    fun sanitize(raw: String): String {
        val normalized = Normalizer.normalize(raw, Normalizer.Form.NFC)
        val lastComponent = normalized.split(Regex("[/\\\\]")).lastOrNull().orEmpty()
        val filtered = StringBuilder(lastComponent.length)
        for (codePoint in lastComponent.codePoints().toArray()) {
            if (codePoint <= 0x1F || codePoint in 0x7F..0x9F) continue
            if (codePoint == 0x2028 || codePoint == 0x2029) continue
            if (codePoint in 0x200B..0x200D || codePoint == 0xFEFF) continue
            if (codePoint == 0x200E || codePoint == 0x200F) continue
            if (codePoint in 0x202A..0x202E) continue
            if (codePoint in 0x2066..0x2069) continue
            val character = String(Character.toChars(codePoint))
            filtered.append(
                when (character) {
                    "<", ">", ":", "\"", "|", "?", "*" -> "_"
                    else -> character
                }
            )
        }
        var result = filtered.toString()
        while (result.startsWith(".") || result.startsWith(" ")) {
            result = result.drop(1)
        }
        while (result.endsWith(".") || result.endsWith(" ")) {
            result = result.dropLast(1)
        }
        val stem = result.split(".", limit = 2).firstOrNull() ?: result
        if (reserved.contains(stem.uppercase())) {
            result = "_$result"
        }
        result = truncate(result, FileTransferLimits.maxNameBytes)
        return if (result.isEmpty()) "file" else result
    }

    /** `name (n).ext` uniqueness against an existing set of basenames. */
    fun uniqueName(desired: String, taken: Set<String>): String {
        if (desired !in taken) return desired
        val (stem, ext) = splitExtension(desired)
        for (index in 1..FileTransferLimits.maxUniqueSuffix) {
            val candidate = if (ext.isEmpty()) "$stem ($index)" else "$stem ($index).$ext"
            if (candidate !in taken) return candidate
        }
        val suffix = UUID.randomUUID().toString().take(8)
        return if (ext.isEmpty()) "$stem-$suffix" else "$stem-$suffix.$ext"
    }

    /** True when the **last** extension is an executable-type risk. */
    fun isRiskyExecutable(name: String): Boolean {
        val ext = splitExtension(name).second.lowercase()
        return ext in riskyExtensions
    }

    private fun splitExtension(name: String): Pair<String, String> {
        val dot = name.lastIndexOf('.')
        if (dot <= 0) return name to ""
        return name.substring(0, dot) to name.substring(dot + 1)
    }

    private fun truncate(name: String, maxBytes: Int): String {
        val utf8Count = name.toByteArray(Charsets.UTF_8).size
        if (utf8Count <= maxBytes) return name
        val (stem, ext) = splitExtension(name)
        var extensionBytes = ext.toByteArray(Charsets.UTF_8)
        if (extensionBytes.size > 16) {
            extensionBytes = prefixScalars(ext, 16).toByteArray(Charsets.UTF_8)
        }
        val extensionText = if (extensionBytes.isEmpty()) {
            ""
        } else {
            "." + String(extensionBytes, Charsets.UTF_8)
        }
        val budget = maxBytes - extensionText.toByteArray(Charsets.UTF_8).size
        if (budget <= 0) return prefixScalars(name, maxBytes)
        return prefixScalars(stem, budget) + extensionText
    }

    private fun prefixScalars(text: String, maxBytes: Int): String {
        val out = java.io.ByteArrayOutputStream()
        var index = 0
        while (index < text.length) {
            val codePoint = text.codePointAt(index)
            val encoded = String(Character.toChars(codePoint)).toByteArray(Charsets.UTF_8)
            if (out.size() + encoded.size > maxBytes) break
            out.write(encoded)
            index += Character.charCount(codePoint)
        }
        return String(out.toByteArray(), Charsets.UTF_8)
    }
}
