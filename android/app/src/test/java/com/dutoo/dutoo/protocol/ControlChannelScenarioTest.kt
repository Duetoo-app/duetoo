package com.dutoo.dutoo.protocol

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Interprets `protocol/fixtures/control-scenarios-v1.json`, the same file the Swift port runs. */
class ControlChannelScenarioTest {
    @Test
    fun everyScenarioProducesTheExactActions() {
        val scenarios = ReadyClientFixture.loadJson("control-scenarios-v1.json")
            .getJSONArray("scenarios").objects()
        assertTrue(scenarios.size > 30)
        scenarios.forEach { ScenarioRun(it).run() }
    }
}

private class ScenarioRun(scenario: JSONObject) {
    private val name = scenario.getString("name")
    private val steps = scenario.getJSONArray("steps").objects()
    private var denied = emptySet<Int>()
    private val channel: ControlChannel

    init {
        val isHost = scenario.getString("side") == "host"
        val castRole = if (isHost) CapabilityRoles.RECEIVE else CapabilityRoles.SEND
        val local = CapsMessage(
            listOf(
                CapabilityEntry.core(),
                CapabilityEntry(0x10, 1, CapabilityRoles.ALL),
                CapabilityEntry(0x11, 1, CapabilityRoles.ALL),
                CapabilityEntry(0x30, 1, castRole)
            )
        )
        channel = ControlChannel(if (isHost) ControlSide.HOST else ControlSide.DEVICE, local)
        channel.policyAllows = { capability, _ -> capability !in denied }
    }

    fun run() {
        steps.forEachIndexed { index, step ->
            repeat(if (step.has("repeat")) step.getInt("repeat") else 1) {
                perform(step, "$name#$index")
            }
        }
    }

    private fun perform(step: JSONObject, label: String) {
        val now = step.getLong("at")
        val lines = ArrayList<String>()
        when (step.getString("op")) {
            "start" -> channel.start(now)
            "recv" -> channel.receive(message(step).encode(), now)
            "recvRaw" -> channel.receive(step.hex("hex"), now)
            "send" -> lines.add(render(channel.send(message(step), now)))
            "tick" -> channel.tick(now)
            "ping" -> channel.sendPing(step.getLong("token"))
            "policy" -> denied = step.getJSONArray("deny").ints().toSet()
            else -> lines.addAll(performStreamOp(step, label))
        }
        lines += channel.drain().map(::render)
        val expected = if (step.has("expect")) step.getJSONArray("expect").strings() else emptyList()
        assertEquals(label, expected, lines)
        if (step.has("violations")) {
            assertEquals(label, step.getInt("violations"), channel.violationCount(now))
        }
    }

    private fun performStreamOp(step: JSONObject, label: String): List<String> {
        val stream = if (step.has("stream")) step.getLong("stream") else 0L
        return when (step.getString("op")) {
            "alloc" -> listOf("id ${channel.allocateStreamId()}")
            "consumed" -> unit { channel.consumed(stream, step.getLong("bytes")) }
            "grant" -> unit { channel.grantCredit(stream, step.getLong("bytes")) }
            "closeStream" -> unit { channel.closeStream(stream) }
            "reset" -> unit { channel.resetStream(stream, step.getInt("code")) }
            "resetCapability" -> unit { channel.resetStreams(step.getInt("cap"), step.getInt("code")) }
            "streamClass" -> listOf(
                when (channel.streamIsRealtime(stream)) {
                    true -> "realtime"
                    false -> "normal"
                    null -> "none"
                }
            )
            else -> error("unknown op in $label")
        }
    }

    private fun unit(block: () -> Unit): List<String> {
        block()
        return emptyList()
    }

    private fun message(step: JSONObject): ControlMessage {
        val json = step.getJSONObject("msg")
        val body = if (json.has("len")) ByteArray(json.getInt("len")) else json.hex("hex")
        return ControlMessage(
            json.getInt("flags"),
            json.getInt("cap"),
            json.getInt("type"),
            json.getLong("stream"),
            body
        )
    }

    private fun hex4(value: Int) = "0x" + "%04x".format(value)

    private fun render(result: ControlSendResult): String = when (result) {
        ControlSendResult.Queued -> "queued"
        is ControlSendResult.Unavailable -> "unavailable:${result.reason.label}"
    }

    private fun render(action: ControlAction): String = when (action) {
        is ControlAction.Send -> "send " + describeOutbound(action.message)
        is ControlAction.Deliver -> describeMessage("deliver", action.message)
        is ControlAction.Pong -> "pong ${action.token}"
        is ControlAction.PeerError ->
            "peerError ${hex4(action.body.code)} s=${action.streamId} " +
                "cap=${action.body.refCapability} type=${action.body.refType}"
        is ControlAction.StreamReset ->
            "reset s=${action.streamId} ${hex4(action.code)} " +
                (if (action.origin == ControlStreamOrigin.LOCAL) "local" else "remote")
        is ControlAction.Negotiated ->
            "negotiated " + action.negotiation.capabilities.keys.sorted().joinToString(",")
        is ControlAction.StateChanged -> "state ${describe(action.state)}"
    }

    private fun describe(state: ControlChannelState): String = when (state) {
        ControlChannelState.Off -> "off"
        ControlChannelState.AwaitPeerCaps -> "awaitPeerCaps"
        ControlChannelState.Ready -> "ready"
        is ControlChannelState.Failed -> "failed(${state.failure.label})"
    }

    private fun describeMessage(prefix: String, m: ControlMessage) =
        "$prefix cap=${m.capabilityId} type=${m.messageType} s=${m.streamId} " +
            "f=${m.flags} len=${m.body.size}"

    private fun describeOutbound(m: ControlMessage): String {
        if (m.capabilityId != ControlCapabilityId.CORE) return describeMessage("msg", m)
        return when (m.messageType) {
            CoreMessageType.CAPS -> "caps"
            CoreMessageType.PING -> "ping ${ControlCoreBody.token(m.body) ?: 0}"
            CoreMessageType.PONG -> "pong ${ControlCoreBody.token(m.body) ?: 0}"
            CoreMessageType.ERROR -> {
                val body = ControlErrorBody.decode(m.body)
                "error ${hex4(body?.code ?: 0)} s=${m.streamId} " +
                    "ref=${body?.refCapability ?: 0}/${body?.refType ?: 0}"
            }
            CoreMessageType.CREDIT -> "credit s=${m.streamId} ${ControlCoreBody.credit(m.body) ?: 0}"
            CoreMessageType.STREAM_RESET ->
                "reset s=${m.streamId} ${hex4(ControlCoreBody.code(m.body) ?: 0)}"
            else -> "close s=${m.streamId}"
        }
    }
}

private fun JSONArray.ints(): List<Int> = (0 until length()).map { getInt(it) }

private fun JSONArray.strings(): List<String> = (0 until length()).map { getString(it) }
