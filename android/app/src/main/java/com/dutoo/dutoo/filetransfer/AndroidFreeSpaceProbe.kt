package com.dutoo.dutoo.filetransfer

import android.content.Context
import android.os.Build
import android.os.Environment
import android.os.StatFs
import com.dutoo.dutoo.protocol.FreeSpaceProbe
import java.io.File

/** Free space for the Downloads/Duetoo volume used by [MediaStoreFileSink]. */
class AndroidFreeSpaceProbe(
    private val context: Context
) : FreeSpaceProbe {
    override fun availableBytes(): Long {
        val path = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        } else {
            context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: context.filesDir
        }
        return freeBytes(path)
    }

    private fun freeBytes(path: File): Long {
        return try {
            val stat = StatFs(path.absolutePath)
            stat.availableBlocksLong * stat.blockSizeLong
        } catch (_: Exception) {
            0L
        }
    }
}
