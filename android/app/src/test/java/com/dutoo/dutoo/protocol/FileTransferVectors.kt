package com.dutoo.dutoo.protocol

import org.json.JSONArray
import org.json.JSONObject

/** Loads `protocol/fixtures/file-transfer-v1.json` (Spec 021). */
object FileTransferVectors {
    val root: JSONObject by lazy { ReadyClientFixture.loadJson("file-transfer-v1.json") }

    val messages: JSONObject get() = root.getJSONObject("messages")
    val sanitizer: List<JSONObject> get() = root.getJSONArray("sanitizer").objects()
    val risk: List<JSONObject> get() = root.getJSONArray("risk").objects()
    val params: JSONObject get() = root.getJSONObject("params")
    val limits: JSONObject get() = root.getJSONObject("limits")
    val transfer: JSONObject get() = root.getJSONObject("transfer")
    val codes: JSONObject get() = root.getJSONObject("codes")
}

fun JSONObject.ftInt(key: String): Int = getInt(key)
fun JSONObject.ftStr(key: String): String = getString(key)
fun JSONObject.ftBool(key: String): Boolean = getBoolean(key)
fun JSONObject.ftHex(key: String): ByteArray = ReadyClientFixture.hex(getString(key))