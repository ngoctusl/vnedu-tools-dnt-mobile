#!/usr/bin/env python3
"""
Configures generated Android and iOS platform files after `flutter create`
so VnEdu Tools - DNT builds cleanly on GitHub Actions for both Android & iOS.
"""
import re
from pathlib import Path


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
            # Ensure minSdk is at least 21 for flutter_inappwebview & flutter_secure_storage
            g = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 21", g)
            g = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 21", g)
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
        p = re.sub(r"#\s*platform :ios,\s*'[^']+'", "platform :ios, '13.0'", p)
        p = re.sub(r"platform :ios,\s*'1[012]\.\d+'", "platform :ios, '13.0'", p)
        podfile.write_text(p, encoding="utf-8")
        print("[OK] Patched ios/Podfile")


if __name__ == "__main__":
    configure_android()
    configure_ios()
