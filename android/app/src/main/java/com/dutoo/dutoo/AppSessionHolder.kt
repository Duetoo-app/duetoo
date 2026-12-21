package com.dutoo.dutoo

import android.content.Context
import android.os.SystemClock
import com.dutoo.dutoo.protocol.NetworkClients
import com.dutoo.dutoo.protocol.PairingUiState
import com.dutoo.dutoo.protocol.QrPairingPayload
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Production wiring of the process-scoped [SessionHolder] (Spec 020 S0).
 * Lives outside the gated layer: it only binds Android services.
 * No `Application` subclass is needed, so the manifest is unchanged.
 */
object AppSessionHolder {
    @Volatile
    private var instance: SessionHolder? = null

    fun get(context: Context): SessionHolder =
        instance ?: synchronized(this) {
            instance ?: create(context.applicationContext).also { instance = it }
        }

    private fun create(appContext: Context): SessionHolder {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        return SessionHolder(
            scope = scope,
            transportFactory = { endpoint ->
                NetworkClientTransport(
                    NetworkClients.production(
                        endpoint.hostAndPort,
                        appContext,
                        scannedQr = endpoint.qrUri?.let { QrPairingPayload.parse(it).getOrNull() },
                        authIntent = endpoint.authIntent
                    )
                )
            },
            clock = { SystemClock.elapsedRealtime() },
            scheduler = { delayMs, task ->
                val job = scope.launch {
                    delay(delayMs)
                    task()
                }
                val cancel: () -> Unit = { job.cancel() }
                cancel
            }
        )
    }
}

/** Exposes a [NetworkClient] as the holder's [SessionTransport]. */
private class NetworkClientTransport(private val client: NetworkClient) : SessionTransport {
    override suspend fun connect(
        hello: HelloMessage,
        onConfigured: (HandshakeReply.Config) -> Unit,
        onVideoFrame: (ByteArray) -> Unit,
        onPairingUi: (PairingUiState) -> Unit
    ) = client.connect(hello, onConfigured, onVideoFrame, onPairingUi)

    override fun disconnect() = client.disconnect()

    override fun writeTouch(event: TouchEvent) = client.writeTouch(event)

    override fun offerFiles(
        files: List<Triple<com.dutoo.dutoo.protocol.FileSource, String, String>>
    ): Boolean = client.offerFiles(files)
}
