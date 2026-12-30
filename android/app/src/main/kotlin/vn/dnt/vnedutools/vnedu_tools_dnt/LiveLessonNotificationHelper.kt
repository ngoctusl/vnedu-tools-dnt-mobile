package vn.dnt.vnedutools.vnedu_tools_dnt

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.KeyguardManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.os.Build
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.BackgroundColorSpan
import android.text.style.ForegroundColorSpan
import android.text.style.RelativeSizeSpan
import android.text.style.StyleSpan
import android.view.View
import android.widget.RemoteViews
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import java.util.Calendar
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

object LiveLessonNotificationHelper {
    const val ACTION_REFRESH_LIVE_LESSON = "vn.dnt.vnedutools.ACTION_REFRESH_LIVE_LESSON"
    const val ACTION_TEST_LOCKSCREEN_LIVE_LESSON = "vn.dnt.vnedutools.ACTION_TEST_LOCKSCREEN_LIVE_LESSON"
    const val CHANNEL_ID_LOCKSCREEN = "dnt_live_lesson_lock_v4"
    const val NOTIF_ID = 8900
    private const val NOTIF_ID_ALT = 8901
    private const val TEST_NOTIF_ID = 8902
    private const val CHANNEL_ID_SHADE = "dnt_live_lesson_shade_v1"
    private const val LEGACY_CHANNEL_ID_1 = "dnt_live_lesson_v1"
    private const val LEGACY_CHANNEL_ID_2 = "dnt_live_lesson_v2"
    private const val LEGACY_CHANNEL_ID_3 = "dnt_live_lesson_lock_v3"
    private const val PREFS_NAME = "dnt_live_lesson_notif"
    private val screenReceiverRegistered = AtomicBoolean(false)
    private val lastScreenOnRepostMs = AtomicLong(0L)
    @Volatile var lastBuiltNotif: Notification? = null

    fun registerScreenOffHook(context: Context) {
        // No-op: ForegroundService already keeps the live lesson notification visible on the lock screen
        // without reposting on every screen on/off (which caused the notification to jump around).
        screenReceiverRegistered.set(true)
    }

    fun scheduleTestIn5Seconds(context: Context): Boolean {
        val appCtx = context.applicationContext
        return try {
            val am = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
            val intent = Intent(appCtx, VnEduAlarmReceiver::class.java).apply {
                action = ACTION_TEST_LOCKSCREEN_LIVE_LESSON
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val pi = PendingIntent.getBroadcast(appCtx, TEST_NOTIF_ID, intent, flags)
            val triggerAt = System.currentTimeMillis() + 5_000L
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                } else {
                    am.setExact(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                }
            } catch (_: SecurityException) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                }
            }
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun postTestForLockScreen(context: Context) {
        val appCtx = context.applicationContext
        val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        ensureChannels(nm)
        try {
            refreshNowAndScheduleNext(appCtx, forceRepostForLockScreen = true)
        } catch (_: Throwable) {}
        val launchIntent = (appCtx.packageManager.getLaunchIntentForPackage(appCtx.packageName)
            ?: Intent(appCtx, MainActivity::class.java)).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra("open_tab", "timetable")
        }
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val contentPi = PendingIntent.getActivity(appCtx, TEST_NOTIF_ID, launchIntent, piFlags)
        val iconRes = appCtx.resources.getIdentifier("ic_launcher", "mipmap", appCtx.packageName)
            .takeIf { it != 0 } ?: android.R.drawable.ic_lock_idle_alarm

        val title = "🟢 Kiểm tra màn hình khóa • VnEdu Tools DNT"
        val body = "Nếu bạn thấy thẻ này ngoài màn hình khóa thì quyền hiển thị đã hoạt động bình thường!"
        val publicNotif = NotificationCompat.Builder(appCtx, CHANNEL_ID_LOCKSCREEN)
            .setSmallIcon(iconRes)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(false)
            .setAutoCancel(true)
            .setOnlyAlertOnce(false)
            .setShowWhen(true)
            .setWhen(System.currentTimeMillis())
            .setContentIntent(contentPi)
            .build()
        val notif = NotificationCompat.Builder(appCtx, CHANNEL_ID_LOCKSCREEN)
            .setSmallIcon(iconRes)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPublicVersion(publicNotif)
            .setOngoing(false)
            .setAutoCancel(true)
            .setOnlyAlertOnce(false)
            .setShowWhen(true)
            .setWhen(System.currentTimeMillis())
            .setContentIntent(contentPi)
            .build()
        try {
            nm.cancel(TEST_NOTIF_ID)
            nm.notify(TEST_NOTIF_ID, notif)
        } catch (_: Throwable) {}
    }

    fun ensureChannelsPublic(context: Context) {
        val nm = context.applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        ensureChannels(nm)
    }

    private data class LessonItem(
        val date: String,
        val thuNum: Int,
        val thuLabel: String,
        val buoi: String,
        val tiet: Int,
        val startMin: Int,
        val endMin: Int,
        val startLabel: String,
        val endLabel: String,
        val lop: String,
        val mon: String,
        val ppct: String,
        val tenBai: String,
        val ghiChu: String,
        val daKy: Boolean = false,
    )

    fun saveAndRefresh(
        context: Context,
        enabled: Boolean,
        scheduleJson: String,
        displayMode: String = if (enabled) "shade_and_lockscreen" else "off",
    ) {
        val appCtx = context.applicationContext
        val prefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val safeMode = when (displayMode) {
            "off", "shade_only", "shade_and_lockscreen" -> displayMode
            else -> if (enabled) "shade_and_lockscreen" else "off"
        }
        prefs.edit()
            .putBoolean("enabled", enabled && safeMode != "off")
            .putString("displayMode", safeMode)
            .putString("scheduleJson", scheduleJson)
            .apply()
        registerScreenOffHook(appCtx)
        refreshNowAndScheduleNext(appCtx, forceRepostForLockScreen = (safeMode == "shade_and_lockscreen"))
    }

    fun stopServiceIfRunning(context: Context) {
        try {
            context.applicationContext.stopService(Intent(context.applicationContext, LiveLessonForegroundService::class.java))
        } catch (_: Throwable) {}
    }

    fun startOrUpdateService(context: Context, forceRepost: Boolean = false) {
        val appCtx = context.applicationContext
        try {
            val svcIntent = Intent(appCtx, LiveLessonForegroundService::class.java).apply {
                putExtra("forceRepost", forceRepost)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                appCtx.startForegroundService(svcIntent)
            } else {
                appCtx.startService(svcIntent)
            }
        } catch (_: Throwable) {
            // Fallback if Android 12+ blocks background FGS start
        }
    }

    fun cancelAll(context: Context) {
        val appCtx = context.applicationContext
        stopServiceIfRunning(appCtx)
        try {
            val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.cancel(NOTIF_ID)
            nm?.cancel(NOTIF_ID_ALT)
        } catch (_: Throwable) {}
        try {
            val am = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            val intent = Intent(appCtx, VnEduAlarmReceiver::class.java).apply {
                action = ACTION_REFRESH_LIVE_LESSON
            }
            val flags = PendingIntent.FLAG_NO_CREATE or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val pi = PendingIntent.getBroadcast(appCtx, NOTIF_ID, intent, flags)
            if (pi != null) {
                am?.cancel(pi)
                pi.cancel()
            }
        } catch (_: Throwable) {}
    }

    private fun scheduleNextRefresh(appCtx: Context, triggerAtMs: Long) {
        val safeTrigger = maxOf(triggerAtMs, System.currentTimeMillis() + 30_000L)
        try {
            val am = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val intent = Intent(appCtx, VnEduAlarmReceiver::class.java).apply {
                action = ACTION_REFRESH_LIVE_LESSON
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val pi = PendingIntent.getBroadcast(appCtx, NOTIF_ID, intent, flags)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, safeTrigger, pi)
                } else {
                    am.setExact(AlarmManager.RTC_WAKEUP, safeTrigger, pi)
                }
            } catch (_: SecurityException) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, safeTrigger, pi)
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, safeTrigger, pi)
                }
            }
        } catch (_: Throwable) {}
    }

    private fun ensureChannels(nm: NotificationManager) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try { nm.deleteNotificationChannel(LEGACY_CHANNEL_ID_1) } catch (_: Throwable) {}
            try { nm.deleteNotificationChannel(LEGACY_CHANNEL_ID_2) } catch (_: Throwable) {}
            try { nm.deleteNotificationChannel(LEGACY_CHANNEL_ID_3) } catch (_: Throwable) {}
            val chLock = NotificationChannel(
                CHANNEL_ID_LOCKSCREEN,
                "Tiết dạy đang/sắp tới (Màn hình khóa)",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Hiển thị nhanh tiết đang dạy hoặc sắp tới trên thanh thông báo & màn hình khóa"
                setSound(null, null)
                enableVibration(false)
                enableLights(true)
                setShowBadge(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            nm.createNotificationChannel(chLock)

            val chShade = NotificationChannel(
                CHANNEL_ID_SHADE,
                "Tiết dạy đang/sắp tới (Chỉ thanh thông báo)",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Hiển thị nhanh tiết đang dạy hoặc sắp tới trên thanh thông báo (ẩn ngoài màn hình khóa)"
                setSound(null, null)
                enableVibration(false)
                enableLights(false)
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_SECRET
            }
            nm.createNotificationChannel(chShade)
        }
    }

    fun refreshNowAndScheduleNext(context: Context, forceRepostForLockScreen: Boolean = false) {
        val appCtx = context.applicationContext
        val prefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val enabled = prefs.getBoolean("enabled", true)
        val displayMode = prefs.getString("displayMode", if (enabled) "shade_and_lockscreen" else "off") ?: "shade_and_lockscreen"
        val rawJson = prefs.getString("scheduleJson", "") ?: ""
        if (!enabled || displayMode == "off" || rawJson.isBlank()) {
            cancelAll(appCtx)
            return
        }

        val allItems = mutableListOf<LessonItem>()
        try {
            val arr = JSONArray(rawJson)
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                allItems.add(
                    LessonItem(
                        date = o.optString("date", "").trim(),
                        thuNum = o.optInt("thuNum", 0),
                        thuLabel = o.optString("thuLabel", "").trim(),
                        buoi = o.optString("buoi", "1").trim(),
                        tiet = o.optInt("tiet", 1),
                        startMin = o.optInt("startMin", 420),
                        endMin = o.optInt("endMin", 465),
                        startLabel = o.optString("startLabel", "07:00").trim(),
                        endLabel = o.optString("endLabel", "07:45").trim(),
                        lop = o.optString("lop", "").trim(),
                        mon = o.optString("mon", "").trim(),
                        ppct = o.optString("ppct", "").trim(),
                        tenBai = o.optString("tenBai", "").trim(),
                        ghiChu = o.optString("ghiChu", "").trim(),
                        daKy = o.optBoolean("daKy", false),
                    )
                )
            }
        } catch (_: Throwable) {
            return
        }

        if (allItems.isEmpty()) {
            cancelAll(appCtx)
            return
        }

        val cal = Calendar.getInstance()
        val day = cal.get(Calendar.DAY_OF_MONTH)
        val month = cal.get(Calendar.MONTH) + 1
        val year = cal.get(Calendar.YEAR)
        val todayStr = String.format(Locale.US, "%02d/%02d/%04d", day, month, year)
        val todayShort = String.format(Locale.US, "%02d/%02d", day, month)
        val dow = cal.get(Calendar.DAY_OF_WEEK)
        val todayThu = if (dow == Calendar.SUNDAY) 8 else dow
        val todayThuLabel = if (todayThu == 8) "Chủ nhật" else "Thứ $todayThu"
        val nowMin = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)

        val exactToday = allItems.filter { it.date == todayStr }
        val rawToday = if (exactToday.isNotEmpty()) {
            exactToday
        } else {
            allItems.filter { it.date.isEmpty() && it.thuNum == todayThu }
        }

        val seenKeys = HashSet<String>()
        val todayLessons = rawToday
            .sortedBy { it.startMin }
            .filter {
                val k = "${it.buoi}_${it.tiet}_${it.lop}_${it.mon}"
                seenKeys.add(k)
            }

        val current = todayLessons.firstOrNull { nowMin >= it.startMin && nowMin < it.endMin }
        val next = todayLessons.firstOrNull { it.startMin > nowMin }

        val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        ensureChannels(nm)

        if (current == null && next == null) {
            stopServiceIfRunning(appCtx)
            try {
                nm.cancel(NOTIF_ID)
                nm.cancel(NOTIF_ID_ALT)
            } catch (_: Throwable) {}
            val tomorrow = Calendar.getInstance().apply {
                add(Calendar.DAY_OF_YEAR, 1)
                set(Calendar.HOUR_OF_DAY, 5)
                set(Calendar.MINUTE, 30)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            scheduleNextRefresh(appCtx, tomorrow.timeInMillis)
            return
        }

        fun compactSubject(raw: String): String {
            val s = raw.trim()
            if (s.isEmpty()) return ""
            val low = s.lowercase(Locale.ROOT)
            return when {
                low.contains("trải nghiệm") -> "HĐTN-HN"
                low.contains("khoa học tự nhiên") -> "KHTN"
                low.contains("lịch sử") && low.contains("địa") -> "LS&ĐL"
                low.contains("giáo dục công dân") -> "GDCD"
                low.contains("giáo dục thể chất") -> "GDTC"
                low.contains("giáo dục địa phương") -> "GDĐP"
                low.contains("kinh tế") && low.contains("pháp luật") -> "GDKT&PL"
                low.contains("quốc phòng") -> "GDQP-AN"
                s.length > 18 -> s.take(17) + "…"
                else -> s
            }
        }

        // Vibrant mid-tone palette legible on both HyperOS dark glass and light notification cards
        val colorSignedText = Color.parseColor("#22C55E")
        val colorDoneIcon = Color.parseColor("#22C55E")
        val colorCurrentIcon = Color.parseColor("#29B6F6")
        val colorNextIcon = Color.parseColor("#F59E0B")
        val colorUpcomingIcon = Color.parseColor("#94A3B8")

        val focus = current ?: next!!
        val monFocusShort = compactSubject(focus.mon)
        val metaFocus = listOf("T${focus.tiet}", focus.lop, monFocusShort).filter { it.isNotEmpty() }.joinToString(" • ")

        val leadText = if (current != null) "● Đang dạy:" else "→ ${next!!.startLabel}:"
        val leadColor = if (current != null) colorCurrentIcon else colorNextIcon
        val plainTitle = "$leadText $metaFocus"

        val bodyText = if (focus.tenBai.isNotEmpty()) {
            focus.tenBai
        } else if (current != null) {
            "Đang dạy môn ${focus.mon} • Lớp ${focus.lop}"
        } else {
            "Chuẩn bị vào tiết ${focus.tiet} • Lớp ${focus.lop}"
        }

        val plainShortContent = if (focus.ppct.isNotEmpty()) {
            "[PPCT ${focus.ppct}] $bodyText"
        } else {
            bodyText
        }

        val subText = if (current != null) {
            if (next != null) {
                val nb = if (next.buoi == "2") "C" else "S"
                "Tiếp: ${nb}${next.tiet} ${next.lop} (${next.startLabel})"
            } else {
                "Tiết cuối hôm nay"
            }
        } else {
            val diff = (next!!.startMin - nowMin).coerceAtLeast(1)
            val diffTxt = if (diff >= 60) {
                val h = diff / 60
                val m = diff % 60
                if (m > 0) "${h}g${m}p" else "${h}g"
            } else {
                "${diff}p"
            }
            "Còn $diffTxt • ${todayLessons.size} tiết hôm nay"
        }

        val morningLessons = todayLessons.filter { it.buoi != "2" }
        val afternoonLessons = todayLessons.filter { it.buoi == "2" }

        val expandedTitle = "📅 TKB $todayThuLabel, $todayShort (${todayLessons.size} tiết)"

        fun buildCollapsedRv(): RemoteViews? {
            return try {
                val rv = RemoteViews(appCtx.packageName, R.layout.layout_live_lesson_collapsed)
                rv.setTextViewText(R.id.tv_live_status_lead, leadText)
                rv.setTextColor(R.id.tv_live_status_lead, leadColor)
                rv.setTextViewText(R.id.tv_live_title_meta, metaFocus)
                if (current != null) {
                    rv.setTextColor(R.id.tv_live_title_meta, colorCurrentIcon)
                }
                if (focus.ppct.isNotEmpty()) {
                    rv.setViewVisibility(R.id.tv_live_ppct_badge, View.VISIBLE)
                    rv.setTextViewText(R.id.tv_live_ppct_badge, focus.ppct)
                } else {
                    rv.setViewVisibility(R.id.tv_live_ppct_badge, View.GONE)
                }
                rv.setTextViewText(R.id.tv_live_body_text, bodyText)
                rv
            } catch (_: Throwable) {
                null
            }
        }

        fun buildExpandedRv(): RemoteViews? {
            return try {
                val rv = RemoteViews(appCtx.packageName, R.layout.layout_live_lesson_expanded)
                rv.setTextViewText(R.id.tv_live_expanded_title, expandedTitle)
                rv.removeAllViews(R.id.ll_live_schedule_rows)

                fun addSession(header: String, list: List<LessonItem>) {
                    if (list.isEmpty()) return
                    val hdrRv = RemoteViews(appCtx.packageName, R.layout.layout_live_lesson_session_header)
                    hdrRv.setTextViewText(R.id.tv_live_session_header, "$header (${list.size} tiết):")
                    rv.addView(R.id.ll_live_schedule_rows, hdrRv)

                    for (item in list) {
                        val isCurrent = current != null && item === current
                        val isNext = next != null && item === next
                        val isDone = nowMin >= item.endMin
                        val iconChar: String
                        val iconColor: Int
                        when {
                            isCurrent -> {
                                iconChar = "▸"
                                iconColor = colorCurrentIcon
                            }
                            isNext -> {
                                iconChar = "→"
                                iconColor = colorNextIcon
                            }
                            isDone -> {
                                iconChar = "✓"
                                iconColor = colorDoneIcon
                            }
                            else -> {
                                iconChar = "•"
                                iconColor = colorUpcomingIcon
                            }
                        }
                        val monShort = compactSubject(item.mon)
                        val rowText = buildString {
                            append("T").append(item.tiet)
                                .append(" (").append(item.startLabel).append("–").append(item.endLabel).append(") ")
                                .append(item.lop)
                            if (monShort.isNotEmpty()) append(" • ").append(monShort)
                            if (isCurrent) append(" [ĐANG DẠY]")
                        }
                        val rowRv = RemoteViews(appCtx.packageName, R.layout.layout_live_lesson_row)
                        rowRv.setTextViewText(R.id.tv_live_row_icon, iconChar)
                        rowRv.setTextColor(R.id.tv_live_row_icon, iconColor)
                        rowRv.setTextViewText(R.id.tv_live_row_text, rowText)
                        if (item.daKy) {
                            rowRv.setTextColor(R.id.tv_live_row_text, colorSignedText)
                        } else if (isCurrent) {
                            rowRv.setTextColor(R.id.tv_live_row_text, colorCurrentIcon)
                        }
                        rv.addView(R.id.ll_live_schedule_rows, rowRv)
                    }
                }

                addSession("☀️ BUỔI SÁNG", morningLessons)
                addSession("🌤️ BUỔI CHIỀU", afternoonLessons)
                rv
            } catch (_: Throwable) {
                null
            }
        }

        val collapsedRv = buildCollapsedRv()
        val expandedRv = buildExpandedRv()

        val launchIntent = Intent(appCtx, MainActivity::class.java).apply {
            action = "vn.dnt.vnedutools.OPEN_TIMETABLE"
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("open_tab", "timetable")
        }
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val contentPi = PendingIntent.getActivity(appCtx, NOTIF_ID, launchIntent, piFlags)

        val iconRes = appCtx.resources.getIdentifier("ic_launcher", "mipmap", appCtx.packageName)
            .takeIf { it != 0 } ?: android.R.drawable.ic_lock_idle_alarm

        fun applyCustomOrFallback(b: NotificationCompat.Builder): NotificationCompat.Builder {
            if (collapsedRv != null && expandedRv != null) {
                b.setStyle(NotificationCompat.DecoratedCustomViewStyle())
                    .setCustomContentView(collapsedRv)
                    .setCustomBigContentView(expandedRv)
            } else {
                val fallbackSb = StringBuilder()
                for (item in todayLessons) {
                    if (fallbackSb.isNotEmpty()) fallbackSb.append("\n")
                    fallbackSb.append("T").append(item.tiet).append(" (").append(item.startLabel).append("–").append(item.endLabel).append(") ").append(item.lop)
                }
                b.setStyle(
                    NotificationCompat.BigTextStyle()
                        .setBigContentTitle(expandedTitle)
                        .bigText(fallbackSb.toString())
                        .setSummaryText("TKB hôm nay (${todayLessons.size} tiết)")
                )
            }
            return b
        }

        val showOnLockScreen = displayMode != "shade_only"
        val activeChannelId = if (showOnLockScreen) CHANNEL_ID_LOCKSCREEN else CHANNEL_ID_SHADE

        // Keep a stable `when` timestamp per day so Android/HyperOS never bumps or jumps this notification
        val savedAnchorDay = prefs.getString("anchorDay", "") ?: ""
        val anchorWhenMs = if (savedAnchorDay == todayStr) {
            prefs.getLong("anchorWhenMs", System.currentTimeMillis())
        } else {
            val nowMs = System.currentTimeMillis()
            prefs.edit().putString("anchorDay", todayStr).putLong("anchorWhenMs", nowMs).apply()
            nowMs
        }

        val notif = if (showOnLockScreen) {
            // ForegroundService + CATEGORY_STATUS + VISIBILITY_PUBLIC with stable timestamp & setOnlyAlertOnce(true)
            val publicNotif = applyCustomOrFallback(
                NotificationCompat.Builder(appCtx, activeChannelId)
                    .setSmallIcon(iconRes)
                    .setContentTitle(plainTitle)
                    .setContentText(plainShortContent)
                    .setSubText(subText)
                    .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                    .setCategory(NotificationCompat.CATEGORY_STATUS)
                    .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                    .setOngoing(true)
                    .setAutoCancel(false)
                    .setOnlyAlertOnce(true)
                    .setSilent(true)
                    .setShowWhen(false)
                    .setWhen(anchorWhenMs)
                    .setContentIntent(contentPi)
            ).build()

            applyCustomOrFallback(
                NotificationCompat.Builder(appCtx, activeChannelId)
                    .setSmallIcon(iconRes)
                    .setContentTitle(plainTitle)
                    .setContentText(plainShortContent)
                    .setSubText(subText)
                    .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                    .setCategory(NotificationCompat.CATEGORY_STATUS)
                    .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                    .setPublicVersion(publicNotif)
                    .setOngoing(true)
                    .setAutoCancel(false)
                    .setOnlyAlertOnce(true)
                    .setSilent(true)
                    .setShowWhen(false)
                    .setWhen(anchorWhenMs)
                    .setContentIntent(contentPi)
            ).build()
        } else {
            applyCustomOrFallback(
                NotificationCompat.Builder(appCtx, activeChannelId)
                    .setSmallIcon(iconRes)
                    .setContentTitle(plainTitle)
                    .setContentText(plainShortContent)
                    .setSubText(subText)
                    .setPriority(NotificationCompat.PRIORITY_LOW)
                    .setCategory(NotificationCompat.CATEGORY_STATUS)
                    .setVisibility(NotificationCompat.VISIBILITY_SECRET)
                    .setOngoing(true)
                    .setAutoCancel(false)
                    .setOnlyAlertOnce(true)
                    .setSilent(true)
                    .setShowWhen(false)
                    .setWhen(anchorWhenMs)
                    .setContentIntent(contentPi)
            ).build()
        }

        lastBuiltNotif = notif
        if (showOnLockScreen) {
            try { nm.cancel(NOTIF_ID_ALT) } catch (_: Throwable) {}
            startOrUpdateService(appCtx, false)
            try { nm.notify(NOTIF_ID, notif) } catch (_: Throwable) {}
        } else {
            stopServiceIfRunning(appCtx)
            try { nm.cancel(NOTIF_ID_ALT) } catch (_: Throwable) {}
            try { nm.notify(NOTIF_ID, notif) } catch (_: Throwable) {}
        }

        // Schedule exact next transition
        val nextWakeMin = if (current != null) {
            current.endMin
        } else {
            val diff = next!!.startMin - nowMin
            if (diff > 15) next.startMin - 15 else next.startMin
        }
        val wakeCal = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, (nextWakeMin / 60).coerceIn(0, 23))
            set(Calendar.MINUTE, (nextWakeMin % 60).coerceIn(0, 59))
            set(Calendar.SECOND, 2)
            set(Calendar.MILLISECOND, 0)
            if (timeInMillis <= System.currentTimeMillis() + 15_000L) {
                add(Calendar.MINUTE, 1)
            }
        }
        scheduleNextRefresh(appCtx, wakeCal.timeInMillis)
    }
}
