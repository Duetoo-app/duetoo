@file:Suppress("ComplexCondition", "ReturnCount", "UnusedParameter")

package com.dutoo.dutoo.protocol

import kotlin.random.Random

/** Pure sender pipeline for one batch of files (Spec 021 section 4.3). */
@Suppress("TooManyFunctions", "LargeClass")
class FileTransferSender(
    files: List<Triple<FileSource, String, String>>,
    batchId: ByteArray = Random.Default.nextBytes(ByteArray(8)),
    private val hasherFactory: IncrementalHasherFactory,
    private val peerMaxFileSize: Long = FileTransferLimits.maxFileSize
) {
    data class QueuedFile(
        val source: FileSourceBox,
        val name: String,
        val mime: String,
        val transferId: ByteArray
    )

    class FileSourceBox(val source: FileSource) {
        private val id: Int = System.identityHashCode(source)
        override fun equals(other: Any?): Boolean =
            other is FileSourceBox && id == other.id
        override fun hashCode(): Int = id
    }

    sealed class Outbound {
        data class Offer(val offer: FileOffer, val streamId: Long) : Outbound()
        data class Start(val start: FileStart, val streamId: Long) : Outbound()
        data class Data(val chunk: ByteArray, val streamId: Long) : Outbound()
        data class Finish(val finish: FileFinish, val streamId: Long) : Outbound()
        data class Reset(val streamId: Long, val code: Int) : Outbound()
    }

    var state: TransferState = TransferState.Offered
        private set
    var streamId: Long? = null
        private set
    var transferId: ByteArray? = null
        private set
    var bytesSent: Long = 0
        private set
    var creditAvailable: Long = 0
        private set
    val readAhead = ArrayList<ByteArray>()
    val batchId: ByteArray = batchId.copyOf()
    val batchFiles: List<QueuedFile>
    var batchIndex = 0
        private set
    var pacer = TransferPacer()

    private var hasher: IncrementalHasher? = null
    private var startOffset: Long = 0
    private var offerDeadlineMs: Long? = null
    private var currentSource: FileSource? = null
    private var currentName = ""
    private var currentMime = ""
    private var currentSize: Long = 0
    private var currentModified: Long = 0

    init {
        batchFiles = files.map { (source, name, mime) ->
            QueuedFile(
                source = FileSourceBox(source),
                name = name,
                mime = mime,
                transferId = Random.Default.nextBytes(ByteArray(16))
            )
        }
    }

    fun startNext(streamId: Long, now: Long): List<Outbound>? {
        if (batchIndex >= batchFiles.size) return null
        val file = batchFiles[batchIndex]
        val source = file.source.source
        if (source.size > peerMaxFileSize) {
            batchIndex += 1
            return startNext(streamId, now)
        }
        currentSource = source
        currentName = FileNameSanitizer.sanitize(file.name)
        currentMime = file.mime.take(FileTransferLimits.maxMimeBytes)
        currentSize = source.size
        currentModified = source.modifiedMillis
        transferId = file.transferId
        this.streamId = streamId
        bytesSent = 0
        creditAvailable = 0
        readAhead.clear()
        hasher = hasherFactory.make()
        startOffset = 0
        state = TransferState.AwaitingConsent
        offerDeadlineMs = now + FileTransferLimits.promptTimeoutMs
        val total = batchFiles.fold(0L) { acc, q -> acc + q.source.source.size }
        val offer = FileOffer(
            transferId = file.transferId,
            batchId = batchId,
            batchIndex = batchIndex,
            batchCount = batchFiles.size,
            batchTotalSize = total,
            fileSize = source.size,
            modifiedMillis = source.modifiedMillis,
            hashAlgo = 1,
            flags = 0,
            name = currentName,
            mime = currentMime
        )
        return listOf(Outbound.Offer(offer, streamId))
    }

    fun handle(message: ControlMessage, now: Long): List<Outbound> {
        val sid = streamId ?: return emptyList()
        if (message.streamId != sid) return emptyList()
        return when (message.messageType) {
            FileTransferMessageType.accept -> handleAccept(message, now)
            FileTransferMessageType.decline -> {
                state = TransferState.Declined
                streamId = null
                batchIndex = batchFiles.size
                emptyList()
            }
            FileTransferMessageType.result -> handleResult(message)
            else -> emptyList()
        }
    }

    fun onCredit(bytes: Long) {
        creditAvailable += bytes
    }

    fun tick(now: Long, videoUnhealthy: Boolean): List<Outbound> {
        val sid = streamId
        if (state == TransferState.AwaitingConsent) {
            val deadline = offerDeadlineMs
            if (deadline != null && now >= deadline && sid != null) {
                state = TransferState.Cancelled
                streamId = null
                return listOf(Outbound.Reset(sid, ControlErrorCode.CANCELLED_BY_USER))
            }
        }
        val source = currentSource
        if (state != TransferState.Transferring && state != TransferState.Accepted ||
            sid == null || source == null
        ) {
            return emptyList()
        }
        if (!pacer.allowSend(now, videoUnhealthy)) return emptyList()
        fillReadAhead(source)
        val outbound = ArrayList<Outbound>()
        while (readAhead.isNotEmpty() && creditAvailable >= readAhead[0].size) {
            val chunk = readAhead.removeAt(0)
            creditAvailable -= chunk.size
            hasher?.update(chunk)
            bytesSent += chunk.size
            outbound.add(Outbound.Data(chunk, sid))
        }
        val finishExtra = if (bytesSent >= currentSize && readAhead.isEmpty()) {
            finishIfReady(sid, source)
        } else {
            emptyList()
        }
        return outbound + finishExtra
    }

    fun cancel(): List<Outbound> {
        val sid = streamId ?: return emptyList()
        state = TransferState.Cancelled
        streamId = null
        return listOf(Outbound.Reset(sid, ControlErrorCode.CANCELLED_BY_USER))
    }

    private fun handleAccept(message: ControlMessage, now: Long): List<Outbound> {
        val accept = FileAccept.decode(message.body) ?: return emptyList()
        val tid = transferId ?: return emptyList()
        val sid = streamId ?: return emptyList()
        val source = currentSource ?: return emptyList()
        if (!accept.transferId.contentEquals(tid)) return emptyList()
        offerDeadlineMs = null
        var offset = accept.resumeOffset
        if (offset > 0 && accept.prefixHash != null) {
            offset = try {
                val prefix = source.read(0, offset.toInt())
                val probe = hasherFactory.make()
                probe.update(prefix)
                if (!probe.finalize().contentEquals(accept.prefixHash)) {
                    0
                } else {
                    hasher = hasherFactory.make().also { it.update(prefix) }
                    offset
                }
            } catch (_: Exception) {
                0
            }
        }
        if (offset == 0L) hasher = hasherFactory.make()
        startOffset = offset
        bytesSent = offset
        state = TransferState.Transferring
        fillReadAhead(source)
        return listOf(Outbound.Start(FileStart(offset), sid))
    }

    private fun handleResult(message: ControlMessage): List<Outbound> {
        val result = FileResult.decode(message.body) ?: return emptyList()
        if (result.code == 0) {
            state = TransferState.Completed
            batchIndex += 1
        } else {
            state = TransferState.Failed(result.code)
            batchIndex = batchFiles.size
        }
        streamId = null
        return emptyList()
    }

    private fun fillReadAhead(source: FileSource) {
        while (readAhead.size < FileTransferLimits.readAheadChunks) {
            val already = bytesSent + readAhead.fold(0L) { acc, buf -> acc + buf.size }
            if (already >= currentSize) return
            val remaining = minOf(
                FileTransferLimits.senderChunkSize.toLong(),
                currentSize - already
            ).toInt()
            if (remaining <= 0) return
            try {
                val data = source.read(already, remaining)
                if (data.isEmpty()) return
                readAhead.add(data)
            } catch (_: Exception) {
                return
            }
        }
    }

    private fun finishIfReady(streamId: Long, source: FileSource): List<Outbound> {
        if (!source.stillMatches(currentSize, currentModified)) {
            state = TransferState.Failed(FileTransferErrorCode.sourceUnavailable)
            this.streamId = null
            return listOf(Outbound.Reset(streamId, FileTransferErrorCode.sourceUnavailable))
        }
        val digest = hasher?.finalize() ?: return emptyList()
        state = TransferState.Verifying
        val finish = FileFinish(currentSize, sha256 = digest)
        if (finish.encode() == null) return emptyList()
        this.streamId = streamId
        return listOf(Outbound.Finish(finish, streamId))
    }
}
