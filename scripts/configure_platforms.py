#!/usr/bin/env python3
"""
Turbo Android & iOS platform configurator for VnEdu Tools - DNT Mobile.
All native Kotlin sources, AndroidManifest.xml, XML layouts/drawables, mipmap icons,
keystore (android/app/dnt_upload_key.jks), and turbo gradle.properties are committed
directly in android/. This script only:
  1. Syncs lib/app_version.dart from pubspec.yaml
  2. Patches legacy proguard-android.txt in ~/.pub-cache for AGP 9+
  3. Patches the cached Flutter Android Gradle skeleton (android/app/build.gradle[.kts])
     with Turbo Release flags (no R8 minify/shrink, no Release Lint), fixed signing,
     desugaring, ONNX noCompress, and native dependencies.
"""
import os
import re
from pathlib import Path


def sync_app_version():
    pub = Path("pubspec.yaml")
    if not pub.exists():
        return
    m = re.search(r"^version:\s*([^+\s]+)", pub.read_text(encoding="utf-8"), re.M)
    if not m:
        return
    ver = m.group(1).strip()
    Path("lib/app_version.dart").write_text(
        f"const String kAppVersion = '{ver}';\n", encoding="utf-8"
    )
    print(f"[OK] Synced lib/app_version.dart -> {ver}")


def patch_pub_cache_proguard():
    """Patch legacy proguard-android.txt references in pub-cache plugins for AGP 9+."""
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
            gradle_file.write_text(
                text.replace("proguard-android.txt", "proguard-android-optimize.txt"),
                encoding="utf-8",
            )
            patched += 1
            print(f"[OK] Patched proguard-android.txt in {gradle_file}")
    if patched == 0:
        print("[INFO] No legacy proguard-android.txt found in pub-cache")


def ensure_turbo_gradle_properties():
    gradle_props = Path("android/gradle.properties")
    gp = gradle_props.read_text(encoding="utf-8") if gradle_props.exists() else ""
    jvm_line = "org.gradle.jvmargs=-Xmx4G -XX:MaxMetaspaceSize=1G -XX:+UseParallelGC -XX:+HeapDumpOnOutOfMemoryError"
    if re.search(r"^org\.gradle\.jvmargs=", gp, flags=re.MULTILINE):
        gp = re.sub(r"^org\.gradle\.jvmargs=.*$", jvm_line, gp, flags=re.MULTILINE)
    else:
        gp = (gp + ("\n" if gp and not gp.endswith("\n") else "")) + jvm_line + "\n"
    for prop_line in [
        "android.useAndroidX=true",
        "android.enableJetifier=true",
        "android.uniquePackageNames=false",
        "org.gradle.daemon=true",
        "org.gradle.parallel=true",
        "org.gradle.caching=true",
        "org.gradle.configureondemand=true",
        "org.gradle.vfs.watch=false",
        "kotlin.incremental=true",
        "kotlin.compiler.execution.strategy=in-process",
    ]:
        key = prop_line.split("=")[0]
        if re.search(rf"^{re.escape(key)}=", gp, flags=re.MULTILINE):
            gp = re.sub(rf"^{re.escape(key)}=.*$", prop_line, gp, flags=re.MULTILINE)
        else:
            if gp and not gp.endswith("\n"):
                gp += "\n"
            gp += prop_line + "\n"
    gradle_props.parent.mkdir(parents=True, exist_ok=True)
    gradle_props.write_text(gp, encoding="utf-8")
    print("[OK] Verified turbo android/gradle.properties")


def _resolve_jks_relpath():
    if Path("android/app/dnt_upload_key.jks").exists():
        return "dnt_upload_key.jks"
    if Path("scripts/dnt_upload_key.jks").exists():
        return "../../scripts/dnt_upload_key.jks"
    return None


def configure_android_gradle():
    jks_rel = _resolve_jks_relpath()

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

        if "noCompress" not in g:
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

        if "checkReleaseBuilds" not in g:
            g = g.replace(
                "compileOptions {",
                "lint {\n        checkReleaseBuilds = false\n        abortOnError = false\n    }\n\n    compileOptions {",
                1,
            )

        if jks_rel and 'create("release")' not in g:
            signing_block = (
                "    signingConfigs {\n"
                '        create("release") {\n'
                f'            storeFile = file("{jks_rel}")\n'
                '            storePassword = "dnt_vnedu_2026"\n'
                '            keyAlias = "dnt_vnedu_key"\n'
                '            keyPassword = "dnt_vnedu_2026"\n'
                "        }\n"
                "    }\n\n"
                "    buildTypes {"
            )
            g = g.replace("    buildTypes {", signing_block, 1)
            g = g.replace(
                'signingConfig = signingConfigs.getByName("debug")',
                'signingConfig = signingConfigs.getByName("release")',
            )

        if "isMinifyEnabled" not in g:
            turbo_release = (
                "\n            isMinifyEnabled = false"
                "\n            isShrinkResources = false"
            )
            if 'signingConfig = signingConfigs.getByName("release")' in g:
                g = g.replace(
                    'signingConfig = signingConfigs.getByName("release")',
                    'signingConfig = signingConfigs.getByName("release")' + turbo_release,
                    1,
                )
            elif 'signingConfig = signingConfigs.getByName("debug")' in g:
                g = g.replace(
                    'signingConfig = signingConfigs.getByName("debug")',
                    'signingConfig = signingConfigs.getByName("debug")' + turbo_release,
                    1,
                )

        if "desugar_jdk_libs" not in g:
            g += (
                '\ndependencies {\n'
                '    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n'
                '    implementation("androidx.work:work-runtime-ktx:2.9.1")\n'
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

        kts_path.write_text(g, encoding="utf-8")
        print(f"[OK] Patched {kts_path} (Turbo CI: no R8/shrink/Lint + fixed signing)")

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

        if "checkReleaseBuilds" not in g:
            g = g.replace(
                "compileOptions {",
                "lintOptions {\n        checkReleaseBuilds false\n        abortOnError false\n    }\n\n    compileOptions {",
                1,
            )

        if jks_rel and "signingConfigs {" not in g:
            signing_block = (
                "    signingConfigs {\n"
                "        release {\n"
                f'            storeFile file("{jks_rel}")\n'
                '            storePassword "dnt_vnedu_2026"\n'
                '            keyAlias "dnt_vnedu_key"\n'
                '            keyPassword "dnt_vnedu_2026"\n'
                "        }\n"
                "    }\n\n"
                "    buildTypes {"
            )
            g = g.replace("    buildTypes {", signing_block, 1)
            g = g.replace("signingConfig signingConfigs.debug", "signingConfig signingConfigs.release")

        if "minifyEnabled" not in g:
            turbo_groovy = "\n            minifyEnabled false\n            shrinkResources false"
            if "signingConfig signingConfigs.release" in g:
                g = g.replace(
                    "signingConfig signingConfigs.release",
                    "signingConfig signingConfigs.release" + turbo_groovy,
                    1,
                )
            elif "signingConfig signingConfigs.debug" in g:
                g = g.replace(
                    "signingConfig signingConfigs.debug",
                    "signingConfig signingConfigs.debug" + turbo_groovy,
                    1,
                )

        if "desugar_jdk_libs" not in g:
            g += (
                '\ndependencies {\n'
                '    coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:2.1.4"\n'
                '    implementation "androidx.work:work-runtime-ktx:2.9.1"\n'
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

        groovy_path.write_text(g, encoding="utf-8")
        print(f"[OK] Patched {groovy_path} (Turbo CI: no R8/shrink/Lint + fixed signing)")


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


if __name__ == "__main__":
    sync_app_version()
    patch_pub_cache_proguard()
    ensure_turbo_gradle_properties()
    configure_android_gradle()
    configure_ios()
