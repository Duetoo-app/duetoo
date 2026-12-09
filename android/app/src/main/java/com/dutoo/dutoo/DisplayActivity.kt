package com.dutoo.dutoo

import android.annotation.SuppressLint
import android.os.Bundle
import android.view.MotionEvent
import android.view.SurfaceView
import android.view.View
import android.view.WindowManager
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import androidx.lifecycle.lifecycleScope
import com.google.android.material.button.MaterialButton
import kotlinx.coroutines.launch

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
        
        // Setup touch handling
        touchHandler = TouchHandler()
        
        videoSurface.setOnTouchListener { _, event ->
            handleTouch(event)
            true
        }
        
        // Show/hide overlay on tap with 3 fingers
        var lastTapTime = 0L
        videoSurface.setOnClickListener {
            val now = System.currentTimeMillis()
            if (now - lastTapTime < 300) {
                toggleOverlay()
            }
            lastTapTime = now
        }
    }
    
    private fun startStreaming() {
        lifecycleScope.launch {
            try {
                // Initialize network client
                networkClient = NetworkClient(host)
                
                // Initialize video decoder  
                videoDecoder = VideoDecoder(videoSurface.holder.surface)
                
                // Connect and start receiving video frames
                networkClient?.connect(
                    onConnected = {
                        // Hide loading when connection is established
                        runOnUiThread {
                            waitingGroup.visibility = View.GONE
                            statusText.text = getString(R.string.connected)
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
    
    private fun handleTouch(event: MotionEvent) {
        // Safety check: ensure surface has valid dimensions
        if (videoSurface.width <= 0 || videoSurface.height <= 0) {
            android.util.Log.d("Duetoo", "Surface dimensions invalid: ${videoSurface.width}x${videoSurface.height}")
            return
        }
        
        // Convert touch to normalized coordinates (0-1)
        val x = (event.x / videoSurface.width).coerceIn(0f, 1f)
        val y = (event.y / videoSurface.height).coerceIn(0f, 1f)
        
        android.util.Log.d("Duetoo", "Touch: raw=(${event.x}, ${event.y}) surface=${videoSurface.width}x${videoSurface.height} normalized=($x, $y)")
        
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                touchHandler?.handleDown(x, y)
            }
            MotionEvent.ACTION_MOVE -> {
                if (event.pointerCount == 1) {
                    touchHandler?.handleMove(x, y)
                } else if (event.pointerCount == 2) {
                    // Two-finger scroll
                    val x2 = (event.getX(1) / videoSurface.width).coerceIn(0f, 1f)
                    val y2 = (event.getY(1) / videoSurface.height).coerceIn(0f, 1f)
                    touchHandler?.handleScroll((y + y2) / 2)
                }
            }
            MotionEvent.ACTION_UP -> {
                touchHandler?.handleUp(x, y)
            }
        }
        
        // Send touch event to server
        touchHandler?.currentEvent?.let { touchEvent ->
            lifecycleScope.launch {
                networkClient?.sendTouch(touchEvent)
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
    
    override fun onDestroy() {
        super.onDestroy()
        networkClient?.disconnect()
        videoDecoder?.release()
    }
    
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            hideSystemUI()
        }
    }
}
