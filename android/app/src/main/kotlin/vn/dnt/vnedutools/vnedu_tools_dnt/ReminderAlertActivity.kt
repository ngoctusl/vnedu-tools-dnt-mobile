package vn.dnt.vnedutools.vnedu_tools_dnt

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class ReminderAlertActivity : Activity() {

    companion object {
        @Volatile
        var isShowing: Boolean = false
        private var currentRef: java.lang.ref.WeakReference<ReminderAlertActivity>? = null

        fun finishIfShowing() {
            val act = currentRef?.get() ?: return
            try {
                act.runOnUiThread {
                    try { act.finish() } catch (_: Throwable) {}
                }
            } catch (_: Throwable) {}
        }
    }

    private var alarmId: Int = -1
    private var lastIntent: Intent? = null
    private var titleView: TextView? = null
    private var bodyView: TextView? = null
    private var badgeView: TextView? = null
    private var clockView: TextView? = null
    private var snoozeBtn: Button? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
            try {
                val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                km?.requestDismissKeyguard(this, null)
            } catch (_: Throwable) {}
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                    WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        val dm = resources.displayMetrics
        val dp = dm.density
        fun Int.dp() = (this * dp).toInt()
        val isLand = resources.configuration.orientation == android.content.res.Configuration.ORIENTATION_LANDSCAPE || dm.widthPixels > dm.heightPixels

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(Color.parseColor("#0B1120"))
            if (isLand) setPadding(20.dp(), 12.dp(), 20.dp(), 12.dp())
            else setPadding(20.dp(), 28.dp(), 20.dp(), 24.dp())
        }

        val scrollWrap = android.widget.ScrollView(this).apply {
            isFillViewport = true
            isVerticalScrollBarEnabled = false
        }
        val scrollInner = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
        }

        val card = LinearLayout(this).apply {
            orientation = if (isLand) LinearLayout.HORIZONTAL else LinearLayout.VERTICAL
            gravity = if (isLand) Gravity.CENTER_VERTICAL else Gravity.CENTER_HORIZONTAL
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#162033"))
                cornerRadius = (if (isLand) 18f else 24f) * dp
                setStroke(2.dp(), Color.parseColor("#F59E0B"))
            }
            if (isLand) setPadding(18.dp(), 14.dp(), 18.dp(), 14.dp())
            else setPadding(20.dp(), 22.dp(), 20.dp(), 20.dp())
        }

        val infoCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = if (isLand) Gravity.START else Gravity.CENTER_HORIZONTAL
        }

        if (isLand) {
            val topRow = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(0, 0, 0, 6.dp())
            }
            topRow.addView(TextView(this).apply {
                text = "🔔 NHẮC THÔNG BÁO  •  "
                textSize = 13.5f
                setTypeface(null, Typeface.BOLD)
                setTextColor(Color.parseColor("#FBBF24"))
            })
            clockView = TextView(this).apply {
                textSize = 18f
                setTypeface(null, Typeface.BOLD)
                setTextColor(Color.WHITE)
            }
            topRow.addView(clockView)
            infoCol.addView(topRow)
        } else {
            val iconView = TextView(this).apply {
                text = "🔔"
                textSize = 42f
                gravity = Gravity.CENTER
            }
            infoCol.addView(iconView)

            val headerView = TextView(this).apply {
                text = "NHẮC THÔNG BÁO"
                textSize = 13.5f
                setTypeface(null, Typeface.BOLD)
                setTextColor(Color.parseColor("#FBBF24"))
                letterSpacing = 0.08f
                gravity = Gravity.CENTER
                setPadding(0, 6.dp(), 0, 2.dp())
            }
            infoCol.addView(headerView)

            clockView = TextView(this).apply {
                textSize = 38f
                setTypeface(null, Typeface.BOLD)
                setTextColor(Color.WHITE)
                gravity = Gravity.CENTER
            }
            infoCol.addView(clockView)
        }

        badgeView = TextView(this).apply {
            textSize = if (isLand) 11.5f else 12.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#FDE68A"))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#451A03"))
                cornerRadius = 999f * dp
            }
            setPadding(12.dp(), 4.dp(), 12.dp(), 4.dp())
        }
        val badgeLp = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply {
            topMargin = if (isLand) 0 else 6.dp()
            bottomMargin = if (isLand) 8.dp() else 12.dp()
        }
        infoCol.addView(badgeView, badgeLp)

        titleView = TextView(this).apply {
            textSize = if (isLand) 17f else 19f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#F8FAFC"))
            gravity = if (isLand) Gravity.START else Gravity.CENTER
            setPadding(0, 2.dp(), 0, if (isLand) 6.dp() else 8.dp())
        }
        infoCol.addView(titleView)

        bodyView = TextView(this).apply {
            textSize = if (isLand) 13.5f else 14.5f
            setTextColor(Color.parseColor("#CBD5E1"))
            gravity = if (isLand) Gravity.START else Gravity.CENTER
            setLineSpacing(3f * dp, 1f)
            setPadding(if (isLand) 0 else 4.dp(), 0, if (isLand) 0 else 4.dp(), if (isLand) 0 else 18.dp())
        }
        infoCol.addView(bodyView)

        val btnCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
        }

        val ackBtn = Button(this).apply {
            text = if (isLand) "✅  ĐÃ NHẬN — TẮT NHẮC" else "✅  ĐÃ NHẬN — TẮT NHẮC THÔNG BÁO"
            textSize = if (isLand) 14f else 15f
            isAllCaps = false
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.WHITE)
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#059669"))
                cornerRadius = 14f * dp
            }
            setPadding(14.dp(), if (isLand) 12.dp() else 14.dp(), 14.dp(), if (isLand) 12.dp() else 14.dp())
            setOnClickListener {
                acknowledgeAndClose()
            }
        }
        val btnLp = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply {
            bottomMargin = 10.dp()
        }
        btnCol.addView(ackBtn, btnLp)

        snoozeBtn = Button(this).apply {
            text = "⏰  Ẩn tạm (vẫn nhắc lại nếu chưa tắt)"
            textSize = if (isLand) 13f else 13.5f
            isAllCaps = false
            setTextColor(Color.parseColor("#CBD5E1"))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#1E293B"))
                cornerRadius = 14f * dp
                setStroke(1.dp(), Color.parseColor("#475569"))
            }
            setPadding(12.dp(), if (isLand) 10.dp() else 12.dp(), 12.dp(), if (isLand) 10.dp() else 12.dp())
            setOnClickListener {
                snoozeAndClose()
            }
        }
        btnCol.addView(
            snoozeBtn,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )

        if (isLand) {
            card.addView(infoCol, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1.15f))
            card.addView(btnCol, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 0.85f).apply {
                leftMargin = 16.dp()
            })
        } else {
            card.addView(infoCol, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ))
            card.addView(btnCol, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ))
        }

        scrollInner.addView(
            card,
            LinearLayout.LayoutParams(
                if (isLand) minOf(dm.widthPixels - 40.dp(), 680.dp()) else LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )
        scrollWrap.addView(
            scrollInner,
            android.widget.FrameLayout.LayoutParams(
                android.widget.FrameLayout.LayoutParams.MATCH_PARENT,
                android.widget.FrameLayout.LayoutParams.WRAP_CONTENT
            )
        )
        root.addView(
            scrollWrap,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.MATCH_PARENT
            )
        )
        setContentView(root)
        bindIntent(intent)
    }

    override fun onNewIntent(intent: Intent?) {
        super.onNewIntent(intent)
        if (intent != null) {
            setIntent(intent)
            bindIntent(intent)
        }
    }

    private fun bindIntent(intent: Intent) {
        lastIntent = intent
        alarmId = intent.getIntExtra("id", -1)
        val title = intent.getStringExtra("title") ?: "Nhắc thông báo"
        val body = intent.getStringExtra("body") ?: "Vui lòng bấm Đã nhận để tắt nhắc thông báo."
        val repeatStep = intent.getIntExtra("repeatStep", 1).coerceAtLeast(1)
        val repeatMax = intent.getIntExtra("repeatMaxCount", 0)
        val repeatInterval = intent.getIntExtra("repeatIntervalMinutes", 0)
        val deadlineAtMs = intent.getLongExtra("deadlineAtMs", 0L)
        val isRepeating = intent.getBooleanExtra("isRepeating", false)

        clockView?.text = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date())
        titleView?.text = title
        bodyView?.text = body
        val deadlineStr = if (deadlineAtMs > 0L) {
            SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(deadlineAtMs))
        } else ""
        if (isRepeating && deadlineStr.isNotEmpty()) {
            badgeView?.text = "Nhắc lần $repeatStep • Lặp mỗi ${repeatInterval}p tới $deadlineStr"
            snoozeBtn?.text = "⏰  Nhắc lại sau $repeatInterval phút"
        } else if (isRepeating && repeatMax > 1) {
            badgeView?.text = "Nhắc lần $repeatStep / $repeatMax • Lặp mỗi $repeatInterval phút"
            snoozeBtn?.text = "⏰  Nhắc lại sau $repeatInterval phút"
        } else {
            badgeView?.text = "Bấm Đã nhận để tắt nhắc thông báo"
            snoozeBtn?.text = "Đóng tạm thời"
        }
    }

    override fun onResume() {
        super.onResume()
        isShowing = true
        currentRef = java.lang.ref.WeakReference(this)
        VnEduAlarmReceiver.dismissOverlayAlert(applicationContext)
    }

    override fun onPause() {
        isShowing = false
        super.onPause()
    }

    override fun onDestroy() {
        isShowing = false
        if (currentRef?.get() === this) currentRef = null
        super.onDestroy()
    }

    private fun snoozeAndClose() {
        try {
            val srcIntent = lastIntent ?: intent
            val isRepeating = srcIntent?.getBooleanExtra("isRepeating", false) ?: false
            val interval = srcIntent?.getIntExtra("repeatIntervalMinutes", 0) ?: 0
            val rawTitle = srcIntent?.getStringExtra("rawTitle") ?: srcIntent?.getStringExtra("title") ?: "Nhắc thông báo"
            val rawBody = srcIntent?.getStringExtra("rawBody") ?: srcIntent?.getStringExtra("body") ?: ""
            val rawVoice = srcIntent?.getStringExtra("rawVoiceText") ?: ""
            val alertMode = srcIntent?.getStringExtra("alertMode") ?: "sound_vibrate"
            val vol = srcIntent?.getIntExtra("volumePercent", 100) ?: 100
            val repeatMax = srcIntent?.getIntExtra("repeatMaxCount", 0) ?: 0
            val repeatStep = srcIntent?.getIntExtra("repeatStep", 1) ?: 1
            val deadlineAtMs = srcIntent?.getLongExtra("deadlineAtMs", 0L) ?: 0L
            val alertsPerMilestone = (srcIntent?.getIntExtra("alertsPerMilestone", 1) ?: 1).coerceIn(1, 10)
            val firstMs = srcIntent?.getLongExtra("firstTriggerAtMs", System.currentTimeMillis()) ?: System.currentTimeMillis()
            if (isRepeating && interval > 0) {
                VnEduAlarmReceiver.snoozeAlarmNow(
                    appCtx = applicationContext,
                    snoozeId = alarmId,
                    rawTitle = rawTitle,
                    rawBody = rawBody,
                    rawVoiceText = rawVoice,
                    alertMode = alertMode,
                    volumePercent = vol,
                    showNotification = true,
                    repeatIntervalMinutes = interval,
                    repeatMaxCount = repeatMax,
                    repeatStep = repeatStep,
                    firstTriggerAtMs = firstMs,
                    deadlineAtMs = deadlineAtMs,
                    alertsPerMilestone = alertsPerMilestone,
                )
            } else {
                VnEduAlarmReceiver.stopAllActiveAlerts(applicationContext)
                VnEduAlarmReceiver.postPendingAckNotification(
                    appCtx = applicationContext,
                    id = alarmId,
                    title = rawTitle,
                    body = rawBody,
                    nextTriggerAtMs = 0L,
                    repeatStep = repeatStep,
                    repeatMaxCount = repeatMax,
                    repeatIntervalMinutes = interval,
                    isRepeating = false,
                    rawVoiceText = rawVoice,
                    alertMode = alertMode,
                    volumePercent = vol,
                    firstTriggerAtMs = firstMs,
                    deadlineAtMs = deadlineAtMs,
                    alertsPerMilestone = alertsPerMilestone,
                )
            }
        } catch (_: Throwable) {}
        finish()
    }

    private fun acknowledgeAndClose() {
        try {
            VnEduAlarmReceiver.acknowledgeAlarmNow(applicationContext, alarmId)
        } catch (_: Throwable) {}
        finish()
    }
}
