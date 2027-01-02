package com.dutoo.dutoo.wake

import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.Button
import android.widget.CheckBox
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import com.dutoo.dutoo.DisplayActivity
import com.dutoo.dutoo.protocol.AuthIntent
import com.dutoo.dutoo.protocol.PrefsHostPinStore
import com.dutoo.dutoo.protocol.WakeProtocol

/**
 * Spec 060 — Native WindowManager TYPE_APPLICATION_OVERLAY Bottom Sheet.
 *
 * Unlike launching an Activity from a background service (which Android 14+,
 * Realme UI / ColorOS, and HarmonyOS silently block or force into a tiny
 * floating window), `WindowManager.addView` with `TYPE_APPLICATION_OVERLAY`
 * renders the bottom sheet instantly over any running app (true O+ Connect UX)
 * the moment `Settings.canDrawOverlays(context)` is granted.
 */
object WakeOverlaySheet {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var activeView: View? = null
    private var autoDismissRunnable: Runnable? = null

    fun show(
        context: Context,
        req: WakeProtocol.WakeRequest,
        connectHostIp: String,
        replyIp: String,
        hostIdBytes: ByteArray
    ): Boolean {
        val appCtx = context.applicationContext
        val wm = appCtx.getSystemService(Context.WINDOW_SERVICE) as? WindowManager ?: return false

        mainHandler.post {
            dismissInternal(wm)

            val density = appCtx.resources.displayMetrics.density
            fun dp(v: Int): Int = (v * density).toInt()

            var decided = false
            fun finishWithDecline() {
                if (!decided) {
                    decided = true
                    CompanionWakeService.sendUdpReply(
                        replyIp,
                        req.replyPort,
                        WakeProtocol.encodeDecision(req.requestId, "declined")
                    )
                }
                dismissInternal(wm)
            }

            val root = FrameLayout(appCtx).apply {
                setBackgroundColor(Color.parseColor("#66000000"))
                setOnClickListener { finishWithDecline() }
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

            val sheet = LinearLayout(appCtx).apply {
                orientation = LinearLayout.VERTICAL
                background = sheetBg
                setPadding(dp(24), dp(20), dp(24), dp(28))
                isClickable = true
            }

            val osLabel = when (req.hostOs.lowercase()) {
                "windows" -> "Windows"
                "linux" -> "Linux"
                else -> "Mac"
            }

            val badge = TextView(appCtx).apply {
                text = "DUETOO · $osLabel"
                textSize = 11f
                setTextColor(Color.parseColor("#E7A15A"))
                letterSpacing = 0.08f
            }

            val title = TextView(appCtx).apply {
                text = "${req.hostName} wants to reconnect"
                textSize = 20f
                setTextColor(Color.parseColor("#F4F1EA"))
                setPadding(0, dp(8), 0, dp(6))
            }

            val subtitle = TextView(appCtx).apply {
                text = "Allow this computer to reconnect your display, shared keyboard/mouse, and clipboard."
                textSize = 13.5f
                setTextColor(Color.parseColor("#A8A59C"))
                setPadding(0, 0, 0, dp(16))
            }

            val alwaysAllowCheck = CheckBox(appCtx).apply {
                text = "Always allow ${req.hostName}"
                setTextColor(Color.parseColor("#D8D4CA"))
                textSize = 13f
                setPadding(dp(6), 0, 0, dp(18))
            }

            val allowBg = GradientDrawable().apply {
                setColor(Color.parseColor("#E7A15A"))
                cornerRadius = dp(999).toFloat()
            }
            val allowBtn = Button(appCtx).apply {
                text = "Allow"
                isAllCaps = false
                setTextColor(Color.parseColor("#1A1208"))
                background = allowBg
                setOnClickListener {
                    decided = true
                    if (alwaysAllowCheck.isChecked) {
                        WakePreferences(appCtx).setAutoApprove(req.hostFp, true)
                    }
                    CompanionWakeService.sendUdpReply(
                        replyIp,
                        req.replyPort,
                        WakeProtocol.encodeDecision(req.requestId, "allow")
                    )
                    dismissInternal(wm)
                    val endpoint = "$connectHostIp:${req.hostPort}"
                    val connectIntent = Intent(appCtx, DisplayActivity::class.java).apply {
                        addFlags(
                            Intent.FLAG_ACTIVITY_NEW_TASK or
                                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                                Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
                        )
                        putExtra(DisplayActivity.EXTRA_HOST, endpoint)
                        putExtra(DisplayActivity.EXTRA_AUTH_INTENT, AuthIntent.Manual.name)
                        putExtra(
                            DisplayActivity.EXTRA_RETURN_TO_BACKGROUND,
                            req.requestedMode == "companion"
                        )
                    }
                    runCatching { appCtx.startActivity(connectIntent) }
                }
            }

            val secondaryRow = LinearLayout(appCtx).apply {
                orientation = LinearLayout.HORIZONTAL
                setPadding(0, dp(10), 0, 0)
            }

            val ghostBg = GradientDrawable().apply {
                setColor(Color.parseColor("#22252C"))
                cornerRadius = dp(999).toFloat()
            }
            val disallowBtn = Button(appCtx).apply {
                text = "Disallow"
                isAllCaps = false
                setTextColor(Color.parseColor("#F4F1EA"))
                background = ghostBg
                setOnClickListener { finishWithDecline() }
            }

            val forgetBg = GradientDrawable().apply {
                setColor(Color.parseColor("#2C1B1E"))
                cornerRadius = dp(999).toFloat()
            }
            val forgetBtn = Button(appCtx).apply {
                text = "Forget"
                isAllCaps = false
                setTextColor(Color.parseColor("#F87171"))
                background = forgetBg
                setOnClickListener {
                    decided = true
                    PrefsHostPinStore(appCtx).forget(hostIdBytes)
                    WakePreferences(appCtx).clearHost(req.hostFp)
                    CompanionWakeService.sendUdpReply(
                        replyIp,
                        req.replyPort,
                        WakeProtocol.encodeDecision(req.requestId, "forgotten")
                    )
                    dismissInternal(wm)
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
            sheet.addView(
                allowBtn,
                LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(48))
            )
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

            val overlayType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            } else {
                @Suppress("DEPRECATION")
                WindowManager.LayoutParams.TYPE_PHONE
            }
            val params = WindowManager.LayoutParams(
                WindowManager.LayoutParams.MATCH_PARENT,
                WindowManager.LayoutParams.MATCH_PARENT,
                overlayType,
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                    WindowManager.LayoutParams.FLAG_DIM_BEHIND,
                PixelFormat.TRANSLUCENT
            ).apply {
                dimAmount = 0.45f
                gravity = Gravity.BOTTOM
            }

            val added = runCatching {
                wm.addView(root, params)
                activeView = root
            }.isSuccess

            if (added) {
                val timeout = Runnable { dismissInternal(wm) }
                autoDismissRunnable = timeout
                mainHandler.postDelayed(timeout, 25_000L)
            }
        }
        return true
    }

    private fun dismissInternal(wm: WindowManager) {
        autoDismissRunnable?.let { mainHandler.removeCallbacks(it) }
        autoDismissRunnable = null
        activeView?.let { view ->
            runCatching { wm.removeView(view) }
        }
        activeView = null
    }
}
