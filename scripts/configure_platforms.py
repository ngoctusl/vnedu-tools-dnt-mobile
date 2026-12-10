#!/usr/bin/env python3
"""
Configures generated Android and iOS platform files after `flutter create` & `flutter pub get`
so VnEdu Tools - DNT builds cleanly on GitHub Actions for both Android & iOS.
"""
import os
import re
from pathlib import Path


def patch_pub_cache_proguard():
    """Patch legacy proguard-android.txt references in pub-cache plugins for AGP 9+ compatibility."""
    pub_cache = Path(os.environ.get("PUB_CACHE") or (Path.home() / ".pub-cache"))
    hosted = pub_cache / "hosted" / "pub.dev"
    if not hosted.exists():
        return
    patched = 0
    for gradle_file in hosted.rglob("build.gradle*"):
        if not gradle_file.is_file():
            continue
        try:
            text = gradle_file.read_text(encoding="utf-8", errors="ignore")
        except Exception:
            continue
        if "proguard-android.txt" in text:
            new_text = text.replace(
                "proguard-android.txt", "proguard-android-optimize.txt"
            )
            gradle_file.write_text(new_text, encoding="utf-8")
            patched += 1
            print(f"[OK] Patched proguard-android.txt in {gradle_file}")
    if patched == 0:
        print("[INFO] No legacy proguard-android.txt found in pub-cache")



def configure_android_signing():
    jks = Path("scripts/dnt_upload_key.jks")
    if not jks.exists():
        print("[WARN] scripts/dnt_upload_key.jks not found, skipping fixed signing")
        return

    kts = Path("android/app/build.gradle.kts")
    if kts.exists():
        text = kts.read_text(encoding="utf-8")
        if 'create("release")' not in text:
            signing_block = """    signingConfigs {
        create("release") {
            storeFile = file("../../scripts/dnt_upload_key.jks")
            storePassword = "dnt_vnedu_2026"
            keyAlias = "dnt_vnedu_key"
            keyPassword = "dnt_vnedu_2026"
        }
    }

    buildTypes {"""
            text = text.replace("    buildTypes {", signing_block, 1)
            text = text.replace(
                'signingConfig = signingConfigs.getByName("debug")',
                'signingConfig = signingConfigs.getByName("release")',
            )
            kts.write_text(text, encoding="utf-8")
            print("[OK] Configured fixed release signing in build.gradle.kts")

    groovy = Path("android/app/build.gradle")
    if groovy.exists():
        text = groovy.read_text(encoding="utf-8")
        if "signingConfigs {" not in text:
            signing_block = """    signingConfigs {
        release {
            storeFile file("../../scripts/dnt_upload_key.jks")
            storePassword "dnt_vnedu_2026"
            keyAlias "dnt_vnedu_key"
            keyPassword "dnt_vnedu_2026"
        }
    }

    buildTypes {"""
            text = text.replace("    buildTypes {", signing_block, 1)
            text = text.replace(
                "signingConfig signingConfigs.debug",
                "signingConfig signingConfigs.release",
            )
            groovy.write_text(text, encoding="utf-8")
            print("[OK] Configured fixed release signing in build.gradle")



def configure_android():
    manifest = Path("android/app/src/main/AndroidManifest.xml")
    if manifest.exists():
        text = manifest.read_text(encoding="utf-8")
        if "android.permission.INTERNET" not in text:
            text = text.replace(
                "<application",
                '    <uses-permission android:name="android.permission.INTERNET"/>\n'
                '    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>\n'
                '    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>\n'
                '    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM"/>\n'
                '    <uses-permission android:name="android.permission.USE_EXACT_ALARM"/>\n'
                '    <uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"/>\n'
                '    <uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>\n'
                '    <uses-permission android:name="android.permission.USE_FULL_SCREEN_INTENT"/>\n'
                '    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32"/>\n'
                '    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="29"/>\n'
                '    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>\n'
                '    <uses-permission android:name="android.permission.VIBRATE"/>\n'
                '    <uses-permission android:name="android.permission.WAKE_LOCK"/>\n\n'
                "    <application",
                1,
            )
        if "ScheduledNotificationBootReceiver" not in text:
            receivers = (
                '        <receiver android:exported="false" android:name=".VnEduAlarmReceiver">\n'
                '            <intent-filter>\n'
                '                <action android:name="android.intent.action.BOOT_COMPLETED"/>\n'
                '                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>\n'
                '                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>\n'
                '                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>\n'
                '                <action android:name="android.intent.action.TIME_SET"/>\n'
                '                <action android:name="android.intent.action.TIMEZONE_CHANGED"/>\n'
                '            </intent-filter>\n'
                '        </receiver>\n'
                '        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />\n'
                '        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">\n'
                '            <intent-filter>\n'
                '                <action android:name="android.intent.action.BOOT_COMPLETED"/>\n'
                '                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>\n'
                '                <action android:name="android.intent.action.QUICKBOOT_POWERON" />\n'
                '                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>\n'
                '            </intent-filter>\n'
                '        </receiver>\n'
                '    </application>'
            )
            text = text.replace("    </application>", receivers, 1)
        if "android.intent.action.TTS_SERVICE" not in text:
            tts_query = (
                '    <queries>\n'
                '        <intent>\n'
                '            <action android:name="android.intent.action.TTS_SERVICE" />\n'
                '        </intent>\n'
                '    </queries>\n'
                '</manifest>'
            )
            text = text.replace("</manifest>", tts_query, 1)
        if "usesCleartextTraffic" not in text:
            text = text.replace(
                "<application",
                '<application\n        android:usesCleartextTraffic="true"',
                1,
            )
        text = re.sub(
            r'android:label="[^"]*"',
            'android:label="VnEdu Tools DNT"',
            text,
            count=1,
        )
        manifest.write_text(text, encoding="utf-8")
        print("[OK] Patched AndroidManifest.xml")


    # Write ProGuard/R8 rules to preserve Gson TypeToken generic signatures for flutter_local_notifications
    proguard_rules = Path("android/app/proguard-rules.pro")
    proguard_rules.parent.mkdir(parents=True, exist_ok=True)
    proguard_rules.write_text(
        """# Preserve generic signatures for Gson TypeToken (fixes flutter_local_notifications R8 crash)
-keepattributes Signature
-keepattributes *Annotation*
-keepattributes EnclosingMethod
-keepattributes InnerClasses

-keep class com.google.gson.** { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-keep public class * extends com.google.gson.TypeAdapter
-keep public class * extends com.google.gson.TypeAdapterFactory
-keep public class * extends com.google.gson.JsonSerializer
-keep public class * extends com.google.gson.JsonDeserializer

-keep class com.dexterous.flutterlocalnotifications.** { *; }
-dontwarn com.dexterous.flutterlocalnotifications.**
-keep class androidx.startup.** { *; }
-keep class androidx.work.** { *; }
-keep class androidx.work.impl.** { *; }
-keep class androidx.work.impl.WorkDatabase { *; }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
-keep class * extends androidx.room.RoomDatabase { *; }
-keep class * extends androidx.work.Worker { *; }
-keep class * extends androidx.work.ListenableWorker { *; }
-dontwarn androidx.work.**
-dontwarn androidx.room.**
-keep class * extends android.content.BroadcastReceiver { *; }
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
""",
        encoding="utf-8",
    )
    print("[OK] Wrote android/app/proguard-rules.pro (Gson TypeToken & notifications keep rules)")

    kts_path = Path("android/app/build.gradle.kts")
    if kts_path.exists():
        g = kts_path.read_text(encoding="utf-8")
        g = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 21", g)
        g = g.replace("proguard-android.txt", "proguard-android-optimize.txt")
        if "isCoreLibraryDesugaringEnabled" not in g:
            g = g.replace(
                "compileOptions {",
                "compileOptions {\n        isCoreLibraryDesugaringEnabled = true",
                1,
            )
        if "proguard-rules.pro" not in g:
            g = g.replace(
                'signingConfig = signingConfigs.getByName("release")',
                'signingConfig = signingConfigs.getByName("release")\n            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")',
                1,
            )
            if "proguard-rules.pro" not in g:
                g = g.replace(
                    'signingConfig = signingConfigs.getByName("debug")',
                    'signingConfig = signingConfigs.getByName("debug")\n            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")',
                    1,
                )
        if "desugar_jdk_libs" not in g:
            g += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n    implementation("androidx.work:work-runtime-ktx:2.9.1")\n}\n'
        elif "work-runtime-ktx" not in g:
            g += '\ndependencies {\n    implementation("androidx.work:work-runtime-ktx:2.9.1")\n}\n'
        kts_path.write_text(g, encoding="utf-8")
        print(f"[OK] Patched {kts_path} (desugaring enabled)")

    groovy_path = Path("android/app/build.gradle")
    if groovy_path.exists():
        g = groovy_path.read_text(encoding="utf-8")
        g = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 21", g)
        g = g.replace("proguard-android.txt", "proguard-android-optimize.txt")
        if "coreLibraryDesugaringEnabled" not in g:
            g = g.replace(
                "compileOptions {",
                "compileOptions {\n        coreLibraryDesugaringEnabled true",
                1,
            )
        if "proguard-rules.pro" not in g:
            g = g.replace(
                "signingConfig signingConfigs.release",
                'signingConfig signingConfigs.release\n            proguardFiles getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro"',
                1,
            )
            if "proguard-rules.pro" not in g:
                g = g.replace(
                    "signingConfig signingConfigs.debug",
                    'signingConfig signingConfigs.debug\n            proguardFiles getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro"',
                    1,
                )
        if "desugar_jdk_libs" not in g:
            g += '\ndependencies {\n    coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:2.1.4"\n    implementation "androidx.work:work-runtime-ktx:2.9.1"\n}\n'
        elif "work-runtime-ktx" not in g:
            g += '\ndependencies {\n    implementation "androidx.work:work-runtime-ktx:2.9.1"\n}\n'
        groovy_path.write_text(g, encoding="utf-8")
        print(f"[OK] Patched {groovy_path} (desugaring enabled)")




def configure_android_main_activity():
    kotlin_root = Path("android/app/src/main/kotlin")
    if not kotlin_root.exists():
        print("[WARN] android/app/src/main/kotlin not found, skipping MainActivity patch")
        return
    candidates = list(kotlin_root.rglob("MainActivity.kt"))
    if not candidates:
        print("[WARN] MainActivity.kt not found")
        return
    target = candidates[0]
    old_text = target.read_text(encoding="utf-8")
    pkg_match = re.search(r"^package\s+([\w.]+)", old_text, re.M)
    pkg_name = pkg_match.group(1) if pkg_match else "com.dnt.vnedu_tools_dnt"

    kt_code = f"""package {pkg_name}

import android.Manifest
import android.app.Activity
import android.app.AlarmManager
import android.app.KeyguardManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.pm.PackageManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

class MainActivity : FlutterActivity() {{
    private val channelName = "vnedu_tools_dnt/permissions"
    private var pendingAuthResult: MethodChannel.Result? = null
    private val reqDeviceAuth = 4099

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)
        try {{ VnEduBgWorker.ensureScheduled(applicationContext) }} catch (_: Throwable) {{}}
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler {{ call, result ->
                when (call.method) {{
                    "checkPermissions" -> {{
                        val notifGranted = NotificationManagerCompat.from(this).areNotificationsEnabled()
                        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                        val ignoringBattery = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                            pm?.isIgnoringBatteryOptimizations(packageName) ?: true
                        }} else {{
                            true
                        }}
                        val am = getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                        val canExactAlarm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {{
                            am?.canScheduleExactAlarms() ?: true
                        }} else {{
                            true
                        }}
                        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                        val canFullScreen = if (Build.VERSION.SDK_INT >= 34) {{
                            nm?.canUseFullScreenIntent() ?: true
                        }} else {{
                            true
                        }}
                        val storageGranted = if (Build.VERSION.SDK_INT <= 32) {{
                            ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.READ_EXTERNAL_STORAGE
                            ) == PackageManager.PERMISSION_GRANTED
                        }} else {{
                            true
                        }}
                        result.success(
                            mapOf(
                                "notificationsGranted" to notifGranted,
                                "ignoringBatteryOptimizations" to ignoringBattery,
                                "canScheduleExactAlarms" to canExactAlarm,
                                "canUseFullScreenIntent" to canFullScreen,
                                "storageGranted" to storageGranted,
                                "manufacturer" to (Build.MANUFACTURER ?: "")
                            )
                        )
                    }}
                    "requestIgnoreBatteryOptimizations" -> {{
                        try {{
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                                val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                                if (pm == null || !pm.isIgnoringBatteryOptimizations(packageName)) {{
                                    val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {{
                                        data = Uri.parse("package:$packageName")
                                    }}
                                    startActivity(intent)
                                }}
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            try {{
                                val fallback = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                                startActivity(fallback)
                                result.success(true)
                            }} catch (_: Exception) {{
                                result.success(false)
                            }}
                        }}
                    }}
                    "requestExactAlarmPermission" -> {{
                        try {{
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {{
                                val intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {{
                                    data = Uri.parse("package:$packageName")
                                }}
                                startActivity(intent)
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "openAppNotificationSettings" -> {{
                        try {{
                            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {{
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                }}
                            }} else {{
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {{
                                    data = Uri.parse("package:$packageName")
                                }}
                            }}
                            startActivity(intent)
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "requestStoragePermission" -> {{
                        try {{
                            if (Build.VERSION.SDK_INT <= 32) {{
                                val perms = if (Build.VERSION.SDK_INT <= 29) {{
                                    arrayOf(
                                        Manifest.permission.READ_EXTERNAL_STORAGE,
                                        Manifest.permission.WRITE_EXTERNAL_STORAGE
                                    )
                                }} else {{
                                    arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
                                }}
                                ActivityCompat.requestPermissions(this, perms, 4012)
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "requestFullScreenIntentPermission" -> {{
                        try {{
                            if (Build.VERSION.SDK_INT >= 34) {{
                                val intent = Intent("android.settings.MANAGE_APP_USE_FULL_SCREEN_INTENT").apply {{
                                    data = Uri.parse("package:$packageName")
                                }}
                                startActivity(intent)
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "openAppBatterySettings" -> {{
                        val oemIntents = listOf(
                            Intent().setComponent(ComponentName("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity")),
                            Intent().setComponent(ComponentName("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity")),
                            Intent().setComponent(ComponentName("com.oplus.battery", "com.oplus.powermanager.fuelgaue.PowerUsageModelActivity")),
                            Intent().setComponent(ComponentName("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity")),
                            Intent().setComponent(ComponentName("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity")),
                        )
                        var opened = false
                        for (oi in oemIntents) {{
                            try {{
                                if (packageManager.resolveActivity(oi, 0) != null) {{
                                    startActivity(oi)
                                    opened = true
                                    break
                                }}
                            }} catch (_: Exception) {{}}
                        }}
                        if (!opened) {{
                            try {{
                                val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {{
                                    data = Uri.parse("package:$packageName")
                                }}
                                startActivity(intent)
                                opened = true
                            }} catch (_: Exception) {{}}
                        }}
                        result.success(opened)
                    }}
                    "setMaxAlarmVolume" -> {{
                        try {{
                            val pct = (call.argument<Number>("percent")?.toInt() ?: 100).coerceIn(10, 100)
                            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                            if (am != null) {{
                                val maxAlarm = am.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                                val targetAlarm = ((maxAlarm * pct + 50) / 100).coerceIn(1, maxAlarm)
                                am.setStreamVolume(AudioManager.STREAM_ALARM, targetAlarm, 0)
                                val maxMusic = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                                val targetMusic = ((maxMusic * pct + 50) / 100).coerceIn(1, maxMusic)
                                am.setStreamVolume(AudioManager.STREAM_MUSIC, targetMusic, 0)
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "getDefaultAlarmSoundUri" -> {{
                        try {{
                            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                            result.success(uri?.toString() ?: "content://settings/system/alarm_alert")
                        }} catch (_: Exception) {{
                            result.success("content://settings/system/alarm_alert")
                        }}
                    }}
                    "vibrateAlarm" -> {{
                        try {{
                            val pattern = longArrayOf(0L, 500L, 220L, 500L, 220L, 700L)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {{
                                val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                                val vib = vm?.defaultVibrator
                                if (vib != null && vib.hasVibrator()) {{
                                    val effect = VibrationEffect.createWaveform(pattern, -1)
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {{
                                        val attrs = VibrationAttributes.Builder()
                                            .setUsage(VibrationAttributes.USAGE_ALARM)
                                            .build()
                                        vib.vibrate(effect, attrs)
                                    }} else {{
                                        val attrs = AudioAttributes.Builder()
                                            .setUsage(AudioAttributes.USAGE_ALARM)
                                            .build()
                                        @Suppress("DEPRECATION")
                                        vib.vibrate(effect, attrs)
                                    }}
                                }}
                            }} else {{
                                @Suppress("DEPRECATION")
                                val vib = getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                                if (vib != null && vib.hasVibrator()) {{
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                                        val effect = VibrationEffect.createWaveform(pattern, -1)
                                        val attrs = AudioAttributes.Builder()
                                            .setUsage(AudioAttributes.USAGE_ALARM)
                                            .build()
                                        @Suppress("DEPRECATION")
                                        vib.vibrate(effect, attrs)
                                    }} else {{
                                        @Suppress("DEPRECATION")
                                        vib.vibrate(pattern, -1)
                                    }}
                                }}
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "ensureBackgroundWorkerScheduled" -> {{
                        try {{
                            VnEduBgWorker.ensureScheduled(applicationContext)
                            result.success(true)
                        }} catch (_: Throwable) {{
                            result.success(false)
                        }}
                    }}
                    "scheduleNativeLessonAlarm" -> {{
                        try {{
                            val id = (call.argument<Number>("id")?.toInt()) ?: 1000
                            val triggerAtMs = (call.argument<Number>("triggerAtMs")?.toLong()) ?: 0L
                            val title = call.argument<String>("title") ?: "Chuẩn bị vào tiết"
                            val body = call.argument<String>("body") ?: ""
                            val voiceText = call.argument<String>("voiceText") ?: ""
                            val alertMode = call.argument<String>("alertMode") ?: "sound_vibrate"
                            val volumePercent = (call.argument<Number>("volumePercent")?.toInt() ?: 100).coerceIn(10, 100)
                            val showNotification = call.argument<Boolean>("showNotification") ?: true
                            if (triggerAtMs > System.currentTimeMillis()) {{
                                val intent = Intent(applicationContext, VnEduAlarmReceiver::class.java).apply {{
                                    putExtra("id", id)
                                    putExtra("title", title)
                                    putExtra("body", body)
                                    putExtra("voiceText", voiceText)
                                    putExtra("alertMode", alertMode)
                                    putExtra("volumePercent", volumePercent)
                                    putExtra("showNotification", showNotification)
                                }}
                                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                                val pi = PendingIntent.getBroadcast(applicationContext, id, intent, flags)
                                val am = getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                                if (am != null) {{
                                    try {{
                                        val showIntent = packageManager.getLaunchIntentForPackage(packageName) ?: Intent(applicationContext, MainActivity::class.java)
                                        val showPi = PendingIntent.getActivity(applicationContext, 0, showIntent, flags)
                                        am.setAlarmClock(AlarmManager.AlarmClockInfo(triggerAtMs, showPi), pi)
                                    }} catch (_: SecurityException) {{
                                        try {{
                                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                                                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                                            }} else {{
                                                am.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                                            }}
                                        }} catch (_: Exception) {{}}
                                    }}
                                }}
                                val prefs = getSharedPreferences("dnt_native_alarms", Context.MODE_PRIVATE)
                                val ids = (prefs.getStringSet("ids", emptySet()) ?: emptySet()).toMutableSet()
                                ids.add(id.toString())
                                val payload = JSONObject().apply {{
                                    put("id", id)
                                    put("triggerAtMs", triggerAtMs)
                                    put("title", title)
                                    put("body", body)
                                    put("voiceText", voiceText)
                                    put("alertMode", alertMode)
                                    put("volumePercent", volumePercent)
                                    put("showNotification", showNotification)
                                }}.toString()
                                prefs.edit().putStringSet("ids", ids).putString("alarm_$id", payload).apply()
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "cancelNativeLessonAlarms" -> {{
                        try {{
                            val prefs = getSharedPreferences("dnt_native_alarms", Context.MODE_PRIVATE)
                            val ids = prefs.getStringSet("ids", emptySet()) ?: emptySet()
                            val am = getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                            val flags = PendingIntent.FLAG_NO_CREATE or
                                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                            for (idStr in ids) {{
                                val id = idStr.toIntOrNull() ?: continue
                                val intent = Intent(applicationContext, VnEduAlarmReceiver::class.java)
                                val pi = PendingIntent.getBroadcast(applicationContext, id, intent, flags)
                                if (pi != null) {{
                                    am?.cancel(pi)
                                    pi.cancel()
                                }}
                            }}
                            val ed = prefs.edit().remove("ids")
                            for (idStr in ids) {{ ed.remove("alarm_$idStr") }}
                            ed.apply()
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "copyRichClipboard" -> {{
                        try {{
                            val text = call.argument<String>("text") ?: ""
                            val html = call.argument<String>("html") ?: ""
                            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                            if (cm != null) {{
                                val clip = if (html.isNotBlank()) {{
                                    ClipData.newHtmlText("VnEdu Tools - DNT", text, html)
                                }} else {{
                                    ClipData.newPlainText("VnEdu Tools - DNT", text)
                                }}
                                cm.setPrimaryClip(clip)
                                result.success(true)
                            }} else {{
                                result.success(false)
                            }}
                        }} catch (_: Throwable) {{
                            result.success(false)
                        }}
                    }}
                    "authenticateDevice" -> {{
                        try {{
                            val title = call.argument<String>("title") ?: "Xác minh danh tính"
                            val reason = call.argument<String>("reason") ?: "Xác minh khóa màn hình để xem mật khẩu vnEdu"
                            val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                            if (km == null || !km.isDeviceSecure) {{
                                result.success(true)
                            }} else {{
                                @Suppress("DEPRECATION")
                                val intent = km.createConfirmDeviceCredentialIntent(title, reason)
                                if (intent == null) {{
                                    result.success(true)
                                }} else {{
                                    pendingAuthResult?.success(false)
                                    pendingAuthResult = result
                                    @Suppress("DEPRECATION")
                                    startActivityForResult(intent, reqDeviceAuth)
                                }}
                            }}
                        }} catch (_: Throwable) {{
                            pendingAuthResult = null
                            result.success(false)
                        }}
                    }}
                    else -> result.notImplemented()
                }}
            }}
    }}

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {{
        if (requestCode == reqDeviceAuth) {{
            val pending = pendingAuthResult
            pendingAuthResult = null
            pending?.success(resultCode == Activity.RESULT_OK)
            return
        }}
        super.onActivityResult(requestCode, resultCode, data)
    }}
}}
"""
    target.write_text(kt_code, encoding="utf-8")
    print(f"[OK] Patched {target} with background permission MethodChannel")

    alarm_receiver_kt = f"""package {pkg_name}

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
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

class VnEduAlarmReceiver : BroadcastReceiver() {{

    private fun rescheduleSavedAlarms(appCtx: Context) {{
        try {{
            VnEduBgWorker.ensureScheduled(appCtx)
        }} catch (_: Throwable) {{}}
        try {{
            val prefs = appCtx.getSharedPreferences("dnt_native_alarms", Context.MODE_PRIVATE)
            val ids = (prefs.getStringSet("ids", emptySet()) ?: emptySet()).toMutableSet()
            if (ids.isEmpty()) return
            val am = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val now = System.currentTimeMillis()
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val keptIds = mutableSetOf<String>()
            val ed = prefs.edit()
            for (idStr in ids) {{
                val raw = prefs.getString("alarm_$idStr", null) ?: continue
                try {{
                    val obj = JSONObject(raw)
                    val id = obj.optInt("id", idStr.toIntOrNull() ?: continue)
                    val triggerAtMs = obj.optLong("triggerAtMs", 0L)
                    if (triggerAtMs <= now) {{
                        ed.remove("alarm_$idStr")
                        continue
                    }}
                    val intent = Intent(appCtx, VnEduAlarmReceiver::class.java).apply {{
                        putExtra("id", id)
                        putExtra("title", obj.optString("title", "Chuẩn bị vào tiết"))
                        putExtra("body", obj.optString("body", ""))
                        putExtra("voiceText", obj.optString("voiceText", ""))
                        putExtra("alertMode", obj.optString("alertMode", "sound_vibrate"))
                        putExtra("volumePercent", obj.optInt("volumePercent", 100).coerceIn(10, 100))
                        putExtra("showNotification", obj.optBoolean("showNotification", true))
                    }}
                    val pi = PendingIntent.getBroadcast(appCtx, id, intent, flags)
                    try {{
                        val showIntent = appCtx.packageManager.getLaunchIntentForPackage(appCtx.packageName)
                            ?: Intent(appCtx, MainActivity::class.java)
                        val showPi = PendingIntent.getActivity(appCtx, 0, showIntent, flags)
                        am.setAlarmClock(AlarmManager.AlarmClockInfo(triggerAtMs, showPi), pi)
                    }} catch (_: SecurityException) {{
                        try {{
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                            }} else {{
                                am.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                            }}
                        }} catch (_: Throwable) {{}}
                    }}
                    keptIds.add(idStr)
                }} catch (_: Throwable) {{}}
            }}
            ed.putStringSet("ids", keptIds).apply()
        }} catch (_: Throwable) {{}}
    }}

    override fun onReceive(context: Context, intent: Intent) {{
        val appCtx = context.applicationContext
        val action = intent.action
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            action == "android.intent.action.QUICKBOOT_POWERON" ||
            action == "com.htc.intent.action.QUICKBOOT_POWERON" ||
            action == Intent.ACTION_TIME_CHANGED ||
            action == Intent.ACTION_TIMEZONE_CHANGED
        ) {{
            rescheduleSavedAlarms(appCtx)
            return
        }}

        val id = intent.getIntExtra("id", 1000)
        val title = intent.getStringExtra("title") ?: "Chuẩn bị vào tiết"
        val body = intent.getStringExtra("body") ?: ""
        val voiceText = intent.getStringExtra("voiceText") ?: ""
        val alertMode = intent.getStringExtra("alertMode") ?: "sound_vibrate"
        val volumePercent = intent.getIntExtra("volumePercent", 100).coerceIn(10, 100)
        val showNotification = intent.getBooleanExtra("showNotification", true)

        val wantSound = alertMode == "sound_vibrate"
        val wantVoice = alertMode == "tts_vibrate" || alertMode == "tts_only"

        // Wake lock so audio/vibration/TTS finishes cleanly even with screen locked
        val pm = appCtx.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val wakeLock = try {{
            pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "vnedu_dnt:alarm_wake")?.apply {{
                acquire(15_000L)
            }}
        }} catch (_: Throwable) {{ null }}

        // 1. Apply user-selected alarm & media volume percentage when sound or voice is used
        if (wantSound || wantVoice) {{
            try {{
                val am = appCtx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                if (am != null) {{
                    val maxAlarm = am.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                    val targetAlarm = ((maxAlarm * volumePercent + 50) / 100).coerceIn(1, maxAlarm)
                    am.setStreamVolume(AudioManager.STREAM_ALARM, targetAlarm, 0)
                    val maxMusic = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                    val targetMusic = ((maxMusic * volumePercent + 50) / 100).coerceIn(1, maxMusic)
                    am.setStreamVolume(AudioManager.STREAM_MUSIC, targetMusic, 0)
                }}
            }} catch (_: Throwable) {{}}
        }}

        // 2. Native USAGE_ALARM vibration (works on Xiaomi/Redmi HyperOS even in silent mode)
        try {{
            val pattern = longArrayOf(0L, 500L, 220L, 500L, 220L, 700L)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {{
                val vm = appCtx.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                val vib = vm?.defaultVibrator
                if (vib != null && vib.hasVibrator()) {{
                    val effect = VibrationEffect.createWaveform(pattern, -1)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {{
                        val attrs = VibrationAttributes.Builder().setUsage(VibrationAttributes.USAGE_ALARM).build()
                        vib.vibrate(effect, attrs)
                    }} else {{
                        val attrs = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
                        @Suppress("DEPRECATION")
                        vib.vibrate(effect, attrs)
                    }}
                }}
            }} else {{
                @Suppress("DEPRECATION")
                val vib = appCtx.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                if (vib != null && vib.hasVibrator()) {{
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                        val effect = VibrationEffect.createWaveform(pattern, -1)
                        val attrs = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
                        @Suppress("DEPRECATION")
                        vib.vibrate(effect, attrs)
                    }} else {{
                        @Suppress("DEPRECATION")
                        vib.vibrate(pattern, -1)
                    }}
                }}
            }}
        }} catch (_: Throwable) {{}}

        // 3. Show auto-dismissing notification if enabled; if hidden in sound_vibrate mode, play Alarm ringtone directly
        val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        if (!showNotification && wantSound) {{
            try {{
                val alarmUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                    ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                    ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                val ring = RingtoneManager.getRingtone(appCtx, alarmUri)
                if (ring != null) {{
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {{
                        ring.audioAttributes = AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    }}
                    ring.play()
                    Handler(Looper.getMainLooper()).postDelayed({{
                        try {{ if (ring.isPlaying) ring.stop() }} catch (_: Throwable) {{}}
                    }}, 12_000L)
                }}
            }} catch (_: Throwable) {{}}
        }}
        if (showNotification && nm != null) {{
            val channelId = if (wantSound) "dnt_native_lesson_alarm_sound_v1" else "dnt_native_lesson_alarm_silent_v1"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                val ch = NotificationChannel(
                    channelId,
                    if (wantSound) "Báo thức tiết dạy (Chuông báo thức)" else "Nhắc tiết dạy (Rung / Giọng nói)",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {{
                    enableVibration(true)
                    vibrationPattern = longArrayOf(0L, 500L, 220L, 500L, 220L, 700L)
                    if (wantSound) {{
                        val alarmUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                        val audioAttrs = AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                        setSound(alarmUri, audioAttrs)
                    }} else {{
                        setSound(null, null)
                    }}
                }}
                nm.createNotificationChannel(ch)
            }}

            val launchIntent = appCtx.packageManager.getLaunchIntentForPackage(appCtx.packageName)
            val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val contentPi = if (launchIntent != null) PendingIntent.getActivity(appCtx, id, launchIntent, piFlags) else null

            val timeoutMs = if (wantSound) 20_000L else 12_000L
            val builder = NotificationCompat.Builder(appCtx, channelId)
                .setSmallIcon(appCtx.applicationInfo.icon)
                .setContentTitle(title)
                .setContentText(body)
                .setPriority(NotificationCompat.PRIORITY_MAX)
                .setCategory(NotificationCompat.CATEGORY_ALARM)
                .setAutoCancel(true)
                .setTimeoutAfter(timeoutMs)
                .setVibrate(longArrayOf(0L, 500L, 220L, 500L, 220L, 700L))
            if (contentPi != null) {{
                builder.setContentIntent(contentPi)
                if (wantSound) builder.setFullScreenIntent(contentPi, true)
            }}
            if (!wantSound) {{
                builder.setSilent(true)
            }}
            nm.notify(id, builder.build())
        }}

        // 4. Native Android Vietnamese TTS with goAsync() so OS does not kill receiver mid-speech
        if (wantVoice && voiceText.isNotBlank()) {{
            val pendingResult = goAsync()
            val finished = AtomicBoolean(false)
            val ttsHolder = arrayOfNulls<TextToSpeech>(1)
            val finishAll = {{
                if (finished.compareAndSet(false, true)) {{
                    try {{ ttsHolder[0]?.stop(); ttsHolder[0]?.shutdown() }} catch (_: Throwable) {{}}
                    try {{ if (wakeLock?.isHeld == true) wakeLock.release() }} catch (_: Throwable) {{}}
                    try {{ pendingResult.finish() }} catch (_: Throwable) {{}}
                }}
            }}
            val uttId = "dnt_alarm_$id"
            ttsHolder[0] = TextToSpeech(appCtx) {{ status ->
                if (status == TextToSpeech.SUCCESS) {{
                    val tts = ttsHolder[0]
                    try {{
                        tts?.language = Locale("vi", "VN")
                        tts?.setSpeechRate(0.95f)
                        tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {{
                            override fun onStart(utteranceId: String?) {{}}
                            override fun onDone(utteranceId: String?) {{
                                Handler(Looper.getMainLooper()).postDelayed({{ finishAll() }}, 350L)
                            }}
                            @Deprecated("Deprecated in Java")
                            override fun onError(utteranceId: String?) {{
                                Handler(Looper.getMainLooper()).post {{ finishAll() }}
                            }}
                        }})
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {{
                            tts?.setAudioAttributes(
                                AudioAttributes.Builder()
                                    .setUsage(AudioAttributes.USAGE_ALARM)
                                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                                    .build()
                            )
                            val params = Bundle().apply {{
                                putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, 1.0f)
                            }}
                            tts?.speak(voiceText, TextToSpeech.QUEUE_FLUSH, params, uttId)
                        }} else {{
                            finishAll()
                        }}
                    }} catch (_: Throwable) {{
                        finishAll()
                    }}
                }} else {{
                    finishAll()
                }}
            }}
            // Hard safety timeout (9s < 10s BroadcastReceiver ANR limit)
            Handler(Looper.getMainLooper()).postDelayed({{ finishAll() }}, 9_000L)
        }} else {{
            Handler(Looper.getMainLooper()).postDelayed({{
                try {{ if (wakeLock?.isHeld == true) wakeLock.release() }} catch (_: Throwable) {{}}
            }}, 3_000L)
        }}
    }}
}}
"""
    (target.parent / "VnEduAlarmReceiver.kt").write_text(alarm_receiver_kt, encoding="utf-8")
    print(f"[OK] Wrote {target.parent / 'VnEduAlarmReceiver.kt'}")

    bg_worker_kt = f'''package {pkg_name}

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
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

class VnEduBgWorker(appContext: Context, params: WorkerParameters) : Worker(appContext, params) {{

    companion object {{
        private const val WORK_NAME = "vnedu_dnt_bg_autosign"
        private const val EXT_PREFIX = "flutter.dnt_ext_store__"

        fun ensureScheduled(context: Context) {{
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
        }}
    }}

    override fun doWork(): Result {{
        val prefs = applicationContext.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val cfgRaw = prefs.getString("${{EXT_PREFIX}}savedConfig", null) ?: return Result.success()
        val cfg = try {{ JSONObject(cfgRaw) }} catch (_: Exception) {{ return Result.success() }}
        if (!cfg.optBoolean("autoSignOnLoad", false)) {{
            return Result.success()
        }}

        // Check time window
        val cal = Calendar.getInstance()
        val nowMin = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        val afterLesson = cfg.optBoolean("autoSignAfterLesson", false)
        if (afterLesson) {{
            if (nowMin < 7 * 60 || nowMin > 22 * 60) return Result.success()
        }} else {{
            val timeStr = cfg.optString("autoSignAfterTime", "17:00")
            val parts = timeStr.split(":")
            val startMin = if (parts.size == 2) {{
                (parts[0].trim().toIntOrNull() ?: 17) * 60 + (parts[1].trim().toIntOrNull() ?: 0)
            }} else 17 * 60
            if (nowMin < startMin || nowMin > 23 * 60 + 30) return Result.success()
        }}

        // Determine vnEdu origin
        var origin = "https://vnedu.vn"
        try {{
            val loginRaw = prefs.getString("${{EXT_PREFIX}}loginInfo", null)
            if (!loginRaw.isNullOrBlank()) {{
                val loginObj = JSONObject(loginRaw)
                val o = loginObj.optString("origin", "").trim()
                if (o.startsWith("http")) origin = o.trimEnd('/')
            }}
        }} catch (_: Exception) {{}}

        // Read notification preference
        var notifyOnAutoSign = true
        try {{
            val bellRaw = prefs.getString("flutter.dnt_lesson_bell_settings_v1", null)
            if (!bellRaw.isNullOrBlank()) {{
                val bellObj = JSONObject(bellRaw)
                if (bellObj.has("autoSignSdbNotificationEnabled")) {{
                    notifyOnAutoSign = bellObj.optBoolean("autoSignSdbNotificationEnabled", true)
                }}
            }}
        }} catch (_: Exception) {{}}

        val injectJs = try {{
            applicationContext.assets.open("flutter_assets/assets/extension/inject-loader.js")
                .bufferedReader().use {{ it.readText() }}
        }} catch (_: Throwable) {{
            return Result.success()
        }}
        val loginInfoJs = try {{
            applicationContext.assets.open("flutter_assets/assets/extension/scripts/login-info-main.js")
                .bufferedReader().use {{ it.readText() }}
        }} catch (_: Throwable) {{ "" }}
        val excelReaderJs = try {{
            applicationContext.assets.open("flutter_assets/assets/extension/libs/excel-reader.js")
                .bufferedReader().use {{ it.readText() }}
        }} catch (_: Throwable) {{ "" }}

        val latch = CountDownLatch(1)
        val injected = AtomicBoolean(false)
        val mainHandler = Handler(Looper.getMainLooper())
        var webView: WebView? = null

        val shimJs = """
            (function() {{
              if (window.__dntBgShimReady) return;
              window.__dntBgShimReady = true;
              window.chrome = window.chrome || {{}};
              window.chrome.runtime = window.chrome.runtime || {{
                lastError: null,
                id: 'vnedu_dnt_mobile_bg',
                onMessage: {{ addListener: function() {{}} }},
                sendMessage: function(msg, cb) {{
                  try {{
                    if (msg && msg.action === 'NOTIFY_AUTO_SIGN_SDB_DONE') {{
                      window.__dntBgBridge.onAutoSignDone(String(msg.week || ''), String(msg.summary || ''));
                    }}
                  }} catch (_) {{}}
                  if (typeof cb === 'function') setTimeout(function() {{ cb({{ ok: true }}); }}, 10);
                }}
              }};
              window.chrome.storage = {{
                onChanged: {{ addListener: function() {{}} }},
                local: {{
                  get: function(keys, cb) {{
                    var out = {{}};
                    try {{
                      var raw = window.__dntBgBridge.storageGet(JSON.stringify(keys === undefined ? null : keys));
                      out = JSON.parse(raw || '{{}}');
                    }} catch (_) {{}}
                    if (typeof cb === 'function') cb(out);
                    return Promise.resolve(out);
                  }},
                  set: function(items, cb) {{
                    try {{ window.__dntBgBridge.storageSet(JSON.stringify(items || {{}})); }} catch (_) {{}}
                    if (typeof cb === 'function') cb();
                    return Promise.resolve();
                  }},
                  remove: function(keys, cb) {{
                    if (typeof cb === 'function') cb();
                    return Promise.resolve();
                  }}
                }}
              }};
            }})();
        """.trimIndent()

        mainHandler.post {{
            try {{
                val wv = WebView(applicationContext)
                webView = wv
                wv.settings.javaScriptEnabled = true
                wv.settings.domStorageEnabled = true
                wv.settings.cacheMode = WebSettings.LOAD_DEFAULT
                wv.settings.userAgentString =
                    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
                CookieManager.getInstance().setAcceptCookie(true)
                CookieManager.getInstance().setAcceptThirdPartyCookies(wv, true)

                wv.addJavascriptInterface(object {{
                    @JavascriptInterface
                    fun storageGet(keysJson: String): String {{
                        val res = JSONObject()
                        try {{
                            val all = prefs.all
                            if (keysJson == "null" || keysJson.isBlank()) {{
                                for ((k, v) in all) {{
                                    if (k.startsWith(EXT_PREFIX) && v is String) {{
                                        val clean = k.removePrefix(EXT_PREFIX)
                                        res.put(clean, parseJsonVal(v))
                                    }}
                                }}
                            }} else if (keysJson.startsWith("[")) {{
                                val arr = JSONArray(keysJson)
                                for (i in 0 until arr.length()) {{
                                    val key = arr.optString(i)
                                    val raw = prefs.getString("$EXT_PREFIX$key", null)
                                    if (raw != null) res.put(key, parseJsonVal(raw))
                                }}
                            }} else if (keysJson.startsWith("{{")) {{
                                val obj = JSONObject(keysJson)
                                val it = obj.keys()
                                while (it.hasNext()) {{
                                    val key = it.next()
                                    val raw = prefs.getString("$EXT_PREFIX$key", null)
                                    res.put(key, if (raw != null) parseJsonVal(raw) else obj.opt(key))
                                }}
                            }} else {{
                                val key = keysJson.trim('"')
                                val raw = prefs.getString("$EXT_PREFIX$key", null)
                                if (raw != null) res.put(key, parseJsonVal(raw))
                            }}
                        }} catch (_: Exception) {{}}
                        return res.toString()
                    }}

                    @JavascriptInterface
                    fun storageSet(itemsJson: String) {{
                        try {{
                            val obj = JSONObject(itemsJson)
                            val ed = prefs.edit()
                            val it = obj.keys()
                            while (it.hasNext()) {{
                                val key = it.next()
                                val v = obj.opt(key)
                                ed.putString("$EXT_PREFIX$key", if (v is String) JSONObject.quote(v) else (v?.toString() ?: "null"))
                            }}
                            ed.apply()
                        }} catch (_: Exception) {{}}
                    }}

                    @JavascriptInterface
                    fun onAutoSignDone(week: String, summary: String) {{
                        if (notifyOnAutoSign) {{
                            showAutoSignNotification(week, summary)
                        }}
                        latch.countDown()
                    }}
                }}, "__dntBgBridge")

                wv.webViewClient = object : WebViewClient() {{
                    override fun onPageFinished(view: WebView?, url: String?) {{
                        val u = url ?: return
                        if (u.contains("user.vnedu.vn") || u.contains("/sso")) {{
                            // Session expired, needs interactive login when user opens app
                            latch.countDown()
                            return
                        }}
                        if (u.contains("vnedu.vn") && injected.compareAndSet(false, true)) {{
                            view?.evaluateJavascript(shimJs, null)
                            if (excelReaderJs.isNotBlank()) view?.evaluateJavascript(excelReaderJs, null)
                            view?.evaluateJavascript(injectJs, null)
                            if (loginInfoJs.isNotBlank()) {{
                                mainHandler.postDelayed({{
                                    try {{ view?.evaluateJavascript(loginInfoJs, null) }} catch (_: Throwable) {{}}
                                }}, 450L)
                            }}
                        }}
                    }}
                }}
                wv.loadUrl("$origin/v5/")
            }} catch (_: Exception) {{
                latch.countDown()
            }}
        }}

        try {{
            latch.await(60, TimeUnit.SECONDS)
        }} catch (_: InterruptedException) {{}}

        mainHandler.post {{
            try {{
                webView?.stopLoading()
                webView?.destroy()
                webView = null
            }} catch (_: Exception) {{}}
        }}
        return Result.success()
    }}

    private fun parseJsonVal(raw: String): Any {{
        val t = raw.trim()
        return try {{
            when {{
                t.startsWith("{{") -> JSONObject(t)
                t.startsWith("[") -> JSONArray(t)
                t == "true" -> true
                t == "false" -> false
                t.startsWith('"') && t.endsWith('"') -> JSONArray("[$t]").get(0)
                t.toLongOrNull() != null -> t.toLong()
                t.toDoubleOrNull() != null -> t.toDouble()
                else -> raw
            }}
        }} catch (_: Exception) {{ raw }}
    }}

    private fun showAutoSignNotification(week: String, summary: String) {{
        val nm = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val channelId = "dnt_auto_sign_sdb_done"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
            val ch = NotificationChannel(
                channelId,
                "Thông báo sau khi ký SĐB tự động",
                NotificationManager.IMPORTANCE_HIGH
            )
            nm.createNotificationChannel(ch)
        }}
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
            .apply {{ if (pi != null) setContentIntent(pi) }}
            .build()
        nm.notify(7000, notif)
    }}
}}
'''
    (target.parent / "VnEduBgWorker.kt").write_text(bg_worker_kt, encoding="utf-8")
    print(f"[OK] Wrote {target.parent / 'VnEduBgWorker.kt'}")


def configure_ios():
    plist = Path("ios/Runner/Info.plist")
    if plist.exists():
        text = plist.read_text(encoding="utf-8")
        text = re.sub(
            r"(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)",
            r"\1VnEdu Tools DNT\2",
            text,
        )
        extra_keys = """
\t<key>NSAppTransportSecurity</key>
\t<dict>
\t\t<key>NSAllowsArbitraryLoads</key>
\t\t<true/>
\t\t<key>NSAllowsLocalNetworking</key>
\t\t<true/>
\t</dict>
\t<key>NSPhotoLibraryUsageDescription</key>
\t<string>Ứng dụng cần quyền truy cập thư viện để chọn tệp giáo án và tài liệu tải lên vnEdu.</string>
\t<key>NSCameraUsageDescription</key>
\t<string>Ứng dụng cần quyền máy ảnh để chụp tài liệu tải lên vnEdu.</string>
"""
        if "NSAppTransportSecurity" not in text:
            text = text.replace("</dict>\n</plist>", extra_keys + "</dict>\n</plist>")
        plist.write_text(text, encoding="utf-8")
        print("[OK] Patched ios/Runner/Info.plist")

    podfile = Path("ios/Podfile")
    if podfile.exists():
        p = podfile.read_text(encoding="utf-8")
        p = re.sub(r"#\s*platform :ios,\s*'[^']+'", "platform :ios, '14.0'", p)
        p = re.sub(r"platform :ios,\s*'1[0123]\.\d+'", "platform :ios, '14.0'", p)
        podfile.write_text(p, encoding="utf-8")
        print("[OK] Patched ios/Podfile")



def sync_app_version():
    pub = Path("pubspec.yaml")
    if not pub.exists():
        return
    m = re.search(r"^version:\s*([^+\s]+)", pub.read_text(encoding="utf-8"), re.M)
    if not m:
        return
    ver = m.group(1).strip()
    Path("lib/app_version.dart").write_text(f"const String kAppVersion = '{ver}';\n", encoding="utf-8")
    print(f"[OK] Synced lib/app_version.dart -> {ver}")

if __name__ == "__main__":
    sync_app_version()
    patch_pub_cache_proguard()
    configure_android()
    configure_android_main_activity()
    configure_android_signing()
    configure_ios()
