import '../utils/input_sanitizer.dart';

/// DTO chuẩn hóa cho 1 hồ sơ / sổ điểm trong hàng đợi Ký số SmartCA,
/// chống TypeError khi server trả về null, "", hoặc kiểu số/chuỗi lẫn lộn.
class KySoFileDto {
  final String id;
  final String title;
  final String lop;
  final String mon;
  final int role;
  final int trangThaiKy;
  final String hocKy;
  final String gvcnName;
  final int soMonKy;
  final Map<String, dynamic> raw;

  const KySoFileDto({
    required this.id,
    required this.title,
    required this.lop,
    required this.mon,
    required this.role,
    required this.trangThaiKy,
    required this.hocKy,
    required this.gvcnName,
    required this.soMonKy,
    required this.raw,
  });

  String get uniqueKey => '$role:$id';

  factory KySoFileDto.fromMap(Map<String, dynamic> m, {int defaultRole = 1}) {
    String pick(List<String> keys) {
      for (final k in keys) {
        final v = InputSanitizer.safeString(m[k]);
        if (v.isNotEmpty) return v;
      }
      return '';
    }

    return KySoFileDto(
      id: pick(const ['id', 'file_id', 'ma_file', 'hs_id']),
      title: pick(const ['full_name', 'ten_file', 'tieu_de', 'ten', 'name']),
      lop: pick(const ['ten_lop', 'lop', 'class_name']),
      mon: pick(const ['ten_mon', 'mon', 'ten_mon_hoc', 'subject']),
      role: InputSanitizer.parseSafeInt(m['__dnt_role'] ?? m['role'], min: 1, max: 5) ??
          defaultRole,
      trangThaiKy: InputSanitizer.parseSafeInt(m['trang_thai_ky'] ?? m['status'], min: 0, max: 10) ?? 0,
      hocKy: pick(const ['hoc_ky', 'tuan']),
      gvcnName: pick(const ['gvcn_name', 'ten_gvcn']),
      soMonKy: InputSanitizer.parseSafeInt(m['so_mon_ky'], min: 0) ?? 0,
      raw: Map<String, dynamic>.from(m),
    );
  }

  Map<String, dynamic> toSignPayload({
    required String smartCaAccount,
    required String smartCaSeri,
  }) {
    return <String, dynamic>{
      'id': id,
      'file_id': id,
      'role': role,
      'smartcaaccount': InputSanitizer.sanitizeText(smartCaAccount, maxLength: 120),
      'smartcaseri': InputSanitizer.sanitizeText(smartCaSeri, maxLength: 120),
    };
  }
}

/// DTO kết quả cho 1 đợt ký số hàng loạt.
class KySoBatchResultDto {
  final int total;
  final int succeeded;
  final int failed;
  final List<String> errors;

  const KySoBatchResultDto({
    required this.total,
    required this.succeeded,
    required this.failed,
    this.errors = const [],
  });

  bool get isFullySucceeded => total > 0 && failed == 0 && succeeded == total;
  bool get hasPartialFailure => succeeded > 0 && failed > 0;
}
