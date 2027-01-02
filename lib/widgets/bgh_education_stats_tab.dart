import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../services/app_shared_data_store.dart';
import '../services/extension_storage_service.dart';
import '../services/offline_cache_service.dart';
import '../services/vnedu_v2_api_service.dart';

/// Bản A — Trung tâm Thống kê Giáo dục BGH:
/// - Chọn Cấp học (hỗ trợ trường nhiều cấp: Tất cả / Tiểu học / THCS / THPT)
/// - Tích chọn Khối & Lớp riêng để lọc chéo toàn bộ số liệu, biểu đồ và xuất báo cáo
/// - 3 phân hệ: Giáo dục (Học lực, Hạnh kiểm, Danh hiệu, Lưu ban, Nam/Nữ/Bán trú/Dân tộc/Khu vực, Bộ môn/GV),
///   Chế độ (Hộ nghèo, Cận nghèo, Khuyết tật, Mồ côi thiếu cha/mẹ), Biến động (Chuyển đến, Chuyển đi, Bỏ học)
/// - Tạo biểu đồ trực quan, lọc danh sách HS khớp điều kiện, Copy Zalo & Xuất Excel (.xls)
class BghEducationStatsTab extends StatefulWidget {
  final InAppWebViewController? Function() getWebController;
  final int hocKy;
  final int defaultCapHoc;
  final VoidCallback onOpenVnEduWeb;

  const BghEducationStatsTab({
    super.key,
    required this.getWebController,
    required this.hocKy,
    required this.defaultCapHoc,
    required this.onOpenVnEduWeb,
  });

  @override
  State<BghEducationStatsTab> createState() => _BghEducationStatsTabState();
}

class _BghEducationStatsTabState extends State<BghEducationStatsTab> {
  bool _loadingLocal = true;
  bool _scanningVnEdu = false;
  bool _exporting = false;
  bool _hasDeepScan = false;
  String? _statusMsg;

  // Dữ liệu học sinh đã hợp nhất (OfflineCacheService + Quét sâu vnEdu)
  List<_StatStudent> _allStudents = [];
  List<Map<String, dynamic>> _pcgd = [];
  List<Map<String, dynamic>> _tkDiem = [];

  // Bộ lọc đa cấp & tích chọn Khối / Lớp riêng
  int _selectedCapHoc = 0; // 0: Tất cả cấp, 1: Tiểu học, 2: THCS, 3: THPT
  final Set<int> _selectedGrades = <int>{}; // trống = tất cả khối thuộc cấp đã chọn
  final Set<String> _selectedClasses = <String>{}; // trống = tất cả lớp thuộc khối đã chọn
  String _selectedSubject = '';
  String _selectedTeacher = '';
  String _demoFilter = 'all'; // all | male | female | boarding | ethnic

  // 3 phân hệ con
  String _subView = 'edu'; // edu | regime | movement
  String _regimeDrill = 'all'; // all | poor | near_poor | disability | orphan | boarding
  String _movementDrill = 'all'; // all | active | transfer_in | transfer_out | dropout

  @override
  void initState() {
    super.initState();
    _loadLocalCache();
  }

  String _norm(String s) =>
      s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  int _inferGradeFromClass(String cls) {
    final m = RegExp(r'(\d{1,2})').firstMatch(cls.trim());
    if (m == null) return 0;
    final g = int.tryParse(m.group(1)!) ?? 0;
    return (g >= 1 && g <= 12) ? g : 0;
  }

  int _inferCapFromGrade(int grade) {
    if (grade >= 1 && grade <= 5) return 1;
    if (grade >= 6 && grade <= 9) return 2;
    if (grade >= 10 && grade <= 12) return 3;
    return widget.defaultCapHoc;
  }

  String _capLabel(int cap) {
    if (cap == 1) return 'Tiểu học';
    if (cap == 2) return 'THCS';
    if (cap == 3) return 'THPT';
    return 'Tất cả cấp';
  }

  bool _isTruthy(dynamic v) {
    if (v == null) return false;
    if (v is bool) return v;
    if (v is num) return v != 0;
    final s = v.toString().trim().toLowerCase();
    return s == '1' || s == 'true' || s == 'có' || s == 'co' || s == 'x' || s == 'yes';
  }

  bool _isFemale(String gender) {
    final g = gender.trim().toLowerCase();
    return g == 'nữ' || g == 'nu' || g == 'f' || g == 'female' || g == '0';
  }

  bool _isEthnicMinority(String danToc) {
    final dt = danToc.trim().toLowerCase();
    if (dt.isEmpty) return false;
    return !dt.contains('kinh');
  }

  String _normalizeRating(dynamic raw) {
    final s = (raw ?? '').toString().trim().toLowerCase();
    if (s.isEmpty) return '';
    if (s.contains('chưa đạt') || s.contains('chua dat') || s == 'cđ' || s == 'cd' || s.contains('yếu') || s.contains('kém')) {
      return 'Chưa đạt';
    }
    if (s.contains('tốt') || s.contains('tot') || s.contains('giỏi') || s.contains('gioi') || s == 't' || s == 'g') {
      return 'Tốt';
    }
    if (s.contains('khá') || s.contains('kha') || s == 'k') {
      return 'Khá';
    }
    if (s.contains('đạt') || s.contains('dat') || s.contains('trung bình') || s == 'đ' || s == 'tb') {
      return 'Đạt';
    }
    return '';
  }

  String _normalizeTitle(dynamic raw) {
    final s = (raw ?? '').toString().trim().toLowerCase();
    if (s.isEmpty) return '';
    if (s.contains('xuất sắc') || s.contains('xuat sac') || s == 'hsxs') return 'Xuất sắc';
    if (s.contains('giỏi') || s.contains('gioi') || s == 'hsg') return 'Giỏi';
    if (s.contains('tiên tiến') || s.contains('tien tien') || s == 'hstt') return 'Tiên tiến';
    return '';
  }

  String _normalizeMovement(Map<String, dynamic> m) {
    final raw = (m['trang_thai_text'] ??
            m['tinh_trang_text'] ??
            m['ten_trang_thai'] ??
            m['trang_thai'] ??
            m['tinh_trang'] ??
            '')
        .toString()
        .trim()
        .toLowerCase();
    if (raw.contains('chuyển đi') || raw.contains('chuyen di') || raw == 'chuyen_di' || raw == '2') {
      return 'transfer_out';
    }
    if (raw.contains('bỏ học') ||
        raw.contains('bo hoc') ||
        raw.contains('thôi học') ||
        raw.contains('thoi hoc') ||
        raw.contains('nghỉ học') ||
        raw == 'bo_hoc' ||
        raw == '3') {
      return 'dropout';
    }
    if (raw.contains('chuyển đến') || raw.contains('chuyen den') || raw == 'chuyen_den' || _isTruthy(m['chuyen_den'])) {
      return 'transfer_in';
    }
    return 'active';
  }

  Future<void> _loadLocalCache() async {
    setState(() => _loadingLocal = true);
    try {
      final dash = await OfflineCacheService(ExtensionStorageService()).loadDashboardData();
      final list = <_StatStudent>[];
      for (final s in dash.students) {
        final grade = _inferGradeFromClass(s.lop);
        final cap = _inferCapFromGrade(grade);
        final fatherMissing = s.hoTenBo.trim().isEmpty && s.hoTenMe.trim().isNotEmpty;
        final motherMissing = s.hoTenMe.trim().isEmpty && s.hoTenBo.trim().isNotEmpty;
        final bothMissingWithGuardian =
            s.hoTenBo.trim().isEmpty && s.hoTenMe.trim().isEmpty && s.nguoiGiamHo.trim().isNotEmpty;
        list.add(_StatStudent(
          name: s.hoTen.trim(),
          className: s.lop.trim(),
          grade: grade,
          capHoc: cap,
          isFemale: _isFemale(s.gioiTinh),
          danToc: s.danToc.trim(),
          khuVuc: s.diaChi.trim(),
          isBoarding: s.isBoarding,
          hocLuc: '',
          hanhKiem: '',
          danhHieu: '',
          isLuuBan: false,
          isPoor: false,
          isNearPoor: false,
          isDisability: false,
          isOrphan: fatherMissing || motherMissing || bothMissingWithGuardian,
          orphanNote: bothMissingWithGuardian
              ? 'Thiếu thông tin cha & mẹ (có giám hộ)'
              : (fatherMissing
                  ? 'Thiếu thông tin cha'
                  : (motherMissing ? 'Thiếu thông tin mẹ' : '')),
          movement: 'active',
          movementNote: '',
        ));
      }
      final st = AppSharedDataStore.instance;
      final cachedPcgd = (st.bghDashboardData['pcgd'] is List)
          ? (st.bghDashboardData['pcgd'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];
      final cachedTk = (st.bghDashboardData['tkNhapDiem'] is List)
          ? (st.bghDashboardData['tkNhapDiem'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];

      if (!mounted) return;
      setState(() {
        _allStudents = list;
        _pcgd = cachedPcgd;
        _tkDiem = cachedTk;
        _loadingLocal = false;
        final caps = _availableCaps();
        if (caps.length == 1) {
          _selectedCapHoc = caps.first;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _loadingLocal = false);
    }
  }

  Future<void> _scanDeepFromVnEdu() async {
    setState(() {
      _scanningVnEdu = true;
      _statusMsg = null;
    });
    final queryCap = _selectedCapHoc > 0 ? _selectedCapHoc : widget.defaultCapHoc;
    final res = await VnEduV2ApiService.fetchBghEducationStatistics(
      widget.getWebController(),
      hocKy: widget.hocKy,
      capHoc: queryCap,
      force: true,
    );
    if (!mounted) return;
    if (res['ok'] != true) {
      setState(() {
        _scanningVnEdu = false;
        _statusMsg = (res['error'] ?? 'Chưa kết nối được phiên vnEdu — hãy mở tab vnEdu trước.').toString();
      });
      return;
    }

    final rawStudents = (res['students'] is List)
        ? (res['students'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : <Map<String, dynamic>>[];
    final rawBanTru = (res['banTru'] is List)
        ? (res['banTru'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : <Map<String, dynamic>>[];
    final rawKv = (res['khuVuc'] is List)
        ? (res['khuVuc'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : <Map<String, dynamic>>[];
    final rawPcgd = (res['pcgd'] is List)
        ? (res['pcgd'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : <Map<String, dynamic>>[];
    final rawTk = (res['tkDiem'] is List)
        ? (res['tkDiem'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : <Map<String, dynamic>>[];

    final kvLookup = <String, String>{};
    for (final kv in rawKv) {
      final id = (kv['id'] ?? kv['ma'] ?? '').toString();
      final name = (kv['ten'] ?? kv['name'] ?? kv['ten_khu_vuc'] ?? '').toString();
      if (id.isNotEmpty && name.isNotEmpty) kvLookup[id] = name;
    }

    final banTruKeys = <String>{};
    for (final bt in rawBanTru) {
      final n = _norm((bt['ho_ten'] ?? bt['ten'] ?? '').toString());
      if (n.isNotEmpty) banTruKeys.add(n);
    }

    if (rawStudents.isNotEmpty) {
      final merged = <_StatStudent>[];
      for (final m in rawStudents) {
        final name = (m['ho_ten'] ?? m['ten'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        final cls = (m['ten_lop'] ?? m['lop'] ?? m['ten_lop_hoc'] ?? '').toString().trim();
        final grade = int.tryParse((m['khoi'] ?? m['khoi_id'] ?? '').toString()) ??
            _inferGradeFromClass(cls);
        final cap = _inferCapFromGrade(grade);
        final gender = (m['gioi_tinh_text'] ?? m['gioi_tinh'] ?? '').toString();
        final danToc = (m['ten_dan_toc'] ?? m['dan_toc'] ?? '').toString().trim();
        final kvRaw = (m['ten_khu_vuc'] ?? m['khu_vuc'] ?? m['cho_o_hien_nay'] ?? m['dia_chi'] ?? '').toString().trim();
        final khuVuc = kvLookup[kvRaw] ?? kvRaw;
        final isBoarding = _isTruthy(m['ban_tru']) ||
            _isTruthy(m['is_ban_tru']) ||
            banTruKeys.contains(_norm(name));
        final hoTenBo = (m['ho_ten_bo'] ?? m['ten_bo'] ?? '').toString().trim();
        final hoTenMe = (m['ho_ten_me'] ?? m['ten_me'] ?? '').toString().trim();
        final isPoor = _isTruthy(m['ho_ngheo']) || _isTruthy(m['la_ho_ngheo']) ||
            (m['dien_chinh_sach'] ?? '').toString().toLowerCase().contains('hộ nghèo');
        final isNearPoor = _isTruthy(m['can_ngheo']) || _isTruthy(m['ho_can_ngheo']) ||
            (m['dien_chinh_sach'] ?? '').toString().toLowerCase().contains('cận nghèo');
        final isDisability = _isTruthy(m['khuyet_tat']) || _isTruthy(m['hs_khuyet_tat']) ||
            (m['loai_khuyet_tat'] ?? '').toString().trim().isNotEmpty;
        final explicitOrphan = _isTruthy(m['mo_coi']) ||
            _isTruthy(m['mo_coi_cha']) ||
            _isTruthy(m['mo_coi_me']) ||
            (m['dien_chinh_sach'] ?? '').toString().toLowerCase().contains('mồ côi');
        final missingFather = hoTenBo.isEmpty && hoTenMe.isNotEmpty;
        final missingMother = hoTenMe.isEmpty && hoTenBo.isNotEmpty;
        final isOrphan = explicitOrphan || missingFather || missingMother;
        final orphanNote = explicitOrphan
            ? 'Diện mồ côi trên vnEdu'
            : (missingFather
                ? 'Thiếu thông tin cha'
                : (missingMother ? 'Thiếu thông tin mẹ' : ''));
        final hl = _normalizeRating(m['hoc_luc'] ?? m['ket_qua_hoc_tap'] ?? m['xl_hl']);
        final hk = _normalizeRating(m['hanh_kiem'] ?? m['ket_qua_ren_luyen'] ?? m['xl_hk']);
        final dh = _normalizeTitle(m['danh_hieu'] ?? m['khen_thuong']);
        final luuBanRaw = (m['len_lop'] ?? m['luu_ban'] ?? m['ket_qua_len_lop'] ?? '').toString().toLowerCase();
        final isLuuBan = _isTruthy(m['luu_ban']) ||
            luuBanRaw.contains('lưu ban') ||
            luuBanRaw.contains('ở lại') ||
            luuBanRaw.contains('không được lên lớp');
        final movement = _normalizeMovement(m);
        final movementNote = (m['ly_do_nghi'] ?? m['ngay_chuyen'] ?? m['ghi_chu'] ?? '').toString().trim();

        merged.add(_StatStudent(
          name: name,
          className: cls,
          grade: grade,
          capHoc: cap,
          isFemale: _isFemale(gender),
          danToc: danToc,
          khuVuc: khuVuc,
          isBoarding: isBoarding,
          hocLuc: hl,
          hanhKiem: hk,
          danhHieu: dh,
          isLuuBan: isLuuBan,
          isPoor: isPoor,
          isNearPoor: isNearPoor,
          isDisability: isDisability,
          isOrphan: isOrphan,
          orphanNote: orphanNote,
          movement: movement,
          movementNote: movementNote,
        ));
      }
      _allStudents = merged;
    } else if (banTruKeys.isNotEmpty && _allStudents.isNotEmpty) {
      // Nếu edu.hoc_sinh.search trả rỗng (phân quyền), vẫn cập nhật cờ bán trú vào danh sách cục bộ
      _allStudents = _allStudents.map((s) {
        if (!s.isBoarding && banTruKeys.contains(_norm(s.name))) {
          return s.copyWith(isBoarding: true);
        }
        return s;
      }).toList();
    }

    setState(() {
      _scanningVnEdu = false;
      _hasDeepScan = true;
      if (rawPcgd.isNotEmpty) _pcgd = rawPcgd;
      if (rawTk.isNotEmpty) _tkDiem = rawTk;
      _statusMsg = rawStudents.isNotEmpty
          ? 'Đã quét sâu ${rawStudents.length} hồ sơ học sinh từ vnEdu (${_capLabel(queryCap)} • HK ${widget.hocKy}).'
          : 'Đang dùng ${_allStudents.length} HS đã đồng bộ cục bộ (tài khoản không trả DS đầy đủ từ hoc_sinh.search).';
    });
  }

  List<int> _availableCaps() {
    final s = <int>{};
    for (final st in _allStudents) {
      if (st.capHoc >= 1 && st.capHoc <= 3) s.add(st.capHoc);
    }
    final list = s.toList()..sort();
    return list;
  }

  List<int> _availableGrades() {
    final s = <int>{};
    for (final st in _allStudents) {
      if (_selectedCapHoc > 0 && st.capHoc != _selectedCapHoc) continue;
      if (st.grade > 0) s.add(st.grade);
    }
    final list = s.toList()..sort();
    return list;
  }

  List<String> _availableClasses() {
    final s = <String>{};
    for (final st in _allStudents) {
      if (_selectedCapHoc > 0 && st.capHoc != _selectedCapHoc) continue;
      if (_selectedGrades.isNotEmpty && !_selectedGrades.contains(st.grade)) continue;
      if (st.className.isNotEmpty) s.add(st.className);
    }
    final list = s.toList()..sort();
    return list;
  }

  List<String> _availableSubjects() {
    final s = <String>{};
    for (final r in _pcgd) {
      final m = (r['ten_mon'] ?? r['mon_hoc'] ?? '').toString().trim();
      if (m.isNotEmpty) s.add(m);
    }
    final list = s.toList()..sort();
    return list;
  }

  List<String> _availableTeachers() {
    final s = <String>{};
    for (final r in _pcgd) {
      if (_selectedSubject.isNotEmpty) {
        final m = (r['ten_mon'] ?? r['mon_hoc'] ?? '').toString().trim();
        if (m != _selectedSubject) continue;
      }
      final gv = (r['ho_ten'] ?? r['ten_gv'] ?? r['giao_vien'] ?? '').toString().trim();
      if (gv.isNotEmpty) s.add(gv);
    }
    final list = s.toList()..sort();
    return list;
  }

  Set<String>? _classesAllowedByPcgdFilter() {
    if (_selectedSubject.isEmpty && _selectedTeacher.isEmpty) return null;
    final set = <String>{};
    for (final r in _pcgd) {
      final mon = (r['ten_mon'] ?? r['mon_hoc'] ?? '').toString().trim();
      final gv = (r['ho_ten'] ?? r['ten_gv'] ?? r['giao_vien'] ?? '').toString().trim();
      if (_selectedSubject.isNotEmpty && mon != _selectedSubject) continue;
      if (_selectedTeacher.isNotEmpty && gv != _selectedTeacher) continue;
      final cls = (r['ten_lop'] ?? r['lop'] ?? '').toString().trim();
      if (cls.isNotEmpty) set.add(_norm(cls));
    }
    return set;
  }

  List<_StatStudent> _filteredStudents() {
    final pcgdClasses = _classesAllowedByPcgdFilter();
    return _allStudents.where((st) {
      if (_selectedCapHoc > 0 && st.capHoc != _selectedCapHoc) return false;
      if (_selectedGrades.isNotEmpty && !_selectedGrades.contains(st.grade)) return false;
      if (_selectedClasses.isNotEmpty && !_selectedClasses.contains(st.className)) return false;
      if (pcgdClasses != null && !pcgdClasses.contains(_norm(st.className))) return false;
      if (_demoFilter == 'male' && st.isFemale) return false;
      if (_demoFilter == 'female' && !st.isFemale) return false;
      if (_demoFilter == 'boarding' && !st.isBoarding) return false;
      if (_demoFilter == 'ethnic' && !_isEthnicMinority(st.danToc)) return false;
      return true;
    }).toList();
  }

  String _scopeDescription() {
    final parts = <String>[_capLabel(_selectedCapHoc)];
    if (_selectedGrades.isNotEmpty) {
      final g = _selectedGrades.toList()..sort();
      parts.add('Khối ${g.join(",")}');
    }
    if (_selectedClasses.isNotEmpty) {
      final c = _selectedClasses.toList()..sort();
      parts.add('Lớp ${c.take(5).join(",")}${c.length > 5 ? " (+${c.length - 5})" : ""}');
    }
    if (_selectedSubject.isNotEmpty) parts.add('Môn $_selectedSubject');
    if (_selectedTeacher.isNotEmpty) parts.add('GV $_selectedTeacher');
    return parts.join(' • ');
  }

  Future<void> _copySummaryZalo(List<_StatStudent> list) async {
    final st = AppSharedDataStore.instance;
    final school = st.effectiveSchoolName.isNotEmpty ? st.effectiveSchoolName : 'NHÀ TRƯỜNG';
    final total = list.length;
    final female = list.where((e) => e.isFemale).length;
    final male = total - female;
    final boarding = list.where((e) => e.isBoarding).length;
    final ethnic = list.where((e) => _isEthnicMinority(e.danToc)).length;
    final poor = list.where((e) => e.isPoor).length;
    final nearPoor = list.where((e) => e.isNearPoor).length;
    final disability = list.where((e) => e.isDisability).length;
    final orphan = list.where((e) => e.isOrphan).length;
    final transferIn = list.where((e) => e.movement == 'transfer_in').length;
    final transferOut = list.where((e) => e.movement == 'transfer_out').length;
    final dropout = list.where((e) => e.movement == 'dropout').length;

    final buf = StringBuffer()
      ..writeln('THỐNG KÊ GIÁO DỤC — $school (HK ${widget.hocKy})')
      ..writeln('Phạm vi: ${_scopeDescription()}')
      ..writeln('- Tổng sĩ số: $total HS (Nam: $male • Nữ: $female)')
      ..writeln('- Bán trú: $boarding HS • Dân tộc thiểu số: $ethnic HS')
      ..writeln('- Chế độ: Nghèo $poor • Cận nghèo $nearPoor • Khuyết tật $disability • Mồ côi/thiếu cha mẹ $orphan')
      ..writeln('- Biến động: Chuyển đến $transferIn • Chuyển đi $transferOut • Bỏ học $dropout');

    final hlCounts = _countByField(list.map((e) => e.hocLuc));
    if (hlCounts.isNotEmpty) {
      buf.writeln('- Học lực: Tốt ${hlCounts['Tốt'] ?? 0} • Khá ${hlCounts['Khá'] ?? 0} • Đạt ${hlCounts['Đạt'] ?? 0} • CĐ ${hlCounts['Chưa đạt'] ?? 0}');
    }
    final hkCounts = _countByField(list.map((e) => e.hanhKiem));
    if (hkCounts.isNotEmpty) {
      buf.writeln('- Rèn luyện: Tốt ${hkCounts['Tốt'] ?? 0} • Khá ${hkCounts['Khá'] ?? 0} • Đạt ${hkCounts['Đạt'] ?? 0} • CĐ ${hkCounts['Chưa đạt'] ?? 0}');
    }

    await Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã copy bảng Thống kê giáo dục để dán vào Zalo!'),
        backgroundColor: Color(0xFF059669),
      ),
    );
  }

  Future<void> _exportExcelReport(List<_StatStudent> list) async {
    if (_exporting || list.isEmpty) return;
    setState(() => _exporting = true);
    try {
      final st = AppSharedDataStore.instance;
      final school = st.effectiveSchoolName.isNotEmpty ? st.effectiveSchoolName : 'Nha_Truong';
      String esc(String s) => s
          .replaceAll('&', '&amp;')
          .replaceAll('<', '&lt;')
          .replaceAll('>', '&gt;');

      final byClass = <String, List<_StatStudent>>{};
      for (final s in list) {
        final k = s.className.isEmpty ? 'Chưa phân lớp' : s.className;
        byClass.putIfAbsent(k, () => []).add(s);
      }
      final classNames = byClass.keys.toList()..sort();

      final buf = StringBuffer()
        ..writeln('<html xmlns:o="urn:schemas-microsoft-com:office:office" xmlns:x="urn:schemas-microsoft-com:office:excel">')
        ..writeln('<head><meta charset="utf-8"><style>')
        ..writeln('table{border-collapse:collapse;font-family:Times New Roman,serif;font-size:12pt}')
        ..writeln('th,td{border:1px solid #333;padding:4px 8px} th{background:#e2e8f0;font-weight:bold}')
        ..writeln('</style></head><body>')
        ..writeln('<h3>THỐNG KÊ GIÁO DỤC — ${esc(school)} (HK ${widget.hocKy})</h3>')
        ..writeln('<p>Phạm vi: ${esc(_scopeDescription())} | Tổng: ${list.length} HS</p>')
        ..writeln('<table><thead><tr>')
        ..writeln('<th>Lớp</th><th>Sĩ số</th><th>Nam</th><th>Nữ</th><th>Bán trú</th><th>DTTS</th>')
        ..writeln('<th>Nghèo</th><th>Cận nghèo</th><th>Khuyết tật</th><th>Mồ côi</th>')
        ..writeln('<th>Chuyển đến</th><th>Chuyển đi</th><th>Bỏ học</th>')
        ..writeln('</tr></thead><tbody>');

      for (final cls in classNames) {
        final items = byClass[cls]!;
        final female = items.where((e) => e.isFemale).length;
        final male = items.length - female;
        final bt = items.where((e) => e.isBoarding).length;
        final dt = items.where((e) => _isEthnicMinority(e.danToc)).length;
        final p = items.where((e) => e.isPoor).length;
        final np = items.where((e) => e.isNearPoor).length;
        final dis = items.where((e) => e.isDisability).length;
        final orp = items.where((e) => e.isOrphan).length;
        final tin = items.where((e) => e.movement == 'transfer_in').length;
        final tout = items.where((e) => e.movement == 'transfer_out').length;
        final drp = items.where((e) => e.movement == 'dropout').length;
        buf.writeln(
          '<tr><td>${esc(cls)}</td><td>${items.length}</td><td>$male</td><td>$female</td>'
          '<td>$bt</td><td>$dt</td><td>$p</td><td>$np</td><td>$dis</td><td>$orp</td>'
          '<td>$tin</td><td>$tout</td><td>$drp</td></tr>',
        );
      }
      buf
        ..writeln('</tbody></table>')
        ..writeln('</body></html>');

      final dir = await getTemporaryDirectory();
      final now = DateTime.now();
      final stamp = '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
      final file = File('${dir.path}/ThongKe_GiaoDuc_HK${widget.hocKy}_$stamp.xls');
      await file.writeAsString('\uFEFF${buf.toString()}');
      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'Thống kê giáo dục (${_scopeDescription()})',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi xuất Excel: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Map<String, int> _countByField(Iterable<String> values) {
    final m = <String, int>{};
    for (final v in values) {
      if (v.trim().isEmpty) continue;
      m[v] = (m[v] ?? 0) + 1;
    }
    return m;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = cs.primary;

    final caps = _availableCaps();
    final grades = _availableGrades();
    final classes = _availableClasses();
    final subjects = _availableSubjects();
    final teachers = _availableTeachers();
    final filtered = _filteredStudents();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // ── Card 1: Điều khiển quét, chọn Cấp học, tích chọn Khối & Lớp riêng ──
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.pie_chart_rounded, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Thống kê Giáo dục BGH (HK ${widget.hocKy})',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                      ),
                    ),
                    if (_hasDeepScan)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.green.withOpacity(0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Live vnEdu',
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.green),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _scanningVnEdu ? null : _scanDeepFromVnEdu,
                      style: FilledButton.styleFrom(backgroundColor: accent),
                      icon: _scanningVnEdu
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.cloud_sync_rounded, size: 17),
                      label: Text(_scanningVnEdu ? 'Đang quét...' : 'Quét sâu vnEdu'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: filtered.isEmpty ? null : () => _copySummaryZalo(filtered),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Copy Zalo'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: filtered.isEmpty || _exporting ? null : () => _exportExcelReport(filtered),
                      icon: const Icon(Icons.table_view_rounded, size: 16),
                      label: Text(_exporting ? 'Đang xuất...' : 'Xuất Excel'),
                    ),
                  ],
                ),
                if (_statusMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(_statusMsg!, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ],
                const SizedBox(height: 10),
                // Chọn Cấp học (hỗ trợ trường nhiều cấp)
                const Text('Cấp học:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    ChoiceChip(
                      label: Text('Tất cả (${_allStudents.length})', style: const TextStyle(fontSize: 11.5)),
                      visualDensity: VisualDensity.compact,
                      selected: _selectedCapHoc == 0,
                      onSelected: (_) => setState(() {
                        _selectedCapHoc = 0;
                        _selectedGrades.clear();
                        _selectedClasses.clear();
                      }),
                    ),
                    for (final c in (caps.isEmpty ? const [1, 2, 3] : caps))
                      ChoiceChip(
                        label: Text(_capLabel(c), style: const TextStyle(fontSize: 11.5)),
                        visualDensity: VisualDensity.compact,
                        selected: _selectedCapHoc == c,
                        onSelected: (_) => setState(() {
                          _selectedCapHoc = c;
                          _selectedGrades.clear();
                          _selectedClasses.clear();
                        }),
                      ),
                  ],
                ),
                if (grades.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Text('Tích chọn Khối:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                      const Spacer(),
                      if (_selectedGrades.isNotEmpty)
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () => setState(() {
                            _selectedGrades.clear();
                            _selectedClasses.clear();
                          }),
                          child: const Text('Bỏ lọc khối', style: TextStyle(fontSize: 11.5)),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: grades.map((g) {
                      final sel = _selectedGrades.contains(g);
                      return FilterChip(
                        label: Text('Khối $g', style: const TextStyle(fontSize: 11.5)),
                        visualDensity: VisualDensity.compact,
                        selected: sel,
                        onSelected: (v) => setState(() {
                          if (v) {
                            _selectedGrades.add(g);
                          } else {
                            _selectedGrades.remove(g);
                          }
                          _selectedClasses.clear();
                        }),
                      );
                    }).toList(),
                  ),
                ],
                if (classes.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(
                        'Tích chọn Lớp riêng (${_selectedClasses.isEmpty ? "Tất cả ${classes.length}" : "${_selectedClasses.length}/${classes.length}"}):',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                      ),
                      const Spacer(),
                      if (_selectedClasses.isNotEmpty)
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () => setState(() => _selectedClasses.clear()),
                          child: const Text('Chọn tất cả', style: TextStyle(fontSize: 11.5)),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: classes.take(36).map((cls) {
                      final sel = _selectedClasses.contains(cls);
                      return FilterChip(
                        label: Text(cls, style: const TextStyle(fontSize: 11)),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        selected: sel,
                        onSelected: (v) => setState(() {
                          if (v) {
                            _selectedClasses.add(cls);
                          } else {
                            _selectedClasses.remove(cls);
                          }
                        }),
                      );
                    }).toList(),
                  ),
                ],
                if (subjects.isNotEmpty || teachers.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (subjects.isNotEmpty)
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: (_selectedSubject.isEmpty || subjects.contains(_selectedSubject))
                                ? _selectedSubject
                                : '',
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Bộ môn (PCGD)',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              const DropdownMenuItem(value: '', child: Text('Tất cả môn')),
                              ...subjects.map((m) => DropdownMenuItem(value: m, child: Text(m, overflow: TextOverflow.ellipsis))),
                            ],
                            onChanged: (v) => setState(() {
                              _selectedSubject = v ?? '';
                              _selectedTeacher = '';
                            }),
                          ),
                        ),
                      if (subjects.isNotEmpty && teachers.isNotEmpty) const SizedBox(width: 8),
                      if (teachers.isNotEmpty)
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: (_selectedTeacher.isEmpty || teachers.contains(_selectedTeacher))
                                ? _selectedTeacher
                                : '',
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Giáo viên (PCGD)',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              const DropdownMenuItem(value: '', child: Text('Tất cả GV')),
                              ...teachers.map((t) => DropdownMenuItem(value: t, child: Text(t, overflow: TextOverflow.ellipsis))),
                            ],
                            onChanged: (v) => setState(() => _selectedTeacher = v ?? ''),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // ── Chuyển 3 phân hệ: Giáo dục / Chế độ / Biến động ──
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'edu', icon: Icon(Icons.school_rounded, size: 16), label: Text('Giáo dục')),
            ButtonSegment(value: 'regime', icon: Icon(Icons.volunteer_activism_rounded, size: 16), label: Text('Chế độ')),
            ButtonSegment(value: 'movement', icon: Icon(Icons.swap_horiz_rounded, size: 16), label: Text('Biến động')),
          ],
          selected: {_subView},
          onSelectionChanged: (s) => setState(() => _subView = s.first),
        ),
        const SizedBox(height: 10),
        if (_loadingLocal)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_allStudents.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Chưa có dữ liệu học sinh. Bấm "Quét sâu vnEdu" sau khi đăng nhập vnEdu để tổng hợp thống kê & biểu đồ toàn trường.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
            ),
          )
        else if (_subView == 'edu')
          _buildEduSubView(filtered, cs, isDark, accent)
        else if (_subView == 'regime')
          _buildRegimeSubView(filtered, cs, isDark, accent)
        else
          _buildMovementSubView(filtered, cs, isDark, accent),
      ],
    );
  }

  Widget _buildEduSubView(
    List<_StatStudent> list,
    ColorScheme cs,
    bool isDark,
    Color accent,
  ) {
    final total = list.length;
    final female = list.where((e) => e.isFemale).length;
    final male = total - female;
    final boarding = list.where((e) => e.isBoarding).length;
    final ethnic = list.where((e) => _isEthnicMinority(e.danToc)).length;

    final hlCounts = _countByField(list.map((e) => e.hocLuc));
    final hkCounts = _countByField(list.map((e) => e.hanhKiem));
    final dhCounts = _countByField(list.map((e) => e.danhHieu));
    final luuBan = list.where((e) => e.isLuuBan).length;

    final ethnicMap = _countByField(list.map((e) => e.danToc.isEmpty ? 'Chưa ghi' : e.danToc));
    final topEthnic = ethnicMap.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    final kvMap = _countByField(list.map((e) => e.khuVuc.isEmpty ? 'Chưa ghi' : e.khuVuc));
    final topKv = kvMap.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    final byClass = <String, List<_StatStudent>>{};
    for (final s in list) {
      final k = s.className.isEmpty ? 'Chưa rõ' : s.className;
      byClass.putIfAbsent(k, () => []).add(s);
    }
    final classKeys = byClass.keys.toList()..sort();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            ChoiceChip(
              label: const Text('Tất cả', style: TextStyle(fontSize: 11.5)),
              visualDensity: VisualDensity.compact,
              selected: _demoFilter == 'all',
              onSelected: (_) => setState(() => _demoFilter = 'all'),
            ),
            ChoiceChip(
              label: const Text('Nam', style: TextStyle(fontSize: 11.5)),
              visualDensity: VisualDensity.compact,
              selected: _demoFilter == 'male',
              onSelected: (_) => setState(() => _demoFilter = 'male'),
            ),
            ChoiceChip(
              label: const Text('Nữ', style: TextStyle(fontSize: 11.5)),
              visualDensity: VisualDensity.compact,
              selected: _demoFilter == 'female',
              onSelected: (_) => setState(() => _demoFilter = 'female'),
            ),
            ChoiceChip(
              label: const Text('Bán trú', style: TextStyle(fontSize: 11.5)),
              visualDensity: VisualDensity.compact,
              selected: _demoFilter == 'boarding',
              onSelected: (_) => setState(() => _demoFilter = 'boarding'),
            ),
            ChoiceChip(
              label: const Text('Dân tộc TS', style: TextStyle(fontSize: 11.5)),
              visualDensity: VisualDensity.compact,
              selected: _demoFilter == 'ethnic',
              onSelected: (_) => setState(() => _demoFilter = 'ethnic'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _pill('Sĩ số', '$total', accent, isDark),
            const SizedBox(width: 6),
            _pill('Nam / Nữ', '$male/$female', Colors.indigo, isDark),
            const SizedBox(width: 6),
            _pill('Bán trú', '$boarding', Colors.teal, isDark),
            const SizedBox(width: 6),
            _pill('DTTS', '$ethnic', Colors.orange, isDark),
          ],
        ),
        const SizedBox(height: 10),
        // Biểu đồ Học lực & Hạnh kiểm / Rèn luyện
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Biểu đồ Học lực, Rèn luyện, Danh hiệu & Lưu ban',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
                const SizedBox(height: 8),
                if (hlCounts.isEmpty && hkCounts.isEmpty)
                  Text(
                    'Chưa có dữ liệu xếp loại Học lực/Rèn luyện trong bản cục bộ. Bấm "Quét sâu vnEdu" ở trên để lấy kết quả xếp loại, danh hiệu và lưu ban trực tiếp từ vnEdu.',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  )
                else ...[
                  if (hlCounts.isNotEmpty) ...[
                    const Text('Học lực / Kết quả học tập:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                    const SizedBox(height: 4),
                    _stackedBar([
                      _BarSeg('Tốt', hlCounts['Tốt'] ?? 0, Colors.green),
                      _BarSeg('Khá', hlCounts['Khá'] ?? 0, Colors.blue),
                      _BarSeg('Đạt', hlCounts['Đạt'] ?? 0, Colors.amber.shade800),
                      _BarSeg('CĐ', hlCounts['Chưa đạt'] ?? 0, Colors.red),
                    ]),
                    const SizedBox(height: 10),
                  ],
                  if (hkCounts.isNotEmpty) ...[
                    const Text('Hạnh kiểm / Rèn luyện:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                    const SizedBox(height: 4),
                    _stackedBar([
                      _BarSeg('Tốt', hkCounts['Tốt'] ?? 0, Colors.green),
                      _BarSeg('Khá', hkCounts['Khá'] ?? 0, Colors.blue),
                      _BarSeg('Đạt', hkCounts['Đạt'] ?? 0, Colors.amber.shade800),
                      _BarSeg('CĐ', hkCounts['Chưa đạt'] ?? 0, Colors.red),
                    ]),
                    const SizedBox(height: 10),
                  ],
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text('HS Xuất sắc: ${dhCounts['Xuất sắc'] ?? 0}', style: const TextStyle(fontSize: 11.5)),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text('HS Giỏi: ${dhCounts['Giỏi'] ?? 0}', style: const TextStyle(fontSize: 11.5)),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        backgroundColor: luuBan > 0 ? Colors.red.withOpacity(0.14) : null,
                        label: Text(
                          'Lưu ban: $luuBan',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: luuBan > 0 ? Colors.red : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Biểu đồ Cơ cấu Nam/Nữ & Dân tộc
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Biểu đồ Giới tính, Bán trú & Dân tộc', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                const SizedBox(height: 8),
                _stackedBar([
                  _BarSeg('Nam', male, Colors.indigo),
                  _BarSeg('Nữ', female, Colors.pink),
                ]),
                const SizedBox(height: 10),
                ...topEthnic.take(6).map((e) => Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: _barRow(e.key, e.value, total, Colors.teal),
                    )),
                if (topKv.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text('Phân bổ theo Khu vực / Địa bàn (Top 5):', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                  const SizedBox(height: 5),
                  ...topKv.take(5).map((e) => Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: _barRow(e.key, e.value, total, accent),
                      )),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Biểu đồ & Bảng so sánh theo Lớp
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'So sánh theo Lớp (${classKeys.length} lớp)',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
                const SizedBox(height: 8),
                ...classKeys.take(30).map((cls) {
                  final items = byClass[cls]!;
                  final fem = items.where((e) => e.isFemale).length;
                  final bt = items.where((e) => e.isBoarding).length;
                  final maxCls = byClass.values.fold<int>(1, (m, v) => v.length > m ? v.length : m);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Lớp $cls',
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                              ),
                            ),
                            Text(
                              '${items.length} HS (Nữ $fem • BT $bt)',
                              style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(5),
                          child: LinearProgressIndicator(
                            value: (items.length / maxCls).clamp(0.0, 1.0),
                            minHeight: 7,
                            backgroundColor: accent.withOpacity(0.14),
                            valueColor: AlwaysStoppedAnimation<Color>(accent),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
        if (_tkDiem.isNotEmpty) ...[
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Tổng hợp theo Bộ môn / Lớp (${_tkDiem.length} mục)',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                  ),
                  const SizedBox(height: 6),
                  ..._tkDiem.take(15).map((r) {
                    final title = (r['ten_mon'] ?? r['ten_lop'] ?? 'Bộ môn').toString();
                    final sub = [
                      if (r['ten_lop'] != null) 'Lớp ${r['ten_lop']}',
                      if (r['ho_ten'] != null) 'GV ${r['ho_ten']}',
                      if (r['ty_le'] != null) 'Tỷ lệ: ${r['ty_le']}',
                    ].join(' • ');
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      subtitle: sub.isEmpty ? null : Text(sub, style: const TextStyle(fontSize: 11.5)),
                    );
                  }),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRegimeSubView(
    List<_StatStudent> list,
    ColorScheme cs,
    bool isDark,
    Color accent,
  ) {
    final total = list.length;
    final poor = list.where((e) => e.isPoor).toList();
    final nearPoor = list.where((e) => e.isNearPoor).toList();
    final disability = list.where((e) => e.isDisability).toList();
    final orphan = list.where((e) => e.isOrphan).toList();
    final boarding = list.where((e) => e.isBoarding).toList();

    List<_StatStudent> drillList;
    if (_regimeDrill == 'poor') {
      drillList = poor;
    } else if (_regimeDrill == 'near_poor') {
      drillList = nearPoor;
    } else if (_regimeDrill == 'disability') {
      drillList = disability;
    } else if (_regimeDrill == 'orphan') {
      drillList = orphan;
    } else if (_regimeDrill == 'boarding') {
      drillList = boarding;
    } else {
      drillList = list
          .where((e) => e.isPoor || e.isNearPoor || e.isDisability || e.isOrphan)
          .toList();
    }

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
                  'Biểu đồ Học sinh thuộc Diện Chế độ chính sách',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
                const SizedBox(height: 8),
                _barRow('Hộ nghèo', poor.length, total, Colors.red),
                const SizedBox(height: 6),
                _barRow('Cận nghèo', nearPoor.length, total, Colors.deepOrange),
                const SizedBox(height: 6),
                _barRow('Khuyết tật', disability.length, total, Colors.purple),
                const SizedBox(height: 6),
                _barRow('Mồ côi (thiếu cha/mẹ)', orphan.length, total, Colors.indigo),
                const SizedBox(height: 6),
                _barRow('Bán trú', boarding.length, total, Colors.teal),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            ChoiceChip(
              label: const Text('Tất cả diện CĐ', style: TextStyle(fontSize: 11.5)),
              visualDensity: VisualDensity.compact,
              selected: _regimeDrill == 'all',
              onSelected: (_) => setState(() => _regimeDrill = 'all'),
            ),
            ChoiceChip(
              label: Text('Nghèo (${poor.length})', style: const TextStyle(fontSize: 11.5)),
              visualDensity: VisualDensity.compact,
              selected: _regimeDrill == 'poor',
              onSelected: (_) => setState(() => _regimeDrill = 'poor'),
            ),
            ChoiceChip(
              label: Text('Cận nghèo (${nearPoor.length})', style: const TextStyle(fontSize: 11.5)),
              visualDensity: VisualDensity.compact,
              selected: _regimeDrill == 'near_poor',
              onSelected: (_) => setState(() => _regimeDrill = 'near_poor'),
            ),
            ChoiceChip(
              label: Text('Khuyết tật (${disability.length})', style: const TextStyle(fontSize: 11.5)),
              visualDensity: VisualDensity.compact,
              selected: _regimeDrill == 'disability',
              onSelected: (_) => setState(() => _regimeDrill = 'disability'),
            ),
            ChoiceChip(
              label: Text('Mồ côi (${orphan.length})', style: const TextStyle(fontSize: 11.5)),
              visualDensity: VisualDensity.compact,
              selected: _regimeDrill == 'orphan',
              onSelected: (_) => setState(() => _regimeDrill = 'orphan'),
            ),
            ChoiceChip(
              label: Text('Bán trú (${boarding.length})', style: const TextStyle(fontSize: 11.5)),
              visualDensity: VisualDensity.compact,
              selected: _regimeDrill == 'boarding',
              onSelected: (_) => setState(() => _regimeDrill = 'boarding'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                'Danh sách chi tiết (${drillList.length} HS)',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
              ),
            ),
            if (drillList.isNotEmpty)
              TextButton.icon(
                onPressed: () async {
                  final lines = <String>[
                    'DANH SÁCH HS DIỆN CHẾ ĐỘ (${_scopeDescription()} • ${drillList.length} HS):',
                    ...drillList.take(60).map((s) {
                      final tags = [
                        if (s.isPoor) 'Nghèo',
                        if (s.isNearPoor) 'Cận nghèo',
                        if (s.isDisability) 'Khuyết tật',
                        if (s.isOrphan) 'Mồ côi',
                        if (s.isBoarding) 'Bán trú',
                      ].join(', ');
                      return '- ${s.name} (${s.className})${tags.isNotEmpty ? ' • $tags' : ''}';
                    }),
                  ];
                  await Clipboard.setData(ClipboardData(text: lines.join('\n')));
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Đã copy danh sách HS diện chế độ!')),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 15),
                label: const Text('Copy DS', style: TextStyle(fontSize: 12)),
              ),
          ],
        ),
        if (drillList.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(
              _hasDeepScan
                  ? 'Không có học sinh nào thuộc diện đã chọn trong phạm vi lọc.'
                  : 'Bấm "Quét sâu vnEdu" ở trên để đọc đầy đủ các trường Hộ nghèo, Cận nghèo, Khuyết tật từ hồ sơ vnEdu.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
            ),
          )
        else
          ...drillList.take(40).map((s) {
            final tags = <String>[
              if (s.isPoor) 'Hộ nghèo',
              if (s.isNearPoor) 'Cận nghèo',
              if (s.isDisability) 'Khuyết tật',
              if (s.isOrphan) (s.orphanNote.isNotEmpty ? s.orphanNote : 'Mồ côi'),
              if (s.isBoarding) 'Bán trú',
            ];
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: CircleAvatar(
                  backgroundColor: accent.withOpacity(0.14),
                  child: Text(
                    s.className.isEmpty ? 'HS' : s.className,
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: accent),
                  ),
                ),
                title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                subtitle: Text(
                  '${s.danToc.isEmpty ? "" : "${s.danToc} • "}${tags.join(" • ")}',
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildMovementSubView(
    List<_StatStudent> list,
    ColorScheme cs,
    bool isDark,
    Color accent,
  ) {
    final active = list.where((e) => e.movement == 'active').toList();
    final tIn = list.where((e) => e.movement == 'transfer_in').toList();
    final tOut = list.where((e) => e.movement == 'transfer_out').toList();
    final dropout = list.where((e) => e.movement == 'dropout').toList();

    List<_StatStudent> drillList;
    if (_movementDrill == 'transfer_in') {
      drillList = tIn;
    } else if (_movementDrill == 'transfer_out') {
      drillList = tOut;
    } else if (_movementDrill == 'dropout') {
      drillList = dropout;
    } else if (_movementDrill == 'active') {
      drillList = active;
    } else {
      drillList = [...tIn, ...tOut, ...dropout];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _pill('Đang học', '${active.length}', Colors.green, isDark),
            const SizedBox(width: 6),
            _pill('Chuyển đến', '${tIn.length}', Colors.blue, isDark),
            const SizedBox(width: 6),
            _pill('Chuyển đi', '${tOut.length}', Colors.orange, isDark),
            const SizedBox(width: 6),
            _pill('Bỏ học', '${dropout.length}', Colors.red, isDark),
          ],
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Biểu đồ Biến động Sĩ số', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                const SizedBox(height: 8),
                _stackedBar([
                  _BarSeg('Đang học', active.length, Colors.green),
                  _BarSeg('Đến', tIn.length, Colors.blue),
                  _BarSeg('Đi', tOut.length, Colors.orange),
                  _BarSeg('Bỏ học', dropout.length, Colors.red),
                ]),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            ChoiceChip(
              label: Text('Tất cả biến động (${tIn.length + tOut.length + dropout.length})', style: const TextStyle(fontSize: 11.5)),
              visualDensity: VisualDensity.compact,
              selected: _movementDrill == 'all',
              onSelected: (_) => setState(() => _movementDrill = 'all'),
            ),
            ChoiceChip(
              label: Text('Chuyển đến (${tIn.length})', style: const TextStyle(fontSize: 11.5)),
              visualDensity: VisualDensity.compact,
              selected: _movementDrill == 'transfer_in',
              onSelected: (_) => setState(() => _movementDrill = 'transfer_in'),
            ),
            ChoiceChip(
              label: Text('Chuyển đi (${tOut.length})', style: const TextStyle(fontSize: 11.5)),
              visualDensity: VisualDensity.compact,
              selected: _movementDrill == 'transfer_out',
              onSelected: (_) => setState(() => _movementDrill = 'transfer_out'),
            ),
            ChoiceChip(
              label: Text('Bỏ học (${dropout.length})', style: const TextStyle(fontSize: 11.5)),
              visualDensity: VisualDensity.compact,
              selected: _movementDrill == 'dropout',
              onSelected: (_) => setState(() => _movementDrill = 'dropout'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (drillList.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(
              _hasDeepScan
                  ? 'Không ghi nhận biến động (chuyển đến / chuyển đi / bỏ học) trong phạm vi đã chọn.'
                  : 'Bấm "Quét sâu vnEdu" ở trên để tải toàn bộ trạng thái chuyển đến, chuyển đi, bỏ học từ vnEdu.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
            ),
          )
        else
          ...drillList.take(40).map((s) {
            final label = s.movement == 'transfer_in'
                ? 'Chuyển đến'
                : (s.movement == 'transfer_out' ? 'Chuyển đi' : 'Bỏ học');
            final color = s.movement == 'transfer_in'
                ? Colors.blue
                : (s.movement == 'transfer_out' ? Colors.orange : Colors.red);
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: CircleAvatar(
                  backgroundColor: color.withOpacity(0.16),
                  child: Icon(Icons.person_outline_rounded, color: color, size: 18),
                ),
                title: Text('${s.name} (${s.className})', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                subtitle: Text(
                  s.movementNote.isEmpty ? label : '$label • ${s.movementNote}',
                  style: TextStyle(fontSize: 11.5, color: color),
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _stackedBar(List<_BarSeg> segs) {
    final total = segs.fold<int>(0, (s, e) => s + e.value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: 14,
            child: total <= 0
                ? Container(color: Colors.grey.withOpacity(0.2))
                : Row(
                    children: segs
                        .where((e) => e.value > 0)
                        .map((e) => Expanded(
                              flex: e.value,
                              child: Container(color: e.color),
                            ))
                        .toList(),
                  ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 10,
          runSpacing: 4,
          children: segs.map((e) {
            final pct = total > 0 ? ((e.value * 100) / total).toStringAsFixed(1) : '0.0';
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(color: e.color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 4),
                Text(
                  '${e.label}: ${e.value} ($pct%)',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
              ],
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _barRow(String label, int value, int total, Color color) {
    final ratio = total > 0 ? (value / total).clamp(0.0, 1.0) : 0.0;
    final pct = (ratio * 100).toStringAsFixed(1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
            ),
            Text('$value ($pct%)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: color)),
          ],
        ),
        const SizedBox(height: 3),
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 7,
            backgroundColor: color.withOpacity(0.14),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }

  Widget _pill(String label, String val, Color color, bool isDark) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withOpacity(isDark ? 0.18 : 0.10),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: color.withOpacity(0.28)),
        ),
        child: Column(
          children: [
            Text(val, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: color)),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}

class _BarSeg {
  final String label;
  final int value;
  final Color color;
  const _BarSeg(this.label, this.value, this.color);
}

class _StatStudent {
  final String name;
  final String className;
  final int grade;
  final int capHoc;
  final bool isFemale;
  final String danToc;
  final String khuVuc;
  final bool isBoarding;
  final String hocLuc;
  final String hanhKiem;
  final String danhHieu;
  final bool isLuuBan;
  final bool isPoor;
  final bool isNearPoor;
  final bool isDisability;
  final bool isOrphan;
  final String orphanNote;
  final String movement; // active | transfer_in | transfer_out | dropout
  final String movementNote;

  const _StatStudent({
    required this.name,
    required this.className,
    required this.grade,
    required this.capHoc,
    required this.isFemale,
    required this.danToc,
    required this.khuVuc,
    required this.isBoarding,
    required this.hocLuc,
    required this.hanhKiem,
    required this.danhHieu,
    required this.isLuuBan,
    required this.isPoor,
    required this.isNearPoor,
    required this.isDisability,
    required this.isOrphan,
    required this.orphanNote,
    required this.movement,
    required this.movementNote,
  });

  _StatStudent copyWith({bool? isBoarding}) => _StatStudent(
        name: name,
        className: className,
        grade: grade,
        capHoc: capHoc,
        isFemale: isFemale,
        danToc: danToc,
        khuVuc: khuVuc,
        isBoarding: isBoarding ?? this.isBoarding,
        hocLuc: hocLuc,
        hanhKiem: hanhKiem,
        danhHieu: danhHieu,
        isLuuBan: isLuuBan,
        isPoor: isPoor,
        isNearPoor: isNearPoor,
        isDisability: isDisability,
        isOrphan: isOrphan,
        orphanNote: orphanNote,
        movement: movement,
        movementNote: movementNote,
      );
}
