package com.dutoo.dutoo

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.os.PersistableBundle
import com.dutoo.dutoo.protocol.ClipDescriptionInfo
import com.dutoo.dutoo.protocol.ClipboardMessages
import com.dutoo.dutoo.protocol.ClipboardPolicy
import com.dutoo.dutoo.protocol.ClipboardReadResult

/** Thin `ClipboardManager` adapter (Spec 022). */
class AndroidClipboardPort(context: Context) {
    private val clipboard =
        context.applicationContext.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager

    fun descriptionInfo(): ClipDescriptionInfo? {
        val clip = clipboard.primaryClip ?: return null
        val desc = clip.description ?: return null
        val mime = (0 until desc.mimeTypeCount).map { desc.getMimeType(it) }
        val extras = mutableMapOf<String, Any?>()
        desc.extras?.keySet()?.forEach { key ->
            extras[key] = desc.extras?.get(key)
        }
        val item = if (clip.itemCount > 0) clip.getItemAt(0) else null
        return ClipDescriptionInfo(
            mimeTypes = mime,
            extras = extras,
            timestampMs = if (Build.VERSION.SDK_INT >= 26) desc.timestamp else null,
            hasUri = item?.uri != null,
            hasIntent = item?.intent != null
        )
    }

    fun readText(): ClipboardReadResult {
        val clip = clipboard.primaryClip ?: return ClipboardReadResult.Unreadable
        if (clip.itemCount == 0) return ClipboardReadResult.Unreadable
        val text = clip.getItemAt(0).text ?: return ClipboardReadResult.NotText
        return ClipboardReadResult.Text(ClipboardMessages.utf8Bytes(text.toString()))
    }

    fun writeText(text: ByteArray, clipId: Long, sensitive: Boolean): Boolean {
        return try {
            val string = String(text, Charsets.UTF_8)
            val clip = ClipData.newPlainText("Duetoo", string)
            val extras = PersistableBundle()
            extras.putString(ClipboardPolicy.EXTRA_DUETOO_CLIP, ClipboardPolicy.clipIdHex(clipId))
            if (sensitive && Build.VERSION.SDK_INT >= 33) {
                extras.putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
            }
            clip.description.extras = extras
            clipboard.setPrimaryClip(clip)
            true
        } catch (_: Exception) {
            false
        }
    }
}
