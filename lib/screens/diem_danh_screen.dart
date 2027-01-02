import 'package:flutter/material.dart';
import '../services/app_shared_data_store.dart';
import '../services/student_avatar_cache.dart';
import 'package:flutter/services.dart';
import '../services/attendance_schedule_service.dart';
import '../services/auto_activity_log_service.dart';

class _DdKhoi {
  final String id;
  final String ten;
  const _DdKhoi({required this.id, required this.ten});
}

class _DdLop {
  final String id;
  final String khoi;
  final String ten;
  final bool is2Buoi;
  final String gvcn;
  const _DdLop({
    required this.id,
    required this.khoi,
    required this.ten,
    this.is2Buoi = false,
    this.gvcn = '',
  });
}

class _DdMonth {
  final String id;
  final String label;
  const _DdMonth({required this.id, required this.label});
}

class _DdDay {
  final int day;
  final String weekday;
  final bool editable;
  final bool locked;
  final bool isToday;
  final bool isSat;
  final bool isSun;
  const _DdDay({
    required this.day,
    required this.weekday,
    required this.editable,
    required this.locked,
    required this.isToday,
    required this.isSat,
    required this.isSun,
  });
}

class _DdCell {
  final String name;
  final String value;
  final bool editable;
  final String title;
  const _DdCell({
    required this.name,
    required this.value,
    required this.editable,
    required this.title,
  });
}

class _DdStudent {
  final int stt;
  final String maHs;
  final String hoTen;
  final String ngaySinh;
  final String attId;
  final double totalTs;
  final double totalP;
  final double totalK;
  final double totalBoTiet;
  final Map<int, _DdCell> cells;

  const _DdStudent({
    required this.stt,
    required this.maHs,
    required this.hoTen,
    required this.ngaySinh,
    required this.attId,
    required this.totalTs,
    required this.totalP,
    required this.totalK,
    required this.totalBoTiet,
    required this.cells,
  });
}

class DiemDanhScreen extends StatefulWidget {
  final int openTrigger;
  final Future<Map<String, dynamic>> Function(
    String action,
    Map<String, dynamic> payload,
  ) onBridgeCall;
  final VoidCallback onOpenVnEduWeb;
  final Map<String, dynamic>? pendingFaceSync;
  final int faceSyncTrigger;

  const DiemDanhScreen({
    super.key,
    required this.openTrigger,
    required this.onBridgeCall,
    required this.onOpenVnEduWeb,
    this.pendingFaceSync,
    this.faceSyncTrigger = 0,
  });

  @override
  State<DiemDanhScreen> createState() => _DiemDanhScreenState();
}

class _DiemDanhScreenState extends State<DiemDanhScreen> {
  final ScrollController _dayScrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();

  bool _hasInitialized = false;
  bool _loadingInit = false;
  bool _loadingTable = false;
  bool _saving = false;
  bool _runningDueNow = false;
  String _error = '';

  List<_DdKhoi> _khois = [];
  List<_DdLop> _lops = [];
  List<_DdMonth> _months = [];
  String _homeroomLopId = '';

  String _selectedKhoiId = '';
  String _selectedLopId = '';
  String _selectedMonthId = '';

  String _gvcnName = '';
  String _quyenHan = '';
  bool _canEdit = false;
  Map<String, String> _hiddenFields = {};
  List<_DdDay> _days = [];
  List<_DdStudent> _students = [];

  int _selectedDay = 1;
  final Map<String, String> _pendingChanges = {};

  // Hẹn giờ tự nhập điểm danh (cho ngày tới hoặc cùng ngày trước giờ hẹn)
  AttendanceScheduleSettings _scheduleSettings =
      const AttendanceScheduleSettings();
  List<ScheduledAttendanceEntry> _scheduledEntries = [];

  String _searchQuery = '';
  String _filterMode = 'all'; // all, absent_day, absent_month, unsaved
  int _lastHandledFaceSyncTrigger = 0;
  Map<String, dynamic>? _queuedFaceSync;

  static const int _kTabIndex = 13;
  int _lastStoreEpoch = AppSharedDataStore.instance.sessionEpoch;
  String _lastStoreNamHoc = AppSharedDataStore.instance.namHoc;
  int _lastStoreHocKy = AppSharedDataStore.instance.hocKy;
  bool _needsReload = false;

  void _resetScrollToTop() {
    if (_dayScrollController.hasClients) _dayScrollController.jumpTo(0);
    final ctrl = PrimaryScrollController.maybeOf(context);
    if (ctrl != null && ctrl.hasClients) ctrl.jumpTo(0);
  }

  void _onActiveTabChanged() {
    if (!mounted) return;
    if (AppSharedDataStore.instance.activeTabIndex == _kTabIndex && _needsReload) {
      _needsReload = false;
      _resetScrollToTop();
      _initData();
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
      setState(() {
        _lops = [];
        _students = [];
      });
      if (st.activeTabIndex != _kTabIndex) {
        _needsReload = true;
        return;
      }
      _needsReload = false;
      _resetScrollToTop();
      if (widget.openTrigger > 0) _initData();
    }
  }

  @override
  void initState() {
    super.initState();
    AppSharedDataStore.instance.addTabListener(_onActiveTabChanged);
    AppSharedDataStore.instance.addListener(_onSharedStoreChanged);
    StudentAvatarCache.instance.ensureLoaded();
    _loadScheduleState();
    if (widget.openTrigger > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _initData());
    }
  }

  @override
  void didUpdateWidget(covariant DiemDanhScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final hasNewFaceSync = widget.faceSyncTrigger > 0 &&
        widget.faceSyncTrigger != _lastHandledFaceSyncTrigger &&
        widget.pendingFaceSync != null;
    if (hasNewFaceSync) {
      _lastHandledFaceSyncTrigger = widget.faceSyncTrigger;
      _queuedFaceSync = Map<String, dynamic>.from(widget.pendingFaceSync!);
    }
    if (widget.openTrigger != oldWidget.openTrigger || hasNewFaceSync) {
      if (_needsReload) {
        _needsReload = false;
        _resetScrollToTop();
      }
      _loadScheduleState();
      if (!_hasInitialized || _students.isEmpty) {
        _initData();
      } else if (_queuedFaceSync != null) {
        _tryApplyQueuedFaceSync();
      } else {
        _runDueSchedulesAndRefresh(silent: true);
      }
    }
  }

  String _normClassSyncKey(String s) {
    return s
        .trim()
        .toLowerCase()
        .replaceFirst(RegExp(r'^l[ơớởỡợo]p\s*', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), '');
  }

  String _normNameSyncKey(String s) {
    return s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  Future<void> _tryApplyQueuedFaceSync() async {
    final payload = _queuedFaceSync;
    if (payload == null || !mounted) return;
    final targetCls = (payload['className'] ?? '').toString().trim();
    final targetNorm = _normClassSyncKey(targetCls);

    // Nếu cần đổi sang đúng lớp vừa quét khuôn mặt
    if (targetNorm.isNotEmpty && _lops.isNotEmpty) {
      _DdLop? matchedLop;
      for (final l in _lops) {
        if (_normClassSyncKey(l.ten) == targetNorm) {
          matchedLop = l;
          break;
        }
      }
      if (matchedLop != null && matchedLop.id != _selectedLopId) {
        setState(() {
          if (matchedLop!.khoi.isNotEmpty) {
            _selectedKhoiId = matchedLop.khoi;
          }
          _selectedLopId = matchedLop.id;
          _pendingChanges.clear();
        });
        await _loadTable(preserveDay: false);
        return; // _loadTable sẽ gọi lại _tryApplyQueuedFaceSync() sau khi tải xong
      }
    }

    if (_students.isEmpty) return;
    _queuedFaceSync = null;

    final rawMap = payload['statusByName'];
    final statusByNormName = <String, String>{};
    if (rawMap is Map) {
      rawMap.forEach((k, v) {
        final nk = _normNameSyncKey(k.toString());
        if (nk.isNotEmpty) {
          statusByNormName[nk] = v.toString().trim().toUpperCase();
        }
      });
    }

    // Chọn ngày hôm nay nếu có
    int applyDay = _selectedDay;
    for (final d in _days) {
      if (d.isToday) {
        applyDay = d.day;
        break;
      }
    }

    int appliedAbsent = 0;
    int appliedTotal = 0;
    setState(() {
      _selectedDay = applyDay;
      for (final st in _students) {
        final nk = _normNameSyncKey(st.hoTen);
        if (!statusByNormName.containsKey(nk)) continue;
        final code = statusByNormName[nk]!;
        final cell = st.cells[applyDay];
        if (cell == null || !cell.editable || cell.name.isEmpty) continue;
        appliedTotal++;
        if (code == 'P' || code == 'K') appliedAbsent++;
        if (code == cell.value) {
          _pendingChanges.remove(cell.name);
        } else {
          _pendingChanges[cell.name] = code;
        }
      }
      if (appliedAbsent > 0) {
        _filterMode = 'all';
      }
    });
    _scrollToSelectedDay();

    if (mounted) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            appliedTotal > 0
                ? 'Đã đồng bộ $appliedTotal HS từ quét khuôn mặt ($appliedAbsent vắng) vào ngày $applyDay — kiểm tra lại rồi bấm Lưu lên vnEdu!'
                : 'Đã mở đúng lớp $targetCls nhưng chưa khớp được ô điểm danh mở của ngày hôm nay.',
          ),
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  @override
  void dispose() {
    AppSharedDataStore.instance.removeTabListener(_onActiveTabChanged);
    AppSharedDataStore.instance.removeListener(_onSharedStoreChanged);
    _dayScrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadScheduleState() async {
    final settings = await AttendanceScheduleService.loadSettings();
    final entries = await AttendanceScheduleService.pruneExpiredEntries();
    if (mounted) {
      setState(() {
        _scheduleSettings = settings;
        _scheduledEntries = entries;
      });
    }
  }

  int get _tableMonth {
    final m = int.tryParse(_hiddenFields['iThang'] ?? '');
    if (m != null && m >= 1 && m <= 12) return m;
    final parts = _selectedMonthId.split('-');
    return int.tryParse(parts.isNotEmpty ? parts[0] : '') ??
        DateTime.now().month;
  }

  int get _tableYear {
    final y = int.tryParse(_hiddenFields['iNam'] ?? '');
    if (y != null && y >= 2020) return y;
    final parts = _selectedMonthId.split('-');
    return int.tryParse(parts.length > 1 ? parts[1] : '') ??
        DateTime.now().year;
  }

  bool _isFutureDay(int day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(_tableYear, _tableMonth, day);
    return d.isAfter(today);
  }

  bool _isTodayDay(int day) {
    final now = DateTime.now();
    return _tableYear == now.year &&
        _tableMonth == now.month &&
        day == now.day;
  }

  bool get _canScheduleSameDayNow {
    final now = DateTime.now();
    final targetToday = DateTime(
      now.year,
      now.month,
      now.day,
      _scheduleSettings.submitHour,
      _scheduleSettings.submitMinute,
    );
    return now.isBefore(targetToday);
  }

  ScheduledAttendanceEntry? _findScheduledEntry(_DdStudent s, int day) {
    final id = ScheduledAttendanceEntry.makeId(
      lopId: _selectedLopId,
      year: _tableYear,
      month: _tableMonth,
      day: day,
      maHs: s.maHs,
    );
    for (final e in _scheduledEntries) {
      if (e.id == id) return e;
    }
    return null;
  }

  int _countScheduledForDay(int day) {
    int count = 0;
    for (final e in _scheduledEntries) {
      if (e.lopId == _selectedLopId &&
          e.year == _tableYear &&
          e.month == _tableMonth &&
          e.day == day) {
        count++;
      }
    }
    return count;
  }

  _DdLop? get _currentLop {
    for (final l in _lops) {
      if (l.id == _selectedLopId) return l;
    }
    return _lops.isNotEmpty ? _lops[0] : null;
  }

  _DdMonth? get _currentMonth {
    for (final m in _months) {
      if (m.id == _selectedMonthId) return m;
    }
    return _months.isNotEmpty ? _months[0] : null;
  }

  _DdDay? get _currentDayObj {
    for (final d in _days) {
      if (d.day == _selectedDay) return d;
    }
    return _days.isNotEmpty ? _days[0] : null;
  }

  Future<void> _initData({bool forceRefresh = false}) async {
    if (_loadingInit) return;
    final int reqEpoch = AppSharedDataStore.instance.sessionEpoch;
    setState(() {
      _loadingInit = true;
      _error = '';
    });
    await _loadScheduleState();
    try {
      final res = await widget.onBridgeCall(
        'MOBILE_DIEM_DANH_INIT',
        forceRefresh ? {'forceRefresh': true} : {},
      );
      if (!mounted || AppSharedDataStore.instance.sessionEpoch != reqEpoch) return;
      if (res['ok'] != true) {
        setState(() {
          _loadingInit = false;
          _error = (res['error'] ??
                  'Chưa kết nối được phiên đăng nhập vnEdu. Hãy mở tab vnEdu trước.')
              .toString();
        });
        return;
      }

      final homeroom = res['homeroom'] is Map
          ? Map<String, dynamic>.from(res['homeroom'] as Map)
          : null;
      final khoisRaw =
          (res['khois'] is List) ? (res['khois'] as List) : const [];
      final lopsRaw = (res['lops'] is List) ? (res['lops'] as List) : const [];
      final monthsRaw =
          (res['months'] is List) ? (res['months'] as List) : const [];

      final khois = khoisRaw
          .whereType<Map>()
          .map((m) => _DdKhoi(
                id: (m['id'] ?? '').toString(),
                ten: (m['ten'] ?? '').toString(),
              ))
          .where((k) => k.id.isNotEmpty)
          .toList();

      final lops = lopsRaw
          .whereType<Map>()
          .map((m) => _DdLop(
                id: (m['id'] ?? '').toString(),
                khoi: (m['khoi'] ?? '').toString(),
                ten: (m['ten'] ?? '').toString(),
                is2Buoi: m['is2Buoi'] == true,
                gvcn: (m['gvcn'] ?? '').toString(),
              ))
          .where((l) => l.id.isNotEmpty)
          .toList();

      final months = monthsRaw
          .whereType<Map>()
          .map((m) => _DdMonth(
                id: (m['id'] ?? '').toString(),
                label: (m['label'] ?? m['id'] ?? '').toString(),
              ))
          .where((m) => m.id.isNotEmpty)
          .toList();

      final selKhoi = (res['selectedKhoi'] ?? '').toString();
      final selLopMap = res['selectedLop'] is Map
          ? Map<String, dynamic>.from(res['selectedLop'] as Map)
          : null;
      final defMonthMap = res['defaultMonth'] is Map
          ? Map<String, dynamic>.from(res['defaultMonth'] as Map)
          : null;

      setState(() {
        _hasInitialized = true;
        _loadingInit = false;
        _homeroomLopId = (homeroom?['lopId'] ?? '').toString();
        _khois = khois;
        _lops = lops;
        _months = months;
        _selectedKhoiId = selKhoi.isNotEmpty
            ? selKhoi
            : (khois.isNotEmpty ? khois[0].id : '');
        _selectedLopId = (selLopMap?['id'] ?? '').toString();
        if (_selectedLopId.isEmpty && lops.isNotEmpty) {
          _selectedLopId = lops[0].id;
        }
        _selectedMonthId = (defMonthMap?['id'] ?? '').toString();
        if (_selectedMonthId.isEmpty && months.isNotEmpty) {
          _selectedMonthId = months.last.id;
        }
      });

      // Tự động đẩy các mục hẹn đã đến ngày & giờ trước khi tải bảng
      await _runDueSchedulesAndRefresh(silent: true, reloadTableAfter: false);

      if (_selectedLopId.isNotEmpty && _selectedMonthId.isNotEmpty) {
        await _loadTable(preserveDay: false);
      } else {
        setState(() {
          _error = 'Tài khoản chưa được phân quyền nhập sổ điểm danh lớp nào.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingInit = false;
          _error = 'Lỗi khởi tạo sổ điểm danh: $e';
        });
      }
    }
  }

  Future<void> _runDueSchedulesAndRefresh({
    bool silent = false,
    bool forceRun = false,
    bool reloadTableAfter = true,
  }) async {
    if (_runningDueNow) return;
    if (!forceRun && !(await AttendanceScheduleService.hasDueEntries())) {
      return;
    }
    if (mounted) setState(() => _runningDueNow = true);
    try {
      final res = await AttendanceScheduleService.processDueEntries(
        onBridgeCall: widget.onBridgeCall,
        forceRun: forceRun,
      );
      await _loadScheduleState();
      final submitted = (res['submittedCount'] as num?)?.toInt() ?? 0;
      if (submitted > 0 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Đã tự nhập điểm danh hẹn trước ($submitted HS) lên vnEdu!',
            ),
            backgroundColor: const Color(0xFF059669),
          ),
        );
        if (reloadTableAfter &&
            _selectedLopId.isNotEmpty &&
            _selectedMonthId.isNotEmpty) {
          await _loadTable(preserveDay: true);
        }
      } else if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Chưa có mục hẹn nào đến giờ cần đẩy lên vnEdu.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _runningDueNow = false);
    }
  }

  Future<bool> _confirmDiscardChanges() async {
    if (_pendingChanges.isEmpty) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Có thay đổi chưa lưu'),
        content: Text(
          'Bạn đang có ${_pendingChanges.length} ô điểm danh chưa lưu lên vnEdu. '
          'Bạn có muốn hủy các thay đổi này không?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Ở lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626)),
            child: const Text('Bỏ thay đổi'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _onChangeKhoi(String newKhoi) async {
    if (newKhoi == _selectedKhoiId) return;
    if (!await _confirmDiscardChanges()) return;
    setState(() {
      _selectedKhoiId = newKhoi;
      _loadingTable = true;
      _error = '';
      _pendingChanges.clear();
    });
    try {
      final res = await widget.onBridgeCall(
        'MOBILE_DIEM_DANH_GET_LOPS',
        {'khoi': newKhoi},
      );
      if (!mounted) return;
      if (res['ok'] != true) {
        setState(() {
          _loadingTable = false;
          _error = (res['error'] ?? 'Không tải được danh sách lớp.').toString();
        });
        return;
      }
      final lopsRaw = (res['lops'] is List) ? (res['lops'] as List) : const [];
      final monthsRaw =
          (res['months'] is List) ? (res['months'] as List) : const [];
      final lops = lopsRaw
          .whereType<Map>()
          .map((m) => _DdLop(
                id: (m['id'] ?? '').toString(),
                khoi: (m['khoi'] ?? newKhoi).toString(),
                ten: (m['ten'] ?? '').toString(),
                is2Buoi: m['is2Buoi'] == true,
                gvcn: (m['gvcn'] ?? '').toString(),
              ))
          .where((l) => l.id.isNotEmpty)
          .toList();
      final months = monthsRaw
          .whereType<Map>()
          .map((m) => _DdMonth(
                id: (m['id'] ?? '').toString(),
                label: (m['label'] ?? m['id'] ?? '').toString(),
              ))
          .where((m) => m.id.isNotEmpty)
          .toList();

      String nextLop = '';
      for (final l in lops) {
        if (l.id == _homeroomLopId) {
          nextLop = l.id;
          break;
        }
      }
      if (nextLop.isEmpty && lops.isNotEmpty) nextLop = lops[0].id;

      String nextMonth = _selectedMonthId;
      if (!months.any((m) => m.id == nextMonth)) {
        nextMonth = months.isNotEmpty ? months.last.id : '';
      }

      setState(() {
        _lops = lops;
        if (months.isNotEmpty) _months = months;
        _selectedLopId = nextLop;
        _selectedMonthId = nextMonth;
        _loadingTable = false;
      });
      if (_selectedLopId.isNotEmpty && _selectedMonthId.isNotEmpty) {
        await _loadTable(preserveDay: false);
      } else {
        setState(() {
          _students = [];
          _days = [];
          _error = 'Khối này không có lớp nào bạn được phân quyền điểm danh.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingTable = false;
          _error = 'Lỗi đổi khối: $e';
        });
      }
    }
  }

  Future<void> _onChangeLop(String newLopId) async {
    if (newLopId == _selectedLopId) return;
    if (!await _confirmDiscardChanges()) return;
    setState(() {
      _selectedLopId = newLopId;
      _pendingChanges.clear();
    });
    await _loadTable(preserveDay: true);
  }

  Future<void> _onChangeMonth(String newMonthId) async {
    if (newMonthId == _selectedMonthId) return;
    if (!await _confirmDiscardChanges()) return;
    setState(() {
      _selectedMonthId = newMonthId;
      _pendingChanges.clear();
    });
    await _loadTable(preserveDay: false);
  }

  Future<void> _loadTable({required bool preserveDay}) async {
    if (_selectedLopId.isEmpty || _selectedMonthId.isEmpty) return;
    setState(() {
      _loadingTable = true;
      _error = '';
    });
    try {
      final monthObj = _currentMonth;
      final res = await widget.onBridgeCall('MOBILE_DIEM_DANH_LOAD', {
        'khoi': _selectedKhoiId,
        'lopId': _selectedLopId,
        'thang': _selectedMonthId,
        'tenThang': monthObj?.label ?? _selectedMonthId,
      });
      if (!mounted) return;
      if (res['ok'] != true) {
        setState(() {
          _loadingTable = false;
          _error = (res['error'] ?? 'Không tải được sổ điểm danh.').toString();
        });
        return;
      }

      final hiddenRaw = res['hiddenFields'] is Map
          ? Map<String, dynamic>.from(res['hiddenFields'] as Map)
          : <String, dynamic>{};
      final hidden =
          hiddenRaw.map((k, v) => MapEntry(k, (v ?? '').toString()));

      final daysRaw = (res['days'] is List) ? (res['days'] as List) : const [];
      final days = daysRaw
          .whereType<Map>()
          .map((m) => _DdDay(
                day: (m['day'] as num?)?.toInt() ?? 0,
                weekday: (m['weekday'] ?? '').toString(),
                editable: m['editable'] == true,
                locked: m['locked'] == true,
                isToday: m['isToday'] == true,
                isSat: m['isSat'] == true,
                isSun: m['isSun'] == true,
              ))
          .where((d) => d.day >= 1 && d.day <= 31)
          .toList();

      final studentsRaw =
          (res['students'] is List) ? (res['students'] as List) : const [];
      final students = <_DdStudent>[];
      for (final raw in studentsRaw) {
        if (raw is! Map) continue;
        final cellsMap = <int, _DdCell>{};
        if (raw['cells'] is Map) {
          final cMap = raw['cells'] as Map;
          cMap.forEach((k, v) {
            final dNum = int.tryParse(k.toString()) ?? 0;
            if (dNum > 0 && v is Map) {
              cellsMap[dNum] = _DdCell(
                name: (v['name'] ?? '').toString(),
                value: (v['value'] ?? '').toString().trim().toUpperCase(),
                editable: v['editable'] == true,
                title: (v['title'] ?? '').toString(),
              );
            }
          });
        }
        students.add(_DdStudent(
          stt: (raw['stt'] as num?)?.toInt() ?? 0,
          maHs: (raw['maHs'] ?? '').toString(),
          hoTen: (raw['hoTen'] ?? '').toString(),
          ngaySinh: (raw['ngaySinh'] ?? '').toString(),
          attId: (raw['attId'] ?? '').toString(),
          totalTs: (raw['totalTs'] as num?)?.toDouble() ?? 0,
          totalP: (raw['totalP'] as num?)?.toDouble() ?? 0,
          totalK: (raw['totalK'] as num?)?.toDouble() ?? 0,
          totalBoTiet: (raw['totalBoTiet'] as num?)?.toDouble() ?? 0,
          cells: cellsMap,
        ));
      }

      int nextDay = _selectedDay;
      if (!preserveDay || !days.any((d) => d.day == nextDay)) {
        int? todayNum;
        int? lastEditable;
        for (final d in days) {
          if (d.isToday) todayNum = d.day;
          if (d.editable) lastEditable = d.day;
        }
        nextDay =
            todayNum ?? lastEditable ?? (days.isNotEmpty ? days[0].day : 1);
      }

      setState(() {
        _loadingTable = false;
        _gvcnName = (res['gvcnName'] ?? '').toString();
        _quyenHan = (res['quyenHan'] ?? '').toString();
        _canEdit = res['canEdit'] == true;
        _hiddenFields = hidden;
        _days = days;
        _students = students;
        _selectedDay = nextDay;
        _pendingChanges.clear();
      });

      _pushLiveAttendanceToSharedStore();
      _scrollToSelectedDay();
      if (_queuedFaceSync != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _tryApplyQueuedFaceSync();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingTable = false;
          _error = 'Lỗi tải bảng điểm danh: $e';
        });
      }
    }
  }

  void _pushLiveAttendanceToSharedStore() {
    if (_students.isEmpty) return;
    final todayDayObj = _days.where((d) => d.isToday).toList();
    final targetDay = todayDayObj.isNotEmpty ? todayDayObj.first.day : _selectedDay;
    final now = DateTime.now();
    final dateKey = todayDayObj.isNotEmpty
        ? '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}'
        : 'Ngày $targetDay (${_currentMonth?.label ?? _selectedMonthId})';
    final absentToday = <Map<String, String>>[];
    final monthMap = <String, double>{};
    for (final s in _students) {
      final key = s.hoTen.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (key.isNotEmpty) {
        monthMap[key] = s.totalTs;
      }
      final code = _effectiveCode(s, targetDay).trim();
      if (code.isNotEmpty) {
        absentToday.add({
          'name': s.hoTen.trim(),
          'code': code.toUpperCase(),
          'kind': _classifyCode(code),
        });
      }
    }
    AppSharedDataStore.instance.ingestDailyAttendance(
      lopId: _selectedLopId,
      lopName: _currentLop?.ten ?? _selectedLopId,
      dateKey: dateKey,
      monthLabel: _currentMonth?.label ?? _selectedMonthId,
      totalStudents: _students.length,
      absentToday: absentToday,
      monthAbsentByStudent: monthMap,
    );
  }

  void _scrollToSelectedDay() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_dayScrollController.hasClients) return;
      final idx = _days.indexWhere((d) => d.day == _selectedDay);
      if (idx < 0) return;
      const itemExtent = 54.0;
      final viewport = _dayScrollController.position.viewportDimension;
      final target = (idx * itemExtent - viewport / 2 + itemExtent / 2)
          .clamp(0.0, _dayScrollController.position.maxScrollExtent);
      _dayScrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    });
  }

  String _effectiveCode(_DdStudent s, int day) {
    final cell = s.cells[day];
    if (cell != null &&
        cell.name.isNotEmpty &&
        _pendingChanges.containsKey(cell.name)) {
      return _pendingChanges[cell.name]!;
    }
    final sched = _findScheduledEntry(s, day);
    if (sched != null) return sched.code;
    return cell?.value ?? '';
  }

  bool _isModified(_DdStudent s, int day) {
    final cell = s.cells[day];
    if (cell == null || cell.name.isEmpty) return false;
    return _pendingChanges.containsKey(cell.name);
  }

  bool _studentHasAnyUnsaved(_DdStudent s) {
    for (final c in s.cells.values) {
      if (c.name.isNotEmpty && _pendingChanges.containsKey(c.name)) return true;
    }
    return false;
  }

  Future<void> _scheduleStudentForDay(
    _DdStudent s,
    int day,
    String rawCode,
  ) async {
    final code = rawCode.trim().toUpperCase();
    final id = ScheduledAttendanceEntry.makeId(
      lopId: _selectedLopId,
      year: _tableYear,
      month: _tableMonth,
      day: day,
      maHs: s.maHs,
    );
    HapticFeedback.selectionClick();
    if (code.isEmpty) {
      final updated = await AttendanceScheduleService.removeEntry(id);
      if (mounted) {
        setState(() => _scheduledEntries = updated);
      }
      return;
    }
    final entry = ScheduledAttendanceEntry(
      id: id,
      khoi: _selectedKhoiId,
      lopId: _selectedLopId,
      lopName: _currentLop?.ten ?? _selectedLopId,
      year: _tableYear,
      month: _tableMonth,
      day: day,
      thangId: _selectedMonthId,
      tenThang: _currentMonth?.label ?? _selectedMonthId,
      maHs: s.maHs,
      attId: s.attId,
      hoTen: s.hoTen,
      code: code,
      submitHour: _scheduleSettings.submitHour,
      submitMinute: _scheduleSettings.submitMinute,
      endHour: _scheduleSettings.endHour,
      endMinute: _scheduleSettings.endMinute,
      createdAtIso: DateTime.now().toIso8601String(),
    );
    final updated = await AttendanceScheduleService.upsertEntry(entry);
    if (mounted) {
      setState(() => _scheduledEntries = updated);
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Đã hẹn tự nhập ${s.hoTen} ($code) khung ${entry.timeLabel} ngày ${entry.dateLabel}',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  void _setCellCode(_DdStudent s, int day, String rawCode) {
    final cell = s.cells[day];
    // Nếu là ngày tương lai (vnEdu chưa mở ô) -> lưu thẳng vào hàng chờ hẹn tự nhập!
    if (_isFutureDay(day)) {
      if (!_canEdit) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Bạn chỉ có quyền xem sổ điểm danh lớp này.'),
            duration: Duration(seconds: 2),
          ),
        );
        return;
      }
      _scheduleStudentForDay(s, day, rawCode);
      return;
    }

    if (cell == null || !cell.editable || cell.name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ngày này đã khóa, không thể chỉnh sửa.'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    final code = rawCode.trim().toUpperCase();
    HapticFeedback.selectionClick();
    setState(() {
      if (code == cell.value) {
        _pendingChanges.remove(cell.name);
      } else {
        _pendingChanges[cell.name] = code;
      }
      if (_filterMode == 'unsaved' && _pendingChanges.isEmpty) {
        _filterMode = 'all';
      }
    });
  }

  /// Chuyển các thay đổi chưa lưu của ngày hôm nay vào hàng chờ hẹn tự nhập theo giờ cùng ngày
  Future<void> _queuePendingChangesForSameDay() async {
    if (_pendingChanges.isEmpty) return;
    int queuedCount = 0;
    for (final s in _students) {
      final cell = s.cells[_selectedDay];
      if (cell == null ||
          cell.name.isEmpty ||
          !_pendingChanges.containsKey(cell.name)) {
        continue;
      }
      final code = _pendingChanges[cell.name]!;
      final id = ScheduledAttendanceEntry.makeId(
        lopId: _selectedLopId,
        year: _tableYear,
        month: _tableMonth,
        day: _selectedDay,
        maHs: s.maHs,
      );
      final entry = ScheduledAttendanceEntry(
        id: id,
        khoi: _selectedKhoiId,
        lopId: _selectedLopId,
        lopName: _currentLop?.ten ?? _selectedLopId,
        year: _tableYear,
        month: _tableMonth,
        day: _selectedDay,
        thangId: _selectedMonthId,
        tenThang: _currentMonth?.label ?? _selectedMonthId,
        maHs: s.maHs,
        attId: s.attId,
        hoTen: s.hoTen,
        code: code,
        submitHour: _scheduleSettings.submitHour,
        submitMinute: _scheduleSettings.submitMinute,
        endHour: _scheduleSettings.endHour,
        endMinute: _scheduleSettings.endMinute,
        createdAtIso: DateTime.now().toIso8601String(),
      );
      await AttendanceScheduleService.upsertEntry(entry);
      _pendingChanges.remove(cell.name);
      queuedCount++;
    }
    final updated = await AttendanceScheduleService.loadEntries();
    if (mounted) {
      setState(() {
        _scheduledEntries = updated;
        if (_filterMode == 'unsaved' && _pendingChanges.isEmpty) {
          _filterMode = 'all';
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Đã hẹn tự nhập $queuedCount HS khung ${_scheduleSettings.timeLabel} hôm nay!',
          ),
          backgroundColor: const Color(0xFF0D9488),
        ),
      );
    }
  }

  String _classifyCode(String code) {
    final c = code.trim().toUpperCase();
    if (c.isEmpty) return 'present';
    if (c == 'P' || c == 'SP' || c == 'CP' || c == 'SPCP') return 'excused';
    if (c == 'K' || c == 'SK' || c == 'CK' || c == 'SKCK') return 'unexcused';
    return 'other';
  }

  int _countAbsencesForDay(int day) {
    int count = 0;
    for (final s in _students) {
      if (_effectiveCode(s, day).isNotEmpty) count++;
    }
    return count;
  }

  Future<void> _saveChanges() async {
    if (_saving || _pendingChanges.isEmpty) return;
    setState(() => _saving = true);
    final totalChanges = _pendingChanges.length;
    try {
      final res = await widget.onBridgeCall('MOBILE_DIEM_DANH_SAVE', {
        'hiddenFields': _hiddenFields,
        'changes': Map<String, String>.from(_pendingChanges),
      });
      if (!mounted) return;
      if (res['ok'] == true) {
        AppSharedDataStore.instance.markDirty(SharedDataDomain.gvcn);
        AppSharedDataStore.instance.markDirty(SharedDataDomain.students);
        final lopName = _currentLop?.ten ?? _selectedLopId;
        final monthLabel = _currentMonth?.label ?? _selectedMonthId;
        await AutoActivityLogService.log(
          category: 'diemdanh',
          title: 'Đã lưu điểm danh lớp $lopName ($monthLabel)',
          detail: 'Cập nhật $totalChanges ô điểm danh lên vnEdu.',
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                (res['msg'] ?? 'Đã lưu $totalChanges thay đổi lên vnEdu!')
                    .toString(),
              ),
              backgroundColor: const Color(0xFF059669),
            ),
          );
        }
        await _loadTable(preserveDay: true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              (res['error'] ?? 'Không lưu được điểm danh lên vnEdu.')
                  .toString(),
            ),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Lỗi lưu điểm danh: $e'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _copyDailyReport() {
    if (_students.isEmpty) return;
    final lopName = _currentLop?.ten ?? '';
    final dayObj = _currentDayObj;
    final wdLabel = _weekdayFull(dayObj?.weekday ?? '');

    final pList = <String>[];
    final kList = <String>[];
    final oList = <String>[];

    for (final s in _students) {
      final code = _effectiveCode(s, _selectedDay);
      if (code.isEmpty) continue;
      final cls = _classifyCode(code);
      final line = '${s.hoTen} ($code)';
      if (cls == 'excused') {
        pList.add(line);
      } else if (cls == 'unexcused') {
        kList.add(line);
      } else {
        oList.add(line);
      }
    }

    final total = _students.length;
    final absent = pList.length + kList.length + oList.length;
    final present = total - absent;

    final buf = StringBuffer();
    buf.writeln('📋 BÁO CÁO ĐIỂM DANH LỚP $lopName');
    buf.writeln('📅 $wdLabel, ngày $_selectedDay/$_tableMonth/$_tableYear');
    buf.writeln('👥 Sỹ số: $total | Có mặt: $present | Vắng: $absent');
    if (absent == 0) {
      buf.writeln('✅ Lớp đi học đầy đủ 100%.');
    } else {
      if (pList.isNotEmpty) {
        buf.writeln('\n• Nghỉ có phép (${pList.length}):');
        for (int i = 0; i < pList.length; i++) {
          buf.writeln('  ${i + 1}. ${pList[i]}');
        }
      }
      if (kList.isNotEmpty) {
        buf.writeln('\n• Nghỉ không phép (${kList.length}):');
        for (int i = 0; i < kList.length; i++) {
          buf.writeln('  ${i + 1}. ${kList[i]}');
        }
      }
      if (oList.isNotEmpty) {
        buf.writeln('\n• Bỏ tiết / Khác (${oList.length}):');
        for (int i = 0; i < oList.length; i++) {
          buf.writeln('  ${i + 1}. ${oList[i]}');
        }
      }
    }

    Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _pendingChanges.isNotEmpty
              ? 'Đã sao chép báo cáo ngày $_selectedDay/$_tableMonth (nhớ bấm Lưu lên vnEdu!).'
              : 'Đã sao chép báo cáo điểm danh lớp $lopName ngày $_selectedDay/$_tableMonth!',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  String _weekdayFull(String shortWd) {
    switch (shortWd.toUpperCase()) {
      case 'T2':
        return 'Thứ 2';
      case 'T3':
        return 'Thứ 3';
      case 'T4':
        return 'Thứ 4';
      case 'T5':
        return 'Thứ 5';
      case 'T6':
        return 'Thứ 6';
      case 'T7':
        return 'Thứ 7';
      case 'CN':
        return 'Chủ nhật';
      default:
        return '';
    }
  }

  Future<void> _updateScheduleWindow({
    required int startHour,
    required int startMinute,
    required int endHour,
    required int endMinute,
  }) async {
    final next = _scheduleSettings.copyWith(
      submitHour: startHour,
      submitMinute: startMinute,
      endHour: endHour,
      endMinute: endMinute,
    );
    await AttendanceScheduleService.saveSettings(next);
    final updatedEntries = await AttendanceScheduleService.updateAllPendingTime(
      hour: next.submitHour,
      minute: next.submitMinute,
      endHour: next.endHour,
      endMinute: next.endMinute,
    );
    if (mounted) {
      setState(() {
        _scheduleSettings = next;
        _scheduledEntries = updatedEntries;
      });
    }
  }

  void _showScheduleManagerSheet() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final now = DateTime.now();
            final dueCount =
                _scheduledEntries.where((e) => e.isDue(now)).length;

            Future<void> pickStartTime() async {
              final picked = await showTimePicker(
                context: ctx,
                initialTime: TimeOfDay(
                  hour: _scheduleSettings.submitHour,
                  minute: _scheduleSettings.submitMinute,
                ),
              );
              if (picked != null) {
                int eh = _scheduleSettings.endHour;
                int em = _scheduleSettings.endMinute;
                if (eh * 60 + em <= picked.hour * 60 + picked.minute) {
                  final total =
                      (picked.hour * 60 + picked.minute + 60).clamp(0, 23 * 60 + 59);
                  eh = total ~/ 60;
                  em = total % 60;
                }
                await _updateScheduleWindow(
                  startHour: picked.hour,
                  startMinute: picked.minute,
                  endHour: eh,
                  endMinute: em,
                );
                setSheetState(() {});
              }
            }

            Future<void> pickEndTime() async {
              final picked = await showTimePicker(
                context: ctx,
                initialTime: TimeOfDay(
                  hour: _scheduleSettings.endHour,
                  minute: _scheduleSettings.endMinute,
                ),
              );
              if (picked != null) {
                final startTotal = _scheduleSettings.submitHour * 60 +
                    _scheduleSettings.submitMinute;
                final endTotal = picked.hour * 60 + picked.minute;
                if (endTotal <= startTotal) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Giờ kết thúc phải sau giờ bắt đầu.'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                  return;
                }
                await _updateScheduleWindow(
                  startHour: _scheduleSettings.submitHour,
                  startMinute: _scheduleSettings.submitMinute,
                  endHour: picked.hour,
                  endMinute: picked.minute,
                );
                setSheetState(() {});
              }
            }

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.72,
              maxChildSize: 0.92,
              minChildSize: 0.45,
              builder: (_, scrollCtrl) => Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Row(
                      children: [
                        const Icon(Icons.schedule_send_rounded,
                            color: Color(0xFF0D9488)),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Hẹn giờ tự nhập điểm danh',
                            style: TextStyle(
                                fontSize: 15.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (dueCount > 0)
                          FilledButton.tonalIcon(
                            onPressed: _runningDueNow
                                ? null
                                : () async {
                                    Navigator.pop(ctx);
                                    await _runDueSchedulesAndRefresh(
                                      silent: false,
                                      forceRun: true,
                                    );
                                  },
                            icon: const Icon(Icons.cloud_upload_rounded,
                                size: 15),
                            label: Text('Đẩy ngay ($dueCount)'),
                          ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.all(14),
                      children: [
                        // Toggle + Time selector card
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF1E293B)
                                : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Tự động đẩy lên vnEdu khi đến giờ',
                                          style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Chỉ tự nhập trong khoảng giờ đã chọn cùng ngày. Nếu lỡ quá giờ kết thúc sẽ tự bỏ qua.',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: isDark
                                                ? const Color(0xFF94A3B8)
                                                : const Color(0xFF64748B),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Switch(
                                    value: _scheduleSettings.autoSubmitEnabled,
                                    onChanged: (val) async {
                                      final next = _scheduleSettings.copyWith(
                                        autoSubmitEnabled: val,
                                      );
                                      await AttendanceScheduleService
                                          .saveSettings(next);
                                      if (mounted) {
                                        setState(
                                            () => _scheduleSettings = next);
                                      }
                                      setSheetState(() {});
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              const Text(
                                'Khoảng giờ tự nhập cùng ngày:',
                                style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: pickStartTime,
                                      icon: const Icon(Icons.access_time_rounded,
                                          size: 15),
                                      label: Text(
                                        'Từ ${_scheduleSettings.startTimeLabel}',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12.5),
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8),
                                    child: Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 18,
                                      color: isDark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF64748B),
                                    ),
                                  ),
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: pickEndTime,
                                      icon: const Icon(Icons.timer_off_outlined,
                                          size: 15),
                                      label: Text(
                                        'Đến ${_scheduleSettings.endTimeLabel}',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12.5),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 7,
                                runSpacing: 7,
                                children: [
                                  for (final preset in const [
                                    [7, 0, 8, 0, '07:00–08:00'],
                                    [7, 0, 8, 30, '07:00–08:30'],
                                    [7, 30, 9, 0, '07:30–09:00'],
                                    [13, 30, 15, 0, '13:30–15:00'],
                                  ])
                                    ChoiceChip(
                                      label: Text(preset[4] as String),
                                      selected: _scheduleSettings.submitHour ==
                                              preset[0] &&
                                          _scheduleSettings.submitMinute ==
                                              preset[1] &&
                                          _scheduleSettings.endHour ==
                                              preset[2] &&
                                          _scheduleSettings.endMinute ==
                                              preset[3],
                                      onSelected: (_) async {
                                        await _updateScheduleWindow(
                                          startHour: preset[0] as int,
                                          startMinute: preset[1] as int,
                                          endHour: preset[2] as int,
                                          endMinute: preset[3] as int,
                                        );
                                        setSheetState(() {});
                                      },
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Danh sách đang chờ tự nhập (${_scheduledEntries.length})',
                          style: const TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                        if (_scheduledEntries.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1E293B)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              'Chưa có mục hẹn nào.\nMẹo: Chạm chọn ngày mai (hoặc ngày bất kỳ sắp tới) trên thanh ngày rồi bấm P / K để hẹn trước — sang đúng ngày đó trong khoảng ${_scheduleSettings.timeLabel} app sẽ tự nhập lên vnEdu (nếu lỡ quá giờ sẽ tự bỏ qua).',
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.4,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          )
                        else
                          ..._scheduledEntries.map((e) {
                            final isDue = e.isDue(now);
                            final cls = _classifyCode(e.code);
                            final codeColor = cls == 'excused'
                                ? const Color(0xFFD97706)
                                : (cls == 'unexcused'
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFF7C3AED));
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF1E293B)
                                    : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(13),
                                border: Border.all(
                                  color: isDue
                                      ? const Color(0xFF0D9488)
                                      : (isDark
                                          ? const Color(0xFF334155)
                                          : const Color(0xFFE2E8F0)),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: codeColor.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      e.code.isEmpty ? '✓' : e.code,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: codeColor,
                                        fontSize: 12,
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
                                          '${e.hoTen} • Lớp ${e.lopName}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13),
                                        ),
                                        Text(
                                          '${isDue ? "Trong khung giờ" : "Hẹn"} ${e.timeLabel} • Ngày ${e.dateLabel}',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: isDue
                                                ? const Color(0xFF0D9488)
                                                : (isDark
                                                    ? const Color(0xFF94A3B8)
                                                    : const Color(0xFF64748B)),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: 'Xóa lịch hẹn này',
                                    onPressed: () async {
                                      final updated =
                                          await AttendanceScheduleService
                                              .removeEntry(e.id);
                                      if (mounted) {
                                        setState(
                                            () => _scheduledEntries = updated);
                                      }
                                      setSheetState(() {});
                                    },
                                    icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 19,
                                        color: Color(0xFFDC2626)),
                                  ),
                                ],
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showCodePickerSheet(_DdStudent student) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cell = student.cells[_selectedDay];
    final currentCode = _effectiveCode(student, _selectedDay);
    final isFuture = _isFutureDay(_selectedDay);
    final isEditable = (cell?.editable == true) || (isFuture && _canEdit);
    final is2Buoi = _currentLop?.is2Buoi == true;
    final customCtrl = TextEditingController(text: currentCode);

    final history = <Map<String, String>>[];
    for (final d in _days) {
      final code = _effectiveCode(student, d.day);
      if (code.isNotEmpty) {
        final c = student.cells[d.day];
        history.add({
          'day': '${d.day}',
          'weekday': d.weekday,
          'code': code,
          'title': c?.title ?? '',
        });
      }
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 18,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Builder(builder: (_) {
                      final avFile = StudentAvatarCache.instance.getCachedFile(
                        student.hoTen,
                        _currentLop?.ten ?? '',
                      );
                      if (avFile != null) {
                        return ClipOval(
                          child: Image.file(
                            avFile,
                            width: 38,
                            height: 38,
                            fit: BoxFit.cover,
                            alignment: const Alignment(0, -0.25),
                            cacheWidth: 120,
                            cacheHeight: 120,
                            errorBuilder: (_, __, ___) => CircleAvatar(
                              radius: 18,
                              backgroundColor: const Color(0xFF0068B7)
                                  .withValues(alpha: 0.16),
                              child: Text(
                                '${student.stt}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0068B7),
                                ),
                              ),
                            ),
                          ),
                        );
                      }
                      return CircleAvatar(
                        radius: 18,
                        backgroundColor:
                            const Color(0xFF0068B7).withValues(alpha: 0.16),
                        child: Text(
                          '${student.stt}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0068B7),
                          ),
                        ),
                      );
                    }),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            student.hoTen,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'NS: ${student.ngaySinh} • Ngày $_selectedDay/$_tableMonth'
                            '${isFuture ? " (Hẹn ${_scheduleSettings.timeLabel})" : ""}',
                            style: TextStyle(
                              fontSize: 12,
                              color: isFuture
                                  ? const Color(0xFF0D9488)
                                  : (isDark
                                      ? const Color(0xFF94A3B8)
                                      : const Color(0xFF64748B)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (cell != null && cell.title.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1E293B)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      cell.title,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: isDark
                            ? const Color(0xFFCBD5E1)
                            : const Color(0xFF475569),
                      ),
                    ),
                  ),
                ],
                if (isEditable) ...[
                  const SizedBox(height: 14),
                  Text(
                    isFuture
                        ? 'Hẹn tự nhập lúc ${_scheduleSettings.timeLabel} ngày $_selectedDay/$_tableMonth'
                        : 'Chọn nhanh trạng thái ngày này',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildCodeOptionChip(
                        ctx: ctx,
                        label: isFuture ? 'Bỏ hẹn (Có mặt)' : 'Có mặt',
                        code: '',
                        selected: currentCode.isEmpty,
                        color: const Color(0xFF059669),
                        onPick: () => _setCellCode(student, _selectedDay, ''),
                      ),
                      _buildCodeOptionChip(
                        ctx: ctx,
                        label: 'P • Có phép',
                        code: 'P',
                        selected: currentCode == 'P',
                        color: const Color(0xFFD97706),
                        onPick: () => _setCellCode(student, _selectedDay, 'P'),
                      ),
                      _buildCodeOptionChip(
                        ctx: ctx,
                        label: 'K • Không phép',
                        code: 'K',
                        selected: currentCode == 'K',
                        color: const Color(0xFFDC2626),
                        onPick: () => _setCellCode(student, _selectedDay, 'K'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    is2Buoi
                        ? 'Mã 2 buổi / ngày (Lớp học 2 buổi)'
                        : 'Mã theo buổi (Sáng / Chiều)',
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      for (final item in const [
                        ['SP', 'Sáng phép', 0xFFD97706],
                        ['CP', 'Chiều phép', 0xFFD97706],
                        ['SPCP', 'Phép cả ngày', 0xFFD97706],
                        ['SK', 'Sáng K.phép', 0xFFDC2626],
                        ['CK', 'Chiều K.phép', 0xFFDC2626],
                        ['SKCK', 'K.phép cả ngày', 0xFFDC2626],
                        ['SPCK', 'Sáng P • Chiều K', 0xFF7C3AED],
                        ['SKCP', 'Sáng K • Chiều P', 0xFF7C3AED],
                      ])
                        _buildCodeOptionChip(
                          ctx: ctx,
                          label: '${item[0]} • ${item[1]}',
                          code: item[0] as String,
                          selected: currentCode == item[0],
                          color: Color(item[2] as int),
                          onPick: () => _setCellCode(
                              student, _selectedDay, item[0] as String),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Bỏ tiết / Mã tùy chỉnh (VD: 345, S12, C34, SKC34)',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: customCtrl,
                          textCapitalization: TextCapitalization.characters,
                          maxLength: 10,
                          decoration: InputDecoration(
                            counterText: '',
                            isDense: true,
                            hintText: 'Nhập mã (VD: 123, C45...)',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () {
                          _setCellCode(
                              student, _selectedDay, customCtrl.text.trim());
                          Navigator.pop(ctx);
                        },
                        child: const Text('Áp dụng'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Icon(Icons.history_rounded, size: 16),
                    const SizedBox(width: 6),
                    Text(
                      'Lịch sử nghỉ tháng này (${history.length} ngày)',
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (history.isEmpty)
                  Text(
                    'Học sinh đi học đầy đủ trong tháng này.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                  )
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: history.map((h) {
                      final cls = _classifyCode(h['code']!);
                      final cColor = cls == 'excused'
                          ? const Color(0xFFD97706)
                          : (cls == 'unexcused'
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF7C3AED));
                      return Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: cColor.withValues(alpha: isDark ? 0.22 : 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border:
                              Border.all(color: cColor.withValues(alpha: 0.4)),
                        ),
                        child: Text(
                          '${h['weekday']} ${h['day']}/$_tableMonth: ${h['code']}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: cColor,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCodeOptionChip({
    required BuildContext ctx,
    required String label,
    required String code,
    required bool selected,
    required Color color,
    required VoidCallback onPick,
  }) {
    return InkWell(
      onTap: () {
        onPick();
        Navigator.pop(ctx);
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? color : color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? color : color.withValues(alpha: 0.4),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : color,
          ),
        ),
      ),
    );
  }

  void _showMonthSummarySheet() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final list = _students
        .where((s) =>
            s.totalTs > 0 || s.totalP > 0 || s.totalK > 0 || s.totalBoTiet > 0)
        .toList()
      ..sort((a, b) => b.totalTs.compareTo(a.totalTs));

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          maxChildSize: 0.9,
          minChildSize: 0.4,
          builder: (_, scrollCtrl) => Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: [
                    const Icon(Icons.bar_chart_rounded,
                        color: Color(0xFF0068B7)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Tổng hợp nghỉ ${_currentMonth?.label ?? ''} (${list.length} HS)',
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: list.isEmpty
                    ? const Center(
                        child:
                            Text('Chưa có học sinh nào nghỉ trong tháng này.'),
                      )
                    : ListView.separated(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.all(14),
                        itemCount: list.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final s = list[idx];
                          return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1E293B)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 28,
                                  child: Text(
                                    '${s.stt}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    s.hoTen,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5),
                                  ),
                                ),
                                _miniStatPill(
                                    'TS ${_fmtNum(s.totalTs)}',
                                    const Color(0xFF0284C7),
                                    isDark),
                                if (s.totalP > 0) ...[
                                  const SizedBox(width: 5),
                                  _miniStatPill('P ${_fmtNum(s.totalP)}',
                                      const Color(0xFFD97706), isDark),
                                ],
                                if (s.totalK > 0) ...[
                                  const SizedBox(width: 5),
                                  _miniStatPill('K ${_fmtNum(s.totalK)}',
                                      const Color(0xFFDC2626), isDark),
                                ],
                                if (s.totalBoTiet > 0) ...[
                                  const SizedBox(width: 5),
                                  _miniStatPill('BT ${_fmtNum(s.totalBoTiet)}',
                                      const Color(0xFF7C3AED), isDark),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _fmtNum(double v) {
    if (v == v.roundToDouble()) return '${v.toInt()}';
    return v.toStringAsFixed(1);
  }

  Widget _miniStatPill(String text, Color color, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.22 : 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final bgCard = theme.cardTheme.color ?? cs.surface;
    final borderCol = cs.outlineVariant.withValues(alpha: isDark ? 0.65 : 0.9);
    final subText =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    if (_loadingInit && !_hasInitialized) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Đang tải sổ điểm danh từ vnEdu...'),
          ],
        ),
      );
    }

    if (_error.isNotEmpty && _students.isEmpty && !_loadingTable) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.fact_check_outlined,
                  size: 48, color: Color(0xFF0068B7)),
              const SizedBox(height: 12),
              Text(
                _error,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: () => _initData(forceRefresh: true),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Thử lại'),
                  ),
                  OutlinedButton.icon(
                    onPressed: widget.onOpenVnEduWeb,
                    icon: const Icon(Icons.public_rounded, size: 18),
                    label: const Text('Mở tab vnEdu'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    int countP = 0;
    int countK = 0;
    int countOther = 0;
    int countMonthAbsent = 0;
    for (final s in _students) {
      final code = _effectiveCode(s, _selectedDay);
      final cls = _classifyCode(code);
      if (cls == 'excused') countP++;
      if (cls == 'unexcused') countK++;
      if (cls == 'other') countOther++;
      if (s.totalTs > 0 || s.totalBoTiet > 0) countMonthAbsent++;
    }
    final totalStudents = _students.length;
    final countPresent = totalStudents - countP - countK - countOther;

    final q = _searchQuery.trim().toLowerCase();
    final filteredStudents = _students.where((s) {
      if (q.isNotEmpty) {
        final matchName = s.hoTen.toLowerCase().contains(q);
        final matchStt = '${s.stt}' == q;
        final matchMa = s.maHs.toLowerCase().contains(q);
        if (!matchName && !matchStt && !matchMa) return false;
      }
      if (_filterMode == 'absent_day') {
        return _effectiveCode(s, _selectedDay).isNotEmpty;
      }
      if (_filterMode == 'absent_month') {
        return s.totalTs > 0 || s.totalBoTiet > 0;
      }
      if (_filterMode == 'unsaved') {
        return _studentHasAnyUnsaved(s);
      }
      return true;
    }).toList();

    final dayObj = _currentDayObj;
    final isFutureSelected = _isFutureDay(_selectedDay);
    final isTodaySelected = _isTodayDay(_selectedDay);
    final isDayEditable = dayObj?.editable == true;
    final isHomeroom =
        _homeroomLopId.isNotEmpty && _selectedLopId == _homeroomLopId;

    return Column(
      children: [
        // 1. Compact Header Controls: Khối / Lớp / Tháng + Reload
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          decoration: BoxDecoration(
            color: bgCard,
            border: Border(bottom: BorderSide(color: borderCol)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  if (_khois.length > 1) ...[
                    SizedBox(
                      width: 86,
                      child: _compactDropdown(
                        isDark: isDark,
                        value: _khois.any((k) => k.id == _selectedKhoiId)
                            ? _selectedKhoiId
                            : null,
                        items: _khois
                            .map((k) => DropdownMenuItem(
                                  value: k.id,
                                  child: Text(k.ten,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700)),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) _onChangeKhoi(v);
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    flex: 5,
                    child: _compactDropdown(
                      isDark: isDark,
                      value: _lops.any((l) => l.id == _selectedLopId)
                          ? _selectedLopId
                          : null,
                      items: _lops
                          .map((l) => DropdownMenuItem(
                                value: l.id,
                                child: Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        'Lớp ${l.ten}',
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    if (l.id == _homeroomLopId) ...[
                                      const SizedBox(width: 4),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 5, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF059669)
                                              .withValues(alpha: 0.16),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: const Text(
                                          'CN',
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF059669),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) _onChangeLop(v);
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 6,
                    child: _compactDropdown(
                      isDark: isDark,
                      value: _months.any((m) => m.id == _selectedMonthId)
                          ? _selectedMonthId
                          : null,
                      items: _months
                          .map((m) => DropdownMenuItem(
                                value: m.id,
                                child: Text(
                                  m.label,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700),
                                ),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) _onChangeMonth(v);
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Tải lại bảng điểm danh',
                    onPressed: _loadingTable
                        ? null
                        : () => _loadTable(preserveDay: true),
                    icon: _loadingTable
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded, size: 20),
                  ),
                ],
              ),
              if (_gvcnName.isNotEmpty || _quyenHan.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      isHomeroom
                          ? Icons.verified_user_rounded
                          : Icons.person_outline_rounded,
                      size: 13.5,
                      color: isHomeroom ? const Color(0xFF059669) : subText,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        [
                          if (_gvcnName.isNotEmpty) 'GVCN: $_gvcnName',
                          if (_currentLop?.is2Buoi == true) '2 buổi/ngày',
                          if (!_canEdit && _quyenHan.isNotEmpty) _quyenHan,
                        ].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: subText),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),

        // 2. Horizontal Day Strip (1..31)
        if (_days.isNotEmpty)
          Container(
            height: 68,
            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
            child: ListView.builder(
              controller: _dayScrollController,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              itemCount: _days.length,
              itemBuilder: (_, idx) {
                final d = _days[idx];
                final isSelected = d.day == _selectedDay;
                final absentCount = _countAbsencesForDay(d.day);
                final schedCount = _countScheduledForDay(d.day);
                final isFuture = _isFutureDay(d.day);
                final isWeekend = d.isSat || d.isSun;

                Color chipBg;
                Color chipBorder;
                Color dayTextCol;
                if (isSelected) {
                  chipBg = isFuture
                      ? const Color(0xFF0D9488)
                      : const Color(0xFF0068B7);
                  chipBorder = chipBg;
                  dayTextCol = Colors.white;
                } else if (d.isToday) {
                  chipBg = isDark
                      ? const Color(0xFF059669).withValues(alpha: 0.22)
                      : const Color(0xFFDCFCE7);
                  chipBorder = const Color(0xFF10B981);
                  dayTextCol =
                      isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857);
                } else if (schedCount > 0) {
                  chipBg = isDark
                      ? const Color(0xFF0D9488).withValues(alpha: 0.22)
                      : const Color(0xFFCCFBF1);
                  chipBorder = const Color(0xFF0D9488);
                  dayTextCol =
                      isDark ? const Color(0xFF5EEAD4) : const Color(0xFF0F766E);
                } else if (!d.editable) {
                  chipBg = isDark
                      ? const Color(0xFF1E293B).withValues(alpha: 0.55)
                      : const Color(0xFFF1F5F9);
                  chipBorder = borderCol;
                  dayTextCol = subText.withValues(alpha: isFuture ? 0.8 : 0.55);
                } else if (isWeekend) {
                  chipBg = isDark
                      ? const Color(0xFF7C2D12).withValues(alpha: 0.22)
                      : const Color(0xFFFFF7ED);
                  chipBorder = isDark
                      ? const Color(0xFF9A3412).withValues(alpha: 0.5)
                      : const Color(0xFFFED7AA);
                  dayTextCol =
                      isDark ? const Color(0xFFFDBA74) : const Color(0xFFC2410C);
                } else {
                  chipBg = bgCard;
                  chipBorder = borderCol;
                  dayTextCol = isDark
                      ? const Color(0xFFF1F5F9)
                      : const Color(0xFF0F172A);
                }

                return GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _selectedDay = d.day);
                  },
                  child: Container(
                    width: 48,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      color: chipBg,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: chipBorder,
                        width: isSelected || d.isToday || schedCount > 0
                            ? 1.5
                            : 1,
                      ),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              d.isToday ? 'Nay' : d.weekday,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: isSelected
                                    ? Colors.white.withValues(alpha: 0.9)
                                    : (d.isToday ? dayTextCol : subText),
                              ),
                            ),
                            const SizedBox(height: 1),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${d.day}',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: dayTextCol,
                                  ),
                                ),
                                if (!d.editable) ...[
                                  const SizedBox(width: 1),
                                  Icon(
                                    isFuture
                                        ? Icons.schedule_rounded
                                        : Icons.lock_outline_rounded,
                                    size: 10,
                                    color: isSelected
                                        ? Colors.white70
                                        : (isFuture
                                            ? const Color(0xFF0D9488)
                                            : subText.withValues(alpha: 0.7)),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                        if (absentCount > 0)
                          Positioned(
                            top: 3,
                            right: 3,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 0.5),
                              decoration: BoxDecoration(
                                color: schedCount > 0
                                    ? const Color(0xFF0D9488)
                                    : (isSelected
                                        ? const Color(0xFFF37021)
                                        : const Color(0xFFDC2626)),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '$absentCount',
                                style: const TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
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

        // 3. KPI Summary + Quick Actions Bar
        if (_students.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: bgCard,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: borderCol),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      _kpiCell('Có mặt', '$countPresent/$totalStudents',
                          const Color(0xFF059669), isDark),
                      const SizedBox(width: 6),
                      _kpiCell('Có phép', '$countP', const Color(0xFFD97706),
                          isDark),
                      const SizedBox(width: 6),
                      _kpiCell('K.phép', '$countK', const Color(0xFFDC2626),
                          isDark),
                      const SizedBox(width: 6),
                      _kpiCell('Khác', '$countOther', const Color(0xFF7C3AED),
                          isDark),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_weekdayFull(dayObj?.weekday ?? '')} • $_selectedDay/$_tableMonth'
                          '${isFutureSelected ? ' (Hẹn trước)' : (isDayEditable ? '' : ' (Chỉ xem)')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: isFutureSelected
                                ? const Color(0xFF0D9488)
                                : (isDayEditable
                                    ? (isDark
                                        ? const Color(0xFFE2E8F0)
                                        : const Color(0xFF1E293B))
                                    : const Color(0xFFF59E0B)),
                          ),
                        ),
                      ),
                      // Hẹn giờ tự nhập pill
                      InkWell(
                        onTap: _showScheduleManagerSheet,
                        borderRadius: BorderRadius.circular(9),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0D9488)
                                .withValues(alpha: isDark ? 0.24 : 0.12),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.schedule_send_rounded,
                                  size: 13.5, color: Color(0xFF0D9488)),
                              const SizedBox(width: 3),
                              Text(
                                _scheduledEntries.isNotEmpty
                                    ? '${_scheduleSettings.timeLabel} (${_scheduledEntries.length})'
                                    : 'Hẹn ${_scheduleSettings.timeLabel}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0D9488),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      InkWell(
                        onTap: _showMonthSummarySheet,
                        borderRadius: BorderRadius.circular(9),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0284C7)
                                .withValues(alpha: isDark ? 0.22 : 0.1),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.bar_chart_rounded,
                                  size: 13.5, color: Color(0xFF0284C7)),
                              SizedBox(width: 3),
                              Text(
                                'Tháng',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0284C7),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      InkWell(
                        onTap: _copyDailyReport,
                        borderRadius: BorderRadius.circular(9),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF059669)
                                .withValues(alpha: isDark ? 0.22 : 0.1),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.copy_rounded,
                                  size: 13.5, color: Color(0xFF059669)),
                              SizedBox(width: 3),
                              Text(
                                'Báo cáo',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF059669),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

        // 3b. Future-day scheduling banner
        if (_students.isNotEmpty && isFutureSelected && _canEdit)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFF0D9488)
                    .withValues(alpha: isDark ? 0.2 : 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFF0D9488).withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.schedule_rounded,
                      size: 16, color: Color(0xFF0D9488)),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'Ngày sắp tới: bấm P / K để hẹn trước — sang ngày $_selectedDay/$_tableMonth khung ${_scheduleSettings.timeLabel} app sẽ tự nhập (quá giờ sẽ tự bỏ qua).',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? const Color(0xFF99F6E4)
                            : const Color(0xFF115E59),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _showScheduleManagerSheet,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      'Đổi giờ',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0D9488),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

        // 4. Search & Filter Chips
        if (_students.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Column(
              children: [
                SizedBox(
                  height: 38,
                  child: TextField(
                    controller: _searchController,
                    onChanged: (v) => setState(() => _searchQuery = v),
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Tìm nhanh theo tên hoặc STT...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded, size: 16),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                      isDense: true,
                      filled: true,
                      fillColor: bgCard,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: borderCol),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: borderCol),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 30,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      _filterChip('all', 'Tất cả ($totalStudents)', isDark),
                      const SizedBox(width: 6),
                      _filterChip(
                        'absent_day',
                        'Vắng ngày $_selectedDay (${countP + countK + countOther})',
                        isDark,
                      ),
                      const SizedBox(width: 6),
                      _filterChip(
                        'absent_month',
                        'Có nghỉ tháng ($countMonthAbsent)',
                        isDark,
                      ),
                      if (_pendingChanges.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        _filterChip(
                          'unsaved',
                          'Chưa lưu (${_pendingChanges.length})',
                          isDark,
                          accent: const Color(0xFFF37021),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),

        // 5. Student Attendance List
        Expanded(
          child: _loadingTable
              ? const Center(child: CircularProgressIndicator())
              : filteredStudents.isEmpty
                  ? Center(
                      child: Text(
                        _filterMode == 'absent_day'
                            ? 'Không có học sinh nào vắng trong ngày $_selectedDay.'
                            : 'Không tìm thấy học sinh phù hợp.',
                        style: TextStyle(color: subText, fontSize: 13.5),
                      ),
                    )
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(
                        12,
                        2,
                        12,
                        _pendingChanges.isNotEmpty ? 84 : 20,
                      ),
                      itemCount: filteredStudents.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 7),
                      itemBuilder: (_, idx) {
                        final s = filteredStudents[idx];
                        return _buildStudentCard(
                          student: s,
                          isDark: isDark,
                          bgCard: bgCard,
                          borderCol: borderCol,
                          subText: subText,
                        );
                      },
                    ),
        ),

        // 6. Sticky Unsaved Changes Bar (with optional Same-Day Schedule button!)
        if (_pendingChanges.isNotEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              border: Border(
                top: BorderSide(
                  color: const Color(0xFFF37021).withValues(alpha: 0.45),
                  width: 1.5,
                ),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                  blurRadius: 10,
                  offset: const Offset(0, -3),
                ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${_pendingChanges.length} thay đổi chưa lưu',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        'Lưu ngay hoặc hẹn giờ cùng ngày',
                        style: TextStyle(fontSize: 11, color: subText),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() {
                            _pendingChanges.clear();
                            if (_filterMode == 'unsaved') _filterMode = 'all';
                          }),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 36),
                  ),
                  child: const Text('Hủy'),
                ),
                if (isTodaySelected && _canScheduleSameDayNow) ...[
                  const SizedBox(width: 4),
                  OutlinedButton(
                    onPressed: _saving ? null : _queuePendingChangesForSameDay,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF0D9488),
                      side: const BorderSide(color: Color(0xFF0D9488)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 9),
                    ),
                    child: Text('Hẹn ${_scheduleSettings.timeLabel}'),
                  ),
                ],
                const SizedBox(width: 6),
                FilledButton.icon(
                  onPressed: _saving ? null : _saveChanges,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0068B7),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 13, vertical: 10),
                  ),
                  icon: _saving
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.cloud_upload_rounded, size: 17),
                  label: Text(_saving ? 'Lưu...' : 'Lưu ngay'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildStudentCard({
    required _DdStudent student,
    required bool isDark,
    required Color bgCard,
    required Color borderCol,
    required Color subText,
  }) {
    final cell = student.cells[_selectedDay];
    final code = _effectiveCode(student, _selectedDay);
    final cls = _classifyCode(code);
    final modified = _isModified(student, _selectedDay);
    final schedEntry = _findScheduledEntry(student, _selectedDay);
    final isFuture = _isFutureDay(_selectedDay);
    final editable = (cell?.editable == true) || (isFuture && _canEdit);

    Color statusColor;
    if (cls == 'excused') {
      statusColor = const Color(0xFFD97706);
    } else if (cls == 'unexcused') {
      statusColor = const Color(0xFFDC2626);
    } else if (cls == 'other') {
      statusColor = const Color(0xFF7C3AED);
    } else {
      statusColor = const Color(0xFF059669);
    }

    final isCustomCode = code.isNotEmpty && code != 'P' && code != 'K';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: bgCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: modified
              ? const Color(0xFFF37021)
              : (schedEntry != null
                  ? const Color(0xFF0D9488)
                  : (code.isNotEmpty
                      ? statusColor.withValues(alpha: 0.45)
                      : borderCol)),
          width: (modified || schedEntry != null) ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: [
          // STT badge
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${student.stt}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: statusColor,
                  ),
                ),
              ),
              if (modified || schedEntry != null)
                Positioned(
                  top: -3,
                  right: -3,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: modified
                          ? const Color(0xFFF37021)
                          : const Color(0xFF0D9488),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 10),
          // Student info
          Expanded(
            child: InkWell(
              onTap: () => _showCodePickerSheet(student),
              borderRadius: BorderRadius.circular(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          student.hoTen,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (isCustomCode) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            code,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: statusColor,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      if (schedEntry != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0D9488)
                                .withValues(alpha: isDark ? 0.24 : 0.12),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            'Hẹn ${schedEntry.timeLabel}',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0D9488),
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                      ] else
                        Text(
                          student.ngaySinh,
                          style: TextStyle(fontSize: 11, color: subText),
                        ),
                      if (student.totalTs > 0 || student.totalBoTiet > 0) ...[
                        Text(' • ',
                            style: TextStyle(fontSize: 11, color: subText)),
                        if (student.totalP > 0)
                          Text(
                            'P:${_fmtNum(student.totalP)} ',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFD97706),
                            ),
                          ),
                        if (student.totalK > 0)
                          Text(
                            'K:${_fmtNum(student.totalK)} ',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFDC2626),
                            ),
                          ),
                        if (student.totalBoTiet > 0)
                          Text(
                            'BT:${_fmtNum(student.totalBoTiet)}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF7C3AED),
                            ),
                          ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          // 1-Tap Action Buttons or Read-Only Badge
          if (editable)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _quickToggleBtn(
                  label: '✓',
                  active: code.isEmpty,
                  color: const Color(0xFF059669),
                  isDark: isDark,
                  onTap: () => _setCellCode(student, _selectedDay, ''),
                ),
                const SizedBox(width: 4),
                _quickToggleBtn(
                  label: 'P',
                  active: code == 'P',
                  color: const Color(0xFFD97706),
                  isDark: isDark,
                  onTap: () => _setCellCode(
                    student,
                    _selectedDay,
                    code == 'P' ? '' : 'P',
                  ),
                ),
                const SizedBox(width: 4),
                _quickToggleBtn(
                  label: 'K',
                  active: code == 'K',
                  color: const Color(0xFFDC2626),
                  isDark: isDark,
                  onTap: () => _setCellCode(
                    student,
                    _selectedDay,
                    code == 'K' ? '' : 'K',
                  ),
                ),
                const SizedBox(width: 4),
                InkWell(
                  onTap: () => _showCodePickerSheet(student),
                  borderRadius: BorderRadius.circular(9),
                  child: Container(
                    width: 30,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isCustomCode
                          ? const Color(0xFF7C3AED).withValues(alpha: 0.2)
                          : (isDark
                              ? const Color(0xFF334155).withValues(alpha: 0.5)
                              : const Color(0xFFF1F5F9)),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      Icons.more_horiz_rounded,
                      size: 17,
                      color: isCustomCode ? const Color(0xFF7C3AED) : subText,
                    ),
                  ),
                ),
              ],
            )
          else
            InkWell(
              onTap: () => _showCodePickerSheet(student),
              borderRadius: BorderRadius.circular(9),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  code.isEmpty ? 'Có mặt' : code,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: statusColor,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _quickToggleBtn({
    required String label,
    required bool active,
    required Color color,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        width: 34,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active
              ? color
              : (isDark
                  ? const Color(0xFF0F172A)
                  : const Color(0xFFF8FAFC)),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: active
                ? color
                : (isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFCBD5E1)),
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
                    : const Color(0xFF475569)),
          ),
        ),
      ),
    );
  }

  Widget _kpiCell(String label, String value, Color color, bool isDark) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.18 : 0.09),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: isDark
                    ? const Color(0xFFCBD5E1)
                    : const Color(0xFF475569),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(
    String id,
    String label,
    bool isDark, {
    Color accent = const Color(0xFF0068B7),
  }) {
    final selected = _filterMode == id;
    return InkWell(
      onTap: () => setState(() => _filterMode = id),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? accent
              : (isDark ? const Color(0xFF1E293B) : Colors.white),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? accent
                : (isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFCBD5E1)),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: selected
                ? Colors.white
                : (isDark
                    ? const Color(0xFFCBD5E1)
                    : const Color(0xFF334155)),
          ),
        ),
      ),
    );
  }

  Widget _compactDropdown({
    required bool isDark,
    required String? value,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          isDense: true,
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}
