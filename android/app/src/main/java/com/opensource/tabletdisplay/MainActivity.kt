package com.opensource.tabletdisplay

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import androidx.lifecycle.lifecycleScope
import com.google.android.material.textfield.TextInputEditText
import com.google.android.material.button.MaterialButton
import android.widget.ProgressBar
import kotlinx.coroutines.launch

class MainActivity : AppCompatActivity() {
    
    private lateinit var ipInput: TextInputEditText
    private lateinit var connectButton: MaterialButton
    private lateinit var scanQrButton: MaterialButton
    private lateinit var autoDiscoverButton: MaterialButton
    private lateinit var progressBar: ProgressBar
    
    private val discovery by lazy { DiscoveryService(this) }
    
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)
        
        initViews()
        handleIntent(intent)
    }
    
    override fun onNewIntent(intent: Intent?) {
        super.onNewIntent(intent)
        intent?.let { handleIntent(it) }
    }
    
    private fun initViews() {
        ipInput = findViewById(R.id.ipInput)
        connectButton = findViewById(R.id.connectButton)
        scanQrButton = findViewById(R.id.scanQrButton)
        autoDiscoverButton = findViewById(R.id.autoDiscoverButton)
        progressBar = findViewById(R.id.progressBar)
        
        connectButton.setOnClickListener {
            val host = ipInput.text?.toString()?.trim() ?: ""
            if (host.isNotEmpty()) {
                connectToHost(host)
            } else {
                Toast.makeText(this, "Please enter IP address", Toast.LENGTH_SHORT).show()
            }
        }
        
        scanQrButton.setOnClickListener {
            Toast.makeText(this, "QR scanning not implemented in MVP", Toast.LENGTH_SHORT).show()
        }
        
        autoDiscoverButton.setOnClickListener {
            autoDiscover()
        }
        
        // Load saved IP
        val prefs = getSharedPreferences("settings", MODE_PRIVATE)
        val savedIp = prefs.getString("last_ip", "")
        ipInput.setText(savedIp)
    }
    
    private fun handleIntent(intent: Intent) {
        // Handle deep link from QR code
        if (intent.action == Intent.ACTION_VIEW) {
            intent.data?.let { uri ->
                // Format: tabletdisplay://192.168.1.100:7100
                val host = "${uri.host}:${uri.port}"
                ipInput.setText(host)
                connectToHost(host)
            }
        }
    }
    
    private fun connectToHost(host: String) {
        // Save IP
        val prefs = getSharedPreferences("settings", MODE_PRIVATE)
        prefs.edit().putString("last_ip", host).apply()
        
        // Show progress
        setLoading(true)
        
        // Test connection
        lifecycleScope.launch {
            try {
                val client = NetworkClient(host)
                val connected = client.testConnection()
                
                if (connected) {
                    // Start display activity
                    val intent = Intent(this@MainActivity, DisplayActivity::class.java)
                    intent.putExtra("host", host)
                    startActivity(intent)
                    setLoading(false)
                } else {
                    setLoading(false)
                    Toast.makeText(
                        this@MainActivity,
                        "Cannot reach $host. Check:\n• Mac app is running\n• Same Wi-Fi network\n• Mac firewall allows TabletDisplay",
                        Toast.LENGTH_LONG
                    ).show()
                }
            } catch (e: Exception) {
                setLoading(false)
                Toast.makeText(
                    this@MainActivity,
                    "Error: ${e.message}",
                    Toast.LENGTH_LONG
                ).show()
            }
        }
    }
    
    private fun autoDiscover() {
        setLoading(true)
        
        lifecycleScope.launch {
            try {
                val hosts = discovery.discoverHosts()
                
                setLoading(false)
                
                if (hosts.isNotEmpty()) {
                    val host = hosts.first()
                    ipInput.setText(host)
                    Toast.makeText(
                        this@MainActivity,
                        "Found: $host",
                        Toast.LENGTH_SHORT
                    ).show()
                } else {
                    Toast.makeText(
                        this@MainActivity,
                        "No devices found. Make sure you're on the same Wi-Fi network.",
                        Toast.LENGTH_LONG
                    ).show()
                }
            } catch (e: Exception) {
                setLoading(false)
                Toast.makeText(
                    this@MainActivity,
                    "Discovery failed: ${e.message}",
                    Toast.LENGTH_LONG
                ).show()
            }
        }
    }
    
    private fun setLoading(loading: Boolean) {
        progressBar.visibility = if (loading) View.VISIBLE else View.GONE
        connectButton.isEnabled = !loading
        scanQrButton.isEnabled = !loading
        autoDiscoverButton.isEnabled = !loading
    }
}
