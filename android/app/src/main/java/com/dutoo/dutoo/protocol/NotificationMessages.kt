@file:Suppress("ReturnCount", "LongParameterList")

package com.dutoo.dutoo.protocol

import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction
import java.nio.charset.StandardCharsets
import java.security.MessageDigest

/** Capability `0x0020 NOTIFICATIONS` message types (Spec 023 §2.3). */
object NotificationMessageType {
    const val SOURCE_STATE = 0x0001
    const val SINK_STATE = 0x0002
    const val APP_INFO = 0x0010
    const val ICON_REQUEST = 0x0011
    const val ICON_DATA = 0x0012
    const val POST = 0x0020
    const val REMOVE = 0x0021
    const val SYNC_END = 0x0022
    const val DISMISS_REQUEST = 0x0030
}

/** Capability-owned ERROR codes for notifications (Spec 023 §2.1). */
object NotificationErrorCode {
    const val SINK_OFF = 0x0101
    const val UNKNOWN_APP = 0x0102
    const val ICON_INVALID = 0x0103
    const val DIRECTION = 0x0104
}

/** CAPS `params` flags for notifications. */
object NotificationParamFlags {
    const val SOURCE = 1 shl 0
    const val SINK = 1 shl 1
    const val DISMISS_BACK = 1 shl 2
    const val ICONS = 1 shl 3
}

/** Decoded CAPS params for `0x0020` (unknown TLV tags ignored). */
data class NotificationParams(
    val flags: Int = 0,
    val maxIconBytes: Int? = null
) {
    fun encode(): ByteArray {
        val out = ArrayList<Byte>()
        out += 0x01.toByte()
        out += 1.toByte()
        out += flags.toByte()
        maxIconBytes?.let { max ->
            out += 0x02.toByte()
            out += 2.toByte()
            out += ((max shr 8) and 0xFF).toByte()
            out += (max and 0xFF).toByte()
        }
        return out.toByteArray()
    }

    companion object {
        const val DEFAULT_MAX_ICON_BYTES = 16_384
        const val MAX_PARAMS_BYTES = 16

        fun decode(params: ByteArray): NotificationParams? {
            if (params.size > MAX_PARAMS_BYTES) return null
            var flags = 0
            var maxIcon: Int? = null
            var i = 0
            while (i < params.size) {
                if (i + 2 > params.size) return null
                val tag = params[i].toInt() and 0xFF
                val len = params[i + 1].toInt() and 0xFF
                i += 2
                if (i + len > params.size) return null
                when (tag) {
                    0x01 -> {
                        if (len != 1) return null
                        flags = params[i].toInt() and 0xFF
                    }
                    0x02 -> {
                        if (len != 2) return null
                        maxIcon = ((params[i].toInt() and 0xFF) shl 8) or
                            (params[i + 1].toInt() and 0xFF)
                    }
                }
                i += len
            }
            return NotificationParams(flags, maxIcon)
        }
    }
}

object NotificationSourceState {
    const val OFF_BY_USER = 0
    const val ACCESS_NOT_GRANTED = 1
    const val LISTENER_DISCONNECTED = 2
    const val ACTIVE = 3
}

object NotificationContentMode {
    const val FULL = 0
    const val APP_NAME_ONLY = 1
}

object NotificationSinkState {
    const val OFF = 0
    const val ON = 1
    const val OS_DENIED = 2
    const val UNAVAILABLE = 3
    const val ASK_PENDING = 4
}

object NotificationPostFlags {
    const val CATCH_UP = 1 shl 0
    const val UPDATE = 1 shl 1
    const val REDACTED = 1 shl 2
    const val SILENT = 1 shl 3
    const val CONVERSATION = 1 shl 4
}

object NotificationCategory {
    const val OTHER = 0
    const val MESSAGE = 1
    const val EMAIL = 2
    const val CALL = 3
    const val REMINDER = 4
    const val SOCIAL = 5
}

data class SourceStateBody(val state: Int, val contentMode: Int, val flags: Int)
data class SinkStateBody(val state: Int, val flags: Int)
data class AppInfoBody(
    val appId: Int,
    val iconHash: ByteArray,
    val packageName: String,
    val label: String
) {
    override fun equals(other: Any?): Boolean =
        other is AppInfoBody &&
            appId == other.appId &&
            iconHash.contentEquals(other.iconHash) &&
            packageName == other.packageName &&
            label == other.label

    override fun hashCode(): Int {
        var result = appId
        result = 31 * result + iconHash.contentHashCode()
        result = 31 * result + packageName.hashCode()
        return 31 * result + label.hashCode()
    }
}

data class IconRequestBody(val appId: Int, val iconHash: ByteArray) {
    override fun equals(other: Any?): Boolean =
        other is IconRequestBody &&
            appId == other.appId &&
            iconHash.contentEquals(other.iconHash)

    override fun hashCode(): Int = 31 * appId + iconHash.contentHashCode()
}

data class IconDataBody(
    val appId: Int,
    val iconHash: ByteArray,
    val format: Int,
    val png: ByteArray
) {
    override fun equals(other: Any?): Boolean =
        other is IconDataBody &&
            appId == other.appId &&
            iconHash.contentEquals(other.iconHash) &&
            format == other.format &&
            png.contentEquals(other.png)

    override fun hashCode(): Int {
        var result = appId
        result = 31 * result + iconHash.contentHashCode()
        result = 31 * result + format
        return 31 * result + png.contentHashCode()
    }
}

data class PostBody(
    val notifId: Long,
    val appId: Int,
    val postedAtMs: Long,
    val flags: Int,
    val category: Int,
    val title: String,
    val text: String
)

/** Wire codecs for Spec 023 notification messages. */
object NotificationMessages {
    const val MAX_TITLE_BYTES = 256
    const val MAX_TEXT_BYTES = 1_024
    const val MAX_PACKAGE_BYTES = 128
    const val MAX_LABEL_BYTES = 64
    const val MAX_SYNC_IDS = 100
    const val ICON_FORMAT_PNG = 1

    fun notifId(key: String): Long {
        val digest = MessageDigest.getInstance("SHA-256")
            .digest(key.toByteArray(StandardCharsets.UTF_8))
        var value = 0L
        for (i in 0 until 8) {
            value = (value shl 8) or (digest[i].toLong() and 0xFF)
        }
        return value
    }

    fun iconHash(png: ByteArray): ByteArray =
        MessageDigest.getInstance("SHA-256").digest(png).copyOf(8)

    fun encodeSourceState(state: Int, contentMode: Int, flags: Int = 0): ByteArray =
        byteArrayOf(state.toByte(), contentMode.toByte(), flags.toByte())

    fun decodeSourceState(body: ByteArray): SourceStateBody? {
        if (body.size < 3) return null
        val state = body[0].toInt() and 0xFF
        val mode = body[1].toInt() and 0xFF
        if (state !in 0..3 || mode !in 0..1) return null
        return SourceStateBody(state, mode, body[2].toInt() and 0xFF)
    }

    fun encodeSinkState(state: Int, flags: Int): ByteArray =
        byteArrayOf(state.toByte(), flags.toByte())

    fun decodeSinkState(body: ByteArray): SinkStateBody? {
        if (body.size < 2) return null
        val state = body[0].toInt() and 0xFF
        if (state !in 0..4) return null
        return SinkStateBody(state, body[1].toInt() and 0xFF)
    }

    fun encodeAppInfo(
        appId: Int,
        iconHash: ByteArray,
        packageName: String,
        label: String
    ): ByteArray? {
        if (appId == 0 || iconHash.size != 8) return null
        val pkg = encodeStr8(packageName, MAX_PACKAGE_BYTES) ?: return null
        val lbl = encodeStr8(label, MAX_LABEL_BYTES) ?: return null
        return ByteBuffer.allocate(2 + 8 + pkg.size + lbl.size)
            .putShort(appId.toShort())
            .put(iconHash)
            .put(pkg)
            .put(lbl)
            .array()
    }

    fun decodeAppInfo(body: ByteArray): AppInfoBody? {
        val c = Cursor(body)
        val appId = c.readU16() ?: return null
        if (appId == 0) return null
        val hash = c.readBytes(8) ?: return null
        val packageName = c.readStr8(MAX_PACKAGE_BYTES) ?: return null
        val label = c.readStr8(MAX_LABEL_BYTES) ?: return null
        return AppInfoBody(appId, hash, packageName, label)
    }

    fun encodeIconRequest(appId: Int, iconHash: ByteArray): ByteArray? {
        if (appId == 0 || iconHash.size != 8) return null
        return ByteBuffer.allocate(10).putShort(appId.toShort()).put(iconHash).array()
    }

    fun decodeIconRequest(body: ByteArray): IconRequestBody? {
        val c = Cursor(body)
        val appId = c.readU16() ?: return null
        if (appId == 0) return null
        val hash = c.readBytes(8) ?: return null
        return IconRequestBody(appId, hash)
    }

    fun encodeIconData(
        appId: Int,
        iconHash: ByteArray,
        format: Int,
        png: ByteArray,
        maxIconBytes: Int = NotificationParams.DEFAULT_MAX_ICON_BYTES
    ): ByteArray? {
        if (appId == 0 || iconHash.size != 8 || format != ICON_FORMAT_PNG) return null
        if (png.size > maxIconBytes) return null
        return ByteBuffer.allocate(2 + 8 + 1 + png.size)
            .putShort(appId.toShort())
            .put(iconHash)
            .put(format.toByte())
            .put(png)
            .array()
    }

    fun decodeIconData(
        body: ByteArray,
        maxIconBytes: Int = NotificationParams.DEFAULT_MAX_ICON_BYTES
    ): IconDataBody? {
        val c = Cursor(body)
        val appId = c.readU16() ?: return null
        if (appId == 0) return null
        val hash = c.readBytes(8) ?: return null
        val format = c.readU8() ?: return null
        if (format != ICON_FORMAT_PNG) return null
        val png = c.remaining()
        if (png.size > maxIconBytes) return null
        return IconDataBody(appId, hash, format, png)
    }

    fun encodePost(
        notifId: Long,
        appId: Int,
        postedAtMs: Long,
        flags: Int,
        category: Int,
        title: String,
        text: String
    ): ByteArray? {
        if (appId == 0) return null
        val titleBytes = encodeStr16(truncateUtf8(title, MAX_TITLE_BYTES), MAX_TITLE_BYTES)
            ?: return null
        val textBytes = encodeStr16(truncateUtf8(text, MAX_TEXT_BYTES), MAX_TEXT_BYTES)
            ?: return null
        return ByteBuffer.allocate(8 + 2 + 8 + 2 + 1 + titleBytes.size + textBytes.size)
            .putLong(notifId)
            .putShort(appId.toShort())
            .putLong(postedAtMs)
            .putShort(flags.toShort())
            .put(category.toByte())
            .put(titleBytes)
            .put(textBytes)
            .array()
    }

    fun decodePost(body: ByteArray): PostBody? {
        val c = Cursor(body)
        val notifId = c.readU64() ?: return null
        val appId = c.readU16() ?: return null
        if (appId == 0) return null
        val postedAtMs = c.readU64() ?: return null
        val flags = c.readU16() ?: return null
        val category = c.readU8() ?: return null
        if (category !in 0..5) return null
        val title = c.readStr16(MAX_TITLE_BYTES) ?: return null
        val text = c.readStr16(MAX_TEXT_BYTES) ?: return null
        return PostBody(notifId, appId, postedAtMs, flags, category, title, text)
    }

    fun encodeNotifId(notifId: Long): ByteArray =
        ByteBuffer.allocate(8).putLong(notifId).array()

    fun decodeNotifId(body: ByteArray): Long? = Cursor(body).readU64()

    fun encodeSyncEnd(ids: LongArray): ByteArray? {
        if (ids.size > MAX_SYNC_IDS) return null
        val buf = ByteBuffer.allocate(2 + ids.size * 8)
        buf.putShort(ids.size.toShort())
        ids.forEach { buf.putLong(it) }
        return buf.array()
    }

    fun decodeSyncEnd(body: ByteArray): LongArray? {
        val c = Cursor(body)
        val count = c.readU16() ?: return null
        if (count > MAX_SYNC_IDS) return null
        val ids = LongArray(count)
        for (i in 0 until count) {
            ids[i] = c.readU64() ?: return null
        }
        return ids
    }

    /** Truncates at a UTF-8 code-point boundary and appends `…` when shortened. */
    fun truncateUtf8(text: String, maxBytes: Int): String {
        val ellipsis = "…"
        val ellipsisBytes = ellipsis.toByteArray(StandardCharsets.UTF_8)
        val raw = text.toByteArray(StandardCharsets.UTF_8)
        if (raw.size <= maxBytes) return text
        val budget = (maxBytes - ellipsisBytes.size).coerceAtLeast(0)
        val out = ArrayList<Byte>()
        var i = 0
        while (i < text.length) {
            val ch = text[i].toString().toByteArray(StandardCharsets.UTF_8)
            if (out.size + ch.size > budget) break
            out.addAll(ch.toList())
            i++
        }
        out.addAll(ellipsisBytes.toList())
        return String(out.toByteArray(), StandardCharsets.UTF_8)
    }

    private fun encodeStr8(text: String, max: Int): ByteArray? {
        val bytes = text.toByteArray(StandardCharsets.UTF_8)
        if (bytes.size > max || bytes.size > 255) return null
        return byteArrayOf(bytes.size.toByte()) + bytes
    }

    private fun encodeStr16(text: String, max: Int): ByteArray? {
        val bytes = text.toByteArray(StandardCharsets.UTF_8)
        if (bytes.size > max) return null
        return ByteBuffer.allocate(2 + bytes.size)
            .putShort(bytes.size.toShort())
            .put(bytes)
            .array()
    }

    private class Cursor(private val bytes: ByteArray) {
        private var index = 0

        fun remaining(): ByteArray = bytes.copyOfRange(index, bytes.size)

        fun readU8(): Int? {
            if (index >= bytes.size) return null
            return bytes[index++].toInt() and 0xFF
        }

        fun readU16(): Int? {
            if (index + 2 > bytes.size) return null
            val value = ((bytes[index].toInt() and 0xFF) shl 8) or
                (bytes[index + 1].toInt() and 0xFF)
            index += 2
            return value
        }

        fun readU64(): Long? {
            if (index + 8 > bytes.size) return null
            var value = 0L
            for (o in 0 until 8) {
                value = (value shl 8) or (bytes[index + o].toLong() and 0xFF)
            }
            index += 8
            return value
        }

        fun readBytes(count: Int): ByteArray? {
            if (count < 0 || index + count > bytes.size) return null
            val slice = bytes.copyOfRange(index, index + count)
            index += count
            return slice
        }

        fun readStr8(max: Int): String? {
            val length = readU8() ?: return null
            if (length > max) return null
            val raw = readBytes(length) ?: return null
            return decodeUtf8(raw)
        }

        fun readStr16(max: Int): String? {
            val length = readU16() ?: return null
            if (length > max) return null
            val raw = readBytes(length) ?: return null
            return decodeUtf8(raw)
        }

        private fun decodeUtf8(raw: ByteArray): String? = try {
            val decoder = StandardCharsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
            decoder.decode(ByteBuffer.wrap(raw)).toString()
        } catch (_: CharacterCodingException) {
            null
        }
    }
}
