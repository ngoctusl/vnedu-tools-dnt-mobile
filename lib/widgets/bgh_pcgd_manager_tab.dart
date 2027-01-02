import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import '../services/app_shared_data_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../services/vnedu_v2_api_service.dart';

/// BGH Bản C: Phân công chuyên môn (PCCM / PCGD) toàn trường
/// Hỗ trợ đầy đủ:
/// - Tùy chọn theo Cấp học (Tất cả cấp / Tiểu học / THCS / THPT) cho trường liên cấp
/// - Tích chọn Khối & Lớp riêng + Lọc Tổ CM, Môn học, Tìm kiếm
/// - Đổi GV giảng dạy cho từng Lớp–Môn (có hiển thị tải tiết/tuần của từng GV)
/// - Bàn giao hàng loạt từ GV cũ -> GV mới (nghỉ thai sản / ốm / điều động) theo các lớp đã tích chọn
/// - Thống kê định mức tiết/tuần toàn trường + Copy Zalo + Xuất Excel (.xls)
/// - Tích hợp nguyên vẹn các nút MOET, TT25, Tìm GV dạy thay, Sổ Tổ CM, Xuất Excel GAĐT
class BghPcgdManagerTab extends StatefulWidget {
  final InAppWebViewController? Function() getWebController;
  final int hocKy;
  final int defaultCapHoc;
  final bool busyParentAction;
  final dynamic tt25;
  final dynamic ketChuyen;
  final VoidCallback onOpenVnEduWeb;
  final VoidCallback? onOpenSubstituteSearch;
  final Future<void> Function(String openClass, String title) onOpenVnEduModule;
  final Future<void> Function(String target, String label) onPushMoet;

  const BghPcgdManagerTab({
    super.key,
    required this.getWebController,
    required this.hocKy,
    required this.defaultCapHoc,
    required this.busyParentAction,
    required this.tt25,
    required this.ketChuyen,
    required this.onOpenVnEduWeb,
    this.onOpenSubstituteSearch,
    required this.onOpenVnEduModule,
    required this.onPushMoet,
  });

  @override
  State<BghPcgdManagerTab> createState() => _BghPcgdManagerTabState();
}

class _PcgdRow {
  final String key;
  final String pcgdId;
  final String lopId;
  final String tenLop;
  final String khoi;
  final int capHoc;
  final String monId;
  final String tenMon;
  String gvId;
  String tenGv;
  final String toBoMon;
  final int soTiet;

  _PcgdRow({
    required this.key,
    required this.pcgdId,
    required this.lopId,
    required this.tenLop,
    required this.khoi,
    required this.capHoc,
    required this.monId,
    required this.tenMon,
    required this.gvId,
    required this.tenGv,
    required this.toBoMon,
    required this.soTiet,
  });
}

class _SchoolTeacher {
  final String gvId;
  final String name;
  final String toBoMon;
  final String monChinh;

  const _SchoolTeacher({
    required this.gvId,
    required this.name,
    required this.toBoMon,
    required this.monChinh,
  });
}

class _TeacherWorkload {
  final String gvId;
  final String name;
  final String toBoMon;
  final int totalPeriods;
  final int classCount;
  final Set<String> subjects;

  const _TeacherWorkload({
    required this.gvId,
    required this.name,
    required this.toBoMon,
    required this.totalPeriods,
    required this.classCount,
    required this.subjects,
  });
}

class _BghPcgdManagerTabState extends State<BghPcgdManagerTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  // 0: Bảng PCCM | 1: Bàn giao GV | 2: Định mức tiết | 3: MOET & TT25
  int _mode = 0;

  // 0 = Tất cả cấp, 1 = Tiểu học, 2 = THCS, 3 = THPT
  int _selectedCapHoc = 2;
  int _hocKy = AppSharedDataStore.instance.hocKy;

  bool _loading = false;
  bool _hasLoaded = false;
  String? _error;

  List<_PcgdRow> _allRows = [];
  List<_SchoolTeacher> _allTeachers = [];
  List<String> _availableToBm = [];
  List<String> _availableSubjects = [];

  // Bộ lọc tích chọn đa mục (Cấp học + Khối + Lớp + Tổ CM + Môn + Từ khóa)
  final Set<String> _selectedKhois = {};
  final Set<String> _selectedClassKeys = {};
  String _selectedToBm = '';
  String _selectedSubject = '';
  final TextEditingController _searchCtrl = TextEditingController();

  // Trạng thái bàn giao hàng loạt (Mode 1)
  String? _fromGvId;
  String? _toGvId;
  final Set<String> _handoverCheckedKeys = {};
  bool _runningBatch = false;
  bool _cancelRequested = false;
  int _batchDone = 0;
  int _batchTotal = 0;
  String _batchLabel = '';
  final Map<String, String> _rowStatusMsg = {};
  final Map<String, bool> _rowStatusOk = {};

  int _lastStoreEpoch = AppSharedDataStore.instance.sessionEpoch;
  String _lastStoreNamHoc = AppSharedDataStore.instance.namHoc;
  bool _storeListenerAttached = false;

  void _onSharedStoreChanged() {
    if (!mounted) return;
    final st = AppSharedDataStore.instance;
    if (_lastStoreEpoch != st.sessionEpoch ||
        _lastStoreNamHoc != st.namHoc ||
        _hocKy != st.hocKy) {
      _lastStoreEpoch = st.sessionEpoch;
      _lastStoreNamHoc = st.namHoc;
      setState(() {
        _hocKy = st.hocKy;
        _hasLoaded = false;
        _allRows = [];
        _allTeachers = [];
        _rowStatusMsg.clear();
        _rowStatusOk.clear();
        _error = null;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _hocKy = widget.hocKy;
    _selectedCapHoc = widget.defaultCapHoc > 0 ? widget.defaultCapHoc : 2;
    final st = AppSharedDataStore.instance;
    _lastStoreEpoch = st.sessionEpoch;
    _lastStoreNamHoc = st.namHoc;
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
  }

  @override
  void didUpdateWidget(covariant BghPcgdManagerTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.hocKy != oldWidget.hocKy) {
      _hocKy = widget.hocKy;
    }
  }

  @override
  void dispose() {
    if (_storeListenerAttached) {
      AppSharedDataStore.instance.removeListener(_onSharedStoreChanged);
    }
    _searchCtrl.dispose();
    super.dispose();
  }

  String _capHocLabel(int cap) {
    switch (cap) {
      case 0:
        return 'Tất cả cấp';
      case 1:
        return 'Tiểu học';
      case 2:
        return 'THCS';
      case 3:
        return 'THPT';
      default:
        return 'Cấp $cap';
    }
  }

  String _extractKhoi(String tenLop, dynamic rawKhoi, int capHoc) {
    final rk = (rawKhoi ?? '').toString().trim();
    final rkDigits = RegExp(r'\d+').firstMatch(rk)?.group(0);
    if (rkDigits != null && rkDigits.isNotEmpty) return rkDigits;
    final nameDigits = RegExp(r'^\s*(\d{1,2})').firstMatch(tenLop)?.group(1);
    if (nameDigits != null && nameDigits.isNotEmpty) return nameDigits;
    if (capHoc == 1) return 'TH';
    if (capHoc == 3) return 'THPT';
    return 'Khác';
  }

  int _khoiSortKey(String k) => int.tryParse(k) ?? 99;

  int _parsePeriods(dynamic raw) {
    if (raw == null) return 0;
    if (raw is num) return raw.round();
    final m = RegExp(r'\d+').firstMatch(raw.toString());
    return m != null ? (int.tryParse(m.group(0)!) ?? 0) : 0;
  }

  List<Map<String, dynamic>> _asMaps(dynamic raw) {
    if (raw is! List) return [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> _loadMatrix({bool force = false}) async {
    if (_loading) return;
    final int reqEpoch = AppSharedDataStore.instance.sessionEpoch;
    setState(() {
      _loading = true;
      _error = null;
    });

    final controller = widget.getWebController();
    final caps = _selectedCapHoc == 0 ? <int>[1, 2, 3] : <int>[_selectedCapHoc];

    final rows = <_PcgdRow>[];
    final seenRowKeys = <String>{};
    final teacherMap = <String, _SchoolTeacher>{};
    final toBmSet = <String>{};
    final subjectSet = <String>{};
    bool anyOk = false;
    String lastErr = '';

    try {
    for (final cap in caps) {
      final res = await VnEduV2ApiService.fetchBghPcgdMatrix(
        controller,
        hocKy: _hocKy,
        capHoc: cap,
        force: force,
      );
      if (!mounted || AppSharedDataStore.instance.sessionEpoch != reqEpoch) {
        if (mounted && _loading) setState(() => _loading = false);
        return;
      }
      if (res['sessionExpired'] == true) {
        setState(() {
          _loading = false;
          _error = 'Phiên đăng nhập vnEdu đã hết hạn. Vui lòng mở tab vnEdu để đăng nhập lại.';
        });
        return;
      }
      if (res['ok'] != true) {
        lastErr = (res['error'] ?? '').toString();
        continue;
      }
      anyOk = true;

      // Tổ bộ môn
      for (final t in _asMaps(res['toBoMon'])) {
        final name = VnEduV2ApiService.cleanApiText(
          t['ten_to'] ?? t['ten'] ?? t['name'] ?? '',
          maxLen: 50,
        );
        if (name.isNotEmpty) toBmSet.add(name);
      }

      // Bản đồ lớp để tra khối nhanh
      final classKhoiMap = <String, String>{};
      final classNameMap = <String, String>{};
      for (final c in _asMaps(res['classes'])) {
        final lid = (c['lop_id'] ?? c['id'] ?? c['lop_hoc_id'] ?? '').toString().trim();
        final lname = VnEduV2ApiService.cleanApiText(c['ten_lop'] ?? c['ten'] ?? '', maxLen: 40);
        if (lid.isNotEmpty) {
          classNameMap[lid] = lname;
          classKhoiMap[lid] = _extractKhoi(lname, c['khoi_hoc'] ?? c['khoi'] ?? c['khoi_id'], cap);
        }
      }

      // Danh sách GV toàn trường (gộp teachers + teachersExtra)
      for (final g in [..._asMaps(res['teachers']), ..._asMaps(res['teachersExtra'])]) {
        final gid = (g['gv_id'] ?? g['giao_vien_id'] ?? g['id'] ?? '').toString().trim();
        final gname = VnEduV2ApiService.cleanApiText(
          g['ho_ten'] ?? g['ten_gv'] ?? g['full_name'] ?? g['ten'] ?? g['name'] ?? '',
          maxLen: 60,
        );
        if (gid.isEmpty || gname.isEmpty) continue;
        final toBm = VnEduV2ApiService.cleanApiText(
          g['ten_to'] ?? g['to_bo_mon'] ?? g['ten_to_cm'] ?? '',
          maxLen: 50,
        );
        final monChinh = VnEduV2ApiService.cleanApiText(
          g['ten_mon'] ?? g['mon_day'] ?? g['chuyen_mon'] ?? '',
          maxLen: 40,
        );
        if (toBm.isNotEmpty) toBmSet.add(toBm);
        teacherMap.putIfAbsent(
          gid,
          () => _SchoolTeacher(
            gvId: gid,
            name: gname,
            toBoMon: toBm.isNotEmpty ? toBm : 'Chưa phân tổ',
            monChinh: monChinh,
          ),
        );
      }

      // Danh sách dòng PCGD
      for (var i = 0; i < _asMaps(res['pcgd']).length; i++) {
        final p = _asMaps(res['pcgd'])[i];
        final pcgdId = (p['id'] ?? p['pcgd_id'] ?? '').toString().trim();
        final lopId = (p['lop_id'] ?? p['lop_hoc_id'] ?? '').toString().trim();
        final tenLop = VnEduV2ApiService.cleanApiText(
          p['ten_lop'] ?? classNameMap[lopId] ?? '',
          maxLen: 40,
        );
        final monId = (p['mon_id'] ?? p['mon_hoc_id'] ?? '').toString().trim();
        final tenMon = VnEduV2ApiService.cleanApiText(
          p['ten_mon'] ?? p['mon_hoc'] ?? p['ten_mon_hoc'] ?? '',
          maxLen: 50,
        );
        final gvId = (p['gv_id'] ?? p['giao_vien_id'] ?? '').toString().trim();
        final tenGv = VnEduV2ApiService.cleanApiText(
          p['ho_ten'] ?? p['ten_gv'] ?? p['ten_giao_vien'] ?? teacherMap[gvId]?.name ?? '',
          maxLen: 60,
        );
        if (tenLop.isEmpty && tenMon.isEmpty && tenGv.isEmpty) continue;

        final toBm = VnEduV2ApiService.cleanApiText(
          p['ten_to'] ?? p['to_bo_mon'] ?? teacherMap[gvId]?.toBoMon ?? '',
          maxLen: 50,
        );
        if (toBm.isNotEmpty) toBmSet.add(toBm);
        if (tenMon.isNotEmpty) subjectSet.add(tenMon);

        if (gvId.isNotEmpty && tenGv.isNotEmpty) {
          teacherMap.putIfAbsent(
            gvId,
            () => _SchoolTeacher(
              gvId: gvId,
              name: tenGv,
              toBoMon: toBm.isNotEmpty ? toBm : 'Chưa phân tổ',
              monChinh: tenMon,
            ),
          );
        }

        final khoi = classKhoiMap[lopId] ?? _extractKhoi(tenLop, p['khoi_hoc'] ?? p['khoi'], cap);
        final soTiet = _parsePeriods(p['so_tiet_tuan'] ?? p['so_tiet'] ?? p['tiet_tuan']);
        final rowKey = '${cap}_${pcgdId.isNotEmpty ? pcgdId : '${lopId}_${monId}_$i'}';
        if (seenRowKeys.contains(rowKey)) continue;
        seenRowKeys.add(rowKey);

        rows.add(_PcgdRow(
          key: rowKey,
          pcgdId: pcgdId,
          lopId: lopId.isNotEmpty ? lopId : tenLop,
          tenLop: tenLop.isNotEmpty ? tenLop : 'Lớp $lopId',
          khoi: khoi,
          capHoc: cap,
          monId: monId,
          tenMon: tenMon.isNotEmpty ? tenMon : 'Môn học',
          gvId: gvId,
          tenGv: tenGv.isNotEmpty ? tenGv : 'Chưa phân công',
          toBoMon: toBm.isNotEmpty ? toBm : 'Chưa phân tổ',
          soTiet: soTiet,
        ));
      }
    }

    rows.sort((a, b) {
      final cCmp = a.capHoc.compareTo(b.capHoc);
      if (cCmp != 0) return cCmp;
      final kCmp = _khoiSortKey(a.khoi).compareTo(_khoiSortKey(b.khoi));
      if (kCmp != 0) return kCmp;
      final lCmp = a.tenLop.compareTo(b.tenLop);
      if (lCmp != 0) return lCmp;
      return a.tenMon.compareTo(b.tenMon);
    });

    final sortedTeachers = teacherMap.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final sortedToBm = toBmSet.toList()..sort();
    final sortedSubjects = subjectSet.toList()..sort();

    if (!mounted) return;
    setState(() {
      _loading = false;
      _hasLoaded = anyOk || _hasLoaded;
      if (!anyOk && lastErr.isNotEmpty) {
        _error = 'Chưa tải được dữ liệu PCCM: $lastErr';
      }
      _allRows = rows;
      _allTeachers = sortedTeachers;
      _availableToBm = sortedToBm;
      _availableSubjects = sortedSubjects;
      _selectedKhois.clear();
      _selectedClassKeys
        ..clear()
        ..addAll(rows.map((e) => '${e.capHoc}|${e.lopId}'));
      _selectedToBm = '';
      _selectedSubject = '';
      _rowStatusMsg.clear();
      _rowStatusOk.clear();
      if (_fromGvId != null && !sortedTeachers.any((t) => t.gvId == _fromGvId)) {
        _fromGvId = null;
      }
      if (_toGvId != null && !sortedTeachers.any((t) => t.gvId == _toGvId)) {
        _toGvId = null;
      }
    });
    } catch (e) {
      if (mounted && AppSharedDataStore.instance.sessionEpoch == reqEpoch) {
        setState(() {
          _loading = false;
          _error = 'Lỗi tải ma trận PCGD: $e';
        });
      }
    } finally {
      if (mounted && _loading) {
        setState(() => _loading = false);
      }
    }
  }

  List<String> get _availableKhois {
    final s = _allRows.map((e) => e.khoi).toSet().toList();
    s.sort((a, b) => _khoiSortKey(a).compareTo(_khoiSortKey(b)));
    return s;
  }

  List<({String key, String label, String khoi, int capHoc})> get _availableClassesInSelectedKhois {
    final map = <String, ({String key, String label, String khoi, int capHoc})>{};
    for (final r in _allRows) {
      if (_selectedKhois.isNotEmpty && !_selectedKhois.contains(r.khoi)) continue;
      final k = '${r.capHoc}|${r.lopId}';
      map.putIfAbsent(k, () => (key: k, label: r.tenLop, khoi: r.khoi, capHoc: r.capHoc));
    }
    final list = map.values.toList()
      ..sort((a, b) {
        final kCmp = _khoiSortKey(a.khoi).compareTo(_khoiSortKey(b.khoi));
        if (kCmp != 0) return kCmp;
        return a.label.compareTo(b.label);
      });
    return list;
  }

  List<_PcgdRow> get _filteredRows {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _allRows.where((r) {
      if (_selectedKhois.isNotEmpty && !_selectedKhois.contains(r.khoi)) return false;
      final ck = '${r.capHoc}|${r.lopId}';
      if (_selectedClassKeys.isNotEmpty && !_selectedClassKeys.contains(ck)) return false;
      if (_selectedToBm.isNotEmpty && r.toBoMon != _selectedToBm) return false;
      if (_selectedSubject.isNotEmpty && r.tenMon != _selectedSubject) return false;
      if (q.isNotEmpty) {
        final hay = '${r.tenLop} ${r.tenMon} ${r.tenGv} ${r.toBoMon}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  Map<String, _TeacherWorkload> _computeWorkloads(List<_PcgdRow> sourceRows) {
    final totals = <String, int>{};
    final classes = <String, Set<String>>{};
    final subjects = <String, Set<String>>{};
    final names = <String, String>{};
    final toBms = <String, String>{};

    for (final t in _allTeachers) {
      names[t.gvId] = t.name;
      toBms[t.gvId] = t.toBoMon;
    }

    for (final r in sourceRows) {
      if (r.gvId.isEmpty) continue;
      totals[r.gvId] = (totals[r.gvId] ?? 0) + (r.soTiet > 0 ? r.soTiet : 1);
      classes.putIfAbsent(r.gvId, () => <String>{}).add('${r.capHoc}|${r.lopId}');
      subjects.putIfAbsent(r.gvId, () => <String>{}).add(r.tenMon);
      names.putIfAbsent(r.gvId, () => r.tenGv);
      toBms.putIfAbsent(r.gvId, () => r.toBoMon);
    }

    final result = <String, _TeacherWorkload>{};
    for (final gid in totals.keys) {
      result[gid] = _TeacherWorkload(
        gvId: gid,
        name: names[gid] ?? 'GV #$gid',
        toBoMon: toBms[gid] ?? 'Chưa phân tổ',
        totalPeriods: totals[gid] ?? 0,
        classCount: classes[gid]?.length ?? 0,
        subjects: subjects[gid] ?? const {},
      );
    }
    return result;
  }

  void _toggleKhoi(String khoi) {
    setState(() {
      if (_selectedKhois.contains(khoi)) {
        _selectedKhois.remove(khoi);
      } else {
        _selectedKhois.add(khoi);
      }
      _selectedClassKeys
        ..clear()
        ..addAll(_availableClassesInSelectedKhois.map((e) => e.key));
    });
  }

  Future<_SchoolTeacher?> _pickTeacherSheet({
    required String title,
    String? excludeGvId,
  }) async {
    final workloads = _computeWorkloads(_allRows);
    String query = '';

    return showModalBottomSheet<_SchoolTeacher>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final filtered = _allTeachers.where((t) {
              if (excludeGvId != null && t.gvId == excludeGvId) return false;
              if (query.isEmpty) return true;
              final hay = '${t.name} ${t.toBoMon} ${t.monChinh}'.toLowerCase();
              return hay.contains(query.toLowerCase());
            }).toList();

            return SafeArea(
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.72,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                          ),
                          Text('${filtered.length} GV', style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search_rounded, size: 19),
                          hintText: 'Tìm tên giáo viên, tổ CM hoặc môn...',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (v) => setSheetState(() => query = v.trim()),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(child: Text('Không tìm thấy giáo viên phù hợp.'))
                          : ListView.builder(
                              itemCount: filtered.length,
                              itemBuilder: (_, i) {
                                final t = filtered[i];
                                final w = workloads[t.gvId];
                                final periods = w?.totalPeriods ?? 0;
                                final badgeColor = periods > 19
                                    ? Colors.red
                                    : (periods >= 15 ? Colors.green : Colors.blue);
                                return ListTile(
                                  dense: true,
                                  title: Text(t.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  subtitle: Text(
                                    '${t.toBoMon}${t.monChinh.isNotEmpty ? ' • ${t.monChinh}' : ''}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  trailing: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: badgeColor.withOpacity(0.14),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      '$periods tiết',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: badgeColor,
                                      ),
                                    ),
                                  ),
                                  onTap: () => Navigator.pop(ctx, t),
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

  Future<bool> _confirmDialog({
    required String title,
    required String body,
    required String confirmLabel,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: Text(body, style: const TextStyle(fontSize: 13.5, height: 1.4)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(confirmLabel)),
        ],
      ),
    );
    return res == true;
  }

  Future<void> _reassignSingleRow(_PcgdRow row) async {
    final picked = await _pickTeacherSheet(
      title: 'Chọn GV thay thế: Lớp ${row.tenLop} • ${row.tenMon}',
      excludeGvId: row.gvId,
    );
    if (picked == null || !mounted) return;

    final ok = await _confirmDialog(
      title: 'Xác nhận đổi Phân công chuyên môn',
      body: 'Lớp ${row.tenLop} — Môn ${row.tenMon} (HK $_hocKy):\n'
          '• GV hiện tại: ${row.tenGv}\n'
          '• GV mới: ${picked.name} (${picked.toBoMon})\n'
          '• Số tiết/tuần: ${row.soTiet > 0 ? row.soTiet : 'theo khung'}\n\n'
          'Lưu trực tiếp lên vnEdu?',
      confirmLabel: 'Lưu phân công',
    );
    if (!ok || !mounted) return;

    setState(() {
      _runningBatch = true;
      _batchDone = 0;
      _batchTotal = 1;
      _batchLabel = 'Đổi GV lớp ${row.tenLop} • ${row.tenMon}';
    });

    final res = await VnEduV2ApiService.savePcgdSingleAssignment(
      widget.getWebController(),
      pcgdId: row.pcgdId,
      lopId: row.lopId,
      monId: row.monId,
      newGvId: picked.gvId,
      hocKy: _hocKy,
      capHoc: row.capHoc,
      soTiet: row.soTiet,
    );

    if (!mounted) return;
    final success = res['ok'] == true;
    setState(() {
      _runningBatch = false;
      _batchDone = 1;
      if (success) {
        row.gvId = picked.gvId;
        row.tenGv = picked.name;
        _rowStatusOk[row.key] = true;
        _rowStatusMsg[row.key] = 'Đã đổi sang ${picked.name}';
      } else {
        _rowStatusOk[row.key] = false;
        _rowStatusMsg[row.key] = (res['error']?.toString().isNotEmpty == true)
            ? res['error'].toString()
            : 'Chưa lưu được (kiểm tra quyền PCCM trên vnEdu)';
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          success
              ? 'Đã cập nhật PCCM: Lớp ${row.tenLop} (${row.tenMon}) → ${picked.name}.'
              : 'Chưa lưu được thay đổi: ${_rowStatusMsg[row.key]}',
        ),
      ),
    );
  }

  List<_PcgdRow> get _handoverCandidateRows {
    if (_fromGvId == null) return [];
    return _filteredRows.where((r) => r.gvId == _fromGvId).toList();
  }

  Future<void> _executeBulkHandover() async {
    if (_fromGvId == null || _toGvId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng chọn đủ GV bàn giao và GV nhận bàn giao.')),
      );
      return;
    }
    final targets = _handoverCandidateRows
        .where((r) => _handoverCheckedKeys.contains(r.key))
        .toList();
    if (targets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng tích chọn ít nhất 1 lớp–môn cần bàn giao.')),
      );
      return;
    }

    final fromTeacher = _allTeachers.firstWhere(
      (t) => t.gvId == _fromGvId,
      orElse: () => _SchoolTeacher(gvId: _fromGvId!, name: 'GV cũ', toBoMon: '', monChinh: ''),
    );
    final toTeacher = _allTeachers.firstWhere(
      (t) => t.gvId == _toGvId,
      orElse: () => _SchoolTeacher(gvId: _toGvId!, name: 'GV mới', toBoMon: '', monChinh: ''),
    );
    final totalPeriods = targets.fold<int>(0, (s, r) => s + (r.soTiet > 0 ? r.soTiet : 1));

    final ok = await _confirmDialog(
      title: 'Bàn giao PCCM (${targets.length} lớp–môn)',
      body: '• Từ GV: ${fromTeacher.name}\n'
          '• Sang GV: ${toTeacher.name}\n'
          '• Số mục bàn giao: ${targets.length} lớp–môn (~$totalPeriods tiết/tuần)\n\n'
          'Hệ thống sẽ cập nhật lần lượt từng dòng phân công lên vnEdu.',
      confirmLabel: 'Thực hiện bàn giao',
    );
    if (!ok || !mounted) return;

    setState(() {
      _runningBatch = true;
      _cancelRequested = false;
      _batchDone = 0;
      _batchTotal = targets.length;
      _batchLabel = '';
    });

    int successCount = 0;
    int failCount = 0;
    final controller = widget.getWebController();

    for (var i = 0; i < targets.length; i++) {
      if (_cancelRequested || !mounted) break;
      final r = targets[i];
      setState(() {
        _batchDone = i;
        _batchLabel = 'Lớp ${r.tenLop} • ${r.tenMon}';
      });

      final res = await VnEduV2ApiService.savePcgdSingleAssignment(
        controller,
        pcgdId: r.pcgdId,
        lopId: r.lopId,
        monId: r.monId,
        newGvId: toTeacher.gvId,
        hocKy: _hocKy,
        capHoc: r.capHoc,
        soTiet: r.soTiet,
      );

      final itemOk = res['ok'] == true;
      if (itemOk) {
        successCount++;
      } else {
        failCount++;
      }

      if (!mounted) break;
      setState(() {
        if (itemOk) {
          r.gvId = toTeacher.gvId;
          r.tenGv = toTeacher.name;
          _handoverCheckedKeys.remove(r.key);
        }
        _rowStatusOk[r.key] = itemOk;
        _rowStatusMsg[r.key] = itemOk
            ? 'Đã chuyển sang ${toTeacher.name}'
            : (res['error']?.toString().isNotEmpty == true ? res['error'].toString() : 'Lỗi lưu PCCM');
        _batchDone = i + 1;
      });
    }

    if (!mounted) return;
    setState(() {
      _runningBatch = false;
      _batchLabel = '';
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Bàn giao hoàn tất: $successCount/${targets.length} thành công${failCount > 0 ? ', $failCount lỗi' : ''}.',
        ),
      ),
    );
  }

  void _copyWorkloadZalo() {
    final workloads = _computeWorkloads(_filteredRows).values.toList()
      ..sort((a, b) => b.totalPeriods.compareTo(a.totalPeriods));
    final buf = StringBuffer();
    buf.writeln('THỐNG KÊ ĐỊNH MỨC TIẾT PHÂN CÔNG CHUYÊN MÔN — HK $_hocKy');
    buf.writeln('Cấp học: ${_capHocLabel(_selectedCapHoc)} • Tổng: ${_filteredRows.length} phân công / ${workloads.length} GV');
    for (var i = 0; i < workloads.length; i++) {
      final w = workloads[i];
      final flag = w.totalPeriods > 19 ? ' (Vượt)' : (w.totalPeriods < 15 ? ' (Thiếu)' : '');
      buf.writeln('${i + 1}. ${w.name} (${w.toBoMon}): ${w.totalPeriods} tiết/tuần • ${w.classCount} lớp$flag');
    }
    Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã sao chép bảng định mức tiết để dán vào Zalo.')),
    );
  }

  String _escHtml(String s) {
    return s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;');
  }

  Future<void> _exportPcgdExcel() async {
    final rows = _filteredRows;
    if (rows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chưa có dữ liệu PCCM để xuất Excel.')),
      );
      return;
    }
    final workloads = _computeWorkloads(rows).values.toList()
      ..sort((a, b) => b.totalPeriods.compareTo(a.totalPeriods));

    final html = StringBuffer();
    html.writeln('<html><head><meta charset="utf-8"><style>');
    html.writeln('table{border-collapse:collapse;font-family:Arial;font-size:12px}');
    html.writeln('th,td{border:1px solid #888;padding:5px 8px} th{background:#e8eef7;font-weight:bold}');
    html.writeln('</style></head><body>');
    html.writeln('<h3>PHÂN CÔNG CHUYÊN MÔN TOÀN TRƯỜNG — HK $_hocKy (${_escHtml(_capHocLabel(_selectedCapHoc))})</h3>');
    html.writeln('<table><tr><th>STT</th><th>Cấp học</th><th>Khối</th><th>Lớp</th><th>Môn học</th><th>Giáo viên</th><th>Tổ CM</th><th>Số tiết/tuần</th></tr>');
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      html.writeln(
        '<tr><td>${i + 1}</td><td>${_escHtml(_capHocLabel(r.capHoc))}</td><td>${_escHtml(r.khoi)}</td>'
        '<td>${_escHtml(r.tenLop)}</td><td>${_escHtml(r.tenMon)}</td><td>${_escHtml(r.tenGv)}</td>'
        '<td>${_escHtml(r.toBoMon)}</td><td>${r.soTiet}</td></tr>',
      );
    }
    html.writeln('</table><br/><h4>TỔNG HỢP ĐỊNH MỨC TIẾT THEO GIÁO VIÊN</h4>');
    html.writeln('<table><tr><th>STT</th><th>Giáo viên</th><th>Tổ CM</th><th>Số lớp</th><th>Tổng tiết/tuần</th><th>Môn dạy</th></tr>');
    for (var i = 0; i < workloads.length; i++) {
      final w = workloads[i];
      html.writeln(
        '<tr><td>${i + 1}</td><td>${_escHtml(w.name)}</td><td>${_escHtml(w.toBoMon)}</td>'
        '<td>${w.classCount}</td><td>${w.totalPeriods}</td><td>${_escHtml(w.subjects.join(", "))}</td></tr>',
      );
    }
    html.writeln('</table></body></html>');

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/PCCM_ToanTruong_HK$_hocKy.xls');
    final bytes = <int>[0xEF, 0xBB, 0xBF, ...utf8.encode(html.toString())];
    await file.writeAsBytes(bytes, flush: true);
    if (!mounted) return;
    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'Bảng Phân công chuyên môn & Định mức tiết HK $_hocKy (${_capHocLabel(_selectedCapHoc)})',
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = cs.primary;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _buildTopFilterCard(cs, isDark, accent),
        const SizedBox(height: 10),
        _buildModeSelector(cs, accent),
        if (_runningBatch) ...[
          const SizedBox(height: 10),
          _buildProgressCard(accent),
        ],
        const SizedBox(height: 10),
        if (_mode == 0) _buildPcgdMatrixSection(cs, isDark, accent),
        if (_mode == 1) _buildBulkHandoverSection(cs, isDark, accent),
        if (_mode == 2) _buildWorkloadSection(cs, isDark, accent),
        if (_mode == 3) _buildMoetSection(cs, isDark, accent),
      ],
    );
  }

  Widget _buildTopFilterCard(ColorScheme cs, bool isDark, Color accent) {
    final khois = _availableKhois;
    final classes = _availableClassesInSelectedKhois;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.assignment_ind_rounded, color: accent, size: 20),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'Phân công chuyên môn (PCCM) toàn trường',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.8),
                  ),
                ),
                if (_hasLoaded)
                  IconButton(
                    tooltip: 'Xuất Excel PCCM',
                    onPressed: _exportPcgdExcel,
                    icon: const Icon(Icons.table_view_rounded, size: 20),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            // Cấp học (hỗ trợ trường nhiều cấp)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [0, 1, 2, 3].map((cap) {
                return ChoiceChip(
                  label: Text(_capHocLabel(cap), style: const TextStyle(fontSize: 12)),
                  selected: _selectedCapHoc == cap,
                  onSelected: _runningBatch
                      ? null
                      : (_) {
                          setState(() => _selectedCapHoc = cap);
                          _loadMatrix(force: false);
                        },
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 1, label: Text('HK I', style: TextStyle(fontSize: 12))),
                    ButtonSegment(value: 2, label: Text('HK II', style: TextStyle(fontSize: 12))),
                  ],
                  selected: {_hocKy},
                  onSelectionChanged: _runningBatch
                      ? null
                      : (s) {
                          setState(() => _hocKy = s.first);
                          _loadMatrix(force: false);
                        },
                ),
                FilledButton.icon(
                  onPressed: (_loading || _runningBatch) ? null : () => _loadMatrix(force: true),
                  style: FilledButton.styleFrom(backgroundColor: accent),
                  icon: _loading
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.sync_rounded, size: 17),
                  label: Text(_loading ? 'Đang tải...' : 'Tải PCCM toàn trường'),
                ),
              ],
            ),
            if (khois.isNotEmpty && _mode != 3) ...[
              const SizedBox(height: 10),
              const Text('Tích chọn Khối riêng:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  FilterChip(
                    label: const Text('Tất cả khối', style: TextStyle(fontSize: 11.5)),
                    selected: _selectedKhois.isEmpty,
                    onSelected: (_) => setState(() {
                      _selectedKhois.clear();
                      _selectedClassKeys
                        ..clear()
                        ..addAll(_availableClassesInSelectedKhois.map((e) => e.key));
                    }),
                  ),
                  ...khois.map((k) => FilterChip(
                        label: Text('Khối $k', style: const TextStyle(fontSize: 11.5)),
                        selected: _selectedKhois.contains(k),
                        onSelected: (_) => _toggleKhoi(k),
                      )),
                ],
              ),
            ],
            if (classes.isNotEmpty && _mode != 3) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Tích chọn Lớp riêng (${classes.where((c) => _selectedClassKeys.contains(c.key)).length}/${classes.length})',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _selectedClassKeys.addAll(classes.map((e) => e.key));
                    }),
                    child: const Text('Chọn hết', style: TextStyle(fontSize: 11.5)),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      for (final c in classes) {
                        _selectedClassKeys.remove(c.key);
                      }
                    }),
                    child: const Text('Bỏ chọn', style: TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
              Wrap(
                spacing: 5,
                runSpacing: 4,
                children: classes.map((c) {
                  final sel = _selectedClassKeys.contains(c.key);
                  return FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(c.label, style: const TextStyle(fontSize: 11.3)),
                    selected: sel,
                    onSelected: (v) => setState(() {
                      if (v) {
                        _selectedClassKeys.add(c.key);
                      } else {
                        _selectedClassKeys.remove(c.key);
                      }
                    }),
                  );
                }).toList(),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Text(_error!, style: TextStyle(color: cs.error, fontSize: 12))),
                  TextButton(onPressed: widget.onOpenVnEduWeb, child: const Text('Mở vnEdu')),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildModeSelector(ColorScheme cs, Color accent) {
    final modes = [
      (0, 'Bảng PCCM (${_filteredRows.length})', Icons.grid_view_rounded),
      (1, 'Bàn giao GV', Icons.swap_horiz_rounded),
      (2, 'Định mức tiết', Icons.bar_chart_rounded),
      (3, 'MOET & TT25', Icons.cloud_upload_outlined),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: modes.map((m) {
          final active = _mode == m.$1;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              avatar: Icon(m.$3, size: 16, color: active ? cs.onPrimaryContainer : cs.onSurfaceVariant),
              label: Text(m.$2, style: TextStyle(fontSize: 12.2, fontWeight: active ? FontWeight.w700 : FontWeight.w500)),
              selected: active,
              onSelected: _runningBatch ? null : (_) => setState(() => _mode = m.$1),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildProgressCard(Color accent) {
    final progress = _batchTotal > 0 ? (_batchDone / _batchTotal).clamp(0.0, 1.0) : 0.0;
    return Card(
      color: accent.withOpacity(0.08),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Đang lưu PCCM $_batchDone/$_batchTotal: $_batchLabel',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _cancelRequested = true),
                  child: const Text('Dừng', style: TextStyle(color: Colors.red)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: progress),
          ],
        ),
      ),
    );
  }

  Widget _buildPcgdMatrixSection(ColorScheme cs, bool isDark, Color accent) {
    final rows = _filteredRows;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Thanh tìm kiếm + lọc Tổ CM + lọc Môn
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    hintText: 'Tìm nhanh tên GV, lớp hoặc môn học...',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () => setState(() => _searchCtrl.clear()),
                          )
                        : null,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                if (_availableToBm.isNotEmpty || _availableSubjects.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (_availableToBm.isNotEmpty)
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: (_selectedToBm.isEmpty || _availableToBm.contains(_selectedToBm))
                                ? _selectedToBm
                                : '',
                            isDense: true,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Tổ CM',
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            ),
                            items: [
                              const DropdownMenuItem(value: '', child: Text('Tất cả tổ', style: TextStyle(fontSize: 12))),
                              ..._availableToBm.map((t) => DropdownMenuItem(
                                    value: t,
                                    child: Text(t, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                                  )),
                            ],
                            onChanged: (v) => setState(() => _selectedToBm = v ?? ''),
                          ),
                        ),
                      if (_availableToBm.isNotEmpty && _availableSubjects.isNotEmpty)
                        const SizedBox(width: 8),
                      if (_availableSubjects.isNotEmpty)
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: (_selectedSubject.isEmpty || _availableSubjects.contains(_selectedSubject))
                                ? _selectedSubject
                                : '',
                            isDense: true,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Môn học',
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            ),
                            items: [
                              const DropdownMenuItem(value: '', child: Text('Tất cả môn', style: TextStyle(fontSize: 12))),
                              ..._availableSubjects.map((s) => DropdownMenuItem(
                                    value: s,
                                    child: Text(s, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                                  )),
                            ],
                            onChanged: (v) => setState(() => _selectedSubject = v ?? ''),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (rows.isEmpty)
          _emptyBox(
            cs,
            _hasLoaded
                ? 'Không có dòng phân công nào khớp bộ lọc hiện tại.'
                : 'Bấm "Tải PCCM toàn trường" để xem và thay đổi phân công chuyên môn trực tiếp.',
          )
        else ...[
          Text(
            'Hiển thị ${rows.length > 100 ? '100/${rows.length}' : '${rows.length}'} phân công (bấm "Đổi GV" để cập nhật ngay)',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          ...rows.take(100).map((r) {
            final stMsg = _rowStatusMsg[r.key];
            final stOk = _rowStatusOk[r.key] == true;
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                title: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: accent.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        r.tenLop,
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5, color: accent),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        r.tenMon,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (r.soTiet > 0)
                      Text(
                        '${r.soTiet}t',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant),
                      ),
                  ],
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 2),
                    Text(
                      'GV: ${r.tenGv} • ${r.toBoMon}${_selectedCapHoc == 0 ? ' • ${_capHocLabel(r.capHoc)}' : ''}',
                      style: TextStyle(fontSize: 11.8, color: cs.onSurfaceVariant),
                    ),
                    if (stMsg != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          stOk ? '✓ $stMsg' : '✕ $stMsg',
                          style: TextStyle(
                            fontSize: 11.2,
                            fontWeight: FontWeight.w600,
                            color: stOk ? Colors.green.shade700 : cs.error,
                          ),
                        ),
                      ),
                  ],
                ),
                trailing: OutlinedButton(
                  onPressed: _runningBatch ? null : () => _reassignSingleRow(r),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('Đổi GV', style: TextStyle(fontSize: 11.8)),
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildBulkHandoverSection(ColorScheme cs, bool isDark, Color accent) {
    final workloads = _computeWorkloads(_allRows);
    final candidates = _handoverCandidateRows;
    final checkedCount = candidates.where((r) => _handoverCheckedKeys.contains(r.key)).length;
    final checkedPeriods = candidates
        .where((r) => _handoverCheckedKeys.contains(r.key))
        .fold<int>(0, (s, r) => s + (r.soTiet > 0 ? r.soTiet : 1));

    final fromName = _fromGvId == null
        ? 'Chưa chọn GV bàn giao'
        : _allTeachers.firstWhere((t) => t.gvId == _fromGvId, orElse: () => _SchoolTeacher(gvId: _fromGvId!, name: 'GV #$_fromGvId', toBoMon: '', monChinh: '')).name;
    final toName = _toGvId == null
        ? 'Chưa chọn GV nhận bàn giao'
        : _allTeachers.firstWhere((t) => t.gvId == _toGvId, orElse: () => _SchoolTeacher(gvId: _toGvId!, name: 'GV #$_toGvId', toBoMon: '', monChinh: '')).name;
    final toCurrentPeriods = _toGvId != null ? (workloads[_toGvId!]?.totalPeriods ?? 0) : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Bàn giao hàng loạt (Nghỉ thai sản / Ốm / Luân chuyển)',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.2),
                ),
                const SizedBox(height: 10),
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    radius: 16,
                    child: Icon(Icons.person_remove_outlined, size: 17),
                  ),
                  title: const Text('1. GV bàn giao (cũ)', style: TextStyle(fontSize: 12)),
                  subtitle: Text(fromName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  trailing: OutlinedButton(
                    onPressed: (_allTeachers.isEmpty || _runningBatch)
                        ? null
                        : () async {
                            final t = await _pickTeacherSheet(title: 'Chọn GV cần bàn giao lớp');
                            if (t != null && mounted) {
                              setState(() {
                                _fromGvId = t.gvId;
                                _handoverCheckedKeys
                                  ..clear()
                                  ..addAll(_filteredRows.where((r) => r.gvId == t.gvId).map((e) => e.key));
                              });
                            }
                          },
                    child: const Text('Chọn GV'),
                  ),
                ),
                const Divider(height: 12),
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 16,
                    backgroundColor: Colors.green.withOpacity(0.15),
                    child: const Icon(Icons.person_add_alt_1_outlined, size: 17, color: Colors.green),
                  ),
                  title: const Text('2. GV nhận bàn giao (mới)', style: TextStyle(fontSize: 12)),
                  subtitle: Text(
                    _toGvId == null
                        ? toName
                        : '$toName ($toCurrentPeriods → ${toCurrentPeriods + checkedPeriods} tiết/tuần)',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  trailing: OutlinedButton(
                    onPressed: (_allTeachers.isEmpty || _runningBatch)
                        ? null
                        : () async {
                            final t = await _pickTeacherSheet(
                              title: 'Chọn GV nhận bàn giao',
                              excludeGvId: _fromGvId,
                            );
                            if (t != null && mounted) {
                              setState(() => _toGvId = t.gvId);
                            }
                          },
                    child: const Text('Chọn GV'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: (_runningBatch || _fromGvId == null || _toGvId == null || checkedCount == 0)
                        ? null
                        : _executeBulkHandover,
                    style: FilledButton.styleFrom(backgroundColor: accent),
                    icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                    label: Text('Bàn giao $checkedCount lớp–môn (~$checkedPeriods tiết)'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (_fromGvId == null)
          _emptyBox(cs, 'Chọn "GV bàn giao (cũ)" ở trên để hiển thị toàn bộ lớp–môn của giáo viên đó theo Khối/Lớp đang lọc.')
        else if (candidates.isEmpty)
          _emptyBox(cs, 'GV này không có phân công nào trong các Khối/Lớp đang tích chọn.')
        else ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  'Tích chọn lớp–môn cần chuyển ($checkedCount/${candidates.length})',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _handoverCheckedKeys.addAll(candidates.map((e) => e.key))),
                child: const Text('Chọn hết', style: TextStyle(fontSize: 12)),
              ),
              TextButton(
                onPressed: () => setState(() => _handoverCheckedKeys.clear()),
                child: const Text('Bỏ chọn', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          ...candidates.map((r) {
            final checked = _handoverCheckedKeys.contains(r.key);
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: CheckboxListTile(
                dense: true,
                value: checked,
                onChanged: _runningBatch
                    ? null
                    : (v) => setState(() {
                          if (v == true) {
                            _handoverCheckedKeys.add(r.key);
                          } else {
                            _handoverCheckedKeys.remove(r.key);
                          }
                        }),
                title: Text('Lớp ${r.tenLop} — ${r.tenMon}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                subtitle: Text(
                  'Khối ${r.khoi} • ${r.soTiet > 0 ? '${r.soTiet} tiết/tuần' : 'Chưa ghi số tiết'}',
                  style: TextStyle(fontSize: 11.6, color: cs.onSurfaceVariant),
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildWorkloadSection(ColorScheme cs, bool isDark, Color accent) {
    final list = _computeWorkloads(_filteredRows).values.toList()
      ..sort((a, b) => b.totalPeriods.compareTo(a.totalPeriods));
    final overCount = list.where((w) => w.totalPeriods > 19).length;
    final okCount = list.where((w) => w.totalPeriods >= 15 && w.totalPeriods <= 19).length;
    final underCount = list.where((w) => w.totalPeriods < 15).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _statPill('Vượt (>19t)', '$overCount', Colors.red, isDark),
            const SizedBox(width: 8),
            _statPill('Chuẩn (15-19t)', '$okCount', Colors.green, isDark),
            const SizedBox(width: 8),
            _statPill('Thiếu (<15t)', '$underCount', Colors.blue, isDark),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: list.isEmpty ? null : _copyWorkloadZalo,
              icon: const Icon(Icons.copy_rounded, size: 17),
              label: const Text('Copy định mức Zalo'),
            ),
            FilledButton.tonalIcon(
              onPressed: list.isEmpty ? null : _exportPcgdExcel,
              icon: const Icon(Icons.table_view_rounded, size: 17),
              label: const Text('Xuất Excel PCCM'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (list.isEmpty)
          _emptyBox(cs, 'Chưa có dữ liệu định mức tiết. Bấm "Tải PCCM toàn trường" ở trên.')
        else
          ...list.map((w) {
            final color = w.totalPeriods > 19
                ? Colors.red
                : (w.totalPeriods >= 15 ? Colors.green : Colors.blue);
            final ratio = (w.totalPeriods / 24.0).clamp(0.05, 1.0);
            return Card(
              margin: const EdgeInsets.only(bottom: 7),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(w.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.2)),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: color.withOpacity(0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${w.totalPeriods} tiết/tuần',
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.8, color: color),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${w.toBoMon} • ${w.classCount} lớp • ${w.subjects.take(3).join(', ')}',
                      style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 6,
                        color: color,
                        backgroundColor: color.withOpacity(0.14),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildMoetSection(ColorScheme cs, bool isDark, Color accent) {
    final tt25Txt = VnEduV2ApiService.cleanApiText(widget.tt25, maxLen: 220);
    final kcTxt = VnEduV2ApiService.cleanApiText(widget.ketChuyen, maxLen: 220);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Điều hành Chuyên môn & Đồng bộ CSDL ngành (MOET)',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (widget.onOpenSubstituteSearch != null)
                      FilledButton.icon(
                        onPressed: widget.onOpenSubstituteSearch,
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        icon: const Icon(Icons.person_search_rounded, size: 17),
                        label: const Text('Tìm GV dạy thay'),
                      ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(
                        VnEduV2ApiService.kModSoToChuyenMon,
                        'Sổ Tổ chuyên môn',
                      ),
                      icon: const Icon(Icons.menu_book_rounded, size: 17),
                      label: const Text('Sổ Tổ CM'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final r = await VnEduV2ApiService.triggerVnEduExport(
                          widget.getWebController(),
                          callName: 'app.moet.gadt.exportToExcel',
                          extraParams: {'hoc_ky': _hocKy},
                        );
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              r['ok'] == true
                                  ? 'Đang tải Excel Thống kê Giáo án từ vnEdu...'
                                  : 'Chưa xuất được Excel — hãy mở tab vnEdu trước.',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.table_view_rounded, size: 17),
                      label: const Text('Xuất Excel GAĐT'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Đẩy hàng đợi đồng bộ MOET:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: widget.busyParentAction ? null : () => widget.onPushMoet('hoc_sinh', 'Học sinh'),
                      icon: const Icon(Icons.cloud_upload_outlined, size: 17),
                      label: const Text('Đẩy HS'),
                    ),
                    OutlinedButton.icon(
                      onPressed: widget.busyParentAction ? null : () => widget.onPushMoet('giao_vien', 'Giáo viên'),
                      icon: const Icon(Icons.cloud_upload_outlined, size: 17),
                      label: const Text('Đẩy GV'),
                    ),
                    OutlinedButton.icon(
                      onPressed: widget.busyParentAction ? null : () => widget.onPushMoet('ket_qua', 'Kết quả học tập'),
                      icon: const Icon(Icons.cloud_upload_outlined, size: 17),
                      label: const Text('Đẩy KQ học tập'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (tt25Txt.isNotEmpty) ...[
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.bar_chart_rounded, color: Colors.teal),
              title: const Text('Số liệu Thông tư 25', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              subtitle: Text(tt25Txt, style: const TextStyle(fontSize: 11.8)),
            ),
          ),
        ],
        if (kcTxt.isNotEmpty) ...[
          const SizedBox(height: 6),
          Card(
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.sync_alt_rounded, color: Colors.indigo),
              title: const Text('Trạng thái kết chuyển', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              subtitle: Text(kcTxt, style: const TextStyle(fontSize: 11.8)),
            ),
          ),
        ],
      ],
    );
  }

  Widget _statPill(String label, String value, Color color, bool isDark) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(isDark ? 0.18 : 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.28)),
        ),
        child: Column(
          children: [
            Text(value, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: color)),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 11), textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  Widget _emptyBox(ColorScheme cs, String msg) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, color: cs.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Text(msg, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.6)),
            ),
          ],
        ),
      ),
    );
  }
}
