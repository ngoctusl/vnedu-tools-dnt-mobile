/// Lớp chuẩn hóa đầu vào, kiểm tra biên số học/ngày tháng/tệp tin
/// và chuẩn hóa cấu trúc phản hồi {ok, data, error} dùng chung toàn app.
import 'dart:convert';

class ApiResult<T> {
  final bool ok;
  final T? data;
  final String? error;

  const ApiResult({required this.ok, this.data, this.error});

  factory ApiResult.success(T data) => ApiResult<T>(ok: true, data: data);

  factory ApiResult.failure(String message) =>
      ApiResult<T>(ok: false, error: message.trim().isEmpty ? 'Đã xảy ra lỗi không xác định.' : message.trim());

  Map<String, dynamic> toMap() => {
        'ok': ok,
        'data': data,
        'error': error ?? '',
      };
}

class InputSanitizer {
  InputSanitizer._();

  static final RegExp _controlChars = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]');
  static final RegExp _dmyPattern = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$');
  static final RegExp _ymdPattern = RegExp(r'^(\d{4})[/-](\d{1,2})[/-](\d{1,2})');

  /// Chuẩn hóa chuỗi nhập liệu: loại ký tự điều khiển và giới hạn độ dài.
  /// Đặt [preserveLeadingIndent] = true cho ô soạn thảo cần giữ khoảng trắng đầu dòng.
  static String sanitizeText(
    String? raw, {
    int maxLength = 1000,
    bool preserveLeadingIndent = false,
  }) {
    if (raw == null) return '';
    var cleaned = raw.replaceAll(_controlChars, '');
    cleaned = preserveLeadingIndent ? cleaned.trimRight() : cleaned.trim();
    if (maxLength > 0 && cleaned.length > maxLength) {
      cleaned = cleaned.substring(0, maxLength);
    }
    return cleaned;
  }

  /// Parse số nguyên an toàn trong biên [min]..[max], chặn null/NaN.
  static int? parseSafeInt(dynamic raw, {int? min, int? max}) {
    if (raw == null) return null;
    final parsed = raw is int ? raw : int.tryParse(raw.toString().trim());
    if (parsed == null) return null;
    if (min != null && parsed < min) return min;
    if (max != null && parsed > max) return max;
    return parsed;
  }

  /// Parse số thực an toàn, chặn NaN/Infinity và kẹp biên [min]..[max].
  static double? parseSafeDouble(dynamic raw, {double? min, double? max}) {
    if (raw == null) return null;
    final normalized = raw is num
        ? raw.toDouble()
        : double.tryParse(raw.toString().trim().replaceAll(',', '.'));
    if (normalized == null || normalized.isNaN || normalized.isInfinite) {
      return null;
    }
    if (min != null && normalized < min) return min;
    if (max != null && normalized > max) return max;
    return normalized;
  }

  /// Phép chia an toàn chống chia cho 0 và không bao giờ trả NaN/Infinity.
  static double safeDivide(num numerator, num denominator, {double fallback = 0.0}) {
    if (denominator == 0 || denominator.isNaN || denominator.isInfinite) return fallback;
    if (numerator.isNaN || numerator.isInfinite) return fallback;
    final result = numerator / denominator;
    return (result.isNaN || result.isInfinite) ? fallback : result;
  }

  /// Làm tròn số học theo đơn vị nguyên nhỏ nhất (chống sai số dấu phẩy động IEEE-754).
  static double roundFixed(double value, {int decimals = 2}) {
    if (value.isNaN || value.isInfinite) return 0.0;
    int factor = 1;
    for (int i = 0; i < decimals; i++) {
      factor *= 10;
    }
    return (value * factor).round() / factor;
  }

  /// Chuẩn hóa ngày thuần (calendar date) sang YYYY-MM-DD không dịch múi giờ UTC+7.
  /// Tương thích ngược cả YYYY-MM-DD, YYYY/MM/DD và dd/MM/yyyy (hoặc dd-MM-yyyy).
  static String? normalizeCalendarDate(dynamic raw) {
    final dt = parseCalendarDate(raw);
    if (dt == null) return null;
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Phân tích ngày thuần (local DateTime y/m/d, không .toUtc() để tránh lệch ngày UTC+7).
  static DateTime? parseCalendarDate(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) {
      return DateTime(raw.year, raw.month, raw.day);
    }
    final text = raw.toString().trim();
    if (text.isEmpty) return null;
    final ymd = _ymdPattern.firstMatch(text);
    if (ymd != null) {
      final y = int.tryParse(ymd.group(1)!);
      final m = int.tryParse(ymd.group(2)!);
      final d = int.tryParse(ymd.group(3)!);
      if (y != null && m != null && d != null && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        final candidate = DateTime(y, m, d);
        if (candidate.year == y && candidate.month == m && candidate.day == d) {
          return candidate;
        }
      }
    }
    final dmy = _dmyPattern.firstMatch(text);
    if (dmy != null) {
      final d = int.tryParse(dmy.group(1)!);
      final m = int.tryParse(dmy.group(2)!);
      final y = int.tryParse(dmy.group(3)!);
      if (y != null && m != null && d != null && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        final candidate = DateTime(y, m, d);
        if (candidate.year == y && candidate.month == m && candidate.day == d) {
          return candidate;
        }
      }
    }
    return null;
  }

  /// Kiểm tra khoảng ngày thuần YYYY-MM-DD (không dịch UTC+7).
  static ApiResult<bool> validateCalendarDateRange(dynamic startRaw, dynamic endRaw) {
    final s = normalizeCalendarDate(startRaw);
    final e = normalizeCalendarDate(endRaw);
    if (s == null || e == null) {
      return ApiResult.failure('Định dạng ngày không hợp lệ (hỗ trợ YYYY-MM-DD hoặc dd/MM/yyyy).');
    }
    if (s.compareTo(e) > 0) {
      return ApiResult.failure('Ngày bắt đầu ($s) không được lớn hơn ngày kết thúc ($e).');
    }
    return ApiResult.success(true);
  }

  /// Chuyển đổi mốc thời gian đồng bộ sang ISO-8601 UTC (chỉ dùng cho sync timestamp).
  static String toIsoUtc(DateTime dt) => dt.toUtc().toIso8601String();

  /// Bộ phân tích ngày tháng tương thích ngược (ISO-8601, timestamp ms, dd/MM/yyyy).
  static DateTime? parseDateCompat(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw.toUtc();
    if (raw is int) {
      if (raw <= 0) return null;
      return DateTime.fromMillisecondsSinceEpoch(raw, isUtc: true);
    }
    final text = raw.toString().trim();
    if (text.isEmpty) return null;
    final iso = DateTime.tryParse(text);
    if (iso != null) return iso.toUtc();
    final dmy = _dmyPattern.firstMatch(text);
    if (dmy != null) {
      final d = int.tryParse(dmy.group(1)!);
      final m = int.tryParse(dmy.group(2)!);
      final y = int.tryParse(dmy.group(3)!);
      if (d != null && m != null && y != null && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return DateTime.utc(y, m, d);
      }
    }
    return null;
  }

  /// Kiểm tra khoảng ngày hợp lệ (chặn ngày bắt đầu lớn hơn ngày kết thúc).
  static ApiResult<bool> validateDateRange(DateTime? start, DateTime? end) {
    if (start == null || end == null) {
      return ApiResult.failure('Thiếu ngày bắt đầu hoặc ngày kết thúc.');
    }
    if (start.toUtc().isAfter(end.toUtc())) {
      return ApiResult.failure('Ngày bắt đầu không được lớn hơn ngày kết thúc.');
    }
    return ApiResult.success(true);
  }

  /// Kiểm tra dung lượng & định dạng tệp trước khi đọc/tải lên để chống crash.
  static ApiResult<bool> validateFile({
    required int sizeBytes,
    required String fileName,
    int maxBytes = 25 * 1024 * 1024,
    Set<String>? allowedExtensions,
  }) {
    if (sizeBytes < 0 || sizeBytes > maxBytes) {
      final maxMb = roundFixed(maxBytes / (1024 * 1024), decimals: 1);
      return ApiResult.failure('Dung lượng tệp vượt quá giới hạn ${maxMb}MB.');
    }
    if (allowedExtensions != null && allowedExtensions.isNotEmpty) {
      final dot = fileName.lastIndexOf('.');
      final ext = dot >= 0 ? fileName.substring(dot + 1).toLowerCase().trim() : '';
      if (!allowedExtensions.contains(ext)) {
        return ApiResult.failure('Định dạng tệp .$ext chưa được hỗ trợ.');
      }
    }
    return ApiResult.success(true);
  }

  /// Ép chuẩn payload bất kỳ (null, "", {}) về List an toàn, chống TypeError.
  static List<dynamic> safeList(dynamic raw) {
    if (raw is List) return raw;
    return const [];
  }

  /// Ép chuẩn payload bất kỳ (null, "", {}) về List<Map<String, dynamic>> an toàn.
  static List<Map<String, dynamic>> safeMapList(dynamic raw) {
    if (raw is! List) return <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  /// Ép chuẩn Map an toàn (trả {} nếu null, "", List hoặc kiểu lạ).
  static Map<String, dynamic> safeMap(dynamic raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  /// Ép chuẩn chuỗi an toàn (chặn null, "null", "undefined", "NaN").
  static String safeString(dynamic raw, {String fallback = ''}) {
    if (raw == null || raw is Map || raw is List) return fallback;
    final s = raw.toString().trim();
    if (s.isEmpty || s == 'null' || s == 'undefined' || s == 'NaN') {
      return fallback;
    }
    return s;
  }

  /// Đọc JSON cache cục bộ có bọc try/catch; nếu file/key hỏng thì tự xóa và trả null để tải lại mạng.
  static Future<T?> readJsonCacheSafe<T>({
    required Future<String?> Function() reader,
    required Future<void> Function() onCorruptDelete,
    required T Function(dynamic decoded) parser,
  }) async {
    try {
      final raw = await reader();
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      return parser(decoded);
    } catch (_) {
      try {
        await onCorruptDelete();
      } catch (_) {}
      return null;
    }
  }
}
