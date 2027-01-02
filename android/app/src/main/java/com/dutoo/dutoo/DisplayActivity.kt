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
import com.dutoo.dutoo.protocol.ClipboardControl
import com.dutoo.dutoo.protocol.DeviceHubFeature
import com.dutoo.dutoo.protocol.DevicePermission
import com.dutoo.dutoo.protocol.FeatureStartRequest
import com.dutoo.dutoo.protocol.FeatureStartStatusCode
import com.dutoo.dutoo.protocol.PairingUiState
import com.dutoo.dutoo.protocol.PrefsClipboardConsentStore
import com.dutoo.dutoo.protocol.ReverseCastCapability
import com.google.android.material.button.MaterialButton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.concurrent.atomic.AtomicBoolean

@SuppressLint("ClickableViewAccessibility")
@Suppress("LargeClass")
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
    private val webcamPrompter = com.dutoo.dutoo.webcam.WebcamConsentPrompter(this)
    private val sessionObserver = DisplaySessionObserver()
    private var sessionRequested = false
    private var observerAttached = false
    private var videoDecoder: VideoDecoder? = null
    private val decoderLock = Any()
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
    private val receivedVideoFrame = AtomicBoolean(false)
    private var waitingOverlayJob: Job? = null
    private var sharingScreen = false
    private var castCapabilityAvailable = false
    private var sessionApproved = false
    private var pendingReverseCastRequestId: Long? = null
    private var pendingNotificationRequestId: Long? = null
    private var pendingCastAfterAccessibility = false
    private var reverseCastHandlerRef: ReverseCastHandler? = null
    private var reverseCastCallbacks: ReverseCastHandler.Callbacks? = null

    private val deviceHubDelegate = object : DeviceHubControl.FeatureRequestDelegate {
        override fun onFeatureStartRequested(hostId: ByteArray, request: FeatureStartRequest) {
            runOnUiThread {
                handleMacFeatureStartRequest(hostId, request)
            }
        }
    }

    private val screenCaptureLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { result ->
        val pendingReqId = pendingReverseCastRequestId
        pendingReverseCastRequestId = null
        if (result.resultCode != Activity.RESULT_OK || result.data == null) {
            CastRuntime.controller.reset()
            sharingScreen = false
            updateShareCastChip()
            lifecycleScope.launch(Dispatchers.IO) {
                val guard = DeviceHubControl.controlGuard
                val stopBlock = {
                    ReverseCastControl.activeHandler?.sendStop(
                        com.dutoo.dutoo.protocol.ReverseCastReason.OS_CONSENT_DENIED
                    )
                    Unit
                }
                if (guard != null) guard(stopBlock) else stopBlock()
            }
            if (pendingReqId != null) {
                DeviceHubControl.sendStatus(
                    requestId = pendingReqId,
                    feature = DeviceHubFeature.REVERSE_CAST,
                    status = FeatureStartStatusCode.DENIED,
                    detail = "Screen capture cancelled"
                )
            }
            return@registerForActivityResult
        }
        CastRuntime.controller.onEvent(ReverseCastController.Event.OsConsentGranted)
        val (physW, physH, densityDpi, isPhone) = physicalDisplayMetrics()
        // DisplayActivity is locked to landscape, so phones return to portrait
        // immediately after moveTaskToBack(true). Size phone capture in portrait.
        val captureW = if (isPhone) {
            minOf(physW, physH)
        } else {
            physW
        }
        val captureH = if (isPhone) {
            maxOf(physW, physH)
        } else {
            physH
        }
        val probe = EncoderProbe.probe()
        val plan = CastEncodePlan.plan(
            screenWidth = captureW,
            screenHeight = captureH,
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
            densityDpi = densityDpi
        )
        sharingScreen = true
        updateShareCastChip()
        if (pendingReqId != null) {
            DeviceHubControl.sendStatus(
                requestId = pendingReqId,
                feature = DeviceHubFeature.REVERSE_CAST,
                status = FeatureStartStatusCode.STARTED
            )
        }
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
        com.dutoo.dutoo.castapp.ReverseCastInputControl.ensureInitialized(this)
        com.dutoo.dutoo.sharedkm.SharedKmControl.ensureInitialized(this)

        host = intent.getStringExtra(EXTRA_HOST)
            ?: intent.getStringExtra("host")
            ?: ""
        qrUri = intent.getStringExtra(EXTRA_QR_URI)?.takeIf { it.isNotBlank() }
        authIntent = intent.getStringExtra(EXTRA_AUTH_INTENT)
            ?.let { runCatching { AuthIntent.valueOf(it) }.getOrNull() }
            ?: AuthIntent.Manual

        // Handler must be registered before connect so CAPS includes 0x0010.
        AndroidFileTransferBootstrap.start(this)
        DeviceHubControl.attachContext(this)
        DeviceHubControl.delegate = deviceHubDelegate
        com.dutoo.dutoo.notifications.NotificationListenerRebind.ensureBoundIfGranted(this)
        initViews()
        attachSeparateCursorOverlay()
        // A recreated Activity (rotation, system kill) re-attaches to the
        // session the holder already owns; only a fresh launch connects.
        sessionRequested = savedInstanceState != null
        if (savedInstanceState == null) startStreaming()
        if (intent.getBooleanExtra(EXTRA_RETURN_TO_BACKGROUND, false)) {
            moveTaskToBack(true)
        }
    }

    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        DeviceHubControl.pushTelemetryNow()
        com.dutoo.dutoo.sharedkm.SharedKmControl.setExtendedDisplayActive(streamConfigured)
    }

    override fun onStart() {
        super.onStart()
        if (sessionRequested) attachObserver()
    }

    override fun onResume() {
        super.onResume()
        cursorPlaneReceiver?.start()
        webcamPrompter.attach()
        DeviceHubControl.pushTelemetryNow()
        com.dutoo.dutoo.sharedkm.SharedKmControl.setExtendedDisplayActive(
            streamConfigured || sessionApproved
        )
        if (pendingCastAfterAccessibility &&
            com.dutoo.dutoo.castapp.ReverseCastInputControl.isAccessibilityConnected()
        ) {
            pendingCastAfterAccessibility = false
            com.dutoo.dutoo.castapp.ReverseCastInputControl.setUserEnabledForActiveHost(true)
            startReverseCastFlow()
        }
        val pendingNotifId = pendingNotificationRequestId
        if (pendingNotifId != null) {
            pendingNotificationRequestId = null
            if (isNotificationListenerGranted()) {
                com.dutoo.dutoo.notifications.NotificationListenerRebind.ensureBoundIfGranted(this)
                DeviceHubControl.sendStatus(
                    requestId = pendingNotifId,
                    feature = DeviceHubFeature.NOTIFICATIONS,
                    status = FeatureStartStatusCode.STARTED
                )
            } else {
                DeviceHubControl.sendStatus(
                    requestId = pendingNotifId,
                    feature = DeviceHubFeature.NOTIFICATIONS,
                    status = FeatureStartStatusCode.DENIED,
                    detail = "Notification access not enabled"
                )
            }
        }
    }

    private fun handleMacFeatureStartRequest(
        hostId: ByteArray,
        request: FeatureStartRequest
    ) {
        when (request.feature) {
            DeviceHubFeature.EXTEND_DISPLAY, DeviceHubFeature.FILE_DROP -> {
                DeviceHubControl.sendStatus(
                    requestId = request.requestId,
                    feature = request.feature,
                    status = FeatureStartStatusCode.STARTED
                )
            }
            DeviceHubFeature.REVERSE_CAST -> handleMacReverseCastRequest(request)
            DeviceHubFeature.SHARED_CLIPBOARD -> handleMacClipboardRequest(hostId, request)
            DeviceHubFeature.NOTIFICATIONS -> handleMacNotificationRequest(request)
        }
    }

    private fun handleMacReverseCastRequest(request: FeatureStartRequest) {
        if (sharingScreen) {
            DeviceHubControl.sendStatus(
                requestId = request.requestId,
                feature = request.feature,
                status = FeatureStartStatusCode.ALREADY_ACTIVE
            )
            return
        }
        if (!castCapabilityAvailable) {
            DeviceHubControl.sendStatus(
                requestId = request.requestId,
                feature = request.feature,
                status = FeatureStartStatusCode.UNAVAILABLE,
                detail = "Reverse Cast unavailable"
            )
            return
        }
        pendingReverseCastRequestId = request.requestId
        DeviceHubControl.sendStatus(
            requestId = request.requestId,
            feature = request.feature,
            status = FeatureStartStatusCode.AWAITING_PERMISSION
        )
        startReverseCastFlow()
    }

    private fun handleMacClipboardRequest(hostId: ByteArray, request: FeatureStartRequest) {
        val consent = PrefsClipboardConsentStore(this)
        if (consent.allowed(hostId) == true) {
            DeviceHubControl.sendStatus(
                requestId = request.requestId,
                feature = request.feature,
                status = FeatureStartStatusCode.STARTED
            )
            return
        }
        DeviceHubControl.sendStatus(
            requestId = request.requestId,
            feature = request.feature,
            status = FeatureStartStatusCode.AWAITING_PERMISSION
        )
        androidx.appcompat.app.AlertDialog.Builder(this)
            .setTitle("Shared Clipboard")
            .setMessage("Allow ${host.ifBlank { "your Mac" }} to sync clipboard text with this device?")
            .setPositiveButton("Allow") { _, _ ->
                consent.setAllowed(hostId, true)
                ClipboardControl.sharedHandler?.setAllowed(hostId, true, null)
                DeviceHubControl.sendStatus(
                    requestId = request.requestId,
                    feature = request.feature,
                    status = FeatureStartStatusCode.STARTED
                )
            }
            .setNegativeButton("Not Now") { _, _ ->
                DeviceHubControl.sendStatus(
                    requestId = request.requestId,
                    feature = request.feature,
                    status = FeatureStartStatusCode.DENIED,
                    detail = "Clipboard sync declined"
                )
            }
            .setOnCancelListener {
                DeviceHubControl.sendStatus(
                    requestId = request.requestId,
                    feature = request.feature,
                    status = FeatureStartStatusCode.DENIED,
                    detail = "Clipboard sync cancelled"
                )
            }
            .show()
    }

    private fun handleMacNotificationRequest(request: FeatureStartRequest) {
        if (isNotificationListenerGranted()) {
            com.dutoo.dutoo.notifications.NotificationListenerRebind.ensureBoundIfGranted(this)
            DeviceHubControl.sendStatus(
                requestId = request.requestId,
                feature = request.feature,
                status = FeatureStartStatusCode.STARTED
            )
            return
        }
        pendingNotificationRequestId = request.requestId
        DeviceHubControl.sendStatus(
            requestId = request.requestId,
            feature = request.feature,
            status = FeatureStartStatusCode.AWAITING_PERMISSION
        )
        runCatching {
            startActivity(
                android.content.Intent(android.provider.Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
            )
        }.onFailure {
            pendingNotificationRequestId = null
            DeviceHubControl.sendStatus(
                requestId = request.requestId,
                feature = request.feature,
                status = FeatureStartStatusCode.UNAVAILABLE,
                detail = "Cannot open notification settings"
            )
        }
    }

    private fun isNotificationListenerGranted(): Boolean {
        val component = android.content.ComponentName(
            applicationContext,
            com.dutoo.dutoo.notifications.DuetooNotificationListenerService::class.java
        )
        return android.provider.Settings.Secure.getString(
            contentResolver,
            "enabled_notification_listeners"
        ).orEmpty()
            .split(':')
            .any { entry ->
                entry == component.flattenToString() || entry == component.flattenToShortString()
            }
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
                synchronized(decoderLock) {
                    videoDecoder?.release()
                    videoDecoder = null
                }
            }
        })

        val root = findViewById<View>(R.id.displayRoot)
        root.setOnTouchListener { _, event ->
            handleTouch(event)
            true
        }
        root.setOnGenericMotionListener { _, event ->
            handleStylusHover(event)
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
                com.dutoo.dutoo.sharedkm.SharedKmControl.setExtendedDisplayActive(true)
                updateShareCastChip()
                statusText.text = getString(R.string.connected)
                applyFit()
                // FR-096: after HACK, show waiting overlay if no VIDF in 700 ms.
                scheduleWaitingForStreamOverlay()
            }
        }

        override fun onVideoFrame(frame: ByteArray) {
            if (receivedVideoFrame.compareAndSet(false, true)) {
                runOnUiThread {
                    waitingOverlayJob?.cancel()
                    waitingGroup.visibility = View.GONE
                }
            }
            synchronized(decoderLock) {
                videoDecoder?.decode(frame)
            }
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
                        receivedVideoFrame = receivedVideoFrame.get()
                    )
                ) {
                    waitingGroup.visibility = View.VISIBLE
                }
                if (streamConfigured && !receivedVideoFrame.get()) {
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
        if (receivedVideoFrame.get()) {
            waitingGroup.visibility = View.GONE
            return
        }
        waitingOverlayJob = lifecycleScope.launch {
            delay(PairingUiState.WAITING_FOR_STREAM_OVERLAY_MS)
            if (!receivedVideoFrame.get() &&
                WaitingForStreamPolicy.shouldShowAfterHack(
                    millisSinceConfigured = PairingUiState.WAITING_FOR_STREAM_OVERLAY_MS,
                    receivedVideoFrame = receivedVideoFrame.get()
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
            showActiveCastOptionsDialog()
            return
        }
        val inputControl = com.dutoo.dutoo.castapp.ReverseCastInputControl
        if (!inputControl.isAccessibilityConnected()) {
            androidx.appcompat.app.AlertDialog.Builder(this)
                .setTitle(R.string.cast_control_prompt_title)
                .setMessage(R.string.cast_control_prompt_message)
                .setPositiveButton(R.string.cast_control_open_settings) { _, _ ->
                    pendingCastAfterAccessibility = true
                    startActivity(
                        android.content.Intent(android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS)
                    )
                }
                .setNegativeButton(R.string.cast_control_view_only) { _, _ ->
                    inputControl.setUserEnabledForActiveHost(false)
                    startReverseCastFlow()
                }
                .show()
            return
        }
        if (!inputControl.hasConsentDecisionForActiveHost()) {
            androidx.appcompat.app.AlertDialog.Builder(this)
                .setTitle(R.string.cast_control_allow_title)
                .setMessage(R.string.cast_control_allow_message)
                .setPositiveButton(R.string.cast_control_allow_button) { _, _ ->
                    inputControl.setUserEnabledForActiveHost(true)
                    startReverseCastFlow()
                }
                .setNegativeButton(R.string.cast_control_view_only) { _, _ ->
                    inputControl.setUserEnabledForActiveHost(false)
                    startReverseCastFlow()
                }
                .show()
            return
        }
        startReverseCastFlow()
    }

    private fun showActiveCastOptionsDialog() {
        val inputControl = com.dutoo.dutoo.castapp.ReverseCastInputControl
        val toggleLabel = if (inputControl.isUserEnabled()) {
            getString(R.string.cast_control_toggle_off)
        } else {
            getString(R.string.cast_control_toggle_on)
        }
        val items = arrayOf(toggleLabel, getString(R.string.cast_stop_sharing))
        androidx.appcompat.app.AlertDialog.Builder(this)
            .setTitle(R.string.cast_control_options_title)
            .setItems(items) { _, which ->
                if (which == 0) {
                    val enable = !inputControl.isUserEnabled()
                    if (enable && !inputControl.isAccessibilityConnected()) {
                        startActivity(
                            android.content.Intent(
                                android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS
                            )
                        )
                    } else {
                        inputControl.setUserEnabledForActiveHost(enable)
                    }
                } else {
                    stopReverseCastSharing()
                }
            }
            .setNegativeButton(android.R.string.cancel, null)
            .show()
    }

    private fun stopReverseCastSharing() {
        ScreenCastService.stop(this)
        CastRuntime.controller.reset()
        sharingScreen = false
        updateShareCastChip()
    }

    private fun startReverseCastFlow() {
        val handler = ReverseCastControl.activeHandler
        android.util.Log.i(
            "DuetooCast",
            "startReverseCastFlow handler=${handler != null} negotiated=${handler?.negotiated != null} " +
                "controllerState=${CastRuntime.controller.state}"
        )
        if (handler != null && handler.negotiated != null) {
            val callbacks = buildReverseCastCallbacks()
            reverseCastHandlerRef = handler
            reverseCastCallbacks = callbacks
            handler.callbacks = callbacks
            sendReverseCastRequestIfReady(handler)
            return
        }
        screenCaptureLauncher.launch(CastRuntime.gateway.createCaptureIntent(this))
    }

    private fun buildReverseCastCallbacks() = ReverseCastHandler.Callbacks(
        onAccept = { accept ->
            runOnUiThread {
                android.util.Log.i(
                    "DuetooCast",
                    "onAccept received codec=${accept.codec} state=${CastRuntime.controller.state}"
                )
                val step = CastRuntime.controller.onEvent(
                    ReverseCastController.Event.CastAcceptReceived(accept)
                )
                if (step.effects.contains(ReverseCastController.Effect.LaunchOsConsent)) {
                    screenCaptureLauncher.launch(CastRuntime.gateway.createCaptureIntent(this))
                }
            }
        },
        onDecline = { reason ->
            runOnUiThread {
                android.util.Log.w("DuetooCast", "onDecline reason=$reason")
                CastRuntime.controller.reset()
                sharingScreen = false
                updateShareCastChip()
                val pendingReqId = pendingReverseCastRequestId
                pendingReverseCastRequestId = null
                if (pendingReqId != null) {
                    DeviceHubControl.sendStatus(
                        requestId = pendingReqId,
                        feature = DeviceHubFeature.REVERSE_CAST,
                        status = FeatureStartStatusCode.DENIED,
                        detail = "Cast declined"
                    )
                }
            }
        },
        onRemoteStop = { reason ->
            runOnUiThread {
                android.util.Log.i("DuetooCast", "onRemoteStop reason=$reason")
                stopReverseCastSharing()
            }
        },
        onSessionClosed = {
            runOnUiThread { stopReverseCastSharing() }
        }
    )

    private fun sendReverseCastRequestIfReady(handler: ReverseCastHandler) {
        val (physW, physH, densityDpi, _) = physicalDisplayMetrics()
        val phoneParams = EncoderProbe.probe().toPhoneParams()
        if (!sharingScreen) {
            CastRuntime.controller.reset()
        }
        val step = CastRuntime.controller.onEvent(
            ReverseCastController.Event.UserTapsShare(
                capabilityNegotiated = true,
                apiOk = Build.VERSION.SDK_INT >= ReverseCastCapability.MIN_API_LEVEL
            )
        )
        if (!step.effects.contains(ReverseCastController.Effect.SendCastRequest)) return
        val request = CastRequest(
            codecMask = phoneParams?.codecMask ?: ReverseCastCapability.CODEC_AVC,
            screenWidth = physW,
            screenHeight = physH,
            densityDpi = densityDpi,
            sdkInt = Build.VERSION.SDK_INT,
            flags = phoneParams?.flags ?: 0
        )
        lifecycleScope.launch(Dispatchers.IO) {
            val guard = DeviceHubControl.controlGuard
            val sendBlock = {
                val sid = handler.sendRequest(request)
                android.util.Log.i("DuetooCast", "sendRequest streamId=$sid")
            }
            if (guard != null) guard(sendBlock) else sendBlock()
        }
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

    /**
     * Reads the true physical display bounds (ignoring HarmonyOS / OneUI floating-window
     * or split-screen dimensions) so tablets are never misclassified as phones.
     */
    private fun physicalDisplayMetrics(): PhysicalMetrics {
        val resMetrics = resources.displayMetrics
        val density = resMetrics.density.coerceAtLeast(1f)
        val densityDpi = resMetrics.densityDpi
        val (w, h) = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = windowManager.maximumWindowMetrics.bounds
            bounds.width() to bounds.height()
        } else {
            val real = DisplayMetrics()
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay.getRealMetrics(real)
            real.widthPixels to real.heightPixels
        }
        val smallestDp = minOf(w, h) / density
        return PhysicalMetrics(
            widthPx = w,
            heightPx = h,
            densityDpi = densityDpi,
            isPhone = smallestDp < 600f
        )
    }

    private data class PhysicalMetrics(
        val widthPx: Int,
        val heightPx: Int,
        val densityDpi: Int,
        val isPhone: Boolean
    )

    private fun helloForThisDisplay(): HelloMessage {
        val (physW, physH, densityDpi, _) = physicalDisplayMetrics()
        val profiles = AvcCapabilities.decoderProfiles().toMutableList()
        HevcCapabilities.helloProfileOrNull(HevcDecoderProbe.isAvailable())
            ?.let { profiles.add(it) }
        profiles.add(CapabilityGate.controlEntry())
        return HelloMessage(
            version = 3,
            widthPx = physW,
            heightPx = physH,
            densityDpi = densityDpi,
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
        val mime = if (negotiatedHevc) {
            android.media.MediaFormat.MIMETYPE_VIDEO_HEVC
        } else {
            android.media.MediaFormat.MIMETYPE_VIDEO_AVC
        }
        synchronized(decoderLock) {
            videoDecoder?.release()
            videoDecoder = null
            val decoder = VideoDecoder(holder.surface, mime)
            decoder.prepare(videoWidth, videoHeight)
            videoDecoder = decoder
        }
    }

    private fun handleStylusHover(event: MotionEvent): Boolean {
        if (viewOnly || !PenStylusControl.isStylusEvent(event)) return false
        val p0 = VideoLayout.normalized(event.x, event.y, fitted) ?: return false
        return PenStylusControl.handleStylusMotion(event, p0.first, p0.second)
    }

    private fun handleStylusOrPalmRejection(event: MotionEvent): Boolean {
        if (PenStylusControl.isStylusEvent(event)) {
            val p0 = VideoLayout.normalized(event.x, event.y, fitted) ?: return true
            val sent = PenStylusControl.handleStylusMotion(event, p0.first, p0.second)
            return sent || PenStylusControl.activeHandler?.negotiated != null
        }
        return PenStylusControl.shouldSuppressFingerTouch(event.eventTime)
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
        if (handleStylusOrPalmRejection(event)) return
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
        cursorPlaneReceiver?.stop()
        webcamPrompter.detach()
        com.dutoo.dutoo.sharedkm.SharedKmControl.setExtendedDisplayActive(false)
        detachObserver()
    }

    override fun onDestroy() {
        super.onDestroy()
        cursorPlaneReceiver?.stop()
        cursorPlaneReceiver = null
        cursorOverlayView = null
        if (DeviceHubControl.delegate === deviceHubDelegate) {
            DeviceHubControl.delegate = null
        }
        val ownedCallbacks = reverseCastCallbacks
        val castHandler = reverseCastHandlerRef ?: ReverseCastControl.activeHandler
        if (ownedCallbacks != null && castHandler != null && castHandler.callbacks === ownedCallbacks) {
            castHandler.callbacks = ReverseCastHandler.Callbacks()
        }
        reverseCastCallbacks = null
        reverseCastHandlerRef = null
        detachObserver()
        synchronized(decoderLock) {
            videoDecoder?.release()
            videoDecoder = null
        }
        AndroidFileTransferBootstrap.detachActivity(this)
        if (isFinishing) {
            com.dutoo.dutoo.sharedkm.SharedKmControl.setExtendedDisplayActive(false)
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

    private var cursorOverlayView: DisplayCursorOverlayView? = null
    private var cursorPlaneReceiver: CursorPlaneReceiver? = null

    private fun attachSeparateCursorOverlay() {
        val parent = videoSurface.parent as? android.view.ViewGroup ?: return
        val overlay = DisplayCursorOverlayView(this)
        parent.addView(overlay)
        cursorOverlayView = overlay
        cursorPlaneReceiver = CursorPlaneReceiver(
            onPacket = { pkt ->
                overlay.post {
                    overlay.applyCursor(
                        visible = pkt.visible,
                        newShape = pkt.shape,
                        normX = pkt.normX,
                        normY = pkt.normY,
                        surfaceWidth = videoSurface.width,
                        surfaceHeight = videoSurface.height
                    )
                }
            },
            onCursorBitmap = { bmp, hotXRatio, hotYRatio ->
                overlay.post {
                    overlay.updateCursorBitmap(bmp, hotXRatio, hotYRatio)
                }
            }
        )
    }

    companion object {
        const val EXTRA_HOST = "host"
        const val EXTRA_RETURN_TO_BACKGROUND = "duetoo_return_to_background"
        const val EXTRA_QR_URI = "qr_uri"
        const val EXTRA_AUTH_INTENT = "auth_intent"
    }
}
