@file:Suppress("MagicNumber")

package com.dutoo.dutoo.webcam

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import android.util.Size
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import com.dutoo.dutoo.AppSessionHolder
import com.dutoo.dutoo.MainActivity
import com.dutoo.dutoo.R
import com.dutoo.dutoo.SessionLease
import com.dutoo.dutoo.SessionLeaseKind
import com.dutoo.dutoo.castapp.EncodedFrameListener
import com.dutoo.dutoo.castapp.EncoderConfig
import com.dutoo.dutoo.castapp.ScreenEncoder
import com.dutoo.dutoo.protocol.WebcamAccept
import com.dutoo.dutoo.protocol.WebcamCodec
import com.dutoo.dutoo.protocol.WebcamConfig
import com.dutoo.dutoo.protocol.WebcamDeclineReason
import com.dutoo.dutoo.protocol.WebcamFacing
import com.dutoo.dutoo.protocol.WebcamRequest
import com.dutoo.dutoo.protocol.WebcamStopReason
import com.dutoo.dutoo.protocol.WebcamVideoFrame
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong

/**
 * Foreground camera capture service for Spec 027 (`foregroundServiceType="camera"`).
 * Feeds CameraX directly into a `MediaCodec` input surface and streams Annex-B frames over `0x0033`.
 */
class WebcamForegroundService : Service(), LifecycleOwner {
    private val lifecycleRegistry = LifecycleRegistry(this)
    override val lifecycle: Lifecycle get() = lifecycleRegistry
    private val surfaceExecutor = Executors.newSingleThreadExecutor()
    private val seqCounter = AtomicLong(0L)
    private var encoder: ScreenEncoder? = null
    private var cameraProvider: ProcessCameraProvider? = null
    private var camera: Camera? = null
    private var lease: SessionLease? = null
    private var currentFacing: WebcamFacing = WebcamFacing.REAR
    private var currentTorch: Boolean = false
    private var targetWidth: Int = 1920
    private var targetHeight: Int = 1080
    private var targetFps: Int = 30

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        lifecycleRegistry.handleLifecycleEvent(Lifecycle.Event.ON_CREATE)
        lifecycleRegistry.handleLifecycleEvent(Lifecycle.Event.ON_START)
        lifecycleRegistry.handleLifecycleEvent(Lifecycle.Event.ON_RESUME)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopAndRelease(WebcamStopReason.USER, notifyPeer = true)
                return START_NOT_STICKY
            }
            ACTION_FLIP -> {
                currentFacing = currentFacing.toggled()
                rebindCamera()
                return START_STICKY
            }
            ACTION_CONFIG -> {
                val facingCode = intent.getIntExtra(EXTRA_FACING, currentFacing.code)
                val nextFacing = WebcamFacing.fromCode(facingCode) ?: currentFacing
                val nextTorch = intent.getBooleanExtra(EXTRA_TORCH, currentTorch)
                val facingChanged = nextFacing != currentFacing
                currentFacing = nextFacing
                currentTorch = nextTorch
                if (facingChanged) {
                    rebindCamera()
                } else {
                    camera?.cameraControl?.enableTorch(currentTorch)
                }
                return START_STICKY
            }
            else -> {
                startWebcamFromIntent(intent)
                return START_STICKY
            }
        }
    }

    private fun startWebcamFromIntent(intent: Intent?) {
        ensureChannel()
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        val facingCode = intent?.getIntExtra(EXTRA_FACING, WebcamFacing.REAR.code) ?: WebcamFacing.REAR.code
        currentFacing = WebcamFacing.fromCode(facingCode) ?: WebcamFacing.REAR
        targetWidth = ((intent?.getIntExtra(EXTRA_WIDTH, 1920) ?: 1920) / 16).coerceAtLeast(16) * 16
        targetHeight = ((intent?.getIntExtra(EXTRA_HEIGHT, 1080) ?: 1080) / 16).coerceAtLeast(16) * 16
        targetFps = (intent?.getIntExtra(EXTRA_FPS, 30) ?: 30).coerceIn(15, 60)

        if (lease == null) {
            lease = AppSessionHolder.get(this).acquire(SessionLeaseKind.COMPANION)
        }
        startEncoderAndCamera()
    }

    private fun startEncoderAndCamera() {
        encoder?.release()
        val listener = EncodedFrameListener { accessUnit, isKey, ptsUs ->
            val seq = seqCounter.incrementAndGet()
            val frame = WebcamVideoFrame(
                seq = seq,
                ptsMs = (ptsUs / 1_000L).coerceAtLeast(0L),
                isKeyframe = isKey,
                annexB = accessUnit
            )
            WebcamControl.activeHandler?.sendVideoFrame(frame)
        }
        val config = EncoderConfig(
            mime = "video/avc",
            width = targetWidth,
            height = targetHeight,
            fps = targetFps,
            bitrateBps = 4_000_000
        )
        val created = runCatching { ScreenEncoder.create(config, listener) }
            .onFailure { err ->
                Log.e(TAG, "Webcam encoder init failed", err)
                WebcamControl.activeHandler?.sendDecline(WebcamDeclineReason.UNSUPPORTED)
                stopAndRelease(WebcamStopReason.CAMERA_ERROR, notifyPeer = false)
            }
            .getOrNull() ?: return
        encoder = created
        WebcamControl.activeHandler?.sendAccept(
            WebcamAccept(
                codec = WebcamCodec.AVC,
                width = targetWidth,
                height = targetHeight,
                fps = targetFps,
                rotation = 0,
                audioEnabled = false
            )
        )
        val future = ProcessCameraProvider.getInstance(this)
        future.addListener(
            {
                runCatching {
                    cameraProvider = future.get()
                    rebindCamera()
                }.onFailure { err ->
                    Log.e(TAG, "CameraX provider failed", err)
                    stopAndRelease(WebcamStopReason.CAMERA_ERROR, notifyPeer = true)
                }
            },
            ContextCompat.getMainExecutor(this)
        )
    }

    private fun rebindCamera() {
        val provider = cameraProvider ?: return
        val enc = encoder ?: return
        val selector = if (currentFacing == WebcamFacing.FRONT) {
            CameraSelector.DEFAULT_FRONT_CAMERA
        } else {
            CameraSelector.DEFAULT_BACK_CAMERA
        }

        @Suppress("DEPRECATION")
        val preview = Preview.Builder()
            .setTargetResolution(Size(targetWidth, targetHeight))
            .build()
        preview.setSurfaceProvider(surfaceExecutor) { request ->
            request.provideSurface(enc.inputSurface, surfaceExecutor) { }
        }
        runCatching {
            provider.unbindAll()
            camera = provider.bindToLifecycle(this, selector, preview)
            camera?.cameraControl?.enableTorch(currentTorch && currentFacing == WebcamFacing.REAR)
        }.onFailure { err ->
            Log.e(TAG, "CameraX bind failed", err)
            stopAndRelease(WebcamStopReason.CAMERA_ERROR, notifyPeer = true)
        }
    }

    private fun stopAndRelease(reason: WebcamStopReason, notifyPeer: Boolean) {
        if (notifyPeer) {
            WebcamControl.activeHandler?.sendStop(reason)
        }
        runCatching { cameraProvider?.unbindAll() }
        camera = null
        encoder?.release()
        encoder = null
        lease?.release()
        lease = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        lifecycleRegistry.handleLifecycleEvent(Lifecycle.Event.ON_DESTROY)
        runCatching { cameraProvider?.unbindAll() }
        encoder?.release()
        encoder = null
        lease?.release()
        lease = null
        surfaceExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun ensureChannel() {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            getString(R.string.webcam_notification_channel),
            NotificationManager.IMPORTANCE_LOW
        ).apply { setShowBadge(false) }
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(): Notification {
        val openPending = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val flipPending = PendingIntent.getService(
            this,
            1,
            Intent(this, WebcamForegroundService::class.java).apply { action = ACTION_FLIP },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val stopPending = PendingIntent.getService(
            this,
            2,
            Intent(this, WebcamForegroundService::class.java).apply { action = ACTION_STOP },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(getString(R.string.webcam_notification_title))
            .setContentText(getString(R.string.webcam_notification_text))
            .setOngoing(true)
            .setContentIntent(openPending)
            .addAction(0, getString(R.string.webcam_notification_flip), flipPending)
            .addAction(0, getString(R.string.webcam_notification_stop), stopPending)
            .build()
    }

    companion object {
        private const val TAG = "DuetooWebcam"
        private const val CHANNEL_ID = "duetoo_webcam_v1"
        private const val NOTIFICATION_ID = 2701
        private const val ACTION_START = "com.dutoo.dutoo.webcam.START"
        private const val ACTION_STOP = "com.dutoo.dutoo.webcam.STOP"
        private const val ACTION_FLIP = "com.dutoo.dutoo.webcam.FLIP"
        private const val ACTION_CONFIG = "com.dutoo.dutoo.webcam.CONFIG"
        private const val EXTRA_FACING = "facing"
        private const val EXTRA_WIDTH = "width"
        private const val EXTRA_HEIGHT = "height"
        private const val EXTRA_FPS = "fps"
        private const val EXTRA_TORCH = "torch"

        fun start(context: Context, request: WebcamRequest) {
            val intent = Intent(context.applicationContext, WebcamForegroundService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_FACING, request.facing.code)
                putExtra(EXTRA_WIDTH, request.width)
                putExtra(EXTRA_HEIGHT, request.height)
                putExtra(EXTRA_FPS, request.fps)
            }
            runCatching { ContextCompat.startForegroundService(context.applicationContext, intent) }
        }

        fun updateConfig(context: Context, config: WebcamConfig) {
            val intent = Intent(context.applicationContext, WebcamForegroundService::class.java).apply {
                action = ACTION_CONFIG
                putExtra(EXTRA_FACING, config.facing.code)
                putExtra(EXTRA_TORCH, config.torch)
            }
            runCatching { context.applicationContext.startService(intent) }
        }

        fun stop(context: Context) {
            val intent = Intent(context.applicationContext, WebcamForegroundService::class.java)
                .apply { action = ACTION_STOP }
            runCatching { context.applicationContext.stopService(intent) }
        }
    }
}
