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
import 'student_avatar_cache.dart';

class FaceModelInfo {
  final String id;
  final String name;
  final String shortName;
  final String badge;
  final String description;
  final double sizeMb;
  final bool builtIn;
  final double weight;
  final String downloadUrl;
  final bool isDetector;

  const FaceModelInfo({
    required this.id,
    required this.name,
    required this.shortName,
    required this.badge,
    required this.description,
    required this.sizeMb,
    required this.builtIn,
    required this.weight,
    required this.downloadUrl,
    this.isDetector = false,
  });
}

class FaceModelsState {
  final Set<String> downloadedIds;
  final Set<String> enabledIds;
  final bool ensembleMode;
  final String? downloadingId;
  final double downloadProgress;
  final int downloadedBytes;
  final int totalBytes;
  final String? errorMessage;

  const FaceModelsState({
    this.downloadedIds = const {'arcface_mbf'},
    this.enabledIds = const {'arcface_mbf'},
    this.ensembleMode = true,
    this.downloadingId,
    this.downloadProgress = 0.0,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.errorMessage,
  });

  FaceModelsState copyWith({
    Set<String>? downloadedIds,
    Set<String>? enabledIds,
    bool? ensembleMode,
    String? downloadingId,
    bool clearDownloading = false,
    double? downloadProgress,
    int? downloadedBytes,
    int? totalBytes,
    String? errorMessage,
    bool clearError = false,
  }) {
    return FaceModelsState(
      downloadedIds: downloadedIds ?? this.downloadedIds,
      enabledIds: enabledIds ?? this.enabledIds,
      ensembleMode: ensembleMode ?? this.ensembleMode,
      downloadingId:
          clearDownloading ? null : (downloadingId ?? this.downloadingId),
      downloadProgress: downloadProgress ?? this.downloadProgress,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class FaceEmbeddingEntry {
  final String key;
  final String hoTen;
  final String lop;
  final List<double> emb;
  final Map<String, List<double>> embs;
  final Map<String, List<List<double>>> extraEmbs;
  static const int currentAlignVer = 2; // v2 = SCRFD-10G + FP32 chuẩn đồng nhất
  final String photoUrl; // URL/tên file ảnh trên vnEdu để phát hiện khi ảnh thay đổi
  final int alignVer;

  const FaceEmbeddingEntry({
    required this.key,
    required this.hoTen,
    required this.lop,
    required this.emb,
    this.embs = const {},
    this.extraEmbs = const {},
    this.photoUrl = '',
    this.alignVer = currentAlignVer,
  });

  Map<String, List<double>> get effectiveEmbs {
    if (embs.isNotEmpty) return embs;
    return const {};
  }

  bool hasAllModels(Iterable<String> modelIds) {
    final map = effectiveEmbs;
    for (final id in modelIds) {
      final v = map[id];
      if (v == null || v.length < 32) return false;
    }
    return true;
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'hoTen': hoTen,
        'lop': lop,
        'emb': emb,
        if (embs.isNotEmpty) 'embs': embs,
        if (extraEmbs.isNotEmpty) 'extraEmbs': extraEmbs,
        if (photoUrl.isNotEmpty) 'photoUrl': photoUrl,
        'alignVer': alignVer,
      };

  static FaceEmbeddingEntry? fromJson(Map<String, dynamic> m) {
    final hoTen = (m['hoTen'] ?? '').toString().trim();
    final lop = (m['lop'] ?? '').toString().trim();
    if (hoTen.isEmpty) return null;

    final embsMap = <String, List<double>>{};
    final rawEmbs = m['embs'];
    if (rawEmbs is Map) {
      for (final e in rawEmbs.entries) {
        final k = e.key.toString();
        if (k != 'arcface_mbf' &&
            k != 'adaface_ir101_wf12m' &&
            k != 'adaface_ir50_wf4m' &&
            k != 'adaface_ir50' &&
            k != 'arcface_r50') {
          continue;
        }
        if (e.value is List && (e.value as List).length >= 32) {
          embsMap[k] = (e.value as List)
              .map((v) =>
                  (v is num) ? v.toDouble() : double.tryParse('$v') ?? 0.0)
              .toList();
        }
      }
    }

    List<double> primaryEmb = const [];
    if (embsMap.isNotEmpty) {
      primaryEmb = embsMap['arcface_mbf'] ?? embsMap.values.first;
    } else {
      final rawEmb = m['emb'];
      if (rawEmb is List && rawEmb.length >= 32) {
        primaryEmb = rawEmb
            .map((e) => (e is num) ? e.toDouble() : double.tryParse('$e') ?? 0.0)
            .toList();
      }
    }
    if (primaryEmb.length < 32 && embsMap.isEmpty) return null;

    final extraMap = <String, List<List<double>>>{};
    final rawExtra = m['extraEmbs'];
    if (rawExtra is Map) {
      for (final e in rawExtra.entries) {
        if (e.value is List) {
          final samples = <List<double>>[];
          for (final item in (e.value as List)) {
            if (item is List && item.length >= 32) {
              samples.add(item
                  .map((v) =>
                      (v is num) ? v.toDouble() : double.tryParse('$v') ?? 0.0)
                  .toList());
            }
          }
          if (samples.isNotEmpty) {
            extraMap[e.key.toString()] = samples;
          }
        }
      }
    }

    final key = (m['key'] ?? FaceRecognitionService.makeKey(hoTen, lop))
        .toString()
        .trim();
    final photoUrl = (m['photoUrl'] ?? '').toString().trim();
    return FaceEmbeddingEntry(
      key: key,
      hoTen: hoTen,
      lop: lop,
      emb: primaryEmb,
      embs: embsMap,
      extraEmbs: extraMap,
      photoUrl: photoUrl,
      alignVer: (m['alignVer'] is int)
          ? (m['alignVer'] as int)
          : (int.tryParse('${m['alignVer'] ?? 1}') ?? 1),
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
  static const String teacherClassTag = 'Giáo viên';

  static bool isTeacherEntry(FaceEmbeddingEntry e) {
    final l = e.lop.trim().toLowerCase();
    return l == 'giáo viên' || l == 'giao vien' || l == 'gv';
  }

  FaceRecognitionService._();
  static final FaceRecognitionService instance = FaceRecognitionService._();

  // v3 sử dụng mặc định mô hình ArcFace Lite (w600k_mbf 512 chiều + căn chỉnh 5 điểm 112x112 + Flip-TTA)
  static const String _fileName = 'face_embeddings_v3_fn512.json';
  static const List<String> _legacyFileNames = [
    'face_embeddings_v1.json',
    'face_embeddings_v2.json',
  ];
  static const String _autoSyncPrefKey = 'dnt_auto_face_sync_v1';
  static const String _enabledModelsPrefKey = 'dnt_face_enabled_models_v1';
  static const String _ensemblePrefKey = 'dnt_face_ensemble_mode_v1';
  static const String _wifiOnlyPrefKey = 'dnt_wifi_only_download_v1';
  static const int _noPhotoRetryDays = 7;

  static const List<FaceModelInfo> modelCatalog = [
    FaceModelInfo(
      id: 'arcface_mbf',
      name: 'Lite',
      shortName: 'Lite',
      badge: 'Nhanh • Mặc định',
      description:
          'Nhận diện nhanh và mượt (~13 MB FP32 chuẩn gốc), tự động tải sẵn khi cài app; phù hợp chụp rõ nét ở cự ly gần và trung bình.',
      sizeMb: 13.0,
      builtIn: true,
      weight: 0.40,
      downloadUrl: '',
    ),
    FaceModelInfo(
      id: 'adaface_ir101_wf12m',
      name: 'Pro',
      shortName: 'Pro',
      badge: 'SOTA • 12M khuôn mặt',
      description:
          'Nhận diện khuôn mặt chuẩn cao nhất (AdaFace IR-101 WebFace12M, ~130 MB FP16), chuyên trị ảnh mờ, học sinh ngồi bàn cuối và ngược sáng.',
      sizeMb: 130.0,
      builtIn: false,
      weight: 0.74,
      downloadUrl:
          'https://github.com/ngoctusl/plugin-Vnedu-Tools/releases/download/models/adaface_ir101_webface12m_fp16.onnx',
    ),
  ];

  final ValueNotifier<FaceBgSyncState> bgSyncNotifier =
      ValueNotifier<FaceBgSyncState>(const FaceBgSyncState());

  final ValueNotifier<FaceModelsState> modelsNotifier =
      ValueNotifier<FaceModelsState>(const FaceModelsState());

  final ValueNotifier<bool> wifiOnlyNotifier = ValueNotifier<bool>(false);

  Future<bool> isWifiOnlyDownload() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getBool(_wifiOnlyPrefKey) ?? false;
      wifiOnlyNotifier.value = v;
      return v;
    } catch (_) {
      return false;
    }
  }

  Future<void> setWifiOnlyDownload(bool wifiOnly) async {
    wifiOnlyNotifier.value = wifiOnly;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_wifiOnlyPrefKey, wifiOnly);
    } catch (_) {}
  }

  Future<({bool allowed, String reason})> checkNetworkForDownload() async {
    final wifiOnly = await isWifiOnlyDownload();
    final net = await BackgroundPermissionService.instance.getNetworkType();
    if (net == 'none') {
      return (allowed: false, reason: 'Không có kết nối mạng.');
    }
    if (wifiOnly && net != 'wifi') {
      return (
        allowed: false,
        reason:
            'Đang bật chế độ Chỉ tải bằng Wi-Fi. Hãy kết nối Wi-Fi hoặc đổi tùy chọn trong Cài đặt.'
      );
    }
    return (allowed: true, reason: '');
  }

  bool _bgCancelRequested = false;
  bool _manualIndexingActive = false;
  bool _downloadCancelRequested = false;
  http.Client? _activeDownloadClient;

  Future<Directory> _getModelsDir() async {
    final dir = await getApplicationDocumentsDirectory();
    final d = Directory('${dir.path}/face_models');
    if (!await d.exists()) {
      await d.create(recursive: true);
    }
    return d;
  }

  Future<File> _getModelFile(String modelId) async {
    final d = await _getModelsDir();
    return File('${d.path}/$modelId.onnx');
  }

  FaceModelInfo? getModelInfo(String id) {
    for (final m in modelCatalog) {
      if (m.id == id) return m;
    }
    return null;
  }

  Future<void> _cleanupObsoleteModelFiles() async {
    try {
      final dir = await _getModelsDir();
      if (!await dir.exists()) return;
      final allowedDownloadIds = modelCatalog
          .where((m) => !m.builtIn)
          .map((m) => m.id)
          .toSet();
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = entity.path.split(Platform.pathSeparator).last;
        if (!name.endsWith('.onnx')) continue;
        final id = name.substring(0, name.length - 5);
        if (!allowedDownloadIds.contains(id)) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  bool isDetectorModel(String id) => getModelInfo(id)?.isDetector == true;

  bool _autoDownloadAllInFlight = false;

  /// Tự động dọn mô hình cũ, tải ngầm toàn bộ mô hình (bao gồm Pro) và tự bật chế độ kết hợp Lite + Pro.
  Future<void> ensureAllModelsAutoDownloaded() async {
    if (_autoDownloadAllInFlight) return;
    _autoDownloadAllInFlight = true;
    try {
      var st = await refreshModelsState();
      for (final m in modelCatalog) {
        if (m.builtIn) continue;
        if (!st.downloadedIds.contains(m.id)) {
          await downloadModel(m.id);
          st = await refreshModelsState();
        }
      }
      // Tự động bật tất cả mô hình đã tải (Lite + Pro) và bật chế độ kết hợp thông minh
      final allDownloaded = st.downloadedIds.toSet();
      if (allDownloaded.length > 1) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setStringList(_enabledModelsPrefKey, allDownloaded.toList());
          await prefs.setBool(_ensemblePrefKey, true);
        } catch (_) {}
        await refreshModelsState();
      }
    } catch (_) {
    } finally {
      _autoDownloadAllInFlight = false;
    }
  }

  Future<FaceModelsState> refreshModelsState() async {
    await _cleanupObsoleteModelFiles();
    final downloaded = <String>{'arcface_mbf'};
    for (final m in modelCatalog) {
      if (m.builtIn) continue;
      try {
        final f = await _getModelFile(m.id);
        if (await f.exists() && await f.length() > 1024 * 1024) {
          downloaded.add(m.id);
        }
      } catch (_) {}
    }

    Set<String> enabled = {'arcface_mbf'};
    bool ensemble = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedList = prefs.getStringList(_enabledModelsPrefKey);
      if (savedList != null && savedList.isNotEmpty) {
        enabled = savedList.where((id) => downloaded.contains(id)).toSet();
      }
      if (!enabled.any((id) => !isDetectorModel(id))) {
        enabled.add('arcface_mbf');
      }
      ensemble = prefs.getBool(_ensemblePrefKey) ?? false;
    } catch (_) {}

    final next = modelsNotifier.value.copyWith(
      downloadedIds: Set<String>.unmodifiable(downloaded),
      enabledIds: Set<String>.unmodifiable(enabled),
      ensembleMode: ensemble,
    );
    modelsNotifier.value = next;
    return next;
  }

  Future<void> setModelEnabled(String modelId, bool enabled) async {
    final cur = await refreshModelsState();
    if (!cur.downloadedIds.contains(modelId)) return;
    final nextSet = Set<String>.from(cur.enabledIds);
    if (enabled) {
      nextSet.add(modelId);
    } else {
      final isDet = isDetectorModel(modelId);
      final recCount = nextSet.where((id) => !isDetectorModel(id)).length;
      if (!isDet && recCount <= 1 && nextSet.contains(modelId)) {
        return; // Luôn giữ ít nhất 1 mô hình nhận diện đang bật
      }
      nextSet.remove(modelId);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_enabledModelsPrefKey, nextSet.toList());
    } catch (_) {}
    modelsNotifier.value = cur.copyWith(
      enabledIds: Set<String>.unmodifiable(nextSet),
      clearError: true,
    );
  }

  Future<void> setEnsembleMode(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_ensemblePrefKey, enabled);
    } catch (_) {}
    modelsNotifier.value = modelsNotifier.value.copyWith(
      ensembleMode: enabled,
      clearError: true,
    );
  }

  void cancelModelDownload() {
    _downloadCancelRequested = true;
    try {
      _activeDownloadClient?.close();
    } catch (_) {}
    _activeDownloadClient = null;
  }

  Future<bool> downloadModel(String modelId) async {
    final info = getModelInfo(modelId);
    if (info == null || info.builtIn || info.downloadUrl.isEmpty) return false;
    if (modelsNotifier.value.downloadingId != null) return false;

    final netCheck = await checkNetworkForDownload();
    if (!netCheck.allowed) {
      modelsNotifier.value = modelsNotifier.value.copyWith(
        clearDownloading: true,
        errorMessage: netCheck.reason,
      );
      return false;
    }

    _downloadCancelRequested = false;
    modelsNotifier.value = modelsNotifier.value.copyWith(
      downloadingId: modelId,
      downloadProgress: 0.0,
      downloadedBytes: 0,
      totalBytes: (info.sizeMb * 1024 * 1024).round(),
      clearError: true,
    );

    final targetFile = await _getModelFile(modelId);
    final partFile = File('${targetFile.path}.part');
    final legacyTmp = File('${targetFile.path}.tmp');
    if (await legacyTmp.exists()) {
      try {
        await legacyTmp.delete();
      } catch (_) {}
    }

    int expectedTotal = (info.sizeMb * 1024 * 1024).round();
    String lastErr = 'Tải ${info.shortName} thất bại. Kiểm tra mạng Wi-Fi rồi thử lại.';

    for (int attempt = 0; attempt < 3; attempt++) {
      if (_downloadCancelRequested) break;
      final client = http.Client();
      _activeDownloadClient = client;
      IOSink? sink;
      try {
        int existingLen = 0;
        if (await partFile.exists()) {
          existingLen = await partFile.length();
        }
        final req = http.Request('GET', Uri.parse(info.downloadUrl));
        req.headers['User-Agent'] = 'VnEdu-Tools-DNT-Mobile/1.5';
        if (existingLen > 0) {
          req.headers['Range'] = 'bytes=$existingLen-';
        }
        final resp = await client.send(req).timeout(const Duration(seconds: 30));
        if (resp.statusCode == 416) {
          try {
            if (await partFile.exists()) await partFile.delete();
          } catch (_) {}
          continue;
        }
        if (resp.statusCode != 200 && resp.statusCode != 206) {
          throw Exception('Máy chủ trả về mã ${resp.statusCode}');
        }

        final isResumed = resp.statusCode == 206 && existingLen > 0;
        int received = isResumed ? existingLen : 0;
        final contentLen = resp.contentLength ?? 0;
        final exactServerTotal = contentLen > 0
            ? (isResumed ? existingLen + contentLen : contentLen)
            : 0;
        final total = exactServerTotal > 0 ? exactServerTotal : expectedTotal;
        expectedTotal = total;

        sink = partFile.openWrite(
          mode: isResumed ? FileMode.append : FileMode.write,
        );

        int lastEmitMs = 0;
        await for (final chunk
            in resp.stream.timeout(const Duration(seconds: 30))) {
          if (_downloadCancelRequested) {
            throw Exception('CANCELLED');
          }
          sink.add(chunk);
          received += chunk.length;
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - lastEmitMs >= 160 || (total > 0 && received >= total)) {
            lastEmitMs = now;
            final pct = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
            modelsNotifier.value = modelsNotifier.value.copyWith(
              downloadingId: modelId,
              downloadProgress: pct,
              downloadedBytes: received,
              totalBytes: total,
            );
          }
        }
        await sink.flush();
        await sink.close();
        sink = null;

        final finalLen = await partFile.length();
        if (finalLen < 1024 * 1024 ||
            (exactServerTotal > 0 && finalLen != exactServerTotal)) {
          if (attempt < 2) {
            await Future.delayed(const Duration(seconds: 2));
            continue;
          }
          throw Exception('File tải về bị lỗi hoặc không đầy đủ');
        }
        if (await targetFile.exists()) await targetFile.delete();
        await partFile.rename(targetFile.path);

        final updated = await refreshModelsState();
        final nextEnabled = Set<String>.from(updated.enabledIds)..add(modelId);
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setStringList(_enabledModelsPrefKey, nextEnabled.toList());
        } catch (_) {}
        modelsNotifier.value = updated.copyWith(
          enabledIds: Set<String>.unmodifiable(nextEnabled),
          clearDownloading: true,
          downloadProgress: 1.0,
          clearError: true,
        );
        return true;
      } catch (e) {
        try {
          await sink?.close();
        } catch (_) {}
        final cancelled =
            _downloadCancelRequested || e.toString().contains('CANCELLED');
        if (cancelled) {
          try {
            if (await partFile.exists()) await partFile.delete();
          } catch (_) {}
          modelsNotifier.value = modelsNotifier.value.copyWith(
            clearDownloading: true,
            downloadProgress: 0.0,
            clearError: true,
          );
          return false;
        }
        lastErr = 'Tải ${info.shortName} thất bại. Kiểm tra mạng Wi-Fi rồi thử lại.';
        if (attempt < 2) {
          await Future.delayed(const Duration(seconds: 2));
          continue;
        }
      } finally {
        try {
          client.close();
        } catch (_) {}
        if (_activeDownloadClient == client) {
          _activeDownloadClient = null;
        }
      }
    }

    modelsNotifier.value = modelsNotifier.value.copyWith(
      clearDownloading: true,
      downloadProgress: 0.0,
      errorMessage: lastErr,
    );
    return false;
  }

  Future<void> deleteModel(String modelId) async {
    final info = getModelInfo(modelId);
    if (info == null || info.builtIn) return;
    try {
      final f = await _getModelFile(modelId);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    final cur = await refreshModelsState();
    final nextEnabled = Set<String>.from(cur.enabledIds)..remove(modelId);
    if (!nextEnabled.any((id) => !isDetectorModel(id))) {
      nextEnabled.add('arcface_mbf');
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_enabledModelsPrefKey, nextEnabled.toList());
    } catch (_) {}
    modelsNotifier.value = cur.copyWith(
      enabledIds: Set<String>.unmodifiable(nextEnabled),
      clearError: true,
    );
  }

  Future<List<Map<String, dynamic>>> getActiveNativeModelConfigs() async {
    final st = await refreshModelsState();
    final out = <Map<String, dynamic>>[];
    for (final m in modelCatalog) {
      final isEn = st.enabledIds.contains(m.id);
      if (m.builtIn) {
        out.add({
          'id': m.id,
          'name': m.shortName,
          'path': '',
          'weight': m.weight,
          'enabled': isEn,
          'isDetector': m.isDetector,
        });
      } else {
        final f = await _getModelFile(m.id);
        if (await f.exists() && await f.length() > 1024 * 1024) {
          out.add({
            'id': m.id,
            'name': m.shortName,
            'path': f.path,
            'weight': m.weight,
            'enabled': isEn,
            'isDetector': m.isDetector,
          });
        }
      }
    }
    if (out.isEmpty) {
      out.add({
        'id': 'arcface_mbf',
        'name': 'Mức 1 • Nhanh',
        'path': '',
        'weight': 0.40,
        'enabled': true,
      });
    }
    return out;
  }

  Future<List<Map<String, String>>> _getNativeExtractSpecs() async {
    final cfgs = await getActiveNativeModelConfigs();
    return cfgs
        .where((c) => c['isDetector'] != true)
        .map((c) => {
              'id': (c['id'] ?? '').toString(),
              'path': (c['path'] ?? '').toString(),
            })
        .toList();
  }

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

  Map<String, FaceEmbeddingEntry>? _memStore;
  Map<String, int>? _memNoPhotoMap;
  bool _legacyCleaned = false;

  Future<Map<String, FaceEmbeddingEntry>> loadAll({bool forceReload = false}) async {
    if (!forceReload && _memStore != null) {
      return Map<String, FaceEmbeddingEntry>.from(_memStore!);
    }
    try {
      if (!_legacyCleaned) {
        _legacyCleaned = true;
        await _cleanupLegacyStore();
      }
      final decoded = await _readRawStore();
      final rawNoPhoto = decoded['noPhotoCheckedAt'];
      final parsedNoPhoto = <String, int>{};
      if (rawNoPhoto is Map) {
        for (final e in rawNoPhoto.entries) {
          final ts = e.value is int
              ? e.value as int
              : int.tryParse('${e.value}') ?? 0;
          if (ts > 0) parsedNoPhoto[e.key.toString()] = ts;
        }
      }
      _memNoPhotoMap = parsedNoPhoto;

      final items = decoded['items'];
      if (items is! List) {
        _memStore = {};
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
      final purgedCount = _purgePlaceholderAndDuplicateEntries(map);
      _memStore = Map<String, FaceEmbeddingEntry>.from(map);
      if (purgedCount > 0) {
        try {
          await saveAll(map, noPhotoCheckedAt: parsedNoPhoto);
        } catch (_) {}
      }
      bgSyncNotifier.value = bgSyncNotifier.value.copyWith(
        indexedCount: map.length,
        indexedKeys: Set<String>.unmodifiable(map.keys),
      );
      return Map<String, FaceEmbeddingEntry>.from(map);
    } catch (_) {
      return {};
    }
  }

  Future<Map<String, int>> _loadNoPhotoMap() async {
    if (_memNoPhotoMap != null) {
      return Map<String, int>.from(_memNoPhotoMap!);
    }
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
    _memNoPhotoMap = Map<String, int>.from(out);
    return out;
  }

  Future<void> saveAll(
    Map<String, FaceEmbeddingEntry> map, {
    Map<String, int>? noPhotoCheckedAt,
  }) async {
    final f = await _getStoreFile();
    final existingNoPhoto = noPhotoCheckedAt ?? await _loadNoPhotoMap();
    _memStore = Map<String, FaceEmbeddingEntry>.from(map);
    _memNoPhotoMap = Map<String, int>.from(existingNoPhoto);
    final payload = {
      'version': 3,
      'updatedAt': DateTime.now().toIso8601String(),
      'items': map.values.map((e) => e.toJson()).toList(),
      'noPhotoCheckedAt': existingNoPhoto,
    };
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(payload), flush: true);
    if (await f.exists()) {
      try {
        await f.delete();
      } catch (_) {}
    }
    await tmp.rename(f.path);
    bgSyncNotifier.value = bgSyncNotifier.value.copyWith(
      indexedCount: map.length,
      indexedKeys: Set<String>.unmodifiable(map.keys),
    );
  }

  /// Xoá ảnh đại diện cục bộ và dữ liệu nhận diện khuôn mặt của 1 học sinh khỏi máy.
  Future<bool> deleteStudentFace(String hoTen, String lop) async {
    final cleanName = hoTen.trim();
    final cleanLop = lop.trim();
    if (cleanName.isEmpty) return false;
    final key = makeKey(cleanName, cleanLop);
    await StudentAvatarCache.instance.deleteAvatar(cleanName, cleanLop);
    try {
      final store = await loadAll();
      final removed = store.remove(key) != null;
      if (removed) {
        await saveAll(store);
      }
      return removed;
    } catch (_) {
      return false;
    }
  }

  Future<void> clearAll() async {
    stopBackgroundAutoSync();
    _memStore = {};
    _memNoPhotoMap = {};
    try {
      final f = await _getStoreFile();
      if (await f.exists()) {
        await f.delete();
      }
      await _cleanupLegacyStore();
      await StudentAvatarCache.instance.clearAll();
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
      'avatar_nam',
      'avatar_nu',
      'avatar-nam',
      'avatar-nu',
      'user-default',
      'user_default',
      'placeholder',
      'anonymous',
      'khongcoanh',
      'khong_co_anh',
      'chua_co_anh',
      '/avatar.png',
      '/avatar.jpg',
      '/default.png',
      '/default.jpg',
      '/user.png',
      '/user.jpg',
      '/student.png',
      '/hocsinh.png',
      '/nam.png',
      '/nu.png',
      '/male.png',
      '/female.png',
      'blank.png',
      'empty.png',
    ];
    for (final tok in badTokens) {
      if (u.contains(tok)) return false;
    }
    return true;
  }

  double _cosineSim(List<double> a, List<double> b) {
    final n = a.length < b.length ? a.length : b.length;
    if (n < 32) return 0.0;
    double dot = 0.0;
    for (int i = 0; i < n; i++) {
      dot += a[i] * b[i];
    }
    return dot;
  }

  /// Loại bỏ các bản ghi dùng ảnh đại diện mặc định hoặc bị trùng ảnh giữa nhiều học sinh.
  int _purgePlaceholderAndDuplicateEntries(Map<String, FaceEmbeddingEntry> map) {
    if (map.isEmpty) return 0;
    final toRemove = <String>{};

    // 1. Lọc URL ảnh mặc định / không hợp lệ
    final urlCounts = <String, List<String>>{};
    for (final e in map.entries) {
      final u = e.value.photoUrl.trim();
      if (u.isEmpty) continue;
      if (!u.startsWith('bytes:') && !_isValidPhotoUrl(u)) {
        toRemove.add(e.key);
        continue;
      }
      urlCounts.putIfAbsent(u, () => []).add(e.key);
    }

    // 2. Nếu >= 2 học sinh khác nhau dùng chung 1 photoUrl -> chắc chắn là ảnh mặc định hoặc lỗi ghép nhầm
    for (final group in urlCounts.values) {
      if (group.length >= 2) {
        toRemove.addAll(group);
      }
    }

    // 3. Nếu >= 2 học sinh khác nhau có vector khuôn mặt giống hệt nhau (>= 0.995) -> ảnh mẫu trùng nhau
    final remaining = map.entries
        .where((e) => !toRemove.contains(e.key))
        .toList();
    for (int i = 0; i < remaining.length; i++) {
      if (toRemove.contains(remaining[i].key)) continue;
      final embA = remaining[i].value.emb;
      if (embA.length < 32) continue;
      for (int j = i + 1; j < remaining.length; j++) {
        if (toRemove.contains(remaining[j].key)) continue;
        final embB = remaining[j].value.emb;
        if (embB.length == embA.length && _cosineSim(embA, embB) >= 0.995) {
          toRemove.add(remaining[i].key);
          toRemove.add(remaining[j].key);
        }
      }
    }

    for (final k in toRemove) {
      map.remove(k);
    }
    return toRemove.length;
  }

  Future<Uint8List?> _extractPhotoBytesFromDetail(
      Map<String, dynamic> detailRes) async {
    final rawUrl = (detailRes['photoUrl'] ?? '').toString().trim();
    // Nếu có URL nhưng là ảnh mặc định (no-avatar, default...) -> bỏ qua ngay, không đọc photoDataUri
    if (rawUrl.isNotEmpty && !_isValidPhotoUrl(rawUrl)) {
      return null;
    }
    final rawDataUri = (detailRes['photoDataUri'] ?? '').toString().trim();
    if (rawDataUri.startsWith('data:image/') && rawDataUri.contains(',')) {
      try {
        final bytes = base64Decode(rawDataUri.split(',').last.trim());
        if (bytes.length > 500) return bytes;
      } catch (_) {}
    }
    if (_isValidPhotoUrl(rawUrl)) {
      try {
        final resp = await http
            .get(Uri.parse(rawUrl))
            .timeout(const Duration(seconds: 10));
        if (resp.statusCode == 200 && resp.bodyBytes.length > 500) {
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
    if (sRes['ok'] != true) {
      throw Exception('NETWORK_OR_SESSION_ERROR');
    }
    Map<String, dynamic>? target;
    if (sRes['items'] is List) {
      final list = (sRes['items'] as List).whereType<Map>().toList();
      if (list.isNotEmpty) {
        final nameNorm = OfflineCacheService.normalizeVn(st.hoTen).trim();
        final lopNorm = OfflineCacheService.normalizeVn(st.lop).trim();
        final exact = list.where((e) {
          final eName = OfflineCacheService.normalizeVn(
            (e['ho_ten'] ?? e['ten'] ?? e['hoTen'] ?? e['name'] ?? '').toString(),
          ).trim();
          final eLop = OfflineCacheService.normalizeVn(
            (e['ten_lop'] ?? e['lop'] ?? '').toString(),
          ).trim();
          final nameMatch = eName == nameNorm;
          final lopMatch = lopNorm.isEmpty || eLop == lopNorm;
          return nameMatch && lopMatch;
        }).toList();
        if (exact.isNotEmpty) {
          target = Map<String, dynamic>.from(exact.first);
        }
      }
    }
    if (target == null) return null;

    final detailRes = await onGetDetailOnline(target);
    if (detailRes['ok'] != true) {
      throw Exception('NETWORK_OR_SESSION_ERROR');
    }

    final photoBytes = await _extractPhotoBytesFromDetail(detailRes);
    if (photoBytes == null) return null;

    // Lưu luôn ảnh đại diện học sinh vào bộ nhớ máy để hiển thị tức thì & offline
    await StudentAvatarCache.instance.saveAvatarBytes(
      hoTen: st.hoTen,
      lop: st.lop,
      bytes: photoBytes,
    );

    final specs = await _getNativeExtractSpecs();
    final embsMap = await BackgroundPermissionService.instance
        .extractFaceEmbeddingsMulti(photoBytes, specs);
    if (embsMap == null || embsMap.isEmpty) return null;
    final primaryEmb = embsMap['arcface_mbf'] ?? embsMap.values.first;

    final rawUrl = (detailRes['photoUrl'] ?? '').toString().trim();
    final photoSig = _isValidPhotoUrl(rawUrl)
        ? rawUrl
        : 'bytes:${photoBytes.length}';

    return FaceEmbeddingEntry(
      key: makeKey(st.hoTen, st.lop),
      hoTen: st.hoTen,
      lop: st.lop,
      emb: primaryEmb,
      embs: embsMap,
      photoUrl: photoSig,
    );
  }

  /// Trích xuất bổ sung vector khuôn mặt từ byte ảnh đã có sẵn (từ Lớp & Ảnh hoặc ảnh thẻ mới chụp)
  /// mà không tải mạng lại; bỏ qua ngay nếu học sinh đã có vector (trừ khi forceReplace = true).
  Future<bool> indexSingleFromBytesIfMissing({
    required String hoTen,
    required String lop,
    required Uint8List photoBytes,
    bool forceReplace = false,
  }) async {
    if (!Platform.isAndroid || photoBytes.length < 500) return false;
    final cleanName = hoTen.trim();
    final cleanLop = lop.trim();
    if (cleanName.isEmpty) return false;

    final key = makeKey(cleanName, cleanLop);
    try {
      final store = await loadAll();
      final existing = store[key];
      final specs = await _getNativeExtractSpecs();
      final activeIds = specs
          .map((e) => e['id'] ?? '')
          .where((e) => e.isNotEmpty)
          .toList();
      if (!forceReplace &&
          existing != null &&
          activeIds.every((id) => existing.effectiveEmbs.containsKey(id))) {
        return false;
      }

      final embsMap = await BackgroundPermissionService.instance
          .extractFaceEmbeddingsMulti(photoBytes, specs);
      if (embsMap == null || embsMap.isEmpty) return false;

      final primaryEmb = embsMap['arcface_mbf'] ?? embsMap.values.first;
      store[key] = FaceEmbeddingEntry(
        key: key,
        hoTen: cleanName,
        lop: cleanLop,
        emb: primaryEmb,
        embs: embsMap,
        extraEmbs: forceReplace ? const {} : (existing?.extraEmbs ?? const {}),
        photoUrl: 'bytes:${photoBytes.length}',
      );
      final noPhotoMap = await _loadNoPhotoMap();
      noPhotoMap.remove(key);
      await saveAll(store, noPhotoCheckedAt: noPhotoMap);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Trích xuất bổ sung theo lô các em chưa có vector (chỉ đọc/ghi JSON 1 lần duy nhất,
  /// tránh lag UI khi mở Lớp & Ảnh).
  Future<int> indexBatchFromBytesIfMissing(
    List<Map<String, dynamic>> items,
  ) async {
    if (!Platform.isAndroid || items.isEmpty) return 0;
    try {
      final store = await loadAll();
      final specs = await _getNativeExtractSpecs();
      final activeIds = specs
          .map((e) => e['id'] ?? '')
          .where((e) => e.isNotEmpty)
          .toList();

      final pending = <Map<String, dynamic>>[];
      for (final item in items) {
        final cleanName = '${item['hoTen'] ?? ''}'.trim();
        final cleanLop = '${item['lop'] ?? ''}'.trim();
        final bytes = item['bytes'];
        if (cleanName.isEmpty || bytes is! Uint8List || bytes.length < 500) {
          continue;
        }
        final key = makeKey(cleanName, cleanLop);
        final existing = store[key];
        if (existing != null &&
            activeIds.every((id) => existing.effectiveEmbs.containsKey(id))) {
          continue;
        }
        pending.add({
          'key': key,
          'hoTen': cleanName,
          'lop': cleanLop,
          'bytes': bytes,
          'existing': existing,
        });
      }
      if (pending.isEmpty) return 0;

      final noPhotoMap = await _loadNoPhotoMap();
      int added = 0;
      for (final p in pending) {
        final bytes = p['bytes'] as Uint8List;
        final key = p['key'] as String;
        final existing = p['existing'] as FaceEmbeddingEntry?;
        try {
          final embsMap = await BackgroundPermissionService.instance
              .extractFaceEmbeddingsMulti(bytes, specs);
          if (embsMap != null && embsMap.isNotEmpty) {
            final primaryEmb = embsMap['arcface_mbf'] ?? embsMap.values.first;
            store[key] = FaceEmbeddingEntry(
              key: key,
              hoTen: p['hoTen'] as String,
              lop: p['lop'] as String,
              emb: primaryEmb,
              embs: embsMap,
              extraEmbs: existing?.extraEmbs ?? const {},
              photoUrl: 'bytes:${bytes.length}',
            );
            noPhotoMap.remove(key);
            added++;
          }
        } catch (_) {}
        // Nghỉ ngắn giữa mỗi em để UI luôn mượt 60fps
        await Future.delayed(const Duration(milliseconds: 260));
      }
      if (added > 0) {
        await saveAll(store, noPhotoCheckedAt: noPhotoMap);
      }
      return added;
    } catch (_) {
      return 0;
    }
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

    final key = makeKey(cleanName, cleanLop);
    final rawUrl = (detailRes['photoUrl'] ?? '').toString().trim();
    final photoBytes = await _extractPhotoBytesFromDetail(detailRes);
    if (photoBytes == null) {
      // Học sinh thực tế không có ảnh -> xóa ngay nếu trước đây bị lưu nhầm
      await StudentAvatarCache.instance.deleteAvatar(cleanName, cleanLop);
      final store = await loadAll();
      if (store.remove(key) != null) {
        await saveAll(store);
      }
      return;
    }

    // Luôn lưu/cập nhật ảnh đại diện cục bộ ngay khi mở hồ sơ
    await StudentAvatarCache.instance.saveAvatarBytes(
      hoTen: cleanName,
      lop: cleanLop,
      bytes: photoBytes,
    );

    final photoSig = _isValidPhotoUrl(rawUrl)
        ? rawUrl
        : 'bytes:${photoBytes.length}';
    final store = await loadAll();
    final specs = await _getNativeExtractSpecs();
    final activeIds = specs.map((e) => e['id'] ?? '').where((e) => e.isNotEmpty).toList();
    final existing = store[key];
    if (existing != null &&
        existing.photoUrl.isNotEmpty &&
        existing.photoUrl == photoSig &&
        existing.hasAllModels(activeIds)) {
      return; // Ảnh giống hệt & đã đủ vector cho mọi mô hình đang bật
    }

    final embsMap = await BackgroundPermissionService.instance
        .extractFaceEmbeddingsMulti(photoBytes, specs);
    if (embsMap == null || embsMap.isEmpty) return;

    final merged = <String, List<double>>{};
    if (existing != null && existing.photoUrl == photoSig) {
      merged.addAll(existing.effectiveEmbs);
    }
    merged.addAll(embsMap);
    final primaryEmb = merged['arcface_mbf'] ?? merged.values.first;

    store[key] = FaceEmbeddingEntry(
      key: key,
      hoTen: cleanName,
      lop: cleanLop,
      emb: primaryEmb,
      embs: merged,
      extraEmbs: existing?.extraEmbs ?? const {},
      photoUrl: photoSig,
    );
    _purgePlaceholderAndDuplicateEntries(store);
    await saveAll(store);
  }

    /// Tải & cập nhật dữ liệu khuôn mặt học sinh chạy bền bỉ ở chế độ nền (không bị hủy khi đóng hộp thoại hay chuyển tab).
  /// Đồng bộ ảnh đại diện giáo viên từ vnEdu vào kho khuôn mặt (gắn nhóm 'Giáo viên').
  Future<({int totalTeachers, int withPhoto, int newlyIndexed, String error})>
      indexTeachersFromBridge({
    required Future<Map<String, dynamic>> Function() onFetchTeacherPhotos,
    bool isManual = false,
    bool updateBgNotifier = true,
  }) async {
    if (!Platform.isAndroid) {
      return (totalTeachers: 0, withPhoto: 0, newlyIndexed: 0, error: '');
    }
    if (updateBgNotifier) {
      final curStore = await loadAll();
      bgSyncNotifier.value = bgSyncNotifier.value.copyWith(
        isRunning: true,
        done: 0,
        total: 1,
        indexedCount: curStore.length,
        currentName: 'Giáo viên toàn trường',
        statusMessage: 'Đang tải danh sách & ảnh giáo viên từ vnEdu...',
      );
    }
    try {
      final rawRes = await onFetchTeacherPhotos();
      final res = (rawRes['result'] is Map)
          ? Map<String, dynamic>.from(rawRes['result'] as Map)
          : rawRes;
      if (res['ok'] != true) {
        final err = (res['error'] ?? 'Không tải được danh sách giáo viên từ vnEdu.').toString();
        if (updateBgNotifier) {
          final curStore = await loadAll();
          bgSyncNotifier.value = bgSyncNotifier.value.copyWith(
            isRunning: false,
            indexedCount: curStore.length,
            currentName: '',
            statusMessage: isManual ? err : '',
          );
        }
        return (totalTeachers: 0, withPhoto: 0, newlyIndexed: 0, error: err);
      }
      final rawList = (res['teachers'] is List) ? (res['teachers'] as List) : const [];
      final batch = <({String hoTen, String lop, Uint8List bytes, String photoUrl})>[];
      for (final item in rawList) {
        if (item is! Map) continue;
        final hoTen = (item['hoTen'] ?? '').toString().trim();
        final dataUri = (item['photoDataUri'] ?? '').toString().trim();
        final photoUrl = (item['photoUrl'] ?? '').toString().trim();
        if (hoTen.isEmpty || dataUri.isEmpty) continue;
        final comma = dataUri.indexOf(',');
        if (comma <= 0) continue;
        try {
          final bytes = base64Decode(dataUri.substring(comma + 1));
          if (bytes.length < 100) continue;
          await StudentAvatarCache.instance.saveBytes(
            hoTen: hoTen,
            lop: teacherClassTag,
            bytes: bytes,
            photoUrl: photoUrl,
          );
          batch.add((
            hoTen: hoTen,
            lop: teacherClassTag,
            bytes: bytes,
            photoUrl: photoUrl,
          ));
        } catch (_) {}
      }
      int added = 0;
      if (batch.isNotEmpty) {
        added = await indexBatchFromBytesIfMissing(batch);
      }
      final updatedStore = await loadAll();
      final gvCount = updatedStore.values.where(isTeacherEntry).length;
      if (updateBgNotifier) {
        bgSyncNotifier.value = bgSyncNotifier.value.copyWith(
          isRunning: false,
          done: batch.length,
          total: batch.length,
          newlyIndexed: added,
          indexedCount: updatedStore.length,
          indexedKeys: Set<String>.unmodifiable(updatedStore.keys),
          currentName: '',
          statusMessage: batch.isEmpty
              ? 'Đã quét ${rawList.length} giáo viên trên vnEdu (chưa có giáo viên nào gắn ảnh đại diện).'
              : 'Đã đồng bộ ảnh giáo viên: thêm mới $added GV (tổng đang lưu $gvCount GV trong kho).',
        );
      }
      return (
        totalTeachers: rawList.length,
        withPhoto: batch.length,
        newlyIndexed: added,
        error: '',
      );
    } catch (e) {
      final err = 'Lỗi tải ảnh giáo viên: $e';
      if (updateBgNotifier) {
        final curStore = await loadAll();
        bgSyncNotifier.value = bgSyncNotifier.value.copyWith(
          isRunning: false,
          indexedCount: curStore.length,
          currentName: '',
          statusMessage: isManual ? err : '',
        );
      }
      return (totalTeachers: 0, withPhoto: 0, newlyIndexed: 0, error: err);
    }
  }

  Future<void> startBackgroundAutoSync({
    required List<StudentEntry> students,
    required Future<Map<String, dynamic>> Function(String pattern,
            {String? lop})
        onSearchOnline,
    required Future<Map<String, dynamic>> Function(Map<String, dynamic> rawItem)
        onGetDetailOnline,
    Future<Map<String, dynamic>> Function()? onFetchTeacherPhotos,
    bool includeTeachers = false,
    bool isManual = false,
  }) async {
    if (!Platform.isAndroid) return;
    if (students.isEmpty) return;
    if (bgSyncNotifier.value.isRunning || _manualIndexingActive) return;

    final enabled = await isAutoSyncEnabled();
    if (!isManual && !enabled) return;

    final netCheck = await checkNetworkForDownload();
    if (!netCheck.allowed) {
      if (isManual) {
        bgSyncNotifier.value = bgSyncNotifier.value.copyWith(
          isRunning: false,
          statusMessage: netCheck.reason,
        );
      }
      return;
    }

    final store = await loadAll();
    final noPhotoMap = await _loadNoPhotoMap();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final retryWindowMs = _noPhotoRetryDays * 24 * 3600 * 1000;

    final activeSpecs = await _getNativeExtractSpecs();
    final activeIds = activeSpecs
        .map((e) => e['id'] ?? '')
        .where((e) => e.isNotEmpty)
        .toList();

    final pending = <StudentEntry>[];
    int skippedExisting = 0;
    for (final st in students) {
      final key = makeKey(st.hoTen, st.lop);
      final existing = store[key];
      if (existing != null &&
          existing.alignVer >= FaceEmbeddingEntry.currentAlignVer &&
          existing.hasAllModels(activeIds)) {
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
      if (includeTeachers && onFetchTeacherPhotos != null) {
        await indexTeachersFromBridge(
          onFetchTeacherPhotos: onFetchTeacherPhotos,
          isManual: isManual,
          updateBgNotifier: true,
        );
        return;
      }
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

    await StudentAvatarCache.instance.ensureLoaded();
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

        var usedLocalCache = false;
        try {
          FaceEmbeddingEntry? entry;
          final prevExisting = store[key];
          final cachedAvatar = StudentAvatarCache.instance.getCachedFile(st.hoTen, st.lop);
          if (prevExisting != null && cachedAvatar != null && await cachedAvatar.exists()) {
            try {
              final localBytes = await cachedAvatar.readAsBytes();
              if (localBytes.length >= 500) {
                final embsMap = await BackgroundPermissionService.instance
                    .extractFaceEmbeddingsMulti(localBytes, activeSpecs);
                if (embsMap != null && embsMap.isNotEmpty) {
                  final primaryEmb = embsMap['arcface_mbf'] ?? embsMap.values.first;
                  entry = FaceEmbeddingEntry(
                    key: key,
                    hoTen: st.hoTen,
                    lop: st.lop,
                    emb: primaryEmb,
                    embs: embsMap,
                    extraEmbs: prevExisting.extraEmbs,
                    photoUrl: prevExisting.photoUrl.isNotEmpty
                        ? prevExisting.photoUrl
                        : 'bytes:${localBytes.length}',
                    alignVer: FaceEmbeddingEntry.currentAlignVer,
                  );
                  usedLocalCache = true;
                }
              }
            } catch (_) {}
          }
          entry ??= await _fetchAndExtractOne(
            st: st,
            onSearchOnline: onSearchOnline,
            onGetDetailOnline: onGetDetailOnline,
          );
          if (_bgCancelRequested || _manualIndexingActive) break;
          if (entry != null) {
            final prev = store[key];
            if (prev != null &&
                prev.alignVer >= FaceEmbeddingEntry.currentAlignVer &&
                (prev.photoUrl.isEmpty || prev.photoUrl == entry.photoUrl)) {
              final mergedEmbs = <String, List<double>>{
                ...prev.effectiveEmbs,
                ...entry.effectiveEmbs,
              };
              store[key] = FaceEmbeddingEntry(
                key: entry.key,
                hoTen: entry.hoTen,
                lop: entry.lop,
                emb: mergedEmbs['arcface_mbf'] ?? entry.emb,
                embs: mergedEmbs,
                extraEmbs: prev.extraEmbs,
                photoUrl: entry.photoUrl,
              );
            } else {
              store[key] = FaceEmbeddingEntry(
                key: entry.key,
                hoTen: entry.hoTen,
                lop: entry.lop,
                emb: entry.emb,
                embs: entry.embs,
                extraEmbs: prev?.extraEmbs ?? const {},
                photoUrl: entry.photoUrl,
              );
            }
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

        // Nghỉ 25ms nếu nâng cấp offline từ ảnh cache máy, 180ms nếu tải từ mạng vnEdu
        await Future.delayed(Duration(milliseconds: usedLocalCache ? 25 : 180));
      }

      if (unsaved > 0) {
        await saveAll(store, noPhotoCheckedAt: noPhotoMap);
      }
      if (!_bgCancelRequested && includeTeachers && onFetchTeacherPhotos != null) {
        final tRes = await indexTeachersFromBridge(
          onFetchTeacherPhotos: onFetchTeacherPhotos,
          isManual: isManual,
          updateBgNotifier: false,
        );
        newlyIndexed += tRes.newlyIndexed;
        final latest = await loadAll();
        store
          ..clear()
          ..addAll(latest);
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
      // Lọc nhanh các học sinh đã có dữ liệu trước khi chạy pipeline 3 luồng song song
      final pending = <StudentEntry>[];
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
        pending.add(st);
      }

      // Pipeline 3 luồng tải ảnh & hồ sơ song song gối đầu với trích xuất ONNX (nhanh gấp 2.5 - 4 lần)
      int cursor = 0;
      bool savingNow = false;
      Future<void> flushIfNeeded() async {
        if (savingNow || unsavedCount < 5) return;
        savingNow = true;
        unsavedCount = 0;
        try {
          await saveAll(store, noPhotoCheckedAt: noPhotoMap);
        } finally {
          savingNow = false;
        }
      }

      final workerCount = pending.length < 3 ? pending.length : 3;
      Future<void> runWorker() async {
        while (true) {
          if (isCancelled()) {
            cancelled = true;
            return;
          }
          if (cursor >= pending.length) return;
          final st = pending[cursor++];
          final key = makeKey(st.hoTen, st.lop);
          onProgress(done, students.length, newlyIndexed, st.hoTen);

          try {
            final entry = await _fetchAndExtractOne(
              st: st,
              onSearchOnline: onSearchOnline,
              onGetDetailOnline: onGetDetailOnline,
            );
            if (isCancelled()) {
              cancelled = true;
              return;
            }
            if (entry != null) {
              final prev = store[key];
              if (prev != null &&
                  (prev.photoUrl.isEmpty || prev.photoUrl == entry.photoUrl)) {
                final mergedEmbs = <String, List<double>>{
                  ...prev.effectiveEmbs,
                  ...entry.effectiveEmbs,
                };
                store[key] = FaceEmbeddingEntry(
                  key: entry.key,
                  hoTen: entry.hoTen,
                  lop: entry.lop,
                  emb: mergedEmbs['arcface_mbf'] ?? entry.emb,
                  embs: mergedEmbs,
                  extraEmbs: prev.extraEmbs,
                  photoUrl: entry.photoUrl,
                );
              } else {
                store[key] = FaceEmbeddingEntry(
                  key: entry.key,
                  hoTen: entry.hoTen,
                  lop: entry.lop,
                  emb: entry.emb,
                  embs: entry.embs,
                  extraEmbs: prev?.extraEmbs ?? const {},
                  photoUrl: entry.photoUrl,
                );
              }
              noPhotoMap.remove(key);
              newlyIndexed++;
              unsavedCount++;
              await flushIfNeeded();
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
      }

      if (!cancelled && workerCount > 0) {
        await Future.wait(List.generate(workerCount, (_) => runWorker()));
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
