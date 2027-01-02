import 'dart:async';
import 'package:flutter/material.dart';
import '../services/app_shared_data_store.dart';
import '../services/shared_sync_hub_service.dart';
import '../utils/input_sanitizer.dart';
import '../utils/ppct_lookup_controller.dart';
import 'package:flutter/services.dart';
import '../services/auto_activity_log_service.dart';
import '../services/offline_cache_service.dart';

const Map<int, String> kLbgTrangThaiLabels = {
  0: 'Bình thường',
  1: 'Nghỉ',
  2: 'Dạy thay',
  3: 'Dạy bù',
  4: 'Chèn lịch',
  5: 'Dạy chung',
  6: 'Phụ đạo',
  7: 'Bồi dưỡng',
  8: 'Dạy thêm',
  9: 'Coi thi',
  10: 'Đổi tiết',
};

/// Sinh danh sách tiết cho tuần mới [targetWeekNum] dựa trên các tiết của [sourceWeekLessons]
/// và lịch sử PPCT lớn nhất từ [allLessons].
List<LessonEntry> buildNextWeekLessonsFromOld({
  required List<LessonEntry> allLessons,
  required List<LessonEntry> sourceWeekLessons,
  required int targetWeekNum,
  bool autoIncrementPpct = true,
  bool skipNghi = true,
  String? targetTuNgay,
}) {
  // Tìm tiết PPCT lớn nhất hiện có theo từng nhóm (lop|mon|phanMon)
  final maxPpctByGroup = <String, int>{};
  for (final l in allLessons) {
    final gKey = '${l.lop.trim().toUpperCase()}|${l.mon.trim().toLowerCase()}|${l.phanMon.trim().toLowerCase()}';
    final n = int.tryParse(l.ppctRaw.replaceAll(RegExp(r'\D'), ''));
    if (n != null && n > (maxPpctByGroup[gKey] ?? 0)) {
      maxPpctByGroup[gKey] = n;
    }
  }

  // Sắp xếp tiết tuần nguồn theo Thứ -> Buổi -> Tiết
  final sorted = List<LessonEntry>.from(sourceWeekLessons)
    ..sort((a, b) {
      final c1 = a.thuNum.compareTo(b.thuNum);
      if (c1 != 0) return c1;
      final c2 = a.buoi.compareTo(b.buoi);
      if (c2 != 0) return c2;
      final ta = int.tryParse(a.tietTkb.replaceAll(RegExp(r'\D'), '')) ?? 0;
      final tb = int.tryParse(b.tietTkb.replaceAll(RegExp(r'\D'), '')) ?? 0;
      return ta.compareTo(tb);
    });

  DateTime? targetMonday;
  if (targetTuNgay != null && targetTuNgay.isNotEmpty) {
    final m = RegExp(r'(\d{1,2})/(\d{1,2})/(\d{4})').firstMatch(targetTuNgay);
    if (m != null) {
      targetMonday = DateTime(
        int.parse(m.group(3)!),
        int.parse(m.group(2)!),
        int.parse(m.group(1)!),
      );
    }
  }

  final runningPpct = Map<String, int>.from(maxPpctByGroup);
  final result = <LessonEntry>[];
  final targetKey = '$targetWeekNum';

  for (final src in sorted) {
    if (skipNghi && src.trangThai == 1) continue;
    final gKey = '${src.lop.trim().toUpperCase()}|${src.mon.trim().toLowerCase()}|${src.phanMon.trim().toLowerCase()}';

    String nextPpct = src.ppctRaw;
    if (autoIncrementPpct) {
      final prev = runningPpct[gKey] ??
          int.tryParse(src.ppctRaw.replaceAll(RegExp(r'\D'), ''));
      if (prev != null && prev > 0) {
        final next = prev + 1;
        runningPpct[gKey] = next;
        nextPpct = '$next';
      }
    }

    String ngay = '';
    String ngayFull = '';
    if (targetMonday != null && src.thuNum >= 2 && src.thuNum <= 8) {
      final d = targetMonday.add(Duration(days: src.thuNum - 2));
      ngay = '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
      ngayFull = '$ngay/${d.year}';
    } else if (src.ngayFull.isNotEmpty) {
      final m = RegExp(r'(\d{1,2})/(\d{1,2})/(\d{4})').firstMatch(src.ngayFull);
      if (m != null) {
        final srcDate = DateTime(
          int.parse(m.group(3)!),
          int.parse(m.group(2)!),
          int.parse(m.group(1)!),
        );
        final d = srcDate.add(const Duration(days: 7));
        ngay = '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
        ngayFull = '$ngay/${d.year}';
      }
    }

    result.add(
      LessonEntry(
        weekKey: targetKey,
        weekLabel: 'Tuần $targetWeekNum',
        thu: src.thu.isNotEmpty ? src.thu : 'Thứ ${src.thuNum}',
        thuNum: src.thuNum,
        ngay: ngay,
        ngayFull: ngayFull,
        buoi: src.buoi,
        tietTkb: src.tietTkb,
        lop: src.lop,
        mon: src.mon,
        phanMon: src.phanMon,
        khoi: src.khoi,
        ppctRaw: nextPpct,
        tenBai: autoIncrementPpct ? '' : src.tenBai,
        ghiChu: '',
        trangThai: 0,
        isCustomDraft: true,
      ),
    );
  }
  return result;
}

class KhdhLbgScreen extends StatefulWidget {
  final OfflineDashboardData data;
  final Future<void> Function(String uniqueKey, LocalLbgEdit edit)
      onSaveLocalEdit;
  final Future<void> Function(String uniqueKey)? onDeleteLocalEdit;
  final Future<void> Function(List<LessonEntry> lessons, {String? replaceWeekKey})?
      onSaveCustomLessons;
  final Future<void> Function(String uniqueKey)? onDeleteCustomLesson;
  final Future<void> Function(String weekKey)? onDeleteCustomWeek;
  final Future<void> Function() onSyncLbgFromWeb;
  final Future<Map<String, dynamic>> Function(
      String action, Map<String, dynamic> payload)? onBridgeCall;
  final VoidCallback? onOpenVnEduWeb;
  final VoidCallback? onOpenLbgExport;

  const KhdhLbgScreen({
    super.key,
    required this.data,
    required this.onSaveLocalEdit,
    this.onDeleteLocalEdit,
    this.onSaveCustomLessons,
    this.onDeleteCustomLesson,
    this.onDeleteCustomWeek,
    required this.onSyncLbgFromWeb,
    this.onBridgeCall,
    this.onOpenVnEduWeb,
    this.onOpenLbgExport,
  });

  @override
  State<KhdhLbgScreen> createState() => _KhdhLbgScreenState();
}

class _KhdhLbgScreenState extends State<KhdhLbgScreen> {
  String _selectedWeek = '';
  String _selectedClass = 'ALL';
  String _selectedMon = 'ALL';
  bool _onlyIssues = false;
  bool _showSearchBar = false;
  bool _warningsExpanded = false;
  bool _showAllProgressGroups = false;
  bool _autoCreateWeekend = false;
  bool _busy = false;
  List<Map<String, dynamic>> _officialWeeks = const [];
  final TextEditingController _searchCtrl = TextEditingController();

  static const int _kTabIndex = 6;
  int _lastStoreEpoch = AppSharedDataStore.instance.sessionEpoch;
  String _lastStoreNamHoc = AppSharedDataStore.instance.namHoc;
  int _lastStoreHocKy = AppSharedDataStore.instance.hocKy;
  bool _needsReload = false;

  void _resetScrollToTop() {
    final ctrl = PrimaryScrollController.maybeOf(context);
    if (ctrl != null && ctrl.hasClients) ctrl.jumpTo(0);
  }

  void _onActiveTabChanged() {
    if (!mounted) return;
    if (AppSharedDataStore.instance.activeTabIndex == _kTabIndex && _needsReload) {
      _needsReload = false;
      _resetScrollToTop();
      _syncDefaultWeek();
      setState(() {});
      _loadOfficialWeeksSilent();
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
      _syncDefaultWeek();
      setState(() {});
      _loadOfficialWeeksSilent();
    }
  }

  @override
  void initState() {
    super.initState();
    AppSharedDataStore.instance.addTabListener(_onActiveTabChanged);
    AppSharedDataStore.instance.addListener(_onSharedStoreChanged);
    _syncDefaultWeek();
    _loadAutoCreatePref();
    _loadOfficialWeeksSilent();
  }

  Future<void> _loadOfficialWeeksSilent() async {
    if (widget.onBridgeCall == null) return;
    final int reqEpoch = AppSharedDataStore.instance.sessionEpoch;
    try {
      final res = await widget.onBridgeCall!('MOBILE_LBG_GET_WEEKS', {});
      if (!mounted || AppSharedDataStore.instance.sessionEpoch != reqEpoch) return;
      if (res['ok'] == true && res['weeks'] is List) {
        final list = (res['weeks'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .where((e) => ((e['tuan'] as num?)?.toInt() ?? 0) > 0)
            .toList();
        if (list.isNotEmpty) {
          setState(() => _officialWeeks = list);
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    AppSharedDataStore.instance.removeTabListener(_onActiveTabChanged);
    AppSharedDataStore.instance.removeListener(_onSharedStoreChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAutoCreatePref() async {
    final enabled = await OfflineCacheService.isAutoCreateWeekendLbgEnabled();
    if (mounted) {
      setState(() => _autoCreateWeekend = enabled);
    }
  }

  Future<void> _toggleAutoCreateWeekend(bool val) async {
    setState(() => _autoCreateWeekend = val);
    await OfflineCacheService.setAutoCreateWeekendLbgEnabled(val);
    await AutoActivityLogService.log(
      category: 'lbg',
      title: val
          ? 'Bật tự động tạo LBG cuối tuần'
          : 'Tắt tự động tạo LBG cuối tuần',
      detail: val
          ? 'Nếu đến Chủ Nhật chưa có LBG tuần mới, app sẽ tự tạo dựa theo tuần cũ.'
          : 'App sẽ không tự tạo LBG tuần mới vào cuối tuần.',
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            val
                ? 'Đã bật: Cuối tuần quên tạo LBG sẽ tự tạo từ tuần cũ.'
                : 'Đã tắt tự động tạo LBG cuối tuần.',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  void didUpdateWidget(covariant KhdhLbgScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final weeks = _availableWeeks;
    final oldWeeks = oldWidget.data.lessons
        .map((l) => l.weekKey)
        .where((w) => w.isNotEmpty)
        .toSet()
        .toList()
      ..sort((a, b) {
        final na = int.tryParse(a.replaceAll(RegExp(r'\D'), '')) ?? 0;
        final nb = int.tryParse(b.replaceAll(RegExp(r'\D'), '')) ?? 0;
        return na.compareTo(nb);
      });
    final hadNewerWeekAdded = oldWeeks.isNotEmpty &&
        weeks.isNotEmpty &&
        _selectedWeek == oldWeeks.last &&
        weeks.last != oldWeeks.last;
    final selectable = _selectableWeeks;
    if (_selectedWeek.isEmpty ||
        hadNewerWeekAdded ||
        (_selectedWeek != 'ALL' && !selectable.contains(_selectedWeek))) {
      _syncDefaultWeek();
    }
  }

  List<String> get _selectableWeeks {
    final lessonWeeks = _availableWeeks;
    final keyByNum = <int, String>{};
    int maxNum = 35;
    for (final w in lessonWeeks) {
      final n = _weekNum(w);
      if (n > 0) {
        keyByNum[n] = w;
        if (n + 1 > maxNum) maxNum = n + 1;
      }
    }
    for (final ow in _officialWeeks) {
      final n = (ow['tuan'] as num?)?.toInt() ?? 0;
      if (n > 0) {
        keyByNum.putIfAbsent(n, () => '$n');
        if (n > maxNum) maxNum = n;
      }
    }
    for (int n = 1; n <= maxNum; n++) {
      keyByNum.putIfAbsent(n, () => '$n');
    }
    final nums = keyByNum.keys.toList()..sort();
    return nums.map((n) => keyByNum[n]!).toList();
  }

  bool _weekHasLessons(String weekKey) {
    final n = _weekNum(weekKey);
    if (n <= 0) return false;
    return widget.data.lessons.any((l) => _weekNum(l.weekKey) == n);
  }

  void _selectWeekByNum(int targetWeekNum) {
    final match = _selectableWeeks.where((w) => _weekNum(w) == targetWeekNum);
    setState(() {
      _selectedWeek = match.isNotEmpty ? match.first : '$targetWeekNum';
    });
  }

  List<String> get _availableWeeks {
    final weeks = widget.data.lessons
        .map((l) => l.weekKey)
        .where((w) => w.isNotEmpty)
        .toSet()
        .toList()
      ..sort((a, b) {
        final na = int.tryParse(a.replaceAll(RegExp(r'\D'), '')) ?? 0;
        final nb = int.tryParse(b.replaceAll(RegExp(r'\D'), '')) ?? 0;
        return na.compareTo(nb);
      });
    return weeks;
  }

  bool _isHolidayLesson(LessonEntry l) {
    final st = (l.trangThai != 0 ? (kLbgTrangThaiLabels[l.trangThai] ?? '') : '').toLowerCase();
    final gc = l.ghiChu.toLowerCase();
    final tb = l.tenBai.toLowerCase();
    final combined = '$st $gc $tb';
    return combined.contains('nghỉ') ||
        combined.contains('nghi le') ||
        combined.contains('nghỉ lễ') ||
        combined.contains('nghỉ tết') ||
        combined.contains('không dạy') ||
        combined.contains('khong day') ||
        l.trangThai == 2 ||
        l.trangThai == 3;
  }

  bool _isUnsignedLesson(LessonEntry l) {
    if (_isHolidayLesson(l)) return false;
    final wNum = int.tryParse(l.weekKey.replaceAll(RegExp(r'\D'), '')) ?? -1;
    final lLop = l.lop.trim().toUpperCase();
    final lMon = OfflineCacheService.normalizeVn(l.mon);
    for (final a in widget.data.unsignedAlerts) {
      if (wNum > 0 && a.tuan != wNum) continue;
      if (a.thuNum > 0 && l.thuNum > 0 && a.thuNum != l.thuNum) continue;
      final aLops = a.lop
          .split(RegExp(r'[,;]'))
          .map((e) => e.trim().toUpperCase())
          .where((e) => e.isNotEmpty)
          .toList();
      if (aLops.isNotEmpty && !aLops.contains(lLop)) continue;
      final aMon = OfflineCacheService.normalizeVn(a.mon);
      if (lMon == aMon || lMon.contains(aMon) || aMon.contains(lMon)) {
        return true;
      }
    }
    return false;
  }

  DateTime? _parseLessonDate(String dStr) {
    final m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(dStr.trim());
    if (m == null) return null;
    return DateTime(
      int.parse(m.group(3)!),
      int.parse(m.group(2)!),
      int.parse(m.group(1)!),
    );
  }

  /// Trả về: 'holiday' | 'unsigned' | 'upcoming' | 'signed'
  String _lessonSignStatusKey(LessonEntry l) {
    if (_isHolidayLesson(l)) return 'holiday';
    if (_isUnsignedLesson(l)) return 'unsigned';
    final d = _parseLessonDate(l.ngayFull);
    final now = DateTime.now();
    final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59);
    if (d != null && d.isAfter(todayEnd)) return 'upcoming';
    return 'signed';
  }

  int _weekNum(String weekKey) =>
      int.tryParse(weekKey.replaceAll(RegExp(r'\D'), '')) ?? 0;

  void _syncDefaultWeek() {
    final weeks = _availableWeeks;
    if (weeks.isEmpty) {
      _selectedWeek = 'ALL';
      return;
    }
    final now = DateTime.now();
    final ddMm =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}';
    for (final l in widget.data.lessons) {
      if (l.ngayFull.contains(ddMm) || l.ngay.contains(ddMm)) {
        _selectedWeek = l.weekKey;
        return;
      }
    }
    if (widget.data.unsignedAlerts.isNotEmpty) {
      final w = widget.data.unsignedAlerts.first.tuan.toString();
      final match = weeks.where((k) => k.replaceAll(RegExp(r'\D'), '') == w);
      if (match.isNotEmpty) {
        _selectedWeek = match.first;
        return;
      }
    }
    _selectedWeek = weeks.last;
  }

  void _stepWeek(int delta) {
    final weeks = _selectableWeeks;
    if (weeks.isEmpty) return;
    if (_selectedWeek == 'ALL') {
      setState(() => _selectedWeek = delta > 0 ? weeks.first : weeks.last);
      return;
    }
    final idx = weeks.indexOf(_selectedWeek);
    if (idx < 0) return;
    final next = idx + delta;
    if (next >= 0 && next < weeks.length) {
      setState(() => _selectedWeek = weeks[next]);
    }
  }

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : null,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  // ==================== CHỈNH SỬA / THÊM TIẾT LBG ====================
  Future<void> _openEditLessonSheet(
    LessonEntry lesson, {
    bool isNewLesson = false,
  }) async {
    final ppctCtrl = TextEditingController(text: lesson.ppctRaw);
    final tenBaiCtrl = TextEditingController(text: lesson.tenBai);
    final ghiChuCtrl = TextEditingController(text: lesson.ghiChu);
    final lopCtrl = TextEditingController(text: lesson.lop);
    final monCtrl = TextEditingController(text: lesson.mon);
    int thuNum = lesson.thuNum >= 2 && lesson.thuNum <= 7 ? lesson.thuNum : 2;
    String buoi = lesson.buoi == '2' ? '2' : '1';
    String tietTkb = lesson.tietTkb.isNotEmpty ? lesson.tietTkb : '1';
    int trangThai = kLbgTrangThaiLabels.containsKey(lesson.trangThai)
        ? lesson.trangThai
        : 0;
    final ppctCtrlHelper = PpctLookupController()
      ..setManualTitle(tenBaiCtrl.text.trim().isNotEmpty);
    bool pushing = false;

    final existingClasses = widget.data.lessons
        .map((e) => e.lop)
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    final existingMons = widget.data.lessons
        .map((e) => e.mon)
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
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
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF64748B)
                            : Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    isNewLesson
                        ? 'Thêm tiết mới • Tuần ${_weekNum(lesson.weekKey)}'
                        : 'Sửa tiết LBG • ${lesson.mon} (${lesson.lop})',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (!isNewLesson)
                    Text(
                      'Tuần ${_weekNum(lesson.weekKey)} • Thứ ${lesson.thuNum} (${lesson.ngayFull.isNotEmpty ? lesson.ngayFull : lesson.ngay}) • ${lesson.buoiLabel} • Tiết ${lesson.tietTkb}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  if (lesson.hasPpctIssue) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '⚠️ ${lesson.ppctIssueMessage ?? "Nghi ngờ nhảy tiết PPCT"}',
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFFFCA5A5)
                              : Colors.red.shade800,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                  if (isNewLesson) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            value: thuNum,
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'Thứ'),
                            items: [2, 3, 4, 5, 6, 7]
                                .map((t) => DropdownMenuItem(
                                      value: t,
                                      child: Text('Thứ $t'),
                                    ))
                                .toList(),
                            onChanged: (v) =>
                                setModalState(() => thuNum = v ?? 2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: buoi,
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'Buổi'),
                            items: const [
                              DropdownMenuItem(value: '1', child: Text('Sáng')),
                              DropdownMenuItem(value: '2', child: Text('Chiều')),
                            ],
                            onChanged: (v) =>
                                setModalState(() => buoi = v ?? '1'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: ['1', '2', '3', '4', '5'].contains(tietTkb)
                                ? tietTkb
                                : '1',
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'Tiết'),
                            items: ['1', '2', '3', '4', '5']
                                .map((t) => DropdownMenuItem(
                                      value: t,
                                      child: Text('Tiết $t'),
                                    ))
                                .toList(),
                            onChanged: (v) =>
                                setModalState(() => tietTkb = v ?? '1'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: existingClasses.isNotEmpty
                              ? DropdownButtonFormField<String>(
                                  value: existingClasses.contains(lopCtrl.text)
                                      ? lopCtrl.text
                                      : existingClasses.first,
                                  isDense: true,
                                  isExpanded: true,
                                  decoration:
                                      const InputDecoration(labelText: 'Lớp'),
                                  items: existingClasses
                                      .map((c) => DropdownMenuItem(
                                            value: c,
                                            child: Text(c),
                                          ))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v == null) return;
                                    lopCtrl.text = v;
                                    if (widget.onBridgeCall != null && ppctCtrl.text.trim().isNotEmpty) {
                                      ppctCtrlHelper.schedule(
                                        delay: const Duration(milliseconds: 350),
                                        fetcher: () async {
                                          final res = await widget.onBridgeCall!('MOBILE_LBG_LOOKUP_PPCT', {
                                            'tuan': _weekNum(lesson.weekKey),
                                            'lop': lopCtrl.text.trim(),
                                            'mon': monCtrl.text.trim(),
                                            'phanMon': lesson.phanMon,
                                            'khoi': lesson.khoi,
                                            'tiet': ppctCtrl.text.trim(),
                                          });
                                          return PpctLookupOutcome.fromBridge(res);
                                        },
                                        onApplyTitle: (tb) => tenBaiCtrl.text = tb,
                                        onStateChanged: () {
                                          if (ctx.mounted) setModalState(() {});
                                        },
                                      );
                                    }
                                  },
                                )
                              : TextField(
                                  controller: lopCtrl,
                                  decoration:
                                      const InputDecoration(labelText: 'Lớp (VD: 7A1)'),
                                ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: existingMons.isNotEmpty
                              ? DropdownButtonFormField<String>(
                                  value: existingMons.contains(monCtrl.text)
                                      ? monCtrl.text
                                      : existingMons.first,
                                  isDense: true,
                                  isExpanded: true,
                                  decoration:
                                      const InputDecoration(labelText: 'Môn học'),
                                  items: existingMons
                                      .map((m) => DropdownMenuItem(
                                            value: m,
                                            child: Text(
                                              m,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v == null) return;
                                    monCtrl.text = v;
                                    if (widget.onBridgeCall != null && ppctCtrl.text.trim().isNotEmpty) {
                                      ppctCtrlHelper.schedule(
                                        delay: const Duration(milliseconds: 350),
                                        fetcher: () async {
                                          final res = await widget.onBridgeCall!('MOBILE_LBG_LOOKUP_PPCT', {
                                            'tuan': _weekNum(lesson.weekKey),
                                            'lop': lopCtrl.text.trim(),
                                            'mon': monCtrl.text.trim(),
                                            'phanMon': lesson.phanMon,
                                            'khoi': lesson.khoi,
                                            'tiet': ppctCtrl.text.trim(),
                                          });
                                          return PpctLookupOutcome.fromBridge(res);
                                        },
                                        onApplyTitle: (tb) => tenBaiCtrl.text = tb,
                                        onStateChanged: () {
                                          if (ctx.mounted) setModalState(() {});
                                        },
                                      );
                                    }
                                  },
                                )
                              : TextField(
                                  controller: monCtrl,
                                  decoration:
                                      const InputDecoration(labelText: 'Môn học'),
                                ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Builder(
                    builder: (_) {
                      Future<PpctLookupOutcome> fetchPpct() async {
                        final res = await widget.onBridgeCall!(
                          'MOBILE_LBG_LOOKUP_PPCT',
                          {
                            'tuan': _weekNum(lesson.weekKey),
                            'lop': isNewLesson
                                ? lopCtrl.text.trim()
                                : lesson.lop,
                            'mon': isNewLesson
                                ? monCtrl.text.trim()
                                : lesson.mon,
                            'phanMon': lesson.phanMon,
                            'khoi': lesson.khoi,
                            'tiet': ppctCtrl.text.trim(),
                          },
                        );
                        return PpctLookupOutcome.fromBridge(res);
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: ppctCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Tiết PPCT',
                                  ),
                                  onChanged: (_) {
                                    if (widget.onBridgeCall == null) return;
                                    if (ppctCtrl.text.trim().isEmpty) {
                                      ppctCtrlHelper.cancel();
                                      if (ctx.mounted) setModalState(() {});
                                      return;
                                    }
                                    ppctCtrlHelper.schedule(
                                      delay: const Duration(milliseconds: 450),
                                      fetcher: fetchPpct,
                                      onApplyTitle: (tb) => tenBaiCtrl.text = tb,
                                      onStateChanged: () {
                                        if (ctx.mounted) setModalState(() {});
                                      },
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (widget.onBridgeCall != null)
                                FilledButton.tonalIcon(
                                  onPressed: ppctCtrlHelper.isLoading
                                      ? null
                                      : () async {
                                          if (ppctCtrl.text.trim().isEmpty) return;
                                          await ppctCtrlHelper.runNow(
                                            fetcher: fetchPpct,
                                            onApplyTitle: (tb) {
                                              tenBaiCtrl.text = tb;
                                              _snack('Đã lấy tên bài từ PPCT vnEdu!');
                                            },
                                            onStateChanged: () {
                                              if (ctx.mounted) setModalState(() {});
                                            },
                                            forceOverwrite: true,
                                          );
                                          if (ppctCtrlHelper.isError &&
                                              ppctCtrlHelper.statusMessage.isNotEmpty) {
                                            _snack(ppctCtrlHelper.statusMessage, isError: true);
                                          }
                                        },
                                  icon: ppctCtrlHelper.isLoading
                                      ? const SizedBox(
                                          width: 15,
                                          height: 15,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      : const Icon(Icons.auto_fix_high_rounded, size: 17),
                                  label: const Text('Tra tên bài'),
                                ),
                            ],
                          ),
                          if (ppctCtrlHelper.statusMessage.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                ppctCtrlHelper.statusMessage,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: ppctCtrlHelper.isError
                                      ? Colors.redAccent
                                      : (ppctCtrlHelper.isLoading
                                          ? Colors.blueAccent
                                          : Colors.orange),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: tenBaiCtrl,
                    maxLines: 3,
                    onChanged: (v) => ppctCtrlHelper.markManualTitle(v),
                    decoration: const InputDecoration(
                      labelText: 'Tên bài dạy / Nội dung',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    value: trangThai,
                    isDense: true,
                    decoration: const InputDecoration(labelText: 'Trạng thái tiết'),
                    items: kLbgTrangThaiLabels.entries
                        .map((e) => DropdownMenuItem(
                              value: e.key,
                              child: Text(e.value),
                            ))
                        .toList(),
                    onChanged: (v) {
                      setModalState(() {
                        trangThai = v ?? 0;
                        if (trangThai == 9 && tenBaiCtrl.text.trim().isEmpty) {
                          tenBaiCtrl.text = 'Coi thi';
                          ppctCtrl.text = '0';
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: ghiChuCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Ghi chú',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      if (!isNewLesson &&
                          (widget.data.localEdits.containsKey(lesson.uniqueKey) ||
                              lesson.isCustomDraft)) ...[
                        OutlinedButton.icon(
                          onPressed: pushing
                              ? null
                              : () async {
                                  if (lesson.isCustomDraft &&
                                      widget.onDeleteCustomLesson != null) {
                                    await widget.onDeleteCustomLesson!(
                                        lesson.uniqueKey);
                                  } else if (widget.onDeleteLocalEdit != null) {
                                    await widget.onDeleteLocalEdit!(
                                        lesson.uniqueKey);
                                  }
                                  if (ctx.mounted) Navigator.pop(ctx);
                                },
                          icon: const Icon(Icons.delete_outline_rounded, size: 18),
                          label: Text(lesson.isCustomDraft ? 'Xóa tiết' : 'Hoàn tác'),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: pushing
                              ? null
                              : () async {
                                  setModalState(() => pushing = true);
                                  final now = DateTime.now();
                                  final stamp =
                                      '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

                                  final updatedLesson = isNewLesson
                                      ? LessonEntry(
                                          weekKey: lesson.weekKey,
                                          weekLabel: lesson.weekLabel,
                                          thu: 'Thứ $thuNum',
                                          thuNum: thuNum,
                                          ngay: '',
                                          ngayFull: '',
                                          buoi: buoi,
                                          tietTkb: tietTkb,
                                          lop: lopCtrl.text.trim().isNotEmpty
                                              ? lopCtrl.text.trim()
                                              : (existingClasses.isNotEmpty
                                                  ? existingClasses.first
                                                  : ''),
                                          mon: monCtrl.text.trim().isNotEmpty
                                              ? monCtrl.text.trim()
                                              : (existingMons.isNotEmpty
                                                  ? existingMons.first
                                                  : ''),
                                          phanMon: '',
                                          khoi: RegExp(r'^\d+')
                                                  .firstMatch(lopCtrl.text.trim())
                                                  ?.group(0) ??
                                              '',
                                          ppctRaw: ppctCtrl.text.trim(),
                                          tenBai: tenBaiCtrl.text.trim(),
                                          ghiChu: ghiChuCtrl.text.trim(),
                                          trangThai: trangThai,
                                          isCustomDraft: true,
                                        )
                                      : lesson.copyWith(
                                          ppctRaw: ppctCtrl.text.trim(),
                                          tenBai: tenBaiCtrl.text.trim(),
                                          ghiChu: ghiChuCtrl.text.trim(),
                                          trangThai: trangThai,
                                        );

                                  if (isNewLesson &&
                                      widget.onSaveCustomLessons != null) {
                                    await widget.onSaveCustomLessons!(
                                        [updatedLesson]);
                                  } else {
                                    await widget.onSaveLocalEdit(
                                      lesson.uniqueKey,
                                      LocalLbgEdit(
                                        ppctRaw: ppctCtrl.text.trim(),
                                        tenBai: tenBaiCtrl.text.trim(),
                                        ghiChu: ghiChuCtrl.text.trim(),
                                        trangThai: trangThai,
                                        updatedAt: stamp,
                                      ),
                                    );
                                  }

                                  // Thử đẩy trực tiếp lên vnEdu nếu đang có kết nối
                                  if (widget.onBridgeCall != null) {
                                    try {
                                      final saveRes = await widget.onBridgeCall!(
                                        'MOBILE_LBG_SAVE_WEEK',
                                        {
                                          'tuan': _weekNum(updatedLesson.weekKey),
                                          'lessons': [updatedLesson.toCustomJson()],
                                        },
                                      );
                                      if (saveRes['ok'] == true) {
                                        await AutoActivityLogService.log(
                                          category: 'lbg',
                                          title:
                                              'Lưu sửa LBG Tuần ${_weekNum(updatedLesson.weekKey)} lên vnEdu',
                                          detail:
                                              '${updatedLesson.lop} • ${updatedLesson.mon} (PPCT ${updatedLesson.ppctRaw})',
                                        );
                                        _snack(
                                          (saveRes['msg'] ??
                                                  'Đã lưu trực tiếp lên vnEdu!')
                                              .toString(),
                                        );
                                      } else if (saveRes['needWebSave'] == true) {
                                        final warnMsg = (saveRes['msg'] ??
                                                saveRes['error'] ??
                                                'Đã lưu trên máy. Bạn cần mở web vnEdu để xác nhận lưu (hoặc tuần đã được duyệt).')
                                            .toString();
                                        await AutoActivityLogService.log(
                                          category: 'lbg',
                                          title:
                                              'Cần xác nhận lưu LBG Tuần ${_weekNum(updatedLesson.weekKey)} trên web',
                                          detail:
                                              '${updatedLesson.lop} • ${updatedLesson.mon}: $warnMsg',
                                          status: 'warning',
                                        );
                                        _snack(warnMsg);
                                      } else {
                                        final errMsg = (saveRes['error'] ??
                                                saveRes['msg'] ??
                                                'Không đẩy được lên vnEdu (tuần đã duyệt hoặc lỗi phiên đăng nhập)')
                                            .toString();
                                        await AutoActivityLogService.log(
                                          category: 'error',
                                          title:
                                              'Lỗi lưu sửa LBG Tuần ${_weekNum(updatedLesson.weekKey)}',
                                          detail:
                                              '${updatedLesson.lop} • ${updatedLesson.mon} (PPCT ${updatedLesson.ppctRaw}): $errMsg',
                                          status: 'error',
                                        );
                                        _snack('⚠️ Đã lưu tạm trên máy nhưng vnEdu từ chối: $errMsg');
                                      }
                                    } catch (e, st) {
                                      await AutoActivityLogService.logError(
                                        'Lưu sửa LBG Tuần ${_weekNum(updatedLesson.weekKey)}',
                                        e,
                                        st,
                                      );
                                      _snack('⚠️ Lỗi khi đẩy LBG lên vnEdu: $e');
                                    }
                                  }

                                  if (ctx.mounted) Navigator.pop(ctx);
                                },
                          icon: pushing
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.save_rounded),
                          label: const Text('Lưu thay đổi'),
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
    ppctCtrlHelper.dispose();
  }

  // ==================== TẠO LBG TUẦN MỚI (THEO TUẦN CŨ / TKB VNEDU) ====================
  Future<void> _openCreateWeekSheet({int? initialTargetWeek}) async {
    final weeks = _availableWeeks;
    final defaultSourceWeek = weeks.isNotEmpty ? weeks.last : '';
    final defaultSourceNum = _weekNum(defaultSourceWeek);
    int targetWeekNum = (initialTargetWeek != null && initialTargetWeek > 0)
        ? initialTargetWeek
        : (defaultSourceNum > 0 ? defaultSourceNum + 1 : 1);
    String sourceWeekKey = defaultSourceWeek;
    bool autoIncrementPpct = true;
    bool skipNghi = true;
    int mode = 0; // 0 = Theo tuần cũ, 1 = Tự động theo TKB vnEdu
    bool loadingWeeks = false;
    bool loadingPpct = false;
    bool submitting = false;
    bool initialAutoLookupStarted = false;
    int batchLookupSeq = 0;
    List<Map<String, dynamic>> vnEduWeeks = List<Map<String, dynamic>>.from(_officialWeeks);

    List<LessonEntry> previewLessons = sourceWeekKey.isNotEmpty
        ? buildNextWeekLessonsFromOld(
            allLessons: widget.data.lessons,
            sourceWeekLessons: widget.data.lessons
                .where((l) => l.weekKey == sourceWeekKey)
                .toList(),
            targetWeekNum: targetWeekNum,
            autoIncrementPpct: autoIncrementPpct,
            skipNghi: skipNghi,
          )
        : [];

    Map<String, dynamic>? findVnEduWeek(int wNum) {
      for (final w in vnEduWeeks) {
        if ((w['tuan'] as num?)?.toInt() == wNum) return w;
      }
      return null;
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final cs = Theme.of(ctx).colorScheme;

          void rebuildPreview() {
            if (sourceWeekKey.isEmpty) {
              previewLessons = [];
              return;
            }
            final wMeta = findVnEduWeek(targetWeekNum);
            previewLessons = buildNextWeekLessonsFromOld(
              allLessons: widget.data.lessons,
              sourceWeekLessons: widget.data.lessons
                  .where((l) => l.weekKey == sourceWeekKey)
                  .toList(),
              targetWeekNum: targetWeekNum,
              autoIncrementPpct: autoIncrementPpct,
              skipNghi: skipNghi,
              targetTuNgay: wMeta?['tu_ngay']?.toString(),
            );
          }

          Future<void> fetchVnEduWeeksIfNeeded() async {
            if (vnEduWeeks.isNotEmpty || widget.onBridgeCall == null) return;
            setModalState(() => loadingWeeks = true);
            final res = await widget.onBridgeCall!('MOBILE_LBG_GET_WEEKS', {});
            if (!ctx.mounted) return;
            setModalState(() {
              loadingWeeks = false;
              if (res['ok'] == true && res['weeks'] is List) {
                vnEduWeeks = (res['weeks'] as List)
                    .whereType<Map>()
                    .map((e) => Map<String, dynamic>.from(e))
                    .toList();
              }
            });
          }

          Future<void> lookupAllTitlesFromVnEdu({bool silent = false}) async {
            if (widget.onBridgeCall == null || previewLessons.isEmpty) return;
            final seq = ++batchLookupSeq;
            if (ctx.mounted) setModalState(() => loadingPpct = true);
            final items = <Map<String, dynamic>>[];
            for (int i = 0; i < previewLessons.length; i++) {
              final l = previewLessons[i];
              if (l.ppctRaw.trim().isEmpty || l.ppctRaw.trim() == '0') continue;
              items.add({
                'key': '$i',
                'lop': l.lop,
                'mon': l.mon,
                'phanMon': l.phanMon,
                'khoi': l.khoi,
                'tiet': l.ppctRaw,
              });
            }
            if (items.isEmpty) {
              if (ctx.mounted && seq == batchLookupSeq) {
                setModalState(() => loadingPpct = false);
              }
              return;
            }
            final res = await widget.onBridgeCall!(
              'MOBILE_LBG_LOOKUP_PPCT_BATCH',
              {'tuan': targetWeekNum, 'items': items},
            );
            if (!ctx.mounted || seq != batchLookupSeq) return;
            int filled = 0;
            if (res['ok'] == true && res['results'] is Map) {
              final map = Map<String, dynamic>.from(res['results'] as Map);
              for (int i = 0; i < previewLessons.length; i++) {
                final tb = (map['$i'] ?? '').toString().trim();
                if (tb.isNotEmpty) {
                  previewLessons[i] = previewLessons[i].copyWith(tenBai: tb);
                  filled++;
                }
              }
            }
            setModalState(() => loadingPpct = false);
            if (!silent) {
              _snack(
                filled > 0
                    ? 'Đã tự động điền $filled/${previewLessons.length} tên bài từ vnEdu!'
                    : 'Chưa kéo được tên bài mới (hãy kiểm tra kết nối phiên vnEdu).',
                isError: filled == 0,
              );
            }
          }

          if (!initialAutoLookupStarted &&
              mode == 0 &&
              widget.onBridgeCall != null &&
              previewLessons.any((l) => l.tenBai.trim().isEmpty && l.ppctRaw.trim().isNotEmpty)) {
            initialAutoLookupStarted = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (ctx.mounted) lookupAllTitlesFromVnEdu(silent: true);
            });
          }

          Future<void> editPreviewItem(int index) async {
            final cur = previewLessons[index];
            final ppctC = TextEditingController(text: cur.ppctRaw);
            final baiC = TextEditingController(text: cur.tenBai);
            final gcC = TextEditingController(text: cur.ghiChu);
            int st = cur.trangThai;
            bool itemLookingUp = false;
            Timer? itemDebounce;
            int itemSeq = 0;
            await showDialog(
              context: ctx,
              builder: (dCtx) => StatefulBuilder(
                builder: (dCtx, setDState) {
                  Future<void> lookupItemPpct() async {
                    if (widget.onBridgeCall == null) return;
                    final tiet = ppctC.text.trim();
                    if (tiet.isEmpty) return;
                    final seq = ++itemSeq;
                    if (dCtx.mounted) setDState(() => itemLookingUp = true);
                    final res = await widget.onBridgeCall!(
                      'MOBILE_LBG_LOOKUP_PPCT',
                      {
                        'tuan': targetWeekNum,
                        'lop': cur.lop,
                        'mon': cur.mon,
                        'phanMon': cur.phanMon,
                        'khoi': cur.khoi,
                        'tiet': tiet,
                      },
                    );
                    if (!dCtx.mounted || seq != itemSeq) return;
                    setDState(() => itemLookingUp = false);
                    final tb = (res['tenBai'] ?? '').toString().trim();
                    if (res['ok'] == true && tb.isNotEmpty) {
                      baiC.text = tb;
                    }
                  }

                  return AlertDialog(
                  title: Text(
                    'Thứ ${cur.thuNum} • Tiết ${cur.tietTkb} (${cur.lop})',
                    style: const TextStyle(fontSize: 15),
                  ),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: ppctC,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Tiết PPCT',
                            suffixIcon: widget.onBridgeCall == null
                                ? null
                                : (itemLookingUp
                                    ? const Padding(
                                        padding: EdgeInsets.all(12),
                                        child: SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        ),
                                      )
                                    : IconButton(
                                        tooltip: 'Tra tên bài PPCT',
                                        icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                                        onPressed: () {
                                          itemDebounce?.cancel();
                                          lookupItemPpct();
                                        },
                                      )),
                          ),
                          onChanged: (_) {
                            itemDebounce?.cancel();
                            if (widget.onBridgeCall == null) return;
                            if (ppctC.text.trim().isEmpty) return;
                            itemDebounce = Timer(
                              const Duration(milliseconds: 450),
                              lookupItemPpct,
                            );
                          },
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: baiC,
                          maxLines: 3,
                          decoration: const InputDecoration(labelText: 'Tên bài dạy'),
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<int>(
                          value: kLbgTrangThaiLabels.containsKey(st) ? st : 0,
                          isDense: true,
                          decoration: const InputDecoration(labelText: 'Trạng thái'),
                          items: kLbgTrangThaiLabels.entries
                              .map((e) => DropdownMenuItem(
                                    value: e.key,
                                    child: Text(e.value),
                                  ))
                              .toList(),
                          onChanged: (v) => setDState(() => st = v ?? 0),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: gcC,
                          decoration: const InputDecoration(labelText: 'Ghi chú'),
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dCtx),
                      child: const Text('Hủy'),
                    ),
                    FilledButton(
                      onPressed: () {
                        setModalState(() {
                          previewLessons[index] = cur.copyWith(
                            ppctRaw: ppctC.text.trim(),
                            tenBai: baiC.text.trim(),
                            ghiChu: gcC.text.trim(),
                            trangThai: st,
                          );
                        });
                        Navigator.pop(dCtx);
                      },
                      child: const Text('Cập nhật'),
                    ),
                  ],
                );
                },
              ),
            );
            itemDebounce?.cancel();
          }

          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.88,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF64748B)
                                : Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Tạo Lịch báo giảng tuần mới',
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SegmentedButton<int>(
                        segments: const [
                          ButtonSegment(
                            value: 0,
                            icon: Icon(Icons.content_copy_rounded, size: 16),
                            label: Text('Theo tuần cũ'),
                          ),
                          ButtonSegment(
                            value: 1,
                            icon: Icon(Icons.auto_awesome_rounded, size: 16),
                            label: Text('Theo TKB vnEdu'),
                          ),
                        ],
                        selected: {mode},
                        onSelectionChanged: (s) {
                          setModalState(() => mode = s.first);
                          if (mode == 1) fetchVnEduWeeksIfNeeded();
                        },
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: mode == 0
                      ? ListView(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: DropdownButtonFormField<String>(
                                    value: weeks.contains(sourceWeekKey)
                                        ? sourceWeekKey
                                        : null,
                                    isDense: true,
                                    isExpanded: true,
                                    decoration: const InputDecoration(
                                      labelText: 'Dựa theo tuần cũ',
                                    ),
                                    items: weeks
                                        .map((w) => DropdownMenuItem(
                                              value: w,
                                              child: Text('Tuần ${_weekNum(w)}'),
                                            ))
                                        .toList(),
                                    onChanged: (v) {
                                      if (v == null) return;
                                      setModalState(() {
                                        sourceWeekKey = v;
                                        targetWeekNum = _weekNum(v) + 1;
                                        rebuildPreview();
                                      });
                                      lookupAllTitlesFromVnEdu(silent: true);
                                    },
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: DropdownButtonFormField<int>(
                                    value: targetWeekNum.clamp(1, 40),
                                    isDense: true,
                                    isExpanded: true,
                                    decoration: const InputDecoration(
                                      labelText: 'Tạo cho tuần',
                                    ),
                                    items: List.generate(38, (i) => i + 1)
                                        .map((n) => DropdownMenuItem(
                                              value: n,
                                              child: Text('Tuần $n'),
                                            ))
                                        .toList(),
                                    onChanged: (v) {
                                      if (v == null) return;
                                      setModalState(() {
                                        targetWeekNum = v;
                                        rebuildPreview();
                                      });
                                      lookupAllTitlesFromVnEdu(silent: true);
                                    },
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                FilterChip(
                                  label: const Text('Tự tăng tiết PPCT'),
                                  selected: autoIncrementPpct,
                                  onSelected: (v) {
                                    setModalState(() {
                                      autoIncrementPpct = v;
                                      rebuildPreview();
                                    });
                                    if (v) lookupAllTitlesFromVnEdu(silent: true);
                                  },
                                ),
                                FilterChip(
                                  label: const Text('Bỏ tiết Nghỉ tuần cũ'),
                                  selected: skipNghi,
                                  onSelected: (v) {
                                    setModalState(() {
                                      skipNghi = v;
                                      rebuildPreview();
                                    });
                                    lookupAllTitlesFromVnEdu(silent: true);
                                  },
                                ),
                                if (widget.onBridgeCall != null)
                                  ActionChip(
                                    avatar: loadingPpct
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2),
                                          )
                                        : const Icon(
                                            Icons.auto_fix_high_rounded,
                                            size: 16),
                                    label: const Text('Tự lấy tên bài vnEdu'),
                                    onPressed: loadingPpct
                                        ? null
                                        : lookupAllTitlesFromVnEdu,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Text(
                                  'Xem trước Tuần $targetWeekNum (${previewLessons.length} tiết)',
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  'Bấm tiết để sửa',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            if (previewLessons.isEmpty)
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: cs.surfaceContainerHighest
                                      .withValues(alpha: 0.4),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Text(
                                  'Chưa có tiết nào ở tuần nguồn. Hãy đồng bộ LBG trước.',
                                  textAlign: TextAlign.center,
                                ),
                              )
                            else
                              ...List.generate(previewLessons.length, (idx) {
                                final l = previewLessons[idx];
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 6),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    side: BorderSide(
                                      color: isDark
                                          ? const Color(0xFF334155)
                                          : const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                  child: ListTile(
                                    dense: true,
                                    onTap: () => editPreviewItem(idx),
                                    title: Text(
                                      'Thứ ${l.thuNum} (${l.buoiLabel} T${l.tietTkb}) • ${l.lop} — ${l.mon}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                    subtitle: Text(
                                      'PPCT: ${l.ppctRaw.isNotEmpty ? l.ppctRaw : "?"} • ${l.tenBai.isNotEmpty ? l.tenBai : "(Bấm Tra tên bài hoặc tự nhập)"}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    trailing: IconButton(
                                      tooltip: 'Xóa tiết này',
                                      icon: const Icon(
                                        Icons.remove_circle_outline_rounded,
                                        size: 19,
                                        color: Colors.redAccent,
                                      ),
                                      onPressed: () {
                                        setModalState(() {
                                          previewLessons.removeAt(idx);
                                        });
                                      },
                                    ),
                                  ),
                                );
                              }),
                          ],
                        )
                      : ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: cs.primaryContainer
                                    .withValues(alpha: isDark ? 0.25 : 0.45),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Text(
                                'Tạo trực tiếp trên máy chủ vnEdu dựa theo Thời khóa biểu phân công hiện tại của trường (genLichBaoGiangTuan).',
                                style: TextStyle(fontSize: 13, height: 1.4),
                              ),
                            ),
                            const SizedBox(height: 14),
                            if (loadingWeeks)
                              const Center(
                                child: Padding(
                                  padding: EdgeInsets.all(16),
                                  child: CircularProgressIndicator(),
                                ),
                              )
                            else
                              Builder(
                                builder: (_) {
                                  final byNum = <int, String>{};
                                  for (final w in vnEduWeeks) {
                                    final n = (w['tuan'] as num?)?.toInt() ?? 0;
                                    if (n <= 0) continue;
                                    final range = (w['tu_ngay'] ?? '').toString().isNotEmpty
                                        ? ' (${w['tu_ngay']} - ${w['den_ngay']})'
                                        : '';
                                    byNum.putIfAbsent(n, () => 'Tuần $n$range');
                                  }
                                  for (int n = 1; n <= 38; n++) {
                                    byNum.putIfAbsent(n, () => 'Tuần $n');
                                  }
                                  final sortedNums = byNum.keys.toList()..sort();
                                  final safeVal = sortedNums.isEmpty
                                      ? 1
                                      : (byNum.containsKey(targetWeekNum)
                                          ? targetWeekNum
                                          : sortedNums.first);
                                  return DropdownButtonFormField<int>(
                                    value: safeVal,
                                    isExpanded: true,
                                    decoration: const InputDecoration(
                                      labelText: 'Chọn tuần cần tạo trên vnEdu',
                                    ),
                                    items: sortedNums
                                        .map((n) => DropdownMenuItem(
                                              value: n,
                                              child: Text(byNum[n]!),
                                            ))
                                        .toList(),
                                    onChanged: (v) {
                                      if (v != null) {
                                        setModalState(() => targetWeekNum = v);
                                      }
                                    },
                                  );
                                },
                              ),

                          ],
                        ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: mode == 0
                      ? Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: (submitting || previewLessons.isEmpty)
                                    ? null
                                    : () async {
                                        if (widget.onSaveCustomLessons != null) {
                                          await widget.onSaveCustomLessons!(
                                            previewLessons,
                                            replaceWeekKey: '$targetWeekNum',
                                          );
                                        }
                                        await AutoActivityLogService.log(
                                          category: 'lbg',
                                          title:
                                              'Tạo nháp LBG Tuần $targetWeekNum từ Tuần ${_weekNum(sourceWeekKey)}',
                                          detail:
                                              'Đã tạo ${previewLessons.length} tiết trên máy.',
                                        );
                                        if (ctx.mounted) Navigator.pop(ctx);
                                        _selectWeekByNum(targetWeekNum);
                                        AppSharedDataStore.instance.markDirty(SharedDataDomain.lbg);
                                        _snack(
                                            'Đã lưu LBG Tuần $targetWeekNum (${previewLessons.length} tiết) vào app!');
                                      },
                                child: const Text('Lưu trên app'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: FilledButton.icon(
                                onPressed: (submitting || previewLessons.isEmpty)
                                    ? null
                                    : () async {
                                        if (previewLessons.isEmpty) {
                                          _snack('Không thể tạo tuần có 0 tiết dạy.', isError: true);
                                          return;
                                        }
                                        final alreadyHasWeek = _availableWeeks.any((w) => _weekNum(w) == targetWeekNum);
                                        if (alreadyHasWeek) {
                                          _snack('Tuần $targetWeekNum đã có dữ liệu LBG, không tạo trùng.', isError: true);
                                          return;
                                        }
                                        final wMeta = findVnEduWeek(targetWeekNum);
                                        final rawTu = (wMeta?['tu_ngay'] ?? '').toString();
                                        final rawDen = (wMeta?['den_ngay'] ?? '').toString();
                                        final normTu = InputSanitizer.normalizeCalendarDate(rawTu) ?? rawTu;
                                        final normDen = InputSanitizer.normalizeCalendarDate(rawDen) ?? rawDen;
                                        if (normTu.isNotEmpty && normDen.isNotEmpty) {
                                          final rng = InputSanitizer.validateCalendarDateRange(normTu, normDen);
                                          if (!rng.ok) {
                                            _snack(rng.error ?? 'Khoảng ngày tuần không hợp lệ.', isError: true);
                                            return;
                                          }
                                        }
                                        final genPayload = <String, dynamic>{
                                          'tuan': targetWeekNum,
                                          'tu_ngay': normTu,
                                          'den_ngay': normDen,
                                        };
                                        if (SharedSyncHubService.instance.isActionInFlight('MOBILE_LBG_GEN_WEEK', genPayload)) {
                                          _snack('Đang xử lý tạo Tuần $targetWeekNum, vui lòng chờ...');
                                          return;
                                        }
                                        setModalState(() => submitting = true);
                                        try {
                                          if (widget.onSaveCustomLessons != null) {
                                            await widget.onSaveCustomLessons!(
                                              previewLessons,
                                              replaceWeekKey: '$targetWeekNum',
                                            );
                                          }
                                          String statusMsg =
                                              'Đã lưu Tuần $targetWeekNum trên app!';
                                          String logStatus = 'success';
                                          if (widget.onBridgeCall != null) {
                                            final genRes = await widget.onBridgeCall!(
                                              'MOBILE_LBG_GEN_WEEK',
                                              genPayload,
                                            ).timeout(const Duration(seconds: 30));
                                            if (genRes['ok'] != true &&
                                                (genRes['error'] ?? '').toString().trim().isNotEmpty) {
                                              _snack('[MOBILE_LBG_GEN_WEEK] ${genRes['error']}', isError: true);
                                            }
                                            final saveRes = await widget.onBridgeCall!(
                                              'MOBILE_LBG_SAVE_WEEK',
                                              {
                                                'tuan': targetWeekNum,
                                                'lessons': previewLessons
                                                    .map((e) => e.toCustomJson())
                                                    .toList(),
                                              },
                                            ).timeout(const Duration(seconds: 30));
                                            if (saveRes['ok'] == true) {
                                              statusMsg =
                                                  'Đã tạo & lưu LBG Tuần $targetWeekNum lên vnEdu!';
                                              await widget.onSyncLbgFromWeb();
                                            } else {
                                              logStatus = 'warning';
                                              final err = (saveRes['error'] ?? saveRes['msg'] ?? '').toString().trim();
                                              statusMsg = err.isNotEmpty
                                                  ? '[MOBILE_LBG_SAVE_WEEK] $err'
                                                  : 'Đã tạo khung Tuần $targetWeekNum trên vnEdu & lưu chi tiết trên app.';
                                            }
                                          }
                                          await AutoActivityLogService.log(
                                            category: 'lbg',
                                            title:
                                                'Tạo LBG Tuần $targetWeekNum dựa theo Tuần ${_weekNum(sourceWeekKey)}',
                                            detail:
                                                '${previewLessons.length} tiết • $statusMsg',
                                            status: logStatus,
                                          );
                                          if (ctx.mounted) Navigator.pop(ctx);
                                          _selectWeekByNum(targetWeekNum);
                                          _snack(statusMsg, isError: logStatus != 'success');
                                        } catch (e) {
                                          _snack('[MOBILE_LBG_SAVE_WEEK] Lỗi tạo tuần: $e', isError: true);
                                        } finally {
                                          if (ctx.mounted) setModalState(() => submitting = false);
                                        }
                                      },
                                icon: submitting
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(Icons.cloud_upload_rounded),
                                label: const Text('Tạo & đẩy lên vnEdu'),
                              ),
                            ),
                          ],
                        )
                      : SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: submitting || widget.onBridgeCall == null
                                ? null
                                : () async {
                                    final alreadyHasWeek = _availableWeeks.any((w) => _weekNum(w) == targetWeekNum);
                                    if (alreadyHasWeek) {
                                      _snack('Tuần $targetWeekNum đã tồn tại trong LBG, không tạo trùng.', isError: true);
                                      return;
                                    }
                                    final wMeta = findVnEduWeek(targetWeekNum);
                                    final rawTu = (wMeta?['tu_ngay'] ?? '').toString();
                                    final rawDen = (wMeta?['den_ngay'] ?? '').toString();
                                    final normTu = InputSanitizer.normalizeCalendarDate(rawTu) ?? rawTu;
                                    final normDen = InputSanitizer.normalizeCalendarDate(rawDen) ?? rawDen;
                                    setModalState(() => submitting = true);
                                    try {
                                      final res = await widget.onBridgeCall!(
                                        'MOBILE_LBG_GEN_WEEK',
                                        {
                                          'tuan': targetWeekNum,
                                          'tu_ngay': normTu,
                                          'den_ngay': normDen,
                                        },
                                      ).timeout(const Duration(seconds: 30));
                                      if (res['ok'] == true) {
                                        await AutoActivityLogService.log(
                                          category: 'lbg',
                                          title:
                                              'Tạo LBG Tuần $targetWeekNum theo TKB vnEdu',
                                          detail: (res['msg'] ?? '').toString(),
                                        );
                                        if (ctx.mounted) Navigator.pop(ctx);
                                        _snack((res['msg'] ??
                                                'Đã tạo LBG Tuần $targetWeekNum thành công!')
                                            .toString());
                                        await widget.onSyncLbgFromWeb();
                                        _selectWeekByNum(targetWeekNum);
                                      } else {
                                        _snack(
                                          '[MOBILE_LBG_GEN_WEEK] ${(res['error'] ?? 'Không tạo được LBG tuần trên vnEdu.').toString()}',
                                          isError: true,
                                        );
                                      }
                                    } catch (e) {
                                      _snack('[MOBILE_LBG_GEN_WEEK] Lỗi tạo tuần: $e', isError: true);
                                    } finally {
                                      if (ctx.mounted) setModalState(() => submitting = false);
                                    }
                                  },
                            icon: submitting
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.auto_awesome_rounded),
                            label: Text('Tạo LBG Tuần $targetWeekNum trên vnEdu'),
                          ),
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ==================== XÓA LBG TUẦN HIỆN TẠI ====================
  Future<void> _confirmDeleteCurrentWeek() async {
    final wk = _weekNum(_selectedWeek);
    if (wk <= 0) {
      _snack('Hãy chọn một tuần cụ thể trước khi xóa.', isError: true);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Xóa LBG Tuần $wk?'),
        content: Text(
          'Toàn bộ lịch báo giảng Tuần $wk của bạn trên vnEdu sẽ bị xóa (có thể khôi phục lại trong mục Khôi phục).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            child: const Text('Xóa tuần này'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _busy = true);
    if (widget.onDeleteCustomWeek != null) {
      await widget.onDeleteCustomWeek!(_selectedWeek);
    }
    if (widget.onBridgeCall != null) {
      final res = await widget.onBridgeCall!(
        'MOBILE_LBG_DELETE_WEEK',
        {'tuan': wk},
      );
      if (res['ok'] == true) {
        await AutoActivityLogService.log(
          category: 'lbg',
          title: 'Xóa LBG Tuần $wk trên vnEdu',
          detail: (res['msg'] ?? '').toString(),
          status: 'warning',
        );
        _snack((res['msg'] ?? 'Đã xóa LBG Tuần $wk.').toString());
        await widget.onSyncLbgFromWeb();
      } else {
        _snack(
          (res['error'] ?? 'Không xóa được LBG trên vnEdu.').toString(),
          isError: true,
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  // ==================== LỊCH SỬ XÓA & KHÔI PHỤC LBG ====================
  Future<void> _openRestoreLogSheet() async {
    if (widget.onBridgeCall == null) {
      _snack('Cần kết nối phiên đăng nhập vnEdu để xem lịch sử xóa.', isError: true);
      return;
    }
    int filterTuan = _weekNum(_selectedWeek);
    bool loading = true;
    bool restoring = false;
    List<Map<String, dynamic>> items = [];
    final selectedIdx = <int>{};

    Future<void> loadLog(StateSetter setModalState) async {
      setModalState(() => loading = true);
      final res = await widget.onBridgeCall!(
        'MOBILE_LBG_GET_LOG',
        {'tuan': filterTuan},
      );
      if (!mounted) return;
      setModalState(() {
        loading = false;
        selectedIdx.clear();
        if (res['ok'] == true && res['items'] is List) {
          items = (res['items'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        } else {
          items = [];
        }
      });
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        bool initialized = false;
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            if (!initialized) {
              initialized = true;
              Future.microtask(() => loadLog(setModalState));
            }
            return SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.82,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Khôi phục LBG đã xóa',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        DropdownButton<int>(
                          value: (filterTuan >= 0 && filterTuan <= 38) ? filterTuan : 0,
                          underline: const SizedBox.shrink(),
                          items: [
                            const DropdownMenuItem(
                              value: 0,
                              child: Text('Tất cả tuần'),
                            ),
                            ...List.generate(38, (i) => i + 1).map(
                              (n) => DropdownMenuItem(
                                value: n,
                                child: Text('Tuần $n'),
                              ),
                            ),
                          ],
                          onChanged: (v) {
                            filterTuan = v ?? 0;
                            loadLog(setModalState);
                          },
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
                    child: loading
                        ? const Center(child: CircularProgressIndicator())
                        : items.isEmpty
                            ? const Center(
                                child: Text('Không có tiết LBG nào bị xóa.'),
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.all(10),
                                itemCount: items.length,
                                itemBuilder: (_, i) {
                                  final it = items[i];
                                  final checked = selectedIdx.contains(i);
                                  return CheckboxListTile(
                                    value: checked,
                                    dense: true,
                                    controlAffinity:
                                        ListTileControlAffinity.leading,
                                    onChanged: (v) {
                                      setModalState(() {
                                        if (v == true) {
                                          selectedIdx.add(i);
                                        } else {
                                          selectedIdx.remove(i);
                                        }
                                      });
                                    },
                                    title: Text(
                                      'T${it['tuan'] ?? ''} • Thứ ${it['thu'] ?? ''} (Tiết ${it['tiet'] ?? ''}) • ${it['ten_lop'] ?? ''} — ${it['ten_mon'] ?? ''}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                    subtitle: Text(
                                      'PPCT ${it['tiet_ppct'] ?? ''} • ${it['ten_bai_day'] ?? ''}\nXóa lúc: ${it['delete_date_str'] ?? ''}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                  );
                                },
                              ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                    child: Row(
                      children: [
                        TextButton(
                          onPressed: items.isEmpty
                              ? null
                              : () {
                                  setModalState(() {
                                    if (selectedIdx.length == items.length) {
                                      selectedIdx.clear();
                                    } else {
                                      selectedIdx.addAll(
                                        List.generate(items.length, (i) => i),
                                      );
                                    }
                                  });
                                },
                          child: Text(
                            selectedIdx.length == items.length && items.isNotEmpty
                                ? 'Bỏ chọn tất cả'
                                : 'Chọn tất cả',
                          ),
                        ),
                        const Spacer(),
                        FilledButton.icon(
                          onPressed: (restoring || selectedIdx.isEmpty)
                              ? null
                              : () async {
                                  setModalState(() => restoring = true);
                                  final chosen = selectedIdx
                                      .map((idx) => items[idx])
                                      .toList();
                                  final res = await widget.onBridgeCall!(
                                    'MOBILE_LBG_RESTORE_LOG',
                                    {'items': chosen},
                                  );
                                  if (res['ok'] == true) {
                                    await AutoActivityLogService.log(
                                      category: 'lbg',
                                      title:
                                          'Khôi phục ${chosen.length} tiết LBG',
                                      detail: (res['msg'] ?? '').toString(),
                                    );
                                    if (ctx.mounted) Navigator.pop(ctx);
                                    _snack((res['msg'] ??
                                            'Khôi phục thành công!')
                                        .toString());
                                    await widget.onSyncLbgFromWeb();
                                  } else {
                                    setModalState(() => restoring = false);
                                    _snack(
                                      (res['error'] ??
                                              'Không khôi phục được.')
                                          .toString(),
                                      isError: true,
                                    );
                                  }
                                },
                          icon: restoring
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.restore_rounded),
                          label: Text('Khôi phục (${selectedIdx.length})'),
                        ),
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

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lessonWeeks = _availableWeeks;
    final weeks = _selectableWeeks;

    final classes = widget.data.lessons
        .map((l) => l.lop)
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final subjects = widget.data.lessons
        .map((l) => l.mon)
        .where((m) => m.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final currentWeekValue =
        (_selectedWeek == 'ALL' || weeks.contains(_selectedWeek))
            ? _selectedWeek
            : (lessonWeeks.isNotEmpty
                ? lessonWeeks.last
                : (weeks.isNotEmpty ? weeks.first : 'ALL'));

    final query = _searchCtrl.text.trim().toLowerCase();
    final currentWeekNum = _weekNum(currentWeekValue);
    final filtered = widget.data.lessons.where((l) {
      if (currentWeekValue != 'ALL' && _weekNum(l.weekKey) != currentWeekNum) {
        return false;
      }
      if (_selectedClass != 'ALL' && l.lop != _selectedClass) return false;
      if (_selectedMon != 'ALL' && l.mon != _selectedMon) return false;
      if (_onlyIssues && !l.hasPpctIssue) return false;
      if (query.isNotEmpty) {
        final hay = '${l.tenBai} ${l.ghiChu} ${l.mon} ${l.lop} ${l.ppctRaw}'
            .toLowerCase();
        if (!hay.contains(query)) return false;
      }
      return true;
    }).toList()
      ..sort((a, b) {
        final wa = _weekNum(a.weekKey);
        final wb = _weekNum(b.weekKey);
        if (wa != wb) return wa.compareTo(wb);
        if (a.thuNum != b.thuNum) return a.thuNum.compareTo(b.thuNum);
        if (a.buoi != b.buoi) return a.buoi.compareTo(b.buoi);
        final ta = int.tryParse(a.tietTkb.replaceAll(RegExp(r'\D'), '')) ?? 0;
        final tb = int.tryParse(b.tietTkb.replaceAll(RegExp(r'\D'), '')) ?? 0;
        return ta.compareTo(tb);
      });

    final weekIdx = weeks.indexOf(currentWeekValue);
    final canPrevWeek = currentWeekValue != 'ALL' && weekIdx > 0;
    final canNextWeek =
        currentWeekValue != 'ALL' && weekIdx >= 0 && weekIdx < weeks.length - 1;

    return Column(
      children: [
        // Thanh chọn tuần, lớp & thao tác nhanh gọn
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          color: cs.surface,
          child: Column(
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 34,
                    height: 38,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      tooltip: 'Tuần trước',
                      onPressed: canPrevWeek ? () => _stepWeek(-1) : null,
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: DropdownButtonFormField<String>(
                      value: currentWeekValue,
                      isDense: true,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Tuần',
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                      items: [
                        const DropdownMenuItem(
                            value: 'ALL', child: Text('Tất cả tuần')),
                        ...weeks.map(
                          (w) {
                            final hasData = _weekHasLessons(w);
                            return DropdownMenuItem(
                              value: w,
                              child: Text(
                                hasData
                                    ? 'Tuần ${_weekNum(w)}'
                                    : 'Tuần ${_weekNum(w)} (Chưa tạo)',
                                style: hasData
                                    ? null
                                    : TextStyle(
                                        color: cs.onSurfaceVariant,
                                      ),
                              ),
                            );
                          },
                        ),
                      ],
                      onChanged: (v) =>
                          setState(() => _selectedWeek = v ?? 'ALL'),
                    ),
                  ),
                  SizedBox(
                    width: 34,
                    height: 38,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      tooltip: 'Tuần sau',
                      onPressed: canNextWeek ? () => _stepWeek(1) : null,
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      value: _selectedClass == 'ALL' ||
                              classes.contains(_selectedClass)
                          ? _selectedClass
                          : 'ALL',
                      isDense: true,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Lớp',
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                      items: [
                        const DropdownMenuItem(
                            value: 'ALL', child: Text('Tất cả')),
                        ...classes.map(
                          (c) => DropdownMenuItem(value: c, child: Text(c)),
                        ),
                      ],
                      onChanged: (v) =>
                          setState(() => _selectedClass = v ?? 'ALL'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filledTonal(
                    tooltip: 'Đồng bộ nhanh Lịch báo giảng',
                    style: IconButton.styleFrom(
                      backgroundColor: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFF059669).withValues(alpha: 0.25)
                          : const Color(0xFFD1FAE5),
                      foregroundColor: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFF34D399)
                          : const Color(0xFF059669),
                    ),
                    onPressed: _busy ? null : widget.onSyncLbgFromWeb,
                    icon: const Icon(Icons.bolt_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Thanh nút chức năng cần thiết, gọn đẹp
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    FilledButton.icon(
                      onPressed: _busy ? null : _openCreateWeekSheet,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        visualDensity: VisualDensity.compact,
                        textStyle: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      icon: const Icon(Icons.add_circle_outline_rounded,
                          size: 16),
                      label: const Text('Tạo tuần mới'),
                    ),
                    if (widget.onOpenLbgExport != null) ...[
                      const SizedBox(width: 6),
                      FilledButton.icon(
                        onPressed: _busy ? null : widget.onOpenLbgExport,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFF37021),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          visualDensity: VisualDensity.compact,
                          textStyle: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                        icon: const Icon(Icons.draw_rounded, size: 16),
                        label: const Text('Xuất & Ký số LBG'),
                      ),
                    ],
                    const SizedBox(width: 6),
                    FilledButton.tonalIcon(
                      onPressed: _busy || currentWeekValue == 'ALL'
                          ? null
                          : () => _openEditLessonSheet(
                                LessonEntry(
                                  weekKey: currentWeekValue,
                                  weekLabel: 'Tuần ${_weekNum(currentWeekValue)}',
                                  thu: 'Thứ 2',
                                  thuNum: 2,
                                  ngay: '',
                                  ngayFull: '',
                                  buoi: '1',
                                  tietTkb: '1',
                                  lop: _selectedClass != 'ALL'
                                      ? _selectedClass
                                      : (classes.isNotEmpty ? classes.first : ''),
                                  mon: subjects.isNotEmpty ? subjects.first : '',
                                  phanMon: '',
                                  khoi: '',
                                  ppctRaw: '',
                                  tenBai: '',
                                  ghiChu: '',
                                  isCustomDraft: true,
                                ),
                                isNewLesson: true,
                              ),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        visualDensity: VisualDensity.compact,
                        textStyle: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Thêm tiết'),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _openRestoreLogSheet,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        visualDensity: VisualDensity.compact,
                        textStyle: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      icon: const Icon(Icons.restore_rounded, size: 16),
                      label: const Text('Khôi phục'),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      onPressed: _busy || currentWeekValue == 'ALL'
                          ? null
                          : _confirmDeleteCurrentWeek,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        visualDensity: VisualDensity.compact,
                        foregroundColor: isDark
                            ? const Color(0xFFFCA5A5)
                            : Colors.red.shade700,
                        textStyle: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                      label: const Text('Xóa tuần'),
                    ),
                    const SizedBox(width: 6),
                    FilterChip(
                      selected: _onlyIssues,
                      visualDensity: VisualDensity.compact,
                      label: Text('Lỗi PPCT (${widget.data.ppctIssueCount})'),
                      onSelected: (v) => setState(() => _onlyIssues = v),
                    ),
                    const SizedBox(width: 6),
                    FilterChip(
                      selected: _showSearchBar,
                      visualDensity: VisualDensity.compact,
                      avatar: const Icon(Icons.search_rounded, size: 15),
                      label: const Text('Tìm'),
                      onSelected: (v) => setState(() {
                        _showSearchBar = v;
                        if (!v) {
                          _searchCtrl.clear();
                          _selectedMon = 'ALL';
                        }
                      }),
                    ),
                  ],
                ),
              ),
              if (_showSearchBar) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'Tìm tên bài dạy, ghi chú...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 18),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close_rounded, size: 16),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() {});
                                  },
                                )
                              : null,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: DropdownButtonFormField<String>(
                        value: _selectedMon == 'ALL' ||
                                subjects.contains(_selectedMon)
                            ? _selectedMon
                            : 'ALL',
                        isDense: true,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Môn',
                          contentPadding:
                              EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        ),
                        items: [
                          const DropdownMenuItem(
                              value: 'ALL', child: Text('Tất cả môn')),
                          ...subjects.map((m) => DropdownMenuItem(
                                value: m,
                                child: Text(m, overflow: TextOverflow.ellipsis),
                              )),
                        ],
                        onChanged: (v) =>
                            setState(() => _selectedMon = v ?? 'ALL'),
                      ),
                    ),
                  ],
                ),
              ],
              // Công tắc tự động tạo LBG cuối tuần cực gọn
              const SizedBox(height: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest
                      .withValues(alpha: isDark ? 0.35 : 0.5),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.auto_mode_rounded,
                      size: 16,
                      color: _autoCreateWeekend
                          ? cs.primary
                          : cs.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Tự tạo LBG tuần mới vào cuối tuần nếu quên',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    Switch.adaptive(
                      value: _autoCreateWeekend,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onChanged: _toggleAutoCreateWeekend,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Thẻ Tổng quan & Kiểm tra PPCT (gộp phần hữu ích nhất của Phân tích KHDH)
        if (widget.data.lbgWarningGroups.isNotEmpty ||
            widget.data.lbgMaxApprovedWeek > 0 ||
            widget.data.lbgMaxTcmWeek > 0 ||
            widget.data.lbgMissingTransferWeeks.isNotEmpty)
          Builder(
            builder: (_) {
              final errGroups = widget.data.lbgWarningGroups
                  .where((g) => g.hasIssues)
                  .toList();
              final noteGroups = widget.data.lbgWarningGroups
                  .where((g) => !g.hasIssues && g.hasNotes)
                  .toList();
              final displayGroups = _showAllProgressGroups
                  ? widget.data.lbgWarningGroups
                  : [...errGroups, ...noteGroups];
              final hasMissingTransfer =
                  widget.data.lbgMissingTransferWeeks.isNotEmpty;
              final hasAnyWarn = errGroups.isNotEmpty || hasMissingTransfer;
              final borderClr = hasAnyWarn
                  ? (isDark
                      ? const Color(0xFFF87171).withValues(alpha: 0.45)
                      : Colors.red.shade200)
                  : (isDark
                      ? const Color(0xFF34D399).withValues(alpha: 0.4)
                      : Colors.green.shade200);
              final bgClr = hasAnyWarn
                  ? (isDark
                      ? const Color(0xFFEF4444).withValues(alpha: 0.12)
                      : const Color(0xFFFEF2F2))
                  : (isDark
                      ? const Color(0xFF10B981).withValues(alpha: 0.12)
                      : const Color(0xFFECFDF5));

              return Container(
                margin: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                decoration: BoxDecoration(
                  color: bgClr,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderClr),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => setState(
                          () => _warningsExpanded = !_warningsExpanded),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        child: Row(
                          children: [
                            Icon(
                              hasAnyWarn
                                  ? Icons.warning_amber_rounded
                                  : Icons.verified_rounded,
                              size: 18,
                              color: hasAnyWarn
                                  ? (isDark
                                      ? const Color(0xFFFCA5A5)
                                      : Colors.red.shade700)
                                  : (isDark
                                      ? const Color(0xFF6EE7B7)
                                      : Colors.green.shade700),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                errGroups.isNotEmpty
                                    ? 'Kiểm tra PPCT: ${widget.data.ppctIssueCount} lỗi (${errGroups.length} môn–lớp)'
                                    : (hasMissingTransfer
                                        ? 'Chưa kết chuyển Tuần ${widget.data.lbgMissingTransferWeeks.join(', ')}'
                                        : 'Tiến độ PPCT chuẩn 0 lỗi (${widget.data.lbgWarningGroups.length} môn–lớp)'),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: hasAnyWarn
                                      ? (isDark
                                          ? const Color(0xFFFCA5A5)
                                          : Colors.red.shade800)
                                      : (isDark
                                          ? const Color(0xFF6EE7B7)
                                          : Colors.green.shade800),
                                ),
                              ),
                            ),
                            Text(
                              '${filtered.length} tiết',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              _warningsExpanded
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                              size: 20,
                              color: cs.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_warningsExpanded) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                hasMissingTransfer
                                    ? '⚠️ BGH duyệt tới Tuần ${widget.data.lbgMaxApprovedWeek} • Chưa kết chuyển: T${widget.data.lbgMissingTransferWeeks.join(', T')}'
                                    : (widget.data.lbgMaxApprovedWeek > 0
                                        ? '✅ BGH đã duyệt LBG tới Tuần ${widget.data.lbgMaxApprovedWeek}'
                                        : (widget.data.lbgMaxTcmWeek > 0
                                            ? '🟡 TCM đã duyệt tới Tuần ${widget.data.lbgMaxTcmWeek}'
                                            : 'Bấm vào từng môn–lớp để lọc nhanh')),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                minimumSize: const Size(0, 26),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () => setState(() =>
                                  _showAllProgressGroups =
                                      !_showAllProgressGroups),
                              child: Text(
                                _showAllProgressGroups
                                    ? 'Chỉ xem lỗi'
                                    : 'Xem tất cả (${widget.data.lbgWarningGroups.length})',
                                style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700),
                              ),
                            ),
                            if (errGroups.isNotEmpty)
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  minimumSize: const Size(0, 26),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: () {
                                  final buf = StringBuffer(
                                      'BÁO CÁO CẢNH BÁO NHẢY TIẾT PPCT LỊCH BÁO GIẢNG:\n');
                                  for (final g in errGroups) {
                                    buf.writeln(
                                        '• ${g.lop} — ${g.label} (${g.ppctRange}):');
                                    for (final t in g.issueTexts) {
                                      buf.writeln('   - $t');
                                    }
                                  }
                                  Clipboard.setData(
                                      ClipboardData(text: buf.toString()));
                                  _snack('Đã sao chép danh sách lỗi PPCT!');
                                },
                                icon: const Icon(Icons.copy_rounded, size: 14),
                                label: const Text('Copy',
                                    style: TextStyle(fontSize: 11.5)),
                              ),
                          ],
                        ),
                      ),
                      if (displayGroups.isNotEmpty)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 160),
                          child: ListView.separated(
                            shrinkWrap: true,
                            padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                            itemCount: displayGroups.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 5),
                            itemBuilder: (_, idx) {
                              final g = displayGroups[idx];
                              return InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () {
                                  setState(() {
                                    _selectedWeek = 'ALL';
                                    _selectedClass = g.lop;
                                    _onlyIssues = g.hasIssues;
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: cs.surface,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: g.hasIssues
                                          ? (isDark
                                              ? const Color(0xFFF87171)
                                                  .withValues(alpha: 0.4)
                                              : Colors.red.shade100)
                                          : (isDark
                                              ? const Color(0xFF334155)
                                              : const Color(0xFFE2E8F0)),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${g.lop} — ${g.label} (${g.ppctRange})',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: cs.onSurface,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            g.hasIssues
                                                ? '${g.issueTexts.length} lỗi'
                                                : (g.isNoteOnly
                                                    ? '📝 Ghi chú (${g.lessonCount} tiết)'
                                                    : '✅ ${g.lessonCount} tiết'),
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: g.hasIssues
                                                  ? (isDark
                                                      ? const Color(0xFFFCA5A5)
                                                      : Colors.red.shade700)
                                                  : (g.isNoteOnly
                                                      ? (isDark
                                                          ? const Color(0xFF7DD3FC)
                                                          : Colors.blue.shade700)
                                                      : (isDark
                                                          ? const Color(0xFF6EE7B7)
                                                          : Colors.green.shade700)),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (g.hasIssues)
                                        ...g.issueTexts.take(2).map(
                                              (t) => Padding(
                                                padding: const EdgeInsets.only(
                                                    top: 2),
                                                child: Text(
                                                  '• $t',
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    color: isDark
                                                        ? const Color(
                                                            0xFFFCA5A5)
                                                        : Colors.red.shade800,
                                                  ),
                                                ),
                                              ),
                                            ),
                                      if (g.hasNotes)
                                        ...g.noteTexts.take(2).map(
                                              (t) => Padding(
                                                padding: const EdgeInsets.only(
                                                    top: 2),
                                                child: Text(
                                                  '• $t',
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    color: isDark
                                                        ? const Color(
                                                            0xFF93C5FD)
                                                        : Colors.blue.shade800,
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
                    ],
                  ],
                ),
              );
            },
          ),

        // Thanh tổng quan trạng thái SĐB & tiết nghỉ của tuần đang xem
        if (filtered.isNotEmpty)
          Builder(
            builder: (_) {
              int cntSigned = 0;
              int cntUnsigned = 0;
              int cntHoliday = 0;
              int cntUpcoming = 0;
              for (final item in filtered) {
                switch (_lessonSignStatusKey(item)) {
                  case 'holiday':
                    cntHoliday++;
                    break;
                  case 'unsigned':
                    cntUnsigned++;
                    break;
                  case 'upcoming':
                    cntUpcoming++;
                    break;
                  default:
                    cntSigned++;
                }
              }
              Widget pill(IconData icon, String label, Color color) => Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: isDark ? 0.18 : 0.10),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: color.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 13, color: color),
                        const SizedBox(width: 4),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: color,
                          ),
                        ),
                      ],
                    ),
                  );
              return Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    pill(Icons.verified_rounded, 'Đã ký SĐB: $cntSigned',
                        isDark ? const Color(0xFF34D399) : const Color(0xFF059669)),
                    if (cntUnsigned > 0)
                      pill(Icons.pending_actions_rounded, 'Chưa ký: $cntUnsigned',
                          isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626)),
                    if (cntHoliday > 0)
                      pill(Icons.event_busy_rounded, 'Tiết nghỉ: $cntHoliday',
                          isDark ? const Color(0xFFC084FC) : const Color(0xFF7C3AED)),
                    if (cntUpcoming > 0)
                      pill(Icons.schedule_rounded, 'Chưa đến: $cntUpcoming',
                          isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
                  ],
                ),
              );
            },
          ),

        // Danh sách tiết nhóm theo Thứ & Buổi
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: (currentWeekValue != 'ALL' && !_weekHasLessons(currentWeekValue))
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.event_note_rounded,
                                size: 42,
                                color: cs.primary.withValues(alpha: 0.75),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'Tuần $currentWeekNum chưa có Lịch báo giảng',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: cs.onSurface,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Bạn có thể tạo ngay Tuần $currentWeekNum từ tuần cũ / TKB vnEdu hoặc đồng bộ lại từ vnEdu.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  FilledButton.icon(
                                    onPressed: _busy
                                        ? null
                                        : () => _openCreateWeekSheet(
                                              initialTargetWeek: currentWeekNum,
                                            ),
                                    icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                                    label: Text('Tạo LBG Tuần $currentWeekNum'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _busy ? null : widget.onSyncLbgFromWeb,
                                    icon: const Icon(Icons.sync_rounded, size: 18),
                                    label: const Text('Đồng bộ từ vnEdu'),
                                  ),
                                ],
                              ),
                            ],
                          )
                        : Text(
                            widget.data.lessons.isEmpty
                                ? 'Chưa có dữ liệu Lịch báo giảng offline.\nHãy đăng nhập vnEdu và bấm nút Đồng bộ ở góc trên.'
                                : 'Không có tiết học nào khớp bộ lọc.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: cs.onSurfaceVariant),
                          ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
                  itemCount: filtered.length,
                  itemBuilder: (ctx, i) {
                    final l = filtered[i];
                    final prev = i > 0 ? filtered[i - 1] : null;
                    final showGroupHeader = prev == null ||
                        prev.weekKey != l.weekKey ||
                        prev.thuNum != l.thuNum ||
                        prev.buoi != l.buoi;

                    final isEdited =
                        widget.data.localEdits.containsKey(l.uniqueKey) ||
                            l.isCustomDraft;
                    final trangThaiName = l.trangThai != 0
                        ? (kLbgTrangThaiLabels[l.trangThai] ?? '')
                        : '';

                    final statusKey = _lessonSignStatusKey(l);
                    final isHoliday = statusKey == 'holiday';
                    final isUnsigned = statusKey == 'unsigned';
                    final isSigned = statusKey == 'signed';
                    final Color statusColor = isHoliday
                        ? (isDark ? const Color(0xFFC084FC) : const Color(0xFF7C3AED))
                        : (isUnsigned
                            ? (isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626))
                            : (isSigned
                                ? (isDark ? const Color(0xFF34D399) : const Color(0xFF059669))
                                : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569))));
                    final String statusLabel = isHoliday
                        ? (trangThaiName.isNotEmpty ? trangThaiName : 'Tiết nghỉ')
                        : (isUnsigned
                            ? 'Chưa ký SĐB'
                            : (isSigned ? 'Đã ký SĐB' : 'Chưa đến tiết'));
                    final IconData statusIcon = isHoliday
                        ? Icons.event_busy_rounded
                        : (isUnsigned
                            ? Icons.warning_amber_rounded
                            : (isSigned ? Icons.check_circle_rounded : Icons.schedule_rounded));
                    final bool hasMeaningfulNote = l.ghiChu.trim().isNotEmpty &&
                        l.ghiChu.trim().toLowerCase() != 'bình thường' &&
                        l.ghiChu.trim().toLowerCase() != 'binh thuong';

                    final titleColor = isHoliday
                        ? (isDark ? const Color(0xFFD8B4FE) : const Color(0xFF6D28D9))
                        : (isDark
                            ? const Color(0xFF38BDF8)
                            : const Color(0xFF00569E));

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (showGroupHeader)
                          Padding(
                            padding: EdgeInsets.only(
                              top: i == 0 ? 2 : 10,
                              bottom: 6,
                              left: 4,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  l.buoi == '2'
                                      ? Icons.wb_twilight_rounded
                                      : Icons.wb_sunny_outlined,
                                  size: 15,
                                  color: l.buoi == '2'
                                      ? Colors.orange.shade400
                                      : Colors.amber.shade600,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '${currentWeekValue == 'ALL' ? 'Tuần ${_weekNum(l.weekKey)} • ' : ''}Thứ ${l.thuNum}${l.ngay.isNotEmpty ? ' (${l.ngay})' : ''} — Buổi ${l.buoiLabel}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Card(
                          margin: const EdgeInsets.only(bottom: 7),
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: l.hasPpctIssue
                                  ? Colors.red.shade300
                                  : (isUnsigned
                                      ? Colors.red.withValues(alpha: 0.45)
                                      : (isHoliday
                                          ? Colors.purple.withValues(alpha: 0.40)
                                          : (isEdited
                                              ? Colors.blue.shade300
                                              : (isDark
                                                  ? const Color(0xFF334155)
                                                  : const Color(0xFFE2E8F0))))),
                            ),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _openEditLessonSheet(l),
                            child: Container(
                              decoration: BoxDecoration(
                                border: Border(
                                  left: BorderSide(color: statusColor, width: 3.5),
                                ),
                              ),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 9),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 52,
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 6, horizontal: 4),
                                    decoration: BoxDecoration(
                                      color: (isHoliday ? statusColor : cs.primary)
                                          .withValues(alpha: isDark ? 0.22 : 0.10),
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    child: Column(
                                      children: [
                                        Text(
                                          'Tiết ${l.tietTkb}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: isHoliday ? statusColor : cs.primary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          l.lop,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                            color: cs.onSurface,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                l.mon,
                                                style: const TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            Container(
                                              margin: const EdgeInsets.only(left: 6),
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 7, vertical: 2.5),
                                              decoration: BoxDecoration(
                                                color: statusColor.withValues(
                                                    alpha: isDark ? 0.20 : 0.12),
                                                borderRadius: BorderRadius.circular(20),
                                                border: Border.all(
                                                    color: statusColor.withValues(alpha: 0.35)),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(statusIcon,
                                                      size: 11.5, color: statusColor),
                                                  const SizedBox(width: 3),
                                                  Text(
                                                    statusLabel,
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight: FontWeight.w700,
                                                      color: statusColor,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          l.tenBai.isNotEmpty
                                              ? l.tenBai
                                              : (isHoliday
                                                  ? '(Tiết nghỉ)'
                                                  : '(Chưa có tên bài — bấm để nhập)'),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: l.tenBai.isNotEmpty
                                                ? titleColor
                                                : cs.onSurfaceVariant,
                                          ),
                                        ),
                                        const SizedBox(height: 5),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 7, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: (l.hasPpctIssue
                                                        ? Colors.red
                                                        : cs.primary)
                                                    .withValues(alpha: isDark ? 0.16 : 0.08),
                                                borderRadius: BorderRadius.circular(7),
                                              ),
                                              child: Text(
                                                'PPCT: ${l.ppctRaw.isNotEmpty ? l.ppctRaw : "?"}',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: l.hasPpctIssue
                                                      ? (isDark
                                                          ? const Color(0xFFFCA5A5)
                                                          : Colors.red.shade700)
                                                      : cs.onSurface,
                                                ),
                                              ),
                                            ),
                                            if (!isHoliday && trangThaiName.isNotEmpty)
                                              Container(
                                                padding: const EdgeInsets.symmetric(
                                                    horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: Colors.orange
                                                      .withValues(alpha: 0.15),
                                                  borderRadius: BorderRadius.circular(7),
                                                ),
                                                child: Text(
                                                  trangThaiName,
                                                  style: TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: isDark
                                                        ? const Color(0xFFFCD34D)
                                                        : Colors.orange.shade900,
                                                  ),
                                                ),
                                              ),
                                            if (isEdited)
                                              Text(
                                                l.isCustomDraft
                                                    ? '• Nháp'
                                                    : '• Đã sửa',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: isDark
                                                      ? const Color(0xFF7DD3FC)
                                                      : Colors.blue.shade700,
                                                ),
                                              ),
                                          ],
                                        ),
                                        if (hasMeaningfulNote)
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(top: 3),
                                            child: Text(
                                              '📝 ${l.ghiChu}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w500,
                                                color: isDark
                                                    ? const Color(0xFFFDE68A)
                                                    : Colors.amber.shade900,
                                              ),
                                            ),
                                          ),
                                        if (l.hasPpctIssue)
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(top: 2),
                                            child: Text(
                                              '⚠️ ${l.ppctIssueMessage ?? "Nhảy tiết PPCT"}',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: isDark
                                                    ? const Color(0xFFFCA5A5)
                                                    : Colors.red.shade700,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    Icons.edit_outlined,
                                    size: 17,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }
}
