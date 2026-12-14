package com.example.domino_coach

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.media.Image
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.DisplayMetrics
import android.util.Log
import android.view.Display
import android.hardware.display.DisplayManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var projection: MediaProjection? = null
    private var projectionCallback: MediaProjection.Callback? = null
    private var imageReader: ImageReader? = null
    private var virtualDisplay: android.hardware.display.VirtualDisplay? = null
    private var pendingStart: MethodChannel.Result? = null
    private var pendingCapture: MethodChannel.Result? = null
    private var screenWidth = 0
    private var screenHeight = 0
    private var retries = 0

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        activeActivity = this
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL_NAME
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "startCapture" -> startCapture(result)
                "requestOverlay" -> {
                    if (!Settings.canDrawOverlays(this)) {
                        startActivity(
                            Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:$packageName")
                            )
                        )
                    }
                    result.success(true)
                }
                "capture" -> waitForNotificationCapture(result)
                "captureNow" -> {
                    if (imageReader == null) {
                        result.error("not_ready", "لم يبدأ تسجيل الشاشة بعد.", null)
                    } else {
                        pendingCapture = result
                        retries = 0
                        attemptCapture()
                    }
                }
                "showAdvice" -> {
                    val text = call.arguments as? String ?: "لا توجد نتيجة."
                    startService(
                        Intent(this, FloatingAdviceService::class.java)
                            .setAction(FloatingAdviceService.ACTION_SHOW)
                            .putExtra(FloatingAdviceService.EXTRA_TEXT, text)
                    )
                    result.success(true)
                }
                "logAnalysis" -> {
                    Log.d("PitoAI", "Analysis received: ${call.arguments}")
                    result.success(true)
                }
                "logTest" -> {
                    val success = call.argument<Boolean>("success") ?: false
                    val error = call.argument<String>("error") ?: ""
                    Log.d(
                        "PitoAI",
                        if (success) "API Test Successful" else "API Test Failed: $error"
                    )
                    result.success(true)
                }
                "stopCapture" -> {
                    pendingCapture?.error("cancelled", "أُلغي التقاط الشاشة.", null)
                    pendingCapture = null
                    stopProjection()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun startCapture(result: MethodChannel.Result) {
        if (projection != null && imageReader != null) {
            result.success(true)
            return
        }
        if (pendingStart != null) {
            result.error("busy", "يوجد طلب إذن آخر قيد التنفيذ.", null)
            return
        }
        pendingStart = result
        requestRequiredPermissions()
    }

    private fun requestRequiredPermissions() {
        if (!Settings.canDrawOverlays(this)) {
            startActivityForResult(
                Intent(
                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                    Uri.parse("package:$packageName")
                ),
                OVERLAY_REQUEST
            )
            return
        }
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATION_REQUEST)
        } else {
            openProjectionPermission()
        }
    }

    private fun openProjectionPermission() {
        val manager = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        startActivityForResult(manager.createScreenCaptureIntent(), PROJECTION_REQUEST)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != NOTIFICATION_REQUEST) return
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            openProjectionPermission()
        } else {
            pendingStart?.error(
                "notifications",
                "اسمح بالإشعارات لتظهر لك أداة التقاط Pito.",
                null
            )
            pendingStart = null
        }
    }

    @Deprecated("Required by the platform screen-capture consent flow")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == OVERLAY_REQUEST) {
            if (Settings.canDrawOverlays(this)) {
                requestRequiredPermissions()
            } else {
                pendingStart?.error(
                    "overlay",
                    "اسمح بالظهور فوق التطبيقات لعرض النصيحة فوق Pito.",
                    null
                )
                pendingStart = null
            }
            return
        }
        if (requestCode != PROJECTION_REQUEST) return
        val flutterResult = pendingStart
        pendingStart = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            flutterResult?.success(false)
            return
        }

        try {
            val serviceIntent = Intent(this, MediaProjectionService::class.java)
                .setAction(MediaProjectionService.ACTION_START)
                .putExtra(MediaProjectionService.EXTRA_RESULT_CODE, resultCode)
                .putExtra(MediaProjectionService.EXTRA_RESULT_DATA, data)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(serviceIntent)
            } else {
                startService(serviceIntent)
            }
        } catch (error: Exception) {
            flutterResult?.error(
                "capture_start",
                error.message ?: "تعذر تشغيل خدمة تسجيل الشاشة.",
                null
            )
        }
    }

    private fun onProjectionReady(currentProjection: MediaProjection) {
        try {
            projection = currentProjection
            setupCapture()
            pendingStart?.success(true)
            pendingStart = null
            moveTaskToBack(true)
        } catch (error: Exception) {
            stopProjection()
            pendingStart?.error(
                "capture_start",
                error.message ?: "تعذر تجهيز تسجيل الشاشة.",
                null
            )
            pendingStart = null
        }
    }

    private fun onProjectionError(message: String) {
        pendingStart?.error("capture_start", message, null)
        pendingStart = null
        stopProjection()
    }

    private fun setupCapture() {
        val currentProjection = projection
            ?: throw IllegalStateException("لم يمنح النظام جلسة تسجيل الشاشة.")
        val metrics = DisplayMetrics()
        val displayManager = getSystemService(DisplayManager::class.java)
        @Suppress("DEPRECATION")
        displayManager.getDisplay(Display.DEFAULT_DISPLAY).getRealMetrics(metrics)
        screenWidth = metrics.widthPixels
        screenHeight = metrics.heightPixels

        imageReader = ImageReader.newInstance(
            screenWidth,
            screenHeight,
            PixelFormat.RGBA_8888,
            2
        )
        val callback = object : MediaProjection.Callback() {
            override fun onStop() {
                mainHandler.post {
                    releaseResources()
                    stopService(Intent(this@MainActivity, MediaProjectionService::class.java))
                    pendingCapture?.error("stopped", "توقف تسجيل الشاشة.", null)
                    pendingCapture = null
                }
            }
        }
        projectionCallback = callback
        currentProjection.registerCallback(callback, mainHandler)
        virtualDisplay = currentProjection.createVirtualDisplay(
            "domino_capture",
            screenWidth,
            screenHeight,
            metrics.densityDpi,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
            imageReader!!.surface,
            null,
            null
        )
    }

    private fun waitForNotificationCapture(result: MethodChannel.Result) {
        if (imageReader == null) {
            result.error("not_ready", "لم يبدأ تسجيل الشاشة بعد.", null)
            return
        }
        pendingCapture = result
    }

    private fun attemptCapture() {
        val reader = imageReader ?: return
        val image = try {
            reader.acquireLatestImage()
        } catch (_: IllegalStateException) {
            null
        }
        if (image == null) {
            if (retries++ < 20) {
                mainHandler.postDelayed({ attemptCapture() }, 300)
            } else {
                pendingCapture?.error("no_frame", "تعذر الحصول على صورة الشاشة.", null)
                pendingCapture = null
                stopProjection()
            }
            return
        }

        try {
            val bytes = encodeJpeg(image)
            Log.d("PitoAI", "Screenshot received: ${bytes.size} bytes")
            pendingCapture?.success(bytes)
            pendingCapture = null
            val openApp = Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            runCatching { startActivity(openApp) }
        } catch (error: Exception) {
            pendingCapture?.error(
                "encode",
                error.message ?: "تعذر تجهيز الصورة.",
                null
            )
            pendingCapture = null
        } finally {
            stopProjection()
        }
    }

    private fun encodeJpeg(image: Image): ByteArray {
        try {
            val plane = image.planes[0]
            plane.buffer.rewind()
            val fullWidth = plane.rowStride / plane.pixelStride
            val full = Bitmap.createBitmap(
                fullWidth,
                screenHeight,
                Bitmap.Config.ARGB_8888
            )
            full.copyPixelsFromBuffer(plane.buffer)
            val cropped = if (fullWidth == screenWidth) full else {
                Bitmap.createBitmap(full, 0, 0, screenWidth, screenHeight)
            }
            val scaled = if (screenWidth > 1280) {
                val height = (screenHeight * 1280.0 / screenWidth).toInt()
                Bitmap.createScaledBitmap(cropped, 1280, height, true)
            } else {
                cropped
            }
            val stream = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.JPEG, 85, stream)
            if (scaled !== cropped) scaled.recycle()
            if (cropped !== full) cropped.recycle()
            full.recycle()
            return stream.toByteArray()
        } finally {
            image.close()
        }
    }

    private fun releaseResources() {
        virtualDisplay?.release()
        virtualDisplay = null
        imageReader?.close()
        imageReader = null
        try {
            projectionCallback?.let { projection?.unregisterCallback(it) }
        } catch (_: IllegalArgumentException) {
        }
        projectionCallback = null
        projection = null
    }

    private fun stopProjection() {
        retries = 0
        val current = projection
        releaseResources()
        try {
            current?.stop()
        } catch (_: IllegalStateException) {
        }
        stopService(Intent(this, MediaProjectionService::class.java))
    }

    private fun cancelFromNotification() {
        pendingCapture?.error("cancelled", "أُلغي التقاط الشاشة.", null)
        pendingCapture = null
        stopProjection()
    }

    override fun onDestroy() {
        if (activeActivity === this) activeActivity = null
        stopProjection()
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL_NAME = "domino_coach/capture"
        private const val PROJECTION_REQUEST = 9911
        private const val NOTIFICATION_REQUEST = 9912
        private const val OVERLAY_REQUEST = 9913
        private var activeActivity: MainActivity? = null

        fun onProjectionReady(projection: MediaProjection) {
            val activity = activeActivity
            if (activity == null) {
                projection.stop()
            } else {
                activity.onProjectionReady(projection)
            }
        }

        fun onProjectionError(message: String) {
            activeActivity?.onProjectionError(message)
        }

        fun captureFromNotification() {
            activeActivity?.attemptCapture()
        }

        fun cancelFromNotification() {
            activeActivity?.cancelFromNotification()
        }
    }
}
