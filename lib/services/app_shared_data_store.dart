import 'dart:convert';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'extension_storage_service.dart';
import 'offline_cache_service.dart';
import 'vnedu_v2_api_service.dart';

/// Miền dữ liệu dùng chung dùng cho Event Bus liên kết giữa 26 màn hình.
/// Khi bất kỳ tiện ích nào ghi dữ liệu lên vnEdu, gọi `AppSharedDataStore.instance.markDirty(...)`
/// để mọi màn hình phụ thuộc nhận biết ngay mà không cần nối tay rời rạc.
enum SharedDataDomain {
  roles,
  profile,
  context,
  lbg,
  sdb,
  kySo,
  giaoAn,
  soKet,
  students,
  gvbm,
  gvcn,
  bgh,
}

/// Kho dữ liệu chung & Ngữ cảnh toàn app (Single Source of Truth):
/// - Giữ toàn bộ thông tin sống từ vnEdu trên RAM (không ghi rác cục bộ):
///   Ngữ cảnh phiên (Trường, Cấp học, Năm học, Học kỳ, Tuần), Hồ sơ giáo viên,
///   Vai trò vnEdu, Lớp chủ nhiệm, Lớp/môn giảng dạy, GV Tổ CM, HS lớp CN.
/// - Chỉ lưu nhẹ bằng SharedPreferences các tùy chọn cố định & thông tin hành chính
///   bổ sung do người dùng tự thiết lập (Cấp học/Học kỳ mặc định, Tên trường chuẩn,
///   Cơ quan chủ quản, Địa danh, Hiệu trưởng, Tổ trưởng CM) để dùng chung cho mọi
///   tiện ích và Trình tạo báo cáo NĐ 30/2020.
class AppSharedDataStore extends ChangeNotifier {
  AppSharedDataStore._();
  static final AppSharedDataStore instance = AppSharedDataStore._();

  static const String _kPrefNamHoc = 'dnt_shared_nam_hoc';
  static const String _kPrefCachedYears = 'dnt_shared_cached_years';
  static const String _kPrefYearBucketPrefix = 'dnt_year_bucket_';
  static const String _kPrefHocKy = 'dnt_shared_hoc_ky';
  static const String _kPrefCapHoc = 'dnt_shared_cap_hoc';
  static const String _kPrefTuTuan = 'dnt_shared_tu_tuan';
  static const String _kPrefDenTuan = 'dnt_shared_den_tuan';
  static const String _kPrefActiveLopId = 'dnt_shared_active_lop_id';
  static const String _kPrefActiveLopName = 'dnt_shared_active_lop_name';
  static const String _kPrefCustomSchool = 'dnt_shared_custom_school';
  static const String _kPrefCustomTeacher = 'dnt_shared_custom_teacher';
  static const String _kPrefCustomDepartment = 'dnt_shared_custom_dept';
  static const String _kPrefPrincipalName = 'dnt_shared_principal_name';
  static const String _kPrefDeptHeadName = 'dnt_shared_dept_head_name';
  static const String _kPrefPlaceName = 'dnt_shared_place_name';
  static const String _kPrefGoverningBody = 'dnt_shared_governing_body';
  static const String _kPrefMorningSyncDate = 'dnt_shared_morning_sync_date';

  bool _prefsLoaded = false;
  bool _syncing = false;
  bool _morningSyncing = false;
  String? _lastSyncError;
  DateTime? _lastSyncAt;
  DateTime? _lastLightSyncAt;
  DateTime? _lastMorningSyncAt;
  String lastMorningSyncDate = '';

  // ── 1. Ngữ cảnh Trường & Năm học (RAM + tùy chọn cố định) ──
  String truongId = '';
  String detectedSchoolName = '';
  String namHoc = '';
  static int _defaultHocKyForNow() {
    final m = DateTime.now().month;
    return (m >= 1 && m <= 6) ? 2 : 1;
  }

  int _hocKy = _defaultHocKyForNow(); // 1 hoặc 2
  int _capHoc = 2; // 1: Tiểu học, 2: THCS, 3: THPT
  bool _hocKyUserLocked = false;
  bool _capHocUserLocked = false;
  bool _namHocUserLocked = false;
  final Set<String> _cachedYears = <String>{};
  int _tuTuan = _defaultHocKyForNow() == 2 ? 19 : 1;
  int _denTuan = _defaultHocKyForNow() == 2 ? 35 : 18;

  // ── 2. Hồ sơ Giáo viên & Vai trò (RAM) ──
  String userId = '';
  String gvId = '';
  String maGv = '';
  String detectedTeacherName = '';
  String ngaySinh = '';
  String gioiTinh = '';
  String danToc = '';
  String dienThoai = '';
  String email = '';
  String chucVu = '';
  String detectedDepartment = '';
  String trinhDo = '';
  String chuyenNganh = '';
  String diaChi = '';
  String ngachLuong = '';
  String bacLuong = '';
  String heSoLuong = '';

  List<String> fullRoles = const [];
  List<String> shortRoles = const [];
  String recommendedTier = '';
  bool isAdmin = false;
  bool isBgh = false;
  bool isToTruong = false;
  bool isGvcn = false;
  bool isGvbm = false;

  Map<String, dynamic> hoSoGv = const {};

  // ── 3. Kho dữ liệu chuyên môn dùng chung trên RAM ──
  List<Map<String, dynamic>> lopCnList = const [];
  String activeHomeroomLopId = '';
  String activeHomeroomLopName = '';
  List<Map<String, dynamic>> homeroomStudents = const [];
  List<Map<String, dynamic>> lopMonDay = const [];
  List<Map<String, dynamic>> dsGvTbm = const [];
  List<Map<String, dynamic>> diemTruongList = const [];
  Map<String, dynamic> gvbmAuditData = const {};
  Map<String, dynamic> gvcnHomeroomData = const {};
  Map<String, dynamic> bghDashboardData = const {};
  int cachedStudentTotal = 0;
  int cachedClassTotal = 0;
  int detectedTeachingClassCount = 0;

  // Điểm danh trực tiếp trong ngày (đồng bộ từ DiemDanhScreen sang GVCN Bán trú & Rèn luyện)
  String attendanceLopId = '';
  String attendanceLopName = '';
  String attendanceDateKey = '';
  String attendanceMonthLabel = '';
  int attendanceTotalStudents = 0;
  List<Map<String, String>> attendanceAbsentToday = const [];
  Map<String, double> attendanceMonthAbsentByStudent = const {};
  DateTime? attendanceSyncedAt;

  // Tóm tắt sống các tiện ích lõi từ OfflineCacheService (LBG, SĐB, Ký số, Giáo án, Sơ kết)
  int lessonsCount = 0;
  int unsignedSdbCount = 0;
  int kySoGvbmPending = 0;
  int kySoGvcnReady = 0;
  int kySoBghPending = 0;
  int giaoAnUnsignedGv = 0;
  int giaoAnPendingReview = 0;
  int giaoAnRejected = 0;
  int giaoAnDraft = 0;
  int soKetMissingCount = 0;
  int lbgMaxApprovedWeek = 0;
  int lbgMaxTcmWeek = 0;
  String lastOfflineSyncedAt = '';

  int get kySoTotalPending => kySoGvbmPending + kySoGvcnReady + kySoBghPending;
  int get giaoAnTotalPending => giaoAnUnsignedGv + giaoAnPendingReview + giaoAnRejected + giaoAnDraft;

  int _activeTabIndex = 0;
  int get activeTabIndex => _activeTabIndex;
  final List<VoidCallback> _tabListeners = <VoidCallback>[];
  void addTabListener(VoidCallback cb) => _tabListeners.add(cb);
  void removeTabListener(VoidCallback cb) => _tabListeners.remove(cb);
  void setActiveTabIndex(int index) {
    if (_activeTabIndex == index) return;
    _activeTabIndex = index;
    scheduleMicrotask(() {
      for (final cb in List<VoidCallback>.from(_tabListeners)) {
        cb();
      }
    });
  }

  /// Hook đồng bộ để SharedSyncHubService xóa sạch state tạm ngay khi đổi phiên.
  VoidCallback? onSessionEpochBumped;

  /// Hook tự hạ bàn phím & đóng mọi BottomSheet/Dialog đang mở khi đổi phiên.
  VoidCallback? onDismissModalsForSessionSwitch;

  int _sessionEpoch = 0;
  int get sessionEpoch => _sessionEpoch;
  int bumpSessionEpoch() {
    _sessionEpoch++;
    VnEduV2ApiService.clearDartInflight();
    onSessionEpochBumped?.call();
    onDismissModalsForSessionSwitch?.call();
    notifyListeners();
    return _sessionEpoch;
  }

  Future<void> ensurePrefsLoaded() => loadPrefs();

  /// Reset triệt để toàn bộ Singleton & RAM cache khi người dùng đổi tài khoản vnEdu mới.
  Future<void> resetAllForAccountSwitch({bool notify = true}) async {
    _sessionEpoch++;
    VnEduV2ApiService.clearDartInflight();
    onSessionEpochBumped?.call();
    onDismissModalsForSessionSwitch?.call();
    _prefsLoaded = false;
    _syncing = false;
    _morningSyncing = false;
    _lastSyncError = null;
    _lastSyncAt = null;
    _lastLightSyncAt = null;
    _lastMorningSyncAt = null;
    lastMorningSyncDate = '';

    truongId = '';
    detectedSchoolName = '';
    namHoc = '';
    _hocKy = _defaultHocKyForNow();
    _capHoc = 2;
    _hocKyUserLocked = false;
    _capHocUserLocked = false;
    _namHocUserLocked = false;
    _cachedYears.clear();
    _tuTuan = _hocKy == 2 ? 19 : 1;
    _denTuan = _hocKy == 2 ? 35 : 18;

    userId = '';
    gvId = '';
    maGv = '';
    detectedTeacherName = '';
    ngaySinh = '';
    gioiTinh = '';
    danToc = '';
    dienThoai = '';
    email = '';
    chucVu = '';
    detectedDepartment = '';
    trinhDo = '';
    chuyenNganh = '';
    diaChi = '';
    ngachLuong = '';
    bacLuong = '';
    heSoLuong = '';

    fullRoles = const [];
    shortRoles = const [];
    recommendedTier = '';
    isAdmin = false;
    isBgh = false;
    isToTruong = false;
    isGvcn = false;
    isGvbm = false;
    hoSoGv = const {};

    lopCnList = const [];
    activeHomeroomLopId = '';
    activeHomeroomLopName = '';
    homeroomStudents = const [];
    lopMonDay = const [];
    dsGvTbm = const [];
    diemTruongList = const [];
    gvbmAuditData = const {};
    gvcnHomeroomData = const {};
    bghDashboardData = const {};
    cachedStudentTotal = 0;
    cachedClassTotal = 0;
    detectedTeachingClassCount = 0;

    attendanceLopId = '';
    attendanceLopName = '';
    attendanceDateKey = '';
    attendanceMonthLabel = '';
    attendanceTotalStudents = 0;
    attendanceAbsentToday = const [];
    attendanceMonthAbsentByStudent = const {};
    attendanceSyncedAt = null;

    lessonsCount = 0;
    unsignedSdbCount = 0;
    kySoGvbmPending = 0;
    kySoGvcnReady = 0;
    kySoBghPending = 0;
    giaoAnUnsignedGv = 0;
    giaoAnPendingReview = 0;
    giaoAnRejected = 0;
    giaoAnDraft = 0;
    soKetMissingCount = 0;
    lbgMaxApprovedWeek = 0;
    lbgMaxTcmWeek = 0;
    lastOfflineSyncedAt = '';

    customSchoolName = '';
    customTeacherName = '';
    customDepartment = '';
    principalName = '';
    departmentHeadName = '';
    placeName = '';
    governingBody = '';

    for (final d in SharedDataDomain.values) {
      _domainVersions[d] = (_domainVersions[d] ?? 0) + 1;
    }
    if (notify) {
      notifyListeners();
    }
  }

  // Event bus phiên bản từng miền dữ liệu (tăng mỗi khi có tiện ích ghi/cập nhật)
  final Map<SharedDataDomain, int> _domainVersions = {};
  int domainVersion(SharedDataDomain domain) => _domainVersions[domain] ?? 0;

  void markDirty(SharedDataDomain domain, {bool notify = true}) {
    _domainVersions[domain] = (_domainVersions[domain] ?? 0) + 1;
    if (notify) notifyListeners();
  }

  // ── 4. Thông tin hành chính bổ sung (lưu nhẹ SharedPreferences) ──
  String customSchoolName = '';
  String customTeacherName = '';
  String customDepartment = '';
  String principalName = '';
  String departmentHeadName = '';
  String placeName = '';
  String governingBody = '';

  // ── Getters tiện lợi dùng chung toàn app ──
  bool get isSyncing => _syncing;
  bool get isMorningSyncing => _morningSyncing;
  String? get lastSyncError => _lastSyncError;
  DateTime? get lastSyncAt => _lastSyncAt;
  DateTime? get lastLightSyncAt => _lastLightSyncAt;
  DateTime? get lastMorningSyncAt => _lastMorningSyncAt;

  String get _todayKey {
    final n = DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  }

  bool get hasMorningSyncedToday => lastMorningSyncDate == _todayKey;

  int get hocKy => _hocKy;
  int get capHoc => _capHoc;
  int get tuTuan => _tuTuan;
  int get denTuan => _denTuan;

  String get hocKyLabel => _hocKy == 2 ? 'Học kỳ II' : 'Học kỳ I';
  String get capHocLabel {
    switch (_capHoc) {
      case 1:
        return 'Tiểu học';
      case 3:
        return 'THPT';
      default:
        return 'THCS';
    }
  }

  String get effectiveSchoolName =>
      customSchoolName.trim().isNotEmpty ? customSchoolName.trim() : detectedSchoolName.trim();

  String get effectiveTeacherName =>
      customTeacherName.trim().isNotEmpty ? customTeacherName.trim() : detectedTeacherName.trim();

  String get effectiveDepartment =>
      customDepartment.trim().isNotEmpty ? customDepartment.trim() : detectedDepartment.trim();

  static String normalizeNamHocCode(String raw) {
    final now = DateTime.now();
    final vnDefault = (now.month < 8 ? now.year - 1 : now.year).toString();
    final m = RegExp(r'(\d{4})').firstMatch(raw.trim());
    if (m != null) {
      final y = int.tryParse(m.group(1)!) ?? 0;
      if (y >= 2018 && y <= now.year + 1) return y.toString();
    }
    return vnDefault;
  }

  /// Mã năm học 4 chữ số chuẩn vnEdu (vd: "2026" cho năm học 2026 - 2027)
  String get appNamHocCode => normalizeNamHocCode(namHoc);

  /// Danh sách năm học đã có kho dữ liệu riêng trên máy (sắp xếp mới -> cũ)
  List<String> get cachedYears {
    final all = <String>{appNamHocCode, ..._cachedYears};
    final list = all.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }

  /// Danh sách năm học gợi ý chọn nhanh trong Cài đặt
  List<String> get selectableSchoolYears {
    final now = DateTime.now();
    final base = now.month < 8 ? now.year - 1 : now.year;
    final set = <String>{
      base.toString(),
      (base - 1).toString(),
      (base - 2).toString(),
      (base - 3).toString(),
      appNamHocCode,
      ..._cachedYears,
    };
    final list = set.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }

  String get effectiveSchoolYear {
    final y = int.tryParse(appNamHocCode);
    if (y != null) return '$y - ${y + 1}';
    if (namHoc.trim().isNotEmpty) return namHoc.trim();
    final now = DateTime.now();
    return now.month >= 8 ? '${now.year} - ${now.year + 1}' : '${now.year - 1} - ${now.year}';
  }

  Future<void> loadPrefs() async {
    if (_prefsLoaded) return;
    _prefsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedNh = prefs.getString(_kPrefNamHoc);
      if (savedNh != null && savedNh.trim().isNotEmpty) {
        namHoc = normalizeNamHocCode(savedNh);
        _namHocUserLocked = true;
      } else {
        namHoc = normalizeNamHocCode('');
      }
      final savedYears = prefs.getStringList(_kPrefCachedYears) ?? const <String>[];
      _cachedYears
        ..clear()
        ..addAll(savedYears.map(normalizeNamHocCode))
        ..add(appNamHocCode);
      await _restoreYearBucket(prefs, appNamHocCode);

      final savedHk = prefs.getInt(_kPrefHocKy);
      if (savedHk == 1 || savedHk == 2) {
        _hocKy = savedHk!;
        _hocKyUserLocked = true;
      } else {
        final m = DateTime.now().month;
        _hocKy = (m >= 1 && m <= 6) ? 2 : 1;
      }

      final savedCh = prefs.getInt(_kPrefCapHoc);
      if (savedCh == 1 || savedCh == 2 || savedCh == 3) {
        _capHoc = savedCh!;
        _capHocUserLocked = true;
      }

      _tuTuan = prefs.getInt(_kPrefTuTuan) ?? (_hocKy == 2 ? 19 : 1);
      _denTuan = prefs.getInt(_kPrefDenTuan) ?? (_hocKy == 2 ? 35 : 18);

      activeHomeroomLopId = prefs.getString(_kPrefActiveLopId) ?? '';
      activeHomeroomLopName = prefs.getString(_kPrefActiveLopName) ?? '';
      customSchoolName = prefs.getString(_kPrefCustomSchool) ?? '';
      customTeacherName = prefs.getString(_kPrefCustomTeacher) ?? '';
      customDepartment = prefs.getString(_kPrefCustomDepartment) ?? '';
      principalName = prefs.getString(_kPrefPrincipalName) ?? '';
      departmentHeadName = prefs.getString(_kPrefDeptHeadName) ?? '';
      placeName = prefs.getString(_kPrefPlaceName) ?? '';
      governingBody = prefs.getString(_kPrefGoverningBody) ?? '';
      lastMorningSyncDate = prefs.getString(_kPrefMorningSyncDate) ?? '';
    } catch (_) {}

    // Nạp nhanh ngữ cảnh nền có sẵn từ OfflineCacheService (nếu có)
    try {
      final dash = await OfflineCacheService(ExtensionStorageService()).loadDashboardData();
      ingestOfflineDashboard(dash, silent: true);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setHocKy(int hk, {bool persist = true}) async {
    final normalized = hk == 2 ? 2 : 1;
    final changed = _hocKy != normalized;
    _hocKy = normalized;
    _hocKyUserLocked = true;
    _tuTuan = normalized == 2 ? 19 : 1;
    _denTuan = normalized == 2 ? 35 : 18;
    if (persist) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(_kPrefHocKy, _hocKy);
        await prefs.setInt(_kPrefTuTuan, _tuTuan);
        await prefs.setInt(_kPrefDenTuan, _denTuan);
      } catch (_) {}
    }
    if (changed) notifyListeners();
  }

  Future<void> setCapHoc(int ch, {bool persist = true}) async {
    final normalized = (ch == 1 || ch == 2 || ch == 3) ? ch : 2;
    final changed = _capHoc != normalized;
    _capHoc = normalized;
    _capHocUserLocked = true;
    if (persist) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(_kPrefCapHoc, _capHoc);
      } catch (_) {}
    }
    if (changed) notifyListeners();
  }

  /// Đổi Năm học mặc định toàn app + lưu/nạp riêng kho dữ liệu từng năm học để chống nhầm lẫn.
  Future<void> setNamHoc(String rawYear, {bool persist = true}) async {
    final prevCode = appNamHocCode;
    final nextCode = normalizeNamHocCode(rawYear);
    final changed = prevCode != nextCode || !_namHocUserLocked;
    _namHocUserLocked = true;
    namHoc = nextCode;
    _cachedYears.add(prevCode);
    _cachedYears.add(nextCode);

    if (persist) {
      try {
        final prefs = await SharedPreferences.getInstance();
        // 1. Lưu snapshot nhẹ của năm học cũ trước khi chuyển
        await _saveYearBucket(prefs, prevCode);
        // 2. Xóa bộ đếm tạm của năm học cũ trong RAM để chống nhầm lẫn
        if (prevCode != nextCode) {
          kySoGvbmPending = 0;
          kySoGvcnReady = 0;
          kySoBghPending = 0;
        }
        // 3. Nạp snapshot của năm học mới (nếu đã từng tải)
        await _restoreYearBucket(prefs, nextCode);
        await prefs.setString(_kPrefNamHoc, nextCode);
        await prefs.setStringList(_kPrefCachedYears, _cachedYears.toList()..sort((a, b) => b.compareTo(a)));
      } catch (_) {}
    }
    if (changed) notifyListeners();
  }

  Future<void> _saveYearBucket(SharedPreferences prefs, String yearCode) async {
    try {
      final payload = <String, dynamic>{
        'year': yearCode,
        'hocKy': _hocKy,
        'tuTuan': _tuTuan,
        'denTuan': _denTuan,
        'activeHomeroomLopId': activeHomeroomLopId,
        'activeHomeroomLopName': activeHomeroomLopName,
        'kySoGvbmPending': kySoGvbmPending,
        'kySoGvcnReady': kySoGvcnReady,
        'kySoBghPending': kySoBghPending,
        'savedAt': DateTime.now().millisecondsSinceEpoch,
      };
      await prefs.setString('$_kPrefYearBucketPrefix$yearCode', jsonEncode(payload));
    } catch (_) {}
  }

  Future<void> _restoreYearBucket(SharedPreferences prefs, String yearCode) async {
    try {
      final raw = prefs.getString('$_kPrefYearBucketPrefix$yearCode');
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final m = Map<String, dynamic>.from(decoded);
        final lopId = (m['activeHomeroomLopId'] ?? '').toString();
        final lopName = (m['activeHomeroomLopName'] ?? '').toString();
        if (lopId.isNotEmpty) activeHomeroomLopId = lopId;
        if (lopName.isNotEmpty) activeHomeroomLopName = lopName;
        kySoGvbmPending = (m['kySoGvbmPending'] as num?)?.toInt() ?? 0;
        kySoGvcnReady = (m['kySoGvcnReady'] as num?)?.toInt() ?? 0;
        kySoBghPending = (m['kySoBghPending'] as num?)?.toInt() ?? 0;
      }
    } catch (_) {}
  }

  /// Xóa sạch toàn bộ dữ liệu trong RAM khi chuyển sang tài khoản vnEdu mới
  Future<void> resetForNewAccount() async {
    detectedSchoolName = '';
    detectedTeacherName = '';
    detectedDepartment = '';
    activeHomeroomLopId = '';
    activeHomeroomLopName = '';
    customSchoolName = '';
    customTeacherName = '';
    customDepartment = '';
    kySoGvbmPending = 0;
    kySoGvcnReady = 0;
    kySoBghPending = 0;
    _cachedYears
      ..clear()
      ..add(appNamHocCode);
    notifyListeners();
  }

    /// Xóa dữ liệu lưu trữ cục bộ của một năm học cũ (không ảnh hưởng năm học đang chọn)
  Future<void> clearYearBucket(String yearCode) async {
    final code = normalizeNamHocCode(yearCode);
    if (code == appNamHocCode) return;
    _cachedYears.remove(code);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_kPrefYearBucketPrefix$code');
      await prefs.remove('dnt_hoso_fav_folders_v2_$code');
      await prefs.remove('dnt_hoso_fav_files_v2_$code');
      await prefs.remove('dnt_hoso_tree_cache_v1_$code');
      await prefs.setStringList(_kPrefCachedYears, _cachedYears.toList()..sort((a, b) => b.compareTo(a)));
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setWeekRange(int fromWeek, int toWeek) async {
    final f = fromWeek.clamp(1, 40);
    final t = toWeek.clamp(f, 40);
    _tuTuan = f;
    _denTuan = t;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kPrefTuTuan, _tuTuan);
      await prefs.setInt(_kPrefDenTuan, _denTuan);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setActiveHomeroomClass(String lopId, String lopName) async {
    final id = lopId.trim();
    final name = lopName.trim();
    if (id.isEmpty) return;
    final changed = activeHomeroomLopId != id || activeHomeroomLopName != name;
    activeHomeroomLopId = id;
    if (name.isNotEmpty) activeHomeroomLopName = name;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kPrefActiveLopId, activeHomeroomLopId);
      await prefs.setString(_kPrefActiveLopName, activeHomeroomLopName);
    } catch (_) {}
    if (changed) notifyListeners();
  }

  Future<void> saveAdminOverrides({
    required String schoolName,
    required String teacherName,
    required String department,
    required String principal,
    required String deptHead,
    required String place,
    required String governing,
  }) async {
    customSchoolName = schoolName.trim();
    customTeacherName = teacherName.trim();
    customDepartment = department.trim();
    principalName = principal.trim();
    departmentHeadName = deptHead.trim();
    placeName = place.trim();
    governingBody = governing.trim();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kPrefCustomSchool, customSchoolName);
      await prefs.setString(_kPrefCustomTeacher, customTeacherName);
      await prefs.setString(_kPrefCustomDepartment, customDepartment);
      await prefs.setString(_kPrefPrincipalName, principalName);
      await prefs.setString(_kPrefDeptHeadName, departmentHeadName);
      await prefs.setString(_kPrefPlaceName, placeName);
      await prefs.setString(_kPrefGoverningBody, governingBody);
    } catch (_) {}
    notifyListeners();
  }

  /// Tiếp nhận dữ liệu từ kết quả nhận diện vai trò vnEdu (`detectVnEduRoles`)
  void ingestRoleDetection(Map<String, dynamic> res, {bool silent = false}) {
    if (res['ok'] != true) return;
    final uid = (res['userId'] ?? '').toString().trim();
    final gid = (res['gvId'] ?? '').toString().trim();
    final tid = (res['truongId'] ?? '').toString().trim();
    final nh = (res['namHoc'] ?? '').toString().trim();
    if (uid.isNotEmpty) userId = uid;
    if (gid.isNotEmpty) gvId = gid;
    if (tid.isNotEmpty) truongId = tid;
    if (nh.isNotEmpty && !_namHocUserLocked) namHoc = normalizeNamHocCode(nh);
    final sn = (res['schoolName'] ?? '').toString().trim();
    if (sn.isNotEmpty) {
      detectedSchoolName = sn;
      _inferCapHocFromSchoolName(sn);
    }
    final tn = (res['teacherName'] ?? '').toString().trim();
    if (tn.isNotEmpty && detectedTeacherName.isEmpty) {
      detectedTeacherName = tn;
    }
    final dn = (res['department'] ?? '').toString().trim();
    if (dn.isNotEmpty) detectedDepartment = dn;

    if (res['lopMon'] is List && lopMonDay.isEmpty) {
      lopMonDay = (res['lopMon'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (res['lopCn'] is List && lopCnList.isEmpty) {
      lopCnList = (res['lopCn'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (res['lopCnNames'] is List && activeHomeroomLopName.isEmpty) {
      final names = (res['lopCnNames'] as List).map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
      if (names.isNotEmpty) activeHomeroomLopName = names.first;
    }

    if (res['roles'] is List) {
      fullRoles = (res['roles'] as List).map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    }
    if (res['shortRoles'] is List) {
      shortRoles = (res['shortRoles'] as List).map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    }
    final upper = shortRoles.map((e) => e.toUpperCase()).toSet();
    isAdmin = upper.contains('ADMIN') || res['isAdmin'] == true;
    isBgh = upper.contains('BGH');
    isToTruong = upper.contains('TTCM');
    isGvcn = upper.contains('GVCN');
    isGvbm = upper.contains('GVBM');

    final rec = (res['recommendedTier'] ?? '').toString().trim().toUpperCase();
    if (rec.isNotEmpty) {
      recommendedTier = rec;
    } else if (isAdmin || isBgh || isToTruong) {
      recommendedTier = 'BGH';
    } else if (isGvcn) {
      recommendedTier = 'GVCN';
    } else if (isGvbm) {
      recommendedTier = 'GVBM';
    }

    _lastSyncAt = DateTime.now();
    if (!silent) notifyListeners();
  }

  void _inferCapHocFromSchoolName(String name) {
    if (_capHocUserLocked || name.trim().isEmpty) return;
    final low = name.toLowerCase();
    if (low.contains('tiểu học') || low.contains('tieu hoc')) {
      _capHoc = 1;
    } else if (low.contains('thpt') || low.contains('trung học phổ thông')) {
      _capHoc = 3;
    } else if (low.contains('thcs') || low.contains('trung học cơ sở')) {
      _capHoc = 2;
    }
  }

  /// Tiếp nhận dữ liệu nền từ OfflineCacheService (TKB, HS, Lớp, Trường)
  void ingestOfflineDashboard(OfflineDashboardData dash, {bool silent = false}) {
    if (dash.teacherName.trim().isNotEmpty && detectedTeacherName.isEmpty) {
      detectedTeacherName = dash.teacherName.trim();
    }
    if (dash.schoolYear.trim().isNotEmpty && namHoc.isEmpty && !_namHocUserLocked) {
      namHoc = normalizeNamHocCode(dash.schoolYear);
    }
    if (!_hocKyUserLocked && (dash.hocKy == '1' || dash.hocKy == '2')) {
      _hocKy = dash.hocKy == '2' ? 2 : 1;
      _tuTuan = _hocKy == 2 ? 19 : 1;
      _denTuan = _hocKy == 2 ? 35 : 18;
    }
    if (dash.soKetLopName.trim().isNotEmpty && activeHomeroomLopName.isEmpty) {
      activeHomeroomLopName = dash.soKetLopName.trim();
    }
    cachedStudentTotal = dash.students.length;
    final classSet = <String>{};
    for (final s in dash.students) {
      if (s.lop.trim().isNotEmpty) classSet.add(s.lop.trim());
    }
    cachedClassTotal = classSet.length;
    lessonsCount = dash.lessons.length;
    final taughtClasses = <String>{};
    for (final l in dash.lessons) {
      if (l.lop.trim().isNotEmpty) taughtClasses.add(l.lop.trim());
    }
    if (taughtClasses.isNotEmpty) detectedTeachingClassCount = taughtClasses.length;
    unsignedSdbCount = dash.unsignedAlerts.length;
    kySoGvbmPending = dash.kySoGvbmPendingCount;
    kySoGvcnReady = dash.kySoGvcnReadyCount;
    kySoBghPending = dash.kySoBghPendingCount;
    giaoAnUnsignedGv = dash.giaoAnUnsignedGvCount;
    giaoAnPendingReview = dash.giaoAnPendingReviewCount;
    giaoAnRejected = dash.giaoAnRejectedCount;
    giaoAnDraft = dash.giaoAnDraftCount;
    soKetMissingCount = dash.soKetMissingWeekLabels.length;
    lbgMaxApprovedWeek = dash.lbgMaxApprovedWeek;
    lbgMaxTcmWeek = dash.lbgMaxTcmWeek;
    if (dash.lastSyncedAt.trim().isNotEmpty) {
      lastOfflineSyncedAt = dash.lastSyncedAt.trim();
    }
    if (!silent) notifyListeners();
  }

  /// Tiếp nhận hồ sơ giáo viên (`fetchTeacherProfile`)
  void ingestTeacherProfile(Map<String, dynamic> res, {bool silent = false}) {
    if (res['ok'] != true) return;
    final raw = (res['hoSoGv'] is Map) ? Map<String, dynamic>.from(res['hoSoGv'] as Map) : <String, dynamic>{};
    if (raw.isEmpty) return;
    hoSoGv = raw;

    String pick(List<String> keys) {
      for (final k in keys) {
        final v = raw[k];
        if (v != null && v is! Map && v is! List) {
          final cleaned = VnEduV2ApiService.cleanApiText(v, maxLen: 160);
          if (cleaned.isNotEmpty && cleaned != 'null') return cleaned;
        }
      }
      return '';
    }

    final name = pick(['ho_ten', 'full_name', 'ten_gv', 'ten']);
    final school = pick(['ten_truong', 'truong', 'don_vi']);
    final dept = pick(['to_bo_mon', 'ten_to', 'to_chuyen_mon']);
    if (name.isNotEmpty) detectedTeacherName = name;
    if (school.isNotEmpty) {
      detectedSchoolName = school;
      _inferCapHocFromSchoolName(school);
    }
    if (dept.isNotEmpty) detectedDepartment = dept;

    maGv = pick(['ma_gv', 'ma_can_bo']);
    ngaySinh = pick(['ngay_sinh']);
    gioiTinh = pick(['gioi_tinh']);
    danToc = pick(['dan_toc']);
    dienThoai = pick(['dien_thoai', 'sdt', 'so_dien_thoai']);
    email = pick(['email']);
    chucVu = pick(['chuc_vu']);
    trinhDo = pick(['trinh_do']);
    chuyenNganh = pick(['chuyen_nganh']);
    diaChi = pick(['dia_chi', 'que_quan']);
    ngachLuong = pick(['ngach_luong']);
    bacLuong = pick(['bac_luong']);
    heSoLuong = pick(['he_so_luong']);

    _lastSyncAt = DateTime.now();
    if (!silent) notifyListeners();
  }

  /// Tiếp nhận danh sách lớp/môn dạy từ GVBM Hub
  void ingestGvbmAudit(Map<String, dynamic> res, {bool silent = false}) {
    if (res['ok'] != true) return;
    gvbmAuditData = Map<String, dynamic>.from(res);
    if (res['lopMon'] is List) {
      lopMonDay = (res['lopMon'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    final nh = (res['namHoc'] ?? '').toString().trim();
    if (nh.isNotEmpty && !_namHocUserLocked) namHoc = normalizeNamHocCode(nh);
    _lastSyncAt = DateTime.now();
    if (!silent) notifyListeners();
  }

  /// Tiếp nhận lớp chủ nhiệm & danh sách HS từ GVCN Hub
  void ingestGvcnHomeroom(Map<String, dynamic> res, {bool silent = false}) {
    if (res['ok'] != true) return;
    gvcnHomeroomData = Map<String, dynamic>.from(res);
    if (res['lopCnList'] is List) {
      lopCnList = (res['lopCnList'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    final lid = (res['activeLopId'] ?? '').toString().trim();
    final lname = (res['activeLopName'] ?? '').toString().trim();
    if (lid.isNotEmpty) activeHomeroomLopId = lid;
    if (lname.isNotEmpty) activeHomeroomLopName = lname;
    if (res['students'] is List) {
      homeroomStudents = (res['students'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    _lastSyncAt = DateTime.now();
    if (!silent) notifyListeners();
  }

  /// Tiếp nhận danh sách Điểm trường (cho trường có nhiều điểm trường lẻ)
  void ingestDailyAttendance({
    required String lopId,
    required String lopName,
    required String dateKey,
    required String monthLabel,
    required int totalStudents,
    required List<Map<String, String>> absentToday,
    required Map<String, double> monthAbsentByStudent,
    bool silent = false,
  }) {
    attendanceLopId = lopId;
    attendanceLopName = lopName;
    attendanceDateKey = dateKey;
    attendanceMonthLabel = monthLabel;
    attendanceTotalStudents = totalStudents;
    attendanceAbsentToday = List<Map<String, String>>.unmodifiable(absentToday);
    attendanceMonthAbsentByStudent =
        Map<String, double>.unmodifiable(monthAbsentByStudent);
    attendanceSyncedAt = DateTime.now();
    if (!silent) notifyListeners();
  }

  void ingestDiemTruong(Map<String, dynamic> res, {bool silent = false}) {
    if (res['ok'] != true) return;
    if (res['items'] is List) {
      diemTruongList = (res['items'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (!silent) notifyListeners();
  }

  /// Tiếp nhận danh sách GV Tổ bộ môn từ BGH Hub
  void ingestBghDashboard(Map<String, dynamic> res, {bool silent = false}) {
    if (res['ok'] != true) return;
    bghDashboardData = Map<String, dynamic>.from(res);
    if (res['dsGvTbm'] is List) {
      dsGvTbm = (res['dsGvTbm'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      // Tự rút tên Tổ chuyên môn & trường cho GV đang đăng nhập từ danh sách Tổ BM
      if (detectedDepartment.isEmpty || hoSoGv.isEmpty) {
        final targetName = detectedTeacherName.trim().toLowerCase();
        for (final r in dsGvTbm) {
          final rId = (r['gv_id'] ?? r['giao_vien_id'] ?? r['id'] ?? '').toString().trim();
          final rName = (r['ho_ten'] ?? r['ten_gv'] ?? r['full_name'] ?? r['ten'] ?? '').toString().trim().toLowerCase();
          final isMe = (gvId.isNotEmpty && rId == gvId) || (targetName.isNotEmpty && rName == targetName);
          if (isMe) {
            final to = (r['ten_to'] ?? r['to_bo_mon'] ?? r['to_chuyen_mon'] ?? '').toString().trim();
            if (to.isNotEmpty && detectedDepartment.isEmpty) detectedDepartment = to;
            final tr = (r['ten_truong'] ?? r['truong'] ?? '').toString().trim();
            if (tr.isNotEmpty && detectedSchoolName.isEmpty) {
              detectedSchoolName = tr;
              _inferCapHocFromSchoolName(tr);
            }
            if (hoSoGv.isEmpty) {
              hoSoGv = Map<String, dynamic>.from(r);
            }
            break;
          }
        }
      }
    }
    _lastSyncAt = DateTime.now();
    if (!silent) notifyListeners();
  }

  /// TẦNG 1 (Nhẹ & nhanh — tự động chạy mỗi khi mở app / vào vnEdu):
  /// Nạp vai trò, Hồ sơ giáo viên & ngữ cảnh nền vào RAM.
  Future<bool> runStartupLightSync(
    InAppWebViewController? controller, {
    bool force = false,
  }) async {
    if (_syncing || controller == null) return false;
    if (!force && _lastLightSyncAt != null && DateTime.now().difference(_lastLightSyncAt!) < const Duration(minutes: 2)) {
      return true;
    }
    final ok = await syncAllFromVnEdu(controller, force: force);
    if (ok) {
      _lastLightSyncAt = DateTime.now();
      notifyListeners();
    }
    return ok;
  }

  /// TẦNG 2 (Nặng hơn — tự động chạy 1 lần/ngày vào sáng sớm hoặc lần mở app đầu tiên trong ngày):
  /// Tải sẵn dữ liệu GVBM, GVCN, BGH theo đúng vai trò thực tế lên RAM.
  Future<bool> runDailyMorningHeavySync(
    InAppWebViewController? controller, {
    bool force = false,
  }) async {
    if (_morningSyncing || controller == null) return false;
    await loadPrefs();
    if (!force && hasMorningSyncedToday) return true;

    _morningSyncing = true;
    notifyListeners();
    try {
      final tasks = <Future<void>>[];
      final runAll = shortRoles.isEmpty;
      final needGvbm = runAll || isGvbm || isGvcn || isBgh || isAdmin || isToTruong;
      final needGvcn = runAll || isGvcn || isBgh || isAdmin;
      final needBgh = isBgh || isToTruong || isAdmin;

      if (needGvbm) {
        tasks.add(() async {
          try {
            final r = await VnEduV2ApiService.fetchGvbmGradeAudit(
              controller,
              hocKy: _hocKy,
              capHoc: _capHoc,
              force: force,
            ).timeout(const Duration(seconds: 12), onTimeout: () => {'ok': false});
            if (r['ok'] == true) ingestGvbmAudit(r, silent: true);
          } catch (_) {}
        }());
      }
      if (needGvcn) {
        tasks.add(() async {
          try {
            final r = await VnEduV2ApiService.fetchGvcnHomeroomData(
              controller,
              hocKy: _hocKy,
              selectedLopId: activeHomeroomLopId.isNotEmpty ? activeHomeroomLopId : null,
              force: force,
            ).timeout(const Duration(seconds: 14), onTimeout: () => {'ok': false});
            if (r['ok'] == true) ingestGvcnHomeroom(r, silent: true);
          } catch (_) {}
        }());
      }
      if (needBgh) {
        tasks.add(() async {
          try {
            final r = await VnEduV2ApiService.fetchBghSchoolDashboard(
              controller,
              hocKy: _hocKy,
              capHoc: _capHoc,
              tuTuan: _tuTuan,
              denTuan: _denTuan,
              force: force,
            ).timeout(const Duration(seconds: 16), onTimeout: () => {'ok': false});
            if (r['ok'] == true) ingestBghDashboard(r, silent: true);
          } catch (_) {}
        }());
      }

      if (tasks.isNotEmpty) {
        await Future.wait(tasks);
      }

      final anyPreloaded = gvbmAuditData.isNotEmpty || gvcnHomeroomData.isNotEmpty || bghDashboardData.isNotEmpty;
      if (anyPreloaded) {
        lastMorningSyncDate = _todayKey;
        _lastMorningSyncAt = DateTime.now();
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_kPrefMorningSyncDate, lastMorningSyncDate);
        } catch (_) {}
      }
      return anyPreloaded;
    } finally {
      _morningSyncing = false;
      notifyListeners();
    }
  }

  /// Đồng bộ 1 chạm toàn bộ Kho dữ liệu chung từ vnEdu (chạy song song, chỉ giữ trên RAM)
  Future<bool> syncAllFromVnEdu(
    InAppWebViewController? controller, {
    bool force = false,
  }) async {
    if (_syncing) return false;
    _syncing = true;
    _lastSyncError = null;
    notifyListeners();

    try {
      await loadPrefs();
      final results = await Future.wait<dynamic>([
        VnEduV2ApiService.detectVnEduRoles(controller, force: force)
            .timeout(const Duration(seconds: 6), onTimeout: () => {'ok': false, 'error': 'Hết thời gian chờ nhận diện vai trò.'}),
        VnEduV2ApiService.fetchTeacherProfile(controller, force: force)
            .timeout(const Duration(seconds: 7), onTimeout: () => {'ok': false, 'error': 'Hết thời gian chờ tải hồ sơ GV.'}),
        OfflineCacheService(ExtensionStorageService()).loadDashboardData(),
        VnEduV2ApiService.fetchDiemTruong(controller, force: force)
            .timeout(const Duration(seconds: 6), onTimeout: () => {'ok': false}),
      ]);

      final roleRes = results[0] as Map<String, dynamic>;
      final profileRes = results[1] as Map<String, dynamic>;
      final dash = results[2] as OfflineDashboardData;
      final dtRes = results[3] as Map<String, dynamic>;

      ingestOfflineDashboard(dash, silent: true);
      ingestRoleDetection(roleRes, silent: true);
      ingestTeacherProfile(profileRes, silent: true);
      ingestDiemTruong(dtRes, silent: true);

      final anyOk = roleRes['ok'] == true || profileRes['ok'] == true;
      if (!anyOk) {
        _lastSyncError = (profileRes['error'] ?? roleRes['error'] ?? 'Hãy mở tab vnEdu và đăng nhập trước khi đồng bộ.').toString();
      } else {
        _lastSyncAt = DateTime.now();
      }
      return anyOk;
    } catch (e) {
      _lastSyncError = 'Lỗi đồng bộ kho dữ liệu chung: $e';
      return false;
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  void clearLiveRamData() {
    hoSoGv = const {};
    lopCnList = const [];
    homeroomStudents = const [];
    lopMonDay = const [];
    dsGvTbm = const [];
    gvbmAuditData = const {};
    gvcnHomeroomData = const {};
    bghDashboardData = const {};
    attendanceLopId = '';
    attendanceLopName = '';
    attendanceDateKey = '';
    attendanceMonthLabel = '';
    attendanceTotalStudents = 0;
    attendanceAbsentToday = const [];
    attendanceMonthAbsentByStudent = const {};
    attendanceSyncedAt = null;
    _lastSyncAt = null;
    _lastLightSyncAt = null;
    _lastMorningSyncAt = null;
    _lastSyncError = null;
    notifyListeners();
  }
}
