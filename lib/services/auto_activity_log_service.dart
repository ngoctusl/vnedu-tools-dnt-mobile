import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../app_version.dart';

class AutoActivityLogEntry {
  final String id;
  final DateTime timestamp;
  final DateTime? firstTimestamp;
  final String category; // 'error', 'sdb', 'kyso', 'lbg', 'giaoan', 'soket', 'alarm', 'sync', 'other'
  final String title;
  final String detail;
  final String status; // 'success', 'warning', 'error'
  final int count;

  const AutoActivityLogEntry({
    required this.id,
    required this.timestamp,
    this.firstTimestamp,
    required this.category,
    required this.title,
    this.detail = '',
    this.status = 'success',
    this.count = 1,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        if (firstTimestamp != null)
          'firstTimestamp': firstTimestamp!.toIso8601String(),
        'category': category,
        'title': title,
        'detail': detail,
        'status': status,
        'count': count,
      };

  factory AutoActivityLogEntry.fromJson(Map<String, dynamic> json) {
    final ts = DateTime.tryParse((json['timestamp'] ?? '').toString()) ??
        DateTime.now();
    final fts = json['firstTimestamp'] != null
        ? DateTime.tryParse(json['firstTimestamp'].toString())
        : null;
    final rawCount = (json['count'] as num?)?.toInt() ?? 1;
    return AutoActivityLogEntry(
      id: (json['id'] ?? ts.microsecondsSinceEpoch.toString()).toString(),
      timestamp: ts,
      firstTimestamp: fts,
      category: (json['category'] ?? 'other').toString(),
      title: (json['title'] ?? '').toString(),
      detail: (json['detail'] ?? '').toString(),
      status: (json['status'] ?? 'success').toString(),
      count: rawCount < 1 ? 1 : rawCount,
    );
  }
}

class AutoActivityLogService {
  static const String _prefsKey = 'dnt_auto_activity_logs_v1';
  static const int _maxEntries = 400;

  static String _lastErrSig = '';
  static DateTime? _lastErrTime;

  static const List<String> orderedCategories = [
    'error',
    'sdb',
    'kyso',
    'lbg',
    'giaoan',
    'soket',
    'alarm',
    'sync',
    'other',
  ];

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static String _groupKeyForMerge(String category, String title, String status) {
    final tNorm = title.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    // Với nhóm Đồng bộ thành công trong cùng ngày, tự động gom chung lại để tránh tràn nhật ký
    if (category == 'sync' && status == 'success') {
      return 'sync||success';
    }
    return '$category||$status||$tNorm';
  }

  static Future<void> log({
    required String category,
    required String title,
    String detail = '',
    String status = 'success',
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = await loadLogs();
      final now = DateTime.now();
      final cleanTitle = title.trim();
      final cleanDetail = detail.trim();
      final newKey = _groupKeyForMerge(category, cleanTitle, status);

      // Tự động gom với mục gần nhất cùng nhóm + cùng ngày + cùng loại công việc
      final matchIdx = list.indexWhere((e) =>
          _isSameDay(e.timestamp, now) &&
          _groupKeyForMerge(e.category, e.title, e.status) == newKey);

      final updated = <AutoActivityLogEntry>[...list];
      if (matchIdx >= 0) {
        final prev = updated.removeAt(matchIdx);
        String mergedDetail = cleanDetail.isNotEmpty ? cleanDetail : prev.detail;
        if (cleanDetail.isNotEmpty &&
            prev.detail.isNotEmpty &&
            prev.detail != cleanDetail &&
            !prev.detail.contains(cleanDetail)) {
          final lines = <String>[
            cleanDetail,
            ...prev.detail.split('\n').where((l) => l.trim().isNotEmpty),
          ];
          mergedDetail = lines.take(4).join('\n');
        }
        updated.insert(
          0,
          AutoActivityLogEntry(
            id: prev.id,
            timestamp: now,
            firstTimestamp: prev.firstTimestamp ?? prev.timestamp,
            category: category,
            title: cleanTitle.isNotEmpty ? cleanTitle : prev.title,
            detail: mergedDetail,
            status: status,
            count: prev.count + 1,
          ),
        );
      } else {
        updated.insert(
          0,
          AutoActivityLogEntry(
            id: '${now.microsecondsSinceEpoch}_${list.length}',
            timestamp: now,
            category: category,
            title: cleanTitle,
            detail: cleanDetail,
            status: status,
            count: 1,
          ),
        );
      }

      if (updated.length > _maxEntries) {
        updated.removeRange(_maxEntries, updated.length);
      }
      await prefs.setString(
        _prefsKey,
        jsonEncode(updated.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  /// Ghi nhật ký báo lỗi hệ thống (tự lọc trùng nhanh trong 10 giây để tránh tràn log).
  static Future<void> logError(
    String source,
    Object error, [
    StackTrace? stackTrace,
  ]) async {
    try {
      final now = DateTime.now();
      final errMsg = error.toString().trim();
      final sig = '$source::$errMsg';
      if (_lastErrSig == sig &&
          _lastErrTime != null &&
          now.difference(_lastErrTime!).inSeconds < 10) {
        return;
      }
      _lastErrSig = sig;
      _lastErrTime = now;

      String stackSnippet = '';
      if (stackTrace != null) {
        final lines = stackTrace
            .toString()
            .split('\n')
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .take(4)
            .toList();
        if (lines.isNotEmpty) {
          stackSnippet = '\n${lines.join('\n')}';
        }
      }

      await log(
        category: 'error',
        title: 'Lỗi $source (v$kAppVersion)',
        detail: '$errMsg$stackSnippet',
        status: 'error',
      );
    } catch (_) {}
  }

  static Future<List<AutoActivityLogEntry>> loadLogs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final items = <AutoActivityLogEntry>[];
      for (final it in decoded) {
        if (it is Map) {
          items.add(
            AutoActivityLogEntry.fromJson(Map<String, dynamic>.from(it)),
          );
        }
      }
      items.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return items;
    } catch (_) {
      return const [];
    }
  }

  static Future<void> clearLogs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey);
    } catch (_) {}
  }

  static Future<void> clearCategory(String category) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = await loadLogs();
      final kept = category == 'error'
          ? list.where((e) => e.category != 'error' && e.status != 'error').toList()
          : list.where((e) => e.category != category).toList();
      await prefs.setString(
        _prefsKey,
        jsonEncode(kept.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  static String categoryLabel(String category) {
    switch (category) {
      case 'error':
        return 'Báo lỗi hệ thống';
      case 'sdb':
        return 'Ký Sổ đầu bài';
      case 'kyso':
        return 'Ký số SĐB (SmartCA)';
      case 'lbg':
        return 'Lịch báo giảng';
      case 'giaoan':
        return 'Quản lý Giáo án';
      case 'soket':
        return 'Sơ kết GVCN';
      case 'alarm':
        return 'Báo thức & Nhắc nhở';
      case 'sync':
        return 'Đồng bộ dữ liệu';
      default:
        return 'Hệ thống';
    }
  }
}
