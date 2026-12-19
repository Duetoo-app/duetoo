package com.dutoo.dutoo.protocol

import org.json.JSONArray
import org.json.JSONObject

/** Loads `protocol/fixtures/control-v1.json` (Spec 029). */
object ControlVectors {
    val root: JSONObject by lazy { ReadyClientFixture.loadJson("control-v1.json") }

    fun rows(key: String): List<JSONObject> = root.getJSONArray(key).objects()

    fun schedule(): TrafficKeySchedule {
        val keys = root.getJSONObject("keys")
        return TrafficKeySchedule(
            hex(keys.getString("keyHostToDevice")),
            hex(keys.getString("keyDeviceToHost")),
            hex(keys.getString("nonceSaltHostToDevice")),
            hex(keys.getString("nonceSaltDeviceToHost"))
        )
    }

    fun hex(s: String): ByteArray = ReadyClientFixture.hex(s)
}

fun JSONArray.objects(): List<JSONObject> = (0 until length()).map { getJSONObject(it) }

fun JSONObject.hex(key: String): ByteArray = ControlVectors.hex(getString(key))
