package com.dutoo.dutoo

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.os.BatteryManager
import android.os.Build
import com.dutoo.dutoo.protocol.ControlCapabilityHandler
import com.dutoo.dutoo.protocol.ControlPolicyRegistry
import com.dutoo.dutoo.protocol.DeviceFormFactor
import com.dutoo.dutoo.protocol.DeviceHubFeature
import com.dutoo.dutoo.protocol.DeviceHubHandler
import com.dutoo.dutoo.protocol.DeviceOrientation
import com.dutoo.dutoo.protocol.DeviceTelemetry
import com.dutoo.dutoo.protocol.FeatureStartRequest
import com.dutoo.dutoo.protocol.FeatureStartStatus
import com.dutoo.dutoo.protocol.FeatureStartStatusCode
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit

/**
 * Process-scoped coordinator for the Spec 029 `DEVICE_HUB` capability (`0x0040`).
 *
 * Bridges incoming `FEATURE_START_REQUEST` messages to the active foreground
 * [FeatureRequestDelegate] (typically [DisplayActivity]) and periodically pushes
 * lightweight hardware telemetry (model, phone/tablet form factor, battery %, charging).
 */
object DeviceHubControl {
    private const val TELEMETRY_INTERVAL_SECONDS = 30L
    private const val TABLET_MIN_SMALLEST_WIDTH_DP = 600

    interface FeatureRequestDelegate {
        fun onFeatureStartRequested(hostId: ByteArray, request: FeatureStartRequest)
    }

    @Volatile
    var activeHandler: DeviceHubHandler? = null
        private set

    @Volatile
    var pendingFlusher: (() -> Unit)? = null

    @Volatile
    var controlGuard: ((() -> Unit) -> Unit)? = null

    @Volatile
    var delegate: FeatureRequestDelegate? = null

    @Volatile
    private var appContext: Context? = null

    private var activeOwner: Any? = null
    private var telemetryOwner: Any? = null
    private var telemetryScheduler: ScheduledExecutorService? = null

    fun attachContext(context: Context) {
        appContext = context.applicationContext
    }

    fun registerPolicy(registry: ControlPolicyRegistry) {
        DeviceHubHandler.registerPolicy(registry)
    }

    fun handlers(owner: Any? = null): List<ControlCapabilityHandler> {
        var created: DeviceHubHandler? = null
        val handler = DeviceHubHandler(
            onNegotiated = { _ ->
                if (isActiveHandler(created)) {
                    pushTelemetryNow()
                    startPeriodicTelemetry(owner ?: created)
                }
            },
            onFeatureStartRequest = { hostId, request ->
                val target = delegate
                if (target != null) {
                    target.onFeatureStartRequested(hostId, request)
                } else {
                    sendStatus(
                        requestId = request.requestId,
                        feature = request.feature,
                        status = FeatureStartStatusCode.UNAVAILABLE,
                        detail = "Open Duetoo on device"
                    )
                }
            },
            onSessionClosed = {
                stopPeriodicTelemetry(owner ?: created)
            }
        )
        created = handler
        synchronized(this) {
            activeHandler = handler
            if (owner != null) activeOwner = owner
        }
        return listOf(handler)
    }

    @Synchronized
    fun attachSession(owner: Any, flusher: () -> Unit, guard: (() -> Unit) -> Unit) {
        activeOwner = owner
        pendingFlusher = flusher
        controlGuard = guard
    }

    @Synchronized
    private fun isActiveHandler(handler: DeviceHubHandler?): Boolean =
        handler != null && activeHandler === handler

    internal fun isTelemetryRunningForTests(): Boolean = synchronized(this) {
        telemetryScheduler?.let { !it.isShutdown } == true
    }

    fun sendStatus(
        requestId: Long,
        feature: DeviceHubFeature,
        status: FeatureStartStatusCode,
        detail: String = ""
    ) {
        val handler = activeHandler ?: return
        val payload = FeatureStartStatus(requestId, feature, status, detail)
        val guard = controlGuard
        if (guard != null) {
            guard { handler.sendFeatureStatus(payload) }
        } else {
            handler.sendFeatureStatus(payload)
        }
        pendingFlusher?.invoke()
    }

    fun pushTelemetryNow() {
        val handler = activeHandler ?: return
        val telemetry = collectTelemetry(appContext)
        val guard = controlGuard
        if (guard != null) {
            guard { handler.sendTelemetry(telemetry) }
        } else {
            handler.sendTelemetry(telemetry)
        }
        pendingFlusher?.invoke()
    }

    @Synchronized
    fun clearSession(owner: Any? = null) {
        if (owner != null && activeOwner !== owner) return
        stopPeriodicTelemetry(owner)
        activeOwner = null
        pendingFlusher = null
        controlGuard = null
        activeHandler = null
    }

    @Synchronized
    private fun startPeriodicTelemetry(owner: Any? = null) {
        stopPeriodicTelemetry()
        val scheduler = Executors.newSingleThreadScheduledExecutor { runnable ->
            Thread(runnable, "duetoo-telemetry").apply { isDaemon = true }
        }
        scheduler.scheduleAtFixedRate(
            { pushTelemetryNow() },
            TELEMETRY_INTERVAL_SECONDS,
            TELEMETRY_INTERVAL_SECONDS,
            TimeUnit.SECONDS
        )
        telemetryOwner = owner
        telemetryScheduler = scheduler
    }

    @Synchronized
    private fun stopPeriodicTelemetry(owner: Any? = null) {
        if (owner != null && telemetryOwner !== null && telemetryOwner !== owner) return
        telemetryScheduler?.shutdownNow()
        telemetryScheduler = null
        telemetryOwner = null
    }

    fun collectTelemetry(context: Context?): DeviceTelemetry {
        val formFactor = detectFormFactor(context)
        val (batteryPercent, isCharging) = readBattery(context)
        val (widthPx, heightPx, orientation) = readDisplayMetrics(context)
        val model = Build.MODEL.orEmpty().ifBlank { "Android Device" }
        return DeviceTelemetry(
            formFactor = formFactor,
            batteryPercent = batteryPercent,
            isCharging = isCharging,
            modelName = model,
            screenWidthPx = widthPx,
            screenHeightPx = heightPx,
            orientation = orientation
        )
    }

    private fun readPhysicalSize(context: Context): Pair<Int, Int> {
        val wm = context.getSystemService(Context.WINDOW_SERVICE) as? android.view.WindowManager
        if (wm != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = wm.maximumWindowMetrics.bounds
            if (bounds.width() > 0 && bounds.height() > 0) {
                return bounds.width() to bounds.height()
            }
        }
        val dm = android.util.DisplayMetrics()
        @Suppress("DEPRECATION")
        wm?.defaultDisplay?.getRealMetrics(dm)
        if (dm.widthPixels > 0 && dm.heightPixels > 0) {
            return dm.widthPixels to dm.heightPixels
        }
        val fallback = context.resources.displayMetrics
        return fallback.widthPixels.coerceAtLeast(0) to fallback.heightPixels.coerceAtLeast(0)
    }

    private fun readDisplayMetrics(context: Context?): Triple<Int, Int, DeviceOrientation> {
        if (context == null) return Triple(0, 0, DeviceOrientation.UNKNOWN)
        val (w, h) = readPhysicalSize(context)
        val orientation = when {
            w > 0 && h > 0 && h >= w -> DeviceOrientation.PORTRAIT
            w > 0 && h > 0 -> DeviceOrientation.LANDSCAPE
            else -> DeviceOrientation.UNKNOWN
        }
        return Triple(w, h, orientation)
    }

    private fun detectFormFactor(context: Context?): DeviceFormFactor {
        if (context == null) return DeviceFormFactor.UNKNOWN
        val (w, h) = readPhysicalSize(context)
        val density = context.resources.displayMetrics.density.coerceAtLeast(1f)
        val swDp = (minOf(w, h) / density).toInt()
        return if (swDp >= TABLET_MIN_SMALLEST_WIDTH_DP) {
            DeviceFormFactor.TABLET
        } else {
            DeviceFormFactor.PHONE
        }
    }

    private fun readBattery(context: Context?): Pair<Int?, Boolean> {
        if (context == null) return null to false
        val intent = runCatching {
            context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        }.getOrNull() ?: return null to false
        val level = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
        val percent = if (level >= 0 && scale > 0) {
            ((level * 100f) / scale).toInt().coerceIn(0, 100)
        } else {
            null
        }
        val status = intent.getIntExtra(BatteryManager.EXTRA_STATUS, -1)
        val charging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
            status == BatteryManager.BATTERY_STATUS_FULL
        return percent to charging
    }
}
