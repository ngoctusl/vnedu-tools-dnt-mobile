import 'dart:convert';

enum ReportRoleGroup {
  bgh,
  tcm,
  gvcn,
  gvbm,
}

extension ReportRoleGroupX on ReportRoleGroup {
  String get code {
    switch (this) {
      case ReportRoleGroup.bgh:
        return 'bgh';
      case ReportRoleGroup.tcm:
        return 'tcm';
      case ReportRoleGroup.gvcn:
        return 'gvcn';
      case ReportRoleGroup.gvbm:
        return 'gvbm';
    }
  }

  String get shortLabel {
    switch (this) {
      case ReportRoleGroup.bgh:
        return 'BGH';
      case ReportRoleGroup.tcm:
        return 'Tổ CM';
      case ReportRoleGroup.gvcn:
        return 'GVCN';
      case ReportRoleGroup.gvbm:
        return 'GVBM';
    }
  }

  String get fullLabel {
    switch (this) {
      case ReportRoleGroup.bgh:
        return 'Ban Giám hiệu';
      case ReportRoleGroup.tcm:
        return 'Tổ chuyên môn';
      case ReportRoleGroup.gvcn:
        return 'Giáo viên chủ nhiệm';
      case ReportRoleGroup.gvbm:
        return 'Giáo viên bộ môn';
    }
  }

  static ReportRoleGroup fromCode(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'tcm':
        return ReportRoleGroup.tcm;
      case 'gvcn':
        return ReportRoleGroup.gvcn;
      case 'gvbm':
        return ReportRoleGroup.gvbm;
      default:
        return ReportRoleGroup.bgh;
    }
  }
}

/// Cấu hình thể thức văn bản hành chính theo Nghị định 30/2020/NĐ-CP
class ReportHeaderConfig {
  String governingOrg; // Cơ quan chủ quản trực tiếp (in hoa, đứng)
  String issuingOrg; // Cơ quan/tổ chức ban hành (in hoa, đậm)
  String orgAbbr; // Chữ viết tắt cơ quan/đơn vị (VD: THCSMB, TCM)
  String reportNumber; // Số văn bản (để trống -> "...")
  String placeName; // Địa danh (VD: Mường Bám)
  DateTime reportDate;
  String schoolYear; // VD: 2026 - 2027
  String periodLabel; // VD: Học kỳ I, Cả năm học, Tháng 12/2026, Tuần 16
  String schoolLevel; // 'TH' | 'THCS' | 'THPT' | 'PT nhiều cấp'
  String titleType; // Mặc định: BÁO CÁO (hoặc KẾ HOẠCH, TỜ TRÌNH, BIÊN BẢN, ĐƠN...)
  String docTypeAbbr; // Ký hiệu viết tắt theo NĐ 30/2020: BC, KH, TTr, BB, TB, GM, QĐ (rỗng cho văn bản cá nhân)
  String extractTitle; // Trích yếu nội dung báo cáo
  List<String> kinhGui; // Danh sách nơi kính gửi
  String signerAuthority; // VD: HIỆU TRƯỞNG / KT. HIỆU TRƯỞNG\nPHÓ HIỆU TRƯỞNG
  String signerName; // Họ và tên người ký
  List<String> noiNhan; // Danh sách nơi nhận

  ReportHeaderConfig({
    this.governingOrg = 'ỦY BAN NHÂN DÂN XÃ ...',
    this.issuingOrg = 'TRƯỜNG THCS ...',
    this.orgAbbr = 'THCS',
    this.reportNumber = '',
    this.placeName = '...',
    DateTime? reportDate,
    this.schoolYear = '2026 - 2027',
    this.periodLabel = 'Học kỳ I',
    this.schoolLevel = 'THCS',
    this.titleType = 'BÁO CÁO',
    this.docTypeAbbr = 'BC',
    this.extractTitle = '',
    List<String>? kinhGui,
    this.signerAuthority = 'HIỆU TRƯỞNG',
    this.signerName = '',
    List<String>? noiNhan,
  })  : reportDate = reportDate ?? DateTime.now(),
        kinhGui = List<String>.from(
          kinhGui ?? const ['Ủy ban nhân dân xã ... (qua Phòng Văn hóa - Xã hội)'],
        ),
        noiNhan = List<String>.from(
          noiNhan ?? const ['Như trên', 'Lưu: VT, CM'],
        );

  /// Định dạng "Số: .../<Ký hiệu>-<Đơn vị>" đúng Nghị định 30/2020/NĐ-CP Phụ lục III
  String get formattedNumberLine {
    final typeAbbr = docTypeAbbr.trim();
    if (typeAbbr.isEmpty && reportNumber.trim().isEmpty) return '';
    final numPart = reportNumber.trim().isEmpty ? '......' : reportNumber.trim();
    final abbr = orgAbbr.trim().isEmpty ? '......' : orgAbbr.trim().toUpperCase();
    if (typeAbbr.isEmpty) return 'Số: $numPart/$abbr';
    return 'Số: $numPart/$typeAbbr-$abbr';
  }

  /// Định dạng "Địa danh, ngày 05 tháng 01 năm 2026" (thêm số 0 với ngày 1-9, tháng 1-2)
  String get formattedDateLine {
    final place = placeName.trim().isEmpty ? '............' : placeName.trim();
    final d = reportDate.day;
    final m = reportDate.month;
    final y = reportDate.year;
    final dayStr = d < 10 ? '0$d' : '$d';
    final monthStr = (m == 1 || m == 2) ? '0$m' : '$m';
    return '$place, ngày $dayStr tháng $monthStr năm $y';
  }

  ReportHeaderConfig copyWith({
    String? governingOrg,
    String? issuingOrg,
    String? orgAbbr,
    String? reportNumber,
    String? placeName,
    DateTime? reportDate,
    String? schoolYear,
    String? periodLabel,
    String? schoolLevel,
    String? titleType,
    String? docTypeAbbr,
    String? extractTitle,
    List<String>? kinhGui,
    String? signerAuthority,
    String? signerName,
    List<String>? noiNhan,
  }) {
    return ReportHeaderConfig(
      governingOrg: governingOrg ?? this.governingOrg,
      issuingOrg: issuingOrg ?? this.issuingOrg,
      orgAbbr: orgAbbr ?? this.orgAbbr,
      reportNumber: reportNumber ?? this.reportNumber,
      placeName: placeName ?? this.placeName,
      reportDate: reportDate ?? this.reportDate,
      schoolYear: schoolYear ?? this.schoolYear,
      periodLabel: periodLabel ?? this.periodLabel,
      schoolLevel: schoolLevel ?? this.schoolLevel,
      titleType: titleType ?? this.titleType,
      docTypeAbbr: docTypeAbbr ?? this.docTypeAbbr,
      extractTitle: extractTitle ?? this.extractTitle,
      kinhGui: kinhGui ?? List<String>.from(this.kinhGui),
      signerAuthority: signerAuthority ?? this.signerAuthority,
      signerName: signerName ?? this.signerName,
      noiNhan: noiNhan ?? List<String>.from(this.noiNhan),
    );
  }

  Map<String, dynamic> toJson() => {
        'governingOrg': governingOrg,
        'issuingOrg': issuingOrg,
        'orgAbbr': orgAbbr,
        'reportNumber': reportNumber,
        'placeName': placeName,
        'reportDateMs': reportDate.millisecondsSinceEpoch,
        'schoolYear': schoolYear,
        'periodLabel': periodLabel,
        'schoolLevel': schoolLevel,
        'titleType': titleType,
        'docTypeAbbr': docTypeAbbr,
        'extractTitle': extractTitle,
        'kinhGui': kinhGui,
        'signerAuthority': signerAuthority,
        'signerName': signerName,
        'noiNhan': noiNhan,
      };

  factory ReportHeaderConfig.fromJson(Map<String, dynamic> j) {
    final ms = (j['reportDateMs'] as num?)?.toInt();
    return ReportHeaderConfig(
      governingOrg: (j['governingOrg'] ?? 'ỦY BAN NHÂN DÂN XÃ ...').toString(),
      issuingOrg: (j['issuingOrg'] ?? 'TRƯỜNG THCS ...').toString(),
      orgAbbr: (j['orgAbbr'] ?? 'THCS').toString(),
      reportNumber: (j['reportNumber'] ?? '').toString(),
      placeName: (j['placeName'] ?? '...').toString(),
      reportDate: ms != null
          ? DateTime.fromMillisecondsSinceEpoch(ms)
          : DateTime.now(),
      schoolYear: (j['schoolYear'] ?? '2026 - 2027').toString(),
      periodLabel: (j['periodLabel'] ?? 'Học kỳ I').toString(),
      schoolLevel: (j['schoolLevel'] ?? 'THCS').toString(),
      titleType: (j['titleType'] ?? 'BÁO CÁO').toString(),
      docTypeAbbr: (j['docTypeAbbr'] ?? 'BC').toString(),
      extractTitle: (j['extractTitle'] ?? '').toString(),
      kinhGui: (j['kinhGui'] is List)
          ? (j['kinhGui'] as List).map((e) => e.toString()).toList()
          : const ['Ủy ban nhân dân xã ...'],
      signerAuthority: (j['signerAuthority'] ?? 'HIỆU TRƯỞNG').toString(),
      signerName: (j['signerName'] ?? '').toString(),
      noiNhan: (j['noiNhan'] is List)
          ? (j['noiNhan'] as List).map((e) => e.toString()).toList()
          : const ['Như trên', 'Lưu: VT, CM'],
    );
  }
}

/// Bảng số liệu nhúng trong một mục của báo cáo
class ReportTableData {
  final String title;
  final List<String> headers;
  final List<List<String>> rows;
  final List<int> colWeights;
  final Set<int> numericCols;
  final String footnote;

  const ReportTableData({
    required this.title,
    required this.headers,
    required this.rows,
    this.colWeights = const [],
    this.numericCols = const {},
    this.footnote = '',
  });

  Map<String, dynamic> toJson() => {
        'title': title,
        'headers': headers,
        'rows': rows,
        'colWeights': colWeights,
        'numericCols': numericCols.toList(),
        'footnote': footnote,
      };

  factory ReportTableData.fromJson(Map<String, dynamic> j) {
    final rawRows = (j['rows'] is List) ? (j['rows'] as List) : const [];
    return ReportTableData(
      title: (j['title'] ?? '').toString(),
      headers: (j['headers'] is List)
          ? (j['headers'] as List).map((e) => e.toString()).toList()
          : const [],
      rows: [
        for (final r in rawRows)
          if (r is List) r.map((c) => c.toString()).toList(),
      ],
      colWeights: (j['colWeights'] is List)
          ? (j['colWeights'] as List)
              .map((e) => (e as num?)?.toInt() ?? 10)
              .toList()
          : const [],
      numericCols: (j['numericCols'] is List)
          ? (j['numericCols'] as List)
              .map((e) => (e as num?)?.toInt() ?? -1)
              .where((i) => i >= 0)
              .toSet()
          : const {},
      footnote: (j['footnote'] ?? '').toString(),
    );
  }
}

/// Một mục nội dung trong báo cáo (có thể bật/tắt, sửa lời văn, chèn mẫu, đính kèm bảng)
class ReportSectionDraft {
  final String id;
  String heading; // VD: "I. ĐẶC ĐIỂM TÌNH HÌNH"
  String body; // Các đoạn văn cách nhau bằng \n
  List<ReportTableData> tables;
  bool included;
  String phraseCategoryKey; // Gợi ý nhóm lời văn tương ứng trong thư viện

  ReportSectionDraft({
    required this.id,
    required this.heading,
    required this.body,
    List<ReportTableData>? tables,
    this.included = true,
    this.phraseCategoryKey = 'mo_dau_can_cu',
  }) : tables = List<ReportTableData>.from(tables ?? const []);

  ReportSectionDraft copyWith({
    String? heading,
    String? body,
    List<ReportTableData>? tables,
    bool? included,
    String? phraseCategoryKey,
  }) {
    return ReportSectionDraft(
      id: id,
      heading: heading ?? this.heading,
      body: body ?? this.body,
      tables: tables ?? List<ReportTableData>.from(this.tables),
      included: included ?? this.included,
      phraseCategoryKey: phraseCategoryKey ?? this.phraseCategoryKey,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'heading': heading,
        'body': body,
        'tables': tables.map((t) => t.toJson()).toList(),
        'included': included,
        'phraseCategoryKey': phraseCategoryKey,
      };

  factory ReportSectionDraft.fromJson(Map<String, dynamic> j) {
    final rawTables = (j['tables'] is List) ? (j['tables'] as List) : const [];
    return ReportSectionDraft(
      id: (j['id'] ?? '').toString(),
      heading: (j['heading'] ?? '').toString(),
      body: (j['body'] ?? '').toString(),
      tables: [
        for (final t in rawTables)
          if (t is Map)
            ReportTableData.fromJson(Map<String, dynamic>.from(t)),
      ],
      included: j['included'] != false,
      phraseCategoryKey: (j['phraseCategoryKey'] ?? 'mo_dau_can_cu').toString(),
    );
  }
}

/// Thông tin định nghĩa một mẫu báo cáo
class ReportTemplateInfo {
  final String id;
  final ReportRoleGroup roleGroup;
  final String name;
  final String subtitle;
  final String legalBasis;
  final List<String> autoDataSources; // Các nguồn dữ liệu app tự động lấy
  final String defaultTitleType; // BÁO CÁO, KẾ HOẠCH, TỜ TRÌNH, BIÊN BẢN, ĐƠN...
  final String docTypeAbbr; // BC, KH, TTr, BB, TB, GM, QĐ hoặc rỗng

  const ReportTemplateInfo({
    required this.id,
    required this.roleGroup,
    required this.name,
    required this.subtitle,
    required this.legalBasis,
    this.autoDataSources = const [],
    this.defaultTitleType = 'BÁO CÁO',
    this.docTypeAbbr = 'BC',
  });
}

/// Bản nháp báo cáo đã lưu trên thiết bị
class SavedReportDraft {
  final String id;
  final String templateId;
  final ReportRoleGroup roleGroup;
  String name;
  ReportHeaderConfig header;
  String openingParagraph;
  List<ReportSectionDraft> sections;
  String closingParagraph;
  int updatedAtMs;

  SavedReportDraft({
    required this.id,
    required this.templateId,
    required this.roleGroup,
    required this.name,
    required this.header,
    required this.openingParagraph,
    required this.sections,
    required this.closingParagraph,
    int? updatedAtMs,
  }) : updatedAtMs = updatedAtMs ?? DateTime.now().millisecondsSinceEpoch;

  Map<String, dynamic> toJson() => {
        'id': id,
        'templateId': templateId,
        'roleGroup': roleGroup.code,
        'name': name,
        'header': header.toJson(),
        'openingParagraph': openingParagraph,
        'sections': sections.map((s) => s.toJson()).toList(),
        'closingParagraph': closingParagraph,
        'updatedAtMs': updatedAtMs,
      };

  factory SavedReportDraft.fromJson(Map<String, dynamic> j) {
    final rawSections =
        (j['sections'] is List) ? (j['sections'] as List) : const [];
    return SavedReportDraft(
      id: (j['id'] ?? '').toString(),
      templateId: (j['templateId'] ?? '').toString(),
      roleGroup: ReportRoleGroupX.fromCode((j['roleGroup'] ?? 'bgh').toString()),
      name: (j['name'] ?? 'Báo cáo hành chính').toString(),
      header: j['header'] is Map
          ? ReportHeaderConfig.fromJson(Map<String, dynamic>.from(j['header']))
          : ReportHeaderConfig(),
      openingParagraph: (j['openingParagraph'] ?? '').toString(),
      sections: [
        for (final s in rawSections)
          if (s is Map)
            ReportSectionDraft.fromJson(Map<String, dynamic>.from(s)),
      ],
      closingParagraph: (j['closingParagraph'] ?? '').toString(),
      updatedAtMs: (j['updatedAtMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }

  static String encodeList(List<SavedReportDraft> items) =>
      jsonEncode(items.map((e) => e.toJson()).toList());

  static List<SavedReportDraft> decodeList(String raw) {
    if (raw.trim().isEmpty) return [];
    try {
      final dec = jsonDecode(raw);
      if (dec is! List) return [];
      return [
        for (final e in dec)
          if (e is Map) SavedReportDraft.fromJson(Map<String, dynamic>.from(e)),
      ];
    } catch (_) {
      return [];
    }
  }
}
