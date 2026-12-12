package com.dutoo.dutoo

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import android.view.View
import android.widget.TextView
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import com.dutoo.dutoo.protocol.QrPairingPayload
import com.google.android.material.button.MaterialButton
import com.google.zxing.BinaryBitmap
import com.google.zxing.MultiFormatReader
import com.google.zxing.NotFoundException
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.common.HybridBinarizer
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Full-screen QR scanner for `duetoo://pair?…` (Spec 012 Rev 2 R2-4 / FR-091).
 * Uses CameraX + ZXing core (bundled; no Google Play Services).
 */
class QrScannerActivity : AppCompatActivity() {

    private lateinit var previewView: PreviewView
    private lateinit var permissionDeniedGroup: View
    private lateinit var openSettingsButton: MaterialButton
    private lateinit var cancelScanButton: MaterialButton

    private val cameraExecutor = Executors.newSingleThreadExecutor()
    private val handled = AtomicBoolean(false)
    private var cameraBound = false

    private val permissionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        if (granted) {
            showCamera()
        } else {
            showPermissionDenied()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_qr_scanner)

        previewView = findViewById(R.id.previewView)
        permissionDeniedGroup = findViewById(R.id.permissionDeniedGroup)
        openSettingsButton = findViewById(R.id.openSettingsButton)
        cancelScanButton = findViewById(R.id.cancelScanButton)
        findViewById<TextView>(R.id.scanHintText).setText(R.string.qr_scan_hint)

        cancelScanButton.setOnClickListener {
            setResult(RESULT_CANCELED)
            finish()
        }
        openSettingsButton.setOnClickListener {
            startActivity(
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", packageName, null)
                )
            )
        }

        ensureCameraPermission()
    }

    override fun onResume() {
        super.onResume()
        if (hasCameraPermission() && !cameraBound) {
            showCamera()
        }
    }

    override fun onDestroy() {
        cameraExecutor.shutdown()
        super.onDestroy()
    }

    private fun ensureCameraPermission() {
        when {
            hasCameraPermission() -> showCamera()
            shouldShowRequestPermissionRationale(Manifest.permission.CAMERA) -> {
                showPermissionDenied()
                permissionLauncher.launch(Manifest.permission.CAMERA)
            }
            else -> permissionLauncher.launch(Manifest.permission.CAMERA)
        }
    }

    private fun hasCameraPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED

    private fun showPermissionDenied() {
        previewView.visibility = View.GONE
        permissionDeniedGroup.visibility = View.VISIBLE
        cameraBound = false
    }

    private fun showCamera() {
        permissionDeniedGroup.visibility = View.GONE
        previewView.visibility = View.VISIBLE
        bindCamera()
    }

    private fun bindCamera() {
        val future = ProcessCameraProvider.getInstance(this)
        future.addListener({
            val provider = future.get()
            val preview = Preview.Builder().build().also { built ->
                built.setSurfaceProvider(previewView.getSurfaceProvider())
            }
            val analysis = ImageAnalysis.Builder()
                .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                .build()
            analysis.setAnalyzer(cameraExecutor) { imageProxy ->
                analyzeFrame(imageProxy)
            }
            try {
                provider.unbindAll()
                provider.bindToLifecycle(
                    this,
                    CameraSelector.DEFAULT_BACK_CAMERA,
                    preview,
                    analysis
                )
                cameraBound = true
            } catch (_: Exception) {
                runOnUiThread {
                    Toast.makeText(
                        this,
                        R.string.qr_camera_unavailable,
                        Toast.LENGTH_LONG
                    ).show()
                    finish()
                }
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private fun analyzeFrame(imageProxy: ImageProxy) {
        if (handled.get()) {
            imageProxy.close()
            return
        }
        try {
            // Use ImageProxy planes (not ImageProxy.image) to avoid
            // ExperimentalGetImage / UnsafeOptInUsageError.
            val planes = imageProxy.planes
            if (planes.isEmpty()) return
            val plane = planes[0]
            val buffer = plane.buffer
            val rowStride = plane.rowStride
            val data = ByteArray(buffer.remaining())
            buffer.get(data)
            val width = imageProxy.width
            val height = imageProxy.height
            val source = PlanarYUVLuminanceSource(
                data,
                rowStride,
                height,
                0,
                0,
                width,
                height,
                false
            )
            val bitmap = BinaryBitmap(HybridBinarizer(source))
            val result = MultiFormatReader().decode(bitmap)
            onRawScanned(result.text)
        } catch (_: NotFoundException) {
            // No QR in this frame.
        } catch (_: Exception) {
            // Ignore transient decode errors.
        } finally {
            imageProxy.close()
        }
    }

    private fun onRawScanned(raw: String) {
        if (!handled.compareAndSet(false, true)) return
        val parsed = QrPairingPayload.parse(raw)
        parsed.onSuccess { payload ->
            runOnUiThread { finishWithPayload(raw, payload) }
        }.onFailure { error ->
            handled.set(false)
            runOnUiThread {
                Toast.makeText(
                    this,
                    QrScanPolicy.messageForParseFailure(error),
                    Toast.LENGTH_SHORT
                ).show()
            }
        }
    }

    private fun finishWithPayload(raw: String, payload: QrPairingPayload) {
        val data = Intent().apply {
            putExtra(EXTRA_RAW_URI, raw)
            putExtra(EXTRA_ADDRESS, payload.address)
            putExtra(EXTRA_PORT, payload.port)
            putExtra(EXTRA_HOST_ID_HEX, payload.hostId.toHexString())
            putExtra(EXTRA_FINGERPRINT_HEX, payload.fingerprint.toHexString())
            putExtra(EXTRA_QID_HEX, payload.qid.toHexString())
            putExtra(EXTRA_TOKEN_HEX, payload.token.toHexString())
        }
        setResult(RESULT_OK, data)
        finish()
    }

    companion object {
        const val EXTRA_RAW_URI = "qr_raw_uri"
        const val EXTRA_ADDRESS = "qr_address"
        const val EXTRA_PORT = "qr_port"
        const val EXTRA_HOST_ID_HEX = "qr_host_id_hex"
        const val EXTRA_FINGERPRINT_HEX = "qr_fingerprint_hex"
        const val EXTRA_QID_HEX = "qr_qid_hex"
        const val EXTRA_TOKEN_HEX = "qr_token_hex"
    }
}

private fun ByteArray.toHexString(): String =
    joinToString("") { "%02x".format(it) }
