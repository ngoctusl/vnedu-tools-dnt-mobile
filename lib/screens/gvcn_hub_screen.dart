import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/vnedu_v2_api_service.dart';
import '../services/app_shared_data_store.dart';

/// Trợ lý GVCN 2.2 (Gói GVCN — 100% API xác thực + liên kết Điểm danh sống):
/// - Tab 1: Chốt Rèn luyện / Hạnh kiểm & Nhận xét Học bạ chuẩn TT 22 (đơn lẻ & hàng loạt cả lớp)
/// - Tab 2: Sổ Liên Lạc đột xuất lớp chủ nhiệm + mở nhanh Học bạ–SLL
/// - Tab 3: Chốt Báo ăn Bán trú tự động theo Điểm danh + Sổ cơm tháng + Y tế & Xuất Excel
class GvcnHubScreen extends StatefulWidget {
  final int openTrigger;
  final InAppWebViewController? Function() getWebController;
  final VoidCallback onOpenVnEduWeb;
  final Future<void> Function(String openClass, String title) onOpenVnEduModule;
  final VoidCallback? onOpenHocBaSllHub;

  const GvcnHubScreen({
    super.key,
    required this.openTrigger,
    required this.getWebController,
    required this.onOpenVnEduWeb,
    required this.onOpenVnEduModule,
    this.onOpenHocBaSllHub,
  });

  @override
  State<GvcnHubScreen> createState() => _GvcnHubScreenState();
}

class _GvcnHubScreenState extends State<GvcnHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  int _hocKy = AppSharedDataStore.instance.hocKy;
  int _seenDomainVer = -1;
  DateTime? _lastAttendanceSyncAt;

  int _currentDomainVer() {
    final s = AppSharedDataStore.instance;
    return s.domainVersion(SharedDataDomain.gvcn) +
        s.domainVersion(SharedDataDomain.students) +
        s.domainVersion(SharedDataDomain.soKet);
  }

  bool _loading = false;
  bool _hasLoaded = false;
  bool _saving = false;
  List<Map<String, dynamic>> _lopCnList = [];
  String? _error;

  String _activeLopId = '';
  String _activeLopName = '';
  List<Map<String, dynamic>> _students = [];
  List<Map<String, dynamic>> _nxGvbm = [];
  List<Map<String, dynamic>> _banTru = [];
  List<Map<String, dynamic>> _sucKhoe = [];

  final TextEditingController _sllCtrl = TextEditingController();

  // ── Đợt 1.1: Chốt Báo ăn Bán trú tự động theo Điểm danh + Sổ cơm tháng ──
  bool _countAllAsBoarding = false;
  final Set<String> _manualMealExcludedKeys = <String>{};
  final Set<String> _manualMealIncludedKeys = <String>{};
  Map<String, Map<String, dynamic>> _monthlyMealLog = {};
  String _loadedMealLogKey = '';

  // ── Đợt 1.2: Chốt Rèn luyện & Nhận xét TT22 hàng loạt cả lớp ──
  bool _batchMode = false;
  bool _batchGhiHocBa = true;
  bool _batchSaving = false;
  int _batchDone = 0;
  int _batchTotal = 0;
  String _batchCurrentName = '';
  final Set<String> _batchSelectedIds = <String>{};
  final Map<String, String> _batchLevels = <String, String>{};
  final Map<String, String> _batchRemarks = <String, String>{};
  final Set<String> _batchSavedIds = <String>{};

  static const Map<String, String> _tt22Suggestions = {
    'Tốt':
        'Chăm ngoan, lễ phép, chấp hành tốt nội quy nhà trường; tích cực tham gia hoạt động tập thể và đạt kết quả học tập tốt.',
    'Khá':
        'Có ý thức kỷ luật tốt, hòa đồng với bạn bè; cần phát huy tính tự giác hơn trong học tập để đạt kết quả cao hơn.',
    'Đạt':
        'Chấp hành cơ bản nội quy lớp học; cần rèn luyện thêm sự tập trung, đi học chuyên cần và tích cực tham gia hoạt động lớp.',
    'Chưa đạt':
        'Cần nghiêm túc rút kinh nghiệm trong việc chấp hành nội quy, chuyên cần và phối hợp chặt chẽ hơn với gia đình để tiến bộ.',
  };

  static const List<String> _gvcnSllTemplates = [
    'Thông báo: Hôm nay em nghỉ học chưa có phép. Đề nghị gia đình phối hợp kiểm tra và báo lại cho GVCN.',
    'Kính mời quý phụ huynh tham dự buổi họp phụ huynh sơ kết cuối kỳ của lớp đúng giờ.',
    'Tuần này em thực hiện tốt nề nếp và tích cực phát biểu xây dựng bài. Gia đình tiếp tục động viên em.',
  ];

  String _normName(String s) =>
      s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  String _studentId(Map<String, dynamic> hs, [int fallbackIdx = 0]) =>
      (hs['id'] ?? hs['hoc_sinh_id'] ?? 'idx_$fallbackIdx').toString();

  String _studentName(Map<String, dynamic> hs, [int fallbackIdx = 0]) =>
      (hs['ho_ten'] ?? hs['ten'] ?? 'Học sinh #$fallbackIdx').toString().trim();

  String _todayDisplayDate() {
    final now = DateTime.now();
    return '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
  }

  String _currentMonthKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}';
  }

  String _mealLogPrefKey() {
    final lopPart = _activeLopId.isNotEmpty
        ? _activeLopId
        : (_activeLopName.isNotEmpty ? _normName(_activeLopName) : 'default');
    return 'dnt_meal_log_${lopPart}_${_currentMonthKey()}';
  }

  Future<void> _loadMonthlyMealLog({bool force = false}) async {
    final key = _mealLogPrefKey();
    if (!force && _loadedMealLogKey == key) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      final parsed = <String, Map<String, dynamic>>{};
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is Map) {
              parsed[k.toString()] = Map<String, dynamic>.from(v);
            }
          });
        }
      }
      if (!mounted) return;
      setState(() {
        _monthlyMealLog = parsed;
        _loadedMealLogKey = key;
      });
    } catch (_) {}
  }

  Future<void> _persistMonthlyMealLog() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _mealLogPrefKey();
      await prefs.setString(key, jsonEncode(_monthlyMealLog));
      _loadedMealLogKey = key;
    } catch (_) {}
  }

  void _hydrateFromStore(AppSharedDataStore st) {
    final res = st.gvcnHomeroomData;
    if (res.isEmpty || res['ok'] != true) return;
    _hasLoaded = true;
    _lopCnList = _asMaps(res['lopCnList']);
    _activeLopId = (res['activeLopId'] ?? _activeLopId).toString();
    _activeLopName = (res['activeLopName'] ?? _activeLopName).toString();
    _students = _asMaps(res['students']);
    _nxGvbm = _asMaps(res['nxGvbm']);
    _banTru = _asMaps(res['banTru']);
    _sucKhoe = _asMaps(res['sucKhoe']);
    if (_banTru.isEmpty && _students.isNotEmpty) {
      _countAllAsBoarding = true;
    }
    _initBatchDefaults(preserveUserEdits: true);
  }

  static const int _kTabIndex = 23;
  int _lastStoreEpoch = AppSharedDataStore.instance.sessionEpoch;
  String _lastStoreNamHoc = AppSharedDataStore.instance.namHoc;
  bool _needsReload = false;
  bool _storeListenerAttached = false;

  void _resetScrollToTop() {
    final ctrl = PrimaryScrollController.maybeOf(context);
    if (ctrl != null && ctrl.hasClients) ctrl.jumpTo(0);
  }

  void _onActiveTabChanged() {
    if (!mounted) return;
    if (AppSharedDataStore.instance.activeTabIndex == _kTabIndex && _needsReload) {
      _needsReload = false;
      _resetScrollToTop();
      if (!_loading) _loadHomeroom();
    }
  }

  void _onSharedStoreChanged() {
    if (!mounted) return;
    final st = AppSharedDataStore.instance;
    final ctxChanged = _lastStoreEpoch != st.sessionEpoch ||
        _lastStoreNamHoc != st.namHoc ||
        _hocKy != st.hocKy;
    if (ctxChanged) {
      _lastStoreEpoch = st.sessionEpoch;
      _lastStoreNamHoc = st.namHoc;
      _hocKy = st.hocKy;
      _hasLoaded = false;
      _lopCnList = [];
      _students = [];
      _nxGvbm = [];
      _banTru = [];
      _sucKhoe = [];
      setState(() {});
      if (st.activeTabIndex != _kTabIndex) {
        _needsReload = true;
        return;
      }
      _needsReload = false;
      _resetScrollToTop();
      if (!_loading && widget.openTrigger > 0) {
        _loadHomeroom();
      }
      return;
    }
    bool changed = false;
    if (!_hasLoaded && st.gvcnHomeroomData.isNotEmpty) {
      _hydrateFromStore(st);
      changed = true;
    }
    if (_lastAttendanceSyncAt != st.attendanceSyncedAt) {
      _lastAttendanceSyncAt = st.attendanceSyncedAt;
      changed = true;
    }
    if (changed) {
      setState(() {});
      _loadMonthlyMealLog();
    }
  }

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    final st = AppSharedDataStore.instance;
    _hocKy = st.hocKy;
    _lastAttendanceSyncAt = st.attendanceSyncedAt;
    if (st.activeHomeroomLopId.isNotEmpty) {
      _activeLopId = st.activeHomeroomLopId;
      _activeLopName = st.activeHomeroomLopName;
    }
    _lastStoreEpoch = st.sessionEpoch;
    _lastStoreNamHoc = st.namHoc;
    _hydrateFromStore(st);
    st.addTabListener(_onActiveTabChanged);
    st.ensurePrefsLoaded().then((_) {
      if (!mounted) return;
      _lastStoreEpoch = st.sessionEpoch;
      _lastStoreNamHoc = st.namHoc;
      if (_hocKy != st.hocKy) {
        setState(() => _hocKy = st.hocKy);
      }
      if (!_storeListenerAttached) {
        st.addListener(_onSharedStoreChanged);
        _storeListenerAttached = true;
      }
    });
    _loadMonthlyMealLog();
  }

  @override
  void didUpdateWidget(covariant GvcnHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && widget.openTrigger > 0) {
      final ver = _currentDomainVer();
      final dirty = _seenDomainVer >= 0 && ver != _seenDomainVer;
      if ((_needsReload || _students.isEmpty || dirty) && !_loading) {
        if (_needsReload) {
          _needsReload = false;
          _resetScrollToTop();
        }
        _seenDomainVer = ver;
        _loadHomeroom();
      } else {
        _loadMonthlyMealLog();
      }
    }
  }

  @override
  void dispose() {
    AppSharedDataStore.instance.removeTabListener(_onActiveTabChanged);
    if (_storeListenerAttached) {
      AppSharedDataStore.instance.removeListener(_onSharedStoreChanged);
    }
    _tabCtrl.dispose();
    _sllCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _asMaps(dynamic raw) {
    if (raw is! List) return [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> _loadHomeroom({bool force = false, String? lopId}) async {
    final int reqEpoch = AppSharedDataStore.instance.sessionEpoch;
    setState(() {
      _loading = true;
      _error = null;
    });
    Map<String, dynamic> res;
    try {
      res = await VnEduV2ApiService.fetchGvcnHomeroomData(
        widget.getWebController(),
        hocKy: _hocKy,
        selectedLopId: lopId ?? (_activeLopId.isNotEmpty ? _activeLopId : null),
        force: force,
      );
    } catch (e) {
      if (mounted && AppSharedDataStore.instance.sessionEpoch == reqEpoch) {
        setState(() {
          _loading = false;
          _error = 'Lỗi tải dữ liệu lớp chủ nhiệm: $e';
        });
      }
      return;
    } finally {
      if (mounted && AppSharedDataStore.instance.sessionEpoch != reqEpoch && _loading) {
        setState(() => _loading = false);
      }
    }
    if (!mounted || AppSharedDataStore.instance.sessionEpoch != reqEpoch) return;
    if (res['ok'] != true) {
      setState(() {
        _loading = false;
        _error = (res['error'] ?? 'Không tải được dữ liệu lớp chủ nhiệm.').toString();
      });
      return;
    }
    setState(() {
      _loading = false;
      _hasLoaded = true;
      _lopCnList = _asMaps(res['lopCnList']);
      _activeLopId = (res['activeLopId'] ?? '').toString();
      _activeLopName = (res['activeLopName'] ?? '').toString();
      _students = _asMaps(res['students']);
      _nxGvbm = _asMaps(res['nxGvbm']);
      _banTru = _asMaps(res['banTru']);
      _sucKhoe = _asMaps(res['sucKhoe']);
      if (_banTru.isEmpty && _students.isNotEmpty) {
        _countAllAsBoarding = true;
      }
      _manualMealExcludedKeys.clear();
      _manualMealIncludedKeys.clear();
      _batchSavedIds.clear();
      _initBatchDefaults(preserveUserEdits: false);
    });
    AppSharedDataStore.instance.ingestGvcnHomeroom(res);
    await _loadMonthlyMealLog(force: true);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // ĐỢT 1.1: TÍNH BÁO ĂN BÁN TRÚ TỰ ĐỘNG TỪ ĐIỂM DANH + SỔ CƠM THÁNG
  // ═══════════════════════════════════════════════════════════════════════════

  bool _isAttendanceMatchingActiveClass(AppSharedDataStore st) {
    if (st.attendanceSyncedAt == null) return false;
    if (_activeLopId.isEmpty && _activeLopName.isEmpty) return true;
    if (_activeLopId.isNotEmpty &&
        st.attendanceLopId.isNotEmpty &&
        st.attendanceLopId == _activeLopId) {
      return true;
    }
    if (_activeLopName.isNotEmpty &&
        st.attendanceLopName.isNotEmpty &&
        _normName(st.attendanceLopName) == _normName(_activeLopName)) {
      return true;
    }
    return false;
  }

  List<Map<String, dynamic>> _effectiveBoardingRoster() {
    if (_banTru.isNotEmpty && !_countAllAsBoarding) return _banTru;
    if (_students.isNotEmpty && (_countAllAsBoarding || _banTru.isEmpty)) {
      return _students;
    }
    return _banTru;
  }

  _MealSummary _computeMealSummary() {
    final st = AppSharedDataStore.instance;
    final roster = _effectiveBoardingRoster();
    final matchedAttendance = _isAttendanceMatchingActiveClass(st);

    final attendanceAbsentByKey = <String, Map<String, String>>{};
    if (matchedAttendance) {
      for (final a in st.attendanceAbsentToday) {
        final k = _normName(a['name'] ?? '');
        if (k.isNotEmpty) attendanceAbsentByKey[k] = a;
      }
    }

    final excludedItems = <_MealCutItem>[];
    final keptAbsentItems = <_MealCutItem>[];

    if (roster.isNotEmpty) {
      for (int i = 0; i < roster.length; i++) {
        final hs = roster[i];
        final name = _studentName(hs, i + 1);
        final key = _normName(name);
        final att = attendanceAbsentByKey[key];
        final isAttAbsent = att != null;
        final isManualCut = _manualMealExcludedKeys.contains(key);
        final isManualKeep = _manualMealIncludedKeys.contains(key);

        if ((isAttAbsent && !isManualKeep) || isManualCut) {
          excludedItems.add(_MealCutItem(
            key: key,
            name: name,
            code: isAttAbsent ? (att['code'] ?? 'Nghỉ') : 'Cắt tay',
            kind: isAttAbsent ? (att['kind'] ?? 'other') : 'manual',
            fromAttendance: isAttAbsent,
          ));
        } else if (isAttAbsent && isManualKeep) {
          keptAbsentItems.add(_MealCutItem(
            key: key,
            name: name,
            code: att['code'] ?? 'Nghỉ',
            kind: att['kind'] ?? 'other',
            fromAttendance: true,
          ));
        }
      }
    } else if (matchedAttendance) {
      // Fallback nếu chưa tải GVCN nhưng đã mở Điểm danh
      for (final a in st.attendanceAbsentToday) {
        final name = (a['name'] ?? '').trim();
        final key = _normName(name);
        if (key.isEmpty) continue;
        if (_manualMealIncludedKeys.contains(key)) {
          keptAbsentItems.add(_MealCutItem(
            key: key,
            name: name,
            code: a['code'] ?? 'Nghỉ',
            kind: a['kind'] ?? 'other',
            fromAttendance: true,
          ));
        } else {
          excludedItems.add(_MealCutItem(
            key: key,
            name: name,
            code: a['code'] ?? 'Nghỉ',
            kind: a['kind'] ?? 'other',
            fromAttendance: true,
          ));
        }
      }
    }

    final registered = roster.isNotEmpty
        ? roster.length
        : (matchedAttendance ? st.attendanceTotalStudents : 0);
    final absentCount = excludedItems.length;
    final eating = (registered - absentCount).clamp(0, registered);
    final dateLabel = matchedAttendance && st.attendanceDateKey.isNotEmpty
        ? st.attendanceDateKey
        : _todayDisplayDate();
    final classLabel = _activeLopName.isNotEmpty
        ? _activeLopName
        : (st.attendanceLopName.isNotEmpty ? st.attendanceLopName : 'Chưa chọn lớp');

    return _MealSummary(
      classLabel: classLabel,
      dateLabel: dateLabel,
      registered: registered,
      absentCount: absentCount,
      eating: eating,
      totalStudents: _students.isNotEmpty
          ? _students.length
          : (matchedAttendance ? st.attendanceTotalStudents : 0),
      attendanceMatched: matchedAttendance,
      attendanceSyncedOtherClass:
          st.attendanceSyncedAt != null && !matchedAttendance,
      otherClassName: st.attendanceLopName,
      excludedItems: excludedItems,
      keptAbsentItems: keptAbsentItems,
    );
  }

  Future<void> _copyMealReport() async {
    final m = _computeMealSummary();
    final buf = StringBuffer()
      ..writeln('BÁO ĂN BÁN TRÚ LỚP ${m.classLabel} (${m.dateLabel}):')
      ..writeln('- Đăng ký bán trú: ${m.registered} HS (Sĩ số lớp: ${m.totalStudents})')
      ..writeln('- Nghỉ / Báo cắt cơm: ${m.absentCount} HS')
      ..writeln('=> TỔNG SUẤT ĂN THỰC TẾ: ${m.eating} suất');
    if (m.excludedItems.isNotEmpty) {
      final detail = m.excludedItems
          .map((e) => '${e.name} (${e.code})')
          .join(', ');
      buf.writeln('- Danh sách cắt cơm: $detail');
    } else {
      buf.writeln('- Đủ 100%, không có HS nghỉ.');
    }
    await Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Đã copy báo ăn lớp ${m.classLabel}: ${m.eating}/${m.registered} suất để dán vào Zalo!',
        ),
        backgroundColor: const Color(0xFF059669),
      ),
    );
  }

  Future<void> _saveTodayMealToMonthlyLog() async {
    final m = _computeMealSummary();
    if (m.registered <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Chưa có danh sách HS bán trú/lớp. Hãy bấm "Tải lớp chủ nhiệm" trước.'),
        ),
      );
      return;
    }
    final now = DateTime.now();
    final hhmm =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final entry = <String, dynamic>{
      'date': m.dateLabel,
      'lop': m.classLabel,
      'registered': m.registered,
      'absent': m.absentCount,
      'eating': m.eating,
      'absentNames': m.excludedItems.map((e) => '${e.name} (${e.code})').toList(),
      'savedAt': hhmm,
    };
    setState(() {
      _monthlyMealLog[m.dateLabel] = entry;
    });
    await _persistMonthlyMealLog();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Đã chốt sổ cơm ngày ${m.dateLabel}: ${m.eating} suất (lưu sổ tháng ${_currentMonthKey()}).',
        ),
        backgroundColor: const Color(0xFF059669),
      ),
    );
  }

  Future<void> _copyMonthlyMealSummary() async {
    if (_monthlyMealLog.isEmpty) return;
    final entries = _monthlyMealLog.values.toList()
      ..sort((a, b) => (a['date'] ?? '').toString().compareTo((b['date'] ?? '').toString()));
    int totalMeals = 0;
    int totalAbsent = 0;
    final buf = StringBuffer()
      ..writeln(
        'TỔNG HỢP SỔ CƠM BÁN TRÚ LỚP ${_activeLopName.isNotEmpty ? _activeLopName : "CN"} (Tháng ${_currentMonthKey()}):',
      );
    for (final e in entries) {
      final eating = (e['eating'] as num?)?.toInt() ?? 0;
      final reg = (e['registered'] as num?)?.toInt() ?? 0;
      final abs = (e['absent'] as num?)?.toInt() ?? 0;
      totalMeals += eating;
      totalAbsent += abs;
      buf.writeln('- ${e['date']}: $eating/$reg suất (cắt $abs)');
    }
    buf.writeln(
      '=> TỔNG CỘNG ${entries.length} ngày: $totalMeals suất ăn (tổng lượt cắt: $totalAbsent).',
    );
    await Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Đã copy tổng hợp sổ cơm tháng (${entries.length} ngày • $totalMeals suất)!'),
      ),
    );
  }

  Future<void> _openManualMealCutDialog() async {
    final roster = _effectiveBoardingRoster();
    if (roster.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Hãy tải lớp chủ nhiệm trước khi chọn HS cắt cơm.')),
      );
      return;
    }
    final tempExcluded = Set<String>.from(_manualMealExcludedKeys);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          title: const Text('Chọn thêm HS cắt cơm hôm nay', style: TextStyle(fontSize: 15)),
          content: SizedBox(
            width: double.maxFinite,
            height: 360,
            child: ListView.builder(
              itemCount: roster.length,
              itemBuilder: (_, i) {
                final name = _studentName(roster[i], i + 1);
                final key = _normName(name);
                final checked = tempExcluded.contains(key);
                return CheckboxListTile(
                  dense: true,
                  value: checked,
                  title: Text('${i + 1}. $name', style: const TextStyle(fontSize: 13.5)),
                  onChanged: (v) {
                    setDState(() {
                      if (v == true) {
                        tempExcluded.add(key);
                      } else {
                        tempExcluded.remove(key);
                      }
                    });
                  },
                );
              },
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Áp dụng')),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      setState(() {
        _manualMealExcludedKeys
          ..clear()
          ..addAll(tempExcluded);
      });
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // ĐỢT 1.2: CHỐT RÈN LUYỆN & NHẬN XÉT TT22 HÀNG LOẠT CẢ LỚP
  // ═══════════════════════════════════════════════════════════════════════════

  double _monthAbsenceForStudent(String name) {
    final st = AppSharedDataStore.instance;
    if (!_isAttendanceMatchingActiveClass(st)) return 0;
    return st.attendanceMonthAbsentByStudent[_normName(name)] ?? 0;
  }

  String _suggestConductByAbsence(double absMonth) {
    if (absMonth >= 6) return 'Đạt';
    if (absMonth >= 3) return 'Khá';
    return 'Tốt';
  }

  String _gvbmPreviewForStudent(String hsId) {
    final gvbmMatch = _nxGvbm
        .where((n) => (n['hoc_sinh_id'] ?? n['id'] ?? '').toString() == hsId)
        .toList();
    if (gvbmMatch.isEmpty) return '';
    return VnEduV2ApiService.cleanApiText(
      gvbmMatch.first['nhan_xet'] ?? gvbmMatch.first['nx'] ?? '',
    );
  }

  void _initBatchDefaults({bool preserveUserEdits = true}) {
    if (!preserveUserEdits) {
      _batchSelectedIds.clear();
      _batchLevels.clear();
      _batchRemarks.clear();
    }
    for (int i = 0; i < _students.length; i++) {
      final hs = _students[i];
      final id = _studentId(hs, i + 1);
      final name = _studentName(hs, i + 1);
      if (!preserveUserEdits || !_batchLevels.containsKey(id)) {
        final suggested = _suggestConductByAbsence(_monthAbsenceForStudent(name));
        _batchLevels[id] = suggested;
        _batchRemarks[id] = _tt22Suggestions[suggested] ?? '';
        _batchSelectedIds.add(id);
      }
    }
  }

  void _applyLevelToSelected(String level) {
    final tpl = _tt22Suggestions[level] ?? '';
    setState(() {
      for (final id in _batchSelectedIds) {
        final prevLvl = _batchLevels[id];
        final prevRemark = _batchRemarks[id] ?? '';
        _batchLevels[id] = level;
        if (prevRemark.isEmpty || prevRemark == _tt22Suggestions[prevLvl]) {
          _batchRemarks[id] = tpl;
        }
      }
    });
  }

  void _applyAutoSuggestByAbsence() {
    setState(() {
      for (int i = 0; i < _students.length; i++) {
        final hs = _students[i];
        final id = _studentId(hs, i + 1);
        if (!_batchSelectedIds.contains(id)) continue;
        final name = _studentName(hs, i + 1);
        final lvl = _suggestConductByAbsence(_monthAbsenceForStudent(name));
        _batchLevels[id] = lvl;
        _batchRemarks[id] = _tt22Suggestions[lvl] ?? '';
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã tự gợi ý mức Rèn luyện theo số buổi nghỉ tháng từ Điểm danh.'),
      ),
    );
  }

  Future<void> _editBatchRemarkForStudent(Map<String, dynamic> hs, int idx) async {
    final id = _studentId(hs, idx);
    final name = _studentName(hs, idx);
    final gvbmPreview = _gvbmPreviewForStudent(id);
    String lvl = _batchLevels[id] ?? 'Tốt';
    final ctrl = TextEditingController(
      text: _batchRemarks[id] ?? _tt22Suggestions[lvl] ?? '',
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          title: Text('Sửa nhận xét TT22\n$name', style: const TextStyle(fontSize: 15)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (gvbmPreview.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.blueGrey.withOpacity(0.10),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Nhận xét GVBM: $gvbmPreview',
                          style: const TextStyle(fontSize: 12),
                        ),
                        const SizedBox(height: 4),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () {
                            final cur = ctrl.text.trim();
                            ctrl.text = cur.isEmpty
                                ? gvbmPreview
                                : '$cur $gvbmPreview';
                          },
                          icon: const Icon(Icons.add_comment_rounded, size: 15),
                          label: const Text('Chèn NX GVBM', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Wrap(
                  spacing: 6,
                  children: _tt22Suggestions.keys.map((k) {
                    return ChoiceChip(
                      label: Text(k, style: const TextStyle(fontSize: 12)),
                      selected: lvl == k,
                      onSelected: (_) {
                        setDState(() {
                          lvl = k;
                          ctrl.text = _tt22Suggestions[k] ?? '';
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: ctrl,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Nhận xét GVCN',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cập nhật')),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      setState(() {
        _batchLevels[id] = lvl;
        _batchRemarks[id] = ctrl.text.trim();
      });
    }
    ctrl.dispose();
  }

  Future<void> _executeBatchSaveConduct() async {
    if (_batchSaving || _activeLopId.isEmpty) return;
    final targets = <Map<String, dynamic>>[];
    for (int i = 0; i < _students.length; i++) {
      final id = _studentId(_students[i], i + 1);
      if (_batchSelectedIds.contains(id)) {
        targets.add(_students[i]);
      }
    }
    if (targets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chưa chọn học sinh nào để chốt hàng loạt.')),
      );
      return;
    }

    final counts = <String, int>{'Tốt': 0, 'Khá': 0, 'Đạt': 0, 'Chưa đạt': 0};
    for (int i = 0; i < targets.length; i++) {
      final id = _studentId(targets[i], i + 1);
      final lvl = _batchLevels[id] ?? 'Tốt';
      counts[lvl] = (counts[lvl] ?? 0) + 1;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Xác nhận chốt hàng loạt (${targets.length} HS)',
          style: const TextStyle(fontSize: 15.5),
        ),
        content: Text(
          'Lớp: $_activeLopName • Học kỳ $_hocKy\n'
          'Ghi đồng bộ Học bạ: ${_batchGhiHocBa ? "Có" : "Không"}\n\n'
          '• Tốt: ${counts['Tốt']} HS\n'
          '• Khá: ${counts['Khá']} HS\n'
          '• Đạt: ${counts['Đạt']} HS\n'
          '• Chưa đạt: ${counts['Chưa đạt']} HS\n\n'
          'Hệ thống sẽ lưu tuần tự từng em lên vnEdu (tránh nghẽn phiên). Tiếp tục?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Chốt ngay')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _batchSaving = true;
      _batchDone = 0;
      _batchTotal = targets.length;
      _batchCurrentName = '';
    });

    int okCount = 0;
    int failCount = 0;
    final ctrl = widget.getWebController();

    for (int i = 0; i < targets.length; i++) {
      if (!mounted) break;
      final hs = targets[i];
      final hsId = _studentId(hs, i + 1);
      final hsName = _studentName(hs, i + 1);
      final lvl = _batchLevels[hsId] ?? 'Tốt';
      final remark = (_batchRemarks[hsId] ?? _tt22Suggestions[lvl] ?? '').trim();

      setState(() {
        _batchDone = i + 1;
        _batchCurrentName = hsName;
      });

      final res = await VnEduV2ApiService.saveGvcnConductAndRemark(
        ctrl,
        lopId: _activeLopId,
        hocSinhId: hsId,
        hocKy: _hocKy,
        hanhKiem: lvl,
        nhanXet: remark,
        ghiHocBa: _batchGhiHocBa,
      );
      if (res['ok'] == true) {
        okCount++;
        _batchSavedIds.add(hsId);
      } else {
        failCount++;
      }
      if (i + 1 < targets.length) {
        await Future.delayed(const Duration(milliseconds: 140));
      }
    }

    if (!mounted) return;
    setState(() {
      _batchSaving = false;
      _batchCurrentName = '';
    });

    if (okCount > 0) {
      AppSharedDataStore.instance.markDirty(SharedDataDomain.gvcn);
      AppSharedDataStore.instance.markDirty(SharedDataDomain.bgh);
      _seenDomainVer = _currentDomainVer();
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          failCount == 0
              ? 'Đã chốt thành công $okCount/${targets.length} HS lớp $_activeLopName lên vnEdu!'
              : 'Đã lưu $okCount/${targets.length} HS (lỗi $failCount HS — kiểm tra phiên vnEdu).',
        ),
        backgroundColor: failCount == 0 ? const Color(0xFF059669) : Colors.orange.shade800,
      ),
    );
  }

  Future<void> _openRemarkDialog(Map<String, dynamic> hs) async {
    final hsId = _studentId(hs);
    final hsName = _studentName(hs);
    final absMonth = _monthAbsenceForStudent(hsName);
    String selectedHk = _suggestConductByAbsence(absMonth);
    bool ghiHocBa = true;
    final ctrl = TextEditingController(text: _tt22Suggestions[selectedHk]);
    final gvbmPreview = _gvbmPreviewForStudent(hsId);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          title: Text('Chốt Rèn luyện & Học bạ\n$hsName', style: const TextStyle(fontSize: 15.5)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (absMonth > 0) ...[
                  Text(
                    'Điểm danh tháng: nghỉ ${absMonth == absMonth.roundToDouble() ? absMonth.toInt() : absMonth} buổi (gợi ý: $selectedHk)',
                    style: const TextStyle(fontSize: 12, color: Colors.orange),
                  ),
                  const SizedBox(height: 6),
                ],
                if (gvbmPreview.isNotEmpty) ...[
                  Text(
                    'Gom nhận xét GVBM: $gvbmPreview',
                    style: const TextStyle(fontSize: 12, color: Colors.blueGrey),
                  ),
                  const SizedBox(height: 8),
                ],
                Wrap(
                  spacing: 6,
                  children: _tt22Suggestions.keys.map((lvl) {
                    return ChoiceChip(
                      label: Text(lvl),
                      selected: selectedHk == lvl,
                      onSelected: (_) {
                        setDState(() {
                          selectedHk = lvl;
                          ctrl.text = _tt22Suggestions[lvl] ?? '';
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrl,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Nhận xét GVCN (chuẩn Thông tư 22)',
                    border: OutlineInputBorder(),
                  ),
                ),
                CheckboxListTile(
                  value: ghiHocBa,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ghi đồng bộ thẳng vào Học bạ', style: TextStyle(fontSize: 13)),
                  onChanged: (v) => setDState(() => ghiHocBa = v ?? true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Lưu lên vnEdu')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) {
      ctrl.dispose();
      return;
    }

    setState(() => _saving = true);
    final res = await VnEduV2ApiService.saveGvcnConductAndRemark(
      widget.getWebController(),
      lopId: _activeLopId,
      hocSinhId: hsId,
      hocKy: _hocKy,
      hanhKiem: selectedHk,
      nhanXet: ctrl.text.trim(),
      ghiHocBa: ghiHocBa,
    );
    ctrl.dispose();
    if (!mounted) return;
    setState(() => _saving = false);
    if (res['ok'] == true) {
      _batchSavedIds.add(hsId);
      AppSharedDataStore.instance.markDirty(SharedDataDomain.gvcn);
      AppSharedDataStore.instance.markDirty(SharedDataDomain.bgh);
      _seenDomainVer = _currentDomainVer();
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['ok'] == true
              ? 'Đã lưu Rèn luyện ($selectedHk) & Nhận xét cho $hsName.'
              : 'Lưu chưa thành công. Hãy kiểm tra phiên vnEdu.',
        ),
      ),
    );
  }

  Future<void> _sendGvcnSll() async {
    final text = _sllCtrl.text.trim();
    if (text.isEmpty || _activeLopId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Hãy tải lớp chủ nhiệm và nhập nội dung SLL trước.')),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Gửi SLL lớp $_activeLopName'),
        content: Text('Xác nhận gửi thông báo sau lên vnEdu?\n\n"$text"'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Gửi ngay')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _saving = true);
    final res = await VnEduV2ApiService.sendQuickSll(
      widget.getWebController(),
      mode: 'gvcn',
      lopId: _activeLopId,
      content: text,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (res['ok'] == true) {
      AppSharedDataStore.instance.markDirty(SharedDataDomain.gvcn);
      _seenDomainVer = _currentDomainVer();
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['ok'] == true
              ? 'Đã gửi SLL GVCN lớp $_activeLopName.'
              : 'Gửi SLL chưa thành công: ${res['error'] ?? res['status']}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = cs.primary;

    return Column(
      children: [
        Material(
          color: isDark ? cs.surfaceContainerHighest.withOpacity(0.35) : cs.surface,
          child: TabBar(
            controller: _tabCtrl,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: accent,
            unselectedLabelColor: cs.onSurfaceVariant,
            indicatorColor: accent,
            labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            tabs: const [
              Tab(icon: Icon(Icons.menu_book_rounded, size: 17), text: 'Hạnh kiểm & HB'),
              Tab(icon: Icon(Icons.mark_chat_unread_rounded, size: 17), text: 'SLL & SMS'),
              Tab(icon: Icon(Icons.restaurant_rounded, size: 17), text: 'Bán trú & Y tế'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildConductTab(cs, isDark, accent),
              _buildSllTab(cs, accent),
              _buildBoardingHealthTab(cs, isDark, accent),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildConductTab(ColorScheme cs, bool isDark, Color accent) {
    return RefreshIndicator(
      onRefresh: () => _loadHomeroom(force: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 88),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.school_rounded, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _activeLopName.isEmpty
                            ? 'Lớp chủ nhiệm (Chốt Hạnh kiểm & Học bạ)'
                            : 'Lớp chủ nhiệm: $_activeLopName (${_students.length} HS)',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                      ),
                    ),
                    DropdownButton<int>(
                      value: _hocKy,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: 1, child: Text('HK I')),
                        DropdownMenuItem(value: 2, child: Text('HK II')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _hocKy = v);
                          AppSharedDataStore.instance.setHocKy(v);
                          _loadHomeroom(force: true);
                        }
                      },
                    ),
                  ],
                ),
                if (_lopCnList.length > 1) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _lopCnList.any((l) => (l['id'] ?? l['lop_id'] ?? l['lop_hoc_id'] ?? '').toString() == _activeLopId)
                        ? _activeLopId
                        : (_lopCnList.first['id'] ?? _lopCnList.first['lop_id'] ?? _lopCnList.first['lop_hoc_id'] ?? '').toString(),
                    decoration: const InputDecoration(
                      labelText: 'Chọn lớp chủ nhiệm',
                      isDense: true,
                    ),
                    items: _lopCnList.map((l) {
                      final id = (l['id'] ?? l['lop_id'] ?? l['lop_hoc_id'] ?? '').toString();
                      final name = (l['ten'] ?? l['ten_lop'] ?? l['name'] ?? 'Lớp $id').toString();
                      return DropdownMenuItem(value: id, child: Text(name));
                    }).toList(),
                    onChanged: (v) {
                      if (v != null && v != _activeLopId) {
                        setState(() => _activeLopId = v);
                        final matched = _lopCnList.where((l) => (l['lop_id'] ?? l['id'] ?? '').toString() == v).toList();
                        final lname = matched.isNotEmpty ? (matched.first['ten_lop'] ?? matched.first['name'] ?? '').toString() : '';
                        AppSharedDataStore.instance.setActiveHomeroomClass(v, lname);
                        _loadHomeroom(force: true, lopId: v);
                      }
                    },
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _loading || _batchSaving ? null : () => _loadHomeroom(force: true),
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        icon: _loading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.sync_rounded, size: 18),
                        label: Text(_loading ? 'Đang tải...' : 'Tải lớp CN'),
                      ),
                    ),
                    if (_students.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(
                        onPressed: _batchSaving
                            ? null
                            : () {
                                setState(() {
                                  _batchMode = !_batchMode;
                                  if (_batchMode) {
                                    _initBatchDefaults(preserveUserEdits: true);
                                  }
                                });
                              },
                        icon: Icon(
                          _batchMode ? Icons.close_rounded : Icons.done_all_rounded,
                          size: 18,
                        ),
                        label: Text(_batchMode ? 'Đóng loạt' : 'Chốt cả lớp'),
                      ),
                    ],
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: TextStyle(color: cs.error, fontSize: 12.5)),
                ],
              ],
            ),
          ),
        ),
        if (_batchMode && _students.isNotEmpty) ...[
          const SizedBox(height: 10),
          _buildBatchControlCard(cs, isDark, accent),
        ],
        const SizedBox(height: 10),
        if (_students.isEmpty && !_loading)
          _emptyHint(
            cs,
            _hasLoaded
                ? 'Tài khoản hiện tại chưa được phân công chủ nhiệm lớp nào trong năm học này.'
                : 'Chưa tải danh sách học sinh lớp chủ nhiệm. Bấm "Tải lớp CN" sau khi đăng nhập vnEdu.',
          )
        else if (_batchMode)
          ..._students.asMap().entries.map((entry) => _buildBatchStudentCard(entry.key + 1, entry.value, cs, accent))
        else
          ..._students.asMap().entries.map((entry) {
            final idx = entry.key + 1;
            final hs = entry.value;
            final hsId = _studentId(hs, idx);
            final name = _studentName(hs, idx);
            final dob = (hs['ngay_sinh'] ?? '').toString();
            final absMonth = _monthAbsenceForStudent(name);
            final saved = _batchSavedIds.contains(hsId);
            final subParts = <String>[
              if (dob.isNotEmpty) 'NS: $dob',
              if (absMonth > 0)
                'Nghỉ tháng: ${absMonth == absMonth.roundToDouble() ? absMonth.toInt() : absMonth}b',
              if (saved) 'Đã lưu phiên này',
            ];
            return Card(
              margin: const EdgeInsets.only(bottom: 7),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: (saved ? Colors.green : accent).withOpacity(0.14),
                  child: saved
                      ? const Icon(Icons.check_rounded, color: Colors.green, size: 18)
                      : Text('$idx', style: TextStyle(color: accent, fontWeight: FontWeight.w800)),
                ),
                title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                subtitle: subParts.isEmpty
                    ? null
                    : Text(subParts.join(' • '), style: const TextStyle(fontSize: 12)),
                trailing: FilledButton.tonal(
                  onPressed: _saving ? null : () => _openRemarkDialog(hs),
                  child: const Text('Chốt RL', style: TextStyle(fontSize: 12)),
                ),
              ),
            );
          }),
      ],
      ),
    );
  }

  Widget _buildBatchControlCard(ColorScheme cs, bool isDark, Color accent) {
    final allSelected =
        _students.isNotEmpty && _batchSelectedIds.length == _students.length;
    return Card(
      color: accent.withOpacity(isDark ? 0.14 : 0.06),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.playlist_add_check_rounded, color: accent, size: 20),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Chốt hàng loạt TT22 (${_batchSelectedIds.length}/${_students.length} HS)',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                  ),
                ),
                TextButton(
                  onPressed: _batchSaving
                      ? null
                      : () {
                          setState(() {
                            if (allSelected) {
                              _batchSelectedIds.clear();
                            } else {
                              for (int i = 0; i < _students.length; i++) {
                                _batchSelectedIds.add(_studentId(_students[i], i + 1));
                              }
                            }
                          });
                        },
                  child: Text(allSelected ? 'Bỏ chọn' : 'Chọn tất cả'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.star_rounded, size: 15, color: Colors.green),
                  label: const Text('Đặt tất cả: Tốt', style: TextStyle(fontSize: 11.5)),
                  onPressed: _batchSaving ? null : () => _applyLevelToSelected('Tốt'),
                ),
                ActionChip(
                  avatar: const Icon(Icons.thumb_up_alt_rounded, size: 15, color: Colors.blue),
                  label: const Text('Khá', style: TextStyle(fontSize: 11.5)),
                  onPressed: _batchSaving ? null : () => _applyLevelToSelected('Khá'),
                ),
                ActionChip(
                  avatar: const Icon(Icons.check_circle_outline_rounded, size: 15, color: Colors.orange),
                  label: const Text('Đạt', style: TextStyle(fontSize: 11.5)),
                  onPressed: _batchSaving ? null : () => _applyLevelToSelected('Đạt'),
                ),
                ActionChip(
                  avatar: const Icon(Icons.auto_awesome_rounded, size: 15),
                  label: const Text('Gợi ý theo nghỉ tháng', style: TextStyle(fontSize: 11.5)),
                  onPressed: _batchSaving ? null : _applyAutoSuggestByAbsence,
                ),
              ],
            ),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _batchGhiHocBa,
              title: const Text(
                'Ghi đồng bộ thẳng vào Sổ Học bạ (TT22)',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              onChanged: _batchSaving
                  ? null
                  : (v) => setState(() => _batchGhiHocBa = v ?? true),
            ),
            if (_batchSaving) ...[
              LinearProgressIndicator(
                value: _batchTotal > 0 ? _batchDone / _batchTotal : null,
              ),
              const SizedBox(height: 6),
              Text(
                'Đang lưu $_batchDone/$_batchTotal — $_batchCurrentName...',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 6),
            ],
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _batchSaving || _batchSelectedIds.isEmpty
                    ? null
                    : _executeBatchSaveConduct,
                style: FilledButton.styleFrom(backgroundColor: accent),
                icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                label: Text(
                  _batchSaving
                      ? 'Đang lưu $_batchDone/$_batchTotal...'
                      : 'Lưu hàng loạt lên vnEdu (${_batchSelectedIds.length} HS)',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBatchStudentCard(
    int idx,
    Map<String, dynamic> hs,
    ColorScheme cs,
    Color accent,
  ) {
    final id = _studentId(hs, idx);
    final name = _studentName(hs, idx);
    final selected = _batchSelectedIds.contains(id);
    final lvl = _batchLevels[id] ?? 'Tốt';
    final remark = _batchRemarks[id] ?? _tt22Suggestions[lvl] ?? '';
    final absMonth = _monthAbsenceForStudent(name);
    final saved = _batchSavedIds.contains(id);
    final hasGvbm = _gvbmPreviewForStudent(id).isNotEmpty;

    return Card(
      margin: const EdgeInsets.only(bottom: 7),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 8, 10, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Checkbox(
                  visualDensity: VisualDensity.compact,
                  value: selected,
                  onChanged: _batchSaving
                      ? null
                      : (v) {
                          setState(() {
                            if (v == true) {
                              _batchSelectedIds.add(id);
                            } else {
                              _batchSelectedIds.remove(id);
                            }
                          });
                        },
                ),
                Expanded(
                  child: Text(
                    '$idx. $name',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (absMonth > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: Colors.orange.withOpacity(0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Nghỉ ${absMonth == absMonth.roundToDouble() ? absMonth.toInt() : absMonth}b',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.orange,
                      ),
                    ),
                  ),
                if (saved)
                  const Icon(Icons.check_circle_rounded, color: Colors.green, size: 18),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: hasGvbm ? 'Sửa nhận xét (có NX GVBM)' : 'Sửa nhận xét',
                  onPressed: _batchSaving ? null : () => _editBatchRemarkForStudent(hs, idx),
                  icon: Icon(
                    Icons.edit_note_rounded,
                    size: 20,
                    color: hasGvbm ? accent : cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 10),
              child: Wrap(
                spacing: 5,
                runSpacing: 4,
                children: const [
                  ['Tốt', 'Tốt'],
                  ['Khá', 'Khá'],
                  ['Đạt', 'Đạt'],
                  ['Chưa đạt', 'CĐ'],
                ].map((pair) {
                  final full = pair[0];
                  final shortLabel = pair[1];
                  return ChoiceChip(
                    label: Text(shortLabel, style: const TextStyle(fontSize: 11.5)),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    selected: lvl == full,
                    onSelected: _batchSaving
                        ? null
                        : (_) {
                            setState(() {
                              final prevLvl = _batchLevels[id];
                              final prevRem = _batchRemarks[id] ?? '';
                              _batchLevels[id] = full;
                              if (prevRem.isEmpty || prevRem == _tt22Suggestions[prevLvl]) {
                                _batchRemarks[id] = _tt22Suggestions[full] ?? '';
                              }
                            });
                          },
                  );
                }).toList(),
              ),
            ),
            if (remark.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 10, top: 4),
                child: Text(
                  remark,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontStyle: FontStyle.italic,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSllTab(ColorScheme cs, Color accent) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _activeLopName.isEmpty
                      ? 'Sổ Liên Lạc đột xuất GVCN'
                      : 'SLL đột xuất lớp $_activeLopName',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _gvcnSllTemplates.map((tpl) {
                    return ActionChip(
                      label: Text(
                        tpl.length > 36 ? '${tpl.substring(0, 36)}…' : tpl,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onPressed: () => setState(() => _sllCtrl.text = tpl),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _sllCtrl,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Nội dung tin nhắn gửi phụ huynh cả lớp',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _sendGvcnSll,
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        icon: const Icon(Icons.send_rounded, size: 18),
                        label: const Text('Gửi SLL lớp'),
                      ),
                    ),
                    if (widget.onOpenHocBaSllHub != null) ...[
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: widget.onOpenHocBaSllHub,
                        icon: const Icon(Icons.verified_user_rounded, size: 18),
                        label: const Text('Mở Học bạ–SLL'),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBoardingHealthTab(ColorScheme cs, bool isDark, Color accent) {
    final meal = _computeMealSummary();
    final logEntries = _monthlyMealLog.values.toList()
      ..sort((a, b) => (b['date'] ?? '').toString().compareTo((a['date'] ?? '').toString()));
    final monthTotalMeals = logEntries.fold<int>(
      0,
      (sum, e) => sum + ((e['eating'] as num?)?.toInt() ?? 0),
    );

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            _statPill('Đăng ký', '${meal.registered}', accent, isDark),
            const SizedBox(width: 6),
            _statPill('Nghỉ/Cắt', '${meal.absentCount}', Colors.deepOrange, isDark),
            const SizedBox(width: 6),
            _statPill('Ăn thực tế', '${meal.eating}', Colors.green, isDark),
            const SizedBox(width: 6),
            _statPill('Y tế', '${_sucKhoe.length}', Colors.teal, isDark),
          ],
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.restaurant_menu_rounded, color: accent, size: 20),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Chốt Báo ăn Bán trú (${meal.dateLabel})',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: (meal.attendanceMatched
                            ? Colors.green
                            : (meal.attendanceSyncedOtherClass ? Colors.orange : Colors.blueGrey))
                        .withOpacity(isDark ? 0.18 : 0.10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    meal.attendanceMatched
                        ? 'Đã nối Điểm danh lớp ${meal.classLabel}: tự trừ ${meal.absentCount} HS nghỉ/cắt cơm.'
                        : (meal.attendanceSyncedOtherClass
                            ? 'Điểm danh đang mở lớp ${meal.otherClassName} (khác $_activeLopName). Mở Điểm danh chọn đúng lớp để tự trừ.'
                            : 'Mở tiện ích Điểm danh để tự động trừ HS nghỉ P/K hôm nay (hoặc chọn cắt cơm tay bên dưới).'),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
                if (_students.isNotEmpty) ...[
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: _countAllAsBoarding || _banTru.isEmpty,
                    title: Text(
                      _banTru.isEmpty
                          ? 'Tính cả lớp ăn bán trú (${_students.length} HS — vnEdu chưa lập DS bán trú)'
                          : 'Tính cả lớp ăn bán trú (${_students.length} HS thay vì ${_banTru.length} HS trên vnEdu)',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    onChanged: _banTru.isEmpty
                        ? null
                        : (v) => setState(() => _countAllAsBoarding = v),
                  ),
                ],
                if (meal.excludedItems.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Danh sách cắt cơm hôm nay (${meal.excludedItems.length} HS — chạm để giữ suất):',
                    style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: meal.excludedItems.map((item) {
                      final color = item.kind == 'unexcused'
                          ? Colors.red
                          : (item.kind == 'excused' ? Colors.orange : Colors.purple);
                      return InputChip(
                        label: Text(
                          '${item.name} (${item.code})',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                        avatar: CircleAvatar(
                          backgroundColor: color.withOpacity(0.18),
                          child: Icon(Icons.no_meals_rounded, size: 13, color: color),
                        ),
                        onPressed: () {
                          setState(() {
                            if (item.fromAttendance) {
                              _manualMealIncludedKeys.add(item.key);
                            }
                            _manualMealExcludedKeys.remove(item.key);
                          });
                        },
                      );
                    }).toList(),
                  ),
                ],
                if (meal.keptAbsentItems.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'HS nghỉ buổi sáng nhưng vẫn ăn trưa (${meal.keptAbsentItems.length} HS — chạm để cắt lại):',
                    style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: meal.keptAbsentItems.map((item) {
                      return ActionChip(
                        label: Text(
                          '${item.name} (${item.code} • vẫn ăn)',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        onPressed: () {
                          setState(() {
                            _manualMealIncludedKeys.remove(item.key);
                          });
                        },
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _copyMealReport,
                      style: FilledButton.styleFrom(backgroundColor: accent),
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: const Text('Copy báo ăn Zalo'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _saveTodayMealToMonthlyLog,
                      icon: const Icon(Icons.save_alt_rounded, size: 17),
                      label: const Text('Chốt & Lưu sổ tháng'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _openManualMealCutDialog,
                      icon: const Icon(Icons.person_remove_alt_1_rounded, size: 17),
                      label: const Text('Cắt cơm tay'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.calendar_month_rounded, size: 19, color: Colors.green),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Sổ cơm tháng ${_currentMonthKey()} (${logEntries.length} ngày • $monthTotalMeals suất)',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                      ),
                    ),
                    if (logEntries.isNotEmpty)
                      TextButton.icon(
                        onPressed: _copyMonthlyMealSummary,
                        icon: const Icon(Icons.copy_all_rounded, size: 16),
                        label: const Text('Copy tháng', style: TextStyle(fontSize: 12)),
                      ),
                  ],
                ),
                if (logEntries.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Chưa có ngày nào được chốt trong tháng này. Bấm "Chốt & Lưu sổ tháng" sau khi điểm danh mỗi sáng để tự cộng dồn cuối tháng.',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                  )
                else
                  ...logEntries.take(15).map((e) {
                    final dateStr = (e['date'] ?? '').toString();
                    final eating = (e['eating'] as num?)?.toInt() ?? 0;
                    final reg = (e['registered'] as num?)?.toInt() ?? 0;
                    final abs = (e['absent'] as num?)?.toInt() ?? 0;
                    final savedAt = (e['savedAt'] ?? '').toString();
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor: Colors.green.withOpacity(0.14),
                        child: Text(
                          '$eating',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Colors.green,
                          ),
                        ),
                      ),
                      title: Text(
                        '$dateStr • $eating/$reg suất (cắt $abs)',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                      subtitle: savedAt.isEmpty
                          ? null
                          : Text('Chốt lúc $savedAt', style: const TextStyle(fontSize: 11.5)),
                      trailing: IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        onPressed: () async {
                          setState(() => _monthlyMealLog.remove(dateStr));
                          await _persistMonthlyMealLog();
                        },
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Mở nhanh phân hệ vnEdu & Xuất Excel GVCN',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(
                        VnEduV2ApiService.kModBaoAnBanTru,
                        'Quản lý bữa ăn bán trú',
                      ),
                      icon: const Icon(Icons.restaurant_menu_rounded, size: 17),
                      label: const Text('Báo ăn vnEdu'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(
                        VnEduV2ApiService.kModYTe,
                        'Y tế học đường',
                      ),
                      icon: const Icon(Icons.medical_services_outlined, size: 17),
                      label: const Text('Y tế'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(
                        VnEduV2ApiService.kModNeNep,
                        'Sổ Nề nếp',
                      ),
                      icon: const Icon(Icons.fact_check_rounded, size: 17),
                      label: const Text('Sổ Nề nếp'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final callName = AppSharedDataStore.instance.capHoc == 1
                            ? 'app.sochunhiemTH.serv.exportExcelTH.exportExcelTH'
                            : 'app.sochunhiem.serv.exportExcelSoChuNhiem.exportExcel';
                        final r = await VnEduV2ApiService.triggerVnEduExport(
                          widget.getWebController(),
                          callName: callName,
                          extraParams: {'lop_id': _activeLopId, 'hoc_ky': _hocKy},
                        );
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              r['ok'] == true
                                  ? 'Đang tải Excel Sổ chủ nhiệm từ vnEdu...'
                                  : 'Chưa xuất được Excel — hãy mở tab vnEdu trước.',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.table_view_rounded, size: 17),
                      label: const Text('Xuất Excel Sổ CN'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final r = await VnEduV2ApiService.triggerVnEduExport(
                          widget.getWebController(),
                          callName: 'app.diemdanh.ly_so_nghi_excel',
                          extraParams: {'lop_id': _activeLopId},
                        );
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              r['ok'] == true
                                  ? 'Đang tải Excel Lý do nghỉ học từ vnEdu...'
                                  : 'Chưa xuất được Excel — hãy mở tab vnEdu trước.',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.download_rounded, size: 17),
                      label: const Text('Excel Lý do nghỉ'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_banTru.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Danh sách học sinh bán trú trên vnEdu (${_banTru.length})',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
          ),
          const SizedBox(height: 6),
          ..._banTru.take(30).map((hs) => Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.lunch_dining_rounded, color: accent),
                  title: Text(
                    (hs['ho_ten'] ?? hs['ten'] ?? 'Học sinh bán trú').toString(),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              )),
        ],
        if (_sucKhoe.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Chỉ số sức khỏe gần nhất (${_sucKhoe.length})',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
          ),
          const SizedBox(height: 6),
          ..._sucKhoe.take(25).map((sk) {
            final name = (sk['ho_ten'] ?? sk['ten'] ?? 'Học sinh').toString();
            final detail = [
              if (sk['chieu_cao'] != null) 'Cao: ${sk['chieu_cao']}cm',
              if (sk['can_nang'] != null) 'Nặng: ${sk['can_nang']}kg',
              if (sk['bmi'] != null) 'BMI: ${sk['bmi']}',
            ].join(' • ');
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.monitor_heart_outlined, color: Colors.teal),
                title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: detail.isEmpty ? null : Text(detail),
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _statPill(String label, String val, Color color, bool isDark) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withOpacity(isDark ? 0.18 : 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.28)),
        ),
        child: Column(
          children: [
            Text(val, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: color)),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyHint(ColorScheme cs, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
      ),
    );
  }
}

class _MealCutItem {
  final String key;
  final String name;
  final String code;
  final String kind;
  final bool fromAttendance;

  const _MealCutItem({
    required this.key,
    required this.name,
    required this.code,
    required this.kind,
    required this.fromAttendance,
  });
}

class _MealSummary {
  final String classLabel;
  final String dateLabel;
  final int registered;
  final int absentCount;
  final int eating;
  final int totalStudents;
  final bool attendanceMatched;
  final bool attendanceSyncedOtherClass;
  final String otherClassName;
  final List<_MealCutItem> excludedItems;
  final List<_MealCutItem> keptAbsentItems;

  const _MealSummary({
    required this.classLabel,
    required this.dateLabel,
    required this.registered,
    required this.absentCount,
    required this.eating,
    required this.totalStudents,
    required this.attendanceMatched,
    required this.attendanceSyncedOtherClass,
    required this.otherClassName,
    required this.excludedItems,
    required this.keptAbsentItems,
  });
}
