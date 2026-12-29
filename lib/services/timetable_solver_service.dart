import 'dart:convert';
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
  final List<String> warnings;

  const TimetableSolveResult({
    required this.entries,
    required this.placedPeriods,
    required this.totalRequestedPeriods,
    required this.score,
    required this.warnings,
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

  /// Tự suy luận môn dạy chính + phân môn + khối ưu tiên từ PCCM hiện có
  /// cho những GV chưa thiết lập mainSubject (giúp đỡ phải chọn tay lại từ đầu).
  static List<TkbTeacherItem> inferMainSubjectsFromAssignments({
    required List<TkbTeacherItem> teachers,
    required List<TkbAssignment> assignments,
    required List<TkbClassItem> classes,
    required String activeTerm,
  }) {
    if (teachers.isEmpty || assignments.isEmpty) return teachers;
    final byTeacherSub = <String, Map<String, int>>{};
    final subMeta = <String, ({String subject, String subSubject})>{};
    final byTeacherGrades = <String, Set<String>>{};

    for (final a in assignments) {
      if (a.teacherId.isEmpty) continue;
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
      if (t.isPlaceholder || t.mainSubject.trim().isNotEmpty) return t;
      final subMap = byTeacherSub[t.id];
      if (subMap == null || subMap.isEmpty) return t;
      final sorted = subMap.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final top = subMeta[sorted.first.key]!;
      final grades = (byTeacherGrades[t.id]?.toList() ?? <String>[])..sort();
      return t.copyWith(
        mainSubject: top.subject,
        mainSubSubject: top.subSubject,
        preferredGrades: t.preferredGrades.isNotEmpty ? t.preferredGrades : grades,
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
    String activeTerm = 'hk1',
    int attempts = 10,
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
        final effectiveCampus =
            a.campus.trim().isNotEmpty ? a.campus.trim() : cls.campus;
        final doubles = constraints.preferDoublePeriods
            ? a.doublePeriodCount.clamp(0, effectivePeriods ~/ 2).toInt()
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
        if (hasRes) basePrio += 15;
        if (a.preferredSession != 'any') basePrio += 10;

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
    final rng = Random(42);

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
      );

      if (bestResult == null ||
          res.placedPeriods > bestResult.placedPeriods ||
          (res.placedPeriods == bestResult.placedPeriods &&
              res.score > bestResult.score)) {
        bestResult = res;
      }
      if (bestResult.placedPeriods == totalRequested &&
          bestResult.score >= 95) {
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
  }) {
    final classSlotsMap = <String, List<_TimeSlot>>{
      for (final c in classes) c.id: _slotsForClass(c, slotConfig),
    };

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

    for (final e in fixedEntries) {
      classOccupied['${e.classId}|${e.timeKey}'] = e;
      if (e.teacherId.isNotEmpty) {
        teacherOccupied['${e.teacherId}|${e.timeKey}'] = e;
      }
      slotEntries.putIfAbsent(e.timeKey, () => []).add(e);
    }

    // Sắp xếp các đơn vị dạy theo mức độ ràng buộc giảm dần (MCV)
    final ordered = List<_TeachUnit>.from(units);
    ordered.sort((a, b) {
      final cmp = b.priority.compareTo(a.priority);
      if (cmp != 0) return cmp;
      if (randomizeTieBreak) return rng.nextInt(3) - 1;
      return a.className.compareTo(b.className);
    });

    bool canPlaceAt(_TeachUnit u, List<_TimeSlot> candidateSlots) {
      final tRules = rulesByTeacher[u.teacherId] ?? const [];
      final hasOnlyRules = tRules.any((r) => r.mode == 'only');
      final tMeta = teacherById[u.teacherId];
      final maxPerDay = (tMeta != null && tMeta.maxPeriodsPerDay > 0)
          ? tMeta.maxPeriodsPerDay
          : constraints.defaultMaxPeriodsPerDay;
      final maxConsec = (tMeta != null && tMeta.maxConsecutivePeriods > 0)
          ? tMeta.maxConsecutivePeriods
          : constraints.defaultMaxConsecutive;

      for (final s in candidateSlots) {
        // 1. Trùng lớp
        if (classOccupied.containsKey('${u.classId}|${s.key}')) return false;
        // 2. Trùng GV
        if (u.teacherId.isNotEmpty &&
            teacherOccupied.containsKey('${u.teacherId}|${s.key}')) {
          return false;
        }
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
          // Kiểm tra có rule riêng cho roomGroup không, nếu không mặc định maxConcurrent = 1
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

        // 5. Ràng buộc 2 điểm trường: GV không thể dạy 2 điểm trường khác nhau ở 2 tiết liền kề trong cùng buổi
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

      // 6. Kiểm tra tổng tiết / ngày & số tiết liên tiếp của GV
      if (u.teacherId.isNotEmpty && candidateSlots.isNotEmpty) {
        final day = candidateSlots.first.day;
        final session = candidateSlots.first.session;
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

      return true;
    }

    int evaluatePenalty(_TeachUnit u, List<_TimeSlot> candidateSlots) {
      int penalty = 0;
      final s0 = candidateSlots.first;

      // Ưu tiên buổi (Sáng / Chiều)
      if (u.preferredSession != 'any' && s0.session != u.preferredSession) {
        penalty += 35;
      }

      // Kiểm tra số tiết cùng môn trong cùng 1 ngày của lớp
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

      // Giảm tiết trống (lõng chõng) giữa buổi của GV
      if (constraints.minimizeTeacherGaps && u.teacherId.isNotEmpty) {
        final periods = <int>{for (final s in candidateSlots) s.period};
        for (final e in entries) {
          if (e.teacherId == u.teacherId &&
              e.day == s0.day &&
              e.session == s0.session) {
            periods.add(e.period);
          }
        }
        if (periods.length >= 2) {
          final minP = periods.reduce(min);
          final maxP = periods.reduce(max);
          final gaps = (maxP - minP + 1) - periods.length;
          penalty += gaps * 12;
        }
      }

      // Hạn chế tiết 1 / tiết cuối cho BGH
      if (constraints.avoidFirstLastForManagers &&
          u.teacherId.isNotEmpty &&
          constraints.managerTeacherIds.contains(u.teacherId)) {
        for (final s in candidateSlots) {
          if (s.period == 1 || s.period == s.maxPeriodInSession) {
            penalty += 22;
          }
        }
      }

      // Dồn tiết lệch khối vào sáng Thứ 7 (nhẹ nhàng ưu tiên lấp T2-T6 trước hoặc T7 hợp lý)
      if (constraints.putExtraGradePeriodsOnSaturday && s0.day == 7) {
        penalty += 4;
      }

      if (randomizeTieBreak) {
        penalty += rng.nextInt(5);
      }
      return penalty;
    }

    final unplaced = <_TeachUnit>[];

    for (final u in ordered) {
      final clsSlots = classSlotsMap[u.classId] ?? const [];
      List<_TimeSlot>? bestPick;
      int bestPen = 1 << 30;

      if (u.length == 2) {
        // Tìm 2 tiết liền kề cùng ngày & cùng buổi
        for (int i = 0; i < clsSlots.length - 1; i++) {
          final a = clsSlots[i];
          final b = clsSlots[i + 1];
          if (a.day == b.day && a.session == b.session && b.period == a.period + 1) {
            final pair = [a, b];
            if (canPlaceAt(u, pair)) {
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
          if (canPlaceAt(u, single)) {
            final pen = evaluatePenalty(u, single);
            if (pen < bestPen) {
              bestPen = pen;
              bestPick = single;
            }
          }
        }
      }

      if (bestPick != null) {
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
      } else if (u.length == 2) {
        // Nếu không tìm được 2 tiết liền kề, tách ra thử xếp 2 tiết đơn để không bỏ sót tiết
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
          _TimeSlot? pick;
          int penBest = 1 << 30;
          for (final s in clsSlots) {
            if (canPlaceAt(splitUnit, [s])) {
              final p = evaluatePenalty(splitUnit, [s]);
              if (p < penBest) {
                penBest = p;
                pick = s;
              }
            }
          }
          if (pick != null) {
            addEntry(TkbSlotEntry(
              day: pick.day,
              session: pick.session,
              period: pick.period,
              classId: u.classId,
              className: u.className,
              subject: u.subject,
              subSubject: u.subSubject,
              teacherId: u.teacherId,
              teacherName: u.teacherName,
              roomGroup: u.roomGroup,
              campus: u.campus,
            ));
          } else {
            unplaced.add(splitUnit);
          }
        }
      } else {
        unplaced.add(u);
      }
    }

    final warnings = List<String>.from(preWarnings);
    if (unplaced.isNotEmpty) {
      final byKey = <String, int>{};
      for (final u in unplaced) {
        final k = '${u.className} - ${u.subject} (${u.teacherName})';
        byKey[k] = (byKey[k] ?? 0) + u.length;
      }
      for (final e in byKey.entries.take(8)) {
        warnings.add('Chưa xếp được ${e.value} tiết: ${e.key} (kiểm tra ràng buộc/khung tiết).');
      }
      if (byKey.length > 8) {
        warnings.add('... và ${byKey.length - 8} mục khác chưa đủ khung tiết phù hợp.');
      }
    }

    final placedCount = entries.length;
    final ratio = totalRequested > 0 ? (placedCount / totalRequested) : 1.0;
    final score = (ratio * 100).round().clamp(0, 100).toInt();

    return TimetableSolveResult(
      entries: entries,
      placedPeriods: placedCount,
      totalRequestedPeriods: totalRequested,
      score: score,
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

    // Kiểm tra GV của a có rảnh ở giờ của b không (và ngược lại)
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

    // Kiểm tra ràng buộc cá nhân GV
    for (final r in teacherRules) {
      if (r.teacherId == a.teacherId &&
          r.mode == 'avoid' &&
          r.matchesSlot(b.day, b.session, b.period)) {
        issues.add('Vi phạm ràng buộc của GV ${a.teacherName}: ${r.describe()}');
      }
      if (r.teacherId == b.teacherId &&
          r.mode == 'avoid' &&
          r.matchesSlot(a.day, a.session, a.period)) {
        issues.add('Vi phạm ràng buộc của GV ${b.teacherName}: ${r.describe()}');
      }
    }

    return issues;
  }
}
