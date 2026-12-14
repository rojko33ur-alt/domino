package com.example.domino_coach

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.IBinder

class MediaProjectionService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> startProjection(intent)
            ACTION_CAPTURE -> MainActivity.captureFromNotification()
            ACTION_STOP -> MainActivity.cancelFromNotification()
            else -> startForegroundNow()
        }
        return START_NOT_STICKY
    }

    private fun startProjection(intent: Intent) {
        startForegroundNow()
        val resultCode = intent.getIntExtra(EXTRA_RESULT_CODE, Activity.RESULT_CANCELED)
        @Suppress("DEPRECATION")
        val data = intent.getParcelableExtra<Intent>(EXTRA_RESULT_DATA)
        if (resultCode != Activity.RESULT_OK || data == null) {
            MainActivity.onProjectionError("بيانات إذن تسجيل الشاشة غير صالحة.")
            stopSelf()
            return
        }

        try {
            val manager = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
            val projection = manager.getMediaProjection(resultCode, data)
            MainActivity.onProjectionReady(projection)
        } catch (error: Exception) {
            MainActivity.onProjectionError(
                error.message ?: "تعذر إنشاء جلسة تسجيل الشاشة."
            )
            stopSelf()
        }
    }

    private fun startForegroundNow() {
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun buildNotification(): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "التقاط شاشة Pito",
                NotificationManager.IMPORTANCE_HIGH
            )
            channel.setShowBadge(false)
            manager.createNotificationChannel(channel)
        }

        val openIntent = PendingIntent.getActivity(
            this,
            1,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val captureIntent = PendingIntent.getService(
            this,
            2,
            Intent(this, MediaProjectionService::class.java).setAction(ACTION_CAPTURE),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val stopIntent = PendingIntent.getService(
            this,
            3,
            Intent(this, MediaProjectionService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setContentTitle("دومينو AI جاهز")
            .setContentText("افتح Pito ثم اضغط «تحليل الآن» لالتقاط الشاشة.")
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .setContentIntent(openIntent)
            .setOngoing(true)
            .addAction(
                Notification.Action.Builder(null, "تحليل الآن", captureIntent).build()
            )
            .addAction(
                Notification.Action.Builder(null, "إلغاء", stopIntent).build()
            )
            .build()
    }

    companion object {
        const val ACTION_START = "domino_coach.START"
        const val ACTION_CAPTURE = "domino_coach.CAPTURE"
        const val ACTION_STOP = "domino_coach.STOP"
        const val EXTRA_RESULT_CODE = "domino_coach.RESULT_CODE"
        const val EXTRA_RESULT_DATA = "domino_coach.RESULT_DATA"
        private const val CHANNEL_ID = "domino_capture"
        private const val NOTIFICATION_ID = 4711
    }
}
