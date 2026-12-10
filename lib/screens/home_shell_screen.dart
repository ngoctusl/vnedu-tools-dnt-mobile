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
import '../models/account_model.dart';
import '../services/account_vault_service.dart';
import '../services/background_bridge_service.dart';
import '../services/lesson_alarm_service.dart';
import '../services/background_permission_service.dart';
import '../services/face_recognition_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/offline_cache_service.dart';
import 'accounts_screen.dart';
import 'khdh_lbg_screen.dart';
import '../services/daily_reminder_service.dart';
import 'daily_reminder_screen.dart';
import 'kyso_sodiem_screen.dart';
import 'students_search_screen.dart';
import 'notifications_screen.dart';
import 'timetable_screen.dart';

class HomeShellScreen extends StatefulWidget {
  const HomeShellScreen({super.key});

  @override
  State<HomeShellScreen> createState() => _HomeShellScreenState();
}

class _HomeShellScreenState extends State<HomeShellScreen> {
  final AccountVaultService _vault = AccountVaultService();
  final BackgroundBridgeService _bridge = BackgroundBridgeService();
  late final OfflineCacheService _offlineCache =
      OfflineCacheService(_bridge.storage);

  // 0: vnEdu (Trang chủ), 1: TKB, 2: Thông báo, 3: Tra cứu, 4: Tài khoản, 5: Chức năng mở rộng (overlay)
  int _currentTab = 0;
  int _kySoOpenTrigger = 0;
  int _previousNavTab = 0;
  int? _jumpWeekNum;
  int? _jumpThuNum;
  int _tkbResetTick = 0;
  String _activeFeatureTitle = 'Chức năng';

  double _webProgress = 0;
  String _statusBanner = 'Đang kết nối vnEdu...';
  bool _initialized = false;
  bool _isSyncing = false;
  bool _isHeavyWifiSyncing = false;
  DateTime? _lastHeavyWifiSyncAt;
  int _lastNotifiedKySoCount = 0;
  String _lastNotifiedSoKetKey = '';
  bool _isFillingSoKet = false;
  bool _hasAutoSyncedThisSession = false;
  DateTime? _lastBackPressedAt;
  Timer? _storageReloadDebounce;
  bool? _lastSyncedPanelDark;
  double? _lastSyncedPanelFontScale;

  List<VnEduAccount> _accounts = [];
  AppAuthSettings _settings = const AppAuthSettings();
  OfflineDashboardData _dashboardData = const OfflineDashboardData();
  LessonBellSettings _bellSettings = const LessonBellSettings();

  String _bridgeJs = '';
  String _autoLoginJs = '';
  final List<String> _contentScripts = [];

  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

  static const List<Map<String, dynamic>> _appFeatures = [
    {
      'id': 'autosign',
      'icon': Icons.draw_rounded,
      'color': Color(0xFF0068B7),
      'title': 'Ký Sổ đầu bài',
      'sub': 'Tự động & ký nhanh',
    },
    {
      'id': 'lbg',
      'icon': Icons.event_note_rounded,
      'color': Color(0xFFF37021),
      'title': 'Xuất Lịch báo giảng',
      'sub': 'Ký số & duyệt LBG',
    },
    {
      'id': '__native_kyso_sdth',
      'icon': Icons.verified_rounded,
      'color': Color(0xFF059669),
      'title': 'Ký số SĐB',
      'sub': 'SmartCA GVBM & GVCN',
    },
    {
      'id': 'soket',
      'icon': Icons.analytics_rounded,
      'color': Color(0xFF0EA5E9),
      'title': 'Sơ kết GVCN',
      'sub': 'Điền sơ kết tuần',
    },
    {
      'id': 'upga',
      'icon': Icons.menu_book_rounded,
      'color': Color(0xFF10B981),
      'title': 'Quản lý Giáo án',
      'sub': 'Phân công & tải lên',
    },
    {
      'id': '__native_khdh',
      'icon': Icons.edit_calendar_rounded,
      'color': Color(0xFF0068B7),
      'title': 'Lịch báo giảng',
      'sub': 'Xem tuần & phân tích KHDH',
    },
    {
      'id': 'sdb',
      'icon': Icons.library_books_rounded,
      'color': Color(0xFF0284C7),
      'title': 'Thống kê SĐB',
      'sub': 'Tiết đã ký & thừa giờ',
    },
    {
      'id': 'school-ot',
      'icon': Icons.groups_rounded,
      'color': Color(0xFF7C3AED),
      'title': 'Thừa giờ toàn trường',
      'sub': 'Kiêm nhiệm & thống kê',
    },
    {
      'id': 'daythay',
      'icon': Icons.swap_horiz_rounded,
      'color': Color(0xFFEA580C),
      'title': 'Tìm GV dạy thay',
      'sub': 'Tra cứu tiết trống',
    },
    {
      'id': '__native_daily_reminder',
      'icon': Icons.alarm_on_rounded,
      'color': Color(0xFFD97706),
      'title': 'Nhắc nhở hàng ngày',
      'sub': 'Đi trường & trông lớp',
    },
    {
      'id': 'info',
      'icon': Icons.info_rounded,
      'color': Color(0xFF0EA5E9),
      'title': 'Thông tin hệ thống',
      'sub': 'Phiên & danh sách lớp',
    },
  ];

  @override
  void initState() {
    super.initState();
    _bridge.onSwitchToVnEduTab = () {
      if (mounted) {
        setState(() => _currentTab = 0);
      }
    };
    _bridge.onStorageUpdated = () {
      _storageReloadDebounce?.cancel();
      _storageReloadDebounce = Timer(const Duration(milliseconds: 700), () {
        _reloadOfflineCache(rescheduleAlarms: false);
      });
    };
    _bootstrap();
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
    Future.delayed(
      const Duration(milliseconds: 900),
      _maybePromptBackgroundPermissions,
    );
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
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 3),
      ),
    );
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

    // Adaptive mobile layout & anti-clipping safeguard for vnEdu (SSO + ExtJS workspace)
    try {
      final isSsoLogin = lower.contains('user.vnedu.vn');
      await controller.evaluateJavascript(source: '''
        (function() {
          var isSso = ${isSsoLogin ? 'true' : 'false'};
          var meta = document.querySelector('meta[name="viewport"]');
          if (!meta) {
            meta = document.createElement('meta');
            meta.name = 'viewport';
            document.head && document.head.appendChild(meta);
          }
          if (meta) {
            if (isSso) {
              meta.setAttribute('content', 'width=device-width, initial-scale=1.0, minimum-scale=0.8, maximum-scale=3.0, user-scalable=yes');
            } else {
              var sw = Math.min(window.screen.width || 390, window.screen.height || 844);
              var targetW = 1080;
              var initScale = Math.max(0.28, Math.min(1.0, sw / targetW)).toFixed(3);
              meta.setAttribute('content', 'width=' + targetW + ', initial-scale=' + initScale + ', minimum-scale=0.2, maximum-scale=3.5, user-scalable=yes');
            }
          }

          if (!document.getElementById('dnt-vnedu-mobile-fit')) {
            var st = document.createElement('style');
            st.id = 'dnt-vnedu-mobile-fit';
            st.textContent = isSso
              ? 'html,body{max-width:100vw!important;overflow-x:hidden!important;} form,input,button,.btn{max-width:100%!important;box-sizing:border-box!important;}'
              : [
                  'html, body { -webkit-text-size-adjust: 100% !important; touch-action: manipulation; }',
                  '.x-toolbar, .x-toolbar-ct, .x-panel-tbar, .x-panel-bbar, .x-tab-strip-wrap { overflow-x: auto !important; overflow-y: visible !important; -webkit-overflow-scrolling: touch !important; }',
                  '.x-toolbar .x-btn, .x-toolbar button, .x-panel-footer .x-btn { flex-shrink: 0 !important; }',
                  '.x-grid3-scroller, .x-panel-body, .x-window-body { -webkit-overflow-scrolling: touch !important; }',
                  '.x-window, .x-message-box { max-width: calc(100vw - 12px) !important; max-height: calc(100vh - 12px) !important; }',
                  '.x-window-body { overflow: auto !important; max-height: calc(100vh - 110px) !important; }',
                  '.x-window-footer, .x-panel-fbar { overflow-x: auto !important; -webkit-overflow-scrolling: touch !important; }',
                  '.x-btn button, .x-btn-text { min-height: 24px !important; line-height: 20px !important; }',
                  '.x-menu { max-height: calc(100vh - 24px) !important; overflow-y: auto !important; -webkit-overflow-scrolling: touch !important; }'
                ].join('\n');
            (document.head || document.documentElement).appendChild(st);
          }

          if (!isSso && !window.__dntVneduClampObserver) {
            var clampTimer = null;
            var clampFloating = function() {
              try {
                var vw = window.innerWidth || document.documentElement.clientWidth || 1080;
                var vh = window.innerHeight || document.documentElement.clientHeight || 1920;
                var els = document.querySelectorAll('.x-window, .x-message-box, .x-menu');
                for (var i = 0; i < els.length; i++) {
                  var el = els[i];
                  if (!el || el.style.display === 'none' || el.style.visibility === 'hidden') continue;
                  var r = el.getBoundingClientRect();
                  if (r.width <= 0 || r.height <= 0) continue;
                  var curLeft = parseFloat(el.style.left);
                  var curTop = parseFloat(el.style.top);
                  if (!isNaN(curLeft)) {
                    var maxLeft = Math.max(4, vw - Math.min(r.width, vw - 8) - 4);
                    if (curLeft < 4) el.style.left = '4px';
                    else if (curLeft > maxLeft) el.style.left = maxLeft + 'px';
                  }
                  if (!isNaN(curTop)) {
                    var maxTop = Math.max(4, vh - Math.min(r.height, vh - 8) - 4);
                    if (curTop < 4) el.style.top = '4px';
                    else if (curTop > maxTop) el.style.top = maxTop + 'px';
                  }
                }
              } catch (_) {}
            };
            var scheduleClamp = function() {
              if (clampTimer) return;
              clampTimer = setTimeout(function() {
                clampTimer = null;
                clampFloating();
              }, 120);
            };
            var obs = new MutationObserver(scheduleClamp);
            if (document.body) {
              obs.observe(document.body, { childList: true, subtree: false, attributes: true, attributeFilter: ['style', 'class'] });
            }
            window.addEventListener('resize', scheduleClamp);
            window.__dntVneduClampObserver = obs;
            scheduleClamp();
          }
        })();
      ''');
    } catch (_) {}

    // Auto-sync once when teacher enters vnEdu workspace (e.g. /v5/ or /giao-vien)
    if (isWorkspacePage &&
        !_hasAutoSyncedThisSession &&
        (lower.contains('/v5') || lower.contains('giao-vien') || lower.contains('app.'))) {
      _hasAutoSyncedThisSession = true;
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted && !_isSyncing) {
          _syncAllOfflineData(silent: true);
        }
      });
    }
  }

  Future<void> _syncAllOfflineData({bool silent = false}) async {
    if (_isSyncing) return;
    if (silent) {
      if (!_settings.autoSyncAllOnWifi) return;
      final netType = await BackgroundPermissionService.instance.getNetworkType();
      if (netType != 'wifi') {
        debugPrint('Skip silent auto-sync because network=$netType (Wi-Fi only).');
        return;
      }
    }
    if (_bridge.pageController == null) {
      if (!silent) _showToast('Trang vnEdu chưa sẵn sàng.');
      return;
    }

    final url = (await _bridge.pageController?.getUrl())?.toString() ?? '';
    if (url.contains('user.vnedu.vn') || !url.contains('vnedu.vn')) {
      if (!silent) {
        _showToast('Hãy đăng nhập vnEdu ở tab "vnEdu" trước khi đồng bộ.');
        setState(() => _currentTab = 0);
      }
      return;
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
      await safeStep({'action': 'REFRESH_LOGIN_INFO'}, 12);
      await Future.delayed(const Duration(milliseconds: 300));
      await safeStep(
          {'action': 'SYNC_UPGA_FROM_LBG', 'hocKy': _dashboardData.hocKy}, 20);
      await Future.delayed(Duration(milliseconds: silent ? 450 : 200));
      await safeStep({'action': 'REFRESH_UNSIGNED_ALERTS'}, 20);
      await Future.delayed(Duration(milliseconds: silent ? 450 : 200));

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
                      'capHoc': '2',
                      'limit': '50',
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
          if (silent) {
            gvbmItems = await fetchSdth(1);
            await Future.delayed(const Duration(milliseconds: 350));
            gvcnItems = await fetchSdth(2);
            await Future.delayed(const Duration(milliseconds: 350));
            bghItems = await fetchSdth(3);
          } else {
            final results = await Future.wait([fetchSdth(1), fetchSdth(2), fetchSdth(3)]);
            gvbmItems = results[0];
            gvcnItems = results[1];
            bghItems = results[2];
          }
          int gvcnReadyCount = 0;
          final names = <String>[];
          for (final it in gvbmItems) {
            final n = (it['full_name'] ?? it['lop'] ?? '').toString().trim();
            if (n.isNotEmpty) names.add(n);
          }
          for (final it in gvcnItems) {
            final soMon = (it['so_mon_ky'] ?? '').toString().trim();
            final parts = soMon.split('/');
            if (parts.length == 2) {
              final a = int.tryParse(parts[0].trim()) ?? 0;
              final b = int.tryParse(parts[1].trim()) ?? 0;
              if (b > 0 && a >= b) {
                gvcnReadyCount++;
                final n = (it['full_name'] ?? it['lop'] ?? '').toString().trim();
                if (n.isNotEmpty && !names.contains(n)) names.add(n);
              }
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

      // Tầng 2b (Nhẹ/Trung bình): Danh sách học sinh
      await safeStep({'action': 'REFRESH_STUDENTS'}, 20);
      await _offlineCache.markSyncedNow();
      await _reloadOfflineCache(rescheduleAlarms: true);
      if (!silent) {
        _showToast('Đã đồng bộ dữ liệu cá nhân về máy!');
      }
      // Tầng 3 & 4 (Nặng -> Ít cấp thiết nhất): chỉ chạy ngầm tuần tự với luồng nhẹ khi có Wi-Fi & bật tùy chọn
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
    if (_lastHeavyWifiSyncAt != null &&
        now.difference(_lastHeavyWifiSyncAt!) < const Duration(minutes: 25)) {
      return;
    }
    Future<bool> stillAllowedOnWifi() async {
      if (!mounted || !_settings.autoSyncAllOnWifi) return false;
      final net = await BackgroundPermissionService.instance.getNetworkType();
      return net == 'wifi';
    }

    if (!await stillAllowedOnWifi()) return;
    _isHeavyWifiSyncing = true;
    _lastHeavyWifiSyncAt = now;
    try {
      // Nghỉ 2s để nhường băng thông cho thao tác người dùng
      await Future.delayed(const Duration(seconds: 2));
      if (!await stillAllowedOnWifi()) return;

      // Bước 3a: SĐB cá nhân (2 luồng nhẹ)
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
        debugPrint('Wi-Fi bg personal SĐB warning: $e');
      }

      // Nghỉ 3s giữa 2 tác vụ nặng để tránh chiếm dụng mạng điện thoại
      await Future.delayed(const Duration(seconds: 3));
      if (!await stillAllowedOnWifi()) return;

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
    if (prefs.getBool('dnt_bg_perm_prompted_v2') == true) return;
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

  Future<void> _openSsoLogin({bool clearCookiesFirst = false}) async {
    if (clearCookiesFirst) {
      _hasAutoSyncedThisSession = false;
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



  Future<void> _syncPanelTheme(bool isDark) async {
    _lastSyncedPanelDark = isDark;
    final scale = _settings.fontScale.clamp(0.85, 1.30);
    _lastSyncedPanelFontScale = scale;
    try {
      await _bridge.panelController?.evaluateJavascript(
        source:
            'document.documentElement.classList.toggle("dnt-dark-mode", $isDark);'
            'document.documentElement.classList.toggle("dark-mode", $isDark);'
            'if (document.body) {'
            '  document.body.classList.toggle("dnt-dark-mode", $isDark);'
            '  document.body.classList.toggle("dark-mode", $isDark);'
            '  document.body.style.zoom = "${scale.toStringAsFixed(2)}";'
            '}',
      );
    } catch (_) {}
  }

  Future<void> _openAppFeature(String tabId, String title) async {
    if (tabId == '__native_khdh') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 6;
      });
      return;
    }
    if (tabId == '__native_kyso_sdth') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 8;
        _kySoOpenTrigger++;
      });
      return;
    }
    if (tabId == '__native_daily_reminder') {
      setState(() {
        if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9) {
          _previousNavTab = _currentTab;
        }
        _currentTab = 9;
      });
      return;
    }
    setState(() {
      if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9) {
        _previousNavTab = _currentTab;
      }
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
      })();
    ''');
  }

  Widget _buildUtilitiesScreen(bool isDark) {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isDark
                  ? const [Color(0xFF0C4A6E), Color(0xFF1E293B)]
                  : const [Color(0xFFE0F2FE), Color(0xFFFFF7ED)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isDark
                  ? const Color(0xFF334155)
                  : const Color(0xFFBAE6FD),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: const Color(0xFFF37021),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(Icons.widgets_rounded,
                    color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Công cụ tiện ích',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: isDark
                            ? const Color(0xFFF8FAFC)
                            : const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Chọn nhanh các công cụ hỗ trợ ký sổ, LBG, giáo án & thống kê',
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 2.15,
          children: _appFeatures.map((f) {
            final accent = f['color'] as Color;
            return Material(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => _openAppFeature(
                  f['id'] as String,
                  f['title'] as String,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: isDark ? 0.22 : 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          f['icon'] as IconData,
                          size: 21,
                          color: accent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              f['title'] as String,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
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
                                fontSize: 12,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Future<bool> _handleBackGesture() async {
    if (_currentTab == 5 || _currentTab == 6 || _currentTab == 8 || _currentTab == 9) {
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
        if (mounted) {
          final filled = (r['filledWeeks'] is List)
              ? (r['filledWeeks'] as List).map((e) => 'Tuần $e').join(', ')
              : '';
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
      setState(() => _currentTab = 0);
    }
    _dismissAppWebOverlays();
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
      useWideViewPort: true,
      loadWithOverviewMode: true,
      supportZoom: true,
      builtInZoomControls: true,
      displayZoomControls: false,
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
        return _activeFeatureTitle;
      case 6:
        return 'Lịch báo giảng';
      case 7:
        return 'Tiện ích';
      case 8:
        return 'Ký số SĐB';
      case 9:
        return 'Nhắc nhở hàng ngày';
      default:
        return 'VnEdu Tools - DNT';
    }
  }

  Widget _buildScrollableBottomBar({
    required bool isDark,
    required int totalAlerts,
  }) {
    final bgColor = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final activeBlue =
        isDark ? const Color(0xFF38BDF8) : const Color(0xFF0068B7);
    final inactiveColor =
        isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);
    final pillBlue = isDark
        ? const Color(0xFF0068B7).withValues(alpha: 0.35)
        : const Color(0xFFE0F2FE);
    final pillOrange = isDark
        ? const Color(0xFFF37021).withValues(alpha: 0.25)
        : const Color(0xFFFFF7ED);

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
          ? (isOrangeAccent ? const Color(0xFFF37021) : activeBlue)
          : inactiveColor;
      final pill = isOrangeAccent ? pillOrange : pillBlue;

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

    final isExtSelected = _currentTab == 5 || _currentTab == 6 || _currentTab == 7 || _currentTab == 8 || _currentTab == 9;

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(top: BorderSide(color: borderColor, width: 1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.06),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 68,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                buildItem(
                  label: 'vnEdu',
                  icon: Icons.public_outlined,
                  activeIcon: Icons.public_rounded,
                  selected: _currentTab == 0,
                  onTap: _switchBackToVnEduTab,
                ),
                buildItem(
                  label: 'TKB',
                  icon: Icons.calendar_view_day_outlined,
                  activeIcon: Icons.calendar_view_day_rounded,
                  selected: _currentTab == 1,
                  onTap: () => setState(() {
                    _jumpWeekNum = null;
                    _jumpThuNum = null;
                    _tkbResetTick++;
                    _currentTab = 1;
                  }),
                ),
                buildItem(
                  label: 'Thông báo',
                  icon: Icons.notifications_none_rounded,
                  activeIcon: Icons.notifications_active_rounded,
                  selected: _currentTab == 2,
                  badgeCount: totalAlerts,
                  onTap: () => setState(() => _currentTab = 2),
                ),
                buildItem(
                  label: 'Tra cứu',
                  icon: Icons.person_search_outlined,
                  activeIcon: Icons.person_search_rounded,
                  selected: _currentTab == 3,
                  onTap: () => setState(() => _currentTab = 3),
                ),
                buildItem(
                  label: 'Tiện ích',
                  icon: Icons.widgets_outlined,
                  activeIcon: Icons.widgets_rounded,
                  selected: isExtSelected,
                  isOrangeAccent: true,
                  onTap: () => setState(() => _currentTab = 7),
                ),
                buildItem(
                  label: 'Cài đặt',
                  icon: Icons.settings_outlined,
                  activeIcon: Icons.settings_rounded,
                  selected: _currentTab == 4,
                  onTap: () => setState(() => _currentTab = 4),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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

    final isDark = Theme.of(context).brightness == Brightness.dark;
    if ((_lastSyncedPanelDark != isDark ||
            _lastSyncedPanelFontScale != _settings.fontScale) &&
        _bridge.panelController != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncPanelTheme(isDark);
      });
    }
    final finishedAlertCount = LessonAlarmService.filterFinishedUnsignedAlerts(
      _dashboardData.unsignedAlerts,
      _bellSettings,
    ).length;
    final needNextWeekLbgCount =
        LessonAlarmService.shouldShowNextWeekLbgReminder(
      _dashboardData.lessons,
      _bellSettings,
    )
            ? 1
            : 0;
    final kySoBadge = (_bellSettings.kySoSdbReminderEnabled &&
            (_dashboardData.kySoGvbmPendingCount +
                    _dashboardData.kySoGvcnReadyCount +
                    _dashboardData.kySoBghPendingCount) >
                0)
        ? 1
        : 0;
    final soKetBadge = (_bellSettings.soKetGvcnReminderEnabled &&
            _dashboardData.soKetMissingWeekLabels.isNotEmpty)
        ? 1
        : 0;
    final totalAlerts = finishedAlertCount +
        _dashboardData.ppctIssueCount +
        kySoBadge +
        soKetBadge +
        needNextWeekLbgCount;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final shouldExit = await _handleBackGesture();
        if (shouldExit && mounted) {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: (_currentTab == 5 || _currentTab == 6 || _currentTab == 8 || _currentTab == 9)
              ? IconButton(
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: () =>
                      setState(() => _currentTab = _previousNavTab),
                )
              : null,
          title: Row(
            children: [
              if (_currentTab != 5 && _currentTab != 6 && _currentTab != 8 && _currentTab != 9) ...[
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
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF0068B7), Color(0xFFF37021)],
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text(
                            'v$kAppVersion',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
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
            // VnEdu Blue Compact Icon-Only Sync Button
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Tooltip(
                message: 'Đồng bộ dữ liệu',
                child: Material(
                  color: isDark
                      ? const Color(0xFF0068B7).withValues(alpha: 0.25)
                      : const Color(0xFFE0F2FE),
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
                                  color: isDark
                                      ? const Color(0xFF38BDF8)
                                      : const Color(0xFF0068B7),
                                ),
                              )
                            : Icon(
                                Icons.sync_rounded,
                                color: isDark
                                    ? const Color(0xFF38BDF8)
                                    : const Color(0xFF0068B7),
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
            preferredSize: Size.fromHeight(
                _currentTab == 0 && _webProgress > 0 && _webProgress < 1
                    ? 3
                    : 1),
            child: _currentTab == 0 && _webProgress > 0 && _webProgress < 1
                ? LinearProgressIndicator(
                    value: _webProgress,
                    minHeight: 3,
                    backgroundColor: const Color(0xFFE2E8F0),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFF2563EB)),
                  )
                : const Divider(height: 1, color: Color(0xFFE2E8F0)),
          ),
        ),
        body: IndexedStack(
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
                    }
                  },
                );
              },
              onProgressChanged: (controller, progress) {
                if (mounted) setState(() => _webProgress = progress / 100.0);
              },
              onLoadStop: (controller, url) async {
                final urlStr = url?.toString() ?? '';
                if (mounted && urlStr.isNotEmpty) {
                  setState(() {
                    _statusBanner = urlStr.contains('user.vnedu.vn')
                        ? 'Đăng nhập SSO vnEdu'
                        : 'vnEdu • ${Uri.tryParse(urlStr)?.host ?? "vnedu.vn"}';
                  });
                }
                await _injectExtensionAndAutoLogin(controller, urlStr);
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
              onSyncOfflineData: () => _syncAllOfflineData(),
              onSignSingleLesson: _signSingleLesson,
              onGetSingleLessonDetail: _getSingleLessonDetail,
              onDeleteSingleLesson: _deleteSingleLesson,
              onOpenSdbClassPage: _openSdbClassPage,
              onOpenVnEduWeb: _switchBackToVnEduTab,
            ),

            // 2: Thông báo & Cảnh báo
            NotificationsScreen(
              data: _dashboardData,
              bellSettings: _bellSettings,
              hasAccount: _activeAccount != null,
              isSyncing: _isSyncing,
              onSyncOfflineData: () => _syncAllOfflineData(),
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
              onJumpToAccounts: () => setState(() => _currentTab = 4),
              onJumpToKySoSdb: () => setState(() {
                _previousNavTab = 2;
                _currentTab = 8;
                _kySoOpenTrigger++;
              }),
              isFillingSoKet: _isFillingSoKet,
              onAutoFillSoKetGvcn: _autoFillMissingSoKetFromAlert,
            ),

            // 3: Tra cứu học sinh (tách riêng khỏi KHDH/LBG)
            StudentsSearchScreen(
              data: _dashboardData,
              bellSettings: _bellSettings,
              onSyncStudents: () => _syncAllOfflineData(),
              onSearchOnline: _searchStudentsOnline,
              onGetDetailOnline: _getStudentDetailOnline,
            ),

            // 4: Tài khoản & Cài đặt
            AccountsScreen(
              vault: _vault,
              accounts: _accounts,
              settings: _settings,
              bellSettings: _bellSettings,
              unsignedAlerts: _dashboardData.unsignedAlerts,
              onBellSettingsChanged: _updateBellSettings,
              onDataChanged: (accounts, settings) {
                setState(() {
                  _accounts = accounts;
                  _settings = settings;
                });
              },
              onLoginNow: (clearCookies) =>
                  _openSsoLogin(clearCookiesFirst: clearCookies),
            ),

            // 5: Chức năng mở rộng tích hợp
            InAppWebView(
              initialUrlRequest: URLRequest(
                url: WebUri('http://127.0.0.1:8765/panel.html'),
              ),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                domStorageEnabled: true,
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
                }
              },
            ),

            // 6: Lịch báo giảng (tích hợp Phân tích KHDH)
            KhdhLbgScreen(
              data: _dashboardData,
              onSaveLocalEdit: (key, edit) async {
                await _offlineCache.saveLocalLbgEdit(key, edit);
                await _reloadOfflineCache();
                _showToast('Đã lưu chỉnh sửa ghi chú vào máy!');
              },
              onDeleteLocalEdit: (key) async {
                await _offlineCache.removeLocalLbgEdit(key);
                await _reloadOfflineCache();
                _showToast('Đã xóa ghi chú trên máy!');
              },
              onSyncLbgFromWeb: () => _syncAllOfflineData(),
              onOpenKhdhAnalyzer: () =>
                  _openAppFeature('khdh', 'Phân tích KHDH'),
            ),

            // 7: Tiện ích (gom toàn bộ chức năng mở rộng)
            _buildUtilitiesScreen(isDark),

            // 8: Ký số Sổ điểm tổng hợp (SmartCA)
            KySoSoDiemScreen(
              openTrigger: _kySoOpenTrigger,
              onBridgeCall: (action, payload) async {
                if (_bridge.pageController == null) {
                  return {'ok': false, 'error': 'Chưa kết nối phiên đăng nhập vnEdu.'};
                }
                final resp = await _bridge.handleRuntimeMessage(
                  source: 'panel',
                  message: {'action': action, 'payload': payload},
                  onToast: _showToast,
                );
                if (resp is Map && resp['result'] is Map) {
                  return Map<String, dynamic>.from(resp['result'] as Map);
                }
                if (resp is Map) {
                  return Map<String, dynamic>.from(resp);
                }
                return {'ok': false, 'error': 'Không kết nối được phiên vnEdu.'};
              },
              onOpenVnEduWeb: _switchBackToVnEduTab,
            ),

            // 9: Nhắc nhở hàng ngày (Chuẩn bị đi trường & GVCN)
            DailyReminderScreen(
              data: _dashboardData,
              bellSettings: _bellSettings,
            ),
          ],
        ),
        bottomNavigationBar: _buildScrollableBottomBar(
          isDark: isDark,
          totalAlerts: totalAlerts,
        ),
      ),
    );
  }
}
