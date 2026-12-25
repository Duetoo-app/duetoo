package com.dutoo.dutoo.filetransfer

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import com.dutoo.dutoo.protocol.FileNameSanitizer
import com.dutoo.dutoo.protocol.FileSink
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.channels.FileChannel

/**
 * Writes received files to Download/Duetoo via MediaStore (API 29+) with
 * [MediaStore.MediaColumns.IS_PENDING], or the app-specific downloads dir below.
 */
class MediaStoreFileSink(
    private val context: Context,
    private val onPublished: ((publishedName: String, uri: Uri) -> Unit)? = null
) : FileSink {
    private var mediaUri: Uri? = null
    private var mediaPfd: ParcelFileDescriptor? = null
    private var mediaChannel: FileChannel? = null
    private var legacyFile: File? = null
    private var legacyAccess: RandomAccessFile? = null

    /** Most recently published MediaStore content URI (API 29+). */
    @Volatile
    var lastPublishedUri: Uri? = null
        private set

    override var durableOffset: Long = 0
        private set

    override fun create(nameHint: String, transferId: ByteArray) {
        closeHandles(deletePartial = true)
        val partialName = ".${transferId.toHex()}.duetoo-partial"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, partialName)
                put(MediaStore.MediaColumns.MIME_TYPE, "application/octet-stream")
                put(MediaStore.MediaColumns.RELATIVE_PATH, RELATIVE_DOWNLOAD_DUETOO)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = context.contentResolver.insert(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                values
            ) ?: throw IOException("MediaStore insert failed")
            mediaUri = uri
            openMedia(uri)
        } else {
            val dir = legacyDir()
            if (!dir.exists() && !dir.mkdirs()) {
                throw IOException("Cannot create ${dir.path}")
            }
            val file = File(dir, partialName)
            if (file.exists() && !file.delete()) {
                throw IOException("Cannot replace ${file.path}")
            }
            if (!file.createNewFile()) {
                throw IOException("Cannot create ${file.path}")
            }
            legacyFile = file
            legacyAccess = RandomAccessFile(file, "rw")
        }
        durableOffset = 0
    }

    override fun write(offset: Long, bytes: ByteArray) {
        val channel = mediaChannel
        if (channel != null) {
            channel.position(offset)
            val buffer = ByteBuffer.wrap(bytes)
            while (buffer.hasRemaining()) {
                channel.write(buffer)
            }
            channel.force(true)
            durableOffset = offset + bytes.size
            return
        }
        val access = legacyAccess ?: throw IOException("Sink not open")
        access.seek(offset)
        access.write(bytes)
        access.fd.sync()
        durableOffset = offset + bytes.size
    }

    override fun truncate(toOffset: Long) {
        val channel = mediaChannel
        if (channel != null) {
            channel.truncate(toOffset)
            channel.force(true)
            durableOffset = toOffset
            return
        }
        val access = legacyAccess ?: return
        access.setLength(toOffset)
        access.fd.sync()
        durableOffset = toOffset
    }

    override fun publish(finalName: String): String {
        val sanitized = FileNameSanitizer.sanitize(finalName)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            publishMedia(sanitized)
        } else {
            publishLegacy(sanitized)
        }
    }

    override fun abort() {
        closeHandles(deletePartial = true)
        durableOffset = 0
    }

    override fun reopen(bytesDurable: Long) {
        if (mediaChannel == null && mediaUri != null) {
            openMedia(mediaUri!!)
        }
        if (legacyAccess == null && legacyFile != null) {
            legacyAccess = RandomAccessFile(legacyFile, "rw")
        }
        durableOffset = bytesDurable
        mediaChannel?.position(bytesDurable)
        legacyAccess?.seek(bytesDurable)
    }

    override fun readPrefix(length: Long): ByteArray {
        if (length <= 0L) return ByteArray(0)
        val want = length.toInt()
        mediaUri?.let { uri ->
            context.contentResolver.openInputStream(uri)?.use { input ->
                return readFully(input, want)
            }
        }
        val file = legacyFile ?: return ByteArray(0)
        FileInputStream(file).use { input -> return readFully(input, want) }
    }

    private fun publishMedia(finalName: String): String {
        val uri = mediaUri ?: throw IOException("No pending MediaStore row")
        closeHandles(deletePartial = false)
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, finalName)
            put(MediaStore.MediaColumns.IS_PENDING, 0)
        }
        val updated = context.contentResolver.update(uri, values, null, null)
        if (updated <= 0) {
            throw IOException("Failed to publish $uri")
        }
        lastPublishedUri = uri
        mediaUri = null
        onPublished?.invoke(finalName, uri)
        return finalName
    }

    private fun publishLegacy(finalName: String): String {
        val partial = legacyFile ?: throw IOException("No partial file")
        closeHandles(deletePartial = false)
        val dir = partial.parentFile ?: legacyDir()
        val taken = dir.list()?.toSet().orEmpty()
        val unique = FileNameSanitizer.uniqueName(finalName, taken)
        val dest = File(dir, unique)
        if (!partial.renameTo(dest)) {
            FileOutputStream(dest).use { out ->
                FileInputStream(partial).use { input -> input.copyTo(out) }
            }
            if (!partial.delete()) {
                throw IOException("Cannot remove partial ${partial.path}")
            }
        }
        legacyFile = null
        return unique
    }

    private fun openMedia(uri: Uri) {
        val pfd = context.contentResolver.openFileDescriptor(uri, "rw")
            ?: throw IOException("Cannot open $uri")
        mediaPfd = pfd
        mediaChannel = FileOutputStream(pfd.fileDescriptor).channel
    }

    private fun closeHandles(deletePartial: Boolean) {
        try {
            mediaChannel?.close()
        } catch (_: Exception) {
        }
        mediaChannel = null
        try {
            mediaPfd?.close()
        } catch (_: Exception) {
        }
        mediaPfd = null
        try {
            legacyAccess?.close()
        } catch (_: Exception) {
        }
        legacyAccess = null
        if (deletePartial) {
            mediaUri?.let { context.contentResolver.delete(it, null, null) }
            mediaUri = null
            legacyFile?.delete()
            legacyFile = null
        }
    }

    private fun legacyDir(): File =
        File(context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), "Duetoo")

    private fun readFully(input: java.io.InputStream, want: Int): ByteArray {
        val buffer = ByteArray(want)
        var filled = 0
        while (filled < want) {
            val read = input.read(buffer, filled, want - filled)
            if (read < 0) break
            filled += read
        }
        return if (filled == want) buffer else buffer.copyOf(filled)
    }

    companion object {
        const val RELATIVE_DOWNLOAD_DUETOO = "Download/Duetoo/"
    }
}

private fun ByteArray.toHex(): String =
    joinToString("") { each -> "%02x".format(each) }
