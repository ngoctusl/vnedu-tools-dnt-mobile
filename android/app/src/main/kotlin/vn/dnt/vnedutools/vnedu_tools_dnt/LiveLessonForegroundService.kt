package vn.dnt.vnedutools.vnedu_tools_dnt

import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import java.util.concurrent.atomic.AtomicLong

class LiveLessonForegroundService : Service() {
    private var screenReceiver: BroadcastReceiver? = null
    private val lastScreenOnMs = AtomicLong(0L)

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        registerLockReceiver()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val prefs = applicationContext.getSharedPreferences("dnt_live_lesson_notif", Context.MODE_PRIVATE)
        val enabled = prefs.getBoolean("enabled", true)
        val mode = prefs.getString("displayMode", if (enabled) "shade_and_lockscreen" else "off") ?: "shade_and_lockscreen"
        if (!enabled || mode != "shade_and_lockscreen") {
            stopSelfSafely()
            return START_NOT_STICKY
        }
        LiveLessonNotificationHelper.ensureChannelsPublic(applicationContext)
        val notif = LiveLessonNotificationHelper.lastBuiltNotif ?: buildFallbackNotif()
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(
                    LiveLessonNotificationHelper.NOTIF_ID,
                    notif,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                )
            } else {
                startForeground(LiveLessonNotificationHelper.NOTIF_ID, notif)
            }
        } catch (_: Throwable) {
            try {
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                nm?.notify(LiveLessonNotificationHelper.NOTIF_ID, notif)
            } catch (_: Throwable) {}
        }
        return START_STICKY
    }

    private fun buildFallbackNotif(): Notification {
        val iconRes = resources.getIdentifier("ic_launcher", "mipmap", packageName)
            .takeIf { it != 0 } ?: android.R.drawable.ic_lock_idle_alarm
        return NotificationCompat.Builder(this, LiveLessonNotificationHelper.CHANNEL_ID_LOCKSCREEN)
            .setSmallIcon(iconRes)
            .setContentTitle("VnEdu Tools DNT")
            .setContentText("Đang theo dõi lịch dạy hôm nay")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .build()
    }

    private fun registerLockReceiver() {
        // No-op: ForegroundService notification stays visible on lock screen stably without
        // reposting on every screen on/off event (prevents jumping between notifications).
    }

    private fun stopSelfSafely() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Throwable) {}
        stopSelf()
    }

    override fun onDestroy() {
        try {
            screenReceiver?.let { unregisterReceiver(it) }
        } catch (_: Throwable) {}
        screenReceiver = null
        super.onDestroy()
    }
}
