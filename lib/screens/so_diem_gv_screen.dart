import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../services/app_shared_data_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/background_permission_service.dart';
import '../services/offline_cache_service.dart';
import '../services/teacher_gradebook_service.dart';
import '../services/gradebook_export_service.dart';
import '../widgets/so_diem_calibration_tab.dart';

class SoDiemGvScreen extends StatefulWidget {
  final int openTrigger;
  final OfflineDashboardData dashboardData;
  final Future<Map<String, dynamic>> Function(
    String action,
    Map<String, dynamic> payload,
  ) onBridgeCall;
  final VoidCallback onOpenVnEduWeb;

  const SoDiemGvScreen({
    super.key,
    required this.openTrigger,
    required this.dashboardData,
    required this.onBridgeCall,
    required this.onOpenVnEduWeb,
  });

  @override
  State<SoDiemGvScreen> createState() => _SoDiemGvScreenState();
}

class _SoDiemGvScreenState extends State<SoDiemGvScreen> {
  final _svc = TeacherGradebookService.instance;
  final _bg = BackgroundPermissionService.instance;

  List<String> _classes = [];
  TeachingAssignmentConfig _teachingConfig = const TeachingAssignmentConfig();
  String _selectedClass = '';
  String _selectedSubject = TeacherGradebookService.defaultSubjects.first;
  String _selectedSemester = 'HK1';
  int _activeSubTab = 0; // 0: Sổ điểm | 1: Cân đối & Đối chiếu
  int _sheetSyncVersion = 0; // Tăng mỗi lần sheet thay đổi để Tab 2 không bao giờ đọc stale state
  String _selectedColFilter = 'all'; // 'all' | tx1..tx6, gk, ck, dtb, nx
  String _aiTargetCol = 'tx1'; // tx1..tx6, gk, ck
  static const String _kPrefTxColsMap = 'dnt_sdgv_tx_cols_map_v1';
  final Map<String, int> _customTxColsBySubject = <String, int>{};
  String _searchQuery = '';

  GradebookSheet? _sheet;
  GradebookSheet? _hk1Sheet;
  GradebookSheet? _hk2Sheet;
  SubjectCommentRule? _rule;
  bool _loading = true;
  bool _syncing = false;
  bool _offlineHwReady = false;
  double _offlineHwSizeMb = 0.0;
  bool _downloadingOcr = false;
  bool _voiceListening = false;
  bool _voiceConfirmBeforeSave = true;
  bool _voiceOnlyUnscored = true;
  // Lưu bản sao hoàn tác đợt nhập gần nhất (chỉ đặt trong menu tiện ích & cần xác nhận)
  List<Map<String, dynamic>> _lastBatchUndoItems = const [];
  String _lastBatchUndoCol = '';
  String _lastBatchUndoClass = '';
  String _lastBatchUndoSubject = '';
  String _lastBatchUndoSemester = '';
  bool _filterOnlyUnscored = false;
  int? _activeEditRowIdx;
  String? _activeEditCol;

  // Đọc điểm cho học sinh nghe (TTS)
  final FlutterTts _tts = FlutterTts();
  bool _ttsActive = false;
  bool _ttsPaused = false;
  bool _ttsReadFullName = true;
  bool _ttsSkipEmpty = true;
  bool _ttsSayWordDiem = true;
  double _ttsSpeechRate = 0.45;
  int _ttsSessionId = 0;
  List<int> _ttsQueue = [];
  int _ttsQueuePos = 0;
  int? _ttsCurrentRowIdx;
  String _ttsCurrentLabel = '';

  // Đồng bộ cuộn dọc giữa cột Họ và tên cố định & lưới điểm vnEdu
  final ScrollController _tableLeftScrollCtrl = ScrollController();
  final ScrollController _tableRightScrollCtrl = ScrollController();
  final ScrollController _tableHorizScrollCtrl = ScrollController();
  bool _syncingTableScroll = false;
  bool _initialPrefsLoaded = false;
  Timer? _scrollSaveTimer;
  double? _pendingRestoreScrollY;
  double? _pendingRestoreScrollX;
  static const String _kPrefLastClass = 'dnt_sdgv_last_class_v1';
  static const String _kPrefLastSubject = 'dnt_sdgv_last_subject_v1';
  static const String _kPrefLastSemester = 'dnt_sdgv_last_semester_v1';
  static const String _kPrefLastScrollY = 'dnt_sdgv_last_scroll_y_v1';
  static const String _kPrefLastScrollX = 'dnt_sdgv_last_scroll_x_v1';

  static const int _kTabIndex = 15;
  int _lastStoreEpoch = AppSharedDataStore.instance.sessionEpoch;
  String _lastStoreNamHoc = AppSharedDataStore.instance.namHoc;
  int _lastStoreHocKy = AppSharedDataStore.instance.hocKy;
  bool _needsReload = false;

  void _resetScrollToTop() {
    if (_tableLeftScrollCtrl.hasClients) _tableLeftScrollCtrl.jumpTo(0);
    if (_tableRightScrollCtrl.hasClients) _tableRightScrollCtrl.jumpTo(0);
    if (_tableHorizScrollCtrl.hasClients) _tableHorizScrollCtrl.jumpTo(0);
  }

  void _onActiveTabChanged() {
    if (!mounted) return;
    if (AppSharedDataStore.instance.activeTabIndex == _kTabIndex && _needsReload) {
      _needsReload = false;
      _resetScrollToTop();
      _loadTeachingConfig(reloadIfNeeded: true);
      _refreshClassList();
    }
  }

  void _onSharedStoreChanged() {
    if (!mounted) return;
    final st = AppSharedDataStore.instance;
    if (_lastStoreEpoch != st.sessionEpoch ||
        _lastStoreNamHoc != st.namHoc ||
        _lastStoreHocKy != st.hocKy) {
      _lastStoreEpoch = st.sessionEpoch;
      _lastStoreNamHoc = st.namHoc;
      _lastStoreHocKy = st.hocKy;
      if (st.activeTabIndex != _kTabIndex) {
        _needsReload = true;
        return;
      }
      _needsReload = false;
      _resetScrollToTop();
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    AppSharedDataStore.instance.addTabListener(_onActiveTabChanged);
    AppSharedDataStore.instance.addListener(_onSharedStoreChanged);
    _tableLeftScrollCtrl.addListener(() {
      if (_syncingTableScroll || !_tableRightScrollCtrl.hasClients) return;
      _syncingTableScroll = true;
      _tableRightScrollCtrl.jumpTo(
        _tableLeftScrollCtrl.offset.clamp(
          0.0,
          _tableRightScrollCtrl.position.maxScrollExtent,
        ),
      );
      _syncingTableScroll = false;
    });
    _tableRightScrollCtrl.addListener(() {
      if (_syncingTableScroll || !_tableLeftScrollCtrl.hasClients) return;
      _syncingTableScroll = true;
      _tableLeftScrollCtrl.jumpTo(
        _tableRightScrollCtrl.offset.clamp(
          0.0,
          _tableLeftScrollCtrl.position.maxScrollExtent,
        ),
      );
      _syncingTableScroll = false;
      _scheduleSaveScrollPosition();
    });
    _tableLeftScrollCtrl.addListener(_scheduleSaveScrollPosition);
    _tableHorizScrollCtrl.addListener(_scheduleSaveScrollPosition);
    _initData();
  }

  void _scheduleSaveScrollPosition() {
    if (!_initialPrefsLoaded || _loading) return;
    _scrollSaveTimer?.cancel();
    _scrollSaveTimer = Timer(const Duration(milliseconds: 350), _saveLastPosition);
  }

  Future<void> _saveLastPosition({bool resetScroll = false}) async {
    if (!_initialPrefsLoaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_selectedClass.trim().isNotEmpty) {
        await prefs.setString(_kPrefLastClass, _selectedClass.trim());
      }
      if (_selectedSubject.trim().isNotEmpty) {
        await prefs.setString(_kPrefLastSubject, _selectedSubject.trim());
      }
      if (_selectedSemester == 'HK1' || _selectedSemester == 'HK2' || _selectedSemester == 'CN') {
        await prefs.setString(_kPrefLastSemester, _selectedSemester);
      }
      await prefs.setString('dnt_sdgv_col_filter', _selectedColFilter);
      await prefs.setString('dnt_sdgv_target_col', _aiTargetCol);
      final sy = resetScroll
          ? 0.0
          : (_tableLeftScrollCtrl.hasClients
              ? _tableLeftScrollCtrl.offset
              : (_tableRightScrollCtrl.hasClients ? _tableRightScrollCtrl.offset : 0.0));
      final sx = resetScroll
          ? 0.0
          : (_tableHorizScrollCtrl.hasClients ? _tableHorizScrollCtrl.offset : 0.0);
      await prefs.setDouble(_kPrefLastScrollY, sy.clamp(0.0, 100000.0));
      await prefs.setDouble(_kPrefLastScrollX, sx.clamp(0.0, 100000.0));
    } catch (_) {}
  }

  @override
  void dispose() {
    AppSharedDataStore.instance.removeTabListener(_onActiveTabChanged);
    AppSharedDataStore.instance.removeListener(_onSharedStoreChanged);
    _scrollSaveTimer?.cancel();
    if (_initialPrefsLoaded) {
      _saveLastPosition();
    }
    _ttsSessionId++;
    _tts.stop();
    _tableLeftScrollCtrl.dispose();
    _tableRightScrollCtrl.dispose();
    _tableHorizScrollCtrl.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant SoDiemGvScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.openTrigger != widget.openTrigger ||
        oldWidget.dashboardData.students.length !=
            widget.dashboardData.students.length) {
      if (_needsReload) {
        _needsReload = false;
        _resetScrollToTop();
      }
      _loadTeachingConfig(reloadIfNeeded: true);
      _refreshClassList();
      _refreshOfflineOcrStatus();
    }
  }

  Future<void> _initData() async {
    await _loadVoicePrefs();
    _initialPrefsLoaded = true;
    _refreshOfflineOcrStatus();
    await _loadTeachingConfig(reloadIfNeeded: false);
    _refreshClassList(loadFirst: true);
  }

  List<String> get _displayClasses {
    final subCls = _teachingConfig.classesForSubject(_selectedSubject);
    if (subCls.isNotEmpty) {
      final list = subCls.toSet().toList()
        ..sort(TeacherGradebookService.compareClassNames);
      return list;
    }
    if (_teachingConfig.subjectClasses.isEmpty && _teachingConfig.hasClasses) {
      final list = _teachingConfig.classes.toSet().toList()
        ..sort(TeacherGradebookService.compareClassNames);
      if (list.isNotEmpty) return list;
    }
    return _classes;
  }

  List<String> get _displaySubjects {
    if (_teachingConfig.hasSubjects) {
      return _teachingConfig.subjects;
    }
    return TeacherGradebookService.defaultSubjects;
  }

  Future<void> _loadTeachingConfig({bool reloadIfNeeded = false}) async {
    final cfg = await _svc.loadTeachingConfig();
    if (!mounted) return;
    bool needReload = false;
    setState(() {
      _teachingConfig = cfg;
      final subjects = _displaySubjects;
      if (subjects.isNotEmpty && !subjects.contains(_selectedSubject)) {
        _selectedSubject = subjects.first;
        _clampSelectedColsForSubject();
        needReload = true;
      }
      final classes = _displayClasses;
      if (classes.isNotEmpty && !classes.contains(_selectedClass)) {
        _selectedClass = classes.first;
        needReload = true;
      }
    });
    if (reloadIfNeeded && needReload) {
      _loadCurrentSheet();
    }
  }

  Future<void> _loadVoicePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedClass = prefs.getString(_kPrefLastClass);
      final savedSubject = prefs.getString(_kPrefLastSubject);
      final savedSemester = prefs.getString(_kPrefLastSemester);
      final savedScrollY = prefs.getDouble(_kPrefLastScrollY);
      final savedScrollX = prefs.getDouble(_kPrefLastScrollX);
      final filterCol = prefs.getString('dnt_sdgv_col_filter');
      final col = prefs.getString('dnt_sdgv_target_col');
      final confirm = prefs.getBool('dnt_sdgv_voice_confirm');
      final onlyUn = prefs.getBool('dnt_sdgv_voice_only_unscored');
      final filterUn = prefs.getBool('dnt_sdgv_filter_only_unscored');
      final ttsFull = prefs.getBool('dnt_sdgv_tts_full_name');
      final ttsSkip = prefs.getBool('dnt_sdgv_tts_skip_empty');
      final ttsSayDiem = prefs.getBool('dnt_sdgv_tts_say_diem');
      final ttsRate = prefs.getDouble('dnt_sdgv_tts_rate');
      final txMapRaw = prefs.getString(_kPrefTxColsMap);
      final loadedTxMap = <String, int>{};
      if (txMapRaw != null && txMapRaw.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(txMapRaw);
          if (decoded is Map) {
            for (final entry in decoded.entries) {
              final k = entry.key.toString().trim().toLowerCase();
              final v = int.tryParse(entry.value.toString());
              if (k.isNotEmpty && v != null && v >= 1 && v <= GradeStudentRow.maxTxCols) {
                loadedTxMap[k] = v;
              }
            }
          }
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        if (savedSubject != null && savedSubject.trim().isNotEmpty) {
          _selectedSubject = savedSubject.trim();
        }
        if (savedClass != null && savedClass.trim().isNotEmpty) {
          _selectedClass = savedClass.trim();
        }
        if (savedSemester == 'HK1' || savedSemester == 'HK2' || savedSemester == 'CN') {
          _selectedSemester = savedSemester!;
        }
        if (savedScrollY != null && savedScrollY > 0.0) {
          _pendingRestoreScrollY = savedScrollY;
        }
        if (savedScrollX != null && savedScrollX > 0.0) {
          _pendingRestoreScrollX = savedScrollX;
        }
        _customTxColsBySubject
          ..clear()
          ..addAll(loadedTxMap);
        if (filterCol != null &&
            (filterCol == 'all' ||
                filterCol == 'dtb' ||
                filterCol == 'nx' ||
                _isEditableScoreCol(filterCol))) {
          _selectedColFilter = filterCol;
        }
        if (col != null && _isEditableScoreCol(col)) {
          _aiTargetCol = col;
        }
        if (_isEditableScoreCol(_selectedColFilter)) {
          _aiTargetCol = _selectedColFilter;
        }
        _clampSelectedColsForSubject();
        if (confirm != null) _voiceConfirmBeforeSave = confirm;
        if (onlyUn != null) _voiceOnlyUnscored = onlyUn;
        if (filterUn != null) _filterOnlyUnscored = filterUn;
        if (ttsFull != null) _ttsReadFullName = ttsFull;
        if (ttsSkip != null) _ttsSkipEmpty = ttsSkip;
        if (ttsSayDiem != null) _ttsSayWordDiem = ttsSayDiem;
        if (ttsRate != null && ttsRate >= 0.25 && ttsRate <= 0.75) {
          _ttsSpeechRate = ttsRate;
        }
      });
    } catch (_) {}
  }

  Future<void> _saveVoicePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('dnt_sdgv_col_filter', _selectedColFilter);
      await prefs.setString('dnt_sdgv_target_col', _aiTargetCol);
      await prefs.setBool('dnt_sdgv_voice_confirm', _voiceConfirmBeforeSave);
      await prefs.setBool('dnt_sdgv_voice_only_unscored', _voiceOnlyUnscored);
      await prefs.setBool('dnt_sdgv_filter_only_unscored', _filterOnlyUnscored);
      await prefs.setBool('dnt_sdgv_tts_full_name', _ttsReadFullName);
      await prefs.setBool('dnt_sdgv_tts_skip_empty', _ttsSkipEmpty);
      await prefs.setBool('dnt_sdgv_tts_say_diem', _ttsSayWordDiem);
      await prefs.setDouble('dnt_sdgv_tts_rate', _ttsSpeechRate);
    } catch (_) {}
  }

  String _subjectTxKey(String subject) => subject.trim().toLowerCase();

  int get _minTxForCurrentSubject =>
      TeacherGradebookService.minTxForSubject(_selectedSubject);

  int get _effectiveTxCount {
    final minTx = _minTxForCurrentSubject;
    int count = _customTxColsBySubject[_subjectTxKey(_selectedSubject)] ?? minTx;
    if (count < minTx) count = minTx;
    final sheet = _sheet;
    if (sheet != null) {
      for (final row in sheet.rows) {
        for (int i = row.tx.length - 1; i >= count; i--) {
          if (row.tx[i].trim().isNotEmpty) {
            count = i + 1;
            break;
          }
        }
      }
    }
    return count.clamp(minTx, GradeStudentRow.maxTxCols);
  }

  List<String> get _txColKeys =>
      List<String>.generate(_effectiveTxCount, (i) => 'tx${i + 1}');

  List<String> get _editableColKeys => <String>[..._txColKeys, 'gk', 'ck'];

  List<String> get _allFilterColKeys =>
      <String>['all', ..._txColKeys, 'gk', 'ck', 'dtb', 'nx'];

  int? _parseTxIndex(String colKey) {
    if (!colKey.startsWith('tx')) return null;
    final n = int.tryParse(colKey.substring(2));
    if (n == null || n < 1 || n > GradeStudentRow.maxTxCols) return null;
    return n - 1;
  }

  bool _isEditableScoreCol(String colKey) =>
      _parseTxIndex(colKey) != null || colKey == 'gk' || colKey == 'ck';

  void _clampSelectedColsForSubject() {
    if (!_allFilterColKeys.contains(_selectedColFilter)) {
      _selectedColFilter = 'all';
    }
    if (!_editableColKeys.contains(_aiTargetCol)) {
      _aiTargetCol = 'tx1';
    }
    if (_activeEditCol != null && !_editableColKeys.contains(_activeEditCol!)) {
      _activeEditCol = null;
    }
  }

  Future<void> _saveCustomTxColsMap() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kPrefTxColsMap, jsonEncode(_customTxColsBySubject));
    } catch (_) {}
  }

  Future<void> _addTxColumn() async {
    final cur = _effectiveTxCount;
    if (cur >= GradeStudentRow.maxTxCols) {
      _toast('Tối đa ${GradeStudentRow.maxTxCols} cột điểm thường xuyên cho mỗi môn.');
      return;
    }
    final next = cur + 1;
    HapticFeedback.selectionClick();
    setState(() {
      _customTxColsBySubject[_subjectTxKey(_selectedSubject)] = next;
    });
    await _saveCustomTxColsMap();
    _toast('Đã thêm cột TX$next cho môn $_selectedSubject ($next cột ĐĐGtx)');
  }

  Future<void> _removeLastTxColumn() async {
    final minTx = _minTxForCurrentSubject;
    final cur = _effectiveTxCount;
    if (cur <= minTx) {
      _toast('Môn $_selectedSubject cần tối thiểu $minTx cột ĐĐGtx theo TT 22/2021.');
      return;
    }
    final lastIdx = cur - 1;
    final sheet = _sheet;
    int filledCount = 0;
    if (sheet != null) {
      for (final r in sheet.rows) {
        if (lastIdx < r.tx.length && r.tx[lastIdx].trim().isNotEmpty) {
          filledCount++;
        }
      }
    }
    if (filledCount > 0) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Ẩn và xóa điểm cột TX$cur?'),
          content: Text(
            'Cột TX$cur hiện đang có điểm của $filledCount học sinh. '
            'Nếu bớt cột này, điểm trong cột TX$cur của bảng điểm hiện tại sẽ được xóa trắng.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Xóa & bớt cột'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      if (sheet != null) {
        for (final r in sheet.rows) {
          if (lastIdx < r.tx.length) {
            r.tx[lastIdx] = '';
          }
        }
      }
    }
    final next = cur - 1;
    HapticFeedback.selectionClick();
    setState(() {
      if (next <= minTx) {
        _customTxColsBySubject.remove(_subjectTxKey(_selectedSubject));
      } else {
        _customTxColsBySubject[_subjectTxKey(_selectedSubject)] = next;
      }
      _clampSelectedColsForSubject();
    });
    await _saveCustomTxColsMap();
    if (filledCount > 0 && sheet != null) {
      await _svc.saveSheet(sheet);
    }
    _toast('Đã thu gọn còn $next cột ĐĐGtx cho môn $_selectedSubject');
  }

  String _colLabel(String colKey) {
    final txIdx = _parseTxIndex(colKey);
    if (txIdx != null) return 'TX${txIdx + 1}';
    switch (colKey) {
      case 'gk':
        return 'GK';
      case 'ck':
        return 'CK';
      case 'dtb':
        return 'ĐTB';
      case 'nx':
        return 'NX';
      default:
        return colKey.toUpperCase();
    }
  }

  String _getScoreForCol(GradeStudentRow row, String colKey) {
    final txIdx = _parseTxIndex(colKey);
    if (txIdx != null) {
      return txIdx < row.tx.length ? row.tx[txIdx] : '';
    }
    switch (colKey) {
      case 'gk':
        return row.gk;
      case 'ck':
        return row.ck;
      case 'dtb':
        final minTx = TeacherGradebookService.minTxForSubject(_selectedSubject);
        if (_sheet?.isCommentOnly == true) {
          return row.computeCommentRating(requireComplete: true, minTx: minTx);
        }
        final dtb = row.computeDtb(requireComplete: true, minTx: minTx);
        return dtb == null ? '' : dtb.toStringAsFixed(1);
      case 'nx':
        return row.nhanXet;
      default:
        return '';
    }
  }

  void _setScoreForCol(GradeStudentRow row, String colKey, String value) {
    while (row.tx.length < GradeStudentRow.maxTxCols) {
      row.tx.add('');
    }
    final txIdx = _parseTxIndex(colKey);
    if (txIdx != null) {
      row.tx[txIdx] = value;
      return;
    }
    switch (colKey) {
      case 'gk':
        row.gk = value;
        break;
      case 'ck':
        row.ck = value;
        break;
    }
  }

  Map<String, dynamic>? _parseVoiceGradeCommand(String rawText, {required bool isCommentOnly}) {
    var t = rawText.trim().toLowerCase();
    if (t.isEmpty) return null;

    if (isCommentOnly) {
      String? rating;
      String namePart = t;
      final cdMatch = RegExp(r'(chưa\s*đạt|chua\s*dat|không\s*đạt|khong\s*dat|\bcđ\b|\bcd\b)\s*$').firstMatch(t);
      final dMatch = RegExp(r'(đạt|dat|\bđ\b)\s*$').firstMatch(t);
      if (cdMatch != null) {
        rating = 'CĐ';
        namePart = t.substring(0, cdMatch.start).trim();
      } else if (dMatch != null) {
        rating = 'Đ';
        namePart = t.substring(0, dMatch.start).trim();
      }
      if (rating == null) return null;
      namePart = _cleanSpokenName(namePart);
      if (namePart.isEmpty) return null;
      return {'name': namePart, 'score': rating, 'raw': rawText};
    }

    // Chuẩn hóa số tiếng Việt nói ra ở cuối câu
    var s = t
        .replaceAll(RegExp(r'\s+(phẩy|phay|chấm|cham)\s+'), '.')
        .replaceAll(RegExp(r'\s*,\s*'), '.')
        .replaceAll(RegExp(r'\s+điểm\s*$'), '')
        .replaceAll(RegExp(r'\s+diem\s*$'), '')
        .trim();

    final wordMap = <String, String>{
      'mười': '10',
      'muoi': '10',
      'chín': '9',
      'chin': '9',
      'tám': '8',
      'tam': '8',
      'bảy': '7',
      'bay': '7',
      'sáu': '6',
      'sau': '6',
      'năm': '5',
      'nam': '5',
      'lăm': '5',
      'bốn': '4',
      'bon': '4',
      'tư': '4',
      'ba': '3',
      'hai': '2',
      'một': '1',
      'mot': '1',
      'mốt': '1',
      'không': '0',
      'khong': '0',
    };

    // Trường hợp "X rưỡi" (vd: "tám rưỡi", "8 rưỡi")
    String? scoreStr;
    String namePart = s;
    final ruoiMatch = RegExp(r'([\p{L}0-9]+)\s+(rưỡi|ruoi)$', unicode: true).firstMatch(s);
    if (ruoiMatch != null) {
      final baseRaw = ruoiMatch.group(1)!;
      final baseNum = double.tryParse(wordMap[baseRaw] ?? baseRaw);
      if (baseNum != null && baseNum >= 0 && baseNum < 10) {
        scoreStr = _formatVoiceScore(baseNum + 0.5);
        namePart = s.substring(0, ruoiMatch.start).trim();
      }
    }

    // Trường hợp số thập phân/nguyên dạng chữ số ở cuối (vd: "an 8.5", "nguyễn văn an 8")
    if (scoreStr == null) {
      final numMatch = RegExp(r'(\d+(?:\.\d+)?)$').firstMatch(s);
      if (numMatch != null) {
        final v = double.tryParse(numMatch.group(1)!);
        if (v != null && v >= 0 && v <= 10) {
          scoreStr = _formatVoiceScore(v);
          namePart = s.substring(0, numMatch.start).trim();
        }
      }
    }

    // Trường hợp đọc cả chữ "tám.năm" hoặc "tám" ở cuối
    if (scoreStr == null) {
      final decWord = RegExp(r'([\p{L}]+)\.([\p{L}0-9]+)$', unicode: true).firstMatch(s);
      if (decWord != null) {
        final a = wordMap[decWord.group(1)!];
        final bRaw = decWord.group(2)!;
        final b = wordMap[bRaw] ?? (RegExp(r'^\d+$').hasMatch(bRaw) ? bRaw : null);
        if (a != null && b != null) {
          final v = double.tryParse('$a.$b');
          if (v != null && v >= 0 && v <= 10) {
            scoreStr = _formatVoiceScore(v);
            namePart = s.substring(0, decWord.start).trim();
          }
        }
      }
    }

    if (scoreStr == null) {
      final lastWordMatch = RegExp(r'([\p{L}]+)$', unicode: true).firstMatch(s);
      if (lastWordMatch != null && wordMap.containsKey(lastWordMatch.group(1)!)) {
        scoreStr = wordMap[lastWordMatch.group(1)!];
        namePart = s.substring(0, lastWordMatch.start).trim();
      }
    }

    if (scoreStr == null) return null;
    namePart = _cleanSpokenName(namePart);
    if (namePart.isEmpty) return null;
    return {'name': namePart, 'score': scoreStr, 'raw': rawText};
  }

  String _formatVoiceScore(double v) {
    if ((v - v.roundToDouble()).abs() < 0.001) {
      return v.round().toString();
    }
    if (((v * 10) - (v * 10).roundToDouble()).abs() < 0.001) {
      return v.toStringAsFixed(1);
    }
    var s = v.toStringAsFixed(2);
    if (s.endsWith('0')) s = s.substring(0, s.length - 1);
    return s;
  }

  String _cleanSpokenName(String raw) {
    var s = raw.trim().toLowerCase();
    s = s.replaceAll(RegExp(r'[^\p{L}\s]', unicode: true), ' ');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    s = s.replaceAll(
      RegExp(
        r'^(?:(?:và|va|rồi|roi|tiếp theo|tiep theo|tiếp|tiep|còn|con|em|bạn|ban|học sinh|hoc sinh|hs|cho|ghi|nhập|nhap|số|so|thứ tự|thu tu|à|ờ|ừ)\s+)+',
      ),
      '',
    );
    s = s.replaceAll(
      RegExp(r'(?:\s+(?:được|duoc|là|la|điểm|diem|cho|chấm|cham|đạt|dat|nhé|nhe|nha|nhá|ạ|a))+$'),
      '',
    );
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Chuẩn hóa âm đọc tiếng Việt để bắt đúng khi Google STT nghe nhầm phụ âm/vần tương đồng
  String _vnPhoneticToken(String normToken) {
    var t = normToken.trim().toLowerCase();
    if (t.isEmpty) return t;
    // Chuẩn hóa phụ âm đầu hay bị STT nghe lẫn (tr/ch, s/x, r/gi/d, l/n, ph/f, k/c, gh/g, ngh/ng)
    if (t.startsWith('ngh')) {
      t = 'ng${t.substring(3)}';
    } else if (t.startsWith('gh')) {
      t = 'g${t.substring(2)}';
    } else if (t.startsWith('tr')) {
      t = 'ch${t.substring(2)}';
    } else if (t.startsWith('gi')) {
      t = 'd${t.substring(2)}';
    } else if (t.startsWith('ph')) {
      t = 'f${t.substring(2)}';
    } else if (t.startsWith('qu')) {
      t = 'w${t.substring(2)}';
    } else if (t.startsWith('ho')) {
      // Quàng <-> Hoàng rất hay bị STT nghe nhầm
      if (t == 'hoang') t = 'wang';
    } else if (t.startsWith('s')) {
      t = 'x${t.substring(1)}';
    } else if (t.startsWith('r')) {
      t = 'd${t.substring(1)}';
    } else if (t.startsWith('k')) {
      t = 'c${t.substring(1)}';
    } else if (t.startsWith('n') && !t.startsWith('ng') && !t.startsWith('nh')) {
      t = 'l${t.substring(1)}';
    }
    // Chuẩn hóa nguyên âm/vần cuối hay lẫn (y/i, iê/yê)
    t = t.replaceAll('y', 'i');
    return t;
  }

  int _tokenMatchScore(String qTok, String rTok) {
    if (qTok == rTok) return 30;
    final qp = _vnPhoneticToken(qTok);
    final rp = _vnPhoneticToken(rTok);
    if (qp == rp) return 26;
    if (qTok.length >= 2 && rTok.length >= 2 && _isEditDistanceAtMost1(qTok, rTok)) {
      return 21;
    }
    if (qp.length >= 2 && rp.length >= 2 && _isEditDistanceAtMost1(qp, rp)) {
      return 18;
    }
    return 0;
  }

  bool _isEditDistanceAtMost1(String a, String b) {
    final la = a.length;
    final lb = b.length;
    if ((la - lb).abs() > 1) return false;
    int i = 0, j = 0, edits = 0;
    while (i < la && j < lb) {
      if (a.codeUnitAt(i) == b.codeUnitAt(j)) {
        i++;
        j++;
      } else {
        edits++;
        if (edits > 1) return false;
        if (la > lb) {
          i++;
        } else if (lb > la) {
          j++;
        } else {
          i++;
          j++;
        }
      }
    }
    if (i < la || j < lb) edits++;
    return edits <= 1;
  }

  List<MapEntry<int, int>> _scoreStudentsBySpokenName(
    List<GradeStudentRow> rows,
    String spokenName, {
    Set<int> deprioritizeIndices = const {},
  }) {
    final normQuery = OfflineCacheService.normalizeVn(spokenName).trim();
    if (normQuery.isEmpty) return const [];
    final qTokens = normQuery.split(' ').where((e) => e.isNotEmpty).toList();
    if (qTokens.isEmpty) return const [];
    final exactAccentQ = spokenName.trim().toLowerCase();
    final qLast = qTokens.last;

    final scored = <MapEntry<int, int>>[];
    for (int i = 0; i < rows.length; i++) {
      final r = rows[i];
      if (_voiceOnlyUnscored && _getScoreForCol(r, _aiTargetCol).trim().isNotEmpty) {
        continue;
      }
      final fullRaw = r.hoTen.trim().toLowerCase();
      final fullNorm = OfflineCacheService.normalizeVn(fullRaw).trim();
      if (fullNorm.isEmpty) continue;
      final rTokens = fullNorm.split(' ').where((e) => e.isNotEmpty).toList();
      if (rTokens.isEmpty) continue;
      final lastToken = rTokens.last;
      final lastTwo = rTokens.length >= 2
          ? '${rTokens[rTokens.length - 2]} $lastToken'
          : lastToken;

      int score = 0;
      if (fullRaw == exactAccentQ) {
        score = 120;
      } else if (fullNorm == normQuery) {
        score = 110;
      } else if (fullRaw.endsWith(' $exactAccentQ')) {
        score = 104;
      } else if (lastTwo == normQuery) {
        score = 98;
      } else if (qTokens.length == 1 && lastToken == normQuery) {
        score = 90;
      } else if (qTokens.length >= 2 && fullNorm.contains(normQuery)) {
        score = 86;
      } else {
        // Khớp theo ngữ âm & sai lệch 1 ký tự cho cả tên 1 từ lẫn họ-đệm-tên nhiều từ
        final lastSim = _tokenMatchScore(qLast, lastToken);
        if (qTokens.length == 1) {
          if (lastSim >= 26) {
            score = 82;
          } else if (lastSim >= 18) {
            score = 68;
          } else if (normQuery.length >= 2 && lastToken.startsWith(normQuery)) {
            score = 62;
          }
        } else if (lastSim >= 18) {
          // So khớp các từ họ/đệm phía trước (cho phép STT nghe nhầm 1 chữ như Quàng/Hoàng, Lường/Lương, Mòng/Mộng)
          int matchedPrefix = 0;
          int prefixSimSum = 0;
          for (int qi = 0; qi < qTokens.length - 1; qi++) {
            int bestTokSim = 0;
            for (int ri = 0; ri < rTokens.length - 1; ri++) {
              final s = _tokenMatchScore(qTokens[qi], rTokens[ri]);
              if (s > bestTokSim) bestTokSim = s;
            }
            if (bestTokSim >= 18) {
              matchedPrefix++;
              prefixSimSum += bestTokSim;
            }
          }
          if (matchedPrefix > 0) {
            score = 52 + lastSim + (prefixSimSum ~/ qTokens.length);
            if (matchedPrefix == qTokens.length - 1) score += 10;
          } else if (lastSim >= 26) {
            // Họ/đệm bị STT nghe sai hẳn nhưng tên chính khớp sát -> vẫn cho vào nhóm ứng viên dự phòng
            score = 54;
          }
        }
      }

      if (score > 0) {
        // Nếu HS này đã có trong danh sách nháp đợt đang đọc, hạ nhẹ ưu tiên để ưu tiên bạn trùng tên chưa có điểm
        if (deprioritizeIndices.contains(i)) {
          score -= 12;
        }
        scored.add(MapEntry(i, score));
      }
    }
    if (scored.isEmpty) return const [];
    scored.sort((a, b) => b.value.compareTo(a.value));
    final best = scored.first.value;
    return scored.where((e) => e.value >= best - 3).toList();
  }

  List<int> _matchStudentsBySpokenName(
    List<GradeStudentRow> rows,
    String spokenName, {
    Set<int> deprioritizeIndices = const {},
  }) {
    return _scoreStudentsBySpokenName(
      rows,
      spokenName,
      deprioritizeIndices: deprioritizeIndices,
    ).map((e) => e.key).toList();
  }

  /// Tách nhiều cặp (Tên HS + Điểm) từ một lượt nói liên tục.
  /// Ví dụ: "Anh 1, Tấn 6, Dương 7" hoặc "Lò Tuấn Anh 8 phẩy 5 Tấn 6 rưỡi Dương 7"
  List<Map<String, String>> _parseMultipleVoiceGradeEntries(
    String rawText, {
    required bool isCommentOnly,
  }) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return const [];
    final results = <Map<String, String>>[];

    if (isCommentOnly) {
      final t = trimmed.toLowerCase();
      final reg = RegExp(
        r'(chưa\s*đạt|chua\s*dat|không\s*đạt|khong\s*dat|\bcđ\b|\bcd\b|đạt|dat|\bđ\b)',
        caseSensitive: false,
        unicode: true,
      );
      int lastEnd = 0;
      for (final m in reg.allMatches(t)) {
        final rawName = t.substring(lastEnd, m.start);
        final token = (m.group(0) ?? '').toLowerCase();
        lastEnd = m.end;
        final cleaned = _cleanSpokenName(rawName);
        if (cleaned.isEmpty) continue;
        final isCd = token.contains('chưa') ||
            token.contains('chua') ||
            token.contains('không') ||
            token.contains('khong') ||
            token.contains('cđ') ||
            token.contains('cd');
        results.add({'name': cleaned, 'score': isCd ? 'CĐ' : 'Đ'});
      }
      if (results.isNotEmpty) return results;
      final single = _parseVoiceGradeCommand(trimmed, isCommentOnly: true);
      if (single != null) {
        return [
          {
            'name': single['name'].toString(),
            'score': single['score'].toString(),
          }
        ];
      }
      return const [];
    }

    // Chuẩn hóa số thập phân tiếng Việt nhưng giữ dấu phẩy ngăn cách giữa các HS
    final wordToDigit = <String, String>{
      'mười': '10',
      'muoi': '10',
      'chín': '9',
      'chin': '9',
      'tám': '8',
      'tam': '8',
      'bảy': '7',
      'bay': '7',
      'sáu': '6',
      'sau': '6',
      'năm': '5',
      'nam': '5',
      'lăm': '5',
      'bốn': '4',
      'bon': '4',
      'tư': '4',
      'ba': '3',
      'hai': '2',
      'một': '1',
      'mot': '1',
      'mốt': '1',
      'không': '0',
      'khong': '0',
    };

    var s = trimmed.toLowerCase();
    // 8,25 / 8,5 -> 8.25 / 8.5 (chỉ khi hai bên đều là chữ số)
    s = s.replaceAllMapped(
      RegExp(r'(\d)\s*,\s*(\d{1,2})'),
      (m) => '${m.group(1)}.${m.group(2)}',
    );
    // "8 phẩy 25" / "tám phẩy hai lăm" / "bảy phẩy bảy năm" -> "8.25" / "7.75"
    s = s.replaceAllMapped(
      RegExp(
        r'([\p{L}0-9]+)\s+(?:phẩy|phay|chấm|cham)\s+(hai\s+(?:lăm|năm|nam)|bảy\s+(?:lăm|năm|nam)|bay\s+(?:lam|nam)|25|75|50)',
        unicode: true,
      ),
      (m) {
        final aRaw = m.group(1)!;
        final decRaw = m.group(2)!.replaceAll(RegExp(r'\s+'), ' ').trim();
        final a = wordToDigit[aRaw] ?? (RegExp(r'^\d+$').hasMatch(aRaw) ? aRaw : null);
        if (a == null) return m.group(0)!;
        if (decRaw == '25' || decRaw.startsWith('hai')) return '$a.25';
        if (decRaw == '75' || decRaw.startsWith('bảy') || decRaw.startsWith('bay')) return '$a.75';
        if (decRaw == '50') return '$a.5';
        return m.group(0)!;
      },
    );
    // "8 phẩy 5" / "tám phẩy năm" -> "8.5"
    s = s.replaceAllMapped(
      RegExp(r'([\p{L}0-9]+)\s+(?:phẩy|phay|chấm|cham)\s+([\p{L}0-9]+)', unicode: true),
      (m) {
        final aRaw = m.group(1)!;
        final bRaw = m.group(2)!;
        final a = wordToDigit[aRaw] ?? (RegExp(r'^\d+$').hasMatch(aRaw) ? aRaw : null);
        final b = wordToDigit[bRaw] ?? (RegExp(r'^\d+$').hasMatch(bRaw) ? bRaw : null);
        if (a != null && b != null) return '$a.$b';
        return m.group(0)!;
      },
    );
    // "6 rưỡi" / "6 điểm rưỡi" / "tám rưỡi" -> "6.5" / "8.5"
    s = s.replaceAllMapped(
      RegExp(r'([\p{L}0-9]+)\s+(?:(?:điểm|diem)\s+)?(?:rưỡi|ruoi)\b', unicode: true),
      (m) {
        final baseRaw = m.group(1)!;
        final baseNum = double.tryParse(wordToDigit[baseRaw] ?? baseRaw);
        if (baseNum != null && baseNum >= 0 && baseNum < 10) {
          return _formatVoiceScore(baseNum + 0.5);
        }
        return m.group(0)!;
      },
    );
    // Đổi các số đọc bằng chữ đứng riêng ("An tám Bình chín Dương mười") sang chữ số,
    // nhưng bảo vệ trường hợp tên HS trùng chữ số (vd "Năm 8", "Bảy 9") đứng ngay trước số khác
    final words = s.split(RegExp(r'\s+'));
    if (words.length >= 2) {
      final isNumToken = (String tok) {
        final clean = tok.replaceAll(RegExp(r'[,.;:!?]+$'), '');
        return wordToDigit.containsKey(clean) ||
            RegExp(r'^(?:10(?:\.00?)?|[0-9](?:\.[0-9]{1,2})?)$').hasMatch(clean);
      };
      for (int wi = 1; wi < words.length; wi++) {
        final rawTok = words[wi];
        final cleanTok = rawTok.replaceAll(RegExp(r'[,.;:!?]+$'), '');
        final digit = wordToDigit[cleanTok];
        if (digit == null) continue;
        final nextIsNum = (wi + 1 < words.length) && isNumToken(words[wi + 1]);
        final prevIsNum = isNumToken(words[wi - 1]);
        if (!nextIsNum && !prevIsNum) {
          final suffix = rawTok.substring(cleanTok.length);
          words[wi] = '$digit$suffix';
        }
      }
      s = words.join(' ');
    }

    // Quét lần lượt từng cặp (tên + số điểm 0..10, hỗ trợ cả .25 và .75)
    final scoreReg = RegExp(
      r'(?<![0-9.])(10(?:\.00?)?|[0-9](?:\.[0-9]{1,2})?)(?:\s*(?:điểm|diem))?(?![0-9.])',
      unicode: true,
    );
    int lastEnd = 0;
    for (final m in scoreReg.allMatches(s)) {
      final rawName = s.substring(lastEnd, m.start);
      final numStr = m.group(1)!;
      lastEnd = m.end;
      final v = double.tryParse(numStr);
      if (v == null || v < 0 || v > 10) continue;
      final cleaned = _cleanSpokenName(rawName);
      if (cleaned.isEmpty) continue;
      results.add({'name': cleaned, 'score': _formatVoiceScore(v)});
    }
    if (results.isNotEmpty) return results;

    // Fallback: tách theo dấu phẩy / chấm phẩy nếu giáo viên đọc điểm hoàn toàn bằng chữ
    final chunks = trimmed
        .split(RegExp(r'[,;\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    for (final chunk in chunks) {
      final p = _parseVoiceGradeCommand(chunk, isCommentOnly: false);
      if (p != null) {
        results.add({
          'name': p['name'].toString(),
          'score': p['score'].toString(),
        });
      }
    }
    return results;
  }

  /// Mở bảng nhập điểm hàng loạt bằng giọng nói (đọc nhiều HS 1 lần -> tích chọn / sửa nhanh -> Lưu)
  Future<void> _startVoiceGradeEntry() async {
    final sheet = _sheet;
    if (sheet == null || sheet.rows.isEmpty) {
      _toast('Chưa có danh sách học sinh để nhập điểm.', isError: true);
      return;
    }
    if (_voiceListening) return;
    if (_ttsActive) {
      await _stopReadingScores();
    }

    String targetCol = _selectedColFilter != 'all' ? _selectedColFilter : _aiTargetCol;
    if (!_editableColKeys.contains(targetCol)) {
      targetCol = 'tx1';
    }

    final drafts = <_VoiceDraftEntry>[];
    final scrollCtrl = ScrollController();
    String lastTranscript = '';
    String livePartialText = '';
    bool listening = false;
    bool continuousMode = false;
    bool didAutoListen = false;
    bool sheetClosed = false;
    int utteranceId = 0;
    double micLevel = 0.0;
    Timer? restartTimer;
    StreamSubscription<Map<String, dynamic>>? speechSub;
    StateSetter? modalSetState;

    void safeModalUpdate(VoidCallback fn) {
      if (sheetClosed) return;
      fn();
      try {
        modalSetState?.call(() {});
      } catch (_) {}
    }

    void scrollDraftsToBottom() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (sheetClosed || !scrollCtrl.hasClients) return;
        try {
          scrollCtrl.animateTo(
            scrollCtrl.position.maxScrollExtent,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          );
        } catch (_) {}
      });
    }

    void syncLiveUtterance(
      List<String> rawMatches, {
      required bool isFinal,
    }) {
      if (rawMatches.isEmpty) return;
      final prevTarget = _aiTargetCol;
      _aiTargetCol = targetCol;
      final draftedFromEarlier = drafts
          .where((d) => d.utteranceId != utteranceId && d.studentIdx != null)
          .map((d) => d.studentIdx!)
          .toSet();

      // Chấm điểm toàn bộ N-best từ Google STT dựa trên mức độ khớp thực tế với danh sách lớp
      List<Map<String, String>> bestEntries = const [];
      String bestRaw = rawMatches.first;
      int bestHypothesisScore = -1;
      for (int rIdx = 0; rIdx < rawMatches.length; rIdx++) {
        final cand = rawMatches[rIdx];
        final entries = _parseMultipleVoiceGradeEntries(
          cand,
          isCommentOnly: sheet.isCommentOnly,
        );
        int hScore = entries.length * 10 - rIdx;
        for (final ent in entries) {
          final sp = ent['name'] ?? '';
          final matched = _scoreStudentsBySpokenName(
            sheet.rows,
            sp,
            deprioritizeIndices: draftedFromEarlier,
          );
          if (matched.isNotEmpty) {
            hScore += 80 + matched.first.value;
          }
        }
        if (entries.isNotEmpty &&
            (bestEntries.isEmpty || hScore > bestHypothesisScore)) {
          bestEntries = entries;
          bestRaw = cand;
          bestHypothesisScore = hScore;
        }
      }

      if (isFinal) {
        lastTranscript = bestRaw;
        livePartialText = '';
      } else {
        livePartialText = bestRaw;
      }

      bool addedNewRow = false;
      final usedInThisUtterance = <int>{...draftedFromEarlier};

      for (int slotIdx = 0; slotIdx < bestEntries.length; slotIdx++) {
        final item = bestEntries[slotIdx];
        final spoken = item['name'] ?? '';
        final score = item['score'] ?? '';
        final cands = _matchStudentsBySpokenName(
          sheet.rows,
          spoken,
          deprioritizeIndices: usedInThisUtterance,
        );
        if (cands.isNotEmpty) {
          usedInThisUtterance.add(cands.first);
        }
        final int? pickedIdx = cands.isNotEmpty ? cands.first : null;

        // 1) Nếu đã có dòng live của đúng lượt nói & vị trí này -> cập nhật tại chỗ (tránh trùng dòng khi ASR chỉnh lại)
        final liveIdx = drafts.indexWhere(
          (d) => d.utteranceId == utteranceId && d.slotIndex == slotIdx,
        );
        if (liveIdx >= 0) {
          final d = drafts[liveIdx];
          if (!d.userEdited) {
            d.spokenName = spoken;
            d.candidates = cands;
            d.studentIdx = pickedIdx;
            if (d.scoreCtrl.text != score) {
              d.scoreCtrl.text = score;
            }
            d.selected = pickedIdx != null;
          }
          continue;
        }

        // 2) Nếu học sinh đã có từ lượt nói trước (chưa sửa tay) -> cập nhật điểm mới
        final existingIdx = pickedIdx != null
            ? drafts.indexWhere((d) => d.studentIdx == pickedIdx)
            : -1;
        if (existingIdx >= 0) {
          final d = drafts[existingIdx];
          if (!d.userEdited) {
            d.scoreCtrl.text = score;
            d.selected = true;
          }
          continue;
        }

        // 3) Thêm ngay học sinh mới vào bảng tạm ngay khi vừa đọc xong tên + điểm!
        drafts.add(
          _VoiceDraftEntry(
            spokenName: spoken,
            candidates: cands,
            studentIdx: pickedIdx,
            initialScore: score,
            selected: pickedIdx != null,
            utteranceId: utteranceId,
            slotIndex: slotIdx,
          ),
        );
        addedNewRow = true;
      }

      // Nếu đang partial và ASR gộp lại ít cặp hơn, dọn bớt slot thừa chưa sửa của lượt hiện tại
      if (!isFinal) {
        for (int k = drafts.length - 1; k >= 0; k--) {
          final d = drafts[k];
          if (d.utteranceId == utteranceId &&
              d.slotIndex >= bestEntries.length &&
              !d.userEdited) {
            d.dispose();
            drafts.removeAt(k);
          }
        }
      }

      _aiTargetCol = prevTarget;
      safeModalUpdate(() {});
      if (addedNewRow) {
        scrollDraftsToBottom();
      }
    }

    Future<void> beginListeningSegment() async {
      if (sheetClosed || !mounted) return;
      restartTimer?.cancel();
      utteranceId++;
      safeModalUpdate(() {
        listening = true;
        livePartialText = '';
        micLevel = 0.0;
      });
      if (mounted) setState(() => _voiceListening = true);

      final res = await _bg.startLiveSpeechVi();
      if (sheetClosed || !mounted) {
        await _bg.stopLiveSpeechVi(cancel: true);
        return;
      }
      if (res['ok'] != true) {
        if (continuousMode && !sheetClosed && res['cancelled'] != true) {
          final errText = (res['error'] ?? '').toString().toLowerCase();
          final isFatal = errText.contains('quyền') || errText.contains('dịch vụ');
          if (!isFatal) {
            restartTimer?.cancel();
            restartTimer = Timer(const Duration(milliseconds: 500), () {
              if (continuousMode && !sheetClosed) {
                beginListeningSegment();
              }
            });
            return;
          }
        }
        continuousMode = false;
        safeModalUpdate(() {
          listening = false;
          micLevel = 0.0;
        });
        if (mounted) setState(() => _voiceListening = false);
        if (res['cancelled'] != true) {
          _toast(
            (res['error'] ?? 'Không khởi động được micro nhận diện giọng nói.')
                .toString(),
            isError: true,
          );
        }
      }
    }

    Future<void> stopListeningNow() async {
      restartTimer?.cancel();
      continuousMode = false;
      safeModalUpdate(() {
        listening = false;
        livePartialText = '';
        micLevel = 0.0;
      });
      if (mounted) setState(() => _voiceListening = false);
      await _bg.stopLiveSpeechVi(cancel: true);
    }

    Future<void> triggerMic(StateSetter setModalState) async {
      modalSetState = setModalState;
      if (listening || continuousMode) {
        await stopListeningNow();
        return;
      }
      continuousMode = true;
      await beginListeningSegment();
    }

    speechSub = _bg.speechEvents.listen((ev) {
      if (sheetClosed || !mounted) return;
      final type = (ev['type'] ?? '').toString();
      if (type == 'ready') {
        safeModalUpdate(() => listening = true);
      } else if (type == 'rms') {
        final rawRms = (ev['rms'] is num) ? (ev['rms'] as num).toDouble() : 0.0;
        final norm = ((rawRms + 2.0) / 12.0).clamp(0.0, 1.0);
        safeModalUpdate(() => micLevel = norm);
      } else if (type == 'partial') {
        final rawMatches = (ev['matches'] is List)
            ? (ev['matches'] as List)
                .map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty)
                .toList()
            : <String>[];
        if (rawMatches.isEmpty && (ev['text'] ?? '').toString().trim().isNotEmpty) {
          rawMatches.add(ev['text'].toString().trim());
        }
        syncLiveUtterance(rawMatches, isFinal: false);
      } else if (type == 'final') {
        final rawMatches = (ev['matches'] is List)
            ? (ev['matches'] as List)
                .map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty)
                .toList()
            : <String>[];
        if (rawMatches.isEmpty && (ev['text'] ?? '').toString().trim().isNotEmpty) {
          rawMatches.add(ev['text'].toString().trim());
        }
        if (rawMatches.isNotEmpty) {
          syncLiveUtterance(rawMatches, isFinal: true);
        }
        if (continuousMode && !sheetClosed) {
          restartTimer?.cancel();
          restartTimer = Timer(const Duration(milliseconds: 360), () {
            if (continuousMode && !sheetClosed) {
              beginListeningSegment();
            }
          });
        } else {
          safeModalUpdate(() {
            listening = false;
            micLevel = 0.0;
          });
          if (mounted) setState(() => _voiceListening = false);
        }
      } else if (type == 'error') {
        final code = (ev['code'] is num) ? (ev['code'] as num).toInt() : -1;
        // Chỉ tắt khi người dùng bấm Dừng hoặc lỗi quyền/micro nặng; các mã chờ/tạm thời (5,6,7,8) tự nghe tiếp
        if ((code == 5 || code == 6 || code == 7 || code == 8) &&
            continuousMode &&
            !sheetClosed) {
          safeModalUpdate(() {
            livePartialText = '';
            micLevel = 0.0;
          });
          final delayMs = (code == 8) ? 620 : (code == 5 ? 450 : 280);
          restartTimer?.cancel();
          restartTimer = Timer(Duration(milliseconds: delayMs), () {
            if (continuousMode && !sheetClosed) {
              beginListeningSegment();
            }
          });
          return;
        }
        continuousMode = false;
        safeModalUpdate(() {
          listening = false;
          livePartialText = '';
          micLevel = 0.0;
        });
        if (mounted) setState(() => _voiceListening = false);
        final msg = (ev['message'] ?? 'Lỗi nhận diện giọng nói.').toString();
        _toast(msg, isError: true);
      }
    });

    Future<int?> pickAnyStudent(BuildContext sheetCtx, String spokenName) async {
      String q = '';
      return showModalBottomSheet<int>(
        context: sheetCtx,
        isScrollControlled: true,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
        builder: (pCtx) => StatefulBuilder(
          builder: (pCtx, setPickState) {
            final normQ = OfflineCacheService.normalizeVn(q);
            final idxs = <int>[];
            for (int i = 0; i < sheet.rows.length; i++) {
              if (normQ.isEmpty ||
                  OfflineCacheService.normalizeVn(sheet.rows[i].hoTen)
                      .contains(normQ)) {
                idxs.add(i);
              }
            }
            return SafeArea(
              child: SizedBox(
                height: MediaQuery.of(pCtx).size.height * 0.65,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Chọn học sinh cho "$spokenName"',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: TextField(
                        autofocus: true,
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'Tìm nhanh tên học sinh...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 18),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onChanged: (v) => setPickState(() => q = v),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: ListView.builder(
                        cacheExtent: 420,
                        itemCount: idxs.length,
                        itemBuilder: (_, j) {
                          final rIdx = idxs[j];
                          final r = sheet.rows[rIdx];
                          final cur = _getScoreForCol(r, targetCol).trim();
                          return ListTile(
                            dense: true,
                            leading: CircleAvatar(
                              radius: 13,
                              child: Text(
                                '${rIdx + 1}',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                            title: Text(
                              r.hoTen,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            trailing: cur.isEmpty
                                ? null
                                : Text(
                                    'Cũ: $cur',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: Color(0xFF94A3B8),
                                    ),
                                  ),
                            onTap: () => Navigator.pop(pCtx, rIdx),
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

    final savedBatch = await showModalBottomSheet<List<Map<String, dynamic>>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        final isDark = theme.brightness == Brightness.dark;
        final cardBg = theme.cardTheme.color ?? cs.surface;
        final borderColor = cs.outlineVariant.withValues(alpha: isDark ? 0.65 : 0.9);
        final mutedText =
            isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

        return StatefulBuilder(
          builder: (ctx, setModalState) {
            modalSetState = setModalState;
            if (!didAutoListen) {
              didAutoListen = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (ctx.mounted && !sheetClosed) {
                  continuousMode = true;
                  beginListeningSegment();
                }
              });
            }

            final validSelected = drafts
                .where((d) =>
                    d.selected &&
                    d.studentIdx != null &&
                    d.scoreCtrl.text.trim().isNotEmpty)
                .toList();
            final allChecked = drafts.isNotEmpty &&
                drafts.every((d) => d.studentIdx == null || d.selected);

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.84,
                child: Column(
                  children: [
                    // ── Header gọn ──
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: const Color(0xFF0D9488)
                                  .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.mic_rounded,
                              size: 19,
                              color: Color(0xFF14B8A6),
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Nhập điểm giọng nói',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  'Đọc liền nhiều HS rồi tích chọn / sửa & lưu',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF94A3B8),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0D9488)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFF0D9488)
                                    .withValues(alpha: 0.45),
                              ),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _editableColKeys.contains(targetCol)
                                    ? targetCol
                                    : 'tx1',
                                isDense: true,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF14B8A6),
                                ),
                                items: [
                                  for (int t = 1; t <= _effectiveTxCount; t++)
                                    DropdownMenuItem(value: 'tx$t', child: Text('TX$t')),
                                  const DropdownMenuItem(value: 'gk', child: Text('GK')),
                                  const DropdownMenuItem(value: 'ck', child: Text('CK')),
                                ],
                                onChanged: (v) {
                                  if (v == null) return;
                                  setModalState(() => targetCol = v);
                                },
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close_rounded, size: 20),
                          ),
                        ],
                      ),
                    ),

                    // ── Thanh trạng thái nghe trực tiếp (không hiện popup Google) ──
                    if (listening ||
                        continuousMode ||
                        livePartialText.isNotEmpty ||
                        lastTranscript.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: (listening || continuousMode)
                              ? const Color(0xFF0D9488).withValues(alpha: 0.14)
                              : cardBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: (listening || continuousMode)
                                ? const Color(0xFF14B8A6).withValues(
                                    alpha: 0.45 + micLevel * 0.45)
                                : borderColor,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: (listening || continuousMode)
                                    ? const Color(0xFF14B8A6).withValues(
                                        alpha: 0.18 + micLevel * 0.35)
                                    : Colors.transparent,
                              ),
                              child: Icon(
                                (listening || continuousMode)
                                    ? Icons.graphic_eq_rounded
                                    : Icons.history_rounded,
                                size: 15,
                                color: (listening || continuousMode)
                                    ? const Color(0xFF14B8A6)
                                    : mutedText,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                livePartialText.isNotEmpty
                                    ? '"$livePartialText..."'
                                    : ((listening || continuousMode)
                                        ? 'Đang nghe trực tiếp... Đọc tên và điểm (VD: Minh Anh 8, Ánh 7, Cử 6)'
                                        : '"$lastTranscript"'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontStyle: livePartialText.isNotEmpty ||
                                          !(listening || continuousMode)
                                      ? FontStyle.italic
                                      : FontStyle.normal,
                                  fontWeight: livePartialText.isNotEmpty
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: (listening || continuousMode)
                                      ? const Color(0xFF2DD4BF)
                                      : mutedText,
                                ),
                              ),
                            ),
                            if (drafts.isNotEmpty)
                              InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () {
                                  for (final d in drafts) {
                                    d.dispose();
                                  }
                                  drafts.clear();
                                  lastTranscript = '';
                                  livePartialText = '';
                                  setModalState(() {});
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  child: Text(
                                    'Xóa bảng',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.red.shade400,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),

                    // ── Thanh tiêu đề bảng ──
                    if (drafts.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 14),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFE2E8F0),
                          borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(10)),
                          border: Border.all(color: borderColor),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 28,
                              height: 24,
                              child: Checkbox(
                                value: allChecked,
                                visualDensity: VisualDensity.compact,
                                onChanged: (v) {
                                  final chk = v ?? false;
                                  setModalState(() {
                                    for (final d in drafts) {
                                      if (d.studentIdx != null) {
                                        d.selected = chk;
                                      }
                                    }
                                  });
                                },
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Học sinh (${validSelected.length}/${drafts.length} chọn)',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: mutedText,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 66,
                              child: Text(
                                _colLabel(targetCol),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF14B8A6),
                                ),
                              ),
                            ),
                            const SizedBox(width: 28),
                          ],
                        ),
                      ),

                    // ── Nội dung bảng hoặc trạng thái trống ──
                    Expanded(
                      child: drafts.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    InkWell(
                                      borderRadius: BorderRadius.circular(44),
                                      onTap: () => triggerMic(setModalState),
                                      child: Container(
                                        width: 82,
                                        height: 82,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: const Color(0xFF0D9488)
                                              .withValues(
                                                  alpha:
                                                      listening ? 0.28 : 0.16),
                                          border: Border.all(
                                            color: const Color(0xFF14B8A6),
                                            width: 2,
                                          ),
                                        ),
                                        child: Icon(
                                          listening
                                              ? Icons.hearing_rounded
                                              : Icons.mic_rounded,
                                          size: 38,
                                          color: const Color(0xFF14B8A6),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    Text(
                                      listening
                                          ? 'Đang nghe giọng nói...'
                                          : 'Bấm micro và đọc liền nhiều học sinh',
                                      style: const TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      sheet.isCommentOnly
                                          ? 'Ví dụ: "Anh đạt, Tấn chưa đạt, Dương đạt"'
                                          : 'Ví dụ: "Anh 8, Tấn 6 phẩy 5, Dương 7"',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: mutedText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ListView.separated(
                              controller: scrollCtrl,
                              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                              itemCount: drafts.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 0),
                              itemBuilder: (_, i) {
                                final d = drafts[i];
                                final matchedRow = d.studentIdx != null
                                    ? sheet.rows[d.studentIdx!]
                                    : null;
                                final oldVal = matchedRow != null
                                    ? _getScoreForCol(matchedRow, targetCol)
                                        .trim()
                                    : '';
                                final isAmbiguous = d.candidates.length > 1;
                                final isUnmatched = d.studentIdx == null;
                                final isLast = i == drafts.length - 1;

                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: d.selected
                                        ? cardBg
                                        : cardBg.withValues(alpha: 0.45),
                                    borderRadius: isLast
                                        ? const BorderRadius.vertical(
                                            bottom: Radius.circular(10))
                                        : BorderRadius.zero,
                                    border: Border(
                                      left: BorderSide(color: borderColor),
                                      right: BorderSide(color: borderColor),
                                      bottom: BorderSide(color: borderColor),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 28,
                                        height: 28,
                                        child: Checkbox(
                                          value: d.selected,
                                          visualDensity: VisualDensity.compact,
                                          onChanged: isUnmatched
                                              ? null
                                              : (v) => setModalState(() {
                                                    d.selected = v ?? false;
                                                    d.userEdited = true;
                                                  }),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (isUnmatched)
                                              InkWell(
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                                onTap: () async {
                                                  final picked =
                                                      await pickAnyStudent(
                                                          ctx, d.spokenName);
                                                  if (picked != null) {
                                                    setModalState(() {
                                                      d.studentIdx = picked;
                                                      d.selected = true;
                                                      d.userEdited = true;
                                                    });
                                                  }
                                                },
                                                child: Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 8,
                                                      vertical: 4),
                                                  decoration: BoxDecoration(
                                                    color: Colors.red
                                                        .withValues(alpha: 0.12),
                                                    borderRadius:
                                                        BorderRadius.circular(6),
                                                    border: Border.all(
                                                      color: Colors.red
                                                          .withValues(
                                                              alpha: 0.45),
                                                    ),
                                                  ),
                                                  child: Text(
                                                    'Không khớp "${d.spokenName}" • Chọn HS',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color:
                                                          Colors.red.shade300,
                                                    ),
                                                  ),
                                                ),
                                              )
                                            else if (isAmbiguous)
                                              DropdownButtonHideUnderline(
                                                child: DropdownButton<int>(
                                                  value: d.studentIdx,
                                                  isExpanded: true,
                                                  isDense: true,
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w700,
                                                    color: Colors.amber.shade400,
                                                  ),
                                                  items: d.candidates.map((ci) {
                                                    final r = sheet.rows[ci];
                                                    return DropdownMenuItem<int>(
                                                      value: ci,
                                                      child: Text(
                                                        '${ci + 1}. ${r.hoTen}${r.ngaySinh.isNotEmpty ? ' (${r.ngaySinh})' : ''}',
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                    );
                                                  }).toList(),
                                                  onChanged: (v) {
                                                    if (v == null) return;
                                                    setModalState(() {
                                                      d.studentIdx = v;
                                                      d.selected = true;
                                                      d.userEdited = true;
                                                    });
                                                  },
                                                ),
                                              )
                                            else
                                              InkWell(
                                                onTap: () async {
                                                  final picked =
                                                      await pickAnyStudent(
                                                          ctx, d.spokenName);
                                                  if (picked != null) {
                                                    setModalState(() {
                                                      d.studentIdx = picked;
                                                      d.selected = true;
                                                      d.userEdited = true;
                                                    });
                                                  }
                                                },
                                                child: Text(
                                                  '${d.studentIdx! + 1}. ${matchedRow!.hoTen}',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w700,
                                                    decoration: d.selected
                                                        ? null
                                                        : TextDecoration
                                                            .lineThrough,
                                                    color: d.selected
                                                        ? null
                                                        : mutedText,
                                                  ),
                                                ),
                                              ),
                                            if (oldVal.isNotEmpty ||
                                                isAmbiguous)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                    top: 1),
                                                child: Text(
                                                  [
                                                    if (isAmbiguous)
                                                      'Trùng tên "${d.spokenName}"',
                                                    if (oldVal.isNotEmpty)
                                                      'Điểm cũ: $oldVal',
                                                  ].join(' • '),
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: isAmbiguous
                                                        ? Colors.amber.shade400
                                                        : mutedText,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      if (sheet.isCommentOnly)
                                        InkWell(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          onTap: () {
                                            setModalState(() {
                                              final cur = d.scoreCtrl.text
                                                  .trim()
                                                  .toUpperCase();
                                              d.scoreCtrl.text =
                                                  cur == 'Đ' ? 'CĐ' : 'Đ';
                                              d.userEdited = true;
                                            });
                                          },
                                          child: Container(
                                            width: 58,
                                            height: 34,
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              color: d.scoreCtrl.text
                                                          .trim()
                                                          .toUpperCase() ==
                                                      'Đ'
                                                  ? const Color(0xFF059669)
                                                      .withValues(alpha: 0.18)
                                                  : const Color(0xFFDC2626)
                                                      .withValues(alpha: 0.18),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: d.scoreCtrl.text
                                                            .trim()
                                                            .toUpperCase() ==
                                                        'Đ'
                                                    ? const Color(0xFF10B981)
                                                    : const Color(0xFFEF4444),
                                              ),
                                            ),
                                            child: Text(
                                              d.scoreCtrl.text.trim().isEmpty
                                                  ? 'Đ'
                                                  : d.scoreCtrl.text.trim(),
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w800,
                                                color: d.scoreCtrl.text
                                                            .trim()
                                                            .toUpperCase() ==
                                                        'Đ'
                                                    ? const Color(0xFF10B981)
                                                    : const Color(0xFFEF4444),
                                              ),
                                            ),
                                          ),
                                        )
                                      else
                                        SizedBox(
                                          width: 62,
                                          height: 36,
                                          child: TextField(
                                            controller: d.scoreCtrl,
                                            textAlign: TextAlign.center,
                                            keyboardType: const TextInputType
                                                .numberWithOptions(
                                                decimal: true),
                                            style: const TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w800,
                                            ),
                                            decoration: InputDecoration(
                                              isDense: true,
                                              contentPadding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 8),
                                              border: OutlineInputBorder(
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                            ),
                                            onChanged: (_) => setModalState(() {
                                                  d.userEdited = true;
                                                }),
                                          ),
                                        ),
                                      SizedBox(
                                        width: 28,
                                        child: IconButton(
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                          iconSize: 17,
                                          color: mutedText,
                                          icon: const Icon(Icons.close_rounded),
                                          onPressed: () {
                                            setModalState(() {
                                              final rem = drafts.removeAt(i);
                                              rem.dispose();
                                            });
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),

                    // ── Thanh nút hành động cố định dưới cùng ──
                    Container(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                      decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: borderColor)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => triggerMic(setModalState),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: (listening || continuousMode)
                                    ? Colors.red.shade400
                                    : const Color(0xFF14B8A6),
                                side: BorderSide(
                                  color: (listening || continuousMode)
                                      ? Colors.red.shade400
                                      : const Color(0xFF14B8A6),
                                ),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                              ),
                              icon: Icon(
                                (listening || continuousMode)
                                    ? Icons.stop_circle_outlined
                                    : Icons.mic_rounded,
                                size: 18,
                              ),
                              label: Text(
                                (listening || continuousMode)
                                    ? 'Dừng nghe'
                                    : (drafts.isEmpty
                                        ? 'Bấm đọc điểm'
                                        : 'Đọc thêm'),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: FilledButton.icon(
                              onPressed: validSelected.isEmpty
                                  ? null
                                  : () {
                                      final out = <Map<String, dynamic>>[];
                                      for (final d in validSelected) {
                                        var sc = d.scoreCtrl.text
                                            .trim()
                                            .replaceAll(',', '.');
                                        if (!sheet.isCommentOnly) {
                                          final v = double.tryParse(sc);
                                          if (v == null || v < 0 || v > 10) {
                                            continue;
                                          }
                                          sc = _formatVoiceScore(v);
                                        }
                                        out.add({
                                          'idx': d.studentIdx!,
                                          'score': sc,
                                        });
                                      }
                                      Navigator.pop(ctx, out);
                                    },
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF0D9488),
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                              ),
                              icon: const Icon(Icons.check_rounded, size: 19),
                              label: Text(
                                'Xác nhận lưu (${validSelected.length})',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800),
                              ),
                            ),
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
      },
    );

    sheetClosed = true;
    restartTimer?.cancel();
    await speechSub.cancel();
    await _bg.stopLiveSpeechVi(cancel: true);
    if (mounted && _voiceListening) {
      setState(() => _voiceListening = false);
    }
    scrollCtrl.dispose();
    for (final d in drafts) {
      d.dispose();
    }

    if (savedBatch == null || savedBatch.isEmpty || !mounted) return;

    // Lưu hàng loạt + hỗ trợ hoàn tác
    final undoBackup = <Map<String, dynamic>>[];
    for (final item in savedBatch) {
      final rIdx = item['idx'] as int;
      final sc = item['score'] as String;
      if (rIdx < 0 || rIdx >= sheet.rows.length) continue;
      final row = sheet.rows[rIdx];
      undoBackup.add({
        'idx': rIdx,
        'old': _getScoreForCol(row, targetCol),
      });
      _setScoreForCol(row, targetCol, sc);
    }
    _aiTargetCol = targetCol;
    await _persistSheet();
    if (!mounted) return;

    setState(() {
      _lastBatchUndoItems = undoBackup;
      _lastBatchUndoCol = targetCol;
      _lastBatchUndoClass = _selectedClass;
      _lastBatchUndoSubject = _selectedSubject;
      _lastBatchUndoSemester = _selectedSemester;
    });

    AppSharedDataStore.instance.markDirty(SharedDataDomain.gvbm);
    AppSharedDataStore.instance.markDirty(SharedDataDomain.bgh);
    final colName = _colLabel(targetCol);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Đã lưu ${undoBackup.length} học sinh vào cột $colName (có thể hoàn tác trong menu ⋮).',
        ),
        backgroundColor: const Color(0xFF0F766E),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  bool get _canUndoLastBatch =>
      _lastBatchUndoItems.isNotEmpty &&
      _lastBatchUndoCol.isNotEmpty &&
      _lastBatchUndoClass == _selectedClass &&
      _lastBatchUndoSubject == _selectedSubject &&
      _lastBatchUndoSemester == _selectedSemester;

  Future<void> _confirmAndUndoLastBatch() async {
    final sheet = _sheet;
    if (sheet == null || !_canUndoLastBatch) {
      _toast('Không có đợt nhập điểm gần nhất để hoàn tác.');
      return;
    }
    final colName = _colLabel(_lastBatchUndoCol);
    final count = _lastBatchUndoItems.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận hoàn tác'),
        content: Text(
          'Bạn có chắc muốn khôi phục điểm cũ của $count học sinh ở cột $colName không?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFD97706),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.undo_rounded, size: 18),
            label: const Text('Hoàn tác'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final items = List<Map<String, dynamic>>.from(_lastBatchUndoItems);
    final targetCol = _lastBatchUndoCol;
    for (final b in items) {
      final rIdx = b['idx'] as int;
      final oldV = b['old'] as String;
      if (rIdx >= 0 && rIdx < sheet.rows.length) {
        _setScoreForCol(sheet.rows[rIdx], targetCol, oldV);
      }
    }
    setState(() {
      _lastBatchUndoItems = const [];
      _lastBatchUndoCol = '';
    });
    await _persistSheet();
    if (!mounted) return;
    _toast('Đã hoàn tác $count học sinh ở cột $colName.');
  }

  // ── ĐỌC ĐIỂM CHO HỌC SINH NGHE (TTS vi-VN) ──

  String _readingColumnTitle() {
    if (_selectedSemester == 'CN') {
      return _sheet?.isCommentOnly == true
          ? 'Kết quả cả năm'
          : 'Điểm TB cả năm';
    }
    if (_selectedColFilter == 'all' || _selectedColFilter == 'dtb') {
      return _sheet?.isCommentOnly == true
          ? 'Kết quả $_selectedSemester'
          : 'Điểm TB $_selectedSemester';
    }
    if (_selectedColFilter == 'nx') {
      return 'Nhận xét $_selectedSemester';
    }
    return 'Cột ${_colLabel(_selectedColFilter)}';
  }

  String _rawReadingValueForRow(GradeStudentRow row) {
    final sheet = _sheet;
    if (sheet == null) return '';
    if (_selectedSemester == 'CN') {
      final ym = _yearlyMetricsFor(row, sheet.isCommentOnly);
      if (sheet.isCommentOnly) {
        return (ym['cnRating'] as String? ?? '').trim();
      }
      final cnDtb = ym['cnDtb'] as double?;
      return cnDtb == null ? '' : cnDtb.toStringAsFixed(1);
    }
    if (_selectedColFilter == 'all' || _selectedColFilter == 'dtb') {
      final minTx = TeacherGradebookService.minTxForSubject(_selectedSubject);
      if (sheet.isCommentOnly) {
        return row.computeCommentRating(requireComplete: true, minTx: minTx);
      }
      final dtb = row.computeDtb(requireComplete: true, minTx: minTx);
      return dtb == null ? '' : dtb.toStringAsFixed(1);
    }
    return _getRowColumnValue(row, _selectedColFilter).trim();
  }

  String _scoreToSpeechVi(String rawVal, {required bool isCommentOnly}) {
    final v = rawVal.trim();
    if (_selectedColFilter == 'nx' && _selectedSemester != 'CN') {
      return v.isEmpty ? 'chưa có nhận xét' : v;
    }
    if (v.isEmpty) return 'chưa có điểm';
    final upper = v.toUpperCase();
    if (isCommentOnly || upper == 'Đ' || upper == 'D' || upper == 'CĐ' || upper == 'CD') {
      if (upper == 'Đ' || upper == 'D') return 'Đạt';
      if (upper == 'CĐ' || upper == 'CD') return 'Chưa đạt';
      return v;
    }
    final norm = v.replaceAll(',', '.');
    final numVal = double.tryParse(norm);
    if (numVal == null) return v;
    final suffix = _ttsSayWordDiem ? ' điểm' : '';
    if ((numVal - numVal.roundToDouble()).abs() < 0.001) {
      return '${numVal.round()}$suffix';
    }
    final parts = numVal.toStringAsFixed(1).split('.');
    return '${parts[0]} phẩy ${parts[1]}$suffix';
  }

  Future<void> _openReadScoresDialog() async {
    final sheet = _sheet;
    if (sheet == null || sheet.rows.isEmpty) {
      _toast('Chưa có danh sách học sinh để đọc điểm.', isError: true);
      return;
    }
    final colTitle = _readingColumnTitle();

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          int countWillRead = 0;
          for (final r in sheet.rows) {
            final v = _rawReadingValueForRow(r);
            if (!_ttsSkipEmpty || v.isNotEmpty) countWillRead++;
          }
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.volume_up_rounded,
                          color: Color(0xFF0EA5E9), size: 22),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Đọc điểm cho học sinh nghe',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0EA5E9)
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          colTitle,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF38BDF8),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Cách đọc tên học sinh:',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(child: Text('Họ và tên')),
                          selected: _ttsReadFullName,
                          onSelected: (_) {
                            setModalState(() => _ttsReadFullName = true);
                            setState(() => _ttsReadFullName = true);
                            _saveVoicePrefs();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(child: Text('Chỉ tên')),
                          selected: !_ttsReadFullName,
                          onSelected: (_) {
                            setModalState(() => _ttsReadFullName = false);
                            setState(() => _ttsReadFullName = false);
                            _saveVoicePrefs();
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Tốc độ đọc:',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      for (final sp in const [
                        ('Chậm', 0.36),
                        ('Vừa', 0.45),
                        ('Nhanh', 0.55),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: ChoiceChip(
                              label: Center(child: Text(sp.$1)),
                              selected: (_ttsSpeechRate - sp.$2).abs() < 0.03,
                              onSelected: (_) {
                                setModalState(() => _ttsSpeechRate = sp.$2);
                                setState(() => _ttsSpeechRate = sp.$2);
                                _saveVoicePrefs();
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      'Bỏ qua học sinh chưa có điểm',
                      style:
                          TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    value: _ttsSkipEmpty,
                    onChanged: (v) {
                      setModalState(() => _ttsSkipEmpty = v);
                      setState(() => _ttsSkipEmpty = v);
                      _saveVoicePrefs();
                    },
                  ),
                  if (!sheet.isCommentOnly)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text(
                        'Đọc kèm chữ "điểm"',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        _ttsSayWordDiem
                            ? 'VD: "8 phẩy 5 điểm"'
                            : 'VD: "8 phẩy 5"',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      value: _ttsSayWordDiem,
                      onChanged: (v) {
                        setModalState(() => _ttsSayWordDiem = v);
                        setState(() => _ttsSayWordDiem = v);
                        _saveVoicePrefs();
                      },
                    ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: countWillRead == 0
                          ? null
                          : () {
                              Navigator.pop(ctx);
                              _startReadingScores();
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 20),
                      label: Text(
                        countWillRead == 0
                            ? 'Không có học sinh nào có điểm ở $colTitle'
                            : 'Bắt đầu đọc ($countWillRead HS)',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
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

  Future<void> _startReadingScores() async {
    final sheet = _sheet;
    if (sheet == null || sheet.rows.isEmpty) return;

    final queue = <int>[];
    final q = OfflineCacheService.normalizeVn(_searchQuery);
    for (int i = 0; i < sheet.rows.length; i++) {
      final r = sheet.rows[i];
      if (q.isNotEmpty &&
          !OfflineCacheService.normalizeVn(r.hoTen).contains(q)) {
        continue;
      }
      final val = _rawReadingValueForRow(r);
      if (_ttsSkipEmpty && val.isEmpty) continue;
      queue.add(i);
    }
    if (queue.isEmpty) {
      _toast('Không có học sinh nào để đọc ở ${_readingColumnTitle()}.',
          isError: true);
      return;
    }

    _ttsSessionId++;
    await _tts.stop();
    setState(() {
      _ttsQueue = queue;
      _ttsQueuePos = 0;
      _ttsActive = true;
      _ttsPaused = false;
      _ttsCurrentRowIdx = queue.first;
      _ttsCurrentLabel = '';
    });
    _runReadingLoop(_ttsSessionId);
  }

  Future<void> _pauseReadingScores() async {
    if (!_ttsActive || _ttsPaused) return;
    _ttsSessionId++;
    await _tts.stop();
    if (!mounted) return;
    setState(() => _ttsPaused = true);
  }

  Future<void> _resumeReadingScores() async {
    if (!_ttsActive || !_ttsPaused) return;
    _ttsSessionId++;
    setState(() => _ttsPaused = false);
    _runReadingLoop(_ttsSessionId);
  }

  Future<void> _skipNextReadingScore() async {
    if (!_ttsActive) return;
    _ttsSessionId++;
    await _tts.stop();
    if (!mounted) return;
    if (_ttsQueuePos + 1 >= _ttsQueue.length) {
      await _stopReadingScores();
      return;
    }
    setState(() {
      _ttsQueuePos++;
      _ttsCurrentRowIdx = _ttsQueue[_ttsQueuePos];
      _ttsPaused = false;
    });
    _runReadingLoop(_ttsSessionId);
  }

  Future<void> _stopReadingScores() async {
    _ttsSessionId++;
    await _tts.stop();
    if (!mounted) return;
    setState(() {
      _ttsActive = false;
      _ttsPaused = false;
      _ttsCurrentRowIdx = null;
      _ttsCurrentLabel = '';
      _ttsQueue = [];
      _ttsQueuePos = 0;
    });
  }

  Future<void> _runReadingLoop(int sessionId) async {
    final sheet = _sheet;
    if (sheet == null) return;
    try {
      await _tts.setLanguage('vi-VN');
      await _tts.setSpeechRate(_ttsSpeechRate);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(true);
    } catch (_) {}

    while (mounted && _ttsActive && !_ttsPaused && sessionId == _ttsSessionId) {
      if (_ttsQueuePos >= _ttsQueue.length) {
        if (mounted && sessionId == _ttsSessionId) {
          setState(() {
            _ttsActive = false;
            _ttsPaused = false;
            _ttsCurrentRowIdx = null;
            _ttsCurrentLabel = '';
          });
          _toast('Đã đọc xong ${_ttsQueue.length} học sinh.');
        }
        return;
      }

      final rowIdx = _ttsQueue[_ttsQueuePos];
      if (rowIdx < 0 || rowIdx >= sheet.rows.length) {
        _ttsQueuePos++;
        continue;
      }
      final row = sheet.rows[rowIdx];
      final rawVal = _rawReadingValueForRow(row);
      final nameToSpeak =
          _ttsReadFullName ? row.hoTen.trim() : row.givenName.trim();
      final scoreSpeech =
          _scoreToSpeechVi(rawVal, isCommentOnly: sheet.isCommentOnly);
      final displayVal = rawVal.isEmpty ? '—' : rawVal;

      if (mounted && sessionId == _ttsSessionId) {
        setState(() {
          _ttsCurrentRowIdx = rowIdx;
          _ttsCurrentLabel = '$nameToSpeak — $displayVal';
        });
      }

      try {
        await _tts
            .speak('$nameToSpeak, $scoreSpeech')
            .timeout(const Duration(seconds: 12), onTimeout: () => null);
      } catch (_) {}

      if (!mounted || sessionId != _ttsSessionId || _ttsPaused || !_ttsActive) {
        return;
      }
      await Future.delayed(const Duration(milliseconds: 350));
      if (!mounted || sessionId != _ttsSessionId || _ttsPaused || !_ttsActive) {
        return;
      }
      _ttsQueuePos++;
    }
  }

  Future<int?> _showPickStudentDialog(
    List<GradeStudentRow> rows,
    List<int> indices,
    String spokenName,
    String scoreStr,
    String colName,
  ) {
    return showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Có ${indices.length} HS khớp "$spokenName"'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: indices.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (ctx, i) {
              final rIdx = indices[i];
              final r = rows[rIdx];
              final cur = _getScoreForCol(r, _aiTargetCol).trim();
              return ListTile(
                dense: true,
                title: Text(
                  r.hoTen,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  cur.isEmpty ? 'Cột $colName: chưa có điểm' : 'Cột $colName hiện tại: $cur',
                ),
                trailing: Text(
                  '→ $scoreStr',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0D9488),
                  ),
                ),
                onTap: () => Navigator.pop(ctx, rIdx),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Hủy'),
          ),
        ],
      ),
    );
  }

  Future<Map<String, dynamic>?> _showConfirmVoiceGradeDialog({
    required String studentName,
    required String colName,
    required String oldScore,
    required String initialScore,
    required String rawSpoken,
    required bool isCommentOnly,
  }) {
    final scoreCtrl = TextEditingController(text: initialScore);
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.mic_rounded, color: Color(0xFF0D9488)),
            SizedBox(width: 8),
            Text('Xác nhận nhập điểm', style: TextStyle(fontSize: 17)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              studentName,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              oldScore.isEmpty
                  ? 'Cột $colName (chưa có điểm)'
                  : 'Cột $colName (điểm cũ: $oldScore)',
              style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
            if (rawSpoken.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Nghe được: "$rawSpoken"',
                style: const TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic, color: Color(0xFF94A3B8)),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: scoreCtrl,
              keyboardType: isCommentOnly
                  ? TextInputType.text
                  : const TextInputType.numberWithOptions(decimal: true),
              autofocus: false,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              decoration: InputDecoration(
                labelText: 'Điểm nhập vào cột $colName',
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, {'retry': true}),
            child: const Text('Đọc lại'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, {
              'score': scoreCtrl.text.trim(),
              'continueNext': true,
            }),
            child: const Text('Lưu & Tiếp'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, {
              'score': scoreCtrl.text.trim(),
              'continueNext': false,
            }),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
  }

  Future<void> _refreshOfflineOcrStatus() async {
    final st = await _bg.getOfflineOcrStatus();
    if (!mounted) return;
    setState(() {
      _offlineHwReady = st['hwReady'] == true;
      _offlineHwSizeMb = (st['hwSizeMb'] as num?)?.toDouble() ?? 0.0;
    });
  }

  void _refreshClassList({bool loadFirst = false}) {
    final classSet = <String>{};
    for (final s in widget.dashboardData.students) {
      if (s.lop.trim().isNotEmpty) classSet.add(s.lop.trim());
    }
    for (final l in widget.dashboardData.lessons) {
      if (l.lop.trim().isNotEmpty) classSet.add(l.lop.trim());
    }
    final sorted = classSet.toList()
      ..sort(TeacherGradebookService.compareClassNames);
    if (sorted.isEmpty) sorted.add('6A1');
    _classes = sorted;
    final activeClasses = _displayClasses;
    if (_selectedClass.isEmpty || !activeClasses.contains(_selectedClass)) {
      _selectedClass = activeClasses.first;
    }
    if (loadFirst || _sheet == null) {
      _loadCurrentSheet();
    } else if (mounted) {
      setState(() {});
    }
  }

  List<StudentEntry> _cachedStudentsForClass(String className) {
    return widget.dashboardData.students
        .where((s) => s.lop.trim() == className.trim())
        .toList();
  }

  Future<void> _loadCurrentSheet() async {
    if (mounted) setState(() => _loading = true);
    final cached = _cachedStudentsForClass(_selectedClass);
    final sheet = await _svc.loadSheet(
      className: _selectedClass,
      subjectName: _selectedSubject,
      semester: _selectedSemester,
      cachedStudents: cached,
    );
    GradebookSheet? hk1;
    GradebookSheet? hk2;
    if (_selectedSemester == 'CN') {
      hk1 = await _svc.loadSheet(
        className: _selectedClass,
        subjectName: _selectedSubject,
        semester: 'HK1',
        cachedStudents: cached,
      );
      hk2 = await _svc.loadSheet(
        className: _selectedClass,
        subjectName: _selectedSubject,
        semester: 'HK2',
        cachedStudents: cached,
      );
      sheet.isCommentOnly = hk2.isCommentOnly || hk1.isCommentOnly || sheet.isCommentOnly;
      // Bổ sung học sinh có ở HK1/HK2 nhưng chưa có ở sổ CN (giữ đủ HS trùng tên)
      TeacherGradebookService.mergeMissingRowsForYearly(sheet, hk1, hk2);
    }
    final rule = await _svc.loadRule(_selectedSubject);
    if (!mounted) return;
    setState(() {
      _sheet = sheet;
      _hk1Sheet = hk1;
      _hk2Sheet = hk2;
      _rule = rule;
      _loading = false;
    });
    if (_initialPrefsLoaded) {
      _saveLastPosition();
    }
    if (_pendingRestoreScrollY != null || _pendingRestoreScrollX != null) {
      final targetY = _pendingRestoreScrollY;
      final targetX = _pendingRestoreScrollX;
      _pendingRestoreScrollY = null;
      _pendingRestoreScrollX = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (targetY != null && targetY > 0.0) {
          if (_tableLeftScrollCtrl.hasClients) {
            _tableLeftScrollCtrl.jumpTo(
              targetY.clamp(0.0, _tableLeftScrollCtrl.position.maxScrollExtent),
            );
          } else if (_tableRightScrollCtrl.hasClients) {
            _tableRightScrollCtrl.jumpTo(
              targetY.clamp(0.0, _tableRightScrollCtrl.position.maxScrollExtent),
            );
          }
        }
        if (targetX != null && targetX > 0.0 && _tableHorizScrollCtrl.hasClients) {
          _tableHorizScrollCtrl.jumpTo(
            targetX.clamp(0.0, _tableHorizScrollCtrl.position.maxScrollExtent),
          );
        }
      });
    }
  }

  int _occurrenceIndexInSheet(GradebookSheet? sheet, GradeStudentRow target) {
    if (sheet == null) return 0;
    final norm = target.hoTen.trim().toLowerCase();
    int occ = 0;
    for (final r in sheet.rows) {
      if (identical(r, target)) return occ;
      if (r.hoTen.trim().toLowerCase() == norm) occ++;
    }
    return 0;
  }

  /// Tính tổng hợp Cả năm theo Điều 9 & Điều 14 Thông tư 22/2021/TT-BGDĐT:
  /// - Môn nhận xét: TBHK chỉ tính khi đủ ≥minTx ĐĐGtx + ĐĐGgk + ĐĐGck; Cả năm lấy theo HK2 (nếu có điểm thi lại thì thay thế).
  /// - Môn điểm số: TBHK chỉ tính khi đủ ≥minTx ĐĐGtx + ĐĐGgk + ĐĐGck; ĐTBmcn = (ĐTBmhk1 + 2*ĐTBmhk2) / 3 làm tròn 1 chữ số thập phân.
  Map<String, dynamic> _yearlyMetricsFor(GradeStudentRow cnRow, bool isCommentOnly) {
    final minTx = TeacherGradebookService.minTxForSubject(_selectedSubject);
    final occ = _occurrenceIndexInSheet(_sheet, cnRow);
    final r1 = TeacherGradebookService.findMatchingRow(_hk1Sheet, cnRow, occurrenceIndex: occ);
    final r2 = TeacherGradebookService.findMatchingRow(_hk2Sheet, cnRow, occurrenceIndex: occ);
    final retestRaw = cnRow.diemThiLai.trim();
    if (isCommentOnly) {
      final kq1 = r1?.computeCommentRating(requireComplete: true, minTx: minTx) ?? '';
      final kq2 = r2?.computeCommentRating(requireComplete: true, minTx: minTx) ?? '';
      final retestUp = retestRaw.toUpperCase();
      final kqCn = (retestUp == 'Đ' || retestUp == 'CĐ')
          ? retestUp
          : GradeStudentRow.computeYearlyCommentRating(kq2);
      return {
        'hk1Text': kq1,
        'hk2Text': kq2,
        'cnDtb': null,
        'cnRating': kqCn,
        'cnText': kqCn,
        'thiLaiText': retestRaw,
      };
    }
    final d1 = r1?.computeDtb(requireComplete: true, minTx: minTx);
    final d2 = r2?.computeDtb(requireComplete: true, minTx: minTx);
    final dCn = GradeStudentRow.computeYearlyDtb(d1, d2);
    final retestNum = GradeStudentRow.parseScore(retestRaw);
    final effectiveDtb = retestNum != null ? GradeStudentRow.round1(retestNum) : dCn;
    return {
      'hk1Text': d1?.toStringAsFixed(1) ?? '',
      'hk2Text': d2?.toStringAsFixed(1) ?? '',
      'cnDtb': effectiveDtb,
      'cnRating': '',
      'cnText': dCn?.toStringAsFixed(1) ?? '',
      'thiLaiText': retestNum != null
          ? GradeStudentRow.round1(retestNum).toStringAsFixed(1)
          : retestRaw,
    };
  }

  /// Ép bỏ focus ô đang nhập và lưu bền trước khi chuyển tab hoặc đồng bộ vnEdu (chống mất điểm đang gõ).
  Future<void> _commitPendingEditsBeforeAction() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_activeEditRowIdx != null || _activeEditCol != null) {
      if (mounted) {
        setState(() {
          _activeEditRowIdx = null;
          _activeEditCol = null;
        });
      }
    }
    // Chờ 1 microtask để onChanged / onSubmitted của TextField đang mở kịp đẩy giá trị vào model
    await Future<void>.delayed(Duration.zero);
    if (_sheet != null) {
      await _persistSheet();
    }
  }

  Future<void> _persistSheet() async {
    final s = _sheet;
    if (s == null) return;
    await _svc.saveSheet(s);
    _sheetSyncVersion++;
    if (mounted) setState(() {});
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor:
            isError ? const Color(0xFFDC2626) : const Color(0xFF0F766E),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  // =========================================================================
  // LỚP BẢO VỆ 2 TẦNG BẮT BUỘC: XÁC NHẬN + XÁC THỰC KHÓA MÀN HÌNH
  // Áp dụng cho CẢ "Tải điểm từ vnEdu về" VÀ "Đẩy điểm & nhận xét lên vnEdu"
  // =========================================================================
  Future<bool> _confirmAndVerifyLock({
    required bool isUpload,
    required String actionTitle,
    required String detailWarning,
  }) async {
    final sheet = _sheet;
    if (sheet == null) return false;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final accent =
            isUpload ? const Color(0xFFD97706) : const Color(0xFF0284C7);
        return AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  isUpload
                      ? Icons.cloud_upload_rounded
                      : Icons.cloud_download_rounded,
                  color: accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  actionTitle,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _infoRow('Lớp / Môn:', '${sheet.className} — ${sheet.subjectName}'),
              _infoRow('Học kỳ:', sheet.semester),
              _infoRow(
                'Dữ liệu hiện có:',
                '${sheet.rows.length} học sinh (${sheet.totalFilledCells} ô đã nhập)',
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: accent.withValues(alpha: 0.3)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.lock_outline_rounded, size: 18, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$detailWarning\n\nBước tiếp theo sẽ yêu cầu xác thực khóa màn hình (vân tay / khuôn mặt / PIN) để đảm bảo an toàn.',
                        style: const TextStyle(fontSize: 12.5, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: accent),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.fingerprint_rounded, size: 18),
              label: const Text('Xác nhận & mở khóa'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return false;

    final authRes = await _bg.authenticateDeviceStrict(
      title: actionTitle,
      reason: isUpload
          ? 'Xác thực khóa màn hình để ĐẨY điểm lớp ${sheet.className} (${sheet.subjectName}) lên vnEdu'
          : 'Xác thực khóa màn hình để TẢI điểm lớp ${sheet.className} (${sheet.subjectName}) từ vnEdu',
    );

    if (authRes['ok'] == true) return true;

    if (authRes['noLockScreen'] == true) {
      if (!mounted) return false;
      final ctrl = TextEditingController();
      final fallbackOk = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.shield_outlined, color: Color(0xFFDC2626)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Máy chưa cài khóa màn hình',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Điện thoại hiện chưa đặt mật khẩu / vân tay khóa màn hình. Để an toàn, hãy đặt khóa màn hình hoặc gõ chính xác "XAC NHAN" bên dưới để tiếp tục.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Gõ XAC NHAN để tiếp tục',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                _bg.openSecuritySettings();
                Navigator.pop(ctx, false);
              },
              child: const Text('Cài khóa màn hình'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () {
                final ok = ctrl.text.trim().toUpperCase() == 'XAC NHAN';
                Navigator.pop(ctx, ok);
              },
              child: const Text('Tiếp tục'),
            ),
          ],
        ),
      );
      if (fallbackOk == true) return true;
      _toast('Đã hủy — chưa hoàn tất xác thực bảo mật.', isError: true);
      return false;
    }

    _toast('Đã hủy — xác thực khóa màn hình không thành công.', isError: true);
    return false;
  }

  Widget _infoRow(String label, String val) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
            ),
          ),
          Expanded(
            child: Text(
              val,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // ĐỒNG BỘ VNEDU (TẢI VỀ & ĐẨY LÊN — BẮT BUỘC XÁC NHẬN + KHÓA MÀN HÌNH)
  // =========================================================================
  Future<void> _handleDownloadFromVnEdu() async {
    if (_syncing || _sheet == null) return;
    await _commitPendingEditsBeforeAction();
    final okGate = await _confirmAndVerifyLock(
      isUpload: false,
      actionTitle: 'Tải điểm từ vnEdu về',
      detailWarning:
          'Điểm đang mở trên trang Nhập điểm của tab vnEdu sẽ được tải về và cập nhật vào sổ điểm tạm trên máy.',
    );
    if (!okGate) return;

    setState(() => _syncing = true);
    try {
      final res = await widget.onBridgeCall('MOBILE_SODIEM_GV_FETCH', {
        'className': _sheet!.className,
        'subjectName': _sheet!.subjectName,
        'semester': _sheet!.semester,
      });
      if (res['ok'] != true) {
        final err = (res['error'] ?? 'Không tải được bảng điểm từ vnEdu.').toString();
        if (res['needOpenPage'] == true && mounted) {
          await _showNeedOpenVnEduDialog(err);
        } else {
          _toast(err, isError: true);
        }
        return;
      }
      final list = res['students'];
      if (list is List && list.isNotEmpty) {
        // Giữ nguyên thứ tự xuất hiện để không ghi đè ngày sinh / ghi chú khi lớp có HS trùng tên
        final cachedDobByLow = <String, List<String>>{};
        final cachedDobByNorm = <String, List<String>>{};
        for (final s in _cachedStudentsForClass(_selectedClass)) {
          final dob = GradeStudentRow.formatDob(s.ngaySinh);
          final low = s.hoTen.trim().toLowerCase();
          final norm = OfflineCacheService.normalizeVn(s.hoTen).trim();
          if (low.isNotEmpty) {
            cachedDobByLow.putIfAbsent(low, () => <String>[]).add(dob);
          }
          if (norm.isNotEmpty) {
            cachedDobByNorm.putIfAbsent(norm, () => <String>[]).add(dob);
          }
        }
        final oldRowsByLow = <String, List<GradeStudentRow>>{};
        for (final r in _sheet!.rows) {
          final low = r.hoTen.trim().toLowerCase();
          if (low.isNotEmpty) {
            oldRowsByLow.putIfAbsent(low, () => <GradeStudentRow>[]).add(r);
          }
        }
        final occByLow = <String, int>{};
        final occByNorm = <String, int>{};
        final usedOldRows = <GradeStudentRow>{};
        final newRows = <GradeStudentRow>[];
        for (final item in list) {
          if (item is Map) {
            final name = (item['hoTen'] ?? '').toString().trim();
            if (name.isEmpty) continue;
            final low = name.toLowerCase();
            final norm = OfflineCacheService.normalizeVn(name).trim();
            final occLow = occByLow[low] ?? 0;
            occByLow[low] = occLow + 1;
            final occNorm = occByNorm[norm] ?? 0;
            occByNorm[norm] = occNorm + 1;

            final txRaw = item['tx'] is List
                ? (item['tx'] as List).map((e) => (e ?? '').toString()).toList()
                : <String>['', '', '', ''];
            final rawDob = GradeStudentRow.formatDob((item['ngaySinh'] ?? '').toString());

            // Tìm dòng cũ khớp nhất (ưu tiên trùng cả họ tên + ngày sinh, sau đó theo thứ tự)
            GradeStudentRow? matchedOld;
            final candidates = oldRowsByLow[low] ?? const <GradeStudentRow>[];
            if (rawDob.isNotEmpty) {
              for (final c in candidates) {
                if (!usedOldRows.contains(c) &&
                    GradeStudentRow.formatDob(c.ngaySinh) == rawDob) {
                  matchedOld = c;
                  break;
                }
              }
            }
            if (matchedOld == null && occLow < candidates.length && !usedOldRows.contains(candidates[occLow])) {
              matchedOld = candidates[occLow];
            }
            if (matchedOld == null) {
              for (final c in candidates) {
                if (!usedOldRows.contains(c)) {
                  matchedOld = c;
                  break;
                }
              }
            }
            if (matchedOld != null) usedOldRows.add(matchedOld);

            String pickList(List<String>? l, int idx) =>
                (l != null && idx < l.length && l[idx].isNotEmpty) ? l[idx] : '';
            final cachedDob = pickList(cachedDobByLow[low], occLow).isNotEmpty
                ? pickList(cachedDobByLow[low], occLow)
                : pickList(cachedDobByNorm[norm], occNorm);
            final resolvedDob = rawDob.isNotEmpty
                ? rawDob
                : (cachedDob.isNotEmpty
                    ? cachedDob
                    : (matchedOld?.ngaySinh.trim() ?? ''));
            newRows.add(GradeStudentRow(
              hoTen: name,
              ngaySinh: resolvedDob,
              tx: txRaw,
              gk: (item['gk'] ?? '').toString(),
              ck: (item['ck'] ?? '').toString(),
              diemThiLai: (item['diemThiLai'] ?? '').toString(),
              nhanXet: (item['nhanXet'] ?? '').toString(),
              ghiChuTam: matchedOld?.ghiChuTam ?? '',
              aiDetail: matchedOld?.aiDetail ?? '',
            ));
          }
        }
        _sheet!.rows = newRows;
        _sheet!.lastSyncedAt = 'Tải về thành công (${newRows.length} HS)';
        await _persistSheet();
        _toast('Đã tải thành công bảng điểm ${newRows.length} học sinh từ vnEdu!');
      } else {
        _toast('Bảng điểm vnEdu không có dữ liệu học sinh.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _handleUploadToVnEdu() async {
    if (_syncing || _sheet == null) return;
    await _commitPendingEditsBeforeAction();
    if (_sheet!.totalFilledCells == 0) {
      _toast('Sổ điểm hiện chưa có điểm hoặc nhận xét nào để đẩy lên.', isError: true);
      return;
    }

    final okGate = await _confirmAndVerifyLock(
      isUpload: true,
      actionTitle: 'Đẩy điểm & nhận xét lên vnEdu',
      detailWarning:
          'Các ô điểm và nhận xét đã nhập sẽ được điền trực tiếp vào trang Nhập điểm đang mở trên tab vnEdu.',
    );
    if (!okGate) return;

    setState(() => _syncing = true);
    try {
      final res = await widget.onBridgeCall('MOBILE_SODIEM_GV_UPLOAD', {
        'className': _sheet!.className,
        'subjectName': _sheet!.subjectName,
        'semester': _sheet!.semester,
        'autoSave': false,
        'students': _sheet!.rows.map((r) => r.toJson()).toList(),
      });
      if (res['ok'] != true) {
        final err = (res['error'] ?? 'Không đẩy được điểm lên vnEdu.').toString();
        if (res['needOpenPage'] == true && mounted) {
          await _showNeedOpenVnEduDialog(err);
        } else {
          _toast(err, isError: true);
        }
        return;
      }
      final matched = (res['matchedCount'] as num?)?.toInt() ?? 0;
      final cells = (res['updatedCells'] as num?)?.toInt() ?? 0;
      _sheet!.lastSyncedAt = 'Đã điền $cells ô ($matched HS) lên vnEdu';
      await _persistSheet();
      _toast('Đã điền $cells ô điểm/nhận xét cho $matched HS lên tab vnEdu! Hãy sang tab vnEdu kiểm tra và bấm Lưu.');
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _showNeedOpenVnEduDialog(String msg) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mở trang Nhập điểm trên vnEdu',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        content: Text(msg, style: const TextStyle(fontSize: 13.5)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              widget.onOpenVnEduWeb();
            },
            icon: const Icon(Icons.open_in_browser_rounded, size: 18),
            label: const Text('Mở tab vnEdu'),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // TỰ ĐỘNG NHẬN XÉT THEO KHOẢNG ĐIỂM & SỬA MẪU THEO MÔN
  // =========================================================================
  Future<void> _applyAutoComments() async {
    final sheet = _sheet;
    final rule = _rule;
    if (sheet == null || rule == null) return;

    final mode = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Tự động nhận xét — ${sheet.subjectName}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        content: const Text(
          'Hệ thống sẽ tự chọn mẫu nhận xét theo khoảng ĐTBmhk (hoặc Đ/CĐ) và xoay vòng các câu cách nhau bởi dấu chấm phẩy (;) để không bị trùng lặp.',
          style: TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, 'empty_only'),
            child: const Text('Chỉ điền ô trống'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'all'),
            child: const Text('Ghi đè tất cả'),
          ),
        ],
      ),
    );
    if (mode == null) return;

    int updated = 0;
    final isYearly = _selectedSemester == 'CN';
    for (int i = 0; i < sheet.rows.length; i++) {
      final row = sheet.rows[i];
      if (mode == 'empty_only' && row.nhanXet.trim().isNotEmpty) continue;
      double? overrideDtb;
      String? overrideRating;
      if (isYearly) {
        final ym = _yearlyMetricsFor(row, sheet.isCommentOnly);
        overrideDtb = ym['cnDtb'] as double?;
        overrideRating = ym['cnRating'] as String?;
      }
      final comment = _svc.generateCommentForRow(
        row: row,
        rule: rule,
        isCommentOnly: sheet.isCommentOnly,
        rowIndex: i,
        overrideDtb: overrideDtb,
        overrideRating: overrideRating,
      );
      if (comment.isNotEmpty) {
        row.nhanXet = comment;
        updated++;
      }
    }
    await _persistSheet();
    _toast(updated > 0
        ? 'Đã tạo nhận xét tự động cho $updated học sinh!'
        : 'Chưa có học sinh nào đủ điểm để tạo nhận xét.');
  }

  Future<void> _openCommentRuleEditor() async {
    final rule = _rule;
    if (rule == null) return;
    final cXs = TextEditingController(text: rule.xuatSac);
    final cKha = TextEditingController(text: rule.kha);
    final cDat = TextEditingController(text: rule.dat);
    final cCd = TextEditingController(text: rule.chuaDat);
    final cMonDat = TextEditingController(text: rule.monDat);
    final cMonCd = TextEditingController(text: rule.monChuaDat);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Mẫu nhận xét theo khoảng điểm ($_selectedSubject)',
                      style: const TextStyle(
                          fontSize: 15.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      final def = TeacherGradebookService.defaultRuleForSubject(
                          _selectedSubject);
                      cXs.text = def.xuatSac;
                      cKha.text = def.kha;
                      cDat.text = def.dat;
                      cCd.text = def.chuaDat;
                      cMonDat.text = def.monDat;
                      cMonCd.text = def.monChuaDat;
                    },
                    child: const Text('Mặc định'),
                  ),
                ],
              ),
              const Text(
                'Ngăn cách nhiều câu bằng dấu chấm phẩy (;) để xoay vòng tự nhiên. Hỗ trợ biến {ten} và {dtb}.',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 10),
              _ruleField('Mức Tốt — TT 22/2021 (8.0 – 10)', cXs),
              _ruleField('Mức Khá — TT 22/2021 (6.5 – 7.9)', cKha),
              _ruleField('Mức Đạt — TT 22/2021 (5.0 – 6.4)', cDat),
              _ruleField('Mức Chưa đạt — TT 22/2021 (< 5.0)', cCd),
              _ruleField('Môn nhận xét — Đạt (Đ)', cMonDat),
              _ruleField('Môn nhận xét — Chưa đạt (CĐ)', cMonCd),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () async {
                    final newRule = SubjectCommentRule(
                      xuatSac: cXs.text.trim(),
                      kha: cKha.text.trim(),
                      dat: cDat.text.trim(),
                      chuaDat: cCd.text.trim(),
                      monDat: cMonDat.text.trim(),
                      monChuaDat: cMonCd.text.trim(),
                    );
                    await _svc.saveRule(_selectedSubject, newRule);
                    if (mounted) setState(() => _rule = newRule);
                    if (ctx.mounted) Navigator.pop(ctx);
                    _toast('Đã lưu bộ mẫu nhận xét môn $_selectedSubject!');
                  },
                  icon: const Icon(Icons.save_rounded, size: 18),
                  label: const Text('Lưu mẫu nhận xét'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ruleField(String label, TextEditingController ctrl) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: ctrl,
        maxLines: 2,
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }

  // =========================================================================
  // QUẢN LÝ ĐÁP ÁN, BIỂU ĐIỂM & AI OFFLINE (KHÔNG CẦN API ONLINE)
  // =========================================================================
  Future<void> _openOfflineRubricManager() async {
    final sheet = _sheet;
    if (sheet == null) return;
    await _refreshOfflineOcrStatus();
    if (!mounted) return;

    final rubricCtrl = TextEditingController(text: sheet.rubricText);
    final omrKeyCtrl = TextEditingController(text: sheet.omrAnswerKey);
    int omrCount = sheet.omrQuestionCount;
    String targetCol = _aiTargetCol;
    bool hwReady = _offlineHwReady;
    double hwSizeMb = _offlineHwSizeMb;
    bool downloading = _downloadingOcr;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.offline_bolt_rounded, color: Color(0xFF7C3AED)),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'AI Chấm bài 100% Offline & Đáp án',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                // Trạng thái bộ AI chữ viết tay Việt Offline
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: hwReady
                        ? const Color(0xFFECFDF5)
                        : const Color(0xFFF5F3FF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: hwReady
                          ? const Color(0xFF10B981)
                          : const Color(0xFF8B5CF6),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            hwReady
                                ? Icons.check_circle_rounded
                                : Icons.download_for_offline_rounded,
                            size: 18,
                            color: hwReady
                                ? const Color(0xFF059669)
                                : const Color(0xFF6D28D9),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              hwReady
                                  ? 'AI Chữ viết tay Việt Offline đã sẵn sàng (${hwSizeMb.toStringAsFixed(1)} MB)'
                                  : 'AI Chữ viết tay Việt Offline (VietOCR Vi — CER 5.1%)',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        hwReady
                            ? 'Chạy trực tiếp trên máy (PP-OCRv5 Det + VietOCR Handwriting ONNX). Không cần mạng, không cần API Key.'
                            : 'Tải 1 lần duy nhất (~73 MB) để nhận diện chữ viết tay tiếng Việt 100% offline. Chấm trắc nghiệm OMR chạy sẵn không cần tải.',
                        style: const TextStyle(
                            fontSize: 11.5, color: Color(0xFF475569)),
                      ),
                      const SizedBox(height: 8),
                      if (downloading)
                        const Row(
                          children: [
                            SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2)),
                            SizedBox(width: 8),
                            Text('Đang tải mô hình VietOCR Vi (~73 MB)...',
                                style: TextStyle(fontSize: 12)),
                          ],
                        )
                      else if (!hwReady)
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF7C3AED),
                            ),
                            onPressed: () async {
                              setModalState(() => downloading = true);
                              _downloadingOcr = true;
                              final r = await _bg.downloadOfflineOcrModels();
                              _downloadingOcr = false;
                              await _refreshOfflineOcrStatus();
                              setModalState(() {
                                downloading = false;
                                hwReady = _offlineHwReady;
                                hwSizeMb = _offlineHwSizeMb;
                              });
                              if (r['ok'] == true) {
                                _toast('Đã tải xong AI chữ viết tay Việt Offline!');
                              } else {
                                _toast(
                                  (r['error'] ?? 'Lỗi tải mô hình Offline.')
                                      .toString(),
                                  isError: true,
                                );
                              }
                            },
                            icon: const Icon(Icons.download_rounded, size: 17),
                            label: const Text('Tải mô hình chữ viết tay Offline (73 MB)'),
                          ),
                        )
                      else
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () async {
                              await _bg.deleteOfflineOcrModels();
                              await _refreshOfflineOcrStatus();
                              setModalState(() {
                                hwReady = _offlineHwReady;
                                hwSizeMb = _offlineHwSizeMb;
                              });
                              _toast('Đã xóa tệp mô hình chữ viết tay để giải phóng bộ nhớ.');
                            },
                            icon: const Icon(Icons.delete_outline_rounded,
                                size: 16, color: Color(0xFFDC2626)),
                            label: const Text('Xóa để giải phóng 73 MB',
                                style: TextStyle(
                                    fontSize: 12, color: Color(0xFFDC2626))),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text('Cột điểm lưu vào:',
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _editableColKeys.contains(targetCol)
                            ? targetCol
                            : 'tx1',
                        isDense: true,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          contentPadding:
                              EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        ),
                        items: [
                          for (int t = 1; t <= _effectiveTxCount; t++)
                            DropdownMenuItem(value: 'tx$t', child: Text('ĐĐGtx $t')),
                          const DropdownMenuItem(value: 'gk', child: Text('ĐĐGgk (×2)')),
                          const DropdownMenuItem(value: 'ck', child: Text('ĐĐGck (×3)')),
                        ],
                        onChanged: (v) {
                          if (v != null) setModalState(() => targetCol = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Phần 1: Biểu điểm Tự luận (chữ viết tay)
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '1. Biểu điểm Tự luận (Chấm chữ viết tay Offline)',
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final picked = await _bg.pickRubricFile();
                        if (picked != null &&
                            picked['ok'] == true &&
                            (picked['text'] ?? '').toString().isNotEmpty) {
                          setModalState(() =>
                              rubricCtrl.text = picked['text'].toString());
                        } else if (picked != null && picked['ok'] != true) {
                          _toast(
                              (picked['error'] ?? 'Chọn tệp .txt/.md/.csv')
                                  .toString(),
                              isError: true);
                        }
                      },
                      icon: const Icon(Icons.upload_file_rounded, size: 16),
                      label: const Text('Nạp file TXT'),
                    ),
                  ],
                ),
                TextField(
                  controller: rubricCtrl,
                  maxLines: 4,
                  style: const TextStyle(fontSize: 12.5),
                  decoration: const InputDecoration(
                    hintText:
                        'Mỗi câu 1 dòng, VD:\nCâu 1 (3đ): tập hợp, máy tính, kết nối\nCâu 2 (3đ): =SUM(A1:A5)\nCâu 3 (4đ): bàn phím, chuột, đầu vào',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                // Phần 2: Đáp án Trắc nghiệm OMR
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '2. Đáp án Trắc nghiệm OMR (Chấm tức thì < 0.5s)',
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        try {
                          await _svc.exportPrintableOmrSheetAndShare(
                            numQuestions: omrCount,
                            className: sheet.className,
                            subjectName: sheet.subjectName,
                          );
                        } catch (e) {
                          _toast('Lỗi xuất phiếu OMR: $e', isError: true);
                        }
                      },
                      icon: const Icon(Icons.print_rounded, size: 16),
                      label: const Text('In phiếu mẫu'),
                    ),
                  ],
                ),
                Row(
                  children: [
                    ChoiceChip(
                      label: const Text('20 câu'),
                      selected: omrCount == 20,
                      onSelected: (_) => setModalState(() => omrCount = 20),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('40 câu'),
                      selected: omrCount == 40,
                      onSelected: (_) => setModalState(() => omrCount = 40),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: omrKeyCtrl,
                  maxLines: 2,
                  textCapitalization: TextCapitalization.characters,
                  style: const TextStyle(fontSize: 12.5),
                  decoration: const InputDecoration(
                    hintText: 'Nhập chuỗi đáp án VD: ABCDABCD... hoặc 1A 2B 3C 4D...',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      sheet.rubricText = rubricCtrl.text.trim();
                      sheet.omrAnswerKey = omrKeyCtrl.text.trim().toUpperCase();
                      sheet.omrQuestionCount = omrCount;
                      _aiTargetCol = targetCol;
                      await _persistSheet();
                      if (ctx.mounted) Navigator.pop(ctx);
                      _toast('Đã lưu Đáp án & cấu hình chấm Offline!');
                    },
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Lưu cấu hình chấm Offline'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // CHẤM BÀI 100% OFFLINE: TỰ LUẬN NHIỀU TRANG (1–6 TRANG) HOẶC OMR TRẮC NGHIỆM
  // =========================================================================
  Future<void> _startOfflineGradingForStudent(int index) async {
    final sheet = _sheet;
    if (sheet == null || index < 0 || index >= sheet.rows.length) return;
    final row = sheet.rows[index];

    final mode = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Chấm bài Offline: ${row.hoTen}',
                style:
                    const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Lưu vào cột ${_colLabel(_aiTargetCol)} • Không dùng API online',
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFEDE9FE),
                  child: Icon(Icons.edit_note_rounded, color: Color(0xFF6D28D9)),
                ),
                title: const Text('Chấm Tự luận chữ viết tay Offline (1–6 trang)'),
                subtitle: Text(_offlineHwReady
                    ? 'AI VietOCR Vi đã sẵn sàng — chụp nhiều mặt giấy rồi chấm gộp'
                    : 'Chưa tải mô hình chữ viết tay (~73 MB) — bấm để tải 1 lần'),
                onTap: () => Navigator.pop(ctx, 'handwriting'),
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFD1FAE5),
                  child: Icon(Icons.grid_on_rounded, color: Color(0xFF047857)),
                ),
                title: Text(
                    'Chấm Phiếu Trắc nghiệm Offline OMR (${sheet.omrQuestionCount} câu)'),
                subtitle: const Text(
                    'Quét phiếu tô 4 góc đen siêu nhanh < 0.5 giây, chính xác 99%+'),
                onTap: () => Navigator.pop(ctx, 'omr'),
              ),
            ],
          ),
        ),
      ),
    );

    if (mode == 'handwriting') {
      await _openMultiPageHandwritingCapture(index);
    } else if (mode == 'omr') {
      await _gradeOmrForStudent(index);
    }
  }

  /// Chụp / chọn 1–6 trang bài làm tự luận rồi chạy OCR chữ viết tay Việt 100% Offline
  Future<void> _openMultiPageHandwritingCapture(int index) async {
    final sheet = _sheet;
    if (sheet == null || index < 0 || index >= sheet.rows.length) return;
    final row = sheet.rows[index];

    if (!_offlineHwReady) {
      _toast('Vui lòng tải mô hình chữ viết tay Việt Offline (~73 MB) trước.',
          isError: true);
      await _openOfflineRubricManager();
      return;
    }

    final pagesB64 = <String>[];
    final pagesBytes = <Uint8List>[];

    final shouldGrade = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> addPage(String source) async {
            if (pagesB64.length >= 6) {
              _toast('Tối đa 6 trang mỗi bài làm.', isError: true);
              return;
            }
            final img = await _bg.pickExamImage(source: source);
            if (img == null ||
                img['ok'] != true ||
                (img['base64'] ?? '').toString().isEmpty) {
              return;
            }
            final b64 = img['base64'].toString();
            setModalState(() {
              pagesB64.add(b64);
              pagesBytes.add(base64Decode(b64));
            });
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Chụp bài làm: ${row.hoTen} (${pagesB64.length}/6 trang)',
                    style: const TextStyle(
                        fontSize: 15.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Bài nhiều tờ chỉ cần lật trang rồi bấm "+ Chụp trang" để thêm Trang 2, Trang 3... AI sẽ đọc liền mạch tất cả các trang.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 12),
                  if (pagesBytes.isNotEmpty)
                    SizedBox(
                      height: 108,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: pagesBytes.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, i) => Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.memory(
                                pagesBytes[i],
                                width: 82,
                                height: 108,
                                fit: BoxFit.cover,
                              ),
                            ),
                            Positioned(
                              left: 4,
                              bottom: 4,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.black87,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'T${i + 1}',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                            Positioned(
                              right: 2,
                              top: 2,
                              child: InkWell(
                                onTap: () => setModalState(() {
                                  pagesB64.removeAt(i);
                                  pagesBytes.removeAt(i);
                                }),
                                child: const CircleAvatar(
                                  radius: 11,
                                  backgroundColor: Color(0xFFDC2626),
                                  child: Icon(Icons.close,
                                      size: 14, color: Colors.white),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (pagesBytes.isNotEmpty) const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => addPage('camera'),
                          icon: const Icon(Icons.camera_alt_rounded, size: 18),
                          label: Text(pagesB64.isEmpty
                              ? 'Chụp Trang 1'
                              : '+ Chụp Trang ${pagesB64.length + 1}'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => addPage('gallery'),
                          icon:
                              const Icon(Icons.photo_library_rounded, size: 18),
                          label: const Text('Thư viện'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF7C3AED)),
                      onPressed: pagesB64.isEmpty
                          ? null
                          : () => Navigator.pop(ctx, true),
                      icon: const Icon(Icons.offline_bolt_rounded, size: 18),
                      label: Text(
                          'Đọc & Chấm Offline (${pagesB64.length} trang)'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (shouldGrade != true || pagesB64.isEmpty || !mounted) return;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                'AI Offline đang đọc chữ viết tay (${pagesB64.length} trang) và so khớp biểu điểm...',
                style: const TextStyle(fontSize: 13.5),
              ),
            ),
          ],
        ),
      ),
    );

    final ocrRes = await _bg.runOfflineHandwritingOcr(pagesB64);
    if (mounted) Navigator.of(context, rootNavigator: true).pop();

    if (ocrRes['ok'] != true) {
      _toast(
        (ocrRes['error'] ?? 'Không nhận diện được chữ viết tay Offline.')
            .toString(),
        isError: true,
      );
      return;
    }

    final fullText = (ocrRes['fullText'] ?? '').toString();
    final avgConf = (ocrRes['avgConfidence'] as num?)?.toDouble() ?? 0.0;
    final elapsedMs = (ocrRes['elapsedMs'] as num?)?.toInt() ?? 0;

    final graded = _svc.gradeOcrTextOffline(
      ocrText: fullText,
      rubricText: sheet.rubricText,
      avgConfidence: avgConf,
      elapsedMs: elapsedMs,
    );

    if (!mounted) return;
    final nextStudent = await _showGradingResultSheet(index, row, graded);
    if (nextStudent == true && index + 1 < sheet.rows.length && mounted) {
      await _openMultiPageHandwritingCapture(index + 1);
    }
  }

  /// Chấm phiếu trắc nghiệm OMR 100% Offline
  Future<void> _gradeOmrForStudent(int index) async {
    final sheet = _sheet;
    if (sheet == null || index < 0 || index >= sheet.rows.length) return;
    final row = sheet.rows[index];

    if (sheet.omrAnswerKey.trim().isEmpty) {
      _toast('Vui lòng nhập Đáp án Trắc nghiệm OMR trong mục Đáp án & AI Offline trước.',
          isError: true);
      await _openOfflineRubricManager();
      return;
    }

    final source = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Quét phiếu OMR (${sheet.omrQuestionCount} câu): ${row.hoTen}',
                  style: const TextStyle(
                      fontSize: 15.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.camera_alt_rounded,
                    color: Color(0xFF047857)),
                title: const Text('Chụp phiếu trắc nghiệm'),
                subtitle: const Text('Chụp thẳng, thấy rõ 4 ô vuông đen ở 4 góc'),
                onTap: () => Navigator.pop(ctx, 'camera'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_rounded,
                    color: Color(0xFF0284C7)),
                title: const Text('Chọn ảnh phiếu từ thư viện'),
                onTap: () => Navigator.pop(ctx, 'gallery'),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null) return;

    final img = await _bg.pickExamImage(source: source);
    if (img == null ||
        img['ok'] != true ||
        (img['base64'] ?? '').toString().isEmpty) {
      return;
    }

    final omrRes = await _bg.runOfflineOmrScan(
      imageBase64: img['base64'].toString(),
      numQuestions: sheet.omrQuestionCount,
    );
    if (omrRes['ok'] != true) {
      _toast((omrRes['error'] ?? 'Không quét được phiếu OMR.').toString(),
          isError: true);
      return;
    }

    final detected = (omrRes['answers'] is List)
        ? (omrRes['answers'] as List).map((e) => (e ?? '').toString()).toList()
        : <String>[];
    final lowConf = (omrRes['lowConfQuestions'] is List)
        ? (omrRes['lowConfQuestions'] as List)
            .map((e) => (e as num?)?.toInt() ?? 0)
            .where((e) => e > 0)
            .toList()
        : <int>[];
    final elapsedMs = (omrRes['elapsedMs'] as num?)?.toInt() ?? 0;

    final graded = _svc.gradeOmrOffline(
      detectedAnswers: detected,
      answerKeyRaw: sheet.omrAnswerKey,
      numQuestions: sheet.omrQuestionCount,
      lowConfQuestions: lowConf,
      elapsedMs: elapsedMs,
    );

    if (!mounted) return;
    final nextStudent = await _showGradingResultSheet(index, row, graded);
    if (nextStudent == true && index + 1 < sheet.rows.length && mounted) {
      await _gradeOmrForStudent(index + 1);
    }
  }

  /// Trả về true nếu GV bấm "Lưu & Chấm em tiếp theo"
  Future<bool?> _showGradingResultSheet(
    int studentIndex,
    GradeStudentRow row,
    AiGradingResult res,
  ) async {
    final sheet = _sheet;
    final hasNext = sheet != null && studentIndex + 1 < sheet.rows.length;
    final scoreCtrl = TextEditingController(
      text: res.totalScore != null ? _formatCleanNum(res.totalScore!) : '',
    );
    final nxCtrl = TextEditingController(text: res.nhanXetNgan);
    String targetCol = _aiTargetCol;
    bool overwriteNx = true;
    bool showOcrText = false;

    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.offline_bolt_rounded,
                        color: Color(0xFF7C3AED)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Kết quả: ${row.hoTen}',
                            style: const TextStyle(
                                fontSize: 15.5, fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '${res.modelUsed} • Độ tin cậy ${(res.avgConfidence * 100).round()}%',
                            style: const TextStyle(
                                fontSize: 11.5, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEDE9FE),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${res.totalScore != null ? _formatCleanNum(res.totalScore!) : '?'} / ${_formatCleanNum(res.maxScore)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF5B21B6),
                        ),
                      ),
                    ),
                  ],
                ),
                if (res.loiSaiChinh.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      res.loiSaiChinh,
                      style: const TextStyle(
                          fontSize: 12.5, color: Color(0xFF92400E)),
                    ),
                  ),
                ],
                if (res.recognizedText.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: () =>
                        setModalState(() => showOcrText = !showOcrText),
                    child: Row(
                      children: [
                        Icon(
                          showOcrText
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 18,
                          color: const Color(0xFF0284C7),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          showOcrText
                              ? 'Ẩn nội dung chữ viết tay AI đã đọc'
                              : 'Xem toàn bộ chữ viết tay AI đã đọc',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0284C7),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (showOcrText)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFCBD5E1)),
                      ),
                      child: SelectableText(
                        res.recognizedText,
                        style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF0F172A),
                            height: 1.4),
                      ),
                    ),
                ],
                if (res.questions.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text('Chi tiết từng câu:',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 190),
                    child: ListView.builder(
                        cacheExtent: 420,
                      shrinkWrap: true,
                      itemCount: res.questions.length,
                      itemBuilder: (_, qi) {
                        final q = res.questions[qi];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 5),
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            border:
                                Border.all(color: const Color(0xFFE2E8F0)),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE0F2FE),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '${q.cau}: ${q.diemDat}/${q.diemToiDa}',
                                  style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF0369A1)),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(q.nhanXet,
                                    style: const TextStyle(fontSize: 12)),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: scoreCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Điểm chốt (có thể sửa)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _editableColKeys.contains(targetCol)
                            ? targetCol
                            : 'tx1',
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'Lưu vào cột',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (int t = 1; t <= _effectiveTxCount; t++)
                            DropdownMenuItem(value: 'tx$t', child: Text('ĐĐGtx $t')),
                          const DropdownMenuItem(value: 'gk', child: Text('ĐĐGgk')),
                          const DropdownMenuItem(value: 'ck', child: Text('ĐĐGck')),
                        ],
                        onChanged: (v) {
                          if (v != null) setModalState(() => targetCol = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: nxCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Nhận xét gợi ý',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: overwriteNx,
                  onChanged: (v) =>
                      setModalState(() => overwriteNx = v == true),
                  title: const Text('Điền kèm nhận xét vào sổ điểm',
                      style: TextStyle(fontSize: 13)),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final val =
                              scoreCtrl.text.trim().replaceAll(',', '.');
                          _setRowColumnValue(row, targetCol, val);
                          if (overwriteNx && nxCtrl.text.trim().isNotEmpty) {
                            row.nhanXet = nxCtrl.text.trim();
                          }
                          row.aiDetail =
                              '${res.modelUsed}: $val đ — ${res.loiSaiChinh}';
                          _aiTargetCol = targetCol;
                          await _persistSheet();
                          if (ctx.mounted) Navigator.pop(ctx, false);
                          _toast(
                              'Đã lưu $val đ vào ${_colLabel(targetCol)} cho ${row.hoTen}!');
                        },
                        icon: const Icon(Icons.save_alt_rounded, size: 17),
                        label: const Text('Lưu điểm'),
                      ),
                    ),
                    if (hasNext) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () async {
                            final val =
                                scoreCtrl.text.trim().replaceAll(',', '.');
                            _setRowColumnValue(row, targetCol, val);
                            if (overwriteNx && nxCtrl.text.trim().isNotEmpty) {
                              row.nhanXet = nxCtrl.text.trim();
                            }
                            row.aiDetail =
                                '${res.modelUsed}: $val đ — ${res.loiSaiChinh}';
                            _aiTargetCol = targetCol;
                            await _persistSheet();
                            if (ctx.mounted) Navigator.pop(ctx, true);
                          },
                          icon:
                              const Icon(Icons.skip_next_rounded, size: 18),
                          label: const Text('Lưu & Em tiếp'),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _setRowColumnValue(GradeStudentRow row, String col, String val) {
    while (row.tx.length < GradeStudentRow.maxTxCols) {
      row.tx.add('');
    }
    final txIdx = _parseTxIndex(col);
    if (txIdx != null) {
      row.tx[txIdx] = val;
      return;
    }
    switch (col) {
      case 'gk':
        row.gk = val;
        break;
      case 'ck':
        row.ck = val;
        break;
    }
  }

  String _getRowColumnValue(GradeStudentRow row, String col) {
    final txIdx = _parseTxIndex(col);
    if (txIdx != null) {
      return txIdx < row.tx.length ? row.tx[txIdx] : '';
    }
    switch (col) {
      case 'gk':
        return row.gk;
      case 'ck':
        return row.ck;
      default:
        return '';
    }
  }

  String _formatCleanNum(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  }

  // =========================================================================
  // SỬA ĐIỂM NHANH TỪNG HỌC SINH (BÀN PHÍM CHẠM NHANH)
  // =========================================================================
  Future<void> _openQuickGradeEditor(int index, {String? initialCol}) async {
    final sheet = _sheet;
    if (sheet == null || index < 0 || index >= sheet.rows.length) return;
    if (_selectedSemester == 'CN') {
      await _openSemesterCommentEditor(index);
      return;
    }
    final row = sheet.rows[index];

    String activeCol = initialCol ??
        (_editableColKeys.contains(_selectedColFilter)
            ? _selectedColFilter
            : 'tx1');
    if (!_editableColKeys.contains(activeCol)) {
      activeCol = 'tx1';
    }
    HapticFeedback.selectionClick();
    if (mounted) {
      setState(() {
        _activeEditRowIdx = index;
        _activeEditCol = activeCol;
      });
    }
    final initVal = _getRowColumnValue(row, activeCol);
    final valCtrl = TextEditingController(text: initVal)
      ..selection = TextSelection(baseOffset: 0, extentOffset: initVal.length);
    final valFocus = FocusNode();
    const commentPresets = ['Đ', 'CĐ'];

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (valFocus.canRequestFocus && !valFocus.hasFocus) {
            valFocus.requestFocus();
          }
        });
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            void selectCol(String col) {
              final nextVal = _getRowColumnValue(row, col);
              setModalState(() {
                activeCol = col;
                valCtrl.text = nextVal;
                valCtrl.selection =
                    TextSelection(baseOffset: 0, extentOffset: nextVal.length);
              });
              if (mounted) setState(() => _activeEditCol = col);
              valFocus.requestFocus();
            }

            void setVal(String v) {
              setModalState(() {
                _setRowColumnValue(row, activeCol, v);
                valCtrl.text = v;
                valCtrl.selection = TextSelection.collapsed(offset: v.length);
              });
            }

            final minTx =
                TeacherGradebookService.minTxForSubject(_selectedSubject);
            final isComplete = row.hasCompleteSemesterScores(
                minTx: minTx, isCommentOnly: sheet.isCommentOnly);
            final dtbVal = sheet.isCommentOnly ? null : row.computeDtb();
            final ratingVal = sheet.isCommentOnly
                ? row.computeCommentRating(minTx: minTx)
                : '';
            final dtbText = sheet.isCommentOnly
                ? (ratingVal.isEmpty ? '—' : ratingVal)
                : (dtbVal == null
                    ? '—'
                    : (isComplete
                        ? dtbVal.toStringAsFixed(1)
                        : '~${dtbVal.toStringAsFixed(1)}'));

            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 14,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${index + 1}. ${row.hoTen}',
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                      ),
                      Chip(
                        label: Text(
                          sheet.isCommentOnly
                              ? 'KQ: $dtbText'
                              : 'ĐTBmhk: $dtbText',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  if (_selectedColFilter == 'all') ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _editableColKeys.map((c) {
                        final selected = activeCol == c;
                        final v = _getRowColumnValue(row, c);
                        return ChoiceChip(
                          label: Text(
                            '${_colLabel(c)}${v.isNotEmpty ? ': $v' : ''}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight:
                                  selected ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                          selected: selected,
                          onSelected: (_) => selectCol(c),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: valCtrl,
                          focusNode: valFocus,
                          autofocus: true,
                          keyboardType: sheet.isCommentOnly
                              ? TextInputType.text
                              : const TextInputType.numberWithOptions(
                                  decimal: true,
                                  signed: false,
                                ),
                          textInputAction: TextInputAction.done,
                          decoration: InputDecoration(
                            labelText:
                                'Điểm cột ${_colLabel(activeCol)} (${sheet.semester})',
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (v) {
                            setModalState(() {
                              _setRowColumnValue(
                                  row, activeCol, v.trim().replaceAll(',', '.'));
                            });
                          },
                          onSubmitted: (_) async {
                            await _persistSheet();
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () => setVal(''),
                        child: const Text('Xóa ô'),
                      ),
                    ],
                  ),
                  if (sheet.isCommentOnly) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: commentPresets
                          .map((p) => ActionChip(
                                label: Text(p,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                onPressed: () => setVal(p),
                              ))
                          .toList(),
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () async {
                        await _persistSheet();
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: const Text('Lưu điểm'),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    valFocus.dispose();
    valCtrl.dispose();
    if (mounted) {
      setState(() {
        _activeEditRowIdx = null;
        _activeEditCol = null;
      });
    }
  }

  /// Hộp thoại Nhận xét cuối kỳ (HK1 / HK2 / Cả năm) theo ĐTBmhk / ĐTBmcn (TT 22/2021)
  Future<void> _openRetestScoreEditor(int index) async {
    final sheet = _sheet;
    if (sheet == null || index < 0 || index >= sheet.rows.length) return;
    final row = sheet.rows[index];
    HapticFeedback.selectionClick();
    if (mounted) {
      setState(() {
        _activeEditRowIdx = index;
        _activeEditCol = 'thilai';
      });
    }
    final ctrl = TextEditingController(text: row.diemThiLai);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 14,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 18,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Điểm thi lại — ${row.hoTen}',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (row.ngaySinh.isNotEmpty)
                          Text(
                            row.ngaySinh,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (sheet.isCommentOnly)
                Row(
                  children: [
                    for (final v in ['Đ', 'CĐ', '']) ...[
                      Expanded(
                        child: FilledButton.tonal(
                          onPressed: () {
                            row.diemThiLai = v;
                            Navigator.pop(ctx);
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: row.diemThiLai.trim().toUpperCase() == v && v.isNotEmpty
                                ? (v == 'Đ'
                                    ? const Color(0xFF059669)
                                    : const Color(0xFFDC2626))
                                : null,
                            foregroundColor: row.diemThiLai.trim().toUpperCase() == v && v.isNotEmpty
                                ? Colors.white
                                : null,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          child: Text(
                            v.isEmpty ? 'Xóa' : v,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      if (v != '') const SizedBox(width: 8),
                    ],
                  ],
                )
              else ...[
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Điểm thi lại (0 – 10)',
                    hintText: 'VD: 6.5 (để trống để xóa)',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onSubmitted: (_) {
                    row.diemThiLai = ctrl.text.trim().replaceAll(',', '.');
                    Navigator.pop(ctx);
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          row.diemThiLai = '';
                          Navigator.pop(ctx);
                        },
                        child: const Text('Xóa'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed: () {
                          final raw = ctrl.text.trim().replaceAll(',', '.');
                          if (raw.isEmpty) {
                            row.diemThiLai = '';
                          } else {
                            final v = GradeStudentRow.parseScore(raw);
                            if (v == null) {
                              _toast('Điểm thi lại phải từ 0 đến 10.', isError: true);
                              return;
                            }
                            row.diemThiLai = GradeStudentRow.round1(v).toStringAsFixed(1);
                          }
                          Navigator.pop(ctx);
                        },
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text('Lưu điểm thi lại'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
    ctrl.dispose();
    if (mounted) {
      setState(() {
        _activeEditRowIdx = null;
        _activeEditCol = null;
      });
    }
    await _persistSheet();
  }

  Future<void> _openSemesterCommentEditor(int index) async {
    final sheet = _sheet;
    if (sheet == null || index < 0 || index >= sheet.rows.length) return;
    final row = sheet.rows[index];
    final isYearly = _selectedSemester == 'CN';
    HapticFeedback.selectionClick();
    if (mounted) {
      setState(() {
        _activeEditRowIdx = index;
        _activeEditCol = 'nx';
      });
    }
    final nxCtrl = TextEditingController(text: row.nhanXet);
    final noteCtrl = TextEditingController(text: row.ghiChuTam);

    double? dtb;
    String rating = '';
    String summarySubtitle = '';
    if (isYearly) {
      final ym = _yearlyMetricsFor(row, sheet.isCommentOnly);
      dtb = ym['cnDtb'] as double?;
      rating = ym['cnRating'] as String? ?? '';
      summarySubtitle =
          'HK1: ${ym['hk1Text']}  •  HK2: ${ym['hk2Text']}  •  Cả năm: ${ym['cnText']}';
    } else {
      final minTx = TeacherGradebookService.minTxForSubject(_selectedSubject);
      dtb = sheet.isCommentOnly ? null : row.computeDtb();
      rating = sheet.isCommentOnly ? row.computeCommentRating(minTx: minTx) : '';
      final lvl = sheet.isCommentOnly
          ? (rating.isEmpty ? 'Chưa đủ đánh giá' : (rating == 'Đ' ? 'Đạt' : 'Chưa đạt'))
          : (dtb == null
              ? 'Chưa có ĐTB'
              : '${dtb.toStringAsFixed(1)} (${TeacherGradebookService.levelLabelForDtb(dtb)})');
      summarySubtitle = 'Kết quả ${sheet.semester}: $lvl';
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 14,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${index + 1}. ${row.hoTen}',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  summarySubtitle,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: _dtbColor(dtb, rating),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      isYearly
                          ? 'Nhận xét Cả năm (TT 22/2021):'
                          : 'Nhận xét cuối ${sheet.semester} (TT 22/2021):',
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () {
                        if (_rule == null) return;
                        final s = _svc.generateCommentForRow(
                          row: row,
                          rule: _rule!,
                          isCommentOnly: sheet.isCommentOnly,
                          rowIndex: index,
                          overrideDtb: isYearly ? dtb : null,
                          overrideRating: isYearly ? rating : null,
                        );
                        if (s.isNotEmpty) {
                          setModalState(() => nxCtrl.text = s);
                        } else {
                          _toast(
                            'Chưa đủ điểm để gợi ý nhận xét theo ĐTB.',
                            isError: true,
                          );
                        }
                      },
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                      label: const Text('Gợi ý theo ĐTB'),
                    ),
                  ],
                ),
                TextField(
                  controller: nxCtrl,
                  autofocus: true,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: isYearly
                        ? 'Nhận xét sự tiến bộ, ưu điểm, hạn chế cả năm...'
                        : 'Nhận xét sự tiến bộ, ưu điểm, hạn chế cuối ${sheet.semester}...',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                    labelText:
                        'Ghi chú tạm (chỉ lưu trên máy, không đẩy lên vnEdu)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      row.nhanXet = nxCtrl.text.trim();
                      row.ghiChuTam = noteCtrl.text.trim();
                      await _persistSheet();
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(
                        isYearly ? 'Lưu nhận xét cả năm' : 'Lưu nhận xét ${sheet.semester}'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    nxCtrl.dispose();
    noteCtrl.dispose();
    if (mounted) {
      setState(() {
        _activeEditRowIdx = null;
        _activeEditCol = null;
      });
    }
  }

  Future<void> _addStudentDialog() async {
    final sheet = _sheet;
    if (sheet == null) return;
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Thêm học sinh vào sổ tạm',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Họ và tên học sinh',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Thêm'),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      sheet.rows.add(GradeStudentRow(hoTen: name));
      await _persistSheet();
    }
  }

  Future<void> _handleExportExcel() async {
    await _openGradeExportSheet();
  }

  Future<List<GradeExportSection>> _buildExportSections({
    required String scope, // 'current' | 'subject_all_classes' | 'class_all_subjects' | 'all_taught'
    required bool allColumns,
    required Set<String> selectedColumns,
    required bool includeDob,
  }) async {
    final pairs = <(String subject, String className)>[];
    final seen = <String>{};

    void addPair(String sub, String cls) {
      final s = sub.trim();
      final c = cls.trim();
      if (s.isEmpty || c.isEmpty) return;
      final key = '${s.toLowerCase()}||${c.toLowerCase()}';
      if (seen.add(key)) {
        pairs.add((s, c));
      }
    }

    if (scope == 'current') {
      addPair(_selectedSubject, _selectedClass);
    } else if (scope == 'subject_all_classes') {
      final clsList = _displayClasses.isNotEmpty
          ? List<String>.from(_displayClasses)
          : <String>[_selectedClass];
      clsList.sort(TeacherGradebookService.compareClassNames);
      for (final c in clsList) {
        addPair(_selectedSubject, c);
      }
    } else if (scope == 'class_all_subjects') {
      final subList = <String>[];
      if (_teachingConfig.subjectClasses.isNotEmpty) {
        for (final s in _displaySubjects) {
          final assigned = _teachingConfig.classesForSubject(s);
          if (assigned.isEmpty || assigned.contains(_selectedClass)) {
            subList.add(s);
          }
        }
      }
      if (subList.isEmpty) {
        subList.addAll(_displaySubjects);
      }
      if (!subList.contains(_selectedSubject) && _selectedSubject.isNotEmpty) {
        subList.insert(0, _selectedSubject);
      }
      for (final s in subList) {
        addPair(s, _selectedClass);
      }
    } else {
      // 'all_taught': Toàn bộ các môn & lớp tôi dạy
      final subjects = _displaySubjects.isNotEmpty
          ? List<String>.from(_displaySubjects)
          : <String>[_selectedSubject];
      for (final s in subjects) {
        final subCls = _teachingConfig.classesForSubject(s);
        List<String> clsList;
        if (subCls.isNotEmpty) {
          clsList = List<String>.from(subCls);
        } else if (_teachingConfig.subjectClasses.isEmpty &&
            _teachingConfig.hasClasses) {
          clsList = List<String>.from(_teachingConfig.classes);
        } else {
          clsList = widget.dashboardData.students
              .map((e) => e.lop.trim())
              .where((e) => e.isNotEmpty)
              .toSet()
              .toList();
          if (clsList.isEmpty && _selectedClass.isNotEmpty) {
            clsList = <String>[_selectedClass];
          }
        }
        clsList.sort(TeacherGradebookService.compareClassNames);
        for (final c in clsList) {
          addPair(s, c);
        }
      }
    }

    final sections = <GradeExportSection>[];
    for (final pair in pairs) {
      final sub = pair.$1;
      final cls = pair.$2;
      final cached = _cachedStudentsForClass(cls);
      final sheet = await _svc.loadSheet(
        className: cls,
        subjectName: sub,
        semester: _selectedSemester,
        cachedStudents: cached,
      );
      GradebookSheet? hk1;
      GradebookSheet? hk2;
      if (_selectedSemester == 'CN') {
        hk1 = await _svc.loadSheet(
          className: cls,
          subjectName: sub,
          semester: 'HK1',
          cachedStudents: cached,
        );
        hk2 = await _svc.loadSheet(
          className: cls,
          subjectName: sub,
          semester: 'HK2',
          cachedStudents: cached,
        );
        sheet.isCommentOnly =
            hk2.isCommentOnly || hk1.isCommentOnly || sheet.isCommentOnly;
        TeacherGradebookService.mergeMissingRowsForYearly(sheet, hk1, hk2);
      }
      if (sheet.rows.isEmpty) continue;

      int txCols = _effectiveTxCount;
      for (final r in sheet.rows) {
        for (int t = r.tx.length - 1; t >= txCols; t--) {
          if (r.tx[t].trim().isNotEmpty) {
            txCols = t + 1;
            break;
          }
        }
      }

      sections.add(
        GradebookExportService.buildSection(
          sheet: sheet,
          hk1Sheet: hk1,
          hk2Sheet: hk2,
          txCount: txCols,
          allColumns: allColumns,
          selectedColumns: selectedColumns,
          includeDob: includeDob,
        ),
      );
    }
    return sections;
  }

  Future<void> _openGradeExportSheet() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isCn = _selectedSemester == 'CN';
    String format = 'xlsx'; // 'xlsx' | 'pdf'
    String scope = 'current'; // 'current' | 'subject_all_classes' | 'class_all_subjects' | 'all_taught'
    bool allColumns = true;
    bool includeDob = true;
    bool exporting = false;

    final txCount = _effectiveTxCount.clamp(2, GradeStudentRow.maxTxCols);
    final selectedCols = <String>{
      if (isCn) ...['hk1', 'hk2', 'cn'] else ...['tx1', 'gk', 'ck', 'dtb'],
    };

    // Tính số lượng ước tính cho từng phạm vi để hiển thị rõ ràng
    final subjectClassesCount =
        _displayClasses.isNotEmpty ? _displayClasses.length : 1;
    final classSubjectsCount = () {
      if (_teachingConfig.subjectClasses.isNotEmpty) {
        final matched = _displaySubjects.where((s) {
          final assigned = _teachingConfig.classesForSubject(s);
          return assigned.isEmpty || assigned.contains(_selectedClass);
        }).length;
        if (matched > 0) return matched;
      }
      return _displaySubjects.isNotEmpty ? _displaySubjects.length : 1;
    }();
    final allTaughtCount = () {
      int total = 0;
      for (final s in _displaySubjects) {
        final subCls = _teachingConfig.classesForSubject(s);
        if (subCls.isNotEmpty) {
          total += subCls.length;
        } else if (_teachingConfig.subjectClasses.isEmpty &&
            _teachingConfig.hasClasses) {
          total += _teachingConfig.classes.length;
        } else {
          final allC = widget.dashboardData.students
              .map((e) => e.lop.trim())
              .where((e) => e.isNotEmpty)
              .toSet()
              .length;
          total += allC > 0 ? allC : 1;
        }
      }
      return total > 0 ? total : 1;
    }();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final borderColor =
                isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
            final mutedText =
                isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

            Widget buildFormatChip(
                String value, String label, IconData icon, Color accent) {
              final active = format == value;
              return Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: exporting
                      ? null
                      : () => setModalState(() => format = value),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        vertical: 11, horizontal: 10),
                    decoration: BoxDecoration(
                      color: active
                          ? accent.withValues(alpha: isDark ? 0.24 : 0.12)
                          : (isDark
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: active ? accent : borderColor,
                        width: active ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, size: 18, color: active ? accent : mutedText),
                        const SizedBox(width: 6),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight:
                                active ? FontWeight.w800 : FontWeight.w600,
                            color: active
                                ? accent
                                : (isDark
                                    ? const Color(0xFFE2E8F0)
                                    : const Color(0xFF1E293B)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            Widget buildScopeTile({
              required String value,
              required String title,
              required String subtitle,
              required IconData icon,
            }) {
              final active = scope == value;
              const accent = Color(0xFF0284C7);
              return InkWell(
                borderRadius: BorderRadius.circular(11),
                onTap: exporting
                    ? null
                    : () => setModalState(() => scope = value),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 7),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                  decoration: BoxDecoration(
                    color: active
                        ? accent.withValues(alpha: isDark ? 0.22 : 0.09)
                        : (isDark
                            ? const Color(0xFF1E293B)
                            : const Color(0xFFF8FAFC)),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: active ? accent : borderColor,
                      width: active ? 1.4 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(icon,
                          size: 18, color: active ? accent : mutedText),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight:
                                    active ? FontWeight.w800 : FontWeight.w600,
                              ),
                            ),
                            Text(
                              subtitle,
                              style: TextStyle(fontSize: 11.5, color: mutedText),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        active
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        size: 19,
                        color: active ? accent : mutedText,
                      ),
                    ],
                  ),
                ),
              );
            }

            final colOptions = isCn
                ? <(String, String)>[
                    ('hk1', 'ĐTB HK1'),
                    ('hk2', 'ĐTB HK2'),
                    ('cn', 'ĐTB Cả năm & XL'),
                    ('thilai', 'Thi lại'),
                    ('nx', 'Nhận xét'),
                  ]
                : <(String, String)>[
                    for (int t = 1; t <= txCount; t++) ('tx$t', 'ĐĐGtx $t'),
                    ('gk', 'ĐĐGgk'),
                    ('ck', 'ĐĐGck'),
                    ('dtb', 'ĐTB & Xếp loại'),
                    ('nx', 'Nhận xét'),
                  ];

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  10,
                  16,
                  16 + MediaQuery.of(ctx).viewInsets.bottom,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 38,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: mutedText.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          const Icon(Icons.ios_share_rounded,
                              color: Color(0xFF0284C7), size: 22),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Gửi bảng điểm (XLSX / PDF)',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  'Học kỳ đang chọn: ${_selectedSemester == 'CN' ? 'Cả năm' : _selectedSemester}',
                                  style:
                                      TextStyle(fontSize: 12, color: mutedText),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: exporting ? null : () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close_rounded, size: 20),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        '1. Định dạng tệp gửi',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 7),
                      Row(
                        children: [
                          buildFormatChip(
                            'xlsx',
                            'Excel (.xlsx)',
                            Icons.table_chart_rounded,
                            const Color(0xFF059669),
                          ),
                          const SizedBox(width: 8),
                          buildFormatChip(
                            'pdf',
                            'PDF (.pdf)',
                            Icons.picture_as_pdf_rounded,
                            const Color(0xFFDC2626),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        '2. Phạm vi bảng điểm',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 7),
                      buildScopeTile(
                        value: 'current',
                        title: 'Môn & lớp đang mở',
                        subtitle: '$_selectedSubject • Lớp $_selectedClass',
                        icon: Icons.class_rounded,
                      ),
                      buildScopeTile(
                        value: 'subject_all_classes',
                        title: 'Tất cả lớp của môn $_selectedSubject',
                        subtitle:
                            '$subjectClassesCount lớp (mỗi lớp 1 sheet/trang riêng)',
                        icon: Icons.groups_rounded,
                      ),
                      buildScopeTile(
                        value: 'class_all_subjects',
                        title: 'Tất cả môn của lớp $_selectedClass',
                        subtitle:
                            '$classSubjectsCount môn tôi dạy ở lớp $_selectedClass',
                        icon: Icons.menu_book_rounded,
                      ),
                      buildScopeTile(
                        value: 'all_taught',
                        title: 'Toàn bộ các môn & lớp tôi dạy',
                        subtitle:
                            '$allTaughtCount bảng điểm theo phân công giảng dạy',
                        icon: Icons.school_rounded,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              '3. Cột điểm cần gửi',
                              style: TextStyle(
                                  fontSize: 12.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                          ChoiceChip(
                            label: const Text('Toàn bộ',
                                style: TextStyle(fontSize: 11.5)),
                            selected: allColumns,
                            visualDensity: VisualDensity.compact,
                            onSelected: exporting
                                ? null
                                : (_) =>
                                    setModalState(() => allColumns = true),
                          ),
                          const SizedBox(width: 6),
                          ChoiceChip(
                            label: const Text('Từng cột',
                                style: TextStyle(fontSize: 11.5)),
                            selected: !allColumns,
                            visualDensity: VisualDensity.compact,
                            onSelected: exporting
                                ? null
                                : (_) =>
                                    setModalState(() => allColumns = false),
                          ),
                        ],
                      ),
                      if (!allColumns) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: colOptions.map((opt) {
                            final sel = selectedCols.contains(opt.$1);
                            return FilterChip(
                              label: Text(opt.$2,
                                  style: const TextStyle(fontSize: 12)),
                              selected: sel,
                              visualDensity: VisualDensity.compact,
                              onSelected: exporting
                                  ? null
                                  : (v) {
                                      setModalState(() {
                                        if (v) {
                                          selectedCols.add(opt.$1);
                                        } else if (selectedCols.length > 1) {
                                          selectedCols.remove(opt.$1);
                                        }
                                      });
                                    },
                            );
                          }).toList(),
                        ),
                      ],
                      const SizedBox(height: 6),
                      CheckboxListTile(
                        value: includeDob,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text(
                          'Kèm cột Ngày sinh học sinh',
                          style: TextStyle(fontSize: 12.5),
                        ),
                        onChanged: exporting
                            ? null
                            : (v) =>
                                setModalState(() => includeDob = v ?? true),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: exporting
                              ? null
                              : () async {
                                  if (!allColumns && selectedCols.isEmpty) {
                                    _toast('Hãy chọn ít nhất 1 cột điểm.',
                                        isError: true);
                                    return;
                                  }
                                  setModalState(() => exporting = true);
                                  try {
                                    final sections = await _buildExportSections(
                                      scope: scope,
                                      allColumns: allColumns,
                                      selectedColumns: selectedCols,
                                      includeDob: includeDob,
                                    );
                                    if (sections.isEmpty) {
                                      _toast(
                                        'Chưa có dữ liệu học sinh trong phạm vi đã chọn.',
                                        isError: true,
                                      );
                                      setModalState(() => exporting = false);
                                      return;
                                    }
                                    final semTag = _selectedSemester;
                                    final scopeFileTag = switch (scope) {
                                      'current' =>
                                        'BangDiem_${_selectedClass}_${_selectedSubject}_$semTag',
                                      'subject_all_classes' =>
                                        'BangDiem_Mon_${_selectedSubject}_$semTag',
                                      'class_all_subjects' =>
                                        'BangDiem_Lop_${_selectedClass}_$semTag',
                                      _ => 'BangDiem_ToanBoMonDay_$semTag',
                                    };
                                    final shareTitle = switch (scope) {
                                      'current' =>
                                        'Bảng điểm $_selectedSubject - $_selectedClass ($semTag)',
                                      'subject_all_classes' =>
                                        'Bảng điểm môn $_selectedSubject (${sections.length} lớp - $semTag)',
                                      'class_all_subjects' =>
                                        'Bảng điểm lớp $_selectedClass (${sections.length} môn - $semTag)',
                                      _ =>
                                        'Bảng điểm toàn bộ môn dạy (${sections.length} bảng - $semTag)',
                                    };

                                    if (format == 'pdf') {
                                      await GradebookExportService
                                          .exportPdfAndShare(
                                        sections: sections,
                                        baseFileName: scopeFileTag,
                                        shareSubject: shareTitle,
                                      );
                                    } else {
                                      await GradebookExportService
                                          .exportXlsxAndShare(
                                        sections: sections,
                                        baseFileName: scopeFileTag,
                                        shareSubject: shareTitle,
                                      );
                                    }
                                    if (ctx.mounted) Navigator.pop(ctx);
                                  } catch (e) {
                                    _toast('Lỗi xuất bảng điểm: $e',
                                        isError: true);
                                    if (ctx.mounted) {
                                      setModalState(() => exporting = false);
                                    }
                                  }
                                },
                          style: FilledButton.styleFrom(
                            backgroundColor: format == 'pdf'
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF059669),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: exporting
                              ? const SizedBox(
                                  width: 17,
                                  height: 17,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  format == 'pdf'
                                      ? Icons.picture_as_pdf_rounded
                                      : Icons.table_chart_rounded,
                                  size: 19,
                                ),
                          label: Text(
                            exporting
                                ? 'Đang tạo tệp...'
                                : (format == 'pdf'
                                    ? 'Gửi bảng điểm (.pdf)'
                                    : 'Gửi bảng điểm (.xlsx)'),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Color _dtbColor(double? dtb, String rating) {
    if (rating == 'Đ') return const Color(0xFF059669);
    if (rating == 'CĐ') return const Color(0xFFDC2626);
    if (dtb == null) return const Color(0xFF64748B);
    // Ngưỡng Thông tư 22/2021/TT-BGDĐT: Tốt >= 8.0, Khá >= 6.5, Đạt >= 5.0, Chưa đạt < 5.0
    if (dtb >= 8.0) return const Color(0xFF059669);
    if (dtb >= 6.5) return const Color(0xFF0284C7);
    if (dtb >= 5.0) return const Color(0xFFD97706);
    return const Color(0xFFDC2626);
  }


  String _fmtPct(double v) {
    if (v == 0) return '0%';
    if ((v - v.roundToDouble()).abs() < 0.05) return '${v.round()}%';
    return '${v.toStringAsFixed(1)}%';
  }

  Widget _buildStackedRatioBar(
    GradeClassificationStats st, {
    double height = 5,
    bool isDark = false,
  }) {
    final bg = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    if (st.evaluatedCount <= 0) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: Container(height: height, color: bg),
      );
    }
    final segments = st.isCommentOnly
        ? <MapEntry<int, Color>>[
            MapEntry(st.dat, const Color(0xFF10B981)),
            MapEntry(st.chuaDat, const Color(0xFFEF4444)),
          ]
        : <MapEntry<int, Color>>[
            MapEntry(st.tot, const Color(0xFF10B981)),
            MapEntry(st.kha, const Color(0xFF0284C7)),
            MapEntry(st.dat, const Color(0xFFF59E0B)),
            MapEntry(st.chuaDat, const Color(0xFFEF4444)),
          ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            for (final seg in segments)
              if (seg.key > 0)
                Expanded(
                  flex: seg.key,
                  child: Container(color: seg.value),
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactStatsStrip({
    required GradebookSheet sheet,
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color mutedText,
  }) {
    final st = _svc.computeStatsForSheet(
      sheet: sheet,
      semester: _selectedSemester,
      hk1Sheet: _hk1Sheet,
      hk2Sheet: _hk2Sheet,
      label: _selectedClass,
      subtitle: _selectedSubject,
    );

    Widget dotStat(String short, double pct, Color color) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 3),
          Text(
            '$short ${_fmtPct(pct)}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B),
            ),
          ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 5),
      child: Material(
        color: cardBg,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: _openGradeStatsSheet,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: st.evaluatedCount <= 0
                          ? Text(
                              'Chưa có điểm xếp loại • Chạm để xem thống kê khối',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: mutedText,
                              ),
                            )
                          : Wrap(
                              spacing: 8,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: st.isCommentOnly
                                  ? [
                                      dotStat('Đ', st.datPct, const Color(0xFF10B981)),
                                      dotStat('CĐ', st.chuaDatPct, const Color(0xFFEF4444)),
                                      Text(
                                        '(${st.evaluatedCount}/${st.totalStudents})',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          color: mutedText,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ]
                                  : [
                                      dotStat('T', st.totPct, const Color(0xFF10B981)),
                                      dotStat('K', st.khaPct, const Color(0xFF0284C7)),
                                      dotStat('Đ', st.datPct, const Color(0xFFF59E0B)),
                                      dotStat('CĐ', st.chuaDatPct, const Color(0xFFEF4444)),
                                    ],
                            ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.bar_chart_rounded,
                            size: 13,
                            color: Color(0xFF0D9488),
                          ),
                          SizedBox(width: 3),
                          Text(
                            'Khối',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0D9488),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (st.evaluatedCount > 0) ...[
                  const SizedBox(height: 5),
                  _buildStackedRatioBar(st, height: 4, isDark: isDark),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Cài đặt chọn tích các Môn → Lớp bản thân đang dạy
  Future<void> _openTeachingAssignmentSheet() async {
    final allClassesSet = <String>{
      ..._classes,
      ..._teachingConfig.classes,
      for (final l in _teachingConfig.subjectClasses.values) ...l,
    };
    final allClasses = allClassesSet.toList()
      ..sort(TeacherGradebookService.compareClassNames);
    final byGrade = <String, List<String>>{};
    for (final c in allClasses) {
      final g = TeacherGradebookService.extractGradeLabel(c);
      byGrade.putIfAbsent(g, () => <String>[]).add(c);
    }
    final gradeKeys = byGrade.keys.toList()
      ..sort((a, b) {
        final oa = TeacherGradebookService.extractGradeOrder(byGrade[a]!.first);
        final ob = TeacherGradebookService.extractGradeOrder(byGrade[b]!.first);
        return oa.compareTo(ob);
      });

    final selectedSubjects = List<String>.from(_teachingConfig.subjects);
    final selectedMap = <String, Set<String>>{
      for (final s in selectedSubjects)
        s: Set<String>.from(_teachingConfig.classesForSubject(s)),
    };
    String activeSub = selectedSubjects.contains(_selectedSubject)
        ? _selectedSubject
        : (selectedSubjects.isNotEmpty ? selectedSubjects.first : '');

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            if (!selectedSubjects.contains(activeSub)) {
              activeSub = selectedSubjects.isNotEmpty ? selectedSubjects.first : '';
            }
            final activeClasses = activeSub.isNotEmpty
                ? (selectedMap[activeSub] ?? <String>{})
                : <String>{};

            return SafeArea(
              child: DraggableScrollableSheet(
                expand: false,
                initialChildSize: 0.80,
                minChildSize: 0.48,
                maxChildSize: 0.94,
                builder: (ctx, scrollCtrl) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Phân công Môn → Lớp dạy',
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () {
                                final autoMap = <String, Set<String>>{};
                                for (final l in widget.dashboardData.lessons) {
                                  final m = TeacherGradebookService.matchDefaultSubject(l.mon);
                                  final cls = l.lop.trim();
                                  if (m != null) {
                                    autoMap.putIfAbsent(m, () => <String>{});
                                    if (cls.isNotEmpty) autoMap[m]!.add(cls);
                                  }
                                }
                                if (autoMap.isEmpty) {
                                  _toast('Chưa có dữ liệu LBG/TKB để tự nhận môn → lớp.', isError: true);
                                  return;
                                }
                                setModalState(() {
                                  selectedSubjects
                                    ..clear()
                                    ..addAll(autoMap.keys);
                                  selectedMap
                                    ..clear()
                                    ..addAll(autoMap);
                                  activeSub = selectedSubjects.first;
                                });
                              },
                              icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                              label: const Text('Từ LBG', style: TextStyle(fontSize: 12.5)),
                            ),
                          ],
                        ),
                        Text(
                          'Bước 1: Chọn các môn bạn dạy. Bước 2: Chạm từng môn để tích riêng các lớp dạy của môn đó.',
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: ListView(
                            controller: scrollCtrl,
                            children: [
                              Row(
                                children: [
                                  const Text(
                                    '1. Môn đang dạy',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const Spacer(),
                                  if (selectedSubjects.isNotEmpty)
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      onPressed: () => setModalState(() {
                                        selectedSubjects.clear();
                                        selectedMap.clear();
                                        activeSub = '';
                                      }),
                                      child: const Text('Bỏ chọn hết', style: TextStyle(fontSize: 12)),
                                    ),
                                ],
                              ),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: TeacherGradebookService.defaultSubjects.map((m) {
                                  final checked = selectedSubjects.contains(m);
                                  final cnt = (selectedMap[m] ?? const <String>{}).length;
                                  return FilterChip(
                                    label: Text(
                                      checked && cnt > 0 ? '$m ($cnt)' : m,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    selected: checked,
                                    visualDensity: VisualDensity.compact,
                                    onSelected: (v) {
                                      setModalState(() {
                                        if (v) {
                                          if (!selectedSubjects.contains(m)) {
                                            selectedSubjects.add(m);
                                          }
                                          selectedMap.putIfAbsent(m, () => <String>{});
                                          activeSub = m;
                                        } else {
                                          selectedSubjects.remove(m);
                                          selectedMap.remove(m);
                                          if (activeSub == m) {
                                            activeSub = selectedSubjects.isNotEmpty
                                                ? selectedSubjects.first
                                                : '';
                                          }
                                        }
                                      });
                                    },
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 14),
                              if (selectedSubjects.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  child: Text(
                                    'Tích chọn ít nhất 1 môn ở trên để chọn lớp dạy riêng cho từng môn.',
                                    style: TextStyle(fontSize: 12, color: muted),
                                  ),
                                )
                              else ...[
                                const Text(
                                  '2. Chọn lớp theo từng môn',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: selectedSubjects.map((m) {
                                      final isAct = m == activeSub;
                                      final cnt = (selectedMap[m] ?? const <String>{}).length;
                                      return Padding(
                                        padding: const EdgeInsets.only(right: 6),
                                        child: ChoiceChip(
                                          label: Text(
                                            '$m ($cnt)',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: isAct ? FontWeight.w800 : FontWeight.w600,
                                            ),
                                          ),
                                          selected: isAct,
                                          visualDensity: VisualDensity.compact,
                                          onSelected: (_) =>
                                              setModalState(() => activeSub = m),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Lớp môn $activeSub (${activeClasses.length}/${allClasses.length})',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF0D9488),
                                        ),
                                      ),
                                    ),
                                    if (activeClasses.isNotEmpty)
                                      TextButton(
                                        style: TextButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        onPressed: () => setModalState(() {
                                          selectedMap[activeSub]?.clear();
                                        }),
                                        child: const Text('Bỏ hết lớp môn này',
                                            style: TextStyle(fontSize: 12)),
                                      ),
                                  ],
                                ),
                                if (allClasses.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    child: Text(
                                      'Chưa có danh sách lớp. Hãy đồng bộ học sinh hoặc LBG trước.',
                                      style: TextStyle(fontSize: 12, color: muted),
                                    ),
                                  )
                                else
                                  ...gradeKeys.map((gLabel) {
                                    final list = byGrade[gLabel]!;
                                    final allInGrade =
                                        list.every((c) => activeClasses.contains(c));
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 10),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Text(
                                                gLabel,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  color: muted,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              InkWell(
                                                onTap: () {
                                                  setModalState(() {
                                                    final set = selectedMap.putIfAbsent(
                                                        activeSub, () => <String>{});
                                                    if (allInGrade) {
                                                      set.removeAll(list);
                                                    } else {
                                                      set.addAll(list);
                                                    }
                                                  });
                                                },
                                                child: Text(
                                                  allInGrade ? 'Bỏ cả khối' : 'Chọn cả khối',
                                                  style: const TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: Color(0xFF0D9488),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 4),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 6,
                                            children: list.map((c) {
                                              final checked = activeClasses.contains(c);
                                              return FilterChip(
                                                label: Text(
                                                  c,
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                                selected: checked,
                                                visualDensity: VisualDensity.compact,
                                                onSelected: (v) {
                                                  setModalState(() {
                                                    final set = selectedMap.putIfAbsent(
                                                        activeSub, () => <String>{});
                                                    if (v) {
                                                      set.add(c);
                                                    } else {
                                                      set.remove(c);
                                                    }
                                                  });
                                                },
                                              );
                                            }).toList(),
                                          ),
                                        ],
                                      ),
                                    );
                                  }),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Hủy'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: FilledButton.icon(
                                onPressed: () async {
                                  final outMap = <String, List<String>>{
                                    for (final s in selectedSubjects)
                                      s: (selectedMap[s]?.toList() ?? <String>[])
                                        ..sort(TeacherGradebookService.compareClassNames),
                                  };
                                  await _svc.saveTeachingConfig(
                                    subjects: selectedSubjects,
                                    subjectClasses: outMap,
                                  );
                                  if (ctx.mounted) Navigator.pop(ctx, true);
                                },
                                icon: const Icon(Icons.check_rounded, size: 18),
                                label: const Text('Lưu phân công'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );

    if (saved == true) {
      await _loadTeachingConfig(reloadIfNeeded: true);
      _toast('Đã cập nhật phân công môn → lớp đang dạy.');
    }
  }

  /// BottomSheet Thống kê tỷ lệ xếp loại (Theo Lớp hiện tại & Theo Khối tôi dạy)
  Future<void> _openGradeStatsSheet() async {
    int tabIdx = 0; // 0: Lớp hiện tại, 1: Theo Khối tôi dạy
    String statSemester = _selectedSemester;
    String statSubject = _selectedSubject;
    String? selectedBucket; // 'tot' | 'kha' | 'dat' | 'cd' | 'cc'
    bool loadingBlocks = false;
    bool blocksLoaded = false;
    List<GradeBlockStats> blocks = const [];
    GradeClassificationStats? classStats;
    bool loadingClass = false;

    final availableSubjects = _displaySubjects;

    Future<void> loadClassStats(StateSetter setModalState) async {
      setModalState(() => loadingClass = true);
      final cached = _cachedStudentsForClass(_selectedClass);
      final sh = await _svc.loadSheet(
        className: _selectedClass,
        subjectName: statSubject,
        semester: statSemester,
        cachedStudents: cached,
      );
      GradebookSheet? hk1;
      GradebookSheet? hk2;
      if (statSemester == 'CN') {
        hk1 = await _svc.loadSheet(
          className: _selectedClass,
          subjectName: statSubject,
          semester: 'HK1',
          cachedStudents: cached,
        );
        hk2 = await _svc.loadSheet(
          className: _selectedClass,
          subjectName: statSubject,
          semester: 'HK2',
          cachedStudents: cached,
        );
        sh.isCommentOnly = hk2.isCommentOnly || hk1.isCommentOnly || sh.isCommentOnly;
      }
      final st = _svc.computeStatsForSheet(
        sheet: sh,
        semester: statSemester,
        hk1Sheet: hk1,
        hk2Sheet: hk2,
        label: _selectedClass,
        subtitle: statSubject,
        includeNames: true,
      );
      setModalState(() {
        classStats = st;
        loadingClass = false;
      });
    }

    Future<void> loadBlocks(StateSetter setModalState) async {
      setModalState(() => loadingBlocks = true);
      final subCls = _teachingConfig.classesForSubject(statSubject);
      final targetClasses = subCls.isNotEmpty
          ? subCls
          : (_teachingConfig.subjectClasses.isEmpty && _teachingConfig.hasClasses
              ? _teachingConfig.classes
              : _classes);
      final res = await _svc.computeGradeBlocksStats(
        classes: targetClasses,
        subjectName: statSubject,
        semester: statSemester,
        allStudents: widget.dashboardData.students,
      );
      setModalState(() {
        blocks = res;
        blocksLoaded = true;
        loadingBlocks = false;
      });
    }

    String buildClipboardReport(List<GradeBlockStats> list) {
      final semName = statSemester == 'CN' ? 'Cả năm' : statSemester;
      final sb = StringBuffer();
      sb.writeln('THỐNG KÊ XẾP LOẠI MÔN ${statSubject.toUpperCase()} ($semName)');
      final allItems = list.expand((b) => b.classStats).toList();
      final grand = GradeClassificationStats.merge(
        label: 'Tổng cộng',
        items: allItems,
      );
      String line(GradeClassificationStats s) {
        if (s.isCommentOnly) {
          return '${s.label} (${s.evaluatedCount}/${s.totalStudents} HS): Đ ${s.dat} (${_fmtPct(s.datPct)}), CĐ ${s.chuaDat} (${_fmtPct(s.chuaDatPct)})';
        }
        return '${s.label} (${s.evaluatedCount}/${s.totalStudents} HS): Tốt ${s.tot} (${_fmtPct(s.totPct)}), Khá ${s.kha} (${_fmtPct(s.khaPct)}), Đạt ${s.dat} (${_fmtPct(s.datPct)}), CĐ ${s.chuaDat} (${_fmtPct(s.chuaDatPct)}) | Từ Đạt: ${_fmtPct(s.passPct)}';
      }

      for (final b in list) {
        sb.writeln('• ${line(b.summary)}');
        for (final c in b.classStats) {
          sb.writeln('   - ${line(c)}');
        }
      }
      if (list.length > 1) {
        sb.writeln('=> ${line(grand)}');
      }
      return sb.toString().trim();
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        final isDark = theme.brightness == Brightness.dark;
        final cardBg = theme.cardTheme.color ?? cs.surface;
        final subtleBg = theme.scaffoldBackgroundColor;
        final borderColor = cs.outlineVariant.withValues(alpha: isDark ? 0.65 : 0.9);
        final muted = cs.onSurfaceVariant;

        bool initialized = false;

        Widget kpiBox({
          required String title,
          required int count,
          required double pct,
          required Color color,
          required bool active,
          required VoidCallback onTap,
        }) {
          return Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                decoration: BoxDecoration(
                  color: active ? color.withValues(alpha: 0.16) : subtleBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: active ? color : borderColor,
                    width: active ? 1.5 : 1,
                  ),
                ),
                child: Column(
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _fmtPct(pct),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    Text(
                      '$count HS',
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return StatefulBuilder(
          builder: (ctx, setModalState) {
            if (!initialized) {
              initialized = true;
              if (_sheet != null &&
                  statSemester == _selectedSemester &&
                  statSubject == _selectedSubject) {
                classStats = _svc.computeStatsForSheet(
                  sheet: _sheet!,
                  semester: _selectedSemester,
                  hk1Sheet: _hk1Sheet,
                  hk2Sheet: _hk2Sheet,
                  label: _selectedClass,
                  subtitle: _selectedSubject,
                  includeNames: true,
                );
              } else {
                Future.microtask(() => loadClassStats(setModalState));
              }
            }

            final st = classStats;
            final grandSummary = GradeClassificationStats.merge(
              label: 'Tổng các khối tôi dạy',
              items: blocks.expand((b) => b.classStats).toList(),
              subtitle:
                  '${blocks.length} khối • ${blocks.fold<int>(0, (a, b) => a + b.classStats.length)} lớp',
            );

            List<String> bucketNames() {
              if (st == null || selectedBucket == null) return const [];
              switch (selectedBucket) {
                case 'tot':
                  return st.totNames;
                case 'kha':
                  return st.khaNames;
                case 'dat':
                  return st.datNames;
                case 'cd':
                  return st.chuaDatNames;
                case 'cc':
                  return st.chuaCoNames;
                default:
                  return const [];
              }
            }

            String bucketTitle() {
              switch (selectedBucket) {
                case 'tot':
                  return 'Học sinh mức Tốt';
                case 'kha':
                  return 'Học sinh mức Khá';
                case 'dat':
                  return 'Học sinh mức Đạt';
                case 'cd':
                  return 'Học sinh Chưa đạt';
                case 'cc':
                  return 'Học sinh chưa có điểm';
                default:
                  return '';
              }
            }

            return SafeArea(
              child: DraggableScrollableSheet(
                expand: false,
                initialChildSize: 0.76,
                minChildSize: 0.45,
                maxChildSize: 0.94,
                builder: (ctx, scrollCtrl) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Header gọn
                        Row(
                          children: [
                            const Icon(
                              Icons.bar_chart_rounded,
                              color: Color(0xFF0D9488),
                              size: 21,
                            ),
                            const SizedBox(width: 7),
                            const Expanded(
                              child: Text(
                                'Thống kê tỷ lệ xếp loại',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Chọn môn & lớp tôi đang dạy',
                              visualDensity: VisualDensity.compact,
                              onPressed: () {
                                Navigator.pop(ctx);
                                _openTeachingAssignmentSheet();
                              },
                              icon: const Icon(Icons.tune_rounded, size: 19),
                            ),
                            if (tabIdx == 1 && blocks.isNotEmpty)
                              IconButton(
                                tooltip: 'Copy báo cáo xếp loại',
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  Clipboard.setData(
                                    ClipboardData(text: buildClipboardReport(blocks)),
                                  );
                                  _toast('Đã copy báo cáo xếp loại vào bộ nhớ tạm.');
                                },
                                icon: const Icon(Icons.copy_rounded, size: 18),
                              ),
                          ],
                        ),

                        // Hàng lọc nhanh: Học kỳ + Môn học
                        Row(
                          children: [
                            for (final sem in const ['HK1', 'HK2', 'CN']) ...[
                              ChoiceChip(
                                label: Text(
                                  sem == 'CN' ? 'Cả năm' : sem,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                selected: statSemester == sem,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) {
                                  if (statSemester == sem) return;
                                  setModalState(() {
                                    statSemester = sem;
                                    selectedBucket = null;
                                    blocksLoaded = false;
                                  });
                                  loadClassStats(setModalState);
                                  if (tabIdx == 1) loadBlocks(setModalState);
                                },
                              ),
                              const SizedBox(width: 5),
                            ],
                            const SizedBox(width: 4),
                            Expanded(
                              child: DropdownButtonHideUnderline(
                                child: Container(
                                  height: 34,
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                  decoration: BoxDecoration(
                                    color: subtleBg,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: borderColor),
                                  ),
                                  child: DropdownButton<String>(
                                    value: availableSubjects.contains(statSubject)
                                        ? statSubject
                                        : availableSubjects.first,
                                    isExpanded: true,
                                    dropdownColor: cardBg,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                                    ),
                                    items: availableSubjects
                                        .map((m) => DropdownMenuItem(
                                              value: m,
                                              child: Text(m, overflow: TextOverflow.ellipsis),
                                            ))
                                        .toList(),
                                    onChanged: (v) {
                                      if (v == null || v == statSubject) return;
                                      setModalState(() {
                                        statSubject = v;
                                        selectedBucket = null;
                                        blocksLoaded = false;
                                      });
                                      loadClassStats(setModalState);
                                      if (tabIdx == 1) loadBlocks(setModalState);
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),

                        // Thanh chuyển 2 chế độ: Lớp hiện tại | Theo Khối tôi dạy
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: subtleBg,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(color: borderColor),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () => setModalState(() => tabIdx = 0),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 7),
                                    decoration: BoxDecoration(
                                      color: tabIdx == 0
                                          ? const Color(0xFF0D9488)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      'Lớp $_selectedClass',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: tabIdx == 0 ? Colors.white : muted,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () {
                                    setModalState(() => tabIdx = 1);
                                    if (!blocksLoaded && !loadingBlocks) {
                                      loadBlocks(setModalState);
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 7),
                                    decoration: BoxDecoration(
                                      color: tabIdx == 1
                                          ? const Color(0xFF0D9488)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      _teachingConfig.hasClassesForSubject(statSubject)
                                          ? 'Theo khối (${_teachingConfig.classesForSubject(statSubject).length} lớp)'
                                          : 'Theo khối tôi dạy',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: tabIdx == 1 ? Colors.white : muted,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Nội dung chính
                        Expanded(
                          child: tabIdx == 0
                              ? (loadingClass || st == null
                                  ? const Center(child: CircularProgressIndicator())
                                  : ListView(
                                      controller: scrollCtrl,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(12),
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
                                                  Expanded(
                                                    child: Text(
                                                      'Lớp ${st.label} • ${st.evaluatedCount}/${st.totalStudents} HS có điểm',
                                                      style: const TextStyle(
                                                        fontSize: 13.5,
                                                        fontWeight: FontWeight.w800,
                                                      ),
                                                    ),
                                                  ),
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 3,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: const Color(0xFF10B981)
                                                          .withValues(alpha: 0.14),
                                                      borderRadius: BorderRadius.circular(8),
                                                    ),
                                                    child: Text(
                                                      'Từ Đạt: ${_fmtPct(st.passPct)}',
                                                      style: const TextStyle(
                                                        fontSize: 11.5,
                                                        fontWeight: FontWeight.w800,
                                                        color: Color(0xFF059669),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 10),
                                              _buildStackedRatioBar(
                                                st,
                                                height: 8,
                                                isDark: isDark,
                                              ),
                                              const SizedBox(height: 10),
                                              if (st.isCommentOnly)
                                                Row(
                                                  children: [
                                                    kpiBox(
                                                      title: 'Đạt (Đ)',
                                                      count: st.dat,
                                                      pct: st.datPct,
                                                      color: const Color(0xFF10B981),
                                                      active: selectedBucket == 'dat',
                                                      onTap: () => setModalState(() {
                                                        selectedBucket =
                                                            selectedBucket == 'dat' ? null : 'dat';
                                                      }),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    kpiBox(
                                                      title: 'Chưa đạt (CĐ)',
                                                      count: st.chuaDat,
                                                      pct: st.chuaDatPct,
                                                      color: const Color(0xFFEF4444),
                                                      active: selectedBucket == 'cd',
                                                      onTap: () => setModalState(() {
                                                        selectedBucket =
                                                            selectedBucket == 'cd' ? null : 'cd';
                                                      }),
                                                    ),
                                                  ],
                                                )
                                              else
                                                Row(
                                                  children: [
                                                    kpiBox(
                                                      title: 'Tốt',
                                                      count: st.tot,
                                                      pct: st.totPct,
                                                      color: const Color(0xFF10B981),
                                                      active: selectedBucket == 'tot',
                                                      onTap: () => setModalState(() {
                                                        selectedBucket =
                                                            selectedBucket == 'tot' ? null : 'tot';
                                                      }),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    kpiBox(
                                                      title: 'Khá',
                                                      count: st.kha,
                                                      pct: st.khaPct,
                                                      color: const Color(0xFF0284C7),
                                                      active: selectedBucket == 'kha',
                                                      onTap: () => setModalState(() {
                                                        selectedBucket =
                                                            selectedBucket == 'kha' ? null : 'kha';
                                                      }),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    kpiBox(
                                                      title: 'Đạt',
                                                      count: st.dat,
                                                      pct: st.datPct,
                                                      color: const Color(0xFFF59E0B),
                                                      active: selectedBucket == 'dat',
                                                      onTap: () => setModalState(() {
                                                        selectedBucket =
                                                            selectedBucket == 'dat' ? null : 'dat';
                                                      }),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    kpiBox(
                                                      title: 'Chưa đạt',
                                                      count: st.chuaDat,
                                                      pct: st.chuaDatPct,
                                                      color: const Color(0xFFEF4444),
                                                      active: selectedBucket == 'cd',
                                                      onTap: () => setModalState(() {
                                                        selectedBucket =
                                                            selectedBucket == 'cd' ? null : 'cd';
                                                      }),
                                                    ),
                                                  ],
                                                ),
                                              if (st.chuaCo > 0) ...[
                                                const SizedBox(height: 8),
                                                InkWell(
                                                  onTap: () => setModalState(() {
                                                    selectedBucket =
                                                        selectedBucket == 'cc' ? null : 'cc';
                                                  }),
                                                  child: Text(
                                                    'Chưa có điểm: ${st.chuaCo} HS (chạm để xem danh sách)',
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      fontWeight: FontWeight.w600,
                                                      color: muted,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        if (selectedBucket != null) ...[
                                          const SizedBox(height: 10),
                                          Container(
                                            padding: const EdgeInsets.all(12),
                                            decoration: BoxDecoration(
                                              color: subtleBg,
                                              borderRadius: BorderRadius.circular(12),
                                              border: Border.all(color: borderColor),
                                            ),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '${bucketTitle()} (${bucketNames().length} HS)',
                                                  style: const TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                                const SizedBox(height: 6),
                                                if (bucketNames().isEmpty)
                                                  Text(
                                                    'Không có học sinh nào ở mức này.',
                                                    style: TextStyle(fontSize: 12, color: muted),
                                                  )
                                                else
                                                  Wrap(
                                                    spacing: 6,
                                                    runSpacing: 6,
                                                    children: bucketNames()
                                                        .map((n) => Container(
                                                              padding: const EdgeInsets.symmetric(
                                                                horizontal: 8,
                                                                vertical: 4,
                                                              ),
                                                              decoration: BoxDecoration(
                                                                color: cardBg,
                                                                borderRadius:
                                                                    BorderRadius.circular(8),
                                                                border: Border.all(
                                                                    color: borderColor),
                                                              ),
                                                              child: Text(
                                                                n,
                                                                style: const TextStyle(
                                                                  fontSize: 11.5,
                                                                  fontWeight: FontWeight.w600,
                                                                ),
                                                              ),
                                                            ))
                                                        .toList(),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ] else ...[
                                          const SizedBox(height: 8),
                                          Text(
                                            'Mẹo: Chạm vào từng ô Tốt / Khá / Đạt / Chưa đạt để xem ngay danh sách học sinh tương ứng.',
                                            style: TextStyle(fontSize: 11.5, color: muted),
                                          ),
                                        ],
                                      ],
                                    ))
                              : (loadingBlocks
                                  ? const Center(child: CircularProgressIndicator())
                                  : ListView(
                                      controller: scrollCtrl,
                                      children: [
                                        if (!_teachingConfig.hasClassesForSubject(statSubject))
                                          Container(
                                            margin: const EdgeInsets.only(bottom: 10),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 8,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF0284C7)
                                                  .withValues(alpha: 0.10),
                                              borderRadius: BorderRadius.circular(11),
                                              border: Border.all(
                                                color: const Color(0xFF0284C7)
                                                    .withValues(alpha: 0.3),
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                const Icon(
                                                  Icons.info_outline_rounded,
                                                  size: 16,
                                                  color: Color(0xFF0284C7),
                                                ),
                                                const SizedBox(width: 7),
                                                const Expanded(
                                                  child: Text(
                                                    'Đang gộp toàn bộ lớp. Hãy tích chọn các lớp bạn dạy để thống kê chuẩn xác hơn.',
                                                    style: TextStyle(fontSize: 11.5),
                                                  ),
                                                ),
                                                TextButton(
                                                  style: TextButton.styleFrom(
                                                    visualDensity: VisualDensity.compact,
                                                  ),
                                                  onPressed: () {
                                                    Navigator.pop(ctx);
                                                    _openTeachingAssignmentSheet();
                                                  },
                                                  child: const Text(
                                                    'Chọn lớp',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.w800,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),

                                        // Tổng hợp toàn bộ các khối đang dạy
                                        if (blocks.length > 1)
                                          Container(
                                            margin: const EdgeInsets.only(bottom: 10),
                                            padding: const EdgeInsets.all(11),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF0D9488)
                                                  .withValues(alpha: isDark ? 0.16 : 0.08),
                                              borderRadius: BorderRadius.circular(13),
                                              border: Border.all(
                                                color: const Color(0xFF0D9488)
                                                    .withValues(alpha: 0.35),
                                              ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        'Tổng cộng (${grandSummary.subtitle} • ${grandSummary.evaluatedCount}/${grandSummary.totalStudents} HS)',
                                                        style: const TextStyle(
                                                          fontSize: 12.5,
                                                          fontWeight: FontWeight.w800,
                                                        ),
                                                      ),
                                                    ),
                                                    Text(
                                                      'Đạt ${_fmtPct(grandSummary.passPct)}',
                                                      style: const TextStyle(
                                                        fontSize: 12,
                                                        fontWeight: FontWeight.w800,
                                                        color: Color(0xFF059669),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 6),
                                                _buildStackedRatioBar(
                                                  grandSummary,
                                                  height: 6,
                                                  isDark: isDark,
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  grandSummary.isCommentOnly
                                                      ? 'Đạt: ${grandSummary.dat} (${_fmtPct(grandSummary.datPct)})  •  Chưa đạt: ${grandSummary.chuaDat} (${_fmtPct(grandSummary.chuaDatPct)})'
                                                      : 'Tốt: ${grandSummary.tot} (${_fmtPct(grandSummary.totPct)})  •  Khá: ${grandSummary.kha} (${_fmtPct(grandSummary.khaPct)})  •  Đạt: ${grandSummary.dat} (${_fmtPct(grandSummary.datPct)})  •  CĐ: ${grandSummary.chuaDat} (${_fmtPct(grandSummary.chuaDatPct)})',
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: isDark
                                                        ? const Color(0xFFE2E8F0)
                                                        : const Color(0xFF1E293B),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),

                                        // Từng Khối + bảng con từng Lớp
                                        ...blocks.map((block) {
                                          final bs = block.summary;
                                          return Container(
                                            margin: const EdgeInsets.only(bottom: 10),
                                            padding: const EdgeInsets.all(11),
                                            decoration: BoxDecoration(
                                              color: cardBg,
                                              borderRadius: BorderRadius.circular(13),
                                              border: Border.all(color: borderColor),
                                            ),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Text(
                                                      block.gradeLabel,
                                                      style: const TextStyle(
                                                        fontSize: 14,
                                                        fontWeight: FontWeight.w800,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Text(
                                                      '(${block.classStats.length} lớp • ${bs.evaluatedCount}/${bs.totalStudents} HS)',
                                                      style: TextStyle(
                                                        fontSize: 11.5,
                                                        color: muted,
                                                        fontWeight: FontWeight.w600,
                                                      ),
                                                    ),
                                                    const Spacer(),
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(
                                                        horizontal: 7,
                                                        vertical: 2.5,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: const Color(0xFF10B981)
                                                            .withValues(alpha: 0.13),
                                                        borderRadius: BorderRadius.circular(7),
                                                      ),
                                                      child: Text(
                                                        'Từ Đạt ${_fmtPct(bs.passPct)}',
                                                        style: const TextStyle(
                                                          fontSize: 11,
                                                          fontWeight: FontWeight.w800,
                                                          color: Color(0xFF059669),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 6),
                                                _buildStackedRatioBar(
                                                  bs,
                                                  height: 6,
                                                  isDark: isDark,
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  bs.isCommentOnly
                                                      ? 'Đạt: ${bs.dat} (${_fmtPct(bs.datPct)})  •  CĐ: ${bs.chuaDat} (${_fmtPct(bs.chuaDatPct)})'
                                                      : 'Tốt ${bs.tot} (${_fmtPct(bs.totPct)}) • Khá ${bs.kha} (${_fmtPct(bs.khaPct)}) • Đạt ${bs.dat} (${_fmtPct(bs.datPct)}) • CĐ ${bs.chuaDat} (${_fmtPct(bs.chuaDatPct)})',
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: isDark
                                                        ? const Color(0xFFCBD5E1)
                                                        : const Color(0xFF334155),
                                                  ),
                                                ),
                                                const SizedBox(height: 8),
                                                // Bảng gọn từng lớp trong khối
                                                Container(
                                                  decoration: BoxDecoration(
                                                    color: subtleBg,
                                                    borderRadius: BorderRadius.circular(9),
                                                    border: Border.all(color: borderColor),
                                                  ),
                                                  child: Column(
                                                    children: [
                                                      Padding(
                                                        padding: const EdgeInsets.symmetric(
                                                          horizontal: 8,
                                                          vertical: 5,
                                                        ),
                                                        child: Row(
                                                          children: [
                                                            const SizedBox(
                                                              width: 52,
                                                              child: Text(
                                                                'Lớp',
                                                                style: TextStyle(
                                                                  fontSize: 10.5,
                                                                  fontWeight: FontWeight.w800,
                                                                ),
                                                              ),
                                                            ),
                                                            const SizedBox(
                                                              width: 34,
                                                              child: Text(
                                                                'SS',
                                                                textAlign: TextAlign.center,
                                                                style: TextStyle(
                                                                  fontSize: 10.5,
                                                                  fontWeight: FontWeight.w800,
                                                                ),
                                                              ),
                                                            ),
                                                            if (bs.isCommentOnly) ...[
                                                              const Expanded(
                                                                child: Text(
                                                                  'Đạt (Đ)',
                                                                  textAlign: TextAlign.center,
                                                                  style: TextStyle(
                                                                    fontSize: 10.5,
                                                                    fontWeight: FontWeight.w800,
                                                                    color: Color(0xFF10B981),
                                                                  ),
                                                                ),
                                                              ),
                                                              const Expanded(
                                                                child: Text(
                                                                  'Chưa đạt',
                                                                  textAlign: TextAlign.center,
                                                                  style: TextStyle(
                                                                    fontSize: 10.5,
                                                                    fontWeight: FontWeight.w800,
                                                                    color: Color(0xFFEF4444),
                                                                  ),
                                                                ),
                                                              ),
                                                            ] else ...[
                                                              const Expanded(
                                                                child: Text(
                                                                  'Tốt',
                                                                  textAlign: TextAlign.center,
                                                                  style: TextStyle(
                                                                    fontSize: 10.5,
                                                                    fontWeight: FontWeight.w800,
                                                                    color: Color(0xFF10B981),
                                                                  ),
                                                                ),
                                                              ),
                                                              const Expanded(
                                                                child: Text(
                                                                  'Khá',
                                                                  textAlign: TextAlign.center,
                                                                  style: TextStyle(
                                                                    fontSize: 10.5,
                                                                    fontWeight: FontWeight.w800,
                                                                    color: Color(0xFF0284C7),
                                                                  ),
                                                                ),
                                                              ),
                                                              const Expanded(
                                                                child: Text(
                                                                  'Đạt',
                                                                  textAlign: TextAlign.center,
                                                                  style: TextStyle(
                                                                    fontSize: 10.5,
                                                                    fontWeight: FontWeight.w800,
                                                                    color: Color(0xFFF59E0B),
                                                                  ),
                                                                ),
                                                              ),
                                                              const Expanded(
                                                                child: Text(
                                                                  'CĐ',
                                                                  textAlign: TextAlign.center,
                                                                  style: TextStyle(
                                                                    fontSize: 10.5,
                                                                    fontWeight: FontWeight.w800,
                                                                    color: Color(0xFFEF4444),
                                                                  ),
                                                                ),
                                                              ),
                                                            ],
                                                          ],
                                                        ),
                                                      ),
                                                      ...block.classStats.map((cs) {
                                                        final isCur = cs.label == _selectedClass;
                                                        return InkWell(
                                                          onTap: () {
                                                            Navigator.pop(ctx);
                                                            if (_selectedClass != cs.label ||
                                                                _selectedSubject != statSubject ||
                                                                _selectedSemester != statSemester) {
                                                              setState(() {
                                                                _selectedClass = cs.label;
                                                                _selectedSubject = statSubject;
                                                                _selectedSemester = statSemester;
                                                                _clampSelectedColsForSubject();
                                                              });
                                                              _loadCurrentSheet();
                                                            }
                                                          },
                                                          child: Container(
                                                            decoration: BoxDecoration(
                                                              color: isCur
                                                                  ? const Color(0xFF0D9488)
                                                                      .withValues(alpha: 0.10)
                                                                  : null,
                                                              border: Border(
                                                                top: BorderSide(
                                                                  color: borderColor,
                                                                  width: 0.6,
                                                                ),
                                                              ),
                                                            ),
                                                            padding: const EdgeInsets.symmetric(
                                                              horizontal: 8,
                                                              vertical: 6,
                                                            ),
                                                            child: Row(
                                                              children: [
                                                                SizedBox(
                                                                  width: 52,
                                                                  child: Text(
                                                                    cs.label,
                                                                    style: TextStyle(
                                                                      fontSize: 11.5,
                                                                      fontWeight: FontWeight.w800,
                                                                      color: isCur
                                                                          ? const Color(0xFF0D9488)
                                                                          : null,
                                                                    ),
                                                                  ),
                                                                ),
                                                                SizedBox(
                                                                  width: 34,
                                                                  child: Text(
                                                                    '${cs.evaluatedCount}',
                                                                    textAlign: TextAlign.center,
                                                                    style: TextStyle(
                                                                      fontSize: 11,
                                                                      color: muted,
                                                                      fontWeight: FontWeight.w600,
                                                                    ),
                                                                  ),
                                                                ),
                                                                if (bs.isCommentOnly) ...[
                                                                  Expanded(
                                                                    child: Text(
                                                                      cs.evaluatedCount == 0
                                                                          ? '—'
                                                                          : '${cs.dat} (${_fmtPct(cs.datPct)})',
                                                                      textAlign: TextAlign.center,
                                                                      style: const TextStyle(
                                                                          fontSize: 11),
                                                                    ),
                                                                  ),
                                                                  Expanded(
                                                                    child: Text(
                                                                      cs.evaluatedCount == 0
                                                                          ? '—'
                                                                          : '${cs.chuaDat} (${_fmtPct(cs.chuaDatPct)})',
                                                                      textAlign: TextAlign.center,
                                                                      style: const TextStyle(
                                                                          fontSize: 11),
                                                                    ),
                                                                  ),
                                                                ] else ...[
                                                                  Expanded(
                                                                    child: Text(
                                                                      cs.evaluatedCount == 0
                                                                          ? '—'
                                                                          : _fmtPct(cs.totPct),
                                                                      textAlign: TextAlign.center,
                                                                      style: const TextStyle(
                                                                        fontSize: 11,
                                                                        fontWeight: FontWeight.w700,
                                                                      ),
                                                                    ),
                                                                  ),
                                                                  Expanded(
                                                                    child: Text(
                                                                      cs.evaluatedCount == 0
                                                                          ? '—'
                                                                          : _fmtPct(cs.khaPct),
                                                                      textAlign: TextAlign.center,
                                                                      style: const TextStyle(
                                                                        fontSize: 11,
                                                                        fontWeight: FontWeight.w700,
                                                                      ),
                                                                    ),
                                                                  ),
                                                                  Expanded(
                                                                    child: Text(
                                                                      cs.evaluatedCount == 0
                                                                          ? '—'
                                                                          : _fmtPct(cs.datPct),
                                                                      textAlign: TextAlign.center,
                                                                      style: const TextStyle(
                                                                        fontSize: 11,
                                                                        fontWeight: FontWeight.w700,
                                                                      ),
                                                                    ),
                                                                  ),
                                                                  Expanded(
                                                                    child: Text(
                                                                      cs.evaluatedCount == 0
                                                                          ? '—'
                                                                          : _fmtPct(cs.chuaDatPct),
                                                                      textAlign: TextAlign.center,
                                                                      style: const TextStyle(
                                                                        fontSize: 11,
                                                                        fontWeight: FontWeight.w700,
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ],
                                                              ],
                                                            ),
                                                          ),
                                                        );
                                                      }),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          );
                                        }),
                                      ],
                                    )),
                        ),
                      ],
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openVoiceSettingsSheet() async {
    final sheet = _sheet;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Cài đặt Sổ điểm',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.school_rounded,
                        color: Color(0xFF0D9488),
                        size: 20,
                      ),
                    ),
                    title: const Text(
                      'Môn & Lớp tôi đang dạy',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      _teachingConfig.summaryText(),
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.pop(ctx);
                      _openTeachingAssignmentSheet();
                    },
                  ),
                  const Divider(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Xác nhận trước khi nhập',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Hiện hộp thoại họ tên & điểm để kiểm tra trước khi lưu',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _voiceConfirmBeforeSave,
                    onChanged: (v) {
                      setModalState(() => _voiceConfirmBeforeSave = v);
                      setState(() => _voiceConfirmBeforeSave = v);
                      _saveVoicePrefs();
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Chỉ nhập HS chưa có điểm',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Bỏ qua học sinh đã có điểm ở cột đang chọn để tránh trùng tên',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _voiceOnlyUnscored,
                    onChanged: (v) {
                      setModalState(() => _voiceOnlyUnscored = v);
                      setState(() => _voiceOnlyUnscored = v);
                      _saveVoicePrefs();
                    },
                  ),
                  if (sheet != null)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Môn đánh giá bằng nhận xét (Đ / CĐ)',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        sheet.isCommentOnly
                            ? 'Đang ở chế độ Đ / CĐ (bàn phím chữ)'
                            : 'Đang ở chế độ tính điểm số (bàn phím số)',
                        style: const TextStyle(fontSize: 12),
                      ),
                      value: sheet.isCommentOnly,
                      onChanged: (v) async {
                        setModalState(() => sheet.isCommentOnly = v);
                        setState(() {});
                        await _persistSheet();
                      },
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  InputDecoration _compactFieldDecoration({
    required String label,
    required bool isDark,
    required Color borderColor,
    Widget? prefixIcon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      labelText: label.isEmpty ? null : label,
      hintText: label.isEmpty ? null : null,
      labelStyle: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
      ),
      isDense: true,
      filled: true,
      fillColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: borderColor),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: borderColor),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFF0D9488), width: 1.4),
      ),
    );
  }

  Future<void> _quickSetCommentScore(
    int rowIdx,
    String colKey,
    String targetVal,
  ) async {
    final sheet = _sheet;
    if (sheet == null || rowIdx < 0 || rowIdx >= sheet.rows.length) return;
    HapticFeedback.selectionClick();
    final row = sheet.rows[rowIdx];
    final cur = _getScoreForCol(row, colKey).trim().toUpperCase();
    final next = cur == targetVal.toUpperCase() ? '' : targetVal;
    _setScoreForCol(row, colKey, next);
    await _persistSheet();
  }

  Future<void> _quickCycleCommentScore(int rowIdx, String colKey) async {
    final sheet = _sheet;
    if (sheet == null || rowIdx < 0 || rowIdx >= sheet.rows.length) return;
    HapticFeedback.selectionClick();
    final row = sheet.rows[rowIdx];
    final cur = _getScoreForCol(row, colKey).trim().toUpperCase();
    final String next;
    if (cur.isEmpty) {
      next = 'Đ';
    } else if (cur == 'Đ' || cur == 'D') {
      next = 'CĐ';
    } else {
      next = '';
    }
    _setScoreForCol(row, colKey, next);
    await _persistSheet();
  }

  Widget _buildQuickCommentButtons({
    required int rowIdx,
    required String colKey,
    required String currentVal,
    required bool isDark,
    required Color borderColor,
  }) {
    final upper = currentVal.trim().toUpperCase();
    final isD = upper == 'Đ' || upper == 'D';
    final isCd = upper == 'CĐ' || upper == 'CD';

    Widget pill(String label, bool active, Color color) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _quickSetCommentScore(rowIdx, colKey, label),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            constraints: const BoxConstraints(minWidth: 42, minHeight: 34),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: active
                  ? color
                  : (isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF8FAFC)),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: active ? color : borderColor,
                width: active ? 1.5 : 1,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: active
                    ? Colors.white
                    : (isDark
                        ? const Color(0xFFCBD5E1)
                        : const Color(0xFF334155)),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        pill('Đ', isD, const Color(0xFF059669)),
        const SizedBox(width: 6),
        pill('CĐ', isCd, const Color(0xFFDC2626)),
      ],
    );
  }

  Future<void> _applyCalibratedRows(
    List<GradeStudentRow> updatedRows, {
    required String summaryMessage,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final s = _sheet;
    if (s == null) return;
    // Cập nhật tại chỗ (in-place) giữ nguyên ScrollController & bộ lọc lớp/môn/học kỳ đang chọn
    s.rows = updatedRows;
    await _svc.saveSheet(s);
    _sheetSyncVersion++;
    if (!mounted) return;
    setState(() {
      _sheet = s;
      if (_selectedSemester == 'HK1') _hk1Sheet = s;
      if (_selectedSemester == 'HK2') _hk2Sheet = s;
      _activeSubTab = 0;
    });
    _toast(summaryMessage);
  }

  Future<void> _restoreCalibratedUndoSheet(GradebookSheet restoredSheet) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final current = _sheet;
    if (current != null && current.storageKey == restoredSheet.storageKey) {
      // Khôi phục tại chỗ 100% trạng thái trước khi đẩy mà không làm mất vị trí cuộn/bộ lọc
      current.rows = restoredSheet.rows
          .map((r) => GradeStudentRow.fromJson(r.toJson()))
          .toList();
      current.isCommentOnly = restoredSheet.isCommentOnly;
      current.lastSyncedAt = restoredSheet.lastSyncedAt;
      await _svc.saveSheet(current);
      _sheetSyncVersion++;
      if (!mounted) return;
      setState(() {
        _sheet = current;
        if (_selectedSemester == 'HK1') _hk1Sheet = current;
        if (_selectedSemester == 'HK2') _hk2Sheet = current;
      });
    } else {
      await _svc.saveSheet(restoredSheet);
      _sheetSyncVersion++;
      if (!mounted) return;
      setState(() {
        _sheet = restoredSheet;
        if (_selectedSemester == 'HK1') _hk1Sheet = restoredSheet;
        if (_selectedSemester == 'HK2') _hk2Sheet = restoredSheet;
      });
    }
    _toast('Đã hoàn tác 100% bảng điểm về trạng thái trước khi cân đối.');
  }

  Widget _buildSubTabSwitcher({
    required Color cardBg,
    required Color borderColor,
    required ColorScheme cs,
    required bool isDark,
  }) {
    Widget tabBtn({
      required int index,
      required IconData icon,
      required String label,
    }) {
      final active = _activeSubTab == index;
      return Expanded(
        child: InkWell(
          onTap: () async {
            if (_activeSubTab != index) {
              await _commitPendingEditsBeforeAction();
              if (!mounted) return;
              setState(() => _activeSubTab = index);
            }
          },
          borderRadius: BorderRadius.circular(10),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
            decoration: BoxDecoration(
              color: active
                  ? cs.primary
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: active
                      ? cs.onPrimary
                      : (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569)),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: active
                          ? cs.onPrimary
                          : (isDark
                              ? const Color(0xFFCBD5E1)
                              : const Color(0xFF475569)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(10, 6, 10, 2),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          tabBtn(
            index: 0,
            icon: Icons.grid_on_rounded,
            label: 'Sổ điểm',
          ),
          const SizedBox(width: 4),
          tabBtn(
            index: 1,
            icon: Icons.balance_rounded,
            label: 'Cân đối & Đối chiếu',
          ),
        ],
      ),
    );
  }

  Widget _buildCalibrationSelectorBar({
    required Color cardBg,
    required Color borderColor,
    required bool isDark,
  }) {
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 4, 10, 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 24,
            child: DropdownButtonFormField<String>(
              value: _displayClasses.contains(_selectedClass)
                  ? _selectedClass
                  : null,
              isExpanded: true,
              iconSize: 18,
              dropdownColor: cardBg,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
              decoration: _compactFieldDecoration(
                label: 'Lớp',
                isDark: isDark,
                borderColor: borderColor,
              ),
              items: _displayClasses
                  .map((c) => DropdownMenuItem(
                        value: c,
                        child: Text(c, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v != null && v != _selectedClass) {
                  _selectedClass = v;
                  _saveLastPosition(resetScroll: true);
                  _loadCurrentSheet();
                }
              },
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            flex: 46,
            child: DropdownButtonFormField<String>(
              value: _displaySubjects.contains(_selectedSubject)
                  ? _selectedSubject
                  : _displaySubjects.first,
              isExpanded: true,
              iconSize: 18,
              dropdownColor: cardBg,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
              decoration: _compactFieldDecoration(
                label: 'Môn học',
                isDark: isDark,
                borderColor: borderColor,
              ),
              items: _displaySubjects
                  .map((m) => DropdownMenuItem(
                        value: m,
                        child: Text(m, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v != null && v != _selectedSubject) {
                  setState(() {
                    _selectedSubject = v;
                    _clampSelectedColsForSubject();
                    final subCls = _displayClasses;
                    if (subCls.isNotEmpty && !subCls.contains(_selectedClass)) {
                      _selectedClass = subCls.first;
                    }
                  });
                  _saveLastPosition(resetScroll: true);
                  _loadCurrentSheet();
                }
              },
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            flex: 24,
            child: DropdownButtonFormField<String>(
              value: const ['HK1', 'HK2', 'CN'].contains(_selectedSemester)
                  ? _selectedSemester
                  : 'HK1',
              isExpanded: true,
              iconSize: 18,
              dropdownColor: cardBg,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
              decoration: _compactFieldDecoration(
                label: 'HK',
                isDark: isDark,
                borderColor: borderColor,
              ),
              items: const [
                DropdownMenuItem(value: 'HK1', child: Text('HK1', maxLines: 1, overflow: TextOverflow.ellipsis)),
                DropdownMenuItem(value: 'HK2', child: Text('HK2', maxLines: 1, overflow: TextOverflow.ellipsis)),
                DropdownMenuItem(value: 'CN', child: Text('Cả năm', maxLines: 1, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) {
                if (v != null && v != _selectedSemester) {
                  _selectedSemester = v;
                  _saveLastPosition(resetScroll: true);
                  _loadCurrentSheet();
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheet = _sheet;
    final allRows = sheet?.rows ?? const <GradeStudentRow>[];
    final q = _searchQuery.trim().toLowerCase();
    final isSingleCol = _selectedColFilter != 'all';
    final minTxForFilter =
        TeacherGradebookService.minTxForSubject(_selectedSubject);
    final filtered = <int>[];
    for (int i = 0; i < allRows.length; i++) {
      final row = allRows[i];
      if (q.isNotEmpty && !row.hoTen.toLowerCase().contains(q)) {
        continue;
      }
      if (_filterOnlyUnscored && _selectedSemester != 'CN' && sheet != null) {
        if (isSingleCol) {
          if (_getRowColumnValue(row, _selectedColFilter).trim().isNotEmpty) {
            continue;
          }
        } else {
          if (row.hasCompleteSemesterScores(
            minTx: minTxForFilter,
            isCommentOnly: sheet.isCommentOnly,
          )) {
            continue;
          }
        }
      }
      filtered.add(i);
    }

    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final cardBg = theme.cardTheme.color ?? cs.surface;
    final borderColor = cs.outlineVariant.withValues(alpha: isDark ? 0.65 : 0.9);
    final mutedText =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    int scoredCount = 0;
    if (isSingleCol) {
      for (final r in allRows) {
        if (_getRowColumnValue(r, _selectedColFilter).trim().isNotEmpty) {
          scoredCount++;
        }
      }
    }

    return Column(
      children: [
        _buildSubTabSwitcher(
          cardBg: cardBg,
          borderColor: borderColor,
          cs: cs,
          isDark: isDark,
        ),
        Expanded(
          child: IndexedStack(
            index: _activeSubTab,
            children: [
              Column(
                children: [
        // ── Khối điều khiển gọn đẹp 3 hàng ──
        Container(
          margin: const EdgeInsets.fromLTRB(10, 8, 10, 4),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            children: [
              // Hàng 1: Lớp • Môn học • HK (thu gọn) + 2 nút Cài đặt & Tiện ích đưa lên trên
              Row(
                children: [
                  Expanded(
                    flex: 24,
                    child: DropdownButtonFormField<String>(
                      value: _displayClasses.contains(_selectedClass)
                          ? _selectedClass
                          : null,
                      isExpanded: true,
                      iconSize: 18,
                      dropdownColor: cardBg,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                      decoration: _compactFieldDecoration(
                        label: 'Lớp',
                        isDark: isDark,
                        borderColor: borderColor,
                      ),
                      items: _displayClasses
                          .map((c) => DropdownMenuItem(
                                value: c,
                                child: Text(c, maxLines: 1, overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null && v != _selectedClass) {
                          _selectedClass = v;
                          _saveLastPosition(resetScroll: true);
                          _loadCurrentSheet();
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    flex: 42,
                    child: DropdownButtonFormField<String>(
                      value: _displaySubjects.contains(_selectedSubject)
                          ? _selectedSubject
                          : _displaySubjects.first,
                      isExpanded: true,
                      iconSize: 18,
                      dropdownColor: cardBg,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                      decoration: _compactFieldDecoration(
                        label: 'Môn học',
                        isDark: isDark,
                        borderColor: borderColor,
                      ),
                      items: _displaySubjects
                          .map((m) => DropdownMenuItem(
                                value: m,
                                child: Text(m, maxLines: 1, overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null && v != _selectedSubject) {
                          setState(() {
                            _selectedSubject = v;
                            _clampSelectedColsForSubject();
                            final subCls = _displayClasses;
                            if (subCls.isNotEmpty && !subCls.contains(_selectedClass)) {
                              _selectedClass = subCls.first;
                            }
                          });
                          _saveLastPosition(resetScroll: true);
                          _loadCurrentSheet();
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    flex: 24,
                    child: DropdownButtonFormField<String>(
                      value: const ['HK1', 'HK2', 'CN'].contains(_selectedSemester)
                          ? _selectedSemester
                          : 'HK1',
                      isExpanded: true,
                      iconSize: 18,
                      dropdownColor: cardBg,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                      decoration: _compactFieldDecoration(
                        label: 'HK',
                        isDark: isDark,
                        borderColor: borderColor,
                      ),
                      items: const [
                        DropdownMenuItem(value: 'HK1', child: Text('HK1', maxLines: 1, overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 'HK2', child: Text('HK2', maxLines: 1, overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 'CN', child: Text('Cả năm', maxLines: 1, overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) {
                        if (v != null && v != _selectedSemester) {
                          _selectedSemester = v;
                          _saveLastPosition(resetScroll: true);
                          _loadCurrentSheet();
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 5),
                  IconButton(
                    tooltip: 'Tùy chọn giọng nói & kiểu điểm',
                    onPressed: _openVoiceSettingsSheet,
                    style: IconButton.styleFrom(
                      backgroundColor: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF1F5F9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: borderColor),
                      ),
                      padding: const EdgeInsets.all(7),
                      minimumSize: const Size(36, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.tune_rounded, size: 18),
                  ),
                  const SizedBox(width: 4),
                  PopupMenuButton<String>(
                    tooltip: 'Tiện ích sổ điểm',
                    onSelected: (act) {
                      switch (act) {
                        case 'stats':
                          _openGradeStatsSheet();
                          break;
                        case 'teaching_cfg':
                          _openTeachingAssignmentSheet();
                          break;
                        case 'ai':
                          _openOfflineRubricManager();
                          break;
                        case 'auto_nx':
                          _applyAutoComments();
                          break;
                        case 'rule_nx':
                          _openCommentRuleEditor();
                          break;
                        case 'excel':
                          _handleExportExcel();
                          break;
                        case 'undo_batch':
                          _confirmAndUndoLastBatch();
                          break;
                        case 'add_hs':
                          _addStudentDialog();
                          break;
                      }
                    },
                    itemBuilder: (ctx) => [
                      const PopupMenuItem(
                        value: 'stats',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.bar_chart_rounded,
                              color: Color(0xFF0D9488), size: 20),
                          title: Text('Thống kê xếp loại (Lớp & Khối)'),
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'teaching_cfg',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.school_rounded,
                              color: Color(0xFF0284C7), size: 20),
                          title: Text('Chọn môn & lớp đang dạy'),
                        ),
                      ),
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'ai',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.offline_bolt_rounded,
                              color: Color(0xFF7C3AED), size: 20),
                          title: Text(_offlineHwReady
                              ? 'Đáp án & AI Offline ✓'
                              : 'Đáp án & AI Offline'),
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'auto_nx',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.auto_fix_high_rounded,
                              color: Color(0xFF059669), size: 20),
                          title: Text('Tự động nhận xét'),
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'rule_nx',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.edit_note_rounded,
                              color: Color(0xFF0284C7), size: 20),
                          title: Text('Chỉnh mẫu nhận xét'),
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'excel',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.ios_share_rounded,
                              color: Color(0xFF0284C7), size: 20),
                          title: Text('Gửi bảng điểm (XLSX / PDF)'),
                        ),
                      ),
                      if (_canUndoLastBatch) ...[
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          value: 'undo_batch',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.undo_rounded,
                                color: Color(0xFFD97706), size: 20),
                            title: Text(
                              'Hoàn tác đợt nhập (${_lastBatchUndoItems.length} HS)',
                            ),
                          ),
                        ),
                      ],
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: 'add_hs',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.person_add_alt_1_rounded,
                              size: 20),
                          title: Text('Thêm học sinh thủ công'),
                        ),
                      ),
                    ],
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: borderColor),
                      ),
                      child: const Icon(Icons.more_vert_rounded, size: 19),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Hàng 2: Cột điểm rộng rãi (đủ hiển thị Cuối kỳ/Giữa kỳ) + Nhập + Đọc + Xuất file
              if (_selectedSemester == 'CN')
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 9),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: const Color(0xFF0D9488).withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          sheet?.isCommentOnly == true
                              ? 'Cả năm (TT 22): Lấy theo kết quả HK2'
                              : 'ĐTBmcn = (HK1 + 2×HK2) / 3',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF14B8A6),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Tooltip(
                      message: 'Đọc điểm cả năm cho học sinh nghe',
                      child: FilledButton.icon(
                        onPressed:
                            _ttsActive ? _stopReadingScores : _openReadScoresDialog,
                        style: FilledButton.styleFrom(
                          backgroundColor: _ttsActive
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF0284C7),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: Icon(
                          _ttsActive
                              ? Icons.stop_rounded
                              : Icons.volume_up_rounded,
                          size: 16,
                        ),
                        label: Text(
                          _ttsActive ? 'Dừng' : 'Đọc',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    FilledButton.icon(
                      onPressed: _applyAutoComments,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                      label: const Text(
                        'Tự động NX',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                )
              else
                Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _allFilterColKeys.contains(_selectedColFilter)
                          ? _selectedColFilter
                          : 'all',
                      isExpanded: true,
                      iconSize: 18,
                      dropdownColor: cardBg,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: isSingleCol
                            ? const Color(0xFF14B8A6)
                            : (isDark ? Colors.white : const Color(0xFF0F172A)),
                      ),
                      decoration: _compactFieldDecoration(
                        label: 'Cột điểm',
                        isDark: isDark,
                        borderColor: isSingleCol
                            ? const Color(0xFF0D9488).withValues(alpha: 0.7)
                            : borderColor,
                      ),
                      items: [
                        const DropdownMenuItem(value: 'all', child: Text('Tất cả', maxLines: 1, overflow: TextOverflow.ellipsis)),
                        for (int t = 1; t <= _effectiveTxCount; t++)
                          DropdownMenuItem(value: 'tx$t', child: Text('Cột TX$t', maxLines: 1, overflow: TextOverflow.ellipsis)),
                        const DropdownMenuItem(value: 'gk', child: Text('Giữa kỳ', maxLines: 1, overflow: TextOverflow.ellipsis)),
                        const DropdownMenuItem(value: 'ck', child: Text('Cuối kỳ', maxLines: 1, overflow: TextOverflow.ellipsis)),
                        const DropdownMenuItem(value: 'dtb', child: Text('ĐTB', maxLines: 1, overflow: TextOverflow.ellipsis)),
                        const DropdownMenuItem(value: 'nx', child: Text('NX', maxLines: 1, overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() {
                          _selectedColFilter = v;
                          if (_editableColKeys.contains(v)) {
                            _aiTargetCol = v;
                          }
                        });
                        _saveVoicePrefs();
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  Tooltip(
                    message: 'Nhập điểm bằng giọng nói',
                    child: FilledButton.icon(
                      onPressed: _voiceListening ? null : _startVoiceGradeEntry,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0D9488),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.mic_rounded, size: 16),
                      label: Text(
                        _voiceListening ? 'Nghe...' : 'Nhập',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Tooltip(
                    message: 'Đọc điểm cho học sinh nghe',
                    child: FilledButton.icon(
                      onPressed:
                          _ttsActive ? _stopReadingScores : _openReadScoresDialog,
                      style: FilledButton.styleFrom(
                        backgroundColor: _ttsActive
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF0284C7),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: Icon(
                        _ttsActive
                            ? Icons.stop_rounded
                            : Icons.volume_up_rounded,
                        size: 16,
                      ),
                      label: Text(
                        _ttsActive ? 'Dừng' : 'Đọc',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  IconButton(
                    tooltip: 'Gửi bảng điểm (XLSX / PDF)',
                    onPressed: _openGradeExportSheet,
                    style: IconButton.styleFrom(
                      backgroundColor: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF1F5F9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: borderColor),
                      ),
                      padding: const EdgeInsets.all(8),
                      minimumSize: const Size(38, 38),
                    ),
                    icon: const Icon(Icons.ios_share_rounded,
                        size: 18, color: Color(0xFF0284C7)),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Hàng 3: Tìm học sinh + Nút Tải / Đẩy vnEdu gọn
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 36,
                      child: TextField(
                        onChanged: (v) => setState(() => _searchQuery = v),
                        style: const TextStyle(fontSize: 12.5),
                        decoration: InputDecoration(
                          hintText: 'Tìm học sinh (${allRows.length} HS)...',
                          hintStyle:
                              TextStyle(fontSize: 12.5, color: mutedText),
                          prefixIcon:
                              const Icon(Icons.search_rounded, size: 17),
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 10),
                          filled: true,
                          fillColor: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: borderColor),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _actionPill(
                    icon: Icons.cloud_download_rounded,
                    label: 'Tải',
                    color: const Color(0xFF0284C7),
                    onTap: _syncing ? null : _handleDownloadFromVnEdu,
                  ),
                  const SizedBox(width: 5),
                  _actionPill(
                    icon: Icons.cloud_upload_rounded,
                    label: 'Đẩy',
                    color: const Color(0xFFD97706),
                    onTap: _syncing ? null : _handleUploadToVnEdu,
                  ),
                ],
              ),
            ],
          ),
        ),

        // ── Thanh trạng thái siêu gọn 1 dòng ──
        if (allRows.isNotEmpty || (sheet != null && sheet.lastSyncedAt.isNotEmpty))
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
            child: Row(
              children: [
                if (isSingleCol)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0D9488).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${_colLabel(_selectedColFilter)}: $scoredCount/${allRows.length} HS',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF14B8A6),
                      ),
                    ),
                  )
                else
                  Text(
                    _selectedSemester == 'CN'
                        ? '${allRows.length} HS • Tổng hợp Cả năm (TT 22/2021)'
                        : '${allRows.length} HS • $_effectiveTxCount ĐĐGtx (chuẩn $_minTxForCurrentSubject) • ${sheet?.isCommentOnly == true ? 'Đ/CĐ' : 'TT 22'}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: mutedText,
                    ),
                  ),
                const Spacer(),
                if (_selectedSemester != 'CN') ...[
                  if (_effectiveTxCount > _minTxForCurrentSubject) ...[
                    Tooltip(
                      message: 'Bớt 1 cột TX (tối thiểu $_minTxForCurrentSubject theo TT 22/2021)',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: _removeLastTxColumn,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 3),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF1E293B)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: borderColor),
                          ),
                          child: const Text(
                            '-TX',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFF59E0B),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  if (_effectiveTxCount < GradeStudentRow.maxTxCols) ...[
                    Tooltip(
                      message: 'Thêm cột điểm thường xuyên (tối đa ${GradeStudentRow.maxTxCols})',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: _addTxColumn,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0D9488)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: const Color(0xFF0D9488)
                                  .withValues(alpha: 0.45),
                            ),
                          ),
                          child: const Text(
                            '+TX',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF14B8A6),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                  ],
                ],
                if (_selectedSemester != 'CN' && allRows.isNotEmpty)
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _filterOnlyUnscored = !_filterOnlyUnscored;
                        });
                        _saveVoicePrefs();
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: _filterOnlyUnscored
                              ? const Color(0xFF0D9488)
                              : (isDark
                                  ? const Color(0xFF1E293B)
                                  : const Color(0xFFF1F5F9)),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                            color: _filterOnlyUnscored
                                ? const Color(0xFF14B8A6)
                                : borderColor,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _filterOnlyUnscored
                                  ? Icons.filter_alt_rounded
                                  : Icons.filter_alt_outlined,
                              size: 13,
                              color: _filterOnlyUnscored
                                  ? Colors.white
                                  : mutedText,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _filterOnlyUnscored
                                  ? 'Chưa có điểm (${filtered.length})'
                                  : 'Chưa có điểm',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: _filterOnlyUnscored
                                    ? Colors.white
                                    : mutedText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else if (sheet != null && sheet.lastSyncedAt.isNotEmpty)
                  Flexible(
                    child: Text(
                      sheet.lastSyncedAt,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: mutedText),
                    ),
                  ),
              ],
            ),
          ),

        // ── Thanh thống kê tỷ lệ xếp loại siêu gọn (chạm để mở theo Lớp & Khối) ──
        if (sheet != null && allRows.isNotEmpty)
          _buildCompactStatsStrip(
            sheet: sheet,
            isDark: isDark,
            cardBg: cardBg,
            borderColor: borderColor,
            mutedText: mutedText,
          ),

        if (_ttsActive)
          Container(
            margin: const EdgeInsets.fromLTRB(10, 2, 10, 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFF0284C7)
                  .withValues(alpha: isDark ? 0.22 : 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFF38BDF8).withValues(alpha: 0.65),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  _ttsPaused
                      ? Icons.pause_circle_filled_rounded
                      : Icons.volume_up_rounded,
                  size: 20,
                  color: const Color(0xFF38BDF8),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_ttsPaused ? 'Tạm dừng' : 'Đang đọc'} (${_ttsQueuePos + 1}/${_ttsQueue.length}) • ${_readingColumnTitle()}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF38BDF8),
                        ),
                      ),
                      if (_ttsCurrentLabel.isNotEmpty)
                        Text(
                          _ttsCurrentLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F172A),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                FilledButton.tonalIcon(
                  onPressed: _ttsPaused
                      ? _resumeReadingScores
                      : _pauseReadingScores,
                  style: FilledButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    minimumSize: const Size(0, 32),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  icon: Icon(
                    _ttsPaused
                        ? Icons.play_arrow_rounded
                        : Icons.pause_rounded,
                    size: 16,
                  ),
                  label: Text(
                    _ttsPaused ? 'Đọc tiếp' : 'Tạm dừng',
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Học sinh tiếp theo',
                  onPressed: _skipNextReadingScore,
                  style: IconButton.styleFrom(
                    padding: const EdgeInsets.all(6),
                    minimumSize: const Size(32, 32),
                  ),
                  icon: const Icon(Icons.skip_next_rounded, size: 19),
                ),
                IconButton(
                  tooltip: 'Dừng đọc',
                  onPressed: _stopReadingScores,
                  style: IconButton.styleFrom(
                    padding: const EdgeInsets.all(6),
                    minimumSize: const Size(32, 32),
                    foregroundColor: Colors.red.shade400,
                  ),
                  icon: const Icon(Icons.stop_circle_rounded, size: 20),
                ),
              ],
            ),
          ),

        if (_syncing) const LinearProgressIndicator(minHeight: 2.5),

        // ── Danh sách học sinh ──
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _filterOnlyUnscored && allRows.isNotEmpty && q.isEmpty
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.assignment_outlined,
                              size: 46,
                              color: _filterOnlyUnscored && allRows.isNotEmpty && q.isEmpty
                                  ? const Color(0xFF10B981)
                                  : mutedText,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              allRows.isEmpty
                                  ? 'Chưa có danh sách học sinh cho lớp này.\nBấm "Tải" từ vnEdu hoặc thêm học sinh thủ công.'
                                  : (_filterOnlyUnscored && q.isEmpty
                                      ? 'Tất cả học sinh đã có điểm ở mục đang chọn!'
                                      : 'Không tìm thấy học sinh khớp từ khóa.'),
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13, color: mutedText),
                            ),
                            if (_filterOnlyUnscored && allRows.isNotEmpty && q.isEmpty) ...[
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: () {
                                  setState(() => _filterOnlyUnscored = false);
                                  _saveVoicePrefs();
                                },
                                icon: const Icon(Icons.visibility_rounded, size: 17),
                                label: const Text('Hiện tất cả học sinh'),
                              ),
                            ],
                            if (allRows.isEmpty) ...[
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: _syncing
                                    ? null
                                    : _handleDownloadFromVnEdu,
                                icon: const Icon(Icons.cloud_download_rounded,
                                    size: 18),
                                label: const Text('Tải bảng điểm từ vnEdu'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : (_selectedSemester == 'CN' || !isSingleCol)
                      ? _buildVnEduGradebookTable(
                          sheet: sheet!,
                          allRows: allRows,
                          filtered: filtered,
                          isYearly: _selectedSemester == 'CN',
                          isDark: isDark,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          mutedText: mutedText,
                        )
                      : ListView.builder(
                        cacheExtent: 420,
                      padding: const EdgeInsets.fromLTRB(10, 4, 10, 20),
                      itemCount: filtered.length,
                      itemBuilder: (ctx, i) {
                        final idx = filtered[i];
                        final row = allRows[idx];
                        final minTx = TeacherGradebookService.minTxForSubject(
                            _selectedSubject);

                        // Chế độ Cả năm (CN) theo Điều 9 Thông tư 22/2021/TT-BGDĐT
                        if (_selectedSemester == 'CN') {
                          final ym =
                              _yearlyMetricsFor(row, sheet!.isCommentOnly);
                          final cnDtb = ym['cnDtb'] as double?;
                          final cnRating = ym['cnRating'] as String? ?? '';
                          final badgeColor = _dtbColor(cnDtb, cnRating);
                          final isTtsReading =
                              _ttsActive && _ttsCurrentRowIdx == idx;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            margin: const EdgeInsets.only(bottom: 7),
                            decoration: BoxDecoration(
                              color: isTtsReading
                                  ? const Color(0xFF0284C7)
                                      .withValues(alpha: isDark ? 0.2 : 0.1)
                                  : cardBg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isTtsReading
                                    ? const Color(0xFF38BDF8)
                                    : borderColor,
                                width: isTtsReading ? 1.6 : 1,
                              ),
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => _openSemesterCommentEditor(idx),
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(10, 8, 10, 9),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 26,
                                          height: 26,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: badgeColor
                                                .withValues(alpha: 0.14),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            '${idx + 1}',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: badgeColor,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                row.hoTen,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              if (row.ngaySinh.isNotEmpty)
                                                Text(
                                                  row.ngaySinh,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: mutedText,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 9, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: badgeColor
                                                .withValues(alpha: 0.16),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            sheet.isCommentOnly
                                                ? 'CN: ${ym['cnText']}'
                                                : 'CN ${ym['cnText']}',
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                              color: badgeColor,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        _scoreChip('HK1', '${ym['hk1Text']}',
                                            isDark: isDark),
                                        _scoreChip('HK2', '${ym['hk2Text']}',
                                            highlight: true, isDark: isDark),
                                        if (cnDtb != null)
                                          _scoreChip(
                                            'Mức',
                                            TeacherGradebookService
                                                .levelLabelForDtb(cnDtb),
                                            highlight: true,
                                            isDark: isDark,
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      row.nhanXet.isNotEmpty
                                          ? 'NX CN: ${row.nhanXet}'
                                          : 'Chạm để nhập nhận xét cả năm...',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontStyle: row.nhanXet.isEmpty
                                            ? FontStyle.italic
                                            : FontStyle.normal,
                                        color: mutedText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }

                        final isComplete = row.hasCompleteSemesterScores(
                            minTx: minTx, isCommentOnly: sheet!.isCommentOnly);
                        final dtb =
                            sheet.isCommentOnly ? null : row.computeDtb();
                        final rating = sheet.isCommentOnly
                            ? row.computeCommentRating(minTx: minTx)
                            : '';
                        final dtbLabel = sheet.isCommentOnly
                            ? (rating.isEmpty ? '—' : rating)
                            : (dtb == null
                                ? '—'
                                : (isComplete
                                    ? dtb.toStringAsFixed(1)
                                    : '~${dtb.toStringAsFixed(1)}'));
                        final badgeColor = _dtbColor(dtb, rating);

                        if (isSingleCol) {
                          final colVal = _getRowColumnValue(
                                  row, _selectedColFilter)
                              .trim();
                          final hasVal = colVal.isNotEmpty;
                          final isRowActive = _activeEditRowIdx == idx || (_ttsActive && _ttsCurrentRowIdx == idx);
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            margin: const EdgeInsets.only(bottom: 6),
                            decoration: BoxDecoration(
                              color: isRowActive
                                  ? const Color(0xFF0D9488)
                                      .withValues(alpha: isDark ? 0.16 : 0.08)
                                  : cardBg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isRowActive
                                    ? const Color(0xFF14B8A6)
                                    : borderColor,
                                width: isRowActive ? 1.6 : 1,
                              ),
                              boxShadow: isRowActive
                                  ? [
                                      BoxShadow(
                                        color: const Color(0xFF14B8A6)
                                            .withValues(alpha: 0.25),
                                        blurRadius: 8,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Material(
                              color: Colors.transparent,
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                splashColor: const Color(0xFF14B8A6)
                                    .withValues(alpha: 0.25),
                                highlightColor: const Color(0xFF14B8A6)
                                    .withValues(alpha: 0.12),
                                onTap: () => _selectedColFilter == 'nx' ? _openSemesterCommentEditor(idx) : _openQuickGradeEditor(idx),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 8),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 26,
                                        height: 26,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: (hasVal || isRowActive
                                                  ? const Color(0xFF0D9488)
                                                  : mutedText)
                                              .withValues(alpha: 0.16),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          '${idx + 1}',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                            color: hasVal || isRowActive
                                                ? const Color(0xFF14B8A6)
                                                : mutedText,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              row.hoTen,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            if (row.ngaySinh.isNotEmpty)
                                              Text(
                                                row.ngaySinh,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: mutedText,
                                                ),
                                              ),
                                            if (_selectedColFilter == 'nx')
                                              Padding(
                                                padding: const EdgeInsets.only(top: 2),
                                                child: Text(
                                                  row.nhanXet.trim().isNotEmpty
                                                      ? row.nhanXet.trim()
                                                      : 'Chạm để nhập nhận xét...',
                                                  maxLines: 2,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontStyle: row.nhanXet.trim().isEmpty
                                                        ? FontStyle.italic
                                                        : FontStyle.normal,
                                                    color: row.nhanXet.trim().isNotEmpty
                                                        ? (isDark
                                                            ? const Color(0xFFE2E8F0)
                                                            : const Color(0xFF1E293B))
                                                        : mutedText,
                                                  ),
                                                ),
                                              ),
                                            if (row.ghiChuTam.isNotEmpty)
                                              Text(
                                                row.ghiChuTam,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  fontStyle: FontStyle.italic,
                                                  color: Color(0xFFD97706),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      if (_selectedColFilter == 'nx')
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 9, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: hasVal
                                                ? const Color(0xFF0D9488)
                                                    .withValues(alpha: 0.16)
                                                : (isDark
                                                    ? const Color(0xFF0F172A)
                                                    : const Color(0xFFF8FAFC)),
                                            borderRadius:
                                                BorderRadius.circular(9),
                                            border: Border.all(
                                              color: hasVal
                                                  ? const Color(0xFF14B8A6)
                                                  : borderColor,
                                            ),
                                          ),
                                          child: Icon(
                                            hasVal
                                                ? Icons.edit_note_rounded
                                                : Icons.add_comment_outlined,
                                            size: 18,
                                            color: hasVal
                                                ? const Color(0xFF14B8A6)
                                                : mutedText,
                                          ),
                                        )
                                      else if (_selectedColFilter == 'dtb')
                                        Container(
                                          constraints:
                                              const BoxConstraints(minWidth: 56),
                                          alignment: Alignment.center,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: hasVal
                                                ? badgeColor.withValues(alpha: 0.16)
                                                : (isDark
                                                    ? const Color(0xFF0F172A)
                                                    : const Color(0xFFF8FAFC)),
                                            borderRadius:
                                                BorderRadius.circular(9),
                                            border: Border.all(
                                              color: hasVal
                                                  ? badgeColor
                                                  : borderColor,
                                            ),
                                          ),
                                          child: Text(
                                            hasVal ? colVal : '—',
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w800,
                                              color: hasVal
                                                  ? badgeColor
                                                  : mutedText,
                                            ),
                                          ),
                                        )
                                      else if (sheet!.isCommentOnly)
                                        _buildQuickCommentButtons(
                                          rowIdx: idx,
                                          colKey: _selectedColFilter,
                                          currentVal: colVal,
                                          isDark: isDark,
                                          borderColor: borderColor,
                                        )
                                      else
                                        AnimatedContainer(
                                          duration:
                                              const Duration(milliseconds: 160),
                                          constraints:
                                              const BoxConstraints(minWidth: 64),
                                          alignment: Alignment.center,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 5),
                                          decoration: BoxDecoration(
                                            color: isRowActive
                                                ? const Color(0xFF0D9488)
                                                : (hasVal
                                                    ? const Color(0xFF0D9488)
                                                        .withValues(alpha: 0.16)
                                                    : (isDark
                                                        ? const Color(0xFF0F172A)
                                                        : const Color(
                                                            0xFFF8FAFC))),
                                            borderRadius:
                                                BorderRadius.circular(9),
                                            border: Border.all(
                                              color: isRowActive || hasVal
                                                  ? const Color(0xFF14B8A6)
                                                  : borderColor,
                                              width: isRowActive ? 1.8 : 1,
                                            ),
                                          ),
                                          child: Text(
                                            hasVal ? colVal : '+ Nhập',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: isRowActive
                                                  ? Colors.white
                                                  : (hasVal
                                                      ? const Color(0xFF14B8A6)
                                                      : mutedText),
                                            ),
                                          ),
                                        ),
                                      const SizedBox(width: 2),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: 'Chấm bài 100% Offline',
                                        onPressed: () =>
                                            _startOfflineGradingForStudent(idx),
                                        icon: const Icon(
                                          Icons.document_scanner_rounded,
                                          size: 19,
                                          color: Color(0xFF7C3AED),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }

                        // Chế độ "Tất cả cột"
                        final isRowActive = _activeEditRowIdx == idx || (_ttsActive && _ttsCurrentRowIdx == idx);
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          margin: const EdgeInsets.only(bottom: 7),
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isRowActive
                                  ? const Color(0xFF14B8A6)
                                  : borderColor,
                              width: isRowActive ? 1.5 : 1,
                            ),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => _openQuickGradeEditor(idx),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(10, 8, 8, 9),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 26,
                                        height: 26,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: badgeColor
                                              .withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          '${idx + 1}',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                            color: badgeColor,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              row.hoTen,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            if (row.ngaySinh.isNotEmpty)
                                              Text(
                                                row.ngaySinh,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: mutedText,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      InkWell(
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: () =>
                                            _openSemesterCommentEditor(idx),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: badgeColor
                                                .withValues(alpha: 0.14),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                sheet.isCommentOnly
                                                    ? dtbLabel
                                                    : 'TB $dtbLabel',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800,
                                                  color: badgeColor,
                                                ),
                                              ),
                                              const SizedBox(width: 3),
                                              Icon(
                                                Icons.comment_outlined,
                                                size: 13,
                                                color: badgeColor,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: 'Chấm bài 100% Offline',
                                        onPressed: () =>
                                            _startOfflineGradingForStudent(idx),
                                        icon: const Icon(
                                          Icons.document_scanner_rounded,
                                          size: 19,
                                          color: Color(0xFF7C3AED),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 5,
                                    runSpacing: 5,
                                    children: [
                                      for (int t = 0; t < _effectiveTxCount; t++)
                                        _scoreChip(
                                          'TX${t + 1}',
                                          t < row.tx.length ? row.tx[t] : '',
                                          isDark: isDark,
                                          isActive: isRowActive &&
                                              _activeEditCol == 'tx${t + 1}',
                                          onTap: () => sheet!.isCommentOnly
                                              ? _quickCycleCommentScore(idx, 'tx${t + 1}')
                                              : _openQuickGradeEditor(
                                                  idx,
                                                  initialCol: 'tx${t + 1}'),
                                        ),
                                      _scoreChip('GK', row.gk,
                                          highlight: true,
                                          isDark: isDark,
                                          isActive: isRowActive &&
                                              _activeEditCol == 'gk',
                                          onTap: () => sheet!.isCommentOnly
                                              ? _quickCycleCommentScore(idx, 'gk')
                                              : _openQuickGradeEditor(
                                                  idx,
                                                  initialCol: 'gk')),
                                      _scoreChip('CK', row.ck,
                                          highlight: true,
                                          isDark: isDark,
                                          isActive: isRowActive &&
                                              _activeEditCol == 'ck',
                                          onTap: () => sheet!.isCommentOnly
                                              ? _quickCycleCommentScore(idx, 'ck')
                                              : _openQuickGradeEditor(
                                                  idx,
                                                  initialCol: 'ck')),
                                    ],
                                  ),
                                  if (row.nhanXet.isNotEmpty) ...[
                                    const SizedBox(height: 5),
                                    Text(
                                      'NX: ${row.nhanXet}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: mutedText,
                                      ),
                                    ),
                                  ],
                                  if (row.ghiChuTam.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      'Ghi chú: ${row.ghiChuTam}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontStyle: FontStyle.italic,
                                        color: Color(0xFFD97706),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
        ),
                ],
              ),
              Column(
                children: [
                  _buildCalibrationSelectorBar(
                    cardBg: cardBg,
                    borderColor: borderColor,
                    isDark: isDark,
                  ),
                  Expanded(
                    child: SoDiemCalibrationTab(
                      sheet: _sheet,
                      hk1Sheet: _hk1Sheet,
                      selectedClass: _selectedClass,
                      selectedSubject: _selectedSubject,
                      selectedSemester: _selectedSemester,
                      sheetVersion: _sheetSyncVersion,
                      isActive: _activeSubTab == 1,
                      availableSubjects: _displaySubjects,
                      onBridgeCall: widget.onBridgeCall,
                      onApplyCalibratedRows: _applyCalibratedRows,
                      onRestoreUndoSheet: _restoreCalibratedUndoSheet,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Bảng điểm dạng lưới vnEdu cho chế độ "Tất cả cột" (HK1 / HK2) và "Cả năm" (CN)
  /// Cột STT + Họ và tên cố định bên trái; các cột điểm, ĐTBmhk / TB Cả năm, Điểm thi lại & Nhận xét cuộn ngang.
  Widget _buildVnEduGradebookTable({
    required GradebookSheet sheet,
    required List<GradeStudentRow> allRows,
    required List<int> filtered,
    required bool isYearly,
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color mutedText,
  }) {
    const double headerH = 52.0;
    const double rowH = 44.0;
    const double sttW = 34.0;
    const double nameW = 132.0;
    const double leftPaneW = sttW + nameW;

    const double dobW = 86.0;
    // Cột Học kỳ (HK1/HK2): Ngày sinh | ĐĐGtx (TX1..TX<N> theo TT 22/2021 + thêm) | ĐĐGgk | ĐĐGck | ĐTBmhk | Nhận xét
    final int txCount = _effectiveTxCount;
    const double txW = 46.0;
    const double gkW = 54.0;
    const double ckW = 54.0;
    const double dtbW = 62.0;
    const double nxW = 220.0;
    final double semRightW = dobW + txW * txCount + gkW + ckW + dtbW + nxW;

    // Cột Cả năm (CN): Ngày sinh | TBHK 1 | TBHK 2 | TB Cả năm | Điểm thi lại | Ghi chú (Nhận xét)
    const double tbhkW = 66.0;
    const double tbcnW = 76.0;
    const double thiLaiW = 82.0;
    const double cnNxW = 220.0;
    const double yearlyRightW = dobW + tbhkW * 2 + tbcnW + thiLaiW + cnNxW;

    final double rightW = isYearly ? yearlyRightW : semRightW;
    final minTx = TeacherGradebookService.minTxForSubject(_selectedSubject);

    final headerBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
    final subHeaderBg = isDark ? const Color(0xFF172033) : const Color(0xFFEDF2F7);
    final gridLine = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    final zebraBg = isDark
        ? const Color(0xFF0F172A).withValues(alpha: 0.55)
        : const Color(0xFFF8FAFC);
    final headerTextStyle = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w800,
      color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF0F172A),
    );
    final subHeaderTextStyle = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
    );

    Widget headerCell(String title, double w, {double h = headerH}) {
      return Container(
        width: w,
        height: h,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: headerBg,
          border: Border(
            right: BorderSide(color: gridLine, width: 0.9),
            bottom: BorderSide(color: gridLine, width: 1.1),
          ),
        ),
        child: Text(
          title,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: headerTextStyle,
        ),
      );
    }

    Widget scoreCell({
      required String value,
      required double width,
      required bool isActive,
      required VoidCallback onTap,
      Color? textColor,
      bool bold = true,
      bool isCommentCol = false,
      String emptyHint = '',
    }) {
      final hasVal = value.trim().isNotEmpty;
      final isCd = sheet.isCommentOnly &&
          (value.trim().toUpperCase() == 'CĐ' ||
              value.trim().toUpperCase() == 'CD');
      final isDat =
          sheet.isCommentOnly && value.trim().toUpperCase() == 'Đ';
      final Color resolvedFg = isActive
          ? Colors.white
          : (textColor ??
              (isCd
                  ? const Color(0xFFEF4444)
                  : (isDat
                      ? const Color(0xFF10B981)
                      : (hasVal
                          ? (isDark ? Colors.white : const Color(0xFF0F172A))
                          : mutedText))));
      return Material(
        color: isActive ? const Color(0xFF0D9488) : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          splashColor: const Color(0xFF14B8A6).withValues(alpha: 0.3),
          highlightColor: const Color(0xFF14B8A6).withValues(alpha: 0.16),
          child: Container(
            width: width,
            height: rowH,
            alignment: isCommentCol ? Alignment.centerLeft : Alignment.center,
            padding: EdgeInsets.symmetric(horizontal: isCommentCol ? 7 : 3),
            decoration: BoxDecoration(
              border: Border(
                right: BorderSide(color: gridLine, width: 0.8),
                bottom: BorderSide(color: gridLine, width: 0.8),
                top: isActive
                    ? const BorderSide(color: Color(0xFF2DD4BF), width: 1.4)
                    : BorderSide.none,
                left: isActive
                    ? const BorderSide(color: Color(0xFF2DD4BF), width: 1.4)
                    : BorderSide.none,
              ),
            ),
            child: Text(
              hasVal ? value : emptyHint,
              maxLines: isCommentCol ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              textAlign: isCommentCol ? TextAlign.left : TextAlign.center,
              style: TextStyle(
                fontSize: isCommentCol ? 11.5 : 12.5,
                fontWeight: isCommentCol
                    ? (hasVal ? FontWeight.w500 : FontWeight.w400)
                    : (bold && hasVal ? FontWeight.w700 : FontWeight.w500),
                fontStyle: isCommentCol && !hasVal
                    ? FontStyle.italic
                    : FontStyle.normal,
                color: resolvedFg,
              ),
            ),
          ),
        ),
      );
    }

    Widget readonlyCell({
      required String value,
      required double width,
      Color? textColor,
      bool bold = true,
      double fontSize = 12,
    }) {
      return Container(
        width: width,
        height: rowH,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(color: gridLine, width: 0.8),
            bottom: BorderSide(color: gridLine, width: 0.8),
          ),
        ),
        child: Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
            color: textColor ??
                (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155)),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(8, 2, 8, 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: gridLine, width: 1),
      ),
      child: Row(
        children: [
          // ── CỘT TRÁI CỐ ĐỊNH: STT + Họ và tên ──
          SizedBox(
            width: leftPaneW,
            child: Column(
              children: [
                Row(
                  children: [
                    headerCell('STT', sttW),
                    headerCell('Họ và tên', nameW),
                  ],
                ),
                Expanded(
                  child: ListView.builder(
                        cacheExtent: 420,
                    controller: _tableLeftScrollCtrl,
                    itemCount: filtered.length,
                    itemExtent: rowH,
                    itemBuilder: (_, i) {
                      final idx = filtered[i];
                      final row = allRows[idx];
                      final isRowActive = _activeEditRowIdx == idx ||
                          (_ttsActive && _ttsCurrentRowIdx == idx);
                      final rowBg = isRowActive
                          ? const Color(0xFF0D9488)
                              .withValues(alpha: isDark ? 0.22 : 0.12)
                          : (i.isOdd ? zebraBg : cardBg);
                      return Material(
                        color: rowBg,
                        child: InkWell(
                          onTap: () => isYearly
                              ? _openSemesterCommentEditor(idx)
                              : _openQuickGradeEditor(idx),
                          child: Row(
                            children: [
                              Container(
                                width: sttW,
                                height: rowH,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  border: Border(
                                    right:
                                        BorderSide(color: gridLine, width: 0.8),
                                    bottom:
                                        BorderSide(color: gridLine, width: 0.8),
                                  ),
                                ),
                                child: Text(
                                  '${idx + 1}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: mutedText,
                                  ),
                                ),
                              ),
                              Container(
                                width: nameW,
                                height: rowH,
                                alignment: Alignment.centerLeft,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                decoration: BoxDecoration(
                                  border: Border(
                                    right: BorderSide(
                                        color: gridLine, width: 1.2),
                                    bottom:
                                        BorderSide(color: gridLine, width: 0.8),
                                  ),
                                ),
                                child: Text(
                                  row.hoTen,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.15,
                                    fontWeight: FontWeight.w700,
                                    color: isRowActive
                                        ? const Color(0xFF14B8A6)
                                        : null,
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
            ),
          ),

          // ── LƯỚI CỘT BÊN PHẢI CUỘN NGANG ──
          Expanded(
            child: SingleChildScrollView(
              controller: _tableHorizScrollCtrl,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: rightW,
                child: Column(
                  children: [
                    // Header bảng
                    if (isYearly)
                      Row(
                        children: [
                          headerCell('Ngày sinh', dobW),
                          headerCell('TBHK 1', tbhkW),
                          headerCell('TBHK 2', tbhkW),
                          headerCell('TB Cả năm', tbcnW),
                          headerCell('Điểm thi lại', thiLaiW),
                          headerCell('Ghi chú / Nhận xét', cnNxW),
                        ],
                      )
                    else
                      Row(
                        children: [
                          headerCell('Ngày sinh', dobW),
                          SizedBox(
                            width: txW * txCount,
                            height: headerH,
                            child: Column(
                              children: [
                                Container(
                                  width: txW * txCount,
                                  height: 24,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: headerBg,
                                    border: Border(
                                      right: BorderSide(
                                          color: gridLine, width: 0.9),
                                      bottom: BorderSide(
                                          color: gridLine, width: 0.9),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text('ĐĐGtx', style: headerTextStyle),
                                      if (txCount > minTx) ...[
                                        const SizedBox(width: 4),
                                        GestureDetector(
                                          onTap: _removeLastTxColumn,
                                          child: Container(
                                            width: 16,
                                            height: 16,
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFF59E0B)
                                                  .withValues(alpha: 0.2),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: const Icon(
                                              Icons.remove_rounded,
                                              size: 12,
                                              color: Color(0xFFF59E0B),
                                            ),
                                          ),
                                        ),
                                      ],
                                      if (txCount < GradeStudentRow.maxTxCols) ...[
                                        const SizedBox(width: 4),
                                        GestureDetector(
                                          onTap: _addTxColumn,
                                          child: Container(
                                            width: 16,
                                            height: 16,
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF0D9488)
                                                  .withValues(alpha: 0.22),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: const Icon(
                                              Icons.add_rounded,
                                              size: 12,
                                              color: Color(0xFF14B8A6),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                Row(
                                  children: [
                                    for (int t = 1; t <= txCount; t++)
                                      Container(
                                        width: txW,
                                        height: headerH - 24,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: subHeaderBg,
                                          border: Border(
                                            right: BorderSide(
                                                color: gridLine, width: 0.9),
                                            bottom: BorderSide(
                                                color: gridLine, width: 1.1),
                                          ),
                                        ),
                                        child: Text('TX$t',
                                            style: subHeaderTextStyle),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          headerCell('ĐĐGgk', gkW),
                          headerCell('ĐĐGck', ckW),
                          headerCell('ĐTBmhk', dtbW),
                          headerCell('Nhận xét', nxW),
                        ],
                      ),

                    // Dữ liệu từng học sinh
                    Expanded(
                      child: ListView.builder(
                        cacheExtent: 420,
                        controller: _tableRightScrollCtrl,
                        itemCount: filtered.length,
                        itemExtent: rowH,
                        itemBuilder: (_, i) {
                          final idx = filtered[i];
                          final row = allRows[idx];
                          final isRowActive = _activeEditRowIdx == idx ||
                              (_ttsActive && _ttsCurrentRowIdx == idx);
                          final rowBg = isRowActive
                              ? const Color(0xFF0D9488)
                                  .withValues(alpha: isDark ? 0.16 : 0.08)
                              : (i.isOdd ? zebraBg : cardBg);

                          if (isYearly) {
                            final ym =
                                _yearlyMetricsFor(row, sheet.isCommentOnly);
                            final cnDtb = ym['cnDtb'] as double?;
                            final cnRating = ym['cnRating'] as String? ?? '';
                            final cnColor = _dtbColor(cnDtb, cnRating);
                            return Container(
                              color: rowBg,
                              child: Row(
                                children: [
                                  readonlyCell(
                                    value: row.ngaySinh,
                                    width: dobW,
                                    bold: false,
                                    fontSize: 11.5,
                                    textColor: mutedText,
                                  ),
                                  readonlyCell(
                                    value: (ym['hk1Text'] ?? '').toString(),
                                    width: tbhkW,
                                  ),
                                  readonlyCell(
                                    value: (ym['hk2Text'] ?? '').toString(),
                                    width: tbhkW,
                                  ),
                                  readonlyCell(
                                    value: (ym['cnText'] ?? '').toString(),
                                    width: tbcnW,
                                    textColor: (ym['cnText'] ?? '')
                                            .toString()
                                            .isNotEmpty
                                        ? cnColor
                                        : mutedText,
                                  ),
                                  scoreCell(
                                    value: (ym['thiLaiText'] ?? '').toString(),
                                    width: thiLaiW,
                                    isActive: isRowActive &&
                                        _activeEditCol == 'thilai',
                                    onTap: () => _openRetestScoreEditor(idx),
                                  ),
                                  scoreCell(
                                    value: row.nhanXet,
                                    width: cnNxW,
                                    isActive:
                                        isRowActive && _activeEditCol == 'nx',
                                    isCommentCol: true,
                                    emptyHint: 'Chạm nhập nhận xét...',
                                    onTap: () =>
                                        _openSemesterCommentEditor(idx),
                                  ),
                                ],
                              ),
                            );
                          }

                          // Học kỳ 1 / Học kỳ 2: tính ĐTBmhk chuẩn Thông tư 22/2021 (chỉ hiện khi đủ đầu điểm)
                          final dtbOfficial = sheet.isCommentOnly
                              ? null
                              : row.computeDtb(
                                  requireComplete: true, minTx: minTx);
                          final ratingOfficial = sheet.isCommentOnly
                              ? row.computeCommentRating(
                                  requireComplete: true, minTx: minTx)
                              : '';
                          final dtbDisplay = sheet.isCommentOnly
                              ? ratingOfficial
                              : (dtbOfficial?.toStringAsFixed(1) ?? '');
                          final dtbColor =
                              _dtbColor(dtbOfficial, ratingOfficial);

                          void handleCellTap(String colKey) {
                            if (sheet.isCommentOnly) {
                              _quickCycleCommentScore(idx, colKey);
                            } else {
                              _openQuickGradeEditor(idx, initialCol: colKey);
                            }
                          }

                          return Container(
                            color: rowBg,
                            child: Row(
                              children: [
                                readonlyCell(
                                  value: row.ngaySinh,
                                  width: dobW,
                                  bold: false,
                                  fontSize: 11.5,
                                  textColor: mutedText,
                                ),
                                for (int t = 0; t < txCount; t++)
                                  scoreCell(
                                    value: t < row.tx.length ? row.tx[t] : '',
                                    width: txW,
                                    isActive: isRowActive &&
                                        _activeEditCol == 'tx${t + 1}',
                                    onTap: () => handleCellTap('tx${t + 1}'),
                                  ),
                                scoreCell(
                                  value: row.gk,
                                  width: gkW,
                                  isActive:
                                      isRowActive && _activeEditCol == 'gk',
                                  onTap: () => handleCellTap('gk'),
                                ),
                                scoreCell(
                                  value: row.ck,
                                  width: ckW,
                                  isActive:
                                      isRowActive && _activeEditCol == 'ck',
                                  onTap: () => handleCellTap('ck'),
                                ),
                                readonlyCell(
                                  value: dtbDisplay,
                                  width: dtbW,
                                  textColor: dtbDisplay.isNotEmpty
                                      ? dtbColor
                                      : mutedText,
                                ),
                                scoreCell(
                                  value: row.nhanXet,
                                  width: nxW,
                                  isActive:
                                      isRowActive && _activeEditCol == 'nx',
                                  isCommentCol: true,
                                  emptyHint: 'Chạm nhập nhận xét...',
                                  onTap: () => _openSemesterCommentEditor(idx),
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
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionPill({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _scoreChip(
    String label,
    String val, {
    bool highlight = false,
    bool isDark = false,
    bool isActive = false,
    VoidCallback? onTap,
  }) {
    final hasVal = val.trim().isNotEmpty;
    final bg = isActive
        ? const Color(0xFF0D9488)
        : (hasVal
            ? (highlight
                ? (isDark
                    ? const Color(0xFF1E3A8A).withValues(alpha: 0.45)
                    : const Color(0xFFDBEAFE))
                : (isDark
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFF1F5F9)))
            : (isDark
                ? const Color(0xFF0F172A).withValues(alpha: 0.45)
                : const Color(0xFFF8FAFC)));
    final bd = isActive
        ? const Color(0xFF2DD4BF)
        : (hasVal
            ? (highlight
                ? const Color(0xFF3B82F6).withValues(alpha: 0.5)
                : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)))
            : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)));
    final fg = isActive
        ? Colors.white
        : (hasVal
            ? (highlight
                ? (isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8))
                : (isDark ? const Color(0xFFE2E8F0) : const Color(0xFF0F172A)))
            : (isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8)));

    final content = AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: bd, width: isActive ? 1.6 : 1),
        boxShadow: isActive
            ? [
                BoxShadow(
                  color: const Color(0xFF14B8A6).withValues(alpha: 0.45),
                  blurRadius: 8,
                ),
              ]
            : null,
      ),
      child: Text(
        '$label: ${hasVal ? val : '—'}',
        style: TextStyle(
          fontSize: 11,
          fontWeight: (isActive || hasVal) ? FontWeight.w700 : FontWeight.w400,
          color: fg,
        ),
      ),
    );
    if (onTap == null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(7),
        ),
        child: content,
      );
    }
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        splashColor: const Color(0xFF14B8A6).withValues(alpha: 0.35),
        highlightColor: const Color(0xFF14B8A6).withValues(alpha: 0.2),
        child: content,
      ),
    );
  }
}


class _VoiceDraftEntry {
  String spokenName;
  List<int> candidates;
  int? studentIdx;
  bool selected;
  final int utteranceId;
  final int slotIndex;
  bool userEdited;
  final TextEditingController scoreCtrl;

  _VoiceDraftEntry({
    required this.spokenName,
    required this.candidates,
    required this.studentIdx,
    required String initialScore,
    required this.selected,
    this.utteranceId = 0,
    this.slotIndex = 0,
    this.userEdited = false,
  }) : scoreCtrl = TextEditingController(text: initialScore);

  void dispose() {
    scoreCtrl.dispose();
  }
}
