package com.custom.tvorientation

import android.app.*
import android.content.Intent
import android.content.pm.ActivityInfo
import android.graphics.PixelFormat
import android.os.IBinder
import android.view.View
import android.view.WindowManager

class OrientationService : Service() {
    private lateinit var windowManager: WindowManager
    private var overlayView: View? = null
    private lateinit var params: WindowManager.LayoutParams

    override fun onCreate() {
        super.onCreate()
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager

        val channelId = "tv_orientation_channel"
        val channel = NotificationChannel(channelId, "TV Orientation Lock", NotificationManager.IMPORTANCE_LOW)
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)

        val notification = Notification.Builder(this, channelId)
            .setContentTitle("TV Orientation Lock Active")
            .setSmallIcon(android.R.drawable.ic_menu_rotate)
            .build()
        startForeground(1, notification)

        overlayView = View(this)
        params = WindowManager.LayoutParams(
            0, 0,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE,
            PixelFormat.TRANSLUCENT
        ).apply {
            screenOrientation = ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
        }
        windowManager.addView(overlayView, params)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val requested = intent?.getIntExtra("ORIENTATION", ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE)
            ?: ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE

        if (requested == ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED) {
            stopSelf()
            return START_NOT_STICKY
        }

        params.screenOrientation = requested
        overlayView?.let { windowManager.updateViewLayout(it, params) }
        return START_STICKY
    }

    override fun onDestroy() {
        overlayView?.let { windowManager.removeView(it) }
        overlayView = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
