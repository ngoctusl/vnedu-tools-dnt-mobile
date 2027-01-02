import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';

/// Phiên bản lược đồ lưu trữ cục bộ; tăng số này sẽ tự vô hiệu hóa cache cũ không tương thích.
const int kStorageSchemaVersion = 2;

/// Tiện ích lưu trữ cục bộ an toàn:
/// - Ghi tệp nguyên tử qua tệp tạm `.tmp` rồi rename() để chống hỏng dữ liệu khi tắt app đột ngột.
/// - Dọn thư mục cache theo cơ chế LRU + TTL (giữ giới hạn dung lượng & tự xóa tệp quá hạn).
/// - Đọc/ghi JSON có gắn [kStorageSchemaVersion] trong SharedPreferences, tự xóa nếu hỏng.
class SafeLocalStorage {
  SafeLocalStorage._();

  /// Ghi tệp an toàn qua file tạm `.tmp` rồi đổi tên nguyên tử.
  static Future<void> writeAtomicString(File target, String content) async {
    final parent = target.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsString(content, flush: true);
    if (await target.exists()) {
      await target.delete();
    }
    await tmp.rename(target.path);
  }

  /// Ghi tệp nhị phân an toàn qua file tạm `.tmp` rồi đổi tên nguyên tử.
  static Future<void> writeAtomicBytes(File target, List<int> bytes) async {
    final parent = target.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    if (await target.exists()) {
      await target.delete();
    }
    await tmp.rename(target.path);
  }

  /// Dọn thư mục cache theo chính sách TTL (tuổi tối đa) & LRU (giữ tối đa [maxFiles] tệp mới nhất).
  static Future<int> pruneCacheDirectory(
    Directory dir, {
    int maxFiles = 60,
    Duration maxAge = const Duration(days: 7),
  }) async {
    if (!await dir.exists()) return 0;
    int removed = 0;
    final now = DateTime.now();
    final entries = <MapEntry<File, DateTime>>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      try {
        if (entity.path.endsWith('.tmp')) {
          await entity.delete();
          removed++;
          continue;
        }
        final stat = await entity.stat();
        if (now.difference(stat.modified) > maxAge) {
          await entity.delete();
          removed++;
        } else {
          entries.add(MapEntry(entity, stat.modified));
        }
      } catch (_) {}
    }

    if (entries.length > maxFiles) {
      entries.sort((a, b) => b.value.compareTo(a.value));
      for (final old in entries.skip(maxFiles)) {
        try {
          await old.key.delete();
          removed++;
        } catch (_) {}
      }
    }
    return removed;
  }

  /// Lưu JSON kèm [kStorageSchemaVersion] & timestamp UTC vào SharedPreferences.
  static Future<void> writeVersionedJson(
    SharedPreferences sp,
    String key,
    dynamic payload,
  ) async {
    final envelope = <String, dynamic>{
      'v': kStorageSchemaVersion,
      'ts': DateTime.now().toUtc().toIso8601String(),
      'data': payload,
    };
    await sp.setString(key, jsonEncode(envelope));
  }

  /// Đọc JSON có kiểm tra [kStorageSchemaVersion] & TTL; nếu hỏng hoặc lệch phiên bản sẽ tự xóa.
  static Future<dynamic> readVersionedJson(
    SharedPreferences sp,
    String key, {
    Duration? maxAge,
  }) async {
    final raw = sp.getString(key);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        await sp.remove(key);
        return null;
      }
      if (decoded['v'] != kStorageSchemaVersion) {
        await sp.remove(key);
        return null;
      }
      if (maxAge != null && decoded['ts'] is String) {
        final savedAt = DateTime.tryParse(decoded['ts'] as String);
        if (savedAt == null || DateTime.now().toUtc().difference(savedAt) > maxAge) {
          await sp.remove(key);
          return null;
        }
      }
      return decoded['data'];
    } catch (_) {
      try {
        await sp.remove(key);
      } catch (_) {}
      return null;
    }
  }
}
