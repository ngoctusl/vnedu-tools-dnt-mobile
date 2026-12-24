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
  final List<String> noteItems;
  final String apkDownloadUrl;
  final String apkFileName;
  final int apkSizeBytes;
  final String apkSha256;
  final String publishedAt;

  const AppUpdateInfo({
    required this.version,
    required this.title,
    required this.notes,
    required this.noteItems,
    required this.apkDownloadUrl,
    required this.apkFileName,
    required this.apkSizeBytes,
    this.apkSha256 = '',
    required this.publishedAt,
  });

  String get sizeLabel {
    if (apkSizeBytes <= 0) return '';
    final mb = apkSizeBytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }
}

class AppUpdateDownloadState {
  final bool isDownloading;
  final String version;
  final int receivedBytes;
  final int totalBytes;
  final double? progress;
  final String? downloadedPath;
  final String? error;

  const AppUpdateDownloadState({
    this.isDownloading = false,
    this.version = '',
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.progress,
    this.downloadedPath,
    this.error,
  });

  int get percent => progress != null ? (progress! * 100).round().clamp(0, 100) : 0;

  bool isReadyFor(String ver) =>
      !isDownloading &&
      version == ver &&
      downloadedPath != null &&
      downloadedPath!.isNotEmpty;

  bool isDownloadingFor(String ver) => isDownloading && version == ver;

  AppUpdateDownloadState copyWith({
    bool? isDownloading,
    String? version,
    int? receivedBytes,
    int? totalBytes,
    double? progress,
    bool clearProgress = false,
    String? downloadedPath,
    bool clearDownloadedPath = false,
    String? error,
    bool clearError = false,
  }) {
    return AppUpdateDownloadState(
      isDownloading: isDownloading ?? this.isDownloading,
      version: version ?? this.version,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      progress: clearProgress ? null : (progress ?? this.progress),
      downloadedPath:
          clearDownloadedPath ? null : (downloadedPath ?? this.downloadedPath),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class AppUpdateService {
  AppUpdateService._();
  static final AppUpdateService instance = AppUpdateService._();

  static const String _repoOwner = 'ngoctusl';
  static const String _repoName = 'vnedu-tools-dnt-mobile';
  static const String _prefLastNotifiedVersion = 'dnt_update_last_notified_ver';
  static const String _prefLastReadyNotifiedVersion =
      'dnt_update_last_ready_ver';
  static const String _prefDismissedVersion = 'dnt_update_dismissed_ver';
  static const String _prefAutoDownload = 'dnt_update_auto_download';
  static const String _prefApiEtag = 'dnt_update_api_etag';
  static const String _prefApiCachedJson = 'dnt_update_api_cached_json';
  static const int _updateNotifId = 8950;
  static const int _updateProgressNotifId = 8951;
  static const String _updateChannelId = 'dnt_app_update_v1';
  static const String _updateProgressChannelId = 'dnt_app_update_progress_v1';
  FlutterLocalNotificationsPlugin? _notifPlugin;

  Future<FlutterLocalNotificationsPlugin?> _getNotifPlugin() async {
    try {
      if (_notifPlugin != null) return _notifPlugin;
      final plugin = FlutterLocalNotificationsPlugin();
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      await plugin.initialize(const InitializationSettings(android: androidInit));
      _notifPlugin = plugin;
      return plugin;
    } catch (_) {
      return null;
    }
  }

  Future<void> _showDownloadProgressNotif(
    String version,
    int received,
    int total,
  ) async {
    if (!Platform.isAndroid) return;
    try {
      final plugin = await _getNotifPlugin();
      if (plugin == null) return;
      final pct = total > 0 ? ((received * 100) ~/ total).clamp(0, 100) : 0;
      final recMb = (received / (1024 * 1024)).toStringAsFixed(1);
      final totMb = total > 0 ? (total / (1024 * 1024)).toStringAsFixed(1) : '';
      final details = AndroidNotificationDetails(
        _updateProgressChannelId,
        'Tiến trình tải bản cập nhật',
        channelDescription: 'Hiển thị tiến trình tải nền bản cập nhật mới',
        importance: Importance.low,
        priority: Priority.low,
        onlyAlertOnce: true,
        ongoing: true,
        silent: true,
        showProgress: true,
        maxProgress: 100,
        progress: pct,
        indeterminate: total <= 0,
        icon: '@mipmap/ic_launcher',
      );
      await plugin.show(
        _updateProgressNotifId,
        'Đang tải bản cập nhật v$version ($pct%)',
        totMb.isNotEmpty ? '$recMb / $totMb MB' : '$recMb MB',
        NotificationDetails(android: details),
      );
    } catch (_) {}
  }

  Future<void> _cancelDownloadProgressNotif() async {
    if (!Platform.isAndroid) return;
    try {
      final plugin = await _getNotifPlugin();
      await plugin?.cancel(_updateProgressNotifId);
    } catch (_) {}
  }

  AppUpdateInfo? _cachedUpdate;
  AppUpdateInfo? get cachedUpdate => _cachedUpdate;

  final ValueNotifier<AppUpdateDownloadState> downloadState =
      ValueNotifier<AppUpdateDownloadState>(const AppUpdateDownloadState());

  Future<String?>? _activeDownloadFuture;
  String? _activeDownloadVersion;
  http.Client? _activeHttpClient;
  bool _cancelRequested = false;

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
    final cleaned = raw
        .trim()
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split('+')
        .first
        .split('-')
        .first;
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

  static String _stripMarkdownInline(String s) {
    var out = s.trim();
    // Convert markdown links [label](url) -> label
    out = out.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)'),
      (m) => m.group(1) ?? '',
    );
    // Remove raw URLs
    out = out.replaceAll(RegExp(r'https?:\/\/\S+'), '');
    // Strip leading heading hashes & bullet markers
    out = out.replaceFirst(RegExp(r'^#{1,6}\s*'), '');
    out = out.replaceFirst(RegExp(r'^[-*•+]\s+'), '');
    // Strip inline code, bold, italic markers
    out = out.replaceAll('`', '');
    out = out.replaceAll('**', '');
    out = out.replaceAll('__', '');
    out = out.replaceAllMapped(
      RegExp(r'(?<!\w)\*([^*\n]+)\*(?!\w)'),
      (m) => m.group(1) ?? '',
    );
    out = out.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
    return out;
  }

  static bool _isBoilerplateReleaseLine(String cleaned) {
    final low = cleaned.toLowerCase();
    if (low.isEmpty) return true;
    if (low.startsWith('full changelog') || low.startsWith('changelog')) {
      return true;
    }
    if (low.contains('tải trực tiếp file cài đặt') ||
        low.contains('không nén zip') ||
        low.contains('tạm ngừng xuất ipa') ||
        low.contains('tạm bỏ qua') ||
        low.contains('.apk') ||
        low.contains('.ipa') ||
        low.contains('sha256') ||
        low.contains('checksum')) {
      return true;
    }
    if (low.startsWith('android:') || low.startsWith('ios:')) {
      return true;
    }
    if (RegExp(r'^[-_=*]{3,}$').hasMatch(low)) {
      return true;
    }
    return false;
  }

  static List<String> _extractCleanNoteItems(String raw) {
    if (raw.trim().isEmpty) return const [];
    final items = <String>[];
    for (final line in raw.split('\n')) {
      final cleaned = _stripMarkdownInline(line);
      if (_isBoilerplateReleaseLine(cleaned)) continue;
      if (!items.contains(cleaned)) {
        items.add(cleaned);
      }
      if (items.length >= 6) break;
    }
    return items;
  }

  static String _stripLinksAndClean(String raw) {
    final items = _extractCleanNoteItems(raw);
    return items.join('\n');
  }

  static String _parseSha256Digest(dynamic raw) {
    final s = (raw ?? '').toString().trim().toLowerCase();
    if (s.isEmpty) return '';
    final cleaned = s.startsWith('sha256:') ? s.substring(7).trim() : s;
    return RegExp(r'^[0-9a-f]{64}$').hasMatch(cleaned) ? cleaned : '';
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

    final bodyRaw = (data['body'] ?? '').toString();
    final noteItems = _extractCleanNoteItems(bodyRaw);

    return AppUpdateInfo(
      version: verClean,
      title: _stripMarkdownInline(name.isNotEmpty ? name : 'Phiên bản v$verClean'),
      notes: noteItems.join('\n'),
      noteItems: noteItems,
      apkDownloadUrl: (apk['browser_download_url'] ?? '').toString().trim(),
      apkFileName:
          (apk['name'] ?? 'vnedu_tools_dnt_v$verClean.apk').toString().trim(),
      apkSizeBytes: (apk['size'] as num?)?.toInt() ?? 0,
      apkSha256: _parseSha256Digest(apk['digest']),
      publishedAt: (data['published_at'] ?? '').toString().trim(),
    );
  }

  /// Dự phòng không tốn hạn mức GitHub API (tránh lỗi 403 Rate Limit trên IP di động/CGNAT):
  /// Theo dõi chuyển hướng từ github.com/.../releases/latest -> /releases/tag/vX.Y.Z
  /// và kiểm tra HEAD tới tệp APK chuẩn VnEduToolsDNT-v<ver>-Android.apk.
  Future<AppUpdateInfo?> _checkViaGitHubWebRedirect() async {
    final client = http.Client();
    try {
      final latestWeb = Uri.parse(
        'https://github.com/$_repoOwner/$_repoName/releases/latest',
      );
      final req = http.Request('GET', latestWeb)..followRedirects = false;
      req.headers['User-Agent'] = 'VnEdu-Tools-DNT-Mobile/$kAppVersion';
      final resp = await client.send(req).timeout(const Duration(seconds: 12));
      try {
        await resp.stream.drain<void>();
      } catch (_) {}

      final loc = resp.headers['location'] ?? '';
      final m = RegExp(r'/releases/tag/[vV]?([0-9]+(?:\.[0-9]+){1,2})').firstMatch(loc);
      if (m == null) return null;
      final verClean = m.group(1)!.trim();
      if (verClean.isEmpty || !isNewerVersion(verClean, kAppVersion)) {
        return null;
      }

      final fileName = 'VnEduToolsDNT-v$verClean-Android.apk';
      final apkUrl =
          'https://github.com/$_repoOwner/$_repoName/releases/download/v$verClean/$fileName';
      int apkSize = 0;
      try {
        final headReq = http.Request('HEAD', Uri.parse(apkUrl))
          ..followRedirects = true;
        headReq.headers['User-Agent'] = 'VnEdu-Tools-DNT-Mobile/$kAppVersion';
        final headResp =
            await client.send(headReq).timeout(const Duration(seconds: 12));
        try {
          await headResp.stream.drain<void>();
        } catch (_) {}
        if (headResp.statusCode != 200) return null;
        apkSize = headResp.contentLength ?? 0;
      } catch (_) {
        // Nếu HEAD bị chặn nhưng URL hợp lệ, vẫn cho phép tải (apkSize = 0)
      }

      return AppUpdateInfo(
        version: verClean,
        title: 'VnEdu Tools - DNT Mobile v$verClean',
        notes: 'Cải thiện hiệu năng, sửa lỗi và nâng cao độ ổn định của ứng dụng.',
        noteItems: const [
          'Cải thiện hiệu năng, sửa lỗi và nâng cao độ ổn định của ứng dụng.',
        ],
        apkDownloadUrl: apkUrl,
        apkFileName: fileName,
        apkSizeBytes: apkSize,
        publishedAt: '',
      );
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  /// Kiểm tra bản phát hành mới nhất (trả về null nếu đã là bản mới nhất hoặc không có mạng).
  Future<AppUpdateInfo?> checkForUpdate({bool notifyIfNew = true}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedEtag = prefs.getString(_prefApiEtag) ?? '';
      final savedJson = prefs.getString(_prefApiCachedJson) ?? '';

      final headers = <String, String>{
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'VnEdu-Tools-DNT-Mobile/$kAppVersion',
      };
      if (savedEtag.isNotEmpty && savedJson.isNotEmpty) {
        headers['If-None-Match'] = savedEtag;
      }

      AppUpdateInfo? candidate;
      bool rateLimited = false;
      final latestUri = Uri.parse(
        'https://api.github.com/repos/$_repoOwner/$_repoName/releases/latest',
      );
      try {
        final res = await http
            .get(latestUri, headers: headers)
            .timeout(const Duration(seconds: 12));
        if (res.statusCode == 304 && savedJson.isNotEmpty) {
          final decoded = jsonDecode(savedJson);
          if (decoded is Map<String, dynamic>) {
            candidate = _parseReleaseMap(decoded);
          }
        } else if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          if (decoded is Map<String, dynamic>) {
            candidate = _parseReleaseMap(decoded);
            final newEtag = res.headers['etag'] ?? '';
            if (newEtag.isNotEmpty) {
              await prefs.setString(_prefApiEtag, newEtag);
              await prefs.setString(_prefApiCachedJson, res.body);
            }
          }
        } else if (res.statusCode == 403 || res.statusCode == 429) {
          rateLimited = true;
        }
      } catch (_) {}

      if (candidate == null && !rateLimited) {
        try {
          final listUri = Uri.parse(
            'https://api.github.com/repos/$_repoOwner/$_repoName/releases?per_page=5',
          );
          final listHeaders = <String, String>{
            'Accept': 'application/vnd.github+json',
            'User-Agent': 'VnEdu-Tools-DNT-Mobile/$kAppVersion',
          };
          final listRes = await http
              .get(listUri, headers: listHeaders)
              .timeout(const Duration(seconds: 12));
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
        } catch (_) {}
      }

      // Dự phòng không giới hạn rate-limit qua chuyển hướng trang Releases của GitHub
      candidate ??= await _checkViaGitHubWebRedirect();

      if (candidate == null) return null;
      if (!isNewerVersion(candidate.version, kAppVersion)) {
        _cachedUpdate = null;
        unawaited(_cleanupOldApkFiles());
        return null;
      }

      _cachedUpdate = candidate;
      final readyPath = await getDownloadedApkPathIfReady(candidate);
      if (readyPath != null && !downloadState.value.isDownloading) {
        final fLen = File(readyPath).lengthSync();
        downloadState.value = AppUpdateDownloadState(
          isDownloading: false,
          version: candidate.version,
          receivedBytes: fLen > 0 ? fLen : candidate.apkSizeBytes,
          totalBytes: fLen > 0 ? fLen : candidate.apkSizeBytes,
          progress: 1.0,
          downloadedPath: readyPath,
        );
      }

      if (notifyIfNew) {
        await notifyNewVersionOnce(candidate);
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

  Future<void> notifyNewVersionOnce(AppUpdateInfo info) async {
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

  Future<Directory> _getPersistentUpdateDir() async {
    if (Platform.isAndroid) {
      try {
        return await getApplicationSupportDirectory();
      } catch (_) {}
    }
    return await getTemporaryDirectory();
  }

  Future<String> _getUpdateApkPath(AppUpdateInfo info) async {
    final baseDir = await _getPersistentUpdateDir();
    final safeVer = info.version.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    return '${baseDir.path}/vnedu_tools_dnt_v$safeVer.apk';
  }

  Future<void> _cleanupOldApkFiles({String? keepFileName}) async {
    try {
      final dirs = <Directory>[await _getPersistentUpdateDir()];
      if (Platform.isAndroid) {
        try {
          final extCaches = await getExternalCacheDirectories();
          if (extCaches != null && extCaches.isNotEmpty) {
            dirs.add(extCaches.first);
          }
        } catch (_) {}
      }
      for (final d in dirs) {
        if (!d.existsSync()) continue;
        for (final ent in d.listSync()) {
          if (ent is! File) continue;
          final name = ent.uri.pathSegments.isNotEmpty ? ent.uri.pathSegments.last : '';
          if (!name.startsWith('vnedu_tools_dnt_v')) continue;
          if (!name.endsWith('.apk') && !name.endsWith('.apk.part')) continue;
          if (keepFileName != null &&
              (name == keepFileName || name == '$keepFileName.part')) {
            continue;
          }
          try {
            await ent.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  Future<String?> getDownloadedApkPathIfReady(AppUpdateInfo info) async {
    try {
      final path = await _getUpdateApkPath(info);
      final f = File(path);
      if (!f.existsSync()) return null;
      final len = f.lengthSync();
      if (len < 5 * 1024 * 1024 ||
          (info.apkSizeBytes > 0 && len != info.apkSizeBytes)) {
        try {
          await f.delete();
        } catch (_) {}
        return null;
      }
      if (Platform.isAndroid) {
        final ok = await BackgroundPermissionService.instance.verifyApkIntegrity(
          filePath: path,
          expectedSize: info.apkSizeBytes,
          expectedSha256: info.apkSha256,
        );
        if (!ok) {
          try {
            await f.delete();
          } catch (_) {}
          return null;
        }
      }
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
      if (Platform.isAndroid &&
          resolvedPath != null &&
          resolvedPath.isNotEmpty) {
        postedNative = await BackgroundPermissionService.instance
            .showUpdateReadyNotification(
          version: info.version,
          apkPath: resolvedPath,
        );
      }

      if (!postedNative) {
        final plugin = FlutterLocalNotificationsPlugin();
        const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
        await plugin
            .initialize(const InitializationSettings(android: androidInit));

        const androidDetails = AndroidNotificationDetails(
          _updateChannelId,
          'Cập nhật phiên bản mới',
          channelDescription:
              'Thông báo khi có phiên bản mới của VnEdu Tools DNT',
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

  void cancelActiveDownload() {
    _cancelRequested = true;
    try {
      _activeHttpClient?.close();
    } catch (_) {}
    _activeHttpClient = null;
    downloadState.value = const AppUpdateDownloadState();
    _cancelDownloadProgressNotif();
  }

  /// Tải sẵn tệp APK ở nền vào tệp tạm rồi đổi tên nguyên tử khi hoàn tất.
  /// Chia sẻ tiến trình thời gian thực qua [downloadState] để người dùng có thể
  /// thu gọn hộp thoại và tiếp tục sử dụng ứng dụng bình thường.
  Future<String?> downloadApkSilently(AppUpdateInfo info) async {
    final ready = await getDownloadedApkPathIfReady(info);
    if (ready != null) {
      downloadState.value = AppUpdateDownloadState(
        isDownloading: false,
        version: info.version,
        receivedBytes: info.apkSizeBytes,
        totalBytes: info.apkSizeBytes,
        progress: 1.0,
        downloadedPath: ready,
      );
      await notifyReadyToInstallOnce(info, apkPath: ready);
      return ready;
    }

    if (_activeDownloadFuture != null && _activeDownloadVersion == info.version) {
      return _activeDownloadFuture;
    }

    _cancelRequested = false;
    _activeDownloadVersion = info.version;
    final fut = _doSharedDownload(info);
    _activeDownloadFuture = fut;
    try {
      return await fut;
    } finally {
      if (identical(_activeDownloadFuture, fut)) {
        _activeDownloadFuture = null;
        _activeDownloadVersion = null;
      }
    }
  }

  Future<String?> _doSharedDownload(AppUpdateInfo info) async {
    final finalPath = await _getUpdateApkPath(info);
    final keepName = File(finalPath).uri.pathSegments.last;
    unawaited(_cleanupOldApkFiles(keepFileName: keepName));
    final partFile = File('$finalPath.part');
    int totalBytes = info.apkSizeBytes;

    for (int attempt = 0; attempt < 3; attempt++) {
      if (_cancelRequested) {
        await _cancelDownloadProgressNotif();
        downloadState.value = const AppUpdateDownloadState();
        return null;
      }

      final client = http.Client();
      _activeHttpClient = client;
      IOSink? sink;
      try {
        int existingLen = 0;
        if (partFile.existsSync()) {
          existingLen = partFile.lengthSync();
          if (info.apkSizeBytes > 0 && existingLen >= info.apkSizeBytes) {
            try {
              await partFile.delete();
            } catch (_) {}
            existingLen = 0;
          }
        }

        downloadState.value = AppUpdateDownloadState(
          isDownloading: true,
          version: info.version,
          receivedBytes: existingLen,
          totalBytes: totalBytes,
          progress: totalBytes > 0 ? (existingLen / totalBytes).clamp(0.0, 1.0) : 0.0,
        );
        unawaited(_showDownloadProgressNotif(info.version, existingLen, totalBytes));

        final req = http.Request('GET', Uri.parse(info.apkDownloadUrl));
        req.headers['User-Agent'] = 'VnEdu-Tools-DNT-Mobile/$kAppVersion';
        if (existingLen > 0) {
          req.headers['Range'] = 'bytes=$existingLen-';
        }
        final streamed =
            await client.send(req).timeout(const Duration(seconds: 30));
        if (streamed.statusCode == 416) {
          try {
            if (partFile.existsSync()) await partFile.delete();
          } catch (_) {}
          continue;
        }
        if (streamed.statusCode != 200 && streamed.statusCode != 206) {
          throw Exception('HTTP ${streamed.statusCode}');
        }

        // Fail-Fast Lớp 1 (0%): Kiểm tra Header trước khi ghi bất kỳ byte nào
        final contentType = (streamed.headers['content-type'] ?? '').toLowerCase();
        if (contentType.startsWith('text/') || contentType.contains('application/json')) {
          try {
            if (partFile.existsSync()) await partFile.delete();
          } catch (_) {}
          throw Exception('invalid_content_type:$contentType');
        }

        final isResumed = streamed.statusCode == 206 && existingLen > 0;
        int received = isResumed ? existingLen : 0;
        final contentLen = streamed.contentLength ?? 0;
        if (contentLen > 0) {
          final predictedTotal = isResumed ? (existingLen + contentLen) : contentLen;
          if (info.apkSizeBytes > 0 && predictedTotal != info.apkSizeBytes) {
            try {
              if (partFile.existsSync()) await partFile.delete();
            } catch (_) {}
            throw Exception('size_header_mismatch:$predictedTotal!=${info.apkSizeBytes}');
          }
          totalBytes = predictedTotal;
        }

        final activeSink = partFile.openWrite(
          mode: isResumed ? FileMode.append : FileMode.write,
        );
        sink = activeSink;
        int lastEmitMs = 0;
        int lastNotifMs = 0;
        final headerProbe = <int>[];
        bool headerVerified = isResumed;

        await for (final chunk in streamed.stream.timeout(const Duration(seconds: 30))) {
          if (_cancelRequested) {
            throw Exception('cancelled');
          }
          // Fail-Fast Lớp 2 (< 1 giây): Kiểm tra ngay 4 byte chữ ký ZIP/APK ở gói đầu tiên
          if (!headerVerified && chunk.isNotEmpty) {
            for (final b in chunk) {
              headerProbe.add(b);
              if (headerProbe.length >= 4) break;
            }
            if (headerProbe.length >= 4) {
              final validPk = headerProbe[0] == 0x50 &&
                  headerProbe[1] == 0x4B &&
                  headerProbe[2] == 0x03 &&
                  headerProbe[3] == 0x04;
              if (!validPk) {
                await activeSink.close();
                sink = null;
                try {
                  if (partFile.existsSync()) await partFile.delete();
                } catch (_) {}
                throw Exception('invalid_apk_magic_early');
              }
              headerVerified = true;
            }
          }
          activeSink.add(chunk);
          received += chunk.length;
          // Fail-Fast giữa luồng: ngắt ngay nếu vượt dung lượng chuẩn
          if (info.apkSizeBytes > 0 && received > info.apkSizeBytes) {
            await activeSink.close();
            sink = null;
            try {
              if (partFile.existsSync()) await partFile.delete();
            } catch (_) {}
            throw Exception('size_overflow:$received>${info.apkSizeBytes}');
          }
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (nowMs - lastEmitMs >= 160) {
            lastEmitMs = nowMs;
            downloadState.value = AppUpdateDownloadState(
              isDownloading: true,
              version: info.version,
              receivedBytes: received,
              totalBytes: totalBytes,
              progress:
                  totalBytes > 0 ? (received / totalBytes).clamp(0.0, 1.0) : null,
            );
          }
          if (nowMs - lastNotifMs >= 1600) {
            lastNotifMs = nowMs;
            unawaited(_showDownloadProgressNotif(info.version, received, totalBytes));
          }
        }
        await activeSink.flush();
        await activeSink.close();
        sink = null;

        if (_cancelRequested) {
          await _cancelDownloadProgressNotif();
          downloadState.value = const AppUpdateDownloadState();
          return null;
        }

        // Đối chiếu toàn vẹn ở tầng native: đúng dung lượng + SHA-256 + cấu trúc gói APK thật
        final expectedTotal = info.apkSizeBytes > 0 ? info.apkSizeBytes : totalBytes;
        bool integrityOk = received >= 5 * 1024 * 1024 &&
            (expectedTotal <= 0 || received == expectedTotal);
        if (integrityOk && Platform.isAndroid) {
          integrityOk = await BackgroundPermissionService.instance.verifyApkIntegrity(
            filePath: partFile.path,
            expectedSize: expectedTotal,
            expectedSha256: info.apkSha256,
          );
        }

        if (!integrityOk) {
          // Luôn xóa file .part hỏng trước khi tải lại từ đầu (không nối đè lên file lỗi)
          try {
            if (partFile.existsSync()) await partFile.delete();
          } catch (_) {}
          if (attempt < 2) {
            await Future.delayed(const Duration(seconds: 2));
            continue;
          }
          await _cancelDownloadProgressNotif();
          downloadState.value = AppUpdateDownloadState(
            isDownloading: false,
            version: info.version,
            error: 'Tệp tải về bị lỗi kiểm tra toàn vẹn sau 3 lần thử. Vui lòng thử lại.',
          );
          return null;
        }

        final target = File(finalPath);
        if (target.existsSync()) {
          try {
            await target.delete();
          } catch (_) {}
        }
        await partFile.rename(finalPath);

        await _cancelDownloadProgressNotif();
        downloadState.value = AppUpdateDownloadState(
          isDownloading: false,
          version: info.version,
          receivedBytes: received,
          totalBytes: totalBytes > 0 ? totalBytes : received,
          progress: 1.0,
          downloadedPath: finalPath,
        );

        await notifyReadyToInstallOnce(info, apkPath: finalPath);
        return finalPath;
      } catch (_) {
        try {
          await sink?.close();
        } catch (_) {}
        if (_cancelRequested) {
          try {
            if (partFile.existsSync()) await partFile.delete();
          } catch (_) {}
          await _cancelDownloadProgressNotif();
          downloadState.value = const AppUpdateDownloadState();
          return null;
        }
        if (attempt < 2) {
          await Future.delayed(const Duration(seconds: 3));
          continue;
        }
        await _cancelDownloadProgressNotif();
        downloadState.value = AppUpdateDownloadState(
          isDownloading: false,
          version: info.version,
          error: 'Tải bản cập nhật thất bại. Vui lòng kiểm tra mạng và thử lại.',
        );
        return null;
      } finally {
        client.close();
        if (identical(_activeHttpClient, client)) {
          _activeHttpClient = null;
        }
      }
    }
    return null;
  }

  Future<void> showUpdateDialog(
    BuildContext context,
    AppUpdateInfo info, {
    bool isAutoPrompt = false,
  }) async {
    if (!context.mounted) return;

    final existingPath = await getDownloadedApkPathIfReady(info);
    if (!context.mounted) return;
    if (existingPath != null && !downloadState.value.isDownloading) {
      downloadState.value = AppUpdateDownloadState(
        isDownloading: false,
        version: info.version,
        receivedBytes: info.apkSizeBytes,
        totalBytes: info.apkSizeBytes,
        progress: 1.0,
        downloadedPath: existingPath,
      );
    }

    String? installStatusText;
    String? installErrorText;
    bool waitingInstallPerm = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final cs = Theme.of(ctx).colorScheme;
            final isDark = Theme.of(ctx).brightness == Brightness.dark;

            Future<void> triggerInstall(String path) async {
              final res =
                  await BackgroundPermissionService.instance.installApk(path);
              if (!ctx.mounted) return;
              if (res == 'ok') {
                setDialogState(() {
                  waitingInstallPerm = false;
                  installStatusText = 'Đang mở trình cài đặt Android...';
                  installErrorText = null;
                });
              } else if (res == 'need_permission') {
                setDialogState(() {
                  waitingInstallPerm = true;
                  installStatusText =
                      'Hãy bật "Cho phép cài đặt từ nguồn này", sau đó bấm Cài đặt ngay.';
                  installErrorText = null;
                });
              } else {
                setDialogState(() {
                  installErrorText =
                      'Không thể mở trình cài đặt. Vui lòng thử lại.';
                });
              }
            }

            return ValueListenableBuilder<AppUpdateDownloadState>(
              valueListenable: downloadState,
              builder: (ctx, dl, _) {
                final isDownloadingThis = dl.isDownloadingFor(info.version);
                final readyPath = dl.isReadyFor(info.version)
                    ? dl.downloadedPath
                    : (existingPath != null && File(existingPath).existsSync()
                        ? existingPath
                        : null);
                final isReady = !isDownloadingThis && readyPath != null;
                final dlError =
                    dl.version == info.version ? dl.error : null;

                final receivedMb =
                    (dl.receivedBytes / (1024 * 1024)).toStringAsFixed(1);
                final totalBytes =
                    dl.totalBytes > 0 ? dl.totalBytes : info.apkSizeBytes;
                final totalMb = totalBytes > 0
                    ? (totalBytes / (1024 * 1024)).toStringAsFixed(1)
                    : '';

                return Dialog(
                  insetPadding:
                      const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Header gọn đẹp + nút X thu gọn nhanh
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    Color(0xFF0284C7),
                                    Color(0xFF2563EB),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.system_update_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isReady
                                        ? 'Sẵn sàng cập nhật'
                                        : 'Có phiên bản mới',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: cs.primaryContainer
                                              .withValues(alpha: 0.8),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          'v$kAppVersion → v${info.version}',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: cs.onPrimaryContainer,
                                          ),
                                        ),
                                      ),
                                      if (info.sizeLabel.isNotEmpty)
                                        Text(
                                          info.sizeLabel,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 32,
                              ),
                              tooltip: isDownloadingThis
                                  ? 'Thu gọn (tiếp tục tải nền)'
                                  : 'Đóng',
                              onPressed: () {
                                if (!isDownloadingThis && isAutoPrompt) {
                                  markDismissed(info.version);
                                }
                                Navigator.of(ctx).pop();
                              },
                              icon: Icon(
                                Icons.close_rounded,
                                size: 20,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        // Nội dung điểm mới gọn, sạch (không hiện markdown/tên file APK)
                        if (info.noteItems.isNotEmpty) ...[
                          Container(
                            width: double.infinity,
                            constraints: const BoxConstraints(maxHeight: 140),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.05)
                                  : cs.surfaceContainerHighest
                                      .withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (int i = 0;
                                      i < info.noteItems.length;
                                      i++) ...[
                                    if (i > 0) const SizedBox(height: 5),
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 6,
                                            right: 7,
                                          ),
                                          child: Container(
                                            width: 5,
                                            height: 5,
                                            decoration: BoxDecoration(
                                              color: cs.primary,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          child: Text(
                                            info.noteItems[i],
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              height: 1.38,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ] else ...[
                          Text(
                            'Bản cập nhật mới giúp cải thiện hiệu năng, sửa lỗi và nâng cao độ ổn định.',
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],

                        // Tiến trình tải (không khóa màn hình)
                        if (isDownloadingThis) ...[
                          const SizedBox(height: 14),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: dl.progress,
                              minHeight: 7,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                totalMb.isNotEmpty
                                    ? 'Đang tải $receivedMb / $totalMb MB'
                                    : 'Đang tải $receivedMb MB',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              Text(
                                dl.progress != null ? '${dl.percent}%' : '...',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: cs.primary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Bạn có thể bấm "Tải nền" để dùng ứng dụng bình thường.',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontStyle: FontStyle.italic,
                              color: cs.onSurfaceVariant.withValues(alpha: 0.85),
                            ),
                          ),
                        ],

                        if (isReady &&
                            installStatusText == null &&
                            installErrorText == null) ...[
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Row(
                              children: [
                                Icon(
                                  Icons.check_circle_rounded,
                                  size: 16,
                                  color: Color(0xFF10B981),
                                ),
                                SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    'Đã tải sẵn bản cài đặt — chạm nút bên dưới để cập nhật ngay.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF10B981),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        if (installStatusText != null &&
                            !isDownloadingThis) ...[
                          const SizedBox(height: 10),
                          Text(
                            installStatusText!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: waitingInstallPerm
                                  ? Colors.orange.shade700
                                  : cs.primary,
                            ),
                          ),
                        ],

                        if (installErrorText != null ||
                            (dlError != null && !isDownloadingThis)) ...[
                          const SizedBox(height: 8),
                          Text(
                            installErrorText ?? dlError!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: cs.error,
                            ),
                          ),
                        ],

                        const SizedBox(height: 14),

                        // Hàng nút gọn, cân đối
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (isDownloadingThis) ...[
                              TextButton(
                                onPressed: () {
                                  cancelActiveDownload();
                                  Navigator.of(ctx).pop();
                                },
                                child: Text(
                                  'Hủy tải',
                                  style: TextStyle(color: cs.error),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                onPressed: () => Navigator.of(ctx).pop(),
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 18,
                                ),
                                label: const Text('Tải nền'),
                              ),
                            ] else if (isReady) ...[
                              TextButton(
                                onPressed: () {
                                  if (isAutoPrompt) {
                                    markDismissed(info.version);
                                  }
                                  Navigator.of(ctx).pop();
                                },
                                child: const Text('Để sau'),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF059669),
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: () => triggerInstall(readyPath),
                                icon: const Icon(
                                  Icons.install_mobile_rounded,
                                  size: 18,
                                ),
                                label: const Text('Cài đặt ngay'),
                              ),
                            ] else ...[
                              TextButton(
                                onPressed: () {
                                  if (isAutoPrompt) {
                                    markDismissed(info.version);
                                  }
                                  Navigator.of(ctx).pop();
                                },
                                child: const Text('Để sau'),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                onPressed: () async {
                                  setDialogState(() {
                                    installErrorText = null;
                                    installStatusText = null;
                                  });
                                  final saved =
                                      await downloadApkSilently(info);
                                  if (saved != null && ctx.mounted) {
                                    await triggerInstall(saved);
                                  }
                                },
                                icon: const Icon(
                                  Icons.download_rounded,
                                  size: 18,
                                ),
                                label: const Text('Tải & Cập nhật'),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}
