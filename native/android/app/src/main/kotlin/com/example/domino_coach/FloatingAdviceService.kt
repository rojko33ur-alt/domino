package com.example.domino_coach

import android.app.Service
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.os.Build
import android.os.IBinder
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.TextView

class FloatingAdviceService : Service() {
    private lateinit var windowManager: WindowManager
    private var adviceView: TextView? = null

    override fun onCreate() {
        super.onCreate()
        windowManager = getSystemService(WindowManager::class.java)
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_SHOW) {
            showAdvice(intent.getStringExtra(EXTRA_TEXT) ?: "لا توجد نتيجة.")
        }
        return START_STICKY
    }

    private fun showAdvice(text: String) {
        if (adviceView == null) {
            val view = TextView(this).apply {
                setTextColor(Color.WHITE)
                setBackgroundColor(Color.argb(235, 16, 40, 36))
                textSize = 16f
                gravity = Gravity.RIGHT
                textDirection = View.TEXT_DIRECTION_RTL
                setPadding(24, 20, 24, 20)
                setOnLongClickListener {
                    stopSelf()
                    true
                }
            }
            val params = WindowManager.LayoutParams(
                resources.displayMetrics.widthPixels - 32,
                WindowManager.LayoutParams.WRAP_CONTENT,
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
                } else {
                    @Suppress("DEPRECATION")
                    WindowManager.LayoutParams.TYPE_PHONE
                },
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                    WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
                PixelFormat.TRANSLUCENT
            ).apply {
                gravity = Gravity.TOP or Gravity.START
                x = 16
                y = 100
            }
            windowManager.addView(view, params)
            adviceView = view
        }
        adviceView?.text = "$text\n\nاضغط مطولًا على النافذة لإخفائها."
    }

    override fun onDestroy() {
        adviceView?.let { windowManager.removeView(it) }
        adviceView = null
        super.onDestroy()
    }

    companion object {
        const val ACTION_SHOW = "domino_coach.SHOW_ADVICE"
        const val EXTRA_TEXT = "domino_coach.ADVICE_TEXT"
    }
}
