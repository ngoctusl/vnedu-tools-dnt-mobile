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
import 'home_dashboard_screen.dart';
import 'khdh_lbg_screen.dart';
import 'students_search_screen.dart';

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

  // 0: Trang chủ, 1: KHDH/LBG, 2: Học sinh, 3: vnEdu Web, 4: Tài khoản, 5: Công cụ DNT (overlay)
  int _currentTab = 0;
  int _previousNavTab = 0;
  String _activePluginTab = 'autosign';
  double _webProgress = 0;
  String _statusBanner = 'Sẵn sàng';
  bool _initialized = false;
  bool _isSyncing = false;

  List<VnEduAccount> _accounts = [];
  AppAuthSettings _settings = const AppAuthSettings();
  OfflineDashboardData _dashboardData = const OfflineDashboardData();

  String _bridgeJs = '';
  String _autoLoginJs = '';
  final List<String> _contentScripts = [];

  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

  static const List<Map<String, String>> _pluginButtons = [
    {'id': 'autosign', 'label': '✍️ Ký SĐB'},
    {'id': 'lbg', 'label': '📅 Xuất LBG'},
    {'id': 'soket', 'label': '📊 GVCN'},
    {'id': 'upga', 'label': '📚 Giáo Án'},
    {'id': 'khdh', 'label': '📋 KHDH'},
    {'id': 'sdb', 'label': '📖 SĐB'},
    {'id': 'daythay', 'label': '🔄 Dạy thay'},
    {'id': 'info', 'label': 'ℹ️ Info'},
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
          ? 'Dữ liệu offline: ${offlineData.lastSyncedAt}'
          : (accounts.isEmpty
              ? 'Chưa lưu tài khoản vnEdu'
              : 'Sẵn sàng đăng nhập vnEdu');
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

    if (lower.contains('vnedu.vn') && !lower.contains('user.vnedu.vn')) {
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
  }

  Future<void> _syncAllOfflineData() async {
    if (_isSyncing) return;
    if (_bridge.pageController == null) {
      _showToast('Chưa mở trang vnEdu Web.');
      return;
    }

    final url = (await _bridge.pageController?.getUrl())?.toString() ?? '';
    if (url.contains('user.vnedu.vn') || !url.contains('vnedu.vn')) {
      _showToast('Hãy đăng nhập vnEdu ở tab "vnEdu Web" trước khi đồng bộ.');
      setState(() => _currentTab = 3);
      return;
    }

    setState(() {
      _isSyncing = true;
      _statusBanner = 'Đang đồng bộ TKB, cảnh báo & học sinh về máy...';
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
      _showToast('Đã đồng bộ dữ liệu cá nhân về máy để xem offline!');
    } catch (e) {
      _showToast('Lỗi đồng bộ: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isSyncing = false;
          _statusBanner = _dashboardData.lastSyncedAt.isNotEmpty
              ? 'Đã đồng bộ lúc ${_dashboardData.lastSyncedAt}'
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
        'error': 'Chưa mở tab vnEdu Web để kết nối phiên đăng nhập.',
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
      'error': 'Không kết nối được phiên vnEdu. Hãy kiểm tra tab vnEdu Web.',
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
    setState(() => _currentTab = 3);
    if (url.isNotEmpty) {
      await _bridge.pageController?.loadUrl(
        urlRequest: URLRequest(url: WebUri(url)),
      );
    } else {
      _showToast('Hãy đăng nhập vnEdu để mở Sổ đầu bài lớp $lop.');
    }
  }

  Future<void> _openLbgOnWeb() async {
    final resp = await _bridge.handleRuntimeMessage(
      source: 'panel',
      message: {'action': 'MOBILE_GET_URLS', 'payload': {}},
    );
    final url = (resp is Map && resp['result'] is Map)
        ? (resp['result']['lbgUrl'] ?? '').toString()
        : '';
    setState(() => _currentTab = 3);
    if (url.isNotEmpty) {
      await _bridge.pageController?.loadUrl(
        urlRequest: URLRequest(url: WebUri(url)),
      );
    } else {
      _showToast('Hãy đăng nhập vnEdu trước để mở Lịch báo giảng.');
    }
  }

  Future<void> _openSsoLogin({bool clearCookiesFirst = false}) async {
    if (clearCookiesFirst) {
      await CookieManager.instance().deleteAllCookies();
    }
    setState(() {
      _currentTab = 3;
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

  Future<void> _openPluginFeature(String tabId) async {
    setState(() {
      if (_currentTab != 5) _previousNavTab = _currentTab;
      _activePluginTab = tabId;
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

  Future<bool> _handleBackGesture() async {
    // 1. If viewing plugin panel overlay -> return to previous tab
    if (_currentTab == 5) {
      setState(() => _currentTab = _previousNavTab);
      return false;
    }

    // 2. If on vnEdu Web tab and WebView can go back -> go back in WebView
    if (_currentTab == 3) {
      final canBack = await _bridge.pageController?.canGoBack() ?? false;
      if (canBack) {
        await _bridge.pageController?.goBack();
        return false;
      }
      setState(() => _currentTab = 0);
      return false;
    }

    // 3. If on any other tab (KHDH, Học sinh, Tài khoản) -> return to Trang chủ
    if (_currentTab != 0) {
      setState(() => _currentTab = 0);
      return false;
    }

    // Already on Trang chủ -> allow system back / exit
    return true;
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
        return 'Kế hoạch dạy học & LBG';
      case 2:
        return 'Tra cứu Học sinh';
      case 3:
        return 'Cổng vnEdu Web';
      case 4:
        return 'Tài khoản & Cài đặt';
      case 5:
        return 'Công cụ DNT';
      default:
        return 'VnEdu Tools - DNT';
    }
  }

  Widget _buildBottomPluginDock() {
    final cs = Theme.of(context).colorScheme;
    return Container(
      height: 56,
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
        border: Border(
          top: BorderSide(color: Colors.grey.shade200, width: 1),
        ),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        itemCount: _pluginButtons.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (ctx, i) {
          final btn = _pluginButtons[i];
          final id = btn['id']!;
          final isSelected = _currentTab == 5 && _activePluginTab == id;
          return Material(
            color: isSelected
                ? cs.primary
                : const Color(0xFFEFF4FF),
            borderRadius: BorderRadius.circular(22),
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () => _openPluginFeature(id),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: isSelected
                        ? cs.primary
                        : cs.primary.withValues(alpha: 0.18),
                  ),
                ),
                child: Text(
                  btn['label']!,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: isSelected ? Colors.white : const Color(0xFF1E3A8A),
                  ),
                ),
              ),
            ),
          );
        },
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

    final navIndex = _currentTab == 5 ? _previousNavTab : _currentTab;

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
                  onPressed: () => setState(() => _currentTab = _previousNavTab),
                )
              : null,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      _appBarTitle,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'v$kAppVersion',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                  ),
                ],
              ),
              Text(
                _statusBanner,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Colors.white70),
              ),
            ],
          ),
          actions: [
            if (_currentTab == 3) ...[
              IconButton(
                tooltip: 'Quay lại trang trước',
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
                onPressed: () async {
                  if (await _bridge.pageController?.canGoBack() ?? false) {
                    await _bridge.pageController?.goBack();
                  }
                },
              ),
              IconButton(
                tooltip: _settings.desktopMode
                    ? 'Chế độ Máy tính'
                    : 'Chế độ Di động',
                icon: Icon(_settings.desktopMode
                    ? Icons.desktop_windows_rounded
                    : Icons.phone_android_rounded),
                onPressed: _toggleDesktopMode,
              ),
              PopupMenuButton<String>(
                onSelected: (val) async {
                  if (val == 'sync') {
                    await _syncAllOfflineData();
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
                itemBuilder: (ctx) => const [
                  PopupMenuItem(
                      value: 'sync', child: Text('🔄 Đồng bộ dữ liệu về máy')),
                  PopupMenuItem(value: 'reload', child: Text('↻ Tải lại trang')),
                  PopupMenuItem(value: 'forward', child: Text('➡️ Tiến tới')),
                  PopupMenuDivider(),
                  PopupMenuItem(
                      value: 'relogin',
                      child: Text('🔑 Đăng xuất & Đăng nhập lại')),
                ],
              ),
            ],
            if (_currentTab == 5)
              IconButton(
                tooltip: 'Tải lại bảng công cụ',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: () => _bridge.panelController?.reload(),
              ),
          ],
          bottom: _currentTab == 3 && _webProgress > 0 && _webProgress < 1
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(3),
                  child: LinearProgressIndicator(
                    value: _webProgress,
                    minHeight: 3,
                    backgroundColor: Colors.white24,
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(Colors.amberAccent),
                  ),
                )
              : null,
        ),
        body: IndexedStack(
          index: _currentTab,
          children: [
            // 0: Trang chủ (TKB hàng ngày + Cảnh báo + Ký SĐB thủ công)
            HomeDashboardScreen(
              data: _dashboardData,
              activeAccount: _activeAccount,
              isSyncing: _isSyncing,
              onSyncOfflineData: _syncAllOfflineData,
              onSignSingleLesson: _signSingleLesson,
              onOpenSdbClassPage: _openSdbClassPage,
              onOpenKhdhIssues: () => setState(() => _currentTab = 1),
              onOpenAccounts: () => setState(() => _currentTab = 4),
              onOpenVnEduWeb: () => setState(() => _currentTab = 3),
            ),

            // 1: KHDH / Sửa Lịch báo giảng
            KhdhLbgScreen(
              data: _dashboardData,
              onSaveLocalEdit: (key, edit) async {
                await _offlineCache.saveLocalLbgEdit(key, edit);
                await _reloadOfflineCache();
                _showToast('Đã lưu chỉnh sửa ghi chú vào máy!');
              },
              onOpenLbgOnWeb: _openLbgOnWeb,
              onSyncLbgFromWeb: _syncAllOfflineData,
            ),

            // 2: Tìm kiếm Học sinh (Offline & Online)
            StudentsSearchScreen(
              data: _dashboardData,
              onSyncStudents: _syncAllOfflineData,
            ),

            // 3: Trình duyệt vnEdu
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
                        ? 'Trang đăng nhập SSO vnEdu'
                        : 'vnEdu • ${Uri.tryParse(urlStr)?.host ?? "vnedu.vn"}';
                  });
                }
                await _injectExtensionAndAutoLogin(controller, urlStr);
              },
              onDownloadStartRequest: (controller, req) async {
                await _handleDownloadRequest(req);
              },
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

            // 5: Bộ Công cụ DNT 8 tab (overlay)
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
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildBottomPluginDock(),
            if (_currentTab != 5)
              NavigationBar(
                selectedIndex: navIndex,
                onDestinationSelected: (idx) =>
                    setState(() => _currentTab = idx),
                destinations: [
                  NavigationDestination(
                    icon: Badge(
                      isLabelVisible: _dashboardData.unsignedAlerts.isNotEmpty,
                      label: Text('${_dashboardData.unsignedAlerts.length}'),
                      child: const Icon(Icons.calendar_today_outlined),
                    ),
                    selectedIcon: Badge(
                      isLabelVisible: _dashboardData.unsignedAlerts.isNotEmpty,
                      label: Text('${_dashboardData.unsignedAlerts.length}'),
                      child: const Icon(Icons.calendar_today_rounded),
                    ),
                    label: 'Trang chủ',
                  ),
                  NavigationDestination(
                    icon: Badge(
                      isLabelVisible: _dashboardData.ppctIssueCount > 0,
                      label: Text('${_dashboardData.ppctIssueCount}'),
                      child: const Icon(Icons.edit_note_outlined),
                    ),
                    selectedIcon: Badge(
                      isLabelVisible: _dashboardData.ppctIssueCount > 0,
                      label: Text('${_dashboardData.ppctIssueCount}'),
                      child: const Icon(Icons.edit_note_rounded),
                    ),
                    label: 'KHDH',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.person_search_outlined),
                    selectedIcon: Icon(Icons.person_search_rounded),
                    label: 'Học sinh',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.language_outlined),
                    selectedIcon: Icon(Icons.language_rounded),
                    label: 'vnEdu Web',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.manage_accounts_outlined),
                    selectedIcon: Icon(Icons.manage_accounts_rounded),
                    label: 'Tài khoản',
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
