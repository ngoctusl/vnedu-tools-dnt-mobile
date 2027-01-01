import 'dart:convert';
import 'dart:io';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'vnedu_v2_api_service.dart';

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
/// Kết nối trực tiếp cụm API `app.kyso.serv.*` trong phiên đăng nhập vnEdu v5.
class HoSoGiaoDucService {
  HoSoGiaoDucService._();

  static const String _prefFavFolders = 'dnt_hoso_fav_folders_v1';
  static const String _prefFavFiles = 'dnt_hoso_fav_files_v1';
  static const String _prefKySoConfig = 'dnt_hoso_kyso_config_v1';

  // ---------------- Favorites & Config Persistence ----------------

  static Future<List<HoSoFavoriteFolder>> loadFavoriteFolders() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_prefFavFolders);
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

  static Future<List<HoSoFavoriteFile>> loadFavoriteFiles() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_prefFavFiles);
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
    HoSoFolder folder,
  ) async {
    final current = await loadFavoriteFolders();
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
      _prefFavFolders,
      jsonEncode(current.map((e) => e.toJson()).toList()),
    );
    return current;
  }

  static Future<List<HoSoFavoriteFile>> toggleFavoriteFile(
    HoSoFile file,
  ) async {
    final current = await loadFavoriteFiles();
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
      _prefFavFiles,
      jsonEncode(current.map((e) => e.toJson()).toList()),
    );
    return current;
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

  static Future<Map<String, dynamic>> _runJs(
    InAppWebViewController? controller,
    String bodyJs, {
    Map<String, dynamic> args = const {},
  }) async {
    if (controller == null) {
      return {
        'ok': false,
        'error': 'Chưa kết nối phiên vnEdu. Hãy mở tab vnEdu để tự động đăng nhập.',
      };
    }
    try {
      // Đảm bảo lõi __v2Call đã được nạp trong trang vnEdu
      await VnEduV2ApiService.checkKySoCredentials(controller);
    } catch (_) {}
    try {
      final res = await controller.callAsyncJavaScript(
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
      );
      if (res == null) {
        return {'ok': false, 'error': 'Không nhận được phản hồi từ phiên vnEdu.'};
      }
      if (res.error != null && res.error!.trim().isNotEmpty) {
        return {'ok': false, 'error': res.error!.trim()};
      }
      final val = res.value;
      if (val is Map) {
        return Map<String, dynamic>.from(val);
      }
      return {'ok': false, 'error': 'Phản hồi dữ liệu không hợp lệ.'};
    } catch (e) {
      return {'ok': false, 'error': 'Lỗi kết nối vnEdu: $e'};
    }
  }

  // ---------------- Tree & File APIs (`app.kyso.serv.*`) ----------------

  /// Tải cây thư mục Hồ sơ giáo dục (`app.kyso.serv.thumuc.getList2` + fallback) & dung lượng lưu trữ
  static Future<Map<String, dynamic>> fetchFolderTree(
    InAppWebViewController? controller, {
    bool force = false,
    bool hopTaiLieu = false,
  }) async {
    final res = await _runJs(
      controller,
      r'''
const ctx = window.__v2Context ? window.__v2Context() : { namHoc: String(new Date().getFullYear()) };
const primaryCall = hopTaiLieu
  ? 'app.kyso.serv.thumuc.getListHopTaiLieu'
  : 'app.kyso.serv.thumuc.getList2';

const [treeRes, quotaRes] = await Promise.all([
  window.__v2Call(primaryCall, { node: 'root', id: 'root', app_nam_hoc: ctx.namHoc }, 'GET', 12000, { force: !!force, ttlMs: 45000 }),
  window.__v2Call('app.kyso.serv.file.checkDungLuongHss', { app_nam_hoc: ctx.namHoc }, 'GET', 8000, { force: !!force, ttlMs: 60000 }),
]);

let rawTree = treeRes.data;
let usedCall = primaryCall;

const hasNodes = (d) => {
  if (!d) return false;
  if (Array.isArray(d)) return d.length > 0;
  if (typeof d === 'object') {
    const arr = d.children || d.data || d.items || d.rows || d.list;
    return Array.isArray(arr) && arr.length > 0;
  }
  return false;
};

if (!hasNodes(rawTree) && !hopTaiLieu) {
  const fb1 = await window.__v2Call('app.kyso.serv.thumuc.getList3', { node: 'root', app_nam_hoc: ctx.namHoc }, 'GET', 10000, { force: !!force, ttlMs: 45000 });
  if (hasNodes(fb1.data)) {
    rawTree = fb1.data;
    usedCall = 'app.kyso.serv.thumuc.getList3';
  } else {
    const fb2 = await window.__v2Call('app.kyso.serv.thumuc.getListRootMenu', { app_nam_hoc: ctx.namHoc }, 'GET', 10000, { force: !!force, ttlMs: 45000 });
    if (hasNodes(fb2.data)) {
      rawTree = fb2.data;
      usedCall = 'app.kyso.serv.thumuc.getListRootMenu';
    }
  }
}

if (treeRes.sessionExpired) {
  return { ok: false, sessionExpired: true, error: treeRes.error || 'Phiên đăng nhập vnEdu đã hết hạn.' };
}

return {
  ok: hasNodes(rawTree) || treeRes.ok,
  namHoc: ctx.namHoc || '',
  usedCall,
  tree: rawTree || [],
  quota: quotaRes.data || null,
  error: !treeRes.ok && !hasNodes(rawTree) ? (treeRes.error || 'Không tải được cây thư mục Hồ sơ giáo dục.') : '',
};
''',
      args: {'force': force, 'hopTaiLieu': hopTaiLieu},
    );

    if (res['ok'] != true) return res;
    final folders = _parseFolderList(res['tree'], parentPath: '');
    return {
      'ok': true,
      'namHoc': (res['namHoc'] ?? '').toString(),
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
        }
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
    bool force = false,
    int page = 1,
    int limit = 100,
  }) async {
    final res = await _runJs(
      controller,
      r'''
const ctx = window.__v2Context ? window.__v2Context() : { namHoc: String(new Date().getFullYear()) };
const start = Math.max(0, (Number(page) - 1) * Number(limit));
const params = {
  folder_id: String(folderId || ''),
  thu_muc_id: String(folderId || ''),
  id_thu_muc: String(folderId || ''),
  app_nam_hoc: ctx.namHoc,
  page: Number(page) || 1,
  start,
  limit: Number(limit) || 100,
};
const r = await window.__v2Call('app.kyso.serv.file.getList', params, 'GET', 12000, { force: !!force, ttlMs: 30000 });
if (r.sessionExpired) {
  return { ok: false, sessionExpired: true, error: r.error || 'Phiên đăng nhập vnEdu đã hết hạn.' };
}
const rows = window.__v2ExtractList ? window.__v2ExtractList(r) : [];
const total = (r.data && (r.data.total || r.data.totalCount || r.data.count)) || rows.length;
return {
  ok: r.ok,
  files: rows,
  total: Number(total) || rows.length,
  error: r.ok ? '' : (r.error || 'Không tải được danh sách file.'),
};
''',
      args: {
        'folderId': folderId,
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
    };
  }

  /// Tải danh sách file đã xóa trong Thùng rác (`app.kyso.serv.file.getListFileDaXoa`)
  static Future<Map<String, dynamic>> fetchDeletedFiles(
    InAppWebViewController? controller, {
    bool force = false,
  }) async {
    final res = await _runJs(
      controller,
      r'''
const ctx = window.__v2Context ? window.__v2Context() : { namHoc: String(new Date().getFullYear()) };
const r = await window.__v2Call('app.kyso.serv.file.getListFileDaXoa', {
  app_nam_hoc: ctx.namHoc,
  page: 1,
  start: 0,
  limit: 100,
}, 'GET', 12000, { force: !!force, ttlMs: 30000 });
const rows = window.__v2ExtractList ? window.__v2ExtractList(r) : [];
return {
  ok: r.ok,
  files: rows,
  error: r.ok ? '' : (r.error || 'Không tải được thùng rác hồ sơ.'),
};
''',
      args: {'force': force},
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
    return {'ok': true, 'files': files};
  }

  /// Khôi phục file từ Thùng rác (`app.kyso.serv.file.rollbackRecycle`)
  static Future<Map<String, dynamic>> restoreDeletedFile(
    InAppWebViewController? controller, {
    required String fileId,
  }) {
    return _runJs(
      controller,
      r'''
const r = await window.__v2Call('app.kyso.serv.file.rollbackRecycle', {
  id: String(fileId),
  file_id: String(fileId),
}, 'POST', 10000, { mutation: true });
return {
  ok: r.ok,
  message: (r.data && (r.data.msg || r.data.message)) || (r.ok ? 'Đã khôi phục file.' : r.error || 'Không khôi phục được file.'),
};
''',
      args: {'fileId': fileId},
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
  }) {
    return _runJs(
      controller,
      r'''
const [histRes, checkRes] = await Promise.all([
  window.__v2Call('app.kyso.serv.file.getHistory', { file_id: String(fileId), id: String(fileId) }, 'GET', 10000, { force: true }),
  window.__v2Call('app.kyso.serv.file.checkFileKySo', { file_id: String(fileId), id: String(fileId) }, 'GET', 10000, { force: true }),
]);
const history = window.__v2ExtractList ? window.__v2ExtractList(histRes) : [];
return {
  ok: histRes.ok || checkRes.ok,
  history,
  check: checkRes.data || null,
  error: (!histRes.ok && !checkRes.ok) ? (histRes.error || checkRes.error || '') : '',
};
''',
      args: {'fileId': fileId},
    );
  }

  /// Lưu ghi chú cho file (`app.kyso.serv.file.saveNote`)
  static Future<Map<String, dynamic>> saveFileNote(
    InAppWebViewController? controller, {
    required String fileId,
    required String note,
  }) {
    return _runJs(
      controller,
      r'''
const r = await window.__v2Call('app.kyso.serv.file.saveNote', {
  id: String(fileId),
  file_id: String(fileId),
  note: String(note || ''),
  ghi_chu: String(note || ''),
}, 'POST', 10000, { mutation: true });
return {
  ok: r.ok,
  message: (r.data && (r.data.msg || r.data.message)) || (r.ok ? 'Đã lưu ghi chú.' : r.error || 'Không lưu được ghi chú.'),
};
''',
      args: {'fileId': fileId, 'note': note},
    );
  }

  /// Tải trực tiếp file từ vnEdu về bộ nhớ máy (KHÔNG nhảy qua trình duyệt/web)
  static Future<Map<String, dynamic>> downloadFileLocal(
    InAppWebViewController? controller, {
    required String fileId,
    required String fileName,
  }) async {
    final res = await _runJs(
      controller,
      r'''
const ctx = window.__v2Context ? window.__v2Context() : {};
const qs = new URLSearchParams({
  call: 'app.kyso.serv.file.downloadFile',
  id: String(fileId),
  file_id: String(fileId),
  app_nam_hoc: ctx.namHoc || '',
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
      args: {'fileId': fileId},
    );

    if (res['ok'] != true) return res;
    try {
      final b64 = (res['base64'] ?? '').toString();
      if (b64.isEmpty) {
        return {'ok': false, 'error': 'Dữ liệu file tải về bị rỗng.'};
      }
      final bytes = base64Decode(b64);
      final dir = await getTemporaryDirectory();
      final safeName = fileName
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final finalName = safeName.isNotEmpty ? safeName : 'hoso_$fileId.pdf';
      final file = File('${dir.path}/$finalName');
      await file.writeAsBytes(bytes, flush: true);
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
  static Future<Map<String, dynamic>> fetchKySoCredentials(
    InAppWebViewController? controller, {
    Future<Map<String, dynamic>> Function(String, Map<String, dynamic>)?
        onBridgeCall,
  }) async {
    String account = '';
    String serial = '';
    String ownerName = '';

    // 1. Ưu tiên đọc từ cầu nối SmartCA có sẵn (lấy chứng thư mặc định của tài khoản)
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

    // 2. Kiểm tra thêm credentials & license trực tiếp trên app.kyso.serv.*
    final credRes = await VnEduV2ApiService.checkKySoCredentials(
      controller,
      force: true,
    );

    return {
      'ok': account.isNotEmpty || serial.isNotEmpty || credRes['ok'] == true,
      'account': account,
      'serial': serial,
      'ownerName': ownerName,
      'credentials': credRes['credentials'],
      'license': credRes['license'],
    };
  }

  /// Bước 1 + 2 + 3: Băm tệp (`hashFile`) và gửi yêu cầu ký số theo đúng cơ chế đã chọn
  static Future<Map<String, dynamic>> signSingleFile(
    InAppWebViewController? controller, {
    required HoSoFile file,
    required KySoConfig config,
  }) async {
    return _runJs(
      controller,
      r'''
const ctx = window.__v2Context ? window.__v2Context() : { namHoc: String(new Date().getFullYear()) };
const yearNum = Number(ctx.namHoc) || new Date().getFullYear();
const acc = String(account || '').trim();
const ser = String(serial || '').trim();
const prov = String(provider || 'smartca').toLowerCase();
const pos = String(position || 'auto');
const reasonText = String(reason || 'Ký duyệt hồ sơ giáo dục');
const roleNum = Number(role) || 1;

// Tọa độ gợi ý nếu server hỗ trợ đặt vị trí chữ ký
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

// Chọn bộ endpoint theo nhà cung cấp ký số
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

// 1) Gọi hashFile
let hashRes = null;
let hashUsed = '';
for (const ep of hashEndpoints) {
  const r = await window.__v2Call(ep, {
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

// Chuẩn hóa payload hash để đẩy vào bước sign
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

// 2) Gọi sign (đẩy yêu cầu xác nhận về app SmartCA / MySign / BCY)
let signRes = null;
let signUsed = '';
for (const ep of signEndpoints) {
  const r = await window.__v2Call(ep, {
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
  }) {
    return _runJs(
      controller,
      r'''
const [c1, c2] = await Promise.all([
  window.__v2Call('app.kyso.serv.file.checkFileKySo', { id: String(fileId), file_id: String(fileId) }, 'POST', 10000, { force: true }),
  window.__v2Call('app.kyso.serv.file.checkFileKySo2', { id: String(fileId), file_id: String(fileId) }, 'GET', 10000, { force: true }),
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
      args: {'fileId': fileId},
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
