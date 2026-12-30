package com.dutoo.dutoo

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.util.Log
import com.dutoo.dutoo.protocol.AuthIntent
import com.dutoo.dutoo.protocol.DiscoveredHost
import com.dutoo.dutoo.protocol.HostPinStore
import com.dutoo.dutoo.protocol.NetworkClients
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * Thin adapter that drives [AutoConnectMachine] from Android lifecycle
 * (FR-020-01, FR-020-02). Tracked layer — not gated.
 *
 * No background service: browsing stops when the activity leaves the
 * foreground. No wake locks.
 */
class AutoConnectCoordinator(
    private val deps: Deps
) {
    data class Deps(
        val context: Context,
        val scope: CoroutineScope,
        val pins: HostPinStore,
        val settings: AutoConnectSettingsStore,
        val discovery: suspend (Long) -> List<DiscoveredHost>,
        val onStatus: (String?) -> Unit = {},
        val openDisplay: (String) -> Unit
    )

    private val machine = AutoConnectMachine(
        settings = deps.settings,
        clock = { android.os.SystemClock.elapsedRealtime() }
    )
    private var browseJob: Job? = null
    private var timerJob: Job? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var connecting = false

    fun start() {
        machine.onProcessStart()
        apply(machine.handle(AutoConnectMachine.Event.AppForeground))
        registerNetwork()
        startBrowseLoop()
    }

    fun stop() {
        apply(machine.handle(AutoConnectMachine.Event.AppBackground))
        browseJob?.cancel()
        timerJob?.cancel()
        unregisterNetwork()
    }

    fun userConnect(hostIdHex: String) {
        apply(machine.handle(AutoConnectMachine.Event.UserConnect(hostIdHex)))
    }

    fun userDisconnect(hostIdHex: String) {
        apply(machine.handle(AutoConnectMachine.Event.UserDisconnect(hostIdHex)))
    }

    fun userCancel() {
        apply(machine.handle(AutoConnectMachine.Event.UserCancel))
    }

    fun settingsChanged() {
        apply(machine.handle(AutoConnectMachine.Event.SettingsChanged))
    }

    private fun startBrowseLoop() {
        browseJob?.cancel()
        browseJob = deps.scope.launch {
            while (isActive) {
                val state = machine.currentState()
                if (state == AutoConnectMachine.State.Disabled ||
                    state == AutoConnectMachine.State.Connected ||
                    state == AutoConnectMachine.State.Connecting
                ) {
                    delay(1_000)
                    continue
                }
                val pinned = deps.pins.list()
                val found = try {
                    deps.discovery(4_000L)
                } catch (_: Exception) {
                    emptyList()
                }
                apply(
                    machine.handle(
                        AutoConnectMachine.Event.HostsDiscovered(pinned, found)
                    )
                )
                delay(2_000)
            }
        }
    }

    private fun apply(output: AutoConnectMachine.Output) {
        Log.i(
            TAG,
            "state=${output.state} status=${output.status} " +
                "connect=${output.tryConnect?.endpoint}"
        )
        deps.onStatus(output.status)
        if (output.cancelTimer) timerJob?.cancel()
        output.scheduleTimerMs?.let { ms ->
            timerJob?.cancel()
            timerJob = deps.scope.launch {
                delay(ms)
                apply(machine.handle(AutoConnectMachine.Event.TimerFired))
            }
        }
        if (output.cancelConnect) connecting = false
        output.tryConnect?.let { target ->
            if (!connecting) {
                connecting = true
                deps.scope.launch { attemptConnect(target) }
            }
        }
    }

    private suspend fun attemptConnect(target: AutoConnectMachine.ConnectTarget) {
        try {
            val client = NetworkClients.production(
                target.endpoint,
                deps.context,
                authIntent = AuthIntent.AutoReconnect
            )
            val ok = client.testConnection()
            client.disconnect()
            val observation = if (ok) {
                ConnectOutcome.Observation.ConnectedOk
            } else {
                ConnectOutcome.Observation.TcpTimeout
            }
            apply(
                machine.handle(
                    AutoConnectMachine.Event.ConnectFinished(target.hostIdHex, observation)
                )
            )
            if (ok) deps.openDisplay(target.endpoint)
        } catch (_: Exception) {
            apply(
                machine.handle(
                    AutoConnectMachine.Event.ConnectFinished(
                        target.hostIdHex,
                        ConnectOutcome.Observation.TcpRefused
                    )
                )
            )
        } finally {
            connecting = false
        }
    }

    private fun registerNetwork() {
        val cm = deps.context.getSystemService(Context.CONNECTIVITY_SERVICE)
            as ConnectivityManager
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                apply(
                    machine.handle(
                        AutoConnectMachine.Event.NetworkAvailable(network.toString())
                    )
                )
            }

            override fun onLost(network: Network) {
                apply(machine.handle(AutoConnectMachine.Event.NetworkLost))
            }
        }
        networkCallback = callback
        cm.registerNetworkCallback(
            NetworkRequest.Builder()
                .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                .build(),
            callback
        )
    }

    private fun unregisterNetwork() {
        val cm = deps.context.getSystemService(Context.CONNECTIVITY_SERVICE)
            as ConnectivityManager
        networkCallback?.let {
            runCatching { cm.unregisterNetworkCallback(it) }
        }
        networkCallback = null
    }

    companion object {
        private const val TAG = "DuetooAutoConnect"
    }
}
