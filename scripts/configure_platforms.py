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
            g += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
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
            g += '\ndependencies {\n    coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:2.1.4"\n}\n'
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
import android.app.AlarmManager
import android.app.NotificationManager
import android.content.pm.PackageManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {{
    private val channelName = "vnedu_tools_dnt/permissions"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)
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
                    else -> result.notImplemented()
                }}
            }}
    }}
}}
"""
    target.write_text(kt_code, encoding="utf-8")
    print(f"[OK] Patched {target} with background permission MethodChannel")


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
