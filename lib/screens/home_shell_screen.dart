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
import '../services/offline_cache_service.dart';
import 'accounts_screen.dart';
import 'lookup_hub_screen.dart';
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

  // 0: vnEdu (Trang chủ), 1: TKB, 2: Thông báo, 3: Tra cứu, 4: Tài khoản, 5: Chức năng nghiệp vụ (overlay)
  int _currentTab = 0;
  int _previousNavTab = 0;
  int _lookupSubTab = 0;
  int? _jumpWeekNum;
  int? _jumpThuNum;
  String _activeFeatureTitle = 'Chức năng';

  double _webProgress = 0;
  String _statusBanner = 'Đang kết nối vnEdu...';
  bool _initialized = false;
  bool _isSyncing = false;
  bool _hasAutoSyncedThisSession = false;

  List<VnEduAccount> _accounts = [];
  AppAuthSettings _settings = const AppAuthSettings();
  OfflineDashboardData _dashboardData = const OfflineDashboardData();

  String _bridgeJs = '';
  String _autoLoginJs = '';
  final List<String> _contentScripts = [];

  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

  static const List<Map<String, String>> _appFeatures = [
    {'id': 'autosign', 'emoji': '✍️', 'title': 'Ký Sổ đầu bài', 'sub': 'Tự động & ký nhanh'},
    {'id': 'lbg', 'emoji': '📅', 'title': 'Xuất Lịch báo giảng', 'sub': 'Ký số & duyệt LBG'},
    {'id': 'soket', 'emoji': '📊', 'title': 'Sơ kết GVCN', 'sub': 'Điền sơ kết tuần'},
    {'id': 'upga', 'emoji': '📚', 'title': 'Quản lý Giáo án', 'sub': 'Phân công & tải lên'},
    {'id': 'khdh', 'emoji': '📋', 'title': 'Phân tích KHDH', 'sub': 'Soi nhảy tiết PPCT'},
    {'id': 'sdb', 'emoji': '📖', 'title': 'Thống kê SĐB', 'sub': 'Tiết đã ký & thừa giờ'},
    {'id': 'daythay', 'emoji': '🔄', 'title': 'Tìm GV dạy thay', 'sub': 'Tra cứu tiết trống'},
    {'id': 'info', 'emoji': 'ℹ️', 'title': 'Thông tin hệ thống', 'sub': 'Phiên & danh sách lớp'},
  ];

  @override
  void initState() {
    super.initState();
    _bridge.onStorageUpdated = _reloadOfflineCache;
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final accounts = await _vault.loadAccounts();
    final settings = await _vault.loadSettings();
    final offlineData = await _offlineCache.loadDashboardData();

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
      'assets/extension/scripts/so-ket-watcher.js',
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
  }

  Future<void> _reloadOfflineCache() async {
    final updated = await _offlineCache.loadDashboardData();
    if (mounted) {
      setState(() => _dashboardData = updated);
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
      await _bridge.handleRuntimeMessage(
        source: 'panel',
        message: {'action': 'REFRESH_LOGIN_INFO'},
      );
      await Future.delayed(const Duration(milliseconds: 500));

      await _bridge.handleRuntimeMessage(
        source: 'panel',
        message: {'action': 'SYNC_UPGA_FROM_LBG', 'hocKy': _dashboardData.hocKy},
      );
      await _bridge.handleRuntimeMessage(
        source: 'panel',
        message: {'action': 'REFRESH_UNSIGNED_ALERTS'},
      );
      await _bridge.handleRuntimeMessage(
        source: 'panel',
        message: {'action': 'REFRESH_STUDENTS'},
      );

      await _offlineCache.markSyncedNow();
      await _reloadOfflineCache();
      if (!silent) {
        _showToast('Đã đồng bộ dữ liệu cá nhân về máy!');
      }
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

  Future<Map<String, dynamic>> _searchStudentsOnline(String pattern) async {
    if (_bridge.pageController == null) {
      return {'ok': false, 'error': 'Chưa kết nối phiên đăng nhập vnEdu.'};
    }
    final resp = await _bridge.handleRuntimeMessage(
      source: 'panel',
      message: {
        'action': 'MOBILE_SEARCH_STUDENT_ONLINE',
        'payload': {'pattern': pattern},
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


  Future<void> _openSsoLogin({bool clearCookiesFirst = false}) async {
    if (clearCookiesFirst) {
      _hasAutoSyncedThisSession = false;
      await CookieManager.instance().deleteAllCookies();
    }
    setState(() {
      _currentTab = 0;
      _statusBanner = 'Đang mở trang đăng nhập SSO vnEdu...';
    });
    await _bridge.pageController?.loadUrl(
      urlRequest: URLRequest(url: WebUri(_settings.ssoUrl)),
    );
  }

  Future<void> _toggleDesktopMode() async {
    final next = _settings.copyWith(desktopMode: !_settings.desktopMode);
    await _vault.saveSettings(next);
    setState(() => _settings = next);
    await _bridge.pageController?.setSettings(
      settings: _buildVnEduWebViewSettings(next.desktopMode),
    );
    await _bridge.pageController?.reload();
    _showToast(next.desktopMode
        ? 'Đã chuyển sang chế độ Máy tính'
        : 'Đã chuyển sang chế độ Di động');
  }

  Future<void> _openAppFeature(String tabId, String title) async {
    setState(() {
      if (_currentTab != 5) _previousNavTab = _currentTab;
      _activeFeatureTitle = title;
      _currentTab = 5;
    });
    await Future.delayed(const Duration(milliseconds: 80));
    await _bridge.panelController?.evaluateJavascript(source: '''
      (function() {
        var btn = document.querySelector('.tab-btn[data-tab="$tabId"]');
        if (btn) btn.click();
      })();
    ''');
  }

  Future<void> _showFeaturesSheet() async {
    await showModalBottomSheet(
      context: context,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Chức năng nghiệp vụ',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Chọn nhanh công cụ tự động hóa trên vnEdu',
              style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 14),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 2.5,
              children: _appFeatures.map((f) {
                return Material(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () {
                      Navigator.pop(ctx);
                      _openAppFeature(f['id']!, f['title']!);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(f['emoji']!,
                                style: const TextStyle(fontSize: 18)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  f['title']!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                Text(
                                  f['sub']!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF64748B),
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
        ),
      ),
    );
  }

  Future<bool> _handleBackGesture() async {
    if (_currentTab == 5) {
      setState(() => _currentTab = _previousNavTab);
      return false;
    }

    if (_currentTab == 0) {
      final canBack = await _bridge.pageController?.canGoBack() ?? false;
      if (canBack) {
        await _bridge.pageController?.goBack();
        return false;
      }
      return true;
    }

    setState(() => _currentTab = 0);
    return false;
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

  InAppWebViewSettings _buildVnEduWebViewSettings(bool desktopMode) {
    return InAppWebViewSettings(
      javaScriptEnabled: true,
      domStorageEnabled: true,
      databaseEnabled: true,
      useWideViewPort: true,
      loadWithOverviewMode: desktopMode,
      supportZoom: true,
      builtInZoomControls: true,
      displayZoomControls: false,
      mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
      allowFileAccessFromFileURLs: true,
      allowUniversalAccessFromFileURLs: true,
      allowsInlineMediaPlayback: true,
      mediaPlaybackRequiresUserGesture: false,
      javaScriptCanOpenWindowsAutomatically: true,
      supportMultipleWindows: false,
      useOnDownloadStart: true,
      userAgent: desktopMode ? _desktopUserAgent : '',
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
        return 'Tra cứu & KHDH';
      case 4:
        return 'Tài khoản';
      case 5:
        return _activeFeatureTitle;
      default:
        return 'VnEdu Tools - DNT';
    }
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

    final navIndex = _currentTab == 5 ? _previousNavTab : _currentTab;
    final totalAlerts =
        _dashboardData.unsignedAlerts.length + _dashboardData.ppctIssueCount;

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
          leading: _currentTab == 5
              ? IconButton(
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: () =>
                      setState(() => _currentTab = _previousNavTab),
                )
              : null,
          title: Row(
            children: [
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
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text(
                            'v$kAppVersion',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF2563EB),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      _statusBanner,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            // Direct Sync Button right next to VnEdu Tools - DNT title
            Container(
              margin: const EdgeInsets.only(right: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(12),
              ),
              child: IconButton(
                tooltip: 'Đồng bộ dữ liệu cá nhân',
                onPressed: _isSyncing ? null : () => _syncAllOfflineData(),
                icon: _isSyncing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(
                        Icons.sync_rounded,
                        color: Color(0xFF2563EB),
                        size: 20,
                      ),
              ),
            ),
            // Features Sheet Button (replaces old plugin bar)
            Container(
              margin: const EdgeInsets.only(right: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
              ),
              child: IconButton(
                tooltip: 'Chức năng nghiệp vụ',
                icon: const Icon(
                  Icons.grid_view_rounded,
                  color: Color(0xFF334155),
                  size: 20,
                ),
                onPressed: _showFeaturesSheet,
              ),
            ),
            if (_currentTab == 0)
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert_rounded,
                    color: Color(0xFF334155)),
                onSelected: (val) async {
                  if (val == 'back') {
                    if (await _bridge.pageController?.canGoBack() ?? false) {
                      await _bridge.pageController?.goBack();
                    }
                  } else if (val == 'desktop') {
                    await _toggleDesktopMode();
                  } else if (val == 'reload') {
                    await _bridge.pageController?.reload();
                  } else if (val == 'forward') {
                    if (await _bridge.pageController?.canGoForward() ?? false) {
                      await _bridge.pageController?.goForward();
                    }
                  } else if (val == 'relogin') {
                    await _openSsoLogin(clearCookiesFirst: true);
                  }
                },
                itemBuilder: (ctx) => [
                  const PopupMenuItem(
                      value: 'back', child: Text('⬅️ Quay lại trang trước')),
                  const PopupMenuItem(
                      value: 'forward', child: Text('➡️ Tiến tới')),
                  const PopupMenuItem(
                      value: 'reload', child: Text('↻ Tải lại trang')),
                  PopupMenuItem(
                    value: 'desktop',
                    child: Text(_settings.desktopMode
                        ? '📱 Chế độ Di động'
                        : '🖥️ Chế độ Máy tính'),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem(
                      value: 'relogin',
                      child: Text('🔑 Đăng xuất & Đăng nhập lại')),
                ],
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
              initialSettings: _buildVnEduWebViewSettings(_settings.desktopMode),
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
              isSyncing: _isSyncing,
              initialWeekNum: _jumpWeekNum,
              initialThuNum: _jumpThuNum,
              onSyncOfflineData: () => _syncAllOfflineData(),
              onSignSingleLesson: _signSingleLesson,
              onOpenSdbClassPage: _openSdbClassPage,
              onOpenVnEduWeb: () => setState(() => _currentTab = 0),
            ),

            // 2: Thông báo & Cảnh báo
            NotificationsScreen(
              data: _dashboardData,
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
                  _lookupSubTab = 1;
                  _currentTab = 3;
                });
              },
              onJumpToAccounts: () => setState(() => _currentTab = 4),
            ),

            // 3: Tra cứu (Học sinh & KHDH/LBG)
            LookupHubScreen(
              data: _dashboardData,
              initialSubTab: _lookupSubTab,
              onSaveLocalEdit: (key, edit) async {
                await _offlineCache.saveLocalLbgEdit(key, edit);
                await _reloadOfflineCache();
                _showToast('Đã lưu chỉnh sửa ghi chú vào máy!');
              },
              onSyncAll: () => _syncAllOfflineData(),
              onSearchStudentOnline: _searchStudentsOnline,
              onGetStudentDetailOnline: _getStudentDetailOnline,
            ),

            // 4: Tài khoản & Cài đặt
            AccountsScreen(
              vault: _vault,
              accounts: _accounts,
              settings: _settings,
              onDataChanged: (accounts, settings) {
                setState(() {
                  _accounts = accounts;
                  _settings = settings;
                });
              },
              onLoginNow: (clearCookies) =>
                  _openSsoLogin(clearCookiesFirst: clearCookies),
            ),

            // 5: Chức năng nghiệp vụ tích hợp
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
            ),
          ],
        ),
        bottomNavigationBar: _currentTab == 5
            ? null
            : NavigationBar(
                selectedIndex: navIndex,
                onDestinationSelected: (idx) =>
                    setState(() => _currentTab = idx),
                destinations: [
                  const NavigationDestination(
                    icon: Icon(Icons.language_outlined),
                    selectedIcon: Icon(Icons.language_rounded),
                    label: 'vnEdu',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.calendar_today_outlined),
                    selectedIcon: Icon(Icons.calendar_today_rounded),
                    label: 'TKB',
                  ),
                  NavigationDestination(
                    icon: Badge(
                      isLabelVisible: totalAlerts > 0,
                      label: Text('$totalAlerts'),
                      child: const Icon(Icons.notifications_outlined),
                    ),
                    selectedIcon: Badge(
                      isLabelVisible: totalAlerts > 0,
                      label: Text('$totalAlerts'),
                      child: const Icon(Icons.notifications_rounded),
                    ),
                    label: 'Thông báo',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.manage_search_outlined),
                    selectedIcon: Icon(Icons.manage_search_rounded),
                    label: 'Tra cứu',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.manage_accounts_outlined),
                    selectedIcon: Icon(Icons.manage_accounts_rounded),
                    label: 'Tài khoản',
                  ),
                ],
              ),
      ),
    );
  }
}
