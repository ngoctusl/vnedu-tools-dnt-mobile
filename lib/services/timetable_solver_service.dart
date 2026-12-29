import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/timetable_builder_models.dart';

class TkbCurriculumGap {
  final TkbClassItem cls;
  final String subject;
  final int expectedPeriods;
  final int assignedPeriods;

  const TkbCurriculumGap({
    required this.cls,
    required this.subject,
    required this.expectedPeriods,
    required this.assignedPeriods,
  });

  int get missingPeriods =>
      (expectedPeriods - assignedPeriods).clamp(0, expectedPeriods).toInt();
}

class TkbGapProposal {
  final TkbClassItem cls;
  final String subject;
  final int periods;
  final String teacherId;
  final String teacherName;
  final int tier; // 1 = Cùng môn (chuẩn/tăng giờ), 2 = Kiêm nhiệm, 3 = Giữ chỗ [Chờ GV]
  final String reason;
  final bool isPlaceholder;

  const TkbGapProposal({
    required this.cls,
    required this.subject,
    required this.periods,
    required this.teacherId,
    required this.teacherName,
    required this.tier,
    required this.reason,
    this.isPlaceholder = false,
  });
}

class TkbMainDistributeResult {
  final List<TkbAssignment> generatedAssignments;
  final List<TkbCurriculumGap> remainingGaps;
  final Map<String, int> teacherLoads;

  const TkbMainDistributeResult({
    required this.generatedAssignments,
    required this.remainingGaps,
    required this.teacherLoads,
  });

  int get totalGeneratedPeriods => generatedAssignments.fold<int>(
        0,
        (s, a) => s + a.periodsPerWeek * (a.classIds.isEmpty ? 1 : a.classIds.length),
      );
}

class TkbGapPlanResult {
  final List<TkbCurriculumGap> gaps;
  final List<TkbGapProposal> proposals;
  final List<String> duplicateOverages;
  final List<TkbTeacherItem> createdPlaceholders;

  const TkbGapPlanResult({
    required this.gaps,
    required this.proposals,
    required this.duplicateOverages,
    required this.createdPlaceholders,
  });
}

class TimetableSolveResult {
  final List<TkbSlotEntry> entries;
  final int placedPeriods;
  final int totalRequestedPeriods;
  final int score;
  final int totalPenalty;
  final int relaxedCount;
  final List<String> warnings;

  const TimetableSolveResult({
    required this.entries,
    required this.placedPeriods,
    required this.totalRequestedPeriods,
    required this.score,
    this.totalPenalty = 0,
    this.relaxedCount = 0,
    required this.warnings,
  });
}

/// Một phương án xếp TKB để Ban Giám hiệu so sánh & lựa chọn.
class TkbCandidateOption {
  final String id;
  final String title;
  final String shortLabel;
  final String subtitle;
  final TimetableSolveResult result;
  final int teacherDaysOffCount;
  final int totalRealTeachers;
  final int teacherGapCount;
  final int heavyMorningPercent;
  final bool isFullySatisfied;
  final List<String> missingConstraints;

  const TkbCandidateOption({
    required this.id,
    required this.title,
    required this.shortLabel,
    required this.subtitle,
    required this.result,
    required this.teacherDaysOffCount,
    required this.totalRealTeachers,
    required this.teacherGapCount,
    required this.heavyMorningPercent,
    this.isFullySatisfied = false,
    this.missingConstraints = const [],
  });
}

/// Báo cáo thẩm định nhanh chất lượng TKB dành cho Ban Giám hiệu (BGH) trước khi ký ban hành.
class TkbBghAuditReport {
  final int totalEntries;
  final int lockedCount;
  final List<String> classSessionGapIssues;
  final int totalTeacherGaps;
  final List<String> topTeacherGapDetails;
  final int teachersWithDayOff;
  final int totalActiveTeachers;
  final List<String> teachersFullWeekNames;
  final List<String> peHealthViolations;
  final int heavyPeriod5Count;
  final List<String> teacherOverloadWarnings;
  final int placeholderPeriods;

  const TkbBghAuditReport({
    required this.totalEntries,
    required this.lockedCount,
    required this.classSessionGapIssues,
    required this.totalTeacherGaps,
    required this.topTeacherGapDetails,
    required this.teachersWithDayOff,
    required this.totalActiveTeachers,
    required this.teachersFullWeekNames,
    required this.peHealthViolations,
    required this.heavyPeriod5Count,
    required this.teacherOverloadWarnings,
    required this.placeholderPeriods,
  });

  bool get isReadyToSign =>
      classSessionGapIssues.isEmpty &&
      peHealthViolations.isEmpty &&
      placeholderPeriods == 0;
}

enum TkbMoveStatus {
  clean, // Xanh lá: Đổi/chuyển sạch 100%, không vi phạm cứng/mềm
  caution, // Vàng/Cam: Đổi được (kèm đổi dây chuyền hoặc có ảnh hưởng ràng buộc mềm)
  blocked, // Đỏ: Xung đột cứng không thể gỡ
}

class TkbMoveStep {
  final TkbSlotEntry original;
  final int toDay;
  final String toSession;
  final int toPeriod;

  const TkbMoveStep({
    required this.original,
    required this.toDay,
    required this.toSession,
    required this.toPeriod,
  });

  String describe() {
    final tName = tkbCleanTeacherName(original.teacherName);
    final tPart = tName.isNotEmpty ? ' ($tName)' : '';
    return '${original.className} • ${original.gridSubjectLabel}$tPart: '
        '${tkbDayShort(original.day)} ${tkbSessionLabel(original.session)} T${original.period} → '
        '${tkbDayShort(toDay)} ${tkbSessionLabel(toSession)} T$toPeriod';
  }
}

class TkbTeacherLoadSummary {
  final String teacherId;
  final String teacherName;
  final int periods;
  final int standardPeriods;
  final int reductionPeriods;
  final int overtimeCap;
  final int distinctGrades;
  final int classCount;
  final String subjectsSummary;
  final String schoolRole;
  final bool isPlaceholder;

  const TkbTeacherLoadSummary({
    required this.teacherId,
    required this.teacherName,
    required this.periods,
    required this.standardPeriods,
    this.reductionPeriods = 0,
    required this.overtimeCap,
    required this.distinctGrades,
    required this.classCount,
    required this.subjectsSummary,
    this.schoolRole = '',
    this.isPlaceholder = false,
  });
}

class TkbPccmOptimizeResult {
  final List<TkbAssignment> assignments;
  final List<TkbTeacherItem> updatedTeachers;
  final List<TkbGradeCurriculumRule> updatedGradeCurricula;
  final List<TkbTeacherLoadSummary> teacherSummaries;
  final int totalRequiredPeriods;
  final int mainSubjectPeriods;
  final int crossSubjectPeriods;
  final int placeholderPeriods;
  final int beforeRowCount;

  const TkbPccmOptimizeResult({
    required this.assignments,
    required this.updatedTeachers,
    required this.updatedGradeCurricula,
    required this.teacherSummaries,
    required this.totalRequiredPeriods,
    required this.mainSubjectPeriods,
    required this.crossSubjectPeriods,
    required this.placeholderPeriods,
    required this.beforeRowCount,
  });
}

class TkbMovePlan {
  final TkbMoveStatus status;
  final List<TkbMoveStep> steps;
  final List<String> hardIssues;
  final List<String> softImpacts;
  final bool isChainSwap;
  final bool outOfFrame;

  const TkbMovePlan({
    required this.status,
    required this.steps,
    required this.hardIssues,
    required this.softImpacts,
    this.isChainSwap = false,
    this.outOfFrame = false,
  });
}

class _TimeSlot {
  final int day;
  final String session;
  final int period;
  final int maxPeriodInSession;

  const _TimeSlot({
    required this.day,
    required this.session,
    required this.period,
    required this.maxPeriodInSession,
  });

  String get key => '$day|$session|$period';
}

class _TeachUnit {
  final String classId;
  final String className;
  final String grade;
  final String teacherId;
  final String teacherName;
  final String subject;
  final String subSubject;
  final int length; // 1 = tiết đơn, 2 = tiết đôi (KT 2 tiết / thực hành)
  final String roomGroup;
  final String preferredSession;
  final String campus;
  int priority;

  _TeachUnit({
    required this.classId,
    required this.className,
    required this.grade,
    required this.teacherId,
    required this.teacherName,
    required this.subject,
    this.subSubject = '',
    required this.length,
    required this.roomGroup,
    required this.preferredSession,
    required this.campus,
    this.priority = 0,
  });
}

/// Báo cáo dự trù khả thi tức thì (< 5ms) bằng công thức toán học trước khi chạy bộ giải.
class TkbFeasibilityReport {
  final int feasibilityPercent; // 0..100
  final String statusLabel;
  final bool hasHardBlocker;
  final int totalRequestedPeriods;
  final int maxClassLoadPercent;
  final int maxTeacherLoadPercent;
  final int maxResourceLoadPercent;
  final List<String> blockers; // Vi phạm bất đẳng thức cứng (chắc chắn thiếu tiết nếu không sửa)
  final List<String> tightWarnings; // Sát trần (>= 85% tải) - dễ phải nới ràng buộc mềm
  final List<String> formulaSummary; // Tóm tắt thông số toán học

  const TkbFeasibilityReport({
    required this.feasibilityPercent,
    required this.statusLabel,
    required this.hasHardBlocker,
    required this.totalRequestedPeriods,
    required this.maxClassLoadPercent,
    required this.maxTeacherLoadPercent,
    required this.maxResourceLoadPercent,
    this.blockers = const [],
    this.tightWarnings = const [],
    this.formulaSummary = const [],
  });
}

/// Tham số đóng gói bất biến để chạy bộ giải TKB trên Background Isolate (không bao giờ treo UI).
class TkbIsolateSolveRequest {
  final List<TkbClassItem> classes;
  final List<TkbTeacherItem> teachers;
  final List<TkbAssignment> assignments;
  final TkbSlotConfig slotConfig;
  final TkbConstraintConfig constraints;
  final List<TkbTeacherRule> teacherRules;
  final List<TkbSharedResourceRule> resourceRules;
  final List<TkbGradeCurriculumRule> gradeCurricula;
  final List<TkbSlotEntry> lockedEntries;
  final String activeTerm;

  const TkbIsolateSolveRequest({
    required this.classes,
    required this.teachers,
    required this.assignments,
    required this.slotConfig,
    required this.constraints,
    required this.teacherRules,
    required this.resourceRules,
    this.gradeCurricula = const [],
    this.lockedEntries = const [],
    this.activeTerm = 'hk1',
  });
}

/// Top-level entrypoint cho Flutter compute() -> chạy hoàn toàn trên nền Isolate.
List<TkbCandidateOption> runTimetableSolveInIsolate(TkbIsolateSolveRequest req) {
  return TimetableSolverService.solveMultipleCandidates(
    classes: req.classes,
    teachers: req.teachers,
    assignments: req.assignments,
    slotConfig: req.slotConfig,
    constraints: req.constraints,
    teacherRules: req.teacherRules,
    resourceRules: req.resourceRules,
    gradeCurricula: req.gradeCurricula,
    lockedEntries: req.lockedEntries,
    activeTerm: req.activeTerm,
  );
}

class TimetableSolverService {
  static const String _kBatchesKey = 'dnt_tkb_builder_batches_v1';
  static const String _kDraftKey = 'dnt_tkb_builder_draft_v1';

  static Future<List<SavedTimetableBatch>> loadBatches() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kBatchesKey) ?? '';
      return SavedTimetableBatch.decodeList(raw);
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveBatches(List<SavedTimetableBatch> batches) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kBatchesKey, SavedTimetableBatch.encodeList(batches));
  }

  static Future<SavedTimetableBatch?> loadDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kDraftKey) ?? '';
      if (raw.trim().isEmpty) return null;
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      return SavedTimetableBatch.fromJson(Map<String, dynamic>.from(map));
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveDraft(SavedTimetableBatch draft) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kDraftKey, jsonEncode(draft.toJson()));
  }

  /// Trả về true nếu mục PCCM là Chào cờ / SHL nhưng khung giờ đã bật tiết cố định tương ứng
  /// (tránh tính trùng thành 31/29 tiết/tuần).
  static bool _isRedundantFixedPccm(TkbAssignment a, TkbSlotConfig slotConfig) {
    final k = tkbCurriculumItemKey(a.subject, a.subSubject);
    if (slotConfig.enableChaoCo && k == 'hdtn::chaoco') return true;
    if (slotConfig.enableShl && k == 'hdtn::shl') return true;
    return false;
  }

  /// Danh sách tất cả khung giờ hoạt động của 1 lớp (có tính lệch tiết theo khối).
  static List<_TimeSlot> _slotsForClass(
    TkbClassItem cls,
    TkbSlotConfig config,
  ) {
    final out = <_TimeSlot>[];
    for (int day = 2; day <= 7; day++) {
      final spec = config.daySpec(day);
      final mCount = spec.morningForGrade(cls.grade).clamp(0, 5).toInt();
      for (int p = 1; p <= mCount; p++) {
        out.add(_TimeSlot(
          day: day,
          session: 'morning',
          period: p,
          maxPeriodInSession: mCount,
        ));
      }
      final aCount = spec.afternoonForGrade(cls.grade).clamp(0, 5).toInt();
      for (int p = 1; p <= aCount; p++) {
        out.add(_TimeSlot(
          day: day,
          session: 'afternoon',
          period: p,
          maxPeriodInSession: aCount,
        ));
      }
    }
    return out;
  }

  /// Tự lọc Môn dạy chính (nhiều tiết nhất) + tối đa 1 Môn phụ (nhiều tiết nhì)
  /// từ LBG / PCCM hiện có, và tự gán HĐTN, HN làm môn phụ cho GVCN.
  static List<TkbTeacherItem> inferMainSubjectsFromAssignments({
    required List<TkbTeacherItem> teachers,
    required List<TkbAssignment> assignments,
    required List<TkbClassItem> classes,
    required String activeTerm,
  }) {
    if (teachers.isEmpty) return teachers;
    final byTeacherSub = <String, Map<String, int>>{};
    final subMeta = <String, ({String subject, String subSubject})>{};
    final byTeacherGrades = <String, Set<String>>{};

    for (final a in assignments) {
      if (a.teacherId.isEmpty) continue;
      final ik = tkbCurriculumItemKey(a.subject, a.subSubject);
      if (ik == 'hdtn::chaoco' || ik == 'hdtn::shl') continue;
      final eff = a.effectivePeriodsForTerm(activeTerm);
      if (eff <= 0) continue;
      final targets = a.resolveClasses(classes);
      final total = eff * (targets.isNotEmpty ? targets.length : 1);
      final key = '${a.subject.trim()}|${a.subSubject.trim()}';
      byTeacherSub.putIfAbsent(a.teacherId, () => <String, int>{});
      byTeacherSub[a.teacherId]![key] =
          (byTeacherSub[a.teacherId]![key] ?? 0) + total;
      subMeta[key] = (
        subject: a.subject.trim(),
        subSubject: a.subSubject.trim(),
      );
      for (final c in targets) {
        if (c.grade.trim().isNotEmpty) {
          byTeacherGrades
              .putIfAbsent(a.teacherId, () => <String>{})
              .add(c.grade.trim());
        }
      }
    }

    return teachers.map((t) {
      if (t.isPlaceholder) return t;
      String nextMain = t.mainSubject.trim();
      String nextSub = t.mainSubSubject.trim();
      List<String> nextGrades = List<String>.from(t.preferredGrades);
      final nextCross = List<String>.from(t.crossSubjects);

      final subMap = byTeacherSub[t.id];
      if (subMap != null && subMap.isNotEmpty) {
        final sorted = subMap.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        if (nextMain.isEmpty) {
          final top = subMeta[sorted.first.key]!;
          nextMain = top.subject;
          nextSub = top.subSubject;
        }
        if (nextGrades.isEmpty) {
          nextGrades = (byTeacherGrades[t.id]?.toList() ?? <String>[])..sort();
        }
        // Tự nhặt tối đa 1 môn phụ (môn dạy nhiều thứ 2, khác môn chính) nếu GV chưa tự chọn môn phụ
        if (nextCross.isEmpty && nextMain.isNotEmpty) {
          final mainCanon = tkbCanonicalSubjectKey(nextMain);
          final secTotals = <String, ({String label, int periods})>{};
          for (final entry in sorted) {
            final meta = subMeta[entry.key]!;
            final cKey = tkbCanonicalSubjectKey(meta.subject);
            if (cKey.isEmpty || cKey == mainCanon) continue;
            // Nếu là GVCN thì HĐTN sẽ tự gán riêng ở dưới, ưu tiên nhặt 1 môn phụ thực sự khác nếu có
            if (t.homeroomClassId.isNotEmpty && cKey == 'hdtn') continue;
            final prev = secTotals[cKey];
            secTotals[cKey] = (
              label: prev?.label ?? meta.subject,
              periods: (prev?.periods ?? 0) + entry.value,
            );
          }
          if (secTotals.isNotEmpty) {
            final secSorted = secTotals.entries.toList()
              ..sort((a, b) => b.value.periods.compareTo(a.value.periods));
            nextCross.add(secSorted.first.value.label);
          }
        }
      }

      // Riêng GVCN: luôn gán sẵn HĐTN, HN làm môn phụ (trừ khi môn chính đã là HĐTN)
      if (t.homeroomClassId.isNotEmpty &&
          tkbCanonicalSubjectKey(nextMain) != 'hdtn') {
        final alreadyHasHdtn =
            nextCross.any((s) => tkbCanonicalSubjectKey(s) == 'hdtn');
        if (!alreadyHasHdtn) {
          nextCross.add('Hoạt động trải nghiệm');
        }
      }

      return t.copyWith(
        mainSubject: nextMain,
        mainSubSubject: nextSub,
        preferredGrades: nextGrades,
        crossSubjects: nextCross,
      );
    }).toList();
  }

  /// Bước 2: Tự động chia lớp theo Môn dạy chính của GV (gom theo Khối & Điểm trường,
  /// cân bằng quanh định mức chuẩn). Phần lớp/môn còn thiếu sẽ trả về [remainingGaps]
  /// kèm tải hiện tại của từng GV để người dùng tùy chọn GV / môn phụ.
  static TkbMainDistributeResult distributeFromMainSubjects({
    required List<TkbClassItem> classes,
    required List<TkbTeacherItem> teachers,
    required List<TkbGradeCurriculumRule> gradeCurricula,
    required String activeTerm,
    bool allowOvertimeInMainPass = true,
  }) {
    if (classes.isEmpty) {
      return const TkbMainDistributeResult(
        generatedAssignments: [],
        remainingGaps: [],
        teacherLoads: {},
      );
    }

    final ruleByGrade = <String, TkbGradeCurriculumRule>{
      for (final r in gradeCurricula) r.grade.trim(): r,
    };
    for (final c in classes) {
      final g = c.grade.trim();
      if (g.isNotEmpty && !ruleByGrade.containsKey(g)) {
        ruleByGrade[g] = TkbGradeCurriculumRule.presetGdpt2018(g);
      }
    }

    final realTeachers = teachers
        .where((t) => !t.isPlaceholder && t.mainSubject.trim().isNotEmpty)
        .toList();
    final teacherLoads = <String, int>{
      for (final t in teachers) t.id: 0,
    };
    final teacherGradesUsed = <String, Set<String>>{};
    final teacherCampusesUsed = <String, Set<String>>{};

    // Sắp xếp lớp theo Khối -> Điểm trường -> Tên lớp để gom trọn khối cho 1 GV
    final sortedClasses = List<TkbClassItem>.from(classes)
      ..sort((a, b) {
        final cg = a.grade.compareTo(b.grade);
        if (cg != 0) return cg;
        final cc = a.campus.compareTo(b.campus);
        if (cc != 0) return cc;
        return a.name.compareTo(b.name);
      });

    // Tập hợp toàn bộ cặp (cls, subject, subSubject, periods) đã phân công
    final rawAllocated = <({
      TkbClassItem cls,
      TkbTeacherItem teacher,
      String subject,
      String subSubject,
      int periods,
    })>[];
    final remainingGaps = <TkbCurriculumGap>[];

    TkbTeacherItem? pickTeacherFor({
      required List<TkbTeacherItem> pool,
      required TkbClassItem cls,
      required int need,
      required bool overtimePass,
    }) {
      final eligible = pool.where((t) {
        final cur = teacherLoads[t.id] ?? 0;
        final cap =
            overtimePass ? t.effectiveOvertimeCap : t.effectiveStandardPeriods;
        return cur + need <= cap;
      }).toList();
      if (eligible.isEmpty) return null;
      eligible.sort((a, b) {
        // 1. Ưu tiên GV có chọn Khối ưu tiên khớp với lớp
        final aPref = a.preferredGrades.isEmpty
            ? 1
            : (a.preferredGrades.contains(cls.grade) ? 0 : 2);
        final bPref = b.preferredGrades.isEmpty
            ? 1
            : (b.preferredGrades.contains(cls.grade) ? 0 : 2);
        if (aPref != bPref) return aPref.compareTo(bPref);
        // 2. Ưu tiên GV đã đang dạy cùng Khối (gom trọn khối cho dễ soạn bài)
        final aSameGrade =
            (teacherGradesUsed[a.id]?.contains(cls.grade) ?? false) ? 0 : 1;
        final bSameGrade =
            (teacherGradesUsed[b.id]?.contains(cls.grade) ?? false) ? 0 : 1;
        if (aSameGrade != bSameGrade) return aSameGrade.compareTo(bSameGrade);
        // 3. Ưu tiên cùng điểm trường
        final aSameCamp =
            (teacherCampusesUsed[a.id]?.contains(cls.campus) ?? false) ? 0 : 1;
        final bSameCamp =
            (teacherCampusesUsed[b.id]?.contains(cls.campus) ?? false) ? 0 : 1;
        if (aSameCamp != bSameCamp) return aSameCamp.compareTo(bSameCamp);
        // 4. Cân bằng tải (ưu tiên người đang ít tiết nhất)
        return (teacherLoads[a.id] ?? 0).compareTo(teacherLoads[b.id] ?? 0);
      });
      return eligible.first;
    }

    // Định nghĩa cách tách phân môn chuẩn nếu GV khai báo phân môn chính
    List<({String sub, int periods})> splitSubPeriods(
      String subject,
      int total,
      List<TkbTeacherItem> pool,
    ) {
      final subSet = pool
          .map((t) => t.mainSubSubject.trim())
          .where((s) => s.isNotEmpty)
          .toSet();
      if (subSet.isEmpty) return const [];
      final canon = tkbCanonicalSubjectKey(subject);
      if (canon == 'nghethuat' && total == 2) {
        return const [
          (sub: 'Âm nhạc', periods: 1),
          (sub: 'Mĩ thuật', periods: 1),
        ];
      }
      if (canon == 'lsdl' && total >= 2) {
        final his = (total / 2).ceil();
        final geo = total - his;
        return [
          (sub: 'Lịch sử', periods: his),
          if (geo > 0) (sub: 'Địa lí', periods: geo),
        ];
      }
      if (canon == 'khtn' && total >= 3) {
        if (total == 4) {
          return const [
            (sub: 'Vật lí', periods: 2),
            (sub: 'Hóa học', periods: 1),
            (sub: 'Sinh học', periods: 1),
          ];
        }
        return const [
          (sub: 'Vật lí', periods: 1),
          (sub: 'Hóa học', periods: 1),
          (sub: 'Sinh học', periods: 1),
        ];
      }
      return const [];
    }

    // Duyệt từng Khối -> từng môn (sắp môn nhiều tiết trước để gom khối đẹp)
    final grades = sortedClasses.map((c) => c.grade).toSet().toList()..sort();
    for (final g in grades) {
      final gradeClasses = sortedClasses.where((c) => c.grade == g).toList();
      final rule = ruleByGrade[g];
      if (rule == null) continue;

      final subEntries = <({String sub, int periods})>[];
      final seenCanon = <String>{};
      for (final sub in <String>{
        ...rule.subjectPeriods.keys,
        ...(rule.subjectPeriodsByTerm[activeTerm]?.keys ?? const []),
      }) {
        final exp = rule.expectedPeriodsForSubject(sub, activeTerm);
        if (exp == null || exp <= 0) continue;
        final ck = tkbCurriculumItemKey(sub);
        if (seenCanon.add(ck)) {
          subEntries.add((sub: sub, periods: exp));
        }
      }
      subEntries.sort((a, b) => b.periods.compareTo(a.periods));

      for (final se in subEntries) {
        final splitLbl = tkbSplitCurriculumLabel(se.sub);
        final canonParent = tkbCanonicalSubjectKey(splitLbl.subject);
        final wantSub = splitLbl.subSubject.trim().toLowerCase();
        final pool = realTeachers.where((t) {
          if (tkbCanonicalSubjectKey(t.mainSubject) != canonParent) {
            return false;
          }
          if (wantSub.isNotEmpty) {
            final tSub = t.mainSubSubject.trim().toLowerCase();
            return tSub.isEmpty || tSub == wantSub;
          }
          return true;
        }).toList();

        final subSplits = wantSub.isNotEmpty
            ? const <({String sub, int periods})>[]
            : splitSubPeriods(splitLbl.subject, se.periods, pool);

        for (final cls in gradeClasses) {
          if (subSplits.isNotEmpty) {
            int assignedForClass = 0;
            for (final sp in subSplits) {
              final spPool = pool.where((t) {
                final ms = t.mainSubSubject.trim().toLowerCase();
                return ms.isEmpty || ms == sp.sub.toLowerCase();
              }).toList();
              final picked = pickTeacherFor(
                    pool: spPool,
                    cls: cls,
                    need: sp.periods,
                    overtimePass: false,
                  ) ??
                  (allowOvertimeInMainPass
                      ? pickTeacherFor(
                          pool: spPool,
                          cls: cls,
                          need: sp.periods,
                          overtimePass: true,
                        )
                      : null);
              if (picked != null) {
                teacherLoads[picked.id] =
                    (teacherLoads[picked.id] ?? 0) + sp.periods;
                teacherGradesUsed
                    .putIfAbsent(picked.id, () => <String>{})
                    .add(cls.grade);
                teacherCampusesUsed
                    .putIfAbsent(picked.id, () => <String>{})
                    .add(cls.campus);
                rawAllocated.add((
                  cls: cls,
                  teacher: picked,
                  subject: se.sub,
                  subSubject: sp.sub,
                  periods: sp.periods,
                ));
                assignedForClass += sp.periods;
              }
            }
            if (assignedForClass < se.periods) {
              remainingGaps.add(TkbCurriculumGap(
                cls: cls,
                subject: se.sub,
                expectedPeriods: se.periods,
                assignedPeriods: assignedForClass,
              ));
            }
          } else {
            final picked = pickTeacherFor(
                  pool: pool,
                  cls: cls,
                  need: se.periods,
                  overtimePass: false,
                ) ??
                (allowOvertimeInMainPass
                    ? pickTeacherFor(
                        pool: pool,
                        cls: cls,
                        need: se.periods,
                        overtimePass: true,
                      )
                    : null);
            if (picked != null) {
              teacherLoads[picked.id] =
                  (teacherLoads[picked.id] ?? 0) + se.periods;
              teacherGradesUsed
                  .putIfAbsent(picked.id, () => <String>{})
                  .add(cls.grade);
              teacherCampusesUsed
                  .putIfAbsent(picked.id, () => <String>{})
                  .add(cls.campus);
              rawAllocated.add((
                cls: cls,
                teacher: picked,
                subject: splitLbl.subject,
                subSubject: splitLbl.subSubject.isNotEmpty
                    ? splitLbl.subSubject
                    : picked.mainSubSubject.trim(),
                periods: se.periods,
              ));
            } else {
              remainingGaps.add(TkbCurriculumGap(
                cls: cls,
                subject: se.sub,
                expectedPeriods: se.periods,
                assignedPeriods: 0,
              ));
            }
          }
        }
      }
    }

    // Gom nhóm rawAllocated thành TkbAssignment gọn theo (teacherId, subject, subSubject, grade, periods)
    final grouped = <String, List<({
      TkbClassItem cls,
      TkbTeacherItem teacher,
      String subject,
      String subSubject,
      int periods,
    })>>{};
    for (final item in rawAllocated) {
      final k =
          '${item.teacher.id}|${item.subject}|${item.subSubject}|${item.cls.grade}|${item.periods}';
      grouped.putIfAbsent(k, () => []).add(item);
    }

    final generated = <TkbAssignment>[];
    int seq = 0;
    for (final list in grouped.values) {
      final first = list.first;
      final cIds = list.map((e) => e.cls.id).toSet().toList();
      final gradeAllIds = classes
          .where((c) => c.grade == first.cls.grade)
          .map((c) => c.id)
          .toSet();
      final isFullGrade = gradeAllIds.isNotEmpty &&
          cIds.length == gradeAllIds.length &&
          cIds.every(gradeAllIds.contains);
      generated.add(TkbAssignment(
        id: 'main_${DateTime.now().millisecondsSinceEpoch}_${seq++}',
        teacherId: first.teacher.id,
        teacherName: tkbCleanTeacherName(first.teacher.name),
        subject: first.subject,
        subSubject: first.subSubject,
        grade: first.cls.grade,
        classIds: isFullGrade ? const [] : cIds,
        periodsPerWeek: first.periods,
      ));
    }

    return TkbMainDistributeResult(
      generatedAssignments: generated,
      remainingGaps: remainingGaps,
      teacherLoads: teacherLoads,
    );
  }

  /// Đối soát khung chương trình theo khối và đề xuất lấp trống 3 tầng:
  /// - Tầng 1: GV cùng chuyên môn (ưu tiên trong định mức chuẩn -> rồi chia đều tăng giờ)
  /// - Tầng 2: GV có môn kiêm nhiệm (còn dư quỹ tiết)
  /// - Tầng 3: Tự tạo GV giữ chỗ [Chờ GV - Tên môn] để vẫn xếp đủ 100% khung lớp
  static TkbGapPlanResult analyzeAndProposeCurriculumGaps({
    required List<TkbClassItem> classes,
    required List<TkbTeacherItem> teachers,
    required List<TkbAssignment> assignments,
    required List<TkbGradeCurriculumRule> gradeCurricula,
    required String activeTerm,
    bool allowOvertime = true,
    bool allowCrossSubject = true,
    bool allowPlaceholder = true,
  }) {
    if (classes.isEmpty) {
      return const TkbGapPlanResult(
        gaps: [],
        proposals: [],
        duplicateOverages: [],
        createdPlaceholders: [],
      );
    }

    // Tự động dùng chuẩn GDPT 2018 cho các khối chưa khai báo riêng
    final ruleByGrade = <String, TkbGradeCurriculumRule>{
      for (final r in gradeCurricula) r.grade.trim(): r,
    };
    for (final c in classes) {
      final g = c.grade.trim();
      if (g.isNotEmpty && !ruleByGrade.containsKey(g)) {
        ruleByGrade[g] = TkbGradeCurriculumRule.presetGdpt2018(g);
      }
    }

    // Tính quỹ tiết hiện có & môn chính của từng GV từ PCCM hiện tại
    final teacherLoad = <String, int>{};
    final teacherMainCanonSubs = <String, Set<String>>{};
    final teacherCampuses = <String, Set<String>>{};
    for (final a in assignments) {
      final eff = a.effectivePeriodsForTerm(activeTerm);
      if (eff <= 0) continue;
      final targets = a.resolveClasses(classes);
      final addTotal = eff * (targets.isNotEmpty ? targets.length : 1);
      if (a.teacherId.isNotEmpty) {
        teacherLoad[a.teacherId] = (teacherLoad[a.teacherId] ?? 0) + addTotal;
        final cKey = tkbCanonicalSubjectKey(a.subject);
        if (cKey.isNotEmpty) {
          teacherMainCanonSubs
              .putIfAbsent(a.teacherId, () => <String>{})
              .add(cKey);
        }
        for (final cls in targets) {
          teacherCampuses
              .putIfAbsent(a.teacherId, () => <String>{})
              .add(cls.campus);
        }
      }
    }

    final gaps = <TkbCurriculumGap>[];
    final duplicateOverages = <String>[];

    for (final cls in classes) {
      final rule = ruleByGrade[cls.grade.trim()];
      if (rule == null) continue;
      final assignedByKey = <String, int>{};
      for (final a in assignments) {
        final eff = a.effectivePeriodsForTerm(activeTerm);
        if (eff <= 0) continue;
        final targets = a.resolveClasses(classes);
        if (!targets.any((c) => c.id == cls.id)) continue;
        final itemK = tkbCurriculumItemKey(a.subject, a.subSubject);
        final parentK = tkbCanonicalSubjectKey(a.subject);
        assignedByKey[itemK] = (assignedByKey[itemK] ?? 0) + eff;
        if (parentK != itemK) {
          assignedByKey[parentK] = (assignedByKey[parentK] ?? 0) + eff;
        }
      }

      final checked = <String>{};
      final allSubs = <String>{
        ...rule.subjectPeriods.keys,
        ...(rule.subjectPeriodsByTerm[activeTerm]?.keys ?? const []),
      };
      for (final sub in allSubs) {
        final exp = rule.expectedPeriodsForSubject(sub, activeTerm);
        if (exp == null || exp <= 0) continue;
        final itemK = tkbCurriculumItemKey(sub);
        if (!checked.add(itemK)) continue;
        final actual = assignedByKey[itemK] ?? 0;
        if (actual < exp) {
          gaps.add(TkbCurriculumGap(
            cls: cls,
            subject: sub,
            expectedPeriods: exp,
            assignedPeriods: actual,
          ));
        } else if (actual > exp) {
          duplicateOverages.add(
            'Lớp ${cls.name}: môn $sub đang gán $actual/$exp tiết (dư ${actual - exp}t).',
          );
        }
      }
    }

    final realTeachers = teachers.where((t) => !t.isPlaceholder).toList();
    final existingPlaceholders = <String, TkbTeacherItem>{
      for (final t in teachers.where((t) => t.isPlaceholder)) t.id: t,
    };
    final createdPlaceholders = <String, TkbTeacherItem>{};
    final proposals = <TkbGapProposal>[];

    // Sắp xếp gap theo số tiết thiếu giảm dần để ưu tiên môn lớn trước
    gaps.sort((a, b) {
      final cmpP = b.missingPeriods.compareTo(a.missingPeriods);
      if (cmpP != 0) return cmpP;
      return a.cls.name.compareTo(b.cls.name);
    });

    TkbTeacherItem? pickBest(
      List<TkbTeacherItem> pool,
      int need,
      String campus,
      int Function(TkbTeacherItem) capFn,
    ) {
      final eligible = pool.where((t) {
        final cur = teacherLoad[t.id] ?? 0;
        return cur + need <= capFn(t);
      }).toList();
      if (eligible.isEmpty) return null;
      eligible.sort((a, b) {
        final aSameCampus =
            (teacherCampuses[a.id]?.contains(campus) ?? false) ? 0 : 1;
        final bSameCampus =
            (teacherCampuses[b.id]?.contains(campus) ?? false) ? 0 : 1;
        if (aSameCampus != bSameCampus) return aSameCampus.compareTo(bSameCampus);
        final aLoad = teacherLoad[a.id] ?? 0;
        final bLoad = teacherLoad[b.id] ?? 0;
        return aLoad.compareTo(bLoad);
      });
      return eligible.first;
    }

    for (final gap in gaps) {
      final need = gap.missingPeriods;
      if (need <= 0) continue;
      final canon = tkbCanonicalSubjectKey(gap.subject);

      final sameSubPool = realTeachers
          .where((t) => teacherMainCanonSubs[t.id]?.contains(canon) ?? false)
          .toList();

      // Tầng 1a: Cùng môn, trong định mức chuẩn
      TkbTeacherItem? chosen = pickBest(
        sameSubPool,
        need,
        gap.cls.campus,
        (t) => t.effectiveStandardPeriods,
      );
      if (chosen != null) {
        final before = teacherLoad[chosen.id] ?? 0;
        final after = before + need;
        teacherLoad[chosen.id] = after;
        proposals.add(TkbGapProposal(
          cls: gap.cls,
          subject: gap.subject,
          periods: need,
          teacherId: chosen.id,
          teacherName: tkbCleanTeacherName(chosen.name),
          tier: 1,
          reason:
              'Cùng môn • Trong định mức ($after/${chosen.effectiveStandardPeriods}t)',
        ));
        continue;
      }

      // Tầng 1b: Cùng môn, chia tăng giờ tới trần tối đa
      if (allowOvertime) {
        chosen = pickBest(
          sameSubPool,
          need,
          gap.cls.campus,
          (t) => t.effectiveOvertimeCap,
        );
        if (chosen != null) {
          final before = teacherLoad[chosen.id] ?? 0;
          final after = before + need;
          teacherLoad[chosen.id] = after;
          final extra =
              (after - chosen.effectiveStandardPeriods).clamp(0, 99).toInt();
          proposals.add(TkbGapProposal(
            cls: gap.cls,
            subject: gap.subject,
            periods: need,
            teacherId: chosen.id,
            teacherName: tkbCleanTeacherName(chosen.name),
            tier: 1,
            reason:
                'Cùng môn • Tăng giờ +${extra}t ($after/${chosen.effectiveOvertimeCap}t)',
          ));
          continue;
        }
      }

      // Tầng 2: GV có môn kiêm nhiệm
      if (allowCrossSubject) {
        final crossPool = realTeachers
            .where((t) => t.crossSubjects
                .any((cs) => tkbCanonicalSubjectKey(cs) == canon))
            .toList();
        chosen = pickBest(
              crossPool,
              need,
              gap.cls.campus,
              (t) => t.effectiveStandardPeriods,
            ) ??
            (allowOvertime
                ? pickBest(
                    crossPool,
                    need,
                    gap.cls.campus,
                    (t) => t.effectiveOvertimeCap,
                  )
                : null);
        if (chosen != null) {
          final before = teacherLoad[chosen.id] ?? 0;
          final after = before + need;
          teacherLoad[chosen.id] = after;
          proposals.add(TkbGapProposal(
            cls: gap.cls,
            subject: gap.subject,
            periods: need,
            teacherId: chosen.id,
            teacherName: tkbCleanTeacherName(chosen.name),
            tier: 2,
            reason:
                'Kiêm nhiệm • $after/${chosen.effectiveStandardPeriods}t chuẩn',
          ));
          continue;
        }
      }

      // Tầng 3: Giữ chỗ [Chờ GV - Tên môn] để vẫn xếp đủ khung lớp
      if (allowPlaceholder) {
        final phId = 'placeholder_$canon';
        final phName = '[Chờ GV - ${gap.subject}]';
        final ph = existingPlaceholders[phId] ??
            createdPlaceholders.putIfAbsent(
              phId,
              () => TkbTeacherItem(
                id: phId,
                name: phName,
                displayName: 'Chờ GV',
                standardPeriodsPerWeek: 30,
                maxPeriodsPerWeek: 35,
                isPlaceholder: true,
              ),
            );
        teacherLoad[ph.id] = (teacherLoad[ph.id] ?? 0) + need;
        proposals.add(TkbGapProposal(
          cls: gap.cls,
          subject: gap.subject,
          periods: need,
          teacherId: ph.id,
          teacherName: ph.name,
          tier: 3,
          reason: 'Giữ chỗ chờ GV hợp đồng / thỉnh giảng (đủ khung lớp)',
          isPlaceholder: true,
        ));
      }
    }

    return TkbGapPlanResult(
      gaps: gaps,
      proposals: proposals,
      duplicateOverages: duplicateOverages,
      createdPlaceholders: createdPlaceholders.values.toList(),
    );
  }

  /// Thuật toán xếp TKB đa khởi tạo (Multi-start MCV + Soft-Penalty Optimization).
  /// Đối soát PCCM hiện tại với Định mức số tiết môn học & tổng tiết theo từng Khối.
  static List<String> auditGradeCurricula({
    required List<TkbClassItem> classes,
    required List<TkbAssignment> assignments,
    required List<TkbGradeCurriculumRule> gradeCurricula,
    required TkbSlotConfig slotConfig,
    required String activeTerm,
  }) {
    if (gradeCurricula.isEmpty || classes.isEmpty) return const [];
    final ruleByGrade = <String, TkbGradeCurriculumRule>{
      for (final r in gradeCurricula) r.grade.trim(): r,
    };
    final issues = <String>[];
    final fixedPerClass = (slotConfig.enableChaoCo ? 1 : 0) +
        (slotConfig.enableShl ? 1 : 0);

    for (final cls in classes) {
      final rule = ruleByGrade[cls.grade.trim()];
      if (rule == null) continue;

      // Gom tổng số tiết theo cả phân môn cụ thể ('khtn::vatli') lẫn môn mẹ ('khtn')
      final assignedByKey = <String, int>{};
      int totalAssigned = fixedPerClass;

      for (final a in assignments) {
        if (_isRedundantFixedPccm(a, slotConfig)) continue;
        final eff = a.effectivePeriodsForTerm(activeTerm);
        if (eff <= 0) continue;
        final targets = a.resolveClasses(classes);
        if (!targets.any((c) => c.id == cls.id)) continue;
        final itemK = tkbCurriculumItemKey(a.subject, a.subSubject);
        final parentK = tkbCanonicalSubjectKey(a.subject);
        assignedByKey[itemK] = (assignedByKey[itemK] ?? 0) + eff;
        if (parentK != itemK) {
          assignedByKey[parentK] = (assignedByKey[parentK] ?? 0) + eff;
        }
        totalAssigned += eff;
      }

      // Kiểm tra từng môn / phân môn quy định trong khối
      final checkedKeys = <String>{};
      final allConfiguredSubs = <String>{
        ...rule.subjectPeriods.keys,
        ...(rule.subjectPeriodsByTerm[activeTerm]?.keys ?? const []),
      };
      for (final sub in allConfiguredSubs) {
        final exp = rule.expectedPeriodsForSubject(sub, activeTerm);
        if (exp == null) continue;
        final k = tkbCurriculumItemKey(sub);
        if (!checkedKeys.add(k)) continue;
        final actual = assignedByKey[k] ?? 0;
        if (actual > exp) {
          issues.add(
            'Lớp ${cls.name} (Khối ${cls.grade}): môn $sub đang phân công $actual/$exp tiết (dư ${actual - exp} tiết).',
          );
        } else if (actual < exp) {
          issues.add(
            'Lớp ${cls.name} (Khối ${cls.grade}): môn $sub đang phân công $actual/$exp tiết (thiếu ${exp - actual} tiết).',
          );
        }
      }

      if (rule.maxTotalPeriodsPerWeek > 0 &&
          totalAssigned > rule.maxTotalPeriodsPerWeek) {
        issues.add(
          'Lớp ${cls.name} (Khối ${cls.grade}): tổng $totalAssigned/${rule.maxTotalPeriodsPerWeek} tiết/tuần (vượt định mức khối ${totalAssigned - rule.maxTotalPeriodsPerWeek} tiết).',
        );
      }
    }
    return issues;
  }

  static TimetableSolveResult solve({
    required List<TkbClassItem> classes,
    required List<TkbTeacherItem> teachers,
    required List<TkbAssignment> assignments,
    required TkbSlotConfig slotConfig,
    required TkbConstraintConfig constraints,
    required List<TkbTeacherRule> teacherRules,
    required List<TkbSharedResourceRule> resourceRules,
    List<TkbGradeCurriculumRule> gradeCurricula = const [],
    List<TkbSlotEntry> lockedEntries = const [],
    String activeTerm = 'hk1',
    int attempts = 18,
    int seedOffset = 0,
  }) {
    if (classes.isEmpty) {
      return const TimetableSolveResult(
        entries: [],
        placedPeriods: 0,
        totalRequestedPeriods: 0,
        score: 0,
        warnings: ['Chưa có danh sách lớp học để xếp TKB.'],
      );
    }

    final teacherById = <String, TkbTeacherItem>{
      for (final t in teachers) t.id: t,
    };
    final rulesByTeacher = <String, List<TkbTeacherRule>>{};
    for (final r in teacherRules) {
      rulesByTeacher.putIfAbsent(r.teacherId, () => []).add(r);
    }

    final preWarnings = <String>[];

    // 1. Tạo các tiết cố định (Chào cờ, Sinh hoạt lớp)
    final fixedEntries = <TkbSlotEntry>[];
    final fixedClassSlotKeys = <String>{}; // classId|timeKey
    final fixedTeacherSlotKeys = <String>{}; // teacherId|timeKey

    for (final cls in classes) {
      final classSlots = _slotsForClass(cls, slotConfig);
      final slotMap = {for (final s in classSlots) s.key: s};

      if (slotConfig.enableChaoCo) {
        final key =
            '${slotConfig.chaoCoDay}|${slotConfig.chaoCoSession}|${slotConfig.chaoCoPeriod}';
        if (slotMap.containsKey(key)) {
          fixedEntries.add(TkbSlotEntry(
            day: slotConfig.chaoCoDay,
            session: slotConfig.chaoCoSession,
            period: slotConfig.chaoCoPeriod,
            classId: cls.id,
            className: cls.name,
            subject: 'Chào cờ',
            teacherId: constraints.homeroomTeachesShl ? cls.homeroomTeacherId : '',
            teacherName:
                constraints.homeroomTeachesShl ? cls.homeroomTeacherName : '',
            isFixed: true,
            campus: cls.campus,
          ));
          fixedClassSlotKeys.add('${cls.id}|$key');
          if (constraints.homeroomTeachesShl && cls.homeroomTeacherId.isNotEmpty) {
            fixedTeacherSlotKeys.add('${cls.homeroomTeacherId}|$key');
          }
        }
      }

      if (slotConfig.enableShl) {
        // Nếu lớp học ít tiết hơn shlPeriod ở ngày SHL (vd lệch tiết sáng T7), đẩy SHL về tiết cuối ngày đó
        final spec = slotConfig.daySpec(slotConfig.shlDay);
        final maxP = slotConfig.shlSession == 'morning'
            ? spec.morningForGrade(cls.grade)
            : spec.afternoonForGrade(cls.grade);
        if (maxP > 0) {
          final effPeriod = slotConfig.shlPeriod.clamp(1, maxP).toInt();
          final key = '${slotConfig.shlDay}|${slotConfig.shlSession}|$effPeriod';
          if (!fixedClassSlotKeys.contains('${cls.id}|$key')) {
            fixedEntries.add(TkbSlotEntry(
              day: slotConfig.shlDay,
              session: slotConfig.shlSession,
              period: effPeriod,
              classId: cls.id,
              className: cls.name,
              subject: 'Sinh hoạt lớp',
              teacherId:
                  constraints.homeroomTeachesShl ? cls.homeroomTeacherId : '',
              teacherName:
                  constraints.homeroomTeachesShl ? cls.homeroomTeacherName : '',
              isFixed: true,
              campus: cls.campus,
            ));
            fixedClassSlotKeys.add('${cls.id}|$key');
            if (constraints.homeroomTeachesShl &&
                cls.homeroomTeacherId.isNotEmpty) {
              fixedTeacherSlotKeys.add('${cls.homeroomTeacherId}|$key');
            }
          }
        }
      }
    }

    // 1a. Nạp các ô đã Ghim (🔒) của người dùng vào danh sách giữ nguyên
    final lockedUsedByClassItem = <String, int>{}; // classId|itemKey -> count
    final validClassIds = {for (final c in classes) c.id};
    for (final le in lockedEntries) {
      if (!le.isLocked || le.isFixed) continue;
      if (!validClassIds.contains(le.classId)) continue;
      final cKey = '${le.classId}|${le.timeKey}';
      if (fixedClassSlotKeys.contains(cKey)) continue;
      if (le.teacherId.isNotEmpty &&
          fixedTeacherSlotKeys.contains('${le.teacherId}|${le.timeKey}')) {
        continue;
      }
      fixedEntries.add(le);
      fixedClassSlotKeys.add(cKey);
      if (le.teacherId.isNotEmpty) {
        fixedTeacherSlotKeys.add('${le.teacherId}|${le.timeKey}');
      }
      final lk = '${le.classId}|${tkbCurriculumItemKey(le.subject, le.subSubject)}';
      lockedUsedByClassItem[lk] = (lockedUsedByClassItem[lk] ?? 0) + 1;
    }

        // 1b. Đối soát định mức môn học & tổng tiết theo Khối
    final gradeRuleByGrade = <String, TkbGradeCurriculumRule>{
      for (final r in gradeCurricula) r.grade.trim(): r,
    };
    preWarnings.addAll(auditGradeCurricula(
      classes: classes,
      assignments: assignments,
      gradeCurricula: gradeCurricula,
      slotConfig: slotConfig,
      activeTerm: activeTerm,
    ));

    // 2. Mở rộng PCCM thành các đơn vị tiết dạy (_TeachUnit)
    final units = <_TeachUnit>[];
    final teacherWeeklyAssigned = <String, int>{};
    final classWeeklyAssigned = <String, int>{};
    final classSubScheduled = <String, int>{};
    final fixedCountByClass = <String, int>{};
    for (final fe in fixedEntries) {
      fixedCountByClass[fe.classId] = (fixedCountByClass[fe.classId] ?? 0) + 1;
    }
    final cappedTrimByClass = <String, int>{};

    for (final a in assignments) {
      if (_isRedundantFixedPccm(a, slotConfig)) continue;
      final baseEffective = a.effectivePeriodsForTerm(activeTerm);
      if (baseEffective <= 0) continue;
      final targetClasses = a.resolveClasses(classes);
      for (final cls in targetClasses) {
        int effectivePeriods = baseEffective;
        if (constraints.enforceGradeCurriculumCap) {
          final gRule = gradeRuleByGrade[cls.grade.trim()];
          if (gRule != null) {
            // 2a. Chặn vượt định mức từng phân môn / môn của khối
            final matched = gRule.matchRuleEntry(
              a.subject,
              activeTerm,
              subSubject: a.subSubject,
            );
            if (matched != null) {
              final csKey = '${cls.id}|${matched.matchedKey}';
              final already = classSubScheduled[csKey] ?? 0;
              final remain =
                  (matched.periods - already).clamp(0, effectivePeriods).toInt();
              effectivePeriods = remain;
            }
            // 2b. Chặn vượt tổng số tiết tối đa/tuần của khối (đã tính Chào cờ/SHL)
            if (gRule.maxTotalPeriodsPerWeek > 0 && effectivePeriods > 0) {
              final fixedCnt = fixedCountByClass[cls.id] ?? 0;
              final usedTotal = fixedCnt + (classWeeklyAssigned[cls.id] ?? 0);
              final remainTotal = (gRule.maxTotalPeriodsPerWeek - usedTotal)
                  .clamp(0, effectivePeriods)
                  .toInt();
              effectivePeriods = remainTotal;
            }
            if (effectivePeriods < baseEffective) {
              cappedTrimByClass[cls.name] =
                  (cappedTrimByClass[cls.name] ?? 0) +
                      (baseEffective - effectivePeriods);
            }
            if (matched != null && effectivePeriods > 0) {
              final csKey = '${cls.id}|${matched.matchedKey}';
              classSubScheduled[csKey] =
                  (classSubScheduled[csKey] ?? 0) + effectivePeriods;
            }
            if (effectivePeriods <= 0) continue;
          }
        }
        // Trừ các tiết đã được Ghim (🔒) sẵn trên lưới cho lớp & môn này để không xếp trùng lặp
        final lkKey = '${cls.id}|${tkbCurriculumItemKey(a.subject, a.subSubject)}';
        final lockedAlready = lockedUsedByClassItem[lkKey] ?? 0;
        if (lockedAlready > 0) {
          final deduct = min(effectivePeriods, lockedAlready);
          effectivePeriods -= deduct;
          lockedUsedByClassItem[lkKey] = lockedAlready - deduct;
          if (effectivePeriods <= 0) continue;
        }
                final effectiveCampus =
            a.campus.trim().isNotEmpty ? a.campus.trim() : cls.campus;
        final isPhysical = tkbIsPhysicalSubject(a.subject);
        final autoMinDouble = (effectivePeriods >= 2 &&
                tkbMatchesDoubleExamSubject(
                    a.subject, a.subSubject, constraints.autoDoubleSubjects))
            ? 1
            : 0;
        final requestedDouble = max(a.doublePeriodCount, autoMinDouble);
        final doubles = (constraints.preferDoublePeriods &&
                !(constraints.peNoSameDay && isPhysical))
            ? requestedDouble.clamp(0, effectivePeriods ~/ 2).toInt()
            : 0;
        final singles = effectivePeriods - doubles * 2;

        final hasRules = (rulesByTeacher[a.teacherId] ?? const []).isNotEmpty;
        final hasOnlyRule = (rulesByTeacher[a.teacherId] ?? const [])
            .any((r) => r.mode == 'only');
        final hasRes = a.roomGroup.isNotEmpty ||
            resourceRules.any((rr) =>
                (rr.type == 'subject' &&
                    rr.subjects.any((s) =>
                        tkbCanonicalSubjectKey(s) ==
                        tkbCanonicalSubjectKey(a.subject))) ||
                (rr.type == 'teacher_group' &&
                    rr.teacherIds.contains(a.teacherId)));

        int basePrio = 0;
        if (hasOnlyRule) basePrio += 40;
        if (hasRules) basePrio += 20;
        if (isPhysical && (constraints.peAvoidHotPeriods || constraints.peNoSameDay)) {
          basePrio += 25;
        }
        if (hasRes) basePrio += 15;
        if (a.preferredSession != 'any') basePrio += 10;
        if (tkbIsHeavySubject(a.subject, a.subSubject)) basePrio += 6;

        for (int i = 0; i < doubles; i++) {
          units.add(_TeachUnit(
            classId: cls.id,
            className: cls.name,
            grade: cls.grade,
            teacherId: a.teacherId,
            teacherName: a.teacherName,
            subject: a.subject,
            subSubject: a.subSubject,
            length: 2,
            roomGroup: a.roomGroup,
            preferredSession: a.preferredSession,
            campus: effectiveCampus,
            priority: basePrio + 50, // Tiết đôi luôn ưu tiên xếp trước
          ));
        }
        for (int i = 0; i < singles; i++) {
          units.add(_TeachUnit(
            classId: cls.id,
            className: cls.name,
            grade: cls.grade,
            teacherId: a.teacherId,
            teacherName: a.teacherName,
            subject: a.subject,
            subSubject: a.subSubject,
            length: 1,
            roomGroup: a.roomGroup,
            preferredSession: a.preferredSession,
            campus: effectiveCampus,
            priority: basePrio,
          ));
        }

        if (a.teacherId.isNotEmpty) {
          teacherWeeklyAssigned[a.teacherId] =
              (teacherWeeklyAssigned[a.teacherId] ?? 0) + effectivePeriods;
        }
        classWeeklyAssigned[cls.id] =
            (classWeeklyAssigned[cls.id] ?? 0) + effectivePeriods;
      }
    }

    if (cappedTrimByClass.isNotEmpty) {
      final totalTrimmed = cappedTrimByClass.values.fold<int>(0, (a, b) => a + b);
      final sampleClasses = cappedTrimByClass.entries
          .take(5)
          .map((e) => '${e.key} (-${e.value}t)')
          .join(', ');
      preWarnings.insert(
        0,
        'Đã chặn cắt bớt $totalTrimmed tiết vượt định mức khối: $sampleClasses${cappedTrimByClass.length > 5 ? '...' : ''}.',
      );
    }

    // Cảnh báo vượt định mức tiết GV hoặc vượt khung tiết lớp
    for (final entry in teacherWeeklyAssigned.entries) {
      final t = teacherById[entry.key];
      if (t != null && t.maxPeriodsPerWeek > 0 && entry.value > t.maxPeriodsPerWeek) {
        preWarnings.add(
          'GV ${t.name} đang được phân công ${entry.value} tiết/tuần (vượt mức tối đa ${t.maxPeriodsPerWeek} tiết).',
        );
      }
    }
    for (final cls in classes) {
      final totalSlots = _slotsForClass(cls, slotConfig).length;
      final fixedCnt = fixedEntries.where((e) => e.classId == cls.id).length;
      final assignedCnt = classWeeklyAssigned[cls.id] ?? 0;
      if (fixedCnt + assignedCnt > totalSlots) {
        preWarnings.add(
          'Lớp ${cls.name} có ${fixedCnt + assignedCnt} tiết (gồm Chào cờ/SHL) vượt quá khung $totalSlots tiết/tuần.',
        );
      }
    }

    final totalRequested =
        fixedEntries.length + units.fold<int>(0, (s, u) => s + u.length);

    TimetableSolveResult? bestResult;
    final rng = Random(42 + seedOffset * 997);
    final conflictWeights = <String, int>{};

    for (int attempt = 0; attempt < attempts; attempt++) {
      final res = _runSingleAttempt(
        classes: classes,
        teacherById: teacherById,
        rulesByTeacher: rulesByTeacher,
        resourceRules: resourceRules,
        slotConfig: slotConfig,
        constraints: constraints,
        fixedEntries: fixedEntries,
        units: units,
        totalRequested: totalRequested,
        preWarnings: preWarnings,
        rng: rng,
        randomizeTieBreak: attempt > 0,
        conflictWeights: conflictWeights,
      );

      final isBetter = bestResult == null ||
          res.placedPeriods > bestResult.placedPeriods ||
          (res.placedPeriods == bestResult.placedPeriods &&
              res.relaxedCount < bestResult.relaxedCount) ||
          (res.placedPeriods == bestResult.placedPeriods &&
              res.relaxedCount == bestResult.relaxedCount &&
              res.totalPenalty < bestResult.totalPenalty);
      if (isBetter) {
        bestResult = res;
      }
      if (bestResult.placedPeriods == totalRequested &&
          bestResult.relaxedCount == 0 &&
          bestResult.totalPenalty == 0) {
        break;
      }
    }

    return bestResult!;
  }

  static TimetableSolveResult _runSingleAttempt({
    required List<TkbClassItem> classes,
    required Map<String, TkbTeacherItem> teacherById,
    required Map<String, List<TkbTeacherRule>> rulesByTeacher,
    required List<TkbSharedResourceRule> resourceRules,
    required TkbSlotConfig slotConfig,
    required TkbConstraintConfig constraints,
    required List<TkbSlotEntry> fixedEntries,
    required List<_TeachUnit> units,
    required int totalRequested,
    required List<String> preWarnings,
    required Random rng,
    required bool randomizeTieBreak,
    required Map<String, int> conflictWeights,
  }) {
    final classSlotsMap = <String, List<_TimeSlot>>{
      for (final c in classes) c.id: _slotsForClass(c, slotConfig),
    };
    final classHasMorning = <String, bool>{};
    final classHasAfternoon = <String, bool>{};
    final classTeachingDays = <String, int>{};
    for (final c in classes) {
      final slots = classSlotsMap[c.id] ?? const [];
      classHasMorning[c.id] = slots.any((s) => s.session == 'morning');
      classHasAfternoon[c.id] = slots.any((s) => s.session == 'afternoon');
      classTeachingDays[c.id] = slots.map((s) => s.day).toSet().length;
    }

    // Tổng số tiết/tuần theo từng (classId|subject::subSubject) để tự nới trần hợp lý
    // với môn nhiều tiết/tuần như Tiếng Việt Tiểu học (7–12 tiết/tuần).
    final classItemWeeklyCount = <String, int>{};
    for (final u in units) {
      final k = '${u.classId}|${tkbCurriculumItemKey(u.subject, u.subSubject)}';
      classItemWeeklyCount[k] = (classItemWeeklyCount[k] ?? 0) + u.length;
    }

    final entries = List<TkbSlotEntry>.from(fixedEntries);
    final classOccupied = <String, TkbSlotEntry>{}; // classId|timeKey -> entry
    final teacherOccupied = <String, TkbSlotEntry>{}; // teacherId|timeKey -> entry
    final slotEntries = <String, List<TkbSlotEntry>>{}; // timeKey -> entries

    void addEntry(TkbSlotEntry e) {
      entries.add(e);
      classOccupied['${e.classId}|${e.timeKey}'] = e;
      if (e.teacherId.isNotEmpty) {
        teacherOccupied['${e.teacherId}|${e.timeKey}'] = e;
      }
      slotEntries.putIfAbsent(e.timeKey, () => []).add(e);
    }

    void removeEntry(TkbSlotEntry e) {
      entries.remove(e);
      if (identical(classOccupied['${e.classId}|${e.timeKey}'], e)) {
        classOccupied.remove('${e.classId}|${e.timeKey}');
      }
      if (e.teacherId.isNotEmpty &&
          identical(teacherOccupied['${e.teacherId}|${e.timeKey}'], e)) {
        teacherOccupied.remove('${e.teacherId}|${e.timeKey}');
      }
      slotEntries[e.timeKey]?.remove(e);
    }

    for (final e in fixedEntries) {
      classOccupied['${e.classId}|${e.timeKey}'] = e;
      if (e.teacherId.isNotEmpty) {
        teacherOccupied['${e.teacherId}|${e.timeKey}'] = e;
      }
      slotEntries.putIfAbsent(e.timeKey, () => []).add(e);
    }

    String unitConflictKey(_TeachUnit u) =>
        '${u.classId}|${u.subject}|${u.subSubject}|${u.teacherId}';

    // Sắp xếp theo mức độ ràng buộc giảm dần + trọng số xung đột động (dom/wdeg)
    final ordered = List<_TeachUnit>.from(units);
    final jitterMap = <int, int>{};
    if (randomizeTieBreak) {
      for (int i = 0; i < ordered.length; i++) {
        jitterMap[identityHashCode(ordered[i])] = rng.nextInt(9);
      }
    }
    ordered.sort((a, b) {
      final wa = a.priority +
          (conflictWeights[unitConflictKey(a)] ?? 0) +
          (conflictWeights['T|${a.teacherId}'] ?? 0) +
          (jitterMap[identityHashCode(a)] ?? 0);
      final wb = b.priority +
          (conflictWeights[unitConflictKey(b)] ?? 0) +
          (conflictWeights['T|${b.teacherId}'] ?? 0) +
          (jitterMap[identityHashCode(b)] ?? 0);
      final cmp = wb.compareTo(wa);
      if (cmp != 0) return cmp;
      return a.className.compareTo(b.className);
    });

    /// Kiểm tra tính hợp lệ theo thang bậc ưu tiên ràng buộc (từ CAO -> THẤP):
    /// - relaxLevel 0: Giữ 100% mọi ràng buộc (Mức 0 + Mức 1 + Mức 2 + Mức 3).
    /// - relaxLevel 1: Nới Mức 3 (sư phạm phụ: ra chơi lớn, tách tiết, lặp sáng/chiều, trần môn/ngày).
    /// - relaxLevel 2: Nới thêm Mức 2 (y tế GDTC giờ nóng/2 tiết ngày, trần tiết/ngày & liên tiếp GV).
    /// - relaxLevel 3: Nới thêm Mức 1 (phòng/sân dùng chung, 2 điểm trường, lịch SHCM, lịch bận GV).
    /// - MỨC 0 (Trùng lớp, trùng GV) BẤT KHẢ XÂM PHẠM — không bao giờ nới.
    bool canPlaceAt(
      _TeachUnit u,
      List<_TimeSlot> candidateSlots, {
      int relaxLevel = 0,
    }) {
      if (candidateSlots.isEmpty) return false;
      final tRules = rulesByTeacher[u.teacherId] ?? const [];
      final hasOnlyRules = tRules.any((r) => r.mode == 'only');
      final tMeta = teacherById[u.teacherId];
      final maxPerDay = (tMeta != null && tMeta.maxPeriodsPerDay > 0)
          ? tMeta.maxPeriodsPerDay
          : constraints.defaultMaxPeriodsPerDay;
      final maxConsec = (tMeta != null && tMeta.maxConsecutivePeriods > 0)
          ? tMeta.maxConsecutivePeriods
          : constraints.defaultMaxConsecutive;
      final isPhysical = tkbIsPhysicalSubject(u.subject);
      final s0 = candidateSlots.first;

      for (final s in candidateSlots) {
        // MỨC 0 — BẤT KHẢ XÂM PHẠM: Trùng lớp & Trùng GV
        if (classOccupied.containsKey('${u.classId}|${s.key}')) return false;
        if (u.teacherId.isNotEmpty &&
            teacherOccupied.containsKey('${u.teacherId}|${s.key}')) {
          return false;
        }

        // MỨC 1 — Ràng buộc thực tế cao (chỉ nới ở relaxLevel >= 3 để cứu đủ 100% tiết)
        if (relaxLevel < 3) {
          // 3. Ràng buộc thời gian cá nhân của GV (avoid / only)
          if (u.teacherId.isNotEmpty && tRules.isNotEmpty) {
            for (final r in tRules) {
              if (r.mode == 'avoid' && r.matchesSlot(s.day, s.session, s.period)) {
                return false;
              }
            }
            if (hasOnlyRules) {
              final matchedAnyOnly = tRules.any((r) =>
                  r.mode == 'only' && r.matchesSlot(s.day, s.session, s.period));
              if (!matchedAnyOnly) return false;
            }
          }
          // 4. Hạn chế trùng tiết phòng bộ môn / sân tập / nhóm GV
          final existingAtTime = slotEntries[s.key] ?? const [];
          if (u.roomGroup.isNotEmpty) {
            final customRule = resourceRules.where((rr) =>
                rr.name.toLowerCase() == u.roomGroup.toLowerCase());
            final cap = customRule.isNotEmpty ? customRule.first.maxConcurrent : 1;
            final used = existingAtTime
                .where((e) => e.roomGroup.toLowerCase() == u.roomGroup.toLowerCase())
                .length;
            if (used >= cap) return false;
          }
          for (final rr in resourceRules) {
            if (rr.type == 'subject' &&
                rr.subjects.any((sub) =>
                    tkbCanonicalSubjectKey(sub) ==
                    tkbCanonicalSubjectKey(u.subject))) {
              final used = existingAtTime
                  .where((e) => rr.subjects.any((sub) =>
                      tkbCanonicalSubjectKey(sub) ==
                      tkbCanonicalSubjectKey(e.subject)))
                  .length;
              if (used >= rr.maxConcurrent) return false;
            } else if (rr.type == 'teacher_group' &&
                u.teacherId.isNotEmpty &&
                rr.teacherIds.contains(u.teacherId)) {
              final used = existingAtTime
                  .where((e) => rr.teacherIds.contains(e.teacherId))
                  .length;
              if (used >= rr.maxConcurrent) return false;
            }
          }

          // 4b. Lịch Sinh hoạt chuyên môn (SHCM) theo Tổ chuyên môn
          if (u.teacherId.isNotEmpty && constraints.deptMeetingRules.isNotEmpty) {
            for (final dm in constraints.deptMeetingRules) {
              if (dm.teacherIds.contains(u.teacherId) &&
                  dm.matchesSlot(s.day, s.session, s.period)) {
                return false;
              }
            }
          }

          // 5a. 2 điểm trường xa: 1 GV chỉ dạy tối đa 1 điểm trường trong cùng 1 buổi
          if (constraints.singleCampusPerTeacherSession &&
              u.teacherId.isNotEmpty &&
              u.campus.isNotEmpty) {
            for (final e in entries) {
              if (e.teacherId == u.teacherId &&
                  e.day == s.day &&
                  e.session == s.session &&
                  e.campus.isNotEmpty &&
                  e.campus != u.campus) {
                return false;
              }
            }
          }

          // 5b. 2 điểm trường: GV không dạy 2 điểm trường khác nhau ở 2 tiết liền kề
          if (constraints.twoCampusTravelGap && u.teacherId.isNotEmpty) {
            for (final adjP in [s.period - 1, s.period + 1]) {
              if (adjP < 1 || adjP > 5) continue;
              final adjEntry =
                  teacherOccupied['${u.teacherId}|${s.day}|${s.session}|$adjP'];
              if (adjEntry != null &&
                  adjEntry.campus.isNotEmpty &&
                  u.campus.isNotEmpty &&
                  adjEntry.campus != u.campus) {
                return false;
              }
            }
          }
        }

        // MỨC 2 — Y tế học đường (chỉ nới ở relaxLevel >= 2 nếu không còn chỗ)
        if (relaxLevel < 2) {
          if (constraints.peAvoidHotPeriods && isPhysical) {
            if (s.session == 'morning' && s.period >= 5) return false;
            if (s.session == 'afternoon' && s.period == 1) return false;
          }
        }
      }

      if (relaxLevel < 2) {
        // 7. Y tế học đường: GDTC / GDQP&AN tối đa 1 tiết / ngày / lớp
        if (constraints.peNoSameDay && isPhysical) {
          if (candidateSlots.length > 1) return false;
          for (final e in entries) {
            if (e.classId == u.classId &&
                e.day == s0.day &&
                tkbIsPhysicalSubject(e.subject)) {
              return false;
            }
          }
        }

        // 8. Giới hạn tổng tiết / ngày & số tiết liên tiếp của GV
        if (u.teacherId.isNotEmpty) {
          final day = s0.day;
          final session = s0.session;
          int dayCount = candidateSlots.length;
          final sessionPeriods = <int>{for (final s in candidateSlots) s.period};
          for (final e in entries) {
            if (e.teacherId == u.teacherId && e.day == day) {
              dayCount++;
              if (e.session == session) {
                sessionPeriods.add(e.period);
              }
            }
          }
          if (maxPerDay > 0 && dayCount > maxPerDay) return false;
          if (maxConsec > 0 && sessionPeriods.length > maxConsec) {
            final sortedP = sessionPeriods.toList()..sort();
            int run = 1;
            for (int i = 1; i < sortedP.length; i++) {
              if (sortedP[i] == sortedP[i - 1] + 1) {
                run++;
                if (run > maxConsec) return false;
              } else {
                run = 1;
              }
            }
          }
        }
      }

      // MỨC 3 — Sư phạm phụ (nới đầu tiên ở relaxLevel >= 1 trước khi đụng tới Mức 2 & Mức 1)
      if (relaxLevel < 1) {
        if (candidateSlots.length == 2 && constraints.longBreakAfterPeriod > 0) {
          final p1 = candidateSlots[0].period;
          final p2 = candidateSlots[1].period;
          if (p1 == constraints.longBreakAfterPeriod &&
              p2 == constraints.longBreakAfterPeriod + 1) {
            return false;
          }
        }

        final uCurKey = tkbCurriculumItemKey(u.subject, u.subSubject);
        final weeklyCnt = classItemWeeklyCount['${u.classId}|$uCurKey'] ?? 1;
        final teachingDays = max(1, classTeachingDays[u.classId] ?? 5);

        int sameSubToday = 0;
        bool sameSubOtherSession = false;
        final sameSubSessionPeriods = <int>{
          for (final s in candidateSlots) s.period,
        };
        for (final e in entries) {
          if (e.classId == u.classId &&
              e.day == s0.day &&
              tkbCurriculumItemKey(e.subject, e.subSubject) == uCurKey) {
            sameSubToday++;
            if (e.session == s0.session) {
              sameSubSessionPeriods.add(e.period);
            } else {
              sameSubOtherSession = true;
            }
          }
        }

        if (constraints.hardCapSameSubjectPerDay) {
          final minRequiredPerDay = (weeklyCnt / teachingDays).ceil();
          final effectiveCap = max(constraints.maxSameSubjectPerDay, minRequiredPerDay);
          if (sameSubToday + candidateSlots.length > effectiveCap) {
            return false;
          }
        }

        if (constraints.noSameSubjectBothSessions &&
            weeklyCnt <= teachingDays &&
            sameSubOtherSession) {
          return false;
        }

        if (constraints.noSplitSameSubjectInSession &&
            sameSubSessionPeriods.length >= 2) {
          final sortedP = sameSubSessionPeriods.toList()..sort();
          for (int i = 1; i < sortedP.length; i++) {
            if (sortedP[i] != sortedP[i - 1] + 1) {
              return false;
            }
          }
        }
      }

      return true;
    }

    int evaluatePenalty(_TeachUnit u, List<_TimeSlot> candidateSlots) {
      int penalty = 0;
      final s0 = candidateSlots.first;

      // 1. Ưu tiên buổi (Sáng / Chiều) theo cấu hình PCCM
      if (u.preferredSession != 'any' && s0.session != u.preferredSession) {
        penalty += 35;
      }

      // 2. Kiểm tra số tiết cùng môn/phân môn trong cùng 1 ngày & ngày liền kề của lớp
      int sameSubToday = 0;
      int sameSubPrevNextDay = 0;
      final uCurKey = tkbCurriculumItemKey(u.subject, u.subSubject);
      for (final e in entries) {
        if (e.classId == u.classId &&
            tkbCurriculumItemKey(e.subject, e.subSubject) == uCurKey) {
          if (e.day == s0.day) sameSubToday++;
          if ((e.day - s0.day).abs() == 1) sameSubPrevNextDay++;
        }
      }
      final newSameToday = sameSubToday + candidateSlots.length;
      if (newSameToday > constraints.maxSameSubjectPerDay) {
        penalty += 80 * (newSameToday - constraints.maxSameSubjectPerDay);
      } else if (u.length == 1 && sameSubToday > 0) {
        penalty += 25;
      }
      if (constraints.spreadSubjectAcrossWeek && sameSubPrevNextDay > 0) {
        penalty += 8 * sameSubPrevNextDay;
      }

      // 3. Ưu tiên Tiết 1–3 & buổi Sáng cho môn tư duy nặng; môn nhẹ/năng khiếu về cuối buổi hoặc Chiều
      final isHeavy = tkbIsHeavySubject(u.subject, u.subSubject);
      final isLight = tkbIsLightSubject(u.subject, u.subSubject);
      if (constraints.preferMorningForHeavySubjects) {
        final twoSessions = (classHasMorning[u.classId] == true) &&
            (classHasAfternoon[u.classId] == true);
        for (final s in candidateSlots) {
          if (isHeavy) {
            if (twoSessions) {
              if (s.session == 'morning') {
                if (s.period == 4) {
                  penalty += 4;
                } else if (s.period >= 5) {
                  penalty += 16;
                }
              } else {
                penalty += (s.period <= 3) ? 14 : 20;
              }
            } else {
              if (s.period == 4) {
                penalty += 4;
              } else if (s.period >= 5) {
                penalty += 16;
              }
            }
          } else if (isLight) {
            if (s.session == 'morning' && s.period == 1) {
              penalty += 6;
            }
          }
        }
      }

      // 4. Hạn chế xếp quá 3 tiết môn nặng liên tiếp trong 1 buổi & cân bằng độ nặng trong ngày của lớp
      if (isHeavy &&
          (constraints.avoidHeavyConsecutiveForClass ||
              constraints.balanceClassDailyLoad)) {
        final heavySessionPeriods = <int>{
          for (final s in candidateSlots) s.period,
        };
        int heavyToday = candidateSlots.length;
        for (final e in entries) {
          if (e.classId == u.classId &&
              e.day == s0.day &&
              tkbIsHeavySubject(e.subject, e.subSubject)) {
            heavyToday++;
            if (e.session == s0.session) {
              heavySessionPeriods.add(e.period);
            }
          }
        }
        if (constraints.avoidHeavyConsecutiveForClass &&
            heavySessionPeriods.length >= 4) {
          final sortedP = heavySessionPeriods.toList()..sort();
          int run = 1;
          int maxRun = 1;
          for (int i = 1; i < sortedP.length; i++) {
            if (sortedP[i] == sortedP[i - 1] + 1) {
              run++;
              if (run > maxRun) maxRun = run;
            } else {
              run = 1;
            }
          }
          if (maxRun >= 4) {
            penalty += (maxRun - 3) * 20;
          }
        }
        if (constraints.balanceClassDailyLoad && heavyToday >= 4) {
          penalty += (heavyToday - 3) * 12;
        }
      }

      // 5. Giảm tiết trống (lõng chõng) giữa buổi & gom buổi dạy cho GV
      if (u.teacherId.isNotEmpty &&
          (constraints.minimizeTeacherGaps ||
              constraints.compactTeacherSessions)) {
        final existingSessionPeriods = <int>{};
        for (final e in entries) {
          if (e.teacherId == u.teacherId &&
              e.day == s0.day &&
              e.session == s0.session) {
            existingSessionPeriods.add(e.period);
          }
        }
        if (constraints.compactTeacherSessions &&
            existingSessionPeriods.isEmpty) {
          penalty += 6;
        }
        if (constraints.minimizeTeacherGaps) {
          final periods = <int>{
            ...existingSessionPeriods,
            for (final s in candidateSlots) s.period,
          };
          if (periods.length >= 2) {
            final minP = periods.reduce(min);
            final maxP = periods.reduce(max);
            final gaps = (maxP - minP + 1) - periods.length;
            penalty += gaps * 12;
          }
        }
      }

      // 5b. Ép lớp học lấp từ Tiết 1 trở xuống để không bị trống tiết giữa buổi
      if (constraints.noClassSessionGaps) {
        for (final s in candidateSlots) {
          if (s.period > 1) {
            int emptyBefore = 0;
            for (int prevP = 1; prevP < s.period; prevP++) {
              final prevKey = '${u.classId}|${s.day}|${s.session}|$prevP';
              final inCand = candidateSlots.any((cs) => cs.period == prevP);
              if (!inCand && !classOccupied.containsKey(prevKey)) {
                emptyBefore++;
              }
            }
            if (emptyBefore > 0) {
              penalty += emptyBefore * 14;
            }
          }
        }
      }

      // 5c. Ưu tiên bố trí ít nhất 1 ngày nghỉ trọn vẹn/tuần cho GV (tự chọn ngày linh hoạt)
      if (u.teacherId.isNotEmpty &&
          (constraints.preferTeacherDayOff ||
              constraints.priorityDayOffTeacherIds.contains(u.teacherId))) {
        final teacherDays = <int>{};
        for (final e in entries) {
          if (e.teacherId == u.teacherId) teacherDays.add(e.day);
        }
        if (!teacherDays.contains(s0.day)) {
          final schoolDays = classTeachingDays.values.isEmpty
              ? 6
              : classTeachingDays.values.reduce(max);
          final isPrioOff =
              constraints.priorityDayOffTeacherIds.contains(u.teacherId);
          if (teacherDays.length + 1 >= schoolDays) {
            penalty += isPrioOff ? 45 : 22;
          } else if (isPrioOff && teacherDays.length >= 4) {
            penalty += 14;
          }
        }
      }

      // 5d. Ưu tiên GV thai sản / nuôi con nhỏ < 12 tháng (tránh Tiết 1 Sáng & Tiết cuối buổi)
      if (u.teacherId.isNotEmpty &&
          constraints.priorityCareTeacherIds.contains(u.teacherId)) {
        for (final s in candidateSlots) {
          if (s.session == 'morning' && s.period == 1) {
            penalty += 26;
          } else if (s.session == 'afternoon' &&
              s.period == s.maxPeriodInSession) {
            penalty += 26;
          } else if (s.session == 'morning' &&
              s.period == s.maxPeriodInSession) {
            penalty += 14;
          }
        }
      }

            // 6. Hạn chế tiết 1 / tiết cuối cho Ban Giám hiệu (BGH)
      if (constraints.avoidFirstLastForManagers &&
          u.teacherId.isNotEmpty &&
          constraints.managerTeacherIds.contains(u.teacherId)) {
        for (final s in candidateSlots) {
          if (s.period == 1 || s.period == s.maxPeriodInSession) {
            penalty += 22;
          }
        }
      }

      // 7. Dồn tiết lệch khối vào sáng Thứ 7 (ưu tiên lấp T2–T6 hợp lý)
      if (constraints.putExtraGradePeriodsOnSaturday && s0.day == 7) {
        penalty += 4;
      }

      // 8. Khóa cứng buổi học: ưu tiên lấp kín 100% các buổi khóa cứng trước,
      // dồn tiết trống/dư sang buổi mở để toàn trường học nghỉ đồng bộ (chỉ lệch tối đa buổi mở)
      if (slotConfig.lockedSessionCount > 0 &&
          !slotConfig.isSessionLocked(s0.day, s0.session)) {
        penalty += 52;
      }

      if (randomizeTieBreak) {
        penalty += rng.nextInt(5);
      }
      return penalty;
    }

    int totalPenalty = 0;
    int splitDoubleCount = 0;
    final unplacedStrict = <_TeachUnit>[];

    bool tryPlaceUnit(
      _TeachUnit u,
      List<_TimeSlot> clsSlots, {
      required int relaxLevel,
    }) {
      List<_TimeSlot>? bestPick;
      int bestPen = 1 << 30;

      if (u.length == 2) {
        for (int i = 0; i < clsSlots.length - 1; i++) {
          final a = clsSlots[i];
          final b = clsSlots[i + 1];
          if (a.day == b.day && a.session == b.session && b.period == a.period + 1) {
            final pair = [a, b];
            if (canPlaceAt(u, pair, relaxLevel: relaxLevel)) {
              final pen = evaluatePenalty(u, pair);
              if (pen < bestPen) {
                bestPen = pen;
                bestPick = pair;
              }
            }
          }
        }
      } else {
        for (final s in clsSlots) {
          final single = [s];
          if (canPlaceAt(u, single, relaxLevel: relaxLevel)) {
            final pen = evaluatePenalty(u, single);
            if (pen < bestPen) {
              bestPen = pen;
              bestPick = single;
            }
          }
        }
      }

      if (bestPick != null) {
        totalPenalty += bestPen;
        for (final s in bestPick) {
          addEntry(TkbSlotEntry(
            day: s.day,
            session: s.session,
            period: s.period,
            classId: u.classId,
            className: u.className,
            subject: u.subject,
            subSubject: u.subSubject,
            teacherId: u.teacherId,
            teacherName: u.teacherName,
            isDoublePart: u.length == 2,
            roomGroup: u.roomGroup,
            campus: u.campus,
          ));
        }
        return true;
      }
      return false;
    }

    /// Hoán đổi 1 bước trong cùng lớp để cứu tiết bị kẹt (đẩy 1 tiết đang chiếm chỗ sang ô trống khác
    /// cùng mức relaxLevel, nhường ô đó cho tiết đang kẹt) — tránh phải nới ràng buộc không cần thiết!
    bool trySwapRescue(
      _TeachUnit u,
      List<_TimeSlot> clsSlots, {
      required int relaxLevel,
    }) {
      if (u.length != 1) return false;
      final emptySlots = clsSlots
          .where((s) => !classOccupied.containsKey('${u.classId}|${s.key}'))
          .toList();
      if (emptySlots.isEmpty) return false;

      for (final occSlot in clsSlots) {
        final blocker = classOccupied['${u.classId}|${occSlot.key}'];
        if (blocker == null || blocker.isFixed || blocker.isLocked) continue;
        // Nhanh: GV của u phải đang rảnh ở occSlot
        if (u.teacherId.isNotEmpty &&
            teacherOccupied.containsKey('${u.teacherId}|${occSlot.key}')) {
          continue;
        }
        removeEntry(blocker);
        final uFitsAtOcc = canPlaceAt(u, [occSlot], relaxLevel: relaxLevel);
        if (uFitsAtOcc) {
          final newEntryU = TkbSlotEntry(
            day: occSlot.day,
            session: occSlot.session,
            period: occSlot.period,
            classId: u.classId,
            className: u.className,
            subject: u.subject,
            subSubject: u.subSubject,
            teacherId: u.teacherId,
            teacherName: u.teacherName,
            isDoublePart: false,
            roomGroup: u.roomGroup,
            campus: u.campus,
          );
          addEntry(newEntryU);
          final blockerUnit = _TeachUnit(
            classId: blocker.classId,
            className: blocker.className,
            grade: u.grade,
            teacherId: blocker.teacherId,
            teacherName: blocker.teacherName,
            subject: blocker.subject,
            subSubject: blocker.subSubject,
            length: 1,
            roomGroup: blocker.roomGroup,
            preferredSession: 'any',
            campus: blocker.campus,
            priority: 0,
          );
          _TimeSlot? bestTarget;
          int bestPen = 1 << 30;
          for (final targetSlot in emptySlots) {
            if (canPlaceAt(blockerUnit, [targetSlot], relaxLevel: relaxLevel)) {
              final pen = evaluatePenalty(blockerUnit, [targetSlot]);
              if (pen < bestPen) {
                bestPen = pen;
                bestTarget = targetSlot;
              }
            }
          }
          if (bestTarget != null) {
            addEntry(blocker.copyWith(
              day: bestTarget.day,
              session: bestTarget.session,
              period: bestTarget.period,
              isDoublePart: false,
            ));
            totalPenalty += bestPen;
            return true;
          }
          removeEntry(newEntryU);
        }
        addEntry(blocker);
      }

      // TIER B (Cross-Class Teacher Kempe Unblock):
      // Nếu u có ô trống trong lớp mình nhưng chỉ bị kẹt do GV đang dạy lớp khác ở đúng ô đó,
      // thử dời tiết gây chặn ở lớp kia sang 1 ô trống hợp lệ của lớp kia!
      if (u.teacherId.isNotEmpty) {
        final gradeByCls = {for (final c in classes) c.id: c.grade};
        for (final eSlot in emptySlots) {
          final tBlocker = teacherOccupied['${u.teacherId}|${eSlot.key}'];
          if (tBlocker == null ||
              tBlocker.isFixed ||
              tBlocker.isLocked ||
              tBlocker.isDoublePart ||
              tBlocker.classId == u.classId) {
            continue;
          }
          final otherSlots = classSlotsMap[tBlocker.classId] ?? const <_TimeSlot>[];
          final otherEmpty = otherSlots
              .where((s) => !classOccupied.containsKey('${tBlocker.classId}|${s.key}'))
              .toList();
          if (otherEmpty.isEmpty) continue;

          removeEntry(tBlocker);
          if (canPlaceAt(u, [eSlot], relaxLevel: relaxLevel)) {
            final newU = TkbSlotEntry(
              day: eSlot.day,
              session: eSlot.session,
              period: eSlot.period,
              classId: u.classId,
              className: u.className,
              subject: u.subject,
              subSubject: u.subSubject,
              teacherId: u.teacherId,
              teacherName: u.teacherName,
              isDoublePart: false,
              roomGroup: u.roomGroup,
              campus: u.campus,
            );
            addEntry(newU);
            final tbUnit = _TeachUnit(
              classId: tBlocker.classId,
              className: tBlocker.className,
              grade: gradeByCls[tBlocker.classId] ?? '',
              teacherId: tBlocker.teacherId,
              teacherName: tBlocker.teacherName,
              subject: tBlocker.subject,
              subSubject: tBlocker.subSubject,
              length: 1,
              roomGroup: tBlocker.roomGroup,
              preferredSession: 'any',
              campus: tBlocker.campus,
              priority: 0,
            );
            _TimeSlot? bestOtherTarget;
            int bestOtherPen = 1 << 30;
            for (final oTarget in otherEmpty) {
              if (canPlaceAt(tbUnit, [oTarget], relaxLevel: relaxLevel)) {
                final pen = evaluatePenalty(tbUnit, [oTarget]);
                if (pen < bestOtherPen) {
                  bestOtherPen = pen;
                  bestOtherTarget = oTarget;
                }
              }
            }
            if (bestOtherTarget != null) {
              addEntry(tBlocker.copyWith(
                day: bestOtherTarget.day,
                session: bestOtherTarget.session,
                period: bestOtherTarget.period,
                isDoublePart: false,
              ));
              totalPenalty += bestOtherPen;
              return true;
            }
            removeEntry(newU);
          }
          addEntry(tBlocker);
        }
      }

      // TIER C (FET-Style Deep Recursive Ejection Chain, độ sâu tối đa 4 tầng + Tabu chống lặp):
      // Tự động đẩy dây chuyền A -> B -> C -> D -> ô trống trong lớp để giữ 100% ràng buộc cứng!
      int recBudget = 90;
      final visitedSlotKeys = <String>{};

      bool tryRecursiveEject(_TeachUnit targetU, int depth) {
        if (recBudget <= 0 || depth > 4) return false;
        final tClsSlots = classSlotsMap[targetU.classId] ?? const <_TimeSlot>[];
        // Trước tiên kiểm tra xem có ô trống trực tiếp nào hợp lệ không
        _TimeSlot? directEmpty;
        int bestPen = 1 << 30;
        for (final s in tClsSlots) {
          if (classOccupied.containsKey('${targetU.classId}|${s.key}')) continue;
          if (canPlaceAt(targetU, [s], relaxLevel: relaxLevel)) {
            final pen = evaluatePenalty(targetU, [s]);
            if (pen < bestPen) {
              bestPen = pen;
              directEmpty = s;
            }
          }
        }
        if (directEmpty != null) {
          addEntry(TkbSlotEntry(
            day: directEmpty.day,
            session: directEmpty.session,
            period: directEmpty.period,
            classId: targetU.classId,
            className: targetU.className,
            subject: targetU.subject,
            subSubject: targetU.subSubject,
            teacherId: targetU.teacherId,
            teacherName: targetU.teacherName,
            isDoublePart: false,
            roomGroup: targetU.roomGroup,
            campus: targetU.campus,
          ));
          totalPenalty += bestPen;
          return true;
        }
        if (depth >= 4) return false;

        // Nếu chưa có ô trống trực tiếp -> thử đẩy 1 tiết đang chiếm chỗ rồi đệ quy tiếp
        for (final occSlot in tClsSlots) {
          if (recBudget <= 0) break;
          final visitKey = '${targetU.classId}|${occSlot.key}';
          if (visitedSlotKeys.contains(visitKey)) continue;
          final blocker = classOccupied[visitKey];
          if (blocker == null ||
              blocker.isFixed ||
              blocker.isLocked ||
              blocker.isDoublePart) {
            continue;
          }
          if (targetU.teacherId.isNotEmpty &&
              blocker.teacherId != targetU.teacherId &&
              teacherOccupied.containsKey('${targetU.teacherId}|${occSlot.key}')) {
            continue;
          }
          recBudget--;
          visitedSlotKeys.add(visitKey);
          removeEntry(blocker);
          if (canPlaceAt(targetU, [occSlot], relaxLevel: relaxLevel)) {
            final placed = TkbSlotEntry(
              day: occSlot.day,
              session: occSlot.session,
              period: occSlot.period,
              classId: targetU.classId,
              className: targetU.className,
              subject: targetU.subject,
              subSubject: targetU.subSubject,
              teacherId: targetU.teacherId,
              teacherName: targetU.teacherName,
              isDoublePart: false,
              roomGroup: targetU.roomGroup,
              campus: targetU.campus,
            );
            addEntry(placed);
            final nextUnit = _TeachUnit(
              classId: blocker.classId,
              className: blocker.className,
              grade: targetU.grade,
              teacherId: blocker.teacherId,
              teacherName: blocker.teacherName,
              subject: blocker.subject,
              subSubject: blocker.subSubject,
              length: 1,
              roomGroup: blocker.roomGroup,
              preferredSession: 'any',
              campus: blocker.campus,
              priority: 0,
            );
            if (tryRecursiveEject(nextUnit, depth + 1)) {
              return true;
            }
            removeEntry(placed);
          }
          addEntry(blocker);
          visitedSlotKeys.remove(visitKey);
        }
        return false;
      }

      return tryRecursiveEject(u, 1);
    }

    // Vòng 1: Xếp với 100% ràng buộc cứng (relaxLevel = 0)
    for (final u in ordered) {
      final clsSlots = classSlotsMap[u.classId] ?? const [];
      if (tryPlaceUnit(u, clsSlots, relaxLevel: 0)) {
        continue;
      }
      if (u.length == 2) {
        // Nếu không tìm được 2 tiết liền kề hợp lệ, thử tách thành 2 tiết đơn (vẫn giữ 100% ràng buộc cứng)
        splitDoubleCount++;
        for (int k = 0; k < 2; k++) {
          final splitUnit = _TeachUnit(
            classId: u.classId,
            className: u.className,
            grade: u.grade,
            teacherId: u.teacherId,
            teacherName: u.teacherName,
            subject: u.subject,
            subSubject: u.subSubject,
            length: 1,
            roomGroup: u.roomGroup,
            preferredSession: u.preferredSession,
            campus: u.campus,
            priority: u.priority,
          );
          if (!tryPlaceUnit(splitUnit, clsSlots, relaxLevel: 0) &&
              !trySwapRescue(splitUnit, clsSlots, relaxLevel: 0)) {
            unplacedStrict.add(splitUnit);
          }
        }
      } else {
        if (!trySwapRescue(u, clsSlots, relaxLevel: 0)) {
          unplacedStrict.add(u);
        }
      }
    }

    // Vòng 2 (Cứu đủ 100% tiết theo đúng thang bậc ưu tiên từ THẤP -> CAO):
    // Tuyệt đối không bỏ thiếu tiết chỉ vì ràng buộc ưu tiên thấp hơn!
    // Tầng 1: Nới Mức 3 (sư phạm phụ) -> Tầng 2: Nới Mức 2 (GDTC/giới hạn tiết ngày GV)
    // -> Tầng 3: Nới Mức 1 (phòng/2 điểm/SHCM/lịch bận GV). Luôn giữ Mức 0 (không trùng lớp/GV).
    for (final u in unplacedStrict) {
      final k = unitConflictKey(u);
      conflictWeights[k] = (conflictWeights[k] ?? 0) + 40;
      if (u.teacherId.isNotEmpty) {
        final tk = 'T|${u.teacherId}';
        conflictWeights[tk] = (conflictWeights[tk] ?? 0) + 6;
      }
    }

    final unplaced = <_TeachUnit>[];
    int relaxedPedagogicalCount = 0;
    int relaxedHealthLimitCount = 0;
    int relaxedScheduleRuleCount = 0;
    for (final u in unplacedStrict) {
      final clsSlots = classSlotsMap[u.classId] ?? const [];
      if (tryPlaceUnit(u, clsSlots, relaxLevel: 1) ||
          trySwapRescue(u, clsSlots, relaxLevel: 1)) {
        relaxedPedagogicalCount += u.length;
      } else if (tryPlaceUnit(u, clsSlots, relaxLevel: 2) ||
          trySwapRescue(u, clsSlots, relaxLevel: 2)) {
        relaxedHealthLimitCount += u.length;
      } else if (tryPlaceUnit(u, clsSlots, relaxLevel: 3) ||
          trySwapRescue(u, clsSlots, relaxLevel: 3)) {
        relaxedScheduleRuleCount += u.length;
      } else {
        unplaced.add(u);
      }
    }
    int relaxedCount =
        relaxedPedagogicalCount + relaxedHealthLimitCount + relaxedScheduleRuleCount;

    // Helper dựng _TeachUnit từ TkbSlotEntry để kiểm tra dồn tiết / hoán đổi
    _TeachUnit unitFromEntry(TkbSlotEntry e, String grade) => _TeachUnit(
          classId: e.classId,
          className: e.className,
          grade: grade,
          teacherId: e.teacherId,
          teacherName: e.teacherName,
          subject: e.subject,
          subSubject: e.subSubject,
          length: 1,
          roomGroup: e.roomGroup,
          preferredSession: 'any',
          campus: e.campus,
          priority: 0,
        );

    // Vòng 3 (Nâng cấp 3 pha): Dồn khít TUYỆT ĐỐI tiết trống giữa buổi của lớp học (0 trống T1/T2 giữa buổi)
    if (constraints.noClassSessionGaps) {
      bool movedAny = true;
      int guard = 0;
      while (movedAny && guard < 18) {
        movedAny = false;
        guard++;
        for (final cls in classes) {
          final clsSlots = classSlotsMap[cls.id] ?? const [];
          final byDaySes = <String, List<_TimeSlot>>{};
          for (final s in clsSlots) {
            byDaySes.putIfAbsent('${s.day}|${s.session}', () => []).add(s);
          }
          for (final slotList in byDaySes.values) {
            slotList.sort((a, b) => a.period.compareTo(b.period));
          }

          for (final kv in byDaySes.entries) {
            final slotList = kv.value;
            for (int i = 0; i < slotList.length; i++) {
              final gapSlot = slotList[i];
              if (classOccupied.containsKey('${cls.id}|${gapSlot.key}')) {
                continue;
              }
              // Chỉ là lỗ trống GIỮA BUỔI nếu phía sau trong cùng buổi vẫn còn tiết học
              bool hasLaterOccupied = false;
              for (int k = i + 1; k < slotList.length; k++) {
                if (classOccupied.containsKey('${cls.id}|${slotList[k].key}')) {
                  hasLaterOccupied = true;
                  break;
                }
              }
              if (!hasLaterOccupied) break;

              bool filledGap = false;

              // PHA 3A: Kéo tiết từ phía sau trong CÙNG BUỔI lên lấp gapSlot (thử relaxLevel 0 -> 1 -> 2)
              for (int rl = 0; rl <= 2 && !filledGap; rl++) {
                for (int allowSplit = 0; allowSplit <= 1 && !filledGap; allowSplit++) {
                  if (allowSplit == 1 && rl == 0) continue;
                  for (int j = slotList.length - 1; j > i; j--) {
                    final srcSlot = slotList[j];
                    final srcEntry = classOccupied['${cls.id}|${srcSlot.key}'];
                    if (srcEntry == null || srcEntry.isFixed || srcEntry.isLocked) {
                      continue;
                    }
                    if (allowSplit == 0 && srcEntry.isDoublePart) continue;

                    removeEntry(srcEntry);
                    final probeUnit = unitFromEntry(srcEntry, cls.grade);
                    if (canPlaceAt(probeUnit, [gapSlot], relaxLevel: rl)) {
                      addEntry(srcEntry.copyWith(
                        day: gapSlot.day,
                        session: gapSlot.session,
                        period: gapSlot.period,
                        isDoublePart: false,
                      ));
                      movedAny = true;
                      filledGap = true;
                      break;
                    } else {
                      addEntry(srcEntry);
                    }
                  }
                }
              }

              // PHA 3B: Kéo tiết CUỐI BUỔI của một ngày/buổi KHÁC sang lấp gapSlot (không tạo lỗ trống mới)
              if (!filledGap) {
                for (int rl = 0; rl <= 2 && !filledGap; rl++) {
                  for (final otherKv in byDaySes.entries) {
                    if (otherKv.key == kv.key) continue;
                    final oList = otherKv.value;
                    // Tìm tiết xếp sau cùng (lớn nhất) của buổi khác
                    _TimeSlot? lastOccSlot;
                    TkbSlotEntry? lastEntry;
                    for (int j = oList.length - 1; j >= 0; j--) {
                      final e = classOccupied['${cls.id}|${oList[j].key}'];
                      if (e != null) {
                        lastOccSlot = oList[j];
                        lastEntry = e;
                        break;
                      }
                    }
                    if (lastOccSlot == null ||
                        lastEntry == null ||
                        lastEntry.isFixed ||
                        lastEntry.isLocked) {
                      continue;
                    }
                    if (rl == 0 && lastEntry.isDoublePart) continue;

                    removeEntry(lastEntry);
                    final probeUnit = unitFromEntry(lastEntry, cls.grade);
                    if (canPlaceAt(probeUnit, [gapSlot], relaxLevel: rl)) {
                      addEntry(lastEntry.copyWith(
                        day: gapSlot.day,
                        session: gapSlot.session,
                        period: gapSlot.period,
                        isDoublePart: false,
                      ));
                      movedAny = true;
                      filledGap = true;
                      break;
                    } else {
                      addEntry(lastEntry);
                    }
                  }
                }
              }

              // PHA 3C: Đảo 1 bước (midEntry -> gapSlot, lastEntry -> midSlot) để lấp dứt điểm lỗ trống
              if (!filledGap) {
                // Thu thập danh sách tiết cuối buổi (có thể gỡ mà không tạo lỗ trống)
                final tailEntries = <({TkbSlotEntry entry, _TimeSlot slot})>[];
                for (final oList in byDaySes.values) {
                  for (int j = oList.length - 1; j >= 0; j--) {
                    final e = classOccupied['${cls.id}|${oList[j].key}'];
                    if (e != null) {
                      if (!e.isFixed && !e.isLocked) {
                        tailEntries.add((entry: e, slot: oList[j]));
                      }
                      break;
                    }
                  }
                }
                for (int rl = 0; rl <= 2 && !filledGap; rl++) {
                  for (final tail in tailEntries) {
                    if (filledGap) break;
                    for (final midSlot in clsSlots) {
                      final midEntry = classOccupied['${cls.id}|${midSlot.key}'];
                      if (midEntry == null ||
                          midEntry == tail.entry ||
                          midEntry.isFixed ||
                          midEntry.isLocked) {
                        continue;
                      }
                      if (rl == 0 && (midEntry.isDoublePart || tail.entry.isDoublePart)) {
                        continue;
                      }
                      // Nhanh: GV của midEntry phải rảnh ở gapSlot
                      if (midEntry.teacherId.isNotEmpty &&
                          midEntry.teacherId != tail.entry.teacherId &&
                          teacherOccupied.containsKey('${midEntry.teacherId}|${gapSlot.key}')) {
                        continue;
                      }
                      removeEntry(tail.entry);
                      removeEntry(midEntry);
                      final midUnit = unitFromEntry(midEntry, cls.grade);
                      final tailUnit = unitFromEntry(tail.entry, cls.grade);
                      if (canPlaceAt(midUnit, [gapSlot], relaxLevel: rl)) {
                        final movedMid = midEntry.copyWith(
                          day: gapSlot.day,
                          session: gapSlot.session,
                          period: gapSlot.period,
                          isDoublePart: false,
                        );
                        addEntry(movedMid);
                        if (canPlaceAt(tailUnit, [midSlot], relaxLevel: rl)) {
                          addEntry(tail.entry.copyWith(
                            day: midSlot.day,
                            session: midSlot.session,
                            period: midSlot.period,
                            isDoublePart: false,
                          ));
                          movedAny = true;
                          filledGap = true;
                          break;
                        } else {
                          removeEntry(movedMid);
                          addEntry(midEntry);
                          addEntry(tail.entry);
                        }
                      } else {
                        addEntry(midEntry);
                        addEntry(tail.entry);
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }

    // Vòng 3D: Dồn kín 100% các buổi đã KHÓA CỨNG (kéo tiết cuối từ buổi mở sang lấp mọi ô trống buổi khóa)
    // giúp cả trường học & nghỉ đồng bộ, chỉ lệch tối đa trên buổi mở (không khóa).
    if (slotConfig.lockedSessionCount > 0) {
      bool movedLocked = true;
      int guardLocked = 0;
      while (movedLocked && guardLocked < 16) {
        movedLocked = false;
        guardLocked++;
        for (final cls in classes) {
          final clsSlots = classSlotsMap[cls.id] ?? const <_TimeSlot>[];
          final byDaySes = <String, List<_TimeSlot>>{};
          for (final s in clsSlots) {
            byDaySes.putIfAbsent('${s.day}|${s.session}', () => <_TimeSlot>[]).add(s);
          }
          for (final list in byDaySes.values) {
            list.sort((a, b) => a.period.compareTo(b.period));
          }

          final emptyLockedSlots = <_TimeSlot>[];
          for (final kv in byDaySes.entries) {
            final list = kv.value;
            if (list.isEmpty) continue;
            if (!slotConfig.isSessionLocked(list.first.day, list.first.session)) {
              continue;
            }
            for (final s in list) {
              if (!classOccupied.containsKey('${cls.id}|${s.key}')) {
                emptyLockedSlots.add(s);
              }
            }
          }
          if (emptyLockedSlots.isEmpty) continue;

          for (final targetSlot in emptyLockedSlots) {
            if (classOccupied.containsKey('${cls.id}|${targetSlot.key}')) {
              continue;
            }
            final unlockedTails = <({TkbSlotEntry entry, _TimeSlot slot})>[];
            for (final kv in byDaySes.entries) {
              final list = kv.value;
              if (list.isEmpty) continue;
              if (slotConfig.isSessionLocked(list.first.day, list.first.session)) {
                continue;
              }
              for (int j = list.length - 1; j >= 0; j--) {
                final e = classOccupied['${cls.id}|${list[j].key}'];
                if (e != null) {
                  if (!e.isFixed && !e.isLocked) {
                    unlockedTails.add((entry: e, slot: list[j]));
                  }
                  break;
                }
              }
            }
            if (unlockedTails.isEmpty) break;

            bool filledTarget = false;
            for (int rl = 0; rl <= 2 && !filledTarget; rl++) {
              for (final tail in unlockedTails) {
                if (rl == 0 && tail.entry.isDoublePart) continue;
                removeEntry(tail.entry);
                final probe = unitFromEntry(tail.entry, cls.grade);
                if (canPlaceAt(probe, [targetSlot], relaxLevel: rl)) {
                  addEntry(tail.entry.copyWith(
                    day: targetSlot.day,
                    session: targetSlot.session,
                    period: targetSlot.period,
                    isDoublePart: false,
                  ));
                  movedLocked = true;
                  filledTarget = true;
                  break;
                } else {
                  addEntry(tail.entry);
                }
              }
            }

            if (!filledTarget) {
              for (int rl = 0; rl <= 2 && !filledTarget; rl++) {
                for (final tail in unlockedTails) {
                  if (filledTarget) break;
                  for (final midSlot in clsSlots) {
                    final midEntry = classOccupied['${cls.id}|${midSlot.key}'];
                    if (midEntry == null ||
                        midEntry == tail.entry ||
                        midEntry.isFixed ||
                        midEntry.isLocked) {
                      continue;
                    }
                    if (rl == 0 &&
                        (midEntry.isDoublePart || tail.entry.isDoublePart)) {
                      continue;
                    }
                    if (midEntry.teacherId.isNotEmpty &&
                        midEntry.teacherId != tail.entry.teacherId &&
                        teacherOccupied
                            .containsKey('${midEntry.teacherId}|${targetSlot.key}')) {
                      continue;
                    }
                    removeEntry(tail.entry);
                    removeEntry(midEntry);
                    final midUnit = unitFromEntry(midEntry, cls.grade);
                    final tailUnit = unitFromEntry(tail.entry, cls.grade);
                    if (canPlaceAt(midUnit, [targetSlot], relaxLevel: rl)) {
                      final movedMid = midEntry.copyWith(
                        day: targetSlot.day,
                        session: targetSlot.session,
                        period: targetSlot.period,
                        isDoublePart: false,
                      );
                      addEntry(movedMid);
                      if (canPlaceAt(tailUnit, [midSlot], relaxLevel: rl)) {
                        addEntry(tail.entry.copyWith(
                          day: midSlot.day,
                          session: midSlot.session,
                          period: midSlot.period,
                          isDoublePart: false,
                        ));
                        movedLocked = true;
                        filledTarget = true;
                        break;
                      } else {
                        removeEntry(movedMid);
                        addEntry(midEntry);
                        addEntry(tail.entry);
                      }
                    } else {
                      addEntry(midEntry);
                      addEntry(tail.entry);
                    }
                  }
                }
              }
            }
          }
        }
      }
    }

    // Vòng 3B (Strict Constraint Repair Pass): Chữa ngược các tiết bị nới ở Vòng 2
    // bằng hoán đổi trong cùng lớp hoặc dời sang ô hợp lệ ở mức relaxLevel = 0!
    {
      final gradeByClsRepair = {for (final c in classes) c.id: c.grade};
      final slotMapRepair = <String, Map<String, _TimeSlot>>{
        for (final cls in classes)
          cls.id: {
            for (final s in (classSlotsMap[cls.id] ?? const <_TimeSlot>[])) s.key: s,
          },
      };

      bool isEntryStrictValid(TkbSlotEntry e) {
        if (e.isDoublePart) return true;
        final sMap = slotMapRepair[e.classId];
        final slot = sMap?[e.timeKey];
        if (slot == null) return true;
        final u = unitFromEntry(e, gradeByClsRepair[e.classId] ?? '');
        removeEntry(e);
        final ok = canPlaceAt(u, [slot], relaxLevel: 0);
        addEntry(e);
        return ok;
      }

      if (relaxedCount > 0) {
        final repSw = Stopwatch()..start();
        for (int rPass = 0; rPass < 3; rPass++) {
          if (repSw.elapsedMilliseconds > 140) break;
          bool repairedAny = false;
          final snapshot = List<TkbSlotEntry>.from(entries);
          for (final eA in snapshot) {
            if (repSw.elapsedMilliseconds > 140) break;
            if (eA.isFixed || eA.isLocked || eA.isDoublePart) continue;
            if (!entries.contains(eA)) continue;
            if (isEntryStrictValid(eA)) continue;

            final clsMap = slotMapRepair[eA.classId];
            final slotA = clsMap?[eA.timeKey];
            if (clsMap == null || slotA == null) continue;
            final clsGrade = gradeByClsRepair[eA.classId] ?? '';
            final uA = unitFromEntry(eA, clsGrade);

            // 1. Thử hoán đổi với 1 tiết cùng lớp sao cho CẢ HAI đều đạt relaxLevel = 0
            final peers = entries
                .where((e) =>
                    e != eA &&
                    e.classId == eA.classId &&
                    !e.isFixed &&
                    !e.isLocked &&
                    !e.isDoublePart)
                .toList();
            bool fixed = false;
            for (final eB in peers) {
              final slotB = clsMap[eB.timeKey];
              if (slotB == null) continue;
              if (eA.teacherId.isNotEmpty &&
                  eA.teacherId != eB.teacherId &&
                  teacherOccupied.containsKey('${eA.teacherId}|${slotB.key}')) {
                continue;
              }
              if (eB.teacherId.isNotEmpty &&
                  eA.teacherId != eB.teacherId &&
                  teacherOccupied.containsKey('${eB.teacherId}|${slotA.key}')) {
                continue;
              }
              removeEntry(eA);
              removeEntry(eB);
              final uB = unitFromEntry(eB, clsGrade);
              if (canPlaceAt(uA, [slotB], relaxLevel: 0)) {
                final newA = eA.copyWith(
                  day: slotB.day,
                  session: slotB.session,
                  period: slotB.period,
                );
                addEntry(newA);
                if (canPlaceAt(uB, [slotA], relaxLevel: 0)) {
                  addEntry(eB.copyWith(
                    day: slotA.day,
                    session: slotA.session,
                    period: slotA.period,
                  ));
                  fixed = true;
                  repairedAny = true;
                  break;
                }
                removeEntry(newA);
              }
              addEntry(eA);
              addEntry(eB);
            }
            if (fixed) continue;

            // 2. Nếu lớp còn ô trống ở cuối buổi (không tạo lỗ trống), thử dời thẳng eA sang đó
            final clsSlots = classSlotsMap[eA.classId] ?? const <_TimeSlot>[];
            for (final candSlot in clsSlots) {
              if (classOccupied.containsKey('${eA.classId}|${candSlot.key}')) continue;
              if (constraints.noClassSessionGaps && candSlot.period > 1) {
                final prevKey = '${eA.classId}|${candSlot.day}|${candSlot.session}|${candSlot.period - 1}';
                if (!classOccupied.containsKey(prevKey)) continue;
              }
              removeEntry(eA);
              if (canPlaceAt(uA, [candSlot], relaxLevel: 0)) {
                addEntry(eA.copyWith(
                  day: candSlot.day,
                  session: candSlot.session,
                  period: candSlot.period,
                ));
                repairedAny = true;
                break;
              }
              addEntry(eA);
            }
          }
          if (!repairedAny) break;
        }

        // Kiểm toán lại số tiết thực sự còn vi phạm mức 0 sau khi sửa ngược
        int remainingViolations = 0;
        for (final e in List<TkbSlotEntry>.from(entries)) {
          if (e.isFixed || e.isLocked) continue;
          if (!isEntryStrictValid(e)) remainingViolations++;
        }
        if (remainingViolations < relaxedCount) {
          relaxedCount = remainingViolations;
          if (remainingViolations == 0) {
            relaxedPedagogicalCount = 0;
            relaxedHealthLimitCount = 0;
            relaxedScheduleRuleCount = 0;
          }
        }
      }
    }

    // Vòng 4: Local Search Hill-Climbing Swap — giảm mạnh tiết trống (lõng chõng) GV,
    // tăng ngày nghỉ trọn vẹn, giữ BGH tránh T1/T cuối & hỗ trợ đảo cả cặp tiết đôi!
    // Hoán đổi trong CÙNG 1 LỚP -> bảo toàn 100% đủ tiết & 0 lỗ trống lớp học!
    if (constraints.minimizeTeacherGaps ||
        constraints.preferTeacherDayOff ||
        constraints.avoidFirstLastForManagers) {
      final optSw = Stopwatch()..start();

      final slotLookupByClass = <String, Map<String, _TimeSlot>>{};
      for (final cls in classes) {
        slotLookupByClass[cls.id] = {
          for (final s in (classSlotsMap[cls.id] ?? const <_TimeSlot>[])) s.key: s,
        };
      }
      final gradeByClass = {for (final c in classes) c.id: c.grade};

      int evalTeacherCompactCost(String tid) {
        if (tid.isEmpty) return 0;
        final byDaySes = <String, List<int>>{};
        final days = <int>{};
        int bghEdgePen = 0;
        final isBgh = constraints.avoidFirstLastForManagers &&
            constraints.managerTeacherIds.contains(tid);
        for (final e in entries) {
          if (e.isFixed || e.teacherId != tid) continue;
          days.add(e.day);
          byDaySes.putIfAbsent('${e.day}|${e.session}', () => <int>[]).add(e.period);
          if (isBgh) {
            final maxP = slotLookupByClass[e.classId]?[e.timeKey]?.maxPeriodInSession ?? 5;
            if (e.period == 1 || e.period == maxP) {
              bghEdgePen += 22;
            }
          }
        }
        int gaps = 0;
        for (final pl in byDaySes.values) {
          if (pl.length < 2) continue;
          pl.sort();
          for (int k = 1; k < pl.length; k++) {
            final d = pl[k] - pl[k - 1] - 1;
            if (d > 0) gaps += d;
          }
        }
        int cost = bghEdgePen;
        if (constraints.minimizeTeacherGaps) cost += gaps * 28;
        if (constraints.preferTeacherDayOff) {
          final dayWeight =
              constraints.priorityDayOffTeacherIds.contains(tid) ? 26 : 14;
          cost += days.length * dayWeight;
        }
        return cost;
      }

      for (int pass = 0; pass < 5; pass++) {
        if (optSw.elapsedMilliseconds > 260) break;
        bool improvedPass = false;

        // Xếp thứ tự GV theo chi phí cao nhất (nhiều tiết trống nhất) để ưu tiên gỡ trước
        final teacherIds = entries
            .where((e) => !e.isFixed && !e.isLocked && e.teacherId.isNotEmpty)
            .map((e) => e.teacherId)
            .toSet()
            .toList();
        final costCache = <String, int>{
          for (final tid in teacherIds) tid: evalTeacherCompactCost(tid),
        };
        teacherIds.sort((a, b) => (costCache[b] ?? 0).compareTo(costCache[a] ?? 0));

        for (final tid in teacherIds) {
          if (optSw.elapsedMilliseconds > 260) break;
          if ((costCache[tid] ?? 0) <= 0) continue;

          final tEntries = entries
              .where((e) =>
                  !e.isFixed &&
                  !e.isLocked &&
                  !e.isDoublePart &&
                  e.teacherId == tid)
              .toList();

          for (final eA in tEntries) {
            if (optSw.elapsedMilliseconds > 260) break;
            if (!entries.contains(eA)) continue;
            final clsMap = slotLookupByClass[eA.classId];
            if (clsMap == null) continue;
            final slotA = clsMap[eA.timeKey];
            if (slotA == null) continue;
            final clsGrade = gradeByClass[eA.classId] ?? '';

            // Thử hoán đổi eA với 1 tiết eB khác trong CÙNG LỚP
            final peers = entries
                .where((e) =>
                    e != eA &&
                    e.classId == eA.classId &&
                    !e.isFixed &&
                    !e.isLocked &&
                    !e.isDoublePart &&
                    e.teacherId != eA.teacherId)
                .toList();

            TkbSlotEntry? bestB;
            _TimeSlot? bestSlotB;
            int bestDelta = 0;

            for (final eB in peers) {
              final slotB = clsMap[eB.timeKey];
              if (slotB == null) continue;
              // Lọc nhanh xung đột GV trước khi thử tháo/lắp
              if (eA.teacherId.isNotEmpty &&
                  teacherOccupied.containsKey('${eA.teacherId}|${slotB.key}')) {
                continue;
              }
              if (eB.teacherId.isNotEmpty &&
                  teacherOccupied.containsKey('${eB.teacherId}|${slotA.key}')) {
                continue;
              }

              final beforeCost = (costCache[eA.teacherId] ?? evalTeacherCompactCost(eA.teacherId)) +
                  (costCache[eB.teacherId] ?? evalTeacherCompactCost(eB.teacherId));

              removeEntry(eA);
              removeEntry(eB);
              final uA = unitFromEntry(eA, clsGrade);
              final uB = unitFromEntry(eB, clsGrade);
              bool okSwap = false;
              if (canPlaceAt(uA, [slotB], relaxLevel: 0)) {
                final newA = eA.copyWith(
                  day: slotB.day,
                  session: slotB.session,
                  period: slotB.period,
                );
                addEntry(newA);
                if (canPlaceAt(uB, [slotA], relaxLevel: 0)) {
                  final newB = eB.copyWith(
                    day: slotA.day,
                    session: slotA.session,
                    period: slotA.period,
                  );
                  addEntry(newB);
                  okSwap = true;
                  final afterCost = evalTeacherCompactCost(eA.teacherId) +
                      evalTeacherCompactCost(eB.teacherId);
                  final delta = beforeCost - afterCost;
                  if (delta > bestDelta) {
                    bestDelta = delta;
                    bestB = eB;
                    bestSlotB = slotB;
                  }
                  removeEntry(newB);
                }
                removeEntry(newA);
              }
              addEntry(eA);
              addEntry(eB);
              if (okSwap && bestDelta >= 28) break;
            }

            if (bestB != null && bestSlotB != null && bestDelta > 0) {
              removeEntry(eA);
              removeEntry(bestB);
              addEntry(eA.copyWith(
                day: bestSlotB.day,
                session: bestSlotB.session,
                period: bestSlotB.period,
              ));
              addEntry(bestB.copyWith(
                day: slotA.day,
                session: slotA.session,
                period: slotA.period,
              ));
              costCache[eA.teacherId] = evalTeacherCompactCost(eA.teacherId);
              if (bestB.teacherId.isNotEmpty) {
                costCache[bestB.teacherId] = evalTeacherCompactCost(bestB.teacherId);
              }
              improvedPass = true;
            }
          }
        }
        if (!improvedPass) break;
      }

      // Vòng 4B (Simulated Annealing Polish): Thoát kẹt cục bộ bằng chấp nhận bước lùi có xác suất
      // exp(delta / T), luôn lưu lại bản ghi tốt nhất toàn cục để đảm bảo không bao giờ tụt chất lượng!
      final saSw = Stopwatch()..start();
      int totalCompactCost() {
        final tids = <String>{};
        for (final e in entries) {
          if (!e.isFixed && e.teacherId.isNotEmpty) tids.add(e.teacherId);
        }
        int sum = 0;
        for (final tid in tids) {
          sum += evalTeacherCompactCost(tid);
        }
        return sum;
      }

      int currentTotalCost = totalCompactCost();
      if (currentTotalCost > 0) {
        int bestSaCost = currentTotalCost;
        List<TkbSlotEntry>? bestSaSnapshot;
        double temp = 16.0;
        final movableClasses = classes
            .where((c) => entries.any((e) =>
                e.classId == c.id && !e.isFixed && !e.isLocked && !e.isDoublePart))
            .toList();

        if (movableClasses.isNotEmpty) {
          for (int step = 0; step < 160; step++) {
            if (saSw.elapsedMilliseconds > 180 || temp < 0.45) break;
            final cls = movableClasses[rng.nextInt(movableClasses.length)];
            final clsMap = slotLookupByClass[cls.id];
            if (clsMap == null) continue;
            final clsItems = entries
                .where((e) =>
                    e.classId == cls.id &&
                    !e.isFixed &&
                    !e.isLocked &&
                    !e.isDoublePart)
                .toList();
            if (clsItems.length < 2) continue;

            final eA = clsItems[rng.nextInt(clsItems.length)];
            final eB = clsItems[rng.nextInt(clsItems.length)];
            if (identical(eA, eB) || eA.teacherId == eB.teacherId) continue;

            final slotA = clsMap[eA.timeKey];
            final slotB = clsMap[eB.timeKey];
            if (slotA == null || slotB == null) continue;
            if (eA.teacherId.isNotEmpty &&
                teacherOccupied.containsKey('${eA.teacherId}|${slotB.key}')) {
              continue;
            }
            if (eB.teacherId.isNotEmpty &&
                teacherOccupied.containsKey('${eB.teacherId}|${slotA.key}')) {
              continue;
            }

            final beforePair = evalTeacherCompactCost(eA.teacherId) +
                evalTeacherCompactCost(eB.teacherId);

            removeEntry(eA);
            removeEntry(eB);
            final uA = unitFromEntry(eA, cls.grade);
            final uB = unitFromEntry(eB, cls.grade);
            bool accepted = false;
            if (canPlaceAt(uA, [slotB], relaxLevel: 0)) {
              final newA = eA.copyWith(
                day: slotB.day,
                session: slotB.session,
                period: slotB.period,
              );
              addEntry(newA);
              if (canPlaceAt(uB, [slotA], relaxLevel: 0)) {
                final newB = eB.copyWith(
                  day: slotA.day,
                  session: slotA.session,
                  period: slotA.period,
                );
                addEntry(newB);
                final afterPair = evalTeacherCompactCost(eA.teacherId) +
                    evalTeacherCompactCost(eB.teacherId);
                final delta = beforePair - afterPair; // dương = tốt hơn
                if (delta >= 0 || rng.nextDouble() < exp(delta / temp)) {
                  accepted = true;
                  currentTotalCost -= delta;
                  if (currentTotalCost < bestSaCost) {
                    bestSaCost = currentTotalCost;
                    bestSaSnapshot = List<TkbSlotEntry>.from(entries);
                  }
                } else {
                  removeEntry(newB);
                  removeEntry(newA);
                }
              } else {
                removeEntry(newA);
              }
            }
            if (!accepted) {
              addEntry(eA);
              addEntry(eB);
            }
            temp *= 0.96;
          }
          // Khôi phục đúng nghiệm tốt nhất toàn cục từ SA nếu có
          if (bestSaSnapshot != null && currentTotalCost > bestSaCost) {
            entries
              ..clear()
              ..addAll(bestSaSnapshot);
            classOccupied.clear();
            teacherOccupied.clear();
            slotEntries.clear();
            for (final e in entries) {
              classOccupied['${e.classId}|${e.timeKey}'] = e;
              if (e.teacherId.isNotEmpty) {
                teacherOccupied['${e.teacherId}|${e.timeKey}'] = e;
              }
              slotEntries.putIfAbsent(e.timeKey, () => []).add(e);
            }
          }
        }
      }
    }

        final warnings = List<String>.from(preWarnings);
    if (splitDoubleCount > 0) {
      warnings.add(
        'Có $splitDoubleCount cặp tiết đôi (KT >45p / thực hành) chưa ghép liền được do kẹt khung giờ, đã tách thành tiết đơn.',
      );
    }
    if (relaxedPedagogicalCount > 0) {
      warnings.add(
        'Đã nới ràng buộc Mức 3 (sư phạm phụ: ra chơi/tách tiết/lặp buổi) cho $relaxedPedagogicalCount tiết để xếp đủ 100% tiết cho lớp.',
      );
    }
    if (relaxedHealthLimitCount > 0) {
      warnings.add(
        'Đã nới ràng buộc Mức 2 (GDTC giờ nóng / giới hạn tiết ngày GV) cho $relaxedHealthLimitCount tiết để không bị thiếu tiết của lớp.',
      );
    }
    if (relaxedScheduleRuleCount > 0) {
      warnings.add(
        'Đã nới ràng buộc Mức 1 (phòng dùng chung / 2 điểm trường / SHCM / lịch bận GV) cho $relaxedScheduleRuleCount tiết để giữ đủ 100% tiết (vẫn tuyệt đối không trùng lớp/GV).',
      );
    }
    if (unplaced.isNotEmpty) {
      final byKey = <String, int>{};
      for (final u in unplaced) {
        final subDisp = tkbFormatSubjectDisplay(u.subject, u.subSubject);
        final k = '${u.className} - $subDisp (${u.teacherName})';
        byKey[k] = (byKey[k] ?? 0) + u.length;
      }
      for (final e in byKey.entries.take(8)) {
        warnings.add(
            'Chưa xếp được ${e.value} tiết: ${e.key} (kiểm tra ràng buộc/khung tiết).');
      }
      if (byKey.length > 8) {
        warnings.add(
            '... và ${byKey.length - 8} mục khác chưa đủ khung tiết phù hợp.');
      }
    }

    final placedCount = entries.length;
    final ratio = totalRequested > 0 ? (placedCount / totalRequested) : 1.0;
    int score;
    if (placedCount < totalRequested) {
      score = (ratio * 95).round().clamp(0, 95).toInt();
    } else {
      final placedUnits = max(1, placedCount - fixedEntries.length);
      final avgPen = totalPenalty / placedUnits;
      final qualityDeduct = (avgPen * 0.45).round().clamp(0, 15).toInt() +
          (relaxedCount * 2).clamp(0, 10).toInt();
      score = (100 - qualityDeduct).clamp(75, 100).toInt();
    }

    return TimetableSolveResult(
      entries: entries,
      placedPeriods: placedCount,
      totalRequestedPeriods: totalRequested,
      score: score,
      totalPenalty: totalPenalty,
      relaxedCount: relaxedCount + splitDoubleCount,
      warnings: warnings,
    );
  }

  /// Kiểm tra xung đột trực tiếp khi người dùng chạm đổi 2 tiết thủ công.
  static List<String> checkManualSwapConflicts({
    required List<TkbSlotEntry> entries,
    required TkbSlotEntry a,
    required TkbSlotEntry b,
    required List<TkbTeacherRule> teacherRules,
    required List<TkbSharedResourceRule> resourceRules,
    required TkbConstraintConfig constraints,
  }) {
    final issues = <String>[];
    if (a.isFixed || b.isFixed) {
      issues.add('Tiết cố định (Chào cờ / Sinh hoạt lớp) không nên hoán đổi.');
    }
    if (a.isLocked || b.isLocked) {
      issues.add('Có ô đang được Ghim khóa (🔒). Hãy mở khóa trước nếu muốn đổi.');
    }

    // 1. Kiểm tra trùng GV tại thời điểm mới
    for (final e in entries) {
      if (identical(e, a) || identical(e, b)) continue;
      if (a.teacherId.isNotEmpty &&
          e.teacherId == a.teacherId &&
          e.timeKey == b.timeKey) {
        issues.add(
            'Trùng lịch GV ${a.teacherName} ở ${tkbDayShort(b.day)} ${tkbSessionLabel(b.session)} T${b.period} (đang dạy ${e.className}).');
      }
      if (b.teacherId.isNotEmpty &&
          e.teacherId == b.teacherId &&
          e.timeKey == a.timeKey) {
        issues.add(
            'Trùng lịch GV ${b.teacherName} ở ${tkbDayShort(a.day)} ${tkbSessionLabel(a.session)} T${a.period} (đang dạy ${e.className}).');
      }
    }

    // 2. Kiểm tra ràng buộc cá nhân GV (cả avoid và only)
    void checkTeacherRules(TkbSlotEntry moved, TkbSlotEntry targetSlot) {
      if (moved.teacherId.isEmpty) return;
      final tRules = teacherRules
          .where((r) => r.teacherId == moved.teacherId)
          .toList();
      if (tRules.isEmpty) return;
      for (final r in tRules) {
        if (r.mode == 'avoid' &&
            r.matchesSlot(targetSlot.day, targetSlot.session, targetSlot.period)) {
          issues.add('Vi phạm ràng buộc GV ${moved.teacherName}: ${r.describe()}');
        }
      }
      final onlyRules = tRules.where((r) => r.mode == 'only').toList();
      if (onlyRules.isNotEmpty) {
        final matched = onlyRules.any((r) =>
            r.matchesSlot(targetSlot.day, targetSlot.session, targetSlot.period));
        if (!matched) {
          issues.add(
              'GV ${moved.teacherName} có ràng buộc "Chỉ dạy" không khớp ${tkbDayShort(targetSlot.day)} ${tkbSessionLabel(targetSlot.session)} T${targetSlot.period}.');
        }
      }
    }

    checkTeacherRules(a, b);
    checkTeacherRules(b, a);

    // 3. Kiểm tra 2 điểm trường (cách tiết chuyển điểm)
    if (constraints.twoCampusTravelGap) {
      void checkCampusGap(TkbSlotEntry moved, TkbSlotEntry targetSlot) {
        if (moved.teacherId.isEmpty || moved.campus.isEmpty) return;
        for (final e in entries) {
          if (identical(e, a) || identical(e, b)) continue;
          if (e.teacherId == moved.teacherId &&
              e.day == targetSlot.day &&
              e.session == targetSlot.session &&
              (e.period - targetSlot.period).abs() == 1 &&
              e.campus.isNotEmpty &&
              e.campus != moved.campus) {
            issues.add(
                'GV ${moved.teacherName} phải chuyển điểm trường liền tiết (${moved.campus} ↔ ${e.campus}) ở ${tkbDayShort(targetSlot.day)} ${tkbSessionLabel(targetSlot.session)} T${targetSlot.period}.');
          }
        }
      }

      checkCampusGap(a, b);
      checkCampusGap(b, a);
    }

    // 4. Kiểm tra phòng bộ môn / sân tập / nhóm GV
    void checkResources(TkbSlotEntry moved, TkbSlotEntry targetSlot) {
      final atTarget = entries.where((e) =>
          !identical(e, a) &&
          !identical(e, b) &&
          e.timeKey == targetSlot.timeKey);
      for (final rr in resourceRules) {
        if (rr.type == 'subject' &&
            rr.subjects.any((sub) =>
                tkbCanonicalSubjectKey(sub) ==
                tkbCanonicalSubjectKey(moved.subject))) {
          final used = atTarget
              .where((e) => rr.subjects.any((sub) =>
                  tkbCanonicalSubjectKey(sub) ==
                  tkbCanonicalSubjectKey(e.subject)))
              .length;
          if (used >= rr.maxConcurrent) {
            issues.add(
                'Vượt giới hạn ${rr.name} (${used + 1}/${rr.maxConcurrent}) ở ${tkbDayShort(targetSlot.day)} ${tkbSessionLabel(targetSlot.session)} T${targetSlot.period}.');
          }
        } else if (rr.type == 'teacher_group' &&
            moved.teacherId.isNotEmpty &&
            rr.teacherIds.contains(moved.teacherId)) {
          final used = atTarget
              .where((e) => rr.teacherIds.contains(e.teacherId))
              .length;
          if (used >= rr.maxConcurrent) {
            issues.add(
                'Vượt giới hạn nhóm GV ${rr.name} ở ${tkbDayShort(targetSlot.day)} ${tkbSessionLabel(targetSlot.session)} T${targetSlot.period}.');
          }
        }
      }
    }

    checkResources(a, b);
    checkResources(b, a);

    // 5. Kiểm tra y tế học đường GDTC / GDQP&AN
    void checkPhysical(TkbSlotEntry moved, TkbSlotEntry targetSlot) {
      if (!tkbIsPhysicalSubject(moved.subject)) return;
      if (constraints.peAvoidHotPeriods) {
        if (targetSlot.session == 'morning' && targetSlot.period >= 5) {
          issues.add(
              'Vi phạm y tế học đường: ${moved.subject} không nên xếp Tiết 5 Sáng (${tkbDayShort(targetSlot.day)}).');
        }
        if (targetSlot.session == 'afternoon' && targetSlot.period == 1) {
          issues.add(
              'Vi phạm y tế học đường: ${moved.subject} không nên xếp Tiết 1 Chiều (${tkbDayShort(targetSlot.day)}).');
        }
      }
      if (constraints.peNoSameDay) {
        final hasOtherPeSameDay = entries.any((e) =>
            !identical(e, a) &&
            !identical(e, b) &&
            e.classId == moved.classId &&
            e.day == targetSlot.day &&
            tkbIsPhysicalSubject(e.subject));
        if (hasOtherPeSameDay) {
          issues.add(
              'Lớp ${moved.className} đã có tiết ${moved.subject} khác trong ${tkbDayShort(targetSlot.day)}.');
        }
      }
    }

    checkPhysical(a, b);
    checkPhysical(b, a);

    // 6. Kiểm tra SHCM theo Tổ chuyên môn & 1 buổi 1 điểm trường
    void checkDeptAndCampus(TkbSlotEntry moved, TkbSlotEntry targetSlot) {
      if (moved.teacherId.isEmpty) return;
      for (final dm in constraints.deptMeetingRules) {
        if (dm.teacherIds.contains(moved.teacherId) &&
            dm.matchesSlot(targetSlot.day, targetSlot.session, targetSlot.period)) {
          issues.add(
              'Trùng lịch SHCM ${dm.name} của GV ${moved.teacherName} (${dm.describe()}).');
        }
      }
      if (constraints.singleCampusPerTeacherSession && moved.campus.isNotEmpty) {
        for (final e in entries) {
          if (identical(e, a) || identical(e, b)) continue;
          if (e.teacherId == moved.teacherId &&
              e.day == targetSlot.day &&
              e.session == targetSlot.session &&
              e.campus.isNotEmpty &&
              e.campus != moved.campus) {
            issues.add(
                'Vi phạm 1 buổi 1 điểm trường: GV ${moved.teacherName} đang dạy ở ${e.campus} trong ${tkbDayShort(targetSlot.day)} ${tkbSessionLabel(targetSlot.session)}.');
            break;
          }
        }
      }
    }

    checkDeptAndCampus(a, b);
    checkDeptAndCampus(b, a);

    return issues;
  }

  /// Tạo bảng Thẩm định nhanh chất lượng TKB cho Ban Giám hiệu (BGH) trước khi ký duyệt.
  static TkbBghAuditReport generateBghAuditReport({
    required List<TkbClassItem> classes,
    required List<TkbTeacherItem> teachers,
    required List<TkbSlotEntry> entries,
    required TkbSlotConfig slotConfig,
  }) {
    final teacherById = {for (final t in teachers) t.id: t};
    final classSessionGapIssues = <String>[];
    final peHealthViolations = <String>[];
    int heavyPeriod5Count = 0;
    int lockedCount = 0;
    int placeholderPeriods = 0;

    final classDaySesPeriods = <String, Set<int>>{};
    final teacherDaySesPeriods = <String, Set<int>>{};
    final teacherDays = <String, Set<int>>{};
    final teacherWeeklyCount = <String, int>{};
    final classPeByDay = <String, int>{};
    final allSchoolDays = <int>{};

    for (final cls in classes) {
      for (final s in _slotsForClass(cls, slotConfig)) {
        allSchoolDays.add(s.day);
      }
    }
    final schoolDaysCount = allSchoolDays.isEmpty ? 6 : allSchoolDays.length;

    for (final e in entries) {
      if (e.isLocked) lockedCount++;
      final tMeta = teacherById[e.teacherId];
      if (tMeta != null && tMeta.isPlaceholder) {
        placeholderPeriods++;
      }
      classDaySesPeriods
          .putIfAbsent('${e.className}|${e.day}|${e.session}', () => <int>{})
          .add(e.period);

      if (e.teacherId.isNotEmpty) {
        teacherDaySesPeriods
            .putIfAbsent('${e.teacherId}|${e.day}|${e.session}', () => <int>{})
            .add(e.period);
        teacherDays.putIfAbsent(e.teacherId, () => <int>{}).add(e.day);
        if (!e.isFixed) {
          teacherWeeklyCount[e.teacherId] =
              (teacherWeeklyCount[e.teacherId] ?? 0) + 1;
        }
      }

      if (!e.isFixed && tkbIsPhysicalSubject(e.subject)) {
        if (e.session == 'morning' && e.period >= 5) {
          peHealthViolations.add(
              '${e.className} • ${tkbDayShort(e.day)} Sáng T${e.period}: ${e.subject} xếp Tiết 5 Sáng');
        }
        if (e.session == 'afternoon' && e.period == 1) {
          peHealthViolations.add(
              '${e.className} • ${tkbDayShort(e.day)} Chiều T1: ${e.subject} xếp Tiết 1 Chiều');
        }
        final pk = '${e.className}|${e.day}';
        classPeByDay[pk] = (classPeByDay[pk] ?? 0) + 1;
      }

      if (!e.isFixed &&
          e.session == 'morning' &&
          e.period >= 5 &&
          tkbIsHeavySubject(e.subject, e.subSubject)) {
        heavyPeriod5Count++;
      }
    }

    for (final pe in classPeByDay.entries) {
      if (pe.value > 1) {
        final parts = pe.key.split('|');
        peHealthViolations.add(
            '${parts[0]} • ${tkbDayShort(int.tryParse(parts[1]) ?? 2)}: có ${pe.value} tiết GDTC/GDQP&AN trong cùng 1 ngày');
      }
    }

    // 1. Kiểm tra lớp bị trống tiết giữa buổi
    for (final kv in classDaySesPeriods.entries) {
      final periods = kv.value.toList()..sort();
      if (periods.isEmpty) continue;
      final maxP = periods.last;
      final missing = <int>[];
      for (int p = 1; p < maxP; p++) {
        if (!kv.value.contains(p)) missing.add(p);
      }
      if (missing.isNotEmpty) {
        final parts = kv.key.split('|');
        final d = int.tryParse(parts[1]) ?? 2;
        classSessionGapIssues.add(
            '${parts[0]} • ${tkbDayShort(d)} ${tkbSessionLabel(parts[2])}: trống tiết ${missing.join(', ')} giữa buổi');
      }
    }

    // 2. Kiểm tra tiết trống giữa buổi của GV
    final gapsByTeacher = <String, int>{};
    int totalTeacherGaps = 0;
    for (final kv in teacherDaySesPeriods.entries) {
      final periods = kv.value;
      if (periods.length < 2) continue;
      final minP = periods.reduce(min);
      final maxP = periods.reduce(max);
      final g = (maxP - minP + 1) - periods.length;
      if (g > 0) {
        final tid = kv.key.split('|').first;
        gapsByTeacher[tid] = (gapsByTeacher[tid] ?? 0) + g;
        totalTeacherGaps += g;
      }
    }
    final sortedGapTeachers = gapsByTeacher.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topTeacherGapDetails = sortedGapTeachers.take(6).map((e) {
      final name = tkbCleanTeacherName(teacherById[e.key]?.name ?? e.key);
      return '$name: ${e.value} tiết trống/tuần';
    }).toList();

    // 3. Số ngày đi dạy của GV
    int teachersWithDayOff = 0;
    final teachersFullWeekNames = <String>[];
    for (final kv in teacherDays.entries) {
      final t = teacherById[kv.key];
      if (t != null && t.isPlaceholder) continue;
      if (kv.value.length < schoolDaysCount) {
        teachersWithDayOff++;
      } else {
        teachersFullWeekNames.add(tkbCleanTeacherName(t?.name ?? kv.key));
      }
    }

    // 4. Định mức tiết GV theo cấp học & liên cấp (Thông tư 99/2026/TT-BGDĐT)
    final classByIdAudit = {for (final c in classes) c.id: c};
    final teacherLevelLoads = <String, Map<String, int>>{};
    for (final e in entries) {
      if (e.isFixed || e.teacherId.isEmpty) continue;
      final cObj = classByIdAudit[e.classId];
      final lv = tkbSchoolLevelFromGrade(cObj?.grade ?? '');
      final lm = teacherLevelLoads.putIfAbsent(e.teacherId, () => <String, int>{});
      lm[lv] = (lm[lv] ?? 0) + 1;
    }
    final teacherOverloadWarnings = <String>[];
    for (final kv in teacherWeeklyCount.entries) {
      final t = teacherById[kv.key];
      if (t == null || t.isPlaceholder) continue;
      final norm = tkbComputeTeacherNorm(
        teacher: t,
        classes: classes,
        assignments: const [],
        overridePeriodsByLevel: teacherLevelLoads[t.id] ?? const {},
      );
      final std = norm.standardPeriods;
      final cap = norm.softOvertimeCap;
      final legalMax = norm.legalMaxPeriods;
      final lvNote = norm.isMultiLevel
          ? ' • Liên cấp (${norm.multiLevelDetail}), chuẩn ${tkbSchoolLevelShort(norm.effectiveLevel)} ${std}t'
          : ' • ${tkbSchoolLevelShort(norm.effectiveLevel)} chuẩn ${std}t';
      if (kv.value > legalMax) {
        teacherOverloadWarnings.add(
            '⛔ ${tkbCleanTeacherName(t.name)}: ${kv.value}t — VƯỢT TRẦN +50% TT 99/2026 (tối đa ${legalMax}t)$lvNote');
      } else if (kv.value > cap) {
        teacherOverloadWarnings.add(
            '${tkbCleanTeacherName(t.name)}: ${kv.value}t (vượt trần ${cap}t$lvNote)');
      } else if (kv.value > std) {
        teacherOverloadWarnings.add(
            '${tkbCleanTeacherName(t.name)}: ${kv.value}t (tăng giờ +${kv.value - std}t$lvNote)');
      }
    }

    return TkbBghAuditReport(
      totalEntries: entries.length,
      lockedCount: lockedCount,
      classSessionGapIssues: classSessionGapIssues,
      totalTeacherGaps: totalTeacherGaps,
      topTeacherGapDetails: topTeacherGapDetails,
      teachersWithDayOff: teachersWithDayOff,
      totalActiveTeachers: teachersWithDayOff + teachersFullWeekNames.length,
      teachersFullWeekNames: teachersFullWeekNames,
      peHealthViolations: peHealthViolations,
      heavyPeriod5Count: heavyPeriod5Count,
      teacherOverloadWarnings: teacherOverloadWarnings,
      placeholderPeriods: placeholderPeriods,
    );
  }

  /// Đánh giá toàn diện kế hoạch chuyển / hoán đổi / đổi dây chuyền (cho cả TKB Lớp và TKB Giáo viên),
  /// trả về màu trạng thái (clean / caution / blocked), danh sách các bước dịch chuyển và ảnh hưởng ràng buộc.
  static TkbMovePlan evaluateMoveOrSwapPlan({
    required List<TkbSlotEntry> entries,
    required List<TkbClassItem> classes,
    required List<TkbTeacherItem> teachers,
    required TkbSlotConfig slotConfig,
    required TkbConstraintConfig constraints,
    required List<TkbTeacherRule> teacherRules,
    required List<TkbSharedResourceRule> resourceRules,
    required TkbSlotEntry source,
    required int targetDay,
    required String targetSession,
    required int targetPeriod,
    required bool isClassView,
  }) {
    if (source.isFixed) {
      return const TkbMovePlan(
        status: TkbMoveStatus.blocked,
        steps: [],
        hardIssues: ['Tiết cố định (Chào cờ / Sinh hoạt lớp) không thể di chuyển.'],
        softImpacts: [],
      );
    }
    if (source.isLocked) {
      return const TkbMovePlan(
        status: TkbMoveStatus.blocked,
        steps: [],
        hardIssues: ['Ô đang được Ghim khóa (🔒). Hãy nhấn giữ để mở khóa trước.'],
        softImpacts: [],
      );
    }

    final classById = {for (final c in classes) c.id: c};
    final teacherById = {for (final t in teachers) t.id: t};
    final targetKey = '$targetDay|$targetSession|$targetPeriod';
    if (source.timeKey == targetKey) {
      return const TkbMovePlan(
        status: TkbMoveStatus.clean,
        steps: [],
        hardIssues: [],
        softImpacts: [],
      );
    }

    bool slotValidForClass(String classId, int d, String ses, int p) {
      final cls = classById[classId];
      if (cls == null) return true;
      final spec = slotConfig.daySpec(d);
      final maxP = ses == 'morning'
          ? spec.morningForGrade(cls.grade)
          : spec.afternoonForGrade(cls.grade);
      return p >= 1 && p <= maxP;
    }

    if (!slotValidForClass(source.classId, targetDay, targetSession, targetPeriod)) {
      return TkbMovePlan(
        status: TkbMoveStatus.blocked,
        steps: const [],
        hardIssues: [
          'Ô ${tkbDayShort(targetDay)} ${tkbSessionLabel(targetSession)} T$targetPeriod nằm ngoài khung tiết học của lớp ${source.className}.'
        ],
        softImpacts: const [],
        outOfFrame: true,
      );
    }

    TkbSlotEntry? findClassEntry(String classId, String tKey) {
      for (final e in entries) {
        if (e.classId == classId && e.timeKey == tKey) return e;
      }
      return null;
    }

    TkbSlotEntry? findTeacherEntry(String teacherId, String tKey) {
      if (teacherId.isEmpty) return null;
      for (final e in entries) {
        if (e.teacherId == teacherId && e.timeKey == tKey) return e;
      }
      return null;
    }

    // Hàm kiểm tra tập các bước di chuyển đồng thời
    TkbMovePlan evaluateSteps(List<TkbMoveStep> steps, {required bool isChain}) {
      final hardIssues = <String>[];
      final softImpacts = <String>[];

      // 1. Tạo bảng TKB giả lập sau khi áp dụng tất cả các bước
      final movedSet = <TkbSlotEntry>{for (final st in steps) st.original};
      final nextEntries = <TkbSlotEntry>[
        for (final e in entries)
          if (!movedSet.contains(e)) e,
      ];
      final movedNewEntries = <TkbSlotEntry>[];
      for (final st in steps) {
        if (!slotValidForClass(
            st.original.classId, st.toDay, st.toSession, st.toPeriod)) {
          hardIssues.add(
              'Lớp ${st.original.className} không có tiết học ở ${tkbDayShort(st.toDay)} ${tkbSessionLabel(st.toSession)} T${st.toPeriod}.');
        }
        final ne = st.original.copyWith(
          day: st.toDay,
          session: st.toSession,
          period: st.toPeriod,
        );
        movedNewEntries.add(ne);
        nextEntries.add(ne);
      }

      // 2. Kiểm tra tất cả ràng buộc CỨNG trên các tiết vừa dịch chuyển
      for (final ne in movedNewEntries) {
        final tName = tkbCleanTeacherName(ne.teacherName);
        final slotLbl =
            '${tkbDayShort(ne.day)} ${tkbSessionLabel(ne.session)} T${ne.period}';

        // 2a. Trùng lớp
        final dupClass = nextEntries
            .where((e) =>
                !identical(e, ne) &&
                e.classId == ne.classId &&
                e.timeKey == ne.timeKey)
            .toList();
        if (dupClass.isNotEmpty) {
          hardIssues.add(
              'Trùng lịch lớp ${ne.className} ở $slotLbl (đang có ${dupClass.first.gridSubjectLabel}).');
        }

        // 2b. Trùng GV
        if (ne.teacherId.isNotEmpty) {
          final dupTeacher = nextEntries
              .where((e) =>
                  !identical(e, ne) &&
                  e.teacherId == ne.teacherId &&
                  e.timeKey == ne.timeKey)
              .toList();
          if (dupTeacher.isNotEmpty) {
            hardIssues.add(
                'Trùng lịch GV $tName ở $slotLbl (đang dạy ${dupTeacher.first.className}).');
          }

          // 2c. Ràng buộc cá nhân GV (avoid / only)
          final tRules =
              teacherRules.where((r) => r.teacherId == ne.teacherId).toList();
          for (final r in tRules) {
            if (r.mode == 'avoid' && r.matchesSlot(ne.day, ne.session, ne.period)) {
              hardIssues.add('Vi phạm lịch tránh của GV $tName: ${r.describe()}.');
            }
          }
          final onlyRules = tRules.where((r) => r.mode == 'only').toList();
          if (onlyRules.isNotEmpty &&
              !onlyRules
                  .any((r) => r.matchesSlot(ne.day, ne.session, ne.period))) {
            hardIssues.add('GV $tName có ràng buộc "Chỉ dạy" không khớp $slotLbl.');
          }

          // 2d. SHCM theo Tổ chuyên môn
          for (final dm in constraints.deptMeetingRules) {
            if (dm.teacherIds.contains(ne.teacherId) &&
                dm.matchesSlot(ne.day, ne.session, ne.period)) {
              hardIssues.add('Trùng lịch SHCM ${dm.name} của GV $tName ($slotLbl).');
            }
          }

          // 2e. 2 điểm trường (cách tiết & 1 buổi 1 điểm trường)
          if (ne.campus.isNotEmpty) {
            if (constraints.singleCampusPerTeacherSession) {
              final otherCampus = nextEntries.where((e) =>
                  !identical(e, ne) &&
                  e.teacherId == ne.teacherId &&
                  e.day == ne.day &&
                  e.session == ne.session &&
                  e.campus.isNotEmpty &&
                  e.campus != ne.campus);
              if (otherCampus.isNotEmpty) {
                hardIssues.add(
                    'Vi phạm 1 buổi 1 điểm trường: GV $tName có tiết ở ${otherCampus.first.campus} cùng buổi.');
              }
            } else if (constraints.twoCampusTravelGap) {
              final adjOther = nextEntries.where((e) =>
                  !identical(e, ne) &&
                  e.teacherId == ne.teacherId &&
                  e.day == ne.day &&
                  e.session == ne.session &&
                  (e.period - ne.period).abs() == 1 &&
                  e.campus.isNotEmpty &&
                  e.campus != ne.campus);
              if (adjOther.isNotEmpty) {
                hardIssues.add(
                    'GV $tName phải chuyển điểm trường liền tiết (${ne.campus} ↔ ${adjOther.first.campus}) ở $slotLbl.');
              }
            }
          }

          // 2f. Số tiết/ngày & liên tiếp của GV
          final tMeta = teacherById[ne.teacherId];
          final maxPerDay = (tMeta != null && tMeta.maxPeriodsPerDay > 0)
              ? tMeta.maxPeriodsPerDay
              : constraints.defaultMaxPeriodsPerDay;
          final maxConsec = (tMeta != null && tMeta.maxConsecutivePeriods > 0)
              ? tMeta.maxConsecutivePeriods
              : constraints.defaultMaxConsecutive;
          final dayEntries = nextEntries
              .where((e) => e.teacherId == ne.teacherId && e.day == ne.day)
              .toList();
          if (maxPerDay > 0 && dayEntries.length > maxPerDay) {
            hardIssues.add(
                'GV $tName dạy ${dayEntries.length} tiết vào ${tkbDayShort(ne.day)} (vượt tối đa $maxPerDay tiết/ngày).');
          }
          if (maxConsec > 0) {
            final sesP = dayEntries
                .where((e) => e.session == ne.session)
                .map((e) => e.period)
                .toSet()
                .toList()
              ..sort();
            int run = 1;
            int maxRun = sesP.isEmpty ? 0 : 1;
            for (int i = 1; i < sesP.length; i++) {
              if (sesP[i] == sesP[i - 1] + 1) {
                run++;
                if (run > maxRun) maxRun = run;
              } else {
                run = 1;
              }
            }
            if (maxRun > maxConsec) {
              hardIssues.add(
                  'GV $tName dạy $maxRun tiết liên tiếp ở ${tkbDayShort(ne.day)} ${tkbSessionLabel(ne.session)} (vượt tối đa $maxConsec).');
            }
          }
        }

        // 2g. Phòng bộ môn / sân tập / nhóm GV
        final atSlot = nextEntries
            .where((e) => !identical(e, ne) && e.timeKey == ne.timeKey)
            .toList();
        for (final rr in resourceRules) {
          if (rr.type == 'subject' &&
              rr.subjects.any((sub) =>
                  tkbCanonicalSubjectKey(sub) ==
                  tkbCanonicalSubjectKey(ne.subject))) {
            final used = atSlot
                .where((e) => rr.subjects.any((sub) =>
                    tkbCanonicalSubjectKey(sub) ==
                    tkbCanonicalSubjectKey(e.subject)))
                .length;
            if (used >= rr.maxConcurrent) {
              hardIssues.add(
                  'Vượt giới hạn ${rr.name} (${used + 1}/${rr.maxConcurrent}) tại $slotLbl.');
            }
          } else if (rr.type == 'teacher_group' &&
              ne.teacherId.isNotEmpty &&
              rr.teacherIds.contains(ne.teacherId)) {
            final used =
                atSlot.where((e) => rr.teacherIds.contains(e.teacherId)).length;
            if (used >= rr.maxConcurrent) {
              hardIssues.add('Vượt giới hạn nhóm GV ${rr.name} tại $slotLbl.');
            }
          }
        }

        // 2h. Y tế học đường GDTC / GDQP&AN
        if (tkbIsPhysicalSubject(ne.subject)) {
          if (constraints.peAvoidHotPeriods) {
            if (ne.session == 'morning' && ne.period >= 5) {
              hardIssues.add(
                  'Vi phạm y tế học đường: ${ne.gridSubjectLabel} không xếp Tiết 5 Sáng ($slotLbl).');
            }
            if (ne.session == 'afternoon' && ne.period == 1) {
              hardIssues.add(
                  'Vi phạm y tế học đường: ${ne.gridSubjectLabel} không xếp Tiết 1 Chiều ($slotLbl).');
            }
          }
          if (constraints.peNoSameDay) {
            final otherPe = nextEntries.where((e) =>
                !identical(e, ne) &&
                e.classId == ne.classId &&
                e.day == ne.day &&
                tkbIsPhysicalSubject(e.subject));
            if (otherPe.isNotEmpty) {
              hardIssues.add(
                  'Lớp ${ne.className} có >= 2 tiết GDTC/GDQP&AN vào ${tkbDayShort(ne.day)}.');
            }
          }
        }

        // 3. Kiểm tra ảnh hưởng RÀNG BUỘC ƯU TIÊN (MỀM) & Sư phạm
        final curKey = tkbCurriculumItemKey(ne.subject, ne.subSubject);
        final sameDaySameSub = nextEntries
            .where((e) =>
                e.classId == ne.classId &&
                e.day == ne.day &&
                tkbCurriculumItemKey(e.subject, e.subSubject) == curKey)
            .toList();
        if (sameDaySameSub.length > constraints.maxSameSubjectPerDay) {
          softImpacts.add(
              'Lớp ${ne.className} có ${sameDaySameSub.length} tiết ${ne.gridSubjectLabel} trong ${tkbDayShort(ne.day)} (vượt mức ${constraints.maxSameSubjectPerDay}t/ngày).');
        }
        if (constraints.noSplitSameSubjectInSession) {
          final sesSame = sameDaySameSub
              .where((e) => e.session == ne.session)
              .map((e) => e.period)
              .toSet()
              .toList()
            ..sort();
          if (sesSame.length >= 2) {
            for (int i = 1; i < sesSame.length; i++) {
              if (sesSame[i] != sesSame[i - 1] + 1) {
                softImpacts.add(
                    'Lớp ${ne.className} bị tách rời 2 tiết ${ne.gridSubjectLabel} ở ${tkbDayShort(ne.day)} ${tkbSessionLabel(ne.session)} (T${sesSame.join(', T')}).');
                break;
              }
            }
          }
        }
        if (constraints.noSameSubjectBothSessions) {
          final hasM = sameDaySameSub.any((e) => e.session == 'morning');
          final hasA = sameDaySameSub.any((e) => e.session == 'afternoon');
          if (hasM && hasA) {
            softImpacts.add(
                'Lớp ${ne.className} học lặp ${ne.gridSubjectLabel} cả Sáng & Chiều ${tkbDayShort(ne.day)}.');
          }
        }
        if (constraints.preferMorningForHeavySubjects &&
            tkbIsHeavySubject(ne.subject, ne.subSubject) &&
            ne.session == 'morning' &&
            ne.period >= 5) {
          softImpacts.add(
              'Môn tư duy nặng ${ne.gridSubjectLabel} (${ne.className}) rơi vào Tiết 5 Sáng ${tkbDayShort(ne.day)}.');
        }
        if (ne.isDoublePart) {
          final hasAdjSame = sameDaySameSub.any((e) =>
              !identical(e, ne) &&
              e.session == ne.session &&
              (e.period - ne.period).abs() == 1);
          if (!hasAdjSame) {
            softImpacts.add(
                'Tách rời cặp tiết đôi ${ne.gridSubjectLabel} của lớp ${ne.className}.');
          }
        }
        if (ne.teacherId.isNotEmpty) {
          if (constraints.avoidFirstLastForManagers &&
              constraints.managerTeacherIds.contains(ne.teacherId) &&
              (ne.period == 1 || ne.period >= 5)) {
            softImpacts.add(
                'BGH $tName rơi vào Tiết ${ne.period} (${tkbDayShort(ne.day)}).');
          }
          if (constraints.priorityCareTeacherIds.contains(ne.teacherId) &&
              ((ne.session == 'morning' && ne.period == 1) ||
                  (ne.session == 'afternoon' && ne.period >= 3))) {
            softImpacts.add(
                'GV ưu tiên (con nhỏ/thai sản) $tName rơi vào $slotLbl.');
          }
        }
      }

      // 3b. Kiểm tra lớp có bị phát sinh trống tiết giữa buổi mới không
      if (constraints.noClassSessionGaps) {
        final affectedClassDaySes = <String>{};
        for (final st in steps) {
          affectedClassDaySes.add(
              '${st.original.classId}|${st.original.day}|${st.original.session}');
          affectedClassDaySes
              .add('${st.original.classId}|${st.toDay}|${st.toSession}');
        }
        for (final key in affectedClassDaySes) {
          final parts = key.split('|');
          final cid = parts[0];
          final d = int.tryParse(parts[1]) ?? 2;
          final ses = parts[2];
          final ps = nextEntries
              .where((e) => e.classId == cid && e.day == d && e.session == ses)
              .map((e) => e.period)
              .toSet();
          if (ps.isNotEmpty) {
            final maxP = ps.reduce(max);
            final missing = [
              for (int p = 1; p < maxP; p++)
                if (!ps.contains(p)) p
            ];
            if (missing.isNotEmpty) {
              final cName = classById[cid]?.name ?? cid;
              softImpacts.add(
                  'Lớp $cName sẽ bị trống tiết ${missing.join(', ')} giữa buổi ${tkbDayShort(d)} ${tkbSessionLabel(ses)}.');
            }
          }
        }
      }

      final uniqHard = hardIssues.toSet().toList();
      final uniqSoft = softImpacts.toSet().toList();
      final status = uniqHard.isNotEmpty
          ? TkbMoveStatus.blocked
          : ((isChain || uniqSoft.isNotEmpty)
              ? TkbMoveStatus.caution
              : TkbMoveStatus.clean);
      return TkbMovePlan(
        status: status,
        steps: steps,
        hardIssues: uniqHard,
        softImpacts: uniqSoft,
        isChainSwap: isChain,
      );
    }

    // --- XÂY DỰNG KẾ HOẠCH DỊCH CHUYỂN ---
    if (isClassView) {
      final targetEntry = findClassEntry(source.classId, targetKey);
      if (targetEntry != null && (targetEntry.isFixed || targetEntry.isLocked)) {
        return TkbMovePlan(
          status: TkbMoveStatus.blocked,
          steps: const [],
          hardIssues: [
            targetEntry.isFixed
                ? 'Ô đích là tiết cố định (${targetEntry.gridSubjectLabel}).'
                : 'Ô đích đang bị Ghim khóa (🔒).'
          ],
          softImpacts: const [],
        );
      }

      final baseSteps = <TkbMoveStep>[
        TkbMoveStep(
          original: source,
          toDay: targetDay,
          toSession: targetSession,
          toPeriod: targetPeriod,
        ),
        if (targetEntry != null)
          TkbMoveStep(
            original: targetEntry,
            toDay: source.day,
            toSession: source.session,
            toPeriod: source.period,
          ),
      ];
      final directPlan = evaluateSteps(baseSteps, isChain: false);
      if (directPlan.status != TkbMoveStatus.blocked) {
        return directPlan;
      }

      // Thử tìm phương án Đổi Dây Chuyền (Chain Swap) nếu vướng duy nhất 1 tiết trùng GV ở lớp khác!
      final clashSourceTeacher = findTeacherEntry(source.teacherId, targetKey);
      if (clashSourceTeacher != null &&
          clashSourceTeacher.classId != source.classId &&
          !clashSourceTeacher.isFixed &&
          !clashSourceTeacher.isLocked) {
        final c2 = classById[clashSourceTeacher.classId];
        if (c2 != null) {
          final c2Slots = _slotsForClass(c2, slotConfig);
          for (final alt in c2Slots) {
            if (alt.key == targetKey || alt.key == source.timeKey) continue;
            // GV của source phải rảnh tại alt
            if (findTeacherEntry(source.teacherId, alt.key) != null) continue;
            final c2Partner = findClassEntry(c2.id, alt.key);
            if (c2Partner != null && (c2Partner.isFixed || c2Partner.isLocked)) {
              continue;
            }
            if (c2Partner != null &&
                findTeacherEntry(c2Partner.teacherId, targetKey) != null) {
              continue;
            }
            final chainSteps = <TkbMoveStep>[
              ...baseSteps,
              TkbMoveStep(
                original: clashSourceTeacher,
                toDay: alt.day,
                toSession: alt.session,
                toPeriod: alt.period,
              ),
              if (c2Partner != null)
                TkbMoveStep(
                  original: c2Partner,
                  toDay: targetDay,
                  toSession: targetSession,
                  toPeriod: targetPeriod,
                ),
            ];
            final chainPlan = evaluateSteps(chainSteps, isChain: true);
            if (chainPlan.hardIssues.isEmpty) {
              return chainPlan;
            }
          }
        }
      }
      return directPlan;
    } else {
      // --- CHẾ ĐỘ XEM TKB THEO GIÁO VIÊN ---
      final targetTeacherEntry = findTeacherEntry(source.teacherId, targetKey);
      if (targetTeacherEntry != null &&
          (targetTeacherEntry.isFixed || targetTeacherEntry.isLocked)) {
        return TkbMovePlan(
          status: TkbMoveStatus.blocked,
          steps: const [],
          hardIssues: [
            targetTeacherEntry.isFixed
                ? 'Ô đích là tiết cố định (${targetTeacherEntry.gridSubjectLabel}).'
                : 'Ô đích đang bị Ghim khóa (🔒).'
          ],
          softImpacts: const [],
        );
      }

      if (targetTeacherEntry == null) {
        // GV đang rảnh ở ô đích -> kiểm tra lớp source.classId có đang học môn khác ở ô đích không
        final partnerInClass = findClassEntry(source.classId, targetKey);
        if (partnerInClass == null) {
          return evaluateSteps(
            [
              TkbMoveStep(
                original: source,
                toDay: targetDay,
                toSession: targetSession,
                toPeriod: targetPeriod,
              ),
            ],
            isChain: false,
          );
        }
        if (partnerInClass.isFixed || partnerInClass.isLocked) {
          return TkbMovePlan(
            status: TkbMoveStatus.blocked,
            steps: const [],
            hardIssues: [
              'Lớp ${source.className} đang có tiết ${partnerInClass.isFixed ? "cố định" : "ghim khóa"} (${partnerInClass.gridSubjectLabel}) ở ô đích.'
            ],
            softImpacts: const [],
          );
        }
        // Đổi dây chuyền 2 tiết trong cùng lớp source.classId (GV hiện tại đổi với GV của partnerInClass)
        return evaluateSteps(
          [
            TkbMoveStep(
              original: source,
              toDay: targetDay,
              toSession: targetSession,
              toPeriod: targetPeriod,
            ),
            TkbMoveStep(
              original: partnerInClass,
              toDay: source.day,
              toSession: source.session,
              toPeriod: source.period,
            ),
          ],
          isChain: true,
        );
      } else {
        // GV đang có tiết khác ở ô đích
        if (targetTeacherEntry.classId == source.classId) {
          return evaluateSteps(
            [
              TkbMoveStep(
                original: source,
                toDay: targetDay,
                toSession: targetSession,
                toPeriod: targetPeriod,
              ),
              TkbMoveStep(
                original: targetTeacherEntry,
                toDay: source.day,
                toSession: source.session,
                toPeriod: source.period,
              ),
            ],
            isChain: false,
          );
        }
        // 2 lớp khác nhau của cùng 1 GV -> hoán đổi dây chuyền trên cả 2 lớp
        final clashC1 = findClassEntry(source.classId, targetKey);
        final clashC2 = findClassEntry(targetTeacherEntry.classId, source.timeKey);
        if (clashC1 != null && (clashC1.isFixed || clashC1.isLocked)) {
          return TkbMovePlan(
            status: TkbMoveStatus.blocked,
            steps: const [],
            hardIssues: [
              'Lớp ${source.className} đang có tiết ${clashC1.isFixed ? "cố định" : "ghim khóa"} ở ô đích.'
            ],
            softImpacts: const [],
          );
        }
        if (clashC2 != null && (clashC2.isFixed || clashC2.isLocked)) {
          return TkbMovePlan(
            status: TkbMoveStatus.blocked,
            steps: const [],
            hardIssues: [
              'Lớp ${targetTeacherEntry.className} đang có tiết ${clashC2.isFixed ? "cố định" : "ghim khóa"} ở ô nguồn.'
            ],
            softImpacts: const [],
          );
        }
        final steps = <TkbMoveStep>[
          TkbMoveStep(
            original: source,
            toDay: targetDay,
            toSession: targetSession,
            toPeriod: targetPeriod,
          ),
          TkbMoveStep(
            original: targetTeacherEntry,
            toDay: source.day,
            toSession: source.session,
            toPeriod: source.period,
          ),
          if (clashC1 != null && !identical(clashC1, targetTeacherEntry))
            TkbMoveStep(
              original: clashC1,
              toDay: source.day,
              toSession: source.session,
              toPeriod: source.period,
            ),
          if (clashC2 != null && !identical(clashC2, source))
            TkbMoveStep(
              original: clashC2,
              toDay: targetDay,
              toSession: targetSession,
              toPeriod: targetPeriod,
            ),
        ];
        return evaluateSteps(steps, isChain: steps.length > 2 || clashC1 != null || clashC2 != null);
      }
    }
  }

  /// Tự động tối ưu toàn bộ PCCM theo số lượng môn & tiết định mức của từng khối lớp:
  /// - Tầng 1: Môn chính trong chuẩn (ưu tiên GVCN dạy lớp chủ nhiệm, gom trọn khối & điểm trường, cân bằng tải).
  /// - Tầng 2: Môn chính tăng giờ hợp lý (chia đều phần tăng giờ giữa các GV cùng tổ).
  /// - Tầng 3: Tự động ghép môn kiêm nhiệm / môn phụ (HĐTN, GDĐP, GDCD, Công nghệ, Đạo đức) cho GV còn thiếu tiết chuẩn.
  /// - Tầng 4: Tạo [Chờ GV - Tên môn] cho phần thực sự thiếu biên chế để lớp vẫn đủ 100% tiết.
  /// - Gom gọn các dòng trùng (GV, Môn, Phân môn, Số tiết, Điểm trường) thành 1 dòng nhiều lớp.
  static TkbPccmOptimizeResult optimizePccmAuto({
    required List<TkbClassItem> classes,
    required List<TkbTeacherItem> teachers,
    required List<TkbAssignment> existingAssignments,
    required List<TkbGradeCurriculumRule> gradeCurricula,
    required TkbSlotConfig slotConfig,
    required String activeTerm,
    bool keepGvcnOnHomeroom = true,
    bool allowCrossSubjectAutoFill = true,
    bool balanceOvertimeEvenly = true,
    bool allowExtraForPrincipal = false,
    bool allowExtraForVicePrincipal = false,
    bool allowExtraForDeptHead = true,
    bool allowExtraForDeptDeputy = true,
    bool ensureFullCoverage = true,
  }) {
    if (classes.isEmpty) {
      return TkbPccmOptimizeResult(
        assignments: const [],
        updatedTeachers: teachers,
        updatedGradeCurricula: gradeCurricula,
        teacherSummaries: const [],
        totalRequiredPeriods: 0,
        mainSubjectPeriods: 0,
        crossSubjectPeriods: 0,
        placeholderPeriods: 0,
        beforeRowCount: existingAssignments.length,
      );
    }

    // 0a. Tự suy luận môn chính cho GV chưa khai báo từ PCCM hiện có
    final inferredTeachers = inferMainSubjectsFromAssignments(
      teachers: teachers,
      assignments: existingAssignments,
      classes: classes,
      activeTerm: activeTerm,
    );
    final workingTeachers = List<TkbTeacherItem>.from(inferredTeachers);

    // 0b. Tự nạp định mức GDPT 2018 cho các khối chưa có rule
    final ruleByGrade = <String, TkbGradeCurriculumRule>{
      for (final r in gradeCurricula) r.grade.trim(): r,
    };
    final updatedCurricula = List<TkbGradeCurriculumRule>.from(gradeCurricula);
    for (final c in classes) {
      final g = c.grade.trim();
      if (g.isNotEmpty && !ruleByGrade.containsKey(g)) {
        final preset = TkbGradeCurriculumRule.presetGdpt2018(g);
        ruleByGrade[g] = preset;
        updatedCurricula.add(preset);
      }
    }
    updatedCurricula.sort((a, b) => a.grade.compareTo(b.grade));

    final realTeachers =
        workingTeachers.where((t) => !t.isPlaceholder).toList();
    final teacherLoads = <String, int>{for (final t in workingTeachers) t.id: 0};
    final teacherGrades = <String, Set<String>>{};
    final teacherCampuses = <String, Set<String>>{};

    // Tính sẵn định mức chuẩn & kiêm nhiệm cho từng GV
    final normByTeacher = <String, TkbTeacherNormInfo>{
      for (final t in workingTeachers)
        t.id: tkbComputeTeacherNorm(
          teacher: t,
          classes: classes,
          assignments: existingAssignments,
          activeTerm: activeTerm,
        ),
    };

    bool canTakeExtra(TkbTeacherItem t) {
      switch (t.schoolRole) {
        case 'principal':
          return allowExtraForPrincipal;
        case 'vice_principal':
          return allowExtraForVicePrincipal;
        case 'dept_head':
          return allowExtraForDeptHead;
        case 'dept_deputy':
          return allowExtraForDeptDeputy;
        default:
          return true;
      }
    }

    // Sắp xếp lớp theo Khối -> Điểm trường -> Tên lớp
    final sortedClasses = List<TkbClassItem>.from(classes)
      ..sort((a, b) {
        final cg = a.grade.compareTo(b.grade);
        if (cg != 0) return cg;
        final cc = a.campus.compareTo(b.campus);
        if (cc != 0) return cc;
        return a.name.compareTo(b.name);
      });

    // 1. Xây dựng danh sách toàn bộ nhu cầu (class, subject, subSubject, periods) theo định mức khối
    final demands = <({
      TkbClassItem cls,
      String subject,
      String subSubject,
      int periods,
    })>[];

    for (final cls in sortedClasses) {
      final rule = ruleByGrade[cls.grade.trim()];
      if (rule == null) continue;
      final seenKeys = <String>{};
      final allKeys = <String>{
        ...rule.subjectPeriods.keys,
        ...(rule.subjectPeriodsByTerm[activeTerm]?.keys ?? const []),
      };
      // Gom cùng 1 môn trong 1 lớp thành 1 khối duy nhất để đảm bảo 1 người dạy trọn vẹn
      // (tránh tình trạng 3 tiết HĐTN, HN 1 lớp lại chia 2–3 người dạy)
      final mergedByKey = <String, ({String subject, String subSubject, int periods})>{};
      for (final rawSub in allKeys) {
        final exp = rule.expectedPeriodsForSubject(rawSub, activeTerm);
        if (exp == null || exp <= 0) continue;
        final ck = tkbCurriculumItemKey(rawSub);
        if (!seenKeys.add(ck)) continue;
        if (slotConfig.enableChaoCo && ck == 'hdtn::chaoco') continue;
        if (slotConfig.enableShl && ck == 'hdtn::shl') continue;
        final sp = tkbSplitCurriculumLabel(rawSub);
        final canon = tkbCanonicalSubjectKey(sp.subject);
        // Với HĐTN, HN (hoặc các môn không tách phân môn): gộp chung mọi tiết vào 1 khối duy nhất cho 1 GV
        final mergeKey = canon == 'hdtn'
            ? 'hdtn'
            : '$canon|${sp.subSubject.trim().toLowerCase()}';
        final prev = mergedByKey[mergeKey];
        mergedByKey[mergeKey] = (
          subject: canon == 'hdtn' ? 'Hoạt động trải nghiệm' : (prev?.subject ?? sp.subject),
          subSubject: canon == 'hdtn' ? '' : (prev?.subSubject ?? sp.subSubject),
          periods: (prev?.periods ?? 0) + exp,
        );
      }
      for (final m in mergedByKey.values) {
        demands.add((
          cls: cls,
          subject: m.subject,
          subSubject: m.subSubject,
          periods: m.periods,
        ));
      }
    }

    // Ưu tiên phân bổ các môn nhiều tiết/tuần trước (Toán, Văn, Anh, KHTN...) rồi đến môn ít tiết
    demands.sort((a, b) {
      final cp = b.periods.compareTo(a.periods);
      if (cp != 0) return cp;
      final cg = a.cls.grade.compareTo(b.cls.grade);
      if (cg != 0) return cg;
      final cc = a.cls.campus.compareTo(b.cls.campus);
      if (cc != 0) return cc;
      return a.cls.name.compareTo(b.cls.name);
    });

    final allocated = <({
      TkbClassItem cls,
      TkbTeacherItem teacher,
      String subject,
      String subSubject,
      int periods,
      int tier, // 1-2 = main, 3 = cross/same-dept/shared, 4 = placeholder
    })>[];

    bool matchesMain(TkbTeacherItem t, String subject, String subSubject) {
      if (t.mainSubject.trim().isEmpty) return false;
      if (tkbCanonicalSubjectKey(t.mainSubject) !=
          tkbCanonicalSubjectKey(subject)) {
        return false;
      }
      final wantSub = subSubject.trim().toLowerCase();
      final tSub = t.mainSubSubject.trim().toLowerCase();
      if (wantSub.isNotEmpty && tSub.isNotEmpty && tSub != wantSub) {
        return false;
      }
      return true;
    }

    bool matchesCross(TkbTeacherItem t, String subject, String subSubject) {
      final ck = tkbCanonicalSubjectKey(subject);
      final ik = tkbCurriculumItemKey(subject, subSubject);
      for (final cs in t.crossSubjects) {
        if (tkbCurriculumItemKey(cs) == ik ||
            tkbCanonicalSubjectKey(cs) == ck) {
          return true;
        }
      }
      return false;
    }

    bool isMinorCrossSubject(String subject) {
      final k = tkbCanonicalSubjectKey(subject);
      return k == 'hdtn' ||
          k == 'gddp' ||
          k == 'gdcd' ||
          k == 'daoduc' ||
          k == 'congnghe' ||
          k == 'tnxh';
    }

    TkbTeacherItem? pickBest({
      required List<TkbTeacherItem> pool,
      required TkbClassItem cls,
      required int need,
      required bool overtimeMode,
      bool relaxedCap = false,
      String? preferDeptForSubject,
    }) {
      final eligible = pool.where((t) {
        final cur = teacherLoads[t.id] ?? 0;
        final tNorm = normByTeacher[t.id]!;
        if (!overtimeMode) {
          return cur + need <= tNorm.standardPeriods;
        }
        if (!canTakeExtra(t)) {
          return cur + need <= tNorm.standardPeriods;
        }
        if (relaxedCap) return true;
        final cap = t.isBghRole
            ? (tNorm.standardPeriods + 6)
            : tNorm.softOvertimeCap;
        return cur + need <= cap;
      }).toList();
      if (eligible.isEmpty) return null;

      eligible.sort((a, b) {
        // 1. Ưu tiên GVCN dạy lớp mình chủ nhiệm
        if (keepGvcnOnHomeroom) {
          final aH = cls.homeroomTeacherId == a.id ? 0 : 1;
          final bH = cls.homeroomTeacherId == b.id ? 0 : 1;
          if (aH != bH) return aH.compareTo(bH);
        }
        // 2. Khi chia môn thiếu: ưu tiên GV cùng tổ / gần chuyên môn chính
        if (preferDeptForSubject != null && preferDeptForSubject.isNotEmpty) {
          final aAff = tkbAreSameDeptAffinity(
                  a.mainSubject, preferDeptForSubject)
              ? 0
              : 1;
          final bAff = tkbAreSameDeptAffinity(
                  b.mainSubject, preferDeptForSubject)
              ? 0
              : 1;
          if (aAff != bAff) return aAff.compareTo(bAff);
        }
        // 3. Khối ưu tiên khớp lớp (nếu GV có ấn định khối)
        final aPref = a.preferredGrades.isEmpty
            ? 1
            : (a.preferredGrades.contains(cls.grade) ? 0 : 2);
        final bPref = b.preferredGrades.isEmpty
            ? 1
            : (b.preferredGrades.contains(cls.grade) ? 0 : 2);
        if (aPref != bPref) return aPref.compareTo(bPref);

        // 4. Cân bằng tổng tải (đứng lớp + kiêm nhiệm => delta = đứng lớp - chuẩn ròng)
        //    Giữ xêm xêm nhau toàn trường, nhưng trong biên độ <= 2 tiết thì ưu tiên gom cùng khối
        final aStd = normByTeacher[a.id]!.standardPeriods;
        final bStd = normByTeacher[b.id]!.standardPeriods;
        final aDelta = (teacherLoads[a.id] ?? 0) - aStd;
        final bDelta = (teacherLoads[b.id] ?? 0) - bStd;
        if (balanceOvertimeEvenly && (aDelta - bDelta).abs() > 2) {
          return aDelta.compareTo(bDelta);
        }

        // 5. Gom cùng khối (tránh soạn quá nhiều giáo án khác nhau)
        final aSameG = (teacherGrades[a.id]?.contains(cls.grade) ?? false) ? 0 : 1;
        final bSameG = (teacherGrades[b.id]?.contains(cls.grade) ?? false) ? 0 : 1;
        if (aSameG != bSameG) return aSameG.compareTo(bSameG);

        // 6. Gom cùng điểm trường
        final aSameC = (teacherCampuses[a.id]?.contains(cls.campus) ?? false) ? 0 : 1;
        final bSameC = (teacherCampuses[b.id]?.contains(cls.campus) ?? false) ? 0 : 1;
        if (aSameC != bSameC) return aSameC.compareTo(bSameC);

        // 7. Người chênh tải (đứng lớp - chuẩn ròng) thấp nhất nhận tiếp
        if (aDelta != bDelta) return aDelta.compareTo(bDelta);

        // 8. Ít khối đã nhận hơn -> tỷ lệ tải thấp hơn
        final aGCnt = teacherGrades[a.id]?.length ?? 0;
        final bGCnt = teacherGrades[b.id]?.length ?? 0;
        if (aGCnt != bGCnt) return aGCnt.compareTo(bGCnt);
        final aRatio = (teacherLoads[a.id] ?? 0) / max(1, aStd);
        final bRatio = (teacherLoads[b.id] ?? 0) / max(1, bStd);
        return aRatio.compareTo(bRatio);
      });
      return eligible.first;
    }

    void assignItem(
      ({TkbClassItem cls, String subject, String subSubject, int periods}) d,
      TkbTeacherItem t,
      int tier,
    ) {
      allocated.add((
        cls: d.cls,
        teacher: t,
        subject: d.subject,
        subSubject: d.subSubject,
        periods: d.periods,
        tier: tier,
      ));
      teacherLoads[t.id] = (teacherLoads[t.id] ?? 0) + d.periods;
      teacherGrades.putIfAbsent(t.id, () => <String>{}).add(d.cls.grade);
      teacherCampuses.putIfAbsent(t.id, () => <String>{}).add(d.cls.campus);
    }

    // Vòng 1: Môn chính trong chuẩn định mức
    final afterTier1 = <({
      TkbClassItem cls,
      String subject,
      String subSubject,
      int periods,
    })>[];
    for (final d in demands) {
      final pool = realTeachers
          .where((t) => matchesMain(t, d.subject, d.subSubject))
          .toList();
      final picked = pickBest(
        pool: pool,
        cls: d.cls,
        need: d.periods,
        overtimeMode: false,
      );
      if (picked != null) {
        assignItem(d, picked, 1);
      } else {
        afterTier1.add(d);
      }
    }

    // Vòng 2: Môn chính tăng giờ cân bằng (tôn trọng tùy chọn HT/PHT/TT/TP)
    final afterTier2 = <({
      TkbClassItem cls,
      String subject,
      String subSubject,
      int periods,
    })>[];
    for (final d in afterTier1) {
      final pool = realTeachers
          .where((t) => matchesMain(t, d.subject, d.subSubject))
          .toList();
      final picked = pickBest(
        pool: pool,
        cls: d.cls,
        need: d.periods,
        overtimeMode: true,
      );
      if (picked != null) {
        assignItem(d, picked, 2);
      } else {
        afterTier2.add(d);
      }
    }

    // Vòng 3: Môn phụ / năng khiếu GV đã khai báo (ưu tiên sẵn)
    // Riêng HĐTN, HN: ưu tiên GVCN dạy trọn vẹn lớp mình chủ nhiệm NẾU chưa đủ định mức môn chính;
    // nếu GVCN đã đủ tiết môn chính rồi thì đẩy sang GV khác còn thiếu tiết!
    final afterTier3 = <({
      TkbClassItem cls,
      String subject,
      String subSubject,
      int periods,
    })>[];
    if (allowCrossSubjectAutoFill) {
      for (final d in afterTier2) {
        TkbTeacherItem? picked;
        final isHdtn = tkbCanonicalSubjectKey(d.subject) == 'hdtn';
        if (isHdtn && keepGvcnOnHomeroom && d.cls.homeroomTeacherId.isNotEmpty) {
          final gvcnList = realTeachers
              .where((t) => t.id == d.cls.homeroomTeacherId)
              .toList();
          if (gvcnList.isNotEmpty) {
            final gvcn = gvcnList.first;
            final cur = teacherLoads[gvcn.id] ?? 0;
            final std = normByTeacher[gvcn.id]!.standardPeriods;
            // Chỉ giao HĐTN cho GVCN khi họ CHƯA đủ định mức chuẩn từ môn chính
            if (cur + d.periods <= std) {
              picked = gvcn;
            }
          }
        }
        if (picked == null) {
          final crossPool = realTeachers
              .where((t) =>
                  matchesCross(t, d.subject, d.subSubject) &&
                  !(isHdtn && t.id == d.cls.homeroomTeacherId))
              .toList();
          picked = pickBest(
            pool: crossPool,
            cls: d.cls,
            need: d.periods,
            overtimeMode: false,
          );
          picked ??= pickBest(
            pool: crossPool,
            cls: d.cls,
            need: d.periods,
            overtimeMode: true,
          );
        }
        if (picked != null) {
          assignItem(d, picked, 3);
        } else {
          afterTier3.add(d);
        }
      }
    } else {
      afterTier3.addAll(afterTier2);
    }

    // Vòng 4: Môn cùng tổ / gần chuyên môn chính của GV (trong chuẩn -> tăng giờ cân bằng)
    final afterTier4 = <({
      TkbClassItem cls,
      String subject,
      String subSubject,
      int periods,
    })>[];
    if (allowCrossSubjectAutoFill) {
      for (final d in afterTier3) {
        final deptPool = realTeachers
            .where((t) => tkbAreSameDeptAffinity(t.mainSubject, d.subject))
            .toList();
        var picked = pickBest(
          pool: deptPool,
          cls: d.cls,
          need: d.periods,
          overtimeMode: false,
        );
        if (picked == null && isMinorCrossSubject(d.subject)) {
          picked = pickBest(
            pool: realTeachers,
            cls: d.cls,
            need: d.periods,
            overtimeMode: false,
            preferDeptForSubject: d.subject,
          );
        }
        picked ??= pickBest(
          pool: deptPool,
          cls: d.cls,
          need: d.periods,
          overtimeMode: true,
        );
        if (picked != null) {
          assignItem(d, picked, 3);
        } else {
          afterTier4.add(d);
        }
      }
    } else {
      afterTier4.addAll(afterTier3);
    }

    // Vòng 5: Đảm bảo 100% lớp đủ môn, đủ tiết (chia đều phần thiếu, ưu tiên cùng tổ & GV được phép gánh thêm)
    final afterTier5 = <({
      TkbClassItem cls,
      String subject,
      String subSubject,
      int periods,
    })>[];
    if (ensureFullCoverage && realTeachers.isNotEmpty) {
      for (final d in afterTier4) {
        var picked = pickBest(
          pool: realTeachers,
          cls: d.cls,
          need: d.periods,
          overtimeMode: true,
          relaxedCap: false,
          preferDeptForSubject: d.subject,
        );
        picked ??= pickBest(
          pool: realTeachers,
          cls: d.cls,
          need: d.periods,
          overtimeMode: true,
          relaxedCap: true,
          preferDeptForSubject: d.subject,
        );
        // Nếu toàn trường không ai bật canTakeExtra, vẫn phải chọn GV tải thấp nhất để lớp không mất môn
        if (picked == null) {
          final fallback = List<TkbTeacherItem>.from(realTeachers)
            ..sort((a, b) {
              final aDelta = (teacherLoads[a.id] ?? 0) -
                  normByTeacher[a.id]!.standardPeriods;
              final bDelta = (teacherLoads[b.id] ?? 0) -
                  normByTeacher[b.id]!.standardPeriods;
              return aDelta.compareTo(bDelta);
            });
          picked = fallback.first;
        }
        assignItem(d, picked, 3);
      }
    } else {
      afterTier5.addAll(afterTier4);
    }

    // Dự phòng: Chỉ tạo [Chờ GV - Tên môn] khi tắt ensureFullCoverage hoặc chưa có GV thật
    final placeholderByKey = <String, TkbTeacherItem>{
      for (final t in workingTeachers.where((x) => x.isPlaceholder))
        tkbCurriculumItemKey(t.mainSubject, t.mainSubSubject): t,
    };
    for (final d in afterTier5) {
      final itemKey = tkbCurriculumItemKey(d.subject, d.subSubject);
      var ph = placeholderByKey[itemKey];
      if (ph == null) {
        final disp = tkbFormatSubjectDisplay(d.subject, d.subSubject);
        ph = TkbTeacherItem(
          id: 'ph_${itemKey.replaceAll(RegExp(r'[^a-z0-9]'), '_')}',
          name: '[Chờ GV - $disp]',
          mainSubject: d.subject,
          mainSubSubject: d.subSubject,
          standardPeriodsPerWeek: tkbDefaultStandardPeriodsForGrade(d.cls.grade),
          isPlaceholder: true,
        );
        placeholderByKey[itemKey] = ph;
        workingTeachers.add(ph);
      }
      assignItem(d, ph, 4);
    }

    // Gom gọn các dòng trùng (GV, Môn, Phân môn, Số tiết, Điểm trường) thành 1 dòng nhiều lớp
    final grouped = <String, List<({
      TkbClassItem cls,
      TkbTeacherItem teacher,
      String subject,
      String subSubject,
      int periods,
      int tier,
    })>>{};
    int mainP = 0;
    int crossP = 0;
    int phP = 0;
    for (final item in allocated) {
      if (item.tier <= 2) {
        mainP += item.periods;
      } else if (item.tier == 3) {
        crossP += item.periods;
      } else {
        phP += item.periods;
      }
      final gKey =
          '${item.teacher.id}|${item.subject}|${item.subSubject}|${item.periods}|${item.cls.campus}';
      grouped.putIfAbsent(gKey, () => []).add(item);
    }

    final mergedAssignments = <TkbAssignment>[];
    int seq = 0;
    for (final list in grouped.values) {
      final first = list.first;
      seq++;
      final clsList = list.map((e) => e.cls).toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      mergedAssignments.add(TkbAssignment(
        id: 'opt_${DateTime.now().millisecondsSinceEpoch}_$seq',
        teacherId: first.teacher.id,
        teacherName: first.teacher.name,
        subject: first.subject,
        subSubject: first.subSubject,
        classIds: clsList.map((c) => c.id).toList(),
        periodsPerWeek: first.periods,
        campus: first.cls.campus,
      ));
    }
    mergedAssignments.sort((a, b) {
      final ct = tkbCleanTeacherName(a.teacherName)
          .compareTo(tkbCleanTeacherName(b.teacherName));
      if (ct != 0) return ct;
      return a.displaySubject.compareTo(b.displaySubject);
    });

    // Tổng hợp tải từng GV để hiển thị cho BGH duyệt
    final subsByTeacher = <String, Set<String>>{};
    final classesByTeacher = <String, Set<String>>{};
    for (final item in allocated) {
      subsByTeacher
          .putIfAbsent(item.teacher.id, () => <String>{})
          .add(tkbGridSubjectLabel(item.subject, item.subSubject));
      classesByTeacher
          .putIfAbsent(item.teacher.id, () => <String>{})
          .add(item.cls.id);
    }
    final summaries = <TkbTeacherLoadSummary>[];
    for (final t in workingTeachers) {
      final load = teacherLoads[t.id] ?? 0;
      if (load == 0 && t.isPlaceholder) continue;
      final norm = tkbComputeTeacherNorm(
        teacher: t,
        classes: classes,
        assignments: mergedAssignments,
        activeTerm: activeTerm,
      );
      final baseSub = (subsByTeacher[t.id]?.toList() ?? const []).join(', ');
      final rolePrefix = t.schoolRole.isNotEmpty
          ? '[${tkbSchoolRoleLabel(t.schoolRole)}] '
          : '';
      final subWithLevel = norm.isMultiLevel
          ? '$rolePrefix$baseSub • Liên cấp (${norm.multiLevelDetail})'
          : '$rolePrefix$baseSub • ${tkbSchoolLevelShort(norm.effectiveLevel)}';
      summaries.add(TkbTeacherLoadSummary(
        teacherId: t.id,
        teacherName: tkbCleanTeacherName(t.name),
        periods: load,
        standardPeriods: norm.standardPeriods,
        reductionPeriods: norm.totalReductionPeriods,
        overtimeCap: norm.softOvertimeCap,
        distinctGrades: teacherGrades[t.id]?.length ?? 0,
        classCount: classesByTeacher[t.id]?.length ?? 0,
        subjectsSummary: subWithLevel,
        schoolRole: t.schoolRole,
        isPlaceholder: t.isPlaceholder,
      ));
    }
    summaries.sort((a, b) {
      if (a.isPlaceholder != b.isPlaceholder) {
        return a.isPlaceholder ? 1 : -1;
      }
      return b.periods.compareTo(a.periods);
    });

    return TkbPccmOptimizeResult(
      assignments: mergedAssignments,
      updatedTeachers: workingTeachers,
      updatedGradeCurricula: updatedCurricula,
      teacherSummaries: summaries,
      totalRequiredPeriods: mainP + crossP + phP,
      mainSubjectPeriods: mainP,
      crossSubjectPeriods: crossP,
      placeholderPeriods: phP,
      beforeRowCount: existingAssignments.length,
    );
  }

  // =========================================================================
  // PRE-FLIGHT CHECK TRƯỚC KHI XẾP TKB
  // =========================================================================

  /// Dự trù độ khả thi tức thì (< 5ms) bằng 5 bất đẳng thức toán học (nguyên lý Dirichlet / công suất)
  /// TRƯỚC KHI chạy bộ giải, giúp BGH biết trước có bị tắc cứng hay phải nới ràng buộc mềm hay không.
  static TkbFeasibilityReport analyzeFeasibilityBeforeSolve({
    required List<TkbClassItem> classes,
    required List<TkbTeacherItem> teachers,
    required List<TkbAssignment> assignments,
    required TkbSlotConfig slotConfig,
    required TkbConstraintConfig constraints,
    required List<TkbTeacherRule> teacherRules,
    required List<TkbSharedResourceRule> resourceRules,
    String activeTerm = 'hk1',
  }) {
    if (classes.isEmpty || assignments.isEmpty) {
      return const TkbFeasibilityReport(
        feasibilityPercent: 100,
        statusLabel: 'Chưa có dữ liệu PCCM để dự trù',
        hasHardBlocker: false,
        totalRequestedPeriods: 0,
        maxClassLoadPercent: 0,
        maxTeacherLoadPercent: 0,
        maxResourceLoadPercent: 0,
        formulaSummary: ['Hãy nạp danh sách lớp, GV hoặc PCCM để hệ thống tự tính công thức dự trù.'],
      );
    }

    final blockers = <String>[];
    final tightWarnings = <String>[];
    final allSchoolSlots = <({int day, String session, int period})>[];
    final seenSlotKey = <String>{};
    final classFrameCount = <String, int>{};
    final classActiveDays = <String, Set<int>>{};

    for (final c in classes) {
      final slots = _slotsForClass(c, slotConfig);
      int usable = slots.length;
      if (slotConfig.enableChaoCo &&
          slots.any((s) =>
              s.day == slotConfig.chaoCoDay &&
              s.session == slotConfig.chaoCoSession &&
              s.period == slotConfig.chaoCoPeriod)) {
        usable--;
      }
      if (slotConfig.enableShl &&
          slots.any((s) =>
              s.day == slotConfig.shlDay &&
              s.session == slotConfig.shlSession &&
              s.period == slotConfig.shlPeriod)) {
        usable--;
      }
      classFrameCount[c.id] = usable < 0 ? 0 : usable;
      classActiveDays[c.id] = slots.map((s) => s.day).toSet();
      for (final s in slots) {
        final k = '${s.day}|${s.session}|${s.period}';
        if (seenSlotKey.add(k)) {
          allSchoolSlots.add((day: s.day, session: s.session, period: s.period));
        }
      }
    }

    final classPeriods = <String, int>{};
    final classPePeriods = <String, int>{};
    final teacherPeriods = <String, int>{};
    final teacherPePeriods = <String, int>{};
    final subjectPeriods = <String, int>{};
    int totalRequested = 0;

    for (final a in assignments) {
      final p = a.effectivePeriodsForTerm(activeTerm);
      if (p <= 0) continue;
      if (_isRedundantFixedPccm(a, slotConfig)) continue;
      final resolved = a.resolveClasses(classes);
      final count = resolved.length;
      if (count == 0) continue;
      final isPe = tkbIsPhysicalSubject(a.subject);
      totalRequested += p * count;
      for (final c in resolved) {
        classPeriods[c.id] = (classPeriods[c.id] ?? 0) + p;
        if (isPe) {
          classPePeriods[c.id] = (classPePeriods[c.id] ?? 0) + p;
        }
      }
      if (a.teacherId.isNotEmpty) {
        teacherPeriods[a.teacherId] = (teacherPeriods[a.teacherId] ?? 0) + p * count;
        if (isPe) {
          teacherPePeriods[a.teacherId] = (teacherPePeriods[a.teacherId] ?? 0) + p * count;
        }
      }
      final subjNorm = tkbCanonicalSubjectKey(a.subject);
      subjectPeriods[subjNorm] = (subjectPeriods[subjNorm] ?? 0) + p * count;
    }

    // CÔNG THỨC 1: Bất đẳng thức khung tiết Lớp (N_c <= C_c)
    int maxClassLoadPct = 0;
    String? tightestClass;
    for (final c in classes) {
      final need = classPeriods[c.id] ?? 0;
      final cap = classFrameCount[c.id] ?? 0;
      if (need == 0) continue;
      final pct = cap <= 0 ? 999 : ((need * 100) / cap).round();
      if (pct > maxClassLoadPct) {
        maxClassLoadPct = pct;
        tightestClass = '${c.name} ($need/$cap tiết)';
      }
      if (need > cap) {
        blockers.add(
          'Khung lớp ${c.name}: cần $need tiết > khung trống $cap tiết (dư ${need - cap} tiết).',
        );
      } else if (pct >= 96) {
        tightWarnings.add(
          'Lớp ${c.name} kín $need/$cap tiết ($pct%) — hầu như không còn khe trống để đảo tiết.',
        );
      }
    }

    // CÔNG THỨC 2: Bất đẳng thức khung tiết & trần ngày Giáo viên (N_t <= min(A_t, D_t * M_t))
    final teacherById = {for (final t in teachers) t.id: t};
    final homeroomTeacherIds = classes
        .where((c) => c.homeroomTeacherId.isNotEmpty)
        .map((c) => c.homeroomTeacherId)
        .toSet();
    int maxTeacherLoadPct = 0;
    String? tightestTeacher;

    for (final entry in teacherPeriods.entries) {
      final tid = entry.key;
      final need = entry.value;
      final tObj = teacherById[tid];
      if (tObj == null || tObj.isPlaceholder) continue;
      final tName = tkbCleanTeacherName(tObj.name);
      final rulesForT = teacherRules.where((r) => r.teacherId == tid).toList();
      final onlyRules = rulesForT.where((r) => r.mode == 'only').toList();
      final avoidRules = rulesForT.where((r) => r.mode == 'avoid').toList();
      final deptRules = constraints.deptMeetingRules
          .where((m) => m.teacherIds.contains(tid))
          .toList();
      final isGvcn = homeroomTeacherIds.contains(tid);

      int availSlots = 0;
      final validDays = <int>{};
      int nonHotSlots = 0;

      for (final s in allSchoolSlots) {
        // GVCN bận tiết Chào cờ / SHL cố định
        if (isGvcn &&
            slotConfig.enableChaoCo &&
            s.day == slotConfig.chaoCoDay &&
            s.session == slotConfig.chaoCoSession &&
            s.period == slotConfig.chaoCoPeriod) {
          continue;
        }
        if (isGvcn &&
            constraints.homeroomTeachesShl &&
            slotConfig.enableShl &&
            s.day == slotConfig.shlDay &&
            s.session == slotConfig.shlSession &&
            s.period == slotConfig.shlPeriod) {
          continue;
        }
        if (onlyRules.isNotEmpty) {
          final okOnly = onlyRules.any((r) =>
              (r.day == 0 || r.day == s.day) &&
              (r.session == 'both' || r.session == s.session) &&
              (r.periods.isEmpty || r.periods.contains(s.period)));
          if (!okOnly) continue;
        }
        final blockedAvoid = avoidRules.any((r) =>
            (r.day == 0 || r.day == s.day) &&
            (r.session == 'both' || r.session == s.session) &&
            (r.periods.isEmpty || r.periods.contains(s.period)));
        if (blockedAvoid) continue;
        final blockedDept = deptRules.any((m) =>
            m.day == s.day &&
            m.session == s.session &&
            (m.periods.isEmpty || m.periods.contains(s.period)));
        if (blockedDept) continue;

        availSlots++;
        validDays.add(s.day);
        final isHot = (s.session == 'morning' && s.period >= 5) ||
            (s.session == 'afternoon' && s.period == 1);
        if (!isHot) nonHotSlots++;
      }

      final maxPerDay = tObj.maxPeriodsPerDay > 0
          ? tObj.maxPeriodsPerDay
          : constraints.defaultMaxPeriodsPerDay;
      final dayCap = maxPerDay > 0 ? validDays.length * maxPerDay : availSlots;
      final effectiveCap = availSlots < dayCap ? availSlots : dayCap;
      final pct = effectiveCap <= 0 ? 999 : ((need * 100) / effectiveCap).round();

      if (pct > maxTeacherLoadPct) {
        maxTeacherLoadPct = pct;
        tightestTeacher = '$tName ($need/$effectiveCap tiết)';
      }

      if (need > availSlots) {
        blockers.add(
          'GV $tName: được phân $need tiết > $availSlots khe rảnh (sau trừ lịch bận/SHCM).',
        );
      } else if (maxPerDay > 0 && need > dayCap) {
        tightWarnings.add(
          'GV $tName: $need tiết > trần $maxPerDay tiết/ngày × ${validDays.length} ngày = $dayCap tiết (sẽ phải nới trần tiết/ngày).',
        );
      } else if (pct >= 85) {
        tightWarnings.add(
          'GV $tName tải cao $need/$effectiveCap tiết ($pct%) — dễ thiếu ngày nghỉ trọn vẹn.',
        );
      }

      // CÔNG THỨC 4A: Trần GDTC tránh nắng nóng cho GV
      final peNeed = teacherPePeriods[tid] ?? 0;
      if (constraints.peAvoidHotPeriods && peNeed > nonHotSlots) {
        tightWarnings.add(
          'GV $tName dạy $peNeed tiết GDTC/GDQP > $nonHotSlots khe mát (sẽ phải nới tránh tiết nóng).',
        );
      }
    }

    // CÔNG THỨC 3: Bất đẳng thức Phòng bộ môn / Sân bãi dùng chung (N_r <= K_r * S)
    final totalFrameSlots = allSchoolSlots.length;
    int maxResourceLoadPct = 0;
    String? tightestResource;
    for (final r in resourceRules) {
      if (r.maxConcurrent <= 0) continue;
      int demanded = 0;
      if (r.type == 'subject') {
        final normSet = r.subjects.map(tkbCanonicalSubjectKey).toSet();
        for (final kv in subjectPeriods.entries) {
          if (normSet.contains(kv.key)) demanded += kv.value;
        }
      } else if (r.type == 'teacher_group') {
        for (final tid in r.teacherIds) {
          demanded += teacherPeriods[tid] ?? 0;
        }
      }
      final maxCap = r.maxConcurrent * totalFrameSlots;
      final pct = maxCap <= 0 ? 999 : ((demanded * 100) / maxCap).round();
      if (pct > maxResourceLoadPct) {
        maxResourceLoadPct = pct;
        tightestResource = '${r.name} ($demanded/$maxCap)';
      }
      if (demanded > maxCap) {
        blockers.add(
          'Phòng/Sân "${r.name}": tổng cầu $demanded tiết > sức chứa $maxCap tiết (${r.maxConcurrent} lớp/tiết × $totalFrameSlots khe).',
        );
      } else if (pct >= 85) {
        tightWarnings.add(
          'Phòng/Sân "${r.name}" bão hòa $pct% ($demanded/$maxCap tiết).',
        );
      }
    }

    // CÔNG THỨC 4B: Trần GDTC tối đa 1 tiết/ngày/lớp
    if (constraints.peNoSameDay) {
      for (final c in classes) {
        final peC = classPePeriods[c.id] ?? 0;
        final daysC = classActiveDays[c.id]?.length ?? 0;
        if (peC > daysC && daysC > 0) {
          tightWarnings.add(
            'Lớp ${c.name} có $peC tiết GDTC > $daysC ngày học (sẽ phải xếp 2 tiết GDTC trong 1 ngày).',
          );
        }
      }
    }

    // CÔNG THỨC 5: Điểm dự trù khả thi tổng hợp (0..100%)
    int score = 100;
    if (blockers.isNotEmpty) {
      score = (58 - blockers.length * 14).clamp(5, 55);
    } else {
      if (maxClassLoadPct >= 96) score -= 6;
      if (maxTeacherLoadPct >= 92) {
        score -= 14;
      } else if (maxTeacherLoadPct >= 85) {
        score -= 7;
      }
      if (maxResourceLoadPct >= 92) {
        score -= 12;
      } else if (maxResourceLoadPct >= 85) {
        score -= 6;
      }
      score -= (tightWarnings.length * 3).clamp(0, 18);
      score = score.clamp(55, 100);
    }

    final statusLabel = blockers.isNotEmpty
        ? 'Có ${blockers.length} điểm nghẽn cứng — cần sửa trước'
        : (score >= 88
            ? 'Khả thi cao — dự kiến xếp đủ 100%'
            : 'Hơi căng — xếp đủ tiết nhưng có thể nới ràng buộc mềm');

    final summary = <String>[
      'Tổng cầu PCCM: $totalRequested tiết (${classes.length} lớp)',
      if (tightestClass != null)
        'Tải khung lớp cao nhất: ${maxClassLoadPct > 100 ? ">100" : maxClassLoadPct}% ($tightestClass)',
      if (tightestTeacher != null)
        'Tải khung GV cao nhất: ${maxTeacherLoadPct > 100 ? ">100" : maxTeacherLoadPct}% ($tightestTeacher)',
      if (tightestResource != null)
        'Tải phòng/sân cao nhất: ${maxResourceLoadPct > 100 ? ">100" : maxResourceLoadPct}% ($tightestResource)',
    ];

    return TkbFeasibilityReport(
      feasibilityPercent: score,
      statusLabel: statusLabel,
      hasHardBlocker: blockers.isNotEmpty,
      totalRequestedPeriods: totalRequested,
      maxClassLoadPercent: maxClassLoadPct,
      maxTeacherLoadPercent: maxTeacherLoadPct,
      maxResourceLoadPercent: maxResourceLoadPct,
      blockers: blockers,
      tightWarnings: tightWarnings,
      formulaSummary: summary,
    );
  }

  /// Quét nhanh các điểm nghẽn toán học bất khả thi trước khi chạy bộ giải.
  static List<String> runPreFlightCheck({
    required List<TkbClassItem> classes,
    required List<TkbTeacherItem> teachers,
    required List<TkbAssignment> assignments,
    required TkbSlotConfig slotConfig,
    required TkbConstraintConfig constraints,
    required List<TkbTeacherRule> teacherRules,
    required List<TkbSharedResourceRule> resourceRules,
    String activeTerm = 'hk1',
  }) {
    final issues = <String>[];
    if (classes.isEmpty || assignments.isEmpty) return issues;

    // Tổng hợp tất cả timeKey hoạt động trên toàn trường
    final allSchoolSlots = <({int day, String session, int period})>[];
    final seenSlotKey = <String>{};
    final classFrameCount = <String, int>{};
    for (final c in classes) {
      final slots = _slotsForClass(c, slotConfig);
      int usable = slots.length;
      if (slotConfig.enableChaoCo &&
          slots.any((s) =>
              s.day == slotConfig.chaoCoDay &&
              s.session == slotConfig.chaoCoSession &&
              s.period == slotConfig.chaoCoPeriod)) {
        usable--;
      }
      if (slotConfig.enableShl &&
          slots.any((s) =>
              s.day == slotConfig.shlDay &&
              s.session == slotConfig.shlSession &&
              s.period == slotConfig.shlPeriod)) {
        usable--;
      }
      classFrameCount[c.id] = usable < 0 ? 0 : usable;
      for (final s in slots) {
        final k = '${s.day}|${s.session}|${s.period}';
        if (seenSlotKey.add(k)) {
          allSchoolSlots.add((day: s.day, session: s.session, period: s.period));
        }
      }
    }

    // 1. Kiểm tra lớp: tổng tiết PCCM > số tiết trống trong khung lớp
    final classPeriods = <String, int>{};
    final teacherPeriods = <String, int>{};
    final subjectPeriods = <String, int>{};
    for (final a in assignments) {
      final p = a.effectivePeriodsForTerm(activeTerm);
      if (p <= 0) continue;
      if (_isRedundantFixedPccm(a, slotConfig)) continue;
      final resolved = a.resolveClasses(classes);
      final count = resolved.length;
      if (count == 0) continue;
      for (final c in resolved) {
        classPeriods[c.id] = (classPeriods[c.id] ?? 0) + p;
      }
      if (a.teacherId.isNotEmpty) {
        teacherPeriods[a.teacherId] = (teacherPeriods[a.teacherId] ?? 0) + p * count;
      }
      final subjNorm = tkbCanonicalSubjectKey(a.subject);
      subjectPeriods[subjNorm] = (subjectPeriods[subjNorm] ?? 0) + p * count;
    }

    for (final c in classes) {
      final need = classPeriods[c.id] ?? 0;
      final cap = classFrameCount[c.id] ?? 0;
      if (need > cap) {
        issues.add(
          'Lớp ${c.name}: PCCM có $need tiết nhưng khung giờ trống chỉ có $cap tiết (dư ${need - cap} tiết).',
        );
      }
    }

    // 2. Kiểm tra GV: tổng tiết phân công > số tiết khả dụng sau khi trừ lịch bận / SHCM
    final teacherById = {for (final t in teachers) t.id: t};
    for (final entry in teacherPeriods.entries) {
      final tid = entry.key;
      final need = entry.value;
      final tObj = teacherById[tid];
      if (tObj == null || tObj.isPlaceholder) continue;
      final rulesForT = teacherRules.where((r) => r.teacherId == tid).toList();
      final onlyRules = rulesForT.where((r) => r.mode == 'only').toList();
      final avoidRules = rulesForT.where((r) => r.mode == 'avoid').toList();
      final deptRules = constraints.deptMeetingRules
          .where((m) => m.teacherIds.contains(tid))
          .toList();

      int avail = 0;
      for (final s in allSchoolSlots) {
        if (onlyRules.isNotEmpty) {
          final okOnly = onlyRules.any((r) =>
              (r.day == 0 || r.day == s.day) &&
              (r.session == 'both' || r.session == s.session) &&
              (r.periods.isEmpty || r.periods.contains(s.period)));
          if (!okOnly) continue;
        }
        final blockedAvoid = avoidRules.any((r) =>
            (r.day == 0 || r.day == s.day) &&
            (r.session == 'both' || r.session == s.session) &&
            (r.periods.isEmpty || r.periods.contains(s.period)));
        if (blockedAvoid) continue;
        final blockedDept = deptRules.any((m) =>
            m.day == s.day &&
            m.session == s.session &&
            (m.periods.isEmpty || m.periods.contains(s.period)));
        if (blockedDept) continue;
        avail++;
      }

      if (need > avail) {
        issues.add(
          'GV ${tkbCleanTeacherName(tObj.name)}: được phân $need tiết nhưng chỉ còn $avail tiết rảnh sau khi trừ lịch bận/SHCM.',
        );
      }
    }

    // 3. Kiểm tra Phòng bộ môn / Tài nguyên dùng chung
    final totalFrameSlots = allSchoolSlots.length;
    for (final r in resourceRules) {
      if (r.maxConcurrent <= 0) continue;
      int demanded = 0;
      if (r.type == 'subject') {
        final normSet = r.subjects.map(tkbCanonicalSubjectKey).toSet();
        for (final kv in subjectPeriods.entries) {
          if (normSet.contains(kv.key)) demanded += kv.value;
        }
      } else if (r.type == 'teacher_group') {
        for (final tid in r.teacherIds) {
          demanded += teacherPeriods[tid] ?? 0;
        }
      }
      final maxCap = r.maxConcurrent * totalFrameSlots;
      if (demanded > maxCap) {
        issues.add(
          'Tài nguyên "${r.name}": tổng cầu $demanded tiết > sức chứa tối đa $maxCap tiết (${r.maxConcurrent} lớp/tiết × $totalFrameSlots tiết khung).',
        );
      }
    }

    return issues;
  }

  // =========================================================================
  // TRỢ LÝ TÌM GIÁO VIÊN DẠY THAY
  // =========================================================================

  static List<TkbSubstituteSlotPlan> findSubstituteTeachers({
    required String absentTeacherId,
    required int day,
    required String session, // 'all' | 'morning' | 'afternoon'
    required List<TkbSlotEntry> entries,
    required List<TkbTeacherItem> teachers,
    required List<TkbClassItem> classes,
    required TkbConstraintConfig constraints,
    required List<TkbTeacherRule> teacherRules,
  }) {
    final affected = entries.where((e) {
      if (e.isFixed) return false;
      if (e.teacherId != absentTeacherId) return false;
      if (e.day != day) return false;
      if (session != 'all' && e.session != session) return false;
      return true;
    }).toList()
      ..sort((a, b) {
        if (a.session != b.session) {
          return a.session == 'morning' ? -1 : 1;
        }
        return a.period.compareTo(b.period);
      });

    if (affected.isEmpty) return const [];

    final classById = {for (final c in classes) c.id: c};
    final busyByTime = <String, Set<String>>{};
    final dayLoadByTeacher = <String, int>{};
    final sessionCampusByTeacher = <String, Set<String>>{};
    for (final e in entries) {
      if (e.teacherId.isEmpty) continue;
      busyByTime.putIfAbsent(e.timeKey, () => <String>{}).add(e.teacherId);
      if (e.day == day) {
        dayLoadByTeacher[e.teacherId] = (dayLoadByTeacher[e.teacherId] ?? 0) + 1;
        final cCampus = e.campus.isNotEmpty
            ? e.campus
            : (classById[e.classId]?.campus ?? '');
        if (cCampus.isNotEmpty) {
          sessionCampusByTeacher
              .putIfAbsent('${e.teacherId}|${e.session}', () => <String>{})
              .add(cCampus);
        }
      }
    }

    final plans = <TkbSubstituteSlotPlan>[];
    for (final slot in affected) {
      final subjNorm = tkbCanonicalSubjectKey(slot.subject);
      final targetCampus = slot.campus.isNotEmpty
          ? slot.campus
          : (classById[slot.classId]?.campus ?? '');
      final busyNow = busyByTime[slot.timeKey] ?? const <String>{};

      final scored = <({int score, TkbSubstituteCandidate cand})>[];
      for (final t in teachers) {
        if (t.id == absentTeacherId || t.isPlaceholder) continue;
        if (busyNow.contains(t.id)) continue;

        // Kiểm tra quy tắc bận / chỉ dạy / SHCM của GV
        final rulesForT = teacherRules.where((r) => r.teacherId == t.id).toList();
        final onlyRules = rulesForT.where((r) => r.mode == 'only').toList();
        if (onlyRules.isNotEmpty) {
          final okOnly = onlyRules.any((r) =>
              (r.day == 0 || r.day == slot.day) &&
              (r.session == 'both' || r.session == slot.session) &&
              (r.periods.isEmpty || r.periods.contains(slot.period)));
          if (!okOnly) continue;
        }
        final blockedAvoid = rulesForT.any((r) =>
            r.mode == 'avoid' &&
            (r.day == 0 || r.day == slot.day) &&
            (r.session == 'both' || r.session == slot.session) &&
            (r.periods.isEmpty || r.periods.contains(slot.period)));
        if (blockedAvoid) continue;
        final blockedDept = constraints.deptMeetingRules.any((m) =>
            m.teacherIds.contains(t.id) &&
            m.day == slot.day &&
            m.session == slot.session &&
            (m.periods.isEmpty || m.periods.contains(slot.period)));
        if (blockedDept) continue;

        final sameMain = t.mainSubject.isNotEmpty &&
            tkbCanonicalSubjectKey(t.mainSubject) == subjNorm;
        final crossMatch = !sameMain &&
            t.crossSubjects.any((cs) => tkbCanonicalSubjectKey(cs) == subjNorm);
        final tCampuses =
            sessionCampusByTeacher['${t.id}|${slot.session}'] ?? const <String>{};
        final sameCampus = targetCampus.isNotEmpty && tCampuses.contains(targetCampus);
        final diffCampus = targetCampus.isNotEmpty &&
            tCampuses.isNotEmpty &&
            !tCampuses.contains(targetCampus);
        final dayLoad = dayLoadByTeacher[t.id] ?? 0;

        int score = 0;
        if (sameMain) {
          score += 100;
        } else if (crossMatch) {
          score += 60;
        }
        if (sameCampus) score += 20;
        if (diffCampus) score -= 35;
        score -= dayLoad * 3;

        final tags = <String>[];
        if (sameMain) {
          tags.add('Đúng chuyên môn');
        } else if (crossMatch) {
          tags.add('Kiêm nhiệm');
        } else if (t.mainSubject.isNotEmpty) {
          tags.add('Môn ${t.mainSubject}');
        }
        if (sameCampus) tags.add('Cùng điểm trường');
        if (diffCampus) tags.add('Khác điểm trường');
        tags.add('Đang dạy ${dayLoad}t ngày này');

        scored.add((
          score: score,
          cand: TkbSubstituteCandidate(
            teacherId: t.id,
            teacherName: tkbCleanTeacherName(t.name),
            mainSubject: t.mainSubject,
            isSameSubject: sameMain,
            isCrossSubject: crossMatch,
            isSameCampus: sameCampus,
            dayPeriods: dayLoad,
            reasonLabel: tags.join(' • '),
          ),
        ));
      }

      scored.sort((a, b) => b.score.compareTo(a.score));
      plans.add(TkbSubstituteSlotPlan(
        entry: slot,
        candidates: scored.take(6).map((e) => e.cand).toList(),
      ));
    }
    return plans;
  }

  static String formatSubstituteZaloText({
    required String absentTeacherName,
    required int day,
    required List<TkbSubstituteSlotPlan> plans,
  }) {
    final sb = StringBuffer();
    sb.writeln('📋 PHƯƠNG ÁN DẠY THAY — ${tkbDayLabel(day).toUpperCase()}');
    sb.writeln('👤 GV báo nghỉ: ${tkbCleanTeacherName(absentTeacherName)}');
    sb.writeln('');
    for (final p in plans) {
      final sess = p.entry.session == 'morning' ? 'Sáng' : 'Chiều';
      final top = p.candidates.isNotEmpty ? p.candidates.first : null;
      final suggest = top != null
          ? '→ Đề xuất: ${top.teacherName} (${top.reasonLabel})'
          : '→ Chưa có GV rảnh phù hợp';
      sb.writeln(
        '• $sess T${p.entry.period} • Lớp ${p.entry.className} (${p.entry.gridSubjectLabel}) $suggest',
      );
    }
    return sb.toString().trim();
  }

  // =========================================================================
  // SO SÁNH 2 ĐỢT TKB (DIFF)
  // =========================================================================

  static TkbBatchDiffResult compareBatches({
    required SavedTimetableBatch oldBatch,
    required List<TkbSlotEntry> newEntries,
    required String newBatchName,
    required List<TkbClassItem> classes,
    required List<TkbTeacherItem> teachers,
  }) {
    final classMap = <String, String>{
      for (final c in oldBatch.classes) c.id: c.name,
      for (final c in classes) c.id: c.name,
    };
    final teacherMap = <String, String>{
      for (final t in oldBatch.teachers) t.id: tkbCleanTeacherName(t.name),
      for (final t in teachers) t.id: tkbCleanTeacherName(t.name),
    };

    String slotOrderKey(String timeKey) {
      final parts = timeKey.split('|');
      if (parts.length != 3) return timeKey;
      final d = parts[0].padLeft(2, '0');
      final s = parts[1] == 'morning' ? '0' : '1';
      final p = parts[2].padLeft(2, '0');
      return '$d|$s|$p';
    }

    String prettySlot(String timeKey) {
      final parts = timeKey.split('|');
      if (parts.length != 3) return timeKey;
      final d = int.tryParse(parts[0]) ?? 2;
      final s = parts[1] == 'morning' ? 'Sáng' : 'Chiều';
      return '${tkbDayShort(d)} $s T${parts[2]}';
    }

    // 1. Diff theo Lớp
    final oldByClass = <String, Map<String, TkbSlotEntry>>{};
    for (final e in oldBatch.entries) {
      oldByClass.putIfAbsent(e.classId, () => {})[e.timeKey] = e;
      classMap.putIfAbsent(e.classId, () => e.className);
    }
    final newByClass = <String, Map<String, TkbSlotEntry>>{};
    for (final e in newEntries) {
      newByClass.putIfAbsent(e.classId, () => {})[e.timeKey] = e;
      classMap.putIfAbsent(e.classId, () => e.className);
    }

    final allClassIds = {...oldByClass.keys, ...newByClass.keys}.toList()
      ..sort((a, b) => (classMap[a] ?? a).compareTo(classMap[b] ?? b));
    final classDiffs = <TkbBatchDiffItem>[];
    for (final cid in allClassIds) {
      final mOld = oldByClass[cid] ?? const {};
      final mNew = newByClass[cid] ?? const {};
      final keys = {...mOld.keys, ...mNew.keys}.toList()
        ..sort((a, b) => slotOrderKey(a).compareTo(slotOrderKey(b)));
      final changes = <String>[];
      for (final tk in keys) {
        final eo = mOld[tk];
        final en = mNew[tk];
        final oTxt = eo == null
            ? 'Trống'
            : (eo.teacherName.isNotEmpty
                ? '${eo.gridSubjectLabel} (${tkbTeacherDisplayName(eo.teacherId, eo.teacherName, teachers)})'
                : eo.gridSubjectLabel);
        final nTxt = en == null
            ? 'Trống'
            : (en.teacherName.isNotEmpty
                ? '${en.gridSubjectLabel} (${tkbTeacherDisplayName(en.teacherId, en.teacherName, teachers)})'
                : en.gridSubjectLabel);
        if (oTxt != nTxt) {
          changes.add('${prettySlot(tk)}: $oTxt → $nTxt');
        }
      }
      if (changes.isNotEmpty) {
        classDiffs.add(TkbBatchDiffItem(
          id: cid,
          name: classMap[cid] ?? cid,
          changes: changes,
        ));
      }
    }

    // 2. Diff theo Giáo viên
    final oldByTeacher = <String, Map<String, TkbSlotEntry>>{};
    for (final e in oldBatch.entries) {
      if (e.teacherId.isEmpty) continue;
      oldByTeacher.putIfAbsent(e.teacherId, () => {})[e.timeKey] = e;
      teacherMap.putIfAbsent(e.teacherId, () => tkbCleanTeacherName(e.teacherName));
    }
    final newByTeacher = <String, Map<String, TkbSlotEntry>>{};
    for (final e in newEntries) {
      if (e.teacherId.isEmpty) continue;
      newByTeacher.putIfAbsent(e.teacherId, () => {})[e.timeKey] = e;
      teacherMap.putIfAbsent(e.teacherId, () => tkbCleanTeacherName(e.teacherName));
    }

    final allTeacherIds = {...oldByTeacher.keys, ...newByTeacher.keys}.toList()
      ..sort((a, b) => (teacherMap[a] ?? a).compareTo(teacherMap[b] ?? b));
    final teacherDiffs = <TkbBatchDiffItem>[];
    for (final tid in allTeacherIds) {
      final mOld = oldByTeacher[tid] ?? const {};
      final mNew = newByTeacher[tid] ?? const {};
      final keys = {...mOld.keys, ...mNew.keys}.toList()
        ..sort((a, b) => slotOrderKey(a).compareTo(slotOrderKey(b)));
      final changes = <String>[];
      for (final tk in keys) {
        final eo = mOld[tk];
        final en = mNew[tk];
        final oTxt = eo == null ? 'Trống' : '${eo.className} (${eo.gridSubjectLabel})';
        final nTxt = en == null ? 'Trống' : '${en.className} (${en.gridSubjectLabel})';
        if (oTxt != nTxt) {
          changes.add('${prettySlot(tk)}: $oTxt → $nTxt');
        }
      }
      if (changes.isNotEmpty) {
        teacherDiffs.add(TkbBatchDiffItem(
          id: tid,
          name: teacherMap[tid] ?? tid,
          changes: changes,
        ));
      }
    }

    // 3. Tạo thông báo Zalo tổng hợp ngắn gọn
    final sb = StringBuffer();
    sb.writeln('📢 THÔNG BÁO ĐIỀU CHỈNH THỜI KHÓA BIỂU');
    sb.writeln('🔄 So sánh: "${oldBatch.name}" → "$newBatchName"');
    if (classDiffs.isEmpty && teacherDiffs.isEmpty) {
      sb.writeln('✅ Không có thay đổi nào giữa 2 đợt TKB.');
    } else {
      sb.writeln(
        '📌 Có ${classDiffs.length} lớp và ${teacherDiffs.length} giáo viên có thay đổi tiết:',
      );
      if (classDiffs.isNotEmpty) {
        sb.writeln('');
        sb.writeln('🏫 CÁC LỚP THAY ĐỔI:');
        for (final cd in classDiffs) {
          sb.writeln('▸ Lớp ${cd.name} (${cd.changes.length} tiết):');
          for (final ch in cd.changes) {
            sb.writeln('  • $ch');
          }
        }
      }
      if (teacherDiffs.isNotEmpty) {
        sb.writeln('');
        sb.writeln('👩‍🏫 GIÁO VIÊN THAY ĐỔI:');
        for (final td in teacherDiffs) {
          sb.writeln('▸ ${td.name} (${td.changes.length} tiết):');
          for (final ch in td.changes) {
            sb.writeln('  • $ch');
          }
        }
      }
    }

    return TkbBatchDiffResult(
      oldBatchName: oldBatch.name,
      newBatchName: newBatchName,
      classDiffs: classDiffs,
      teacherDiffs: teacherDiffs,
      zaloSummaryText: sb.toString().trim(),
    );
  }

  // =========================================================================
  // TỰ NHẶT BGH, TỔ TRƯỞNG, TỔ PHÓ TỪ DỮ LIỆU VNEDU & PCCM
  // =========================================================================

  static ({
    List<TkbTeacherItem> updatedTeachers,
    List<String> managerIds,
    int bghCount,
    int headCount,
    int deputyCount,
  }) autoDetectSchoolRoles({
    required List<TkbTeacherItem> teachers,
    required List<TkbClassItem> classes,
    required List<TkbAssignment> assignments,
    required List<String> existingManagerIds,
    String activeTerm = 'hk1',
  }) {
    final loadByTeacher = <String, int>{};
    for (final a in assignments) {
      if (a.teacherId.isEmpty) continue;
      final p = a.effectivePeriodsForTerm(activeTerm);
      if (p <= 0) continue;
      final cnt = a.resolveClasses(classes).length;
      loadByTeacher[a.teacherId] = (loadByTeacher[a.teacherId] ?? 0) + p * cnt;
    }

    final managerSet = Set<String>.from(existingManagerIds);
    int bghCnt = 0;
    int headCnt = 0;
    int depCnt = 0;

    final updated = teachers.map((t) {
      if (t.isPlaceholder) return t;
      String role = t.schoolRole;

      // 1. Nếu đã có chức vụ từ vnEdu hoặc đã chọn tay -> giữ nguyên
      if (role.isEmpty) {
        final raw = '${t.name} ${t.department}'.toLowerCase();
        if (raw.contains('phó hiệu trưởng') || raw.contains(' pht')) {
          role = 'vice_principal';
        } else if (raw.contains('hiệu trưởng') || raw.contains(' ht ')) {
          role = 'principal';
        } else if (raw.contains('tổ trưởng')) {
          role = 'dept_head';
        } else if (raw.contains('tổ phó')) {
          role = 'dept_deputy';
        }
      }

      // 2. Suy luận dự phòng từ số tiết PCCM & định mức (nếu vnEdu không trả chức vụ):
      // Hiệu trưởng dạy 2t/tuần, Phó HT dạy 4t/tuần (Điều 8 TT 99/2026)
      if (role.isEmpty) {
        final load = loadByTeacher[t.id] ?? 0;
        if (t.standardPeriodsPerWeek == 2 || (load > 0 && load <= 2)) {
          role = 'principal';
        } else if (t.standardPeriodsPerWeek == 4 || (load >= 3 && load <= 4)) {
          role = 'vice_principal';
        }
      }

      if (role == 'principal' || role == 'vice_principal') {
        managerSet.add(t.id);
        bghCnt++;
      } else if (role == 'dept_head') {
        headCnt++;
      } else if (role == 'dept_deputy') {
        depCnt++;
      }

      return role != t.schoolRole ? t.copyWith(schoolRole: role) : t;
    }).toList();

    return (
      updatedTeachers: updated,
      managerIds: managerSet.toList(),
      bghCount: bghCnt,
      headCount: headCnt,
      deputyCount: depCnt,
    );
  }

  /// Tìm nhiều phương án TKB cho Ban Giám hiệu lựa chọn:
  /// - Nếu có nhiều phương án ĐẠT ĐỦ 100% ràng buộc & điều kiện -> trả về TẤT CẢ các phương án đạt chuẩn (khác nhau).
  /// - Nếu KHÔNG có phương án nào thỏa mãn 100% -> sinh các phương án tối ưu nhất theo từng nhóm ràng buộc bị thiếu
  ///   và ghi rõ từng phương án đang thiếu ràng buộc nào để BGH dễ cân nhắc.
  /// Chạy song song đa nhân (3 Isolate đồng thời) cho bộ giải offline:
  /// Tìm nghiệm 100% ràng buộc nhanh gấp 3 lần mà vẫn mượt hoàn toàn trên điện thoại.
  static Future<List<TkbCandidateOption>> solveMultipleCandidatesParallel(
    TkbIsolateSolveRequest req,
  ) async {
    try {
      final futures = <Future<List<TkbCandidateOption>>>[
        for (int w = 0; w < 3; w++)
          Isolate.run(
            () => solveMultipleCandidates(
              classes: req.classes,
              teachers: req.teachers,
              assignments: req.assignments,
              slotConfig: req.slotConfig,
              constraints: req.constraints,
              teacherRules: req.teacherRules,
              resourceRules: req.resourceRules,
              gradeCurricula: req.gradeCurricula,
              lockedEntries: req.lockedEntries,
              activeTerm: req.activeTerm,
              baseSeedOffset: w * 13,
              maxStrictSeeds: 2,
            ),
          ),
      ];
      final batches = await Future.wait(futures);
      final all = <TkbCandidateOption>[];
      for (final b in batches) {
        all.addAll(b);
      }
      if (all.isEmpty) return runTimetableSolveInIsolate(req);

      String candSig(TkbCandidateOption c) {
        final sorted = c.result.entries
            .map((e) => '${e.classId}|${e.timeKey}|${e.subject}|${e.teacherId}')
            .toList()
          ..sort();
        return sorted.join(';');
      }

      // Ưu tiên tuyệt đối các phương án đạt 100% ràng buộc
      final fullList = <TkbCandidateOption>[];
      final seenFull = <String>{};
      for (final c in all) {
        if (c.isFullySatisfied && seenFull.add(candSig(c))) {
          fullList.add(c);
        }
      }
      if (fullList.isNotEmpty) {
        fullList.sort((a, b) {
          final cs = b.result.score.compareTo(a.result.score);
          if (cs != 0) return cs;
          final cg = a.teacherGapCount.compareTo(b.teacherGapCount);
          if (cg != 0) return cg;
          return b.heavyMorningPercent.compareTo(a.heavyMorningPercent);
        });
        final top = fullList.take(4).toList();
        return [
          for (int i = 0; i < top.length; i++)
            TkbCandidateOption(
              id: 'par_full_$i',
              title: 'Phương án ${i + 1} (Đạt đủ 100% ràng buộc)',
              shortLabel: 'PA ${i + 1} • Đủ 100%',
              subtitle: top[i].subtitle,
              result: top[i].result,
              teacherDaysOffCount: top[i].teacherDaysOffCount,
              totalRealTeachers: top[i].totalRealTeachers,
              teacherGapCount: top[i].teacherGapCount,
              heavyMorningPercent: top[i].heavyMorningPercent,
              isFullySatisfied: true,
              missingConstraints: const [],
            ),
        ];
      }

      // Nếu chưa có PA 100%, gộp và chọn top 4 phương án ít thiếu ràng buộc nhất & điểm cao nhất
      final dedup = <TkbCandidateOption>[];
      final seen = <String>{};
      all.sort((a, b) {
        final cp = b.result.placedPeriods.compareTo(a.result.placedPeriods);
        if (cp != 0) return cp;
        final cm = a.missingConstraints.length.compareTo(b.missingConstraints.length);
        if (cm != 0) return cm;
        final cr = a.result.relaxedCount.compareTo(b.result.relaxedCount);
        if (cr != 0) return cr;
        final cs = b.result.score.compareTo(a.result.score);
        if (cs != 0) return cs;
        return a.teacherGapCount.compareTo(b.teacherGapCount);
      });
      for (final c in all) {
        if (seen.add(candSig(c))) {
          dedup.add(c);
          if (dedup.length >= 4) break;
        }
      }
      return dedup.isNotEmpty ? dedup : batches.first;
    } catch (_) {
      return runTimetableSolveInIsolate(req);
    }
  }

  static List<TkbCandidateOption> solveMultipleCandidates({
    required List<TkbClassItem> classes,
    required List<TkbTeacherItem> teachers,
    required List<TkbAssignment> assignments,
    required TkbSlotConfig slotConfig,
    required TkbConstraintConfig constraints,
    required List<TkbTeacherRule> teacherRules,
    required List<TkbSharedResourceRule> resourceRules,
    List<TkbGradeCurriculumRule> gradeCurricula = const [],
    List<TkbSlotEntry> lockedEntries = const [],
    String activeTerm = 'hk1',
    int baseSeedOffset = 0,
    int maxStrictSeeds = 4,
  }) {
    final activeDays = <int>[];
    for (int d = 2; d <= 7; d++) {
      final sp = slotConfig.daySpec(d);
      if (sp.morningPeriods > 0 || sp.afternoonPeriods > 0) {
        activeDays.add(d);
      }
    }
    final realTeacherIds = teachers
        .where((t) => !t.isPlaceholder && t.id.isNotEmpty)
        .map((t) => t.id)
        .toSet();
    final bghIds = <String>{
      ...constraints.managerTeacherIds,
      ...teachers.where((t) => t.isBghRole).map((t) => t.id),
    };

    String scheduleSignature(TimetableSolveResult res) {
      final sigParts = res.entries
          .map((e) =>
              '${e.classId}|${e.day}|${e.session}|${e.period}|${e.subject}|${e.teacherId}')
          .toList()
        ..sort();
      return sigParts.join(';');
    }

    TkbCandidateOption evaluateCandidate({
      required String id,
      required String title,
      required String shortLabel,
      required String subtitle,
      required TimetableSolveResult res,
    }) {
      final teachDaysByTeacher = <String, Set<int>>{};
      final periodsByTeacherSession = <String, List<int>>{};
      int heavyTotal = 0;
      int heavyMorningGold = 0;
      int bghFirstLastCount = 0;

      for (final e in res.entries) {
        if (!e.isFixed &&
            e.teacherId.isNotEmpty &&
            realTeacherIds.contains(e.teacherId)) {
          teachDaysByTeacher.putIfAbsent(e.teacherId, () => <int>{}).add(e.day);
          periodsByTeacherSession
              .putIfAbsent('${e.teacherId}|${e.day}|${e.session}', () => <int>[])
              .add(e.period);
          if (constraints.avoidFirstLastForManagers &&
              bghIds.contains(e.teacherId)) {
            final sp = slotConfig.daySpec(e.day);
            final maxP = e.session == 'morning'
                ? sp.morningPeriods
                : sp.afternoonPeriods;
            if (e.period == 1 || (maxP > 0 && e.period == maxP)) {
              bghFirstLastCount++;
            }
          }
        }
        if (!e.isFixed && tkbIsHeavySubject(e.subject)) {
          heavyTotal++;
          if (e.session == 'morning' && e.period <= 3) {
            heavyMorningGold++;
          }
        }
      }

      int daysOffCount = 0;
      int priorityNoDayOff = 0;
      final activeTeachers = teachDaysByTeacher.keys.length;
      for (final tid in teachDaysByTeacher.keys) {
        final hasOff = teachDaysByTeacher[tid]!.length < activeDays.length;
        if (hasOff) {
          daysOffCount++;
        } else if (constraints.priorityDayOffTeacherIds.contains(tid)) {
          priorityNoDayOff++;
        }
      }

      int gapCount = 0;
      for (final plist in periodsByTeacherSession.values) {
        if (plist.length < 2) continue;
        plist.sort();
        for (int i = 1; i < plist.length; i++) {
          final diff = plist[i] - plist[i - 1] - 1;
          if (diff > 0) gapCount += diff;
        }
      }

      final heavyPct = heavyTotal == 0
          ? 100
          : ((heavyMorningGold * 100) / heavyTotal).round();

      // Kiểm tra chính xác các ràng buộc bị thiếu so với yêu cầu gốc của người dùng
      final missing = <String>[];
      final unplaced = res.totalRequestedPeriods - res.placedPeriods;
      if (unplaced > 0) {
        missing.add('Chưa xếp được $unplaced/${res.totalRequestedPeriods} tiết');
      }
      if (res.relaxedCount > 0) {
        missing.add('Phải nới ${res.relaxedCount} tiết ràng buộc cứng');
      }
      if (constraints.preferTeacherDayOff && activeTeachers > 0) {
        if (priorityNoDayOff > 0) {
          missing.add('$priorityNoDayOff GV ưu tiên chưa có ngày nghỉ trọn vẹn');
        } else if (daysOffCount < activeTeachers) {
          missing.add(
              'Còn ${activeTeachers - daysOffCount}/$activeTeachers GV chưa có ngày nghỉ trọn vẹn');
        }
      }
      if (constraints.minimizeTeacherGaps && gapCount > 0) {
        missing.add('Còn $gapCount tiết trống giữa buổi của GV');
      }
      if (constraints.avoidFirstLastForManagers && bghFirstLastCount > 0) {
        missing.add('BGH còn $bghFirstLastCount tiết ở Tiết 1 hoặc Tiết cuối');
      }
      if (constraints.preferMorningForHeavySubjects &&
          heavyTotal > 0 &&
          heavyPct < 70) {
        missing.add('Môn nặng vào giờ vàng T1–T3 sáng chỉ đạt $heavyPct%');
      }
      for (final w in res.warnings) {
        final cleanW = w.trim();
        if (cleanW.isEmpty) continue;
        if (missing.length < 5 && !missing.any((m) => m == cleanW)) {
          // Chỉ đưa thêm các cảnh báo thực sự quan trọng chưa trùng lặp
          if (cleanW.contains('Đã nới ràng buộc') ||
              cleanW.contains('không xếp') ||
              cleanW.contains('thiếu') ||
              cleanW.contains('vi phạm') ||
              cleanW.contains('trùng')) {
            missing.add(cleanW);
          }
        }
      }

      final isFull =
          missing.isEmpty && unplaced <= 0 && res.relaxedCount == 0;

      return TkbCandidateOption(
        id: id,
        title: title,
        shortLabel: shortLabel,
        subtitle: subtitle,
        result: res,
        teacherDaysOffCount: daysOffCount,
        totalRealTeachers: activeTeachers,
        teacherGapCount: gapCount,
        heavyMorningPercent: heavyPct,
        isFullySatisfied: isFull,
        missingConstraints: missing,
      );
    }

    // BƯỚC 1: Tìm các phương án ĐẠT ĐỦ 100% ràng buộc gốc (có giới hạn thời gian chống treo)
    final sw = Stopwatch()..start();
    final fullSolutions = <TkbCandidateOption>[];
    final seenFullSigs = <String>{};
    TkbCandidateOption? bestStrictFallback;

    for (int seed = 0; seed < maxStrictSeeds; seed++) {
      if (seed > 0 && (fullSolutions.length >= 3 || sw.elapsedMilliseconds > 2800)) {
        break;
      }
      final res = solve(
        classes: classes,
        teachers: teachers,
        assignments: assignments,
        slotConfig: slotConfig,
        constraints: constraints,
        teacherRules: teacherRules,
        resourceRules: resourceRules,
        gradeCurricula: gradeCurricula,
        lockedEntries: lockedEntries,
        activeTerm: activeTerm,
        attempts: seed == 0 ? 10 : 6,
        seedOffset: baseSeedOffset + seed,
      );
      final sig = scheduleSignature(res);
      final cand = evaluateCandidate(
        id: 'strict_$seed',
        title: 'Phương án ${fullSolutions.length + 1} (Đủ 100% ràng buộc)',
        shortLabel: 'PA ${fullSolutions.length + 1} • Đủ 100%',
        subtitle: 'Thỏa mãn đầy đủ toàn bộ ràng buộc & điều kiện đã thiết lập',
        res: res,
      );
      if (cand.isFullySatisfied) {
        if (seenFullSigs.add(sig)) {
          fullSolutions.add(cand);
        }
      } else {
        if (bestStrictFallback == null ||
            cand.result.placedPeriods >
                bestStrictFallback.result.placedPeriods ||
            (cand.result.placedPeriods ==
                    bestStrictFallback.result.placedPeriods &&
                cand.missingConstraints.length <
                    bestStrictFallback.missingConstraints.length) ||
            (cand.result.placedPeriods ==
                    bestStrictFallback.result.placedPeriods &&
                cand.missingConstraints.length ==
                    bestStrictFallback.missingConstraints.length &&
                cand.result.score > bestStrictFallback.result.score)) {
          bestStrictFallback = cand;
        }
      }
    }

    // NHÁNH 1: Nếu có ít nhất 1 phương án đạt đủ 100% ràng buộc -> trả về TẤT CẢ các phương án đạt chuẩn
    if (fullSolutions.isNotEmpty) {
      fullSolutions.sort((a, b) {
        final cs = b.result.score.compareTo(a.result.score);
        if (cs != 0) return cs;
        return b.heavyMorningPercent.compareTo(a.heavyMorningPercent);
      });
      return [
        for (int i = 0; i < fullSolutions.length; i++)
          TkbCandidateOption(
            id: fullSolutions[i].id,
            title: 'Phương án ${i + 1} (Đạt đủ 100% ràng buộc)',
            shortLabel: 'PA ${i + 1} • Đủ 100%',
            subtitle:
                'Ngày nghỉ: ${fullSolutions[i].teacherDaysOffCount}/${fullSolutions[i].totalRealTeachers} GV • Tiết trống: ${fullSolutions[i].teacherGapCount} • Giờ vàng: ${fullSolutions[i].heavyMorningPercent}%',
            result: fullSolutions[i].result,
            teacherDaysOffCount: fullSolutions[i].teacherDaysOffCount,
            totalRealTeachers: fullSolutions[i].totalRealTeachers,
            teacherGapCount: fullSolutions[i].teacherGapCount,
            heavyMorningPercent: fullSolutions[i].heavyMorningPercent,
            isFullySatisfied: true,
            missingConstraints: const [],
          ),
      ];
    }

    // NHÁNH 2: Không có phương án nào thỏa mãn 100% -> đưa ra vài phương án tối ưu nhất
    // cho từng nhóm ràng buộc bị thiếu & chỉ rõ mỗi phương án thiếu ràng buộc gì
    final relaxedVariants = <({
      String id,
      String title,
      String shortLabel,
      String subtitle,
      TkbConstraintConfig cfg,
      int seed,
    })>[
      (
        id: 'tradeoff_teacher',
        title: 'Phương án Ưu tiên Giáo viên',
        shortLabel: 'Ưu tiên GV',
        subtitle:
            'Tối ưu ngày nghỉ, gom buổi & giảm tiết trống GV (chấp nhận nới giờ vàng HS)',
        cfg: constraints.copyWith(
          compactTeacherSessions: true,
          preferTeacherDayOff: true,
          minimizeTeacherGaps: true,
          preferMorningForHeavySubjects: false,
          balanceClassDailyLoad: false,
        ),
        seed: 11,
      ),
      (
        id: 'tradeoff_student',
        title: 'Phương án Ưu tiên Học sinh & Sư phạm',
        shortLabel: 'Ưu tiên HS',
        subtitle:
            'Tối ưu giờ vàng T1–T3 sáng & rải đều môn (chấp nhận nới gom buổi / ngày nghỉ GV)',
        cfg: constraints.copyWith(
          preferMorningForHeavySubjects: true,
          avoidHeavyConsecutiveForClass: true,
          balanceClassDailyLoad: true,
          spreadSubjectAcrossWeek: true,
          compactTeacherSessions: false,
          preferTeacherDayOff: false,
        ),
        seed: 22,
      ),
      (
        id: 'tradeoff_max_periods',
        title: 'Phương án Tối đa số tiết (Nới tiết trống & BGH)',
        shortLabel: 'Tối đa tiết',
        subtitle:
            'Ưu tiên xếp đủ 100% số tiết (chấp nhận nới tiết trống GV & Tiết 1/cuối BGH)',
        cfg: constraints.copyWith(
          minimizeTeacherGaps: false,
          avoidFirstLastForManagers: false,
          compactTeacherSessions: false,
        ),
        seed: 33,
      ),
    ];

    final out = <TkbCandidateOption>[];
    final seenSigs = <String>{};
    if (bestStrictFallback != null) {
      seenSigs.add(scheduleSignature(bestStrictFallback.result));
      out.add(TkbCandidateOption(
        id: 'balanced_best',
        title: 'Phương án Cân bằng (Giữ tối đa ràng buộc gốc)',
        shortLabel: 'PA 1 • Cân bằng',
        subtitle: 'Giữ toàn bộ tiêu chí gốc, tối ưu điểm tổng thể cao nhất',
        result: bestStrictFallback.result,
        teacherDaysOffCount: bestStrictFallback.teacherDaysOffCount,
        totalRealTeachers: bestStrictFallback.totalRealTeachers,
        teacherGapCount: bestStrictFallback.teacherGapCount,
        heavyMorningPercent: bestStrictFallback.heavyMorningPercent,
        isFullySatisfied: bestStrictFallback.isFullySatisfied,
        missingConstraints: bestStrictFallback.missingConstraints,
      ));
    }

    for (final v in relaxedVariants) {
      if (out.isNotEmpty && sw.elapsedMilliseconds > 3600) break;
      final res = solve(
        classes: classes,
        teachers: teachers,
        assignments: assignments,
        slotConfig: slotConfig,
        constraints: v.cfg,
        teacherRules: teacherRules,
        resourceRules: resourceRules,
        gradeCurricula: gradeCurricula,
        lockedEntries: lockedEntries,
        activeTerm: activeTerm,
        attempts: 4,
        seedOffset: v.seed,
      );
      final sig = scheduleSignature(res);
      if (!seenSigs.add(sig)) continue;
      final idxLabel = out.length + 1;
      out.add(evaluateCandidate(
        id: v.id,
        title: 'PA $idxLabel • ${v.title}',
        shortLabel: 'PA $idxLabel • ${v.shortLabel}',
        subtitle: v.subtitle,
        res: res,
      ));
    }

    out.sort((a, b) {
      final cp = b.result.placedPeriods.compareTo(a.result.placedPeriods);
      if (cp != 0) return cp;
      final cm = a.missingConstraints.length.compareTo(b.missingConstraints.length);
      if (cm != 0) return cm;
      return b.result.score.compareTo(a.result.score);
    });
    return out;
  }

  /// Bộ ước lượng khả thi & không gian nghiệm tức thì (<15ms) cho Tab Thiết lập:
  /// - Kiểm tra toàn bộ ràng buộc cứng/mềm (khung giờ, khóa cứng buổi học, quy tắc GV,
  ///   giới hạn tiết/ngày, ngày nghỉ GV, BGH, thai sản, phòng bộ môn/nhóm GV, SHCM).
  /// - Ước lượng khoảng số cách xếp thỏa mãn (log10 không gian nghiệm sau lan truyền miền).
  /// - Nếu không thỏa mãn 100%, chỉ ra chính xác ảnh hưởng tối thiểu cần nới lỏng.
  static TkbSetupFeasibilityReport estimateSetupFeasibility({
    required List<TkbClassItem> classes,
    required List<TkbTeacherItem> teachers,
    required List<TkbAssignment> assignments,
    required TkbSlotConfig slotConfig,
    required TkbConstraintConfig constraints,
    required List<TkbTeacherRule> teacherRules,
    required List<TkbSharedResourceRule> resourceRules,
    required String activeTerm,
  }) {
    final impacts = <TkbMinimalImpactItem>[];
    if (classes.isEmpty || assignments.isEmpty) {
      return const TkbSetupFeasibilityReport(
        status: 'empty',
        headline: 'Chưa có dữ liệu Lớp / PCCM để dự báo',
        estimatedSolutionsLabel: '—',
        log10Solutions: 0,
        totalRequiredPeriods: 0,
        totalFrameSlots: 0,
        hardDeficitPeriods: 0,
        softRelaxPeriods: 0,
        impacts: [],
      );
    }

    final classById = {for (final c in classes) c.id: c};
    final teacherById = {for (final t in teachers) t.id: t};
    final classSlotsMap = <String, List<_TimeSlot>>{
      for (final c in classes) c.id: _slotsForClass(c, slotConfig),
    };

    // Tập khung giờ toàn trường (theo timeKey)
    final allSchoolSlots = <String, _TimeSlot>{};
    for (final list in classSlotsMap.values) {
      for (final s in list) {
        allSchoolSlots[s.key] = s;
      }
    }

    bool matchesTeacherRule(TkbTeacherRule r, _TimeSlot s) {
      if (r.day != 0 && r.day != s.day) return false;
      if (r.session != 'both' && r.session != s.session) return false;
      if (r.periods.isNotEmpty && !r.periods.contains(s.period)) return false;
      return true;
    }

    bool isSlotAllowedByTeacherRules(String teacherId, _TimeSlot s) {
      if (teacherId.isEmpty) return true;
      final rules = teacherRules.where((r) => r.teacherId == teacherId).toList();
      if (rules.isEmpty) return true;
      final onlyRules = rules.where((r) => r.mode == 'only').toList();
      if (onlyRules.isNotEmpty &&
          !onlyRules.any((r) => matchesTeacherRule(r, s))) {
        return false;
      }
      for (final r in rules) {
        if (r.mode == 'avoid' && matchesTeacherRule(r, s)) return false;
      }
      return true;
    }

    bool isFixedChaoCoOrShl(_TimeSlot s) {
      if (slotConfig.enableChaoCo &&
          s.day == slotConfig.chaoCoDay &&
          s.session == slotConfig.chaoCoSession &&
          s.period == slotConfig.chaoCoPeriod) {
        return true;
      }
      if (slotConfig.enableShl &&
          s.day == slotConfig.shlDay &&
          s.session == slotConfig.shlSession &&
          s.period == slotConfig.shlPeriod) {
        return true;
      }
      return false;
    }

    // Gom PCCM hiệu lực theo lớp & theo GV
    final classReqPeriods = <String, int>{for (final c in classes) c.id: 0};
    final classSubjectPeriods = <String, Map<String, int>>{
      for (final c in classes) c.id: <String, int>{},
    };
    final teacherReqPeriods = <String, int>{};
    final teacherClassIds = <String, Set<String>>{};
    final subjectTotalSchoolPeriods = <String, int>{};

    // Tính trước tiết cố định Chào cờ & SHL cho mỗi lớp
    for (final c in classes) {
      final slots = classSlotsMap[c.id] ?? const <_TimeSlot>[];
      int fixedCount = 0;
      for (final s in slots) {
        if (isFixedChaoCoOrShl(s)) fixedCount++;
      }
      classReqPeriods[c.id] = fixedCount;
    }

    for (final a in assignments) {
      if (_isRedundantFixedPccm(a, slotConfig)) continue;
      final p = a.effectivePeriodsForTerm(activeTerm);
      if (p <= 0) continue;
      final targets = a.resolveClasses(classes);
      final canonSub = tkbCanonicalSubjectKey(a.subject);
      for (final c in targets) {
        classReqPeriods[c.id] = (classReqPeriods[c.id] ?? 0) + p;
        final subMap = classSubjectPeriods[c.id]!;
        final sKey = tkbCurriculumItemKey(a.subject, a.subSubject);
        subMap[sKey] = (subMap[sKey] ?? 0) + p;
        if (canonSub.isNotEmpty) {
          subjectTotalSchoolPeriods[canonSub] =
              (subjectTotalSchoolPeriods[canonSub] ?? 0) + p;
        }
        if (a.teacherId.isNotEmpty) {
          teacherReqPeriods[a.teacherId] =
              (teacherReqPeriods[a.teacherId] ?? 0) + p;
          teacherClassIds
              .putIfAbsent(a.teacherId, () => <String>{})
              .add(c.id);
        }
      }
    }

    int totalRequired = 0;
    int totalFrame = 0;
    int hardDeficit = 0;
    int softRelax = 0;

    // 1. Kiểm tra sức chứa khung & buổi khóa cứng theo từng lớp
    int lockedShortfallClasses = 0;
    int lockedShortfallTotal = 0;
    int classOverflowClasses = 0;
    int classOverflowTotal = 0;

    for (final c in classes) {
      final slots = classSlotsMap[c.id] ?? const <_TimeSlot>[];
      final req = classReqPeriods[c.id] ?? 0;
      totalRequired += req;
      totalFrame += slots.length;

      if (req > slots.length) {
        final diff = req - slots.length;
        classOverflowClasses++;
        classOverflowTotal += diff;
        hardDeficit += diff;
      }

      if (slotConfig.lockedSessionCount > 0) {
        final lockedCap = slots
            .where((s) => slotConfig.isSessionLocked(s.day, s.session))
            .length;
        if (req < lockedCap) {
          final diff = lockedCap - req;
          lockedShortfallClasses++;
          lockedShortfallTotal += diff;
          softRelax += diff;
        }
      }

      // Kiểm tra trần môn/ngày cứng (hardCapSameSubjectPerDay)
      if (constraints.hardCapSameSubjectPerDay &&
          constraints.maxSameSubjectPerDay > 0) {
        final teachingDays = slots.map((s) => s.day).toSet().length;
        final capPerSub = teachingDays * constraints.maxSameSubjectPerDay;
        for (final kv in (classSubjectPeriods[c.id] ?? const <String, int>{}).entries) {
          if (kv.value > capPerSub) {
            final diff = kv.value - capPerSub;
            hardDeficit += diff;
            impacts.add(TkbMinimalImpactItem(
              severity: 'hard',
              title: 'Lớp ${c.name} vượt trần môn/ngày',
              detail:
                  'Môn ${kv.key} có ${kv.value}t > tối đa ${capPerSub}t ($teachingDays ngày × ${constraints.maxSameSubjectPerDay}t). Tối thiểu phải nới trần môn/ngày hoặc tăng số ngày học.',
              affectedPeriods: diff,
            ));
          }
        }
      }
    }

    if (classOverflowClasses > 0) {
      impacts.add(TkbMinimalImpactItem(
        severity: 'hard',
        title: '$classOverflowClasses lớp thừa tiết so với khung giờ',
        detail:
            'Thiếu tối thiểu $classOverflowTotal ô tiết trong khung tuần. Cần mở thêm tiết ở mục Khung Ngày & Tiết học.',
        affectedPeriods: classOverflowTotal,
      ));
    }
    if (lockedShortfallClasses > 0) {
      impacts.add(TkbMinimalImpactItem(
        severity: 'soft',
        title: '$lockedShortfallClasses lớp ít tiết hơn tổng buổi khóa cứng',
        detail:
            'Tổng buổi khóa cứng đang lớn hơn số tiết PCCM ($lockedShortfallTotal tiết trống bắt buộc rơi vào buổi khóa). Nên bỏ khóa thêm 1 buổi hoặc giảm tiết buổi khóa.',
        affectedPeriods: lockedShortfallTotal,
      ));
    }

    // 2. Kiểm tra sức chứa & ràng buộc từng GV (Pigeonhole + Quy tắc GV + Ngày nghỉ + BGH + Thai sản)
    final teacherLoadRatio = <String, double>{};
    int dayOffTightTeachers = 0;
    int dayOffTightTotal = 0;
    int bghEdgeTightCount = 0;
    int bghEdgeTightTotal = 0;

    for (final entry in teacherReqPeriods.entries) {
      final tid = entry.key;
      final req = entry.value;
      final t = teacherById[tid];
      final tName = t?.name ?? tid;
      final clsIds = teacherClassIds[tid] ?? const <String>{};

      // Tập slot hợp lệ thực tế (giao của các lớp GV dạy, trừ Chào cờ/SHL cố định & quy tắc GV)
      final strictSlots = <String, _TimeSlot>{};
      for (final cid in clsIds) {
        for (final s in (classSlotsMap[cid] ?? const <_TimeSlot>[])) {
          if (isFixedChaoCoOrShl(s)) continue;
          if (!isSlotAllowedByTeacherRules(tid, s)) continue;
          strictSlots[s.key] = s;
        }
      }

      // Áp dụng giới hạn tối đa tiết/ngày của GV
      final maxPerDay = constraints.defaultMaxPeriodsPerDay > 0
          ? constraints.defaultMaxPeriodsPerDay
          : 10;
      final slotsByDay = <int, List<_TimeSlot>>{};
      for (final s in strictSlots.values) {
        slotsByDay.putIfAbsent(s.day, () => <_TimeSlot>[]).add(s);
      }
      int strictCap = 0;
      final dayCaps = <int>[];
      for (final list in slotsByDay.values) {
        final dc = min(list.length, maxPerDay);
        strictCap += dc;
        dayCaps.add(dc);
      }

      if (req > strictCap) {
        final diff = req - strictCap;
        hardDeficit += diff;
        impacts.add(TkbMinimalImpactItem(
          severity: 'hard',
          title: 'GV $tName không đủ khung giờ dạy',
          detail:
              'Phân công ${req}t nhưng khung hợp lệ chỉ còn ${strictCap}t (sau quy tắc GV & trần $maxPerDay t/ngày). Tối thiểu phải nới $diff tiết.',
          affectedPeriods: diff,
        ));
      }

      teacherLoadRatio[tid] = strictCap > 0 ? (req / strictCap).clamp(0.0, 1.5) : 1.5;

      // Kiểm tra ngày nghỉ trọn vẹn cho GV (nếu bật)
      final wantsDayOff = constraints.preferTeacherDayOff ||
          constraints.priorityDayOffTeacherIds.contains(tid);
      if (wantsDayOff && dayCaps.length >= 2) {
        dayCaps.sort();
        // Bỏ 1 ngày có ít tiết nhất để xem có giữ được 1 ngày nghỉ trọn vẹn không
        final capWithDayOff = strictCap - dayCaps.first;
        if (req > capWithDayOff) {
          dayOffTightTeachers++;
          dayOffTightTotal += (req - capWithDayOff);
          softRelax += (req - capWithDayOff);
        }
      }

      // Kiểm tra tránh T1/T cuối cho BGH & thai sản
      final isBgh = constraints.avoidFirstLastForManagers &&
          constraints.managerTeacherIds.contains(tid);
      final isCare = constraints.priorityCareTeacherIds.contains(tid);
      if (isBgh || isCare) {
        int innerCap = 0;
        for (final list in slotsByDay.values) {
          int okInDay = 0;
          for (final s in list) {
            final isEdge = isBgh
                ? (s.period == 1 || s.period == s.maxPeriodInSession)
                : ((s.session == 'morning' && s.period == 1) ||
                    (s.session == 'afternoon' &&
                        s.period == s.maxPeriodInSession));
            if (!isEdge) okInDay++;
          }
          innerCap += min(okInDay, maxPerDay);
        }
        if (req > innerCap) {
          bghEdgeTightCount++;
          bghEdgeTightTotal += (req - innerCap);
          softRelax += (req - innerCap);
        }
      }
    }

    if (dayOffTightTeachers > 0) {
      impacts.add(TkbMinimalImpactItem(
        severity: 'soft',
        title: '$dayOffTightTeachers GV khó giữ 1 ngày nghỉ trọn vẹn',
        detail:
            'Số tiết phân công vượt sức chứa khi chừa 1 ngày nghỉ ($dayOffTightTotal tiết). Ảnh hưởng tối thiểu: nhóm GV này phải dạy đủ ngày trong tuần.',
        affectedPeriods: dayOffTightTotal,
      ));
    }
    if (bghEdgeTightCount > 0) {
      impacts.add(TkbMinimalImpactItem(
        severity: 'soft',
        title: '$bghEdgeTightCount GV (BGH/ưu tiên) không đủ tiết giữa buổi',
        detail:
            'Tối thiểu $bghEdgeTightTotal tiết buộc phải chạm Tiết 1 hoặc Tiết cuối buổi.',
        affectedPeriods: bghEdgeTightTotal,
      ));
    }

    // 3. Kiểm tra tài nguyên dùng chung (phòng bộ môn / sân thể dục / nhóm GV)
    final activeSchoolSlotCount =
        allSchoolSlots.values.where((s) => !isFixedChaoCoOrShl(s)).length;
    for (final rr in resourceRules) {
      if (rr.maxConcurrent <= 0) continue;
      if (rr.type == 'subject' && rr.subjects.isNotEmpty) {
        int needed = 0;
        for (final sub in rr.subjects) {
          needed += subjectTotalSchoolPeriods[tkbCanonicalSubjectKey(sub)] ?? 0;
        }
        int validSlotsForRule = activeSchoolSlotCount;
        // Nếu có môn Thể dục/GDQP và bật tránh tiết nóng thì trừ tiết 5 sáng & tiết 1 chiều
        final isPeRule = rr.subjects.any((s) {
          final k = tkbCanonicalSubjectKey(s);
          return k == 'gdtc' || k == 'gdqp';
        });
        if (isPeRule && constraints.peAvoidHotPeriods) {
          validSlotsForRule = allSchoolSlots.values
              .where((s) =>
                  !isFixedChaoCoOrShl(s) &&
                  !(s.session == 'morning' && s.period == 5) &&
                  !(s.session == 'afternoon' && s.period == 1))
              .length;
        }
        final maxCap = validSlotsForRule * rr.maxConcurrent;
        if (needed > maxCap) {
          final diff = needed - maxCap;
          hardDeficit += diff;
          impacts.add(TkbMinimalImpactItem(
            severity: 'hard',
            title: 'Quá tải tài nguyên "${rr.name}"',
            detail:
                'Cần ${needed}t/tuần nhưng sức chứa tối đa chỉ ${maxCap}t ($validSlotsForRule ô × ${rr.maxConcurrent} lớp). Tối thiểu phải nới trùng $diff tiết.',
            affectedPeriods: diff,
          ));
        }
      }
    }

    // 4. Ước lượng không gian nghiệm (log10 số cách xếp thỏa mãn) theo lan truyền miền
    double log10Space = 0.0;
    if (hardDeficit > 0) {
      log10Space = 0.0;
    } else {
      // Với mỗi lớp: tính độ tự do trung bình sau khi trừ độ căng GV & ràng buộc khóa cứng
      for (final c in classes) {
        final slots = (classSlotsMap[c.id] ?? const <_TimeSlot>[])
            .where((s) => !isFixedChaoCoOrShl(s))
            .toList();
        final req = max(0, (classReqPeriods[c.id] ?? 0) -
            (classSlotsMap[c.id]?.where(isFixedChaoCoOrShl).length ?? 0));
        if (req <= 0 || slots.isEmpty) continue;

        final freeSlots = max(0, slots.length - req);
        // Độ chặt khi bật khóa cứng buổi học: chỉ những ô trong buổi mở mới được trống
        double classFreedom = 0.0;
        if (slotConfig.lockedSessionCount > 0) {
          final unlockedCount = slots
              .where((s) => !slotConfig.isSessionLocked(s.day, s.session))
              .length;
          classFreedom += log(max(1, unlockedCount - freeSlots + 1)) / ln10;
        } else {
          classFreedom += log(max(1, freeSlots + 1)) / ln10 * 1.4;
        }

        // Độ tự do hoán vị môn học trong lớp, giảm dần theo mật độ tải GV & ràng buộc mềm
        final subCount = (classSubjectPeriods[c.id] ?? const {}).length;
        double damping = 0.55;
        if (constraints.noClassSessionGaps) damping *= 0.88;
        if (constraints.hardCapSameSubjectPerDay) damping *= 0.86;
        if (constraints.noSameSubjectBothSessions) damping *= 0.90;
        if (constraints.peAvoidHotPeriods) damping *= 0.94;
        if (constraints.preferTeacherDayOff) damping *= 0.82;
        if (constraints.avoidFirstLastForManagers) damping *= 0.90;
        if (constraints.singleCampusPerTeacherSession) damping *= 0.82;

        // Trừ hệ số tranh chấp GV trung bình của các phân công lớp này
        double avgTeacherLoad = 0.5;
        int tSamples = 0;
        for (final a in assignments) {
          if (a.teacherId.isEmpty) continue;
          if (a.resolveClasses(classes).any((x) => x.id == c.id)) {
            avgTeacherLoad += teacherLoadRatio[a.teacherId] ?? 0.5;
            tSamples++;
          }
        }
        if (tSamples > 0) avgTeacherLoad = avgTeacherLoad / (tSamples + 1);
        final contentionFactor = (1.08 - avgTeacherLoad * 0.72).clamp(0.12, 1.0);

        // Đóng góp log10 cho từng lớp (xấp xỉ số cấu hình cục bộ hợp lệ sau cắt tỉa)
        final perClassLog =
            (subCount * 0.22 * damping * contentionFactor) + classFreedom;
        log10Space += max(0.05, perClassLog);
      }

      // Phạt thêm log10 nếu có ràng buộc mềm bị căng
      if (softRelax > 0) {
        log10Space = max(0.0, log10Space - softRelax * 0.35);
      }
    }

    // Định dạng nhãn số cách xếp thân thiện
    String estLabel;
    String status;
    String headline;
    if (hardDeficit > 0) {
      estLabel = '0 cách (100%)';
      status = 'infeasible';
      headline =
          'Không thể đạt 100% với cấu hình hiện tại (vướng ≥ $hardDeficit tiết)';
    } else if (softRelax > 0 || log10Space < 2.3) {
      if (log10Space < 1.0) {
        estLabel = '< 10 cách (rất hẹp)';
      } else if (log10Space < 3.0) {
        final approx = pow(10, log10Space).round();
        final rounded = approx < 50 ? approx : (approx ~/ 10) * 10;
        estLabel = '~$rounded cách';
      } else {
        estLabel = '~10^${log10Space.round()} cách';
      }
      status = 'tight';
      headline = softRelax > 0
          ? 'Xếp đủ 100% tiết nhưng cần nới tối thiểu $softRelax tiết ràng buộc mềm'
          : 'Không gian xếp khá khít — nên chạy sâu để đạt tối ưu';
    } else {
      if (log10Space < 4.0) {
        final approx = (pow(10, log10Space).round() ~/ 100) * 100;
        estLabel = '~$approx cách';
      } else if (log10Space < 6.0) {
        final kVal = (pow(10, log10Space) / 1000).round();
        estLabel = '~${kVal}k cách';
      } else {
        estLabel = '~10^${log10Space.round()} cách';
      }
      status = 'feasible';
      headline = 'Khả thi tốt — dự kiến xếp đạt 100% tiết & thỏa mãn ràng buộc';
    }

    // Sắp xếp impact: hard trước, affectedPeriods lớn trước
    impacts.sort((a, b) {
      if (a.severity != b.severity) {
        return a.severity == 'hard' ? -1 : 1;
      }
      return b.affectedPeriods.compareTo(a.affectedPeriods);
    });

    return TkbSetupFeasibilityReport(
      status: status,
      headline: headline,
      estimatedSolutionsLabel: estLabel,
      log10Solutions: log10Space,
      totalRequiredPeriods: totalRequired,
      totalFrameSlots: totalFrame,
      hardDeficitPeriods: hardDeficit,
      softRelaxPeriods: softRelax,
      impacts: impacts,
    );
  }
}

class TkbSubstituteCandidate {
  final String teacherId;
  final String teacherName;
  final String mainSubject;
  final bool isSameSubject;
  final bool isCrossSubject;
  final bool isSameCampus;
  final int dayPeriods;
  final String reasonLabel;

  const TkbSubstituteCandidate({
    required this.teacherId,
    required this.teacherName,
    required this.mainSubject,
    required this.isSameSubject,
    required this.isCrossSubject,
    required this.isSameCampus,
    required this.dayPeriods,
    required this.reasonLabel,
  });
}

class TkbSubstituteSlotPlan {
  final TkbSlotEntry entry;
  final List<TkbSubstituteCandidate> candidates;

  const TkbSubstituteSlotPlan({
    required this.entry,
    required this.candidates,
  });
}

class TkbBatchDiffItem {
  final String id;
  final String name;
  final List<String> changes;

  const TkbBatchDiffItem({
    required this.id,
    required this.name,
    required this.changes,
  });
}

class TkbBatchDiffResult {
  final String oldBatchName;
  final String newBatchName;
  final List<TkbBatchDiffItem> classDiffs;
  final List<TkbBatchDiffItem> teacherDiffs;
  final String zaloSummaryText;

  const TkbBatchDiffResult({
    required this.oldBatchName,
    required this.newBatchName,
    required this.classDiffs,
    required this.teacherDiffs,
    required this.zaloSummaryText,
  });

  bool get hasChanges => classDiffs.isNotEmpty || teacherDiffs.isNotEmpty;

}


class TkbMinimalImpactItem {
  final String severity; // 'hard' | 'soft'
  final String title;
  final String detail;
  final int affectedPeriods;

  const TkbMinimalImpactItem({
    required this.severity,
    required this.title,
    required this.detail,
    required this.affectedPeriods,
  });
}

class TkbSetupFeasibilityReport {
  final String status; // 'feasible' | 'tight' | 'infeasible' | 'empty'
  final String headline;
  final String estimatedSolutionsLabel;
  final double log10Solutions;
  final int totalRequiredPeriods;
  final int totalFrameSlots;
  final int hardDeficitPeriods;
  final int softRelaxPeriods;
  final List<TkbMinimalImpactItem> impacts;

  const TkbSetupFeasibilityReport({
    required this.status,
    required this.headline,
    required this.estimatedSolutionsLabel,
    required this.log10Solutions,
    required this.totalRequiredPeriods,
    required this.totalFrameSlots,
    required this.hardDeficitPeriods,
    required this.softRelaxPeriods,
    required this.impacts,
  });
}
