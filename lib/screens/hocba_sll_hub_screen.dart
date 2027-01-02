import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/app_shared_data_store.dart';
import '../services/vnedu_v2_api_service.dart';

/// Trung tâm Học bạ số, SLL Thông minh & Nề nếp – Thi đua tuần (Gói GVCN / BGH):
/// - Tab 1: Theo dõi tiến độ Ký Học bạ số theo lớp, Kết chuyển & Chứng thư số SmartCA/VNPT
/// - Tab 2: Trợ lý Sổ liên lạc (SLL) thông minh theo mẫu + báo vắng 1 chạm
/// - Tab 3: Chấm Nề nếp – Xếp hạng Thi đua tuần (lưu theo tuần + copy Zalo) & Ghi nhận lên vnEdu
class HocBaSllHubScreen extends StatefulWidget {
  final int openTrigger;
  final InAppWebViewController? Function() getWebController;
  final VoidCallback onOpenVnEduWeb;
  final Future<void> Function(String openClass, String title) onOpenVnEduModule;

  const HocBaSllHubScreen({
    super.key,
    required this.openTrigger,
    required this.getWebController,
    required this.onOpenVnEduWeb,
    required this.onOpenVnEduModule,
  });

  @override
  State<HocBaSllHubScreen> createState() => _HocBaSllHubScreenState();
}

class _HocBaSllHubScreenState extends State<HocBaSllHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final AppSharedDataStore _store = AppSharedDataStore.instance;

  bool _loading = false;
  int _seenDomainVer = -1;
  int _currentDomainVer() {
    return _store.domainVersion(SharedDataDomain.gvcn) +
        _store.domainVersion(SharedDataDomain.kySo) +
        _store.domainVersion(SharedDataDomain.gvbm);
  }

  bool _busy = false;
  String? _error;

  // Tab 1: Học bạ số & Tiến độ ký theo lớp
  Map<String, dynamic> _certInfo = const {};
  List<Map<String, dynamic>> _monPhuList = const [];
  dynamic _ketChuyenStatus;
  String _hbFilter = 'all'; // 'all' | 'pending' | 'done'

  // Tab 2: SLL thông minh
  final TextEditingController _sllCtrl = TextEditingController(
    text:
        'Thông báo: Em vắng học hôm nay không phép. Kính đề nghị gia đình phối hợp nhắc nhở và thông tin lại cho GVCN.',
  );
  final Set<String> _selectedHsIds = {};
  String _sllScope = 'gvcn';

  static const Map<String, String> _sllTemplates = {
    'Báo vắng không phép':
        'Thông báo: Em vắng học hôm nay không có phép. Kính đề nghị gia đình kiểm tra và phối hợp với GVCN.',
    'Nhắc thiếu điểm':
        'Thông báo: Em còn thiếu cột điểm kiểm tra thường xuyên/giữa kỳ. Đề nghị gia đình đôn đốc em hoàn thành bổ sung đúng hạn.',
    'Khen ngợi tuần':
        'Khen ngợi: Tuần qua em đi học chuyên cần, tích cực phát biểu và chấp hành tốt nội quy lớp học. Rất mong em tiếp tục phát huy!',
    'Mời họp phụ huynh':
        'Kính mời Quý phụ huynh tham dự buổi họp phụ huynh lớp vào cuối tuần này để trao đổi tình hình học tập và rèn luyện của các em.',
  };

  // Tab 3: Chấm Nề nếp – Xếp hạng Thi đua tuần (lưu cục bộ SharedPreferences)
  int _thiDuaWeek = 1;
  String _selectedThiDuaClass = '';
  final List<String> _customThiDuaClasses = [];
  // className -> List<{id, delta, reason, time}>
  Map<String, List<Map<String, dynamic>>> _thiDuaLogsByClass = {};
  int _loadedThiDuaWeek = -1;

  static const List<Map<String, dynamic>> _thiDuaPresets = [
    {'label': '+5 Tiết học tốt', 'delta': 5, 'reason': 'Tiết học tốt'},
    {'label': '+3 Vệ sinh sạch', 'delta': 3, 'reason': 'Vệ sinh lớp sạch đẹp'},
    {'label': '+2 Chuyên cần 100%', 'delta': 2, 'reason': 'Chuyên cần 100%'},
    {'label': '-5 Nghỉ K phép', 'delta': -5, 'reason': 'Học sinh nghỉ không phép'},
    {'label': '-3 Đi muộn / ĐP', 'delta': -3, 'reason': 'Đi muộn / sai đồng phục'},
    {'label': '-2 Mất trật tự', 'delta': -2, 'reason': 'Mất trật tự trong giờ'},
    {'label': '-5 Vi phạm NQ', 'delta': -5, 'reason': 'Vi phạm nội quy trường'},
  ];

  // Tab 3: Ghi nhận Nề nếp / KT-KL / Quẹt thẻ lên vnEdu
  String _recordKind = 'ne_nep'; // ne_nep | khen_thuong | ky_luat
  String _selectedRecordHsId = '';
  final TextEditingController _recordContentCtrl = TextEditingController();
  final TextEditingController _recordPointCtrl = TextEditingController(text: '2');
  List<Map<String, dynamic>> _cardLogs = const [];

  static const int _kTabIndex = 26;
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
      if (!_loading) _loadHocBaAndCert(force: true);
      _loadThiDuaWeek(_thiDuaWeek);
    }
  }

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _thiDuaWeek = _store.denTuan.clamp(1, 35);
    _store.addTabListener(_onActiveTabChanged);
    _store.addListener(_onStoreChanged);
    _loadThiDuaWeek(_thiDuaWeek);
  }

  int _lastStoreEpoch = AppSharedDataStore.instance.sessionEpoch;
  String _lastStoreNamHoc = AppSharedDataStore.instance.namHoc;
  int _lastStoreHocKy = AppSharedDataStore.instance.hocKy;

  void _onStoreChanged() {
    if (!mounted) return;
    final st = AppSharedDataStore.instance;
    if (_lastStoreEpoch != st.sessionEpoch ||
        _lastStoreNamHoc != st.namHoc ||
        _lastStoreHocKy != st.hocKy) {
      _lastStoreEpoch = st.sessionEpoch;
      _lastStoreNamHoc = st.namHoc;
      _lastStoreHocKy = st.hocKy;
      _thiDuaWeek = st.denTuan.clamp(1, 35);
      _monPhuList = [];
      _ketChuyenStatus = null;
      _error = null;
      setState(() {});
      if (st.activeTabIndex != _kTabIndex) {
        _needsReload = true;
        return;
      }
      _needsReload = false;
      _resetScrollToTop();
      _loadThiDuaWeek(_thiDuaWeek);
      if (!_loading) _loadHocBaAndCert(force: true);
      return;
    }
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant HocBaSllHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && widget.openTrigger > 0) {
      final ver = _currentDomainVer();
      final dirty = _seenDomainVer >= 0 && ver != _seenDomainVer;
      if ((_needsReload || (_monPhuList.isEmpty && _certInfo.isEmpty) || dirty) && !_loading) {
        if (_needsReload) {
          _needsReload = false;
          _resetScrollToTop();
        }
        _seenDomainVer = ver;
        _loadHocBaAndCert(force: dirty || _needsReload);
      }
      _loadThiDuaWeek(_thiDuaWeek);
    }
  }

  @override
  void dispose() {
    _store.removeTabListener(_onActiveTabChanged);
    _store.removeListener(_onStoreChanged);
    _tabCtrl.dispose();
    _sllCtrl.dispose();
    _recordContentCtrl.dispose();
    _recordPointCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _asMaps(dynamic raw) {
    if (raw is List) {
      return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return const [];
  }

  Future<void> _loadHocBaAndCert({bool force = true}) async {
    final int reqEpoch = AppSharedDataStore.instance.sessionEpoch;
    setState(() {
      _loading = true;
      _error = null;
    });
    List<Map<String, dynamic>> results;
    try {
      results = await Future.wait([
        VnEduV2ApiService.fetchHocBaSoStatus(
          widget.getWebController(),
          hocKy: _store.hocKy,
          capHoc: _store.capHoc,
          lopId: _store.activeHomeroomLopId,
          force: force,
        ),
        VnEduV2ApiService.checkKySoCredentials(widget.getWebController(), force: force),
      ]);
    } catch (e) {
      if (mounted && AppSharedDataStore.instance.sessionEpoch == reqEpoch) {
        setState(() {
          _loading = false;
          _error = 'Lỗi tải dữ liệu Học bạ số: $e';
        });
      }
      return;
    } finally {
      if (mounted && AppSharedDataStore.instance.sessionEpoch != reqEpoch && _loading) {
        setState(() => _loading = false);
      }
    }
    if (!mounted || AppSharedDataStore.instance.sessionEpoch != reqEpoch) return;
    final hb = results[0];
    final cert = results[1];
    setState(() {
      _loading = false;
      if (hb['ok'] == true) {
        _monPhuList = _asMaps(hb['monPhu']);
        _ketChuyenStatus = hb['ketChuyen'];
      } else {
        _error = (hb['error'] ??
                'Chưa tải được dữ liệu Học bạ số — hãy mở tab vnEdu trước.')
            .toString();
      }
      if (cert['ok'] == true) {
        _certInfo = cert;
      }
    });
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // ĐỢT 3.1: THEO DÕI TIẾN ĐỘ KÝ HỌC BẠ SỐ THEO LỚP
  // ═══════════════════════════════════════════════════════════════════════════

  bool _isSignedHocBaItem(Map<String, dynamic> it) {
    final daKy = it['da_ky'] ?? it['is_signed'] ?? it['ky_so'];
    if (daKy == true || daKy == 1 || daKy == '1') return true;
    final txt = (it['trang_thai_text'] ?? it['trang_thai'] ?? it['status'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    if (txt.isEmpty) return false;
    if (txt.contains('chưa') || txt.contains('chua') || txt.contains('chờ') || txt.contains('cho')) {
      return false;
    }
    return txt.contains('đã ký') ||
        txt.contains('da ky') ||
        txt.contains('hoàn thành') ||
        txt.contains('hoan thanh') ||
        txt.contains('signed') ||
        txt.contains('xong') ||
        txt == '1';
  }

  List<_HocBaClassProgress> _computeHocBaProgressByClass() {
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final it in _monPhuList) {
      final cls = (it['ten_lop'] ?? it['lop'] ?? it['ten_lop_hoc'] ?? 'Lớp chung')
          .toString()
          .trim();
      final key = cls.isEmpty ? 'Lớp chung' : cls;
      grouped.putIfAbsent(key, () => []).add(it);
    }
    final out = <_HocBaClassProgress>[];
    grouped.forEach((cls, items) {
      int signed = 0;
      final pendingSubjects = <String>[];
      for (final it in items) {
        if (_isSignedHocBaItem(it)) {
          signed++;
        } else {
          final subj = (it['ten_mon'] ?? it['mon'] ?? it['ho_ten'] ?? 'Mục chưa ký')
              .toString()
              .trim();
          if (subj.isNotEmpty) pendingSubjects.add(subj);
        }
      }
      out.add(_HocBaClassProgress(
        className: cls,
        total: items.length,
        signed: signed,
        pendingSubjects: pendingSubjects,
      ));
    });
    out.sort((a, b) {
      final cmp = b.pendingCount.compareTo(a.pendingCount);
      if (cmp != 0) return cmp;
      return a.className.compareTo(b.className);
    });
    return out;
  }

  Future<void> _copyHocBaProgressZalo(List<_HocBaClassProgress> list) async {
    if (list.isEmpty) return;
    final total = list.fold<int>(0, (s, e) => s + e.total);
    final signed = list.fold<int>(0, (s, e) => s + e.signed);
    final pct = total > 0 ? ((signed * 100) / total).toStringAsFixed(1) : '0.0';
    final buf = StringBuffer()
      ..writeln('TIẾN ĐỘ KÝ HỌC BẠ SỐ (${_store.capHocLabel} • ${_store.hocKyLabel}):')
      ..writeln('- Tổng thể: $signed/$total mục đã ký ($pct%) • Còn thiếu: ${total - signed}');
    for (final c in list) {
      if (c.pendingCount == 0) {
        buf.writeln('- Lớp ${c.className}: Đủ 100% (${c.signed}/${c.total})');
      } else {
        final preview = c.pendingSubjects.take(5).join(', ');
        final more = c.pendingSubjects.length > 5
            ? ' (+${c.pendingSubjects.length - 5})'
            : '';
        buf.writeln('- Lớp ${c.className}: ${c.signed}/${c.total} • Chưa ký: $preview$more');
      }
    }
    await Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã copy tiến độ ký Học bạ số theo lớp để dán vào Zalo!'),
        backgroundColor: Color(0xFF059669),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // ĐỢT 3.2: CHẤM NỀ NẾP – XẾP HẠNG THI ĐUA TUẦN (SHARED PREFERENCES)
  // ═══════════════════════════════════════════════════════════════════════════

  List<String> _discoverSchoolClasses() {
    final set = <String>{};
    void addName(dynamic raw) {
      final t = (raw ?? '').toString().trim();
      if (t.isNotEmpty) set.add(t);
    }

    addName(_store.activeHomeroomLopName);
    for (final l in _store.lopCnList) {
      addName(l['ten_lop'] ?? l['ten'] ?? l['name']);
    }
    for (final l in _store.lopMonDay) {
      addName(l['ten_lop'] ?? l['lop']);
    }
    final bghPcgd = _store.bghDashboardData['pcgd'];
    if (bghPcgd is List) {
      for (final r in bghPcgd) {
        if (r is Map) addName(r['ten_lop'] ?? r['lop']);
      }
    }
    for (final c in _customThiDuaClasses) {
      addName(c);
    }
    for (final c in _thiDuaLogsByClass.keys) {
      addName(c);
    }
    final list = set.toList()..sort();
    return list;
  }

  Future<void> _loadThiDuaWeek(int week, {bool force = false}) async {
    if (!force && _loadedThiDuaWeek == week) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final customRaw = prefs.getStringList('dnt_thidua_custom_classes_v1') ?? [];
      final raw = prefs.getString('dnt_thidua_week_$week');
      final parsed = <String, List<Map<String, dynamic>>>{};
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is List) {
              parsed[k.toString()] = v
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList();
            }
          });
        }
      }
      if (!mounted) return;
      setState(() {
        _loadedThiDuaWeek = week;
        _customThiDuaClasses
          ..clear()
          ..addAll(customRaw);
        _thiDuaLogsByClass = parsed;
        final classes = _discoverSchoolClasses();
        if ((_selectedThiDuaClass.isEmpty || !classes.contains(_selectedThiDuaClass)) &&
            classes.isNotEmpty) {
          _selectedThiDuaClass = classes.first;
        }
      });
    } catch (_) {}
  }

  Future<void> _saveThiDuaWeek() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('dnt_thidua_custom_classes_v1', _customThiDuaClasses);
      await prefs.setString('dnt_thidua_week_$_thiDuaWeek', jsonEncode(_thiDuaLogsByClass));
    } catch (_) {}
  }

  Future<void> _addThiDuaEntry(String cls, int delta, String reason) async {
    if (cls.trim().isEmpty) return;
    final now = DateTime.now();
    final hhmm =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} '
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}';
    final entry = <String, dynamic>{
      'id': '${now.microsecondsSinceEpoch}',
      'delta': delta,
      'reason': reason.trim(),
      'time': hhmm,
    };
    setState(() {
      final list = List<Map<String, dynamic>>.from(_thiDuaLogsByClass[cls] ?? const []);
      list.insert(0, entry);
      _thiDuaLogsByClass[cls] = list;
    });
    await _saveThiDuaWeek();
  }

  Future<void> _openAddThiDuaClassDialog() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Thêm lớp vào Bảng Thi đua', style: TextStyle(fontSize: 15)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Tên lớp (VD: 6A1, 7A2, 8A1...)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Thêm')),
        ],
      ),
    );
    final cls = ctrl.text.trim();
    ctrl.dispose();
    if (ok == true && cls.isNotEmpty && mounted) {
      setState(() {
        if (!_customThiDuaClasses.contains(cls)) {
          _customThiDuaClasses.add(cls);
        }
        _selectedThiDuaClass = cls;
      });
      await _saveThiDuaWeek();
    }
  }

  Future<void> _openCustomThiDuaEntryDialog() async {
    if (_selectedThiDuaClass.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Hãy thêm hoặc chọn lớp trước khi chấm điểm thi đua.')),
      );
      return;
    }
    final reasonCtrl = TextEditingController();
    final pointCtrl = TextEditingController(text: '-2');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Chấm điểm tùy chỉnh — Lớp $_selectedThiDuaClass', style: const TextStyle(fontSize: 15)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: pointCtrl,
              keyboardType: const TextInputType.numberWithOptions(signed: true),
              decoration: const InputDecoration(
                labelText: 'Điểm cộng/trừ (VD: +5 hoặc -3)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Nội dung / Lý do',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Ghi nhận')),
        ],
      ),
    );
    final delta = int.tryParse(pointCtrl.text.trim());
    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    pointCtrl.dispose();
    if (ok == true && delta != null && delta != 0 && reason.isNotEmpty) {
      await _addThiDuaEntry(_selectedThiDuaClass, delta, reason);
    }
  }

  List<_ThiDuaRankRow> _computeThiDuaRanking() {
    final classes = _discoverSchoolClasses();
    final rows = <_ThiDuaRankRow>[];
    for (final cls in classes) {
      final logs = _thiDuaLogsByClass[cls] ?? const [];
      int deltaSum = 0;
      for (final item in logs) {
        deltaSum += (item['delta'] as num?)?.toInt() ?? 0;
      }
      rows.add(_ThiDuaRankRow(
        className: cls,
        score: 100 + deltaSum,
        deltaSum: deltaSum,
        logs: logs,
      ));
    }
    rows.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      if (cmp != 0) return cmp;
      return a.className.compareTo(b.className);
    });
    return rows;
  }

  Future<void> _copyThiDuaRankingZalo(List<_ThiDuaRankRow> ranking) async {
    if (ranking.isEmpty) return;
    final school = _store.effectiveSchoolName.isNotEmpty
        ? _store.effectiveSchoolName
        : 'NHÀ TRƯỜNG';
    final buf = StringBuffer()
      ..writeln('BẢNG XẾP HẠNG THI ĐUA NỀ NẾP TUẦN $_thiDuaWeek - $school')
      ..writeln('(Điểm gốc: 100 điểm/lớp):');
    for (int i = 0; i < ranking.length; i++) {
      final r = ranking[i];
      final sign = r.deltaSum > 0 ? '+${r.deltaSum}' : '${r.deltaSum}';
      buf.writeln('${i + 1}. Lớp ${r.className}: ${r.score} điểm ($sign • ${r.logs.length} lượt ghi)');
    }
    await Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Đã copy Bảng Xếp hạng Thi đua Tuần $_thiDuaWeek để dán Zalo / Chào cờ!'),
        backgroundColor: const Color(0xFF059669),
      ),
    );
  }

  Future<void> _loadCardLogs() async {
    setState(() => _busy = true);
    final res = await VnEduV2ApiService.fetchAttendanceCardLogs(
      widget.getWebController(),
      lopId: _store.activeHomeroomLopId,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _cardLogs = _asMaps(res['items']);
    });
    if (res['ok'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Chưa tải được log thẻ/vân tay: ${res['error'] ?? ''}')),
      );
    }
  }

  Future<void> _sendSll() async {
    final text = _sllCtrl.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng nhập nội dung tin nhắn SLL.')),
      );
      return;
    }
    final targetDesc = _selectedHsIds.isEmpty
        ? 'cả lớp ${_store.activeHomeroomLopName.isEmpty ? "đang chọn" : _store.activeHomeroomLopName}'
        : '${_selectedHsIds.length} học sinh đã chọn';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận gửi Sổ liên lạc'),
        content: Text('Gửi tin nhắn SLL ($_sllScope) tới $targetDesc?\n\n"$text"'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Gửi ngay')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final res = await VnEduV2ApiService.sendSllQuickSms(
      widget.getWebController(),
      scope: _sllScope,
      studentIds: _selectedHsIds.toList(),
      content: text,
      lopId: _store.activeHomeroomLopId,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['ok'] == true
              ? 'Đã gửi yêu cầu Sổ liên lạc lên vnEdu!'
              : 'Gửi SLL chưa thành công: ${res['error'] ?? res['status']}',
        ),
      ),
    );
  }

  Future<void> _saveDisciplineRecord() async {
    final content = _recordContentCtrl.text.trim();
    if (content.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng nhập nội dung ghi nhận.')),
      );
      return;
    }
    setState(() => _busy = true);
    final res = await VnEduV2ApiService.saveQuickDisciplineOrAward(
      widget.getWebController(),
      kind: _recordKind,
      lopId: _store.activeHomeroomLopId,
      hocSinhId: _selectedRecordHsId,
      content: content,
      diem: int.tryParse(_recordPointCtrl.text.trim()),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (res['ok'] == true) {
      _recordContentCtrl.clear();
      _store.markDirty(SharedDataDomain.gvcn);
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['ok'] == true
              ? 'Đã lưu ghi nhận lên vnEdu thành công!'
              : 'Lưu chưa thành công: ${res['error'] ?? res['status']}',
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
            labelColor: accent,
            unselectedLabelColor: cs.onSurfaceVariant,
            indicatorColor: accent,
            labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            tabs: const [
              Tab(icon: Icon(Icons.verified_user_rounded, size: 18), text: 'Học bạ số'),
              Tab(icon: Icon(Icons.sms_rounded, size: 18), text: 'SLL Thông minh'),
              Tab(icon: Icon(Icons.emoji_events_rounded, size: 18), text: 'Nề nếp & Thi đua'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildHocBaTab(cs, isDark, accent),
              _buildSllTab(cs, accent),
              _buildNeNepBanTruTab(cs, isDark, accent),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHocBaTab(ColorScheme cs, bool isDark, Color accent) {
    final certTxt = VnEduV2ApiService.cleanApiText(
      _certInfo['credentials'] ?? _certInfo['license'],
      maxLen: 180,
    );
    final kcTxt = VnEduV2ApiService.cleanApiText(_ketChuyenStatus, maxLen: 180);
    final classProgress = _computeHocBaProgressByClass();
    final totalItems = classProgress.fold<int>(0, (s, e) => s + e.total);
    final signedItems = classProgress.fold<int>(0, (s, e) => s + e.signed);
    final pendingItems = totalItems - signedItems;
    final filteredClasses = classProgress.where((c) {
      if (_hbFilter == 'pending') return c.pendingCount > 0;
      if (_hbFilter == 'done') return c.pendingCount == 0;
      return true;
    }).toList();

    return RefreshIndicator(
      onRefresh: () => _loadHocBaAndCert(force: true),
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
                    Icon(Icons.verified_user_rounded, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Tiến độ Ký Học bạ số (${_store.capHocLabel} • ${_store.hocKyLabel})',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _loading ? null : () => _loadHocBaAndCert(force: true),
                        icon: _loading
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.sync_rounded, size: 18),
                        label: Text(_loading ? 'Đang kiểm tra...' : 'Quét tiến độ Ký HB'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => widget.onOpenVnEduModule(
                        VnEduV2ApiService.kModHocBaSo,
                        'Học bạ điện tử',
                      ),
                      icon: const Icon(Icons.menu_book_rounded, size: 16),
                      label: const Text('Mở HB'),
                    ),
                  ],
                ),
                if (certTxt.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Chứng thư số SmartCA/VNPT: $certTxt',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ],
                if (kcTxt.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Trạng thái kết chuyển: $kcTxt',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Card(
            color: cs.errorContainer.withOpacity(0.45),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!, style: TextStyle(color: cs.onErrorContainer, fontSize: 12.5)),
            ),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            _statPill('Tổng mục', '$totalItems', accent, isDark),
            const SizedBox(width: 6),
            _statPill('Đã ký', '$signedItems', Colors.green, isDark),
            const SizedBox(width: 6),
            _statPill('Chưa ký', '$pendingItems', Colors.deepOrange, isDark),
          ],
        ),
        if (classProgress.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('Tất cả', style: TextStyle(fontSize: 11.5)),
                      visualDensity: VisualDensity.compact,
                      selected: _hbFilter == 'all',
                      onSelected: (_) => setState(() => _hbFilter = 'all'),
                    ),
                    ChoiceChip(
                      label: const Text('Còn thiếu ký', style: TextStyle(fontSize: 11.5)),
                      visualDensity: VisualDensity.compact,
                      selected: _hbFilter == 'pending',
                      onSelected: (_) => setState(() => _hbFilter = 'pending'),
                    ),
                    ChoiceChip(
                      label: const Text('Đủ 100%', style: TextStyle(fontSize: 11.5)),
                      visualDensity: VisualDensity.compact,
                      selected: _hbFilter == 'done',
                      onSelected: (_) => setState(() => _hbFilter = 'done'),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: () => _copyHocBaProgressZalo(classProgress),
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy Zalo', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...filteredClasses.map((c) {
            final ratio = c.total > 0 ? (c.signed / c.total).clamp(0.0, 1.0) : 0.0;
            final done = c.pendingCount == 0;
            final barColor = done ? Colors.green : Colors.deepOrange;
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          done ? Icons.check_circle_rounded : Icons.pending_actions_rounded,
                          color: barColor,
                          size: 19,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Lớp ${c.className}',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                          ),
                        ),
                        Text(
                          '${c.signed}/${c.total} (${(ratio * 100).round()}%)',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                            color: barColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 7,
                        backgroundColor: barColor.withOpacity(0.14),
                        valueColor: AlwaysStoppedAnimation<Color>(barColor),
                      ),
                    ),
                    if (c.pendingSubjects.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Chưa ký (${c.pendingCount}): ${c.pendingSubjects.take(8).join(', ')}${c.pendingSubjects.length > 8 ? '…' : ''}',
                        style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
        ] else if (!_loading) ...[
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              'Bấm "Quét tiến độ Ký HB" sau khi đăng nhập vnEdu để xem bảng tổng hợp tiến độ ký Học bạ số theo từng lớp.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ],
      ),
    );
  }

  Widget _buildSllTab(ColorScheme cs, Color accent) {
    final students = _store.homeroomStudents;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.sms_rounded, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Trợ lý Sổ liên lạc (${_store.activeHomeroomLopName.isEmpty ? "Chưa chọn lớp CN" : _store.activeHomeroomLopName})',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                    ),
                    DropdownButton<String>(
                      value: _sllScope,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: 'gvcn', child: Text('GVCN')),
                        DropdownMenuItem(value: 'gvbm', child: Text('GVBM')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _sllScope = v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _sllTemplates.entries.map((e) {
                    return ActionChip(
                      label: Text(e.key, style: const TextStyle(fontSize: 11.5)),
                      onPressed: () => setState(() => _sllCtrl.text = e.value),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _sllCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Nội dung tin nhắn Sổ liên lạc / Zalo phụ huynh',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _sendSll,
                        icon: const Icon(Icons.send_rounded, size: 17),
                        label: Text(
                          _selectedHsIds.isEmpty
                              ? 'Gửi SLL cả lớp'
                              : 'Gửi SLL (${_selectedHsIds.length} HS)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: _sllCtrl.text.trim()));
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Đã copy nội dung để dán sang nhóm Zalo!')),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: const Text('Copy Zalo'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          students.isEmpty
              ? 'Mở Trợ lý GVCN hoặc đồng bộ sáng sớm để nạp danh sách HS chọn gửi riêng lẻ.'
              : 'Chọn học sinh nhận tin (${_selectedHsIds.length}/${students.length} — bỏ trống để gửi cả lớp):',
          style: TextStyle(fontSize: 12.2, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        ...students.take(50).map((hs) {
          final id = (hs['id'] ?? hs['hoc_sinh_id'] ?? '').toString();
          final name = (hs['ho_ten'] ?? hs['ten'] ?? 'Học sinh').toString();
          final checked = id.isNotEmpty && _selectedHsIds.contains(id);
          return CheckboxListTile(
            dense: true,
            value: checked,
            title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            onChanged: id.isEmpty
                ? null
                : (v) {
                    setState(() {
                      if (v == true) {
                        _selectedHsIds.add(id);
                      } else {
                        _selectedHsIds.remove(id);
                      }
                    });
                  },
          );
        }),
      ],
    );
  }

  Widget _buildNeNepBanTruTab(ColorScheme cs, bool isDark, Color accent) {
    final students = _store.homeroomStudents;
    final classes = _discoverSchoolClasses();
    if ((_selectedThiDuaClass.isEmpty || !classes.contains(_selectedThiDuaClass)) &&
        classes.isNotEmpty) {
      _selectedThiDuaClass = classes.first;
    }
    final ranking = _computeThiDuaRanking();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // ── Đợt 3.2: Chấm Nề nếp – Xếp hạng Thi đua tuần ──
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.emoji_events_rounded, color: accent),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Chấm Nề nếp – Xếp hạng Thi đua',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                    ),
                    DropdownButton<int>(
                      value: _thiDuaWeek,
                      underline: const SizedBox.shrink(),
                      items: List.generate(
                        35,
                        (i) => DropdownMenuItem(value: i + 1, child: Text('Tuần ${i + 1}')),
                      ),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _thiDuaWeek = v);
                          _loadThiDuaWeek(v, force: true);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: classes.isNotEmpty
                          ? DropdownButtonFormField<String>(
                              value: classes.contains(_selectedThiDuaClass)
                                  ? _selectedThiDuaClass
                                  : classes.first,
                              decoration: const InputDecoration(
                                labelText: 'Chọn lớp chấm điểm',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: classes
                                  .map((c) => DropdownMenuItem(value: c, child: Text('Lớp $c')))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setState(() => _selectedThiDuaClass = v);
                              },
                            )
                          : Text(
                              'Chưa có danh sách lớp — bấm "+ Lớp" để thêm nhanh.',
                              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                            ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _openAddThiDuaClassDialog,
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text('Lớp'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ..._thiDuaPresets.map((p) {
                      final delta = (p['delta'] as num?)?.toInt() ?? 0;
                      final color = delta > 0 ? Colors.green : Colors.red;
                      return ActionChip(
                        label: Text(
                          p['label'].toString(),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: color,
                          ),
                        ),
                        backgroundColor: color.withOpacity(isDark ? 0.16 : 0.08),
                        onPressed: _selectedThiDuaClass.isEmpty
                            ? null
                            : () => _addThiDuaEntry(
                                  _selectedThiDuaClass,
                                  delta,
                                  p['reason'].toString(),
                                ),
                      );
                    }),
                    ActionChip(
                      avatar: const Icon(Icons.edit_rounded, size: 15),
                      label: const Text('Điểm tùy chỉnh', style: TextStyle(fontSize: 11.5)),
                      onPressed: _openCustomThiDuaEntryDialog,
                    ),
                  ],
                ),
                if (ranking.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Bảng Xếp hạng Tuần $_thiDuaWeek (${ranking.length} lớp)',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                      ),
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        ),
                        onPressed: () => _copyThiDuaRankingZalo(ranking),
                        icon: const Icon(Icons.copy_rounded, size: 15),
                        label: const Text('Copy Zalo', style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ...ranking.asMap().entries.map((entry) {
                    final rank = entry.key + 1;
                    final r = entry.value;
                    final rankColor = rank == 1
                        ? Colors.amber.shade700
                        : (rank == 2
                            ? Colors.blueGrey
                            : (rank == 3 ? Colors.brown : accent));
                    final sign = r.deltaSum > 0 ? '+${r.deltaSum}' : '${r.deltaSum}';
                    return Card(
                      margin: const EdgeInsets.only(bottom: 6),
                      color: isDark ? cs.surfaceContainerHighest.withOpacity(0.25) : null,
                      child: ExpansionTile(
                        dense: true,
                        tilePadding: const EdgeInsets.symmetric(horizontal: 10),
                        leading: CircleAvatar(
                          radius: 15,
                          backgroundColor: rankColor.withOpacity(0.18),
                          child: Text(
                            '#$rank',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                              color: rankColor,
                            ),
                          ),
                        ),
                        title: Text(
                          'Lớp ${r.className} — ${r.score} điểm',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                        ),
                        subtitle: Text(
                          'Biến động: $sign • ${r.logs.length} lượt chấm',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        children: r.logs.isEmpty
                            ? [
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Text(
                                    'Chưa có lượt cộng/trừ điểm trong tuần $_thiDuaWeek (mặc định 100 điểm).',
                                    style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                                  ),
                                ),
                              ]
                            : r.logs.map((log) {
                                final d = (log['delta'] as num?)?.toInt() ?? 0;
                                final dStr = d > 0 ? '+$d' : '$d';
                                return ListTile(
                                  dense: true,
                                  leading: Text(
                                    dStr,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: d > 0 ? Colors.green : Colors.red,
                                    ),
                                  ),
                                  title: Text(
                                    (log['reason'] ?? '').toString(),
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                  subtitle: Text(
                                    (log['time'] ?? '').toString(),
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  trailing: IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(Icons.delete_outline_rounded, size: 17),
                                    onPressed: () async {
                                      setState(() {
                                        final list = List<Map<String, dynamic>>.from(
                                          _thiDuaLogsByClass[r.className] ?? const [],
                                        );
                                        list.removeWhere((e) => e['id'] == log['id']);
                                        _thiDuaLogsByClass[r.className] = list;
                                      });
                                      await _saveThiDuaWeek();
                                    },
                                  ),
                                );
                              }).toList(),
                      ),
                    );
                  }),
                ],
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
                  'Ghi nhận nhanh Nề nếp / Khen thưởng / Kỷ luật lên vnEdu',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
                const SizedBox(height: 10),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'ne_nep', label: Text('Nề nếp')),
                    ButtonSegment(value: 'khen_thuong', label: Text('Khen thưởng')),
                    ButtonSegment(value: 'ky_luat', label: Text('Kỷ luật')),
                  ],
                  selected: {_recordKind},
                  onSelectionChanged: (s) => setState(() => _recordKind = s.first),
                ),
                const SizedBox(height: 10),
                if (students.isNotEmpty)
                  DropdownButtonFormField<String>(
                    value: (_selectedRecordHsId.isNotEmpty &&
                            students.any((hs) =>
                                (hs['id'] ?? hs['hoc_sinh_id'] ?? '').toString() ==
                                _selectedRecordHsId))
                        ? _selectedRecordHsId
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Chọn học sinh (để trống nếu ghi chung lớp)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: students.map((hs) {
                      final id = (hs['id'] ?? hs['hoc_sinh_id'] ?? '').toString();
                      final name = (hs['ho_ten'] ?? hs['ten'] ?? 'HS').toString();
                      return DropdownMenuItem(value: id, child: Text(name));
                    }).toList(),
                    onChanged: (v) => setState(() => _selectedRecordHsId = v ?? ''),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _recordContentCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Nội dung ghi nhận',
                          hintText: 'VD: Đi học đúng giờ, tích cực trực nhật...',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _recordPointCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Điểm',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _saveDisciplineRecord,
                    icon: const Icon(Icons.save_rounded, size: 17),
                    label: const Text('Lưu ghi nhận lên vnEdu'),
                  ),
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
                const Text(
                  'Bán trú, Quẹt thẻ & Nề nếp (vnEdu)',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _busy ? null : _loadCardLogs,
                      icon: const Icon(Icons.fingerprint_rounded, size: 17),
                      label: const Text('Xem log thẻ / vân tay'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final r = await VnEduV2ApiService.exportBanTruPackage(
                          widget.getWebController(),
                        );
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              r['ok'] == true
                                  ? 'Đang tải gói Báo ăn Bán trú (ZIP) từ vnEdu...'
                                  : 'Chưa tải được — hãy mở tab vnEdu trước.',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.folder_zip_rounded, size: 17),
                      label: const Text('Xuất ZIP Báo ăn'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(
                        VnEduV2ApiService.kModNeNep,
                        'Quản lý Nề nếp',
                      ),
                      icon: const Icon(Icons.rule_rounded, size: 17),
                      label: const Text('Mở Nề nếp'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_cardLogs.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            'Lịch sử điểm danh thẻ từ / vân tay (${_cardLogs.length})',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
          ),
          const SizedBox(height: 6),
          ..._cardLogs.take(30).map((it) {
            final name = (it['ho_ten'] ?? it['ten_hs'] ?? 'Học sinh').toString();
            final time = (it['thoi_gian'] ?? it['gio_vao'] ?? it['ngay'] ?? '').toString();
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.badge_outlined, color: Colors.teal),
                title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: time.isEmpty ? null : Text(time),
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
}

class _HocBaClassProgress {
  final String className;
  final int total;
  final int signed;
  final List<String> pendingSubjects;

  int get pendingCount => (total - signed).clamp(0, total);

  const _HocBaClassProgress({
    required this.className,
    required this.total,
    required this.signed,
    required this.pendingSubjects,
  });
}

class _ThiDuaRankRow {
  final String className;
  final int score;
  final int deltaSum;
  final List<Map<String, dynamic>> logs;

  const _ThiDuaRankRow({
    required this.className,
    required this.score,
    required this.deltaSum,
    required this.logs,
  });
}
