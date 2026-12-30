@file:Suppress("ReturnCount", "LongMethod", "LongParameterList")

package com.dutoo.dutoo.castapp

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.hardware.display.VirtualDisplay
import android.media.MediaFormat
import android.media.projection.MediaProjection
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import com.dutoo.dutoo.AppSessionHolder
import com.dutoo.dutoo.R
import com.dutoo.dutoo.SessionLease
import com.dutoo.dutoo.SessionLeaseKind
import com.dutoo.dutoo.cast.CastAccessUnitBuilder
import com.dutoo.dutoo.cast.CastNotificationModel
import com.dutoo.dutoo.cast.ReverseCastController
import com.dutoo.dutoo.protocol.CastConfig
import com.dutoo.dutoo.protocol.ReverseCastCodec
import com.dutoo.dutoo.protocol.ReverseCastLiveState
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong

/**
 * Foreground mediaProjection service that owns projection / encoder /
 * notification lifecycle (Spec 024 §3.6.2). Talks to [ReverseCastController]
 * through [ProjectionGateway].
 */
class ScreenCastService : Service() {
    private val controller = CastRuntime.controller
    private val gateway: ProjectionGateway = CastRuntime.gateway
    private val encoderFactory: EncoderFactory = CastRuntime.encoderFactory
    private val mainHandler = Handler(Looper.getMainLooper())

    private var projection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var encoder: EncoderSession? = null
    private var castLease: SessionLease? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var macName: String = "Host"
    private var paused: Boolean = false
    private val accessUnitBuilder = CastAccessUnitBuilder()
    private val configSeq = AtomicInteger(1)
    private val frameSeq = AtomicLong(0)

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                requestStop()
                return START_NOT_STICKY
            }
            ACTION_PAUSE -> {
                paused = true
                dispatch(ReverseCastController.Event.UserPause)
                updateNotification()
                return START_STICKY
            }
            ACTION_RESUME -> {
                paused = false
                dispatch(ReverseCastController.Event.UserResume)
                updateNotification()
                return START_STICKY
            }
        }

        macName = intent?.getStringExtra(EXTRA_MAC_NAME)?.ifBlank { null } ?: "Host"
        val resultCode = intent?.getIntExtra(EXTRA_RESULT_CODE, 0) ?: 0
        val data = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent?.getParcelableExtra(EXTRA_RESULT_DATA, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent?.getParcelableExtra(EXTRA_RESULT_DATA)
        }
        ensureChannel()
        // Must enter FGS with mediaProjection type before getMediaProjection (API 34).
        startAsMediaProjectionForeground()
        if (data == null || resultCode == 0) {
            Log.w(TAG, "missing projection consent extras")
            stopSelfSafely()
            return START_NOT_STICKY
        }
        castLease = AppSessionHolder.get(this).acquire(SessionLeaseKind.CAST)
        acquireKeepAwakeLocks()
        val obtained = gateway.obtainProjection(
            context = this,
            resultCode = resultCode,
            data = data,
            events = projectionEvents,
            handler = mainHandler
        )
        if (obtained == null) {
            stopSelfSafely()
            return START_NOT_STICKY
        }
        projection = obtained
        if (!startEncoderAndDisplay(intent)) {
            stopSelfSafely()
            return START_NOT_STICKY
        }
        // When the Activity drove OsConsentGranted → Starting, advance to Live.
        if (controller.state == ReverseCastController.State.Starting) {
            dispatch(ReverseCastController.Event.EncoderReady)
        }
        ReverseCastInputControl.setCastLive(true)
        return START_STICKY
    }

    private fun requestStop() {
        when (controller.state) {
            ReverseCastController.State.Idle -> stopSelfSafely()
            ReverseCastController.State.Stopping -> Unit
            else -> dispatch(ReverseCastController.Event.UserStop)
        }
        if (controller.state == ReverseCastController.State.Idle) {
            stopSelfSafely()
        }
    }

    override fun onDestroy() {
        releaseAll()
        super.onDestroy()
    }

    private val projectionEvents = object : ProjectionGateway.Events {
        override fun onProjectionReady(projection: MediaProjection) {
            // Owned by onStartCommand after obtainProjection returns.
        }

        override fun onProjectionRevoked() {
            dispatch(ReverseCastController.Event.ProjectionRevoked)
            stopSelfSafely()
        }

        override fun onCapturedContentVisibilityChanged(visible: Boolean) {
            dispatch(
                if (visible) {
                    ReverseCastController.Event.ContentVisible
                } else {
                    ReverseCastController.Event.ContentHidden
                }
            )
        }

        override fun onCapturedContentResize(width: Int, height: Int) {
            // API 34+ fires onCapturedContentResize immediately upon virtual display
            // attach. Do not enter Reconfiguring (which clears frameListener without a
            // live reconfigure pipeline); instead request an IDR on resize.
            Log.i(TAG, "onCapturedContentResize ${width}x$height")
            encoder?.requestSyncFrame()
        }
    }

    private fun startEncoderAndDisplay(intent: Intent?): Boolean {
        val width = intent?.getIntExtra(EXTRA_WIDTH, 1280)?.coerceAtLeast(16) ?: 1280
        val height = intent?.getIntExtra(EXTRA_HEIGHT, 720)?.coerceAtLeast(16) ?: 720
        val dpi = intent?.getIntExtra(EXTRA_DENSITY_DPI, 320)?.coerceAtLeast(120) ?: 320
        val bitrate = intent?.getIntExtra(EXTRA_BITRATE_BPS, 6_000_000) ?: 6_000_000
        val fps = intent?.getIntExtra(EXTRA_FPS, 30) ?: 30
        val mime = intent?.getStringExtra(EXTRA_MIME) ?: MediaFormat.MIMETYPE_VIDEO_AVC
        val codecId = if (mime == MediaFormat.MIMETYPE_VIDEO_HEVC) {
            ReverseCastCodec.HEVC
        } else {
            ReverseCastCodec.AVC
        }
        val seq = configSeq.incrementAndGet()
        frameSeq.set(0)
        accessUnitBuilder.clear()
        CastRuntime.frameListener = EncodedFrameListener { bytes, isKeyFrame, ptsUs ->
            val au = accessUnitBuilder.build(isKeyFrame, bytes)
            val nextSeq = frameSeq.incrementAndGet()
            val guard = com.dutoo.dutoo.DeviceHubControl.controlGuard
            val sendBlock = {
                val sent = ReverseCastControl.activeHandler?.sendAccessUnit(
                    configSeq = seq,
                    frameSeq = nextSeq,
                    ptsMs = ptsUs / 1_000L,
                    isKey = isKeyFrame,
                    accessUnit = au
                ) ?: 0
                if (nextSeq == 1L || nextSeq % 60L == 0L) {
                    Log.i(
                        TAG,
                        "sent cast frame #$nextSeq key=$isKeyFrame bytes=${au.size} frags=$sent"
                    )
                }
                Unit
            }
            if (guard != null) guard(sendBlock) else sendBlock()
        }
        val session = encoderFactory.create(
            EncoderConfig(
                mime = mime,
                width = width,
                height = height,
                fps = fps,
                bitrateBps = bitrate,
                hardwarePreferred = true
            )
        ) ?: return false
        val surface = session.inputSurface ?: run {
            session.release()
            return false
        }
        encoder = session
        val proj = projection ?: return false
        virtualDisplay = gateway.createVirtualDisplay(
            projection = proj,
            name = "duetoo-cast",
            width = width,
            height = height,
            densityDpi = dpi,
            surface = surface,
            callback = null,
            handler = mainHandler
        )
        if (virtualDisplay != null) {
            val config = CastConfig(
                configSeq = seq,
                codec = codecId,
                width = width,
                height = height,
                fps = fps,
                rotation = 0
            )
            val guard = com.dutoo.dutoo.DeviceHubControl.controlGuard
            val sendConfigBlock = {
                ReverseCastControl.activeHandler?.sendConfig(config)
                Unit
            }
            if (guard != null) guard(sendConfigBlock) else sendConfigBlock()
            ReverseCastControl.activeHandler?.let { handler ->
                val prev = handler.callbacks
                handler.callbacks = prev.copy(
                    onKeyframeRequest = { encoder?.requestSyncFrame() },
                    onRemoteStop = { reason ->
                        mainHandler.post {
                            dispatch(ReverseCastController.Event.RemoteStop(reason))
                        }
                    },
                    onSessionClosed = {
                        mainHandler.post {
                            dispatch(ReverseCastController.Event.SessionClosed)
                        }
                    }
                )
            }
        }
        return virtualDisplay != null
    }

    private fun dispatch(event: ReverseCastController.Event) {
        val step = controller.onEvent(event)
        for (effect in step.effects) {
            applyEffect(effect)
        }
        if (controller.state == ReverseCastController.State.Idle) {
            stopSelfSafely()
        }
    }

    private fun applyEffect(effect: ReverseCastController.Effect) {
        when (effect) {
            ReverseCastController.Effect.StopFeedingFrames -> {
                CastRuntime.frameListener = null
            }
            is ReverseCastController.Effect.SendCastStop -> {
                ReverseCastControl.activeHandler?.sendStop(effect.reason)
            }
            ReverseCastController.Effect.SendStateLive -> {
                ReverseCastControl.activeHandler?.sendState(ReverseCastLiveState.LIVE)
            }
            ReverseCastController.Effect.SendStatePaused -> {
                ReverseCastControl.activeHandler?.sendState(ReverseCastLiveState.PAUSED_BY_USER)
            }
            ReverseCastController.Effect.SendStateHidden -> {
                ReverseCastControl.activeHandler?.sendState(ReverseCastLiveState.CONTENT_HIDDEN)
            }
            ReverseCastController.Effect.SendStateScreenOff -> {
                ReverseCastControl.activeHandler?.sendState(ReverseCastLiveState.SCREEN_OFF)
            }
            ReverseCastController.Effect.ReleaseEncoder -> {
                CastRuntime.frameListener = null
                encoder?.release()
                encoder = null
            }
            ReverseCastController.Effect.ReleaseVirtualDisplay -> {
                virtualDisplay?.release()
                virtualDisplay = null
            }
            ReverseCastController.Effect.StopProjection -> gateway.stopProjection()
            ReverseCastController.Effect.StopService -> stopSelfSafely()
            ReverseCastController.Effect.CancelNotification ->
                (getSystemService(NOTIFICATION_SERVICE) as NotificationManager)
                    .cancel(CastNotificationModel.NOTIFICATION_ID)
            ReverseCastController.Effect.RequestIdr -> encoder?.requestSyncFrame()
            else -> Unit
        }
        if (controller.state == ReverseCastController.State.Stopping) {
            // Advance ordered release until Idle.
            dispatch(ReverseCastController.Event.ReleaseStepDone)
        }
    }

    private fun acquireKeepAwakeLocks() {
        if (wakeLock?.isHeld != true) {
            val pm = getSystemService(POWER_SERVICE) as? PowerManager
            wakeLock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "duetoo:reverse-cast")?.apply {
                setReferenceCounted(false)
                acquire(MAX_WAKE_LOCK_MS)
            }
        }
        if (wifiLock?.isHeld != true) {
            val wm = applicationContext.getSystemService(WIFI_SERVICE) as? WifiManager
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                @Suppress("DEPRECATION")
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            wifiLock = wm?.createWifiLock(mode, "duetoo:reverse-cast-wifi")?.apply {
                setReferenceCounted(false)
                acquire()
            }
        }
    }

    private fun releaseKeepAwakeLocks() {
        runCatching {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        }
        wakeLock = null
        runCatching {
            if (wifiLock?.isHeld == true) wifiLock?.release()
        }
        wifiLock = null
    }

    private fun releaseAll() {
        encoder?.release()
        encoder = null
        virtualDisplay?.release()
        virtualDisplay = null
        gateway.stopProjection()
        projection = null
        castLease?.release()
        castLease = null
        releaseKeepAwakeLocks()
        (getSystemService(NOTIFICATION_SERVICE) as NotificationManager)
            .cancel(CastNotificationModel.NOTIFICATION_ID)
    }

    private fun stopSelfSafely() {
        ReverseCastInputControl.setCastLive(false)
        releaseAll()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun startAsMediaProjectionForeground() {
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                CastNotificationModel.NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            )
        } else {
            startForeground(CastNotificationModel.NOTIFICATION_ID, notification)
        }
    }

    private fun updateNotification() {
        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(CastNotificationModel.NOTIFICATION_ID, buildNotification())
    }

    private fun buildNotification(): Notification {
        val content = CastNotificationModel.content(macName, paused)
        val builder = NotificationCompat.Builder(this, content.channelId)
            .setContentTitle(content.title)
            .setContentText(
                if (paused) {
                    getString(R.string.cast_notification_text_paused)
                } else {
                    getString(R.string.cast_notification_text)
                }
            )
            .setSmallIcon(R.mipmap.ic_launcher)
            .setOngoing(content.ongoing)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)

        for (action in content.actions) {
            val actionIntent = Intent(this, ScreenCastService::class.java).setAction(action.actionId)
            val pending = PendingIntent.getService(
                this,
                action.actionId.hashCode(),
                actionIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val label = when (action.actionId) {
                CastNotificationModel.ACTION_STOP -> getString(R.string.cast_notification_action_stop)
                CastNotificationModel.ACTION_PAUSE -> getString(R.string.cast_notification_action_pause)
                CastNotificationModel.ACTION_RESUME -> getString(R.string.cast_notification_action_resume)
                else -> action.label
            }
            builder.addAction(0, label, pending)
        }
        return builder.build()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        val existing = manager.getNotificationChannel(CastNotificationModel.CHANNEL_ID)
        if (existing != null) return
        val channel = NotificationChannel(
            CastNotificationModel.CHANNEL_ID,
            getString(R.string.cast_notification_channel_name),
            NotificationManager.IMPORTANCE_LOW
        )
        channel.setShowBadge(false)
        manager.createNotificationChannel(channel)
    }

    companion object {
        private const val TAG = "ScreenCastService"
        private const val MAX_WAKE_LOCK_MS = 4 * 60 * 60 * 1000L
        const val ACTION_STOP: String = CastNotificationModel.ACTION_STOP
        const val ACTION_PAUSE: String = CastNotificationModel.ACTION_PAUSE
        const val ACTION_RESUME: String = CastNotificationModel.ACTION_RESUME
        const val EXTRA_RESULT_CODE: String = "resultCode"
        const val EXTRA_RESULT_DATA: String = "resultData"
        const val EXTRA_MAC_NAME: String = "macName"
        const val EXTRA_WIDTH: String = "width"
        const val EXTRA_HEIGHT: String = "height"
        const val EXTRA_DENSITY_DPI: String = "densityDpi"
        const val EXTRA_BITRATE_BPS: String = "bitrateBps"
        const val EXTRA_FPS: String = "fps"
        const val EXTRA_MIME: String = "mime"

        fun startFromConsent(
            context: Context,
            resultCode: Int,
            data: Intent,
            macName: String = "Mac",
            width: Int = 1280,
            height: Int = 720,
            densityDpi: Int = 320,
            bitrateBps: Int = 6_000_000,
            fps: Int = 30,
            mime: String = MediaFormat.MIMETYPE_VIDEO_AVC
        ) {
            val intent = Intent(context, ScreenCastService::class.java).apply {
                putExtra(EXTRA_RESULT_CODE, resultCode)
                putExtra(EXTRA_RESULT_DATA, data)
                putExtra(EXTRA_MAC_NAME, macName)
                putExtra(EXTRA_WIDTH, width)
                putExtra(EXTRA_HEIGHT, height)
                putExtra(EXTRA_DENSITY_DPI, densityDpi)
                putExtra(EXTRA_BITRATE_BPS, bitrateBps)
                putExtra(EXTRA_FPS, fps)
                putExtra(EXTRA_MIME, mime)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            val intent = Intent(context, ScreenCastService::class.java).setAction(ACTION_STOP)
            context.startService(intent)
        }
    }
}

/**
 * Process-scoped cast runtime shared by [ScreenCastService] and DisplayActivity.
 */
object CastRuntime {
    val controller: ReverseCastController = ReverseCastController()
    val gateway: ProjectionGateway = ProjectionGatewayImpl()

    @Volatile
    var frameListener: EncodedFrameListener? = null

    var encoderFactory: EncoderFactory = DefaultEncoderFactory(
        EncodedFrameListener { bytes, isKeyFrame, ptsUs ->
            frameListener?.onAccessUnit(bytes, isKeyFrame, ptsUs)
        }
    )
}
