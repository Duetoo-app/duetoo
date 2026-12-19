package com.dutoo.dutoo.filetransfer

import android.app.Activity
import android.os.Build
import com.dutoo.dutoo.protocol.FileTransferControl
import com.dutoo.dutoo.protocol.FileTransferHandler
import com.dutoo.dutoo.protocol.InMemoryJournalStore

/**
 * Wires Spec 021 Android ports into [FileTransferControl.handler].
 * Call [start] before the session connects so CAPS includes file transfer;
 * call [stop] when the display session ends for good.
 */
object AndroidFileTransferBootstrap {
    @Volatile
    private var hostActivity: Activity? = null

    @Volatile
    private var active: FileTransferHandler? = null

    fun start(activity: Activity): FileTransferHandler {
        hostActivity = activity
        active?.let { return it }
        FileTransferControl.handler?.let {
            active = it
            return it
        }
        val handler = FileTransferHandler(
            settings = FileTransferControl.settings,
            sinkFactory = { MediaStoreFileSink(activity.applicationContext) },
            hasherFactory = MessageDigestHasherFactory(),
            freeSpace = AndroidFreeSpaceProbe(activity.applicationContext),
            prompter = DialogConsentPrompter { hostActivity },
            journal = InMemoryJournalStore(),
            deviceLabel = Build.MODEL.ifBlank { "Android" }
        )
        FileTransferControl.handler = handler
        active = handler
        return handler
    }

    fun stop() {
        hostActivity = null
        active = null
        FileTransferControl.handler = null
    }

    fun handler(): FileTransferHandler? = active ?: FileTransferControl.handler
}
