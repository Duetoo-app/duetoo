package com.dutoo.dutoo.filetransfer

import android.app.Activity
import android.net.Uri
import android.os.Build
import com.dutoo.dutoo.protocol.FileTransferControl
import com.dutoo.dutoo.protocol.FileTransferHandler
import com.dutoo.dutoo.protocol.InMemoryJournalStore
import java.lang.ref.WeakReference
import java.util.concurrent.ConcurrentHashMap

/**
 * Wires Spec 021 Android ports into [FileTransferControl.handler].
 * Call [start] before the session connects so CAPS includes file transfer;
 * call [stop] when the display session ends for good.
 */
object AndroidFileTransferBootstrap {
    @Volatile
    private var hostActivityRef: WeakReference<Activity>? = null

    @Volatile
    private var active: FileTransferHandler? = null

    private val publishedUris = ConcurrentHashMap<String, Uri>()

    private fun currentActivity(): Activity? {
        val activity = hostActivityRef?.get() ?: return null
        return if (activity.isFinishing || activity.isDestroyed) null else activity
    }

    fun start(activity: Activity): FileTransferHandler {
        hostActivityRef = WeakReference(activity)
        active?.let { return it }
        FileTransferControl.handler?.let {
            active = it
            return it
        }
        val appContext = activity.applicationContext
        val handler = FileTransferHandler(
            settings = FileTransferControl.settings,
            sinkFactory = {
                MediaStoreFileSink(appContext) { name, uri ->
                    publishedUris[name] = uri
                }
            },
            hasherFactory = MessageDigestHasherFactory(),
            freeSpace = AndroidFreeSpaceProbe(appContext),
            prompter = DialogConsentPrompter { currentActivity() },
            journal = InMemoryJournalStore(),
            deviceLabel = Build.MODEL.ifBlank { "Android" },
            askBeforeSaving = { PrefsFileTransferReceiveSettings.askBeforeSaving(appContext) }
        ).also { h ->
            h.onFilePublished = { publishedName, mime ->
                FileReceivedNotifier.notifySaved(
                    context = appContext,
                    fileName = publishedName,
                    uri = publishedUris.remove(publishedName),
                    reportedMime = mime
                )
            }
        }
        FileTransferControl.handler = handler
        active = handler
        return handler
    }

    fun detachActivity(activity: Activity) {
        if (hostActivityRef?.get() === activity) {
            hostActivityRef = null
        }
    }

    fun stop() {
        hostActivityRef = null
        active = null
        publishedUris.clear()
        FileTransferControl.handler = null
    }

    fun handler(): FileTransferHandler? = active ?: FileTransferControl.handler
}
