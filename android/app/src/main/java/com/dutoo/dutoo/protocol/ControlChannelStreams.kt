package com.dutoo.dutoo.protocol

// region stream table

internal val ControlChannel.openPeerStreams: Int
    get() = streams.values.count { !it.openedLocally && it.slotHeld }

internal val ControlChannel.openLocalStreams: Int
    get() = streams.values.count { it.openedLocally && it.slotHeld }

private fun ControlChannel.isPeerParity(id: Long): Boolean =
    if (side == ControlSide.HOST) ControlStreamId.isDeviceInitiated(id) else ControlStreamId.isHostInitiated(id)

internal fun ControlChannel.isNewPeerStream(id: Long): Boolean = isPeerParity(id) && id > highestPeerId

/** An id that is not in the table but was already used is a closed stream. */
internal fun ControlChannel.isClosedId(id: Long): Boolean =
    if (isPeerParity(id)) id <= highestPeerId else id <= highestLocalSent

internal fun ControlChannel.removeIfFinished(id: Long) {
    val stream = streams[id]
    if (stream != null && !stream.slotHeld && stream.unread == 0L) streams.remove(id)
}

internal fun ControlChannel.removeStream(id: Long, stream: ControlStream, code: Int, origin: ControlStreamOrigin) {
    streams.remove(id)
    actions.add(ControlAction.StreamReset(id, stream.capabilityId, code, origin))
    if (stream.unread > 0) {
        connectionReceive.grow(minOf(stream.unread, connectionReceive.headroom))
        actions.add(ControlAction.Send(ControlMessage.credit(0, stream.unread)))
    }
}

internal fun ControlChannel.sendError(code: Int, ref: ControlMessage, streamId: Long) =
    sendError(code, ref.capabilityId, ref.messageType, streamId)

/** Sends `ERROR`; with a stream id it also resets that stream locally. */
internal fun ControlChannel.sendError(code: Int, refCapability: Int, refType: Int, streamId: Long) {
    actions.add(ControlAction.Send(ControlMessage.error(code, refCapability, refType, streamId, "")))
    if (streamId == 0L) return
    val stream = streams[streamId]
    if (stream != null) {
        removeStream(streamId, stream, code, ControlStreamOrigin.LOCAL)
    } else if (isNewPeerStream(streamId)) {
        highestPeerId = streamId
    }
}

// endregion

// region inbound stream traffic

internal fun ControlChannel.receiveOnStream(message: ControlMessage, capability: NegotiatedCapability, now: Long) {
    val id = message.streamId
    val stream = streams[id]
    when {
        stream != null -> receiveOnOpenStream(message, stream, now)
        isNewPeerStream(id) -> openPeerStream(message, capability, now)
        isClosedId(id) -> dropLate(message)
        else -> reject(ControlErrorCode.BAD_MESSAGE, message, now = now)
    }
}

private fun ControlChannel.receiveOnOpenStream(message: ControlMessage, stream: ControlStream, now: Long) {
    val id = message.streamId
    when {
        stream.capabilityId != message.capabilityId -> reject(ControlErrorCode.BAD_MESSAGE, message, id, now)
        !stream.remoteOpen -> reject(ControlErrorCode.STREAM_CLOSED, message, id, now)
        !policyAllows(message.capabilityId, ControlPolicyDirection.INBOUND) -> deny(message, now)
        else -> accept(message, now)
    }
}

private fun ControlChannel.openPeerStream(message: ControlMessage, capability: NegotiatedCapability, now: Long) {
    val id = message.streamId
    val window = CreditWindow(localParams.streamWindow)
    when {
        !capability.canReceive || !policyAllows(message.capabilityId, ControlPolicyDirection.INBOUND) ->
            deny(message, now)
        openPeerStreams >= localParams.maxOpenStreams ->
            reject(ControlErrorCode.STREAM_LIMIT, message, id, now)
        !fitsReceiveWindows(message, window) ->
            reject(ControlErrorCode.FLOW_CONTROL_VIOLATION, message, id, now)
        else -> {
            highestPeerId = id
            lastOpenedStream = id
            streams[id] = ControlStream(
                message.capabilityId,
                message.flags and ControlFlags.REALTIME != 0,
                CreditWindow(peerCore.streamWindow),
                window,
                openedLocally = false
            )
            accept(message, now)
        }
    }
}

private fun ControlChannel.fitsReceiveWindows(message: ControlMessage, stream: CreditWindow): Boolean {
    if (message.flags and ControlFlags.FLOW_CONTROLLED == 0) return true
    val size = message.body.size.toLong()
    return size <= stream.available && size <= connectionReceive.available
}

private fun ControlChannel.accept(message: ControlMessage, now: Long) {
    val id = message.streamId
    val stream = streams[id] ?: return
    if (!fitsReceiveWindows(message, stream.receiveWindow)) {
        reject(ControlErrorCode.FLOW_CONTROL_VIOLATION, message, id, now)
        return
    }
    if (message.flags and ControlFlags.FLOW_CONTROLLED != 0) {
        val size = message.body.size.toLong()
        stream.receiveWindow.consume(size)
        connectionReceive.consume(size)
        stream.unread += size
    }
    if (message.flags and ControlFlags.END_STREAM != 0) {
        stream.remoteOpen = false
        stream.remoteClosedAt = now
    }
    actions.add(ControlAction.Deliver(message))
    removeIfFinished(id)
}

private fun ControlChannel.dropLate(message: ControlMessage) {
    if (message.flags and ControlFlags.FLOW_CONTROLLED != 0 && message.body.isNotEmpty()) {
        actions.add(ControlAction.Send(ControlMessage.credit(0, message.body.size.toLong())))
    }
}

// endregion

// region outbound

/** Queues a feature message. Never blocks, never seals (sealing is at dequeue). */
@Suppress("UNUSED_PARAMETER", "UnusedParameter")
fun ControlChannel.send(message: ControlMessage, now: Long): ControlSendResult {
    val reason = sendRefusal(message)
    if (reason != null) return ControlSendResult.Unavailable(reason)
    actions.add(ControlAction.Send(message))
    return ControlSendResult.Queued
}

private fun ControlChannel.sendRefusal(message: ControlMessage): ControlUnavailable? {
    val capability = negotiation?.capabilities?.get(message.capabilityId)
    return when {
        state == ControlChannelState.Off || state == ControlChannelState.AwaitPeerCaps ->
            ControlUnavailable.NOT_READY
        isFailed -> ControlUnavailable.FAILED
        capability == null || !capability.isUsable -> ControlUnavailable.NOT_NEGOTIATED
        !policyAllows(message.capabilityId, ControlPolicyDirection.OUTBOUND) -> ControlUnavailable.NOT_PERMITTED
        !hasSendableShape(message) -> ControlUnavailable.INVALID
        message.streamId == 0L -> if (capability.canSend) null else ControlUnavailable.NOT_PERMITTED
        else -> sendOnStream(message, capability)
    }
}

private fun ControlChannel.hasSendableShape(message: ControlMessage): Boolean {
    val flow = message.flags and ControlFlags.FLOW_CONTROLLED != 0
    return when {
        message.body.size > ControlMessage.MAX_BODY -> false
        flow -> message.streamId != 0L
        else -> message.body.size <= config.maxNonFlowBody
    }
}

private fun ControlChannel.sendOnStream(
    message: ControlMessage,
    capability: NegotiatedCapability
): ControlUnavailable? {
    val id = message.streamId
    val existing = streams[id]
    val stream = existing ?: createLocalStream(message, capability)
    val refusal = when {
        existing != null && (existing.capabilityId != message.capabilityId || !existing.localOpen) ->
            ControlUnavailable.INVALID
        stream == null -> localStreamRefusal(message, capability)
        !spendSendCredit(message, stream) -> ControlUnavailable.NO_CREDIT
        else -> null
    }
    if (refusal == null && stream != null) {
        highestLocalSent = maxOf(highestLocalSent, id)
        if (message.flags and ControlFlags.END_STREAM != 0) stream.localOpen = false
        streams[id] = stream
        removeIfFinished(id)
    }
    return refusal
}

private fun ControlChannel.localStreamRefusal(message: ControlMessage, capability: NegotiatedCapability) =
    when {
        !isOwnParity(message.streamId) || message.streamId <= highestLocalSent -> ControlUnavailable.INVALID
        !capability.canSend -> ControlUnavailable.NOT_PERMITTED
        else -> ControlUnavailable.STREAM_LIMIT
    }

private fun ControlChannel.isOwnParity(id: Long): Boolean =
    if (side == ControlSide.HOST) ControlStreamId.isHostInitiated(id) else ControlStreamId.isDeviceInitiated(id)

private fun ControlChannel.createLocalStream(
    message: ControlMessage,
    capability: NegotiatedCapability
): ControlStream? {
    val allowed = isOwnParity(message.streamId) &&
        message.streamId > highestLocalSent &&
        capability.canSend &&
        openLocalStreams < peerCore.maxOpenStreams
    return if (allowed) {
        ControlStream(
            message.capabilityId,
            message.flags and ControlFlags.REALTIME != 0,
            CreditWindow(peerCore.streamWindow),
            CreditWindow(localParams.streamWindow),
            openedLocally = true
        )
    } else {
        null
    }
}

private fun ControlChannel.spendSendCredit(message: ControlMessage, stream: ControlStream): Boolean {
    if (message.flags and ControlFlags.FLOW_CONTROLLED == 0) return true
    val size = message.body.size.toLong()
    val fits = size <= stream.sendWindow.available && size <= connectionSend.available
    if (fits) {
        stream.sendWindow.consume(size)
        connectionSend.consume(size)
    }
    return fits
}

// endregion

// region stream control

/** Half-closes the local direction with `STREAM_CLOSE`. */
fun ControlChannel.closeStream(id: Long) {
    val stream = streams[id]
    if (state != ControlChannelState.Ready || stream == null || !stream.localOpen) return
    stream.localOpen = false
    actions.add(ControlAction.Send(ControlMessage.streamClose(id)))
    removeIfFinished(id)
}

/** Aborts a stream in both directions. */
fun ControlChannel.resetStream(id: Long, code: Int) {
    val stream = streams[id] ?: return
    actions.add(ControlAction.Send(ControlMessage.streamReset(id, code)))
    removeStream(id, stream, code, ControlStreamOrigin.LOCAL)
}

/** Resets every open stream of one capability, lowest id first. */
fun ControlChannel.resetStreams(capabilityId: Int, code: Int) {
    streams.filter { it.value.capabilityId == capabilityId }.keys.sorted().forEach { resetStream(it, code) }
}

/** Resets every open stream, lowest id first. */
fun ControlChannel.resetAllStreams(code: Int) {
    streams.keys.sorted().forEach { resetStream(it, code) }
}

// endregion

// region credit

/** The application consumed [bytes] of received data: return the credit. */
fun ControlChannel.consumed(streamId: Long, bytes: Long) {
    val stream = streams[streamId] ?: return
    val amount = minOf(bytes, stream.unread, stream.receiveWindow.headroom, connectionReceive.headroom)
    if (amount <= 0) return
    stream.unread -= amount
    stream.receiveWindow.grow(amount)
    connectionReceive.grow(amount)
    actions.add(ControlAction.Send(ControlMessage.credit(streamId, amount)))
    actions.add(ControlAction.Send(ControlMessage.credit(0, amount)))
    removeIfFinished(streamId)
}

/** Grows a receive window (stream 0 is the connection), capped at 2^31 - 1. */
fun ControlChannel.grantCredit(streamId: Long, bytes: Long) {
    val window = if (streamId == 0L) connectionReceive else streams[streamId]?.receiveWindow
    val amount = if (window == null) 0L else minOf(bytes, window.headroom)
    if (window != null && amount > 0) {
        window.grow(amount)
        actions.add(ControlAction.Send(ControlMessage.credit(streamId, amount)))
    }
}

// endregion
