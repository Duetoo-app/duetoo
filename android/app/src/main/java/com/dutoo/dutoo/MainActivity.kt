package com.dutoo.dutoo

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Bundle
import android.view.View
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AlertDialog
import androidx.appcompat.app.AppCompatActivity
import androidx.lifecycle.lifecycleScope
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.dutoo.dutoo.filetransfer.PrefsFileTransferReceiveSettings
import com.dutoo.dutoo.protocol.AuthIntent
import com.dutoo.dutoo.protocol.DiscoveredHost
import com.dutoo.dutoo.protocol.DiscoverySavedMatch
import com.dutoo.dutoo.protocol.NetworkClients
import com.dutoo.dutoo.protocol.PrefsHostPinStore
import com.dutoo.dutoo.protocol.QrPairingPayload
import com.dutoo.dutoo.protocol.SavedHostRow
import com.dutoo.dutoo.protocol.SavedHostsPresenter
import com.dutoo.dutoo.protocol.TransportCrypto
import com.google.android.material.button.MaterialButton
import com.google.android.material.materialswitch.MaterialSwitch
import com.google.android.material.textfield.TextInputEditText
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : AppCompatActivity() {

    private lateinit var ipInput: TextInputEditText
    private lateinit var connectButton: MaterialButton
    private lateinit var scanQrButton: MaterialButton
    private lateinit var autoDiscoverButton: MaterialButton
    private lateinit var cableButton: MaterialButton
    private lateinit var savedHostsSection: View
    private lateinit var savedHostsList: RecyclerView
    private lateinit var savedHostsEmpty: TextView
    private lateinit var progressBar: ProgressBar
    private lateinit var statusLine: TextView
    private var cableAdb = false

    private val discovery by lazy { DiscoveryService(this) }
    private val hostPinStore by lazy { PrefsHostPinStore(this) }
    private val autoConnectSettings by lazy { PrefsAutoConnectSettings(this) }
    private var autoConnect: AutoConnectCoordinator? = null
    private var hostTrustObserver: HostTrustObserver? = null
    private lateinit var savedHostsAdapter: SavedHostsAdapter
    private val webcamPrompter = com.dutoo.dutoo.webcam.WebcamConsentPrompter(this)

    private val qrScannerLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { result ->
        if (result.resultCode != RESULT_OK) return@registerForActivityResult
        val data = result.data ?: return@registerForActivityResult
        val raw = data.getStringExtra(QrScannerActivity.EXTRA_RAW_URI)
        if (raw.isNullOrBlank()) return@registerForActivityResult
        QrPairingPayload.parse(raw).onSuccess { payload ->
            connectWithQr(payload, rawUri = raw)
        }.onFailure { error ->
            Toast.makeText(
                this,
                QrScanPolicy.messageForParseFailure(error),
                Toast.LENGTH_SHORT
            ).show()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!TransportCrypto.isAeadAvailable(Build.VERSION.SDK_INT)) {
            setContentView(R.layout.activity_main)
            AlertDialog.Builder(this)
                .setTitle(R.string.app_name)
                .setMessage(
                    "This Android version cannot secure the Duetoo connection " +
                        "(ChaCha20-Poly1305 requires API 28+). Please update Android."
                )
                .setCancelable(false)
                .setPositiveButton(android.R.string.ok) { _, _ -> finish() }
                .show()
            return
        }
        setContentView(R.layout.activity_main)

        initViews()
        com.dutoo.dutoo.castapp.ReverseCastInputControl.ensureInitialized(this)
        com.dutoo.dutoo.sharedkm.SharedKmControl.ensureInitialized(this)
        webcamPrompter.attach()
        BrandLockupPlayer.bind(findViewById(R.id.logoImage))
        val observer = HostTrustObserver { event ->
            when (event) {
                is HostTrustEvent.Paired -> {
                    val hex = event.hostId.joinToString("") { "%02x".format(it) }
                    autoConnectSettings.markPaired(hex)
                    autoConnectSettings.setNeedsPairing(hex, false)
                    com.dutoo.dutoo.wake.CompanionWakeService.startIfConfigured(this)
                    runOnUiThread { maybePromptOverlayPermission() }
                }
                is HostTrustEvent.Revoked -> {
                    val hex = event.hostId.joinToString("") { "%02x".format(it) }
                    autoConnectSettings.setNeedsPairing(hex, true)
                }
                is HostTrustEvent.Forgotten -> Unit
            }
        }
        hostTrustObserver = observer
        AppHostTrust.broadcaster.register(observer, "auto-connect-settings")
        com.dutoo.dutoo.wake.CompanionWakeService.startIfConfigured(this)
        requestNotificationsPermissionIfNeeded()
        if (com.dutoo.dutoo.protocol.PrefsHostPinStore(this).list().isNotEmpty()) {
            maybePromptOverlayPermission()
        }
        handleIntent(intent)
    }

    override fun onNewIntent(intent: Intent?) {
        super.onNewIntent(intent)
        intent?.let { handleIntent(it) }
    }

    private fun initViews() {
        ipInput = findViewById(R.id.ipInput)
        connectButton = findViewById(R.id.connectButton)
        scanQrButton = findViewById(R.id.scanQrButton)
        autoDiscoverButton = findViewById(R.id.autoDiscoverButton)
        cableButton = findViewById(R.id.cableButton)
        savedHostsSection = findViewById(R.id.savedHostsSection)
        savedHostsList = findViewById(R.id.savedHostsList)
        savedHostsEmpty = findViewById(R.id.savedHostsEmpty)
        progressBar = findViewById(R.id.progressBar)
        statusLine = findViewById(R.id.statusLine)
        savedHostsAdapter = SavedHostsAdapter(
            onReconnect = { row ->
                val target = row.reconnectAddress.ifBlank { ipInput.text?.toString() ?: "" }
                if (target.isNotBlank()) {
                    ipInput.setText(target)
                    connectToHost(target)
                }
            },
            onForget = { forgetSavedHost(it) }
        )
        savedHostsList.layoutManager = LinearLayoutManager(this)
        savedHostsList.adapter = savedHostsAdapter

        connectButton.setOnClickListener {
            val host = ipInput.text?.toString()?.trim() ?: ""
            if (host.isNotEmpty()) {
                connectToHost(host)
            } else {
                Toast.makeText(this, "Please enter IP address", Toast.LENGTH_SHORT).show()
            }
        }

        val hasCamera = packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY) ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA)
        scanQrButton.visibility = if (QrScanPolicy.shouldShowScanButton(hasCamera)) {
            View.VISIBLE
        } else {
            View.GONE
        }
        scanQrButton.setOnClickListener {
            qrScannerLauncher.launch(Intent(this, QrScannerActivity::class.java))
        }

        autoDiscoverButton.setOnClickListener {
            autoDiscover()
        }

        cableButton.setOnClickListener { onCableButtonClicked() }

        // Load saved IP
        val prefs = getSharedPreferences("settings", MODE_PRIVATE)
        val savedIp = prefs.getString("last_ip", "")
        ipInput.setText(savedIp)

        val askBeforeSavingSwitch = findViewById<MaterialSwitch>(R.id.askBeforeSavingSwitch)
        askBeforeSavingSwitch.isChecked = PrefsFileTransferReceiveSettings.askBeforeSaving(this)
        askBeforeSavingSwitch.setOnCheckedChangeListener { _, isChecked ->
            PrefsFileTransferReceiveSettings.setAskBeforeSaving(this, isChecked)
        }

        val sharedKmSwitch = findViewById<MaterialSwitch>(R.id.sharedKmSwitch)
        sharedKmSwitch.isChecked = com.dutoo.dutoo.sharedkm.SharedKmControl.isGlobalEnabled(this)
        sharedKmSwitch.setOnCheckedChangeListener { _, isChecked ->
            com.dutoo.dutoo.sharedkm.SharedKmControl.setGlobalEnabled(this, isChecked)
            if (isChecked && !com.dutoo.dutoo.sharedkm.SharedKmControl.isAccessibilityConnected()) {
                AlertDialog.Builder(this)
                    .setTitle(R.string.cast_control_prompt_title)
                    .setMessage(R.string.cast_control_prompt_message)
                    .setPositiveButton(R.string.cast_control_open_settings) { _, _ ->
                        startActivity(
                            Intent(android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS)
                        )
                    }
                    .setNegativeButton(android.R.string.cancel, null)
                    .show()
            }
        }
    }

    private fun onCableButtonClicked() {
        val button = CableButtonDecision(
            buttonVisible = cableButton.visibility == View.VISIBLE,
            assumeAdbEnabled = cableAdb
        )
        val blocked = CableConnectPolicy.onCableTapped(button, tunnelOpen = null)
        if (blocked.state == CableConnectState.DEBUGGING_OFF) {
            statusLine.text = getString(R.string.cable_debugging)
            return
        }
        statusLine.text = getString(R.string.cable_probing)
        lifecycleScope.launch {
            val open = withContext(Dispatchers.IO) {
                CableTunnelProbe.isOpen(
                    CableLink.HOST,
                    CableConnectPolicy.PROBE_TIMEOUT_MS
                )
            }
            applyCableProbeResult(button, open)
        }
    }

    private fun applyCableProbeResult(button: CableButtonDecision, open: Boolean) {
        when (CableConnectPolicy.onCableTapped(button, tunnelOpen = open).state) {
            CableConnectState.TUNNEL_CLOSED -> {
                statusLine.text = getString(R.string.cable_tunnel)
            }
            CableConnectState.CONNECTING -> {
                connectToHost(
                    CableLink.HOST,
                    remember = false,
                    failureMessage = getString(R.string.cable_tunnel)
                )
            }
            CableConnectState.DEBUGGING_OFF -> {
                statusLine.text = getString(R.string.cable_debugging)
            }
            else -> Unit
        }
    }

    private fun handleIntent(intent: Intent) {
        val wakeIp = intent.getStringExtra(EXTRA_WAKE_HOST_IP).orEmpty().trim()
        if (wakeIp.isNotEmpty()) {
            val wakePort = intent.getIntExtra(EXTRA_WAKE_HOST_PORT, 7100)
            val endpoint = "$wakeIp:$wakePort"
            ipInput.setText(endpoint)
            connectToHost(endpoint)
            return
        }
        if (intent.action != Intent.ACTION_VIEW) return
        val uri = intent.data ?: return
        val raw = uri.toString()
        if (raw.startsWith("duetoo://pair")) {
            QrPairingPayload.parse(raw).onSuccess { payload ->
                ipInput.setText(
                    QrScanPolicy.hostEndpointLabel(payload.address, payload.port)
                )
                confirmExternalQrPair(payload, rawUri = raw)
            }.onFailure { error ->
                Toast.makeText(
                    this,
                    QrScanPolicy.messageForParseFailure(error),
                    Toast.LENGTH_LONG
                ).show()
            }
            return
        }
        // Legacy duetoo://<ip>:7100 — fill address only, never auto-connect (FR-091).
        val host = when {
            uri.port > 0 -> "${uri.host}:${uri.port}"
            else -> uri.host.orEmpty()
        }
        if (host.isNotEmpty()) {
            ipInput.setText(host)
        }
    }

    private fun confirmExternalQrPair(payload: QrPairingPayload, rawUri: String) {
        val hostIdHex = payload.hostId.joinToString("") { "%02x".format(it) }
        AlertDialog.Builder(this)
            .setTitle(R.string.qr_pair_confirm_title)
            .setMessage(
                QrScanPolicy.confirmPairMessage(payload.address, payload.port, hostIdHex)
            )
            .setPositiveButton(R.string.connect) { _, _ ->
                connectWithQr(payload, rawUri = rawUri)
            }
            .setNegativeButton(android.R.string.cancel, null)
            .show()
    }

    private fun connectWithQr(payload: QrPairingPayload, rawUri: String) {
        val host = QrScanPolicy.hostEndpointLabel(payload.address, payload.port)
        ipInput.setText(host)
        connectToHost(host, scannedQr = payload, qrUri = rawUri)
    }

    override fun onResume() {
        super.onResume()
        webcamPrompter.attach()
        refreshSavedHosts()
        ClipboardFocusBridge.startBackgroundListener(this)
        com.dutoo.dutoo.notifications.NotificationListenerRebind.ensureBoundIfGranted(this)
        promptNotificationAccessIfNeeded()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            ClipboardFocusBridge.onFocusGained(this)
        }
    }

    private var notificationAccessPrompted = false

    private fun promptNotificationAccessIfNeeded() {
        if (notificationAccessPrompted) return
        if (com.dutoo.dutoo.notifications.NotificationListenerRebind.isAccessGranted(this)) return
        if (hostPinStore.list().isEmpty()) return
        val prefs = getSharedPreferences("settings", MODE_PRIVATE)
        if (prefs.getBoolean(KEY_NOTIF_PROMPT_DISMISSED, false)) return
        notificationAccessPrompted = true
        AlertDialog.Builder(this)
            .setTitle(R.string.notif_access_prompt_title)
            .setMessage(R.string.notif_access_prompt_message)
            .setPositiveButton(R.string.notif_access_open_settings) { _, _ ->
                runCatching {
                    startActivity(
                        Intent(android.provider.Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                    )
                }
            }
            .setNegativeButton(android.R.string.cancel) { _, _ ->
                prefs.edit().putBoolean(KEY_NOTIF_PROMPT_DISMISSED, true).apply()
            }
            .show()
    }

    override fun onStart() {
        super.onStart()
        if (autoConnect == null && ::statusLine.isInitialized) {
            autoConnect = AutoConnectCoordinator(
                AutoConnectCoordinator.Deps(
                    context = this,
                    scope = lifecycleScope,
                    pins = hostPinStore,
                    settings = autoConnectSettings,
                    discovery = { timeout -> discovery.discoverHosts(timeout) },
                    onStatus = { message ->
                        if (!message.isNullOrBlank()) statusLine.text = message
                    },
                    openDisplay = { endpoint ->
                        val intent = Intent(this, DisplayActivity::class.java)
                        intent.putExtra(DisplayActivity.EXTRA_HOST, endpoint)
                        intent.putExtra(
                            DisplayActivity.EXTRA_AUTH_INTENT,
                            AuthIntent.AutoReconnect.name
                        )
                        startActivity(intent)
                    }
                )
            )
        }
        autoConnect?.start()
        val filter = IntentFilter(CableLink.ACTION)
        val sticky = when (CableLink.receiverMode(Build.VERSION.SDK_INT)) {
            CableReceiverMode.EXPORTED ->
                registerReceiver(cableReceiver, filter, Context.RECEIVER_EXPORTED)
            CableReceiverMode.LEGACY ->
                registerReceiver(cableReceiver, filter)
        }
        applyCable(sticky)
    }

    override fun onStop() {
        autoConnect?.stop()
        unregisterReceiver(cableReceiver)
        super.onStop()
    }

    override fun onDestroy() {
        webcamPrompter.detach()
        hostTrustObserver?.let { AppHostTrust.broadcaster.unregister(it) }
        hostTrustObserver = null
        super.onDestroy()
    }

    private val cableReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            applyCable(intent)
        }
    }

    private fun usbDeviceAttached(): Boolean {
        val manager = getSystemService(USB_SERVICE) as? UsbManager ?: return false
        return manager.deviceList.isNotEmpty()
    }

    private fun applyCable(intent: Intent?) {
        val signals = CableLink.signalsFromSticky(
            stickyPresent = intent != null,
            connected = intent?.getBooleanExtra("connected", false) == true,
            configured = intent?.getBooleanExtra("configured", false) == true,
            adb = intent?.getBooleanExtra("adb", false) == true,
            usbDeviceAttached = usbDeviceAttached()
        )
        val decision = CableLink.decide(signals)
        cableAdb = decision.assumeAdbEnabled
        cableButton.visibility = if (decision.buttonVisible) {
            View.VISIBLE
        } else {
            View.GONE
        }
    }

    private fun connectToHost(
        host: String,
        remember: Boolean = true,
        failureMessage: String? = null,
        scannedQr: QrPairingPayload? = null,
        qrUri: String? = null
    ) {
        if (remember) {
            val prefs = getSharedPreferences("settings", MODE_PRIVATE)
            prefs.edit().putString("last_ip", host).apply()
        }

        setLoading(true)

        lifecycleScope.launch {
            try {
                val connected = withContext(Dispatchers.IO) {
                    val client = NetworkClients.production(
                        host,
                        this@MainActivity,
                        scannedQr = scannedQr
                    )
                    client.testConnection()
                }

                if (connected) {
                    val intent = Intent(this@MainActivity, DisplayActivity::class.java)
                    intent.putExtra(DisplayActivity.EXTRA_HOST, host)
                    if (!qrUri.isNullOrBlank()) {
                        intent.putExtra(DisplayActivity.EXTRA_QR_URI, qrUri)
                    }
                    startActivity(intent)
                    setLoading(false)
                } else {
                    setLoading(false)
                    statusLine.text = failureMessage
                        ?: getString(R.string.connection_failed, host)
                }
            } catch (e: Exception) {
                setLoading(false)
                statusLine.text = failureMessage
                    ?: e.message
                    ?: getString(R.string.connection_failed, host)
            }
        }
    }

    private fun autoDiscover() {
        setLoading(true)

        lifecycleScope.launch {
            try {
                val hosts = discovery.discoverHosts()

                setLoading(false)

                when {
                    hosts.isEmpty() -> {
                        statusLine.text = getString(R.string.same_network_hint)
                    }
                    hosts.size == 1 -> {
                        applyDiscoveredHost(hosts.first())
                    }
                    else -> {
                        showDiscoveredHostChooser(hosts)
                    }
                }
            } catch (e: Exception) {
                setLoading(false)
                Toast.makeText(
                    this@MainActivity,
                    "Discovery failed: ${e.message}",
                    Toast.LENGTH_LONG
                ).show()
            }
        }
    }

    private fun applyDiscoveredHost(host: DiscoveredHost) {
        ipInput.setText(host.endpoint)
        Toast.makeText(
            this,
            getString(R.string.found_host, host.displayName),
            Toast.LENGTH_SHORT
        ).show()
        statusLine.text = getString(
            R.string.found_host_detail,
            host.displayName,
            host.endpoint
        )
    }

    private fun showDiscoveredHostChooser(hosts: List<DiscoveredHost>) {
        val pinnedFps = DiscoverySavedMatch.pinnedFingerprintSet(hostPinStore.list())
        val labels = hosts.map { host ->
            val base = getString(
                R.string.discovered_host_row,
                host.displayName,
                host.endpoint
            )
            if (DiscoverySavedMatch.isSaved(host, pinnedFps)) {
                getString(R.string.discovered_host_row_saved, host.displayName, host.endpoint)
            } else {
                base
            }
        }.toTypedArray()
        AlertDialog.Builder(this)
            .setTitle(R.string.choose_host_title)
            .setItems(labels) { _, which ->
                applyDiscoveredHost(hosts[which])
            }
            .setNegativeButton(android.R.string.cancel, null)
            .show()
    }

    private fun refreshSavedHosts() {
        val rows = SavedHostsPresenter.rows(hostPinStore.list())
        savedHostsAdapter.submit(rows)
        savedHostsEmpty.visibility = if (rows.isEmpty()) View.VISIBLE else View.GONE
        savedHostsList.visibility = if (rows.isEmpty()) View.GONE else View.VISIBLE
    }

    private fun forgetSavedHost(row: SavedHostRow) {
        AlertDialog.Builder(this)
            .setMessage(getString(R.string.saved_host_forget_confirm, row.displayName))
            .setPositiveButton(R.string.saved_host_forget) { _, _ ->
                val id = row.hostIdHex.decodeHexBytes() ?: return@setPositiveButton
                hostPinStore.forget(id)
                AppHostTrust.broadcaster.notify(HostTrustEvent.Forgotten(id))
                PrefsAutoConnectSettings(this).setNeedsPairing(row.hostIdHex, false)
                Toast.makeText(
                    this,
                    getString(R.string.saved_host_forgot, row.displayName),
                    Toast.LENGTH_SHORT
                ).show()
                refreshSavedHosts()
            }
            .setNegativeButton(android.R.string.cancel, null)
            .show()
    }

    private fun setLoading(loading: Boolean) {
        progressBar.visibility = if (loading) View.VISIBLE else View.GONE
        connectButton.isEnabled = !loading
        scanQrButton.isEnabled = !loading
        autoDiscoverButton.isEnabled = !loading
        cableButton.isEnabled = !loading
        if (loading) {
            statusLine.text = getString(R.string.connecting)
        }
    }

    private fun requestNotificationsPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        requestPermissions(
            arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),
            REQ_POST_NOTIFICATIONS
        )
    }

    private fun maybePromptOverlayPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        if (android.provider.Settings.canDrawOverlays(this)) return
        val prefs = getSharedPreferences("settings", MODE_PRIVATE)
        if (prefs.getBoolean(KEY_OVERLAY_PROMPT_DISMISSED, false)) return
        AlertDialog.Builder(this)
            .setTitle("Instant Reconnect Pop-up")
            .setMessage(
                "Allow Duetoo to display over other apps so reconnect requests from your " +
                    "computer appear instantly as a pop-up sheet."
            )
            .setPositiveButton("Allow") { _, _ ->
                val intent = Intent(
                    android.provider.Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                    android.net.Uri.parse("package:$packageName")
                )
                runCatching { startActivity(intent) }
            }
            .setNegativeButton("Not now") { _, _ ->
                prefs.edit().putBoolean(KEY_OVERLAY_PROMPT_DISMISSED, true).apply()
            }
            .show()
    }

    companion object {
        private const val KEY_NOTIF_PROMPT_DISMISSED = "notif_access_prompt_dismissed"
        private const val KEY_OVERLAY_PROMPT_DISMISSED = "overlay_prompt_dismissed"
        private const val REQ_POST_NOTIFICATIONS = 6010
        const val EXTRA_WAKE_HOST_IP = "duetoo_wake_host_ip"
        const val EXTRA_WAKE_HOST_PORT = "duetoo_wake_host_port"
        const val EXTRA_WAKE_HOST_NAME = "duetoo_wake_host_name"
        const val EXTRA_WAKE_MODE = "duetoo_wake_mode"
    }
}

private fun String.decodeHexBytes(): ByteArray? {
    if (length % 2 != 0) return null
    return try {
        ByteArray(length / 2) { i ->
            substring(i * 2, i * 2 + 2).toInt(16).toByte()
        }
    } catch (_: NumberFormatException) {
        null
    }
}
