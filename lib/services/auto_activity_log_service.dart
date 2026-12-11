import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class AutoActivityLogEntry {
  final String id;
  final DateTime timestamp;
  final String category; // 'lbg', 'sdb', 'alarm', 'sync', 'soket', 'other'
  final String title;
  final String detail;
  final String status; // 'success', 'warning', 'error'

  const AutoActivityLogEntry({
    required this.id,
    required this.timestamp,
    required this.category,
    required this.title,
    this.detail = '',
    this.status = 'success',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        'category': category,
        'title': title,
        'detail': detail,
        'status': status,
      };

  factory AutoActivityLogEntry.fromJson(Map<String, dynamic> json) {
    final ts = DateTime.tryParse((json['timestamp'] ?? '').toString()) ??
        DateTime.now();
    return AutoActivityLogEntry(
      id: (json['id'] ?? ts.microsecondsSinceEpoch.toString()).toString(),
      timestamp: ts,
      category: (json['category'] ?? 'other').toString(),
      title: (json['title'] ?? '').toString(),
      detail: (json['detail'] ?? '').toString(),
      status: (json['status'] ?? 'success').toString(),
    );
  }
}

class AutoActivityLogService {
  static const String _prefsKey = 'dnt_auto_activity_logs_v1';
  static const int _maxEntries = 300;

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
      final entry = AutoActivityLogEntry(
        id: '${now.microsecondsSinceEpoch}_${list.length}',
        timestamp: now,
        category: category,
        title: title.trim(),
        detail: detail.trim(),
        status: status,
      );
      final updated = <AutoActivityLogEntry>[entry, ...list];
      if (updated.length > _maxEntries) {
        updated.removeRange(_maxEntries, updated.length);
      }
      await prefs.setString(
        _prefsKey,
        jsonEncode(updated.map((e) => e.toJson()).toList()),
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

  static String categoryLabel(String category) {
    switch (category) {
      case 'lbg':
        return 'Lịch báo giảng';
      case 'sdb':
        return 'Ký SĐB';
      case 'alarm':
        return 'Báo thức & Nhắc';
      case 'sync':
        return 'Đồng bộ';
      case 'soket':
        return 'Sơ kết GVCN';
      default:
        return 'Hệ thống';
    }
  }
}
