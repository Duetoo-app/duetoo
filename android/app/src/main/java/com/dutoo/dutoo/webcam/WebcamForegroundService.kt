@file:Suppress("MagicNumber", "TooManyFunctions")

package com.dutoo.dutoo.webcam

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.util.Log
import android.util.Range
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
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
import java.util.concurrent.atomic.AtomicLong

/**
 * Foreground camera capture service for Spec 027 (`foregroundServiceType="camera"`).
 * Uses Android `Camera2` (`TEMPLATE_RECORD`) directly into a `MediaCodec` input surface
 * so every Android device streams H.264 Annex-B frames cleanly over `0x0033 WEBCAM_MIC`.
 */
class WebcamForegroundService : Service() {
    private val seqCounter = AtomicLong(0L)
    private var cameraThread: HandlerThread? = null
    private var cameraHandler: Handler? = null
    private var encoder: ScreenEncoder? = null
    private var cameraDevice: CameraDevice? = null
    private var captureSession: CameraCaptureSession? = null
    private var lease: SessionLease? = null
    private var currentFacing: WebcamFacing = WebcamFacing.REAR
    private var currentTorch: Boolean = false
    private var targetWidth: Int = DEFAULT_WIDTH
    private var targetHeight: Int = DEFAULT_HEIGHT
    private var targetFps: Int = DEFAULT_FPS

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        val thread = HandlerThread("duetoo-webcam-cam2").apply { start() }
        cameraThread = thread
        cameraHandler = Handler(thread.looper)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopAndRelease(WebcamStopReason.USER, notifyPeer = true)
                return START_NOT_STICKY
            }
            ACTION_FLIP -> {
                currentFacing = currentFacing.toggled()
                openCamera()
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
                    openCamera()
                } else {
                    applyTorchToActiveSession()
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
        // 1280x720 is 16-aligned, universally supported by front & rear cameras, and keeps
        // H.264 keyframes well under the 64 KB control frame ceiling.
        targetWidth = DEFAULT_WIDTH
        targetHeight = DEFAULT_HEIGHT
        targetFps = (intent?.getIntExtra(EXTRA_FPS, DEFAULT_FPS) ?: DEFAULT_FPS).coerceIn(15, 30)

        if (lease == null) {
            lease = AppSessionHolder.get(this).acquire(SessionLeaseKind.COMPANION)
        }
        startEncoderAndCamera()
    }

    private fun startEncoderAndCamera() {
        closeCamera()
        encoder?.release()
        val listener = EncodedFrameListener { accessUnit, isKey, ptsUs ->
            if (accessUnit.size > MAX_VIDEO_BODY_BYTES) return@EncodedFrameListener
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
            bitrateBps = DEFAULT_BITRATE_BPS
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
        openCamera()
    }

    @SuppressLint("MissingPermission")
    private fun openCamera() {
        val handler = cameraHandler ?: return
        val hasPerm = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.CAMERA
        ) == PackageManager.PERMISSION_GRANTED
        if (!hasPerm) {
            stopAndRelease(WebcamStopReason.CAMERA_ERROR, notifyPeer = true)
            return
        }
        closeCamera()
        val manager = getSystemService(Context.CAMERA_SERVICE) as? CameraManager ?: return
        val cameraId = findCameraId(manager, currentFacing) ?: return
        runCatching {
            manager.openCamera(
                cameraId,
                object : CameraDevice.StateCallback() {
                    override fun onOpened(camera: CameraDevice) {
                        cameraDevice = camera
                        startCaptureSession(camera)
                    }

                    override fun onDisconnected(camera: CameraDevice) {
                        camera.close()
                        if (cameraDevice === camera) cameraDevice = null
                    }

                    override fun onError(camera: CameraDevice, error: Int) {
                        Log.e(TAG, "Camera2 device error=$error")
                        camera.close()
                        if (cameraDevice === camera) cameraDevice = null
                        stopAndRelease(WebcamStopReason.CAMERA_ERROR, notifyPeer = true)
                    }
                },
                handler
            )
        }.onFailure { err ->
            Log.e(TAG, "Camera2 openCamera failed", err)
            stopAndRelease(WebcamStopReason.CAMERA_ERROR, notifyPeer = true)
        }
    }

    @Suppress("DEPRECATION")
    private fun startCaptureSession(camera: CameraDevice) {
        val surface = encoder?.inputSurface ?: return
        val handler = cameraHandler ?: return
        runCatching {
            camera.createCaptureSession(
                listOf(surface),
                object : CameraCaptureSession.StateCallback() {
                    override fun onConfigured(session: CameraCaptureSession) {
                        captureSession = session
                        applyRepeatingRequest(camera, session, surface)
                    }

                    override fun onConfigureFailed(session: CameraCaptureSession) {
                        Log.e(TAG, "Camera2 capture session configure failed")
                        stopAndRelease(WebcamStopReason.CAMERA_ERROR, notifyPeer = true)
                    }
                },
                handler
            )
        }.onFailure { err ->
            Log.e(TAG, "Camera2 createCaptureSession failed", err)
            stopAndRelease(WebcamStopReason.CAMERA_ERROR, notifyPeer = true)
        }
    }

    private fun applyTorchToActiveSession() {
        val camera = cameraDevice ?: return
        val session = captureSession ?: return
        val surface = encoder?.inputSurface ?: return
        applyRepeatingRequest(camera, session, surface)
    }

    private fun applyRepeatingRequest(
        camera: CameraDevice,
        session: CameraCaptureSession,
        surface: android.view.Surface
    ) {
        val handler = cameraHandler ?: return
        runCatching {
            val builder = camera.createCaptureRequest(CameraDevice.TEMPLATE_RECORD).apply {
                addTarget(surface)
                set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_VIDEO)
                set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, Range(15, targetFps))
                val flashMode = if (currentTorch && currentFacing == WebcamFacing.REAR) {
                    CaptureRequest.FLASH_MODE_TORCH
                } else {
                    CaptureRequest.FLASH_MODE_OFF
                }
                set(CaptureRequest.FLASH_MODE, flashMode)
            }
            session.setRepeatingRequest(builder.build(), null, handler)
        }.onFailure { err ->
            Log.e(TAG, "Camera2 setRepeatingRequest failed", err)
        }
    }

    private fun findCameraId(manager: CameraManager, facing: WebcamFacing): String? {
        val wanted = if (facing == WebcamFacing.FRONT) {
            CameraCharacteristics.LENS_FACING_FRONT
        } else {
            CameraCharacteristics.LENS_FACING_BACK
        }
        val ids = runCatching { manager.cameraIdList }.getOrNull().orEmpty()
        for (id in ids) {
            val lens = runCatching {
                manager.getCameraCharacteristics(id).get(CameraCharacteristics.LENS_FACING)
            }.getOrNull()
            if (lens == wanted) return id
        }
        return ids.firstOrNull()
    }

    private fun closeCamera() {
        runCatching { captureSession?.close() }
        captureSession = null
        runCatching { cameraDevice?.close() }
        cameraDevice = null
    }

    private fun stopAndRelease(reason: WebcamStopReason, notifyPeer: Boolean) {
        if (notifyPeer) {
            WebcamControl.activeHandler?.sendStop(reason)
        }
        closeCamera()
        encoder?.release()
        encoder = null
        lease?.release()
        lease = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        closeCamera()
        encoder?.release()
        encoder = null
        lease?.release()
        lease = null
        cameraThread?.quitSafely()
        cameraThread = null
        cameraHandler = null
        super.onDestroy()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            getString(R.string.webcam_notification_channel),
            NotificationManager.IMPORTANCE_LOW
        )
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(): Notification {
        val openIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val flipIntent = PendingIntent.getService(
            this,
            1,
            Intent(this, WebcamForegroundService::class.java).setAction(ACTION_FLIP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val stopIntent = PendingIntent.getService(
            this,
            2,
            Intent(this, WebcamForegroundService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(getString(R.string.webcam_notification_title))
            .setContentText(getString(R.string.webcam_notification_text))
            .setOngoing(true)
            .setContentIntent(openIntent)
            .addAction(0, getString(R.string.webcam_notification_flip), flipIntent)
            .addAction(0, getString(R.string.webcam_notification_stop), stopIntent)
            .build()
    }

    companion object {
        private const val TAG = "WebcamForegroundService"
        private const val CHANNEL_ID = "duetoo_webcam"
        private const val NOTIFICATION_ID = 7104
        private const val DEFAULT_WIDTH = 1280
        private const val DEFAULT_HEIGHT = 720
        private const val DEFAULT_FPS = 30
        private const val DEFAULT_BITRATE_BPS = 1_500_000
        private const val MAX_VIDEO_BODY_BYTES = 58_000
        private const val ACTION_START = "com.dutoo.dutoo.action.WEBCAM_START"
        private const val ACTION_STOP = "com.dutoo.dutoo.action.WEBCAM_STOP"
        private const val ACTION_FLIP = "com.dutoo.dutoo.action.WEBCAM_FLIP"
        private const val ACTION_CONFIG = "com.dutoo.dutoo.action.WEBCAM_CONFIG"
        private const val EXTRA_FACING = "facing"
        private const val EXTRA_WIDTH = "width"
        private const val EXTRA_HEIGHT = "height"
        private const val EXTRA_FPS = "fps"
        private const val EXTRA_TORCH = "torch"

        fun start(context: Context, request: WebcamRequest) {
            val intent = Intent(context, WebcamForegroundService::class.java)
                .setAction(ACTION_START)
                .putExtra(EXTRA_FACING, request.facing.code)
                .putExtra(EXTRA_WIDTH, request.width)
                .putExtra(EXTRA_HEIGHT, request.height)
                .putExtra(EXTRA_FPS, request.fps)
            ContextCompat.startForegroundService(context, intent)
        }

        fun updateConfig(context: Context, config: WebcamConfig) {
            val intent = Intent(context, WebcamForegroundService::class.java)
                .setAction(ACTION_CONFIG)
                .putExtra(EXTRA_FACING, config.facing.code)
                .putExtra(EXTRA_TORCH, config.torch)
            runCatching { context.startService(intent) }
        }

        fun stop(context: Context) {
            runCatching { context.stopService(Intent(context, WebcamForegroundService::class.java)) }
        }
    }
}
