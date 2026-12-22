import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'offline_cache_service.dart';

/// Cache ảnh đại diện (avatar) học sinh cục bộ trên máy để hiển thị tức thì & offline
/// ở Tra cứu học sinh, Hồ sơ chi tiết, Điểm danh và Lớp & Ảnh.
class StudentAvatarCache {
  StudentAvatarCache._();
  static final StudentAvatarCache instance = StudentAvatarCache._();

  static const String _dirName = 'student_avatars';

  Directory? _avatarDir;
  final Set<String> _existingFiles = <String>{};
  bool _loaded = false;
  Future<void>? _loadFuture;
  bool _backfillRunning = false;

  /// Tăng mỗi khi có ảnh mới được lưu/cập nhật/xóa để các danh sách tự refresh.
  final ValueNotifier<int> versionNotifier = ValueNotifier<int>(0);
  Timer? _notifyDebounce;

  /// Gom nhiều lần cập nhật ảnh liên tiếp thành 1 lần refresh UI (tránh giật lag).
  void notifyChanged({bool immediate = false}) {
    if (immediate) {
      _notifyDebounce?.cancel();
      _notifyDebounce = null;
      versionNotifier.value++;
      return;
    }
    _notifyDebounce?.cancel();
    _notifyDebounce = Timer(const Duration(milliseconds: 250), () {
      _notifyDebounce = null;
      versionNotifier.value++;
    });
  }

  static String makeKey(String hoTen, String lop) {
    final n = OfflineCacheService.normalizeVn(hoTen).trim();
    final c = OfflineCacheService.normalizeVn(lop).trim();
    return '$n|$c';
  }

  /// Tạo tên file an toàn, cố định (FNV-1a 64-bit) từ key chuẩn hoá.
  static String _fileNameForKey(String key) {
    int h1 = 0x811c9dc5;
    int h2 = 0x01000193;
    for (int i = 0; i < key.length; i++) {
      final cu = key.codeUnitAt(i);
      h1 ^= cu;
      h1 = (h1 * 0x01000193) & 0xFFFFFFFF;
      h2 ^= (cu + i * 31);
      h2 = (h2 * 0x01000193) & 0xFFFFFFFF;
    }
    final hex1 = h1.toRadixString(16).padLeft(8, '0');
    final hex2 = h2.toRadixString(16).padLeft(8, '0');
    return 'av_${hex1}_$hex2.jpg';
  }

  Future<Directory> _ensureDir() async {
    if (_avatarDir != null) return _avatarDir!;
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/$_dirName');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _avatarDir = dir;
    return dir;
  }

  /// Nạp chỉ mục file ảnh có sẵn trên máy (rất nhanh, chỉ đọc tên file trong thư mục).
  Future<void> ensureLoaded() async {
    if (_loaded) return;
    if (_loadFuture != null) return _loadFuture!;
    _loadFuture = () async {
      try {
        final dir = await _ensureDir();
        final next = <String>{};
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is File) {
            final name = entity.path.split(Platform.pathSeparator).last;
            if (name.endsWith('.jpg')) {
              next.add(name);
            }
          }
        }
        _existingFiles
          ..clear()
          ..addAll(next);
        _loaded = true;
        versionNotifier.value++;
      } catch (_) {
        _loaded = true;
      } finally {
        _loadFuture = null;
      }
    }();
    return _loadFuture!;
  }

  /// Tra cứu đồng bộ File ảnh đại diện đã lưu (trả null nếu chưa có trên máy).
  File? getCachedFile(String hoTen, String lop) {
    if (_avatarDir == null) return null;
    final key = makeKey(hoTen, lop);
    return getCachedFileByKey(key);
  }

  File? getCachedFileByKey(String key) {
    final dir = _avatarDir;
    if (dir == null || key.isEmpty) return null;
    final fn = _fileNameForKey(key);
    if (!_existingFiles.contains(fn)) return null;
    return File('${dir.path}/$fn');
  }

  int get cachedCount => _existingFiles.length;

  /// Lưu byte ảnh đại diện học sinh vào bộ nhớ máy và xóa cache cũ trong RAM của Flutter.
  Future<File?> saveAvatarBytes({
    required String hoTen,
    required String lop,
    required Uint8List bytes,
    bool notify = true,
  }) async {
    if (bytes.length < 200) return null;
    final key = makeKey(hoTen, lop);
    if (key == '|') return null;
    try {
      await ensureLoaded();
      final dir = await _ensureDir();
      final fn = _fileNameForKey(key);
      final file = File('${dir.path}/$fn');
      final tmp = File('${dir.path}/$fn.tmp');
      await tmp.writeAsBytes(bytes);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      await tmp.rename(file.path);
      _existingFiles.add(fn);
      try {
        await FileImage(file).evict();
      } catch (_) {}
      if (notify) {
        notifyChanged();
      }
      return file;
    } catch (_) {
      return null;
    }
  }

  Future<void> deleteAvatar(String hoTen, String lop) async {
    try {
      await ensureLoaded();
      final dir = await _ensureDir();
      final fn = _fileNameForKey(makeKey(hoTen, lop));
      final file = File('${dir.path}/$fn');
      if (await file.exists()) {
        try {
          await FileImage(file).evict();
        } catch (_) {}
        await file.delete();
      }
      if (_existingFiles.remove(fn)) {
        versionNotifier.value++;
      }
    } catch (_) {}
  }

  Future<void> clearAll() async {
    try {
      final dir = await _ensureDir();
      if (await dir.exists()) {
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is File) {
            try {
              await FileImage(entity).evict();
            } catch (_) {}
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      }
      _existingFiles.clear();
      versionNotifier.value++;
    } catch (_) {}
  }

  /// Tự động tải bổ sung avatar cho các học sinh đã đồng bộ nhận diện từ trước
  /// nhưng chưa có file ảnh cục bộ (không chạy lại AI trích xuất vector).
  Future<int> backfillFromPhotoUrls(List<Map<String, String>> items) async {
    if (_backfillRunning || items.isEmpty) return 0;
    await ensureLoaded();

    final missing = <Map<String, String>>[];
    for (final it in items) {
      final hoTen = (it['hoTen'] ?? '').trim();
      final lop = (it['lop'] ?? '').trim();
      final url = (it['photoUrl'] ?? '').trim();
      if (hoTen.isEmpty || !url.startsWith('http')) continue;
      if (getCachedFile(hoTen, lop) != null) continue;
      missing.add(it);
    }
    if (missing.isEmpty) return 0;

    bool isValidImageBytes(List<int> b) {
      if (b.length < 16) return false;
      // JPEG (FF D8 FF), PNG (89 50 4E 47), WebP (RIFF), GIF (GIF8)
      if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return true;
      if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
        return true;
      }
      if (b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46) {
        return true;
      }
      if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x38) {
        return true;
      }
      return false;
    }

    _backfillRunning = true;
    int saved = 0;
    int cursor = 0;
    final client = http.Client();
    try {
      const int workers = 6;
      Future<void> runWorker() async {
        while (true) {
          final idx = cursor++;
          if (idx >= missing.length) break;
          final it = missing[idx];
          final url = it['photoUrl'] ?? '';
          for (int attempt = 0; attempt < 2; attempt++) {
            try {
              final resp = await client
                  .get(Uri.parse(url))
                  .timeout(const Duration(seconds: 8));
              if (resp.statusCode == 200 &&
                  resp.bodyBytes.length > 500 &&
                  isValidImageBytes(resp.bodyBytes)) {
                final f = await saveAvatarBytes(
                  hoTen: it['hoTen'] ?? '',
                  lop: it['lop'] ?? '',
                  bytes: resp.bodyBytes,
                  notify: false,
                );
                if (f != null) {
                  saved++;
                  if (saved % 12 == 0) {
                    notifyChanged();
                  }
                }
                break;
              }
              if (resp.statusCode >= 400 && resp.statusCode < 500) break;
            } catch (_) {
              if (attempt == 0) {
                await Future.delayed(const Duration(milliseconds: 350));
              }
            }
          }
        }
      }

      await Future.wait(List.generate(workers, (_) => runWorker()));
      if (saved > 0) {
        notifyChanged(immediate: true);
      }
    } finally {
      client.close();
      _backfillRunning = false;
    }
    return saved;
  }
}
