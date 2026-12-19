package com.dutoo.dutoo.protocol

/** Why a local copy is not eligible to send. */
enum class ClipboardSkipReason {
    NOT_PLAIN_TEXT,
    FILE_COPY,
    SENSITIVE,
    EMPTY,
    TOO_LARGE,
    OWN_WRITE,
    CONTENT_EQUAL,
    UNREADABLE
}

/** Description-only info (no content read yet). */
data class ClipDescriptionInfo(
    val mimeTypes: List<String>,
    val extras: Map<String, Any?>,
    val timestampMs: Long?,
    val hasUri: Boolean,
    val hasIntent: Boolean
)

sealed class ClipboardReadResult {
    data class Text(val utf8: ByteArray) : ClipboardReadResult() {
        override fun equals(other: Any?) =
            other is Text && utf8.contentEquals(other.utf8)

        override fun hashCode() = utf8.contentHashCode()
    }

    object Unreadable : ClipboardReadResult()
    object NotText : ClipboardReadResult()
}

/** Pure eligibility rules for Android clipboard content (Spec 022 §2.3). */
object ClipboardPolicy {
    const val EXTRA_IS_SENSITIVE = "android.content.extra.IS_SENSITIVE"
    const val EXTRA_DUETOO_CLIP = "app.duetoo.clip"

    fun precheck(info: ClipDescriptionInfo): ClipboardSkipReason? {
        if (info.hasUri || info.hasIntent) return ClipboardSkipReason.FILE_COPY
        val sensitive = info.extras[EXTRA_IS_SENSITIVE]
        if (sensitive == true || sensitive == java.lang.Boolean.TRUE) {
            return ClipboardSkipReason.SENSITIVE
        }
        val textish = info.mimeTypes.any {
            it == "text/plain" || it.startsWith("text/")
        }
        if (!textish && info.mimeTypes.isNotEmpty()) {
            return ClipboardSkipReason.NOT_PLAIN_TEXT
        }
        return null
    }

    fun checkText(utf8: ByteArray, maxTextBytes: Int): ClipboardSkipReason? {
        if (utf8.isEmpty()) return ClipboardSkipReason.EMPTY
        if (utf8.size > maxTextBytes) return ClipboardSkipReason.TOO_LARGE
        if (!ClipboardMessages.isValidUtf8(utf8)) return ClipboardSkipReason.EMPTY
        return null
    }

    fun isOwnClip(extras: Map<String, Any?>, expectedClipIdHex: String?): Boolean {
        if (expectedClipIdHex == null) return false
        val marked = extras[EXTRA_DUETOO_CLIP] as? String ?: return false
        return marked.equals(expectedClipIdHex, ignoreCase = true)
    }

    fun clipIdHex(clipId: Long): String =
        "%016x".format(clipId)
}
