import 'dart:convert';
import 'dart:math' as math;
import 'package:shared_preferences/shared_preferences.dart';
import 'offline_cache_service.dart';
import 'teacher_gradebook_service.dart';

/// Cấu hình cho Tab 2: Cân đối & Đối chiếu điểm (chuẩn Thông tư 22/2021)
class CalibrationConfig {
  // Chỉ tiêu TT 22/2021 (%)
  final double targetTotPct; // >= 8.0
  final double targetKhaPct; // 6.5 - 7.9
  final double targetDatPct; // 5.0 - 6.4
  final double targetChuaDatPct; // < 5.0
  final bool enableXuatSacTarget;
  final double targetXuatSacPct; // >= 9.0 (tập con của Tốt)

  // Nguồn đối chiếu & trọng số
  final bool usePrevSemester;
  final bool usePrevYear;
  final bool useRelatedSubjects;
  final bool useNotebook;
  final double weightPrevSemester;
  final double weightPrevYear;
  final double weightRelatedSubjects;

  // Làm tròn linh động theo nhóm cột điểm (1.0 | 0.5 | 0.25)
  final double txStep; // Mặc định 1.0 (số nguyên cho miệng, 15 phút)
  final double gkStep; // Mặc định 0.5
  final double ckStep; // Mặc định 0.5

  // Chống lệch cột & phong cách riêng của giáo viên
  final double maxSpread; // Độ lệch tối đa giữa các cột điểm của 1 HS
  final double teacherOffset; // -0.5 .. +0.5
  final double deviationThreshold; // Ngưỡng cảnh báo lệch so với đối chiếu

  // Khóa điểm thật (Anchor Lock)
  final bool lockExistingCells;
  final bool lockGk;
  final bool lockCk;
  final int txColsToFill; // Số cột TX cần cấy (mặc định theo TT 22)

  // Danh sách môn liên quan đang chọn
  final List<String> selectedRelatedSubjects;

  const CalibrationConfig({
    this.targetTotPct = 35.0,
    this.targetKhaPct = 40.0,
    this.targetDatPct = 22.0,
    this.targetChuaDatPct = 3.0,
    this.enableXuatSacTarget = false,
    this.targetXuatSacPct = 10.0,
    this.usePrevSemester = true,
    this.usePrevYear = false,
    this.useRelatedSubjects = true,
    this.useNotebook = true,
    this.weightPrevSemester = 0.45,
    this.weightPrevYear = 0.20,
    this.weightRelatedSubjects = 0.35,
    this.txStep = 1.0,
    this.gkStep = 0.5,
    this.ckStep = 0.5,
    this.maxSpread = 1.0,
    this.teacherOffset = 0.0,
    this.deviationThreshold = 1.5,
    this.lockExistingCells = true,
    this.lockGk = false,
    this.lockCk = false,
    this.txColsToFill = 3,
    this.selectedRelatedSubjects = const <String>[],
  });

  CalibrationConfig copyWith({
    double? targetTotPct,
    double? targetKhaPct,
    double? targetDatPct,
    double? targetChuaDatPct,
    bool? enableXuatSacTarget,
    double? targetXuatSacPct,
    bool? usePrevSemester,
    bool? usePrevYear,
    bool? useRelatedSubjects,
    bool? useNotebook,
    double? weightPrevSemester,
    double? weightPrevYear,
    double? weightRelatedSubjects,
    double? txStep,
    double? gkStep,
    double? ckStep,
    double? maxSpread,
    double? teacherOffset,
    double? deviationThreshold,
    bool? lockExistingCells,
    bool? lockGk,
    bool? lockCk,
    int? txColsToFill,
    List<String>? selectedRelatedSubjects,
  }) {
    return CalibrationConfig(
      targetTotPct: targetTotPct ?? this.targetTotPct,
      targetKhaPct: targetKhaPct ?? this.targetKhaPct,
      targetDatPct: targetDatPct ?? this.targetDatPct,
      targetChuaDatPct: targetChuaDatPct ?? this.targetChuaDatPct,
      enableXuatSacTarget: enableXuatSacTarget ?? this.enableXuatSacTarget,
      targetXuatSacPct: targetXuatSacPct ?? this.targetXuatSacPct,
      usePrevSemester: usePrevSemester ?? this.usePrevSemester,
      usePrevYear: usePrevYear ?? this.usePrevYear,
      useRelatedSubjects: useRelatedSubjects ?? this.useRelatedSubjects,
      useNotebook: useNotebook ?? this.useNotebook,
      weightPrevSemester: weightPrevSemester ?? this.weightPrevSemester,
      weightPrevYear: weightPrevYear ?? this.weightPrevYear,
      weightRelatedSubjects:
          weightRelatedSubjects ?? this.weightRelatedSubjects,
      txStep: txStep ?? this.txStep,
      gkStep: gkStep ?? this.gkStep,
      ckStep: ckStep ?? this.ckStep,
      maxSpread: maxSpread ?? this.maxSpread,
      teacherOffset: teacherOffset ?? this.teacherOffset,
      deviationThreshold: deviationThreshold ?? this.deviationThreshold,
      lockExistingCells: lockExistingCells ?? this.lockExistingCells,
      lockGk: lockGk ?? this.lockGk,
      lockCk: lockCk ?? this.lockCk,
      txColsToFill: txColsToFill ?? this.txColsToFill,
      selectedRelatedSubjects:
          selectedRelatedSubjects ?? this.selectedRelatedSubjects,
    );
  }

  Map<String, dynamic> toJson() => {
        'targetTotPct': targetTotPct,
        'targetKhaPct': targetKhaPct,
        'targetDatPct': targetDatPct,
        'targetChuaDatPct': targetChuaDatPct,
        'enableXuatSacTarget': enableXuatSacTarget,
        'targetXuatSacPct': targetXuatSacPct,
        'usePrevSemester': usePrevSemester,
        'usePrevYear': usePrevYear,
        'useRelatedSubjects': useRelatedSubjects,
        'useNotebook': useNotebook,
        'weightPrevSemester': weightPrevSemester,
        'weightPrevYear': weightPrevYear,
        'weightRelatedSubjects': weightRelatedSubjects,
        'txStep': txStep,
        'gkStep': gkStep,
        'ckStep': ckStep,
        'maxSpread': maxSpread,
        'teacherOffset': teacherOffset,
        'deviationThreshold': deviationThreshold,
        'lockExistingCells': lockExistingCells,
        'lockGk': lockGk,
        'lockCk': lockCk,
        'txColsToFill': txColsToFill,
        'selectedRelatedSubjects': selectedRelatedSubjects,
      };

  factory CalibrationConfig.fromJson(
    Map<String, dynamic> m, {
    int defaultTxCols = 3,
  }) {
    double d(String k, double def) {
      final v = m[k];
      if (v is num) return v.toDouble();
      return double.tryParse((v ?? '').toString()) ?? def;
    }

    bool b(String k, bool def) {
      final v = m[k];
      if (v is bool) return v;
      return def;
    }

    final relRaw = m['selectedRelatedSubjects'];
    final rel = relRaw is List
        ? relRaw
            .map((e) => (e ?? '').toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : <String>[];

    return CalibrationConfig(
      targetTotPct: d('targetTotPct', 35.0).clamp(0.0, 100.0),
      targetKhaPct: d('targetKhaPct', 40.0).clamp(0.0, 100.0),
      targetDatPct: d('targetDatPct', 22.0).clamp(0.0, 100.0),
      targetChuaDatPct: d('targetChuaDatPct', 3.0).clamp(0.0, 100.0),
      enableXuatSacTarget: b('enableXuatSacTarget', false),
      targetXuatSacPct: d('targetXuatSacPct', 10.0).clamp(0.0, 100.0),
      usePrevSemester: b('usePrevSemester', true),
      usePrevYear: b('usePrevYear', false),
      useRelatedSubjects: b('useRelatedSubjects', true),
      useNotebook: b('useNotebook', true),
      weightPrevSemester: d('weightPrevSemester', 0.45).clamp(0.0, 1.0),
      weightPrevYear: d('weightPrevYear', 0.20).clamp(0.0, 1.0),
      weightRelatedSubjects: d('weightRelatedSubjects', 0.35).clamp(0.0, 1.0),
      txStep: _sanitizeStep(d('txStep', 1.0), 1.0),
      gkStep: _sanitizeStep(d('gkStep', 0.5), 0.5),
      ckStep: _sanitizeStep(d('ckStep', 0.5), 0.5),
      maxSpread: d('maxSpread', 1.0).clamp(0.5, 3.0),
      teacherOffset: d('teacherOffset', 0.0).clamp(-0.5, 0.5),
      deviationThreshold: d('deviationThreshold', 1.5).clamp(0.5, 3.0),
      lockExistingCells: b('lockExistingCells', true),
      lockGk: b('lockGk', false),
      lockCk: b('lockCk', false),
      txColsToFill: ((m['txColsToFill'] is num)
              ? (m['txColsToFill'] as num).toInt()
              : defaultTxCols)
          .clamp(2, GradeStudentRow.maxTxCols),
      selectedRelatedSubjects: rel,
    );
  }

  static double _sanitizeStep(double v, double fallback) {
    if ((v - 1.0).abs() < 0.05) return 1.0;
    if ((v - 0.5).abs() < 0.05) return 0.5;
    if ((v - 0.25).abs() < 0.05) return 0.25;
    return fallback;
  }
}

/// Ghi chú & mức cộng/trừ theo Sổ tay cá nhân giáo viên cho từng học sinh
class StudentNotebookEntry {
  final double delta; // -1.0, -0.5, 0.0, +0.5, +1.0
  final String note;

  const StudentNotebookEntry({
    this.delta = 0.0,
    this.note = '',
  });

  bool get isEmpty => delta.abs() < 0.01 && note.trim().isEmpty;

  Map<String, dynamic> toJson() => {
        'delta': delta,
        'note': note,
      };

  factory StudentNotebookEntry.fromJson(Map<String, dynamic> m) {
    final rawDelta = m['delta'];
    final d = rawDelta is num
        ? rawDelta.toDouble()
        : double.tryParse((rawDelta ?? '0').toString()) ?? 0.0;
    return StudentNotebookEntry(
      delta: d.clamp(-1.5, 1.5),
      note: (m['note'] ?? '').toString(),
    );
  }
}

/// Bảng điểm nguồn dùng để đối chiếu
class ReferenceSourceSheet {
  final String id;
  final String label;
  final String kind; // 'prev_sem' | 'prev_year' | 'related_subject'
  final String subjectName;
  final String className;
  final String semester;
  final bool isCommentOnly;
  final Map<String, double> dtbByFullKey;
  final Map<String, double> dtbByNameKey;
  final Map<String, String> ratingByFullKey;
  final Map<String, String> ratingByNameKey;
  final int totalRows;

  const ReferenceSourceSheet({
    required this.id,
    required this.label,
    required this.kind,
    required this.subjectName,
    required this.className,
    required this.semester,
    required this.isCommentOnly,
    required this.dtbByFullKey,
    required this.dtbByNameKey,
    required this.ratingByFullKey,
    required this.ratingByNameKey,
    required this.totalRows,
  });

  double? lookupDtb(GradeStudentRow row) {
    final fk = GradeCalibrationService.studentFullKey(row.hoTen, row.ngaySinh);
    if (dtbByFullKey.containsKey(fk)) return dtbByFullKey[fk];
    final nk = GradeCalibrationService.studentNameKey(row.hoTen);
    return dtbByNameKey[nk];
  }

  String lookupRating(GradeStudentRow row) {
    final fk = GradeCalibrationService.studentFullKey(row.hoTen, row.ngaySinh);
    if (ratingByFullKey.containsKey(fk)) return ratingByFullKey[fk]!;
    final nk = GradeCalibrationService.studentNameKey(row.hoTen);
    return ratingByNameKey[nk] ?? '';
  }
}

/// Thống kê phân loại chuẩn TT 22/2021
class QuotaSummary {
  final int total;
  final int scored;
  final int xuatSac; // >= 9.0 (tập con của Tốt)
  final int tot; // >= 8.0
  final int kha; // 6.5 - 7.9
  final int dat; // 5.0 - 6.4
  final int chuaDat; // < 5.0
  final int unscored;

  const QuotaSummary({
    required this.total,
    required this.scored,
    required this.xuatSac,
    required this.tot,
    required this.kha,
    required this.dat,
    required this.chuaDat,
    required this.unscored,
  });

  double pct(int count) => scored <= 0 ? 0.0 : (count * 100.0 / scored);

  double get xuatSacPct => pct(xuatSac);
  double get totPct => pct(tot);
  double get khaPct => pct(kha);
  double get datPct => pct(dat);
  double get chuaDatPct => pct(chuaDat);

  factory QuotaSummary.fromScores({
    required List<double?> dtbs,
    required List<String> ratings,
    required bool isCommentOnly,
  }) {
    final total = isCommentOnly ? ratings.length : dtbs.length;
    int scored = 0;
    int xs = 0;
    int tot = 0;
    int kha = 0;
    int dat = 0;
    int cd = 0;
    int unscored = 0;

    if (isCommentOnly) {
      for (final r in ratings) {
        final u = r.trim().toUpperCase();
        if (u == 'Đ') {
          scored++;
          dat++;
        } else if (u == 'CĐ' || u == 'CD') {
          scored++;
          cd++;
        } else {
          unscored++;
        }
      }
    } else {
      for (final v in dtbs) {
        if (v == null) {
          unscored++;
          continue;
        }
        scored++;
        if (v >= 8.0) {
          tot++;
          if (v >= 9.0) xs++;
        } else if (v >= 6.5) {
          kha++;
        } else if (v >= 5.0) {
          dat++;
        } else {
          cd++;
        }
      }
    }

    return QuotaSummary(
      total: total,
      scored: scored,
      xuatSac: xs,
      tot: tot,
      kha: kha,
      dat: dat,
      chuaDat: cd,
      unscored: unscored,
    );
  }
}

/// Kết quả xem trước cân đối cho từng học sinh
class CalibrationRowResult {
  final int studentIndex;
  final String hoTen;
  final String ngaySinh;
  final double? currentDtb;
  final String currentRating;
  final double? refScore;
  final Map<String, double> refBreakdown;
  final double notebookDelta;
  final String notebookNote;
  final double? deviation;
  final bool isDeviated;
  final double? targetDtb;
  final List<String> proposedTx;
  final String proposedGk;
  final String proposedCk;
  final double? proposedDtb;
  final String proposedRating;
  final bool changed;
  final bool nudgedForQuota;
  final String reasonTag;

  const CalibrationRowResult({
    required this.studentIndex,
    required this.hoTen,
    required this.ngaySinh,
    required this.currentDtb,
    required this.currentRating,
    required this.refScore,
    required this.refBreakdown,
    required this.notebookDelta,
    required this.notebookNote,
    required this.deviation,
    required this.isDeviated,
    required this.targetDtb,
    required this.proposedTx,
    required this.proposedGk,
    required this.proposedCk,
    required this.proposedDtb,
    required this.proposedRating,
    required this.changed,
    required this.nudgedForQuota,
    required this.reasonTag,
  });
}

class CalibrationRunResult {
  final List<CalibrationRowResult> rows;
  final QuotaSummary currentStats;
  final QuotaSummary proposedStats;
  final int changedCount;
  final int deviatedCount;
  final int nudgedCount;

  const CalibrationRunResult({
    required this.rows,
    required this.currentStats,
    required this.proposedStats,
    required this.changedCount,
    required this.deviatedCount,
    required this.nudgedCount,
  });
}

/// Kết quả quét nguồn đối chiếu cục bộ
class LocalReferenceDiscovery {
  final ReferenceSourceSheet? prevSemesterSheet;
  final ReferenceSourceSheet? prevYearSheet;
  final List<ReferenceSourceSheet> relatedSubjectSheets;

  const LocalReferenceDiscovery({
    this.prevSemesterSheet,
    this.prevYearSheet,
    this.relatedSubjectSheets = const <ReferenceSourceSheet>[],
  });
}

class GradeCalibrationService {
  GradeCalibrationService._();
  static final GradeCalibrationService instance = GradeCalibrationService._();

  static const String _kConfigPrefix = 'dnt_grade_calib_cfg_v1_';
  static const String _kNotebookPrefix = 'dnt_grade_notebook_v1_';
  static const String _kUndoPrefix = 'dnt_grade_calib_undo_v1_';

  static String studentNameKey(String hoTen) {
    return OfflineCacheService.normalizeVn(hoTen)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String studentFullKey(String hoTen, String ngaySinh) {
    final name = studentNameKey(hoTen);
    final dob = GradeStudentRow.formatDob(ngaySinh).trim();
    return dob.isEmpty ? name : '$name|$dob';
  }

  static double roundToStep(double value, double step) {
    final clamped = value.clamp(0.0, 10.0);
    final s = step <= 0 ? 0.5 : step;
    final stepped = ((clamped / s) + 1e-9).round() * s;
    return stepped.clamp(0.0, 10.0);
  }

  static String formatScore(double value, double step) {
    final v = roundToStep(value, step);
    if ((v - v.roundToDouble()).abs() < 0.001) {
      return v.round().toString();
    }
    if ((v * 10 - (v * 10).roundToDouble()).abs() < 0.001) {
      return v.toStringAsFixed(1);
    }
    return v.toStringAsFixed(2);
  }

  static String ratingLabelForDtb(double? dtb) {
    if (dtb == null) return '';
    if (dtb >= 9.0) return 'XS';
    if (dtb >= 8.0) return 'Tốt';
    if (dtb >= 6.5) return 'Khá';
    if (dtb >= 5.0) return 'Đạt';
    return 'CĐ';
  }

  String _scopeKey(String namHoc, String className, String subjectName) {
    final y = namHoc.trim().isEmpty ? 'cur' : namHoc.trim();
    final c = className.trim();
    final s = subjectName.trim();
    return '${y}_${c}_$s';
  }

  Future<CalibrationConfig> loadConfig({
    required String namHoc,
    required String className,
    required String subjectName,
  }) async {
    final defaultTx = TeacherGradebookService.minTxForSubject(subjectName);
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs
          .getString('$_kConfigPrefix${_scopeKey(namHoc, className, subjectName)}');
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return CalibrationConfig.fromJson(
            Map<String, dynamic>.from(decoded),
            defaultTxCols: defaultTx,
          );
        }
      }
    } catch (_) {}
    return CalibrationConfig(txColsToFill: defaultTx);
  }

  Future<void> saveConfig({
    required String namHoc,
    required String className,
    required String subjectName,
    required CalibrationConfig config,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_kConfigPrefix${_scopeKey(namHoc, className, subjectName)}',
        jsonEncode(config.toJson()),
      );
    } catch (_) {}
  }

  Future<Map<String, StudentNotebookEntry>> loadNotebook({
    required String namHoc,
    required String className,
    required String subjectName,
  }) async {
    final out = <String, StudentNotebookEntry>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(
          '$_kNotebookPrefix${_scopeKey(namHoc, className, subjectName)}');
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is Map) {
              final entry =
                  StudentNotebookEntry.fromJson(Map<String, dynamic>.from(v));
              if (!entry.isEmpty) {
                out[k.toString()] = entry;
              }
            }
          });
        }
      }
    } catch (_) {}
    return out;
  }

  Future<void> saveNotebook({
    required String namHoc,
    required String className,
    required String subjectName,
    required Map<String, StudentNotebookEntry> notebook,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = <String, dynamic>{};
      notebook.forEach((k, v) {
        if (!v.isEmpty) {
          map[k] = v.toJson();
        }
      });
      await prefs.setString(
        '$_kNotebookPrefix${_scopeKey(namHoc, className, subjectName)}',
        jsonEncode(map),
      );
    } catch (_) {}
  }

  Future<void> saveUndoSnapshot(GradebookSheet sheet) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Deep-clone toàn bộ snapshot (rows, revision, updatedAt, rubric, OMR) để Undo khôi phục 100%
      final snapshotMap = Map<String, dynamic>.from(sheet.toJson());
      snapshotMap['rows'] = sheet.rows.map((r) => r.toJson()).toList();
      await prefs.setString(
        '$_kUndoPrefix${sheet.storageKey}',
        jsonEncode(snapshotMap),
      );
    } catch (_) {}
  }

  Future<bool> hasUndoSnapshot(GradebookSheet sheet) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_kUndoPrefix${sheet.storageKey}');
      return raw != null && raw.trim().isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<GradebookSheet?> popUndoSnapshot(GradebookSheet sheet) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = '$_kUndoPrefix${sheet.storageKey}';
      final raw = prefs.getString(key);
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final restored =
          GradebookSheet.fromJson(Map<String, dynamic>.from(decoded));
      await prefs.remove(key);
      return restored;
    } catch (_) {
      return null;
    }
  }

  ReferenceSourceSheet buildReferenceFromSheet({
    required GradebookSheet sheet,
    required String kind,
    required String label,
  }) {
    final dtbFull = <String, double>{};
    final dtbName = <String, double>{};
    final ratFull = <String, String>{};
    final ratName = <String, String>{};
    final minTx = TeacherGradebookService.minTxForSubject(sheet.subjectName);

    for (final row in sheet.rows) {
      final fk = studentFullKey(row.hoTen, row.ngaySinh);
      final nk = studentNameKey(row.hoTen);
      if (sheet.isCommentOnly) {
        final r = row.computeCommentRating(requireComplete: false, minTx: minTx);
        if (r.isNotEmpty) {
          ratFull[fk] = r;
          ratName.putIfAbsent(nk, () => r);
          // Quy đổi nhẹ sang thang số chỉ dùng làm tham khảo phụ nếu cần
          final approx = r == 'Đ' ? 7.5 : 4.0;
          dtbFull[fk] = approx;
          dtbName.putIfAbsent(nk, () => approx);
        }
      } else {
        final dtb = row.computeDtb(requireComplete: false, minTx: minTx);
        if (dtb != null) {
          dtbFull[fk] = dtb;
          dtbName.putIfAbsent(nk, () => dtb);
          final rl = ratingLabelForDtb(dtb);
          ratFull[fk] = rl;
          ratName.putIfAbsent(nk, () => rl);
        }
      }
    }

    return ReferenceSourceSheet(
      id: '${kind}_${sheet.storageKey}',
      label: label,
      kind: kind,
      subjectName: sheet.subjectName,
      className: sheet.className,
      semester: sheet.semester,
      isCommentOnly: sheet.isCommentOnly,
      dtbByFullKey: dtbFull,
      dtbByNameKey: dtbName,
      ratingByFullKey: ratFull,
      ratingByNameKey: ratName,
      totalRows: sheet.rows.length,
    );
  }

  /// Tự động tìm bảng điểm đối chiếu đã lưu cục bộ:
  /// - HK1 (nếu đang ở HK2)
  /// - Các môn khác của cùng lớp (ưu tiên cùng học kỳ, fallback HK1)
  /// - Lớp khối dưới năm trước (khớp >= 30% học sinh theo họ tên + ngày sinh)
  Future<LocalReferenceDiscovery> discoverLocalReferences({
    required GradebookSheet currentSheet,
    GradebookSheet? knownHk1Sheet,
  }) async {
    final allSaved = await TeacherGradebookService.instance.loadAllSavedSheets();
    final curCls = currentSheet.className.trim().toLowerCase();
    final curSub = currentSheet.subjectName.trim().toLowerCase();
    final curSem = currentSheet.semester.trim().toUpperCase();

    ReferenceSourceSheet? prevSem;
    if (curSem == 'HK2' && knownHk1Sheet != null && knownHk1Sheet.totalFilledCells > 0) {
      prevSem = buildReferenceFromSheet(
        sheet: knownHk1Sheet,
        kind: 'prev_sem',
        label: 'HK1 • ${knownHk1Sheet.subjectName}',
      );
    }

    final relatedBySubject = <String, GradebookSheet>{};
    final currentKeys = currentSheet.rows
        .map((r) => studentNameKey(r.hoTen))
        .where((k) => k.isNotEmpty)
        .toSet();

    GradebookSheet? bestPrevYear;
    int bestPrevYearOverlap = 0;

    for (final s in allSaved) {
      if (s.totalFilledCells <= 0) continue;
      final sCls = s.className.trim().toLowerCase();
      final sSub = s.subjectName.trim().toLowerCase();
      final sSem = s.semester.trim().toUpperCase();

      // 1. Học kỳ trước (cùng lớp, cùng môn, HK1 khi đang ở HK2)
      if (prevSem == null &&
          curSem == 'HK2' &&
          sCls == curCls &&
          sSub == curSub &&
          sSem == 'HK1') {
        prevSem = buildReferenceFromSheet(
          sheet: s,
          kind: 'prev_sem',
          label: 'HK1 • ${s.subjectName}',
        );
        continue;
      }

      // 2. Các môn liên quan của cùng lớp
      if (sCls == curCls && sSub != curSub) {
        final existing = relatedBySubject[sSub];
        if (existing == null ||
            (sSem == curSem && existing.semester.toUpperCase() != curSem)) {
          relatedBySubject[sSub] = s;
        }
        continue;
      }

      // 3. Năm học trước: khác lớp nhưng cùng môn và trùng học sinh (khối dưới lên lớp)
      if (sCls != curCls && sSub == curSub && currentKeys.isNotEmpty) {
        int overlap = 0;
        for (final r in s.rows) {
          if (currentKeys.contains(studentNameKey(r.hoTen))) {
            overlap++;
          }
        }
        final minNeeded = math.max(3, (currentKeys.length * 0.3).round());
        if (overlap >= minNeeded && overlap > bestPrevYearOverlap) {
          bestPrevYearOverlap = overlap;
          bestPrevYear = s;
        }
      }
    }

    final relatedRefs = relatedBySubject.values
        .map((s) => buildReferenceFromSheet(
              sheet: s,
              kind: 'related_subject',
              label: '${s.subjectName} (${s.semester})',
            ))
        .toList()
      ..sort((a, b) => a.subjectName.compareTo(b.subjectName));

    ReferenceSourceSheet? prevYearRef;
    if (bestPrevYear != null) {
      prevYearRef = buildReferenceFromSheet(
        sheet: bestPrevYear,
        kind: 'prev_year',
        label: 'Năm trước • ${bestPrevYear.className} (${bestPrevYear.semester})',
      );
    }

    return LocalReferenceDiscovery(
      prevSemesterSheet: prevSem,
      prevYearSheet: prevYearRef,
      relatedSubjectSheets: relatedRefs,
    );
  }

  /// Chạy thuật toán đối chiếu, cân đối chỉ tiêu TT 22 và cấy điểm tự nhiên
  CalibrationRunResult runCalibration({
    required GradebookSheet sheet,
    required CalibrationConfig config,
    required Map<String, StudentNotebookEntry> notebook,
    ReferenceSourceSheet? prevSemesterSheet,
    ReferenceSourceSheet? prevYearSheet,
    List<ReferenceSourceSheet> relatedSubjectSheets = const <ReferenceSourceSheet>[],
  }) {
    final rows = sheet.rows;
    final minTx = TeacherGradebookService.minTxForSubject(sheet.subjectName);
    final nTx = config.txColsToFill.clamp(2, GradeStudentRow.maxTxCols);

    final selectedRelated = relatedSubjectSheets
        .where((s) => config.selectedRelatedSubjects.contains(s.subjectName))
        .toList();

    // Bước 1: Tính điểm hiện tại, điểm đối chiếu BaseRef và mục tiêu thô cho từng HS
    final currentDtbs = <double?>[];
    final currentRatings = <String>[];
    final refScores = <double?>[];
    final refBreakdowns = <Map<String, double>>[];
    final rawTargets = <double?>[];
    final nbDeltas = <double>[];
    final nbNotes = <String>[];

    // Tính trung vị hiện tại làm fallback an toàn nếu HS hoàn toàn không có nguồn đối chiếu
    final existingNumeric = <double>[];
    for (final r in rows) {
      final d = r.computeDtb(requireComplete: false, minTx: minTx);
      if (d != null) existingNumeric.add(d);
    }
    existingNumeric.sort();
    final fallbackMedian = existingNumeric.isEmpty
        ? 7.2
        : existingNumeric[existingNumeric.length ~/ 2];

    for (int i = 0; i < rows.length; i++) {
      final r = rows[i];
      final curDtb = sheet.isCommentOnly
          ? null
          : r.computeDtb(requireComplete: false, minTx: minTx);
      final curRat = sheet.isCommentOnly
          ? r.computeCommentRating(requireComplete: false, minTx: minTx)
          : ratingLabelForDtb(curDtb);
      currentDtbs.add(curDtb);
      currentRatings.add(curRat);

      final breakdown = <String, double>{};
      double weightedSum = 0.0;
      double totalWeight = 0.0;

      if (config.usePrevSemester && prevSemesterSheet != null) {
        final v = prevSemesterSheet.lookupDtb(r);
        if (v != null && config.weightPrevSemester > 0) {
          breakdown['HK trước'] = v;
          weightedSum += v * config.weightPrevSemester;
          totalWeight += config.weightPrevSemester;
        }
      }

      if (config.usePrevYear && prevYearSheet != null) {
        final v = prevYearSheet.lookupDtb(r);
        if (v != null && config.weightPrevYear > 0) {
          breakdown['Năm trước'] = v;
          weightedSum += v * config.weightPrevYear;
          totalWeight += config.weightPrevYear;
        }
      }

      if (config.useRelatedSubjects &&
          selectedRelated.isNotEmpty &&
          config.weightRelatedSubjects > 0) {
        double relSum = 0.0;
        int relCnt = 0;
        for (final rs in selectedRelated) {
          final v = rs.lookupDtb(r);
          if (v != null) {
            breakdown[rs.subjectName] = v;
            relSum += v;
            relCnt++;
          }
        }
        if (relCnt > 0) {
          final relAvg = relSum / relCnt;
          weightedSum += relAvg * config.weightRelatedSubjects;
          totalWeight += config.weightRelatedSubjects;
        }
      }

      final baseRef = totalWeight > 0
          ? GradeStudentRow.round1(weightedSum / totalWeight)
          : null;
      refScores.add(baseRef);
      refBreakdowns.add(breakdown);

      final fk = studentFullKey(r.hoTen, r.ngaySinh);
      final nk = studentNameKey(r.hoTen);
      final nbEntry = notebook[fk] ?? notebook[nk] ?? const StudentNotebookEntry();
      final delta = config.useNotebook ? nbEntry.delta : 0.0;
      nbDeltas.add(delta);
      nbNotes.add(nbEntry.note);

      // Tạo độ dao động tự nhiên nhỏ mang dấu ấn GV (ổn định theo tên HS + môn)
      final jitter = _deterministicJitter(r.hoTen, sheet.subjectName, 0.2);
      final anchorBase = baseRef ?? curDtb ?? fallbackMedian;
      final rawTarget =
          GradeStudentRow.round1((anchorBase + delta + config.teacherOffset + jitter).clamp(0.0, 10.0));
      rawTargets.add(rawTarget);
    }

    // Bước 2: Cân đối chỉ tiêu TT 22/2021 bằng cách chỉ đẩy nhẹ HS vùng biên
    final adjustedTargets = List<double?>.from(rawTargets);
    final nudgedFlags = List<bool>.filled(rows.length, false);
    if (!sheet.isCommentOnly && rows.isNotEmpty) {
      _applyBoundaryQuotaCalibration(
        targets: adjustedTargets,
        nudgedFlags: nudgedFlags,
        config: config,
      );
    }

    // Bước 3: Cấy điểm từng cột theo công thức TT 22, tôn trọng Anchor Lock, làm tròn riêng từng cột & maxSpread
    final outRows = <CalibrationRowResult>[];
    final proposedDtbs = <double?>[];
    final proposedRatings = <String>[];
    int changedCount = 0;
    int deviatedCount = 0;
    int nudgedCount = 0;

    for (int i = 0; i < rows.length; i++) {
      final r = rows[i];
      final curDtb = currentDtbs[i];
      final curRat = currentRatings[i];
      final ref = refScores[i];
      final target = adjustedTargets[i];
      final dev = (curDtb != null && ref != null)
          ? GradeStudentRow.round1(curDtb - ref)
          : null;
      final isDev = dev != null && dev.abs() >= config.deviationThreshold;
      if (isDev) deviatedCount++;
      if (nudgedFlags[i]) nudgedCount++;

      List<String> propTx;
      String propGk;
      String propCk;
      double? propDtb;
      String propRat;

      if (sheet.isCommentOnly) {
        final solved = _solveCommentRow(
          row: r,
          targetDtb: target ?? 7.0,
          nTx: nTx,
          config: config,
        );
        propTx = solved.tx;
        propGk = solved.gk;
        propCk = solved.ck;
        final tmp = GradeStudentRow(
          hoTen: r.hoTen,
          ngaySinh: r.ngaySinh,
          tx: propTx,
          gk: propGk,
          ck: propCk,
        );
        propDtb = null;
        propRat = tmp.computeCommentRating(requireComplete: false, minTx: minTx);
      } else {
        final solved = _solveNumericRow(
          row: r,
          targetDtb: target ?? fallbackMedian,
          nTx: nTx,
          config: config,
          subjectName: sheet.subjectName,
        );
        propTx = solved.tx;
        propGk = solved.gk;
        propCk = solved.ck;
        final tmp = GradeStudentRow(
          hoTen: r.hoTen,
          ngaySinh: r.ngaySinh,
          tx: propTx,
          gk: propGk,
          ck: propCk,
        );
        propDtb = tmp.computeDtb(requireComplete: false, minTx: minTx);
        propRat = ratingLabelForDtb(propDtb);
      }

      proposedDtbs.add(propDtb);
      proposedRatings.add(propRat);

      bool changed = propGk != r.gk || propCk != r.ck;
      if (!changed) {
        for (int c = 0; c < GradeStudentRow.maxTxCols; c++) {
          if (propTx[c] != r.tx[c]) {
            changed = true;
            break;
          }
        }
      }
      if (changed) changedCount++;

      String reason = '';
      if (nudgedFlags[i]) {
        reason = 'Cân biên chỉ tiêu TT22';
      } else if (nbDeltas[i].abs() >= 0.01) {
        reason = 'Theo sổ tay (${nbDeltas[i] > 0 ? '+' : ''}${nbDeltas[i].toStringAsFixed(1)})';
      } else if (ref != null) {
        reason = 'Theo đối chiếu';
      } else {
        reason = 'Theo mặt bằng lớp';
      }

      outRows.add(CalibrationRowResult(
        studentIndex: i,
        hoTen: r.hoTen,
        ngaySinh: r.ngaySinh,
        currentDtb: curDtb,
        currentRating: curRat,
        refScore: ref,
        refBreakdown: refBreakdowns[i],
        notebookDelta: nbDeltas[i],
        notebookNote: nbNotes[i],
        deviation: dev,
        isDeviated: isDev,
        targetDtb: target,
        proposedTx: propTx,
        proposedGk: propGk,
        proposedCk: propCk,
        proposedDtb: propDtb,
        proposedRating: propRat,
        changed: changed,
        nudgedForQuota: nudgedFlags[i],
        reasonTag: reason,
      ));
    }

    return CalibrationRunResult(
      rows: outRows,
      currentStats: QuotaSummary.fromScores(
        dtbs: currentDtbs,
        ratings: currentRatings,
        isCommentOnly: sheet.isCommentOnly,
      ),
      proposedStats: QuotaSummary.fromScores(
        dtbs: proposedDtbs,
        ratings: proposedRatings,
        isCommentOnly: sheet.isCommentOnly,
      ),
      changedCount: changedCount,
      deviatedCount: deviatedCount,
      nudgedCount: nudgedCount,
    );
  }

  /// Chỉ đẩy nhẹ học sinh ở vùng biên (chênh <= 0.4 điểm) để tiến sát chỉ tiêu TT 22
  void _applyBoundaryQuotaCalibration({
    required List<double?> targets,
    required List<bool> nudgedFlags,
    required CalibrationConfig config,
  }) {
    final n = targets.length;
    if (n == 0) return;

    void nudgeThreshold({
      required double threshold,
      required int desiredAtOrAbove,
      required double upBand,
      required double downBand,
    }) {
      int currentAtOrAbove = 0;
      for (final t in targets) {
        if (t != null && t >= threshold) currentAtOrAbove++;
      }

      if (currentAtOrAbove < desiredAtOrAbove) {
        // Thiếu: đẩy nhẹ HS sát ngưỡng dưới [threshold - upBand, threshold - 0.1] lên threshold
        final needed = desiredAtOrAbove - currentAtOrAbove;
        final candidates = <int>[];
        for (int i = 0; i < n; i++) {
          final v = targets[i];
          if (v != null && v < threshold && v >= threshold - upBand) {
            candidates.add(i);
          }
        }
        candidates.sort((a, b) => targets[b]!.compareTo(targets[a]!));
        for (int k = 0; k < math.min(needed, candidates.length); k++) {
          final idx = candidates[k];
          targets[idx] = threshold;
          nudgedFlags[idx] = true;
        }
      } else if (currentAtOrAbove > desiredAtOrAbove) {
        // Thừa: hạ nhẹ HS sát ngưỡng trên [threshold, threshold + downBand] xuống threshold - 0.1
        final excess = currentAtOrAbove - desiredAtOrAbove;
        final candidates = <int>[];
        for (int i = 0; i < n; i++) {
          final v = targets[i];
          if (v != null && v >= threshold && v <= threshold + downBand) {
            candidates.add(i);
          }
        }
        candidates.sort((a, b) => targets[a]!.compareTo(targets[b]!));
        for (int k = 0; k < math.min(excess, candidates.length); k++) {
          final idx = candidates[k];
          targets[idx] = GradeStudentRow.round1(threshold - 0.1);
          nudgedFlags[idx] = true;
        }
      }
    }

    // 1. Ngưỡng Xuất sắc (>= 9.0) nếu GV bật
    if (config.enableXuatSacTarget) {
      final desiredXs = (n * config.targetXuatSacPct / 100.0).round();
      nudgeThreshold(
        threshold: 9.0,
        desiredAtOrAbove: desiredXs,
        upBand: 0.3,
        downBand: 0.2,
      );
    }

    // 2. Ngưỡng Tốt (>= 8.0)
    final desiredTot = (n * config.targetTotPct / 100.0).round();
    nudgeThreshold(
      threshold: 8.0,
      desiredAtOrAbove: desiredTot,
      upBand: 0.4,
      downBand: 0.2,
    );

    // 3. Ngưỡng Khá trở lên (>= 6.5)
    final desiredKhaPlus =
        (n * (config.targetTotPct + config.targetKhaPct) / 100.0).round();
    nudgeThreshold(
      threshold: 6.5,
      desiredAtOrAbove: desiredKhaPlus,
      upBand: 0.4,
      downBand: 0.2,
    );

    // 4. Ngưỡng Đạt trở lên (>= 5.0)
    final desiredDatPlus =
        (n * (100.0 - config.targetChuaDatPct) / 100.0).round();
    nudgeThreshold(
      threshold: 5.0,
      desiredAtOrAbove: desiredDatPlus,
      upBand: 0.4,
      downBand: 0.2,
    );
  }

  _SolvedColumns _solveCommentRow({
    required GradeStudentRow row,
    required double targetDtb,
    required int nTx,
    required CalibrationConfig config,
  }) {
    final targetVal = targetDtb >= 5.0 ? 'Đ' : 'CĐ';
    final tx = List<String>.from(row.tx);
    for (int c = 0; c < nTx; c++) {
      final locked = config.lockExistingCells && tx[c].trim().isNotEmpty;
      if (!locked) {
        tx[c] = targetVal;
      }
    }
    final gkLocked =
        config.lockGk || (config.lockExistingCells && row.gk.trim().isNotEmpty);
    final ckLocked =
        config.lockCk || (config.lockExistingCells && row.ck.trim().isNotEmpty);

    return _SolvedColumns(
      tx: tx,
      gk: gkLocked ? row.gk : targetVal,
      ck: ckLocked ? row.ck : targetVal,
    );
  }

  _SolvedColumns _solveNumericRow({
    required GradeStudentRow row,
    required double targetDtb,
    required int nTx,
    required CalibrationConfig config,
    required String subjectName,
  }) {
    // Khởi tạo danh sách ô [tx0..tx(nTx-1), gk, ck] với hệ số [1..1, 2, 3]
    final totalSlots = nTx + 2;
    final values = List<double>.filled(totalSlots, 0.0);
    final locked = List<bool>.filled(totalSlots, false);
    final steps = List<double>.filled(totalSlots, config.txStep);
    final weights = List<double>.filled(totalSlots, 1.0);

    steps[nTx] = config.gkStep;
    weights[nTx] = 2.0;
    steps[nTx + 1] = config.ckStep;
    weights[nTx + 1] = 3.0;

    final lockedValues = <double>[];

    for (int c = 0; c < nTx; c++) {
      final rawCell = row.tx[c].trim();
      final existing = GradeStudentRow.parseScore(rawCell);
      if (config.lockExistingCells && rawCell.isNotEmpty) {
        locked[c] = true;
        if (existing != null) {
          values[c] = existing;
          lockedValues.add(existing);
        } else {
          values[c] = -1.0;
        }
      }
    }
    final existingGk = GradeStudentRow.parseScore(row.gk);
    if (existingGk != null && (config.lockExistingCells || config.lockGk)) {
      values[nTx] = existingGk;
      locked[nTx] = true;
      lockedValues.add(existingGk);
    } else if (config.lockGk && row.gk.trim().isEmpty) {
      // Nếu GV khóa GK nhưng GK đang trống -> giữ trống
      locked[nTx] = true;
      values[nTx] = -1.0;
    }

    final existingCk = GradeStudentRow.parseScore(row.ck);
    if (existingCk != null && (config.lockExistingCells || config.lockCk)) {
      values[nTx + 1] = existingCk;
      locked[nTx + 1] = true;
      lockedValues.add(existingCk);
    } else if (config.lockCk && row.ck.trim().isEmpty) {
      locked[nTx + 1] = true;
      values[nTx + 1] = -1.0;
    }

    // Xác định dải điểm an toàn [lowBound, highBound] để các cột không lệch nhau quá maxSpread
    final anchorCenter = lockedValues.isEmpty
        ? targetDtb
        : (lockedValues.reduce((a, b) => a + b) / lockedValues.length);
    final spreadHalf = config.maxSpread / 2.0;
    double lowBound = (math.min(targetDtb, anchorCenter) - spreadHalf).clamp(0.0, 10.0);
    double highBound = (math.max(targetDtb, anchorCenter) + spreadHalf).clamp(0.0, 10.0);
    if (highBound - lowBound < config.maxSpread) {
      final mid = (lowBound + highBound) / 2.0;
      lowBound = (mid - spreadHalf).clamp(0.0, 10.0);
      highBound = (mid + spreadHalf).clamp(0.0, 10.0);
    }

    // Khởi tạo giá trị tự nhiên ban đầu cho các ô chưa khóa (có biến thiên nhẹ giữa các cột)
    final seed = _hashString('${row.hoTen}|$subjectName');
    for (int i = 0; i < totalSlots; i++) {
      if (locked[i]) continue;
      // Tạo mẫu lệch nhẹ xen kẽ (-1, 0, +1) * 0.5*step để điểm không đều tăm tắp 1 số
      final pattern = ((seed + i * 7) % 3) - 1; // -1, 0, +1
      final gentleDelta = pattern * math.min(steps[i] * 0.5, spreadHalf * 0.6);
      final initVal = roundToStep(
        (targetDtb + gentleDelta).clamp(lowBound, highBound),
        steps[i],
      );
      values[i] = initVal;
    }

    double evalLoss() {
      double wSum = 0.0;
      double wTot = 0.0;
      double minV = 10.0;
      double maxV = 0.0;
      int cnt = 0;
      for (int i = 0; i < totalSlots; i++) {
        if (values[i] < 0) continue;
        wSum += values[i] * weights[i];
        wTot += weights[i];
        if (values[i] < minV) minV = values[i];
        if (values[i] > maxV) maxV = values[i];
        cnt++;
      }
      if (wTot <= 0) return 999.0;
      final dtb = GradeStudentRow.round1(wSum / wTot);
      final err = (dtb - targetDtb).abs();
      final actualSpread = cnt >= 2 ? (maxV - minV) : 0.0;
      final spreadPenalty =
          actualSpread > config.maxSpread ? (actualSpread - config.maxSpread) * 0.8 : 0.0;
      // Phạt rất nhẹ nếu mọi cột giống hệt nhau (ưu tiên tự nhiên khi sai số bằng nhau)
      final flatPenalty = (cnt >= 3 && actualSpread < 0.01 && targetDtb > 1.0 && targetDtb < 9.5)
          ? 0.02
          : 0.0;
      return err * 10.0 + spreadPenalty + flatPenalty;
    }

    // Tối ưu tọa độ cục bộ để ĐTB khớp tối đa targetDtb mà không vi phạm maxSpread & bước làm tròn
    for (int pass = 0; pass < 18; pass++) {
      bool improved = false;
      final baseLoss = evalLoss();
      if (baseLoss < 0.03) break;

      for (int i = 0; i < totalSlots; i++) {
        if (locked[i]) continue;
        final orig = values[i];
        final st = steps[i];
        double bestVal = orig;
        double bestLoss = evalLoss();

        for (final dir in const <double>[-1.0, 1.0]) {
          final cand = roundToStep(orig + dir * st, st);
          if (cand < lowBound - 0.01 || cand > highBound + 0.01) continue;
          values[i] = cand;
          final loss = evalLoss();
          if (loss + 1e-6 < bestLoss) {
            bestLoss = loss;
            bestVal = cand;
          }
        }
        values[i] = bestVal;
        if ((bestVal - orig).abs() > 1e-6) {
          improved = true;
        }
      }
      if (!improved) break;
    }

    // Xuất kết quả chuỗi
    final outTx = List<String>.from(row.tx);
    for (int c = 0; c < nTx; c++) {
      if (!locked[c]) {
        outTx[c] = formatScore(values[c], config.txStep);
      }
    }
    final outGk = locked[nTx]
        ? row.gk
        : formatScore(values[nTx], config.gkStep);
    final outCk = locked[nTx + 1]
        ? row.ck
        : formatScore(values[nTx + 1], config.ckStep);

    return _SolvedColumns(tx: outTx, gk: outGk, ck: outCk);
  }

  /// Áp dụng kết quả cân đối vào bản sao của bảng điểm (chỉ ô trống hoặc ghi đè ô không khóa)
  List<GradeStudentRow> buildAppliedRows({
    required GradebookSheet sheet,
    required CalibrationRunResult result,
    required CalibrationConfig config,
    required bool onlyEmptyCells,
  }) {
    final nTx = config.txColsToFill.clamp(2, GradeStudentRow.maxTxCols);
    final updated = <GradeStudentRow>[];

    for (int i = 0; i < sheet.rows.length; i++) {
      final orig = sheet.rows[i];
      if (i >= result.rows.length) {
        updated.add(GradeStudentRow.fromJson(orig.toJson()));
        continue;
      }
      final prop = result.rows[i];
      final newTx = List<String>.from(orig.tx);
      for (int c = 0; c < nTx; c++) {
        final origEmpty = orig.tx[c].trim().isEmpty;
        if (onlyEmptyCells) {
          if (origEmpty && prop.proposedTx[c].trim().isNotEmpty) {
            newTx[c] = prop.proposedTx[c];
          }
        } else {
          // Anchor Lock: tuyệt đối không ghi đè ô đã có điểm khi lockExistingCells = true
          final locked = config.lockExistingCells && !origEmpty;
          if (!locked && prop.proposedTx[c].trim().isNotEmpty) {
            newTx[c] = prop.proposedTx[c];
          }
        }
      }

      String newGk = orig.gk;
      if (onlyEmptyCells) {
        if (orig.gk.trim().isEmpty &&
            !config.lockGk &&
            prop.proposedGk.trim().isNotEmpty) {
          newGk = prop.proposedGk;
        }
      } else {
        final locked =
            config.lockGk || (config.lockExistingCells && orig.gk.trim().isNotEmpty);
        if (!locked && prop.proposedGk.trim().isNotEmpty) {
          newGk = prop.proposedGk;
        }
      }

      String newCk = orig.ck;
      if (onlyEmptyCells) {
        if (orig.ck.trim().isEmpty &&
            !config.lockCk &&
            prop.proposedCk.trim().isNotEmpty) {
          newCk = prop.proposedCk;
        }
      } else {
        final locked =
            config.lockCk || (config.lockExistingCells && orig.ck.trim().isNotEmpty);
        if (!locked && prop.proposedCk.trim().isNotEmpty) {
          newCk = prop.proposedCk;
        }
      }

      updated.add(GradeStudentRow(
        hoTen: orig.hoTen,
        ngaySinh: orig.ngaySinh,
        tx: newTx,
        gk: newGk,
        ck: newCk,
        diemThiLai: orig.diemThiLai,
        nhanXet: orig.nhanXet,
        ghiChuTam: orig.ghiChuTam,
        aiDetail: orig.aiDetail,
      ));
    }

    return updated;
  }

  static int _hashString(String s) {
    int h = 2166136261;
    for (int i = 0; i < s.length; i++) {
      h ^= s.codeUnitAt(i);
      h = (h * 16777619) & 0x7fffffff;
    }
    return h;
  }

  static double _deterministicJitter(
      String hoTen, String subjectName, double amplitude) {
    final h = _hashString('$hoTen|$subjectName');
    // Chuyển về [-1.0, +1.0]
    final norm = ((h % 1001) / 500.0) - 1.0;
    return norm * amplitude;
  }
}

class _SolvedColumns {
  final List<String> tx;
  final String gk;
  final String ck;

  const _SolvedColumns({
    required this.tx,
    required this.gk,
    required this.ck,
  });
}
