package vn.dnt.vnedutools.vnedu_tools_dnt

import android.app.ActivityOptions
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.view.ScaleGestureDetector
import android.view.Surface
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import java.text.SimpleDateFormat
import java.util.Date
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.audiofx.DynamicsProcessing
import android.media.audiofx.LoudnessEnhancer
import java.io.File
import java.io.RandomAccessFile
import kotlin.math.log10
import kotlin.math.abs
import kotlin.math.tanh
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import androidx.core.app.NotificationCompat
import org.json.JSONObject
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean

class VnEduAlarmReceiver : BroadcastReceiver() {

    private fun rescheduleSavedAlarms(appCtx: Context) {
        try {
            VnEduBgWorker.ensureScheduled(appCtx)
        } catch (_: Throwable) {}
        try {
            val prefs = appCtx.getSharedPreferences("dnt_native_alarms", Context.MODE_PRIVATE)
            val ids = (prefs.getStringSet("ids", emptySet()) ?: emptySet()).toMutableSet()
            if (ids.isEmpty()) return
            val am = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val now = System.currentTimeMillis()
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val keptIds = mutableSetOf<String>()
            val ed = prefs.edit()
            for (idStr in ids) {
                val raw = prefs.getString("alarm_$idStr", null) ?: continue
                try {
                    val obj = JSONObject(raw)
                    val id = obj.optInt("id", idStr.toIntOrNull() ?: continue)
                    val triggerAtMs = obj.optLong("triggerAtMs", 0L)
                    if (triggerAtMs <= now) {
                        ed.remove("alarm_$idStr")
                        continue
                    }
                    val intent = Intent(appCtx, VnEduAlarmReceiver::class.java).apply {
                        putExtra("id", id)
                        putExtra("title", obj.optString("title", "Chuẩn bị vào tiết"))
                        putExtra("body", obj.optString("body", ""))
                        putExtra("voiceText", obj.optString("voiceText", ""))
                        putExtra("alertMode", obj.optString("alertMode", "sound_vibrate"))
                        putExtra("volumePercent", obj.optInt("volumePercent", 100).coerceIn(0, 500))
                        putExtra("showNotification", obj.optBoolean("showNotification", true))
                        putExtra("autoDismiss", obj.optBoolean("autoDismiss", true))
                        putExtra("repeatIntervalMinutes", obj.optInt("repeatIntervalMinutes", 0))
                        putExtra("repeatMaxCount", obj.optInt("repeatMaxCount", 0))
                        putExtra("deadlineAtMs", obj.optLong("deadlineAtMs", 0L))
                        putExtra("alertsPerMilestone", obj.optInt("alertsPerMilestone", 1).coerceIn(1, 10))
                        putExtra("repeatStep", obj.optInt("repeatStep", 1))
                        putExtra("requireAck", obj.optBoolean("requireAck", false))
                        putExtra("firstTriggerAtMs", obj.optLong("firstTriggerAtMs", triggerAtMs))
                    }
                    val pi = PendingIntent.getBroadcast(appCtx, id, intent, flags)
                    try {
                        val showIntent = appCtx.packageManager.getLaunchIntentForPackage(appCtx.packageName)
                            ?: Intent(appCtx, MainActivity::class.java)
                        val showPi = PendingIntent.getActivity(appCtx, 0, showIntent, flags)
                        am.setAlarmClock(AlarmManager.AlarmClockInfo(triggerAtMs, showPi), pi)
                    } catch (_: SecurityException) {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                            } else {
                                am.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                            }
                        } catch (_: Throwable) {}
                    }
                    keptIds.add(idStr)
                } catch (_: Throwable) {}
            }
            ed.putStringSet("ids", keptIds).apply()
        } catch (_: Throwable) {}
    }

    companion object {
        const val ACTION_ACK_ALARM = "vn.dnt.vnedutools.ACTION_ACK_ALARM"
        const val ACTION_SNOOZE_ALARM = "vn.dnt.vnedutools.ACTION_SNOOZE_ALARM"
        @Volatile
        private var activeMediaPlayer: MediaPlayer? = null
        @Volatile
        private var activeRingtone: android.media.Ringtone? = null
        @Volatile
        private var activeTts: TextToSpeech? = null
        @Volatile
        private var activeOverlayView: View? = null
        @Volatile
        private var activeLoopHandler: Handler? = null
        @Volatile
        private var activeLoopStopper: Runnable? = null
        private val volumeLock = Any()
        @Volatile
        private var savedAlarmVolume: Int? = null
        @Volatile
        private var savedMusicVolume: Int? = null
        @Volatile
        private var activeMediaBoost: LoudnessEnhancer? = null
        @Volatile
        private var activeMediaDynamics: DynamicsProcessing? = null
        @Volatile
        private var activeGlobalBoost: LoudnessEnhancer? = null
        @Volatile
        private var activeTtsMediaPlayer: MediaPlayer? = null
        @Volatile
        private var activeTtsWavFile: File? = null

        fun computeBoostDb(percent: Int): Float {
            if (percent <= 100) return 0f
            // Mức tăng dải an toàn kiểu ViPER (100% -> 0 dB, 500% -> +9 dB clean gain, phần lớn độ to đến từ MBC + Presence EQ)
            val norm = ((percent - 100).toFloat() / 400f).coerceIn(0f, 1f)
            return (norm * 9f).coerceIn(0f, 9f)
        }

        fun computeBoostGainMb(percent: Int): Int {
            if (percent <= 100) return 0
            return (computeBoostDb(percent) * 100f).toInt().coerceIn(0, 900)
        }

        fun boostWavFileInPlace(wavFile: File, rawPercent: Int): Boolean {
            val pct = rawPercent.coerceIn(100, 500)
            if (pct <= 100 || !wavFile.exists() || wavFile.length() < 44L) return false
            // Chuỗi 4 tầng kiểu ViPER/Mastering: High-Pass 220Hz + Presence + RMS Compressor mượt + Soft Limiter -0.8 dBFS (to rõ, không vỡ tiếng)
            val scale = ((pct - 100).toDouble() / 400.0).coerceIn(0.0, 1.0)
            return try {
                RandomAccessFile(wavFile, "rw").use { raf ->
                    val len = raf.length()
                    if (len < 44L) return false
                    val hdr = ByteArray(minOf(len.toInt(), 512))
                    raf.seek(0)
                    raf.readFully(hdr)
                    // Đọc sampleRate từ header WAV (offset 24..27)
                    val sampleRate = ((hdr[24].toInt() and 0xFF) or
                        ((hdr[25].toInt() and 0xFF) shl 8) or
                        ((hdr[26].toInt() and 0xFF) shl 16) or
                        ((hdr[27].toInt() and 0xFF) shl 24)).coerceIn(8000, 48000)
                    var dataOffset = -1
                    var dataSize = 0
                    var pos = 12
                    while (pos + 8 <= hdr.size) {
                        val isData = hdr[pos] == 'd'.code.toByte() &&
                            hdr[pos + 1] == 'a'.code.toByte() &&
                            hdr[pos + 2] == 't'.code.toByte() &&
                            hdr[pos + 3] == 'a'.code.toByte()
                        val sz = (hdr[pos + 4].toInt() and 0xFF) or
                            ((hdr[pos + 5].toInt() and 0xFF) shl 8) or
                            ((hdr[pos + 6].toInt() and 0xFF) shl 16) or
                            ((hdr[pos + 7].toInt() and 0xFF) shl 24)
                        if (isData) {
                            dataOffset = pos + 8
                            dataSize = sz
                            break
                        }
                        pos += 8 + (if (sz > 0) sz else 0)
                        if (sz <= 0) break
                    }
                    if (dataOffset < 0) {
                        dataOffset = 44
                        dataSize = (len - 44L).toInt()
                    }
                    val totalBytes = minOf(dataSize.toLong(), len - dataOffset.toLong()).toInt()
                    if (totalBytes <= 2) return false
                    val buf = ByteArray(totalBytes)
                    raf.seek(dataOffset.toLong())
                    raf.readFully(buf)

                    // Tham số lọc High-Pass ~220Hz & Compressor Attack/Release mượt
                    val hpAlpha = (1.0 / (1.0 + (2.0 * Math.PI * 220.0 / sampleRate.toDouble()))).coerceIn(0.80, 0.98)
                    val attackCoeff = (1.0 - Math.exp(-1.0 / (sampleRate * 0.005))).coerceIn(0.001, 0.5)
                    val releaseCoeff = (1.0 - Math.exp(-1.0 / (sampleRate * 0.065))).coerceIn(0.0005, 0.2)
                    val compThresh = 0.22 - 0.10 * scale      // 0.22 -> 0.12
                    val compRatio = 2.5 + 3.0 * scale         // 2.5:1 -> 5.5:1
                    val makeupGain = 1.0 + 2.6 * scale        // 1.0x -> 3.6x (nâng đều thân giọng, không đẩy méo)
                    val presenceMix = 0.22 * scale            // nhấn nhẹ vùng 2-4 kHz cho rõ lời

                    var prevIn = 0.0
                    var prevHp = 0.0
                    var prevPre = 0.0
                    var env = 0.0
                    var i = 0
                    while (i + 1 < buf.size) {
                        val lo = buf[i].toInt() and 0xFF
                        val hi = buf[i + 1].toInt()
                        val x = ((hi shl 8) or lo).toShort().toDouble() / 32768.0

                        // 1. High-Pass 220Hz: cắt trầm gây rè màng loa điện thoại
                        val hp = hpAlpha * (prevHp + x - prevIn)
                        prevIn = x
                        prevHp = hp

                        // 2. Presence Emphasis nhẹ: tăng độ rõ vùng nhạy tai người
                        val pres = hp + presenceMix * (hp - prevPre)
                        prevPre = hp

                        // 3. Envelope-following Smooth Compressor (tăng độ lớn trung bình RMS, giữ sóng tròn)
                        val level = abs(pres)
                        env += (if (level > env) attackCoeff else releaseCoeff) * (level - env)
                        var compGain = 1.0
                        if (env > compThresh && env > 1e-6) {
                            val over = env / compThresh
                            val compressed = Math.pow(over, 1.0 / compRatio) * compThresh
                            compGain = compressed / env
                        }
                        val y = pres * compGain * makeupGain

                        // 4. True-Peak Transparent Limiter ở -0.8 dBFS (tuyến tính hoàn toàn tới 0.80, chỉ bo tròn cực đỉnh)
                        val ay = abs(y)
                        val limited = if (ay <= 0.80) {
                            y
                        } else {
                            val sgn = if (y >= 0.0) 1.0 else -1.0
                            sgn * (0.80 + 0.11 * tanh((ay - 0.80) / 0.11))
                        }

                        val outSample = (limited * 32767.0).toInt().coerceIn(-32767, 32767)
                        buf[i] = (outSample and 0xFF).toByte()
                        buf[i + 1] = ((outSample shr 8) and 0xFF).toByte()
                        i += 2
                    }
                    raf.seek(dataOffset.toLong())
                    raf.write(buf)
                }
                true
            } catch (_: Throwable) {
                false
            }
        }

        fun applyVolumeWithBackup(appCtx: Context, rawPercent: Int, includeMusic: Boolean = false) {
            val pct = rawPercent.coerceIn(0, 500)
            synchronized(volumeLock) {
                try {
                    val am = appCtx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
                    if (savedAlarmVolume == null) {
                        savedAlarmVolume = am.getStreamVolume(AudioManager.STREAM_ALARM)
                    }
                    if (includeMusic && savedMusicVolume == null) {
                        savedMusicVolume = am.getStreamVolume(AudioManager.STREAM_MUSIC)
                    }
                    if (pct <= 0) {
                        try { am.setStreamVolume(AudioManager.STREAM_ALARM, 0, 0) } catch (_: Throwable) {}
                        if (includeMusic) {
                            try { am.setStreamVolume(AudioManager.STREAM_MUSIC, 0, 0) } catch (_: Throwable) {}
                        }
                        releaseEnhancersLocked()
                        return
                    }
                    val hwPct = pct.coerceAtMost(100)
                    val maxAlarm = am.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                    val targetAlarm = ((maxAlarm * hwPct + 50) / 100).coerceIn(1, maxAlarm)
                    am.setStreamVolume(AudioManager.STREAM_ALARM, targetAlarm, 0)
                    if (includeMusic) {
                        val maxMusic = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        val targetMusic = ((maxMusic * hwPct + 50) / 100).coerceIn(1, maxMusic)
                        am.setStreamVolume(AudioManager.STREAM_MUSIC, targetMusic, 0)
                    }
                    val gainMb = computeBoostGainMb(pct)
                    releaseGlobalEnhancerLocked()
                    if (gainMb > 0 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
                        try {
                            val enh = LoudnessEnhancer(0)
                            enh.setTargetGain(gainMb)
                            enh.enabled = true
                            activeGlobalBoost = enh
                        } catch (_: Throwable) {}
                    }
                } catch (_: Throwable) {}
            }
        }

        fun attachMediaPlayerBoost(mp: MediaPlayer, rawPercent: Int) {
            val pct = rawPercent.coerceIn(0, 500)
            if (pct <= 100) {
                synchronized(volumeLock) { releaseMediaEnhancerLocked() }
                return
            }
            val scale = ((pct - 100).toFloat() / 400f).coerceIn(0f, 1f)
            val gainMb = computeBoostGainMb(pct)
            synchronized(volumeLock) {
                releaseMediaEnhancerLocked()
                val sid = try { mp.audioSessionId } catch (_: Throwable) { 0 }
                if (sid > 0 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    try {
                        // Chuỗi 4 tầng ViPER-style: PreEQ (5 băng) -> Multi-Band Compressor (3 băng) -> Master Limiter (-1 dBFS)
                        val dpCfg = DynamicsProcessing.Config.Builder(
                            DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                            1,
                            true, 5,   // PreEQ: cắt trầm 200Hz + đẩy Presence 1.8k-3.5kHz
                            true, 3,   // MBC: nén đa băng tần kiểu FET Compressor
                            false, 0,
                            true       // Master Limiter chặn trần -1 dBFS chống vỡ tiếng
                        ).build()
                        val dpFx = DynamicsProcessing(0, sid, dpCfg)
                        dpFx.setInputGainAllChannelsTo(4.0f * scale)

                        // Tầng 1 & 2: PreEQ (High-Pass + Presence EQ)
                        val preEq = DynamicsProcessing.Eq(true, true, 5)
                        preEq.setBand(0, DynamicsProcessing.EqBand(true, 200f, -12.0f * scale))
                        preEq.setBand(1, DynamicsProcessing.EqBand(true, 500f, -1.5f * scale))
                        preEq.setBand(2, DynamicsProcessing.EqBand(true, 1800f, 3.5f * scale))
                        preEq.setBand(3, DynamicsProcessing.EqBand(true, 3500f, 5.5f * scale))
                        preEq.setBand(4, DynamicsProcessing.EqBand(true, 8000f, 2.0f * scale))
                        dpFx.setPreEqAllChannelsTo(preEq)

                        // Tầng 3: Multi-Band Compressor (3 băng tần: Trầm / Trung-Giọng / Cao)
                        val mbc = DynamicsProcessing.Mbc(true, true, 3)
                        mbc.setBand(0, DynamicsProcessing.MbcBand(
                            true, 350f, 5.0f, 80.0f, 4.0f, -18.0f, 6.0f, -75.0f, 1.0f, 0.0f, 1.0f * scale
                        ))
                        mbc.setBand(1, DynamicsProcessing.MbcBand(
                            true, 3500f, 3.0f, 65.0f, 3.5f + 2.5f * scale, -22.0f - 6.0f * scale, 8.0f, -75.0f, 1.0f, 4.0f * scale, 8.0f * scale
                        ))
                        mbc.setBand(2, DynamicsProcessing.MbcBand(
                            true, 16000f, 2.0f, 50.0f, 4.0f, -20.0f - 4.0f * scale, 6.0f, -75.0f, 1.0f, 2.0f * scale, 5.0f * scale
                        ))
                        dpFx.setMbcAllChannelsTo(mbc)

                        // Tầng 4: Master Limiter chặn trần -1.0 dBFS (tuyệt đối không chạm 0 dBFS gây rè)
                        val limiter = DynamicsProcessing.Limiter(
                            true,
                            true,
                            0,
                            1.0f,
                            55.0f,
                            20.0f,
                            -1.0f,
                            3.0f * scale
                        )
                        dpFx.setLimiterAllChannelsTo(limiter)
                        dpFx.enabled = true
                        activeMediaDynamics = dpFx
                    } catch (_: Throwable) {}
                }
                if (sid > 0 && gainMb > 0 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
                    try {
                        val enh = LoudnessEnhancer(sid)
                        enh.setTargetGain(gainMb)
                        enh.enabled = true
                        activeMediaBoost = enh
                    } catch (_: Throwable) {}
                }
            }
        }

        fun speakOneShotBoosted(appCtx: Context, rawText: String, rawPercent: Int) {
            val pct = rawPercent.coerceIn(0, 500)
            if (rawText.isBlank() || pct <= 0) return
            val ctx = appCtx.applicationContext
            applyVolumeWithBackup(ctx, pct, includeMusic = false)
            val spoken = normalizeVietnameseClassNamesForTts(rawText)
            val wavFile = File(ctx.cacheDir, "dnt_tts_sample_${System.currentTimeMillis()}.wav")
            val ttsHolder = arrayOfNulls<TextToSpeech>(1)
            val uttId = "dnt_sample_${System.currentTimeMillis()}"
            ttsHolder[0] = TextToSpeech(ctx) { status ->
                val tts = ttsHolder[0]
                if (status != TextToSpeech.SUCCESS || tts == null) {
                    restoreOriginalVolume(ctx)
                    return@TextToSpeech
                }
                try {
                    tts.language = Locale("vi", "VN")
                    tts.setSpeechRate(0.95f)
                    tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                        override fun onStart(utteranceId: String?) {}
                        override fun onDone(utteranceId: String?) {
                            try { tts.shutdown() } catch (_: Throwable) {}
                            boostWavFileInPlace(wavFile, pct)
                            Handler(Looper.getMainLooper()).post {
                                try {
                                    try { activeTtsMediaPlayer?.stop(); activeTtsMediaPlayer?.release(); activeTtsMediaPlayer = null } catch (_: Throwable) {}
                                    try { activeTtsWavFile?.delete() } catch (_: Throwable) {}
                                    val mp = MediaPlayer()
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                                        mp.setAudioAttributes(
                                            AudioAttributes.Builder()
                                                .setUsage(AudioAttributes.USAGE_ALARM)
                                                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                                                .build()
                                        )
                                    } else {
                                        @Suppress("DEPRECATION")
                                        mp.setAudioStreamType(AudioManager.STREAM_ALARM)
                                    }
                                    mp.setDataSource(wavFile.absolutePath)
                                    mp.setVolume(1.0f, 1.0f)
                                    mp.prepare()
                                    mp.setOnCompletionListener {
                                        try { mp.release() } catch (_: Throwable) {}
                                        if (activeTtsMediaPlayer === mp) activeTtsMediaPlayer = null
                                        try { wavFile.delete() } catch (_: Throwable) {}
                                        restoreOriginalVolume(ctx)
                                    }
                                    mp.start()
                                    attachMediaPlayerBoost(mp, pct)
                                    activeTtsMediaPlayer = mp
                                    activeTtsWavFile = wavFile
                                } catch (_: Throwable) {
                                    try { wavFile.delete() } catch (_: Throwable) {}
                                    restoreOriginalVolume(ctx)
                                }
                            }
                        }
                        @Deprecated("Deprecated in Java")
                        override fun onError(utteranceId: String?) {
                            try { tts.shutdown() } catch (_: Throwable) {}
                            try { wavFile.delete() } catch (_: Throwable) {}
                            restoreOriginalVolume(ctx)
                        }
                    })
                    val params = Bundle()
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                        tts.synthesizeToFile(spoken, params, wavFile, uttId)
                    } else {
                        tts.shutdown()
                        restoreOriginalVolume(ctx)
                    }
                } catch (_: Throwable) {
                    try { tts.shutdown() } catch (_: Throwable) {}
                    restoreOriginalVolume(ctx)
                }
            }
        }

        private fun releaseMediaEnhancerLocked() {
            try { activeMediaDynamics?.enabled = false } catch (_: Throwable) {}
            try { activeMediaDynamics?.release() } catch (_: Throwable) {}
            activeMediaDynamics = null
            try { activeMediaBoost?.enabled = false } catch (_: Throwable) {}
            try { activeMediaBoost?.release() } catch (_: Throwable) {}
            activeMediaBoost = null
        }

        private fun releaseGlobalEnhancerLocked() {
            try { activeGlobalBoost?.enabled = false } catch (_: Throwable) {}
            try { activeGlobalBoost?.release() } catch (_: Throwable) {}
            activeGlobalBoost = null
        }

        private fun releaseEnhancersLocked() {
            releaseMediaEnhancerLocked()
            releaseGlobalEnhancerLocked()
        }

        fun restoreOriginalVolume(appCtx: Context) {
            synchronized(volumeLock) {
                releaseEnhancersLocked()
                try {
                    val am = appCtx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                    if (am != null) {
                        savedAlarmVolume?.let { orig ->
                            try { am.setStreamVolume(AudioManager.STREAM_ALARM, orig, 0) } catch (_: Throwable) {}
                        }
                        savedMusicVolume?.let { orig ->
                            try { am.setStreamVolume(AudioManager.STREAM_MUSIC, orig, 0) } catch (_: Throwable) {}
                        }
                    }
                } catch (_: Throwable) {}
                savedAlarmVolume = null
                savedMusicVolume = null
            }
        }

        fun dismissOverlayAlert(appCtx: Context) {
            try {
                val v = activeOverlayView ?: return
                activeOverlayView = null
                Handler(Looper.getMainLooper()).post {
                    try {
                        val wm = appCtx.getSystemService(Context.WINDOW_SERVICE) as? WindowManager
                        wm?.removeViewImmediate(v)
                    } catch (_: Throwable) {}
                }
            } catch (_: Throwable) {}
        }

        fun stopAlertVibration(appCtx: Context) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val vm = appCtx.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                    vm?.defaultVibrator?.cancel()
                } else {
                    @Suppress("DEPRECATION")
                    val vib = appCtx.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                    vib?.cancel()
                }
            } catch (_: Throwable) {}
        }

        fun startAlertVibration(appCtx: Context, loop: Boolean) {
            try {
                val vibRepeatIdx = if (loop) 0 else -1
                val pattern = if (loop) longArrayOf(0L, 450L, 350L, 450L, 650L) else longArrayOf(0L, 450L, 220L, 450L, 220L, 600L)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val vm = appCtx.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                    val vib = vm?.defaultVibrator
                    if (vib != null && vib.hasVibrator()) {
                        val effect = VibrationEffect.createWaveform(pattern, vibRepeatIdx)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            val attrs = VibrationAttributes.Builder().setUsage(VibrationAttributes.USAGE_ALARM).build()
                            vib.vibrate(effect, attrs)
                        } else {
                            val attrs = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
                            @Suppress("DEPRECATION")
                            vib.vibrate(effect, attrs)
                        }
                    }
                } else {
                    @Suppress("DEPRECATION")
                    val vib = appCtx.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                    if (vib != null && vib.hasVibrator()) {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val effect = VibrationEffect.createWaveform(pattern, vibRepeatIdx)
                            val attrs = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
                            @Suppress("DEPRECATION")
                            vib.vibrate(effect, attrs)
                        } else {
                            @Suppress("DEPRECATION")
                            vib.vibrate(pattern, vibRepeatIdx)
                        }
                    }
                }
            } catch (_: Throwable) {}
        }

        fun stopAllActiveAlerts(appCtx: Context) {
            try {
                activeLoopHandler?.removeCallbacksAndMessages(null)
                activeLoopHandler = null
                activeLoopStopper = null
            } catch (_: Throwable) {}
            try { activeMediaPlayer?.stop(); activeMediaPlayer?.release(); activeMediaPlayer = null } catch (_: Throwable) {}
            try { activeTtsMediaPlayer?.stop(); activeTtsMediaPlayer?.release(); activeTtsMediaPlayer = null } catch (_: Throwable) {}
            try { activeTtsWavFile?.delete(); activeTtsWavFile = null } catch (_: Throwable) {}
            try { activeRingtone?.stop(); activeRingtone = null } catch (_: Throwable) {}
            try { activeTts?.stop(); activeTts?.shutdown(); activeTts = null } catch (_: Throwable) {}
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val vm = appCtx.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                    vm?.defaultVibrator?.cancel()
                } else {
                    @Suppress("DEPRECATION")
                    val vib = appCtx.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                    vib?.cancel()
                }
            } catch (_: Throwable) {}
            restoreOriginalVolume(appCtx)
            dismissOverlayAlert(appCtx)
        }

        fun adjustRemainingMinutesText(
            raw: String,
            elapsedMin: Int,
            nowMs: Long = System.currentTimeMillis(),
            isVoice: Boolean = false,
            prependIfNoMatch: Boolean = true
        ): String {
            if (raw.isBlank() || elapsedMin <= 0) return raw
            val rxRemain = Regex("(Còn\\s+)(\\d+)(\\s*phút(?:\\s*nữa)?)", RegexOption.IGNORE_CASE)
            if (rxRemain.containsMatchIn(raw)) {
                return rxRemain.replace(raw) { m ->
                    val orig = m.groupValues[2].toIntOrNull() ?: return@replace m.value
                    val rem = orig - elapsedMin
                    when {
                        rem > 0 -> "${m.groupValues[1]}$rem${m.groupValues[3]}"
                        rem == 0 -> "Đã đến giờ"
                        else -> "Đã quá ${-rem} phút so với giờ"
                    }
                }
            }
            val rxArrived = Regex("Đã\\s+đến\\s+giờ", RegexOption.IGNORE_CASE)
            if (rxArrived.containsMatchIn(raw)) {
                return rxArrived.replace(raw, "Đã quá $elapsedMin phút so với giờ")
            }
            if (!prependIfNoMatch) return raw
            val cal = java.util.Calendar.getInstance().apply { timeInMillis = nowMs }
            val hh = cal.get(java.util.Calendar.HOUR_OF_DAY)
            val mm = cal.get(java.util.Calendar.MINUTE)
            return if (isVoice) {
                val spokenClock = if (mm == 0) "$hh giờ đúng" else "$hh giờ $mm phút"
                "Bây giờ là $spokenClock, đã quá $elapsedMin phút. $raw"
            } else {
                val clockStr = String.format(Locale.getDefault(), "%02d:%02d", hh, mm)
                "(Đã quá $elapsedMin phút • $clockStr) $raw"
            }
        }

        fun showOverlayAlert(
            appCtx: Context,
            id: Int,
            displayTitle: String,
            displayBody: String,
            rawTitle: String,
            rawBody: String,
            rawVoiceText: String,
            alertMode: String,
            volumePercent: Int,
            showNotification: Boolean,
            repeatStep: Int,
            repeatMaxCount: Int,
            repeatIntervalMinutes: Int,
            isRepeating: Boolean,
            firstTriggerAtMs: Long,
            deadlineAtMs: Long = 0L,
            alertsPerMilestone: Int = 1,
        ) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(appCtx)) return
            Handler(Looper.getMainLooper()).post {
                if (ReminderAlertActivity.isShowing) return@post
                dismissOverlayAlert(appCtx)
                try {
                    val wm = appCtx.getSystemService(Context.WINDOW_SERVICE) as? WindowManager ?: return@post
                    val dm = appCtx.resources.displayMetrics
                    val dp = dm.density
                    fun Int.dp() = (this * dp).toInt()
                    val isLand = appCtx.resources.configuration.orientation == android.content.res.Configuration.ORIENTATION_LANDSCAPE || dm.widthPixels > dm.heightPixels
                    val clockText = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date())
                    val deadlineStr = if (deadlineAtMs > 0L) {
                        SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(deadlineAtMs))
                    } else ""
                    val badgeText = if (isRepeating && deadlineStr.isNotEmpty()) {
                        "Nhắc lần $repeatStep • Lặp mỗi ${repeatIntervalMinutes}p tới $deadlineStr"
                    } else if (isRepeating && repeatMaxCount > 1) {
                        "Nhắc lần $repeatStep / $repeatMaxCount • Lặp mỗi $repeatIntervalMinutes phút"
                    } else {
                        "Bấm Đã nhận để tắt nhắc thông báo"
                    }

                    val root = LinearLayout(appCtx).apply {
                        orientation = LinearLayout.VERTICAL
                        gravity = Gravity.CENTER
                        setBackgroundColor(Color.parseColor("#E60B1120"))
                        if (isLand) setPadding(20.dp(), 12.dp(), 20.dp(), 12.dp())
                        else setPadding(20.dp(), 28.dp(), 20.dp(), 24.dp())
                    }

                    val scrollWrap = android.widget.ScrollView(appCtx).apply {
                        isFillViewport = true
                        isVerticalScrollBarEnabled = false
                    }
                    val scrollInner = LinearLayout(appCtx).apply {
                        orientation = LinearLayout.VERTICAL
                        gravity = Gravity.CENTER
                    }

                    val card = LinearLayout(appCtx).apply {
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

                    val infoCol = LinearLayout(appCtx).apply {
                        orientation = LinearLayout.VERTICAL
                        gravity = if (isLand) Gravity.START else Gravity.CENTER_HORIZONTAL
                    }

                    if (isLand) {
                        infoCol.addView(TextView(appCtx).apply {
                            text = "🔔 NHẮC THÔNG BÁO  •  $clockText"
                            textSize = 14f
                            setTypeface(null, Typeface.BOLD)
                            setTextColor(Color.parseColor("#FBBF24"))
                            setPadding(0, 0, 0, 6.dp())
                        })
                    } else {
                        infoCol.addView(TextView(appCtx).apply {
                            text = "🔔"
                            textSize = 40f
                            gravity = Gravity.CENTER
                        })
                        infoCol.addView(TextView(appCtx).apply {
                            text = "NHẮC THÔNG BÁO"
                            textSize = 13.5f
                            setTypeface(null, Typeface.BOLD)
                            setTextColor(Color.parseColor("#FBBF24"))
                            gravity = Gravity.CENTER
                            setPadding(0, 4.dp(), 0, 2.dp())
                        })
                        infoCol.addView(TextView(appCtx).apply {
                            text = clockText
                            textSize = 36f
                            setTypeface(null, Typeface.BOLD)
                            setTextColor(Color.WHITE)
                            gravity = Gravity.CENTER
                        })
                    }

                    infoCol.addView(TextView(appCtx).apply {
                        text = badgeText
                        textSize = if (isLand) 11.5f else 12.5f
                        setTypeface(null, Typeface.BOLD)
                        setTextColor(Color.parseColor("#FDE68A"))
                        background = GradientDrawable().apply {
                            setColor(Color.parseColor("#451A03"))
                            cornerRadius = 999f * dp
                        }
                        setPadding(12.dp(), 4.dp(), 12.dp(), 4.dp())
                    }, LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply {
                        topMargin = if (isLand) 0 else 6.dp()
                        bottomMargin = if (isLand) 8.dp() else 12.dp()
                    })

                    infoCol.addView(TextView(appCtx).apply {
                        text = displayTitle
                        textSize = if (isLand) 16.5f else 18.5f
                        setTypeface(null, Typeface.BOLD)
                        setTextColor(Color.parseColor("#F8FAFC"))
                        gravity = if (isLand) Gravity.START else Gravity.CENTER
                        setPadding(0, 2.dp(), 0, if (isLand) 6.dp() else 8.dp())
                    })

                    infoCol.addView(TextView(appCtx).apply {
                        text = displayBody
                        textSize = if (isLand) 13.5f else 14.5f
                        setTextColor(Color.parseColor("#E2E8F0"))
                        gravity = if (isLand) Gravity.START else Gravity.CENTER
                        setPadding(if (isLand) 0 else 4.dp(), 0, if (isLand) 0 else 4.dp(), if (isLand) 0 else 18.dp())
                    })

                    val btnCol = LinearLayout(appCtx).apply {
                        orientation = LinearLayout.VERTICAL
                        gravity = Gravity.CENTER
                    }

                    val ackBtn = Button(appCtx).apply {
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
                            acknowledgeAlarmNow(appCtx, id)
                        }
                    }
                    btnCol.addView(ackBtn, LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply { bottomMargin = 10.dp() })

                    val snoozeBtn = Button(appCtx).apply {
                        text = if (isRepeating && repeatIntervalMinutes > 0) {
                            "⏰  Nhắc lại sau $repeatIntervalMinutes phút"
                        } else {
                            "Đóng tạm thời"
                        }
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
                            if (isRepeating && repeatIntervalMinutes > 0) {
                                snoozeAlarmNow(
                                    appCtx = appCtx,
                                    snoozeId = id,
                                    rawTitle = rawTitle,
                                    rawBody = rawBody,
                                    rawVoiceText = rawVoiceText,
                                    alertMode = alertMode,
                                    volumePercent = volumePercent,
                                    showNotification = showNotification,
                                    repeatIntervalMinutes = repeatIntervalMinutes,
                                    repeatMaxCount = repeatMaxCount,
                                    repeatStep = repeatStep,
                                    firstTriggerAtMs = firstTriggerAtMs,
                                    deadlineAtMs = deadlineAtMs,
                                    alertsPerMilestone = alertsPerMilestone,
                                )
                            } else {
                                stopAllActiveAlerts(appCtx)
                                postPendingAckNotification(
                                    appCtx = appCtx,
                                    id = id,
                                    title = rawTitle,
                                    body = rawBody,
                                    nextTriggerAtMs = 0L,
                                    repeatStep = repeatStep,
                                    repeatMaxCount = repeatMaxCount,
                                    repeatIntervalMinutes = repeatIntervalMinutes,
                                    isRepeating = isRepeating,
                                    rawVoiceText = rawVoiceText,
                                    alertMode = alertMode,
                                    volumePercent = volumePercent,
                                    firstTriggerAtMs = firstTriggerAtMs,
                                    deadlineAtMs = deadlineAtMs,
                                    alertsPerMilestone = alertsPerMilestone,
                                )
                            }
                        }
                    }
                    btnCol.addView(snoozeBtn, LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ))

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

                    scrollInner.addView(card, LinearLayout.LayoutParams(
                        if (isLand) minOf(dm.widthPixels - 40.dp(), 680.dp()) else LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ))
                    scrollWrap.addView(scrollInner, android.widget.FrameLayout.LayoutParams(
                        android.widget.FrameLayout.LayoutParams.MATCH_PARENT,
                        android.widget.FrameLayout.LayoutParams.WRAP_CONTENT
                    ))
                    root.addView(scrollWrap, LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.MATCH_PARENT
                    ))

                    val typeFlag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
                    } else {
                        @Suppress("DEPRECATION")
                        WindowManager.LayoutParams.TYPE_PHONE
                    }
                    root.isClickable = true
                    card.isClickable = true
                    root.setOnClickListener {
                        // Chạm vùng tối bên ngoài để thu nhỏ xuống thanh thông báo điện thoại (vẫn giữ thông báo chưa xác nhận)
                        dismissOverlayAlert(appCtx)
                    }
                    val lp = WindowManager.LayoutParams(
                        WindowManager.LayoutParams.MATCH_PARENT,
                        WindowManager.LayoutParams.MATCH_PARENT,
                        typeFlag,
                        WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                            WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or
                            WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED,
                        PixelFormat.TRANSLUCENT
                    )
                    wm.addView(root, lp)
                    activeOverlayView = root
                } catch (_: Throwable) {}
            }
        }

        fun postPendingAckNotification(
            appCtx: Context,
            id: Int,
            title: String,
            body: String,
            nextTriggerAtMs: Long,
            repeatStep: Int,
            repeatMaxCount: Int,
            repeatIntervalMinutes: Int,
            isRepeating: Boolean,
            rawVoiceText: String = "",
            alertMode: String = "sound_vibrate",
            volumePercent: Int = 100,
            firstTriggerAtMs: Long = System.currentTimeMillis(),
            deadlineAtMs: Long = 0L,
            alertsPerMilestone: Int = 1,
        ) {
            if (id < 0) return
            try {
                val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
                val chId = "dnt_native_reminder_pending_v1"
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val ch = NotificationChannel(
                        chId,
                        "Nhắc thông báo đang chờ xác nhận",
                        NotificationManager.IMPORTANCE_DEFAULT
                    ).apply {
                        setSound(null, null)
                        enableVibration(false)
                        lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                    }
                    nm.createNotificationChannel(ch)
                }
                val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                val ackIntent = Intent(appCtx, VnEduAlarmReceiver::class.java).apply {
                    action = ACTION_ACK_ALARM
                    putExtra("id", id)
                }
                val ackPi = PendingIntent.getBroadcast(appCtx, id + 500_000, ackIntent, piFlags)

                val openAlertIntent = Intent(appCtx, ReminderAlertActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    putExtra("id", id)
                    putExtra("title", title)
                    putExtra("body", body)
                    putExtra("rawTitle", title)
                    putExtra("rawBody", body)
                    putExtra("rawVoiceText", rawVoiceText)
                    putExtra("alertMode", alertMode)
                    putExtra("volumePercent", volumePercent)
                    putExtra("showNotification", true)
                    putExtra("repeatStep", repeatStep)
                    putExtra("repeatMaxCount", repeatMaxCount)
                    putExtra("repeatIntervalMinutes", repeatIntervalMinutes)
                    putExtra("isRepeating", isRepeating)
                    putExtra("firstTriggerAtMs", firstTriggerAtMs)
                    putExtra("deadlineAtMs", deadlineAtMs)
                    putExtra("alertsPerMilestone", alertsPerMilestone)
                }
                val openAlertPi = PendingIntent.getActivity(appCtx, id + 250_000, openAlertIntent, piFlags)

                val nextTimeStr = if (nextTriggerAtMs > 0L) {
                    SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(nextTriggerAtMs))
                } else ""
                val deadlineStr = if (deadlineAtMs > 0L) {
                    SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(deadlineAtMs))
                } else ""
                val pendingTitle = "⏳ Chưa xác nhận: $title"
                val pendingBody = if (isRepeating && nextTimeStr.isNotEmpty()) {
                    if (deadlineStr.isNotEmpty()) {
                        "$body • Sẽ nhắc lại lúc $nextTimeStr (tới $deadlineStr). Bấm 'Đã nhận' để tắt hẳn."
                    } else {
                        "$body • Sẽ nhắc lại lúc $nextTimeStr (lần $repeatStep/$repeatMaxCount). Bấm 'Đã nhận' để tắt hẳn."
                    }
                } else {
                    "$body • Bấm 'Đã nhận' để tắt nhắc thông báo."
                }

                val notif = NotificationCompat.Builder(appCtx, chId)
                    .setSmallIcon(appCtx.applicationInfo.icon)
                    .setContentTitle(pendingTitle)
                    .setContentText(pendingBody)
                    .setStyle(NotificationCompat.BigTextStyle().bigText(pendingBody))
                    .setPriority(NotificationCompat.PRIORITY_HIGH)
                    .setCategory(NotificationCompat.CATEGORY_REMINDER)
                    .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                    .setOngoing(true)
                    .setAutoCancel(false)
                    .setSilent(true)
                    .setOnlyAlertOnce(true)
                    .setContentIntent(openAlertPi)
                    .addAction(0, "✅ Đã nhận (Tắt nhắc)", ackPi)
                    .build()
                nm.notify(id, notif)
            } catch (_: Throwable) {}
        }

        fun acknowledgeAlarmNow(appCtx: Context, ackId: Int) {
            stopAllActiveAlerts(appCtx)
            ReminderAlertActivity.finishIfShowing()
            val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            val am = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            val piFlags = PendingIntent.FLAG_NO_CREATE or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val prefs = appCtx.getSharedPreferences("dnt_native_alarms", Context.MODE_PRIVATE)

            val cancelSingleId = { targetId: Int ->
                try { nm?.cancel(targetId) } catch (_: Throwable) {}
                try {
                    val cancelIntent = Intent(appCtx, VnEduAlarmReceiver::class.java)
                    val pi = PendingIntent.getBroadcast(appCtx, targetId, cancelIntent, piFlags)
                    if (pi != null) {
                        am?.cancel(pi)
                        pi.cancel()
                    }
                } catch (_: Throwable) {}
                try {
                    val ids = (prefs.getStringSet("ids", emptySet()) ?: emptySet()).toMutableSet()
                    ids.remove(targetId.toString())
                    prefs.edit().putStringSet("ids", ids).remove("alarm_$targetId").apply()
                } catch (_: Throwable) {}
            }

            if (ackId == -999) {
                val allIds = (prefs.getStringSet("ids", emptySet()) ?: emptySet()).toList()
                for (idStr in allIds) {
                    val numId = idStr.toIntOrNull() ?: continue
                    if (numId >= 700000) cancelSingleId(numId)
                }
                try { nm?.cancel(799999) } catch (_: Throwable) {}
            } else if (ackId >= 0) {
                cancelSingleId(ackId)
            }
        }

        fun snoozeAlarmNow(
            appCtx: Context,
            snoozeId: Int,
            rawTitle: String,
            rawBody: String,
            rawVoiceText: String,
            alertMode: String,
            volumePercent: Int,
            showNotification: Boolean,
            repeatIntervalMinutes: Int,
            repeatMaxCount: Int,
            repeatStep: Int,
            firstTriggerAtMs: Long,
            deadlineAtMs: Long = 0L,
            alertsPerMilestone: Int = 1,
        ) {
            stopAllActiveAlerts(appCtx)
            ReminderAlertActivity.finishIfShowing()
            val repeatInterval = repeatIntervalMinutes.coerceIn(1, 60)
            val repeatMax = repeatMaxCount.coerceIn(0, 30)
            val safeAlerts = alertsPerMilestone.coerceIn(1, 10)
            val curStep = repeatStep.coerceAtLeast(1)
            val nextStep = if (deadlineAtMs > 0L) (curStep + 1) else (curStep + 1).coerceAtMost(repeatMax.coerceAtLeast(2))
            if (snoozeId >= 0) {
                val nextTriggerAtMs = System.currentTimeMillis() + repeatInterval * 60_000L
                if (deadlineAtMs > 0L && nextTriggerAtMs > deadlineAtMs + 15_000L) {
                    acknowledgeAlarmNow(appCtx, snoozeId)
                    return
                }
                try {
                    val nextIntent = Intent(appCtx, VnEduAlarmReceiver::class.java).apply {
                        putExtra("id", snoozeId)
                        putExtra("title", rawTitle.ifBlank { "Nhắc thông báo" })
                        putExtra("body", rawBody)
                        putExtra("voiceText", rawVoiceText)
                        putExtra("alertMode", alertMode.ifBlank { "sound_vibrate" })
                        putExtra("volumePercent", volumePercent)
                        putExtra("showNotification", true)
                        putExtra("autoDismiss", false)
                        putExtra("repeatIntervalMinutes", repeatInterval)
                        putExtra("repeatMaxCount", repeatMax)
                        putExtra("deadlineAtMs", deadlineAtMs)
                        putExtra("alertsPerMilestone", safeAlerts)
                        putExtra("repeatStep", nextStep)
                        putExtra("requireAck", true)
                        putExtra("firstTriggerAtMs", firstTriggerAtMs)
                    }
                    val nextFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                    val nextPi = PendingIntent.getBroadcast(appCtx, snoozeId, nextIntent, nextFlags)
                    val am = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                    if (am != null) {
                        try {
                            val showIntent = appCtx.packageManager.getLaunchIntentForPackage(appCtx.packageName)
                                ?: Intent(appCtx, MainActivity::class.java)
                            val showPi = PendingIntent.getActivity(appCtx, 0, showIntent, nextFlags)
                            am.setAlarmClock(AlarmManager.AlarmClockInfo(nextTriggerAtMs, showPi), nextPi)
                        } catch (_: Throwable) {
                            try {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, nextTriggerAtMs, nextPi)
                                } else {
                                    am.set(AlarmManager.RTC_WAKEUP, nextTriggerAtMs, nextPi)
                                }
                            } catch (_: Throwable) {}
                        }
                    }
                } catch (_: Throwable) {}
                // Luôn giữ thông báo trên thanh trạng thái điện thoại khi chưa xác nhận để người dùng có thể bấm tắt bất cứ lúc nào
                postPendingAckNotification(
                    appCtx = appCtx,
                    id = snoozeId,
                    title = rawTitle.ifBlank { "Nhắc thông báo" },
                    body = rawBody,
                    nextTriggerAtMs = nextTriggerAtMs,
                    repeatStep = nextStep,
                    repeatMaxCount = repeatMax,
                    repeatIntervalMinutes = repeatInterval,
                    isRepeating = true,
                    rawVoiceText = rawVoiceText,
                    alertMode = alertMode,
                    volumePercent = volumePercent,
                    firstTriggerAtMs = firstTriggerAtMs,
                    deadlineAtMs = deadlineAtMs,
                    alertsPerMilestone = safeAlerts,
                )
            }
        }

        fun normalizeVietnameseClassNamesForTts(input: String): String {
            if (input.isBlank()) return input
            val vnLetters = mapOf(
                'A' to "a", 'B' to "bê", 'C' to "xê", 'D' to "dê", 'Đ' to "đê",
                'E' to "e", 'G' to "gờ", 'H' to "hát", 'I' to "i", 'K' to "ca",
                'L' to "lờ", 'M' to "mờ", 'N' to "nờ", 'O' to "o", 'P' to "pê",
                'Q' to "quy", 'R' to "rờ", 'S' to "ét", 'T' to "tê", 'U' to "u",
                'V' to "vê", 'X' to "ích", 'Y' to "y"
            )
            val rx = Regex("\\b(\\d{1,2})\\s*([A-Za-zĐđ])\\s*(\\d+)\\b")
            return rx.replace(input) { m ->
                val grade = m.groupValues[1]
                val ch = m.groupValues[2].uppercase(Locale.ROOT).firstOrNull()
                val num = m.groupValues[3]
                val spoken = if (ch != null) (vnLetters[ch] ?: ch.lowercaseChar().toString()) else ""
                "$grade $spoken $num"
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val appCtx = context.applicationContext
        val action = intent.action
        if (action == ACTION_SNOOZE_ALARM) {
            val snoozeId = intent.getIntExtra("id", -1)
            snoozeAlarmNow(
                appCtx = appCtx,
                snoozeId = snoozeId,
                rawTitle = intent.getStringExtra("title") ?: "Nhắc thông báo",
                rawBody = intent.getStringExtra("body") ?: "",
                rawVoiceText = intent.getStringExtra("voiceText") ?: "",
                alertMode = intent.getStringExtra("alertMode") ?: "sound_vibrate",
                volumePercent = intent.getIntExtra("volumePercent", 100),
                showNotification = intent.getBooleanExtra("showNotification", true),
                repeatIntervalMinutes = intent.getIntExtra("repeatIntervalMinutes", 3),
                repeatMaxCount = intent.getIntExtra("repeatMaxCount", 0),
                repeatStep = intent.getIntExtra("repeatStep", 1),
                firstTriggerAtMs = intent.getLongExtra("firstTriggerAtMs", System.currentTimeMillis()),
                deadlineAtMs = intent.getLongExtra("deadlineAtMs", 0L),
                alertsPerMilestone = intent.getIntExtra("alertsPerMilestone", 1).coerceIn(1, 10),
            )
            return
        }
        if (action == LiveLessonNotificationHelper.ACTION_REFRESH_LIVE_LESSON) {
            LiveLessonNotificationHelper.refreshNowAndScheduleNext(appCtx)
            return
        }
        if (action == LiveLessonNotificationHelper.ACTION_TEST_LOCKSCREEN_LIVE_LESSON) {
            LiveLessonNotificationHelper.postTestForLockScreen(appCtx)
            return
        }
        if (action == ACTION_ACK_ALARM) {
            val ackId = intent.getIntExtra("id", -1)
            acknowledgeAlarmNow(appCtx, ackId)
            return
        }
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            action == "android.intent.action.QUICKBOOT_POWERON" ||
            action == "com.htc.intent.action.QUICKBOOT_POWERON" ||
            action == Intent.ACTION_TIME_CHANGED ||
            action == Intent.ACTION_TIMEZONE_CHANGED
        ) {
            rescheduleSavedAlarms(appCtx)
            LiveLessonNotificationHelper.refreshNowAndScheduleNext(appCtx)
            return
        }

        val id = intent.getIntExtra("id", 1000)
        val title = intent.getStringExtra("title") ?: "Chuẩn bị vào tiết"
        val body = intent.getStringExtra("body") ?: ""
        val voiceText = intent.getStringExtra("voiceText") ?: ""
        val alertMode = intent.getStringExtra("alertMode") ?: "sound_vibrate"
        val volumePercent = intent.getIntExtra("volumePercent", 100).coerceIn(0, 500)
        val showNotification = intent.getBooleanExtra("showNotification", true)
        val autoDismiss = intent.getBooleanExtra("autoDismiss", true)
        val repeatIntervalMinutes = intent.getIntExtra("repeatIntervalMinutes", 0).coerceIn(0, 60)
        val repeatMaxCount = intent.getIntExtra("repeatMaxCount", 0).coerceIn(0, 30)
        val deadlineAtMs = intent.getLongExtra("deadlineAtMs", 0L).coerceAtLeast(0L)
        val alertsPerMilestone = intent.getIntExtra("alertsPerMilestone", 1).coerceIn(1, 10)
        val repeatStep = intent.getIntExtra("repeatStep", 1).coerceAtLeast(1)
        val nowMs = System.currentTimeMillis()
        val isRepeating = repeatIntervalMinutes > 0 && (deadlineAtMs > 0L || repeatMaxCount > 1)
        val pastDeadline = deadlineAtMs > 0L && repeatStep > 1 && nowMs > deadlineAtMs + 30_000L
        val pastMaxLegacy = deadlineAtMs == 0L && isRepeating && repeatMaxCount > 0 && repeatStep > repeatMaxCount
        if (pastDeadline || pastMaxLegacy) {
            try {
                val prefs = appCtx.getSharedPreferences("dnt_native_alarms", Context.MODE_PRIVATE)
                val ids = (prefs.getStringSet("ids", emptySet()) ?: emptySet()).toMutableSet()
                ids.remove(id.toString())
                prefs.edit().putStringSet("ids", ids).remove("alarm_$id").apply()
            } catch (_: Throwable) {}
            return
        }
        val requireAck = intent.getBooleanExtra("requireAck", isRepeating) || isRepeating
        val firstTriggerAtMs = intent.getLongExtra("firstTriggerAtMs", nowMs)
        val byClockRounded = ((nowMs - firstTriggerAtMs + 30_000L) / 60_000L).toInt().coerceAtLeast(0)
        val elapsedMin = if (repeatStep > 1) {
            val byStep = (repeatStep - 1) * repeatIntervalMinutes
            if (byClockRounded > 0) byClockRounded else byStep
        } else {
            byClockRounded
        }
        val adjustedTitle = adjustRemainingMinutesText(title, elapsedMin, nowMs, isVoice = false, prependIfNoMatch = false)
        val adjustedBody = adjustRemainingMinutesText(body, elapsedMin, nowMs, isVoice = false, prependIfNoMatch = true)
        val adjustedVoiceText = adjustRemainingMinutesText(voiceText, elapsedMin, nowMs, isVoice = true, prependIfNoMatch = true)

        // Schedule next repeat occurrence until deadline ("quá giờ") or teacher acknowledges
        val nextTriggerAtMs = nowMs + repeatIntervalMinutes * 60_000L
        val shouldScheduleNext = isRepeating && (
            if (deadlineAtMs > 0L) (nextTriggerAtMs <= deadlineAtMs + 15_000L)
            else (repeatStep < repeatMaxCount)
        )
        if (shouldScheduleNext) {
            try {
                val nextStep = repeatStep + 1
                val nextIntent = Intent(appCtx, VnEduAlarmReceiver::class.java).apply {
                    putExtra("id", id)
                    putExtra("title", title)
                    putExtra("body", body)
                    putExtra("voiceText", voiceText)
                    putExtra("alertMode", alertMode)
                    putExtra("volumePercent", volumePercent)
                    putExtra("showNotification", showNotification)
                    putExtra("autoDismiss", false)
                    putExtra("repeatIntervalMinutes", repeatIntervalMinutes)
                    putExtra("repeatMaxCount", repeatMaxCount)
                    putExtra("deadlineAtMs", deadlineAtMs)
                    putExtra("alertsPerMilestone", alertsPerMilestone)
                    putExtra("repeatStep", nextStep)
                    putExtra("requireAck", true)
                    putExtra("firstTriggerAtMs", firstTriggerAtMs)
                }
                val nextFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                val nextPi = PendingIntent.getBroadcast(appCtx, id, nextIntent, nextFlags)
                val am = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                if (am != null) {
                    try {
                        val showIntent = appCtx.packageManager.getLaunchIntentForPackage(appCtx.packageName)
                            ?: Intent(appCtx, MainActivity::class.java)
                        val showPi = PendingIntent.getActivity(appCtx, 0, showIntent, nextFlags)
                        am.setAlarmClock(AlarmManager.AlarmClockInfo(nextTriggerAtMs, showPi), nextPi)
                    } catch (_: SecurityException) {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, nextTriggerAtMs, nextPi)
                            } else {
                                am.set(AlarmManager.RTC_WAKEUP, nextTriggerAtMs, nextPi)
                            }
                        } catch (_: Throwable) {}
                    }
                }
                val prefs = appCtx.getSharedPreferences("dnt_native_alarms", Context.MODE_PRIVATE)
                val ids = (prefs.getStringSet("ids", emptySet()) ?: emptySet()).toMutableSet()
                ids.add(id.toString())
                val payload = JSONObject().apply {
                    put("id", id)
                    put("triggerAtMs", nextTriggerAtMs)
                    put("title", title)
                    put("body", body)
                    put("voiceText", voiceText)
                    put("alertMode", alertMode)
                    put("volumePercent", volumePercent)
                    put("showNotification", showNotification)
                    put("autoDismiss", false)
                    put("repeatIntervalMinutes", repeatIntervalMinutes)
                    put("repeatMaxCount", repeatMaxCount)
                    put("deadlineAtMs", deadlineAtMs)
                    put("alertsPerMilestone", alertsPerMilestone)
                    put("repeatStep", nextStep)
                    put("requireAck", true)
                    put("firstTriggerAtMs", firstTriggerAtMs)
                }.toString()
                prefs.edit().putStringSet("ids", ids).putString("alarm_$id", payload).apply()
            } catch (_: Throwable) {}
        } else if (isRepeating) {
            // Reached deadline ("quá giờ") or max count — clear stored pending alarm
            try {
                val prefs = appCtx.getSharedPreferences("dnt_native_alarms", Context.MODE_PRIVATE)
                val ids = (prefs.getStringSet("ids", emptySet()) ?: emptySet()).toMutableSet()
                ids.remove(id.toString())
                prefs.edit().putStringSet("ids", ids).remove("alarm_$id").apply()
            } catch (_: Throwable) {}
        }

        val wantSound = alertMode == "sound_vibrate"
        val wantVoice = alertMode == "tts_vibrate" || alertMode == "tts_only"

        // Stop any previous active ring/overlay before starting this alert cycle
        stopAllActiveAlerts(appCtx)

        // Wake lock (including screen wake-up when requireAck) so full-screen alert turns screen on
        val pm = appCtx.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val wakeLock = try {
            @Suppress("DEPRECATION")
            val wlFlags = if (requireAck) {
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP or PowerManager.ON_AFTER_RELEASE
            } else {
                PowerManager.PARTIAL_WAKE_LOCK
            }
            pm?.newWakeLock(wlFlags, "vnedu_dnt:alarm_wake")?.apply {
                acquire(if (requireAck) 90_000L else 15_000L)
            }
        } catch (_: Throwable) {
            try {
                pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "vnedu_dnt:alarm_wake")?.apply {
                    acquire(20_000L)
                }
            } catch (_: Throwable) { null }
        }

        // 1. Snapshot original volume, then apply user-selected volume (0..500% with LoudnessEnhancer boost)
        val effectiveWantSound = wantSound && volumePercent > 0
        val effectiveWantVoice = wantVoice && volumePercent > 0
        if (effectiveWantSound || effectiveWantVoice) {
            applyVolumeWithBackup(appCtx, volumePercent, includeMusic = false)
        }

        // 2. Synchronized vibration: ONLY vibrate while actively alerting (sound / speech / finite vibrate-only)
        val wantVibrate = alertMode != "tts_only"
        val hasVoiceSpeech = effectiveWantVoice && adjustedVoiceText.isNotBlank()
        if (wantVibrate && !effectiveWantSound && !hasVoiceSpeech) {
            // Vibrate-only mode: exactly alertsPerMilestone discrete bursts, then stop cleanly
            val loopH = activeLoopHandler ?: Handler(Looper.getMainLooper()).also { activeLoopHandler = it }
            for (burstIdx in 0 until alertsPerMilestone) {
                loopH.postDelayed({
                    startAlertVibration(appCtx, loop = false)
                }, burstIdx * 2_600L)
            }
        }

        // 3. Always play Alarm directly via MediaPlayer (USAGE_ALARM / STREAM_ALARM) like native Alarm Clock app
        val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        if (effectiveWantSound) {
            try {
                val alarmUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                    ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                    ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                val alarmAttrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                try {
                    val am = appCtx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                    if (am != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        val focusReq = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                            .setAudioAttributes(alarmAttrs)
                            .setAcceptsDelayedFocusGain(false)
                            .build()
                        am.requestAudioFocus(focusReq)
                    }
                } catch (_: Throwable) {}

                var startedWithMp = false
                if (alarmUri != null) {
                    try {
                        try { activeMediaPlayer?.stop(); activeMediaPlayer?.release(); activeMediaPlayer = null } catch (_: Throwable) {}
                        val mp = MediaPlayer()
                        mp.setDataSource(appCtx, alarmUri)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                            mp.setAudioAttributes(alarmAttrs)
                        } else {
                            @Suppress("DEPRECATION")
                            mp.setAudioStreamType(AudioManager.STREAM_ALARM)
                        }
                        mp.isLooping = requireAck
                        mp.setVolume(1.0f, 1.0f)
                        mp.prepare()
                        if (!requireAck) {
                            mp.setOnCompletionListener {
                                try {
                                    if (activeMediaPlayer === mp) {
                                        mp.release()
                                        activeMediaPlayer = null
                                    }
                                } catch (_: Throwable) {}
                                stopAlertVibration(appCtx)
                                if (activeTts == null) restoreOriginalVolume(appCtx)
                            }
                        }
                        mp.start()
                        if (wantVibrate) startAlertVibration(appCtx, loop = true)
                        attachMediaPlayerBoost(mp, volumePercent)
                        activeMediaPlayer = mp
                        startedWithMp = true
                        val loopH = activeLoopHandler ?: Handler(Looper.getMainLooper()).also { activeLoopHandler = it }
                        val soundMaxMs = if (requireAck) (alertsPerMilestone * 6_000L).coerceIn(6_000L, 45_000L) else 12_000L
                        loopH.postDelayed({
                            try {
                                if (activeMediaPlayer === mp) {
                                    mp.stop()
                                    mp.release()
                                    activeMediaPlayer = null
                                }
                            } catch (_: Throwable) {}
                            stopAlertVibration(appCtx)
                            if (activeTts == null) restoreOriginalVolume(appCtx)
                        }, soundMaxMs)
                    } catch (_: Throwable) {
                        startedWithMp = false
                    }
                }

                if (!startedWithMp && alarmUri != null) {
                    val ring = RingtoneManager.getRingtone(appCtx, alarmUri)
                    if (ring != null) {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                            ring.audioAttributes = alarmAttrs
                        }
                        try { activeRingtone?.stop() } catch (_: Throwable) {}
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && requireAck) {
                            try { ring.isLooping = true } catch (_: Throwable) {}
                        }
                        activeRingtone = ring
                        ring.play()
                        if (wantVibrate) startAlertVibration(appCtx, loop = true)
                        val loopH = activeLoopHandler ?: Handler(Looper.getMainLooper()).also { activeLoopHandler = it }
                        val ringMaxMs = if (requireAck) (alertsPerMilestone * 6_000L).coerceIn(6_000L, 45_000L) else 12_000L
                        loopH.postDelayed({
                            try {
                                if (activeRingtone === ring) {
                                    if (ring.isPlaying) ring.stop()
                                    activeRingtone = null
                                }
                            } catch (_: Throwable) {}
                            stopAlertVibration(appCtx)
                            if (activeTts == null) restoreOriginalVolume(appCtx)
                        }, ringMaxMs)
                    }
                }
            } catch (_: Throwable) {}
        }
        val displayTitle = if (isRepeating && repeatStep > 1) "$adjustedTitle (nhắc lần $repeatStep)" else adjustedTitle
        val displayBody = if (requireAck) "$adjustedBody • Bấm 'Đã nhận' để tắt nhắc thông báo." else adjustedBody

        // Build full-screen ReminderAlertActivity intent for any requireAck / repeating reminder
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val alertIntent = if (requireAck) {
            Intent(appCtx, ReminderAlertActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                putExtra("id", id)
                putExtra("title", displayTitle)
                putExtra("body", adjustedBody)
                putExtra("rawTitle", title)
                putExtra("rawBody", body)
                putExtra("rawVoiceText", voiceText)
                putExtra("alertMode", alertMode)
                putExtra("volumePercent", volumePercent)
                putExtra("showNotification", showNotification)
                putExtra("repeatStep", repeatStep)
                putExtra("repeatMaxCount", repeatMaxCount)
                putExtra("repeatIntervalMinutes", repeatIntervalMinutes)
                putExtra("isRepeating", isRepeating)
                putExtra("firstTriggerAtMs", firstTriggerAtMs)
                putExtra("deadlineAtMs", deadlineAtMs)
                putExtra("alertsPerMilestone", alertsPerMilestone)
            }
        } else null
        val alertPi = if (alertIntent != null) PendingIntent.getActivity(appCtx, id + 250_000, alertIntent, piFlags) else null

        // Pop up full-screen ReminderAlertActivity (with Android 14+ BAL options + System Overlay fallback for Xiaomi/HyperOS)
        if (alertIntent != null) {
            try {
                if (Build.VERSION.SDK_INT >= 34 && alertPi != null) {
                    val opts = ActivityOptions.makeBasic()
                        .setPendingIntentBackgroundActivityStartMode(
                            ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
                        )
                    alertPi.send(appCtx, 0, null, null, null, null, opts.toBundle())
                } else {
                    appCtx.startActivity(alertIntent)
                }
            } catch (_: Throwable) {
                try { appCtx.startActivity(alertIntent) } catch (_: Throwable) {}
            }
            // Guaranteed full-screen overlay fallback if OS/HyperOS blocks Activity launch while unlocked
            val ovH = activeLoopHandler ?: Handler(Looper.getMainLooper()).also { activeLoopHandler = it }
            ovH.postDelayed({
                if (!ReminderAlertActivity.isShowing) {
                    showOverlayAlert(
                        appCtx = appCtx,
                        id = id,
                        displayTitle = displayTitle,
                        displayBody = adjustedBody,
                        rawTitle = title,
                        rawBody = body,
                        rawVoiceText = voiceText,
                        alertMode = alertMode,
                        volumePercent = volumePercent,
                        showNotification = showNotification,
                        repeatStep = repeatStep,
                        repeatMaxCount = repeatMaxCount,
                        repeatIntervalMinutes = repeatIntervalMinutes,
                        isRepeating = isRepeating,
                        firstTriggerAtMs = firstTriggerAtMs,
                        deadlineAtMs = deadlineAtMs,
                        alertsPerMilestone = alertsPerMilestone,
                    )
                }
            }, 450L)
            if (requireAck) {
                ovH.postDelayed({ dismissOverlayAlert(appCtx) }, 35_000L)
            }
        }

        if ((showNotification || requireAck) && nm != null) {
            val channelId = if (wantSound) {
                "dnt_native_lesson_alarm_sound_v2"
            } else if (requireAck) {
                "dnt_native_reminder_popup_v2"
            } else {
                "dnt_native_lesson_alarm_silent_v1"
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val chName = when {
                    wantSound -> "Báo thức tiết dạy (Chuông báo thức)"
                    requireAck -> "Nhắc thông báo hàng ngày (Bật màn hình)"
                    else -> "Nhắc tiết dạy (Rung / Giọng nói)"
                }
                val ch = NotificationChannel(channelId, chName, NotificationManager.IMPORTANCE_HIGH).apply {
                    enableVibration(true)
                    vibrationPattern = longArrayOf(0L, 500L, 220L, 500L, 220L, 700L)
                    lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                    // Âm báo thức phát trực tiếp qua MediaPlayer(USAGE_ALARM) để đạt âm lượng tối đa như đồng hồ báo thức, không phát chồng qua NotificationChannel
                    setSound(null, null)
                }
                nm.createNotificationChannel(ch)
            }

            val launchIntent = appCtx.packageManager.getLaunchIntentForPackage(appCtx.packageName)
            val contentPi = if (launchIntent != null) PendingIntent.getActivity(appCtx, id, launchIntent, piFlags) else null

            val timeoutMs = if (wantSound) 20_000L else 12_000L
            val builder = NotificationCompat.Builder(appCtx, channelId)
                .setSmallIcon(appCtx.applicationInfo.icon)
                .setContentTitle(displayTitle)
                .setContentText(displayBody)
                .setStyle(NotificationCompat.BigTextStyle().bigText(displayBody))
                .setPriority(NotificationCompat.PRIORITY_MAX)
                .setCategory(NotificationCompat.CATEGORY_ALARM)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setAutoCancel(!requireAck)
                .setOngoing(requireAck)
                .setSilent(true)
            val ackIntent = Intent(appCtx, VnEduAlarmReceiver::class.java).apply {
                this.action = ACTION_ACK_ALARM
                putExtra("id", id)
            }
            val ackPi = PendingIntent.getBroadcast(appCtx, id + 500_000, ackIntent, piFlags)
            if (requireAck) {
                builder.addAction(0, "✅ Đã nhận (Tắt nhắc)", ackPi)
                if (isRepeating && repeatIntervalMinutes > 0) {
                    val snzIntent = Intent(appCtx, VnEduAlarmReceiver::class.java).apply {
                        this.action = ACTION_SNOOZE_ALARM
                        putExtra("id", id)
                        putExtra("title", title)
                        putExtra("body", body)
                        putExtra("voiceText", voiceText)
                        putExtra("alertMode", alertMode)
                        putExtra("volumePercent", volumePercent)
                        putExtra("showNotification", true)
                        putExtra("repeatIntervalMinutes", repeatIntervalMinutes)
                        putExtra("repeatMaxCount", repeatMaxCount)
                        putExtra("deadlineAtMs", deadlineAtMs)
                        putExtra("alertsPerMilestone", alertsPerMilestone)
                        putExtra("repeatStep", repeatStep)
                        putExtra("firstTriggerAtMs", firstTriggerAtMs)
                    }
                    val snzPi = PendingIntent.getBroadcast(appCtx, id + 600_000, snzIntent, piFlags)
                    builder.addAction(0, "⏰ Nhắc lại ${repeatIntervalMinutes}p", snzPi)
                }
                if (alertPi != null) {
                    builder.setContentIntent(alertPi)
                    builder.setFullScreenIntent(alertPi, true)
                } else {
                    builder.setContentIntent(ackPi)
                }
            } else {
                if (wantSound || effectiveWantVoice) {
                    builder.addAction(0, "🔇 Tắt chuông", ackPi)
                }
                if (autoDismiss) {
                    builder.setTimeoutAfter(timeoutMs)
                }
                if (contentPi != null) {
                    builder.setContentIntent(contentPi)
                    if (wantSound) builder.setFullScreenIntent(contentPi, true)
                }
                if (!wantSound) {
                    builder.setSilent(true)
                }
            }
            nm.notify(id, builder.build())
        }

        // 4. Native Android Vietnamese TTS — speak exactly alertsPerMilestone times, vibrate ONLY while actively speaking
        if (hasVoiceSpeech) {
            val pendingResult = goAsync()
            val pendingFinished = AtomicBoolean(false)
            val finishPending = {
                if (pendingFinished.compareAndSet(false, true)) {
                    try { pendingResult.finish() } catch (_: Throwable) {}
                }
            }
            val finished = AtomicBoolean(false)
            val ttsHolder = arrayOfNulls<TextToSpeech>(1)
            val ttsHandler = activeLoopHandler ?: Handler(Looper.getMainLooper()).also { activeLoopHandler = it }
            val finishAll = {
                if (finished.compareAndSet(false, true)) {
                    stopAlertVibration(appCtx)
                    try {
                        if (activeTts === ttsHolder[0]) activeTts = null
                        ttsHolder[0]?.stop()
                        ttsHolder[0]?.shutdown()
                    } catch (_: Throwable) {}
                    try {
                        activeTtsMediaPlayer?.stop()
                        activeTtsMediaPlayer?.release()
                        activeTtsMediaPlayer = null
                    } catch (_: Throwable) {}
                    try {
                        activeTtsWavFile?.delete()
                        activeTtsWavFile = null
                    } catch (_: Throwable) {}
                    if (activeMediaPlayer == null && activeRingtone == null) {
                        restoreOriginalVolume(appCtx)
                    }
                    try { if (wakeLock?.isHeld == true) wakeLock.release() } catch (_: Throwable) {}
                    finishPending()
                }
            }
            val uttId = "dnt_alarm_$id"
            val totalPlays = alertsPerMilestone.coerceIn(1, 10)
            ttsHolder[0] = TextToSpeech(appCtx) { status ->
                if (status == TextToSpeech.SUCCESS) {
                    val tts = ttsHolder[0]
                    try {
                        activeTts = tts
                        tts?.language = Locale("vi", "VN")
                        tts?.setSpeechRate(0.95f)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                            val spokenMain = normalizeVietnameseClassNamesForTts(adjustedVoiceText)
                            if (volumePercent > 100) {
                                val wavFile = File(appCtx.cacheDir, "dnt_alarm_tts_${id}_${System.currentTimeMillis()}.wav")
                                val synthId = "${uttId}_wav"
                                tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                                    override fun onStart(utteranceId: String?) {}
                                    override fun onDone(utteranceId: String?) {
                                        try { tts?.shutdown() } catch (_: Throwable) {}
                                        if (activeTts === tts) activeTts = null
                                        boostWavFileInPlace(wavFile, volumePercent)
                                        var playedCount = 0
                                        fun playNextWav() {
                                            if (finished.get() || !wavFile.exists() || playedCount >= totalPlays) {
                                                finishAll()
                                                return
                                            }
                                            try {
                                                try { activeTtsMediaPlayer?.stop(); activeTtsMediaPlayer?.release(); activeTtsMediaPlayer = null } catch (_: Throwable) {}
                                                val mp = MediaPlayer()
                                                mp.setAudioAttributes(
                                                    AudioAttributes.Builder()
                                                        .setUsage(AudioAttributes.USAGE_ALARM)
                                                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                                                        .build()
                                                )
                                                mp.setDataSource(wavFile.absolutePath)
                                                mp.setVolume(1.0f, 1.0f)
                                                mp.prepare()
                                                mp.setOnCompletionListener {
                                                    stopAlertVibration(appCtx)
                                                    try { mp.release() } catch (_: Throwable) {}
                                                    if (activeTtsMediaPlayer === mp) activeTtsMediaPlayer = null
                                                    playedCount++
                                                    if (playedCount < totalPlays && !finished.get()) {
                                                        ttsHandler.postDelayed({ playNextWav() }, 1_200L)
                                                    } else {
                                                        try { wavFile.delete() } catch (_: Throwable) {}
                                                        if (activeTtsWavFile === wavFile) activeTtsWavFile = null
                                                        finishAll()
                                                    }
                                                }
                                                mp.start()
                                                if (wantVibrate) startAlertVibration(appCtx, loop = true)
                                                attachMediaPlayerBoost(mp, volumePercent)
                                                activeTtsMediaPlayer = mp
                                                activeTtsWavFile = wavFile
                                            } catch (_: Throwable) {
                                                finishAll()
                                            }
                                        }
                                        ttsHandler.post { playNextWav() }
                                    }
                                    @Deprecated("Deprecated in Java")
                                    override fun onError(utteranceId: String?) {
                                        try { wavFile.delete() } catch (_: Throwable) {}
                                        ttsHandler.post { finishAll() }
                                    }
                                })
                                tts?.synthesizeToFile(spokenMain, Bundle(), wavFile, synthId)
                            } else {
                                tts?.setAudioAttributes(
                                    AudioAttributes.Builder()
                                        .setUsage(AudioAttributes.USAGE_ALARM)
                                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                                        .build()
                                )
                                val params = Bundle().apply {
                                    putInt(TextToSpeech.Engine.KEY_PARAM_STREAM, AudioManager.STREAM_ALARM)
                                    putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, 1.0f)
                                }
                                var playedCount = 0
                                tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                                    override fun onStart(utteranceId: String?) {
                                        if (wantVibrate && !finished.get()) startAlertVibration(appCtx, loop = true)
                                    }
                                    override fun onDone(utteranceId: String?) {
                                        stopAlertVibration(appCtx)
                                        playedCount++
                                        if (playedCount < totalPlays && !finished.get() && activeTts === tts) {
                                            ttsHandler.postDelayed({
                                                if (!finished.get() && activeTts === tts) {
                                                    try {
                                                        tts?.speak(spokenMain, TextToSpeech.QUEUE_FLUSH, params, "${uttId}_$playedCount")
                                                    } catch (_: Throwable) {
                                                        finishAll()
                                                    }
                                                }
                                            }, 1_200L)
                                        } else {
                                            ttsHandler.postDelayed({ finishAll() }, 250L)
                                        }
                                    }
                                    @Deprecated("Deprecated in Java")
                                    override fun onError(utteranceId: String?) {
                                        stopAlertVibration(appCtx)
                                        ttsHandler.post { finishAll() }
                                    }
                                })
                                tts?.speak(spokenMain, TextToSpeech.QUEUE_FLUSH, params, "${uttId}_0")
                            }
                        } else {
                            finishAll()
                        }
                    } catch (_: Throwable) {
                        finishAll()
                    }
                } else {
                    finishAll()
                }
            }
            // Finish BroadcastReceiver PendingResult at 8.5s (<10s ANR limit) without cutting off speech
            Handler(Looper.getMainLooper()).postDelayed({ finishPending() }, 8_500L)
            // Max safety cutoff for speech & vibration scaled to alertsPerMilestone
            val ttsCutoffMs = (totalPlays * 14_000L).coerceIn(20_000L, 90_000L)
            Handler(Looper.getMainLooper()).postDelayed({ finishAll() }, ttsCutoffMs)
        } else {
            Handler(Looper.getMainLooper()).postDelayed({
                try { if (wakeLock?.isHeld == true) wakeLock.release() } catch (_: Throwable) {}
            }, 3_000L)
        }
    }
}
