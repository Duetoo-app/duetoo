package com.dutoo.dutoo.protocol

/** Feeds one decrypted `CTRL` plaintext. */
fun ControlChannel.receive(plaintext: ByteArray, now: Long) {
    if (state == ControlChannelState.Off || isFailed) return
    when (val decoded = ControlMessage.decode(plaintext)) {
        ControlMessageDecode.Malformed -> reject(ControlErrorCode.BAD_MESSAGE, 0, 0, now = now)
        is ControlMessageDecode.UnsupportedRevision -> rejectRevision(now)
        is ControlMessageDecode.Message -> receiveMessage(decoded.message, now)
    }
}

/** The handler did not know `message.messageType` (Spec 029 section 2.8). */
fun ControlChannel.rejectUnsupportedType(message: ControlMessage) {
    val opened = message.streamId != 0L && message.streamId == lastOpenedStream
    if (opened || message.flags and ControlFlags.MUST_UNDERSTAND != 0) {
        sendError(ControlErrorCode.UNSUPPORTED_TYPE, message, message.streamId)
    }
}

private fun ControlChannel.receiveMessage(message: ControlMessage, now: Long) {
    if (!withinRate(message, now)) return
    val isCore = message.capabilityId == ControlCapabilityId.CORE
    when {
        state == ControlChannelState.AwaitPeerCaps && !(isCore && message.messageType == CoreMessageType.CAPS) ->
            reject(ControlErrorCode.BAD_MESSAGE, message, now = now)
        isCore -> receiveCore(message, now)
        else -> receiveFeature(message, now)
    }
}

private fun ControlChannel.withinRate(message: ControlMessage, now: Long): Boolean {
    val exempt = message.flags and ControlFlags.FLOW_CONTROLLED != 0 ||
        (message.capabilityId == ControlCapabilityId.CORE && message.messageType == CoreMessageType.CREDIT)
    if (exempt || bucket.take(now)) return true
    val last = lastRateErrorAt
    if (last == null || now - last >= config.rateErrorIntervalMs) {
        lastRateErrorAt = now
        sendError(ControlErrorCode.RATE_LIMITED, message, 0)
    }
    recordViolation(now)
    return false
}

// region core messages

private fun ControlChannel.receiveCore(message: ControlMessage, now: Long) {
    when (message.messageType) {
        CoreMessageType.CAPS -> receiveCaps(message, now)
        CoreMessageType.PING -> receivePing(message, now)
        CoreMessageType.PONG -> receivePong(message, now)
        CoreMessageType.ERROR -> receiveError(message, now)
        CoreMessageType.CREDIT -> receiveCredit(message, now)
        CoreMessageType.STREAM_RESET -> receiveReset(message, now)
        CoreMessageType.STREAM_CLOSE -> receiveClose(message, now)
        else -> sendError(ControlErrorCode.UNSUPPORTED_TYPE, message, 0)
    }
}

private fun ControlChannel.receivePing(message: ControlMessage, now: Long) {
    val token = ControlCoreBody.token(message.body)
    if (token == null) {
        reject(ControlErrorCode.BAD_MESSAGE, message, now = now)
    } else {
        actions.add(ControlAction.Send(ControlMessage.pong(token)))
    }
}

private fun ControlChannel.receivePong(message: ControlMessage, now: Long) {
    val token = ControlCoreBody.token(message.body)
    if (token == null) {
        reject(ControlErrorCode.BAD_MESSAGE, message, now = now)
    } else {
        actions.add(ControlAction.Pong(token))
    }
}

private fun ControlChannel.receiveError(message: ControlMessage, now: Long) {
    val body = ControlErrorBody.decode(message.body)
    if (body == null) {
        reject(ControlErrorCode.BAD_MESSAGE, message, now = now)
    } else {
        actions.add(ControlAction.PeerError(body, message.streamId))
        if (message.streamId != 0L) resetFromPeer(message.streamId, body.code, now)
    }
}

private fun ControlChannel.receiveReset(message: ControlMessage, now: Long) {
    val code = ControlCoreBody.code(message.body)
    if (code == null) {
        reject(ControlErrorCode.BAD_MESSAGE, message, now = now)
    } else {
        resetFromPeer(message.streamId, code, now)
    }
}

private fun ControlChannel.receiveClose(message: ControlMessage, now: Long) {
    val id = message.streamId
    val stream = streams[id]
    when {
        id == 0L -> Unit
        stream != null -> {
            if (stream.remoteOpen) {
                stream.remoteOpen = false
                stream.remoteClosedAt = now
                removeIfFinished(id)
            }
        }
        !isClosedId(id) -> reject(ControlErrorCode.BAD_MESSAGE, message, now = now)
    }
}

private fun ControlChannel.receiveCaps(message: ControlMessage, now: Long) {
    val peer = if (state == ControlChannelState.AwaitPeerCaps) CapsMessage.decode(message.body) else null
    if (peer == null) {
        reject(ControlErrorCode.BAD_MESSAGE, message, now = now)
        return
    }
    when (val result = CapabilityNegotiator.negotiate(localCaps, peer)) {
        is NegotiationResult.Failed -> fail(
            when (result.reason) {
                ControlNegotiationFailure.CORE_MISSING -> ControlChannelFailure.CORE_MISSING
                ControlNegotiationFailure.CORE_PARAMS -> ControlChannelFailure.CORE_PARAMS
            }
        )
        is NegotiationResult.Ok -> becomeReady(result.negotiation)
    }
}

private fun ControlChannel.becomeReady(result: ControlNegotiation) {
    negotiation = result
    peerCore = result.peerCore
    connectionSend = CreditWindow(peerCore.connectionWindow)
    connectionReceive = CreditWindow(localParams.connectionWindow)
    if (side == ControlSide.DEVICE) sendCaps()
    state = ControlChannelState.Ready
    actions.add(ControlAction.Negotiated(result))
    actions.add(ControlAction.StateChanged(ControlChannelState.Ready))
}

// endregion

// region stream-level core messages

private fun ControlChannel.receiveCredit(message: ControlMessage, now: Long) {
    val bytes = ControlCoreBody.credit(message.body)
    val id = message.streamId
    val stream = streams[id]
    when {
        bytes == null -> reject(ControlErrorCode.BAD_MESSAGE, message, now = now)
        id == 0L -> {
            if (!connectionSend.grow(bytes)) reject(ControlErrorCode.FLOW_CONTROL_VIOLATION, message, now = now)
        }
        stream != null -> {
            if (!stream.sendWindow.grow(bytes)) {
                reject(ControlErrorCode.FLOW_CONTROL_VIOLATION, message, id, now)
            }
        }
        !isClosedId(id) -> reject(ControlErrorCode.FLOW_CONTROL_VIOLATION, message, now = now)
    }
}

internal fun ControlChannel.resetFromPeer(id: Long, code: Int, now: Long) {
    val stream = streams[id]
    when {
        stream != null -> removeStream(id, stream, code, ControlStreamOrigin.REMOTE)
        !isClosedId(id) -> reject(
            ControlErrorCode.BAD_MESSAGE,
            ControlCapabilityId.CORE,
            CoreMessageType.STREAM_RESET,
            now = now
        )
    }
}

// endregion

// region feature messages

private fun ControlChannel.receiveFeature(message: ControlMessage, now: Long) {
    val capability = negotiation?.capabilities?.get(message.capabilityId)?.takeIf { it.isUsable }
    when {
        capability == null -> rejectUnsupportedCapability(message)
        !hasValidShape(message, now) -> Unit
        message.streamId == 0L -> deliverOrDeny(message, capability, now)
        else -> receiveOnStream(message, capability, now)
    }
}

private fun ControlChannel.hasValidShape(message: ControlMessage, now: Long): Boolean {
    val flow = message.flags and ControlFlags.FLOW_CONTROLLED != 0
    return when {
        flow && message.streamId == 0L -> {
            reject(ControlErrorCode.BAD_MESSAGE, message, now = now)
            false
        }
        !flow && message.body.size > config.maxNonFlowBody -> {
            reject(ControlErrorCode.TOO_LARGE, message, message.streamId, now)
            false
        }
        else -> true
    }
}

private fun ControlChannel.rejectUnsupportedCapability(message: ControlMessage) {
    val opens = message.streamId != 0L && isNewPeerStream(message.streamId)
    if (opens || message.flags and ControlFlags.MUST_UNDERSTAND != 0) {
        sendError(ControlErrorCode.UNSUPPORTED_CAPABILITY, message, message.streamId)
    }
}

/** Role and policy gate for a message that originates traffic. */
private fun ControlChannel.deliverOrDeny(message: ControlMessage, capability: NegotiatedCapability, now: Long) {
    if (capability.canReceive && policyAllows(message.capabilityId, ControlPolicyDirection.INBOUND)) {
        actions.add(ControlAction.Deliver(message))
    } else {
        deny(message, now)
    }
}

internal fun ControlChannel.deny(message: ControlMessage, now: Long) {
    sendError(ControlErrorCode.NOT_PERMITTED, message, message.streamId)
    val window = now - config.deniedWindowMs
    val recent = (denials[message.capabilityId] ?: emptyList()).filter { it > window } + now
    denials[message.capabilityId] = recent
    if (recent.size > config.deniedLimit) recordViolation(now)
}

// endregion

// region violations

internal fun ControlChannel.reject(code: Int, ref: ControlMessage, streamId: Long = 0, now: Long) =
    reject(code, ref.capabilityId, ref.messageType, streamId, now)

internal fun ControlChannel.reject(code: Int, refCapability: Int, refType: Int, streamId: Long = 0, now: Long) {
    sendError(code, refCapability, refType, streamId)
    recordViolation(now)
}

private fun ControlChannel.rejectRevision(now: Long) {
    if (!sentRevisionError) {
        sentRevisionError = true
        sendError(ControlErrorCode.UNSUPPORTED_REVISION, 0, 0, 0)
    }
    recordViolation(now)
}

internal fun ControlChannel.recordViolation(now: Long) {
    pruneViolations(now)
    violations.add(now)
    if (violations.size < config.violationLimit) return
    sendError(ControlErrorCode.RESOURCE_UNAVAILABLE, ControlCapabilityId.CORE, CoreMessageType.ERROR, 0)
    for (id in streams.keys.sorted()) {
        streams[id]?.let { removeStream(id, it, ControlErrorCode.RESOURCE_UNAVAILABLE, ControlStreamOrigin.LOCAL) }
    }
    fail(ControlChannelFailure.VIOLATIONS)
}

internal fun ControlChannel.pruneViolations(now: Long) {
    val cutoff = now - config.violationWindowMs
    violations.removeAll { it <= cutoff }
}

// endregion
