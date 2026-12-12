package com.dutoo.dutoo

import android.annotation.SuppressLint
import android.os.Bundle
import android.util.DisplayMetrics
import android.view.Gravity
import android.view.MotionEvent
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import androidx.lifecycle.lifecycleScope
import com.google.android.material.button.MaterialButton
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@SuppressLint("ClickableViewAccessibility")
class DisplayActivity : AppCompatActivity() {
    
    private lateinit var videoSurface: SurfaceView
    private lateinit var statusOverlay: View
    private lateinit var statusText: TextView
    private lateinit var disconnectButton: MaterialButton
    private lateinit var loadingProgress: ProgressBar
    private lateinit var waitingGroup: View
    
    private var networkClient: NetworkClient? = null
    private var videoDecoder: VideoDecoder? = null
    private var touchHandler: TouchHandler? = null
    
    private var host: String = ""
    private var videoWidth = 0
    private var videoHeight = 0
    private var fitted = FittedVideo(0, 0, 0, 0)
    private var appliedFit: FittedVideo? = null
    private val decoderAttach = DecoderAttach()
    private val touchCoalescer = TouchCoalescer()
    private val touchLock = Any()
    private var touchDraining = false
    private var surfaceGeneration = 0
    private var surfaceWidth = 0
    private var surfaceHeight = 0
    
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        
        // Keep screen on
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        
        // Fullscreen immersive
        hideSystemUI()
        
        setContentView(R.layout.activity_display)
        
        host = intent.getStringExtra("host") ?: ""
        
        initViews()
        startStreaming()
    }
    
    private fun initViews() {
        videoSurface = findViewById(R.id.videoSurface)
        statusOverlay = findViewById(R.id.statusOverlay)
        statusText = findViewById(R.id.statusText)
        disconnectButton = findViewById(R.id.disconnectButton)
        loadingProgress = findViewById(R.id.loadingProgress)
        waitingGroup = findViewById(R.id.waitingGroup)
        
        disconnectButton.setOnClickListener {
            finish()
        }
        
        touchHandler = TouchHandler()
        videoSurface.holder.addCallback(object : SurfaceHolder.Callback {
            override fun surfaceCreated(holder: SurfaceHolder) {
                surfaceGeneration += 1
            }

            override fun surfaceChanged(
                holder: SurfaceHolder,
                format: Int,
                width: Int,
                height: Int
            ) {
                surfaceWidth = width
                surfaceHeight = height
                bindDecoderIfReady()
            }

            override fun surfaceDestroyed(holder: SurfaceHolder) {
                surfaceWidth = 0
                surfaceHeight = 0
                videoDecoder?.release()
                videoDecoder = null
            }
        })
        
        val root = findViewById<View>(R.id.displayRoot)
        root.setOnTouchListener { _, event ->
            handleTouch(event)
            true
        }
        root.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            if (videoWidth > 0) applyFit()
        }
    }
    
    private fun startStreaming() {
        lifecycleScope.launch {
            try {
                // Initialize network client
                networkClient = NetworkClient(host)
                
                val hello = withContext(Dispatchers.IO) { helloForThisDisplay() }
                networkClient?.connect(
                    hello = hello,
                    onConfigured = { config ->
                        runOnUiThread {
                            videoWidth = config.widthPx
                            videoHeight = config.heightPx
                            waitingGroup.visibility = View.GONE
                            statusText.text = getString(R.string.connected)
                            applyFit()
                        }
                    },
                    onVideoFrame = { videoData ->
                        videoDecoder?.decode(videoData)
                    }
                )
                
                // If we reach here, connection was closed
                runOnUiThread {
                    Toast.makeText(
                        this@DisplayActivity,
                        "Disconnected from Mac",
                        Toast.LENGTH_SHORT
                    ).show()
                    finish()
                }
                
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                runOnUiThread {
                    waitingGroup.visibility = View.GONE
                    Toast.makeText(
                        this@DisplayActivity,
                        "Streaming failed: ${e.message}",
                        Toast.LENGTH_LONG
                    ).show()
                    finish()
                }
            }
        }
    }
    
    private fun helloForThisDisplay(): HelloMessage {
        val metrics: DisplayMetrics = resources.displayMetrics
        return HelloMessage(
            version = 1,
            widthPx = metrics.widthPixels,
            heightPx = metrics.heightPixels,
            densityDpi = metrics.densityDpi,
            profiles = AvcCapabilities.decoderProfiles()
        )
    }
    
    private fun applyFit() {
        val root = findViewById<View>(R.id.displayRoot)
        if (root.width <= 0 || videoWidth <= 0) return
        val next = VideoLayout.fit(root.width, root.height, videoWidth, videoHeight)
        fitted = next
        val placeChanged = next != appliedFit
        appliedFit = next
        decoderAttach.onConfig(next)
        if (placeChanged) {
            val params = videoSurface.layoutParams as FrameLayout.LayoutParams
            params.width = next.width
            params.height = next.height
            params.gravity = Gravity.START or Gravity.TOP
            params.leftMargin = next.left
            params.topMargin = next.top
            videoSurface.layoutParams = params
        }
        bindDecoderIfReady()
    }

    private fun bindDecoderIfReady() {
        val holder = videoSurface.holder
        if (!holder.surface.isValid) return
        if (!decoderAttach.onSurface(surfaceGeneration, surfaceWidth, surfaceHeight)) return
        videoDecoder?.release()
        val decoder = VideoDecoder(holder.surface)
        decoder.prepare(videoWidth, videoHeight)
        videoDecoder = decoder
    }
    
    private fun handleTouch(event: MotionEvent) {
        if (event.pointerCount >= 3 && event.actionMasked == MotionEvent.ACTION_POINTER_DOWN) {
            toggleOverlay()
            return
        }
        val point = VideoLayout.normalized(event.x, event.y, fitted) ?: return
        val x = point.first
        val y = point.second
        
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                touchHandler?.handleDown(x, y)
            }
            MotionEvent.ACTION_MOVE -> {
                if (event.pointerCount == 1) {
                    touchHandler?.handleMove(x, y)
                } else if (event.pointerCount == 2) {
                    val other = VideoLayout.normalized(event.getX(1), event.getY(1), fitted)
                    touchHandler?.handleScroll(((y + (other?.second ?: y)) / 2))
                }
            }
            MotionEvent.ACTION_UP -> {
                touchHandler?.handleUp(x, y)
            }
        }
        
        touchHandler?.currentEvent?.let { enqueueTouch(it) }
    }

    private fun enqueueTouch(event: TouchEvent) {
        val start = synchronized(touchLock) {
            touchCoalescer.add(event)
            if (touchDraining) {
                false
            } else {
                touchDraining = true
                true
            }
        }
        if (!start) return
        lifecycleScope.launch(Dispatchers.IO) {
            while (true) {
                val batch = synchronized(touchLock) { touchCoalescer.drain() }
                if (batch.isEmpty()) {
                    synchronized(touchLock) {
                        if (touchCoalescer.isEmpty()) {
                            touchDraining = false
                            return@launch
                        }
                    }
                    continue
                }
                for (next in batch) {
                    networkClient?.writeTouch(next)
                }
            }
        }
    }
    
    private fun toggleOverlay() {
        statusOverlay.visibility = if (statusOverlay.visibility == View.VISIBLE) {
            View.GONE
        } else {
            View.VISIBLE
        }
    }
    
    private fun hideSystemUI() {
        window.decorView.systemUiVisibility = (
            View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
            or View.SYSTEM_UI_FLAG_LAYOUT_STABLE
            or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
            or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
            or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
            or View.SYSTEM_UI_FLAG_FULLSCREEN
        )
    }
    
    override fun onStop() {
        super.onStop()
        if (ReceiverExitPolicy.shouldCloseSocket(
                isFinishing = isFinishing,
                isDestroyed = false,
                isChangingConfigurations = isChangingConfigurations
            )
        ) {
            networkClient?.disconnect()
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        // Always disconnect on destroy (policy ignores config-change skip)
        // so Activity recreation cannot leak a second socket to the Mac.
        if (ReceiverExitPolicy.shouldCloseSocket(
                isFinishing = isFinishing,
                isDestroyed = true,
                isChangingConfigurations = isChangingConfigurations
            )
        ) {
            networkClient?.disconnect()
        }
        videoDecoder?.release()
    }
    
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            hideSystemUI()
        }
    }
}
