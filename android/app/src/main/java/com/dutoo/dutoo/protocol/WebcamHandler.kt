@file:Suppress("ReturnCount")

package com.dutoo.dutoo.protocol

/** Callbacks implemented by the Android camera capture adapter (Spec 027). */
interface WebcamDeviceDelegate {
    fun onCameraRequested(hostId: ByteArray, request: WebcamRequest)
    fun onConfigChanged(config: WebcamConfig)
    fun onRemoteStop(reason: WebcamStopReason)
    fun onSessionClosed()
}

/** Android `ControlCapabilityHandler` for `0x0033 WEBCAM_MIC` (Spec 027). */
class WebcamHandler(
    private val delegate: WebcamDeviceDelegate
) : ControlCapabilityHandler {
    override val descriptor = CapabilityDescriptor(
        id = ControlCapabilityId.WEBCAM_MIC,
        maxRevision = 1,
        roles = CapabilityRoles.ALL,
        // TLV 0x01 codecs = AVC|HEVC (0x03), TLV 0x02 cameras = Rear|Front (0x03).
        params = byteArrayOf(0x01, 0x01, 0x03, 0x02, 0x01, 0x03),
        priority = ControlPriority.REALTIME
    )

    private var context: ControlHandlerContext? = null
    private var mediaStreamId: Long? = null
    var negotiated: NegotiatedCapability? = null
        private set

    override fun sessionDidNegotiate(capability: NegotiatedCapability, context: ControlHandlerContext) {
        this.negotiated = capability
        this.context = context
    }

    override fun handle(message: ControlMessage, context: ControlHandlerContext): ControlHandleOutcome {
        if (message.capabilityId != ControlCapabilityId.WEBCAM_MIC) {
            return ControlHandleOutcome.UNSUPPORTED_TYPE
        }
        this.context = context
        return when (message.messageType) {
            WebcamMessageType.CAM_REQUEST -> {
                WebcamRequest.decode(message.body)?.let { delegate.onCameraRequested(context.deviceId, it) }
                ControlHandleOutcome.HANDLED
            }
            WebcamMessageType.CAM_CONFIG -> {
                WebcamConfig.decode(message.body)?.let(delegate::onConfigChanged)
                ControlHandleOutcome.HANDLED
            }
            WebcamMessageType.CAM_STOP -> {
                closeMediaStream()
                WebcamStop.decode(message.body)?.let { delegate.onRemoteStop(it.reason) }
                ControlHandleOutcome.HANDLED
            }
            else -> ControlHandleOutcome.UNSUPPORTED_TYPE
        }
    }

    override fun streamDidReset(streamId: Long, code: Int, origin: ControlStreamOrigin) = Unit

    override fun stateDidChange(change: ControlStateChange, context: ControlHandlerContext) {
        this.context = context
    }

    override fun sessionDidClose(reason: ControlCloseReason) {
        mediaStreamId = null
        negotiated = null
        context = null
        delegate.onSessionClosed()
    }

    fun sendAccept(accept: WebcamAccept): Boolean = send(WebcamMessageType.CAM_ACCEPT, accept.encode())

    fun sendDecline(reason: WebcamDeclineReason): Boolean =
        send(WebcamMessageType.CAM_DECLINE, WebcamDecline(reason).encode())

    fun sendVideoFrame(frame: WebcamVideoFrame): Boolean =
        sendOnMediaStream(WebcamMessageType.CAM_VIDEO_FRAME, frame.encode())

    fun sendAudioFrame(frame: WebcamAudioFrame): Boolean =
        sendOnMediaStream(WebcamMessageType.CAM_AUDIO_FRAME, frame.encode())

    fun sendStop(reason: WebcamStopReason): Boolean {
        closeMediaStream()
        return send(WebcamMessageType.CAM_STOP, WebcamStop(reason).encode())
    }

    private fun closeMediaStream() {
        val ctx = context ?: return
        val sid = mediaStreamId ?: return
        mediaStreamId = null
        FileTransferControl.withControlGuard {
            ctx.closeStream(sid)
        }
        FileTransferControl.flushPending()
    }

    private fun sendOnMediaStream(messageType: Int, body: ByteArray): Boolean {
        val ctx = context ?: return false
        var queued = false
        FileTransferControl.withControlGuard {
            val sid = mediaStreamId ?: ctx.requestStream().also { mediaStreamId = it }
            queued = ctx.send(
                ControlMessage(
                    flags = ControlFlags.FLOW_CONTROLLED or ControlFlags.REALTIME,
                    capabilityId = ControlCapabilityId.WEBCAM_MIC,
                    messageType = messageType,
                    streamId = sid,
                    body = body
                )
            ) == ControlSendResult.Queued
        }
        if (queued) FileTransferControl.flushPending()
        return queued
    }

    private fun send(messageType: Int, body: ByteArray): Boolean {
        val ctx = context ?: return false
        var queued = false
        FileTransferControl.withControlGuard {
            queued = ctx.send(
                ControlMessage(
                    flags = 0,
                    capabilityId = ControlCapabilityId.WEBCAM_MIC,
                    messageType = messageType,
                    streamId = 0L,
                    body = body
                )
            ) == ControlSendResult.Queued
        }
        if (queued) FileTransferControl.flushPending()
        return queued
    }

    companion object {
        private val POLICY = object : ControlFeaturePolicy {
            override fun allows(
                direction: ControlPolicyDirection,
                deviceId: ByteArray,
                permission: Int
            ): Boolean = true
        }

        fun registerPolicy(registry: ControlPolicyRegistry) {
            registry.register(ControlCapabilityId.WEBCAM_MIC, POLICY)
        }
    }
}
