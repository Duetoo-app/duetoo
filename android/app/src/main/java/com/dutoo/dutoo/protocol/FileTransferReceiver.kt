@file:Suppress(
    "LongParameterList",
    "UnusedParameter",
    "CyclomaticComplexMethod",
    "ReturnCount",
    "ComplexCondition",
    "UnusedPrivateProperty"
)

package com.dutoo.dutoo.protocol

/** Pure receiver pipeline for one peer (Spec 021 section 4.2). */
@Suppress("LargeClass", "TooManyFunctions")
class FileTransferReceiver(
    private val deviceId: ByteArray,
    private val peerParams: FileTransferParams,
    private val resumeNegotiated: Boolean,
    private val sink: FileSink,
    private val hasherFactory: IncrementalHasherFactory,
    private val freeSpace: FreeSpaceProbe,
    private val prompter: ConsentPrompter,
    private val journal: JournalStore,
    private val deviceLabel: String = "Device",
    private val askBeforeSaving: () -> Boolean = { true }
) {
    /** Invoked when an async consent decision produces outbound control messages. */
    var onPromptOutbound: ((List<Outbound>) -> Unit)? = null

    /** Invoked after a received file is hash-verified and published to storage. */
    var onFilePublished: ((publishedName: String, mime: String) -> Unit)? = null

    data class Active(
        val offer: FileOffer,
        val streamId: Long,
        val sanitizedName: String,
        var state: TransferState,
        var expectedOffset: Long,
        var received: Long,
        var publishedName: String?,
        var creditPending: Long
    )

    sealed class Outbound {
        data class Accept(val accept: FileAccept, val streamId: Long) : Outbound()
        data class Decline(val decline: FileDecline, val streamId: Long) : Outbound()
        data class Result(val result: FileResult, val streamId: Long) : Outbound()
        data class GrantCredit(val streamId: Long, val bytes: Long) : Outbound()
        data class Reset(val streamId: Long, val code: Int) : Outbound()
    }

    var active: Active? = null
        private set
    val pendingOffers = ArrayList<Active>()
    val recentDeclines = ArrayList<Long>()
    var rateLimited = false
        private set
    val batch = FileBatchTracker()
    var lastResultCode: Int? = null
        private set
    var snapshots: MutableList<TransferSnapshot> = mutableListOf()

    private var hasher: IncrementalHasher? = null
    private var lastDurableJournalMs = 0L
    private var lastDurableJournalBytes = 0L
    private var promptDeadlineMs: Long? = null

    fun handle(message: ControlMessage, now: Long): List<Outbound> =
        when (message.messageType) {
            FileTransferMessageType.offer -> handleOffer(message, now)
            FileTransferMessageType.start -> handleStart(message, now)
            FileTransferMessageType.data -> handleData(message, now)
            FileTransferMessageType.finish -> handleFinish(message, now)
            else -> emptyList()
        }

    fun tick(now: Long): List<Outbound> {
        val deadline = promptDeadlineMs ?: return emptyList()
        val current = active ?: pendingOffers.firstOrNull() ?: return emptyList()
        if (current.state != TransferState.AwaitingConsent || now < deadline) return emptyList()
        promptDeadlineMs = null
        return decline(current.streamId, FileTransferErrorCode.declinedByUser, now, recordDecline = true)
    }

    fun cancel(now: Long): List<Outbound> {
        val current = active ?: return emptyList()
        sink.abort()
        journal.remove(current.offer.transferId)
        batch.close(deviceId, current.offer.batchId)
        active = null
        return listOf(Outbound.Reset(current.streamId, ControlErrorCode.CANCELLED_BY_USER))
    }

    fun sessionDidClose(keepPartial: Boolean) {
        prompter.cancelPrompt()
        val current = active
        if (current != null && !keepPartial) {
            sink.abort()
            journal.remove(current.offer.transferId)
        }
        active = null
        pendingOffers.clear()
        batch.clearSession()
    }

    fun forgetDevice() {
        sink.abort()
        active?.let { journal.remove(it.offer.transferId) }
        journal.removeAll(deviceId)
        active = null
        pendingOffers.clear()
        batch.clearSession()
    }

    fun resolvePrompt(decision: ConsentDecision, streamId: Long, now: Long): List<Outbound> {
        promptDeadlineMs = null
        return when (decision) {
            ConsentDecision.ACCEPT -> {
                val entry = active ?: pendingOffers.firstOrNull { it.streamId == streamId }
                    ?: return emptyList()
                batch.markAccepted(deviceId, entry.offer.batchId, now)
                acceptNow(entry, resumeOffset = 0, prefixHash = null, now)
            }
            ConsentDecision.DECLINE, ConsentDecision.TIMEOUT ->
                decline(streamId, FileTransferErrorCode.declinedByUser, now, recordDecline = true)
        }
    }

    private fun handleOffer(message: ControlMessage, now: Long): List<Outbound> {
        val offer = FileOffer.decode(message.body) ?: return listOf(
            Outbound.Reset(message.streamId, ControlErrorCode.BAD_MESSAGE)
        )
        pruneDeclines(now)
        if (rateLimited) {
            return decline(message.streamId, FileTransferErrorCode.rateLimited, now, recordDecline = false)
        }
        if (offer.fileSize > peerParams.maxFileSize) {
            return decline(message.streamId, FileTransferErrorCode.fileTooLarge, now, recordDecline = false)
        }
        if (freeSpace.availableBytes() < FileTransferLimits.freeSpaceNeeded(offer.fileSize)) {
            return decline(message.streamId, FileTransferErrorCode.noSpace, now, recordDecline = false)
        }
        val activeCount = if (active != null) 1 else 0
        if (activeCount >= peerParams.maxConcurrentIncoming ||
            pendingOffers.size >= FileTransferLimits.maxPendingOffers
        ) {
            return decline(message.streamId, FileTransferErrorCode.busy, now, recordDecline = false)
        }
        batch.validateOffer(deviceId, offer, now)?.let { code ->
            return decline(message.streamId, code, now, recordDecline = false)
        }
        val sanitized = FileNameSanitizer.sanitize(offer.name)
        val entry = Active(
            offer = offer,
            streamId = message.streamId,
            sanitizedName = sanitized,
            state = TransferState.AwaitingConsent,
            expectedOffset = 0,
            received = 0,
            publishedName = null,
            creditPending = 0
        )

        if (resumeNegotiated && offer.resumeOfEarlierAttempt) {
            val journalEntry = matchingJournal(offer)
            if (journalEntry != null && !journalEntry.isExpired(now)) {
                return autoAcceptResume(entry, journalEntry, now)
            }
        }

        val batchAlreadyAccepted = batch.isAccepted(deviceId, offer.batchId) &&
            !batch.needsPrompt(deviceId, offer.batchId)
        val openBatchContinuation = batch.openBatch(deviceId, offer.batchId)?.accepted == true &&
            offer.batchIndex > 0
        if (batchAlreadyAccepted || openBatchContinuation || !askBeforeSaving()) {
            batch.markAccepted(deviceId, offer.batchId, now)
            return acceptNow(entry, resumeOffset = 0, prefixHash = null, now)
        }

        if (offer.batchIndex == 0) {
            pendingOffers.add(entry)
            if (active == null) active = entry
            promptDeadlineMs = now + FileTransferLimits.promptTimeoutMs
            val risky = FileNameSanitizer.isRiskyExecutable(sanitized)
            prompter.prompt(
                deviceLabel = deviceLabel,
                sanitizedNames = listOf(sanitized),
                fileCount = offer.batchCount,
                totalSize = offer.batchTotalSize,
                risky = risky,
                now = now
            ) { decision ->
                val outbound = resolvePrompt(decision, message.streamId, now)
                onPromptOutbound?.invoke(outbound)
            }
            return emptyList()
        }

        if (batch.openBatch(deviceId, offer.batchId)?.accepted == true) {
            return acceptNow(entry, resumeOffset = 0, prefixHash = null, now)
        }
        return decline(message.streamId, FileTransferErrorCode.batchViolation, now, recordDecline = false)
    }

    private fun autoAcceptResume(
        entry: Active,
        journalEntry: FileTransferJournalEntry,
        now: Long
    ): List<Outbound> =
        try {
            sink.reopen(journalEntry.bytesDurable)
            val prefix = sink.readPrefix(journalEntry.bytesDurable)
            val prefixHasher = hasherFactory.make()
            prefixHasher.update(prefix)
            val probe = hasherFactory.make()
            probe.update(prefix)
            val prefixHash = probe.finalize()
            hasher = hasherFactory.make().also { it.update(prefix) }
            acceptNow(entry, journalEntry.bytesDurable, prefixHash, now)
        } catch (_: Exception) {
            decline(entry.streamId, FileTransferErrorCode.resumeRejected, now, recordDecline = false)
        }

    private fun matchingJournal(offer: FileOffer): FileTransferJournalEntry? =
        journal.loadAll().firstOrNull {
            it.deviceId.contentEquals(deviceId) &&
                it.transferId.contentEquals(offer.transferId) &&
                it.fileSize == offer.fileSize &&
                it.batchId.contentEquals(offer.batchId)
        }

    private fun acceptNow(
        entry: Active,
        resumeOffset: Long,
        prefixHash: ByteArray?,
        now: Long
    ): List<Outbound> {
        try {
            if (resumeOffset == 0L) {
                sink.create(entry.sanitizedName, entry.offer.transferId)
                hasher = hasherFactory.make()
            } else {
                sink.truncate(resumeOffset)
            }
        } catch (_: Exception) {
            return decline(entry.streamId, FileTransferErrorCode.ioError, now, recordDecline = false)
        }
        val updated = entry.copy(
            state = TransferState.Accepted,
            expectedOffset = resumeOffset,
            received = resumeOffset
        )
        active = updated
        pendingOffers.removeAll { it.streamId == entry.streamId }
        upsertJournal(updated, now)
        val accept = FileAccept(entry.offer.transferId, resumeOffset, prefixHash)
        return listOf(
            Outbound.Accept(accept, entry.streamId),
            Outbound.GrantCredit(entry.streamId, FileTransferLimits.streamWindowTopUp),
            Outbound.GrantCredit(0, FileTransferLimits.connectionWindowTopUp)
        )
    }

    private fun handleStart(message: ControlMessage, now: Long): List<Outbound> {
        val current = active
        if (current == null || current.streamId != message.streamId) {
            return listOf(Outbound.Reset(message.streamId, ControlErrorCode.BAD_MESSAGE))
        }
        val start = FileStart.decode(message.body)
            ?: return listOf(Outbound.Reset(message.streamId, ControlErrorCode.BAD_MESSAGE))
        var updated = current
        if (start.offset == 0L && current.received > 0) {
            return try {
                sink.truncate(0)
                hasher = hasherFactory.make()
                updated = current.copy(received = 0)
                updated = updated.copy(expectedOffset = start.offset, state = TransferState.Transferring)
                active = updated
                emptyList()
            } catch (_: Exception) {
                fail(current, FileTransferErrorCode.ioError, now)
            }
        }
        updated = current.copy(
            expectedOffset = start.offset,
            received = start.offset,
            state = TransferState.Transferring
        )
        active = updated
        return emptyList()
    }

    private fun handleData(message: ControlMessage, now: Long): List<Outbound> {
        val current = active
        if (current == null || current.streamId != message.streamId ||
            (current.state != TransferState.Transferring && current.state != TransferState.Accepted)
        ) {
            return listOf(Outbound.Reset(message.streamId, ControlErrorCode.BAD_MESSAGE))
        }
        val chunk = message.body
        if (chunk.isEmpty() || chunk.size > FileTransferLimits.chunkSize) {
            return fail(current, FileTransferErrorCode.sizeMismatch, now)
        }
        val newReceived = current.received + chunk.size
        if (newReceived > current.offer.fileSize) {
            return fail(current, FileTransferErrorCode.sizeMismatch, now)
        }
        return try {
            sink.write(current.received, chunk)
            hasher?.update(chunk)
            val updated = current.copy(
                received = newReceived,
                expectedOffset = newReceived,
                state = TransferState.Transferring
            )
            active = updated
            maybeJournal(updated, now)
            listOf(Outbound.GrantCredit(message.streamId, chunk.size.toLong()))
        } catch (_: Exception) {
            fail(current, FileTransferErrorCode.ioError, now)
        }
    }

    private fun handleFinish(message: ControlMessage, now: Long): List<Outbound> {
        val current = active
        if (current == null || current.streamId != message.streamId) {
            return listOf(Outbound.Reset(message.streamId, ControlErrorCode.BAD_MESSAGE))
        }
        val finish = FileFinish.decode(message.body)
            ?: return listOf(Outbound.Reset(message.streamId, ControlErrorCode.BAD_MESSAGE))
        active = current.copy(state = TransferState.Verifying)
        if (current.received != current.offer.fileSize ||
            finish.totalSize != current.offer.fileSize ||
            finish.totalSize != current.received
        ) {
            return fail(current, FileTransferErrorCode.sizeMismatch, now)
        }
        val digest = hasher?.finalize() ?: ByteArray(0)
        if (!digest.contentEquals(finish.sha256)) {
            return fail(current, FileTransferErrorCode.hashMismatch, now)
        }
        return try {
            val published = sink.publish(current.sanitizedName)
            lastResultCode = FileTransferErrorCode.ok
            journal.remove(current.offer.transferId)
            val streamId = current.streamId
            active = null
            onFilePublished?.invoke(published, current.offer.mime)
            listOf(Outbound.Result(FileResult(0), streamId))
        } catch (_: Exception) {
            fail(current, FileTransferErrorCode.ioError, now)
        }
    }

    private fun decline(
        streamId: Long,
        code: Int,
        now: Long,
        recordDecline: Boolean
    ): List<Outbound> {
        if (active?.streamId == streamId) {
            active?.let { batch.close(deviceId, it.offer.batchId) }
            active = null
        }
        pendingOffers.removeAll { it.streamId == streamId }
        if (recordDecline) {
            recentDeclines.add(now)
            pruneDeclines(now)
            if (recentDeclines.size >= FileTransferLimits.declinesBeforeBlock) {
                rateLimited = true
            }
        }
        lastResultCode = code
        return listOf(Outbound.Decline(FileDecline(code), streamId))
    }

    private fun fail(current: Active, code: Int, now: Long): List<Outbound> {
        val deletePartial = code in listOf(
            FileTransferErrorCode.hashMismatch,
            FileTransferErrorCode.sizeMismatch,
            FileTransferErrorCode.batchViolation,
            ControlErrorCode.CANCELLED_BY_USER,
            ControlErrorCode.PERMISSION_REVOKED
        )
        if (deletePartial) {
            sink.abort()
            journal.remove(current.offer.transferId)
        }
        lastResultCode = code
        active = null
        return listOf(Outbound.Result(FileResult(code), current.streamId))
    }

    private fun pruneDeclines(now: Long) {
        recentDeclines.removeAll { now - it >= FileTransferLimits.declineWindowMs }
    }

    private fun upsertJournal(current: Active, now: Long) {
        journal.upsert(
            FileTransferJournalEntry(
                deviceId = deviceId,
                transferId = current.offer.transferId,
                batchId = current.offer.batchId,
                batchIndex = current.offer.batchIndex,
                batchCount = current.offer.batchCount,
                batchTotalSize = current.offer.batchTotalSize,
                sanitizedName = current.sanitizedName,
                fileSize = current.offer.fileSize,
                bytesDurable = sink.durableOffset,
                createdAtMs = now
            )
        )
        lastDurableJournalMs = now
        lastDurableJournalBytes = sink.durableOffset
    }

    private fun maybeJournal(current: Active, now: Long) {
        val durable = sink.durableOffset
        val bytesDelta = durable - lastDurableJournalBytes
        val timeDelta = now - lastDurableJournalMs
        if (bytesDelta >= FileTransferLimits.durableJournalIntervalBytes ||
            timeDelta >= FileTransferLimits.durableJournalIntervalMs
        ) {
            upsertJournal(current, now)
        }
    }
}
