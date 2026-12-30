@file:Suppress("TooGenericExceptionCaught")

package com.dutoo.dutoo.castapp

import android.content.Context
import android.content.Intent
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.util.Log
import android.view.Surface

/** Production [ProjectionGateway] backed by [MediaProjectionManager]. */
class ProjectionGatewayImpl : ProjectionGateway {
    private var projection: MediaProjection? = null
    private var callback: MediaProjection.Callback? = null
    private var events: ProjectionGateway.Events? = null

    override fun createCaptureIntent(context: Context): Intent {
        val manager = context.getSystemService(Context.MEDIA_PROJECTION_SERVICE)
            as MediaProjectionManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            manager.createScreenCaptureIntent(
                android.media.projection.MediaProjectionConfig.createConfigForDefaultDisplay()
            )
        } else {
            manager.createScreenCaptureIntent()
        }
    }

    override fun obtainProjection(
        context: Context,
        resultCode: Int,
        data: Intent,
        events: ProjectionGateway.Events,
        handler: Handler?
    ): MediaProjection? {
        stopProjection()
        this.events = events
        val manager = context.getSystemService(Context.MEDIA_PROJECTION_SERVICE)
            as MediaProjectionManager
        val obtained = try {
            manager.getMediaProjection(resultCode, data)
        } catch (e: Exception) {
            Log.w(TAG, "getMediaProjection failed", e)
            null
        } ?: return null

        val cb = object : MediaProjection.Callback() {
            override fun onStop() {
                events.onProjectionRevoked()
            }

            override fun onCapturedContentVisibilityChanged(isVisible: Boolean) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    events.onCapturedContentVisibilityChanged(isVisible)
                }
            }

            override fun onCapturedContentResize(width: Int, height: Int) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    events.onCapturedContentResize(width, height)
                }
            }
        }
        // API 34+: callback must be registered before createVirtualDisplay.
        obtained.registerCallback(cb, handler)
        callback = cb
        projection = obtained
        events.onProjectionReady(obtained)
        return obtained
    }

    override fun createVirtualDisplay(
        projection: MediaProjection,
        name: String,
        width: Int,
        height: Int,
        densityDpi: Int,
        surface: Surface,
        callback: VirtualDisplay.Callback?,
        handler: Handler?
    ): VirtualDisplay? {
        return try {
            projection.createVirtualDisplay(
                name,
                width,
                height,
                densityDpi,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                surface,
                callback,
                handler
            )
        } catch (e: Exception) {
            Log.w(TAG, "createVirtualDisplay failed", e)
            null
        }
    }

    override fun stopProjection() {
        val current = projection
        projection = null
        val cb = callback
        callback = null
        events = null
        if (current != null && cb != null) {
            try {
                current.unregisterCallback(cb)
            } catch (_: Exception) {
                // Ignore.
            }
        }
        try {
            current?.stop()
        } catch (_: Exception) {
            // Ignore.
        }
    }

    companion object {
        private const val TAG = "ProjectionGateway"
    }
}
