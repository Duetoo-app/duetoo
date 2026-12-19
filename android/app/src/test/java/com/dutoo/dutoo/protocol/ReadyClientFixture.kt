package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.HelloMessage
import org.json.JSONObject
import java.io.File

/**
 * A [ClientAuthMachine] driven to transport-ready with the shared pairing and
 * transport vectors, plus the matching host-side crypto state, so tests can
 * produce wire-exact records that follow the strict Spec 015 counters.
 */
class ReadyClientFixture(
    hello: HelloMessage = HelloMessage(3, 100, 100, 160, emptyList()),
    controlHandlers: List<ControlCapabilityHandler> = emptyList(),
    controlRegistry: ControlPolicyRegistry = ControlPolicyRegistry(),
    controlClock: () -> Long = { 0L }
) {
    val machine: ClientAuthMachine
    val host: TransportCrypto.SessionCryptoState

    init {
        val pairing = loadJson("pairing-v2.json")
        val transport = loadJson("transport-v3.json")
        val keys = pairing.getJSONObject("keys")
        val ids = pairing.getJSONObject("ids")
        machine = ClientAuthMachine(
            keys = SoftDeviceKeyStore(
                deviceId = hex(ids.getString("deviceId")),
                privateKey = hex(keys.getString("devicePriv"))
            ),
            pins = InMemoryHostPinStore(),
            deviceName = ids.getString("name"),
            hostAddress = "10.0.0.5",
            ephemeralFactory = {
                hex(keys.getString("ephCPriv")) to hex(keys.getString("ephCPub"))
            },
            nonceFactory = { hex(ids.getString("nonceC")) },
            controlHandlers = controlHandlers,
            controlRegistry = controlRegistry,
            controlClock = controlClock
        )
        machine.start(hello)
        machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.OFFER,
                hex(pairing.getJSONObject("payloads").getString("OFFER"))
            )
        )
        machine.onControlFrame(
            AuthFrames.Frame(AuthFrames.Type.ACCEPT, acceptPayload(pairing))
        )
        machine.onControlFrame(
            AuthFrames.Frame(
                AuthFrames.Type.CRYPTO_ON,
                hex(transport.getJSONObject("aead").getString("cryptoOnHostPayload"))
            )
        )
        val tIds = transport.getJSONObject("ids")
        val kRoot = TransportCrypto.rootFromSessionKey(
            hex(tIds.getString("sessionKeyK")),
            hex(tIds.getString("transcript"))
        )
        host = TransportCrypto.SessionCryptoState(
            TransportCrypto.schedule(kRoot),
            roleIsHost = true,
            kRoot = kRoot
        )
    }

    /** Next host video record (consumes one host send counter). */
    fun vidf(plain: ByteArray): ByteArray {
        val (nonce, sealed) = host.seal(EncryptedRecordKind.VIDEO, plain)
        return EncryptedRecord.encodeVideo(nonce, sealed)
    }

    /** Next host `CTRL` record carrying [message] (consumes one host send counter). */
    fun ctrl(message: ControlMessage): ByteArray = ctrlPlain(message.encode())

    fun ctrlPlain(plaintext: ByteArray): ByteArray {
        val (nonce, sealed) = host.seal(EncryptedRecordKind.CTRL, plaintext)
        return ControlRecord.encode(nonce, sealed)
    }

    /** Opens a device `CTRL` record with the host's receive counter. */
    fun openDeviceCtrl(record: ByteArray): ControlMessage? {
        val decoded = ControlRecord.decode(record) as? ControlRecord.Decode.Record ?: return null
        val plain = host.open(EncryptedRecordKind.CTRL, decoded.nonce, decoded.ciphertextAndTag)
        return (ControlMessage.decode(plain) as? ControlMessageDecode.Message)?.message
    }

    /** Next host sealed DAUT frame of [type] (consumes one host send counter). */
    fun sealedDaut(type: Int, plain: ByteArray): ByteArray {
        val (nonce, sealed) = host.seal(EncryptedRecordKind.CONTROL, plain, type)
        return AuthFrames.encode(
            AuthFrames.Frame(type, EncryptedRecord.encodeSealedDautPayload(nonce, sealed))
        )
    }

    private fun acceptPayload(pairing: JSONObject): ByteArray {
        val keys = pairing.getJSONObject("keys")
        val derived = pairing.getJSONObject("derived")
        val transcript = hex(derived.getString("transcript"))
        val sessionKey = hex(derived.getString("sessionKeyK"))
        val mac = PairingCrypto.acceptMac(sessionKey, transcript, 0, true)
        val hostMsg = PairingCrypto.HOST_SIG + transcript + byteArrayOf(0, 1)
        val hostSig = PairingCrypto.sign(hex(keys.getString("hostPriv")), hostMsg)
        return mac + hostSig + byteArrayOf(0, 1)
    }

    companion object {
        fun hex(s: String): ByteArray = ByteArray(s.length / 2) {
            s.substring(it * 2, it * 2 + 2).toInt(16).toByte()
        }

        fun loadJson(name: String): JSONObject {
            var dir = File("").absoluteFile
            repeat(8) {
                val candidate = File(dir, "protocol/fixtures/$name")
                if (candidate.exists()) return JSONObject(candidate.readText())
                dir = dir.parentFile ?: return@repeat
            }
            error("$name not found")
        }
    }
}
