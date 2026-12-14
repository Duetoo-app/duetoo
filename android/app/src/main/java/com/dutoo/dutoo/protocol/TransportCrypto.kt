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
    CONTROL
}

data class TrafficKeySchedule(
    val keyHostToDevice: ByteArray,
    val keyDeviceToHost: ByteArray,
    val nonceSaltHostToDevice: ByteArray,
    val nonceSaltDeviceToHost: ByteArray
) {
    fun key(direction: TransportDirection): ByteArray = when (direction) {
        TransportDirection.HOST_TO_DEVICE -> keyHostToDevice
        TransportDirection.DEVICE_TO_HOST -> keyDeviceToHost
    }

    fun salt(direction: TransportDirection): ByteArray = when (direction) {
        TransportDirection.HOST_TO_DEVICE -> nonceSaltHostToDevice
        TransportDirection.DEVICE_TO_HOST -> nonceSaltDeviceToHost
    }
}

object TransportCrypto {
    val ROOT_INFO = "DUETOO-v3/root".toByteArray()
    val RECONNECT_INFO = "DUETOO-v3/reconnect-session".toByteArray()
    val KEY_HOST_TO_DEVICE = "DUETOO-v3/key-host-to-device".toByteArray()
    val KEY_DEVICE_TO_HOST = "DUETOO-v3/key-device-to-host".toByteArray()
    val NONCE_SALT = "DUETOO-v3/nonce-salt".toByteArray()
    val AAD_VIDF = "VIDF".toByteArray()
    val AAD_ETCH = "ETCH".toByteArray()
    val AAD_DAUT = "DAUT".toByteArray()

    const val NONCE_SIZE = 12
    const val TAG_SIZE = 16
    const val OVERHEAD = NONCE_SIZE + TAG_SIZE
    const val SUITE_CHACHA = 1
    const val ROLE_HOST = 1
    const val ROLE_DEVICE = 2
    const val MAX_PLAINTEXT = 2_000_000
    private const val MAX_COUNTER = 1L shl 62

    fun rootFromSessionKey(sessionKey: ByteArray): ByteArray =
        PairingCrypto.hkdfSha256(sessionKey, ByteArray(0), ROOT_INFO, 32)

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
        require(ciphertextAndTag.size >= TAG_SIZE)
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
        val schedule: TrafficKeySchedule,
        roleIsHost: Boolean
    ) {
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

        fun seal(
            kind: EncryptedRecordKind,
            plaintext: ByteArray,
            dautType: Int? = null
        ): Pair<ByteArray, ByteArray> {
            check(sendCounter < MAX_COUNTER) { "nonce exhausted" }
            require(plaintext.size <= MAX_PLAINTEXT)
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
            require(nonce.size == NONCE_SIZE)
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
    data class CryptoOn(val suiteId: Int, val role: Int) {
        fun encode(): ByteArray = byteArrayOf(suiteId.toByte(), role.toByte())

        companion object {
            fun decode(payload: ByteArray): CryptoOn? {
                if (payload.size != 2) return null
                return CryptoOn(payload[0].toInt() and 0xFF, payload[1].toInt() and 0xFF)
            }
        }
    }

    data class KeyOffer(val ephH: ByteArray) {
        fun encode(): ByteArray {
            require(ephH.size == 65)
            return ephH
        }

        companion object {
            fun decode(payload: ByteArray): KeyOffer? {
                if (payload.size != 65) return null
                return KeyOffer(payload)
            }
        }
    }

    data class KeyConfirm(val ephC: ByteArray) {
        fun encode(): ByteArray {
            require(ephC.size == 65)
            return ephC
        }

        companion object {
            fun decode(payload: ByteArray): KeyConfirm? {
                if (payload.size != 65) return null
                return KeyConfirm(payload)
            }
        }
    }
}
