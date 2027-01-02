import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../app_version.dart';
import '../main.dart';
import '../models/account_model.dart';
import '../services/account_vault_service.dart';
import '../services/app_update_service.dart';
import '../services/admin_vnedu_scanner_service.dart';
import '../services/background_bridge_service.dart';
import '../services/lesson_alarm_service.dart';
import '../services/hidden_reminders_service.dart';
import '../services/background_permission_service.dart';
import '../services/face_recognition_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/offline_cache_service.dart';
import '../services/shared_sync_hub_service.dart';
import 'accounts_screen.dart';
import '../services/attendance_schedule_service.dart';
import '../services/auto_activity_log_service.dart';
import '../services/law_update_service.dart';
import 'auto_log_screen.dart';
import 'diem_danh_screen.dart';
import 'lop_va_anh_screen.dart';
import 'so_diem_gv_screen.dart';
import 'free_periods_screen.dart';
import 'handwriting_scan_screen.dart';
import 'timetable_builder_screen.dart';
import 'salary_allowance_screen.dart';
import 'report_builder_screen.dart';
import 'exam_schedule_screen.dart';
import 'gvbm_hub_screen.dart';
import 'gvcn_hub_screen.dart';
import 'bgh_dashboard_screen.dart';
import 'hocba_sll_hub_screen.dart';
import 'hoso_giaoduc_screen.dart';
import 'school_info_hub_screen.dart';
import '../services/vip_feature_gate.dart';
import '../services/vnedu_v2_api_service.dart';
import '../services/hoso_giaoduc_service.dart';
import '../services/app_shared_data_store.dart';
import 'giao_an_screen.dart';
import 'khdh_lbg_screen.dart';
import '../services/daily_reminder_service.dart';
import 'daily_reminder_screen.dart';
import 'student_count_screen.dart';
import 'kyso_sodiem_screen.dart';
import 'students_search_screen.dart';
import 'notifications_screen.dart';
import 'timetable_screen.dart';

class HomeShellScreen extends StatefulWidget {
  const HomeShellScreen({super.key});

  @override
  State<HomeShellScreen> createState() => _HomeShellScreenState();
}

class _HomeShellScreenState extends State<HomeShellScreen> with WidgetsBindingObserver {
  final AccountVaultService _vault = AccountVaultService();
  final BackgroundBridgeService _bridge = BackgroundBridgeService();
  late final OfflineCacheService _offlineCache =
      OfflineCacheService(_bridge.storage);

  // 0: vnEdu (Trang chủ), 1: TKB, 2: Thông báo, 3: Tra cứu, 4: Tài khoản, 5: Chức năng mở rộng (overlay)
  int _currentTab = 0;
  int _kySoOpenTrigger = 0;
  int _giaoAnOpenTrigger = 0;
  int? _giaoAnInitialSubTab;
  String? _giaoAnInitialMineFilter;
  bool _giaoAnAutoSelectMine = false;
  int _diemDanhOpenTrigger = 0;
  Map<String, dynamic>? _pendingFaceAttendanceSync;
  int _faceAttendanceSyncTrigger = 0;
  int _lopVaAnhOpenTrigger = 0;
  int _soDiemGvOpenTrigger = 0;
  int _freePeriodsOpenTrigger = 0;
  int _handwritingScanOpenTrigger = 0;
  int _tkbBuilderOpenTrigger = 0;
  int _salaryAllowanceOpenTrigger = 0;
  int _reportBuilderOpenTrigger = 0;
  int _examScheduleOpenTrigger = 0;
  int _gvbmHubOpenTrigger = 0;
  int _gvcnHubOpenTrigger = 0;
  int _hocBaSllHubOpenTrigger = 0;
  int _hosoGiaoDucOpenTrigger = 0;
  int _bghDashboardOpenTrigger = 0;
  int _schoolInfoHubOpenTrigger = 0;
  Map<String, dynamic>? _detectedVnEduRoles;
  String _selectedUtilityTierFilter = 'all';
  bool _roleDetectRunning = false;
  bool _accountMismatchDialogOpen = false;
  bool _hasAutoDetectedRolesThisSession = false;
  PendingLawUpdate? _pendingLawUpdate;
  AppliedLawConfig _appliedLawConfig = const AppliedLawConfig();
  int _lastLawCheckMs = 0;
  bool _checkingLaw = false;
  int _previousNavTab = 0;
  int? _lastUtilityTab;
  bool _isUtilitySubTab(int tab) => tab == 5 || tab == 6 || (tab >= 8 && tab <= 26);
  int? _jumpWeekNum;
  int? _jumpThuNum;
  int _tkbResetTick = 0;
  String _activeFeatureTitle = 'Chức năng';

  final ValueNotifier<double> _webProgressNotifier = ValueNotifier<double>(0.0);
  String _statusBanner = 'Đang kết nối vnEdu...';
  AppUpdateInfo? _availableUpdate;
  bool _checkingUpdate = false;
  bool _initialized = false;
  bool _isSyncing = false;
  bool _isHeavyWifiSyncing = false;
  bool _fullSdbRescanRunning = false;
  Timer? _postWorkVerifyTimer;
  final Set<String> _pendingPostWorkActions = <String>{};
  DateTime? _lastHeavyWifiSyncAt;
  DateTime? _lastLightOfflineSyncAt;
  int _lastNotifiedKySoCount = 0;
  String _lastNotifiedSoKetKey = '';
  String _lastNotifiedGiaoAnKey = '';
  bool _isFillingSoKet = false;
  bool _hasAutoSyncedThisSession = false;
  DateTime? _lastBackPressedAt;
  Timer? _storageReloadDebounce;
  Timer? _attendanceScheduleTimer;
  Timer? _postLessonExactTimer;
  bool _isRunningPostLessonAutoSign = false;
  final Set<String> _triggeredLessonEndKeys = <String>{};
  String _triggeredLessonEndDateKey = '';
  Timer? _updateCheckTimer;
  DateTime? _lastUpdateCheckAt;
  bool? _lastSyncedPanelDark;
  double? _lastSyncedPanelFontScale;
  String? _lastSyncedPanelThemeSig;

  List<VnEduAccount> _accounts = [];
  AppAuthSettings _settings = const AppAuthSettings();
  OfflineDashboardData _dashboardData = const OfflineDashboardData();
  LessonBellSettings _bellSettings = const LessonBellSettings();
  int _autoLogRefreshTrigger = 0;
  bool _autoCreateWeekendLbgRunning = false;
  Future<bool>? _silentLoginFuture;
  int _webErrorRetryCount = 0;
  DateTime? _last401RecoverAt;
  int _consecutive401Count = 0;
  bool _vnEduOnline = true;
  bool _checkingReconnect = false;
  DateTime? _lastReachableOkAt;
  Timer? _offlineReconnectTimer;

  String _bridgeJs = '';
  String _autoLoginJs = '';
  final List<String> _contentScripts = [];

  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

  static const List<String> _defaultBottomBarIds = [
    '__tab_vnedu',
    '__tab_tkb',
    '__tab_alerts',
    '__tab_search',
    '__tab_utilities',
    '__tab_settings',
  ];

  static const Map<String, dynamic> _utilitiesTabMeta = {
    'id': '__tab_utilities',
    'icon': Icons.widgets_rounded,
    'color': Color(0xFFF37021),
    'title': 'Tiện ích',
    'navLabel': 'Tiện ích',
    'sub': 'Trung tâm công cụ',
  };

  static const List<Map<String, dynamic>> _utilityTiers = [
    {
      'id': 'free',
      'badge': 'FREE',
      'badgeIcon': Icons.check_circle_rounded,
      'isVip': false,
      'isCrown': false,
      'title': 'Tiện ích cơ bản',
      'sub': 'Miễn phí • Tra cứu, TKB & thông báo',
      'icon': Icons.grid_view_rounded,
      'color': Color(0xFF10B981),
      'colorMid': Color(0xFF0D9488),
      'colorEnd': Color(0xFF0D9488),
      'borderAccent': Color(0xFF10B981),
      'badgeText': Color(0xFFFFFFFF),
    },
    {
      'id': 'vip1',
      'badge': 'GVBM',
      'badgeIcon': Icons.auto_stories_rounded,
      'isVip': true,
      'isCrown': false,
      'title': 'Giáo viên bộ môn',
      'sub': 'Sổ điểm, KHCN, SLL đột xuất, SĐB, LBG, Giáo án & Scan',
      'icon': Icons.auto_stories_rounded,
      'color': Color(0xFF06B6D4),
      'colorMid': Color(0xFF0284C7),
      'colorEnd': Color(0xFF4F46E5),
      'borderAccent': Color(0xFF38BDF8),
      'badgeText': Color(0xFF0369A1),
    },
    {
      'id': 'vip2',
      'badge': 'GVCN',
      'badgeIcon': Icons.school_rounded,
      'isVip': true,
      'isCrown': false,
      'title': 'Giáo viên chủ nhiệm',
      'sub': 'Hạnh kiểm & Học bạ 1 chạm, Nề nếp, SLL, Điểm danh & Đếm HS',
      'icon': Icons.groups_rounded,
      'color': Color(0xFF7C3AED),
      'colorMid': Color(0xFFC026D3),
      'colorEnd': Color(0xFFEA580C),
      'borderAccent': Color(0xFFEC4899),
      'badgeText': Color(0xFF9D174D),
    },
    {
      'id': 'vip3',
      'badge': 'BGH',
      'badgeIcon': Icons.workspace_premium_rounded,
      'isVip': true,
      'isCrown': true,
      'title': 'Ban giám hiệu',
      'sub': 'Giám sát trường, Phê duyệt, Khóa sổ, TKB, Coi thi & Báo cáo',
      'icon': Icons.account_balance_rounded,
      'color': Color(0xFFFEF08A),
      'colorMid': Color(0xFFFACC15),
      'colorEnd': Color(0xFFF59E0B),
      'borderAccent': Color(0xFFFACC15),
      'badgeText': Color(0xFFFDE047),
    },
  ];

  Widget _buildTierGlyph(
    Map<String, dynamic> tier, {
    required double size,
    required Color color,
  }) {
    if (tier['isCrown'] == true) {
      return _VipCrownIcon(size: size, color: color);
    }
    return Icon(
      (tier['badgeIcon'] as IconData?) ?? Icons.star_rounded,
      size: size,
      color: color,
    );
  }

  static const List<Map<String, dynamic>> _appFeatures = [
    {
      'id': '__tab_vnedu',
      'tier': 'free',
      'hideInGrid': true,
      'icon': Icons.public_rounded,
      'color': Color(0xFF0068B7),
      'title': 'vnEdu Web',
      'navLabel': 'vnEdu',
      'sub': 'Cổng web vnEdu trực tiếp',
    },
    {
      'id': '__tab_tkb',
      'tier': 'free',
      'hideInGrid': true,
      'icon': Icons.calendar_view_day_rounded,
      'color': Color(0xFF0284C7),
      'title': 'Thời khóa biểu',
      'navLabel': 'TKB',
      'sub': 'Lịch dạy tuần & ngày',
    },
    {
      'id': '__tab_alerts',
      'tier': 'free',
      'hideInGrid': true,
      'icon': Icons.notifications_active_rounded,
      'color': Color(0xFFF37021),
      'title': 'Thông báo',
      'navLabel': 'Thông báo',
      'sub': 'Nhắc việc & cảnh báo mới',
    },
    {
      'id': '__tab_search',
      'tier': 'free',
      'hideInGrid': true,
      'icon': Icons.person_search_rounded,
      'color': Color(0xFF0D9488),
      'title': 'Tra cứu học sinh',
      'navLabel': 'Tra cứu',
      'sub': 'Tìm hồ sơ, SĐT phụ huynh',
    },
    {
      'id': '__tab_settings',
      'tier': 'free',
      'hideInGrid': true,
      'icon': Icons.settings_rounded,
      'color': Color(0xFF64748B),
      'title': 'Cài đặt',
      'navLabel': 'Cài đặt',
      'sub': 'Tài khoản, giao diện & cập nhật',
    },
    {
      'id': '__native_kyso_sdth',
      'tier': 'vip1',
      'icon': Icons.verified_rounded,
      'color': Color(0xFF059669),
      'title': 'Sổ đầu bài & Ký số',
      'navLabel': 'SĐB',
      'sub': 'Ký số SmartCA, ghi tiết & thống kê SĐB',
    },
    {
      'id': '__native_hoso_giaoduc',
      'tier': 'vip1',
      'icon': Icons.folder_special_rounded,
      'color': Color(0xFF0284C7),
      'title': 'Hồ sơ giáo dục & Ký số',
      'navLabel': 'Hồ sơ GD',
      'sub': 'Cây thư mục, yêu thích & ký số trực tiếp',
    },
    {
      'id': 'lbg',
      'tier': 'vip1',
      'icon': Icons.draw_rounded,
      'color': Color(0xFFF37021),
      'title': 'Xuất & Ký số LBG',
      'sub': 'Xuất, ký số & duyệt LBG',
    },
    {
      'id': '__native_diem_danh',
      'tier': 'vip2',
      'icon': Icons.fact_check_rounded,
      'color': Color(0xFF0D9488),
      'title': 'Điểm danh lớp',
      'sub': 'Điểm danh ngày & báo cáo',
    },
    {
      'id': '__native_lop_va_anh',
      'tier': 'vip2',
      'icon': Icons.badge_rounded,
      'color': Color(0xFF0284C7),
      'title': 'Lớp & Ảnh',
      'sub': 'Sửa hồ sơ & ảnh thẻ AI',
    },
    {
      'id': '__native_so_diem_gv',
      'tier': 'vip1',
      'icon': Icons.grading_rounded,
      'color': Color(0xFF4F46E5),
      'title': 'Sổ điểm giáo viên',
      'sub': 'Nhập tạm, NX & AI chấm bài',
    },
    {
      'id': '__native_handwriting_scan',
      'tier': 'vip1',
      'icon': Icons.document_scanner_rounded,
      'color': Color(0xFF0D9488),
      'title': 'Scan chữ viết tay',
      'navLabel': 'Scan chữ',
      'sub': 'Giấy đôi 4T, PDF/Word/Excel & lọc ảnh',
    },
    {
      'id': '__native_tkb_builder',
      'tier': 'vip3',
      'icon': Icons.calendar_view_week_rounded,
      'color': Color(0xFF7C3AED),
      'title': 'Tạo TKB thông minh',
      'navLabel': 'Tạo TKB',
      'sub': 'Xếp tự động, ràng buộc & xuất file',
    },
    {
      'id': '__native_report_builder',
      'tier': 'vip1',
      'icon': Icons.description_rounded,
      'color': Color(0xFFD97706),
      'title': 'Báo cáo & Gửi số liệu',
      'navLabel': 'Báo cáo',
      'sub': 'Tổng hợp, gửi số liệu theo vai trò & 36 mẫu NĐ 30',
    },
    {
      'id': '__native_exam_schedule',
      'tier': 'vip3',
      'icon': Icons.assignment_ind_rounded,
      'color': Color(0xFFEA580C),
      'title': 'Xếp lịch coi thi',
      'navLabel': 'Coi thi',
      'sub': 'Chéo môn, xoay vòng phòng, công bằng & xuất Word',
    },
    {
      'id': '__native_gvbm_hub',
      'tier': 'vip1',
      'icon': Icons.auto_stories_rounded,
      'color': Color(0xFF0284C7),
      'title': 'Trung tâm GVBM 2.0',
      'navLabel': 'GVBM 2.0',
      'sub': 'Thiếu điểm, KHCN, SLL, Học bạ số & Phổ điểm',
    },
    {
      'id': '__native_gvcn_hub',
      'tier': 'vip2',
      'icon': Icons.school_rounded,
      'color': Color(0xFFEA580C),
      'title': 'Trợ lý GVCN 2.0',
      'navLabel': 'GVCN 2.0',
      'sub': 'Hạnh kiểm & Học bạ TT22, Bán trú, Y tế & Sổ CN Excel',
    },
    {
      'id': '__native_hocba_sll_hub',
      'tier': 'vip2',
      'icon': Icons.verified_user_rounded,
      'color': Color(0xFF0D9488),
      'title': 'Học bạ số & SLL',
      'navLabel': 'Học bạ–SLL',
      'sub': 'Học bạ số, SLL thông minh, Nề nếp & Báo ăn',
    },
    {
      'id': '__native_bgh_dashboard',
      'tier': 'vip3',
      'icon': Icons.workspace_premium_rounded,
      'color': Color(0xFFD97706),
      'title': 'Điều hành BGH 2.0',
      'navLabel': 'BGH 2.0',
      'sub': 'Giám sát, Tổ CM, Phê duyệt, MOET & Khóa sổ',
    },
    {
      'id': 'soket',
      'tier': 'vip2',
      'icon': Icons.analytics_rounded,
      'color': Color(0xFF0EA5E9),
      'title': 'Sơ kết GVCN',
      'sub': 'Điền sơ kết tuần',
    },
    {
      'id': '__native_giao_an',
      'tier': 'vip1',
      'icon': Icons.menu_book_rounded,
      'color': Color(0xFF10B981),
      'title': 'Quản lý Giáo án',
      'sub': 'Ký số, duyệt tổ & nhắc hạn',
    },
    {
      'id': '__native_khdh',
      'tier': 'vip1',
      'icon': Icons.edit_calendar_rounded,
      'color': Color(0xFF0068B7),
      'title': 'Lịch báo giảng',
      'sub': 'Tạo tuần mới, sửa, ký số & xuất LBG',
    },
    {
      'id': 'sdb',
      'tier': 'vip1',
      'hideInGrid': true,
      'icon': Icons.library_books_rounded,
      'color': Color(0xFF0284C7),
      'title': 'Thống kê SĐB',
      'sub': 'Tiết đã ký & thừa giờ',
    },
    {
      'id': 'school-ot',
      'tier': 'vip3',
      'icon': Icons.groups_rounded,
      'color': Color(0xFF7C3AED),
      'title': 'Thừa giờ toàn trường',
      'sub': 'Kiêm nhiệm & thống kê',
    },
    {
      'id': '__native_salary_allowance',
      'tier': 'free',
      'icon': Icons.account_balance_wallet_rounded,
      'color': Color(0xFF059669),
      'title': 'Lương & Chế độ',
      'navLabel': 'Lương',
      'sub': 'Hạng bậc, thâm niên & nhắc hạn',
    },
    {
      'id': 'daythay',
      'tier': 'vip3',
      'hideInGrid': true,
      'icon': Icons.swap_horiz_rounded,
      'color': Color(0xFFEA580C),
      'title': 'Tìm GV dạy thay',
      'sub': 'Tra cứu tiết trống',
    },
    {
      'id': '__native_free_periods',
      'tier': 'vip3',
      'icon': Icons.event_available_rounded,
      'color': Color(0xFF0D9488),
      'title': 'Tiết trống & Dạy thay',
      'navLabel': 'Tiết trống',
      'sub': 'Tìm GV trống tiết theo LBG & dạy thay',
    },
    {
      'id': '__native_daily_reminder',
      'tier': 'free',
      'icon': Icons.alarm_on_rounded,
      'color': Color(0xFFD97706),
      'title': 'Nhắc nhở hàng ngày',
      'sub': 'Đi trường & trông lớp',
    },
    {
      'id': '__native_student_count',
      'tier': 'vip2',
      'icon': Icons.groups_3_rounded,
      'color': Color(0xFF059669),
      'title': 'Đếm học sinh',
      'sub': 'Phát hiện người theo lớp',
    },
    {
      'id': '__native_auto_log',
      'tier': 'free',
      'icon': Icons.history_rounded,
      'color': Color(0xFF4F46E5),
      'title': 'Nhật ký tự động',
      'sub': 'Xem các việc app đã tự làm',
    },
    {
      'id': 'info',
      'tier': 'free',
      'hideInGrid': true,
      'icon': Icons.info_rounded,
      'color': Color(0xFF0EA5E9),
      'title': 'Thông tin hệ thống',
      'sub': 'Phiên & danh sách lớp',
    },
    {
      'id': '__native_school_info',
      'tier': 'free',
      'icon': Icons.hub_rounded,
      'color': Color(0xFF10B981),
      'title': 'Kho dữ liệu & Hồ sơ',
      'navLabel': 'Kho chung',
      'sub': 'Ngữ cảnh chung toàn app & Hồ sơ nhân sự GV',
    },
  ];

  List<String> _favFeatureIds = [];
  Set<String> _hiddenFeatureIds = {};
  List<String> _featureOrderIds = [];
  List<String> _bottomBarIds = List<String>.from(_defaultBottomBarIds);
  String _activeFeatureId = '';

  Map<String, dynamic>? _featureMetaById(String id) {
    if (id == '__tab_utilities') return _utilitiesTabMeta;
    for (final f in _appFeatures) {
      if (f['id'] == id) return f;
    }
    return null;
  }

  String _shortNavLabel(Map<String, dynamic> f) {
    final nav = (f['navLabel'] ?? '').toString().trim();
    if (nav.isNotEmpty) return nav;
    final title = (f['title'] ?? '').toString().trim();
    if (title.length <= 12) return title;
    final words = title.split(RegExp(r'\s+'));
    if (words.length >= 2) {
      final two = '${words[0]} ${words[1]}';
      if (two.length <= 12) return two;
    }
    return title.substring(0, 11);
  }

  Future<void> _loadFeaturePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final favs = prefs.getStringList('dnt_fav_feature_ids_v1') ?? <String>[];
      final hidden = prefs.getStringList('dnt_hidden_feature_ids_v1') ?? <String>[];
      final order = prefs.getStringList('dnt_feature_order_ids_v1') ?? <String>[];
      final barRaw = prefs.getStringList('dnt_bottom_bar_ids_v1');
      final validBar = <String>[];
      if (barRaw != null && barRaw.isNotEmpty) {
        for (final id in barRaw) {
          if (_featureMetaById(id) != null && !validBar.contains(id)) {
            validBar.add(id);
          }
        }
      }
      if (validBar.isEmpty) {
        validBar.addAll(_defaultBottomBarIds);
      }
      if (!validBar.contains('__tab_utilities')) {
        validBar.add('__tab_utilities');
      }
      if (!mounted) return;
      setState(() {
        _favFeatureIds = List<String>.from(favs);
        _hiddenFeatureIds = Set<String>.from(hidden);
        _featureOrderIds = List<String>.from(order);
        _bottomBarIds = validBar;
      });
    } catch (_) {}
  }

  Future<void> _saveFeaturePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('dnt_fav_feature_ids_v1', _favFeatureIds);
      await prefs.setStringList(
          'dnt_hidden_feature_ids_v1', _hiddenFeatureIds.toList());
      await prefs.setStringList('dnt_feature_order_ids_v1', _featureOrderIds);
      await prefs.setStringList('dnt_bottom_bar_ids_v1', _bottomBarIds);
    } catch (_) {}
  }

  List<Map<String, dynamic>> _orderedAppFeatures() {
    final byId = <String, Map<String, dynamic>>{
      for (final f in _appFeatures) f['id'] as String: f,
    };
    final out = <Map<String, dynamic>>[];
    final used = <String>{};
    for (final id in _featureOrderIds) {
      final f = byId[id];
      if (f != null && used.add(id)) {
        out.add(f);
      }
    }
    for (final f in _appFeatures) {
      final id = f['id'] as String;
      if (used.add(id)) {
        out.add(f);
      }
    }
    return out;
  }

  void _toggleFavoriteFeature(String id, String title) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_favFeatureIds.contains(id)) {
        _favFeatureIds.remove(id);
      } else {
        _favFeatureIds.add(id);
        _hiddenFeatureIds.remove(id);
      }
    });
    _saveFeaturePrefs();
    final pinned = _favFeatureIds.contains(id);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          pinned
              ? 'Đã ghim "$title" lên Yêu thích'
              : 'Đã bỏ "$title" khỏi Yêu thích',
        ),
        duration: const Duration(milliseconds: 1400),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openCustomizeUtilitiesSheet({int? onlyMode}) async {
    final ordered = _orderedAppFeatures()
        .where((f) =>
            f['hideInGrid'] != true ||
            (f['id'] as String).startsWith('__tab_'))
        .toList();
    final localOrder = ordered.map((f) => f['id'] as String).toList();
    final localFavs = List<String>.from(_favFeatureIds);
    final localHidden = Set<String>.from(_hiddenFeatureIds);
    final localBar = List<String>.from(_bottomBarIds);
    if (!localBar.contains('__tab_utilities')) {
      localBar.add('__tab_utilities');
    }
    int activeMode = onlyMode ?? 0; // 0 = Thanh điều hướng dưới, 1 = Trang tiện ích yêu thích

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final borderColor =
            isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
        final mutedText =
            isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
        final tileBg =
            isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);

        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final addableToBar = localOrder
                .where((id) => !localBar.contains(id))
                .toList();

            return SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.86,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 8, 6),
                    child: Row(
                      children: [
                        const Icon(Icons.tune_rounded,
                            color: Color(0xFF0EA5E9), size: 22),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            onlyMode == 0
                                ? 'Tùy chỉnh thanh điều hướng dưới'
                                : (onlyMode == 1
                                    ? 'Tùy chỉnh trang tiện ích yêu thích'
                                    : 'Tùy chỉnh thanh điều hướng & Tiện ích'),
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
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
                  if (onlyMode == null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: ChoiceChip(
                              label: Center(
                                child: Text(
                                  'Thanh điều hướng dưới (${localBar.length})',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700),
                                ),
                              ),
                              selected: activeMode == 0,
                              onSelected: (_) =>
                                  setModalState(() => activeMode = 0),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ChoiceChip(
                              label: const Center(
                                child: Text(
                                  'Tiện ích yêu thích',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700),
                                ),
                              ),
                              selected: activeMode == 1,
                              onSelected: (_) =>
                                  setModalState(() => activeMode = 1),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Divider(height: 1, color: borderColor),

                  if (activeMode == 0)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                            child: Text(
                              'Kéo lên/xuống để đổi thứ tự trên thanh dưới cùng (trái → phải)',
                              style: TextStyle(fontSize: 11.5, color: mutedText),
                            ),
                          ),
                          Expanded(
                            flex: 5,
                            child: ReorderableListView.builder(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 4),
                              itemCount: localBar.length,
                              onReorder: (oldIndex, newIndex) {
                                setModalState(() {
                                  if (newIndex > oldIndex) newIndex -= 1;
                                  final item = localBar.removeAt(oldIndex);
                                  localBar.insert(newIndex, item);
                                });
                              },
                              itemBuilder: (_, idx) {
                                final id = localBar[idx];
                                final f = _featureMetaById(id)!;
                                final accent = f['color'] as Color;
                                final isLocked = id == '__tab_utilities';
                                return Container(
                                  key: ValueKey('bar_cfg_$id'),
                                  margin: const EdgeInsets.only(bottom: 6),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: tileBg,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: isLocked
                                          ? const Color(0xFFF37021)
                                              .withValues(alpha: 0.45)
                                          : borderColor,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      ReorderableDragStartListener(
                                        index: idx,
                                        child: Padding(
                                          padding: const EdgeInsets.all(4),
                                          child: Icon(
                                            Icons.drag_handle_rounded,
                                            size: 20,
                                            color: mutedText,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Container(
                                        width: 30,
                                        height: 30,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: accent.withValues(alpha: 0.16),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Icon(
                                          f['icon'] as IconData,
                                          size: 16,
                                          color: accent,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          '${f['title']} (${_shortNavLabel(f)})',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      if (isLocked)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 7, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF37021)
                                                .withValues(alpha: 0.14),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: const Text(
                                            'Cố định',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFFF37021),
                                            ),
                                          ),
                                        )
                                      else
                                        IconButton(
                                          tooltip: 'Gỡ khỏi thanh dưới',
                                          visualDensity: VisualDensity.compact,
                                          iconSize: 19,
                                          color: Colors.red.shade400,
                                          onPressed: localBar.length <= 2
                                              ? null
                                              : () {
                                                  setModalState(() {
                                                    localBar.remove(id);
                                                  });
                                                },
                                          icon: const Icon(
                                              Icons.remove_circle_outline_rounded),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                          Divider(height: 1, color: borderColor),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
                            child: Text(
                              'Thêm tiện ích xuống thanh dưới cùng:',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: mutedText,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 4,
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                              child: Wrap(
                                spacing: 7,
                                runSpacing: 7,
                                children: addableToBar.map((id) {
                                  final f = _featureMetaById(id)!;
                                  final accent = f['color'] as Color;
                                  return ActionChip(
                                    avatar: Icon(
                                      f['icon'] as IconData,
                                      size: 16,
                                      color: accent,
                                    ),
                                    label: Text(
                                      f['title'] as String,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    onPressed: () {
                                      setModalState(() {
                                        if (!localBar.contains(id)) {
                                          localBar.add(id);
                                        }
                                      });
                                    },
                                  );
                                }).toList(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                            child: Text(
                              'Chạm ★ để ghim lên Yêu thích • Kéo để sắp xếp • Gạt để ẩn/hiện',
                              style: TextStyle(fontSize: 11.5, color: mutedText),
                            ),
                          ),
                          Expanded(
                            child: Builder(
                              builder: (_) {
                                final gridOrder = localOrder
                                    .where((id) =>
                                        _featureMetaById(id)?['hideInGrid'] !=
                                        true)
                                    .toList();
                                return ReorderableListView.builder(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  itemCount: gridOrder.length,
                                  onReorder: (oldIndex, newIndex) {
                                    setModalState(() {
                                      if (newIndex > oldIndex) newIndex -= 1;
                                      final movedId =
                                          gridOrder.removeAt(oldIndex);
                                      gridOrder.insert(newIndex, movedId);
                                      final nonGrid = localOrder
                                          .where((id) =>
                                              _featureMetaById(
                                                  id)?['hideInGrid'] ==
                                              true)
                                          .toList();
                                      localOrder
                                        ..clear()
                                        ..addAll(nonGrid)
                                        ..addAll(gridOrder);
                                    });
                                  },
                                  itemBuilder: (_, idx) {
                                    final id = gridOrder[idx];
                                final f = _featureMetaById(id)!;
                                final accent = f['color'] as Color;
                                final isFav = localFavs.contains(id);
                                final isVisible = !localHidden.contains(id);

                                return Container(
                                  key: ValueKey('util_cfg_$id'),
                                  margin: const EdgeInsets.only(bottom: 6),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: tileBg,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: isFav
                                          ? Colors.amber.withValues(alpha: 0.55)
                                          : borderColor,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      ReorderableDragStartListener(
                                        index: idx,
                                        child: Padding(
                                          padding: const EdgeInsets.all(4),
                                          child: Icon(
                                            Icons.drag_handle_rounded,
                                            size: 20,
                                            color: mutedText,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: isFav
                                            ? 'Bỏ khỏi Yêu thích'
                                            : 'Ghim lên Yêu thích',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () {
                                          setModalState(() {
                                            if (isFav) {
                                              localFavs.remove(id);
                                            } else {
                                              localFavs.add(id);
                                              localHidden.remove(id);
                                            }
                                          });
                                        },
                                        icon: Icon(
                                          isFav
                                              ? Icons.star_rounded
                                              : Icons.star_outline_rounded,
                                          color: isFav ? Colors.amber : mutedText,
                                          size: 21,
                                        ),
                                      ),
                                      Container(
                                        width: 32,
                                        height: 32,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: accent.withValues(alpha: 0.16),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Icon(
                                          f['icon'] as IconData,
                                          size: 17,
                                          color: accent,
                                        ),
                                      ),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              f['title'] as String,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w700,
                                                color: isVisible
                                                    ? null
                                                    : mutedText,
                                              ),
                                            ),
                                            Text(
                                              f['sub'] as String,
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
                                      Switch.adaptive(
                                        value: isVisible,
                                        onChanged: (v) {
                                          setModalState(() {
                                            if (v) {
                                              localHidden.remove(id);
                                            } else {
                                              localHidden.add(id);
                                              localFavs.remove(id);
                                            }
                                          });
                                        },
                                      ),
                                    ],
                                  ),
                                );
                                  },
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),

                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: borderColor)),
                    ),
                    child: Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () {
                            setModalState(() {
                              localOrder
                                ..clear()
                                ..addAll(_appFeatures
                                    .where((f) =>
                                        f['hideInGrid'] != true ||
                                        (f['id'] as String)
                                            .startsWith('__tab_'))
                                    .map((f) => f['id'] as String));
                              localFavs.clear();
                              localHidden.clear();
                              localBar
                                ..clear()
                                ..addAll(_defaultBottomBarIds);
                            });
                          },
                          icon: const Icon(Icons.restart_alt_rounded, size: 18),
                          label: const Text('Mặc định'),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () {
                              if (!localBar.contains('__tab_utilities')) {
                                localBar.add('__tab_utilities');
                              }
                              setState(() {
                                _featureOrderIds = List<String>.from(localOrder);
                                _favFeatureIds = List<String>.from(localFavs);
                                _hiddenFeatureIds = Set<String>.from(localHidden);
                                _bottomBarIds = List<String>.from(localBar);
                              });
                              _saveFeaturePrefs();
                              Navigator.pop(ctx);
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF0D9488),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(11),
                              ),
                            ),
                            icon: const Icon(Icons.check_rounded, size: 19),
                            label: const Text(
                              'Lưu hiển thị',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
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

  Widget _buildFeatureTile(
    Map<String, dynamic> f, {
    required bool isDark,
    required ColorScheme cs,
    required bool isFav,
  }) {
    final id = f['id'] as String;
    final title = f['title'] as String;
    final accent = f['color'] as Color;
    final tileTier = f['tier'] as String? ?? 'free';
    final isLocked = !VipFeatureGate.isUnlocked(tileTier);
    final Widget tileCard = Material(
      color: isLocked
          ? (isDark ? const Color(0xFF111827) : const Color(0xFFF1F5F9))
          : (isDark ? const Color(0xFF1E293B) : Colors.white),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _openAppFeature(id, title),
        onLongPress: () => _toggleFavoriteFeature(id, title),
        child: Container(
          padding: const EdgeInsets.fromLTRB(11, 8, 6, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isLocked
                  ? (isDark
                      ? const Color(0xFF283344)
                      : const Color(0xFFCBD5E1))
                  : (isFav
                      ? Colors.amber.withValues(alpha: isDark ? 0.55 : 0.65)
                      : (isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0))),
              width: (isFav && !isLocked) ? 1.25 : 1,
            ),
          ),
          child: Row(
            children: [
              Builder(
                builder: (_) {
                  final fTier = f['tier'] as String? ?? 'free';
                  Map<String, dynamic>? tierMeta;
                  for (final tm in _utilityTiers) {
                    if (tm['id'] == fTier) {
                      tierMeta = tm;
                      break;
                    }
                  }
                  final showVipPip = tierMeta != null && tierMeta['isVip'] == true;
                  final isCrown = tierMeta?['isCrown'] == true;
                  final vipColor = (tierMeta?['color'] as Color?) ?? accent;
                  final vipColorEnd = (tierMeta?['colorEnd'] as Color?) ?? vipColor;
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: isDark ? 0.22 : 0.12),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(
                          f['icon'] as IconData,
                          size: 20,
                          color: accent,
                        ),
                      ),
                      if (showVipPip)
                        Positioned(
                          right: -4,
                          top: -4,
                          child: Container(
                            width: 17,
                            height: 17,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: isCrown
                                    ? const [Color(0xFF292524), Color(0xFF1C1917)]
                                    : [vipColor, vipColorEnd],
                              ),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isCrown
                                    ? const Color(0xFFFACC15)
                                    : (isDark
                                        ? const Color(0xFF1E293B)
                                        : Colors.white),
                                width: 1.5,
                              ),
                            ),
                            child: _buildTierGlyph(
                              tierMeta!,
                              size: 10,
                              color: isCrown
                                  ? const Color(0xFFFDE047)
                                  : Colors.white,
                            ),
                          ),
                        ),
                      if (isLocked)
                        Positioned(
                          right: -3,
                          bottom: -3,
                          child: Container(
                            width: 15,
                            height: 15,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF0F172A) : Colors.white,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                                width: 1.1,
                              ),
                            ),
                            child: Icon(
                              Icons.lock_rounded,
                              size: 9.5,
                              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.8,
                        color: isDark
                            ? const Color(0xFFF8FAFC)
                            : const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      f['sub'] as String,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _toggleFavoriteFeature(id, title),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    isFav ? Icons.star_rounded : Icons.star_outline_rounded,
                    size: 18,
                    color: isFav
                        ? Colors.amber
                        : cs.onSurfaceVariant.withValues(alpha: 0.55),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!isLocked) return tileCard;
    return Opacity(
      opacity: 0.42,
      child: ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          0.38, 0.50, 0.12, 0, 0,
          0.28, 0.60, 0.12, 0, 0,
          0.28, 0.50, 0.22, 0, 0,
          0,    0,    0,    1, 0,
        ]),
        child: tileCard,
      ),
    );
  }


  Future<void> _initLawUpdateMonitor() async {
    final applied = await LawUpdateService.loadApplied();
    final pending = await LawUpdateService.loadPending();
    final lastMs = await LawUpdateService.getLastCheckMs();
    if (mounted) {
      setState(() {
        _appliedLawConfig = applied;
        _pendingLawUpdate = pending;
        _lastLawCheckMs = lastMs;
      });
    }
    // Thi thoảng (mỗi 3 ngày 1 lần) tự động kiểm tra luật mới sau khi app mở ổn định
    Future.delayed(const Duration(seconds: 5), () async {
      if (!mounted) return;
      final res = await LawUpdateService.checkForUpdates(force: false);
      final newLastMs = await LawUpdateService.getLastCheckMs();
      if (!mounted) return;
      setState(() {
        _appliedLawConfig = res.applied;
        _pendingLawUpdate = res.pending;
        _lastLawCheckMs = newLastMs;
      });
    });
  }

  Future<void> _checkLawUpdateNow() async {
    if (_checkingLaw) return;
    setState(() => _checkingLaw = true);
    try {
      final res = await LawUpdateService.checkForUpdates(force: true);
      final newLastMs = await LawUpdateService.getLastCheckMs();
      if (!mounted) return;
      setState(() {
        _checkingLaw = false;
        _appliedLawConfig = res.applied;
        _pendingLawUpdate = res.pending;
        _lastLawCheckMs = newLastMs;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.message),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (_) {
      if (mounted) setState(() => _checkingLaw = false);
    }
  }

  Future<void> _applyPendingLawUpdate() async {
    final p = _pendingLawUpdate;
    if (p == null) return;
    final applied = await LawUpdateService.applyPendingUpdate(p, _bridge);
    if (!mounted) return;
    setState(() {
      _appliedLawConfig = applied;
      _pendingLawUpdate = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Đã cập nhật dữ liệu theo luật mới (${applied.quotaLaw} • ${applied.salaryDecree})',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _dismissPendingLawUpdate() async {
    final p = _pendingLawUpdate;
    if (p == null) return;
    await LawUpdateService.dismissPendingUpdate(p);
    if (mounted) {
      setState(() => _pendingLawUpdate = null);
    }
  }

  void _onHiddenRemindersChanged() {
    if (mounted) {
      setState(() {});
    }
    unawaited(_resyncRemindersAfterHideToggle());
  }

  Future<void> _resyncRemindersAfterHideToggle() async {
    try {
      await LessonAlarmService.instance.syncLockScreenTodoNotification(
        data: _dashboardData,
        settings: _bellSettings,
        hasAccount: _activeAccount != null,
      );
      if ((_bellSettings.enabled && _dashboardData.lessons.isNotEmpty) ||
          (_bellSettings.endOfDayUnsignedReminderEnabled &&
              _dashboardData.unsignedAlerts.isNotEmpty) ||
          (_bellSettings.lbgNextWeekReminderEnabled &&
              _dashboardData.lessons.isNotEmpty)) {
        await LessonAlarmService.instance.rescheduleAll(
          _dashboardData.lessons,
          _bellSettings,
          unsignedAlerts: _dashboardData.unsignedAlerts,
        );
      }
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    HiddenRemindersService.instance.hiddenKeysNotifier
        .addListener(_onHiddenRemindersChanged);
    _loadFeaturePrefs();
    unawaited(_initLawUpdateMonitor());
    _attendanceScheduleTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) {
        _checkAndRunDueAttendanceSchedules();
        unawaited(_checkAndRunPostLessonAutoSign());
      },
    );
    BackgroundPermissionService.instance.setOnOpenTabListener(_handleNativeOpenTab);
    _bridge.onSwitchToVnEduTab = () {
      if (mounted) {
        setState(() => _currentTab = 0);
      }
    };
    _bridge.onEnsureVnEduReady = ({bool forceReload = false}) async {
      final reachable = await _checkVnEduReachable(forceFresh: forceReload);
      if (!reachable) return false;
      final url = (await _bridge.pageController?.getUrl())?.toString() ?? '';
      if (!forceReload && _isVnEduWorkspaceUrl(url)) {
        return true;
      }
      return await _ensureVnEduLoggedInSilently(forceReload: forceReload);
    };
    _bridge.onAutoSignSdbDone = (wk, sm) {
      if (mounted) {
        _schedulePostWorkProgressVerify('TRIGGER_SILENT_AUTO_SIGN');
      }
    };
    _bridge.onStorageUpdated = () {
      _storageReloadDebounce?.cancel();
      _storageReloadDebounce = Timer(const Duration(milliseconds: 700), () {
        _reloadOfflineCache(rescheduleAlarms: false);
      });
    };
    WidgetsBinding.instance.addObserver(this);
    _updateCheckTimer = Timer.periodic(
      const Duration(minutes: 15),
      (_) => _checkAppUpdateSilently(),
    );
    _bootstrap();
    unawaited(_autoDownloadAllAiModelsInBackground());
  }

  Future<void> _autoDownloadAllAiModelsInBackground() async {
    try {
      // 1. 3 mô hình lõi (Lite nhận diện mặt, OCR Det, YOLO đếm người)
      await BackgroundPermissionService.instance.ensureCoreAiModelsDownloaded();
    } catch (_) {}
    try {
      // 2. Mô hình nhận diện khuôn mặt Pro (~87 MB FP16) + tự bật kết hợp Lite & Pro
      await FaceRecognitionService.instance.ensureAllModelsAutoDownloaded();
    } catch (_) {}
    try {
      // 3. Mô hình OCR chữ viết tay tiếng Việt Offline (VietOCR ~73 MB)
      final st = await BackgroundPermissionService.instance.getOfflineOcrStatus();
      if (st['hwReady'] != true) {
        await BackgroundPermissionService.instance.downloadOfflineOcrModels();
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final now = DateTime.now();
      final dueCheck = _lastUpdateCheckAt == null ||
          now.difference(_lastUpdateCheckAt!) >= const Duration(minutes: 2);
      final dl = AppUpdateService.instance.downloadState.value;
      final pendingRetry = _availableUpdate != null &&
          !dl.isDownloadingFor(_availableUpdate!.version) &&
          !dl.isReadyFor(_availableUpdate!.version);
      if (dueCheck || pendingRetry) {
        _checkAppUpdateSilently();
      }
      _scheduleNextPostLessonAutoSignTimer();
      unawaited(_checkAndRunPostLessonAutoSign());
    }
  }

  @override
  void dispose() {
    HiddenRemindersService.instance.hiddenKeysNotifier
        .removeListener(_onHiddenRemindersChanged);
    _postWorkVerifyTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _updateCheckTimer?.cancel();
    _attendanceScheduleTimer?.cancel();
    _postLessonExactTimer?.cancel();
    _storageReloadDebounce?.cancel();
    _offlineReconnectTimer?.cancel();
    _webProgressNotifier.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    List<VnEduAccount> accounts = [];
    AppAuthSettings settings = const AppAuthSettings();
    OfflineDashboardData offlineData = const OfflineDashboardData();
    LessonBellSettings bellSettings = const LessonBellSettings();
    try {
      accounts = await _vault.loadAccounts();
    } catch (e) {
      debugPrint('Bootstrap loadAccounts warning: $e');
    }
    try {
      settings = await _vault.loadSettings();
    } catch (e) {
      debugPrint('Bootstrap loadSettings warning: $e');
    }
    try {
      offlineData = await _offlineCache.loadDashboardData();
    } catch (e) {
      debugPrint('Bootstrap loadDashboardData warning: $e');
    }
    LessonAlarmService.instance.onOpenUnsignedAlerts = () {
      if (mounted) {
        setState(() => _currentTab = 2);
      }
    };
    try {
      await LessonAlarmService.instance.initialize();
      bellSettings = await LessonAlarmService.instance.loadSettings();
      await _bridge.storage
          .setItems({'mobileBellSettings': bellSettings.toJson()});
      if ((bellSettings.enabled && offlineData.lessons.isNotEmpty) ||
          (bellSettings.endOfDayUnsignedReminderEnabled &&
              offlineData.unsignedAlerts.isNotEmpty) ||
          (bellSettings.lbgNextWeekReminderEnabled &&
              offlineData.lessons.isNotEmpty)) {
        LessonAlarmService.instance.rescheduleAll(
          offlineData.lessons,
          bellSettings,
          unsignedAlerts: offlineData.unsignedAlerts,
        );
      }
      LessonAlarmService.instance.syncLockScreenTodoNotification(
        data: offlineData,
        settings: bellSettings,
        hasAccount: accounts.isNotEmpty,
      );
      LessonAlarmService.instance.syncLiveLessonNotification(
        lessons: offlineData.lessons,
        settings: bellSettings,
        unsignedAlerts: offlineData.unsignedAlerts,
      );
    } catch (e) {
      debugPrint('Bootstrap alarm init warning: $e');
    }

    final bridgeJs = await rootBundle
        .loadString('assets/extension/mobile/mobile-chrome-bridge.js');
    final autoLoginJs = await rootBundle
        .loadString('assets/extension/mobile/auto-login-teacher.js');

    const scriptPaths = [
      'assets/extension/scripts/login-info-main.js',
      'assets/extension/libs/excel-reader.js',
      'assets/extension/inject-loader.js',
      'assets/extension/mobile/mobile-page-bridge.js',
      'assets/extension/scripts/up-giao-an.js',
      'assets/extension/scripts/xuat-lbg.js',
      'assets/extension/scripts/ds-ky-sdb.js',
    ];

    final loadedScripts = <String>[];
    for (final path in scriptPaths) {
      loadedScripts.add(await rootBundle.loadString(path));
    }

    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _settings = settings;
      _dashboardData = offlineData;
      _bellSettings = bellSettings;
      _bridgeJs = bridgeJs;
      _autoLoginJs = autoLoginJs;
      _contentScripts
        ..clear()
        ..addAll(loadedScripts);
      _initialized = true;
      _statusBanner = offlineData.lastSyncedAt.isNotEmpty
          ? 'Đã đồng bộ ${offlineData.lastSyncedAt}'
          : (accounts.isEmpty ? 'Chưa lưu tài khoản' : 'Sẵn sàng');
    });
    if (offlineData.teacherName.trim().isNotEmpty) {
      await _syncActiveAccountTeacherName(offlineData.teacherName);
    }
    final pendingTab = await BackgroundPermissionService.instance.consumePendingOpenTab();
    if (pendingTab != null && mounted) {
      _handleNativeOpenTab(pendingTab);
    }
    Future.delayed(
      const Duration(milliseconds: 900),
      _maybePromptBackgroundPermissions,
    );
    Future.delayed(
      const Duration(milliseconds: 2200),
      _checkAppUpdateSilently,
    );
  }

  Future<void> _checkAppUpdateSilently() async {
    if (!mounted) return;
    _lastUpdateCheckAt = DateTime.now();
    final autoDownload = await AppUpdateService.instance.isAutoDownloadEnabled();
    final info = await AppUpdateService.instance.checkForUpdate(
      notifyIfNew: !autoDownload,
    );
    if (!mounted || info == null) return;
    setState(() => _availableUpdate = info);

    if (autoDownload) {
      final readyPath = await AppUpdateService.instance.downloadApkSilently(info);
      if (!mounted) return;
      if (readyPath == null) {
        await AppUpdateService.instance.notifyNewVersionOnce(info);
      }
      // Khi tự động tải bật: đã gửi thông báo chạm 1 lần để cài đặt + đổi nút trên thanh tiêu đề,
      // không tự bật cửa sổ che màn hình đang làm việc.
      return;
    }

    final shouldShow = await AppUpdateService.instance.shouldAutoPrompt(info.version);
    if (shouldShow && mounted) {
      await AppUpdateService.instance.showUpdateDialog(
        context,
        info,
        isAutoPrompt: true,
      );
    }
  }

  Future<void> _checkAppUpdateManually() async {
    if (_checkingUpdate || !mounted) return;
    if (_availableUpdate != null) {
      await AppUpdateService.instance.showUpdateDialog(context, _availableUpdate!);
      return;
    }
    setState(() => _checkingUpdate = true);
    final info = await AppUpdateService.instance.checkForUpdate(notifyIfNew: true);
    if (!mounted) return;
    setState(() {
      _checkingUpdate = false;
      _availableUpdate = info;
    });
    if (info != null) {
      final autoDl = await AppUpdateService.instance.isAutoDownloadEnabled();
      if (autoDl) {
        final dlState = AppUpdateService.instance.downloadState.value;
        if (!dlState.isDownloadingFor(info.version) &&
            !dlState.isReadyFor(info.version)) {
          unawaited(AppUpdateService.instance.downloadApkSilently(info));
        }
      }
      if (!mounted) return;
      await AppUpdateService.instance.showUpdateDialog(context, info);
    } else {
      _showToast('Bạn đang dùng phiên bản mới nhất (v$kAppVersion)');
    }
  }

  void _handleNativeOpenTab(String tab) {
    if (!mounted) return;
    if (tab == 'timetable') {
      setState(() {
        _jumpWeekNum = null;
        _jumpThuNum = null;
        _currentTab = 1;
      });
    } else if (tab == 'notifications') {
      setState(() => _currentTab = 2);
    } else if (tab == 'giao_an') {
      setState(() {
        _previousNavTab = 2;
        _currentTab = 12;
        _giaoAnInitialSubTab = null;
        _giaoAnInitialMineFilter = null;
        _giaoAnAutoSelectMine = false;
        _giaoAnOpenTrigger++;
      });
    }
  }

  Future<void> _syncActiveAccountTeacherName(String rawTeacherName) async {
    final cleanName = rawTeacherName.trim();
    if (cleanName.isEmpty) return;
    final active = _activeAccount;
    if (active == null) return;
    if (active.label.trim() == cleanName) return;
    final updatedAccounts = _accounts
        .map((a) => a.id == active.id ? a.copyWith(label: cleanName) : a)
        .toList();
    try {
      await _vault.saveAccounts(updatedAccounts);
      if (mounted) {
        setState(() => _accounts = updatedAccounts);
      }
    } catch (e) {
      debugPrint('Sync teacher name warning: $e');
    }
  }

  Future<void> _reloadOfflineCache({bool rescheduleAlarms = true}) async {
    final updated = await _offlineCache.loadDashboardData();
    AppSharedDataStore.instance.ingestOfflineDashboard(updated);
    if (mounted) {
      setState(() => _dashboardData = updated);
    }
    if (updated.teacherName.trim().isNotEmpty) {
      await _syncActiveAccountTeacherName(updated.teacherName);
    }
    if (rescheduleAlarms &&
        (_bellSettings.enabled ||
            _bellSettings.endOfDayUnsignedReminderEnabled ||
            _bellSettings.lbgNextWeekReminderEnabled)) {
      try {
        await LessonAlarmService.instance.rescheduleAll(
          updated.lessons,
          _bellSettings,
          unsignedAlerts: updated.unsignedAlerts,
        );
      } catch (e) {
        debugPrint('Reschedule alarm warning: $e');
      }
    }
    if (rescheduleAlarms) {
      try {
        final drSettings = await DailyReminderService.instance.loadSettings();
        if (drSettings.enabled) {
          await DailyReminderService.instance.rescheduleAll(
            settings: drSettings,
            bellSettings: _bellSettings,
            data: updated,
          );
        }
      } catch (e) {
        debugPrint('Reschedule daily reminder warning: $e');
      }
    }
    try {
      await LessonAlarmService.instance.syncLockScreenTodoNotification(
        data: updated,
        settings: _bellSettings,
        hasAccount: _activeAccount != null,
      );
      await LessonAlarmService.instance.syncLiveLessonNotification(
        lessons: updated.lessons,
        settings: _bellSettings,
        unsignedAlerts: updated.unsignedAlerts,
      );
    } catch (e) {
      debugPrint('Sync lockscreen todo warning: $e');
    }
    _scheduleNextPostLessonAutoSignTimer();
  }

  Future<void> _updateBellSettings(LessonBellSettings next) async {
    if (mounted) {
      setState(() => _bellSettings = next);
    }
    try {
      await LessonAlarmService.instance.saveSettings(next);
      await _bridge.storage.setItems({'mobileBellSettings': next.toJson()});
    } catch (e) {
      debugPrint('Save bell settings warning: $e');
    }
    int count = 0;
    try {
      count = await LessonAlarmService.instance.rescheduleAll(
        _dashboardData.lessons,
        next,
        unsignedAlerts: _dashboardData.unsignedAlerts,
      );
    } catch (e) {
      debugPrint('Reschedule bell settings warning: $e');
    }
    try {
      await LessonAlarmService.instance.syncLockScreenTodoNotification(
        data: _dashboardData,
        settings: next,
        hasAccount: _activeAccount != null,
      );
      await LessonAlarmService.instance.syncLiveLessonNotification(
        lessons: _dashboardData.lessons,
        settings: next,
        unsignedAlerts: _dashboardData.unsignedAlerts,
      );
    } catch (e) {
      debugPrint('Sync lockscreen todo on settings warning: $e');
    }
    if (mounted) {
      if (next.enabled) {
        _showToast(count > 0
            ? 'Đã lưu cài đặt & đặt $count báo thức tiết dạy!'
            : 'Đã lưu cài đặt nhắc tiết & SĐB cuối ngày.');
      } else if (next.endOfDayUnsignedReminderEnabled) {
        _showToast(
            'Đã lưu cài đặt (nhắc SĐB cuối ngày lúc ${next.endOfDayUnsignedReminderTime}).');
      } else {
        _showToast('Đã lưu cài đặt báo thức & nhắc nhở.');
      }
    }
  }

  VnEduAccount? get _activeAccount {
    if (_accounts.isEmpty) return null;
    for (final a in _accounts) {
      if (a.isDefault) return a;
    }
    return _accounts.first;
  }

  void _showToast(String msg) {
    if (!mounted || msg.trim().isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    final ctrl = messenger.showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        dismissDirection: DismissDirection.horizontal,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(milliseconds: 2200),
      ),
    );
    Timer(const Duration(milliseconds: 2400), () {
      if (mounted) {
        try {
          ctrl.close();
        } catch (_) {}
      }
    });
  }

  Future<void> _injectExtensionAndAutoLogin(
    InAppWebViewController controller,
    String url,
  ) async {
    final lower = url.toLowerCase();

    await controller.evaluateJavascript(
      source: 'window.__dntBridgeRole = "page";\n$_bridgeJs',
    );

    final isWorkspacePage =
        lower.contains('vnedu.vn') && !lower.contains('user.vnedu.vn');

    if (isWorkspacePage) {
      for (final code in _contentScripts) {
        try {
          await controller.evaluateJavascript(source: code);
        } catch (e) {
          debugPrint('Content script inject warning: $e');
        }
      }
    }

    final acc = _activeAccount;
    final cfg = {
      'username': acc?.username ?? '',
      'password': acc?.password ?? '',
      'autoLogin': _settings.autoLogin && acc != null,
      'autoOpenTeacher': true,
      'customTeacherUrl': '',
    };

    try {
      await controller.evaluateJavascript(source: _autoLoginJs);
      await controller.evaluateJavascript(
        source:
            'window.__dntRunAutoLoginAndTeacher && window.__dntRunAutoLoginAndTeacher(${jsonEncode(cfg)});',
      );
    } catch (e) {
      debugPrint('Auto-login inject warning: $e');
    }

    // Giữ nguyên 100% giao diện web gốc vnEdu, CHỈ mở khóa cuộn ngang/dọc & thu phóng trên các panel/toolbar ExtJS hẹp
    try {
      await controller.evaluateJavascript(
        source: r'''(function(){
          var isSso = /user\.vnedu\.vn/i.test(window.location.href || '');
          var meta = document.querySelector('meta[name="viewport"]');
          if (!meta) {
            meta = document.createElement('meta');
            meta.name = 'viewport';
            (document.head || document.documentElement).appendChild(meta);
          }
          if (isSso) {
            meta.setAttribute('content', 'width=device-width, initial-scale=1.0, minimum-scale=0.5, maximum-scale=4.0, user-scalable=yes');
            return;
          }
          var sw = Math.min(window.screen.width || 390, window.screen.height || 844);
          var targetW = 1280;
          var initScale = Math.max(0.25, Math.min(1.0, sw / targetW)).toFixed(3);
          meta.setAttribute('content', 'width=' + targetW + ', initial-scale=' + initScale + ', minimum-scale=0.25, maximum-scale=5.0, user-scalable=yes');

          var st = document.getElementById('dnt-vnedu-scroll-unlock');
          if (!st) {
            st = document.createElement('style');
            st.id = 'dnt-vnedu-scroll-unlock';
            (document.head || document.documentElement).appendChild(st);
          }
          st.textContent = [
            'html, body { overflow: auto !important; -webkit-overflow-scrolling: touch !important; touch-action: pan-x pan-y pinch-zoom !important; }',
            '.x-panel-body, .x-panel-bwrap, .x-window-body, .x-window-bwrap, .x-tab-panel-body, .x-tab-strip-wrap,',
            '.x-toolbar, .x-toolbar-ct, .x-panel-tbar, .x-panel-bbar, .x-panel-fbar, .x-window-footer, .x-box-inner,',
            '.x-grid3-scroller, .x-grid3-viewport, .x-grid-body, .x-grid-view, .x-tree-root-ct, .x-combo-list-inner {',
            '  overflow-x: auto !important;',
            '  -webkit-overflow-scrolling: touch !important;',
            '  touch-action: pan-x pan-y pinch-zoom !important;',
            '}',
            '.x-panel-body, .x-window-body, .x-grid3-scroller, .x-tree-root-ct, .x-combo-list-inner {',
            '  overflow-y: auto !important;',
            '}',
            '.x-form-trigger, .x-tool { background-repeat: no-repeat !important; }'
          ].join('\n');
        })();''',
      );
    } catch (e) {
      debugPrint('vnEdu scroll unlock warning: $e');
    }

    // Auto-sync once when teacher enters vnEdu workspace (e.g. /v5/ or /giao-vien)
    if (isWorkspacePage &&
        !_hasAutoSyncedThisSession &&
        (lower.contains('/v5') || lower.contains('giao-vien') || lower.contains('app.'))) {
      _hasAutoSyncedThisSession = true;
      // Tầng 1 (Nhẹ & nhanh — chạy trên MỌI mạng 4G/5G & Wi-Fi):
      // Nạp ngay Vai trò, Hồ sơ GV, LBG/TKB, SĐB chưa ký, Ký số SĐB, Giáo án, Sơ kết GVCN
      Future.delayed(const Duration(milliseconds: 800), () async {
        if (!mounted) return;
        await _detectAndSyncVnEduRoles();
        if (!mounted) return;
        await AppSharedDataStore.instance.runStartupLightSync(_bridge.pageController);
        if (mounted && !_isSyncing) {
          unawaited(_syncAllOfflineData(silent: true));
        }
      });
      Future.delayed(const Duration(seconds: 4), () {
        if (mounted) _checkAndRunDueAttendanceSchedules();
      });
    }
  }

  Future<void> _checkAndRunDueAttendanceSchedules() async {
    if (!mounted || _bridge.pageController == null) return;
    try {
      final hasDue = await AttendanceScheduleService.hasDueEntries();
      if (!hasDue) return;
      final loggedIn = await _ensureVnEduLoggedInSilently();
      if (!loggedIn || !mounted) return;
      final res = await AttendanceScheduleService.processDueEntries(
        onBridgeCall: _callBridgeAction,
      );
      final submitted = (res['submittedCount'] as num?)?.toInt() ?? 0;
      if (submitted > 0 && mounted) {
        AppSharedDataStore.instance.markDirty(SharedDataDomain.students);
        _showToast('Đã tự nhập điểm danh hẹn trước ($submitted HS) lên vnEdu!');
        if (_currentTab == 13) {
          setState(() => _diemDanhOpenTrigger++);
        }
        if (_currentTab == 14) {
          setState(() => _lopVaAnhOpenTrigger++);
        }
      }
    } catch (e) {
      debugPrint('Attendance schedule check warning: $e');
    }
  }

  String? _currentTabSyncScope() {
    switch (_currentTab) {
      case 1:
        return 'tkb';
      case 2:
        return 'notifications';
      case 3:
        return 'students';
      case 6:
        return 'lbg';
      default:
        return null;
    }
  }

  String _syncScopeLabel(String scope) {
    switch (scope) {
      case 'tkb':
        return 'Thời khóa biểu & SĐB';
      case 'notifications':
        return 'Thông báo & Cảnh báo';
      case 'students':
        return 'Danh sách học sinh';
      case 'lbg':
        return 'Lịch báo giảng';
      default:
        return 'dữ liệu';
    }
  }

  Future<void> _syncFeatureData(String scope) async {
    if (_isSyncing) return;
    if (_bridge.pageController == null) {
      _showToast('Trang vnEdu chưa sẵn sàng.');
      return;
    }

    final reachable = await _checkVnEduReachable(forceFresh: true);
    if (!reachable) {
      _showToast(
          'Không kết nối được máy chủ vnEdu. Đang hiển thị dữ liệu đã lưu trên máy.');
      return;
    }

    final url = (await _bridge.pageController?.getUrl())?.toString() ?? '';
    if (!_isVnEduWorkspaceUrl(url)) {
      final ok = await _ensureVnEduLoggedInSilently();
      if (!mounted) return;
      if (!ok) {
        _showToast('Chưa đăng nhập được vnEdu Web. Vui lòng kiểm tra tài khoản.');
        setState(() => _currentTab = 0);
        return;
      }
    }

    final label = _syncScopeLabel(scope);
    setState(() {
      _isSyncing = true;
      _statusBanner = 'Đang đồng bộ nhanh $label...';
    });

    try {
      Future<void> safeStep(
        Map<String, dynamic> msg,
        int timeoutSec, {
        bool forceRefresh = false,
      }) async {
        try {
          final act = (msg['action'] ?? '').toString();
          await SharedSyncHubService.instance.runRawOrDedupe(
            action: act,
            message: msg,
            forceRefresh: forceRefresh,
            fetcher: () => _bridge
                .handleRuntimeMessage(source: 'panel', message: msg)
                .timeout(Duration(seconds: timeoutSec), onTimeout: () => null),
          );
          SharedSyncHubService.instance.notifyMutation(act);
        } catch (e) {
          debugPrint('Quick sync [$scope] ${msg['action']} warning: $e');
        }
      }

      await safeStep({'action': 'REFRESH_LOGIN_INFO'}, 10);

      if (scope == 'tkb') {
        // Chạy song song để load nhanh tab TKB; không chặn UI bởi lượt tự ký ngầm
        await Future.wait([
          if (_dashboardData.lessons.isEmpty)
            safeStep(
                {'action': 'SYNC_UPGA_FROM_LBG', 'hocKy': 'ALL'}, 12),
          safeStep({'action': 'REFRESH_UNSIGNED_ALERTS'}, 12),
          safeStep({
            'action': 'FETCH_SDB_SIGNED',
            'options': {'backgroundAuto': true},
          }, 14),
        ]);
        await _offlineCache.markSyncedNow();
        await _reloadOfflineCache(rescheduleAlarms: true);
        unawaited(safeStep({'action': 'TRIGGER_SILENT_AUTO_SIGN'}, 25));
      } else if (scope == 'lbg') {
        await safeStep(
            {'action': 'SYNC_UPGA_FROM_LBG', 'hocKy': 'ALL'}, 18);
        await safeStep({
          'action': 'FETCH_SDB_SIGNED',
          'options': {'backgroundAuto': true},
        }, 20);
        await _offlineCache.markSyncedNow();
        await _reloadOfflineCache(rescheduleAlarms: true);
      } else if (scope == 'students') {
        await safeStep({'action': 'REFRESH_STUDENTS'}, 20);
        await _offlineCache.markSyncedNow();
        await _reloadOfflineCache(rescheduleAlarms: false);
      } else if (scope == 'notifications') {
        await safeStep({'action': 'REFRESH_UNSIGNED_ALERTS'}, 16);
        await safeStep({'action': 'TRIGGER_SILENT_AUTO_SIGN'}, 25);
        if (_bellSettings.autoSyncKySoSdbEnabled) {
          try {
            Future<List<Map<String, dynamic>>> fetchSdth(int role) async {
              final resp = await _bridge
                  .handleRuntimeMessage(
                    source: 'panel',
                    message: {
                      'action': 'MOBILE_SDTH_LIST',
                      'payload': {
                        'role': role,
                        'trangThaiKy': 1,
                        'hocKy': 0,
                        'objectType': '33',
                        'capHoc': AppSharedDataStore.instance.capHoc.toString(),
                        'limit': '500',
                      },
                    },
                  )
                  .timeout(const Duration(seconds: 18), onTimeout: () => null);
              final r = (resp is Map && resp['result'] is Map)
                  ? Map<String, dynamic>.from(resp['result'] as Map)
                  : (resp is Map ? Map<String, dynamic>.from(resp) : null);
              if (r != null && r['ok'] == true && r['items'] is List) {
                return (r['items'] as List)
                    .whereType<Map>()
                    .map((e) => Map<String, dynamic>.from(e))
                    .toList();
              }
              return <Map<String, dynamic>>[];
            }

            final results = await Future.wait([
              fetchSdth(1),
              fetchSdth(2),
              fetchSdth(3),
            ]);
            final gvbmItems = results[0];
            final gvcnItems = results[1];
            final bghItems = results[2];
            int gvcnReadyCount = 0;
            final names = <String>[];
            for (final it in gvbmItems) {
              final n = (it['full_name'] ?? it['lop'] ?? '').toString().trim();
              if (n.isNotEmpty) names.add(n);
            }
            for (final it in gvcnItems) {
              if (_isGvcnSdbItemReady(it)) {
                gvcnReadyCount++;
                final n = (it['full_name'] ?? it['lop'] ?? '').toString().trim();
                if (n.isNotEmpty && !names.contains(n)) names.add(n);
              }
            }
            for (final it in bghItems) {
              final n = (it['full_name'] ?? it['lop'] ?? '').toString().trim();
              if (n.isNotEmpty && !names.contains(n)) names.add(n);
            }
            await _offlineCache.saveKySoSdbSummary(
              gvbmPendingCount: gvbmItems.length,
              gvcnReadyCount: gvcnReadyCount,
              gvcnTotalCount: gvcnItems.length,
              bghPendingCount: bghItems.length,
              pendingNames: names,
            );
          } catch (e) {
            debugPrint('Quick sync KySo warning: $e');
          }
        }
        if (_bellSettings.soKetGvcnReminderEnabled) {
          try {
            final skResp = await _bridge
                .handleRuntimeMessage(
                  source: 'panel',
                  message: {
                    'action': 'MOBILE_SOKET_GET_STATUS',
                    'payload': {'thang': 0},
                  },
                )
                .timeout(const Duration(seconds: 18), onTimeout: () => null);
            final sk = (skResp is Map && skResp['result'] is Map)
                ? Map<String, dynamic>.from(skResp['result'] as Map)
                : (skResp is Map ? Map<String, dynamic>.from(skResp) : null);
            if (sk != null && sk['ok'] == true) {
              final isGvcn = sk['isGvcn'] == true;
              final thang = (sk['thang'] as num?)?.toInt() ?? 0;
              final lopName = (sk['lopName'] ?? '').toString();
              final totalW = (sk['totalWeeksInMonth'] as num?)?.toInt() ?? 0;
              final rawMiss = isGvcn && sk['missingEndedWeeks'] is List
                  ? (sk['missingEndedWeeks'] as List).whereType<Map>().toList()
                  : <Map>[];
              final missLabels = rawMiss.map((w) {
                final wim = w['weekInMonth'] ?? '';
                final th = w['tuanHoc'] ?? '';
                final tn = (w['tuNgay'] ?? '').toString();
                final dn = (w['denNgay'] ?? '').toString();
                return 'Tuần $wim (T$th${tn.isNotEmpty && dn.isNotEmpty ? ': $tn–$dn' : ''})';
              }).toList();
              final missNums = rawMiss
                  .map((w) => int.tryParse((w['weekInMonth'] ?? '').toString()) ?? 0)
                  .where((n) => n > 0)
                  .toList();
              await _offlineCache.saveSoKetGvcnSummary(
                thang: thang,
                lopName: lopName,
                totalWeeksInMonth: totalW,
                missingWeekLabels: missLabels,
                missingWeekNums: missNums,
              );
            }
          } catch (e) {
            debugPrint('Quick sync SoKet warning: $e');
          }
        }
        try {
          final gaResp = await _bridge
              .handleRuntimeMessage(
                source: 'panel',
                message: {'action': 'MOBILE_GADT_QUICK_SUMMARY', 'payload': {}},
              )
              .timeout(const Duration(seconds: 20), onTimeout: () => null);
          final ga = (gaResp is Map && gaResp['result'] is Map)
              ? Map<String, dynamic>.from(gaResp['result'] as Map)
              : (gaResp is Map ? Map<String, dynamic>.from(gaResp) : null);
          if (ga != null && ga['ok'] == true) {
            final rej = (ga['rejectedCount'] as num?)?.toInt() ?? 0;
            final draft = (ga['draftCount'] as num?)?.toInt() ?? 0;
            final rev = (ga['pendingReviewCount'] as num?)?.toInt() ?? 0;
            final uns = (ga['unsignedGvCount'] as num?)?.toInt() ?? 0;
            final unsNames = ga['unsignedGvNames'] is List
                ? (ga['unsignedGvNames'] as List).map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
                : <String>[];
            final revNames = ga['pendingReviewNames'] is List
                ? (ga['pendingReviewNames'] as List).map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
                : <String>[];
            await _offlineCache.saveGiaoAnSummary(
              unsignedGvCount: uns,
              pendingReviewCount: rev,
              rejectedCount: rej,
              draftCount: draft,
              unsignedGvNames: unsNames,
              pendingReviewNames: revNames,
            );
          }
        } catch (e) {
          debugPrint('Quick sync GiaoAn warning: $e');
        }
        await _offlineCache.markSyncedNow();
        await _reloadOfflineCache(rescheduleAlarms: false);
      }

      _showToast('Đã đồng bộ nhanh $label!');
    } finally {
      if (mounted) {
        setState(() {
          _isSyncing = false;
          _statusBanner = _dashboardData.lastSyncedAt.isNotEmpty
              ? 'Đã đồng bộ ${_dashboardData.lastSyncedAt}'
              : 'Sẵn sàng';
        });
      }
    }
  }

  Future<void> _syncAllOfflineData({bool silent = false}) async {
    if (_isSyncing) return;
    final nowForDaily = DateTime.now();
    final todayKey =
        '${nowForDaily.year}-${nowForDaily.month.toString().padLeft(2, '0')}-${nowForDaily.day.toString().padLeft(2, '0')}';
    String lastDaily = '';
    try {
      final prefs = await SharedPreferences.getInstance();
      lastDaily = prefs.getString('dnt_daily_morning_sync_date_v1') ?? '';
    } catch (_) {}

    // Tầng 1 (Nhẹ & nhanh — LBG/TKB, SĐB chưa ký, Ký số SĐB, Giáo án, Sơ kết GVCN):
    // Luôn tự động chạy trên MỌI mạng (4G/5G & Wi-Fi) khi mở app, chốt chặn chống lặp 2 phút cho silent.
    if (silent &&
        _lastLightOfflineSyncAt != null &&
        nowForDaily.difference(_lastLightOfflineSyncAt!) < const Duration(minutes: 2)) {
      return;
    }
    final bool needDailyMorningHeavy = !silent ||
        lastDaily != todayKey ||
        _dashboardData.students.isEmpty ||
        !AppSharedDataStore.instance.hasMorningSyncedToday;
    if (_bridge.pageController == null) {
      if (!silent) _showToast('Trang vnEdu chưa sẵn sàng.');
      return;
    }

    final reachable = await _checkVnEduReachable(forceFresh: !silent);
    if (!reachable) {
      if (!silent) {
        _showToast(
            'Không kết nối được máy chủ vnEdu. Đang hiển thị dữ liệu đã lưu trên máy.');
      }
      return;
    }

    final url = (await _bridge.pageController?.getUrl())?.toString() ?? '';
    if (!_isVnEduWorkspaceUrl(url)) {
      final ok = await _ensureVnEduLoggedInSilently();
      if (!mounted) return;
      if (!ok) {
        if (!silent) {
          _showToast('Chưa đăng nhập được vnEdu Web. Vui lòng kiểm tra tài khoản.');
          setState(() => _currentTab = 0);
        }
        return;
      }
    }

    setState(() {
      _isSyncing = true;
      _statusBanner = 'Đang đồng bộ dữ liệu...';
    });

    try {
      Future<void> safeStep(Map<String, dynamic> msg, int timeoutSec) async {
        try {
          await _bridge
              .handleRuntimeMessage(source: 'panel', message: msg)
              .timeout(Duration(seconds: timeoutSec), onTimeout: () => null);
        } catch (e) {
          debugPrint('Sync step ${msg['action']} warning: $e');
        }
      }

      // Tầng 1 (Nhẹ nhất & Cấp thiết nhất): Phiên đăng nhập -> TKB/LBG -> Tiết chưa ký SĐB
      final loginCheckResp = await _bridge
          .handleRuntimeMessage(
            source: 'panel',
            message: {'action': 'REFRESH_LOGIN_INFO'},
          )
          .timeout(const Duration(seconds: 12), onTimeout: () => null);
      final loginCheckMap = (loginCheckResp is Map && loginCheckResp['result'] is Map)
          ? Map<String, dynamic>.from(loginCheckResp['result'] as Map)
          : (loginCheckResp is Map ? Map<String, dynamic>.from(loginCheckResp) : <String, dynamic>{});
      if (_isAuthOrResourceError(loginCheckMap)) {
        final relogged = await _ensureVnEduLoggedInSilently(forceReload: true);
        if (relogged && mounted) {
          await safeStep({'action': 'REFRESH_LOGIN_INFO'}, 12);
        }
      }
      // Tầng 1 (Nhẹ & nhanh): Chạy song song 3 lệnh đọc LBG/TKB, SĐB chưa ký, Trạng thái duyệt LBG
      await Future.wait([
        safeStep({'action': 'SYNC_UPGA_FROM_LBG', 'hocKy': 'ALL'}, 20),
        safeStep({'action': 'REFRESH_UNSIGNED_ALERTS'}, 20),
        safeStep({'action': 'CHECK_LBG_APPROVAL_STATUS', 'options': {}}, 25),
      ]);
      await safeStep({'action': 'TRIGGER_SILENT_AUTO_SIGN'}, 35);

      if (_bellSettings.autoSyncKySoSdbEnabled) {
        try {
          final sharedCapHoc = AppSharedDataStore.instance.capHoc.toString();
          Future<List<Map<String, dynamic>>> fetchSdth(int role) async {
            final resp = await _bridge
                .handleRuntimeMessage(
                  source: 'panel',
                  message: {
                    'action': 'MOBILE_SDTH_LIST',
                    'payload': {
                      'role': role,
                      'trangThaiKy': 1,
                      'hocKy': 0,
                      'objectType': '33',
                      'capHoc': sharedCapHoc,
                      'limit': '500',
                    },
                  },
                )
                .timeout(const Duration(seconds: 20), onTimeout: () => null);
            final r = (resp is Map && resp['result'] is Map)
                ? Map<String, dynamic>.from(resp['result'] as Map)
                : (resp is Map ? Map<String, dynamic>.from(resp) : null);
            if (r != null && r['ok'] == true && r['items'] is List) {
              return (r['items'] as List)
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList();
            }
            return <Map<String, dynamic>>[];
          }

          late final List<Map<String, dynamic>> gvbmItems;
          late final List<Map<String, dynamic>> gvcnItems;
          late final List<Map<String, dynamic>> bghItems;
          final results = await Future.wait([fetchSdth(1), fetchSdth(2), fetchSdth(3)]);
          gvbmItems = results[0];
          gvcnItems = results[1];
          bghItems = results[2];
          int gvcnReadyCount = 0;
          final names = <String>[];
          for (final it in gvbmItems) {
            final n = (it['full_name'] ?? it['lop'] ?? '').toString().trim();
            if (n.isNotEmpty) names.add(n);
          }
          for (final it in gvcnItems) {
            if (_isGvcnSdbItemReady(it)) {
              gvcnReadyCount++;
              final n = (it['full_name'] ?? it['lop'] ?? '').toString().trim();
              if (n.isNotEmpty && !names.contains(n)) names.add(n);
            }
          }
          for (final it in bghItems) {
            final n = (it['full_name'] ?? it['lop'] ?? '').toString().trim();
            if (n.isNotEmpty && !names.contains(n)) names.add(n);
          }
          await _offlineCache.saveKySoSdbSummary(
            gvbmPendingCount: gvbmItems.length,
            gvcnReadyCount: gvcnReadyCount,
            gvcnTotalCount: gvcnItems.length,
            bghPendingCount: bghItems.length,
            pendingNames: names,
          );
          final totalPending = gvbmItems.length + gvcnReadyCount + bghItems.length;
          if (_bellSettings.kySoSdbReminderEnabled &&
              totalPending > 0 &&
              totalPending != _lastNotifiedKySoCount) {
            _lastNotifiedKySoCount = totalPending;
            unawaited(
              LessonAlarmService.instance.showKySoSdbPendingNotification(
                gvbmCount: gvbmItems.length,
                gvcnReadyCount: gvcnReadyCount,
                bghCount: bghItems.length,
                sampleNames: names,
                settings: _bellSettings,
              ),
            );
            unawaited(
              AutoActivityLogService.log(
                category: 'kyso',
                title: 'Phát hiện $totalPending tệp SĐB chờ ký số',
                detail: names.take(4).join(', '),
              ),
            );
          } else if (totalPending == 0) {
            _lastNotifiedKySoCount = 0;
          }
        } catch (e) {
          debugPrint('Auto-sync Ký số SĐB warning: $e');
        }
      }

      if (_bellSettings.soKetGvcnReminderEnabled) {
        try {
          final skResp = await _bridge
              .handleRuntimeMessage(
                source: 'panel',
                message: {
                  'action': 'MOBILE_SOKET_GET_STATUS',
                  'payload': {'thang': 0},
                },
              )
              .timeout(const Duration(seconds: 20), onTimeout: () => null);
          final sk = (skResp is Map && skResp['result'] is Map)
              ? Map<String, dynamic>.from(skResp['result'] as Map)
              : (skResp is Map ? Map<String, dynamic>.from(skResp) : null);
          if (sk != null && sk['ok'] == true) {
            final isGvcn = sk['isGvcn'] == true;
            final thang = (sk['thang'] as num?)?.toInt() ?? 0;
            final lopName = (sk['lopName'] ?? '').toString();
            final totalW = (sk['totalWeeksInMonth'] as num?)?.toInt() ?? 0;
            final rawMiss = isGvcn && sk['missingEndedWeeks'] is List
                ? (sk['missingEndedWeeks'] as List).whereType<Map>().toList()
                : <Map>[];
            final missLabels = rawMiss.map((w) {
              final wim = w['weekInMonth'] ?? '';
              final th = w['tuanHoc'] ?? '';
              final tn = (w['tuNgay'] ?? '').toString();
              final dn = (w['denNgay'] ?? '').toString();
              return 'Tuần $wim (T$th${tn.isNotEmpty && dn.isNotEmpty ? ': $tn–$dn' : ''})';
            }).toList();
            final missNums = rawMiss
                .map((w) => int.tryParse((w['weekInMonth'] ?? '').toString()) ?? 0)
                .where((n) => n > 0)
                .toList();
            await _offlineCache.saveSoKetGvcnSummary(
              thang: thang,
              lopName: lopName,
              totalWeeksInMonth: totalW,
              missingWeekLabels: missLabels,
              missingWeekNums: missNums,
            );
            final key = '$thang:${missNums.join(',')}';
            if (missLabels.isNotEmpty && key != _lastNotifiedSoKetKey) {
              _lastNotifiedSoKetKey = key;
              unawaited(
                LessonAlarmService.instance.showSoKetGvcnPendingNotification(
                  thang: thang,
                  lopName: lopName,
                  missingWeekLabels: missLabels,
                  settings: _bellSettings,
                ),
              );
            } else if (missLabels.isEmpty) {
              _lastNotifiedSoKetKey = '';
            }
          }
        } catch (e) {
          debugPrint('Auto-sync Sơ kết GVCN warning: $e');
        }
      }

      try {
        final gaSettings = await GiaoAnSettings.load();
        final gaResp = await _bridge
            .handleRuntimeMessage(
              source: 'panel',
              message: {'action': 'MOBILE_GADT_QUICK_SUMMARY', 'payload': {}},
            )
            .timeout(const Duration(seconds: 20), onTimeout: () => null);
        final ga = (gaResp is Map && gaResp['result'] is Map)
            ? Map<String, dynamic>.from(gaResp['result'] as Map)
            : (gaResp is Map ? Map<String, dynamic>.from(gaResp) : null);
        if (ga != null && ga['ok'] == true) {
          final rej = (ga['rejectedCount'] as num?)?.toInt() ?? 0;
          final draft = (ga['draftCount'] as num?)?.toInt() ?? 0;
          final rev = (ga['pendingReviewCount'] as num?)?.toInt() ?? 0;
          final uns = (ga['unsignedGvCount'] as num?)?.toInt() ?? 0;
          final unsNames = ga['unsignedGvNames'] is List
              ? (ga['unsignedGvNames'] as List).map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
              : <String>[];
          final revNames = ga['pendingReviewNames'] is List
              ? (ga['pendingReviewNames'] as List).map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
              : <String>[];
          await _offlineCache.saveGiaoAnSummary(
            unsignedGvCount: uns,
            pendingReviewCount: rev,
            rejectedCount: rej,
            draftCount: draft,
            unsignedGvNames: unsNames,
            pendingReviewNames: revNames,
          );
          if (gaSettings.autoNotifyPending) {
            final gaKey = '$rej:$draft:$rev:$uns';
            if ((rej > 0 || rev > 0 || uns > 0 || draft > 0) && gaKey != _lastNotifiedGiaoAnKey) {
              _lastNotifiedGiaoAnKey = gaKey;
              unawaited(
                LessonAlarmService.instance.showGiaoAnPendingNotification(
                  rejectedCount: rej,
                  draftCount: draft,
                  pendingReviewCount: rev,
                  unsignedGvCount: uns,
                ),
              );
              unawaited(
                AutoActivityLogService.log(
                  category: 'giaoan',
                  title: 'Kiểm tra tự động Giáo án',
                  detail: 'Từ chối: $rej • Chờ duyệt tổ: $rev • Nháp: $draft • Chưa ký: $uns',
                ),
              );
            } else if (rej == 0 && rev == 0 && uns == 0 && draft == 0) {
              _lastNotifiedGiaoAnKey = '';
            }

            // Phát hiện thay đổi trạng thái duyệt của Tổ CM / BGH trên giáo án đã tải lên
            final rawItems = ga['statusItems'];
            if (rawItems is List && rawItems.isNotEmpty) {
              try {
                final prefs = await SharedPreferences.getInstance();
                const snapKey = 'dnt_giao_an_status_snapshot_v1';
                final prevRaw = prefs.getString(snapKey);
                final prevMap = <String, String>{};
                if (prevRaw != null && prevRaw.isNotEmpty) {
                  final decoded = jsonDecode(prevRaw);
                  if (decoded is Map) {
                    decoded.forEach((k, v) {
                      prevMap[k.toString()] = v.toString();
                    });
                  }
                }
                final nextMap = <String, String>{};
                final newlyBghApproved = <String>[];
                final newlyTcmApproved = <String>[];
                final newlyRejected = <String>[];
                for (final entry in rawItems) {
                  if (entry is! Map) continue;
                  final id = (entry['id'] ?? '').toString();
                  final st = (entry['status'] ?? '').toString();
                  if (id.isEmpty) continue;
                  nextMap[id] = st;
                  if (prevMap.isNotEmpty) {
                    final oldSt = prevMap[id];
                    if (oldSt != null && oldSt != st) {
                      final ten = (entry['ten'] ?? 'Giáo án').toString();
                      final mon = (entry['mon_hoc'] ?? '').toString();
                      final label = mon.isNotEmpty ? '$ten ($mon)' : ten;
                      if ((st == '1' || st == '10') && oldSt != '1' && oldSt != '10') {
                        newlyBghApproved.add(label);
                      } else if (st == '5' && oldSt != '5' && oldSt != '1' && oldSt != '10') {
                        newlyTcmApproved.add(label);
                      } else if ((st == '2' || st == '6') && oldSt != '2' && oldSt != '6') {
                        newlyRejected.add(st == '6' ? 'Tổ từ chối: $label' : 'BGH từ chối: $label');
                      }
                    }
                  }
                }
                await prefs.setString(snapKey, jsonEncode(nextMap));
                if (newlyBghApproved.isNotEmpty ||
                    newlyTcmApproved.isNotEmpty ||
                    newlyRejected.isNotEmpty) {
                  unawaited(
                    LessonAlarmService.instance.showGiaoAnApprovalUpdateNotification(
                      bghApprovedNames: newlyBghApproved,
                      tcmApprovedNames: newlyTcmApproved,
                      rejectedNames: newlyRejected,
                    ),
                  );
                  unawaited(
                    AutoActivityLogService.log(
                      category: 'giaoan',
                      title: 'Cập nhật duyệt Giáo án (Tổ / BGH)',
                      detail:
                          'BGH duyệt: ${newlyBghApproved.length} • Tổ duyệt: ${newlyTcmApproved.length} • Từ chối: ${newlyRejected.length}',
                    ),
                  );
                }
              } catch (e) {
                debugPrint('GiaoAn status snapshot warning: $e');
              }
            }
          }
        }
      } catch (e) {
        debugPrint('Auto-sync Giáo án warning: $e');
      }

      _lastLightOfflineSyncAt = DateTime.now();
      await _offlineCache.markSyncedNow();
      await _reloadOfflineCache(rescheduleAlarms: true);
      unawaited(_maybeAutoCreateWeekendLbg());

      // Tầng 2 (Nặng hơn — tự động 1 lần/ngày vào sáng sớm hoặc lần mở đầu tiên trong ngày, hỗ trợ cả 4G/5G & Wi-Fi):
      // Danh sách HS + Dữ liệu GVBM/GVCN/BGH (RAM) + Thống kê SĐB cá nhân
      if (needDailyMorningHeavy) {
        await safeStep({'action': 'REFRESH_STUDENTS'}, 22);
        await _reloadOfflineCache(rescheduleAlarms: false);
        unawaited(
          AppSharedDataStore.instance.runDailyMorningHeavySync(
            _bridge.pageController,
            force: !silent,
          ),
        );
        // SĐB cá nhân chạy nền không chặn UI (1 lần/ngày)
        unawaited(() async {
          try {
            await _bridge
                .handleRuntimeMessage(
                  source: 'panel',
                  message: {
                    'action': 'FETCH_SDB_SIGNED',
                    'options': {
                      'mode': 'personal',
                      'rangeMode': 'all',
                      'isBgAuto': true,
                      'backgroundMode': true,
                    },
                  },
                )
                .timeout(const Duration(seconds: 90), onTimeout: () => null);
          } catch (e) {
            debugPrint('Daily morning personal SĐB warning: $e');
          }
        }());
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('dnt_daily_morning_sync_date_v1', todayKey);
        } catch (_) {}
      }

      await AutoActivityLogService.log(
        category: 'sync',
        title: silent ? 'Tự động đồng bộ Tầng 1${needDailyMorningHeavy ? " + Sáng sớm" : ""}' : 'Đồng bộ toàn diện vnEdu',
        detail:
            'LBG: ${_dashboardData.lessons.length} tiết • SĐB chưa ký: ${_dashboardData.unsignedAlerts.length} • Ký số: ${AppSharedDataStore.instance.kySoTotalPending} • Giáo án: ${AppSharedDataStore.instance.giaoAnTotalPending} • HS: ${_dashboardData.students.length}.',
      );
      if (!silent) {
        _showToast('Đã đồng bộ đầy đủ LBG, SĐB, Giáo án, HS & Kho chung!');
      }
      // Tầng 3 (Nặng nhất — CHỈ Wi-Fi, tối đa 1 lần/ngày): SĐB toàn trường + Ảnh khuôn mặt HS/GV
      unawaited(_runThrottledWifiHeavySync());
    } catch (e) {
      if (!silent) _showToast('Lỗi đồng bộ: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isSyncing = false;
          _statusBanner = _dashboardData.lastSyncedAt.isNotEmpty
              ? 'Đã đồng bộ ${_dashboardData.lastSyncedAt}'
              : 'Sẵn sàng';
        });
      }
    }
  }

  /// Tầng 3 & 4 tải ngầm theo thứ tự ưu tiên từ nhẹ -> nặng khi có Wi-Fi:
  /// 1) SĐB cá nhân (2 luồng nhẹ, tận dụng bộ nhớ đệm dùng chung)
  /// 2) SĐB toàn trường (2 luồng nhẹ, tự cập nhật bản mới nhất cho cả cá nhân & toàn trường)
  /// 3) Đồng bộ ảnh khuôn mặt học sinh (nặng nhất, ưu tiên thấp nhất)
  Future<void> _runThrottledWifiHeavySync() async {
    if (_isHeavyWifiSyncing || !_settings.autoSyncAllOnWifi) return;
    final now = DateTime.now();
    final heavyTodayKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString('dnt_daily_sdb_heavy_date_v1') == heavyTodayKey) {
        return;
      }
    } catch (_) {}
    if (_lastHeavyWifiSyncAt != null &&
        now.difference(_lastHeavyWifiSyncAt!) < const Duration(hours: 6)) {
      return;
    }
    final reqEpoch = _accountSessionEpoch;
    Future<bool> stillAllowedOnWifi() async {
      if (!mounted || !_settings.autoSyncAllOnWifi || reqEpoch != _accountSessionEpoch) {
        return false;
      }
      final net = await BackgroundPermissionService.instance.getNetworkType();
      return net == 'wifi' && reqEpoch == _accountSessionEpoch;
    }

    if (!await stillAllowedOnWifi()) return;
    _isHeavyWifiSyncing = true;
    _lastHeavyWifiSyncAt = now;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('dnt_daily_sdb_heavy_date_v1', heavyTodayKey);
    } catch (_) {}
    try {
      // Nghỉ 2s để nhường băng thông cho thao tác người dùng
      await Future.delayed(const Duration(seconds: 2));
      if (!await stillAllowedOnWifi()) return;

      // Bước 3a (Wi-Fi): Quét SĐB toàn trường (SĐB cá nhân đã tự nạp ở Tầng 2 sáng sớm)

      // Bước 3b: SĐB toàn trường (2 luồng nhẹ, dùng chung cache với SĐB cá nhân)
      try {
        await _bridge
            .handleRuntimeMessage(
              source: 'panel',
              message: {
                'action': 'FETCH_SDB_SIGNED',
                'options': {
                  'mode': 'school',
                  'scanAllSchool': true,
                  'rangeMode': 'all',
                  'isBgAuto': true,
                  'backgroundMode': true,
                },
              },
            )
            .timeout(const Duration(seconds: 180), onTimeout: () => null);
      } catch (e) {
        debugPrint('Wi-Fi bg school SĐB warning: $e');
      }

      // Nghỉ 2s trước tác vụ nặng nhất: đồng bộ ảnh học sinh
      await Future.delayed(const Duration(seconds: 2));
      if (!await stillAllowedOnWifi()) return;

      if (_dashboardData.students.isNotEmpty) {
        await FaceRecognitionService.instance.startBackgroundAutoSync(
          students: _dashboardData.students,
          onSearchOnline: _searchStudentsOnline,
          onGetDetailOnline: _getStudentDetailOnline,
          onFetchTeacherPhotos: () =>
              _callBridgeAction('MOBILE_TEACHERS_FETCH_PHOTOS', const {}),
          includeTeachers: true,
        );
      }
    } finally {
      _isHeavyWifiSyncing = false;
    }
  }

  Future<Map<String, dynamic>> _signSingleLesson(
    Map<String, dynamic> payload,
  ) async {
    if (_bridge.pageController == null) {
      return {
        'ok': false,
        'error': 'Chưa kết nối phiên đăng nhập vnEdu.',
      };
    }
    final resp = await _bridge.handleRuntimeMessage(
      source: 'panel',
      message: {'action': 'MOBILE_SIGN_SINGLE_SDB', 'payload': payload},
      onToast: _showToast,
    );
    if (resp is Map && resp['result'] is Map) {
      final result = Map<String, dynamic>.from(resp['result'] as Map);
      if (result['ok'] == true) {
        AppSharedDataStore.instance.markDirty(SharedDataDomain.sdb);
        _bridge
            .handleRuntimeMessage(
              source: 'panel',
              message: {'action': 'REFRESH_UNSIGNED_ALERTS'},
            )
            .then((_) => _reloadOfflineCache());
      }
      return result;
    }
    return {
      'ok': false,
      'error': 'Không kết nối được phiên vnEdu. Hãy kiểm tra tab vnEdu.',
    };
  }

  Future<Map<String, dynamic>> _getSingleLessonDetail(
    Map<String, dynamic> payload,
  ) async {
    if (_bridge.pageController == null) {
      return {'ok': false, 'error': 'Chưa kết nối phiên đăng nhập vnEdu.'};
    }
    final resp = await _bridge.handleRuntimeMessage(
      source: 'panel',
      message: {'action': 'MOBILE_GET_SINGLE_SDB_DETAIL', 'payload': payload},
    );
    if (resp is Map && resp['result'] is Map) {
      return Map<String, dynamic>.from(resp['result'] as Map);
    }
    return {'ok': false, 'error': 'Không tải được chi tiết tiết đã ký.'};
  }

  Future<Map<String, dynamic>> _deleteSingleLesson(
    Map<String, dynamic> payload,
  ) async {
    if (_bridge.pageController == null) {
      return {'ok': false, 'error': 'Chưa kết nối phiên đăng nhập vnEdu.'};
    }
    final resp = await _bridge.handleRuntimeMessage(
      source: 'panel',
      message: {'action': 'MOBILE_DELETE_SINGLE_SDB', 'payload': payload},
      onToast: _showToast,
    );
    if (resp is Map && resp['result'] is Map) {
      final result = Map<String, dynamic>.from(resp['result'] as Map);
      if (result['ok'] == true) {
        AppSharedDataStore.instance.markDirty(SharedDataDomain.sdb);
        _bridge
            .handleRuntimeMessage(
              source: 'panel',
              message: {'action': 'REFRESH_UNSIGNED_ALERTS'},
            )
            .then((_) => _reloadOfflineCache());
      }
      return result;
    }
    return {'ok': false, 'error': 'Không kết nối được phiên vnEdu.'};
  }

  Future<Map<String, dynamic>> _searchStudentsOnline(
    String pattern, {
    String? lop,
    String? searchField,
  }) async {
    if (_bridge.pageController == null) {
      return {'ok': false, 'error': 'Chưa kết nối phiên đăng nhập vnEdu.'};
    }
    final resp = await _bridge.handleRuntimeMessage(
      source: 'panel',
      message: {
        'action': 'MOBILE_SEARCH_STUDENT_ONLINE',
        'payload': {
          'pattern': pattern,
          if (lop != null && lop.isNotEmpty) 'lop': lop,
          if (searchField != null && searchField.isNotEmpty)
            'field': searchField,
        },
      },
      onToast: _showToast,
    );
    if (resp is Map && resp['result'] is Map) {
      return Map<String, dynamic>.from(resp['result'] as Map);
    }
    return {
      'ok': false,
      'error': 'Không kết nối được phiên vnEdu. Hãy kiểm tra tab vnEdu.',
    };
  }

  Future<Map<String, dynamic>> _getStudentDetailOnline(
    Map<String, dynamic> rawItem,
  ) async {
    if (_bridge.pageController == null) {
      return {'ok': false, 'error': 'Chưa kết nối phiên đăng nhập vnEdu.'};
    }
    final resp = await _bridge.handleRuntimeMessage(
      source: 'panel',
      message: {
        'action': 'MOBILE_GET_STUDENT_DETAIL',
        'payload': rawItem,
      },
      onToast: _showToast,
    );
    if (resp is Map && resp['result'] is Map) {
      return Map<String, dynamic>.from(resp['result'] as Map);
    }
    return {
      'ok': false,
      'error': 'Không tải được hồ sơ học sinh từ vnEdu.',
    };
  }

  Future<void> _openSdbClassPage(String lop, String tuan) async {
    final resp = await _bridge.handleRuntimeMessage(
      source: 'panel',
      message: {
        'action': 'MOBILE_GET_URLS',
        'payload': {'lop': lop, 'tuan': tuan},
      },
    );
    final url = (resp is Map && resp['result'] is Map)
        ? (resp['result']['sdbUrl'] ?? '').toString()
        : '';
    setState(() => _currentTab = 0);
    if (url.isNotEmpty) {
      await _bridge.pageController?.loadUrl(
        urlRequest: URLRequest(url: WebUri(url)),
      );
    } else {
      _showToast('Hãy đăng nhập vnEdu để mở Sổ đầu bài lớp $lop.');
    }
  }


  Future<void> _maybePromptBackgroundPermissions() async {
    if (!mounted) return;
    final prefs = await SharedPreferences.getInstance();
    if (!BackgroundPermissionService.instance.isAndroid) {
      if (prefs.getBool('dnt_ios_perm_prompted_v1') == true) return;
      await prefs.setBool('dnt_ios_perm_prompted_v1', true);
      await LessonAlarmService.instance.requestPermissions();
      return;
    }
    if (prefs.getBool('dnt_bg_perm_prompted_v2') == true) {
      if (_bellSettings.liveLessonDisplayMode == 'shade_and_lockscreen' && mounted) {
        await BackgroundPermissionService.instance
            .ensureLiveLessonLockScreenPermission(context);
      }
      return;
    }
    final status = await BackgroundPermissionService.instance.checkStatus();
    if (status.allGranted || !mounted) return;
    await prefs.setBool('dnt_bg_perm_prompted_v2', true);
    if (!mounted) return;
    final lines = <String>[
      '${status.notificationsGranted ? "✅" : "⚠️"} Gửi thông báo (nhắc tiết, SĐB, LBG)',
      '${status.ignoringBatteryOptimizations ? "✅" : "⚠️"} Chạy nền không bị tiết kiệm pin tắt ngầm',
      '${status.canScheduleExactAlarms ? "✅" : "⚠️"} Báo thức đúng giờ vào tiết',
      '${status.canUseFullScreenIntent ? "✅" : "⚠️"} Hiện báo thức khi khóa màn hình',
      if (!status.storageGranted) '⚠️ Đọc/lưu tệp giáo án & biểu mẫu',
    ];
    final grant = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.verified_user_rounded, color: Color(0xFF0068B7)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Cấp quyền cần thiết khi bắt đầu',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: Text(
          'Để ứng dụng hoạt động ổn định (báo thức tiết dạy, nhắc SĐB cuối ngày, nhắc LBG, tải/nộp giáo án), Thầy/Cô nên cấp đủ các quyền sau:\n\n'
          '${lines.join("\n")}\n\n'
          'Có thể bấm Cấp quyền nhanh bất cứ lúc nào trong tab Cài đặt.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Để sau'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.flash_on_rounded, size: 18),
            label: const Text('Cấp nhanh tất cả', maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
    if (grant == true) {
      await BackgroundPermissionService.instance.requestAllPermissions();
    }
  }

  int _accountSessionEpoch = 0;
  final Set<int> _visitedTabs = <int>{0, 1};

  Widget _lazyTab(int tabIndex, Widget Function() builder) {
    if (_currentTab == tabIndex || _visitedTabs.contains(tabIndex)) {
      return builder();
    }
    return const SizedBox.shrink();
  }
  bool _isAccountDialogShowing = false;
  bool _isSwitchingAccount = false;
  String _accountSwitchStatus = '';

  /// Kiểm tra ID tài khoản vnEdu vừa đăng nhập so với tài khoản đã gắn trên máy.
  /// Nếu khác nhau -> hỏi người dùng 2 lựa chọn:
  /// 1) Đăng nhập lại tài khoản cũ (giữ nguyên dữ liệu hiện có)
  /// 2) Dùng tài khoản mới & xóa toàn bộ dữ liệu cũ (SharedPreferences + WebView + RAM Singleton)
  Future<bool> _verifyBoundAccountOrPrompt(Map<String, dynamic> roleRes) async {
    final newUserId = (roleRes['userId'] ??
            roleRes['uid'] ??
            roleRes['user_id'] ??
            roleRes['accountId'] ??
            '')
        .toString()
        .trim();
    final newUserName = (roleRes['fullName'] ??
            roleRes['userName'] ??
            roleRes['name'] ??
            roleRes['hoTen'] ??
            '')
        .toString()
        .trim();
    final newUsername =
        (roleRes['username'] ?? roleRes['user_name'] ?? '').toString().trim();

    if (newUserId.isEmpty) {
      return true;
    }

    final bound = await _vault.loadBoundIdentity();
    final savedId = (bound['userId'] ?? '').trim();
    final savedName = (bound['userName'] ?? '').trim();
    final savedUsername = (bound['username'] ?? '').trim();

    // Lần đầu tiên hoặc đúng cùng tài khoản đã lưu
    if (savedId.isEmpty || savedId == newUserId) {
      await _vault.saveBoundIdentity(
        userId: newUserId,
        userName: newUserName,
        username: newUsername,
      );
      return true;
    }

    // Chống mở chồng hộp thoại hoặc lặp vòng khi đang chuyển phiên
    if (_isAccountDialogShowing || _isSwitchingAccount || !mounted) {
      return false;
    }
    _isAccountDialogShowing = true;
    try {
      final oldLabel = savedName.isNotEmpty
          ? '$savedName (ID: $savedId)'
          : (savedUsername.isNotEmpty
              ? '$savedUsername (ID: $savedId)'
              : 'ID: $savedId');
      final newLabel = newUserName.isNotEmpty
          ? '$newUserName (ID: $newUserId)'
          : (newUsername.isNotEmpty
              ? '$newUsername (ID: $newUserId)'
              : 'ID: $newUserId');

      final choice = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.switch_account_rounded, color: Color(0xFFD97706)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Phát hiện tài khoản vnEdu khác',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Ứng dụng đang lưu dữ liệu của tài khoản khác với tài khoản bạn vừa đăng nhập:',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 10),
                Text(
                  '• Tài khoản cũ trên máy: $oldLabel',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  '• Tài khoản mới đăng nhập: $newLabel',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Vui lòng chọn cách xử lý để tránh sai lệch và lẫn dữ liệu giữa 2 tài khoản:',
                  style: TextStyle(fontSize: 12.5),
                ),
              ],
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, 'old'),
                child: const Text('1. Đăng nhập tài khoản cũ'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                ),
                onPressed: () => Navigator.pop(ctx, 'new'),
                child: const Text('2. Dùng tài khoản mới (Xóa dữ liệu cũ)'),
              ),
            ],
          );
        },
      );

      if (!mounted) return false;

      if (choice == 'new') {
        // Bật Loading Overlay toàn màn hình ngay để chống Flash of Old Data
        setState(() {
          _isSwitchingAccount = true;
          _accountSwitchStatus = 'Đang xóa dữ liệu tài khoản cũ & làm sạch WebView...';
        });
        try {
          // Tăng epoch để hủy toàn bộ tác vụ bất đồng bộ đang chạy của tài khoản cũ
          _accountSessionEpoch++;

          // 1. Xóa sạch SharedPreferences + CookieManager + WebStorage + Cache WebView
          await _vault.wipeAllUserDataForAccountSwitch(
            webController: _bridge.pageController,
            clearCookies: true,
          );

          // 2. Reset triệt để Singleton & RAM Cache trong AppSharedDataStore
          await AppSharedDataStore.instance.resetAllForAccountSwitch();
          VnEduV2ApiService.clearDartInflight();
          HoSoGiaoDucService.clearSessionCache();
          _visitedTabs
            ..clear()
            ..addAll(const <int>{0, 1});

          // 3. Xóa bộ nhớ phiên của bridge & reset toàn bộ State trên RAM
          try {
            await _bridge.storage.setItems({'loginInfo': <String, dynamic>{}});
          } catch (_) {}

          await _vault.saveBoundIdentity(
            userId: newUserId,
            userName: newUserName,
            username: newUsername,
          );

          if (mounted) {
            setState(() {
              _dashboardData = const OfflineDashboardData();
              _detectedVnEduRoles = null;
              _hasAutoSyncedThisSession = false;
              _hasAutoDetectedRolesThisSession = false;
              _accountSwitchStatus = 'Đang nạp phiên đăng nhập mới...';
            });
          }

          // 4. Nạp lại trang SSO với xử lý fallback an toàn khi mất mạng (không để màn hình trắng)
          bool online = true;
          try {
            online = await _checkVnEduReachable().timeout(
              const Duration(seconds: 4),
              onTimeout: () => false,
            );
          } catch (_) {
            online = false;
          }

          if (online) {
            try {
              await _openSsoLogin(clearCookiesFirst: false).timeout(
                const Duration(seconds: 8),
                onTimeout: () {},
              );
            } catch (_) {}
          } else if (mounted) {
            setState(() {
              _statusBanner = 'Mất kết nối mạng khi chuyển tài khoản. Chạm để thử lại khi có mạng.';
            });
          }

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  online
                      ? 'Đã xóa sạch dữ liệu cũ & làm sạch WebView. Vui lòng đăng nhập lại tài khoản mới.'
                      : 'Đã xóa sạch dữ liệu cũ. Thiết bị đang mất mạng — hãy kết nối lại để đăng nhập tài khoản mới.',
                ),
                duration: const Duration(seconds: 4),
              ),
            );
          }
          // Trả về false vì phiên WebView vừa được làm sạch hoàn toàn để đăng nhập mới tinh
          return false;
        } finally {
          if (mounted) {
            setState(() {
              _isSwitchingAccount = false;
              _accountSwitchStatus = '';
            });
          } else {
            _isSwitchingAccount = false;
          }
        }
      }

      // Lựa chọn 1 (mặc định): Quay lại đăng nhập tài khoản cũ, giữ nguyên dữ liệu cũ
      setState(() {
        _isSwitchingAccount = true;
        _accountSwitchStatus = 'Đang đăng xuất phiên mới để quay lại tài khoản cũ...';
      });
      try {
        _accountSessionEpoch++;
        bool online = true;
        try {
          online = await _checkVnEduReachable().timeout(
            const Duration(seconds: 4),
            onTimeout: () => false,
          );
        } catch (_) {
          online = false;
        }

        if (online) {
          await _openSsoLogin(clearCookiesFirst: true).timeout(
            const Duration(seconds: 8),
            onTimeout: () {},
          );
        } else {
          await CookieManager.instance().deleteAllCookies();
          if (mounted) {
            setState(() {
              _statusBanner = 'Đã giữ nguyên dữ liệu cũ (chưa có mạng để mở trang đăng nhập).';
            });
          }
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Đã giữ nguyên dữ liệu cũ. Vui lòng đăng nhập lại bằng tài khoản cũ.',
              ),
              duration: Duration(seconds: 3),
            ),
          );
        }
        return false;
      } finally {
        if (mounted) {
          setState(() {
            _isSwitchingAccount = false;
            _accountSwitchStatus = '';
          });
        } else {
          _isSwitchingAccount = false;
        }
      }
    } finally {
      _isAccountDialogShowing = false;
    }
  }

  Future<Map<String, dynamic>> _detectAndSyncVnEduRoles({
    bool force = false,
    bool showFeedback = false,
  }) async {
    if (_roleDetectRunning) {
      return _detectedVnEduRoles ?? {'ok': false, 'error': 'Đang kiểm tra vai trò...'};
    }
    if (!force && _hasAutoDetectedRolesThisSession && _detectedVnEduRoles != null) {
      return _detectedVnEduRoles!;
    }
    if (mounted) {
      setState(() => _roleDetectRunning = true);
    } else {
      _roleDetectRunning = true;
    }
    final reqEpoch = _accountSessionEpoch;
    try {
      final res = await VnEduV2ApiService.detectVnEduRoles(
        _bridge.pageController,
        force: force,
      ).timeout(
        const Duration(seconds: 6),
        onTimeout: () => {
          'ok': false,
          'error': 'Máy chủ vnEdu phản hồi chậm. Hãy chạm lại để thử nhanh.',
        },
      );
      if (reqEpoch != _accountSessionEpoch) {
        return {
          'ok': false,
          'error': 'Phiên tài khoản đã thay đổi, hủy kết quả đồng bộ cũ.',
        };
      }
      if (res['ok'] == true) {
        final allowProceed = await _verifyBoundAccountOrPrompt(res);
        if (!allowProceed || reqEpoch != _accountSessionEpoch) {
          return {
            'ok': false,
            'error': 'Đã hủy đồng bộ tài khoản mới để quay lại tài khoản cũ.',
          };
        }
        _hasAutoDetectedRolesThisSession = true;
        AppSharedDataStore.instance.ingestRoleDetection(res);
        _offlineCache.loadDashboardData().then((d) { if (reqEpoch == _accountSessionEpoch) AppSharedDataStore.instance.ingestOfflineDashboard(d); }).catchError((_) {});
        if (mounted) {
          setState(() => _detectedVnEduRoles = res);
        } else {
          _detectedVnEduRoles = res;
        }
        try {
          final encoded = jsonEncode(res);
          await _bridge.panelController?.evaluateJavascript(
            source: 'window.dntUpdateDetectedRoles && window.dntUpdateDetectedRoles($encoded);',
          );
        } catch (_) {}
      }
      if (showFeedback && mounted) {
        final sr = (res['shortRoles'] is List)
            ? (res['shortRoles'] as List).map((e) => e.toString()).join(' • ')
            : '';
        final msg = res['ok'] == true
            ? (sr.isNotEmpty
                ? 'Đã nhận diện chức vị: $sr'
                : 'Đã quét phiên vnEdu (chưa rõ chức vị cụ thể).')
            : (res['error'] ?? 'Chưa nhận diện được chức vị. Hãy mở tab vnEdu và đăng nhập trước.').toString();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
        );
      }
      return res;
    } finally {
      if (mounted) {
        setState(() => _roleDetectRunning = false);
      } else {
        _roleDetectRunning = false;
      }
    }
  }

  Future<Map<String, dynamic>> _runAdminVnEduApiScan() async {
    final ctrl = _bridge.pageController;
    if (ctrl == null) {
      return {
        'ok': false,
        'error':
            'Trang vnEdu chưa sẵn sàng. Hãy mở tab vnEdu và đăng nhập trước khi quét.',
      };
    }
    final currentUrl = (await ctrl.getUrl())?.toString() ?? '';
    if (!currentUrl.toLowerCase().contains('vnedu.vn')) {
      return {
        'ok': false,
        'error':
            'Bạn chưa ở trong hệ thống vnEdu (URL hiện tại: ${currentUrl.isEmpty ? 'trống' : currentUrl}). Hãy mở tab vnEdu và đăng nhập trước.',
      };
    }
    final acc = _activeAccount;
    final accLabel = acc == null
        ? ''
        : (acc.label.trim().isNotEmpty ? acc.label.trim() : acc.username.trim());
    return AdminVnEduScannerService.runReadOnlyScan(
      controller: ctrl,
      accountLabel: accLabel,
    );
  }

  Future<void> _shareAdminScanFile(String filePath, String fileName) async {
    final f = File(filePath);
    if (!await f.exists()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không tìm thấy file JSON. Hãy bấm Quét lại.'),
          ),
        );
      }
      return;
    }
    await Share.shareXFiles(
      [XFile(f.path)],
      text: 'Dữ liệu quét API & Phân quyền vnEdu (chỉ đọc): $fileName',
    );
  }

  Future<void> _openSsoLogin({bool clearCookiesFirst = false}) async {
    if (clearCookiesFirst) {
      _hasAutoSyncedThisSession = false;
      _hasAutoDetectedRolesThisSession = false;
      await CookieManager.instance().deleteAllCookies();
      try {
        await _bridge.storage.setItems({'loginInfo': <String, dynamic>{}});
      } catch (_) {}
    }
    setState(() {
      _currentTab = 0;
      _statusBanner = 'Đang mở trang đăng nhập SSO vnEdu...';
    });
    await _bridge.pageController?.loadUrl(
      urlRequest: URLRequest(url: WebUri(_settings.ssoUrl)),
    );
  }



  String _cssHex(Color c) {
    final argb = c.toARGB32();
    return '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  }

  String _cssRgb(Color c) {
    final argb = c.toARGB32();
    final r = (argb >> 16) & 0xFF;
    final g = (argb >> 8) & 0xFF;
    final b = argb & 0xFF;
    return '$r, $g, $b';
  }

  Future<void> _syncPanelTheme(bool isDark) async {
    if (!mounted) return;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final scale = _settings.fontScale.clamp(0.85, 1.30);
    final bgColor = theme.scaffoldBackgroundColor;
    final cardColor = theme.cardTheme.color ?? cs.surface;
    final surfaceAlt = isDark
        ? Color.alphaBlend(cs.primary.withValues(alpha: 0.08), bgColor)
        : Color.alphaBlend(cs.primary.withValues(alpha: 0.04), cardColor);
    final borderColor = isDark
        ? cs.outlineVariant.withValues(alpha: 0.72)
        : cs.outlineVariant;
    final primary = cs.primary;
    final primaryDark = isDark
        ? Color.alphaBlend(Colors.black.withValues(alpha: 0.16), primary)
        : Color.alphaBlend(Colors.black.withValues(alpha: 0.18), primary);
    final accent = cs.secondary;
    final onPrimary = cs.onPrimary;
    final textMain = cs.onSurface;
    final textSub = cs.onSurfaceVariant;
    final textMuted = cs.onSurfaceVariant.withValues(alpha: isDark ? 0.85 : 0.82);

    _lastSyncedPanelDark = isDark;
    _lastSyncedPanelFontScale = scale;
    _lastSyncedPanelThemeSig =
        '$isDark|${primary.toARGB32()}|${accent.toARGB32()}|${bgColor.toARGB32()}|${cardColor.toARGB32()}|${scale.toStringAsFixed(2)}';

    final pHex = _cssHex(primary);
    final pDarkHex = _cssHex(primaryDark);
    final pRgb = _cssRgb(primary);
    final aHex = _cssHex(accent);
    final aRgb = _cssRgb(accent);
    final onPHex = _cssHex(onPrimary);
    final bgHex = _cssHex(bgColor);
    final cardHex = _cssHex(cardColor);
    final altHex = _cssHex(surfaceAlt);
    final borderHex = _cssHex(borderColor);
    final textHex = _cssHex(textMain);
    final subHex = _cssHex(textSub);
    final mutedHex = _cssHex(textMuted);
    final softAlpha = isDark ? '0.18' : '0.11';

    final jsVars = '(function(){'
        'var r=document.documentElement;'
        'r.classList.toggle("dnt-dark-mode",$isDark);'
        'r.classList.toggle("dark-mode",$isDark);'
        'var b=document.body;'
        'if(b){b.classList.toggle("dnt-dark-mode",$isDark);b.classList.toggle("dark-mode",$isDark);b.style.zoom="${scale.toStringAsFixed(2)}";}'
        'var vars={'
        '"--primary":"$pHex",'
        '"--primary-dark":"$pDarkHex",'
        '"--primary-rgb":"$pRgb",'
        '"--primary-soft":"rgba($pRgb,$softAlpha)",'
        '"--on-primary":"$onPHex",'
        '"--accent":"$aHex",'
        '"--accent-rgb":"$aRgb",'
        '"--accent-soft":"rgba($aRgb,$softAlpha)",'
        '"--bg":"$bgHex",'
        '"--card":"$cardHex",'
        '"--surface-alt":"$altHex",'
        '"--border":"$borderHex",'
        '"--border-light":"$borderHex",'
        '"--text":"$textHex",'
        '"--text-sub":"$subHex",'
        '"--text-muted":"$mutedHex"'
        '};'
        'Object.keys(vars).forEach(function(k){'
        '  r.style.setProperty(k,vars[k]);'
        '  if(b)b.style.setProperty(k,vars[k]);'
        '});'
        '})();';

    try {
      await _bridge.panelController?.evaluateJavascript(source: jsVars);
    } catch (_) {}
    try {
      await _bridge.pageController?.evaluateJavascript(
        source: '(function(){'
            'var r=document.documentElement;'
            'r.classList.toggle("dnt-vnedu-dark",$isDark);'
            'r.style.setProperty("--dnt-bg","$bgHex");'
            'r.style.setProperty("--dnt-surface","$cardHex");'
            'r.style.setProperty("--dnt-surface-2","$altHex");'
            'r.style.setProperty("--dnt-border","$borderHex");'
            'r.style.setProperty("--dnt-primary","$pHex");'
            'r.style.setProperty("--dnt-primary-2","$aHex");'
            'r.style.setProperty("--dnt-text","$textHex");'
            'r.style.setProperty("--dnt-muted","$mutedHex");'
            '})();',
      );
    } catch (_) {}
  }

  bool _isVnEduWorkspaceUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('vnedu.vn') &&
        !lower.contains('user.vnedu.vn') &&
        !lower.contains('/sso') &&
        (lower.contains('/v5') ||
            lower.contains('giao-vien') ||
            lower.contains('app.'));
  }

  bool _isAuthOrResourceError(Map<String, dynamic> r) {
    if (r['offline'] == true) return false;
    if (r['sessionExpired'] == true) return true;
    final err = (r['error'] ?? r['msg'] ?? r['message'] ?? '')
        .toString()
        .toLowerCase();
    if (err.isEmpty) return false;
    return err.contains('không có quyền truy cập api') ||
        err.contains('vnedu401') ||
        err.contains('hết hiệu lực') ||
        err.contains('hết hạn') ||
        err.contains('chưa có phiên') ||
        err.contains('chưa đăng nhập') ||
        err.contains('chưa kết nối phiên') ||
        err.contains('không kết nối được phiên') ||
        err.contains('chưa mở trang vnedu') ||
        err.contains('không tải được tài nguyên') ||
        err.contains('không load được') ||
        err.contains('unauthorized') ||
        err.contains('401') ||
        err.contains('403');
  }

  Future<bool> _ensureVnEduLoggedInSilently({bool forceReload = false}) async {
    if (_bridge.pageController == null) return false;

    final currentUrl = (await _bridge.pageController?.getUrl())?.toString() ?? '';
    if (!forceReload && _isVnEduWorkspaceUrl(currentUrl)) {
      return true;
    }

    if (_silentLoginFuture != null) {
      return _silentLoginFuture!;
    }

    final fut = _doSilentVnEduLogin(forceReload: forceReload);
    _silentLoginFuture = fut;
    try {
      return await fut;
    } finally {
      if (identical(_silentLoginFuture, fut)) {
        _silentLoginFuture = null;
      }
    }
  }

  Future<bool> _doSilentVnEduLogin({bool forceReload = false}) async {
    final controller = _bridge.pageController;
    if (controller == null) return false;
    final reachable = await _checkVnEduReachable(forceFresh: forceReload);
    if (!reachable) return false;
    final acc = _activeAccount;
    if (acc == null || acc.username.trim().isEmpty || acc.password.isEmpty) {
      return false;
    }

    if (mounted) {
      setState(() => _statusBanner = 'Đang tự động đăng nhập ngầm vnEdu...');
    }

    try {
      final curUrl = (await controller.getUrl())?.toString() ?? '';
      final onSso = curUrl.toLowerCase().contains('user.vnedu.vn') ||
          curUrl.toLowerCase().contains('/sso');

      if (forceReload || !onSso) {
        await controller.loadUrl(
          urlRequest: URLRequest(url: WebUri(_settings.ssoUrl)),
        );
      } else {
        // Đã ở trang SSO nhưng chưa bấm đăng nhập -> reset cờ và kích hoạt lại auto-login
        final cfg = {
          'username': acc.username,
          'password': acc.password,
          'autoLogin': true,
          'autoOpenTeacher': true,
          'customTeacherUrl': '',
        };
        await controller.evaluateJavascript(
          source: 'window.__dntSsoAttemptedForUrl = null;'
              'window.__dntTeacherAutoClicked = false;',
        );
        if (_autoLoginJs.isNotEmpty) {
          await controller.evaluateJavascript(source: _autoLoginJs);
          await controller.evaluateJavascript(
            source:
                'window.__dntRunAutoLoginAndTeacher && window.__dntRunAutoLoginAndTeacher(${jsonEncode(cfg)});',
          );
        }
      }

      // Chờ WebView tự đăng nhập ngầm vào giao diện /v5 hoặc cổng giáo viên (tối đa ~18s)
      for (int i = 0; i < 36; i++) {
        await Future.delayed(const Duration(milliseconds: 500));
        if (!mounted) return false;
        final urlNow = (await controller.getUrl())?.toString() ?? '';
        if (_isVnEduWorkspaceUrl(urlNow)) {
          await Future.delayed(const Duration(milliseconds: 900));
          return true;
        }
        // Nếu đang dừng ở trang SSO sau 3s, thử kích hoạt lại JS auto-login 1 lần
        if (i == 6 &&
            (urlNow.toLowerCase().contains('user.vnedu.vn') ||
                urlNow.toLowerCase().contains('/sso')) &&
            _autoLoginJs.isNotEmpty) {
          final cfg = {
            'username': acc.username,
            'password': acc.password,
            'autoLogin': true,
            'autoOpenTeacher': true,
            'customTeacherUrl': '',
          };
          try {
            await controller.evaluateJavascript(
              source: 'window.__dntSsoAttemptedForUrl = null;',
            );
            await controller.evaluateJavascript(source: _autoLoginJs);
            await controller.evaluateJavascript(
              source:
                  'window.__dntRunAutoLoginAndTeacher && window.__dntRunAutoLoginAndTeacher(${jsonEncode(cfg)});',
            );
          } catch (_) {}
        }
      }
      return false;
    } catch (e) {
      debugPrint('Silent vnEdu login warning: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>> _callBridgeAction(
    String action,
    Map<String, dynamic> payload,
  ) async {
    if (_bridge.pageController == null) {
      return {'ok': false, 'error': 'Chưa kết nối phiên đăng nhập vnEdu.'};
    }

    final reachable = await _checkVnEduReachable();
    if (!reachable) {
      return {
        'ok': false,
        'offline': true,
        'error':
            'Không kết nối được máy chủ vnEdu. Vui lòng kiểm tra mạng (dữ liệu trên máy vẫn dùng bình thường).',
      };
    }

    final url = (await _bridge.pageController?.getUrl())?.toString() ?? '';
    if (!_isVnEduWorkspaceUrl(url)) {
      final loggedIn = await _ensureVnEduLoggedInSilently();
      if (!loggedIn) {
        return {
          'ok': false,
          'error': 'Chưa kết nối được phiên đăng nhập vnEdu.',
        };
      }
    }

    final reqEpoch = _accountSessionEpoch;
    final upperAction = action.toUpperCase();
    final isWriteOrSignAction = upperAction.contains('UPLOAD') ||
        upperAction.contains('SIGN') ||
        upperAction.contains('DELETE') ||
        upperAction.contains('REMOVE') ||
        upperAction.contains('SAVE') ||
        upperAction.contains('CREATE') ||
        upperAction.contains('UPDATE') ||
        upperAction.contains('SUBMIT') ||
        upperAction.contains('SEND') ||
        upperAction.contains('KYSO');

    Future<Map<String, dynamic>> invokeOnce() async {
      try {
        final resp = await _bridge
            .handleRuntimeMessage(
              source: 'panel',
              message: {'action': action, 'payload': payload},
              onToast: _showToast,
            )
            .timeout(const Duration(seconds: 20));
        if (reqEpoch != _accountSessionEpoch) {
          return {
            'ok': false,
            'staleSession': true,
            'error': 'Phiên tài khoản đã thay đổi, hủy kết quả cũ.',
          };
        }
        if (resp is Map && resp['result'] is Map) {
          return Map<String, dynamic>.from(resp['result'] as Map);
        }
        if (resp is Map) {
          return Map<String, dynamic>.from(resp);
        }
        return {'ok': false, 'error': 'Không kết nối được phiên vnEdu.'};
      } on TimeoutException {
        return {
          'ok': false,
          'timeout': true,
          'transient': true,
          'error': 'Tác vụ vnEdu quá thời gian chờ (20s). Vui lòng thử lại.',
        };
      }
    }

    Future<Map<String, dynamic>> invokeWithAuthRetry() async {
      // Tuyệt đối không auto-retry các lệnh ghi / ký số / upload điểm để tránh trùng dữ liệu
      final maxAttempts = isWriteOrSignAction ? 1 : 3;
      Map<String, dynamic> res = {'ok': false, 'error': 'Không kết nối được phiên vnEdu.'};
      for (int attempt = 1; attempt <= maxAttempts; attempt++) {
        res = await invokeOnce();
        if (reqEpoch != _accountSessionEpoch) return res;
        if (res['ok'] == true || res['success'] == true) return res;

        if (_isAuthOrResourceError(res) && attempt == 1) {
          final relogged = await _ensureVnEduLoggedInSilently(forceReload: true);
          if (relogged && mounted && reqEpoch == _accountSessionEpoch) {
            if (isWriteOrSignAction) {
              // Chỉ thử lại sau khi đăng nhập lại nếu chưa gửi được do hết phiên 401
              return await invokeOnce();
            }
            continue;
          }
          return res;
        }

        final isTransient = res['timeout'] == true || res['transient'] == true;
        if (!isWriteOrSignAction && isTransient && attempt < maxAttempts) {
          final delayMs = attempt == 1 ? 400 : 900;
          await Future<void>.delayed(Duration(milliseconds: delayMs));
          continue;
        }
        break;
      }
      return res;
    }

    final result = await SharedSyncHubService.instance.runOrDedupe(
      action: action,
      payload: payload,
      fetcher: invokeWithAuthRetry,
    );
    if (result['ok'] == true || result['success'] == true) {
      SharedSyncHubService.instance.notifyMutation(action);
      _schedulePostWorkProgressVerify(action);
    }
    return result;
  }

  Future<void> _maybeAutoCreateWeekendLbg() async {
    if (_autoCreateWeekendLbgRunning) return;
    final enabled = await OfflineCacheService.isAutoCreateWeekendLbgEnabled();
    if (!enabled) return;

    final now = DateTime.now();
    // Chỉ chạy vào cuối tuần (Chủ Nhật) nếu quên chưa tạo LBG tuần mới
    if (now.weekday != DateTime.sunday) return;
    if (_dashboardData.lessons.isEmpty) return;

    _autoCreateWeekendLbgRunning = true;
    try {
      // Tìm tuần hiện tại hoặc tuần lớn nhất đã có dữ liệu
      final weekNums = _dashboardData.lessons
          .map((l) => int.tryParse(l.weekKey.replaceAll(RegExp(r'\D'), '')) ?? 0)
          .where((w) => w > 0)
          .toSet()
          .toList()
        ..sort();
      if (weekNums.isEmpty) return;

      // Xác định tuần của tuần đang kết thúc (dựa theo ngày trong tuần gần nhất <= hôm nay)
      int sourceWeekNum = weekNums.last;
      final todayDate = DateTime(now.year, now.month, now.day);
      int matchedCurrentWeek = 0;
      for (final l in _dashboardData.lessons) {
        final m = RegExp(r'(\d{1,2})/(\d{1,2})/(\d{4})').firstMatch(l.ngayFull);
        if (m == null) continue;
        final d = DateTime(
          int.parse(m.group(3)!),
          int.parse(m.group(2)!),
          int.parse(m.group(1)!),
        );
        final diff = todayDate.difference(d).inDays;
        if (diff >= 0 && diff <= 6) {
          final wn = int.tryParse(l.weekKey.replaceAll(RegExp(r'\D'), '')) ?? 0;
          if (wn > matchedCurrentWeek) matchedCurrentWeek = wn;
        }
      }
      if (matchedCurrentWeek > 0) {
        sourceWeekNum = matchedCurrentWeek;
      }

      final nextWeekNum = sourceWeekNum + 1;
      // Nếu tuần kế tiếp đã có dữ liệu rồi thì không tự tạo nữa
      if (weekNums.contains(nextWeekNum)) return;

      final stamp = '${_dashboardData.schoolYear}_$nextWeekNum';
      final lastStamp = await OfflineCacheService.getLastAutoCreatedLbgWeek();
      if (lastStamp == stamp) return;

      // Kiểm tra trực tiếp trên máy chủ vnEdu trước khi tự tạo để tuyệt đối không ghi đè tuần đã làm trên web
      if (_bridge.pageController == null) return;
      final serverCheck = await _callBridgeAction(
        'MOBILE_LBG_CHECK_WEEK_EXISTS',
        {'tuan': nextWeekNum},
      );
      if (serverCheck['ok'] != true) {
        // Không xác minh được máy chủ -> dừng an toàn, không tự tạo/ghi đè
        return;
      }
      if (serverCheck['exists'] == true) {
        await OfflineCacheService.setLastAutoCreatedLbgWeek(stamp);
        await AutoActivityLogService.log(
          category: 'lbg',
          title: 'Bỏ qua tự tạo LBG Tuần $nextWeekNum',
          detail: 'Tuần $nextWeekNum đã có sẵn LBG trên máy chủ vnEdu (${serverCheck['lessonCount'] ?? ''} tiết) — giữ nguyên, không ghi đè.',
          status: 'info',
        );
        return;
      }

      final sourceLessons = _dashboardData.lessons
          .where((l) =>
              (int.tryParse(l.weekKey.replaceAll(RegExp(r'\D'), '')) ?? 0) ==
              sourceWeekNum)
          .toList();
      if (sourceLessons.isEmpty) return;

      var newLessons = buildNextWeekLessonsFromOld(
        allLessons: _dashboardData.lessons,
        sourceWeekLessons: sourceLessons,
        targetWeekNum: nextWeekNum,
        autoIncrementPpct: true,
        skipNghi: true,
      );
      if (newLessons.isEmpty) return;

      // Tự kéo tên bài chuẩn từ vnEdu nếu đang có phiên
      if (_bridge.pageController != null) {
        final items = <Map<String, dynamic>>[];
        for (int i = 0; i < newLessons.length; i++) {
          final l = newLessons[i];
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
        final ppctRes = await _callBridgeAction(
          'MOBILE_LBG_LOOKUP_PPCT_BATCH',
          {'tuan': sourceWeekNum, 'items': items},
        );
        if (ppctRes['ok'] == true && ppctRes['results'] is Map) {
          final map = Map<String, dynamic>.from(ppctRes['results'] as Map);
          for (int i = 0; i < newLessons.length; i++) {
            final tb = (map['$i'] ?? '').toString().trim();
            if (tb.isNotEmpty) {
              newLessons[i] = newLessons[i].copyWith(tenBai: tb);
            }
          }
        }
      }

      await _offlineCache.saveCustomLbgLessons(
        newLessons,
        replaceWeekKey: '$nextWeekNum',
      );

      String detailMsg =
          'Tạo ${newLessons.length} tiết Tuần $nextWeekNum dựa theo Tuần $sourceWeekNum.';
      String logStatus = 'success';
      if (_bridge.pageController != null) {
        await _callBridgeAction('MOBILE_LBG_GEN_WEEK', {'tuan': nextWeekNum});
        final saveRes = await _callBridgeAction('MOBILE_LBG_SAVE_WEEK', {
          'tuan': nextWeekNum,
          'lessons': newLessons.map((e) => e.toCustomJson()).toList(),
        });
        if (saveRes['ok'] == true) {
          detailMsg += ' Đã đẩy trực tiếp lên vnEdu.';
        } else {
          logStatus = 'warning';
          detailMsg += ' Đã lưu sẵn trên app để bạn kiểm tra.';
        }
      }

      await OfflineCacheService.setLastAutoCreatedLbgWeek(stamp);
      await _reloadOfflineCache();
      await AutoActivityLogService.log(
        category: 'lbg',
        title: 'Tự động tạo LBG Tuần $nextWeekNum (cuối tuần)',
        detail: detailMsg,
        status: logStatus,
      );
      if (mounted) {
        _showToast('Đã tự động tạo LBG Tuần $nextWeekNum từ Tuần $sourceWeekNum!');
      }
    } catch (e) {
      await AutoActivityLogService.log(
        category: 'lbg',
        title: 'Lỗi tự động tạo LBG cuối tuần',
        detail: '$e',
        status: 'error',
      );
    } finally {
      _autoCreateWeekendLbgRunning = false;
    }
  }

  Future<void> _openAppFeature(String tabId, String title) async {
    // Kiểm tra phân tầng gói VIP tập trung (FREE < GVBM < GVCN < BGH < ADMIN)
    for (final f in _appFeatures) {
      if (f['id'] == tabId) {
        final reqTier = (f['tier'] as String?) ?? 'free';
        if (reqTier != 'free') {
          final allowed = await VipFeatureGate.ensureAccess(
            context,
            utilityTier: reqTier,
            featureTitle: title,
            featureSub: f['sub'] as String?,
            onOpenVipSettings: () {
              if (mounted) setState(() => _currentTab = 4);
            },
          );
          if (!allowed || !mounted) return;
        }
        break;
      }
    }
    if (tabId == '__tab_vnedu') {
      _switchBackToVnEduTab();
      return;
    }
    if (tabId == '__tab_tkb') {
      setState(() {
        if (_isUtilitySubTab(_currentTab)) {
          _lastUtilityTab = _currentTab;
        }
        _jumpWeekNum = null;
        _jumpThuNum = null;
        _tkbResetTick++;
        _currentTab = 1;
      });
      return;
    }
    if (tabId == '__tab_alerts') {
      setState(() {
        if (_isUtilitySubTab(_currentTab)) {
          _lastUtilityTab = _currentTab;
        }
        _currentTab = 2;
      });
      return;
    }
    if (tabId == '__tab_search') {
      setState(() {
        if (_isUtilitySubTab(_currentTab)) {
          _lastUtilityTab = _currentTab;
        }
        _currentTab = 3;
      });
      return;
    }
    if (tabId == '__tab_settings') {
      setState(() {
        if (_isUtilitySubTab(_currentTab)) {
          _lastUtilityTab = _currentTab;
        }
        _currentTab = 4;
      });
      return;
    }
    if (tabId == '__tab_utilities') {
      setState(() {
        if (!_isUtilitySubTab(_currentTab) && _currentTab != 7 && _lastUtilityTab != null) {
          _currentTab = _lastUtilityTab!;
        } else {
          _lastUtilityTab = null;
          _currentTab = 7;
        }
      });
      if (_detectedVnEduRoles == null && !_roleDetectRunning) {
        _detectAndSyncVnEduRoles();
      }
      return;
    }
    if (tabId == '__native_khdh') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 6;
      });
      return;
    }
    if (tabId == '__native_kyso_sdth') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 8;
        _kySoOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_daily_reminder') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 9;
      });
      return;
    }
    if (tabId == '__native_student_count') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 10;
      });
      return;
    }
    if (tabId == '__native_auto_log') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 11;
        _autoLogRefreshTrigger++;
      });
      return;
    }
    if (tabId == '__native_giao_an') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 12;
        _giaoAnInitialSubTab = null;
        _giaoAnInitialMineFilter = null;
        _giaoAnAutoSelectMine = false;
        _giaoAnOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_diem_danh') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 13;
        _diemDanhOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_lop_va_anh') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 14;
        _lopVaAnhOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_so_diem_gv') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 15;
        _soDiemGvOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_free_periods') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 16;
        _freePeriodsOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_handwriting_scan') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 17;
        _handwritingScanOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_tkb_builder') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 18;
        _tkbBuilderOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_salary_allowance') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 19;
        _salaryAllowanceOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_report_builder') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 20;
        _reportBuilderOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_exam_schedule') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 21;
        _examScheduleOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_gvbm_hub') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _activeFeatureTitle = 'Trung tâm GVBM 2.0';
        _currentTab = 22;
        _gvbmHubOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_gvcn_hub') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _activeFeatureTitle = 'Trợ lý GVCN 2.0';
        _currentTab = 23;
        _gvcnHubOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_bgh_dashboard') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _activeFeatureTitle = 'Điều hành BGH 2.0';
        _currentTab = 24;
        _bghDashboardOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_school_info') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _activeFeatureTitle = 'Lịch tuần & Văn bản';
        _currentTab = 25;
        _schoolInfoHubOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_hocba_sll_hub') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _activeFeatureTitle = 'Học bạ số & SLL';
        _currentTab = 26;
        _hocBaSllHubOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_hoso_giaoduc') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
          _previousNavTab = _currentTab;
        }
        _activeFeatureTitle = 'Hồ sơ giáo dục & Ký số';
        _currentTab = 27;
        _hosoGiaoDucOpenTrigger++;
      });
      return;
    }
    setState(() {
      if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) {
        _previousNavTab = _currentTab;
      }
      _activeFeatureId = tabId;
      _activeFeatureTitle = title;
      _currentTab = 5;
    });
    await Future.delayed(const Duration(milliseconds: 80));
    if (mounted) {
      await _syncPanelTheme(Theme.of(context).brightness == Brightness.dark);
    }
    await _bridge.panelController?.evaluateJavascript(source: '''
      (function() {
        var btn = document.querySelector('.tab-btn[data-tab="$tabId"]');
        if (btn) {
          btn.click();
        } else if (typeof window.dntSwitchTab === 'function') {
          window.dntSwitchTab('$tabId', true);
        }
        if ('$tabId' === 'autosign' && typeof window.dntAutoLoadSdbStats === 'function') {
          setTimeout(function() { window.dntAutoLoadSdbStats(false); }, 180);
        }
      })();
    ''');
  }

  DateTime? _parseLessonDay(LessonEntry lesson, DateTime now) {
    final raw = lesson.ngayFull.trim().isNotEmpty
        ? lesson.ngayFull.trim()
        : lesson.ngay.trim();
    final m = RegExp(r'(\d{1,2})/(\d{1,2})(?:/(\d{4}))?').firstMatch(raw);
    if (m == null) return null;
    final d = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    int y;
    if (m.group(3) != null) {
      y = int.parse(m.group(3)!);
    } else {
      y = now.year;
      if (now.month == 1 && mo == 12) {
        y = now.year - 1;
      } else if (now.month == 12 && mo == 1) {
        y = now.year + 1;
      }
    }
    return DateTime(y, mo, d);
  }

  int _extractLessonEndTiet(LessonEntry lesson) {
    final nums = RegExp(r'\d+')
        .allMatches(lesson.tietTkb)
        .map((m) => int.tryParse(m.group(0) ?? '') ?? 0)
        .where((v) => v >= 1 && v <= 5)
        .toList();
    if (nums.isEmpty) return 0;
    return nums.reduce((a, b) => a > b ? a : b);
  }

  /// Đặt hẹn giờ chính xác sau 20 giây kể từ lúc kết thúc tiết dạy tiếp theo trong ngày
  /// để tự ký SĐB & cập nhật ngầm Thống kê ký số từ SĐB ngay lập tức.
  void _scheduleNextPostLessonAutoSignTimer() {
    _postLessonExactTimer?.cancel();
    _postLessonExactTimer = null;
    if (!mounted || !_bellSettings.autoSignAfterLessonEnabled) return;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final nowSeconds = now.hour * 3600 + now.minute * 60 + now.second;

    int? nextWaitSeconds;
    for (final lesson in _dashboardData.lessons) {
      final day = _parseLessonDay(lesson, now);
      if (day == null || day != today) continue;
      final endTiet = _extractLessonEndTiet(lesson);
      if (endTiet <= 0) continue;
      final buoiCode = lesson.buoi.trim() == '2' ? '2' : '1';
      final range = _bellSettings.computePeriodTime(buoiCode, endTiet);
      final targetSeconds = range.endMinutes * 60 + 20;
      final diff = targetSeconds - nowSeconds;
      if (diff > 0 && (nextWaitSeconds == null || diff < nextWaitSeconds)) {
        nextWaitSeconds = diff;
      }
    }

    if (nextWaitSeconds != null) {
      _postLessonExactTimer = Timer(Duration(seconds: nextWaitSeconds), () {
        unawaited(_checkAndRunPostLessonAutoSign());
      });
    }
  }

  /// Ngay sau khi kết thúc tiết học hôm nay: tự ký SĐB ngầm và cập nhật lại
  /// Thống kê từ SĐB + Ký số SĐB mà không làm gián đoạn màn hình đang mở.
  Future<void> _checkAndRunPostLessonAutoSign() async {
    if (!mounted ||
        _isRunningPostLessonAutoSign ||
        _bridge.pageController == null) {
      return;
    }

    final st = await _bridge.storage.getItems(const ['savedConfig']);
    final cfg = st['savedConfig'] is Map
        ? Map<String, dynamic>.from(st['savedConfig'] as Map)
        : const <String, dynamic>{};
    if (cfg['autoSignOnLoad'] != true) {
      return;
    }
    final isAfterLessonMode = cfg['autoSignAfterLesson'] != false;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dateKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    if (_triggeredLessonEndDateKey != dateKey) {
      _triggeredLessonEndDateKey = dateKey;
      _triggeredLessonEndKeys.clear();
    }

    final nowMinutes = now.hour * 60 + now.minute;
    final newlyFinishedKeys = <String>[];
    final newlyFinishedLabels = <String>[];

    if (!isAfterLessonMode) {
      final rawTime = (cfg['autoSignAfterTime'] ?? '17:00').toString().trim();
      final targetMins = LessonBellSettings.parseHmToMinutes(rawTime, 17 * 60);
      final byTimeKey = '${dateKey}_bytime_$rawTime';
      if (nowMinutes >= targetMins && !_triggeredLessonEndKeys.contains(byTimeKey)) {
        final finishedUnsigned = LessonAlarmService.filterFinishedUnsignedAlerts(
          _dashboardData.unsignedAlerts,
          _bellSettings,
          now: now,
        );
        if (finishedUnsigned.isNotEmpty) {
          newlyFinishedKeys.add(byTimeKey);
          newlyFinishedLabels.add('Sau $rawTime (${finishedUnsigned.length} mục)');
        }
      }
    } else {
      for (final lesson in _dashboardData.lessons) {
        final day = _parseLessonDay(lesson, now);
        if (day == null || day != today) continue;
        final endTiet = _extractLessonEndTiet(lesson);
        if (endTiet <= 0) continue;
        final buoiCode = lesson.buoi.trim() == '2' ? '2' : '1';
        final range = _bellSettings.computePeriodTime(buoiCode, endTiet);
        if (nowMinutes >= range.endMinutes) {
          final key = '${dateKey}_${buoiCode}_$endTiet';
          if (!_triggeredLessonEndKeys.contains(key)) {
            newlyFinishedKeys.add(key);
            final bLabel = buoiCode == '2' ? 'Chiều' : 'Sáng';
            newlyFinishedLabels.add(
              'T$endTiet $bLabel${lesson.lop.isNotEmpty ? ' (${lesson.lop})' : ''}',
            );
          }
        }
      }
    }

    if (newlyFinishedKeys.isEmpty) {
      if (isAfterLessonMode) _scheduleNextPostLessonAutoSignTimer();
      return;
    }

    _triggeredLessonEndKeys.addAll(newlyFinishedKeys);
    _isRunningPostLessonAutoSign = true;
    try {
      SharedSyncHubService.instance.invalidateActions(
          const ['REFRESH_UNSIGNED_ALERTS', 'FETCH_SDB_SIGNED']);

      final signResp = await _bridge
          .handleRuntimeMessage(
            source: 'panel',
            message: {
              'action': 'TRIGGER_SILENT_AUTO_SIGN',
              'forceAfterLesson': true,
              'refreshStats': true,
            },
          )
          .timeout(const Duration(seconds: 45), onTimeout: () => null);

      final signMap = (signResp is Map && signResp['result'] is Map)
          ? Map<String, dynamic>.from(signResp['result'] as Map)
          : (signResp is Map ? Map<String, dynamic>.from(signResp) : null);
      final signedCount = (signMap?['signed'] as num?)?.toInt() ?? 0;

      // Luôn cập nhật ngầm Thống kê từ SĐB (sdbSignedData) sau khi kết thúc tiết
      await _bridge
          .handleRuntimeMessage(
            source: 'panel',
            message: {
              'action': 'FETCH_SDB_SIGNED',
              'options': {'backgroundAuto': true},
            },
          )
          .timeout(const Duration(seconds: 45), onTimeout: () => null);

      // Cập nhật ngầm thống kê Ký số SĐB (MOBILE_SDTH_LIST -> saveKySoSdbSummary)
      if (_bellSettings.autoSyncKySoSdbEnabled) {
        Future<List<Map<String, dynamic>>> fetchSdth(int role) async {
          final resp = await _bridge
              .handleRuntimeMessage(
                source: 'panel',
                message: {
                  'action': 'MOBILE_SDTH_LIST',
                  'payload': {
                    'role': role,
                    'trangThaiKy': 1,
                    'hocKy': 0,
                    'objectType': '33',
                    'capHoc': AppSharedDataStore.instance.capHoc.toString(),
                    'limit': '500',
                  },
                },
              )
              .timeout(const Duration(seconds: 18), onTimeout: () => null);
          final r = (resp is Map && resp['result'] is Map)
              ? Map<String, dynamic>.from(resp['result'] as Map)
              : (resp is Map ? Map<String, dynamic>.from(resp) : null);
          if (r != null && r['ok'] == true && r['items'] is List) {
            return (r['items'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          }
          return <Map<String, dynamic>>[];
        }

        final gvbmItems = await fetchSdth(1);
        final gvcnItems = await fetchSdth(2);
        final bghItems = await fetchSdth(3);
        final names = <String>[];
        for (final it in gvbmItems) {
          final n = (it['full_name'] ?? it['lop'] ?? '').toString().trim();
          if (n.isNotEmpty && !names.contains(n)) names.add(n);
        }
        int gvcnReady = 0;
        for (final it in gvcnItems) {
          if (_isGvcnSdbItemReady(it)) {
            gvcnReady++;
            final n = (it['full_name'] ?? it['lop'] ?? '').toString().trim();
            if (n.isNotEmpty && !names.contains(n)) names.add(n);
          }
        }
        for (final it in bghItems) {
          final n = (it['full_name'] ?? it['lop'] ?? '').toString().trim();
          if (n.isNotEmpty && !names.contains(n)) names.add(n);
        }
        await _offlineCache.saveKySoSdbSummary(
          gvbmPendingCount: gvbmItems.length,
          gvcnReadyCount: gvcnReady,
          gvcnTotalCount: gvcnItems.length,
          bghPendingCount: bghItems.length,
          pendingNames: names,
        );
      }

      await AutoActivityLogService.log(
        category: 'sdb',
        title: 'Hết tiết: tự ký SĐB & cập nhật thống kê ngầm',
        detail:
            '${newlyFinishedLabels.take(3).join(', ')} • Đã ký mới: $signedCount tiết • Đã đồng bộ lại Thống kê từ SĐB.',
      );

      await _reloadOfflineCache(rescheduleAlarms: false);
    } catch (e) {
      debugPrint('Post-lesson auto-sign warning: $e');
    } finally {
      _isRunningPostLessonAutoSign = false;
      _scheduleNextPostLessonAutoSignTimer();
    }
  }

  bool _isGvcnSdbItemAlreadySigned(Map<String, dynamic> it) {
    final dk = it['gvcn_da_ky'] ?? it['da_ky_gvcn'] ?? it['da_ky'];
    if (dk == 1 || dk == '1' || dk == true) return true;
    final st = (it['trang_thai_ky_gvcn'] ??
            it['trang_thai_gvcn'] ??
            it['trang_thai_ky'] ??
            '')
        .toString()
        .trim();
    if (st == '2' || st.toLowerCase().contains('đã ký')) return true;
    final nk =
        (it['ngay_ky_gvcn'] ?? it['thoi_gian_ky_gvcn'] ?? '').toString().trim();
    if (nk.isNotEmpty && nk != 'null' && nk != '0') return true;
    return false;
  }

  /// Chỉ coi tệp SĐB GVCN là "đã đủ môn phụ" khi GVCN chưa ký và tỉ lệ so_mon_ky (a/b) đạt b > 0 && a >= b.
  bool _isGvcnSdbItemReady(Map<String, dynamic> it) {
    if (_isGvcnSdbItemAlreadySigned(it)) return false;
    final soMon = (it['so_mon_ky'] ?? '').toString().trim();
    final parts = soMon.split('/');
    if (parts.length != 2) return false;
    final a = int.tryParse(parts[0].trim()) ?? 0;
    final b = int.tryParse(parts[1].trim()) ?? 0;
    return b > 0 && a >= b;
  }

  /// Sau khi hoàn thành công việc (ký SĐB, nộp/duyệt Giáo án, lưu LBG, ký SmartCA, lưu Sơ kết),
  /// tự động kiểm tra ngay tiến độ online (debounce 700ms) để cập nhật lại thông báo & badge tức thời.
  void _schedulePostWorkProgressVerify(String action) {
    const watched = <String>{
      'MOBILE_SIGN_SINGLE_SDB',
      'MOBILE_DELETE_SINGLE_SDB',
      'TRIGGER_SILENT_AUTO_SIGN',
      'MOBILE_LBG_SAVE_WEEK',
      'MOBILE_LBG_GEN_WEEK',
      'MOBILE_LBG_DELETE_WEEK',
      'MOBILE_LBG_RESTORE_LOG',
      'MOBILE_GADT_SUBMIT',
      'MOBILE_GADT_CANCEL_SUBMIT',
      'MOBILE_GADT_REVIEW',
      'MOBILE_GADT_SIGN_SMARTCA',
      'MOBILE_GADT_UPLOAD_FILE',
      'MOBILE_GADT_DELETE',
      'MOBILE_SDTH_SIGN_HASH',
      'MOBILE_SDTH_UPDATE_STATUS',
      'MOBILE_SOKET_SAVE_FULL',
    };
    if (!watched.contains(action)) return;
    _pendingPostWorkActions.add(action);
    _postWorkVerifyTimer?.cancel();
    _postWorkVerifyTimer = Timer(const Duration(milliseconds: 700), () {
      unawaited(_runPostWorkProgressVerify());
    });
  }

  Future<void> _runPostWorkProgressVerify() async {
    if (!mounted || _bridge.pageController == null) return;
    final acts = Set<String>.from(_pendingPostWorkActions);
    _pendingPostWorkActions.clear();
    if (acts.isEmpty) return;

    final needUnsigned = acts.any((a) =>
        a.contains('SDB') ||
        a.contains('LBG') ||
        a.contains('AUTO_SIGN') ||
        a.contains('SDTH'));
    final needGiaoAn = acts.any((a) => a.contains('GADT'));
    final needKySo = acts.any((a) =>
        a.contains('SDTH') || a.contains('SDB') || a.contains('AUTO_SIGN'));
    final needSoKet = acts.any((a) => a.contains('SOKET'));

    try {
      if (needUnsigned) {
        SharedSyncHubService.instance.invalidateActions(
            const ['REFRESH_UNSIGNED_ALERTS', 'FETCH_SDB_SIGNED']);
        await _bridge
            .handleRuntimeMessage(
              source: 'panel',
              message: {'action': 'REFRESH_UNSIGNED_ALERTS'},
            )
            .timeout(const Duration(seconds: 15), onTimeout: () => null);
        await _bridge
            .handleRuntimeMessage(
              source: 'panel',
              message: {
                'action': 'FETCH_SDB_SIGNED',
                'options': {'backgroundAuto': true},
              },
            )
            .timeout(const Duration(seconds: 35), onTimeout: () => null);
      }

      if (needGiaoAn) {
        SharedSyncHubService.instance
            .invalidateActions(const ['MOBILE_GADT_QUICK_SUMMARY']);
        final gaResp = await _bridge
            .handleRuntimeMessage(
              source: 'panel',
              message: {'action': 'MOBILE_GADT_QUICK_SUMMARY', 'payload': {}},
            )
            .timeout(const Duration(seconds: 16), onTimeout: () => null);
        final ga = (gaResp is Map && gaResp['result'] is Map)
            ? Map<String, dynamic>.from(gaResp['result'] as Map)
            : (gaResp is Map ? Map<String, dynamic>.from(gaResp) : null);
        if (ga != null && ga['ok'] == true) {
          final rej = (ga['rejectedCount'] as num?)?.toInt() ?? 0;
          final draft = (ga['draftCount'] as num?)?.toInt() ?? 0;
          final rev = (ga['pendingReviewCount'] as num?)?.toInt() ?? 0;
          final uns = (ga['unsignedGvCount'] as num?)?.toInt() ?? 0;
          final unsNames = ga['unsignedGvNames'] is List
              ? (ga['unsignedGvNames'] as List)
                  .map((e) => e.toString())
                  .where((e) => e.isNotEmpty)
                  .toList()
              : <String>[];
          final revNames = ga['pendingReviewNames'] is List
              ? (ga['pendingReviewNames'] as List)
                  .map((e) => e.toString())
                  .where((e) => e.isNotEmpty)
                  .toList()
              : <String>[];
          await _offlineCache.saveGiaoAnSummary(
            unsignedGvCount: uns,
            pendingReviewCount: rev,
            rejectedCount: rej,
            draftCount: draft,
            unsignedGvNames: unsNames,
            pendingReviewNames: revNames,
          );
        }
      }

      if (needSoKet) {
        final skResp = await _bridge
            .handleRuntimeMessage(
              source: 'panel',
              message: {
                'action': 'MOBILE_SOKET_GET_STATUS',
                'payload': {'thang': DateTime.now().month},
              },
            )
            .timeout(const Duration(seconds: 16), onTimeout: () => null);
        final sk = (skResp is Map && skResp['result'] is Map)
            ? Map<String, dynamic>.from(skResp['result'] as Map)
            : (skResp is Map ? Map<String, dynamic>.from(skResp) : null);
        if (sk != null && sk['ok'] == true) {
          final thang = (sk['thang'] as num?)?.toInt() ?? DateTime.now().month;
          final lopName = (sk['lopName'] ?? '').toString().trim();
          final totalW = (sk['totalWeeksInMonth'] as num?)?.toInt() ?? 0;
          final rawMiss = sk['missingWeeks'] is List
              ? (sk['missingWeeks'] as List).whereType<Map>().toList()
              : <Map>[];
          final missLabels = rawMiss.map((w) {
            final wim = w['weekInMonth'] ?? '';
            final th = w['tuanHoc'] ?? '';
            final tn = (w['tuNgay'] ?? '').toString();
            final dn = (w['denNgay'] ?? '').toString();
            return 'Tuần $wim (T$th${tn.isNotEmpty && dn.isNotEmpty ? ': $tn–$dn' : ''})';
          }).toList();
          final missNums = rawMiss
              .map((w) => int.tryParse((w['weekInMonth'] ?? '').toString()) ?? 0)
              .where((n) => n > 0)
              .toList();
          await _offlineCache.saveSoKetGvcnSummary(
            thang: thang,
            lopName: lopName,
            totalWeeksInMonth: totalW,
            missingWeekLabels: missLabels,
            missingWeekNums: missNums,
          );
        }
      }

      if (needKySo && _bellSettings.autoSyncKySoSdbEnabled) {
        Future<List<Map<String, dynamic>>> fetchSdth(int role) async {
          final resp = await _bridge
              .handleRuntimeMessage(
                source: 'panel',
                message: {
                  'action': 'MOBILE_SDTH_LIST',
                  'payload': {
                    'role': role,
                    'trangThaiKy': 1,
                    'hocKy': 0,
                    'objectType': '33',
                    'capHoc': AppSharedDataStore.instance.capHoc.toString(),
                    'limit': '500',
                  },
                },
              )
              .timeout(const Duration(seconds: 16), onTimeout: () => null);
          final r = (resp is Map && resp['result'] is Map)
              ? Map<String, dynamic>.from(resp['result'] as Map)
              : (resp is Map ? Map<String, dynamic>.from(resp) : null);
          if (r != null && r['ok'] == true && r['items'] is List) {
            return (r['items'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          }
          return <Map<String, dynamic>>[];
        }

        final gvbmItems = await fetchSdth(1);
        final gvcnItems = await fetchSdth(2);
        final bghItems = await fetchSdth(3);
        final names = <String>[];
        for (final it in gvbmItems) {
          final n = (it['full_name'] ?? it['lop'] ?? '').toString().trim();
          if (n.isNotEmpty && !names.contains(n)) names.add(n);
        }
        int gvcnReady = 0;
        for (final it in gvcnItems) {
          if (_isGvcnSdbItemReady(it)) {
            gvcnReady++;
            final n = (it['full_name'] ?? it['lop'] ?? '').toString().trim();
            if (n.isNotEmpty && !names.contains(n)) names.add(n);
          }
        }
        for (final it in bghItems) {
          final n = (it['full_name'] ?? it['lop'] ?? '').toString().trim();
          if (n.isNotEmpty && !names.contains(n)) names.add(n);
        }
        await _offlineCache.saveKySoSdbSummary(
          gvbmPendingCount: gvbmItems.length,
          gvcnReadyCount: gvcnReady,
          gvcnTotalCount: gvcnItems.length,
          bghPendingCount: bghItems.length,
          pendingNames: names,
        );
      }

      await _reloadOfflineCache(rescheduleAlarms: needUnsigned);
    } catch (e) {
      debugPrint('Post-work progress verify warning: $e');
    }
  }

  /// Tải lại toàn bộ SĐB tất cả các tuần ở chế độ nền (phục vụ thống kê thừa giờ)
  /// và báo cáo kết quả ngay khi hoàn tất mà không chặn thao tác hiện tại.
  Future<void> _runFullSdbBackgroundRescan() async {
    if (_fullSdbRescanRunning) {
      _showToast('Đang chạy tải lại SĐB toàn bộ các tuần ở chế độ nền...');
      return;
    }
    if (_bridge.pageController == null) {
      _showToast('Trang vnEdu chưa sẵn sàng.');
      return;
    }
    final url = (await _bridge.pageController?.getUrl())?.toString() ?? '';
    if (!_isVnEduWorkspaceUrl(url)) {
      final ok = await _ensureVnEduLoggedInSilently();
      if (!mounted || !ok) {
        _showToast('Chưa đăng nhập được vnEdu để quét SĐB.');
        return;
      }
    }

    setState(() {
      _fullSdbRescanRunning = true;
      _statusBanner = 'Đang chạy ngầm tải lại SĐB tất cả các tuần...';
    });
    _showToast(
      'Đã bắt đầu tải lại SĐB tất cả các tuần ở nền — bạn cứ dùng tab khác, xong sẽ tự báo cáo!',
    );

    final startAt = DateTime.now();
    try {
      SharedSyncHubService.instance.invalidateActions(
          const ['FETCH_SDB_SIGNED', 'REFRESH_UNSIGNED_ALERTS']);
      await _bridge
          .handleRuntimeMessage(
            source: 'panel',
            message: {
              'action': 'FETCH_SDB_SIGNED',
              'options': {
                'mode': 'school',
                'scanAllSchool': true,
                'rangeMode': 'all',
                'forceFullRescan': true,
                'isBgAuto': true,
                'backgroundMode': true,
              },
            },
          )
          .timeout(const Duration(seconds: 240), onTimeout: () => null);

      await _bridge
          .handleRuntimeMessage(
            source: 'panel',
            message: {'action': 'REFRESH_UNSIGNED_ALERTS'},
          )
          .timeout(const Duration(seconds: 20), onTimeout: () => null);

      await _offlineCache.markSyncedNow();
      await _reloadOfflineCache(rescheduleAlarms: true);

      final sec = DateTime.now().difference(startAt).inSeconds;
      final report =
          'Hoàn tất tải SĐB toàn bộ các tuần (${sec}s): ${_dashboardData.lessons.length} tiết LBG • ${_dashboardData.unsignedAlerts.length} tiết chưa ký cá nhân.';
      await AutoActivityLogService.log(
        category: 'sync',
        title: 'Báo cáo tải lại SĐB tất cả các tuần',
        detail: report,
      );
      if (mounted) {
        _showToast(report);
      }
    } catch (e) {
      if (mounted) {
        _showToast('Lỗi tải lại SĐB tất cả các tuần: $e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _fullSdbRescanRunning = false;
          _statusBanner = _dashboardData.lastSyncedAt.isNotEmpty
              ? 'Đã đồng bộ ${_dashboardData.lastSyncedAt}'
              : 'Sẵn sàng';
        });
      }
    }
  }

  /// Bảng Trung tâm đồng bộ dữ liệu: cho phép chủ động tải lại từng nhóm dữ liệu cần thiết.
  Future<void> _openSyncCenterSheet() async {
    if (!mounted) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(Icons.sync_rounded, color: Color(0xFF0D9488)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Trung tâm đồng bộ dữ liệu',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (_dashboardData.lastSyncedAt.isNotEmpty)
                    Text(
                      _dashboardData.lastSyncedAt,
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'App tự đồng bộ gói buổi sáng (6h–7h / 1 lần mỗi ngày) và tự kiểm tra tiến độ ngay sau khi bạn làm xong việc. Chọn mục bên dưới nếu muốn tải lại thủ công:',
                style: TextStyle(
                  fontSize: 11.5,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 12),
              _buildSyncActionTile(
                isDark: isDark,
                icon: Icons.today_rounded,
                color: const Color(0xFF0EA5E9),
                title: 'Đồng bộ nhanh hôm nay (TKB, LBG & Cảnh báo)',
                sub: 'Cập nhật lịch dạy, tiết chưa ký cá nhân và báo thức',
                onTap: () {
                  Navigator.pop(ctx);
                  SharedSyncHubService.instance.invalidateActions(const [
                    'REFRESH_LOGIN_INFO',
                    'SYNC_UPGA_FROM_LBG',
                    'FETCH_SDB_SIGNED',
                    'REFRESH_UNSIGNED_ALERTS',
                  ]);
                  unawaited(_syncFeatureData('lbg'));
                },
              ),
              _buildSyncActionTile(
                isDark: isDark,
                icon: Icons.history_toggle_off_rounded,
                color: const Color(0xFFF59E0B),
                title: _fullSdbRescanRunning
                    ? 'Đang chạy ngầm tải lại SĐB tất cả các tuần...'
                    : 'Tải lại SĐB tất cả các tuần (chạy ngầm + báo cáo)',
                sub: 'Quét lại toàn bộ các tuần phục vụ thống kê thừa giờ',
                onTap: () {
                  Navigator.pop(ctx);
                  unawaited(_runFullSdbBackgroundRescan());
                },
              ),
              _buildSyncActionTile(
                isDark: isDark,
                icon: Icons.menu_book_rounded,
                color: const Color(0xFF10B981),
                title: 'Đồng bộ Giáo án, Sơ kết & Ký số SĐB',
                sub: 'Cập nhật ngay trạng thái duyệt Giáo án và tệp chờ ký SmartCA',
                onTap: () {
                  Navigator.pop(ctx);
                  SharedSyncHubService.instance.invalidateActions(const [
                    'MOBILE_GADT_QUICK_SUMMARY',
                    'MOBILE_GADT_LIST',
                    'MOBILE_SDTH_LIST',
                    'REFRESH_UNSIGNED_ALERTS',
                  ]);
                  unawaited(_syncFeatureData('notifications'));
                },
              ),
              _buildSyncActionTile(
                isDark: isDark,
                icon: Icons.groups_rounded,
                color: const Color(0xFF6366F1),
                title: 'Đồng bộ Danh sách Học sinh & Lớp',
                sub: 'Cập nhật dữ liệu dùng chung cho Tra cứu, Điểm danh, Lớp & Ảnh, Sổ điểm',
                onTap: () {
                  Navigator.pop(ctx);
                  SharedSyncHubService.instance.invalidateActions(const [
                    'MOBILE_HS_GET_CLASSES',
                    'MOBILE_HS_LIST',
                    'MOBILE_DIEM_DANH_GET_LOPS',
                    'REFRESH_STUDENTS',
                  ]);
                  unawaited(_syncFeatureData('students'));
                },
              ),
              _buildSyncActionTile(
                isDark: isDark,
                icon: Icons.event_available_rounded,
                color: const Color(0xFF0D9488),
                title: 'Tải sẵn Tiết trống toàn trường tuần này',
                sub: 'Chuẩn bị sẵn dữ liệu LBG toàn trường để tra dạy thay tức thì',
                onTap: () async {
                  Navigator.pop(ctx);
                  SharedSyncHubService.instance.invalidateActions(const [
                    'MOBILE_LBG_GET_WEEKS',
                    'MOBILE_FREE_PERIODS_SCAN',
                  ]);
                  _showToast('Đang tải sẵn danh sách tuần & tiết trống...');
                  await _callBridgeAction('MOBILE_LBG_GET_WEEKS', {'forceRefresh': true});
                  await _callBridgeAction('MOBILE_FREE_PERIODS_SCAN', {'forceRefresh': true});
                  if (mounted) {
                    _showToast('Đã tải sẵn dữ liệu Tiết trống tuần hiện tại!');
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSyncActionTile({
    required bool isDark,
    required IconData icon,
    required Color color,
    required String title,
    required String sub,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: color, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        sub,
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUtilitiesScreen(bool isDark) {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        ...(() {
          final ordered = _orderedAppFeatures()
              .where((f) => f['hideInGrid'] != true)
              .toList();
          final visible = ordered
              .where((f) => !_hiddenFeatureIds.contains(f['id'] as String))
              .toList();
          final favList = visible
              .where((f) => _favFeatureIds.contains(f['id'] as String))
              .toList()
            ..sort((a, b) => _favFeatureIds
                .indexOf(a['id'] as String)
                .compareTo(_favFeatureIds.indexOf(b['id'] as String)));
          final otherList = visible;
          final hiddenCount = ordered.length - visible.length;

          final shortRoles = (_detectedVnEduRoles?['shortRoles'] is List)
              ? (_detectedVnEduRoles!['shortRoles'] as List)
                  .map((e) => e.toString())
                  .toList()
              : <String>[];
          final sugIds = (_detectedVnEduRoles?['suggestedFeatureIds'] is List)
              ? (_detectedVnEduRoles!['suggestedFeatureIds'] as List)
                  .map((e) => e.toString())
                  .toList()
              : <String>[];
          final sugFeatures = sugIds
              .map((sid) => visible.where((f) => f['id'] == sid).toList())
              .where((m) => m.isNotEmpty)
              .map((m) => m.first)
              .toList();

          final activeVipBadge = VipFeatureGate.badgeForUtilityTier(appVipThemeNotifier.value);
          final lopCnNames = (_detectedVnEduRoles?['lopCnNames'] is List)
              ? (_detectedVnEduRoles!['lopCnNames'] as List).map((e) => e.toString()).toList()
              : <String>[];
          final lopMonCount = (_detectedVnEduRoles?['lopMonCount'] is num)
              ? (_detectedVnEduRoles!['lopMonCount'] as num).toInt()
              : 0;
          final heroSubParts = <String>[
            if (lopCnNames.isNotEmpty) 'CN: ${lopCnNames.join(', ')}',
            if (lopMonCount > 0) '$lopMonCount lớp/môn dạy',
          ];

          return <Widget>[
            // Role Hero Card 2.1 (Chức vị viết tắt + gói VIP đang bật + lối tắt gợi ý)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    cs.primary.withValues(alpha: isDark ? 0.22 : 0.11),
                    cs.primary.withValues(alpha: isDark ? 0.08 : 0.04),
                  ],
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: cs.primary.withValues(alpha: isDark ? 0.40 : 0.26),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: cs.primary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          (activeVipBadge == 'ADMIN' || activeVipBadge == 'FREE')
                              ? activeVipBadge
                              : 'VIP $activeVipBadge',
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _roleDetectRunning
                              ? 'Đang nhận diện chức vị từ vnEdu...'
                              : (shortRoles.isNotEmpty
                                  ? shortRoles.join(' • ')
                                  : 'Chạm làm mới để nhận diện chức vị'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: cs.primary,
                          ),
                        ),
                      ),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: _roleDetectRunning
                            ? null
                            : () => _detectAndSyncVnEduRoles(force: true, showFeedback: true),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: _roleDetectRunning
                              ? SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: cs.primary,
                                  ),
                                )
                              : Icon(Icons.refresh_rounded, size: 16, color: cs.primary),
                        ),
                      ),
                    ],
                  ),
                  if (heroSubParts.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      heroSubParts.join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
                    ),
                  ],
                  const SizedBox(height: 10),
                  // 4 Trung tâm Hub 1 chạm (Trường học / GVBM / GVCN / BGH)
                  Row(
                    children: [
                      ('__native_school_info', 'Trường học', Icons.campaign_rounded, 'free', const Color(0xFF10B981)),
                      ('__native_gvbm_hub', 'GVBM', Icons.auto_stories_rounded, 'vip1', const Color(0xFF0284C7)),
                      ('__native_gvcn_hub', 'GVCN', Icons.school_rounded, 'vip2', const Color(0xFFEA580C)),
                      ('__native_bgh_dashboard', 'BGH', Icons.workspace_premium_rounded, 'vip3', const Color(0xFFD97706)),
                    ].map((hub) {
                      final hId = hub.$1;
                      final hLabel = hub.$2;
                      final hIcon = hub.$3;
                      final hTier = hub.$4;
                      final hColor = hub.$5;
                      final unlocked = VipFeatureGate.isUnlocked(hTier);
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(right: hTier == 'vip3' ? 0 : 6),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => _openAppFeature(hId, hLabel),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF0F172A).withValues(alpha: 0.72)
                                    : Colors.white.withValues(alpha: 0.90),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: hColor.withValues(alpha: unlocked ? 0.45 : 0.22),
                                ),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Icon(hIcon, size: 19, color: unlocked ? hColor : cs.onSurfaceVariant),
                                      if (!unlocked)
                                        Positioned(
                                          right: -6,
                                          top: -4,
                                          child: Icon(Icons.lock_rounded, size: 10, color: cs.onSurfaceVariant),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    hLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: unlocked ? hColor : cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  if (sugFeatures.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 34,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: sugFeatures.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 6),
                        itemBuilder: (_, idx) {
                          final sf = sugFeatures[idx];
                          final sfColor = sf['color'] as Color;
                          return ActionChip(
                            avatar: Icon(sf['icon'] as IconData, size: 15, color: sfColor),
                            label: Text(
                              (sf['navLabel'] as String?) ?? (sf['title'] as String),
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                            ),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _openAppFeature(
                              sf['id'] as String,
                              sf['title'] as String,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
            // 4-Tier VIP Filter Bar 2.2 (kèm số lượng tính năng từng gói)
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  ('all', 'Tất cả (${otherList.length})'),
                  ('free', 'FREE (${otherList.where((f) => (f['tier'] ?? 'free') == 'free').length})'),
                  ('vip1', 'GVBM (${otherList.where((f) => f['tier'] == 'vip1').length})'),
                  ('vip2', 'GVCN (${otherList.where((f) => f['tier'] == 'vip2').length})'),
                  ('vip3', 'BGH (${otherList.where((f) => f['tier'] == 'vip3').length})'),
                ].map((pair) {
                  final key = pair.$1;
                  final label = pair.$2;
                  final selected = _selectedUtilityTierFilter == key;
                  return Padding(
                    padding: const EdgeInsets.only(right: 7),
                    child: ChoiceChip(
                      label: Text(
                        label,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                      selected: selected,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _selectedUtilityTierFilter = key),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 10),
            if (_selectedUtilityTierFilter == 'all') ...[
            Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 8),
              child: Row(
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _openCustomizeUtilitiesSheet(onlyMode: 1),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.star_rounded,
                              size: 18, color: Colors.amber),
                          const SizedBox(width: 5),
                          Text(
                            'Yêu thích (${favList.length})',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: isDark
                                  ? const Color(0xFFFDE68A)
                                  : const Color(0xFFB45309),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.tune_rounded,
                            size: 14,
                            color: isDark
                                ? const Color(0xFFFDE68A).withValues(alpha: 0.8)
                                : const Color(0xFFB45309).withValues(alpha: 0.8),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  IconButton.filledTonal(
                    onPressed: _openSyncCenterSheet,
                    tooltip: 'Trung tâm đồng bộ dữ liệu',
                    style: IconButton.styleFrom(
                      minimumSize: const Size(32, 32),
                      padding: const EdgeInsets.all(6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: Icon(
                      _fullSdbRescanRunning
                          ? Icons.autorenew_rounded
                          : Icons.sync_rounded,
                      size: 17,
                    ),
                  ),
                ],
              ),
            ),
            if (favList.isNotEmpty) ...[
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 2.15,
                children: favList
                    .map((f) => _buildFeatureTile(f,
                        isDark: isDark, cs: cs, isFav: true))
                    .toList(),
              ),
              if (otherList.isNotEmpty) ...[
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.only(left: 2, bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _openCustomizeUtilitiesSheet(onlyMode: 1),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Tất cả tiện ích',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.swap_vert_rounded,
                            size: 15,
                            color: cs.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
            ],
            if (otherList.isNotEmpty) ...[
              for (final tier in _utilityTiers) ...(() {
                final tId = tier['id'] as String;
                if (_selectedUtilityTierFilter != 'all' && _selectedUtilityTierFilter != tId) {
                  return <Widget>[];
                }
                final tItems = otherList
                    .where((f) => (f['tier'] as String? ?? 'free') == tId)
                    .toList();
                if (tItems.isEmpty) return <Widget>[];
                final tColor = tier['color'] as Color;
                final tColorMid = tier['colorMid'] as Color;
                final tColorEnd = tier['colorEnd'] as Color;
                final tBorderAccent = tier['borderAccent'] as Color;
                final tBadgeText = tier['badgeText'] as Color;
                final tBadge = tier['badge'] as String;
                final tIsVip = tier['isVip'] == true;
                final tIsCrown = tier['isCrown'] == true;
                final tTitle = tier['title'] as String;
                final tSub = tier['sub'] as String;
                final tIcon = tier['icon'] as IconData;
                final tLocked = !VipFeatureGate.isUnlocked(tId);

                final borderColor = tLocked
                    ? (isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFCBD5E1))
                    : (tIsCrown
                        ? const Color(0xFFFACC15)
                            .withValues(alpha: isDark ? 0.85 : 0.78)
                        : (tIsVip
                            ? tBorderAccent
                                .withValues(alpha: isDark ? 0.68 : 0.56)
                            : tColor.withValues(alpha: isDark ? 0.38 : 0.30)));

                final headerGradColors = tIsCrown
                    ? const [
                        Color(0xFFFEF08A),
                        Color(0xFFFACC15),
                        Color(0xFFF59E0B),
                      ]
                    : (tIsVip
                        ? [tColor, tColorMid, tColorEnd]
                        : (isDark
                            ? [
                                tColor.withValues(alpha: 0.20),
                                tColorEnd.withValues(alpha: 0.06),
                              ]
                            : [
                                tColor.withValues(alpha: 0.14),
                                tColorEnd.withValues(alpha: 0.04),
                              ]));

                return <Widget>[
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: tIsCrown
                          ? (isDark
                              ? const Color(0xFF14110B)
                              : const Color(0xFFFFFBEB))
                          : (isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: borderColor,
                        width: tIsCrown ? 1.65 : (tIsVip ? 1.35 : 1.05),
                      ),
                      boxShadow: tLocked
                          ? const []
                          : [
                              BoxShadow(
                                color: tBorderAccent.withValues(
                                    alpha: tIsCrown
                                        ? (isDark ? 0.18 : 0.14)
                                        : (tIsVip ? 0.12 : 0.05)),
                                blurRadius: tIsCrown ? 16 : 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Dải tiêu đề phân tầng có vệt ánh kim chéo cho các gói VIP
                        Opacity(
                          opacity: tLocked ? 0.52 : 1.0,
                          child: ColorFiltered(
                            colorFilter: tLocked
                                ? const ColorFilter.matrix(<double>[
                                    0.42, 0.46, 0.12, 0, 0,
                                    0.32, 0.56, 0.12, 0, 0,
                                    0.32, 0.46, 0.22, 0, 0,
                                    0,    0,    0,    1, 0,
                                  ])
                                : const ColorFilter.mode(Colors.transparent, BlendMode.dst),
                            child: Stack(
                          children: [
                            Positioned.fill(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.centerLeft,
                                    end: Alignment.centerRight,
                                    colors: headerGradColors,
                                  ),
                                ),
                              ),
                            ),
                            if (tIsVip)
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _HeaderSheenPainter(
                                    opacity: tIsCrown ? 0.30 : 0.13,
                                  ),
                                ),
                              ),
                            Container(
                              padding:
                                  const EdgeInsets.fromLTRB(12, 10.5, 12, 10.5),
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(
                                    color: borderColor.withValues(alpha: 0.45),
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 35,
                                    height: 35,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      gradient: tIsCrown
                                          ? const LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: [
                                                Color(0xFF292524),
                                                Color(0xFF1C1917),
                                              ],
                                            )
                                          : (tIsVip
                                              ? null
                                              : LinearGradient(
                                                  begin: Alignment.topLeft,
                                                  end: Alignment.bottomRight,
                                                  colors: [tColor, tColorEnd],
                                                )),
                                      color: (tIsVip && !tIsCrown)
                                          ? Colors.white.withValues(alpha: 0.22)
                                          : null,
                                      borderRadius: BorderRadius.circular(11),
                                      border: tIsCrown
                                          ? Border.all(
                                              color: const Color(0xFFFEF08A)
                                                  .withValues(alpha: 0.75),
                                            )
                                          : (tIsVip
                                              ? Border.all(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.38),
                                                )
                                              : null),
                                    ),
                                    child: tIsCrown
                                        ? const _VipCrownIcon(
                                            size: 19,
                                            color: Color(0xFFFDE047),
                                          )
                                        : Icon(tIcon,
                                            size: 18, color: Colors.white),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                tTitle,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: tIsCrown
                                                      ? FontWeight.w900
                                                      : FontWeight.w800,
                                                  color: tIsCrown
                                                      ? const Color(0xFF291502)
                                                      : (tIsVip
                                                          ? Colors.white
                                                          : (isDark
                                                              ? const Color(
                                                                  0xFFF8FAFC)
                                                              : const Color(
                                                                  0xFF0F172A))),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 1.5),
                                              decoration: BoxDecoration(
                                                color: tIsCrown
                                                    ? const Color(0xFF291502)
                                                        .withValues(alpha: 0.14)
                                                    : (tIsVip
                                                        ? Colors.white
                                                            .withValues(
                                                                alpha: 0.22)
                                                        : tColor.withValues(
                                                            alpha: 0.15)),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: Text(
                                                '${tItems.length}',
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: tIsCrown
                                                      ? const Color(0xFF291502)
                                                      : (tIsVip
                                                          ? Colors.white
                                                          : tColor),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 1),
                                        Text(
                                          tSub,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.8,
                                            fontWeight: tIsCrown
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            color: tIsCrown
                                                ? const Color(0xFF451A03)
                                                    .withValues(alpha: 0.85)
                                                : (tIsVip
                                                    ? Colors.white
                                                        .withValues(alpha: 0.88)
                                                    : cs.onSurfaceVariant),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 4.5),
                                    decoration: BoxDecoration(
                                      gradient: tIsCrown
                                          ? const LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: [
                                                Color(0xFF292524),
                                                Color(0xFF1C1917),
                                              ],
                                            )
                                          : (tIsVip
                                              ? null
                                              : LinearGradient(
                                                  begin: Alignment.topLeft,
                                                  end: Alignment.bottomRight,
                                                  colors: [tColor, tColorEnd],
                                                )),
                                      color: (tIsVip && !tIsCrown)
                                          ? Colors.white
                                          : null,
                                      borderRadius: BorderRadius.circular(999),
                                      border: tIsCrown
                                          ? Border.all(
                                              color: const Color(0xFFFEF08A)
                                                  .withValues(alpha: 0.70),
                                            )
                                          : null,
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.16),
                                          blurRadius: 5,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (tLocked) ...[
                                          Icon(Icons.lock_rounded, size: 12, color: tBadgeText),
                                          const SizedBox(width: 3),
                                        ] else ...[
                                          _buildTierGlyph(
                                            tier,
                                            size: 13,
                                            color: tBadgeText,
                                          ),
                                          const SizedBox(width: 4),
                                        ],
                                        Text(
                                          tBadge,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 0.4,
                                            color: tBadgeText,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                          ),
                        ),
                        // Lưới tiện ích bên trong
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                          child: GridView.count(
                            crossAxisCount: 2,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                            childAspectRatio: 2.18,
                            children: tItems
                                .map((f) => _buildFeatureTile(
                                      f,
                                      isDark: isDark,
                                      cs: cs,
                                      isFav: _favFeatureIds
                                          .contains(f['id'] as String),
                                    ))
                                .toList(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ];
              })(),
            ],
            if (hiddenCount > 0)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Center(
                  child: TextButton.icon(
                    onPressed: _openCustomizeUtilitiesSheet,
                    icon: const Icon(Icons.visibility_outlined, size: 16),
                    label: Text(
                      'Đang ẩn $hiddenCount tiện ích • Bấm để hiện lại',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ),
          ];
        })(),
      ],
    );
  }

  Future<bool> _handleBackGesture() async {
    if (_currentTab == 5 || _currentTab == 6 || _currentTab == 8 || _currentTab == 9 || _currentTab == 10 || _currentTab == 11 || _currentTab == 12 || _currentTab == 13 || _currentTab == 14 || _currentTab == 15 || _currentTab == 16 || _currentTab == 17 || _currentTab == 18 || _currentTab == 19 || _currentTab == 20 || _currentTab == 21 || _currentTab == 22 || _currentTab == 23 || _currentTab == 24 || _currentTab == 25 || _currentTab == 26 || _currentTab == 27) {
      setState(() => _currentTab = _previousNavTab);
      return false;
    }

    if (_currentTab == 0) {
      try {
        final closedPopup = await _bridge.pageController?.evaluateJavascript(
          source:
              'window.__dntCloseActivePopup ? window.__dntCloseActivePopup() : false',
        );
        if (closedPopup == true || closedPopup?.toString() == 'true') {
          return false;
        }
      } catch (_) {}

      final canBack = await _bridge.pageController?.canGoBack() ?? false;
      if (canBack) {
        await _bridge.pageController?.goBack();
        return false;
      }

      final now = DateTime.now();
      if (_lastBackPressedAt == null ||
          now.difference(_lastBackPressedAt!) > const Duration(seconds: 2)) {
        _lastBackPressedAt = now;
        _showToast('Vuốt hoặc bấm quay lại lần nữa để thoát ứng dụng');
        return false;
      }
      return true;
    }

    _switchBackToVnEduTab();
    return false;
  }

  Future<void> _dismissAppWebOverlays() async {
    final ctrl = _bridge.pageController;
    if (ctrl == null) return;
    try {
      await ctrl.evaluateJavascript(source: r'''
        (function() {
          try {
            var closeIds = [
              'vnedu-ot-close',
              'vnedu-dnt-smartca-close',
              'vnedu-dnt-pv-close',
              'vnedu-dnt-cf-x'
            ];
            closeIds.forEach(function(id) {
              var btn = document.getElementById(id);
              if (btn && typeof btn.click === 'function') {
                try { btn.click(); } catch (_) {}
              }
            });
            var modalIds = [
              'vnedu-dnt-ot-modal',
              'vnedu-dnt-smartca-modal',
              'vnedu-dnt-smartca-confirm',
              'vnedu-dnt-kyso-files-modal',
              'vnedu-dnt-pdf-preview-modal',
              'vnedu-dnt-apisign-modal',
              'vnedu-dnt-stats-modal'
            ];
            modalIds.forEach(function(id) {
              var el = document.getElementById(id);
              if (el) { try { el.remove(); } catch (_) {} }
            });
            document.querySelectorAll('[id^="vnedu-dnt-"][id$="-modal"], [id^="vnedu-dnt-"][id$="-overlay"]').forEach(function(el) {
              try { el.remove(); } catch (_) {}
            });
          } catch (_) {}
        })();
      ''');
    } catch (_) {}
  }

  Future<void> _autoFillMissingSoKetFromAlert() async {
    if (_isFillingSoKet) return;
    if (_dashboardData.soKetMissingWeekNums.isEmpty) return;
    setState(() => _isFillingSoKet = true);
    try {
      final resp = await _bridge
          .handleRuntimeMessage(
            source: 'panel',
            message: {
              'action': 'MOBILE_SOKET_AUTO_FILL',
              'payload': {
                'thang': _dashboardData.soKetMonth,
                'targetWeeks': _dashboardData.soKetMissingWeekNums,
                'onlyEmpty': true,
              },
            },
          )
          .timeout(const Duration(seconds: 35), onTimeout: () => null);
      final r = (resp is Map && resp['result'] is Map)
          ? Map<String, dynamic>.from(resp['result'] as Map)
          : (resp is Map ? Map<String, dynamic>.from(resp) : null);
      if (r != null && r['ok'] == true) {
        await _offlineCache.saveSoKetGvcnSummary(
          thang: _dashboardData.soKetMonth,
          lopName: _dashboardData.soKetLopName,
          totalWeeksInMonth: _dashboardData.soKetTotalWeeksInMonth,
          missingWeekLabels: const [],
          missingWeekNums: const [],
        );
        _lastNotifiedSoKetKey = '';
        await _reloadOfflineCache(rescheduleAlarms: false);
        final filled = (r['filledWeeks'] is List)
            ? (r['filledWeeks'] as List).map((e) => 'Tuần $e').join(', ')
            : '';
        await AutoActivityLogService.log(
          category: 'soket',
          title: 'Đã tự điền & lưu Sơ kết GVCN (Tháng ${_dashboardData.soKetMonth})',
          detail: filled.isNotEmpty
              ? 'Lớp ${_dashboardData.soKetLopName}: $filled'
              : 'Đã kiểm tra Sơ kết lớp ${_dashboardData.soKetLopName}',
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                filled.isNotEmpty
                    ? 'Đã tự điền & lưu Sơ kết $filled (Tháng ${_dashboardData.soKetMonth}) — giữ nguyên Kế hoạch chung!'
                    : 'Đã hoàn tất kiểm tra Sơ kết GVCN.',
              ),
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Chưa điền được Sơ kết: ${r?['error'] ?? 'Hãy mở tab vnEdu để đảm bảo đã đăng nhập.'}',
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi điền Sơ kết GVCN: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isFillingSoKet = false);
    }
  }

  void _switchBackToVnEduTab() {
    if (mounted) {
      setState(() {
        if (_isUtilitySubTab(_currentTab)) {
          _lastUtilityTab = _currentTab;
        }
        _currentTab = 0;
      });
    }
    _dismissAppWebOverlays();
  }

  /// Mở thẳng phân hệ gốc trên tab vnEdu Web (không dùng popup ghép dữ liệu chung)
  Future<void> _openVnEduExtModule(String openClass, String title) async {
    if (!mounted) return;
    await _openVnEduExtModuleInWeb(openClass, title);
  }

  /// Chỉ mở trên tab WebView vnEdu khi người dùng chủ động bấm nút 🌐 "Mở web gốc"
  Future<void> _openVnEduExtModuleInWeb(String openClass, String title) async {
    _switchBackToVnEduTab();
    final res = await VnEduV2ApiService.openVnEduModule(
      _bridge.pageController,
      openClass: openClass,
      fallbackTitle: title,
    );
    if (!mounted) return;
    if (res['ok'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đã mở "$title" trên vnEdu Web.'),
          duration: const Duration(seconds: 2),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            (res['error'] ?? 'Không mở được "$title". Hãy đăng nhập vnEdu trước.').toString(),
          ),
        ),
      );
    }
  }

  Future<void> _handleDownloadRequest(DownloadStartRequest req) async {
    final urlStr = req.url.toString();
    _showToast('Đang tải tệp từ vnEdu...');
    try {
      final cookies = await CookieManager.instance().getCookies(url: req.url);
      final cookieHeader =
          cookies.map((c) => '${c.name}=${c.value}').join('; ');
      final resp = await http.get(
        Uri.parse(urlStr),
        headers: {
          if (cookieHeader.isNotEmpty) 'Cookie': cookieHeader,
          'User-Agent': _desktopUserAgent,
        },
      ).timeout(const Duration(seconds: 30));

      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final dir = await getTemporaryDirectory();
        final rawName = req.suggestedFilename?.trim().isNotEmpty == true
            ? req.suggestedFilename!.trim()
            : 'vnedu_file_${DateTime.now().millisecondsSinceEpoch}.pdf';
        final safeName =
            rawName.replaceAll(RegExp(r'[^\w.\-\u00C0-\u1EF9 ]+'), '_');
        final file = File('${dir.path}/$safeName');
        await file.writeAsBytes(resp.bodyBytes, flush: true);
        await Share.shareXFiles([XFile(file.path)], text: safeName);
      } else {
        _showToast('Không thể tải tệp (HTTP ${resp.statusCode})');
      }
    } catch (e) {
      _showToast('Lỗi tải tệp: $e');
    }
  }

  InAppWebViewSettings _buildVnEduWebViewSettings() {
    return InAppWebViewSettings(
      javaScriptEnabled: true,
      domStorageEnabled: true,
      databaseEnabled: true,
      thirdPartyCookiesEnabled: true,
      sharedCookiesEnabled: true,
      cacheEnabled: true,
      clearSessionCache: false,
      useWideViewPort: true,
      loadWithOverviewMode: true,
      supportZoom: true,
      builtInZoomControls: true,
      displayZoomControls: false,
      horizontalScrollBarEnabled: true,
      verticalScrollBarEnabled: true,
      textZoom: 100,
      mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
      allowFileAccessFromFileURLs: true,
      allowUniversalAccessFromFileURLs: true,
      allowsInlineMediaPlayback: true,
      mediaPlaybackRequiresUserGesture: false,
      javaScriptCanOpenWindowsAutomatically: true,
      supportMultipleWindows: false,
      useOnDownloadStart: true,
      userAgent: _desktopUserAgent,
    );
  }

  Future<void> _handleVnEdu401Recovery() async {
    final now = DateTime.now();
    if (_last401RecoverAt != null &&
        now.difference(_last401RecoverAt!) < const Duration(seconds: 20)) {
      return;
    }
    if (_last401RecoverAt != null &&
        now.difference(_last401RecoverAt!) > const Duration(minutes: 3)) {
      _consecutive401Count = 0;
    }
    if (_consecutive401Count >= 2) {
      _showToast('Phiên vnEdu hết hiệu lực (vnedu401). Vui lòng đăng nhập lại.');
      return;
    }
    _last401RecoverAt = now;
    _consecutive401Count++;
    final clearCookies = _consecutive401Count >= 2;
    _showToast(
      clearCookies
          ? 'Phiên vnEdu bị lỗi cookie (vnedu401) — đang làm mới cookie & đăng nhập lại...'
          : 'Phiên vnEdu hết hiệu lực (vnedu401) — đang tự đăng nhập lại...',
    );
    await _openSsoLogin(clearCookiesFirst: clearCookies);
  }

  /// Kiểm tra kết nối thực tế tới máy chủ vnEdu (DNS + TCP 443) trước khi tải dữ liệu.
  /// Cache kết quả online trong 4 giây để tránh gọi mạng thừa khi chạy nhiều bước liên tiếp.
  Future<bool> _checkVnEduReachable({bool forceFresh = false}) async {
    final now = DateTime.now();
    if (!forceFresh &&
        _vnEduOnline &&
        _lastReachableOkAt != null &&
        now.difference(_lastReachableOkAt!) < const Duration(seconds: 4)) {
      return true;
    }

    bool ok = false;
    try {
      final addrs = await InternetAddress.lookup('vnedu.vn')
          .timeout(const Duration(seconds: 2));
      if (addrs.isNotEmpty && addrs.first.rawAddress.isNotEmpty) {
        final sock = await Socket.connect(
          addrs.first,
          443,
          timeout: const Duration(milliseconds: 2200),
        );
        sock.destroy();
        ok = true;
      }
    } catch (_) {
      ok = false;
    }

    if (ok) {
      final wasOffline = !_vnEduOnline;
      _lastReachableOkAt = DateTime.now();
      _offlineReconnectTimer?.cancel();
      _offlineReconnectTimer = null;
      if (mounted && wasOffline) {
        setState(() {
          _vnEduOnline = true;
          _checkingReconnect = false;
        });
        unawaited(_onVnEduBackOnline());
      } else if (!_vnEduOnline) {
        _vnEduOnline = true;
      }
      return true;
    }

    _markVnEduOffline();
    return false;
  }

  void _markVnEduOffline() {
    _lastReachableOkAt = null;
    if (mounted) {
      if (_vnEduOnline || _checkingReconnect) {
        setState(() {
          _vnEduOnline = false;
          _checkingReconnect = false;
          _statusBanner = 'Mất kết nối vnEdu — đang dùng dữ liệu trên máy';
        });
      }
    } else {
      _vnEduOnline = false;
    }
    _startOfflineReconnectWatcher();
  }

  void _startOfflineReconnectWatcher() {
    if (_offlineReconnectTimer != null && _offlineReconnectTimer!.isActive) {
      return;
    }
    _offlineReconnectTimer = Timer.periodic(const Duration(seconds: 6), (_) async {
      if (!mounted) {
        _offlineReconnectTimer?.cancel();
        _offlineReconnectTimer = null;
        return;
      }
      if (_vnEduOnline) {
        _offlineReconnectTimer?.cancel();
        _offlineReconnectTimer = null;
        return;
      }
      await _checkVnEduReachable(forceFresh: true);
    });
  }

  Future<void> _onVnEduBackOnline() async {
    _webErrorRetryCount = 0;
    _consecutive401Count = 0;
    if (mounted) {
      setState(() {
        _statusBanner = 'Đã có mạng trở lại — đang kết nối vnEdu...';
      });
    }
    final ok = await _ensureVnEduLoggedInSilently(forceReload: true);
    if (!mounted) return;
    if (ok) {
      setState(() => _statusBanner = 'Đã kết nối lại vnEdu');
      if (!_hasAutoSyncedThisSession) {
        unawaited(_syncAllOfflineData(silent: true));
      }
    }
  }

  Widget _buildOfflineBanner() {
    return Material(
      color: const Color(0xFF92400E),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            const Icon(Icons.wifi_off_rounded, color: Colors.white, size: 16),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Mất kết nối vnEdu — đang dùng dữ liệu trên máy',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              onTap: _checkingReconnect
                  ? null
                  : () async {
                      if (mounted) setState(() => _checkingReconnect = true);
                      final ok = await _checkVnEduReachable(forceFresh: true);
                      if (mounted && !ok) {
                        setState(() => _checkingReconnect = false);
                        _showToast('Vẫn chưa kết nối được máy chủ vnEdu.');
                      }
                    },
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _checkingReconnect ? 'Đang thử...' : 'Thử lại',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String get _appBarTitle {
    switch (_currentTab) {
      case 0:
        return 'VnEdu Tools - DNT';
      case 1:
        return 'Thời khóa biểu';
      case 2:
        return 'Thông báo';
      case 3:
        return 'Tra cứu học sinh';
      case 4:
        return 'Cài đặt';
      case 5:
        return _activeFeatureId == 'autosign' ? 'Sổ đầu bài' : _activeFeatureTitle;
      case 6:
        return 'Lịch báo giảng';
      case 7:
        return 'Tiện ích';
      case 8:
        return 'Sổ đầu bài';
      case 9:
        return 'Nhắc nhở hàng ngày';
      case 10:
        return 'Đếm học sinh';
      case 11:
        return 'Nhật ký tự động';
      case 12:
        return 'Quản lý Giáo án';
      case 13:
        return 'Điểm danh lớp';
      case 14:
        return 'Lớp & Ảnh';
      case 15:
        return 'Sổ điểm giáo viên';
      case 16:
        return 'Tìm tiết trống';
      case 17:
        return 'Scan chữ viết tay';
      default:
        return 'VnEdu Tools - DNT';
    }
  }

  Widget _buildSdbUnifiedTabBar({
    required bool isDark,
    required int kySoPendingCount,
    required int missingLessonCount,
  }) {
    final cs = Theme.of(context).colorScheme;
    final spec = appVipThemeSpec(appVipThemeNotifier.value);
    final isKySoActive = _currentTab == 8;
    final isWriteActive = _currentTab == 5 && _activeFeatureId == 'autosign';

    Widget buildTab({
      required String label,
      required IconData icon,
      required bool selected,
      required int badgeCount,
      required VoidCallback onTap,
    }) {
      final bg = selected
          ? cs.primary
          : (isDark ? spec.darkScaffold : cs.surfaceContainerHighest.withValues(alpha: 0.6));
      final fg = selected ? cs.onPrimary : cs.onSurfaceVariant;
      final badgeBg = selected
          ? cs.onPrimary.withValues(alpha: 0.22)
          : cs.primary.withValues(alpha: isDark ? 0.24 : 0.14);
      final badgeFg = selected ? cs.onPrimary : cs.primary;

      return Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(13),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(13),
              border: selected
                  ? null
                  : Border.all(
                      color: (isDark ? spec.darkCardBorder : spec.lightCardBorder)
                          .withValues(alpha: 0.8),
                    ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 17, color: fg),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                ),
                if (badgeCount > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$badgeCount',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: badgeFg,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: isDark ? spec.darkSurface : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: (isDark ? spec.darkCardBorder : spec.lightCardBorder)
                .withValues(alpha: 0.7),
          ),
        ),
      ),
      child: Row(
        children: [
          buildTab(
            label: 'Ký số SmartCA',
            icon: Icons.verified_rounded,
            selected: isKySoActive,
            badgeCount: kySoPendingCount,
            onTap: () {
              if (_currentTab != 8) {
                setState(() => _currentTab = 8);
              }
            },
          ),
          const SizedBox(width: 8),
          buildTab(
            label: 'Ghi SĐB',
            icon: Icons.draw_rounded,
            selected: isWriteActive,
            badgeCount: missingLessonCount,
            onTap: () {
              if (!isWriteActive) {
                _openAppFeature('autosign', 'Sổ đầu bài');
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildScrollableBottomBar({
    required bool isDark,
    required int totalAlerts,
  }) {
    final cs = Theme.of(context).colorScheme;
    final spec = appVipThemeSpec(appVipThemeNotifier.value);
    final bgColor = isDark
        ? spec.darkSurface
        : Color.alphaBlend(
            spec.lightPrimary.withValues(alpha: 0.03),
            Colors.white,
          );
    final borderColor = isDark ? spec.darkCardBorder : spec.lightCardBorder;
    final activePrimary = cs.primary;
    final activeSecondary = cs.secondary;
    final inactiveColor = cs.onSurfaceVariant;
    final pillPrimary =
        activePrimary.withValues(alpha: isDark ? 0.22 : 0.14);
    final pillSecondary =
        activeSecondary.withValues(alpha: isDark ? 0.22 : 0.14);

    Widget buildItem({
      required String label,
      required IconData icon,
      required IconData activeIcon,
      required bool selected,
      required VoidCallback onTap,
      bool isOrangeAccent = false,
      int badgeCount = 0,
    }) {
      final fg = selected
          ? (isOrangeAccent ? activeSecondary : activePrimary)
          : inactiveColor;
      final pill = isOrangeAccent ? pillSecondary : pillPrimary;

      Widget iconWidget = Icon(
        selected ? activeIcon : icon,
        size: 22,
        color: fg,
      );
      if (badgeCount > 0) {
        iconWidget = Badge(
          backgroundColor: const Color(0xFFF37021),
          label: Text('$badgeCount'),
          child: iconWidget,
        );
      }

      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          constraints: const BoxConstraints(minWidth: 78),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: BoxDecoration(
                  color: selected ? pill : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: iconWidget,
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      );
    }

    bool isItemSelected(String id) {
      switch (id) {
        case '__tab_vnedu':
          return _currentTab == 0;
        case '__tab_tkb':
          return _currentTab == 1;
        case '__tab_alerts':
          return _currentTab == 2;
        case '__tab_search':
          return _currentTab == 3;
        case '__tab_settings':
          return _currentTab == 4;
        case '__native_khdh':
          return _currentTab == 6;
        case '__native_kyso_sdth':
          return _currentTab == 8 || (_currentTab == 5 && _activeFeatureId == 'autosign');
        case '__native_daily_reminder':
          return _currentTab == 9;
        case '__native_student_count':
          return _currentTab == 10;
        case '__native_auto_log':
          return _currentTab == 11;
        case '__native_giao_an':
          return _currentTab == 12;
        case '__native_diem_danh':
          return _currentTab == 13;
        case '__native_lop_va_anh':
          return _currentTab == 14;
        case '__native_so_diem_gv':
          return _currentTab == 15;
        case '__native_free_periods':
          return _currentTab == 16;
        case '__native_handwriting_scan':
          return _currentTab == 17;
        case '__native_tkb_builder':
          return _currentTab == 18;
        case '__native_salary_allowance':
          return _currentTab == 19;
        case '__native_report_builder':
          return _currentTab == 20;
        case '__native_exam_schedule':
          return _currentTab == 21;
        case '__native_gvbm_hub':
          return _currentTab == 22;
        case '__native_gvcn_hub':
          return _currentTab == 23;
        case '__native_hocba_sll_hub':
          return _currentTab == 26;
        case '__native_hoso_giaoduc':
          return _currentTab == 27;
        case '__native_bgh_dashboard':
          return _currentTab == 24;
        case '__native_school_info':
          return _currentTab == 25;
        case '__tab_utilities':
          return false;
        default:
          return _currentTab == 5 && _activeFeatureId == id;
      }
    }

    final anyDirectSelected = _bottomBarIds.any(isItemSelected);
    final isUtilitiesSelected = _currentTab == 7 || !anyDirectSelected;

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(top: BorderSide(color: borderColor, width: 0.8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.07),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            height: 2,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: spec.gradientColors
                    .map((c) => c.withValues(alpha: isDark ? 0.85 : 0.72))
                    .toList(),
              ),
            ),
          ),
          SafeArea(
        top: false,
        child: SizedBox(
          height: 68,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: _bottomBarIds.map((id) {
                final f = _featureMetaById(id);
                if (f == null) return const SizedBox.shrink();
                final isUtil = id == '__tab_utilities';
                final ic = f['icon'] as IconData;
                return buildItem(
                  label: _shortNavLabel(f),
                  icon: ic,
                  activeIcon: ic,
                  selected: isUtil ? isUtilitiesSelected : isItemSelected(id),
                  isOrangeAccent: isUtil,
                  badgeCount: id == '__tab_alerts' ? totalAlerts : 0,
                  onTap: () => _openAppFeature(id, f['title'] as String),
                );
              }).toList(),
            ),
          ),
        ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppSharedDataStore.instance.setActiveTabIndex(_currentTab);
    if (!_initialized) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 12),
              Text('Đang khởi tạo VnEdu Tools - DNT...'),
            ],
          ),
        ),
      );
    }

    _visitedTabs.add(_currentTab);
    final themeNow = Theme.of(context);
    final csNow = themeNow.colorScheme;
    final isDark = themeNow.brightness == Brightness.dark;
    final cardNow = themeNow.cardTheme.color ?? csNow.surface;
    final panelThemeSig =
        '$isDark|${csNow.primary.toARGB32()}|${csNow.secondary.toARGB32()}|${themeNow.scaffoldBackgroundColor.toARGB32()}|${cardNow.toARGB32()}|${_settings.fontScale.clamp(0.85, 1.30).toStringAsFixed(2)}';
    if ((_lastSyncedPanelDark != isDark ||
            _lastSyncedPanelFontScale != _settings.fontScale ||
            _lastSyncedPanelThemeSig != panelThemeSig) &&
        _bridge.panelController != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncPanelTheme(isDark);
      });
    }
    final hiddenRem = HiddenRemindersService.instance;
    final finishedAlertCount = LessonAlarmService.filterFinishedUnsignedAlerts(
      _dashboardData.unsignedAlerts,
      _bellSettings,
    )
        .where((a) => !hiddenRem.isHidden(
              HiddenRemindersService.unsignedSdbKey(
                a.tuan,
                a.ngay,
                a.tiet,
                a.lop,
              ),
            ))
        .length;
    final needNextWeekLbgCount =
        (LessonAlarmService.shouldShowNextWeekLbgReminder(
                  _dashboardData.lessons,
                  _bellSettings,
                ) &&
                !hiddenRem.isHidden(HiddenRemindersService.kNextWeekLbg))
            ? 1
            : 0;
    final kySoBadge = (_bellSettings.kySoSdbReminderEnabled &&
            (_dashboardData.kySoGvbmPendingCount +
                    _dashboardData.kySoGvcnReadyCount +
                    _dashboardData.kySoBghPendingCount) >
                0 &&
            !hiddenRem.isHidden(HiddenRemindersService.kKySoSdb))
        ? 1
        : 0;
    final soKetBadge = (_bellSettings.soKetGvcnReminderEnabled &&
            _dashboardData.soKetMissingWeekLabels.isNotEmpty &&
            !hiddenRem.isHidden(HiddenRemindersService.kSoKetGvcn))
        ? 1
        : 0;
    final rawFilteredPpct = LessonAlarmService.countFilteredPpctIssues(
      _dashboardData.lessons,
      _dashboardData.ppctIssueCount,
      _bellSettings,
    );
    final filteredPpctCount = hiddenRem.isHidden(HiddenRemindersService.kPpctIssues)
        ? 0
        : (rawFilteredPpct > 0 ? rawFilteredPpct : _dashboardData.ppctIssueCount);
    final giaoAnBadge = ((_dashboardData.giaoAnUnsignedGvCount > 0 &&
                !hiddenRem.isHidden(HiddenRemindersService.kGiaoAnUnsigned))
            ? 1
            : 0) +
        ((_dashboardData.giaoAnPendingReviewCount > 0 &&
                !hiddenRem.isHidden(HiddenRemindersService.kGiaoAnPendingReview))
            ? 1
            : 0) +
        ((_dashboardData.giaoAnRejectedCount > 0 &&
                !hiddenRem.isHidden(HiddenRemindersService.kGiaoAnRejected))
            ? 1
            : 0) +
        ((_dashboardData.giaoAnMissingSubjects.isNotEmpty &&
                _dashboardData.giaoAnMissingWeekNum > 0 &&
                !hiddenRem.isHidden(HiddenRemindersService.kGiaoAnMissing))
            ? 1
            : 0);
    final lbgTransferBadge =
        (_dashboardData.lbgMissingTransferWeeks.isNotEmpty &&
                !hiddenRem.isHidden(HiddenRemindersService.kLbgTransfer))
            ? 1
            : 0;
    final lawUpdateBadge = (_pendingLawUpdate != null &&
            !hiddenRem.isHidden(HiddenRemindersService.kLawUpdate))
        ? 1
        : 0;
    final totalAlerts = finishedAlertCount +
        (filteredPpctCount > 0 ? 1 : 0) +
        lbgTransferBadge +
        kySoBadge +
        giaoAnBadge +
        soKetBadge +
        needNextWeekLbgCount +
        lawUpdateBadge;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final shouldExit = await _handleBackGesture();
        if (shouldExit && mounted) {
          SystemNavigator.pop();
        }
      },
      child: Stack(
        children: [
          Scaffold(
        appBar: AppBar(
          leading: (_currentTab == 5 || _currentTab == 6 || _currentTab == 8 || _currentTab == 9 || _currentTab == 10 || _currentTab == 11 || _currentTab == 12 || _currentTab == 13 || _currentTab == 14 || _currentTab == 15 || _currentTab == 16 || _currentTab == 17 || _currentTab == 18 || _currentTab == 19 || _currentTab == 20 || _currentTab == 21 || _currentTab == 22 || _currentTab == 23 || _currentTab == 24 || _currentTab == 25 || _currentTab == 26 || _currentTab == 27)
              ? IconButton(
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: () => setState(() {
                    _lastUtilityTab = null;
                    _currentTab = _previousNavTab;
                  }),
                )
              : null,
          title: Row(
            children: [
              if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9 && _currentTab != 10 && _currentTab != 11 && _currentTab != 12 && _currentTab != 13 && _currentTab != 14 && _currentTab != 15 && _currentTab != 16 && _currentTab != 17 && _currentTab != 18 && _currentTab != 19 && _currentTab != 20 && _currentTab != 21 && _currentTab != 22 && _currentTab != 23 && _currentTab != 24 && _currentTab != 25 && _currentTab != 26 && _currentTab != 27) ...[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFF0068B7).withValues(alpha: 0.25),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0068B7).withValues(alpha: 0.12),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: Image.asset(
                      'assets/extension/images/icon128.png',
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(width: 9),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            _appBarTitle,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                              color: isDark
                                  ? const Color(0xFFF8FAFC)
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ValueListenableBuilder<AppUpdateDownloadState>(
                          valueListenable: AppUpdateService.instance.downloadState,
                          builder: (ctx, dl, _) {
                            final upd = _availableUpdate;
                            final isDl = upd != null && dl.isDownloadingFor(upd.version);
                            final isReady = upd != null && dl.isReadyFor(upd.version);
                            final List<Color> pillColors = isDl
                                ? const [Color(0xFF0284C7), Color(0xFF2563EB)]
                                : (upd != null
                                    ? const [Color(0xFF059669), Color(0xFF10B981)]
                                    : const [Color(0xFF0068B7), Color(0xFFF37021)]);
                            final String pillLabel = isDl
                                ? 'Đang tải ${dl.percent}%'
                                : (isReady
                                    ? 'Cài đặt v${upd.version}'
                                    : (upd != null
                                        ? 'Cập nhật v${upd.version}'
                                        : (_checkingUpdate
                                            ? 'Đang kiểm tra...'
                                            : 'v$kAppVersion')));
                            return GestureDetector(
                              onTap: _checkAppUpdateManually,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(colors: pillColors),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  pillLabel,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        ValueListenableBuilder<String>(
                          valueListenable: appVipThemeNotifier,
                          builder: (_, vipTier, __) {
                            final spec = appVipThemeSpec(vipTier);
                            final isBgh = spec.id == 'bgh';
                            return Padding(
                              padding: const EdgeInsets.only(left: 5),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6.5, vertical: 2),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      spec.badgeBgStart,
                                      spec.badgeBgEnd,
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                  boxShadow: [
                                    BoxShadow(
                                      color: spec.badgeBgStart
                                          .withValues(alpha: 0.35),
                                      blurRadius: 6,
                                      offset: const Offset(0, 1),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (isBgh)
                                      _VipCrownIcon(
                                        size: 10.5,
                                        color: spec.badgeFg,
                                      )
                                    else
                                      Icon(
                                        spec.icon,
                                        size: 10.5,
                                        color: spec.badgeFg,
                                      ),
                                    const SizedBox(width: 3),
                                    Text(
                                      spec.badge,
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 0.3,
                                        color: spec.badgeFg,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _dashboardData.lastSyncedAt.isNotEmpty
                              ? Icons.cloud_done_rounded
                              : Icons.cloud_off_rounded,
                          size: 14,
                          color: _dashboardData.lastSyncedAt.isNotEmpty
                              ? const Color(0xFF10B981)
                              : (isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B)),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            _statusBanner,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              fontStyle: FontStyle.italic,
                              color: isDark
                                  ? const Color(0xFFCBD5E1)
                                  : const Color(0xFF334155),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            if (_currentTab == 0)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Tooltip(
                  message: 'Làm mới trang vnEdu',
                  child: Material(
                    color: isDark
                        ? const Color(0xFFF37021).withValues(alpha: 0.22)
                        : const Color(0xFFFFF7ED),
                    borderRadius: BorderRadius.circular(11),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(11),
                      onTap: () {
                        setState(() => _statusBanner = 'Đang làm mới trang vnEdu...');
                        _bridge.pageController?.reload();
                      },
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 7),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFFF37021).withValues(alpha: 0.45)
                                : const Color(0xFFFED7AA),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.refresh_rounded,
                              size: 16,
                              color: isDark
                                  ? const Color(0xFFFDBA74)
                                  : const Color(0xFFEA580C),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Làm\nmới',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 10,
                                height: 1.08,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? const Color(0xFFFDBA74)
                                    : const Color(0xFFEA580C),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            // VnEdu Blue Compact Icon-Only Sync Button (Đồng bộ toàn bộ)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Tooltip(
                message: 'Đồng bộ toàn bộ dữ liệu',
                child: Material(
                  color: Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: isDark ? 0.20 : 0.12),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _isSyncing ? null : () => _syncAllOfflineData(),
                    child: SizedBox(
                      width: 38,
                      height: 38,
                      child: Center(
                        child: _isSyncing
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              )
                            : Icon(
                                Icons.sync_rounded,
                                color: Theme.of(context).colorScheme.primary,
                                size: 21,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ),


          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3),
            child: ValueListenableBuilder<double>(
              valueListenable: _webProgressNotifier,
              builder: (_, progress, __) {
                if (_currentTab == 0 && progress > 0 && progress < 1) {
                  return LinearProgressIndicator(
                    value: progress,
                    minHeight: 3,
                    backgroundColor: const Color(0xFFE2E8F0),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFF2563EB)),
                  );
                }
                return ValueListenableBuilder<String>(
                  valueListenable: appVipThemeNotifier,
                  builder: (_, vipTier, __) {
                    final spec = appVipThemeSpec(vipTier);
                    return Container(
                      height: 2.5,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: spec.gradientColors
                              .map((c) => c.withValues(alpha: isDark ? 0.90 : 0.78))
                              .toList(),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
        body: Column(
          children: [
            if (!_vnEduOnline) _buildOfflineBanner(),
            if (_currentTab == 8 || (_currentTab == 5 && _activeFeatureId == 'autosign'))
              _buildSdbUnifiedTabBar(
                isDark: isDark,
                kySoPendingCount: _dashboardData.kySoGvbmPendingCount +
                    _dashboardData.kySoGvcnReadyCount +
                    _dashboardData.kySoBghPendingCount,
                missingLessonCount: finishedAlertCount,
              ),
            Expanded(
              child: IndexedStack(
          index: _currentTab,
          children: [
            // 0: Trang chủ vnEdu Web (Auto-SSO)
            InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(_settings.ssoUrl)),
              initialSettings: _buildVnEduWebViewSettings(),
              initialUserScripts: UnmodifiableListView<UserScript>([
                UserScript(
                  source: 'window.__dntBridgeRole = "page";\n$_bridgeJs',
                  injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                ),
              ]),
              onWebViewCreated: (controller) {
                _bridge.attachHandlers(
                  controller,
                  isPanel: false,
                  onToast: _showToast,
                  onAuthStatus: (evt) {
                    final detail = (evt['detail'] ?? '').toString();
                    final status = (evt['status'] ?? '').toString();
                    if (mounted && detail.isNotEmpty) {
                      setState(() => _statusBanner = detail);
                    }
                    if (status == 'captcha_required' ||
                        status == 'login_error') {
                      _showToast(detail);
                    } else if (status == 'session_expired_401') {
                      _handleVnEdu401Recovery();
                    }
                  },
                );
              },
              onProgressChanged: (controller, progress) {
                if (mounted) _webProgressNotifier.value = progress / 100.0;
              },
              onLoadStop: (controller, url) async {
                final urlStr = url?.toString() ?? '';
                if (_isVnEduWorkspaceUrl(urlStr)) {
                  _webErrorRetryCount = 0;
                  _lastReachableOkAt = DateTime.now();
                  if (!_vnEduOnline && mounted) {
                    _offlineReconnectTimer?.cancel();
                    _offlineReconnectTimer = null;
                    setState(() {
                      _vnEduOnline = true;
                      _checkingReconnect = false;
                    });
                  }
                }
                if (mounted && urlStr.isNotEmpty) {
                  setState(() {
                    _statusBanner = urlStr.contains('user.vnedu.vn')
                        ? 'Đăng nhập SSO vnEdu'
                        : 'vnEdu • ${Uri.tryParse(urlStr)?.host ?? "vnedu.vn"}';
                  });
                }
                await _injectExtensionAndAutoLogin(controller, urlStr);
              },
              onReceivedError: (controller, request, error) {
                if (request.isForMainFrame == true) {
                  _markVnEduOffline();
                  if (_webErrorRetryCount < 3) {
                    _webErrorRetryCount++;
                    Future.delayed(const Duration(seconds: 4), () {
                      if (!mounted) return;
                      _ensureVnEduLoggedInSilently(forceReload: true);
                    });
                  }
                }
              },
              onDownloadStartRequest: (controller, req) async {
                await _handleDownloadRequest(req);
              },
            ),

            // 1: Thời khóa biểu
            TimetableScreen(
              data: _dashboardData,
              bellSettings: _bellSettings,
              isSyncing: _isSyncing,
              initialWeekNum: _jumpWeekNum,
              initialThuNum: _jumpThuNum,
              resetToCurrentTick: _tkbResetTick,
              onSyncOfflineData: () => _syncFeatureData('tkb'),
              onSignSingleLesson: _signSingleLesson,
              onGetSingleLessonDetail: _getSingleLessonDetail,
              onDeleteSingleLesson: _deleteSingleLesson,
              onLookupPpct: (p) => _callBridgeAction('MOBILE_LBG_LOOKUP_PPCT', p),
              onOpenSdbClassPage: _openSdbClassPage,
              onOpenVnEduWeb: _switchBackToVnEduTab,
            ),

            // 2: Thông báo & Cảnh báo
            NotificationsScreen(
              data: _dashboardData,
              bellSettings: _bellSettings,
              hasAccount: _activeAccount != null,
              isSyncing: _isSyncing,
              onSyncOfflineData: () => _syncFeatureData('notifications'),
              pendingLawUpdate: _pendingLawUpdate,
              appliedLawConfig: _appliedLawConfig,
              lastLawCheckMs: _lastLawCheckMs,
              isCheckingLaw: _checkingLaw,
              onCheckLawNow: _checkLawUpdateNow,
              onApplyLawUpdate: _applyPendingLawUpdate,
              onDismissLawUpdate: _dismissPendingLawUpdate,
              onJumpToTimetable: (tuan, thuNum) {
                setState(() {
                  _jumpWeekNum = tuan > 0 ? tuan : null;
                  _jumpThuNum = (thuNum >= 2 && thuNum <= 7) ? thuNum : null;
                  _currentTab = 1;
                });
              },
              onJumpToKhdhIssues: () {
                setState(() {
                  _previousNavTab = 2;
                  _currentTab = 6;
                });
              },
              onJumpToLbgExport: () {
                _openAppFeature('lbg', 'Xuất Lịch báo giảng');
              },
              onJumpToAccounts: () => setState(() => _currentTab = 4),
              onToggleLockScreenTodo: (val) async {
                if (val) {
                  await LessonAlarmService.instance.requestPermissions();
                }
                final next = _bellSettings.copyWith(lockScreenTodoPinned: val);
                if (mounted) {
                  setState(() => _bellSettings = next);
                }
                await LessonAlarmService.instance.saveSettings(next);
                await LessonAlarmService.instance.syncLockScreenTodoNotification(
                  data: _dashboardData,
                  settings: next,
                  hasAccount: _activeAccount != null,
                );
                _showToast(
                  val
                      ? 'Đã bật ghim việc cần làm ngoài màn hình khóa'
                      : 'Đã tắt ghim ngoài màn hình khóa',
                );
              },
              onChangeLiveLessonDisplayMode: (mode) async {
                if (mode == 'shade_and_lockscreen') {
                  await BackgroundPermissionService.instance
                      .ensureLiveLessonLockScreenPermission(
                    context,
                    forceIfXiaomiUnconfirmed: true,
                  );
                } else if (mode != 'off') {
                  await LessonAlarmService.instance.requestPermissions();
                }
                final next =
                    _bellSettings.copyWith(liveLessonDisplayMode: mode);
                if (mounted) {
                  setState(() => _bellSettings = next);
                }
                await LessonAlarmService.instance.saveSettings(next);
                await _bridge.storage
                    .setItems({'mobileBellSettings': next.toJson()});
                await LessonAlarmService.instance.syncLiveLessonNotification(
                  lessons: _dashboardData.lessons,
                  settings: next,
                  unsignedAlerts: _dashboardData.unsignedAlerts,
                );
                final label = mode == 'off'
                    ? 'Đã tắt hiển thị tiết đang/sắp dạy'
                    : (mode == 'shade_only'
                        ? 'Đã đặt: Chỉ hiển thị trên thanh thông báo'
                        : 'Đã đặt: Hiển thị thanh thông báo & màn hình khóa');
                _showToast(label);
              },
              onJumpToKySoSdb: () => setState(() {
                _previousNavTab = 2;
                _currentTab = 8;
                _kySoOpenTrigger++;
              }),
              onJumpToGiaoAn: ({
                int subTab = 0,
                String? mineFilter,
                bool autoSelectAll = false,
              }) => setState(() {
                _previousNavTab = 2;
                _currentTab = 12;
                _giaoAnInitialSubTab = subTab;
                _giaoAnInitialMineFilter = mineFilter;
                _giaoAnAutoSelectMine = autoSelectAll;
                _giaoAnOpenTrigger++;
              }),
              isFillingSoKet: _isFillingSoKet,
              onAutoFillSoKetGvcn: _autoFillMissingSoKetFromAlert,
            ),

            // 3: Tra cứu học sinh (tách riêng khỏi KHDH/LBG)
            StudentsSearchScreen(
              data: _dashboardData,
              bellSettings: _bellSettings,
              onSyncStudents: () => _syncFeatureData('students'),
              onSearchOnline: _searchStudentsOnline,
              onSearchOnlineScoped: _searchStudentsOnline,
              onGetDetailOnline: _getStudentDetailOnline,
              onFetchTeacherPhotos: () =>
                  _callBridgeAction('MOBILE_TEACHERS_FETCH_PHOTOS', const {}),
            ),

            // 4: Tài khoản & Cài đặt
            AccountsScreen(
              vault: _vault,
              accounts: _accounts,
              settings: _settings,
              bellSettings: _bellSettings,
              unsignedAlerts: _dashboardData.unsignedAlerts,
              lessons: _dashboardData.lessons,
              students: _dashboardData.students,
              onBellSettingsChanged: _updateBellSettings,
              onOpenCustomizeBottomBar: () =>
                  _openCustomizeUtilitiesSheet(onlyMode: 0),
              onDataChanged: (accounts, settings) {
                setState(() {
                  _accounts = accounts;
                  _settings = settings;
                });
              },
              onLoginNow: (clearCookies) {
                if (clearCookies) {
                  SharedSyncHubService.instance.clearAll();
                }
                return _openSsoLogin(clearCookiesFirst: clearCookies);
              },
              onRunAdminApiScan: _runAdminVnEduApiScan,
              onShareAdminScanFile: _shareAdminScanFile,
              onDetectVnEduRoles: () => _detectAndSyncVnEduRoles(force: true),
            ),

            // 5: Chức năng mở rộng tích hợp
            Container(
              color: themeNow.scaffoldBackgroundColor,
              child: InAppWebView(
              initialUrlRequest: URLRequest(
                url: WebUri('http://127.0.0.1:8765/panel.html'),
              ),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                domStorageEnabled: true,
                transparentBackground: true,
                mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
                allowFileAccessFromFileURLs: true,
                allowUniversalAccessFromFileURLs: true,
                supportZoom: false,
              ),
              onWebViewCreated: (controller) {
                _bridge.attachHandlers(
                  controller,
                  isPanel: true,
                  onToast: _showToast,
                );
              },
              onLoadStop: (controller, url) async {
                if (mounted) {
                  await _syncPanelTheme(
                      Theme.of(context).brightness == Brightness.dark);
                  if (_detectedVnEduRoles != null) {
                    try {
                      final encoded = jsonEncode(_detectedVnEduRoles);
                      await controller.evaluateJavascript(
                        source: 'window.dntUpdateDetectedRoles && window.dntUpdateDetectedRoles($encoded);',
                      );
                    } catch (_) {}
                  }
                }
              },
            ),
            ),

            // 6: Lịch báo giảng (quản lý, tạo tuần mới, chỉnh sửa & kiểm tra PPCT)
            _lazyTab(
              6,
              () => KhdhLbgScreen(
              data: _dashboardData,
              onSaveLocalEdit: (key, edit) async {
                await _offlineCache.saveLocalLbgEdit(key, edit);
                await _reloadOfflineCache();
              },
              onDeleteLocalEdit: (key) async {
                await _offlineCache.removeLocalLbgEdit(key);
                await _reloadOfflineCache();
                _showToast('Đã hoàn tác bản sửa trên máy!');
              },
              onSaveCustomLessons: (lessons, {replaceWeekKey}) async {
                await _offlineCache.saveCustomLbgLessons(
                  lessons,
                  replaceWeekKey: replaceWeekKey,
                );
                await _reloadOfflineCache();
              },
              onDeleteCustomLesson: (key) async {
                await _offlineCache.removeCustomLbgLesson(key);
                await _reloadOfflineCache();
                _showToast('Đã xóa tiết nháp!');
              },
              onDeleteCustomWeek: (wk) async {
                await _offlineCache.removeCustomLbgWeek(wk);
                await _reloadOfflineCache();
              },
              onSyncLbgFromWeb: () => _syncFeatureData('lbg'),
              onOpenLbgExport: () => _openAppFeature('lbg', 'Xuất & Ký số LBG'),
              onBridgeCall: _callBridgeAction,
              onOpenVnEduWeb: _switchBackToVnEduTab,
            ),
            ),

            // 7: Tiện ích (gom toàn bộ chức năng mở rộng)
            ValueListenableBuilder<String>(
              valueListenable: appVipThemeNotifier,
              builder: (_, __, ___) => _buildUtilitiesScreen(isDark),
            ),

            // 8: Ký số Sổ điểm tổng hợp (SmartCA)
            _lazyTab(
              8,
              () => KySoSoDiemScreen(
              openTrigger: _kySoOpenTrigger,
              onBridgeCall: _callBridgeAction,
              onOpenVnEduWeb: _switchBackToVnEduTab,
              onOpenSdbStats: () => _openAppFeature('sdb', 'Thống kê SĐB'),
            ),
            ),

            // 9: Nhắc nhở hàng ngày (Chuẩn bị đi trường & GVCN)
            _lazyTab(
              9,
              () => DailyReminderScreen(
              data: _dashboardData,
              bellSettings: _bellSettings,
            ),
            ),

            // 10: Đếm học sinh theo lớp (AI phát hiện người & quét khuôn mặt điểm danh)
            _lazyTab(
              10,
              () => StudentCountScreen(
              data: _dashboardData,
              onSyncAttendanceToDiemDanh: (className, statusByName) {
                setState(() {
                  _pendingFaceAttendanceSync = {
                    'className': className,
                    'statusByName': statusByName,
                  };
                  _faceAttendanceSyncTrigger++;
                  _diemDanhOpenTrigger++;
                  _currentTab = 13;
                  _activeFeatureTitle = 'Điểm danh lớp';
                });
              },
            ),
            ),

            // 11: Nhật ký các tác vụ tự động
            _lazyTab(
              11,
              () => AutoLogScreen(
              refreshTrigger: _autoLogRefreshTrigger,
            ),
            ),

            // 12: Quản lý Giáo án điện tử
            _lazyTab(
              12,
              () => GiaoAnScreen(
              openTrigger: _giaoAnOpenTrigger,
              initialSubTab: _giaoAnInitialSubTab,
              initialMineFilter: _giaoAnInitialMineFilter,
              autoSelectMineFiltered: _giaoAnAutoSelectMine,
              dashboardData: _dashboardData,
              onBridgeCall: _callBridgeAction,
              onOpenVnEduWeb: _switchBackToVnEduTab,
            ),
            ),

            // 13: Điểm danh học sinh GVCN
            _lazyTab(
              13,
              () => DiemDanhScreen(
              openTrigger: _diemDanhOpenTrigger,
              onBridgeCall: _callBridgeAction,
              onOpenVnEduWeb: _switchBackToVnEduTab,
              pendingFaceSync: _pendingFaceAttendanceSync,
              faceSyncTrigger: _faceAttendanceSyncTrigger,
            ),
            ),

            // 14: Lớp & Ảnh học sinh (GVCN + AI ảnh thẻ)
            _lazyTab(
              14,
              () => LopVaAnhScreen(
              openTrigger: _lopVaAnhOpenTrigger,
              onBridgeCall: _callBridgeAction,
              onOpenVnEduWeb: _switchBackToVnEduTab,
            ),
            ),

            // 15: Sổ điểm giáo viên (Nhập tạm, tự động NX, AI chấm bài, đồng bộ khóa màn hình)
            _lazyTab(
              15,
              () => SoDiemGvScreen(
              openTrigger: _soDiemGvOpenTrigger,
              dashboardData: _dashboardData,
              onBridgeCall: _callBridgeAction,
              onOpenVnEduWeb: _switchBackToVnEduTab,
            ),
            ),

            // 16: Tìm tiết trống toàn trường (Sáng/Chiều theo LBG & trạng thái nghỉ)
            _lazyTab(
              16,
              () => FreePeriodsScreen(
              openTrigger: _freePeriodsOpenTrigger,
              onBridgeCall: _callBridgeAction,
              onOpenVnEduWeb: _switchBackToVnEduTab,
            ),
            ),

            // 17: Scan chữ viết tay -> Soạn thảo & Xuất Word (.docx)
            _lazyTab(
              17,
              () => HandwritingScanScreen(
              openTrigger: _handwritingScanOpenTrigger,
            ),
            ),

            // 18: Tạo TKB thông minh (tự động xếp, ràng buộc, xuất Excel/PDF/Word)
            _lazyTab(
              18,
              () => TimetableBuilderScreen(
              openTrigger: _tkbBuilderOpenTrigger,
              onBridgeCall: _callBridgeAction,
              onOpenVnEduWeb: _switchBackToVnEduTab,
            ),
            ),

            // 19: Lương & Chế độ (Hạng bậc, thâm niên, phụ cấp & nhắc hạn theo luật)
            _lazyTab(
              19,
              () => SalaryAllowanceScreen(
              openTrigger: _salaryAllowanceOpenTrigger,
              onBridgeCall: _callBridgeAction,
              onOpenVnEduWeb: _switchBackToVnEduTab,
            ),
            ),

            // 20: Báo cáo & Gửi số liệu thông minh (BGH, Tổ CM, GVCN, GVBM + 36 mẫu NĐ 30)
            _lazyTab(
              20,
              () => ReportBuilderScreen(
              openTrigger: _reportBuilderOpenTrigger,
              getWebController: () => _bridge.pageController,
            ),
            ),

            // 21: Xếp lịch coi thi thông minh cho Ban Giám hiệu
            _lazyTab(
              21,
              () => ExamScheduleScreen(
              openTrigger: _examScheduleOpenTrigger,
            ),
            ),

            // 22: Trung tâm GVBM 2.1 (Thiếu điểm, SLL & Học bạ môn)
            _lazyTab(
              22,
              () => GvbmHubScreen(
              openTrigger: _gvbmHubOpenTrigger,
              getWebController: () => _bridge.pageController,
              onOpenVnEduWeb: _switchBackToVnEduTab,
              onOpenVnEduModule: _openVnEduExtModule,
            ),
            ),

            // 23: Trợ lý GVCN 2.1 (Hạnh kiểm & Học bạ, KT-KL, SLL & Bán trú/Y tế)
            _lazyTab(
              23,
              () => GvcnHubScreen(
              openTrigger: _gvcnHubOpenTrigger,
              getWebController: () => _bridge.pageController,
              onOpenVnEduWeb: _switchBackToVnEduTab,
              onOpenVnEduModule: _openVnEduExtModule,
              onOpenHocBaSllHub: () => _openAppFeature(
                  '__native_hocba_sll_hub', 'Học bạ số & SLL'),
            ),
            ),

            // 24: Điều hành BGH & Tổ CM 2.1 (Giám sát, Tổ CM, Phê duyệt, PCGD/MOET & Khóa sổ)
            _lazyTab(
              24,
              () => BghDashboardScreen(
              openTrigger: _bghDashboardOpenTrigger,
              getWebController: () => _bridge.pageController,
              onOpenVnEduWeb: _switchBackToVnEduTab,
              onOpenSubstituteSearch: () => _openAppFeature('daythay', 'Tìm GV dạy thay'),
              onOpenKySoSmartCa: () => _openAppFeature('__native_kyso_sdth', 'Ký số Sổ điểm & Học bạ'),
              onOpenVnEduModule: _openVnEduExtModule,
            ),
            ),

            // 25: Trung tâm Thông tin nhà trường 2.1 (Cổng nhanh ExtJS & Hồ sơ GV - FREE)
            _lazyTab(
              25,
              () => SchoolInfoHubScreen(
              openTrigger: _schoolInfoHubOpenTrigger,
              getWebController: () => _bridge.pageController,
              onOpenVnEduWeb: _switchBackToVnEduTab,
              onOpenVnEduModule: _openVnEduExtModule,
            ),
            ),

            // 26: Trung tâm Học bạ số, SLL Thông minh & Nề nếp – Bán trú (GVCN / BGH)
            _lazyTab(
              26,
              () => HocBaSllHubScreen(
              openTrigger: _hocBaSllHubOpenTrigger,
              getWebController: () => _bridge.pageController,
              onOpenVnEduWeb: _switchBackToVnEduTab,
              onOpenVnEduModule: _openVnEduExtModule,
            ),
            ),

            // 27: Hồ sơ giáo dục & Ký số 100% Native (Cây thư mục, Yêu thích & 4 cơ chế Ký số)
            _lazyTab(
              27,
              () => HoSoGiaoDucScreen(
              openTrigger: _hosoGiaoDucOpenTrigger,
              getWebController: () => _bridge.pageController,
              onBridgeCall: _callBridgeAction,
            ),
            ),
          ],
        ),
            ),
          ],
        ),
        bottomNavigationBar: _buildScrollableBottomBar(
          isDark: isDark,
          totalAlerts: totalAlerts,
        ),
      ),
          if (_isSwitchingAccount)
            Positioned.fill(
              child: AbsorbPointer(
                absorbing: true,
                child: ColoredBox(
                  color: (isDark ? const Color(0xFF0F172A) : Colors.black)
                      .withValues(alpha: 0.78),
                  child: Center(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 28),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 20,
                      ),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E293B) : Colors.white,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(),
                          const SizedBox(height: 14),
                          Text(
                            _accountSwitchStatus.isNotEmpty
                                ? _accountSwitchStatus
                                : 'Đang chuyển phiên tài khoản vnEdu...',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}


class _VipCrownIcon extends StatelessWidget {
  final double size;
  final Color color;

  const _VipCrownIcon({
    required this.size,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _VipCrownPainter(color),
      ),
    );
  }
}

class _VipCrownPainter extends CustomPainter {
  final Color color;
  const _VipCrownPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    // Thân vương miện 3 đỉnh sắc nét
    final path = Path()
      ..moveTo(w * 0.10, h * 0.78)
      ..lineTo(w * 0.06, h * 0.30)
      ..lineTo(w * 0.31, h * 0.52)
      ..lineTo(w * 0.50, h * 0.18)
      ..lineTo(w * 0.69, h * 0.52)
      ..lineTo(w * 0.94, h * 0.30)
      ..lineTo(w * 0.90, h * 0.78)
      ..close();
    canvas.drawPath(path, paint);

    // Đế vương miện bo tròn
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.12, h * 0.82, w * 0.76, h * 0.12),
        Radius.circular(h * 0.06),
      ),
      paint,
    );

    // 3 hạt ngọc trên 3 đỉnh
    final r = w * 0.065;
    canvas.drawCircle(Offset(w * 0.07, h * 0.25), r, paint);
    canvas.drawCircle(Offset(w * 0.50, h * 0.13), r * 1.15, paint);
    canvas.drawCircle(Offset(w * 0.93, h * 0.25), r, paint);
  }

  @override
  bool shouldRepaint(covariant _VipCrownPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _HeaderSheenPainter extends CustomPainter {
  final double opacity;
  const _HeaderSheenPainter({this.opacity = 0.14});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final p1 = Paint()
      ..color = Colors.white.withValues(alpha: opacity)
      ..style = PaintingStyle.fill;
    final p2 = Paint()
      ..color = Colors.white.withValues(alpha: opacity * 0.62)
      ..style = PaintingStyle.fill;

    final stripe1 = Path()
      ..moveTo(w * 0.58, 0)
      ..lineTo(w * 0.73, 0)
      ..lineTo(w * 0.61, h)
      ..lineTo(w * 0.46, h)
      ..close();
    canvas.drawPath(stripe1, p1);

    final stripe2 = Path()
      ..moveTo(w * 0.77, 0)
      ..lineTo(w * 0.83, 0)
      ..lineTo(w * 0.71, h)
      ..lineTo(w * 0.65, h)
      ..close();
    canvas.drawPath(stripe2, p2);
  }

  @override
  bool shouldRepaint(covariant _HeaderSheenPainter oldDelegate) =>
      oldDelegate.opacity != opacity;
}
