package vn.dnt.vnedutools.vnedu_tools_dnt

import android.Manifest
import android.app.Activity
import android.app.AlarmManager
import android.app.KeyguardManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.pm.PackageManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.audiofx.DynamicsProcessing
import android.media.audiofx.LoudnessEnhancer
import java.io.File
import java.io.RandomAccessFile
import kotlin.math.log10
import kotlin.math.tanh
import android.media.RingtoneManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import androidx.core.content.FileProvider
import android.provider.OpenableColumns
import android.provider.DocumentsContract
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import org.json.JSONObject
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class MainActivity : FlutterActivity() {
    private val channelName = "vnedu_tools_dnt/permissions"
    private var methodChannel: MethodChannel? = null
    private var pendingOpenTab: String? = null
    private var pendingAuthResult: MethodChannel.Result? = null
    private var pendingFaceScanResult: MethodChannel.Result? = null
    private var pendingPersonCountResult: MethodChannel.Result? = null
    private var pendingIdPhotoResult: MethodChannel.Result? = null
    private var pendingPickJsonResult: MethodChannel.Result? = null
    private var pendingPickGiaoAnResult: MethodChannel.Result? = null
    private var pendingPickGiaoAnFolderResult: MethodChannel.Result? = null
    private var pendingAuthStrictResult: MethodChannel.Result? = null
    private var pendingPickExamImageResult: MethodChannel.Result? = null
    private var pendingDocumentScanResult: MethodChannel.Result? = null
    private var pendingPickRubricFileResult: MethodChannel.Result? = null
    private var pendingSpeechResult: MethodChannel.Result? = null
    private var pendingAudioPermResult: MethodChannel.Result? = null
    private var liveSpeechRecognizer: SpeechRecognizer? = null
    private var liveSpeechActive: Boolean = false
    private var liveSpeechLastRmsMs: Long = 0L
    private var pendingCameraPhotoUri: android.net.Uri? = null
    private val reqDeviceAuth = 4099
    private val reqFaceScan = 4100
    private val reqPersonCount = 4101
    private val reqIdPhoto = 4102
    private val reqPickJson = 4102
    private val reqPickGiaoAn = 4103
    private val reqPickGiaoAnFolder = 4104
    private val reqDeviceAuthStrict = 4105
    private val reqPickExamImage = 4106
    private val reqCaptureExamImage = 4107
    private val reqPickRubricFile = 4108
    private val reqSpeechVi = 4109
    private val reqRecordAudio = 4110
    private val reqDocumentScan = 4111
    private val faceExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile
    private var faceEmbedder: FaceEmbedder? = null
    @Volatile
    private var offlineOcrEngine: OfflineExamOcrEngine? = null

    private fun emitSpeechEvent(payload: Map<String, Any?>) {
        mainHandler.post {
            try {
                methodChannel?.invokeMethod("onSpeechEvent", payload)
            } catch (_: Throwable) {}
        }
    }

    private fun destroyLiveSpeech() {
        try {
            liveSpeechRecognizer?.cancel()
        } catch (_: Throwable) {}
        try {
            liveSpeechRecognizer?.destroy()
        } catch (_: Throwable) {}
        liveSpeechRecognizer = null
        liveSpeechActive = false
    }

    private fun startLiveSpeechInternal(result: MethodChannel.Result?) {
        try {
            if (!SpeechRecognizer.isRecognitionAvailable(this)) {
                result?.success(mapOf("ok" to false, "error" to "Thiết bị chưa bật dịch vụ nhận diện giọng nói Google."))
                return
            }
            destroyLiveSpeech()
            val sr = SpeechRecognizer.createSpeechRecognizer(this)
            sr.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) {
                    liveSpeechActive = true
                    emitSpeechEvent(mapOf("type" to "ready"))
                }

                override fun onBeginningOfSpeech() {
                    emitSpeechEvent(mapOf("type" to "speech_start"))
                }

                override fun onRmsChanged(rmsdB: Float) {
                    val now = System.currentTimeMillis()
                    if (now - liveSpeechLastRmsMs >= 90L) {
                        liveSpeechLastRmsMs = now
                        emitSpeechEvent(mapOf("type" to "rms", "rms" to rmsdB.toDouble()))
                    }
                }

                override fun onBufferReceived(buffer: ByteArray?) {}

                override fun onEndOfSpeech() {
                    emitSpeechEvent(mapOf("type" to "speech_end"))
                }

                override fun onError(error: Int) {
                    liveSpeechActive = false
                    val msg = when (error) {
                        SpeechRecognizer.ERROR_NO_MATCH -> "Không nghe rõ giọng nói."
                        SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "Hết thời gian chờ giọng nói."
                        SpeechRecognizer.ERROR_AUDIO -> "Lỗi thu âm micro."
                        SpeechRecognizer.ERROR_NETWORK,
                        SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "Lỗi mạng khi nhận diện giọng nói."
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "Chưa cấp quyền Micro cho ứng dụng."
                        SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "Bộ nhận diện giọng nói đang bận."
                        else -> "Lỗi nhận diện giọng nói ($error)."
                    }
                    emitSpeechEvent(mapOf("type" to "error", "code" to error, "message" to msg))
                }

                override fun onResults(results: Bundle?) {
                    liveSpeechActive = false
                    val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        ?.map { it.trim() }
                        ?.filter { it.isNotEmpty() }
                        ?: emptyList()
                    emitSpeechEvent(mapOf(
                        "type" to "final",
                        "text" to (matches.firstOrNull() ?: ""),
                        "matches" to matches
                    ))
                }

                override fun onPartialResults(partialResults: Bundle?) {
                    val matches = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        ?.map { it.trim() }
                        ?.filter { it.isNotEmpty() }
                        ?: emptyList()
                    if (matches.isNotEmpty()) {
                        emitSpeechEvent(mapOf(
                            "type" to "partial",
                            "text" to matches.first(),
                            "matches" to matches
                        ))
                    }
                }

                override fun onEvent(eventType: Int, params: Bundle?) {}
            })

            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, "vi-VN")
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, "vi-VN")
                putExtra(RecognizerIntent.EXTRA_ONLY_RETURN_LANGUAGE_PREFERENCE, true)
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
                putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, packageName)
                putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 5000L)
                putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, 4000L)
                putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_MINIMUM_LENGTH_MILLIS, 60000L)
            }
            liveSpeechRecognizer = sr
            liveSpeechActive = true
            sr.startListening(intent)
            result?.success(mapOf("ok" to true))
        } catch (e: Throwable) {
            destroyLiveSpeech()
            result?.success(mapOf("ok" to false, "error" to (e.message ?: "Không khởi động được micro nhận diện giọng nói.")))
        }
    }

    private fun launchApkInstallerDirect(path: String): String {
        return try {
            val apkFile = java.io.File(path)
            if (path.isEmpty() || !apkFile.exists()) {
                "missing"
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                val permIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName")
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(permIntent)
                "need_permission"
            } else {
                val uri = FileProvider.getUriForFile(
                    this,
                    "$packageName.dnt_update_provider",
                    apkFile
                )
                val installIntent = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, "application/vnd.android.package-archive")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                startActivity(installIntent)
                "ok"
            }
        } catch (_: Throwable) {
            "error"
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val installApkPath = intent.getStringExtra("dnt_install_apk_path")?.trim()
        if (!installApkPath.isNullOrEmpty()) {
            intent.removeExtra("dnt_install_apk_path")
            mainHandler.post { launchApkInstallerDirect(installApkPath) }
        }
        val tab = intent.getStringExtra("open_tab")?.trim()
        if (!tab.isNullOrEmpty()) {
            intent.removeExtra("open_tab")
            pendingOpenTab = tab
            mainHandler.post {
                try {
                    methodChannel?.invokeMethod("onOpenTab", tab)
                } catch (_: Throwable) {}
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        try { LiveLessonNotificationHelper.registerScreenOffHook(applicationContext) } catch (_: Throwable) {}
        try { VnEduBgWorker.ensureScheduled(applicationContext) } catch (_: Throwable) {}
        val initInstallApk = intent?.getStringExtra("dnt_install_apk_path")?.trim()
        if (!initInstallApk.isNullOrEmpty()) {
            intent?.removeExtra("dnt_install_apk_path")
            mainHandler.postDelayed({ launchApkInstallerDirect(initInstallApk) }, 350L)
        }
        val initTab = intent?.getStringExtra("open_tab")?.trim()
        if (!initTab.isNullOrEmpty()) {
            pendingOpenTab = initTab
            intent?.removeExtra("open_tab")
        }
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        methodChannel = channel
        channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumePendingOpenTab" -> {
                        val tab = pendingOpenTab
                        pendingOpenTab = null
                        result.success(tab)
                    }
                    "checkPermissions" -> {
                        val notifGranted = NotificationManagerCompat.from(this).areNotificationsEnabled()
                        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                        val ignoringBattery = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            pm?.isIgnoringBatteryOptimizations(packageName) ?: true
                        } else {
                            true
                        }
                        val am = getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                        val canExactAlarm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            am?.canScheduleExactAlarms() ?: true
                        } else {
                            true
                        }
                        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                        val canFullScreen = if (Build.VERSION.SDK_INT >= 34) {
                            nm?.canUseFullScreenIntent() ?: true
                        } else {
                            true
                        }
                        val canDrawOverlays = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            Settings.canDrawOverlays(this)
                        } else {
                            true
                        }
                        val storageGranted = if (Build.VERSION.SDK_INT <= 32) {
                            ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.READ_EXTERNAL_STORAGE
                            ) == PackageManager.PERMISSION_GRANTED
                        } else {
                            true
                        }
                        LiveLessonNotificationHelper.ensureChannelsPublic(applicationContext)
                        var lockChannelOk = true
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm != null) {
                            val ch = nm.getNotificationChannel(LiveLessonNotificationHelper.CHANNEL_ID_LOCKSCREEN)
                            if (ch != null) {
                                lockChannelOk = ch.importance != NotificationManager.IMPORTANCE_NONE &&
                                    ch.importance >= NotificationManager.IMPORTANCE_DEFAULT &&
                                    ch.lockscreenVisibility != android.app.Notification.VISIBILITY_SECRET
                            }
                        }
                        val lockSystemOk = try {
                            Settings.Secure.getInt(contentResolver, "lock_screen_show_notifications", 1) != 0
                        } catch (_: Throwable) { true }
                        val lockScreenNotifAllowed = notifGranted && lockChannelOk && lockSystemOk
                        result.success(
                            mapOf(
                                "notificationsGranted" to notifGranted,
                                "lockScreenNotifAllowed" to lockScreenNotifAllowed,
                                "ignoringBatteryOptimizations" to ignoringBattery,
                                "canScheduleExactAlarms" to canExactAlarm,
                                "canUseFullScreenIntent" to canFullScreen,
                                "canDrawOverlays" to canDrawOverlays,
                                "storageGranted" to storageGranted,
                                "manufacturer" to (Build.MANUFACTURER ?: "")
                            )
                        )
                    }
                    "requestIgnoreBatteryOptimizations" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                                if (pm == null || !pm.isIgnoringBatteryOptimizations(packageName)) {
                                    val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                                        data = Uri.parse("package:$packageName")
                                    }
                                    startActivity(intent)
                                }
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            try {
                                val fallback = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                                startActivity(fallback)
                                result.success(true)
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    "requestExactAlarmPermission" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                val intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                                startActivity(intent)
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "openAppNotificationSettings" -> {
                        try {
                            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                }
                            } else {
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "requestFullScreenIntentPermission" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= 34) {
                                val intent = Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                                startActivity(intent)
                            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                }
                                startActivity(intent)
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            try {
                                startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                    data = Uri.parse("package:$packageName")
                                })
                                result.success(true)
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    "requestOverlayPermission" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                    Uri.parse("package:$packageName")
                                )
                                startActivity(intent)
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "openAppDetailsSettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = Uri.parse("package:$packageName")
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "openAppBatterySettings" -> {
                        try {
                            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                            } else {
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            try {
                                startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                    data = Uri.parse("package:$packageName")
                                })
                                result.success(true)
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    "requestStoragePermission" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= 33) {
                                androidx.core.app.ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(android.Manifest.permission.READ_MEDIA_IMAGES),
                                    4012
                                )
                            } else {
                                androidx.core.app.ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(android.Manifest.permission.READ_EXTERNAL_STORAGE),
                                    4012
                                )
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "getDefaultAlarmSoundUri" -> {
                        try {
                            val uri = android.media.RingtoneManager.getDefaultUri(android.media.RingtoneManager.TYPE_ALARM)
                                ?: android.media.RingtoneManager.getDefaultUri(android.media.RingtoneManager.TYPE_NOTIFICATION)
                            result.success(uri?.toString() ?: "content://settings/system/alarm_alert")
                        } catch (_: Exception) {
                            result.success("content://settings/system/alarm_alert")
                        }
                    }
                    "vibrateAlarm" -> {
                        try {
                            val vib = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                val vm = getSystemService(android.content.Context.VIBRATOR_MANAGER_SERVICE) as? android.os.VibratorManager
                                vm?.defaultVibrator
                            } else {
                                @Suppress("DEPRECATION")
                                getSystemService(android.content.Context.VIBRATOR_SERVICE) as? android.os.Vibrator
                            }
                            if (vib != null && vib.hasVibrator()) {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                    vib.vibrate(android.os.VibrationEffect.createWaveform(longArrayOf(0, 400, 200, 400), -1))
                                } else {
                                    @Suppress("DEPRECATION")
                                    vib.vibrate(longArrayOf(0, 400, 200, 400), -1)
                                }
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "ackAllActiveReminders" -> {
                        try {
                            val nm = androidx.core.app.NotificationManagerCompat.from(this)
                            for (nid in 8000..8099) {
                                nm.cancel(nid)
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "checkLiveLessonLockScreenPermission" -> {
                        try {
                            LiveLessonNotificationHelper.ensureChannelsPublic(applicationContext)
                            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                            val appEnabled = androidx.core.app.NotificationManagerCompat.from(applicationContext).areNotificationsEnabled()
                            var channelEnabled = true
                            var channelLockVisible = true
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm != null) {
                                val ch = nm.getNotificationChannel(LiveLessonNotificationHelper.CHANNEL_ID_LOCKSCREEN)
                                if (ch != null) {
                                    channelEnabled = ch.importance != NotificationManager.IMPORTANCE_NONE &&
                                        ch.importance >= NotificationManager.IMPORTANCE_DEFAULT
                                    channelLockVisible = ch.lockscreenVisibility != android.app.Notification.VISIBILITY_SECRET
                                }
                            }
                            val lockSystemEnabled = try {
                                Settings.Secure.getInt(contentResolver, "lock_screen_show_notifications", 1) != 0
                            } catch (_: Throwable) { true }
                            val mfg = (Build.MANUFACTURER ?: "").lowercase()
                            val isXiaomi = mfg.contains("xiaomi") || mfg.contains("redmi") || mfg.contains("poco")
                            result.success(hashMapOf(
                                "appNotifEnabled" to appEnabled,
                                "channelEnabled" to channelEnabled,
                                "channelLockVisible" to channelLockVisible,
                                "lockScreenSystemEnabled" to lockSystemEnabled,
                                "isXiaomi" to isXiaomi
                            ))
                        } catch (_: Throwable) {
                            result.success(hashMapOf(
                                "appNotifEnabled" to true,
                                "channelEnabled" to true,
                                "channelLockVisible" to true,
                                "lockScreenSystemEnabled" to true,
                                "isXiaomi" to false
                            ))
                        }
                    }
                    "openLiveLessonChannelSettings" -> {
                        try {
                            val openChannelDirectly = call.argument<Boolean>("openChannelDirectly") == true
                            LiveLessonNotificationHelper.ensureChannelsPublic(applicationContext)
                            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                if (openChannelDirectly) {
                                    Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).apply {
                                        putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                        putExtra(Settings.EXTRA_CHANNEL_ID, LiveLessonNotificationHelper.CHANNEL_ID_LOCKSCREEN)
                                    }
                                } else {
                                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                        putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                    }
                                }
                            } else {
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Throwable) {
                            try {
                                startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                })
                                result.success(true)
                            } catch (_: Throwable) {
                                result.success(false)
                            }
                        }
                    }
                    "testLiveLessonLockScreen" -> {
                        try {
                            val ok = LiveLessonNotificationHelper.scheduleTestIn5Seconds(applicationContext)
                            result.success(ok)
                        } catch (_: Throwable) {
                            result.success(false)
                        }
                    }
                    "ensureBackgroundWorkerScheduled" -> {
                        try {
                            VnEduBgWorker.ensureScheduled(applicationContext)
                            result.success(true)
                        } catch (_: Throwable) {
                            result.success(false)
                        }
                    }
                    "scheduleNativeLessonAlarm" -> {
                        try {
                            val id = (call.argument<Number>("id")?.toInt()) ?: 1000
                            val triggerAtMs = (call.argument<Number>("triggerAtMs")?.toLong()) ?: 0L
                            val title = call.argument<String>("title") ?: "Chuẩn bị vào tiết"
                            val body = call.argument<String>("body") ?: ""
                            val voiceText = call.argument<String>("voiceText") ?: ""
                            val alertMode = call.argument<String>("alertMode") ?: "sound_vibrate"
                            val volumePercent = (call.argument<Number>("volumePercent")?.toInt() ?: 100).coerceIn(0, 500)
                            val showNotification = call.argument<Boolean>("showNotification") ?: true
                            val autoDismiss = call.argument<Boolean>("autoDismiss") ?: true
                            val repeatIntervalMinutes = (call.argument<Number>("repeatIntervalMinutes")?.toInt() ?: 0).coerceIn(0, 60)
                            val repeatMaxCount = (call.argument<Number>("repeatMaxCount")?.toInt() ?: 0).coerceIn(0, 30)
                            val deadlineAtMs = (call.argument<Number>("deadlineAtMs")?.toLong() ?: 0L).coerceAtLeast(0L)
                            val alertsPerMilestone = (call.argument<Number>("alertsPerMilestone")?.toInt() ?: 1).coerceIn(1, 10)
                            val requireAck = call.argument<Boolean>("requireAck") ?: (repeatIntervalMinutes > 0 && (deadlineAtMs > 0L || repeatMaxCount > 1))
                            if (triggerAtMs > System.currentTimeMillis()) {
                                val intent = Intent(applicationContext, VnEduAlarmReceiver::class.java).apply {
                                    putExtra("id", id)
                                    putExtra("title", title)
                                    putExtra("body", body)
                                    putExtra("voiceText", voiceText)
                                    putExtra("alertMode", alertMode)
                                    putExtra("volumePercent", volumePercent)
                                    putExtra("showNotification", showNotification)
                                    putExtra("autoDismiss", autoDismiss)
                                    putExtra("repeatIntervalMinutes", repeatIntervalMinutes)
                                    putExtra("repeatMaxCount", repeatMaxCount)
                                    putExtra("deadlineAtMs", deadlineAtMs)
                                    putExtra("alertsPerMilestone", alertsPerMilestone)
                                    putExtra("repeatStep", 1)
                                    putExtra("requireAck", requireAck)
                                    putExtra("firstTriggerAtMs", triggerAtMs)
                                }
                                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                                val pi = PendingIntent.getBroadcast(applicationContext, id, intent, flags)
                                val am = getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                                if (am != null) {
                                    try {
                                        val showIntent = packageManager.getLaunchIntentForPackage(packageName) ?: Intent(applicationContext, MainActivity::class.java)
                                        val showPi = PendingIntent.getActivity(applicationContext, 0, showIntent, flags)
                                        am.setAlarmClock(AlarmManager.AlarmClockInfo(triggerAtMs, showPi), pi)
                                    } catch (_: SecurityException) {
                                        try {
                                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                                            } else {
                                                am.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                                            }
                                        } catch (_: Exception) {}
                                    }
                                }
                                val prefs = getSharedPreferences("dnt_native_alarms", Context.MODE_PRIVATE)
                                val ids = (prefs.getStringSet("ids", emptySet()) ?: emptySet()).toMutableSet()
                                ids.add(id.toString())
                                val payload = JSONObject().apply {
                                    put("id", id)
                                    put("triggerAtMs", triggerAtMs)
                                    put("title", title)
                                    put("body", body)
                                    put("voiceText", voiceText)
                                    put("alertMode", alertMode)
                                    put("volumePercent", volumePercent)
                                    put("showNotification", showNotification)
                                    put("autoDismiss", autoDismiss)
                                    put("repeatIntervalMinutes", repeatIntervalMinutes)
                                    put("repeatMaxCount", repeatMaxCount)
                                    put("deadlineAtMs", deadlineAtMs)
                                    put("alertsPerMilestone", alertsPerMilestone)
                                    put("repeatStep", 1)
                                    put("requireAck", requireAck)
                                    put("firstTriggerAtMs", triggerAtMs)
                                }.toString()
                                prefs.edit().putStringSet("ids", ids).putString("alarm_$id", payload).apply()
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "cancelNativeLessonAlarms" -> {
                        try {
                            val prefs = getSharedPreferences("dnt_native_alarms", Context.MODE_PRIVATE)
                            val ids = prefs.getStringSet("ids", emptySet()) ?: emptySet()
                            val am = getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                            val flags = PendingIntent.FLAG_NO_CREATE or
                                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                            val kept = mutableSetOf<String>()
                            val ed = prefs.edit()
                            for (idStr in ids) {
                                val id = idStr.toIntOrNull() ?: continue
                                if (id >= 80000) {
                                    kept.add(idStr)
                                    continue
                                }
                                val intent = Intent(applicationContext, VnEduAlarmReceiver::class.java)
                                val pi = PendingIntent.getBroadcast(applicationContext, id, intent, flags)
                                if (pi != null) {
                                    am?.cancel(pi)
                                    pi.cancel()
                                }
                                ed.remove("alarm_$idStr")
                            }
                            ed.putStringSet("ids", kept).apply()
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "installApk" -> {
                        try {
                            val path = (call.argument<String>("path") ?: "").trim()
                            val apkFile = java.io.File(path)
                            if (path.isEmpty() || !apkFile.exists()) {
                                result.success("not_found")
                            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                                try {
                                    val permIntent = Intent(
                                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                        Uri.parse("package:$packageName")
                                    ).apply {
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    startActivity(permIntent)
                                } catch (_: Exception) {}
                                result.success("need_permission")
                            } else {
                                val uri = FileProvider.getUriForFile(
                                    this,
                                    "$packageName.dnt_update_provider",
                                    apkFile
                                )
                                val installIntent = Intent(Intent.ACTION_VIEW).apply {
                                    setDataAndType(uri, "application/vnd.android.package-archive")
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                startActivity(installIntent)
                                result.success("ok")
                            }
                        } catch (_: Exception) {
                            result.success("error")
                        }
                    }
                    "verifyApkIntegrity" -> {
                        val path = (call.argument<String>("path") ?: "").trim()
                        val expectedSize = (call.argument<Number>("expectedSize")?.toLong() ?: 0L)
                        val expectedSha256 = (call.argument<String>("expectedSha256") ?: "").trim().lowercase()
                        Thread {
                            val ok = try {
                                val f = java.io.File(path)
                                if (!f.exists() || !f.isFile) {
                                    false
                                } else {
                                    val len = f.length()
                                    val sizeOk = len >= 5L * 1024L * 1024L && (expectedSize <= 0L || len == expectedSize)
                                    if (!sizeOk) {
                                        false
                                    } else {
                                        val zipOk = try {
                                            java.util.zip.ZipFile(f).use { zf ->
                                                zf.getEntry("AndroidManifest.xml") != null
                                            }
                                        } catch (_: Throwable) { false }
                                        val pkgOk = if (zipOk) {
                                            try {
                                                @Suppress("DEPRECATION")
                                                packageManager.getPackageArchiveInfo(f.absolutePath, 0) != null
                                            } catch (_: Throwable) { false }
                                        } else false
                                        val shaOk = if (pkgOk && expectedSha256.length == 64) {
                                            val md = java.security.MessageDigest.getInstance("SHA-256")
                                            val buf = ByteArray(64 * 1024)
                                            java.io.FileInputStream(f).use { fis ->
                                                while (true) {
                                                    val r = fis.read(buf)
                                                    if (r <= 0) break
                                                    md.update(buf, 0, r)
                                                }
                                            }
                                            val actual = md.digest().joinToString("") { "%02x".format(it) }
                                            actual.equals(expectedSha256, ignoreCase = true)
                                        } else pkgOk
                                        zipOk && pkgOk && shaOk
                                    }
                                }
                            } catch (_: Throwable) { false }
                            runOnUiThread { result.success(ok) }
                        }.start()
                    }
                    "showUpdateReadyNotification" -> {
                        try {
                            val ver = (call.argument<String>("version") ?: "").trim()
                            val path = (call.argument<String>("path") ?: "").trim()
                            val apkFile = java.io.File(path)
                            if (path.isEmpty() || !apkFile.exists()) {
                                result.success(false)
                            } else {
                                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                                val channelId = "dnt_app_update_v1"
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm != null) {
                                    val ch = NotificationChannel(
                                        channelId,
                                        "Cập nhật phiên bản mới",
                                        NotificationManager.IMPORTANCE_HIGH
                                    ).apply {
                                        description = "Thông báo 1 chạm để cài đặt bản cập nhật mới"
                                        enableVibration(true)
                                        setShowBadge(true)
                                    }
                                    nm.createNotificationChannel(ch)
                                }

                                val tapIntent = Intent(this, MainActivity::class.java).apply {
                                    putExtra("dnt_install_apk_path", apkFile.absolutePath)
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                                }

                                val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                                val installPi = PendingIntent.getActivity(this, 8950, tapIntent, piFlags)

                                val iconRes = resources.getIdentifier("ic_launcher", "mipmap", packageName)
                                    .takeIf { it != 0 } ?: android.R.drawable.stat_sys_download_done
                                val title = if (ver.isNotEmpty()) "Đã tải xong bản cập nhật v$ver" else "Đã tải xong bản cập nhật mới"
                                val notif = NotificationCompat.Builder(this, channelId)
                                    .setSmallIcon(iconRes)
                                    .setContentTitle(title)
                                    .setContentText("Chạm vào đây để cài đặt bản cập nhật ngay.")
                                    .setPriority(NotificationCompat.PRIORITY_HIGH)
                                    .setCategory(NotificationCompat.CATEGORY_STATUS)
                                    .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                                    .setAutoCancel(true)
                                    .setContentIntent(installPi)
                                    .addAction(0, "Cài đặt ngay", installPi)
                                    .build()
                                nm?.notify(8950, notif)
                                result.success(true)
                            }
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "syncLiveLessonNotification" -> {
                        try {
                            val enabled = call.argument<Boolean>("enabled") ?: true
                            val scheduleJson = call.argument<String>("scheduleJson") ?: "[]"
                            val displayMode = call.argument<String>("displayMode")
                                ?: (if (enabled) "shade_and_lockscreen" else "off")
                            LiveLessonNotificationHelper.saveAndRefresh(
                                applicationContext,
                                enabled,
                                scheduleJson,
                                displayMode
                            )
                            result.success(true)
                        } catch (_: Throwable) {
                            result.success(false)
                        }
                    }
                    "cancelNativeAlarmRange" -> {
                        try {
                            val minId = call.argument<Number>("minId")?.toInt() ?: 80000
                            val maxId = call.argument<Number>("maxId")?.toInt() ?: 89999
                            val prefs = getSharedPreferences("dnt_native_alarms", Context.MODE_PRIVATE)
                            val ids = prefs.getStringSet("ids", emptySet()) ?: emptySet()
                            val am = getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                            val flags = PendingIntent.FLAG_NO_CREATE or
                                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                            val kept = mutableSetOf<String>()
                            val ed = prefs.edit()
                            for (idStr in ids) {
                                val id = idStr.toIntOrNull() ?: continue
                                if (id in minId..maxId) {
                                    val intent = Intent(applicationContext, VnEduAlarmReceiver::class.java)
                                    val pi = PendingIntent.getBroadcast(applicationContext, id, intent, flags)
                                    if (pi != null) {
                                        am?.cancel(pi)
                                        pi.cancel()
                                    }
                                    try { nm?.cancel(id) } catch (_: Throwable) {}
                                    ed.remove("alarm_$idStr")
                                } else {
                                    kept.add(idStr)
                                }
                            }
                            ed.putStringSet("ids", kept).apply()
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "renderPdfBase64Pages" -> {
                        val b64 = call.argument<String>("base64") ?: ""
                        val maxPages = (call.argument<Number>("maxPages")?.toInt() ?: 15).coerceIn(1, 30)
                        if (b64.isBlank()) {
                            result.success(mapOf("ok" to false, "error" to "Dữ liệu PDF trống"))
                            return@setMethodCallHandler
                        }
                        Thread {
                            var tmpFile: java.io.File? = null
                            var pfd: android.os.ParcelFileDescriptor? = null
                            var renderer: android.graphics.pdf.PdfRenderer? = null
                            try {
                                val bytes = android.util.Base64.decode(b64, android.util.Base64.DEFAULT)
                                tmpFile = java.io.File(cacheDir, "dnt_pdf_pv_${System.currentTimeMillis()}.pdf")
                                tmpFile.writeBytes(bytes)
                                pfd = android.os.ParcelFileDescriptor.open(tmpFile, android.os.ParcelFileDescriptor.MODE_READ_ONLY)
                                renderer = android.graphics.pdf.PdfRenderer(pfd)
                                val totalPages = renderer.pageCount
                                val renderCount = minOf(totalPages, maxPages)
                                val pages = ArrayList<String>(renderCount)
                                for (i in 0 until renderCount) {
                                    val page = renderer.openPage(i)
                                    try {
                                        val targetW = 1150
                                        val scale = if (page.width > 0) targetW.toFloat() / page.width.toFloat() else 1.5f
                                        val w = maxOf(1, (page.width * scale).toInt())
                                        val h = maxOf(1, (page.height * scale).toInt())
                                        val bmp = android.graphics.Bitmap.createBitmap(w, h, android.graphics.Bitmap.Config.ARGB_8888)
                                        val canvas = android.graphics.Canvas(bmp)
                                        canvas.drawColor(android.graphics.Color.WHITE)
                                        page.render(bmp, null, null, android.graphics.pdf.PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                        val baos = java.io.ByteArrayOutputStream()
                                        bmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, 86, baos)
                                        bmp.recycle()
                                        val jpgB64 = android.util.Base64.encodeToString(baos.toByteArray(), android.util.Base64.NO_WRAP)
                                        pages.add("data:image/jpeg;base64,$jpgB64")
                                    } finally {
                                        page.close()
                                    }
                                }
                                runOnUiThread {
                                    result.success(mapOf("ok" to true, "pages" to pages, "pageCount" to totalPages))
                                }
                            } catch (e: Throwable) {
                                runOnUiThread {
                                    result.success(mapOf("ok" to false, "error" to (e.message ?: "Không đọc được tệp PDF")))
                                }
                            } finally {
                                try { renderer?.close() } catch (_: Throwable) {}
                                try { pfd?.close() } catch (_: Throwable) {}
                                try { tmpFile?.delete() } catch (_: Throwable) {}
                            }
                        }.start()
                    }
                    "copyRichClipboard" -> {
                        try {
                            val text = call.argument<String>("text") ?: ""
                            val html = call.argument<String>("html") ?: ""
                            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                            if (cm != null) {
                                val clip = if (html.isNotBlank()) {
                                    ClipData.newHtmlText("VnEdu Tools - DNT", text, html)
                                } else {
                                    ClipData.newPlainText("VnEdu Tools - DNT", text)
                                }
                                cm.setPrimaryClip(clip)
                                result.success(true)
                            } else {
                                result.success(false)
                            }
                        } catch (_: Throwable) {
                            result.success(false)
                        }
                    }
                    "authenticateDevice" -> {
                        try {
                            val title = call.argument<String>("title") ?: "Xác minh danh tính"
                            val reason = call.argument<String>("reason") ?: "Xác minh khóa màn hình để xem mật khẩu vnEdu"
                            val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                            if (km == null || !km.isDeviceSecure) {
                                result.success(true)
                            } else {
                                @Suppress("DEPRECATION")
                                val intent = km.createConfirmDeviceCredentialIntent(title, reason)
                                if (intent == null) {
                                    result.success(true)
                                } else {
                                    pendingAuthResult?.success(false)
                                    pendingAuthResult = result
                                    @Suppress("DEPRECATION")
                                    startActivityForResult(intent, reqDeviceAuth)
                                }
                            }
                        } catch (_: Throwable) {
                            pendingAuthResult = null
                            result.success(false)
                        }
                    }
                    "extractFaceEmbedding" -> {
                        val bytes = call.argument<ByteArray>("imageBytes")
                        if (bytes == null || bytes.size < 100) {
                            result.success(null)
                        } else {
                            faceExecutor.execute {
                                try {
                                    val emb = faceEmbedder ?: FaceEmbedder(applicationContext).also { faceEmbedder = it }
                                    emb.detectAndExtractFromBytes(bytes) { vec ->
                                        mainHandler.post {
                                            if (vec != null) {
                                                result.success(vec.map { it.toDouble() })
                                            } else {
                                                result.success(null)
                                            }
                                        }
                                    }
                                } catch (_: Throwable) {
                                    mainHandler.post { result.success(null) }
                                }
                            }
                        }
                    }
                    "extractFaceEmbeddingsMulti" -> {
                        val bytes = call.argument<ByteArray>("imageBytes")
                        val rawModels = call.argument<List<Map<String, Any?>>>("models")
                        if (bytes == null || bytes.size < 100) {
                            result.success(null)
                        } else {
                            val specs = mutableListOf<FaceEmbedder.ModelSpec>()
                            if (rawModels != null) {
                                for (m in rawModels) {
                                    val mid = (m["id"] as? String)?.trim() ?: ""
                                    val mpath = (m["path"] as? String)?.trim() ?: ""
                                    if (mid.isNotEmpty()) {
                                        specs.add(FaceEmbedder.ModelSpec(mid, mpath))
                                    }
                                }
                            }
                            if (specs.isEmpty()) {
                                specs.add(FaceEmbedder.ModelSpec("arcface_mbf", ""))
                            }
                            faceExecutor.execute {
                                try {
                                    val emb = faceEmbedder ?: FaceEmbedder(applicationContext).also { faceEmbedder = it }
                                    emb.detectAndExtractMultiFromBytes(bytes, specs) { map ->
                                        mainHandler.post {
                                            if (map.isNotEmpty()) {
                                                val out = HashMap<String, List<Double>>()
                                                for ((k, vec) in map) {
                                                    out[k] = vec.map { it.toDouble() }
                                                }
                                                result.success(out)
                                            } else {
                                                result.success(null)
                                            }
                                        }
                                    }
                                } catch (_: Throwable) {
                                    mainHandler.post { result.success(null) }
                                }
                            }
                        }
                    }
                    "openLiveFaceScanner" -> {
                        try {
                            // Giải phóng session ONNX nền của MainActivity trước khi mở màn hình quét để tránh nhân đôi RAM gây văng app
                            faceExecutor.execute {
                                try { faceEmbedder?.close() } catch (_: Throwable) {}
                                faceEmbedder = null
                            }
                            val studentsFilePath = call.argument<String>("studentsFilePath") ?: ""
                            val classFilter = call.argument<String>("classFilter") ?: ""
                            val startMode = call.argument<String>("startMode") ?: "camera"
                            val modelsJson = call.argument<String>("modelsJson") ?: ""
                            val ensembleMode = call.argument<Boolean>("ensembleMode") ?: true
                            val attendanceMode = call.argument<Boolean>("attendanceMode") ?: false
                            val attendanceClassName = call.argument<String>("attendanceClassName") ?: ""
                            val attendanceRosterCount = call.argument<Int>("attendanceRosterCount") ?: 0
                            pendingFaceScanResult?.success(null)
                            pendingFaceScanResult = result
                            val intent = Intent(this, FaceScanActivity::class.java).apply {
                                putExtra("studentsFilePath", studentsFilePath)
                                putExtra("classFilter", classFilter)
                                putExtra("startMode", startMode)
                                putExtra("modelsJson", modelsJson)
                                putExtra("ensembleMode", ensembleMode)
                                putExtra("attendanceMode", attendanceMode)
                                putExtra("attendanceClassName", attendanceClassName)
                                putExtra("attendanceRosterCount", attendanceRosterCount)
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqFaceScan)
                        } catch (_: Throwable) {
                            pendingFaceScanResult = null
                            result.success(null)
                        }
                    }
                    "openPersonCounter" -> {
                        try {
                            faceExecutor.execute {
                                try { faceEmbedder?.close() } catch (_: Throwable) {}
                                faceEmbedder = null
                            }
                            val className = call.argument<String>("className") ?: ""
                            val rosterCount = call.argument<Int>("rosterCount") ?: 0
                            val startMode = call.argument<String>("startMode") ?: "camera"
                            pendingPersonCountResult?.success(null)
                            pendingPersonCountResult = result
                            val intent = Intent(this, PersonCounterActivity::class.java).apply {
                                putExtra("className", className)
                                putExtra("rosterCount", rosterCount)
                                putExtra("startMode", startMode)
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqPersonCount)
                        } catch (_: Throwable) {
                            pendingPersonCountResult = null
                            result.success(null)
                        }
                    }
                    "openIdPhotoStudio" -> {
                        try {
                            val studentName = call.argument<String>("studentName") ?: ""
                            val className = call.argument<String>("className") ?: ""
                            val startMode = call.argument<String>("startMode") ?: "camera"
                            pendingIdPhotoResult?.success(null)
                            pendingIdPhotoResult = result
                            val intent = Intent(this, IdPhotoStudioActivity::class.java).apply {
                                putExtra("studentName", studentName)
                                putExtra("className", className)
                                putExtra("startMode", startMode)
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqIdPhoto)
                        } catch (_: Throwable) {
                            pendingIdPhotoResult = null
                            result.success(null)
                        }
                    }
                    "openSmartCaApp" -> {
                        try {
                            val pkgCandidates = listOf(
                                "com.vnptit.vnpt_kyso_v2",
                                "com.vnptit.vnpt_kyso",
                                "vn.vnpt.smartca",
                                "com.vnpt.smartca",
                                "com.vnptit.smartca",
                                "vn.com.vnpt.smartca",
                                "com.vnpt.vnptsmartca"
                            )
                            var launchIntent: Intent? = null
                            for (pkg in pkgCandidates) {
                                launchIntent = packageManager.getLaunchIntentForPackage(pkg)
                                if (launchIntent != null) break
                            }
                            if (launchIntent == null) {
                                val mainIntent = Intent(Intent.ACTION_MAIN, null).apply {
                                    addCategory(Intent.CATEGORY_LAUNCHER)
                                }
                                val apps = packageManager.queryIntentActivities(mainIntent, 0)
                                for (ri in apps) {
                                    val pn = ri.activityInfo?.packageName ?: ""
                                    val lbl = ri.loadLabel(packageManager)?.toString() ?: ""
                                    if (pn.contains("smartca", ignoreCase = true) || lbl.contains("smartca", ignoreCase = true)) {
                                        launchIntent = packageManager.getLaunchIntentForPackage(pn)
                                        if (launchIntent != null) break
                                    }
                                }
                            }
                            if (launchIntent != null) {
                                launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(launchIntent)
                                result.success(true)
                            } else {
                                result.success(false)
                            }
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "bringAppToForeground" -> {
                        try {
                            val selfIntent = packageManager.getLaunchIntentForPackage(packageName)
                                ?: Intent(this, MainActivity::class.java)
                            selfIntent.addFlags(
                                Intent.FLAG_ACTIVITY_NEW_TASK or
                                Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                                Intent.FLAG_ACTIVITY_SINGLE_TOP
                            )
                            startActivity(selfIntent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "getNetworkType" -> {
                        try {
                            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                            var netType = "none"
                            if (cm != null) {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                    val net = cm.activeNetwork
                                    val caps = if (net != null) cm.getNetworkCapabilities(net) else null
                                    if (caps != null) {
                                        netType = when {
                                            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                                            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "wifi"
                                            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobile"
                                            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) ->
                                                if (cm.isActiveNetworkMetered) "mobile" else "wifi"
                                            else -> "none"
                                        }
                                    }
                                } else {
                                    @Suppress("DEPRECATION")
                                    val info = cm.activeNetworkInfo
                                    @Suppress("DEPRECATION")
                                    if (info != null && info.isConnected) {
                                        netType = if (info.type == ConnectivityManager.TYPE_WIFI || info.type == ConnectivityManager.TYPE_ETHERNET) "wifi" else "mobile"
                                    }
                                }
                            }
                            result.success(netType)
                        } catch (_: Throwable) {
                            result.success("wifi")
                        }
                    }
                    "pickJsonFile" -> {
                        try {
                            pendingPickJsonResult?.success(null)
                            pendingPickJsonResult = result
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf("application/json", "text/plain", "application/octet-stream")
                                )
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqPickJson)
                        } catch (e: Exception) {
                            pendingPickJsonResult = null
                            result.success(mapOf("ok" to false, "error" to (e.message ?: "Không mở được trình chọn tệp")))
                        }
                    }
                    "pickGiaoAnFiles" -> {
                        try {
                            pendingPickGiaoAnResult?.success(null)
                            pendingPickGiaoAnResult = result
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf(
                                        "application/msword",
                                        "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
                                    )
                                )
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqPickGiaoAn)
                        } catch (e: Exception) {
                            pendingPickGiaoAnResult = null
                            result.success(mapOf("ok" to false, "error" to (e.message ?: "Không mở được trình chọn tệp giáo án")))
                        }
                    }
                    "pickGiaoAnFolder" -> {
                        try {
                            pendingPickGiaoAnFolderResult?.success(null)
                            pendingPickGiaoAnFolderResult = result
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                                addFlags(
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                                        Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                                )
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqPickGiaoAnFolder)
                        } catch (e: Exception) {
                            pendingPickGiaoAnFolderResult = null
                            result.success(mapOf("ok" to false, "error" to (e.message ?: "Không mở được trình chọn thư mục")))
                        }
                    }
                    "scanGiaoAnFolder" -> {
                        val treeUriStr = call.argument<String>("treeUri") ?: ""
                        if (treeUriStr.isBlank()) {
                            result.success(mapOf("ok" to false, "error" to "Chưa chọn thư mục giáo án"))
                        } else {
                            faceExecutor.execute {
                                try {
                                    val treeUri = android.net.Uri.parse(treeUriStr)
                                    val rootDocId = DocumentsContract.getTreeDocumentId(treeUri)
                                    val allowedExt = setOf("doc", "docx")
                                    val found = mutableListOf<Map<String, Any>>()

                                    fun walkDir(parentDocId: String, relPrefix: String, depth: Int) {
                                        if (depth > 4 || found.size >= 500) return
                                        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
                                        val proj = arrayOf(
                                            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                                            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                                            DocumentsContract.Document.COLUMN_MIME_TYPE,
                                            DocumentsContract.Document.COLUMN_SIZE
                                        )
                                        contentResolver.query(childrenUri, proj, null, null, null)?.use { cursor ->
                                            while (cursor.moveToNext() && found.size < 500) {
                                                val docId = cursor.getString(0) ?: continue
                                                val name = cursor.getString(1) ?: ""
                                                val mime = cursor.getString(2) ?: ""
                                                val size = if (!cursor.isNull(3)) cursor.getLong(3) else 0L
                                                val relPath = if (relPrefix.isEmpty()) name else "$relPrefix/$name"
                                                if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                                                    walkDir(docId, relPath, depth + 1)
                                                } else {
                                                    val ext = name.substringAfterLast('.', "").lowercase()
                                                    if (!name.startsWith("~$") && ext in allowedExt && size <= 20L * 1024L * 1024L) {
                                                        val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
                                                        found.add(mapOf(
                                                            "uri" to docUri.toString(),
                                                            "name" to name,
                                                            "relativePath" to relPath,
                                                            "mimeType" to mime,
                                                            "size" to size
                                                        ))
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    walkDir(rootDocId, "", 0)
                                    mainHandler.post {
                                        result.success(mapOf("ok" to true, "files" to found))
                                    }
                                } catch (e: Exception) {
                                    mainHandler.post {
                                        result.success(mapOf("ok" to false, "error" to (e.message ?: "Không đọc được thư mục giáo án")))
                                    }
                                }
                            }
                        }
                    }
                    "ensureCoreAiModelsDownloaded" -> {
                        faceExecutor.execute {
                            try {
                                val res = CoreAiModelManager.ensureAllCoreModels(applicationContext)
                                mainHandler.post { result.success(res) }
                            } catch (e: Throwable) {
                                mainHandler.post {
                                    result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi tải mô hình AI")))
                                }
                            }
                        }
                    }
                    "getOfflineOcrStatus" -> {
                        faceExecutor.execute {
                            try {
                                val eng = offlineOcrEngine ?: OfflineExamOcrEngine(applicationContext).also { offlineOcrEngine = it }
                                val st = eng.getStatus()
                                mainHandler.post { result.success(st) }
                            } catch (e: Throwable) {
                                mainHandler.post { result.success(mapOf("detReady" to false, "hwReady" to false, "error" to (e.message ?: "Lỗi kiểm tra OCR"))) }
                            }
                        }
                    }
                    "downloadOfflineOcrModels" -> {
                        faceExecutor.execute {
                            try {
                                val eng = offlineOcrEngine ?: OfflineExamOcrEngine(applicationContext).also { offlineOcrEngine = it }
                                val res = eng.downloadHandwritingModels()
                                mainHandler.post { result.success(res) }
                            } catch (e: Throwable) {
                                mainHandler.post { result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi tải mô hình OCR Offline"))) }
                            }
                        }
                    }
                    "deleteOfflineOcrModels" -> {
                        faceExecutor.execute {
                            try {
                                val eng = offlineOcrEngine ?: OfflineExamOcrEngine(applicationContext).also { offlineOcrEngine = it }
                                eng.deleteHandwritingModels()
                                mainHandler.post { result.success(mapOf("ok" to true)) }
                            } catch (e: Throwable) {
                                mainHandler.post { result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi xóa mô hình"))) }
                            }
                        }
                    }
                    "runOfflineHandwritingOcr" -> {
                        val imgs = call.argument<List<String>>("imagesBase64") ?: emptyList()
                        val preserveLayout = call.argument<Boolean>("preserveLayout") ?: true
                        if (imgs.isEmpty()) {
                            result.success(mapOf("ok" to false, "error" to "Chưa có ảnh bài làm để nhận diện"))
                        } else {
                            faceExecutor.execute {
                                try {
                                    val eng = offlineOcrEngine ?: OfflineExamOcrEngine(applicationContext).also { offlineOcrEngine = it }
                                    val res = eng.recognizePages(imgs, preserveLayout)
                                    mainHandler.post { result.success(res) }
                                } catch (e: Throwable) {
                                    mainHandler.post { result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi nhận diện chữ viết tay Offline"))) }
                                }
                            }
                        }
                    }
                    "runOfflineOmrScan" -> {
                        val b64 = call.argument<String>("imageBase64") ?: ""
                        val numQ = call.argument<Int>("numQuestions") ?: 20
                        if (b64.isBlank()) {
                            result.success(mapOf("ok" to false, "error" to "Chưa có ảnh phiếu trắc nghiệm"))
                        } else {
                            faceExecutor.execute {
                                try {
                                    val res = OfflineOmrScanner.scanBubbleSheet(b64, numQ)
                                    mainHandler.post { result.success(res) }
                                } catch (e: Throwable) {
                                    mainHandler.post { result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi quét phiếu OMR Offline"))) }
                                }
                            }
                        }
                    }
                    "authenticateDeviceStrict" -> {
                        try {
                            val title = call.argument<String>("title") ?: "Xác thực khóa màn hình"
                            val reason = call.argument<String>("reason") ?: "Xác nhận khóa màn hình để đồng bộ điểm vnEdu"
                            val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                            if (km == null || !km.isDeviceSecure) {
                                result.success(mapOf("ok" to false, "noLockScreen" to true))
                            } else {
                                @Suppress("DEPRECATION")
                                val intent = km.createConfirmDeviceCredentialIntent(title, reason)
                                if (intent == null) {
                                    result.success(mapOf("ok" to false, "noLockScreen" to true))
                                } else {
                                    pendingAuthStrictResult?.success(mapOf("ok" to false, "cancelled" to true))
                                    pendingAuthStrictResult = result
                                    @Suppress("DEPRECATION")
                                    startActivityForResult(intent, reqDeviceAuthStrict)
                                }
                            }
                        } catch (e: Throwable) {
                            pendingAuthStrictResult = null
                            result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi xác thực khóa màn hình")))
                        }
                    }
                    "openSecuritySettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_SECURITY_SETTINGS)
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Throwable) {
                            result.success(false)
                        }
                    }
                    "scanDocumentPages" -> {
                        val maxPages = (call.argument<Int>("maxPages") ?: 6).coerceIn(1, 20)
                        val allowGallery = call.argument<Boolean>("allowGallery") ?: true
                        try {
                            pendingDocumentScanResult?.success(mapOf("ok" to false, "cancelled" to true))
                            pendingDocumentScanResult = result
                            val options = com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions.Builder()
                                .setGalleryImportAllowed(allowGallery)
                                .setPageLimit(maxPages)
                                .setResultFormats(com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions.RESULT_FORMAT_JPEG)
                                .setScannerMode(com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions.SCANNER_MODE_FULL)
                                .build()
                            val scanner = com.google.mlkit.vision.documentscanner.GmsDocumentScanning.getClient(options)
                            scanner.getStartScanIntent(this)
                                .addOnSuccessListener { intentSender ->
                                    try {
                                        @Suppress("DEPRECATION")
                                        startIntentSenderForResult(intentSender, reqDocumentScan, null, 0, 0, 0)
                                    } catch (e: Throwable) {
                                        pendingDocumentScanResult = null
                                        result.success(mapOf(
                                            "ok" to false,
                                            "fallback" to true,
                                            "error" to (e.message ?: "Không mở được bộ quét tài liệu tự động")
                                        ))
                                    }
                                }
                                .addOnFailureListener { e ->
                                    pendingDocumentScanResult = null
                                    result.success(mapOf(
                                        "ok" to false,
                                        "fallback" to true,
                                        "error" to (e.message ?: "Thiết bị chưa hỗ trợ quét tài liệu tự động")
                                    ))
                                }
                        } catch (e: Throwable) {
                            pendingDocumentScanResult = null
                            result.success(mapOf(
                                "ok" to false,
                                "fallback" to true,
                                "error" to (e.message ?: "Không khởi tạo được Google Document Scanner")
                            ))
                        }
                    }
                    "cropImageNormalized" -> {
                        val b64 = call.argument<String>("base64") ?: ""
                        val nl = (call.argument<Double>("left") ?: 0.0).coerceIn(0.0, 0.96)
                        val nt = (call.argument<Double>("top") ?: 0.0).coerceIn(0.0, 0.96)
                        val nw = (call.argument<Double>("width") ?: 1.0).coerceIn(0.04, 1.0 - nl)
                        val nh = (call.argument<Double>("height") ?: 1.0).coerceIn(0.04, 1.0 - nt)
                        if (b64.isBlank()) {
                            result.success(mapOf("ok" to false, "error" to "Thiếu dữ liệu ảnh"))
                        } else {
                            faceExecutor.execute {
                                try {
                                    val raw = android.util.Base64.decode(b64, android.util.Base64.DEFAULT)
                                    val bmp = android.graphics.BitmapFactory.decodeByteArray(raw, 0, raw.size)
                                    if (bmp == null) {
                                        mainHandler.post { result.success(mapOf("ok" to false, "error" to "Không đọc được ảnh")) }
                                        return@execute
                                    }
                                    val x = (nl * bmp.width).toInt().coerceIn(0, (bmp.width - 1).coerceAtLeast(0))
                                    val y = (nt * bmp.height).toInt().coerceIn(0, (bmp.height - 1).coerceAtLeast(0))
                                    val w = (nw * bmp.width).toInt().coerceIn(1, bmp.width - x)
                                    val h = (nh * bmp.height).toInt().coerceIn(1, bmp.height - y)
                                    val cropped = android.graphics.Bitmap.createBitmap(bmp, x, y, w, h)
                                    val baos = java.io.ByteArrayOutputStream()
                                    cropped.compress(android.graphics.Bitmap.CompressFormat.JPEG, 88, baos)
                                    val outW = cropped.width
                                    val outH = cropped.height
                                    if (cropped !== bmp) cropped.recycle()
                                    bmp.recycle()
                                    val outB64 = android.util.Base64.encodeToString(baos.toByteArray(), android.util.Base64.NO_WRAP)
                                    mainHandler.post {
                                        result.success(mapOf(
                                            "ok" to true,
                                            "base64" to outB64,
                                            "width" to outW,
                                            "height" to outH
                                        ))
                                    }
                                } catch (e: Throwable) {
                                    mainHandler.post { result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi cắt ảnh"))) }
                                }
                            }
                        }
                    }
                    "autoCropDoubleSheetPage" -> {
                        val b64 = call.argument<String>("base64") ?: ""
                        val side = (call.argument<String>("side") ?: "left").lowercase()
                        val targetRatio = (call.argument<Double>("aspectRatio") ?: 0.707).coerceIn(0.50, 0.90)
                        if (b64.isBlank()) {
                            result.success(mapOf("ok" to false, "error" to "Thiếu dữ liệu ảnh"))
                        } else {
                            faceExecutor.execute {
                                try {
                                    val raw = android.util.Base64.decode(b64, android.util.Base64.DEFAULT)
                                    val bmp = android.graphics.BitmapFactory.decodeByteArray(raw, 0, raw.size)
                                    if (bmp == null) {
                                        mainHandler.post { result.success(mapOf("ok" to false, "error" to "Không đọc được ảnh")) }
                                        return@execute
                                    }
                                    val origW = bmp.width
                                    val origH = bmp.height
                                    val sw = 240
                                    val sh = ((sw.toDouble() * origH.toDouble()) / origW.toDouble().coerceAtLeast(1.0)).toInt().coerceIn(120, 480)
                                    val small = android.graphics.Bitmap.createScaledBitmap(bmp, sw, sh, true)
                                    val pixels = IntArray(sw * sh)
                                    small.getPixels(pixels, 0, sw, 0, 0, sw, sh)
                                    if (small !== bmp) small.recycle()

                                    val lum = IntArray(sw * sh)
                                    for (i in pixels.indices) {
                                        val c = pixels[i]
                                        val r = (c shr 16) and 0xFF
                                        val g = (c shr 8) and 0xFF
                                        val b = c and 0xFF
                                        lum[i] = (r * 30 + g * 59 + b * 11) / 100
                                    }

                                    // Ước lượng độ sáng nền giấy (vùng giữa) và mặt bàn (viền ngoài)
                                    val centerSamples = ArrayList<Int>(4096)
                                    val borderSamples = ArrayList<Int>(2048)
                                    val x1c = (sw * 0.25).toInt()
                                    val x2c = (sw * 0.75).toInt()
                                    val y1c = (sh * 0.25).toInt()
                                    val y2c = (sh * 0.75).toInt()
                                    val bx = (sw * 0.06).toInt().coerceAtLeast(2)
                                    val by = (sh * 0.06).toInt().coerceAtLeast(2)
                                    for (y in 0 until sh step 2) {
                                        val rowOff = y * sw
                                        for (x in 0 until sw step 2) {
                                            val v = lum[rowOff + x]
                                            if (x in x1c..x2c && y in y1c..y2c) {
                                                centerSamples.add(v)
                                            } else if (x < bx || x >= sw - bx || y < by || y >= sh - by) {
                                                borderSamples.add(v)
                                            }
                                        }
                                    }
                                    centerSamples.sort()
                                    borderSamples.sort()
                                    val paperBright = if (centerSamples.isNotEmpty()) centerSamples[(centerSamples.size * 0.72).toInt().coerceIn(0, centerSamples.size - 1)] else 200
                                    val bgDark = if (borderSamples.isNotEmpty()) borderSamples[(borderSamples.size * 0.25).toInt().coerceIn(0, borderSamples.size - 1)] else 80
                                    val paperThr = (bgDark + ((paperBright - bgDark) * 0.45)).toInt().coerceIn(95, 195)

                                    // Tìm mép trên/dưới bằng dải giữa 20%..80% (chống nhiễu góc rách/gấp)
                                    val mx1 = (sw * 0.20).toInt()
                                    val mx2 = (sw * 0.80).toInt().coerceAtLeast(mx1 + 1)
                                    val mSpan = (mx2 - mx1).toDouble()
                                    fun rowPaperRatio(y: Int): Double {
                                        var cnt = 0
                                        val off = y * sw
                                        for (x in mx1 until mx2) {
                                            if (lum[off + x] >= paperThr) cnt++
                                        }
                                        return cnt / mSpan
                                    }

                                    var topY = (sh * 0.02).toInt()
                                    for (y in 0 until (sh * 0.45).toInt()) {
                                        if (rowPaperRatio(y) >= 0.45 && rowPaperRatio((y + 1).coerceAtMost(sh - 1)) >= 0.45 && rowPaperRatio((y + 2).coerceAtMost(sh - 1)) >= 0.45) {
                                            topY = y
                                            break
                                        }
                                    }
                                    var botY = (sh * 0.98).toInt()
                                    for (y in (sh - 1) downTo (sh * 0.55).toInt()) {
                                        if (rowPaperRatio(y) >= 0.45 && rowPaperRatio((y - 1).coerceAtLeast(0)) >= 0.45 && rowPaperRatio((y - 2).coerceAtLeast(0)) >= 0.45) {
                                            botY = y
                                            break
                                        }
                                    }
                                    var pageH = (botY - topY).toDouble()
                                    if (pageH < sh * 0.45) {
                                        topY = (sh * 0.03).toInt()
                                        botY = (sh * 0.97).toInt()
                                        pageH = (botY - topY).toDouble()
                                    }

                                    val expectedW = (pageH * targetRatio).coerceIn(sw * 0.35, sw.toDouble())
                                    val my1 = (topY + pageH * 0.20).toInt().coerceIn(0, sh - 1)
                                    val my2 = (botY - pageH * 0.20).toInt().coerceIn(my1 + 1, sh)
                                    val mySpan = (my2 - my1).toDouble()
                                    fun colPaperRatio(x: Int): Double {
                                        var cnt = 0
                                        for (y in my1 until my2) {
                                            if (lum[y * sw + x] >= paperThr) cnt++
                                        }
                                        return cnt / mySpan
                                    }
                                    fun colAvgLum(x: Int): Double {
                                        var sum = 0L
                                        for (y in my1 until my2) {
                                            sum += lum[y * sw + x]
                                        }
                                        return sum.toDouble() / mySpan
                                    }

                                    var cropL: Double
                                    var cropR: Double
                                    if (side == "single") {
                                        // Chụp thường khóa kích thước theo Trang 1: tìm cả mép trái & mép phải giấy
                                        var outerL = (sw * 0.02).toDouble()
                                        for (x in 0 until (sw / 2)) {
                                            if (colPaperRatio(x) >= 0.42 && colPaperRatio((x + 1).coerceAtMost(sw - 1)) >= 0.42) {
                                                outerL = x.toDouble()
                                                break
                                            }
                                        }
                                        var outerR = (sw * 0.98).toDouble()
                                        for (x in (sw - 1) downTo (sw / 2)) {
                                            if (colPaperRatio(x) >= 0.42 && colPaperRatio((x - 1).coerceAtLeast(0)) >= 0.42) {
                                                outerR = x.toDouble()
                                                break
                                            }
                                        }
                                        val detW = (outerR - outerL).coerceAtLeast(sw * 0.30)
                                        val cxMid = (outerL + outerR) * 0.5
                                        val finalW = (detW * 0.45 + expectedW * 0.55).coerceIn(sw * 0.35, sw.toDouble())
                                        cropL = (cxMid - finalW * 0.5 - finalW * 0.025).coerceAtLeast(0.0)
                                        cropR = (cxMid + finalW * 0.5 + finalW * 0.025).coerceAtMost(sw.toDouble())
                                    } else if (side == "right") {
                                        // Trang 3: mép ngoài bên PHẢI, gáy giữa bên TRÁI
                                        var outerR = (sw * 0.98).toDouble()
                                        for (x in (sw - 1) downTo (sw / 2)) {
                                            if (colPaperRatio(x) >= 0.45 && colPaperRatio((x - 1).coerceAtLeast(0)) >= 0.45) {
                                                outerR = x.toDouble()
                                                break
                                            }
                                        }
                                        val estSpine = (outerR - expectedW).coerceIn(0.0, (sw - 1).toDouble())
                                        val sMin = (estSpine - expectedW * 0.12).toInt().coerceIn(0, sw - 1)
                                        val sMax = (estSpine + expectedW * 0.12).toInt().coerceIn(sMin, sw - 1)
                                        var minLum = 999.0
                                        var darkX = estSpine
                                        for (x in sMin..sMax) {
                                            val al = colAvgLum(x)
                                            if (al < minLum) {
                                                minLum = al
                                                darkX = x.toDouble()
                                            }
                                        }
                                        val spineX = if (minLum < paperBright - 12.0) (estSpine * 0.55 + darkX * 0.45) else estSpine
                                        cropL = (spineX - expectedW * 0.03).coerceAtLeast(0.0)
                                        cropR = (outerR + expectedW * 0.03).coerceAtMost(sw.toDouble())
                                    } else {
                                        // Trang 2: mép ngoài bên TRÁI, gáy giữa bên PHẢI
                                        var outerL = (sw * 0.02).toDouble()
                                        for (x in 0 until (sw / 2)) {
                                            if (colPaperRatio(x) >= 0.45 && colPaperRatio((x + 1).coerceAtMost(sw - 1)) >= 0.45) {
                                                outerL = x.toDouble()
                                                break
                                            }
                                        }
                                        val estSpine = (outerL + expectedW).coerceIn(1.0, sw.toDouble())
                                        val sMin = (estSpine - expectedW * 0.12).toInt().coerceIn(0, sw - 1)
                                        val sMax = (estSpine + expectedW * 0.12).toInt().coerceIn(sMin, sw - 1)
                                        var minLum = 999.0
                                        var darkX = estSpine
                                        for (x in sMin..sMax) {
                                            val al = colAvgLum(x)
                                            if (al < minLum) {
                                                minLum = al
                                                darkX = x.toDouble()
                                            }
                                        }
                                        val spineX = if (minLum < paperBright - 12.0) (estSpine * 0.55 + darkX * 0.45) else estSpine
                                        cropL = (outerL - expectedW * 0.03).coerceAtLeast(0.0)
                                        cropR = (spineX + expectedW * 0.03).coerceAtMost(sw.toDouble())
                                    }

                                    val cropT = (topY - pageH * 0.03).coerceAtLeast(0.0)
                                    val cropB = (botY + pageH * 0.03).coerceAtMost(sh.toDouble())

                                    val nl = (cropL / sw.toDouble()).coerceIn(0.0, 0.90)
                                    val nt = (cropT / sh.toDouble()).coerceIn(0.0, 0.90)
                                    val nw = ((cropR - cropL) / sw.toDouble()).coerceIn(0.10, 1.0 - nl)
                                    val nh = ((cropB - cropT) / sh.toDouble()).coerceIn(0.10, 1.0 - nt)

                                    val cx = (nl * origW).toInt().coerceIn(0, (origW - 1).coerceAtLeast(0))
                                    val cy = (nt * origH).toInt().coerceIn(0, (origH - 1).coerceAtLeast(0))
                                    val cw = (nw * origW).toInt().coerceIn(1, origW - cx)
                                    val ch = (nh * origH).toInt().coerceIn(1, origH - cy)
                                    val cropped = android.graphics.Bitmap.createBitmap(bmp, cx, cy, cw, ch)
                                    val baos = java.io.ByteArrayOutputStream()
                                    cropped.compress(android.graphics.Bitmap.CompressFormat.JPEG, 88, baos)
                                    val outW = cropped.width
                                    val outH = cropped.height
                                    if (cropped !== bmp) cropped.recycle()
                                    bmp.recycle()
                                    val outB64 = android.util.Base64.encodeToString(baos.toByteArray(), android.util.Base64.NO_WRAP)
                                    mainHandler.post {
                                        result.success(mapOf(
                                            "ok" to true,
                                            "base64" to outB64,
                                            "width" to outW,
                                            "height" to outH
                                        ))
                                    }
                                } catch (e: Throwable) {
                                    mainHandler.post { result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi tự cắt trang giấy đôi"))) }
                                }
                            }
                        }
                    }
                    "applyScanFilter" -> {
                        val b64 = call.argument<String>("base64") ?: ""
                        val reqMode = (call.argument<String>("mode") ?: "auto").lowercase()
                        val brightness = (call.argument<Double>("brightness") ?: 0.0).toFloat().coerceIn(-80f, 80f)
                        val contrast = (call.argument<Double>("contrast") ?: 1.0).toFloat().coerceIn(0.5f, 2.2f)
                        val rotateDeg = ((call.argument<Int>("rotateDeg") ?: 0) % 360 + 360) % 360
                        if (b64.isBlank()) {
                            result.success(mapOf("ok" to false, "error" to "Thiếu dữ liệu ảnh"))
                        } else {
                            faceExecutor.execute {
                                try {
                                    val raw = android.util.Base64.decode(b64, android.util.Base64.DEFAULT)
                                    val src0 = android.graphics.BitmapFactory.decodeByteArray(raw, 0, raw.size)
                                    if (src0 == null) {
                                        mainHandler.post { result.success(mapOf("ok" to false, "error" to "Không đọc được ảnh")) }
                                        return@execute
                                    }
                                    val src = if (rotateDeg != 0) {
                                        val m = android.graphics.Matrix().apply { postRotate(rotateDeg.toFloat()) }
                                        val rotated = android.graphics.Bitmap.createBitmap(src0, 0, 0, src0.width, src0.height, m, true)
                                        if (rotated !== src0) src0.recycle()
                                        rotated
                                    } else src0

                                    val w = src.width
                                    val h = src.height
                                    val pixels = IntArray(w * h)
                                    src.getPixels(pixels, 0, w, 0, 0, w, h)

                                    // Phân tích nhanh đặc tính ảnh chụp để tự động chọn bộ lọc tối ưu khi mode == "auto"
                                    var resolvedMode = reqMode
                                    var appliedLabel = when (reqMode) {
                                        "original" -> "Gốc"
                                        "magic" -> "Trắng sáng"
                                        "no_shadow" -> "Khử bóng"
                                        "lighten" -> "Làm sáng"
                                        "enhance" -> "Nâng cao"
                                        "grayscale" -> "Xám"
                                        "bw" -> "Đen trắng"
                                        "bw2" -> "Đen trắng 2"
                                        "eco" -> "Tiết kiệm mực"
                                        "sharp" -> "Sắc nét"
                                        else -> "Tự động"
                                    }

                                    if (reqMode == "auto") {
                                        val stepX = (w / 48).coerceAtLeast(1)
                                        val stepY = (h / 48).coerceAtLeast(1)
                                        val lumSamples = ArrayList<Int>(2500)
                                        var satCnt = 0
                                        var totalCnt = 0
                                        val quadSum = LongArray(4)
                                        val quadCnt = IntArray(4)
                                        for (y in 0 until h step stepY) {
                                            val rowOff = y * w
                                            val qy = if (y < h / 2) 0 else 2
                                            for (x in 0 until w step stepX) {
                                                val c = pixels[rowOff + x]
                                                val r = (c shr 16) and 0xFF
                                                val g = (c shr 8) and 0xFF
                                                val b = c and 0xFF
                                                val lum = (r * 299 + g * 587 + b * 114) / 1000
                                                lumSamples.add(lum)
                                                val mx = maxOf(r, g, b)
                                                val mn = minOf(r, g, b)
                                                if (mx - mn >= 36 && mx >= 60) satCnt++
                                                val q = qy + (if (x < w / 2) 0 else 1)
                                                quadSum[q] += lum.toLong()
                                                quadCnt[q]++
                                                totalCnt++
                                            }
                                        }
                                        lumSamples.sort()
                                        val nS = lumSamples.size.coerceAtLeast(1)
                                        val p15 = lumSamples[(nS * 0.15).toInt().coerceIn(0, nS - 1)]
                                        val p50 = lumSamples[(nS * 0.50).toInt().coerceIn(0, nS - 1)]
                                        val p85 = lumSamples[(nS * 0.85).toInt().coerceIn(0, nS - 1)]
                                        val satRatio = satCnt.toDouble() / totalCnt.coerceAtLeast(1).toDouble()
                                        val qAvgs = (0..3).map { if (quadCnt[it] > 0) quadSum[it].toDouble() / quadCnt[it] else p50.toDouble() }
                                        val shadowDiff = (qAvgs.maxOrNull() ?: 0.0) - (qAvgs.minOrNull() ?: 0.0)

                                        when {
                                            shadowDiff >= 26.0 -> {
                                                resolvedMode = "no_shadow"
                                                appliedLabel = "Tự động • Khử bóng"
                                            }
                                            p85 < 155 -> {
                                                resolvedMode = "lighten"
                                                appliedLabel = "Tự động • Làm sáng"
                                            }
                                            satRatio >= 0.10 -> {
                                                resolvedMode = "magic"
                                                appliedLabel = "Tự động • Trắng sáng"
                                            }
                                            (p85 - p15) >= 65 && satRatio < 0.05 -> {
                                                resolvedMode = "bw2"
                                                appliedLabel = "Tự động • Đen trắng 2"
                                            }
                                            else -> {
                                                resolvedMode = "magic"
                                                appliedLabel = "Tự động • Trắng sáng"
                                            }
                                        }
                                    }

                                    // Hàm nội bộ chuẩn hóa nền cục bộ (khử bóng tay & làm trắng nền giấy kiểu CamScanner)
                                    fun normalizePaperBackground(px: IntArray, strength: Float, preserveColor: Boolean, satBoost: Float) {
                                        val gw = 16
                                        val gh = 16
                                        val cellW = (w.toFloat() / gw).coerceAtLeast(1f)
                                        val cellH = (h.toFloat() / gh).coerceAtLeast(1f)
                                        val bgR = FloatArray(gw * gh)
                                        val bgG = FloatArray(gw * gh)
                                        val bgB = FloatArray(gw * gh)
                                        for (gy in 0 until gh) {
                                            val y0 = (gy * cellH).toInt().coerceIn(0, h - 1)
                                            val y1 = ((gy + 1) * cellH).toInt().coerceIn(y0 + 1, h)
                                            for (gx in 0 until gw) {
                                                val x0 = (gx * cellW).toInt().coerceIn(0, w - 1)
                                                val x1 = ((gx + 1) * cellW).toInt().coerceIn(x0 + 1, w)
                                                val stepY2 = ((y1 - y0) / 10).coerceAtLeast(1)
                                                val stepX2 = ((x1 - x0) / 10).coerceAtLeast(1)
                                                val rList = ArrayList<Int>(120)
                                                val gList = ArrayList<Int>(120)
                                                val bList = ArrayList<Int>(120)
                                                var y = y0
                                                while (y < y1) {
                                                    val ro = y * w
                                                    var x = x0
                                                    while (x < x1) {
                                                        val c = px[ro + x]
                                                        rList.add((c shr 16) and 0xFF)
                                                        gList.add((c shr 8) and 0xFF)
                                                        bList.add(c and 0xFF)
                                                        x += stepX2
                                                    }
                                                    y += stepY2
                                                }
                                                rList.sort(); gList.sort(); bList.sort()
                                                val idx = ((rList.size - 1) * 0.84).toInt().coerceIn(0, (rList.size - 1).coerceAtLeast(0))
                                                val gi = gy * gw + gx
                                                bgR[gi] = (if (rList.isNotEmpty()) rList[idx] else 230).toFloat().coerceAtLeast(95f)
                                                bgG[gi] = (if (gList.isNotEmpty()) gList[idx] else 230).toFloat().coerceAtLeast(95f)
                                                bgB[gi] = (if (bList.isNotEmpty()) bList[idx] else 230).toFloat().coerceAtLeast(95f)
                                            }
                                        }
                                        // Làm mượt lưới 3x3 để không lộ ranh giới ô
                                        val sR = FloatArray(gw * gh)
                                        val sG = FloatArray(gw * gh)
                                        val sB = FloatArray(gw * gh)
                                        for (gy in 0 until gh) {
                                            for (gx in 0 until gw) {
                                                var sr = 0f; var sg = 0f; var sb = 0f; var cnt = 0
                                                for (dy in -1..1) {
                                                    val ny = (gy + dy).coerceIn(0, gh - 1)
                                                    for (dx in -1..1) {
                                                        val nx = (gx + dx).coerceIn(0, gw - 1)
                                                        val idx = ny * gw + nx
                                                        sr += bgR[idx]; sg += bgG[idx]; sb += bgB[idx]; cnt++
                                                    }
                                                }
                                                val gi = gy * gw + gx
                                                sR[gi] = sr / cnt; sG[gi] = sg / cnt; sB[gi] = sb / cnt
                                            }
                                        }
                                        for (y in 0 until h) {
                                            val fy = (y / cellH - 0.5f).coerceIn(0f, (gh - 1).toFloat())
                                            val gy0 = fy.toInt().coerceIn(0, gh - 1)
                                            val gy1 = (gy0 + 1).coerceAtMost(gh - 1)
                                            val wy = fy - gy0
                                            val ro = y * w
                                            for (x in 0 until w) {
                                                val fx = (x / cellW - 0.5f).coerceIn(0f, (gw - 1).toFloat())
                                                val gx0 = fx.toInt().coerceIn(0, gw - 1)
                                                val gx1 = (gx0 + 1).coerceAtMost(gw - 1)
                                                val wx = fx - gx0
                                                val i00 = gy0 * gw + gx0
                                                val i10 = gy0 * gw + gx1
                                                val i01 = gy1 * gw + gx0
                                                val i11 = gy1 * gw + gx1
                                                val w00 = (1f - wx) * (1f - wy)
                                                val w10 = wx * (1f - wy)
                                                val w01 = (1f - wx) * wy
                                                val w11 = wx * wy
                                                val refR = sR[i00] * w00 + sR[i10] * w10 + sR[i01] * w01 + sR[i11] * w11
                                                val refG = sG[i00] * w00 + sG[i10] * w10 + sG[i01] * w01 + sG[i11] * w11
                                                val refB = sB[i00] * w00 + sB[i10] * w10 + sB[i01] * w01 + sB[i11] * w11

                                                val c = px[ro + x]
                                                val r0 = ((c shr 16) and 0xFF).toFloat()
                                                val g0 = ((c shr 8) and 0xFF).toFloat()
                                                val b0 = (c and 0xFF).toFloat()

                                                var nr = (r0 / refR * 255f)
                                                var ng = (g0 / refG * 255f)
                                                var nb = (b0 / refB * 255f)

                                                // Pha trộn theo độ mạnh strength
                                                nr = r0 * (1f - strength) + nr * strength
                                                ng = g0 * (1f - strength) + ng * strength
                                                nb = b0 * (1f - strength) + nb * strength

                                                if (!preserveColor) {
                                                    val lum = (nr * 0.299f + ng * 0.587f + nb * 0.114f)
                                                    val clean = if (lum > 224f) 255f else lum
                                                    val vi = clean.toInt().coerceIn(0, 255)
                                                    px[ro + x] = (0xFF shl 24) or (vi shl 16) or (vi shl 8) or vi
                                                } else {
                                                    // Đẩy nhẹ nền gần trắng thành trắng tinh & tăng độ tươi màu mực
                                                    val lum = nr * 0.299f + ng * 0.587f + nb * 0.114f
                                                    if (lum > 228f && maxOf(nr, ng, nb) - minOf(nr, ng, nb) < 28f) {
                                                        px[ro + x] = 0xFFFFFFFF.toInt()
                                                    } else {
                                                        if (satBoost != 1f) {
                                                            nr = lum + (nr - lum) * satBoost
                                                            ng = lum + (ng - lum) * satBoost
                                                            nb = lum + (nb - lum) * satBoost
                                                        }
                                                        val ri = nr.toInt().coerceIn(0, 255)
                                                        val gi = ng.toInt().coerceIn(0, 255)
                                                        val bi = nb.toInt().coerceIn(0, 255)
                                                        px[ro + x] = (0xFF shl 24) or (ri shl 16) or (gi shl 8) or bi
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Áp dụng tiền xử lý theo từng preset CamScanner
                                    when (resolvedMode) {
                                        "magic" -> normalizePaperBackground(pixels, 0.92f, true, 1.28f)
                                        "no_shadow" -> normalizePaperBackground(pixels, 1.00f, true, 1.12f)
                                        "lighten" -> normalizePaperBackground(pixels, 0.72f, true, 1.06f)
                                        "enhance" -> normalizePaperBackground(pixels, 0.55f, true, 1.22f)
                                        "grayscale" -> normalizePaperBackground(pixels, 0.85f, false, 1.0f)
                                        "eco" -> normalizePaperBackground(pixels, 1.00f, false, 1.0f)
                                        "bw", "bw2" -> normalizePaperBackground(pixels, 1.00f, false, 1.0f)
                                        else -> {}
                                    }

                                    // Áp dụng tăng độ sắc nét 3x3 nhẹ cho sharp / enhance / magic
                                    if (resolvedMode == "sharp" || resolvedMode == "enhance") {
                                        val copy = pixels.clone()
                                        val amt = if (resolvedMode == "sharp") 0.65f else 0.35f
                                        for (y in 1 until h - 1) {
                                            val ro = y * w
                                            for (x in 1 until w - 1) {
                                                val c = copy[ro + x]
                                                val u = copy[ro - w + x]
                                                val d = copy[ro + w + x]
                                                val l = copy[ro + x - 1]
                                                val r = copy[ro + x + 1]
                                                val cr = (c shr 16) and 0xFF
                                                val cg = (c shr 8) and 0xFF
                                                val cb = c and 0xFF
                                                val avgR = (((u shr 16) and 0xFF) + ((d shr 16) and 0xFF) + ((l shr 16) and 0xFF) + ((r shr 16) and 0xFF)) * 0.25f
                                                val avgG = (((u shr 8) and 0xFF) + ((d shr 8) and 0xFF) + ((l shr 8) and 0xFF) + ((r shr 8) and 0xFF)) * 0.25f
                                                val avgB = ((u and 0xFF) + (d and 0xFF) + (l and 0xFF) + (r and 0xFF)) * 0.25f
                                                val nr = (cr + (cr - avgR) * amt).toInt().coerceIn(0, 255)
                                                val ng = (cg + (cg - avgG) * amt).toInt().coerceIn(0, 255)
                                                val nb = (cb + (cb - avgB) * amt).toInt().coerceIn(0, 255)
                                                pixels[ro + x] = (0xFF shl 24) or (nr shl 16) or (ng shl 8) or nb
                                            }
                                        }
                                    }

                                    val workBmp = android.graphics.Bitmap.createBitmap(w, h, android.graphics.Bitmap.Config.ARGB_8888)
                                    workBmp.setPixels(pixels, 0, w, 0, 0, w, h)
                                    src.recycle()

                                    val outBmp = android.graphics.Bitmap.createBitmap(w, h, android.graphics.Bitmap.Config.ARGB_8888)
                                    val canvas = android.graphics.Canvas(outBmp)
                                    val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG)

                                    var effContrast = contrast
                                    var effBrightness = brightness
                                    val cm = android.graphics.ColorMatrix()

                                    when (resolvedMode) {
                                        "magic" -> {
                                            effContrast = (contrast * 1.24f).coerceIn(0.5f, 2.8f)
                                            effBrightness = (brightness + 12f).coerceIn(-90f, 110f)
                                            cm.setSaturation(1.15f)
                                        }
                                        "no_shadow" -> {
                                            effContrast = (contrast * 1.15f).coerceIn(0.5f, 2.6f)
                                            effBrightness = (brightness + 8f).coerceIn(-90f, 100f)
                                            cm.setSaturation(1.06f)
                                        }
                                        "lighten" -> {
                                            effContrast = (contrast * 1.08f).coerceIn(0.5f, 2.5f)
                                            effBrightness = (brightness + 20f).coerceIn(-90f, 110f)
                                            cm.setSaturation(1.04f)
                                        }
                                        "enhance" -> {
                                            effContrast = (contrast * 1.28f).coerceIn(0.5f, 2.7f)
                                            effBrightness = (brightness + 6f).coerceIn(-90f, 95f)
                                            cm.setSaturation(1.18f)
                                        }
                                        "grayscale" -> {
                                            cm.setSaturation(0f)
                                            effContrast = (contrast * 1.18f).coerceIn(0.5f, 2.6f)
                                            effBrightness = (brightness + 8f).coerceIn(-90f, 95f)
                                        }
                                        "eco" -> {
                                            cm.setSaturation(0f)
                                            effContrast = (contrast * 1.45f).coerceIn(0.8f, 3.0f)
                                            effBrightness = (brightness + 28f).coerceIn(-90f, 120f)
                                        }
                                        "bw" -> {
                                            cm.setSaturation(0f)
                                            effContrast = (contrast * 1.95f).coerceIn(1.0f, 3.6f)
                                            effBrightness = (brightness + 14f).coerceIn(-120f, 120f)
                                        }
                                        "bw2" -> {
                                            cm.setSaturation(0f)
                                            effContrast = (contrast * 2.25f).coerceIn(1.1f, 3.8f)
                                            effBrightness = (brightness + 4f).coerceIn(-120f, 120f)
                                        }
                                        "sharp" -> {
                                            effContrast = (contrast * 1.25f).coerceIn(0.5f, 2.6f)
                                            effBrightness = (brightness + 4f).coerceIn(-90f, 90f)
                                            cm.setSaturation(1.05f)
                                        }
                                        else -> {}
                                    }

                                    val t = 128f * (1f - effContrast) + effBrightness
                                    val bcMatrix = android.graphics.ColorMatrix(floatArrayOf(
                                        effContrast, 0f, 0f, 0f, t,
                                        0f, effContrast, 0f, 0f, t,
                                        0f, 0f, effContrast, 0f, t,
                                        0f, 0f, 0f, 1f, 0f
                                    ))
                                    cm.postConcat(bcMatrix)
                                    paint.colorFilter = android.graphics.ColorMatrixColorFilter(cm)
                                    canvas.drawBitmap(workBmp, 0f, 0f, paint)
                                    workBmp.recycle()

                                    // Ngưỡng hóa sạch nền cho B&W / B&W2 / Eco
                                    if (resolvedMode == "bw" || resolvedMode == "bw2" || resolvedMode == "eco") {
                                        outBmp.getPixels(pixels, 0, w, 0, 0, w, h)
                                        val whiteThr = if (resolvedMode == "eco") 185 else if (resolvedMode == "bw2") 195 else 178
                                        val blackThr = if (resolvedMode == "eco") 85 else if (resolvedMode == "bw2") 138 else 110
                                        for (i in pixels.indices) {
                                            val c = pixels[i]
                                            val lum = ((c shr 16 and 0xFF) * 299 + (c shr 8 and 0xFF) * 587 + (c and 0xFF) * 114) / 1000
                                            pixels[i] = when {
                                                lum >= whiteThr -> 0xFFFFFFFF.toInt()
                                                lum <= blackThr -> if (resolvedMode == "eco") 0xFF333333.toInt() else 0xFF000000.toInt()
                                                else -> {
                                                    val v = (((lum - blackThr).toFloat() / (whiteThr - blackThr).coerceAtLeast(1)) * 255f).toInt().coerceIn(0, 255)
                                                    (0xFF shl 24) or (v shl 16) or (v shl 8) or v
                                                }
                                            }
                                        }
                                        outBmp.setPixels(pixels, 0, w, 0, 0, w, h)
                                    }

                                    val baos = java.io.ByteArrayOutputStream()
                                    outBmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, 88, baos)
                                    outBmp.recycle()
                                    val outB64 = android.util.Base64.encodeToString(baos.toByteArray(), android.util.Base64.NO_WRAP)
                                    mainHandler.post {
                                        result.success(mapOf(
                                            "ok" to true,
                                            "base64" to outB64,
                                            "appliedPreset" to resolvedMode,
                                            "appliedLabel" to appliedLabel
                                        ))
                                    }
                                } catch (e: Throwable) {
                                    mainHandler.post { result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi chỉnh hiệu ứng ảnh"))) }
                                }
                            }
                        }
                    }
                    "exportImagesToPdf" -> {
                        val pages = call.argument<List<String>>("imagesBase64") ?: emptyList()
                        val fileName = (call.argument<String>("fileName") ?: "Scan_Tai_Lieu").replace(Regex("[^a-zA-Z0-9_-]+"), "_").ifBlank { "Scan_Tai_Lieu" }
                        if (pages.isEmpty()) {
                            result.success(mapOf("ok" to false, "error" to "Chưa có trang ảnh để xuất PDF"))
                        } else {
                            faceExecutor.execute {
                                try {
                                    val pdfDoc = android.graphics.pdf.PdfDocument()
                                    // Khổ A4 chuẩn 72 DPI: 595 x 842
                                    val pageW = 595
                                    val pageH = 842
                                    val margin = 16
                                    var added = 0
                                    for ((idx, b64) in pages.withIndex()) {
                                        val raw = android.util.Base64.decode(b64, android.util.Base64.DEFAULT)
                                        val bmp = android.graphics.BitmapFactory.decodeByteArray(raw, 0, raw.size) ?: continue
                                        val pInfo = android.graphics.pdf.PdfDocument.PageInfo.Builder(pageW, pageH, idx + 1).create()
                                        val page = pdfDoc.startPage(pInfo)
                                        val canvas = page.canvas
                                        canvas.drawColor(android.graphics.Color.WHITE)
                                        val availW = (pageW - margin * 2).toFloat()
                                        val availH = (pageH - margin * 2).toFloat()
                                        val scale = minOf(availW / bmp.width.toFloat(), availH / bmp.height.toFloat())
                                        val drawW = bmp.width * scale
                                        val drawH = bmp.height * scale
                                        val left = (pageW - drawW) / 2f
                                        val top = (pageH - drawH) / 2f
                                        val dest = android.graphics.RectF(left, top, left + drawW, top + drawH)
                                        canvas.drawBitmap(bmp, null, dest, android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG))
                                        pdfDoc.finishPage(page)
                                        bmp.recycle()
                                        added++
                                    }
                                    if (added == 0) {
                                        pdfDoc.close()
                                        mainHandler.post { result.success(mapOf("ok" to false, "error" to "Không tạo được trang PDF nào")) }
                                        return@execute
                                    }
                                    val outFile = java.io.File(cacheDir, "${fileName}.pdf")
                                    java.io.FileOutputStream(outFile).use { fos -> pdfDoc.writeTo(fos) }
                                    pdfDoc.close()
                                    mainHandler.post { result.success(mapOf("ok" to true, "path" to outFile.absolutePath, "pages" to added)) }
                                } catch (e: Throwable) {
                                    mainHandler.post { result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi xuất PDF"))) }
                                }
                            }
                        }
                    }
                    "exportTablesToPdf" -> {
                        val rawSections = call.argument<List<Map<String, Any?>>>("sections") ?: emptyList()
                        val landscape = call.argument<Boolean>("landscape") ?: false
                        val fileName = (call.argument<String>("fileName") ?: "BangDiem").replace(Regex("[^a-zA-Z0-9_-]+"), "_").ifBlank { "BangDiem" }
                        if (rawSections.isEmpty()) {
                            result.success(mapOf("ok" to false, "error" to "Chưa có dữ liệu bảng điểm để xuất PDF"))
                        } else {
                            faceExecutor.execute {
                                try {
                                    val pdfDoc = android.graphics.pdf.PdfDocument()
                                    val pageW = if (landscape) 842 else 595
                                    val pageH = if (landscape) 595 else 842
                                    val marginX = 24f
                                    val marginTop = 26f
                                    val marginBottom = 28f
                                    val usableW = pageW - marginX * 2f

                                    val titlePaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                                        color = android.graphics.Color.parseColor("#0F172A")
                                        textSize = 12.5f
                                        typeface = android.graphics.Typeface.create(android.graphics.Typeface.SANS_SERIF, android.graphics.Typeface.BOLD)
                                    }
                                    val subPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                                        color = android.graphics.Color.parseColor("#475569")
                                        textSize = 8.5f
                                        typeface = android.graphics.Typeface.create(android.graphics.Typeface.SANS_SERIF, android.graphics.Typeface.ITALIC)
                                    }
                                    val thPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                                        color = android.graphics.Color.parseColor("#0F172A")
                                        textSize = 8.5f
                                        typeface = android.graphics.Typeface.create(android.graphics.Typeface.SANS_SERIF, android.graphics.Typeface.BOLD)
                                    }
                                    val tdPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                                        color = android.graphics.Color.parseColor("#1E293B")
                                        textSize = 8.5f
                                        typeface = android.graphics.Typeface.create(android.graphics.Typeface.SANS_SERIF, android.graphics.Typeface.NORMAL)
                                    }
                                    val footerPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                                        color = android.graphics.Color.parseColor("#0F172A")
                                        textSize = 8.5f
                                        typeface = android.graphics.Typeface.create(android.graphics.Typeface.SANS_SERIF, android.graphics.Typeface.BOLD)
                                    }
                                    val pageNumPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                                        color = android.graphics.Color.parseColor("#64748B")
                                        textSize = 8f
                                        textAlign = android.graphics.Paint.Align.RIGHT
                                    }
                                    val headerBgPaint = android.graphics.Paint().apply {
                                        color = android.graphics.Color.parseColor("#DBEAFE")
                                        style = android.graphics.Paint.Style.FILL
                                    }
                                    val zebraBgPaint = android.graphics.Paint().apply {
                                        color = android.graphics.Color.parseColor("#F8FAFC")
                                        style = android.graphics.Paint.Style.FILL
                                    }
                                    val footerBgPaint = android.graphics.Paint().apply {
                                        color = android.graphics.Color.parseColor("#F1F5F9")
                                        style = android.graphics.Paint.Style.FILL
                                    }
                                    val borderPaint = android.graphics.Paint().apply {
                                        color = android.graphics.Color.parseColor("#94A3B8")
                                        strokeWidth = 0.6f
                                        style = android.graphics.Paint.Style.STROKE
                                    }

                                    fun fitText(text: String, paint: android.graphics.Paint, maxW: Float): String {
                                        if (text.isEmpty() || maxW <= 4f) return ""
                                        if (paint.measureText(text) <= maxW) return text
                                        var lo = 0
                                        var hi = text.length
                                        while (lo < hi) {
                                            val mid = (lo + hi + 1) / 2
                                            val cand = text.substring(0, mid) + "…"
                                            if (paint.measureText(cand) <= maxW) lo = mid else hi = mid - 1
                                        }
                                        return if (lo > 0) text.substring(0, lo) + "…" else ""
                                    }

                                    var pageCount = 0
                                    for (sec in rawSections) {
                                        val title = (sec["title"] ?: "BẢNG ĐIỂM").toString()
                                        val subtitle = (sec["subtitle"] ?: "").toString()
                                        val footer = (sec["footer"] ?: "").toString()
                                        val headers = (sec["headers"] as? List<*>)?.map { (it ?: "").toString() } ?: emptyList()
                                        val rawWeights = (sec["colWeights"] as? List<*>)?.mapNotNull { (it as? Number)?.toFloat() } ?: emptyList()
                                        val centerCols = (sec["centerCols"] as? List<*>)?.mapNotNull { (it as? Number)?.toInt() }?.toSet() ?: emptySet()
                                        val mergeVerticalCols = (sec["mergeVerticalCols"] as? List<*>)?.mapNotNull { (it as? Number)?.toInt() } ?: emptyList()
                                        val rows = (sec["rows"] as? List<*>)?.map { r ->
                                            (r as? List<*>)?.map { (it ?: "").toString() } ?: emptyList()
                                        } ?: emptyList()

                                        if (headers.isEmpty()) continue
                                        val colCount = headers.size
                                        val weights = List(colCount) { i -> if (i < rawWeights.size && rawWeights[i] > 0f) rawWeights[i] else 1f }
                                        val sumW = weights.sum().coerceAtLeast(1f)
                                        val colWidths = weights.map { usableW * (it / sumW) }
                                        val headerH = 22f
                                        val rowH = 18f

                                        var curPage: android.graphics.pdf.PdfDocument.Page? = null
                                        var curCanvas: android.graphics.Canvas? = null
                                        var curY = marginTop

                                        fun startNewPage(isFirstOfSection: Boolean) {
                                            curPage?.let {
                                                curCanvas?.drawText("Trang $pageCount", pageW - marginX, pageH - 12f, pageNumPaint)
                                                pdfDoc.finishPage(it)
                                            }
                                            pageCount++
                                            val pInfo = android.graphics.pdf.PdfDocument.PageInfo.Builder(pageW, pageH, pageCount).create()
                                            val page = pdfDoc.startPage(pInfo)
                                            val canvas = page.canvas
                                            canvas.drawColor(android.graphics.Color.WHITE)
                                            curPage = page
                                            curCanvas = canvas
                                            curY = marginTop

                                            val titleDraw = fitText(title, titlePaint, usableW)
                                            canvas.drawText(titleDraw, marginX, curY + 11f, titlePaint)
                                            curY += 16f
                                            if (isFirstOfSection && subtitle.isNotEmpty()) {
                                                val subDraw = fitText(subtitle, subPaint, usableW)
                                                canvas.drawText(subDraw, marginX, curY + 8f, subPaint)
                                                curY += 14f
                                            } else {
                                                curY += 4f
                                            }

                                            // Draw table header row
                                            var x = marginX
                                            canvas.drawRect(marginX, curY, marginX + usableW, curY + headerH, headerBgPaint)
                                            for (c in 0 until colCount) {
                                                val cw = colWidths[c]
                                                canvas.drawRect(x, curY, x + cw, curY + headerH, borderPaint)
                                                val txt = fitText(headers[c], thPaint, cw - 6f)
                                                val tw = thPaint.measureText(txt)
                                                val tx = x + (cw - tw) / 2f
                                                val ty = curY + headerH / 2f + 3f
                                                canvas.drawText(txt, tx, ty, thPaint)
                                                x += cw
                                            }
                                            curY += headerH
                                        }

                                        val validMergeCols = mergeVerticalCols.filter { it in 0 until colCount }
                                        val mergeColSet = validMergeCols.toSet()
                                        val mergedPrimaryBgPaint = android.graphics.Paint().apply {
                                            color = android.graphics.Color.parseColor("#EFF6FF")
                                            style = android.graphics.Paint.Style.FILL
                                        }
                                        val mergedSubBgPaint = android.graphics.Paint().apply {
                                            color = android.graphics.Color.parseColor("#F1F5F9")
                                            style = android.graphics.Paint.Style.FILL
                                        }
                                        val colLeftX = FloatArray(colCount)
                                        run {
                                            var ax = marginX
                                            for (c in 0 until colCount) {
                                                colLeftX[c] = ax
                                                ax += colWidths[c]
                                            }
                                        }

                                        fun cellAtPdf(r: Int, c: Int): String =
                                            if (r in rows.indices && c < rows[r].size) rows[r][c].trim() else ""

                                        fun samePdfHierarchy(r1: Int, r2: Int, uptoIdx: Int): Boolean {
                                            for (k in 0..uptoIdx) {
                                                val col = validMergeCols[k]
                                                val v1 = cellAtPdf(r1, col)
                                                val v2 = cellAtPdf(r2, col)
                                                if (v1.isEmpty() || v1 != v2) return false
                                            }
                                            return true
                                        }

                                        fun flushMergedColsOnPage(canvas: android.graphics.Canvas, pStart: Int, pEnd: Int, tableTopY: Float) {
                                            if (validMergeCols.isEmpty() || pStart >= pEnd) return
                                            for (k in validMergeCols.indices) {
                                                val col = validMergeCols[k]
                                                val x = colLeftX[col]
                                                val cw = colWidths[col]
                                                val bgPaint = if (k == 0 && validMergeCols.size > 1) mergedPrimaryBgPaint else mergedSubBgPaint
                                                var r = pStart
                                                while (r < pEnd) {
                                                    val valStr = cellAtPdf(r, col)
                                                    var end = r
                                                    if (valStr.isNotEmpty()) {
                                                        while (end + 1 < pEnd && samePdfHierarchy(r, end + 1, k)) {
                                                            end++
                                                        }
                                                    }
                                                    val topY = tableTopY + (r - pStart) * rowH
                                                    val blockH = (end - r + 1) * rowH
                                                    canvas.drawRect(x, topY, x + cw, topY + blockH, bgPaint)
                                                    canvas.drawRect(x, topY, x + cw, topY + blockH, borderPaint)
                                                    if (valStr.isNotEmpty()) {
                                                        val txt = fitText(valStr, thPaint, cw - 6f)
                                                        val ty = topY + blockH / 2f + 3f
                                                        if (centerCols.contains(col)) {
                                                            val tw = thPaint.measureText(txt)
                                                            canvas.drawText(txt, x + (cw - tw) / 2f, ty, thPaint)
                                                        } else {
                                                            canvas.drawText(txt, x + 3.5f, ty, thPaint)
                                                        }
                                                    }
                                                    r = end + 1
                                                }
                                            }
                                        }

                                        startNewPage(true)
                                        var pageRowStart = 0
                                        var pageTableTopY = curY

                                        for ((rIdx, row) in rows.withIndex()) {
                                            if (curY + rowH > pageH - marginBottom - 16f) {
                                                curCanvas?.let { flushMergedColsOnPage(it, pageRowStart, rIdx, pageTableTopY) }
                                                startNewPage(false)
                                                pageRowStart = rIdx
                                                pageTableTopY = curY
                                            }
                                            val canvas = curCanvas ?: break
                                            if (rIdx % 2 == 1) {
                                                canvas.drawRect(marginX, curY, marginX + usableW, curY + rowH, zebraBgPaint)
                                            }
                                            for (c in 0 until colCount) {
                                                if (mergeColSet.contains(c)) continue
                                                val x = colLeftX[c]
                                                val cw = colWidths[c]
                                                canvas.drawRect(x, curY, x + cw, curY + rowH, borderPaint)
                                                val cellVal = if (c < row.size) row[c] else ""
                                                val txt = fitText(cellVal, tdPaint, cw - 6f)
                                                val ty = curY + rowH / 2f + 3f
                                                if (centerCols.contains(c)) {
                                                    val tw = tdPaint.measureText(txt)
                                                    canvas.drawText(txt, x + (cw - tw) / 2f, ty, tdPaint)
                                                } else {
                                                    canvas.drawText(txt, x + 3.5f, ty, tdPaint)
                                                }
                                            }
                                            curY += rowH
                                        }
                                        curCanvas?.let { flushMergedColsOnPage(it, pageRowStart, rows.size, pageTableTopY) }

                                        if (footer.isNotEmpty()) {
                                            if (curY + 22f > pageH - marginBottom) {
                                                startNewPage(false)
                                            }
                                            val canvas = curCanvas
                                            if (canvas != null) {
                                                curY += 6f
                                                canvas.drawRect(marginX, curY, marginX + usableW, curY + 20f, footerBgPaint)
                                                canvas.drawRect(marginX, curY, marginX + usableW, curY + 20f, borderPaint)
                                                val fTxt = fitText(footer, footerPaint, usableW - 10f)
                                                canvas.drawText(fTxt, marginX + 5f, curY + 13f, footerPaint)
                                            }
                                        }

                                        curPage?.let {
                                            curCanvas?.drawText("Trang $pageCount", pageW - marginX, pageH - 12f, pageNumPaint)
                                            pdfDoc.finishPage(it)
                                        }
                                    }

                                    if (pageCount == 0) {
                                        pdfDoc.close()
                                        mainHandler.post { result.success(mapOf("ok" to false, "error" to "Không tạo được trang PDF bảng điểm nào")) }
                                        return@execute
                                    }
                                    val outFile = java.io.File(cacheDir, "${fileName}.pdf")
                                    java.io.FileOutputStream(outFile).use { fos -> pdfDoc.writeTo(fos) }
                                    pdfDoc.close()
                                    mainHandler.post { result.success(mapOf("ok" to true, "path" to outFile.absolutePath, "pages" to pageCount)) }
                                } catch (e: Throwable) {
                                    mainHandler.post { result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi xuất PDF bảng điểm"))) }
                                }
                            }
                        }
                    }
                    "pickExamImage" -> {
                        val source = (call.argument<String>("source") ?: "gallery").lowercase()
                        try {
                            pendingPickExamImageResult?.success(null)
                            pendingPickExamImageResult = result
                            if (source == "camera") {
                                val values = android.content.ContentValues().apply {
                                    put(android.provider.MediaStore.Images.Media.DISPLAY_NAME, "vnedu_exam_" + System.currentTimeMillis() + ".jpg")
                                    put(android.provider.MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                                }
                                val photoUri = try {
                                    contentResolver.insert(android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                                } catch (_: Throwable) { null }
                                pendingCameraPhotoUri = photoUri
                                val intent = Intent(android.provider.MediaStore.ACTION_IMAGE_CAPTURE)
                                if (photoUri != null) {
                                    intent.putExtra(android.provider.MediaStore.EXTRA_OUTPUT, photoUri)
                                    intent.addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                @Suppress("DEPRECATION")
                                startActivityForResult(intent, reqCaptureExamImage)
                            } else {
                                val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                                    type = "image/*"
                                    addCategory(Intent.CATEGORY_OPENABLE)
                                }
                                @Suppress("DEPRECATION")
                                startActivityForResult(Intent.createChooser(intent, "Chọn ảnh bài làm học sinh"), reqPickExamImage)
                            }
                        } catch (e: Throwable) {
                            pendingPickExamImageResult = null
                            pendingCameraPhotoUri = null
                            result.success(mapOf("ok" to false, "error" to (e.message ?: "Không mở được máy ảnh/thư viện")))
                        }
                    }
                    "startLiveSpeechVi" -> {
                        mainHandler.post {
                            val hasPerm = Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
                                ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
                            if (!hasPerm) {
                                pendingAudioPermResult?.success(mapOf("ok" to false, "cancelled" to true))
                                pendingAudioPermResult = result
                                ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(Manifest.permission.RECORD_AUDIO),
                                    reqRecordAudio
                                )
                            } else {
                                startLiveSpeechInternal(result)
                            }
                        }
                    }
                    "stopLiveSpeechVi" -> {
                        val cancel = call.argument<Boolean>("cancel") ?: false
                        mainHandler.post {
                            if (cancel) {
                                destroyLiveSpeech()
                            } else {
                                try {
                                    liveSpeechRecognizer?.stopListening()
                                } catch (_: Throwable) {}
                                liveSpeechActive = false
                            }
                            result.success(true)
                        }
                    }
                    "recognizeSpeechVi" -> {
                        try {
                            pendingSpeechResult?.success(mapOf("ok" to false, "cancelled" to true))
                            pendingSpeechResult = result
                            val promptText = call.argument<String>("prompt") ?: "Đọc họ tên và điểm (VD: An 8 phẩy 5)"
                            val intent = Intent(android.speech.RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                                putExtra(android.speech.RecognizerIntent.EXTRA_LANGUAGE_MODEL, android.speech.RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                                putExtra(android.speech.RecognizerIntent.EXTRA_LANGUAGE, "vi-VN")
                                putExtra(android.speech.RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, "vi-VN")
                                putExtra(android.speech.RecognizerIntent.EXTRA_ONLY_RETURN_LANGUAGE_PREFERENCE, "vi-VN")
                                putExtra(android.speech.RecognizerIntent.EXTRA_MAX_RESULTS, 5)
                                putExtra(android.speech.RecognizerIntent.EXTRA_PROMPT, promptText)
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqSpeechVi)
                        } catch (e: Throwable) {
                            pendingSpeechResult = null
                            result.success(mapOf("ok" to false, "error" to "Thiết bị chưa hỗ trợ nhận diện giọng nói tiếng Việt."))
                        }
                    }
                    "pickRubricFile" -> {
                        try {
                            pendingPickRubricFileResult?.success(null)
                            pendingPickRubricFileResult = result
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf("text/plain", "text/markdown", "text/csv", "application/pdf", "image/*")
                                )
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqPickRubricFile)
                        } catch (e: Throwable) {
                            pendingPickRubricFileResult = null
                            result.success(mapOf("ok" to false, "error" to (e.message ?: "Không mở được bộ chọn tệp")))
                        }
                    }
                    "readDocumentUriBase64" -> {
                        val uriStr = call.argument<String>("uri") ?: ""
                        if (uriStr.isBlank()) {
                            result.success(mapOf("ok" to false, "error" to "Thiếu đường dẫn tệp"))
                        } else {
                            faceExecutor.execute {
                                try {
                                    val uri = android.net.Uri.parse(uriStr)
                                    val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                                    if (bytes == null || bytes.isEmpty()) {
                                        mainHandler.post { result.success(mapOf("ok" to false, "error" to "Tệp trống")) }
                                    } else if (bytes.size > 20 * 1024 * 1024) {
                                        mainHandler.post { result.success(mapOf("ok" to false, "error" to "Tệp vượt quá 20MB")) }
                                    } else {
                                        val b64 = android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP)
                                        mainHandler.post { result.success(mapOf("ok" to true, "base64" to b64, "size" to bytes.size)) }
                                    }
                                } catch (e: Exception) {
                                    mainHandler.post { result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi đọc tệp"))) }
                                }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun readJpegExifRotationDeg(data: ByteArray): Int {
        try {
            if (data.size < 12 || (data[0].toInt() and 0xFF) != 0xFF || (data[1].toInt() and 0xFF) != 0xD8) return 0
            var offset = 2
            while (offset + 4 < data.size) {
                if ((data[offset].toInt() and 0xFF) != 0xFF) break
                val marker = data[offset + 1].toInt() and 0xFF
                offset += 2
                if (marker == 0xD9 || marker == 0xDA) break
                val segLen = ((data[offset].toInt() and 0xFF) shl 8) or (data[offset + 1].toInt() and 0xFF)
                if (segLen < 2 || offset + segLen > data.size) break
                if (marker == 0xE1 && segLen >= 14) {
                    val tiffStart = offset + 8
                    if (data[offset + 2].toInt() == 'E'.code && data[offset + 3].toInt() == 'x'.code &&
                        data[offset + 4].toInt() == 'i'.code && data[offset + 5].toInt() == 'f'.code) {
                        val little = data[tiffStart].toInt() == 'I'.code && data[tiffStart + 1].toInt() == 'I'.code
                        fun readU16(pos: Int): Int {
                            val b0 = data[pos].toInt() and 0xFF
                            val b1 = data[pos + 1].toInt() and 0xFF
                            return if (little) (b0 or (b1 shl 8)) else ((b0 shl 8) or b1)
                        }
                        fun readU32(pos: Int): Int {
                            val b0 = data[pos].toInt() and 0xFF
                            val b1 = data[pos + 1].toInt() and 0xFF
                            val b2 = data[pos + 2].toInt() and 0xFF
                            val b3 = data[pos + 3].toInt() and 0xFF
                            return if (little) (b0 or (b1 shl 8) or (b2 shl 16) or (b3 shl 24))
                            else ((b0 shl 24) or (b1 shl 16) or (b2 shl 8) or b3)
                        }
                        val ifdOff = readU32(tiffStart + 4)
                        val ifdPos = tiffStart + ifdOff
                        if (ifdPos + 2 <= data.size) {
                            val entries = readU16(ifdPos)
                            for (i in 0 until entries) {
                                val ep = ifdPos + 2 + i * 12
                                if (ep + 12 > data.size) break
                                val tag = readU16(ep)
                                if (tag == 0x0112) {
                                    val orient = readU16(ep + 8)
                                    return when (orient) {
                                        3 -> 180
                                        6 -> 90
                                        8 -> 270
                                        else -> 0
                                    }
                                }
                            }
                        }
                    }
                }
                offset += segLen
            }
        } catch (_: Throwable) {}
        return 0
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == reqDeviceAuth) {
            val pending = pendingAuthResult
            pendingAuthResult = null
            pending?.success(resultCode == Activity.RESULT_OK)
            return
        }
        if (requestCode == reqFaceScan) {
            val pending = pendingFaceScanResult
            pendingFaceScanResult = null
            if (resultCode == Activity.RESULT_OK && data != null) {
                val attJson = data.getStringExtra("attendanceResultJson") ?: ""
                if (attJson.isNotBlank()) {
                    pending?.success(mapOf("attendanceResultJson" to attJson))
                } else {
                    val hoTen = data.getStringExtra("hoTen") ?: ""
                    val lop = data.getStringExtra("lop") ?: ""
                    val score = data.getDoubleExtra("score", 0.0)
                    if (hoTen.isNotBlank()) {
                        pending?.success(mapOf("hoTen" to hoTen, "lop" to lop, "score" to score))
                    } else {
                        pending?.success(null)
                    }
                }
            } else {
                pending?.success(null)
            }
            return
        }
        if (requestCode == reqPersonCount) {
            val pending = pendingPersonCountResult
            pendingPersonCountResult = null
            if (resultCode == Activity.RESULT_OK && data != null) {
                pending?.success(mapOf(
                    "className" to (data.getStringExtra("className") ?: ""),
                    "totalRoster" to data.getIntExtra("totalRoster", 0),
                    "detectedCount" to data.getIntExtra("detectedCount", 0),
                    "manualAdded" to data.getIntExtra("manualAdded", 0),
                    "manualRemoved" to data.getIntExtra("manualRemoved", 0),
                    "finalCount" to data.getIntExtra("finalCount", 0),
                    "absentCount" to data.getIntExtra("absentCount", 0),
                    "timestampMs" to data.getLongExtra("timestampMs", System.currentTimeMillis())
                ))
            } else {
                pending?.success(null)
            }
            return
        }
        if (requestCode == reqIdPhoto) {
            val pending = pendingIdPhotoResult
            pendingIdPhotoResult = null
            if (resultCode == Activity.RESULT_OK && data != null) {
                try {
                    val filePath = data.getStringExtra("filePath") ?: ""
                    val width = data.getIntExtra("width", 0)
                    val height = data.getIntExtra("height", 0)
                    val savedGallery = data.getBooleanExtra("savedGallery", false)
                    val f = java.io.File(filePath)
                    if (filePath.isNotEmpty() && f.exists() && f.length() > 0L) {
                        val bytes = f.readBytes()
                        val b64 = android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP)
                        pending?.success(mapOf(
                            "base64" to b64,
                            "width" to width,
                            "height" to height,
                            "savedGallery" to savedGallery,
                            "sizeBytes" to bytes.size
                        ))
                    } else {
                        pending?.success(null)
                    }
                } catch (_: Throwable) {
                    pending?.success(null)
                }
            } else {
                pending?.success(null)
            }
            return
        }
        if (requestCode == reqPickJson) {
            val pending = pendingPickJsonResult
            pendingPickJsonResult = null
            if (resultCode == Activity.RESULT_OK && data?.data != null) {
                val uri = data.data!!
                try {
                    val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                    if (bytes == null || bytes.isEmpty()) {
                        pending?.success(mapOf("ok" to false, "error" to "Tệp sao lưu trống"))
                    } else if (bytes.size > 5 * 1024 * 1024) {
                        pending?.success(mapOf("ok" to false, "error" to "Tệp quá lớn (> 5MB)"))
                    } else {
                        val content = String(bytes, Charsets.UTF_8)
                        pending?.success(mapOf("ok" to true, "content" to content))
                    }
                } catch (e: Exception) {
                    pending?.success(mapOf("ok" to false, "error" to (e.message ?: "Không đọc được tệp")))
                }
            } else {
                pending?.success(null)
            }
            return
        }
        if (requestCode == reqPickGiaoAn) {
            val pending = pendingPickGiaoAnResult
            pendingPickGiaoAnResult = null
            if (resultCode == Activity.RESULT_OK && data != null) {
                val uris = mutableListOf<android.net.Uri>()
                val clip = data.clipData
                if (clip != null) {
                    for (i in 0 until clip.itemCount) {
                        clip.getItemAt(i)?.uri?.let { uris.add(it) }
                    }
                } else {
                    data.data?.let { uris.add(it) }
                }
                if (uris.isEmpty()) {
                    pending?.success(null)
                    return
                }
                faceExecutor.execute {
                    val items = mutableListOf<Map<String, Any>>()
                    val errors = mutableListOf<String>()
                    for (uri in uris) {
                        try {
                            var displayName = "giao_an.docx"
                            contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                                val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                                if (nameIdx >= 0 && cursor.moveToFirst()) {
                                    val n = cursor.getString(nameIdx)
                                    if (!n.isNullOrBlank()) displayName = n
                                }
                            }
                            val ext = displayName.substringAfterLast('.', "").lowercase()
                            if (displayName.startsWith("~$") || (ext != "doc" && ext != "docx")) {
                                errors.add("$displayName: chỉ hỗ trợ tệp Word (.docx/.doc)")
                                continue
                            }
                            val mime = contentResolver.getType(uri) ?: "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
                            val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                            if (bytes == null || bytes.isEmpty()) {
                                errors.add("$displayName: tệp trống")
                            } else if (bytes.size > 20 * 1024 * 1024) {
                                errors.add("$displayName: vượt quá 20MB")
                            } else {
                                val b64 = android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP)
                                items.add(mapOf(
                                    "name" to displayName,
                                    "mimeType" to mime,
                                    "size" to bytes.size,
                                    "base64" to b64
                                ))
                            }
                        } catch (e: Exception) {
                            errors.add(e.message ?: "Lỗi đọc tệp")
                        }
                    }
                    mainHandler.post {
                        pending?.success(mapOf(
                            "ok" to items.isNotEmpty(),
                            "files" to items,
                            "errors" to errors
                        ))
                    }
                }
            } else {
                pending?.success(null)
            }
            return
        }
        if (requestCode == reqPickGiaoAnFolder) {
            val pending = pendingPickGiaoAnFolderResult
            pendingPickGiaoAnFolderResult = null
            if (resultCode == Activity.RESULT_OK && data?.data != null) {
                val treeUri = data.data!!
                try {
                    contentResolver.takePersistableUriPermission(
                        treeUri,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION
                    )
                } catch (_: Throwable) {}
                var label = treeUri.lastPathSegment ?: "Thư mục giáo án"
                if (label.contains(":")) {
                    label = label.substringAfterLast(":")
                }
                pending?.success(mapOf(
                    "ok" to true,
                    "treeUri" to treeUri.toString(),
                    "label" to label
                ))
            } else {
                pending?.success(null)
            }
            return
        }
        if (requestCode == reqDeviceAuthStrict) {
            val pending = pendingAuthStrictResult
            pendingAuthStrictResult = null
            if (resultCode == Activity.RESULT_OK) {
                pending?.success(mapOf("ok" to true))
            } else {
                pending?.success(mapOf("ok" to false, "cancelled" to true))
            }
            return
        }
        if (requestCode == reqDocumentScan) {
            val pending = pendingDocumentScanResult
            pendingDocumentScanResult = null
            if (resultCode != Activity.RESULT_OK || data == null) {
                pending?.success(mapOf("ok" to false, "cancelled" to true))
                return
            }
            faceExecutor.execute {
                try {
                    val scanResult = com.google.mlkit.vision.documentscanner.GmsDocumentScanningResult.fromActivityResultIntent(data)
                    val pages = scanResult?.pages ?: emptyList()
                    if (pages.isEmpty()) {
                        mainHandler.post { pending?.success(mapOf("ok" to false, "cancelled" to true)) }
                        return@execute
                    }
                    val outList = mutableListOf<Map<String, Any>>()
                    val maxSide = 1600
                    for ((idx, page) in pages.withIndex()) {
                        val uri = page.imageUri
                        val rawBytes = contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: continue
                        if (rawBytes.isEmpty()) continue
                        val bmp = android.graphics.BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size) ?: continue
                        val scaled = if (bmp.width > maxSide || bmp.height > maxSide) {
                            val r = maxSide.toFloat() / maxOf(bmp.width, bmp.height).toFloat()
                            android.graphics.Bitmap.createScaledBitmap(
                                bmp,
                                (bmp.width * r).toInt().coerceAtLeast(1),
                                (bmp.height * r).toInt().coerceAtLeast(1),
                                true
                            )
                        } else bmp
                        val baos = java.io.ByteArrayOutputStream()
                        scaled.compress(android.graphics.Bitmap.CompressFormat.JPEG, 88, baos)
                        if (scaled !== bmp) scaled.recycle()
                        bmp.recycle()
                        val jpgBytes = baos.toByteArray()
                        val b64 = android.util.Base64.encodeToString(jpgBytes, android.util.Base64.NO_WRAP)
                        outList.add(mapOf(
                            "name" to "scan_${idx + 1}.jpg",
                            "mimeType" to "image/jpeg",
                            "base64" to b64,
                            "size" to jpgBytes.size
                        ))
                    }
                    if (outList.isEmpty()) {
                        mainHandler.post { pending?.success(mapOf("ok" to false, "error" to "Không đọc được ảnh trang vừa quét")) }
                    } else {
                        mainHandler.post { pending?.success(mapOf("ok" to true, "pages" to outList, "count" to outList.size)) }
                    }
                } catch (e: Throwable) {
                    mainHandler.post {
                        pending?.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi xử lý trang tài liệu đã quét")))
                    }
                }
            }
            return
        }
        if (requestCode == reqPickExamImage || requestCode == reqCaptureExamImage) {
            val pending = pendingPickExamImageResult
            pendingPickExamImageResult = null
            val camUri = pendingCameraPhotoUri
            pendingCameraPhotoUri = null
            if (resultCode != Activity.RESULT_OK) {
                if (camUri != null) {
                    try { contentResolver.delete(camUri, null, null) } catch (_: Throwable) {}
                }
                pending?.success(null)
                return
            }
            faceExecutor.execute {
                try {
                    var bmp: android.graphics.Bitmap? = null
                    var displayName = if (requestCode == reqCaptureExamImage) "bai_lam_camera.jpg" else "bai_lam.jpg"
                    val uri = if (requestCode == reqCaptureExamImage) (camUri ?: data?.data) else data?.data
                    if (uri != null) {
                        try {
                            contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                                val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                                if (idx >= 0 && cursor.moveToFirst()) {
                                    val n = cursor.getString(idx)
                                    if (!n.isNullOrBlank()) displayName = n
                                }
                            }
                        } catch (_: Throwable) {}
                        val rawBytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                        if (rawBytes != null && rawBytes.isNotEmpty()) {
                            val opts = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
                            android.graphics.BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, opts)
                            var sample = 1
                            val maxDim = 1600
                            while (opts.outWidth / sample > maxDim * 2 || opts.outHeight / sample > maxDim * 2) {
                                sample *= 2
                            }
                            val decOpts = android.graphics.BitmapFactory.Options().apply { inSampleSize = sample }
                            bmp = android.graphics.BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, decOpts)
                            // Tự xoay thẳng ảnh theo EXIF Orientation (sửa lỗi camera chụp đứng bị xoay ngang khi cắt 4T T2/T3)
                            val exifDeg = readJpegExifRotationDeg(rawBytes)
                            if (bmp != null && exifDeg != 0) {
                                val rotM = android.graphics.Matrix().apply { postRotate(exifDeg.toFloat()) }
                                val upright = android.graphics.Bitmap.createBitmap(bmp!!, 0, 0, bmp!!.width, bmp!!.height, rotM, true)
                                if (upright !== bmp) bmp!!.recycle()
                                bmp = upright
                            }
                        }
                    } else {
                        @Suppress("DEPRECATION")
                        bmp = data?.extras?.get("data") as? android.graphics.Bitmap
                    }
                    if (camUri != null) {
                        try { contentResolver.delete(camUri, null, null) } catch (_: Throwable) {}
                    }
                    if (bmp == null) {
                        mainHandler.post { pending?.success(mapOf("ok" to false, "error" to "Không đọc được ảnh bài làm")) }
                        return@execute
                    }
                    val maxSide = 1600
                    val w = bmp.width
                    val h = bmp.height
                    val scaled = if (w > maxSide || h > maxSide) {
                        val ratio = maxSide.toFloat() / maxOf(w, h).toFloat()
                        android.graphics.Bitmap.createScaledBitmap(bmp, (w * ratio).toInt().coerceAtLeast(1), (h * ratio).toInt().coerceAtLeast(1), true)
                    } else bmp
                    val baos = java.io.ByteArrayOutputStream()
                    scaled.compress(android.graphics.Bitmap.CompressFormat.JPEG, 84, baos)
                    if (scaled !== bmp) scaled.recycle()
                    bmp.recycle()
                    val jpgBytes = baos.toByteArray()
                    val b64 = android.util.Base64.encodeToString(jpgBytes, android.util.Base64.NO_WRAP)
                    mainHandler.post {
                        pending?.success(mapOf(
                            "ok" to true,
                            "name" to displayName,
                            "mimeType" to "image/jpeg",
                            "base64" to b64,
                            "size" to jpgBytes.size
                        ))
                    }
                } catch (e: Throwable) {
                    if (camUri != null) {
                        try { contentResolver.delete(camUri, null, null) } catch (_: Throwable) {}
                    }
                    mainHandler.post { pending?.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi xử lý ảnh bài làm"))) }
                }
            }
            return
        }
        if (requestCode == reqSpeechVi) {
            val pending = pendingSpeechResult
            pendingSpeechResult = null
            if (resultCode != Activity.RESULT_OK || data == null) {
                pending?.success(mapOf("ok" to false, "cancelled" to true))
                return
            }
            val matches = data.getStringArrayListExtra(android.speech.RecognizerIntent.EXTRA_RESULTS) ?: arrayListOf()
            pending?.success(mapOf("ok" to true, "matches" to matches))
            return
        }
        if (requestCode == reqPickRubricFile) {
            val pending = pendingPickRubricFileResult
            pendingPickRubricFileResult = null
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                pending?.success(null)
                return
            }
            val uri = data.data!!
            faceExecutor.execute {
                try {
                    var displayName = "dap_an"
                    contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                        val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (idx >= 0 && cursor.moveToFirst()) {
                            val n = cursor.getString(idx)
                            if (!n.isNullOrBlank()) displayName = n
                        }
                    }
                    val mime = (contentResolver.getType(uri) ?: "").lowercase()
                    val ext = displayName.substringAfterLast('.', "").lowercase()
                    val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                    if (bytes == null || bytes.isEmpty()) {
                        mainHandler.post { pending?.success(mapOf("ok" to false, "error" to "Tệp đáp án trống")) }
                        return@execute
                    }
                    if (mime.startsWith("text/") || ext in listOf("txt", "md", "csv", "json")) {
                        val text = String(bytes, Charsets.UTF_8)
                        mainHandler.post {
                            pending?.success(mapOf(
                                "ok" to true,
                                "name" to displayName,
                                "mimeType" to "text/plain",
                                "text" to text
                            ))
                        }
                    } else if (mime.startsWith("image/") || ext in listOf("jpg", "jpeg", "png", "webp")) {
                        val bmp = android.graphics.BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                        if (bmp == null) {
                            mainHandler.post { pending?.success(mapOf("ok" to false, "error" to "Không đọc được ảnh đáp án")) }
                            return@execute
                        }
                        val maxSide = 1600
                        val scaled = if (bmp.width > maxSide || bmp.height > maxSide) {
                            val r = maxSide.toFloat() / maxOf(bmp.width, bmp.height).toFloat()
                            android.graphics.Bitmap.createScaledBitmap(bmp, (bmp.width * r).toInt().coerceAtLeast(1), (bmp.height * r).toInt().coerceAtLeast(1), true)
                        } else bmp
                        val baos = java.io.ByteArrayOutputStream()
                        scaled.compress(android.graphics.Bitmap.CompressFormat.JPEG, 85, baos)
                        if (scaled !== bmp) scaled.recycle()
                        bmp.recycle()
                        val b64 = android.util.Base64.encodeToString(baos.toByteArray(), android.util.Base64.NO_WRAP)
                        mainHandler.post {
                            pending?.success(mapOf(
                                "ok" to true,
                                "name" to displayName,
                                "mimeType" to "image/jpeg",
                                "base64" to b64
                            ))
                        }
                    } else if (mime == "application/pdf" || ext == "pdf") {
                        if (bytes.size > 15 * 1024 * 1024) {
                            mainHandler.post { pending?.success(mapOf("ok" to false, "error" to "Tệp PDF vượt quá 15MB")) }
                            return@execute
                        }
                        val b64 = android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP)
                        mainHandler.post {
                            pending?.success(mapOf(
                                "ok" to true,
                                "name" to displayName,
                                "mimeType" to "application/pdf",
                                "base64" to b64
                            ))
                        }
                    } else {
                        mainHandler.post { pending?.success(mapOf("ok" to false, "error" to "Chỉ hỗ trợ tệp TXT, MD, CSV, PDF hoặc Ảnh đáp án")) }
                    }
                } catch (e: Throwable) {
                    mainHandler.post { pending?.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi đọc tệp đáp án"))) }
                }
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (requestCode == reqRecordAudio) {
            val pending = pendingAudioPermResult
            pendingAudioPermResult = null
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            if (granted) {
                startLiveSpeechInternal(pending)
            } else {
                pending?.success(mapOf("ok" to false, "error" to "Bạn cần cấp quyền Micro để nhập điểm bằng giọng nói."))
            }
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onDestroy() {
        destroyLiveSpeech()
        super.onDestroy()
    }
}
