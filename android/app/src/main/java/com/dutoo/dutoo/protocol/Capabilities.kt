package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.AvcProfile
import com.dutoo.dutoo.HelloMessage
import java.nio.ByteBuffer

/** Capability ids of the Spec 029 registry. Feature specs append here. */
object ControlCapabilityId {
    const val CORE = 0x0001
    const val FILE_TRANSFER = 0x0010
    const val CLIPBOARD = 0x0011
    const val NOTIFICATIONS = 0x0020
    const val REVERSE_CAST = 0x0030
    const val REVERSE_CAST_INPUT = 0x0031
    const val SHARED_KM = 0x0032
    const val WEBCAM_MIC = 0x0033
    const val PEN_STYLUS = 0x0034
    const val DEVICE_HUB = 0x0040
    const val DEBUG_SINK = 0xFF01
}

/** Core `ERROR` codes. Codes from `0x0100` belong to the capability in `refCap`. */
object ControlErrorCode {
    const val UNSUPPORTED_CAPABILITY = 0x0001
    const val UNSUPPORTED_TYPE = 0x0002
    const val BAD_MESSAGE = 0x0003
    const val NOT_PERMITTED = 0x0004
    const val FLOW_CONTROL_VIOLATION = 0x0005
    const val STREAM_LIMIT = 0x0006
    const val RATE_LIMITED = 0x0007
    const val TOO_LARGE = 0x0008
    const val UNSUPPORTED_REVISION = 0x0009
    const val CANCELLED_BY_USER = 0x000A
    const val PERMISSION_REVOKED = 0x000B
    const val RESOURCE_UNAVAILABLE = 0x000C
    const val INTERNAL = 0x000D
    const val STREAM_CLOSED = 0x000E
}

/** What a peer announced about the session it is opening. */
enum class SessionKind { DISPLAY, COMPANION }

/**
 * Additive HELLO profile-list sentinels (Spec 029 section 2.1).
 * Old hosts skip unknown profile ids, so these never alter HACK.
 */
object CapabilityGate {
    const val CONTROL_PROFILE_ID = 0x81
    const val SESSION_KIND_PROFILE_ID = 0x82
    const val FIRST_SENTINEL = 0x80
    const val COMPANION_LEVEL = 1
    const val CURRENT_CONTROL_REVISION = 1

    fun controlEntry(revision: Int = CURRENT_CONTROL_REVISION): AvcProfile =
        AvcProfile(CONTROL_PROFILE_ID, revision)

    /** Offered control revision, or null when absent or zero. */
    fun helloControlRevision(hello: HelloMessage): Int? =
        hello.profiles.firstOrNull { it.profile == CONTROL_PROFILE_ID }
            ?.level?.takeIf { it > 0 }

    /** Reserved: only level 1 means a companion session. */
    fun helloSessionKind(hello: HelloMessage): SessionKind {
        val companion = hello.profiles.any {
            it.profile == SESSION_KIND_PROFILE_ID && it.level == COMPANION_LEVEL
        }
        return if (companion) SessionKind.COMPANION else SessionKind.DISPLAY
    }

    /** Real AVC profiles only: every sentinel (>= 0x80) is stripped. */
    fun avcProfiles(hello: HelloMessage): List<AvcProfile> =
        hello.profiles.filter { it.profile < FIRST_SENTINEL }
}

/** Which side may originate messages of a capability. */
object CapabilityRoles {
    const val SEND = 1
    const val RECEIVE = 2
    const val ALL = SEND or RECEIVE
}

/** One advertised capability inside `CAPS`. */
class CapabilityEntry(
    val id: Int,
    val maxRevision: Int,
    val roles: Int,
    val params: ByteArray = ByteArray(0)
) {
    override fun equals(other: Any?): Boolean =
        other is CapabilityEntry &&
            id == other.id &&
            maxRevision == other.maxRevision &&
            roles == other.roles &&
            params.contentEquals(other.params)

    override fun hashCode(): Int =
        ((id * 31 + maxRevision) * 31 + roles) * 31 + params.contentHashCode()

    companion object {
        const val MAX_PARAMS = 16

        /** The mandatory core entry with this side's receive windows. */
        fun core(params: ControlCoreParams = ControlCoreParams.DEFAULTS) = CapabilityEntry(
            ControlCapabilityId.CORE,
            1,
            CapabilityRoles.ALL,
            params.encode()
        )
    }
}

/** Receive windows a side grants its peer (core entry params). */
data class ControlCoreParams(
    val connectionWindow: Long,
    val streamWindow: Long,
    val maxOpenStreams: Int
) {
    fun encode(): ByteArray = ByteBuffer.allocate(SIZE)
        .putInt(connectionWindow.toInt())
        .putInt(streamWindow.toInt())
        .put(maxOpenStreams.toByte())
        .array()

    companion object {
        private const val SIZE = 9
        val DEFAULTS = ControlCoreParams(262_144, 131_072, 8)

        fun decode(bytes: ByteArray): ControlCoreParams? {
            if (bytes.size != SIZE) return null
            val buffer = ByteBuffer.wrap(bytes)
            return ControlCoreParams(
                buffer.int.toLong() and 0xFFFF_FFFFL,
                buffer.int.toLong() and 0xFFFF_FFFFL,
                buffer.get().toInt() and 0xFF
            )
        }
    }
}

/** The sealed capability announcement (Spec 029 section 2.3). */
data class CapsMessage(val entries: List<CapabilityEntry>) {
    /** Null when any entry is out of range (a local programming error). */
    fun encode(): ByteArray? {
        if (entries.size !in 1..MAX_ENTRIES) return null
        val buffer = ByteBuffer.allocate(MAX_ENCODED_SIZE)
        buffer.put(entries.size.toByte())
        for (entry in entries) {
            val valid = entry.maxRevision > 0 && entry.roles in 1..CapabilityRoles.ALL &&
                entry.params.size <= CapabilityEntry.MAX_PARAMS
            if (!valid) return null
            buffer.putShort(entry.id.toShort())
                .put(entry.maxRevision.toByte())
                .put(entry.roles.toByte())
                .put(entry.params.size.toByte())
                .put(entry.params)
        }
        return buffer.array().copyOf(buffer.position())
    }

    companion object {
        const val MAX_ENTRIES = 32
        const val MAX_ENCODED_SIZE = 1024
        private const val ENTRY_HEADER = 5

        fun decode(bytes: ByteArray): CapsMessage? {
            val count = if (bytes.isEmpty()) 0 else bytes[0].toInt() and 0xFF
            if (bytes.size > MAX_ENCODED_SIZE || count !in 1..MAX_ENTRIES) return null
            val entries = ArrayList<CapabilityEntry>(count)
            var offset = 1
            repeat(count) {
                val entry = decodeEntry(bytes, offset) ?: return null
                if (entries.any { it.id == entry.id }) return null
                entries.add(entry)
                offset += ENTRY_HEADER + entry.params.size
            }
            return if (offset == bytes.size) CapsMessage(entries) else null
        }

        private fun decodeEntry(bytes: ByteArray, offset: Int): CapabilityEntry? {
            if (bytes.size - offset < ENTRY_HEADER) return null
            val revision = bytes[offset + 2].toInt() and 0xFF
            val roles = bytes[offset + 3].toInt() and CapabilityRoles.ALL
            val paramLength = bytes[offset + 4].toInt() and 0xFF
            val paramsStart = offset + ENTRY_HEADER
            val valid = revision > 0 && roles != 0 &&
                paramLength <= CapabilityEntry.MAX_PARAMS &&
                bytes.size - paramsStart >= paramLength
            if (!valid) return null
            return CapabilityEntry(
                readU16(bytes, offset),
                revision,
                roles,
                bytes.copyOfRange(paramsStart, paramsStart + paramLength)
            )
        }
    }
}

internal fun readU16(bytes: ByteArray, offset: Int): Int =
    ((bytes[offset].toInt() and 0xFF) shl 8) or (bytes[offset + 1].toInt() and 0xFF)

internal fun readU32(bytes: ByteArray, offset: Int): Long =
    (readU16(bytes, offset).toLong() shl 16) or readU16(bytes, offset + 2).toLong()

/** One capability both sides announced. */
class NegotiatedCapability(
    val id: Int,
    val revision: Int,
    val canSend: Boolean,
    val canReceive: Boolean,
    val peerParams: ByteArray
) {
    /** False when neither side may originate anything (receive-only both). */
    val isUsable: Boolean get() = canSend || canReceive
}

enum class ControlNegotiationFailure(val label: String) {
    CORE_MISSING("coreMissing"),
    CORE_PARAMS("coreParams")
}

/** Result of intersecting two `CAPS` messages. */
class ControlNegotiation(
    /** Non-core capabilities only; core is implicit and mandatory. */
    val capabilities: Map<Int, NegotiatedCapability>,
    val peerCore: ControlCoreParams
)

sealed class NegotiationResult {
    class Ok(val negotiation: ControlNegotiation) : NegotiationResult()
    class Failed(val reason: ControlNegotiationFailure) : NegotiationResult()
}

/** Pure intersection of local and peer capabilities. */
object CapabilityNegotiator {
    fun negotiate(local: CapsMessage, peer: CapsMessage): NegotiationResult {
        val peerCoreEntry = peer.entries.firstOrNull { it.id == ControlCapabilityId.CORE }
            ?: return NegotiationResult.Failed(ControlNegotiationFailure.CORE_MISSING)
        val peerCore = ControlCoreParams.decode(peerCoreEntry.params)
            ?: return NegotiationResult.Failed(ControlNegotiationFailure.CORE_PARAMS)
        val peerById = peer.entries.associateBy { it.id }
        val negotiated = HashMap<Int, NegotiatedCapability>()
        for (entry in local.entries) {
            val other = peerById[entry.id]
            if (entry.id == ControlCapabilityId.CORE || other == null) continue
            negotiated[entry.id] = NegotiatedCapability(
                entry.id,
                minOf(entry.maxRevision, other.maxRevision),
                canSend = entry.roles has CapabilityRoles.SEND && other.roles has CapabilityRoles.RECEIVE,
                canReceive = entry.roles has CapabilityRoles.RECEIVE && other.roles has CapabilityRoles.SEND,
                peerParams = other.params
            )
        }
        return NegotiationResult.Ok(ControlNegotiation(negotiated, peerCore))
    }

    private infix fun Int.has(flag: Int): Boolean = this and flag != 0
}
