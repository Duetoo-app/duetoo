package com.dutoo.dutoo.protocol

class RecordingControlContext(
    override val deviceId: ByteArray = byteArrayOf(1, 2, 3, 4),
    override var permission: Int = DevicePermission.CONTROL,
    override var channelState: ControlChannelState = ControlChannelState.Ready,
    override var now: Long = 1_000L,
    override var linkHealth: ControlLinkHealth = ControlLinkHealth.IDLE
) : ControlHandlerContext {
    val sent = mutableListOf<ControlMessage>()
    val closedStreams = mutableListOf<Long>()
    val resetStreams = mutableListOf<Pair<Long, Int>>()
    val consumedRecords = mutableListOf<Pair<Long, Long>>()
    val grantedCredits = mutableListOf<Pair<Long, Long>>()
    var nextStreamId = 2L
    var sendResult: ControlSendResult = ControlSendResult.Queued

    override fun send(message: ControlMessage): ControlSendResult {
        sent.add(message)
        return sendResult
    }

    override fun requestStream(): Long = nextStreamId.also { nextStreamId += 2L }

    override fun closeStream(streamId: Long) {
        closedStreams.add(streamId)
    }

    override fun resetStream(streamId: Long, code: Int) {
        resetStreams.add(streamId to code)
    }

    override fun consumed(streamId: Long, bytes: Long) {
        consumedRecords.add(streamId to bytes)
    }

    override fun grantCredit(streamId: Long, bytes: Long) {
        grantedCredits.add(streamId to bytes)
    }
}
