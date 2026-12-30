import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Một văn bản pháp quy / công văn chuẩn hiện hành dùng làm dẫn chứng & thể thức
class LegalDocumentItem {
  final String id;
  final String code;
  final String title;
  final String issuedDate;
  final String effectiveDate;
  final String replaces;
  final String category;
  final String summary;
  final String citation;
  final String url;
  final bool isCustom;

  const LegalDocumentItem({
    required this.id,
    required this.code,
    required this.title,
    required this.issuedDate,
    required this.effectiveDate,
    this.replaces = '',
    required this.category,
    required this.summary,
    required this.citation,
    this.url = '',
    this.isCustom = false,
  });

  LegalDocumentItem copyWith({
    String? code,
    String? title,
    String? issuedDate,
    String? effectiveDate,
    String? replaces,
    String? category,
    String? summary,
    String? citation,
    String? url,
    bool? isCustom,
  }) {
    return LegalDocumentItem(
      id: id,
      code: code ?? this.code,
      title: title ?? this.title,
      issuedDate: issuedDate ?? this.issuedDate,
      effectiveDate: effectiveDate ?? this.effectiveDate,
      replaces: replaces ?? this.replaces,
      category: category ?? this.category,
      summary: summary ?? this.summary,
      citation: citation ?? this.citation,
      url: url ?? this.url,
      isCustom: isCustom ?? this.isCustom,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'title': title,
        'issuedDate': issuedDate,
        'effectiveDate': effectiveDate,
        'replaces': replaces,
        'category': category,
        'summary': summary,
        'citation': citation,
        'url': url,
        'isCustom': isCustom,
      };

  factory LegalDocumentItem.fromJson(Map<String, dynamic> j) {
    return LegalDocumentItem(
      id: (j['id'] ?? '').toString().trim(),
      code: (j['code'] ?? '').toString().trim(),
      title: (j['title'] ?? '').toString().trim(),
      issuedDate: (j['issuedDate'] ?? '').toString().trim(),
      effectiveDate: (j['effectiveDate'] ?? '').toString().trim(),
      replaces: (j['replaces'] ?? '').toString().trim(),
      category: (j['category'] ?? 'Khác').toString().trim(),
      summary: (j['summary'] ?? '').toString().trim(),
      citation: (j['citation'] ?? '').toString().trim(),
      url: (j['url'] ?? '').toString().trim(),
      isCustom: j['isCustom'] == true,
    );
  }
}

/// Thông báo văn bản luật giáo dục mới phát hiện trực tuyến
class LegalNoticeHit {
  final String code;
  final String title;
  final String url;
  final String source;

  const LegalNoticeHit({
    required this.code,
    required this.title,
    required this.url,
    required this.source,
  });
}

/// Kết quả mỗi lần bấm "Cập nhật luật mới"
class LegalSyncResult {
  final bool ok;
  final String message;
  final String registryVersion;
  final int totalDocuments;
  final int updatedFromRemote;
  final List<LegalNoticeHit> freshOnlineNotices;
  final DateTime checkedAt;

  const LegalSyncResult({
    required this.ok,
    required this.message,
    required this.registryVersion,
    required this.totalDocuments,
    required this.updatedFromRemote,
    required this.freshOnlineNotices,
    required this.checkedAt,
  });
}

/// Kho văn bản quy phạm pháp luật ngành Giáo dục & Hành chính (tự cập nhật online)
class LegalStandardsService {
  LegalStandardsService._();
  static final LegalStandardsService instance = LegalStandardsService._();

  static const String _prefKeyData = 'dnt_legal_standards_registry_v1';
  static const String _prefKeyLastSync = 'dnt_legal_standards_last_sync_ms';
  static const String _prefKeyVersion = 'dnt_legal_standards_version';
  static const String _remoteRegistryUrl =
      'https://raw.githubusercontent.com/ngoctusl/vnedu-tools-dnt-mobile/main/legal_standards.json';
  static const String _govEduNewsUrl =
      'https://xaydungchinhsach.chinhphu.vn/giao-duc.htm';

  static const String builtInVersion = '2026.12.30';

  bool _loaded = false;
  String _registryVersion = builtInVersion;
  int _lastSyncMs = 0;
  List<LegalDocumentItem> _documents = List<LegalDocumentItem>.from(_builtInDocuments);
  Map<String, String> _legacyReplacements =
      Map<String, String>.from(_builtInLegacyReplacements);
  List<LegalNoticeHit> _lastOnlineNotices = const [];

  String get registryVersion => _registryVersion;
  int get lastSyncMs => _lastSyncMs;
  List<LegalDocumentItem> get documents => List.unmodifiable(_documents);
  Map<String, String> get legacyReplacements =>
      Map.unmodifiable(_legacyReplacements);
  List<LegalNoticeHit> get lastOnlineNotices =>
      List.unmodifiable(_lastOnlineNotices);

  String get lastSyncLabel {
    if (_lastSyncMs <= 0) return 'Bản chuẩn tích hợp ($builtInVersion)';
    final dt = DateTime.fromMillisecondsSinceEpoch(_lastSyncMs);
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return 'v$_registryVersion • Đồng bộ $h:$min $d/$m/${dt.year}';
  }

  /// Tải kho luật từ bộ nhớ cục bộ (tự trộn với bản tích hợp mới nhất)
  Future<void> ensureLoaded() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _lastSyncMs = prefs.getInt(_prefKeyLastSync) ?? 0;
      _registryVersion = prefs.getString(_prefKeyVersion) ?? builtInVersion;
      final raw = prefs.getString(_prefKeyData);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final docsRaw = decoded['documents'];
          final mapById = <String, LegalDocumentItem>{
            for (final d in _builtInDocuments) d.id: d,
          };
          if (docsRaw is List) {
            for (final item in docsRaw) {
              if (item is Map) {
                final parsed = LegalDocumentItem.fromJson(
                  Map<String, dynamic>.from(item),
                );
                if (parsed.id.isNotEmpty && parsed.code.isNotEmpty) {
                  mapById[parsed.id] = parsed;
                }
              }
            }
          }
          _documents = mapById.values.toList();
          final repRaw = decoded['legacyReplacements'];
          if (repRaw is Map) {
            final merged = Map<String, String>.from(_builtInLegacyReplacements);
            repRaw.forEach((k, v) {
              final ks = k.toString().trim();
              final vs = v.toString().trim();
              if (ks.isNotEmpty && vs.isNotEmpty) merged[ks] = vs;
            });
            _legacyReplacements = merged;
          }
        }
      }
    } catch (_) {
      _documents = List<LegalDocumentItem>.from(_builtInDocuments);
      _legacyReplacements = Map<String, String>.from(_builtInLegacyReplacements);
    }
    _loaded = true;
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    final payload = jsonEncode({
      'registryVersion': _registryVersion,
      'legacyReplacements': _legacyReplacements,
      'documents': _documents.map((e) => e.toJson()).toList(),
    });
    await prefs.setString(_prefKeyData, payload);
    await prefs.setString(_prefKeyVersion, _registryVersion);
    if (_lastSyncMs > 0) {
      await prefs.setInt(_prefKeyLastSync, _lastSyncMs);
    }
  }

  /// Đồng bộ kho luật mới trực tuyến (GitHub legal_standards.json + quét tin Chính phủ/BGDĐT)
  Future<LegalSyncResult> checkAndSyncLatestLaws() async {
    await ensureLoaded();
    int updatedCount = 0;
    bool remoteOk = false;
    final notices = <LegalNoticeHit>[];
    final parts = <String>[];

    // 1. Tải bảng chuẩn hóa văn bản luật mới nhất từ GitHub Repo
    try {
      final res = await http.get(
        Uri.parse(_remoteRegistryUrl),
        headers: const {'Accept': 'application/json', 'Cache-Control': 'no-cache'},
      ).timeout(const Duration(seconds: 9));
      if (res.statusCode == 200 && res.body.trim().startsWith('{')) {
        final j = jsonDecode(utf8.decode(res.bodyBytes));
        if (j is Map<String, dynamic>) {
          remoteOk = true;
          final rVer = (j['registryVersion'] ?? '').toString().trim();
          if (rVer.isNotEmpty) _registryVersion = rVer;

          final repRaw = j['legacyReplacements'];
          if (repRaw is Map) {
            repRaw.forEach((k, v) {
              final ks = k.toString().trim();
              final vs = v.toString().trim();
              if (ks.isNotEmpty && vs.isNotEmpty) {
                _legacyReplacements[ks] = vs;
              }
            });
          }

          final docsRaw = j['documents'];
          if (docsRaw is List) {
            final byId = <String, LegalDocumentItem>{
              for (final d in _documents) d.id: d,
            };
            for (final rawItem in docsRaw) {
              if (rawItem is! Map) continue;
              final remoteItem = LegalDocumentItem.fromJson(
                Map<String, dynamic>.from(rawItem),
              );
              if (remoteItem.id.isEmpty || remoteItem.code.isEmpty) continue;
              final existing = byId[remoteItem.id];
              // Không ghi đè bản người dùng tự tùy chỉnh
              if (existing != null && existing.isCustom) continue;
              if (existing == null ||
                  existing.code != remoteItem.code ||
                  existing.citation != remoteItem.citation ||
                  existing.summary != remoteItem.summary) {
                updatedCount++;
              }
              byId[remoteItem.id] = remoteItem;
            }
            _documents = byId.values.toList();
          }
          parts.add(updatedCount > 0
              ? 'Đã cập nhật $updatedCount văn bản pháp quy mới (v$_registryVersion)'
              : 'Kho luật đã ở bản mới nhất (v$_registryVersion)');
        }
      }
    } catch (_) {
      // Fallback gracefully if offline or GitHub unreachable
    }

    // 2. Quét nhanh tin chính sách giáo dục mới ban hành trên Cổng TTĐT Chính phủ
    try {
      final res = await http.get(
        Uri.parse(_govEduNewsUrl),
        headers: const {
          'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36',
          'Accept': 'text/html',
        },
      ).timeout(const Duration(seconds: 9));
      if (res.statusCode == 200 && res.body.isNotEmpty) {
        final html = utf8.decode(res.bodyBytes, allowMalformed: true);
        final anchorRe = RegExp(
          r'<a[^>]+href="([^"]+)"[^>]*>([^<]{18,220})</a>',
          caseSensitive: false,
        );
        final codeRe = RegExp(
          r'(?:Thông tư|Nghị định|Luật|Quyết định|Công văn)\s*(?:số\s*)?(\d+/\d{4}/[A-ZĐ0-9\-]+|\d+\-QĐ/TW|\d+\-HD/[A-Z]+)',
          caseSensitive: false,
        );
        final seenCodes = <String>{};
        for (final m in anchorRe.allMatches(html)) {
          final href = (m.group(1) ?? '').trim();
          final rawTitle = (m.group(2) ?? '')
              .replaceAll(RegExp(r'\s+'), ' ')
              .replaceAll('&quot;', '"')
              .replaceAll('&amp;', '&')
              .trim();
          final cm = codeRe.firstMatch(rawTitle);
          if (cm == null) continue;
          final code = cm.group(0)!.trim();
          final key = code.toLowerCase();
          if (seenCodes.contains(key)) continue;
          seenCodes.add(key);
          final fullUrl = href.startsWith('http')
              ? href
              : 'https://xaydungchinhsach.chinhphu.vn${href.startsWith('/') ? href : '/$href'}';
          notices.add(LegalNoticeHit(
            code: code,
            title: rawTitle,
            url: fullUrl,
            source: 'Chinhphu.vn',
          ));
          if (notices.length >= 10) break;
        }
        if (notices.isNotEmpty) {
          parts.add('Phát hiện ${notices.length} văn bản/chính sách GD mới trên Chinhphu.vn');
        }
      }
    } catch (_) {
      // Optional online scan — ignore if blocked/offline
    }

    _lastOnlineNotices = notices;
    final now = DateTime.now();
    if (remoteOk || notices.isNotEmpty) {
      _lastSyncMs = now.millisecondsSinceEpoch;
      await _persist();
    }

    final ok = remoteOk || notices.isNotEmpty;
    final msg = ok
        ? parts.join(' • ')
        : 'Không kết nối được máy chủ trực tuyến — đang dùng bộ luật chuẩn tích hợp v$_registryVersion (${_documents.length} văn bản).';

    return LegalSyncResult(
      ok: ok,
      message: msg,
      registryVersion: _registryVersion,
      totalDocuments: _documents.length,
      updatedFromRemote: updatedCount,
      freshOnlineNotices: notices,
      checkedAt: now,
    );
  }

  /// Lưu / thêm mới văn bản luật hoặc công văn địa phương do người dùng tự bổ sung
  Future<void> upsertDocument(LegalDocumentItem item) async {
    await ensureLoaded();
    final idx = _documents.indexWhere((e) => e.id == item.id);
    if (idx >= 0) {
      _documents[idx] = item.copyWith(isCustom: true);
    } else {
      _documents.insert(0, item.copyWith(isCustom: true));
    }
    await _persist();
  }

  /// Xóa văn bản tự thêm hoặc khôi phục bản mặc định của một mục
  Future<void> deleteCustomDocument(String id) async {
    await ensureLoaded();
    final builtInIdx = _builtInDocuments.indexWhere((e) => e.id == id);
    if (builtInIdx >= 0) {
      final idx = _documents.indexWhere((e) => e.id == id);
      if (idx >= 0) _documents[idx] = _builtInDocuments[builtInIdx];
    } else {
      _documents.removeWhere((e) => e.id == id);
    }
    await _persist();
  }

  /// Khôi phục toàn bộ kho luật về bản chuẩn tích hợp mới nhất
  Future<void> resetToBuiltIn() async {
    _documents = List<LegalDocumentItem>.from(_builtInDocuments);
    _legacyReplacements = Map<String, String>.from(_builtInLegacyReplacements);
    _registryVersion = builtInVersion;
    _lastSyncMs = 0;
    await _persist();
  }

  /// Tự động thay thế các dẫn chứng văn bản hết hiệu lực bằng văn bản hiện hành
  String normalizeLegalCitations(String input) {
    if (input.isEmpty) return input;
    var out = input;
    _legacyReplacements.forEach((oldCode, newCode) {
      if (out.contains(oldCode)) {
        out = out.replaceAll(oldCode, newCode);
      }
    });
    return out;
  }

  /// Lấy danh sách dẫn chứng "Căn cứ ...;" chuẩn thể thức Nghị định 30/2020
  String buildCanCuBlock(List<String> ids) {
    final lines = <String>[];
    for (final id in ids) {
      final found = _documents.where((d) => d.id == id);
      if (found.isNotEmpty) {
        final c = found.first.citation.trim();
        if (c.isNotEmpty) lines.add('Căn cứ $c;');
      }
    }
    return lines.join('\n');
  }

  static const Map<String, String> _builtInLegacyReplacements = {
    'Thông tư 32/2020/TT-BGDĐT': 'Thông tư 15/2026/TT-BGDĐT',
    'Thông tư số 32/2020/TT-BGDĐT': 'Thông tư số 15/2026/TT-BGDĐT',
    'TT 32/2020/TT-BGDĐT': 'TT 15/2026/TT-BGDĐT',
    'Thông tư 28/2020/TT-BGDĐT': 'Thông tư 15/2026/TT-BGDĐT',
    'Thông tư số 28/2020/TT-BGDĐT': 'Thông tư số 15/2026/TT-BGDĐT',
    'Thông tư 05/2025/TT-BGDĐT': 'Thông tư 99/2026/TT-BGDĐT',
    'Thông tư số 05/2025/TT-BGDĐT': 'Thông tư số 99/2026/TT-BGDĐT',
    'TT 05/2025/TT-BGDĐT': 'TT 99/2026/TT-BGDĐT',
    'Thông tư 28/2009/TT-BGDĐT': 'Thông tư 99/2026/TT-BGDĐT',
    'Thông tư 08/TT ngày 21/3/1988': 'Thông tư 19/2025/TT-BGDĐT',
    'Thông tư 08/1988/TT-BGD': 'Thông tư 19/2025/TT-BGDĐT',
  };

  static const List<LegalDocumentItem> _builtInDocuments = [
    LegalDocumentItem(
      id: 'nd_30_2020',
      code: 'Nghị định 30/2020/NĐ-CP',
      title: 'Công tác văn thư & Thể thức, kỹ thuật trình bày văn bản hành chính',
      issuedDate: '05/03/2020',
      effectiveDate: '05/03/2020',
      replaces: 'NĐ 110/2004/NĐ-CP, TT 01/2011/TT-BNV',
      category: 'Thể thức văn bản',
      summary:
          'Khổ A4 (210x297mm), lề Trên/Dưới 20–25mm, Trái 30–35mm, Phải 15–20mm, phông Times New Roman Unicode, Quốc hiệu - Tiêu ngữ, ký hiệu viết tắt (BC, KH, TTr, BB, TB, QĐ, GM...).',
      citation:
          'Nghị định số 30/2020/NĐ-CP ngày 05/3/2020 của Chính phủ về công tác văn thư',
      url:
          'https://thuvienphapluat.vn/van-ban/Bo-may-hanh-chinh/Nghi-dinh-30-2020-ND-CP-cong-tac-van-thu-436320.aspx',
    ),
    LegalDocumentItem(
      id: 'luat_gd_2025',
      code: 'Luật Giáo dục 43/2019/QH14 & Luật 123/2025/QH15',
      title: 'Luật Giáo dục và Luật sửa đổi, bổ sung một số điều của Luật Giáo dục',
      issuedDate: '2025',
      effectiveDate: '01/01/2026',
      category: 'Luật khung ngành GD',
      summary:
          'Khung pháp lý cao nhất về hệ thống giáo dục quốc dân, chương trình GDPT, quyền và nghĩa vụ của nhà trường, giáo viên, học sinh.',
      citation:
          'Luật Giáo dục số 43/2019/QH14 và Luật sửa đổi, bổ sung một số điều của Luật Giáo dục số 123/2025/QH15',
    ),
    LegalDocumentItem(
      id: 'luat_nha_giao_2025',
      code: 'Luật Nhà giáo 73/2025/QH15',
      title: 'Luật Nhà giáo (địa vị pháp lý, chuẩn nghề nghiệp, quyền và chế độ)',
      issuedDate: '16/06/2025',
      effectiveDate: '01/01/2026',
      category: 'Nhà giáo & Chế độ',
      summary:
          'Quy định quyền, nghĩa vụ, đạo đức nhà giáo, chính sách tiền lương, phụ cấp và bảo vệ danh dự nhà giáo.',
      citation: 'Luật Nhà giáo số 73/2025/QH15',
    ),
    LegalDocumentItem(
      id: 'tt_15_2026',
      code: 'Thông tư 15/2026/TT-BGDĐT',
      title: 'Điều lệ trường tiểu học, THCS, THPT và trường phổ thông có nhiều cấp học',
      issuedDate: '24/03/2026',
      effectiveDate: '10/05/2026',
      replaces: 'TT 28/2020/TT-BGDĐT, TT 32/2020/TT-BGDĐT',
      category: 'Điều lệ trường học',
      summary:
          'Thống nhất Điều lệ các cấp phổ thông; TH/THCS thuộc UBND cấp xã, THPT thuộc Sở GD&ĐT; Tổ chuyên môn (Điều 13), GVCN, hồ sơ điện tử và chuyển đổi số.',
      citation:
          'Thông tư số 15/2026/TT-BGDĐT ngày 24/3/2026 của Bộ GD&ĐT ban hành Điều lệ trường phổ thông',
      url:
          'https://thuvienphapluat.vn/van-ban/Giao-duc/Thong-tu-15-2026-TT-BGDDT-Dieu-le-truong-tieu-hoc-truong-trung-hoc-co-so-700514.aspx',
    ),
    LegalDocumentItem(
      id: 'tt_99_2026',
      code: 'Thông tư 99/2026/TT-BGDĐT',
      title: 'Chế độ làm việc đối với giáo viên phổ thông, dự bị đại học',
      issuedDate: '30/11/2026',
      effectiveDate: '2026',
      replaces: 'TT 05/2025/TT-BGDĐT',
      category: 'Nhà giáo & Chế độ',
      summary:
          'Định mức tiết dạy (TH 24t, THCS 20t, THPT 18t; HT 2t, PHT 4t); giảm định mức kiêm nhiệm (GVCN -4t, TT -3t, TP -1t; tối đa 02 nhiệm vụ); quy đổi hoạt động chuyên môn.',
      citation:
          'Thông tư số 99/2026/TT-BGDĐT ngày 30/11/2026 của Bộ GD&ĐT quy định chế độ làm việc đối với giáo viên phổ thông, dự bị đại học',
      url:
          'https://xaydungchinhsach.chinhphu.vn/toan-van-thong-tu-99-2026-tt-bgddt-quy-dinh-che-do-lam-viec-voi-giao-vien-pho-thong-du-bi-dai-hoc-119261202173200586.htm',
    ),
    LegalDocumentItem(
      id: 'tt_93_2026',
      code: 'Thông tư 93/2026/TT-BGDĐT',
      title: 'Sửa đổi quy định chuẩn nghề nghiệp, bổ nhiệm chức danh và xếp lương nhà giáo',
      issuedDate: '12/2026',
      effectiveDate: '2026',
      replaces: 'Sửa đổi TT 20/2018/TT-BGDĐT và các TT xếp lương GV',
      category: 'Nhà giáo & Chế độ',
      summary:
          'Cập nhật chuẩn nghề nghiệp giáo viên, tiêu chuẩn chức danh nghề nghiệp và bổ nhiệm, xếp lương theo Luật Nhà giáo.',
      citation:
          'Thông tư số 93/2026/TT-BGDĐT của Bộ GD&ĐT về chuẩn nghề nghiệp, bổ nhiệm chức danh và xếp lương nhà giáo (cùng Thông tư 20/2018/TT-BGDĐT)',
    ),
    LegalDocumentItem(
      id: 'tt_100_2026',
      code: 'Thông tư 100/2026/TT-BGDĐT',
      title: 'Định mức số lượng người làm việc trong CSGD mầm non, phổ thông công lập',
      issuedDate: '12/2026',
      effectiveDate: '2026',
      replaces: 'TT 20/2023/TT-BGDĐT',
      category: 'Nhà giáo & Chế độ',
      summary:
          'Khung định mức biên chế giáo viên, nhân viên hỗ trợ giáo dục và cán bộ quản lý theo quy mô lớp, vùng miền.',
      citation:
          'Thông tư số 100/2026/TT-BGDĐT của Bộ GD&ĐT quy định định mức số lượng người làm việc trong cơ sở giáo dục công lập',
    ),
    LegalDocumentItem(
      id: 'tt_19_2025',
      code: 'Thông tư 19/2025/TT-BGDĐT',
      title: 'Quy định về khen thưởng và kỷ luật học sinh trong nhà trường',
      issuedDate: '15/09/2025',
      effectiveDate: '31/10/2025',
      replaces: 'Thông tư 08/TT ngày 21/3/1988',
      category: 'Công tác học sinh',
      summary:
          '05 hình thức khen thưởng và 04 biện pháp kỷ luật mang tính giáo dục, tôn trọng, không bạo lực; phân rõ 03 mức độ vi phạm và trách nhiệm phối hợp gia đình.',
      citation:
          'Thông tư số 19/2025/TT-BGDĐT ngày 15/9/2025 của Bộ GD&ĐT quy định về khen thưởng và kỷ luật học sinh',
      url:
          'https://xaydungchinhsach.chinhphu.vn/toan-van-thong-tu-19-2025-tt-bgddt-quy-dinh-ve-khen-thuong-va-ky-luat-hoc-sinh-11925091809025953.htm',
    ),
    LegalDocumentItem(
      id: 'tt_21_2025',
      code: 'Thông tư 21/2025/TT-BGDĐT',
      title: 'Chế độ trả lương dạy thêm giờ đối với nhà giáo trong CSGD công lập',
      issuedDate: '23/09/2025',
      effectiveDate: '23/09/2025',
      replaces: 'TTLT 07/2013/TTLT-BGDĐT-BNV-BTC',
      category: 'Tài chính & Lương',
      summary:
          'Công thức tính tiền lương 01 tiết dạy thêm giờ, trần thanh toán tối đa 200 tiết/năm học, hồ sơ bảng kê xác nhận.',
      citation:
          'Thông tư số 21/2025/TT-BGDĐT ngày 23/9/2025 của Bộ GD&ĐT quy định chế độ trả lương dạy thêm giờ đối với nhà giáo',
    ),
    LegalDocumentItem(
      id: 'tt_29_2024',
      code: 'Thông tư 29/2024/TT-BGDĐT',
      title: 'Quy định về dạy thêm, học thêm trong và ngoài nhà trường',
      issuedDate: '30/12/2024',
      effectiveDate: '14/02/2025',
      replaces: 'TT 17/2012/TT-BGDĐT',
      category: 'Chuyên môn & Dạy học',
      summary:
          'Dạy thêm trong trường không thu tiền (3 đối tượng: HS chưa đạt, bồi dưỡng HSG, HS cuối cấp ôn thi); GV công lập phải báo cáo Hiệu trưởng khi dạy thêm ngoài nhà trường.',
      citation:
          'Thông tư số 29/2024/TT-BGDĐT ngày 30/12/2024 của Bộ GD&ĐT quy định về dạy thêm, học thêm',
    ),
    LegalDocumentItem(
      id: 'tt_22_2021',
      code: 'Thông tư 22/2021/TT-BGDĐT',
      title: 'Quy định về đánh giá học sinh THCS và học sinh THPT',
      issuedDate: '20/07/2021',
      effectiveDate: '05/09/2021',
      replaces: 'TT 58/2011, TT 26/2020',
      category: 'Đánh giá học sinh',
      summary:
          'Đánh giá kết quả học tập và rèn luyện 4 mức (Tốt, Khá, Đạt, Chưa đạt), kiểm tra thường xuyên/định kỳ, khen thưởng và xét lên lớp.',
      citation:
          'Thông tư số 22/2021/TT-BGDĐT ngày 20/7/2021 của Bộ GD&ĐT quy định về đánh giá học sinh THCS và THPT',
    ),
    LegalDocumentItem(
      id: 'cv_5512_2020',
      code: 'Công văn 5512/BGDĐT-GDTrH',
      title: 'Xây dựng và tổ chức thực hiện kế hoạch giáo dục của nhà trường',
      issuedDate: '18/12/2020',
      effectiveDate: '18/12/2020',
      category: 'Chuyên môn & Dạy học',
      summary:
          'Khung chuẩn Phụ lục I (KH Tổ CM), Phụ lục II (KH HĐGD), Phụ lục III (KH giáo dục của giáo viên), Phụ lục IV (Kế hoạch bài dạy) và dự giờ theo CV 5555.',
      citation:
          'Công văn số 5512/BGDĐT-GDTrH ngày 18/12/2020 của Bộ GD&ĐT về xây dựng và tổ chức thực hiện kế hoạch giáo dục của nhà trường',
    ),
    LegalDocumentItem(
      id: 'nd_161_2026',
      code: 'Nghị định 161/2026/NĐ-CP',
      title: 'Quy định mức lương cơ sở (2.530.000 đồng/tháng)',
      issuedDate: '2026',
      effectiveDate: '2026',
      replaces: 'NĐ 73/2024/NĐ-CP',
      category: 'Tài chính & Lương',
      summary:
          'Mức lương cơ sở 2.530.000 đồng/tháng làm căn cứ tính lương, phụ cấp ưu đãi, phụ cấp thâm niên và tiền dạy thêm giờ.',
      citation:
          'Nghị định số 161/2026/NĐ-CP của Chính phủ quy định mức lương cơ sở (2.530.000 đồng/tháng)',
    ),
    LegalDocumentItem(
      id: 'nd_90_2020_qd_227',
      code: 'NĐ 90/2020/NĐ-CP, NĐ 48/2023 & QĐ 227-QĐ/TW',
      title: 'Đánh giá, xếp loại chất lượng viên chức và kiểm điểm đảng viên cuối năm',
      issuedDate: '2020–2026',
      effectiveDate: '2026',
      category: 'Thi đua & Đánh giá',
      summary:
          'Tiêu chí xếp loại 4 mức chất lượng viên chức và Hướng dẫn 17-HD/BTCTW (12/2026) thực hiện Quy định 227-QĐ/TW về kiểm điểm cuối năm.',
      citation:
          'Nghị định số 90/2020/NĐ-CP (sửa đổi bởi Nghị định 48/2023/NĐ-CP) và Quy định 227-QĐ/TW, Hướng dẫn 17-HD/BTCTW về kiểm điểm, đánh giá, xếp loại chất lượng cuối năm',
    ),
    LegalDocumentItem(
      id: 'tt_17_2019_bdtx',
      code: 'TT 17/2019/TT-BGDĐT & TT 19/2019/TT-BGDĐT',
      title: 'Chương trình và Quy chế Bồi dưỡng thường xuyên giáo viên',
      issuedDate: '01/11/2019',
      effectiveDate: '2019',
      category: 'Chuyên môn & Dạy học',
      summary:
          'Thời lượng 120 tiết/năm học (CT1: 40t, CT2: 40t, CT3 tự chọn: 40t) và kế hoạch tự học BDTX hằng năm của giáo viên.',
      citation:
          'Thông tư số 17/2019/TT-BGDĐT và Thông tư số 19/2019/TT-BGDĐT của Bộ GD&ĐT về Bồi dưỡng thường xuyên giáo viên',
    ),
    LegalDocumentItem(
      id: 'nd_66_2025_chinh_sach_hs',
      code: 'NĐ 66/2025/NĐ-CP & NĐ 81/2021/NĐ-CP',
      title: 'Chính sách hỗ trợ học sinh bán trú, DTTS và miễn giảm học phí',
      issuedDate: '2025',
      effectiveDate: '2025',
      replaces: 'NĐ 116/2016/NĐ-CP',
      category: 'Công tác học sinh',
      summary:
          'Hỗ trợ tiền ăn, tiền nhà ở, gạo cho học sinh vùng DTTS, miền núi, xã ĐBKK và miễn giảm học phí, hỗ trợ chi phí học tập.',
      citation:
          'Nghị định số 66/2025/NĐ-CP và Nghị định số 81/2021/NĐ-CP (sửa đổi bởi NĐ 97/2023/NĐ-CP) về chính sách hỗ trợ học sinh và miễn giảm học phí',
    ),
  ];
}
