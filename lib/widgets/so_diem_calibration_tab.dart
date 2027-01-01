import 'package:flutter/material.dart';
import '../services/app_shared_data_store.dart';
import '../services/grade_calibration_service.dart';
import '../services/teacher_gradebook_service.dart';

/// Tab 2 trong Sổ điểm giáo viên:
/// Cân đối & Đối chiếu điểm (HK trước, Năm trước, Môn liên quan, Sổ tay GV, Chỉ tiêu TT 22/2021)
class SoDiemCalibrationTab extends StatefulWidget {
  final GradebookSheet? sheet;
  final GradebookSheet? hk1Sheet;
  final String selectedClass;
  final String selectedSubject;
  final String selectedSemester;
  final int sheetVersion;
  final bool isActive;
  final List<String> availableSubjects;
  final Future<Map<String, dynamic>> Function(
    String action,
    Map<String, dynamic> payload,
  ) onBridgeCall;
  final Future<void> Function(
    List<GradeStudentRow> updatedRows, {
    required String summaryMessage,
  }) onApplyCalibratedRows;
  final Future<void> Function(GradebookSheet restoredSheet) onRestoreUndoSheet;

  const SoDiemCalibrationTab({
    super.key,
    required this.sheet,
    required this.hk1Sheet,
    required this.selectedClass,
    required this.selectedSubject,
    required this.selectedSemester,
    this.sheetVersion = 0,
    this.isActive = true,
    required this.availableSubjects,
    required this.onBridgeCall,
    required this.onApplyCalibratedRows,
    required this.onRestoreUndoSheet,
  });

  @override
  State<SoDiemCalibrationTab> createState() => _SoDiemCalibrationTabState();
}

class _SoDiemCalibrationTabState extends State<SoDiemCalibrationTab> {
  final _calibSvc = GradeCalibrationService.instance;
  final _gradeSvc = TeacherGradebookService.instance;

  CalibrationConfig _config = const CalibrationConfig();
  Map<String, StudentNotebookEntry> _notebook =
      <String, StudentNotebookEntry>{};
  LocalReferenceDiscovery _discovery = const LocalReferenceDiscovery();
  CalibrationRunResult? _result;
  bool _loading = true;
  bool _fetchingSubject = false;
  bool _hasUndo = false;
  bool _showAdvancedWeights = false;
  String _rowFilter = 'all'; // 'all' | 'deviated' | 'changed' | 'notebook'
  String _lastScopeKey = '';

  String get _namHoc => AppSharedDataStore.instance.effectiveSchoolYear;

  @override
  void initState() {
    super.initState();
    _reloadAll();
  }

  @override
  void didUpdateWidget(covariant SoDiemCalibrationTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newScope =
        '${widget.selectedClass}_${widget.selectedSubject}_${widget.selectedSemester}_${widget.sheet?.rows.length ?? 0}_${widget.sheet?.revision ?? 0}_${widget.sheetVersion}_${widget.sheet?.updatedAt ?? ''}';
    final justActivated = widget.isActive && !oldWidget.isActive;
    final classOrSubjectChanged =
        widget.selectedClass != oldWidget.selectedClass ||
        widget.selectedSubject != oldWidget.selectedSubject ||
        widget.selectedSemester != oldWidget.selectedSemester;
    if (justActivated || newScope != _lastScopeKey) {
      _reloadAll(preserveUiState: !classOrSubjectChanged && _result != null);
    }
  }

  Future<void> _reloadAll({bool preserveUiState = false}) async {
    final sheet = widget.sheet;
    _lastScopeKey =
        '${widget.selectedClass}_${widget.selectedSubject}_${widget.selectedSemester}_${sheet?.rows.length ?? 0}_${sheet?.revision ?? 0}_${widget.sheetVersion}_${sheet?.updatedAt ?? ''}';

    if (sheet == null || widget.selectedSemester == 'CN') {
      if (mounted) {
        setState(() {
          _loading = false;
          _result = null;
          _hasUndo = false;
        });
      }
      return;
    }

    if (!preserveUiState && mounted) {
      setState(() => _loading = true);
    }

    final cfg = await _calibSvc.loadConfig(
      namHoc: _namHoc,
      className: sheet.className,
      subjectName: sheet.subjectName,
    );
    final nb = await _calibSvc.loadNotebook(
      namHoc: _namHoc,
      className: sheet.className,
      subjectName: sheet.subjectName,
    );
    final disc = await _calibSvc.discoverLocalReferences(
      currentSheet: sheet,
      knownHk1Sheet: widget.hk1Sheet,
    );
    final hasUndo = await _calibSvc.hasUndoSnapshot(sheet);

    // Nếu chưa chọn môn liên quan nào nhưng máy đã có sẵn bảng điểm môn khác cùng lớp -> tự chọn sẵn tối đa 3 môn
    CalibrationConfig effectiveCfg = cfg;
    if (cfg.selectedRelatedSubjects.isEmpty &&
        disc.relatedSubjectSheets.isNotEmpty) {
      final autoPick = disc.relatedSubjectSheets
          .take(3)
          .map((e) => e.subjectName)
          .toList();
      effectiveCfg = cfg.copyWith(selectedRelatedSubjects: autoPick);
    }

    final runRes = _calibSvc.runCalibration(
      sheet: sheet,
      config: effectiveCfg,
      notebook: nb,
      prevSemesterSheet: disc.prevSemesterSheet,
      prevYearSheet: disc.prevYearSheet,
      relatedSubjectSheets: disc.relatedSubjectSheets,
    );

    if (!mounted) return;
    setState(() {
      _config = effectiveCfg;
      _notebook = nb;
      _discovery = disc;
      _hasUndo = hasUndo;
      _result = runRes;
      _loading = false;
    });
  }

  void _updateConfig(CalibrationConfig next, {bool persist = true}) {
    final sheet = widget.sheet;
    setState(() {
      _config = next;
      if (sheet != null && widget.selectedSemester != 'CN') {
        _result = _calibSvc.runCalibration(
          sheet: sheet,
          config: next,
          notebook: _notebook,
          prevSemesterSheet: _discovery.prevSemesterSheet,
          prevYearSheet: _discovery.prevYearSheet,
          relatedSubjectSheets: _discovery.relatedSubjectSheets,
        );
      }
    });
    if (persist && sheet != null) {
      _calibSvc.saveConfig(
        namHoc: _namHoc,
        className: sheet.className,
        subjectName: sheet.subjectName,
        config: next,
      );
    }
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? const Color(0xFFDC2626) : const Color(0xFF0F766E),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// Tải thêm bảng điểm của một môn liên quan từ vnEdu về bộ nhớ cục bộ để làm nguồn đối chiếu
  Future<void> _showFetchRelatedSubjectDialog() async {
    final sheet = widget.sheet;
    if (sheet == null) return;
    final candidates = <String>{
      ...widget.availableSubjects,
      ...TeacherGradebookService.defaultSubjects,
    }
        .where((s) =>
            s.trim().isNotEmpty &&
            s.trim().toLowerCase() != sheet.subjectName.trim().toLowerCase())
        .toList()
      ..sort();

    String? pickedSubject = candidates.isNotEmpty ? candidates.first : null;
    String pickedSem = widget.selectedSemester == 'HK2' ? 'HK2' : 'HK1';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlg) {
            return AlertDialog(
              title: const Text(
                'Tải môn đối chiếu từ vnEdu',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Lớp: ${sheet.className}. Chọn môn cần tải về để đối chiếu mặt bằng điểm:',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: pickedSubject,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Môn học đối chiếu',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: candidates
                        .map((s) => DropdownMenuItem<String>(
                              value: s,
                              child: Text(s),
                            ))
                        .toList(),
                    onChanged: (v) => setDlg(() => pickedSubject = v),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: pickedSem,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Học kỳ',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: const <DropdownMenuItem<String>>[
                      DropdownMenuItem(value: 'HK1', child: Text('Học kỳ 1')),
                      DropdownMenuItem(value: 'HK2', child: Text('Học kỳ 2')),
                    ],
                    onChanged: (v) {
                      if (v != null) setDlg(() => pickedSem = v);
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Hủy'),
                ),
                FilledButton.icon(
                  onPressed: pickedSubject == null
                      ? null
                      : () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.cloud_download_rounded, size: 18),
                  label: const Text('Tải về'),
                ),
              ],
            );
          },
        );
      },
    );

    if (ok != true || pickedSubject == null) return;
    setState(() => _fetchingSubject = true);
    try {
      final res = await widget.onBridgeCall('MOBILE_SODIEM_GV_FETCH', {
        'className': sheet.className,
        'subjectName': pickedSubject!,
        'semester': pickedSem,
      });
      if (res['ok'] != true) {
        _toast(
          (res['error'] ?? 'Không tải được bảng điểm môn $pickedSubject từ vnEdu.')
              .toString(),
          isError: true,
        );
        return;
      }
      final list = res['students'];
      if (list is! List || list.isEmpty) {
        _toast('Môn $pickedSubject chưa có dữ liệu điểm trên vnEdu.', isError: true);
        return;
      }
      final fetchedRows = <GradeStudentRow>[];
      for (final item in list) {
        if (item is Map) {
          final name = (item['hoTen'] ?? '').toString().trim();
          if (name.isEmpty) continue;
          final txRaw = item['tx'] is List
              ? (item['tx'] as List).map((e) => (e ?? '').toString()).toList()
              : <String>['', '', '', ''];
          fetchedRows.add(GradeStudentRow(
            hoTen: name,
            ngaySinh: (item['ngaySinh'] ?? '').toString(),
            tx: txRaw,
            gk: (item['gk'] ?? '').toString(),
            ck: (item['ck'] ?? '').toString(),
            nhanXet: (item['nhanXet'] ?? '').toString(),
          ));
        }
      }
      if (fetchedRows.isEmpty) {
        _toast('Không đọc được danh sách học sinh của môn $pickedSubject.', isError: true);
        return;
      }

      final fetchedSheet = GradebookSheet(
        className: sheet.className,
        subjectName: pickedSubject!,
        semester: pickedSem,
        isCommentOnly: TeacherGradebookService.isDefaultCommentOnlySubject(pickedSubject!),
        rows: fetchedRows,
      );
      await _gradeSvc.saveSheet(fetchedSheet);

      // Tự động tích chọn môn vừa tải vào danh sách đối chiếu
      final nextSelected = <String>{
        ..._config.selectedRelatedSubjects,
        pickedSubject!,
      }.toList();
      await _calibSvc.saveConfig(
        namHoc: _namHoc,
        className: sheet.className,
        subjectName: sheet.subjectName,
        config: _config.copyWith(
          useRelatedSubjects: true,
          selectedRelatedSubjects: nextSelected,
        ),
      );
      await _reloadAll(preserveUiState: true);
      _toast('Đã tải ${fetchedRows.length} HS môn $pickedSubject ($pickedSem) để đối chiếu.');
    } catch (e) {
      _toast('Lỗi tải môn đối chiếu: $e', isError: true);
    } finally {
      if (mounted) setState(() => _fetchingSubject = false);
    }
  }

  /// Chỉnh sửa chỉ tiêu % TT 22/2021
  Future<void> _showEditQuotaDialog() async {
    final totCtrl = TextEditingController(text: _config.targetTotPct.toStringAsFixed(0));
    final khaCtrl = TextEditingController(text: _config.targetKhaPct.toStringAsFixed(0));
    final datCtrl = TextEditingController(text: _config.targetDatPct.toStringAsFixed(0));
    final cdCtrl = TextEditingController(text: _config.targetChuaDatPct.toStringAsFixed(0));
    final xsCtrl = TextEditingController(text: _config.targetXuatSacPct.toStringAsFixed(0));
    bool enableXs = _config.enableXuatSacTarget;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlg) {
            return AlertDialog(
              title: const Text(
                'Chỉ tiêu chất lượng (TT 22/2021)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: totCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Tốt ≥ 8.0 (%)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: khaCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Khá 6.5–7.9 (%)',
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
                          child: TextField(
                            controller: datCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Đạt 5.0–6.4 (%)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: cdCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Chưa đạt < 5.0 (%)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text(
                        'Bật chỉ tiêu phụ Xuất sắc (≥ 9.0)',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      value: enableXs,
                      onChanged: (v) => setDlg(() => enableXs = v),
                    ),
                    if (enableXs)
                      TextField(
                        controller: xsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Xuất sắc ≥ 9.0 (%) (nằm trong Tốt)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    totCtrl.text = '35';
                    khaCtrl.text = '40';
                    datCtrl.text = '22';
                    cdCtrl.text = '3';
                    xsCtrl.text = '10';
                    setDlg(() => enableXs = false);
                  },
                  child: const Text('Mặc định TT22'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Hủy'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Lưu chỉ tiêu'),
                ),
              ],
            );
          },
        );
      },
    );

    if (saved == true) {
      final tot = (double.tryParse(totCtrl.text.trim()) ?? 35).clamp(0.0, 100.0);
      final kha = (double.tryParse(khaCtrl.text.trim()) ?? 40).clamp(0.0, 100.0);
      final dat = (double.tryParse(datCtrl.text.trim()) ?? 22).clamp(0.0, 100.0);
      final cd = (double.tryParse(cdCtrl.text.trim()) ?? 3).clamp(0.0, 100.0);
      final xs = (double.tryParse(xsCtrl.text.trim()) ?? 10).clamp(0.0, tot);
      _updateConfig(_config.copyWith(
        targetTotPct: tot,
        targetKhaPct: kha,
        targetDatPct: dat,
        targetChuaDatPct: cd,
        enableXuatSacTarget: enableXs,
        targetXuatSacPct: xs,
      ));
    }

    totCtrl.dispose();
    khaCtrl.dispose();
    datCtrl.dispose();
    cdCtrl.dispose();
    xsCtrl.dispose();
  }

  /// Mở sổ tay cá nhân cho 1 học sinh
  Future<void> _showStudentNotebookSheet(CalibrationRowResult rowRes) async {
    final sheet = widget.sheet;
    if (sheet == null) return;
    final fk = GradeCalibrationService.studentFullKey(rowRes.hoTen, rowRes.ngaySinh);
    final current = _notebook[fk] ?? const StudentNotebookEntry();
    double selectedDelta = current.delta;
    final noteCtrl = TextEditingController(text: current.note);

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                4,
                16,
                MediaQuery.of(ctx).viewInsets.bottom + 16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sổ tay GV • ${rowRes.hoTen}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Điểm đối chiếu: ${rowRes.refScore?.toStringAsFixed(1) ?? "—"} • Hiện tại: ${rowRes.currentDtb?.toStringAsFixed(1) ?? "—"}',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Mức cộng / trừ theo theo dõi thực tế:',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: const <double>[-1.0, -0.5, 0.0, 0.5, 1.0].map<Widget>((d) {
                      final sel = (selectedDelta - d).abs() < 0.01;
                      final lbl = d == 0
                          ? '0 (Chuẩn)'
                          : '${d > 0 ? '+' : ''}${d.toStringAsFixed(1)}';
                      return ChoiceChip(
                        label: Text(lbl),
                        selected: sel,
                        onSelected: (_) => setSheet(() => selectedDelta = d),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Ghi chú sổ tay (VD: tích cực phát biểu, hay quên vở...)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () {
                          selectedDelta = 0.0;
                          noteCtrl.clear();
                          Navigator.pop(ctx, true);
                        },
                        child: const Text('Xóa ghi chú'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: () => Navigator.pop(ctx, true),
                        icon: const Icon(Icons.save_rounded, size: 18),
                        label: const Text('Lưu & Tính lại'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (saved == true) {
      final entry = StudentNotebookEntry(
        delta: selectedDelta,
        note: noteCtrl.text.trim(),
      );
      final nextNb = Map<String, StudentNotebookEntry>.from(_notebook);
      if (entry.isEmpty) {
        nextNb.remove(fk);
      } else {
        nextNb[fk] = entry;
      }
      await _calibSvc.saveNotebook(
        namHoc: _namHoc,
        className: sheet.className,
        subjectName: sheet.subjectName,
        notebook: nextNb,
      );
      if (!mounted) return;
      setState(() {
        _notebook = nextNb;
        _result = _calibSvc.runCalibration(
          sheet: sheet,
          config: _config,
          notebook: nextNb,
          prevSemesterSheet: _discovery.prevSemesterSheet,
          prevYearSheet: _discovery.prevYearSheet,
          relatedSubjectSheets: _discovery.relatedSubjectSheets,
        );
      });
    }
    noteCtrl.dispose();
  }

  /// Đồng bộ kết quả sang Tab 1 (Sổ điểm)
  Future<void> _applyToGradebook({required bool onlyEmptyCells}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final sheet = widget.sheet;
    final res = _result;
    if (sheet == null || res == null) return;

    final modeTitle = onlyEmptyCells
        ? 'Chỉ điền các ô điểm đang trống'
        : 'Ghi đè các ô không bị khóa';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Đồng bộ điểm sang Sổ điểm?',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: Text(
          'Chế độ: $modeTitle\n'
          '• Lớp ${sheet.className} • ${sheet.subjectName} (${sheet.semester})\n'
          '• Số học sinh có điểm đề xuất cập nhật: ${res.changedCount}/${sheet.rows.length}\n'
          '• App tự động lưu bản sao Hoàn tác (Undo) trước khi áp dụng để thầy/cô có thể khôi phục bất kỳ lúc nào.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.sync_alt_rounded, size: 18),
            label: const Text('Đồng bộ sang Tab 1'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await _calibSvc.saveUndoSnapshot(sheet);
    final updatedRows = _calibSvc.buildAppliedRows(
      sheet: sheet,
      result: res,
      config: _config,
      onlyEmptyCells: onlyEmptyCells,
    );

    await widget.onApplyCalibratedRows(
      updatedRows,
      summaryMessage:
          'Đã đồng bộ điểm cân đối (${res.changedCount} HS) sang Sổ điểm. Thầy/cô có thể sửa tay, tạo nhận xét và đẩy lên vnEdu.',
    );

    if (mounted) {
      setState(() => _hasUndo = true);
    }
  }

  Future<void> _restoreUndo() async {
    final sheet = widget.sheet;
    if (sheet == null) return;
    final restored = await _calibSvc.popUndoSnapshot(sheet);
    if (restored == null) {
      _toast('Không còn bản sao lưu hoàn tác nào cho bảng điểm này.', isError: true);
      if (mounted) setState(() => _hasUndo = false);
      return;
    }
    await widget.onRestoreUndoSheet(restored);
    if (mounted) {
      setState(() => _hasUndo = false);
    }
    await _reloadAll(preserveUiState: true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final cardBg = theme.cardTheme.color ?? cs.surface;
    final borderColor = cs.outlineVariant.withValues(alpha: isDark ? 0.65 : 0.9);
    final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    if (widget.selectedSemester == 'CN') {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.balance_rounded, size: 44, color: cs.primary),
              const SizedBox(height: 10),
              const Text(
                'Đang xem chế độ Cả năm (CN)',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Hãy chọn Học kỳ 1 (HK1) hoặc Học kỳ 2 (HK2) ở thanh chọn phía trên để cân đối, đối chiếu và cấy điểm vào sổ điểm.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: muted),
              ),
            ],
          ),
        ),
      );
    }

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final sheet = widget.sheet;
    final res = _result;
    if (sheet == null || sheet.rows.isEmpty || res == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Chưa có danh sách học sinh cho lớp ${widget.selectedClass} • ${widget.selectedSubject} (${widget.selectedSemester}). Hãy tải bảng điểm ở Tab 1 trước.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: muted),
          ),
        ),
      );
    }

    final visibleRows = res.rows.where((r) {
      switch (_rowFilter) {
        case 'deviated':
          return r.isDeviated;
        case 'changed':
          return r.changed;
        case 'notebook':
          return r.notebookDelta.abs() >= 0.01 || r.notebookNote.isNotEmpty;
        default:
          return true;
      }
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 24),
      children: [
        // ── 1. Khối Nguồn đối chiếu ──
        _sectionCard(
          cardBg: cardBg,
          borderColor: borderColor,
          title: '1. Nguồn đối chiếu & Trọng số',
          icon: Icons.compare_arrows_rounded,
          trailing: TextButton.icon(
            onPressed: _fetchingSubject ? null : _showFetchRelatedSubjectDialog,
            icon: _fetchingSubject
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.cloud_download_outlined, size: 16),
            label: const Text('Tải môn', style: TextStyle(fontSize: 12)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  FilterChip(
                    label: Text(
                      _discovery.prevSemesterSheet != null
                          ? 'HK trước (${_discovery.prevSemesterSheet!.dtbByNameKey.length} HS)'
                          : 'HK trước (Chưa có)',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    selected: _config.usePrevSemester &&
                        _discovery.prevSemesterSheet != null,
                    onSelected: _discovery.prevSemesterSheet == null
                        ? null
                        : (v) => _updateConfig(_config.copyWith(usePrevSemester: v)),
                  ),
                  FilterChip(
                    label: Text(
                      _discovery.prevYearSheet != null
                          ? 'Năm trước (${_discovery.prevYearSheet!.className})'
                          : 'Năm trước (Chưa có)',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    selected:
                        _config.usePrevYear && _discovery.prevYearSheet != null,
                    onSelected: _discovery.prevYearSheet == null
                        ? null
                        : (v) => _updateConfig(_config.copyWith(usePrevYear: v)),
                  ),
                  FilterChip(
                    label: Text(
                      'Môn liên quan (${_config.selectedRelatedSubjects.length}/${_discovery.relatedSubjectSheets.length})',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    selected: _config.useRelatedSubjects &&
                        _discovery.relatedSubjectSheets.isNotEmpty,
                    onSelected: _discovery.relatedSubjectSheets.isEmpty
                        ? null
                        : (v) =>
                            _updateConfig(_config.copyWith(useRelatedSubjects: v)),
                  ),
                  FilterChip(
                    label: Text(
                      'Sổ tay GV (${_notebook.length} HS)',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    selected: _config.useNotebook,
                    onSelected: (v) =>
                        _updateConfig(_config.copyWith(useNotebook: v)),
                  ),
                ],
              ),
              if (_discovery.relatedSubjectSheets.isNotEmpty &&
                  _config.useRelatedSubjects) ...[
                const SizedBox(height: 8),
                Text(
                  'Chọn các môn cùng lớp ${sheet.className} để đối chiếu:',
                  style: TextStyle(fontSize: 11.5, color: muted),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: _discovery.relatedSubjectSheets.map<Widget>((rs) {
                    final sel =
                        _config.selectedRelatedSubjects.contains(rs.subjectName);
                    return FilterChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        '${rs.subjectName} (${rs.semester})',
                        style: const TextStyle(fontSize: 11),
                      ),
                      selected: sel,
                      onSelected: (v) {
                        final list =
                            List<String>.from(_config.selectedRelatedSubjects);
                        if (v) {
                          if (!list.contains(rs.subjectName)) {
                            list.add(rs.subjectName);
                          }
                        } else {
                          list.remove(rs.subjectName);
                        }
                        _updateConfig(
                          _config.copyWith(selectedRelatedSubjects: list),
                        );
                      },
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 6),
              InkWell(
                onTap: () =>
                    setState(() => _showAdvancedWeights = !_showAdvancedWeights),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        _showAdvancedWeights
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 18,
                        color: cs.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Tùy chỉnh trọng số & ngưỡng cảnh báo lệch (${_config.deviationThreshold.toStringAsFixed(1)}đ)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: cs.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_showAdvancedWeights) ...[
                _sliderRow(
                  label: 'Trọng số HK trước',
                  value: _config.weightPrevSemester,
                  min: 0.0,
                  max: 1.0,
                  divisions: 10,
                  valueText: '${(_config.weightPrevSemester * 100).round()}%',
                  onChanged: (v) =>
                      _updateConfig(_config.copyWith(weightPrevSemester: v)),
                ),
                _sliderRow(
                  label: 'Trọng số Môn liên quan',
                  value: _config.weightRelatedSubjects,
                  min: 0.0,
                  max: 1.0,
                  divisions: 10,
                  valueText: '${(_config.weightRelatedSubjects * 100).round()}%',
                  onChanged: (v) =>
                      _updateConfig(_config.copyWith(weightRelatedSubjects: v)),
                ),
                _sliderRow(
                  label: 'Ngưỡng cảnh báo lệch',
                  value: _config.deviationThreshold,
                  min: 0.5,
                  max: 3.0,
                  divisions: 10,
                  valueText: '±${_config.deviationThreshold.toStringAsFixed(1)}đ',
                  onChanged: (v) =>
                      _updateConfig(_config.copyWith(deviationThreshold: v)),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 8),

        // ── 2. Chỉ tiêu TT 22/2021 (Hiện tại -> Chỉ tiêu -> Dự kiến) ──
        _sectionCard(
          cardBg: cardBg,
          borderColor: borderColor,
          title: '2. Chỉ tiêu TT 22/2021 (Hiện tại → Dự kiến)',
          icon: Icons.bar_chart_rounded,
          trailing: TextButton.icon(
            onPressed: _showEditQuotaDialog,
            icon: const Icon(Icons.tune_rounded, size: 16),
            label: const Text('Sửa %', style: TextStyle(fontSize: 12)),
          ),
          child: sheet.isCommentOnly
              ? Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _quotaPill('Hiện Đạt', '${res.currentStats.dat}', const Color(0xFF059669)),
                    _quotaPill('Hiện CĐ', '${res.currentStats.chuaDat}', const Color(0xFFDC2626)),
                    const Icon(Icons.arrow_forward_rounded, size: 16),
                    _quotaPill('Dự kiến Đạt', '${res.proposedStats.dat}', const Color(0xFF059669)),
                    _quotaPill('Dự kiến CĐ', '${res.proposedStats.chuaDat}', const Color(0xFFDC2626)),
                  ],
                )
              : Column(
                  children: [
                    _quotaCompareRow(
                      label: 'Hiện tại',
                      stats: res.currentStats,
                      muted: muted,
                    ),
                    const SizedBox(height: 6),
                    _quotaCompareRow(
                      label: 'Dự kiến',
                      stats: res.proposedStats,
                      muted: muted,
                      highlight: true,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Chỉ tiêu: Tốt ${_config.targetTotPct.round()}% • Khá ${_config.targetKhaPct.round()}% • Đạt ${_config.targetDatPct.round()}% • CĐ ${_config.targetChuaDatPct.round()}%'
                      '${_config.enableXuatSacTarget ? ' (XS ≥9.0: ${_config.targetXuatSacPct.round()}%)' : ''}',
                      style: TextStyle(fontSize: 11.5, color: muted),
                    ),
                  ],
                ),
        ),

        const SizedBox(height: 8),

        // ── 3. Làm tròn từng cột, Chống lệch cột & Khóa điểm thật ──
        _sectionCard(
          cardBg: cardBg,
          borderColor: borderColor,
          title: '3. Làm tròn theo cột & Chống lệch',
          icon: Icons.straighten_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!sheet.isCommentOnly) ...[
                _stepSelectorRow(
                  label: 'TX (Miệng, 15p)',
                  currentStep: _config.txStep,
                  onSelect: (s) => _updateConfig(_config.copyWith(txStep: s)),
                ),
                const SizedBox(height: 6),
                _stepSelectorRow(
                  label: 'GK (Giữa kì)',
                  currentStep: _config.gkStep,
                  onSelect: (s) => _updateConfig(_config.copyWith(gkStep: s)),
                ),
                const SizedBox(height: 6),
                _stepSelectorRow(
                  label: 'CK (Cuối kì)',
                  currentStep: _config.ckStep,
                  onSelect: (s) => _updateConfig(_config.copyWith(ckStep: s)),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text(
                      'Lệch tối đa giữa các cột:',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        children: const <double>[0.5, 1.0, 1.5, 2.0].map<Widget>((sp) {
                          final sel = (_config.maxSpread - sp).abs() < 0.05;
                          return ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text('≤${sp.toStringAsFixed(1)}',
                                style: const TextStyle(fontSize: 11)),
                            selected: sel,
                            onSelected: (_) =>
                                _updateConfig(_config.copyWith(maxSpread: sp)),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
                _sliderRow(
                  label: 'Phong cách GV (chấm chặt ↔ thoáng)',
                  value: _config.teacherOffset,
                  min: -0.5,
                  max: 0.5,
                  divisions: 10,
                  valueText:
                      '${_config.teacherOffset >= 0 ? '+' : ''}${_config.teacherOffset.toStringAsFixed(1)}',
                  onChanged: (v) =>
                      _updateConfig(_config.copyWith(teacherOffset: v)),
                ),
              ],
              Row(
                children: [
                  const Text(
                    'Số cột TX cần cấy:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      children: const <int>[2, 3, 4].map<Widget>((cnt) {
                        return ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: Text('$cnt cột', style: const TextStyle(fontSize: 11)),
                          selected: _config.txColsToFill == cnt,
                          onSelected: (_) =>
                              _updateConfig(_config.copyWith(txColsToFill: cnt)),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('Giữ nguyên ô đã nhập',
                        style: TextStyle(fontSize: 11.5)),
                    selected: _config.lockExistingCells,
                    onSelected: (v) =>
                        _updateConfig(_config.copyWith(lockExistingCells: v)),
                  ),
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('Khóa cột GK', style: TextStyle(fontSize: 11.5)),
                    selected: _config.lockGk,
                    onSelected: (v) => _updateConfig(_config.copyWith(lockGk: v)),
                  ),
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('Khóa cột CK', style: TextStyle(fontSize: 11.5)),
                    selected: _config.lockCk,
                    onSelected: (v) => _updateConfig(_config.copyWith(lockCk: v)),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 10),

        // ── 4. Thanh hành động đồng bộ sang Tab 1 ──
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () => _applyToGradebook(onlyEmptyCells: true),
              icon: const Icon(Icons.playlist_add_check_rounded, size: 18),
              label: const Text('Áp dụng ô trống → Tab 1'),
            ),
            OutlinedButton.icon(
              onPressed: () => _applyToGradebook(onlyEmptyCells: false),
              icon: const Icon(Icons.sync_rounded, size: 18),
              label: const Text('Ghi đè ô không khóa'),
            ),
            if (_hasUndo)
              TextButton.icon(
                onPressed: _restoreUndo,
                icon: const Icon(Icons.undo_rounded, size: 18),
                label: const Text('Hoàn tác'),
              ),
          ],
        ),

        const SizedBox(height: 10),

        // ── 5. Bộ lọc Radar lệch điểm & Danh sách xem trước Trước -> Sau ──
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _filterChipBtn('all', 'Tất cả (${res.rows.length})'),
              const SizedBox(width: 6),
              _filterChipBtn(
                'deviated',
                'Cảnh báo lệch (${res.deviatedCount})',
                danger: res.deviatedCount > 0,
              ),
              const SizedBox(width: 6),
              _filterChipBtn('changed', 'Có cập nhật (${res.changedCount})'),
              const SizedBox(width: 6),
              _filterChipBtn('notebook', 'Có sổ tay (${_notebook.length})'),
            ],
          ),
        ),

        const SizedBox(height: 8),

        if (visibleRows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: Text(
                'Không có học sinh nào thuộc bộ lọc này.',
                style: TextStyle(fontSize: 13, color: muted),
              ),
            ),
          )
        else
          ...visibleRows.map<Widget>((r) {
            return _studentPreviewCard(
              rowRes: r,
              sheet: sheet,
              cardBg: cardBg,
              borderColor: borderColor,
              muted: muted,
            );
          }),
      ],
    );
  }

  Widget _sectionCard({
    required Color cardBg,
    required Color borderColor,
    required String title,
    required IconData icon,
    required Widget child,
    Widget? trailing,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }

  Widget _stepSelectorRow({
    required String label,
    required double currentStep,
    required ValueChanged<double> onSelect,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 112,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          child: Wrap(
            spacing: 6,
            children: const <double>[1.0, 0.5, 0.25].map<Widget>((st) {
              final sel = (currentStep - st).abs() < 0.02;
              final txt = st == 1.0
                  ? '1.0 (Nguyên)'
                  : (st == 0.5 ? '0.5' : '0.25');
              return ChoiceChip(
                visualDensity: VisualDensity.compact,
                label: Text(txt, style: const TextStyle(fontSize: 11)),
                selected: sel,
                onSelected: (_) => onSelect(st),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _sliderRow({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required String valueText,
    required ValueChanged<double> onChanged,
  }) {
    return Row(
      children: [
        Expanded(
          flex: 5,
          child: Text(label, style: const TextStyle(fontSize: 11.5)),
        ),
        Expanded(
          flex: 6,
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(
            valueText,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Widget _quotaPill(String label, String val, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label: $val',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _quotaCompareRow({
    required String label,
    required QuotaSummary stats,
    required Color muted,
    bool highlight = false,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 58,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: highlight ? FontWeight.w800 : FontWeight.w600,
              color: highlight ? Theme.of(context).colorScheme.primary : muted,
            ),
          ),
        ),
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _quotaPill(
                'Tốt',
                '${stats.tot} (${stats.totPct.round()}%)',
                const Color(0xFF059669),
              ),
              _quotaPill(
                'Khá',
                '${stats.kha} (${stats.khaPct.round()}%)',
                const Color(0xFF2563EB),
              ),
              _quotaPill(
                'Đạt',
                '${stats.dat} (${stats.datPct.round()}%)',
                const Color(0xFFD97706),
              ),
              _quotaPill(
                'CĐ',
                '${stats.chuaDat} (${stats.chuaDatPct.round()}%)',
                const Color(0xFFDC2626),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _filterChipBtn(String key, String label, {bool danger = false}) {
    final sel = _rowFilter == key;
    return ChoiceChip(
      visualDensity: VisualDensity.compact,
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: danger && !sel ? const Color(0xFFDC2626) : null,
        ),
      ),
      selected: sel,
      onSelected: (_) => setState(() => _rowFilter = key),
    );
  }

  Widget _studentPreviewCard({
    required CalibrationRowResult rowRes,
    required GradebookSheet sheet,
    required Color cardBg,
    required Color borderColor,
    required Color muted,
  }) {
    final nTx = _config.txColsToFill.clamp(2, GradeStudentRow.maxTxCols);
    final txPreview = rowRes.proposedTx.take(nTx).map((e) => e.isEmpty ? '—' : e).join(' • ');
    final hasNb = rowRes.notebookDelta.abs() >= 0.01 || rowRes.notebookNote.isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: rowRes.isDeviated
              ? const Color(0xFFDC2626).withValues(alpha: 0.7)
              : borderColor,
          width: rowRes.isDeviated ? 1.3 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${rowRes.studentIndex + 1}. ${rowRes.hoTen}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (rowRes.isDeviated && rowRes.deviation != null)
                Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDC2626).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Lệch ${rowRes.deviation! > 0 ? '+' : ''}${rowRes.deviation!.toStringAsFixed(1)}',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                ),
              InkWell(
                onTap: () => _showStudentNotebookSheet(rowRes),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: hasNb
                        ? const Color(0xFFD97706).withValues(alpha: 0.15)
                        : Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.edit_note_rounded,
                        size: 15,
                        color: hasNb ? const Color(0xFFD97706) : muted,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        rowRes.notebookDelta.abs() >= 0.01
                            ? '${rowRes.notebookDelta > 0 ? '+' : ''}${rowRes.notebookDelta.toStringAsFixed(1)}'
                            : 'Sổ tay',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: hasNb ? const Color(0xFFD97706) : muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              Text(
                'Đối chiếu: ${rowRes.refScore?.toStringAsFixed(1) ?? "—"}',
                style: TextStyle(fontSize: 11.5, color: muted),
              ),
              Text(
                sheet.isCommentOnly
                    ? 'Hiện tại: ${rowRes.currentRating.isEmpty ? "—" : rowRes.currentRating}'
                    : 'Hiện tại: ${rowRes.currentDtb?.toStringAsFixed(1) ?? "—"}',
                style: TextStyle(fontSize: 11.5, color: muted),
              ),
              Text(
                sheet.isCommentOnly
                    ? 'Dự kiến: ${rowRes.proposedRating.isEmpty ? "—" : rowRes.proposedRating}'
                    : 'Dự kiến: ${rowRes.proposedDtb?.toStringAsFixed(1) ?? "—"} (${rowRes.proposedRating})',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'TX: [$txPreview]  •  GK: ${rowRes.proposedGk.isEmpty ? "—" : rowRes.proposedGk}  •  CK: ${rowRes.proposedCk.isEmpty ? "—" : rowRes.proposedCk}',
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
          ),
          if (rowRes.notebookNote.isNotEmpty || rowRes.nudgedForQuota) ...[
            const SizedBox(height: 3),
            Text(
              [
                if (rowRes.nudgedForQuota) 'Cân biên chỉ tiêu TT22',
                if (rowRes.notebookNote.isNotEmpty) 'Sổ tay: ${rowRes.notebookNote}',
              ].join(' • '),
              style: TextStyle(
                fontSize: 11,
                fontStyle: FontStyle.italic,
                color: const Color(0xFFD97706),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
