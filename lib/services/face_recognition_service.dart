import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'background_permission_service.dart';
import 'offline_cache_service.dart';

class FaceEmbeddingEntry {
  final String key;
  final String hoTen;
  final String lop;
  final List<double> emb;
  final String photoUrl; // URL/tên file ảnh trên vnEdu để phát hiện khi ảnh thay đổi

  const FaceEmbeddingEntry({
    required this.key,
    required this.hoTen,
    required this.lop,
    required this.emb,
    this.photoUrl = '',
  });

  Map<String, dynamic> toJson() => {
        'key': key,
        'hoTen': hoTen,
        'lop': lop,
        'emb': emb,
        if (photoUrl.isNotEmpty) 'photoUrl': photoUrl,
      };

  static FaceEmbeddingEntry? fromJson(Map<String, dynamic> m) {
    final hoTen = (m['hoTen'] ?? '').toString().trim();
    final lop = (m['lop'] ?? '').toString().trim();
    final rawEmb = m['emb'];
    if (hoTen.isEmpty || rawEmb is! List || rawEmb.length < 32) return null;
    final emb = rawEmb
        .map((e) => (e is num) ? e.toDouble() : double.tryParse('$e') ?? 0.0)
        .toList();
    final key = (m['key'] ?? FaceRecognitionService.makeKey(hoTen, lop))
        .toString()
        .trim();
    final photoUrl = (m['photoUrl'] ?? '').toString().trim();
    return FaceEmbeddingEntry(
      key: key,
      hoTen: hoTen,
      lop: lop,
      emb: emb,
      photoUrl: photoUrl,
    );
  }
}

class FaceIndexSummary {
  final int totalProcessed;
  final int newlyIndexed;
  final int skippedExisting;
  final int noPhotoOrFace;
  final int totalStored;
  final bool cancelled;

  const FaceIndexSummary({
    required this.totalProcessed,
    required this.newlyIndexed,
    required this.skippedExisting,
    required this.noPhotoOrFace,
    required this.totalStored,
    required this.cancelled,
  });
}

class FaceBgSyncState {
  final bool isRunning;
  final int done;
  final int total;
  final int newlyIndexed;
  final int indexedCount;
  final String currentName;
  final String statusMessage;
  final bool autoEnabled;
  final Set<String> indexedKeys;

  const FaceBgSyncState({
    this.isRunning = false,
    this.done = 0,
    this.total = 0,
    this.newlyIndexed = 0,
    this.indexedCount = 0,
    this.currentName = '',
    this.statusMessage = '',
    this.autoEnabled = true,
    this.indexedKeys = const {},
  });

  FaceBgSyncState copyWith({
    bool? isRunning,
    int? done,
    int? total,
    int? newlyIndexed,
    int? indexedCount,
    String? currentName,
    String? statusMessage,
    bool? autoEnabled,
    Set<String>? indexedKeys,
  }) {
    return FaceBgSyncState(
      isRunning: isRunning ?? this.isRunning,
      done: done ?? this.done,
      total: total ?? this.total,
      newlyIndexed: newlyIndexed ?? this.newlyIndexed,
      indexedCount: indexedCount ?? this.indexedCount,
      currentName: currentName ?? this.currentName,
      statusMessage: statusMessage ?? this.statusMessage,
      autoEnabled: autoEnabled ?? this.autoEnabled,
      indexedKeys: indexedKeys ?? this.indexedKeys,
    );
  }
}

class FaceRecognitionService {
  FaceRecognitionService._();
  static final FaceRecognitionService instance = FaceRecognitionService._();

  // v3 sử dụng mô hình FaceNet-512 (InceptionResNetV1 512 chiều + căn chỉnh mắt 160x160 + chuẩn hóa từng ảnh + Flip-TTA)
  static const String _fileName = 'face_embeddings_v3_fn512.json';
  static const List<String> _legacyFileNames = [
    'face_embeddings_v1.json',
    'face_embeddings_v2.json',
  ];
  static const String _autoSyncPrefKey = 'dnt_auto_face_sync_v1';
  static const int _noPhotoRetryDays = 7;

  final ValueNotifier<FaceBgSyncState> bgSyncNotifier =
      ValueNotifier<FaceBgSyncState>(const FaceBgSyncState());

  bool _bgCancelRequested = false;
  bool _manualIndexingActive = false;

  static String makeKey(String hoTen, String lop) {
    final n = OfflineCacheService.normalizeVn(hoTen).trim();
    final c = OfflineCacheService.normalizeVn(lop).trim();
    return '$n|$c';
  }

  Future<File> _getStoreFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }

  Future<void> _cleanupLegacyStore() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      for (final name in _legacyFileNames) {
        final legacy = File('${dir.path}/$name');
        if (await legacy.exists()) {
          await legacy.delete();
        }
      }
    } catch (_) {}
  }

  Future<String> getStoreFilePath() async {
    final f = await _getStoreFile();
    return f.path;
  }

  Future<bool> isAutoSyncEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final enabled = prefs.getBool(_autoSyncPrefKey) ?? true;
      bgSyncNotifier.value =
          bgSyncNotifier.value.copyWith(autoEnabled: enabled);
      return enabled;
    } catch (_) {
      return true;
    }
  }

  Future<void> setAutoSyncEnabled(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoSyncPrefKey, enabled);
    } catch (_) {}
    if (!enabled) {
      stopBackgroundAutoSync();
    }
    bgSyncNotifier.value = bgSyncNotifier.value.copyWith(autoEnabled: enabled);
  }

  void stopBackgroundAutoSync() {
    _bgCancelRequested = true;
  }

  Future<Map<String, dynamic>> _readRawStore() async {
    try {
      final f = await _getStoreFile();
      if (!await f.exists()) return {};
      final raw = await f.readAsString();
      if (raw.trim().isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return {};
  }

  Future<Map<String, FaceEmbeddingEntry>> loadAll() async {
    try {
      await _cleanupLegacyStore();
      final decoded = await _readRawStore();
      final items = decoded['items'];
      if (items is! List) {
        bgSyncNotifier.value = bgSyncNotifier.value.copyWith(
          indexedCount: 0,
          indexedKeys: const {},
        );
        return {};
      }
      final map = <String, FaceEmbeddingEntry>{};
      for (final it in items) {
        if (it is Map) {
          final entry =
              FaceEmbeddingEntry.fromJson(Map<String, dynamic>.from(it));
          if (entry != null) {
            map[entry.key] = entry;
          }
        }
      }
      bgSyncNotifier.value = bgSyncNotifier.value.copyWith(
        indexedCount: map.length,
        indexedKeys: Set<String>.unmodifiable(map.keys),
      );
      return map;
    } catch (_) {
      return {};
    }
  }

  Future<Map<String, int>> _loadNoPhotoMap() async {
    final decoded = await _readRawStore();
    final raw = decoded['noPhotoCheckedAt'];
    final out = <String, int>{};
    if (raw is Map) {
      for (final e in raw.entries) {
        final ts = e.value is int
            ? e.value as int
            : int.tryParse('${e.value}') ?? 0;
        if (ts > 0) out[e.key.toString()] = ts;
      }
    }
    return out;
  }

  Future<void> saveAll(
    Map<String, FaceEmbeddingEntry> map, {
    Map<String, int>? noPhotoCheckedAt,
  }) async {
    final f = await _getStoreFile();
    final existingNoPhoto = noPhotoCheckedAt ?? await _loadNoPhotoMap();
    final payload = {
      'version': 3,
      'updatedAt': DateTime.now().toIso8601String(),
      'items': map.values.map((e) => e.toJson()).toList(),
      'noPhotoCheckedAt': existingNoPhoto,
    };
    await f.writeAsString(jsonEncode(payload));
    bgSyncNotifier.value = bgSyncNotifier.value.copyWith(
      indexedCount: map.length,
      indexedKeys: Set<String>.unmodifiable(map.keys),
    );
  }

  Future<void> clearAll() async {
    stopBackgroundAutoSync();
    try {
      final f = await _getStoreFile();
      if (await f.exists()) {
        await f.delete();
      }
      await _cleanupLegacyStore();
    } catch (_) {}
    bgSyncNotifier.value = bgSyncNotifier.value.copyWith(
      isRunning: false,
      done: 0,
      total: 0,
      indexedCount: 0,
      indexedKeys: const {},
      currentName: '',
    );
  }

  bool _isValidPhotoUrl(String url) {
    final u = url.trim().toLowerCase();
    if (!u.startsWith('http://') && !u.startsWith('https://')) return false;
    const badTokens = [
      'no-avatar',
      'no_avatar',
      'noavatar',
      'no-image',
      'no_image',
      'noimage',
      'default-avatar',
      'default_avatar',
      'avatar-default',
      'avatar_default',
      'user-default',
      'blank.png',
      'empty.png',
    ];
    for (final tok in badTokens) {
      if (u.contains(tok)) return false;
    }
    return true;
  }

  Future<Uint8List?> _extractPhotoBytesFromDetail(
      Map<String, dynamic> detailRes) async {
    final rawDataUri = (detailRes['photoDataUri'] ?? '').toString().trim();
    if (rawDataUri.startsWith('data:image/') && rawDataUri.contains(',')) {
      try {
        final bytes = base64Decode(rawDataUri.split(',').last.trim());
        if (bytes.length > 200) return bytes;
      } catch (_) {}
    }
    final rawUrl = (detailRes['photoUrl'] ?? '').toString().trim();
    if (_isValidPhotoUrl(rawUrl)) {
      try {
        final resp = await http
            .get(Uri.parse(rawUrl))
            .timeout(const Duration(seconds: 10));
        if (resp.statusCode == 200 && resp.bodyBytes.length > 200) {
          return resp.bodyBytes;
        }
      } catch (_) {}
    }
    return null;
  }

  Future<FaceEmbeddingEntry?> _fetchAndExtractOne({
    required StudentEntry st,
    required Future<Map<String, dynamic>> Function(String pattern,
            {String? lop})
        onSearchOnline,
    required Future<Map<String, dynamic>> Function(Map<String, dynamic> rawItem)
        onGetDetailOnline,
  }) async {
    final sRes = await onSearchOnline(st.hoTen, lop: st.lop);
    Map<String, dynamic>? target;
    if (sRes['ok'] == true && sRes['items'] is List) {
      final list = (sRes['items'] as List).whereType<Map>().toList();
      if (list.isNotEmpty) {
        final lopClean = st.lop.trim().toLowerCase();
        final exact = list.where((e) =>
            (e['ten_lop'] ?? e['lop'] ?? '')
                .toString()
                .trim()
                .toLowerCase() ==
            lopClean);
        target = Map<String, dynamic>.from(
            exact.isNotEmpty ? exact.first : list.first);
      }
    }
    if (target == null) return null;

    final detailRes = await onGetDetailOnline(target);
    if (detailRes['ok'] != true) return null;

    final photoBytes = await _extractPhotoBytesFromDetail(detailRes);
    if (photoBytes == null) return null;

    final emb = await BackgroundPermissionService.instance
        .extractFaceEmbedding(photoBytes);
    if (emb == null || emb.length < 32) return null;

    final rawUrl = (detailRes['photoUrl'] ?? '').toString().trim();
    final photoSig = _isValidPhotoUrl(rawUrl)
        ? rawUrl
        : 'bytes:${photoBytes.length}';

    return FaceEmbeddingEntry(
      key: makeKey(st.hoTen, st.lop),
      hoTen: st.hoTen,
      lop: st.lop,
      emb: emb,
      photoUrl: photoSig,
    );
  }

  /// Tự động cập nhật dữ liệu nhận diện cho 1 học sinh khi mở hồ sơ mà phát hiện ảnh trên vnEdu mới/khác ảnh đã lưu.
  Future<void> syncSingleFromDetailIfChanged({
    required String hoTen,
    required String lop,
    required Map<String, dynamic> detailRes,
  }) async {
    if (!Platform.isAndroid) return;
    final cleanName = hoTen.trim();
    final cleanLop = lop.trim();
    if (cleanName.isEmpty) return;

    final rawUrl = (detailRes['photoUrl'] ?? '').toString().trim();
    final photoBytes = await _extractPhotoBytesFromDetail(detailRes);
    if (photoBytes == null) return;

    final photoSig = _isValidPhotoUrl(rawUrl)
        ? rawUrl
        : 'bytes:${photoBytes.length}';
    final key = makeKey(cleanName, cleanLop);
    final store = await loadAll();
    final existing = store[key];
    if (existing != null && existing.photoUrl.isNotEmpty && existing.photoUrl == photoSig) {
      return; // Ảnh trên vnEdu giống hệt ảnh đã lưu -> không cần trích xuất lại
    }

    final emb = await BackgroundPermissionService.instance
        .extractFaceEmbedding(photoBytes);
    if (emb == null || emb.length < 32) return;

    store[key] = FaceEmbeddingEntry(
      key: key,
      hoTen: cleanName,
      lop: cleanLop,
      emb: emb,
      photoUrl: photoSig,
    );
    await saveAll(store);
  }

  /// Tải & cập nhật dữ liệu khuôn mặt học sinh chạy bền bỉ ở chế độ nền (không bị hủy khi đóng hộp thoại hay chuyển tab).
  Future<void> startBackgroundAutoSync({
    required List<StudentEntry> students,
    required Future<Map<String, dynamic>> Function(String pattern,
            {String? lop})
        onSearchOnline,
    required Future<Map<String, dynamic>> Function(Map<String, dynamic> rawItem)
        onGetDetailOnline,
    bool isManual = false,
  }) async {
    if (!Platform.isAndroid) return;
    if (students.isEmpty) return;
    if (bgSyncNotifier.value.isRunning || _manualIndexingActive) return;

    final enabled = await isAutoSyncEnabled();
    if (!isManual && !enabled) return;

    final store = await loadAll();
    final noPhotoMap = await _loadNoPhotoMap();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final retryWindowMs = _noPhotoRetryDays * 24 * 3600 * 1000;

    final pending = <StudentEntry>[];
    int skippedExisting = 0;
    for (final st in students) {
      final key = makeKey(st.hoTen, st.lop);
      if (store.containsKey(key)) {
        skippedExisting++;
        continue;
      }
      if (!isManual) {
        final lastNoPhoto = noPhotoMap[key] ?? 0;
        if (lastNoPhoto > 0 && (nowMs - lastNoPhoto) < retryWindowMs) continue;
      }
      pending.add(st);
    }
    if (pending.isEmpty) {
      bgSyncNotifier.value = bgSyncNotifier.value.copyWith(
        isRunning: false,
        indexedCount: store.length,
        autoEnabled: enabled,
        statusMessage: isManual
            ? 'Tất cả $skippedExisting học sinh đã có dữ liệu khuôn mặt trong máy.'
            : '',
      );
      return;
    }

    _bgCancelRequested = false;
    bgSyncNotifier.value = FaceBgSyncState(
      isRunning: true,
      done: 0,
      total: pending.length,
      newlyIndexed: 0,
      indexedCount: store.length,
      currentName: pending.first.hoTen,
      statusMessage:
          'Đang tải ảnh từ vnEdu ở chế độ nền (bạn có thể đóng bảng này để dùng mục khác)...',
      autoEnabled: enabled,
    );

    int done = 0;
    int newlyIndexed = 0;
    int noPhotoOrFace = 0;
    int unsaved = 0;

    try {
      for (final st in pending) {
        if (_bgCancelRequested || _manualIndexingActive) break;
        final key = makeKey(st.hoTen, st.lop);
        bgSyncNotifier.value = bgSyncNotifier.value.copyWith(
          done: done,
          total: pending.length,
          newlyIndexed: newlyIndexed,
          indexedCount: store.length,
          currentName: st.hoTen,
        );

        try {
          final entry = await _fetchAndExtractOne(
            st: st,
            onSearchOnline: onSearchOnline,
            onGetDetailOnline: onGetDetailOnline,
          );
          if (_bgCancelRequested || _manualIndexingActive) break;
          if (entry != null) {
            store[key] = entry;
            noPhotoMap.remove(key);
            newlyIndexed++;
            unsaved++;
          } else {
            noPhotoMap[key] = DateTime.now().millisecondsSinceEpoch;
            noPhotoOrFace++;
            unsaved++;
          }
          if (unsaved >= 5) {
            await saveAll(store, noPhotoCheckedAt: noPhotoMap);
            unsaved = 0;
          }
        } catch (_) {
          noPhotoOrFace++;
        }

        done++;
        bgSyncNotifier.value = bgSyncNotifier.value.copyWith(
          done: done,
          total: pending.length,
          newlyIndexed: newlyIndexed,
          indexedCount: store.length,
          indexedKeys: Set<String>.unmodifiable(store.keys),
          currentName: st.hoTen,
        );

        // Nghỉ nhẹ 180ms giữa mỗi học sinh để giữ giao diện mượt mà & tiết kiệm pin
        await Future.delayed(const Duration(milliseconds: 180));
      }

      if (unsaved > 0) {
        await saveAll(store, noPhotoCheckedAt: noPhotoMap);
      }
    } finally {
      final stopped = _bgCancelRequested;
      bgSyncNotifier.value = bgSyncNotifier.value.copyWith(
        isRunning: false,
        done: done,
        total: pending.length,
        newlyIndexed: newlyIndexed,
        indexedCount: store.length,
        currentName: '',
        statusMessage: stopped
            ? 'Đã dừng: thêm mới $newlyIndexed ảnh (tổng đang lưu ${store.length} ảnh).'
            : 'Hoàn tất: thêm mới $newlyIndexed ảnh, bỏ qua $skippedExisting đã có, $noPhotoOrFace HS chưa có ảnh rõ mặt.',
      );
    }
  }

  Future<FaceIndexSummary> indexStudents({
    required List<StudentEntry> students,
    required Future<Map<String, dynamic>> Function(String pattern,
            {String? lop})
        onSearchOnline,
    required Future<Map<String, dynamic>> Function(Map<String, dynamic> rawItem)
        onGetDetailOnline,
    required bool Function() isCancelled,
    required void Function(
            int done, int total, int newlyIndexed, String currentName)
        onProgress,
    bool forceReindex = false,
  }) async {
    // Tạm dừng đồng bộ ngầm nếu đang chạy để tránh tranh chấp tài nguyên
    _bgCancelRequested = true;
    _manualIndexingActive = true;

    final store = await loadAll();
    final noPhotoMap = await _loadNoPhotoMap();
    int done = 0;
    int newlyIndexed = 0;
    int skippedExisting = 0;
    int noPhotoOrFace = 0;
    bool cancelled = false;
    int unsavedCount = 0;

    try {
      for (final st in students) {
        if (isCancelled()) {
          cancelled = true;
          break;
        }
        final key = makeKey(st.hoTen, st.lop);
        if (!forceReindex && store.containsKey(key)) {
          skippedExisting++;
          done++;
          onProgress(done, students.length, newlyIndexed, st.hoTen);
          continue;
        }

        onProgress(done, students.length, newlyIndexed, st.hoTen);

        try {
          final entry = await _fetchAndExtractOne(
            st: st,
            onSearchOnline: onSearchOnline,
            onGetDetailOnline: onGetDetailOnline,
          );
          if (isCancelled()) {
            cancelled = true;
            break;
          }
          if (entry != null) {
            store[key] = entry;
            noPhotoMap.remove(key);
            newlyIndexed++;
            unsavedCount++;
            if (unsavedCount >= 5) {
              await saveAll(store, noPhotoCheckedAt: noPhotoMap);
              unsavedCount = 0;
            }
          } else {
            noPhotoMap[key] = DateTime.now().millisecondsSinceEpoch;
            noPhotoOrFace++;
            unsavedCount++;
          }
        } catch (_) {
          noPhotoOrFace++;
        }

        done++;
        onProgress(done, students.length, newlyIndexed, st.hoTen);
      }

      if (unsavedCount > 0 || store.isNotEmpty) {
        await saveAll(store, noPhotoCheckedAt: noPhotoMap);
      }
    } finally {
      _manualIndexingActive = false;
    }

    return FaceIndexSummary(
      totalProcessed: done,
      newlyIndexed: newlyIndexed,
      skippedExisting: skippedExisting,
      noPhotoOrFace: noPhotoOrFace,
      totalStored: store.length,
      cancelled: cancelled,
    );
  }
}
