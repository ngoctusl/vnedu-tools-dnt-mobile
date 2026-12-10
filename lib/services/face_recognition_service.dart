import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'background_permission_service.dart';
import 'offline_cache_service.dart';

class FaceEmbeddingEntry {
  final String key;
  final String hoTen;
  final String lop;
  final List<double> emb;

  const FaceEmbeddingEntry({
    required this.key,
    required this.hoTen,
    required this.lop,
    required this.emb,
  });

  Map<String, dynamic> toJson() => {
        'key': key,
        'hoTen': hoTen,
        'lop': lop,
        'emb': emb,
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
    return FaceEmbeddingEntry(key: key, hoTen: hoTen, lop: lop, emb: emb);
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

class FaceRecognitionService {
  FaceRecognitionService._();
  static final FaceRecognitionService instance = FaceRecognitionService._();

  static const String _fileName = 'face_embeddings_v1.json';

  static String makeKey(String hoTen, String lop) {
    final n = OfflineCacheService.normalizeVn(hoTen).trim();
    final c = OfflineCacheService.normalizeVn(lop).trim();
    return '$n|$c';
  }

  Future<File> _getStoreFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }

  Future<String> getStoreFilePath() async {
    final f = await _getStoreFile();
    return f.path;
  }

  Future<Map<String, FaceEmbeddingEntry>> loadAll() async {
    try {
      final f = await _getStoreFile();
      if (!await f.exists()) return {};
      final raw = await f.readAsString();
      if (raw.trim().isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final items = decoded['items'];
      if (items is! List) return {};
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
      return map;
    } catch (_) {
      return {};
    }
  }

  Future<void> saveAll(Map<String, FaceEmbeddingEntry> map) async {
    final f = await _getStoreFile();
    final payload = {
      'version': 1,
      'updatedAt': DateTime.now().toIso8601String(),
      'items': map.values.map((e) => e.toJson()).toList(),
    };
    await f.writeAsString(jsonEncode(payload));
  }

  Future<void> clearAll() async {
    try {
      final f = await _getStoreFile();
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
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
    final store = await loadAll();
    int done = 0;
    int newlyIndexed = 0;
    int skippedExisting = 0;
    int noPhotoOrFace = 0;
    bool cancelled = false;
    int unsavedCount = 0;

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
        final sRes = await onSearchOnline(st.hoTen, lop: st.lop);
        if (isCancelled()) {
          cancelled = true;
          break;
        }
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

        if (target == null) {
          noPhotoOrFace++;
        } else {
          final detailRes = await onGetDetailOnline(target);
          if (isCancelled()) {
            cancelled = true;
            break;
          }
          if (detailRes['ok'] == true) {
            final photoBytes = await _extractPhotoBytesFromDetail(detailRes);
            if (photoBytes != null) {
              final emb = await BackgroundPermissionService.instance
                  .extractFaceEmbedding(photoBytes);
              if (emb != null && emb.length >= 32) {
                store[key] = FaceEmbeddingEntry(
                  key: key,
                  hoTen: st.hoTen,
                  lop: st.lop,
                  emb: emb,
                );
                newlyIndexed++;
                unsavedCount++;
                if (unsavedCount >= 5) {
                  await saveAll(store);
                  unsavedCount = 0;
                }
              } else {
                noPhotoOrFace++;
              }
            } else {
              noPhotoOrFace++;
            }
          } else {
            noPhotoOrFace++;
          }
        }
      } catch (_) {
        noPhotoOrFace++;
      }

      done++;
      onProgress(done, students.length, newlyIndexed, st.hoTen);
    }

    if (unsavedCount > 0 || store.isNotEmpty) {
      await saveAll(store);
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
