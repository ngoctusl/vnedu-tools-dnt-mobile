import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_shared_data_store.dart';
import 'vnedu_v2_api_service.dart';
import '../utils/safe_local_storage.dart';

/// Các cơ chế ký số hỗ trợ trên vnEdu Hồ sơ giáo dục (`app.kyso.serv.*`)
enum KySoProvider {
  smartCa,
  mySign,
  bcy,
  vnptPlugin,
}

extension KySoProviderExt on KySoProvider {
  String get id {
    switch (this) {
      case KySoProvider.smartCa:
        return 'smartca';
      case KySoProvider.mySign:
        return 'mysign';
      case KySoProvider.bcy:
        return 'bcy';
      case KySoProvider.vnptPlugin:
        return 'vnptplugin';
    }
  }

  String get label {
    switch (this) {
      case KySoProvider.smartCa:
        return 'VNPT SmartCA';
      case KySoProvider.mySign:
        return 'Viettel MySign';
      case KySoProvider.bcy:
        return 'Ban Cơ yếu CP';
      case KySoProvider.vnptPlugin:
        return 'VNPT Plugin / IT3';
    }
  }

  String get subtitle {
    switch (this) {
      case KySoProvider.smartCa:
        return 'Ký số từ xa qua ứng dụng VNPT SmartCA trên điện thoại';
      case KySoProvider.mySign:
        return 'Ký số từ xa qua ứng dụng Viettel MySign (Remote Signing)';
      case KySoProvider.bcy:
        return 'Chứng thư số chuyên dùng Ban Cơ yếu Chính phủ';
      case KySoProvider.vnptPlugin:
        return 'Ký số qua chứng thư máy chủ / VNPT Plugin (IT3)';
    }
  }

  static KySoProvider fromId(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'mysign':
        return KySoProvider.mySign;
      case 'bcy':
        return KySoProvider.bcy;
      case 'vnptplugin':
        return KySoProvider.vnptPlugin;
      default:
        return KySoProvider.smartCa;
    }
  }
}

/// Vị trí đặt chữ ký số trên trang PDF
enum KySoSignPosition {
  auto,
  bottomRight,
  bottomLeft,
  topRight,
}

extension KySoSignPositionExt on KySoSignPosition {
  String get id {
    switch (this) {
      case KySoSignPosition.auto:
        return 'auto';
      case KySoSignPosition.bottomRight:
        return 'bottom_right';
      case KySoSignPosition.bottomLeft:
        return 'bottom_left';
      case KySoSignPosition.topRight:
        return 'top_right';
    }
  }

  String get label {
    switch (this) {
      case KySoSignPosition.auto:
        return 'Tự động theo mẫu';
      case KySoSignPosition.bottomRight:
        return 'Góc phải cuối trang';
      case KySoSignPosition.bottomLeft:
        return 'Góc trái cuối trang';
      case KySoSignPosition.topRight:
        return 'Góc phải đầu trang';
    }
  }

  static KySoSignPosition fromId(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'bottom_right':
        return KySoSignPosition.bottomRight;
      case 'bottom_left':
        return KySoSignPosition.bottomLeft;
      case 'top_right':
        return KySoSignPosition.topRight;
      default:
        return KySoSignPosition.auto;
    }
  }
}

class KySoConfig {
  final KySoProvider provider;
  final String account;
  final String serial;
  final String reason;
  final KySoSignPosition position;
  final int role; // 1 = GVBM, 2 = GVCN / TTCM, 3 = BGH

  const KySoConfig({
    this.provider = KySoProvider.smartCa,
    this.account = '',
    this.serial = '',
    this.reason = 'Ký duyệt hồ sơ giáo dục',
    this.position = KySoSignPosition.auto,
    this.role = 1,
  });

  KySoConfig copyWith({
    KySoProvider? provider,
    String? account,
    String? serial,
    String? reason,
    KySoSignPosition? position,
    int? role,
  }) {
    return KySoConfig(
      provider: provider ?? this.provider,
      account: account ?? this.account,
      serial: serial ?? this.serial,
      reason: reason ?? this.reason,
      position: position ?? this.position,
      role: role ?? this.role,
    );
  }

  Map<String, dynamic> toJson() => {
        'provider': provider.id,
        'account': account,
        'serial': serial,
        'reason': reason,
        'position': position.id,
        'role': role,
      };

  factory KySoConfig.fromJson(Map<String, dynamic> m) => KySoConfig(
        provider: KySoProviderExt.fromId(m['provider']?.toString()),
        account: (m['account'] ?? '').toString().trim(),
        serial: (m['serial'] ?? '').toString().trim(),
        reason: (m['reason'] ?? 'Ký duyệt hồ sơ giáo dục').toString().trim(),
        position: KySoSignPositionExt.fromId(m['position']?.toString()),
        role: int.tryParse((m['role'] ?? '1').toString()) ?? 1,
      );
}

class HoSoFolder {
  final String id;
  final String name;
  final String parentId;
  final bool locked;
  final int fileCount;
  final List<HoSoFolder> children;
  final String pathLabel;

  const HoSoFolder({
    required this.id,
    required this.name,
    this.parentId = '',
    this.locked = false,
    this.fileCount = 0,
    this.children = const [],
    this.pathLabel = '',
  });
}

class HoSoFile {
  final String id;
  final String name;
  final String ext;
  final String sizeLabel;
  final String version;
  final bool isSigned;
  final bool waitConfirm;
  final int signCount;
  final String creator;
  final String createdAt;
  final String note;
  final String folderId;
  final String folderName;
  final Map<String, dynamic> raw;

  const HoSoFile({
    required this.id,
    required this.name,
    this.ext = 'pdf',
    this.sizeLabel = '',
    this.version = '1',
    this.isSigned = false,
    this.waitConfirm = false,
    this.signCount = 0,
    this.creator = '',
    this.createdAt = '',
    this.note = '',
    this.folderId = '',
    this.folderName = '',
    this.raw = const {},
  });

  HoSoFile copyWith({
    bool? isSigned,
    bool? waitConfirm,
    String? note,
    int? signCount,
  }) {
    return HoSoFile(
      id: id,
      name: name,
      ext: ext,
      sizeLabel: sizeLabel,
      version: version,
      isSigned: isSigned ?? this.isSigned,
      waitConfirm: waitConfirm ?? this.waitConfirm,
      signCount: signCount ?? this.signCount,
      creator: creator,
      createdAt: createdAt,
      note: note ?? this.note,
      folderId: folderId,
      folderName: folderName,
      raw: raw,
    );
  }
}

class HoSoFavoriteFolder {
  final String id;
  final String name;
  final String pathLabel;
  final int pinnedAt;

  const HoSoFavoriteFolder({
    required this.id,
    required this.name,
    this.pathLabel = '',
    this.pinnedAt = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'pathLabel': pathLabel,
        'pinnedAt': pinnedAt,
      };

  factory HoSoFavoriteFolder.fromJson(Map<String, dynamic> m) =>
      HoSoFavoriteFolder(
        id: (m['id'] ?? '').toString(),
        name: (m['name'] ?? '').toString(),
        pathLabel: (m['pathLabel'] ?? '').toString(),
        pinnedAt: (m['pinnedAt'] as num?)?.toInt() ?? 0,
      );
}

class HoSoFavoriteFile {
  final String id;
  final String name;
  final String folderId;
  final String folderName;
  final String ext;
  final bool isSigned;
  final String version;
  final int pinnedAt;

  const HoSoFavoriteFile({
    required this.id,
    required this.name,
    this.folderId = '',
    this.folderName = '',
    this.ext = 'pdf',
    this.isSigned = false,
    this.version = '1',
    this.pinnedAt = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'folderId': folderId,
        'folderName': folderName,
        'ext': ext,
        'isSigned': isSigned,
        'version': version,
        'pinnedAt': pinnedAt,
      };

  factory HoSoFavoriteFile.fromJson(Map<String, dynamic> m) => HoSoFavoriteFile(
        id: (m['id'] ?? '').toString(),
        name: (m['name'] ?? '').toString(),
        folderId: (m['folderId'] ?? '').toString(),
        folderName: (m['folderName'] ?? '').toString(),
        ext: (m['ext'] ?? 'pdf').toString(),
        isSigned: m['isSigned'] == true,
        version: (m['version'] ?? '1').toString(),
        pinnedAt: (m['pinnedAt'] as num?)?.toInt() ?? 0,
      );
}

/// Dịch vụ Hồ sơ giáo dục & Ký số 100% Native (không nhảy qua WebView).
/// Liên kết trực tiếp với AppSharedDataStore (năm học chuẩn 2026, phiên vnEdu)
/// và cụm API `app.kyso.serv.*`.
class HoSoGiaoDucService {
  HoSoGiaoDucService._();

  static const String _prefFavFolders = 'dnt_hoso_fav_folders_v1';
  static const String _prefFavFiles = 'dnt_hoso_fav_files_v1';
  static const String _prefFavFoldersV2 = 'dnt_hoso_fav_folders_v2_';
  static const String _prefFavFilesV2 = 'dnt_hoso_fav_files_v2_';
  static const String _prefTreeCachePrefix = 'dnt_hoso_tree_cache_v1_';
  static const String _prefKySoConfig = 'dnt_hoso_kyso_config_v1';

  /// Lấy mã năm học 4 chữ số chuẩn vnEdu (vd: tháng 1/2027 -> "2026", từ "2026 - 2027" -> "2026")
  /// đồng bộ trực tiếp từ Kho dữ liệu chung `AppSharedDataStore.instance`.
  static String resolveAppNamHoc({String? override}) {
    final now = DateTime.now();
    final vnDefault = (now.month < 8 ? now.year - 1 : now.year).toString();
    final candidates = <String>[
      if (override != null && override.trim().isNotEmpty) override.trim(),
      AppSharedDataStore.instance.namHoc.trim(),
      AppSharedDataStore.instance.effectiveSchoolYear.trim(),
    ];
    for (final raw in candidates) {
      final m = RegExp(r'(\d{4})').firstMatch(raw);
      if (m != null) {
        final y = int.tryParse(m.group(1)!) ?? 0;
        if (y >= 2018 && y <= now.year + 1) {
          return y.toString();
        }
      }
    }
    return vnDefault;
  }

  static String formatSchoolYearLabel(String appNamHoc) {
    final y = int.tryParse(appNamHoc.trim());
    if (y == null) return appNamHoc;
    return '$y - ${y + 1}';
  }

  // ---------------- Favorites & Config Persistence ----------------

  static Future<List<HoSoFavoriteFolder>> loadFavoriteFolders({String? namHoc}) async {
    final year = resolveAppNamHoc(override: namHoc);
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString('$_prefFavFoldersV2$year') ?? sp.getString(_prefFavFolders);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .whereType<Map>()
            .map((e) => HoSoFavoriteFolder.fromJson(Map<String, dynamic>.from(e)))
            .where((e) => e.id.isNotEmpty)
            .toList()
          ..sort((a, b) => b.pinnedAt.compareTo(a.pinnedAt));
      }
    } catch (_) {}
    return [];
  }

  static Future<List<HoSoFavoriteFile>> loadFavoriteFiles({String? namHoc}) async {
    final year = resolveAppNamHoc(override: namHoc);
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString('$_prefFavFilesV2$year') ?? sp.getString(_prefFavFiles);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .whereType<Map>()
            .map((e) => HoSoFavoriteFile.fromJson(Map<String, dynamic>.from(e)))
            .where((e) => e.id.isNotEmpty)
            .toList()
          ..sort((a, b) => b.pinnedAt.compareTo(a.pinnedAt));
      }
    } catch (_) {}
    return [];
  }

  static Future<List<HoSoFavoriteFolder>> toggleFavoriteFolder(
    HoSoFolder folder, {
    String? namHoc,
  }) async {
    final year = resolveAppNamHoc(override: namHoc);
    final current = await loadFavoriteFolders(namHoc: year);
    final idx = current.indexWhere((e) => e.id == folder.id);
    if (idx >= 0) {
      current.removeAt(idx);
    } else {
      current.insert(
        0,
        HoSoFavoriteFolder(
          id: folder.id,
          name: folder.name,
          pathLabel: folder.pathLabel,
          pinnedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      '$_prefFavFoldersV2$year',
      jsonEncode(current.map((e) => e.toJson()).toList()),
    );
    return current;
  }

  static Future<List<HoSoFavoriteFile>> toggleFavoriteFile(
    HoSoFile file, {
    String? namHoc,
  }) async {
    final year = resolveAppNamHoc(override: namHoc);
    final current = await loadFavoriteFiles(namHoc: year);
    final idx = current.indexWhere((e) => e.id == file.id);
    if (idx >= 0) {
      current.removeAt(idx);
    } else {
      current.insert(
        0,
        HoSoFavoriteFile(
          id: file.id,
          name: file.name,
          folderId: file.folderId,
          folderName: file.folderName,
          ext: file.ext,
          isSigned: file.isSigned,
          version: file.version,
          pinnedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      '$_prefFavFilesV2$year',
      jsonEncode(current.map((e) => e.toJson()).toList()),
    );
    return current;
  }

  /// Nạp nhanh cây thư mục đã lưu theo schema version + TTL 7 ngày; nếu hỏng/lệch schema sẽ tự xóa.
  static Future<List<HoSoFolder>> loadCachedFolderTree({String? namHoc}) async {
    final year = resolveAppNamHoc(override: namHoc);
    final key = '$_prefTreeCachePrefix$year';
    final sp = await SharedPreferences.getInstance();
    try {
      final decoded = await SafeLocalStorage.readVersionedJson(
        sp,
        key,
        maxAge: const Duration(days: 7),
      );
      if (decoded == null) return [];
      return _parseFolderList(decoded, parentPath: '');
    } catch (_) {
      try {
        await sp.remove(key);
      } catch (_) {}
      return [];
    }
  }

  static Future<void> _saveCachedFolderTree(String year, dynamic rawTree) async {
    try {
      if (rawTree == null) return;
      final sp = await SharedPreferences.getInstance();
      await SafeLocalStorage.writeVersionedJson(
        sp,
        '$_prefTreeCachePrefix$year',
        rawTree,
      );
    } catch (_) {}
  }

  static Future<KySoConfig> loadKySoConfig() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_prefKySoConfig);
    if (raw == null || raw.isEmpty) return const KySoConfig();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return KySoConfig.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return const KySoConfig();
  }

  static Future<void> saveKySoConfig(KySoConfig cfg) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_prefKySoConfig, jsonEncode(cfg.toJson()));
  }

  // ---------------- JS Runner helper ----------------

  static final Map<String, Future<Map<String, dynamic>>> _inFlightReads = {};
  static DateTime? _lastCredsCheckAt;

  static void clearSessionCache() {
    _inFlightReads.clear();
    _lastCredsCheckAt = null;
  }

  static bool _isReadOnlyBody(String bodyJs) {
    final upper = bodyJs.toUpperCase();
    return !upper.contains("'POST'") &&
        !upper.contains('"POST"') &&
        !upper.contains('MUTATION: TRUE');
  }

  static Future<Map<String, dynamic>> _runJs(
    InAppWebViewController? controller,
    String bodyJs, {
    Map<String, dynamic> args = const {},
    Duration timeout = const Duration(seconds: 22),
    bool? allowRetry,
    String? dedupeKey,
  }) async {
    if (controller == null) {
      return {
        'ok': false,
        'error': 'Chưa kết nối phiên vnEdu. Hãy mở tab vnEdu để tự động đăng nhập.',
      };
    }

    final isRead = _isReadOnlyBody(bodyJs);
    final canRetry = allowRetry ?? isRead;
    final String? effectiveDedupeKey =
        dedupeKey ?? (isRead ? '${bodyJs.hashCode}:${jsonEncode(args)}' : null);

    if (effectiveDedupeKey != null &&
        _inFlightReads.containsKey(effectiveDedupeKey)) {
      return _inFlightReads[effectiveDedupeKey]!;
    }

    Future<Map<String, dynamic>> runWithRetry() async {
      // Cache kiểm tra chứng thư ký số 60 giây để tránh gọi thừa IPC mỗi lần mở thư mục
      final now = DateTime.now();
      if (_lastCredsCheckAt == null ||
          now.difference(_lastCredsCheckAt!) > const Duration(seconds: 60)) {
        try {
          await VnEduV2ApiService.checkKySoCredentials(controller)
              .timeout(const Duration(seconds: 5));
          _lastCredsCheckAt = DateTime.now();
        } catch (_) {}
      }

      final maxAttempts = canRetry ? 3 : 1;
      for (int attempt = 1; attempt <= maxAttempts; attempt++) {
        try {
          final res = await controller
              .callAsyncJavaScript(
                functionBody: '''
return (async () => {
  try {
    if (typeof window.__v2Call !== 'function') {
      return { ok: false, error: 'Phiên vnEdu chưa sẵn sàng. Vui lòng thử làm mới.' };
    }
    $bodyJs
  } catch (e) {
    return { ok: false, error: String((e && e.message) || e) };
  }
})();
''',
                arguments: args,
              )
              .timeout(timeout);
          if (res == null) {
            if (attempt < maxAttempts) {
              await Future<void>.delayed(Duration(milliseconds: attempt == 1 ? 350 : 800));
              continue;
            }
            return {'ok': false, 'error': 'Không nhận được phản hồi từ phiên vnEdu.'};
          }
          if (res.error != null && res.error!.trim().isNotEmpty) {
            return {'ok': false, 'error': res.error!.trim()};
          }
          final val = res.value;
          if (val is Map) {
            final mapped = Map<String, dynamic>.from(val);
            if (mapped['ok'] == false &&
                mapped['transient'] == true &&
                attempt < maxAttempts) {
              await Future<void>.delayed(Duration(milliseconds: attempt == 1 ? 350 : 800));
              continue;
            }
            return mapped;
          }
          return {'ok': false, 'error': 'Phản hồi dữ liệu không hợp lệ.'};
        } on TimeoutException {
          if (attempt < maxAttempts) {
            await Future<void>.delayed(Duration(milliseconds: attempt == 1 ? 350 : 800));
            continue;
          }
          return {
            'ok': false,
            'timeout': true,
            'error': 'Tải Hồ sơ giáo dục quá thời gian chờ (${timeout.inSeconds}s). Vui lòng thử lại.',
          };
        } catch (e) {
          if (attempt < maxAttempts) {
            await Future<void>.delayed(Duration(milliseconds: attempt == 1 ? 350 : 800));
            continue;
          }
          return {'ok': false, 'error': 'Lỗi kết nối vnEdu: $e'};
        }
      }
      return {'ok': false, 'error': 'Không thể kết nối dịch vụ Hồ sơ giáo dục.'};
    }

    final future = runWithRetry();
    if (effectiveDedupeKey != null) {
      _inFlightReads[effectiveDedupeKey] = future;
      future.whenComplete(() {
        if (_inFlightReads[effectiveDedupeKey] == future) {
          _inFlightReads.remove(effectiveDedupeKey);
        }
      });
    }
    return future;
  }

  // ---------------- Tree & File APIs (`app.kyso.serv.*`) ----------------

  /// Tải cây thư mục Hồ sơ giáo dục (`app.kyso.serv.thumuc.getList2` + fallback) & dung lượng lưu trữ
  static Future<Map<String, dynamic>> fetchFolderTree(
    InAppWebViewController? controller, {
    bool force = false,
    bool hopTaiLieu = false,
    String? namHocOverride,
  }) async {
    final effectiveNamHoc = resolveAppNamHoc(override: namHocOverride);

    final res = await _runJs(
      controller,
      r'''
const ctx = window.__v2Context ? window.__v2Context() : {};
const year = String(namHoc || ctx.namHoc || '').trim();

const hasNodes = (d) => {
  if (!d) return false;
  if (Array.isArray(d)) return d.length > 0;
  if (typeof d === 'object') {
    if (d.success === false) return false;
    const arr = d.children || d.data || d.items || d.rows || d.list || d.nodes;
    if (Array.isArray(arr) && arr.length > 0) return true;
    if (d.data && typeof d.data === 'object') {
      const inner = d.data.children || d.data.items || d.data.rows || d.data.list;
      if (Array.isArray(inner) && inner.length > 0) return true;
    }
  }
  return false;
};

const attempts = hopTaiLieu
  ? [
      ['app.kyso.serv.thumuc.getListHopTaiLieu', { node: 'root', app_nam_hoc: year, nam_hoc: year }],
      ['app.kyso.serv.thumuc.getListHopTaiLieu', { node: '0', app_nam_hoc: year, nam_hoc: year }],
      ['app.kyso.serv.thumuc.getListHopTaiLieu', { app_nam_hoc: year, nam_hoc: year }],
    ]
  : [
      ['app.kyso.serv.thumuc.getList2', { node: 'root', app_nam_hoc: year, nam_hoc: year }],
      ['app.kyso.serv.thumuc.getList2', { node: '0', app_nam_hoc: year, nam_hoc: year }],
      ['app.kyso.serv.thumuc.getList2', { app_nam_hoc: year, nam_hoc: year }],
      ['app.kyso.serv.thumuc.getList3', { node: 'root', app_nam_hoc: year, nam_hoc: year }],
      ['app.kyso.serv.thumuc.getListRootMenu', { app_nam_hoc: year, nam_hoc: year }],
    ];

let rawTree = null;
let usedCall = '';
let lastErr = '';
let sessionExpired = false;

const quotaPromise = window.__v2Call(
  'app.kyso.serv.file.checkDungLuongHss',
  { app_nam_hoc: year, nam_hoc: year },
  'GET',
  8000,
  { force: !!force, ttlMs: 60000 }
);

for (const [ep, params] of attempts) {
  const r = await window.__v2Call(ep, params, 'GET', 12000, { force: !!force, ttlMs: 45000 });
  if (r.sessionExpired) {
    sessionExpired = true;
    lastErr = r.error || 'Phiên đăng nhập vnEdu đã hết hạn.';
    break;
  }
  if (hasNodes(r.data)) {
    rawTree = r.data;
    usedCall = ep;
    break;
  }
  if (r.data && r.data.success === false && (r.data.msg || r.data.message)) {
    lastErr = String(r.data.msg || r.data.message);
  } else if (!r.ok && r.error) {
    lastErr = String(r.error);
  }
}

const quotaRes = await quotaPromise;

if (sessionExpired) {
  return { ok: false, sessionExpired: true, error: lastErr };
}

return {
  ok: hasNodes(rawTree),
  namHoc: year,
  usedCall,
  tree: rawTree || [],
  quota: (quotaRes && quotaRes.ok && quotaRes.data && quotaRes.data.success !== false) ? quotaRes.data : null,
  error: hasNodes(rawTree)
    ? ''
    : (lastErr || `Chưa có thư mục Hồ sơ giáo dục cho năm học ${year}.`),
};
''',
      args: {
        'force': force,
        'hopTaiLieu': hopTaiLieu,
        'namHoc': effectiveNamHoc,
      },
    );

    if (res['ok'] != true) return res;
    final folders = _parseFolderList(res['tree'], parentPath: '');
    if (folders.isNotEmpty && !hopTaiLieu) {
      await _saveCachedFolderTree(effectiveNamHoc, res['tree']);
    }
    return {
      'ok': true,
      'namHoc': (res['namHoc'] ?? effectiveNamHoc).toString(),
      'usedCall': (res['usedCall'] ?? '').toString(),
      'folders': folders,
      'quota': res['quota'],
    };
  }

  static List<HoSoFolder> _parseFolderList(
    dynamic raw, {
    required String parentPath,
  }) {
    List<dynamic> list = [];
    if (raw is List) {
      list = raw;
    } else if (raw is Map) {
      for (final k in const ['children', 'data', 'items', 'rows', 'list', 'nodes']) {
        if (raw[k] is List) {
          list = raw[k] as List;
          break;
        } else if (raw[k] is Map) {
          final inner = raw[k] as Map;
          for (final ik in const ['children', 'items', 'rows', 'list', 'nodes']) {
            if (inner[ik] is List) {
              list = inner[ik] as List;
              break;
            }
          }
          if (list.isNotEmpty) break;
        }
      }
    }

    // Nếu node duy nhất là wrapper 'root', mở thẳng children bên trong
    if (list.length == 1 && list.first is Map) {
      final only = Map<String, dynamic>.from(list.first as Map);
      final oid = _pickStr(only, ['id', 'thu_muc_id']).toLowerCase();
      if ((oid == 'root' || oid == '0') && only['children'] is List) {
        return _parseFolderList(only['children'], parentPath: parentPath);
      }
    }

    final out = <HoSoFolder>[];
    for (final item in list) {
      if (item is! Map) continue;
      final m = Map<String, dynamic>.from(item);
      final id = _pickStr(m, ['id', 'thu_muc_id', 'folder_id', 'ma_thu_muc', 'node_id']);
      final name = VnEduV2ApiService.cleanApiText(
        _pickStr(m, ['text', 'name', 'ten_thu_muc', 'ten', 'title', 'label']),
        maxLen: 160,
      );
      if (id.isEmpty && name.isEmpty) continue;
      final currentPath = parentPath.isEmpty ? name : '$parentPath › $name';
      final rawChildren = m['children'] ?? m['items'] ?? m['nodes'];
      final children = rawChildren is List
          ? _parseFolderList(rawChildren, parentPath: currentPath)
          : const <HoSoFolder>[];
      final lockedVal = m['is_lock'] ?? m['locked'] ?? m['lock'] ?? m['khoa'];
      final locked = lockedVal == true ||
          lockedVal == 1 ||
          lockedVal?.toString() == '1' ||
          lockedVal?.toString().toLowerCase() == 'true';
      final countVal = m['count_file'] ?? m['so_file'] ?? m['total_file'] ?? m['count'];
      final fileCount = int.tryParse((countVal ?? '0').toString()) ?? 0;

      out.add(HoSoFolder(
        id: id.isNotEmpty ? id : name,
        name: name.isNotEmpty ? name : 'Thư mục #$id',
        parentId: _pickStr(m, ['parent_id', 'parentId', 'cha_id']),
        locked: locked,
        fileCount: fileCount,
        children: children,
        pathLabel: currentPath,
      ));
    }
    return out;
  }

  /// Tải danh sách file trong một thư mục (`app.kyso.serv.file.getList`)
  static Future<Map<String, dynamic>> fetchFolderFiles(
    InAppWebViewController? controller, {
    required String folderId,
    String folderName = '',
    String? namHocOverride,
    bool force = false,
    int page = 1,
    int limit = 500,
  }) async {
    final effectiveNamHoc = resolveAppNamHoc(override: namHocOverride);
    final res = await _runJs(
      controller,
      r'''
const year = String(namHoc || '').trim();
const pageLimit = Number(limit) || 500;
const firstPage = Number(page) || 1;
const maxPages = firstPage === 1 ? 6 : 1;
const allRows = [];
const seenIds = new Set();
let total = 0;
let partialError = false;
let partialErrorMsg = '';
try {
  for (let i = 0; i < maxPages; i++) {
    const curPage = firstPage + i;
    const start = Math.max(0, (curPage - 1) * pageLimit);
    const params = {
      folder_id: String(folderId || ''),
      thu_muc_id: String(folderId || ''),
      id_thu_muc: String(folderId || ''),
      app_nam_hoc: year,
      nam_hoc: year,
      page: curPage,
      start,
      limit: pageLimit,
    };
    const r = await window.__v2Call('app.kyso.serv.file.getList', params, 'GET', 12000, { force: !!force, ttlMs: 30000 });
    if (r.sessionExpired || r.errorCode === 'SESSION_EXPIRED') {
      return { ok: false, sessionExpired: true, errorCode: 'SESSION_EXPIRED', noCache: true, error: r.error || 'Phiên đăng nhập vnEdu đã hết hạn.' };
    }
    if (!r.ok) {
      if (i === 0) return { ok: false, files: [], total: 0, noCache: true, error: r.error || '[app.kyso.serv.file.getList] Không tải được danh sách file.' };
      partialError = true;
      partialErrorMsg = `[app.kyso.serv.file.getList] Lỗi tải trang ${curPage}: ${r.error || 'Mất kết nối mạng'}`;
      break;
    }
    const pageRows = window.__v2ExtractList ? window.__v2ExtractList(r) : [];
    if (!pageRows.length) break;
    for (const row of pageRows) {
      const rid = row && typeof row === 'object' ? String(row.id || row.file_id || row.ma_file || JSON.stringify(row)) : String(row);
      if (!seenIds.has(rid)) {
        seenIds.add(rid);
        allRows.push(row);
      }
    }
    total = Number((r.data && (r.data.total || r.data.totalCount || r.data.count)) || 0) || allRows.length;
    if (pageRows.length < pageLimit || allRows.length >= total) break;
  }
} finally {
  // Đảm bảo vòng lặp phân trang thoát an toàn
}
return {
  ok: true,
  files: allRows,
  total: total || allRows.length,
  partialError,
  noCache: partialError,
  error: partialErrorMsg,
};
''',
      args: {
        'folderId': folderId,
        'namHoc': effectiveNamHoc,
        'force': force,
        'page': page,
        'limit': limit,
      },
    );

    if (res['ok'] != true) return res;
    final rawFiles = (res['files'] is List) ? res['files'] as List : const [];
    final files = rawFiles
        .whereType<Map>()
        .map((m) => _parseFile(
              Map<String, dynamic>.from(m),
              folderId: folderId,
              folderName: folderName,
            ))
        .where((f) => f.id.isNotEmpty)
        .toList();
    return {
      'ok': true,
      'files': files,
      'total': (res['total'] as num?)?.toInt() ?? files.length,
      'partialError': res['partialError'] == true,
      'error': (res['error'] ?? '').toString(),
    };
  }

  /// Tải danh sách file đã xóa trong Thùng rác (`app.kyso.serv.file.getListFileDaXoa`)
  static Future<Map<String, dynamic>> fetchDeletedFiles(
    InAppWebViewController? controller, {
    String? namHocOverride,
    bool force = false,
  }) async {
    final effectiveNamHoc = resolveAppNamHoc(override: namHocOverride);
    final res = await _runJs(
      controller,
      r'''
const year = String(namHoc || '').trim();
const pageLimit = 500;
const allRows = [];
const seenIds = new Set();
let partialError = false;
let partialErrorMsg = '';
try {
  for (let pg = 1; pg <= 6; pg++) {
    const r = await window.__v2Call('app.kyso.serv.file.getListFileDaXoa', {
      app_nam_hoc: year,
      nam_hoc: year,
      page: pg,
      start: (pg - 1) * pageLimit,
      limit: pageLimit,
    }, 'GET', 12000, { force: !!force, ttlMs: 30000 });
    if (r.sessionExpired || r.errorCode === 'SESSION_EXPIRED') {
      return { ok: false, sessionExpired: true, errorCode: 'SESSION_EXPIRED', noCache: true, files: [], error: r.error || 'Phiên đăng nhập vnEdu đã hết hạn.' };
    }
    if (!r.ok) {
      if (pg === 1) return { ok: false, files: [], noCache: true, error: r.error || '[app.kyso.serv.file.getListFileDaXoa] Không tải được thùng rác hồ sơ.' };
      partialError = true;
      partialErrorMsg = `[app.kyso.serv.file.getListFileDaXoa] Lỗi tải trang ${pg}: ${r.error || 'Mất kết nối mạng'}`;
      break;
    }
    const pageRows = window.__v2ExtractList ? window.__v2ExtractList(r) : [];
    if (!pageRows.length) break;
    for (const row of pageRows) {
      const rid = row && typeof row === 'object' ? String(row.id || row.file_id || row.ma_file || JSON.stringify(row)) : String(row);
      if (!seenIds.has(rid)) {
        seenIds.add(rid);
        allRows.push(row);
      }
    }
    const total = Number((r.data && (r.data.total || r.data.totalCount || r.data.count)) || 0);
    if (pageRows.length < pageLimit || (total > 0 && allRows.length >= total)) break;
  }
} finally {
  // Đảm bảo vòng lặp phân trang thùng rác thoát an toàn
}
return {
  ok: true,
  files: allRows,
  partialError,
  noCache: partialError,
  error: partialErrorMsg,
};
''',
      args: {'force': force, 'namHoc': effectiveNamHoc},
    );

    if (res['ok'] != true) return res;
    final rawFiles = (res['files'] is List) ? res['files'] as List : const [];
    final files = rawFiles
        .whereType<Map>()
        .map((m) => _parseFile(
              Map<String, dynamic>.from(m),
              folderId: '',
              folderName: 'Thùng rác',
            ))
        .where((f) => f.id.isNotEmpty)
        .toList();
    return {'ok': true, 'files': files, 'partialError': res['partialError'] == true, 'error': (res['error'] ?? '').toString()};
  }

  /// Khôi phục file từ Thùng rác (`app.kyso.serv.file.rollbackRecycle`)
  static Future<Map<String, dynamic>> restoreDeletedFile(
    InAppWebViewController? controller, {
    required String fileId,
    String? namHocOverride,
  }) {
    final effectiveNamHoc = resolveAppNamHoc(override: namHocOverride);
    return _runJs(
      controller,
      r'''
const r = await window.__v2Call('app.kyso.serv.file.rollbackRecycle', {
  id: String(fileId),
  file_id: String(fileId),
  app_nam_hoc: String(namHoc),
}, 'POST', 10000, { mutation: true });
return {
  ok: r.ok,
  message: (r.data && (r.data.msg || r.data.message)) || (r.ok ? 'Đã khôi phục file.' : r.error || 'Không khôi phục được file.'),
};
''',
      args: {'fileId': fileId, 'namHoc': effectiveNamHoc},
    );
  }

  static HoSoFile _parseFile(
    Map<String, dynamic> m, {
    required String folderId,
    required String folderName,
  }) {
    final id = _pickStr(m, ['id', 'file_id', 'ky_so_id', 'ma_file']);
    final name = VnEduV2ApiService.cleanApiText(
      _pickStr(m, ['ten_file', 'file_name', 'name', 'title', 'ten']),
      maxLen: 200,
    );
    String ext = _pickStr(m, ['itype', 'ext', 'file_type', 'type']).toLowerCase();
    if (ext.isEmpty && name.contains('.')) {
      ext = name.split('.').last.toLowerCase();
    }
    if (ext.isEmpty) ext = 'pdf';

    final rawSize = m['dung_luong'] ?? m['file_size'] ?? m['size'];
    String sizeLabel = '';
    if (rawSize != null) {
      final numSize = double.tryParse(rawSize.toString());
      if (numSize != null && numSize > 0) {
        if (numSize >= 1024 * 1024) {
          sizeLabel = '${(numSize / (1024 * 1024)).toStringAsFixed(2)} MB';
        } else if (numSize >= 1024) {
          sizeLabel = '${(numSize / 1024).toStringAsFixed(1)} KB';
        } else {
          sizeLabel = '${numSize.toInt()} B';
        }
      } else {
        sizeLabel = rawSize.toString().trim();
      }
    }

    final signCount = int.tryParse(
          _pickStr(m, ['so_nguoi_ky', 'sign_count', 'da_ky_count', 'tong_ky']),
        ) ??
        0;
    final stRaw = _pickStr(m, ['trang_thai_ky', 'status_ky', 'trang_thai', 'status']).toLowerCase();
    final waitConfirm = (m['wait_confirm']?.toString() ?? '') == '1' ||
        stRaw.contains('wait') ||
        stRaw.contains('cho_xac_nhan');
    final isSigned = m['is_signed'] == true ||
        m['da_ky'] == true ||
        m['da_ky'] == 1 ||
        m['da_ky']?.toString() == '1' ||
        signCount > 0 ||
        stRaw == '1' ||
        stRaw == '2' ||
        stRaw == 'signed' ||
        stRaw.contains('da_ky') ||
        stRaw.contains('đã ký');

    return HoSoFile(
      id: id,
      name: name.isNotEmpty ? name : 'Tệp #$id.$ext',
      ext: ext,
      sizeLabel: sizeLabel,
      version: _pickStr(m, ['version', 'ver', 'phien_ban']).isNotEmpty
          ? _pickStr(m, ['version', 'ver', 'phien_ban'])
          : '1',
      isSigned: isSigned,
      waitConfirm: waitConfirm,
      signCount: signCount,
      creator: VnEduV2ApiService.cleanApiText(
        _pickStr(m, ['ten_nguoi_tao', 'nguoi_tao', 'created_by', 'full_name', 'ho_ten']),
        maxLen: 80,
      ),
      createdAt: _pickStr(m, ['ngay_tao', 'created_at', 'create_date', 'updated_at']),
      note: VnEduV2ApiService.cleanApiText(
        _pickStr(m, ['ghi_chu', 'note', 'mo_ta']),
        maxLen: 300,
      ),
      folderId: _pickStr(m, ['folder_id', 'thu_muc_id']).isNotEmpty
          ? _pickStr(m, ['folder_id', 'thu_muc_id'])
          : folderId,
      folderName: _pickStr(m, ['ten_thu_muc', 'folder_name']).isNotEmpty
          ? _pickStr(m, ['ten_thu_muc', 'folder_name'])
          : folderName,
      raw: m,
    );
  }

  /// Lấy lịch sử phiên bản & ký số của file (`app.kyso.serv.file.getHistory`)
  static Future<Map<String, dynamic>> fetchFileHistory(
    InAppWebViewController? controller, {
    required String fileId,
    String? namHocOverride,
  }) {
    final effectiveNamHoc = resolveAppNamHoc(override: namHocOverride);
    return _runJs(
      controller,
      r'''
const [histRes, checkRes] = await Promise.all([
  window.__v2Call('app.kyso.serv.file.getHistory', { file_id: String(fileId), id: String(fileId), app_nam_hoc: String(namHoc) }, 'GET', 10000, { force: true }),
  window.__v2Call('app.kyso.serv.file.checkFileKySo', { file_id: String(fileId), id: String(fileId), app_nam_hoc: String(namHoc) }, 'GET', 10000, { force: true }),
]);
const history = window.__v2ExtractList ? window.__v2ExtractList(histRes) : [];
return {
  ok: histRes.ok || checkRes.ok,
  history,
  check: checkRes.data || null,
  error: (!histRes.ok && !checkRes.ok) ? (histRes.error || checkRes.error || '') : '',
};
''',
      args: {'fileId': fileId, 'namHoc': effectiveNamHoc},
    );
  }

  /// Lưu ghi chú cho file (`app.kyso.serv.file.saveNote`)
  static Future<Map<String, dynamic>> saveFileNote(
    InAppWebViewController? controller, {
    required String fileId,
    required String note,
    String? namHocOverride,
  }) {
    final effectiveNamHoc = resolveAppNamHoc(override: namHocOverride);
    return _runJs(
      controller,
      r'''
const r = await window.__v2Call('app.kyso.serv.file.saveNote', {
  id: String(fileId),
  file_id: String(fileId),
  note: String(note || ''),
  ghi_chu: String(note || ''),
  app_nam_hoc: String(namHoc),
}, 'POST', 10000, { mutation: true });
return {
  ok: r.ok,
  message: (r.data && (r.data.msg || r.data.message)) || (r.ok ? 'Đã lưu ghi chú.' : r.error || 'Không lưu được ghi chú.'),
};
''',
      args: {'fileId': fileId, 'note': note, 'namHoc': effectiveNamHoc},
    );
  }

  /// Tải trực tiếp file từ vnEdu về bộ nhớ máy (KHÔNG nhảy qua trình duyệt/web)
  static Future<Map<String, dynamic>> downloadFileLocal(
    InAppWebViewController? controller, {
    required String fileId,
    required String fileName,
    String? namHocOverride,
  }) async {
    final effectiveNamHoc = resolveAppNamHoc(override: namHocOverride);
    final res = await _runJs(
      controller,
      r'''
const ctx = window.__v2Context ? window.__v2Context() : {};
const qs = new URLSearchParams({
  call: 'app.kyso.serv.file.downloadFile',
  id: String(fileId),
  file_id: String(fileId),
  app_nam_hoc: String(namHoc || ctx.namHoc || ''),
  my_token: ctx.myToken || '',
  my_user_id: ctx.userId || '',
});
const url = `${ctx.origin || window.location.origin}/v5/?${qs.toString()}`;

const arrayBufferToBase64 = (buf) => {
  const bytes = new Uint8Array(buf);
  const chunk = 0x8000;
  let binary = '';
  for (let i = 0; i < bytes.length; i += chunk) {
    binary += String.fromCharCode.apply(null, bytes.subarray(i, i + chunk));
  }
  return btoa(binary);
};

let resp = await fetch(url, { method: 'GET', credentials: 'include' });
if (!resp.ok) {
  return { ok: false, error: `Máy chủ trả về HTTP ${resp.status} khi tải file.` };
}
const ct = (resp.headers.get('content-type') || '').toLowerCase();
if (ct.includes('application/json') || ct.includes('text/plain') || ct.includes('text/html')) {
  const txt = await resp.text();
  try {
    const j = JSON.parse(txt);
    const directUrl = j.url || j.link || j.file_url || (j.data && (j.data.url || j.data.link || j.data.file_url));
    if (directUrl && typeof directUrl === 'string') {
      const fullUrl = directUrl.startsWith('http') ? directUrl : `${ctx.origin || window.location.origin}${directUrl.startsWith('/') ? '' : '/'}${directUrl}`;
      const r2 = await fetch(fullUrl, { method: 'GET', credentials: 'include' });
      if (!r2.ok) return { ok: false, error: `Không tải được tệp đích (HTTP ${r2.status}).` };
      const buf2 = await r2.arrayBuffer();
      if (buf2.byteLength > 18 * 1024 * 1024) {
        return { ok: false, error: 'Tệp vượt quá 18 MB, không thể tải trực tiếp qua cầu nối.' };
      }
      return { ok: true, base64: arrayBufferToBase64(buf2), bytes: buf2.byteLength, contentType: r2.headers.get('content-type') || '' };
    }
    return { ok: false, error: j.msg || j.message || j.error || 'vnEdu không trả về dữ liệu tệp.' };
  } catch (_) {
    return { ok: false, error: 'vnEdu trả về phản hồi không phải tệp nhị phân.' };
  }
}

const buf = await resp.arrayBuffer();
if (!buf || buf.byteLength === 0) {
  return { ok: false, error: 'Tệp tải về rỗng (0 byte).' };
}
if (buf.byteLength > 18 * 1024 * 1024) {
  return { ok: false, error: 'Tệp vượt quá 18 MB, không thể tải trực tiếp qua cầu nối.' };
}
return { ok: true, base64: arrayBufferToBase64(buf), bytes: buf.byteLength, contentType: ct };
''',
      args: {'fileId': fileId, 'namHoc': effectiveNamHoc},
    );

    if (res['ok'] != true) return res;
    try {
      final b64 = (res['base64'] ?? '').toString();
      if (b64.isEmpty) {
        return {'ok': false, 'error': 'Dữ liệu file tải về bị rỗng.'};
      }
      final bytes = base64Decode(b64);
      final dir = await getTemporaryDirectory();
      final cacheDir = Directory('${dir.path}/dnt_hoso_cache');
      if (!await cacheDir.exists()) {
        await cacheDir.create(recursive: true);
      }
      final safeName = fileName
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final finalName = safeName.isNotEmpty ? safeName : 'hoso_$fileId.pdf';
      final file = File('${cacheDir.path}/$finalName');
      await SafeLocalStorage.writeAtomicBytes(file, bytes);
      unawaited(
        SafeLocalStorage.pruneCacheDirectory(
          cacheDir,
          maxFiles: 40,
          maxAge: const Duration(days: 7),
        ).catchError((_) => 0),
      );
      return {
        'ok': true,
        'path': file.path,
        'fileName': finalName,
        'bytes': bytes.length,
      };
    } catch (e) {
      return {'ok': false, 'error': 'Lỗi lưu file về máy: $e'};
    }
  }

  // ---------------- Digital Signature Engine (`app.kyso.serv.*`) ----------------

  /// Tự động lấy thông tin chứng thư số (SmartCA / MySign / BCY / VNPT Plugin)
  /// Kết hợp cầu nối SmartCA + gọi trực tiếp `app.kyso.serv.base.checkCredentials` với đúng năm học chuẩn.
  static Future<Map<String, dynamic>> fetchKySoCredentials(
    InAppWebViewController? controller, {
    Future<Map<String, dynamic>> Function(String, Map<String, dynamic>)?
        onBridgeCall,
    String? namHocOverride,
  }) async {
    final effectiveNamHoc = resolveAppNamHoc(override: namHocOverride);
    String account = '';
    String serial = '';
    String ownerName = '';

    // 1. Gọi cầu nối SmartCA chung toàn app (đã đồng bộ với Sổ điểm & Học bạ)
    if (onBridgeCall != null) {
      try {
        final info = await onBridgeCall('MOBILE_SDTH_GET_SMARTCA_INFO', {});
        if (info['ok'] == true) {
          account = (info['smartcaaccount'] ?? '').toString().trim();
          serial = (info['smartcaseri'] ?? '').toString().trim();
          ownerName = (info['ownerName'] ?? '').toString().trim();
        }
      } catch (_) {}
    }

    // 2. Nếu vẫn thiếu, gọi trực tiếp app.kyso.serv.base.checkCredentials với đúng app_nam_hoc chuẩn
    if (account.isEmpty || serial.isEmpty) {
      final direct = await _runJs(
        controller,
        r'''
const year = String(namHoc || '').trim();
const isValidSeri = (val) => {
  const s = String(val || '').trim();
  return s.length >= 16 && !s.includes('@') && /^[0-9a-fA-F-]+$/.test(s);
};
const pickDeep = (obj, found = { acc: '', seri: '', owner: '' }) => {
  if (!obj || typeof obj !== 'object') return found;
  if (Array.isArray(obj)) {
    const sorted = [...obj].sort((a, b) => {
      const ma = a && (a.mac_dinh === 1 || a.mac_dinh === '1' || a.mac_dinh === true) ? 0 : 1;
      const mb = b && (b.mac_dinh === 1 || b.mac_dinh === '1' || b.mac_dinh === true) ? 0 : 1;
      return ma - mb;
    });
    for (const it of sorted) pickDeep(it, found);
    return found;
  }
  if (!found.acc && obj.tai_khoan_ks && String(obj.tai_khoan_ks).trim() !== 'null') {
    found.acc = String(obj.tai_khoan_ks).trim();
  }
  if (!found.seri && obj.seri && isValidSeri(obj.seri)) {
    found.seri = String(obj.seri).trim();
  }
  if (!found.owner && obj.ten_tai_khoan_ks && String(obj.ten_tai_khoan_ks).trim() !== 'null') {
    found.owner = String(obj.ten_tai_khoan_ks).trim();
  }
  for (const [k, v] of Object.entries(obj)) {
    if (v && typeof v === 'object') {
      pickDeep(v, found);
    } else if (v !== null && v !== undefined) {
      const s = String(v).trim();
      if (!s || s === 'null' || s === 'undefined') continue;
      const kl = k.toLowerCase();
      if (!found.acc && (/^0\d{11}$/.test(s) || /^(?:tai_khoan_ks|userid|smartcaaccount|smartca_account|cccd|mst|so_cccd)$/.test(kl))) {
        found.acc = s;
      }
      if (!found.seri && isValidSeri(s) && /^(?:seri|serial|serial_number|serialnumber|cert_serial|serial_cts|smartcaseri)$/.test(kl)) {
        found.seri = s;
      }
    }
  }
  return found;
};

const variants = [
  { type: '0', not_all: '1', app_nam_hoc: year },
  { type: 'smartca', app_nam_hoc: year },
  { type: '1', app_nam_hoc: year },
  { type: '2', app_nam_hoc: year },
  { app_nam_hoc: year },
];
const found = { acc: '', seri: '', owner: '' };
for (const params of variants) {
  if (found.acc && found.seri) break;
  const r = await window.__v2Call('app.kyso.serv.base.checkCredentials', params, 'POST', 9000, { force: true });
  if (r.ok && r.data) {
    pickDeep(r.data, found);
  }
}
return { ok: !!(found.acc || found.seri), account: found.acc, serial: found.seri, ownerName: found.owner };
''',
        args: {'namHoc': effectiveNamHoc},
      );
      if (direct['ok'] == true) {
        if (account.isEmpty) account = (direct['account'] ?? '').toString().trim();
        if (serial.isEmpty) serial = (direct['serial'] ?? '').toString().trim();
        if (ownerName.isEmpty) ownerName = (direct['ownerName'] ?? '').toString().trim();
      }
    }

    return {
      'ok': account.isNotEmpty || serial.isNotEmpty,
      'account': account,
      'serial': serial,
      'ownerName': ownerName,
    };
  }

  /// Bước 1 + 2 + 3: Băm tệp (`hashFile`) và gửi yêu cầu ký số theo đúng cơ chế đã chọn
  static Future<Map<String, dynamic>> signSingleFile(
    InAppWebViewController? controller, {
    required HoSoFile file,
    required KySoConfig config,
    String? namHocOverride,
  }) async {
    final effectiveNamHoc = resolveAppNamHoc(override: namHocOverride);
    return _runJs(
      controller,
      r'''
const yearStr = String(namHoc || '').trim();
const yearNum = Number(yearStr) || 2026;
const acc = String(account || '').trim();
const ser = String(serial || '').trim();
const prov = String(provider || 'smartca').toLowerCase();
const pos = String(position || 'auto');
const reasonText = String(reason || 'Ký duyệt hồ sơ giáo dục');
const roleNum = Number(role) || 1;

const posCoords = {
  auto: { page: 0, x: 0, y: 0 },
  bottom_right: { page: -1, x: 380, y: 60 },
  bottom_left: { page: -1, x: 50, y: 60 },
  top_right: { page: 1, x: 380, y: 740 },
}[pos] || { page: 0, x: 0, y: 0 };

const dataKyItem = {
  id: String(fileId),
  file_id: String(fileId),
  version: String(version || '1'),
  itype: String(ext || 'pdf'),
  nam_hoc: yearNum,
  reason: reasonText,
  page: posCoords.page,
  x: posCoords.x,
  y: posCoords.y,
};

let hashEndpoints = ['app.kyso.serv.smartca.hashFile', 'app.kyso.hocba.serv.smartca.hashFile'];
let signEndpoints = ['app.kyso.serv.smartca.sign', 'app.kyso.hocba.serv.smartca.sign'];

if (prov === 'mysign') {
  hashEndpoints = ['app.kyso.serv.mysign_base.hashFile', 'app.kyso.serv.smartca.hashFile'];
  signEndpoints = ['app.kyso.serv.mysign_base.sign', 'app.kyso.serv.mysign_base.signFile'];
} else if (prov === 'bcy') {
  hashEndpoints = ['app.kyso.serv.bcy_base.hashFile', 'app.kyso.serv.smartca.hashFile'];
  signEndpoints = ['app.kyso.serv.bcy_base.sign', 'app.kyso.serv.bcy_base.signFile'];
} else if (prov === 'vnptplugin') {
  hashEndpoints = ['app.kyso.serv.vnptplugin.hashFile', 'app.kyso.serv.kysoit3.hashFile'];
  signEndpoints = ['app.kyso.serv.vnptplugin.sign', 'app.kyso.serv.kysoit3.sign'];
}

let hashRes = null;
let hashUsed = '';
for (const ep of hashEndpoints) {
  const r = await window.__v2Call(ep, {
    app_nam_hoc: yearStr,
    'data[dataKy]': JSON.stringify([dataKyItem]),
    'data[role]': String(roleNum),
    file_id: String(fileId),
    id: String(fileId),
    version: String(version || '1'),
    reason: reasonText,
    smartcaaccount: acc,
    smartcaseri: ser,
    account: acc,
    serial: ser,
  }, 'POST', 25000, { mutation: true });
  hashRes = r;
  hashUsed = ep;
  if (r.ok && r.data && r.data.success !== false) break;
}

if (!hashRes || !hashRes.ok || (hashRes.data && hashRes.data.success === false)) {
  const errMsg = (hashRes && hashRes.data && (hashRes.data.msg || hashRes.data.message || hashRes.data.error)) ||
    (hashRes && hashRes.error) ||
    `Không tạo được mã băm (hashFile) qua ${prov.toUpperCase()}.`;
  return { ok: false, stage: 'hash', endpoint: hashUsed, error: String(errMsg) };
}

let hashItems = [];
const hd = hashRes.data;
if (Array.isArray(hd)) {
  hashItems = hd;
} else if (hd && Array.isArray(hd.data)) {
  hashItems = hd.data;
} else if (hd && hd.data && typeof hd.data === 'object') {
  hashItems = [hd.data];
} else if (hd && typeof hd === 'object') {
  hashItems = [hd];
}

let signRes = null;
let signUsed = '';
for (const ep of signEndpoints) {
  const r = await window.__v2Call(ep, {
    app_nam_hoc: yearStr,
    data: JSON.stringify(hashItems),
    file_id: String(fileId),
    id: String(fileId),
    role: String(roleNum),
    reason: reasonText,
    smartcaaccount: acc,
    smartcaseri: ser,
    account: acc,
    serial: ser,
  }, 'POST', 25000, { mutation: true });
  signRes = r;
  signUsed = ep;
  if (r.ok && r.data && r.data.success !== false) break;
}

const sd = signRes && signRes.data;
const rawMsg = (sd && (sd.msg || sd.message || sd.error || (sd.data && (sd.data.msg || sd.data.message)))) ||
  (signRes && signRes.error) || '';
const ok = Boolean(signRes && signRes.ok && (!sd || sd.success !== false));

return {
  ok,
  stage: 'sign',
  hashEndpoint: hashUsed,
  signEndpoint: signUsed,
  waitingConfirm: ok && (prov === 'smartca' || prov === 'mysign'),
  message: String(rawMsg || (ok ? 'Đã gửi yêu cầu ký số. Vui lòng mở ứng dụng ký số để xác nhận!' : 'Gửi yêu cầu ký số thất bại.')),
  data: sd || null,
};
''',
      args: {
        'namHoc': effectiveNamHoc,
        'fileId': file.id,
        'version': file.version,
        'ext': file.ext,
        'provider': config.provider.id,
        'account': config.account,
        'serial': config.serial,
        'reason': config.reason,
        'position': config.position.id,
        'role': config.role,
      },
    );
  }

  /// Kiểm tra trạng thái đã ký số của tệp (`app.kyso.serv.file.checkFileKySo` + `checkFileKySo2`)
  static Future<Map<String, dynamic>> checkFileSignStatus(
    InAppWebViewController? controller, {
    required String fileId,
    String? namHocOverride,
  }) {
    final effectiveNamHoc = resolveAppNamHoc(override: namHocOverride);
    return _runJs(
      controller,
      r'''
const [c1, c2] = await Promise.all([
  window.__v2Call('app.kyso.serv.file.checkFileKySo', { id: String(fileId), file_id: String(fileId), app_nam_hoc: String(namHoc) }, 'POST', 10000, { force: true }),
  window.__v2Call('app.kyso.serv.file.checkFileKySo2', { id: String(fileId), file_id: String(fileId), app_nam_hoc: String(namHoc) }, 'GET', 10000, { force: true }),
]);
const d = (c1.ok && c1.data) ? c1.data : (c2.data || null);
const signed = Boolean(
  d && (
    d.signed === true ||
    d.is_signed === true ||
    d.status === 1 || d.status === '1' || d.status === 'signed' ||
    d.code === 1 || d.code === '1' ||
    (d.data && (d.data.status === 1 || d.data.status === '1' || d.data.status === 2 || d.data.status === '2' || d.data.is_signed === true))
  )
);
return {
  ok: c1.ok || c2.ok,
  signed,
  message: (d && (d.msg || d.message)) || '',
  data: d,
};
''',
      args: {'fileId': fileId, 'namHoc': effectiveNamHoc},
    );
  }

  static String _pickStr(Map<String, dynamic> m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v != null &&
          v.toString().trim().isNotEmpty &&
          v.toString().trim().toLowerCase() != 'null') {
        return v.toString().trim();
      }
    }
    return '';
  }
}
