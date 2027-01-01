import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'offline_cache_service.dart';

class GradeStudentRow {
  static const int maxTxCols = 6;

  String hoTen;
  String ngaySinh; // định dạng dd/MM/yyyy
  List<String> tx; // tối đa 6 cột ĐĐGtx (hiển thị mặc định theo TT 22/2021)
  String gk;
  String ck;
  String diemThiLai;
  String nhanXet;
  String ghiChuTam;
  String aiDetail;

  GradeStudentRow({
    required this.hoTen,
    String ngaySinh = '',
    List<String>? tx,
    this.gk = '',
    this.ck = '',
    this.diemThiLai = '',
    this.nhanXet = '',
    this.ghiChuTam = '',
    this.aiDetail = '',
  })  : ngaySinh = formatDob(ngaySinh),
        tx = List<String>.from(tx ?? List<String>.filled(maxTxCols, '')) {
    while (this.tx.length < maxTxCols) {
      this.tx.add('');
    }
    if (this.tx.length > maxTxCols) {
      this.tx = this.tx.sublist(0, maxTxCols);
    }
  }

  /// Chuẩn hóa ngày sinh về định dạng dd/MM/yyyy (ngày/tháng/năm)
  static String formatDob(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    // yyyy-MM-dd hoặc yyyy/MM/dd (kèm giờ nếu có)
    final iso = RegExp(r'^(\d{4})[/-](\d{1,2})[/-](\d{1,2})').firstMatch(s);
    if (iso != null) {
      final y = iso.group(1)!;
      final m = iso.group(2)!.padLeft(2, '0');
      final d = iso.group(3)!.padLeft(2, '0');
      return '$d/$m/$y';
    }
    // d/M/yyyy, d-M-yyyy, d.M.yyyy
    final dmy = RegExp(r'^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})$').firstMatch(s);
    if (dmy != null) {
      final d = dmy.group(1)!.padLeft(2, '0');
      final m = dmy.group(2)!.padLeft(2, '0');
      final y = dmy.group(3)!;
      return '$d/$m/$y';
    }
    return s;
  }

  static double? parseScore(String raw) {
    final s = raw.trim().replaceAll(',', '.');
    if (s.isEmpty) return null;
    final v = double.tryParse(s);
    if (v == null || v < 0 || v > 10) return null;
    return v;
  }

  /// Làm tròn chuẩn 1 chữ số thập phân (half-up) theo Điều 9 TT 22/2021/TT-BGDĐT
  static double round1(double val) {
    return ((val * 10.0) + 1e-9).round() / 10.0;
  }

  int get filledTxCount {
    int c = 0;
    for (final s in tx) {
      if (s.trim().isNotEmpty) c++;
    }
    return c;
  }

  int get numericTxCount {
    int c = 0;
    for (final s in tx) {
      if (parseScore(s) != null) c++;
    }
    return c;
  }

  /// Đủ đầu điểm chính thức học kì theo TT 22/2021: >= minTx ĐĐGtx + ĐĐGgk + ĐĐGck
  bool hasCompleteSemesterScores({int minTx = 2, bool isCommentOnly = false}) {
    if (isCommentOnly) {
      return filledTxCount >= minTx &&
          gk.trim().isNotEmpty &&
          ck.trim().isNotEmpty;
    }
    return numericTxCount >= minTx &&
        parseScore(gk) != null &&
        parseScore(ck) != null;
  }

  /// Tính ĐTBmhk theo điểm b khoản 1 Điều 9 Thông tư 22/2021/TT-BGDĐT:
  /// ĐTBmhk = (TĐĐGtx + 2 * ĐĐGgk + 3 * ĐĐGck) / (Số ĐĐGtx + 5)
  /// Khi requireComplete = false (mặc định), vẫn tính tạm theo các cột đã nhập.
  double? computeDtb({bool requireComplete = false, int minTx = 2}) {
    double sum = 0;
    int txCount = 0;
    for (final s in tx) {
      final v = parseScore(s);
      if (v != null) {
        sum += v;
        txCount += 1;
      }
    }
    final vGk = parseScore(gk);
    final vCk = parseScore(ck);
    if (requireComplete) {
      if (txCount < minTx || vGk == null || vCk == null) return null;
      return round1((sum + vGk * 2.0 + vCk * 3.0) / (txCount + 5));
    }
    int weight = txCount;
    if (vGk != null) {
      sum += vGk * 2.0;
      weight += 2;
    }
    if (vCk != null) {
      sum += vCk * 3.0;
      weight += 3;
    }
    if (weight == 0) return null;
    return round1(sum / weight);
  }

  /// Tính ĐTBmcn (Cả năm) theo điểm b khoản 1 Điều 9 TT 22/2021/TT-BGDĐT:
  /// ĐTBmcn = (ĐTBmhkI + 2 * ĐTBmhkII) / 3 (làm tròn 1 chữ số thập phân)
  static double? computeYearlyDtb(double? hk1, double? hk2) {
    if (hk1 == null || hk2 == null) return null;
    return round1((hk1 + 2.0 * hk2) / 3.0);
  }

  /// Xếp loại môn nhận xét (Đ / CĐ) theo điểm a khoản 1 Điều 9 TT 22/2021/TT-BGDĐT:
  /// Đạt (Đ): có đủ số lần kiểm tra, đánh giá (>= minTx + GK + CK) và tất cả đều Đ.
  String computeCommentRating({bool requireComplete = false, int minTx = 2}) {
    final all = [...tx, gk, ck]
        .map((e) => e.trim().toUpperCase())
        .where((e) => e.isNotEmpty)
        .toList();
    if (all.isEmpty) return '';
    if (all.any((e) => e == 'CĐ' || e == 'CD' || e == 'KĐ' || e == 'CHƯA ĐẠT')) {
      return 'CĐ';
    }
    if (requireComplete &&
        !hasCompleteSemesterScores(minTx: minTx, isCommentOnly: true)) {
      return '';
    }
    return 'Đ';
  }

  /// Kết quả cả năm môn nhận xét theo TT 22/2021: lấy theo kết quả Học kì II
  static String computeYearlyCommentRating(String hk2Rating) {
    final r = hk2Rating.trim().toUpperCase();
    if (r == 'Đ' || r == 'CĐ') return r;
    return '';
  }

  int countFilledCells() {
    int c = 0;
    for (final s in tx) {
      if (s.trim().isNotEmpty) c++;
    }
    if (gk.trim().isNotEmpty) c++;
    if (ck.trim().isNotEmpty) c++;
    if (diemThiLai.trim().isNotEmpty) c++;
    if (nhanXet.trim().isNotEmpty) c++;
    return c;
  }

  String get givenName {
    final parts = hoTen.trim().split(RegExp(r'\s+'));
    return parts.isNotEmpty ? parts.last : hoTen.trim();
  }

  Map<String, dynamic> toJson() => {
        'hoTen': hoTen,
        'ngaySinh': ngaySinh,
        'tx': tx,
        'gk': gk,
        'ck': ck,
        'diemThiLai': diemThiLai,
        'nhanXet': nhanXet,
        'ghiChuTam': ghiChuTam,
        'aiDetail': aiDetail,
      };

  factory GradeStudentRow.fromJson(Map<String, dynamic> m) {
    final txRaw = m['tx'];
    final txList = txRaw is List
        ? txRaw.map((e) => (e ?? '').toString()).toList()
        : <String>['', '', '', ''];
    return GradeStudentRow(
      hoTen: (m['hoTen'] ?? '').toString(),
      ngaySinh: (m['ngaySinh'] ?? '').toString(),
      tx: txList,
      gk: (m['gk'] ?? '').toString(),
      ck: (m['ck'] ?? '').toString(),
      diemThiLai: (m['diemThiLai'] ?? '').toString(),
      nhanXet: (m['nhanXet'] ?? '').toString(),
      ghiChuTam: (m['ghiChuTam'] ?? '').toString(),
      aiDetail: (m['aiDetail'] ?? '').toString(),
    );
  }
}

class GradebookSheet {
  final String className;
  final String subjectName;
  final String semester; // 'HK1' | 'HK2'
  bool isCommentOnly;
  List<GradeStudentRow> rows;
  String updatedAt;
  String lastSyncedAt;
  String rubricText;
  String rubricFileName;
  String rubricFileMime;
  String rubricFileBase64;
  String omrAnswerKey;
  int omrQuestionCount;
  int revision;

  GradebookSheet({
    required this.className,
    required this.subjectName,
    required this.semester,
    this.isCommentOnly = false,
    List<GradeStudentRow>? rows,
    this.updatedAt = '',
    this.lastSyncedAt = '',
    this.rubricText = '',
    this.rubricFileName = '',
    this.rubricFileMime = '',
    this.rubricFileBase64 = '',
    this.omrAnswerKey = '',
    this.omrQuestionCount = 20,
    this.revision = 0,
  }) : rows = rows ?? <GradeStudentRow>[];

  String get storageKey =>
      '${className.trim()}_${subjectName.trim()}_${semester.trim()}';

  bool get hasRubric =>
      rubricText.trim().isNotEmpty || rubricFileBase64.trim().isNotEmpty;

  int get totalFilledCells =>
      rows.fold<int>(0, (acc, r) => acc + r.countFilledCells());

  Map<String, dynamic> toJson() => {
        'className': className,
        'subjectName': subjectName,
        'semester': semester,
        'isCommentOnly': isCommentOnly,
        'rows': rows.map((r) => r.toJson()).toList(),
        'updatedAt': updatedAt,
        'lastSyncedAt': lastSyncedAt,
        'rubricText': rubricText,
        'rubricFileName': rubricFileName,
        'rubricFileMime': rubricFileMime,
        'rubricFileBase64': rubricFileBase64,
        'omrAnswerKey': omrAnswerKey,
        'omrQuestionCount': omrQuestionCount,
        'revision': revision,
      };

  factory GradebookSheet.fromJson(Map<String, dynamic> m) {
    final rawRows = m['rows'];
    final parsedRows = rawRows is List
        ? rawRows
            .whereType<Map>()
            .map((e) => GradeStudentRow.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <GradeStudentRow>[];
    return GradebookSheet(
      className: (m['className'] ?? '').toString(),
      subjectName: (m['subjectName'] ?? '').toString(),
      semester: (m['semester'] ?? 'HK1').toString(),
      isCommentOnly: m['isCommentOnly'] == true,
      rows: parsedRows,
      updatedAt: (m['updatedAt'] ?? '').toString(),
      lastSyncedAt: (m['lastSyncedAt'] ?? '').toString(),
      rubricText: (m['rubricText'] ?? '').toString(),
      rubricFileName: (m['rubricFileName'] ?? '').toString(),
      rubricFileMime: (m['rubricFileMime'] ?? '').toString(),
      rubricFileBase64: (m['rubricFileBase64'] ?? '').toString(),
      omrAnswerKey: (m['omrAnswerKey'] ?? '').toString(),
      omrQuestionCount: ((m['omrQuestionCount'] as num?)?.toInt() == 40) ? 40 : 20,
    );
  }
}

class SubjectCommentRule {
  String xuatSac; // >= 8.5
  String kha; // 6.5 - 8.4
  String dat; // 5.0 - 6.4
  String chuaDat; // < 5.0
  String monDat; // Đ
  String monChuaDat; // CĐ

  SubjectCommentRule({
    required this.xuatSac,
    required this.kha,
    required this.dat,
    required this.chuaDat,
    required this.monDat,
    required this.monChuaDat,
  });

  Map<String, dynamic> toJson() => {
        'xuatSac': xuatSac,
        'kha': kha,
        'dat': dat,
        'chuaDat': chuaDat,
        'monDat': monDat,
        'monChuaDat': monChuaDat,
      };

  factory SubjectCommentRule.fromJson(Map<String, dynamic> m) =>
      SubjectCommentRule(
        xuatSac: (m['xuatSac'] ?? '').toString(),
        kha: (m['kha'] ?? '').toString(),
        dat: (m['dat'] ?? '').toString(),
        chuaDat: (m['chuaDat'] ?? '').toString(),
        monDat: (m['monDat'] ?? '').toString(),
        monChuaDat: (m['monChuaDat'] ?? '').toString(),
      );
}

class AiQuestionScore {
  final String cau;
  final String diemDat;
  final String diemToiDa;
  final String nhanXet;

  const AiQuestionScore({
    required this.cau,
    required this.diemDat,
    required this.diemToiDa,
    required this.nhanXet,
  });
}

class AiGradingResult {
  final double? totalScore;
  final double maxScore;
  final List<AiQuestionScore> questions;
  final String nhanXetNgan;
  final String loiSaiChinh;
  final String modelUsed;
  final String recognizedText;
  final double avgConfidence;

  const AiGradingResult({
    required this.totalScore,
    this.maxScore = 10.0,
    required this.questions,
    required this.nhanXetNgan,
    required this.loiSaiChinh,
    this.modelUsed = '',
    this.recognizedText = '',
    this.avgConfidence = 1.0,
  });
}


class TeachingAssignmentConfig {
  final List<String> subjects;
  final List<String> classes;
  final Map<String, List<String>> subjectClasses;

  const TeachingAssignmentConfig({
    this.subjects = const [],
    this.classes = const [],
    this.subjectClasses = const {},
  });

  bool get hasSubjects => subjects.isNotEmpty;
  bool get hasClasses =>
      classes.isNotEmpty || subjectClasses.values.any((l) => l.isNotEmpty);
  bool get isConfigured => hasSubjects || hasClasses;

  /// Danh sách lớp gắn riêng với một môn cụ thể.
  List<String> classesForSubject(String subject) {
    final key = subject.trim();
    if (subjectClasses.isNotEmpty) {
      final exact = subjectClasses[key];
      if (exact != null) return exact;
      final normKey = key.toLowerCase();
      for (final e in subjectClasses.entries) {
        if (e.key.trim().toLowerCase() == normKey) {
          return e.value;
        }
      }
      return const [];
    }
    return classes;
  }

  bool hasClassesForSubject(String subject) =>
      classesForSubject(subject).isNotEmpty;

  int get totalPairs {
    if (subjectClasses.isNotEmpty) {
      return subjectClasses.values.fold<int>(0, (acc, v) => acc + v.length);
    }
    return classes.length;
  }

  String summaryText() {
    if (!isConfigured) {
      return 'Chưa tích chọn — hiện đang mở tất cả môn & lớp';
    }
    if (subjectClasses.isNotEmpty) {
      final pairs = totalPairs;
      final subCount = subjects.length;
      if (pairs > 0) {
        return '$subCount môn • $pairs lớp-môn';
      }
      return '$subCount môn • Tất cả lớp';
    }
    return '${hasSubjects ? '${subjects.length} môn' : 'Tất cả môn'} • ${hasClasses ? '${classes.length} lớp' : 'Tất cả lớp'}';
  }

  TeachingAssignmentConfig copyWith({
    List<String>? subjects,
    List<String>? classes,
    Map<String, List<String>>? subjectClasses,
  }) =>
      TeachingAssignmentConfig(
        subjects: subjects ?? this.subjects,
        classes: classes ?? this.classes,
        subjectClasses: subjectClasses ?? this.subjectClasses,
      );
}

class GradeClassificationStats {
  final String label;
  final String subtitle;
  final bool isCommentOnly;
  final int totalStudents;
  final int tot;
  final int kha;
  final int dat;
  final int chuaDat;
  final int chuaCo;
  final List<String> totNames;
  final List<String> khaNames;
  final List<String> datNames;
  final List<String> chuaDatNames;
  final List<String> chuaCoNames;

  const GradeClassificationStats({
    required this.label,
    this.subtitle = '',
    this.isCommentOnly = false,
    this.totalStudents = 0,
    this.tot = 0,
    this.kha = 0,
    this.dat = 0,
    this.chuaDat = 0,
    this.chuaCo = 0,
    this.totNames = const [],
    this.khaNames = const [],
    this.datNames = const [],
    this.chuaDatNames = const [],
    this.chuaCoNames = const [],
  });

  int get evaluatedCount =>
      isCommentOnly ? (dat + chuaDat) : (tot + kha + dat + chuaDat);

  int get passCount => isCommentOnly ? dat : (tot + kha + dat);

  double pctOfEvaluated(int count) =>
      evaluatedCount <= 0 ? 0.0 : (count * 100.0 / evaluatedCount);

  double get totPct => pctOfEvaluated(tot);
  double get khaPct => pctOfEvaluated(kha);
  double get datPct => pctOfEvaluated(dat);
  double get chuaDatPct => pctOfEvaluated(chuaDat);
  double get passPct => pctOfEvaluated(passCount);

  static GradeClassificationStats merge({
    required String label,
    required List<GradeClassificationStats> items,
    String subtitle = '',
  }) {
    if (items.isEmpty) {
      return GradeClassificationStats(label: label, subtitle: subtitle);
    }
    final commentOnly = items.every((e) => e.isCommentOnly);
    int total = 0, tot = 0, kha = 0, dat = 0, cd = 0, cc = 0;
    for (final it in items) {
      total += it.totalStudents;
      tot += it.tot;
      kha += it.kha;
      dat += it.dat;
      cd += it.chuaDat;
      cc += it.chuaCo;
    }
    return GradeClassificationStats(
      label: label,
      subtitle: subtitle,
      isCommentOnly: commentOnly,
      totalStudents: total,
      tot: tot,
      kha: kha,
      dat: dat,
      chuaDat: cd,
      chuaCo: cc,
    );
  }
}

class GradeBlockStats {
  final String gradeLabel;
  final int gradeOrder;
  final GradeClassificationStats summary;
  final List<GradeClassificationStats> classStats;

  const GradeBlockStats({
    required this.gradeLabel,
    required this.gradeOrder,
    required this.summary,
    required this.classStats,
  });
}

class TeacherGradebookService {
  TeacherGradebookService._();
  static final TeacherGradebookService instance = TeacherGradebookService._();

  static const String _sheetsPrefix = 'teacher_gradebook_sheet_v1_';
  static const String _rulesPrefix = 'teacher_gradebook_rule_v1_';
  static const String _apiKeyPref = 'teacher_gradebook_gemini_api_key';
  static const String _teachingSubjectsPref =
      'teacher_gradebook_teaching_subjects_v1';
  static const String _teachingClassesPref =
      'teacher_gradebook_teaching_classes_v1';
  static const String _teachingSubjectClassesPref =
      'teacher_gradebook_teaching_subject_classes_v2';

  static const List<String> defaultSubjects = [
    'Tin học',
    'Toán',
    'Ngữ văn',
    'Tiếng Anh',
    'Khoa học tự nhiên',
    'Lịch sử và Địa lí',
    'GDCD',
    'Công nghệ',
    'Giáo dục thể chất',
    'Nghệ thuật',
    'HĐTN, HN',
    'Nội dung GDĐP',
  ];

  static bool isDefaultCommentOnlySubject(String subject) {
    final s = subject.toLowerCase();
    return s.contains('thể chất') ||
        s.contains('nghệ thuật') ||
        s.contains('hđtn') ||
        s.contains('gdđp') ||
        s.contains('âm nhạc') ||
        s.contains('mĩ thuật') ||
        s.contains('mỹ thuật');
  }

  /// Số ĐĐGtx tối thiểu mỗi học kì theo khoản 2 Điều 6 Thông tư 22/2021/TT-BGDĐT:
  /// - Môn <= 35 tiết/năm: 2 ĐĐGtx (Tin học, Công nghệ, GDCD, GDĐP, Nghệ thuật...)
  /// - Môn > 35 đến 70 tiết/năm: 3 ĐĐGtx (GDTC, HĐTN...)
  /// - Môn > 70 tiết/năm: 4 ĐĐGtx (Toán, Ngữ văn, Tiếng Anh, KHTN, LS&ĐL...)
  /// Số lượng ĐĐGtx tối thiểu mỗi học kì theo Khoản 2 Điều 6 Thông tư 22/2021/TT-BGDĐT:
  /// - Môn đánh giá bằng nhận xét (GDTC, Nghệ thuật, Âm nhạc, Mĩ thuật, GDĐP, HĐTN-HN): 02 ĐĐGtx.
  /// - Môn tính điểm có 35 tiết/năm (Tin học, Công nghệ THCS, GDCD): 02 ĐĐGtx.
  /// - Môn tính điểm có >35 đến 70 tiết/năm (Lí, Hóa, Sinh, Sử/Địa tách riêng, GDKT&PL, GDQP): 03 ĐĐGtx.
  /// - Môn tính điểm có >70 tiết/năm (Toán, Ngữ văn, Ngoại ngữ, KHTN, Lịch sử & Địa lí tích hợp): 04 ĐĐGtx.
  static int minTxForSubject(String subject) {
    final s = subject.toLowerCase().trim();
    // 1. Môn đánh giá bằng nhận xét -> 2 ĐĐGtx (điểm a khoản 2 Điều 6 TT 22/2021)
    if (s.contains('thể chất') ||
        s.contains('thể dục') ||
        s.contains('gdtc') ||
        s.contains('nghệ thuật') ||
        s.contains('âm nhạc') ||
        s.contains('mĩ thuật') ||
        s.contains('mỹ thuật') ||
        s.contains('địa phương') ||
        s.contains('gdđp') ||
        s.contains('hđtn') ||
        s.contains('trải nghiệm')) {
      return 2;
    }
    // 2. Môn >70 tiết/năm -> 4 ĐĐGtx
    final isIntegratedHistoryGeo =
        (s.contains('lịch sử') || s.contains('sử')) &&
        (s.contains('địa lí') || s.contains('địa lý') || s.contains('địa'));
    if (s.contains('toán') ||
        s.contains('ngữ văn') ||
        s == 'văn' ||
        s.contains('tiếng anh') ||
        s.contains('ngoại ngữ') ||
        s.contains('khoa học tự nhiên') ||
        s.contains('khtn') ||
        isIntegratedHistoryGeo) {
      return 4;
    }
    // 3. Môn >35 đến 70 tiết/năm -> 3 ĐĐGtx
    if (s.contains('vật lí') ||
        s.contains('vật lý') ||
        s.contains('hóa học') ||
        s.contains('hoá học') ||
        s.contains('sinh học') ||
        s.contains('lịch sử') ||
        s.contains('địa lí') ||
        s.contains('địa lý') ||
        s.contains('kinh tế') ||
        s.contains('gdkt') ||
        s.contains('quốc phòng') ||
        s.contains('gdqp')) {
      return 3;
    }
    // 4. Môn 35 tiết/năm (Tin học, Công nghệ THCS, GDCD...) -> 2 ĐĐGtx
    return 2;
  }

  /// Mức đánh giá kết quả môn học theo khoản 2 Điều 9 TT 22/2021/TT-BGDĐT
  static String levelLabelForDtb(double? dtb) {
    if (dtb == null) return '';
    if (dtb >= 8.0) return 'Tốt';
    if (dtb >= 6.5) return 'Khá';
    if (dtb >= 5.0) return 'Đạt';
    return 'Chưa đạt';
  }

  static SubjectCommentRule defaultRuleForSubject(String subject) {
    final s = subject.toLowerCase();
    if (s.contains('tin học')) {
      return SubjectCommentRule(
        xuatSac:
            'Nắm vững kiến thức Tin học, thực hành nhanh và chính xác; Tư duy logic tốt, hoàn thành xuất sắc bài thực hành trên máy; Chủ động sáng tạo, vận dụng tốt kỹ năng Tin học vào bài làm.',
        kha:
            'Hiểu bài tốt, thao tác thực hành khá thành thạo; Có ý thức học tập tốt, bài thực hành đạt chất lượng khá; Nắm được kiến thức trọng tâm, cần rèn thêm tốc độ xử lý bài tập.',
        dat:
            'Nắm được kiến thức cơ bản, hoàn thành yêu cầu thực hành tối thiểu; Có cố gắng trong giờ học, cần luyện tập thêm các thao tác cơ bản; Đạt yêu cầu môn học, cần chú ý nghe giảng và ôn bài đều hơn.',
        chuaDat:
            'Chưa nắm chắc kiến thức cơ bản, thao tác thực hành còn lúng túng; Cần tăng cường ôn tập lý thuyết và thực hành thêm với sự hướng dẫn của giáo viên.',
        monDat:
            'Hoàn thành tốt nội dung học tập, tích cực thực hành; Đạt yêu cầu môn học, có ý thức hợp tác trong giờ học.',
        monChuaDat:
            'Chưa hoàn thành yêu cầu bài học, cần chú ý hơn trong giờ thực hành.',
      );
    }
    if (s.contains('toán')) {
      return SubjectCommentRule(
        xuatSac:
            'Tư duy Toán học sắc bén, trình bày bài giải chặt chẽ, chính xác; Nắm vững kiến thức và vận dụng linh hoạt vào bài toán nâng cao.',
        kha:
            'Hiểu bài khá tốt, tính toán cẩn thận và trình bày rõ ràng; Nắm chắc dạng bài cơ bản, cần rèn thêm bài tập vận dụng cao.',
        dat:
            'Nắm được kiến thức cơ bản, giải được các bài tập ở mức độ nhận biết; Cần rèn thêm kỹ năng tính toán và trình bày lời giải cẩn thận hơn.',
        chuaDat:
            'Hổng kiến thức cơ bản, kỹ năng tính toán còn nhiều sai sót; Cần ôn lại công thức trọng tâm và làm thêm bài tập cơ bản.',
        monDat: 'Hoàn thành yêu cầu học tập môn Toán.',
        monChuaDat: 'Chưa hoàn thành yêu cầu học tập, cần cố gắng nhiều hơn.',
      );
    }
    if (s.contains('văn')) {
      return SubjectCommentRule(
        xuatSac:
            'Cảm thụ văn học sâu sắc, diễn đạt mạch lạc, giàu cảm xúc; Bài viết sáng tạo, lập luận chặt chẽ, chữ viết sạch đẹp.',
        kha:
            'Nắm tốt nội dung tác phẩm, diễn đạt tương đối trôi chảy; Biết cách lập luận và trình bày bài viết rõ ràng, mạch lạc.',
        dat:
            'Hiểu được nội dung cơ bản của bài học, bài viết đủ ý chính; Cần rèn thêm cách dùng từ, diễn đạt và mở rộng vốn từ.',
        chuaDat:
            'Kỹ năng đọc hiểu và viết đoạn văn còn hạn chế; Cần đọc kỹ văn bản và luyện viết câu đúng ngữ pháp hơn.',
        monDat: 'Hoàn thành nhiệm vụ học tập, có tiến bộ trong diễn đạt.',
        monChuaDat: 'Cần rèn luyện thêm kỹ năng đọc hiểu và viết bài.',
      );
    }
    if (s.contains('anh')) {
      return SubjectCommentRule(
        xuatSac:
            'Vốn từ vựng và ngữ pháp tốt, kỹ năng nghe nói đọc viết đồng đều; Tích cực giao tiếp tiếng Anh, đạt kết quả xuất sắc.',
        kha:
            'Nắm khá chắc ngữ pháp cơ bản, phát âm tương đối rõ ràng; Hoàn thành tốt bài tập, cần luyện thêm kỹ năng nghe và nói.',
        dat:
            'Nắm được từ vựng và cấu trúc câu cơ bản; Cần chăm chỉ học từ mới và luyện đọc thêm ở nhà.',
        chuaDat:
            'Vốn từ vựng và ngữ pháp còn yếu, chưa tự tin làm bài; Cần ôn tập lại các cấu trúc cơ bản hằng ngày.',
        monDat: 'Hoàn thành yêu cầu học tập môn Tiếng Anh.',
        monChuaDat: 'Cần ôn tập thêm từ vựng và mẫu câu cơ bản.',
      );
    }
    return SubjectCommentRule(
      xuatSac:
          'Nắm vững kiến thức, vận dụng linh hoạt và hoàn thành xuất sắc nhiệm vụ học tập; Chăm chỉ, tích cực phát biểu và đạt kết quả rất tốt.',
      kha:
          'Hiểu bài khá tốt, có ý thức tự giác và hoàn thành tốt các bài kiểm tra; Tiếp thu bài nhanh, cần phát huy thêm tinh thần chủ động.',
      dat:
          'Nắm được kiến thức cơ bản, hoàn thành yêu cầu môn học; Có cố gắng trong học tập, cần ôn bài đều đặn hơn để nâng cao kết quả.',
      chuaDat:
          'Chưa nắm chắc kiến thức trọng tâm, kết quả kiểm tra còn thấp; Cần tập trung nghe giảng và ôn tập thêm các nội dung cơ bản.',
      monDat:
          'Tích cực tham gia hoạt động học tập, hoàn thành tốt yêu cầu môn học; Có ý thức rèn luyện tốt, đạt yêu cầu chương trình.',
      monChuaDat:
          'Chưa tích cực tham gia hoạt động, cần cố gắng hoàn thành nhiệm vụ học tập.',
    );
  }

  Future<GradebookSheet> loadSheet({
    required String className,
    required String subjectName,
    required String semester,
    required List<StudentEntry> cachedStudents,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final key =
        '$_sheetsPrefix${className.trim()}_${subjectName.trim()}_${semester.trim()}';
    final raw = prefs.getString(key);
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final sheet =
              GradebookSheet.fromJson(Map<String, dynamic>.from(decoded));
          final dobListByLower = <String, List<String>>{};
          final dobListByNorm = <String, List<String>>{};
          for (final s in cachedStudents) {
            final dob = GradeStudentRow.formatDob(s.ngaySinh);
            final low = s.hoTen.trim().toLowerCase();
            final norm = OfflineCacheService.normalizeVn(s.hoTen).trim();
            if (low.isNotEmpty) {
              dobListByLower.putIfAbsent(low, () => <String>[]).add(dob);
            }
            if (norm.isNotEmpty) {
              dobListByNorm.putIfAbsent(norm, () => <String>[]).add(dob);
            }
          }
          if (sheet.rows.isEmpty && cachedStudents.isNotEmpty) {
            sheet.rows = cachedStudents
                .map((s) => GradeStudentRow(
                      hoTen: s.hoTen,
                      ngaySinh: s.ngaySinh,
                    ))
                .toList();
          } else if (cachedStudents.isNotEmpty) {
            // Phát hiện nhóm HS trùng tên bị lỗi ghi đè ngày sinh giống hệt nhau từ bản cũ để tự động sửa lại
            final savedDobsByNorm = <String, List<String>>{};
            for (final r in sheet.rows) {
              final norm = OfflineCacheService.normalizeVn(r.hoTen).trim();
              if (norm.isNotEmpty) {
                savedDobsByNorm
                    .putIfAbsent(norm, () => <String>[])
                    .add(GradeStudentRow.formatDob(r.ngaySinh));
              }
            }
            final repairDupNorms = <String>{};
            for (final entry in savedDobsByNorm.entries) {
              if (entry.value.length > 1) {
                final cachedDobs = dobListByNorm[entry.key] ?? const <String>[];
                final cachedDistinct =
                    cachedDobs.where((d) => d.isNotEmpty).toSet();
                final savedDistinct =
                    entry.value.where((d) => d.isNotEmpty).toSet();
                if (cachedDistinct.length > 1 && savedDistinct.length <= 1) {
                  repairDupNorms.add(entry.key);
                }
              }
            }

            final occByLower = <String, int>{};
            final occByNorm = <String, int>{};
            for (final r in sheet.rows) {
              final low = r.hoTen.trim().toLowerCase();
              final norm = OfflineCacheService.normalizeVn(r.hoTen).trim();
              final occLow = occByLower[low] ?? 0;
              occByLower[low] = occLow + 1;
              final occNorm = occByNorm[norm] ?? 0;
              occByNorm[norm] = occNorm + 1;

              String pickDob(List<String>? list, int occ) {
                if (list == null || list.isEmpty) return '';
                if (occ < list.length && list[occ].isNotEmpty) return list[occ];
                return '';
              }

              final matchedDob = pickDob(dobListByLower[low], occLow).isNotEmpty
                  ? pickDob(dobListByLower[low], occLow)
                  : pickDob(dobListByNorm[norm], occNorm);

              if (r.ngaySinh.trim().isEmpty || repairDupNorms.contains(norm)) {
                if (matchedDob.isNotEmpty) {
                  r.ngaySinh = matchedDob;
                } else {
                  r.ngaySinh = GradeStudentRow.formatDob(r.ngaySinh);
                }
              } else {
                r.ngaySinh = GradeStudentRow.formatDob(r.ngaySinh);
              }
            }
          } else {
            for (final r in sheet.rows) {
              if (r.ngaySinh.trim().isNotEmpty) {
                r.ngaySinh = GradeStudentRow.formatDob(r.ngaySinh);
              }
            }
          }
          return sheet;
        }
      } catch (_) {}
    }
    return GradebookSheet(
      className: className.trim(),
      subjectName: subjectName.trim(),
      semester: semester.trim(),
      isCommentOnly: isDefaultCommentOnlySubject(subjectName),
      rows: cachedStudents
          .map((s) => GradeStudentRow(
                hoTen: s.hoTen,
                ngaySinh: s.ngaySinh,
              ))
          .toList(),
    );
  }

  Future<void> saveSheet(GradebookSheet sheet) async {
    sheet.revision += 1;
    sheet.updatedAt = _nowLabel();
    final prefs = await SharedPreferences.getInstance();
    final key = '$_sheetsPrefix${sheet.storageKey}';
    await prefs.setString(key, jsonEncode(sheet.toJson()));
  }

  /// Đọc toàn bộ sổ điểm đã đồng bộ/lưu cục bộ (dùng cho Phổ điểm & Cảnh báo HS yếu GVBM)
  Future<List<GradebookSheet>> loadAllSavedSheets({String? semester}) async {
    final prefs = await SharedPreferences.getInstance();
    final out = <GradebookSheet>[];
    final targetSem = semester?.trim().toUpperCase();
    for (final k in prefs.getKeys()) {
      if (!k.startsWith(_sheetsPrefix)) continue;
      final raw = prefs.getString(k);
      if (raw == null || raw.trim().isEmpty) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map) continue;
        final sheet = GradebookSheet.fromJson(Map<String, dynamic>.from(decoded));
        if (sheet.rows.isEmpty) continue;
        if (targetSem != null &&
            targetSem.isNotEmpty &&
            sheet.semester.trim().toUpperCase() != targetSem) {
          continue;
        }
        out.add(sheet);
      } catch (_) {}
    }
    out.sort((a, b) {
      final c = a.className.compareTo(b.className);
      if (c != 0) return c;
      return a.subjectName.compareTo(b.subjectName);
    });
    return out;
  }

  Future<SubjectCommentRule> loadRule(String subjectName) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_rulesPrefix${subjectName.trim()}';
    final raw = prefs.getString(key);
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return SubjectCommentRule.fromJson(
              Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }
    return defaultRuleForSubject(subjectName);
  }

  Future<void> saveRule(String subjectName, SubjectCommentRule rule) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_rulesPrefix${subjectName.trim()}';
    await prefs.setString(key, jsonEncode(rule.toJson()));
  }

  String generateCommentForRow({
    required GradeStudentRow row,
    required SubjectCommentRule rule,
    required bool isCommentOnly,
    required int rowIndex,
    double? overrideDtb,
    String? overrideRating,
  }) {
    String pool = '';
    String dtbStr = '';
    if (isCommentOnly) {
      final rating = (overrideRating != null && overrideRating.isNotEmpty)
          ? overrideRating
          : row.computeCommentRating();
      if (rating.isEmpty) return '';
      pool = rating == 'CĐ' ? rule.monChuaDat : rule.monDat;
      dtbStr = rating;
    } else {
      final dtb = overrideDtb ?? row.computeDtb();
      if (dtb == null) return '';
      dtbStr = dtb.toStringAsFixed(1);
      // Ngưỡng chuẩn Thông tư 22/2021/TT-BGDĐT: Tốt >= 8.0, Khá >= 6.5, Đạt >= 5.0, Chưa đạt < 5.0
      if (dtb >= 8.0) {
        pool = rule.xuatSac;
      } else if (dtb >= 6.5) {
        pool = rule.kha;
      } else if (dtb >= 5.0) {
        pool = rule.dat;
      } else {
        pool = rule.chuaDat;
      }
    }
    final variants = pool
        .split(';')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (variants.isEmpty) return '';
    final chosen = variants[rowIndex % variants.length];
    return chosen
        .replaceAll('{ten}', row.givenName)
        .replaceAll('{ho_ten}', row.hoTen.trim())
        .replaceAll('{dtb}', dtbStr);
  }

  Future<String> getGeminiApiKey() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(_apiKeyPref) ?? '').trim();
  }

  Future<void> saveGeminiApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_apiKeyPref, key.trim());
  }

  /// Chấm bài làm học sinh từ ảnh bài làm + file/nội dung Đáp án & Biểu điểm bằng Gemini Vision API.
  Future<AiGradingResult> gradeStudentExamWithGemini({
    required String apiKey,
    required String studentName,
    required String subjectName,
    required String rubricText,
    required String rubricFileBase64,
    required String rubricFileMime,
    required String examImageBase64,
    required String examImageMime,
  }) async {
    final cleanKey = apiKey.trim();
    if (cleanKey.isEmpty) {
      throw Exception('Chưa nhập Gemini API Key trong mục Đáp án & AI chấm.');
    }
    if (examImageBase64.trim().isEmpty) {
      throw Exception('Chưa có ảnh bài làm học sinh.');
    }

    final prompt = '''
Bạn là trợ lý chấm bài kiểm tra chuyên nghiệp cho giáo viên Việt Nam (môn $subjectName).
Học sinh: $studentName.

NHIỆM VỤ:
Đối chiếu ảnh bài làm của học sinh với ĐÁP ÁN & BIỂU ĐIỂM được cung cấp dưới đây.
Chấm điểm cẩn thận từng câu/ý theo đúng biểu điểm, ghi rõ lý do trừ điểm nếu sai hoặc thiếu ý.

${rubricText.trim().isNotEmpty ? '=== ĐÁP ÁN & BIỂU ĐIỂM ===\n${rubricText.trim()}\n' : '(Đáp án & biểu điểm nằm trong tệp đính kèm đầu tiên.)'}

CHỈ TRẢ VỀ JSON THUẦN (không markdown, không giải thích ngoài JSON) theo đúng cấu trúc:
{
  "totalScore": 8.5,
  "maxScore": 10.0,
  "questions": [
    {"cau": "Câu 1", "diemDat": "2.0", "diemToiDa": "2.0", "nhanXet": "Làm đúng hoàn toàn"}
  ],
  "loiSaiChinh": "Tóm tắt ngắn các lỗi sai chính nếu có (hoặc 'Không có lỗi đáng kể')",
  "nhanXetNgan": "1 câu nhận xét ngắn gọn, lịch sự (dưới 25 từ) để giáo viên nhập vào sổ điểm vnEdu"
}
''';

    final parts = <Map<String, dynamic>>[
      {'text': prompt},
    ];
    if (rubricFileBase64.trim().isNotEmpty && rubricFileMime.trim().isNotEmpty) {
      parts.add({
        'inline_data': {
          'mime_type': rubricFileMime.trim(),
          'data': rubricFileBase64.trim(),
        }
      });
    }
    parts.add({
      'inline_data': {
        'mime_type':
            examImageMime.trim().isNotEmpty ? examImageMime.trim() : 'image/jpeg',
        'data': examImageBase64.trim(),
      }
    });

    final body = jsonEncode({
      'contents': [
        {'parts': parts}
      ],
      'generationConfig': {
        'temperature': 0.1,
        'responseMimeType': 'application/json',
      },
    });

    const models = ['gemini-2.5-flash', 'gemini-2.0-flash'];
    String? lastError;
    for (final model in models) {
      final url = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${Uri.encodeQueryComponent(cleanKey)}',
      );
      try {
        final resp = await http
            .post(
              url,
              headers: {'Content-Type': 'application/json'},
              body: body,
            )
            .timeout(const Duration(seconds: 60));
        if (resp.statusCode != 200) {
          lastError = 'HTTP ${resp.statusCode} ($model): ${_shortErr(resp.body)}';
          continue;
        }
        final decoded = jsonDecode(resp.body);
        final candidates = decoded['candidates'];
        if (candidates is! List || candidates.isEmpty) {
          lastError = 'AI không trả về kết quả ($model).';
          continue;
        }
        final textOut =
            (candidates[0]['content']?['parts']?[0]?['text'] ?? '').toString();
        final parsed = _parseGradingJson(textOut, model);
        if (parsed != null) return parsed;
        lastError = 'Không đọc được JSON kết quả chấm từ $model.';
      } catch (e) {
        lastError = e.toString();
      }
    }
    throw Exception(lastError ?? 'Không gọi được Gemini API.');
  }

  AiGradingResult? _parseGradingJson(String raw, String model) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned.replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '');
      cleaned = cleaned.replaceFirst(RegExp(r'\s*```$'), '');
    }
    final start = cleaned.indexOf('{');
    final end = cleaned.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      final map = jsonDecode(cleaned.substring(start, end + 1));
      if (map is! Map) return null;
      final totalRaw = map['totalScore'];
      final totalScore = totalRaw is num
          ? double.parse(totalRaw.toDouble().toStringAsFixed(2))
          : double.tryParse((totalRaw ?? '').toString().replaceAll(',', '.'));
      final maxRaw = map['maxScore'];
      final maxScore = maxRaw is num ? maxRaw.toDouble() : 10.0;
      final qList = <AiQuestionScore>[];
      if (map['questions'] is List) {
        for (final item in (map['questions'] as List)) {
          if (item is Map) {
            qList.add(AiQuestionScore(
              cau: (item['cau'] ?? '').toString(),
              diemDat: (item['diemDat'] ?? '').toString(),
              diemToiDa: (item['diemToiDa'] ?? '').toString(),
              nhanXet: (item['nhanXet'] ?? '').toString(),
            ));
          }
        }
      }
      return AiGradingResult(
        totalScore: totalScore,
        maxScore: maxScore,
        questions: qList,
        nhanXetNgan: (map['nhanXetNgan'] ?? '').toString().trim(),
        loiSaiChinh: (map['loiSaiChinh'] ?? '').toString().trim(),
        modelUsed: model,
      );
    } catch (_) {
      return null;
    }
  }

  Future<String> exportExcelAndShare(GradebookSheet sheet, {int? txCols}) async {
    int txCount = (txCols ?? minTxForSubject(sheet.subjectName))
        .clamp(1, GradeStudentRow.maxTxCols);
    for (final r in sheet.rows) {
      for (int t = r.tx.length - 1; t >= txCount; t--) {
        if (r.tx[t].trim().isNotEmpty) {
          txCount = (t + 1).clamp(1, GradeStudentRow.maxTxCols);
          break;
        }
      }
    }
    final buf = StringBuffer();
    buf.writeln('<html xmlns:o="urn:schemas-microsoft-com:office:office" '
        'xmlns:x="urn:schemas-microsoft-com:office:excel" '
        'xmlns="http://www.w3.org/TR/REC-html40">');
    buf.writeln('<head><meta charset="utf-8"><style>'
        'table{border-collapse:collapse;font-family:Times New Roman,serif;font-size:12pt;}'
        'th,td{border:1px solid #334155;padding:4px 8px;}'
        'th{background:#E2E8F0;font-weight:bold;text-align:center;}'
        '.num{text-align:center;mso-number-format:"0\\.0";}'
        '</style></head><body>');
    buf.writeln('<h3>SỔ ĐIỂM GIÁO VIÊN — LỚP ${_escHtml(sheet.className)} — '
        'MÔN ${_escHtml(sheet.subjectName)} (${_escHtml(sheet.semester)})</h3>');
    final txHeaders = List<String>.generate(
      txCount,
      (i) => '<th>ĐĐGtx ${i + 1}</th>',
    ).join();
    buf.writeln('<table><thead><tr>'
        '<th>STT</th><th>Họ và tên</th>'
        '$txHeaders'
        '<th>ĐĐGgk</th><th>ĐĐGck</th>'
        '<th>${sheet.isCommentOnly ? 'KQ' : 'ĐTBmhk'}</th>'
        '<th>Nhận xét</th><th>Ghi chú tạm</th>'
        '</tr></thead><tbody>');
    for (int i = 0; i < sheet.rows.length; i++) {
      final r = sheet.rows[i];
      final summary = sheet.isCommentOnly
          ? r.computeCommentRating()
          : (r.computeDtb()?.toStringAsFixed(1) ?? '');
      final txCells = List<String>.generate(
        txCount,
        (t) => '<td class="num">${_escHtml(t < r.tx.length ? r.tx[t] : '')}</td>',
      ).join();
      buf.writeln('<tr>'
          '<td style="text-align:center">${i + 1}</td>'
          '<td>${_escHtml(r.hoTen)}</td>'
          '$txCells'
          '<td class="num">${_escHtml(r.gk)}</td>'
          '<td class="num">${_escHtml(r.ck)}</td>'
          '<td class="num" style="font-weight:bold">${_escHtml(summary)}</td>'
          '<td>${_escHtml(r.nhanXet)}</td>'
          '<td>${_escHtml(r.ghiChuTam)}</td>'
          '</tr>');
    }
    buf.writeln('</tbody></table></body></html>');

    final dir = await getTemporaryDirectory();
    final safeName =
        'SoDiem_${sheet.className}_${sheet.subjectName}_${sheet.semester}'
            .replaceAll(RegExp(r'[^\w\-]+'), '_');
    final file = File('${dir.path}/$safeName.xls');
    await file.writeAsString(buf.toString(), encoding: utf8);
    await Share.shareXFiles(
      [XFile(file.path)],
      subject:
          'Sổ điểm ${sheet.className} - ${sheet.subjectName} (${sheet.semester})',
    );
    return file.path;
  }

  // =========================================================================
  // CHẤM ĐIỂM TỰ LUẬN & HỖN HỢP 100% OFFLINE (KHÔNG CẦN API ONLINE)
  // =========================================================================
  static String stripVietnameseAccents(String input) {
    const srcChars =
        'àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ'
        'ÀÁẢÃẠĂẰẮẲẴẶÂẦẤẨẪẬÈÉẺẼẸÊỀẾỂỄỆÌÍỈĨỊÒÓỎÕỌÔỒỐỔỖỘƠỜỚỞỠỢÙÚỦŨỤƯỪỨỬỮỰỲÝỶỸỴĐ';
    const dstChars =
        'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd'
        'AAAAAAAAAAAAAAAAAEEEEEEEEEEEIIIIIOOOOOOOOOOOOOOOOOUUUUUUUUUUUYYYYYD';
    final buf = StringBuffer();
    for (int i = 0; i < input.length; i++) {
      final ch = input[i];
      final idx = srcChars.indexOf(ch);
      buf.write(idx >= 0 ? dstChars[idx] : ch);
    }
    return buf.toString().toLowerCase();
  }

  /// Bảng cặp ký tự dễ viết nhầm / nhận diện nhầm trên chữ viết tay học sinh (chi phí 0.35 thay vì 1.0).
  static const Set<String> _confusablePairs = {
    'lt', 'tl', 'li', 'il', 'l1', '1l', 'i1', '1i', 'nm', 'mn', 'nu', 'un',
    'nh', 'hn', 'ao', 'oa', 'ae', 'ea', 'o0', '0o', 'ce', 'ec', 'rn', 'nr',
    'vu', 'uv', 'gq', 'qg', 'gy', 'yg', 'db', 'bd', 'pb', 'bp', 's5', '5s',
    'z2', '2z', 'b6', '6b', 'q9', '9q', 'tf', 'ft', 'kh', 'hk', 'xv', 'vx',
    '=-', '-=', ':;', ';:', ':-', '-:',
  };

  static double _weightedEditDist(String a, String b) {
    if (a == b) return 0.0;
    if (a.isEmpty) return b.length.toDouble();
    if (b.isEmpty) return a.length.toDouble();
    var prev = List<double>.generate(b.length + 1, (j) => j.toDouble());
    for (int i = 1; i <= a.length; i++) {
      final curr = List<double>.filled(b.length + 1, 0.0);
      curr[0] = i.toDouble();
      final ca = a[i - 1];
      for (int j = 1; j <= b.length; j++) {
        final cb = b[j - 1];
        final double cost;
        if (ca == cb) {
          cost = 0.0;
        } else if (_confusablePairs.contains('$ca$cb')) {
          cost = 0.35;
        } else {
          cost = 1.0;
        }
        final del = prev[j] + 1.0;
        final ins = curr[j - 1] + 1.0;
        final sub = prev[j - 1] + cost;
        curr[j] = del < ins ? (del < sub ? del : sub) : (ins < sub ? ins : sub);
      }
      prev = curr;
    }
    return prev[b.length];
  }

  static int _levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    var prev = List<int>.generate(b.length + 1, (j) => j);
    for (int i = 1; i <= a.length; i++) {
      final curr = List<int>.filled(b.length + 1, 0);
      curr[0] = i;
      for (int j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        final del = prev[j] + 1;
        final ins = curr[j - 1] + 1;
        final sub = prev[j - 1] + cost;
        curr[j] = del < ins ? (del < sub ? del : sub) : (ins < sub ? ins : sub);
      }
      prev = curr;
    }
    return prev[b.length];
  }

  /// Chấm bài từ văn bản OCR chữ viết tay Việt so khớp với Biểu điểm 100% Offline.
  /// Định dạng biểu điểm linh hoạt:
  ///   Câu 1 (3đ): tập hợp, máy tính, kết nối
  ///   Câu 2 (3đ): =SUM(A1:A5)
  ///   Câu 3 (4đ): bàn phím; chuột; đầu vào; thông tin
  AiGradingResult gradeOcrTextOffline({
    required String ocrText,
    required String rubricText,
    required double avgConfidence,
    required int elapsedMs,
  }) {
    final parsedItems = _parseRubricLines(rubricText);
    if (parsedItems.isEmpty) {
      return AiGradingResult(
        totalScore: null,
        maxScore: 10.0,
        questions: const [],
        nhanXetNgan: 'Đã đọc xong chữ viết tay Offline — chưa có biểu điểm để chấm tự động.',
        loiSaiChinh: 'Hãy nhập biểu điểm dạng "Câu 1 (3đ): ý 1, ý 2" để chấm tự động.',
        modelUsed: 'VietOCR Vi Offline (${elapsedMs}ms)',
        recognizedText: ocrText,
        avgConfidence: avgConfidence,
      );
    }

    // Tách bài làm theo "Câu N" / "Bài N"
    final segRegex = RegExp(r'(?:câu|cau|bài|bai)\s*(\d+)', caseSensitive: false);
    final matches = segRegex.allMatches(ocrText).toList();
    final segments = <String, String>{};
    for (int i = 0; i < matches.length; i++) {
      final qnum = matches[i].group(1) ?? '';
      final start = matches[i].start;
      final end = (i + 1 < matches.length) ? matches[i + 1].start : ocrText.length;
      if (qnum.isNotEmpty) {
        segments[qnum] = '${segments[qnum] ?? ''} ${ocrText.substring(start, end)}';
      }
    }

    double total = 0.0;
    double maxTotal = 0.0;
    final qScores = <AiQuestionScore>[];
    final weakNotes = <String>[];

    for (int i = 0; i < parsedItems.length; i++) {
      final item = parsedItems[i];
      final qNumStr = item['num'] as String;
      final qLabel = item['cau'] as String;
      final maxPts = item['max'] as double;
      final isFormula = item['isFormula'] as bool;
      final rawAnswer = item['answer'] as String;
      maxTotal += maxPts;

      final qText = segments[qNumStr] ?? ocrText;
      final qNorm = stripVietnameseAccents(qText);
      double pts = 0.0;
      String note = '';

      if (isFormula) {
        String normFormula(String s) {
          var t = stripVietnameseAccents(s).replaceAll(' ', '');
          t = t.replaceFirst(RegExp(r'^[=\-~]+'), '=');
          t = t.replaceAllMapped(
              RegExp(r'([a-z]\d+)[:;\-]([a-z]\d+)'), (m) => '${m[1]}:${m[2]}');
          return t;
        }

        final fTarget = normFormula(rawAnswer);
        final qClean = qNorm.replaceAllMapped(
            RegExp(r'([a-z]\d+)\s*[:;\-]\s*([a-z]\d+)'), (m) => '${m[1]}:${m[2]}');
        final qCompact = qClean.replaceAll(RegExp(r'\s+'), '');

        final coreFn = RegExp(r'[a-z]{2,}')
            .allMatches(fTarget)
            .map((m) => m.group(0)!)
            .toList();
        final coreRng = RegExp(r'[a-z]\d+:[a-z]\d+|\d+(?:[.,]\d+)?')
            .allMatches(fTarget)
            .map((m) => m.group(0)!.replaceAll(',', '.'))
            .toList();
        final qCompactDot = qCompact.replaceAll(',', '.');

        final qFnFix = qCompactDot
            .replaceAllMapped(RegExp(r'5(?=[a-z]{2,})'), (_) => 's')
            .replaceAllMapped(RegExp(r'0(?=[a-z]{2,})'), (_) => 'o');
        final qTokens = RegExp(r'[a-z0-9]{2,}')
            .allMatches(qCompactDot)
            .map((m) => m.group(0)!)
            .toList();
        final fnOk = coreFn.isEmpty ||
            coreFn.every((fn) =>
                qFnFix.contains(fn) ||
                qTokens.any((tok) => _weightedEditDist(tok, fn) <= 0.8));
        final rngOk = coreRng.isEmpty || coreRng.every((r) => qCompactDot.contains(r));

        if (fnOk && rngOk && (coreFn.isNotEmpty || coreRng.isNotEmpty)) {
          pts = maxPts;
          note = 'Đúng công thức/đáp số ($rawAnswer)';
        } else if (fnOk && coreFn.isNotEmpty) {
          pts = ((maxPts * 0.5 * 4).round()) / 4.0;
          note = 'Đúng tên hàm/phần chính, sai hoặc thiếu tham số';
          weakNotes.add('$qLabel thiếu/sai tham số');
        } else {
          pts = 0.0;
          note = 'Chưa khớp đáp án "$rawAnswer"';
          weakNotes.add('$qLabel chưa đúng');
        }
      } else {
        final kws = item['keywords'] as List<String>;
        final words = RegExp(r'[a-z0-9]+')
            .allMatches(qNorm)
            .map((m) => m.group(0)!)
            .toList();
        final wordsJoined = words.join(' ');
        int hits = 0;
        final missingKws = <String>[];

        for (final kw in kws) {
          final kwNorm = stripVietnameseAccents(kw);
          final kwWords = RegExp(r'[a-z0-9]+')
              .allMatches(kwNorm)
              .map((m) => m.group(0)!)
              .toList();
          if (kwWords.isEmpty) continue;
          final kwJoin = kwWords.join(' ');
          bool found = wordsJoined.contains(kwJoin);
          if (!found) {
            final L = kwWords.length;
            final double thresh = (kwJoin.length * 0.28).clamp(1.0, 3.5);
            for (int wi = 0; wi + L <= words.length; wi++) {
              final cand = words.sublist(wi, wi + L).join(' ');
              if (_weightedEditDist(cand, kwJoin) <= thresh) {
                found = true;
                break;
              }
            }
          }
          if (found) {
            hits++;
          } else {
            missingKws.add(kw);
          }
        }
        final ratio = kws.isEmpty ? 0.0 : hits / kws.length;
        pts = ((maxPts * ratio * 4).round()) / 4.0;
        if (missingKws.isEmpty) {
          note = 'Đủ $hits/${kws.length} ý chính';
        } else {
          note = 'Đủ $hits/${kws.length} ý (thiếu: ${missingKws.take(2).join(', ')})';
          weakNotes.add('$qLabel thiếu ý');
        }
      }

      total += pts;
      qScores.add(AiQuestionScore(
        cau: qLabel,
        diemDat: _fmtNum(pts),
        diemToiDa: _fmtNum(maxPts),
        nhanXet: note,
      ));
    }

    final finalScore = double.parse(total.toStringAsFixed(2));
    final lowConfWarn = avgConfidence < 0.68
        ? '⚠️ Chữ viết hơi khó đọc (${(avgConfidence * 100).round()}%) — GV nên xem lại. '
        : '';
    final loiSai = weakNotes.isEmpty
        ? '${lowConfWarn}Bài làm khớp đầy đủ các ý trọng tâm.'
        : '$lowConfWarn${weakNotes.join('; ')}.';

    String nx = 'Hoàn thành bài kiểm tra.';
    final pct = maxTotal > 0 ? finalScore / maxTotal : 0.0;
    if (pct >= 0.85) {
      nx = 'Nắm vững kiến thức, trình bày đủ các ý trọng tâm.';
    } else if (pct >= 0.65) {
      nx = 'Hiểu bài khá tốt, cần bổ sung đầy đủ hơn một số chi tiết.';
    } else if (pct >= 0.5) {
      nx = 'Đạt mức cơ bản, cần ôn kỹ lại các ý còn thiếu.';
    } else {
      nx = 'Chưa nắm chắc kiến thức trọng tâm, cần ôn tập thêm.';
    }

    return AiGradingResult(
      totalScore: finalScore,
      maxScore: maxTotal > 0 ? maxTotal : 10.0,
      questions: qScores,
      nhanXetNgan: nx,
      loiSaiChinh: loiSai,
      modelUsed: 'VietOCR Vi Offline (${(elapsedMs / 1000.0).toStringAsFixed(1)}s)',
      recognizedText: ocrText,
      avgConfidence: avgConfidence,
    );
  }

  List<Map<String, dynamic>> _parseRubricLines(String rubricText) {
    final lines = rubricText
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (lines.isEmpty) return [];
    final items = <Map<String, dynamic>>[];
    final lineRe = RegExp(
      r'^(?:câu|cau|bài|bai)\s*(\d+)\s*(?:\(([0-9.,]+)\s*(?:đ|d|điểm|diem)?\))?\s*[:\-]\s*(.+)$',
      caseSensitive: false,
    );
    const stopWords = {
      'la', 'cua', 'va', 'cac', 'nhung', 'duoc', 'trong', 'cho', 'voi', 'mot',
      'nhu', 'khi', 'de', 'co', 'khong', 'thi', 'tu', 'den', 've', 'theo', 'tren',
    };

    for (final ln in lines) {
      final m = lineRe.firstMatch(ln);
      if (m == null) continue;
      final numStr = m.group(1)!;
      final ptsStr = (m.group(2) ?? '').replaceAll(',', '.');
      final maxPts = double.tryParse(ptsStr) ?? 0.0;
      final ans = (m.group(3) ?? '').trim();
      final isFormula = ans.startsWith('=') ||
          RegExp(r'^[0-9.,+\-*/=^()\s]+(?:cm|m|kg|g|%|độ)?$', caseSensitive: false)
              .hasMatch(ans);
      List<String> kws = [];
      if (!isFormula) {
        final parts = ans
            .split(RegExp(r'[,;|]'))
            .map((e) => e.trim())
            .where((e) => e.length >= 2)
            .toList();
        if (parts.length >= 2) {
          kws = parts;
        } else {
          // Tự trích các cụm từ khóa nội dung nếu GV viết 1 câu liền
          final rawWords = ans.split(RegExp(r'\s+')).where((w) {
            final wn = stripVietnameseAccents(w).replaceAll(RegExp(r'[^a-z0-9]'), '');
            return wn.length >= 2 && !stopWords.contains(wn);
          }).toList();
          kws = rawWords.take(8).toList();
        }
      }
      items.add({
        'num': numStr,
        'cau': 'Câu $numStr',
        'max': maxPts,
        'isFormula': isFormula,
        'answer': ans,
        'keywords': kws,
      });
    }

    // Nếu GV không ghi điểm từng câu, tự chia đều thang 10
    if (items.isNotEmpty && items.every((e) => (e['max'] as double) <= 0)) {
      final each = double.parse((10.0 / items.length).toStringAsFixed(2));
      for (final it in items) {
        it['max'] = each;
      }
    } else {
      for (final it in items) {
        if ((it['max'] as double) <= 0) it['max'] = 1.0;
      }
    }
    return items;
  }

  /// Phân tích đáp án trắc nghiệm (VD: "1A 2B 3C 4D" hoặc "ABCDABCD...")
  static List<String> parseOmrKey(String rawKey, int numQuestions) {
    final upper = rawKey.toUpperCase();
    final map = <int, String>{};
    final pairRe = RegExp(r'(\d+)\s*[\.\:\-\)]?\s*([ABCD])');
    for (final m in pairRe.allMatches(upper)) {
      final q = int.tryParse(m.group(1) ?? '');
      final a = m.group(2) ?? '';
      if (q != null && q >= 1 && q <= numQuestions) {
        map[q] = a;
      }
    }
    if (map.isNotEmpty) {
      return List<String>.generate(numQuestions, (i) => map[i + 1] ?? '');
    }
    final letters = RegExp(r'[ABCD]')
        .allMatches(upper)
        .map((m) => m.group(0)!)
        .toList();
    return List<String>.generate(
      numQuestions,
      (i) => i < letters.length ? letters[i] : '',
    );
  }

  /// Chấm điểm phiếu trắc nghiệm OMR 100% Offline
  AiGradingResult gradeOmrOffline({
    required List<String> detectedAnswers,
    required String answerKeyRaw,
    required int numQuestions,
    required List<int> lowConfQuestions,
    required int elapsedMs,
  }) {
    final key = parseOmrKey(answerKeyRaw, numQuestions);
    int correct = 0;
    int validTotal = 0;
    final wrongList = <String>[];
    final qScores = <AiQuestionScore>[];

    for (int i = 0; i < numQuestions; i++) {
      final gt = i < key.length ? key[i] : '';
      final det = i < detectedAnswers.length ? detectedAnswers[i] : '';
      if (gt.isEmpty) continue;
      validTotal++;
      final ok = det == gt;
      if (ok) {
        correct++;
      } else {
        wrongList.add('C${i + 1}:${det.isEmpty ? 'trống' : det}≠$gt');
      }
      qScores.add(AiQuestionScore(
        cau: 'Câu ${i + 1}',
        diemDat: ok ? 'Đúng' : (det.isEmpty ? 'Trống' : det),
        diemToiDa: gt,
        nhanXet: ok ? 'Khớp đáp án $gt' : 'HS tô ${det.isEmpty ? '(bỏ trống)' : det} — Đáp án $gt',
      ));
    }

    final score = validTotal > 0
        ? double.parse((10.0 * correct / validTotal).toStringAsFixed(2))
        : 0.0;
    final warn = lowConfQuestions.isNotEmpty
        ? '⚠️ Câu tô mờ/2 đáp án: ${lowConfQuestions.join(', ')}. '
        : '';
    return AiGradingResult(
      totalScore: score,
      maxScore: 10.0,
      questions: qScores,
      nhanXetNgan: 'Đúng $correct/$validTotal câu trắc nghiệm.',
      loiSaiChinh: wrongList.isEmpty
          ? '${warn}Làm đúng toàn bộ $correct/$validTotal câu.'
          : '${warn}Sai ${wrongList.length} câu: ${wrongList.take(10).join(', ')}',
      modelUsed: 'OMR Offline (${elapsedMs}ms)',
      recognizedText:
          'Kết quả tô: ${List.generate(detectedAnswers.length, (i) => '${i + 1}${detectedAnswers[i].isEmpty ? '-' : detectedAnswers[i]}').join(' ')}',
      avgConfidence: lowConfQuestions.isEmpty ? 0.99 : 0.78,
    );
  }

  /// Xuất file HTML in Phiếu Trả Lời Trắc Nghiệm chuẩn 4 góc đen (20 hoặc 40 câu)
  /// Tọa độ SVG khớp 100% với OfflineOmrScanner.kt (khung chuẩn 800x1000).
  Future<String> exportPrintableOmrSheetAndShare({
    required int numQuestions,
    required String className,
    required String subjectName,
  }) async {
    final qCount = numQuestions == 40 ? 40 : 20;
    final perCol = qCount ~/ 2;
    final startY = qCount == 40 ? 170.0 : 195.0;
    final stepY = qCount == 40 ? 37.5 : 72.0;
    final rCircle = qCount == 40 ? 13 : 17;
    final opts = ['A', 'B', 'C', 'D'];

    final svgBubbles = StringBuffer();
    for (int q = 0; q < qCount; q++) {
      final col = q ~/ perCol;
      final row = q % perCol;
      final baseX = 145.0 + col * 345.0;
      final by = startY + row * stepY;
      svgBubbles.writeln(
        '<text x="${(baseX - 42).toStringAsFixed(1)}" y="${(by + 5).toStringAsFixed(1)}" font-size="${qCount == 40 ? 13 : 16}" font-weight="bold" fill="#0f172a">${q + 1}.</text>',
      );
      for (int opt = 0; opt < 4; opt++) {
        final bx = baseX + opt * 62.0;
        svgBubbles.writeln(
          '<circle cx="${bx.toStringAsFixed(1)}" cy="${by.toStringAsFixed(1)}" r="$rCircle" fill="#fff" stroke="#1e293b" stroke-width="2"/>'
          '<text x="${bx.toStringAsFixed(1)}" y="${(by + 5).toStringAsFixed(1)}" text-anchor="middle" font-size="${qCount == 40 ? 11 : 14}" fill="#475569">${opts[opt]}</text>',
        );
      }
    }

    final html = '''<!DOCTYPE html>
<html lang="vi"><head><meta charset="utf-8">
<title>Phiếu Trắc Nghiệm $qCount câu - $className - $subjectName</title>
<style>
  @page { size: A4 portrait; margin: 8mm; }
  body { font-family: Arial, sans-serif; margin: 0; padding: 10px; text-align: center; }
  .sheet { width: 100%; max-width: 760px; margin: 0 auto; border: 1px solid #cbd5e1; }
  .tip { font-size: 12px; color: #475569; margin-bottom: 6px; }
  @media print { .tip { display: none; } .sheet { border: none; } }
</style></head><body>
<div class="tip">Mở bằng trình duyệt → In (Ctrl+P / In PDF). Giữ nguyên 4 ô vuông đen ở 4 góc để app quét chấm Offline chính xác 100%.</div>
<svg class="sheet" viewBox="0 0 800 1000" xmlns="http://www.w3.org/2000/svg">
  <rect x="0" y="0" width="800" height="1000" fill="#ffffff"/>
  <!-- 4 ô vuông đen định vị góc (tâm tại 74,74 ; 726,74 ; 726,926 ; 74,926) -->
  <rect x="55" y="55" width="38" height="38" fill="#000000"/>
  <rect x="707" y="55" width="38" height="38" fill="#000000"/>
  <rect x="707" y="907" width="38" height="38" fill="#000000"/>
  <rect x="55" y="907" width="38" height="38" fill="#000000"/>
  <text x="400" y="76" text-anchor="middle" font-size="20" font-weight="bold" fill="#0f172a">PHIẾU TRẢ LỜI TRẮC NGHIỆM ($qCount CÂU)</text>
  <text x="400" y="102" text-anchor="middle" font-size="14" fill="#334155">Môn: ${_escHtml(subjectName)}   •   Lớp: ${_escHtml(className)}   •   Họ tên HS: ________________________</text>
  <text x="400" y="126" text-anchor="middle" font-size="12" fill="#64748b">Hướng dẫn: Tô kín tròn bằng bút chì đen hoặc bút bi đậm. Không tẩy bẩn vào 4 ô vuông đen ở 4 góc.</text>
  <line x1="100" y1="142" x2="700" y2="142" stroke="#cbd5e1" stroke-width="1.5"/>
  $svgBubbles
</svg>
</body></html>''';

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/Phieu_OMR_${qCount}cau_${className.replaceAll(RegExp(r'[^\w]+'), '_')}.html');
    await file.writeAsString(html, encoding: utf8);
    await Share.shareXFiles(
      [XFile(file.path)],
      subject: 'Phiếu trắc nghiệm OMR $qCount câu - $className - $subjectName',
    );
    return file.path;
  }


  /// Trích nhãn khối từ tên lớp (VD: "6A1" -> "Khối 6", "9B" -> "Khối 9")
  static String extractGradeLabel(String className) {
    final m = RegExp(r'^(\d{1,2})').firstMatch(className.trim());
    if (m != null) return 'Khối ${m.group(1)}';
    return 'Khác';
  }

  static int extractGradeOrder(String className) {
    final m = RegExp(r'^(\d{1,2})').firstMatch(className.trim());
    if (m != null) return int.tryParse(m.group(1)!) ?? 999;
    return 999;
  }

  /// So sánh lớp tự nhiên theo khối rồi tên lớp (6A1 < 6A2 < 7A1 < 10A1)
  static int compareClassNames(String a, String b) {
    final ga = extractGradeOrder(a);
    final gb = extractGradeOrder(b);
    if (ga != gb) return ga.compareTo(gb);
    return a.toLowerCase().compareTo(b.toLowerCase());
  }

  /// Khớp tên môn học từ LBG/TKB về tên môn chuẩn trong Sổ điểm
  static String? matchDefaultSubject(String raw) {
    final clean = OfflineCacheService.normalizeVn(raw).trim();
    if (clean.isEmpty) return null;
    for (final s in defaultSubjects) {
      final ns = OfflineCacheService.normalizeVn(s).trim();
      if (clean == ns || clean.startsWith('$ns ') || clean.contains(ns)) {
        return s;
      }
    }
    if (clean.contains('tin')) return 'Tin học';
    if (clean.contains('toan')) return 'Toán';
    if (clean.contains('van')) return 'Ngữ văn';
    if (clean.contains('anh') || clean.contains('ngoai ngu')) return 'Tiếng Anh';
    if (clean.contains('khtn') || clean.contains('khoa hoc tu nhien') ||
        clean.contains('vat li') || clean.contains('vat ly') ||
        clean.contains('hoa hoc') || clean.contains('sinh hoc')) {
      return 'Khoa học tự nhiên';
    }
    if (clean.contains('lich su') || clean.contains('dia li') ||
        clean.contains('dia ly') || clean.contains('ls&dl') || clean.contains('lsdl')) {
      return 'Lịch sử và Địa lí';
    }
    if (clean.contains('gdcd') || clean.contains('cong dan')) return 'GDCD';
    if (clean.contains('cong nghe')) return 'Công nghệ';
    if (clean.contains('the chat') || clean.contains('the duc') || clean.contains('gdtc')) {
      return 'Giáo dục thể chất';
    }
    if (clean.contains('nghe thuat') || clean.contains('am nhac') ||
        clean.contains('mi thuat') || clean.contains('my thuat')) {
      return 'Nghệ thuật';
    }
    if (clean.contains('hdtn') || clean.contains('trai nghiem')) return 'HĐTN, HN';
    if (clean.contains('gddp') || clean.contains('dia phuong')) return 'Nội dung GDĐP';
    return null;
  }

  Future<TeachingAssignmentConfig> loadTeachingConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final rawV2 = prefs.getString(_teachingSubjectClassesPref);
    if (rawV2 != null && rawV2.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawV2);
        if (decoded is Map) {
          final map = <String, List<String>>{};
          final allCls = <String>{};
          decoded.forEach((k, v) {
            final sub = k.toString().trim();
            if (sub.isEmpty) return;
            final clsList = (v is List ? v : const [])
                .map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty)
                .toSet()
                .toList()
              ..sort(compareClassNames);
            map[sub] = clsList;
            allCls.addAll(clsList);
          });
          final savedSubs = (prefs.getStringList(_teachingSubjectsPref) ?? const <String>[])
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList();
          final orderedSubs = <String>[];
          for (final s in savedSubs) {
            if (map.containsKey(s) && !orderedSubs.contains(s)) {
              orderedSubs.add(s);
            }
          }
          for (final s in map.keys) {
            if (!orderedSubs.contains(s)) orderedSubs.add(s);
          }
          final sortedCls = allCls.toList()..sort(compareClassNames);
          return TeachingAssignmentConfig(
            subjects: orderedSubs,
            classes: sortedCls,
            subjectClasses: map,
          );
        }
      } catch (_) {}
    }

    final subjects = (prefs.getStringList(_teachingSubjectsPref) ?? const <String>[])
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    final classes = (prefs.getStringList(_teachingClassesPref) ?? const <String>[])
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList()
      ..sort(compareClassNames);
    final migratedMap = <String, List<String>>{
      for (final s in subjects) s: List<String>.from(classes),
    };
    return TeachingAssignmentConfig(
      subjects: subjects,
      classes: classes,
      subjectClasses: migratedMap,
    );
  }

  Future<void> saveTeachingConfig({
    required List<String> subjects,
    List<String> classes = const [],
    Map<String, List<String>>? subjectClasses,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final cleanSubjects = subjects
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();

    final cleanMap = <String, List<String>>{};
    final unionClasses = <String>{};
    if (subjectClasses != null) {
      for (final s in cleanSubjects) {
        final list = (subjectClasses[s] ?? const <String>[])
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
          ..sort(compareClassNames);
        cleanMap[s] = list;
        unionClasses.addAll(list);
      }
      await prefs.setString(_teachingSubjectClassesPref, jsonEncode(cleanMap));
    } else {
      final cleanClasses = classes
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList()
        ..sort(compareClassNames);
      for (final s in cleanSubjects) {
        cleanMap[s] = List<String>.from(cleanClasses);
      }
      unionClasses.addAll(cleanClasses);
      await prefs.setString(_teachingSubjectClassesPref, jsonEncode(cleanMap));
    }

    final sortedUnion = unionClasses.toList()..sort(compareClassNames);
    await prefs.setStringList(_teachingSubjectsPref, cleanSubjects);
    await prefs.setStringList(_teachingClassesPref, sortedUnion);
  }

  /// Khớp chính xác 1 dòng học sinh giữa các bảng điểm (ưu tiên Họ tên + Ngày sinh,
  /// sau đó mới khớp theo thứ tự xuất hiện đối với các học sinh trùng tên trong lớp).
  static GradeStudentRow? findMatchingRow(
    GradebookSheet? targetSheet,
    GradeStudentRow sourceRow, {
    int occurrenceIndex = 0,
  }) {
    if (targetSheet == null) return null;
    final norm = sourceRow.hoTen.trim().toLowerCase();
    if (norm.isEmpty) return null;
    final srcDob = GradeStudentRow.formatDob(sourceRow.ngaySinh);
    final matches = <GradeStudentRow>[];
    for (final r in targetSheet.rows) {
      if (r.hoTen.trim().toLowerCase() == norm) {
        matches.add(r);
      }
    }
    if (matches.isEmpty) return null;
    if (matches.length == 1) return matches.first;
    if (srcDob.isNotEmpty) {
      final dobMatches = matches
          .where((r) => GradeStudentRow.formatDob(r.ngaySinh) == srcDob)
          .toList();
      if (dobMatches.length == 1) return dobMatches.first;
      if (dobMatches.isNotEmpty && occurrenceIndex < dobMatches.length) {
        return dobMatches[occurrenceIndex];
      }
    }
    if (occurrenceIndex >= 0 && occurrenceIndex < matches.length) {
      return matches[occurrenceIndex];
    }
    return matches.first;
  }

  /// Bổ sung học sinh có ở HK1/HK2 nhưng chưa có ở sổ Cả năm (giữ đủ cả các HS trùng tên).
  static void mergeMissingRowsForYearly(
    GradebookSheet cnSheet,
    GradebookSheet? hk1,
    GradebookSheet? hk2,
  ) {
    void mergeFrom(GradebookSheet? srcSheet) {
      if (srcSheet == null) return;
      final cnCountByName = <String, int>{};
      final cnByNameDob = <String>{};
      for (final r in cnSheet.rows) {
        final k = r.hoTen.trim().toLowerCase();
        if (k.isEmpty) continue;
        cnCountByName[k] = (cnCountByName[k] ?? 0) + 1;
        final dob = GradeStudentRow.formatDob(r.ngaySinh);
        if (dob.isNotEmpty) cnByNameDob.add('$k|$dob');
      }
      final srcOcc = <String, int>{};
      for (final src in srcSheet.rows) {
        final k = src.hoTen.trim().toLowerCase();
        if (k.isEmpty) continue;
        final occ = (srcOcc[k] ?? 0) + 1;
        srcOcc[k] = occ;
        final dob = GradeStudentRow.formatDob(src.ngaySinh);
        final alreadyHaveEnough = (cnCountByName[k] ?? 0) >= occ;
        final hasExactDob = dob.isNotEmpty && cnByNameDob.contains('$k|$dob');
        if (!alreadyHaveEnough && !hasExactDob) {
          cnSheet.rows.add(
            GradeStudentRow(hoTen: src.hoTen, ngaySinh: src.ngaySinh),
          );
          cnCountByName[k] = (cnCountByName[k] ?? 0) + 1;
          if (dob.isNotEmpty) cnByNameDob.add('$k|$dob');
        }
      }
    }
    mergeFrom(hk1);
    mergeFrom(hk2);
  }

  /// Tính thống kê tỷ lệ xếp loại chuẩn TT 22/2021/TT-BGDĐT cho 1 bảng điểm (HK1 / HK2 / CN).
  GradeClassificationStats computeStatsForSheet({
    required GradebookSheet sheet,
    required String semester,
    GradebookSheet? hk1Sheet,
    GradebookSheet? hk2Sheet,
    String? label,
    String subtitle = '',
    bool includeNames = false,
  }) {
    final isComment = sheet.isCommentOnly ||
        (semester == 'CN' &&
            ((hk1Sheet?.isCommentOnly ?? false) ||
                (hk2Sheet?.isCommentOnly ?? false)));
    final minTx = minTxForSubject(sheet.subjectName);
    int tot = 0, kha = 0, dat = 0, cd = 0, cc = 0;
    final totNames = <String>[];
    final khaNames = <String>[];
    final datNames = <String>[];
    final cdNames = <String>[];
    final ccNames = <String>[];

    final occByNorm = <String, int>{};
    for (final row in sheet.rows) {
      final normName = row.hoTen.trim().toLowerCase();
      final occ = occByNorm[normName] ?? 0;
      occByNorm[normName] = occ + 1;
      if (isComment) {
        String rating = '';
        if (semester == 'CN') {
          final retestUp = row.diemThiLai.trim().toUpperCase();
          if (retestUp == 'Đ' || retestUp == 'CĐ') {
            rating = retestUp;
          } else {
            final r2 = findMatchingRow(hk2Sheet, row, occurrenceIndex: occ);
            final kq2 = r2?.computeCommentRating(requireComplete: false, minTx: minTx) ?? '';
            rating = GradeStudentRow.computeYearlyCommentRating(kq2);
          }
        } else {
          rating = row.computeCommentRating(requireComplete: false, minTx: minTx);
        }
        if (rating == 'Đ') {
          dat++;
          if (includeNames) datNames.add(row.hoTen);
        } else if (rating == 'CĐ') {
          cd++;
          if (includeNames) cdNames.add(row.hoTen);
        } else {
          cc++;
          if (includeNames) ccNames.add(row.hoTen);
        }
      } else {
        double? dtb;
        if (semester == 'CN') {
          final retestVal = GradeStudentRow.parseScore(row.diemThiLai);
          if (retestVal != null) {
            dtb = GradeStudentRow.round1(retestVal);
          } else {
            final r1 = findMatchingRow(hk1Sheet, row, occurrenceIndex: occ);
            final r2 = findMatchingRow(hk2Sheet, row, occurrenceIndex: occ);
            final d1 = r1?.computeDtb(requireComplete: false, minTx: minTx);
            final d2 = r2?.computeDtb(requireComplete: false, minTx: minTx);
            dtb = GradeStudentRow.computeYearlyDtb(d1, d2);
          }
        } else {
          dtb = row.computeDtb(requireComplete: false, minTx: minTx);
        }
        if (dtb == null) {
          cc++;
          if (includeNames) ccNames.add(row.hoTen);
        } else if (dtb >= 8.0) {
          tot++;
          if (includeNames) totNames.add('${row.hoTen} (${dtb.toStringAsFixed(1)})');
        } else if (dtb >= 6.5) {
          kha++;
          if (includeNames) khaNames.add('${row.hoTen} (${dtb.toStringAsFixed(1)})');
        } else if (dtb >= 5.0) {
          dat++;
          if (includeNames) datNames.add('${row.hoTen} (${dtb.toStringAsFixed(1)})');
        } else {
          cd++;
          if (includeNames) cdNames.add('${row.hoTen} (${dtb.toStringAsFixed(1)})');
        }
      }
    }

    return GradeClassificationStats(
      label: label ?? sheet.className,
      subtitle: subtitle,
      isCommentOnly: isComment,
      totalStudents: sheet.rows.length,
      tot: tot,
      kha: kha,
      dat: dat,
      chuaDat: cd,
      chuaCo: cc,
      totNames: totNames,
      khaNames: khaNames,
      datNames: datNames,
      chuaDatNames: cdNames,
      chuaCoNames: ccNames,
    );
  }

  /// Tổng hợp thống kê xếp loại theo từng Khối & từng Lớp đang dạy cho 1 môn và học kỳ.
  Future<List<GradeBlockStats>> computeGradeBlocksStats({
    required List<String> classes,
    required String subjectName,
    required String semester,
    required List<StudentEntry> allStudents,
  }) async {
    final uniqueClasses = classes
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList()
      ..sort(compareClassNames);

    final byGrade = <String, List<GradeClassificationStats>>{};
    final orderByGrade = <String, int>{};

    for (final cls in uniqueClasses) {
      final cached = allStudents.where((s) => s.lop.trim() == cls).toList();
      final sheet = await loadSheet(
        className: cls,
        subjectName: subjectName,
        semester: semester,
        cachedStudents: cached,
      );
      GradebookSheet? hk1;
      GradebookSheet? hk2;
      if (semester == 'CN') {
        hk1 = await loadSheet(
          className: cls,
          subjectName: subjectName,
          semester: 'HK1',
          cachedStudents: cached,
        );
        hk2 = await loadSheet(
          className: cls,
          subjectName: subjectName,
          semester: 'HK2',
          cachedStudents: cached,
        );
        sheet.isCommentOnly =
            hk2.isCommentOnly || hk1.isCommentOnly || sheet.isCommentOnly;
        mergeMissingRowsForYearly(sheet, hk1, hk2);
      }
      final st = computeStatsForSheet(
        sheet: sheet,
        semester: semester,
        hk1Sheet: hk1,
        hk2Sheet: hk2,
        label: cls,
        subtitle: subjectName,
      );
      final gLabel = extractGradeLabel(cls);
      orderByGrade[gLabel] = extractGradeOrder(cls);
      byGrade.putIfAbsent(gLabel, () => <GradeClassificationStats>[]).add(st);
    }

    final blocks = <GradeBlockStats>[];
    for (final entry in byGrade.entries) {
      final list = entry.value;
      blocks.add(
        GradeBlockStats(
          gradeLabel: entry.key,
          gradeOrder: orderByGrade[entry.key] ?? 999,
          summary: GradeClassificationStats.merge(
            label: entry.key,
            items: list,
            subtitle: '${list.length} lớp',
          ),
          classStats: list,
        ),
      );
    }
    blocks.sort((a, b) => a.gradeOrder.compareTo(b.gradeOrder));
    return blocks;
  }

  static String _fmtNum(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');

  static String _escHtml(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  static String _shortErr(String body) {
    final s = body.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.length > 140 ? '${s.substring(0, 140)}...' : s;
  }

  static String _nowLabel() {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(now.hour)}:${two(now.minute)} ${two(now.day)}/${two(now.month)}/${now.year}';
  }
}
