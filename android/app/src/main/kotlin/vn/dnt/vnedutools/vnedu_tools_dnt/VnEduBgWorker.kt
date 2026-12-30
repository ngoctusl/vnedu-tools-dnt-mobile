package vn.dnt.vnedutools.vnedu_tools_dnt

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URI
import androidx.core.app.NotificationCompat
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

class VnEduBgWorker(appContext: Context, params: WorkerParameters) : Worker(appContext, params) {

    companion object {
        private const val WORK_NAME = "vnedu_dnt_bg_autosign"
        private const val EXT_PREFIX = "flutter.dnt_ext_store__"
        private val bgUpdateRunning = AtomicBoolean(false)

        fun ensureScheduled(context: Context) {
            val constraints = Constraints.Builder()
                .setRequiredNetworkType(NetworkType.CONNECTED)
                .build()
            val req = PeriodicWorkRequestBuilder<VnEduBgWorker>(15, TimeUnit.MINUTES)
                .setConstraints(constraints)
                .build()
            WorkManager.getInstance(context.applicationContext).enqueueUniquePeriodicWork(
                WORK_NAME,
                ExistingPeriodicWorkPolicy.UPDATE,
                req
            )
        }
    }

    override fun doWork(): Result {
        val prefs = applicationContext.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        // Check & auto-download app updates in background (runs even if autoSignOnLoad is off)
        try {
            checkAndAutoDownloadUpdate(prefs)
        } catch (_: Throwable) {}
        val cfgRaw = prefs.getString("${EXT_PREFIX}savedConfig", null) ?: return Result.success()
        val cfg = try { JSONObject(cfgRaw) } catch (_: Exception) { return Result.success() }
        if (!cfg.optBoolean("autoSignOnLoad", false)) {
            return Result.success()
        }

        // Check time window
        val cal = Calendar.getInstance()
        val nowMin = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        val afterLesson = cfg.optBoolean("autoSignAfterLesson", true)
        if (afterLesson) {
            if (nowMin < 7 * 60 || nowMin > 22 * 60) return Result.success()
        } else {
            val timeStr = cfg.optString("autoSignAfterTime", "17:00")
            val parts = timeStr.split(":")
            val startMin = if (parts.size == 2) {
                (parts[0].trim().toIntOrNull() ?: 17) * 60 + (parts[1].trim().toIntOrNull() ?: 0)
            } else 17 * 60
            if (nowMin < startMin || nowMin > 23 * 60 + 30) return Result.success()
        }

        // Determine vnEdu origin
        var origin = "https://vnedu.vn"
        try {
            val loginRaw = prefs.getString("${EXT_PREFIX}loginInfo", null)
            if (!loginRaw.isNullOrBlank()) {
                val loginObj = JSONObject(loginRaw)
                val o = loginObj.optString("origin", "").trim()
                if (o.startsWith("http")) origin = o.trimEnd('/')
            }
        } catch (_: Exception) {}

        // Pre-flight reachability check to vnEdu before spinning up headless WebView
        if (!isVnEduHostReachable(origin)) {
            return Result.success()
        }

        // Read notification preference
        var notifyOnAutoSign = true
        var autoDismissAutoSign = false
        try {
            val bellRaw = prefs.getString("flutter.dnt_lesson_bell_settings_v1", null)
            if (!bellRaw.isNullOrBlank()) {
                val bellObj = JSONObject(bellRaw)
                if (bellObj.has("autoSignSdbNotificationEnabled")) {
                    notifyOnAutoSign = bellObj.optBoolean("autoSignSdbNotificationEnabled", true)
                }
                if (bellObj.has("autoDismissAutoSignSdb")) {
                    autoDismissAutoSign = bellObj.optBoolean("autoDismissAutoSignSdb", false)
                }
            }
        } catch (_: Exception) {}

        val injectJs = try {
            applicationContext.assets.open("flutter_assets/assets/extension/inject-loader.js")
                .bufferedReader().use { it.readText() }
        } catch (_: Throwable) {
            return Result.success()
        }
        val loginInfoJs = try {
            applicationContext.assets.open("flutter_assets/assets/extension/scripts/login-info-main.js")
                .bufferedReader().use { it.readText() }
        } catch (_: Throwable) { "" }
        val excelReaderJs = try {
            applicationContext.assets.open("flutter_assets/assets/extension/libs/excel-reader.js")
                .bufferedReader().use { it.readText() }
        } catch (_: Throwable) { "" }

        val latch = CountDownLatch(1)
        val injected = AtomicBoolean(false)
        val reloadRetried = AtomicBoolean(false)
        val mainHandler = Handler(Looper.getMainLooper())
        var webView: WebView? = null

        val shimJs = """
            (function() {
              if (window.__dntBgShimReady) return;
              window.__dntBgShimReady = true;
              window.chrome = window.chrome || {};
              window.chrome.runtime = window.chrome.runtime || {
                lastError: null,
                id: 'vnedu_dnt_mobile_bg',
                onMessage: { addListener: function() {} },
                sendMessage: function(msg, cb) {
                  try {
                    if (msg && msg.action === 'NOTIFY_AUTO_SIGN_SDB_DONE') {
                      window.__dntBgBridge.onAutoSignDone(String(msg.week || ''), String(msg.summary || ''));
                    }
                  } catch (_) {}
                  if (typeof cb === 'function') setTimeout(function() { cb({ ok: true }); }, 10);
                }
              };
              window.chrome.storage = {
                onChanged: { addListener: function() {} },
                local: {
                  get: function(keys, cb) {
                    var out = {};
                    try {
                      var raw = window.__dntBgBridge.storageGet(JSON.stringify(keys === undefined ? null : keys));
                      out = JSON.parse(raw || '{}');
                    } catch (_) {}
                    if (typeof cb === 'function') cb(out);
                    return Promise.resolve(out);
                  },
                  set: function(items, cb) {
                    try { window.__dntBgBridge.storageSet(JSON.stringify(items || {})); } catch (_) {}
                    if (typeof cb === 'function') cb();
                    return Promise.resolve();
                  },
                  remove: function(keys, cb) {
                    if (typeof cb === 'function') cb();
                    return Promise.resolve();
                  }
                }
              };
              // Watch for vnedu401 session-expired dialog in headless background WebView
              var _dnt401Ticks = 0;
              var _dnt401Timer = setInterval(function() {
                _dnt401Ticks++;
                if (_dnt401Ticks > 20) { clearInterval(_dnt401Timer); return; }
                try {
                  var txt = (document.body && document.body.innerText) || '';
                  if (txt.indexOf('vnedu401') !== -1 || txt.indexOf('Phiên làm việc hết hiệu lực') !== -1) {
                    clearInterval(_dnt401Timer);
                    if (window.__dntBgBridge && window.__dntBgBridge.onSessionExpired) {
                      window.__dntBgBridge.onSessionExpired();
                    }
                  }
                } catch (_) {}
              }, 1500);
            })();
        """.trimIndent()

        mainHandler.post {
            try {
                val wv = WebView(applicationContext)
                webView = wv
                wv.settings.javaScriptEnabled = true
                wv.settings.domStorageEnabled = true
                wv.settings.cacheMode = WebSettings.LOAD_DEFAULT
                wv.settings.userAgentString =
                    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
                CookieManager.getInstance().setAcceptCookie(true)
                CookieManager.getInstance().setAcceptThirdPartyCookies(wv, true)

                wv.addJavascriptInterface(object {
                    @JavascriptInterface
                    fun storageGet(keysJson: String): String {
                        val res = JSONObject()
                        try {
                            val all = prefs.all
                            if (keysJson == "null" || keysJson.isBlank()) {
                                for ((k, v) in all) {
                                    if (k.startsWith(EXT_PREFIX) && v is String) {
                                        val clean = k.removePrefix(EXT_PREFIX)
                                        res.put(clean, parseJsonVal(v))
                                    }
                                }
                            } else if (keysJson.startsWith("[")) {
                                val arr = JSONArray(keysJson)
                                for (i in 0 until arr.length()) {
                                    val key = arr.optString(i)
                                    val raw = prefs.getString("$EXT_PREFIX$key", null)
                                    if (raw != null) res.put(key, parseJsonVal(raw))
                                }
                            } else if (keysJson.startsWith("{")) {
                                val obj = JSONObject(keysJson)
                                val it = obj.keys()
                                while (it.hasNext()) {
                                    val key = it.next()
                                    val raw = prefs.getString("$EXT_PREFIX$key", null)
                                    res.put(key, if (raw != null) parseJsonVal(raw) else obj.opt(key))
                                }
                            } else {
                                val key = keysJson.trim('"')
                                val raw = prefs.getString("$EXT_PREFIX$key", null)
                                if (raw != null) res.put(key, parseJsonVal(raw))
                            }
                        } catch (_: Exception) {}
                        return res.toString()
                    }

                    @JavascriptInterface
                    fun storageSet(itemsJson: String) {
                        try {
                            val obj = JSONObject(itemsJson)
                            val ed = prefs.edit()
                            val it = obj.keys()
                            while (it.hasNext()) {
                                val key = it.next()
                                val v = obj.opt(key)
                                ed.putString("$EXT_PREFIX$key", if (v is String) JSONObject.quote(v) else (v?.toString() ?: "null"))
                            }
                            ed.apply()
                        } catch (_: Exception) {}
                    }

                    @JavascriptInterface
                    fun onAutoSignDone(week: String, summary: String) {
                        if (notifyOnAutoSign) {
                            showAutoSignNotification(week, summary, autoDismissAutoSign)
                        }
                        latch.countDown()
                    }

                    @JavascriptInterface
                    fun onSessionExpired() {
                        if (reloadRetried.compareAndSet(false, true)) {
                            injected.set(false)
                            mainHandler.postDelayed({
                                try {
                                    webView?.loadUrl("$origin/v5/")
                                } catch (_: Exception) {
                                    latch.countDown()
                                }
                            }, 800L)
                        } else {
                            latch.countDown()
                        }
                    }
                }, "__dntBgBridge")

                wv.webViewClient = object : WebViewClient() {
                    override fun onReceivedError(
                        view: WebView?,
                        request: WebResourceRequest?,
                        error: WebResourceError?
                    ) {
                        super.onReceivedError(view, request, error)
                        if (request?.isForMainFrame == true) {
                            if (reloadRetried.compareAndSet(false, true)) {
                                injected.set(false)
                                mainHandler.postDelayed({
                                    try {
                                        view?.loadUrl("$origin/v5/")
                                    } catch (_: Exception) {
                                        latch.countDown()
                                    }
                                }, 1500L)
                            } else {
                                latch.countDown()
                            }
                        }
                    }

                    override fun onPageFinished(view: WebView?, url: String?) {
                        val u = url ?: return
                        if (u.contains("user.vnedu.vn") || u.contains("/sso")) {
                            // Session expired, needs interactive login when user opens app
                            latch.countDown()
                            return
                        }
                        if (u.contains("vnedu.vn") && injected.compareAndSet(false, true)) {
                            view?.evaluateJavascript(shimJs, null)
                            if (excelReaderJs.isNotBlank()) view?.evaluateJavascript(excelReaderJs, null)
                            view?.evaluateJavascript(injectJs, null)
                            if (loginInfoJs.isNotBlank()) {
                                mainHandler.postDelayed({
                                    try { view?.evaluateJavascript(loginInfoJs, null) } catch (_: Throwable) {}
                                }, 450L)
                            }
                        }
                    }
                }
                wv.loadUrl("$origin/v5/")
            } catch (_: Exception) {
                latch.countDown()
            }
        }

        try {
            latch.await(60, TimeUnit.SECONDS)
        } catch (_: InterruptedException) {}

        mainHandler.post {
            try {
                webView?.stopLoading()
                webView?.destroy()
                webView = null
            } catch (_: Exception) {}
        }
        return Result.success()
    }

    private fun isVnEduHostReachable(originUrl: String): Boolean {
        return try {
            val host = URI(originUrl).host?.takeIf { it.isNotBlank() } ?: "vnedu.vn"
            Socket().use { sock ->
                sock.connect(InetSocketAddress(host, 443), 4000)
            }
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun parseJsonVal(raw: String): Any {
        val t = raw.trim()
        return try {
            when {
                t.startsWith("{") -> JSONObject(t)
                t.startsWith("[") -> JSONArray(t)
                t == "true" -> true
                t == "false" -> false
                t.startsWith('"') && t.endsWith('"') -> JSONArray("[$t]").get(0)
                t.toLongOrNull() != null -> t.toLong()
                t.toDoubleOrNull() != null -> t.toDouble()
                else -> raw
            }
        } catch (_: Exception) { raw }
    }

    private fun showAutoSignNotification(week: String, summary: String, autoDismiss: Boolean = false) {
        val nm = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val channelId = "dnt_auto_sign_sdb_done"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(
                channelId,
                "Thông báo sau khi ký SĐB tự động",
                NotificationManager.IMPORTANCE_HIGH
            )
            nm.createNotificationChannel(ch)
        }
        val weekSuffix = if (week.isNotBlank()) " (Tuần $week)" else ""
        val title = "✅ Đã ký Sổ đầu bài tự động$weekSuffix"
        val body = if (summary.isNotBlank()) "Đã ký $summary" else "Đã hoàn tất ký Sổ đầu bài tự động."

        val launchIntent = applicationContext.packageManager.getLaunchIntentForPackage(applicationContext.packageName)
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val pi = if (launchIntent != null) PendingIntent.getActivity(applicationContext, 7000, launchIntent, piFlags) else null

        val notif = NotificationCompat.Builder(applicationContext, channelId)
            .setSmallIcon(applicationContext.applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .apply {
                if (pi != null) setContentIntent(pi)
                if (autoDismiss) setTimeoutAfter(20_000L)
            }
            .build()
        nm.notify(7000, notif)
    }

    private fun parseSemver3(raw: String): IntArray {
        val cleaned = raw.trim()
            .removePrefix("v").removePrefix("V")
            .substringBefore("+").substringBefore("-")
        val parts = cleaned.split(".")
        return IntArray(3) { idx ->
            if (idx < parts.size) {
                parts[idx].filter { it.isDigit() }.toIntOrNull() ?: 0
            } else 0
        }
    }

    private fun isNewerSemver(remoteVer: String, currentVer: String): Boolean {
        val r = parseSemver3(remoteVer)
        val c = parseSemver3(currentVer)
        for (i in 0 until 3) {
            if (r[i] != c[i]) return r[i] > c[i]
        }
        return false
    }

    private fun getInstalledVersionName(): String {
        return try {
            val pm = applicationContext.packageManager
            val pInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(applicationContext.packageName, android.content.pm.PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(applicationContext.packageName, 0)
            }
            (pInfo.versionName ?: "0.0.0").substringBefore("+")
        } catch (_: Throwable) {
            "0.0.0"
        }
    }

    private fun openFollowingRedirects(urlStr: String, rangeStart: Long = 0L): HttpURLConnection {
        var currentUrl = urlStr
        var redirects = 0
        while (redirects < 6) {
            val conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 15_000
                readTimeout = 30_000
                instanceFollowRedirects = false
                setRequestProperty("User-Agent", "VnEdu-Tools-DNT-Mobile")
                if (rangeStart > 0L) {
                    setRequestProperty("Range", "bytes=$rangeStart-")
                }
            }
            val code = conn.responseCode
            if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {
                val loc = conn.getHeaderField("Location")
                conn.disconnect()
                if (loc.isNullOrBlank()) throw Exception("Redirect without Location")
                currentUrl = URL(URL(currentUrl), loc).toString()
                redirects++
                continue
            }
            return conn
        }
        throw Exception("Too many redirects")
    }

    private fun showBgUpdateProgressNotif(version: String, received: Long, total: Long) {
        try {
            val nm = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            val channelId = "dnt_app_update_progress_v1"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val ch = NotificationChannel(
                    channelId,
                    "Tiến trình tải bản cập nhật",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Hiển thị tiến trình tải nền bản cập nhật mới"
                    setSound(null, null)
                    enableVibration(false)
                }
                nm.createNotificationChannel(ch)
            }
            val pct = if (total > 0L) ((received * 100L) / total).toInt().coerceIn(0, 100) else 0
            val recMb = String.format(java.util.Locale.US, "%.1f", received / (1024.0 * 1024.0))
            val text = if (total > 0L) {
                val totMb = String.format(java.util.Locale.US, "%.1f", total / (1024.0 * 1024.0))
                "$recMb / $totMb MB"
            } else "$recMb MB"
            val iconRes = applicationContext.resources.getIdentifier("ic_launcher", "mipmap", applicationContext.packageName)
                .takeIf { it != 0 } ?: android.R.drawable.stat_sys_download
            val notif = NotificationCompat.Builder(applicationContext, channelId)
                .setSmallIcon(iconRes)
                .setContentTitle("Đang tải bản cập nhật v$version ($pct%)")
                .setContentText(text)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .setOnlyAlertOnce(true)
                .setOngoing(true)
                .setSilent(true)
                .setProgress(100, pct, total <= 0L)
                .build()
            nm.notify(8951, notif)
        } catch (_: Throwable) {}
    }

    private fun cancelBgUpdateProgressNotif() {
        try {
            val nm = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.cancel(8951)
        } catch (_: Throwable) {}
    }

    private fun postBgUpdateReadyNotificationIfNeeded(prefs: SharedPreferences, ver: String, apkFile: File) {
        if (!apkFile.exists() || apkFile.length() <= 0L) return
        val lastReady = prefs.getString("flutter.dnt_update_last_ready_ver", "") ?: ""
        if (lastReady == ver) return
        val nm = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val channelId = "dnt_app_update_v1"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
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
        val tapIntent = Intent(applicationContext, MainActivity::class.java).apply {
            putExtra("dnt_install_apk_path", apkFile.absolutePath)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val installPi = PendingIntent.getActivity(applicationContext, 8950, tapIntent, piFlags)
        val iconRes = applicationContext.resources.getIdentifier("ic_launcher", "mipmap", applicationContext.packageName)
            .takeIf { it != 0 } ?: android.R.drawable.stat_sys_download_done
        val notif = NotificationCompat.Builder(applicationContext, channelId)
            .setSmallIcon(iconRes)
            .setContentTitle("Đã tải xong bản cập nhật v$ver")
            .setContentText("Chạm vào đây để cài đặt bản cập nhật ngay.")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setContentIntent(installPi)
            .addAction(0, "Cài đặt ngay", installPi)
            .build()
        nm.notify(8950, notif)
        prefs.edit().putString("flutter.dnt_update_last_ready_ver", ver).apply()
    }

    private fun checkAndAutoDownloadUpdate(prefs: SharedPreferences) {
        // Respect user's auto-download preference (default ON)
        if (!prefs.getBoolean("flutter.dnt_update_auto_download", true)) return
        if (!bgUpdateRunning.compareAndSet(false, true)) return
        try {
            val currentVer = getInstalledVersionName()
            val baseDir = applicationContext.filesDir

            // Only use ETag If-None-Match if cached release is already installed or already fully downloaded
            val savedEtag = prefs.getString("dnt_bg_update_etag", "") ?: ""
            val savedEtagVer = prefs.getString("dnt_bg_update_etag_ver", "") ?: ""
            val savedEtagSize = prefs.getLong("dnt_bg_update_etag_size", 0L)
            var canUseEtag = false
            if (savedEtag.isNotBlank() && savedEtagVer.isNotBlank()) {
                if (!isNewerSemver(savedEtagVer, currentVer)) {
                    canUseEtag = true
                } else {
                    val safeSaved = savedEtagVer.replace(Regex("[^0-9A-Za-z._-]"), "_")
                    val existingApk = File(baseDir, "vnedu_tools_dnt_v${safeSaved}.apk")
                    if (existingApk.exists() && existingApk.length() > 0L && (savedEtagSize <= 0L || existingApk.length() == savedEtagSize)) {
                        canUseEtag = true
                    }
                }
            }

            val apiConn = (URL("https://api.github.com/repos/ngoctusl/vnedu-tools-dnt-mobile/releases/latest").openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 10_000
                readTimeout = 12_000
                setRequestProperty("Accept", "application/vnd.github+json")
                setRequestProperty("User-Agent", "VnEdu-Tools-DNT-Mobile")
                if (canUseEtag) {
                    setRequestProperty("If-None-Match", savedEtag)
                }
            }
            var remoteVer = ""
            var apkUrl = ""
            var apkSize = 0L
            var apkSha256 = prefs.getString("dnt_bg_update_etag_sha256", "") ?: "" 
            val code = try { apiConn.responseCode } catch (_: Throwable) { -1 }
            if (code == 304) {
                apiConn.disconnect()
                return
            }
            if (code in 200..299) {
                val newEtag = apiConn.getHeaderField("ETag") ?: ""
                val bodyStr = apiConn.inputStream.bufferedReader().use { it.readText() }
                apiConn.disconnect()

                val rel = JSONObject(bodyStr)
                if (rel.optBoolean("draft", false) || rel.optBoolean("prerelease", false)) return
                val tagName = rel.optString("tag_name", "").trim()
                remoteVer = tagName.removePrefix("v").removePrefix("V").trim()
                val assets = rel.optJSONArray("assets")
                if (assets != null) {
                    for (i in 0 until assets.length()) {
                        val a = assets.optJSONObject(i) ?: continue
                        val name = a.optString("name", "").lowercase()
                        val dl = a.optString("browser_download_url", "").trim()
                        if (!name.endsWith(".apk") || dl.isEmpty()) continue
                        if (apkUrl.isEmpty() || name.contains("arm64") || name.contains("universal")) {
                            apkUrl = dl
                            apkSize = a.optLong("size", 0L)
                            val rawDigest = a.optString("digest", "").trim().lowercase()
                            val cleanDigest = if (rawDigest.startsWith("sha256:")) rawDigest.substring(7).trim() else rawDigest
                            if (cleanDigest.length == 64) apkSha256 = cleanDigest
                            if (name.contains("arm64")) break
                        }
                    }
                }
                if (newEtag.isNotBlank() && remoteVer.isNotEmpty()) {
                    prefs.edit()
                        .putString("dnt_bg_update_etag", newEtag)
                        .putString("dnt_bg_update_etag_ver", remoteVer)
                        .putLong("dnt_bg_update_etag_size", apkSize)
                        .putString("dnt_bg_update_etag_sha256", apkSha256)
                        .apply()
                }
            } else {
                try { apiConn.disconnect() } catch (_: Throwable) {}
                // Fallback không giới hạn GitHub API (tránh lỗi 403 Rate Limit): đọc redirect /releases/latest
                try {
                    val webConn = (URL("https://github.com/ngoctusl/vnedu-tools-dnt-mobile/releases/latest").openConnection() as HttpURLConnection).apply {
                        requestMethod = "GET"
                        connectTimeout = 10_000
                        readTimeout = 12_000
                        instanceFollowRedirects = false
                        setRequestProperty("User-Agent", "VnEdu-Tools-DNT-Mobile")
                    }
                    val loc = webConn.getHeaderField("Location") ?: ""
                    webConn.disconnect()
                    val m = Regex("/releases/tag/[vV]?([0-9]+(?:[.][0-9]+){1,2})").find(loc)
                    if (m != null) {
                        remoteVer = m.groupValues[1].trim()
                        apkUrl = "https://github.com/ngoctusl/vnedu-tools-dnt-mobile/releases/download/v${remoteVer}/VnEduToolsDNT-v${remoteVer}-Android.apk"
                        apkSize = 0L
                    }
                } catch (_: Throwable) {}
            }

            if (remoteVer.isEmpty()) return

            if (!isNewerSemver(remoteVer, currentVer)) return
            if (apkUrl.isEmpty()) return

            val safeVer = remoteVer.replace(Regex("[^0-9A-Za-z._-]"), "_")
            val targetFile = File(baseDir, "vnedu_tools_dnt_v${safeVer}.apk")
            val partFile = File(baseDir, "vnedu_tools_dnt_v${safeVer}.apk.part")

            fun verifyBgApk(file: File, expectedSize: Long, expectedSha: String, precomputedSha: String = ""): Boolean {
                if (!file.exists() || !file.isFile) return false
                val len = file.length()
                if (len < 5L * 1024L * 1024L) return false
                if (expectedSize > 0L && len != expectedSize) return false
                val zipOk = try {
                    java.util.zip.ZipFile(file).use { zf -> zf.getEntry("AndroidManifest.xml") != null }
                } catch (_: Throwable) { false }
                if (!zipOk) return false
                if (expectedSha.length == 64) {
                    val actual = if (precomputedSha.length == 64) precomputedSha else try {
                        val md = java.security.MessageDigest.getInstance("SHA-256")
                        val b = ByteArray(64 * 1024)
                        java.io.FileInputStream(file).use { fis ->
                            while (true) {
                                val r = fis.read(b)
                                if (r <= 0) break
                                md.update(b, 0, r)
                            }
                        }
                        md.digest().joinToString("") { "%02x".format(it) }
                    } catch (_: Throwable) { "" }
                    if (!actual.equals(expectedSha, ignoreCase = true)) return false
                }
                return true
            }

            // Already fully downloaded -> verify integrity; if corrupt, delete and re-download
            if (targetFile.exists()) {
                if (verifyBgApk(targetFile, apkSize, apkSha256)) {
                    postBgUpdateReadyNotificationIfNeeded(prefs, remoteVer, targetFile)
                    return
                } else {
                    try { targetFile.delete() } catch (_: Throwable) {}
                }
            }

            // Skip if Flutter foreground is actively writing to .part right now
            if (partFile.exists() && (System.currentTimeMillis() - partFile.lastModified() < 15_000L)) {
                return
            }

            // Clean up old version APKs to save storage
            try {
                baseDir.listFiles()?.forEach { f ->
                    val n = f.name
                    if (n.startsWith("vnedu_tools_dnt_v") &&
                        (n.endsWith(".apk") || n.endsWith(".apk.part")) &&
                        n != targetFile.name && n != partFile.name) {
                        try { f.delete() } catch (_: Throwable) {}
                    }
                }
            } catch (_: Throwable) {}

            // Download with Fail-Fast header/first-chunk check + streaming SHA-256 + auto-retry (up to 3 attempts)
            for (attempt in 1..3) {
                var dlConn: HttpURLConnection? = null
                try {
                    var existingBytes = if (partFile.exists()) partFile.length() else 0L
                    if (apkSize > 0L && existingBytes >= apkSize) {
                        try { partFile.delete() } catch (_: Throwable) {}
                        existingBytes = 0L
                    }
                    dlConn = openFollowingRedirects(apkUrl, existingBytes)
                    val dlCode = dlConn.responseCode
                    if (dlCode == 416) {
                        try { partFile.delete() } catch (_: Throwable) {}
                        dlConn.disconnect()
                        continue
                    }
                    if (dlCode != 200 && dlCode != 206) {
                        dlConn.disconnect()
                        continue
                    }
                    // Fail-Fast 0%: chặn trang lỗi HTML/JSON ngay từ Header
                    val ct = (dlConn.contentType ?: "").lowercase()
                    if (ct.startsWith("text/") || ct.contains("application/json")) {
                        try { partFile.delete() } catch (_: Throwable) {}
                        dlConn.disconnect()
                        continue
                    }
                    val append = (dlCode == 206 && existingBytes > 0L)
                    if (!append) existingBytes = 0L
                    val contentLen = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) dlConn.contentLengthLong else dlConn.contentLength.toLong()
                    if (apkSize > 0L && contentLen > 0L && (existingBytes + contentLen) != apkSize) {
                        try { partFile.delete() } catch (_: Throwable) {}
                        dlConn.disconnect()
                        continue
                    }
                    val totalBytes = when {
                        apkSize > 0L -> apkSize
                        contentLen > 0L -> existingBytes + contentLen
                        else -> 0L
                    }

                    var received = existingBytes
                    var lastNotifMs = 0L
                    val streamMd = if (!append && apkSha256.length == 64) java.security.MessageDigest.getInstance("SHA-256") else null
                    val hdrProbe = ByteArray(4)
                    var hdrProbeLen = 0
                    var hdrChecked = append
                    showBgUpdateProgressNotif(remoteVer, received, totalBytes)

                    FileOutputStream(partFile, append).use { fos ->
                        val buf = ByteArray(64 * 1024)
                        dlConn.inputStream.use { ins ->
                            while (true) {
                                val read = ins.read(buf)
                                if (read == -1) break
                                if (!hdrChecked) {
                                    val need = minOf(4 - hdrProbeLen, read)
                                    System.arraycopy(buf, 0, hdrProbe, hdrProbeLen, need)
                                    hdrProbeLen += need
                                    if (hdrProbeLen >= 4) {
                                        val isPk = hdrProbe[0] == 0x50.toByte() && hdrProbe[1] == 0x4B.toByte() &&
                                            hdrProbe[2] == 0x03.toByte() && hdrProbe[3] == 0x04.toByte()
                                        if (!isPk) throw java.io.IOException("invalid_apk_magic_early")
                                        hdrChecked = true
                                    }
                                }
                                fos.write(buf, 0, read)
                                streamMd?.update(buf, 0, read)
                                received += read
                                if (apkSize > 0L && received > apkSize) {
                                    throw java.io.IOException("apk_size_overflow")
                                }
                                val nowMs = System.currentTimeMillis()
                                if (nowMs - lastNotifMs >= 1_200L) {
                                    lastNotifMs = nowMs
                                    showBgUpdateProgressNotif(remoteVer, received, totalBytes)
                                }
                            }
                        }
                        fos.flush()
                    }
                    dlConn.disconnect()
                    dlConn = null

                    val streamSha = streamMd?.digest()?.joinToString("") { "%02x".format(it) } ?: ""
                    val expectedTotal = if (apkSize > 0L) apkSize else totalBytes
                    if (!verifyBgApk(partFile, expectedTotal, apkSha256, streamSha)) {
                        try { partFile.delete() } catch (_: Throwable) {}
                        if (attempt < 3) {
                            try { Thread.sleep(1_500L * attempt) } catch (_: InterruptedException) {}
                            continue
                        }
                        return
                    }
                    if (targetFile.exists()) {
                        try { targetFile.delete() } catch (_: Throwable) {}
                    }
                    if (partFile.renameTo(targetFile)) {
                        cancelBgUpdateProgressNotif()
                        postBgUpdateReadyNotificationIfNeeded(prefs, remoteVer, targetFile)
                        return
                    }
                } catch (_: Throwable) {
                    try { dlConn?.disconnect() } catch (_: Throwable) {}
                    if (attempt >= 3) break
                    try { Thread.sleep(1_500L * attempt) } catch (_: InterruptedException) {}
                }
            }
        } finally {
            cancelBgUpdateProgressNotif()
            bgUpdateRunning.set(false)
        }
    }
}
