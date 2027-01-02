import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../services/vnedu_v2_api_service.dart';
import '../services/app_shared_data_store.dart';

/// BGH Bản B: Kết chuyển & Nhận xét / Ký số nhanh toàn trường (LBG, Sổ đầu bài/Sổ điểm, Học bạ, Sổ chủ nhiệm)
/// Hỗ trợ đầy đủ:
/// - Tùy chọn theo Cấp học (Tất cả cấp / Tiểu học / THCS / THPT) cho trường liên cấp
/// - Tích chọn Khối & Lớp riêng (cho SĐB, Học bạ) và Tổ CM / Giáo viên riêng (cho LBG)
/// - Nhận xét nhanh hàng loạt + Kiểm tra điều kiện kết chuyển (Dry-run) + Kết chuyển hàng loạt có thanh tiến trình
/// - Chuyển 1 chạm sang hàng đợi Ký số SmartCA
class BghBatchTransferSignTab extends StatefulWidget {
  final InAppWebViewController? Function() getWebController;
  final int hocKy;
  final int defaultCapHoc;
  final List<Map<String, dynamic>> pheDuyetScn;
  final bool busyParentAction;
  final Future<void> Function(String kind, String id, String label) onApproveScn;
  final VoidCallback onOpenVnEduWeb;
  final VoidCallback? onOpenKySoSmartCa;
  final Future<void> Function(String openClass, String title) onOpenVnEduModule;

  const BghBatchTransferSignTab({
    super.key,
    required this.getWebController,
    required this.hocKy,
    required this.defaultCapHoc,
    required this.pheDuyetScn,
    required this.busyParentAction,
    required this.onApproveScn,
    required this.onOpenVnEduWeb,
    this.onOpenKySoSmartCa,
    required this.onOpenVnEduModule,
  });

  @override
  State<BghBatchTransferSignTab> createState() => _BghBatchTransferSignTabState();
}

class _ClassRecord {
  final String id;
  final String name;
  final String khoi;
  final int capHoc;
  final String gvcn;
  final int signedFiles;
  final int pendingHocBa;

  const _ClassRecord({
    required this.id,
    required this.name,
    required this.khoi,
    required this.capHoc,
    required this.gvcn,
    required this.signedFiles,
    required this.pendingHocBa,
  });
}

class _TeacherLbgRecord {
  final String gvId;
  final String lbgId;
  final String name;
  final String toBoMon;
  final int capHoc;
  final bool daNhanXet;
  final String existingNote;

  const _TeacherLbgRecord({
    required this.gvId,
    required this.lbgId,
    required this.name,
    required this.toBoMon,
    required this.capHoc,
    required this.daNhanXet,
    required this.existingNote,
  });
}

class _BatchItemResult {
  final bool ok;
  final bool isDryRun;
  final String message;

  const _BatchItemResult({
    required this.ok,
    required this.isDryRun,
    required this.message,
  });
}

class _BghBatchTransferSignTabState extends State<BghBatchTransferSignTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  // 0: LBG toàn trường | 1: SĐB / Sổ điểm | 2: Học bạ số | 3: Sổ chủ nhiệm
  int _mode = 0;

  // 0 = Tất cả cấp (trường liên cấp), 1 = Tiểu học, 2 = THCS, 3 = THPT
  int _selectedCapHoc = 2;
  int _hocKy = AppSharedDataStore.instance.hocKy;
  int _selectedTuan = 1;

  bool _loading = false;
  bool _hasLoaded = false;
  String? _error;

  bool _smartCaReady = false;
  String _smartCaHint = '';

  // Dữ liệu thô đã chuẩn hóa
  List<_ClassRecord> _allClasses = [];
  List<_TeacherLbgRecord> _allTeachers = [];
  List<int> _availableWeeks = [];
  List<String> _availableToBm = [];

  // Bộ lọc tích chọn đa mục (Multi-select)
  final Set<String> _selectedKhois = {};
  final Set<String> _selectedClassIds = {};
  final Set<String> _selectedToBms = {};
  final Set<String> _selectedTeacherKeys = {};

  // Trạng thái thực thi hàng loạt
  bool _runningBatch = false;
  bool _cancelRequested = false;
  int _batchDone = 0;
  int _batchTotal = 0;
  String _batchCurrentLabel = '';

  // Kết quả theo từng ID (gvId cho LBG, hoặc "docType|lopId" cho SĐB/Học bạ)
  final Map<String, _BatchItemResult> _itemResults = {};

  // Mẫu nhận xét nhanh BGH
  final TextEditingController _lbgCommentCtrl = TextEditingController(
    text: 'Thực hiện đúng PPCT, hồ sơ và tiến độ giảng dạy đảm bảo.',
  );
  final TextEditingController _sdbCommentCtrl = TextEditingController(
    text: 'Đã kiểm tra sổ đầu bài/sổ điểm, thống nhất số liệu và cho phép kết chuyển.',
  );

  static const List<String> _lbgPresets = [
    'Thực hiện đúng PPCT, hồ sơ và tiến độ giảng dạy đảm bảo.',
    'Đã kiểm tra, thống nhất kế hoạch giảng dạy tuần này.',
    'Đảm bảo tiến độ chương trình, lưu ý bổ sung thiết bị dạy học.',
    'Kế hoạch rõ ràng, bám sát chuẩn kiến thức kỹ năng.',
  ];

  static const List<String> _sdbPresets = [
    'Đã kiểm tra sổ đầu bài/sổ điểm, thống nhất số liệu và cho phép kết chuyển.',
    'Hồ sơ đầy đủ, đảm bảo quy chế chuyên môn. Đồng ý kết chuyển ký số.',
    'Thống nhất số liệu đánh giá học kỳ, chuyển ký số điện tử.',
  ];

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
        _allClasses = [];
        _allTeachers = [];
        _itemResults.clear();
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
    if (st.denTuan > 0) {
      _selectedTuan = st.denTuan;
    }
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
  void didUpdateWidget(covariant BghBatchTransferSignTab oldWidget) {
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
    _lbgCommentCtrl.dispose();
    _sdbCommentCtrl.dispose();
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

  int _khoiSortKey(String k) {
    final n = int.tryParse(k);
    return n ?? 99;
  }

  List<Map<String, dynamic>> _asMaps(dynamic raw) {
    if (raw is! List) return [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> _loadData({bool force = false}) async {
    if (_loading) return;
    final int reqEpoch = AppSharedDataStore.instance.sessionEpoch;
    setState(() {
      _loading = true;
      _error = null;
    });

    final controller = widget.getWebController();
    final capsToFetch = _selectedCapHoc == 0 ? <int>[1, 2, 3] : <int>[_selectedCapHoc];

    final classMap = <String, _ClassRecord>{};
    final teacherMap = <String, _TeacherLbgRecord>{};
    final weekSet = <int>{};
    final toBmSet = <String>{};
    bool anyOk = false;
    bool smartCaOk = false;
    String smartCaMsg = '';
    String lastErr = '';

    try {
    for (final cap in capsToFetch) {
      final res = await VnEduV2ApiService.fetchBghBatchTransferData(
        controller,
        hocKy: _hocKy,
        capHoc: cap,
        tuan: _selectedTuan,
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
      if (res['credentialsOk'] == true) {
        smartCaOk = true;
        final cred = res['credentials'];
        final cleanCred = VnEduV2ApiService.cleanApiText(cred, maxLen: 90);
        if (cleanCred.isNotEmpty) smartCaMsg = cleanCred;
      }

      // Tuần học LBG
      for (final w in _asMaps(res['lbgWeeks'])) {
        final rawW = w['tuan'] ?? w['tuan_hoc'] ?? w['so_tuan'] ?? w['id'];
        final wn = int.tryParse(rawW?.toString() ?? '');
        if (wn != null && wn > 0 && wn <= 45) weekSet.add(wn);
      }

      // Tổ bộ môn
      for (final t in _asMaps(res['toBoMon'])) {
        final name = VnEduV2ApiService.cleanApiText(
          t['ten_to'] ?? t['ten'] ?? t['name'] ?? '',
          maxLen: 60,
        );
        if (name.isNotEmpty) toBmSet.add(name);
      }

      // Đếm tệp ký số & học bạ môn phụ theo lớp
      final signedByClass = <String, int>{};
      for (final f in _asMaps(res['kySoFiles'])) {
        final lid = (f['lop_id'] ?? f['lop_hoc_id'] ?? f['ten_lop'] ?? '').toString().trim();
        if (lid.isNotEmpty) signedByClass[lid] = (signedByClass[lid] ?? 0) + 1;
      }
      final pendingHbByClass = <String, int>{};
      for (final hb in _asMaps(res['hocBaMonPhu'])) {
        final lid = (hb['lop_id'] ?? hb['lop_hoc_id'] ?? hb['ten_lop'] ?? '').toString().trim();
        if (lid.isNotEmpty) pendingHbByClass[lid] = (pendingHbByClass[lid] ?? 0) + 1;
      }

      // Danh sách lớp (ưu tiên edu.lop_hoc.getList, bổ sung từ pcgd nếu thiếu)
      final rawClasses = _asMaps(res['classes']);
      for (final c in rawClasses) {
        final id = (c['lop_id'] ?? c['id'] ?? c['lop_hoc_id'] ?? '').toString().trim();
        final name = VnEduV2ApiService.cleanApiText(
          c['ten_lop'] ?? c['ten'] ?? c['name'] ?? '',
          maxLen: 40,
        );
        if (id.isEmpty && name.isEmpty) continue;
        final key = '${cap}_${id.isNotEmpty ? id : name}';
        final khoi = _extractKhoi(name, c['khoi_hoc'] ?? c['khoi'] ?? c['khoi_id'], cap);
        final gvcn = VnEduV2ApiService.cleanApiText(
          c['ten_gvcn'] ?? c['gvcn'] ?? c['ho_ten_gvcn'] ?? '',
          maxLen: 50,
        );
        classMap[key] = _ClassRecord(
          id: id.isNotEmpty ? id : name,
          name: name.isNotEmpty ? name : 'Lớp $id',
          khoi: khoi,
          capHoc: cap,
          gvcn: gvcn,
          signedFiles: signedByClass[id] ?? signedByClass[name] ?? 0,
          pendingHocBa: pendingHbByClass[id] ?? pendingHbByClass[name] ?? 0,
        );
      }

      if (rawClasses.isEmpty) {
        for (final p in _asMaps(res['pcgd'])) {
          final id = (p['lop_id'] ?? p['lop_hoc_id'] ?? '').toString().trim();
          final name = VnEduV2ApiService.cleanApiText(p['ten_lop'] ?? '', maxLen: 40);
          if (id.isEmpty && name.isEmpty) continue;
          final key = '${cap}_${id.isNotEmpty ? id : name}';
          if (classMap.containsKey(key)) continue;
          final khoi = _extractKhoi(name, p['khoi_hoc'] ?? p['khoi'], cap);
          classMap[key] = _ClassRecord(
            id: id.isNotEmpty ? id : name,
            name: name.isNotEmpty ? name : 'Lớp $id',
            khoi: khoi,
            capHoc: cap,
            gvcn: '',
            signedFiles: signedByClass[id] ?? signedByClass[name] ?? 0,
            pendingHocBa: pendingHbByClass[id] ?? pendingHbByClass[name] ?? 0,
          );
        }
      }

      // Danh sách GV LBG (gộp getGiaoVien + getListGiaoVienUyQuyenBGH)
      final combinedLbg = <Map<String, dynamic>>[
        ..._asMaps(res['lbgTeachers']),
        ..._asMaps(res['lbgUyQuyenBgh']),
      ];
      for (final g in combinedLbg) {
        final gvId = (g['gv_id'] ?? g['giao_vien_id'] ?? g['id'] ?? '').toString().trim();
        final lbgId = (g['lbg_id'] ?? g['lich_bao_giang_id'] ?? g['id'] ?? '').toString().trim();
        final name = VnEduV2ApiService.cleanApiText(
          g['ho_ten'] ?? g['ten_gv'] ?? g['full_name'] ?? g['ten'] ?? g['name'] ?? '',
          maxLen: 60,
        );
        if (gvId.isEmpty && name.isEmpty) continue;
        final key = '${cap}_${gvId.isNotEmpty ? gvId : name}';
        if (teacherMap.containsKey(key)) continue;
        final toBm = VnEduV2ApiService.cleanApiText(
          g['ten_to'] ?? g['to_bo_mon'] ?? g['ten_to_cm'] ?? '',
          maxLen: 50,
        );
        if (toBm.isNotEmpty) toBmSet.add(toBm);
        final note = VnEduV2ApiService.cleanApiText(
          g['y_kien_bgh'] ?? g['nhan_xet_bgh'] ?? g['y_kien'] ?? g['nhan_xet'] ?? '',
          maxLen: 120,
        );
        final ttStr = (g['trang_thai_bgh'] ?? g['da_duyet_bgh'] ?? '').toString().toLowerCase();
        final daNx = note.isNotEmpty || ttStr == '1' || ttStr == 'true' || ttStr.contains('đã duyệt');
        teacherMap[key] = _TeacherLbgRecord(
          gvId: gvId.isNotEmpty ? gvId : name,
          lbgId: lbgId.isNotEmpty ? lbgId : gvId,
          name: name.isNotEmpty ? name : 'GV #$gvId',
          toBoMon: toBm.isNotEmpty ? toBm : 'Chưa phân tổ',
          capHoc: cap,
          daNhanXet: daNx,
          existingNote: note,
        );
      }
    }

    final sortedClasses = classMap.values.toList()
      ..sort((a, b) {
        final cCmp = a.capHoc.compareTo(b.capHoc);
        if (cCmp != 0) return cCmp;
        final kCmp = _khoiSortKey(a.khoi).compareTo(_khoiSortKey(b.khoi));
        if (kCmp != 0) return kCmp;
        return a.name.compareTo(b.name);
      });

    final sortedTeachers = teacherMap.values.toList()
      ..sort((a, b) {
        final cCmp = a.capHoc.compareTo(b.capHoc);
        if (cCmp != 0) return cCmp;
        final tCmp = a.toBoMon.compareTo(b.toBoMon);
        if (tCmp != 0) return tCmp;
        return a.name.compareTo(b.name);
      });

    final sortedWeeks = weekSet.toList()..sort();
    final sortedToBm = toBmSet.toList()..sort();

    if (!mounted) return;
    setState(() {
      _loading = false;
      _hasLoaded = anyOk || _hasLoaded;
      if (!anyOk && lastErr.isNotEmpty) {
        _error = 'Chưa tải được dữ liệu: $lastErr';
      }
      _smartCaReady = smartCaOk;
      _smartCaHint = smartCaMsg;
      _allClasses = sortedClasses;
      _allTeachers = sortedTeachers;
      _availableWeeks = sortedWeeks.isNotEmpty ? sortedWeeks : List<int>.generate(35, (i) => i + 1);
      if (!_availableWeeks.contains(_selectedTuan) && _availableWeeks.isNotEmpty) {
        _selectedTuan = _availableWeeks.last;
      }
      _availableToBm = sortedToBm;

      // Mặc định tích chọn tất cả các lớp/GV sau lần tải mới
      _selectedKhois.clear();
      _selectedClassIds
        ..clear()
        ..addAll(sortedClasses.map((e) => '${e.capHoc}|${e.id}'));
      _selectedToBms.clear();
      _selectedTeacherKeys
        ..clear()
        ..addAll(sortedTeachers.map((e) => '${e.capHoc}|${e.gvId}'));
    });
    } catch (e) {
      if (mounted && AppSharedDataStore.instance.sessionEpoch == reqEpoch) {
        setState(() {
          _loading = false;
          _error = 'Lỗi tải dữ liệu chuyển ký hàng loạt: $e';
        });
      }
    } finally {
      if (mounted && _loading) {
        setState(() => _loading = false);
      }
    }
  }

  List<String> get _availableKhois {
    final s = _allClasses.map((e) => e.khoi).toSet().toList();
    s.sort((a, b) => _khoiSortKey(a).compareTo(_khoiSortKey(b)));
    return s;
  }

  List<_ClassRecord> get _visibleClasses {
    if (_selectedKhois.isEmpty) return _allClasses;
    return _allClasses.where((c) => _selectedKhois.contains(c.khoi)).toList();
  }

  List<_ClassRecord> get _checkedClasses {
    return _visibleClasses
        .where((c) => _selectedClassIds.contains('${c.capHoc}|${c.id}'))
        .toList();
  }

  List<_TeacherLbgRecord> get _visibleTeachers {
    if (_selectedToBms.isEmpty) return _allTeachers;
    return _allTeachers.where((t) => _selectedToBms.contains(t.toBoMon)).toList();
  }

  List<_TeacherLbgRecord> get _checkedTeachers {
    return _visibleTeachers
        .where((t) => _selectedTeacherKeys.contains('${t.capHoc}|${t.gvId}'))
        .toList();
  }

  void _toggleKhoiFilter(String khoi) {
    setState(() {
      if (_selectedKhois.contains(khoi)) {
        _selectedKhois.remove(khoi);
      } else {
        _selectedKhois.add(khoi);
      }
      // Đồng bộ chọn tất cả lớp thuộc các khối đang chọn
      _selectedClassIds
        ..clear()
        ..addAll(_visibleClasses.map((e) => '${e.capHoc}|${e.id}'));
    });
  }

  void _toggleToBmFilter(String toBm) {
    setState(() {
      if (_selectedToBms.contains(toBm)) {
        _selectedToBms.remove(toBm);
      } else {
        _selectedToBms.add(toBm);
      }
      _selectedTeacherKeys
        ..clear()
        ..addAll(_visibleTeachers.map((e) => '${e.capHoc}|${e.gvId}'));
    });
  }

  Future<bool> _confirmDialog({
    required String title,
    required String body,
    required String confirmLabel,
    bool isDestructive = false,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: Text(body, style: const TextStyle(fontSize: 13.5, height: 1.4)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: isDestructive
                ? FilledButton.styleFrom(backgroundColor: Colors.red.shade700)
                : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return res == true;
  }

  Future<void> _runBatchLbgComments() async {
    final targets = _checkedTeachers;
    final comment = _lbgCommentCtrl.text.trim();
    if (targets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng tích chọn ít nhất 1 giáo viên.')),
      );
      return;
    }
    if (comment.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng nhập hoặc chọn mẫu nhận xét BGH trước khi gửi.')),
      );
      return;
    }

    final ok = await _confirmDialog(
      title: 'Nhận xét LBG hàng loạt (${targets.length} GV)',
      body: 'Áp dụng cho Tuần $_selectedTuan (HK $_hocKy):\n'
          '• Số giáo viên đã tích chọn: ${targets.length}\n'
          '• Nội dung nhận xét: "$comment"\n\n'
          'Tiếp tục gửi trực tiếp lên hệ thống vnEdu?',
      confirmLabel: 'Gửi ${targets.length} GV',
    );
    if (!ok || !mounted) return;

    setState(() {
      _runningBatch = true;
      _cancelRequested = false;
      _batchDone = 0;
      _batchTotal = targets.length;
      _batchCurrentLabel = '';
    });

    int successCount = 0;
    int failCount = 0;
    final controller = widget.getWebController();

    for (var i = 0; i < targets.length; i++) {
      if (_cancelRequested || !mounted) break;
      final t = targets[i];
      setState(() {
        _batchDone = i;
        _batchCurrentLabel = '${t.name} (${_capHocLabel(t.capHoc)})';
      });

      final res = await VnEduV2ApiService.saveBghLbgBatchComment(
        controller,
        gvId: t.gvId,
        lbgId: t.lbgId,
        tuan: _selectedTuan,
        hocKy: _hocKy,
        capHoc: t.capHoc,
        comment: comment,
      );

      final itemOk = res['ok'] == true;
      if (itemOk) {
        successCount++;
      } else {
        failCount++;
      }
      if (!mounted) break;
      setState(() {
        _itemResults['lbg|${t.capHoc}|${t.gvId}'] = _BatchItemResult(
          ok: itemOk,
          isDryRun: false,
          message: itemOk ? 'Đã lưu nhận xét BGH' : (res['error']?.toString().isNotEmpty == true ? res['error'].toString() : 'Lỗi máy chủ'),
        );
        _batchDone = i + 1;
      });
    }

    if (!mounted) return;
    setState(() {
      _runningBatch = false;
      _batchCurrentLabel = '';
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _cancelRequested
              ? 'Đã dừng: $successCount thành công, $failCount lỗi.'
              : 'Hoàn tất nhận xét LBG Tuần $_selectedTuan: $successCount/${targets.length} thành công${failCount > 0 ? ', $failCount lỗi' : ''}.',
        ),
      ),
    );
  }

  Future<void> _runDryRunCheck(String docType) async {
    final targets = _checkedClasses;
    if (targets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng tích chọn ít nhất 1 lớp để kiểm tra.')),
      );
      return;
    }

    setState(() {
      _runningBatch = true;
      _cancelRequested = false;
      _batchDone = 0;
      _batchTotal = targets.length;
      _batchCurrentLabel = '';
    });

    int readyCount = 0;
    int blockedCount = 0;
    final controller = widget.getWebController();

    for (var i = 0; i < targets.length; i++) {
      if (_cancelRequested || !mounted) break;
      final c = targets[i];
      setState(() {
        _batchDone = i;
        _batchCurrentLabel = 'Kiểm tra lớp ${c.name} (${_capHocLabel(c.capHoc)})';
      });

      final res = await VnEduV2ApiService.checkClassTransferEligibility(
        controller,
        lopId: c.id,
        hocKy: _hocKy,
        capHoc: c.capHoc,
        docType: docType,
      );

      final isReady = res['ready'] == true;
      if (isReady) {
        readyCount++;
      } else {
        blockedCount++;
      }
      final rawMsg = (res['message'] ?? res['error'] ?? '').toString().trim();
      final displayMsg = isReady
          ? (rawMsg.isNotEmpty ? 'Đủ điều kiện ($rawMsg)' : 'Đủ điều kiện kết chuyển')
          : (rawMsg.isNotEmpty ? rawMsg : 'Chưa đủ điều kiện / thiếu dữ liệu');

      if (!mounted) break;
      setState(() {
        _itemResults['$docType|${c.capHoc}|${c.id}'] = _BatchItemResult(
          ok: isReady,
          isDryRun: true,
          message: displayMsg,
        );
        _batchDone = i + 1;
      });
    }

    if (!mounted) return;
    setState(() {
      _runningBatch = false;
      _batchCurrentLabel = '';
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Kiểm tra hoàn tất: $readyCount lớp đủ điều kiện, $blockedCount lớp cần bổ sung.',
        ),
      ),
    );
  }

  Future<void> _runBatchTransfer(String docType) async {
    final targets = _checkedClasses;
    if (targets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng tích chọn ít nhất 1 lớp để kết chuyển.')),
      );
      return;
    }

    final docTitle = docType == 'hoc_ba' ? 'Học bạ số' : 'Sổ đầu bài / Sổ điểm';
    final comment = docType == 'hoc_ba' ? '' : _sdbCommentCtrl.text.trim();
    final classPreview = targets.take(8).map((e) => e.name).join(', ') +
        (targets.length > 8 ? ' và ${targets.length - 8} lớp khác' : '');

    final ok = await _confirmDialog(
      title: 'Kết chuyển $docTitle (${targets.length} lớp)',
      body: 'Học kỳ $_hocKy — Danh sách lớp:\n$classPreview'
          '${comment.isNotEmpty ? '\n\nNhận xét BGH kèm theo:\n"$comment"' : ''}\n\n'
          'Hệ thống sẽ gửi lệnh kết chuyển từng lớp lên vnEdu để sẵn sàng ký số SmartCA.',
      confirmLabel: 'Kết chuyển ${targets.length} lớp',
    );
    if (!ok || !mounted) return;

    setState(() {
      _runningBatch = true;
      _cancelRequested = false;
      _batchDone = 0;
      _batchTotal = targets.length;
      _batchCurrentLabel = '';
    });

    int successCount = 0;
    int failCount = 0;
    final controller = widget.getWebController();

    for (var i = 0; i < targets.length; i++) {
      if (_cancelRequested || !mounted) break;
      final c = targets[i];
      setState(() {
        _batchDone = i;
        _batchCurrentLabel = 'Kết chuyển ${c.name} (${_capHocLabel(c.capHoc)})';
      });

      final res = await VnEduV2ApiService.executeClassBatchTransfer(
        controller,
        lopId: c.id,
        hocKy: _hocKy,
        capHoc: c.capHoc,
        docType: docType,
        bghComment: comment,
      );

      final itemOk = res['ok'] == true;
      if (itemOk) {
        successCount++;
      } else {
        failCount++;
      }

      if (!mounted) break;
      setState(() {
        _itemResults['$docType|${c.capHoc}|${c.id}'] = _BatchItemResult(
          ok: itemOk,
          isDryRun: false,
          message: itemOk
              ? 'Đã kết chuyển thành công'
              : (res['error']?.toString().isNotEmpty == true ? res['error'].toString() : 'Kết chuyển chưa thành công'),
        );
        _batchDone = i + 1;
      });
    }

    if (!mounted) return;
    setState(() {
      _runningBatch = false;
      _batchCurrentLabel = '';
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Kết chuyển $docTitle xong: $successCount/${targets.length} lớp thành công${failCount > 0 ? ', $failCount lỗi' : ''}.',
        ),
      ),
    );
  }

  void _copyBatchReportZalo() {
    final buf = StringBuffer();
    if (_mode == 0) {
      buf.writeln('BÁO CÁO NHẬN XÉT LBG BGH — TUẦN $_selectedTuan (HK $_hocKy)');
      buf.writeln('Cấp học: ${_capHocLabel(_selectedCapHoc)}');
      for (final t in _checkedTeachers) {
        final r = _itemResults['lbg|${t.capHoc}|${t.gvId}'];
        final st = r != null
            ? (r.ok ? '✅ ${r.message}' : '❌ ${r.message}')
            : (t.daNhanXet ? '✅ Đã có nhận xét' : '⏳ Chưa nhận xét');
        buf.writeln('- ${t.name} (${t.toBoMon}): $st');
      }
    } else {
      final docType = _mode == 2 ? 'hoc_ba' : 'sdb';
      final title = _mode == 2 ? 'HỌC BẠ SỐ' : 'SỔ ĐẦU BÀI / SỔ ĐIỂM';
      buf.writeln('BÁO CÁO KẾT CHUYỂN $title — HK $_hocKy');
      buf.writeln('Cấp học: ${_capHocLabel(_selectedCapHoc)}');
      for (final c in _checkedClasses) {
        final r = _itemResults['$docType|${c.capHoc}|${c.id}'];
        final st = r != null
            ? (r.ok ? '✅ ${r.message}' : '⚠️ ${r.message}')
            : '⏳ Chưa kiểm tra';
        buf.writeln('- Lớp ${c.name} (Khối ${c.khoi}): $st');
      }
    }
    Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã sao chép báo cáo kết chuyển / nhận xét để dán vào Zalo.')),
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
        _buildTopControlCard(cs, isDark, accent),
        const SizedBox(height: 10),
        _buildModeSelector(cs, isDark, accent),
        if (_runningBatch) ...[
          const SizedBox(height: 10),
          _buildProgressCard(cs, accent),
        ],
        const SizedBox(height: 10),
        if (_mode == 0) _buildLbgBatchSection(cs, isDark, accent),
        if (_mode == 1) _buildClassTransferSection(cs, isDark, accent, docType: 'sdb'),
        if (_mode == 2) _buildClassTransferSection(cs, isDark, accent, docType: 'hoc_ba'),
        if (_mode == 3) _buildScnApprovalSection(cs, accent),
      ],
    );
  }

  Widget _buildTopControlCard(ColorScheme cs, bool isDark, Color accent) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bolt_rounded, color: accent, size: 20),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'Kết chuyển & Nhận xét / Ký số nhanh toàn trường',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.8),
                  ),
                ),
                if (_hasLoaded)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: (_smartCaReady ? Colors.green : Colors.orange).withOpacity(0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _smartCaReady ? 'SmartCA sẵn sàng' : 'Chưa kiểm SmartCA',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: _smartCaReady ? Colors.green.shade700 : Colors.orange.shade800,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            // Hàng chọn Cấp học (hỗ trợ trường nhiều cấp)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [0, 1, 2, 3].map((cap) {
                final selected = _selectedCapHoc == cap;
                return ChoiceChip(
                  label: Text(_capHocLabel(cap), style: const TextStyle(fontSize: 12)),
                  selected: selected,
                  onSelected: _runningBatch
                      ? null
                      : (_) {
                          setState(() => _selectedCapHoc = cap);
                          _loadData(force: false);
                        },
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
            // Hàng chọn Học kỳ + Tuần LBG + nút Tải dữ liệu + mở SmartCA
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
                          _loadData(force: false);
                        },
                ),
                if (_mode == 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      border: Border.all(color: cs.outlineVariant),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: (_availableWeeks.isNotEmpty
                                ? _availableWeeks
                                : List<int>.generate(35, (i) => i + 1))
                            .contains(_selectedTuan)
                            ? _selectedTuan
                            : (_availableWeeks.isNotEmpty ? _availableWeeks.first : 1),
                        isDense: true,
                        items: (_availableWeeks.isNotEmpty
                                ? _availableWeeks
                                : List<int>.generate(35, (i) => i + 1))
                            .map((w) => DropdownMenuItem(
                                  value: w,
                                  child: Text('Tuần $w', style: const TextStyle(fontSize: 12.5)),
                                ))
                            .toList(),
                        onChanged: _runningBatch
                            ? null
                            : (v) {
                                if (v != null) setState(() => _selectedTuan = v);
                              },
                      ),
                    ),
                  ),
                FilledButton.icon(
                  onPressed: (_loading || _runningBatch) ? null : () => _loadData(force: true),
                  style: FilledButton.styleFrom(backgroundColor: accent),
                  icon: _loading
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.sync_rounded, size: 17),
                  label: Text(_loading ? 'Đang tải...' : 'Tải danh sách'),
                ),
                if (widget.onOpenKySoSmartCa != null)
                  OutlinedButton.icon(
                    onPressed: widget.onOpenKySoSmartCa,
                    icon: const Icon(Icons.draw_rounded, size: 17),
                    label: const Text('Ký số SmartCA'),
                  ),
                if (_hasLoaded)
                  IconButton(
                    tooltip: 'Copy báo cáo Zalo',
                    onPressed: _copyBatchReportZalo,
                    icon: const Icon(Icons.copy_rounded, size: 19),
                  ),
              ],
            ),
            if (_smartCaHint.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Chứng thư số: $_smartCaHint',
                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(_error!, style: TextStyle(color: cs.error, fontSize: 12.2)),
                  ),
                  TextButton(
                    onPressed: widget.onOpenVnEduWeb,
                    child: const Text('Mở vnEdu'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildModeSelector(ColorScheme cs, bool isDark, Color accent) {
    final modes = [
      (0, 'LBG (${_allTeachers.length})', Icons.calendar_month_rounded),
      (1, 'SĐB & Sổ điểm (${_allClasses.length})', Icons.menu_book_rounded),
      (2, 'Học bạ số', Icons.school_rounded),
      (3, 'Sổ CN (${widget.pheDuyetScn.length})', Icons.verified_outlined),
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

  Widget _buildProgressCard(ColorScheme cs, Color accent) {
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
                    'Đang xử lý $_batchDone/$_batchTotal: $_batchCurrentLabel',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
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

  Widget _buildLbgBatchSection(ColorScheme cs, bool isDark, Color accent) {
    final visible = _visibleTeachers;
    final checked = _checkedTeachers;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Khung nhập mẫu nhận xét BGH
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Nhận xét & Duyệt LBG nhanh — Tuần $_selectedTuan',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.2),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _lbgCommentCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Nội dung nhận xét BGH áp dụng cho các GV đã tích chọn',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _lbgPresets.map((p) {
                    return ActionChip(
                      label: Text(
                        p.length > 36 ? '${p.substring(0, 36)}...' : p,
                        style: const TextStyle(fontSize: 11.2),
                      ),
                      onPressed: () => setState(() => _lbgCommentCtrl.text = p),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: (_runningBatch || checked.isEmpty) ? null : _runBatchLbgComments,
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        icon: const Icon(Icons.done_all_rounded, size: 18),
                        label: Text('Gửi nhận xét cho ${checked.length} GV đã chọn'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        // Bộ lọc Tổ CM + nút chọn nhanh GV
        if (_availableToBm.isNotEmpty) ...[
          const Text('Lọc theo Tổ chuyên môn:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.2)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              FilterChip(
                label: const Text('Tất cả tổ', style: TextStyle(fontSize: 11.8)),
                selected: _selectedToBms.isEmpty,
                onSelected: (_) => setState(() {
                  _selectedToBms.clear();
                  _selectedTeacherKeys
                    ..clear()
                    ..addAll(_allTeachers.map((e) => '${e.capHoc}|${e.gvId}'));
                }),
              ),
              ..._availableToBm.map((tb) => FilterChip(
                    label: Text(tb, style: const TextStyle(fontSize: 11.8)),
                    selected: _selectedToBms.contains(tb),
                    onSelected: (_) => _toggleToBmFilter(tb),
                  )),
            ],
          ),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            Expanded(
              child: Text(
                'Tích chọn Giáo viên (${checked.length}/${visible.length})',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
              ),
            ),
            TextButton(
              onPressed: visible.isEmpty
                  ? null
                  : () => setState(() {
                        _selectedTeacherKeys.addAll(visible.map((e) => '${e.capHoc}|${e.gvId}'));
                      }),
              child: const Text('Chọn hết', style: TextStyle(fontSize: 12)),
            ),
            TextButton(
              onPressed: visible.isEmpty
                  ? null
                  : () => setState(() {
                        _selectedTeacherKeys
                          ..removeWhere((k) => visible.any((e) => '${e.capHoc}|${e.gvId}' == k))
                          ..addAll(visible.where((e) => !e.daNhanXet).map((e) => '${e.capHoc}|${e.gvId}'));
                      }),
              child: const Text('Chưa duyệt', style: TextStyle(fontSize: 12)),
            ),
            TextButton(
              onPressed: visible.isEmpty
                  ? null
                  : () => setState(() {
                        for (final e in visible) {
                          _selectedTeacherKeys.remove('${e.capHoc}|${e.gvId}');
                        }
                      }),
              child: const Text('Bỏ chọn', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        if (visible.isEmpty)
          _emptyBox(
            cs,
            _hasLoaded
                ? 'Không tìm thấy giáo viên LBG ở cấp học/tổ đã chọn.'
                : 'Bấm "Tải danh sách" để lấy danh sách giáo viên LBG toàn trường từ vnEdu.',
          )
        else
          ...visible.map((t) {
            final key = '${t.capHoc}|${t.gvId}';
            final isChecked = _selectedTeacherKeys.contains(key);
            final res = _itemResults['lbg|$key'];
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: CheckboxListTile(
                dense: true,
                value: isChecked,
                onChanged: _runningBatch
                    ? null
                    : (v) {
                        setState(() {
                          if (v == true) {
                            _selectedTeacherKeys.add(key);
                          } else {
                            _selectedTeacherKeys.remove(key);
                          }
                        });
                      },
                title: Row(
                  children: [
                    Expanded(
                      child: Text(t.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.2)),
                    ),
                    if (_selectedCapHoc == 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: accent.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _capHocLabel(t.capHoc),
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: accent),
                        ),
                      ),
                  ],
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${t.toBoMon} • ${t.daNhanXet ? 'Đã có nhận xét' : 'Chưa nhận xét'}',
                      style: TextStyle(fontSize: 11.6, color: cs.onSurfaceVariant),
                    ),
                    if (res != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          res.ok ? '✓ ${res.message}' : '✕ ${res.message}',
                          style: TextStyle(
                            fontSize: 11.4,
                            fontWeight: FontWeight.w600,
                            color: res.ok ? Colors.green.shade700 : cs.error,
                          ),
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

  Widget _buildClassTransferSection(
    ColorScheme cs,
    bool isDark,
    Color accent, {
    required String docType,
  }) {
    final isHocBa = docType == 'hoc_ba';
    final khois = _availableKhois;
    final visible = _visibleClasses;
    final checked = _checkedClasses;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isHocBa
                      ? 'Kiểm tra & Kết chuyển Học bạ số — HK $_hocKy'
                      : 'Nhận xét BGH & Kết chuyển Sổ đầu bài / Sổ điểm — HK $_hocKy',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.2),
                ),
                if (!isHocBa) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _sdbCommentCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Nhận xét BGH (tự ghi trước khi kết chuyển nếu có nội dung)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _sdbPresets.map((p) {
                      return ActionChip(
                        label: Text(
                          p.length > 36 ? '${p.substring(0, 36)}...' : p,
                          style: const TextStyle(fontSize: 11.2),
                        ),
                        onPressed: () => setState(() => _sdbCommentCtrl.text = p),
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: (_runningBatch || checked.isEmpty) ? null : () => _runDryRunCheck(docType),
                      icon: const Icon(Icons.fact_check_outlined, size: 17),
                      label: Text('Kiểm tra ${checked.length} lớp'),
                    ),
                    FilledButton.icon(
                      onPressed: (_runningBatch || checked.isEmpty) ? null : () => _runBatchTransfer(docType),
                      style: FilledButton.styleFrom(backgroundColor: accent),
                      icon: const Icon(Icons.send_and_archive_rounded, size: 17),
                      label: Text('Kết chuyển ${checked.length} lớp'),
                    ),
                    if (isHocBa)
                      FilledButton.tonalIcon(
                        onPressed: () => widget.onOpenVnEduModule(
                          VnEduV2ApiService.kModKetChuyenHocBa,
                          'Kết chuyển Học bạ số',
                        ),
                        icon: const Icon(Icons.open_in_new_rounded, size: 16),
                        label: const Text('Mở phân hệ Học bạ'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        // Bộ lọc tích chọn Khối riêng
        if (khois.isNotEmpty) ...[
          const Text('Tích chọn Khối để lọc nhanh:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.2)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              FilterChip(
                label: const Text('Tất cả khối', style: TextStyle(fontSize: 11.8)),
                selected: _selectedKhois.isEmpty,
                onSelected: (_) => setState(() {
                  _selectedKhois.clear();
                  _selectedClassIds
                    ..clear()
                    ..addAll(_allClasses.map((e) => '${e.capHoc}|${e.id}'));
                }),
              ),
              ...khois.map((k) => FilterChip(
                    label: Text('Khối $k', style: const TextStyle(fontSize: 11.8)),
                    selected: _selectedKhois.contains(k),
                    onSelected: (_) => _toggleKhoiFilter(k),
                  )),
            ],
          ),
          const SizedBox(height: 8),
        ],
        // Thanh tiêu đề + chọn/bỏ chọn tất cả Lớp
        Row(
          children: [
            Expanded(
              child: Text(
                'Tích chọn Lớp riêng (${checked.length}/${visible.length} lớp)',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
              ),
            ),
            TextButton(
              onPressed: visible.isEmpty
                  ? null
                  : () => setState(() {
                        _selectedClassIds.addAll(visible.map((e) => '${e.capHoc}|${e.id}'));
                      }),
              child: const Text('Chọn hết', style: TextStyle(fontSize: 12)),
            ),
            TextButton(
              onPressed: visible.isEmpty
                  ? null
                  : () => setState(() {
                        for (final e in visible) {
                          _selectedClassIds.remove('${e.capHoc}|${e.id}');
                        }
                      }),
              child: const Text('Bỏ chọn', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        if (visible.isEmpty)
          _emptyBox(
            cs,
            _hasLoaded
                ? 'Không có lớp nào thuộc cấp học/khối đã chọn.'
                : 'Bấm "Tải danh sách" để lấy toàn bộ khối lớp từ vnEdu.',
          )
        else
          ...visible.map((c) {
            final key = '${c.capHoc}|${c.id}';
            final isChecked = _selectedClassIds.contains(key);
            final res = _itemResults['$docType|$key'];
            final subParts = <String>[
              'Khối ${c.khoi}',
              if (c.gvcn.isNotEmpty) 'GVCN: ${c.gvcn}',
              if (!isHocBa && c.signedFiles > 0) '${c.signedFiles} tệp ký số',
              if (isHocBa && c.pendingHocBa > 0) '${c.pendingHocBa} môn phụ',
            ];
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: CheckboxListTile(
                dense: true,
                value: isChecked,
                onChanged: _runningBatch
                    ? null
                    : (v) {
                        setState(() {
                          if (v == true) {
                            _selectedClassIds.add(key);
                          } else {
                            _selectedClassIds.remove(key);
                          }
                        });
                      },
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Lớp ${c.name}',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.4),
                      ),
                    ),
                    if (_selectedCapHoc == 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: accent.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _capHocLabel(c.capHoc),
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: accent),
                        ),
                      ),
                  ],
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      subParts.join(' • '),
                      style: TextStyle(fontSize: 11.6, color: cs.onSurfaceVariant),
                    ),
                    if (res != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          res.ok
                              ? (res.isDryRun ? '✓ [Kiểm tra] ${res.message}' : '✓ ${res.message}')
                              : (res.isDryRun ? '⚠ [Kiểm tra] ${res.message}' : '✕ ${res.message}'),
                          style: TextStyle(
                            fontSize: 11.4,
                            fontWeight: FontWeight.w600,
                            color: res.ok ? Colors.green.shade700 : (res.isDryRun ? Colors.orange.shade800 : cs.error),
                          ),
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

  Widget _buildScnApprovalSection(ColorScheme cs, Color accent) {
    final list = widget.pheDuyetScn;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Danh sách Sổ chủ nhiệm chờ phê duyệt (${list.length})',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
        ),
        const SizedBox(height: 6),
        if (list.isEmpty)
          _emptyBox(
            cs,
            'Chưa có Sổ chủ nhiệm chờ duyệt (bấm "Tải dữ liệu BGH & Tổ CM" ở Tab Giám sát).',
          )
        else
          ...list.map((it) {
            final id = (it['id'] ?? it['scn_id'] ?? '').toString();
            final title = (it['ten_lop'] ?? it['ho_ten'] ?? 'Sổ chủ nhiệm #$id').toString();
            final sub = (it['gvcn'] ?? it['trang_thai_text'] ?? '').toString();
            return Card(
              margin: const EdgeInsets.only(bottom: 7),
              child: ListTile(
                leading: Icon(Icons.verified_outlined, color: accent),
                title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: sub.isEmpty ? null : Text(sub),
                trailing: FilledButton(
                  onPressed: (widget.busyParentAction || id.isEmpty)
                      ? null
                      : () => widget.onApproveScn('scn', id, title),
                  style: FilledButton.styleFrom(backgroundColor: accent),
                  child: const Text('Duyệt', style: TextStyle(fontSize: 12)),
                ),
              ),
            );
          }),
      ],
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
