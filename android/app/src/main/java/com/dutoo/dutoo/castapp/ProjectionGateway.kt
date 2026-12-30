@file:Suppress("LongParameterList")

package com.dutoo.dutoo.castapp

import android.content.Context
import android.content.Intent
import android.hardware.display.VirtualDisplay
import android.media.projection.MediaProjection
import android.os.Handler
import android.view.Surface

/**
 * Mediation between Android MediaProjection lifecycle and the pure
 * [com.dutoo.dutoo.cast.ReverseCastController] (Spec 024 §3.6.2).
 *
 * Fake implementations drive unit tests without a device.
 */
interface ProjectionGateway {
    interface Events {
        fun onProjectionReady(projection: MediaProjection)

        fun onProjectionRevoked()

        fun onCapturedContentVisibilityChanged(visible: Boolean)

        fun onCapturedContentResize(width: Int, height: Int)
    }

    fun createCaptureIntent(context: Context): Intent

    /**
     * Registers the MediaProjection callback (required before VirtualDisplay on
     * API 34+), then returns the projection for [resultCode]/[data].
     */
    fun obtainProjection(
        context: Context,
        resultCode: Int,
        data: Intent,
        events: Events,
        handler: Handler?
    ): MediaProjection?

    fun createVirtualDisplay(
        projection: MediaProjection,
        name: String,
        width: Int,
        height: Int,
        densityDpi: Int,
        surface: Surface,
        callback: VirtualDisplay.Callback?,
        handler: Handler?
    ): VirtualDisplay?

    fun stopProjection()
}
