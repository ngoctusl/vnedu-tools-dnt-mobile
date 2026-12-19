import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_version.dart';
import 'background_permission_service.dart';

class AppUpdateInfo {
  final String version;
  final String title;
  final String notes;
  final String apkDownloadUrl;
  final String apkFileName;
  final int apkSizeBytes;
  final String publishedAt;

  const AppUpdateInfo({
    required this.version,
    required this.title,
    required this.notes,
    required this.apkDownloadUrl,
    required this.apkFileName,
    required this.apkSizeBytes,
    required this.publishedAt,
  });

  String get sizeLabel {
    if (apkSizeBytes <= 0) return '';
    final mb = apkSizeBytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }
}

class AppUpdateService {
  AppUpdateService._();
  static final AppUpdateService instance = AppUpdateService._();

  static const String _repoOwner = 'ngoctusl';
  static const String _repoName = 'vnedu-tools-dnt-mobile';
  static const String _prefLastNotifiedVersion = 'dnt_update_last_notified_ver';
  static const String _prefLastReadyNotifiedVersion = 'dnt_update_last_ready_ver';
  static const String _prefDismissedVersion = 'dnt_update_dismissed_ver';
  static const String _prefAutoDownload = 'dnt_update_auto_download';
  static const int _updateNotifId = 8950;
  static const String _updateChannelId = 'dnt_app_update_v1';

  AppUpdateInfo? _cachedUpdate;
  AppUpdateInfo? get cachedUpdate => _cachedUpdate;

  Future<String?>? _activeSilentDownload;
  String? _activeSilentDownloadVersion;

  Future<bool> isAutoDownloadEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_prefAutoDownload) ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> setAutoDownloadEnabled(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefAutoDownload, enabled);
    } catch (_) {}
  }

  static List<int> _parseSemver(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first.split('-').first;
    final parts = cleaned.split('.');
    return List<int>.generate(3, (i) {
      if (i >= parts.length) return 0;
      return int.tryParse(parts[i].replaceAll(RegExp(r'\D'), '')) ?? 0;
    });
  }

  static bool isNewerVersion(String remoteVersion, String currentVersion) {
    final r = _parseSemver(remoteVersion);
    final c = _parseSemver(currentVersion);
    for (int i = 0; i < 3; i++) {
      if (r[i] != c[i]) return r[i] > c[i];
    }
    return false;
  }

  static String _stripLinksAndClean(String raw) {
    if (raw.trim().isEmpty) return '';
    var text = raw;
    // Convert markdown links [label](url) -> label
    text = text.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)'),
      (m) => m.group(1) ?? '',
    );
    // Remove raw URLs
    text = text.replaceAll(RegExp(r'https?:\/\/\S+'), '');
    // Remove lines that only say "Full Changelog:" or similar after URL removal
    final lines = text
        .split('\n')
        .map((l) => l.trimRight())
        .where((l) {
          final low = l.trim().toLowerCase();
          if (low.isEmpty) return false;
          if (low.startsWith('**full changelog**') || low.startsWith('full changelog')) {
            return false;
          }
          return true;
        })
        .toList();
    return lines.join('\n').trim();
  }

  static Map<String, dynamic>? _pickBestApkAsset(List<dynamic> assets) {
    final apks = <Map<String, dynamic>>[];
    for (final a in assets) {
      if (a is! Map) continue;
      final m = Map<String, dynamic>.from(a);
      final name = (m['name'] ?? '').toString().toLowerCase();
      final dl = (m['browser_download_url'] ?? '').toString().trim();
      if (name.endsWith('.apk') && dl.isNotEmpty) {
        apks.add(m);
      }
    }
    if (apks.isEmpty) return null;
    for (final a in apks) {
      final name = (a['name'] ?? '').toString().toLowerCase();
      if (name.contains('arm64') || name.contains('universal')) {
        return a;
      }
    }
    for (final a in apks) {
      final name = (a['name'] ?? '').toString().toLowerCase();
      if (name.contains('release')) {
        return a;
      }
    }
    return apks.first;
  }

  static AppUpdateInfo? _parseReleaseMap(Map<String, dynamic> data) {
    if (data['draft'] == true) return null;
    final tag = (data['tag_name'] ?? '').toString().trim();
    final name = (data['name'] ?? '').toString().trim();
    final verRaw = tag.isNotEmpty ? tag : name;
    final verClean = verRaw.replaceFirst(RegExp(r'^[vV]'), '').trim();
    if (verClean.isEmpty) return null;

    final assets = data['assets'] is List ? (data['assets'] as List) : const [];
    final apk = _pickBestApkAsset(assets);
    if (apk == null) return null;

    return AppUpdateInfo(
      version: verClean,
      title: _stripLinksAndClean(name.isNotEmpty ? name : 'Phiên bản v$verClean'),
      notes: _stripLinksAndClean((data['body'] ?? '').toString()),
      apkDownloadUrl: (apk['browser_download_url'] ?? '').toString().trim(),
      apkFileName: (apk['name'] ?? 'vnedu_tools_dnt_v$verClean.apk').toString().trim(),
      apkSizeBytes: (apk['size'] as num?)?.toInt() ?? 0,
      publishedAt: (data['published_at'] ?? '').toString().trim(),
    );
  }

  /// Kiểm tra bản phát hành mới nhất (trả về null nếu đã là bản mới nhất hoặc không có mạng).
  Future<AppUpdateInfo?> checkForUpdate({bool notifyIfNew = true}) async {
    try {
      final headers = <String, String>{
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'VnEdu-Tools-DNT-Mobile/$kAppVersion',
      };

      AppUpdateInfo? candidate;
      final latestUri = Uri.parse(
        'https://api.github.com/repos/$_repoOwner/$_repoName/releases/latest',
      );
      final res = await http.get(latestUri, headers: headers).timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          candidate = _parseReleaseMap(decoded);
        }
      }

      if (candidate == null) {
        final listUri = Uri.parse(
          'https://api.github.com/repos/$_repoOwner/$_repoName/releases?per_page=5',
        );
        final listRes = await http.get(listUri, headers: headers).timeout(const Duration(seconds: 12));
        if (listRes.statusCode == 200) {
          final decoded = jsonDecode(listRes.body);
          if (decoded is List) {
            for (final item in decoded) {
              if (item is Map<String, dynamic>) {
                final parsed = _parseReleaseMap(item);
                if (parsed != null) {
                  candidate = parsed;
                  break;
                }
              }
            }
          }
        }
      }

      if (candidate == null) return null;
      if (!isNewerVersion(candidate.version, kAppVersion)) {
        _cachedUpdate = null;
        return null;
      }

      _cachedUpdate = candidate;
      if (notifyIfNew) {
        await _notifyNewVersionOnce(candidate);
      }
      return candidate;
    } catch (_) {
      return null;
    }
  }

  Future<bool> shouldAutoPrompt(String version) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final dismissed = prefs.getString(_prefDismissedVersion) ?? '';
      return dismissed != version;
    } catch (_) {
      return true;
    }
  }

  Future<void> markDismissed(String version) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefDismissedVersion, version);
    } catch (_) {}
  }

  Future<void> _notifyNewVersionOnce(AppUpdateInfo info) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastNotified = prefs.getString(_prefLastNotifiedVersion) ?? '';
      if (lastNotified == info.version) return;

      final plugin = FlutterLocalNotificationsPlugin();
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      await plugin.initialize(const InitializationSettings(android: androidInit));

      const androidDetails = AndroidNotificationDetails(
        _updateChannelId,
        'Cập nhật phiên bản mới',
        channelDescription: 'Thông báo khi có phiên bản mới của VnEdu Tools DNT',
        importance: Importance.high,
        priority: Priority.high,
        icon: '@mipmap/ic_launcher',
      );
      await plugin.show(
        _updateNotifId,
        'Có phiên bản mới v${info.version}',
        'Mở ứng dụng để tải và cập nhật ngay (đang dùng v$kAppVersion).',
        const NotificationDetails(android: androidDetails),
      );
      await prefs.setString(_prefLastNotifiedVersion, info.version);
    } catch (_) {}
  }

  Future<String> _getUpdateApkPath(AppUpdateInfo info) async {
    Directory baseDir;
    if (Platform.isAndroid) {
      final extCaches = await getExternalCacheDirectories();
      baseDir = (extCaches != null && extCaches.isNotEmpty)
          ? extCaches.first
          : await getTemporaryDirectory();
    } else {
      baseDir = await getTemporaryDirectory();
    }
    final safeVer = info.version.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    return '${baseDir.path}/vnedu_tools_dnt_v$safeVer.apk';
  }

  Future<String?> getDownloadedApkPathIfReady(AppUpdateInfo info) async {
    try {
      final path = await _getUpdateApkPath(info);
      final f = File(path);
      if (!f.existsSync()) return null;
      final len = f.lengthSync();
      if (len <= 0) return null;
      if (info.apkSizeBytes > 0 && len != info.apkSizeBytes) return null;
      return path;
    } catch (_) {
      return null;
    }
  }

  Future<void> notifyReadyToInstallOnce(
    AppUpdateInfo info, {
    String? apkPath,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastReady = prefs.getString(_prefLastReadyNotifiedVersion) ?? '';
      if (lastReady == info.version) return;

      final resolvedPath = apkPath ?? await getDownloadedApkPathIfReady(info);
      bool postedNative = false;
      if (Platform.isAndroid && resolvedPath != null && resolvedPath.isNotEmpty) {
        postedNative = await BackgroundPermissionService.instance
            .showUpdateReadyNotification(
          version: info.version,
          apkPath: resolvedPath,
        );
      }

      if (!postedNative) {
        final plugin = FlutterLocalNotificationsPlugin();
        const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
        await plugin.initialize(const InitializationSettings(android: androidInit));

        const androidDetails = AndroidNotificationDetails(
          _updateChannelId,
          'Cập nhật phiên bản mới',
          channelDescription: 'Thông báo khi có phiên bản mới của VnEdu Tools DNT',
          importance: Importance.high,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
        );
        await plugin.show(
          _updateNotifId,
          'Đã tải xong bản cập nhật v${info.version}',
          'Chạm vào đây để cài đặt bản cập nhật ngay.',
          const NotificationDetails(android: androidDetails),
        );
      }
      await prefs.setString(_prefLastReadyNotifiedVersion, info.version);
      await prefs.setString(_prefLastNotifiedVersion, info.version);
    } catch (_) {}
  }

  /// Tải sẵn tệp APK ở nền vào tệp tạm rồi đổi tên nguyên tử khi hoàn tất.
  Future<String?> downloadApkSilently(AppUpdateInfo info) async {
    final ready = await getDownloadedApkPathIfReady(info);
    if (ready != null) {
      await notifyReadyToInstallOnce(info, apkPath: ready);
      return ready;
    }

    if (_activeSilentDownload != null && _activeSilentDownloadVersion == info.version) {
      return _activeSilentDownload;
    }

    _activeSilentDownloadVersion = info.version;
    final fut = _doSilentDownload(info);
    _activeSilentDownload = fut;
    try {
      return await fut;
    } finally {
      if (identical(_activeSilentDownload, fut)) {
        _activeSilentDownload = null;
        _activeSilentDownloadVersion = null;
      }
    }
  }

  Future<String?> _doSilentDownload(AppUpdateInfo info) async {
    final client = http.Client();
    IOSink? sink;
    File? partFile;
    try {
      final finalPath = await _getUpdateApkPath(info);
      partFile = File('$finalPath.part');
      if (partFile.existsSync()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }

      final req = http.Request('GET', Uri.parse(info.apkDownloadUrl));
      req.headers['User-Agent'] = 'VnEdu-Tools-DNT-Mobile/$kAppVersion';
      final streamed = await client.send(req).timeout(const Duration(seconds: 30));
      if (streamed.statusCode != 200) return null;

      sink = partFile.openWrite();
      int received = 0;
      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        received += chunk.length;
      }
      await sink.flush();
      await sink.close();
      sink = null;

      if (received <= 0 || (info.apkSizeBytes > 0 && received != info.apkSizeBytes)) {
        try {
          await partFile.delete();
        } catch (_) {}
        return null;
      }

      final target = File(finalPath);
      if (target.existsSync()) {
        try {
          await target.delete();
        } catch (_) {}
      }
      await partFile.rename(finalPath);
      await notifyReadyToInstallOnce(info, apkPath: finalPath);
      return finalPath;
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (partFile != null && partFile.existsSync()) {
          await partFile.delete();
        }
      } catch (_) {}
      return null;
    } finally {
      client.close();
    }
  }

  Future<void> showUpdateDialog(
    BuildContext context,
    AppUpdateInfo info, {
    bool isAutoPrompt = false,
  }) async {
    if (!context.mounted) return;

    bool downloading = false;
    double? progress;
    int receivedBytes = 0;
    int totalBytes = info.apkSizeBytes;
    String? downloadedPath = await getDownloadedApkPathIfReady(info);
    if (!context.mounted) return;
    String? statusText = downloadedPath != null
        ? 'Bản cập nhật v${info.version} đã tải sẵn — ấn nút Cập nhật để cài đặt ngay.'
        : null;
    String? errorText;
    bool waitingInstallPerm = false;
    http.Client? activeClient;

    await showDialog<void>(
      context: context,
      barrierDismissible: !downloading,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final cs = Theme.of(ctx).colorScheme;

            Future<void> triggerInstall(String path) async {
              final res = await BackgroundPermissionService.instance.installApk(path);
              if (!ctx.mounted) return;
              if (res == 'ok') {
                setDialogState(() {
                  waitingInstallPerm = false;
                  statusText = 'Đang mở trình cài đặt ứng dụng...';
                  errorText = null;
                });
              } else if (res == 'need_permission') {
                setDialogState(() {
                  waitingInstallPerm = true;
                  statusText =
                      'Vui lòng bật "Cho phép cài đặt ứng dụng từ nguồn này", sau đó quay lại bấm Cài đặt ngay.';
                  errorText = null;
                });
              } else {
                setDialogState(() {
                  errorText = 'Không thể mở trình cài đặt. Vui lòng thử lại.';
                });
              }
            }

            Future<void> startDownloadAndInstall() async {
              if (downloadedPath != null && File(downloadedPath!).existsSync()) {
                await triggerInstall(downloadedPath!);
                return;
              }
              setDialogState(() {
                downloading = true;
                progress = 0.0;
                receivedBytes = 0;
                totalBytes = info.apkSizeBytes;
                statusText = 'Đang tải bản cập nhật v${info.version}...';
                errorText = null;
                waitingInstallPerm = false;
              });

              final client = http.Client();
              activeClient = client;
              IOSink? sink;
              try {
                final savePath = await _getUpdateApkPath(info);
                final file = File(savePath);
                if (file.existsSync()) {
                  try {
                    await file.delete();
                  } catch (_) {}
                }

                final req = http.Request('GET', Uri.parse(info.apkDownloadUrl));
                req.headers['User-Agent'] = 'VnEdu-Tools-DNT-Mobile/$kAppVersion';
                final streamed = await client.send(req).timeout(const Duration(seconds: 30));
                if (streamed.statusCode != 200) {
                  throw Exception('HTTP ${streamed.statusCode}');
                }

                final contentLen = streamed.contentLength ?? info.apkSizeBytes;
                if (contentLen > 0) totalBytes = contentLen;
                sink = file.openWrite();

                int lastUpdateMs = 0;
                await for (final chunk in streamed.stream) {
                  sink.add(chunk);
                  receivedBytes += chunk.length;
                  final nowMs = DateTime.now().millisecondsSinceEpoch;
                  if (nowMs - lastUpdateMs >= 120) {
                    lastUpdateMs = nowMs;
                    if (ctx.mounted) {
                      setDialogState(() {
                        progress = totalBytes > 0
                            ? (receivedBytes / totalBytes).clamp(0.0, 1.0)
                            : null;
                      });
                    }
                  }
                }
                await sink.flush();
                await sink.close();
                sink = null;

                downloadedPath = savePath;
                if (!ctx.mounted) return;
                setDialogState(() {
                  downloading = false;
                  progress = 1.0;
                  statusText = 'Tải xong! Đang mở trình cài đặt...';
                });
                await triggerInstall(savePath);
              } catch (_) {
                try {
                  await sink?.close();
                } catch (_) {}
                if (ctx.mounted) {
                  setDialogState(() {
                    downloading = false;
                    progress = null;
                    statusText = null;
                    errorText = 'Tải bản cập nhật thất bại. Vui lòng kiểm tra mạng và thử lại.';
                  });
                }
              } finally {
                client.close();
                if (identical(activeClient, client)) activeClient = null;
              }
            }

            final receivedMb = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
            final totalMb = totalBytes > 0
                ? (totalBytes / (1024 * 1024)).toStringAsFixed(1)
                : '';

            return PopScope(
              canPop: !downloading,
              child: AlertDialog(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                title: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: cs.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.system_update_rounded,
                        color: cs.onPrimaryContainer,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Có phiên bản mới',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'v$kAppVersion → v${info.version}'
                            '${info.sizeLabel.isNotEmpty ? ' • ${info.sizeLabel}' : ''}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: cs.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (info.notes.isNotEmpty) ...[
                        Text(
                          'Điểm mới:',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            info.notes,
                            style: const TextStyle(fontSize: 12.5, height: 1.4),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ] else ...[
                        const Text(
                          'Phiên bản mới đã sẵn sàng với các cải tiến và sửa lỗi mới nhất.',
                          style: TextStyle(fontSize: 13, height: 1.4),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (downloading) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 8,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              totalMb.isNotEmpty
                                  ? '$receivedMb / $totalMb MB'
                                  : '$receivedMb MB',
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            if (progress != null)
                              Text(
                                '${(progress! * 100).round()}%',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: cs.primary,
                                ),
                              ),
                          ],
                        ),
                      ],
                      if (statusText != null && !downloading) ...[
                        const SizedBox(height: 4),
                        Text(
                          statusText!,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: waitingInstallPerm ? Colors.orange.shade800 : cs.primary,
                          ),
                        ),
                      ],
                      if (errorText != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          errorText!,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: cs.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () {
                      activeClient?.close();
                      if (isAutoPrompt) {
                        markDismissed(info.version);
                      }
                      Navigator.of(ctx).pop();
                    },
                    child: Text(downloading ? 'Hủy tải' : 'Để sau'),
                  ),
                  FilledButton.icon(
                    onPressed: downloading ? null : startDownloadAndInstall,
                    icon: Icon(
                      downloadedPath != null
                          ? Icons.install_mobile_rounded
                          : Icons.download_rounded,
                      size: 18,
                    ),
                    label: Text(
                      downloading
                          ? 'Đang tải...'
                          : (downloadedPath != null ? 'Cập nhật (Cài đặt ngay)' : 'Cập nhật ngay'),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
