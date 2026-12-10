package com.neurolink.neuro_link

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Matrix
import android.os.Bundle
import android.os.SystemClock
import android.util.Log
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.framework.image.MPImage
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.facelandmarker.FaceLandmarker
import com.google.mediapipe.tasks.vision.facelandmarker.FaceLandmarkerResult
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.math.max

class MainActivity : FlutterActivity() {
    private val CHANNEL = "neuro_link/facemesh"
    private val STREAM_CHANNEL = "neuro_link/gaze_stream"
    
    private var eventSink: EventChannel.EventSink? = null
    private var faceLandmarker: FaceLandmarker? = null
    private lateinit var cameraExecutor: ExecutorService
    private var cameraProvider: ProcessCameraProvider? = null

    private var lastTimestamp: Long = 0
    private var lastNoFaceSent: Long = 0

    // Same order as lib/eye_tracking/gaze_engine.dart (kGazeLandmarks / kGazeBlendshapes).
    private val gazeLandmarks = intArrayOf(
        33, 133, 159, 145, 468,
        362, 263, 386, 374, 473,
        1, 10, 152, 234, 454,
        160, 144, 158, 153,
        385, 380, 387, 373
    )
    private val gazeBlendshapes = arrayOf(
        "eyeBlinkLeft", "eyeBlinkRight",
        "eyeLookDownLeft", "eyeLookDownRight",
        "eyeLookInLeft", "eyeLookInRight",
        "eyeLookOutLeft", "eyeLookOutRight",
        "eyeLookUpLeft", "eyeLookUpRight"
    )

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        cameraExecutor = Executors.newSingleThreadExecutor()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    if (checkCameraPermission()) {
                        try {
                            if (faceLandmarker == null) setupFaceLandmarker()
                            startCamera()
                            result.success(true)
                        } catch (e: Exception) {
                            Log.e("FaceMesh", "Start failed", e)
                            result.error("START_FAILED", e.message, null)
                        }
                    } else {
                        requestCameraPermission()
                        result.success(false)
                    }
                }
                "stop" -> {
                    stopTracking()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, STREAM_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }
                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            }
        )
    }

    private fun stopTracking() {
        cameraProvider?.unbindAll()
        val landmarker = faceLandmarker
        faceLandmarker = null
        // Close on the analysis thread so an in-flight frame never uses a closed landmarker.
        cameraExecutor.execute { landmarker?.close() }
    }

    override fun onDestroy() {
        stopTracking()
        cameraExecutor.shutdown()
        super.onDestroy()
    }

    private fun checkCameraPermission() = ContextCompat.checkSelfPermission(
        this, Manifest.permission.CAMERA
    ) == PackageManager.PERMISSION_GRANTED

    private fun requestCameraPermission() {
        ActivityCompat.requestPermissions(
            this, arrayOf(Manifest.permission.CAMERA), 1001
        )
    }

    private fun setupFaceLandmarker() {
        val baseOptions = BaseOptions.builder()
            .setModelAssetPath("face_landmarker.task")
            .build()

        val options = FaceLandmarker.FaceLandmarkerOptions.builder()
            .setBaseOptions(baseOptions)
            .setMinFaceDetectionConfidence(0.5f)
            .setMinTrackingConfidence(0.5f)
            .setMinFacePresenceConfidence(0.5f)
            .setNumFaces(1)
            .setOutputFaceBlendshapes(true)
            .setRunningMode(RunningMode.LIVE_STREAM)
            .setResultListener(this::onFaceLandmarkerResult)
            .setErrorListener { error ->
                Log.e("FaceMesh", "MediaPipe Error: ${error.message}")
            }
            .build()

        faceLandmarker = FaceLandmarker.createFromOptions(context, options)
    }

    private fun startCamera() {
        val cameraProviderFuture = ProcessCameraProvider.getInstance(this)
        cameraProviderFuture.addListener({
            cameraProvider = cameraProviderFuture.get()
            
            val imageAnalysis = ImageAnalysis.Builder()
                .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
                .build()
                .also {
                    it.setAnalyzer(cameraExecutor) { imageProxy ->
                        processImageProxy(imageProxy)
                    }
                }

            val cameraSelector = CameraSelector.DEFAULT_FRONT_CAMERA

            try {
                cameraProvider?.unbindAll()
                cameraProvider?.bindToLifecycle(
                    this, cameraSelector, imageAnalysis
                )
            } catch (e: Exception) {
                Log.e("CameraX", "Binding failed", e)
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private fun processImageProxy(imageProxy: ImageProxy) {
        try {
            val landmarker = faceLandmarker
            if (landmarker == null) {
                imageProxy.close()
                return
            }
            // Rows can be padded (rowStride > width * 4); copy into a bitmap wide
            // enough for the padding, then crop, otherwise copyPixelsFromBuffer throws.
            val plane = imageProxy.planes[0]
            val paddedWidth = plane.rowStride / plane.pixelStride
            val padded = Bitmap.createBitmap(paddedWidth, imageProxy.height, Bitmap.Config.ARGB_8888)
            plane.buffer.rewind()
            padded.copyPixelsFromBuffer(plane.buffer)

            // Rotate upright only. The landmark X is mirrored later (1 - x), exactly
            // like the web version, so both platforms move the cursor the same way.
            val matrix = Matrix()
            matrix.postRotate(imageProxy.imageInfo.rotationDegrees.toFloat())
            val upright = Bitmap.createBitmap(
                padded, 0, 0, imageProxy.width, imageProxy.height, matrix, true
            )

            val mpImage = BitmapImageBuilder(upright).build()
            val timestamp = SystemClock.uptimeMillis()
            if (timestamp > lastTimestamp) {
                lastTimestamp = timestamp
                landmarker.detectAsync(mpImage, timestamp)
            }
        } catch (e: Exception) {
            Log.w("FaceMesh", "Frame skipped: ${e.message}")
        } finally {
            imageProxy.close()
        }
    }

    private fun onFaceLandmarkerResult(result: FaceLandmarkerResult, mpImage: MPImage) {
        val now = SystemClock.uptimeMillis()
        val json = JSONObject()
        json.put("t", now.toDouble())
        if (result.faceLandmarks().isEmpty()) {
            if (now - lastNoFaceSent < 250) return
            lastNoFaceSent = now
            json.put("f", 0)
        } else {
            val landmarks = result.faceLandmarks()[0]
            if (landmarks.size <= 473) return // iris landmarks missing
            val points = JSONArray()
            for (i in gazeLandmarks) {
                points.put(landmarks[i].x().toDouble())
                points.put(landmarks[i].y().toDouble())
            }
            json.put("f", 1)
            json.put("a", mpImage.width.toDouble() / max(1, mpImage.height).toDouble())
            json.put("p", points)

            val shapes = result.faceBlendshapes().orElse(null)?.firstOrNull()
            if (shapes != null) {
                val byName = HashMap<String, Float>()
                for (c in shapes) byName[c.categoryName()] = c.score()
                val scores = JSONArray()
                for (n in gazeBlendshapes) scores.put((byName[n] ?: 0f).toDouble())
                json.put("b", scores)
            }
        }
        val payload = json.toString()
        runOnUiThread {
            eventSink?.success(payload)
        }
    }
}
