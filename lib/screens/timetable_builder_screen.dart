import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/timetable_builder_models.dart';
import '../services/timetable_export_service.dart';
import '../services/timetable_solver_service.dart';

class TimetableBuilderScreen extends StatefulWidget {
  final int openTrigger;
  final Future<Map<String, dynamic>> Function(
    String action,
    Map<String, dynamic> payload,
  ) onBridgeCall;
  final VoidCallback onOpenVnEduWeb;

  const TimetableBuilderScreen({
    super.key,
    required this.openTrigger,
    required this.onBridgeCall,
    required this.onOpenVnEduWeb,
  });

  @override
  State<TimetableBuilderScreen> createState() => _TimetableBuilderScreenState();
}

class _TimetableBuilderScreenState extends State<TimetableBuilderScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;

  // Dữ liệu đang làm việc
  String _activeBatchId = '';
  String _activeBatchName = 'Đợt TKB mới';
  String _activeTerm = 'hk1';
  List<TkbClassItem> _classes = [];
  List<TkbTeacherItem> _teachers = [];
  List<String> _subjects = List<String>.from(kDefaultVnEduSubjects);
  List<TkbAssignment> _assignments = [];
  TkbSlotConfig _slotConfig = TkbSlotConfig.presetSchoolCustomSat();
  bool _feasibilityExpanded = false;
  TkbConstraintConfig _constraints = const TkbConstraintConfig();
  List<TkbTeacherRule> _teacherRules = [];
  List<TkbSharedResourceRule> _resourceRules = [];
  List<TkbGradeCurriculumRule> _gradeCurricula = [];
  List<TkbSlotEntry> _entries = [];
  int _lastScore = 0;
  int _lastPlaced = 0;
  int _lastRequested = 0;
  List<String> _warnings = [];

  List<SavedTimetableBatch> _savedBatches = [];

  bool _syncing = false;
  bool _autoBuildingPccm = false;
  bool _solving = false;
  bool _exporting = false;

  // Bộ lọc UI
  int _pccmSubTab = 0; // 0 = Danh sách PCCM, 1 = Môn chính GV
  String _pccmSearch = '';
  String _mainSubjectSearch = '';
  String _pccmGradeFilter = '';
  int _resultViewMode = 3; // 3: Toàn trường (mặc định), 0: TKB Lớp, 1: TKB GV, 2: Bảng PCCM
  bool _fitWholeWeek = true; // Tích zoom vừa 1 màn hình đủ cả tuần không cần vuốt ngang
  bool _compactResultHeader = false; // Thu gọn thanh trên để tối đa tầm nhìn TKB
  bool _wholeSchoolByTeacher = false; // Toàn trường theo Lớp (false) hoặc theo GV (true)
  int _wholeSchoolDayFilter = 0; // 0 = Cả tuần, 2..7 = Thứ 2..7
  String _wholeSchoolGradeFilter = '';
  String _selectedClassId = '';
  String _selectedTeacherId = '';
  TkbSlotEntry? _swapFirst;
  final List<List<TkbSlotEntry>> _undoStack = [];
  final List<List<TkbSlotEntry>> _redoStack = [];

  // Chế độ xếp TKB: 'auto' (Từ Lớp & Môn - tự sinh PCCM) | 'pccm' (Theo PCCM có sẵn làm chuẩn)
  String _solveMode = 'auto';
  bool _optKeepGvcn = true;
  bool _optAllowExtraPrincipal = false;
  bool _optAllowExtraVicePrincipal = false;
  bool _optAllowExtraDeptHead = true;
  bool _optAllowExtraDeptDeputy = true;
  List<TkbCandidateOption> _solveCandidates = [];
  int _activeCandidateIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    _loadInitialData();
  }

  @override
  void didUpdateWidget(covariant TimetableBuilderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && _classes.isEmpty) {
      _syncFromVnEdu(silent: true);
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    final batches = await TimetableSolverService.loadBatches();
    final draft = await TimetableSolverService.loadDraft();
    if (!mounted) return;
    setState(() {
      _savedBatches = batches;
      if (draft != null) {
        _applyBatchToWorkspace(draft, keepId: draft.id.isNotEmpty);
      } else if (batches.isNotEmpty) {
        final applied = batches.where((b) => b.isApplied).toList();
        _applyBatchToWorkspace(
          applied.isNotEmpty ? applied.first : batches.first,
          keepId: true,
        );
      }
    });
  }

  void _applyBatchToWorkspace(SavedTimetableBatch b, {bool keepId = true}) {
    _activeBatchId = keepId ? b.id : '';
    _activeBatchName = b.name;
    _activeTerm = b.activeTerm;
    _classes = List<TkbClassItem>.from(b.classes);
    _teachers = List<TkbTeacherItem>.from(b.teachers);
    _assignments = List<TkbAssignment>.from(b.assignments);
    _slotConfig = b.slotConfig;
    _constraints = b.constraints;
    _teacherRules = List<TkbTeacherRule>.from(b.teacherRules);
    _resourceRules = List<TkbSharedResourceRule>.from(b.resourceRules);
    _gradeCurricula = List<TkbGradeCurriculumRule>.from(b.gradeCurricula);
    _entries = List<TkbSlotEntry>.from(b.entries);
    _lastScore = b.score;
    _lastPlaced = b.entries.length;
    _lastRequested = b.entries.length;
    _warnings = List<String>.from(b.warnings);
    _swapFirst = null;
    _undoStack.clear();
    _redoStack.clear();
    if (_classes.isNotEmpty && !_classes.any((c) => c.id == _selectedClassId)) {
      _selectedClassId = _classes.first.id;
    }
    if (_teachers.isNotEmpty &&
        !_teachers.any((t) => t.id == _selectedTeacherId)) {
      _selectedTeacherId = _teachers.first.id;
    }
  }

  Future<void> _persistDraft() async {
    final draft = SavedTimetableBatch(
      id: _activeBatchId,
      name: _activeBatchName,
      createdAt: _nowStamp(),
      activeTerm: _activeTerm,
      classes: _classes,
      teachers: _teachers,
      assignments: _assignments,
      slotConfig: _slotConfig,
      constraints: _constraints,
      teacherRules: _teacherRules,
      resourceRules: _resourceRules,
      gradeCurricula: _gradeCurricula,
      entries: _entries,
      score: _lastScore,
      warnings: _warnings,
    );
    await TimetableSolverService.saveDraft(draft);
  }

  String _nowStamp() {
    final n = DateTime.now();
    return '${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')} '
        '${n.day.toString().padLeft(2, '0')}/${n.month.toString().padLeft(2, '0')}/${n.year}';
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : null,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _syncFromVnEdu({bool silent = false}) async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      final res = await widget.onBridgeCall('MOBILE_TKB_FETCH_VNEDU_DATA', {});
      if (!mounted) return;
      if (res['ok'] != true) {
        if (!silent) {
          _toast(
            (res['error'] ?? 'Không lấy được dữ liệu lớp/GV từ vnEdu.').toString(),
            isError: true,
          );
        }
        return;
      }

      final rawClasses = (res['classes'] is List) ? res['classes'] as List : [];
      final rawTeachers = (res['teachers'] is List) ? res['teachers'] as List : [];
      final rawSubjects = (res['subjects'] is List) ? res['subjects'] as List : [];
      final rawPccm = (res['assignments'] is List) ? res['assignments'] as List : [];

      final existingCampusByClass = {
        for (final c in _classes) c.id: c.campus,
      };
      final parsedClasses = <TkbClassItem>[];
      for (final item in rawClasses) {
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final id = (m['id'] ?? '').toString().trim();
        final name = (m['name'] ?? '').toString().trim();
        if (id.isEmpty || name.isEmpty) continue;
        parsedClasses.add(TkbClassItem(
          id: id,
          name: name,
          grade: (m['grade'] ?? TkbClassItem.inferGradeFromClassName(name))
              .toString(),
          homeroomTeacherId: (m['homeroomTeacherId'] ?? '').toString().trim(),
          homeroomTeacherName:
              (m['homeroomTeacherName'] ?? '').toString().trim(),
          campus: existingCampusByClass[id] ??
              ((m['campus'] ?? '').toString().trim().isNotEmpty
                  ? (m['campus'] ?? '').toString().trim()
                  : 'Điểm chính'),
        ));
      }

      final existingTeacherMeta = {
        for (final t in _teachers) t.id: t,
      };
      final parsedTeachers = <TkbTeacherItem>[];
      for (final item in rawTeachers) {
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final id = (m['id'] ?? '').toString().trim();
        final name = (m['name'] ?? '').toString().trim();
        if (id.isEmpty || name.isEmpty) continue;
        final prev = existingTeacherMeta[id];
        final nameKey = tkbCleanTeacherName(name).toLowerCase();
        final hrClass = parsedClasses.where((c) =>
            (c.homeroomTeacherId.isNotEmpty && c.homeroomTeacherId == id) ||
            (c.homeroomTeacherName.isNotEmpty &&
                tkbCleanTeacherName(c.homeroomTeacherName).toLowerCase() ==
                    nameKey));
        parsedTeachers.add(TkbTeacherItem(
          id: id,
          name: name,
          displayName: prev?.displayName ?? '',
          department: (m['department'] ?? prev?.department ?? '').toString(),
          standardPeriodsPerWeek: prev?.standardPeriodsPerWeek ?? 0,
          appointedLevel: prev?.appointedLevel ?? '',
          schoolRole: (m['schoolRole'] ?? '').toString().trim().isNotEmpty
              ? (m['schoolRole'] ?? '').toString().trim()
              : (prev?.schoolRole ?? ''),
          extraReductionPeriods: (prev?.extraReductionPeriods ?? 0) > 0
              ? prev!.extraReductionPeriods
              : ((m['extraReductionPeriods'] as num?)?.toInt() ?? 0),
          maxPeriodsPerWeek: prev?.maxPeriodsPerWeek ?? 0,
          maxPeriodsPerDay: prev?.maxPeriodsPerDay ?? 0,
          maxConsecutivePeriods: prev?.maxConsecutivePeriods ?? 0,
          homeroomClassId: hrClass.isNotEmpty
              ? hrClass.first.id
              : (prev?.homeroomClassId ?? ''),
          mainSubject: (prev?.mainSubject.isNotEmpty == true)
              ? prev!.mainSubject
              : (m['mainSubject'] ?? '').toString().trim(),
          mainSubSubject: prev?.mainSubSubject ?? '',
          preferredGrades: prev?.preferredGrades ?? const [],
          crossSubjects: (prev?.crossSubjects.isNotEmpty == true)
              ? prev!.crossSubjects
              : ((m['crossSubjects'] is List)
                  ? (m['crossSubjects'] as List)
                      .map((e) => e.toString().trim())
                      .where((e) => e.isNotEmpty)
                      .toList()
                  : const []),
          isPlaceholder: prev?.isPlaceholder ?? false,
        ));
      }

      final subjectSet = <String>{...kDefaultVnEduSubjects};
      for (final s in rawSubjects) {
        final str = s.toString().trim();
        if (str.isNotEmpty) subjectSet.add(str);
      }

      final parsedPccm = <TkbAssignment>[];
      for (int i = 0; i < rawPccm.length; i++) {
        final item = rawPccm[i];
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final tName = (m['teacherName'] ?? '').toString().trim();
        final sub = (m['subject'] ?? '').toString().trim();
        if (tName.isEmpty || sub.isEmpty) continue;
        parsedPccm.add(TkbAssignment(
          id: 'vnedu_${DateTime.now().millisecondsSinceEpoch}_$i',
          teacherId: (m['teacherId'] ?? '').toString().trim(),
          teacherName: tName,
          subject: sub,
          grade: (m['grade'] ?? '').toString().trim(),
          classIds: (m['classIds'] is List)
              ? (m['classIds'] as List).map((e) => e.toString()).toList()
              : const [],
          periodsPerWeek: ((m['periodsPerWeek'] as num?)?.toInt() ?? 2).clamp(1, 10).toInt(),
        ));
      }

      setState(() {
        if (parsedClasses.isNotEmpty) _classes = parsedClasses;
        if (parsedTeachers.isNotEmpty) {
          _teachers = parsedTeachers;
          final autoBgh = parsedTeachers
              .where((t) => t.isBghRole)
              .map((t) => t.id)
              .toSet();
          if (autoBgh.isNotEmpty) {
            final mergedMgr = {..._constraints.managerTeacherIds, ...autoBgh};
            _constraints = _constraints.copyWith(
              managerTeacherIds: mergedMgr.toList(),
            );
          }
        }
        _subjects = subjectSet.toList();
        if (_assignments.isEmpty && parsedPccm.isNotEmpty) {
          _assignments = parsedPccm;
        }
        if (_teachers.isNotEmpty) {
          _teachers = TimetableSolverService.inferMainSubjectsFromAssignments(
            teachers: _teachers,
            assignments: _assignments,
            classes: _classes,
            activeTerm: _activeTerm,
          );
        }
        if (_classes.isNotEmpty &&
            !_classes.any((c) => c.id == _selectedClassId)) {
          _selectedClassId = _classes.first.id;
        }
        if (_teachers.isNotEmpty &&
            !_teachers.any((t) => t.id == _selectedTeacherId)) {
          _selectedTeacherId = _teachers.first.id;
        }
      });
      await _persistDraft();
      if (!silent) {
        final htCnt = _teachers.where((t) => t.schoolRole == 'principal').length;
        final phtCnt = _teachers.where((t) => t.schoolRole == 'vice_principal').length;
        final ttCnt = _teachers.where((t) => t.schoolRole == 'dept_head').length;
        final tpCnt = _teachers.where((t) => t.schoolRole == 'dept_deputy').length;
        final gvcnCnt = _teachers.where((t) => t.homeroomClassId.isNotEmpty).length;
        final roleParts = <String>[
          if (htCnt > 0) '$htCnt HT',
          if (phtCnt > 0) '$phtCnt PHT',
          if (ttCnt > 0) '$ttCnt TT',
          if (tpCnt > 0) '$tpCnt TP',
          if (gvcnCnt > 0) '$gvcnCnt GVCN',
        ];
        final roleSuffix = roleParts.isNotEmpty ? ' (${roleParts.join(', ')})' : '';
        _toast(
          'Đã đồng bộ ${_classes.length} lớp, ${_teachers.length} GV$roleSuffix'
          '${parsedPccm.isNotEmpty ? ', ${parsedPccm.length} mục PCCM' : ''} từ vnEdu.',
        );
      }
    } catch (e) {
      if (!silent) _toast('Lỗi đồng bộ vnEdu: $e', isError: true);
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _runAutoSolve({String? forceMode}) async {
    final mode = forceMode ?? _solveMode;
    if (_classes.isEmpty) {
      _toast('Chưa có danh sách lớp. Hãy bấm "Lấy từ vnEdu" hoặc thêm lớp trước.',
          isError: true);
      return;
    }

    if (mode == 'auto') {
      if (_teachers.isEmpty) {
        _toast('Chưa có danh sách giáo viên. Hãy lấy từ vnEdu hoặc thêm GV ở tab Dữ liệu.',
            isError: true);
        _tabCtrl.animateTo(0);
        return;
      }
      setState(() => _solving = true);
      await Future.delayed(const Duration(milliseconds: 60));
      try {
        // Bước 1: Tự phân bổ đủ 100% môn & tiết cho từng lớp (không cần lập PCCM trước)
        final opt = TimetableSolverService.optimizePccmAuto(
          classes: _classes,
          teachers: _teachers,
          existingAssignments: _assignments,
          gradeCurricula: _gradeCurricula,
          slotConfig: _slotConfig,
          activeTerm: _activeTerm,
          keepGvcnOnHomeroom: _optKeepGvcn,
          allowCrossSubjectAutoFill: true,
          balanceOvertimeEvenly: true,
          allowExtraForPrincipal: _optAllowExtraPrincipal,
          allowExtraForVicePrincipal: _optAllowExtraVicePrincipal,
          allowExtraForDeptHead: _optAllowExtraDeptHead,
          allowExtraForDeptDeputy: _optAllowExtraDeptDeputy,
          ensureFullCoverage: true,
        );
        // Bước 2: Chạy bộ giải đa phương án trên Background Isolate (không bao giờ treo UI)
        final candidates = await TimetableSolverService.solveMultipleCandidatesParallel(
          TkbIsolateSolveRequest(
            classes: _classes,
            teachers: opt.updatedTeachers,
            assignments: opt.assignments,
            slotConfig: _slotConfig,
            constraints: _constraints,
            teacherRules: _teacherRules,
            resourceRules: _resourceRules,
            gradeCurricula: opt.updatedGradeCurricula,
            lockedEntries:
                _entries.where((e) => e.isLocked && !e.isFixed).toList(),
            activeTerm: _activeTerm,
          ),
        );
        final result = candidates.first.result;
        if (!mounted) return;
        setState(() {
          _solveMode = 'auto';
          _teachers = opt.updatedTeachers;
          _gradeCurricula = opt.updatedGradeCurricula;
          _assignments = opt.assignments;
          _solveCandidates = candidates;
          _activeCandidateIndex = 0;
          _entries = result.entries;
          _lastScore = result.score;
          _lastPlaced = result.placedPeriods;
          _lastRequested = result.totalRequestedPeriods;
          _warnings = result.warnings;
          _swapFirst = null;
          _undoStack.clear();
          _redoStack.clear();
          if (_selectedClassId.isEmpty && _classes.isNotEmpty) {
            _selectedClassId = _classes.first.id;
          }
          if (_selectedTeacherId.isEmpty && _teachers.isNotEmpty) {
            _selectedTeacherId = _teachers.first.id;
          }
        });
        await _persistDraft();
        _toast(
          candidates.length >= 2
              ? 'Đã tạo ${candidates.length} phương án TKB & xuất PCCM (${result.placedPeriods}/${result.totalRequestedPeriods} tiết • ${result.score}%).'
              : 'Xếp xong TKB & xuất PCCM (${result.placedPeriods}/${result.totalRequestedPeriods} tiết • ${result.score}%).',
        );
      } catch (e) {
        _toast('Lỗi xếp TKB tự động: $e', isError: true);
      } finally {
        if (mounted) setState(() => _solving = false);
      }
      return;
    }

    // CHẾ ĐỘ 2: Xếp theo PCCM có sẵn (lấy PCCM làm chuẩn, không cắt theo định mức khối)
    if (_assignments.isEmpty) {
      _toast('Chưa có Bảng PCCM. Hãy nạp từ vnEdu hoặc chọn chế độ "Từ Lớp & Môn".',
          isError: true);
      return;
    }
    final pccmConstraints =
        _constraints.copyWith(enforceGradeCurriculumCap: false);
    final feasibility = TimetableSolverService.analyzeFeasibilityBeforeSolve(
      classes: _classes,
      teachers: _teachers,
      assignments: _assignments,
      slotConfig: _slotConfig,
      constraints: pccmConstraints,
      teacherRules: _teacherRules,
      resourceRules: _resourceRules,
      activeTerm: _activeTerm,
    );
    if (feasibility.hasHardBlocker) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (dCtx) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.calculate_rounded, color: Color(0xFFDC2626)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Dự trù khả thi: ${feasibility.feasibilityPercent}%',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Công thức toán học phát hiện ${feasibility.blockers.length} điểm nghẽn cứng (nếu xếp ngay chắc chắn thiếu tiết):',
                    style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFB91C1C)),
                  ),
                  const SizedBox(height: 8),
                  for (final msg in feasibility.blockers.take(10))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child:
                          Text('• $msg', style: const TextStyle(fontSize: 12)),
                    ),
                  if (feasibility.blockers.length > 10)
                    Text(
                      '... và ${feasibility.blockers.length - 10} điểm nghẽn khác.',
                      style: const TextStyle(
                          fontSize: 11.5, fontStyle: FontStyle.italic),
                    ),
                  if (feasibility.tightWarnings.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Cảnh báo sát trần (${feasibility.tightWarnings.length}):',
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFB45309)),
                    ),
                    const SizedBox(height: 4),
                    for (final w in feasibility.tightWarnings.take(4))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text('• $w',
                            style: const TextStyle(fontSize: 11.5)),
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('Quay lại sửa'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFD97706)),
              onPressed: () => Navigator.pop(dCtx, true),
              child: const Text('Vẫn xếp thử'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }
    setState(() => _solving = true);
    await Future.delayed(const Duration(milliseconds: 40));
    try {
      final candidates = await TimetableSolverService.solveMultipleCandidatesParallel(
        TkbIsolateSolveRequest(
          classes: _classes,
          teachers: _teachers,
          assignments: _assignments,
          slotConfig: _slotConfig,
          constraints: pccmConstraints,
          teacherRules: _teacherRules,
          resourceRules: _resourceRules,
          gradeCurricula: const [], // Lấy PCCM làm chuẩn, không cắt theo định mức khối
          lockedEntries:
              _entries.where((e) => e.isLocked && !e.isFixed).toList(),
          activeTerm: _activeTerm,
        ),
      );
      final result = candidates.first.result;
      if (!mounted) return;
      setState(() {
        _solveMode = 'pccm';
        _solveCandidates = candidates;
        _activeCandidateIndex = 0;
        _entries = result.entries;
        _lastScore = result.score;
        _lastPlaced = result.placedPeriods;
        _lastRequested = result.totalRequestedPeriods;
        _warnings = result.warnings;
        _swapFirst = null;
        _undoStack.clear();
        _redoStack.clear();
        if (_selectedClassId.isEmpty && _classes.isNotEmpty) {
          _selectedClassId = _classes.first.id;
        }
        if (_selectedTeacherId.isEmpty && _teachers.isNotEmpty) {
          _selectedTeacherId = _teachers.first.id;
        }
      });
      await _persistDraft();
      _toast(
        candidates.length >= 2
            ? 'Đã tạo ${candidates.length} phương án theo PCCM chuẩn (${result.placedPeriods}/${result.totalRequestedPeriods} tiết • ${result.score}%).'
            : 'Đã xếp TKB theo PCCM chuẩn (${result.placedPeriods}/${result.totalRequestedPeriods} tiết • ${result.score}%).',
      );
    } catch (e) {
      _toast('Lỗi xếp TKB: $e', isError: true);
    } finally {
      if (mounted) setState(() => _solving = false);
    }
  }

  Future<void> _showSolveModeOptionsSheet() async {
    String mode = _solveMode;
    bool keepGvcn = _optKeepGvcn;
    bool exP = _optAllowExtraPrincipal;
    bool exVP = _optAllowExtraVicePrincipal;
    bool exH = _optAllowExtraDeptHead;
    bool exD = _optAllowExtraDeptDeputy;

    final runNow = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final cs = Theme.of(ctx).colorScheme;
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.tune_rounded, color: Color(0xFF059669)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Chọn phương thức xếp TKB',
                        style: TextStyle(
                            fontSize: 15.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(ctx, false),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                RadioListTile<String>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: 'auto',
                  groupValue: mode,
                  onChanged: (v) => setS(() => mode = v ?? 'auto'),
                  title: const Text(
                    '1. Xếp tự động từ Lớp & Môn (Không cần PCCM)',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                  subtitle: const Text(
                    'Tự chia đủ 100% môn & tiết cho lớp, cân bằng tải GV (gồm kiêm nhiệm), xếp TKB xong tự xuất Bảng PCCM.',
                    style: TextStyle(fontSize: 11.5),
                  ),
                ),
                if (mode == 'auto')
                  Padding(
                    padding: const EdgeInsets.only(left: 12, bottom: 8),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 5,
                      children: [
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('Ưu tiên GVCN',
                              style: TextStyle(fontSize: 11)),
                          selected: keepGvcn,
                          onSelected: (v) => setS(() => keepGvcn = v),
                        ),
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('HT gánh thêm',
                              style: TextStyle(fontSize: 11)),
                          selected: exP,
                          onSelected: (v) => setS(() => exP = v),
                        ),
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('Phó HT gánh thêm',
                              style: TextStyle(fontSize: 11)),
                          selected: exVP,
                          onSelected: (v) => setS(() => exVP = v),
                        ),
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('Tổ trưởng gánh thêm',
                              style: TextStyle(fontSize: 11)),
                          selected: exH,
                          onSelected: (v) => setS(() => exH = v),
                        ),
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('Tổ phó gánh thêm',
                              style: TextStyle(fontSize: 11)),
                          selected: exD,
                          onSelected: (v) => setS(() => exD = v),
                        ),
                      ],
                    ),
                  ),
                RadioListTile<String>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: 'pccm',
                  groupValue: mode,
                  onChanged: (v) => setS(() => mode = v ?? 'pccm'),
                  title: Text(
                    '2. Xếp theo PCCM có sẵn (${_assignments.length} dòng)',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text(
                    'Lấy Bảng PCCM hiện có làm chuẩn tuyệt đối, không kiểm tra hay cắt tiết theo định mức khối.',
                    style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF059669),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: Text(
                      mode == 'auto'
                          ? 'Xếp TKB & tự xuất PCCM ngay'
                          : 'Xếp TKB theo PCCM chuẩn ngay',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (runNow == true) {
      setState(() {
        _solveMode = mode;
        _optKeepGvcn = keepGvcn;
        _optAllowExtraPrincipal = exP;
        _optAllowExtraVicePrincipal = exVP;
        _optAllowExtraDeptHead = exH;
        _optAllowExtraDeptDeputy = exD;
      });
      await _runAutoSolve(forceMode: mode);
    }
  }

  Future<void> _applyCandidateOption(int index) async {
    if (index < 0 || index >= _solveCandidates.length) return;
    final opt = _solveCandidates[index];
    setState(() {
      _activeCandidateIndex = index;
      _entries = List<TkbSlotEntry>.from(opt.result.entries);
      _lastScore = opt.result.score;
      _lastPlaced = opt.result.placedPeriods;
      _lastRequested = opt.result.totalRequestedPeriods;
      _warnings = List<String>.from(opt.result.warnings);
      _swapFirst = null;
      _undoStack.clear();
      _redoStack.clear();
    });
    await _persistDraft();
  }

  Future<void> _showCompareCandidatesSheet() async {
    if (_solveCandidates.length < 2) return;
    final chosen = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.80,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.compare_arrows_rounded,
                        color: Color(0xFF059669)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'So sánh ${_solveCandidates.length} phương án TKB cho BGH chọn',
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _solveCandidates.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final opt = _solveCandidates[idx];
                      final isCur = idx == _activeCandidateIndex;
                      final res = opt.result;
                      return InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => Navigator.pop(ctx, idx),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isCur
                                ? const Color(0xFF059669)
                                    .withValues(alpha: isDark ? 0.18 : 0.09)
                                : cs.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isCur
                                  ? const Color(0xFF059669)
                                  : cs.outlineVariant,
                              width: isCur ? 1.8 : 1,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      opt.title,
                                      style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                  if (isCur)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF059669),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        'Đang xem',
                                        style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                opt.subtitle,
                                style: TextStyle(
                                    fontSize: 11.5,
                                    color: cs.onSurfaceVariant),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 5,
                                children: [
                                  _tinyTag(
                                    'Điểm ${res.score}% (${res.placedPeriods}/${res.totalRequestedPeriods}t)',
                                    res.score >= 95
                                        ? const Color(0xFF059669)
                                        : const Color(0xFFD97706),
                                  ),
                                  _tinyTag(
                                    'Ngày nghỉ: ${opt.teacherDaysOffCount}/${opt.totalRealTeachers} GV',
                                    const Color(0xFF0284C7),
                                  ),
                                  _tinyTag(
                                    'Tiết trống GV: ${opt.teacherGapCount}',
                                    opt.teacherGapCount <= 5
                                        ? const Color(0xFF059669)
                                        : const Color(0xFFD97706),
                                  ),
                                  _tinyTag(
                                    'Môn nặng giờ vàng: ${opt.heavyMorningPercent}%',
                                    const Color(0xFF7C3AED),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              if (opt.isFullySatisfied)
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF059669)
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text(
                                    '✅ Đạt đủ 100% ràng buộc & điều kiện đã chọn',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF059669),
                                    ),
                                  ),
                                )
                              else if (opt.missingConstraints.isNotEmpty)
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFD97706)
                                        .withValues(alpha: isDark ? 0.16 : 0.10),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                        color: const Color(0xFFD97706)
                                            .withValues(alpha: 0.35)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '⚠️ Thiếu ${opt.missingConstraints.length} ràng buộc:',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFFB45309),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      for (final m in opt.missingConstraints)
                                        Text(
                                          '• $m',
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (chosen != null && chosen != _activeCandidateIndex) {
      await _applyCandidateOption(chosen);
      _toast('Đã chuyển sang ${_solveCandidates[chosen].title}.');
    }
  }

  Future<void> _saveOrApplyBatch({bool applyImmediately = false}) async {
    final nameCtrl = TextEditingController(
      text: _activeBatchName.trim().isEmpty
          ? 'TKB Đợt ${_savedBatches.length + 1}'
          : _activeBatchName,
    );
    final noteCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(applyImmediately ? 'Xác nhận lưu & áp dụng TKB' : 'Lưu đợt TKB'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Tên đợt TKB',
                hintText: 'VD: TKB Đợt 1 - HK1 (từ 05/09)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Ghi chú (tùy chọn)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(applyImmediately ? 'Lưu & Áp dụng' : 'Lưu đợt'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final now = _nowStamp();
    final batchId = _activeBatchId.isNotEmpty
        ? _activeBatchId
        : 'tkb_${DateTime.now().millisecondsSinceEpoch}';
    final newBatch = SavedTimetableBatch(
      id: batchId,
      name: nameCtrl.text.trim().isEmpty ? 'Đợt TKB' : nameCtrl.text.trim(),
      createdAt: now,
      appliedAt: applyImmediately ? now : '',
      isApplied: applyImmediately,
      note: noteCtrl.text.trim(),
      classes: List<TkbClassItem>.from(_classes),
      teachers: List<TkbTeacherItem>.from(_teachers),
      assignments: List<TkbAssignment>.from(_assignments),
      slotConfig: _slotConfig,
      constraints: _constraints,
      teacherRules: List<TkbTeacherRule>.from(_teacherRules),
      resourceRules: List<TkbSharedResourceRule>.from(_resourceRules),
      gradeCurricula: List<TkbGradeCurriculumRule>.from(_gradeCurricula),
      entries: List<TkbSlotEntry>.from(_entries),
      score: _lastScore,
      warnings: List<String>.from(_warnings),
    );

    final updated = <SavedTimetableBatch>[];
    bool replaced = false;
    for (final b in _savedBatches) {
      if (b.id == batchId) {
        updated.add(newBatch);
        replaced = true;
      } else {
        updated.add(applyImmediately ? b.copyWith(isApplied: false) : b);
      }
    }
    if (!replaced) {
      updated.insert(0, newBatch);
    }

    await TimetableSolverService.saveBatches(updated);
    if (!mounted) return;
    setState(() {
      _savedBatches = updated;
      _activeBatchId = batchId;
      _activeBatchName = newBatch.name;
    });
    await _persistDraft();
    _toast(applyImmediately
        ? 'Đã lưu và áp dụng "${newBatch.name}".'
        : 'Đã lưu "${newBatch.name}".');
  }

  Future<void> _exportFormat(String format, {SavedTimetableBatch? batch}) async {
    if (_exporting) return;
    final bName = batch?.name ?? _activeBatchName;
    final bClasses = batch?.classes ?? _classes;
    final bTeachers = batch?.teachers ?? _teachers;
    final bAssignments = batch?.assignments ?? _assignments;
    final bSlotConfig = batch?.slotConfig ?? _slotConfig;
    final bEntries = batch?.entries ?? _entries;
    final bTerm = batch?.activeTerm ?? _activeTerm;

    if (bEntries.isEmpty && bAssignments.isEmpty) {
      _toast('Chưa có dữ liệu TKB hoặc PCCM để xuất.', isError: true);
      return;
    }

    final formatLabel = format == 'excel'
        ? 'Excel (.xlsx)'
        : (format == 'pdf' ? 'PDF (.pdf)' : 'Word (.docx)');
    final scope = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Chọn nội dung xuất $formatLabel',
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              format == 'excel'
                  ? 'Bản Excel xuất gộp TẤT CẢ lớp / giáo viên vào 1 sheet ma trận toàn trường dễ in A3.'
                  : 'Bản in $formatLabel tự động chia trang sắc nét, không bị bóp chữ.',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            ListTile(
              dense: true,
              leading: const Icon(Icons.groups_rounded, color: Color(0xFF059669)),
              title: const Text('TKB Lớp toàn trường',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('Tổng hợp đủ ${bClasses.length} lớp học'),
              onTap: () => Navigator.pop(ctx, 'class_all'),
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.person_search_rounded, color: Color(0xFF0284C7)),
              title: const Text('TKB Giáo viên toàn trường',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('Tổng hợp đủ giáo viên có tiết giảng dạy'),
              onTap: () => Navigator.pop(ctx, 'teacher_all'),
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.layers_rounded, color: Color(0xFF7C3AED)),
              title: const Text('Trọn bộ (TKB Lớp + TKB GV + PCCM)',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Đầy đủ cả 3 phần trong cùng 1 tệp'),
              onTap: () => Navigator.pop(ctx, 'all'),
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.assignment_rounded, color: Color(0xFFD97706)),
              title: const Text('Chỉ Bảng Phân công chuyên môn (PCCM)',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('${bAssignments.length} dòng phân công'),
              onTap: () => Navigator.pop(ctx, 'pccm_only'),
            ),
          ],
        ),
      ),
    ),
    );
    if (scope == null) return;

    final incClass = scope == 'all' || scope == 'class_all';
    final incTeacher = scope == 'all' || scope == 'teacher_all';
    final incPccm = scope == 'all' || scope == 'pccm_only';
    final exportName = scope == 'class_all'
        ? 'TKB_Lop_ToanTruong_$bName'
        : (scope == 'teacher_all'
            ? 'TKB_GV_ToanTruong_$bName'
            : (scope == 'pccm_only' ? 'PCCM_$bName' : bName));

    setState(() => _exporting = true);
    try {
      final sections = TimetableExportService.buildExportSections(
        batchName: bName,
        classes: bClasses,
        teachers: bTeachers,
        assignments: bAssignments,
        slotConfig: bSlotConfig,
        entries: bEntries,
        activeTerm: bTerm,
        includeByClass: incClass,
        includeByTeacher: incTeacher,
        includePccm: incPccm,
        singleSheetFullMatrix: format == 'excel',
      );
      if (sections.isEmpty) {
        _toast('Không có bảng dữ liệu để xuất.', isError: true);
        return;
      }
      if (format == 'excel') {
        await TimetableExportService.exportExcel(
          batchName: exportName,
          sections: sections,
        );
      } else if (format == 'pdf') {
        await TimetableExportService.exportPdf(
          batchName: exportName,
          sections: sections,
        );
      } else if (format == 'word') {
        await TimetableExportService.exportWord(
          batchName: exportName,
          sections: sections,
        );
      }
    } catch (e) {
      _toast('Lỗi xuất $format: $e', isError: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  List<String> get _allGrades {
    final s = <String>{};
    for (final c in _classes) {
      if (c.grade.isNotEmpty) s.add(c.grade);
    }
    if (s.isEmpty) s.addAll(['6', '7', '8', '9']);
    final list = s.toList()
      ..sort((a, b) => (int.tryParse(a) ?? 99).compareTo(int.tryParse(b) ?? 99));
    return list;
  }

  /// Toàn bộ danh mục môn học đầy đủ (gộp môn từ PCCM, khung chương trình, vnEdu & chuẩn GDPT 2018).
  List<String> get _allSelectableSubjects {
    final seen = <String>{};
    final out = <String>[];
    void addSub(String raw) {
      final t = raw.trim();
      if (t.isEmpty) return;
      final norm = tkbCanonicalSubjectKey(t);
      if (seen.add(norm)) out.add(t);
    }
    for (final a in _assignments) {
      addSub(a.subject);
    }
    for (final gc in _gradeCurricula) {
      for (final k in gc.subjectPeriods.keys) {
        addSub(tkbSplitCurriculumLabel(k).subject);
      }
      for (final tm in gc.subjectPeriodsByTerm.values) {
        for (final k in tm.keys) {
          addSub(tkbSplitCurriculumLabel(k).subject);
        }
      }
    }
    for (final s in _subjects) {
      addSub(s);
    }
    for (final s in kDefaultVnEduSubjects) {
      addSub(s);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      children: [
        // Thanh công cụ trên cùng gọn gàng
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          color: cs.surface,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _activeBatchName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${_classes.length} lớp • ${_teachers.length} GV • ${_assignments.length} PCCM',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 34),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _syncing ? null : () => _syncFromVnEdu(),
                icon: _syncing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_download_rounded, size: 16),
                label: Text(
                  _syncing ? 'Đang lấy...' : 'Lấy từ vnEdu',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        Material(
          color: isDark ? const Color(0xFF0F172A) : Colors.white,
          child: TabBar(
            controller: _tabCtrl,
            labelPadding: const EdgeInsets.symmetric(horizontal: 6),
            labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            tabs: const [
              Tab(text: '📋 Dữ liệu'),
              Tab(text: '⚙️ Thiết lập'),
              Tab(text: '📅 Xếp TKB'),
              Tab(text: '🗂️ Đợt lưu'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildPccmTab(cs, isDark),
              _buildConstraintsTab(cs, isDark),
              _buildResultTab(cs, isDark),
              _buildBatchesTab(cs, isDark),
            ],
          ),
        ),
      ],
    );
  }

  // =========================================================================
  // TAB 1: PHÂN CÔNG CHUYÊN MÔN (PCCM)
  // =========================================================================
  Widget _buildPccmTab(ColorScheme cs, bool isDark) {
    final q = _pccmSearch.trim().toLowerCase();
    final filtered = _assignments.where((a) {
      if (_pccmGradeFilter.isNotEmpty && a.grade != _pccmGradeFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return a.teacherName.toLowerCase().contains(q) ||
          a.subject.toLowerCase().contains(q) ||
          a.subSubject.toLowerCase().contains(q) ||
          a.roomGroup.toLowerCase().contains(q);
    }).toList();

    final totalPeriodsAll = _assignments.fold<int>(0, (sum, a) {
      final cnt = a.resolveClasses(_classes).length;
      return sum + a.effectivePeriodsForTerm(_activeTerm) * (cnt > 0 ? cnt : 1);
    });

    final mainConfiguredCount = _teachers
        .where((t) => !t.isPlaceholder && t.mainSubject.trim().isNotEmpty)
        .length;
    final realTeacherCount = _teachers.where((t) => !t.isPlaceholder).length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                textStyle: WidgetStateProperty.all(
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
              segments: [
                ButtonSegment(
                  value: 0,
                  icon: const Icon(Icons.assignment_ind_rounded, size: 15),
                  label: Text('PCCM (${_assignments.length})'),
                ),
                ButtonSegment(
                  value: 1,
                  icon: const Icon(Icons.school_rounded, size: 15),
                  label: Text(
                      'Môn chính GV ($mainConfiguredCount/$realTeacherCount)'),
                ),
              ],
              selected: {_pccmSubTab},
              onSelectionChanged: (s) => setState(() => _pccmSubTab = s.first),
            ),
          ),
        ),
        if (_pccmSubTab == 1)
          Expanded(child: _buildMainSubjectSubTab(cs, isDark))
        else ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          child: Column(
            children: [
              // Hàng 1: Tìm kiếm + Thêm nhanh + Menu Công cụ gọn
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      onChanged: (v) => setState(() => _pccmSearch = v),
                      decoration: InputDecoration(
                        hintText: 'Tìm GV, môn, phòng...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _showDataToolsSheet,
                    icon: const Icon(Icons.tune_rounded, size: 16),
                    label: const Text('Công cụ',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    tooltip: 'Thêm mục phân công mới',
                    style: IconButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => _showAssignmentEditorSheet(),
                    icon: const Icon(Icons.add_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              // Hàng 2: Thanh lọc & thao tác nhanh 1 dòng (Học kì + Tối ưu PCCM + Lọc khối)
              SizedBox(
                height: 32,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    PopupMenuButton<String>(
                      tooltip: 'Chọn học kì áp dụng',
                      onSelected: (k) async {
                        setState(() => _activeTerm = k);
                        await _persistDraft();
                      },
                      itemBuilder: (_) => [
                        for (final t in kTkbTerms)
                          PopupMenuItem<String>(
                            value: t['key']!,
                            child: Row(
                              children: [
                                Icon(
                                  _activeTerm == t['key']
                                      ? Icons.check_circle_rounded
                                      : Icons.circle_outlined,
                                  size: 16,
                                  color: _activeTerm == t['key']
                                      ? cs.primary
                                      : cs.onSurfaceVariant,
                                ),
                                const SizedBox(width: 8),
                                Text(t['short']!,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                      ],
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 5),
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              kTkbTerms.firstWhere(
                                (t) => t['key'] == _activeTerm,
                                orElse: () => kTkbTerms.first,
                              )['short']!,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: cs.onPrimaryContainer,
                              ),
                            ),
                            Icon(Icons.arrow_drop_down_rounded,
                                size: 16, color: cs.onPrimaryContainer),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: _showAutoOptimizePccmSheet,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF059669)
                                .withValues(alpha: isDark ? 0.24 : 0.14),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: const Color(0xFF059669)
                                  .withValues(alpha: 0.5),
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.auto_awesome_rounded,
                                  size: 13.5, color: Color(0xFF10B981)),
                              SizedBox(width: 4),
                              Text(
                                'Tối ưu PCCM',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF10B981),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text('Tất cả ($totalPeriodsAll t)',
                            style: const TextStyle(fontSize: 11.5)),
                        selected: _pccmGradeFilter.isEmpty,
                        onSelected: (_) =>
                            setState(() => _pccmGradeFilter = ''),
                      ),
                    ),
                    for (final g in _allGrades)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: Text('K$g',
                              style: const TextStyle(fontSize: 11.5)),
                          selected: _pccmGradeFilter == g,
                          onSelected: (_) => setState(() =>
                              _pccmGradeFilter =
                                  _pccmGradeFilter == g ? '' : g),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Builder(builder: (_) {
            // Gom các mục PCCM theo từng Giáo viên để ngoài danh sách gọn gàng, dễ nhìn
            final groups = <String, List<TkbAssignment>>{};
            final groupName = <String, String>{};
            final groupTeacherId = <String, String>{};
            for (final a in filtered) {
              final cleanName = tkbCleanTeacherName(a.teacherName);
              final key = a.teacherId.isNotEmpty
                  ? 'id:${a.teacherId}'
                  : 'name:${cleanName.toLowerCase()}';
              groups.putIfAbsent(key, () => []).add(a);
              groupName.putIfAbsent(key, () => cleanName);
              groupTeacherId.putIfAbsent(key, () => a.teacherId);
            }
            final keys = groups.keys.toList()
              ..sort((k1, k2) {
                final n1 = groupName[k1] ?? '';
                final n2 = groupName[k2] ?? '';
                return n1.compareTo(n2);
              });

            if (keys.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.assignment_ind_outlined,
                          size: 46, color: cs.onSurfaceVariant),
                      const SizedBox(height: 10),
                      Text(
                        _classes.isEmpty
                            ? 'Bấm "Lấy từ vnEdu" ở góc trên để tải danh sách lớp, giáo viên & PCCM.'
                            : 'Chưa có mục phân công nào. Bấm "Tự tạo PCCM từ LBG nhiều tuần" hoặc "+ Thêm".',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              );
            }

            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 24),
              itemCount: keys.length,
              itemBuilder: (ctx, i) {
                final key = keys[i];
                final items = groups[key]!;
                final tId = groupTeacherId[key] ?? '';
                final tName = groupName[key] ?? '';
                final tObjList = _teachers.where((t) =>
                    (tId.isNotEmpty && t.id == tId) ||
                    tkbCleanTeacherName(t.name).toLowerCase() ==
                        tName.toLowerCase());
                final tObj = tObjList.isNotEmpty ? tObjList.first : null;

                // Tính tổng tiết kỳ hiện tại của GV này
                int teacherTotal = 0;
                // Gom gọn theo Môn/Phân môn -> danh sách Khối/Lớp
                final subTargets = <String, List<String>>{};
                for (final a in items) {
                  final resolved = a.resolveClasses(_classes);
                  final pTerm = a.effectivePeriodsForTerm(_activeTerm);
                  teacherTotal +=
                      pTerm * (resolved.isNotEmpty ? resolved.length : 1);
                  final subLabel = a.gridSubjectLabel;
                  final bucket = subTargets.putIfAbsent(subLabel, () => []);
                  if (a.classIds.isEmpty) {
                    final gl = a.grade.isNotEmpty
                        ? 'Khối ${a.grade}'
                        : 'Toàn trường';
                    if (!bucket.contains(gl)) bucket.add(gl);
                  } else {
                    for (final c in resolved) {
                      if (!bucket.contains(c.name)) bucket.add(c.name);
                    }
                  }
                }

                final summaryParts = <String>[];
                subTargets.forEach((sub, locs) {
                  summaryParts.add(
                    locs.isNotEmpty ? '$sub: ${locs.join(', ')}' : sub,
                  );
                });

                final maxW = tObj?.maxPeriodsPerWeek ?? 0;
                final isOver = maxW > 0 && teacherTotal > maxW;

                final roleAccent =
                    tObj != null ? _teacherRoleAccentColor(tObj) : null;
                final roleLabel =
                    tObj != null ? tkbSchoolRoleLabel(tObj.schoolRole) : '';
                final hrName =
                    tObj != null ? _homeroomClassNameFor(tObj) : '';

                return Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  color: roleAccent != null
                      ? Color.alphaBlend(
                          roleAccent.withValues(alpha: isDark ? 0.10 : 0.05),
                          isDark
                              ? cs.surfaceContainerHigh
                              : cs.surfaceContainerLowest,
                        )
                      : null,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: roleAccent != null
                          ? roleAccent.withValues(alpha: 0.52)
                          : cs.outlineVariant.withValues(alpha: 0.45),
                      width: roleAccent != null ? 1.15 : 0.8,
                    ),
                  ),
                  child: ListTile(
                    dense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    onTap: () => _showTeacherPccmDetailSheet(
                      teacherId: tId,
                      teacherName: tName,
                    ),
                    title: Row(
                      children: [
                        if (roleAccent != null) ...[
                          Container(
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: roleAccent,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                        Expanded(
                          child: Text(
                            tName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: (isOver ? Colors.orange : cs.primary)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            maxW > 0
                                ? '${teacherTotal}/${maxW}t'
                                : '${teacherTotal}t',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: isOver ? Colors.orange : cs.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (roleLabel.isNotEmpty || hrName.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 5,
                            runSpacing: 4,
                            children: [
                              if (roleLabel.isNotEmpty)
                                _roleTag(
                                  roleLabel,
                                  _schoolRoleColor(tObj!.schoolRole),
                                  icon: _schoolRoleIcon(tObj.schoolRole),
                                ),
                              if (hrName.isNotEmpty)
                                _roleTag(
                                  'GVCN $hrName',
                                  const Color(0xFFF59E0B),
                                  icon: Icons.star_rounded,
                                ),
                            ],
                          ),
                        ],
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            summaryParts.join(' • '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                );
              },
            );
          }),
        ),
        ],
      ],
    );
  }

  Future<void> _showDataToolsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Công cụ dữ liệu & PCCM',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'QUẢN LÝ DANH MỤC',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                ListTile(
                  dense: true,
                  leading: Icon(Icons.class_rounded, color: cs.primary),
                  title: Text('Lớp học & Điểm trường (${_classes.length})',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Chỉnh điểm trường, GVCN, khối học'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showClassesManagerSheet();
                  },
                ),
                ListTile(
                  dense: true,
                  leading: Icon(Icons.badge_rounded, color: cs.primary),
                  title: Text('Giáo viên & Định mức (${_teachers.length})',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Chức vụ BGH/TT/TP/TPT, kiêm nhiệm & định mức TT 99'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showTeachersManagerSheet();
                  },
                ),
                ListTile(
                  dense: true,
                  leading: Icon(Icons.tune_rounded, color: cs.primary),
                  title: const Text('Khung tiết học kì (HK1 / HK2)',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Điều chỉnh số tiết chuẩn từng môn theo khối'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showCurriculumTermPresetSheet();
                  },
                ),
                const Divider(height: 16),
                Text(
                  'TỰ ĐỘNG LẬP & TỐI ƯU PCCM',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.auto_awesome_motion_rounded,
                      color: Color(0xFF059669)),
                  title: const Text('Tối ưu PCCM tự động',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Cân bằng tải toàn trường theo môn & tiết của lớp'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showAutoOptimizePccmSheet();
                  },
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.auto_fix_high_rounded,
                      color: Color(0xFF0284C7)),
                  title: Text(
                    _autoBuildingPccm
                        ? 'Đang quét LBG...'
                        : 'Tự tạo PCCM từ LBG nhiều tuần',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text('Đọc lịch báo giảng trên vnEdu để tự dựng PCCM'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  enabled: !_autoBuildingPccm,
                  onTap: () {
                    Navigator.pop(ctx);
                    _showAutoPccmFromLbgDialog();
                  },
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.playlist_add_check_rounded,
                      color: Color(0xFFD97706)),
                  title: const Text('Lấp chỗ thiếu (3 tầng)',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Rà soát môn còn thiếu tiết và gợi ý GV dạy bổ sung'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showCurriculumGapFillerSheet();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMainSubjectSubTab(ColorScheme cs, bool isDark) {
    final allRealIndices = <int>[];
    for (int i = 0; i < _teachers.length; i++) {
      if (!_teachers[i].isPlaceholder) allRealIndices.add(i);
    }
    final configuredCount = allRealIndices
        .where((i) => _teachers[i].mainSubject.trim().isNotEmpty)
        .length;
    final mq = _mainSubjectSearch.trim().toLowerCase();
    final realIndices = mq.isEmpty
        ? allRealIndices
        : allRealIndices.where((i) {
            final t = _teachers[i];
            return tkbCleanTeacherName(t.name).toLowerCase().contains(mq) ||
                t.mainSubjectDisplay.toLowerCase().contains(mq) ||
                tkbSchoolRoleLabel(t.schoolRole).toLowerCase().contains(mq) ||
                _homeroomClassNameFor(t).toLowerCase().contains(mq);
          }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      onChanged: (v) => setState(() => _mainSubjectSearch = v),
                      decoration: InputDecoration(
                        hintText: 'Tìm GV, môn chính, chức vụ...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _assignments.isEmpty
                        ? null
                        : () async {
                            final updated = TimetableSolverService
                                .inferMainSubjectsFromAssignments(
                              teachers: _teachers,
                              assignments: _assignments,
                              classes: _classes,
                              activeTerm: _activeTerm,
                            );
                            final added = updated
                                    .where((t) =>
                                        !t.isPlaceholder &&
                                        t.mainSubject.isNotEmpty)
                                    .length -
                                configuredCount;
                            setState(() => _teachers = updated);
                            await _persistDraft();
                            _toast(added > 0
                                ? 'Đã tự điền môn chính cho thêm $added giáo viên từ PCCM hiện có.'
                                : 'Các giáo viên có trong PCCM đều đã có môn chính.');
                          },
                    icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                    label: const Text(
                      'Tự điền',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: configuredCount == 0
                        ? () => _toast(
                              'Hãy chọn môn dạy chính cho ít nhất 1 GV (hoặc bấm "Tự điền").',
                              isError: true,
                            )
                        : _showMainDistributeReviewSheet,
                    icon: const Icon(Icons.auto_awesome_rounded, size: 15),
                    label: const Text(
                      'Chia lớp',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filledTonal(
                    tooltip: 'Thêm giáo viên mới',
                    style: IconButton.styleFrom(
                      padding: const EdgeInsets.all(8),
                      minimumSize: const Size(36, 36),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _showQuickAddTeacherDialog,
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: realIndices.isEmpty
              ? Center(
                  child: Text(
                    'Chưa có danh sách giáo viên. Bấm "Lấy từ vnEdu" ở trên.',
                    style:
                        TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                  itemCount: realIndices.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, pos) {
                    final idx = realIndices[pos];
                    final t = _teachers[idx];
                    final cleanName = tkbCleanTeacherName(t.name);
                    final hasMain = t.mainSubject.trim().isNotEmpty;
                    final norm = tkbComputeTeacherNorm(
                      teacher: t,
                      classes: _classes,
                      assignments: _assignments,
                      activeTerm: _activeTerm,
                    );
                    final roleLabel = tkbSchoolRoleLabel(t.schoolRole);
                    final hrName = _homeroomClassNameFor(t);
                    final roleAccent = _teacherRoleAccentColor(t);
                    final baseBg = isDark
                        ? cs.surfaceContainerHigh
                        : cs.surfaceContainerLowest;
                    final cardBg = roleAccent != null
                        ? Color.alphaBlend(
                            roleAccent.withValues(alpha: isDark ? 0.11 : 0.05),
                            baseBg,
                          )
                        : baseBg;
                    final borderColor = !hasMain
                        ? Colors.amber.withValues(alpha: 0.65)
                        : (roleAccent != null
                            ? roleAccent.withValues(alpha: 0.55)
                            : cs.outlineVariant);

                    return Material(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _showTeacherMainSubjectDialog(idx),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: borderColor,
                              width: roleAccent != null ? 1.2 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (roleAccent != null)
                                          Container(
                                            width: 8,
                                            height: 8,
                                            margin:
                                                const EdgeInsets.only(right: 6),
                                            decoration: BoxDecoration(
                                              color: roleAccent,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        Expanded(
                                          child: Text(
                                            cleanName,
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          'Chuẩn ${norm.standardPeriods}t',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: roleAccent ??
                                                cs.onSurfaceVariant,
                                            fontWeight: roleAccent != null
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (roleLabel.isNotEmpty ||
                                        hrName.isNotEmpty ||
                                        t.extraReductionPeriods > 0) ...[
                                      const SizedBox(height: 5),
                                      Wrap(
                                        spacing: 5,
                                        runSpacing: 4,
                                        children: [
                                          if (roleLabel.isNotEmpty)
                                            _roleTag(
                                              roleLabel,
                                              _schoolRoleColor(t.schoolRole),
                                              icon: _schoolRoleIcon(
                                                  t.schoolRole),
                                            ),
                                          if (hrName.isNotEmpty)
                                            _roleTag(
                                              'GVCN $hrName',
                                              const Color(0xFFF59E0B),
                                              icon: Icons.star_rounded,
                                            ),
                                          if (t.extraReductionPeriods > 0)
                                            _roleTag(
                                              'Kiêm nhiệm -${t.extraReductionPeriods}t',
                                              const Color(0xFF64748B),
                                              icon: Icons.work_outline_rounded,
                                            ),
                                        ],
                                      ),
                                    ],
                                    const SizedBox(height: 5),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        _tinyTag(
                                          hasMain
                                              ? t.mainSubjectDisplay
                                              : 'Chưa chọn môn chính',
                                          hasMain
                                              ? const Color(0xFF0284C7)
                                              : const Color(0xFFD97706),
                                        ),
                                        if (t.preferredGrades.isNotEmpty)
                                          _tinyTag(
                                            'Ưu tiên K${t.preferredGrades.join(",")}',
                                            const Color(0xFF059669),
                                          ),
                                        if (t.crossSubjects.isNotEmpty)
                                          _tinyTag(
                                            'Phụ: ${t.crossSubjects.map((s) => tkbGridSubjectLabel(s)).join(", ")}',
                                            const Color(0xFF7C3AED),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(Icons.edit_rounded,
                                  size: 18, color: cs.onSurfaceVariant),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _showQuickAddTeacherDialog() async {
    final nameCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Thêm giáo viên',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Họ và tên giáo viên',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('Hủy')),
          FilledButton(
              onPressed: () => Navigator.pop(dCtx, true),
              child: const Text('Thêm')),
        ],
      ),
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      setState(() => _teachers.add(TkbTeacherItem(
            id: 'gv_${DateTime.now().millisecondsSinceEpoch}',
            name: nameCtrl.text.trim(),
          )));
      await _persistDraft();
      _toast('Đã thêm giáo viên ${nameCtrl.text.trim()}.');
    }
  }

  Future<bool> _confirmDeleteTeacher(TkbTeacherItem t) async {
    final cleanName = tkbCleanTeacherName(t.name);
    final linkedPccm = _assignments.where((a) => a.teacherId == t.id).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Xóa giáo viên?',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        content: Text(
          'Xóa "$cleanName" khỏi đợt TKB này?${linkedPccm > 0 ? "\nSẽ đồng thời gỡ $linkedPccm mục PCCM đang gán cho GV này." : ""}',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('Hủy')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(dCtx, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (ok != true) return false;
    setState(() {
      _teachers.removeWhere((x) => x.id == t.id);
      _assignments.removeWhere((a) => a.teacherId == t.id);
      _classes = _classes
          .map((c) => c.homeroomTeacherId == t.id
              ? c.copyWith(homeroomTeacherId: '', homeroomTeacherName: '')
              : c)
          .toList();
    });
    await _persistDraft();
    _toast('Đã xóa giáo viên $cleanName.');
    return true;
  }

  Future<void> _showTeacherMainSubjectDialog(int teacherIndex) async {
    final t = _teachers[teacherIndex];
    String mainSub = t.mainSubject.trim();
    String mainSubPart = t.mainSubSubject.trim();
    final prefGrades = Set<String>.from(t.preferredGrades);
    final crossSubs = Set<String>.from(t.crossSubjects);
    String appointedLv = t.appointedLevel;
    String roleVal = t.schoolRole;
    final extraRedCtrl = TextEditingController(
      text: t.extraReductionPeriods > 0 ? '${t.extraReductionPeriods}' : '',
    );
    final stdCtrl = TextEditingController(
      text: t.standardPeriodsPerWeek > 0 ? '${t.standardPeriodsPerWeek}' : '',
    );
    final maxCtrl = TextEditingController(
        text: t.maxPeriodsPerWeek > 0 ? '${t.maxPeriodsPerWeek}' : '');
    final subjectOptions = <String>{
      ...kDefaultVnEduSubjects,
      if (mainSub.isNotEmpty) mainSub,
    }.toList();
    final allGradeOpts =
        _allGrades.isNotEmpty ? _allGrades : ['6', '7', '8', '9'];

    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setD) {
          final subParts = tkbSubSubjectsFor(mainSub);
          if (mainSubPart.isNotEmpty && !subParts.contains(mainSubPart)) {
            mainSubPart = '';
          }
          return AlertDialog(
            title: Text(tkbCleanTeacherName(t.name),
                style: const TextStyle(fontSize: 15.5)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    value: mainSub.isEmpty ? '' : mainSub,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Môn dạy chính',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('— Chưa chọn —'),
                      ),
                      ...subjectOptions.map((s) => DropdownMenuItem(
                            value: s,
                            child: Text(s, overflow: TextOverflow.ellipsis),
                          )),
                    ],
                    onChanged: (v) {
                      setD(() {
                        mainSub = v ?? '';
                        mainSubPart = '';
                      });
                    },
                  ),
                  if (subParts.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: mainSubPart,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Phân môn chính (môn tích hợp)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('Dạy cả môn (không tách phân môn)'),
                        ),
                        ...subParts.map((sp) => DropdownMenuItem(
                              value: sp,
                              child: Text(sp),
                            )),
                      ],
                      onChanged: (v) => setD(() => mainSubPart = v ?? ''),
                    ),
                  ],
                  const SizedBox(height: 10),
                  const Text(
                    'Khối ưu tiên (bỏ trống = mọi khối):',
                    style:
                        TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final g in allGradeOpts)
                        FilterChip(
                          label: Text('Khối $g',
                              style: const TextStyle(fontSize: 11.5)),
                          visualDensity: VisualDensity.compact,
                          selected: prefGrades.contains(g),
                          onSelected: (v) => setD(() {
                            if (v) {
                              prefGrades.add(g);
                            } else {
                              prefGrades.remove(g);
                            }
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Chức vụ (tự giảm tiết theo Điều 8 & 9 TT 99/2026):',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: [
                      for (final opt in const [
                        ('', 'GV'),
                        ('principal', 'Hiệu trưởng (2t)'),
                        ('vice_principal', 'Phó HT (4t)'),
                        ('vice_principal_branch', 'PHT phân hiệu (3t)'),
                        ('tpt', 'TPT Đội (6-8t)'),
                        ('dept_head', 'Tổ trưởng (-3t)'),
                        ('dept_deputy', 'Tổ phó (-1t)'),
                      ])
                        ChoiceChip(
                          label: Text(opt.$2, style: const TextStyle(fontSize: 11)),
                          visualDensity: VisualDensity.compact,
                          selected: roleVal == opt.$1,
                          onSelected: (_) => setD(() => roleVal = opt.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Cấp chức danh bổ nhiệm (TT 99/2026):',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final opt in const [
                        ('', 'Tự động'),
                        ('th', 'Tiểu học (24t)'),
                        ('thcs', 'THCS (20t)'),
                        ('thpt', 'THPT (18t)'),
                      ])
                        ChoiceChip(
                          label: Text(opt.$2, style: const TextStyle(fontSize: 11.5)),
                          visualDensity: VisualDensity.compact,
                          selected: appointedLv == opt.$1,
                          onSelected: (_) => setD(() => appointedLv = opt.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Builder(builder: (_) {
                    final extraRedLive =
                        (int.tryParse(extraRedCtrl.text.trim()) ?? 0)
                            .clamp(0, 20)
                            .toInt();
                    final liveNorm = tkbComputeTeacherNorm(
                      teacher: t.copyWith(
                        appointedLevel: appointedLv,
                        schoolRole: roleVal,
                        extraReductionPeriods: extraRedLive,
                      ),
                      classes: _classes,
                      assignments: _assignments,
                      activeTerm: _activeTerm,
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: extraRedCtrl,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setD(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Tiết kiêm nhiệm khác (CĐ, Đoàn, thiết bị, con nhỏ...)',
                            hintText: '0 (GVCN -4t & chức vụ đã tự trừ)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Dự tính: Chuẩn ${liveNorm.baseLevelPeriods}t${liveNorm.totalReductionPeriods > 0 ? " - Tổng kiêm nhiệm ${liveNorm.totalReductionPeriods}t" : ""} = ${liveNorm.standardPeriods}t đứng lớp (Trần ${liveNorm.softOvertimeCap}t).',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Theme.of(dCtx).colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: stdCtrl,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  labelText: 'Định mức riêng (trống=tự)',
                                  hintText: 'Tự (${liveNorm.standardPeriods}t)',
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: maxCtrl,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  labelText: 'Trần tăng giờ',
                                  hintText: 'Tự (${liveNorm.softOvertimeCap}t)',
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  }),
                  const SizedBox(height: 10),
                  const Text(
                    'Môn phụ / Kiêm nhiệm (nếu cần gánh thêm):',
                    style:
                        TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 150),
                    child: SingleChildScrollView(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final sub in <String>{
                            ...kCommonCrossSubjects,
                            ..._allSelectableSubjects,
                          })
                            FilterChip(
                              label: Text(tkbGridSubjectLabel(sub),
                                  style: const TextStyle(fontSize: 11.5)),
                              visualDensity: VisualDensity.compact,
                              selected: crossSubs.contains(sub),
                              onSelected: (v) => setD(() {
                                if (v) {
                                  crossSubs.add(sub);
                                } else {
                                  crossSubs.remove(sub);
                                }
                              }),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton.icon(
                style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFEF4444)),
                onPressed: () async {
                  Navigator.pop(dCtx, false);
                  await _confirmDeleteTeacher(t);
                },
                icon: const Icon(Icons.delete_outline_rounded, size: 17),
                label: const Text('Xóa GV'),
              ),
              TextButton(
                  onPressed: () => Navigator.pop(dCtx, false),
                  child: const Text('Hủy')),
              FilledButton(
                  onPressed: () => Navigator.pop(dCtx, true),
                  child: const Text('Lưu')),
            ],
          );
        },
      ),
    );
    if (ok == true) {
      final stdVal =
          (int.tryParse(stdCtrl.text.trim()) ?? 0).clamp(0, 35).toInt();
      final maxVal =
          (int.tryParse(maxCtrl.text.trim()) ?? 0).clamp(0, 40).toInt();
      final extraRedVal =
          (int.tryParse(extraRedCtrl.text.trim()) ?? 0).clamp(0, 20).toInt();
      final sortedGrades = prefGrades.toList()..sort();
      setState(() {
        _teachers[teacherIndex] = t.copyWith(
          mainSubject: mainSub,
          mainSubSubject: mainSubPart,
          preferredGrades: sortedGrades,
          appointedLevel: appointedLv,
          schoolRole: roleVal,
          extraReductionPeriods: extraRedVal,
          standardPeriodsPerWeek: stdVal,
          maxPeriodsPerWeek: maxVal,
          crossSubjects: crossSubs.toList(),
        );
      });
      await _persistDraft();
    }
  }

  Future<void> _showMainDistributeReviewSheet() async {
    if (_classes.isEmpty) {
      _toast('Chưa có danh sách lớp học. Hãy lấy từ vnEdu trước.',
          isError: true);
      return;
    }

    bool allowOvertimeInMainPass = true;
    bool replaceExistingPccm = true;

    TkbMainDistributeResult runDistribute() {
      return TimetableSolverService.distributeFromMainSubjects(
        classes: _classes,
        teachers: _teachers,
        gradeCurricula: _gradeCurricula,
        activeTerm: _activeTerm,
        allowOvertimeInMainPass: allowOvertimeInMainPass,
      );
    }

    var res = runDistribute();
    final pickedForGap = <int, String>{};
    final realTeachers = _teachers.where((t) => !t.isPlaceholder).toList();

    void autoPickDefaults() {
      pickedForGap.clear();
      final simLoads = Map<String, int>.from(res.teacherLoads);
      for (int i = 0; i < res.remainingGaps.length; i++) {
        final g = res.remainingGaps[i];
        final canon = tkbCanonicalSubjectKey(g.subject);
        final need = g.missingPeriods;
        final cross = realTeachers
            .where((t) =>
                t.crossSubjects
                    .any((cs) => tkbCanonicalSubjectKey(cs) == canon) &&
                (simLoads[t.id] ?? 0) + need <= t.effectiveOvertimeCap)
            .toList()
          ..sort((a, b) => (simLoads[a.id] ?? 0).compareTo(simLoads[b.id] ?? 0));
        if (cross.isNotEmpty) {
          pickedForGap[i] = cross.first.id;
          simLoads[cross.first.id] = (simLoads[cross.first.id] ?? 0) + need;
          continue;
        }
        final underStd = realTeachers
            .where((t) =>
                (simLoads[t.id] ?? 0) + need <= t.effectiveStandardPeriods)
            .toList()
          ..sort((a, b) => (simLoads[a.id] ?? 0).compareTo(simLoads[b.id] ?? 0));
        if (underStd.isNotEmpty) {
          pickedForGap[i] = underStd.first.id;
          simLoads[underStd.first.id] =
              (simLoads[underStd.first.id] ?? 0) + need;
          continue;
        }
        pickedForGap[i] = 'placeholder_$canon';
      }
    }

    autoPickDefaults();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final cs = Theme.of(ctx).colorScheme;
          final liveLoads = Map<String, int>.from(res.teacherLoads);
          for (int i = 0; i < res.remainingGaps.length; i++) {
            final tid = pickedForGap[i];
            if (tid != null && !tid.startsWith('placeholder_')) {
              liveLoads[tid] =
                  (liveLoads[tid] ?? 0) + res.remainingGaps[i].missingPeriods;
            }
          }

          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.88,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 10, 4),
                  child: Row(
                    children: [
                      const Icon(Icons.auto_awesome_rounded,
                          color: Color(0xFF0284C7)),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Kết quả chia lớp & Chọn GV cho chỗ thiếu',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '• Môn chính đã tự chia: ${res.generatedAssignments.length} dòng PCCM (${res.totalGeneratedPeriods} tiết).\n'
                          '• Chỗ còn thiếu cần chọn GV / môn phụ: ${res.remainingGaps.length} mục (${res.remainingGaps.fold<int>(0, (s, g) => s + g.missingPeriods)} tiết).',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: [
                          FilterChip(
                            label: const Text('Tăng giờ ở bước môn chính',
                                style: TextStyle(fontSize: 11.5)),
                            visualDensity: VisualDensity.compact,
                            selected: allowOvertimeInMainPass,
                            onSelected: (v) {
                              allowOvertimeInMainPass = v;
                              res = runDistribute();
                              autoPickDefaults();
                              setS(() {});
                            },
                          ),
                          FilterChip(
                            label: Text(
                              replaceExistingPccm
                                  ? 'Thay PCCM cũ'
                                  : 'Gộp thêm vào PCCM',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            visualDensity: VisualDensity.compact,
                            selected: replaceExistingPccm,
                            onSelected: (v) =>
                                setS(() => replaceExistingPccm = v),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Divider(height: 12),
                Expanded(
                  child: res.remainingGaps.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'Tuyệt vời! Các GV môn chính đã phủ kín 100% lớp theo khung định mức khối. Bấm "Áp dụng vào PCCM" để hoàn tất.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 13, color: cs.onSurfaceVariant),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          itemCount: res.remainingGaps.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 10),
                          itemBuilder: (_, idx) {
                            final g = res.remainingGaps[idx];
                            final canon = tkbCanonicalSubjectKey(g.subject);
                            final phId = 'placeholder_$canon';
                            final currentPick = pickedForGap[idx] ?? phId;

                            final sortedReal = List<TkbTeacherItem>.from(
                                realTeachers)
                              ..sort((a, b) {
                                final aCross = a.crossSubjects.any((cs) =>
                                        tkbCanonicalSubjectKey(cs) == canon)
                                    ? 0
                                    : 1;
                                final bCross = b.crossSubjects.any((cs) =>
                                        tkbCanonicalSubjectKey(cs) == canon)
                                    ? 0
                                    : 1;
                                if (aCross != bCross) {
                                  return aCross.compareTo(bCross);
                                }
                                final aLoad = liveLoads[a.id] ?? 0;
                                final bLoad = liveLoads[b.id] ?? 0;
                                final aUnder =
                                    aLoad < a.effectiveStandardPeriods ? 0 : 1;
                                final bUnder =
                                    bLoad < b.effectiveStandardPeriods ? 0 : 1;
                                if (aUnder != bUnder) {
                                  return aUnder.compareTo(bUnder);
                                }
                                return aLoad.compareTo(bLoad);
                              });

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    _tinyTag(
                                        g.cls.name, const Color(0xFF0284C7)),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        '${g.subject} • thiếu ${g.missingPeriods} tiết',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                DropdownButtonFormField<String>(
                                  value: currentPick,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText:
                                        'Chọn GV dạy môn phụ hoặc giữ chỗ',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                  ),
                                  items: [
                                    DropdownMenuItem(
                                      value: phId,
                                      child: Text(
                                        '[Chờ GV - ${g.subject}] (Giữ chỗ đủ khung lớp)',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFFD97706),
                                          fontWeight: FontWeight.w700,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    ...sortedReal.map((rt) {
                                      final load = liveLoads[rt.id] ?? 0;
                                      final isCross = rt.crossSubjects.any(
                                          (cs) =>
                                              tkbCanonicalSubjectKey(cs) ==
                                              canon);
                                      final tag = isCross
                                          ? 'KN'
                                          : (load < rt.effectiveStandardPeriods
                                              ? 'Còn dư ${rt.effectiveStandardPeriods - load}t'
                                              : 'Tăng giờ');
                                      return DropdownMenuItem(
                                        value: rt.id,
                                        child: Text(
                                          '${tkbCleanTeacherName(rt.name)} ($load/${rt.effectiveStandardPeriods}t • $tag)',
                                          style: const TextStyle(fontSize: 12),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      );
                                    }),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setS(() => pickedForGap[idx] = v);
                                    }
                                  },
                                ),
                              ],
                            );
                          },
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                  child: Row(
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Hủy'),
                      ),
                      const Spacer(),
                      FilledButton.icon(
                        icon: const Icon(Icons.check_rounded, size: 17),
                        label: const Text('Áp dụng vào PCCM'),
                        onPressed: () async {
                          final newPlaceholders = <String, TkbTeacherItem>{};
                          final teacherById = <String, TkbTeacherItem>{
                            for (final t in _teachers) t.id: t,
                          };
                          final gapGrouped = <String, List<TkbCurriculumGap>>{};
                          final gapMeta = <String,
                              ({
                                String tid,
                                String tName,
                                String subject,
                                String grade,
                                int periods,
                              })>{};

                          for (int i = 0; i < res.remainingGaps.length; i++) {
                            final g = res.remainingGaps[i];
                            final canon = tkbCanonicalSubjectKey(g.subject);
                            final tid = pickedForGap[i] ?? 'placeholder_$canon';
                            String tName;
                            if (tid.startsWith('placeholder_')) {
                              tName = '[Chờ GV - ${g.subject}]';
                              if (!teacherById.containsKey(tid)) {
                                newPlaceholders[tid] = TkbTeacherItem(
                                  id: tid,
                                  name: tName,
                                  displayName: 'Chờ GV',
                                  standardPeriodsPerWeek: 30,
                                  maxPeriodsPerWeek: 35,
                                  isPlaceholder: true,
                                );
                              }
                            } else {
                              tName = tkbCleanTeacherName(
                                  teacherById[tid]?.name ?? '');
                            }
                            final k =
                                '$tid|${g.subject}|${g.cls.grade}|${g.missingPeriods}';
                            gapGrouped.putIfAbsent(k, () => []).add(g);
                            gapMeta[k] = (
                              tid: tid,
                              tName: tName,
                              subject: g.subject,
                              grade: g.cls.grade,
                              periods: g.missingPeriods,
                            );
                          }

                          final gapAssignments = <TkbAssignment>[];
                          int seq = 0;
                          for (final entry in gapGrouped.entries) {
                            final meta = gapMeta[entry.key]!;
                            final cIds = entry.value
                                .map((e) => e.cls.id)
                                .toSet()
                                .toList();
                            final gradeAllIds = _classes
                                .where((c) => c.grade == meta.grade)
                                .map((c) => c.id)
                                .toSet();
                            final isFullGrade = gradeAllIds.isNotEmpty &&
                                cIds.length == gradeAllIds.length &&
                                cIds.every(gradeAllIds.contains);
                            final spLbl = tkbSplitCurriculumLabel(meta.subject);
                            gapAssignments.add(TkbAssignment(
                              id: 'gapm_${DateTime.now().millisecondsSinceEpoch}_${seq++}',
                              teacherId: meta.tid,
                              teacherName: meta.tName,
                              subject: spLbl.subject,
                              subSubject: spLbl.subSubject,
                              grade: meta.grade,
                              classIds: isFullGrade ? const [] : cIds,
                              periodsPerWeek: meta.periods,
                            ));
                          }

                          setState(() {
                            if (_gradeCurricula.isEmpty) {
                              for (final g in _allGrades) {
                                _gradeCurricula.add(
                                    TkbGradeCurriculumRule.presetGdpt2018(g));
                              }
                              _gradeCurricula
                                  .sort((a, b) => a.grade.compareTo(b.grade));
                            }
                            for (final ph in newPlaceholders.values) {
                              if (!_teachers.any((t) => t.id == ph.id)) {
                                _teachers.add(ph);
                              }
                            }
                            final combined = [
                              ...res.generatedAssignments,
                              ...gapAssignments,
                            ];
                            if (replaceExistingPccm) {
                              _assignments = combined;
                            } else {
                              _assignments.addAll(combined);
                            }
                            _pccmSubTab = 0;
                          });
                          await _persistDraft();
                          if (ctx.mounted) Navigator.pop(ctx);
                          _toast(
                              'Đã tạo ${res.generatedAssignments.length + gapAssignments.length} dòng PCCM từ Môn chính & chỗ thiếu!');
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _miniStatButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    required ColorScheme cs,
    required bool isDark,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withValues(alpha: isDark ? 0.5 : 0.7),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: cs.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: cs.primary),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Icon(Icons.tune_rounded, size: 15, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  Widget _tinyTag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Color _schoolRoleColor(String role) {
    switch (role) {
      case 'principal':
        return const Color(0xFFEF4444); // Đỏ - Hiệu trưởng
      case 'vice_principal':
      case 'vice_principal_branch':
        return const Color(0xFFF97316); // Cam đậm - Phó HT
      case 'tpt':
        return const Color(0xFF14B8A6); // Ngọc lam - TPT Đội
      case 'dept_head':
        return const Color(0xFFEC4899); // Hồng đậm - Tổ trưởng
      case 'dept_deputy':
        return const Color(0xFF06B6D4); // Xanh cyan - Tổ phó
      default:
        return const Color(0xFF64748B);
    }
  }

  IconData _schoolRoleIcon(String role) {
    switch (role) {
      case 'principal':
        return Icons.workspace_premium_rounded;
      case 'vice_principal':
      case 'vice_principal_branch':
        return Icons.shield_rounded;
      case 'tpt':
        return Icons.flag_rounded;
      case 'dept_head':
        return Icons.groups_rounded;
      case 'dept_deputy':
        return Icons.group_rounded;
      default:
        return Icons.badge_rounded;
    }
  }

  String _homeroomClassNameFor(TkbTeacherItem t) {
    if (t.homeroomClassId.isNotEmpty) {
      for (final c in _classes) {
        if (c.id == t.homeroomClassId) return c.name;
      }
    }
    final clean = tkbCleanTeacherName(t.name).toLowerCase();
    for (final c in _classes) {
      if (c.homeroomTeacherId.isNotEmpty && c.homeroomTeacherId == t.id) {
        return c.name;
      }
      if (clean.isNotEmpty &&
          c.homeroomTeacherName.isNotEmpty &&
          tkbCleanTeacherName(c.homeroomTeacherName).toLowerCase() == clean) {
        return c.name;
      }
    }
    return '';
  }

  Color? _teacherRoleAccentColor(TkbTeacherItem t) {
    if (t.schoolRole.isNotEmpty) return _schoolRoleColor(t.schoolRole);
    if (_homeroomClassNameFor(t).isNotEmpty) return const Color(0xFFF59E0B);
    if (t.extraReductionPeriods > 0) return const Color(0xFF64748B);
    return null;
  }

  Widget _roleTag(String text, Color color, {IconData? icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.55), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11.5, color: color),
            const SizedBox(width: 3.5),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLiveFeasibilityBanner(ColorScheme cs, bool isDark) {
    final report = TimetableSolverService.estimateSetupFeasibility(
      classes: _classes,
      teachers: _teachers,
      assignments: _assignments,
      slotConfig: _slotConfig,
      constraints: _constraints,
      teacherRules: _teacherRules,
      resourceRules: _resourceRules,
      activeTerm: _activeTerm,
    );

    if (report.status == 'empty') return const SizedBox.shrink();

    final Color accent;
    final IconData statusIcon;
    final String statusBadge;
    if (report.status == 'infeasible') {
      accent = const Color(0xFFEF4444);
      statusIcon = Icons.error_outline_rounded;
      statusBadge = 'Không đạt 100%';
    } else if (report.status == 'tight') {
      accent = const Color(0xFFF59E0B);
      statusIcon = Icons.warning_amber_rounded;
      statusBadge = 'Khít ràng buộc';
    } else {
      accent = const Color(0xFF10B981);
      statusIcon = Icons.verified_rounded;
      statusBadge = 'Khả thi tốt';
    }

    final fillPct = report.totalFrameSlots > 0
        ? ((report.totalRequiredPeriods * 100) / report.totalFrameSlots)
            .clamp(0, 999)
            .round()
        : 0;
    final String minImpactShort;
    if (report.hardDeficitPeriods > 0) {
      minImpactShort = 'Thiếu ≥ ${report.hardDeficitPeriods}t';
    } else if (report.softRelaxPeriods > 0) {
      minImpactShort = 'Nới ≥ ${report.softRelaxPeriods}t';
    } else {
      minImpactShort = '0 vi phạm';
    }

    final showDetails = _feasibilityExpanded || report.impacts.isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: isDark
            ? Color.alphaBlend(accent.withOpacity(0.11), const Color(0xFF0F172A))
            : Color.alphaBlend(accent.withOpacity(0.06), Colors.white),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withOpacity(isDark ? 0.45 : 0.35)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () =>
            setState(() => _feasibilityExpanded = !_feasibilityExpanded),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(statusIcon, size: 18, color: accent),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Dự báo xếp TKB (tức thì)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: accent.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      statusBadge,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _feasibilityExpanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: cs.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                report.headline,
                style: TextStyle(
                  fontSize: 11.5,
                  color: cs.onSurface.withOpacity(0.86),
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _feasibilityKpiTile(
                    label: 'Ước lượng cách xếp',
                    value: report.estimatedSolutionsLabel,
                    accent: accent,
                    isDark: isDark,
                  ),
                  const SizedBox(width: 6),
                  _feasibilityKpiTile(
                    label: 'Mật độ khung',
                    value:
                        '${report.totalRequiredPeriods}/${report.totalFrameSlots}t ($fillPct%)',
                    accent: const Color(0xFF38BDF8),
                    isDark: isDark,
                  ),
                  const SizedBox(width: 6),
                  _feasibilityKpiTile(
                    label: 'Ảnh hưởng tối thiểu',
                    value: minImpactShort,
                    accent: report.hardDeficitPeriods > 0
                        ? const Color(0xFFEF4444)
                        : (report.softRelaxPeriods > 0
                            ? const Color(0xFFF59E0B)
                            : const Color(0xFF10B981)),
                    isDark: isDark,
                  ),
                ],
              ),
              if (showDetails && report.impacts.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.black.withOpacity(0.24)
                        : Colors.white.withOpacity(0.75),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: cs.outlineVariant.withOpacity(0.5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ảnh hưởng tối thiểu nếu giữ nguyên cấu hình:',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 5),
                      for (final imp in (_feasibilityExpanded
                          ? report.impacts
                          : report.impacts.take(3)))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Icon(
                                  imp.severity == 'hard'
                                      ? Icons.cancel_rounded
                                      : Icons.info_outline_rounded,
                                  size: 13,
                                  color: imp.severity == 'hard'
                                      ? const Color(0xFFEF4444)
                                      : const Color(0xFFF59E0B),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(
                                        text: '${imp.title}: ',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      TextSpan(text: imp.detail),
                                    ],
                                  ),
                                  style: TextStyle(
                                    fontSize: 11,
                                    height: 1.3,
                                    color: cs.onSurface.withOpacity(0.88),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (!_feasibilityExpanded && report.impacts.length > 3)
                        Text(
                          '+ ${report.impacts.length - 3} mục khác (chạm để xem đầy đủ)',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: accent,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _feasibilityKpiTile({
    required String label,
    required String value,
    required Color accent,
    required bool isDark,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withOpacity(0.05)
              : Colors.white.withOpacity(0.85),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: accent.withOpacity(0.28)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white60 : Colors.black54,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPresetSegmentCard({
    required String title,
    required String sub,
    required bool selected,
    required bool isDark,
    required ColorScheme cs,
    required VoidCallback onTap,
  }) {
    const sky = Color(0xFF0EA5E9);
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? sky.withOpacity(isDark ? 0.22 : 0.14)
                : (isDark
                    ? Colors.white.withOpacity(0.04)
                    : const Color(0xFFF8FAFC)),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected ? sky : cs.outlineVariant.withOpacity(0.65),
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selected) ...[
                    const Icon(Icons.check_circle_rounded,
                        size: 13, color: sky),
                    const SizedBox(width: 3),
                  ],
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: selected ? sky : cs.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.8,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConstraintsTab(ColorScheme cs, bool isDark) {
    final activeCnt = _slotConfig.activeSessionCount;
    final lockedCnt = _slotConfig.lockedSessionCount;
    final unlockedLabels = _slotConfig.unlockedActiveLabels;
    final slotSubtitle = lockedCnt > 0
        ? '$activeCnt buổi học • Khóa cứng $lockedCnt • Linh hoạt: ${unlockedLabels.join(", ")}'
        : '$activeCnt buổi học • Chưa khóa cứng buổi nào';

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 28),
      children: [
        // 0. DỰ BÁO KHẢ NĂNG XẾP TKB TỨC THÌ
        _buildLiveFeasibilityBanner(cs, isDark),

        // 1. KHUNG NGÀY & TIẾT XẾP TKB (GIAO DIỆN MỚI GỌN ĐẸP + KHÓA CỨNG BUỔI HỌC)
        Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ExpansionTile(
            initiallyExpanded: true,
            leading: const Icon(Icons.calendar_view_week_rounded,
                color: Color(0xFF0284C7)),
            title: const Text(
              '1. Khung Ngày & Tiết học',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
            subtitle: Text(
              slotSubtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            children: [
              // Thanh chọn mẫu nhanh 3 cột đều đẹp
              Row(
                children: [
                  _buildPresetSegmentCard(
                    title: 'Lệch T7',
                    sub: 'C.T2-3 • S.T3-7',
                    selected: _slotConfig.presetId == 'truong_lech_t7',
                    isDark: isDark,
                    cs: cs,
                    onTap: () async {
                      setState(() =>
                          _slotConfig = TkbSlotConfig.presetSchoolCustomSat());
                      await _persistDraft();
                    },
                  ),
                  const SizedBox(width: 6),
                  _buildPresetSegmentCard(
                    title: 'Sáng T2–T7',
                    sub: '1 buổi • 5 tiết',
                    selected: _slotConfig.presetId == 'sang_t2_t7',
                    isDark: isDark,
                    cs: cs,
                    onTap: () async {
                      setState(() =>
                          _slotConfig = TkbSlotConfig.presetMorningMonSat());
                      await _persistDraft();
                    },
                  ),
                  const SizedBox(width: 6),
                  _buildPresetSegmentCard(
                    title: '2 buổi T2–T6',
                    sub: 'Nghỉ Thứ 7',
                    selected: _slotConfig.presetId == 'hai_buoi_t2_t6',
                    isDark: isDark,
                    cs: cs,
                    onTap: () async {
                      setState(() => _slotConfig =
                          TkbSlotConfig.presetTwoSessionsMonFri());
                      await _persistDraft();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Thanh hướng dẫn & nút Khóa nhanh buổi học
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0C4A6E).withOpacity(0.28)
                      : const Color(0xFFF0F9FF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFF0EA5E9).withOpacity(0.32),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.lock_clock_rounded,
                        size: 16, color: Color(0xFF0EA5E9)),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Khóa cứng buổi học (cả trường học/nghỉ cùng nhau)',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Tích 🔒 để học kín buổi. Bắt buộc mở ≥ 1 buổi có tiết (lệch tối đa buổi đó).',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () async {
                        setState(() {
                          if (_slotConfig.unlockedActiveSessionCount <= 1 &&
                              _slotConfig.lockedSessionCount > 0) {
                            _slotConfig = _slotConfig.unlockAllSessions();
                          } else {
                            _slotConfig = _slotConfig.lockAllExceptShortest();
                          }
                        });
                        await _persistDraft();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0EA5E9).withOpacity(0.16),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                              color: const Color(0xFF0EA5E9).withOpacity(0.45)),
                        ),
                        child: Text(
                          (_slotConfig.unlockedActiveSessionCount <= 1 &&
                                  _slotConfig.lockedSessionCount > 0)
                              ? 'Mở hết'
                              : 'Khóa nhanh',
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0EA5E9),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              // Bảng ma trận Sáng / Chiều gọn đẹp
              Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A).withOpacity(0.65)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: cs.outlineVariant.withOpacity(0.6)),
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withOpacity(0.05)
                            : Colors.black.withOpacity(0.03),
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(11)),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 44,
                            child: Text(
                              'Thứ',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.wb_sunny_rounded,
                                    size: 13,
                                    color: Colors.amber.shade600),
                                const SizedBox(width: 4),
                                Text(
                                  'Buổi Sáng',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.nights_stay_rounded,
                                    size: 13,
                                    color: Colors.indigo.shade300),
                                const SizedBox(width: 4),
                                Text(
                                  'Buổi Chiều',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (int d = 2; d <= 7; d++) _buildDaySlotRow(d, cs),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // Lệch tiết Sáng Thứ 7 theo Khối + Tổng tiết/tuần trực quan
              if (_allGrades.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF1E293B).withOpacity(0.75)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(11),
                    border:
                        Border.all(color: cs.outlineVariant.withOpacity(0.55)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.tune_rounded,
                              size: 14, color: Color(0xFF0EA5E9)),
                          const SizedBox(width: 5),
                          const Expanded(
                            child: Text(
                              'Sáng Thứ 7 theo Khối & Tổng khung/tuần',
                              style: TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      Row(
                        children: [
                          for (int i = 0; i < _allGrades.length; i++) ...[
                            if (i > 0) const SizedBox(width: 6),
                            Expanded(
                                child: _gradeSatStepper(_allGrades[i], cs)),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),

              // Cụm tiết cố định toàn trường (Chào cờ & SHL)
              Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withOpacity(0.03)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(11),
                  border:
                      Border.all(color: cs.outlineVariant.withOpacity(0.55)),
                ),
                child: Column(
                  children: [
                    SwitchListTile(
                      dense: true,
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 10),
                      secondary: const Icon(Icons.flag_rounded,
                          size: 18, color: Color(0xFFEF4444)),
                      title: const Text(
                        'Cố định Chào cờ',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${tkbDayShort(_slotConfig.chaoCoDay)} • ${tkbSessionLabel(_slotConfig.chaoCoSession)} Tiết ${_slotConfig.chaoCoPeriod}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      value: _slotConfig.enableChaoCo,
                      onChanged: (v) async {
                        setState(() => _slotConfig =
                            _slotConfig.copyWith(enableChaoCo: v));
                        await _persistDraft();
                      },
                    ),
                    Divider(
                        height: 1, color: cs.outlineVariant.withOpacity(0.45)),
                    SwitchListTile(
                      dense: true,
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 10),
                      secondary: const Icon(Icons.groups_rounded,
                          size: 18, color: Color(0xFF10B981)),
                      title: const Text(
                        'Cố định Sinh hoạt lớp',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${tkbDayShort(_slotConfig.shlDay)} • ${tkbSessionLabel(_slotConfig.shlSession)} Tiết ${_slotConfig.shlPeriod}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      value: _slotConfig.enableShl,
                      onChanged: (v) async {
                        setState(() =>
                            _slotConfig = _slotConfig.copyWith(enableShl: v));
                        await _persistDraft();
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // 2. ĐỊNH MỨC MÔN HỌC THEO KHỐI (NỀN TẢNG XẾP ĐỦ 100% MÔN/TIẾT CHO LỚP)
        Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ExpansionTile(
            leading: const Icon(Icons.school_rounded, color: Color(0xFF059669)),
            title: Text(
              '2. Định mức môn học theo Khối (${_gradeCurricula.length})',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
            subtitle: const Text(
              'Khối nào học môn gì & bao nhiêu tiết/tuần để xếp đủ 100% cho mọi lớp',
              style: TextStyle(fontSize: 11.5),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      final targetGrades = _allGrades.isNotEmpty
                          ? _allGrades
                          : ['6', '7', '8', '9'];
                      setState(() {
                        for (final g in targetGrades) {
                          if (!_gradeCurricula.any((r) => r.grade == g)) {
                            _gradeCurricula.add(
                                TkbGradeCurriculumRule.presetGdpt2018(g));
                          }
                        }
                        _gradeCurricula
                            .sort((a, b) => a.grade.compareTo(b.grade));
                      });
                      await _persistDraft();
                      _toast(
                          'Đã nạp khung định mức GDPT 2018 cho ${targetGrades.length} khối.');
                    },
                    icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                    label: const Text('Nạp chuẩn GDPT 2018',
                        style: TextStyle(fontSize: 12)),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _showGradeCurriculumEditorSheet(),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Thêm / Sửa khối',
                        style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (_gradeCurricula.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    'Chưa thiết lập định mức khối. Bấm "Nạp chuẩn GDPT 2018" để tự tạo cho các khối hiện có rồi chỉnh lại theo trường bạn.',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ),
              for (final gr in _gradeCurricula)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  onTap: () => _showGradeCurriculumEditorSheet(editing: gr),
                  title: Text(
                    'Khối ${gr.grade} • Tối đa ${gr.maxTotalPeriodsPerWeek == 0 ? "KGH" : "${gr.maxTotalPeriodsPerWeek} tiết/tuần"}',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${gr.subjectPeriods.length} môn quy định (${gr.sumConfiguredSubjects(_activeTerm)}t môn học + cố định)',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_rounded, size: 18),
                        onPressed: () =>
                            _showGradeCurriculumEditorSheet(editing: gr),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline_rounded,
                            size: 19, color: Colors.redAccent),
                        onPressed: () async {
                          setState(() => _gradeCurricula
                              .removeWhere((x) => x.grade == gr.grade));
                          await _persistDraft();
                        },
                      ),
                    ],
                  ),
                ),
              Builder(builder: (_) {
                final issues = TimetableSolverService.auditGradeCurricula(
                  classes: _classes,
                  assignments: _assignments,
                  gradeCurricula: _gradeCurricula,
                  slotConfig: _slotConfig,
                  activeTerm: _activeTerm,
                );
                if (issues.isEmpty) return const SizedBox.shrink();
                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: isDark ? 0.16 : 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: Colors.amber.withValues(alpha: 0.45)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Đối soát PCCM (${tkbTermShortLabel(_activeTerm)}): ${issues.length} chênh lệch định mức khối',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      for (final msg in issues.take(6))
                        Text('• $msg', style: const TextStyle(fontSize: 11.5)),
                      if (issues.length > 6)
                        Text('... và ${issues.length - 6} mục khác.',
                            style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),

        // 3. LỊCH BẬN GV, HỌP TỔ (SHCM) & PHÒNG/SÂN DÙNG CHUNG
        Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ExpansionTile(
            leading: const Icon(Icons.event_busy_rounded,
                color: Color(0xFFEA580C)),
            title: Text(
              '3. Lịch bận GV, Họp Tổ & Phòng dùng chung (${_teacherRules.length + _constraints.deptMeetingRules.length + _resourceRules.length})',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
            subtitle: const Text(
              'Ràng buộc bận riêng của GV, lịch SHCM theo tổ, tránh trùng Phòng Tin / Sân TD',
              style: TextStyle(fontSize: 11.5),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            children: [
              // 3a. Ràng buộc riêng GV
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Lịch bận / Chỉ dạy của GV (${_teacherRules.length})',
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact),
                    onPressed: _showAddTeacherRuleSheet,
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label:
                        const Text('Thêm GV', style: TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
              if (_teacherRules.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 8),
                  child: Text(
                    'Chưa có ràng buộc riêng nào.',
                    style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                  ),
                ),
              for (final r in _teacherRules)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(tkbCleanTeacherName(r.teacherName),
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w700)),
                  subtitle: Text(r.describe(),
                      style: const TextStyle(fontSize: 11.5)),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline_rounded,
                        size: 18, color: Colors.redAccent),
                    onPressed: () async {
                      setState(() =>
                          _teacherRules.removeWhere((x) => x.id == r.id));
                      await _persistDraft();
                    },
                  ),
                ),
              const Divider(height: 16),

              // 3b. Lịch SHCM theo tổ
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Lịch SHCM theo Tổ chuyên môn (${_constraints.deptMeetingRules.length})',
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact),
                    onPressed: _showAddDeptMeetingSheet,
                    icon: const Icon(Icons.groups_rounded, size: 16),
                    label: const Text('Thêm lịch Tổ',
                        style: TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
              if (_constraints.deptMeetingRules.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 8),
                  child: Text(
                    'VD: Tổ KHTN trống Chiều T4 để họp tổ, dự giờ.',
                    style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                  ),
                ),
              for (final dm in _constraints.deptMeetingRules)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(dm.name,
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w700)),
                  subtitle: Text(dm.describe(),
                      style: const TextStyle(fontSize: 11.5)),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline_rounded,
                        size: 18, color: Colors.redAccent),
                    onPressed: () async {
                      final next = _constraints.deptMeetingRules
                          .where((x) => x.id != dm.id)
                          .toList();
                      setState(() => _constraints =
                          _constraints.copyWith(deptMeetingRules: next));
                      await _persistDraft();
                    },
                  ),
                ),
              const Divider(height: 16),

              // 3c. Phòng bộ môn / Sân tập dùng chung
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Phòng bộ môn / Sân tập dùng chung (${_resourceRules.length})',
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact),
                    onPressed: _showAddResourceRuleSheet,
                    icon: const Icon(Icons.meeting_room_rounded, size: 16),
                    label: const Text('Thêm phòng',
                        style: TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
              if (_resourceRules.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'VD: Phòng Tin học (tối đa 1 lớp/tiết), Sân Thể dục (tối đa 2 lớp/tiết).',
                    style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                  ),
                ),
              for (final rr in _resourceRules)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                      '${rr.name} (Tối đa ${rr.maxConcurrent} cùng tiết)',
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    rr.type == 'subject'
                        ? 'Môn: ${rr.subjects.join(', ')}'
                        : 'Nhóm GV (${rr.teacherIds.length} người)',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline_rounded,
                        size: 18, color: Colors.redAccent),
                    onPressed: () async {
                      setState(() =>
                          _resourceRules.removeWhere((x) => x.id == rr.id));
                      await _persistDraft();
                    },
                  ),
                ),
            ],
          ),
        ),

        // 4. BGH, NGÀY NGHỈ GV & MÔN KIỂM TRA > 45 PHÚT
        Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ExpansionTile(
            leading: const Icon(Icons.manage_accounts_rounded,
                color: Color(0xFF7C3AED)),
            title: const Text(
              '4. BGH, Ngày nghỉ GV & Môn KT > 45 phút',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
            subtitle: const Text(
              'Tự nhặt BGH/TT/TP, ưu tiên ngày nghỉ, con nhỏ/thai sản & môn cần tiết đôi',
              style: TextStyle(fontSize: 11.5),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            children: [
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Hạn chế Tiết 1 & Tiết cuối cho Ban Giám hiệu (BGH)',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  _constraints.managerTeacherIds.isEmpty
                      ? 'Chưa chọn danh sách GV thuộc BGH'
                      : 'Đang áp dụng cho ${_constraints.managerTeacherIds.length} thành viên BGH',
                  style: const TextStyle(fontSize: 11.5),
                ),
                value: _constraints.avoidFirstLastForManagers,
                onChanged: (v) async {
                  setState(() => _constraints =
                      _constraints.copyWith(avoidFirstLastForManagers: v));
                  await _persistDraft();
                },
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: () async {
                        final detected =
                            TimetableSolverService.autoDetectSchoolRoles(
                          teachers: _teachers,
                          classes: _classes,
                          assignments: _assignments,
                          existingManagerIds: _constraints.managerTeacherIds,
                          activeTerm: _activeTerm,
                        );
                        setState(() {
                          _teachers = detected.updatedTeachers;
                          _constraints = _constraints.copyWith(
                            managerTeacherIds: detected.managerIds,
                          );
                        });
                        await _persistDraft();
                        _toast(
                          'Đã tự nhặt: ${detected.bghCount} BGH, ${detected.headCount} Tổ trưởng, ${detected.deputyCount} Tổ phó.',
                        );
                      },
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                      label: const Text('Tự nhặt BGH / TT / TP',
                          style: TextStyle(fontSize: 11.5)),
                    ),
                    if (_constraints.avoidFirstLastForManagers)
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact),
                        onPressed: _showSelectManagersDialog,
                        icon:
                            const Icon(Icons.manage_accounts_rounded, size: 16),
                        label: Text(
                          'Chọn BGH (${_constraints.managerTeacherIds.length})',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 16),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Tự bố trí ít nhất 1 ngày nghỉ trọn vẹn / tuần cho GV',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  _constraints.priorityDayOffTeacherIds.isEmpty
                      ? 'Thuật toán tự chọn ngày nghỉ dễ xếp nhất cho từng GV'
                      : 'Ưu tiên cao cho ${_constraints.priorityDayOffTeacherIds.length} GV đã chọn',
                  style: const TextStyle(fontSize: 11.5),
                ),
                value: _constraints.preferTeacherDayOff,
                onChanged: (v) async {
                  setState(() => _constraints =
                      _constraints.copyWith(preferTeacherDayOff: v));
                  await _persistDraft();
                },
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  children: [
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact),
                      onPressed: () => _showSelectTeachersMultiDialog(
                        title: 'GV ưu tiên có ngày nghỉ trọn vẹn',
                        currentIds: _constraints.priorityDayOffTeacherIds,
                        onSave: (ids) async {
                          setState(() => _constraints = _constraints.copyWith(
                              priorityDayOffTeacherIds: ids));
                          await _persistDraft();
                        },
                      ),
                      icon: const Icon(Icons.event_available_rounded, size: 16),
                      label: Text(
                        'Ưu tiên ngày nghỉ (${_constraints.priorityDayOffTeacherIds.length})',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact),
                      onPressed: () => _showSelectTeachersMultiDialog(
                        title: 'GV thai sản / nuôi con nhỏ < 12 tháng',
                        currentIds: _constraints.priorityCareTeacherIds,
                        onSave: (ids) async {
                          setState(() => _constraints = _constraints.copyWith(
                              priorityCareTeacherIds: ids));
                          await _persistDraft();
                        },
                      ),
                      icon: const Icon(Icons.child_friendly_rounded, size: 16),
                      label: Text(
                        'Con nhỏ / Thai sản (${_constraints.priorityCareTeacherIds.length})',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 16),
              const Text(
                'Môn KT > 45 phút (tự xếp 1 cặp 2 tiết liền/tuần):',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: _constraints.autoDoubleSubjects.isEmpty
                        ? Text(
                            'Chưa chọn môn nào',
                            style: TextStyle(
                                fontSize: 11.5, color: cs.onSurfaceVariant),
                          )
                        : Wrap(
                            spacing: 5,
                            runSpacing: 4,
                            children: [
                              for (final sub in _constraints.autoDoubleSubjects)
                                InputChip(
                                  label: Text(sub,
                                      style: const TextStyle(fontSize: 11)),
                                  visualDensity: VisualDensity.compact,
                                  onDeleted: () async {
                                    final next = List<String>.from(
                                        _constraints.autoDoubleSubjects)
                                      ..remove(sub);
                                    setState(() => _constraints =
                                        _constraints.copyWith(
                                            autoDoubleSubjects: next));
                                    await _persistDraft();
                                  },
                                ),
                            ],
                          ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    onPressed: _showAutoDoubleSubjectsPickerSheet,
                    icon: const Icon(Icons.checklist_rounded, size: 16),
                    label: Text(
                      'Chọn môn (${_constraints.autoDoubleSubjects.length})',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // 5. CÀI ĐẶT NÂNG CAO (ĐÃ TỰ TỐI ƯU MẶC ĐỊNH — THU GỌN)
        Card(
          margin: EdgeInsets.zero,
          child: ExpansionTile(
            initiallyExpanded: false,
            leading:
                const Icon(Icons.tune_rounded, color: Color(0xFF64748B)),
            title: const Text(
              '5. Cài đặt nâng cao (Đã tự tối ưu mặc định)',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
            subtitle: const Text(
              'Nguyên tắc sư phạm, y tế học đường, 2 điểm trường & giới hạn tiết/ngày đã bật chuẩn sẵn',
              style: TextStyle(fontSize: 11.5),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            children: [
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('2 điểm trường: cách tiết chuyển điểm',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _constraints.twoCampusTravelGap,
                onChanged: (v) async {
                  setState(() => _constraints =
                      _constraints.copyWith(twoCampusTravelGap: v));
                  await _persistDraft();
                },
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                    '2 điểm trường xa: 1 GV chỉ dạy 1 điểm / buổi',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _constraints.singleCampusPerTeacherSession,
                onChanged: (v) async {
                  setState(() => _constraints = _constraints.copyWith(
                      singleCampusPerTeacherSession: v));
                  await _persistDraft();
                },
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Chặn không xếp vượt định mức môn của khối',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _constraints.enforceGradeCurriculumCap,
                onChanged: (v) async {
                  setState(() => _constraints =
                      _constraints.copyWith(enforceGradeCurriculumCap: v));
                  await _persistDraft();
                },
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Lớp không trống tiết giữa buổi',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _constraints.noClassSessionGaps,
                onChanged: (v) async {
                  setState(() => _constraints =
                      _constraints.copyWith(noClassSessionGaps: v));
                  await _persistDraft();
                },
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                    'GDTC / GDQP&AN tránh Tiết 5 Sáng & Tiết 1 Chiều',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _constraints.peAvoidHotPeriods,
                onChanged: (v) async {
                  setState(() => _constraints =
                      _constraints.copyWith(peAvoidHotPeriods: v));
                  await _persistDraft();
                },
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('GDTC / GDQP&AN tối đa 1 tiết / ngày / lớp',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _constraints.peNoSameDay,
                onChanged: (v) async {
                  setState(() =>
                      _constraints = _constraints.copyWith(peNoSameDay: v));
                  await _persistDraft();
                },
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Ưu tiên ghép tiết đôi (KT / Thực hành)',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _constraints.preferDoublePeriods,
                onChanged: (v) async {
                  setState(() => _constraints =
                      _constraints.copyWith(preferDoublePeriods: v));
                  await _persistDraft();
                },
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Tiết đôi không vắt ngang giờ ra chơi lớn:',
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        ChoiceChip(
                          label: const Text('Tắt',
                              style: TextStyle(fontSize: 11)),
                          visualDensity: VisualDensity.compact,
                          selected: _constraints.longBreakAfterPeriod == 0,
                          onSelected: (_) async {
                            setState(() => _constraints = _constraints.copyWith(
                                longBreakAfterPeriod: 0));
                            await _persistDraft();
                          },
                        ),
                        ChoiceChip(
                          label: const Text('Sau Tiết 2',
                              style: TextStyle(fontSize: 11)),
                          visualDensity: VisualDensity.compact,
                          selected: _constraints.longBreakAfterPeriod == 2,
                          onSelected: (_) async {
                            setState(() => _constraints = _constraints.copyWith(
                                longBreakAfterPeriod: 2));
                            await _persistDraft();
                          },
                        ),
                        ChoiceChip(
                          label: const Text('Sau Tiết 3',
                              style: TextStyle(fontSize: 11)),
                          visualDensity: VisualDensity.compact,
                          selected: _constraints.longBreakAfterPeriod == 3,
                          onSelected: (_) async {
                            setState(() => _constraints = _constraints.copyWith(
                                longBreakAfterPeriod: 3));
                            await _persistDraft();
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                    'Không tách rời 2 tiết cùng môn trong 1 buổi',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _constraints.noSplitSameSubjectInSession,
                onChanged: (v) async {
                  setState(() => _constraints =
                      _constraints.copyWith(noSplitSameSubjectInSession: v));
                  await _persistDraft();
                },
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Chặn cứng vượt tối đa tiết cùng môn / ngày',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _constraints.hardCapSameSubjectPerDay,
                onChanged: (v) async {
                  setState(() => _constraints =
                      _constraints.copyWith(hardCapSameSubjectPerDay: v));
                  await _persistDraft();
                },
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                    'Không lặp cùng môn cả Sáng & Chiều cùng ngày',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _constraints.noSameSubjectBothSessions,
                onChanged: (v) async {
                  setState(() => _constraints =
                      _constraints.copyWith(noSameSubjectBothSessions: v));
                  await _persistDraft();
                },
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Dồn tiết lệch giữa các khối vào Sáng T7',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _constraints.putExtraGradePeriodsOnSaturday,
                onChanged: (v) async {
                  setState(() => _constraints =
                      _constraints.copyWith(putExtraGradePeriodsOnSaturday: v));
                  await _persistDraft();
                },
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Giảm tiết trống giữa buổi & gom buổi dạy GV',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _constraints.minimizeTeacherGaps,
                onChanged: (v) async {
                  setState(() => _constraints = _constraints.copyWith(
                        minimizeTeacherGaps: v,
                        compactTeacherSessions: v,
                      ));
                  await _persistDraft();
                },
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                    'Rải đều môn trong tuần & ưu tiên môn nặng buổi Sáng',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _constraints.spreadSubjectAcrossWeek,
                onChanged: (v) async {
                  setState(() => _constraints = _constraints.copyWith(
                        spreadSubjectAcrossWeek: v,
                        preferMorningForHeavySubjects: v,
                        avoidHeavyConsecutiveForClass: v,
                        balanceClassDailyLoad: v,
                      ));
                  await _persistDraft();
                },
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Tự gán GVCN cho Chào cờ & Sinh hoạt lớp',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _constraints.homeroomTeachesShl,
                onChanged: (v) async {
                  setState(() => _constraints =
                      _constraints.copyWith(homeroomTeachesShl: v));
                  await _persistDraft();
                },
              ),
              _intSettingRow(
                label: 'Tối đa tiết cùng 1 môn / ngày / lớp',
                value: _constraints.maxSameSubjectPerDay,
                minVal: 1,
                maxVal: 3,
                onChanged: (v) async {
                  setState(() => _constraints =
                      _constraints.copyWith(maxSameSubjectPerDay: v));
                  await _persistDraft();
                },
              ),
              _intSettingRow(
                label: 'Tối đa tiết / ngày mặc định của GV (0 = KGH)',
                value: _constraints.defaultMaxPeriodsPerDay,
                minVal: 0,
                maxVal: 8,
                onChanged: (v) async {
                  setState(() => _constraints =
                      _constraints.copyWith(defaultMaxPeriodsPerDay: v));
                  await _persistDraft();
                },
              ),
              _intSettingRow(
                label: 'Tối đa tiết liên tiếp / buổi của GV (0 = KGH)',
                value: _constraints.defaultMaxConsecutive,
                minVal: 0,
                maxVal: 5,
                onChanged: (v) async {
                  setState(() => _constraints =
                      _constraints.copyWith(defaultMaxConsecutive: v));
                  await _persistDraft();
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showAutoDoubleSubjectsPickerSheet() async {
    final allSubs = <String>{
      ...kCandidateAutoDoubleSubjects,
      ..._allSelectableSubjects,
      ..._constraints.autoDoubleSubjects,
    }.toList();
    final selected = Set<String>.from(_constraints.autoDoubleSubjects);
    String query = '';

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final filtered = query.trim().isEmpty
              ? allSubs
              : allSubs
                  .where((s) =>
                      s.toLowerCase().contains(query.trim().toLowerCase()))
                  .toList();
          final allChecked =
              allSubs.isNotEmpty && allSubs.every((s) => selected.contains(s));
          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              14,
              16,
              MediaQuery.of(ctx).viewInsets.bottom + 16,
            ),
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.72,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Chọn môn cần 2 tiết liên tục (KT > 45p)',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx, false),
                      ),
                    ],
                  ),
                  TextField(
                    decoration: const InputDecoration(
                      hintText: 'Tìm nhanh môn học...',
                      prefixIcon: Icon(Icons.search_rounded, size: 18),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (v) => setS(() => query = v),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(
                        'Đã chọn ${selected.length}/${allSubs.length} môn',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: () => setS(() {
                          if (allChecked) {
                            selected.clear();
                          } else {
                            selected.addAll(allSubs);
                          }
                        }),
                        icon: Icon(
                          allChecked
                              ? Icons.deselect_rounded
                              : Icons.select_all_rounded,
                          size: 16,
                        ),
                        label: Text(
                          allChecked ? 'Bỏ chọn tất cả' : 'Chọn tất cả',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 6),
                  Expanded(
                    child: ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final sub = filtered[i];
                        return CheckboxListTile(
                          dense: true,
                          value: selected.contains(sub),
                          title: Text(sub, style: const TextStyle(fontSize: 13)),
                          onChanged: (v) => setS(() {
                            if (v == true) {
                              selected.add(sub);
                            } else {
                              selected.remove(sub);
                            }
                          }),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Lưu danh sách môn'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (saved == true) {
      setState(() => _constraints =
          _constraints.copyWith(autoDoubleSubjects: selected.toList()));
      await _persistDraft();
    }
  }

  Future<void> _showSelectManagersDialog() async {
    final selected = Set<String>.from(_constraints.managerTeacherIds);
    final realTeachers =
        _teachers.where((t) => !t.isPlaceholder).toList()
          ..sort((a, b) =>
              tkbCleanTeacherName(a.name).compareTo(tkbCleanTeacherName(b.name)));
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text(
            'Chọn Ban Giám hiệu (BGH)',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          content: SizedBox(
            width: double.maxFinite,
            height: (MediaQuery.of(ctx).size.height * 0.52).clamp(220.0, 380.0).toDouble(),
            child: realTeachers.isEmpty
                ? const Center(child: Text('Chưa có danh sách giáo viên.'))
                : ListView.builder(
                    itemCount: realTeachers.length,
                    itemBuilder: (_, i) {
                      final t = realTeachers[i];
                      final checked = selected.contains(t.id);
                      return CheckboxListTile(
                        dense: true,
                        value: checked,
                        title: Text(
                          tkbCleanTeacherName(t.name),
                          style: const TextStyle(fontSize: 13),
                        ),
                        onChanged: (v) => setDlg(() {
                          if (v == true) {
                            selected.add(t.id);
                          } else {
                            selected.remove(t.id);
                          }
                        }),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      setState(() => _constraints =
          _constraints.copyWith(managerTeacherIds: selected.toList()));
      await _persistDraft();
    }
  }

  Future<void> _showSelectTeachersMultiDialog({
    required String title,
    required List<String> currentIds,
    required Future<void> Function(List<String> ids) onSave,
  }) async {
    final selected = Set<String>.from(currentIds);
    final realTeachers = _teachers.where((t) => !t.isPlaceholder).toList()
      ..sort((a, b) =>
          tkbCleanTeacherName(a.name).compareTo(tkbCleanTeacherName(b.name)));
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(title,
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: double.maxFinite,
            height: (MediaQuery.of(ctx).size.height * 0.56).clamp(240.0, 420.0).toDouble(),
            child: realTeachers.isEmpty
                ? const Center(child: Text('Chưa có danh sách giáo viên.'))
                : Column(
                    children: [
                      Row(
                        children: [
                          Text(
                            'Đã chọn ${selected.length}/${realTeachers.length} GV',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            onPressed: () => setDlg(() {
                              final allSelected = realTeachers
                                  .every((t) => selected.contains(t.id));
                              if (allSelected) {
                                selected.clear();
                              } else {
                                selected.addAll(realTeachers.map((t) => t.id));
                              }
                            }),
                            icon: Icon(
                              realTeachers.every((t) => selected.contains(t.id))
                                  ? Icons.deselect_rounded
                                  : Icons.select_all_rounded,
                              size: 16,
                            ),
                            label: Text(
                              realTeachers.every((t) => selected.contains(t.id))
                                  ? 'Bỏ chọn tất cả'
                                  : 'Chọn tất cả',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 6),
                      Expanded(
                        child: ListView.builder(
                          itemCount: realTeachers.length,
                          itemBuilder: (_, i) {
                            final t = realTeachers[i];
                            return CheckboxListTile(
                              dense: true,
                              value: selected.contains(t.id),
                              title: Text(tkbCleanTeacherName(t.name),
                                  style: const TextStyle(fontSize: 13)),
                              onChanged: (v) => setDlg(() {
                                if (v == true) {
                                  selected.add(t.id);
                                } else {
                                  selected.remove(t.id);
                                }
                              }),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Hủy')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Lưu')),
          ],
        ),
      ),
    );
    if (saved == true) {
      await onSave(selected.toList());
    }
  }

  Future<void> _showAddDeptMeetingSheet() async {
    final nameCtrl = TextEditingController(
        text: 'Tổ chuyên môn ${_constraints.deptMeetingRules.length + 1}');
    int selDay = 4;
    String selSession = 'afternoon';
    final selPeriods = <int>{};
    final selTeachers = <String>{};
    final realTeachers = _teachers.where((t) => !t.isPlaceholder).toList()
      ..sort((a, b) =>
          tkbCleanTeacherName(a.name).compareTo(tkbCleanTeacherName(b.name)));

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              16, 14, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.78,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Thêm lịch SHCM theo Tổ chuyên môn',
                        style: TextStyle(
                            fontSize: 15.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                    FilledButton(
                      onPressed: () {
                        if (nameCtrl.text.trim().isEmpty || selTeachers.isEmpty) {
                          _toast('Hãy nhập tên Tổ và chọn ít nhất 1 GV.',
                              isError: true);
                          return;
                        }
                        Navigator.pop(ctx, true);
                      },
                      child: const Text('Lưu'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên Tổ chuyên môn',
                    hintText: 'VD: Tổ KHTN, Tổ KHXH, Tổ Toán–Tin',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: selDay,
                        decoration: const InputDecoration(
                          labelText: 'Thứ',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (int d = 2; d <= 7; d++)
                            DropdownMenuItem(
                                value: d, child: Text(tkbDayLabel(d))),
                        ],
                        onChanged: (v) {
                          if (v != null) setSheet(() => selDay = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: selSession,
                        decoration: const InputDecoration(
                          labelText: 'Buổi',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                              value: 'morning', child: Text('Buổi Sáng')),
                          DropdownMenuItem(
                              value: 'afternoon', child: Text('Buổi Chiều')),
                        ],
                        onChanged: (v) {
                          if (v != null) setSheet(() => selSession = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Chọn tiết trống (bỏ trống tất cả = nghỉ cả buổi):',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  children: [
                    for (int p = 1; p <= 5; p++)
                      FilterChip(
                        label: Text('T$p', style: const TextStyle(fontSize: 12)),
                        selected: selPeriods.contains(p),
                        onSelected: (v) => setSheet(() {
                          if (v) {
                            selPeriods.add(p);
                          } else {
                            selPeriods.remove(p);
                          }
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Thành viên Tổ (${selTeachers.length} GV đã chọn):',
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: ListView.builder(
                    itemCount: realTeachers.length,
                    itemBuilder: (_, i) {
                      final t = realTeachers[i];
                      return CheckboxListTile(
                        dense: true,
                        value: selTeachers.contains(t.id),
                        title: Text(tkbCleanTeacherName(t.name),
                            style: const TextStyle(fontSize: 13)),
                        onChanged: (v) => setSheet(() {
                          if (v == true) {
                            selTeachers.add(t.id);
                          } else {
                            selTeachers.remove(t.id);
                          }
                        }),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved == true) {
      final sortedP = selPeriods.toList()..sort();
      final rule = TkbDeptMeetingRule(
        id: 'dm_${DateTime.now().millisecondsSinceEpoch}',
        name: nameCtrl.text.trim(),
        teacherIds: selTeachers.toList(),
        day: selDay,
        session: selSession,
        periods: sortedP,
      );
      final next = [..._constraints.deptMeetingRules, rule];
      setState(() =>
          _constraints = _constraints.copyWith(deptMeetingRules: next));
      await _persistDraft();
    }
  }

  Future<void> _updateSessionPeriods(int day, String session, int value) async {
    final nextDays = _slotConfig.days.map((d) {
      if (d.day != day) return d;
      return session == 'morning'
          ? d.copyWith(morningPeriods: value)
          : d.copyWith(afternoonPeriods: value);
    }).toList();
    setState(() {
      _slotConfig = _slotConfig
          .copyWith(presetId: 'custom', days: nextDays)
          .ensureValidLocks();
    });
    await _persistDraft();
  }

  Future<void> _toggleSessionLock(int day, String session) async {
    if (!_slotConfig.isSessionActive(day, session)) return;
    final currentlyLocked = _slotConfig.isSessionLocked(day, session);
    if (!currentlyLocked && !_slotConfig.canLockSession(day, session)) {
      _toast(
        'Phải bỏ tích ít nhất 1 buổi có tiết để các lớp linh hoạt (chỉ lệch tối đa 1 buổi).',
      );
      return;
    }
    final nextDays = _slotConfig.days.map((d) {
      if (d.day != day) return d;
      return session == 'morning'
          ? d.copyWith(lockMorning: !currentlyLocked)
          : d.copyWith(lockAfternoon: !currentlyLocked);
    }).toList();
    setState(() {
      _slotConfig = _slotConfig.copyWith(days: nextDays).ensureValidLocks();
    });
    await _persistDraft();
  }

  Widget _buildSessionCellPill({
    required int day,
    required String session,
    required int periods,
    required ColorScheme cs,
    required bool isDark,
  }) {
    if (periods <= 0) {
      return InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: () => _updateSessionPeriods(
            day, session, session == 'morning' ? 5 : 2),
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withOpacity(0.025)
                : Colors.black.withOpacity(0.025),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: cs.outlineVariant.withOpacity(0.35)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'Nghỉ',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurfaceVariant.withOpacity(0.65),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.add_circle_outline_rounded,
                size: 14,
                color: cs.onSurfaceVariant.withOpacity(0.65),
              ),
            ],
          ),
        ),
      );
    }

    final locked = _slotConfig.isSessionLocked(day, session);
    final mustStayUnlocked =
        !locked && !_slotConfig.canLockSession(day, session);
    final accent =
        locked ? const Color(0xFF0EA5E9) : const Color(0xFF10B981);

    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: accent.withOpacity(isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: accent.withOpacity(locked ? 0.65 : 0.50),
          width: locked ? 1.2 : 1,
        ),
      ),
      child: Row(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => _updateSessionPeriods(day, session, periods - 1),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(Icons.remove_rounded, size: 15, color: cs.onSurface),
            ),
          ),
          Expanded(
            child: Center(
              child: Text(
                '${periods}t',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  color: cs.onSurface,
                ),
              ),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: periods < 5
                ? () => _updateSessionPeriods(day, session, periods + 1)
                : null,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                Icons.add_rounded,
                size: 15,
                color: periods < 5
                    ? cs.onSurface
                    : cs.onSurfaceVariant.withOpacity(0.3),
              ),
            ),
          ),
          const SizedBox(width: 2),
          Tooltip(
            message: locked
                ? 'Đang khóa cứng (chạm để mở linh hoạt)'
                : (mustStayUnlocked
                    ? 'Buổi linh hoạt cuối cùng — không thể khóa thêm'
                    : 'Đang mở linh hoạt (chạm để khóa cứng)'),
            child: InkWell(
              borderRadius: BorderRadius.circular(7),
              onTap: () => _toggleSessionLock(day, session),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: locked
                      ? const Color(0xFF0EA5E9)
                      : accent.withOpacity(isDark ? 0.22 : 0.16),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(
                  locked
                      ? Icons.lock_rounded
                      : Icons.lock_open_rounded,
                  size: 13,
                  color: locked ? Colors.white : accent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDaySlotRow(int day, ColorScheme cs) {
    final spec = _slotConfig.daySpec(day);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: cs.outlineVariant.withOpacity(0.35)),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(
              'T$day',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: cs.onSurface,
              ),
            ),
          ),
          Expanded(
            child: _buildSessionCellPill(
              day: day,
              session: 'morning',
              periods: spec.morningPeriods,
              cs: cs,
              isDark: isDark,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _buildSessionCellPill(
              day: day,
              session: 'afternoon',
              periods: spec.afternoonPeriods,
              cs: cs,
              isDark: isDark,
            ),
          ),
        ],
      ),
    );
  }

  Widget _gradeSatStepper(String grade, ColorScheme cs) {
    final sat = _slotConfig.daySpec(7);
    final cur = sat.morningForGrade(grade);
    final totalWeek = _slotConfig.totalPeriodsForGrade(grade);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withOpacity(0.04) : Colors.white,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: cs.outlineVariant.withOpacity(0.7)),
      ),
      child: Column(
        children: [
          Text(
            'Khối $grade',
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 3),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(5),
                onTap: cur > 0
                    ? () async {
                        final nextOv =
                            Map<String, int>.from(sat.gradeMorningOverrides);
                        nextOv[grade] = cur - 1;
                        final nextDays = _slotConfig.days.map((d) {
                          return d.day == 7
                              ? d.copyWith(gradeMorningOverrides: nextOv)
                              : d;
                        }).toList();
                        setState(() => _slotConfig = _slotConfig
                            .copyWith(presetId: 'custom', days: nextDays)
                            .ensureValidLocks());
                        await _persistDraft();
                      }
                    : null,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(Icons.remove_circle_outline_rounded,
                      size: 16,
                      color: cur > 0
                          ? cs.onSurface
                          : cs.onSurfaceVariant.withOpacity(0.3)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '${cur}t',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w900),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(5),
                onTap: cur < 5
                    ? () async {
                        final nextOv =
                            Map<String, int>.from(sat.gradeMorningOverrides);
                        nextOv[grade] = cur + 1;
                        final nextDays = _slotConfig.days.map((d) {
                          return d.day == 7
                              ? d.copyWith(gradeMorningOverrides: nextOv)
                              : d;
                        }).toList();
                        setState(() => _slotConfig = _slotConfig
                            .copyWith(presetId: 'custom', days: nextDays)
                            .ensureValidLocks());
                        await _persistDraft();
                      }
                    : null,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(Icons.add_circle_outline_rounded,
                      size: 16,
                      color: cur < 5
                          ? cs.onSurface
                          : cs.onSurfaceVariant.withOpacity(0.3)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'Tổng ${totalWeek}t',
            style: TextStyle(
              fontSize: 9.8,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF0EA5E9).withOpacity(0.95),
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniStepper({
    required int value,
    required ValueChanged<int> onChanged,
    int minVal = 0,
    int maxVal = 5,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: value > minVal ? () => onChanged(value - 1) : null,
          child: const Padding(
            padding: EdgeInsets.all(4),
            child: Icon(Icons.remove_circle_outline_rounded, size: 18),
          ),
        ),
        SizedBox(
          width: 20,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
          ),
        ),
        InkWell(
          onTap: value < maxVal ? () => onChanged(value + 1) : null,
          child: const Padding(
            padding: EdgeInsets.all(4),
            child: Icon(Icons.add_circle_outline_rounded, size: 18),
          ),
        ),
      ],
    );
  }

  Widget _intSettingRow({
    required String label,
    required int value,
    required int minVal,
    required int maxVal,
    required ValueChanged<int> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style:
                    const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          ),
          _miniStepper(
            value: value,
            minVal: minVal,
            maxVal: maxVal,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // TAB 3: KẾT QUẢ XẾP TKB + CHỈNH TAY + XUẤT EXCEL / PDF / WORD
  // =========================================================================
  Widget _buildFeasibilityPreviewCard(ColorScheme cs, bool isDark) {
    final report = TimetableSolverService.analyzeFeasibilityBeforeSolve(
      classes: _classes,
      teachers: _teachers,
      assignments: _assignments,
      slotConfig: _slotConfig,
      constraints: _solveMode == 'pccm'
          ? _constraints.copyWith(enforceGradeCurriculumCap: false)
          : _constraints,
      teacherRules: _teacherRules,
      resourceRules: _resourceRules,
      activeTerm: _activeTerm,
    );
    final accent = report.hasHardBlocker
        ? const Color(0xFFDC2626)
        : (report.feasibilityPercent >= 88
            ? const Color(0xFF059669)
            : const Color(0xFFD97706));

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: _showFeasibilitySheet,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: isDark ? 0.14 : 0.07),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withValues(alpha: 0.45)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.calculate_rounded, size: 18, color: accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Dự trù khả thi (Toán học): ${report.feasibilityPercent}%',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                ),
                Text(
                  'Chi tiết ›',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              report.statusLabel,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface),
            ),
            const SizedBox(height: 5),
            for (final line in report.formulaSummary.take(3))
              Text(
                '• $line',
                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
              ),
            if (report.blockers.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(
                'Điểm nghẽn cứng đầu tiên: ${report.blockers.first}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFB91C1C),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _showFeasibilitySheet() {
    final report = TimetableSolverService.analyzeFeasibilityBeforeSolve(
      classes: _classes,
      teachers: _teachers,
      assignments: _assignments,
      slotConfig: _slotConfig,
      constraints: _solveMode == 'pccm'
          ? _constraints.copyWith(enforceGradeCurriculumCap: false)
          : _constraints,
      teacherRules: _teacherRules,
      resourceRules: _resourceRules,
      activeTerm: _activeTerm,
    );
    final accent = report.hasHardBlocker
        ? const Color(0xFFDC2626)
        : (report.feasibilityPercent >= 88
            ? const Color(0xFF059669)
            : const Color(0xFFD97706));

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          expand: false,
          builder: (ctx, sc) => ListView(
            controller: sc,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
            children: [
              Row(
                children: [
                  Icon(Icons.calculate_rounded, color: accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Dự trù khả thi trước khi xếp: ${report.feasibilityPercent}%',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              Text(
                report.statusLabel,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Chỉ số công thức kiểm tra nhanh (Nguyên lý Dirichlet & Công suất)',
                      style: TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    for (final s in report.formulaSummary)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text('• $s', style: const TextStyle(fontSize: 12)),
                      ),
                  ],
                ),
              ),
              if (report.blockers.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Điểm nghẽn cứng (${report.blockers.length}) — Bắt buộc sửa để đủ 100% tiết:',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFB91C1C),
                  ),
                ),
                const SizedBox(height: 6),
                for (final b in report.blockers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Text('• $b', style: const TextStyle(fontSize: 12)),
                  ),
              ],
              if (report.tightWarnings.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Cảnh báo sát trần (${report.tightWarnings.length}) — Dễ phải nới ràng buộc mềm:',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFB45309),
                  ),
                ),
                const SizedBox(height: 6),
                for (final w in report.tightWarnings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Text('• $w', style: const TextStyle(fontSize: 12)),
                  ),
              ],
              if (report.blockers.isEmpty && report.tightWarnings.isEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'Tất cả 5 bất đẳng thức công suất (Khung lớp, Khung GV, Trần tiết/ngày, Phòng/Sân dùng chung, Y tế GDTC) đều thông thoáng. Có thể bấm xếp TKB ngay!',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF047857),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildResultTab(ColorScheme cs, bool isDark) {
    final isAutoMode = _solveMode == 'auto';
    if (_entries.isEmpty) {
      // Màn hình khởi chạy chuyên nghiệp: chọn 1 trong 2 phương thức xếp rõ ràng
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          Text(
            'Chọn cách xếp Thời khóa biểu',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: cs.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${_classes.length} lớp • ${_teachers.length} giáo viên • ${_gradeCurricula.length} khối định mức • ${_assignments.length} dòng PCCM',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 12),

          // PHƯƠNG THỨC 1: TỪ LỚP & MÔN (KHÔNG CẦN PCCM TRƯỚC)
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _solveMode = 'auto'),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isAutoMode
                    ? const Color(0xFF059669)
                        .withValues(alpha: isDark ? 0.16 : 0.08)
                    : cs.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isAutoMode
                      ? const Color(0xFF059669)
                      : cs.outlineVariant,
                  width: isAutoMode ? 1.8 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        isAutoMode
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        color: isAutoMode
                            ? const Color(0xFF059669)
                            : cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Xếp tự động từ Lớp & Môn (Không cần PCCM)',
                          style: TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Chỉ cần danh sách Lớp, Định mức Môn theo khối và GV (môn chính, năng khiếu, kiêm nhiệm). Hệ thống tự chia đủ 100% môn/tiết cho từng lớp, cân bằng tổng tải GV, gom cùng khối, xếp TKB rồi tự xuất Bảng PCCM.',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                  if (isAutoMode) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 5,
                      children: [
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('Ưu tiên GVCN',
                              style: TextStyle(fontSize: 11)),
                          selected: _optKeepGvcn,
                          onSelected: (v) => setState(() => _optKeepGvcn = v),
                        ),
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('HT gánh thêm',
                              style: TextStyle(fontSize: 11)),
                          selected: _optAllowExtraPrincipal,
                          onSelected: (v) =>
                              setState(() => _optAllowExtraPrincipal = v),
                        ),
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('Phó HT gánh thêm',
                              style: TextStyle(fontSize: 11)),
                          selected: _optAllowExtraVicePrincipal,
                          onSelected: (v) =>
                              setState(() => _optAllowExtraVicePrincipal = v),
                        ),
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('Tổ trưởng gánh thêm',
                              style: TextStyle(fontSize: 11)),
                          selected: _optAllowExtraDeptHead,
                          onSelected: (v) =>
                              setState(() => _optAllowExtraDeptHead = v),
                        ),
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('Tổ phó gánh thêm',
                              style: TextStyle(fontSize: 11)),
                          selected: _optAllowExtraDeptDeputy,
                          onSelected: (v) =>
                              setState(() => _optAllowExtraDeptDeputy = v),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // PHƯƠNG THỨC 2: THEO PCCM CÓ SẴN LÀM CHUẨN
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _solveMode = 'pccm'),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: !isAutoMode
                    ? const Color(0xFF0284C7)
                        .withValues(alpha: isDark ? 0.16 : 0.08)
                    : cs.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: !isAutoMode
                      ? const Color(0xFF0284C7)
                      : cs.outlineVariant,
                  width: !isAutoMode ? 1.8 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        !isAutoMode
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        color: !isAutoMode
                            ? const Color(0xFF0284C7)
                            : cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Xếp theo PCCM có sẵn (${_assignments.length} dòng)',
                          style: const TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Lấy Bảng Phân công chuyên môn hiện có làm chuẩn tuyệt đối. Xếp đúng đủ mọi dòng trong PCCM, không cần quan tâm lớp có đủ hay lệch định mức môn của khối.',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          if (_assignments.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildFeasibilityPreviewCard(cs, isDark),
          ],
          const SizedBox(height: 14),

          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: isAutoMode
                  ? const Color(0xFF059669)
                  : const Color(0xFF0284C7),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _solving ? null : () => _runAutoSolve(),
            icon: _solving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.2, color: Colors.white),
                  )
                : const Icon(Icons.auto_awesome_rounded, size: 20),
            label: Text(
              _solving
                  ? 'Đang tối ưu & xếp Thời khóa biểu...'
                  : (isAutoMode
                      ? 'Xếp TKB tự động & Xuất PCCM ngay'
                      : 'Xếp TKB theo PCCM chuẩn ngay'),
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      );
    }

    // KHI ĐÃ CÓ TKB: Giao diện làm việc siêu gọn, tối đa diện tích lưới TKB
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          decoration: BoxDecoration(
            color: cs.surface,
            border: Border(
              bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
            ),
          ),
          child: Column(
            children: [
              if (!_compactResultHeader) ...[
              // Hàng 1: 1 thanh công cụ cuộn ngang tinh gọn
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: isAutoMode
                            ? const Color(0xFF059669)
                            : const Color(0xFF0284C7),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 7),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _solving ? null : () => _runAutoSolve(),
                      icon: _solving
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(
                        _solving ? 'Đang xếp...' : 'Xếp lại',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: _solving ? null : _showSolveModeOptionsSheet,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest
                              .withValues(alpha: isDark ? 0.5 : 0.7),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: cs.outlineVariant.withValues(alpha: 0.8)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isAutoMode
                                  ? Icons.auto_awesome_rounded
                                  : Icons.assignment_turned_in_rounded,
                              size: 13.5,
                              color: isAutoMode
                                  ? const Color(0xFF059669)
                                  : const Color(0xFF0284C7),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isAutoMode ? 'Lớp & Môn ▾' : 'Chuẩn PCCM ▾',
                              style: const TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: _showScoreAndWarningsSheet,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: (_lastScore >= 95
                                  ? const Color(0xFF059669)
                                  : const Color(0xFFD97706))
                              .withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: (_lastScore >= 95
                                    ? const Color(0xFF059669)
                                    : const Color(0xFFD97706))
                                .withValues(alpha: 0.48),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '$_lastScore% ($_lastPlaced/$_lastRequested)',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: _lastScore >= 95
                                    ? const Color(0xFF059669)
                                    : const Color(0xFFF59E0B),
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 14,
                              color: _lastScore >= 95
                                  ? const Color(0xFF059669)
                                  : const Color(0xFFF59E0B),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: _showFeasibilitySheet,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF7C3AED).withValues(alpha: 0.13),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: const Color(0xFF7C3AED)
                                  .withValues(alpha: 0.38)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.calculate_rounded,
                                size: 13.5, color: Color(0xFF7C3AED)),
                            SizedBox(width: 4),
                            Text(
                              'Dự trù',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF7C3AED),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: _showBghAuditSheet,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0284C7).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: const Color(0xFF0284C7)
                                  .withValues(alpha: 0.4)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.fact_check_rounded,
                                size: 13.5, color: Color(0xFF0284C7)),
                            SizedBox(width: 4),
                            Text(
                              'Thẩm định',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0284C7),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: _showSubstituteFinderSheet,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF7C3AED).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: const Color(0xFF7C3AED)
                                  .withValues(alpha: 0.4)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.person_add_alt_1_rounded,
                                size: 13.5, color: Color(0xFF7C3AED)),
                            SizedBox(width: 4),
                            Text(
                              'Dạy thay',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF7C3AED),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_warnings.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (dCtx) => AlertDialog(
                            title: Text('Lưu ý xếp TKB (${_warnings.length})',
                                style: const TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.w800)),
                            content: SizedBox(
                              width: double.maxFinite,
                              child: SingleChildScrollView(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (final w in _warnings)
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 6),
                                        child: Text('⚠️ $w',
                                            style:
                                                const TextStyle(fontSize: 12)),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dCtx),
                                child: const Text('Đóng'),
                              ),
                            ],
                          ),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color: Colors.amber.withValues(alpha: 0.55)),
                          ),
                          child: Text(
                            '⚠️ ${_warnings.length}',
                            style: const TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                    if (_entries.any((e) => e.isLocked && !e.isFixed)) ...[
                      const SizedBox(width: 6),
                      ActionChip(
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(Icons.lock_open_rounded, size: 14),
                        label: Text(
                          'Bỏ ghim (${_entries.where((e) => e.isLocked && !e.isFixed).length})',
                          style: const TextStyle(fontSize: 11),
                        ),
                        onPressed: () async {
                          setState(() {
                            _entries = _entries
                                .map((e) =>
                                    e.isLocked ? e.copyWith(isLocked: false) : e)
                                .toList();
                          });
                          await _persistDraft();
                          _toast('Đã bỏ ghim tất cả các ô.');
                        },
                      ),
                    ],
                  ],
                ),
              ),
              if (_solveCandidates.isNotEmpty) ...[
                const SizedBox(height: 5),
                Builder(builder: (_) {
                  final hasFull =
                      _solveCandidates.any((c) => c.isFullySatisfied);
                  final curOpt = _activeCandidateIndex < _solveCandidates.length
                      ? _solveCandidates[_activeCandidateIndex]
                      : _solveCandidates.first;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_solveCandidates.length >= 2)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (int i = 0; i < _solveCandidates.length; i++) ...[
                                ChoiceChip(
                                  visualDensity: VisualDensity.compact,
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 6),
                                  label: Text(
                                    _solveCandidates[i].isFullySatisfied
                                        ? '✅ ${_solveCandidates[i].shortLabel}'
                                        : '${_solveCandidates[i].shortLabel} (thiếu ${_solveCandidates[i].missingConstraints.length})',
                                    style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700),
                                  ),
                                  selected: i == _activeCandidateIndex,
                                  onSelected: (_) => _applyCandidateOption(i),
                                ),
                                const SizedBox(width: 5),
                              ],
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                ),
                                onPressed: _showCompareCandidatesSheet,
                                icon: const Icon(Icons.compare_arrows_rounded,
                                    size: 14),
                                label: const Text('So sánh chi tiết',
                                    style: TextStyle(fontSize: 11)),
                              ),
                            ],
                          ),
                        ),
                      if (!hasFull && curOpt.missingConstraints.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Material(
                            color: const Color(0xFFF59E0B)
                                .withValues(alpha: isDark ? 0.14 : 0.10),
                            borderRadius: BorderRadius.circular(8),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: _showScoreAndWarningsSheet,
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 5),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: const Color(0xFFF59E0B)
                                        .withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '⚠️ Chưa đạt 100% — Thiếu (${curOpt.missingConstraints.length}): ${curOpt.missingConstraints.take(2).join(" • ")}${curOpt.missingConstraints.length > 2 ? " (+${curOpt.missingConstraints.length - 2})" : ""}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: isDark
                                              ? const Color(0xFFFBBF24)
                                              : const Color(0xFFB45309),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Xem ›',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: isDark
                                            ? const Color(0xFFFBBF24)
                                            : const Color(0xFFB45309),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        )
                      else if (hasFull && _solveCandidates.length >= 2)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            '✅ Tìm thấy ${_solveCandidates.length} phương án đạt đủ 100% ràng buộc — chạm từng PA để xem & chọn.',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF059669),
                            ),
                          ),
                        ),
                    ],
                  );
                }),
              ],
              const SizedBox(height: 5),
              ],
              // Hàng 2: Chuyển nhanh Toàn trường / Lớp / GV / PCCM + nút thu gọn đầu trang
              Row(
                children: [
                  Expanded(
                    child: SegmentedButton<int>(
                      showSelectedIcon: false,
                      style: ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: WidgetStateProperty.all(
                          const EdgeInsets.symmetric(horizontal: 4),
                        ),
                        textStyle: WidgetStateProperty.all(
                          const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                      ),
                      segments: const [
                        ButtonSegment(value: 3, label: Text('Toàn trường')),
                        ButtonSegment(value: 0, label: Text('Lớp')),
                        ButtonSegment(value: 1, label: Text('GV')),
                        ButtonSegment(value: 2, label: Text('PCCM')),
                      ],
                      selected: {_resultViewMode},
                      onSelectionChanged: (s) => setState(() {
                        _resultViewMode = s.first;
                        _swapFirst = null;
                      }),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filledTonal(
                    tooltip: _compactResultHeader
                        ? 'Hiện thanh công cụ'
                        : 'Mở rộng vùng nhìn TKB',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 32, minHeight: 32),
                    onPressed: () => setState(
                        () => _compactResultHeader = !_compactResultHeader),
                    icon: Icon(
                      _compactResultHeader
                          ? Icons.unfold_more_rounded
                          : Icons.unfold_less_rounded,
                      size: 18,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: _resultViewMode == 3
              ? _buildWholeSchoolGrid(cs, isDark)
              : (_resultViewMode == 2
                  ? _buildPccmSummaryTable()
                  : _buildTimetableGrid(cs, isDark)),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
          decoration: BoxDecoration(
            color: cs.surface,
            border: Border(top: BorderSide(color: cs.outlineVariant)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    backgroundColor: const Color(0xFF059669),
                  ),
                  onPressed: () => _saveOrApplyBatch(applyImmediately: true),
                  icon: const Icon(Icons.check_circle_rounded, size: 16),
                  label: const Text('Lưu & Áp dụng',
                      style: TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 8),
                  ),
                  onPressed: _exporting ? null : () => _exportFormat('excel'),
                  icon: const Icon(Icons.table_chart_rounded, size: 16),
                  label: const Text('Excel', style: TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 8),
                  ),
                  onPressed: _exporting ? null : () => _exportFormat('pdf'),
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                  label: const Text('PDF', style: TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 8),
                  ),
                  onPressed: _exporting ? null : () => _exportFormat('word'),
                  icon: const Icon(Icons.description_rounded, size: 16),
                  label: const Text('Word', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTimetableGrid(ColorScheme cs, bool isDark) {
    final isClassView = _resultViewMode == 0;
    final items = isClassView
        ? _classes.map((c) => MapEntry(c.id, c.name)).toList()
        : _teachers
            .map((t) => MapEntry(t.id, tkbCleanTeacherName(t.name)))
            .toList();
    if (items.isEmpty) {
      return const Center(child: Text('Không có dữ liệu hiển thị.'));
    }
    final currentId = isClassView
        ? (_classes.any((c) => c.id == _selectedClassId)
            ? _selectedClassId
            : _classes.first.id)
        : (_teachers.any((t) => t.id == _selectedTeacherId)
            ? _selectedTeacherId
            : _teachers.first.id);

    final filtered = _entries.where((e) {
      return isClassView ? e.classId == currentId : e.teacherId == currentId;
    }).toList();
    final byKey = {for (final e in filtered) e.timeKey: e};

    // Nếu đang chọn 1 ô nguồn -> tính trước trạng thái màu (Xanh/Vàng/Đỏ) cho mọi ô trên lưới
    final planByKey = <String, TkbMovePlan>{};
    if (_swapFirst != null) {
      for (final sess in ['morning', 'afternoon']) {
        for (int p = 1; p <= 5; p++) {
          if (!_sessionPeriodActive(sess, p)) continue;
          for (int d = 2; d <= 7; d++) {
            final k = '$d|$sess|$p';
            if (k == _swapFirst!.timeKey) continue;
            planByKey[k] = TimetableSolverService.evaluateMoveOrSwapPlan(
              entries: _entries,
              classes: _classes,
              teachers: _teachers,
              slotConfig: _slotConfig,
              constraints: _constraints,
              teacherRules: _teacherRules,
              resourceRules: _resourceRules,
              source: _swapFirst!,
              targetDay: d,
              targetSession: sess,
              targetPeriod: p,
              isClassView: isClassView,
            );
          }
        }
      }
    }

    // Kiểm tra ô có nằm trong khung tiết của lớp đang xem không (chỉ áp dụng cho chế độ TKB Lớp)
    final currentClass = isClassView
        ? _classes.firstWhere((c) => c.id == currentId, orElse: () => _classes.first)
        : null;
    bool isSlotInCurrentClassFrame(int d, String sess, int p) {
      if (currentClass == null) return true;
      final spec = _slotConfig.daySpec(d);
      final maxP = sess == 'morning'
          ? spec.morningForGrade(currentClass.grade)
          : spec.afternoonForGrade(currentClass.grade);
      return p >= 1 && p <= maxP;
    }

    final curIdx = items.indexWhere((it) => it.key == currentId);
    void selectByIndex(int idx) {
      if (items.isEmpty) return;
      final wrapped = (idx + items.length) % items.length;
      final nextId = items[wrapped].key;
      setState(() {
        if (isClassView) {
          _selectedClassId = nextId;
        } else {
          _selectedTeacherId = nextId;
        }
        _swapFirst = null;
      });
    }

    String quickInfoText = '';
    if (isClassView && currentClass != null) {
      final hrName = currentClass.homeroomTeacherName.trim().isNotEmpty
          ? tkbCleanTeacherName(currentClass.homeroomTeacherName)
          : '';
      quickInfoText =
          '${filtered.length} tiết/tuần${hrName.isNotEmpty ? " • GVCN: $hrName" : ""} • ${currentClass.campus}';
    } else if (!isClassView) {
      final curTeacher = _teachers.firstWhere(
        (t) => t.id == currentId,
        orElse: () => _teachers.first,
      );
      final tNorm = tkbComputeTeacherNorm(
        teacher: curTeacher,
        classes: _classes,
        assignments: _assignments,
        activeTerm: _activeTerm,
      );
      final teachPeriods = filtered.where((e) => !e.isFixed).length;
      final clsCount = filtered.map((e) => e.classId).toSet().length;
      quickInfoText =
          '$teachPeriods/${tNorm.standardPeriods}t${tNorm.totalReductionPeriods > 0 ? " (KN ${tNorm.totalReductionPeriods}t)" : ""} • $clsCount lớp • ${tkbSchoolLevelShort(tNorm.effectiveLevel)}';
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
          child: Row(
            children: [
              IconButton(
                tooltip: isClassView ? 'Lớp trước' : 'GV trước',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 34),
                onPressed: items.length <= 1 ? null : () => selectByIndex(curIdx - 1),
                icon: const Icon(Icons.chevron_left_rounded, size: 22),
              ),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: currentId,
                  isDense: true,
                  decoration: InputDecoration(
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  ),
                  items: [
                    for (final it in items)
                      DropdownMenuItem(
                        value: it.key,
                        child: Text(
                          it.value,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() {
                      if (isClassView) {
                        _selectedClassId = v;
                      } else {
                        _selectedTeacherId = v;
                      }
                      _swapFirst = null;
                    });
                  },
                ),
              ),
              IconButton(
                tooltip: isClassView ? 'Lớp tiếp' : 'GV tiếp',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 34),
                onPressed: items.length <= 1 ? null : () => selectByIndex(curIdx + 1),
                icon: const Icon(Icons.chevron_right_rounded, size: 22),
              ),
              if (_swapFirst != null) ...[
                const SizedBox(width: 6),
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () => setState(() => _swapFirst = null),
                  child: const Text('Hủy đổi', style: TextStyle(fontSize: 12)),
                ),
              ] else ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Hoàn tác (${_undoStack.length})',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: _undoStack.isEmpty ? null : _undoEntries,
                  icon: const Icon(Icons.undo_rounded, size: 19),
                ),
                IconButton(
                  tooltip: 'Làm lại (${_redoStack.length})',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: _redoStack.isEmpty ? null : _redoEntries,
                  icon: const Icon(Icons.redo_rounded, size: 19),
                ),
                IconButton(
                  tooltip: 'Copy TKB gửi Zalo',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: () => _copyCurrentScheduleToZalo(
                    isClassView: isClassView,
                    currentId: currentId,
                  ),
                  icon: const Icon(Icons.copy_rounded,
                      size: 18, color: Color(0xFF0284C7)),
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 5),
          child: _swapFirst == null
              ? Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: cs.primary.withValues(alpha: isDark ? 0.18 : 0.10),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        quickInfoText,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: cs.primary,
                        ),
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () =>
                          setState(() => _fitWholeWeek = !_fitWholeWeek),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: (_fitWholeWeek
                                  ? const Color(0xFF059669)
                                  : cs.surfaceContainerHighest)
                              .withValues(alpha: _fitWholeWeek ? 0.18 : 0.7),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _fitWholeWeek
                                ? const Color(0xFF059669).withValues(alpha: 0.55)
                                : cs.outlineVariant,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _fitWholeWeek
                                  ? Icons.check_box_rounded
                                  : Icons.check_box_outline_blank_rounded,
                              size: 14,
                              color: _fitWholeWeek
                                  ? const Color(0xFF10B981)
                                  : cs.onSurfaceVariant,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              'Zoom cả tuần',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: _fitWholeWeek
                                    ? const Color(0xFF10B981)
                                    : cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                )
              : Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer.withValues(alpha: isDark ? 0.25 : 0.45),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Đang chọn: ${_swapFirst!.className} • ${_swapFirst!.gridSubjectLabel} (${tkbDayShort(_swapFirst!.day)} ${tkbSessionLabel(_swapFirst!.session)} T${_swapFirst!.period}) — chạm ô đích để xem trước ảnh hưởng:',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: cs.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        children: [
                          _legendDot(const Color(0xFF059669), 'Đổi sạch'),
                          _legendDot(const Color(0xFFD97706), 'Đổi dây chuyền / Lưu ý'),
                          _legendDot(const Color(0xFFDC2626), 'Xung đột cứng'),
                        ],
                      ),
                    ],
                  ),
                ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final activeRows = <(String, int)>[
                for (final sess in ['morning', 'afternoon'])
                  for (int p = 1; p <= 5; p++)
                    if (_sessionPeriodActive(sess, p)) (sess, p),
              ];
              final fitMode = _fitWholeWeek;
              final periodColW = fitMode ? 28.0 : 50.0;
              final availW = (constraints.maxWidth - 12).clamp(260.0, 2000.0);
              final dayColW = fitMode
                  ? ((availW - periodColW) / 6).floorToDouble()
                  : 106.0;

              final tableWidget = Table(
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                border: TableBorder.all(
                  color: cs.outlineVariant.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(8),
                ),
                columnWidths: {
                  0: FixedColumnWidth(periodColW),
                  for (int c = 1; c <= 6; c++) c: FixedColumnWidth(dayColW),
                },
                children: [
                  TableRow(
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest
                          .withValues(alpha: isDark ? 0.55 : 0.7),
                      borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(8)),
                    ),
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          fitMode ? 'T' : 'Tiết',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 10.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                      for (int d = 2; d <= 7; d++)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            'T$d',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                    ],
                  ),
                  for (final rowSpec in activeRows)
                    TableRow(
                      children: [
                        Container(
                          height: fitMode ? 44 : 52,
                          alignment: Alignment.center,
                          color: (rowSpec.$1 == 'morning'
                                  ? const Color(0xFF0284C7)
                                  : const Color(0xFFD97706))
                              .withValues(alpha: isDark ? 0.16 : 0.09),
                          child: Text(
                            '${rowSpec.$1 == 'morning' ? 'S' : 'C'}${rowSpec.$2}',
                            style: TextStyle(
                              fontSize: fitMode ? 10 : 11.5,
                              fontWeight: FontWeight.w900,
                              color: rowSpec.$1 == 'morning'
                                  ? const Color(0xFF38BDF8)
                                  : const Color(0xFFF59E0B),
                            ),
                          ),
                        ),
                        for (int d = 2; d <= 7; d++)
                          _buildSlotCellWidget(
                            byKey['$d|${rowSpec.$1}|${rowSpec.$2}'],
                            day: d,
                            session: rowSpec.$1,
                            period: rowSpec.$2,
                            isClassView: isClassView,
                            inFrame: isSlotInCurrentClassFrame(
                                d, rowSpec.$1, rowSpec.$2),
                            plan: planByKey['$d|${rowSpec.$1}|${rowSpec.$2}'],
                            compact: fitMode,
                            cs: cs,
                            isDark: isDark,
                          ),
                      ],
                    ),
                ],
              );

              if (fitMode) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(6, 2, 6, 12),
                  child: tableWidget,
                );
              }
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(8, 2, 8, 12),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: tableWidget,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label,
            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700)),
      ],
    );
  }

  bool _sessionPeriodActive(String sess, int p) {
    for (int d = 2; d <= 7; d++) {
      final spec = _slotConfig.daySpec(d);
      int maxP = sess == 'morning' ? spec.morningPeriods : spec.afternoonPeriods;
      final ov = sess == 'morning'
          ? spec.gradeMorningOverrides
          : spec.gradeAfternoonOverrides;
      for (final v in ov.values) {
        if (v > maxP) maxP = v;
      }
      if (p <= maxP) return true;
    }
    return false;
  }

  String _shortSubjectForGrid(String raw) {
    final s = raw.trim();
    final low = s.toLowerCase();
    if (low.contains('chào cờ')) return 'Chào cờ';
    if (low.contains('sinh hoạt lớp') || low == 'shl') return 'SHL';
    if (low.contains('ngữ văn') || low == 'văn') return 'Văn';
    if (low.contains('tiếng anh') || low.contains('ngoại ngữ')) return 'Anh';
    if (low.contains('giáo dục thể chất') || low == 'gdtc') return 'GDTC';
    if (low.contains('giáo dục công dân') || low == 'gdcd') return 'GDCD';
    if (low.contains('giáo dục địa phương') || low.contains('gd địa phương')) return 'GDĐP';
    if (low.contains('hoạt động trải nghiệm') || low.contains('hđtn')) return 'HĐTN';
    if (low.contains('khoa học tự nhiên') || low == 'khtn') return 'KHTN';
    if (low.contains('lịch sử và địa') || low.contains('ls & đl')) return 'Sử-Địa';
    if (low.contains('lịch sử')) return 'Sử';
    if (low.contains('địa lí') || low.contains('địa lý')) return 'Địa';
    if (low.contains('vật lí') || low.contains('vật lý')) return 'Lý';
    if (low.contains('hóa học') || low.contains('hoá học')) return 'Hóa';
    if (low.contains('sinh học')) return 'Sinh';
    if (low.contains('công nghệ')) return 'CNghệ';
    if (low.contains('tin học')) return 'Tin';
    if (low.contains('âm nhạc')) return 'Nhạc';
    if (low.contains('mĩ thuật') || low.contains('mỹ thuật')) return 'M.Thuật';
    if (low.contains('tiếng việt')) return 'T.Việt';
    if (low.contains('đạo đức')) return 'Đ.Đức';
    return s;
  }

  Widget _buildSlotCellWidget(
    TkbSlotEntry? entry, {
    required int day,
    required String session,
    required int period,
    required bool isClassView,
    required bool inFrame,
    required TkbMovePlan? plan,
    required bool compact,
    required ColorScheme cs,
    required bool isDark,
  }) {
    final isSelected = _swapFirst != null &&
        entry != null &&
        identical(_swapFirst, entry);

    Color? bgColor;
    Border? border;
    IconData? badgeIcon;
    Color? badgeColor;

    if (isSelected) {
      bgColor = const Color(0xFF0284C7).withValues(alpha: isDark ? 0.34 : 0.22);
      border = Border.all(color: const Color(0xFF0284C7), width: 1.5);
    } else if (_swapFirst != null && plan != null) {
      if (plan.outOfFrame) {
        bgColor = Colors.grey.withValues(alpha: isDark ? 0.10 : 0.08);
      } else if (plan.status == TkbMoveStatus.clean) {
        bgColor = const Color(0xFF059669).withValues(alpha: isDark ? 0.24 : 0.16);
        border = Border.all(
            color: const Color(0xFF059669).withValues(alpha: 0.75), width: 1.1);
        badgeIcon = Icons.check_circle_rounded;
        badgeColor = const Color(0xFF059669);
      } else if (plan.status == TkbMoveStatus.caution) {
        bgColor = const Color(0xFFD97706).withValues(alpha: isDark ? 0.24 : 0.16);
        border = Border.all(
            color: const Color(0xFFD97706).withValues(alpha: 0.75), width: 1.1);
        badgeIcon = plan.isChainSwap
            ? Icons.swap_horiz_rounded
            : Icons.warning_amber_rounded;
        badgeColor = const Color(0xFFD97706);
      } else {
        bgColor = const Color(0xFFDC2626).withValues(alpha: isDark ? 0.18 : 0.11);
        border = Border.all(
            color: const Color(0xFFDC2626).withValues(alpha: 0.45), width: 0.9);
        badgeIcon = Icons.block_rounded;
        badgeColor = const Color(0xFFDC2626);
      }
    } else if (entry != null) {
      if (entry.isFixed) {
        bgColor = Colors.amber.withValues(alpha: isDark ? 0.18 : 0.15);
      } else if (entry.isLocked) {
        bgColor = const Color(0xFF7C3AED).withValues(alpha: isDark ? 0.22 : 0.12);
        border = Border.all(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.55), width: 1);
      } else {
        final groups = tkbSubjectDeptGroups(entry.subject);
        Color tint;
        if (groups.contains('khtn')) {
          tint = const Color(0xFF0284C7);
        } else if (groups.contains('nn')) {
          tint = const Color(0xFF7C3AED);
        } else if (groups.contains('nttc')) {
          tint = const Color(0xFFEA580C);
        } else if (groups.contains('khxh')) {
          tint = const Color(0xFF059669);
        } else {
          tint = cs.primary;
        }
        bgColor = tint.withValues(alpha: isDark ? 0.14 : 0.07);
      }
    } else if (!inFrame) {
      bgColor = Colors.grey.withValues(alpha: isDark ? 0.08 : 0.06);
    }

    final double cellH = compact ? 44 : 52;

    if (entry == null) {
      final canTapEmpty = _swapFirst != null && plan != null && !plan.outOfFrame;
      String emptyLbl = inFrame ? '—' : '';
      Color emptyColor = Colors.grey;
      if (_swapFirst != null && plan != null) {
        if (plan.outOfFrame) {
          emptyLbl = '×';
        } else if (plan.status == TkbMoveStatus.clean) {
          emptyLbl = compact ? '+' : '+ Chuyển vào';
          emptyColor = const Color(0xFF059669);
        } else if (plan.status == TkbMoveStatus.caution) {
          emptyLbl = compact ? '⇄' : (plan.isChainSwap ? '⇄ Đổi kèm' : '⚠ Lưu ý');
          emptyColor = const Color(0xFFD97706);
        } else {
          emptyLbl = compact ? '✕' : '✕ Trùng/Cấm';
          emptyColor = const Color(0xFFDC2626);
        }
      }
      return InkWell(
        onTap: canTapEmpty
            ? () => _onTapTargetSlot(
                  targetDay: day,
                  targetSession: session,
                  targetPeriod: period,
                  plan: plan,
                )
            : null,
        child: Container(
          height: cellH,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(color: bgColor, border: border),
          child: Text(
            emptyLbl,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 10 : 10.5,
              fontWeight: canTapEmpty ? FontWeight.w800 : FontWeight.normal,
              color: emptyColor,
            ),
          ),
        ),
      );
    }

    final String line1 = isClassView
        ? (compact
            ? _shortSubjectForGrid(entry.gridSubjectLabel)
            : entry.gridSubjectLabel)
        : entry.className;
    final String line2 = isClassView
        ? (entry.teacherName.isNotEmpty
            ? tkbTeacherDisplayName(entry.teacherId, entry.teacherName, _teachers)
            : '')
        : (compact
            ? _shortSubjectForGrid(entry.gridSubjectLabel)
            : entry.gridSubjectLabel);

    return InkWell(
      onTap: () {
        if (_swapFirst == null) {
          if (entry.isFixed) {
            _toast('Tiết cố định (${entry.gridSubjectLabel}) không thể di chuyển.',
                isError: true);
            return;
          }
          if (entry.isLocked) {
            _toast('Ô này đang được Ghim khóa (🔒). Nhấn giữ để mở khóa trước.',
                isError: true);
            return;
          }
          setState(() => _swapFirst = entry);
        } else if (identical(_swapFirst, entry)) {
          setState(() => _swapFirst = null);
        } else if (plan != null) {
          _onTapTargetSlot(
            targetDay: day,
            targetSession: session,
            targetPeriod: period,
            plan: plan,
          );
        }
      },
      onLongPress: !entry.isFixed ? () => _toggleLockEntry(entry) : null,
      child: Container(
        height: cellH,
        padding: EdgeInsets.symmetric(horizontal: compact ? 2.5 : 5, vertical: 2),
        decoration: BoxDecoration(color: bgColor, border: border),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment:
              compact ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: compact
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                Flexible(
                  child: Text(
                    line1,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: compact ? TextAlign.center : TextAlign.start,
                    style: TextStyle(
                      fontSize: compact ? 10 : 11.5,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                    ),
                  ),
                ),
                if (badgeIcon != null) ...[
                  const SizedBox(width: 1.5),
                  Icon(badgeIcon, size: compact ? 9.5 : 12, color: badgeColor),
                ] else if (entry.isLocked) ...[
                  const SizedBox(width: 1.5),
                  Icon(Icons.lock_rounded,
                      size: compact ? 9 : 11, color: const Color(0xFF7C3AED)),
                ],
              ],
            ),
            if (line2.isNotEmpty)
              Text(
                line2,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: compact ? TextAlign.center : TextAlign.start,
                style: TextStyle(
                  fontSize: compact ? 8.8 : 10,
                  color: cs.onSurfaceVariant,
                  height: 1.15,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Chế độ xem cơ bản: Ma trận TKB Toàn trường (hỗ trợ lọc Thứ / Khối, chuyển Theo Lớp / Theo GV & chụm tay zoom)
  Widget _buildWholeSchoolGrid(ColorScheme cs, bool isDark) {
    final activeDays = _wholeSchoolDayFilter == 0
        ? [2, 3, 4, 5, 6, 7]
        : [_wholeSchoolDayFilter];

    final cols = _wholeSchoolByTeacher
        ? _teachers
            .where((t) => !t.isPlaceholder)
            .map((t) => MapEntry(t.id, tkbTeacherDisplayName(t.id, t.name, _teachers)))
            .toList()
        : _classes
            .where((c) =>
                _wholeSchoolGradeFilter.isEmpty ||
                c.grade == _wholeSchoolGradeFilter)
            .map((c) => MapEntry(c.id, c.name))
            .toList();

    if (cols.isEmpty) {
      return Center(
        child: Text(
          'Chưa có dữ liệu TKB để hiển thị toàn trường.',
          style: TextStyle(color: cs.onSurfaceVariant),
        ),
      );
    }

    // Lập chỉ mục nhanh: (colId|day|session|period) -> entry
    final cellMap = <String, TkbSlotEntry>{};
    for (final e in _entries) {
      final k = _wholeSchoolByTeacher
          ? '${e.teacherId}|${e.timeKey}'
          : '${e.classId}|${e.timeKey}';
      cellMap[k] = e;
    }

    final slotRows = <(int, String, int)>[];
    for (final d in activeDays) {
      for (final sess in ['morning', 'afternoon']) {
        for (int p = 1; p <= 5; p++) {
          if (_sessionPeriodActive(sess, p)) {
            slotRows.add((d, sess, p));
          }
        }
      }
    }

    final double colW = _wholeSchoolByTeacher ? 68.0 : 58.0;
    const double leftW = 46.0;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
          child: SizedBox(
            height: 30,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  label: const Text('Theo Lớp',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                  selected: !_wholeSchoolByTeacher,
                  onSelected: (_) =>
                      setState(() => _wholeSchoolByTeacher = false),
                ),
                const SizedBox(width: 4),
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  label: const Text('Theo GV',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                  selected: _wholeSchoolByTeacher,
                  onSelected: (_) =>
                      setState(() => _wholeSchoolByTeacher = true),
                ),
                const SizedBox(width: 8),
                for (final d in [0, 2, 3, 4, 5, 6, 7]) ...[
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    label: Text(
                      d == 0 ? 'Cả tuần' : 'T$d',
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                    selected: _wholeSchoolDayFilter == d,
                    onSelected: (_) =>
                        setState(() => _wholeSchoolDayFilter = d),
                  ),
                  const SizedBox(width: 4),
                ],
                if (!_wholeSchoolByTeacher && _allGrades.length > 1) ...[
                  const SizedBox(width: 4),
                  for (final g in ['', ..._allGrades]) ...[
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      label: Text(
                        g.isEmpty ? 'Mọi khối' : 'K$g',
                        style: const TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                      selected: _wholeSchoolGradeFilter == g,
                      onSelected: (_) =>
                          setState(() => _wholeSchoolGradeFilter = g),
                    ),
                    const SizedBox(width: 4),
                  ],
                ],
              ],
            ),
          ),
        ),
        Expanded(
          child: InteractiveViewer(
            constrained: false,
            minScale: 0.42,
            maxScale: 1.8,
            boundaryMargin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 16, 20),
              child: Table(
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                border: TableBorder.all(
                  color: cs.outlineVariant.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(6),
                ),
                columnWidths: {
                  0: const FixedColumnWidth(leftW),
                  for (int c = 1; c <= cols.length; c++)
                    c: FixedColumnWidth(colW),
                },
                children: [
                  TableRow(
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest
                          .withValues(alpha: isDark ? 0.65 : 0.8),
                    ),
                    children: [
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          'Thứ/T',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 9.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                      for (final col in cols)
                        InkWell(
                          onTap: () {
                            setState(() {
                              if (_wholeSchoolByTeacher) {
                                _selectedTeacherId = col.key;
                                _resultViewMode = 1;
                              } else {
                                _selectedClassId = col.key;
                                _resultViewMode = 0;
                              }
                            });
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 2, vertical: 6),
                            child: Text(
                              col.value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: cs.primary,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  for (final r in slotRows)
                    TableRow(
                      children: [
                        Container(
                          height: 34,
                          alignment: Alignment.center,
                          color: (r.$2 == 'morning'
                                  ? const Color(0xFF0284C7)
                                  : const Color(0xFFD97706))
                              .withValues(alpha: isDark ? 0.16 : 0.09),
                          child: Text(
                            'T${r.$1} ${r.$2 == 'morning' ? 'S' : 'C'}${r.$3}',
                            style: TextStyle(
                              fontSize: 9.2,
                              fontWeight: FontWeight.w800,
                              color: r.$2 == 'morning'
                                  ? const Color(0xFF38BDF8)
                                  : const Color(0xFFF59E0B),
                            ),
                          ),
                        ),
                        for (final col in cols)
                          Builder(builder: (_) {
                            final e = cellMap['${col.key}|${r.$1}|${r.$2}|${r.$3}'];
                            if (e == null) {
                              return const SizedBox(
                                height: 34,
                                child: Center(
                                  child: Text('·',
                                      style: TextStyle(
                                          fontSize: 10, color: Colors.grey)),
                                ),
                              );
                            }
                            final groups = tkbSubjectDeptGroups(e.subject);
                            Color tint;
                            if (e.isFixed) {
                              tint = Colors.amber;
                            } else if (groups.contains('khtn')) {
                              tint = const Color(0xFF0284C7);
                            } else if (groups.contains('nn')) {
                              tint = const Color(0xFF7C3AED);
                            } else if (groups.contains('nttc')) {
                              tint = const Color(0xFFEA580C);
                            } else if (groups.contains('khxh')) {
                              tint = const Color(0xFF059669);
                            } else {
                              tint = cs.primary;
                            }
                            final topTxt = _wholeSchoolByTeacher
                                ? e.className
                                : _shortSubjectForGrid(e.gridSubjectLabel);
                            final botTxt = _wholeSchoolByTeacher
                                ? _shortSubjectForGrid(e.gridSubjectLabel)
                                : (e.teacherName.isNotEmpty
                                    ? tkbTeacherDisplayName(
                                        e.teacherId, e.teacherName, _teachers)
                                    : '');
                            return InkWell(
                              onTap: () {
                                setState(() {
                                  if (_wholeSchoolByTeacher) {
                                    _selectedTeacherId = col.key;
                                    _resultViewMode = 1;
                                  } else {
                                    _selectedClassId = col.key;
                                    _resultViewMode = 0;
                                  }
                                });
                              },
                              child: Container(
                                height: 34,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 2),
                                color: tint.withValues(alpha: isDark ? 0.16 : 0.08),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      topTxt,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        height: 1.1,
                                      ),
                                    ),
                                    if (botTxt.isNotEmpty)
                                      Text(
                                        botTxt,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 8.2,
                                          color: cs.onSurfaceVariant,
                                          height: 1.1,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          }),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  DataCell _buildSlotCell(
    TkbSlotEntry? entry, {
    required int day,
    required String session,
    required int period,
    required bool isClassView,
    required bool inFrame,
    required TkbMovePlan? plan,
    required ColorScheme cs,
    required bool isDark,
  }) {
    final isSelected = _swapFirst != null &&
        entry != null &&
        identical(_swapFirst, entry);

    Color? bgColor;
    Border? border;
    IconData? badgeIcon;
    Color? badgeColor;

    if (isSelected) {
      bgColor = const Color(0xFF0284C7).withValues(alpha: isDark ? 0.32 : 0.22);
      border = Border.all(color: const Color(0xFF0284C7), width: 1.6);
    } else if (_swapFirst != null && plan != null) {
      if (plan.outOfFrame) {
        bgColor = Colors.grey.withValues(alpha: isDark ? 0.10 : 0.08);
      } else if (plan.status == TkbMoveStatus.clean) {
        bgColor = const Color(0xFF059669).withValues(alpha: isDark ? 0.24 : 0.16);
        border = Border.all(
            color: const Color(0xFF059669).withValues(alpha: 0.75), width: 1.2);
        badgeIcon = Icons.check_circle_rounded;
        badgeColor = const Color(0xFF059669);
      } else if (plan.status == TkbMoveStatus.caution) {
        bgColor = const Color(0xFFD97706).withValues(alpha: isDark ? 0.24 : 0.16);
        border = Border.all(
            color: const Color(0xFFD97706).withValues(alpha: 0.75), width: 1.2);
        badgeIcon = plan.isChainSwap
            ? Icons.swap_horiz_rounded
            : Icons.warning_amber_rounded;
        badgeColor = const Color(0xFFD97706);
      } else {
        bgColor = const Color(0xFFDC2626).withValues(alpha: isDark ? 0.18 : 0.11);
        border = Border.all(
            color: const Color(0xFFDC2626).withValues(alpha: 0.45), width: 1);
        badgeIcon = Icons.block_rounded;
        badgeColor = const Color(0xFFDC2626);
      }
    } else if (entry != null) {
      if (entry.isFixed) {
        bgColor = Colors.amber.withValues(alpha: isDark ? 0.18 : 0.15);
      } else if (entry.isLocked) {
        bgColor = const Color(0xFF7C3AED).withValues(alpha: isDark ? 0.20 : 0.12);
        border = Border.all(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.55), width: 1);
      } else {
        final groups = tkbSubjectDeptGroups(entry.subject);
        Color tint;
        if (groups.contains('khtn')) {
          tint = const Color(0xFF0284C7);
        } else if (groups.contains('nn')) {
          tint = const Color(0xFF7C3AED);
        } else if (groups.contains('nttc')) {
          tint = const Color(0xFFEA580C);
        } else if (groups.contains('khxh')) {
          tint = const Color(0xFF059669);
        } else {
          tint = cs.primary;
        }
        bgColor = tint.withValues(alpha: isDark ? 0.12 : 0.06);
      }
    } else if (!inFrame) {
      bgColor = Colors.grey.withValues(alpha: isDark ? 0.08 : 0.06);
    }

    if (entry == null) {
      final canTapEmpty = _swapFirst != null && plan != null && !plan.outOfFrame;
      String emptyLbl = inFrame ? '—' : '';
      Color emptyColor = Colors.grey;
      if (_swapFirst != null && plan != null) {
        if (plan.outOfFrame) {
          emptyLbl = '×';
        } else if (plan.status == TkbMoveStatus.clean) {
          emptyLbl = '+ Chuyển vào';
          emptyColor = const Color(0xFF059669);
        } else if (plan.status == TkbMoveStatus.caution) {
          emptyLbl = plan.isChainSwap ? '⇄ Đổi kèm' : '⚠ Lưu ý';
          emptyColor = const Color(0xFFD97706);
        } else {
          emptyLbl = '✕ Trùng/Cấm';
          emptyColor = const Color(0xFFDC2626);
        }
      }
      return DataCell(
        InkWell(
          onTap: canTapEmpty
              ? () => _onTapTargetSlot(
                    targetDay: day,
                    targetSession: session,
                    targetPeriod: period,
                    plan: plan,
                  )
              : null,
          child: Container(
            width: 102,
            height: 44,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: bgColor,
              border: border,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              emptyLbl,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight:
                    canTapEmpty ? FontWeight.w700 : FontWeight.normal,
                color: emptyColor,
              ),
            ),
          ),
        ),
      );
    }

    return DataCell(
      InkWell(
        onTap: () {
          if (_swapFirst == null) {
            if (entry.isFixed) {
              _toast('Tiết cố định (${entry.gridSubjectLabel}) không thể di chuyển.',
                  isError: true);
              return;
            }
            if (entry.isLocked) {
              _toast('Ô này đang được Ghim khóa (🔒). Nhấn giữ để mở khóa trước.',
                  isError: true);
              return;
            }
            setState(() => _swapFirst = entry);
          } else if (identical(_swapFirst, entry)) {
            setState(() => _swapFirst = null);
          } else if (plan != null) {
            _onTapTargetSlot(
              targetDay: day,
              targetSession: session,
              targetPeriod: period,
              plan: plan,
            );
          }
        },
        onLongPress: !entry.isFixed ? () => _toggleLockEntry(entry) : null,
        child: Container(
          width: 102,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          decoration: BoxDecoration(
            color: bgColor,
            border: border,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isClassView
                          ? entry.gridSubjectLabel
                          : '${entry.className} • ${entry.gridSubjectLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (badgeIcon != null)
                    Icon(badgeIcon, size: 12, color: badgeColor)
                  else if (entry.isLocked)
                    const Icon(Icons.lock_rounded,
                        size: 11, color: Color(0xFF7C3AED)),
                ],
              ),
              if (isClassView && entry.teacherName.isNotEmpty)
                Text(
                  tkbTeacherDisplayName(
                    entry.teacherId,
                    entry.teacherName,
                    _teachers,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _toggleLockEntry(TkbSlotEntry target) async {
    final idx = _entries.indexWhere((e) => identical(e, target));
    if (idx < 0) return;
    _pushUndoSnapshot();
    final nextLocked = !target.isLocked;
    setState(() {
      _entries[idx] = target.copyWith(isLocked: nextLocked);
    });
    await _persistDraft();
    _toast(nextLocked
        ? 'Đã ghim khóa ${target.className} • ${target.gridSubjectLabel} (${tkbDayShort(target.day)} T${target.period}).'
        : 'Đã bỏ ghim ${target.className} • ${target.gridSubjectLabel}.');
  }

  void _pushUndoSnapshot() {
    _undoStack.add(List<TkbSlotEntry>.from(_entries));
    if (_undoStack.length > 20) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  Future<void> _undoEntries() async {
    if (_undoStack.isEmpty) return;
    final prev = _undoStack.removeLast();
    _redoStack.add(List<TkbSlotEntry>.from(_entries));
    setState(() {
      _entries = prev;
      _swapFirst = null;
    });
    await _persistDraft();
    _toast('Đã hoàn tác 1 bước chỉnh sửa TKB.');
  }

  Future<void> _redoEntries() async {
    if (_redoStack.isEmpty) return;
    final next = _redoStack.removeLast();
    _undoStack.add(List<TkbSlotEntry>.from(_entries));
    setState(() {
      _entries = next;
      _swapFirst = null;
    });
    await _persistDraft();
    _toast('Đã làm lại bước chỉnh sửa TKB.');
  }

  Future<void> _copyCurrentScheduleToZalo({
    required bool isClassView,
    required String currentId,
  }) async {
    String text = '';
    if (isClassView) {
      final cls = _classes.firstWhere(
        (c) => c.id == currentId,
        orElse: () => _classes.first,
      );
      text = TimetableExportService.formatZaloScheduleForClass(
        batchName: _activeBatchName,
        cls: cls,
        teachers: _teachers,
        entries: _entries,
        activeTerm: _activeTerm,
      );
    } else {
      final t = _teachers.firstWhere(
        (x) => x.id == currentId,
        orElse: () => _teachers.first,
      );
      text = TimetableExportService.formatZaloScheduleForTeacher(
        batchName: _activeBatchName,
        teacher: t,
        entries: _entries,
        activeTerm: _activeTerm,
      );
    }
    await Clipboard.setData(ClipboardData(text: text));
    _toast('Đã copy TKB định dạng Zalo vào bộ nhớ tạm!');
  }

  Future<void> _showSubstituteFinderSheet() async {
    final activeTeachers = _teachers
        .where((t) => !t.isPlaceholder && _entries.any((e) => e.teacherId == t.id))
        .toList();
    if (activeTeachers.isEmpty) {
      _toast('Chưa có giáo viên nào có tiết trong TKB hiện tại.', isError: true);
      return;
    }
    String selectedTeacherId = activeTeachers.first.id;
    int selectedDay = 2;
    String selectedSession = 'all';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final cs = Theme.of(ctx).colorScheme;
            final tObj = activeTeachers.firstWhere(
              (t) => t.id == selectedTeacherId,
              orElse: () => activeTeachers.first,
            );
            final plans = TimetableSolverService.findSubstituteTeachers(
              absentTeacherId: selectedTeacherId,
              day: selectedDay,
              session: selectedSession,
              entries: _entries,
              teachers: _teachers,
              classes: _classes,
              constraints: _constraints,
              teacherRules: _teacherRules,
            );
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.82,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.person_add_alt_1_rounded,
                            color: Color(0xFF7C3AED)),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Trợ lý Tìm GV dạy thay',
                            style: TextStyle(
                                fontSize: 15.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (plans.isNotEmpty)
                          FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                            onPressed: () async {
                              final txt = TimetableSolverService
                                  .formatSubstituteZaloText(
                                absentTeacherName: tObj.name,
                                day: selectedDay,
                                plans: plans,
                              );
                              await Clipboard.setData(ClipboardData(text: txt));
                              _toast('Đã copy phương án dạy thay để dán Zalo!');
                            },
                            icon: const Icon(Icons.copy_rounded, size: 15),
                            label: const Text('Copy Zalo',
                                style: TextStyle(fontSize: 12)),
                          ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: selectedTeacherId,
                      isDense: true,
                      decoration: InputDecoration(
                        labelText: 'Giáo viên báo nghỉ',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10)),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                      ),
                      items: [
                        for (final t in activeTeachers)
                          DropdownMenuItem(
                            value: t.id,
                            child: Text(
                              tkbCleanTeacherName(t.name),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setModalState(() => selectedTeacherId = v);
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (int d = 2; d <= 7; d++)
                          ChoiceChip(
                            label: Text(tkbDayShort(d),
                                style: const TextStyle(fontSize: 11.5)),
                            selected: selectedDay == d,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) =>
                                setModalState(() => selectedDay = d),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('Cả ngày',
                              style: TextStyle(fontSize: 11.5)),
                          selected: selectedSession == 'all',
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) =>
                              setModalState(() => selectedSession = 'all'),
                        ),
                        ChoiceChip(
                          label: const Text('Sáng',
                              style: TextStyle(fontSize: 11.5)),
                          selected: selectedSession == 'morning',
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) =>
                              setModalState(() => selectedSession = 'morning'),
                        ),
                        ChoiceChip(
                          label: const Text('Chiều',
                              style: TextStyle(fontSize: 11.5)),
                          selected: selectedSession == 'afternoon',
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => setModalState(
                              () => selectedSession = 'afternoon'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: plans.isEmpty
                          ? Center(
                              child: Text(
                                '${tkbCleanTeacherName(tObj.name)} không có tiết dạy vào ${tkbDayLabel(selectedDay)}.',
                                style: TextStyle(color: cs.onSurfaceVariant),
                              ),
                            )
                          : ListView.separated(
                              itemCount: plans.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (_, idx) {
                                final p = plans[idx];
                                final sessLabel = p.entry.session == 'morning'
                                    ? 'Sáng'
                                    : 'Chiều';
                                return Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    border:
                                        Border.all(color: cs.outlineVariant),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '$sessLabel Tiết ${p.entry.period} • Lớp ${p.entry.className} — ${p.entry.gridSubjectLabel}',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      if (p.candidates.isEmpty)
                                        const Text(
                                          'Không có GV nào đang rảnh vào tiết này.',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFFDC2626),
                                          ),
                                        )
                                      else
                                        for (int i = 0;
                                            i < p.candidates.length;
                                            i++)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                                bottom: 4),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  p.candidates[i].isSameSubject
                                                      ? Icons.star_rounded
                                                      : (p.candidates[i]
                                                              .isCrossSubject
                                                          ? Icons
                                                              .check_circle_outline_rounded
                                                          : Icons
                                                              .person_outline_rounded),
                                                  size: 15,
                                                  color: p.candidates[i]
                                                          .isSameSubject
                                                      ? const Color(0xFF059669)
                                                      : (p.candidates[i]
                                                              .isCrossSubject
                                                          ? const Color(
                                                              0xFF0284C7)
                                                          : cs.onSurfaceVariant),
                                                ),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: Text(
                                                    '${i + 1}. ${p.candidates[i].teacherName} (${p.candidates[i].reasonLabel})',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight: i == 0
                                                          ? FontWeight.w700
                                                          : FontWeight.w500,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showBatchCompareSheet(SavedTimetableBatch oldBatch) async {
    final diff = TimetableSolverService.compareBatches(
      oldBatch: oldBatch,
      newEntries: _entries,
      newBatchName: _activeBatchName,
      classes: _classes,
      teachers: _teachers,
    );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.82,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.compare_arrows_rounded,
                        color: Color(0xFF0284C7)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'So sánh 2 Đợt TKB',
                            style: TextStyle(
                                fontSize: 15.5, fontWeight: FontWeight.w800),
                          ),
                          Text(
                            '"${diff.oldBatchName}" → "${diff.newBatchName}"',
                            style: TextStyle(
                                fontSize: 11.5, color: cs.onSurfaceVariant),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: () async {
                        await Clipboard.setData(
                            ClipboardData(text: diff.zaloSummaryText));
                        _toast('Đã copy thông báo thay đổi TKB cho Zalo!');
                      },
                      icon: const Icon(Icons.copy_rounded, size: 15),
                      label: const Text('Copy Zalo',
                          style: TextStyle(fontSize: 12)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (!diff.hasChanges)
                  const Expanded(
                    child: Center(
                      child: Text(
                        'Hai đợt TKB hoàn toàn giống nhau, không có tiết nào thay đổi.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: ListView(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0284C7)
                                .withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'Tổng hợp: ${diff.classDiffs.length} lớp học và ${diff.teacherDiffs.length} giáo viên có thay đổi tiết.',
                            style: const TextStyle(
                                fontSize: 12.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (diff.classDiffs.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          const Text(
                            '1. Các lớp thay đổi',
                            style: TextStyle(
                                fontSize: 13.5, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 6),
                          for (final cd in diff.classDiffs)
                            _auditCard(
                              title: 'Lớp ${cd.name}',
                              ok: false,
                              summary: '${cd.changes.length} tiết thay đổi',
                              details: cd.changes,
                            ),
                        ],
                        if (diff.teacherDiffs.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          const Text(
                            '2. Các giáo viên thay đổi',
                            style: TextStyle(
                                fontSize: 13.5, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 6),
                          for (final td in diff.teacherDiffs)
                            _auditCard(
                              title: td.name,
                              ok: false,
                              summary: '${td.changes.length} tiết thay đổi',
                              details: td.changes,
                            ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showScoreAndWarningsSheet() async {
    final curOpt = _solveCandidates.isNotEmpty
        ? _solveCandidates[
            _activeCandidateIndex.clamp(0, _solveCandidates.length - 1)]
        : null;
    final missing = curOpt?.missingConstraints ?? const <String>[];
    final scoreColor = _lastScore >= 95
        ? const Color(0xFF059669)
        : const Color(0xFFF59E0B);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.62,
          minChildSize: 0.35,
          maxChildSize: 0.92,
          builder: (_, scrollCtrl) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: scoreColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: scoreColor.withValues(alpha: 0.5)),
                      ),
                      child: Text(
                        '$_lastScore%',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: scoreColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Chi tiết điểm & cảnh báo TKB',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Đã xếp $_lastPlaced/$_lastRequested tiết${curOpt != null ? " • ${curOpt.shortLabel}" : ""}',
                            style: TextStyle(
                              fontSize: 12,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    if (missing.isEmpty && _warnings.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF059669)
                              .withValues(alpha: isDark ? 0.16 : 0.10),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: const Color(0xFF059669)
                                .withValues(alpha: 0.45),
                          ),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.verified_rounded,
                                color: Color(0xFF059669), size: 22),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Phương án hiện tại đã đạt 100% ràng buộc và không có cảnh báo nào.',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (missing.isNotEmpty) ...[
                      Text(
                        'Ràng buộc chưa đạt 100% (${missing.length})',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: isDark
                              ? const Color(0xFFFBBF24)
                              : const Color(0xFFB45309),
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (int i = 0; i < missing.length; i++)
                        Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B)
                                .withValues(alpha: isDark ? 0.13 : 0.08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(0xFFF59E0B)
                                  .withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${i + 1}. ',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: isDark
                                      ? const Color(0xFFFBBF24)
                                      : const Color(0xFFB45309),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  missing[i],
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 10),
                    ],
                    if (_warnings.isNotEmpty) ...[
                      Text(
                        'Lưu ý / Cảnh báo từ bộ xếp TKB (${_warnings.length})',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final w in _warnings)
                        Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest
                                .withValues(alpha: isDark ? 0.45 : 0.65),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '⚠️ $w',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                      const SizedBox(height: 10),
                    ],
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (_solveCandidates.length >= 2) ...[
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                _showCompareCandidatesSheet();
                              },
                              icon: const Icon(Icons.compare_arrows_rounded,
                                  size: 16),
                              label: const Text(
                                'So sánh các PA',
                                style: TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _showBghAuditSheet();
                            },
                            icon:
                                const Icon(Icons.fact_check_rounded, size: 16),
                            label: const Text(
                              'Thẩm định chi tiết',
                              style: TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showBghAuditSheet() async {
    final report = TimetableSolverService.generateBghAuditReport(
      classes: _classes,
      teachers: _teachers,
      entries: _entries,
      slotConfig: _slotConfig,
    );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.78,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      report.isReadyToSign
                          ? Icons.verified_rounded
                          : Icons.fact_check_rounded,
                      color: report.isReadyToSign
                          ? const Color(0xFF059669)
                          : const Color(0xFFD97706),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Thẩm định chất lượng TKB cho BGH',
                            style: TextStyle(
                                fontSize: 15.5, fontWeight: FontWeight.w800),
                          ),
                          Text(
                            report.isReadyToSign
                                ? 'Đạt các tiêu chí cứng — sẵn sàng rà soát & ký ban hành'
                                : 'Còn một số điểm BGH cần xem lại trước khi ban hành',
                            style: TextStyle(
                                fontSize: 11.5, color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ListView(
                    children: [
                      _auditCard(
                        title: '1. Trống tiết giữa buổi của Lớp học',
                        ok: report.classSessionGapIssues.isEmpty,
                        summary: report.classSessionGapIssues.isEmpty
                            ? '0 lớp bị trống tiết giữa buổi (đạt chuẩn)'
                            : 'Phát hiện ${report.classSessionGapIssues.length} buổi bị trống tiết giữa buổi',
                        details: report.classSessionGapIssues.take(8).toList(),
                      ),
                      _auditCard(
                        title: '2. Y tế học đường (GDTC / GDQP&AN) & Tiết 5 môn nặng',
                        ok: report.peHealthViolations.isEmpty,
                        summary: report.peHealthViolations.isEmpty
                            ? '0 vi phạm GDTC/GDQP&AN • ${report.heavyPeriod5Count} tiết môn nặng xếp Tiết 5 Sáng'
                            : '${report.peHealthViolations.length} vi phạm y tế GDTC/GDQP&AN',
                        details: report.peHealthViolations.take(8).toList(),
                      ),
                      _auditCard(
                        title: '3. Tiết trống giữa buổi (lõng chõng) của GV',
                        ok: report.totalTeacherGaps <= 10,
                        summary:
                            'Tổng ${report.totalTeacherGaps} tiết trống/tuần toàn trường',
                        details: report.topTeacherGapDetails,
                      ),
                      _auditCard(
                        title: '4. Ngày nghỉ trọn vẹn trong tuần của GV',
                        ok: report.teachersFullWeekNames.isEmpty,
                        summary:
                            '${report.teachersWithDayOff}/${report.totalActiveTeachers} GV có ít nhất 1 ngày nghỉ trọn vẹn',
                        details: report.teachersFullWeekNames.isEmpty
                            ? const []
                            : [
                                'GV dạy kín cả tuần (${report.teachersFullWeekNames.length}): ${report.teachersFullWeekNames.take(8).join(', ')}${report.teachersFullWeekNames.length > 8 ? '...' : ''}'
                              ],
                      ),
                      _auditCard(
                        title: '5. Định mức tiết GV (TT 99/2026) & Chờ GV',
                        ok: report.placeholderPeriods == 0 &&
                            report.teacherOverloadWarnings.isEmpty,
                        summary: report.placeholderPeriods > 0
                            ? 'Còn ${report.placeholderPeriods} tiết [Chờ GV] • ${report.teacherOverloadWarnings.length} GV tăng giờ/vượt chuẩn'
                            : '0 tiết [Chờ GV] • ${report.teacherOverloadWarnings.length} GV có tăng giờ so với chuẩn',
                        details:
                            report.teacherOverloadWarnings.take(8).toList(),
                      ),
                      if (report.lockedCount > 0)
                        _auditCard(
                          title: '6. Ô TKB đang Ghim khóa (🔒)',
                          ok: true,
                          summary:
                              'Đang giữ cố định ${report.lockedCount} tiết khi xếp lại',
                          details: const [],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _auditCard({
    required String title,
    required bool ok,
    required String summary,
    required List<String> details,
  }) {
    final color = ok ? const Color(0xFF059669) : const Color(0xFFD97706);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  ok ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
                  size: 17,
                  color: color,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(title,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(summary,
                style: TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w600, color: color)),
            for (final d in details)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text('• $d', style: const TextStyle(fontSize: 11.5)),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _onTapTargetSlot({
    required int targetDay,
    required String targetSession,
    required int targetPeriod,
    required TkbMovePlan plan,
  }) async {
    final statusColor = plan.status == TkbMoveStatus.clean
        ? const Color(0xFF059669)
        : (plan.status == TkbMoveStatus.caution
            ? const Color(0xFFD97706)
            : const Color(0xFFDC2626));
    final statusTitle = plan.status == TkbMoveStatus.clean
        ? (plan.steps.length == 1
            ? 'Chuyển tiết sạch (0 vi phạm)'
            : 'Đổi tiết sạch (0 vi phạm)')
        : (plan.status == TkbMoveStatus.caution
            ? (plan.isChainSwap
                ? 'Đổi dây chuyền hợp lệ (${plan.steps.length} tiết dịch chuyển)'
                : 'Đổi được — có lưu ý ràng buộc mềm')
            : 'Xung đột ràng buộc bắt buộc');

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.78,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      plan.status == TkbMoveStatus.clean
                          ? Icons.check_circle_rounded
                          : (plan.status == TkbMoveStatus.caution
                              ? Icons.swap_horiz_rounded
                              : Icons.error_rounded),
                      color: statusColor,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        statusTitle,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: statusColor,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(ctx, false),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (plan.steps.isNotEmpty) ...[
                          Text(
                            plan.isChainSwap
                                ? 'Các tiết sẽ tự động đổi theo dây chuyền (${plan.steps.length} bước):'
                                : 'Thao tác sẽ thực hiện:',
                            style: const TextStyle(
                                fontSize: 12.5, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerHighest
                                  .withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (int i = 0; i < plan.steps.length; i++)
                                  Padding(
                                    padding: EdgeInsets.only(
                                        bottom: i == plan.steps.length - 1 ? 0 : 5),
                                    child: Text(
                                      '${i + 1}. ${plan.steps[i].describe()}',
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        const Text(
                          'Kiểm tra Ràng buộc Bắt buộc (Cứng):',
                          style: TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        if (plan.hardIssues.isEmpty)
                          const Text(
                            '• Không vi phạm ràng buộc cứng nào (lớp, GV, phòng, SHCM, 2 điểm trường, y tế GDTC đều hợp lệ).',
                            style: TextStyle(
                                fontSize: 12, color: Color(0xFF059669)),
                          )
                        else
                          for (final hi in plan.hardIssues)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                '• $hi',
                                style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFFDC2626),
                                    fontWeight: FontWeight.w600),
                              ),
                            ),
                        const SizedBox(height: 10),
                        const Text(
                          'Ảnh hưởng Ràng buộc Ưu tiên (Mềm) & Sư phạm:',
                          style: TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        if (plan.softImpacts.isEmpty)
                          const Text(
                            '• Hợp lý, không phát sinh ảnh hưởng xấu tới ràng buộc mềm.',
                            style: TextStyle(
                                fontSize: 12, color: Color(0xFF059669)),
                          )
                        else
                          for (final si in plan.softImpacts)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                '• $si',
                                style: const TextStyle(
                                    fontSize: 12, color: Color(0xFFD97706)),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Đóng'),
                      ),
                    ),
                    if (plan.steps.isNotEmpty && !plan.outOfFrame) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: statusColor,
                          ),
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(
                            plan.hardIssues.isEmpty
                                ? (plan.isChainSwap
                                    ? 'Áp dụng đổi dây chuyền'
                                    : 'Áp dụng đổi ngay')
                                : 'Vẫn ép đổi (có xung đột)',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    if (confirmed != true) return;

    _pushUndoSnapshot();
    setState(() {
      for (final st in plan.steps) {
        final idx = _entries.indexWhere((e) => identical(e, st.original));
        if (idx >= 0) {
          _entries[idx] = st.original.copyWith(
            day: st.toDay,
            session: st.toSession,
            period: st.toPeriod,
          );
        }
      }
      _swapFirst = null;
    });
    await _persistDraft();
    _toast(plan.isChainSwap
        ? 'Đã áp dụng đổi dây chuyền (${plan.steps.length} tiết).'
        : 'Đã cập nhật TKB thành công.');
  }

  Widget _buildPccmSummaryTable() {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Gom theo từng Giáo viên từ _assignments
    final grouped = <String, List<TkbAssignment>>{};
    final nameByKey = <String, String>{};
    final teacherByKey = <String, TkbTeacherItem?>{};

    for (final a in _assignments) {
      final clean = tkbCleanTeacherName(a.teacherName);
      final key = a.teacherId.isNotEmpty
          ? 'id:${a.teacherId}'
          : 'name:${clean.toLowerCase()}';
      grouped.putIfAbsent(key, () => []).add(a);
      nameByKey.putIfAbsent(key, () => clean);
      if (!teacherByKey.containsKey(key)) {
        TkbTeacherItem? found;
        for (final t in _teachers) {
          if ((a.teacherId.isNotEmpty && t.id == a.teacherId) ||
              tkbCleanTeacherName(t.name).toLowerCase() == clean.toLowerCase()) {
            found = t;
            break;
          }
        }
        teacherByKey[key] = found;
      }
    }

    final keys = grouped.keys.toList()
      ..sort((a, b) => (nameByKey[a] ?? '').compareTo(nameByKey[b] ?? ''));

    int grandTotalPeriods = 0;
    int overTeacherCount = 0;
    int underTeacherCount = 0;

    final rows = <({
      String name,
      TkbTeacherItem? teacher,
      int totalPeriods,
      int stdPeriods,
      int reductionPeriods,
      List<String> subjectLines,
    })>[];

    for (final k in keys) {
      final items = grouped[k]!;
      final name = nameByKey[k] ?? '';
      final tObj = teacherByKey[k];
      int totalP = 0;
      final bySub = <String, List<String>>{};
      final subPeriodSum = <String, int>{};

      for (final a in items) {
        final resolved = a.resolveClasses(_classes);
        final pTerm = a.effectivePeriodsForTerm(_activeTerm);
        final cnt = resolved.isNotEmpty ? resolved.length : 1;
        final subTotal = pTerm * cnt;
        totalP += subTotal;
        final subLabel = a.displaySubject;
        subPeriodSum[subLabel] = (subPeriodSum[subLabel] ?? 0) + subTotal;
        final bucket = bySub.putIfAbsent(subLabel, () => []);
        if (resolved.isEmpty) {
          final gl = a.grade.isNotEmpty ? 'K${a.grade}' : 'Toàn trường';
          if (!bucket.contains(gl)) bucket.add(gl);
        } else {
          for (final c in resolved) {
            if (!bucket.contains(c.name)) bucket.add(c.name);
          }
        }
      }

      final norm = tObj != null
          ? tkbComputeTeacherNorm(
              teacher: tObj,
              classes: _classes,
              assignments: _assignments,
              activeTerm: _activeTerm,
            )
          : null;
      final stdP = norm?.standardPeriods ?? 20;
      final redP = norm?.totalReductionPeriods ?? 0;

      grandTotalPeriods += totalP;
      if (totalP > stdP) overTeacherCount++;
      if (totalP < stdP) underTeacherCount++;

      final lines = <String>[];
      bySub.forEach((sub, clsNames) {
        final sp = subPeriodSum[sub] ?? 0;
        lines.add('$sub (${sp}t): ${clsNames.join(', ')}');
      });

      rows.add((
        name: name,
        teacher: tObj,
        totalPeriods: totalP,
        stdPeriods: stdP,
        reductionPeriods: redP,
        subjectLines: lines,
      ));
    }

    if (rows.isEmpty) {
      return Center(
        child: Text(
          'Chưa có dữ liệu PCCM cho ${tkbTermShortLabel(_activeTerm)}.',
          style: TextStyle(color: cs.onSurfaceVariant),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: isDark ? 0.5 : 0.65),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${rows.length} GV • Tổng $grandTotalPeriods tiết (${tkbTermShortLabel(_activeTerm)})',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                ),
                if (overTeacherCount > 0)
                  _tinyTag('Thừa giờ: $overTeacherCount GV', const Color(0xFFF59E0B)),
                if (underTeacherCount > 0)
                  _tinyTag('Thiếu ĐM: $underTeacherCount GV', const Color(0xFF0284C7)),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 20),
            itemCount: rows.length,
            itemBuilder: (ctx, i) {
              final r = rows[i];
              final tObj = r.teacher;
              final diff = r.totalPeriods - r.stdPeriods;
              final badgeColor = diff > 0
                  ? const Color(0xFFF59E0B)
                  : (diff == 0
                      ? const Color(0xFF059669)
                      : const Color(0xFF0284C7));
              final diffLabel = diff > 0
                  ? '+${diff}t'
                  : (diff == 0 ? 'Đủ' : '${diff}t');
              final roleAccent =
                  tObj != null ? _teacherRoleAccentColor(tObj) : null;
              final roleLabel =
                  tObj != null ? tkbSchoolRoleLabel(tObj.schoolRole) : '';
              final hrName =
                  tObj != null ? _homeroomClassNameFor(tObj) : '';

              return Card(
                margin: const EdgeInsets.only(bottom: 6),
                color: roleAccent != null
                    ? Color.alphaBlend(
                        roleAccent.withValues(alpha: isDark ? 0.10 : 0.05),
                        isDark
                            ? cs.surfaceContainerHigh
                            : cs.surfaceContainerLowest,
                      )
                    : null,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: roleAccent != null
                        ? roleAccent.withValues(alpha: 0.5)
                        : cs.outlineVariant.withValues(alpha: 0.45),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (roleAccent != null)
                            Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.only(right: 6),
                              decoration: BoxDecoration(
                                color: roleAccent,
                                shape: BoxShape.circle,
                              ),
                            ),
                          Expanded(
                            child: Text(
                              '${i + 1}. ${r.name}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: badgeColor.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                  color: badgeColor.withValues(alpha: 0.45)),
                            ),
                            child: Text(
                              '${r.totalPeriods}/${r.stdPeriods}t ($diffLabel)',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: badgeColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (roleLabel.isNotEmpty ||
                          hrName.isNotEmpty ||
                          r.reductionPeriods > 0) ...[
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 5,
                          runSpacing: 4,
                          children: [
                            if (roleLabel.isNotEmpty)
                              _roleTag(
                                roleLabel,
                                _schoolRoleColor(tObj!.schoolRole),
                                icon: _schoolRoleIcon(tObj.schoolRole),
                              ),
                            if (hrName.isNotEmpty)
                              _roleTag(
                                'GVCN $hrName',
                                const Color(0xFFF59E0B),
                                icon: Icons.star_rounded,
                              ),
                            if (r.reductionPeriods > 0)
                              _tinyTag(
                                'Giảm ĐM -${r.reductionPeriods}t',
                                const Color(0xFF64748B),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 5),
                      for (final line in r.subjectLines)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            '• $line',
                            style: TextStyle(
                              fontSize: 12,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  // =========================================================================
  // TAB 4: QUẢN LÝ CÁC ĐỢT TKB ĐÃ LƯU (LƯU / SỬA / XÓA / XÁC NHẬN ÁP DỤNG)
  // =========================================================================
  Widget _buildBatchesTab(ColorScheme cs, bool isDark) {
    if (_savedBatches.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Chưa có đợt TKB nào được lưu. Sau khi xếp TKB ở tab "Xếp TKB", bấm "Lưu & Áp dụng" để lưu theo từng đợt.',
            textAlign: TextAlign.center,
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      itemCount: _savedBatches.length,
      itemBuilder: (ctx, i) {
        final b = _savedBatches[i];
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: b.isApplied
                ? const BorderSide(color: Color(0xFF059669), width: 1.5)
                : BorderSide.none,
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        b.name,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (b.isApplied)
                      _tinyTag('Đang áp dụng', const Color(0xFF059669)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Tạo: ${b.createdAt} • ${b.classes.length} lớp • ${b.entries.length} tiết (${b.score}%)',
                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                ),
                if (b.note.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text('Ghi chú: ${b.note}',
                      style: const TextStyle(fontSize: 12)),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                      ),
                      onPressed: () {
                        setState(() => _applyBatchToWorkspace(b, keepId: true));
                        _tabCtrl.animateTo(2);
                        _toast('Đã mở "${b.name}" để xem & chỉnh sửa.');
                      },
                      icon: const Icon(Icons.edit_rounded, size: 15),
                      label: const Text('Mở & Sửa',
                          style: TextStyle(fontSize: 12)),
                    ),
                    if (!b.isApplied)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF059669),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          minimumSize: Size.zero,
                        ),
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (dCtx) => AlertDialog(
                              title: const Text('Xác nhận áp dụng TKB'),
                              content: Text(
                                  'Đặt "${b.name}" làm Thời khóa biểu chính thức đang áp dụng?'),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(dCtx, false),
                                    child: const Text('Hủy')),
                                FilledButton(
                                    onPressed: () => Navigator.pop(dCtx, true),
                                    child: const Text('Áp dụng')),
                              ],
                            ),
                          );
                          if (ok != true) return;
                          final now = _nowStamp();
                          final next = _savedBatches
                              .map((x) => x.id == b.id
                                  ? x.copyWith(isApplied: true, appliedAt: now)
                                  : x.copyWith(isApplied: false))
                              .toList();
                          await TimetableSolverService.saveBatches(next);
                          if (mounted) setState(() => _savedBatches = next);
                          _toast('Đã xác nhận áp dụng "${b.name}".');
                        },
                        icon: const Icon(Icons.check_rounded, size: 15),
                        label: const Text('Áp dụng',
                            style: TextStyle(fontSize: 12)),
                      ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        minimumSize: Size.zero,
                      ),
                      onPressed: _entries.isEmpty
                          ? null
                          : () => _showBatchCompareSheet(b),
                      icon: const Icon(Icons.compare_arrows_rounded, size: 14),
                      label: const Text('So sánh', style: TextStyle(fontSize: 11.5)),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        minimumSize: Size.zero,
                      ),
                      onPressed: () => _exportFormat('excel', batch: b),
                      icon: const Icon(Icons.table_chart_rounded, size: 14),
                      label: const Text('Excel', style: TextStyle(fontSize: 11.5)),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        minimumSize: Size.zero,
                      ),
                      onPressed: () => _exportFormat('pdf', batch: b),
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 14),
                      label: const Text('PDF', style: TextStyle(fontSize: 11.5)),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        minimumSize: Size.zero,
                      ),
                      onPressed: () => _exportFormat('word', batch: b),
                      icon: const Icon(Icons.description_rounded, size: 14),
                      label: const Text('Word', style: TextStyle(fontSize: 11.5)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded,
                          size: 19, color: Colors.redAccent),
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (dCtx) => AlertDialog(
                            title: const Text('Xóa đợt TKB?'),
                            content: Text('Bạn có chắc muốn xóa "${b.name}"?'),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(dCtx, false),
                                  child: const Text('Hủy')),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                    backgroundColor: Colors.red),
                                onPressed: () => Navigator.pop(dCtx, true),
                                child: const Text('Xóa'),
                              ),
                            ],
                          ),
                        );
                        if (ok != true) return;
                        final next =
                            _savedBatches.where((x) => x.id != b.id).toList();
                        await TimetableSolverService.saveBatches(next);
                        if (mounted) setState(() => _savedBatches = next);
                        _toast('Đã xóa "${b.name}".');
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // =========================================================================
  // BOTTOM SHEETS: THÊM/SỬA PCCM, LỚP, GV, RÀNG BUỘC GV, PHÒNG BỘ MÔN
  // =========================================================================
  Future<void> _showTeacherPccmDetailSheet({
    required String teacherId,
    required String teacherName,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final cs = Theme.of(ctx).colorScheme;
          final cleanName = tkbCleanTeacherName(teacherName);
          final teacherItems = _assignments.where((a) {
            if (teacherId.isNotEmpty && a.teacherId == teacherId) return true;
            return tkbCleanTeacherName(a.teacherName).toLowerCase() ==
                cleanName.toLowerCase();
          }).toList();
          final tRules = _teacherRules.where((r) {
            if (teacherId.isNotEmpty && r.teacherId == teacherId) return true;
            return tkbCleanTeacherName(tkbCleanTeacherName(r.teacherName)).toLowerCase() ==
                cleanName.toLowerCase();
          }).toList();
          final tIdx = _teachers.indexWhere((t) =>
              (teacherId.isNotEmpty && t.id == teacherId) ||
              tkbCleanTeacherName(t.name).toLowerCase() ==
                  cleanName.toLowerCase());
          final tObj = tIdx >= 0 ? _teachers[tIdx] : null;
          final shownShort =
              tkbTeacherDisplayName(teacherId, cleanName, _teachers);
          int totalPeriods = 0;
          for (final a in teacherItems) {
            final cnt = a.resolveClasses(_classes).length;
            totalPeriods +=
                a.effectivePeriodsForTerm(_activeTerm) * (cnt > 0 ? cnt : 1);
          }

          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.84,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              cleanName,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              'Hiển thị TKB: $shownShort • Tổng $totalPeriods tiết (${tkbTermShortLabel(_activeTerm)})',
                              style: TextStyle(
                                  fontSize: 12, color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () async {
                          await _showAssignmentEditorSheet(
                            preselectedTeacherId: teacherId,
                            preselectedTeacherName: cleanName,
                          );
                          setS(() {});
                        },
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: const Text('Thêm môn',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (tObj != null)
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ActionChip(
                          avatar: const Icon(Icons.badge_rounded, size: 15),
                          label: Text(
                            'Tên TKB: $shownShort',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: () async {
                            final ctrl =
                                TextEditingController(text: tObj.displayName);
                            final ok = await showDialog<bool>(
                              context: ctx,
                              builder: (dCtx) => AlertDialog(
                                title: const Text('Tên hiển thị trên TKB lớp'),
                                content: TextField(
                                  controller: ctrl,
                                  decoration: InputDecoration(
                                    labelText: 'Tên ngắn (tránh trùng tên)',
                                    hintText: 'Mặc định: $shownShort',
                                    border: const OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dCtx, false),
                                      child: const Text('Hủy')),
                                  FilledButton(
                                      onPressed: () =>
                                          Navigator.pop(dCtx, true),
                                      child: const Text('Lưu')),
                                ],
                              ),
                            );
                            if (ok == true) {
                              setState(() {
                                _teachers[tIdx] = tObj.copyWith(
                                    displayName: ctrl.text.trim());
                              });
                              setS(() {});
                              await _persistDraft();
                            }
                          },
                        ),
                        ActionChip(
                          avatar: const Icon(Icons.person_off_rounded, size: 15),
                          label: Text(
                            'Ràng buộc lịch cá nhân (${tRules.length})',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: () async {
                            await _showAddTeacherRuleSheet();
                            setS(() {});
                          },
                        ),
                      ],
                    ),
                  const SizedBox(height: 8),
                  const Text(
                    'Các môn học, phân môn & lớp dạy (chạm để sửa chi tiết):',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: teacherItems.isEmpty
                        ? Center(
                            child: Text(
                              'Giáo viên chưa có phân công nào.',
                              style: TextStyle(color: cs.onSurfaceVariant),
                            ),
                          )
                        : ListView.builder(
                            itemCount: teacherItems.length,
                            itemBuilder: (_, i) {
                              final a = teacherItems[i];
                              final resolved = a.resolveClasses(_classes);
                              final classLabel = a.classIds.isEmpty
                                  ? (a.grade.isNotEmpty
                                      ? 'Cả khối ${a.grade} (${resolved.length} lớp)'
                                      : 'Toàn trường (${resolved.length} lớp)')
                                  : resolved.map((c) => c.name).join(', ');
                              final pTerm =
                                  a.effectivePeriodsForTerm(_activeTerm);
                              final subTotal = pTerm *
                                  (resolved.isNotEmpty ? resolved.length : 1);

                              return Card(
                                margin: const EdgeInsets.only(bottom: 8),
                                child: ListTile(
                                  dense: true,
                                  onTap: () async {
                                    await _showAssignmentEditorSheet(
                                        editing: a);
                                    setS(() {});
                                  },
                                  title: Text(
                                    a.displaySubject,
                                    style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800),
                                  ),
                                  subtitle: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const SizedBox(height: 2),
                                      Text(
                                        pTerm == 0
                                            ? '$classLabel • Nghỉ ${tkbTermShortLabel(_activeTerm)} (0t)'
                                            : '$classLabel • $pTerm tiết/lớp (Tổng $subTotal tiết)',
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      if (a.termSummaryLabel.isNotEmpty ||
                                          a.doublePeriodCount > 0 ||
                                          a.roomGroup.isNotEmpty ||
                                          a.campus.isNotEmpty ||
                                          a.preferredSession != 'any')
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(top: 4),
                                          child: Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            children: [
                                              if (a.termSummaryLabel.isNotEmpty)
                                                _tinyTag(a.termSummaryLabel,
                                                    Colors.indigo),
                                              if (a.doublePeriodCount > 0)
                                                _tinyTag(
                                                    '${a.doublePeriodCount} cặp tiết đôi',
                                                    const Color(0xFF0284C7)),
                                              if (a.roomGroup.isNotEmpty)
                                                _tinyTag(a.roomGroup,
                                                    const Color(0xFF7C3AED)),
                                              if (a.campus.isNotEmpty)
                                                _tinyTag(a.campus,
                                                    const Color(0xFFD97706)),
                                              if (a.preferredSession != 'any')
                                                _tinyTag(
                                                    'Ưu tiên ${tkbSessionLabel(a.preferredSession)}',
                                                    const Color(0xFF059669)),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                  trailing: IconButton(
                                    icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 19,
                                        color: Colors.redAccent),
                                    onPressed: () async {
                                      setState(() => _assignments
                                          .removeWhere((x) => x.id == a.id));
                                      setS(() {});
                                      await _persistDraft();
                                    },
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showAssignmentEditorSheet({
    TkbAssignment? editing,
    String? preselectedTeacherId,
    String? preselectedTeacherName,
  }) async {
    String teacherId = editing?.teacherId ??
        preselectedTeacherId ??
        (_teachers.isNotEmpty ? _teachers.first.id : '');
    String teacherName = editing?.teacherName ??
        preselectedTeacherName ??
        (_teachers.isNotEmpty ? _teachers.first.name : '');
    final customTeacherCtrl = TextEditingController(
      text: _teachers.any((t) => t.id == teacherId) ? '' : teacherName,
    );
    String subject = editing?.subject ?? _subjects.first;
    String subSubject = editing?.subSubject ?? '';
    final customSubCtrl = TextEditingController(text: subSubject);
    String grade = editing?.grade ?? '';
    final selectedClassIds = Set<String>.from(editing?.classIds ?? const []);
    int periodsPerWeek = editing?.periodsPerWeek ?? 2;
    bool useTermPeriods = (editing?.periodsByTerm.isNotEmpty ?? false);
    bool showSubPhases = (editing?.periodsByTerm.keys
            .any((k) => k.contains('_p')) ??
        false);
    final termPeriods = <String, int>{
      'hk1': editing?.periodsByTerm['hk1'] ?? periodsPerWeek,
      'hk2': editing?.periodsByTerm['hk2'] ?? periodsPerWeek,
      if (editing?.periodsByTerm.containsKey('hk1_p1') == true)
        'hk1_p1': editing!.periodsByTerm['hk1_p1']!,
      if (editing?.periodsByTerm.containsKey('hk1_p2') == true)
        'hk1_p2': editing!.periodsByTerm['hk1_p2']!,
      if (editing?.periodsByTerm.containsKey('hk2_p1') == true)
        'hk2_p1': editing!.periodsByTerm['hk2_p1']!,
      if (editing?.periodsByTerm.containsKey('hk2_p2') == true)
        'hk2_p2': editing!.periodsByTerm['hk2_p2']!,
    };
    int doubleCount = editing?.doublePeriodCount ?? 0;
    String roomGroup = editing?.roomGroup ?? '';
    String preferredSession = editing?.preferredSession ?? 'any';
    String campus = editing?.campus ?? '';

    final curTeacher = _teachers.where((t) => t.id == teacherId).toList();
    String homeroomClassId =
        curTeacher.isNotEmpty ? curTeacher.first.homeroomClassId : '';
    final maxWeekCtrl = TextEditingController(
      text: (curTeacher.isNotEmpty && curTeacher.first.maxPeriodsPerWeek > 0)
          ? '${curTeacher.first.maxPeriodsPerWeek}'
          : '',
    );
    final teacherDisplayCtrl = TextEditingController(
      text: curTeacher.isNotEmpty ? curTeacher.first.displayName : '',
    );

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final gradeClasses = grade.isEmpty
              ? _classes
              : _classes.where((c) => c.grade == grade).toList();
          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              14,
              16,
              MediaQuery.of(ctx).viewInsets.bottom + 16,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    editing == null
                        ? 'Thêm phân công giảng dạy (PCCM)'
                        : 'Sửa phân công giảng dạy',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  if (_teachers.isNotEmpty)
                    DropdownButtonFormField<String>(
                      value: _teachers.any((t) => t.id == teacherId)
                          ? teacherId
                          : _teachers.first.id,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Giáo viên (từ vnEdu)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        for (final t in _teachers)
                          DropdownMenuItem(value: t.id, child: Text(tkbCleanTeacherName(t.name))),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        final t = _teachers.firstWhere((x) => x.id == v);
                        setS(() {
                          teacherId = t.id;
                          teacherName = t.name;
                          homeroomClassId = t.homeroomClassId;
                          maxWeekCtrl.text = t.maxPeriodsPerWeek > 0
                              ? '${t.maxPeriodsPerWeek}'
                              : '';
                          teacherDisplayCtrl.text = t.displayName;
                        });
                      },
                    )
                  else
                    TextField(
                      controller: customTeacherCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tên giáo viên',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: _subjects.contains(subject) ? subject : _subjects.first,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Môn học',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      for (final s in _subjects)
                        DropdownMenuItem(value: s, child: Text(s)),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setS(() {
                          subject = v;
                          final subs = tkbSubSubjectsFor(v);
                          if (subs.isNotEmpty && !subs.contains(subSubject)) {
                            subSubject = '';
                            customSubCtrl.text = '';
                          }
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  Builder(builder: (_) {
                    final presetSubs = tkbSubSubjectsFor(subject);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          presetSubs.isNotEmpty
                              ? 'Phân môn (trên TKB chỉ hiện tên phân môn nếu chọn):'
                              : 'Phân môn (tùy chọn, để trống nếu dạy cả môn):',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                        if (presetSubs.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              ChoiceChip(
                                label: const Text('Cả môn',
                                    style: TextStyle(fontSize: 12)),
                                visualDensity: VisualDensity.compact,
                                selected: subSubject.trim().isEmpty,
                                onSelected: (_) => setS(() {
                                  subSubject = '';
                                  customSubCtrl.text = '';
                                }),
                              ),
                              for (final sub in presetSubs)
                                ChoiceChip(
                                  label: Text(sub,
                                      style: const TextStyle(fontSize: 12)),
                                  visualDensity: VisualDensity.compact,
                                  selected: subSubject.trim() == sub,
                                  onSelected: (_) => setS(() {
                                    subSubject = sub;
                                    customSubCtrl.text = sub;
                                  }),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 6),
                        TextField(
                          controller: customSubCtrl,
                          onChanged: (v) => subSubject = v.trim(),
                          decoration: const InputDecoration(
                            labelText: 'Tên phân môn (VD: Vật lí, Hóa học, Lịch sử...)',
                            hintText: 'Để trống nếu không tách phân môn',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ],
                    );
                  }),
                  const SizedBox(height: 10),
                  const Text('Khối dạy:',
                      style:
                          TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('Tất cả'),
                        selected: grade.isEmpty,
                        onSelected: (_) => setS(() {
                          grade = '';
                          selectedClassIds.clear();
                        }),
                      ),
                      for (final g in _allGrades)
                        ChoiceChip(
                          label: Text('Khối $g'),
                          selected: grade == g,
                          onSelected: (_) => setS(() {
                            grade = g;
                            selectedClassIds.clear();
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Lớp dạy (không chọn = áp dụng cả khối ${grade.isEmpty ? "tất cả" : grade}):',
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final c in gradeClasses)
                        FilterChip(
                          label: Text(c.name, style: const TextStyle(fontSize: 12)),
                          selected: selectedClassIds.contains(c.id),
                          onSelected: (sel) => setS(() {
                            if (sel) {
                              selectedClassIds.add(c.id);
                            } else {
                              selectedClassIds.remove(c.id);
                            }
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Số tiết / tuần / lớp',
                                style: TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w700)),
                            _miniStepper(
                              value: periodsPerWeek,
                              minVal: 1,
                              maxVal: 10,
                              onChanged: (v) => setS(() {
                                periodsPerWeek = v;
                                if (doubleCount * 2 > v) {
                                  doubleCount = v ~/ 2;
                                }
                              }),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Số cặp tiết đôi (KT/TH)',
                                style: TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w700)),
                            _miniStepper(
                              value: doubleCount,
                              minVal: 0,
                              maxVal: periodsPerWeek ~/ 2,
                              onChanged: (v) => setS(() => doubleCount = v),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Tách số tiết riêng theo Học kì / Đợt (hỗ trợ 0 tiết)',
                      style: TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                    value: useTermPeriods,
                    onChanged: (v) => setS(() {
                      useTermPeriods = v;
                      if (v) {
                        termPeriods.putIfAbsent('hk1', () => periodsPerWeek);
                        termPeriods.putIfAbsent('hk2', () => periodsPerWeek);
                      }
                    }),
                  ),
                  if (useTermPeriods)
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: Colors.indigo.withValues(alpha: 0.3)),
                        color: Colors.indigo.withValues(alpha: 0.05),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('Học kì 1 (tiết/tuần)',
                                        style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700)),
                                    _miniStepper(
                                      value: termPeriods['hk1'] ?? periodsPerWeek,
                                      minVal: 0,
                                      maxVal: 10,
                                      onChanged: (v) => setS(
                                          () => termPeriods['hk1'] = v),
                                    ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('Học kì 2 (tiết/tuần)',
                                        style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700)),
                                    _miniStepper(
                                      value: termPeriods['hk2'] ?? periodsPerWeek,
                                      minVal: 0,
                                      maxVal: 10,
                                      onChanged: (v) => setS(
                                          () => termPeriods['hk2'] = v),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () => setS(() {
                                showSubPhases = !showSubPhases;
                                if (showSubPhases) {
                                  final h1 = termPeriods['hk1'] ?? periodsPerWeek;
                                  final h2 = termPeriods['hk2'] ?? periodsPerWeek;
                                  termPeriods.putIfAbsent('hk1_p1', () => h1);
                                  termPeriods.putIfAbsent('hk1_p2', () => h1);
                                  termPeriods.putIfAbsent('hk2_p1', () => h2);
                                  termPeriods.putIfAbsent('hk2_p2', () => h2);
                                }
                              }),
                              child: Text(
                                showSubPhases
                                    ? 'Ẩn chia nửa đầu / nửa cuối kì'
                                    : '+ Chia nhỏ theo Đợt 1 / Đợt 2 trong kì',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                          if (showSubPhases) ...[
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('HK1 - Đợt 1',
                                          style: TextStyle(fontSize: 11)),
                                      _miniStepper(
                                        value: termPeriods['hk1_p1'] ??
                                            termPeriods['hk1'] ??
                                            periodsPerWeek,
                                        minVal: 0,
                                        maxVal: 10,
                                        onChanged: (v) => setS(
                                            () => termPeriods['hk1_p1'] = v),
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('HK1 - Đợt 2',
                                          style: TextStyle(fontSize: 11)),
                                      _miniStepper(
                                        value: termPeriods['hk1_p2'] ??
                                            termPeriods['hk1'] ??
                                            periodsPerWeek,
                                        minVal: 0,
                                        maxVal: 10,
                                        onChanged: (v) => setS(
                                            () => termPeriods['hk1_p2'] = v),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('HK2 - Đợt 1',
                                          style: TextStyle(fontSize: 11)),
                                      _miniStepper(
                                        value: termPeriods['hk2_p1'] ??
                                            termPeriods['hk2'] ??
                                            periodsPerWeek,
                                        minVal: 0,
                                        maxVal: 10,
                                        onChanged: (v) => setS(
                                            () => termPeriods['hk2_p1'] = v),
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('HK2 - Đợt 2',
                                          style: TextStyle(fontSize: 11)),
                                      _miniStepper(
                                        value: termPeriods['hk2_p2'] ??
                                            termPeriods['hk2'] ??
                                            periodsPerWeek,
                                        minVal: 0,
                                        maxVal: 10,
                                        onChanged: (v) => setS(
                                            () => termPeriods['hk2_p2'] = v),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  TextField(
                    controller: teacherDisplayCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tên hiển thị GV trên TKB lớp (tránh trùng tên)',
                      hintText: 'Để trống = tự lấy tên ngắn (VD: Hùng V., Tú Tin)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: homeroomClassId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Lớp chủ nhiệm (nếu có)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            const DropdownMenuItem(
                                value: '', child: Text('Không chủ nhiệm')),
                            for (final c in _classes)
                              DropdownMenuItem(value: c.id, child: Text(c.name)),
                          ],
                          onChanged: (v) =>
                              setS(() => homeroomClassId = v ?? ''),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: maxWeekCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Tổng tiết tối đa/tuần',
                            hintText: 'VD: 19',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: roomGroup,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Phòng bộ môn / Sân tập',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            const DropdownMenuItem(
                                value: '', child: Text('Phòng lớp thường')),
                            for (final r in kDefaultRoomGroups)
                              DropdownMenuItem(value: r, child: Text(r)),
                          ],
                          onChanged: (v) => setS(() => roomGroup = v ?? ''),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: preferredSession,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Ưu tiên buổi',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'any', child: Text('Bất kỳ')),
                            DropdownMenuItem(
                                value: 'morning', child: Text('Buổi Sáng')),
                            DropdownMenuItem(
                                value: 'afternoon', child: Text('Buổi Chiều')),
                          ],
                          onChanged: (v) =>
                              setS(() => preferredSession = v ?? 'any'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: campus,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Điểm trường (ràng buộc 2 điểm trường)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem(
                          value: '', child: Text('Mặc định theo điểm trường của lớp')),
                      for (final cp in kDefaultCampuses)
                        DropdownMenuItem(value: cp, child: Text(cp)),
                    ],
                    onChanged: (v) => setS(() => campus = v ?? ''),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Lưu phân công'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (saved != true) return;

    if (teacherId.isEmpty && customTeacherCtrl.text.trim().isNotEmpty) {
      teacherName = customTeacherCtrl.text.trim();
      teacherId = 'gv_${DateTime.now().millisecondsSinceEpoch}';
      _teachers.add(TkbTeacherItem(id: teacherId, name: teacherName));
    }

    // Cập nhật tổng tiết tối đa & lớp chủ nhiệm cho GV
    final maxW = int.tryParse(maxWeekCtrl.text.trim()) ?? 0;
    setState(() {
      _teachers = _teachers.map((t) {
        if (t.id == teacherId) {
          return t.copyWith(
            maxPeriodsPerWeek: maxW,
            homeroomClassId: homeroomClassId,
            displayName: teacherDisplayCtrl.text.trim(),
          );
        }
        return t;
      }).toList();
      if (homeroomClassId.isNotEmpty) {
        _classes = _classes.map((c) {
          if (c.id == homeroomClassId) {
            return c.copyWith(
              homeroomTeacherId: teacherId,
              homeroomTeacherName: teacherName,
            );
          }
          return c;
        }).toList();
      }
      final savedTermMap = <String, int>{};
      if (useTermPeriods) {
        savedTermMap['hk1'] = termPeriods['hk1'] ?? periodsPerWeek;
        savedTermMap['hk2'] = termPeriods['hk2'] ?? periodsPerWeek;
        if (showSubPhases) {
          savedTermMap['hk1_p1'] = termPeriods['hk1_p1'] ?? savedTermMap['hk1']!;
          savedTermMap['hk1_p2'] = termPeriods['hk1_p2'] ?? savedTermMap['hk1']!;
          savedTermMap['hk2_p1'] = termPeriods['hk2_p1'] ?? savedTermMap['hk2']!;
          savedTermMap['hk2_p2'] = termPeriods['hk2_p2'] ?? savedTermMap['hk2']!;
        }
      }
      final newItem = TkbAssignment(
        id: editing?.id ?? 'asg_${DateTime.now().millisecondsSinceEpoch}',
        teacherId: teacherId,
        teacherName: teacherName,
        subject: subject,
        subSubject: customSubCtrl.text.trim(),
        grade: grade,
        classIds: selectedClassIds.toList(),
        periodsPerWeek: periodsPerWeek,
        periodsByTerm: savedTermMap,
        doublePeriodCount: doubleCount,
        roomGroup: roomGroup,
        preferredSession: preferredSession,
        campus: campus,
      );
      if (editing != null) {
        _assignments =
            _assignments.map((x) => x.id == editing.id ? newItem : x).toList();
      } else {
        _assignments.insert(0, newItem);
      }
    });
    await _persistDraft();
  }

  Future<void> _showAutoPccmFromLbgDialog() async {
    int weekCount = 5;
    int minConsistent = 2;
    String scope = _activeTerm.startsWith('hk2')
        ? 'hk2'
        : (_activeTerm.startsWith('hk1') ? 'hk1' : 'recent');
    bool replaceExisting = _assignments.isEmpty;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Tự tạo PCCM từ LBG nhiều tuần'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Quét Lịch báo giảng nhiều tuần của các giáo viên, lấy số tiết đồng thuận (lặp lại ở nhiều tuần) để lọc bỏ dạy thay hoặc tuần nghỉ lễ.',
                  style: TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                const Text('Phạm vi tuần LBG để quét:',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    ChoiceChip(
                      label: const Text('Các tuần gần nhất',
                          style: TextStyle(fontSize: 12)),
                      visualDensity: VisualDensity.compact,
                      selected: scope == 'recent',
                      onSelected: (_) => setD(() => scope = 'recent'),
                    ),
                    ChoiceChip(
                      label: const Text('Học kì 1 (T2–17)',
                          style: TextStyle(fontSize: 12)),
                      visualDensity: VisualDensity.compact,
                      selected: scope == 'hk1',
                      onSelected: (_) => setD(() => scope = 'hk1'),
                    ),
                    ChoiceChip(
                      label: const Text('Học kì 2 (T20–34)',
                          style: TextStyle(fontSize: 12)),
                      visualDensity: VisualDensity.compact,
                      selected: scope == 'hk2',
                      onSelected: (_) => setD(() => scope = 'hk2'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Số tuần quét',
                              style: TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w700)),
                          _miniStepper(
                            value: weekCount,
                            minVal: 3,
                            maxVal: 8,
                            onChanged: (v) => setD(() {
                              weekCount = v;
                              if (minConsistent > v) minConsistent = v;
                            }),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Trùng tối thiểu',
                              style: TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w700)),
                          _miniStepper(
                            value: minConsistent,
                            minVal: 2,
                            maxVal: weekCount,
                            onChanged: (v) => setD(() => minConsistent = v),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Thay thế toàn bộ PCCM hiện tại',
                      style: TextStyle(fontSize: 12.5)),
                  subtitle: Text(
                    replaceExisting
                        ? 'Xóa danh sách PCCM cũ và tạo mới từ LBG'
                        : 'Giữ PCCM cũ, chỉ thêm các mục chưa có',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  value: replaceExisting,
                  onChanged: (v) => setD(() => replaceExisting = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.auto_fix_high_rounded, size: 17),
              label: const Text('Bắt đầu quét'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    await _runAutoPccmFromLbg(
      weekCount: weekCount,
      minConsistentWeeks: minConsistent,
      scope: scope,
      replaceExisting: replaceExisting,
    );
  }

  Future<void> _runAutoPccmFromLbg({
    required int weekCount,
    required int minConsistentWeeks,
    required String scope,
    required bool replaceExisting,
  }) async {
    if (_autoBuildingPccm) return;
    setState(() => _autoBuildingPccm = true);
    try {
      final res = await widget.onBridgeCall('MOBILE_TKB_AUTO_PCCM_FROM_LBG', {
        'options': {
          'weekCount': weekCount,
          'minConsistentWeeks': minConsistentWeeks,
          'scope': scope,
          'classes': _classes.map((c) => c.toJson()).toList(),
          'teachers': _teachers.map((t) => t.toJson()).toList(),
        },
      });
      if (!mounted) return;
      if (res['ok'] != true) {
        _toast(
          (res['error'] ?? 'Không tạo được PCCM từ LBG.').toString(),
          isError: true,
        );
        return;
      }

      final rawList = (res['assignments'] is List) ? res['assignments'] as List : [];
      final scannedWeeks = (res['scannedWeeks'] is List)
          ? (res['scannedWeeks'] as List).map((e) => e.toString()).toList()
          : <String>[];
      final scannedTeachers = (res['scannedTeachers'] as num?)?.toInt() ?? 0;

      final built = <TkbAssignment>[];
      final ts = DateTime.now().millisecondsSinceEpoch;
      final termKeyForSave = scope == 'hk1'
          ? 'hk1'
          : (scope == 'hk2' ? 'hk2' : _activeTerm);

      for (int i = 0; i < rawList.length; i++) {
        final item = rawList[i];
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final tName = (m['teacherName'] ?? '').toString().trim();
        final sub = (m['subject'] ?? '').toString().trim();
        if (tName.isEmpty || sub.isEmpty) continue;
        final p = ((m['periodsPerWeek'] as num?)?.toInt() ?? 2).clamp(1, 10).toInt();
        final d = ((m['doublePeriodCount'] as num?)?.toInt() ?? 0).clamp(0, p ~/ 2).toInt();
        built.add(TkbAssignment(
          id: 'lbg_${ts}_$i',
          teacherId: (m['teacherId'] ?? '').toString().trim(),
          teacherName: tName,
          subject: sub,
          subSubject: (m['subSubject'] ?? '').toString().trim(),
          grade: (m['grade'] ?? '').toString().trim(),
          classIds: (m['classIds'] is List)
              ? (m['classIds'] as List).map((e) => e.toString()).toList()
              : const [],
          periodsPerWeek: p,
          periodsByTerm: termKeyForSave != 'all' ? {termKeyForSave: p} : const {},
          doublePeriodCount: d,
          preferredSession: (m['preferredSession'] ?? 'any').toString(),
        ));
      }

      if (built.isEmpty) {
        _toast(
          'Không tìm thấy phân công nào lặp lại đủ $minConsistentWeeks tuần trong LBG.',
          isError: true,
        );
        return;
      }

      setState(() {
        if (replaceExisting) {
          _assignments = built;
        } else {
          final existingKeys = _assignments
              .map((a) =>
                  '${a.teacherId}|${a.subject.toLowerCase()}|${a.subSubject.toLowerCase()}|${a.grade}|${(List<String>.from(a.classIds)..sort()).join(",")}')
              .toSet();
          for (final b in built) {
            final k =
                '${b.teacherId}|${b.subject.toLowerCase()}|${b.subSubject.toLowerCase()}|${b.grade}|${(List<String>.from(b.classIds)..sort()).join(",")}';
            if (!existingKeys.contains(k)) {
              _assignments.add(b);
            }
          }
        }
        // Tự lọc Môn chính + tối đa 1 Môn phụ từ LBG & tự gán HĐTN, HN cho GVCN
        _teachers = TimetableSolverService.inferMainSubjectsFromAssignments(
          teachers: _teachers,
          assignments: _assignments,
          classes: _classes,
          activeTerm: _activeTerm,
        );
      });
      await _persistDraft();
      _toast(
        'Đã tạo ${built.length} mục PCCM từ ${scannedWeeks.length} tuần LBG '
        '(${scannedWeeks.join(", ")}) của $scannedTeachers GV & tự lọc Môn chính/phụ.',
      );
    } catch (e) {
      if (mounted) _toast('Lỗi tự tạo PCCM từ LBG: $e', isError: true);
    } finally {
      if (mounted) setState(() => _autoBuildingPccm = false);
    }
  }

  Future<void> _showCurriculumTermPresetSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Khung số tiết HK1 / HK2 (GDPT 2018)',
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                  ),
                  FilledButton(
                    onPressed: () async {
                      int updated = 0;
                      setState(() {
                        _assignments = _assignments.map((a) {
                          for (final p in kGdpt2018ThcsTermPresets) {
                            final pSub = (p['subject'] as String).toLowerCase();
                            final pSub2 =
                                (p['subSubject'] as String).toLowerCase();
                            final matchMain =
                                a.subject.toLowerCase() == pSub &&
                                    a.subSubject.toLowerCase() == pSub2;
                            final matchFlat = pSub2.isNotEmpty &&
                                a.subject.toLowerCase() == pSub2 &&
                                a.subSubject.isEmpty;
                            if (matchMain || matchFlat) {
                              updated++;
                              final h1 = p['hk1'] as int;
                              final h2 = p['hk2'] as int;
                              return a.copyWith(
                                periodsPerWeek: h1,
                                periodsByTerm: {'hk1': h1, 'hk2': h2},
                              );
                            }
                          }
                          return a;
                        }).toList();
                      });
                      await _persistDraft();
                      if (ctx.mounted) Navigator.pop(ctx);
                      _toast(updated > 0
                          ? 'Đã áp khung tiết HK1/HK2 cho $updated mục PCCM.'
                          : 'Chưa có mục PCCM nào khớp tên môn để áp tự động.');
                    },
                    child: const Text('Áp vào PCCM'),
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Bấm "Áp vào PCCM" để tự điền số tiết HK1 & HK2 cho các môn/phân môn đã có trong PCCM. Bạn vẫn có thể bấm vào từng mục để chỉnh riêng.',
                style: TextStyle(fontSize: 12),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.separated(
                itemCount: kGdpt2018ThcsTermPresets.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final p = kGdpt2018ThcsTermPresets[i];
                  final label = tkbFormatSubjectDisplay(
                    p['subject'] as String,
                    p['subSubject'] as String,
                  );
                  return ListTile(
                    dense: true,
                    title: Text(label,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    trailing: Text(
                      'HK1: ${p['hk1']}t  •  HK2: ${p['hk2']}t',
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showClassesManagerSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.72,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text('Danh sách Lớp & Điểm trường',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w800)),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final nameCtrl = TextEditingController();
                        final ok = await showDialog<bool>(
                          context: ctx,
                          builder: (dCtx) => AlertDialog(
                            title: const Text('Thêm lớp học'),
                            content: TextField(
                              controller: nameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Tên lớp (VD: 6A, 7B)',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(dCtx, false),
                                  child: const Text('Hủy')),
                              FilledButton(
                                  onPressed: () => Navigator.pop(dCtx, true),
                                  child: const Text('Thêm')),
                            ],
                          ),
                        );
                        if (ok == true && nameCtrl.text.trim().isNotEmpty) {
                          final nm = nameCtrl.text.trim();
                          final cls = TkbClassItem(
                            id: 'cls_${DateTime.now().millisecondsSinceEpoch}',
                            name: nm,
                            grade: TkbClassItem.inferGradeFromClassName(nm),
                          );
                          setState(() => _classes.add(cls));
                          setS(() {});
                          await _persistDraft();
                        }
                      },
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text('Thêm lớp'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: _classes.length,
                  itemBuilder: (_, i) {
                    final c = _classes[i];
                    return ListTile(
                      dense: true,
                      title: Text('${c.name} (Khối ${c.grade})',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(
                        'GVCN: ${c.homeroomTeacherName.isEmpty ? "Chưa gán" : c.homeroomTeacherName}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: DropdownButton<String>(
                        value: kDefaultCampuses.contains(c.campus)
                            ? c.campus
                            : kDefaultCampuses.first,
                        underline: const SizedBox.shrink(),
                        items: [
                          for (final cp in kDefaultCampuses)
                            DropdownMenuItem(
                              value: cp,
                              child:
                                  Text(cp, style: const TextStyle(fontSize: 12)),
                            ),
                        ],
                        onChanged: (v) async {
                          if (v == null) return;
                          setState(() {
                            _classes[i] = c.copyWith(campus: v);
                          });
                          setS(() {});
                          await _persistDraft();
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showTeachersManagerSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.72,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text('Danh sách Giáo viên & Định mức tối đa',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w800)),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final nameCtrl = TextEditingController();
                        final ok = await showDialog<bool>(
                          context: ctx,
                          builder: (dCtx) => AlertDialog(
                            title: const Text('Thêm giáo viên'),
                            content: TextField(
                              controller: nameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Họ và tên giáo viên',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(dCtx, false),
                                  child: const Text('Hủy')),
                              FilledButton(
                                  onPressed: () => Navigator.pop(dCtx, true),
                                  child: const Text('Thêm')),
                            ],
                          ),
                        );
                        if (ok == true && nameCtrl.text.trim().isNotEmpty) {
                          setState(() => _teachers.add(TkbTeacherItem(
                                id: 'gv_${DateTime.now().millisecondsSinceEpoch}',
                                name: nameCtrl.text.trim(),
                              )));
                          setS(() {});
                          await _persistDraft();
                        }
                      },
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text('Thêm GV'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: _teachers.length,
                  itemBuilder: (_, i) {
                    final t = _teachers[i];
                    final shownName =
                        tkbTeacherDisplayName(t.id, t.name, _teachers);
                    final normInfo = tkbComputeTeacherNorm(
                      teacher: t,
                      classes: _classes,
                      assignments: _assignments,
                      activeTerm: _activeTerm,
                    );
                    return ListTile(
                      dense: true,
                      onTap: () async {
                        final dispCtrl =
                            TextEditingController(text: t.displayName);
                        String appointedLv = t.appointedLevel;
                        String roleVal = t.schoolRole;
                        final extraRedCtrl = TextEditingController(
                            text: t.extraReductionPeriods > 0
                                ? '${t.extraReductionPeriods}'
                                : '');
                        final stdCtrl = TextEditingController(
                            text: t.standardPeriodsPerWeek > 0
                                ? '${t.standardPeriodsPerWeek}'
                                : '');
                        final maxCtrl = TextEditingController(
                            text: t.maxPeriodsPerWeek > 0
                                ? '${t.maxPeriodsPerWeek}'
                                : '');
                        final selectedCross = Set<String>.from(t.crossSubjects);
                        final ok = await showDialog<bool>(
                          context: ctx,
                          builder: (dCtx) => StatefulBuilder(
                            builder: (dCtx, setD) => AlertDialog(
                              title: Text(t.isPlaceholder
                                  ? 'GV giữ chỗ / Thỉnh giảng'
                                  : 'Cấu hình GV & Môn kiêm nhiệm'),
                              content: SingleChildScrollView(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(tkbCleanTeacherName(t.name),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700)),
                                    const SizedBox(height: 10),
                                    TextField(
                                      controller: dispCtrl,
                                      decoration: InputDecoration(
                                        labelText: 'Tên ngắn hiển thị trong TKB lớp',
                                        hintText: 'Mặc định: $shownName',
                                        border: const OutlineInputBorder(),
                                        isDense: true,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    const Text(
                                      'Chức vụ (Điều 8 & 9 TT 99/2026):',
                                      style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700),
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 5,
                                      runSpacing: 4,
                                      children: [
                                        for (final opt in const [
                                          ('', 'GV'),
                                          ('principal', 'Hiệu trưởng (2t)'),
                                          ('vice_principal', 'Phó HT (4t)'),
                                          ('vice_principal_branch', 'PHT phân hiệu (3t)'),
                                          ('tpt', 'TPT Đội (6-8t)'),
                                          ('dept_head', 'Tổ trưởng (-3t)'),
                                          ('dept_deputy', 'Tổ phó (-1t)'),
                                        ])
                                          ChoiceChip(
                                            label: Text(opt.$2,
                                                style: const TextStyle(
                                                    fontSize: 11)),
                                            visualDensity:
                                                VisualDensity.compact,
                                            selected: roleVal == opt.$1,
                                            onSelected: (_) =>
                                                setD(() => roleVal = opt.$1),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    const Text(
                                      'Cấp chức danh (TT 99/2026/TT-BGDĐT):',
                                      style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700),
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        for (final opt in const [
                                          ('', 'Tự động'),
                                          ('th', 'Tiểu học 23t'),
                                          ('thcs', 'THCS 19t'),
                                          ('thpt', 'THPT 17t'),
                                        ])
                                          ChoiceChip(
                                            label: Text(opt.$2,
                                                style: const TextStyle(fontSize: 11.5)),
                                            visualDensity: VisualDensity.compact,
                                            selected: appointedLv == opt.$1,
                                            onSelected: (_) =>
                                                setD(() => appointedLv = opt.$1),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'GV dạy nhiều cấp tính theo cấp chức danh, mỗi tiết cấp khác = 1 tiết định mức (vượt tối đa +50%).',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Theme.of(dCtx)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    TextField(
                                      controller: extraRedCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'Tiết kiêm nhiệm khác (CĐ/Đoàn/TB...)',
                                        hintText: '0 (GVCN -4t & chức vụ đã tự trừ)',
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: TextField(
                                            controller: stdCtrl,
                                            keyboardType: TextInputType.number,
                                            decoration: InputDecoration(
                                              labelText: 'Định mức riêng (trống=tự)',
                                              hintText:
                                                  'Tự (${appointedLv.isNotEmpty ? tkbStandardPeriodsForLevel(appointedLv) : normInfo.standardPeriods}t)',
                                              border: const OutlineInputBorder(),
                                              isDense: true,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: TextField(
                                            controller: maxCtrl,
                                            keyboardType: TextInputType.number,
                                            decoration: InputDecoration(
                                              labelText: 'Trần tăng giờ',
                                              hintText:
                                                  'Tự (${normInfo.softOvertimeCap}t • Luật ≤${normInfo.legalMaxPeriods}t)',
                                              border: const OutlineInputBorder(),
                                              isDense: true,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (!t.isPlaceholder) ...[
                                      const SizedBox(height: 10),
                                      const Text(
                                        'Môn có thể dạy kiêm nhiệm (Tầng 2):',
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700),
                                      ),
                                      const SizedBox(height: 6),
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(maxHeight: 150),
                                        child: SingleChildScrollView(
                                          child: Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            children: [
                                              for (final sub in <String>{
                                                ...kCommonCrossSubjects,
                                                ..._allSelectableSubjects,
                                              })
                                                FilterChip(
                                                  label: Text(
                                                    tkbGridSubjectLabel(sub),
                                                    style: const TextStyle(fontSize: 11.5),
                                                  ),
                                                  visualDensity: VisualDensity.compact,
                                                  selected: selectedCross.contains(sub),
                                                  onSelected: (v) {
                                                    setD(() {
                                                      if (v) {
                                                        selectedCross.add(sub);
                                                      } else {
                                                        selectedCross.remove(sub);
                                                      }
                                                    });
                                                  },
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ] else ...[
                                      const SizedBox(height: 10),
                                      SizedBox(
                                        width: double.infinity,
                                        child: FilledButton.tonalIcon(
                                          icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                                          label: const Text('Thay bằng GV thật (1 chạm)'),
                                          onPressed: () async {
                                            Navigator.pop(dCtx, false);
                                            await _replacePlaceholderTeacher(t);
                                            setS(() {});
                                          },
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(dCtx, false),
                                    child: const Text('Hủy')),
                                FilledButton(
                                    onPressed: () => Navigator.pop(dCtx, true),
                                    child: const Text('Lưu')),
                              ],
                            ),
                          ),
                        );
                        if (ok == true) {
                          final stdVal = (int.tryParse(stdCtrl.text.trim()) ?? 0)
                              .clamp(0, 35)
                              .toInt();
                          final maxVal = (int.tryParse(maxCtrl.text.trim()) ?? 0)
                              .clamp(0, 40)
                              .toInt();
                          final extraRedVal =
                              (int.tryParse(extraRedCtrl.text.trim()) ?? 0)
                                  .clamp(0, 20)
                                  .toInt();
                          setState(() {
                            _teachers[i] = t.copyWith(
                              displayName: dispCtrl.text.trim(),
                              appointedLevel: appointedLv,
                              schoolRole: roleVal,
                              extraReductionPeriods: extraRedVal,
                              standardPeriodsPerWeek: stdVal,
                              maxPeriodsPerWeek: maxVal,
                              crossSubjects: selectedCross.toList(),
                            );
                          });
                          setS(() {});
                          await _persistDraft();
                        }
                      },
                      title: Text(tkbCleanTeacherName(t.name),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: t.isPlaceholder ? const Color(0xFFD97706) : null,
                          )),
                      subtitle: Text(
                        '${t.schoolRole.isNotEmpty ? "[${tkbSchoolRoleLabel(t.schoolRole)}] " : ""}TKB: $shownName • ${normInfo.shortTag} / Trần ${normInfo.softOvertimeCap}t${t.crossSubjects.isNotEmpty ? " • KN: ${t.crossSubjects.map((s) => tkbGridSubjectLabel(s)).join(", ")}" : ""}',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      trailing: _miniStepper(
                        value: t.maxPeriodsPerWeek,
                        minVal: 0,
                        maxVal: 35,
                        onChanged: (v) async {
                          setState(() {
                            _teachers[i] = t.copyWith(maxPeriodsPerWeek: v);
                          });
                          setS(() {});
                          await _persistDraft();
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _replacePlaceholderTeacher(TkbTeacherItem placeholder) async {
    final realTeachers = _teachers.where((t) => !t.isPlaceholder).toList();
    if (realTeachers.isEmpty) {
      _toast('Chưa có giáo viên thật nào trong danh sách.', isError: true);
      return;
    }
    String pickedId = realTeachers.first.id;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setD) => AlertDialog(
          title: const Text('Thay GV giữ chỗ bằng GV thật'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Toàn bộ PCCM, ràng buộc và tiết TKB đang gắn "${placeholder.name}" sẽ được chuyển sang giáo viên mới:',
                style: const TextStyle(fontSize: 12.5),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: pickedId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Chọn giáo viên nhận lớp',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: realTeachers
                    .map((rt) => DropdownMenuItem(
                          value: rt.id,
                          child: Text(tkbCleanTeacherName(rt.name),
                              overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setD(() => pickedId = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dCtx, false),
                child: const Text('Hủy')),
            FilledButton(
                onPressed: () => Navigator.pop(dCtx, true),
                child: const Text('Chuyển ngay')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final target = realTeachers.firstWhere((t) => t.id == pickedId);
    final cleanTargetName = tkbCleanTeacherName(target.name);
    setState(() {
      _assignments = _assignments
          .map((a) => a.teacherId == placeholder.id
              ? a.copyWith(teacherId: target.id, teacherName: cleanTargetName)
              : a)
          .toList();
      _entries = _entries
          .map((e) => e.teacherId == placeholder.id
              ? e.copyWith(teacherId: target.id, teacherName: cleanTargetName)
              : e)
          .toList();
      _teacherRules = _teacherRules
          .map((r) => r.teacherId == placeholder.id
              ? r.copyWith(teacherId: target.id, teacherName: cleanTargetName)
              : r)
          .toList();
      _teachers.removeWhere((t) => t.id == placeholder.id);
    });
    await _persistDraft();
    _toast('Đã chuyển toàn bộ lịch từ ${placeholder.name} sang $cleanTargetName.');
  }

  Future<void> _showAutoOptimizePccmSheet() async {
    if (_classes.isEmpty || _teachers.isEmpty) {
      _toast('Cần có danh sách Lớp và Giáo viên trước khi tối ưu PCCM.',
          isError: true);
      return;
    }
    bool keepGvcn = true;
    bool allowCross = true;
    bool balanceOt = true;
    bool allowExtraPrincipal = false;
    bool allowExtraVicePrincipal = false;
    bool allowExtraDeptHead = true;
    bool allowExtraDeptDeputy = true;
    bool ensureFullCoverage = true;

    TkbPccmOptimizeResult runPreview() => TimetableSolverService.optimizePccmAuto(
          classes: _classes,
          teachers: _teachers,
          existingAssignments: _assignments,
          gradeCurricula: _gradeCurricula,
          slotConfig: _slotConfig,
          activeTerm: _activeTerm,
          keepGvcnOnHomeroom: keepGvcn,
          allowCrossSubjectAutoFill: allowCross,
          balanceOvertimeEvenly: balanceOt,
          allowExtraForPrincipal: allowExtraPrincipal,
          allowExtraForVicePrincipal: allowExtraVicePrincipal,
          allowExtraForDeptHead: allowExtraDeptHead,
          allowExtraForDeptDeputy: allowExtraDeptDeputy,
          ensureFullCoverage: ensureFullCoverage,
        );

    var preview = runPreview();

    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final cs = Theme.of(ctx).colorScheme;
          final realSummaries =
              preview.teacherSummaries.where((s) => !s.isPlaceholder).toList();
          final avgGrades = realSummaries.isEmpty
              ? 0.0
              : realSummaries.fold<int>(0, (s, x) => s + x.distinctGrades) /
                  realSummaries.length;
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.84,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.auto_awesome_motion_rounded,
                          color: Color(0xFF059669)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tối ưu PCCM tự động (${tkbTermShortLabel(_activeTerm)})',
                              style: const TextStyle(
                                  fontSize: 15.5, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              'Tự chia đủ 100% môn & tiết cho ${_classes.length} lớp, cân bằng tải GV & gom khối',
                              style: TextStyle(
                                  fontSize: 11.5, color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx, false),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: [
                      FilterChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('Đủ 100% tiết cho lớp',
                            style: TextStyle(fontSize: 11)),
                        selected: ensureFullCoverage,
                        onSelected: (v) => setSheet(() {
                          ensureFullCoverage = v;
                          preview = runPreview();
                        }),
                      ),
                      FilterChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('Ưu tiên GVCN dạy lớp CN',
                            style: TextStyle(fontSize: 11)),
                        selected: keepGvcn,
                        onSelected: (v) => setSheet(() {
                          keepGvcn = v;
                          preview = runPreview();
                        }),
                      ),
                      FilterChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('Ghép môn phụ / cùng tổ',
                            style: TextStyle(fontSize: 11)),
                        selected: allowCross,
                        onSelected: (v) => setSheet(() {
                          allowCross = v;
                          preview = runPreview();
                        }),
                      ),
                      FilterChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('Cân bằng tổng tải',
                            style: TextStyle(fontSize: 11)),
                        selected: balanceOt,
                        onSelected: (v) => setSheet(() {
                          balanceOt = v;
                          preview = runPreview();
                        }),
                      ),
                      FilterChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('HT gánh thêm',
                            style: TextStyle(fontSize: 11)),
                        selected: allowExtraPrincipal,
                        onSelected: (v) => setSheet(() {
                          allowExtraPrincipal = v;
                          preview = runPreview();
                        }),
                      ),
                      FilterChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('Phó HT gánh thêm',
                            style: TextStyle(fontSize: 11)),
                        selected: allowExtraVicePrincipal,
                        onSelected: (v) => setSheet(() {
                          allowExtraVicePrincipal = v;
                          preview = runPreview();
                        }),
                      ),
                      FilterChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('Tổ trưởng gánh thêm',
                            style: TextStyle(fontSize: 11)),
                        selected: allowExtraDeptHead,
                        onSelected: (v) => setSheet(() {
                          allowExtraDeptHead = v;
                          preview = runPreview();
                        }),
                      ),
                      FilterChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('Tổ phó gánh thêm',
                            style: TextStyle(fontSize: 11)),
                        selected: allowExtraDeptDeputy,
                        onSelected: (v) => setSheet(() {
                          allowExtraDeptDeputy = v;
                          preview = runPreview();
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF059669).withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color:
                              const Color(0xFF059669).withValues(alpha: 0.35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tổng nhu cầu: ${preview.totalRequiredPeriods} tiết • Gọn còn ${preview.assignments.length} dòng PCCM (trước: ${preview.beforeRowCount})',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '• Môn chính: ${preview.mainSubjectPeriods}t  • Kiêm nhiệm/Phụ: ${preview.crossSubjectPeriods}t  • Chờ GV: ${preview.placeholderPeriods}t',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        Text(
                          '• Trung bình mỗi GV soạn ${avgGrades.toStringAsFixed(1)} khối (gom theo khối & điểm trường)',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Bảng tải dự kiến theo từng GV (${preview.teacherSummaries.length}):',
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: ListView.separated(
                      itemCount: preview.teacherSummaries.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final s = preview.teacherSummaries[i];
                        final badgeColor = s.isPlaceholder
                            ? const Color(0xFFDC2626)
                            : (s.periods > s.standardPeriods
                                ? const Color(0xFFD97706)
                                : const Color(0xFF059669));
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            s.teacherName,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: s.isPlaceholder
                                  ? const Color(0xFFDC2626)
                                  : null,
                            ),
                          ),
                          subtitle: Text(
                            s.periods == 0
                                ? 'Chưa được phân tiết${s.reductionPeriods > 0 ? " • Kiêm nhiệm ${s.reductionPeriods}t" : ""}'
                                : '${s.subjectsSummary} • ${s.classCount} lớp (${s.distinctGrades} khối)${s.reductionPeriods > 0 ? " • KN ${s.reductionPeriods}t" : ""}',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: badgeColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${s.periods}/${s.standardPeriods}t',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: badgeColor,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Đóng'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF059669)),
                          onPressed: () => Navigator.pop(ctx, true),
                          icon: const Icon(Icons.check_circle_rounded, size: 17),
                          label: const Text(
                            'Áp dụng PCCM tối ưu',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (applied != true) return;
    setState(() {
      _teachers = preview.updatedTeachers;
      _gradeCurricula = preview.updatedGradeCurricula;
      _assignments = preview.assignments;
      _entries = [];
      _swapFirst = null;
    });
    await _persistDraft();
    _toast(
        'Đã tối ưu PCCM: ${preview.assignments.length} dòng gọn (${preview.totalRequiredPeriods} tiết cho ${_classes.length} lớp).');
  }

  Future<void> _showCurriculumGapFillerSheet() async {
    if (_classes.isEmpty) {
      _toast('Chưa có danh sách lớp học. Hãy lấy từ vnEdu trước.',
          isError: true);
      return;
    }

    bool allowOvertime = true;
    bool allowCrossSubject = true;
    bool allowPlaceholder = true;
    final excludedIndices = <int>{};

    TkbGapPlanResult computePlan() {
      return TimetableSolverService.analyzeAndProposeCurriculumGaps(
        classes: _classes,
        teachers: _teachers,
        assignments: _assignments,
        gradeCurricula: _gradeCurricula,
        activeTerm: _activeTerm,
        allowOvertime: allowOvertime,
        allowCrossSubject: allowCrossSubject,
        allowPlaceholder: allowPlaceholder,
      );
    }

    var plan = computePlan();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final cs = Theme.of(ctx).colorScheme;
          void refreshPlan() {
            excludedIndices.clear();
            plan = computePlan();
            setS(() {});
          }

          final selectedCount = plan.proposals.length - excludedIndices.length;
          final t1Count = plan.proposals.where((p) => p.tier == 1).length;
          final t2Count = plan.proposals.where((p) => p.tier == 2).length;
          final t3Count = plan.proposals.where((p) => p.tier == 3).length;

          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.85,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 10, 6),
                  child: Row(
                    children: [
                      const Icon(Icons.playlist_add_check_rounded,
                          color: Color(0xFF0284C7)),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Đối soát & Lấp chỗ thiếu (3 tầng)',
                          style: TextStyle(
                              fontSize: 15.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        plan.gaps.isEmpty
                            ? 'Tuyệt vời! Tất cả ${_classes.length} lớp đã được phân công đủ môn theo khung định mức khối.'
                            : 'Phát hiện ${plan.gaps.length} mục môn/lớp còn thiếu GV (${plan.gaps.fold<int>(0, (s, g) => s + g.missingPeriods)} tiết) • Đề xuất: Tầng 1 ($t1Count), Tầng 2 ($t2Count), Tầng 3 ($t3Count).',
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          FilterChip(
                            label: const Text('T1: Tăng giờ cùng môn',
                                style: TextStyle(fontSize: 11.5)),
                            visualDensity: VisualDensity.compact,
                            selected: allowOvertime,
                            onSelected: (v) {
                              allowOvertime = v;
                              refreshPlan();
                            },
                          ),
                          FilterChip(
                            label: const Text('T2: Kiêm nhiệm',
                                style: TextStyle(fontSize: 11.5)),
                            visualDensity: VisualDensity.compact,
                            selected: allowCrossSubject,
                            onSelected: (v) {
                              allowCrossSubject = v;
                              refreshPlan();
                            },
                          ),
                          FilterChip(
                            label: const Text('T3: Giữ chỗ [Chờ GV]',
                                style: TextStyle(fontSize: 11.5)),
                            visualDensity: VisualDensity.compact,
                            selected: allowPlaceholder,
                            onSelected: (v) {
                              allowPlaceholder = v;
                              refreshPlan();
                            },
                          ),
                        ],
                      ),
                      if (plan.duplicateOverages.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color: Colors.amber.withValues(alpha: 0.45)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Các lớp đang bị gán dư/trùng môn:',
                                style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800),
                              ),
                              for (final d in plan.duplicateOverages.take(3))
                                Text('• $d',
                                    style: const TextStyle(fontSize: 11)),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Divider(height: 14),
                Expanded(
                  child: plan.proposals.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              plan.gaps.isEmpty
                                  ? 'Không còn lớp/môn nào bị bỏ trống!'
                                  : 'Chưa tìm được GV phù hợp với các tầng đang bật. Hãy bật thêm Tầng 1/2/3 hoặc gắn thêm môn kiêm nhiệm trong mục GV.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 12.5, color: cs.onSurfaceVariant),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          itemCount: plan.proposals.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1),
                          itemBuilder: (_, idx) {
                            final p = plan.proposals[idx];
                            final checked = !excludedIndices.contains(idx);
                            final tierColor = p.tier == 1
                                ? const Color(0xFF059669)
                                : p.tier == 2
                                    ? const Color(0xFF0284C7)
                                    : const Color(0xFFD97706);
                            return CheckboxListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 2),
                              value: checked,
                              onChanged: (v) {
                                setS(() {
                                  if (v == true) {
                                    excludedIndices.remove(idx);
                                  } else {
                                    excludedIndices.add(idx);
                                  }
                                });
                              },
                              title: Row(
                                children: [
                                  _tinyTag('T${p.tier}', tierColor),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '${p.cls.name} • ${p.subject} (${p.periods}t) → ${p.teacherName}',
                                      style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              subtitle: Text(
                                p.reason,
                                style: const TextStyle(fontSize: 11),
                              ),
                            );
                          },
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                  child: Row(
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Đóng'),
                      ),
                      const Spacer(),
                      FilledButton.icon(
                        onPressed: selectedCount <= 0
                            ? null
                            : () async {
                                final chosen = <TkbGapProposal>[];
                                for (int i = 0; i < plan.proposals.length; i++) {
                                  if (!excludedIndices.contains(i)) {
                                    chosen.add(plan.proposals[i]);
                                  }
                                }
                                // Gom nhóm gọn theo (teacherId, subject, grade, periods)
                                final grouped = <String, List<TkbGapProposal>>{};
                                for (final p in chosen) {
                                  final k =
                                      '${p.teacherId}|${p.subject}|${p.cls.grade}|${p.periods}';
                                  grouped.putIfAbsent(k, () => []).add(p);
                                }
                                final usedPlaceholderIds = chosen
                                    .where((p) => p.isPlaceholder)
                                    .map((p) => p.teacherId)
                                    .toSet();
                                setState(() {
                                  // Đảm bảo có định mức khối nếu trước đó rỗng
                                  if (_gradeCurricula.isEmpty) {
                                    for (final g in _allGrades) {
                                      _gradeCurricula.add(
                                          TkbGradeCurriculumRule.presetGdpt2018(
                                              g));
                                    }
                                    _gradeCurricula.sort(
                                        (a, b) => a.grade.compareTo(b.grade));
                                  }
                                  for (final ph in plan.createdPlaceholders) {
                                    if (usedPlaceholderIds.contains(ph.id) &&
                                        !_teachers.any((t) => t.id == ph.id)) {
                                      _teachers.add(ph);
                                    }
                                  }
                                  int seq = 0;
                                  for (final list in grouped.values) {
                                    final first = list.first;
                                    final cIds =
                                        list.map((e) => e.cls.id).toSet().toList();
                                    final gradeClasses = _classes
                                        .where((c) => c.grade == first.cls.grade)
                                        .map((c) => c.id)
                                        .toSet();
                                    final isFullGrade = gradeClasses.isNotEmpty &&
                                        cIds.length == gradeClasses.length &&
                                        cIds.every(gradeClasses.contains);
                                    final spLbl = tkbSplitCurriculumLabel(first.subject);
                                    _assignments.add(TkbAssignment(
                                      id: 'gap_${DateTime.now().millisecondsSinceEpoch}_${seq++}',
                                      teacherId: first.teacherId,
                                      teacherName: first.teacherName,
                                      subject: spLbl.subject,
                                      subSubject: spLbl.subSubject,
                                      grade: first.cls.grade,
                                      classIds: isFullGrade ? const [] : cIds,
                                      periodsPerWeek: first.periods,
                                    ));
                                  }
                                });
                                await _persistDraft();
                                if (ctx.mounted) Navigator.pop(ctx);
                                _toast(
                                    'Đã áp dụng ${chosen.length} mục lấp trống vào PCCM (gom thành ${grouped.length} dòng).');
                              },
                        icon: const Icon(Icons.check_rounded, size: 17),
                        label: Text('Áp dụng $selectedCount đề xuất'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _showAddTeacherRuleSheet() async {
    if (_teachers.isEmpty) {
      _toast('Chưa có danh sách giáo viên. Hãy lấy từ vnEdu trước.',
          isError: true);
      return;
    }
    String teacherId = _teachers.first.id;
    String mode = 'avoid';
    int day = 2;
    String session = 'morning';
    final periods = <int>{};
    final reasonCtrl = TextEditingController();

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            14,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Thêm ràng buộc thời gian cho Giáo viên',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: teacherId,
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: 'Chọn giáo viên',
                    border: OutlineInputBorder(),
                    isDense: true),
                items: [
                  for (final t in _teachers)
                    DropdownMenuItem(value: t.id, child: Text(tkbCleanTeacherName(t.name))),
                ],
                onChanged: (v) {
                  if (v != null) setS(() => teacherId = v);
                },
              ),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'avoid', label: Text('Không dạy vào')),
                  ButtonSegment(value: 'only', label: Text('Chỉ dạy vào')),
                ],
                selected: {mode},
                onSelectionChanged: (s) => setS(() => mode = s.first),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: day,
                      decoration: const InputDecoration(
                          labelText: 'Thứ',
                          border: OutlineInputBorder(),
                          isDense: true),
                      items: [
                        const DropdownMenuItem(value: 0, child: Text('Mọi ngày')),
                        for (int d = 2; d <= 7; d++)
                          DropdownMenuItem(
                              value: d, child: Text(tkbDayLabel(d))),
                      ],
                      onChanged: (v) {
                        if (v != null) setS(() => day = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: session,
                      decoration: const InputDecoration(
                          labelText: 'Buổi',
                          border: OutlineInputBorder(),
                          isDense: true),
                      items: const [
                        DropdownMenuItem(value: 'both', child: Text('Cả 2 buổi')),
                        DropdownMenuItem(value: 'morning', child: Text('Sáng')),
                        DropdownMenuItem(value: 'afternoon', child: Text('Chiều')),
                      ],
                      onChanged: (v) {
                        if (v != null) setS(() => session = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text('Tiết cụ thể (để trống = cả buổi):',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              Wrap(
                spacing: 6,
                children: [
                  for (int p = 1; p <= 5; p++)
                    FilterChip(
                      label: Text('T$p'),
                      selected: periods.contains(p),
                      onSelected: (sel) => setS(() {
                        if (sel) {
                          periods.add(p);
                        } else {
                          periods.remove(p);
                        }
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Lý do (VD: Con nhỏ, Họp tổ, Trực BGH)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Lưu ràng buộc'),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (ok != true) return;
    final t = _teachers.firstWhere((x) => x.id == teacherId);
    setState(() {
      _teacherRules.add(TkbTeacherRule(
        id: 'tr_${DateTime.now().millisecondsSinceEpoch}',
        teacherId: t.id,
        teacherName: t.name,
        mode: mode,
        day: day,
        session: session,
        periods: periods.toList()..sort(),
        reason: reasonCtrl.text.trim(),
      ));
    });
    await _persistDraft();
  }

  Future<void> _showGradeCurriculumEditorSheet(
      {TkbGradeCurriculumRule? editing}) async {
    final gradesList = _allGrades.isNotEmpty
        ? _allGrades
        : ['6', '7', '8', '9'];
    String grade = editing?.grade ??
        gradesList.firstWhere(
          (g) => !_gradeCurricula.any((r) => r.grade == g),
          orElse: () => gradesList.first,
        );
    int maxTotal = editing?.maxTotalPeriodsPerWeek ?? 29;
    final subjectMap = Map<String, int>.from(
      editing?.subjectPeriods ??
          TkbGradeCurriculumRule.presetGdpt2018(grade).subjectPeriods,
    );
    final termOverrides = <String, Map<String, int>>{};
    if (editing != null) {
      editing.subjectPeriodsByTerm.forEach((k, v) {
        termOverrides[k] = Map<String, int>.from(v);
      });
    }
    String editTerm = 'default'; // 'default' | 'hk1' | 'hk2'

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final activeMap = editTerm == 'default'
              ? subjectMap
              : termOverrides.putIfAbsent(
                  editTerm, () => Map<String, int>.from(subjectMap));
          final entries = activeMap.entries.toList();
          final totalSubPeriods =
              entries.fold<int>(0, (s, e) => s + e.value);

          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.82,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          editing == null
                              ? 'Thêm định mức số tiết theo Khối'
                              : 'Sửa định mức Khối ${editing.grade}',
                          style: const TextStyle(
                              fontSize: 15.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Lưu'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: gradesList.contains(grade)
                              ? grade
                              : gradesList.first,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Khối học',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            for (final g in gradesList)
                              DropdownMenuItem(
                                  value: g, child: Text('Khối $g')),
                          ],
                          onChanged: editing != null
                              ? null
                              : (v) {
                                  if (v != null) setS(() => grade = v);
                                },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Tổng tiết tối đa/tuần',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700)),
                          _miniStepper(
                            value: maxTotal,
                            minVal: 0,
                            maxVal: 45,
                            onChanged: (v) => setS(() => maxTotal = v),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      ChoiceChip(
                        label: const Text('Mặc định',
                            style: TextStyle(fontSize: 12)),
                        visualDensity: VisualDensity.compact,
                        selected: editTerm == 'default',
                        onSelected: (_) => setS(() => editTerm = 'default'),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('Riêng HK1',
                            style: TextStyle(fontSize: 12)),
                        visualDensity: VisualDensity.compact,
                        selected: editTerm == 'hk1',
                        onSelected: (_) => setS(() => editTerm = 'hk1'),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('Riêng HK2',
                            style: TextStyle(fontSize: 12)),
                        visualDensity: VisualDensity.compact,
                        selected: editTerm == 'hk2',
                        onSelected: (_) => setS(() => editTerm = 'hk2'),
                      ),
                      const Spacer(),
                      Text('Tổng: ${totalSubPeriods}t',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w800)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: ListView.separated(
                      itemCount: entries.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final e = entries[i];
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(e.key,
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w700)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _miniStepper(
                                value: e.value,
                                minVal: 0,
                                maxVal: 10,
                                onChanged: (v) =>
                                    setS(() => activeMap[e.key] = v),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline_rounded,
                                    size: 18, color: Colors.redAccent),
                                onPressed: () =>
                                    setS(() => activeMap.remove(e.key)),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          final allChoices = <String>[
                            ...kGradeCurriculumSubSubjects,
                            ..._subjects,
                          ].toSet().toList();
                          final available = allChoices
                              .where((s) => !activeMap.containsKey(s))
                              .toList();
                          if (available.isEmpty) return;
                          String picked = available.first;
                          final ok = await showDialog<bool>(
                            context: ctx,
                            builder: (dCtx) => StatefulBuilder(
                              builder: (dCtx, setD) => AlertDialog(
                                title:
                                    const Text('Thêm môn / phân môn vào khối'),
                                content: DropdownButtonFormField<String>(
                                  value: picked,
                                  isExpanded: true,
                                  items: [
                                    for (final s in available)
                                      DropdownMenuItem(
                                          value: s,
                                          child: Text(s,
                                              overflow: TextOverflow.ellipsis)),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) setD(() => picked = v);
                                  },
                                ),
                                actions: [
                                  TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dCtx, false),
                                      child: const Text('Hủy')),
                                  FilledButton(
                                      onPressed: () =>
                                          Navigator.pop(dCtx, true),
                                      child: const Text('Thêm')),
                                ],
                              ),
                            ),
                          );
                          if (ok == true) {
                            setS(() => activeMap[picked] = 1);
                          }
                        },
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: const Text('Thêm môn / phân môn',
                            style: TextStyle(fontSize: 12)),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () {
                          setS(() {
                            final keys = activeMap.keys.toList();
                            for (final k in keys) {
                              final c = tkbCanonicalSubjectKey(k);
                              final isSub =
                                  tkbCanonicalSubSubjectKey(k).isNotEmpty;
                              if (isSub) continue;
                              if (c == 'khtn') {
                                final total = activeMap.remove(k) ?? 4;
                                activeMap['KHTN - Vật lí'] =
                                    total >= 4 ? (editTerm == 'hk2' ? 1 : 2) : 1;
                                activeMap['KHTN - Hóa học'] = 1;
                                activeMap['KHTN - Sinh học'] =
                                    total >= 4 ? (editTerm == 'hk2' ? 2 : 1) : 1;
                              } else if (c == 'lsdl') {
                                final total = activeMap.remove(k) ?? 3;
                                activeMap['LS&ĐL - Lịch sử'] =
                                    total >= 3 ? (editTerm == 'hk2' ? 1 : 2) : 1;
                                activeMap['LS&ĐL - Địa lí'] =
                                    total >= 3 ? (editTerm == 'hk2' ? 2 : 1) : 1;
                              } else if (c == 'nghethuat') {
                                activeMap.remove(k);
                                activeMap['Nghệ thuật - Âm nhạc'] = 1;
                                activeMap['Nghệ thuật - Mĩ thuật'] = 1;
                              } else if (c == 'hdtn') {
                                final total = activeMap.remove(k) ?? 1;
                                activeMap['HĐTN, HN'] = total;
                              }
                            }
                          });
                        },
                        icon: const Icon(Icons.call_split_rounded, size: 16),
                        label: const Text('Tách phân môn',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (saved != true) return;
    final newRule = TkbGradeCurriculumRule(
      grade: grade,
      maxTotalPeriodsPerWeek: maxTotal,
      subjectPeriods: subjectMap,
      subjectPeriodsByTerm: termOverrides,
    );
    setState(() {
      _gradeCurricula.removeWhere((x) => x.grade == grade);
      _gradeCurricula.add(newRule);
      _gradeCurricula.sort((a, b) => a.grade.compareTo(b.grade));
    });
    await _persistDraft();
  }

  Future<void> _showAddResourceRuleSheet() async {
    final nameCtrl = TextEditingController(text: 'Phòng Tin học');
    String type = 'subject';
    final pickedSubjects = <String>{'Tin học'};
    final pickedTeachers = <String>{};
    int maxConcurrent = 1;

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            14,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.80,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Hạn chế trùng tiết (Phòng / Sân tập / Nhóm GV)',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(ctx, false),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên nhóm / Phòng (VD: Sân Thể dục, Phòng Tin)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                          value: 'subject', label: Text('Theo Môn học')),
                      ButtonSegment(
                          value: 'teacher_group', label: Text('Theo Nhóm GV')),
                    ],
                    selected: {type},
                    onSelectionChanged: (s) => setS(() => type = s.first),
                  ),
                ),
                const SizedBox(height: 6),
                _intSettingRow(
                  label: 'Tối đa số lớp / GV dạy cùng 1 tiết',
                  value: maxConcurrent,
                  minVal: 1,
                  maxVal: 6,
                  onChanged: (v) => setS(() => maxConcurrent = v),
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: SingleChildScrollView(
                    child: type == 'subject'
                        ? Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final s in _allSelectableSubjects)
                                FilterChip(
                                  label: Text(s,
                                      style: const TextStyle(fontSize: 11.5)),
                                  visualDensity: VisualDensity.compact,
                                  selected: pickedSubjects.contains(s),
                                  onSelected: (sel) => setS(() {
                                    if (sel) {
                                      pickedSubjects.add(s);
                                    } else {
                                      pickedSubjects.remove(s);
                                    }
                                  }),
                                ),
                            ],
                          )
                        : Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final t
                                  in _teachers.where((x) => !x.isPlaceholder))
                                FilterChip(
                                  label: Text(tkbCleanTeacherName(t.name),
                                      style: const TextStyle(fontSize: 11.5)),
                                  visualDensity: VisualDensity.compact,
                                  selected: pickedTeachers.contains(t.id),
                                  onSelected: (sel) => setS(() {
                                    if (sel) {
                                      pickedTeachers.add(t.id);
                                    } else {
                                      pickedTeachers.remove(t.id);
                                    }
                                  }),
                                ),
                            ],
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Lưu giới hạn'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (ok != true) return;
    setState(() {
      _resourceRules.add(TkbSharedResourceRule(
        id: 'rr_${DateTime.now().millisecondsSinceEpoch}',
        name: nameCtrl.text.trim().isEmpty
            ? 'Nhóm hạn chế trùng'
            : nameCtrl.text.trim(),
        type: type,
        subjects: pickedSubjects.toList(),
        teacherIds: pickedTeachers.toList(),
        maxConcurrent: maxConcurrent,
      ));
    });
    await _persistDraft();
  }
}
