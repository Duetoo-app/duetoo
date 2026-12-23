@file:Suppress("ReturnCount")

package com.dutoo.dutoo.protocol

import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer

/** Message types for the Spec 029 `deviceHub` capability (`0x0040`). */
object DeviceHubMessageType {
    const val FEATURE_START_REQUEST = 0x0001
    const val FEATURE_START_STATUS = 0x0002
    const val DEVICE_TELEMETRY = 0x0003
}

/** Features that Mac can launch on demand on a connected Android device. */
enum class DeviceHubFeature(val wireValue: Int) {
    EXTEND_DISPLAY(1),
    REVERSE_CAST(2),
    FILE_DROP(3),
    SHARED_CLIPBOARD(4),
    NOTIFICATIONS(5);

    companion object {
        fun fromWire(value: Int): DeviceHubFeature? = entries.firstOrNull { it.wireValue == value }
    }
}

/** Status replies from Android in response to `FEATURE_START_REQUEST`. */
enum class FeatureStartStatusCode(val wireValue: Int) {
    STARTED(1),
    AWAITING_PERMISSION(2),
    DENIED(3),
    UNAVAILABLE(4),
    ALREADY_ACTIVE(5);

    companion object {
        fun fromWire(value: Int): FeatureStartStatusCode? =
            entries.firstOrNull { it.wireValue == value }
    }
}

/** Hardware form factor reported by Android to the Mac Devices Hub. */
enum class DeviceFormFactor(val wireValue: Int) {
    UNKNOWN(0),
    PHONE(1),
    TABLET(2);

    companion object {
        fun fromWire(value: Int): DeviceFormFactor =
            entries.firstOrNull { it.wireValue == value } ?: UNKNOWN
    }
}

/** Current screen orientation reported by Android to the Mac Devices Hub. */
enum class DeviceOrientation(val wireValue: Int) {
    UNKNOWN(0),
    PORTRAIT(1),
    LANDSCAPE(2);

    companion object {
        fun fromWire(value: Int): DeviceOrientation =
            entries.firstOrNull { it.wireValue == value } ?: UNKNOWN
    }
}

/** Mac -> Android request to launch a feature (and prompt for permission if needed). */
data class FeatureStartRequest(
    val requestId: Long,
    val feature: DeviceHubFeature
) {
    fun encode(): ByteArray = ByteBuffer.allocate(5)
        .putInt(requestId.toInt())
        .put(feature.wireValue.toByte())
        .array()

    companion object {
        fun decode(body: ByteArray): FeatureStartRequest? {
            if (body.size != 5) return null
            val requestId = readU32(body, 0)
            val feature = DeviceHubFeature.fromWire(body[4].toInt() and 0xFF) ?: return null
            return FeatureStartRequest(requestId, feature)
        }
    }
}

/** Android -> Mac status update for a Mac-initiated feature launch. */
data class FeatureStartStatus(
    val requestId: Long,
    val feature: DeviceHubFeature,
    val status: FeatureStartStatusCode,
    val detail: String = ""
) {
    fun encode(): ByteArray {
        val utf8 = DeviceHubMessages.truncateUtf8(detail, MAX_DETAIL_BYTES)
        return ByteBuffer.allocate(7 + utf8.size)
            .putInt(requestId.toInt())
            .put(feature.wireValue.toByte())
            .put(status.wireValue.toByte())
            .put(utf8.size.toByte())
            .put(utf8)
            .array()
    }

    companion object {
        const val MAX_DETAIL_BYTES = 64

        fun decode(body: ByteArray): FeatureStartStatus? {
            if (body.size < 7) return null
            val requestId = readU32(body, 0)
            val feature = DeviceHubFeature.fromWire(body[4].toInt() and 0xFF) ?: return null
            val status = FeatureStartStatusCode.fromWire(body[5].toInt() and 0xFF) ?: return null
            val detailLen = body[6].toInt() and 0xFF
            if (detailLen > MAX_DETAIL_BYTES || body.size != 7 + detailLen) return null
            val detail = if (detailLen == 0) {
                ""
            } else {
                try {
                    Charsets.UTF_8.newDecoder()
                        .decode(ByteBuffer.wrap(body, 7, detailLen))
                        .toString()
                } catch (_: java.nio.charset.CharacterCodingException) {
                    return null
                }
            }
            return FeatureStartStatus(requestId, feature, status, detail)
        }
    }
}

/** Android -> Mac periodic hardware telemetry (model, form factor, battery, display). */
data class DeviceTelemetry(
    val formFactor: DeviceFormFactor,
    /** Battery percentage `0..100`, or `null` if unavailable. */
    val batteryPercent: Int?,
    val isCharging: Boolean,
    val modelName: String,
    /** Current display width in pixels (`0` if unreported). */
    val screenWidthPx: Int = 0,
    /** Current display height in pixels (`0` if unreported). */
    val screenHeightPx: Int = 0,
    /** Current display orientation (`PORTRAIT`, `LANDSCAPE`, or `UNKNOWN`). */
    val orientation: DeviceOrientation = DeviceOrientation.UNKNOWN
) {
    fun encode(): ByteArray {
        val utf8 = DeviceHubMessages.truncateUtf8(modelName, MAX_MODEL_BYTES)
        val rawBattery = batteryPercent?.coerceIn(0, 100)?.toByte() ?: 0xFF.toByte()
        val widthU16 = screenWidthPx.coerceIn(0, 0xFFFF).toShort()
        val heightU16 = screenHeightPx.coerceIn(0, 0xFFFF).toShort()
        return ByteBuffer.allocate(4 + utf8.size + 5)
            .put(formFactor.wireValue.toByte())
            .put(rawBattery)
            .put(if (isCharging) 1.toByte() else 0.toByte())
            .put(utf8.size.toByte())
            .put(utf8)
            .putShort(widthU16)
            .putShort(heightU16)
            .put(orientation.wireValue.toByte())
            .array()
    }

    companion object {
        const val MAX_MODEL_BYTES = 64

        fun decode(body: ByteArray): DeviceTelemetry? {
            if (body.size < 4) return null
            val formFactor = DeviceFormFactor.fromWire(body[0].toInt() and 0xFF)
            val rawBattery = body[1].toInt() and 0xFF
            val batteryPercent = when {
                rawBattery == 0xFF -> null
                rawBattery in 0..100 -> rawBattery
                else -> return null
            }
            val isCharging = body[2].toInt() != 0
            val modelLen = body[3].toInt() and 0xFF
            val baseLen = 4 + modelLen
            if (modelLen > MAX_MODEL_BYTES || (body.size != baseLen && body.size != baseLen + 5)) {
                return null
            }
            val modelName = if (modelLen == 0) {
                ""
            } else {
                try {
                    Charsets.UTF_8.newDecoder()
                        .decode(ByteBuffer.wrap(body, 4, modelLen))
                        .toString()
                } catch (_: java.nio.charset.CharacterCodingException) {
                    return null
                }
            }
            val widthPx: Int
            val heightPx: Int
            val orientation: DeviceOrientation
            if (body.size == baseLen + 5) {
                widthPx = readU16(body, baseLen)
                heightPx = readU16(body, baseLen + 2)
                orientation = DeviceOrientation.fromWire(body[baseLen + 4].toInt() and 0xFF)
            } else {
                widthPx = 0
                heightPx = 0
                orientation = DeviceOrientation.UNKNOWN
            }
            return DeviceTelemetry(
                formFactor = formFactor,
                batteryPercent = batteryPercent,
                isCharging = isCharging,
                modelName = modelName,
                screenWidthPx = widthPx,
                screenHeightPx = heightPx,
                orientation = orientation
            )
        }
    }
}

/** ControlMessage factories for capability `0x0040`. */
object DeviceHubMessages {
    const val CAPABILITY_ID = ControlCapabilityId.DEVICE_HUB
    const val REVISION = 1

    fun featureStartRequest(request: FeatureStartRequest): ControlMessage = ControlMessage(
        0,
        CAPABILITY_ID,
        DeviceHubMessageType.FEATURE_START_REQUEST,
        0L,
        request.encode()
    )

    fun featureStartStatus(status: FeatureStartStatus): ControlMessage = ControlMessage(
        0,
        CAPABILITY_ID,
        DeviceHubMessageType.FEATURE_START_STATUS,
        0L,
        status.encode()
    )

    fun deviceTelemetry(telemetry: DeviceTelemetry): ControlMessage = ControlMessage(
        0,
        CAPABILITY_ID,
        DeviceHubMessageType.DEVICE_TELEMETRY,
        0L,
        telemetry.encode()
    )

    internal fun truncateUtf8(text: String, maxBytes: Int): ByteArray {
        val out = ByteArrayOutputStream()
        var index = 0
        while (index < text.length) {
            val cp = text.codePointAt(index)
            val encoded = String(Character.toChars(cp)).toByteArray(Charsets.UTF_8)
            if (out.size() + encoded.size > maxBytes) break
            out.write(encoded)
            index += Character.charCount(cp)
        }
        return out.toByteArray()
    }
}
