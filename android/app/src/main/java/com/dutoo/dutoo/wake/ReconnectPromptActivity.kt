@file:Suppress("MagicNumber", "LongMethod", "CyclomaticComplexMethod")

package com.dutoo.dutoo.wake

import android.app.Activity
import android.app.NotificationManager
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.Gravity
import android.view.ViewGroup
import android.widget.Button
import android.widget.CheckBox
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import com.dutoo.dutoo.DisplayActivity
import com.dutoo.dutoo.protocol.PrefsHostPinStore
import com.dutoo.dutoo.protocol.WakeProtocol

/**
 * Spec 060 — Translucent O+ Connect-style Bottom Sheet for approving, declining,
 * or forgetting a Desktop-initiated reconnect request.
 */
class ReconnectPromptActivity : Activity() {

    private var decided = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val requestId = intent.getStringExtra(EXTRA_REQUEST_ID).orEmpty()
        val hostFp = intent.getStringExtra(EXTRA_HOST_FP).orEmpty()
        val hostIdHex = intent.getStringExtra(EXTRA_HOST_ID_HEX).orEmpty()
        val hostName = intent.getStringExtra(EXTRA_HOST_NAME) ?: "Desktop"
        val hostOs = intent.getStringExtra(EXTRA_HOST_OS) ?: "macos"
        val hostIp = intent.getStringExtra(EXTRA_HOST_IP).orEmpty()
        val replyIp = intent.getStringExtra(EXTRA_REPLY_IP).orEmpty()
        val hostPort = intent.getIntExtra(EXTRA_HOST_PORT, 7100)
        val replyPort = intent.getIntExtra(EXTRA_REPLY_PORT, 0)
        val mode = intent.getStringExtra(EXTRA_REQUESTED_MODE) ?: "companion"

        val density = resources.displayMetrics.density
        fun dp(v: Int): Int = (v * density).toInt()

        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.parseColor("#88000000"))
            setOnClickListener {
                sendDeclineAndFinish(requestId, replyIp, replyPort)
            }
        }

        val sheetBg = GradientDrawable().apply {
            setColor(Color.parseColor("#17191E"))
            cornerRadii = floatArrayOf(
                dp(24).toFloat(), dp(24).toFloat(),
                dp(24).toFloat(), dp(24).toFloat(),
                0f, 0f, 0f, 0f
            )
            setStroke(dp(1), Color.parseColor("#2B2E36"))
        }

        val sheet = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = sheetBg
            setPadding(dp(24), dp(20), dp(24), dp(28))
            isClickable = true
        }

        val osLabel = when (hostOs.lowercase()) {
            "windows" -> "Windows"
            "linux" -> "Linux"
            else -> "Mac"
        }

        val badge = TextView(this).apply {
            text = "DUETOO · $osLabel"
            textSize = 11f
            setTextColor(Color.parseColor("#E7A15A"))
            letterSpacing = 0.08f
        }

        val title = TextView(this).apply {
            text = "$hostName wants to reconnect"
            textSize = 20f
            setTextColor(Color.parseColor("#F4F1EA"))
            setPadding(0, dp(8), 0, dp(6))
        }

        val subtitle = TextView(this).apply {
            text = "Allow this computer to reconnect your display, shared keyboard/mouse, and clipboard."
            textSize = 13.5f
            setTextColor(Color.parseColor("#A8A59C"))
            setPadding(0, 0, 0, dp(16))
        }

        val alwaysAllowCheck = CheckBox(this).apply {
            text = "Always allow $hostName"
            setTextColor(Color.parseColor("#D8D4CA"))
            textSize = 13f
            setPadding(dp(6), 0, 0, dp(18))
        }

        val allowBg = GradientDrawable().apply {
            setColor(Color.parseColor("#E7A15A"))
            cornerRadius = dp(999).toFloat()
        }
        val allowBtn = Button(this).apply {
            text = "Allow"
            isAllCaps = false
            setTextColor(Color.parseColor("#1A1208"))
            background = allowBg
            setOnClickListener {
                decided = true
                dismissNotification()
                if (alwaysAllowCheck.isChecked && hostFp.isNotEmpty()) {
                    WakePreferences(this@ReconnectPromptActivity).setAutoApprove(hostFp, true)
                }
                if (requestId.isNotEmpty()) {
                    CompanionWakeService.sendUdpReply(
                        replyIp,
                        replyPort,
                        WakeProtocol.encodeDecision(requestId, "allow")
                    )
                }
                val endpoint = "${hostIp.ifBlank { replyIp }}:$hostPort"
                val connectIntent = Intent(this@ReconnectPromptActivity, DisplayActivity::class.java).apply {
                    addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
                    )
                    putExtra(DisplayActivity.EXTRA_HOST, endpoint)
                    putExtra(
                        DisplayActivity.EXTRA_AUTH_INTENT,
                        com.dutoo.dutoo.protocol.AuthIntent.Manual.name
                    )
                    putExtra(DisplayActivity.EXTRA_RETURN_TO_BACKGROUND, mode == "companion")
                }
                startActivity(connectIntent)
                finish()
            }
        }

        val secondaryRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, dp(10), 0, 0)
        }

        val ghostBg = GradientDrawable().apply {
            setColor(Color.parseColor("#22252C"))
            cornerRadius = dp(999).toFloat()
        }
        val disallowBtn = Button(this).apply {
            text = "Disallow"
            isAllCaps = false
            setTextColor(Color.parseColor("#F4F1EA"))
            background = ghostBg
            setOnClickListener {
                sendDeclineAndFinish(requestId, replyIp, replyPort)
            }
        }

        val forgetBg = GradientDrawable().apply {
            setColor(Color.parseColor("#2C1B1E"))
            cornerRadius = dp(999).toFloat()
        }
        val forgetBtn = Button(this).apply {
            text = "Forget"
            isAllCaps = false
            setTextColor(Color.parseColor("#F87171"))
            background = forgetBg
            setOnClickListener {
                decided = true
                dismissNotification()
                decodeHex(hostIdHex)?.let { PrefsHostPinStore(this@ReconnectPromptActivity).forget(it) }
                if (hostFp.isNotEmpty()) {
                    WakePreferences(this@ReconnectPromptActivity).clearHost(hostFp)
                }
                if (requestId.isNotEmpty()) {
                    CompanionWakeService.sendUdpReply(
                        replyIp,
                        replyPort,
                        WakeProtocol.encodeDecision(requestId, "forgotten")
                    )
                }
                finish()
            }
        }

        secondaryRow.addView(
            disallowBtn,
            LinearLayout.LayoutParams(0, dp(44), 1f).apply { marginEnd = dp(8) }
        )
        secondaryRow.addView(
            forgetBtn,
            LinearLayout.LayoutParams(0, dp(44), 1f).apply { marginStart = dp(8) }
        )

        sheet.addView(badge)
        sheet.addView(title)
        sheet.addView(subtitle)
        sheet.addView(alwaysAllowCheck)
        sheet.addView(allowBtn, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(48)))
        sheet.addView(
            secondaryRow,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        )

        root.addView(
            sheet,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM
            )
        )
        setContentView(root)
    }

    private fun sendDeclineAndFinish(requestId: String, replyIp: String, replyPort: Int) {
        if (!decided) {
            decided = true
            dismissNotification()
            if (requestId.isNotEmpty()) {
                CompanionWakeService.sendUdpReply(
                    replyIp,
                    replyPort,
                    WakeProtocol.encodeDecision(requestId, "declined")
                )
            }
        }
        finish()
    }

    private fun dismissNotification() {
        val nm = getSystemService(NotificationManager::class.java)
        nm?.cancel(CompanionWakeService.NOTIF_ID_REQUEST)
    }

    private fun decodeHex(hex: String): ByteArray? {
        if (hex.isEmpty() || hex.length % 2 != 0) return null
        return runCatching {
            ByteArray(hex.length / 2) { i ->
                hex.substring(i * 2, i * 2 + 2).toInt(16).toByte()
            }
        }.getOrNull()
    }

    companion object {
        const val EXTRA_REQUEST_ID = "wake_request_id"
        const val EXTRA_HOST_FP = "wake_host_fp"
        const val EXTRA_HOST_ID_HEX = "wake_host_id_hex"
        const val EXTRA_HOST_NAME = "wake_host_name"
        const val EXTRA_HOST_OS = "wake_host_os"
        const val EXTRA_HOST_IP = "wake_host_ip"
        const val EXTRA_REPLY_IP = "wake_reply_ip"
        const val EXTRA_HOST_PORT = "wake_host_port"
        const val EXTRA_REPLY_PORT = "wake_reply_port"
        const val EXTRA_REQUESTED_MODE = "wake_requested_mode"
    }
}
