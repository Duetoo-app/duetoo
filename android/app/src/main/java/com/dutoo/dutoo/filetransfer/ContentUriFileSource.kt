@file:Suppress("NestedBlockDepth")

package com.dutoo.dutoo.filetransfer

import android.content.ContentResolver
import android.database.Cursor
import android.net.Uri
import android.provider.OpenableColumns
import com.dutoo.dutoo.protocol.FileSource
import java.io.IOException

/** Reads a SAF / MediaStore content URI for Spec 021 sending. */
class ContentUriFileSource(
    private val resolver: ContentResolver,
    private val uri: Uri,
    val displayName: String,
    val mimeType: String
) : FileSource {
    override val size: Long
    override val modifiedMillis: Long

    init {
        val meta = queryMeta(resolver, uri)
        size = meta.size
        modifiedMillis = meta.modifiedMillis
        if (size < 0L) {
            throw IOException("Unknown content size for $uri")
        }
    }

    override fun read(offset: Long, length: Int): ByteArray {
        resolver.openInputStream(uri)?.use { input ->
            var skipped = 0L
            while (skipped < offset) {
                val step = input.skip(offset - skipped)
                if (step <= 0L) break
                skipped += step
            }
            if (skipped < offset) {
                // Some providers ignore skip; fall back to discard-read.
                val discard = ByteArray(8192)
                while (skipped < offset) {
                    val want = minOf(discard.size.toLong(), offset - skipped).toInt()
                    val read = input.read(discard, 0, want)
                    if (read < 0) return ByteArray(0)
                    skipped += read
                }
            }
            val buffer = ByteArray(length)
            var filled = 0
            while (filled < length) {
                val read = input.read(buffer, filled, length - filled)
                if (read < 0) break
                filled += read
            }
            return if (filled == length) buffer else buffer.copyOf(filled)
        } ?: throw IOException("Cannot open $uri")
    }

    override fun stillMatches(size: Long, modifiedMillis: Long): Boolean {
        return try {
            val meta = queryMeta(resolver, uri)
            meta.size == size && meta.modifiedMillis == modifiedMillis
        } catch (_: Exception) {
            false
        }
    }

    private data class Meta(val size: Long, val modifiedMillis: Long)

    companion object {
        fun open(resolver: ContentResolver, uri: Uri): ContentUriFileSource {
            val name = queryDisplayName(resolver, uri) ?: "file"
            val mime = resolver.getType(uri) ?: "application/octet-stream"
            return ContentUriFileSource(resolver, uri, name, mime)
        }

        private fun queryDisplayName(resolver: ContentResolver, uri: Uri): String? {
            resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (index >= 0) return cursor.getString(index)
                }
            }
            return uri.lastPathSegment
        }

        private fun queryMeta(resolver: ContentResolver, uri: Uri): Meta {
            var size = -1L
            var modified = 0L
            resolver.query(
                uri,
                arrayOf(OpenableColumns.SIZE, "last_modified", "datemodified"),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    size = longAt(cursor, OpenableColumns.SIZE) ?: size
                    modified = longAt(cursor, "last_modified")
                        ?: longAt(cursor, "datemodified")
                        ?: modified
                }
            }
            if (size < 0L) {
                resolver.openAssetFileDescriptor(uri, "r")?.use { afd ->
                    if (afd.length >= 0L) size = afd.length
                }
            }
            return Meta(size = size, modifiedMillis = modified)
        }

        private fun longAt(cursor: Cursor, column: String): Long? {
            val index = cursor.getColumnIndex(column)
            if (index < 0 || cursor.isNull(index)) return null
            return cursor.getLong(index)
        }
    }
}
