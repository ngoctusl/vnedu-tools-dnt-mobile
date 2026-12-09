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


def configure_gradle_mirrors():
    """Prefer Google's Maven Central GCS mirror to avoid repo.maven.apache.org HTTP 429 on GitHub Actions."""
    mirror_url = "https://maven-central.storage-download.googleapis.com/maven2/"

    settings_kts = Path("android/settings.gradle.kts")
    if settings_kts.exists():
        s = settings_kts.read_text(encoding="utf-8")
        if mirror_url not in s:
            s = s.replace(
                "repositories {",
                f'repositories {{\n        maven {{ url = uri("{mirror_url}") }}',
            )
            settings_kts.write_text(s, encoding="utf-8")
            print("[OK] Added Maven Central GCS mirror to android/settings.gradle.kts")

    root_kts = Path("android/build.gradle.kts")
    if root_kts.exists():
        b = root_kts.read_text(encoding="utf-8")
        if mirror_url not in b:
            b = b.replace(
                "repositories {",
                f'repositories {{\n        maven {{ url = uri("{mirror_url}") }}',
            )
            root_kts.write_text(b, encoding="utf-8")
            print("[OK] Added Maven Central GCS mirror to android/build.gradle.kts")

    init_dir = Path.home() / ".gradle" / "init.d"
    init_dir.mkdir(parents=True, exist_ok=True)
    init_script = init_dir / "dnt-maven-mirror.gradle"
    init_script.write_text(
        f"""allprojects {{
    buildscript {{
        repositories {{
            maven {{ url '{mirror_url}' }}
        }}
    }}
    repositories {{
        maven {{ url '{mirror_url}' }}
    }}
}}
""",
        encoding="utf-8",
    )
    print(f"[OK] Wrote {init_script}")

def configure_android():
    manifest = Path("android/app/src/main/AndroidManifest.xml")
    if manifest.exists():
        text = manifest.read_text(encoding="utf-8")
        if "android.permission.INTERNET" not in text:
            text = text.replace(
                "<application",
                '    <uses-permission android:name="android.permission.INTERNET"/>\n'
                '    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>\n\n'
                "    <application",
                1,
            )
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

    for gradle_path in [
        Path("android/app/build.gradle.kts"),
        Path("android/app/build.gradle"),
    ]:
        if gradle_path.exists():
            g = gradle_path.read_text(encoding="utf-8")
            g = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 21", g)
            g = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 21", g)
            g = g.replace("proguard-android.txt", "proguard-android-optimize.txt")
            gradle_path.write_text(g, encoding="utf-8")
            print(f"[OK] Patched {gradle_path}")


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
    configure_gradle_mirrors()
    configure_android()
    configure_android_signing()
    configure_ios()
