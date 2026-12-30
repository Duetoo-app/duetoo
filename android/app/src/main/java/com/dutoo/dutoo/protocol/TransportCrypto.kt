package com.dutoo.dutoo.protocol

import java.nio.ByteBuffer
import java.nio.ByteOrder
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

enum class TransportDirection(val code: Int) {
    HOST_TO_DEVICE(0),
    DEVICE_TO_HOST(1)
}

enum class EncryptedRecordKind {
    VIDEO,
    TOUCH,
    CONTROL,
    CTRL
}

data class TrafficKeySchedule(
    var keyHostToDevice: ByteArray,
    var keyDeviceToHost: ByteArray,
    var nonceSaltHostToDevice: ByteArray,
    var nonceSaltDeviceToHost: ByteArray
) {
    fun key(direction: TransportDirection): ByteArray = when (direction) {
        TransportDirection.HOST_TO_DEVICE -> keyHostToDevice
        TransportDirection.DEVICE_TO_HOST -> keyDeviceToHost
    }

    fun salt(direction: TransportDirection): ByteArray = when (direction) {
        TransportDirection.HOST_TO_DEVICE -> nonceSaltHostToDevice
        TransportDirection.DEVICE_TO_HOST -> nonceSaltDeviceToHost
    }

    fun zeroize() {
        keyHostToDevice.fill(0)
        keyDeviceToHost.fill(0)
        nonceSaltHostToDevice.fill(0)
        nonceSaltDeviceToHost.fill(0)
    }
}

@Suppress("TooManyFunctions")
object TransportCrypto {
    val ROOT_INFO = "DUETOO-v3/root".toByteArray()
    val RECONNECT_INFO = "DUETOO-v3/reconnect-session".toByteArray()
    val KEY_HOST_TO_DEVICE = "DUETOO-v3/key-host-to-device".toByteArray()
    val KEY_DEVICE_TO_HOST = "DUETOO-v3/key-device-to-host".toByteArray()
    val NONCE_SALT = "DUETOO-v3/nonce-salt".toByteArray()
    val CONFIRM_HOST_TO_DEVICE = "DUETOO-v3/confirm-host-to-device".toByteArray()
    val CONFIRM_DEVICE_TO_HOST = "DUETOO-v3/confirm-device-to-host".toByteArray()
    val CONFIRM_AAD_PREFIX = "CRYPTO_ON".toByteArray()
    val AAD_VIDF = "VIDF".toByteArray()
    val AAD_ETCH = "ETCH".toByteArray()
    val AAD_DAUT = "DAUT".toByteArray()
    val AAD_CTRL = "CTRL".toByteArray()

    const val NONCE_SIZE = 12
    const val TAG_SIZE = 16
    const val OVERHEAD = NONCE_SIZE + TAG_SIZE
    const val SUITE_CHACHA = 1
    const val ROLE_HOST = 1
    const val ROLE_DEVICE = 2
    const val MAX_PLAINTEXT = 2_000_000
    private const val MAX_COUNTER = 1L shl 62
    val CONFIRM_NONCE = ByteArray(NONCE_SIZE)

    /** ChaCha20-Poly1305 requires API 28+; minSdk 26 must fail closed. */
    fun isAeadAvailable(sdkInt: Int): Boolean = sdkInt >= 28

    fun rootFromSessionKey(sessionKey: ByteArray, transcript: ByteArray): ByteArray =
        PairingCrypto.hkdfSha256(sessionKey, ByteArray(0), ROOT_INFO + transcript, 32)

    fun rootFromReconnectEcdh(
        sharedZ: ByteArray,
        nonceC: ByteArray,
        nonceH: ByteArray,
        deviceId: ByteArray,
        hostId: ByteArray
    ): ByteArray {
        val info = RECONNECT_INFO + deviceId + hostId
        return PairingCrypto.hkdfSha256(sharedZ, nonceC + nonceH, info, 32)
    }

    fun schedule(kRoot: ByteArray): TrafficKeySchedule {
        val h2d = PairingCrypto.hkdfSha256(kRoot, ByteArray(0), KEY_HOST_TO_DEVICE, 32)
        val d2h = PairingCrypto.hkdfSha256(kRoot, ByteArray(0), KEY_DEVICE_TO_HOST, 32)
        val salts = PairingCrypto.hkdfSha256(kRoot, ByteArray(0), NONCE_SALT, 8)
        return TrafficKeySchedule(
            h2d,
            d2h,
            salts.copyOfRange(0, 4),
            salts.copyOfRange(4, 8)
        )
    }

    fun confirmKeys(kRoot: ByteArray): Pair<ByteArray, ByteArray> {
        val h2d = PairingCrypto.hkdfSha256(kRoot, ByteArray(0), CONFIRM_HOST_TO_DEVICE, 32)
        val d2h = PairingCrypto.hkdfSha256(kRoot, ByteArray(0), CONFIRM_DEVICE_TO_HOST, 32)
        return h2d to d2h
    }

    fun confirmAad(direction: TransportDirection): ByteArray =
        CONFIRM_AAD_PREFIX + byteArrayOf(direction.code.toByte())

    fun sealConfirm(key: ByteArray, direction: TransportDirection, plaintext: ByteArray): ByteArray {
        val sealed = sealChaChaPoly(key, CONFIRM_NONCE, plaintext, confirmAad(direction))
        return CONFIRM_NONCE + sealed
    }

    fun openConfirm(key: ByteArray, direction: TransportDirection, blob: ByteArray): ByteArray {
        require(blob.size >= OVERHEAD) { "short confirm" }
        val nonce = blob.copyOfRange(0, NONCE_SIZE)
        require(PairingCrypto.constantTimeEqual(nonce, CONFIRM_NONCE)) { "bad confirm nonce" }
        val ct = blob.copyOfRange(NONCE_SIZE, blob.size)
        return openChaChaPoly(key, nonce, ct, confirmAad(direction))
    }

    fun nonce(saltPrefix: ByteArray, counter: Long): ByteArray {
        require(saltPrefix.size == 4)
        val buffer = ByteBuffer.allocate(12).order(ByteOrder.BIG_ENDIAN)
        buffer.put(saltPrefix)
        buffer.putLong(counter)
        return buffer.array()
    }

    fun aad(
        kind: EncryptedRecordKind,
        direction: TransportDirection,
        dautType: Int? = null
    ): ByteArray = when (kind) {
        EncryptedRecordKind.VIDEO -> AAD_VIDF + byteArrayOf(direction.code.toByte())
        EncryptedRecordKind.TOUCH -> AAD_ETCH + byteArrayOf(direction.code.toByte())
        EncryptedRecordKind.CTRL -> AAD_CTRL + byteArrayOf(direction.code.toByte())
        EncryptedRecordKind.CONTROL ->
            AAD_DAUT + byteArrayOf((dautType ?: 0).toByte(), direction.code.toByte())
    }

    fun sealChaChaPoly(
        key: ByteArray,
        nonce: ByteArray,
        plaintext: ByteArray,
        aad: ByteArray
    ): ByteArray {
        require(key.size == 32 && nonce.size == 12)
        val cipher = Cipher.getInstance("ChaCha20-Poly1305")
        cipher.init(
            Cipher.ENCRYPT_MODE,
            SecretKeySpec(key, "ChaCha20"),
            IvParameterSpec(nonce)
        )
        cipher.updateAAD(aad)
        return cipher.doFinal(plaintext)
    }

    fun openChaChaPoly(
        key: ByteArray,
        nonce: ByteArray,
        ciphertextAndTag: ByteArray,
        aad: ByteArray
    ): ByteArray {
        require(key.size == 32 && nonce.size == 12)
        require(ciphertextAndTag.size >= TAG_SIZE) { "short ciphertext" }
        val cipher = Cipher.getInstance("ChaCha20-Poly1305")
        cipher.init(
            Cipher.DECRYPT_MODE,
            SecretKeySpec(key, "ChaCha20"),
            IvParameterSpec(nonce)
        )
        cipher.updateAAD(aad)
        return cipher.doFinal(ciphertextAndTag)
    }

    class SessionCryptoState(
        private var schedule: TrafficKeySchedule,
        roleIsHost: Boolean,
        confirmKeys: Pair<ByteArray, ByteArray>
    ) {
        constructor(schedule: TrafficKeySchedule, roleIsHost: Boolean, kRoot: ByteArray) : this(
            schedule,
            roleIsHost,
            confirmKeys(kRoot)
        )

        var sendCounter: Long = 0
            private set
        var recvCounter: Long = 0
            private set
        val sendDirection = if (roleIsHost) {
            TransportDirection.HOST_TO_DEVICE
        } else {
            TransportDirection.DEVICE_TO_HOST
        }
        val recvDirection = if (roleIsHost) {
            TransportDirection.DEVICE_TO_HOST
        } else {
            TransportDirection.HOST_TO_DEVICE
        }
        private var confirmSendKey: ByteArray =
            if (roleIsHost) confirmKeys.first else confirmKeys.second
        private var confirmRecvKey: ByteArray =
            if (roleIsHost) confirmKeys.second else confirmKeys.first

        fun schedule(): TrafficKeySchedule = schedule

        fun sealConfirm(plaintext: ByteArray): ByteArray =
            sealConfirm(confirmSendKey, sendDirection, plaintext)

        fun openConfirm(blob: ByteArray): ByteArray =
            openConfirm(confirmRecvKey, recvDirection, blob)

        fun seal(
            kind: EncryptedRecordKind,
            plaintext: ByteArray,
            dautType: Int? = null
        ): Pair<ByteArray, ByteArray> {
            check(sendCounter < MAX_COUNTER) { "nonce exhausted" }
            require(plaintext.size <= MAX_PLAINTEXT) { "oversize plaintext" }
            val nonce = nonce(schedule.salt(sendDirection), sendCounter)
            val aad = aad(kind, sendDirection, dautType)
            val sealed = sealChaChaPoly(
                schedule.key(sendDirection),
                nonce,
                plaintext,
                aad
            )
            sendCounter++
            return nonce to sealed
        }

        fun open(
            kind: EncryptedRecordKind,
            nonce: ByteArray,
            ciphertextAndTag: ByteArray,
            dautType: Int? = null
        ): ByteArray {
            check(recvCounter < MAX_COUNTER) { "nonce exhausted" }
            require(nonce.size == NONCE_SIZE) { "bad nonce size" }
            val expected = nonce(schedule.salt(recvDirection), recvCounter)
            require(nonce.contentEquals(expected)) { "nonce mismatch" }
            val aad = aad(kind, recvDirection, dautType)
            val plain = openChaChaPoly(
                schedule.key(recvDirection),
                nonce,
                ciphertextAndTag,
                aad
            )
            recvCounter++
            return plain
        }

        fun zeroize() {
            schedule.zeroize()
            confirmSendKey.fill(0)
            confirmRecvKey.fill(0)
            sendCounter = MAX_COUNTER
            recvCounter = MAX_COUNTER
        }
    }
}

object EncryptedRecord {
    const val VIDF_MAGIC = 0x56494446
    const val ETCH_MAGIC = 0x45544348

    sealed class Decode {
        object NeedMore : Decode()
        object Reject : Decode()
        data class Video(
            val nonce: ByteArray,
            val ciphertextAndTag: ByteArray,
            val consumed: Int
        ) : Decode()

        data class Touch(
            val nonce: ByteArray,
            val ciphertextAndTag: ByteArray,
            val consumed: Int
        ) : Decode()
    }

    fun encodeVideo(nonce: ByteArray, ciphertextAndTag: ByteArray): ByteArray {
        val size = nonce.size + ciphertextAndTag.size
        val buffer = ByteBuffer.allocate(8 + size).order(ByteOrder.BIG_ENDIAN)
        buffer.putInt(VIDF_MAGIC)
        buffer.putInt(size)
        buffer.put(nonce)
        buffer.put(ciphertextAndTag)
        return buffer.array()
    }

    fun encodeTouch(nonce: ByteArray, ciphertextAndTag: ByteArray): ByteArray {
        val size = nonce.size + ciphertextAndTag.size
        val buffer = ByteBuffer.allocate(6 + size).order(ByteOrder.BIG_ENDIAN)
        buffer.putInt(ETCH_MAGIC)
        buffer.putShort(size.toShort())
        buffer.put(nonce)
        buffer.put(ciphertextAndTag)
        return buffer.array()
    }

    fun encodeSealedDautPayload(nonce: ByteArray, ciphertextAndTag: ByteArray): ByteArray =
        nonce + ciphertextAndTag

    fun decodeSealedDautPayload(payload: ByteArray): Pair<ByteArray, ByteArray>? {
        if (payload.size < TransportCrypto.OVERHEAD) return null
        val nonce = payload.copyOfRange(0, TransportCrypto.NONCE_SIZE)
        val ct = payload.copyOfRange(TransportCrypto.NONCE_SIZE, payload.size)
        return nonce to ct
    }

    @Suppress("ReturnCount")
    fun decode(data: ByteArray): Decode {
        if (data.size < 4) return Decode.NeedMore
        val magic = ByteBuffer.wrap(data, 0, 4).order(ByteOrder.BIG_ENDIAN).int
        if (magic == VIDF_MAGIC) {
            if (data.size < 8) return Decode.NeedMore
            val size = ByteBuffer.wrap(data, 4, 4).order(ByteOrder.BIG_ENDIAN).int
            if (size < TransportCrypto.OVERHEAD || size > TransportCrypto.MAX_PLAINTEXT + TransportCrypto.OVERHEAD) {
                return Decode.Reject
            }
            if (data.size < 8 + size) return Decode.NeedMore
            val blob = data.copyOfRange(8, 8 + size)
            val nonce = blob.copyOfRange(0, TransportCrypto.NONCE_SIZE)
            val ct = blob.copyOfRange(TransportCrypto.NONCE_SIZE, blob.size)
            return Decode.Video(nonce, ct, 8 + size)
        }
        if (magic == ETCH_MAGIC) {
            if (data.size < 6) return Decode.NeedMore
            val size = ((data[4].toInt() and 0xFF) shl 8) or (data[5].toInt() and 0xFF)
            if (size < TransportCrypto.OVERHEAD || size > 256) return Decode.Reject
            if (data.size < 6 + size) return Decode.NeedMore
            val blob = data.copyOfRange(6, 6 + size)
            val nonce = blob.copyOfRange(0, TransportCrypto.NONCE_SIZE)
            val ct = blob.copyOfRange(TransportCrypto.NONCE_SIZE, blob.size)
            return Decode.Touch(nonce, ct, 6 + size)
        }
        return Decode.Reject
    }
}

object TransportFrames {
    const val SIGNATURE_SIZE = 64
    const val EPH_PUBLIC_SIZE = 65

    data class CryptoOn(val suiteId: Int, val role: Int) {
        fun plaintext(): ByteArray = byteArrayOf(suiteId.toByte(), role.toByte())

        companion object {
            fun decodePlaintext(payload: ByteArray): CryptoOn? {
                if (payload.size != 2) return null
                return CryptoOn(payload[0].toInt() and 0xFF, payload[1].toInt() and 0xFF)
            }
        }
    }

    data class KeyOffer(val ephH: ByteArray, val hostSig: ByteArray) {
        fun encode(): ByteArray {
            require(ephH.size == EPH_PUBLIC_SIZE && hostSig.size == SIGNATURE_SIZE)
            return ephH + hostSig
        }

        companion object {
            fun decode(payload: ByteArray): KeyOffer? {
                if (payload.size != EPH_PUBLIC_SIZE + SIGNATURE_SIZE) return null
                return KeyOffer(
                    payload.copyOfRange(0, EPH_PUBLIC_SIZE),
                    payload.copyOfRange(EPH_PUBLIC_SIZE, payload.size)
                )
            }
        }
    }

    data class KeyConfirm(val ephC: ByteArray, val deviceSig: ByteArray) {
        fun encode(): ByteArray {
            require(ephC.size == EPH_PUBLIC_SIZE && deviceSig.size == SIGNATURE_SIZE)
            return ephC + deviceSig
        }

        companion object {
            fun decode(payload: ByteArray): KeyConfirm? {
                if (payload.size != EPH_PUBLIC_SIZE + SIGNATURE_SIZE) return null
                return KeyConfirm(
                    payload.copyOfRange(0, EPH_PUBLIC_SIZE),
                    payload.copyOfRange(EPH_PUBLIC_SIZE, payload.size)
                )
            }
        }
    }
}
