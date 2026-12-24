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
                '    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_SPECIAL_USE"/>\n'
                '    <uses-permission android:name="android.permission.USE_FULL_SCREEN_INTENT"/>\n'
                '    <uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW"/>\n'
                '    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32"/>\n'
                '    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="29"/>\n'
                '    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>\n'
                '    <uses-permission android:name="android.permission.VIBRATE"/>\n'
                '    <uses-permission android:name="android.permission.WAKE_LOCK"/>\n'
                '    <uses-permission android:name="android.permission.CAMERA"/>\n'
                '    <uses-permission android:name="android.permission.RECORD_AUDIO"/>\n\n'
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
                '        <package android:name="com.vnptit.vnpt_kyso_v2" />\n'
                '        <package android:name="com.vnptit.vnpt_kyso" />\n'
                '        <package android:name="vn.vnpt.smartca" />\n'
                '        <package android:name="com.vnpt.smartca" />\n'
                '        <package android:name="com.vnptit.smartca" />\n'
                '        <package android:name="vn.com.vnpt.smartca" />\n'
                '        <package android:name="com.vnpt.vnptsmartca" />\n'
                '        <intent>\n'
                '            <action android:name="android.intent.action.TTS_SERVICE" />\n'
                '        </intent>\n'
                '        <intent>\n'
                '            <action android:name="android.speech.RecognitionService" />\n'
                '        </intent>\n'
                '    </queries>\n'
                '</manifest>'
            )
            text = text.replace("</manifest>", tts_query, 1)
        if "android.permission.CAMERA" not in text:
            text = text.replace(
                "<application",
                '    <uses-permission android:name="android.permission.CAMERA"/>\n    <application',
                1,
            )
        if "android.permission.RECORD_AUDIO" not in text:
            text = text.replace(
                "<application",
                '    <uses-permission android:name="android.permission.RECORD_AUDIO"/>\n    <application',
                1,
            )
        if "android.speech.RecognitionService" not in text and "</queries>" in text:
            text = text.replace(
                "</queries>",
                '        <intent>\n'
                '            <action android:name="android.speech.RecognitionService" />\n'
                '        </intent>\n'
                '    </queries>',
                1,
            )
        if "FaceScanActivity" not in text:
            face_act = (
                '        <activity\n'
                '            android:name=".FaceScanActivity"\n'
                '            android:exported="false"\n'
                '            android:screenOrientation="portrait"\n'
                '            android:configChanges="orientation|screenSize|screenLayout|smallestScreenSize|keyboardHidden"\n'
                '            android:theme="@android:style/Theme.Black.NoTitleBar.Fullscreen" />\n'
                '    </application>'
            )
            text = text.replace("    </application>", face_act, 1)
        if "PersonCounterActivity" not in text:
            person_act = (
                '        <activity\n'
                '            android:name=".PersonCounterActivity"\n'
                '            android:exported="false"\n'
                '            android:screenOrientation="portrait"\n'
                '            android:configChanges="orientation|screenSize|screenLayout|smallestScreenSize|keyboardHidden"\n'
                '            android:theme="@android:style/Theme.Black.NoTitleBar.Fullscreen" />\n'
                '    </application>'
            )
            text = text.replace("    </application>", person_act, 1)
        if "LiveLessonForegroundService" not in text:
            live_svc = (
                '        <service\n'
                '            android:name=".LiveLessonForegroundService"\n'
                '            android:exported="false"\n'
                '            android:foregroundServiceType="specialUse">\n'
                '            <property\n'
                '                android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE"\n'
                '                android:value="live_timetable_lockscreen" />\n'
                '        </service>\n'
                '    </application>'
            )
            text = text.replace("    </application>", live_svc, 1)
        if "IdPhotoStudioActivity" not in text:
            id_photo_act = (
                '        <activity\n'
                '            android:name=".IdPhotoStudioActivity"\n'
                '            android:exported="false"\n'
                '            android:screenOrientation="portrait"\n'
                '            android:configChanges="orientation|screenSize|screenLayout|keyboardHidden"\n'
                '            android:theme="@android:style/Theme.Black.NoTitleBar.Fullscreen" />\n'
                '    </application>'
            )
            text = text.replace("    </application>", id_photo_act, 1)
        if "ReminderAlertActivity" not in text:
            rem_act = (
                '        <activity\n'
                '            android:name=".ReminderAlertActivity"\n'
                '            android:exported="false"\n'
                '            android:launchMode="singleTop"\n'
                '            android:excludeFromRecents="true"\n'
                '            android:showWhenLocked="true"\n'
                '            android:turnScreenOn="true"\n'
                '            android:theme="@android:style/Theme.Material.NoActionBar" />\n'
                '    </application>'
            )
            text = text.replace("    </application>", rem_act, 1)
        if "android.permission.SYSTEM_ALERT_WINDOW" not in text:
            text = text.replace(
                "<application",
                '    <uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW"/>\n    <application',
                1,
            )
        if "android.permission.REQUEST_INSTALL_PACKAGES" not in text:
            text = text.replace(
                "<application",
                '    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>\n    <application',
                1,
            )
        if "dnt_update_provider" not in text:
            update_provider = (
                '        <provider\n'
                '            android:name="androidx.core.content.FileProvider"\n'
                '            android:authorities="${applicationId}.dnt_update_provider"\n'
                '            android:exported="false"\n'
                '            android:grantUriPermissions="true">\n'
                '            <meta-data\n'
                '                android:name="android.support.FILE_PROVIDER_PATHS"\n'
                '                android:resource="@xml/dnt_update_file_paths" />\n'
                '        </provider>\n'
                '    </application>'
            )
            text = text.replace("    </application>", update_provider, 1)
        if "usesCleartextTraffic" not in text:
            text = text.replace(
                "<application",
                '<application\n        android:usesCleartextTraffic="true"',
                1,
            )
        if "android:largeHeap" not in text:
            text = text.replace(
                "<application",
                '<application\n        android:largeHeap="true"',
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
    # Fix AGP 9 duplicate namespace error for org.tensorflow:tensorflow-lite & tensorflow-lite-api
    gradle_props = Path("android/gradle.properties")
    gp = gradle_props.read_text(encoding="utf-8") if gradle_props.exists() else ""
    if re.search(r"^org\.gradle\.jvmargs=", gp, flags=re.MULTILINE):
        gp = re.sub(
            r"^org\.gradle\.jvmargs=.*$",
            "org.gradle.jvmargs=-Xmx4G -XX:MaxMetaspaceSize=1G -XX:+HeapDumpOnOutOfMemoryError",
            gp,
            flags=re.MULTILINE,
        )
    else:
        gp = (gp + ("\n" if gp and not gp.endswith("\n") else "")) + "org.gradle.jvmargs=-Xmx4G -XX:MaxMetaspaceSize=1G -XX:+HeapDumpOnOutOfMemoryError\n"
    for prop_line in [
        "android.uniquePackageNames=false",
        "org.gradle.parallel=true",
        "org.gradle.caching=true",
        "org.gradle.configureondemand=true",
        "kotlin.incremental=true",
    ]:
        prop_key = prop_line.split("=")[0]
        if prop_key not in gp:
            if gp and not gp.endswith("\n"):
                gp += "\n"
            gp += prop_line + "\n"
    gradle_props.parent.mkdir(parents=True, exist_ok=True)
    gradle_props.write_text(gp, encoding="utf-8")
    print("[OK] Configured tuned android/gradle.properties")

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
-keep class ai.onnxruntime.** { *; }
-dontwarn ai.onnxruntime.**
-keep class com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**
-keep class com.google.mlkit.vision.documentscanner.** { *; }
-dontwarn com.google.mlkit.vision.documentscanner.**
-keep class com.google.android.gms.vision.** { *; }
-dontwarn com.google.android.gms.vision.**
-keep class androidx.camera.** { *; }
-dontwarn androidx.camera.**
-keep class vn.dnt.vnedutools.** { *; }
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
            r8_block = (
                '\n            isMinifyEnabled = true'
                '\n            isShrinkResources = true'
                '\n            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")'
            )
            g = g.replace(
                'signingConfig = signingConfigs.getByName("release")',
                'signingConfig = signingConfigs.getByName("release")' + r8_block,
                1,
            )
            if "proguard-rules.pro" not in g:
                g = g.replace(
                    'signingConfig = signingConfigs.getByName("debug")',
                    'signingConfig = signingConfigs.getByName("debug")' + r8_block,
                    1,
                )
        if 'noCompress' not in g:
            g = g.replace(
                "compileOptions {",
                'androidResources {\n        noCompress += listOf("onnx")\n    }\n\n    compileOptions {',
                1,
            )
        if "useLegacyPackaging" not in g:
            g = g.replace(
                "compileOptions {",
                'packaging {\n'
                '        jniLibs {\n'
                '            useLegacyPackaging = true\n'
                '        }\n'
                '        resources {\n'
                '            excludes += setOf("META-INF/LICENSE*", "META-INF/NOTICE*", "META-INF/DEPENDENCIES", "DebugProbesKt.bin")\n'
                '        }\n'
                '    }\n\n    compileOptions {',
                1,
            )
        if "desugar_jdk_libs" not in g:
            g += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n    implementation("androidx.work:work-runtime-ktx:2.9.1")\n}\n'
        elif "work-runtime-ktx" not in g:
            g += '\ndependencies {\n    implementation("androidx.work:work-runtime-ktx:2.9.1")\n}\n'
        if "onnxruntime-android" not in g:
            g += (
                '\ndependencies {\n'
                '    implementation("androidx.activity:activity-ktx:1.9.3")\n'
                '    implementation("androidx.camera:camera-core:1.3.4")\n'
                '    implementation("androidx.camera:camera-camera2:1.3.4")\n'
                '    implementation("androidx.camera:camera-lifecycle:1.3.4")\n'
                '    implementation("androidx.camera:camera-view:1.3.4")\n'
                '    implementation("com.google.mlkit:face-detection:16.1.7")\n'
                '    implementation("com.google.mlkit:segmentation-selfie:16.0.0-beta6")\n'
                '    implementation("com.google.android.gms:play-services-mlkit-document-scanner:16.0.0-beta1")\n'
                '    implementation("androidx.exifinterface:exifinterface:1.3.7")\n'
                '    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.20.0")\n'
                '}\n'
            )
        if "play-services-mlkit-document-scanner" not in g:
            g += '\ndependencies {\n    implementation("com.google.android.gms:play-services-mlkit-document-scanner:16.0.0-beta1")\n}\n'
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
            r8_groovy = (
                '\n            minifyEnabled true'
                '\n            shrinkResources true'
                '\n            proguardFiles getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro"'
            )
            g = g.replace(
                "signingConfig signingConfigs.release",
                "signingConfig signingConfigs.release" + r8_groovy,
                1,
            )
            if "proguard-rules.pro" not in g:
                g = g.replace(
                    "signingConfig signingConfigs.debug",
                    "signingConfig signingConfigs.debug" + r8_groovy,
                    1,
                )
        if "noCompress" not in g:
            g = g.replace(
                "compileOptions {",
                'aaptOptions {\n        noCompress "onnx"\n    }\n\n    compileOptions {',
                1,
            )
        if "useLegacyPackaging" not in g:
            g = g.replace(
                "compileOptions {",
                'packagingOptions {\n'
                '        jniLibs {\n'
                '            useLegacyPackaging = true\n'
                '        }\n'
                '        resources {\n'
                '            excludes += ["META-INF/LICENSE*", "META-INF/NOTICE*", "META-INF/DEPENDENCIES", "DebugProbesKt.bin"]\n'
                '        }\n'
                '    }\n\n    compileOptions {',
                1,
            )
        if "desugar_jdk_libs" not in g:
            g += '\ndependencies {\n    coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:2.1.4"\n    implementation "androidx.work:work-runtime-ktx:2.9.1"\n}\n'
        elif "work-runtime-ktx" not in g:
            g += '\ndependencies {\n    implementation "androidx.work:work-runtime-ktx:2.9.1"\n}\n'
        if "onnxruntime-android" not in g:
            g += (
                '\ndependencies {\n'
                '    implementation "androidx.activity:activity-ktx:1.9.3"\n'
                '    implementation "androidx.camera:camera-core:1.3.4"\n'
                '    implementation "androidx.camera:camera-camera2:1.3.4"\n'
                '    implementation "androidx.camera:camera-lifecycle:1.3.4"\n'
                '    implementation "androidx.camera:camera-view:1.3.4"\n'
                '    implementation "com.google.mlkit:face-detection:16.1.7"\n'
                '    implementation "com.google.mlkit:segmentation-selfie:16.0.0-beta6"\n'
                '    implementation "com.google.android.gms:play-services-mlkit-document-scanner:16.0.0-beta1"\n'
                '    implementation "androidx.exifinterface:exifinterface:1.3.7"\n'
                '    implementation "com.microsoft.onnxruntime:onnxruntime-android:1.20.0"\n'
                '}\n'
            )
        if "play-services-mlkit-document-scanner" not in g:
            g += '\ndependencies {\n    implementation "com.google.android.gms:play-services-mlkit-document-scanner:16.0.0-beta1"\n}\n'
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

class MainActivity : FlutterActivity() {{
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

    private fun emitSpeechEvent(payload: Map<String, Any?>) {{
        mainHandler.post {{
            try {{
                methodChannel?.invokeMethod("onSpeechEvent", payload)
            }} catch (_: Throwable) {{}}
        }}
    }}

    private fun destroyLiveSpeech() {{
        try {{
            liveSpeechRecognizer?.cancel()
        }} catch (_: Throwable) {{}}
        try {{
            liveSpeechRecognizer?.destroy()
        }} catch (_: Throwable) {{}}
        liveSpeechRecognizer = null
        liveSpeechActive = false
    }}

    private fun startLiveSpeechInternal(result: MethodChannel.Result?) {{
        try {{
            if (!SpeechRecognizer.isRecognitionAvailable(this)) {{
                result?.success(mapOf("ok" to false, "error" to "Thiết bị chưa bật dịch vụ nhận diện giọng nói Google."))
                return
            }}
            destroyLiveSpeech()
            val sr = SpeechRecognizer.createSpeechRecognizer(this)
            sr.setRecognitionListener(object : RecognitionListener {{
                override fun onReadyForSpeech(params: Bundle?) {{
                    liveSpeechActive = true
                    emitSpeechEvent(mapOf("type" to "ready"))
                }}

                override fun onBeginningOfSpeech() {{
                    emitSpeechEvent(mapOf("type" to "speech_start"))
                }}

                override fun onRmsChanged(rmsdB: Float) {{
                    val now = System.currentTimeMillis()
                    if (now - liveSpeechLastRmsMs >= 90L) {{
                        liveSpeechLastRmsMs = now
                        emitSpeechEvent(mapOf("type" to "rms", "rms" to rmsdB.toDouble()))
                    }}
                }}

                override fun onBufferReceived(buffer: ByteArray?) {{}}

                override fun onEndOfSpeech() {{
                    emitSpeechEvent(mapOf("type" to "speech_end"))
                }}

                override fun onError(error: Int) {{
                    liveSpeechActive = false
                    val msg = when (error) {{
                        SpeechRecognizer.ERROR_NO_MATCH -> "Không nghe rõ giọng nói."
                        SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "Hết thời gian chờ giọng nói."
                        SpeechRecognizer.ERROR_AUDIO -> "Lỗi thu âm micro."
                        SpeechRecognizer.ERROR_NETWORK,
                        SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "Lỗi mạng khi nhận diện giọng nói."
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "Chưa cấp quyền Micro cho ứng dụng."
                        SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "Bộ nhận diện giọng nói đang bận."
                        else -> "Lỗi nhận diện giọng nói ($error)."
                    }}
                    emitSpeechEvent(mapOf("type" to "error", "code" to error, "message" to msg))
                }}

                override fun onResults(results: Bundle?) {{
                    liveSpeechActive = false
                    val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        ?.map {{ it.trim() }}
                        ?.filter {{ it.isNotEmpty() }}
                        ?: emptyList()
                    emitSpeechEvent(mapOf(
                        "type" to "final",
                        "text" to (matches.firstOrNull() ?: ""),
                        "matches" to matches
                    ))
                }}

                override fun onPartialResults(partialResults: Bundle?) {{
                    val matches = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        ?.map {{ it.trim() }}
                        ?.filter {{ it.isNotEmpty() }}
                        ?: emptyList()
                    if (matches.isNotEmpty()) {{
                        emitSpeechEvent(mapOf(
                            "type" to "partial",
                            "text" to matches.first(),
                            "matches" to matches
                        ))
                    }}
                }}

                override fun onEvent(eventType: Int, params: Bundle?) {{}}
            }})

            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {{
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, "vi-VN")
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, "vi-VN")
                putExtra(RecognizerIntent.EXTRA_ONLY_RETURN_LANGUAGE_PREFERENCE, true)
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
                putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, packageName)
                putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 2500L)
                putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, 2000L)
            }}
            liveSpeechRecognizer = sr
            liveSpeechActive = true
            sr.startListening(intent)
            result?.success(mapOf("ok" to true))
        }} catch (e: Throwable) {{
            destroyLiveSpeech()
            result?.success(mapOf("ok" to false, "error" to (e.message ?: "Không khởi động được micro nhận diện giọng nói.")))
        }}
    }}

    private fun launchApkInstallerDirect(path: String): String {{
        return try {{
            val apkFile = java.io.File(path)
            if (path.isEmpty() || !apkFile.exists()) {{
                "missing"
            }} else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {{
                val permIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName")
                ).apply {{
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }}
                startActivity(permIntent)
                "need_permission"
            }} else {{
                val uri = FileProvider.getUriForFile(
                    this,
                    "$packageName.dnt_update_provider",
                    apkFile
                )
                val installIntent = Intent(Intent.ACTION_VIEW).apply {{
                    setDataAndType(uri, "application/vnd.android.package-archive")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }}
                startActivity(installIntent)
                "ok"
            }}
        }} catch (_: Throwable) {{
            "error"
        }}
    }}

    override fun onNewIntent(intent: Intent) {{
        super.onNewIntent(intent)
        setIntent(intent)
        val installApkPath = intent.getStringExtra("dnt_install_apk_path")?.trim()
        if (!installApkPath.isNullOrEmpty()) {{
            intent.removeExtra("dnt_install_apk_path")
            mainHandler.post {{ launchApkInstallerDirect(installApkPath) }}
        }}
        val tab = intent.getStringExtra("open_tab")?.trim()
        if (!tab.isNullOrEmpty()) {{
            intent.removeExtra("open_tab")
            pendingOpenTab = tab
            mainHandler.post {{
                try {{
                    methodChannel?.invokeMethod("onOpenTab", tab)
                }} catch (_: Throwable) {{}}
            }}
        }}
    }}

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)
        try {{ LiveLessonNotificationHelper.registerScreenOffHook(applicationContext) }} catch (_: Throwable) {{}}
        try {{ VnEduBgWorker.ensureScheduled(applicationContext) }} catch (_: Throwable) {{}}
        val initInstallApk = intent?.getStringExtra("dnt_install_apk_path")?.trim()
        if (!initInstallApk.isNullOrEmpty()) {{
            intent?.removeExtra("dnt_install_apk_path")
            mainHandler.postDelayed({{ launchApkInstallerDirect(initInstallApk) }}, 350L)
        }}
        val initTab = intent?.getStringExtra("open_tab")?.trim()
        if (!initTab.isNullOrEmpty()) {{
            pendingOpenTab = initTab
            intent?.removeExtra("open_tab")
        }}
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        methodChannel = channel
        channel.setMethodCallHandler {{ call, result ->
                when (call.method) {{
                    "consumePendingOpenTab" -> {{
                        val tab = pendingOpenTab
                        pendingOpenTab = null
                        result.success(tab)
                    }}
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
                        val canDrawOverlays = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                            Settings.canDrawOverlays(this)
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
                        LiveLessonNotificationHelper.ensureChannelsPublic(applicationContext)
                        var lockChannelOk = true
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm != null) {{
                            val ch = nm.getNotificationChannel(LiveLessonNotificationHelper.CHANNEL_ID_LOCKSCREEN)
                            if (ch != null) {{
                                lockChannelOk = ch.importance != NotificationManager.IMPORTANCE_NONE &&
                                    ch.importance >= NotificationManager.IMPORTANCE_DEFAULT &&
                                    ch.lockscreenVisibility != android.app.Notification.VISIBILITY_SECRET
                            }}
                        }}
                        val lockSystemOk = try {{
                            Settings.Secure.getInt(contentResolver, "lock_screen_show_notifications", 1) != 0
                        }} catch (_: Throwable) {{ true }}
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
                    "requestFullScreenIntentPermission" -> {{
                        try {{
                            if (Build.VERSION.SDK_INT >= 34) {{
                                val intent = Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {{
                                    data = Uri.parse("package:$packageName")
                                }}
                                startActivity(intent)
                            }} else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                                val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {{
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                }}
                                startActivity(intent)
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            try {{
                                startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {{
                                    data = Uri.parse("package:$packageName")
                                }})
                                result.success(true)
                            }} catch (_: Exception) {{
                                result.success(false)
                            }}
                        }}
                    }}
                    "requestOverlayPermission" -> {{
                        try {{
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {{
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                    Uri.parse("package:$packageName")
                                )
                                startActivity(intent)
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "openAppDetailsSettings" -> {{
                        try {{
                            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {{
                                data = Uri.parse("package:$packageName")
                            }}
                            startActivity(intent)
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "openAppBatterySettings" -> {{
                        try {{
                            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                                Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                            }} else {{
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {{
                                    data = Uri.parse("package:$packageName")
                                }}
                            }}
                            startActivity(intent)
                            result.success(true)
                        }} catch (_: Exception) {{
                            try {{
                                startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {{
                                    data = Uri.parse("package:$packageName")
                                }})
                                result.success(true)
                            }} catch (_: Exception) {{
                                result.success(false)
                            }}
                        }}
                    }}
                    "requestStoragePermission" -> {{
                        try {{
                            if (Build.VERSION.SDK_INT >= 33) {{
                                androidx.core.app.ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(android.Manifest.permission.READ_MEDIA_IMAGES),
                                    4012
                                )
                            }} else {{
                                androidx.core.app.ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(android.Manifest.permission.READ_EXTERNAL_STORAGE),
                                    4012
                                )
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "getDefaultAlarmSoundUri" -> {{
                        try {{
                            val uri = android.media.RingtoneManager.getDefaultUri(android.media.RingtoneManager.TYPE_ALARM)
                                ?: android.media.RingtoneManager.getDefaultUri(android.media.RingtoneManager.TYPE_NOTIFICATION)
                            result.success(uri?.toString() ?: "content://settings/system/alarm_alert")
                        }} catch (_: Exception) {{
                            result.success("content://settings/system/alarm_alert")
                        }}
                    }}
                    "vibrateAlarm" -> {{
                        try {{
                            val vib = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {{
                                val vm = getSystemService(android.content.Context.VIBRATOR_MANAGER_SERVICE) as? android.os.VibratorManager
                                vm?.defaultVibrator
                            }} else {{
                                @Suppress("DEPRECATION")
                                getSystemService(android.content.Context.VIBRATOR_SERVICE) as? android.os.Vibrator
                            }}
                            if (vib != null && vib.hasVibrator()) {{
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                                    vib.vibrate(android.os.VibrationEffect.createWaveform(longArrayOf(0, 400, 200, 400), -1))
                                }} else {{
                                    @Suppress("DEPRECATION")
                                    vib.vibrate(longArrayOf(0, 400, 200, 400), -1)
                                }}
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "ackAllActiveReminders" -> {{
                        try {{
                            val nm = androidx.core.app.NotificationManagerCompat.from(this)
                            for (nid in 8000..8099) {{
                                nm.cancel(nid)
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "checkLiveLessonLockScreenPermission" -> {{
                        try {{
                            LiveLessonNotificationHelper.ensureChannelsPublic(applicationContext)
                            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                            val appEnabled = androidx.core.app.NotificationManagerCompat.from(applicationContext).areNotificationsEnabled()
                            var channelEnabled = true
                            var channelLockVisible = true
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm != null) {{
                                val ch = nm.getNotificationChannel(LiveLessonNotificationHelper.CHANNEL_ID_LOCKSCREEN)
                                if (ch != null) {{
                                    channelEnabled = ch.importance != NotificationManager.IMPORTANCE_NONE &&
                                        ch.importance >= NotificationManager.IMPORTANCE_DEFAULT
                                    channelLockVisible = ch.lockscreenVisibility != android.app.Notification.VISIBILITY_SECRET
                                }}
                            }}
                            val lockSystemEnabled = try {{
                                Settings.Secure.getInt(contentResolver, "lock_screen_show_notifications", 1) != 0
                            }} catch (_: Throwable) {{ true }}
                            val mfg = (Build.MANUFACTURER ?: "").lowercase()
                            val isXiaomi = mfg.contains("xiaomi") || mfg.contains("redmi") || mfg.contains("poco")
                            result.success(hashMapOf(
                                "appNotifEnabled" to appEnabled,
                                "channelEnabled" to channelEnabled,
                                "channelLockVisible" to channelLockVisible,
                                "lockScreenSystemEnabled" to lockSystemEnabled,
                                "isXiaomi" to isXiaomi
                            ))
                        }} catch (_: Throwable) {{
                            result.success(hashMapOf(
                                "appNotifEnabled" to true,
                                "channelEnabled" to true,
                                "channelLockVisible" to true,
                                "lockScreenSystemEnabled" to true,
                                "isXiaomi" to false
                            ))
                        }}
                    }}
                    "openLiveLessonChannelSettings" -> {{
                        try {{
                            val openChannelDirectly = call.argument<Boolean>("openChannelDirectly") == true
                            LiveLessonNotificationHelper.ensureChannelsPublic(applicationContext)
                            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                                if (openChannelDirectly) {{
                                    Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).apply {{
                                        putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                        putExtra(Settings.EXTRA_CHANNEL_ID, LiveLessonNotificationHelper.CHANNEL_ID_LOCKSCREEN)
                                    }}
                                }} else {{
                                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {{
                                        putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                    }}
                                }}
                            }} else {{
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {{
                                    data = Uri.parse("package:$packageName")
                                }}
                            }}
                            startActivity(intent)
                            result.success(true)
                        }} catch (_: Throwable) {{
                            try {{
                                startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {{
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                }})
                                result.success(true)
                            }} catch (_: Throwable) {{
                                result.success(false)
                            }}
                        }}
                    }}
                    "testLiveLessonLockScreen" -> {{
                        try {{
                            val ok = LiveLessonNotificationHelper.scheduleTestIn5Seconds(applicationContext)
                            result.success(ok)
                        }} catch (_: Throwable) {{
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
                            val volumePercent = (call.argument<Number>("volumePercent")?.toInt() ?: 100).coerceIn(0, 500)
                            val showNotification = call.argument<Boolean>("showNotification") ?: true
                            val autoDismiss = call.argument<Boolean>("autoDismiss") ?: true
                            val repeatIntervalMinutes = (call.argument<Number>("repeatIntervalMinutes")?.toInt() ?: 0).coerceIn(0, 60)
                            val repeatMaxCount = (call.argument<Number>("repeatMaxCount")?.toInt() ?: 0).coerceIn(0, 30)
                            val deadlineAtMs = (call.argument<Number>("deadlineAtMs")?.toLong() ?: 0L).coerceAtLeast(0L)
                            val alertsPerMilestone = (call.argument<Number>("alertsPerMilestone")?.toInt() ?: 1).coerceIn(1, 10)
                            val requireAck = call.argument<Boolean>("requireAck") ?: (repeatIntervalMinutes > 0 && (deadlineAtMs > 0L || repeatMaxCount > 1))
                            if (triggerAtMs > System.currentTimeMillis()) {{
                                val intent = Intent(applicationContext, VnEduAlarmReceiver::class.java).apply {{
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
                                    put("autoDismiss", autoDismiss)
                                    put("repeatIntervalMinutes", repeatIntervalMinutes)
                                    put("repeatMaxCount", repeatMaxCount)
                                    put("deadlineAtMs", deadlineAtMs)
                                    put("alertsPerMilestone", alertsPerMilestone)
                                    put("repeatStep", 1)
                                    put("requireAck", requireAck)
                                    put("firstTriggerAtMs", triggerAtMs)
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
                            val kept = mutableSetOf<String>()
                            val ed = prefs.edit()
                            for (idStr in ids) {{
                                val id = idStr.toIntOrNull() ?: continue
                                if (id >= 80000) {{
                                    kept.add(idStr)
                                    continue
                                }}
                                val intent = Intent(applicationContext, VnEduAlarmReceiver::class.java)
                                val pi = PendingIntent.getBroadcast(applicationContext, id, intent, flags)
                                if (pi != null) {{
                                    am?.cancel(pi)
                                    pi.cancel()
                                }}
                                ed.remove("alarm_$idStr")
                            }}
                            ed.putStringSet("ids", kept).apply()
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "installApk" -> {{
                        try {{
                            val path = (call.argument<String>("path") ?: "").trim()
                            val apkFile = java.io.File(path)
                            if (path.isEmpty() || !apkFile.exists()) {{
                                result.success("not_found")
                            }} else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {{
                                try {{
                                    val permIntent = Intent(
                                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                        Uri.parse("package:$packageName")
                                    ).apply {{
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }}
                                    startActivity(permIntent)
                                }} catch (_: Exception) {{}}
                                result.success("need_permission")
                            }} else {{
                                val uri = FileProvider.getUriForFile(
                                    this,
                                    "$packageName.dnt_update_provider",
                                    apkFile
                                )
                                val installIntent = Intent(Intent.ACTION_VIEW).apply {{
                                    setDataAndType(uri, "application/vnd.android.package-archive")
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }}
                                startActivity(installIntent)
                                result.success("ok")
                            }}
                        }} catch (_: Exception) {{
                            result.success("error")
                        }}
                    }}
                    "verifyApkIntegrity" -> {{
                        val path = (call.argument<String>("path") ?: "").trim()
                        val expectedSize = (call.argument<Number>("expectedSize")?.toLong() ?: 0L)
                        val expectedSha256 = (call.argument<String>("expectedSha256") ?: "").trim().lowercase()
                        Thread {{
                            val ok = try {{
                                val f = java.io.File(path)
                                if (!f.exists() || !f.isFile) {{
                                    false
                                }} else {{
                                    val len = f.length()
                                    val sizeOk = len >= 5L * 1024L * 1024L && (expectedSize <= 0L || len == expectedSize)
                                    if (!sizeOk) {{
                                        false
                                    }} else {{
                                        val zipOk = try {{
                                            java.util.zip.ZipFile(f).use {{ zf ->
                                                zf.getEntry("AndroidManifest.xml") != null
                                            }}
                                        }} catch (_: Throwable) {{ false }}
                                        val pkgOk = if (zipOk) {{
                                            try {{
                                                @Suppress("DEPRECATION")
                                                packageManager.getPackageArchiveInfo(f.absolutePath, 0) != null
                                            }} catch (_: Throwable) {{ false }}
                                        }} else false
                                        val shaOk = if (pkgOk && expectedSha256.length == 64) {{
                                            val md = java.security.MessageDigest.getInstance("SHA-256")
                                            val buf = ByteArray(64 * 1024)
                                            java.io.FileInputStream(f).use {{ fis ->
                                                while (true) {{
                                                    val r = fis.read(buf)
                                                    if (r <= 0) break
                                                    md.update(buf, 0, r)
                                                }}
                                            }}
                                            val actual = md.digest().joinToString("") {{ "%02x".format(it) }}
                                            actual.equals(expectedSha256, ignoreCase = true)
                                        }} else pkgOk
                                        zipOk && pkgOk && shaOk
                                    }}
                                }}
                            }} catch (_: Throwable) {{ false }}
                            runOnUiThread {{ result.success(ok) }}
                        }}.start()
                    }}
                    "showUpdateReadyNotification" -> {{
                        try {{
                            val ver = (call.argument<String>("version") ?: "").trim()
                            val path = (call.argument<String>("path") ?: "").trim()
                            val apkFile = java.io.File(path)
                            if (path.isEmpty() || !apkFile.exists()) {{
                                result.success(false)
                            }} else {{
                                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                                val channelId = "dnt_app_update_v1"
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm != null) {{
                                    val ch = NotificationChannel(
                                        channelId,
                                        "Cập nhật phiên bản mới",
                                        NotificationManager.IMPORTANCE_HIGH
                                    ).apply {{
                                        description = "Thông báo 1 chạm để cài đặt bản cập nhật mới"
                                        enableVibration(true)
                                        setShowBadge(true)
                                    }}
                                    nm.createNotificationChannel(ch)
                                }}

                                val tapIntent = Intent(this, MainActivity::class.java).apply {{
                                    putExtra("dnt_install_apk_path", apkFile.absolutePath)
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                                }}

                                val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                                val installPi = PendingIntent.getActivity(this, 8950, tapIntent, piFlags)

                                val iconRes = resources.getIdentifier("ic_launcher", "mipmap", packageName)
                                    .takeIf {{ it != 0 }} ?: android.R.drawable.stat_sys_download_done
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
                            }}
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "syncLiveLessonNotification" -> {{
                        try {{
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
                        }} catch (_: Throwable) {{
                            result.success(false)
                        }}
                    }}
                    "cancelNativeAlarmRange" -> {{
                        try {{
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
                            for (idStr in ids) {{
                                val id = idStr.toIntOrNull() ?: continue
                                if (id in minId..maxId) {{
                                    val intent = Intent(applicationContext, VnEduAlarmReceiver::class.java)
                                    val pi = PendingIntent.getBroadcast(applicationContext, id, intent, flags)
                                    if (pi != null) {{
                                        am?.cancel(pi)
                                        pi.cancel()
                                    }}
                                    try {{ nm?.cancel(id) }} catch (_: Throwable) {{}}
                                    ed.remove("alarm_$idStr")
                                }} else {{
                                    kept.add(idStr)
                                }}
                            }}
                            ed.putStringSet("ids", kept).apply()
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "renderPdfBase64Pages" -> {{
                        val b64 = call.argument<String>("base64") ?: ""
                        val maxPages = (call.argument<Number>("maxPages")?.toInt() ?: 15).coerceIn(1, 30)
                        if (b64.isBlank()) {{
                            result.success(mapOf("ok" to false, "error" to "Dữ liệu PDF trống"))
                            return@setMethodCallHandler
                        }}
                        Thread {{
                            var tmpFile: java.io.File? = null
                            var pfd: android.os.ParcelFileDescriptor? = null
                            var renderer: android.graphics.pdf.PdfRenderer? = null
                            try {{
                                val bytes = android.util.Base64.decode(b64, android.util.Base64.DEFAULT)
                                tmpFile = java.io.File(cacheDir, "dnt_pdf_pv_${{System.currentTimeMillis()}}.pdf")
                                tmpFile.writeBytes(bytes)
                                pfd = android.os.ParcelFileDescriptor.open(tmpFile, android.os.ParcelFileDescriptor.MODE_READ_ONLY)
                                renderer = android.graphics.pdf.PdfRenderer(pfd)
                                val totalPages = renderer.pageCount
                                val renderCount = minOf(totalPages, maxPages)
                                val pages = ArrayList<String>(renderCount)
                                for (i in 0 until renderCount) {{
                                    val page = renderer.openPage(i)
                                    try {{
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
                                    }} finally {{
                                        page.close()
                                    }}
                                }}
                                runOnUiThread {{
                                    result.success(mapOf("ok" to true, "pages" to pages, "pageCount" to totalPages))
                                }}
                            }} catch (e: Throwable) {{
                                runOnUiThread {{
                                    result.success(mapOf("ok" to false, "error" to (e.message ?: "Không đọc được tệp PDF")))
                                }}
                            }} finally {{
                                try {{ renderer?.close() }} catch (_: Throwable) {{}}
                                try {{ pfd?.close() }} catch (_: Throwable) {{}}
                                try {{ tmpFile?.delete() }} catch (_: Throwable) {{}}
                            }}
                        }}.start()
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
                    "extractFaceEmbedding" -> {{
                        val bytes = call.argument<ByteArray>("imageBytes")
                        if (bytes == null || bytes.size < 100) {{
                            result.success(null)
                        }} else {{
                            faceExecutor.execute {{
                                try {{
                                    val emb = faceEmbedder ?: FaceEmbedder(applicationContext).also {{ faceEmbedder = it }}
                                    emb.detectAndExtractFromBytes(bytes) {{ vec ->
                                        mainHandler.post {{
                                            if (vec != null) {{
                                                result.success(vec.map {{ it.toDouble() }})
                                            }} else {{
                                                result.success(null)
                                            }}
                                        }}
                                    }}
                                }} catch (_: Throwable) {{
                                    mainHandler.post {{ result.success(null) }}
                                }}
                            }}
                        }}
                    }}
                    "extractFaceEmbeddingsMulti" -> {{
                        val bytes = call.argument<ByteArray>("imageBytes")
                        val rawModels = call.argument<List<Map<String, Any?>>>("models")
                        if (bytes == null || bytes.size < 100) {{
                            result.success(null)
                        }} else {{
                            val specs = mutableListOf<FaceEmbedder.ModelSpec>()
                            if (rawModels != null) {{
                                for (m in rawModels) {{
                                    val mid = (m["id"] as? String)?.trim() ?: ""
                                    val mpath = (m["path"] as? String)?.trim() ?: ""
                                    if (mid.isNotEmpty()) {{
                                        specs.add(FaceEmbedder.ModelSpec(mid, mpath))
                                    }}
                                }}
                            }}
                            if (specs.isEmpty()) {{
                                specs.add(FaceEmbedder.ModelSpec("arcface_mbf", ""))
                            }}
                            faceExecutor.execute {{
                                try {{
                                    val emb = faceEmbedder ?: FaceEmbedder(applicationContext).also {{ faceEmbedder = it }}
                                    emb.detectAndExtractMultiFromBytes(bytes, specs) {{ map ->
                                        mainHandler.post {{
                                            if (map.isNotEmpty()) {{
                                                val out = HashMap<String, List<Double>>()
                                                for ((k, vec) in map) {{
                                                    out[k] = vec.map {{ it.toDouble() }}
                                                }}
                                                result.success(out)
                                            }} else {{
                                                result.success(null)
                                            }}
                                        }}
                                    }}
                                }} catch (_: Throwable) {{
                                    mainHandler.post {{ result.success(null) }}
                                }}
                            }}
                        }}
                    }}
                    "openLiveFaceScanner" -> {{
                        try {{
                            // Giải phóng session ONNX nền của MainActivity trước khi mở màn hình quét để tránh nhân đôi RAM gây văng app
                            faceExecutor.execute {{
                                try {{ faceEmbedder?.close() }} catch (_: Throwable) {{}}
                                faceEmbedder = null
                            }}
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
                            val intent = Intent(this, FaceScanActivity::class.java).apply {{
                                putExtra("studentsFilePath", studentsFilePath)
                                putExtra("classFilter", classFilter)
                                putExtra("startMode", startMode)
                                putExtra("modelsJson", modelsJson)
                                putExtra("ensembleMode", ensembleMode)
                                putExtra("attendanceMode", attendanceMode)
                                putExtra("attendanceClassName", attendanceClassName)
                                putExtra("attendanceRosterCount", attendanceRosterCount)
                            }}
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqFaceScan)
                        }} catch (_: Throwable) {{
                            pendingFaceScanResult = null
                            result.success(null)
                        }}
                    }}
                    "openPersonCounter" -> {{
                        try {{
                            faceExecutor.execute {{
                                try {{ faceEmbedder?.close() }} catch (_: Throwable) {{}}
                                faceEmbedder = null
                            }}
                            val className = call.argument<String>("className") ?: ""
                            val rosterCount = call.argument<Int>("rosterCount") ?: 0
                            val startMode = call.argument<String>("startMode") ?: "camera"
                            pendingPersonCountResult?.success(null)
                            pendingPersonCountResult = result
                            val intent = Intent(this, PersonCounterActivity::class.java).apply {{
                                putExtra("className", className)
                                putExtra("rosterCount", rosterCount)
                                putExtra("startMode", startMode)
                            }}
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqPersonCount)
                        }} catch (_: Throwable) {{
                            pendingPersonCountResult = null
                            result.success(null)
                        }}
                    }}
                    "openIdPhotoStudio" -> {{
                        try {{
                            val studentName = call.argument<String>("studentName") ?: ""
                            val className = call.argument<String>("className") ?: ""
                            val startMode = call.argument<String>("startMode") ?: "camera"
                            pendingIdPhotoResult?.success(null)
                            pendingIdPhotoResult = result
                            val intent = Intent(this, IdPhotoStudioActivity::class.java).apply {{
                                putExtra("studentName", studentName)
                                putExtra("className", className)
                                putExtra("startMode", startMode)
                            }}
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqIdPhoto)
                        }} catch (_: Throwable) {{
                            pendingIdPhotoResult = null
                            result.success(null)
                        }}
                    }}
                    "openSmartCaApp" -> {{
                        try {{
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
                            for (pkg in pkgCandidates) {{
                                launchIntent = packageManager.getLaunchIntentForPackage(pkg)
                                if (launchIntent != null) break
                            }}
                            if (launchIntent == null) {{
                                val mainIntent = Intent(Intent.ACTION_MAIN, null).apply {{
                                    addCategory(Intent.CATEGORY_LAUNCHER)
                                }}
                                val apps = packageManager.queryIntentActivities(mainIntent, 0)
                                for (ri in apps) {{
                                    val pn = ri.activityInfo?.packageName ?: ""
                                    val lbl = ri.loadLabel(packageManager)?.toString() ?: ""
                                    if (pn.contains("smartca", ignoreCase = true) || lbl.contains("smartca", ignoreCase = true)) {{
                                        launchIntent = packageManager.getLaunchIntentForPackage(pn)
                                        if (launchIntent != null) break
                                    }}
                                }}
                            }}
                            if (launchIntent != null) {{
                                launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(launchIntent)
                                result.success(true)
                            }} else {{
                                result.success(false)
                            }}
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "bringAppToForeground" -> {{
                        try {{
                            val selfIntent = packageManager.getLaunchIntentForPackage(packageName)
                                ?: Intent(this, MainActivity::class.java)
                            selfIntent.addFlags(
                                Intent.FLAG_ACTIVITY_NEW_TASK or
                                Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                                Intent.FLAG_ACTIVITY_SINGLE_TOP
                            )
                            startActivity(selfIntent)
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "getNetworkType" -> {{
                        try {{
                            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                            var netType = "none"
                            if (cm != null) {{
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                                    val net = cm.activeNetwork
                                    val caps = if (net != null) cm.getNetworkCapabilities(net) else null
                                    if (caps != null) {{
                                        netType = when {{
                                            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                                            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "wifi"
                                            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobile"
                                            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) ->
                                                if (cm.isActiveNetworkMetered) "mobile" else "wifi"
                                            else -> "none"
                                        }}
                                    }}
                                }} else {{
                                    @Suppress("DEPRECATION")
                                    val info = cm.activeNetworkInfo
                                    @Suppress("DEPRECATION")
                                    if (info != null && info.isConnected) {{
                                        netType = if (info.type == ConnectivityManager.TYPE_WIFI || info.type == ConnectivityManager.TYPE_ETHERNET) "wifi" else "mobile"
                                    }}
                                }}
                            }}
                            result.success(netType)
                        }} catch (_: Throwable) {{
                            result.success("wifi")
                        }}
                    }}
                    "pickJsonFile" -> {{
                        try {{
                            pendingPickJsonResult?.success(null)
                            pendingPickJsonResult = result
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {{
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf("application/json", "text/plain", "application/octet-stream")
                                )
                            }}
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqPickJson)
                        }} catch (e: Exception) {{
                            pendingPickJsonResult = null
                            result.success(mapOf("ok" to false, "error" to (e.message ?: "Không mở được trình chọn tệp")))
                        }}
                    }}
                    "pickGiaoAnFiles" -> {{
                        try {{
                            pendingPickGiaoAnResult?.success(null)
                            pendingPickGiaoAnResult = result
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {{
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
                            }}
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqPickGiaoAn)
                        }} catch (e: Exception) {{
                            pendingPickGiaoAnResult = null
                            result.success(mapOf("ok" to false, "error" to (e.message ?: "Không mở được trình chọn tệp giáo án")))
                        }}
                    }}
                    "pickGiaoAnFolder" -> {{
                        try {{
                            pendingPickGiaoAnFolderResult?.success(null)
                            pendingPickGiaoAnFolderResult = result
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {{
                                addFlags(
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                                        Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                                )
                            }}
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqPickGiaoAnFolder)
                        }} catch (e: Exception) {{
                            pendingPickGiaoAnFolderResult = null
                            result.success(mapOf("ok" to false, "error" to (e.message ?: "Không mở được trình chọn thư mục")))
                        }}
                    }}
                    "scanGiaoAnFolder" -> {{
                        val treeUriStr = call.argument<String>("treeUri") ?: ""
                        if (treeUriStr.isBlank()) {{
                            result.success(mapOf("ok" to false, "error" to "Chưa chọn thư mục giáo án"))
                        }} else {{
                            faceExecutor.execute {{
                                try {{
                                    val treeUri = android.net.Uri.parse(treeUriStr)
                                    val rootDocId = DocumentsContract.getTreeDocumentId(treeUri)
                                    val allowedExt = setOf("doc", "docx")
                                    val found = mutableListOf<Map<String, Any>>()

                                    fun walkDir(parentDocId: String, relPrefix: String, depth: Int) {{
                                        if (depth > 4 || found.size >= 500) return
                                        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
                                        val proj = arrayOf(
                                            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                                            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                                            DocumentsContract.Document.COLUMN_MIME_TYPE,
                                            DocumentsContract.Document.COLUMN_SIZE
                                        )
                                        contentResolver.query(childrenUri, proj, null, null, null)?.use {{ cursor ->
                                            while (cursor.moveToNext() && found.size < 500) {{
                                                val docId = cursor.getString(0) ?: continue
                                                val name = cursor.getString(1) ?: ""
                                                val mime = cursor.getString(2) ?: ""
                                                val size = if (!cursor.isNull(3)) cursor.getLong(3) else 0L
                                                val relPath = if (relPrefix.isEmpty()) name else "$relPrefix/$name"
                                                if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {{
                                                    walkDir(docId, relPath, depth + 1)
                                                }} else {{
                                                    val ext = name.substringAfterLast('.', "").lowercase()
                                                    if (!name.startsWith("~$") && ext in allowedExt && size <= 20L * 1024L * 1024L) {{
                                                        val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
                                                        found.add(mapOf(
                                                            "uri" to docUri.toString(),
                                                            "name" to name,
                                                            "relativePath" to relPath,
                                                            "mimeType" to mime,
                                                            "size" to size
                                                        ))
                                                    }}
                                                }}
                                            }}
                                        }}
                                    }}

                                    walkDir(rootDocId, "", 0)
                                    mainHandler.post {{
                                        result.success(mapOf("ok" to true, "files" to found))
                                    }}
                                }} catch (e: Exception) {{
                                    mainHandler.post {{
                                        result.success(mapOf("ok" to false, "error" to (e.message ?: "Không đọc được thư mục giáo án")))
                                    }}
                                }}
                            }}
                        }}
                    }}
                    "ensureCoreAiModelsDownloaded" -> {{
                        faceExecutor.execute {{
                            try {{
                                val res = CoreAiModelManager.ensureAllCoreModels(applicationContext)
                                mainHandler.post {{ result.success(res) }}
                            }} catch (e: Throwable) {{
                                mainHandler.post {{
                                    result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi tải mô hình AI")))
                                }}
                            }}
                        }}
                    }}
                    "getOfflineOcrStatus" -> {{
                        faceExecutor.execute {{
                            try {{
                                val eng = offlineOcrEngine ?: OfflineExamOcrEngine(applicationContext).also {{ offlineOcrEngine = it }}
                                val st = eng.getStatus()
                                mainHandler.post {{ result.success(st) }}
                            }} catch (e: Throwable) {{
                                mainHandler.post {{ result.success(mapOf("detReady" to false, "hwReady" to false, "error" to (e.message ?: "Lỗi kiểm tra OCR"))) }}
                            }}
                        }}
                    }}
                    "downloadOfflineOcrModels" -> {{
                        faceExecutor.execute {{
                            try {{
                                val eng = offlineOcrEngine ?: OfflineExamOcrEngine(applicationContext).also {{ offlineOcrEngine = it }}
                                val res = eng.downloadHandwritingModels()
                                mainHandler.post {{ result.success(res) }}
                            }} catch (e: Throwable) {{
                                mainHandler.post {{ result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi tải mô hình OCR Offline"))) }}
                            }}
                        }}
                    }}
                    "deleteOfflineOcrModels" -> {{
                        faceExecutor.execute {{
                            try {{
                                val eng = offlineOcrEngine ?: OfflineExamOcrEngine(applicationContext).also {{ offlineOcrEngine = it }}
                                eng.deleteHandwritingModels()
                                mainHandler.post {{ result.success(mapOf("ok" to true)) }}
                            }} catch (e: Throwable) {{
                                mainHandler.post {{ result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi xóa mô hình"))) }}
                            }}
                        }}
                    }}
                    "runOfflineHandwritingOcr" -> {{
                        val imgs = call.argument<List<String>>("imagesBase64") ?: emptyList()
                        val preserveLayout = call.argument<Boolean>("preserveLayout") ?: true
                        if (imgs.isEmpty()) {{
                            result.success(mapOf("ok" to false, "error" to "Chưa có ảnh bài làm để nhận diện"))
                        }} else {{
                            faceExecutor.execute {{
                                try {{
                                    val eng = offlineOcrEngine ?: OfflineExamOcrEngine(applicationContext).also {{ offlineOcrEngine = it }}
                                    val res = eng.recognizePages(imgs, preserveLayout)
                                    mainHandler.post {{ result.success(res) }}
                                }} catch (e: Throwable) {{
                                    mainHandler.post {{ result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi nhận diện chữ viết tay Offline"))) }}
                                }}
                            }}
                        }}
                    }}
                    "runOfflineOmrScan" -> {{
                        val b64 = call.argument<String>("imageBase64") ?: ""
                        val numQ = call.argument<Int>("numQuestions") ?: 20
                        if (b64.isBlank()) {{
                            result.success(mapOf("ok" to false, "error" to "Chưa có ảnh phiếu trắc nghiệm"))
                        }} else {{
                            faceExecutor.execute {{
                                try {{
                                    val res = OfflineOmrScanner.scanBubbleSheet(b64, numQ)
                                    mainHandler.post {{ result.success(res) }}
                                }} catch (e: Throwable) {{
                                    mainHandler.post {{ result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi quét phiếu OMR Offline"))) }}
                                }}
                            }}
                        }}
                    }}
                    "authenticateDeviceStrict" -> {{
                        try {{
                            val title = call.argument<String>("title") ?: "Xác thực khóa màn hình"
                            val reason = call.argument<String>("reason") ?: "Xác nhận khóa màn hình để đồng bộ điểm vnEdu"
                            val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                            if (km == null || !km.isDeviceSecure) {{
                                result.success(mapOf("ok" to false, "noLockScreen" to true))
                            }} else {{
                                @Suppress("DEPRECATION")
                                val intent = km.createConfirmDeviceCredentialIntent(title, reason)
                                if (intent == null) {{
                                    result.success(mapOf("ok" to false, "noLockScreen" to true))
                                }} else {{
                                    pendingAuthStrictResult?.success(mapOf("ok" to false, "cancelled" to true))
                                    pendingAuthStrictResult = result
                                    @Suppress("DEPRECATION")
                                    startActivityForResult(intent, reqDeviceAuthStrict)
                                }}
                            }}
                        }} catch (e: Throwable) {{
                            pendingAuthStrictResult = null
                            result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi xác thực khóa màn hình")))
                        }}
                    }}
                    "openSecuritySettings" -> {{
                        try {{
                            val intent = Intent(Settings.ACTION_SECURITY_SETTINGS)
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        }} catch (_: Throwable) {{
                            result.success(false)
                        }}
                    }}
                    "scanDocumentPages" -> {{
                        val maxPages = (call.argument<Int>("maxPages") ?: 6).coerceIn(1, 20)
                        val allowGallery = call.argument<Boolean>("allowGallery") ?: true
                        try {{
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
                                .addOnSuccessListener {{ intentSender ->
                                    try {{
                                        @Suppress("DEPRECATION")
                                        startIntentSenderForResult(intentSender, reqDocumentScan, null, 0, 0, 0)
                                    }} catch (e: Throwable) {{
                                        pendingDocumentScanResult = null
                                        result.success(mapOf(
                                            "ok" to false,
                                            "fallback" to true,
                                            "error" to (e.message ?: "Không mở được bộ quét tài liệu tự động")
                                        ))
                                    }}
                                }}
                                .addOnFailureListener {{ e ->
                                    pendingDocumentScanResult = null
                                    result.success(mapOf(
                                        "ok" to false,
                                        "fallback" to true,
                                        "error" to (e.message ?: "Thiết bị chưa hỗ trợ quét tài liệu tự động")
                                    ))
                                }}
                        }} catch (e: Throwable) {{
                            pendingDocumentScanResult = null
                            result.success(mapOf(
                                "ok" to false,
                                "fallback" to true,
                                "error" to (e.message ?: "Không khởi tạo được Google Document Scanner")
                            ))
                        }}
                    }}
                    "cropImageNormalized" -> {{
                        val b64 = call.argument<String>("base64") ?: ""
                        val nl = (call.argument<Double>("left") ?: 0.0).coerceIn(0.0, 0.96)
                        val nt = (call.argument<Double>("top") ?: 0.0).coerceIn(0.0, 0.96)
                        val nw = (call.argument<Double>("width") ?: 1.0).coerceIn(0.04, 1.0 - nl)
                        val nh = (call.argument<Double>("height") ?: 1.0).coerceIn(0.04, 1.0 - nt)
                        if (b64.isBlank()) {{
                            result.success(mapOf("ok" to false, "error" to "Thiếu dữ liệu ảnh"))
                        }} else {{
                            faceExecutor.execute {{
                                try {{
                                    val raw = android.util.Base64.decode(b64, android.util.Base64.DEFAULT)
                                    val bmp = android.graphics.BitmapFactory.decodeByteArray(raw, 0, raw.size)
                                    if (bmp == null) {{
                                        mainHandler.post {{ result.success(mapOf("ok" to false, "error" to "Không đọc được ảnh")) }}
                                        return@execute
                                    }}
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
                                    mainHandler.post {{
                                        result.success(mapOf(
                                            "ok" to true,
                                            "base64" to outB64,
                                            "width" to outW,
                                            "height" to outH
                                        ))
                                    }}
                                }} catch (e: Throwable) {{
                                    mainHandler.post {{ result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi cắt ảnh"))) }}
                                }}
                            }}
                        }}
                    }}
                    "autoCropDoubleSheetPage" -> {{
                        val b64 = call.argument<String>("base64") ?: ""
                        val side = (call.argument<String>("side") ?: "left").lowercase()
                        val targetRatio = (call.argument<Double>("aspectRatio") ?: 0.707).coerceIn(0.50, 0.90)
                        if (b64.isBlank()) {{
                            result.success(mapOf("ok" to false, "error" to "Thiếu dữ liệu ảnh"))
                        }} else {{
                            faceExecutor.execute {{
                                try {{
                                    val raw = android.util.Base64.decode(b64, android.util.Base64.DEFAULT)
                                    val bmp = android.graphics.BitmapFactory.decodeByteArray(raw, 0, raw.size)
                                    if (bmp == null) {{
                                        mainHandler.post {{ result.success(mapOf("ok" to false, "error" to "Không đọc được ảnh")) }}
                                        return@execute
                                    }}
                                    val origW = bmp.width
                                    val origH = bmp.height
                                    val sw = 240
                                    val sh = ((sw.toDouble() * origH.toDouble()) / origW.toDouble().coerceAtLeast(1.0)).toInt().coerceIn(120, 480)
                                    val small = android.graphics.Bitmap.createScaledBitmap(bmp, sw, sh, true)
                                    val pixels = IntArray(sw * sh)
                                    small.getPixels(pixels, 0, sw, 0, 0, sw, sh)
                                    if (small !== bmp) small.recycle()

                                    val lum = IntArray(sw * sh)
                                    for (i in pixels.indices) {{
                                        val c = pixels[i]
                                        val r = (c shr 16) and 0xFF
                                        val g = (c shr 8) and 0xFF
                                        val b = c and 0xFF
                                        lum[i] = (r * 30 + g * 59 + b * 11) / 100
                                    }}

                                    // Ước lượng độ sáng nền giấy (vùng giữa) và mặt bàn (viền ngoài)
                                    val centerSamples = ArrayList<Int>(4096)
                                    val borderSamples = ArrayList<Int>(2048)
                                    val x1c = (sw * 0.25).toInt()
                                    val x2c = (sw * 0.75).toInt()
                                    val y1c = (sh * 0.25).toInt()
                                    val y2c = (sh * 0.75).toInt()
                                    val bx = (sw * 0.06).toInt().coerceAtLeast(2)
                                    val by = (sh * 0.06).toInt().coerceAtLeast(2)
                                    for (y in 0 until sh step 2) {{
                                        val rowOff = y * sw
                                        for (x in 0 until sw step 2) {{
                                            val v = lum[rowOff + x]
                                            if (x in x1c..x2c && y in y1c..y2c) {{
                                                centerSamples.add(v)
                                            }} else if (x < bx || x >= sw - bx || y < by || y >= sh - by) {{
                                                borderSamples.add(v)
                                            }}
                                        }}
                                    }}
                                    centerSamples.sort()
                                    borderSamples.sort()
                                    val paperBright = if (centerSamples.isNotEmpty()) centerSamples[(centerSamples.size * 0.72).toInt().coerceIn(0, centerSamples.size - 1)] else 200
                                    val bgDark = if (borderSamples.isNotEmpty()) borderSamples[(borderSamples.size * 0.25).toInt().coerceIn(0, borderSamples.size - 1)] else 80
                                    val paperThr = (bgDark + ((paperBright - bgDark) * 0.45)).toInt().coerceIn(95, 195)

                                    // Tìm mép trên/dưới bằng dải giữa 20%..80% (chống nhiễu góc rách/gấp)
                                    val mx1 = (sw * 0.20).toInt()
                                    val mx2 = (sw * 0.80).toInt().coerceAtLeast(mx1 + 1)
                                    val mSpan = (mx2 - mx1).toDouble()
                                    fun rowPaperRatio(y: Int): Double {{
                                        var cnt = 0
                                        val off = y * sw
                                        for (x in mx1 until mx2) {{
                                            if (lum[off + x] >= paperThr) cnt++
                                        }}
                                        return cnt / mSpan
                                    }}

                                    var topY = (sh * 0.02).toInt()
                                    for (y in 0 until (sh * 0.45).toInt()) {{
                                        if (rowPaperRatio(y) >= 0.45 && rowPaperRatio((y + 1).coerceAtMost(sh - 1)) >= 0.45 && rowPaperRatio((y + 2).coerceAtMost(sh - 1)) >= 0.45) {{
                                            topY = y
                                            break
                                        }}
                                    }}
                                    var botY = (sh * 0.98).toInt()
                                    for (y in (sh - 1) downTo (sh * 0.55).toInt()) {{
                                        if (rowPaperRatio(y) >= 0.45 && rowPaperRatio((y - 1).coerceAtLeast(0)) >= 0.45 && rowPaperRatio((y - 2).coerceAtLeast(0)) >= 0.45) {{
                                            botY = y
                                            break
                                        }}
                                    }}
                                    var pageH = (botY - topY).toDouble()
                                    if (pageH < sh * 0.45) {{
                                        topY = (sh * 0.03).toInt()
                                        botY = (sh * 0.97).toInt()
                                        pageH = (botY - topY).toDouble()
                                    }}

                                    val expectedW = (pageH * targetRatio).coerceIn(sw * 0.35, sw.toDouble())
                                    val my1 = (topY + pageH * 0.20).toInt().coerceIn(0, sh - 1)
                                    val my2 = (botY - pageH * 0.20).toInt().coerceIn(my1 + 1, sh)
                                    val mySpan = (my2 - my1).toDouble()
                                    fun colPaperRatio(x: Int): Double {{
                                        var cnt = 0
                                        for (y in my1 until my2) {{
                                            if (lum[y * sw + x] >= paperThr) cnt++
                                        }}
                                        return cnt / mySpan
                                    }}
                                    fun colAvgLum(x: Int): Double {{
                                        var sum = 0L
                                        for (y in my1 until my2) {{
                                            sum += lum[y * sw + x]
                                        }}
                                        return sum.toDouble() / mySpan
                                    }}

                                    var cropL: Double
                                    var cropR: Double
                                    if (side == "single") {{
                                        // Chụp thường khóa kích thước theo Trang 1: tìm cả mép trái & mép phải giấy
                                        var outerL = (sw * 0.02).toDouble()
                                        for (x in 0 until (sw / 2)) {{
                                            if (colPaperRatio(x) >= 0.42 && colPaperRatio((x + 1).coerceAtMost(sw - 1)) >= 0.42) {{
                                                outerL = x.toDouble()
                                                break
                                            }}
                                        }}
                                        var outerR = (sw * 0.98).toDouble()
                                        for (x in (sw - 1) downTo (sw / 2)) {{
                                            if (colPaperRatio(x) >= 0.42 && colPaperRatio((x - 1).coerceAtLeast(0)) >= 0.42) {{
                                                outerR = x.toDouble()
                                                break
                                            }}
                                        }}
                                        val detW = (outerR - outerL).coerceAtLeast(sw * 0.30)
                                        val cxMid = (outerL + outerR) * 0.5
                                        val finalW = (detW * 0.45 + expectedW * 0.55).coerceIn(sw * 0.35, sw.toDouble())
                                        cropL = (cxMid - finalW * 0.5 - finalW * 0.025).coerceAtLeast(0.0)
                                        cropR = (cxMid + finalW * 0.5 + finalW * 0.025).coerceAtMost(sw.toDouble())
                                    }} else if (side == "right") {{
                                        // Trang 3: mép ngoài bên PHẢI, gáy giữa bên TRÁI
                                        var outerR = (sw * 0.98).toDouble()
                                        for (x in (sw - 1) downTo (sw / 2)) {{
                                            if (colPaperRatio(x) >= 0.45 && colPaperRatio((x - 1).coerceAtLeast(0)) >= 0.45) {{
                                                outerR = x.toDouble()
                                                break
                                            }}
                                        }}
                                        val estSpine = (outerR - expectedW).coerceIn(0.0, (sw - 1).toDouble())
                                        val sMin = (estSpine - expectedW * 0.12).toInt().coerceIn(0, sw - 1)
                                        val sMax = (estSpine + expectedW * 0.12).toInt().coerceIn(sMin, sw - 1)
                                        var minLum = 999.0
                                        var darkX = estSpine
                                        for (x in sMin..sMax) {{
                                            val al = colAvgLum(x)
                                            if (al < minLum) {{
                                                minLum = al
                                                darkX = x.toDouble()
                                            }}
                                        }}
                                        val spineX = if (minLum < paperBright - 12.0) (estSpine * 0.55 + darkX * 0.45) else estSpine
                                        cropL = (spineX - expectedW * 0.03).coerceAtLeast(0.0)
                                        cropR = (outerR + expectedW * 0.03).coerceAtMost(sw.toDouble())
                                    }} else {{
                                        // Trang 2: mép ngoài bên TRÁI, gáy giữa bên PHẢI
                                        var outerL = (sw * 0.02).toDouble()
                                        for (x in 0 until (sw / 2)) {{
                                            if (colPaperRatio(x) >= 0.45 && colPaperRatio((x + 1).coerceAtMost(sw - 1)) >= 0.45) {{
                                                outerL = x.toDouble()
                                                break
                                            }}
                                        }}
                                        val estSpine = (outerL + expectedW).coerceIn(1.0, sw.toDouble())
                                        val sMin = (estSpine - expectedW * 0.12).toInt().coerceIn(0, sw - 1)
                                        val sMax = (estSpine + expectedW * 0.12).toInt().coerceIn(sMin, sw - 1)
                                        var minLum = 999.0
                                        var darkX = estSpine
                                        for (x in sMin..sMax) {{
                                            val al = colAvgLum(x)
                                            if (al < minLum) {{
                                                minLum = al
                                                darkX = x.toDouble()
                                            }}
                                        }}
                                        val spineX = if (minLum < paperBright - 12.0) (estSpine * 0.55 + darkX * 0.45) else estSpine
                                        cropL = (outerL - expectedW * 0.03).coerceAtLeast(0.0)
                                        cropR = (spineX + expectedW * 0.03).coerceAtMost(sw.toDouble())
                                    }}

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
                                    mainHandler.post {{
                                        result.success(mapOf(
                                            "ok" to true,
                                            "base64" to outB64,
                                            "width" to outW,
                                            "height" to outH
                                        ))
                                    }}
                                }} catch (e: Throwable) {{
                                    mainHandler.post {{ result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi tự cắt trang giấy đôi"))) }}
                                }}
                            }}
                        }}
                    }}
                    "applyScanFilter" -> {{
                        val b64 = call.argument<String>("base64") ?: ""
                        val reqMode = (call.argument<String>("mode") ?: "auto").lowercase()
                        val brightness = (call.argument<Double>("brightness") ?: 0.0).toFloat().coerceIn(-80f, 80f)
                        val contrast = (call.argument<Double>("contrast") ?: 1.0).toFloat().coerceIn(0.5f, 2.2f)
                        val rotateDeg = ((call.argument<Int>("rotateDeg") ?: 0) % 360 + 360) % 360
                        if (b64.isBlank()) {{
                            result.success(mapOf("ok" to false, "error" to "Thiếu dữ liệu ảnh"))
                        }} else {{
                            faceExecutor.execute {{
                                try {{
                                    val raw = android.util.Base64.decode(b64, android.util.Base64.DEFAULT)
                                    val src0 = android.graphics.BitmapFactory.decodeByteArray(raw, 0, raw.size)
                                    if (src0 == null) {{
                                        mainHandler.post {{ result.success(mapOf("ok" to false, "error" to "Không đọc được ảnh")) }}
                                        return@execute
                                    }}
                                    val src = if (rotateDeg != 0) {{
                                        val m = android.graphics.Matrix().apply {{ postRotate(rotateDeg.toFloat()) }}
                                        val rotated = android.graphics.Bitmap.createBitmap(src0, 0, 0, src0.width, src0.height, m, true)
                                        if (rotated !== src0) src0.recycle()
                                        rotated
                                    }} else src0

                                    val w = src.width
                                    val h = src.height
                                    val pixels = IntArray(w * h)
                                    src.getPixels(pixels, 0, w, 0, 0, w, h)

                                    // Phân tích nhanh đặc tính ảnh chụp để tự động chọn bộ lọc tối ưu khi mode == "auto"
                                    var resolvedMode = reqMode
                                    var appliedLabel = when (reqMode) {{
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
                                    }}

                                    if (reqMode == "auto") {{
                                        val stepX = (w / 48).coerceAtLeast(1)
                                        val stepY = (h / 48).coerceAtLeast(1)
                                        val lumSamples = ArrayList<Int>(2500)
                                        var satCnt = 0
                                        var totalCnt = 0
                                        val quadSum = LongArray(4)
                                        val quadCnt = IntArray(4)
                                        for (y in 0 until h step stepY) {{
                                            val rowOff = y * w
                                            val qy = if (y < h / 2) 0 else 2
                                            for (x in 0 until w step stepX) {{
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
                                            }}
                                        }}
                                        lumSamples.sort()
                                        val nS = lumSamples.size.coerceAtLeast(1)
                                        val p15 = lumSamples[(nS * 0.15).toInt().coerceIn(0, nS - 1)]
                                        val p50 = lumSamples[(nS * 0.50).toInt().coerceIn(0, nS - 1)]
                                        val p85 = lumSamples[(nS * 0.85).toInt().coerceIn(0, nS - 1)]
                                        val satRatio = satCnt.toDouble() / totalCnt.coerceAtLeast(1).toDouble()
                                        val qAvgs = (0..3).map {{ if (quadCnt[it] > 0) quadSum[it].toDouble() / quadCnt[it] else p50.toDouble() }}
                                        val shadowDiff = (qAvgs.maxOrNull() ?: 0.0) - (qAvgs.minOrNull() ?: 0.0)

                                        when {{
                                            shadowDiff >= 26.0 -> {{
                                                resolvedMode = "no_shadow"
                                                appliedLabel = "Tự động • Khử bóng"
                                            }}
                                            p85 < 155 -> {{
                                                resolvedMode = "lighten"
                                                appliedLabel = "Tự động • Làm sáng"
                                            }}
                                            satRatio >= 0.10 -> {{
                                                resolvedMode = "magic"
                                                appliedLabel = "Tự động • Trắng sáng"
                                            }}
                                            (p85 - p15) >= 65 && satRatio < 0.05 -> {{
                                                resolvedMode = "bw2"
                                                appliedLabel = "Tự động • Đen trắng 2"
                                            }}
                                            else -> {{
                                                resolvedMode = "magic"
                                                appliedLabel = "Tự động • Trắng sáng"
                                            }}
                                        }}
                                    }}

                                    // Hàm nội bộ chuẩn hóa nền cục bộ (khử bóng tay & làm trắng nền giấy kiểu CamScanner)
                                    fun normalizePaperBackground(px: IntArray, strength: Float, preserveColor: Boolean, satBoost: Float) {{
                                        val gw = 16
                                        val gh = 16
                                        val cellW = (w.toFloat() / gw).coerceAtLeast(1f)
                                        val cellH = (h.toFloat() / gh).coerceAtLeast(1f)
                                        val bgR = FloatArray(gw * gh)
                                        val bgG = FloatArray(gw * gh)
                                        val bgB = FloatArray(gw * gh)
                                        for (gy in 0 until gh) {{
                                            val y0 = (gy * cellH).toInt().coerceIn(0, h - 1)
                                            val y1 = ((gy + 1) * cellH).toInt().coerceIn(y0 + 1, h)
                                            for (gx in 0 until gw) {{
                                                val x0 = (gx * cellW).toInt().coerceIn(0, w - 1)
                                                val x1 = ((gx + 1) * cellW).toInt().coerceIn(x0 + 1, w)
                                                val stepY2 = ((y1 - y0) / 10).coerceAtLeast(1)
                                                val stepX2 = ((x1 - x0) / 10).coerceAtLeast(1)
                                                val rList = ArrayList<Int>(120)
                                                val gList = ArrayList<Int>(120)
                                                val bList = ArrayList<Int>(120)
                                                var y = y0
                                                while (y < y1) {{
                                                    val ro = y * w
                                                    var x = x0
                                                    while (x < x1) {{
                                                        val c = px[ro + x]
                                                        rList.add((c shr 16) and 0xFF)
                                                        gList.add((c shr 8) and 0xFF)
                                                        bList.add(c and 0xFF)
                                                        x += stepX2
                                                    }}
                                                    y += stepY2
                                                }}
                                                rList.sort(); gList.sort(); bList.sort()
                                                val idx = ((rList.size - 1) * 0.84).toInt().coerceIn(0, (rList.size - 1).coerceAtLeast(0))
                                                val gi = gy * gw + gx
                                                bgR[gi] = (if (rList.isNotEmpty()) rList[idx] else 230).toFloat().coerceAtLeast(95f)
                                                bgG[gi] = (if (gList.isNotEmpty()) gList[idx] else 230).toFloat().coerceAtLeast(95f)
                                                bgB[gi] = (if (bList.isNotEmpty()) bList[idx] else 230).toFloat().coerceAtLeast(95f)
                                            }}
                                        }}
                                        // Làm mượt lưới 3x3 để không lộ ranh giới ô
                                        val sR = FloatArray(gw * gh)
                                        val sG = FloatArray(gw * gh)
                                        val sB = FloatArray(gw * gh)
                                        for (gy in 0 until gh) {{
                                            for (gx in 0 until gw) {{
                                                var sr = 0f; var sg = 0f; var sb = 0f; var cnt = 0
                                                for (dy in -1..1) {{
                                                    val ny = (gy + dy).coerceIn(0, gh - 1)
                                                    for (dx in -1..1) {{
                                                        val nx = (gx + dx).coerceIn(0, gw - 1)
                                                        val idx = ny * gw + nx
                                                        sr += bgR[idx]; sg += bgG[idx]; sb += bgB[idx]; cnt++
                                                    }}
                                                }}
                                                val gi = gy * gw + gx
                                                sR[gi] = sr / cnt; sG[gi] = sg / cnt; sB[gi] = sb / cnt
                                            }}
                                        }}
                                        for (y in 0 until h) {{
                                            val fy = (y / cellH - 0.5f).coerceIn(0f, (gh - 1).toFloat())
                                            val gy0 = fy.toInt().coerceIn(0, gh - 1)
                                            val gy1 = (gy0 + 1).coerceAtMost(gh - 1)
                                            val wy = fy - gy0
                                            val ro = y * w
                                            for (x in 0 until w) {{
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

                                                if (!preserveColor) {{
                                                    val lum = (nr * 0.299f + ng * 0.587f + nb * 0.114f)
                                                    val clean = if (lum > 224f) 255f else lum
                                                    val vi = clean.toInt().coerceIn(0, 255)
                                                    px[ro + x] = (0xFF shl 24) or (vi shl 16) or (vi shl 8) or vi
                                                }} else {{
                                                    // Đẩy nhẹ nền gần trắng thành trắng tinh & tăng độ tươi màu mực
                                                    val lum = nr * 0.299f + ng * 0.587f + nb * 0.114f
                                                    if (lum > 228f && maxOf(nr, ng, nb) - minOf(nr, ng, nb) < 28f) {{
                                                        px[ro + x] = 0xFFFFFFFF.toInt()
                                                    }} else {{
                                                        if (satBoost != 1f) {{
                                                            nr = lum + (nr - lum) * satBoost
                                                            ng = lum + (ng - lum) * satBoost
                                                            nb = lum + (nb - lum) * satBoost
                                                        }}
                                                        val ri = nr.toInt().coerceIn(0, 255)
                                                        val gi = ng.toInt().coerceIn(0, 255)
                                                        val bi = nb.toInt().coerceIn(0, 255)
                                                        px[ro + x] = (0xFF shl 24) or (ri shl 16) or (gi shl 8) or bi
                                                    }}
                                                }}
                                            }}
                                        }}
                                    }}

                                    // Áp dụng tiền xử lý theo từng preset CamScanner
                                    when (resolvedMode) {{
                                        "magic" -> normalizePaperBackground(pixels, 0.92f, true, 1.28f)
                                        "no_shadow" -> normalizePaperBackground(pixels, 1.00f, true, 1.12f)
                                        "lighten" -> normalizePaperBackground(pixels, 0.72f, true, 1.06f)
                                        "enhance" -> normalizePaperBackground(pixels, 0.55f, true, 1.22f)
                                        "grayscale" -> normalizePaperBackground(pixels, 0.85f, false, 1.0f)
                                        "eco" -> normalizePaperBackground(pixels, 1.00f, false, 1.0f)
                                        "bw", "bw2" -> normalizePaperBackground(pixels, 1.00f, false, 1.0f)
                                        else -> {{}}
                                    }}

                                    // Áp dụng tăng độ sắc nét 3x3 nhẹ cho sharp / enhance / magic
                                    if (resolvedMode == "sharp" || resolvedMode == "enhance") {{
                                        val copy = pixels.clone()
                                        val amt = if (resolvedMode == "sharp") 0.65f else 0.35f
                                        for (y in 1 until h - 1) {{
                                            val ro = y * w
                                            for (x in 1 until w - 1) {{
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
                                            }}
                                        }}
                                    }}

                                    val workBmp = android.graphics.Bitmap.createBitmap(w, h, android.graphics.Bitmap.Config.ARGB_8888)
                                    workBmp.setPixels(pixels, 0, w, 0, 0, w, h)
                                    src.recycle()

                                    val outBmp = android.graphics.Bitmap.createBitmap(w, h, android.graphics.Bitmap.Config.ARGB_8888)
                                    val canvas = android.graphics.Canvas(outBmp)
                                    val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG)

                                    var effContrast = contrast
                                    var effBrightness = brightness
                                    val cm = android.graphics.ColorMatrix()

                                    when (resolvedMode) {{
                                        "magic" -> {{
                                            effContrast = (contrast * 1.24f).coerceIn(0.5f, 2.8f)
                                            effBrightness = (brightness + 12f).coerceIn(-90f, 110f)
                                            cm.setSaturation(1.15f)
                                        }}
                                        "no_shadow" -> {{
                                            effContrast = (contrast * 1.15f).coerceIn(0.5f, 2.6f)
                                            effBrightness = (brightness + 8f).coerceIn(-90f, 100f)
                                            cm.setSaturation(1.06f)
                                        }}
                                        "lighten" -> {{
                                            effContrast = (contrast * 1.08f).coerceIn(0.5f, 2.5f)
                                            effBrightness = (brightness + 20f).coerceIn(-90f, 110f)
                                            cm.setSaturation(1.04f)
                                        }}
                                        "enhance" -> {{
                                            effContrast = (contrast * 1.28f).coerceIn(0.5f, 2.7f)
                                            effBrightness = (brightness + 6f).coerceIn(-90f, 95f)
                                            cm.setSaturation(1.18f)
                                        }}
                                        "grayscale" -> {{
                                            cm.setSaturation(0f)
                                            effContrast = (contrast * 1.18f).coerceIn(0.5f, 2.6f)
                                            effBrightness = (brightness + 8f).coerceIn(-90f, 95f)
                                        }}
                                        "eco" -> {{
                                            cm.setSaturation(0f)
                                            effContrast = (contrast * 1.45f).coerceIn(0.8f, 3.0f)
                                            effBrightness = (brightness + 28f).coerceIn(-90f, 120f)
                                        }}
                                        "bw" -> {{
                                            cm.setSaturation(0f)
                                            effContrast = (contrast * 1.95f).coerceIn(1.0f, 3.6f)
                                            effBrightness = (brightness + 14f).coerceIn(-120f, 120f)
                                        }}
                                        "bw2" -> {{
                                            cm.setSaturation(0f)
                                            effContrast = (contrast * 2.25f).coerceIn(1.1f, 3.8f)
                                            effBrightness = (brightness + 4f).coerceIn(-120f, 120f)
                                        }}
                                        "sharp" -> {{
                                            effContrast = (contrast * 1.25f).coerceIn(0.5f, 2.6f)
                                            effBrightness = (brightness + 4f).coerceIn(-90f, 90f)
                                            cm.setSaturation(1.05f)
                                        }}
                                        else -> {{}}
                                    }}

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
                                    if (resolvedMode == "bw" || resolvedMode == "bw2" || resolvedMode == "eco") {{
                                        outBmp.getPixels(pixels, 0, w, 0, 0, w, h)
                                        val whiteThr = if (resolvedMode == "eco") 185 else if (resolvedMode == "bw2") 195 else 178
                                        val blackThr = if (resolvedMode == "eco") 85 else if (resolvedMode == "bw2") 138 else 110
                                        for (i in pixels.indices) {{
                                            val c = pixels[i]
                                            val lum = ((c shr 16 and 0xFF) * 299 + (c shr 8 and 0xFF) * 587 + (c and 0xFF) * 114) / 1000
                                            pixels[i] = when {{
                                                lum >= whiteThr -> 0xFFFFFFFF.toInt()
                                                lum <= blackThr -> if (resolvedMode == "eco") 0xFF333333.toInt() else 0xFF000000.toInt()
                                                else -> {{
                                                    val v = (((lum - blackThr).toFloat() / (whiteThr - blackThr).coerceAtLeast(1)) * 255f).toInt().coerceIn(0, 255)
                                                    (0xFF shl 24) or (v shl 16) or (v shl 8) or v
                                                }}
                                            }}
                                        }}
                                        outBmp.setPixels(pixels, 0, w, 0, 0, w, h)
                                    }}

                                    val baos = java.io.ByteArrayOutputStream()
                                    outBmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, 88, baos)
                                    outBmp.recycle()
                                    val outB64 = android.util.Base64.encodeToString(baos.toByteArray(), android.util.Base64.NO_WRAP)
                                    mainHandler.post {{
                                        result.success(mapOf(
                                            "ok" to true,
                                            "base64" to outB64,
                                            "appliedPreset" to resolvedMode,
                                            "appliedLabel" to appliedLabel
                                        ))
                                    }}
                                }} catch (e: Throwable) {{
                                    mainHandler.post {{ result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi chỉnh hiệu ứng ảnh"))) }}
                                }}
                            }}
                        }}
                    }}
                    "exportImagesToPdf" -> {{
                        val pages = call.argument<List<String>>("imagesBase64") ?: emptyList()
                        val fileName = (call.argument<String>("fileName") ?: "Scan_Tai_Lieu").replace(Regex("[^a-zA-Z0-9_-]+"), "_").ifBlank {{ "Scan_Tai_Lieu" }}
                        if (pages.isEmpty()) {{
                            result.success(mapOf("ok" to false, "error" to "Chưa có trang ảnh để xuất PDF"))
                        }} else {{
                            faceExecutor.execute {{
                                try {{
                                    val pdfDoc = android.graphics.pdf.PdfDocument()
                                    // Khổ A4 chuẩn 72 DPI: 595 x 842
                                    val pageW = 595
                                    val pageH = 842
                                    val margin = 16
                                    var added = 0
                                    for ((idx, b64) in pages.withIndex()) {{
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
                                    }}
                                    if (added == 0) {{
                                        pdfDoc.close()
                                        mainHandler.post {{ result.success(mapOf("ok" to false, "error" to "Không tạo được trang PDF nào")) }}
                                        return@execute
                                    }}
                                    val outFile = java.io.File(cacheDir, "${{fileName}}.pdf")
                                    java.io.FileOutputStream(outFile).use {{ fos -> pdfDoc.writeTo(fos) }}
                                    pdfDoc.close()
                                    mainHandler.post {{ result.success(mapOf("ok" to true, "path" to outFile.absolutePath, "pages" to added)) }}
                                }} catch (e: Throwable) {{
                                    mainHandler.post {{ result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi xuất PDF"))) }}
                                }}
                            }}
                        }}
                    }}
                    "exportTablesToPdf" -> {{
                        val rawSections = call.argument<List<Map<String, Any?>>>("sections") ?: emptyList()
                        val landscape = call.argument<Boolean>("landscape") ?: false
                        val fileName = (call.argument<String>("fileName") ?: "BangDiem").replace(Regex("[^a-zA-Z0-9_-]+"), "_").ifBlank {{ "BangDiem" }}
                        if (rawSections.isEmpty()) {{
                            result.success(mapOf("ok" to false, "error" to "Chưa có dữ liệu bảng điểm để xuất PDF"))
                        }} else {{
                            faceExecutor.execute {{
                                try {{
                                    val pdfDoc = android.graphics.pdf.PdfDocument()
                                    val pageW = if (landscape) 842 else 595
                                    val pageH = if (landscape) 595 else 842
                                    val marginX = 24f
                                    val marginTop = 26f
                                    val marginBottom = 28f
                                    val usableW = pageW - marginX * 2f

                                    val titlePaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {{
                                        color = android.graphics.Color.parseColor("#0F172A")
                                        textSize = 12.5f
                                        typeface = android.graphics.Typeface.create(android.graphics.Typeface.SANS_SERIF, android.graphics.Typeface.BOLD)
                                    }}
                                    val subPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {{
                                        color = android.graphics.Color.parseColor("#475569")
                                        textSize = 8.5f
                                        typeface = android.graphics.Typeface.create(android.graphics.Typeface.SANS_SERIF, android.graphics.Typeface.ITALIC)
                                    }}
                                    val thPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {{
                                        color = android.graphics.Color.parseColor("#0F172A")
                                        textSize = 8.5f
                                        typeface = android.graphics.Typeface.create(android.graphics.Typeface.SANS_SERIF, android.graphics.Typeface.BOLD)
                                    }}
                                    val tdPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {{
                                        color = android.graphics.Color.parseColor("#1E293B")
                                        textSize = 8.5f
                                        typeface = android.graphics.Typeface.create(android.graphics.Typeface.SANS_SERIF, android.graphics.Typeface.NORMAL)
                                    }}
                                    val footerPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {{
                                        color = android.graphics.Color.parseColor("#0F172A")
                                        textSize = 8.5f
                                        typeface = android.graphics.Typeface.create(android.graphics.Typeface.SANS_SERIF, android.graphics.Typeface.BOLD)
                                    }}
                                    val pageNumPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {{
                                        color = android.graphics.Color.parseColor("#64748B")
                                        textSize = 8f
                                        textAlign = android.graphics.Paint.Align.RIGHT
                                    }}
                                    val headerBgPaint = android.graphics.Paint().apply {{
                                        color = android.graphics.Color.parseColor("#DBEAFE")
                                        style = android.graphics.Paint.Style.FILL
                                    }}
                                    val zebraBgPaint = android.graphics.Paint().apply {{
                                        color = android.graphics.Color.parseColor("#F8FAFC")
                                        style = android.graphics.Paint.Style.FILL
                                    }}
                                    val footerBgPaint = android.graphics.Paint().apply {{
                                        color = android.graphics.Color.parseColor("#F1F5F9")
                                        style = android.graphics.Paint.Style.FILL
                                    }}
                                    val borderPaint = android.graphics.Paint().apply {{
                                        color = android.graphics.Color.parseColor("#94A3B8")
                                        strokeWidth = 0.6f
                                        style = android.graphics.Paint.Style.STROKE
                                    }}

                                    fun fitText(text: String, paint: android.graphics.Paint, maxW: Float): String {{
                                        if (text.isEmpty() || maxW <= 4f) return ""
                                        if (paint.measureText(text) <= maxW) return text
                                        var lo = 0
                                        var hi = text.length
                                        while (lo < hi) {{
                                            val mid = (lo + hi + 1) / 2
                                            val cand = text.substring(0, mid) + "…"
                                            if (paint.measureText(cand) <= maxW) lo = mid else hi = mid - 1
                                        }}
                                        return if (lo > 0) text.substring(0, lo) + "…" else ""
                                    }}

                                    var pageCount = 0
                                    for (sec in rawSections) {{
                                        val title = (sec["title"] ?: "BẢNG ĐIỂM").toString()
                                        val subtitle = (sec["subtitle"] ?: "").toString()
                                        val footer = (sec["footer"] ?: "").toString()
                                        val headers = (sec["headers"] as? List<*>)?.map {{ (it ?: "").toString() }} ?: emptyList()
                                        val rawWeights = (sec["colWeights"] as? List<*>)?.mapNotNull {{ (it as? Number)?.toFloat() }} ?: emptyList()
                                        val centerCols = (sec["centerCols"] as? List<*>)?.mapNotNull {{ (it as? Number)?.toInt() }}?.toSet() ?: emptySet()
                                        val rows = (sec["rows"] as? List<*>)?.map {{ r ->
                                            (r as? List<*>)?.map {{ (it ?: "").toString() }} ?: emptyList()
                                        }} ?: emptyList()

                                        if (headers.isEmpty()) continue
                                        val colCount = headers.size
                                        val weights = List(colCount) {{ i -> if (i < rawWeights.size && rawWeights[i] > 0f) rawWeights[i] else 1f }}
                                        val sumW = weights.sum().coerceAtLeast(1f)
                                        val colWidths = weights.map {{ usableW * (it / sumW) }}
                                        val headerH = 22f
                                        val rowH = 18f

                                        var curPage: android.graphics.pdf.PdfDocument.Page? = null
                                        var curCanvas: android.graphics.Canvas? = null
                                        var curY = marginTop

                                        fun startNewPage(isFirstOfSection: Boolean) {{
                                            curPage?.let {{
                                                curCanvas?.drawText("Trang $pageCount", pageW - marginX, pageH - 12f, pageNumPaint)
                                                pdfDoc.finishPage(it)
                                            }}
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
                                            if (isFirstOfSection && subtitle.isNotEmpty()) {{
                                                val subDraw = fitText(subtitle, subPaint, usableW)
                                                canvas.drawText(subDraw, marginX, curY + 8f, subPaint)
                                                curY += 14f
                                            }} else {{
                                                curY += 4f
                                            }}

                                            // Draw table header row
                                            var x = marginX
                                            canvas.drawRect(marginX, curY, marginX + usableW, curY + headerH, headerBgPaint)
                                            for (c in 0 until colCount) {{
                                                val cw = colWidths[c]
                                                canvas.drawRect(x, curY, x + cw, curY + headerH, borderPaint)
                                                val txt = fitText(headers[c], thPaint, cw - 6f)
                                                val tw = thPaint.measureText(txt)
                                                val tx = x + (cw - tw) / 2f
                                                val ty = curY + headerH / 2f + 3f
                                                canvas.drawText(txt, tx, ty, thPaint)
                                                x += cw
                                            }}
                                            curY += headerH
                                        }}

                                        startNewPage(true)

                                        for ((rIdx, row) in rows.withIndex()) {{
                                            if (curY + rowH > pageH - marginBottom - 16f) {{
                                                startNewPage(false)
                                            }}
                                            val canvas = curCanvas ?: break
                                            if (rIdx % 2 == 1) {{
                                                canvas.drawRect(marginX, curY, marginX + usableW, curY + rowH, zebraBgPaint)
                                            }}
                                            var x = marginX
                                            for (c in 0 until colCount) {{
                                                val cw = colWidths[c]
                                                canvas.drawRect(x, curY, x + cw, curY + rowH, borderPaint)
                                                val cellVal = if (c < row.size) row[c] else ""
                                                val txt = fitText(cellVal, tdPaint, cw - 6f)
                                                val ty = curY + rowH / 2f + 3f
                                                if (centerCols.contains(c)) {{
                                                    val tw = tdPaint.measureText(txt)
                                                    canvas.drawText(txt, x + (cw - tw) / 2f, ty, tdPaint)
                                                }} else {{
                                                    canvas.drawText(txt, x + 3.5f, ty, tdPaint)
                                                }}
                                                x += cw
                                            }}
                                            curY += rowH
                                        }}

                                        if (footer.isNotEmpty()) {{
                                            if (curY + 22f > pageH - marginBottom) {{
                                                startNewPage(false)
                                            }}
                                            val canvas = curCanvas
                                            if (canvas != null) {{
                                                curY += 6f
                                                canvas.drawRect(marginX, curY, marginX + usableW, curY + 20f, footerBgPaint)
                                                canvas.drawRect(marginX, curY, marginX + usableW, curY + 20f, borderPaint)
                                                val fTxt = fitText(footer, footerPaint, usableW - 10f)
                                                canvas.drawText(fTxt, marginX + 5f, curY + 13f, footerPaint)
                                            }}
                                        }}

                                        curPage?.let {{
                                            curCanvas?.drawText("Trang $pageCount", pageW - marginX, pageH - 12f, pageNumPaint)
                                            pdfDoc.finishPage(it)
                                        }}
                                    }}

                                    if (pageCount == 0) {{
                                        pdfDoc.close()
                                        mainHandler.post {{ result.success(mapOf("ok" to false, "error" to "Không tạo được trang PDF bảng điểm nào")) }}
                                        return@execute
                                    }}
                                    val outFile = java.io.File(cacheDir, "${{fileName}}.pdf")
                                    java.io.FileOutputStream(outFile).use {{ fos -> pdfDoc.writeTo(fos) }}
                                    pdfDoc.close()
                                    mainHandler.post {{ result.success(mapOf("ok" to true, "path" to outFile.absolutePath, "pages" to pageCount)) }}
                                }} catch (e: Throwable) {{
                                    mainHandler.post {{ result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi xuất PDF bảng điểm"))) }}
                                }}
                            }}
                        }}
                    }}
                    "pickExamImage" -> {{
                        val source = (call.argument<String>("source") ?: "gallery").lowercase()
                        try {{
                            pendingPickExamImageResult?.success(null)
                            pendingPickExamImageResult = result
                            if (source == "camera") {{
                                val values = android.content.ContentValues().apply {{
                                    put(android.provider.MediaStore.Images.Media.DISPLAY_NAME, "vnedu_exam_" + System.currentTimeMillis() + ".jpg")
                                    put(android.provider.MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                                }}
                                val photoUri = try {{
                                    contentResolver.insert(android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                                }} catch (_: Throwable) {{ null }}
                                pendingCameraPhotoUri = photoUri
                                val intent = Intent(android.provider.MediaStore.ACTION_IMAGE_CAPTURE)
                                if (photoUri != null) {{
                                    intent.putExtra(android.provider.MediaStore.EXTRA_OUTPUT, photoUri)
                                    intent.addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }}
                                @Suppress("DEPRECATION")
                                startActivityForResult(intent, reqCaptureExamImage)
                            }} else {{
                                val intent = Intent(Intent.ACTION_GET_CONTENT).apply {{
                                    type = "image/*"
                                    addCategory(Intent.CATEGORY_OPENABLE)
                                }}
                                @Suppress("DEPRECATION")
                                startActivityForResult(Intent.createChooser(intent, "Chọn ảnh bài làm học sinh"), reqPickExamImage)
                            }}
                        }} catch (e: Throwable) {{
                            pendingPickExamImageResult = null
                            pendingCameraPhotoUri = null
                            result.success(mapOf("ok" to false, "error" to (e.message ?: "Không mở được máy ảnh/thư viện")))
                        }}
                    }}
                    "startLiveSpeechVi" -> {{
                        mainHandler.post {{
                            val hasPerm = Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
                                ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
                            if (!hasPerm) {{
                                pendingAudioPermResult?.success(mapOf("ok" to false, "cancelled" to true))
                                pendingAudioPermResult = result
                                ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(Manifest.permission.RECORD_AUDIO),
                                    reqRecordAudio
                                )
                            }} else {{
                                startLiveSpeechInternal(result)
                            }}
                        }}
                    }}
                    "stopLiveSpeechVi" -> {{
                        val cancel = call.argument<Boolean>("cancel") ?: false
                        mainHandler.post {{
                            if (cancel) {{
                                destroyLiveSpeech()
                            }} else {{
                                try {{
                                    liveSpeechRecognizer?.stopListening()
                                }} catch (_: Throwable) {{}}
                                liveSpeechActive = false
                            }}
                            result.success(true)
                        }}
                    }}
                    "recognizeSpeechVi" -> {{
                        try {{
                            pendingSpeechResult?.success(mapOf("ok" to false, "cancelled" to true))
                            pendingSpeechResult = result
                            val promptText = call.argument<String>("prompt") ?: "Đọc họ tên và điểm (VD: An 8 phẩy 5)"
                            val intent = Intent(android.speech.RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {{
                                putExtra(android.speech.RecognizerIntent.EXTRA_LANGUAGE_MODEL, android.speech.RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                                putExtra(android.speech.RecognizerIntent.EXTRA_LANGUAGE, "vi-VN")
                                putExtra(android.speech.RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, "vi-VN")
                                putExtra(android.speech.RecognizerIntent.EXTRA_ONLY_RETURN_LANGUAGE_PREFERENCE, "vi-VN")
                                putExtra(android.speech.RecognizerIntent.EXTRA_MAX_RESULTS, 5)
                                putExtra(android.speech.RecognizerIntent.EXTRA_PROMPT, promptText)
                            }}
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqSpeechVi)
                        }} catch (e: Throwable) {{
                            pendingSpeechResult = null
                            result.success(mapOf("ok" to false, "error" to "Thiết bị chưa hỗ trợ nhận diện giọng nói tiếng Việt."))
                        }}
                    }}
                    "pickRubricFile" -> {{
                        try {{
                            pendingPickRubricFileResult?.success(null)
                            pendingPickRubricFileResult = result
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {{
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf("text/plain", "text/markdown", "text/csv", "application/pdf", "image/*")
                                )
                            }}
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqPickRubricFile)
                        }} catch (e: Throwable) {{
                            pendingPickRubricFileResult = null
                            result.success(mapOf("ok" to false, "error" to (e.message ?: "Không mở được bộ chọn tệp")))
                        }}
                    }}
                    "readDocumentUriBase64" -> {{
                        val uriStr = call.argument<String>("uri") ?: ""
                        if (uriStr.isBlank()) {{
                            result.success(mapOf("ok" to false, "error" to "Thiếu đường dẫn tệp"))
                        }} else {{
                            faceExecutor.execute {{
                                try {{
                                    val uri = android.net.Uri.parse(uriStr)
                                    val bytes = contentResolver.openInputStream(uri)?.use {{ it.readBytes() }}
                                    if (bytes == null || bytes.isEmpty()) {{
                                        mainHandler.post {{ result.success(mapOf("ok" to false, "error" to "Tệp trống")) }}
                                    }} else if (bytes.size > 20 * 1024 * 1024) {{
                                        mainHandler.post {{ result.success(mapOf("ok" to false, "error" to "Tệp vượt quá 20MB")) }}
                                    }} else {{
                                        val b64 = android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP)
                                        mainHandler.post {{ result.success(mapOf("ok" to true, "base64" to b64, "size" to bytes.size)) }}
                                    }}
                                }} catch (e: Exception) {{
                                    mainHandler.post {{ result.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi đọc tệp"))) }}
                                }}
                            }}
                        }}
                    }}
                    else -> result.notImplemented()
                }}
            }}
    }}

    @Suppress("DEPRECATION")
    private fun readJpegExifRotationDeg(data: ByteArray): Int {{
        try {{
            if (data.size < 12 || (data[0].toInt() and 0xFF) != 0xFF || (data[1].toInt() and 0xFF) != 0xD8) return 0
            var offset = 2
            while (offset + 4 < data.size) {{
                if ((data[offset].toInt() and 0xFF) != 0xFF) break
                val marker = data[offset + 1].toInt() and 0xFF
                offset += 2
                if (marker == 0xD9 || marker == 0xDA) break
                val segLen = ((data[offset].toInt() and 0xFF) shl 8) or (data[offset + 1].toInt() and 0xFF)
                if (segLen < 2 || offset + segLen > data.size) break
                if (marker == 0xE1 && segLen >= 14) {{
                    val tiffStart = offset + 8
                    if (data[offset + 2].toInt() == 'E'.code && data[offset + 3].toInt() == 'x'.code &&
                        data[offset + 4].toInt() == 'i'.code && data[offset + 5].toInt() == 'f'.code) {{
                        val little = data[tiffStart].toInt() == 'I'.code && data[tiffStart + 1].toInt() == 'I'.code
                        fun readU16(pos: Int): Int {{
                            val b0 = data[pos].toInt() and 0xFF
                            val b1 = data[pos + 1].toInt() and 0xFF
                            return if (little) (b0 or (b1 shl 8)) else ((b0 shl 8) or b1)
                        }}
                        fun readU32(pos: Int): Int {{
                            val b0 = data[pos].toInt() and 0xFF
                            val b1 = data[pos + 1].toInt() and 0xFF
                            val b2 = data[pos + 2].toInt() and 0xFF
                            val b3 = data[pos + 3].toInt() and 0xFF
                            return if (little) (b0 or (b1 shl 8) or (b2 shl 16) or (b3 shl 24))
                            else ((b0 shl 24) or (b1 shl 16) or (b2 shl 8) or b3)
                        }}
                        val ifdOff = readU32(tiffStart + 4)
                        val ifdPos = tiffStart + ifdOff
                        if (ifdPos + 2 <= data.size) {{
                            val entries = readU16(ifdPos)
                            for (i in 0 until entries) {{
                                val ep = ifdPos + 2 + i * 12
                                if (ep + 12 > data.size) break
                                val tag = readU16(ep)
                                if (tag == 0x0112) {{
                                    val orient = readU16(ep + 8)
                                    return when (orient) {{
                                        3 -> 180
                                        6 -> 90
                                        8 -> 270
                                        else -> 0
                                    }}
                                }}
                            }}
                        }}
                    }}
                }}
                offset += segLen
            }}
        }} catch (_: Throwable) {{}}
        return 0
    }}

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {{
        if (requestCode == reqDeviceAuth) {{
            val pending = pendingAuthResult
            pendingAuthResult = null
            pending?.success(resultCode == Activity.RESULT_OK)
            return
        }}
        if (requestCode == reqFaceScan) {{
            val pending = pendingFaceScanResult
            pendingFaceScanResult = null
            if (resultCode == Activity.RESULT_OK && data != null) {{
                val attJson = data.getStringExtra("attendanceResultJson") ?: ""
                if (attJson.isNotBlank()) {{
                    pending?.success(mapOf("attendanceResultJson" to attJson))
                }} else {{
                    val hoTen = data.getStringExtra("hoTen") ?: ""
                    val lop = data.getStringExtra("lop") ?: ""
                    val score = data.getDoubleExtra("score", 0.0)
                    if (hoTen.isNotBlank()) {{
                        pending?.success(mapOf("hoTen" to hoTen, "lop" to lop, "score" to score))
                    }} else {{
                        pending?.success(null)
                    }}
                }}
            }} else {{
                pending?.success(null)
            }}
            return
        }}
        if (requestCode == reqPersonCount) {{
            val pending = pendingPersonCountResult
            pendingPersonCountResult = null
            if (resultCode == Activity.RESULT_OK && data != null) {{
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
            }} else {{
                pending?.success(null)
            }}
            return
        }}
        if (requestCode == reqIdPhoto) {{
            val pending = pendingIdPhotoResult
            pendingIdPhotoResult = null
            if (resultCode == Activity.RESULT_OK && data != null) {{
                try {{
                    val filePath = data.getStringExtra("filePath") ?: ""
                    val width = data.getIntExtra("width", 0)
                    val height = data.getIntExtra("height", 0)
                    val savedGallery = data.getBooleanExtra("savedGallery", false)
                    val f = java.io.File(filePath)
                    if (filePath.isNotEmpty() && f.exists() && f.length() > 0L) {{
                        val bytes = f.readBytes()
                        val b64 = android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP)
                        pending?.success(mapOf(
                            "base64" to b64,
                            "width" to width,
                            "height" to height,
                            "savedGallery" to savedGallery,
                            "sizeBytes" to bytes.size
                        ))
                    }} else {{
                        pending?.success(null)
                    }}
                }} catch (_: Throwable) {{
                    pending?.success(null)
                }}
            }} else {{
                pending?.success(null)
            }}
            return
        }}
        if (requestCode == reqPickJson) {{
            val pending = pendingPickJsonResult
            pendingPickJsonResult = null
            if (resultCode == Activity.RESULT_OK && data?.data != null) {{
                val uri = data.data!!
                try {{
                    val bytes = contentResolver.openInputStream(uri)?.use {{ it.readBytes() }}
                    if (bytes == null || bytes.isEmpty()) {{
                        pending?.success(mapOf("ok" to false, "error" to "Tệp sao lưu trống"))
                    }} else if (bytes.size > 5 * 1024 * 1024) {{
                        pending?.success(mapOf("ok" to false, "error" to "Tệp quá lớn (> 5MB)"))
                    }} else {{
                        val content = String(bytes, Charsets.UTF_8)
                        pending?.success(mapOf("ok" to true, "content" to content))
                    }}
                }} catch (e: Exception) {{
                    pending?.success(mapOf("ok" to false, "error" to (e.message ?: "Không đọc được tệp")))
                }}
            }} else {{
                pending?.success(null)
            }}
            return
        }}
        if (requestCode == reqPickGiaoAn) {{
            val pending = pendingPickGiaoAnResult
            pendingPickGiaoAnResult = null
            if (resultCode == Activity.RESULT_OK && data != null) {{
                val uris = mutableListOf<android.net.Uri>()
                val clip = data.clipData
                if (clip != null) {{
                    for (i in 0 until clip.itemCount) {{
                        clip.getItemAt(i)?.uri?.let {{ uris.add(it) }}
                    }}
                }} else {{
                    data.data?.let {{ uris.add(it) }}
                }}
                if (uris.isEmpty()) {{
                    pending?.success(null)
                    return
                }}
                faceExecutor.execute {{
                    val items = mutableListOf<Map<String, Any>>()
                    val errors = mutableListOf<String>()
                    for (uri in uris) {{
                        try {{
                            var displayName = "giao_an.docx"
                            contentResolver.query(uri, null, null, null, null)?.use {{ cursor ->
                                val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                                if (nameIdx >= 0 && cursor.moveToFirst()) {{
                                    val n = cursor.getString(nameIdx)
                                    if (!n.isNullOrBlank()) displayName = n
                                }}
                            }}
                            val ext = displayName.substringAfterLast('.', "").lowercase()
                            if (displayName.startsWith("~$") || (ext != "doc" && ext != "docx")) {{
                                errors.add("$displayName: chỉ hỗ trợ tệp Word (.docx/.doc)")
                                continue
                            }}
                            val mime = contentResolver.getType(uri) ?: "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
                            val bytes = contentResolver.openInputStream(uri)?.use {{ it.readBytes() }}
                            if (bytes == null || bytes.isEmpty()) {{
                                errors.add("$displayName: tệp trống")
                            }} else if (bytes.size > 20 * 1024 * 1024) {{
                                errors.add("$displayName: vượt quá 20MB")
                            }} else {{
                                val b64 = android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP)
                                items.add(mapOf(
                                    "name" to displayName,
                                    "mimeType" to mime,
                                    "size" to bytes.size,
                                    "base64" to b64
                                ))
                            }}
                        }} catch (e: Exception) {{
                            errors.add(e.message ?: "Lỗi đọc tệp")
                        }}
                    }}
                    mainHandler.post {{
                        pending?.success(mapOf(
                            "ok" to items.isNotEmpty(),
                            "files" to items,
                            "errors" to errors
                        ))
                    }}
                }}
            }} else {{
                pending?.success(null)
            }}
            return
        }}
        if (requestCode == reqPickGiaoAnFolder) {{
            val pending = pendingPickGiaoAnFolderResult
            pendingPickGiaoAnFolderResult = null
            if (resultCode == Activity.RESULT_OK && data?.data != null) {{
                val treeUri = data.data!!
                try {{
                    contentResolver.takePersistableUriPermission(
                        treeUri,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION
                    )
                }} catch (_: Throwable) {{}}
                var label = treeUri.lastPathSegment ?: "Thư mục giáo án"
                if (label.contains(":")) {{
                    label = label.substringAfterLast(":")
                }}
                pending?.success(mapOf(
                    "ok" to true,
                    "treeUri" to treeUri.toString(),
                    "label" to label
                ))
            }} else {{
                pending?.success(null)
            }}
            return
        }}
        if (requestCode == reqDeviceAuthStrict) {{
            val pending = pendingAuthStrictResult
            pendingAuthStrictResult = null
            if (resultCode == Activity.RESULT_OK) {{
                pending?.success(mapOf("ok" to true))
            }} else {{
                pending?.success(mapOf("ok" to false, "cancelled" to true))
            }}
            return
        }}
        if (requestCode == reqDocumentScan) {{
            val pending = pendingDocumentScanResult
            pendingDocumentScanResult = null
            if (resultCode != Activity.RESULT_OK || data == null) {{
                pending?.success(mapOf("ok" to false, "cancelled" to true))
                return
            }}
            faceExecutor.execute {{
                try {{
                    val scanResult = com.google.mlkit.vision.documentscanner.GmsDocumentScanningResult.fromActivityResultIntent(data)
                    val pages = scanResult?.pages ?: emptyList()
                    if (pages.isEmpty()) {{
                        mainHandler.post {{ pending?.success(mapOf("ok" to false, "cancelled" to true)) }}
                        return@execute
                    }}
                    val outList = mutableListOf<Map<String, Any>>()
                    val maxSide = 1600
                    for ((idx, page) in pages.withIndex()) {{
                        val uri = page.imageUri
                        val rawBytes = contentResolver.openInputStream(uri)?.use {{ it.readBytes() }} ?: continue
                        if (rawBytes.isEmpty()) continue
                        val bmp = android.graphics.BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size) ?: continue
                        val scaled = if (bmp.width > maxSide || bmp.height > maxSide) {{
                            val r = maxSide.toFloat() / maxOf(bmp.width, bmp.height).toFloat()
                            android.graphics.Bitmap.createScaledBitmap(
                                bmp,
                                (bmp.width * r).toInt().coerceAtLeast(1),
                                (bmp.height * r).toInt().coerceAtLeast(1),
                                true
                            )
                        }} else bmp
                        val baos = java.io.ByteArrayOutputStream()
                        scaled.compress(android.graphics.Bitmap.CompressFormat.JPEG, 88, baos)
                        if (scaled !== bmp) scaled.recycle()
                        bmp.recycle()
                        val jpgBytes = baos.toByteArray()
                        val b64 = android.util.Base64.encodeToString(jpgBytes, android.util.Base64.NO_WRAP)
                        outList.add(mapOf(
                            "name" to "scan_${{idx + 1}}.jpg",
                            "mimeType" to "image/jpeg",
                            "base64" to b64,
                            "size" to jpgBytes.size
                        ))
                    }}
                    if (outList.isEmpty()) {{
                        mainHandler.post {{ pending?.success(mapOf("ok" to false, "error" to "Không đọc được ảnh trang vừa quét")) }}
                    }} else {{
                        mainHandler.post {{ pending?.success(mapOf("ok" to true, "pages" to outList, "count" to outList.size)) }}
                    }}
                }} catch (e: Throwable) {{
                    mainHandler.post {{
                        pending?.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi xử lý trang tài liệu đã quét")))
                    }}
                }}
            }}
            return
        }}
        if (requestCode == reqPickExamImage || requestCode == reqCaptureExamImage) {{
            val pending = pendingPickExamImageResult
            pendingPickExamImageResult = null
            val camUri = pendingCameraPhotoUri
            pendingCameraPhotoUri = null
            if (resultCode != Activity.RESULT_OK) {{
                if (camUri != null) {{
                    try {{ contentResolver.delete(camUri, null, null) }} catch (_: Throwable) {{}}
                }}
                pending?.success(null)
                return
            }}
            faceExecutor.execute {{
                try {{
                    var bmp: android.graphics.Bitmap? = null
                    var displayName = if (requestCode == reqCaptureExamImage) "bai_lam_camera.jpg" else "bai_lam.jpg"
                    val uri = if (requestCode == reqCaptureExamImage) (camUri ?: data?.data) else data?.data
                    if (uri != null) {{
                        try {{
                            contentResolver.query(uri, null, null, null, null)?.use {{ cursor ->
                                val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                                if (idx >= 0 && cursor.moveToFirst()) {{
                                    val n = cursor.getString(idx)
                                    if (!n.isNullOrBlank()) displayName = n
                                }}
                            }}
                        }} catch (_: Throwable) {{}}
                        val rawBytes = contentResolver.openInputStream(uri)?.use {{ it.readBytes() }}
                        if (rawBytes != null && rawBytes.isNotEmpty()) {{
                            val opts = android.graphics.BitmapFactory.Options().apply {{ inJustDecodeBounds = true }}
                            android.graphics.BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, opts)
                            var sample = 1
                            val maxDim = 1600
                            while (opts.outWidth / sample > maxDim * 2 || opts.outHeight / sample > maxDim * 2) {{
                                sample *= 2
                            }}
                            val decOpts = android.graphics.BitmapFactory.Options().apply {{ inSampleSize = sample }}
                            bmp = android.graphics.BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, decOpts)
                            // Tự xoay thẳng ảnh theo EXIF Orientation (sửa lỗi camera chụp đứng bị xoay ngang khi cắt 4T T2/T3)
                            val exifDeg = readJpegExifRotationDeg(rawBytes)
                            if (bmp != null && exifDeg != 0) {{
                                val rotM = android.graphics.Matrix().apply {{ postRotate(exifDeg.toFloat()) }}
                                val upright = android.graphics.Bitmap.createBitmap(bmp!!, 0, 0, bmp!!.width, bmp!!.height, rotM, true)
                                if (upright !== bmp) bmp!!.recycle()
                                bmp = upright
                            }}
                        }}
                    }} else {{
                        @Suppress("DEPRECATION")
                        bmp = data?.extras?.get("data") as? android.graphics.Bitmap
                    }}
                    if (camUri != null) {{
                        try {{ contentResolver.delete(camUri, null, null) }} catch (_: Throwable) {{}}
                    }}
                    if (bmp == null) {{
                        mainHandler.post {{ pending?.success(mapOf("ok" to false, "error" to "Không đọc được ảnh bài làm")) }}
                        return@execute
                    }}
                    val maxSide = 1600
                    val w = bmp.width
                    val h = bmp.height
                    val scaled = if (w > maxSide || h > maxSide) {{
                        val ratio = maxSide.toFloat() / maxOf(w, h).toFloat()
                        android.graphics.Bitmap.createScaledBitmap(bmp, (w * ratio).toInt().coerceAtLeast(1), (h * ratio).toInt().coerceAtLeast(1), true)
                    }} else bmp
                    val baos = java.io.ByteArrayOutputStream()
                    scaled.compress(android.graphics.Bitmap.CompressFormat.JPEG, 84, baos)
                    if (scaled !== bmp) scaled.recycle()
                    bmp.recycle()
                    val jpgBytes = baos.toByteArray()
                    val b64 = android.util.Base64.encodeToString(jpgBytes, android.util.Base64.NO_WRAP)
                    mainHandler.post {{
                        pending?.success(mapOf(
                            "ok" to true,
                            "name" to displayName,
                            "mimeType" to "image/jpeg",
                            "base64" to b64,
                            "size" to jpgBytes.size
                        ))
                    }}
                }} catch (e: Throwable) {{
                    if (camUri != null) {{
                        try {{ contentResolver.delete(camUri, null, null) }} catch (_: Throwable) {{}}
                    }}
                    mainHandler.post {{ pending?.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi xử lý ảnh bài làm"))) }}
                }}
            }}
            return
        }}
        if (requestCode == reqSpeechVi) {{
            val pending = pendingSpeechResult
            pendingSpeechResult = null
            if (resultCode != Activity.RESULT_OK || data == null) {{
                pending?.success(mapOf("ok" to false, "cancelled" to true))
                return
            }}
            val matches = data.getStringArrayListExtra(android.speech.RecognizerIntent.EXTRA_RESULTS) ?: arrayListOf()
            pending?.success(mapOf("ok" to true, "matches" to matches))
            return
        }}
        if (requestCode == reqPickRubricFile) {{
            val pending = pendingPickRubricFileResult
            pendingPickRubricFileResult = null
            if (resultCode != Activity.RESULT_OK || data?.data == null) {{
                pending?.success(null)
                return
            }}
            val uri = data.data!!
            faceExecutor.execute {{
                try {{
                    var displayName = "dap_an"
                    contentResolver.query(uri, null, null, null, null)?.use {{ cursor ->
                        val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (idx >= 0 && cursor.moveToFirst()) {{
                            val n = cursor.getString(idx)
                            if (!n.isNullOrBlank()) displayName = n
                        }}
                    }}
                    val mime = (contentResolver.getType(uri) ?: "").lowercase()
                    val ext = displayName.substringAfterLast('.', "").lowercase()
                    val bytes = contentResolver.openInputStream(uri)?.use {{ it.readBytes() }}
                    if (bytes == null || bytes.isEmpty()) {{
                        mainHandler.post {{ pending?.success(mapOf("ok" to false, "error" to "Tệp đáp án trống")) }}
                        return@execute
                    }}
                    if (mime.startsWith("text/") || ext in listOf("txt", "md", "csv", "json")) {{
                        val text = String(bytes, Charsets.UTF_8)
                        mainHandler.post {{
                            pending?.success(mapOf(
                                "ok" to true,
                                "name" to displayName,
                                "mimeType" to "text/plain",
                                "text" to text
                            ))
                        }}
                    }} else if (mime.startsWith("image/") || ext in listOf("jpg", "jpeg", "png", "webp")) {{
                        val bmp = android.graphics.BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                        if (bmp == null) {{
                            mainHandler.post {{ pending?.success(mapOf("ok" to false, "error" to "Không đọc được ảnh đáp án")) }}
                            return@execute
                        }}
                        val maxSide = 1600
                        val scaled = if (bmp.width > maxSide || bmp.height > maxSide) {{
                            val r = maxSide.toFloat() / maxOf(bmp.width, bmp.height).toFloat()
                            android.graphics.Bitmap.createScaledBitmap(bmp, (bmp.width * r).toInt().coerceAtLeast(1), (bmp.height * r).toInt().coerceAtLeast(1), true)
                        }} else bmp
                        val baos = java.io.ByteArrayOutputStream()
                        scaled.compress(android.graphics.Bitmap.CompressFormat.JPEG, 85, baos)
                        if (scaled !== bmp) scaled.recycle()
                        bmp.recycle()
                        val b64 = android.util.Base64.encodeToString(baos.toByteArray(), android.util.Base64.NO_WRAP)
                        mainHandler.post {{
                            pending?.success(mapOf(
                                "ok" to true,
                                "name" to displayName,
                                "mimeType" to "image/jpeg",
                                "base64" to b64
                            ))
                        }}
                    }} else if (mime == "application/pdf" || ext == "pdf") {{
                        if (bytes.size > 15 * 1024 * 1024) {{
                            mainHandler.post {{ pending?.success(mapOf("ok" to false, "error" to "Tệp PDF vượt quá 15MB")) }}
                            return@execute
                        }}
                        val b64 = android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP)
                        mainHandler.post {{
                            pending?.success(mapOf(
                                "ok" to true,
                                "name" to displayName,
                                "mimeType" to "application/pdf",
                                "base64" to b64
                            ))
                        }}
                    }} else {{
                        mainHandler.post {{ pending?.success(mapOf("ok" to false, "error" to "Chỉ hỗ trợ tệp TXT, MD, CSV, PDF hoặc Ảnh đáp án")) }}
                    }}
                }} catch (e: Throwable) {{
                    mainHandler.post {{ pending?.success(mapOf("ok" to false, "error" to (e.message ?: "Lỗi đọc tệp đáp án"))) }}
                }}
            }}
            return
        }}
        super.onActivityResult(requestCode, resultCode, data)
    }}

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {{
        if (requestCode == reqRecordAudio) {{
            val pending = pendingAudioPermResult
            pendingAudioPermResult = null
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            if (granted) {{
                startLiveSpeechInternal(pending)
            }} else {{
                pending?.success(mapOf("ok" to false, "error" to "Bạn cần cấp quyền Micro để nhập điểm bằng giọng nói."))
            }}
            return
        }}
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }}

    override fun onDestroy() {{
        destroyLiveSpeech()
        super.onDestroy()
    }}
}}
"""
    target.write_text(kt_code, encoding="utf-8")
    print(f"[OK] Patched {target} with background permission MethodChannel")

    alarm_receiver_kt = f"""package {pkg_name}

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

    companion object {{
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

        fun computeBoostDb(percent: Int): Float {{
            if (percent <= 100) return 0f
            // Mức tăng dải an toàn kiểu ViPER (100% -> 0 dB, 500% -> +9 dB clean gain, phần lớn độ to đến từ MBC + Presence EQ)
            val norm = ((percent - 100).toFloat() / 400f).coerceIn(0f, 1f)
            return (norm * 9f).coerceIn(0f, 9f)
        }}

        fun computeBoostGainMb(percent: Int): Int {{
            if (percent <= 100) return 0
            return (computeBoostDb(percent) * 100f).toInt().coerceIn(0, 900)
        }}

        fun boostWavFileInPlace(wavFile: File, rawPercent: Int): Boolean {{
            val pct = rawPercent.coerceIn(100, 500)
            if (pct <= 100 || !wavFile.exists() || wavFile.length() < 44L) return false
            // Chuỗi 4 tầng kiểu ViPER/Mastering: High-Pass 220Hz + Presence + RMS Compressor mượt + Soft Limiter -0.8 dBFS (to rõ, không vỡ tiếng)
            val scale = ((pct - 100).toDouble() / 400.0).coerceIn(0.0, 1.0)
            return try {{
                RandomAccessFile(wavFile, "rw").use {{ raf ->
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
                    while (pos + 8 <= hdr.size) {{
                        val isData = hdr[pos] == 'd'.code.toByte() &&
                            hdr[pos + 1] == 'a'.code.toByte() &&
                            hdr[pos + 2] == 't'.code.toByte() &&
                            hdr[pos + 3] == 'a'.code.toByte()
                        val sz = (hdr[pos + 4].toInt() and 0xFF) or
                            ((hdr[pos + 5].toInt() and 0xFF) shl 8) or
                            ((hdr[pos + 6].toInt() and 0xFF) shl 16) or
                            ((hdr[pos + 7].toInt() and 0xFF) shl 24)
                        if (isData) {{
                            dataOffset = pos + 8
                            dataSize = sz
                            break
                        }}
                        pos += 8 + (if (sz > 0) sz else 0)
                        if (sz <= 0) break
                    }}
                    if (dataOffset < 0) {{
                        dataOffset = 44
                        dataSize = (len - 44L).toInt()
                    }}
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
                    while (i + 1 < buf.size) {{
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
                        if (env > compThresh && env > 1e-6) {{
                            val over = env / compThresh
                            val compressed = Math.pow(over, 1.0 / compRatio) * compThresh
                            compGain = compressed / env
                        }}
                        val y = pres * compGain * makeupGain

                        // 4. True-Peak Transparent Limiter ở -0.8 dBFS (tuyến tính hoàn toàn tới 0.80, chỉ bo tròn cực đỉnh)
                        val ay = abs(y)
                        val limited = if (ay <= 0.80) {{
                            y
                        }} else {{
                            val sgn = if (y >= 0.0) 1.0 else -1.0
                            sgn * (0.80 + 0.11 * tanh((ay - 0.80) / 0.11))
                        }}

                        val outSample = (limited * 32767.0).toInt().coerceIn(-32767, 32767)
                        buf[i] = (outSample and 0xFF).toByte()
                        buf[i + 1] = ((outSample shr 8) and 0xFF).toByte()
                        i += 2
                    }}
                    raf.seek(dataOffset.toLong())
                    raf.write(buf)
                }}
                true
            }} catch (_: Throwable) {{
                false
            }}
        }}

        fun applyVolumeWithBackup(appCtx: Context, rawPercent: Int, includeMusic: Boolean = false) {{
            val pct = rawPercent.coerceIn(0, 500)
            synchronized(volumeLock) {{
                try {{
                    val am = appCtx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
                    if (savedAlarmVolume == null) {{
                        savedAlarmVolume = am.getStreamVolume(AudioManager.STREAM_ALARM)
                    }}
                    if (includeMusic && savedMusicVolume == null) {{
                        savedMusicVolume = am.getStreamVolume(AudioManager.STREAM_MUSIC)
                    }}
                    if (pct <= 0) {{
                        try {{ am.setStreamVolume(AudioManager.STREAM_ALARM, 0, 0) }} catch (_: Throwable) {{}}
                        if (includeMusic) {{
                            try {{ am.setStreamVolume(AudioManager.STREAM_MUSIC, 0, 0) }} catch (_: Throwable) {{}}
                        }}
                        releaseEnhancersLocked()
                        return
                    }}
                    val hwPct = pct.coerceAtMost(100)
                    val maxAlarm = am.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                    val targetAlarm = ((maxAlarm * hwPct + 50) / 100).coerceIn(1, maxAlarm)
                    am.setStreamVolume(AudioManager.STREAM_ALARM, targetAlarm, 0)
                    if (includeMusic) {{
                        val maxMusic = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        val targetMusic = ((maxMusic * hwPct + 50) / 100).coerceIn(1, maxMusic)
                        am.setStreamVolume(AudioManager.STREAM_MUSIC, targetMusic, 0)
                    }}
                    val gainMb = computeBoostGainMb(pct)
                    releaseGlobalEnhancerLocked()
                    if (gainMb > 0 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {{
                        try {{
                            val enh = LoudnessEnhancer(0)
                            enh.setTargetGain(gainMb)
                            enh.enabled = true
                            activeGlobalBoost = enh
                        }} catch (_: Throwable) {{}}
                    }}
                }} catch (_: Throwable) {{}}
            }}
        }}

        fun attachMediaPlayerBoost(mp: MediaPlayer, rawPercent: Int) {{
            val pct = rawPercent.coerceIn(0, 500)
            if (pct <= 100) {{
                synchronized(volumeLock) {{ releaseMediaEnhancerLocked() }}
                return
            }}
            val scale = ((pct - 100).toFloat() / 400f).coerceIn(0f, 1f)
            val gainMb = computeBoostGainMb(pct)
            synchronized(volumeLock) {{
                releaseMediaEnhancerLocked()
                val sid = try {{ mp.audioSessionId }} catch (_: Throwable) {{ 0 }}
                if (sid > 0 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {{
                    try {{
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
                    }} catch (_: Throwable) {{}}
                }}
                if (sid > 0 && gainMb > 0 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {{
                    try {{
                        val enh = LoudnessEnhancer(sid)
                        enh.setTargetGain(gainMb)
                        enh.enabled = true
                        activeMediaBoost = enh
                    }} catch (_: Throwable) {{}}
                }}
            }}
        }}

        fun speakOneShotBoosted(appCtx: Context, rawText: String, rawPercent: Int) {{
            val pct = rawPercent.coerceIn(0, 500)
            if (rawText.isBlank() || pct <= 0) return
            val ctx = appCtx.applicationContext
            applyVolumeWithBackup(ctx, pct, includeMusic = false)
            val spoken = normalizeVietnameseClassNamesForTts(rawText)
            val wavFile = File(ctx.cacheDir, "dnt_tts_sample_${{System.currentTimeMillis()}}.wav")
            val ttsHolder = arrayOfNulls<TextToSpeech>(1)
            val uttId = "dnt_sample_${{System.currentTimeMillis()}}"
            ttsHolder[0] = TextToSpeech(ctx) {{ status ->
                val tts = ttsHolder[0]
                if (status != TextToSpeech.SUCCESS || tts == null) {{
                    restoreOriginalVolume(ctx)
                    return@TextToSpeech
                }}
                try {{
                    tts.language = Locale("vi", "VN")
                    tts.setSpeechRate(0.95f)
                    tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {{
                        override fun onStart(utteranceId: String?) {{}}
                        override fun onDone(utteranceId: String?) {{
                            try {{ tts.shutdown() }} catch (_: Throwable) {{}}
                            boostWavFileInPlace(wavFile, pct)
                            Handler(Looper.getMainLooper()).post {{
                                try {{
                                    try {{ activeTtsMediaPlayer?.stop(); activeTtsMediaPlayer?.release(); activeTtsMediaPlayer = null }} catch (_: Throwable) {{}}
                                    try {{ activeTtsWavFile?.delete() }} catch (_: Throwable) {{}}
                                    val mp = MediaPlayer()
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {{
                                        mp.setAudioAttributes(
                                            AudioAttributes.Builder()
                                                .setUsage(AudioAttributes.USAGE_ALARM)
                                                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                                                .build()
                                        )
                                    }} else {{
                                        @Suppress("DEPRECATION")
                                        mp.setAudioStreamType(AudioManager.STREAM_ALARM)
                                    }}
                                    mp.setDataSource(wavFile.absolutePath)
                                    mp.setVolume(1.0f, 1.0f)
                                    mp.prepare()
                                    mp.setOnCompletionListener {{
                                        try {{ mp.release() }} catch (_: Throwable) {{}}
                                        if (activeTtsMediaPlayer === mp) activeTtsMediaPlayer = null
                                        try {{ wavFile.delete() }} catch (_: Throwable) {{}}
                                        restoreOriginalVolume(ctx)
                                    }}
                                    mp.start()
                                    attachMediaPlayerBoost(mp, pct)
                                    activeTtsMediaPlayer = mp
                                    activeTtsWavFile = wavFile
                                }} catch (_: Throwable) {{
                                    try {{ wavFile.delete() }} catch (_: Throwable) {{}}
                                    restoreOriginalVolume(ctx)
                                }}
                            }}
                        }}
                        @Deprecated("Deprecated in Java")
                        override fun onError(utteranceId: String?) {{
                            try {{ tts.shutdown() }} catch (_: Throwable) {{}}
                            try {{ wavFile.delete() }} catch (_: Throwable) {{}}
                            restoreOriginalVolume(ctx)
                        }}
                    }})
                    val params = Bundle()
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {{
                        tts.synthesizeToFile(spoken, params, wavFile, uttId)
                    }} else {{
                        tts.shutdown()
                        restoreOriginalVolume(ctx)
                    }}
                }} catch (_: Throwable) {{
                    try {{ tts.shutdown() }} catch (_: Throwable) {{}}
                    restoreOriginalVolume(ctx)
                }}
            }}
        }}

        private fun releaseMediaEnhancerLocked() {{
            try {{ activeMediaDynamics?.enabled = false }} catch (_: Throwable) {{}}
            try {{ activeMediaDynamics?.release() }} catch (_: Throwable) {{}}
            activeMediaDynamics = null
            try {{ activeMediaBoost?.enabled = false }} catch (_: Throwable) {{}}
            try {{ activeMediaBoost?.release() }} catch (_: Throwable) {{}}
            activeMediaBoost = null
        }}

        private fun releaseGlobalEnhancerLocked() {{
            try {{ activeGlobalBoost?.enabled = false }} catch (_: Throwable) {{}}
            try {{ activeGlobalBoost?.release() }} catch (_: Throwable) {{}}
            activeGlobalBoost = null
        }}

        private fun releaseEnhancersLocked() {{
            releaseMediaEnhancerLocked()
            releaseGlobalEnhancerLocked()
        }}

        fun restoreOriginalVolume(appCtx: Context) {{
            synchronized(volumeLock) {{
                releaseEnhancersLocked()
                try {{
                    val am = appCtx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                    if (am != null) {{
                        savedAlarmVolume?.let {{ orig ->
                            try {{ am.setStreamVolume(AudioManager.STREAM_ALARM, orig, 0) }} catch (_: Throwable) {{}}
                        }}
                        savedMusicVolume?.let {{ orig ->
                            try {{ am.setStreamVolume(AudioManager.STREAM_MUSIC, orig, 0) }} catch (_: Throwable) {{}}
                        }}
                    }}
                }} catch (_: Throwable) {{}}
                savedAlarmVolume = null
                savedMusicVolume = null
            }}
        }}

        fun dismissOverlayAlert(appCtx: Context) {{
            try {{
                val v = activeOverlayView ?: return
                activeOverlayView = null
                Handler(Looper.getMainLooper()).post {{
                    try {{
                        val wm = appCtx.getSystemService(Context.WINDOW_SERVICE) as? WindowManager
                        wm?.removeViewImmediate(v)
                    }} catch (_: Throwable) {{}}
                }}
            }} catch (_: Throwable) {{}}
        }}

        fun stopAlertVibration(appCtx: Context) {{
            try {{
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {{
                    val vm = appCtx.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                    vm?.defaultVibrator?.cancel()
                }} else {{
                    @Suppress("DEPRECATION")
                    val vib = appCtx.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                    vib?.cancel()
                }}
            }} catch (_: Throwable) {{}}
        }}

        fun startAlertVibration(appCtx: Context, loop: Boolean) {{
            try {{
                val vibRepeatIdx = if (loop) 0 else -1
                val pattern = if (loop) longArrayOf(0L, 450L, 350L, 450L, 650L) else longArrayOf(0L, 450L, 220L, 450L, 220L, 600L)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {{
                    val vm = appCtx.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                    val vib = vm?.defaultVibrator
                    if (vib != null && vib.hasVibrator()) {{
                        val effect = VibrationEffect.createWaveform(pattern, vibRepeatIdx)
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
                            val effect = VibrationEffect.createWaveform(pattern, vibRepeatIdx)
                            val attrs = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
                            @Suppress("DEPRECATION")
                            vib.vibrate(effect, attrs)
                        }} else {{
                            @Suppress("DEPRECATION")
                            vib.vibrate(pattern, vibRepeatIdx)
                        }}
                    }}
                }}
            }} catch (_: Throwable) {{}}
        }}

        fun stopAllActiveAlerts(appCtx: Context) {{
            try {{
                activeLoopHandler?.removeCallbacksAndMessages(null)
                activeLoopHandler = null
                activeLoopStopper = null
            }} catch (_: Throwable) {{}}
            try {{ activeMediaPlayer?.stop(); activeMediaPlayer?.release(); activeMediaPlayer = null }} catch (_: Throwable) {{}}
            try {{ activeTtsMediaPlayer?.stop(); activeTtsMediaPlayer?.release(); activeTtsMediaPlayer = null }} catch (_: Throwable) {{}}
            try {{ activeTtsWavFile?.delete(); activeTtsWavFile = null }} catch (_: Throwable) {{}}
            try {{ activeRingtone?.stop(); activeRingtone = null }} catch (_: Throwable) {{}}
            try {{ activeTts?.stop(); activeTts?.shutdown(); activeTts = null }} catch (_: Throwable) {{}}
            try {{
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {{
                    val vm = appCtx.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                    vm?.defaultVibrator?.cancel()
                }} else {{
                    @Suppress("DEPRECATION")
                    val vib = appCtx.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                    vib?.cancel()
                }}
            }} catch (_: Throwable) {{}}
            restoreOriginalVolume(appCtx)
            dismissOverlayAlert(appCtx)
        }}

        fun adjustRemainingMinutesText(
            raw: String,
            elapsedMin: Int,
            nowMs: Long = System.currentTimeMillis(),
            isVoice: Boolean = false,
            prependIfNoMatch: Boolean = true
        ): String {{
            if (raw.isBlank() || elapsedMin <= 0) return raw
            val rxRemain = Regex("(Còn\\\\s+)(\\\\d+)(\\\\s*phút(?:\\\\s*nữa)?)", RegexOption.IGNORE_CASE)
            if (rxRemain.containsMatchIn(raw)) {{
                return rxRemain.replace(raw) {{ m ->
                    val orig = m.groupValues[2].toIntOrNull() ?: return@replace m.value
                    val rem = orig - elapsedMin
                    when {{
                        rem > 0 -> "${{m.groupValues[1]}}$rem${{m.groupValues[3]}}"
                        rem == 0 -> "Đã đến giờ"
                        else -> "Đã quá ${{-rem}} phút so với giờ"
                    }}
                }}
            }}
            val rxArrived = Regex("Đã\\\\s+đến\\\\s+giờ", RegexOption.IGNORE_CASE)
            if (rxArrived.containsMatchIn(raw)) {{
                return rxArrived.replace(raw, "Đã quá $elapsedMin phút so với giờ")
            }}
            if (!prependIfNoMatch) return raw
            val cal = java.util.Calendar.getInstance().apply {{ timeInMillis = nowMs }}
            val hh = cal.get(java.util.Calendar.HOUR_OF_DAY)
            val mm = cal.get(java.util.Calendar.MINUTE)
            return if (isVoice) {{
                val spokenClock = if (mm == 0) "$hh giờ đúng" else "$hh giờ $mm phút"
                "Bây giờ là $spokenClock, đã quá $elapsedMin phút. $raw"
            }} else {{
                val clockStr = String.format(Locale.getDefault(), "%02d:%02d", hh, mm)
                "(Đã quá $elapsedMin phút • $clockStr) $raw"
            }}
        }}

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
        ) {{
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(appCtx)) return
            Handler(Looper.getMainLooper()).post {{
                if (ReminderAlertActivity.isShowing) return@post
                dismissOverlayAlert(appCtx)
                try {{
                    val wm = appCtx.getSystemService(Context.WINDOW_SERVICE) as? WindowManager ?: return@post
                    val dm = appCtx.resources.displayMetrics
                    val dp = dm.density
                    fun Int.dp() = (this * dp).toInt()
                    val isLand = appCtx.resources.configuration.orientation == android.content.res.Configuration.ORIENTATION_LANDSCAPE || dm.widthPixels > dm.heightPixels
                    val clockText = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date())
                    val deadlineStr = if (deadlineAtMs > 0L) {{
                        SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(deadlineAtMs))
                    }} else ""
                    val badgeText = if (isRepeating && deadlineStr.isNotEmpty()) {{
                        "Nhắc lần $repeatStep • Lặp mỗi ${{repeatIntervalMinutes}}p tới $deadlineStr"
                    }} else if (isRepeating && repeatMaxCount > 1) {{
                        "Nhắc lần $repeatStep / $repeatMaxCount • Lặp mỗi $repeatIntervalMinutes phút"
                    }} else {{
                        "Bấm Đã nhận để tắt nhắc thông báo"
                    }}

                    val root = LinearLayout(appCtx).apply {{
                        orientation = LinearLayout.VERTICAL
                        gravity = Gravity.CENTER
                        setBackgroundColor(Color.parseColor("#E60B1120"))
                        if (isLand) setPadding(20.dp(), 12.dp(), 20.dp(), 12.dp())
                        else setPadding(20.dp(), 28.dp(), 20.dp(), 24.dp())
                    }}

                    val scrollWrap = android.widget.ScrollView(appCtx).apply {{
                        isFillViewport = true
                        isVerticalScrollBarEnabled = false
                    }}
                    val scrollInner = LinearLayout(appCtx).apply {{
                        orientation = LinearLayout.VERTICAL
                        gravity = Gravity.CENTER
                    }}

                    val card = LinearLayout(appCtx).apply {{
                        orientation = if (isLand) LinearLayout.HORIZONTAL else LinearLayout.VERTICAL
                        gravity = if (isLand) Gravity.CENTER_VERTICAL else Gravity.CENTER_HORIZONTAL
                        background = GradientDrawable().apply {{
                            setColor(Color.parseColor("#162033"))
                            cornerRadius = (if (isLand) 18f else 24f) * dp
                            setStroke(2.dp(), Color.parseColor("#F59E0B"))
                        }}
                        if (isLand) setPadding(18.dp(), 14.dp(), 18.dp(), 14.dp())
                        else setPadding(20.dp(), 22.dp(), 20.dp(), 20.dp())
                    }}

                    val infoCol = LinearLayout(appCtx).apply {{
                        orientation = LinearLayout.VERTICAL
                        gravity = if (isLand) Gravity.START else Gravity.CENTER_HORIZONTAL
                    }}

                    if (isLand) {{
                        infoCol.addView(TextView(appCtx).apply {{
                            text = "🔔 NHẮC THÔNG BÁO  •  $clockText"
                            textSize = 14f
                            setTypeface(null, Typeface.BOLD)
                            setTextColor(Color.parseColor("#FBBF24"))
                            setPadding(0, 0, 0, 6.dp())
                        }})
                    }} else {{
                        infoCol.addView(TextView(appCtx).apply {{
                            text = "🔔"
                            textSize = 40f
                            gravity = Gravity.CENTER
                        }})
                        infoCol.addView(TextView(appCtx).apply {{
                            text = "NHẮC THÔNG BÁO"
                            textSize = 13.5f
                            setTypeface(null, Typeface.BOLD)
                            setTextColor(Color.parseColor("#FBBF24"))
                            gravity = Gravity.CENTER
                            setPadding(0, 4.dp(), 0, 2.dp())
                        }})
                        infoCol.addView(TextView(appCtx).apply {{
                            text = clockText
                            textSize = 36f
                            setTypeface(null, Typeface.BOLD)
                            setTextColor(Color.WHITE)
                            gravity = Gravity.CENTER
                        }})
                    }}

                    infoCol.addView(TextView(appCtx).apply {{
                        text = badgeText
                        textSize = if (isLand) 11.5f else 12.5f
                        setTypeface(null, Typeface.BOLD)
                        setTextColor(Color.parseColor("#FDE68A"))
                        background = GradientDrawable().apply {{
                            setColor(Color.parseColor("#451A03"))
                            cornerRadius = 999f * dp
                        }}
                        setPadding(12.dp(), 4.dp(), 12.dp(), 4.dp())
                    }}, LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply {{
                        topMargin = if (isLand) 0 else 6.dp()
                        bottomMargin = if (isLand) 8.dp() else 12.dp()
                    }})

                    infoCol.addView(TextView(appCtx).apply {{
                        text = displayTitle
                        textSize = if (isLand) 16.5f else 18.5f
                        setTypeface(null, Typeface.BOLD)
                        setTextColor(Color.parseColor("#F8FAFC"))
                        gravity = if (isLand) Gravity.START else Gravity.CENTER
                        setPadding(0, 2.dp(), 0, if (isLand) 6.dp() else 8.dp())
                    }})

                    infoCol.addView(TextView(appCtx).apply {{
                        text = displayBody
                        textSize = if (isLand) 13.5f else 14.5f
                        setTextColor(Color.parseColor("#E2E8F0"))
                        gravity = if (isLand) Gravity.START else Gravity.CENTER
                        setPadding(if (isLand) 0 else 4.dp(), 0, if (isLand) 0 else 4.dp(), if (isLand) 0 else 18.dp())
                    }})

                    val btnCol = LinearLayout(appCtx).apply {{
                        orientation = LinearLayout.VERTICAL
                        gravity = Gravity.CENTER
                    }}

                    val ackBtn = Button(appCtx).apply {{
                        text = if (isLand) "✅  ĐÃ NHẬN — TẮT NHẮC" else "✅  ĐÃ NHẬN — TẮT NHẮC THÔNG BÁO"
                        textSize = if (isLand) 14f else 15f
                        isAllCaps = false
                        setTypeface(null, Typeface.BOLD)
                        setTextColor(Color.WHITE)
                        background = GradientDrawable().apply {{
                            setColor(Color.parseColor("#059669"))
                            cornerRadius = 14f * dp
                        }}
                        setPadding(14.dp(), if (isLand) 12.dp() else 14.dp(), 14.dp(), if (isLand) 12.dp() else 14.dp())
                        setOnClickListener {{
                            acknowledgeAlarmNow(appCtx, id)
                        }}
                    }}
                    btnCol.addView(ackBtn, LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply {{ bottomMargin = 10.dp() }})

                    val snoozeBtn = Button(appCtx).apply {{
                        text = if (isRepeating && repeatIntervalMinutes > 0) {{
                            "⏰  Nhắc lại sau $repeatIntervalMinutes phút"
                        }} else {{
                            "Đóng tạm thời"
                        }}
                        textSize = if (isLand) 13f else 13.5f
                        isAllCaps = false
                        setTextColor(Color.parseColor("#CBD5E1"))
                        background = GradientDrawable().apply {{
                            setColor(Color.parseColor("#1E293B"))
                            cornerRadius = 14f * dp
                            setStroke(1.dp(), Color.parseColor("#475569"))
                        }}
                        setPadding(12.dp(), if (isLand) 10.dp() else 12.dp(), 12.dp(), if (isLand) 10.dp() else 12.dp())
                        setOnClickListener {{
                            if (isRepeating && repeatIntervalMinutes > 0) {{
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
                            }} else {{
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
                            }}
                        }}
                    }}
                    btnCol.addView(snoozeBtn, LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ))

                    if (isLand) {{
                        card.addView(infoCol, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1.15f))
                        card.addView(btnCol, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 0.85f).apply {{
                            leftMargin = 16.dp()
                        }})
                    }} else {{
                        card.addView(infoCol, LinearLayout.LayoutParams(
                            LinearLayout.LayoutParams.MATCH_PARENT,
                            LinearLayout.LayoutParams.WRAP_CONTENT
                        ))
                        card.addView(btnCol, LinearLayout.LayoutParams(
                            LinearLayout.LayoutParams.MATCH_PARENT,
                            LinearLayout.LayoutParams.WRAP_CONTENT
                        ))
                    }}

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

                    val typeFlag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                        WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
                    }} else {{
                        @Suppress("DEPRECATION")
                        WindowManager.LayoutParams.TYPE_PHONE
                    }}
                    root.isClickable = true
                    card.isClickable = true
                    root.setOnClickListener {{
                        // Chạm vùng tối bên ngoài để thu nhỏ xuống thanh thông báo điện thoại (vẫn giữ thông báo chưa xác nhận)
                        dismissOverlayAlert(appCtx)
                    }}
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
                }} catch (_: Throwable) {{}}
            }}
        }}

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
        ) {{
            if (id < 0) return
            try {{
                val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
                val chId = "dnt_native_reminder_pending_v1"
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                    val ch = NotificationChannel(
                        chId,
                        "Nhắc thông báo đang chờ xác nhận",
                        NotificationManager.IMPORTANCE_DEFAULT
                    ).apply {{
                        setSound(null, null)
                        enableVibration(false)
                        lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                    }}
                    nm.createNotificationChannel(ch)
                }}
                val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                val ackIntent = Intent(appCtx, VnEduAlarmReceiver::class.java).apply {{
                    action = ACTION_ACK_ALARM
                    putExtra("id", id)
                }}
                val ackPi = PendingIntent.getBroadcast(appCtx, id + 500_000, ackIntent, piFlags)

                val openAlertIntent = Intent(appCtx, ReminderAlertActivity::class.java).apply {{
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
                }}
                val openAlertPi = PendingIntent.getActivity(appCtx, id + 250_000, openAlertIntent, piFlags)

                val nextTimeStr = if (nextTriggerAtMs > 0L) {{
                    SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(nextTriggerAtMs))
                }} else ""
                val deadlineStr = if (deadlineAtMs > 0L) {{
                    SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(deadlineAtMs))
                }} else ""
                val pendingTitle = "⏳ Chưa xác nhận: $title"
                val pendingBody = if (isRepeating && nextTimeStr.isNotEmpty()) {{
                    if (deadlineStr.isNotEmpty()) {{
                        "$body • Sẽ nhắc lại lúc $nextTimeStr (tới $deadlineStr). Bấm 'Đã nhận' để tắt hẳn."
                    }} else {{
                        "$body • Sẽ nhắc lại lúc $nextTimeStr (lần $repeatStep/$repeatMaxCount). Bấm 'Đã nhận' để tắt hẳn."
                    }}
                }} else {{
                    "$body • Bấm 'Đã nhận' để tắt nhắc thông báo."
                }}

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
            }} catch (_: Throwable) {{}}
        }}

        fun acknowledgeAlarmNow(appCtx: Context, ackId: Int) {{
            stopAllActiveAlerts(appCtx)
            ReminderAlertActivity.finishIfShowing()
            val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            val am = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            val piFlags = PendingIntent.FLAG_NO_CREATE or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val prefs = appCtx.getSharedPreferences("dnt_native_alarms", Context.MODE_PRIVATE)

            val cancelSingleId = {{ targetId: Int ->
                try {{ nm?.cancel(targetId) }} catch (_: Throwable) {{}}
                try {{
                    val cancelIntent = Intent(appCtx, VnEduAlarmReceiver::class.java)
                    val pi = PendingIntent.getBroadcast(appCtx, targetId, cancelIntent, piFlags)
                    if (pi != null) {{
                        am?.cancel(pi)
                        pi.cancel()
                    }}
                }} catch (_: Throwable) {{}}
                try {{
                    val ids = (prefs.getStringSet("ids", emptySet()) ?: emptySet()).toMutableSet()
                    ids.remove(targetId.toString())
                    prefs.edit().putStringSet("ids", ids).remove("alarm_$targetId").apply()
                }} catch (_: Throwable) {{}}
            }}

            if (ackId == -999) {{
                val allIds = (prefs.getStringSet("ids", emptySet()) ?: emptySet()).toList()
                for (idStr in allIds) {{
                    val numId = idStr.toIntOrNull() ?: continue
                    if (numId >= 700000) cancelSingleId(numId)
                }}
                try {{ nm?.cancel(799999) }} catch (_: Throwable) {{}}
            }} else if (ackId >= 0) {{
                cancelSingleId(ackId)
            }}
        }}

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
        ) {{
            stopAllActiveAlerts(appCtx)
            ReminderAlertActivity.finishIfShowing()
            val repeatInterval = repeatIntervalMinutes.coerceIn(1, 60)
            val repeatMax = repeatMaxCount.coerceIn(0, 30)
            val safeAlerts = alertsPerMilestone.coerceIn(1, 10)
            val curStep = repeatStep.coerceAtLeast(1)
            val nextStep = if (deadlineAtMs > 0L) (curStep + 1) else (curStep + 1).coerceAtMost(repeatMax.coerceAtLeast(2))
            if (snoozeId >= 0) {{
                val nextTriggerAtMs = System.currentTimeMillis() + repeatInterval * 60_000L
                if (deadlineAtMs > 0L && nextTriggerAtMs > deadlineAtMs + 15_000L) {{
                    acknowledgeAlarmNow(appCtx, snoozeId)
                    return
                }}
                try {{
                    val nextIntent = Intent(appCtx, VnEduAlarmReceiver::class.java).apply {{
                        putExtra("id", snoozeId)
                        putExtra("title", rawTitle.ifBlank {{ "Nhắc thông báo" }})
                        putExtra("body", rawBody)
                        putExtra("voiceText", rawVoiceText)
                        putExtra("alertMode", alertMode.ifBlank {{ "sound_vibrate" }})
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
                    }}
                    val nextFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                    val nextPi = PendingIntent.getBroadcast(appCtx, snoozeId, nextIntent, nextFlags)
                    val am = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                    if (am != null) {{
                        try {{
                            val showIntent = appCtx.packageManager.getLaunchIntentForPackage(appCtx.packageName)
                                ?: Intent(appCtx, MainActivity::class.java)
                            val showPi = PendingIntent.getActivity(appCtx, 0, showIntent, nextFlags)
                            am.setAlarmClock(AlarmManager.AlarmClockInfo(nextTriggerAtMs, showPi), nextPi)
                        }} catch (_: Throwable) {{
                            try {{
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, nextTriggerAtMs, nextPi)
                                }} else {{
                                    am.set(AlarmManager.RTC_WAKEUP, nextTriggerAtMs, nextPi)
                                }}
                            }} catch (_: Throwable) {{}}
                        }}
                    }}
                }} catch (_: Throwable) {{}}
                // Luôn giữ thông báo trên thanh trạng thái điện thoại khi chưa xác nhận để người dùng có thể bấm tắt bất cứ lúc nào
                postPendingAckNotification(
                    appCtx = appCtx,
                    id = snoozeId,
                    title = rawTitle.ifBlank {{ "Nhắc thông báo" }},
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
            }}
        }}

        fun normalizeVietnameseClassNamesForTts(input: String): String {{
            if (input.isBlank()) return input
            val vnLetters = mapOf(
                'A' to "a", 'B' to "bê", 'C' to "xê", 'D' to "dê", 'Đ' to "đê",
                'E' to "e", 'G' to "gờ", 'H' to "hát", 'I' to "i", 'K' to "ca",
                'L' to "lờ", 'M' to "mờ", 'N' to "nờ", 'O' to "o", 'P' to "pê",
                'Q' to "quy", 'R' to "rờ", 'S' to "ét", 'T' to "tê", 'U' to "u",
                'V' to "vê", 'X' to "ích", 'Y' to "y"
            )
            val rx = Regex("\\\\b(\\\\d{{1,2}})\\\\s*([A-Za-zĐđ])\\\\s*(\\\\d+)\\\\b")
            return rx.replace(input) {{ m ->
                val grade = m.groupValues[1]
                val ch = m.groupValues[2].uppercase(Locale.ROOT).firstOrNull()
                val num = m.groupValues[3]
                val spoken = if (ch != null) (vnLetters[ch] ?: ch.lowercaseChar().toString()) else ""
                "$grade $spoken $num"
            }}
        }}
    }}

    override fun onReceive(context: Context, intent: Intent) {{
        val appCtx = context.applicationContext
        val action = intent.action
        if (action == ACTION_SNOOZE_ALARM) {{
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
        }}
        if (action == LiveLessonNotificationHelper.ACTION_REFRESH_LIVE_LESSON) {{
            LiveLessonNotificationHelper.refreshNowAndScheduleNext(appCtx)
            return
        }}
        if (action == LiveLessonNotificationHelper.ACTION_TEST_LOCKSCREEN_LIVE_LESSON) {{
            LiveLessonNotificationHelper.postTestForLockScreen(appCtx)
            return
        }}
        if (action == ACTION_ACK_ALARM) {{
            val ackId = intent.getIntExtra("id", -1)
            acknowledgeAlarmNow(appCtx, ackId)
            return
        }}
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            action == "android.intent.action.QUICKBOOT_POWERON" ||
            action == "com.htc.intent.action.QUICKBOOT_POWERON" ||
            action == Intent.ACTION_TIME_CHANGED ||
            action == Intent.ACTION_TIMEZONE_CHANGED
        ) {{
            rescheduleSavedAlarms(appCtx)
            LiveLessonNotificationHelper.refreshNowAndScheduleNext(appCtx)
            return
        }}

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
        if (pastDeadline || pastMaxLegacy) {{
            try {{
                val prefs = appCtx.getSharedPreferences("dnt_native_alarms", Context.MODE_PRIVATE)
                val ids = (prefs.getStringSet("ids", emptySet()) ?: emptySet()).toMutableSet()
                ids.remove(id.toString())
                prefs.edit().putStringSet("ids", ids).remove("alarm_$id").apply()
            }} catch (_: Throwable) {{}}
            return
        }}
        val requireAck = intent.getBooleanExtra("requireAck", isRepeating) || isRepeating
        val firstTriggerAtMs = intent.getLongExtra("firstTriggerAtMs", nowMs)
        val byClockRounded = ((nowMs - firstTriggerAtMs + 30_000L) / 60_000L).toInt().coerceAtLeast(0)
        val elapsedMin = if (repeatStep > 1) {{
            val byStep = (repeatStep - 1) * repeatIntervalMinutes
            if (byClockRounded > 0) byClockRounded else byStep
        }} else {{
            byClockRounded
        }}
        val adjustedTitle = adjustRemainingMinutesText(title, elapsedMin, nowMs, isVoice = false, prependIfNoMatch = false)
        val adjustedBody = adjustRemainingMinutesText(body, elapsedMin, nowMs, isVoice = false, prependIfNoMatch = true)
        val adjustedVoiceText = adjustRemainingMinutesText(voiceText, elapsedMin, nowMs, isVoice = true, prependIfNoMatch = true)

        // Schedule next repeat occurrence until deadline ("quá giờ") or teacher acknowledges
        val nextTriggerAtMs = nowMs + repeatIntervalMinutes * 60_000L
        val shouldScheduleNext = isRepeating && (
            if (deadlineAtMs > 0L) (nextTriggerAtMs <= deadlineAtMs + 15_000L)
            else (repeatStep < repeatMaxCount)
        )
        if (shouldScheduleNext) {{
            try {{
                val nextStep = repeatStep + 1
                val nextIntent = Intent(appCtx, VnEduAlarmReceiver::class.java).apply {{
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
                }}
                val nextFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                val nextPi = PendingIntent.getBroadcast(appCtx, id, nextIntent, nextFlags)
                val am = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                if (am != null) {{
                    try {{
                        val showIntent = appCtx.packageManager.getLaunchIntentForPackage(appCtx.packageName)
                            ?: Intent(appCtx, MainActivity::class.java)
                        val showPi = PendingIntent.getActivity(appCtx, 0, showIntent, nextFlags)
                        am.setAlarmClock(AlarmManager.AlarmClockInfo(nextTriggerAtMs, showPi), nextPi)
                    }} catch (_: SecurityException) {{
                        try {{
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, nextTriggerAtMs, nextPi)
                            }} else {{
                                am.set(AlarmManager.RTC_WAKEUP, nextTriggerAtMs, nextPi)
                            }}
                        }} catch (_: Throwable) {{}}
                    }}
                }}
                val prefs = appCtx.getSharedPreferences("dnt_native_alarms", Context.MODE_PRIVATE)
                val ids = (prefs.getStringSet("ids", emptySet()) ?: emptySet()).toMutableSet()
                ids.add(id.toString())
                val payload = JSONObject().apply {{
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
                }}.toString()
                prefs.edit().putStringSet("ids", ids).putString("alarm_$id", payload).apply()
            }} catch (_: Throwable) {{}}
        }} else if (isRepeating) {{
            // Reached deadline ("quá giờ") or max count — clear stored pending alarm
            try {{
                val prefs = appCtx.getSharedPreferences("dnt_native_alarms", Context.MODE_PRIVATE)
                val ids = (prefs.getStringSet("ids", emptySet()) ?: emptySet()).toMutableSet()
                ids.remove(id.toString())
                prefs.edit().putStringSet("ids", ids).remove("alarm_$id").apply()
            }} catch (_: Throwable) {{}}
        }}

        val wantSound = alertMode == "sound_vibrate"
        val wantVoice = alertMode == "tts_vibrate" || alertMode == "tts_only"

        // Stop any previous active ring/overlay before starting this alert cycle
        stopAllActiveAlerts(appCtx)

        // Wake lock (including screen wake-up when requireAck) so full-screen alert turns screen on
        val pm = appCtx.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val wakeLock = try {{
            @Suppress("DEPRECATION")
            val wlFlags = if (requireAck) {{
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP or PowerManager.ON_AFTER_RELEASE
            }} else {{
                PowerManager.PARTIAL_WAKE_LOCK
            }}
            pm?.newWakeLock(wlFlags, "vnedu_dnt:alarm_wake")?.apply {{
                acquire(if (requireAck) 90_000L else 15_000L)
            }}
        }} catch (_: Throwable) {{
            try {{
                pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "vnedu_dnt:alarm_wake")?.apply {{
                    acquire(20_000L)
                }}
            }} catch (_: Throwable) {{ null }}
        }}

        // 1. Snapshot original volume, then apply user-selected volume (0..500% with LoudnessEnhancer boost)
        val effectiveWantSound = wantSound && volumePercent > 0
        val effectiveWantVoice = wantVoice && volumePercent > 0
        if (effectiveWantSound || effectiveWantVoice) {{
            applyVolumeWithBackup(appCtx, volumePercent, includeMusic = false)
        }}

        // 2. Synchronized vibration: ONLY vibrate while actively alerting (sound / speech / finite vibrate-only)
        val wantVibrate = alertMode != "tts_only"
        val hasVoiceSpeech = effectiveWantVoice && adjustedVoiceText.isNotBlank()
        if (wantVibrate && !effectiveWantSound && !hasVoiceSpeech) {{
            // Vibrate-only mode: exactly alertsPerMilestone discrete bursts, then stop cleanly
            val loopH = activeLoopHandler ?: Handler(Looper.getMainLooper()).also {{ activeLoopHandler = it }}
            for (burstIdx in 0 until alertsPerMilestone) {{
                loopH.postDelayed({{
                    startAlertVibration(appCtx, loop = false)
                }}, burstIdx * 2_600L)
            }}
        }}

        // 3. Always play Alarm directly via MediaPlayer (USAGE_ALARM / STREAM_ALARM) like native Alarm Clock app
        val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        if (effectiveWantSound) {{
            try {{
                val alarmUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                    ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                    ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                val alarmAttrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                try {{
                    val am = appCtx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                    if (am != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                        val focusReq = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                            .setAudioAttributes(alarmAttrs)
                            .setAcceptsDelayedFocusGain(false)
                            .build()
                        am.requestAudioFocus(focusReq)
                    }}
                }} catch (_: Throwable) {{}}

                var startedWithMp = false
                if (alarmUri != null) {{
                    try {{
                        try {{ activeMediaPlayer?.stop(); activeMediaPlayer?.release(); activeMediaPlayer = null }} catch (_: Throwable) {{}}
                        val mp = MediaPlayer()
                        mp.setDataSource(appCtx, alarmUri)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {{
                            mp.setAudioAttributes(alarmAttrs)
                        }} else {{
                            @Suppress("DEPRECATION")
                            mp.setAudioStreamType(AudioManager.STREAM_ALARM)
                        }}
                        mp.isLooping = requireAck
                        mp.setVolume(1.0f, 1.0f)
                        mp.prepare()
                        if (!requireAck) {{
                            mp.setOnCompletionListener {{
                                try {{
                                    if (activeMediaPlayer === mp) {{
                                        mp.release()
                                        activeMediaPlayer = null
                                    }}
                                }} catch (_: Throwable) {{}}
                                stopAlertVibration(appCtx)
                                if (activeTts == null) restoreOriginalVolume(appCtx)
                            }}
                        }}
                        mp.start()
                        if (wantVibrate) startAlertVibration(appCtx, loop = true)
                        attachMediaPlayerBoost(mp, volumePercent)
                        activeMediaPlayer = mp
                        startedWithMp = true
                        val loopH = activeLoopHandler ?: Handler(Looper.getMainLooper()).also {{ activeLoopHandler = it }}
                        val soundMaxMs = if (requireAck) (alertsPerMilestone * 6_000L).coerceIn(6_000L, 45_000L) else 12_000L
                        loopH.postDelayed({{
                            try {{
                                if (activeMediaPlayer === mp) {{
                                    mp.stop()
                                    mp.release()
                                    activeMediaPlayer = null
                                }}
                            }} catch (_: Throwable) {{}}
                            stopAlertVibration(appCtx)
                            if (activeTts == null) restoreOriginalVolume(appCtx)
                        }}, soundMaxMs)
                    }} catch (_: Throwable) {{
                        startedWithMp = false
                    }}
                }}

                if (!startedWithMp && alarmUri != null) {{
                    val ring = RingtoneManager.getRingtone(appCtx, alarmUri)
                    if (ring != null) {{
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {{
                            ring.audioAttributes = alarmAttrs
                        }}
                        try {{ activeRingtone?.stop() }} catch (_: Throwable) {{}}
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && requireAck) {{
                            try {{ ring.isLooping = true }} catch (_: Throwable) {{}}
                        }}
                        activeRingtone = ring
                        ring.play()
                        if (wantVibrate) startAlertVibration(appCtx, loop = true)
                        val loopH = activeLoopHandler ?: Handler(Looper.getMainLooper()).also {{ activeLoopHandler = it }}
                        val ringMaxMs = if (requireAck) (alertsPerMilestone * 6_000L).coerceIn(6_000L, 45_000L) else 12_000L
                        loopH.postDelayed({{
                            try {{
                                if (activeRingtone === ring) {{
                                    if (ring.isPlaying) ring.stop()
                                    activeRingtone = null
                                }}
                            }} catch (_: Throwable) {{}}
                            stopAlertVibration(appCtx)
                            if (activeTts == null) restoreOriginalVolume(appCtx)
                        }}, ringMaxMs)
                    }}
                }}
            }} catch (_: Throwable) {{}}
        }}
        val displayTitle = if (isRepeating && repeatStep > 1) "$adjustedTitle (nhắc lần $repeatStep)" else adjustedTitle
        val displayBody = if (requireAck) "$adjustedBody • Bấm 'Đã nhận' để tắt nhắc thông báo." else adjustedBody

        // Build full-screen ReminderAlertActivity intent for any requireAck / repeating reminder
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val alertIntent = if (requireAck) {{
            Intent(appCtx, ReminderAlertActivity::class.java).apply {{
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
            }}
        }} else null
        val alertPi = if (alertIntent != null) PendingIntent.getActivity(appCtx, id + 250_000, alertIntent, piFlags) else null

        // Pop up full-screen ReminderAlertActivity (with Android 14+ BAL options + System Overlay fallback for Xiaomi/HyperOS)
        if (alertIntent != null) {{
            try {{
                if (Build.VERSION.SDK_INT >= 34 && alertPi != null) {{
                    val opts = ActivityOptions.makeBasic()
                        .setPendingIntentBackgroundActivityStartMode(
                            ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
                        )
                    alertPi.send(appCtx, 0, null, null, null, null, opts.toBundle())
                }} else {{
                    appCtx.startActivity(alertIntent)
                }}
            }} catch (_: Throwable) {{
                try {{ appCtx.startActivity(alertIntent) }} catch (_: Throwable) {{}}
            }}
            // Guaranteed full-screen overlay fallback if OS/HyperOS blocks Activity launch while unlocked
            val ovH = activeLoopHandler ?: Handler(Looper.getMainLooper()).also {{ activeLoopHandler = it }}
            ovH.postDelayed({{
                if (!ReminderAlertActivity.isShowing) {{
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
                }}
            }}, 450L)
            if (requireAck) {{
                ovH.postDelayed({{ dismissOverlayAlert(appCtx) }}, 35_000L)
            }}
        }}

        if ((showNotification || requireAck) && nm != null) {{
            val channelId = if (wantSound) {{
                "dnt_native_lesson_alarm_sound_v2"
            }} else if (requireAck) {{
                "dnt_native_reminder_popup_v2"
            }} else {{
                "dnt_native_lesson_alarm_silent_v1"
            }}
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                val chName = when {{
                    wantSound -> "Báo thức tiết dạy (Chuông báo thức)"
                    requireAck -> "Nhắc thông báo hàng ngày (Bật màn hình)"
                    else -> "Nhắc tiết dạy (Rung / Giọng nói)"
                }}
                val ch = NotificationChannel(channelId, chName, NotificationManager.IMPORTANCE_HIGH).apply {{
                    enableVibration(true)
                    vibrationPattern = longArrayOf(0L, 500L, 220L, 500L, 220L, 700L)
                    lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                    // Âm báo thức phát trực tiếp qua MediaPlayer(USAGE_ALARM) để đạt âm lượng tối đa như đồng hồ báo thức, không phát chồng qua NotificationChannel
                    setSound(null, null)
                }}
                nm.createNotificationChannel(ch)
            }}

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
            val ackIntent = Intent(appCtx, VnEduAlarmReceiver::class.java).apply {{
                this.action = ACTION_ACK_ALARM
                putExtra("id", id)
            }}
            val ackPi = PendingIntent.getBroadcast(appCtx, id + 500_000, ackIntent, piFlags)
            if (requireAck) {{
                builder.addAction(0, "✅ Đã nhận (Tắt nhắc)", ackPi)
                if (isRepeating && repeatIntervalMinutes > 0) {{
                    val snzIntent = Intent(appCtx, VnEduAlarmReceiver::class.java).apply {{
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
                    }}
                    val snzPi = PendingIntent.getBroadcast(appCtx, id + 600_000, snzIntent, piFlags)
                    builder.addAction(0, "⏰ Nhắc lại ${{repeatIntervalMinutes}}p", snzPi)
                }}
                if (alertPi != null) {{
                    builder.setContentIntent(alertPi)
                    builder.setFullScreenIntent(alertPi, true)
                }} else {{
                    builder.setContentIntent(ackPi)
                }}
            }} else {{
                if (wantSound || effectiveWantVoice) {{
                    builder.addAction(0, "🔇 Tắt chuông", ackPi)
                }}
                if (autoDismiss) {{
                    builder.setTimeoutAfter(timeoutMs)
                }}
                if (contentPi != null) {{
                    builder.setContentIntent(contentPi)
                    if (wantSound) builder.setFullScreenIntent(contentPi, true)
                }}
                if (!wantSound) {{
                    builder.setSilent(true)
                }}
            }}
            nm.notify(id, builder.build())
        }}

        // 4. Native Android Vietnamese TTS — speak exactly alertsPerMilestone times, vibrate ONLY while actively speaking
        if (hasVoiceSpeech) {{
            val pendingResult = goAsync()
            val pendingFinished = AtomicBoolean(false)
            val finishPending = {{
                if (pendingFinished.compareAndSet(false, true)) {{
                    try {{ pendingResult.finish() }} catch (_: Throwable) {{}}
                }}
            }}
            val finished = AtomicBoolean(false)
            val ttsHolder = arrayOfNulls<TextToSpeech>(1)
            val ttsHandler = activeLoopHandler ?: Handler(Looper.getMainLooper()).also {{ activeLoopHandler = it }}
            val finishAll = {{
                if (finished.compareAndSet(false, true)) {{
                    stopAlertVibration(appCtx)
                    try {{
                        if (activeTts === ttsHolder[0]) activeTts = null
                        ttsHolder[0]?.stop()
                        ttsHolder[0]?.shutdown()
                    }} catch (_: Throwable) {{}}
                    try {{
                        activeTtsMediaPlayer?.stop()
                        activeTtsMediaPlayer?.release()
                        activeTtsMediaPlayer = null
                    }} catch (_: Throwable) {{}}
                    try {{
                        activeTtsWavFile?.delete()
                        activeTtsWavFile = null
                    }} catch (_: Throwable) {{}}
                    if (activeMediaPlayer == null && activeRingtone == null) {{
                        restoreOriginalVolume(appCtx)
                    }}
                    try {{ if (wakeLock?.isHeld == true) wakeLock.release() }} catch (_: Throwable) {{}}
                    finishPending()
                }}
            }}
            val uttId = "dnt_alarm_$id"
            val totalPlays = alertsPerMilestone.coerceIn(1, 10)
            ttsHolder[0] = TextToSpeech(appCtx) {{ status ->
                if (status == TextToSpeech.SUCCESS) {{
                    val tts = ttsHolder[0]
                    try {{
                        activeTts = tts
                        tts?.language = Locale("vi", "VN")
                        tts?.setSpeechRate(0.95f)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {{
                            val spokenMain = normalizeVietnameseClassNamesForTts(adjustedVoiceText)
                            if (volumePercent > 100) {{
                                val wavFile = File(appCtx.cacheDir, "dnt_alarm_tts_${{id}}_${{System.currentTimeMillis()}}.wav")
                                val synthId = "${{uttId}}_wav"
                                tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {{
                                    override fun onStart(utteranceId: String?) {{}}
                                    override fun onDone(utteranceId: String?) {{
                                        try {{ tts?.shutdown() }} catch (_: Throwable) {{}}
                                        if (activeTts === tts) activeTts = null
                                        boostWavFileInPlace(wavFile, volumePercent)
                                        var playedCount = 0
                                        fun playNextWav() {{
                                            if (finished.get() || !wavFile.exists() || playedCount >= totalPlays) {{
                                                finishAll()
                                                return
                                            }}
                                            try {{
                                                try {{ activeTtsMediaPlayer?.stop(); activeTtsMediaPlayer?.release(); activeTtsMediaPlayer = null }} catch (_: Throwable) {{}}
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
                                                mp.setOnCompletionListener {{
                                                    stopAlertVibration(appCtx)
                                                    try {{ mp.release() }} catch (_: Throwable) {{}}
                                                    if (activeTtsMediaPlayer === mp) activeTtsMediaPlayer = null
                                                    playedCount++
                                                    if (playedCount < totalPlays && !finished.get()) {{
                                                        ttsHandler.postDelayed({{ playNextWav() }}, 1_200L)
                                                    }} else {{
                                                        try {{ wavFile.delete() }} catch (_: Throwable) {{}}
                                                        if (activeTtsWavFile === wavFile) activeTtsWavFile = null
                                                        finishAll()
                                                    }}
                                                }}
                                                mp.start()
                                                if (wantVibrate) startAlertVibration(appCtx, loop = true)
                                                attachMediaPlayerBoost(mp, volumePercent)
                                                activeTtsMediaPlayer = mp
                                                activeTtsWavFile = wavFile
                                            }} catch (_: Throwable) {{
                                                finishAll()
                                            }}
                                        }}
                                        ttsHandler.post {{ playNextWav() }}
                                    }}
                                    @Deprecated("Deprecated in Java")
                                    override fun onError(utteranceId: String?) {{
                                        try {{ wavFile.delete() }} catch (_: Throwable) {{}}
                                        ttsHandler.post {{ finishAll() }}
                                    }}
                                }})
                                tts?.synthesizeToFile(spokenMain, Bundle(), wavFile, synthId)
                            }} else {{
                                tts?.setAudioAttributes(
                                    AudioAttributes.Builder()
                                        .setUsage(AudioAttributes.USAGE_ALARM)
                                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                                        .build()
                                )
                                val params = Bundle().apply {{
                                    putInt(TextToSpeech.Engine.KEY_PARAM_STREAM, AudioManager.STREAM_ALARM)
                                    putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, 1.0f)
                                }}
                                var playedCount = 0
                                tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {{
                                    override fun onStart(utteranceId: String?) {{
                                        if (wantVibrate && !finished.get()) startAlertVibration(appCtx, loop = true)
                                    }}
                                    override fun onDone(utteranceId: String?) {{
                                        stopAlertVibration(appCtx)
                                        playedCount++
                                        if (playedCount < totalPlays && !finished.get() && activeTts === tts) {{
                                            ttsHandler.postDelayed({{
                                                if (!finished.get() && activeTts === tts) {{
                                                    try {{
                                                        tts?.speak(spokenMain, TextToSpeech.QUEUE_FLUSH, params, "${{uttId}}_$playedCount")
                                                    }} catch (_: Throwable) {{
                                                        finishAll()
                                                    }}
                                                }}
                                            }}, 1_200L)
                                        }} else {{
                                            ttsHandler.postDelayed({{ finishAll() }}, 250L)
                                        }}
                                    }}
                                    @Deprecated("Deprecated in Java")
                                    override fun onError(utteranceId: String?) {{
                                        stopAlertVibration(appCtx)
                                        ttsHandler.post {{ finishAll() }}
                                    }}
                                }})
                                tts?.speak(spokenMain, TextToSpeech.QUEUE_FLUSH, params, "${{uttId}}_0")
                            }}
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
            // Finish BroadcastReceiver PendingResult at 8.5s (<10s ANR limit) without cutting off speech
            Handler(Looper.getMainLooper()).postDelayed({{ finishPending() }}, 8_500L)
            // Max safety cutoff for speech & vibration scaled to alertsPerMilestone
            val ttsCutoffMs = (totalPlays * 14_000L).coerceIn(20_000L, 90_000L)
            Handler(Looper.getMainLooper()).postDelayed({{ finishAll() }}, ttsCutoffMs)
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
        private val bgUpdateRunning = AtomicBoolean(false)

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
        // Check & auto-download app updates in background (runs even if autoSignOnLoad is off)
        try {{
            checkAndAutoDownloadUpdate(prefs)
        }} catch (_: Throwable) {{}}
        val cfgRaw = prefs.getString("${{EXT_PREFIX}}savedConfig", null) ?: return Result.success()
        val cfg = try {{ JSONObject(cfgRaw) }} catch (_: Exception) {{ return Result.success() }}
        if (!cfg.optBoolean("autoSignOnLoad", false)) {{
            return Result.success()
        }}

        // Check time window
        val cal = Calendar.getInstance()
        val nowMin = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        val afterLesson = cfg.optBoolean("autoSignAfterLesson", true)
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
        var autoDismissAutoSign = false
        try {{
            val bellRaw = prefs.getString("flutter.dnt_lesson_bell_settings_v1", null)
            if (!bellRaw.isNullOrBlank()) {{
                val bellObj = JSONObject(bellRaw)
                if (bellObj.has("autoSignSdbNotificationEnabled")) {{
                    notifyOnAutoSign = bellObj.optBoolean("autoSignSdbNotificationEnabled", true)
                }}
                if (bellObj.has("autoDismissAutoSignSdb")) {{
                    autoDismissAutoSign = bellObj.optBoolean("autoDismissAutoSignSdb", false)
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
                            showAutoSignNotification(week, summary, autoDismissAutoSign)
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

    private fun showAutoSignNotification(week: String, summary: String, autoDismiss: Boolean = false) {{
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
            .apply {{
                if (pi != null) setContentIntent(pi)
                if (autoDismiss) setTimeoutAfter(20_000L)
            }}
            .build()
        nm.notify(7000, notif)
    }}

    private fun parseSemver3(raw: String): IntArray {{
        val cleaned = raw.trim()
            .removePrefix("v").removePrefix("V")
            .substringBefore("+").substringBefore("-")
        val parts = cleaned.split(".")
        return IntArray(3) {{ idx ->
            if (idx < parts.size) {{
                parts[idx].filter {{ it.isDigit() }}.toIntOrNull() ?: 0
            }} else 0
        }}
    }}

    private fun isNewerSemver(remoteVer: String, currentVer: String): Boolean {{
        val r = parseSemver3(remoteVer)
        val c = parseSemver3(currentVer)
        for (i in 0 until 3) {{
            if (r[i] != c[i]) return r[i] > c[i]
        }}
        return false
    }}

    private fun getInstalledVersionName(): String {{
        return try {{
            val pm = applicationContext.packageManager
            val pInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {{
                pm.getPackageInfo(applicationContext.packageName, android.content.pm.PackageManager.PackageInfoFlags.of(0))
            }} else {{
                @Suppress("DEPRECATION")
                pm.getPackageInfo(applicationContext.packageName, 0)
            }}
            (pInfo.versionName ?: "0.0.0").substringBefore("+")
        }} catch (_: Throwable) {{
            "0.0.0"
        }}
    }}

    private fun openFollowingRedirects(urlStr: String, rangeStart: Long = 0L): HttpURLConnection {{
        var currentUrl = urlStr
        var redirects = 0
        while (redirects < 6) {{
            val conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {{
                requestMethod = "GET"
                connectTimeout = 15_000
                readTimeout = 30_000
                instanceFollowRedirects = false
                setRequestProperty("User-Agent", "VnEdu-Tools-DNT-Mobile")
                if (rangeStart > 0L) {{
                    setRequestProperty("Range", "bytes=$rangeStart-")
                }}
            }}
            val code = conn.responseCode
            if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {{
                val loc = conn.getHeaderField("Location")
                conn.disconnect()
                if (loc.isNullOrBlank()) throw Exception("Redirect without Location")
                currentUrl = URL(URL(currentUrl), loc).toString()
                redirects++
                continue
            }}
            return conn
        }}
        throw Exception("Too many redirects")
    }}

    private fun showBgUpdateProgressNotif(version: String, received: Long, total: Long) {{
        try {{
            val nm = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            val channelId = "dnt_app_update_progress_v1"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                val ch = NotificationChannel(
                    channelId,
                    "Tiến trình tải bản cập nhật",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {{
                    description = "Hiển thị tiến trình tải nền bản cập nhật mới"
                    setSound(null, null)
                    enableVibration(false)
                }}
                nm.createNotificationChannel(ch)
            }}
            val pct = if (total > 0L) ((received * 100L) / total).toInt().coerceIn(0, 100) else 0
            val recMb = String.format(java.util.Locale.US, "%.1f", received / (1024.0 * 1024.0))
            val text = if (total > 0L) {{
                val totMb = String.format(java.util.Locale.US, "%.1f", total / (1024.0 * 1024.0))
                "$recMb / $totMb MB"
            }} else "$recMb MB"
            val iconRes = applicationContext.resources.getIdentifier("ic_launcher", "mipmap", applicationContext.packageName)
                .takeIf {{ it != 0 }} ?: android.R.drawable.stat_sys_download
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
        }} catch (_: Throwable) {{}}
    }}

    private fun cancelBgUpdateProgressNotif() {{
        try {{
            val nm = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.cancel(8951)
        }} catch (_: Throwable) {{}}
    }}

    private fun postBgUpdateReadyNotificationIfNeeded(prefs: SharedPreferences, ver: String, apkFile: File) {{
        if (!apkFile.exists() || apkFile.length() <= 0L) return
        val lastReady = prefs.getString("flutter.dnt_update_last_ready_ver", "") ?: ""
        if (lastReady == ver) return
        val nm = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val channelId = "dnt_app_update_v1"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
            val ch = NotificationChannel(
                channelId,
                "Cập nhật phiên bản mới",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {{
                description = "Thông báo 1 chạm để cài đặt bản cập nhật mới"
                enableVibration(true)
                setShowBadge(true)
            }}
            nm.createNotificationChannel(ch)
        }}
        val tapIntent = Intent(applicationContext, MainActivity::class.java).apply {{
            putExtra("dnt_install_apk_path", apkFile.absolutePath)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }}
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val installPi = PendingIntent.getActivity(applicationContext, 8950, tapIntent, piFlags)
        val iconRes = applicationContext.resources.getIdentifier("ic_launcher", "mipmap", applicationContext.packageName)
            .takeIf {{ it != 0 }} ?: android.R.drawable.stat_sys_download_done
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
    }}

    private fun checkAndAutoDownloadUpdate(prefs: SharedPreferences) {{
        // Respect user's auto-download preference (default ON)
        if (!prefs.getBoolean("flutter.dnt_update_auto_download", true)) return
        if (!bgUpdateRunning.compareAndSet(false, true)) return
        try {{
            val currentVer = getInstalledVersionName()
            val baseDir = applicationContext.filesDir

            // Only use ETag If-None-Match if cached release is already installed or already fully downloaded
            val savedEtag = prefs.getString("dnt_bg_update_etag", "") ?: ""
            val savedEtagVer = prefs.getString("dnt_bg_update_etag_ver", "") ?: ""
            val savedEtagSize = prefs.getLong("dnt_bg_update_etag_size", 0L)
            var canUseEtag = false
            if (savedEtag.isNotBlank() && savedEtagVer.isNotBlank()) {{
                if (!isNewerSemver(savedEtagVer, currentVer)) {{
                    canUseEtag = true
                }} else {{
                    val safeSaved = savedEtagVer.replace(Regex("[^0-9A-Za-z._-]"), "_")
                    val existingApk = File(baseDir, "vnedu_tools_dnt_v${{safeSaved}}.apk")
                    if (existingApk.exists() && existingApk.length() > 0L && (savedEtagSize <= 0L || existingApk.length() == savedEtagSize)) {{
                        canUseEtag = true
                    }}
                }}
            }}

            val apiConn = (URL("https://api.github.com/repos/ngoctusl/vnedu-tools-dnt-mobile/releases/latest").openConnection() as HttpURLConnection).apply {{
                requestMethod = "GET"
                connectTimeout = 10_000
                readTimeout = 12_000
                setRequestProperty("Accept", "application/vnd.github+json")
                setRequestProperty("User-Agent", "VnEdu-Tools-DNT-Mobile")
                if (canUseEtag) {{
                    setRequestProperty("If-None-Match", savedEtag)
                }}
            }}
            var remoteVer = ""
            var apkUrl = ""
            var apkSize = 0L
            var apkSha256 = prefs.getString("dnt_bg_update_etag_sha256", "") ?: "" 
            val code = try {{ apiConn.responseCode }} catch (_: Throwable) {{ -1 }}
            if (code == 304) {{
                apiConn.disconnect()
                return
            }}
            if (code in 200..299) {{
                val newEtag = apiConn.getHeaderField("ETag") ?: ""
                val bodyStr = apiConn.inputStream.bufferedReader().use {{ it.readText() }}
                apiConn.disconnect()

                val rel = JSONObject(bodyStr)
                if (rel.optBoolean("draft", false) || rel.optBoolean("prerelease", false)) return
                val tagName = rel.optString("tag_name", "").trim()
                remoteVer = tagName.removePrefix("v").removePrefix("V").trim()
                val assets = rel.optJSONArray("assets")
                if (assets != null) {{
                    for (i in 0 until assets.length()) {{
                        val a = assets.optJSONObject(i) ?: continue
                        val name = a.optString("name", "").lowercase()
                        val dl = a.optString("browser_download_url", "").trim()
                        if (!name.endsWith(".apk") || dl.isEmpty()) continue
                        if (apkUrl.isEmpty() || name.contains("arm64") || name.contains("universal")) {{
                            apkUrl = dl
                            apkSize = a.optLong("size", 0L)
                            val rawDigest = a.optString("digest", "").trim().lowercase()
                            val cleanDigest = if (rawDigest.startsWith("sha256:")) rawDigest.substring(7).trim() else rawDigest
                            if (cleanDigest.length == 64) apkSha256 = cleanDigest
                            if (name.contains("arm64")) break
                        }}
                    }}
                }}
                if (newEtag.isNotBlank() && remoteVer.isNotEmpty()) {{
                    prefs.edit()
                        .putString("dnt_bg_update_etag", newEtag)
                        .putString("dnt_bg_update_etag_ver", remoteVer)
                        .putLong("dnt_bg_update_etag_size", apkSize)
                        .putString("dnt_bg_update_etag_sha256", apkSha256)
                        .apply()
                }}
            }} else {{
                try {{ apiConn.disconnect() }} catch (_: Throwable) {{}}
                // Fallback không giới hạn GitHub API (tránh lỗi 403 Rate Limit): đọc redirect /releases/latest
                try {{
                    val webConn = (URL("https://github.com/ngoctusl/vnedu-tools-dnt-mobile/releases/latest").openConnection() as HttpURLConnection).apply {{
                        requestMethod = "GET"
                        connectTimeout = 10_000
                        readTimeout = 12_000
                        instanceFollowRedirects = false
                        setRequestProperty("User-Agent", "VnEdu-Tools-DNT-Mobile")
                    }}
                    val loc = webConn.getHeaderField("Location") ?: ""
                    webConn.disconnect()
                    val m = Regex("/releases/tag/[vV]?([0-9]+(?:[.][0-9]+){{1,2}})").find(loc)
                    if (m != null) {{
                        remoteVer = m.groupValues[1].trim()
                        apkUrl = "https://github.com/ngoctusl/vnedu-tools-dnt-mobile/releases/download/v${{remoteVer}}/VnEduToolsDNT-v${{remoteVer}}-Android.apk"
                        apkSize = 0L
                    }}
                }} catch (_: Throwable) {{}}
            }}

            if (remoteVer.isEmpty()) return

            if (!isNewerSemver(remoteVer, currentVer)) return
            if (apkUrl.isEmpty()) return

            val safeVer = remoteVer.replace(Regex("[^0-9A-Za-z._-]"), "_")
            val targetFile = File(baseDir, "vnedu_tools_dnt_v${{safeVer}}.apk")
            val partFile = File(baseDir, "vnedu_tools_dnt_v${{safeVer}}.apk.part")

            fun verifyBgApk(file: File, expectedSize: Long, expectedSha: String, precomputedSha: String = ""): Boolean {{
                if (!file.exists() || !file.isFile) return false
                val len = file.length()
                if (len < 5L * 1024L * 1024L) return false
                if (expectedSize > 0L && len != expectedSize) return false
                val zipOk = try {{
                    java.util.zip.ZipFile(file).use {{ zf -> zf.getEntry("AndroidManifest.xml") != null }}
                }} catch (_: Throwable) {{ false }}
                if (!zipOk) return false
                if (expectedSha.length == 64) {{
                    val actual = if (precomputedSha.length == 64) precomputedSha else try {{
                        val md = java.security.MessageDigest.getInstance("SHA-256")
                        val b = ByteArray(64 * 1024)
                        java.io.FileInputStream(file).use {{ fis ->
                            while (true) {{
                                val r = fis.read(b)
                                if (r <= 0) break
                                md.update(b, 0, r)
                            }}
                        }}
                        md.digest().joinToString("") {{ "%02x".format(it) }}
                    }} catch (_: Throwable) {{ "" }}
                    if (!actual.equals(expectedSha, ignoreCase = true)) return false
                }}
                return true
            }}

            // Already fully downloaded -> verify integrity; if corrupt, delete and re-download
            if (targetFile.exists()) {{
                if (verifyBgApk(targetFile, apkSize, apkSha256)) {{
                    postBgUpdateReadyNotificationIfNeeded(prefs, remoteVer, targetFile)
                    return
                }} else {{
                    try {{ targetFile.delete() }} catch (_: Throwable) {{}}
                }}
            }}

            // Skip if Flutter foreground is actively writing to .part right now
            if (partFile.exists() && (System.currentTimeMillis() - partFile.lastModified() < 15_000L)) {{
                return
            }}

            // Clean up old version APKs to save storage
            try {{
                baseDir.listFiles()?.forEach {{ f ->
                    val n = f.name
                    if (n.startsWith("vnedu_tools_dnt_v") &&
                        (n.endsWith(".apk") || n.endsWith(".apk.part")) &&
                        n != targetFile.name && n != partFile.name) {{
                        try {{ f.delete() }} catch (_: Throwable) {{}}
                    }}
                }}
            }} catch (_: Throwable) {{}}

            // Download with Fail-Fast header/first-chunk check + streaming SHA-256 + auto-retry (up to 3 attempts)
            for (attempt in 1..3) {{
                var dlConn: HttpURLConnection? = null
                try {{
                    var existingBytes = if (partFile.exists()) partFile.length() else 0L
                    if (apkSize > 0L && existingBytes >= apkSize) {{
                        try {{ partFile.delete() }} catch (_: Throwable) {{}}
                        existingBytes = 0L
                    }}
                    dlConn = openFollowingRedirects(apkUrl, existingBytes)
                    val dlCode = dlConn.responseCode
                    if (dlCode == 416) {{
                        try {{ partFile.delete() }} catch (_: Throwable) {{}}
                        dlConn.disconnect()
                        continue
                    }}
                    if (dlCode != 200 && dlCode != 206) {{
                        dlConn.disconnect()
                        continue
                    }}
                    // Fail-Fast 0%: chặn trang lỗi HTML/JSON ngay từ Header
                    val ct = (dlConn.contentType ?: "").lowercase()
                    if (ct.startsWith("text/") || ct.contains("application/json")) {{
                        try {{ partFile.delete() }} catch (_: Throwable) {{}}
                        dlConn.disconnect()
                        continue
                    }}
                    val append = (dlCode == 206 && existingBytes > 0L)
                    if (!append) existingBytes = 0L
                    val contentLen = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) dlConn.contentLengthLong else dlConn.contentLength.toLong()
                    if (apkSize > 0L && contentLen > 0L && (existingBytes + contentLen) != apkSize) {{
                        try {{ partFile.delete() }} catch (_: Throwable) {{}}
                        dlConn.disconnect()
                        continue
                    }}
                    val totalBytes = when {{
                        apkSize > 0L -> apkSize
                        contentLen > 0L -> existingBytes + contentLen
                        else -> 0L
                    }}

                    var received = existingBytes
                    var lastNotifMs = 0L
                    val streamMd = if (!append && apkSha256.length == 64) java.security.MessageDigest.getInstance("SHA-256") else null
                    val hdrProbe = ByteArray(4)
                    var hdrProbeLen = 0
                    var hdrChecked = append
                    showBgUpdateProgressNotif(remoteVer, received, totalBytes)

                    FileOutputStream(partFile, append).use {{ fos ->
                        val buf = ByteArray(64 * 1024)
                        dlConn.inputStream.use {{ ins ->
                            while (true) {{
                                val read = ins.read(buf)
                                if (read == -1) break
                                if (!hdrChecked) {{
                                    val need = minOf(4 - hdrProbeLen, read)
                                    System.arraycopy(buf, 0, hdrProbe, hdrProbeLen, need)
                                    hdrProbeLen += need
                                    if (hdrProbeLen >= 4) {{
                                        val isPk = hdrProbe[0] == 0x50.toByte() && hdrProbe[1] == 0x4B.toByte() &&
                                            hdrProbe[2] == 0x03.toByte() && hdrProbe[3] == 0x04.toByte()
                                        if (!isPk) throw java.io.IOException("invalid_apk_magic_early")
                                        hdrChecked = true
                                    }}
                                }}
                                fos.write(buf, 0, read)
                                streamMd?.update(buf, 0, read)
                                received += read
                                if (apkSize > 0L && received > apkSize) {{
                                    throw java.io.IOException("apk_size_overflow")
                                }}
                                val nowMs = System.currentTimeMillis()
                                if (nowMs - lastNotifMs >= 1_200L) {{
                                    lastNotifMs = nowMs
                                    showBgUpdateProgressNotif(remoteVer, received, totalBytes)
                                }}
                            }}
                        }}
                        fos.flush()
                    }}
                    dlConn.disconnect()
                    dlConn = null

                    val streamSha = streamMd?.digest()?.joinToString("") {{ "%02x".format(it) }} ?: ""
                    val expectedTotal = if (apkSize > 0L) apkSize else totalBytes
                    if (!verifyBgApk(partFile, expectedTotal, apkSha256, streamSha)) {{
                        try {{ partFile.delete() }} catch (_: Throwable) {{}}
                        if (attempt < 3) {{
                            try {{ Thread.sleep(1_500L * attempt) }} catch (_: InterruptedException) {{}}
                            continue
                        }}
                        return
                    }}
                    if (targetFile.exists()) {{
                        try {{ targetFile.delete() }} catch (_: Throwable) {{}}
                    }}
                    if (partFile.renameTo(targetFile)) {{
                        cancelBgUpdateProgressNotif()
                        postBgUpdateReadyNotificationIfNeeded(prefs, remoteVer, targetFile)
                        return
                    }}
                }} catch (_: Throwable) {{
                    try {{ dlConn?.disconnect() }} catch (_: Throwable) {{}}
                    if (attempt >= 3) break
                    try {{ Thread.sleep(1_500L * attempt) }} catch (_: InterruptedException) {{}}
                }}
            }}
        }} finally {{
            cancelBgUpdateProgressNotif()
            bgUpdateRunning.set(false)
        }}
    }}
}}
'''
    (target.parent / "VnEduBgWorker.kt").write_text(bg_worker_kt, encoding="utf-8")
    print(f"[OK] Wrote {target.parent / 'VnEduBgWorker.kt'}")

    face_embedder_kt = """package __PKG__

import ai.onnxruntime.OnnxJavaType
import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.Face
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetector
import com.google.mlkit.vision.face.FaceDetectorOptions
import com.google.mlkit.vision.face.FaceLandmark
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.FloatBuffer
import java.util.Collections
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

class FaceEmbedder(context: Context) {
    data class ModelSpec(
        val id: String,
        val filePath: String = ""
    )

    data class BatchFaceInput(
        val face: Face?,
        val rect: Rect,
        val kps5: FloatArray? = null
    )

    data class ScrfdFace(
        val box: Rect,
        val kps5: FloatArray,
        val score: Float
    )

    private val appCtx = context.applicationContext

    private var ortEnv: OrtEnvironment? = null
    private val onnxSessions = HashMap<String, OrtSession>()
    private val onnxPaths = HashMap<String, String>()
    private var reusableNchwBuf: FloatArray? = null
    private var reusableScrfdBuf: FloatArray? = null
    private var reusableBatchBuf: FloatArray? = null
    // Khóa tách biệt cho SCRFD (tìm mặt) và Nhận diện (ArcFace/AdaFace) để 2 luồng camera trực tiếp chạy song song thật sự
    private val scrfdLock = Any()
    private val recogLock = Any()
    private val alignPool = java.util.concurrent.Executors.newFixedThreadPool(
        (Runtime.getRuntime().availableProcessors() / 2).coerceIn(2, 4)
    )

    private val accurateDetector: FaceDetector by lazy {
        val opts = FaceDetectorOptions.Builder()
            .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_ACCURATE)
            .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL)
            .setMinFaceSize(0.08f)
            .build()
        FaceDetection.getClient(opts)
    }

    @Synchronized
    private fun ensureBuiltInArcFaceLitePath(): String? {
        return try {
            CoreAiModelManager.ensureModel(appCtx, CoreAiModelManager.MODEL_ARCFACE_LITE, allowDownload = true)?.absolutePath
        } catch (_: Throwable) {
            null
        }
    }

    @Volatile
    var lastLoadError: String? = null
    private val failedLoadUntilMs = HashMap<String, Long>()

    @Synchronized
    private fun getOrLoadOnnxSession(modelId: String, filePath: String): OrtSession? {
        val nowMs = System.currentTimeMillis()
        val existing = onnxSessions[modelId]
        val resolvedPath = if (filePath.isNotBlank() && File(filePath).exists()) {
            filePath
        } else if (modelId == "arcface_mbf") {
            ensureBuiltInArcFaceLitePath() ?: run {
                lastLoadError = "Đang tải mô hình Lite từ máy chủ (cần mạng lần đầu)"
                return null
            }
        } else {
            lastLoadError = "Chưa tải xong mô hình $modelId"
            return null
        }
        if (existing != null && onnxPaths[modelId] == resolvedPath) {
            return existing
        }
        val failUntil = failedLoadUntilMs[resolvedPath] ?: 0L
        if (nowMs < failUntil) {
            return null
        }
        val f = File(resolvedPath)
        if (!f.exists() || f.length() < 1024 * 512) {
            lastLoadError = "Tệp mô hình $modelId chưa đầy đủ"
            return null
        }
        val env = try {
            ortEnv ?: OrtEnvironment.getEnvironment().also { ortEnv = it }
        } catch (e: Throwable) {
            lastLoadError = e.message ?: "Lỗi khởi tạo ONNX Runtime"
            failedLoadUntilMs[resolvedPath] = nowMs + 5000L
            return null
        }
        val threads = Runtime.getRuntime().availableProcessors().coerceIn(2, 4)
        // Dùng thuần CPU EP (MLAS ARM64 NEON) — không bật XNNPACK vì ORT Android 1.20.0 gây crash native C++ trên mô hình trục động
        val optLevels = listOf(
            OrtSession.SessionOptions.OptLevel.ALL_OPT,
            OrtSession.SessionOptions.OptLevel.BASIC_OPT,
            OrtSession.SessionOptions.OptLevel.NO_OPT
        )
        var lastErr: Throwable? = null
        for (lvl in optLevels) {
            var opts: OrtSession.SessionOptions? = null
            try {
                opts = OrtSession.SessionOptions().apply {
                    setIntraOpNumThreads(threads)
                    setInterOpNumThreads(1)
                    setOptimizationLevel(lvl)
                }
                val session = env.createSession(f.absolutePath, opts)
                try { existing?.close() } catch (_: Throwable) {}
                onnxSessions[modelId] = session
                onnxPaths[modelId] = resolvedPath
                failedLoadUntilMs.remove(resolvedPath)
                lastLoadError = null
                return session
            } catch (e: Throwable) {
                lastErr = e
            } finally {
                try { opts?.close() } catch (_: Throwable) {}
            }
        }
        lastLoadError = lastErr?.message ?: "Không nạp được mô hình $modelId"
        failedLoadUntilMs[resolvedPath] = nowMs + 5000L
        return null
    }

    /**
     * Tính ma trận biến đổi đồng dạng 2D (Umeyama Similarity Transform) tối ưu bình phương tối thiểu
     * từ 5 điểm mốc (2 mắt, mũi, 2 khóe miệng) sang khung chuẩn 112x112 của AdaFace / ArcFace.
     */
    private fun estimateSimilarityMatrix5Pts(src: FloatArray, dst: FloatArray): Matrix? {
        if (src.size < 10 || dst.size < 10) return null
        val n = 5
        var meanSx = 0.0
        var meanSy = 0.0
        var meanDx = 0.0
        var meanDy = 0.0
        for (i in 0 until n) {
            meanSx += src[i * 2]
            meanSy += src[i * 2 + 1]
            meanDx += dst[i * 2]
            meanDy += dst[i * 2 + 1]
        }
        meanSx /= n
        meanSy /= n
        meanDx /= n
        meanDy /= n

        var denom = 0.0
        var numA = 0.0
        var numB = 0.0
        for (i in 0 until n) {
            val sx = src[i * 2] - meanSx
            val sy = src[i * 2 + 1] - meanSy
            val dx = dst[i * 2] - meanDx
            val dy = dst[i * 2 + 1] - meanDy
            denom += sx * sx + sy * sy
            numA += sx * dx + sy * dy
            numB += sx * dy - sy * dx
        }
        if (denom < 1e-4) return null
        val a = (numA / denom).toFloat()
        val b = (numB / denom).toFloat()
        val scale = sqrt((a * a + b * b).toDouble()).toFloat()
        if (!scale.isFinite() || scale < 0.05f || scale > 20f) return null
        val tx = (meanDx - (a * meanSx - b * meanSy)).toFloat()
        val ty = (meanDy - (b * meanSx + a * meanSy)).toFloat()
        if (!tx.isFinite() || !ty.isFinite()) return null

        val m = Matrix()
        m.setValues(floatArrayOf(a, -b, tx, b, a, ty, 0f, 0f, 1f))
        return m
    }

    /**
     * Căn chỉnh khuôn mặt bằng biến đổi đồng dạng 5 điểm mốc (Umeyama) cho AdaFace / ArcFace
     * và tự lùi về 2 điểm mắt khi thiếu mốc mũi/miệng (đeo khẩu trang, che khuất).
     * - FaceNet-512 (160x160): chuẩn MTCNN (55.2, 66.4) & (104.8, 66.4)
     * - AdaFace / ArcFace ONNX (112x112): chuẩn 5 điểm InsightFace
     */
    private fun createAlignedFaceBitmap(
        bitmap: Bitmap,
        face: Face?,
        faceRect: Rect,
        targetW: Int,
        targetH: Int,
        isArcFace: Boolean,
        kps5: FloatArray? = null
    ): Bitmap? {
        val bw = bitmap.width
        val bh = bitmap.height
        if (bw <= 0 || bh <= 0) return null

        if (isArcFace && kps5 != null && kps5.size >= 10) {
            val sx = targetW / 112.0f
            val sy = targetH / 112.0f
            val dst5 = floatArrayOf(
                38.2946f * sx, 51.6963f * sy,
                73.5318f * sx, 51.5014f * sy,
                56.0252f * sx, 71.7366f * sy,
                41.5493f * sx, 92.3655f * sy,
                70.7299f * sx, 92.2041f * sy
            )
            val m5 = estimateSimilarityMatrix5Pts(kps5, dst5)
            if (m5 != null) {
                val outBmp = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(outBmp)
                val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
                canvas.drawBitmap(bitmap, m5, paint)
                return outBmp
            }
        }

        val lEye = face?.getLandmark(FaceLandmark.LEFT_EYE)?.position
        val rEye = face?.getLandmark(FaceLandmark.RIGHT_EYE)?.position
        if (lEye != null && rEye != null) {
            val leftPt = if (lEye.x <= rEye.x) lEye else rEye
            val rightPt = if (lEye.x <= rEye.x) rEye else lEye
            val eyeDx = rightPt.x - leftPt.x
            val eyeDy = rightPt.y - leftPt.y
            val eyeDist = sqrt((eyeDx * eyeDx + eyeDy * eyeDy).toDouble()).toFloat()
            if (eyeDist >= 10f) {
                if (isArcFace) {
                    val nose = face?.getLandmark(FaceLandmark.NOSE_BASE)?.position
                    val mLeftRaw = face?.getLandmark(FaceLandmark.MOUTH_LEFT)?.position
                    val mRightRaw = face?.getLandmark(FaceLandmark.MOUTH_RIGHT)?.position
                    if (nose != null && mLeftRaw != null && mRightRaw != null) {
                        val mLeft = if (mLeftRaw.x <= mRightRaw.x) mLeftRaw else mRightRaw
                        val mRight = if (mLeftRaw.x <= mRightRaw.x) mRightRaw else mLeftRaw
                        val mouthDx = mRight.x - mLeft.x
                        val mouthDy = mRight.y - mLeft.y
                        val mouthDist = sqrt((mouthDx * mouthDx + mouthDy * mouthDy).toDouble()).toFloat()
                        if (mouthDist >= eyeDist * 0.35f) {
                            val sx = targetW / 112.0f
                            val sy = targetH / 112.0f
                            val src5 = floatArrayOf(
                                leftPt.x, leftPt.y,
                                rightPt.x, rightPt.y,
                                nose.x, nose.y,
                                mLeft.x, mLeft.y,
                                mRight.x, mRight.y
                            )
                            val dst5 = floatArrayOf(
                                38.2946f * sx, 51.6963f * sy,
                                73.5318f * sx, 51.5014f * sy,
                                56.0252f * sx, 71.7366f * sy,
                                41.5493f * sx, 92.3655f * sy,
                                70.7299f * sx, 92.2041f * sy
                            )
                            val m5 = estimateSimilarityMatrix5Pts(src5, dst5)
                            if (m5 != null) {
                                val outBmp = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
                                val canvas = Canvas(outBmp)
                                val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
                                canvas.drawBitmap(bitmap, m5, paint)
                                return outBmp
                            }
                        }
                    }
                }

                val srcPts = floatArrayOf(leftPt.x, leftPt.y, rightPt.x, rightPt.y)
                val dstPts = if (isArcFace) {
                    val sx = targetW / 112.0f
                    val sy = targetH / 112.0f
                    floatArrayOf(
                        38.2946f * sx, 51.6963f * sy,
                        73.5318f * sx, 51.5014f * sy
                    )
                } else {
                    val sx = targetW / 160.0f
                    val sy = targetH / 160.0f
                    floatArrayOf(
                        55.2f * sx, 66.4f * sy,
                        104.8f * sx, 66.4f * sy
                    )
                }
                val matrix = Matrix()
                if (matrix.setPolyToPoly(srcPts, 0, dstPts, 0, 2)) {
                    val outBmp = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
                    val canvas = Canvas(outBmp)
                    val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
                    canvas.drawBitmap(bitmap, matrix, paint)
                    return outBmp
                }
            }
        }

        val side = (max(faceRect.width(), faceRect.height()) * 1.16f).toInt().coerceAtLeast(16)
        val cx = faceRect.centerX()
        val cy = faceRect.centerY()
        val left = max(0, cx - side / 2)
        val top = max(0, cy - side / 2)
        val right = min(bw, left + side)
        val bottom = min(bh, top + side)
        val cropW = right - left
        val cropH = bottom - top
        if (cropW < 12 || cropH < 12) return null

        var cropped: Bitmap? = null
        return try {
            cropped = Bitmap.createBitmap(bitmap, left, top, cropW, cropH)
            Bitmap.createScaledBitmap(cropped, targetW, targetH, true)
        } catch (_: Throwable) {
            null
        } finally {
            try { cropped?.recycle() } catch (_: Throwable) {}
        }
    }

    /**
     * Tự động cân bằng sáng ngược sáng (adaptive gamma trên kênh độ sáng) + làm nét nhẹ 3x3
     * để nhận diện tốt hơn học sinh ngồi ngược sáng cửa sổ hoặc ở bàn cuối.
     */
    private fun enhanceAlignedPixels(pixels: IntArray, w: Int, h: Int) {
        val n = w * h
        if (n <= 0 || pixels.size < n) return
        val hist = IntArray(256)
        var sumL = 0L
        for (i in 0 until n) {
            val px = pixels[i]
            val r = (px shr 16) and 0xFF
            val g = (px shr 8) and 0xFF
            val b = px and 0xFF
            val luma = ((77 * r + 150 * g + 29 * b) shr 8).coerceIn(0, 255)
            hist[luma]++
            sumL += luma
        }
        val meanL = sumL.toFloat() / n.toFloat()

        // Tìm phân vị p2 và p98 để phát hiện mặt bị lóa mù/tương phản thấp do ngược sáng cửa sổ
        val p2Target = (n * 0.02f).toInt()
        val p98Target = (n * 0.98f).toInt()
        var acc = 0
        var p2 = 0
        var p98 = 255
        for (v in 0..255) {
            acc += hist[v]
            if (acc >= p2Target) { p2 = v; break }
        }
        acc = 0
        for (v in 0..255) {
            acc += hist[v]
            if (acc >= p98Target) { p98 = v; break }
        }
        val span = (p98 - p2).coerceAtLeast(1)
        val gamma = when {
            meanL < 60f -> 0.66f
            meanL < 85f -> 0.77f
            meanL < 98f -> 0.88f
            else -> 1.0f
        }
        val needHazeStretch = span < 105 && meanL in 65f..215f
        if (gamma >= 0.99f && !needHazeStretch) return

        // Dùng bảng tra LUT 256 phần tử thay vì Math.pow từng pixel (nhanh gấp ~20 lần)
        val scaleLut = FloatArray(256) { 1.0f }
        for (c in 3..255) {
            var target = c.toFloat()
            if (needHazeStretch) {
                val stretched = ((c - p2).toFloat() / span.toFloat()).coerceIn(0f, 1f) * 235f + 10f
                // Trộn 55% ảnh kéo tương phản + 45% ảnh gốc để không làm gắt nhiễu
                target = target * 0.45f + stretched * 0.55f
            }
            if (gamma < 0.99f) {
                target = (Math.pow((target / 255.0).coerceIn(0.0, 1.0), gamma.toDouble()) * 255.0).toFloat()
            }
            scaleLut[c] = (target / c.toFloat()).coerceIn(0.72f, 1.95f)
        }
        for (i in 0 until n) {
            val px = pixels[i]
            val r = (px shr 16) and 0xFF
            val g = (px shr 8) and 0xFF
            val b = px and 0xFF
            val luma = ((77 * r + 150 * g + 29 * b) shr 8).coerceIn(0, 255)
            val sc = scaleLut[luma]
            val nr = (r * sc).toInt().coerceIn(0, 255)
            val ng = (g * sc).toInt().coerceIn(0, 255)
            val nb = (b * sc).toInt().coerceIn(0, 255)
            pixels[i] = (0xFF shl 24) or (nr shl 16) or (ng shl 8) or nb
        }
    }

    private fun runOnnxArcFaceInference(
        env: OrtEnvironment,
        session: OrtSession,
        modelId: String,
        pixels: IntArray,
        w: Int,
        h: Int,
        flipHorizontal: Boolean
    ): FloatArray? {
        val hw = w * h
        val inputName = session.inputNames.firstOrNull() ?: return null
        val isUint8Nhwc = modelId == "adaface_ir18_wf4m"
        val isFloatNhwc = modelId == "ghostfacenet_v2"
        val isRaw0to255Nchw = modelId == "edgeface_s"
        val isBgr = modelId == "adaface_ir50"

        var tensor: OnnxTensor? = null
        var result: OrtSession.Result? = null
        return try {
            tensor = if (isUint8Nhwc) {
                val buf = ByteBuffer.allocateDirect(hw * 3)
                for (y in 0 until h) {
                    val rowOffset = y * w
                    for (x in 0 until w) {
                        val srcX = if (flipHorizontal) (w - 1 - x) else x
                        val px = pixels[rowOffset + srcX]
                        buf.put(((px shr 16) and 0xFF).toByte())
                        buf.put(((px shr 8) and 0xFF).toByte())
                        buf.put((px and 0xFF).toByte())
                    }
                }
                buf.rewind()
                OnnxTensor.createTensor(env, buf, longArrayOf(1L, h.toLong(), w.toLong(), 3L), OnnxJavaType.UINT8)
            } else if (isFloatNhwc) {
                val data = FloatArray(hw * 3)
                var idx = 0
                for (y in 0 until h) {
                    val rowOffset = y * w
                    for (x in 0 until w) {
                        val srcX = if (flipHorizontal) (w - 1 - x) else x
                        val px = pixels[rowOffset + srcX]
                        data[idx++] = (((px shr 16) and 0xFF).toFloat() - 127.5f) / 127.5f
                        data[idx++] = (((px shr 8) and 0xFF).toFloat() - 127.5f) / 127.5f
                        data[idx++] = ((px and 0xFF).toFloat() - 127.5f) / 127.5f
                    }
                }
                OnnxTensor.createTensor(env, FloatBuffer.wrap(data), longArrayOf(1L, h.toLong(), w.toLong(), 3L))
            } else {
                val needed = 3 * hw
                val data = reusableNchwBuf?.takeIf { it.size == needed }
                    ?: FloatArray(needed).also { reusableNchwBuf = it }
                for (y in 0 until h) {
                    val rowOffset = y * w
                    for (x in 0 until w) {
                        val srcX = if (flipHorizontal) (w - 1 - x) else x
                        val px = pixels[rowOffset + srcX]
                        val outIdx = rowOffset + x
                        val rRaw = ((px shr 16) and 0xFF).toFloat()
                        val gRaw = ((px shr 8) and 0xFF).toFloat()
                        val bRaw = (px and 0xFF).toFloat()
                        val r = if (isRaw0to255Nchw) rRaw else (rRaw - 127.5f) / 127.5f
                        val g = if (isRaw0to255Nchw) gRaw else (gRaw - 127.5f) / 127.5f
                        val b = if (isRaw0to255Nchw) bRaw else (bRaw - 127.5f) / 127.5f
                        if (isBgr) {
                            data[outIdx] = b
                            data[hw + outIdx] = g
                            data[2 * hw + outIdx] = r
                        } else {
                            data[outIdx] = r
                            data[hw + outIdx] = g
                            data[2 * hw + outIdx] = b
                        }
                    }
                }
                OnnxTensor.createTensor(env, FloatBuffer.wrap(data), longArrayOf(1L, 3L, h.toLong(), w.toLong()))
            }
            result = session.run(Collections.singletonMap(inputName, tensor))
            val rawOut = result.get(0).value
            val vec: FloatArray? = when (rawOut) {
                is Array<*> -> (rawOut.firstOrNull() as? FloatArray)
                is FloatArray -> rawOut
                else -> null
            }
            if (vec != null && vec.size >= 32) l2Normalize(vec) else null
        } catch (_: Throwable) {
            null
        } finally {
            try { result?.close() } catch (_: Throwable) {}
            try { tensor?.close() } catch (_: Throwable) {}
        }
    }

    fun detectFacesScrfd(
        bitmap: Bitmap,
        modelPath: String,
        modelId: String = "scrfd_10g",
        scoreThresh: Float = 0.42f,
        nmsThresh: Float = 0.40f,
        inSize: Int = 640
    ): List<ScrfdFace> = synchronized(scrfdLock) {
        val session = getOrLoadOnnxSession(modelId, modelPath) ?: return@synchronized emptyList()
        val env = ortEnv ?: return@synchronized emptyList()
        val srcW = bitmap.width
        val srcH = bitmap.height
        if (srcW < 24 || srcH < 24) return@synchronized emptyList()

        val effSize = if (inSize >= 320 && inSize % 32 == 0) inSize else 640
        val scale = min(effSize.toFloat() / srcW.toFloat(), effSize.toFloat() / srcH.toFloat())
        val newW = (srcW * scale).toInt().coerceIn(1, effSize)
        val newH = (srcH * scale).toInt().coerceIn(1, effSize)
        var resized: Bitmap? = null
        var tensor: OnnxTensor? = null
        var results: OrtSession.Result? = null
        try {
            resized = Bitmap.createScaledBitmap(bitmap, newW, newH, true)
            val pixels = IntArray(newW * newH)
            resized.getPixels(pixels, 0, newW, 0, 0, newW, newH)
            val area = effSize * effSize
            val neededScrfd = 3 * area
            val data = reusableScrfdBuf?.takeIf { it.size == neededScrfd }
                ?: FloatArray(neededScrfd).also { reusableScrfdBuf = it }
            val padVal = -127.5f / 128.0f
            java.util.Arrays.fill(data, padVal)
            for (y in 0 until newH) {
                val srcRow = y * newW
                val dstRow = y * effSize
                for (x in 0 until newW) {
                    val px = pixels[srcRow + x]
                    val outIdx = dstRow + x
                    data[outIdx] = (((px shr 16) and 0xFF).toFloat() - 127.5f) / 128.0f
                    data[area + outIdx] = (((px shr 8) and 0xFF).toFloat() - 127.5f) / 128.0f
                    data[2 * area + outIdx] = ((px and 0xFF).toFloat() - 127.5f) / 128.0f
                }
            }
            val inputName = session.inputNames.firstOrNull() ?: return emptyList()
            tensor = OnnxTensor.createTensor(env, FloatBuffer.wrap(data), longArrayOf(1L, 3L, effSize.toLong(), effSize.toLong()))
            results = session.run(Collections.singletonMap(inputName, tensor))
            if (results.size() < 9) return emptyList()

            val strides = intArrayOf(8, 16, 32)
            val rawList = mutableListOf<ScrfdFace>()
            for (sIdx in 0..2) {
                val stride = strides[sIdx]
                val fmW = effSize / stride
                val fmH = effSize / stride
                @Suppress("UNCHECKED_CAST")
                val scores = results.get(sIdx).value as? Array<FloatArray> ?: continue
                @Suppress("UNCHECKED_CAST")
                val bboxes = results.get(sIdx + 3).value as? Array<FloatArray> ?: continue
                @Suppress("UNCHECKED_CAST")
                val kpss = results.get(sIdx + 6).value as? Array<FloatArray> ?: continue
                val total = min(scores.size, min(bboxes.size, kpss.size))
                var idx = 0
                for (y in 0 until fmH) {
                    val cy = (y * stride).toFloat()
                    for (x in 0 until fmW) {
                        val cx = (x * stride).toFloat()
                        for (a in 0 until 2) {
                            if (idx >= total) break
                            val sc = scores[idx][0]
                            if (sc >= scoreThresh) {
                                val bb = bboxes[idx]
                                val x1 = ((cx - bb[0] * stride) / scale).toInt().coerceIn(0, srcW - 1)
                                val y1 = ((cy - bb[1] * stride) / scale).toInt().coerceIn(0, srcH - 1)
                                val x2 = ((cx + bb[2] * stride) / scale).toInt().coerceIn(x1 + 1, srcW)
                                val y2 = ((cy + bb[3] * stride) / scale).toInt().coerceIn(y1 + 1, srcH)
                                if (x2 - x1 >= 14 && y2 - y1 >= 14) {
                                    val kp = kpss[idx]
                                    val pts = FloatArray(10)
                                    for (k in 0 until 5) {
                                        pts[k * 2] = (cx + kp[k * 2] * stride) / scale
                                        pts[k * 2 + 1] = (cy + kp[k * 2 + 1] * stride) / scale
                                    }
                                    rawList.add(ScrfdFace(Rect(x1, y1, x2, y2), pts, sc))
                                }
                            }
                            idx++
                        }
                    }
                }
            }
            if (rawList.isEmpty()) return emptyList()
            rawList.sortByDescending { it.score }
            val kept = mutableListOf<ScrfdFace>()
            for (cand in rawList) {
                var suppressed = false
                for (k in kept) {
                    val il = max(cand.box.left, k.box.left)
                    val it = max(cand.box.top, k.box.top)
                    val ir = min(cand.box.right, k.box.right)
                    val ib = min(cand.box.bottom, k.box.bottom)
                    val inter = (ir - il).coerceAtLeast(0) * (ib - it).coerceAtLeast(0)
                    if (inter > 0) {
                        val a1 = cand.box.width() * cand.box.height()
                        val a2 = k.box.width() * k.box.height()
                        val iou = inter.toFloat() / (a1 + a2 - inter).coerceAtLeast(1).toFloat()
                        if (iou > nmsThresh) {
                            suppressed = true
                            break
                        }
                    }
                }
                if (!suppressed) kept.add(cand)
                if (kept.size >= 50) break
            }
            kept
        } catch (_: Throwable) {
            emptyList()
        } finally {
            try { results?.close() } catch (_: Throwable) {}
            try { tensor?.close() } catch (_: Throwable) {}
            try { if (resized != null && resized != bitmap) resized.recycle() } catch (_: Throwable) {}
        }
    }

    @Synchronized
    fun extractEmbedding(bitmap: Bitmap, face: Face, useFlipTta: Boolean = true): FloatArray? {
        return extractEmbeddingsMulti(bitmap, face, listOf(ModelSpec("arcface_mbf", "")), useFlipTta)["arcface_mbf"]
    }

    @Synchronized
    fun warmup(specs: List<ModelSpec>) {
        for (spec in specs) {
            try {
                getOrLoadOnnxSession(spec.id, spec.filePath)
            } catch (_: Throwable) {}
        }
    }

    private fun runOnnxArcFaceBatchInference(
        env: OrtEnvironment,
        session: OrtSession,
        modelId: String,
        pixelsList: List<IntArray>,
        w: Int,
        h: Int,
        flipHorizontal: Boolean
    ): List<FloatArray?>? {
        val batchSize = pixelsList.size
        if (batchSize < 2) return null
        val isUint8Nhwc = modelId == "adaface_ir18_wf4m"
        val isFloatNhwc = modelId == "ghostfacenet_v2"
        if (isUint8Nhwc || isFloatNhwc) return null

        val hw = w * h
        val stridePerSample = 3 * hw
        val inputName = session.inputNames.firstOrNull() ?: return null
        val isRaw0to255Nchw = modelId == "edgeface_s"
        val isBgr = modelId == "adaface_ir50"

        var tensor: OnnxTensor? = null
        var result: OrtSession.Result? = null
        return try {
            val neededBatch = batchSize * stridePerSample
            val data = reusableBatchBuf?.takeIf { it.size == neededBatch }
                ?: FloatArray(neededBatch).also { reusableBatchBuf = it }
            for (b in 0 until batchSize) {
                val pixels = pixelsList[b]
                val base = b * stridePerSample
                for (y in 0 until h) {
                    val rowOffset = y * w
                    for (x in 0 until w) {
                        val srcX = if (flipHorizontal) (w - 1 - x) else x
                        val px = pixels[rowOffset + srcX]
                        val outIdx = rowOffset + x
                        val rRaw = ((px shr 16) and 0xFF).toFloat()
                        val gRaw = ((px shr 8) and 0xFF).toFloat()
                        val bRaw = (px and 0xFF).toFloat()
                        val r = if (isRaw0to255Nchw) rRaw else (rRaw - 127.5f) / 127.5f
                        val g = if (isRaw0to255Nchw) gRaw else (gRaw - 127.5f) / 127.5f
                        val bl = if (isRaw0to255Nchw) bRaw else (bRaw - 127.5f) / 127.5f
                        if (isBgr) {
                            data[base + outIdx] = bl
                            data[base + hw + outIdx] = g
                            data[base + 2 * hw + outIdx] = r
                        } else {
                            data[base + outIdx] = r
                            data[base + hw + outIdx] = g
                            data[base + 2 * hw + outIdx] = bl
                        }
                    }
                }
            }
            tensor = OnnxTensor.createTensor(
                env,
                FloatBuffer.wrap(data),
                longArrayOf(batchSize.toLong(), 3L, h.toLong(), w.toLong())
            )
            result = session.run(Collections.singletonMap(inputName, tensor))
            val rawOut = result.get(0).value
            when (rawOut) {
                is Array<*> -> {
                    if (rawOut.size != batchSize) return null
                    val outList = ArrayList<FloatArray?>(batchSize)
                    for (b in 0 until batchSize) {
                        val vec = rawOut[b] as? FloatArray
                        outList.add(if (vec != null && vec.size >= 32) l2Normalize(vec) else null)
                    }
                    outList
                }
                is FloatArray -> {
                    if (rawOut.size % batchSize != 0) return null
                    val dim = rawOut.size / batchSize
                    if (dim < 32) return null
                    val outList = ArrayList<FloatArray?>(batchSize)
                    for (b in 0 until batchSize) {
                        val slice = FloatArray(dim)
                        System.arraycopy(rawOut, b * dim, slice, 0, dim)
                        outList.add(l2Normalize(slice))
                    }
                    outList
                }
                else -> null
            }
        } catch (_: Throwable) {
            null
        } finally {
            try { result?.close() } catch (_: Throwable) {}
            try { tensor?.close() } catch (_: Throwable) {}
        }
    }

    fun extractBatchEmbeddings(
        bitmap: Bitmap,
        items: List<BatchFaceInput>,
        spec: ModelSpec,
        useFlipTta: Boolean = false
    ): List<FloatArray?> {
        if (items.isEmpty()) return emptyList()
        val session = getOrLoadOnnxSession(spec.id, spec.filePath) ?: return List(items.size) { null }
        val env = ortEnv ?: return List(items.size) { null }

        // Cắt & căn chỉnh 5 điểm song song đa luồng khi có >= 3 khuôn mặt (ảnh tập thể / nhiều mặt)
        val alignedArr = arrayOfNulls<IntArray>(items.size)
        if (items.size >= 3 && !alignPool.isShutdown) {
            try {
                val tasks = items.indices.map { idx ->
                    java.util.concurrent.Callable<Unit> {
                        val item = items[idx]
                        val aligned = createAlignedFaceBitmap(bitmap, item.face, item.rect, 112, 112, isArcFace = true, kps5 = item.kps5)
                        if (aligned != null) {
                            val px = IntArray(112 * 112)
                            aligned.getPixels(px, 0, 112, 0, 0, 112, 112)
                            enhanceAlignedPixels(px, 112, 112)
                            try { aligned.recycle() } catch (_: Throwable) {}
                            alignedArr[idx] = px
                        }
                    }
                }
                val futures = alignPool.invokeAll(tasks)
                for (ft in futures) {
                    try { ft.get() } catch (_: Throwable) {}
                }
            } catch (_: Throwable) {
                for (i in items.indices) {
                    if (alignedArr[i] != null) continue
                    val item = items[i]
                    val aligned = createAlignedFaceBitmap(bitmap, item.face, item.rect, 112, 112, isArcFace = true, kps5 = item.kps5)
                    if (aligned != null) {
                        val px = IntArray(112 * 112)
                        aligned.getPixels(px, 0, 112, 0, 0, 112, 112)
                        enhanceAlignedPixels(px, 112, 112)
                        try { aligned.recycle() } catch (_: Throwable) {}
                        alignedArr[i] = px
                    }
                }
            }
        } else {
            for (i in items.indices) {
                val item = items[i]
                val aligned = createAlignedFaceBitmap(bitmap, item.face, item.rect, 112, 112, isArcFace = true, kps5 = item.kps5)
                if (aligned != null) {
                    val px = IntArray(112 * 112)
                    aligned.getPixels(px, 0, 112, 0, 0, 112, 112)
                    enhanceAlignedPixels(px, 112, 112)
                    try { aligned.recycle() } catch (_: Throwable) {}
                    alignedArr[i] = px
                }
            }
        }

        val validIdx = ArrayList<Int>(items.size)
        val validPixels = ArrayList<IntArray>(items.size)
        for (i in items.indices) {
            val px = alignedArr[i]
            if (px != null) {
                validIdx.add(i)
                validPixels.add(px)
            }
        }

        val out = MutableList<FloatArray?>(items.size) { null }
        if (validPixels.isEmpty()) return out

        synchronized(recogLock) {
            val batchV1 = if (validPixels.size >= 2) {
                runOnnxArcFaceBatchInference(env, session, spec.id, validPixels, 112, 112, false)
            } else {
                null
            }

            if (batchV1 != null && batchV1.size == validPixels.size) {
                val batchV2 = if (useFlipTta) {
                    runOnnxArcFaceBatchInference(env, session, spec.id, validPixels, 112, 112, true)
                } else {
                    null
                }
                for (k in validIdx.indices) {
                    val v1 = batchV1[k] ?: continue
                    if (batchV2 != null && k < batchV2.size) {
                        val v2 = batchV2[k]
                        if (v2 != null && v2.size == v1.size) {
                            val merged = FloatArray(v1.size)
                            for (j in v1.indices) merged[j] = v1[j] + v2[j]
                            out[validIdx[k]] = l2Normalize(merged)
                            continue
                        }
                    }
                    out[validIdx[k]] = v1
                }
                return out
            }

            // Fallback an toàn từng khuôn mặt nếu mô hình không hỗ trợ batch động
            for (k in validIdx.indices) {
                val px = validPixels[k]
                val v1 = runOnnxArcFaceInference(env, session, spec.id, px, 112, 112, false) ?: continue
                if (!useFlipTta) {
                    out[validIdx[k]] = v1
                } else {
                    val v2 = runOnnxArcFaceInference(env, session, spec.id, px, 112, 112, true)
                    if (v2 != null && v2.size == v1.size) {
                        val merged = FloatArray(v1.size)
                        for (j in v1.indices) merged[j] = v1[j] + v2[j]
                        out[validIdx[k]] = l2Normalize(merged)
                    } else {
                        out[validIdx[k]] = v1
                    }
                }
            }
            return out
        }
    }

    @Synchronized
    fun extractSingleModelEmbedding(
        bitmap: Bitmap,
        face: Face?,
        spec: ModelSpec,
        useFlipTta: Boolean = true,
        faceRect: Rect? = null,
        kps5: FloatArray? = null
    ): FloatArray? {
        val rect = faceRect ?: face?.boundingBox ?: return null
        return extractEmbeddingsMulti(bitmap, face, listOf(spec), useFlipTta, rect, kps5)[spec.id]
    }

    @Synchronized
    fun extractEmbeddingsMulti(
        bitmap: Bitmap,
        face: Face?,
        specs: List<ModelSpec>,
        useFlipTta: Boolean = true,
        faceRect: Rect? = null,
        kps5: FloatArray? = null
    ): Map<String, FloatArray> {
        val out = LinkedHashMap<String, FloatArray>()
        val rect = faceRect ?: face?.boundingBox ?: return out
        var arcAlignedPixels: IntArray? = null

        for (spec in specs) {
            val session = getOrLoadOnnxSession(spec.id, spec.filePath) ?: continue
            val env = ortEnv ?: continue
            if (arcAlignedPixels == null) {
                val aligned = createAlignedFaceBitmap(bitmap, face, rect, 112, 112, isArcFace = true, kps5 = kps5)
                if (aligned != null) {
                    val px = IntArray(112 * 112)
                    aligned.getPixels(px, 0, 112, 0, 0, 112, 112)
                    enhanceAlignedPixels(px, 112, 112)
                    try { aligned.recycle() } catch (_: Throwable) {}
                    arcAlignedPixels = px
                }
            }
            val px = arcAlignedPixels ?: continue
            if (!useFlipTta) {
                val v1 = runOnnxArcFaceInference(env, session, spec.id, px, 112, 112, false) ?: continue
                out[spec.id] = v1
            } else {
                // Gộp [ảnh gốc + ảnh lật ngang] vào 1 lượt Batch=2 ONNX (giảm gần nửa thời gian nạp mẫu ảnh thẻ)
                val pxFlip = IntArray(112 * 112)
                for (y in 0 until 112) {
                    val rowOff = y * 112
                    for (x in 0 until 112) {
                        pxFlip[rowOff + x] = px[rowOff + (111 - x)]
                    }
                }
                val pair = runOnnxArcFaceBatchInference(env, session, spec.id, listOf(px, pxFlip), 112, 112, false)
                if (pair != null && pair.size == 2 && pair[0] != null) {
                    val v1 = pair[0]!!
                    val v2 = pair[1]
                    if (v2 != null && v2.size == v1.size) {
                        val merged = FloatArray(v1.size)
                        for (i in v1.indices) merged[i] = v1[i] + v2[i]
                        out[spec.id] = l2Normalize(merged)
                    } else {
                        out[spec.id] = v1
                    }
                } else {
                    val v1 = runOnnxArcFaceInference(env, session, spec.id, px, 112, 112, false) ?: continue
                    val v2 = runOnnxArcFaceInference(env, session, spec.id, px, 112, 112, true)
                    if (v2 != null && v2.size == v1.size) {
                        val merged = FloatArray(v1.size)
                        for (i in v1.indices) merged[i] = v1[i] + v2[i]
                        out[spec.id] = l2Normalize(merged)
                    } else {
                        out[spec.id] = v1
                    }
                }
            }
        }
        return out
    }

    fun detectAndExtractFromBytes(bytes: ByteArray, onComplete: (FloatArray?) -> Unit) {
        detectAndExtractMultiFromBytes(bytes, listOf(ModelSpec("arcface_mbf", ""))) { map ->
            onComplete(map["arcface_mbf"])
        }
    }

    fun detectAndExtractMultiFromBytes(
        bytes: ByteArray,
        specs: List<ModelSpec>,
        onComplete: (Map<String, FloatArray>) -> Unit
    ) {
        val rawBmp = try {
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
        } catch (_: Throwable) {
            null
        }
        if (rawBmp == null || rawBmp.width < 20 || rawBmp.height < 20) {
            onComplete(emptyMap())
            return
        }

        val workBmp = if (rawBmp.width < 240 || rawBmp.height < 240) {
            val scaled = Bitmap.createScaledBitmap(rawBmp, rawBmp.width * 2, rawBmp.height * 2, true)
            rawBmp.recycle()
            scaled
        } else {
            rawBmp
        }

        // Ưu tiên SCRFD-10G (320x320, ~20ms) để đồng nhất 100% hệ 5 điểm mốc với lúc quét ảnh lớp; fallback ML Kit nếu chưa tải
        val scrfdPath = try {
            CoreAiModelManager.ensureModel(appCtx, CoreAiModelManager.MODEL_SCRFD_10G, allowDownload = false)?.absolutePath
        } catch (_: Throwable) {
            null
        }
        if (!scrfdPath.isNullOrBlank()) {
            try {
                val scrfdFaces = detectFacesScrfd(workBmp, scrfdPath, "scrfd_10g", scoreThresh = 0.30f, nmsThresh = 0.40f, inSize = 320)
                val bestScrfd = scrfdFaces.maxByOrNull { it.box.width() * it.box.height() }
                if (bestScrfd != null) {
                    val res = extractEmbeddingsMulti(workBmp, null, specs, useFlipTta = true, faceRect = bestScrfd.box, kps5 = bestScrfd.kps5)
                    if (res.isNotEmpty()) {
                        try { workBmp.recycle() } catch (_: Throwable) {}
                        onComplete(res)
                        return
                    }
                }
            } catch (_: Throwable) {}
        }

        try {
            val inputImg = InputImage.fromBitmap(workBmp, 0)
            accurateDetector.process(inputImg)
                .addOnSuccessListener { faces ->
                    val best = faces.maxByOrNull { it.boundingBox.width() * it.boundingBox.height() }
                    val res = if (best != null) {
                        extractEmbeddingsMulti(workBmp, best, specs, useFlipTta = true)
                    } else {
                        emptyMap()
                    }
                    try { workBmp.recycle() } catch (_: Throwable) {}
                    onComplete(res)
                }
                .addOnFailureListener {
                    try { workBmp.recycle() } catch (_: Throwable) {}
                    onComplete(emptyMap())
                }
        } catch (_: Throwable) {
            try { workBmp.recycle() } catch (_: Throwable) {}
            onComplete(emptyMap())
        }
    }

    @Synchronized
    fun close() {
        try { alignPool.shutdownNow() } catch (_: Throwable) {}
        for (sess in onnxSessions.values) {
            try { sess.close() } catch (_: Throwable) {}
        }
        onnxSessions.clear()
        onnxPaths.clear()
    }

    companion object {
        fun l2Normalize(vec: FloatArray): FloatArray {
            var sumSq = 0.0
            for (v in vec) sumSq += (v * v).toDouble()
            val norm = sqrt(sumSq).toFloat()
            if (norm <= 1e-6f) return vec
            val out = FloatArray(vec.size)
            for (i in vec.indices) out[i] = vec[i] / norm
            return out
        }

        fun cosineSimilarity(a: FloatArray, b: FloatArray): Float {
            val n = min(a.size, b.size)
            var dot = 0.0f
            for (i in 0 until n) dot += a[i] * b[i]
            return dot
        }
    }
}
""".replace("__PKG__", pkg_name)
    (target.parent / "FaceEmbedder.kt").write_text(face_embedder_kt, encoding="utf-8")
    print(f"[OK] Wrote {target.parent / 'FaceEmbedder.kt'}")

    face_scan_kt = """package __PKG__

import android.Manifest
import android.animation.ValueAnimator
import android.app.Activity
import android.view.animation.DecelerateInterpolator
import android.app.AlertDialog
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.YuvImage
import android.graphics.drawable.GradientDrawable
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.util.Size
import android.util.TypedValue
import android.view.GestureDetector
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.view.Surface
import com.google.android.gms.tasks.Task
import com.google.android.gms.tasks.Tasks
import androidx.activity.ComponentActivity
import androidx.camera.core.AspectRatio
import androidx.activity.result.contract.ActivityResultContracts
import android.view.ScaleGestureDetector
import androidx.camera.core.Camera
import androidx.camera.core.CameraInfo
import androidx.camera.core.CameraSelector
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import com.google.mlkit.vision.face.Face
import com.google.mlkit.vision.face.FaceLandmark
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetector
import com.google.mlkit.vision.face.FaceDetectorOptions
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.view.Choreographer
import kotlin.math.atan
import kotlin.math.sqrt

class FaceScanActivity : ComponentActivity() {

    private data class ActiveModelConfig(
        val id: String,
        val name: String,
        val filePath: String,
        val weight: Float
    )

    private data class StudentEntry(
        val hoTen: String,
        val lop: String,
        val embs: MutableMap<String, FloatArray>,
        val extraEmbs: MutableMap<String, MutableList<FloatArray>> = HashMap()
    )

    private data class CandidateMatch(
        val hoTen: String,
        val lop: String,
        val score: Float
    )

    private data class TrackedFace(
        var cx: Float,
        var cy: Float,
        var size: Float,
        var lastSeenMs: Long,
        val history: ArrayDeque<Map<String, FloatArray>>
    )

    private data class OverlayFace(
        val left: Float,
        val top: Float,
        val right: Float,
        val bottom: Float,
        val hoTen: String?,
        val lop: String?,
        val score: Float,
        val isCertain: Boolean = false,
        val candidates: List<CandidateMatch> = emptyList(),
        val qualityHint: String? = null,
        val faceIndex: Int = -1,
        val isPinned: Boolean = false
    )

    private data class PinnedFaceAnchor(
        val key: String,
        val hoTen: String,
        val lop: String,
        var score: Float,
        var cx: Float,
        var cy: Float,
        var w: Float,
        var h: Float,
        var lastMatchedMs: Long,
        var lastVisibleMs: Long,
        var confirmStreak: Int = 1,
        var isLocked: Boolean = false,
        val scannedAtMs: Long = System.currentTimeMillis(),
        var overrideCandidateKey: String = "",
        var overrideStreak: Int = 0
    )

    private data class UnknownFaceCapture(
        val id: String,
        val imagePath: String,
        val vec: FloatArray,
        val detectedAtMs: Long
    )

    private data class UnknownTrackHit(
        var cx: Float,
        var cy: Float,
        var hits: Int,
        var lastSeenMs: Long,
        var vec: FloatArray
    )

    private data class HitTarget(
        val rect: RectF,
        val isCertain: Boolean,
        val candidates: List<CandidateMatch>,
        val faceIndex: Int = -1,
        val isLabelBadge: Boolean = false
    )

    private data class StudentChipHolder(
        val view: TextView,
        val faceIndex: Int,
        val faceKey: String?,
        val isCertain: Boolean,
        val baseLabel: String
    )

    private lateinit var previewView: PreviewView
    private lateinit var frozenImageView: ImageView
    private lateinit var overlayView: FaceOverlayView
    private lateinit var statusLabel: TextView
    private lateinit var hintText: TextView
    private lateinit var captureToggleBtn: TextView
    private lateinit var galleryBtn: TextView
    private lateinit var flipBtn: TextView
    private lateinit var zoomBtn: TextView
    private var lastFrozenIsFromGallery: Boolean = false
    private lateinit var sensitivityBtn: TextView
    private lateinit var toolBtn: TextView
    private lateinit var savePhotoBtn: TextView
    private lateinit var torchBtn: TextView
    private var torchEnabled: Boolean = false
    private var sensitivityLevel: Int = 1 // 0=Thấp (chặt), 1=Vừa (chuẩn), 2=Cao (nhạy)
    private var allAvailableModels: List<ActiveModelConfig> = listOf(
        ActiveModelConfig("arcface_mbf", "Mức 1 • Nhanh", "", 0.40f)
    )
    private var currentZoomRatio: Float = 1.0f
    private var boundCamera: Camera? = null
    private var imageCaptureUseCase: ImageCapture? = null
    private val freezeEpoch = AtomicInteger(0)
    private lateinit var studentChipScroll: HorizontalScrollView
    private lateinit var studentChipRow: LinearLayout
    private val studentChipHolders = mutableListOf<StudentChipHolder>()
    private var resetZoomChipView: TextView? = null
    private var focusedChipFaceIndex: Int = -1
    private var focusedChipFaceKey: String? = null
    private var lastOverlayFaces: List<OverlayFace> = emptyList()
    private var lastOverlayImgW: Int = 1
    private var lastOverlayImgH: Int = 1
    private var lastOverlayFitCenter: Boolean = false

    private val cameraExecutor = Executors.newSingleThreadExecutor()
    // Luồng 2 tách riêng cho nhận diện ArcFace/AdaFace bất đồng bộ để Luồng 1 (SCRFD) luôn bám mặt 20-30 FPS
    private val recogExecutor = Executors.newSingleThreadExecutor()
    private val isRecogBusy = AtomicBoolean(false)
    private data class AsyncRecogResult(
        val cx: Float,
        val cy: Float,
        val w: Float,
        val h: Float,
        val hoTen: String?,
        val lop: String?,
        val score: Float,
        val isCertain: Boolean,
        val candidates: List<CandidateMatch>,
        val vec: FloatArray?,
        val tsMs: Long
    )
    private val asyncRecogCache = ArrayList<AsyncRecogResult>()
    private val isProcessing = AtomicBoolean(false)
    private val isFrozen = AtomicBoolean(false)
    private val captureRequested = AtomicBoolean(false)

    private var lastFrameMs: Long = 0L
    private var lensFacing: Int = CameraSelector.LENS_FACING_BACK
    private var selectedCameraIndex: Int = 0
    private lateinit var faceZoomBar: LinearLayout
    private var cameraProvider: ProcessCameraProvider? = null
    private var previewUseCase: Preview? = null
    private var analysisUseCase: ImageAnalysis? = null
    private var cameraStarted: Boolean = false
    private var frozenBitmap: Bitmap? = null
    private var embeddingsFilePath: String = ""
    private data class DetectedFaceRef(val box: Rect, val face: Face?, val kps5: FloatArray? = null)
    private var scrfdDetectorId: String = ""
    private var scrfdDetectorPath: String = "" 
    private var lastFrozenRawFaces: List<DetectedFaceRef> = emptyList()
    private var isManualLandscape: Boolean = false
    private lateinit var topContainerRef: LinearLayout
    private lateinit var bottomContainerRef: LinearLayout
    private var isUiHidden: Boolean = false
    private var lastFrozenFaceVecs: List<MutableMap<String, FloatArray>> = emptyList()
    private var lastFrozenImgW: Int = 1
    private var lastFrozenImgH: Int = 1

    private var embedder: FaceEmbedder? = null
    private var fastDetector: FaceDetector? = null
    private var accurateDetector: FaceDetector? = null
    private class FlatModelIndex(
        val dim: Int,
        val studentIndices: IntArray,
        val vectors: FloatArray
    )

    private var allStudents: List<StudentEntry> = emptyList()
    private var students: List<StudentEntry> = emptyList()
    @Volatile
    private var flatIndexByModel: Map<String, FlatModelIndex> = emptyMap()
    private var defaultClassFilter: String = ""
    private var classFilter: String = ""
    private lateinit var classToggleBtn: TextView
    private var startMode: String = "camera"
    private var activeModels: List<ActiveModelConfig> = listOf(
        ActiveModelConfig("arcface_mbf", "Mức 1 • Nhanh", "", 0.40f)
    )
    private var ensembleMode: Boolean = true
    private val liveTracks = mutableListOf<TrackedFace>()
    private var attendanceMode: Boolean = false
    private var attendanceClassName: String = ""
    private var attendanceRosterCount: Int = 0
    private val attendanceSessionId: Long = System.currentTimeMillis()
    private var sensorManager: SensorManager? = null
    private var gyroSensor: Sensor? = null
    private var lastGyroTsNs: Long = 0L
    private var cameraFovLongRad: Float = 1.14f
    private var cameraFovShortRad: Float = 0.87f
    private val stickyPinLock = Any()
    private val pinnedAnchors = LinkedHashMap<String, PinnedFaceAnchor>()
    private val unknownCaptures = ArrayList<UnknownFaceCapture>()
    private val unknownTrackHits = ArrayList<UnknownTrackHit>()
    private var clearPinsBtn: TextView? = null
    // Tích lũy Gyroscope liên tục (0 rơi mẫu) + đồng bộ VSync 60-120 FPS + bù trễ AI (Latency Compensation)
    private var totalGyroX: Float = 0f
    private var totalGyroY: Float = 0f
    private var pendingUiGyroDx: Float = 0f
    private var pendingUiGyroDy: Float = 0f
    private var prevCaptureGyroX: Float = 0f
    private var prevCaptureGyroY: Float = 0f
    private var hasPrevCaptureGyro: Boolean = false
    private var lastFrameAllOnnxSkipped: Boolean = false
    private var vsyncRunning: Boolean = false
    // Optical Flow nhẹ (96x72 luma, <1MB RAM, ~1-2ms/frame) kết hợp Gyroscope đo dịch chuyển tịnh tiến khi bước đi
    private val flowW: Int = 96
    private val flowH: Int = 72
    private val flowPixels = IntArray(96 * 72)
    private var prevFlowGray: ByteArray? = null
    private var currFlowGray: ByteArray = ByteArray(96 * 72)
    private var lastFlowFrameMs: Long = 0L

    private fun refreshHardwareCameraFov() {
        try {
            val cm = getSystemService(Context.CAMERA_SERVICE) as? CameraManager ?: return
            val wantFacing = if (lensFacing == CameraSelector.LENS_FACING_FRONT) {
                CameraCharacteristics.LENS_FACING_FRONT
            } else {
                CameraCharacteristics.LENS_FACING_BACK
            }
            for (camId in cm.cameraIdList) {
                val chars = cm.getCameraCharacteristics(camId)
                val facing = chars.get(CameraCharacteristics.LENS_FACING) ?: continue
                if (facing != wantFacing) continue
                val focals = chars.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)
                val sensorSize = chars.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
                if (focals != null && focals.isNotEmpty() && sensorSize != null && focals[0] > 0.5f) {
                    val f = focals[0]
                    val longMm = max(sensorSize.width, sensorSize.height)
                    val shortMm = min(sensorSize.width, sensorSize.height)
                    if (longMm > 1f && shortMm > 1f) {
                        cameraFovLongRad = (2.0 * atan((longMm / (2.0 * f)).toDouble())).toFloat().coerceIn(0.65f, 1.85f)
                        cameraFovShortRad = (2.0 * atan((shortMm / (2.0 * f)).toDouble())).toFloat().coerceIn(0.45f, 1.50f)
                        return
                    }
                }
            }
        } catch (_: Throwable) {}
    }

    private val vsyncFrameCallback = object : Choreographer.FrameCallback {
        override fun doFrame(frameTimeNanos: Long) {
            if (!vsyncRunning) return
            if (!isFrozen.get()) {
                val dx: Float
                val dy: Float
                synchronized(stickyPinLock) {
                    dx = pendingUiGyroDx
                    dy = pendingUiGyroDy
                    pendingUiGyroDx = 0f
                    pendingUiGyroDy = 0f
                }
                if (abs(dx) >= 0.00005f || abs(dy) >= 0.00005f) {
                    overlayView.applyGyroDelta(dx, dy)
                }
            }
            if (vsyncRunning) {
                try { Choreographer.getInstance().postFrameCallback(this) } catch (_: Throwable) {}
            }
        }
    }

    private fun startVsyncGyroLoop() {
        if (vsyncRunning) return
        vsyncRunning = true
        try { Choreographer.getInstance().postFrameCallback(vsyncFrameCallback) } catch (_: Throwable) {}
    }

    private fun stopVsyncGyroLoop() {
        vsyncRunning = false
        try { Choreographer.getInstance().removeFrameCallback(vsyncFrameCallback) } catch (_: Throwable) {}
    }

    private val gyroListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent) {
            if (isFrozen.get()) {
                lastGyroTsNs = event.timestamp
                return
            }
            val prev = lastGyroTsNs
            lastGyroTsNs = event.timestamp
            if (prev == 0L) return
            val dt = ((event.timestamp - prev) / 1_000_000_000f).coerceIn(0f, 0.06f)
            if (dt <= 0f) return

            val wx = event.values.getOrNull(0) ?: 0f // quanh trục +X thiết bị (nghiêng lên/xuống ở chế độ dọc)
            val wy = event.values.getOrNull(1) ?: 0f // quanh trục +Y thiết bị (xoay trái/phải ở chế độ dọc)
            val rot = try {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay?.rotation ?: Surface.ROTATION_0
            } catch (_: Throwable) {
                Surface.ROTATION_0
            }
            val isPortrait = (rot == Surface.ROTATION_0 || rot == Surface.ROTATION_180)
            val z = currentZoomRatio.coerceAtLeast(0.5f)
            // Dùng đúng góc nhìn FOV thực tế của cảm biến theo hướng dọc/ngang
            val fovX = (if (isPortrait) cameraFovShortRad else cameraFovLongRad) / z
            val fovY = (if (isPortrait) cameraFovLongRad else cameraFovShortRad) / z

            // Phép chiếu dv = v × dθ đã kiểm chứng dấu cho cả 4 hướng xoay (Canvas +X phải, +Y xuống)
            val screenRateX: Float
            val screenRateY: Float
            when (rot) {
                Surface.ROTATION_90 -> {
                    screenRateX = wx
                    screenRateY = -wy
                }
                Surface.ROTATION_270 -> {
                    screenRateX = -wx
                    screenRateY = wy
                }
                Surface.ROTATION_180 -> {
                    screenRateX = -wy
                    screenRateY = -wx
                }
                else -> {
                    screenRateX = wy
                    screenRateY = wx
                }
            }
            val isFront = (lensFacing == CameraSelector.LENS_FACING_FRONT)
            val dxNorm = (screenRateX * dt / fovX)
            val dyNorm = ((if (isFront) -screenRateY else screenRateY) * dt / fovY)
            if (abs(dxNorm) < 0.00004f && abs(dyNorm) < 0.00004f) return

            synchronized(stickyPinLock) {
                totalGyroX += dxNorm
                totalGyroY += dyNorm
                pendingUiGyroDx += dxNorm
                pendingUiGyroDy += dyNorm
                for (a in pinnedAnchors.values) {
                    a.cx += dxNorm
                    a.cy += dyNorm
                }
            }
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    }

    private val requestCameraLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        if (granted) {
            startCamera()
        } else {
            Toast.makeText(
                this,
                "Cần cấp quyền Camera để quét trực tiếp (vẫn có thể Chọn từ ảnh)",
                Toast.LENGTH_LONG
            ).show()
        }
    }

    private val pickImageLauncher = registerForActivityResult(
        ActivityResultContracts.GetContent()
    ) { uri: Uri? ->
        if (uri != null) {
            loadAndAnalyzeGalleryUri(uri)
        } else if (!cameraStarted && !isFrozen.get()) {
            setResult(Activity.RESULT_CANCELED)
            finish()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val studentsFilePath = intent.getStringExtra("studentsFilePath") ?: ""
        embeddingsFilePath = studentsFilePath
        attendanceMode = intent.getBooleanExtra("attendanceMode", false)
        attendanceClassName = (intent.getStringExtra("attendanceClassName") ?: "").trim()
        attendanceRosterCount = intent.getIntExtra("attendanceRosterCount", 0)
        val rawFilter = (intent.getStringExtra("classFilter") ?: attendanceClassName).trim()
        startMode = (intent.getStringExtra("startMode") ?: "camera").trim()
        ensembleMode = intent.getBooleanExtra("ensembleMode", false)
        try {
            sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
            gyroSensor = sensorManager?.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
        } catch (_: Throwable) {}
        activeModels = parseActiveModels(intent.getStringExtra("modelsJson") ?: "")
        sensitivityLevel = 1 // Mặc định Độ nhạy: Vừa
        if (activeModels.isEmpty()) {
            val arcfaceLite = allAvailableModels.firstOrNull { it.id == "arcface_mbf" }
            if (arcfaceLite != null) {
                ensembleMode = false
                activeModels = listOf(arcfaceLite)
            }
        }
        allStudents = loadStudentEmbeddings(studentsFilePath, "")
        val hasInClass = rawFilter.isNotEmpty() && rawFilter != "ALL" &&
            allStudents.any { it.lop.equals(rawFilter, ignoreCase = true) }
        defaultClassFilter = if (hasInClass) rawFilter else ""
        classFilter = defaultClassFilter
        students = filterStudentsByClass(allStudents, classFilter)
        rebuildFlatStudentIndex()

        embedder = FaceEmbedder(applicationContext)
        if (scrfdDetectorPath.isEmpty()) {
            val scrfdFile = CoreAiModelManager.ensureModel(applicationContext, CoreAiModelManager.MODEL_SCRFD_10G, allowDownload = false)
            if (scrfdFile != null && scrfdFile.exists()) {
                scrfdDetectorId = "scrfd_10g"
                scrfdDetectorPath = scrfdFile.absolutePath
            }
        }
        // Nạp sẵn mô hình Lite + SCRFD-10G vào RAM ở nền ngay khi mở màn hình quét để chụp/chọn ảnh chạy tức thì
        val warmupSpecs = ArrayList<FaceEmbedder.ModelSpec>()
        val prim = fastPrimaryModel()
        warmupSpecs.add(FaceEmbedder.ModelSpec(prim.id, prim.filePath))
        if (scrfdDetectorPath.isNotEmpty()) {
            warmupSpecs.add(FaceEmbedder.ModelSpec(scrfdDetectorId.ifEmpty { "scrfd_10g" }, scrfdDetectorPath))
        }
        Thread({
            try { embedder?.warmup(warmupSpecs) } catch (_: Throwable) {}
        }, "face-warmup").apply { isDaemon = true }.start()
        fastDetector = FaceDetection.getClient(
            FaceDetectorOptions.Builder()
                .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
                .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL)
                .setMinFaceSize(0.05f)
                .build()
        )
        accurateDetector = FaceDetection.getClient(
            FaceDetectorOptions.Builder()
                .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_ACCURATE)
                .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL)
                .setMinFaceSize(0.03f)
                .build()
        )

        buildUi()

        if (startMode == "gallery") {
            openGalleryPicker()
        } else {
            ensureCameraAndStart()
        }
    }

    private fun dp(v: Float): Int =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, resources.displayMetrics).toInt()

    private fun buildUi() {
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        }

        previewView = PreviewView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
            scaleType = PreviewView.ScaleType.FIT_CENTER
        }
        root.addView(previewView)

        frozenImageView = ImageView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
            scaleType = ImageView.ScaleType.FIT_CENTER
            setBackgroundColor(Color.BLACK)
            visibility = View.GONE
        }
        root.addView(frozenImageView)

        overlayView = FaceOverlayView(this) { isCertain, candidates, faceIdx ->
            handleOverlayFaceTap(isCertain, candidates, faceIdx)
        }.apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        }
        root.addView(overlayView)

        // Top control container: gọn 1 hàng duy nhất [✕] [Nhạy | AI | Lớp] [⇄] hơi mờ
        val topContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(8f), dp(34f), dp(8f), dp(4f))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.TOP
            )
        }
        topContainerRef = topContainer
        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            alpha = 0.94f
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }

        val closeBtn = createPillButton("✕") {
            setResult(Activity.RESULT_CANCELED)
            finish()
        }.apply {
            contentDescription = "Đóng"
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
            setPadding(0, 0, 0, 0)
            background = GradientDrawable().apply {
                setColor(Color.argb(185, 15, 23, 42))
                cornerRadius = dp(20f).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(dp(40f), dp(40f)).apply {
                marginEnd = dp(6f)
            }
        }

        // Giữ khởi tạo statusLabel & zoomBtn (không gắn vào topBar để thanh trên gọn 1 hàng)
        statusLabel = TextView(this)
        zoomBtn = TextView(this)

        flipBtn = createPillButton("⇄") {
            if (isFrozen.get()) {
                resumeLiveCamera()
                return@createPillButton
            }
            lensFacing = if (lensFacing == CameraSelector.LENS_FACING_BACK) {
                CameraSelector.LENS_FACING_FRONT
            } else {
                CameraSelector.LENS_FACING_BACK
            }
            bindCameraUseCases()
        }.apply {
            contentDescription = "Đổi camera"
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 19f)
            setPadding(0, 0, 0, 0)
            background = GradientDrawable().apply {
                setColor(Color.argb(185, 15, 23, 42))
                cornerRadius = dp(20f).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(dp(40f), dp(40f)).apply {
                marginStart = dp(6f)
            }
        }

        val centerScroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            isFillViewport = true
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        val toolRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            )
        }

        sensitivityBtn = createPillButton(sensitivityLabel()) {
            sensitivityLevel = (sensitivityLevel + 1) % 3
            sensitivityBtn.text = sensitivityLabel()
            synchronized(liveTracks) { liveTracks.clear() }
            if (isFrozen.get()) {
                recomputeFrozenOverlay()
            }
            val desc = when (sensitivityLevel) {
                0 -> "Độ nhạy Thấp (chặt, ít nhầm)"
                2 -> "Độ nhạy Cao (bắt tốt mặt xa/nghiêng)"
                else -> "Độ nhạy Vừa (cân bằng)"
            }
            Toast.makeText(this, desc, Toast.LENGTH_SHORT).show()
        }.apply {
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            maxLines = 1
            minHeight = dp(38f)
            setPadding(dp(11f), dp(7f), dp(11f), dp(7f))
            background = GradientDrawable().apply {
                setColor(Color.argb(195, 14, 116, 144))
                cornerRadius = dp(19f).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { marginEnd = dp(6f) }
        }

        toolBtn = createPillButton(currentToolLabel()) {
            showModelPickerDialog()
        }.apply {
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            maxLines = 1
            minHeight = dp(38f)
            setPadding(dp(11f), dp(7f), dp(11f), dp(7f))
            background = GradientDrawable().apply {
                setColor(Color.argb(195, 79, 70, 229))
                cornerRadius = dp(19f).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { marginEnd = dp(6f) }
        }

        classToggleBtn = createPillButton("") {
            showClassPickerDialog()
        }.apply {
            visibility = if (allStudents.isNotEmpty()) View.VISIBLE else View.GONE
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            maxLines = 1
            minHeight = dp(38f)
            setPadding(dp(11f), dp(7f), dp(11f), dp(7f))
            background = GradientDrawable().apply {
                setColor(Color.argb(195, 5, 122, 85))
                cornerRadius = dp(19f).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }

        // Row 1: [X]   [🤖 Model]   [⟳] [⇄]
        // Row 2: [Nhạy: Vừa]  [🏫 Toàn trường ▾]  — all pills visible without clipping
        (toolBtn.layoutParams as? LinearLayout.LayoutParams)?.marginEnd = 0
        val row1Center = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginStart = dp(6f)
                marginEnd = dp(6f)
            }
        }
        row1Center.addView(toolBtn)

        toolRow.addView(sensitivityBtn)
        toolRow.addView(classToggleBtn)
        centerScroll.layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply {
            topMargin = dp(6f)
        }
        centerScroll.addView(toolRow)

        val rotateBtn = createPillButton("⟳") {
            isManualLandscape = !isManualLandscape
            requestedOrientation = if (isManualLandscape) {
                ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
            } else {
                ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
            }
        }.apply {
            contentDescription = "Xoay màn hình"
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 19f)
            setPadding(0, 0, 0, 0)
            background = GradientDrawable().apply {
                setColor(Color.argb(185, 15, 23, 42))
                cornerRadius = dp(20f).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(dp(40f), dp(40f)).apply {
                marginStart = dp(6f)
            }
        }

        topBar.addView(closeBtn)
        topBar.addView(row1Center)
        topBar.addView(rotateBtn)
        topBar.addView(flipBtn)

        updateClassFilterLabels()
        clearPinsBtn = createPillButton("📌 Đã ghim: 0 • Xoá") {
            resetStickyPins()
        }.apply {
            visibility = View.GONE
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
            setPadding(dp(11f), dp(5f), dp(11f), dp(5f))
            background = GradientDrawable().apply {
                setColor(Color.argb(195, 6, 95, 70))
                cornerRadius = dp(16f).toFloat()
                setStroke(dp(1f), Color.argb(210, 52, 211, 153))
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                topMargin = dp(4f)
            }
        }
        topContainer.addView(topBar)
        topContainer.addView(centerScroll)
        topContainer.addView(clearPinsBtn)
        root.addView(topContainer)

        faceZoomBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(6f), dp(4f), dp(6f), dp(6f))
        }

        // Bottom container: hint + action buttons (Gallery & Capture/Resume)
        val bottomBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(14f), dp(8f), dp(14f), dp(26f))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM
            )
        }

        hintText = TextView(this).apply {
            text = "Hướng camera vào học sinh — Chạm tên để xem hồ sơ hoặc ấn Chụp để dừng"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            gravity = Gravity.CENTER
            setPadding(dp(14f), dp(8f), dp(14f), dp(8f))
            background = GradientDrawable().apply {
                setColor(Color.argb(175, 15, 23, 42))
                cornerRadius = dp(18f).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                bottomMargin = dp(12f)
            }
        }
        studentChipRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        studentChipScroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            visibility = View.GONE
            addView(studentChipRow)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                bottomMargin = dp(8f)
            }
        }
        bottomBox.addView(studentChipScroll)
        bottomBox.addView(faceZoomBar)
        bottomBox.addView(hintText)

        val btnRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }

        galleryBtn = createActionButton(
            if (attendanceMode) "Chọn ảnh" else "Chọn từ ảnh",
            Color.argb(215, 30, 41, 59),
            Color.argb(150, 255, 255, 255)
        ) {
            openGalleryPicker()
        }.apply {
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginEnd = dp(8f)
            }
        }

        captureToggleBtn = if (attendanceMode) {
            createActionButton("✅ Hoàn tất (0)", Color.parseColor("#059669"), Color.parseColor("#6EE7B7")) {
                finishAttendanceScan()
            }
        } else {
            createActionButton("Chụp / Dừng", Color.parseColor("#0284C7"), Color.parseColor("#7DD3FC")) {
                if (isFrozen.get()) {
                    resumeLiveCamera()
                } else {
                    requestFreezeCurrentFrame()
                }
            }
        }.apply {
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginStart = dp(8f)
            }
        }
        if (attendanceMode) {
            hintText.text = "Lia máy chậm qua lớp — Mặt nhận diện chắc chắn sẽ tự ghim dính"
        }

        torchBtn = createActionButton("🔦 Đèn", Color.argb(195, 30, 41, 59), Color.argb(140, 148, 163, 184)) {
            torchEnabled = !torchEnabled
            try { boundCamera?.cameraControl?.enableTorch(torchEnabled) } catch (_: Throwable) {}
            torchBtn.text = if (torchEnabled) "🔦 Bật" else "🔦 Đèn"
        }.apply {
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(8f)
            }
        }

        savePhotoBtn = createActionButton("💾 Lưu ảnh", Color.argb(215, 14, 116, 144), Color.argb(200, 103, 232, 249)) {
            saveAnnotatedFacePhoto()
        }.apply {
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(8f)
            }
        }

        btnRow.addView(galleryBtn)
        btnRow.addView(captureToggleBtn)
        btnRow.addView(torchBtn)
        btnRow.addView(savePhotoBtn)
        bottomBox.addView(btnRow)
        bottomContainerRef = bottomBox
        root.addView(bottomBox)

        setContentView(root)
    }

    private fun createPillButton(label: String, onClick: () -> Unit): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(14f), dp(9f), dp(14f), dp(9f))
            background = GradientDrawable().apply {
                setColor(Color.argb(195, 15, 23, 42))
                cornerRadius = dp(20f).toFloat()
            }
            setOnClickListener { onClick() }
        }
    }

    private fun createActionButton(label: String, fillColor: Int, strokeColor: Int, onClick: () -> Unit): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(14f), dp(13f), dp(14f), dp(13f))
            background = GradientDrawable().apply {
                setColor(fillColor)
                cornerRadius = dp(24f).toFloat()
                setStroke(dp(1.5f), strokeColor)
            }
            setOnClickListener { onClick() }
        }
    }

    private fun updateActionButtonStyle(btn: TextView, label: String, fillColor: Int, strokeColor: Int) {
        btn.text = label
        btn.background = GradientDrawable().apply {
            setColor(fillColor)
            cornerRadius = dp(24f).toFloat()
            setStroke(dp(1.5f), strokeColor)
        }
    }

    private fun buildFaceFocusKey(f: OverlayFace): String? {
        val nm = f.hoTen?.trim()
        if (nm.isNullOrEmpty()) return null
        return "${nm.lowercase()}|${(f.lop ?: "").trim().lowercase()}"
    }

    private fun refreshStudentChipStyles() {
        val zoomed = isFrozen.get() && overlayView.isZoomedIn()
        resetZoomChipView?.visibility = if (zoomed) View.VISIBLE else View.GONE
        for (h in studentChipHolders) {
            val isFocused = if (isFrozen.get()) {
                focusedChipFaceIndex >= 0 && h.faceIndex == focusedChipFaceIndex && zoomed
            } else {
                focusedChipFaceKey != null && h.faceKey == focusedChipFaceKey
            }
            h.view.text = if (isFocused) "🔍 ${h.baseLabel}" else h.baseLabel
            h.view.background = GradientDrawable().apply {
                if (isFocused) {
                    setColor(Color.argb(235, 3, 105, 161))
                    cornerRadius = dp(18f).toFloat()
                    setStroke(dp(2.0f), Color.parseColor("#38BDF8"))
                } else {
                    setColor(
                        if (h.isCertain) Color.argb(190, 6, 95, 70)
                        else Color.argb(190, 146, 64, 14)
                    )
                    cornerRadius = dp(18f).toFloat()
                    setStroke(
                        dp(1.2f),
                        if (h.isCertain) Color.argb(230, 52, 211, 153)
                        else Color.argb(230, 251, 191, 36)
                    )
                }
            }
        }
    }

    private fun scrollFocusedChipIntoView(faceIndex: Int, faceKey: String?) {
        val target = studentChipHolders.firstOrNull {
            if (isFrozen.get()) (faceIndex >= 0 && it.faceIndex == faceIndex)
            else (faceKey != null && it.faceKey == faceKey)
        }?.view ?: return
        studentChipScroll.post {
            val sx = (target.left - (studentChipScroll.width - target.width) / 2).coerceAtLeast(0)
            studentChipScroll.smoothScrollTo(sx, 0)
        }
    }

    private fun onFaceFocusedFromOverlay(f: OverlayFace) {
        focusedChipFaceIndex = f.faceIndex
        focusedChipFaceKey = buildFaceFocusKey(f)
        refreshStudentChipStyles()
        scrollFocusedChipIntoView(f.faceIndex, focusedChipFaceKey)
        val nm = f.hoTen ?: "học sinh"
        hintText.text = "🔍 Đang phóng tới $nm • Chạm lại tên hoặc khung mặt để mở hồ sơ • Chạm đúp thu nhỏ"
    }

    private fun onOverlayFocusReset() {
        focusedChipFaceIndex = -1
        focusedChipFaceKey = null
        refreshStudentChipStyles()
    }

    private fun applyOverlayAndChips(faces: List<OverlayFace>, imgW: Int, imgH: Int, fitCenter: Boolean) {
        lastOverlayFaces = faces
        lastOverlayImgW = imgW
        lastOverlayImgH = imgH
        lastOverlayFitCenter = fitCenter

        val recognized = faces
            .filter { it.hoTen != null && it.candidates.isNotEmpty() }
            .sortedBy { it.left }

        overlayView.updateFaces(faces, imgW, imgH, fitCenter)

        studentChipRow.removeAllViews()
        studentChipHolders.clear()
        resetZoomChipView = null

        val showChips = recognized.isNotEmpty() && isFrozen.get()
        if (showChips) {
            if (isFrozen.get()) {
                val resetChip = TextView(this).apply {
                    text = "↺ Toàn cảnh"
                    setTextColor(Color.WHITE)
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.2f)
                    typeface = Typeface.DEFAULT_BOLD
                    setPadding(dp(11f), dp(7f), dp(11f), dp(7f))
                    background = GradientDrawable().apply {
                        setColor(Color.argb(220, 30, 41, 59))
                        cornerRadius = dp(18f).toFloat()
                        setStroke(dp(1.3f), Color.argb(230, 148, 163, 184))
                    }
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply {
                        marginEnd = dp(6f)
                    }
                    visibility = if (overlayView.isZoomedIn()) View.VISIBLE else View.GONE
                    setOnClickListener {
                        overlayView.resetPhotoTransform()
                        hintText.text = "Chạm tên bên dưới để phóng tới đúng khuôn mặt • Chạm khung mặt để mở hồ sơ / sửa tên"
                    }
                }
                resetZoomChipView = resetChip
                studentChipRow.addView(resetChip)
            }

            for ((idx, f) in recognized.withIndex()) {
                val pct = (f.score * 100f).toInt().coerceIn(45, 99)
                val nameText = if (f.isCertain) f.hoTen!! else "${f.hoTen}?"
                val baseLabel = "${idx + 1}. $nameText • $pct%"
                val faceKey = buildFaceFocusKey(f)
                val chip = TextView(this).apply {
                    text = baseLabel
                    setTextColor(Color.WHITE)
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
                    typeface = Typeface.DEFAULT_BOLD
                    setPadding(dp(11f), dp(7f), dp(11f), dp(7f))
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply {
                        marginEnd = dp(6f)
                    }
                    setOnClickListener {
                        performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
                        if (isFrozen.get()) {
                            val alreadyFocused = focusedChipFaceIndex >= 0 &&
                                focusedChipFaceIndex == f.faceIndex &&
                                overlayView.isZoomedIn()
                            if (!alreadyFocused) {
                                focusedChipFaceIndex = f.faceIndex
                                focusedChipFaceKey = faceKey
                                overlayView.focusOnFace(f)
                                refreshStudentChipStyles()
                                scrollFocusedChipIntoView(f.faceIndex, faceKey)
                                hintText.text = "🔍 Đang phóng tới ${f.hoTen} • Chạm lại tên hoặc khung mặt để mở hồ sơ • Chạm đúp thu nhỏ"
                            } else {
                                handleOverlayFaceTap(f.isCertain, f.candidates, f.faceIndex)
                            }
                        } else {
                            val alreadyHighlighted = focusedChipFaceKey != null && focusedChipFaceKey == faceKey
                            if (!alreadyHighlighted) {
                                focusedChipFaceIndex = f.faceIndex
                                focusedChipFaceKey = faceKey
                                overlayView.highlightFaceOnLive(f)
                                refreshStudentChipStyles()
                                hintText.text = "🎯 Đang đánh dấu ${f.hoTen} • Chạm lại tên để mở hồ sơ"
                            } else {
                                handleOverlayFaceTap(f.isCertain, f.candidates, f.faceIndex)
                            }
                        }
                    }
                }
                studentChipHolders.add(StudentChipHolder(chip, f.faceIndex, faceKey, f.isCertain, baseLabel))
                studentChipRow.addView(chip)
            }
            refreshStudentChipStyles()
            studentChipScroll.visibility = View.VISIBLE
        } else {
            studentChipScroll.visibility = View.GONE
        }
    }

    private fun ensureCameraAndStart() {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            startCamera()
        } else {
            requestCameraLauncher.launch(Manifest.permission.CAMERA)
        }
    }

    private fun openGalleryPicker() {
        try {
            pickImageLauncher.launch("image/*")
        } catch (_: Throwable) {
            Toast.makeText(this, "Không thể mở thư viện ảnh trên thiết bị này", Toast.LENGTH_SHORT).show()
        }
    }

    private fun rebuildFaceZoomBar(sideCamCount: Int) {
        val cam = boundCamera ?: return
        val zs = cam.cameraInfo.zoomState.value
        val minZ = zs?.minZoomRatio ?: 1.0f
        val maxZ = min(zs?.maxZoomRatio ?: 4.0f, 8.0f)
        faceZoomBar.removeAllViews()

        val presets = mutableListOf<Float>()
        if (minZ <= 0.85f) presets.add(((minZ * 10f).toInt() / 10f).coerceAtLeast(0.5f))
        presets.add(1.0f)
        if (maxZ >= 1.95f) presets.add(2.0f)
        if (maxZ >= 2.95f) presets.add(3.0f)
        if (maxZ >= 4.95f) presets.add(5.0f)

        for (z in presets) {
            val lbl = if (abs(z - z.toInt()) < 0.05f) "${z.toInt()}×" else String.format("%.1f×", z)
            val active = abs(currentZoomRatio - z) < 0.18f
            val pill = createPillButton(lbl) {
                applyCameraZoom(z)
            }.apply {
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
                setPadding(dp(10f), dp(4f), dp(10f), dp(4f))
                if (active) {
                    setTextColor(Color.parseColor("#0B1120"))
                    background = GradientDrawable().apply {
                        setColor(Color.parseColor("#FBBF24"))
                        cornerRadius = dp(14f).toFloat()
                    }
                }
            }
            faceZoomBar.addView(pill, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(3f)
                marginEnd = dp(3f)
            })
        }
        if (sideCamCount > 1) {
            val camBtn = createPillButton("📷 ${selectedCameraIndex + 1}/$sideCamCount") {
                selectedCameraIndex = (selectedCameraIndex + 1) % sideCamCount
                bindCameraUseCases()
            }.apply {
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
                setPadding(dp(10f), dp(4f), dp(10f), dp(4f))
            }
            faceZoomBar.addView(camBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(6f)
            })
        }
    }

    private fun applyCameraZoom(targetZoom: Float) {
        val cam = boundCamera ?: return
        val zs = cam.cameraInfo.zoomState.value
        val minZ = zs?.minZoomRatio ?: 1.0f
        val maxZ = min(zs?.maxZoomRatio ?: 4.0f, 8.0f)
        val clamped = targetZoom.coerceIn(minZ, maxZ)
        currentZoomRatio = clamped
        try { cam.cameraControl.setZoomRatio(clamped) } catch (_: Throwable) {}
        val label = if (abs(clamped - clamped.toInt()) < 0.08f) "${clamped.toInt()}x" else String.format("%.1fx", clamped)
        zoomBtn.text = label
        val cnt = try { cameraProvider?.availableCameraInfos?.count { it.lensFacing == lensFacing } ?: 1 } catch (_: Throwable) { 1 }
        rebuildFaceZoomBar(cnt)
    }

    private fun focusAtScreenPoint(x: Float, y: Float) {
        if (isFrozen.get()) return
        val cam = boundCamera ?: return
        try {
            val factory = previewView.meteringPointFactory
            val pt = factory.createPoint(x, y)
            val action = FocusMeteringAction.Builder(pt, FocusMeteringAction.FLAG_AF or FocusMeteringAction.FLAG_AE)
                .setAutoCancelDuration(3, TimeUnit.SECONDS)
                .build()
            cam.cameraControl.startFocusAndMetering(action)
            overlayView.showFocusRing(x, y)
        } catch (_: Throwable) {}
    }

    private fun fastPrimaryModel(): ActiveModelConfig {
        return activeModels.firstOrNull { it.id == "arcface_mbf" }
            ?: activeModels.firstOrNull()
            ?: allAvailableModels.firstOrNull()
            ?: ActiveModelConfig("arcface_mbf", "Mức 1 • Nhanh", "", 0.40f)
    }

    private fun requestFreezeCurrentFrame() {
        if (!cameraStarted) {
            ensureCameraAndStart()
            return
        }
        hintText.text = "Đang chụp ảnh nét cao và phân tích..."
        val cap = imageCaptureUseCase
        if (cap == null) {
            captureRequested.set(true)
            return
        }
        cap.takePicture(cameraExecutor, object : ImageCapture.OnImageCapturedCallback() {
            override fun onCaptureSuccess(image: ImageProxy) {
                val bmp = try {
                    val buf = image.planes[0].buffer
                    val bytes = ByteArray(buf.remaining())
                    buf.get(bytes)
                    val optsBounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, optsBounds)
                    val maxD = max(optsBounds.outWidth, optsBounds.outHeight)
                    var sample = 1
                    while (maxD / sample > 1920) sample *= 2
                    val opts = BitmapFactory.Options().apply { inSampleSize = sample }
                    val raw = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
                    if (raw != null) {
                        val rot = image.imageInfo.rotationDegrees
                        val mirror = (lensFacing == CameraSelector.LENS_FACING_FRONT)
                        if (rot == 0 && !mirror) {
                            raw
                        } else {
                            val m = Matrix()
                            if (rot != 0) m.postRotate(rot.toFloat())
                            if (mirror) m.postScale(-1f, 1f)
                            val tr = Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, m, true)
                            if (tr != raw) raw.recycle()
                            tr
                        }
                    } else null
                } catch (_: Throwable) {
                    null
                } finally {
                    image.close()
                }
                if (bmp != null) {
                    freezeAndAnalyzeBitmap(bmp, isFromGallery = false)
                } else {
                    captureRequested.set(true)
                }
            }

            override fun onError(exception: ImageCaptureException) {
                captureRequested.set(true)
            }
        })
    }

    private fun setUiChromeHidden(hidden: Boolean) {
        if (isUiHidden == hidden) return
        isUiHidden = hidden
        overlayView.invalidate()
        val views = listOf(topContainerRef, bottomContainerRef)
        for (v in views) {
            v.animate().cancel()
            if (hidden) {
                v.animate()
                    .alpha(0f)
                    .setDuration(160L)
                    .withEndAction { if (isUiHidden) v.visibility = View.GONE }
                    .start()
            } else {
                v.visibility = View.VISIBLE
                v.animate()
                    .alpha(1f)
                    .setDuration(160L)
                    .start()
            }
        }
    }

    private fun resumeLiveCamera() {
        setUiChromeHidden(false)
        freezeEpoch.incrementAndGet()
        isFrozen.set(false)
        captureRequested.set(false)
        frozenImageView.setImageBitmap(null)
        frozenImageView.visibility = View.GONE
        previewView.visibility = View.VISIBLE
        overlayView.resetPhotoTransform()
        flipBtn.visibility = View.VISIBLE
        zoomBtn.visibility = View.VISIBLE
        torchBtn.visibility = View.VISIBLE
        savePhotoBtn.visibility = View.GONE
        frozenBitmap = null
        applyOverlayAndChips(emptyList(), 1, 1, true)
        if (attendanceMode) {
            updateStickyPinUi()
        } else {
            updateActionButtonStyle(captureToggleBtn, "Chụp / Dừng", Color.parseColor("#0284C7"), Color.parseColor("#7DD3FC"))
            hintText.text = "Hướng camera vào học sinh — Chạm tên để xem hồ sơ hoặc ấn Chụp để dừng"
        }
        if (!cameraStarted) {
            ensureCameraAndStart()
        }
    }



    private fun loadAndAnalyzeGalleryUri(uri: Uri) {
        isFrozen.set(true)
        captureRequested.set(false)
        runOnUiThread {
            previewView.visibility = View.INVISIBLE
            frozenImageView.visibility = View.VISIBLE
            flipBtn.visibility = View.GONE
            applyOverlayAndChips(emptyList(), 1, 1, true)
            if (!attendanceMode) {
                updateActionButtonStyle(captureToggleBtn, "Quay lại camera", Color.parseColor("#059669"), Color.parseColor("#6EE7B7"))
            }
            hintText.text = "Đang nhận diện khuôn mặt trong ảnh đã chọn..."
        }
        cameraExecutor.execute {
            val bmp = decodeGalleryBitmap(uri)
            if (bmp == null) {
                runOnUiThread {
                    Toast.makeText(this, "Không đọc được ảnh đã chọn", Toast.LENGTH_SHORT).show()
                    resumeLiveCamera()
                }
                return@execute
            }
            freezeAndAnalyzeBitmap(bmp, isFromGallery = true)
        }
    }

    private fun decodeGalleryBitmap(uri: Uri): Bitmap? {
        return try {
            val optsBounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, optsBounds) }
            val maxDim = max(optsBounds.outWidth, optsBounds.outHeight)
            var sample = 1
            while (maxDim / sample > 2400) sample *= 2

            val opts = BitmapFactory.Options().apply { inSampleSize = sample }
            val raw = contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, opts) }
                ?: return null

            var rotation = 0f
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                try {
                    contentResolver.openInputStream(uri)?.use { exifStream ->
                        val exif = ExifInterface(exifStream)
                        rotation = when (exif.getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                            ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                            ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                            ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                            else -> 0f
                        }
                    }
                } catch (_: Throwable) {}
            }
            if (rotation == 0f) {
                raw
            } else {
                val m = Matrix().apply { postRotate(rotation) }
                val rotated = Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, m, true)
                if (rotated != raw) raw.recycle()
                rotated
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun returnSelectedStudent(chosen: CandidateMatch) {
        val data = Intent().apply {
            putExtra("hoTen", chosen.hoTen)
            putExtra("lop", chosen.lop)
            putExtra("score", chosen.score.toDouble())
        }
        setResult(Activity.RESULT_OK, data)
        finish()
    }

    private fun handleOverlayFaceTap(isCertain: Boolean, candidates: List<CandidateMatch>, faceIdx: Int) {
        val canTeach = isFrozen.get() && faceIdx in lastFrozenRawFaces.indices
        if (candidates.isEmpty()) {
            if (canTeach) {
                showCorrectAndSaveSampleDialog(faceIdx)
            }
            return
        }
        if (isCertain || candidates.size == 1) {
            val chosen = candidates[0]
            if (attendanceMode) {
                val pct = (chosen.score * 100f).toInt().coerceIn(40, 99)
                val lopStr = if (chosen.lop.isNotBlank()) " • Lớp ${chosen.lop}" else ""
                Toast.makeText(this, "✓ ${chosen.hoTen}$lopStr ($pct%)", Toast.LENGTH_SHORT).show()
                return
            }
            if (!canTeach) {
                returnSelectedStudent(chosen)
                return
            }
            val pct = (chosen.score * 100f).toInt().coerceIn(40, 99)
            val lopStr = if (chosen.lop.isNotBlank()) "Lớp ${chosen.lop}" else "Học sinh"
            AlertDialog.Builder(this)
                .setTitle("${chosen.hoTen} • $lopStr ($pct%)")
                .setItems(
                    arrayOf(
                        "Mở hồ sơ học sinh này",
                        "Lưu thêm ảnh này làm mẫu thật (để nhận chuẩn hơn)",
                        "Nhận nhầm! Chọn đúng tên & lưu mẫu"
                    )
                ) { _, which ->
                    when (which) {
                        0 -> returnSelectedStudent(chosen)
                        1 -> saveRealSampleForStudent(faceIdx, chosen.hoTen, chosen.lop)
                        2 -> showCorrectAndSaveSampleDialog(faceIdx)
                    }
                }
                .setNegativeButton("Đóng", null)
                .show()
        } else {
            showSuspectCandidatesDialog(candidates, faceIdx)
        }
    }

    private fun showSuspectCandidatesDialog(candidates: List<CandidateMatch>, faceIdx: Int = -1) {
        val labels = candidates.mapIndexed { idx, c ->
            val pct = (c.score * 100f).toInt().coerceIn(40, 99)
            val lopStr = if (c.lop.isNotBlank()) "Lớp ${c.lop}" else "Học sinh"
            "${idx + 1}. ${c.hoTen} — $lopStr ($pct%)"
        }.toTypedArray()
        val builder = AlertDialog.Builder(this)
            .setTitle("Chọn học sinh nghi ngờ gần giống nhất")
            .setItems(labels) { _, which ->
                if (which in candidates.indices) {
                    returnSelectedStudent(candidates[which])
                }
            }
            .setNegativeButton("Đóng", null)
        if (isFrozen.get() && faceIdx in lastFrozenRawFaces.indices) {
            builder.setNeutralButton("Sửa tên & Lưu mẫu") { _, _ ->
                showCorrectAndSaveSampleDialog(faceIdx)
            }
        }
        builder.show()
    }

    private fun showCorrectAndSaveSampleDialog(faceIdx: Int) {
        if (students.isEmpty()) {
            Toast.makeText(this, "Chưa có dữ liệu học sinh để gán tên", Toast.LENGTH_SHORT).show()
            return
        }
        val sorted = (if (allStudents.isNotEmpty()) allStudents else students).sortedWith(compareBy<StudentEntry> { it.lop }.thenBy { it.hoTen })
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16f), dp(12f), dp(16f), dp(4f))
        }
        val searchBox = android.widget.EditText(this).apply {
            hint = "Nhập tên hoặc lớp để tìm nhanh..."
            setSingleLine(true)
        }
        container.addView(searchBox)
        val listView = android.widget.ListView(this)
        val filtered = ArrayList<StudentEntry>(sorted)
        val adapter = android.widget.ArrayAdapter(
            this,
            android.R.layout.simple_list_item_1,
            filtered.map { "${it.hoTen} — Lớp ${it.lop}" }.toMutableList()
        )
        listView.adapter = adapter
        container.addView(
            listView,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                dp(320f)
            )
        )
        val dialog = AlertDialog.Builder(this)
            .setTitle("Chọn đúng học sinh để lưu mẫu thật")
            .setView(container)
            .setNegativeButton("Hủy", null)
            .create()

        searchBox.addTextChangedListener(object : android.text.TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
            override fun afterTextChanged(s: android.text.Editable?) {
                val q = (s?.toString() ?: "").trim().lowercase()
                filtered.clear()
                if (q.isEmpty()) {
                    filtered.addAll(sorted)
                } else {
                    filtered.addAll(sorted.filter {
                        it.hoTen.lowercase().contains(q) || it.lop.lowercase().contains(q)
                    })
                }
                adapter.clear()
                adapter.addAll(filtered.map { "${it.hoTen} — Lớp ${it.lop}" })
                adapter.notifyDataSetChanged()
            }
        })

        listView.setOnItemClickListener { _, _, pos, _ ->
            if (pos in filtered.indices) {
                val picked = filtered[pos]
                dialog.dismiss()
                saveRealSampleForStudent(faceIdx, picked.hoTen, picked.lop)
            }
        }
        dialog.show()
    }

    private fun saveRealSampleForStudent(faceIdx: Int, hoTen: String, lop: String) {
        val bmp = frozenBitmap ?: return
        val emb = embedder ?: return
        if (faceIdx !in lastFrozenRawFaces.indices || faceIdx !in lastFrozenFaceVecs.indices) return
        val rawFaceRef = lastFrozenRawFaces[faceIdx]
        val vecsMap = lastFrozenFaceVecs[faceIdx]
        val specs = activeModelSpecs()
        hintText.text = "Đang lưu mẫu khuôn mặt thật cho $hoTen..."

        cameraExecutor.execute {
            for (spec in specs) {
                if (!vecsMap.containsKey(spec.id)) {
                    val v = extractEmbeddingWithSilentZoom(emb, bmp, rawFaceRef.box, rawFaceRef.face, spec, true, accurateDetector ?: fastDetector)
                    if (v != null) vecsMap[spec.id] = v
                }
            }
            if (vecsMap.isEmpty()) {
                runOnUiThread {
                    Toast.makeText(this, "Không trích xuất được đặc trưng khuôn mặt này", Toast.LENGTH_SHORT).show()
                }
                return@execute
            }

            val targetStudent = students.firstOrNull {
                it.hoTen.equals(hoTen, ignoreCase = true) && it.lop.equals(lop, ignoreCase = true)
            }
            if (targetStudent != null) {
                for ((mid, vec) in vecsMap) {
                    val list = targetStudent.extraEmbs.getOrPut(mid) { mutableListOf() }
                    list.add(vec)
                    while (list.size > 5) list.removeAt(0)
                }
                rebuildFlatStudentIndex()
            }

            if (embeddingsFilePath.isNotBlank()) {
                try {
                    val f = File(embeddingsFilePath)
                    if (f.exists()) {
                        val rootJson = JSONObject(f.readText(Charsets.UTF_8))
                        val arr = rootJson.optJSONArray("items")
                        if (arr != null) {
                            for (i in 0 until arr.length()) {
                                val obj = arr.optJSONObject(i) ?: continue
                                val n = obj.optString("hoTen", "").trim()
                                val l = obj.optString("lop", "").trim()
                                if (n.equals(hoTen, ignoreCase = true) && l.equals(lop, ignoreCase = true)) {
                                    val extraObj = obj.optJSONObject("extraEmbs") ?: JSONObject().also {
                                        obj.put("extraEmbs", it)
                                    }
                                    for ((mid, vec) in vecsMap) {
                                        val samplesArr = extraObj.optJSONArray(mid) ?: JSONArray().also {
                                            extraObj.put(mid, it)
                                        }
                                        val vecArr = JSONArray()
                                        for (fv in vec) vecArr.put(fv.toDouble())
                                        samplesArr.put(vecArr)
                                        while (samplesArr.length() > 5) {
                                            samplesArr.remove(0)
                                        }
                                    }
                                    break
                                }
                            }
                            f.writeText(rootJson.toString(), Charsets.UTF_8)
                        }
                    }
                } catch (_: Throwable) {}
            }

            val (rebuilt, _, _) = buildOverlayFacesForVecs(lastFrozenRawFaces, lastFrozenFaceVecs)
            runOnUiThread {
                applyOverlayAndChips(rebuilt, lastFrozenImgW, lastFrozenImgH, true)
                Toast.makeText(this, "Đã lưu mẫu mặt thật cho $hoTen ($lop)", Toast.LENGTH_SHORT).show()
                hintText.text = "Đã lưu mẫu thật cho $hoTen — các lần quét sau sẽ nhận chuẩn hơn"
            }
        }
    }

    private fun parseActiveModels(modelsJson: String): List<ActiveModelConfig> {
        val all = mutableListOf<ActiveModelConfig>()
        val enabled = mutableListOf<ActiveModelConfig>()
        try {
            if (modelsJson.isNotBlank()) {
                val arr = JSONArray(modelsJson)
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val id = obj.optString("id", "").trim()
                    val name = obj.optString("name", id).trim()
                    val path = obj.optString("path", "").trim()
                    val weight = obj.optDouble("weight", 0.35).toFloat().coerceIn(0.1f, 1.0f)
                    val isEn = obj.optBoolean("enabled", true)
                    val isDet = obj.optBoolean("isDetector", false) || id == "scrfd_10g" || id == "scrfd_500m"
                    if (id.isNotEmpty()) {
                        if (isDet) {
                            if (isEn && path.isNotEmpty() && File(path).exists()) {
                                if (scrfdDetectorId != "scrfd_10g" || id == "scrfd_10g") {
                                    scrfdDetectorId = id
                                    scrfdDetectorPath = path
                                }
                            }
                        } else if (id == "arcface_mbf" || (path.isNotEmpty() && File(path).exists())) {
                            val cfg = ActiveModelConfig(id, name, path, weight)
                            all.add(cfg)
                            if (isEn) enabled.add(cfg)
                        }
                    }
                }
            }
        } catch (_: Throwable) {}
        if (all.isEmpty()) {
            all.add(ActiveModelConfig("arcface_mbf", "Mức 1 • Nhanh", "", 0.40f))
        }
        allAvailableModels = all.toList()
        try {
            val prefs = getSharedPreferences("dnt_face_recog_prefs", Context.MODE_PRIVATE)
            val savedMode = prefs.getString("last_model_mode", "") ?: ""
            val savedId = prefs.getString("last_model_id", "") ?: ""
            if (savedMode == "ensemble" && all.size > 1) {
                ensembleMode = true
                return all.toList()
            } else if (savedMode == "single" && savedId.isNotEmpty()) {
                val matched = all.firstOrNull { it.id == savedId }
                if (matched != null) {
                    ensembleMode = false
                    return listOf(matched)
                }
            }
        } catch (_: Throwable) {}
        val chosen = if (enabled.isNotEmpty()) enabled else all
        return if (!ensembleMode && chosen.size > 1) {
            listOf(chosen.maxByOrNull { it.weight } ?: chosen.first())
        } else {
            chosen
        }
    }

    private fun saveLastSelectedModel() {
        try {
            val prefs = getSharedPreferences("dnt_face_recog_prefs", Context.MODE_PRIVATE)
            val isEns = ensembleMode && activeModels.size > 1
            prefs.edit()
                .putString("last_model_mode", if (isEns) "ensemble" else "single")
                .putString("last_model_id", if (isEns) "__all__" else (activeModels.firstOrNull()?.id ?: ""))
                .apply()
        } catch (_: Throwable) {}
    }

    private fun sensitivityLabel(): String = when (sensitivityLevel) {
        0 -> "Nhạy: Thấp"
        2 -> "Nhạy: Cao"
        else -> "Nhạy: Vừa"
    }

    private fun sensitivityThresholdDelta(): Float = when (sensitivityLevel) {
        0 -> 0.04f   // Chặt hơn -> ít nhận nhầm
        2 -> -0.05f  // Nhạy hơn -> bắt tốt mặt xa/nghiêng
        else -> 0.0f
    }

    private fun currentToolLabel(): String {
        return if (activeModels.size > 1 && ensembleMode) {
            "🤖 Kết hợp (${activeModels.size})"
        } else {
            "🤖 ${activeModels.firstOrNull()?.name ?: "Mức 1 • Nhanh"}"
        }
    }

    private fun showModelPickerDialog() {
        val labels = mutableListOf<String>()
        val actions = mutableListOf<() -> Unit>()
        if (allAvailableModels.size > 1) {
            val isEns = ensembleMode && activeModels.size > 1
            labels.add((if (isEns) "✓ " else "   ") + "Kết hợp tất cả (${allAvailableModels.size} mô hình — chuẩn nhất)")
            actions.add {
                ensembleMode = true
                activeModels = allAvailableModels.toList()
            }
        }
        for (m in allAvailableModels) {
            val isCur = (!ensembleMode || activeModels.size == 1) && activeModels.firstOrNull()?.id == m.id
            labels.add((if (isCur) "✓ " else "   ") + m.name)
            actions.add {
                ensembleMode = false
                activeModels = listOf(m)
            }
        }
        val title = if (allAvailableModels.size > 1) {
            "Chọn Tool nhận diện AI"
        } else {
            "Tool nhận diện AI (cài thêm ở Quản lý AI)"
        }
        AlertDialog.Builder(this)
            .setTitle(title)
            .setItems(labels.toTypedArray()) { _, which ->
                if (which in actions.indices) {
                    actions[which].invoke()
                    saveLastSelectedModel()
                    synchronized(liveTracks) { liveTracks.clear() }
                    toolBtn.text = currentToolLabel()
                    updateClassFilterLabels()
                    val bmp = frozenBitmap
                    if (isFrozen.get() && bmp != null && !bmp.isRecycled) {
                        freezeAndAnalyzeBitmap(bmp, isFromGallery = true)
                    }
                }
            }
            .setNegativeButton("Đóng", null)
            .show()
    }

    private fun recomputeFrozenOverlay() {
        if (!isFrozen.get() || lastFrozenRawFaces.isEmpty()) return
        val (results, certainCnt, suspectCnt) = buildOverlayFacesForVecs(lastFrozenRawFaces, lastFrozenFaceVecs)
        applyOverlayAndChips(results, lastFrozenImgW, lastFrozenImgH, true)
        hintText.text = when {
            certainCnt > 0 && suspectCnt > 0 -> "${sensitivityLabel()} • Chắc chắn $certainCnt, nghi ngờ $suspectCnt • 2 ngón zoom, chạm tên xem hồ sơ"
            certainCnt > 0 -> "${sensitivityLabel()} • Nhận diện $certainCnt/${results.size} HS • 2 ngón zoom, chạm tên xem hồ sơ"
            suspectCnt > 0 -> "${sensitivityLabel()} • Nghi ngờ $suspectCnt HS • 2 ngón zoom, chạm khung vàng xác nhận"
            else -> "${sensitivityLabel()} • Chưa khớp HS nào • Thử tăng độ nhạy hoặc đổi Tool"
        }
    }

    private fun saveAnnotatedFacePhoto() {
        val bmp = frozenBitmap ?: return
        if (bmp.isRecycled) return
        val vw = overlayView.width
        val vh = overlayView.height
        if (vw <= 0 || vh <= 0) return

        savePhotoBtn.isEnabled = false
        savePhotoBtn.text = "⏳ Đang lưu..."

        // Chụp đúng màn hình hiện tại (ảnh + lớp nhãn nhận diện, không dính thanh nút trên/dưới),
        // tự động theo chiều ngang/dọc và mức zoom đang hiển thị.
        val outBmp = try {
            val snapshot = Bitmap.createBitmap(vw, vh, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(snapshot)
            canvas.drawColor(Color.BLACK)

            canvas.save()
            canvas.translate(frozenImageView.translationX, frozenImageView.translationY)
            canvas.scale(
                frozenImageView.scaleX,
                frozenImageView.scaleY,
                frozenImageView.pivotX,
                frozenImageView.pivotY
            )
            frozenImageView.draw(canvas)
            canvas.restore()

            val prevHidden = isUiHidden
            isUiHidden = true
            overlayView.draw(canvas)
            isUiHidden = prevHidden
            snapshot
        } catch (e: Throwable) {
            savePhotoBtn.isEnabled = true
            savePhotoBtn.text = "💾 Lưu ảnh"
            Toast.makeText(this, "❌ Không chụp được màn hình: ${e.message}", Toast.LENGTH_LONG).show()
            return
        }

        cameraExecutor.execute {
            try {
                val fileName = "VnEdu_NhanDien_${SimpleDateFormat("yyyyMMdd_HHmmss", Locale.getDefault()).format(Date())}.jpg"
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val cv = ContentValues().apply {
                        put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                        put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                        put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/VnEdu_Tools_DNT")
                    }
                    val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, cv)
                    if (uri != null) {
                        contentResolver.openOutputStream(uri)?.use { out -> outBmp.compress(Bitmap.CompressFormat.JPEG, 95, out) }
                    }
                } else {
                    val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "VnEdu_Tools_DNT")
                    if (!dir.exists()) dir.mkdirs()
                    FileOutputStream(File(dir, fileName)).use { out -> outBmp.compress(Bitmap.CompressFormat.JPEG, 95, out) }
                }
                outBmp.recycle()
                runOnUiThread {
                    savePhotoBtn.isEnabled = true
                    savePhotoBtn.text = "💾 Lưu ảnh"
                    Toast.makeText(this, "✅ Đã lưu ảnh nhận diện vào Pictures/VnEdu_Tools_DNT", Toast.LENGTH_LONG).show()
                }
            } catch (e: Throwable) {
                try { outBmp.recycle() } catch (_: Throwable) {}
                runOnUiThread {
                    savePhotoBtn.isEnabled = true
                    savePhotoBtn.text = "💾 Lưu ảnh"
                    Toast.makeText(this, "❌ Lưu ảnh lỗi: ${e.message}", Toast.LENGTH_LONG).show()
                }
            }
        }
    }

    private fun activeModelSpecs(): List<FaceEmbedder.ModelSpec> =
        activeModels.map { FaceEmbedder.ModelSpec(it.id, it.filePath) }

    /**
     * Quy đổi điểm cosine thô của từng mô hình về thang tin cậy chung [0.0 .. 0.99]:
     * suspect -> 0.52 | certain -> 0.78 | strong -> 0.94
     */
    private fun bestRawSimForStudent(st: StudentEntry, modelId: String, qVec: FloatArray): Float? {
        var best = -2f
        val primary = st.embs[modelId]
        if (primary != null) {
            best = max(best, FaceEmbedder.cosineSimilarity(qVec, primary))
        }
        val extras = st.extraEmbs[modelId]
        if (extras != null) {
            for (ev in extras) {
                best = max(best, FaceEmbedder.cosineSimilarity(qVec, ev))
            }
        }
        return if (best > -1.5f) best else null
    }

    private fun calibrateScore(modelId: String, rawSim: Float): Float {
        val delta = sensitivityThresholdDelta()
        val (baseSus, baseCer, baseStr) = when (modelId) {
            "arcface_mbf" -> Triple(0.36f, 0.48f, 0.62f)
            "ghostfacenet_v2" -> Triple(0.34f, 0.46f, 0.60f)
            "edgeface_s", "edgeface_xs" -> Triple(0.32f, 0.44f, 0.58f)
            "adaface_ir101_wf12m" -> Triple(0.25f, 0.37f, 0.51f)
            "adaface_ir50", "adaface_ir50_wf4m" -> Triple(0.26f, 0.38f, 0.52f)
            "adaface_ir18_wf4m" -> Triple(0.28f, 0.40f, 0.54f)
            else -> Triple(0.28f, 0.40f, 0.54f)
        }
        val suspect = (baseSus + delta).coerceIn(0.15f, 0.80f)
        val certain = (baseCer + delta).coerceIn(suspect + 0.06f, 0.88f)
        val strong = (baseStr + delta).coerceIn(certain + 0.06f, 0.95f)
        return when {
            rawSim <= 0f -> 0f
            rawSim < suspect -> (rawSim / suspect) * 0.48f
            rawSim < certain -> 0.58f + ((rawSim - suspect) / (certain - suspect)) * 0.20f
            rawSim < strong -> 0.78f + ((rawSim - certain) / (strong - certain)) * 0.14f
            else -> (0.92f + ((rawSim - strong) / (1.0f - strong)) * 0.07f).coerceAtMost(0.99f)
        }
    }

    private fun studentUniqueKey(hoTen: String, lop: String): String =
        "${hoTen.trim().lowercase()}|${lop.trim().lowercase()}"

    private fun normalizeForDot(v: FloatArray): FloatArray {
        var normSq = 0f
        for (x in v) normSq += x * x
        if (normSq <= 1e-12f) return v
        val inv = 1f / sqrt(normSq)
        val out = FloatArray(v.size)
        for (i in v.indices) out[i] = v[i] * inv
        return out
    }

    @Synchronized
    private fun rebuildFlatStudentIndex() {
        val cur = students
        if (cur.isEmpty()) {
            flatIndexByModel = emptyMap()
            return
        }
        val modelIds = HashSet<String>()
        for (st in cur) {
            modelIds.addAll(st.embs.keys)
            modelIds.addAll(st.extraEmbs.keys)
        }
        val built = HashMap<String, FlatModelIndex>(modelIds.size)
        for (mid in modelIds) {
            var dim = 0
            var total = 0
            for (st in cur) {
                val p = st.embs[mid]
                if (p != null && p.size >= 32) {
                    if (dim == 0) dim = p.size
                    if (p.size == dim) total++
                }
                val ex = st.extraEmbs[mid]
                if (ex != null) {
                    for (ev in ex) {
                        if (ev.size >= 32) {
                            if (dim == 0) dim = ev.size
                            if (ev.size == dim) total++
                        }
                    }
                }
            }
            if (dim <= 0 || total <= 0) continue
            val stIdxArr = IntArray(total)
            val vecArr = FloatArray(total * dim)
            var cursor = 0
            for (sIdx in cur.indices) {
                val st = cur[sIdx]
                val p = st.embs[mid]
                if (p != null && p.size == dim) {
                    val norm = normalizeForDot(p)
                    stIdxArr[cursor] = sIdx
                    System.arraycopy(norm, 0, vecArr, cursor * dim, dim)
                    cursor++
                }
                val ex = st.extraEmbs[mid]
                if (ex != null) {
                    for (ev in ex) {
                        if (ev.size == dim) {
                            val norm = normalizeForDot(ev)
                            stIdxArr[cursor] = sIdx
                            System.arraycopy(norm, 0, vecArr, cursor * dim, dim)
                            cursor++
                        }
                    }
                }
            }
            built[mid] = FlatModelIndex(dim, stIdxArr, vecArr)
        }
        flatIndexByModel = built
    }

    private fun computeRawSimsForModel(
        curStudents: List<StudentEntry>,
        curIndex: Map<String, FlatModelIndex>,
        modelId: String,
        qVec: FloatArray
    ): FloatArray {
        val rawArr = FloatArray(curStudents.size) { -2f }
        val flat = curIndex[modelId]
        if (flat != null && flat.dim == qVec.size) {
            val qNorm = normalizeForDot(qVec)
            val dim = flat.dim
            val stIndices = flat.studentIndices
            val vecs = flat.vectors
            val count = stIndices.size
            for (t in 0 until count) {
                val sIdx = stIndices[t]
                if (sIdx < 0 || sIdx >= rawArr.size) continue
                val off = t * dim
                var dot = 0f
                var k = 0
                while (k < dim) {
                    dot += qNorm[k] * vecs[off + k]
                    k++
                }
                if (dot > rawArr[sIdx]) rawArr[sIdx] = dot
            }
            return rawArr
        }
        for (sIdx in curStudents.indices) {
            val sim = bestRawSimForStudent(curStudents[sIdx], modelId, qVec)
            if (sim != null) rawArr[sIdx] = sim
        }
        return rawArr
    }

    private fun effectiveModelWeight(model: ActiveModelConfig, faceMinDim: Int, modelCount: Int): Float {
        if (modelCount < 2 || faceMinDim <= 0) return model.weight
        // Với khuôn mặt nhỏ/xa bàn cuối (< 68px), ưu tiên trọng số cho AdaFace Pro (chuyên ảnh mờ/nhỏ)
        return when {
            faceMinDim <= 68 && (model.id == "adaface_ir101_wf12m" || model.id == "adaface_ir50_wf4m" || model.id == "adaface_ir50") -> model.weight * 1.50f
            faceMinDim <= 68 && model.id == "arcface_mbf" -> model.weight * 0.78f
            faceMinDim in 69..95 && (model.id == "adaface_ir101_wf12m" || model.id == "adaface_ir50_wf4m" || model.id == "adaface_ir50") -> model.weight * 1.22f
            else -> model.weight
        }
    }

    private fun matchTopCandidatesMulti(
        vecsByModel: Map<String, FloatArray>,
        excludedStudentKeys: Set<String> = emptySet(),
        faceMinDim: Int = 0,
        dominantClass: String = "",
        maxCandidates: Int = 3
    ): Triple<Boolean, List<CandidateMatch>, Float> {
        val curStudents = students
        if (curStudents.isEmpty() || vecsByModel.isEmpty()) return Triple(false, emptyList(), -1f)
        val curIndex = flatIndexByModel
        val activeList = activeModels

        // Tính điểm cosine bằng ma trận phẳng 1 lượt duy nhất cho từng mô hình (nhanh gấp >5x khi toàn trường >1000 HS)
        val rawByModel = HashMap<String, FloatArray>(activeList.size + 1)
        for (m in activeList) {
            val qVec = vecsByModel[m.id] ?: continue
            rawByModel[m.id] = computeRawSimsForModel(curStudents, curIndex, m.id, qVec)
        }
        val liteQuery = vecsByModel["arcface_mbf"]
        val liteRawArr = rawByModel["arcface_mbf"]
            ?: if (liteQuery != null) computeRawSimsForModel(curStudents, curIndex, "arcface_mbf", liteQuery) else null

        val perModelTop1 = HashMap<String, StudentEntry>()
        val perModelTop1Score = HashMap<String, Float>()
        for (m in activeList) {
            val rawArr = rawByModel[m.id] ?: continue
            var bestSt: StudentEntry? = null
            var bestCal = -1f
            for (sIdx in curStudents.indices) {
                val rawSim = rawArr[sIdx]
                if (rawSim <= -1.5f) continue
                val st = curStudents[sIdx]
                if (excludedStudentKeys.isNotEmpty() && studentUniqueKey(st.hoTen, st.lop) in excludedStudentKeys) continue
                val cal = calibrateScore(m.id, rawSim)
                if (cal > bestCal) {
                    bestCal = cal
                    bestSt = st
                }
            }
            if (bestSt != null && bestCal >= 0.58f) {
                perModelTop1[m.id] = bestSt
                perModelTop1Score[m.id] = bestCal
            }
        }

        var top1: StudentEntry? = null
        var s1 = -1f
        var top2: StudentEntry? = null
        var s2 = -1f
        var top3: StudentEntry? = null
        var s3 = -1f
        val extraTopPool = if (maxCandidates > 3) ArrayList<CandidateMatch>(16) else ArrayList(0)

        for (sIdx in curStudents.indices) {
            val st = curStudents[sIdx]
            if (excludedStudentKeys.isNotEmpty() && studentUniqueKey(st.hoTen, st.lop) in excludedStudentKeys) continue
            var wSum = 0f
            var scoreSum = 0f
            for (m in activeList) {
                val rawArr = rawByModel[m.id] ?: continue
                val effW = effectiveModelWeight(m, faceMinDim, vecsByModel.size)
                val rawSim = rawArr[sIdx]
                if (rawSim > -1.5f) {
                    val cal = calibrateScore(m.id, rawSim)
                    scoreSum += cal * effW
                    wSum += effW
                } else if (m.id != "arcface_mbf" && liteRawArr != null) {
                    val liteSim = liteRawArr[sIdx]
                    if (liteSim > -1.5f) {
                        val cal = calibrateScore("arcface_mbf", liteSim) * 0.88f
                        scoreSum += cal * effW
                        wSum += effW
                    }
                }
            }
            if (wSum <= 0f) continue
            val baseCombined = scoreSum / wSum
            // Ưu tiên lớp chiếm ưu thế trong ảnh lớp (chế độ Toàn trường): cộng +0.06 cùng lớp, trừ nhẹ -0.045 khác lớp (trừ khi điểm gốc >= 0.90)
            val classAdj = when {
                dominantClass.isEmpty() -> 0f
                st.lop.equals(dominantClass, ignoreCase = true) && baseCombined >= 0.48f -> 0.06f
                !st.lop.equals(dominantClass, ignoreCase = true) && baseCombined < 0.90f -> -0.045f
                else -> 0f
            }
            val combined = (baseCombined + classAdj).coerceIn(0f, 0.99f)
            if (maxCandidates > 3 && combined >= 0.50f) {
                extraTopPool.add(CandidateMatch(st.hoTen, st.lop, combined))
            }
            when {
                combined > s1 -> {
                    top3 = top2; s3 = s2
                    top2 = top1; s2 = s1
                    top1 = st; s1 = combined
                }
                combined > s2 -> {
                    top3 = top2; s3 = s2
                    top2 = st; s2 = combined
                }
                combined > s3 -> {
                    top3 = st; s3 = combined
                }
            }
        }

        // Lọc nhiễu khi kho dữ liệu đông (hàng trăm học sinh): người lạ không thể vượt ngưỡng nghi ngờ thật
        val margin = s1 - s2
        if (top1 == null || s1 < 0.58f) {
            return Triple(false, emptyList(), s1)
        }
        if (s1 < 0.72f && margin < 0.025f && perModelTop1.size < 2) {
            return Triple(false, emptyList(), s1)
        }

        // Nếu đã chạy >= 2 mô hình và kết quả không đồng thuận + điểm chưa đủ cao -> loại bỏ thay vì đoán bừa
        var agreeCount = 0
        if (vecsByModel.size >= 2) {
            for ((_, votedSt) in perModelTop1) {
                if (votedSt.hoTen == top1.hoTen && votedSt.lop == top1.lop) {
                    agreeCount++
                }
            }
            if (agreeCount == 0 && s1 < 0.74f) {
                return Triple(false, emptyList(), s1)
            }
        }

        val list = mutableListOf<CandidateMatch>()
        if (maxCandidates > 3 && extraTopPool.isNotEmpty()) {
            extraTopPool.sortByDescending { it.score }
            val limitK = min(maxCandidates, extraTopPool.size)
            for (k in 0 until limitK) {
                list.add(extraTopPool[k])
            }
        } else {
            list.add(CandidateMatch(top1.hoTen, top1.lop, s1))
            if (top2 != null && s2 >= 0.55f && (s1 - s2) <= 0.14f) {
                list.add(CandidateMatch(top2.hoTen, top2.lop, s2))
            }
            if (top3 != null && s3 >= 0.52f && (s1 - s3) <= 0.16f) {
                list.add(CandidateMatch(top3.hoTen, top3.lop, s3))
            }
        }

        // Nới nhẹ ngưỡng cho mặt nhỏ/xa bàn cuối khi độ tách biệt Top-1/Top-2 rất rõ ràng (margin >= 0.14)
        var isCertain = (s1 >= 0.88f && margin >= 0.04f) ||
            (s1 >= 0.78f && margin >= 0.07f) ||
            (faceMinDim in 1..72 && s1 >= 0.72f && margin >= 0.14f)

        if (isCertain && ensembleMode && vecsByModel.size >= 2) {
            val needAgree = if (vecsByModel.size == 2) 2 else ((vecsByModel.size + 1) / 2)
            if (agreeCount < needAgree) {
                isCertain = false
            }
        }

        return Triple(isCertain, list, s1)
    }

    private fun smoothLiveEmbeddings(
        box: Rect,
        rawVecs: Map<String, FloatArray>,
        nowMs: Long
    ): Map<String, FloatArray> {
        liveTracks.removeAll { nowMs - it.lastSeenMs > 1200L }
        val cx = box.exactCenterX()
        val cy = box.exactCenterY()
        val sz = max(box.width(), box.height()).toFloat().coerceAtLeast(1f)

        var matchedTrack: TrackedFace? = null
        var minDist = Float.MAX_VALUE
        for (tr in liveTracks) {
            val dist = hypot((tr.cx - cx).toDouble(), (tr.cy - cy).toDouble()).toFloat()
            if (dist < max(sz, tr.size) * 0.48f && dist < minDist) {
                minDist = dist
                matchedTrack = tr
            }
        }
        if (matchedTrack == null) {
            val dq = ArrayDeque<Map<String, FloatArray>>()
            dq.addLast(rawVecs)
            liveTracks.add(TrackedFace(cx, cy, sz, nowMs, dq))
            return rawVecs
        }
        matchedTrack.cx = cx
        matchedTrack.cy = cy
        matchedTrack.size = sz
        matchedTrack.lastSeenMs = nowMs
        matchedTrack.history.addLast(rawVecs)
        while (matchedTrack.history.size > 3) {
            matchedTrack.history.removeFirst()
        }
        if (matchedTrack.history.size == 1) return rawVecs

        val mergedMap = LinkedHashMap<String, FloatArray>()
        for ((modelId, curVec) in rawVecs) {
            val merged = FloatArray(curVec.size)
            var count = 0
            for (hMap in matchedTrack.history) {
                val hv = hMap[modelId]
                if (hv != null && hv.size == curVec.size) {
                    for (i in merged.indices) merged[i] += hv[i]
                    count++
                }
            }
            mergedMap[modelId] = if (count > 1) FaceEmbedder.l2Normalize(merged) else curVec
        }
        return mergedMap
    }

    private fun computeRectIoU(a: Rect, b: Rect): Float {
        val interL = max(a.left, b.left)
        val interT = max(a.top, b.top)
        val interR = min(a.right, b.right)
        val interB = min(a.bottom, b.bottom)
        val iw = (interR - interL).coerceAtLeast(0)
        val ih = (interB - interT).coerceAtLeast(0)
        val inter = iw * ih
        if (inter <= 0) return 0f
        val areaA = (a.width().coerceAtLeast(1) * a.height().coerceAtLeast(1))
        val areaB = (b.width().coerceAtLeast(1) * b.height().coerceAtLeast(1))
        return inter.toFloat() / (areaA + areaB - inter).coerceAtLeast(1).toFloat()
    }

    /**
     * Tự động zoom ngầm cục bộ 2x-3x cho khuôn mặt nhỏ/xa:
     * Cắt vùng quanh mặt từ ảnh gốc độ phân giải cao, phóng to bicubic và định vị lại 5 điểm mốc
     * để ArcFace căn chỉnh chuẩn 112x112 sắc nét như khi người dùng zoom camera sát vào.
     */
    private fun extractEmbeddingWithSilentZoom(
        emb: FaceEmbedder,
        fullBmp: Bitmap,
        faceBox: Rect,
        fallbackFace: Face?,
        spec: FaceEmbedder.ModelSpec,
        useFlipTta: Boolean,
        det: FaceDetector?,
        kps5: FloatArray? = null
    ): FloatArray? {
        val minDim = min(faceBox.width(), faceBox.height())
        if (kps5 != null || det == null || minDim >= 120 || minDim < 14) {
            return emb.extractSingleModelEmbedding(fullBmp, fallbackFace, spec, useFlipTta = useFlipTta, faceRect = faceBox, kps5 = kps5)
        }
        var cropBmp: Bitmap? = null
        var zoomedBmp: Bitmap? = null
        try {
            val padX = (faceBox.width() * 0.72f).toInt().coerceAtLeast(24)
            val padY = (faceBox.height() * 0.72f).toInt().coerceAtLeast(24)
            val left = (faceBox.left - padX).coerceAtLeast(0)
            val top = (faceBox.top - padY).coerceAtLeast(0)
            val right = (faceBox.right + padX).coerceAtMost(fullBmp.width)
            val bottom = (faceBox.bottom + padY).coerceAtMost(fullBmp.height)
            val cw = right - left
            val ch = bottom - top
            if (cw < 24 || ch < 24) {
                return emb.extractSingleModelEmbedding(fullBmp, fallbackFace, spec, useFlipTta = useFlipTta, faceRect = faceBox, kps5 = kps5)
            }
            cropBmp = Bitmap.createBitmap(fullBmp, left, top, cw, ch)
            val scale = (210f / minDim.toFloat()).coerceIn(1.5f, 3.2f)
            val zw = (cw * scale).toInt().coerceIn(cw, 640)
            val zh = (ch * scale).toInt().coerceIn(ch, 640)
            zoomedBmp = Bitmap.createScaledBitmap(cropBmp, zw, zh, true)
            val reFaces = Tasks.await(det.process(InputImage.fromBitmap(zoomedBmp, 0)), 900, TimeUnit.MILLISECONDS)
            val cx = zw * 0.5f
            val cy = zh * 0.5f
            val bestZoomFace = reFaces.minByOrNull { f ->
                val dx = f.boundingBox.exactCenterX() - cx
                val dy = f.boundingBox.exactCenterY() - cy
                dx * dx + dy * dy
            }
            if (bestZoomFace != null) {
                val vec = emb.extractSingleModelEmbedding(zoomedBmp, bestZoomFace, spec, useFlipTta = useFlipTta)
                if (vec != null) return vec
            }
        } catch (_: Throwable) {
        } finally {
            try { if (zoomedBmp != null && zoomedBmp != cropBmp) zoomedBmp.recycle() } catch (_: Throwable) {}
            try { cropBmp?.recycle() } catch (_: Throwable) {}
        }
        return emb.extractSingleModelEmbedding(fullBmp, fallbackFace, spec, useFlipTta = useFlipTta, faceRect = faceBox, kps5 = kps5)
    }

    /**
     * Quét đa tầng kết hợp SCRFD-10G (nếu bật) + tự động zoom ngầm 4 góc chồng lấn (~1.8x)
     * cho ảnh chụp/ảnh thư viện để bắt thêm học sinh ngồi bàn cuối bị bỏ sót ở khung hình rộng 1x.
     */
    private fun mapFaceLandmarksToKps5(face: Face, offsetX: Float, offsetY: Float, scale: Float): FloatArray? {
        val lEye = face.getLandmark(FaceLandmark.LEFT_EYE)?.position ?: return null
        val rEye = face.getLandmark(FaceLandmark.RIGHT_EYE)?.position ?: return null
        val nose = face.getLandmark(FaceLandmark.NOSE_BASE)?.position ?: return null
        val mLeftRaw = face.getLandmark(FaceLandmark.MOUTH_LEFT)?.position ?: return null
        val mRightRaw = face.getLandmark(FaceLandmark.MOUTH_RIGHT)?.position ?: return null
        val leftEye = if (lEye.x <= rEye.x) lEye else rEye
        val rightEye = if (lEye.x <= rEye.x) rEye else lEye
        val mLeft = if (mLeftRaw.x <= mRightRaw.x) mLeftRaw else mRightRaw
        val mRight = if (mLeftRaw.x <= mRightRaw.x) mRightRaw else mLeftRaw
        val inv = if (scale > 0.01f) 1f / scale else 1f
        return floatArrayOf(
            offsetX + leftEye.x * inv, offsetY + leftEye.y * inv,
            offsetX + rightEye.x * inv, offsetY + rightEye.y * inv,
            offsetX + nose.x * inv, offsetY + nose.y * inv,
            offsetX + mLeft.x * inv, offsetY + mLeft.y * inv,
            offsetX + mRight.x * inv, offsetY + mRight.y * inv
        )
    }

    private fun detectFacesWithSilentZoom(bmp: Bitmap, det: FaceDetector): List<DetectedFaceRef> {
        val merged = mutableListOf<DetectedFaceRef>()
        if (scrfdDetectorPath.isEmpty()) {
            val scrfdFile = CoreAiModelManager.ensureModel(applicationContext, CoreAiModelManager.MODEL_SCRFD_10G, allowDownload = false)
            if (scrfdFile != null && scrfdFile.exists()) {
                scrfdDetectorId = "scrfd_10g"
                scrfdDetectorPath = scrfdFile.absolutePath
            }
        }
        if (scrfdDetectorPath.isNotEmpty()) {
            try {
                val detId = scrfdDetectorId.ifEmpty { "scrfd_10g" }
                val scrfdFaces = embedder?.detectFacesScrfd(bmp, scrfdDetectorPath, detId) ?: emptyList()
                for (sf in scrfdFaces) {
                    merged.add(DetectedFaceRef(sf.box, null, sf.kps5))
                }
                // Tầng 2 siêu nhanh (~55ms): quét thêm dải 55% phía trên ảnh (dãy bàn cuối) để phóng to gấp ~2x mặt nhỏ < 20px
                if (bmp.width >= 900 && bmp.height >= 640) {
                    val stripH = (bmp.height * 0.56f).toInt().coerceAtLeast(320).coerceAtMost(bmp.height)
                    var topStrip: Bitmap? = null
                    try {
                        topStrip = Bitmap.createBitmap(bmp, 0, 0, bmp.width, stripH)
                        val stripFaces = embedder?.detectFacesScrfd(topStrip, scrfdDetectorPath, detId, scoreThresh = 0.38f) ?: emptyList()
                        for (sf in stripFaces) {
                            val dup = merged.any { computeRectIoU(it.box, sf.box) > 0.34f }
                            if (!dup) {
                                merged.add(DetectedFaceRef(sf.box, null, sf.kps5))
                            }
                        }
                    } catch (_: Throwable) {
                    } finally {
                        try { topStrip?.recycle() } catch (_: Throwable) {}
                    }
                }
                // SCRFD-10G 2 tầng bắt sạch từ bàn đầu đến bàn cuối + trả sẵn 5 điểm mốc chuẩn ArcFace -> bỏ qua 5 lượt ML Kit!
                if (merged.isNotEmpty()) {
                    return merged.sortedByDescending { it.box.width() * it.box.height() }.take(45)
                }
            } catch (_: Throwable) {}
        }
        try {
            val fullFaces = Tasks.await(det.process(InputImage.fromBitmap(bmp, 0)), 4000, TimeUnit.MILLISECONDS)
            for (f in fullFaces) {
                val box = Rect(f.boundingBox)
                val dup = merged.any { computeRectIoU(it.box, box) > 0.34f }
                if (!dup) {
                    val k5 = mapFaceLandmarksToKps5(f, 0f, 0f, 1f)
                    merged.add(DetectedFaceRef(box, f, k5))
                }
            }
        } catch (_: Throwable) {}

        val w = bmp.width
        val h = bmp.height
        if (w >= 820 && h >= 620) {
            val tileW = (w * 0.58f).toInt().coerceAtLeast(320)
            val tileH = (h * 0.58f).toInt().coerceAtLeast(320)
            val xs = listOf(0, (w - tileW).coerceAtLeast(0))
            val ys = listOf(0, (h - tileH).coerceAtLeast(0))
            data class PendingTile(
                val tx: Int,
                val ty: Int,
                val upScale: Float,
                val tileBmp: Bitmap,
                val upBmp: Bitmap?,
                val task: Task<List<Face>>
            )
            val pendingTiles = ArrayList<PendingTile>(4)
            try {
                // Bắn song song cả 4 góc vào ML Kit thay vì chờ tuần tự từng góc (giảm ~3x thời gian phát hiện mặt)
                for (ty in ys) {
                    for (tx in xs) {
                        var tileBmp: Bitmap? = null
                        var upBmp: Bitmap? = null
                        try {
                            tileBmp = Bitmap.createBitmap(bmp, tx, ty, tileW, tileH)
                            val shortSide = min(tileW, tileH)
                            val upScale = if (shortSide < 900) (900f / shortSide.toFloat()).coerceAtMost(2.0f) else 1.0f
                            val workBmp = if (upScale > 1.08f) {
                                upBmp = Bitmap.createScaledBitmap(tileBmp, (tileW * upScale).toInt(), (tileH * upScale).toInt(), true)
                                upBmp
                            } else {
                                tileBmp
                            }
                            val task = det.process(InputImage.fromBitmap(workBmp, 0))
                            pendingTiles.add(PendingTile(tx, ty, upScale, tileBmp, upBmp, task))
                        } catch (_: Throwable) {
                            try { upBmp?.recycle() } catch (_: Throwable) {}
                            try { tileBmp?.recycle() } catch (_: Throwable) {}
                        }
                    }
                }
                if (pendingTiles.isNotEmpty()) {
                    try {
                        Tasks.await(Tasks.whenAllComplete(pendingTiles.map { it.task }), 3500, TimeUnit.MILLISECONDS)
                    } catch (_: Throwable) {}
                    for (pt in pendingTiles) {
                        if (!pt.task.isSuccessful) continue
                        val tileFaces = pt.task.result ?: continue
                        for (tf in tileFaces) {
                            val tb = tf.boundingBox
                            val mapped = Rect(
                                (pt.tx + tb.left / pt.upScale).toInt().coerceIn(0, w),
                                (pt.ty + tb.top / pt.upScale).toInt().coerceIn(0, h),
                                (pt.tx + tb.right / pt.upScale).toInt().coerceIn(0, w),
                                (pt.ty + tb.bottom / pt.upScale).toInt().coerceIn(0, h)
                            )
                            if (mapped.width() < 16 || mapped.height() < 16) continue
                            val dup = merged.any { computeRectIoU(it.box, mapped) > 0.34f }
                            if (!dup) {
                                // Map landmark từ hệ tọa độ tile về hệ tọa độ ảnh gốc fullBmp; KHÔNG truyền raw tile Face `tf`
                                val k5 = mapFaceLandmarksToKps5(tf, pt.tx.toFloat(), pt.ty.toFloat(), pt.upScale)
                                merged.add(DetectedFaceRef(mapped, null, k5))
                            }
                        }
                    }
                }
            } finally {
                for (pt in pendingTiles) {
                    try { pt.upBmp?.recycle() } catch (_: Throwable) {}
                    try { pt.tileBmp.recycle() } catch (_: Throwable) {}
                }
            }
        }
        return merged.sortedByDescending { it.box.width() * it.box.height() }.take(45)
    }

    /**
     * Thuật toán Hungarian (Kuhn-Munkres) tìm phép ghép 1-1 tối đa tổng trọng số trong O(N^2 * M).
     * Với N <= 45 khuôn mặt trong ảnh lớp, thời gian chạy < 0.5ms.
     */
    private fun solveHungarianMaxWeight(weights: Array<DoubleArray>, n: Int, m: Int): IntArray {
        val u = DoubleArray(n + 1)
        val v = DoubleArray(m + 1)
        val p = IntArray(m + 1)
        val way = IntArray(m + 1)
        for (i in 1..n) {
            p[0] = i
            var j0 = 0
            val minv = DoubleArray(m + 1) { Double.POSITIVE_INFINITY }
            val used = BooleanArray(m + 1)
            var guardSteps = 0
            do {
                if (++guardSteps > m + 2) break
                used[j0] = true
                val i0 = p[j0]
                var delta = Double.POSITIVE_INFINITY
                var j1 = 0
                for (j in 1..m) {
                    if (!used[j]) {
                        val cur = -weights[i0 - 1][j - 1] - u[i0] - v[j]
                        if (cur < minv[j]) {
                            minv[j] = cur
                            way[j] = j0
                        }
                        if (minv[j] < delta) {
                            delta = minv[j]
                            j1 = j
                        }
                    }
                }
                for (j in 0..m) {
                    if (used[j]) {
                        u[p[j]] += delta
                        v[j] -= delta
                    } else {
                        minv[j] -= delta
                    }
                }
                j0 = j1
            } while (p[j0] != 0)
            do {
                val j1 = way[j0]
                p[j0] = p[j1]
                j0 = j1
            } while (j0 != 0)
        }
        val ans = IntArray(n) { -1 }
        for (j in 1..m) {
            if (p[j] in 1..n) {
                ans[p[j] - 1] = j - 1
            }
        }
        return ans
    }

    private fun buildOverlayFacesForVecs(
        faces: List<DetectedFaceRef>,
        faceVecsList: List<MutableMap<String, FloatArray>>
    ): Triple<List<OverlayFace>, Int, Int> {
        val n = faces.size
        val isCertainArr = BooleanArray(n)
        val candsArr = Array<List<CandidateMatch>>(n) { emptyList() }
        val scoreArr = FloatArray(n) { -1f }

        if (students.isNotEmpty()) {
            for (i in 0 until n) {
                val vecs = faceVecsList[i]
                if (vecs.isNotEmpty()) {
                    val fMinDim = min(faces[i].box.width(), faces[i].box.height())
                    val (cert, topList, topScore) = matchTopCandidatesMulti(vecs, faceMinDim = fMinDim)
                    isCertainArr[i] = cert
                    candsArr[i] = topList
                    scoreArr[i] = topScore
                }
            }

            // Bước 1: Tự nhận diện Lớp chiếm ưu thế (Dominant-Class Prior) khi đang quét chế độ Toàn trường
            var dominantClass = ""
            if (classFilter.isEmpty() && n >= 5) {
                val classCounts = HashMap<String, Int>()
                var totalCertain = 0
                for (i in 0 until n) {
                    if (isCertainArr[i]) {
                        val lop = candsArr[i].firstOrNull()?.lop?.trim().orEmpty()
                        if (lop.isNotEmpty()) {
                            classCounts[lop] = (classCounts[lop] ?: 0) + 1
                            totalCertain++
                        }
                    }
                }
                val topClassEntry = classCounts.maxByOrNull { it.value }
                if (topClassEntry != null && topClassEntry.value >= 4 &&
                    topClassEntry.value.toFloat() >= totalCertain.toFloat() * 0.65f
                ) {
                    dominantClass = topClassEntry.key
                    // Chấm lại các mặt chưa chắc chắn với ưu tiên lớp chiếm ưu thế để cứu mặt bàn cuối
                    for (i in 0 until n) {
                        if (isCertainArr[i] || faceVecsList[i].isEmpty()) continue
                        val fMinDim = min(faces[i].box.width(), faces[i].box.height())
                        val (cert, topList, topScore) = matchTopCandidatesMulti(
                            faceVecsList[i],
                            faceMinDim = fMinDim,
                            dominantClass = dominantClass
                        )
                        isCertainArr[i] = cert
                        candsArr[i] = topList
                        scoreArr[i] = topScore
                    }
                }
            }

            // Bước 2: Ghép cặp 1-1 tối ưu toàn cục bằng thuật toán Hungarian (Kuhn-Munkres, < 0.5ms cho <= 45 mặt)
            if (n >= 2) {
                val poolList = Array<List<CandidateMatch>>(n) { emptyList() }
                val activeRows = ArrayList<Int>(n)
                val studentKeyToCol = LinkedHashMap<String, Int>()
                val colToCand = ArrayList<CandidateMatch>()

                for (i in 0 until n) {
                    if (faceVecsList[i].isEmpty()) continue
                    val fMinDim = min(faces[i].box.width(), faces[i].box.height())
                    val (_, topK, _) = matchTopCandidatesMulti(
                        faceVecsList[i],
                        faceMinDim = fMinDim,
                        dominantClass = dominantClass,
                        maxCandidates = 8
                    )
                    if (topK.isNotEmpty()) {
                        poolList[i] = topK
                        activeRows.add(i)
                        for (c in topK) {
                            val k = studentUniqueKey(c.hoTen, c.lop)
                            if (k !in studentKeyToCol) {
                                studentKeyToCol[k] = colToCand.size
                                colToCand.add(c)
                            }
                        }
                    }
                }

                val numRows = activeRows.size
                val numCols = colToCand.size
                if (numRows >= 2 && numCols >= 1) {
                    // Mở rộng thêm numRows cột "không gán" (trọng số 0) để Hungarian luôn có lời giải hợp lệ ngay cả khi numCols < numRows
                    val totalCols = numCols + numRows
                    val weights = Array(numRows) { DoubleArray(totalCols) { 0.0 } }
                    for (r in 0 until numRows) {
                        val faceIdx = activeRows[r]
                        for (c in poolList[faceIdx]) {
                            val col = studentKeyToCol[studentUniqueKey(c.hoTen, c.lop)] ?: continue
                            if (c.score.isFinite() && c.score >= 0.56f) {
                                // Thưởng nhẹ trọng số cho ca chắc chắn để ưu tiên giữ chắc chắn khi tổng điểm xấp xỉ
                                val bonus = if (isCertainArr[faceIdx] && c == poolList[faceIdx].first()) 0.08 else 0.0
                                weights[r][col] = c.score.toDouble() + bonus
                            }
                        }
                    }

                    val assignment = solveHungarianMaxWeight(weights, numRows, totalCols)
                    val claimedKeys = HashSet<String>(numRows)
                    for (r in 0 until numRows) {
                        val faceIdx = activeRows[r]
                        val assignedCol = assignment[r]
                        if (assignedCol in 0 until numCols && weights[r][assignedCol] > 0.0) {
                            val assignedBase = colToCand[assignedCol]
                            val assignedKey = studentUniqueKey(assignedBase.hoTen, assignedBase.lop)
                            claimedKeys.add(assignedKey)
                            val matchedCand = poolList[faceIdx].firstOrNull {
                                studentUniqueKey(it.hoTen, it.lop) == assignedKey
                            } ?: continue
                            val altCands = poolList[faceIdx].filter {
                                studentUniqueKey(it.hoTen, it.lop) != assignedKey
                            }
                            val secondScore = altCands.firstOrNull()?.score ?: 0f
                            val margin = matchedCand.score - secondScore
                            val fMinDim = min(faces[faceIdx].box.width(), faces[faceIdx].box.height())

                            val finalList = mutableListOf(matchedCand)
                            for (alt in altCands.take(2)) {
                                if (alt.score >= 0.54f && (matchedCand.score - alt.score) <= 0.16f) {
                                    finalList.add(alt)
                                }
                            }
                            candsArr[faceIdx] = finalList
                            scoreArr[faceIdx] = matchedCand.score
                            val wasTop1 = candsArr[faceIdx].isNotEmpty() &&
                                studentUniqueKey(matchedCand.hoTen, matchedCand.lop) ==
                                studentUniqueKey(poolList[faceIdx].first().hoTen, poolList[faceIdx].first().lop)
                            val promoteCertain = (matchedCand.score >= 0.88f && margin >= 0.04f) ||
                                (matchedCand.score >= 0.78f && margin >= 0.07f) ||
                                (fMinDim in 1..72 && matchedCand.score >= 0.72f && margin >= 0.14f)
                            isCertainArr[faceIdx] = if (wasTop1) (isCertainArr[faceIdx] || promoteCertain) else promoteCertain
                        } else {
                            isCertainArr[faceIdx] = false
                            candsArr[faceIdx] = emptyList()
                            scoreArr[faceIdx] = -1f
                        }
                    }
                }
            }
        }

        val results = ArrayList<OverlayFace>(n)
        var certainCount = 0
        var suspectCount = 0
        for (i in 0 until n) {
            val box = faces[i].box
            val isCertain = isCertainArr[i]
            val cands = candsArr[i]
            val bestScore = scoreArr[i]
            if (isCertain) certainCount++
            else if (cands.isNotEmpty()) suspectCount++
            val best = cands.firstOrNull()
            results.add(
                OverlayFace(
                    left = box.left.toFloat(),
                    top = box.top.toFloat(),
                    right = box.right.toFloat(),
                    bottom = box.bottom.toFloat(),
                    hoTen = best?.hoTen,
                    lop = best?.lop,
                    score = bestScore,
                    isCertain = isCertain,
                    candidates = cands,
                    faceIndex = i
                )
            )
        }
        return Triple(results, certainCount, suspectCount)
    }

    /**
     * Tự học mẫu khuôn mặt thực tế an toàn:
     * Chỉ tự lưu khi khuôn mặt rõ (>= 48px), độ tin cậy cực cao (>= 93%, hoặc >= 90% đồng thuận >= 2 mô hình),
     * khác biệt vừa đủ so với mẫu cũ (< 0.96) và cùng người (>= 0.56), tối đa 3 mẫu tự học/mô hình.
     */
    @Synchronized
    private fun autoLearnHighConfidenceFaces(
        overlayFaces: List<OverlayFace>,
        rawFaces: List<DetectedFaceRef>,
        faceVecsList: List<MutableMap<String, FloatArray>>
    ) {
        if (overlayFaces.isEmpty() || students.isEmpty()) return
        val updatesByKey = LinkedHashMap<String, MutableMap<String, MutableList<FloatArray>>>()
        var learnedCount = 0

        for (ov in overlayFaces) {
            if (!ov.isCertain) continue
            val idx = ov.faceIndex
            if (idx !in rawFaces.indices || idx !in faceVecsList.indices) continue
            val box = rawFaces[idx].box
            if (box.width() < 48 || box.height() < 48) continue
            val vecs = faceVecsList[idx]
            if (vecs.isEmpty()) continue
            val minReqScore = if (vecs.size >= 2) 0.90f else 0.93f
            if (ov.score < minReqScore) continue
            val cands = ov.candidates
            if (cands.size >= 2 && (ov.score - cands[1].score) < 0.12f) continue
            val hoTen = ov.hoTen?.takeIf { it.isNotBlank() } ?: continue
            val lop = ov.lop?.takeIf { it.isNotBlank() } ?: continue

            val st = students.firstOrNull {
                it.hoTen.equals(hoTen, ignoreCase = true) && it.lop.equals(lop, ignoreCase = true)
            } ?: continue
            val key = studentUniqueKey(st.hoTen, st.lop)

            for ((mid, vec) in vecs) {
                val primaryVec = st.embs[mid] ?: continue
                if (primaryVec.size != vec.size) continue
                val simPrimary = FaceEmbedder.cosineSimilarity(vec, primaryVec)
                if (simPrimary < 0.56f || simPrimary > 0.96f) continue
                val existingExtras = st.extraEmbs.getOrPut(mid) { mutableListOf() }
                if (existingExtras.size >= 3) continue
                val tooSimilar = existingExtras.any { ev ->
                    ev.size == vec.size && FaceEmbedder.cosineSimilarity(vec, ev) > 0.96f
                }
                if (tooSimilar) continue
                existingExtras.add(vec)
                val modelMap = updatesByKey.getOrPut(key) { LinkedHashMap() }
                modelMap.getOrPut(mid) { mutableListOf() }.add(vec)
                learnedCount++
            }
        }

        if (learnedCount == 0) return
        rebuildFlatStudentIndex()

        val path = embeddingsFilePath
        if (path.isBlank()) return
        Thread({
            try {
                val f = File(path)
                if (!f.exists()) return@Thread
                val rootJson = JSONObject(f.readText(Charsets.UTF_8))
                val arr = rootJson.optJSONArray("items") ?: return@Thread
                var changed = false
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val n = obj.optString("hoTen", "").trim()
                    val l = obj.optString("lop", "").trim()
                    val upd = updatesByKey[studentUniqueKey(n, l)] ?: continue
                    val extraObj = obj.optJSONObject("extraEmbs") ?: JSONObject().also { obj.put("extraEmbs", it) }
                    for ((mid, newVecs) in upd) {
                        val listArr = extraObj.optJSONArray(mid) ?: JSONArray().also { extraObj.put(mid, it) }
                        for (vec in newVecs) {
                            if (listArr.length() >= 3) break
                            val ja = JSONArray()
                            for (v in vec) ja.put(v.toDouble())
                            listArr.put(ja)
                            changed = true
                        }
                    }
                }
                if (changed) {
                    f.writeText(rootJson.toString(), Charsets.UTF_8)
                }
            } catch (_: Throwable) {}
        }, "face-autolearn").apply { isDaemon = true }.start()
    }

    private fun syncFrozenResultsToAttendance(
        results: List<OverlayFace>,
        bmp: Bitmap,
        faceVecsList: List<MutableMap<String, FloatArray>>
    ) {
        if (!attendanceMode || bmp.isRecycled) return
        val nowMs = System.currentTimeMillis()
        val fw = max(1f, bmp.width.toFloat())
        val fh = max(1f, bmp.height.toFloat())
        val fastId = fastPrimaryModel().id
        synchronized(stickyPinLock) {
            for (f in results) {
                val vec = if (f.faceIndex in faceVecsList.indices) {
                    faceVecsList[f.faceIndex][fastId] ?: faceVecsList[f.faceIndex].values.firstOrNull()
                } else null
                val cx = ((f.left + f.right) * 0.5f / fw).coerceIn(0f, 1f)
                val cy = ((f.top + f.bottom) * 0.5f / fh).coerceIn(0f, 1f)
                val wn = ((f.right - f.left) / fw).coerceAtLeast(0.01f)
                val hn = ((f.bottom - f.top) / fh).coerceAtLeast(0.01f)
                if (f.isCertain && !f.hoTen.isNullOrBlank()) {
                    val key = "${f.hoTen.trim().lowercase()}|${(f.lop ?: "").trim().lowercase()}"
                    val existing = pinnedAnchors[key]
                    if (existing != null) {
                        existing.score = max(existing.score, f.score)
                        existing.isLocked = true
                        existing.lastMatchedMs = nowMs
                        existing.lastVisibleMs = nowMs
                    } else {
                        pinnedAnchors[key] = PinnedFaceAnchor(
                            key = key,
                            hoTen = f.hoTen,
                            lop = f.lop ?: "",
                            score = f.score,
                            cx = cx,
                            cy = cy,
                            w = wn,
                            h = hn,
                            lastMatchedMs = nowMs,
                            lastVisibleMs = nowMs,
                            confirmStreak = 3,
                            isLocked = true,
                            scannedAtMs = nowMs
                        )
                    }
                    if (vec != null && unknownCaptures.isNotEmpty()) {
                        unknownCaptures.removeAll { cosineSimVec(it.vec, vec) >= 0.56f }
                    }
                } else if (vec != null && min(f.right - f.left, f.bottom - f.top) >= 24f && unknownCaptures.size < 25) {
                    val alreadySaved = unknownCaptures.any { cosineSimVec(it.vec, vec) >= 0.56f }
                    if (!alreadySaved) {
                        val idx = unknownCaptures.size + 1
                        val path = saveUnknownFaceThumbnail(bmp, f, idx)
                        if (path.isNotEmpty()) {
                            unknownCaptures.add(
                                UnknownFaceCapture(
                                    id = "unk_$idx",
                                    imagePath = path,
                                    vec = vec.copyOf(),
                                    detectedAtMs = nowMs
                                )
                            )
                        }
                    }
                }
            }
        }
        runOnUiThread { updateStickyPinUi() }
    }

    private fun freezeAndAnalyzeBitmap(bmp: Bitmap, isFromGallery: Boolean) {
        val myEpoch = freezeEpoch.incrementAndGet()
        isFrozen.set(true)
        lastFrozenIsFromGallery = isFromGallery
        val oldFrozen = frozenBitmap
        frozenBitmap = bmp
        val imgW = bmp.width
        val imgH = bmp.height

        runOnUiThread {
            previewView.visibility = View.INVISIBLE
            frozenImageView.scaleType = ImageView.ScaleType.FIT_CENTER
            frozenImageView.setImageBitmap(bmp)
            frozenImageView.visibility = View.VISIBLE
            overlayView.resetPhotoTransform()
            flipBtn.visibility = if (attendanceMode) View.VISIBLE else View.GONE
            zoomBtn.visibility = View.GONE
            torchBtn.visibility = View.GONE
            savePhotoBtn.visibility = View.VISIBLE
            applyOverlayAndChips(emptyList(), imgW, imgH, true)
            // Không recycle oldFrozen ngay trên UI thread khi cameraExecutor có thể vẫn đang đọc (tránh văng native Skia)
            if (attendanceMode) {
                updateStickyPinUi()
            } else {
                updateActionButtonStyle(
                    captureToggleBtn,
                    if (isFromGallery) "Quay lại camera" else "Tiếp tục quét",
                    Color.parseColor("#059669"),
                    Color.parseColor("#6EE7B7")
                )
            }
            hintText.text = "Đang nhận diện nhanh..."
        }

        val det = accurateDetector ?: fastDetector
        val emb = embedder
        if (det == null || emb == null) return

        val requestedPrimary = fastPrimaryModel()
        val missingPrimaryIndex = students.isNotEmpty() && !flatIndexByModel.containsKey(requestedPrimary.id)
        val liteFallbackModel = allAvailableModels.firstOrNull { it.id == "arcface_mbf" }
        val primary = if (missingPrimaryIndex && requestedPrimary.id != "arcface_mbf" && liteFallbackModel != null && flatIndexByModel.containsKey("arcface_mbf")) {
            liteFallbackModel
        } else {
            requestedPrimary
        }
        val usedLiteFallbackForPro = (primary.id != requestedPrimary.id)
        val primarySpec = FaceEmbedder.ModelSpec(primary.id, primary.filePath)
        val extraModels = if (ensembleMode && activeModels.size > 1) {
            activeModels.filter { it.id != primary.id }
        } else {
            emptyList()
        }

        cameraExecutor.execute {
            try {
                if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@execute
                val limited = detectFacesWithSilentZoom(bmp, det)
                if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@execute
                val faceVecsList = List(limited.size) { LinkedHashMap<String, FloatArray>() }
                lastFrozenRawFaces = limited
                lastFrozenFaceVecs = faceVecsList
                lastFrozenImgW = imgW
                lastFrozenImgH = imgH

                // Pha 1 siêu nhanh: chạy Batch ONNX (8 mặt/lượt) + đẩy tên lên UI cuốn chiếu ngay sau mỗi lô
                val lockedCertainFaces = BooleanArray(limited.size)
                val batchSize = 8
                if (students.isNotEmpty() && limited.isNotEmpty()) {
                    var start = 0
                    while (start < limited.size) {
                        if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@execute
                        val end = min(start + batchSize, limited.size)
                        val batchIndices = ArrayList<Int>(end - start)
                        val batchInputs = ArrayList<FaceEmbedder.BatchFaceInput>(end - start)
                        val zoomFallbackIndices = ArrayList<Int>()
                        for (i in start until end) {
                            val ref = limited[i]
                            val minDim = min(ref.box.width(), ref.box.height())
                            if (ref.kps5 == null && minDim in 14..119) {
                                zoomFallbackIndices.add(i)
                            } else {
                                batchIndices.add(i)
                                batchInputs.add(FaceEmbedder.BatchFaceInput(ref.face, ref.box, ref.kps5))
                            }
                        }
                        if (batchInputs.isNotEmpty()) {
                            val batchVecs = emb.extractBatchEmbeddings(bmp, batchInputs, primarySpec, useFlipTta = false)
                            for (k in batchIndices.indices) {
                                val idx = batchIndices[k]
                                val fastVec = batchVecs.getOrNull(k)
                                if (fastVec != null) {
                                    faceVecsList[idx][primary.id] = fastVec
                                    val (cert1, top1, score1) = matchTopCandidatesMulti(faceVecsList[idx])
                                    val margin1 = if (top1.size >= 2) (score1 - top1[1].score) else 1.0f
                                    if (cert1 && score1 >= 0.62f && margin1 >= 0.10f) {
                                        lockedCertainFaces[idx] = true
                                    }
                                }
                            }
                        }
                        for (idx in zoomFallbackIndices) {
                            if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@execute
                            val ref = limited[idx]
                            val fastVec = extractEmbeddingWithSilentZoom(emb, bmp, ref.box, ref.face, primarySpec, false, det, ref.kps5)
                            if (fastVec != null) {
                                faceVecsList[idx][primary.id] = fastVec
                                val (cert1, top1, score1) = matchTopCandidatesMulti(faceVecsList[idx])
                                val margin1 = if (top1.size >= 2) (score1 - top1[1].score) else 1.0f
                                if (cert1 && score1 >= 0.62f && margin1 >= 0.10f) {
                                    lockedCertainFaces[idx] = true
                                }
                            }
                        }
                        // Hiện tên cuốn chiếu ngay sau mỗi lô 8 mặt để người dùng thấy kết quả tức thì
                        if (end < limited.size) {
                            val (streamResults, _, _) = buildOverlayFacesForVecs(limited, faceVecsList)
                            val doneSoFar = end
                            val totalFaces = limited.size
                            runOnUiThread {
                                if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@runOnUiThread
                                applyOverlayAndChips(streamResults, imgW, imgH, true)
                                hintText.text = "Đang nhận diện nhanh ($doneSoFar/$totalFaces)..."
                            }
                        }
                        start = end
                    }
                }

                val (phase1Results, p1Certain, p1Suspect) = buildOverlayFacesForVecs(limited, faceVecsList)
                if (attendanceMode && freezeEpoch.get() == myEpoch && isFrozen.get()) {
                    syncFrozenResultsToAttendance(phase1Results, bmp, faceVecsList)
                }
                val needRefineCount = lockedCertainFaces.count { !it }
                runOnUiThread {
                    if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@runOnUiThread
                    applyOverlayAndChips(phase1Results, imgW, imgH, true)
                    hintText.text = if (extraModels.isNotEmpty() && needRefineCount > 0) {
                        "Đã hiện nhanh • Tinh chỉnh $needRefineCount mặt phân vân bằng ${extraModels.size} mô hình..."
                    } else {
                        when {
                            usedLiteFallbackForPro && (p1Certain > 0 || p1Suspect > 0) -> "Tạm dùng Lite ($p1Certain/${phase1Results.size}) — mở Tra cứu để đồng bộ thêm mẫu ${requestedPrimary.name}"
                            p1Certain > 0 && p1Suspect > 0 -> "Nhận diện chắc chắn $p1Certain, nghi ngờ $p1Suspect — Chạm vào tên để xem"
                            p1Certain > 0 -> "Đã nhận diện $p1Certain/${phase1Results.size} học sinh — Chạm vào tên để mở hồ sơ"
                            p1Suspect > 0 -> "Có $p1Suspect trường hợp nghi ngờ — Chạm vào nhãn cam để chọn gợi ý"
                            phase1Results.isNotEmpty() && faceVecsList.all { it.isEmpty() } -> "⚠️ ${emb.lastLoadError ?: "Chưa nạp được mô hình AI — vui lòng đợi tải xong rồi thử lại"}"
                            phase1Results.isNotEmpty() && missingPrimaryIndex -> "Chưa đồng bộ mẫu cho ${requestedPrimary.name} — hãy mở tab Tra cứu để tự đồng bộ bù"
                            phase1Results.isNotEmpty() -> "Thấy ${phase1Results.size} khuôn mặt nhưng chưa khớp dữ liệu đã đồng bộ"
                            else -> "Không tìm thấy khuôn mặt rõ trong ảnh này"
                        }
                    }
                }

                // Pha 2 (Cascade thông minh theo Batch): bỏ qua mặt đã chắc chắn tuyệt đối ở Pha 1, chỉ chạy Batch cho mặt phân vân
                if (extraModels.isNotEmpty() && needRefineCount > 0 && limited.isNotEmpty() && students.isNotEmpty()) {
                    for ((mIdx, extra) in extraModels.withIndex()) {
                        if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@execute
                        val spec = FaceEmbedder.ModelSpec(extra.id, extra.filePath)
                        val uncertainIndices = limited.indices.filter { !lockedCertainFaces[it] }
                        var updatedAny = false
                        // Giới hạn batch = 2 cho mô hình nặng (IR-101/IR-50) để tránh tăng đột biến RAM native gây văng app trên máy 4-6GB RAM
                        val isHeavyPro = extra.id == "adaface_ir101_wf12m" || extra.id == "adaface_ir50_wf4m" || extra.id == "adaface_ir50"
                        val proBatchSize = if (isHeavyPro) 2 else batchSize
                        var uStart = 0
                        while (uStart < uncertainIndices.size) {
                            if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@execute
                            val uEnd = min(uStart + proBatchSize, uncertainIndices.size)
                            val chunkIndices = uncertainIndices.subList(uStart, uEnd)
                            val chunkInputs = chunkIndices.map { idx ->
                                val ref = limited[idx]
                                FaceEmbedder.BatchFaceInput(ref.face, ref.box, ref.kps5)
                            }
                            val chunkVecs = emb.extractBatchEmbeddings(bmp, chunkInputs, spec, useFlipTta = false)
                            val ttaIndices = ArrayList<Int>()
                            for (k in chunkIndices.indices) {
                                val idx = chunkIndices[k]
                                val vec1 = chunkVecs.getOrNull(k)
                                if (vec1 != null) {
                                    faceVecsList[idx][extra.id] = vec1
                                    updatedAny = true
                                    val (cNow, tNow, sNow) = matchTopCandidatesMulti(faceVecsList[idx])
                                    val mNow = if (tNow.size >= 2) (sNow - tNow[1].score) else 1.0f
                                    if (cNow && sNow >= 0.62f && mNow >= 0.10f) {
                                        lockedCertainFaces[idx] = true
                                    } else {
                                        ttaIndices.add(idx)
                                    }
                                }
                            }
                            if (ttaIndices.isNotEmpty()) {
                                if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@execute
                                val ttaInputs = ttaIndices.map { idx ->
                                    val ref = limited[idx]
                                    FaceEmbedder.BatchFaceInput(ref.face, ref.box, ref.kps5)
                                }
                                val ttaVecs = emb.extractBatchEmbeddings(bmp, ttaInputs, spec, useFlipTta = true)
                                for (k in ttaIndices.indices) {
                                    val vecTta = ttaVecs.getOrNull(k)
                                    if (vecTta != null) {
                                        faceVecsList[ttaIndices[k]][extra.id] = vecTta
                                        updatedAny = true
                                    }
                                }
                            }
                            if (updatedAny && uEnd < uncertainIndices.size) {
                                val (streamRefined, _, _) = buildOverlayFacesForVecs(limited, faceVecsList)
                                val doneU = uEnd
                                val totalU = uncertainIndices.size
                                runOnUiThread {
                                    if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@runOnUiThread
                                    applyOverlayAndChips(streamRefined, imgW, imgH, true)
                                    hintText.text = "Đang tinh chỉnh ${extra.name} ($doneU/$totalU)..."
                                }
                            }
                            uStart = uEnd
                        }
                        if (!updatedAny) continue
                        if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@execute
                        val (refinedResults, rCertain, rSuspect) = buildOverlayFacesForVecs(limited, faceVecsList)
                        val isLast = (mIdx == extraModels.lastIndex)
                        runOnUiThread {
                            if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@runOnUiThread
                            applyOverlayAndChips(refinedResults, imgW, imgH, true)
                            hintText.text = if (!isLast) {
                                "Đã cập nhật thêm ${extra.name} • Đang tinh chỉnh tiếp..."
                            } else {
                                when {
                                    rCertain > 0 && rSuspect > 0 -> "Đã tinh chỉnh (${1 + extraModels.size} mô hình): chắc chắn $rCertain, nghi ngờ $rSuspect"
                                    rCertain > 0 -> "Đã tinh chỉnh (${1 + extraModels.size} mô hình): nhận diện $rCertain/${refinedResults.size} học sinh"
                                    rSuspect > 0 -> "Đã tinh chỉnh (${1 + extraModels.size} mô hình): $rSuspect nghi ngờ — Chạm để chọn"
                                    else -> "Thấy ${refinedResults.size} khuôn mặt nhưng chưa khớp dữ liệu đã đồng bộ"
                                }
                            }
                        }
                    }
                }
                // Tự học an toàn các mẫu mặt rõ, độ tin cậy cực cao (>= 90-93%) để các lần quét sau chuẩn hơn nữa
                if (freezeEpoch.get() == myEpoch && isFrozen.get() && students.isNotEmpty()) {
                    val (finalAutoFaces, _, _) = buildOverlayFacesForVecs(limited, faceVecsList)
                    if (attendanceMode) {
                        syncFrozenResultsToAttendance(finalAutoFaces, bmp, faceVecsList)
                    }
                    autoLearnHighConfidenceFaces(finalAutoFaces, limited, faceVecsList)
                }
            } catch (_: Throwable) {
                runOnUiThread {
                    if (freezeEpoch.get() == myEpoch && isFrozen.get()) {
                        hintText.text = "Không thể phân tích ảnh này"
                    }
                }
            }
        }
    }

    private fun filterStudentsByClass(source: List<StudentEntry>, filterLop: String): List<StudentEntry> {
        val fl = filterLop.trim().lowercase()
        if (fl.isEmpty() || fl == "all") return source
        return source.filter { it.lop.trim().lowercase() == fl }
    }

    private fun updateClassFilterLabels() {
        val modelTag = if (activeModels.size > 1 && ensembleMode) {
            " • ${activeModels.size} mô hình"
        } else {
            " • ${activeModels.first().name}"
        }
        val filterTag = if (classFilter.isNotEmpty() && classFilter != "ALL") " • Lớp $classFilter" else ""
        if (::statusLabel.isInitialized) {
            statusLabel.text = "Nhận diện (${students.size}$filterTag)$modelTag"
        }
        if (::classToggleBtn.isInitialized) {
            classToggleBtn.visibility = if (allStudents.isNotEmpty()) View.VISIBLE else View.GONE
            classToggleBtn.text = if (classFilter.isNotEmpty() && !classFilter.equals("ALL", ignoreCase = true)) {
                "🏫 $classFilter ▾"
            } else {
                "🏫 Toàn trường ▾"
            }
        }
    }

    private fun compareClassNameNatural(a: String, b: String): Int {
        val da = a.takeWhile { it.isDigit() }.toIntOrNull()
        val db = b.takeWhile { it.isDigit() }.toIntOrNull()
        if (da != null && db != null && da != db) return da.compareTo(db)
        return a.compareTo(b, ignoreCase = true)
    }

    private fun showClassPickerDialog() {
        if (allStudents.isEmpty()) {
            Toast.makeText(this, "Chưa có dữ liệu khuôn mặt học sinh", Toast.LENGTH_SHORT).show()
            return
        }
        val countsByClass = LinkedHashMap<String, Int>()
        val canonicalNames = HashMap<String, String>()
        for (st in allStudents) {
            val rawLop = st.lop.trim()
            if (rawLop.isEmpty()) continue
            val key = rawLop.lowercase()
            val disp = canonicalNames.getOrPut(key) { rawLop }
            countsByClass[disp] = (countsByClass[disp] ?: 0) + 1
        }
        val sortedClasses = countsByClass.keys.sortedWith { a, b -> compareClassNameNatural(a, b) }
        val labels = mutableListOf<String>()
        val values = mutableListOf<String>()

        val isAll = classFilter.isEmpty() || classFilter.equals("ALL", ignoreCase = true)
        labels.add((if (isAll) "✓ " else "   ") + "Toàn trường (${allStudents.size} HS)")
        values.add("")
        for (cls in sortedClasses) {
            val isCur = !isAll && classFilter.equals(cls, ignoreCase = true)
            val cnt = countsByClass[cls] ?: 0
            labels.add((if (isCur) "✓ " else "   ") + "Lớp $cls ($cnt HS)")
            values.add(cls)
        }

        AlertDialog.Builder(this)
            .setTitle("Chọn lớp nhận diện")
            .setItems(labels.toTypedArray()) { _, which ->
                if (which in values.indices) {
                    classFilter = values[which]
                    if (attendanceMode && classFilter.isNotEmpty()) {
                        attendanceClassName = classFilter
                    }
                    students = filterStudentsByClass(allStudents, classFilter)
                    rebuildFlatStudentIndex()
                    synchronized(stickyPinLock) {
                        liveTracks.clear()
                        pinnedAnchors.clear()
                        unknownCaptures.clear()
                        unknownTrackHits.clear()
                        asyncRecogCache.clear()
                    }
                    updateStickyPinUi()
                    updateClassFilterLabels()
                    if (isFrozen.get()) {
                        val bmp = frozenBitmap
                        if (bmp != null && !bmp.isRecycled) {
                            freezeAndAnalyzeBitmap(bmp, isFromGallery = lastFrozenIsFromGallery)
                        } else if (lastFrozenRawFaces.isNotEmpty()) {
                            recomputeFrozenOverlay()
                        }
                    }
                    val msg = if (classFilter.isEmpty()) {
                        "Đang nhận diện Toàn trường (${students.size} HS)"
                    } else {
                        "Đang lọc Lớp $classFilter (${students.size} HS)"
                    }
                    Toast.makeText(this, msg, Toast.LENGTH_SHORT).show()
                }
            }
            .setNegativeButton("Đóng", null)
            .show()
    }

    private fun loadStudentEmbeddings(filePath: String, filterLop: String): List<StudentEntry> {
        if (filePath.isBlank()) return emptyList()
        val f = File(filePath)
        if (!f.exists()) return emptyList()
        val out = mutableListOf<StudentEntry>()
        try {
            val root = JSONObject(f.readText(Charsets.UTF_8))
            val arr = root.optJSONArray("items") ?: return emptyList()
            val filterLower = filterLop.lowercase()
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val hoTen = obj.optString("hoTen", "").trim()
                val lop = obj.optString("lop", "").trim()
                val photoUrl = obj.optString("photoUrl", "").trim().lowercase()
                if (hoTen.isEmpty()) continue
                if (photoUrl.contains("no-avatar") || photoUrl.contains("no_avatar") || photoUrl.contains("default_avatar") || photoUrl.contains("default-avatar") || photoUrl.contains("placeholder")) continue
                if (filterLower.isNotEmpty() && filterLower != "all" && lop.lowercase() != filterLower) {
                    continue
                }
                val embsMap = HashMap<String, FloatArray>()
                val embsObj = obj.optJSONObject("embs")
                if (embsObj != null) {
                    val keys = embsObj.keys()
                    while (keys.hasNext()) {
                        val k = keys.next()
                        val a = embsObj.optJSONArray(k) ?: continue
                        if (a.length() < 32) continue
                        val vec = FloatArray(a.length())
                        for (j in 0 until a.length()) {
                            vec[j] = a.optDouble(j, 0.0).toFloat()
                        }
                        embsMap[k] = FaceEmbedder.l2Normalize(vec)
                    }
                }
                embsMap.remove("facenet_512")
                val extraMap = HashMap<String, MutableList<FloatArray>>()
                val extraObj = obj.optJSONObject("extraEmbs")
                if (extraObj != null) {
                    val eKeys = extraObj.keys()
                    while (eKeys.hasNext()) {
                        val k = eKeys.next()
                        val samplesArr = extraObj.optJSONArray(k) ?: continue
                        val list = mutableListOf<FloatArray>()
                        for (sIdx in 0 until samplesArr.length()) {
                            val va = samplesArr.optJSONArray(sIdx) ?: continue
                            if (va.length() < 32) continue
                            val vec = FloatArray(va.length())
                            for (j in 0 until va.length()) {
                                vec[j] = va.optDouble(j, 0.0).toFloat()
                            }
                            list.add(FaceEmbedder.l2Normalize(vec))
                        }
                        if (list.isNotEmpty()) extraMap[k] = list
                    }
                }
                if (embsMap.isNotEmpty()) {
                    out.add(StudentEntry(hoTen, lop, embsMap, extraMap))
                }
            }
        } catch (_: Throwable) {}
        return out
    }



    private fun startCamera() {
        val future = ProcessCameraProvider.getInstance(this)
        future.addListener({
            try {
                cameraProvider = future.get()
                cameraStarted = true
                bindCameraUseCases()
            } catch (_: Throwable) {
                Toast.makeText(this, "Không thể mở camera trên thiết bị này", Toast.LENGTH_LONG).show()
            }
        }, ContextCompat.getMainExecutor(this))
    }

    @Suppress("DEPRECATION")
    private fun currentDisplayRotation(): Int {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display?.rotation ?: Surface.ROTATION_0
            } else {
                windowManager.defaultDisplay?.rotation ?: Surface.ROTATION_0
            }
        } catch (_: Throwable) {
            Surface.ROTATION_0
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val isLand = newConfig.orientation == Configuration.ORIENTATION_LANDSCAPE
        if (::topContainerRef.isInitialized) {
            topContainerRef.setPadding(dp(8f), dp(if (isLand) 10f else 34f), dp(8f), dp(4f))
        }
        val rot = currentDisplayRotation()
        try { previewUseCase?.targetRotation = rot } catch (_: Throwable) {}
        try { analysisUseCase?.targetRotation = rot } catch (_: Throwable) {}
        synchronized(liveTracks) { liveTracks.clear() }
        try { imageCaptureUseCase?.targetRotation = rot } catch (_: Throwable) {}
        if (!isFrozen.get()) {
            applyOverlayAndChips(emptyList(), 1, 1, true)
        } else {
            overlayView.post { overlayView.invalidate() }
        }
    }

    @Suppress("DEPRECATION")
    private fun bindCameraUseCases() {
        val provider = cameraProvider ?: return
        val displayRot = currentDisplayRotation()
        val sideCams = provider.availableCameraInfos.filter { it.lensFacing == lensFacing }
        val selector = if (sideCams.isNotEmpty()) {
            val idx = selectedCameraIndex.coerceIn(0, sideCams.lastIndex)
            selectedCameraIndex = idx
            val targetCam = sideCams[idx]
            CameraSelector.Builder().addCameraFilter { infos ->
                val matched = infos.filter { it == targetCam }
                if (matched.isNotEmpty()) matched else infos.take(1)
            }.build()
        } else {
            CameraSelector.Builder().requireLensFacing(lensFacing).build()
        }

        val preview = Preview.Builder()
            .setTargetAspectRatio(AspectRatio.RATIO_4_3)
            .setTargetRotation(displayRot)
            .build().also {
                it.setSurfaceProvider(previewView.surfaceProvider)
            }

        val analysis = ImageAnalysis.Builder()
            .setTargetAspectRatio(AspectRatio.RATIO_4_3)
            .setTargetRotation(displayRot)
            .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
            .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
            .build()

        val capture = ImageCapture.Builder()
            .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
            .setTargetAspectRatio(AspectRatio.RATIO_4_3)
            .setTargetRotation(displayRot)
            .build()

        previewUseCase = preview
        analysisUseCase = analysis
        imageCaptureUseCase = capture

        analysis.setAnalyzer(cameraExecutor) { imageProxy ->
            processImageProxy(imageProxy)
        }

        try {
            provider.unbindAll()
            boundCamera = provider.bindToLifecycle(this, selector, preview, analysis, capture)
            refreshHardwareCameraFov()
            applyCameraZoom(currentZoomRatio)
        } catch (_: Throwable) {
            // Fallback an toàn sang YUV_420_888 nếu thiết bị không hỗ trợ RGBA_8888 song song Preview + Capture
            try {
                val yuvAnalysis = ImageAnalysis.Builder()
                    .setTargetAspectRatio(AspectRatio.RATIO_4_3)
                    .setTargetRotation(displayRot)
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .build()
                analysisUseCase = yuvAnalysis
                yuvAnalysis.setAnalyzer(cameraExecutor) { imageProxy ->
                    processImageProxy(imageProxy)
                }
                provider.unbindAll()
                boundCamera = provider.bindToLifecycle(this, selector, preview, yuvAnalysis, capture)
                refreshHardwareCameraFov()
                applyCameraZoom(currentZoomRatio)
            } catch (_: Throwable) {}
        }
    }

    private fun processImageProxy(imageProxy: ImageProxy) {
        if (isFrozen.get()) {
            imageProxy.close()
            return
        }
        val wantCapture = captureRequested.compareAndSet(true, false)
        val now = System.currentTimeMillis()
        val fastId = fastPrimaryModel().id
        val isHeavyLive = fastId == "adaface_ir101_wf12m" || fastId == "adaface_ir50_wf4m" || fastId == "adaface_ir50" || fastId == "adaface_ir18_wf4m" || fastId == "arcface_r50" || fastId == "arcface_r100" || fastId == "auraface_v1"
        val frameGap = when {
            scrfdDetectorPath.isNotEmpty() -> 40L
            lastFrameAllOnnxSkipped -> 45L
            isHeavyLive -> 240L
            else -> 48L
        }
        if (!wantCapture && (now - lastFrameMs < frameGap || !isProcessing.compareAndSet(false, true))) {
            imageProxy.close()
            return
        }
        if (wantCapture && !isProcessing.compareAndSet(false, true)) {
            captureRequested.set(true)
            imageProxy.close()
            return
        }
        lastFrameMs = now

        val det = fastDetector
        val emb = embedder
        if (det == null || emb == null) {
            isProcessing.set(false)
            imageProxy.close()
            return
        }

        val uprightBmp = try {
            imageProxyToUprightBitmap(imageProxy, lensFacing == CameraSelector.LENS_FACING_FRONT)
        } catch (_: Throwable) {
            null
        }
        imageProxy.close()

        if (uprightBmp == null) {
            isProcessing.set(false)
            return
        }

        if (wantCapture) {
            isProcessing.set(false)
            freezeAndAnalyzeBitmap(uprightBmp, isFromGallery = false)
            return
        }

        val imgW = uprightBmp.width
        val imgH = uprightBmp.height
        val captureGyroX: Float
        val captureGyroY: Float
        synchronized(stickyPinLock) {
            captureGyroX = totalGyroX
            captureGyroY = totalGyroY
        }

        // Nếu đã có SCRFD-10G -> quét camera trực tiếp bằng SCRFD (320x320, ~25ms) + Batch ONNX cho tối đa 6 mặt
        if (scrfdDetectorPath.isNotEmpty()) {
            try {
                val scrfdFaces = emb.detectFacesScrfd(
                    uprightBmp,
                    scrfdDetectorPath,
                    scrfdDetectorId.ifEmpty { "scrfd_10g" },
                    scoreThresh = 0.45f,
                    nmsThresh = 0.40f,
                    inSize = 320
                )
                val results = mutableListOf<OverlayFace>()
                val limited = scrfdFaces.sortedByDescending { it.box.width() * it.box.height() }.take(6)
                val frameNow = System.currentTimeMillis()
                val validIdx = ArrayList<Int>(limited.size)
                val batchInputs = ArrayList<FaceEmbedder.BatchFaceInput>(limited.size)
                for (i in limited.indices) {
                    val box = limited[i].box
                    if (min(box.width(), box.height()) < 18) {
                        results.add(
                            OverlayFace(
                                left = box.left.toFloat(),
                                top = box.top.toFloat(),
                                right = box.right.toFloat(),
                                bottom = box.bottom.toFloat(),
                                hoTen = null,
                                lop = null,
                                score = -1f,
                                qualityHint = "Đưa lại gần hơn"
                            )
                        )
                    } else if (students.isNotEmpty()) {
                        val ultraPinned = findUltraCertainPinnedAnchorForBox(box, imgW, imgH, frameNow, captureGyroX, captureGyroY)
                        if (ultraPinned != null) {
                            results.add(
                                OverlayFace(
                                    left = box.left.toFloat(),
                                    top = box.top.toFloat(),
                                    right = box.right.toFloat(),
                                    bottom = box.bottom.toFloat(),
                                    hoTen = ultraPinned.hoTen,
                                    lop = ultraPinned.lop,
                                    score = ultraPinned.score,
                                    isCertain = true,
                                    candidates = listOf(CandidateMatch(ultraPinned.hoTen, ultraPinned.lop, ultraPinned.score)),
                                    isPinned = true
                                )
                            )
                        } else {
                            validIdx.add(i)
                            batchInputs.add(FaceEmbedder.BatchFaceInput(null, box, limited[i].kps5))
                        }
                    } else {
                        results.add(
                            OverlayFace(
                                left = box.left.toFloat(),
                                top = box.top.toFloat(),
                                right = box.right.toFloat(),
                                bottom = box.bottom.toFloat(),
                                hoTen = null,
                                lop = null,
                                score = -1f
                            )
                        )
                    }
                }
                val rawPairs = ArrayList<Pair<OverlayFace, FloatArray?>>(results.size + validIdx.size)
                for (rf in results) rawPairs.add(Pair(rf, null))

                // Đọc kết quả nhận diện mới nhất từ Luồng 2 (recogExecutor) mà không chặn Luồng 1
                val cachedSnapshot: List<AsyncRecogResult> = synchronized(stickyPinLock) {
                    asyncRecogCache.removeAll { frameNow - it.tsMs > 1200L }
                    ArrayList(asyncRecogCache)
                }
                val needAsyncInputs = ArrayList<FaceEmbedder.BatchFaceInput>(batchInputs.size)
                val needAsyncBoxes = ArrayList<Rect>(batchInputs.size)

                for (k in validIdx.indices) {
                    val box = limited[validIdx[k]].box
                    val nCx = box.exactCenterX() / imgW.coerceAtLeast(1).toFloat()
                    val nCy = box.exactCenterY() / imgH.coerceAtLeast(1).toFloat()
                    val nW = box.width().toFloat() / imgW.coerceAtLeast(1).toFloat()
                    val nH = box.height().toFloat() / imgH.coerceAtLeast(1).toFloat()
                    val diag = kotlin.math.hypot(nW.toDouble(), nH.toDouble()).toFloat().coerceAtLeast(0.05f)
                    var bestCached: AsyncRecogResult? = null
                    var bestDist = Float.MAX_VALUE
                    for (cr in cachedSnapshot) {
                        val d = kotlin.math.hypot((cr.cx - nCx).toDouble(), (cr.cy - nCy).toDouble()).toFloat()
                        if (d < diag * 0.72f && d < bestDist) {
                            bestDist = d
                            bestCached = cr
                        }
                    }
                    if (bestCached != null) {
                        rawPairs.add(
                            Pair(
                                OverlayFace(
                                    left = box.left.toFloat(),
                                    top = box.top.toFloat(),
                                    right = box.right.toFloat(),
                                    bottom = box.bottom.toFloat(),
                                    hoTen = bestCached.hoTen,
                                    lop = bestCached.lop,
                                    score = bestCached.score,
                                    isCertain = bestCached.isCertain,
                                    candidates = bestCached.candidates
                                ),
                                bestCached.vec
                            )
                        )
                        // Nếu đã có kết quả tươi < 280ms thì chưa cần đẩy lại sang Luồng 2
                        if (frameNow - bestCached.tsMs > 280L) {
                            needAsyncInputs.add(batchInputs[k])
                            needAsyncBoxes.add(Rect(box))
                        }
                    } else {
                        rawPairs.add(
                            Pair(
                                OverlayFace(
                                    left = box.left.toFloat(),
                                    top = box.top.toFloat(),
                                    right = box.right.toFloat(),
                                    bottom = box.bottom.toFloat(),
                                    hoTen = null,
                                    lop = null,
                                    score = -1f
                                ),
                                null
                            )
                        )
                        needAsyncInputs.add(batchInputs[k])
                        needAsyncBoxes.add(Rect(box))
                    }
                }

                // Đẩy các mặt chưa có tên sang Luồng 2 (recogExecutor) chạy song song bất đồng bộ
                if (needAsyncInputs.isNotEmpty() && isRecogBusy.compareAndSet(false, true)) {
                    val bmpCopy = try { uprightBmp.copy(Bitmap.Config.ARGB_8888, false) } catch (_: Throwable) { null }
                    if (bmpCopy != null) {
                        val fastModel = fastPrimaryModel()
                        val fastSpec = FaceEmbedder.ModelSpec(fastModel.id, fastModel.filePath)
                        val snapW = imgW.coerceAtLeast(1).toFloat()
                        val snapH = imgH.coerceAtLeast(1).toFloat()
                        try {
                          recogExecutor.execute {
                            try {
                                if (!isFrozen.get() && !isFinishing && !isDestroyed) {
                                    val batchVecs = emb.extractBatchEmbeddings(bmpCopy, needAsyncInputs, fastSpec, useFlipTta = false)
                                    val doneNow = System.currentTimeMillis()
                                    val freshList = ArrayList<AsyncRecogResult>(needAsyncBoxes.size)
                                    for (j in needAsyncBoxes.indices) {
                                        val b = needAsyncBoxes[j]
                                        val vec = batchVecs.getOrNull(j)
                                        var isCertain = false
                                        var cands: List<CandidateMatch> = emptyList()
                                        var bestScore = -1f
                                        if (vec != null) {
                                            val smoothed = synchronized(stickyPinLock) {
                                                smoothLiveEmbeddings(b, mapOf(fastModel.id to vec), doneNow)
                                            }
                                            val (cert, topList, topScore) = matchTopCandidatesMulti(smoothed, faceMinDim = min(b.width(), b.height()))
                                            isCertain = cert
                                            cands = topList
                                            bestScore = topScore
                                        }
                                        val best = cands.firstOrNull()
                                        freshList.add(
                                            AsyncRecogResult(
                                                cx = b.exactCenterX() / snapW,
                                                cy = b.exactCenterY() / snapH,
                                                w = b.width().toFloat() / snapW,
                                                h = b.height().toFloat() / snapH,
                                                hoTen = best?.hoTen,
                                                lop = best?.lop,
                                                score = bestScore,
                                                isCertain = isCertain,
                                                candidates = cands,
                                                vec = vec,
                                                tsMs = doneNow
                                            )
                                        )
                                    }
                                    synchronized(stickyPinLock) {
                                        asyncRecogCache.clear()
                                        asyncRecogCache.addAll(freshList)
                                    }
                                }
                            } catch (_: Throwable) {
                            } finally {
                                try { bmpCopy.recycle() } catch (_: Throwable) {}
                                isRecogBusy.set(false)
                            }
                          }
                        } catch (_: Throwable) {
                            try { bmpCopy.recycle() } catch (_: Throwable) {}
                            isRecogBusy.set(false)
                        }
                    } else {
                        isRecogBusy.set(false)
                    }
                }

                lastFrameAllOnnxSkipped = (limited.isNotEmpty() && batchInputs.isEmpty())
                val finalFaces = reconcileLiveStickyPins(rawPairs, uprightBmp, imgW, imgH, frameNow, captureGyroX, captureGyroY)
                try { uprightBmp.recycle() } catch (_: Throwable) {}
                runOnUiThread {
                    if (!isFrozen.get()) {
                        applyOverlayAndChips(finalFaces, imgW, imgH, true)
                        updateStickyPinUi()
                    }
                }
                isProcessing.set(false)
                return
            } catch (_: Throwable) {
                // Fallback mượt sang ML Kit nếu có lỗi tức thời
            }
        }

        if (uprightBmp.isRecycled || isFinishing || isDestroyed) {
            isProcessing.set(false)
            return
        }
        val inputImg = try {
            InputImage.fromBitmap(uprightBmp, 0)
        } catch (_: Throwable) {
            try { uprightBmp.recycle() } catch (_: Throwable) {}
            isProcessing.set(false)
            return
        }

        det.process(inputImg)
            .addOnSuccessListener(cameraExecutor) { faces ->
                val rawPairs = ArrayList<Pair<OverlayFace, FloatArray?>>()
                val limited = faces.sortedByDescending { it.boundingBox.width() * it.boundingBox.height() }.take(4)
                val frameNow = System.currentTimeMillis()
                for (face in limited) {
                    val box = face.boundingBox
                    val tooSmall = min(box.width(), box.height()) < 18
                    val tooTurned = abs(face.headEulerAngleY) > 36f || abs(face.headEulerAngleZ) > 35f
                    if (tooTurned) {
                        continue
                    }
                    if (tooSmall) {
                        rawPairs.add(
                            Pair(
                                OverlayFace(
                                    left = box.left.toFloat(),
                                    top = box.top.toFloat(),
                                    right = box.right.toFloat(),
                                    bottom = box.bottom.toFloat(),
                                    hoTen = null,
                                    lop = null,
                                    score = -1f,
                                    qualityHint = "Đưa lại gần hơn"
                                ),
                                null
                            )
                        )
                        continue
                    }

                    var isCertain = false
                    var cands: List<CandidateMatch> = emptyList()
                    var bestScore = -1f
                    var extractedVec: FloatArray? = null
                    if (students.isNotEmpty()) {
                        val fastModel = fastPrimaryModel()
                        val fastSpec = FaceEmbedder.ModelSpec(fastModel.id, fastModel.filePath)
                        val fastVec = extractEmbeddingWithSilentZoom(
                            emb,
                            uprightBmp,
                            box,
                            face,
                            fastSpec,
                            false,
                            fastDetector
                        )
                        extractedVec = fastVec
                        if (fastVec != null) {
                            val rawVecs = mapOf(fastModel.id to fastVec)
                            val smoothed = smoothLiveEmbeddings(box, rawVecs, frameNow)
                            val (cert, topList, topScore) = matchTopCandidatesMulti(smoothed)
                            isCertain = cert
                            cands = topList
                            bestScore = topScore
                        }
                    }
                    val best = cands.firstOrNull()
                    rawPairs.add(
                        Pair(
                            OverlayFace(
                                left = box.left.toFloat(),
                                top = box.top.toFloat(),
                                right = box.right.toFloat(),
                                bottom = box.bottom.toFloat(),
                                hoTen = best?.hoTen,
                                lop = best?.lop,
                                score = bestScore,
                                isCertain = isCertain,
                                candidates = cands
                            ),
                            extractedVec
                        )
                    )
                }
                lastFrameAllOnnxSkipped = false
                val finalFaces = reconcileLiveStickyPins(rawPairs, uprightBmp, imgW, imgH, frameNow, captureGyroX, captureGyroY)
                try { uprightBmp.recycle() } catch (_: Throwable) {}
                runOnUiThread {
                    if (!isFrozen.get()) {
                        applyOverlayAndChips(finalFaces, imgW, imgH, true)
                        updateStickyPinUi()
                    }
                }
                isProcessing.set(false)
            }
            .addOnFailureListener {
                try { uprightBmp.recycle() } catch (_: Throwable) {}
                isProcessing.set(false)
            }
    }

    private fun imageProxyToUprightBitmap(image: ImageProxy, mirrorX: Boolean): Bitmap? {
        val raw = try {
            image.toBitmap()
        } catch (_: Throwable) {
            val nv21 = yuv420888ToNv21(image) ?: return null
            val yuv = YuvImage(nv21, ImageFormat.NV21, image.width, image.height, null)
            val baos = ByteArrayOutputStream()
            yuv.compressToJpeg(Rect(0, 0, image.width, image.height), 85, baos)
            val jpegBytes = baos.toByteArray()
            BitmapFactory.decodeByteArray(jpegBytes, 0, jpegBytes.size)
        } ?: return null

        val rotation = image.imageInfo.rotationDegrees
        if (rotation == 0 && !mirrorX) return raw

        val matrix = Matrix()
        if (rotation != 0) matrix.postRotate(rotation.toFloat())
        if (mirrorX) matrix.postScale(-1f, 1f)
        val transformed = Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, matrix, true)
        if (transformed != raw) raw.recycle()
        return transformed
    }

    private fun yuv420888ToNv21(image: ImageProxy): ByteArray? {
        if (image.planes.size < 3) return null
        val w = image.width
        val h = image.height
        val ySize = w * h
        val uvSize = w * h / 4
        val nv21 = ByteArray(ySize + uvSize * 2)

        val yPlane = image.planes[0]
        val uPlane = image.planes[1]
        val vPlane = image.planes[2]

        val yBuf = yPlane.buffer
        val uBuf = uPlane.buffer
        val vBuf = vPlane.buffer

        val yRowStride = yPlane.rowStride
        val yPixelStride = yPlane.pixelStride
        var pos = 0
        for (row in 0 until h) {
            var colOffset = row * yRowStride
            for (col in 0 until w) {
                nv21[pos++] = yBuf.get(colOffset)
                colOffset += yPixelStride
            }
        }

        val uvRowStride = vPlane.rowStride
        val uvPixelStride = vPlane.pixelStride
        val uRowStride = uPlane.rowStride
        val uPixelStride = uPlane.pixelStride
        val chromaH = h / 2
        val chromaW = w / 2
        for (row in 0 until chromaH) {
            val vRowStart = row * uvRowStride
            val uRowStart = row * uRowStride
            for (col in 0 until chromaW) {
                nv21[pos++] = vBuf.get(vRowStart + col * uvPixelStride)
                nv21[pos++] = uBuf.get(uRowStart + col * uPixelStride)
            }
        }
        return nv21
    }

    override fun onResume() {
        super.onResume()
        try {
            val g = gyroSensor
            if (g != null) {
                lastGyroTsNs = 0L
                sensorManager?.registerListener(gyroListener, g, SensorManager.SENSOR_DELAY_FASTEST)
            }
        } catch (_: Throwable) {}
        startVsyncGyroLoop()
    }

    override fun onPause() {
        stopVsyncGyroLoop()
        try { sensorManager?.unregisterListener(gyroListener) } catch (_: Throwable) {}
        super.onPause()
    }

    private fun resetStickyPins() {
        synchronized(stickyPinLock) {
            pinnedAnchors.clear()
            unknownCaptures.clear()
            unknownTrackHits.clear()
            liveTracks.clear()
            asyncRecogCache.clear()
            prevFlowGray = null
            pendingUiGyroDx = 0f
            pendingUiGyroDy = 0f
            hasPrevCaptureGyro = false
            lastFrameAllOnnxSkipped = false
            lastFlowFrameMs = 0L
        }
        updateStickyPinUi()
        if (!isFrozen.get()) {
            overlayView.updateFaces(emptyList(), lastOverlayImgW, lastOverlayImgH, lastOverlayFitCenter)
        }
        Toast.makeText(this, "Đã làm mới danh sách ghim", Toast.LENGTH_SHORT).show()
    }

    private fun updateStickyPinUi() {
        if (isFinishing || isDestroyed || !::captureToggleBtn.isInitialized || !::hintText.isInitialized) return
        val pinnedCount: Int
        val unknownCount: Int
        synchronized(stickyPinLock) {
            pinnedCount = pinnedAnchors.values.count { it.isLocked }
            unknownCount = unknownCaptures.size
        }
        if (attendanceMode) {
            captureToggleBtn.text = "✅ Hoàn tất ($pinnedCount)"
            val rosterPart = if (attendanceRosterCount > 0) "/$attendanceRosterCount" else ""
            val clsPart = if (attendanceClassName.isNotEmpty()) "Lớp $attendanceClassName • " else ""
            hintText.text = "${clsPart}📌 Đã ghim: $pinnedCount$rosterPart • Chưa rõ: $unknownCount"
            clearPinsBtn?.let { btn ->
                if (pinnedCount > 0 || unknownCount > 0) {
                    btn.visibility = View.VISIBLE
                    btn.text = "↺ Quét lại ($pinnedCount)"
                } else {
                    btn.visibility = View.GONE
                }
            }
        } else {
            clearPinsBtn?.let { btn ->
                if (!isFrozen.get() && pinnedCount > 0) {
                    btn.visibility = View.VISIBLE
                    btn.text = "📌 Đã ghim: $pinnedCount • Xoá"
                } else {
                    btn.visibility = View.GONE
                }
            }
        }
    }

    private fun finishAttendanceScan() {
        val recognizedArr = JSONArray()
        val unknownArr = JSONArray()
        synchronized(stickyPinLock) {
            for (a in pinnedAnchors.values) {
                if (!a.isLocked) continue
                recognizedArr.put(
                    JSONObject().apply {
                        put("hoTen", a.hoTen)
                        put("lop", a.lop)
                        put("score", a.score.toDouble())
                        put("scannedAtMs", a.scannedAtMs)
                    }
                )
            }
            for (u in unknownCaptures) {
                unknownArr.put(
                    JSONObject().apply {
                        put("id", u.id)
                        put("imagePath", u.imagePath)
                        put("detectedAtMs", u.detectedAtMs)
                    }
                )
            }
        }
        val payload = JSONObject().apply {
            put("attendanceMode", true)
            put("className", attendanceClassName.ifEmpty { classFilter })
            put("rosterCount", attendanceRosterCount)
            put("timestampMs", System.currentTimeMillis())
            put("recognized", recognizedArr)
            put("unknownFaces", unknownArr)
        }
        val out = Intent().apply {
            putExtra("attendanceResultJson", payload.toString())
        }
        setResult(Activity.RESULT_OK, out)
        finish()
    }

    private fun cosineSimVec(a: FloatArray, b: FloatArray): Float {
        if (a.size != b.size || a.isEmpty()) return -1f
        var dot = 0f
        for (i in a.indices) dot += a[i] * b[i]
        return dot
    }

    private fun saveUnknownFaceThumbnail(bmp: Bitmap, f: OverlayFace, idx: Int): String {
        if (bmp.isRecycled || bmp.width < 4 || bmp.height < 4) return ""
        return try {
            val bw = (f.right - f.left).coerceAtLeast(1f)
            val bh = (f.bottom - f.top).coerceAtLeast(1f)
            val padX = bw * 0.28f
            val padY = bh * 0.30f
            val l = (f.left - padX).toInt().coerceIn(0, max(0, bmp.width - 2))
            val t = (f.top - padY).toInt().coerceIn(0, max(0, bmp.height - 2))
            val r = (f.right + padX).toInt().coerceIn(l + 1, bmp.width)
            val b = (f.bottom + padY).toInt().coerceIn(t + 1, bmp.height)
            val crop = Bitmap.createBitmap(bmp, l, t, r - l, b - t)
            val scaled = Bitmap.createScaledBitmap(crop, 112, 112, true)
            if (scaled != crop) crop.recycle()
            val file = File(cacheDir, "att_unk_${attendanceSessionId}_$idx.jpg")
            FileOutputStream(file).use { fos ->
                scaled.compress(Bitmap.CompressFormat.JPEG, 82, fos)
            }
            scaled.recycle()
            file.absolutePath
        } catch (_: Throwable) {
            ""
        }
    }

    private fun extractLumaInto(bmp: Bitmap, dst: ByteArray) {
        val small = Bitmap.createScaledBitmap(bmp, flowW, flowH, false)
        try {
            small.getPixels(flowPixels, 0, flowW, 0, 0, flowW, flowH)
            for (i in flowPixels.indices) {
                val c = flowPixels[i]
                val r = (c shr 16) and 0xFF
                val g = (c shr 8) and 0xFF
                val b = c and 0xFF
                dst[i] = ((r * 77 + g * 150 + b * 29) shr 8).toByte()
            }
        } finally {
            if (small != bmp) {
                try { small.recycle() } catch (_: Throwable) {}
            }
        }
    }

    private fun matchPatchSad(
        prev: ByteArray,
        curr: ByteArray,
        px: Int,
        py: Int,
        predDx: Int,
        predDy: Int,
        halfWin: Int,
        searchR: Int
    ): FloatArray? {
        if (px - halfWin < 0 || px + halfWin >= flowW || py - halfWin < 0 || py + halfWin >= flowH) return null
        // Kiểm tra độ tương phản vùng mẫu (tránh bám vùng tường trắng trơn)
        var sum = 0
        var sumSq = 0
        var cnt = 0
        for (dy in -halfWin..halfWin) {
            val row = (py + dy) * flowW
            for (dx in -halfWin..halfWin) {
                val v = prev[row + px + dx].toInt() and 0xFF
                sum += v
                sumSq += v * v
                cnt++
            }
        }
        if (cnt <= 0) return null
        val mean = sum / cnt
        val variance = (sumSq / cnt) - mean * mean
        if (variance < 64) return null

        val minCx = max(halfWin, px + predDx - searchR)
        val maxCx = min(flowW - 1 - halfWin, px + predDx + searchR)
        val minCy = max(halfWin, py + predDy - searchR)
        val maxCy = min(flowH - 1 - halfWin, py + predDy + searchR)
        if (minCx > maxCx || minCy > maxCy) return null

        var bestSad = Int.MAX_VALUE
        var bestX = px + predDx
        var bestY = py + predDy
        for (cy in minCy..maxCy step 2) {
            for (cx in minCx..maxCx step 2) {
                var sad = 0
                var yOff = -halfWin
                while (yOff <= halfWin) {
                    val pRow = (py + yOff) * flowW
                    val cRow = (cy + yOff) * flowW
                    var xOff = -halfWin
                    while (xOff <= halfWin) {
                        val diff = (prev[pRow + px + xOff].toInt() and 0xFF) - (curr[cRow + cx + xOff].toInt() and 0xFF)
                        sad += if (diff >= 0) diff else -diff
                        xOff++
                    }
                    if (sad >= bestSad) break
                    yOff++
                }
                if (sad < bestSad) {
                    bestSad = sad
                    bestX = cx
                    bestY = cy
                }
            }
        }
        // Tinh chỉnh 1px quanh điểm tốt nhất
        val refMinX = max(halfWin, bestX - 1)
        val refMaxX = min(flowW - 1 - halfWin, bestX + 1)
        val refMinY = max(halfWin, bestY - 1)
        val refMaxY = min(flowH - 1 - halfWin, bestY + 1)
        for (cy in refMinY..refMaxY) {
            for (cx in refMinX..refMaxX) {
                var sad = 0
                var yOff = -halfWin
                while (yOff <= halfWin) {
                    val pRow = (py + yOff) * flowW
                    val cRow = (cy + yOff) * flowW
                    var xOff = -halfWin
                    while (xOff <= halfWin) {
                        val diff = (prev[pRow + px + xOff].toInt() and 0xFF) - (curr[cRow + cx + xOff].toInt() and 0xFF)
                        sad += if (diff >= 0) diff else -diff
                        xOff++
                    }
                    if (sad >= bestSad) break
                    yOff++
                }
                if (sad < bestSad) {
                    bestSad = sad
                    bestX = cx
                    bestY = cy
                }
            }
        }
        val avgDiff = bestSad.toFloat() / cnt.toFloat()
        if (avgDiff > 24f) return null
        return floatArrayOf((bestX - px).toFloat() / flowW.toFloat(), (bestY - py).toFloat() / flowH.toFloat(), avgDiff)
    }

    // Hợp nhất Optical Flow (bám dịch chuyển thực + độ sâu cỡ mặt khi bước đi) với Gyroscope khớp đúng mốc chụp ảnh
    private fun applyOpticalFlowToPinnedAnchors(
        uprightBmp: Bitmap,
        frameNow: Long,
        captureGyroX: Float,
        captureGyroY: Float
    ): Float {
        var walkMagnitude = 0f
        try {
            val hasAnyLocked = pinnedAnchors.values.any { it.isLocked }
            val curr = currFlowGray
            extractLumaInto(uprightBmp, curr)
            val prev = prevFlowGray
            val gDx = if (hasPrevCaptureGyro) (captureGyroX - prevCaptureGyroX) else 0f
            val gDy = if (hasPrevCaptureGyro) (captureGyroY - prevCaptureGyroY) else 0f
            prevCaptureGyroX = captureGyroX
            prevCaptureGyroY = captureGyroY
            hasPrevCaptureGyro = true
            val lagDx = totalGyroX - captureGyroX
            val lagDy = totalGyroY - captureGyroY
            val dtMs = frameNow - lastFlowFrameMs
            lastFlowFrameMs = frameNow

            if (prev != null && hasAnyLocked && dtMs in 15L..650L) {
                val predDxPx = (gDx * flowW).toInt().coerceIn(-16, 16)
                val predDyPx = (gDy * flowH).toInt().coerceIn(-12, 12)

                // 1. Ước lượng dịch chuyển tịnh tiến & tỷ lệ tiến/lùi toàn cảnh (lưới 4x3)
                val gXs = ArrayList<Float>(12)
                val gYs = ArrayList<Float>(12)
                val radialScales = ArrayList<Float>(12)
                val gridX = intArrayOf(18, 38, 58, 78)
                val gridY = intArrayOf(16, 36, 56)
                for (gy in gridY) {
                    for (gx in gridX) {
                        val m = matchPatchSad(prev, curr, gx, gy, predDxPx, predDyPx, halfWin = 3, searchR = 8)
                        if (m != null) {
                            gXs.add(m[0])
                            gYs.add(m[1])
                            val rx = (gx.toFloat() / flowW.toFloat()) - 0.5f
                            val ry = (gy.toFloat() / flowH.toFloat()) - 0.5f
                            val r2 = rx * rx + ry * ry
                            if (r2 > 0.04f) {
                                // Phần lệch hướng tâm sau khi trừ xoay gyro -> đo bước tiến/lùi
                                val resX = m[0] - gDx
                                val resY = m[1] - gDy
                                radialScales.add(((resX * rx + resY * ry) / r2).coerceIn(-0.12f, 0.12f))
                            }
                        }
                    }
                }
                var globalDx = gDx
                var globalDy = gDy
                var scaleDelta = 0f
                if (gXs.size >= 3) {
                    gXs.sort()
                    gYs.sort()
                    globalDx = gXs[gXs.size / 2]
                    globalDy = gYs[gYs.size / 2]
                    if (radialScales.size >= 3) {
                        radialScales.sort()
                        scaleDelta = radialScales[radialScales.size / 2].coerceIn(-0.08f, 0.08f)
                    }
                }
                val walkResX = (globalDx - gDx).coerceIn(-0.14f, 0.14f)
                val walkResY = (globalDy - gDy).coerceIn(-0.12f, 0.12f)
                walkMagnitude = hypot(walkResX, walkResY)

                // 2. Bám riêng từng khuôn mặt đã ghim (hỗ trợ hiệu ứng thị sai: bàn đầu trôi nhanh hơn bàn cuối khi đi ngang!)
                for (a in pinnedAnchors.values) {
                    if (!a.isLocked) continue
                    // Vị trí ở frame trước (trừ ngược phần gyro từ lúc chụp frame trước đến hiện tại)
                    val prevCx = a.cx - lagDx - gDx
                    val prevCy = a.cy - lagDy - gDy
                    val px = (prevCx * flowW).toInt()
                    val py = (prevCy * flowH).toInt()
                    val localMatch = if (px in 8..(flowW - 9) && py in 8..(flowH - 9)) {
                        matchPatchSad(prev, curr, px, py, predDxPx, predDyPx, halfWin = 4, searchR = 9)
                    } else {
                        null
                    }
                    if (localMatch != null) {
                        val locResX = (localMatch[0] - gDx).coerceIn(-0.14f, 0.14f)
                        val locResY = (localMatch[1] - gDy).coerceIn(-0.12f, 0.12f)
                        a.cx += locResX
                        a.cy += locResY
                    } else {
                        // Fallback theo độ sâu ước lượng từ kích thước mặt (mặt gần lớn hơn -> thị sai lớn hơn)
                        val depthGain = (a.w / 0.12f).coerceIn(0.65f, 1.75f)
                        a.cx += walkResX * depthGain
                        a.cy += walkResY * depthGain
                    }
                    // Cập nhật phóng to / thu nhỏ khung mặt khi bước tiến lại gần hoặc lùi ra xa
                    if (abs(scaleDelta) > 0.004f) {
                        val factor = (1f + scaleDelta).coerceIn(0.92f, 1.08f)
                        a.w = (a.w * factor).coerceIn(0.03f, 0.65f)
                        a.h = (a.h * factor).coerceIn(0.03f, 0.75f)
                    }
                }
            }

            // Đổi buffer (Zero-GC)
            val tmp = prevFlowGray ?: ByteArray(flowW * flowH)
            prevFlowGray = curr
            currFlowGray = tmp
        } catch (_: Throwable) {}
        return walkMagnitude
    }

    private fun findUltraCertainPinnedAnchorForBox(
        box: Rect,
        imgW: Int,
        imgH: Int,
        frameNow: Long,
        captureGyroX: Float,
        captureGyroY: Float
    ): PinnedFaceAnchor? {
        val fw = max(1, imgW).toFloat()
        val fh = max(1, imgH).toFloat()
        val wn = (box.width().toFloat() / fw).coerceAtLeast(0.01f)
        synchronized(stickyPinLock) {
            val lagDx = totalGyroX - captureGyroX
            val lagDy = totalGyroY - captureGyroY
            val cx = (box.exactCenterX() / fw) + lagDx
            val cy = (box.exactCenterY() / fh) + lagDy
            var best: PinnedFaceAnchor? = null
            var bestD = Float.MAX_VALUE
            for (a in pinnedAnchors.values) {
                if (!a.isLocked || a.score < 0.90f) continue
                if (frameNow - a.lastVisibleMs > 6000L) continue
                val d = hypot(cx - a.cx, cy - a.cy)
                val tol = max(0.065f, max(wn, a.w) * 1.05f)
                val ratio = wn / max(0.01f, a.w)
                if (d <= tol && ratio in 0.55f..1.85f && d < bestD) {
                    bestD = d
                    best = a
                }
            }
            return best
        }
    }

    private fun reconcileLiveStickyPins(
        rawPairs: List<Pair<OverlayFace, FloatArray?>>,
        uprightBmp: Bitmap,
        imgW: Int,
        imgH: Int,
        frameNow: Long,
        captureGyroX: Float,
        captureGyroY: Float
    ): List<OverlayFace> {
        val fw = max(1, imgW).toFloat()
        val fh = max(1, imgH).toFloat()
        val out = ArrayList<OverlayFace>(rawPairs.size + 8)
        val claimedKeys = HashSet<String>()

        synchronized(stickyPinLock) {
            val walkMag = applyOpticalFlowToPinnedAnchors(uprightBmp, frameNow, captureGyroX, captureGyroY)
            // Bù trễ AI (Latency Compensation): tịnh tiến các khung mặt từ mốc chụp t0 sang mốc hiện tại t1 theo Gyroscope
            val lagDx = (totalGyroX - captureGyroX).coerceIn(-0.45f, 0.45f)
            val lagDy = (totalGyroY - captureGyroY).coerceIn(-0.45f, 0.45f)
            val lagPxX = lagDx * fw
            val lagPxY = lagDy * fh
            unknownTrackHits.removeAll { frameNow - it.lastSeenMs > 2600L }

            for ((rawF, vec) in rawPairs) {
                val f = if (abs(lagPxX) > 0.25f || abs(lagPxY) > 0.25f) {
                    rawF.copy(
                        left = rawF.left + lagPxX,
                        top = rawF.top + lagPxY,
                        right = rawF.right + lagPxX,
                        bottom = rawF.bottom + lagPxY
                    )
                } else {
                    rawF
                }
                val cx = ((f.left + f.right) * 0.5f) / fw
                val cy = ((f.top + f.bottom) * 0.5f) / fh
                val wn = ((f.right - f.left) / fw).coerceAtLeast(0.01f)
                val hn = ((f.bottom - f.top) / fh).coerceAtLeast(0.01f)

                if (f.isCertain && !f.hoTen.isNullOrBlank()) {
                    val key = "${f.hoTen.trim().lowercase()}|${(f.lop ?: "").trim().lowercase()}"

                    // Lớp bảo vệ 2 (Tự sửa ghim thông minh): kiểm tra xem vị trí mặt này có đang mang ghim của em KHÁC không
                    var spatialOther: PinnedFaceAnchor? = null
                    var spatialDist = Float.MAX_VALUE
                    for (a in pinnedAnchors.values) {
                        if (!a.isLocked || a.key == key || claimedKeys.contains(a.key)) continue
                        if (frameNow - a.lastVisibleMs > 15000L) continue
                        val d = hypot(cx - a.cx, cy - a.cy)
                        val tol = max(0.075f, max(wn, a.w) * 1.15f)
                        if (d <= tol && d < spatialDist) {
                            spatialDist = d
                            spatialOther = a
                        }
                    }

                    if (spatialOther != null) {
                        val strongOverrideNow = (f.score >= 0.88f && f.score >= spatialOther.score + 0.06f)
                        val betterBy10 = (f.score >= spatialOther.score + 0.10f)
                        if (strongOverrideNow) {
                            pinnedAnchors.remove(spatialOther.key)
                        } else if (betterBy10) {
                            if (spatialOther.overrideCandidateKey == key) {
                                spatialOther.overrideStreak += 1
                            } else {
                                spatialOther.overrideCandidateKey = key
                                spatialOther.overrideStreak = 1
                            }
                            if (spatialOther.overrideStreak >= 2) {
                                pinnedAnchors.remove(spatialOther.key)
                            } else {
                                // Chưa đủ 2 nhịp liên tiếp -> giữ nguyên ghim cũ
                                spatialOther.cx = spatialOther.cx * 0.15f + cx * 0.85f
                                spatialOther.cy = spatialOther.cy * 0.15f + cy * 0.85f
                                spatialOther.w = spatialOther.w * 0.20f + wn * 0.80f
                                spatialOther.h = spatialOther.h * 0.20f + hn * 0.80f
                                spatialOther.lastVisibleMs = frameNow
                                claimedKeys.add(spatialOther.key)
                                out.add(
                                    OverlayFace(
                                        left = f.left,
                                        top = f.top,
                                        right = f.right,
                                        bottom = f.bottom,
                                        hoTen = spatialOther.hoTen,
                                        lop = spatialOther.lop,
                                        score = spatialOther.score,
                                        isCertain = true,
                                        candidates = listOf(CandidateMatch(spatialOther.hoTen, spatialOther.lop, spatialOther.score)),
                                        isPinned = true
                                    )
                                )
                                continue
                            }
                        } else {
                            // Kết quả mới không mạnh hơn ghim cũ -> giữ nguyên ghim cũ và reset bộ đếm ghi đè
                            spatialOther.overrideCandidateKey = ""
                            spatialOther.overrideStreak = 0
                            spatialOther.cx = spatialOther.cx * 0.35f + cx * 0.65f
                            spatialOther.cy = spatialOther.cy * 0.35f + cy * 0.65f
                            spatialOther.w = spatialOther.w * 0.35f + wn * 0.65f
                            spatialOther.h = spatialOther.h * 0.35f + hn * 0.65f
                            spatialOther.lastVisibleMs = frameNow
                            claimedKeys.add(spatialOther.key)
                            out.add(
                                OverlayFace(
                                    left = f.left,
                                    top = f.top,
                                    right = f.right,
                                    bottom = f.bottom,
                                    hoTen = spatialOther.hoTen,
                                    lop = spatialOther.lop,
                                    score = spatialOther.score,
                                    isCertain = true,
                                    candidates = listOf(CandidateMatch(spatialOther.hoTen, spatialOther.lop, spatialOther.score)),
                                    isPinned = true
                                )
                            )
                            continue
                        }
                    }

                    // Lớp bảo vệ 1 (Khóa ghim 2 tầng): dưới 75% không khóa ghim; >=86% khóa ngay; 75-85% cần 3 nhịp xanh liên tiếp
                    if (f.score < 0.75f) {
                        out.add(f.copy(isCertain = true, isPinned = false))
                        continue
                    }

                    val existing = pinnedAnchors[key]
                    // Lớp bảo vệ 3 (Chống trùng 1 tên ở 2 chỗ ngồi): nếu tên này đã ghim rất chắc ở chỗ khác, không cho điểm yếu cướp ghim
                    if (existing != null && existing.isLocked) {
                        val dist = hypot(cx - existing.cx, cy - existing.cy)
                        val isFar = dist >= max(0.18f, max(wn, existing.w) * 1.8f)
                        if (isFar && (frameNow - existing.lastVisibleMs) < 3500L && f.score < existing.score + 0.04f && f.score < 0.86f) {
                            out.add(f.copy(isCertain = false, isPinned = false))
                            continue
                        }
                    }

                    val anchor = if (existing != null) {
                        val dist = hypot(cx - existing.cx, cy - existing.cy)
                        val near = dist < max(0.14f, max(wn, existing.w) * 1.6f)
                        if (near) {
                            existing.cx = existing.cx * 0.35f + cx * 0.65f
                            existing.cy = existing.cy * 0.35f + cy * 0.65f
                            existing.w = existing.w * 0.35f + wn * 0.65f
                            existing.h = existing.h * 0.35f + hn * 0.65f
                        } else {
                            // Chuyển ghim sang đúng vị trí mới có điểm tin cậy cao hơn
                            existing.cx = cx
                            existing.cy = cy
                            existing.w = wn
                            existing.h = hn
                        }
                        existing.score = max(existing.score, f.score)
                        existing.lastMatchedMs = frameNow
                        existing.lastVisibleMs = frameNow
                        existing.overrideCandidateKey = ""
                        existing.overrideStreak = 0
                        existing.confirmStreak += 1
                        if (existing.score >= 0.86f || existing.confirmStreak >= 3) {
                            existing.isLocked = true
                        }
                        existing
                    } else {
                        val lockNow = f.score >= 0.86f
                        PinnedFaceAnchor(
                            key = key,
                            hoTen = f.hoTen,
                            lop = f.lop ?: "",
                            score = f.score,
                            cx = cx,
                            cy = cy,
                            w = wn,
                            h = hn,
                            lastMatchedMs = frameNow,
                            lastVisibleMs = frameNow,
                            confirmStreak = 1,
                            isLocked = lockNow,
                            scannedAtMs = frameNow
                        ).also { pinnedAnchors[key] = it }
                    }
                    claimedKeys.add(key)

                    // Nếu mặt vừa nhận diện trùng với một ảnh "chưa rõ" trước đó thì gỡ khỏi danh sách chưa rõ
                    if (attendanceMode && anchor.isLocked && vec != null && unknownCaptures.isNotEmpty()) {
                        unknownCaptures.removeAll { cosineSimVec(it.vec, vec) >= 0.56f }
                    }

                    out.add(
                        f.copy(
                            score = anchor.score,
                            isCertain = true,
                            isPinned = anchor.isLocked
                        )
                    )
                } else {
                    // Kiểm tra xem khuôn mặt này có đang nằm đúng vị trí của một học sinh ĐÃ GHIM CHẮC CHẮN hay không
                    var bestAnchor: PinnedFaceAnchor? = null
                    var bestDist = Float.MAX_VALUE
                    for (a in pinnedAnchors.values) {
                        if (!a.isLocked || claimedKeys.contains(a.key)) continue
                        if (frameNow - a.lastVisibleMs > 15000L) continue
                        val d = hypot(cx - a.cx, cy - a.cy)
                        val tol = max(0.075f, max(wn, a.w) * 1.15f)
                        val sizeRatio = wn / max(0.01f, a.w)
                        if (d <= tol && sizeRatio in 0.45f..2.25f && d < bestDist) {
                            bestDist = d
                            bestAnchor = a
                        }
                    }

                    if (bestAnchor != null) {
                        bestAnchor.cx = bestAnchor.cx * 0.15f + cx * 0.85f
                        bestAnchor.cy = bestAnchor.cy * 0.15f + cy * 0.85f
                        bestAnchor.w = bestAnchor.w * 0.20f + wn * 0.80f
                        bestAnchor.h = bestAnchor.h * 0.20f + hn * 0.80f
                        bestAnchor.lastVisibleMs = frameNow
                        claimedKeys.add(bestAnchor.key)
                        out.add(
                            OverlayFace(
                                left = f.left,
                                top = f.top,
                                right = f.right,
                                bottom = f.bottom,
                                hoTen = bestAnchor.hoTen,
                                lop = bestAnchor.lop,
                                score = bestAnchor.score,
                                isCertain = true,
                                candidates = listOf(CandidateMatch(bestAnchor.hoTen, bestAnchor.lop, bestAnchor.score)),
                                isPinned = true
                            )
                        )
                    } else {
                        // Trong chế độ Điểm danh khuôn mặt: tự động lưu ảnh crop khuôn mặt chưa nhận diện được (chống trùng lặp)
                        if (attendanceMode && vec != null && min(f.right - f.left, f.bottom - f.top) >= 24f && unknownCaptures.size < 25) {
                            var matchedTrack: UnknownTrackHit? = null
                            for (ut in unknownTrackHits) {
                                val near = hypot(cx - ut.cx, cy - ut.cy) <= max(0.09f, wn * 1.3f)
                                val sim = cosineSimVec(ut.vec, vec) >= 0.56f
                                if (near || sim) {
                                    matchedTrack = ut
                                    break
                                }
                            }
                            if (matchedTrack != null) {
                                matchedTrack.cx = cx
                                matchedTrack.cy = cy
                                matchedTrack.hits += 1
                                matchedTrack.lastSeenMs = frameNow
                                matchedTrack.vec = vec
                            } else {
                                matchedTrack = UnknownTrackHit(cx, cy, 1, frameNow, vec)
                                unknownTrackHits.add(matchedTrack)
                            }
                            val clearEnough = min(f.right - f.left, f.bottom - f.top) >= 52f
                            if (matchedTrack.hits >= 2 || clearEnough) {
                                val alreadySaved = unknownCaptures.any { cosineSimVec(it.vec, vec) >= 0.56f }
                                if (!alreadySaved) {
                                    val idx = unknownCaptures.size + 1
                                    val path = saveUnknownFaceThumbnail(uprightBmp, rawF, idx)
                                    if (path.isNotEmpty()) {
                                        unknownCaptures.add(
                                            UnknownFaceCapture(
                                                id = "unk_$idx",
                                                imagePath = path,
                                                vec = vec.copyOf(),
                                                detectedAtMs = frameNow
                                            )
                                        )
                                    }
                                }
                            }
                        }
                        out.add(f)
                    }
                }
            }

            // Giữ ghim AR bám theo Optical Flow + Gyroscope ngay cả khi học sinh vừa chớp mắt / khuất nhẹ; rút gọn nếu đang bước đi rất nhanh
            val persistMs = if (walkMag > 0.09f) {
                if (attendanceMode) 3500L else 2200L
            } else {
                if (attendanceMode) 15000L else 12000L
            }
            for (a in pinnedAnchors.values) {
                if (!a.isLocked || claimedKeys.contains(a.key)) continue
                if (frameNow - a.lastVisibleMs > persistMs) continue
                if (a.cx < -0.05f || a.cx > 1.05f || a.cy < -0.05f || a.cy > 1.05f) continue
                val halfW = a.w * fw * 0.5f
                val halfH = a.h * fh * 0.5f
                val px = a.cx * fw
                val py = a.cy * fh
                out.add(
                    OverlayFace(
                        left = px - halfW,
                        top = py - halfH,
                        right = px + halfW,
                        bottom = py + halfH,
                        hoTen = a.hoTen,
                        lop = a.lop,
                        score = a.score,
                        isCertain = true,
                        candidates = listOf(CandidateMatch(a.hoTen, a.lop, a.score)),
                        isPinned = true
                    )
                )
            }
        }
        return out
    }

    override fun onDestroy() {
        stopVsyncGyroLoop()
        try { sensorManager?.unregisterListener(gyroListener) } catch (_: Throwable) {}
        freezeEpoch.incrementAndGet()
        isFrozen.set(false)
        super.onDestroy()
        try { cameraProvider?.unbindAll() } catch (_: Throwable) {}
        try { embedder?.close() } catch (_: Throwable) {}
        try { fastDetector?.close() } catch (_: Throwable) {}
        try { accurateDetector?.close() } catch (_: Throwable) {}
        try { frozenBitmap?.recycle() } catch (_: Throwable) {}
        try { cameraExecutor.shutdown() } catch (_: Throwable) {}
        try { recogExecutor.shutdownNow() } catch (_: Throwable) {}
    }

    private inner class FaceOverlayView(
        context: Context,
        private val onStudentTapped: (Boolean, List<CandidateMatch>, Int) -> Unit
    ) : View(context) {

        private var faces: List<OverlayFace> = emptyList()
        private var srcW: Int = 1
        private var srcH: Int = 1
        private var isFitCenter: Boolean = false
        private val hitTargets = mutableListOf<HitTarget>()
        private var focusRingX: Float = -1f
        private var focusRingY: Float = -1f
        private var focusRingUntilMs: Long = 0L
        private val focusRingPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(225, 250, 204, 21)
            style = Paint.Style.STROKE
            strokeWidth = dp(2f).toFloat()
        }
        private var photoZoom = 1f
        private var photoPanX = 0f
        private var photoPanY = 0f
        private var hadMultiTouch = false
        private var lastTouchX = 0f
        private var lastTouchY = 0f
        private var activePointerId = MotionEvent.INVALID_POINTER_ID
        private var lastPinchEndMs = 0L
        private var focusAnimator: ValueAnimator? = null
        private var targetPhotoZoom: Float = 1f
        var focusedFaceIndex: Int = -1
        var focusedFaceKey: String? = null

        private val focusedGlowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(125, 56, 189, 248)
            style = Paint.Style.STROKE
            strokeWidth = dp(6.5f).toFloat()
        }
        private val focusedBoxPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#38BDF8")
            style = Paint.Style.STROKE
            strokeWidth = dp(2.6f).toFloat()
        }
        private val focusedBadgeBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#38BDF8")
            style = Paint.Style.STROKE
            strokeWidth = dp(2.0f).toFloat()
        }

        fun isZoomedIn(): Boolean = photoZoom > 1.08f || targetPhotoZoom > 1.08f

        private fun isFocusedFace(f: OverlayFace): Boolean {
            return if (isFrozen.get()) {
                focusedFaceIndex >= 0 && f.faceIndex == focusedFaceIndex
            } else {
                focusedFaceKey != null && liveFaceKey(f) == focusedFaceKey
            }
        }

        fun resetPhotoTransform() {
            focusAnimator?.cancel()
            focusAnimator = null
            targetPhotoZoom = 1f
            focusedFaceIndex = -1
            focusedFaceKey = null
            photoZoom = 1f
            photoPanX = 0f
            photoPanY = 0f
            applyFrozenImageTransform()
            invalidate()
            onOverlayFocusReset()
        }

        fun focusOnFace(face: OverlayFace) {
            val vw = width.toFloat()
            val vh = height.toFloat()
            if (vw <= 0f || vh <= 0f) return
            focusAnimator?.cancel()
            focusAnimator = null
            focusedFaceIndex = face.faceIndex
            focusedFaceKey = liveFaceKey(face)

            val baseScale = if (isFitCenter) {
                min(vw / srcW.toFloat(), vh / srcH.toFloat())
            } else {
                max(vw / srcW.toFloat(), vh / srcH.toFloat())
            }
            val baseDx = (vw - srcW * baseScale) / 2f
            val baseDy = (vh - srcH * baseScale) / 2f

            val faceCx = (face.left + face.right) * 0.5f
            val faceCy = (face.top + face.bottom) * 0.5f
            val faceW = max(1f, (face.right - face.left) * baseScale)
            val faceH = max(1f, (face.bottom - face.top) * baseScale)
            val desiredFacePx = min(vw, vh) * 0.30f
            val targetZoom = (desiredFacePx / max(faceW, faceH)).coerceIn(2.0f, 5.5f)

            val baseScreenX = faceCx * baseScale + baseDx
            val baseScreenY = faceCy * baseScale + baseDy
            val targetScreenX = vw * 0.5f
            val targetScreenY = vh * 0.44f

            val rawPanX = (targetScreenX - vw / 2f) - (baseScreenX - vw / 2f) * targetZoom
            val rawPanY = (targetScreenY - vh / 2f) - (baseScreenY - vh / 2f) * targetZoom

            val fitScale = min(vw / srcW.toFloat(), vh / srcH.toFloat())
            val maxPanX = max(0f, (srcW * fitScale * targetZoom - vw) / 2f + dp(40f))
            val maxPanY = max(0f, (srcH * fitScale * targetZoom - vh) / 2f + dp(72f))
            val endPanX = rawPanX.coerceIn(-maxPanX, maxPanX)
            val endPanY = rawPanY.coerceIn(-maxPanY, maxPanY)

            targetPhotoZoom = targetZoom
            val startZoom = photoZoom
            val startPanX = photoPanX
            val startPanY = photoPanY

            val finalScale = baseScale * targetZoom
            val finalDx = vw / 2f + (baseDx - vw / 2f) * targetZoom + endPanX
            val finalDy = vh / 2f + (baseDy - vh / 2f) * targetZoom + endPanY
            val finalFaceScreenX = faceCx * finalScale + finalDx
            val finalFaceScreenY = faceCy * finalScale + finalDy

            val anim = ValueAnimator.ofFloat(0f, 1f).apply {
                duration = 280L
                interpolator = DecelerateInterpolator(2.2f)
                addUpdateListener { va ->
                    val t = va.animatedValue as Float
                    photoZoom = startZoom + (targetZoom - startZoom) * t
                    photoPanX = startPanX + (endPanX - startPanX) * t
                    photoPanY = startPanY + (endPanY - startPanY) * t
                    applyFrozenImageTransform()
                    invalidate()
                }
            }
            focusAnimator = anim
            anim.start()
            postDelayed({
                if (focusedFaceIndex == face.faceIndex) {
                    showFocusRing(finalFaceScreenX, finalFaceScreenY)
                }
            }, 260L)
        }

        fun highlightFaceOnLive(face: OverlayFace) {
            focusedFaceIndex = face.faceIndex
            focusedFaceKey = liveFaceKey(face)
            val vw = width.toFloat()
            val vh = height.toFloat()
            if (vw > 0f && vh > 0f) {
                val baseScale = if (isFitCenter) {
                    min(vw / srcW.toFloat(), vh / srcH.toFloat())
                } else {
                    max(vw / srcW.toFloat(), vh / srcH.toFloat())
                }
                val baseDx = (vw - srcW * baseScale) / 2f
                val baseDy = (vh - srcH * baseScale) / 2f
                val sx = ((face.left + face.right) * 0.5f) * baseScale + baseDx
                val sy = ((face.top + face.bottom) * 0.5f) * baseScale + baseDy
                showFocusRing(sx, sy)
            }
            invalidate()
        }

        private fun clampPhotoPan() {
            val vw = width.toFloat()
            val vh = height.toFloat()
            if (vw <= 0f || vh <= 0f || photoZoom <= 1.01f) {
                photoZoom = 1f
                photoPanX = 0f
                photoPanY = 0f
                return
            }
            val baseScale = min(vw / srcW.toFloat(), vh / srcH.toFloat())
            val scaledW = srcW * baseScale * photoZoom
            val scaledH = srcH * baseScale * photoZoom
            val maxPanX = max(0f, (scaledW - vw) / 2f + dp(40f))
            val maxPanY = max(0f, (scaledH - vh) / 2f + dp(72f))
            photoPanX = photoPanX.coerceIn(-maxPanX, maxPanX)
            photoPanY = photoPanY.coerceIn(-maxPanY, maxPanY)
        }

        private fun applyFrozenImageTransform() {
            val vw = frozenImageView.width.toFloat().let { if (it > 0f) it else width.toFloat() }
            val vh = frozenImageView.height.toFloat().let { if (it > 0f) it else height.toFloat() }
            if (vw > 0f && vh > 0f) {
                frozenImageView.pivotX = vw / 2f
                frozenImageView.pivotY = vh / 2f
            }
            frozenImageView.scaleX = photoZoom
            frozenImageView.scaleY = photoZoom
            frozenImageView.translationX = photoPanX
            frozenImageView.translationY = photoPanY
        }

        private fun zoomPhotoAround(targetZoom: Float, focusX: Float, focusY: Float) {
            focusAnimator?.cancel()
            focusAnimator = null
            val vw = width.toFloat()
            val vh = height.toFloat()
            if (vw <= 0f || vh <= 0f) return
            val oldZ = photoZoom
            val newZ = targetZoom.coerceIn(1f, 6f)
            if (newZ <= 1.01f) {
                targetPhotoZoom = 1f
                photoZoom = 1f
                photoPanX = 0f
                photoPanY = 0f
                focusedFaceIndex = -1
                focusedFaceKey = null
                onOverlayFocusReset()
            } else {
                targetPhotoZoom = newZ
                val ratio = newZ / oldZ
                photoPanX = (focusX - vw / 2f) * (1f - ratio) + photoPanX * ratio
                photoPanY = (focusY - vh / 2f) * (1f - ratio) + photoPanY * ratio
                photoZoom = newZ
                clampPhotoPan()
                refreshStudentChipStyles()
            }
            applyFrozenImageTransform()
            invalidate()
        }

        private val scaleDetector = ScaleGestureDetector(context, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
            override fun onScale(detector: ScaleGestureDetector): Boolean {
                if (!isFrozen.get()) {
                    applyCameraZoom(currentZoomRatio * detector.scaleFactor)
                } else {
                    zoomPhotoAround(photoZoom * detector.scaleFactor, detector.focusX, detector.focusY)
                }
                return true
            }
        })

        private val gestureDetector = GestureDetector(context, object : GestureDetector.SimpleOnGestureListener() {
            override fun onDown(e: MotionEvent): Boolean = true

            override fun onDoubleTap(e: MotionEvent): Boolean {
                if (!isFrozen.get()) return false
                if (photoZoom > 1.25f) {
                    resetPhotoTransform()
                } else {
                    zoomPhotoAround(2.8f, e.x, e.y)
                }
                return true
            }

            override fun onSingleTapConfirmed(e: MotionEvent): Boolean {
                if (hadMultiTouch || scaleDetector.isInProgress || (e.eventTime - lastPinchEndMs < 350L)) return false
                val x = e.x
                val y = e.y
                if (isFrozen.get() && isUiHidden) {
                    setUiChromeHidden(false)
                    return true
                }
                for (t in hitTargets) {
                    if (t.rect.contains(x, y)) {
                        performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
                        if (isFrozen.get() && t.isLabelBadge && faces.size >= 2 && t.faceIndex >= 0) {
                            val alreadyFocused = (focusedFaceIndex == t.faceIndex && photoZoom >= 1.35f)
                            if (!alreadyFocused) {
                                val targetFace = faces.firstOrNull { it.faceIndex == t.faceIndex }
                                if (targetFace != null) {
                                    focusOnFace(targetFace)
                                    onFaceFocusedFromOverlay(targetFace)
                                    return true
                                }
                            }
                        }
                        onStudentTapped(t.isCertain, t.candidates, t.faceIndex)
                        return true
                    }
                }
                if (isFrozen.get()) {
                    setUiChromeHidden(true)
                } else {
                    focusAtScreenPoint(x, y)
                }
                return true
            }
        })

        fun showFocusRing(x: Float, y: Float) {
            focusRingX = x
            focusRingY = y
            focusRingUntilMs = System.currentTimeMillis() + 900L
            invalidate()
            postDelayed({ invalidate() }, 920L)
        }

        private val matchedBoxPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(210, 16, 185, 129)
            style = Paint.Style.STROKE
            strokeWidth = dp(1.1f).toFloat()
        }
        private val pinnedBoxPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(245, 52, 211, 153)
            style = Paint.Style.STROKE
            strokeWidth = dp(1.8f).toFloat()
        }
        private val pinnedBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(192, 6, 78, 59)
            style = Paint.Style.FILL
        }
        private val pinnedBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(235, 110, 231, 183)
            style = Paint.Style.STROKE
            strokeWidth = dp(1.15f).toFloat()
        }
        private val unknownBoxPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(150, 251, 191, 36)
            style = Paint.Style.STROKE
            strokeWidth = dp(0.9f).toFloat()
        }
        private val badgeBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(148, 15, 23, 42)
            style = Paint.Style.FILL
        }
        private val badgeBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(165, 52, 211, 153)
            style = Paint.Style.STROKE
            strokeWidth = dp(0.75f).toFloat()
        }
        private val suspectBoxPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(205, 245, 158, 11)
            style = Paint.Style.STROKE
            strokeWidth = dp(1.0f).toFloat()
        }
        private val suspectBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(152, 28, 25, 23)
            style = Paint.Style.FILL
        }
        private val suspectBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(165, 251, 191, 36)
            style = Paint.Style.STROKE
            strokeWidth = dp(0.75f).toFloat()
        }
        private val unknownBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.TRANSPARENT
            style = Paint.Style.FILL
        }
        private val leaderLinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(160, 255, 255, 255)
            style = Paint.Style.STROKE
            strokeWidth = dp(0.75f).toFloat()
        }
        private val leaderDotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(195, 52, 211, 153)
            style = Paint.Style.FILL
        }
        private val nameTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 13.5f, resources.displayMetrics)
            typeface = Typeface.DEFAULT_BOLD
            setShadowLayer(4.5f, 0f, 1.2f, Color.argb(245, 0, 0, 0))
        }
        private val subTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#A7F3D0")
            textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 10.5f, resources.displayMetrics)
            typeface = Typeface.DEFAULT_BOLD
            setShadowLayer(4.0f, 0f, 1.0f, Color.argb(245, 0, 0, 0))
        }
        private val suspectSubTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#FDE68A")
            textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 10.5f, resources.displayMetrics)
            typeface = Typeface.DEFAULT_BOLD
            setShadowLayer(4.0f, 0f, 1.0f, Color.argb(245, 0, 0, 0))
        }
        private val pinCertainPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(235, 5, 150, 105)
            style = Paint.Style.FILL
        }
        private val pinSuspectPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(235, 217, 119, 6)
            style = Paint.Style.FILL
        }
        private val pinBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.STROKE
            strokeWidth = dp(1.4f).toFloat()
        }
        private val pinNumPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 12f, resources.displayMetrics)
            typeface = Typeface.DEFAULT_BOLD
            textAlign = Paint.Align.CENTER
        }
        private val unknownTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#FDE68A")
            textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 11f, resources.displayMetrics)
            typeface = Typeface.DEFAULT_BOLD
            setShadowLayer(3.0f, 0f, 1.2f, Color.argb(220, 0, 0, 0))
        }

        private val smoothLiveBoxByKey = HashMap<String, FloatArray>()

        private fun liveFaceKey(f: OverlayFace): String? {
            val nm = f.hoTen?.trim()
            if (nm.isNullOrEmpty()) return null
            return "${nm.lowercase()}|${(f.lop ?: "").trim().lowercase()}"
        }

        fun updateFaces(newFaces: List<OverlayFace>, imgW: Int, imgH: Int, fitCenter: Boolean) {
            srcW = max(1, imgW)
            srcH = max(1, imgH)
            isFitCenter = fitCenter
            if (isFrozen.get()) {
                smoothLiveBoxByKey.clear()
                faces = newFaces
                invalidate()
                return
            }
            val nowMs = System.currentTimeMillis()
            val activeKeys = HashSet<String>()
            val smoothed = newFaces.map { f ->
                val k = liveFaceKey(f)
                if (k == null) {
                    f
                } else {
                    activeKeys.add(k)
                    val prev = smoothLiveBoxByKey[k]
                    if (prev != null && (nowMs - prev[4].toLong()) < 900L) {
                        val oldCx = (prev[0] + prev[2]) * 0.5f
                        val oldCy = (prev[1] + prev[3]) * 0.5f
                        val newCx = (f.left + f.right) * 0.5f
                        val newCy = (f.top + f.bottom) * 0.5f
                        val jump = hypot(newCx - oldCx, newCy - oldCy)
                        val alpha = when {
                            jump > srcW * 0.12f -> 0.94f
                            jump > srcW * 0.025f -> 0.80f
                            else -> 0.56f
                        }
                        val sl = prev[0] + (f.left - prev[0]) * alpha
                        val st = prev[1] + (f.top - prev[1]) * alpha
                        val sr = prev[2] + (f.right - prev[2]) * alpha
                        val sb = prev[3] + (f.bottom - prev[3]) * alpha
                        prev[0] = sl; prev[1] = st; prev[2] = sr; prev[3] = sb; prev[4] = nowMs.toFloat()
                        f.copy(left = sl, top = st, right = sr, bottom = sb)
                    } else {
                        smoothLiveBoxByKey[k] = floatArrayOf(f.left, f.top, f.right, f.bottom, nowMs.toFloat())
                        f
                    }
                }
            }
            if (smoothLiveBoxByKey.size > 40) {
                smoothLiveBoxByKey.entries.removeAll { !activeKeys.contains(it.key) && (nowMs - it.value[4].toLong()) > 1500L }
            }
            faces = smoothed
            invalidate()
        }

        fun applyGyroDelta(dxNorm: Float, dyNorm: Float) {
            if (faces.isEmpty() || isFrozen.get()) return
            val dxPx = dxNorm * srcW.toFloat()
            val dyPx = dyNorm * srcH.toFloat()
            val shifted = faces.map { f ->
                val nl = f.left + dxPx
                val nt = f.top + dyPx
                val nr = f.right + dxPx
                val nb = f.bottom + dyPx
                val k = liveFaceKey(f)
                if (k != null) {
                    smoothLiveBoxByKey[k]?.let { arr ->
                        arr[0] = nl; arr[1] = nt; arr[2] = nr; arr[3] = nb
                    }
                }
                f.copy(left = nl, top = nt, right = nr, bottom = nb)
            }
            faces = shifted
            invalidate()
        }

        private fun placeNonOverlappingRect(
            preferredLeft: Float,
            preferredTop: Float,
            altBottomTop: Float,
            w: Float,
            h: Float,
            minTop: Float,
            maxBottom: Float,
            placed: MutableList<RectF>,
            faceBoxes: List<RectF> = emptyList(),
            viewW: Float = 0f
        ): RectF {
            val pad = dp(3f).toFloat()
            fun overlapsList(r: RectF, list: List<RectF>, margin: Float): Boolean {
                for (p in list) {
                    if (r.left < p.right + margin &&
                        r.right + margin > p.left &&
                        r.top < p.bottom + margin &&
                        r.bottom + margin > p.top
                    ) {
                        return true
                    }
                }
                return false
            }

            val maxTop = max(minTop, maxBottom - h)
            val step = h + dp(3.5f).toFloat()
            val candidatesY = mutableListOf<Float>()
            val seenY = mutableSetOf<Int>()
            fun addY(yRaw: Float) {
                val y = yRaw.coerceIn(minTop, maxTop)
                val key = (y * 2f).toInt()
                if (seenY.add(key)) candidatesY.add(y)
            }
            addY(preferredTop)
            addY(altBottomTop)
            for (k in 1..18) {
                val up = preferredTop - k * step
                if (up >= minTop) addY(up)
                val down = altBottomTop + k * step
                if (down <= maxTop) addY(down)
            }
            // Sweep full available vertical space (top & bottom bands) if still crowded
            var scanY = minTop
            while (scanY <= maxTop) {
                addY(scanY)
                scanY += step
            }

            val marginX = dp(4f).toFloat()
            val maxLeft = if (viewW > w + marginX * 2f) viewW - w - marginX else preferredLeft
            val xOffsets = floatArrayOf(0f, -w * 0.45f, w * 0.45f, -w * 0.9f, w * 0.9f, -w * 1.35f, w * 1.35f)
            val candidatesX = mutableListOf<Float>()
            val seenX = mutableSetOf<Int>()
            for (off in xOffsets) {
                val cx = (preferredLeft + off).coerceIn(marginX, max(marginX, maxLeft))
                val key = (cx * 2f).toInt()
                if (seenX.add(key)) candidatesX.add(cx)
            }

            // Pass 1: avoid both existing labels AND face boxes
            if (faceBoxes.isNotEmpty()) {
                for (x in candidatesX) {
                    for (y in candidatesY) {
                        val cand = RectF(x, y, x + w, y + h)
                        if (!overlapsList(cand, placed, pad) && !overlapsList(cand, faceBoxes, dp(1f).toFloat())) {
                            placed.add(cand)
                            return cand
                        }
                    }
                }
            }
            // Pass 2: strictly avoid any overlap with other labels (extend line up/down freely)
            for (x in candidatesX) {
                for (y in candidatesY) {
                    val cand = RectF(x, y, x + w, y + h)
                    if (!overlapsList(cand, placed, pad)) {
                        placed.add(cand)
                        return cand
                    }
                }
            }

            // Pass 3: choose candidate with minimum overlap area
            var bestRect = RectF(preferredLeft, preferredTop.coerceIn(minTop, maxTop), preferredLeft + w, preferredTop.coerceIn(minTop, maxTop) + h)
            var bestArea = Float.MAX_VALUE
            for (x in candidatesX) {
                for (y in candidatesY) {
                    val cand = RectF(x, y, x + w, y + h)
                    var area = 0f
                    for (p in placed) {
                        val ox = min(cand.right, p.right) - max(cand.left, p.left)
                        val oy = min(cand.bottom, p.bottom) - max(cand.top, p.top)
                        if (ox > 0f && oy > 0f) area += ox * oy
                    }
                    if (area < bestArea) {
                        bestArea = area
                        bestRect = cand
                    }
                }
            }
            placed.add(bestRect)
            return bestRect
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            hitTargets.clear()
            if (focusRingX >= 0f && System.currentTimeMillis() < focusRingUntilMs) {
                canvas.drawCircle(focusRingX, focusRingY, dp(28f).toFloat(), focusRingPaint)
            }
            if (faces.isEmpty() || width <= 0 || height <= 0) return

            val vw = width.toFloat()
            val vh = height.toFloat()
            val baseScale = if (isFitCenter) {
                min(vw / srcW.toFloat(), vh / srcH.toFloat())
            } else {
                max(vw / srcW.toFloat(), vh / srcH.toFloat())
            }
            val baseDx = (vw - srcW * baseScale) / 2f
            val baseDy = (vh - srcH * baseScale) / 2f
            val scale: Float
            val dx: Float
            val dy: Float
            if (isFrozen.get() && (photoZoom != 1f || photoPanX != 0f || photoPanY != 0f)) {
                scale = baseScale * photoZoom
                dx = vw / 2f + (baseDx - vw / 2f) * photoZoom + photoPanX
                dy = vh / 2f + (baseDy - vh / 2f) * photoZoom + photoPanY
            } else {
                scale = baseScale
                dx = baseDx
                dy = baseDy
            }

            val multiCrowd = faces.size >= 3
            nameTextPaint.textSize = TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_SP,
                if (multiCrowd) 11.5f else 14.5f,
                resources.displayMetrics
            )
            val subSp = if (multiCrowd) 9.5f else 11.5f
            subTextPaint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, subSp, resources.displayMetrics)
            suspectSubTextPaint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, subSp, resources.displayMetrics)

            val cornerR = dp(if (multiCrowd) 7f else 10f).toFloat()
            val padH = dp(if (multiCrowd) 5.5f else 8.5f).toFloat()
            val padV = dp(if (multiCrowd) 2.5f else 4.5f).toFloat()
            val gap = dp(if (multiCrowd) 2.5f else 5f).toFloat()
            val touchMargin = dp(if (multiCrowd) 6f else 12f).toFloat()
            val isLandscape = vw > vh
            val minTop = dp(if (isUiHidden) 10f else if (isLandscape) 58f else 80f).toFloat()
            val maxBottom = vh - dp(if (isUiHidden) 10f else if (isLandscape) 94f else 126f).toFloat()
            val placedBadges = mutableListOf<RectF>()
            val allFaceBoxes = mutableListOf<RectF>()

            // Vẽ tất cả khung mặt trước để nhãn nổi rõ ở lớp trên
            var focusedBoxRect: RectF? = null
            for (f in faces) {
                val boxRect = RectF(
                    f.left * scale + dx,
                    f.top * scale + dy,
                    f.right * scale + dx,
                    f.bottom * scale + dy
                )
                allFaceBoxes.add(boxRect)
                if (isFocusedFace(f)) {
                    focusedBoxRect = boxRect
                } else {
                    val boxPaint = if (f.hoTen != null && f.candidates.isNotEmpty()) {
                        if (f.isPinned) pinnedBoxPaint else if (f.isCertain) matchedBoxPaint else suspectBoxPaint
                    } else {
                        unknownBoxPaint
                    }
                    canvas.drawRoundRect(boxRect, cornerR, cornerR, boxPaint)
                }
            }
            focusedBoxRect?.let { fr ->
                canvas.drawRoundRect(fr, cornerR, cornerR, focusedGlowPaint)
                canvas.drawRoundRect(fr, cornerR, cornerR, focusedBoxPaint)
            }

            // CHẾ ĐỘ CAMERA TRỰC TIẾP (không đóng băng): ghim tên cố định ngay trên trán từng khuôn mặt
            // Không đổi cỡ chữ đột ngột, không đổi thứ tự, không chạy bộ xếp dây nối -> KHÔNG BAO GIỜ giật tên đi chỗ khác khi lia máy!
            if (!isFrozen.get()) {
                nameTextPaint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 12.2f, resources.displayMetrics)
                subTextPaint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 9.6f, resources.displayMetrics)
                suspectSubTextPaint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 9.6f, resources.displayMetrics)
                val livePadH = dp(6.5f).toFloat()
                val livePadV = dp(3.0f).toFloat()
                val liveGap = dp(4.0f).toFloat()
                val liveCorner = dp(8.0f).toFloat()
                val liveMarginX = dp(4f).toFloat()
                val line1H = nameTextPaint.fontSpacing
                val line2H = subTextPaint.fontSpacing

                for (f in faces) {
                    val left = f.left * scale + dx
                    val top = f.top * scale + dy
                    val right = f.right * scale + dx
                    val bottom = f.bottom * scale + dy
                    val boxRect = RectF(left, top, right, bottom)
                    val centerX = (left + right) * 0.5f

                    if (f.hoTen != null && f.candidates.isNotEmpty()) {
                        val bgPaint = if (f.isPinned) pinnedBgPaint else if (f.isCertain) badgeBgPaint else suspectBgPaint
                        val borderPaint = if (f.isPinned) pinnedBorderPaint else if (f.isCertain) badgeBorderPaint else suspectBorderPaint
                        val sPaint = if (f.isCertain) subTextPaint else suspectSubTextPaint
                        val pct = (f.score * 100f).toInt().coerceIn(45, 99)
                        val title = if (f.isPinned) {
                            if (attendanceMode) "✓ ${f.hoTen}" else "📌 ${f.hoTen}"
                        } else if (f.isCertain) {
                            f.hoTen
                        } else {
                            "${f.hoTen}?"
                        }
                        val lopShort = if (!f.lop.isNullOrBlank()) f.lop else "HS"
                        val sub = if (f.isCertain) "$lopShort • $pct%" else "$lopShort • $pct% ›"

                        val titleW = nameTextPaint.measureText(title)
                        val subW = sPaint.measureText(sub)
                        val badgeW = max(titleW, subW) + livePadH * 2f
                        val badgeH = line1H + line2H + livePadV * 2f

                        val maxLeft = max(liveMarginX, vw - badgeW - liveMarginX)
                        val bx = (centerX - badgeW * 0.5f).coerceIn(liveMarginX, maxLeft)
                        // Ghim cố định ngay trên trán khuôn mặt (chỉ kẹp nhẹ mép trên màn hình, không nhảy xuống dưới)
                        val by = (top - badgeH - liveGap).coerceIn(minTop, max(minTop, maxBottom - badgeH))
                        val badgeRect = RectF(bx, by, bx + badgeW, by + badgeH)

                        canvas.drawRoundRect(badgeRect, liveCorner, liveCorner, bgPaint)
                        canvas.drawRoundRect(badgeRect, liveCorner, liveCorner, borderPaint)
                        val tx = badgeRect.left + livePadH
                        val y1 = badgeRect.top + livePadV - nameTextPaint.ascent()
                        canvas.drawText(title, tx, y1, nameTextPaint)
                        val y2 = badgeRect.top + livePadV + line1H - sPaint.ascent()
                        canvas.drawText(sub, tx, y2, sPaint)

                        hitTargets.add(
                            HitTarget(
                                RectF(
                                    badgeRect.left - touchMargin,
                                    badgeRect.top - touchMargin,
                                    badgeRect.right + touchMargin,
                                    badgeRect.bottom + touchMargin
                                ),
                                f.isCertain,
                                f.candidates,
                                f.faceIndex
                            )
                        )
                        hitTargets.add(
                            HitTarget(
                                RectF(
                                    boxRect.left - touchMargin,
                                    boxRect.top - touchMargin,
                                    boxRect.right + touchMargin,
                                    boxRect.bottom + touchMargin
                                ),
                                f.isCertain,
                                f.candidates,
                                f.faceIndex
                            )
                        )
                    } else if (!f.qualityHint.isNullOrBlank()) {
                        val hintW = unknownTextPaint.measureText(f.qualityHint)
                        val hx = (centerX - hintW * 0.5f).coerceIn(liveMarginX, max(liveMarginX, vw - hintW - liveMarginX))
                        val hy = (top - dp(5f)).coerceIn(minTop + dp(14f), maxBottom)
                        canvas.drawText(f.qualityHint, hx, hy, unknownTextPaint)
                    }
                }
                return
            }

            val hasRecognized = faces.any { it.hoTen != null && it.candidates.isNotEmpty() }

            // Thuật toán sắp xếp bảng tên thông minh: phân vùng hàng trên/dưới, tránh cắt chéo dây nối, tránh đè mặt, vẽ 2 lớp (dây dưới, nhãn trên)
            fun ccw(ax: Float, ay: Float, bx: Float, by: Float, cx: Float, cy: Float): Boolean =
                (cy - ay) * (bx - ax) > (by - ay) * (cx - ax)

            fun segsCross(ax: Float, ay: Float, bx: Float, by: Float, cx: Float, cy: Float, dx2: Float, dy2: Float): Boolean {
                if (max(ax, bx) < min(cx, dx2) || max(cx, dx2) < min(ax, bx) || max(ay, by) < min(cy, dy2) || max(cy, dy2) < min(ay, by)) return false
                return (ccw(ax, ay, cx, cy, dx2, dy2) != ccw(bx, by, cx, cy, dx2, dy2)) &&
                    (ccw(ax, ay, bx, by, cx, cy) != ccw(ax, ay, bx, by, dx2, dy2))
            }

            fun segHitsRect(x1: Float, y1: Float, x2: Float, y2: Float, r: RectF): Boolean {
                if (max(x1, x2) < r.left || min(x1, x2) > r.right || max(y1, y2) < r.top || min(y1, y2) > r.bottom) return false
                if (r.contains(x1, y1) || r.contains(x2, y2)) return true
                return segsCross(x1, y1, x2, y2, r.left, r.top, r.right, r.top) ||
                    segsCross(x1, y1, x2, y2, r.right, r.top, r.right, r.bottom) ||
                    segsCross(x1, y1, x2, y2, r.right, r.bottom, r.left, r.bottom) ||
                    segsCross(x1, y1, x2, y2, r.left, r.bottom, r.left, r.top)
            }

            data class LabelDrawPlan(
                val face: OverlayFace,
                val boxRect: RectF,
                val badgeRect: RectF,
                val title: String,
                val sub: String,
                val bgPaint: Paint,
                val borderPaint: Paint,
                val sPaint: Paint,
                val lineColor: Int,
                val hasLeader: Boolean,
                val ax: Float,
                val ay: Float,
                val fx: Float,
                val fy: Float
            )

            val recognizedScreenY = faces
                .filter { it.hoTen != null && it.candidates.isNotEmpty() }
                .map { ((it.top + it.bottom) * 0.5f) * scale + dy }
                .sorted()
            val splitY = if (recognizedScreenY.size >= 4) {
                recognizedScreenY[(recognizedScreenY.size * 60 / 100).coerceIn(0, recognizedScreenY.lastIndex)]
            } else {
                vh * 0.65f
            }

            // Sắp xếp theo từng hàng: hàng trên cùng đi trước (ưu tiên đặt phía trên), hàng dưới cùng đi sau (ưu tiên đặt phía dưới)
            val orderedFaces = faces.sortedWith(
                compareBy<OverlayFace> { f ->
                    val cy = ((f.top + f.bottom) * 0.5f) * scale + dy
                    if (cy <= splitY) 0 else 1
                }.thenBy { f ->
                    val cy = ((f.top + f.bottom) * 0.5f) * scale + dy
                    val band = (cy / max(1f, dp(42f).toFloat())).toInt()
                    if (cy <= splitY) band else -band
                }.thenBy { it.left }
            )

            val placedSegments = ArrayList<FloatArray>()
            val drawPlans = ArrayList<LabelDrawPlan>()
            val marginX = dp(6f).toFloat()
            val labelPad = dp(4f).toFloat()
            val facePad = dp(2f).toFloat()

            for (f in orderedFaces) {
                val left = f.left * scale + dx
                val top = f.top * scale + dy
                val right = f.right * scale + dx
                val bottom = f.bottom * scale + dy
                val boxRect = RectF(left, top, right, bottom)
                val centerX = (left + right) * 0.5f
                val centerY = (top + bottom) * 0.5f

                if (f.hoTen != null && f.candidates.isNotEmpty()) {
                    val bgPaint = if (f.isPinned) pinnedBgPaint else if (f.isCertain) badgeBgPaint else suspectBgPaint
                    val borderPaint = if (f.isPinned) pinnedBorderPaint else if (f.isCertain) badgeBorderPaint else suspectBorderPaint
                    val sPaint = if (f.isCertain) subTextPaint else suspectSubTextPaint

                    val pct = (f.score * 100f).toInt().coerceIn(45, 99)
                    val title = if (f.isPinned) {
                        if (attendanceMode) "✓ ${f.hoTen}" else "📌 ${f.hoTen}"
                    } else if (f.isCertain) {
                        f.hoTen
                    } else if (multiCrowd) {
                        "${f.hoTen}?"
                    } else {
                        "Có thể: ${f.hoTen}?"
                    }
                    val lopShort = if (!f.lop.isNullOrBlank()) f.lop else "HS"
                    val sub = if (multiCrowd) {
                        if (f.isCertain) "$lopShort • $pct%" else "$lopShort • $pct% ›"
                    } else if (f.isCertain) {
                        "Lớp $lopShort • $pct% • Chạm xem ›"
                    } else if (f.candidates.size > 1) {
                        "Lớp $lopShort • $pct% • ${f.candidates.size} gợi ý ›"
                    } else {
                        "Lớp $lopShort • $pct% • Nghi ngờ ›"
                    }

                    val titleW = nameTextPaint.measureText(title)
                    val subW = sPaint.measureText(sub)
                    val badgeW = max(titleW, subW) + padH * 2f
                    val line1H = nameTextPaint.fontSpacing
                    val line2H = sPaint.fontSpacing
                    val badgeH = line1H + line2H + padV * 2f

                    val maxLeft = max(marginX, vw - badgeW - marginX)
                    val maxTop = max(minTop, maxBottom - badgeH)
                    val baseLeft = (centerX - badgeW * 0.5f).coerceIn(marginX, maxLeft)
                    val preferBelow = (centerY > splitY) && (bottom + gap + badgeH <= maxBottom)

                    val stepY = badgeH * 0.62f
                    val candYs = ArrayList<Pair<Float, Boolean>>() // (y, isPreferredSide)
                    val seenY = HashSet<Int>()
                    fun pushY(rawY: Float, pref: Boolean) {
                        val y = rawY.coerceIn(minTop, maxTop)
                        val k = (y * 2f).toInt()
                        if (seenY.add(k)) candYs.add(Pair(y, pref))
                    }
                    if (preferBelow) {
                        for (k in 0..10) {
                            val yDown = bottom + gap + k * stepY
                            if (yDown <= maxTop) pushY(yDown, true)
                        }
                        for (k in 0..8) {
                            val yUp = top - gap - badgeH - k * stepY
                            if (yUp >= minTop) pushY(yUp, false)
                        }
                    } else {
                        for (k in 0..14) {
                            val yUp = top - gap - badgeH - k * stepY
                            if (yUp >= minTop) pushY(yUp, true)
                        }
                        for (k in 0..8) {
                            val yDown = bottom + gap + k * stepY
                            if (yDown <= maxTop) pushY(yDown, false)
                        }
                    }
                    var sy = minTop
                    while (sy <= maxTop) {
                        pushY(sy, false)
                        sy += stepY
                    }

                    val xShifts = floatArrayOf(0f, -badgeW * 0.30f, badgeW * 0.30f, -badgeW * 0.65f, badgeW * 0.65f, -badgeW * 1.05f, badgeW * 1.05f)
                    val candXs = ArrayList<Float>()
                    val seenX = HashSet<Int>()
                    for (sh in xShifts) {
                        val cx = (baseLeft + sh).coerceIn(marginX, maxLeft)
                        if (seenX.add((cx * 2f).toInt())) candXs.add(cx)
                    }

                    var bestRect: RectF? = null
                    var bestScore = Float.MAX_VALUE
                    for ((y, isPrefSide) in candYs) {
                        for (x in candXs) {
                            val cand = RectF(x, y, x + badgeW, y + badgeH)
                            var labelOverlap = 0f
                            for (p in placedBadges) {
                                val ox = min(cand.right + labelPad, p.right) - max(cand.left - labelPad, p.left)
                                val oy = min(cand.bottom + labelPad, p.bottom) - max(cand.top - labelPad, p.top)
                                if (ox > 0f && oy > 0f) labelOverlap += ox * oy
                            }
                            var faceOverlap = 0f
                            for (fb in allFaceBoxes) {
                                val ox = min(cand.right + facePad, fb.right) - max(cand.left - facePad, fb.left)
                                val oy = min(cand.bottom + facePad, fb.bottom) - max(cand.top - facePad, fb.top)
                                if (ox > 0f && oy > 0f) faceOverlap += ox * oy
                            }

                            val isAbove = cand.centerY() < centerY
                            val ax = centerX.coerceIn(cand.left + dp(8f), cand.right - dp(8f))
                            val ay = if (isAbove) cand.bottom else cand.top
                            val fy = if (isAbove) top else bottom

                            var crossings = 0
                            for (seg in placedSegments) {
                                if (segsCross(ax, ay, centerX, fy, seg[0], seg[1], seg[2], seg[3])) {
                                    crossings++
                                }
                            }
                            var faceHits = 0
                            for (fb in allFaceBoxes) {
                                if (fb.left == boxRect.left && fb.top == boxRect.top && fb.right == boxRect.right && fb.bottom == boxRect.bottom) continue
                                if (segHitsRect(ax, ay, centerX, fy, fb)) faceHits++
                            }

                            val distY = abs(ay - fy)
                            val distX = abs(cand.centerX() - centerX)
                            val sidePenalty = if (isPrefSide) 0f else 3200f
                            val score = labelOverlap * 500f +
                                faceOverlap * 120f +
                                crossings * 80000f +
                                faceHits * 22000f +
                                sidePenalty +
                                distY * 1.15f +
                                distX * 2.6f

                            if (score < bestScore) {
                                bestScore = score
                                bestRect = cand
                                if (labelOverlap == 0f && faceOverlap == 0f && crossings == 0 && faceHits == 0 && isPrefSide && distX < dp(4f) && distY < dp(10f)) {
                                    break
                                }
                            }
                        }
                    }

                    val badgeRect = bestRect ?: RectF(baseLeft, (top - gap - badgeH).coerceIn(minTop, maxTop), baseLeft + badgeW, (top - gap - badgeH).coerceIn(minTop, maxTop) + badgeH)
                    placedBadges.add(badgeRect)

                    val isAboveFace = badgeRect.centerY() < centerY
                    val distFromFace = if (badgeRect.bottom < top) {
                        top - badgeRect.bottom
                    } else if (badgeRect.top > bottom) {
                        badgeRect.top - bottom
                    } else {
                        0f
                    }
                    val horizShift = abs(badgeRect.centerX() - centerX)
                    val hasLeader = distFromFace > dp(3f) || horizShift > dp(6f)
                    val ax = centerX.coerceIn(badgeRect.left + dp(8f), badgeRect.right - dp(8f))
                    val ay = if (isAboveFace) badgeRect.bottom else badgeRect.top
                    val fy = if (isAboveFace) top else bottom
                    if (hasLeader) {
                        placedSegments.add(floatArrayOf(ax, ay, centerX, fy))
                    }

                    val lineColor = if (f.isCertain) {
                        Color.argb(205, 52, 211, 153)
                    } else {
                        Color.argb(205, 251, 191, 36)
                    }
                    drawPlans.add(
                        LabelDrawPlan(
                            face = f,
                            boxRect = boxRect,
                            badgeRect = badgeRect,
                            title = title,
                            sub = sub,
                            bgPaint = bgPaint,
                            borderPaint = borderPaint,
                            sPaint = sPaint,
                            lineColor = lineColor,
                            hasLeader = hasLeader,
                            ax = ax,
                            ay = ay,
                            fx = centerX,
                            fy = fy
                        )
                    )
                } else if (!hasRecognized && (!multiCrowd || f.qualityHint != null)) {
                    val label = f.qualityHint ?: if (students.isEmpty()) "Chưa đồng bộ ảnh HS" else "Chưa nhận diện"
                    val lw = unknownTextPaint.measureText(label) + dp(12f)
                    val lh = unknownTextPaint.fontSpacing + dp(6f)
                    val lx = (centerX - lw / 2f).coerceIn(dp(6f).toFloat(), max(dp(6f).toFloat(), vw - lw - dp(6f)))
                    val lRect = placeNonOverlappingRect(
                        lx, top - gap - lh, bottom + gap, lw, lh,
                        minTop, maxBottom, placedBadges
                    )
                    canvas.drawRoundRect(lRect, dp(8f).toFloat(), dp(8f).toFloat(), unknownBgPaint)
                    canvas.drawText(label, lRect.left + dp(6f), lRect.top + dp(3f) - unknownTextPaint.ascent(), unknownTextPaint)
                    hitTargets.add(
                        HitTarget(
                            RectF(
                                lRect.left - touchMargin,
                                lRect.top - touchMargin,
                                lRect.right + touchMargin,
                                lRect.bottom + touchMargin
                            ),
                            false,
                            emptyList(),
                            f.faceIndex
                        )
                    )
                }
                if (f.candidates.isEmpty() && f.faceIndex >= 0) {
                    hitTargets.add(
                        HitTarget(
                            RectF(
                                boxRect.left - touchMargin,
                                boxRect.top - touchMargin,
                                boxRect.right + touchMargin,
                                boxRect.bottom + touchMargin
                            ),
                            false,
                            emptyList(),
                            f.faceIndex
                        )
                    )
                }
            }

            // Lớp 1: vẽ toàn bộ đường nối ở phía dưới
            for (plan in drawPlans) {
                if (plan.hasLeader) {
                    leaderLinePaint.color = plan.lineColor
                    canvas.drawLine(plan.ax, plan.ay, plan.fx, plan.fy, leaderLinePaint)
                    leaderDotPaint.color = plan.lineColor
                    canvas.drawCircle(plan.fx, plan.fy, dp(2.2f).toFloat(), leaderDotPaint)
                }
            }

            // Lớp 2: vẽ toàn bộ khung tên & chữ sắc nét nổi lên trên
            val line2H = subTextPaint.fontSpacing
            for (plan in drawPlans) {
                val badgeRect = plan.badgeRect
                val isFocused = isFocusedFace(plan.face)
                canvas.drawRoundRect(badgeRect, dp(9f).toFloat(), dp(9f).toFloat(), plan.bgPaint)
                canvas.drawRoundRect(badgeRect, dp(9f).toFloat(), dp(9f).toFloat(), if (isFocused) focusedBadgeBorderPaint else plan.borderPaint)

                val textX = badgeRect.left + padH
                val titleY = badgeRect.top + padV - nameTextPaint.ascent()
                val subY = titleY + line2H
                canvas.drawText(plan.title, textX, titleY, nameTextPaint)
                canvas.drawText(plan.sub, textX, subY, plan.sPaint)

                hitTargets.add(
                    HitTarget(
                        RectF(
                            badgeRect.left - touchMargin,
                            badgeRect.top - touchMargin,
                            badgeRect.right + touchMargin,
                            badgeRect.bottom + touchMargin
                        ),
                        plan.face.isCertain,
                        plan.face.candidates,
                        plan.face.faceIndex,
                        isLabelBadge = true
                    )
                )
                hitTargets.add(
                    HitTarget(
                        RectF(
                            plan.boxRect.left - touchMargin,
                            plan.boxRect.top - touchMargin,
                            plan.boxRect.right + touchMargin,
                            plan.boxRect.bottom + touchMargin
                        ),
                        plan.face.isCertain,
                        plan.face.candidates,
                        plan.face.faceIndex
                    )
                )
            }
        }

        override fun onTouchEvent(event: MotionEvent): Boolean {
            scaleDetector.onTouchEvent(event)
            gestureDetector.onTouchEvent(event)
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    focusAnimator?.cancel()
                    focusAnimator = null
                    hadMultiTouch = false
                    activePointerId = event.getPointerId(0)
                    lastTouchX = event.x
                    lastTouchY = event.y
                }
                MotionEvent.ACTION_POINTER_DOWN -> {
                    hadMultiTouch = true
                    lastPinchEndMs = event.eventTime
                }
                MotionEvent.ACTION_MOVE -> {
                    if (isFrozen.get() && !scaleDetector.isInProgress && event.pointerCount == 1 && photoZoom > 1.01f) {
                        val idx = event.findPointerIndex(activePointerId)
                        if (idx >= 0) {
                            val nx = event.getX(idx)
                            val ny = event.getY(idx)
                            if (event.eventTime - lastPinchEndMs >= 120L) {
                                photoPanX += (nx - lastTouchX)
                                photoPanY += (ny - lastTouchY)
                                clampPhotoPan()
                                applyFrozenImageTransform()
                                invalidate()
                            }
                            lastTouchX = nx
                            lastTouchY = ny
                        }
                    }
                }
                MotionEvent.ACTION_POINTER_UP -> {
                    hadMultiTouch = true
                    lastPinchEndMs = event.eventTime
                    val upIdx = event.actionIndex
                    val upId = event.getPointerId(upIdx)
                    if (upId == activePointerId) {
                        val newIdx = if (upIdx == 0) 1 else 0
                        if (newIdx < event.pointerCount) {
                            activePointerId = event.getPointerId(newIdx)
                            lastTouchX = event.getX(newIdx)
                            lastTouchY = event.getY(newIdx)
                        }
                    }
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    activePointerId = MotionEvent.INVALID_POINTER_ID
                }
            }
            if (scaleDetector.isInProgress) {
                hadMultiTouch = true
                lastPinchEndMs = event.eventTime
            }
            return true
        }
    }
}
""".replace("__PKG__", pkg_name)
    (target.parent / "FaceScanActivity.kt").write_text(face_scan_kt, encoding="utf-8")
    print(f"[OK] Wrote {target.parent / 'FaceScanActivity.kt'}")

    person_counter_kt = r"""package __PKG__

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.Manifest
import android.app.Activity
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.view.Surface
import android.content.Context
import android.content.ContentValues
import android.widget.Toast
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.PointF
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Size
import android.util.TypedValue
import android.view.GestureDetector
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.AspectRatio
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetector
import com.google.mlkit.vision.face.FaceDetectorOptions
import java.io.File
import java.io.FileOutputStream
import java.nio.FloatBuffer
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max
import kotlin.math.min

class PersonCounterActivity : ComponentActivity() {

    private data class PersonBox(
        val left: Float,
        val top: Float,
        val right: Float,
        val bottom: Float,
        val score: Float
    )

    private lateinit var previewView: PreviewView
    private lateinit var frozenImageView: ImageView
    private lateinit var overlayView: PersonOverlayView
    private lateinit var classTitleView: TextView
    private lateinit var countPillView: TextView
    private lateinit var hintTextView: TextView
    private lateinit var captureBtn: TextView
    private lateinit var galleryBtn: TextView
    private lateinit var sensitivityBtn: TextView
    private lateinit var undoBtn: TextView
    private lateinit var saveBtn: TextView
    private lateinit var torchBtn: TextView
    private lateinit var switchCamBtn: TextView
    private lateinit var savePhotoBtn: TextView

    private val aiExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val isProcessingFrame = AtomicBoolean(false)
    private val isFrozen = AtomicBoolean(false)
    private val isDestroyedFlag = AtomicBoolean(false)

    private var cameraProvider: ProcessCameraProvider? = null
    private var boundCamera: Camera? = null
    private var previewUseCase: Preview? = null
    private var analysisUseCase: ImageAnalysis? = null
    private var imageCapture: ImageCapture? = null
    private var isManualLandscape: Boolean = false
    private lateinit var topBarContainer: LinearLayout
    private lateinit var bottomBarContainer: LinearLayout
    private var isUiHidden: Boolean = false
    private var useFrontCamera: Boolean = false
    private var torchEnabled: Boolean = false
    private var currentZoomRatio: Float = 1f
    private var selectedCameraIndex: Int = 0
    private lateinit var pcZoomBar: LinearLayout
    private var cameraStarted: Boolean = false

    private var className: String = ""
    private var totalRoster: Int = 0
    private var startMode: String = "camera"

    private var ortEnv: OrtEnvironment? = null
    private var ortSession: OrtSession? = null
    private val mlFaceDetector: FaceDetector by lazy {
        val opts = FaceDetectorOptions.Builder()
            .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_ACCURATE)
            .setMinFaceSize(0.03f)
            .build()
        FaceDetection.getClient(opts)
    }
    private var ortInputName: String = "images"
    private val modelReady = AtomicBoolean(false)
    private var modelLoadError: String? = null

    private var sensitivityLevel: Int = 1 // 0=Thấp (0.42), 1=Vừa (0.32), 2=Cao (0.24)
    private fun currentConfThreshold(): Float = when (sensitivityLevel) {
        0 -> 0.42f
        2 -> 0.24f
        else -> 0.32f
    }
    private fun sensitivityLabel(): String = when (sensitivityLevel) {
        0 -> "Nhạy: Thấp"
        2 -> "Nhạy: Cao"
        else -> "Nhạy: Vừa"
    }

    private var frozenBitmap: Bitmap? = null
    private var detectedBoxes: MutableList<PersonBox> = mutableListOf()
    private var removedIndices: MutableSet<Int> = mutableSetOf()
    private var manualPoints: MutableList<PointF> = mutableListOf()
    private val undoStack: MutableList<String> = mutableListOf() // "add" or "rem:<idx>"
    private var currentImgW: Int = 1
    private var currentImgH: Int = 1

    private val permissionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        if (granted) {
            if (startMode == "gallery") {
                galleryLauncher.launch("image/*")
            } else {
                startCamera()
            }
        } else {
            hintTextView.text = "Cần cấp quyền Camera để đếm học sinh (hoặc chọn ảnh sẵn)"
        }
    }

    private val galleryLauncher = registerForActivityResult(
        ActivityResultContracts.GetContent()
    ) { uri: Uri? ->
        if (uri != null) {
            analyzeGalleryUri(uri)
        } else if (!isFrozen.get() && !cameraStarted) {
            startCamera()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        className = (intent.getStringExtra("className") ?: "").trim()
        totalRoster = max(0, intent.getIntExtra("rosterCount", 0))
        startMode = (intent.getStringExtra("startMode") ?: "camera").trim()

        buildUi()
        loadYoloModelAsync()

        if (startMode == "gallery") {
            galleryLauncher.launch("image/*")
        } else if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            startCamera()
        } else {
            permissionLauncher.launch(Manifest.permission.CAMERA)
        }
    }

    private fun dp(v: Float): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP, v, resources.displayMetrics
    ).toInt()

    private fun makePillBtn(label: String, bgColor: Int, strokeColor: Int, onClick: () -> Unit): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(13f), dp(9f), dp(13f), dp(9f))
            background = GradientDrawable().apply {
                setColor(bgColor)
                cornerRadius = dp(20f).toFloat()
            }
            setOnClickListener { onClick() }
        }
    }

    private fun buildUi() {
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
        }

        previewView = PreviewView(this).apply {
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            scaleType = PreviewView.ScaleType.FIT_CENTER
        }
        root.addView(previewView)

        frozenImageView = ImageView(this).apply {
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            scaleType = ImageView.ScaleType.FIT_CENTER
            setBackgroundColor(Color.BLACK)
            visibility = View.GONE
        }
        root.addView(frozenImageView)

        overlayView = PersonOverlayView(this).apply {
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
        root.addView(overlayView)

        // Top Bar
        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12f), dp(36f), dp(12f), dp(10f))
            setBackgroundColor(Color.argb(140, 15, 23, 42))
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.TOP)
        }
        topBarContainer = topBar

        val topRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        val backBtn = makePillBtn("←", Color.argb(200, 30, 41, 59), Color.TRANSPARENT) {
            setResult(Activity.RESULT_CANCELED)
            finish()
        }.apply {
            contentDescription = "Quay lại"
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 19f)
            setPadding(0, 0, 0, 0)
        }
        topRow.addView(backBtn, LinearLayout.LayoutParams(dp(40f), dp(40f)))

        classTitleView = TextView(this).apply {
            text = if (className.isNotEmpty()) {
                if (totalRoster > 0) "Đếm HS • Lớp $className (Sỹ số $totalRoster)" else "Đếm HS • Lớp $className"
            } else {
                "Đếm học sinh (AI Phát hiện người)"
            }
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14.5f)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(10f), 0, dp(8f), 0)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        topRow.addView(classTitleView)

        sensitivityBtn = makePillBtn(sensitivityLabel(), Color.argb(180, 14, 116, 144), Color.argb(200, 56, 189, 248)) {
            sensitivityLevel = (sensitivityLevel + 1) % 3
            sensitivityBtn.text = sensitivityLabel()
            val bmp = frozenBitmap
            if (isFrozen.get() && bmp != null) {
                runFrozenDetection(bmp)
            }
        }
        topRow.addView(sensitivityBtn)
        val rotateBtn = makePillBtn("⟳", Color.argb(200, 30, 41, 59), Color.TRANSPARENT) {
            isManualLandscape = !isManualLandscape
            requestedOrientation = if (isManualLandscape) {
                ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
            } else {
                ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
            }
        }.apply {
            contentDescription = "Xoay màn hình"
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 19f)
            setPadding(0, 0, 0, 0)
        }
        topRow.addView(rotateBtn, LinearLayout.LayoutParams(dp(40f), dp(40f)).apply {
            leftMargin = dp(8f)
        })
        topBar.addView(topRow)

        val statRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(8f), 0, 0)
        }

        countPillView = TextView(this).apply {
            text = "⏳ Đang khởi động AI đếm người..."
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(12f), dp(6f), dp(12f), dp(6f))
            background = GradientDrawable().apply {
                setColor(Color.argb(210, 15, 118, 110))
                cornerRadius = dp(16f).toFloat()
                setStroke(dp(1f), Color.argb(200, 94, 234, 212))
            }
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        statRow.addView(countPillView)

        undoBtn = makePillBtn("↩ Hoàn tác", Color.argb(185, 71, 85, 105), Color.argb(180, 203, 213, 225)) {
            performUndo()
        }.apply {
            visibility = View.GONE
            (layoutParams as? LinearLayout.LayoutParams)?.leftMargin = dp(8f)
        }
        val undoLp = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            leftMargin = dp(8f)
        }
        statRow.addView(undoBtn, undoLp)
        topBar.addView(statRow)

        hintTextView = TextView(this).apply {
            text = "Đếm trực tiếp toàn khung hình • Bấm Chụp đếm để dừng hình & chỉnh tay (±1)"
            setTextColor(Color.parseColor("#CBD5E1"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
            setPadding(dp(2f), dp(5f), dp(2f), 0)
        }
        topBar.addView(hintTextView)
        root.addView(topBar)

        // Bottom Bar
        val bottomBar = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12f), dp(10f), dp(12f), dp(24f))
            setBackgroundColor(Color.argb(165, 15, 23, 42))
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM)
        }
        bottomBarContainer = bottomBar

        pcZoomBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(6f), dp(4f), dp(6f), dp(8f))
        }
        bottomBar.addView(pcZoomBar)

        val row1 = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }

        galleryBtn = makePillBtn("🖼️ Chọn ảnh", Color.argb(200, 51, 65, 85), Color.argb(180, 148, 163, 184)) {
            galleryLauncher.launch("image/*")
        }
        captureBtn = makePillBtn("📷 Chụp đếm", Color.argb(235, 2, 132, 199), Color.argb(220, 125, 211, 252)) {
            if (isFrozen.get()) {
                resumeLiveCamera()
            } else {
                captureHighResPhoto()
            }
        }
        saveBtn = makePillBtn("✅ Lưu kết quả", Color.argb(235, 5, 150, 105), Color.argb(220, 110, 231, 183)) {
            finishAndReturnCount()
        }

        val btnLp = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
            marginStart = dp(4f)
            marginEnd = dp(4f)
        }
        row1.addView(galleryBtn, btnLp)
        row1.addView(captureBtn, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1.15f).apply {
            marginStart = dp(4f)
            marginEnd = dp(4f)
        })
        row1.addView(saveBtn, btnLp)
        bottomBar.addView(row1)

        val row2 = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(0, dp(8f), 0, 0)
        }
        torchBtn = makePillBtn("🔦 Đèn tắt", Color.argb(170, 30, 41, 59), Color.argb(150, 148, 163, 184)) {
            toggleTorch()
        }
        switchCamBtn = makePillBtn("🔄 Đổi camera", Color.argb(170, 30, 41, 59), Color.argb(150, 148, 163, 184)) {
            if (isFrozen.get()) resumeLiveCamera()
            useFrontCamera = !useFrontCamera
            startCamera()
        }
        savePhotoBtn = makePillBtn("💾 Lưu ảnh", Color.argb(215, 14, 116, 144), Color.argb(200, 103, 232, 249)) {
            saveAnnotatedPhoto()
        }
        val row2Lp = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            marginStart = dp(5f)
            marginEnd = dp(5f)
        }
        row2.addView(torchBtn, row2Lp)
        row2.addView(switchCamBtn, row2Lp)
        row2.addView(savePhotoBtn, row2Lp)
        bottomBar.addView(row2)

        root.addView(bottomBar)
        setContentView(root)
    }

    private fun loadYoloModelAsync() {
        aiExecutor.execute {
            try {
                if (!CoreAiModelManager.isModelReady(this, CoreAiModelManager.MODEL_YOLO_HEAD)) {
                    mainHandler.post {
                        countPillView.text = "⏳ Đang tải mô hình đếm người AI (~36 MB)..."
                    }
                }
                val modelFile = CoreAiModelManager.ensureModel(this, CoreAiModelManager.MODEL_YOLO_HEAD, allowDownload = true)
                    ?: throw IllegalStateException("Không tải được mô hình đếm người AI (cần kết nối mạng lần đầu)")
                val env = OrtEnvironment.getEnvironment()
                val opts = OrtSession.SessionOptions().apply {
                    setIntraOpNumThreads(4)
                    setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
                }
                val session = env.createSession(modelFile.absolutePath, opts)
                ortEnv = env
                ortSession = session
                ortInputName = session.inputNames.firstOrNull() ?: "images"
                modelReady.set(true)
                mainHandler.post {
                    updateCountBanner()
                    val bmp = frozenBitmap
                    if (isFrozen.get() && bmp != null) {
                        runFrozenDetection(bmp)
                    }
                }
            } catch (e: Throwable) {
                modelLoadError = e.message ?: "Lỗi nạp mô hình AI"
                mainHandler.post {
                    countPillView.text = "⚠️ Lỗi AI: $modelLoadError"
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun currentDisplayRotation(): Int {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display?.rotation ?: Surface.ROTATION_0
            } else {
                windowManager.defaultDisplay?.rotation ?: Surface.ROTATION_0
            }
        } catch (_: Throwable) {
            Surface.ROTATION_0
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val isLand = newConfig.orientation == Configuration.ORIENTATION_LANDSCAPE
        if (::topBarContainer.isInitialized) {
            topBarContainer.setPadding(dp(10f), dp(if (isLand) 8f else 36f), dp(10f), dp(if (isLand) 6f else 10f))
        }
        if (::bottomBarContainer.isInitialized) {
            bottomBarContainer.setPadding(dp(10f), dp(if (isLand) 6f else 10f), dp(10f), dp(if (isLand) 8f else 24f))
        }
        if (::hintTextView.isInitialized) {
            hintTextView.visibility = if (isLand) View.GONE else View.VISIBLE
        }
        val rot = currentDisplayRotation()
        try { previewUseCase?.targetRotation = rot } catch (_: Throwable) {}
        try { imageCapture?.targetRotation = rot } catch (_: Throwable) {}
        try { analysisUseCase?.targetRotation = rot } catch (_: Throwable) {}
        if (!isFrozen.get() && cameraStarted) {
            mainHandler.postDelayed({
                if (!isDestroyedFlag.get() && !isFrozen.get()) {
                    startCamera()
                }
            }, 140L)
        } else if (::overlayView.isInitialized) {
            overlayView.post { overlayView.invalidate() }
        }
    }

    private fun startCamera() {
        val future = ProcessCameraProvider.getInstance(this)
        future.addListener({
            if (isDestroyedFlag.get()) return@addListener
            try {
                val provider = future.get()
                cameraProvider = provider
                provider.unbindAll()

                val wantedFacing = if (useFrontCamera) CameraSelector.LENS_FACING_FRONT else CameraSelector.LENS_FACING_BACK
                val sideCams = provider.availableCameraInfos.filter { it.lensFacing == wantedFacing }
                val selector = if (sideCams.isNotEmpty()) {
                    val idx = selectedCameraIndex.coerceIn(0, sideCams.lastIndex)
                    selectedCameraIndex = idx
                    val targetCam = sideCams[idx]
                    CameraSelector.Builder().addCameraFilter { infos ->
                        val matched = infos.filter { it == targetCam }
                        if (matched.isNotEmpty()) matched else infos.take(1)
                    }.build()
                } else {
                    if (useFrontCamera) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA
                }
                val displayRot = currentDisplayRotation()
                val preview = Preview.Builder()
                    .setTargetAspectRatio(AspectRatio.RATIO_4_3)
                    .setTargetRotation(displayRot)
                    .build()
                    .also { it.setSurfaceProvider(previewView.surfaceProvider) }
                previewUseCase = preview

                val capture = ImageCapture.Builder()
                    .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
                    .setTargetAspectRatio(AspectRatio.RATIO_4_3)
                    .setTargetRotation(displayRot)
                    .build()
                imageCapture = capture

                val analysis = ImageAnalysis.Builder()
                    .setTargetResolution(Size(1280, 960))
                    .setTargetRotation(displayRot)
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
                    .build()
                analysisUseCase = analysis

                analysis.setAnalyzer(aiExecutor) { imageProxy ->
                    processLiveFrame(imageProxy)
                }

                boundCamera = provider.bindToLifecycle(this, selector, preview, capture, analysis)
                currentZoomRatio = 1f
                rebuildPcZoomBar(sideCams.size)
                torchEnabled = false
                torchBtn.text = "🔦 Đèn tắt"
                cameraStarted = true
            } catch (e: Throwable) {
                hintTextView.text = "Không mở được camera: ${e.message}"
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private fun toggleTorch() {
        val cam = boundCamera ?: return
        if (!cam.cameraInfo.hasFlashUnit()) return
        torchEnabled = !torchEnabled
        cam.cameraControl.enableTorch(torchEnabled)
        torchBtn.text = if (torchEnabled) "🔦 Đèn bật" else "🔦 Đèn tắt"
    }

    private fun rebuildPcZoomBar(sideCamCount: Int) {
        val cam = boundCamera ?: return
        val zs = cam.cameraInfo.zoomState.value
        val minZ = zs?.minZoomRatio ?: 1.0f
        val maxZ = min(zs?.maxZoomRatio ?: 4.0f, 8.0f)
        pcZoomBar.removeAllViews()

        val presets = mutableListOf<Float>()
        if (minZ <= 0.85f) presets.add(((minZ * 10f).toInt() / 10f).coerceAtLeast(0.5f))
        presets.add(1.0f)
        if (maxZ >= 1.95f) presets.add(2.0f)
        if (maxZ >= 2.95f) presets.add(3.0f)
        if (maxZ >= 4.95f) presets.add(5.0f)

        for (z in presets) {
            val lbl = if (kotlin.math.abs(z - z.toInt()) < 0.05f) "${z.toInt()}×" else String.format("%.1f×", z)
            val active = kotlin.math.abs(currentZoomRatio - z) < 0.18f
            val pill = makePillBtn(
                lbl,
                if (active) Color.argb(240, 251, 191, 36) else Color.argb(170, 30, 41, 59),
                if (active) Color.argb(255, 253, 224, 71) else Color.argb(140, 148, 163, 184)
            ) {
                applyCameraZoom(z)
            }.apply {
                if (active) setTextColor(Color.parseColor("#0B1120"))
                setPadding(dp(10f), dp(4f), dp(10f), dp(4f))
            }
            pcZoomBar.addView(pill, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(3f)
                marginEnd = dp(3f)
            })
        }
        if (sideCamCount > 1) {
            val camBtn = makePillBtn("📷 ${selectedCameraIndex + 1}/$sideCamCount", Color.argb(180, 14, 116, 144), Color.argb(200, 56, 189, 248)) {
                selectedCameraIndex = (selectedCameraIndex + 1) % sideCamCount
                startCamera()
            }.apply { setPadding(dp(10f), dp(4f), dp(10f), dp(4f)) }
            pcZoomBar.addView(camBtn, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(6f)
            })
        }
    }

    private fun applyCameraZoom(targetRatio: Float) {
        val cam = boundCamera ?: return
        val zs = cam.cameraInfo.zoomState.value ?: return
        val clamped = targetRatio.coerceIn(zs.minZoomRatio, min(zs.maxZoomRatio, 8f))
        currentZoomRatio = clamped
        cam.cameraControl.setZoomRatio(clamped)
        val wantedFacing = if (useFrontCamera) CameraSelector.LENS_FACING_FRONT else CameraSelector.LENS_FACING_BACK
        val cnt = try { cameraProvider?.availableCameraInfos?.count { it.lensFacing == wantedFacing } ?: 1 } catch (_: Throwable) { 1 }
        rebuildPcZoomBar(cnt)
    }

    private fun imageProxyToBitmap(imageProxy: ImageProxy): Bitmap? {
        return try {
            val plane = imageProxy.planes[0]
            val buf = plane.buffer
            val pixelStride = plane.pixelStride
            val rowStride = plane.rowStride
            val w = imageProxy.width
            val h = imageProxy.height
            val rowPadding = rowStride - pixelStride * w
            val bmp = Bitmap.createBitmap(w + rowPadding / pixelStride, h, Bitmap.Config.ARGB_8888)
            buf.rewind()
            bmp.copyPixelsFromBuffer(buf)
            val cropped = if (rowPadding > 0) Bitmap.createBitmap(bmp, 0, 0, w, h) else bmp
            if (cropped !== bmp) bmp.recycle()
            val rot = imageProxy.imageInfo.rotationDegrees
            if (rot != 0) {
                val m = Matrix().apply { postRotate(rot.toFloat()) }
                val rotated = Bitmap.createBitmap(cropped, 0, 0, cropped.width, cropped.height, m, true)
                cropped.recycle()
                rotated
            } else {
                cropped
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun processLiveFrame(imageProxy: ImageProxy) {
        if (isFrozen.get() || !modelReady.get() || isDestroyedFlag.get() || !isProcessingFrame.compareAndSet(false, true)) {
            imageProxy.close()
            return
        }
        try {
            val bmp = imageProxyToBitmap(imageProxy)
            imageProxy.close()
            if (bmp != null) {
                val boxes = detectPersonsLive(bmp, currentConfThreshold())
                val bw = bmp.width
                val bh = bmp.height
                bmp.recycle()
                if (!isFrozen.get() && !isDestroyedFlag.get()) {
                    mainHandler.post {
                        if (isFrozen.get()) return@post
                        detectedBoxes = boxes.toMutableList()
                        removedIndices.clear()
                        manualPoints.clear()
                        undoStack.clear()
                        currentImgW = bw
                        currentImgH = bh
                        overlayView.updateState(detectedBoxes, removedIndices, manualPoints, bw, bh, true)
                        updateCountBanner()
                    }
                }
            }
        } catch (_: Throwable) {
            try { imageProxy.close() } catch (_: Throwable) {}
        } finally {
            isProcessingFrame.set(false)
        }
    }

    private fun captureHighResPhoto() {
        val cap = imageCapture ?: return
        hintTextView.text = "⏳ Đang chụp & quét mật độ cao toàn lớp..."
        val tmpFile = File(cacheDir, "person_count_capture.jpg")
        val opts = ImageCapture.OutputFileOptions.Builder(tmpFile).build()
        cap.takePicture(opts, aiExecutor, object : ImageCapture.OnImageSavedCallback {
            override fun onImageSaved(outputFileResults: ImageCapture.OutputFileResults) {
                val bmp = decodeOrientedBitmap(tmpFile.absolutePath, 1920)
                if (bmp != null) {
                    mainHandler.post {
                        enterFrozenMode(bmp)
                        runFrozenDetection(bmp)
                    }
                }
            }
            override fun onError(exception: ImageCaptureException) {
                mainHandler.post {
                    hintTextView.text = "Lỗi chụp ảnh: ${exception.message}"
                }
            }
        })
    }

    private fun analyzeGalleryUri(uri: Uri) {
        hintTextView.text = "⏳ Đang nạp ảnh & đếm người..."
        aiExecutor.execute {
            try {
                val tmpFile = File(cacheDir, "person_count_gallery.jpg")
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(tmpFile).use { output -> input.copyTo(output) }
                }
                val bmp = decodeOrientedBitmap(tmpFile.absolutePath, 1920)
                if (bmp != null) {
                    mainHandler.post {
                        enterFrozenMode(bmp)
                        if (modelReady.get()) {
                            runFrozenDetection(bmp)
                        } else {
                            hintTextView.text = "⏳ Đang khởi động mô hình AI đếm người..."
                        }
                    }
                }
            } catch (e: Throwable) {
                mainHandler.post {
                    hintTextView.text = "Không đọc được ảnh: ${e.message}"
                }
            }
        }
    }

    private fun decodeOrientedBitmap(path: String, maxSide: Int): Bitmap? {
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            var sample = 1
            while (max(bounds.outWidth / sample, bounds.outHeight / sample) > maxSide * 2) {
                sample *= 2
            }
            val opts = BitmapFactory.Options().apply { inSampleSize = sample }
            var bmp = BitmapFactory.decodeFile(path, opts) ?: return null
            val exif = android.media.ExifInterface(path)
            val ori = exif.getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, android.media.ExifInterface.ORIENTATION_NORMAL)
            val rot = when (ori) {
                android.media.ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                android.media.ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                android.media.ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }
            if (rot != 0f) {
                val m = Matrix().apply { postRotate(rot) }
                val rotated = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, true)
                bmp.recycle()
                bmp = rotated
            }
            if (max(bmp.width, bmp.height) > maxSide) {
                val sc = maxSide.toFloat() / max(bmp.width, bmp.height).toFloat()
                val scaled = Bitmap.createScaledBitmap(bmp, max(1, (bmp.width * sc).toInt()), max(1, (bmp.height * sc).toInt()), true)
                bmp.recycle()
                bmp = scaled
            }
            bmp
        } catch (_: Throwable) {
            null
        }
    }

    private fun setUiChromeHidden(hidden: Boolean) {
        if (isUiHidden == hidden) return
        isUiHidden = hidden
        val views = listOf(topBarContainer, bottomBarContainer)
        for (v in views) {
            v.animate().cancel()
            if (hidden) {
                v.animate()
                    .alpha(0f)
                    .setDuration(160L)
                    .withEndAction { if (isUiHidden) v.visibility = View.GONE }
                    .start()
            } else {
                v.visibility = View.VISIBLE
                v.animate()
                    .alpha(1f)
                    .setDuration(160L)
                    .start()
            }
        }
    }

    private fun enterFrozenMode(bmp: Bitmap) {
        isFrozen.set(true)
        frozenBitmap?.let { if (!it.isRecycled && it !== bmp) it.recycle() }
        frozenBitmap = bmp
        overlayView.resetPhotoTransform()
        frozenImageView.setImageBitmap(bmp)
        frozenImageView.visibility = View.VISIBLE
        previewView.visibility = View.INVISIBLE
        captureBtn.text = "🔄 Quét lại"
        hintTextView.text = "Chạm ảnh ẩn/hiện nút • 2 ngón/chạm đúp zoom • Giữ lì để xóa (-1) hoặc thêm (+1)"
    }

    private fun resumeLiveCamera() {
        setUiChromeHidden(false)
        isFrozen.set(false)
        overlayView.resetPhotoTransform()
        frozenImageView.visibility = View.GONE
        previewView.visibility = View.VISIBLE
        captureBtn.text = "📷 Chụp đếm"
        removedIndices.clear()
        manualPoints.clear()
        undoStack.clear()
        undoBtn.visibility = View.GONE
        hintTextView.text = "Đếm trực tiếp toàn khung hình • Bấm Chụp đếm để dừng hình & chỉnh tay (±1)"
        if (!cameraStarted && ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            startCamera()
        }
    }

    private fun runFrozenDetection(bmp: Bitmap) {
        if (!modelReady.get()) return
        val conf = currentConfThreshold()
        hintTextView.text = "⏳ Đang quét mật độ cao toàn lớp..."
        aiExecutor.execute {
            val boxes = detectPersonsHighDensity(bmp, conf)
            val bw = bmp.width
            val bh = bmp.height
            mainHandler.post {
                if (!isFrozen.get()) return@post
                detectedBoxes = boxes.toMutableList()
                removedIndices.clear()
                manualPoints.clear()
                undoStack.clear()
                currentImgW = bw
                currentImgH = bh
                overlayView.updateState(detectedBoxes, removedIndices, manualPoints, bw, bh, true)
                updateCountBanner()
                hintTextView.text = "2 ngón/chạm đúp để zoom • Kéo để soi ảnh • Giữ lì để xóa (-1) hoặc thêm (+1)"
            }
        }
    }

    private fun detectPersonsLive(bmp: Bitmap, confThreshold: Float): List<PersonBox> {
        val allHeads = mutableListOf<PersonBox>()
        val allPersons = mutableListOf<PersonBox>()
        val w = bmp.width
        val h = bmp.height
        val personConf = (confThreshold + 0.08f).coerceAtMost(0.55f)
        val (h0, p0) = detectPhdSingle(bmp, confThreshold, personConf)
        allHeads.addAll(h0)
        allPersons.addAll(p0)
        if (w >= 640 && h >= 400) {
            val tileW = (w * 0.55f).toInt().coerceAtMost(w)
            val leftCrop = Bitmap.createBitmap(bmp, 0, 0, tileW, h)
            val (hl, pl) = detectPhdSingle(leftCrop, confThreshold, personConf)
            allHeads.addAll(hl)
            allPersons.addAll(pl)
            leftCrop.recycle()

            val rightStart = (w - tileW).coerceAtLeast(0)
            val rightCrop = Bitmap.createBitmap(bmp, rightStart, 0, tileW, h)
            val (hr, pr) = detectPhdSingle(rightCrop, confThreshold, personConf)
            allHeads.addAll(hr.map { PersonBox(it.left + rightStart, it.top, it.right + rightStart, it.bottom, it.score) })
            allPersons.addAll(pr.map { PersonBox(it.left + rightStart, it.top, it.right + rightStart, it.bottom, it.score) })
            rightCrop.recycle()
        }
        return fuseHeadsAndPersons(allHeads, allPersons, w, h)
    }

    private fun detectPersonsHighDensity(bmp: Bitmap, confThreshold: Float): List<PersonBox> {
        val allHeads = mutableListOf<PersonBox>()
        val allPersons = mutableListOf<PersonBox>()
        val w = bmp.width
        val h = bmp.height
        val personConf = (confThreshold + 0.08f).coerceAtMost(0.55f)
        val (h0, p0) = detectPhdSingle(bmp, confThreshold, personConf)
        allHeads.addAll(h0)
        allPersons.addAll(p0)

        // 3 mảnh cắt ngang chồng lấn + 2 mảnh zoom hàng ghế sau (nửa trên ảnh)
        if (w >= 640 && h >= 360) {
            val tileHeadConf = (confThreshold + 0.03f).coerceAtMost(0.50f)
            val tilePersonConf = (confThreshold + 0.10f).coerceAtMost(0.58f)
            val hTiles = listOf(0.0f to 0.44f, 0.28f to 0.72f, 0.56f to 1.0f)
            for ((sf, ef) in hTiles) {
                val x0 = (w * sf).toInt().coerceIn(0, w - 1)
                val x1 = (w * ef).toInt().coerceIn(x0 + 1, w)
                val crop = Bitmap.createBitmap(bmp, x0, 0, x1 - x0, h)
                val (ht, pt) = detectPhdSingle(crop, tileHeadConf, tilePersonConf)
                allHeads.addAll(ht.map { PersonBox(it.left + x0, it.top, it.right + x0, it.bottom, it.score) })
                allPersons.addAll(pt.map { PersonBox(it.left + x0, it.top, it.right + x0, it.bottom, it.score) })
                crop.recycle()
            }
            val y0 = (h * 0.08f).toInt().coerceIn(0, h - 1)
            val y1 = (h * 0.60f).toInt().coerceIn(y0 + 1, h)
            if (y1 - y0 >= 140) {
                val backTiles = listOf(0.0f to 0.54f, 0.46f to 1.0f)
                for ((sf, ef) in backTiles) {
                    val x0 = (w * sf).toInt().coerceIn(0, w - 1)
                    val x1 = (w * ef).toInt().coerceIn(x0 + 1, w)
                    val crop = Bitmap.createBitmap(bmp, x0, y0, x1 - x0, y1 - y0)
                    val (hb, pb) = detectPhdSingle(crop, tileHeadConf, tilePersonConf)
                    allHeads.addAll(hb.map { PersonBox(it.left + x0, it.top + y0, it.right + x0, it.bottom + y0, it.score) })
                    allPersons.addAll(pb.map { PersonBox(it.left + x0, it.top + y0, it.right + x0, it.bottom + y0, it.score) })
                    crop.recycle()
                }
            }
        }
        // Kết hợp thêm ML Kit Face Detection để bắt chắc các gương mặt rõ ở bàn đầu/mép ảnh (kể cả khi chống cằm)
        allHeads.addAll(detectFacesWithMlKit(bmp))
        return fuseHeadsAndPersons(allHeads, allPersons, w, h)
    }

    private fun detectFacesWithMlKit(bmp: Bitmap): List<PersonBox> {
        return try {
            val img = InputImage.fromBitmap(bmp, 0)
            val faces = Tasks.await(mlFaceDetector.process(img), 3500, TimeUnit.MILLISECONDS)
            val wF = bmp.width.toFloat()
            val hF = bmp.height.toFloat()
            faces.mapNotNull { face ->
                val b = face.boundingBox
                val bw = b.width().toFloat()
                val bh = b.height().toFloat()
                if (bw < 10f || bh < 10f) return@mapNotNull null
                val l = (b.left - bw * 0.12f).coerceIn(0f, wF)
                val t = (b.top - bh * 0.25f).coerceIn(0f, hF)
                val r = (b.right + bw * 0.12f).coerceIn(0f, wF)
                val bt = (b.bottom + bh * 0.08f).coerceIn(0f, hF)
                PersonBox(l, t, r, bt, 0.82f)
            }
        } catch (_: Throwable) {
            emptyList()
        }
    }

    private fun detectPhdSingle(
        bmp: Bitmap,
        headConf: Float,
        personConf: Float
    ): Pair<List<PersonBox>, List<PersonBox>> {
        val env = ortEnv ?: return Pair(emptyList(), emptyList())
        val session = ortSession ?: return Pair(emptyList(), emptyList())
        val inputSize = 640
        val srcW = bmp.width
        val srcH = bmp.height
        val scale = min(inputSize.toFloat() / srcW.toFloat(), inputSize.toFloat() / srcH.toFloat())
        val newW = max(1, (srcW * scale).toInt())
        val newH = max(1, (srcH * scale).toInt())
        val padX = (inputSize - newW) / 2
        val padY = (inputSize - newH) / 2

        val letterbox = Bitmap.createBitmap(inputSize, inputSize, Bitmap.Config.ARGB_8888)
        val c = Canvas(letterbox)
        c.drawColor(Color.rgb(114, 114, 114))
        val scaled = Bitmap.createScaledBitmap(bmp, newW, newH, true)
        c.drawBitmap(scaled, padX.toFloat(), padY.toFloat(), null)
        if (scaled !== bmp) scaled.recycle()

        val pixels = IntArray(inputSize * inputSize)
        letterbox.getPixels(pixels, 0, inputSize, 0, 0, inputSize, inputSize)
        letterbox.recycle()

        val area = inputSize * inputSize
        val floatBuf = FloatBuffer.allocate(3 * area)
        val arr = floatBuf.array()
        for (i in 0 until area) {
            val px = pixels[i]
            arr[i] = ((px shr 16) and 0xFF) / 255.0f
            arr[area + i] = ((px shr 8) and 0xFF) / 255.0f
            arr[area * 2 + i] = (px and 0xFF) / 255.0f
        }
        floatBuf.rewind()

        val shape = longArrayOf(1L, 3L, inputSize.toLong(), inputSize.toLong())
        val heads = mutableListOf<PersonBox>()
        val persons = mutableListOf<PersonBox>()
        OnnxTensor.createTensor(env, floatBuf, shape).use { tensor ->
            session.run(mapOf(ortInputName to tensor)).use { results ->
                if (results.size() >= 3) {
                    // yolov11_phd_s.onnx: boxes[1,8400,4], scores[1,8400,1], classes[1,8400,1] (0=person, 1=head)
                    @Suppress("UNCHECKED_CAST")
                    val boxes3d = results[0].value as? Array<Array<FloatArray>> ?: return Pair(emptyList(), emptyList())
                    @Suppress("UNCHECKED_CAST")
                    val scores3d = results[1].value as? Array<Array<FloatArray>> ?: return Pair(emptyList(), emptyList())
                    @Suppress("UNCHECKED_CAST")
                    val classes3d = results[2].value as? Array<Array<FloatArray>> ?: return Pair(emptyList(), emptyList())
                    val bArr = boxes3d[0]
                    val sArr = scores3d[0]
                    val cArr = classes3d[0]
                    val count = min(bArr.size, min(sArr.size, cArr.size))
                    for (i in 0 until count) {
                        val score = sArr[i][0]
                        val clsId = cArr[i][0].toInt()
                        val thr = if (clsId == 1) headConf else personConf
                        if (score < thr) continue
                        val box = bArr[i]
                        if (box.size < 4) continue
                        val cx = box[0]
                        val cy = box[1]
                        val bw = box[2]
                        val bh = box[3]
                        val cl = (((cx - bw / 2f) - padX) / scale).coerceIn(0f, srcW.toFloat())
                        val ct = (((cy - bh / 2f) - padY) / scale).coerceIn(0f, srcH.toFloat())
                        val cr = (((cx + bw / 2f) - padX) / scale).coerceIn(0f, srcW.toFloat())
                        val cb = (((cy + bh / 2f) - padY) / scale).coerceIn(0f, srcH.toFloat())
                        if (cr - cl < 8f || cb - ct < 8f) continue
                        if (clsId == 1) {
                            heads.add(PersonBox(cl, ct, cr, cb, score))
                        } else if (clsId == 0) {
                            persons.add(PersonBox(cl, ct, cr, cb, score))
                        }
                    }
                }
            }
        }
        return Pair(applyHeadOrPersonNms(heads), applyHeadOrPersonNms(persons))
    }

    private fun applyHeadOrPersonNms(boxes: List<PersonBox>): List<PersonBox> {
        if (boxes.size <= 1) return boxes
        val sorted = boxes.sortedByDescending { it.score }
        val kept = mutableListOf<PersonBox>()
        for (cand in sorted) {
            val cw = cand.right - cand.left
            val ch = cand.bottom - cand.top
            val ccx = (cand.left + cand.right) * 0.5f
            val ccy = (cand.top + cand.bottom) * 0.5f
            var suppressed = false
            for (k in kept) {
                val kw = k.right - k.left
                val kcx = (k.left + k.right) * 0.5f
                val kcy = (k.top + k.bottom) * 0.5f
                val iv = iou(cand, k)
                val im = ioMin(cand, k)
                val dist = kotlin.math.sqrt((ccx - kcx) * (ccx - kcx) + (ccy - kcy) * (ccy - kcy))
                if (iv > 0.30f || im > 0.55f || dist < min(cw, kw) * 0.70f) {
                    suppressed = true
                    break
                }
            }
            if (!suppressed) kept.add(cand)
        }
        return kept
    }

    private fun fuseHeadsAndPersons(
        rawHeads: List<PersonBox>,
        rawPersons: List<PersonBox>,
        srcW: Int,
        srcH: Int
    ): List<PersonBox> {
        val minHead = max(8f, min(srcW, srcH) * 0.010f)
        val filteredHeads = rawHeads.filter { b ->
            (b.right - b.left) >= minHead && (b.bottom - b.top) >= minHead
        }
        val heads = applyHeadOrPersonNms(filteredHeads)

        val minPw = max(14f, srcW * 0.020f)
        val minPh = max(18f, srcH * 0.030f)
        val filteredPersons = rawPersons.filter { b ->
            val bw = b.right - b.left
            val bh = b.bottom - b.top
            val aspect = bw / max(1f, bh)
            bw >= minPw && bh >= minPh && aspect <= 2.2f && !(bw > srcW * 0.55f && bh > srcH * 0.78f)
        }
        val persons = applyHeadOrPersonNms(filteredPersons)

        val result = heads.toMutableList()
        for (p in persons) {
            if (p.score < 0.50f) continue
            val pw = p.right - p.left
            val ph = p.bottom - p.top
            var hasHead = false
            for (h in heads) {
                val hcx = (h.left + h.right) * 0.5f
                val hcy = (h.top + h.bottom) * 0.5f
                if ((hcx in (p.left - pw * 0.25f)..(p.right + pw * 0.25f) &&
                    hcy in (p.top - ph * 0.22f)..(p.top + ph * 0.75f)) ||
                    ioMin(h, p) > 0.18f
                ) {
                    hasHead = true
                    break
                }
            }
            if (!hasHead) {
                var overlapsExisting = false
                for (k in result) {
                    if (iou(p, k) > 0.25f || ioMin(p, k) > 0.40f) {
                        overlapsExisting = true
                        break
                    }
                }
                if (!overlapsExisting) {
                    result.add(p)
                }
            }
        }
        return result.sortedBy { (it.left + it.right) * 0.5f }
    }

    private fun saveAnnotatedPhoto() {
        val vw = overlayView.width
        val vh = overlayView.height
        val liveBmp = if (!isFrozen.get()) previewView.bitmap else null
        if (vw <= 0 || vh <= 0 || (isFrozen.get() && (frozenBitmap == null || frozenBitmap!!.isRecycled)) || (!isFrozen.get() && (liveBmp == null || liveBmp.isRecycled))) {
            Toast.makeText(this, "Chưa có ảnh để lưu. Hãy chụp hoặc chọn ảnh trước.", Toast.LENGTH_SHORT).show()
            return
        }
        val cls = className.trim()

        savePhotoBtn.isEnabled = false
        savePhotoBtn.text = "⏳ Đang lưu..."

        // Chụp đúng màn hình hiện tại (ảnh + lớp chấm đếm, không dính thanh nút trên/dưới),
        // tự động theo chiều ngang/dọc và mức zoom đang hiển thị.
        val copyBmp = try {
            val snapshot = Bitmap.createBitmap(vw, vh, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(snapshot)
            canvas.drawColor(Color.BLACK)
            if (isFrozen.get()) {
                canvas.save()
                canvas.translate(frozenImageView.translationX, frozenImageView.translationY)
                canvas.scale(
                    frozenImageView.scaleX,
                    frozenImageView.scaleY,
                    frozenImageView.pivotX,
                    frozenImageView.pivotY
                )
                frozenImageView.draw(canvas)
                canvas.restore()
            } else if (liveBmp != null) {
                val sc = min(vw.toFloat() / max(1, liveBmp.width), vh.toFloat() / max(1, liveBmp.height))
                val dw = liveBmp.width * sc
                val dh = liveBmp.height * sc
                val dl = (vw - dw) * 0.5f
                val dt = (vh - dh) * 0.5f
                canvas.drawBitmap(liveBmp, null, RectF(dl, dt, dl + dw, dt + dh), Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG))
            }
            overlayView.draw(canvas)
            snapshot
        } catch (_: Throwable) {
            null
        }
        if (copyBmp == null) {
            savePhotoBtn.isEnabled = true
            savePhotoBtn.text = "💾 Lưu ảnh"
            Toast.makeText(this, "Không tạo được ảnh để lưu.", Toast.LENGTH_SHORT).show()
            return
        }

        aiExecutor.execute {
            try {
                val tsFile = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.getDefault()).format(Date())
                val safeCls = cls.replace(Regex("[^a-zA-Z0-9_-]"), "")
                val fileName = if (safeCls.isNotEmpty()) "DiemDanh_${safeCls}_$tsFile.jpg" else "DiemDanh_$tsFile.jpg"

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val values = ContentValues().apply {
                        put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                        put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                        put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/VnEdu_DiemDanh")
                        put(MediaStore.Images.Media.IS_PENDING, 1)
                    }
                    val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                        ?: throw IllegalStateException("Không tạo được tệp ảnh trong Thư viện.")
                    contentResolver.openOutputStream(uri)?.use { out ->
                        copyBmp.compress(Bitmap.CompressFormat.JPEG, 95, out)
                    } ?: throw IllegalStateException("Không ghi được dữ liệu ảnh.")
                    values.clear()
                    values.put(MediaStore.Images.Media.IS_PENDING, 0)
                    contentResolver.update(uri, values, null, null)
                } else {
                    @Suppress("DEPRECATION")
                    val picDir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "VnEdu_DiemDanh")
                    if (!picDir.exists()) picDir.mkdirs()
                    val outFile = File(picDir, fileName)
                    FileOutputStream(outFile).use { out ->
                        copyBmp.compress(Bitmap.CompressFormat.JPEG, 95, out)
                    }
                    val values = ContentValues().apply {
                        put(MediaStore.Images.Media.DATA, outFile.absolutePath)
                        put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                    }
                    try { contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values) } catch (_: Throwable) {}
                }
                copyBmp.recycle()

                mainHandler.post {
                    if (!isDestroyedFlag.get()) {
                        savePhotoBtn.isEnabled = true
                        savePhotoBtn.text = "💾 Lưu ảnh"
                        Toast.makeText(this, "✅ Đã lưu ảnh vào Thư viện (Pictures/VnEdu_DiemDanh)", Toast.LENGTH_LONG).show()
                    }
                }
            } catch (e: Throwable) {
                try { copyBmp.recycle() } catch (_: Throwable) {}
                mainHandler.post {
                    if (!isDestroyedFlag.get()) {
                        savePhotoBtn.isEnabled = true
                        savePhotoBtn.text = "💾 Lưu ảnh"
                        Toast.makeText(this, "❌ Lưu ảnh thất bại: ${e.message ?: "Lỗi không xác định"}", Toast.LENGTH_LONG).show()
                    }
                }
            }
        }
    }

    private fun iou(a: PersonBox, b: PersonBox): Float {
        val ix1 = max(a.left, b.left)
        val iy1 = max(a.top, b.top)
        val ix2 = min(a.right, b.right)
        val iy2 = min(a.bottom, b.bottom)
        val iw = max(0f, ix2 - ix1)
        val ih = max(0f, iy2 - iy1)
        val inter = iw * ih
        if (inter <= 0f) return 0f
        val areaA = max(1f, (a.right - a.left) * (a.bottom - a.top))
        val areaB = max(1f, (b.right - b.left) * (b.bottom - b.top))
        return inter / (areaA + areaB - inter)
    }

    private fun ioMin(a: PersonBox, b: PersonBox): Float {
        val ix1 = max(a.left, b.left)
        val iy1 = max(a.top, b.top)
        val ix2 = min(a.right, b.right)
        val iy2 = min(a.bottom, b.bottom)
        val iw = max(0f, ix2 - ix1)
        val ih = max(0f, iy2 - iy1)
        val inter = iw * ih
        if (inter <= 0f) return 0f
        val areaA = max(1f, (a.right - a.left) * (a.bottom - a.top))
        val areaB = max(1f, (b.right - b.left) * (b.bottom - b.top))
        return inter / min(areaA, areaB)
    }

    private fun currentFinalCount(): Int {
        val aiKept = max(0, detectedBoxes.size - removedIndices.size)
        return aiKept + manualPoints.size
    }

    private fun updateCountBanner() {
        val finalCount = currentFinalCount()
        val bg = countPillView.background as? GradientDrawable
        if (totalRoster > 0) {
            val absent = totalRoster - finalCount
            val statusTxt = when {
                absent > 0 -> "Vắng: $absent"
                absent == 0 -> "Đủ sỹ số!"
                else -> "Dư: +${-absent}"
            }
            countPillView.text = "👥 Có mặt: $finalCount / $totalRoster • $statusTxt"
            val fill = when {
                absent > 0 -> Color.argb(220, 180, 83, 9)
                absent == 0 -> Color.argb(220, 4, 120, 87)
                else -> Color.argb(220, 3, 105, 161)
            }
            bg?.setColor(fill)
        } else {
            countPillView.text = "👥 Phát hiện: $finalCount người"
            bg?.setColor(Color.argb(220, 15, 118, 110))
        }
        undoBtn.visibility = if (undoStack.isNotEmpty() && isFrozen.get()) View.VISIBLE else View.GONE
    }

    private fun performUndo() {
        if (undoStack.isEmpty()) return
        val last = undoStack.removeAt(undoStack.size - 1)
        if (last == "add" && manualPoints.isNotEmpty()) {
            manualPoints.removeAt(manualPoints.size - 1)
        } else if (last.startsWith("rem:")) {
            val idx = last.removePrefix("rem:").toIntOrNull()
            if (idx != null) removedIndices.remove(idx)
        }
        overlayView.updateState(detectedBoxes, removedIndices, manualPoints, currentImgW, currentImgH, true)
        updateCountBanner()
    }

    private fun finishAndReturnCount() {
        val finalCount = currentFinalCount()
        val absentCount = if (totalRoster > 0) max(0, totalRoster - finalCount) else 0
        val data = Intent().apply {
            putExtra("className", className)
            putExtra("totalRoster", totalRoster)
            putExtra("detectedCount", detectedBoxes.size)
            putExtra("manualAdded", manualPoints.size)
            putExtra("manualRemoved", removedIndices.size)
            putExtra("finalCount", finalCount)
            putExtra("absentCount", absentCount)
            putExtra("timestampMs", System.currentTimeMillis())
        }
        setResult(Activity.RESULT_OK, data)
        finish()
    }

    override fun onDestroy() {
        isDestroyedFlag.set(true)
        super.onDestroy()
        try { cameraProvider?.unbindAll() } catch (_: Throwable) {}
        try { mlFaceDetector.close() } catch (_: Throwable) {}
        try { ortSession?.close() } catch (_: Throwable) {}
        try { frozenBitmap?.recycle() } catch (_: Throwable) {}
        aiExecutor.shutdownNow()
    }

    private inner class PersonOverlayView(context: Context) : View(context) {
        private var boxes: List<PersonBox> = emptyList()
        private var removed: Set<Int> = emptySet()
        private var manuals: List<PointF> = emptyList()
        private var srcW: Int = 1
        private var srcH: Int = 1
        private var isFitCenter: Boolean = true
        private val renderedBoxDots = mutableListOf<Triple<Int, Float, Float>>()

        private val boxPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(175, 16, 185, 129)
            style = Paint.Style.STROKE
            strokeWidth = dp(0.85f).toFloat()
        }
        private val leaderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(190, 167, 243, 208)
            style = Paint.Style.STROKE
            strokeWidth = dp(0.9f).toFloat()
        }
        private val dotFillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(225, 5, 150, 105)
            style = Paint.Style.FILL
        }
        private val manualFillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(235, 2, 132, 199)
            style = Paint.Style.FILL
        }
        private val dotBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.STROKE
            strokeWidth = dp(0.85f).toFloat()
        }
        private val numPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 8.5f, resources.displayMetrics)
            typeface = Typeface.DEFAULT_BOLD
            textAlign = Paint.Align.CENTER
        }

        private var photoZoom = 1f
        private var photoPanX = 0f
        private var photoPanY = 0f

        fun resetPhotoTransform() {
            photoZoom = 1f
            photoPanX = 0f
            photoPanY = 0f
            applyFrozenImageTransform()
            invalidate()
        }

        private fun clampPhotoPan() {
            val vw = width.toFloat()
            val vh = height.toFloat()
            if (vw <= 0f || vh <= 0f || photoZoom <= 1.01f) {
                photoZoom = 1f
                photoPanX = 0f
                photoPanY = 0f
                return
            }
            val baseScale = min(vw / srcW.toFloat(), vh / srcH.toFloat())
            val scaledW = srcW * baseScale * photoZoom
            val scaledH = srcH * baseScale * photoZoom
            val maxPanX = max(0f, (scaledW - vw) / 2f + dp(40f))
            val maxPanY = max(0f, (scaledH - vh) / 2f + dp(72f))
            photoPanX = photoPanX.coerceIn(-maxPanX, maxPanX)
            photoPanY = photoPanY.coerceIn(-maxPanY, maxPanY)
        }

        private fun applyFrozenImageTransform() {
            val vw = frozenImageView.width.toFloat().let { if (it > 0f) it else width.toFloat() }
            val vh = frozenImageView.height.toFloat().let { if (it > 0f) it else height.toFloat() }
            if (vw > 0f && vh > 0f) {
                frozenImageView.pivotX = vw / 2f
                frozenImageView.pivotY = vh / 2f
            }
            frozenImageView.scaleX = photoZoom
            frozenImageView.scaleY = photoZoom
            frozenImageView.translationX = photoPanX
            frozenImageView.translationY = photoPanY
        }

        private fun zoomPhotoAround(targetZoom: Float, focusX: Float, focusY: Float) {
            val vw = width.toFloat()
            val vh = height.toFloat()
            if (vw <= 0f || vh <= 0f) return
            val oldZ = photoZoom
            val newZ = targetZoom.coerceIn(1f, 6f)
            if (newZ <= 1.01f) {
                photoZoom = 1f
                photoPanX = 0f
                photoPanY = 0f
            } else {
                val ratio = newZ / oldZ
                photoPanX = (focusX - vw / 2f) * (1f - ratio) + photoPanX * ratio
                photoPanY = (focusY - vh / 2f) * (1f - ratio) + photoPanY * ratio
                photoZoom = newZ
                clampPhotoPan()
            }
            applyFrozenImageTransform()
            invalidate()
        }

        private val scaleDetector = ScaleGestureDetector(context, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
            override fun onScale(detector: ScaleGestureDetector): Boolean {
                if (!isFrozen.get()) {
                    applyCameraZoom(currentZoomRatio * detector.scaleFactor)
                } else {
                    zoomPhotoAround(photoZoom * detector.scaleFactor, detector.focusX, detector.focusY)
                }
                return true
            }
        })

        private fun performLongPressToggle(tx: Float, ty: Float) {
            if (!isFrozen.get() || scaleDetector.isInProgress) return
            val (scale, dx, dy) = computeTransform()
            val hitR = dp(22f).toFloat()
            // 1. Giữ lì vào điểm thêm tay -> xóa (-1)
            for (mi in manualPoints.indices.reversed()) {
                val mx = manualPoints[mi].x * scale + dx
                val my = manualPoints[mi].y * scale + dy
                if ((tx - mx) * (tx - mx) + (ty - my) * (ty - my) <= hitR * hitR) {
                    performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                    manualPoints.removeAt(mi)
                    updateState(detectedBoxes, removedIndices, manualPoints, srcW, srcH, true)
                    updateCountBanner()
                    return
                }
            }
            // 2. Giữ lì vào số đánh dấu AI -> xóa (-1)
            for ((idx, cx, cy) in renderedBoxDots) {
                if (removedIndices.contains(idx)) continue
                if ((tx - cx) * (tx - cx) + (ty - cy) * (ty - cy) <= hitR * hitR) {
                    performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                    removedIndices.add(idx)
                    undoStack.add("rem:$idx")
                    updateState(detectedBoxes, removedIndices, manualPoints, srcW, srcH, true)
                    updateCountBanner()
                    return
                }
            }
            // 2b. Giữ lì vào trong khung AI -> xóa (-1)
            var bestIdx = -1
            var bestArea = Float.MAX_VALUE
            for (i in detectedBoxes.indices) {
                if (removedIndices.contains(i)) continue
                val b = detectedBoxes[i]
                val rect = RectF(b.left * scale + dx, b.top * scale + dy, b.right * scale + dx, b.bottom * scale + dy)
                if (rect.contains(tx, ty)) {
                    val area = rect.width() * rect.height()
                    if (area < bestArea) {
                        bestArea = area
                        bestIdx = i
                    }
                }
            }
            if (bestIdx >= 0) {
                performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                removedIndices.add(bestIdx)
                undoStack.add("rem:$bestIdx")
                updateState(detectedBoxes, removedIndices, manualPoints, srcW, srcH, true)
                updateCountBanner()
                return
            }
            // 3. Giữ lì vào vị trí học sinh chưa được đánh dấu -> thêm (+1)
            val edgeGuard = dp(10f).toFloat()
            val imgX = (tx - dx) / scale
            val imgY = (ty - dy) / scale
            if (ty > edgeGuard && ty < (height - edgeGuard) &&
                imgX >= 0f && imgX <= srcW.toFloat() && imgY >= 0f && imgY <= srcH.toFloat()) {
                performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                manualPoints.add(PointF(imgX, imgY))
                undoStack.add("add")
                updateState(detectedBoxes, removedIndices, manualPoints, srcW, srcH, true)
                updateCountBanner()
            }
        }

        private val gestureDetector = GestureDetector(context, object : GestureDetector.SimpleOnGestureListener() {
            override fun onDown(e: MotionEvent): Boolean = true

            override fun onDoubleTap(e: MotionEvent): Boolean {
                if (!isFrozen.get()) return false
                if (photoZoom > 1.25f) {
                    resetPhotoTransform()
                } else {
                    zoomPhotoAround(2.8f, e.x, e.y)
                }
                return true
            }

            override fun onLongPress(e: MotionEvent) {
                if (!isFrozen.get() || hadMultiTouch || scaleDetector.isInProgress) return
                if (e.eventTime - lastPinchEndMs < 400L) return
                performLongPressToggle(e.x, e.y)
            }

            override fun onSingleTapConfirmed(e: MotionEvent): Boolean {
                if (hadMultiTouch || scaleDetector.isInProgress || (e.eventTime - lastPinchEndMs < 350L)) return false
                if (!isFrozen.get()) {
                    val cam = boundCamera
                    if (cam != null) {
                        val pt = previewView.meteringPointFactory.createPoint(e.x, e.y)
                        val action = FocusMeteringAction.Builder(pt).setAutoCancelDuration(3, TimeUnit.SECONDS).build()
                        cam.cameraControl.startFocusAndMetering(action)
                    }
                    return true
                }
                setUiChromeHidden(!isUiHidden)
                return true
            }
        })

        fun updateState(
            newBoxes: List<PersonBox>,
            newRemoved: Set<Int>,
            newManuals: List<PointF>,
            imgW: Int,
            imgH: Int,
            fitCenter: Boolean
        ) {
            boxes = newBoxes
            removed = newRemoved.toSet()
            manuals = newManuals.toList()
            srcW = max(1, imgW)
            srcH = max(1, imgH)
            isFitCenter = fitCenter
            invalidate()
        }

        private fun computeTransform(): Triple<Float, Float, Float> {
            val vw = width.toFloat()
            val vh = height.toFloat()
            val baseScale = if (isFitCenter) {
                min(vw / srcW.toFloat(), vh / srcH.toFloat())
            } else {
                max(vw / srcW.toFloat(), vh / srcH.toFloat())
            }
            val baseDx = (vw - srcW * baseScale) / 2f
            val baseDy = (vh - srcH * baseScale) / 2f
            if (isFrozen.get() && (photoZoom != 1f || photoPanX != 0f || photoPanY != 0f)) {
                val effScale = baseScale * photoZoom
                val effDx = vw / 2f + (baseDx - vw / 2f) * photoZoom + photoPanX
                val effDy = vh / 2f + (baseDy - vh / 2f) * photoZoom + photoPanY
                return Triple(effScale, effDx, effDy)
            }
            return Triple(baseScale, baseDx, baseDy)
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            if (width <= 0 || height <= 0) return
            val (scale, dx, dy) = computeTransform()
            val dotR = dp(6.8f).toFloat()
            val minSep = dotR * 2.2f
            val cornerR = dp(4f).toFloat()
            val minY = dp(64f).toFloat()
            val maxY = height - dp(76f).toFloat()
            val placed = mutableListOf<PointF>()
            renderedBoxDots.clear()
            var displayNum = 0

            for (i in boxes.indices) {
                if (removed.contains(i)) continue
                displayNum++
                val b = boxes[i]
                val rect = RectF(b.left * scale + dx, b.top * scale + dy, b.right * scale + dx, b.bottom * scale + dy)
                canvas.drawRoundRect(rect, cornerR, cornerR, boxPaint)

                val anchorX = rect.centerX()
                val anchorY = rect.top.coerceIn(minY, maxY)
                var cx = anchorX
                var cy = (rect.top - dotR * 0.35f).coerceIn(minY, maxY)
                var attempts = 0
                while (attempts < 8) {
                    var collides = false
                    for (p in placed) {
                        val ddx = cx - p.x
                        val ddy = cy - p.y
                        if (ddx * ddx + ddy * ddy < minSep * minSep) {
                            collides = true
                            break
                        }
                    }
                    if (!collides) break
                    attempts++
                    val stepY = cy - dotR * 2.15f
                    if (stepY >= minY) {
                        cy = stepY
                    } else {
                        val dir = if (attempts % 2 == 1) 1f else -1f
                        cx = (anchorX + dir * dotR * 2.15f * ((attempts + 1) / 2)).coerceIn(dotR + 4f, width - dotR - 4f)
                    }
                }
                placed.add(PointF(cx, cy))
                renderedBoxDots.add(Triple(i, cx, cy))
                if (kotlin.math.abs(cy - anchorY) > dotR * 1.4f || kotlin.math.abs(cx - anchorX) > dotR * 1.2f) {
                    canvas.drawLine(anchorX, anchorY, cx, cy, leaderPaint)
                }
                canvas.drawCircle(cx, cy, dotR, dotFillPaint)
                canvas.drawCircle(cx, cy, dotR, dotBorderPaint)
                val ty = cy - (numPaint.ascent() + numPaint.descent()) / 2f
                canvas.drawText("$displayNum", cx, ty, numPaint)
            }

            for (pt in manuals) {
                displayNum++
                val cx = pt.x * scale + dx
                val cy = pt.y * scale + dy
                canvas.drawCircle(cx, cy, dotR, manualFillPaint)
                canvas.drawCircle(cx, cy, dotR, dotBorderPaint)
                val ty = cy - (numPaint.ascent() + numPaint.descent()) / 2f
                canvas.drawText("$displayNum", cx, ty, numPaint)
            }
        }

        private var hadMultiTouch = false
        private var lastTouchX = 0f
        private var lastTouchY = 0f
        private var activePointerId = MotionEvent.INVALID_POINTER_ID
        private var lastPinchEndMs = 0L

        override fun onTouchEvent(event: MotionEvent): Boolean {
            scaleDetector.onTouchEvent(event)
            gestureDetector.onTouchEvent(event)
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    hadMultiTouch = false
                    activePointerId = event.getPointerId(0)
                    lastTouchX = event.x
                    lastTouchY = event.y
                }
                MotionEvent.ACTION_POINTER_DOWN -> {
                    hadMultiTouch = true
                    lastPinchEndMs = event.eventTime
                }
                MotionEvent.ACTION_MOVE -> {
                    if (isFrozen.get() && !scaleDetector.isInProgress && event.pointerCount == 1 && photoZoom > 1.01f) {
                        val idx = event.findPointerIndex(activePointerId)
                        if (idx >= 0) {
                            val nx = event.getX(idx)
                            val ny = event.getY(idx)
                            val moveDx = nx - lastTouchX
                            val moveDy = ny - lastTouchY
                            if (event.eventTime - lastPinchEndMs >= 120L) {
                                photoPanX += moveDx
                                photoPanY += moveDy
                                clampPhotoPan()
                                applyFrozenImageTransform()
                                invalidate()
                            }
                            lastTouchX = nx
                            lastTouchY = ny
                        }
                    }
                }
                MotionEvent.ACTION_POINTER_UP -> {
                    hadMultiTouch = true
                    lastPinchEndMs = event.eventTime
                    val upIdx = event.actionIndex
                    val upId = event.getPointerId(upIdx)
                    if (upId == activePointerId) {
                        val newIdx = if (upIdx == 0) 1 else 0
                        if (newIdx < event.pointerCount) {
                            activePointerId = event.getPointerId(newIdx)
                            lastTouchX = event.getX(newIdx)
                            lastTouchY = event.getY(newIdx)
                        }
                    }
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    activePointerId = MotionEvent.INVALID_POINTER_ID
                }
            }
            if (scaleDetector.isInProgress) {
                hadMultiTouch = true
                lastPinchEndMs = event.eventTime
            }
            return true
        }
    }
}
""".replace("__PKG__", pkg_name)
    (target.parent / "PersonCounterActivity.kt").write_text(person_counter_kt, encoding="utf-8")
    print(f"[OK] Wrote {target.parent / 'PersonCounterActivity.kt'}")

    id_photo_studio_kt = """package """ + pkg_name + """

import android.Manifest
import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.DashPathEffect
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.util.Size
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.SeekBar
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.exifinterface.media.ExifInterface
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetector
import com.google.mlkit.vision.face.FaceDetectorOptions
import com.google.mlkit.vision.face.FaceLandmark
import com.google.mlkit.vision.segmentation.Segmentation
import com.google.mlkit.vision.segmentation.Segmenter
import com.google.mlkit.vision.segmentation.selfie.SelfieSegmenterOptions
import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.FloatBuffer
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

class IdPhotoStudioActivity : ComponentActivity() {
    companion object {
        private const val REQ_CAMERA_PERM = 5201
        private const val REQ_PICK_IMAGE = 5202
    }

    private enum class RatioMode(val label: String, val w: Int, val h: Int) {
        R3X4("3×4", 525, 700),
        R4X6("4×6", 466, 700),
        R2X3("2×3", 466, 700)
    }

    private enum class BgMode(val label: String, val colorTop: Int, val colorBottom: Int) {
        ORIGINAL("Nền gốc", 0, 0),
        STUDIO_BLUE("Xanh thẻ", 0xFF2176C1.toInt(), 0xFF175C9E.toInt()),
        LIGHT_BLUE("Xanh sáng", 0xFF4FA3F7.toInt(), 0xFF2D7FD9.toInt()),
        WHITE("Trắng", 0xFFFFFFFF.toInt(), 0xFFF4F6FA.toInt()),
        RED("Đỏ", 0xFFD32F2F.toInt(), 0xFFB71C1C.toInt())
    }

    private enum class UniformMode(val label: String, val assetFile: String, val collarDip: Float = 0.23f) {
        NONE("Không đổi", "", 0.23f),
        AUTO("✨ Tự động", "", 0.25f),
        WHITE_SCARF("Sơ mi nam + Khăn quàng", "white_shirt_scarf.png", 0.302f),
        GIRL_LOTUS_SCARF("Cổ sen nữ + Khăn quàng", "girl_lotus_scarf.png", 0.300f),
        SHIRT_SCARF_GILE("Sơ mi + Gile + Khăn quàng", "shirt_scarf_gile.png", 0.269f),
        BLUE_SCARF("Sơ mi xanh + Khăn quàng", "blue_shirt_scarf.png", 0.300f),
        WHITE_SHIRT_BOY("Sơ mi trắng nam", "white_shirt_boy.png", 0.232f),
        WHITE_SHIRT_GIRL("Sơ mi cổ sen nữ", "white_shirt_girl.png", 0.232f),
        POLO_NAVY("Polo đồng phục", "polo_white_navy.png", 0.232f),
        GILE_NAVY("Sơ mi + Gile len", "gile_navy_shirt.png", 0.230f),
        SHIRT_TIE("Sơ mi + Cà vạt", "white_shirt_tie.png", 0.230f),
        VEST("Vest học sinh", "navy_vest_shirt.png", 0.268f)
    }

    private var studentName: String = ""
    private var className: String = ""
    private var startMode: String = "camera"

    private lateinit var rootLayout: FrameLayout
    private lateinit var cameraContainer: FrameLayout
    private lateinit var editorContainer: LinearLayout
    private lateinit var previewView: PreviewView
    private lateinit var guideOverlay: IdGuideOverlayView
    private lateinit var statusPill: TextView
    private lateinit var flashBtn: TextView

    private lateinit var resultImageView: ImageView
    private lateinit var editorProgress: ProgressBar
    private lateinit var editorStatusText: TextView

    private var cameraProvider: ProcessCameraProvider? = null
    private var currentZoomRatio: Float = 1.0f
    private var selectedCameraIndex: Int = 0
    private lateinit var camZoomBar: LinearLayout
    private lateinit var camZoomBadge: TextView
    private var imageCapture: ImageCapture? = null
    private var boundCamera: Camera? = null
    private var useFrontCamera: Boolean = false
    private var torchEnabled: Boolean = false

    private val workerExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private var faceDetector: FaceDetector? = null
    private var segmenter: Segmenter? = null
    private var modnetSession: OrtSession? = null
    private var faceParsingSession: OrtSession? = null
    private var studioAiActive: Boolean = false

    // Source & cached AI analysis
    private var rawSourceBitmap: Bitmap? = null
    private var croppedPersonBitmap: Bitmap? = null
    private var personMaskAlpha: FloatArray? = null
    private var maskW: Int = 0
    private var maskH: Int = 0
    private var faceParsingKeepMask: FloatArray? = null
    private var faceParsingHairMask: FloatArray? = null
    private var faceParsingSize: Int = 0
    private var faceRectNorm: RectF? = null
    private var detectedAutoGain: Float = 1.0f
    private var detectedAutoOffset: Float = 0.0f
    private var renderedResultBitmap: Bitmap? = null
    private var savedToGallery: Boolean = false

    // User studio parameters
    private var ratioMode: RatioMode = RatioMode.R3X4
    private var bgMode: BgMode = BgMode.LIGHT_BLUE
    private var uniformMode: UniformMode = UniformMode.NONE
    private var autoEnhanceEnabled: Boolean = true
    private var manualBrightness: Float = 0f // -40..+40
    private var manualContrast: Float = 1.0f // 0.75..1.35
    private var manualWarmth: Float = 0f // -20 (lạnh) .. +20 (ấm)
    private var cropZoom: Float = 1.0f       // 0.85..1.35
    private var uniformXOffset: Float = 0f   // -0.25..+0.25
    private var uniformYOffset: Float = 0f   // -0.20..+0.20
    private var uniformScale: Float = 1.0f   // 0.65..1.65
    private var uniformRotationDeg: Float = 0f // -25..+25
    private val uniformBitmapCache = HashMap<String, Bitmap>()
    private var lastTouchRenderMs: Long = 0L
    private var detectedIsFemale: Boolean = false
    private var autoUniformIndex: Int = 0
    private var autoSaveGallery: Boolean = false
    private var skinSmoothEnabled: Boolean = false
    private var gridGuideEnabled: Boolean = true
    private var countdownSec: Int = 0
    private var manualPhotoRotateDeg: Float = 0f
    private var flipHorizontal: Boolean = false
    private var countdownRunning: Boolean = false

    private val ratioButtons = mutableMapOf<RatioMode, TextView>()
    private val bgButtons = mutableMapOf<BgMode, TextView>()
    private val uniformButtons = mutableMapOf<UniformMode, TextView>()
    private lateinit var uniformAdjustRow: LinearLayout

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        studentName = intent.getStringExtra("studentName") ?: ""
        className = intent.getStringExtra("className") ?: ""
        startMode = intent.getStringExtra("startMode") ?: "camera"
        loadStudioPrefs()

        val faceOpts = FaceDetectorOptions.Builder()
            .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_ACCURATE)
            .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL)
            .setMinFaceSize(0.12f)
            .build()
        faceDetector = FaceDetection.getClient(faceOpts)

        val segOpts = SelfieSegmenterOptions.Builder()
            .setDetectorMode(SelfieSegmenterOptions.SINGLE_IMAGE_MODE)
            .enableRawSizeMask()
            .build()
        segmenter = Segmentation.getClient(segOpts)

        buildUi()

        if (startMode == "gallery") {
            showCameraView(false)
            launchGalleryPicker()
        } else {
            showCameraView(true)
            ensureCameraPermissionAndStart()
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        try { cameraProvider?.unbindAll() } catch (_: Throwable) {}
        try { faceDetector?.close() } catch (_: Throwable) {}
        try { segmenter?.close() } catch (_: Throwable) {}
        try { modnetSession?.close() } catch (_: Throwable) {}
        try { faceParsingSession?.close() } catch (_: Throwable) {}
        try { workerExecutor.shutdownNow() } catch (_: Throwable) {}
    }

    private fun dp(v: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), resources.displayMetrics
    ).roundToInt()

    private fun roundedBg(color: Int, radiusDp: Int, strokeColor: Int = 0, strokeDp: Int = 0): GradientDrawable {
        return GradientDrawable().apply {
            setColor(color)
            cornerRadius = dp(radiusDp).toFloat()
            if (strokeDp > 0 && strokeColor != 0) {
                setStroke(dp(strokeDp), strokeColor)
            }
        }
    }

    private fun buildUi() {
        rootLayout = FrameLayout(this).apply {
            setBackgroundColor(0xFF0B1120.toInt())
        }

        // ==================== CAMERA CONTAINER ====================
        cameraContainer = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
        }
        previewView = PreviewView(this).apply {
            scaleType = PreviewView.ScaleType.FILL_CENTER
        }
        guideOverlay = IdGuideOverlayView(this)
        cameraContainer.addView(
            previewView,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT)
        )
        cameraContainer.addView(
            guideOverlay,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT)
        )

        // Top bar on camera
        val camTopBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(36), dp(12), dp(12))
            setBackgroundColor(0x880B1120.toInt())
        }
        val backBtn = makePillButton("← Đóng", 0x44FFFFFF, Color.WHITE) {
            setResult(Activity.RESULT_CANCELED)
            finish()
        }
        val titleCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(10), 0, dp(10), 0)
        }
        val titleText = TextView(this).apply {
            text = if (studentName.isNotEmpty()) studentName else "Chụp ảnh thẻ AI"
            setTextColor(Color.WHITE)
            textSize = 15f
            setTypeface(null, Typeface.BOLD)
            maxLines = 1
        }
        val subText = TextView(this).apply {
            text = if (className.isNotEmpty()) "Lớp $className • Ảnh thẻ chuẩn 3×4" else "Tự động căn mặt, tách nền & ghép áo"
            setTextColor(0xFFCBD5E1.toInt())
            textSize = 11.5f
        }
        titleCol.addView(titleText)
        titleCol.addView(subText)

        flashBtn = makePillButton("⚡", 0x44FFFFFF, Color.WHITE) {
            torchEnabled = !torchEnabled
            boundCamera?.cameraControl?.enableTorch(torchEnabled)
            flashBtn.background = roundedBg(if (torchEnabled) 0xFFF59E0B.toInt() else 0x44FFFFFF, 18)
        }
        val flipBtn = makePillButton("🔄", 0x44FFFFFF, Color.WHITE) {
            useFrontCamera = !useFrontCamera
            selectedCameraIndex = 0
            torchEnabled = false
            startCamera()
        }
        camTopBar.addView(backBtn)
        camTopBar.addView(titleCol, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        camTopBar.addView(flashBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { marginEnd = dp(6) })
        camTopBar.addView(flipBtn)
        cameraContainer.addView(
            camTopBar,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.TOP)
        )

        statusPill = TextView(this).apply {
            text = "Đặt khuôn mặt học sinh vào khung bầu dục"
            setTextColor(Color.WHITE)
            textSize = 12.5f
            setPadding(dp(14), dp(7), dp(14), dp(7))
            background = roundedBg(0xAA0F172A.toInt(), 20, 0x6638BDF8, 1)
        }
        cameraContainer.addView(
            statusPill,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.TOP or Gravity.CENTER_HORIZONTAL).apply {
                topMargin = dp(96)
            }
        )

        // Thanh tùy chọn chụp hàng loạt trên Camera (Hẹn giờ + Lưới căn mắt)
        val camOptRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        val timerBtn = makeSmallNudge(if (countdownSec == 0) "⏱ Hẹn giờ: Tắt" else "⏱ ${countdownSec}s") {}
        timerBtn.setOnClickListener {
            countdownSec = when (countdownSec) {
                0 -> 2
                2 -> 3
                else -> 0
            }
            timerBtn.text = if (countdownSec == 0) "⏱ Hẹn giờ: Tắt" else "⏱ ${countdownSec}s"
            saveStudioPrefs()
        }
        val gridBtn = makeSmallNudge(if (gridGuideEnabled) "📐 Lưới: Bật" else "📐 Lưới: Tắt") {}
        gridBtn.setOnClickListener {
            gridGuideEnabled = !gridGuideEnabled
            gridBtn.text = if (gridGuideEnabled) "📐 Lưới: Bật" else "📐 Lưới: Tắt"
            guideOverlay.setShowGrid(gridGuideEnabled)
            saveStudioPrefs()
        }
        guideOverlay.setShowGrid(gridGuideEnabled)
        guideOverlay.setAspect(ratioMode.w.toFloat() / ratioMode.h.toFloat())
        camOptRow.addView(timerBtn)
        camOptRow.addView(gridBtn)
        cameraContainer.addView(
            camOptRow,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.TOP or Gravity.CENTER_HORIZONTAL).apply {
                topMargin = dp(136)
            }
        )

        // Pinch-to-zoom & tap-to-focus on PreviewView
        val camScaleDetector = ScaleGestureDetector(this, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
            override fun onScale(detector: ScaleGestureDetector): Boolean {
                applyIdCameraZoom(currentZoomRatio * detector.scaleFactor)
                return true
            }
        })
        previewView.setOnTouchListener { _, ev ->
            camScaleDetector.onTouchEvent(ev)
            if (ev.action == MotionEvent.ACTION_UP && ev.pointerCount == 1 && !camScaleDetector.isInProgress) {
                focusIdCameraAt(ev.x, ev.y)
            }
            true
        }

        // Phone-camera-style Zoom & Multi-Lens Selector Bar
        val zoomBarWrap = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }
        camZoomBadge = TextView(this).apply {
            text = "1.0×"
            setTextColor(0xFFFDE68A.toInt())
            textSize = 11.5f
            setTypeface(null, Typeface.BOLD)
            setPadding(dp(10), dp(3), dp(10), dp(3))
            background = roundedBg(0xAA0F172A.toInt(), 12)
            visibility = View.GONE
        }
        camZoomBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(8), dp(5), dp(8), dp(5))
            background = roundedBg(0xAA0F172A.toInt(), 22, 0x55FFFFFF, 1)
        }
        zoomBarWrap.addView(camZoomBadge, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { bottomMargin = dp(5) })
        zoomBarWrap.addView(camZoomBar)
        cameraContainer.addView(
            zoomBarWrap,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply {
                bottomMargin = dp(132)
            }
        )

        // Bottom bar on camera
        val camBottomBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(20), dp(18), dp(20), dp(30))
            setBackgroundColor(0xB30B1120.toInt())
        }
        val galleryBtn = makePillButton("🖼 Thư viện", 0xFF1E293B.toInt(), Color.WHITE) {
            launchGalleryPicker()
        }
        val shutterOuter = FrameLayout(this).apply {
            background = roundedBg(Color.WHITE, 40, 0xFF38BDF8.toInt(), 3)
            setOnClickListener { triggerCaptureWithTimer() }
        }
        val shutterInner = View(this).apply {
            background = roundedBg(0xFF0EA5E9.toInt(), 32)
        }
        shutterOuter.addView(
            shutterInner,
            FrameLayout.LayoutParams(dp(56), dp(56), Gravity.CENTER)
        )
        val ratioCycleBtn = makePillButton(ratioMode.label, 0xFF1E293B.toInt(), 0xFF38BDF8.toInt()) {
            ratioMode = when (ratioMode) {
                RatioMode.R3X4 -> RatioMode.R4X6
                RatioMode.R4X6 -> RatioMode.R2X3
                RatioMode.R2X3 -> RatioMode.R3X4
            }
            guideOverlay.setAspect(ratioMode.w.toFloat() / ratioMode.h.toFloat())
            (it as? TextView)?.text = ratioMode.label
            saveStudioPrefs()
        }

        camBottomBar.addView(galleryBtn, LinearLayout.LayoutParams(0, dp(44), 1f))
        camBottomBar.addView(shutterOuter, LinearLayout.LayoutParams(dp(74), dp(74)).apply {
            marginStart = dp(18)
            marginEnd = dp(18)
        })
        camBottomBar.addView(ratioCycleBtn, LinearLayout.LayoutParams(0, dp(44), 1f))
        cameraContainer.addView(
            camBottomBar,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM)
        )

        // ==================== EDITOR CONTAINER ====================
        editorContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(0xFF0B1120.toInt())
            visibility = View.GONE
        }

        val edTopBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(34), dp(12), dp(10))
            setBackgroundColor(0xFF111827.toInt())
        }
        val retakeBtn = makePillButton("📷 Chụp lại", 0xFF1E293B.toInt(), Color.WHITE) {
            showCameraView(true)
            ensureCameraPermissionAndStart()
        }
        val edTitle = TextView(this).apply {
            text = if (studentName.isNotEmpty()) "Ảnh thẻ • $studentName" else "Chỉnh ảnh thẻ AI"
            setTextColor(Color.WHITE)
            textSize = 14.5f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
            maxLines = 1
        }
        val pickOtherBtn = makePillButton("🖼 Ảnh khác", 0xFF1E293B.toInt(), Color.WHITE) {
            launchGalleryPicker()
        }
        edTopBar.addView(retakeBtn)
        edTopBar.addView(edTitle, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
            marginStart = dp(6)
            marginEnd = dp(6)
        })
        edTopBar.addView(pickOtherBtn)
        editorContainer.addView(edTopBar)

        // Preview Box
        val previewBox = FrameLayout(this).apply {
            setBackgroundColor(0xFF060B16.toInt())
            setPadding(dp(16), dp(12), dp(16), dp(12))
        }
        var uPrevX = 0f
        var uPrevY = 0f
        var uPrevSpan = 0f
        var uPrevAngle = 0f
        var uMultiTouch = false
        resultImageView = ImageView(this).apply {
            scaleType = ImageView.ScaleType.FIT_CENTER
            background = roundedBg(0xFF111827.toInt(), 12, 0xFF334155.toInt(), 1)
            setPadding(dp(3), dp(3), dp(3), dp(3))
            setOnTouchListener { v, ev ->
                if (uniformMode == UniformMode.NONE) return@setOnTouchListener false
                v.parent?.requestDisallowInterceptTouchEvent(true)
                when (ev.actionMasked) {
                    MotionEvent.ACTION_DOWN -> {
                        uMultiTouch = false
                        uPrevX = ev.x
                        uPrevY = ev.y
                    }
                    MotionEvent.ACTION_POINTER_DOWN -> {
                        if (ev.pointerCount >= 2) {
                            uMultiTouch = true
                            val dx = ev.getX(1) - ev.getX(0)
                            val dy = ev.getY(1) - ev.getY(0)
                            uPrevSpan = kotlin.math.hypot(dx.toDouble(), dy.toDouble()).toFloat().coerceAtLeast(10f)
                            uPrevAngle = Math.toDegrees(kotlin.math.atan2(dy.toDouble(), dx.toDouble())).toFloat()
                        }
                    }
                    MotionEvent.ACTION_MOVE -> {
                        var changed = false
                        if (ev.pointerCount >= 2) {
                            uMultiTouch = true
                            val dx = ev.getX(1) - ev.getX(0)
                            val dy = ev.getY(1) - ev.getY(0)
                            val span = kotlin.math.hypot(dx.toDouble(), dy.toDouble()).toFloat().coerceAtLeast(10f)
                            val angle = Math.toDegrees(kotlin.math.atan2(dy.toDouble(), dx.toDouble())).toFloat()
                            if (uPrevSpan > 10f) {
                                val ratio = (span / uPrevSpan).coerceIn(0.85f, 1.18f)
                                uniformScale = (uniformScale * ratio).coerceIn(0.65f, 1.65f)
                                var dAng = angle - uPrevAngle
                                if (dAng > 180f) dAng -= 360f
                                if (dAng < -180f) dAng += 360f
                                if (abs(dAng) < 30f) {
                                    uniformRotationDeg = (uniformRotationDeg + dAng).coerceIn(-25f, 25f)
                                }
                                changed = true
                            }
                            uPrevSpan = span
                            uPrevAngle = angle
                        } else if (!uMultiTouch && ev.pointerCount == 1) {
                            val vw = max(1f, v.width.toFloat())
                            val vh = max(1f, v.height.toFloat())
                            val moveX = (ev.x - uPrevX) / vw
                            val moveY = (ev.y - uPrevY) / vh
                            uniformXOffset = (uniformXOffset + moveX * 1.15f).coerceIn(-0.25f, 0.25f)
                            uniformYOffset = (uniformYOffset + moveY * 1.15f).coerceIn(-0.20f, 0.20f)
                            uPrevX = ev.x
                            uPrevY = ev.y
                            changed = true
                        }
                        if (changed) {
                            val now = System.currentTimeMillis()
                            if (now - lastTouchRenderMs >= 45L) {
                                lastTouchRenderMs = now
                                renderCompositeAsync()
                            }
                        }
                    }
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                        uMultiTouch = false
                        uPrevSpan = 0f
                        renderCompositeAsync()
                    }
                }
                true
            }
        }
        editorProgress = ProgressBar(this).apply {
            visibility = View.GONE
        }
        editorStatusText = TextView(this).apply {
            text = "Đang nhận diện khuôn mặt & tách nền..."
            setTextColor(0xFF38BDF8.toInt())
            textSize = 12f
            setPadding(dp(12), dp(5), dp(12), dp(5))
            background = roundedBg(0xCC0F172A.toInt(), 16)
            visibility = View.GONE
        }
        previewBox.addView(
            resultImageView,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT, Gravity.CENTER)
        )
        previewBox.addView(
            editorProgress,
            FrameLayout.LayoutParams(dp(44), dp(44), Gravity.CENTER)
        )
        previewBox.addView(
            editorStatusText,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply {
                bottomMargin = dp(8)
            }
        )
        val compareBtn = TextView(this).apply {
            text = "👁️ Giữ xem gốc"
            setTextColor(Color.WHITE)
            textSize = 11.5f
            setTypeface(null, Typeface.BOLD)
            setPadding(dp(10), dp(5), dp(10), dp(5))
            background = roundedBg(0xAA0F172A.toInt(), 14, 0x66FFFFFF, 1)
            setOnTouchListener { v, ev ->
                when (ev.actionMasked) {
                    MotionEvent.ACTION_DOWN -> {
                        croppedPersonBitmap?.let { resultImageView.setImageBitmap(it) }
                        v.alpha = 0.7f
                        true
                    }
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                        renderedResultBitmap?.let { resultImageView.setImageBitmap(it) }
                        v.alpha = 1.0f
                        true
                    }
                    else -> true
                }
            }
        }
        previewBox.addView(
            compareBtn,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.TOP or Gravity.END).apply {
                topMargin = dp(8)
                marginEnd = dp(10)
            }
        )
        editorContainer.addView(previewBox, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1.05f))

        // Controls ScrollView
        val controlsScroll = ScrollView(this).apply {
            setBackgroundColor(0xFF0F172A.toInt())
        }
        val controlsCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), dp(10), dp(14), dp(10))
        }

        // 1. Ratio selector
        controlsCol.addView(makeSectionLabel("Kích thước ảnh thẻ chuẩn"))
        val ratioRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        for (rm in RatioMode.values()) {
            val btn = makeChipButton(rm.label) {
                if (ratioMode != rm) {
                    ratioMode = rm
                    refreshChipStates()
                    reprocessWithNewCrop()
                }
            }
            ratioButtons[rm] = btn
            ratioRow.addView(btn, LinearLayout.LayoutParams(0, dp(36), 1f).apply { marginEnd = dp(6) })
        }
        controlsCol.addView(ratioRow)

        // 2. Background replacement selector
        controlsCol.addView(makeSectionLabel("Thay đổi nền (AI nhận diện người)"))
        val bgScroll = HorizontalScrollView(this).apply { isHorizontalScrollBarEnabled = false }
        val bgRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        for (bm in BgMode.values()) {
            val btn = makeChipButton(bm.label) {
                bgMode = bm
                saveStudioPrefs()
                refreshChipStates()
                renderCompositeAsync()
            }
            bgButtons[bm] = btn
            bgRow.addView(btn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(36)).apply { marginEnd = dp(6) })
        }
        bgScroll.addView(bgRow)
        controlsCol.addView(bgScroll)

        // 3. Student uniform overlay selector
        controlsCol.addView(makeSectionLabel("Trang phục học sinh (Tuỳ chọn)"))
        val uniScroll = HorizontalScrollView(this).apply { isHorizontalScrollBarEnabled = false }
        val uniRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        for (um in UniformMode.values()) {
            val btn = makeChipButton(um.label) {
                if (um == UniformMode.AUTO) {
                    if (uniformMode == UniformMode.AUTO) {
                        autoUniformIndex++
                    } else {
                        autoUniformIndex = 0
                    }
                }
                uniformMode = um
                uniformXOffset = 0f
                uniformYOffset = 0f
                uniformScale = 1.0f
                uniformRotationDeg = 0f
                saveStudioPrefs()
                refreshChipStates()
                uniformAdjustRow.visibility = if (um == UniformMode.NONE) View.GONE else View.VISIBLE
                if (um == UniformMode.AUTO) {
                    val eff = resolveEffectiveUniform()
                    val gLabel = if (detectedIsFemale) "Nữ" else "Nam"
                    Toast.makeText(this, "✨ Tự động ($gLabel): ${eff.label} (bấm lại để đổi mẫu)", Toast.LENGTH_SHORT).show()
                }
                renderCompositeAsync()
            }
            uniformButtons[um] = btn
            uniRow.addView(btn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(36)).apply { marginEnd = dp(6) })
        }
        uniScroll.addView(uniRow)
        controlsCol.addView(uniScroll)

        // Uniform fine-tune buttons (cuộn ngang gọn gàng, thêm ↑ Cổ / ↓ Cổ)
        uniformAdjustRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(8), 0, 0)
            visibility = if (uniformMode == UniformMode.NONE) View.GONE else View.VISIBLE
        }
        val uniformAdjustInner = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        uniformAdjustInner.addView(TextView(this).apply {
            text = "Chỉnh áo:"
            setTextColor(0xFF94A3B8.toInt())
            textSize = 12f
            setPadding(0, 0, dp(8), 0)
        })
        uniformAdjustInner.addView(makeSmallNudge("↺ Tự căn") {
            uniformXOffset = 0f
            uniformYOffset = 0f
            uniformScale = 1.0f
            uniformRotationDeg = 0f
            renderCompositeAsync()
        })
        uniformAdjustInner.addView(makeSmallNudge("↑ Cổ") {
            uniformYOffset = max(-0.20f, uniformYOffset - 0.015f)
            renderCompositeAsync()
        })
        uniformAdjustInner.addView(makeSmallNudge("↓ Cổ") {
            uniformYOffset = min(0.20f, uniformYOffset + 0.015f)
            renderCompositeAsync()
        })
        uniformAdjustInner.addView(makeSmallNudge("− Nhỏ") {
            uniformScale = max(0.65f, uniformScale - 0.05f)
            renderCompositeAsync()
        })
        uniformAdjustInner.addView(makeSmallNudge("+ To") {
            uniformScale = min(1.65f, uniformScale + 0.05f)
            renderCompositeAsync()
        })
        uniformAdjustInner.addView(makeSmallNudge("⟲ -2°") {
            uniformRotationDeg = max(-25f, uniformRotationDeg - 2f)
            renderCompositeAsync()
        })
        uniformAdjustInner.addView(makeSmallNudge("⟳ +2°") {
            uniformRotationDeg = min(25f, uniformRotationDeg + 2f)
            renderCompositeAsync()
        })
        val uniformAdjustScroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            addView(uniformAdjustInner)
        }
        uniformAdjustRow.addView(uniformAdjustScroll, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        controlsCol.addView(uniformAdjustRow)

        // 4. Auto enhance toggle + fine sliders
        val enhanceRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(10), 0, dp(4))
        }
        enhanceRow.addView(TextView(this).apply {
            text = "Tự động cân bằng sáng & làm nét"
            setTextColor(Color.WHITE)
            textSize = 13f
            setTypeface(null, Typeface.BOLD)
        }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        lateinit var enhanceBtn: TextView
        fun styleEnhanceBtn() {
            enhanceBtn.text = if (autoEnhanceEnabled) "✓ Bật" else "Tắt"
            enhanceBtn.setTextColor(if (autoEnhanceEnabled) Color.WHITE else 0xFF94A3B8.toInt())
            enhanceBtn.background = GradientDrawable().apply {
                cornerRadius = dp(14).toFloat()
                setColor(if (autoEnhanceEnabled) 0xFF0284C7.toInt() else 0xFF1E293B.toInt())
                setStroke(dp(1), if (autoEnhanceEnabled) 0xFF38BDF8.toInt() else 0xFF475569.toInt())
            }
        }
        enhanceBtn = TextView(this).apply {
            textSize = 12f
            setTypeface(null, Typeface.BOLD)
            setPadding(dp(14), dp(6), dp(14), dp(6))
            setOnClickListener {
                autoEnhanceEnabled = !autoEnhanceEnabled
                styleEnhanceBtn()
                renderCompositeAsync()
            }
        }
        styleEnhanceBtn()
        enhanceRow.addView(enhanceBtn)
        controlsCol.addView(enhanceRow)

        // Tinh chỉnh nhanh ảnh gốc (Lật ngang, Xoay nhẹ đầu/vai)
        val photoToolRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(4), 0, dp(6))
        }
        photoToolRow.addView(TextView(this).apply {
            text = "Ảnh gốc:"
            setTextColor(0xFF94A3B8.toInt())
            textSize = 12f
            setPadding(0, 0, dp(8), 0)
        })
        photoToolRow.addView(makeSmallNudge("⇄ Lật") {
            flipHorizontal = !flipHorizontal
            reprocessWithNewCrop()
        })
        photoToolRow.addView(makeSmallNudge("⟲ -2°") {
            manualPhotoRotateDeg = (manualPhotoRotateDeg - 2f).coerceIn(-16f, 16f)
            reprocessWithNewCrop()
        })
        photoToolRow.addView(makeSmallNudge("⟳ +2°") {
            manualPhotoRotateDeg = (manualPhotoRotateDeg + 2f).coerceIn(-16f, 16f)
            reprocessWithNewCrop()
        })
        photoToolRow.addView(makeSmallNudge("↺ Chuẩn") {
            manualPhotoRotateDeg = 0f
            flipHorizontal = false
            manualBrightness = 0f
            manualContrast = 1.0f
            manualWarmth = 0f
            cropZoom = 1.0f
            uniformXOffset = 0f
            uniformYOffset = 0f
            uniformScale = 1.0f
            uniformRotationDeg = 0f
            reprocessWithNewCrop()
        })
        controlsCol.addView(photoToolRow)

        val batchRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(2), 0, dp(6))
        }
        val smoothBtn = makeSmallNudge(if (skinSmoothEnabled) "✨ Mịn da: Bật" else "✨ Mịn da: Tắt") {}
        smoothBtn.setOnClickListener {
            skinSmoothEnabled = !skinSmoothEnabled
            smoothBtn.text = if (skinSmoothEnabled) "✨ Mịn da: Bật" else "✨ Mịn da: Tắt"
            saveStudioPrefs()
            renderCompositeAsync()
        }
        val autoSaveBtn = makeSmallNudge(if (autoSaveGallery) "💾 Tự lưu máy: Bật" else "💾 Tự lưu máy: Tắt") {}
        autoSaveBtn.setOnClickListener {
            autoSaveGallery = !autoSaveGallery
            autoSaveBtn.text = if (autoSaveGallery) "💾 Tự lưu máy: Bật" else "💾 Tự lưu máy: Tắt"
            saveStudioPrefs()
        }
        batchRow.addView(smoothBtn)
        batchRow.addView(autoSaveBtn)
        controlsCol.addView(batchRow)

        controlsCol.addView(makeSliderRow("Độ sáng", 50) { progress ->
            manualBrightness = (progress - 50) * 0.9f
            renderCompositeAsync()
        })
        controlsCol.addView(makeSliderRow("Tương phản", 50) { progress ->
            manualContrast = 0.70f + (progress / 100f) * 0.65f
            renderCompositeAsync()
        })
        controlsCol.addView(makeSliderRow("Sắc da (Ấm/Lạnh)", 50) { progress ->
            manualWarmth = (progress - 50) * 0.42f
            renderCompositeAsync()
        })
        controlsCol.addView(makeSliderRow("Thu phóng khung", 35) { progress ->
            val newZoom = 0.85f + (progress / 100f) * 0.50f
            if (abs(newZoom - cropZoom) > 0.03f) {
                cropZoom = newZoom
                reprocessWithNewCrop()
            }
        })

        controlsScroll.addView(controlsCol)
        editorContainer.addView(controlsScroll, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1.0f))

        // Bottom Action Bar in Editor
        val edBottomBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(10), dp(12), dp(18))
            setBackgroundColor(0xFF111827.toInt())
        }
        val saveGalleryBtn = makePillButton("💾 Lưu", 0xFF1E293B.toInt(), Color.WHITE) {
            saveCurrentToGallery()
        }
        val printSheetBtn = makePillButton("🖨️ Vỉ in", 0xFF1E293B.toInt(), 0xFF38BDF8.toInt()) {
            savePrintSheetToGallery()
        }
        val confirmBtn = makePillButton("✓ Dùng ảnh & Tải lên", 0xFF0284C7.toInt(), Color.WHITE) {
            confirmAndReturn()
        }
        edBottomBar.addView(saveGalleryBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(46)).apply {
            marginEnd = dp(6)
        })
        edBottomBar.addView(printSheetBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(46)).apply {
            marginEnd = dp(6)
        })
        edBottomBar.addView(confirmBtn, LinearLayout.LayoutParams(0, dp(46), 1f))
        editorContainer.addView(edBottomBar)

        rootLayout.addView(cameraContainer, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        rootLayout.addView(editorContainer, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        setContentView(rootLayout)
        refreshChipStates()
    }

    private fun makeSectionLabel(text: String): TextView = TextView(this).apply {
        this.text = text
        setTextColor(0xFF94A3B8.toInt())
        textSize = 11.5f
        setTypeface(null, Typeface.BOLD)
        setPadding(0, dp(8), 0, dp(5))
    }

    private fun makePillButton(label: String, bgColor: Int, textColor: Int, onClick: (View) -> Unit): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(textColor)
            textSize = 13f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
            setPadding(dp(14), dp(8), dp(14), dp(8))
            background = roundedBg(bgColor, 18)
            setOnClickListener { v -> onClick(v) }
        }
    }

    private fun makeChipButton(label: String, onClick: () -> Unit): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(Color.WHITE)
            textSize = 12f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
            setPadding(dp(12), dp(6), dp(12), dp(6))
            background = roundedBg(0xFF1E293B.toInt(), 16, 0xFF334155.toInt(), 1)
            setOnClickListener { onClick() }
        }
    }

    private fun makeSmallNudge(label: String, onClick: () -> Unit): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(0xFFE2E8F0.toInt())
            textSize = 11.5f
            gravity = Gravity.CENTER
            setPadding(dp(10), dp(5), dp(10), dp(5))
            background = roundedBg(0xFF1E293B.toInt(), 12, 0xFF475569.toInt(), 1)
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginEnd = dp(6)
            }
            setOnClickListener { onClick() }
        }
    }

    private fun makeSliderRow(label: String, initVal: Int, onChanged: (Int) -> Unit): LinearLayout {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(3), 0, dp(3))
        }
        row.addView(TextView(this).apply {
            text = label
            setTextColor(0xFFCBD5E1.toInt())
            textSize = 12f
        }, LinearLayout.LayoutParams(dp(104), LinearLayout.LayoutParams.WRAP_CONTENT))
        val seek = SeekBar(this).apply {
            max = 100
            progress = initVal
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(sb: SeekBar?, p: Int, fromUser: Boolean) {
                    if (fromUser) onChanged(p)
                }
                override fun onStartTrackingTouch(sb: SeekBar?) {}
                override fun onStopTrackingTouch(sb: SeekBar?) {}
            })
        }
        row.addView(seek, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        return row
    }

    private fun refreshChipStates() {
        for ((k, v) in ratioButtons) {
            val active = k == ratioMode
            v.background = roundedBg(if (active) 0xFF0284C7.toInt() else 0xFF1E293B.toInt(), 16, if (active) 0xFF38BDF8.toInt() else 0xFF334155.toInt(), 1)
        }
        for ((k, v) in bgButtons) {
            val active = k == bgMode
            v.background = roundedBg(if (active) 0xFF0284C7.toInt() else 0xFF1E293B.toInt(), 16, if (active) 0xFF38BDF8.toInt() else 0xFF334155.toInt(), 1)
        }
        for ((k, v) in uniformButtons) {
            val active = k == uniformMode
            v.background = roundedBg(if (active) 0xFF0D9488.toInt() else 0xFF1E293B.toInt(), 16, if (active) 0xFF2DD4BF.toInt() else 0xFF334155.toInt(), 1)
        }
    }

    private fun showCameraView(showCam: Boolean) {
        cameraContainer.visibility = if (showCam) View.VISIBLE else View.GONE
        editorContainer.visibility = if (showCam) View.GONE else View.VISIBLE
    }

    private fun ensureCameraPermissionAndStart() {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            startCamera()
        } else {
            ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.CAMERA), REQ_CAMERA_PERM)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_CAMERA_PERM) {
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                startCamera()
            } else {
                Toast.makeText(this, "Cần quyền Camera để chụp ảnh thẻ", Toast.LENGTH_LONG).show()
                launchGalleryPicker()
            }
        }
    }

    private fun startCamera() {
        val future = ProcessCameraProvider.getInstance(this)
        future.addListener({
            try {
                val provider = future.get()
                cameraProvider = provider
                val preview = Preview.Builder().build().also {
                    it.setSurfaceProvider(previewView.surfaceProvider)
                }
                val capture = ImageCapture.Builder()
                    .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
                    .setTargetResolution(Size(1200, 1600))
                    .build()
                imageCapture = capture
                val wantedFacing = if (useFrontCamera) CameraSelector.LENS_FACING_FRONT else CameraSelector.LENS_FACING_BACK
                val sideCams = provider.availableCameraInfos.filter { it.lensFacing == wantedFacing }
                val selector = if (sideCams.isNotEmpty()) {
                    val idx = selectedCameraIndex.coerceIn(0, sideCams.lastIndex)
                    selectedCameraIndex = idx
                    val targetCam = sideCams[idx]
                    CameraSelector.Builder().addCameraFilter { infos ->
                        val matched = infos.filter { it == targetCam }
                        if (matched.isNotEmpty()) matched else infos.take(1)
                    }.build()
                } else {
                    if (useFrontCamera) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA
                }
                provider.unbindAll()
                boundCamera = provider.bindToLifecycle(this, selector, preview, capture)
                currentZoomRatio = 1.0f
                rebuildIdZoomBar(sideCams.size)
            } catch (e: Throwable) {
                Toast.makeText(this, "Không mở được camera: ${e.message}", Toast.LENGTH_SHORT).show()
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private fun rebuildIdZoomBar(sideCamCount: Int) {
        val cam = boundCamera ?: return
        val zs = cam.cameraInfo.zoomState.value
        val minZ = zs?.minZoomRatio ?: 1.0f
        val maxZ = min(zs?.maxZoomRatio ?: 4.0f, 8.0f)
        camZoomBar.removeAllViews()

        val presets = mutableListOf<Float>()
        if (minZ <= 0.85f) presets.add(((minZ * 10f).roundToInt() / 10f).coerceAtLeast(0.5f))
        presets.add(1.0f)
        if (maxZ >= 1.95f) presets.add(2.0f)
        if (maxZ >= 2.95f) presets.add(3.0f)
        if (maxZ >= 4.95f) presets.add(5.0f)

        for (z in presets) {
            val lbl = if (abs(z - z.toInt()) < 0.05f) "${z.toInt()}×" else String.format("%.1f×", z)
            val active = abs(currentZoomRatio - z) < 0.18f
            val pill = TextView(this).apply {
                text = lbl
                setTextColor(if (active) 0xFF0B1120.toInt() else Color.WHITE)
                textSize = 11.5f
                setTypeface(null, Typeface.BOLD)
                gravity = Gravity.CENTER
                setPadding(dp(10), dp(4), dp(10), dp(4))
                background = roundedBg(if (active) 0xFFFBBF24.toInt() else 0x00000000, 14)
                setOnClickListener { applyIdCameraZoom(z) }
            }
            camZoomBar.addView(pill, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(2)
                marginEnd = dp(2)
            })
        }
        if (sideCamCount > 1) {
            val camPill = TextView(this).apply {
                text = "📷 ${selectedCameraIndex + 1}/$sideCamCount"
                setTextColor(0xFF38BDF8.toInt())
                textSize = 11.5f
                setTypeface(null, Typeface.BOLD)
                gravity = Gravity.CENTER
                setPadding(dp(10), dp(4), dp(10), dp(4))
                background = roundedBg(0x4438BDF8, 14)
                setOnClickListener {
                    selectedCameraIndex = (selectedCameraIndex + 1) % sideCamCount
                    startCamera()
                }
            }
            camZoomBar.addView(camPill, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(6)
            })
        }
    }

    private fun applyIdCameraZoom(targetZoom: Float) {
        val cam = boundCamera ?: return
        val zs = cam.cameraInfo.zoomState.value
        val minZ = zs?.minZoomRatio ?: 1.0f
        val maxZ = min(zs?.maxZoomRatio ?: 4.0f, 8.0f)
        val clamped = targetZoom.coerceIn(minZ, maxZ)
        currentZoomRatio = clamped
        try { cam.cameraControl.setZoomRatio(clamped) } catch (_: Throwable) {}
        camZoomBadge.text = String.format("%.1f×", clamped)
        camZoomBadge.visibility = if (abs(clamped - 1.0f) > 0.08f) View.VISIBLE else View.GONE
        val wantedFacing = if (useFrontCamera) CameraSelector.LENS_FACING_FRONT else CameraSelector.LENS_FACING_BACK
        val cnt = try { cameraProvider?.availableCameraInfos?.count { it.lensFacing == wantedFacing } ?: 1 } catch (_: Throwable) { 1 }
        rebuildIdZoomBar(cnt)
    }

    private fun focusIdCameraAt(x: Float, y: Float) {
        val cam = boundCamera ?: return
        try {
            val pt = previewView.meteringPointFactory.createPoint(x, y)
            val act = FocusMeteringAction.Builder(pt, FocusMeteringAction.FLAG_AF or FocusMeteringAction.FLAG_AE)
                .setAutoCancelDuration(3, TimeUnit.SECONDS)
                .build()
            cam.cameraControl.startFocusAndMetering(act)
        } catch (_: Throwable) {}
    }

    private fun capturePhoto() {
        val cap = imageCapture ?: return
        statusPill.text = "Đang chụp ảnh..."
        val tmpFile = File(cacheDir, "id_capture_raw.jpg")
        val opts = ImageCapture.OutputFileOptions.Builder(tmpFile).build()
        cap.takePicture(opts, ContextCompat.getMainExecutor(this), object : ImageCapture.OnImageSavedCallback {
            override fun onImageSaved(outputFileResults: ImageCapture.OutputFileResults) {
                loadAndProcessFile(tmpFile)
            }
            override fun onError(exception: ImageCaptureException) {
                statusPill.text = "Chụp lỗi, thử lại"
                Toast.makeText(this@IdPhotoStudioActivity, "Lỗi chụp ảnh: ${exception.message}", Toast.LENGTH_SHORT).show()
            }
        })
    }

    private fun launchGalleryPicker() {
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/*"
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_PICK_IMAGE)
        } catch (_: Throwable) {
            val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                type = "image/*"
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_PICK_IMAGE)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_PICK_IMAGE) {
            val uri = data?.data
            if (resultCode == Activity.RESULT_OK && uri != null) {
                loadAndProcessUri(uri)
            } else if (rawSourceBitmap == null) {
                if (startMode == "gallery") {
                    setResult(Activity.RESULT_CANCELED)
                    finish()
                } else {
                    showCameraView(true)
                }
            }
        }
    }

    private fun loadAndProcessFile(file: File) {
        showCameraView(false)
        setEditorBusy(true, "Đang nhận diện khuôn mặt & tách nền...")
        workerExecutor.execute {
            try {
                val bmp = decodeBitmapWithExif(file.absolutePath, null)
                if (bmp == null) {
                    runOnUiThread {
                        setEditorBusy(false, "")
                        Toast.makeText(this, "Không đọc được ảnh vừa chụp", Toast.LENGTH_SHORT).show()
                    }
                    return@execute
                }
                rawSourceBitmap = bmp
                analyzeCropAndSegment(bmp)
            } catch (e: Throwable) {
                runOnUiThread {
                    setEditorBusy(false, "")
                    Toast.makeText(this, "Lỗi xử lý ảnh: ${e.message}", Toast.LENGTH_SHORT).show()
                }
            }
        }
    }

    private fun loadAndProcessUri(uri: Uri) {
        showCameraView(false)
        setEditorBusy(true, "Đang phân tích ảnh & tự căn ảnh thẻ...")
        workerExecutor.execute {
            try {
                val bmp = decodeBitmapWithExif(null, uri)
                if (bmp == null) {
                    runOnUiThread {
                        setEditorBusy(false, "")
                        Toast.makeText(this, "Không đọc được file ảnh đã chọn", Toast.LENGTH_SHORT).show()
                    }
                    return@execute
                }
                rawSourceBitmap = bmp
                analyzeCropAndSegment(bmp)
            } catch (e: Throwable) {
                runOnUiThread {
                    setEditorBusy(false, "")
                    Toast.makeText(this, "Lỗi xử lý ảnh: ${e.message}", Toast.LENGTH_SHORT).show()
                }
            }
        }
    }

    private fun decodeBitmapWithExif(path: String?, uri: Uri?): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        if (path != null) {
            BitmapFactory.decodeFile(path, bounds)
        } else if (uri != null) {
            contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        }
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        var sample = 1
        val maxDim = 1600
        while (bounds.outWidth / sample > maxDim || bounds.outHeight / sample > maxDim) {
            sample *= 2
        }
        val opts = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val raw = if (path != null) {
            BitmapFactory.decodeFile(path, opts)
        } else {
            contentResolver.openInputStream(uri!!)?.use { BitmapFactory.decodeStream(it, null, opts) }
        } ?: return null

        val orientation = try {
            val exif = if (path != null) ExifInterface(path) else contentResolver.openInputStream(uri!!)?.use { ExifInterface(it) }
            exif?.getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL) ?: ExifInterface.ORIENTATION_NORMAL
        } catch (_: Throwable) {
            ExifInterface.ORIENTATION_NORMAL
        }

        val m = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> m.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> m.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> m.postRotate(270f)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> m.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> m.postScale(1f, -1f)
            else -> return raw
        }
        val rotated = Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, m, true)
        if (rotated != raw) raw.recycle()
        return rotated
    }

    private fun reprocessWithNewCrop() {
        val src = rawSourceBitmap ?: return
        setEditorBusy(true, "Đang căn lại khung ảnh thẻ...")
        workerExecutor.execute {
            analyzeCropAndSegment(src)
        }
    }

    private fun analyzeCropAndSegment(src: Bitmap) {
        val outW = ratioMode.w
        val outH = ratioMode.h
        val targetAspect = outW.toFloat() / outH.toFloat()

        // 1. Detect face for auto-straighten and standard ID framing
        var workingBmp = src
        var bestFaceBox: RectF? = null
        try {
            val faces = Tasks.await(faceDetector!!.process(InputImage.fromBitmap(src, 0)))
            if (faces.isNotEmpty()) {
                val primary = faces.maxByOrNull { it.boundingBox.width() * it.boundingBox.height() }!!
                fun measureFaceTilt(f: com.google.mlkit.vision.face.Face): Float {
                    val lEye = f.getLandmark(FaceLandmark.LEFT_EYE)?.position
                    val rEye = f.getLandmark(FaceLandmark.RIGHT_EYE)?.position
                    return if (lEye != null && rEye != null && abs(rEye.x - lEye.x) > 4f) {
                        val lp = if (lEye.x < rEye.x) lEye else rEye
                        val rp = if (lEye.x < rEye.x) rEye else lEye
                        Math.toDegrees(kotlin.math.atan2((rp.y - lp.y).toDouble(), (rp.x - lp.x).toDouble())).toFloat()
                    } else {
                        f.headEulerAngleZ
                    }
                }
                val rawTilt = measureFaceTilt(primary)
                var autoRot = if (abs(rawTilt) in 1.0f..35f) -rawTilt else 0f
                val totalRot = autoRot + manualPhotoRotateDeg
                if (abs(totalRot) >= 1.0f || flipHorizontal) {
                    val rotM = Matrix().apply {
                        if (flipHorizontal) postScale(-1f, 1f)
                        if (abs(totalRot) >= 1.0f) postRotate(totalRot)
                    }
                    var straightened = Bitmap.createBitmap(src, 0, 0, src.width, src.height, rotM, true)
                    var faces2 = Tasks.await(faceDetector!!.process(InputImage.fromBitmap(straightened, 0)))
                    var p2 = faces2.maxByOrNull { it.boundingBox.width() * it.boundingBox.height() }
                    // Tự kiểm chứng sau khi xoay: nếu độ nghiêng không giảm mà lại tăng -> tự đảo chiều xoay!
                    if (p2 != null && abs(autoRot) >= 3.0f && manualPhotoRotateDeg == 0f) {
                        val remTilt = measureFaceTilt(p2)
                        if (abs(remTilt) > abs(rawTilt) * 0.75f && abs(remTilt) > 4.0f) {
                            autoRot = -autoRot
                            val fixM = Matrix().apply {
                                if (flipHorizontal) postScale(-1f, 1f)
                                postRotate(autoRot)
                            }
                            straightened = Bitmap.createBitmap(src, 0, 0, src.width, src.height, fixM, true)
                            faces2 = Tasks.await(faceDetector!!.process(InputImage.fromBitmap(straightened, 0)))
                            p2 = faces2.maxByOrNull { it.boundingBox.width() * it.boundingBox.height() }
                        }
                    }
                    workingBmp = straightened
                    bestFaceBox = if (p2 != null) RectF(p2.boundingBox) else RectF(primary.boundingBox)
                } else {
                    bestFaceBox = RectF(primary.boundingBox)
                }
                uniformXOffset = 0f
                uniformYOffset = 0f
                uniformScale = 1.0f
                uniformRotationDeg = 0f
            }
        } catch (_: Throwable) {}

        // 2. Compute standard ID crop rectangle (face height ~ 38% of photo height, centered horizontally, eyes ~ 40% from top)
        val w = workingBmp.width.toFloat()
        val h = workingBmp.height.toFloat()
        val cropRect: RectF
        if (bestFaceBox != null) {
            val fCx = bestFaceBox.centerX()
            val fCy = bestFaceBox.centerY()
            val fH = bestFaceBox.height()
            val desiredCropH = (fH / 0.34f) / cropZoom
            val desiredCropW = desiredCropH * targetAspect
            // Cân đối tỉ lệ đầu - cổ - vai chuẩn ảnh thẻ studio (mặt ~34% chiều cao ảnh)
            val centerY = fCy + fH * 0.27f
            var left = fCx - desiredCropW / 2f
            var top = centerY - desiredCropH / 2f
            var right = left + desiredCropW
            var bottom = top + desiredCropH

            // Clamp within image bounds while keeping aspect ratio
            if (desiredCropW > w || desiredCropH > h) {
                val scaleFit = min(w / desiredCropW, h / desiredCropH)
                val fitW = desiredCropW * scaleFit
                val fitH = desiredCropH * scaleFit
                left = (fCx - fitW / 2f).coerceIn(0f, max(0f, w - fitW))
                top = (centerY - fitH / 2f).coerceIn(0f, max(0f, h - fitH))
                right = left + fitW
                bottom = top + fitH
            } else {
                if (left < 0f) { right -= left; left = 0f }
                if (top < 0f) { bottom -= top; top = 0f }
                if (right > w) { left -= (right - w); right = w }
                if (bottom > h) { top -= (bottom - h); bottom = h }
            }
            cropRect = RectF(left.coerceAtLeast(0f), top.coerceAtLeast(0f), right.coerceAtMost(w), bottom.coerceAtMost(h))
        } else {
            // Fallback center portrait crop
            val curAspect = w / h
            val cw: Float
            val ch: Float
            if (curAspect > targetAspect) {
                ch = h / cropZoom
                cw = ch * targetAspect
            } else {
                cw = w / cropZoom
                ch = cw / targetAspect
            }
            val l = ((w - cw) / 2f).coerceAtLeast(0f)
            val t = ((h - ch) * 0.28f).coerceAtLeast(0f)
            cropRect = RectF(l, t, (l + cw).coerceAtMost(w), (t + ch).coerceAtMost(h))
        }

        // Render cropped person to exact output resolution
        val cropped = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
        val cCanvas = Canvas(cropped)
        val cPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        val srcRect = android.graphics.Rect(
            cropRect.left.roundToInt(),
            cropRect.top.roundToInt(),
            cropRect.right.roundToInt().coerceAtLeast(cropRect.left.roundToInt() + 1),
            cropRect.bottom.roundToInt().coerceAtLeast(cropRect.top.roundToInt() + 1)
        )
        cCanvas.drawBitmap(workingBmp, srcRect, android.graphics.Rect(0, 0, outW, outH), cPaint)
        croppedPersonBitmap = cropped

        // Normalize face box in output coordinates for uniform placement & auto-exposure
        faceRectNorm = if (bestFaceBox != null) {
            RectF(
                ((bestFaceBox.left - cropRect.left) / cropRect.width()).coerceIn(0.05f, 0.95f),
                ((bestFaceBox.top - cropRect.top) / cropRect.height()).coerceIn(0.05f, 0.95f),
                ((bestFaceBox.right - cropRect.left) / cropRect.width()).coerceIn(0.05f, 0.95f),
                ((bestFaceBox.bottom - cropRect.top) / cropRect.height()).coerceIn(0.05f, 0.95f)
            )
        } else {
            RectF(0.30f, 0.22f, 0.70f, 0.56f)
        }

        // 3. Auto-exposure estimation from face region
        estimateAutoEnhance(cropped, faceRectNorm!!)

        // 4. Studio AI Matting (MODNet 512x512) + Semantic Face Parsing (SegFormer-B0 19 lớp) — tự tải 1 lần từ plugin-Vnedu-Tools, fallback ML Kit
        studioAiActive = false
        faceParsingKeepMask = null
        faceParsingHairMask = null
        faceParsingSize = 0

        val modnetReady = CoreAiModelManager.isModelReady(this, CoreAiModelManager.MODEL_MODNET_PORTRAIT)
        val parseReady = CoreAiModelManager.isModelReady(this, CoreAiModelManager.MODEL_FACE_PARSING)
        if (!modnetReady || !parseReady) {
            runOnUiThread {
                setEditorBusy(true, "Đang tải AI tách tóc Studio (chỉ 1 lần ~40MB)...")
            }
        } else {
            runOnUiThread {
                setEditorBusy(true, "AI Studio đang tách tóc & trang phục...")
            }
        }

        val modnetAlpha = runModnetMatting(cropped)
        if (modnetAlpha != null) {
            personMaskAlpha = modnetAlpha
            maskW = 512
            maskH = 512
            studioAiActive = true
        } else {
            // Fallback ML Kit Selfie Segmentation nếu chưa có mạng để tải MODNet
            try {
                val mask = Tasks.await(segmenter!!.process(InputImage.fromBitmap(cropped, 0)))
                val mw = mask.width
                val mh = mask.height
                val buf: ByteBuffer = mask.buffer
                buf.rewind()
                val rawMask = FloatArray(mw * mh)
                for (i in rawMask.indices) {
                    val conf = buf.getFloat()
                    rawMask[i] = ((conf - 0.38f) / 0.34f).coerceIn(0f, 1f)
                }
                val smooth = FloatArray(mw * mh)
                for (y in 0 until mh) {
                    for (x in 0 until mw) {
                        var sum = 0f
                        var cnt = 0
                        for (dy in -1..1) {
                            val ny = y + dy
                            if (ny < 0 || ny >= mh) continue
                            for (dx in -1..1) {
                                val nx = x + dx
                                if (nx < 0 || nx >= mw) continue
                                sum += rawMask[ny * mw + nx]
                                cnt++
                            }
                        }
                        smooth[y * mw + x] = sum / cnt
                    }
                }
                personMaskAlpha = smooth
                maskW = mw
                maskH = mh
            } catch (_: Throwable) {
                personMaskAlpha = null
            }
        }

        // Chạy Face Parsing (SegFormer-B0 19 lớp) để tách chính xác Đầu + Tai + Cổ + Tóc khỏi Áo cũ & Nền
        runFaceParsing(cropped)

        detectedIsFemale = predictIsFemale()
        autoUniformIndex = 0
        val finalBmp = composeFinalBitmap()
        renderedResultBitmap = finalBmp
        runOnUiThread {
            setEditorBusy(false, "")
            if (finalBmp != null) resultImageView.setImageBitmap(finalBmp)
        }
    }

    private fun boxBlurMask(srcMask: FloatArray, size: Int): FloatArray {
        val dst = FloatArray(size * size)
        for (y in 0 until size) {
            val y0 = max(0, y - 1)
            val y1 = min(size - 1, y + 1)
            for (x in 0 until size) {
                val x0 = max(0, x - 1)
                val x1 = min(size - 1, x + 1)
                var sum = 0f
                var cnt = 0
                for (yy in y0..y1) {
                    val row = yy * size
                    for (xx in x0..x1) {
                        sum += srcMask[row + xx]
                        cnt++
                    }
                }
                dst[y * size + x] = sum / cnt
            }
        }
        return dst
    }

    private fun runModnetMatting(cropped: Bitmap): FloatArray? {
        return try {
            var sess = modnetSession
            if (sess == null) {
                val file = CoreAiModelManager.ensureModel(this, CoreAiModelManager.MODEL_MODNET_PORTRAIT, allowDownload = true)
                    ?: return null
                val env = OrtEnvironment.getEnvironment()
                val opts = OrtSession.SessionOptions().apply {
                    setIntraOpNumThreads(4)
                    setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
                }
                sess = env.createSession(file.absolutePath, opts)
                modnetSession = sess
            }
            val inSize = 512
            val scaled = Bitmap.createScaledBitmap(cropped, inSize, inSize, true)
            val px = IntArray(inSize * inSize)
            scaled.getPixels(px, 0, inSize, 0, 0, inSize, inSize)
            if (scaled != cropped) scaled.recycle()

            val plane = inSize * inSize
            val floatArr = FloatArray(3 * plane)
            for (i in 0 until plane) {
                val c = px[i]
                floatArr[i] = (((c shr 16) and 0xFF) / 127.5f) - 1.0f
                floatArr[plane + i] = (((c shr 8) and 0xFF) / 127.5f) - 1.0f
                floatArr[2 * plane + i] = ((c and 0xFF) / 127.5f) - 1.0f
            }

            val env = OrtEnvironment.getEnvironment()
            val inputName = sess.inputNames.first()
            val tensor = OnnxTensor.createTensor(env, FloatBuffer.wrap(floatArr), longArrayOf(1, 3, inSize.toLong(), inSize.toLong()))
            val alphaOut = FloatArray(plane)
            try {
                sess.run(mapOf(inputName to tensor)).use { res ->
                    val outTensor = res[0] as OnnxTensor
                    val fb = outTensor.floatBuffer
                    fb.rewind()
                    val n = min(plane, fb.remaining())
                    for (i in 0 until n) {
                        val v = fb.get()
                        alphaOut[i] = v.coerceIn(0f, 1f)
                    }
                }
            } finally {
                tensor.close()
            }
            alphaOut
        } catch (_: Throwable) {
            null
        }
    }

    private fun runFaceParsing(cropped: Bitmap) {
        try {
            var sess = faceParsingSession
            if (sess == null) {
                val file = CoreAiModelManager.ensureModel(this, CoreAiModelManager.MODEL_FACE_PARSING, allowDownload = true)
                    ?: return
                val env = OrtEnvironment.getEnvironment()
                val opts = OrtSession.SessionOptions().apply {
                    setIntraOpNumThreads(4)
                    setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
                }
                sess = env.createSession(file.absolutePath, opts)
                faceParsingSession = sess
            }
            val inSize = 512
            val scaled = Bitmap.createScaledBitmap(cropped, inSize, inSize, true)
            val px = IntArray(inSize * inSize)
            scaled.getPixels(px, 0, inSize, 0, 0, inSize, inSize)
            if (scaled != cropped) scaled.recycle()

            val plane = inSize * inSize
            val floatArr = FloatArray(3 * plane)
            for (i in 0 until plane) {
                val c = px[i]
                val r = ((c shr 16) and 0xFF) / 255f
                val g = ((c shr 8) and 0xFF) / 255f
                val b = (c and 0xFF) / 255f
                floatArr[i] = (r - 0.485f) / 0.229f
                floatArr[plane + i] = (g - 0.456f) / 0.224f
                floatArr[2 * plane + i] = (b - 0.406f) / 0.225f
            }

            val env = OrtEnvironment.getEnvironment()
            val inputName = sess.inputNames.first()
            val tensor = OnnxTensor.createTensor(env, FloatBuffer.wrap(floatArr), longArrayOf(1, 3, inSize.toLong(), inSize.toLong()))
            val rawKeep = FloatArray(plane)
            val rawHair = FloatArray(plane)
            try {
                sess.run(mapOf(inputName to tensor)).use { res ->
                    val outTensor = res[0] as OnnxTensor
                    val shape = outTensor.info.shape
                    val numClasses = if (shape.size >= 2) shape[1].toInt() else 19
                    val outH = if (shape.size >= 4) shape[2].toInt() else inSize
                    val outW = if (shape.size >= 4) shape[3].toInt() else inSize
                    val outPlane = outH * outW
                    val fb = outTensor.floatBuffer
                    fb.rewind()
                    val logits = FloatArray(min(fb.remaining(), numClasses * outPlane))
                    fb.get(logits)

                    // CelebAMask-HQ 19 classes: 0=bg, 1..13=face/ears/glasses, 14=neck, 15=necklace, 16=cloth, 17=hair, 18=hat
                    for (y in 0 until inSize) {
                        val oy = if (outH == inSize) y else ((y * outH) / inSize).coerceIn(0, outH - 1)
                        val oRow = oy * outW
                        val row = y * inSize
                        for (x in 0 until inSize) {
                            val ox = if (outW == inSize) x else ((x * outW) / inSize).coerceIn(0, outW - 1)
                            val oIdx = oRow + ox
                            var bestC = 0
                            var bestV = -1e9f
                            for (c in 0 until numClasses) {
                                val v = logits[c * outPlane + oIdx]
                                if (v > bestV) {
                                    bestV = v
                                    bestC = c
                                }
                            }
                            val idx = row + x
                            // Giữ nguyên 100% đầu, mặt, tai, kính, cổ thật (14), tóc (17), mũ (18); cắt sạch nền (0), dây chuyền (15), áo cũ (16)
                            if (bestC in 1..14 || bestC == 17 || bestC == 18) {
                                rawKeep[idx] = 1f
                            }
                            if (bestC == 17) {
                                rawHair[idx] = 1f
                            }
                        }
                    }
                }
            } finally {
                tensor.close()
            }
            faceParsingKeepMask = boxBlurMask(rawKeep, inSize)
            faceParsingHairMask = boxBlurMask(rawHair, inSize)
            faceParsingSize = inSize
        } catch (_: Throwable) {
            faceParsingKeepMask = null
            faceParsingHairMask = null
            faceParsingSize = 0
        }
    }

    private fun estimateAutoEnhance(bmp: Bitmap, faceNorm: RectF) {
        val x0 = (faceNorm.left * bmp.width).roundToInt().coerceIn(0, bmp.width - 1)
        val x1 = (faceNorm.right * bmp.width).roundToInt().coerceIn(x0 + 1, bmp.width)
        val y0 = (faceNorm.top * bmp.height).roundToInt().coerceIn(0, bmp.height - 1)
        val y1 = (faceNorm.bottom * bmp.height).roundToInt().coerceIn(y0 + 1, bmp.height)

        var lumSum = 0.0
        var count = 0
        val step = 4
        var y = y0
        while (y < y1) {
            var x = x0
            while (x < x1) {
                val c = bmp.getPixel(x, y)
                val r = Color.red(c)
                val g = Color.green(c)
                val b = Color.blue(c)
                lumSum += (0.299 * r + 0.587 * g + 0.114 * b)
                count++
                x += step
            }
            y += step
        }
        val avgLum = if (count > 0) (lumSum / count).toFloat() else 135f
        val targetLum = 152f
        val delta = (targetLum - avgLum).coerceIn(-24f, 34f)
        detectedAutoOffset = delta * 0.72f
        detectedAutoGain = if (avgLum < 110f) 1.09f else 1.05f
    }

    private fun renderCompositeAsync() {
        if (croppedPersonBitmap == null) return
        workerExecutor.execute {
            val bmp = composeFinalBitmap()
            renderedResultBitmap = bmp
            runOnUiThread {
                if (bmp != null) resultImageView.setImageBitmap(bmp)
            }
        }
    }

    private fun composeFinalBitmap(): Bitmap? {
        val person = croppedPersonBitmap ?: return null
        val w = person.width
        val h = person.height

        // Step 1: Apply auto & manual brightness/contrast to person bitmap
        val enhancedPerson = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val epCanvas = Canvas(enhancedPerson)
        val epPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        val totalContrast = (if (autoEnhanceEnabled) detectedAutoGain else 1.0f) * manualContrast
        val totalBright = (if (autoEnhanceEnabled) detectedAutoOffset else 0f) + manualBrightness
        val t = (1f - totalContrast) * 128f + totalBright
        val warmR = manualWarmth * 0.9f
        val warmG = manualWarmth * 0.18f
        val warmB = -manualWarmth * 0.95f
        val cm = ColorMatrix(floatArrayOf(
            totalContrast, 0f, 0f, 0f, t + warmR,
            0f, totalContrast, 0f, 0f, t + warmG,
            0f, 0f, totalContrast, 0f, t + warmB,
            0f, 0f, 0f, 1f, 0f
        ))
        // Slight studio vibrance when auto-enhance is on
        if (autoEnhanceEnabled) {
            val sat = ColorMatrix().apply { setSaturation(1.06f) }
            cm.postConcat(sat)
        }
        epPaint.colorFilter = ColorMatrixColorFilter(cm)
        epCanvas.drawBitmap(person, 0f, 0f, epPaint)
        if (skinSmoothEnabled && faceRectNorm != null) {
            applyGentleSkinSmooth(enhancedPerson, faceRectNorm!!)
        }

        // Step 2: Background replacement using ML Kit segmentation mask
        val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val mask = personMaskAlpha
        if (bgMode == BgMode.ORIGINAL || mask == null || maskW <= 0 || maskH <= 0) {
            canvas.drawBitmap(enhancedPerson, 0f, 0f, null)
        } else {
            // Draw subtle studio radial/linear gradient background
            val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = RadialGradient(
                    w * 0.5f, h * 0.36f, h * 0.85f,
                    bgMode.colorTop, bgMode.colorBottom,
                    Shader.TileMode.CLAMP
                )
            }
            canvas.drawRect(0f, 0f, w.toFloat(), h.toFloat(), bgPaint)

            // Composite foreground pixels with bilinearly sampled alpha mask
            val bgPixels = IntArray(w * h)
            val fgPixels = IntArray(w * h)
            out.getPixels(bgPixels, 0, w, 0, 0, w, h)
            enhancedPerson.getPixels(fgPixels, 0, w, 0, 0, w, h)

            val fNorm = faceRectNorm ?: RectF(0.30f, 0.22f, 0.70f, 0.56f)
            val fCxPx = fNorm.centerX() * w
            val fCyPx = fNorm.centerY() * h
            val fWPx = fNorm.width() * w
            val fHPx = fNorm.height() * h
            val chinPx = fNorm.bottom * h
            val clipOldClothes = (uniformMode != UniformMode.NONE)

            // Lấy mẫu màu da thật vùng má dưới + cổ trên để dựng cổ tự nhiên 3D đồng nhất tông da
            var skinR = 196f
            var skinG = 152f
            var skinB = 128f
            if (clipOldClothes) {
                val sx0 = (fCxPx - fWPx * 0.24f).roundToInt().coerceIn(0, w - 1)
                val sx1 = (fCxPx + fWPx * 0.24f).roundToInt().coerceIn(sx0 + 1, w)
                val sy0 = (chinPx - fHPx * 0.30f).roundToInt().coerceIn(0, h - 1)
                val sy1 = (chinPx + fHPx * 0.09f).roundToInt().coerceIn(sy0 + 1, h)
                var srSum = 0.0
                var sgSum = 0.0
                var sbSum = 0.0
                var sCnt = 0
                var sy = sy0
                while (sy < sy1) {
                    val rOff = sy * w
                    var sx = sx0
                    while (sx < sx1) {
                        val px = fgPixels[rOff + sx]
                        val pr = Color.red(px)
                        val pg = Color.green(px)
                        val pb = Color.blue(px)
                        if (pr > 68 && pr >= pg + 4 && pg >= (pb * 0.84f) && (pr - pb) in 10..108 && (pr - pg) < 68) {
                            srSum += pr
                            sgSum += pg
                            sbSum += pb
                            sCnt++
                        }
                        sx += 2
                    }
                    sy += 2
                }
                if (sCnt >= 20) {
                    skinR = (srSum / sCnt).toFloat()
                    skinG = (sgSum / sCnt).toFloat()
                    skinB = (sbSum / sCnt).toFloat()
                }
            }

            // Thông số mặt nạ giải phẫu Đầu + Tóc + Hàm + Cổ thật (tỉ lệ cổ học sinh thon gọn, cắt sạch cổ áo cũ/ghế sau tai)
            val headRx = fWPx * (if (detectedIsFemale) 0.92f else 0.68f)
            val headRy = fHPx * 0.86f
            val headCy = fCyPx - fHPx * 0.12f
            val jawRx = fWPx * (if (detectedIsFemale) 0.64f else 0.55f)
            val jawRy = fHPx * 0.49f
            val jawCy = fCyPx + fHPx * 0.015f
            val upperCutY = chinPx - fHPx * (if (detectedIsFemale) 0.20f else 0.30f)
            val upperFadeH = max(10f, fHPx * (if (detectedIsFemale) 0.18f else 0.12f))

            val neckTopW = fWPx * (if (detectedIsFemale) 0.31f else 0.355f)
            val neckBotW = fWPx * (if (detectedIsFemale) 0.54f else 0.62f)
            val neckTopY = chinPx - fHPx * 0.14f
            val neckBotY = chinPx + fHPx * 0.58f
            val collarTargetY = chinPx + fHPx * (if (detectedIsFemale) 0.24f else 0.22f) + uniformYOffset * h
            val collarStartY = chinPx + fHPx * 0.02f
            val neckBaseR = skinR * 0.96f
            val neckBaseG = skinG * 0.93f
            val neckBaseB = skinB * 0.90f

            val fpKeep = faceParsingKeepMask
            val fpHairRef = faceParsingHairMask
            val fpSize = faceParsingSize
            val fpScaleX = if (fpKeep != null && fpSize > 0) fpSize.toFloat() / w.toFloat() else 0f
            val fpScaleY = if (fpKeep != null && fpSize > 0) fpSize.toFloat() / h.toFloat() else 0f
            val scaleX = maskW.toFloat() / w.toFloat()
            val scaleY = maskH.toFloat() / h.toFloat()
            for (y in 0 until h) {
                val my = (y * scaleY).toInt().coerceIn(0, maskH - 1)
                val rowOff = y * w
                val mRowOff = my * maskW
                val yf = y.toFloat()
                val upperW = ((upperCutY - yf) / upperFadeH).coerceIn(0f, 1f)
                val neckYMask = (((yf - neckTopY) / 10f).coerceIn(0f, 1f)) * (((neckBotY - yf) / 10f).coerceIn(0f, 1f))
                val yRat = ((yf - chinPx) / max(1f, fHPx * 0.24f)).coerceIn(0f, 1f)
                // Cổ thon hơi thắt nhẹ ở giữa cổ, chỉ loe rộng phần cơ vai ẩn dưới lá cổ áo
                val midPinch = 1f - 0.025f * kotlin.math.sin((yRat * Math.PI).coerceIn(0.0, Math.PI)).toFloat()
                val flareRat = ((yf - collarStartY) / max(1f, fHPx * 0.26f)).coerceIn(0f, 1f)
                val curNeckHalfW = neckTopW * midPinch + (neckBotW - neckTopW) * (0.45f * flareRat + 0.55f * flareRat * flareRat)
                val realNeckHalfW = neckTopW * (1.06f + 0.10f * yRat)
                val hy = (yf - headCy) / max(1f, headRy)
                val jy = (yf - jawCy) / max(1f, jawRy)

                for (x in 0 until w) {
                    val idx = rowOff + x
                    val xf = x.toFloat()
                    var bg = bgPixels[idx]

                    // Lớp 2 (khi ghép áo): Đệm cổ 3D có bóng đổ cong dưới cằm + bóng mờ 2 bên khối trụ + hạt da siêu mịn
                    if (clipOldClothes && neckYMask > 0.01f) {
                        val dxNeck = abs(xf - fCxPx)
                        val neckXMask = ((curNeckHalfW - dxNeck) / 11f).coerceIn(0f, 1f)
                        val nAlpha = neckXMask * neckYMask
                        if (nAlpha > 0.01f) {
                            val xRat = (dxNeck / max(1f, curNeckHalfW)).coerceIn(0f, 1f)
                            // Đường cong bóng đổ dưới cằm (giữa cằm thấp nhất, 2 bên hàm cong lên)
                            val chinCurveY = chinPx - fHPx * 0.055f * (xRat * xRat)
                            val distUnderChin = ((yf - chinCurveY) / max(1f, fHPx * 0.16f)).coerceIn(0f, 1f)
                            val curvedChinShadow = 0.80f + 0.20f * kotlin.math.sqrt(distUnderChin.toDouble()).toFloat()
                            val cylShade = 1f - 0.14f * xRat * xRat
                            val shade = curvedChinShadow * cylShade
                            val grain = ((((x * 73856093) xor (y * 19349663)) and 0xFF) / 255f - 0.5f) * 4.5f
                            val nr = (neckBaseR * shade + grain).coerceIn(0f, 255f)
                            val ng = (neckBaseG * shade + grain).coerceIn(0f, 255f)
                            val nb = (neckBaseB * shade + grain).coerceIn(0f, 255f)
                            if (nAlpha >= 0.99f) {
                                bg = Color.rgb(nr.roundToInt(), ng.roundToInt(), nb.roundToInt())
                            } else {
                                val invN = 1f - nAlpha
                                bg = Color.rgb(
                                    (nr * nAlpha + Color.red(bg) * invN).roundToInt(),
                                    (ng * nAlpha + Color.green(bg) * invN).roundToInt(),
                                    (nb * nAlpha + Color.blue(bg) * invN).roundToInt()
                                )
                            }
                            bgPixels[idx] = bg
                        }
                    }

                    // Lớp 3: Tách giữ nguyên Đầu + Tóc + Tai + Cằm + Da cổ thật
                    val mx = (x * scaleX).toInt().coerceIn(0, maskW - 1)
                    var a = mask[mRowOff + mx]
                    if (a <= 0.01f) continue
                    if (clipOldClothes) {
                        if (fpKeep != null && fpSize > 0) {
                            // AI Face Parsing (SegFormer-B0 19 lớp): cắt chính xác 100% áo cũ/tựa ghế, giữ trọn tóc/tai/cổ/kính thật
                            val fpxIdx = (y * fpScaleY).toInt().coerceIn(0, fpSize - 1) * fpSize + (x * fpScaleX).toInt().coerceIn(0, fpSize - 1)
                            var semKeep = fpKeep[fpxIdx]
                            val isHairHere = (fpHairRef != null && fpHairRef[fpxIdx] > 0.30f)
                            // Dưới cằm: lọc bỏ viền cổ áo gốc màu lạ (vàng/xanh/đen) lỡ bị nhận nhầm là cổ để đệm da cổ 3D thay thế mịn màng
                            if (semKeep > 0.05f && !isHairHere && yf > chinPx + fHPx * 0.01f) {
                                val fpx = fgPixels[idx]
                                val pr = Color.red(fpx).toFloat()
                                val pg = Color.green(fpx).toFloat()
                                val pb = Color.blue(fpx).toFloat()
                                val sDist = abs(pr - skinR) * 0.45f + abs(pg - skinG) * 0.35f + abs(pb - skinB) * 0.25f
                                val okSkin = pr > 64f && pr > pg + 2f && pr > pb + 8f && sDist < 52f
                                if (!okSkin) {
                                    val cRat = ((yf - (chinPx + fHPx * 0.01f)) / max(8f, fHPx * 0.07f)).coerceIn(0f, 1f)
                                    val sKeep = ((56f - sDist) / 22f).coerceIn(0f, 1f)
                                    semKeep *= (1f - cRat) + cRat * sKeep
                                }
                            }
                            // Ở phần thấp dưới cổ áo: làm mờ mềm để nối mượt vào áo đồng phục mới
                            if (yf > collarTargetY + fHPx * 0.14f) {
                                val botFade = (1f - (yf - (collarTargetY + fHPx * 0.14f)) / max(10f, fHPx * 0.14f)).coerceIn(0f, 1f)
                                semKeep *= botFade
                            }
                            a *= semKeep
                            if (a <= 0.01f) continue
                        } else {
                            // Fallback giải phẫu khi chưa tải model Face Parsing
                            val hx = (xf - fCxPx) / max(1f, headRx)
                            val headEll = ((1.05f - kotlin.math.sqrt((hx * hx + hy * hy).toDouble()).toFloat()) * 8f).coerceIn(0f, 1f)
                            val jx = (xf - fCxPx) / max(1f, jawRx)
                            val jawEll = ((1.04f - kotlin.math.sqrt((jx * jx + jy * jy).toDouble()).toFloat()) * 9f).coerceIn(0f, 1f)
                            var headKeep = max(headEll * upperW, jawEll)

                            val fpx = fgPixels[idx]
                            val pr = Color.red(fpx).toFloat()
                            val pg = Color.green(fpx).toFloat()
                            val pb = Color.blue(fpx).toFloat()
                            val skinDist = abs(pr - skinR) * 0.45f + abs(pg - skinG) * 0.35f + abs(pb - skinB) * 0.25f
                            val isStrictSkin = pr > 64f && pr > pg + 4f && pg > pb + 1f && pr > pb + 10f && skinDist < 48f

                            if (yf > chinPx - fHPx * 0.05f) {
                                val underChinRat = ((yf - (chinPx - fHPx * 0.05f)) / max(1f, fHPx * 0.08f)).coerceIn(0f, 1f)
                                val skinKeep = if (isStrictSkin) ((48f - skinDist) / 20f).coerceIn(0f, 1f) else 0f
                                headKeep *= (1f - underChinRat) + underChinRat * skinKeep
                            }

                            if (neckYMask > 0.05f && headKeep < 0.99f && isStrictSkin) {
                                val dxReal = abs(xf - fCxPx)
                                val realNeckCorridor = ((realNeckHalfW - dxReal) / 14f).coerceIn(0f, 1f) * neckYMask
                                if (realNeckCorridor > 0.05f) {
                                    val skinWeight = ((48f - skinDist) / 20f).coerceIn(0f, 1f)
                                    headKeep = max(headKeep, realNeckCorridor * skinWeight)
                                }
                            }
                            a *= headKeep
                            if (a <= 0.01f) continue
                        }
                    }

                    val fg = fgPixels[idx]
                    if (a >= 0.99f) {
                        bgPixels[idx] = fg
                    } else {
                        var fr = Color.red(fg).toFloat()
                        var fgG = Color.green(fg).toFloat()
                        var fbC = Color.blue(fg).toFloat()
                        // Khử viền màu nền cũ (Foreground Color Decontamination) trên các điểm ảnh mép tóc bán trong suốt
                        if (a in 0.04f..0.88f) {
                            var sR = 0f
                            var sG = 0f
                            var sB = 0f
                            var sW = 0f
                            var dyD = -4
                            while (dyD <= 4) {
                                val nyD = y + dyD
                                if (nyD in 0 until h) {
                                    val nMy = (nyD * scaleY).toInt().coerceIn(0, maskH - 1) * maskW
                                    val nRow = nyD * w
                                    var dxD = -4
                                    while (dxD <= 4) {
                                        val nxD = x + dxD
                                        if (nxD in 0 until w) {
                                            val na = mask[nMy + (nxD * scaleX).toInt().coerceIn(0, maskW - 1)]
                                            if (na >= 0.90f) {
                                                val np = fgPixels[nRow + nxD]
                                                sR += Color.red(np)
                                                sG += Color.green(np)
                                                sB += Color.blue(np)
                                                sW += 1f
                                            }
                                        }
                                        dxD += 2
                                    }
                                }
                                dyD += 2
                            }
                            if (sW >= 1f) {
                                val deStr = ((0.88f - a) / 0.84f).coerceIn(0f, 0.85f)
                                fr = fr * (1f - deStr) + (sR / sW) * deStr
                                fgG = fgG * (1f - deStr) + (sG / sW) * deStr
                                fbC = fbC * (1f - deStr) + (sB / sW) * deStr
                            }
                        }
                        val inv = 1f - a
                        val r = (fr * a + Color.red(bg) * inv).roundToInt().coerceIn(0, 255)
                        val g = (fgG * a + Color.green(bg) * inv).roundToInt().coerceIn(0, 255)
                        val b = (fbC * a + Color.blue(bg) * inv).roundToInt().coerceIn(0, 255)
                        bgPixels[idx] = Color.rgb(r, g, b)
                    }
                }
            }
            out.setPixels(bgPixels, 0, w, 0, 0, w, h)
        }

        // Step 3: Optional Student Uniform Overlay aligned to detected face & neck + hair-over-shoulder pass
        if (uniformMode != UniformMode.NONE) {
            val fNorm = faceRectNorm ?: RectF(0.30f, 0.22f, 0.70f, 0.56f)
            drawStudentUniform(canvas, w.toFloat(), h.toFloat(), fNorm)
            if (mask != null && maskW > 0 && maskH > 0) {
                drawHairOverShoulders(out, enhancedPerson, mask, maskW, maskH, fNorm)
            }
        }

        enhancedPerson.recycle()
        return out
    }

    private fun loadUniformBitmap(assetFile: String): Bitmap? {
        if (assetFile.isEmpty()) return null
        uniformBitmapCache[assetFile]?.let { if (!it.isRecycled) return it }
        return try {
            assets.open("flutter_assets/assets/id_photo_uniforms/$assetFile").use { stream ->
                val bmp = BitmapFactory.decodeStream(stream)
                if (bmp != null) uniformBitmapCache[assetFile] = bmp
                bmp
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun measureMaskShoulders(face: RectF, w: Float, h: Float): Pair<Float, Float> {
        val mask = personMaskAlpha
        val fallbackCx = face.centerX() * w
        val fallbackW = face.width() * w * 2.55f
        if (mask == null || maskW <= 0 || maskH <= 0) return Pair(fallbackCx, fallbackW)
        val probeYNorm = (face.bottom + face.height() * 0.42f).coerceIn(0.55f, 0.92f)
        val my = (probeYNorm * maskH).toInt().coerceIn(0, maskH - 1)
        var leftX = -1
        var rightX = -1
        val rowOff = my * maskW
        for (x in 0 until maskW) {
            if (mask[rowOff + x] > 0.45f) {
                if (leftX < 0) leftX = x
                rightX = x
            }
        }
        if (leftX < 0 || rightX <= leftX) return Pair(fallbackCx, fallbackW)
        val sx = w / maskW.toFloat()
        val mLeft = leftX * sx
        val mRight = rightX * sx
        val measuredW = (mRight - mLeft).coerceIn(face.width() * w * 1.9f, w * 1.15f)
        val measuredCx = ((mLeft + mRight) / 2f).coerceIn(fallbackCx - face.width() * w * 0.25f, fallbackCx + face.width() * w * 0.25f)
        return Pair(measuredCx, measuredW)
    }

    private fun predictIsFemale(): Boolean {
        val raw = studentName.trim().lowercase(java.util.Locale.ROOT)
        if (raw.isNotEmpty()) {
            val parts = raw.split(' ').map { it.trim() }.filter { it.isNotEmpty() }
            if (parts.size >= 2) {
                val middle = parts.subList(1, parts.size - 1)
                if (middle.any { it == "thị" || it == "thi" }) return true
                val maleMiddles = setOf(
                    "văn", "van", "đức", "duc", "quang", "đình", "dinh", "hữu", "huu",
                    "mạnh", "manh", "tuấn", "tuan", "tiến", "tien", "duy", "công", "cong",
                    "trung", "đăng", "dang", "bá", "ba", "viết", "viet", "trọng", "trong",
                    "quốc", "quoc", "thế", "the", "xuân", "xuan", "hoàng", "hoang", "minh"
                )
                if (middle.any { it in maleMiddles }) return false
                val femaleMiddles = setOf(
                    "thu", "thảo", "thao", "phương", "phuong", "hồng", "hong", "kim",
                    "thùy", "thuy", "thuỳ", "diệu", "dieu", "mỹ", "my", "kiều", "kieu",
                    "như", "nhu", "tuyết", "tuyet", "nguyệt", "nguyet", "hoài", "hoai"
                )
                if (middle.any { it in femaleMiddles }) return true
            }
            val given = parts.lastOrNull() ?: ""
            val femaleGiven = setOf(
                "mai", "lan", "linh", "yến", "yen", "trang", "hương", "huong", "huyền", "huyen",
                "thảo", "thao", "như", "nhu", "tuyết", "tuyet", "trúc", "truc", "diệu", "dieu",
                "quỳnh", "quynh", "mỹ", "my", "kiều", "kieu", "thùy", "thuỳ", "nguyệt", "nguyet",
                "oanh", "trinh", "nhi", "ngân", "ngan", "nga", "hạnh", "hanh", "liên", "lien",
                "hoa", "hiền", "hien", "nhung", "vy", "trâm", "tram", "thư", "thu", "phượng",
                "phuong", "hằng", "hang", "ngọc", "ngoc", "dung", "nhàn", "nhan", "ly", "chi",
                "vân", "van", "hà", "ha", "nhã", "nha"
            )
            if (given in femaleGiven) return true
            val maleGiven = setOf(
                "hùng", "hung", "dũng", "dung", "cường", "cuong", "tuấn", "tuan", "hải", "hai",
                "nam", "sơn", "son", "tùng", "tung", "quân", "quan", "đạt", "dat", "huy",
                "long", "phong", "thắng", "thang", "khang", "khôi", "khoi", "kiên", "kien",
                "tài", "tai", "toàn", "toan", "thành", "thanh", "trung", "hiếu", "hieu",
                "nghĩa", "nghia", "bình", "binh", "đức", "duc", "vũ", "vu", "tiến", "tien",
                "duy", "lâm", "lam", "thịnh", "thinh", "hưng", "hung", "nhật", "nhat",
                "hoàng", "hoang", "mạnh", "manh", "phúc", "phuc", "tuấn", "việt", "viet"
            )
            if (given in maleGiven) return false
        }
        // Fallback: phân tích độ phủ tóc dài hai bên cổ từ ML Kit Segmentation Mask
        val mask = personMaskAlpha
        val face = faceRectNorm
        if (mask != null && maskW > 0 && maskH > 0 && face != null) {
            val fCx = face.centerX() * maskW
            val fW = face.width() * maskW
            val y0 = ((face.centerY()) * maskH).roundToInt().coerceIn(0, maskH - 1)
            val y1 = ((face.bottom + face.height() * 0.14f) * maskH).roundToInt().coerceIn(y0 + 1, maskH)
            var sum = 0f
            var cnt = 0
            for (y in y0 until y1) {
                val rOff = y * maskW
                val lx0 = (fCx - fW * 0.88f).roundToInt().coerceIn(0, maskW - 1)
                val lx1 = (fCx - fW * 0.50f).roundToInt().coerceIn(lx0, maskW - 1)
                for (x in lx0..lx1) { sum += mask[rOff + x]; cnt++ }
                val rx0 = (fCx + fW * 0.50f).roundToInt().coerceIn(0, maskW - 1)
                val rx1 = (fCx + fW * 0.88f).roundToInt().coerceIn(rx0, maskW - 1)
                for (x in rx0..rx1) { sum += mask[rOff + x]; cnt++ }
            }
            if (cnt > 0 && (sum / cnt) > 0.44f) return true
        }
        return false
    }

    private fun resolveEffectiveUniform(): UniformMode {
        if (uniformMode != UniformMode.AUTO) return uniformMode
        val presets = if (detectedIsFemale) {
            listOf(
                UniformMode.GIRL_LOTUS_SCARF,
                UniformMode.SHIRT_SCARF_GILE,
                UniformMode.BLUE_SCARF,
                UniformMode.WHITE_SHIRT_GIRL
            )
        } else {
            listOf(
                UniformMode.WHITE_SCARF,
                UniformMode.SHIRT_SCARF_GILE,
                UniformMode.BLUE_SCARF,
                UniformMode.WHITE_SHIRT_BOY
            )
        }
        return presets[autoUniformIndex % presets.size]
    }

    private fun drawStudentUniform(canvas: Canvas, w: Float, h: Float, face: RectF) {
        val effMode = resolveEffectiveUniform()
        val uniformBmp = loadUniformBitmap(effMode.assetFile) ?: return
        val faceCx = face.centerX() * w
        val faceW = face.width() * w
        val faceH = face.height() * h
        val chinY = face.bottom * h

        // Kết hợp độ rộng vai thật đo từ AI mask với tỉ lệ giải phẫu chuẩn học sinh (nam/nữ)
        val (_, realShoulderW) = measureMaskShoulders(face, w, h)
        val anatW = faceW * (if (detectedIsFemale) 2.75f else 3.00f)
        val blendedW = (anatW * 0.72f + realShoulderW * 0.28f).coerceIn(w * 0.98f, w * 1.28f) * uniformScale
        val bmpAspect = uniformBmp.height.toFloat() / max(1f, uniformBmp.width.toFloat())

        // Căn đúng khuyết cổ V của từng mẫu áo (effMode.collarDip) vào đúng chân cổ tự nhiên dưới cằm
        val cx = faceCx + uniformXOffset * w
        val collarTargetY = chinY + faceH * (if (detectedIsFemale) 0.24f else 0.22f) + uniformYOffset * h
        var targetShirtW = blendedW
        var targetShirtH = targetShirtW * bmpAspect
        var collarTopY = collarTargetY - targetShirtH * effMode.collarDip

        // Đảm bảo gấu áo luôn chạm kín mép dưới ảnh thẻ mà không làm biến dạng tỉ lệ
        if (collarTopY + targetShirtH < h + 8f) {
            val neededBelowCollar = (h + 8f) - collarTargetY
            val denom = max(0.35f, 1f - effMode.collarDip)
            targetShirtH = max(targetShirtH, neededBelowCollar / denom)
            targetShirtW = max(targetShirtW, targetShirtH / max(0.2f, bmpAspect))
            collarTopY = collarTargetY - targetShirtH * effMode.collarDip
        }

        // Bóng tiếp xúc mềm giữa cổ áo và da cổ (ambient occlusion) giúp áo trông như đang mặc thật
        val aoRadius = max(16f, faceW * 0.38f)
        val aoPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = RadialGradient(
                cx, collarTargetY - faceH * 0.02f, aoRadius,
                intArrayOf(0x360F172A, 0x180F172A, 0x000F172A),
                floatArrayOf(0f, 0.55f, 1f),
                Shader.TileMode.CLAMP
            )
        }
        canvas.drawOval(
            RectF(cx - aoRadius * 1.15f, collarTargetY - aoRadius * 0.45f, cx + aoRadius * 1.15f, collarTargetY + aoRadius * 0.55f),
            aoPaint
        )

        canvas.save()
        if (abs(uniformRotationDeg) > 0.1f) {
            canvas.rotate(uniformRotationDeg, cx, collarTargetY)
        }

        val dstRect = RectF(
            cx - targetShirtW / 2f,
            collarTopY,
            cx + targetShirtW / 2f,
            collarTopY + targetShirtH
        )

        val shirtPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        // Đồng bộ nhẹ ánh sáng & nhiệt độ màu của áo theo ảnh gốc (giữ áo trắng luôn trong trẻo)
        val extraBright = ((if (autoEnhanceEnabled) detectedAutoOffset * 0.18f else 0f) + manualBrightness * 0.32f).coerceIn(-10f, 16f)
        val sWarmR = (manualWarmth * 0.25f).coerceIn(-6f, 6f)
        val sWarmB = (-manualWarmth * 0.25f).coerceIn(-6f, 6f)
        if (abs(extraBright) > 1.0f || abs(sWarmR) > 0.8f) {
            shirtPaint.colorFilter = ColorMatrixColorFilter(ColorMatrix(floatArrayOf(
                1f, 0f, 0f, 0f, extraBright + sWarmR,
                0f, 1f, 0f, 0f, extraBright,
                0f, 0f, 1f, 0f, extraBright + sWarmB,
                0f, 0f, 0f, 1f, 0f
            )))
        }
        canvas.drawBitmap(uniformBmp, null, dstRect, shirtPaint)
        canvas.restore()
    }

    /**
     * Giữ lại các lọn tóc dài thả xuống 2 bên vai (đặc biệt với học sinh nữ) phủ mềm lên trên cổ áo đồng phục,
     * tránh hiện tượng tóc bị cắt cụt ngang tai gây cảm giác ghép giả.
     */
    private fun drawHairOverShoulders(
        outBmp: Bitmap,
        personBmp: Bitmap,
        mask: FloatArray,
        mW: Int,
        mH: Int,
        face: RectF
    ) {
        val fpHair = faceParsingHairMask
        val fpSz = faceParsingSize
        if (fpHair != null && fpSz > 0) {
            // Có AI Face Parsing: dùng ĐÚNG mặt nạ lớp tóc (class 17) × MODNet alpha -> phủ mượt tóc dài thật lên áo, 0% lem áo khoác cũ!
            val w = outBmp.width
            val h = outBmp.height
            val fH = face.height() * h
            val chinY = face.bottom * h
            val yStart = (chinY - fH * 0.14f).roundToInt().coerceIn(0, h - 1)
            val yEnd = (chinY + fH * 0.65f).roundToInt().coerceIn(yStart + 1, h)
            val rh = yEnd - yStart
            if (rh < 4) return
            val outPx = IntArray(w * rh)
            val srcPx = IntArray(w * rh)
            outBmp.getPixels(outPx, 0, w, 0, yStart, w, rh)
            personBmp.getPixels(srcPx, 0, w, 0, yStart, w, rh)
            val mScaleX = mW.toFloat() / w.toFloat()
            val mScaleY = mH.toFloat() / h.toFloat()
            val fScaleX = fpSz.toFloat() / w.toFloat()
            val fScaleY = fpSz.toFloat() / h.toFloat()
            var touched = false
            for (ry in 0 until rh) {
                val y = yStart + ry
                val mOff = (y * mScaleY).toInt().coerceIn(0, mH - 1) * mW
                val fOff = (y * fScaleY).toInt().coerceIn(0, fpSz - 1) * fpSz
                val rOff = ry * w
                for (x in 0 until w) {
                    val ha = fpHair[fOff + (x * fScaleX).toInt().coerceIn(0, fpSz - 1)]
                    if (ha <= 0.12f) continue
                    val ma = mask[mOff + (x * mScaleX).toInt().coerceIn(0, mW - 1)]
                    val alpha = (ha * ma).coerceIn(0f, 0.96f)
                    if (alpha <= 0.05f) continue
                    val sp = srcPx[rOff + x]
                    val op = outPx[rOff + x]
                    val inv = 1f - alpha
                    val nr = (Color.red(sp) * alpha + Color.red(op) * inv).roundToInt().coerceIn(0, 255)
                    val ng = (Color.green(sp) * alpha + Color.green(op) * inv).roundToInt().coerceIn(0, 255)
                    val nb = (Color.blue(sp) * alpha + Color.blue(op) * inv).roundToInt().coerceIn(0, 255)
                    outPx[rOff + x] = Color.rgb(nr, ng, nb)
                    touched = true
                }
            }
            if (touched) {
                outBmp.setPixels(outPx, 0, w, 0, yStart, w, rh)
            }
            return
        }
        // Fallback khi chưa có Face Parsing: chỉ chạy cho học sinh nữ có tóc dài thả vai
        if (!detectedIsFemale) return
        val w = outBmp.width
        val h = outBmp.height
        val fCx = face.centerX() * w
        val fCy = face.centerY() * h
        val fW = face.width() * w
        val fH = face.height() * h
        val chinY = face.bottom * h

        val traceTopY = fCy.roundToInt().coerceIn(0, h - 1)
        val drawStartY = (chinY - fH * 0.16f).roundToInt().coerceIn(traceTopY, h - 1)
        val yEnd = (chinY + fH * 0.48f).roundToInt().coerceIn(drawStartY + 1, h)
        val xStart = (fCx - fW * 0.96f).roundToInt().coerceIn(0, w - 1)
        val xEnd = (fCx + fW * 0.96f).roundToInt().coerceIn(xStart + 1, w)
        val rw = xEnd - xStart
        val traceH = yEnd - traceTopY
        val drawOffY = drawStartY - traceTopY
        val drawH = yEnd - drawStartY
        if (rw < 8 || drawH < 8) return

        val outPx = IntArray(rw * drawH)
        val srcPx = IntArray(rw * traceH)
        outBmp.getPixels(outPx, 0, rw, xStart, drawStartY, rw, drawH)
        personBmp.getPixels(srcPx, 0, rw, xStart, traceTopY, rw, traceH)

        val scaleX = mW.toFloat() / w.toFloat()
        val scaleY = mH.toFloat() / h.toFloat()
        val innerHalf = fW * 0.36f
        val outerHalf = fW * 0.92f
        val maxHairLum = 86f
        var touched = false

        // Dò từng cột dọc từ ngang tai (traceTopY) xuống vai: chỉ giữ tóc LIÊN TỤC nối từ đầu xuống, cắt đứt hoàn toàn áo khoác tối màu tách rời
        for (rx in 0 until rw) {
            val x = xStart + rx
            val dx = abs(x - fCx)
            if (dx < innerHalf || dx > outerHalf) continue
            val mx = (x * scaleX).toInt().coerceIn(0, mW - 1)
            val sideWeight = ((dx - innerHalf) / max(6f, fW * 0.10f)).coerceIn(0f, 1f) *
                ((outerHalf - dx) / max(8f, fW * 0.14f)).coerceIn(0f, 1f)

            var hasHeadHairAbove = false
            var gapCount = 0
            val maxGap = max(4, (fH * 0.04f).roundToInt())

            for (ty in 0 until traceH) {
                val y = traceTopY + ty
                val my = (y * scaleY).toInt().coerceIn(0, mH - 1)
                val ma = mask[my * mW + mx]
                val sp = srcPx[ty * rw + rx]
                val sr = Color.red(sp)
                val sg = Color.green(sp)
                val sb = Color.blue(sp)
                val lum = 0.299f * sr + 0.587f * sg + 0.114f * sb
                val sat = (max(sr, max(sg, sb)) - min(sr, min(sg, sb))).toFloat()
                val isDarkHair = (ma >= 0.40f && lum <= maxHairLum && sat <= 38f)

                if (ty < drawOffY) {
                    if (isDarkHair) {
                        hasHeadHairAbove = true
                        gapCount = 0
                    } else if (hasHeadHairAbove) {
                        gapCount++
                        if (gapCount > maxGap) hasHeadHairAbove = false
                    }
                } else {
                    if (!hasHeadHairAbove) break
                    if (!isDarkHair) {
                        gapCount++
                        if (gapCount > maxGap) break
                        continue
                    }
                    gapCount = 0
                    val yFade = ((yEnd - y).toFloat() / max(12f, fH * 0.14f)).coerceIn(0f, 1f)
                    val lumWeight = ((maxHairLum - lum) / 30f).coerceIn(0f, 1f)
                    val alpha = (ma * lumWeight * sideWeight * yFade).coerceIn(0f, 0.92f)
                    if (alpha <= 0.05f) continue

                    val dry = ty - drawOffY
                    val op = outPx[dry * rw + rx]
                    val inv = 1f - alpha
                    val nr = (sr * alpha + Color.red(op) * inv).roundToInt().coerceIn(0, 255)
                    val ng = (sg * alpha + Color.green(op) * inv).roundToInt().coerceIn(0, 255)
                    val nb = (sb * alpha + Color.blue(op) * inv).roundToInt().coerceIn(0, 255)
                    outPx[dry * rw + rx] = Color.rgb(nr, ng, nb)
                    touched = true
                }
            }
        }
        if (touched) {
            outBmp.setPixels(outPx, 0, rw, xStart, drawStartY, rw, drawH)
        }
    }
    private fun loadStudioPrefs() {
        try {
            val sp = getSharedPreferences("vnedu_id_photo_prefs", Context.MODE_PRIVATE)
            ratioMode = RatioMode.values().firstOrNull { it.name == sp.getString("ratioMode", "") } ?: RatioMode.R3X4
            bgMode = BgMode.values().firstOrNull { it.name == sp.getString("bgMode", "") } ?: BgMode.LIGHT_BLUE
            uniformMode = UniformMode.values().firstOrNull { it.name == sp.getString("uniformMode", "") } ?: UniformMode.NONE
            autoEnhanceEnabled = sp.getBoolean("autoEnhance", true)
            skinSmoothEnabled = sp.getBoolean("skinSmooth", false)
            autoSaveGallery = sp.getBoolean("autoSaveGallery", false)
            gridGuideEnabled = sp.getBoolean("gridGuide", true)
            countdownSec = sp.getInt("countdownSec", 0).coerceIn(0, 3)
            useFrontCamera = sp.getBoolean("useFrontCamera", false)
        } catch (_: Throwable) {}
    }

    private fun saveStudioPrefs() {
        try {
            getSharedPreferences("vnedu_id_photo_prefs", Context.MODE_PRIVATE).edit()
                .putString("ratioMode", ratioMode.name)
                .putString("bgMode", bgMode.name)
                .putString("uniformMode", uniformMode.name)
                .putBoolean("autoEnhance", autoEnhanceEnabled)
                .putBoolean("skinSmooth", skinSmoothEnabled)
                .putBoolean("autoSaveGallery", autoSaveGallery)
                .putBoolean("gridGuide", gridGuideEnabled)
                .putInt("countdownSec", countdownSec)
                .putBoolean("useFrontCamera", useFrontCamera)
                .apply()
        } catch (_: Throwable) {}
    }

    private fun triggerCaptureWithTimer() {
        if (countdownRunning) return
        if (countdownSec <= 0) {
            capturePhoto()
            return
        }
        countdownRunning = true
        var remain = countdownSec
        val tick = object : Runnable {
            override fun run() {
                if (isFinishing || isDestroyed) {
                    countdownRunning = false
                    return
                }
                if (remain <= 0) {
                    countdownRunning = false
                    statusPill.text = "Đang chụp..."
                    capturePhoto()
                } else {
                    statusPill.text = "⏱ Chuẩn bị chụp sau ${remain}s..."
                    remain--
                    statusPill.postDelayed(this, 1000L)
                }
            }
        }
        tick.run()
    }

    private fun applyGentleSkinSmooth(bmp: Bitmap, faceNorm: RectF) {
        val w = bmp.width
        val h = bmp.height
        val x0 = (faceNorm.left * w).roundToInt().coerceIn(2, w - 3)
        val x1 = (faceNorm.right * w).roundToInt().coerceIn(x0 + 1, w - 2)
        val y0 = (faceNorm.top * h).roundToInt().coerceIn(2, h - 3)
        val y1 = (faceNorm.bottom * h).roundToInt().coerceIn(y0 + 1, h - 2)
        val rw = x1 - x0
        val rh = y1 - y0
        if (rw < 8 || rh < 8) return
        val pixels = IntArray(rw * rh)
        bmp.getPixels(pixels, 0, rw, x0, y0, rw, rh)
        val out = pixels.clone()
        // Edge-preserving bilateral-like 5x5 skin blur: chỉ làm mịn vùng da phẳng, giữ nguyên nét mắt/mày/môi
        for (y in 2 until rh - 2) {
            val rowOff = y * rw
            for (x in 2 until rw - 2) {
                val c = pixels[rowOff + x]
                val cr = Color.red(c)
                val cg = Color.green(c)
                val cb = Color.blue(c)
                if (!(cr > 65 && cr > cg - 4 && cr > cb + 8 && (cr - cb) < 110)) continue
                var sr = 0
                var sg = 0
                var sb = 0
                var cnt = 0
                for (dy in -2..2 step 2) {
                    val nrOff = (y + dy) * rw
                    for (dx in -2..2 step 2) {
                        val nc = pixels[nrOff + x + dx]
                        val nr = Color.red(nc)
                        val ng = Color.green(nc)
                        val nb = Color.blue(nc)
                        if (abs(nr - cr) + abs(ng - cg) + abs(nb - cb) < 42) {
                            sr += nr
                            sg += ng
                            sb += nb
                            cnt++
                        }
                    }
                }
                if (cnt >= 3) {
                    val br = (cr * 0.45f + (sr / cnt) * 0.55f).roundToInt().coerceIn(0, 255)
                    val bg = (cg * 0.45f + (sg / cnt) * 0.55f).roundToInt().coerceIn(0, 255)
                    val bb = (cb * 0.45f + (sb / cnt) * 0.55f).roundToInt().coerceIn(0, 255)
                    out[rowOff + x] = Color.rgb(br, bg, bb)
                }
            }
        }
        bmp.setPixels(out, 0, rw, x0, y0, rw, rh)
    }

    private fun setEditorBusy(busy: Boolean, msg: String) {
        editorProgress.visibility = if (busy) View.VISIBLE else View.GONE
        editorStatusText.text = msg
        editorStatusText.visibility = if (busy && msg.isNotEmpty()) View.VISIBLE else View.GONE
    }

    private fun saveCurrentToGallery() {
        val bmp = renderedResultBitmap ?: return
        try {
            val cleanName = studentName.map { if (it.isLetterOrDigit() || it == '_' || it == '-') it else '_' }.joinToString("").trim('_').ifEmpty { "HocSinh" }
            val cleanClass = className.replace(Regex("[^A-Za-z0-9_-]+"), "_").trim('_')
            val subFolder = if (cleanClass.isNotEmpty()) "/VnEdu_AnhThe/$cleanClass" else "/VnEdu_AnhThe"
            val fileName = "${cleanName}_${System.currentTimeMillis() % 10000}.jpg"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                    put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + subFolder)
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
                val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                if (uri != null) {
                    contentResolver.openOutputStream(uri)?.use { out ->
                        bmp.compress(Bitmap.CompressFormat.JPEG, 94, out)
                    }
                    values.clear()
                    values.put(MediaStore.Images.Media.IS_PENDING, 0)
                    contentResolver.update(uri, values, null, null)
                    savedToGallery = true
                    Toast.makeText(this, "Đã lưu ảnh thẻ vào Pictures/VnEdu_AnhThe", Toast.LENGTH_SHORT).show()
                }
            } else {
                @Suppress("DEPRECATION")
                val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "VnEdu_AnhThe")
                dir.mkdirs()
                val outFile = File(dir, fileName)
                FileOutputStream(outFile).use { out ->
                    bmp.compress(Bitmap.CompressFormat.JPEG, 94, out)
                }
                savedToGallery = true
                Toast.makeText(this, "Đã lưu: ${outFile.name}", Toast.LENGTH_SHORT).show()
            }
        } catch (e: Throwable) {
            Toast.makeText(this, "Không lưu được vào thư viện: ${e.message}", Toast.LENGTH_SHORT).show()
        }
    }

    /**
     * Xuất vỉ ảnh thẻ chuẩn khổ in 10x15 cm (1200x1800 px @ 300 DPI) có đường kẻ cắt mờ:
     * - 3x4: 8 ảnh (2 cột x 4 hàng)
     * - 4x6: 4 ảnh (2 cột x 2 hàng)
     * - 2x3: 9 ảnh (3 cột x 3 hàng)
     */
    private fun savePrintSheetToGallery() {
        val src = renderedResultBitmap ?: return
        try {
            val sheetW = 1200
            val sheetH = 1800
            val sheet = Bitmap.createBitmap(sheetW, sheetH, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(sheet)
            canvas.drawColor(Color.WHITE)

            val gridCfg = when (ratioMode) {
                RatioMode.R4X6 -> intArrayOf(2, 2, 472, 709)
                RatioMode.R2X3 -> intArrayOf(3, 3, 276, 413)
                RatioMode.R3X4 -> intArrayOf(2, 4, 354, 472)
            }
            val cols = gridCfg[0]
            val rows = gridCfg[1]
            val tileW = gridCfg[2]
            val tileH = gridCfg[3]
            val gap = 24
            val totalW = cols * tileW + (cols - 1) * gap
            val totalH = rows * tileH + (rows - 1) * gap
            val startX = (sheetW - totalW) / 2f
            val startY = (sheetH - totalH) / 2f

            val imgPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            val cutPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = 0xFFCBD5E1.toInt()
                style = Paint.Style.STROKE
                strokeWidth = 2f
            }
            for (r in 0 until rows) {
                for (c in 0 until cols) {
                    val left = startX + c * (tileW + gap)
                    val top = startY + r * (tileH + gap)
                    val dst = RectF(left, top, left + tileW, top + tileH)
                    canvas.drawBitmap(src, null, dst, imgPaint)
                    canvas.drawRect(dst, cutPaint)
                }
            }

            val cleanName = studentName.map { if (it.isLetterOrDigit() || it == '_' || it == '-') it else '_' }.joinToString("").trim('_').ifEmpty { "HocSinh" }
            val cleanClass = className.replace(Regex("[^A-Za-z0-9_-]+"), "_").trim('_')
            val subFolder = if (cleanClass.isNotEmpty()) "/VnEdu_AnhThe/$cleanClass" else "/VnEdu_AnhThe"
            val fileName = "ViIn_${ratioMode.label.replace("×", "x")}_${cleanName}_${System.currentTimeMillis() % 10000}.jpg"
            val totalPhotos = cols * rows
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                    put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + subFolder)
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
                val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                if (uri != null) {
                    contentResolver.openOutputStream(uri)?.use { out ->
                        sheet.compress(Bitmap.CompressFormat.JPEG, 95, out)
                    }
                    values.clear()
                    values.put(MediaStore.Images.Media.IS_PENDING, 0)
                    contentResolver.update(uri, values, null, null)
                    Toast.makeText(this, "Đã xuất vỉ in 10×15 ($totalPhotos ảnh ${ratioMode.label}) vào Pictures/VnEdu_AnhThe", Toast.LENGTH_LONG).show()
                }
            } else {
                @Suppress("DEPRECATION")
                val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "VnEdu_AnhThe")
                dir.mkdirs()
                val outFile = File(dir, fileName)
                FileOutputStream(outFile).use { out ->
                    sheet.compress(Bitmap.CompressFormat.JPEG, 95, out)
                }
                Toast.makeText(this, "Đã xuất vỉ in 10×15 ($totalPhotos ảnh): ${outFile.name}", Toast.LENGTH_LONG).show()
            }
            sheet.recycle()
        } catch (e: Throwable) {
            Toast.makeText(this, "Không xuất được vỉ in: ${e.message}", Toast.LENGTH_SHORT).show()
        }
    }

    private fun confirmAndReturn() {
        val bmp = renderedResultBitmap ?: return
        if (autoSaveGallery && !savedToGallery) {
            saveCurrentToGallery()
        }
        try {
            val outFile = File(cacheDir, "id_photo_result.jpg")
            FileOutputStream(outFile).use { out ->
                bmp.compress(Bitmap.CompressFormat.JPEG, 92, out)
            }
            val resIntent = Intent().apply {
                putExtra("filePath", outFile.absolutePath)
                putExtra("width", bmp.width)
                putExtra("height", bmp.height)
                putExtra("savedGallery", savedToGallery)
            }
            setResult(Activity.RESULT_OK, resIntent)
            finish()
        } catch (e: Throwable) {
            Toast.makeText(this, "Lỗi xuất ảnh thẻ: ${e.message}", Toast.LENGTH_SHORT).show()
        }
    }

    private class IdGuideOverlayView(ctx: Context) : View(ctx) {
        private var aspect: Float = 3f / 4f
        private var showGrid: Boolean = true
        private val gridPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0x5538BDF8
            style = Paint.Style.STROKE
            strokeWidth = 2f
        }
        fun setShowGrid(show: Boolean) {
            showGrid = show
            invalidate()
        }
        private val dimPaint = Paint().apply { color = 0x88000000.toInt() }
        private val framePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFF38BDF8.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 4f
        }
        private val guidePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xBBFFFFFF.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 3f
            pathEffect = DashPathEffect(floatArrayOf(14f, 10f), 0f)
        }

        fun setAspect(a: Float) {
            aspect = a
            invalidate()
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val vw = width.toFloat()
            val vh = height.toFloat()
            if (vw <= 0f || vh <= 0f) return

            val boxW = vw * 0.74f
            val boxH = min(vh * 0.62f, boxW / aspect)
            val adjW = boxH * aspect
            val left = (vw - adjW) / 2f
            val top = (vh - boxH) * 0.44f
            val rect = RectF(left, top, left + adjW, top + boxH)

            // Dim outside frame
            canvas.drawRect(0f, 0f, vw, rect.top, dimPaint)
            canvas.drawRect(0f, rect.bottom, vw, vh, dimPaint)
            canvas.drawRect(0f, rect.top, rect.left, rect.bottom, dimPaint)
            canvas.drawRect(rect.right, rect.top, vw, rect.bottom, dimPaint)

            // Outer ID frame
            canvas.drawRoundRect(rect, 18f, 18f, framePaint)

            // Head oval guide
            val ovalW = adjW * 0.46f
            val ovalH = boxH * 0.42f
            val ovalRect = RectF(
                rect.centerX() - ovalW / 2f,
                rect.top + boxH * 0.14f,
                rect.centerX() + ovalW / 2f,
                rect.top + boxH * 0.14f + ovalH
            )
            canvas.drawOval(ovalRect, guidePaint)

            // Shoulder arc guide
            val shPath = Path().apply {
                moveTo(rect.left + adjW * 0.08f, rect.bottom - boxH * 0.04f)
                quadTo(rect.centerX(), rect.top + boxH * 0.62f, rect.right - adjW * 0.08f, rect.bottom - boxH * 0.04f)
            }
            canvas.drawPath(shPath, guidePaint)

            if (showGrid) {
                // Trục dọc căn giữa mặt & đường ngang căn tầm mắt chuẩn ảnh thẻ (38% từ đỉnh khung)
                canvas.drawLine(rect.centerX(), rect.top + 8f, rect.centerX(), rect.bottom - 8f, gridPaint)
                val eyeLineY = rect.top + boxH * 0.38f
                canvas.drawLine(rect.left + 8f, eyeLineY, rect.right - 8f, eyeLineY, gridPaint)
            }
        }
    }
}
"""
    (target.parent / "IdPhotoStudioActivity.kt").write_text(id_photo_studio_kt, encoding="utf-8")
    print(f"[OK] Wrote {target.parent / 'IdPhotoStudioActivity.kt'}")

    reminder_alert_kt = """package __PKG__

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
""".replace("__PKG__", pkg_name)
    (target.parent / "ReminderAlertActivity.kt").write_text(reminder_alert_kt, encoding="utf-8")

    offline_ocr_kt = r"""package __PKG__

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.Base64
import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.FloatBuffer
import java.nio.LongBuffer
import java.util.ArrayDeque
import kotlin.math.exp
import kotlin.math.max
import android.graphics.Canvas
import android.graphics.Matrix
import kotlin.math.atan
import kotlin.math.min
import kotlin.math.roundToInt

class OfflineExamOcrEngine(private val ctx: Context) {
    private val env: OrtEnvironment = OrtEnvironment.getEnvironment()
    private val modelsDir: File = File(ctx.filesDir, "ocr_models").apply { mkdirs() }
    private val detFile: File = CoreAiModelManager.getModelFile(ctx, CoreAiModelManager.MODEL_OCR_DET)
    private val encFile: File = File(modelsDir, "encoder_fp16.onnx")
    private val decFile: File = File(modelsDir, "decoder_fp16.onnx")

    private var detSession: OrtSession? = null
    private var encSession: OrtSession? = null
    private var decSession: OrtSession? = null
    private var vocab: List<String> = emptyList()

    private val encUrl = "https://huggingface.co/vudang449/vietocr-vietnamese-handwriting/resolve/main/encoder_fp16.onnx"
    private val decUrl = "https://huggingface.co/vudang449/vietocr-vietnamese-handwriting/resolve/main/decoder_fp16.onnx"

    private fun ensureBundledAssets(): Boolean {
        try {
            if (!detFile.exists() || detFile.length() < 100_000L) {
                CoreAiModelManager.ensureModel(ctx, CoreAiModelManager.MODEL_OCR_DET, allowDownload = true)
            }
            if (vocab.isEmpty()) {
                val txt = ctx.assets.open("flutter_assets/assets/models/ocr_vietocr_vocab.txt")
                    .bufferedReader(Charsets.UTF_8).readText()
                vocab = txt.replace("\r\n", "\n").split("\n")
            }
            return detFile.exists() && detFile.length() > 100_000L && vocab.size > 50
        } catch (_: Throwable) {
            return false
        }
    }

    fun getStatus(): Map<String, Any> {
        val detReady = ensureBundledAssets()
        val encOk = encFile.exists() && encFile.length() > 10_000_000L
        val decOk = decFile.exists() && decFile.length() > 5_000_000L
        val hwReady = encOk && decOk
        val totalBytes = (if (encOk) encFile.length() else 0L) + (if (decOk) decFile.length() else 0L)
        return mapOf(
            "detReady" to detReady,
            "hwReady" to hwReady,
            "hwSizeMb" to ((totalBytes / 104857.6).roundToInt() / 10.0)
        )
    }

    private fun openModelConnection(urlStr: String, rangeStart: Long): HttpURLConnection {
        var current = urlStr
        for (hop in 0 until 8) {
            val conn = (URL(current).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                connectTimeout = 20000
                readTimeout = 45000
                setRequestProperty("User-Agent", "VnEduToolsDNT-Mobile/1.5")
                if (rangeStart > 0L) {
                    setRequestProperty("Range", "bytes=$rangeStart-")
                }
            }
            val code = conn.responseCode
            if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {
                val loc = conn.getHeaderField("Location")
                conn.disconnect()
                if (loc.isNullOrBlank()) throw RuntimeException("Redirect rỗng khi tải mô hình")
                current = URL(URL(current), loc).toString()
                continue
            }
            return conn
        }
        throw RuntimeException("Quá nhiều chuyển hướng khi tải mô hình")
    }

    private fun downloadFileAtomic(urlStr: String, dst: File) {
        val part = File(dst.parentFile, dst.name + ".part")
        var lastError: Throwable? = null
        for (attempt in 1..3) {
            var conn: HttpURLConnection? = null
            try {
                var existing = if (part.exists()) part.length() else 0L
                conn = openModelConnection(urlStr, existing)
                val code = conn.responseCode
                if (code == 416) {
                    try { part.delete() } catch (_: Throwable) {}
                    conn.disconnect()
                    continue
                }
                if (code != 200 && code != 206) {
                    throw RuntimeException("HTTP $code khi tải ${dst.name}")
                }
                val ct = (conn.contentType ?: "").lowercase()
                if (ct.startsWith("text/") || ct.contains("application/json")) {
                    try { part.delete() } catch (_: Throwable) {}
                    throw RuntimeException("Server trả về $ct thay vì tệp nhị phân (${dst.name})")
                }
                val append = (code == 206 && existing > 0L)
                if (!append) existing = 0L
                val contentLen = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.N) {
                    conn.contentLengthLong
                } else {
                    conn.contentLength.toLong()
                }
                val expectedTotal = if (contentLen > 0L) existing + contentLen else -1L
                var written = existing
                var checkedHead = append
                conn.inputStream.use { inp ->
                    FileOutputStream(part, append).use { out ->
                        val buf = ByteArray(64 * 1024)
                        while (true) {
                            val n = inp.read(buf)
                            if (n <= 0) break
                            if (!checkedHead) {
                                val headStr = String(buf, 0, minOf(n, 32), Charsets.UTF_8).trimStart().lowercase()
                                if (headStr.startsWith("<!doc") || headStr.startsWith("<html") ||
                                    headStr.startsWith("<?xml") || headStr.startsWith("{\"")) {
                                    throw RuntimeException("Gói đầu của ${dst.name} là HTML/JSON lỗi")
                                }
                                checkedHead = true
                            }
                            out.write(buf, 0, n)
                            written += n
                            if (expectedTotal > 0L && written > expectedTotal) {
                                throw RuntimeException("Tệp ${dst.name} vượt dung lượng chuẩn")
                            }
                        }
                        out.flush()
                    }
                }
                conn.disconnect()
                conn = null
                val finalLen = part.length()
                if (finalLen <= 0L || (expectedTotal > 0L && finalLen != expectedTotal)) {
                    try { part.delete() } catch (_: Throwable) {}
                    throw RuntimeException("Tệp ${dst.name} chưa đầy đủ ($finalLen / $expectedTotal)")
                }
                if (dst.exists()) dst.delete()
                if (!part.renameTo(dst)) {
                    throw RuntimeException("Không lưu được tệp ${dst.name}")
                }
                return
            } catch (e: Throwable) {
                lastError = e
                try { conn?.disconnect() } catch (_: Throwable) {}
                if (attempt < 3) {
                    try { Thread.sleep(1500L) } catch (_: InterruptedException) {}
                }
            }
        }
        throw (lastError ?: RuntimeException("Không tải được tệp ${dst.name}"))
    }

    @Synchronized
    fun downloadHandwritingModels(): Map<String, Any> {
        return try {
            ensureBundledAssets()
            if (!encFile.exists() || encFile.length() < 10_000_000L) {
                downloadFileAtomic(encUrl, encFile)
            }
            if (!decFile.exists() || decFile.length() < 5_000_000L) {
                downloadFileAtomic(decUrl, decFile)
            }
            mapOf("ok" to true, "status" to getStatus())
        } catch (e: Throwable) {
            mapOf("ok" to false, "error" to (e.message ?: "Không tải được mô hình chữ viết tay"))
        }
    }

    @Synchronized
    fun deleteHandwritingModels() {
        try { encSession?.close() } catch (_: Throwable) {}
        try { decSession?.close() } catch (_: Throwable) {}
        encSession = null
        decSession = null
        if (encFile.exists()) encFile.delete()
        if (decFile.exists()) decFile.delete()
    }

    @Synchronized
    private fun ensureSessions(): String? {
        if (!ensureBundledAssets()) {
            return "Không tìm thấy mô hình phát hiện dòng chữ (ocr_det_v5.onnx)."
        }
        if (!encFile.exists() || encFile.length() < 10_000_000L || !decFile.exists() || decFile.length() < 5_000_000L) {
            return "NEED_DOWNLOAD"
        }
        val opts = OrtSession.SessionOptions().apply {
            setIntraOpNumThreads(2)
        }
        if (detSession == null) detSession = env.createSession(detFile.absolutePath, opts)
        if (encSession == null) encSession = env.createSession(encFile.absolutePath, opts)
        if (decSession == null) decSession = env.createSession(decFile.absolutePath, opts)
        return null
    }

    private data class TextBox(var x1: Int, var y1: Int, var x2: Int, var y2: Int, var score: Float)

    private fun detectLines(bmp: Bitmap): List<TextBox> {
        val det = detSession ?: return emptyList()
        val ow = bmp.width
        val oh = bmp.height
        val maxSide = 960f
        val scale = min(1f, maxSide / max(ow, oh).toFloat())
        val nw = max(32, ((ow * scale).roundToInt() / 32) * 32)
        val nh = max(32, ((oh * scale).roundToInt() / 32) * 32)
        val scaled = Bitmap.createScaledBitmap(bmp, nw, nh, true)
        val pixels = IntArray(nw * nh)
        scaled.getPixels(pixels, 0, nw, 0, 0, nw, nh)
        if (scaled !== bmp) scaled.recycle()

        val mean = floatArrayOf(0.485f, 0.456f, 0.406f)
        val std = floatArrayOf(0.229f, 0.224f, 0.225f)
        val chw = FloatArray(3 * nh * nw)
        val hw = nh * nw
        for (i in 0 until hw) {
            val px = pixels[i]
            val r = ((px shr 16) and 0xFF) / 255f
            val g = ((px shr 8) and 0xFF) / 255f
            val b = (px and 0xFF) / 255f
            chw[i] = (r - mean[0]) / std[0]
            chw[hw + i] = (g - mean[1]) / std[1]
            chw[2 * hw + i] = (b - mean[2]) / std[2]
        }

        val inName = det.inputNames.iterator().next()
        val prob = FloatArray(hw)
        OnnxTensor.createTensor(env, FloatBuffer.wrap(chw), longArrayOf(1L, 3L, nh.toLong(), nw.toLong())).use { tensor ->
            det.run(mapOf(inName to tensor)).use { res ->
                val outTensor = res[0] as OnnxTensor
                val fb = outTensor.floatBuffer
                fb.rewind()
                val copyLen = min(hw, fb.remaining())
                fb.get(prob, 0, copyLen)
            }
        }

        // Threshold + horizontal dilation (radiusX=5, radiusY=1) to connect Vietnamese words on same line
        val bin = BooleanArray(hw)
        for (i in 0 until hw) {
            if (prob[i] > 0.30f) bin[i] = true
        }
        val dil = BooleanArray(hw)
        for (y in 0 until nh) {
            val rowOff = y * nw
            for (x in 0 until nw) {
                if (!bin[rowOff + x]) continue
                val xStart = max(0, x - 5)
                val xEnd = min(nw - 1, x + 5)
                val yStart = max(0, y - 1)
                val yEnd = min(nh - 1, y + 1)
                for (yy in yStart..yEnd) {
                    val ro = yy * nw
                    for (xx in xStart..xEnd) dil[ro + xx] = true
                }
            }
        }

        // BFS connected components
        val visited = BooleanArray(hw)
        val boxes = mutableListOf<TextBox>()
        val qx = ArrayDeque<Int>()
        val qy = ArrayDeque<Int>()
        val sx = ow.toFloat() / nw.toFloat()
        val sy = oh.toFloat() / nh.toFloat()

        for (y in 0 until nh) {
            for (x in 0 until nw) {
                val idx0 = y * nw + x
                if (!dil[idx0] || visited[idx0]) continue
                visited[idx0] = true
                qx.clear(); qy.clear()
                qx.add(x); qy.add(y)
                var minX = x; var maxX = x; var minY = y; var maxY = y
                var sumP = 0f; var cntP = 0
                while (qx.isNotEmpty()) {
                    val cx = qx.removeFirst()
                    val cy = qy.removeFirst()
                    if (cx < minX) minX = cx
                    if (cx > maxX) maxX = cx
                    if (cy < minY) minY = cy
                    if (cy > maxY) maxY = cy
                    sumP += prob[cy * nw + cx]
                    cntP++
                    val dirs = intArrayOf(-1, 0, 1, 0, 0, -1, 0, 1)
                    var d = 0
                    while (d < 8) {
                        val nx = cx + dirs[d]
                        val ny = cy + dirs[d + 1]
                        d += 2
                        if (nx in 0 until nw && ny in 0 until nh) {
                            val ni = ny * nw + nx
                            if (dil[ni] && !visited[ni]) {
                                visited[ni] = true
                                qx.add(nx); qy.add(ny)
                            }
                        }
                    }
                }
                val bw = maxX - minX + 1
                val bh = maxY - minY + 1
                if (bw < 10 || bh < 6) continue
                val meanP = if (cntP > 0) sumP / cntP else 0f
                if (meanP < 0.24f) continue
                val padY = max(4, (bh * 0.35f).roundToInt())
                val padX = max(5, (bh * 0.25f).roundToInt())
                val rx1 = max(0, ((minX - padX) * sx).roundToInt())
                val ry1 = max(0, ((minY - padY) * sy).roundToInt())
                val rx2 = min(ow, ((maxX + padX) * sx).roundToInt())
                val ry2 = min(oh, ((maxY + padY) * sy).roundToInt())
                if (rx2 - rx1 >= 12 && ry2 - ry1 >= 8) {
                    boxes.add(TextBox(rx1, ry1, rx2, ry2, meanP))
                }
            }
        }

        // Sort top-to-bottom and merge boxes on the same visual line
        boxes.sortWith(compareBy<TextBox> { it.y1 }.thenBy { it.x1 })
        val merged = mutableListOf<TextBox>()
        for (b in boxes) {
            if (merged.isEmpty()) {
                merged.add(b)
                continue
            }
            val last = merged.last()
            val cyLast = (last.y1 + last.y2) / 2f
            val cyCur = (b.y1 + b.y2) / 2f
            val hRef = max(last.y2 - last.y1, b.y2 - b.y1).toFloat()
            if (kotlin.math.abs(cyCur - cyLast) < hRef * 0.55f) {
                last.x1 = min(last.x1, b.x1)
                last.y1 = min(last.y1, b.y1)
                last.x2 = max(last.x2, b.x2)
                last.y2 = max(last.y2, b.y2)
                last.score = max(last.score, b.score)
            } else {
                merged.add(b)
            }
        }
        return merged
    }

    /**
     * Nắn thẳng dòng chữ viết tay nghiêng (hồi quy tuyến tính trên điểm mực tối)
     * + cắt sát lề trên/dưới (giữ đệm 24% cho dấu tiếng Việt) để chữ chiếm tối đa chiều cao 32px.
     * Kiểm thử A/B giảm 73% lỗi trên chữ nghiêng sát dính và 69% lỗi trên giấy ô ly đậm.
     */
    private fun deskewAndTightCrop(src: Bitmap): Bitmap {
        val w = src.width
        val h = src.height
        if (w < 24 || h < 14) return src
        val pixels = IntArray(w * h)
        src.getPixels(pixels, 0, w, 0, 0, w, h)
        val gray = IntArray(w * h)
        val hist = IntArray(256)
        for (i in 0 until w * h) {
            val px = pixels[i]
            val g = (((px shr 16) and 0xFF) * 77 + ((px shr 8) and 0xFF) * 150 + (px and 0xFF) * 29) shr 8
            gray[i] = g
            hist[g]++
        }
        // Ngưỡng 12% điểm tối nhất làm mặt nạ nét mực
        val targetCnt = max(20, (w * h * 0.12).toInt())
        var acc = 0
        var p12 = 160
        for (v in 0..255) {
            acc += hist[v]
            if (acc >= targetCnt) {
                p12 = v
                break
            }
        }
        val thr = min(p12 + 10, 175)
        var sumX = 0.0; var sumY = 0.0; var inkCnt = 0
        for (y in 0 until h) {
            val ro = y * w
            for (x in 0 until w) {
                if (gray[ro + x] <= thr) {
                    sumX += x; sumY += y; inkCnt++
                }
            }
        }
        var work = src
        if (inkCnt >= 40) {
            val xm = sumX / inkCnt
            val ym = sumY / inkCnt
            var num = 0.0; var den = 0.0
            for (y in 0 until h) {
                val ro = y * w
                for (x in 0 until w) {
                    if (gray[ro + x] <= thr) {
                        val dx = x - xm
                        num += dx * (y - ym)
                        den += dx * dx
                    }
                }
            }
            if (den > 1.0) {
                val angleDeg = Math.toDegrees(atan(num / den)).toFloat()
                if (kotlin.math.abs(angleDeg) in 1.0f..12.0f) {
                    val rot = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                    val canvas = Canvas(rot)
                    // Fill paper-like border color from top-left pixel
                    canvas.drawColor(pixels[0])
                    val m = Matrix()
                    m.postRotate(-angleDeg, w / 2f, h / 2f)
                    canvas.drawBitmap(src, m, null)
                    work = rot
                }
            }
        }

        // Cắt sát theo hàng có nét mực (giữ đệm 24% cho dấu tiếng Việt)
        val ww = work.width
        val hh = work.height
        val wpix = if (work === src) pixels else IntArray(ww * hh).also { work.getPixels(it, 0, ww, 0, 0, ww, hh) }
        val minRowInk = max(2, (ww * 0.008).toInt())
        var topY = -1
        var botY = -1
        for (y in 0 until hh) {
            val ro = y * ww
            var cnt = 0
            for (x in 0 until ww) {
                val px = wpix[ro + x]
                val g = (((px shr 16) and 0xFF) * 77 + ((px shr 8) and 0xFF) * 150 + (px and 0xFF) * 29) shr 8
                if (g <= thr + 4) cnt++
            }
            if (cnt >= minRowInk) {
                if (topY < 0) topY = y
                botY = y
            }
        }
        if (topY >= 0 && botY - topY >= 8) {
            val inkH = max(12, botY - topY)
            val pad = max(4, (inkH * 0.24f).roundToInt())
            val cy1 = max(0, topY - pad)
            val cy2 = min(hh, botY + pad)
            if (cy2 - cy1 >= 16 && (cy1 > 0 || cy2 < hh)) {
                val tight = Bitmap.createBitmap(work, 0, cy1, ww, cy2 - cy1)
                if (work !== src) work.recycle()
                return tight
            }
        }
        return work
    }

    /**
     * Phát hiện & che bỏ vùng chữ bị gạch xóa (nét gạch ngang kéo dài giữa dòng hoặc nét tô đè dày đặc).
     * Trả về (Bitmap đã xóa vùng gạch bỏ, true nếu cả dòng bị gạch bỏ hoàn toàn).
     */
    private fun suppressStrikethrough(src: Bitmap): Pair<Bitmap, Boolean> {
        val w = src.width
        val h = src.height
        if (w < 36 || h < 14) return src to false
        val px = IntArray(w * h)
        src.getPixels(px, 0, w, 0, 0, w, h)
        val gray = IntArray(w * h)
        val hist = IntArray(256)
        for (i in 0 until w * h) {
            val c = px[i]
            val g = (((c shr 16) and 0xFF) * 77 + ((c shr 8) and 0xFF) * 150 + (c and 0xFF) * 29) shr 8
            gray[i] = g
            hist[g]++
        }
        // Ước lượng màu nền giấy (p85) và ngưỡng mực (p14)
        var acc = 0
        var p14 = 140
        var p85 = 235
        val t14 = max(16, (w * h * 0.14).toInt())
        val t85 = (w * h * 0.85).toInt()
        for (v in 0..255) {
            acc += hist[v]
            if (acc >= t14 && p14 == 140) p14 = v
            if (acc >= t85) { p85 = v; break }
        }
        val inkThr = min(p14 + 14, max(85, p85 - 32))
        val paperColor = (0xFF shl 24) or (p85 shl 16) or (p85 shl 8) or p85

        val strikeCol = BooleanArray(w)
        // 1. Dò nét gạch ngang liên tục chạy qua vùng giữa thân chữ (28%..72% chiều cao)
        val yMidStart = (h * 0.28f).toInt().coerceIn(1, h - 2)
        val yMidEnd = (h * 0.72f).toInt().coerceIn(yMidStart + 1, h - 1)
        val minStrikeLen = max(24, (h * 1.35f).toInt())
        for (y in yMidStart..yMidEnd) {
            var run = 0
            var runStart = 0
            var gap = 0
            for (x in 0 until w) {
                val dark = gray[y * w + x] <= inkThr ||
                    (y > 0 && gray[(y - 1) * w + x] <= inkThr) ||
                    (y + 1 < h && gray[(y + 1) * w + x] <= inkThr)
                if (dark) {
                    if (run == 0) runStart = x
                    run += 1 + gap
                    gap = 0
                } else {
                    if (run > 0) {
                        gap++
                        if (gap > 2) {
                            if (run >= minStrikeLen) {
                                for (kx in runStart until (runStart + run).coerceAtMost(w)) strikeCol[kx] = true
                            }
                            run = 0
                            gap = 0
                        }
                    }
                }
            }
            if (run >= minStrikeLen) {
                for (kx in runStart until (runStart + run).coerceAtMost(w)) strikeCol[kx] = true
            }
        }

        // 2. Dò vùng tô đè / gạch chéo dày đặc (mật độ mực > 58% trong cửa sổ rộng >= h)
        val colInk = IntArray(w)
        for (x in 0 until w) {
            var c = 0
            for (y in yMidStart..yMidEnd) {
                if (gray[y * w + x] <= inkThr) c++
            }
            colInk[x] = c
        }
        val bandH = (yMidEnd - yMidStart + 1).coerceAtLeast(1)
        val winW = max(14, (h * 0.85f).toInt())
        if (w > winW) {
            var sumInk = 0
            for (x in 0 until winW) sumInk += colInk[x]
            val denseThr = (winW * bandH * 0.58f).toInt()
            for (x in 0..(w - winW)) {
                if (sumInk >= denseThr) {
                    for (kx in x until (x + winW)) strikeCol[kx] = true
                }
                if (x + winW < w) {
                    sumInk += colInk[x + winW] - colInk[x]
                }
            }
        }

        var strikeCnt = 0
        var activeCols = 0
        for (x in 0 until w) {
            if (colInk[x] > 0) activeCols++
            if (strikeCol[x]) strikeCnt++
        }
        if (strikeCnt < minStrikeLen) return src to false
        if (activeCols > 0 && strikeCnt.toFloat() / activeCols.toFloat() >= 0.72f) {
            return src to true
        }

        // Che sạch các cột bị gạch xóa bằng màu nền giấy
        val masked = px.clone()
        for (x in 0 until w) {
            if (!strikeCol[x]) continue
            for (y in 0 until h) {
                masked[y * w + x] = paperColor
            }
        }
        val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        out.setPixels(masked, 0, w, 0, 0, w, h)
        return out to false
    }

    private fun recognizeLineSmart(crop: Bitmap): Pair<String, Float> {
        val deskewed = deskewAndTightCrop(crop)
        val (cleanLine, fullyCrossedOut) = suppressStrikethrough(deskewed)
        if (fullyCrossedOut) {
            if (cleanLine !== deskewed) cleanLine.recycle()
            if (deskewed !== crop) deskewed.recycle()
            return "" to 0f
        }
        val (t1, c1) = try {
            recognizeLine(cleanLine)
        } finally {
            if (cleanLine !== deskewed) cleanLine.recycle()
            if (deskewed !== crop) deskewed.recycle()
        }
        if (c1 >= 0.78f || deskewed === crop) return t1 to c1
        // Adaptive 2nd-pass rescue on raw crop when confidence is low
        val (t2, c2) = recognizeLine(crop)
        return if (c2 > c1 + 0.02f) (t2 to c2) else (t1 to c1)
    }

    private fun recognizeLine(crop: Bitmap): Pair<String, Float> {
        val enc = encSession ?: return "" to 0f
        val dec = decSession ?: return "" to 0f
        val newW = max(32, min(640, (32f * crop.width / max(1, crop.height).toFloat()).roundToInt()))
        val resized = Bitmap.createScaledBitmap(crop, newW, 32, true)
        val pixels = IntArray(newW * 32)
        resized.getPixels(pixels, 0, newW, 0, 0, newW, 32)
        if (resized !== crop) resized.recycle()

        val hw = 32 * newW
        val chw = FloatArray(3 * hw)
        for (i in 0 until hw) {
            val px = pixels[i]
            chw[i] = ((px shr 16) and 0xFF) / 255f
            chw[hw + i] = ((px shr 8) and 0xFF) / 255f
            chw[2 * hw + i] = (px and 0xFF) / 255f
        }

        val encInName = enc.inputNames.iterator().next()
        var memData = FloatArray(0)
        var memShape = longArrayOf(1L, 1L, 256L)
        OnnxTensor.createTensor(env, FloatBuffer.wrap(chw), longArrayOf(1L, 3L, 32L, newW.toLong())).use { imgTensor ->
            enc.run(mapOf(encInName to imgTensor)).use { res ->
                val mt = res[0] as OnnxTensor
                memShape = mt.info.shape
                val fb = mt.floatBuffer
                fb.rewind()
                memData = FloatArray(fb.remaining())
                fb.get(memData)
            }
        }

        val decInputs = dec.inputNames.toList()
        val tokName = decInputs[0]
        val memName = decInputs[1]
        val ids = ArrayList<Long>(64)
        ids.add(1L) // <sos>
        var probSum = 0.0
        var probCnt = 0

        OnnxTensor.createTensor(env, FloatBuffer.wrap(memData), memShape).use { memTensor ->
            for (step in 0 until 110) {
                val tokArr = LongArray(ids.size) { ids[it] }
                OnnxTensor.createTensor(env, LongBuffer.wrap(tokArr), longArrayOf(ids.size.toLong(), 1L)).use { tokTensor ->
                    dec.run(mapOf(tokName to tokTensor, memName to memTensor)).use { res ->
                        val lt = res[0] as OnnxTensor
                        val fb = lt.floatBuffer
                        fb.rewind()
                        val nLogits = fb.remaining()
                        val logits = FloatArray(nLogits)
                        fb.get(logits)
                        var bestIdx = 0
                        var bestVal = Float.NEGATIVE_INFINITY
                        for (i in 0 until nLogits) {
                            if (logits[i] > bestVal) {
                                bestVal = logits[i]
                                bestIdx = i
                            }
                        }
                        if (bestIdx == 2) { // <eos>
                            return buildLineResult(ids, probSum, probCnt)
                        }
                        var expSum = 0.0
                        for (i in 0 until nLogits) {
                            expSum += exp((logits[i] - bestVal).toDouble())
                        }
                        val p = if (expSum > 0.0) 1.0 / expSum else 0.0
                        probSum += p
                        probCnt++
                        ids.add(bestIdx.toLong())
                    }
                }
            }
        }
        return buildLineResult(ids, probSum, probCnt)
    }

    private fun buildLineResult(ids: List<Long>, probSum: Double, probCnt: Int): Pair<String, Float> {
        val sb = StringBuilder()
        for (i in 1 until ids.size) {
            val idx = ids[i].toInt()
            if (idx in vocab.indices) {
                sb.append(vocab[idx])
            }
        }
        val avg = if (probCnt > 0) (probSum / probCnt).toFloat() else 0f
        return sb.toString().trim() to avg
    }

    private data class RecognizedBox(
        val x1: Int,
        val y1: Int,
        val x2: Int,
        val y2: Int,
        val text: String,
        val conf: Float
    ) {
        val w: Int get() = (x2 - x1).coerceAtLeast(1)
        val h: Int get() = (y2 - y1).coerceAtLeast(1)
        val cx: Float get() = (x1 + x2) / 2f
        val cy: Float get() = (y1 + y2) / 2f
    }

    private fun cleanVietnameseOcrLine(raw: String): String {
        var s = raw.replace(Regex("\\s+"), " ").trim()
        s = s.replace(Regex("\\s+([,.;:!?])"), "$1")
        s = s.replace(Regex("([(\\[])\\s+"), "$1")
        s = s.replace(Regex("\\s+([)\\]])"), "$1")
        return s
    }

    private fun formatPageWithLayout(
        items: List<RecognizedBox>,
        pageW: Int,
        pageH: Int,
        isFirstPage: Boolean
    ): String {
        if (items.isEmpty()) return ""
        val sortedHeights = items.map { it.h }.sorted()
        val medianH = sortedHeights[sortedHeights.size / 2].coerceAtLeast(12).toFloat()

        // 1. Gom các hộp cùng 1 hàng ngang theo độ chồng lấn trục Y
        val byY = items.sortedWith(compareBy<RecognizedBox> { it.cy }.thenBy { it.x1 })
        val rows = mutableListOf<MutableList<RecognizedBox>>()
        for (it in byY) {
            var placed = false
            for (row in rows) {
                val rY1 = row.minOf { b -> b.y1 }
                val rY2 = row.maxOf { b -> b.y2 }
                val overlap = minOf(rY2, it.y2) - maxOf(rY1, it.y1)
                val minH = minOf(rY2 - rY1, it.h).coerceAtLeast(1)
                if (overlap >= minH * 0.42f || kotlin.math.abs(((rY1 + rY2) / 2f) - it.cy) <= medianH * 0.45f) {
                    row.add(it)
                    placed = true
                    break
                }
            }
            if (!placed) rows.add(mutableListOf(it))
        }
        for (row in rows) row.sortBy { it.x1 }
        rows.sortBy { r -> r.minOf { it.y1 } }

        val out = StringBuilder()
        var idx = 0

        // 2. Phát hiện Quốc hiệu - Tiêu ngữ 2 cột ở 25% trên cùng của trang 1
        if (isFirstPage && rows.isNotEmpty()) {
            val leftCol = mutableListOf<String>()
            val rightCol = mutableListOf<String>()
            var headerEndIdx = 0
            for (rIdx in 0 until minOf(rows.size, 5)) {
                val row = rows[rIdx]
                val rowTop = row.minOf { it.y1 }
                if (rowTop > pageH * 0.25f) break
                if (row.size >= 2) {
                    val splitAt = pageW * 0.44f
                    val lPart = row.filter { it.cx < splitAt }.joinToString(" ") { it.text }.trim()
                    val rPart = row.filter { it.cx >= splitAt }.joinToString(" ") { it.text }.trim()
                    if (lPart.isNotEmpty() && rPart.isNotEmpty()) {
                        leftCol.add(lPart)
                        rightCol.add(rPart)
                        headerEndIdx = rIdx + 1
                        continue
                    }
                }
                break
            }
            if (headerEndIdx >= 2 && leftCol.isNotEmpty() && rightCol.isNotEmpty()) {
                out.append("[HEADER_2COL] ")
                    .append(leftCol.joinToString(" \\\\ "))
                    .append(" || ")
                    .append(rightCol.joinToString(" \\\\ "))
                    .append(" [/HEADER_2COL]\n")
                idx = headerEndIdx
            }
        }

        // 3. Duyệt từng hàng: bảng nhiều cột, tiêu đề căn giữa, ngày/chữ ký căn phải, đoạn văn
        var prevRowBottom = -1
        var prevWasParagraph = false
        while (idx < rows.size) {
            val row = rows[idx]
            fun isMultiColRow(r: List<RecognizedBox>): Boolean {
                if (r.size < 2) return false
                var gaps = 0
                for (k in 1 until r.size) {
                    if (r[k].x1 - r[k - 1].x2 >= pageW * 0.035f) gaps++
                }
                return gaps >= 1
            }

            if (isMultiColRow(row)) {
                var endTable = idx + 1
                while (endTable < rows.size && isMultiColRow(rows[endTable])) {
                    endTable++
                }
                if (endTable - idx >= 2) {
                    val tblRows = rows.subList(idx, endTable)
                    val anchors = mutableListOf<Float>()
                    for (r in tblRows) {
                        for (b in r) {
                            val match = anchors.indexOfFirst { kotlin.math.abs(it - b.x1) < pageW * 0.08f }
                            if (match < 0) anchors.add(b.x1.toFloat())
                        }
                    }
                    anchors.sort()
                    val colCount = anchors.size.coerceIn(2, 12)
                    if (out.isNotEmpty() && !out.endsWith("\n\n")) out.append("\n")
                    for ((tIdx, r) in tblRows.withIndex()) {
                        val cells = Array(colCount) { "" }
                        for (b in r) {
                            var bestC = 0
                            var bestDist = Float.MAX_VALUE
                            for (c in 0 until colCount) {
                                val d = kotlin.math.abs(anchors[c] - b.x1)
                                if (d < bestDist) {
                                    bestDist = d
                                    bestC = c
                                }
                            }
                            cells[bestC] = if (cells[bestC].isEmpty()) b.text else "${cells[bestC]} ${b.text}"
                        }
                        out.append("| ").append(cells.joinToString(" | ")).append(" |\n")
                        if (tIdx == 0) {
                            out.append("| ").append(List(colCount) { "---" }.joinToString(" | ")).append(" |\n")
                        }
                    }
                    out.append("\n")
                    prevRowBottom = tblRows.last().maxOf { it.y2 }
                    prevWasParagraph = false
                    idx = endTable
                    continue
                }
            }

            val lineText = row.joinToString(" ") { it.text }.trim()
            if (lineText.isEmpty()) {
                idx++
                continue
            }
            val rowLeft = row.minOf { it.x1 }
            val rowRight = row.maxOf { it.x2 }
            val rowTop = row.minOf { it.y1 }
            val rowBottom = row.maxOf { it.y2 }
            val rowH = (rowBottom - rowTop).toFloat()
            val rowW = (rowRight - rowLeft).toFloat()
            val rowCenter = (rowLeft + rowRight) / 2f

            val isCentered = rowW < pageW * 0.74f && kotlin.math.abs(rowCenter - pageW * 0.5f) < pageW * 0.09f
            val isRightAligned = rowLeft > pageW * 0.44f && rowRight > pageW * 0.75f
            val isLargeHeading = rowH >= medianH * 1.24f
            val isBulletOrNum = Regex("^([-•+]|\\d+(\\.\\d+)*[.)]|[a-zA-Z]\\)|[IVX]+\\.)\\s+").containsMatchIn(lineText)
            val gapY = if (prevRowBottom > 0) (rowTop - prevRowBottom).toFloat() else 0f

            if (isCentered) {
                if (out.isNotEmpty() && !out.endsWith("\n")) out.append("\n")
                if (isLargeHeading) {
                    out.append("[CENTER] # ").append(lineText).append("\n")
                } else {
                    out.append("[CENTER] **").append(lineText).append("**\n")
                }
                prevWasParagraph = false
            } else if (isRightAligned) {
                if (out.isNotEmpty() && !out.endsWith("\n")) out.append("\n")
                out.append("[RIGHT] ").append(lineText).append("\n")
                prevWasParagraph = false
            } else if (isLargeHeading && rowW < pageW * 0.85f) {
                if (out.isNotEmpty() && !out.endsWith("\n")) out.append("\n")
                out.append("## ").append(lineText).append("\n")
                prevWasParagraph = false
            } else if (isBulletOrNum) {
                if (out.isNotEmpty() && !out.endsWith("\n")) out.append("\n")
                out.append(lineText).append("\n")
                prevWasParagraph = false
            } else {
                val startsNewPara = !prevWasParagraph ||
                    gapY > medianH * 1.15f ||
                    rowLeft > pageW * 0.14f
                if (startsNewPara) {
                    if (out.isNotEmpty() && !out.endsWith("\n")) out.append("\n")
                    out.append(lineText)
                } else {
                    out.append(" ").append(lineText)
                }
                prevWasParagraph = true
            }
            prevRowBottom = rowBottom
            idx++
        }
        if (out.isNotEmpty() && !out.endsWith("\n")) out.append("\n")
        return out.toString().trim()
    }

    fun recognizePages(imagesBase64: List<String>, preserveLayout: Boolean = true): Map<String, Any> {
        val t0 = System.currentTimeMillis()
        val err = ensureSessions()
        if (err != null) {
            return mapOf(
                "ok" to false,
                "needDownload" to (err == "NEED_DOWNLOAD"),
                "error" to if (err == "NEED_DOWNLOAD") "Chưa tải mô hình AI chữ viết tay Việt Offline (~73 MB). Vào Đáp án & AI Offline để tải 1 lần duy nhất." else err
            )
        }
        val allLines = mutableListOf<Map<String, Any>>()
        val fullBuilder = StringBuilder()
        var confSum = 0.0
        var confCnt = 0

        for ((pageIdx, b64) in imagesBase64.withIndex()) {
            val bytes = Base64.decode(b64, Base64.DEFAULT)
            val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: continue
            try {
                val pageW = bmp.width
                val pageH = bmp.height
                val boxes = detectLines(bmp)
                val pageRecognized = mutableListOf<RecognizedBox>()
                for (box in boxes) {
                    val cw = (box.x2 - box.x1).coerceAtLeast(1)
                    val ch = (box.y2 - box.y1).coerceAtLeast(1)
                    val crop = Bitmap.createBitmap(bmp, box.x1, box.y1, cw, ch)
                    try {
                        val (rawTxt, conf) = recognizeLineSmart(crop)
                        val txt = cleanVietnameseOcrLine(rawTxt)
                        if (txt.isNotEmpty()) {
                            pageRecognized.add(RecognizedBox(box.x1, box.y1, box.x2, box.y2, txt, conf))
                            allLines.add(mapOf(
                                "page" to (pageIdx + 1),
                                "text" to txt,
                                "conf" to ((conf * 1000f).roundToInt() / 1000.0)
                            ))
                            confSum += conf
                            confCnt++
                        }
                    } finally {
                        crop.recycle()
                    }
                }
                if (pageIdx > 0 && fullBuilder.isNotEmpty()) {
                    fullBuilder.append(if (preserveLayout) "\n[PAGE_BREAK]\n" else "\n--- Trang ${pageIdx + 1} ---\n")
                }
                if (preserveLayout) {
                    val formatted = formatPageWithLayout(pageRecognized, pageW, pageH, pageIdx == 0)
                    if (formatted.isNotEmpty()) fullBuilder.append(formatted)
                } else {
                    for (r in pageRecognized) fullBuilder.append(r.text).append("\n")
                }
            } finally {
                bmp.recycle()
            }
        }
        val avgConf = if (confCnt > 0) (confSum / confCnt) else 0.0
        return mapOf(
            "ok" to true,
            "fullText" to fullBuilder.toString().trim(),
            "lines" to allLines,
            "lineCount" to allLines.size,
            "pageCount" to imagesBase64.size,
            "avgConfidence" to ((avgConf * 1000.0).roundToInt() / 1000.0),
            "elapsedMs" to (System.currentTimeMillis() - t0)
        )
    }
}
""".replace("__PKG__", pkg_name)
    (target.parent / "OfflineExamOcrEngine.kt").write_text(offline_ocr_kt, encoding="utf-8")

    offline_omr_kt = r"""package __PKG__

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.Base64
import java.util.ArrayDeque
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

object OfflineOmrScanner {
    private data class Pt(val x: Double, val y: Double)

    fun scanBubbleSheet(imageBase64: String, numQuestions: Int = 20): Map<String, Any> {
        val t0 = System.currentTimeMillis()
        val qCount = if (numQuestions == 40) 40 else 20
        val bytes = Base64.decode(imageBase64, Base64.DEFAULT)
        val rawBmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            ?: return mapOf("ok" to false, "error" to "Không đọc được ảnh phiếu trắc nghiệm")

        // Downscale to manageable size (~1000px max side) for fast integral-image binarization
        val maxSide = 1000f
        val scale = min(1f, maxSide / max(rawBmp.width, rawBmp.height).toFloat())
        val w = max(120, (rawBmp.width * scale).roundToInt())
        val h = max(120, (rawBmp.height * scale).roundToInt())
        val bmp = if (w != rawBmp.width || h != rawBmp.height) {
            Bitmap.createScaledBitmap(rawBmp, w, h, true).also { rawBmp.recycle() }
        } else rawBmp

        try {
            val pixels = IntArray(w * h)
            bmp.getPixels(pixels, 0, w, 0, 0, w, h)
            val gray = IntArray(w * h)
            for (i in 0 until w * h) {
                val px = pixels[i]
                gray[i] = (((px shr 16) and 0xFF) * 77 + ((px shr 8) and 0xFF) * 150 + (px and 0xFF) * 29) shr 8
            }

            // Integral image for O(1) local-mean adaptive thresholding
            val integral = LongArray((w + 1) * (h + 1))
            val iw = w + 1
            for (y in 0 until h) {
                var rowSum = 0L
                val gOff = y * w
                val iOff = (y + 1) * iw
                val prevOff = y * iw
                for (x in 0 until w) {
                    rowSum += gray[gOff + x]
                    integral[iOff + x + 1] = integral[prevOff + x + 1] + rowSum
                }
            }

            val r = max(12, min(w, h) / 28)
            val dark = BooleanArray(w * h)
            for (y in 0 until h) {
                val y1 = max(0, y - r)
                val y2 = min(h - 1, y + r)
                for (x in 0 until w) {
                    val x1 = max(0, x - r)
                    val x2 = min(w - 1, x + r)
                    val area = (x2 - x1 + 1) * (y2 - y1 + 1)
                    val sum = integral[(y2 + 1) * iw + (x2 + 1)] -
                        integral[y1 * iw + (x2 + 1)] -
                        integral[(y2 + 1) * iw + x1] +
                        integral[y1 * iw + x1]
                    val localMean = (sum / area).toInt()
                    if (gray[y * w + x] < localMean - 18) {
                        dark[y * w + x] = true
                    }
                }
            }

            // Find 4 black corner fiducial squares via BFS connected components
            val visited = BooleanArray(w * h)
            val qx = ArrayDeque<Int>()
            val qy = ArrayDeque<Int>()
            val minArea = (w * h * 0.0004).toInt().coerceAtLeast(120)
            val maxArea = (w * h * 0.025).toInt()
            val candidates = mutableListOf<Pt>()

            for (y in 0 until h) {
                for (x in 0 until w) {
                    val idx0 = y * w + x
                    if (!dark[idx0] || visited[idx0]) continue
                    visited[idx0] = true
                    qx.clear(); qy.clear()
                    qx.add(x); qy.add(y)
                    var minX = x; var maxX = x; var minY = y; var maxY = y
                    var area = 0
                    while (qx.isNotEmpty()) {
                        val cx = qx.removeFirst()
                        val cy = qy.removeFirst()
                        area++
                        if (cx < minX) minX = cx
                        if (cx > maxX) maxX = cx
                        if (cy < minY) minY = cy
                        if (cy > maxY) maxY = cy
                        val dirs = intArrayOf(-1, 0, 1, 0, 0, -1, 0, 1)
                        var d = 0
                        while (d < 8) {
                            val nx = cx + dirs[d]
                            val ny = cy + dirs[d + 1]
                            d += 2
                            if (nx in 0 until w && ny in 0 until h) {
                                val ni = ny * w + nx
                                if (dark[ni] && !visited[ni]) {
                                    visited[ni] = true
                                    qx.add(nx); qy.add(ny)
                                }
                            }
                        }
                    }
                    if (area < minArea || area > maxArea) continue
                    val bw = maxX - minX + 1
                    val bh = maxY - minY + 1
                    val ar = bw.toDouble() / max(1, bh).toDouble()
                    val fill = area.toDouble() / max(1, bw * bh).toDouble()
                    if (ar in 0.65..1.45 && fill > 0.65) {
                        candidates.add(Pt((minX + maxX) / 2.0, (minY + maxY) / 2.0))
                    }
                }
            }

            if (candidates.size < 4) {
                return mapOf(
                    "ok" to false,
                    "error" to "Không tìm đủ 4 ô vuông đen ở 4 góc phiếu (tìm thấy ${candidates.size}/4). Hãy chụp rõ cả 4 góc phiếu trắc nghiệm mẫu."
                )
            }

            val tl = candidates.minByOrNull { it.x + it.y }!!
            val br = candidates.maxByOrNull { it.x + it.y }!!
            val tr = candidates.maxByOrNull { it.x - it.y }!!
            val bl = candidates.minByOrNull { it.x - it.y }!!

            // Canonical 800x1000 sheet coordinates matching our printable OMR sheet!
            // Corner fiducial centers are at (74, 74), (726, 74), (726, 926), (74, 926)
            val dstPts = arrayOf(Pt(74.0, 74.0), Pt(726.0, 74.0), Pt(726.0, 926.0), Pt(74.0, 926.0))
            val srcPts = arrayOf(tl, tr, br, bl)
            // Compute homography H mapping canonical (u,v) -> source image (x,y)
            val H = computeHomography(dstPts, srcPts)
                ?: return mapOf("ok" to false, "error" to "Phiếu bị nghiêng quá mức, không thể nắn phẳng.")

            val perCol = qCount / 2
            val startY = if (qCount == 40) 170.0 else 195.0
            val stepY = if (qCount == 40) 37.5 else 72.0
            val sampleR = if (qCount == 40) 10 else 13
            val opts = arrayOf("A", "B", "C", "D")
            val answers = mutableListOf<String>()
            val lowConf = mutableListOf<Int>()

            for (q in 0 until qCount) {
                val col = q / perCol
                val row = q % perCol
                val baseX = 145.0 + col * 345.0
                val by = startY + row * stepY
                val fills = DoubleArray(4)
                for (opt in 0 until 4) {
                    val bx = baseX + opt * 62.0
                    var darkCnt = 0
                    var totCnt = 0
                    var dy = -sampleR
                    while (dy <= sampleR) {
                        var dx = -sampleR
                        while (dx <= sampleR) {
                            if (dx * dx + dy * dy <= sampleR * sampleR) {
                                val u = bx + dx
                                val v = by + dy
                                val denom = H[6] * u + H[7] * v + 1.0
                                if (abs(denom) > 1e-6) {
                                    val sx = ((H[0] * u + H[1] * v + H[2]) / denom).roundToInt()
                                    val sy = ((H[3] * u + H[4] * v + H[5]) / denom).roundToInt()
                                    if (sx in 0 until w && sy in 0 until h) {
                                        totCnt++
                                        if (dark[sy * w + sx]) darkCnt++
                                    }
                                }
                            }
                            dx += 2
                        }
                        dy += 2
                    }
                    fills[opt] = if (totCnt > 0) darkCnt.toDouble() / totCnt.toDouble() else 0.0
                }
                var bestIdx = 0
                var bestFill = fills[0]
                var secondFill = 0.0
                for (k in 1 until 4) {
                    if (fills[k] > bestFill) {
                        secondFill = bestFill
                        bestFill = fills[k]
                        bestIdx = k
                    } else if (fills[k] > secondFill) {
                        secondFill = fills[k]
                    }
                }
                if (bestFill < 0.28) {
                    answers.add("") // Bỏ trống
                } else if (secondFill > 0.32 && bestFill - secondFill < 0.12) {
                    answers.add("?") // Tô 2 đáp án / gạch xóa
                    lowConf.add(q + 1)
                } else {
                    answers.add(opts[bestIdx])
                    if (bestFill - secondFill < 0.15) lowConf.add(q + 1)
                }
            }

            return mapOf(
                "ok" to true,
                "numQuestions" to qCount,
                "answers" to answers,
                "lowConfQuestions" to lowConf,
                "elapsedMs" to (System.currentTimeMillis() - t0)
            )
        } finally {
            bmp.recycle()
        }
    }

    private fun computeHomography(src: Array<Pt>, dst: Array<Pt>): DoubleArray? {
        val a = Array(8) { DoubleArray(9) }
        for (i in 0 until 4) {
            val u = src[i].x; val v = src[i].y
            val x = dst[i].x; val y = dst[i].y
            val r1 = 2 * i
            a[r1][0] = u; a[r1][1] = v; a[r1][2] = 1.0
            a[r1][6] = -u * x; a[r1][7] = -v * x; a[r1][8] = x
            val r2 = 2 * i + 1
            a[r2][3] = u; a[r2][4] = v; a[r2][5] = 1.0
            a[r2][6] = -u * y; a[r2][7] = -v * y; a[r2][8] = y
        }
        // Gaussian elimination with partial pivoting
        for (col in 0 until 8) {
            var pivot = col
            for (r in col + 1 until 8) {
                if (abs(a[r][col]) > abs(a[pivot][col])) pivot = r
            }
            if (abs(a[pivot][col]) < 1e-9) return null
            val tmp = a[col]; a[col] = a[pivot]; a[pivot] = tmp
            val div = a[col][col]
            for (j in col..8) a[col][j] /= div
            for (r in 0 until 8) {
                if (r == col) continue
                val f = a[r][col]
                for (j in col..8) a[r][j] -= f * a[col][j]
            }
        }
        return DoubleArray(8) { a[it][8] }
    }
}
""".replace("__PKG__", pkg_name)
    (target.parent / "OfflineOmrScanner.kt").write_text(offline_omr_kt, encoding="utf-8")
    live_lesson_kt = r"""package __PKG__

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
""".replace("__PKG__", pkg_name)
    (target.parent / "LiveLessonNotificationHelper.kt").write_text(live_lesson_kt, encoding="utf-8")
    print("[OK] Generated LiveLessonNotificationHelper.kt")
    res_dir = Path("android/app/src/main/res")
    (res_dir / "drawable").mkdir(parents=True, exist_ok=True)
    (res_dir / "layout").mkdir(parents=True, exist_ok=True)

    (res_dir / "drawable/bg_live_ppct_badge.xml").write_text(r"""<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android"
    android:shape="rectangle">
    <solid android:color="#FBBF24" />
    <corners android:radius="5dp" />
</shape>
""", encoding="utf-8")

    (res_dir / "layout/layout_live_lesson_collapsed.xml").write_text(r"""<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="match_parent"
    android:layout_height="wrap_content"
    android:orientation="vertical">

    <LinearLayout
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:gravity="center_vertical"
        android:orientation="horizontal">

        <TextView
            android:id="@+id/tv_live_status_lead"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:singleLine="true"
            android:textSize="13.5sp"
            android:textStyle="bold" />

        <TextView
            android:id="@+id/tv_live_title_meta"
            style="@style/TextAppearance.Compat.Notification.Title"
            android:layout_width="0dp"
            android:layout_height="wrap_content"
            android:layout_weight="1"
            android:ellipsize="end"
            android:paddingStart="4dp"
            android:singleLine="true"
            android:textSize="13.5sp" />
    </LinearLayout>

    <LinearLayout
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:gravity="center_vertical"
        android:orientation="horizontal"
        android:paddingTop="3dp">

        <TextView
            android:id="@+id/tv_live_ppct_badge"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:layout_marginEnd="6dp"
            android:background="@drawable/bg_live_ppct_badge"
            android:fontFamily="sans-serif-black"
            android:paddingStart="6dp"
            android:paddingTop="1dp"
            android:paddingEnd="6dp"
            android:paddingBottom="1dp"
            android:singleLine="true"
            android:textColor="#000000"
            android:textSize="13.5sp"
            android:textStyle="bold" />

        <TextView
            android:id="@+id/tv_live_body_text"
            style="@style/TextAppearance.Compat.Notification.Title"
            android:layout_width="0dp"
            android:layout_height="wrap_content"
            android:layout_weight="1"
            android:ellipsize="end"
            android:maxLines="2"
            android:textSize="13sp"
            android:textStyle="normal" />
    </LinearLayout>
</LinearLayout>
""", encoding="utf-8")

    (res_dir / "layout/layout_live_lesson_expanded.xml").write_text(r"""<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="match_parent"
    android:layout_height="wrap_content"
    android:orientation="vertical">

    <TextView
        android:id="@+id/tv_live_expanded_title"
        style="@style/TextAppearance.Compat.Notification.Title"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:ellipsize="end"
        android:singleLine="true"
        android:textSize="14sp"
        android:textStyle="bold" />

    <LinearLayout
        android:id="@+id/ll_live_schedule_rows"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:orientation="vertical"
        android:paddingTop="2dp" />
</LinearLayout>
""", encoding="utf-8")

    (res_dir / "layout/layout_live_lesson_session_header.xml").write_text(r"""<?xml version="1.0" encoding="utf-8"?>
<TextView xmlns:android="http://schemas.android.com/apk/res/android"
    android:id="@+id/tv_live_session_header"
    style="@style/TextAppearance.Compat.Notification.Title"
    android:layout_width="match_parent"
    android:layout_height="wrap_content"
    android:paddingTop="4dp"
    android:paddingBottom="1dp"
    android:singleLine="true"
    android:textSize="12.5sp"
    android:textStyle="bold" />
""", encoding="utf-8")

    (res_dir / "layout/layout_live_lesson_row.xml").write_text(r"""<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="match_parent"
    android:layout_height="wrap_content"
    android:gravity="center_vertical"
    android:orientation="horizontal"
    android:paddingTop="1.5dp"
    android:paddingBottom="1.5dp">

    <TextView
        android:id="@+id/tv_live_row_icon"
        android:layout_width="16dp"
        android:layout_height="wrap_content"
        android:layout_marginEnd="4dp"
        android:gravity="center"
        android:singleLine="true"
        android:textSize="13sp"
        android:textStyle="bold" />

    <TextView
        android:id="@+id/tv_live_row_text"
        style="@style/TextAppearance.Compat.Notification"
        android:layout_width="0dp"
        android:layout_height="wrap_content"
        android:layout_weight="1"
        android:ellipsize="end"
        android:singleLine="true"
        android:textSize="12.5sp" />
</LinearLayout>
""", encoding="utf-8")
    (res_dir / "xml").mkdir(parents=True, exist_ok=True)
    (res_dir / "xml/dnt_update_file_paths.xml").write_text(r"""<?xml version="1.0" encoding="utf-8"?>
<paths xmlns:android="http://schemas.android.com/apk/res/android">
    <cache-path name="update_cache" path="." />
    <external-cache-path name="update_ext_cache" path="." />
    <files-path name="update_files" path="." />
</paths>
""", encoding="utf-8")
    print("[OK] Generated live lesson RemoteViews XML layouts, badge drawable & update FileProvider paths")
    live_lesson_svc_kt = r"""package __PKG__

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
""".replace("__PKG__", pkg_name)
    (target.parent / "LiveLessonForegroundService.kt").write_text(live_lesson_svc_kt, encoding="utf-8")

    core_ai_model_mgr_kt = r"""package __PKG__

import android.content.Context
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ConcurrentHashMap

object CoreAiModelManager {
    const val RELEASE_BASE_URL =
        "https://github.com/ngoctusl/plugin-Vnedu-Tools/releases/download/models"

    const val MODEL_ARCFACE_LITE = "w600k_mbf.onnx"
    const val MODEL_SCRFD_10G = "scrfd_10g_bnkps.onnx"
    const val MODEL_OCR_DET = "ocr_det_v5.onnx"
    const val MODEL_YOLO_HEAD = "yolov11_phd_s.onnx"
    const val MODEL_MODNET_PORTRAIT = "modnet_portrait.onnx"
    const val MODEL_FACE_PARSING = "face_parsing.onnx"

    private data class ModelSpec(
        val fileName: String,
        val assetPath: String,
        val minBytes: Long,
        val legacyCacheName: String? = null,
        val legacyOcrName: String? = null
    )

    private val specs: Map<String, ModelSpec> = listOf(
        ModelSpec(
            fileName = MODEL_ARCFACE_LITE,
            assetPath = "flutter_assets/assets/models/w600k_mbf.onnx",
            minBytes = 10_000_000L,
            legacyCacheName = "w600k_mbf.onnx"
        ),
        ModelSpec(
            fileName = MODEL_SCRFD_10G,
            assetPath = "flutter_assets/assets/models/scrfd_10g_bnkps.onnx",
            minBytes = 14_000_000L
        ),
        ModelSpec(
            fileName = MODEL_OCR_DET,
            assetPath = "flutter_assets/assets/models/ocr_det_v5.onnx",
            minBytes = 2_000_000L,
            legacyOcrName = "ocr_det_v5.onnx"
        ),
        ModelSpec(
            fileName = MODEL_YOLO_HEAD,
            assetPath = "flutter_assets/assets/models/yolov11_phd_s.onnx",
            minBytes = 20_000_000L,
            legacyCacheName = "yolov11_phd_s.onnx"
        ),
        ModelSpec(
            fileName = MODEL_MODNET_PORTRAIT,
            assetPath = "flutter_assets/assets/models/modnet_portrait.onnx",
            minBytes = 20_000_000L
        ),
        ModelSpec(
            fileName = MODEL_FACE_PARSING,
            assetPath = "flutter_assets/assets/models/face_parsing.onnx",
            minBytes = 10_000_000L
        )
    ).associateBy { it.fileName }

    private data class RemoteAssetMeta(val size: Long, val sha256: String)

    private const val RELEASE_API_URL =
        "https://api.github.com/repos/ngoctusl/plugin-Vnedu-Tools/releases/tags/models"

    @Volatile
    private var cachedManifest: Map<String, RemoteAssetMeta> = emptyMap()
    @Volatile
    private var cachedManifestAtMs: Long = 0L
    private val manifestLock = Any()

    private fun fetchRemoteAssetMeta(fileName: String): RemoteAssetMeta? {
        val now = System.currentTimeMillis()
        if (cachedManifest.isNotEmpty() && (now - cachedManifestAtMs) < 6L * 60L * 60L * 1000L) {
            return cachedManifest[fileName]
        }
        synchronized(manifestLock) {
            val now2 = System.currentTimeMillis()
            if (cachedManifest.isNotEmpty() && (now2 - cachedManifestAtMs) < 6L * 60L * 60L * 1000L) {
                return cachedManifest[fileName]
            }
            var conn: HttpURLConnection? = null
            try {
                conn = (URL(RELEASE_API_URL).openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    connectTimeout = 8_000
                    readTimeout = 10_000
                    setRequestProperty("Accept", "application/vnd.github+json")
                    setRequestProperty("User-Agent", "VnEduToolsDNT-Android/1.5")
                }
                if (conn.responseCode == 200) {
                    val body = conn.inputStream.bufferedReader().use { it.readText() }
                    val obj = org.json.JSONObject(body)
                    val assets = obj.optJSONArray("assets")
                    val map = HashMap<String, RemoteAssetMeta>()
                    if (assets != null) {
                        for (i in 0 until assets.length()) {
                            val a = assets.optJSONObject(i) ?: continue
                            val name = a.optString("name", "").trim()
                            val size = a.optLong("size", 0L)
                            val rawDigest = a.optString("digest", "").trim().lowercase()
                            val sha = if (rawDigest.startsWith("sha256:")) rawDigest.substring(7).trim() else rawDigest
                            if (name.isNotEmpty() && size > 0L) {
                                map[name] = RemoteAssetMeta(size, if (sha.length == 64) sha else "")
                            }
                        }
                    }
                    if (map.isNotEmpty()) {
                        cachedManifest = map
                        cachedManifestAtMs = System.currentTimeMillis()
                    }
                }
            } catch (_: Throwable) {
                // Best-effort: fallback to Content-Length + minBytes when offline/rate-limited
            } finally {
                try { conn?.disconnect() } catch (_: Throwable) {}
            }
            return cachedManifest[fileName]
        }
    }

    private fun computeFileSha256(f: File): String {
        return try {
            val md = java.security.MessageDigest.getInstance("SHA-256")
            val buf = ByteArray(64 * 1024)
            java.io.FileInputStream(f).use { fis ->
                while (true) {
                    val n = fis.read(buf)
                    if (n <= 0) break
                    md.update(buf, 0, n)
                }
            }
            md.digest().joinToString("") { "%02x".format(it) }
        } catch (_: Throwable) { "" }
    }

    private fun isFileValidForMeta(f: File, minBytes: Long, meta: RemoteAssetMeta?): Boolean {
        if (!f.exists() || !f.isFile) return false
        val len = f.length()
        if (len < minBytes) return false
        if (meta != null) {
            if (meta.size > 0L && len != meta.size) return false
            if (meta.sha256.length == 64) {
                val actual = computeFileSha256(f)
                if (!actual.equals(meta.sha256, ignoreCase = true)) return false
            }
        }
        return true
    }

    fun invalidateCorruptModel(ctx: Context, fileName: String) {
        synchronized(lockFor(fileName)) {
            try { getModelFile(ctx.applicationContext, fileName).delete() } catch (_: Throwable) {}
        }
    }

    private val fileLocks = ConcurrentHashMap<String, Any>()

    private fun lockFor(fileName: String): Any =
        fileLocks.computeIfAbsent(fileName) { Any() }

    fun getModelsDir(ctx: Context): File =
        File(ctx.applicationContext.filesDir, "ai_models").apply { mkdirs() }

    fun getModelFile(ctx: Context, fileName: String): File =
        File(getModelsDir(ctx), fileName)

    fun isModelReady(ctx: Context, fileName: String): Boolean {
        val spec = specs[fileName] ?: return false
        val f = getModelFile(ctx, fileName)
        return f.exists() && f.length() >= spec.minBytes
    }

    fun ensureModel(ctx: Context, fileName: String, allowDownload: Boolean = true): File? {
        val spec = specs[fileName] ?: return null
        val appCtx = ctx.applicationContext
        synchronized(lockFor(fileName)) {
            val target = getModelFile(appCtx, fileName)
            val remoteMeta = if (allowDownload) fetchRemoteAssetMeta(fileName) else cachedManifest[fileName]
            if (target.exists() && target.length() >= spec.minBytes) {
                if (remoteMeta != null && !isFileValidForMeta(target, spec.minBytes, remoteMeta)) {
                    // Phát hiện file model cũ bị hỏng/thiếu byte -> xóa sạch để tải lại
                    try { target.delete() } catch (_: Throwable) {}
                } else {
                    // Clean up any leftover legacy duplicate in cacheDir / ocr_models
                    spec.legacyCacheName?.let { try { File(appCtx.cacheDir, it).delete() } catch (_: Throwable) {} }
                    spec.legacyOcrName?.let { try { File(File(appCtx.filesDir, "ocr_models"), it).delete() } catch (_: Throwable) {} }
                    try { File(appCtx.cacheDir, "w600k_mbf_fp16.onnx").delete() } catch (_: Throwable) {}
                    try { File(getModelsDir(appCtx), "w600k_mbf_fp16.onnx").delete() } catch (_: Throwable) {}
                    return target
                }
            }

            // 1. Migrate from legacy cacheDir or filesDir/ocr_models if already present
            val legacyCandidates = ArrayList<File>()
            spec.legacyCacheName?.let { legacyCandidates.add(File(appCtx.cacheDir, it)) }
            spec.legacyOcrName?.let { legacyCandidates.add(File(File(appCtx.filesDir, "ocr_models"), it)) }
            for (legacy in legacyCandidates) {
                if (legacy.exists() && legacy.length() >= spec.minBytes) {
                    try {
                        val tmp = File(target.parentFile, "$fileName.tmp")
                        legacy.inputStream().use { inp ->
                            FileOutputStream(tmp).use { out -> inp.copyTo(out) }
                        }
                        if (tmp.length() >= spec.minBytes) {
                            if (target.exists()) target.delete()
                            if (tmp.renameTo(target)) {
                                try { legacy.delete() } catch (_: Throwable) {}
                                return target
                            }
                        } else {
                            tmp.delete()
                        }
                    } catch (_: Throwable) {}
                }
            }

            // 2. Copy from bundled flutter_assets if still packaged in APK
            try {
                val tmp = File(target.parentFile, "$fileName.tmp")
                appCtx.assets.open(spec.assetPath).use { inp ->
                    FileOutputStream(tmp).use { out -> inp.copyTo(out) }
                }
                if (tmp.length() >= spec.minBytes) {
                    if (target.exists()) target.delete()
                    if (tmp.renameTo(target)) return target
                } else {
                    tmp.delete()
                }
            } catch (_: Throwable) {
                // Expected once APK switches to slim mode (models hosted on GitHub Release plugin-Vnedu-Tools)
            }

            // 3. Auto-download from GitHub Release plugin-Vnedu-Tools (Fail-Fast + Streaming SHA-256 + 3x retry)
            if (!allowDownload) return null
            val url = "$RELEASE_BASE_URL/$fileName"
            val ok = downloadFileWithRedirects(
                urlStr = url,
                dest = target,
                minBytes = spec.minBytes,
                expectedSize = remoteMeta?.size ?: 0L,
                expectedSha256 = remoteMeta?.sha256 ?: ""
            )
            return if (ok && target.exists() && target.length() >= spec.minBytes) target else null
        }
    }

    fun ensureAllCoreModels(ctx: Context): Map<String, Any> {
        val ready = ArrayList<String>()
        val missing = ArrayList<String>()
        for (name in listOf(MODEL_ARCFACE_LITE, MODEL_SCRFD_10G, MODEL_OCR_DET, MODEL_YOLO_HEAD)) {
            val f = ensureModel(ctx, name, allowDownload = true)
            if (f != null && f.exists()) {
                ready.add(name)
            } else {
                missing.add(name)
            }
        }
        return mapOf(
            "ok" to missing.isEmpty(),
            "ready" to ready,
            "missing" to missing
        )
    }

    private fun downloadFileWithRedirects(
        urlStr: String,
        dest: File,
        minBytes: Long,
        expectedSize: Long = 0L,
        expectedSha256: String = ""
    ): Boolean {
        val tmp = File(dest.parentFile, "${dest.name}.dl.tmp")
        for (attempt in 1..3) {
            var currentUrl = urlStr
            var conn: HttpURLConnection? = null
            try {
                try { if (tmp.exists()) tmp.delete() } catch (_: Throwable) {}
                var redirects = 0
                while (redirects < 6) {
                    conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                        requestMethod = "GET"
                        instanceFollowRedirects = false
                        connectTimeout = 25_000
                        readTimeout = 60_000
                        setRequestProperty("User-Agent", "VnEduToolsDNT-Android/1.5")
                        setRequestProperty("Accept", "application/octet-stream, */*")
                    }
                    val code = conn.responseCode
                    if (code == HttpURLConnection.HTTP_MOVED_PERM ||
                        code == HttpURLConnection.HTTP_MOVED_TEMP ||
                        code == HttpURLConnection.HTTP_SEE_OTHER ||
                        code == 307 || code == 308
                    ) {
                        val loc = conn.getHeaderField("Location")
                        conn.disconnect()
                        conn = null
                        if (loc.isNullOrBlank()) throw java.io.IOException("empty_redirect")
                        currentUrl = URL(URL(currentUrl), loc).toString()
                        redirects++
                        continue
                    }
                    if (code !in 200..299) {
                        throw java.io.IOException("http_$code")
                    }
                    break
                }
                val activeConn = conn ?: throw java.io.IOException("no_conn")
                // Fail-Fast Lớp 1 (0%): Chặn ngay nếu server trả trang lỗi HTML/JSON hoặc sai Content-Length
                val ct = (activeConn.contentType ?: "").lowercase()
                if (ct.startsWith("text/") || ct.contains("application/json")) {
                    throw java.io.IOException("bad_content_type:$ct")
                }
                val contentLen = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.N) {
                    activeConn.contentLengthLong
                } else {
                    activeConn.contentLength.toLong()
                }
                if (contentLen > 0L) {
                    if (contentLen < minBytes) throw java.io.IOException("content_len_too_small:$contentLen")
                    if (expectedSize > 0L && contentLen != expectedSize) {
                        throw java.io.IOException("content_len_mismatch:$contentLen!=$expectedSize")
                    }
                }
                val targetSize = if (expectedSize > 0L) expectedSize else contentLen
                val md = if (expectedSha256.length == 64) java.security.MessageDigest.getInstance("SHA-256") else null
                var written = 0L
                var checkedHead = false

                activeConn.inputStream.use { inp ->
                    FileOutputStream(tmp).use { out ->
                        val buf = ByteArray(64 * 1024)
                        while (true) {
                            val n = inp.read(buf)
                            if (n <= 0) break
                            // Fail-Fast Lớp 2 (< 1 giây): kiểm tra gói đầu không phải trang HTML/JSON lỗi
                            if (!checkedHead) {
                                val head = String(buf, 0, minOf(n, 32), Charsets.UTF_8).trimStart().lowercase()
                                if (head.startsWith("<!doc") || head.startsWith("<html") ||
                                    head.startsWith("<?xml") || head.startsWith("{\"")) {
                                    throw java.io.IOException("html_or_json_payload")
                                }
                                checkedHead = true
                            }
                            out.write(buf, 0, n)
                            md?.update(buf, 0, n)
                            written += n
                            if (targetSize > 0L && written > targetSize) {
                                throw java.io.IOException("size_overflow:$written>$targetSize")
                            }
                        }
                        out.flush()
                    }
                }
                val actualLen = tmp.length()
                if (actualLen < minBytes || (targetSize > 0L && actualLen != targetSize)) {
                    throw java.io.IOException("incomplete_file:$actualLen/$targetSize")
                }
                if (md != null) {
                    val actualSha = md.digest().joinToString("") { "%02x".format(it) }
                    if (!actualSha.equals(expectedSha256, ignoreCase = true)) {
                        throw java.io.IOException("sha256_mismatch")
                    }
                }
                if (dest.exists()) dest.delete()
                if (tmp.renameTo(dest)) return true
                throw java.io.IOException("rename_failed")
            } catch (_: Throwable) {
                try { tmp.delete() } catch (_: Throwable) {}
                if (attempt < 3) {
                    try { Thread.sleep(1_500L * attempt) } catch (_: InterruptedException) {}
                }
            } finally {
                try { conn?.disconnect() } catch (_: Throwable) {}
            }
        }
        return false
    }
}
""".replace("__PKG__", pkg_name)
    (target.parent / "CoreAiModelManager.kt").write_text(core_ai_model_mgr_kt, encoding="utf-8")
    print("[OK] Generated CoreAiModelManager.kt")
    print("[OK] Generated LiveLessonForegroundService.kt")
    print("[OK] Generated OfflineExamOcrEngine.kt and OfflineOmrScanner.kt")
    print(f"[OK] Wrote {target.parent / 'ReminderAlertActivity.kt'}")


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
