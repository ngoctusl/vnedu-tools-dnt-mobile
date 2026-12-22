import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_version.dart';
import 'auto_activity_log_service.dart';
import 'daily_reminder_service.dart';
import 'lesson_alarm_service.dart';
import 'extension_storage_service.dart';
import 'offline_cache_service.dart';

class BackupInspectResult {
  final bool ok;
  final String? error;
  final String appVersion;
  final String exportedAt;
  final int keyCount;
  final List<String> sections;

  const BackupInspectResult({
    required this.ok,
    this.error,
    this.appVersion = '',
    this.exportedAt = '',
    this.keyCount = 0,
    this.sections = const [],
  });
}

class BackupRestoreResult {
  final bool ok;
  final String message;
  final int restoredCount;

  const BackupRestoreResult({
    required this.ok,
    required this.message,
    this.restoredCount = 0,
  });
}

class ConfigBackupService {
  ConfigBackupService._();
  static final ConfigBackupService instance = ConfigBackupService._();

  static const String _appMarker = 'VnEdu_Tools_DNT_Mobile';

  /// Keys that must NEVER be exported or overwritten (credentials & large transient caches).
  static bool _isExcludedKey(String key) {
    final lower = key.toLowerCase();
    // Never export account passwords / vault / personal API keys / update caches
    if (lower.contains('accounts_vault') ||
        lower.contains('dnt_vnedu_accounts') ||
        lower.contains('password') ||
        lower.contains('gemini_api_key') ||
        lower.contains('api_key') ||
        lower == 'dnt_update_api_cached_json' ||
        lower == 'dnt_app_update_progress_v1') {
      return true;
    }
    // Skip heavy transient lesson / SDB / activity log caches
    const skipExact = <String>{
      'dnt_ext_store__sdbSignedData',
      'dnt_ext_store__sdbSchoolData',
      'dnt_ext_store__sdbWeekCache',
      'dnt_ext_store__sdbSignedProgress',
      'dnt_ext_store__schoolClassesInfo',
      'dnt_ext_store__schoolWeeks',
      'dnt_ext_store__schoolLeadershipRoles',
    };
    if (skipExact.contains(key)) return true;
    if (lower.startsWith('dnt_offline_cache_') ||
        lower.startsWith('dnt_auto_activity_log') ||
        lower.startsWith('face_embeddings_')) {
      return true;
    }
    return false;
  }

  static List<String> _detectSections(Iterable<String> keys) {
    final out = <String>[];
    final list = keys.toList();
    if (list.any((k) =>
        k.contains('schoolOvertimeConfig') || k.contains('sdbSalaryConfig'))) {
      out.add('Thừa giờ & phụ cấp');
    }
    if (list.any((k) => k.contains('lesson_bell') || k.contains('alarm'))) {
      out.add('Báo thức & môn dạy chính');
    }
    if (list.any((k) => k.contains('daily_reminder'))) {
      out.add('Nhắc việc hằng ngày');
    }
    if (list.any((k) => k.contains('giao_an') || k.contains('gadt'))) {
      out.add('Quản lý Giáo án');
    }
    if (list.any((k) => k.contains('auto_create_lbg') || k.contains('lbg'))) {
      out.add('Lịch báo giảng');
    }
    if (list.any((k) =>
        k.startsWith('teacher_gradebook_') || k == 'dnt_sdgv_tx_cols_map_v1')) {
      out.add('Sổ điểm giáo viên');
    }
    if (list.any((k) => k.contains('handwriting_docs'))) {
      out.add('Scan tài liệu & chữ viết tay');
    }
    if (list.any((k) => k.startsWith('dnt_ext_store__'))) {
      out.add('Cài đặt tiện ích vnEdu');
    }
    if (out.isEmpty && list.isNotEmpty) {
      out.add('Cài đặt ứng dụng');
    }
    return out;
  }

  Future<Map<String, dynamic>> buildBackupPayload() async {
    final prefs = await SharedPreferences.getInstance();
    final entries = <String, Map<String, dynamic>>{};

    final keys = prefs.getKeys().toList()..sort();
    for (final k in keys) {
      if (_isExcludedKey(k)) continue;
      final val = prefs.get(k);
      if (val is String) {
        // Safety cap: skip huge single cached blobs (> 350 KB)
        if (val.length > 350000) continue;
        entries[k] = {'t': 's', 'v': val};
      } else if (val is bool) {
        entries[k] = {'t': 'b', 'v': val};
      } else if (val is int) {
        entries[k] = {'t': 'i', 'v': val};
      } else if (val is double) {
        entries[k] = {'t': 'd', 'v': val};
      } else if (val is List<String>) {
        entries[k] = {'t': 'l', 'v': val};
      }
    }

    final sections = _detectSections(entries.keys);
    return {
      'app': _appMarker,
      'schemaVersion': 1,
      'appVersion': kAppVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'keyCount': entries.length,
      'sections': sections,
      'prefs': entries,
    };
  }

  Future<String> exportJsonString({bool pretty = true}) async {
    final payload = await buildBackupPayload();
    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(payload);
    }
    return jsonEncode(payload);
  }

  Future<Map<String, dynamic>> shareBackupFile() async {
    final payload = await buildBackupPayload();
    final jsonStr = const JsonEncoder.withIndent('  ').convert(payload);
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}';
    final fileName = 'VnEdu_Tools_DNT_Backup_$stamp.json';

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(jsonStr, flush: true);

    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/json')],
      subject: 'Sao lưu cấu hình VnEdu Tools DNT v$kAppVersion',
      text:
          'File sao lưu cấu hình VnEdu Tools DNT (${payload['keyCount']} mục cài đặt).',
    );

    await AutoActivityLogService.log(
      category: 'sync',
      title: 'Xuất file sao lưu cấu hình',
      detail: '$fileName (${payload['keyCount']} mục cài đặt)',
    );

    return {
      'ok': true,
      'fileName': fileName,
      'keyCount': payload['keyCount'],
    };
  }

  BackupInspectResult inspectBackupJson(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return const BackupInspectResult(
        ok: false,
        error: 'Nội dung sao lưu đang trống.',
      );
    }
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map<String, dynamic>) {
        return const BackupInspectResult(
          ok: false,
          error: 'Định dạng JSON không hợp lệ.',
        );
      }
      if (decoded['app'] != _appMarker || decoded['prefs'] is! Map) {
        return const BackupInspectResult(
          ok: false,
          error: 'Đây không phải tệp sao lưu của VnEdu Tools DNT.',
        );
      }
      final prefsMap = decoded['prefs'] as Map;
      final validKeys = prefsMap.keys
          .map((e) => e.toString())
          .where((k) => !_isExcludedKey(k))
          .toList();
      final sections = _detectSections(validKeys);

      String formattedDate = (decoded['exportedAt'] ?? '').toString();
      try {
        final dt = DateTime.parse(formattedDate).toLocal();
        String two(int n) => n.toString().padLeft(2, '0');
        formattedDate =
            '${two(dt.hour)}:${two(dt.minute)} ${two(dt.day)}/${two(dt.month)}/${dt.year}';
      } catch (_) {}

      return BackupInspectResult(
        ok: true,
        appVersion: (decoded['appVersion'] ?? '').toString(),
        exportedAt: formattedDate,
        keyCount: validKeys.length,
        sections: sections,
      );
    } catch (e) {
      return BackupInspectResult(
        ok: false,
        error: 'Không đọc được tệp sao lưu: $e',
      );
    }
  }

  Future<BackupRestoreResult> restoreFromJsonString(String raw) async {
    final inspect = inspectBackupJson(raw);
    if (!inspect.ok) {
      return BackupRestoreResult(
        ok: false,
        message: inspect.error ?? 'Tệp sao lưu không hợp lệ.',
      );
    }

    try {
      final decoded = jsonDecode(raw.trim()) as Map<String, dynamic>;
      final prefsMap = decoded['prefs'] as Map;
      final prefs = await SharedPreferences.getInstance();
      int restored = 0;

      for (final entry in prefsMap.entries) {
        final key = entry.key.toString();
        if (_isExcludedKey(key)) continue;
        final item = entry.value;
        if (item is! Map) continue;
        final t = (item['t'] ?? '').toString();
        final v = item['v'];
        if (t == 's' && v is String) {
          await prefs.setString(key, v);
          restored++;
        } else if (t == 'b' && v is bool) {
          await prefs.setBool(key, v);
          restored++;
        } else if (t == 'i' && v is num) {
          await prefs.setInt(key, v.toInt());
          restored++;
        } else if (t == 'd' && v is num) {
          await prefs.setDouble(key, v.toDouble());
          restored++;
        } else if (t == 'l' && v is List) {
          await prefs.setStringList(
            key,
            v.map((e) => e.toString()).toList(),
          );
          restored++;
        }
      }

      // Reschedule daily reminders if restored
      try {
        final drSettings = await DailyReminderService.instance.loadSettings();
        final bellSettings = await LessonAlarmService.instance.loadSettings();
        final offlineData = await OfflineCacheService(ExtensionStorageService()).loadDashboardData();
        await DailyReminderService.instance.rescheduleAll(
          settings: drSettings,
          bellSettings: bellSettings,
          data: offlineData,
        );
      } catch (_) {}

      await AutoActivityLogService.log(
        category: 'sync',
        title: 'Khôi phục cấu hình từ bản sao lưu',
        detail:
            'Đã khôi phục $restored mục (${inspect.sections.join(', ')})',
      );

      return BackupRestoreResult(
        ok: true,
        restoredCount: restored,
        message:
            'Đã khôi phục thành công $restored mục cấu hình! Bạn nên khởi động lại ứng dụng để mọi tab tải lại đồng bộ.',
      );
    } catch (e) {
      return BackupRestoreResult(
        ok: false,
        message: 'Lỗi khi khôi phục cấu hình: $e',
      );
    }
  }
}
