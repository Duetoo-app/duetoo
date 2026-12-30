@file:Suppress("LongParameterList", "UnusedPrivateProperty", "LoopWithTooManyJumpStatements")

package com.dutoo.dutoo.protocol

/** Registers capability `0x0010` with the 029 dispatcher (Spec 021). */
class FileTransferHandler(
    private val settings: FileTransferSettings,
    private val sinkFactory: () -> FileSink,
    private val hasherFactory: IncrementalHasherFactory,
    private val freeSpace: FreeSpaceProbe,
    private val prompter: ConsentPrompter,
    private val journal: JournalStore,
    private val videoHealth: VideoHealthSource = AlwaysHealthyVideo(),
    private val deviceLabel: String = "Device",
    localParams: FileTransferParams = FileTransferParams.defaults,
    private val askBeforeSaving: () -> Boolean = { true }
) : ControlCapabilityHandler {
    override val descriptor = CapabilityDescriptor(
        ControlCapabilityId.FILE_TRANSFER,
        1,
        CapabilityRoles.SEND or CapabilityRoles.RECEIVE,
        localParams.encode(),
        ControlPriority.BULK
    )

    var negotiated: NegotiatedCapability? = null
        private set
    var peerParams: FileTransferParams = FileTransferParams.defaults
        private set
    var receiver: FileTransferReceiver? = null
        private set
    var sender: FileTransferSender? = null
        private set

    private var resumeNegotiated = false
    private var activeContext: ControlHandlerContext? = null

    /** Invoked after a received file is hash-verified and published to storage. */
    var onFilePublished: ((publishedName: String, mime: String) -> Unit)? = null

    override fun sessionDidNegotiate(capability: NegotiatedCapability, context: ControlHandlerContext) {
        activeContext = context
        negotiated = capability
        peerParams = FileTransferParams.decode(capability.peerParams)
        resumeNegotiated = FileTransferParams.defaults.resumeSupported && peerParams.resumeSupported
        receiver = FileTransferReceiver(
            deviceId = context.deviceId,
            peerParams = peerParams,
            resumeNegotiated = resumeNegotiated,
            sink = sinkFactory(),
            hasherFactory = hasherFactory,
            freeSpace = freeSpace,
            prompter = prompter,
            journal = journal,
            deviceLabel = deviceLabel,
            askBeforeSaving = askBeforeSaving
        ).also { recv ->
            recv.onFilePublished = { name, mime -> onFilePublished?.invoke(name, mime) }
            recv.onPromptOutbound = { outbound ->
                val ctx = activeContext
                if (ctx != null) {
                    FileTransferControl.withControlGuard {
                        applyReceiver(outbound, ctx)
                    }
                    FileTransferControl.flushPending()
                }
            }
        }
    }

    override fun handle(
        message: ControlMessage,
        context: ControlHandlerContext
    ): ControlHandleOutcome {
        activeContext = context
        return when (message.messageType) {
            FileTransferMessageType.offer,
            FileTransferMessageType.start,
            FileTransferMessageType.data,
            FileTransferMessageType.finish -> {
                val recv = receiver ?: return ControlHandleOutcome.HANDLED
                applyReceiver(recv.handle(message, context.now), context)
                ControlHandleOutcome.HANDLED
            }
            FileTransferMessageType.accept,
            FileTransferMessageType.decline,
            FileTransferMessageType.result -> {
                val snd = sender ?: return ControlHandleOutcome.HANDLED
                applySender(snd.handle(message, context.now), context)
                ControlHandleOutcome.HANDLED
            }
            else -> ControlHandleOutcome.UNSUPPORTED_TYPE
        }
    }

    override fun streamDidReset(streamId: Long, code: Int, origin: ControlStreamOrigin) {
        if (code == ControlErrorCode.CANCELLED_BY_USER || code == ControlErrorCode.PERMISSION_REVOKED) {
            receiver?.forgetDevice()
        }
        if (sender?.streamId == streamId) {
            sender = null
        }
    }

    override fun stateDidChange(change: ControlStateChange, context: ControlHandlerContext) {
        if (change is ControlStateChange.Policy && !change.allowed) {
            sender?.streamId?.let { context.resetStream(it, ControlErrorCode.PERMISSION_REVOKED) }
            receiver?.active?.streamId?.let { context.resetStream(it, ControlErrorCode.PERMISSION_REVOKED) }
        }
        if (change is ControlStateChange.Channel && change.state is ControlChannelState.Failed) {
            receiver?.sessionDidClose(keepPartial = true)
            sender = null
        }
    }

    override fun sessionDidClose(reason: ControlCloseReason) {
        if (reason is ControlCloseReason.Revoked) {
            receiver?.forgetDevice()
            return
        }
        val keep = when (reason) {
            ControlCloseReason.UserDisconnect,
            ControlCloseReason.PeerEnded,
            ControlCloseReason.ConnectionLost,
            is ControlCloseReason.ChannelFailed,
            ControlCloseReason.CryptoFailure -> true
            ControlCloseReason.Revoked -> false
        }
        receiver?.sessionDidClose(keepPartial = keep)
        sender = null
    }

    fun offerFiles(files: List<Triple<FileSource, String, String>>, context: ControlHandlerContext) {
        activeContext = context
        if (negotiated?.canSend != true) return
        val snd = FileTransferSender(
            files = files,
            hasherFactory = hasherFactory,
            peerMaxFileSize = peerParams.maxFileSize
        )
        sender = snd
        val streamId = context.requestStream()
        snd.startNext(streamId, context.now)?.let { applySender(it, context) }
    }

    fun pump(context: ControlHandlerContext) {
        receiver?.let { applyReceiver(it.tick(context.now), context) }
        sender?.let { snd ->
            val unhealthy = videoHealth.isUnhealthy(context.now)
            applySender(snd.tick(context.now, unhealthy), context)
        }
    }

    private fun applyReceiver(outbound: List<FileTransferReceiver.Outbound>, context: ControlHandlerContext) {
        for (item in outbound) {
            when (item) {
                is FileTransferReceiver.Outbound.Accept -> {
                    val body = item.accept.encode() ?: continue
                    context.send(
                        ControlMessage(
                            0,
                            ControlCapabilityId.FILE_TRANSFER,
                            FileTransferMessageType.accept,
                            item.streamId,
                            body
                        )
                    )
                }
                is FileTransferReceiver.Outbound.Decline ->
                    context.send(
                        ControlMessage(
                            ControlFlags.END_STREAM,
                            ControlCapabilityId.FILE_TRANSFER,
                            FileTransferMessageType.decline,
                            item.streamId,
                            item.decline.encode()
                        )
                    )
                is FileTransferReceiver.Outbound.Result ->
                    context.send(
                        ControlMessage(
                            ControlFlags.END_STREAM,
                            ControlCapabilityId.FILE_TRANSFER,
                            FileTransferMessageType.result,
                            item.streamId,
                            item.result.encode()
                        )
                    )
                is FileTransferReceiver.Outbound.GrantCredit ->
                    context.grantCredit(item.streamId, item.bytes)
                is FileTransferReceiver.Outbound.Reset ->
                    context.resetStream(item.streamId, item.code)
            }
        }
    }

    private fun applySender(outbound: List<FileTransferSender.Outbound>, context: ControlHandlerContext) {
        for (item in outbound) {
            when (item) {
                is FileTransferSender.Outbound.Offer ->
                    context.send(FileTransferCodec.offerMessage(item.streamId, item.offer))
                is FileTransferSender.Outbound.Start ->
                    context.send(
                        ControlMessage(
                            0,
                            ControlCapabilityId.FILE_TRANSFER,
                            FileTransferMessageType.start,
                            item.streamId,
                            item.start.encode()
                        )
                    )
                is FileTransferSender.Outbound.Data -> {
                    val message = FileTransferCodec.dataMessage(item.streamId, item.chunk) ?: continue
                    context.send(message)
                }
                is FileTransferSender.Outbound.Finish -> {
                    val body = item.finish.encode() ?: continue
                    context.send(
                        ControlMessage(
                            ControlFlags.END_STREAM,
                            ControlCapabilityId.FILE_TRANSFER,
                            FileTransferMessageType.finish,
                            item.streamId,
                            body
                        )
                    )
                }
                is FileTransferSender.Outbound.Reset ->
                    context.resetStream(item.streamId, item.code)
            }
        }
    }
}

class AlwaysHealthyVideo : VideoHealthSource {
    override fun isUnhealthy(now: Long): Boolean = false
}
