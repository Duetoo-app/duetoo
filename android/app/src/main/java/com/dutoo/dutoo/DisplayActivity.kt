package com.dutoo.dutoo

import android.annotation.SuppressLint
import android.app.Activity
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.util.DisplayMetrics
import android.view.Gravity
import android.view.MotionEvent
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import com.dutoo.dutoo.cast.CastEncodePlan
import com.dutoo.dutoo.cast.ReverseCastController
import com.dutoo.dutoo.castapp.CastRuntime
import com.dutoo.dutoo.castapp.EncoderProbe
import com.dutoo.dutoo.castapp.ReverseCastControl
import com.dutoo.dutoo.castapp.ReverseCastHandler
import com.dutoo.dutoo.castapp.ScreenCastService
import com.dutoo.dutoo.filetransfer.AndroidFileTransferBootstrap
import com.dutoo.dutoo.filetransfer.ContentUriFileSource
import com.dutoo.dutoo.protocol.AuthFrames
import com.dutoo.dutoo.protocol.AuthIntent
import com.dutoo.dutoo.protocol.CapabilityGate
import com.dutoo.dutoo.protocol.CastRequest
import com.dutoo.dutoo.protocol.ClientAuthState
import com.dutoo.dutoo.protocol.DevicePermission
import com.dutoo.dutoo.protocol.PairingUiState
import com.dutoo.dutoo.protocol.ReverseCastCapability
import com.google.android.material.button.MaterialButton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@SuppressLint("ClickableViewAccessibility")
class DisplayActivity : AppCompatActivity() {

    private lateinit var videoSurface: SurfaceView
    private lateinit var statusOverlay: View
    private lateinit var statusText: TextView
    private lateinit var disconnectButton: MaterialButton
    private lateinit var sendFileButton: MaterialButton
    private lateinit var loadingProgress: ProgressBar
    private lateinit var waitingGroup: View
    private lateinit var viewOnlyChip: TextView
    private lateinit var displayModeChip: TextView
    private lateinit var shareCastChip: TextView
    private lateinit var pairingOverlay: LinearLayout
    private lateinit var pairingHostText: TextView
    private lateinit var pairingCodeText: TextView
    private lateinit var pairingHintText: TextView
    private lateinit var pairingCountdownText: TextView
    private lateinit var pairingCancelButton: MaterialButton

    private val sessionHolder: SessionHolder by lazy { AppSessionHolder.get(this) }
    private val sessionObserver = DisplaySessionObserver()
    private var sessionRequested = false
    private var observerAttached = false
    private var videoDecoder: VideoDecoder? = null
    private var touchHandler: TouchHandler? = null
    private val touchGesturePolicy = TouchGesturePolicy()
    private var lastInVideoX = 0.5f
    private var lastInVideoY = 0.5f
    private var hadFingerDown = false

    private var host: String = ""
    private var qrUri: String? = null
    private var authIntent: AuthIntent = AuthIntent.Manual
    private var videoWidth = 0
    private var videoHeight = 0

    /** Spec 016 Phase C — true when HACK profile is HEVC sentinel. */
    private var negotiatedHevc = false
    private var fitted = FittedVideo(0, 0, 0, 0)
    private var appliedFit: FittedVideo? = null
    private val decoderAttach = DecoderAttach()
    private val touchCoalescer = TouchCoalescer()
    private val touchLock = Any()
    private var touchDraining = false
    private var surfaceGeneration = 0
    private var surfaceWidth = 0
    private var surfaceHeight = 0
    private var viewOnly = true
    private var pairingCountdownJob: Job? = null
    private var pairingDeadlineElapsedMs: Long = 0L
    private var streamConfigured = false
    private var receivedVideoFrame = false
    private var waitingOverlayJob: Job? = null
    private var sharingScreen = false
    private var castCapabilityAvailable = false
    private var sessionApproved = false

    private val screenCaptureLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { result ->
        if (result.resultCode != Activity.RESULT_OK || result.data == null) {
            CastRuntime.controller.onEvent(ReverseCastController.Event.OsConsentDenied)
            sharingScreen = false
            updateShareCastChip()
            return@registerForActivityResult
        }
        CastRuntime.controller.onEvent(ReverseCastController.Event.OsConsentGranted)
        val metrics = resources.displayMetrics
        val probe = EncoderProbe.probe()
        val plan = CastEncodePlan.plan(
            screenWidth = metrics.widthPixels,
            screenHeight = metrics.heightPixels,
            macMaxPixels = probe.maxPixels.coerceAtLeast(1L),
            phoneMaxPixels = probe.maxPixels.coerceAtLeast(1L),
            alignment = probe.alignment
        )
        ScreenCastService.startFromConsent(
            context = this,
            resultCode = result.resultCode,
            data = result.data!!,
            macName = host.ifBlank { "Host" },
            width = plan.size.width,
            height = plan.size.height,
            densityDpi = metrics.densityDpi
        )
        sharingScreen = true
        updateShareCastChip()
        moveTaskToBack(true)
    }

    private val openDocumentLauncher = registerForActivityResult(
        ActivityResultContracts.OpenDocument()
    ) { uri ->
        if (uri == null) return@registerForActivityResult
        lifecycleScope.launch(Dispatchers.IO) {
            val offered = try {
                val source = ContentUriFileSource.open(contentResolver, uri)
                sessionHolder.offerFiles(
                    listOf(Triple(source, source.displayName, source.mimeType))
                )
            } catch (_: Exception) {
                false
            }
            withContext(Dispatchers.Main) {
                if (offered) {
                    Toast.makeText(this@DisplayActivity, R.string.file_send_waiting, Toast.LENGTH_SHORT)
                        .show()
                } else {
                    Toast.makeText(
                        this@DisplayActivity,
                        R.string.file_send_failed,
                        Toast.LENGTH_SHORT
                    ).show()
                }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        hideSystemUI()
        setContentView(R.layout.activity_display)

        host = intent.getStringExtra(EXTRA_HOST)
            ?: intent.getStringExtra("host")
            ?: ""
        qrUri = intent.getStringExtra(EXTRA_QR_URI)?.takeIf { it.isNotBlank() }
        authIntent = intent.getStringExtra(EXTRA_AUTH_INTENT)
            ?.let { runCatching { AuthIntent.valueOf(it) }.getOrNull() }
            ?: AuthIntent.Manual

        // Handler must be registered before connect so CAPS includes 0x0010.
        AndroidFileTransferBootstrap.start(this)
        com.dutoo.dutoo.notifications.NotificationListenerRebind.ensureBoundIfGranted(this)
        initViews()
        // A recreated Activity (rotation, system kill) re-attaches to the
        // session the holder already owns; only a fresh launch connects.
        sessionRequested = savedInstanceState != null
        if (savedInstanceState == null) startStreaming()
    }

    override fun onStart() {
        super.onStart()
        if (sessionRequested) attachObserver()
    }

    private fun initViews() {
        videoSurface = findViewById(R.id.videoSurface)
        statusOverlay = findViewById(R.id.statusOverlay)
        statusText = findViewById(R.id.statusText)
        disconnectButton = findViewById(R.id.disconnectButton)
        sendFileButton = findViewById(R.id.sendFileButton)
        loadingProgress = findViewById(R.id.loadingProgress)
        waitingGroup = findViewById(R.id.waitingGroup)
        viewOnlyChip = findViewById(R.id.viewOnlyChip)
        displayModeChip = findViewById(R.id.displayModeChip)
        shareCastChip = findViewById(R.id.shareCastChip)
        pairingOverlay = findViewById(R.id.pairingOverlay)
        pairingHostText = findViewById(R.id.pairingHostText)
        pairingCodeText = findViewById(R.id.pairingCodeText)
        pairingHintText = findViewById(R.id.pairingHintText)
        pairingCountdownText = findViewById(R.id.pairingCountdownText)
        pairingCancelButton = findViewById(R.id.pairingCancelButton)

        updateViewOnlyChip(true)
        castCapabilityAvailable = ReverseCastCapability.phoneEntry(
            apiLevel = Build.VERSION.SDK_INT,
            params = EncoderProbe.probe().toPhoneParams(),
            sharingEnabled = true
        ) != null
        updateShareCastChip()
        shareCastChip.setOnClickListener { onShareCastChipClicked() }

        disconnectButton.setOnClickListener {
            sessionHolder.disconnect()
            finish()
        }
        sendFileButton.setOnClickListener {
            openDocumentLauncher.launch(arrayOf("*/*"))
        }
        pairingCancelButton.setOnClickListener {
            sessionHolder.disconnect()
            finish()
        }

        touchHandler = TouchHandler()
        videoSurface.holder.addCallback(object : SurfaceHolder.Callback {
            override fun surfaceCreated(holder: SurfaceHolder) {
                surfaceGeneration += 1
            }

            override fun surfaceChanged(
                holder: SurfaceHolder,
                format: Int,
                width: Int,
                height: Int
            ) {
                surfaceWidth = width
                surfaceHeight = height
                bindDecoderIfReady()
            }

            override fun surfaceDestroyed(holder: SurfaceHolder) {
                surfaceWidth = 0
                surfaceHeight = 0
                videoDecoder?.release()
                videoDecoder = null
            }
        })

        val root = findViewById<View>(R.id.displayRoot)
        root.setOnTouchListener { _, event ->
            handleTouch(event)
            true
        }
        root.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            if (videoWidth > 0) applyFit()
        }
    }

    private fun startStreaming() {
        lifecycleScope.launch {
            val hello = withContext(Dispatchers.IO) { helloForThisDisplay() }
            sessionHolder.connect(SessionEndpoint(host, qrUri, authIntent), hello)
            sessionRequested = true
            if (lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) attachObserver()
        }
    }

    private fun attachObserver() {
        if (observerAttached) return
        observerAttached = true
        sessionHolder.attach(sessionObserver)
    }

    private inner class DisplaySessionObserver : SessionObserver {
        override fun onPairingUi(ui: PairingUiState) {
            runOnUiThread { applyPairingUi(ui) }
        }

        override fun onConfigured(config: HandshakeReply.Config) {
            runOnUiThread {
                videoWidth = config.widthPx
                videoHeight = config.heightPx
                negotiatedHevc = config.profile == StreamCodecIds.HEVC_PROFILE_IDC
                streamConfigured = true
                sessionApproved = true
                updateShareCastChip()
                statusText.text = getString(R.string.connected)
                applyFit()
                // FR-096: after HACK, show waiting overlay if no VIDF in 700 ms.
                scheduleWaitingForStreamOverlay()
            }
        }

        override fun onVideoFrame(frame: ByteArray) {
            if (!receivedVideoFrame) {
                receivedVideoFrame = true
                runOnUiThread {
                    waitingOverlayJob?.cancel()
                    waitingGroup.visibility = View.GONE
                }
            }
            videoDecoder?.decode(frame)
        }

        override fun onEnded(reason: SessionEndReason) {
            runOnUiThread { showSessionEnded(reason) }
        }
    }

    private fun showSessionEnded(reason: SessionEndReason) {
        val message = when (reason) {
            SessionEndReason.UserDisconnect, SessionEndReason.UiDismissed -> return
            is SessionEndReason.Failure -> {
                waitingGroup.visibility = View.GONE
                pairingOverlay.visibility = View.GONE
                "Streaming failed: ${reason.message}"
            }
            SessionEndReason.HostClosed, SessionEndReason.DetachedGrace ->
                getString(R.string.disconnected_from_host)
        }
        val length = if (reason is SessionEndReason.Failure) Toast.LENGTH_LONG else Toast.LENGTH_SHORT
        Toast.makeText(this, message, length).show()
        finish()
    }

    private fun applyPairingUi(ui: PairingUiState) {
        when (ui.state) {
            ClientAuthState.Code -> {
                pairingOverlay.visibility = View.VISIBLE
                pairingHostText.text = ui.hostName.ifEmpty { ui.hostAddress }
                pairingCodeText.text = ui.sasFormatted
                pairingHintText.setText(R.string.pairing_enter_code)
                startPairingCountdown(ui.secondsLeft)
            }
            ClientAuthState.WaitingForMac, ClientAuthState.Connecting -> {
                stopPairingCountdown()
                pairingOverlay.visibility = View.VISIBLE
                pairingHostText.text = ui.hostName.ifEmpty { ui.hostAddress }
                pairingCodeText.text = "······"
                pairingHintText.setText(R.string.pairing_waiting)
                pairingCountdownText.text = ""
            }
            ClientAuthState.Approved -> {
                stopPairingCountdown()
                pairingOverlay.visibility = View.GONE
                sessionApproved = true
                viewOnly = ui.permission == DevicePermission.VIEW_ONLY ||
                    ui.showViewOnlyChip
                updateViewOnlyChip(viewOnly)
                updateShareCastChip()
                // Approved but stream not started yet — avoid a black screen.
                if (WaitingForStreamPolicy.shouldShowOnApproved(
                        state = ui.state,
                        streamConfigured = streamConfigured,
                        receivedVideoFrame = receivedVideoFrame
                    )
                ) {
                    waitingGroup.visibility = View.VISIBLE
                }
                if (streamConfigured && !receivedVideoFrame) {
                    scheduleWaitingForStreamOverlay()
                }
            }
            ClientAuthState.Declined,
            ClientAuthState.Expired,
            ClientAuthState.TooManyAttempts,
            ClientAuthState.Failed -> {
                stopPairingCountdown()
                pairingOverlay.visibility = View.GONE
                if (ui.message.isNotEmpty()) {
                    Toast.makeText(this, ui.message, Toast.LENGTH_LONG).show()
                }
            }
        }
        if (ui.state == ClientAuthState.Approved || ui.showViewOnlyChip) {
            viewOnly = ui.permission == DevicePermission.VIEW_ONLY ||
                ui.showViewOnlyChip
            updateViewOnlyChip(viewOnly)
        }
        updateDisplayModeChip(ui.displayMode)
    }

    private fun scheduleWaitingForStreamOverlay() {
        waitingOverlayJob?.cancel()
        if (receivedVideoFrame) {
            waitingGroup.visibility = View.GONE
            return
        }
        waitingOverlayJob = lifecycleScope.launch {
            delay(PairingUiState.WAITING_FOR_STREAM_OVERLAY_MS)
            if (!receivedVideoFrame &&
                WaitingForStreamPolicy.shouldShowAfterHack(
                    millisSinceConfigured = PairingUiState.WAITING_FOR_STREAM_OVERLAY_MS,
                    receivedVideoFrame = receivedVideoFrame
                )
            ) {
                waitingGroup.visibility = View.VISIBLE
            }
        }
    }

    /** Tick the SAS countdown from [secondsLeft] so the UI updates every second. */
    private fun startPairingCountdown(secondsLeft: Int) {
        pairingCountdownJob?.cancel()
        if (secondsLeft <= 0) {
            pairingCountdownText.text = ""
            return
        }
        pairingDeadlineElapsedMs =
            SystemClock.elapsedRealtime() + secondsLeft * 1000L
        pairingCountdownText.text = "${secondsLeft}s"
        pairingCountdownJob = lifecycleScope.launch {
            while (isActive) {
                val remaining =
                    ((pairingDeadlineElapsedMs - SystemClock.elapsedRealtime()) / 1000L)
                        .toInt()
                if (remaining <= 0) {
                    pairingCountdownText.text = "0s"
                    break
                }
                pairingCountdownText.text = "${remaining}s"
                delay(1_000)
            }
        }
    }

    private fun stopPairingCountdown() {
        pairingCountdownJob?.cancel()
        pairingCountdownJob = null
        pairingCountdownText.text = ""
    }

    private fun updateViewOnlyChip(show: Boolean) {
        viewOnly = show
        viewOnlyChip.visibility = if (show) View.VISIBLE else View.GONE
    }

    private fun updateShareCastChip() {
        if (!castCapabilityAvailable || !sessionApproved) {
            shareCastChip.visibility = View.GONE
            return
        }
        shareCastChip.visibility = View.VISIBLE
        if (sharingScreen) {
            shareCastChip.setText(R.string.cast_stop_sharing)
            shareCastChip.setBackgroundResource(R.drawable.bg_sharing_chip)
        } else {
            shareCastChip.setText(R.string.cast_share_this_screen)
            shareCastChip.setBackgroundResource(R.drawable.bg_view_only_chip)
        }
    }

    private fun onShareCastChipClicked() {
        if (sharingScreen) {
            ScreenCastService.stop(this)
            CastRuntime.controller.onEvent(ReverseCastController.Event.UserStop)
            sharingScreen = false
            updateShareCastChip()
            return
        }
        if (!com.dutoo.dutoo.castapp.ReverseCastInputControl.isAccessibilityConnected()) {
            androidx.appcompat.app.AlertDialog.Builder(this)
                .setTitle(R.string.cast_control_prompt_title)
                .setMessage(R.string.cast_control_prompt_message)
                .setPositiveButton(R.string.cast_control_open_settings) { _, _ ->
                    startActivity(
                        android.content.Intent(android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS)
                    )
                }
                .setNegativeButton(R.string.cast_control_view_only) { _, _ ->
                    startReverseCastFlow()
                }
                .show()
            return
        }
        startReverseCastFlow()
    }

    private fun startReverseCastFlow() {
        val handler = ReverseCastControl.activeHandler
        if (handler != null && handler.negotiated != null) {
            handler.callbacks = ReverseCastHandler.Callbacks(
                onAccept = { accept ->
                    runOnUiThread {
                        val step = CastRuntime.controller.onEvent(
                            ReverseCastController.Event.CastAcceptReceived(accept)
                        )
                        if (step.effects.contains(ReverseCastController.Effect.LaunchOsConsent)) {
                            screenCaptureLauncher.launch(
                                CastRuntime.gateway.createCaptureIntent(this)
                            )
                        }
                    }
                },
                onDecline = { reason ->
                    runOnUiThread {
                        CastRuntime.controller.onEvent(
                            ReverseCastController.Event.CastDeclineReceived(reason)
                        )
                        sharingScreen = false
                        updateShareCastChip()
                    }
                },
                onRemoteStop = { reason ->
                    runOnUiThread {
                        ScreenCastService.stop(this)
                        CastRuntime.controller.onEvent(
                            ReverseCastController.Event.RemoteStop(reason)
                        )
                        sharingScreen = false
                        updateShareCastChip()
                    }
                },
                onSessionClosed = {
                    runOnUiThread {
                        ScreenCastService.stop(this)
                        CastRuntime.controller.onEvent(
                            ReverseCastController.Event.SessionClosed
                        )
                        sharingScreen = false
                        updateShareCastChip()
                    }
                }
            )
            val metrics = resources.displayMetrics
            val probe = EncoderProbe.probe()
            val phoneParams = probe.toPhoneParams()
            val step = CastRuntime.controller.onEvent(
                ReverseCastController.Event.UserTapsShare(
                    capabilityNegotiated = true,
                    apiOk = Build.VERSION.SDK_INT >= ReverseCastCapability.MIN_API_LEVEL
                )
            )
            if (step.effects.contains(ReverseCastController.Effect.SendCastRequest)) {
                val request = CastRequest(
                    codecMask = phoneParams?.codecMask ?: ReverseCastCapability.CODEC_AVC,
                    screenWidth = metrics.widthPixels,
                    screenHeight = metrics.heightPixels,
                    densityDpi = metrics.densityDpi,
                    sdkInt = Build.VERSION.SDK_INT,
                    flags = phoneParams?.flags ?: 0
                )
                lifecycleScope.launch(Dispatchers.IO) {
                    handler.sendRequest(request)
                }
            }
            return
        }
        screenCaptureLauncher.launch(CastRuntime.gateway.createCaptureIntent(this))
    }

    private fun updateDisplayModeChip(mode: Int?) {
        when (mode) {
            AuthFrames.DisplayMode.MIRROR -> {
                displayModeChip.setText(R.string.display_mode_mirroring)
                displayModeChip.visibility = View.VISIBLE
            }
            AuthFrames.DisplayMode.EXTEND -> {
                displayModeChip.setText(R.string.display_mode_extended)
                displayModeChip.visibility = View.VISIBLE
            }
            else -> displayModeChip.visibility = View.GONE
        }
    }

    private fun helloForThisDisplay(): HelloMessage {
        val metrics: DisplayMetrics = resources.displayMetrics
        val profiles = AvcCapabilities.decoderProfiles().toMutableList()
        HevcCapabilities.helloProfileOrNull(HevcDecoderProbe.isAvailable())
            ?.let { profiles.add(it) }
        profiles.add(CapabilityGate.controlEntry())
        return HelloMessage(
            version = 3,
            widthPx = metrics.widthPixels,
            heightPx = metrics.heightPixels,
            densityDpi = metrics.densityDpi,
            profiles = profiles
        )
    }

    private fun applyFit() {
        val root = findViewById<View>(R.id.displayRoot)
        if (root.width <= 0 || videoWidth <= 0) return
        val next = VideoLayout.fit(root.width, root.height, videoWidth, videoHeight)
        fitted = next
        val placeChanged = next != appliedFit
        appliedFit = next
        decoderAttach.onConfig(next)
        if (placeChanged) {
            val params = videoSurface.layoutParams as FrameLayout.LayoutParams
            params.width = next.width
            params.height = next.height
            params.gravity = Gravity.START or Gravity.TOP
            params.leftMargin = next.left
            params.topMargin = next.top
            videoSurface.layoutParams = params
        }
        bindDecoderIfReady()
    }

    private fun bindDecoderIfReady() {
        val holder = videoSurface.holder
        if (!holder.surface.isValid) return
        if (!decoderAttach.onSurface(surfaceGeneration, surfaceWidth, surfaceHeight)) return
        videoDecoder?.release()
        val mime = if (negotiatedHevc) {
            android.media.MediaFormat.MIMETYPE_VIDEO_HEVC
        } else {
            android.media.MediaFormat.MIMETYPE_VIDEO_AVC
        }
        val decoder = VideoDecoder(holder.surface, mime)
        decoder.prepare(videoWidth, videoHeight)
        videoDecoder = decoder
    }

    private fun handleTouch(event: MotionEvent) {
        if (event.pointerCount >= 3 && event.actionMasked == MotionEvent.ACTION_POINTER_DOWN) {
            toggleOverlay()
            return
        }
        if (viewOnly) {
            if (event.actionMasked == MotionEvent.ACTION_DOWN) {
                Toast.makeText(this, R.string.view_only_hint, Toast.LENGTH_SHORT).show()
            }
            return
        }
        val action = gestureAction(event.actionMasked) ?: return
        dispatchGesture(event, action)
    }

    private fun gestureAction(masked: Int): GestureAction? = when (masked) {
        MotionEvent.ACTION_DOWN -> GestureAction.DOWN
        MotionEvent.ACTION_MOVE -> GestureAction.MOVE
        MotionEvent.ACTION_UP -> GestureAction.UP
        MotionEvent.ACTION_POINTER_DOWN -> GestureAction.POINTER_DOWN
        MotionEvent.ACTION_POINTER_UP -> GestureAction.POINTER_UP
        MotionEvent.ACTION_CANCEL -> GestureAction.CANCEL
        else -> null
    }

    private fun dispatchGesture(event: MotionEvent, action: GestureAction) {
        val p0 = VideoLayout.normalized(event.x, event.y, fitted)
        if (p0 == null) {
            releaseIfOutsideVideo(action)
            return
        }
        val second = secondNormalizedPoint(event) ?: return
        lastInVideoX = p0.first
        lastInVideoY = p0.second
        val sample = GestureSample(
            pointerCount = event.pointerCount,
            action = action,
            x0 = p0.first,
            y0 = p0.second,
            x1 = second.first,
            y1 = second.second,
            eventTimeMs = event.eventTime
        )
        for (output in touchGesturePolicy.onSample(sample)) {
            trackFinger(output.kind)
            emitGesture(output)
        }
    }

    private fun secondNormalizedPoint(event: MotionEvent): Pair<Float, Float>? {
        if (event.pointerCount < 2) {
            val p0 = VideoLayout.normalized(event.x, event.y, fitted) ?: return null
            return p0
        }
        return VideoLayout.normalized(event.getX(1), event.getY(1), fitted)
    }

    private fun releaseIfOutsideVideo(action: GestureAction) {
        val releasing = action == GestureAction.UP || action == GestureAction.CANCEL
        if (!hadFingerDown || !releasing) return
        emitGesture(GestureOutput(GestureKind.FORCE_UP, lastInVideoX, lastInVideoY))
        hadFingerDown = false
        touchGesturePolicy.reset()
    }

    private fun trackFinger(kind: GestureKind) {
        when (kind) {
            GestureKind.LEFT_DOWN -> hadFingerDown = true
            GestureKind.LEFT_UP, GestureKind.FORCE_UP -> hadFingerDown = false
            else -> Unit
        }
    }

    private fun emitGesture(output: GestureOutput) {
        val handler = touchHandler ?: return
        for (touch in handler.eventsFor(output)) {
            enqueueTouch(touch)
        }
    }

    private fun enqueueTouch(event: TouchEvent) {
        val start = synchronized(touchLock) {
            touchCoalescer.add(event)
            if (touchDraining) {
                false
            } else {
                touchDraining = true
                true
            }
        }
        if (!start) return
        lifecycleScope.launch(Dispatchers.IO) {
            while (true) {
                val batch = synchronized(touchLock) { touchCoalescer.drain() }
                if (batch.isEmpty()) {
                    synchronized(touchLock) {
                        if (touchCoalescer.isEmpty()) {
                            touchDraining = false
                            return@launch
                        }
                    }
                    continue
                }
                for (next in batch) {
                    sessionHolder.writeTouch(next)
                }
            }
        }
    }

    private fun toggleOverlay() {
        statusOverlay.visibility = if (statusOverlay.visibility == View.VISIBLE) {
            View.GONE
        } else {
            View.VISIBLE
        }
    }

    private fun hideSystemUI() {
        window.decorView.systemUiVisibility = (
            View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                or View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                or View.SYSTEM_UI_FLAG_FULLSCREEN
            )
    }

    override fun onStop() {
        super.onStop()
        detachObserver()
    }

    override fun onDestroy() {
        super.onDestroy()
        detachObserver()
        videoDecoder?.release()
        if (isFinishing) {
            AndroidFileTransferBootstrap.stop()
        }
    }

    private fun detachObserver() {
        val dismissed = ReceiverExitPolicy.uiDismissed(
            isFinishing = isFinishing,
            isTaskRemoved = false
        )
        if (observerAttached || dismissed) {
            observerAttached = false
            sessionHolder.detach(sessionObserver, dismissed)
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            hideSystemUI()
            // Spec 022: Android→Mac clipboard read on focus gained.
            ClipboardFocusBridge.onFocusGained(this)
        }
    }

    companion object {
        const val EXTRA_HOST = "host"
        const val EXTRA_QR_URI = "qr_uri"
        const val EXTRA_AUTH_INTENT = "auth_intent"
    }
}
