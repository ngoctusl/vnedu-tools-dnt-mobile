import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/account_model.dart';
import '../services/account_vault_service.dart';
import '../services/background_bridge_service.dart';
import 'accounts_screen.dart';
import 'quick_actions_view.dart';

class HomeShellScreen extends StatefulWidget {
  const HomeShellScreen({super.key});

  @override
  State<HomeShellScreen> createState() => _HomeShellScreenState();
}

class _HomeShellScreenState extends State<HomeShellScreen> {
  final AccountVaultService _vault = AccountVaultService();
  final BackgroundBridgeService _bridge = BackgroundBridgeService();

  int _currentTab = 0;
  double _webProgress = 0;
  String _statusBanner = 'Đang tải trang đăng nhập vnEdu...';
  bool _initialized = false;

  List<VnEduAccount> _accounts = [];
  AppAuthSettings _settings = const AppAuthSettings();

  String _bridgeJs = '';
  String _autoLoginJs = '';
  final List<String> _contentScripts = [];

  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final accounts = await _vault.loadAccounts();
    final settings = await _vault.loadSettings();

    final bridgeJs = await rootBundle
        .loadString('assets/extension/mobile/mobile-chrome-bridge.js');
    final autoLoginJs = await rootBundle
        .loadString('assets/extension/mobile/auto-login-teacher.js');

    const scriptPaths = [
      'assets/extension/scripts/login-info-main.js',
      'assets/extension/libs/excel-reader.js',
      'assets/extension/inject-loader.js',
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
      _bridgeJs = bridgeJs;
      _autoLoginJs = autoLoginJs;
      _contentScripts
        ..clear()
        ..addAll(loadedScripts);
      _initialized = true;
      if (accounts.isEmpty) {
        _statusBanner = 'Chưa lưu tài khoản — mở tab Tài khoản để lưu đăng nhập tự động';
      }
    });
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

    // Ensure bridge is present
    await controller.evaluateJavascript(
      source: 'window.__dntBridgeRole = "page";\n$_bridgeJs',
    );

    // Inject all VnEdu Tools content scripts on vnedu.vn pages (except pure SSO page)
    if (lower.contains('vnedu.vn') && !lower.contains('user.vnedu.vn')) {
      for (final code in _contentScripts) {
        try {
          await controller.evaluateJavascript(source: code);
        } catch (e) {
          debugPrint('Content script inject warning: $e');
        }
      }
    }

    // Run SSO Auto-Login & Auto-Navigate to "Giáo viên"
    final acc = _activeAccount;
    final cfg = {
      'username': acc?.username ?? '',
      'password': acc?.password ?? '',
      'autoLogin': _settings.autoLogin && acc != null,
      'autoOpenTeacher': _settings.autoOpenTeacher,
      'customTeacherUrl': _settings.customTeacherUrl,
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

  Future<void> _openSsoLogin({bool clearCookiesFirst = false}) async {
    if (clearCookiesFirst) {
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

  Future<void> _goToTeacherPortal() async {
    setState(() => _currentTab = 0);
    if (_settings.customTeacherUrl.isNotEmpty) {
      await _bridge.pageController?.loadUrl(
        urlRequest: URLRequest(url: WebUri(_settings.customTeacherUrl)),
      );
      return;
    }

    final acc = _activeAccount;
    final cfg = {
      'username': acc?.username ?? '',
      'password': acc?.password ?? '',
      'autoLogin': false,
      'autoOpenTeacher': true,
      'customTeacherUrl': _settings.customTeacherUrl,
    };
    await _bridge.pageController?.evaluateJavascript(
      source:
          'window.__dntTeacherAutoClicked = false; window.__dntRunAutoLoginAndTeacher && window.__dntRunAutoLoginAndTeacher(${jsonEncode(cfg)});',
    );
    _showToast('Đang tìm và mở khu vực Giáo viên...');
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
        ? 'Đã chuyển sang chế độ Máy tính (khuyên dùng cho vnEdu)'
        : 'Đã chuyển sang chế độ Di động');
  }

  Future<void> _openPanelTab(String tabId) async {
    setState(() => _currentTab = 1);
    await Future.delayed(const Duration(milliseconds: 120));
    await _bridge.panelController?.evaluateJavascript(source: '''
      (function() {
        var btn = document.querySelector('.tab-btn[data-tab="$tabId"]');
        if (btn) btn.click();
      })();
    ''');
  }

  Future<void> _runQuickAction(String action, {String? openTabAfter}) async {
    if (_bridge.pageController == null) {
      _showToast('Hãy đăng nhập vnEdu ở tab đầu tiên trước.');
      return;
    }
    _showToast('Đang thực hiện...');
    final res = await _bridge.handleRuntimeMessage(
      source: 'panel',
      message: {'action': action},
      onToast: _showToast,
    );
    if (res is Map && res['success'] == false && res['error'] != null) {
      _showToast(res['error'].toString());
    } else {
      _showToast('Đã gửi lệnh thành công!');
      if (openTabAfter != null) {
        await _openPanelTab(openTabAfter);
      }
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

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'VnEdu Tools - DNT',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            Text(
              _statusBanner,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
        actions: _currentTab == 0
            ? [
                IconButton(
                  tooltip: 'Vào mục Giáo viên',
                  icon: const Icon(Icons.person_pin_rounded),
                  onPressed: _goToTeacherPortal,
                ),
                IconButton(
                  tooltip: _settings.desktopMode
                      ? 'Đang ở chế độ Máy tính'
                      : 'Đang ở chế độ Di động',
                  icon: Icon(_settings.desktopMode
                      ? Icons.desktop_windows_rounded
                      : Icons.phone_android_rounded),
                  onPressed: _toggleDesktopMode,
                ),
                IconButton(
                  tooltip: 'Tải lại trang',
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: () => _bridge.pageController?.reload(),
                ),
                PopupMenuButton<String>(
                  onSelected: (val) async {
                    if (val == 'back') {
                      if (await _bridge.pageController?.canGoBack() ?? false) {
                        await _bridge.pageController?.goBack();
                      }
                    } else if (val == 'forward') {
                      if (await _bridge.pageController?.canGoForward() ?? false) {
                        await _bridge.pageController?.goForward();
                      }
                    } else if (val == 'sso') {
                      await _openSsoLogin(clearCookiesFirst: false);
                    } else if (val == 'relogin') {
                      await _openSsoLogin(clearCookiesFirst: true);
                    }
                  },
                  itemBuilder: (ctx) => const [
                    PopupMenuItem(value: 'back', child: Text('⬅️ Quay lại')),
                    PopupMenuItem(value: 'forward', child: Text('➡️ Tiến tới')),
                    PopupMenuDivider(),
                    PopupMenuItem(
                        value: 'sso', child: Text('🔑 Mở lại trang SSO')),
                    PopupMenuItem(
                        value: 'relogin',
                        child: Text('🔄 Đăng xuất & Đăng nhập lại')),
                  ],
                ),
              ]
            : _currentTab == 1
                ? [
                    IconButton(
                      tooltip: 'Tải lại bảng công cụ',
                      icon: const Icon(Icons.refresh_rounded),
                      onPressed: () => _bridge.panelController?.reload(),
                    ),
                  ]
                : null,
        bottom: _currentTab == 0 && _webProgress > 0 && _webProgress < 1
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
          // TAB 0: vnEdu Portal WebView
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
                  if (status == 'captcha_required' || status == 'login_error') {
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

          // TAB 1: Full 8-tab VnEdu Tools DNT Panel WebView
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

          // TAB 2: Native Quick Actions Dashboard
          QuickActionsView(
            activeAccount: _activeAccount,
            onGoTeacher: _goToTeacherPortal,
            onOpenToolTab: _openPanelTab,
            onRunAction: _runQuickAction,
            onOpenAccounts: () => setState(() => _currentTab = 3),
          ),

          // TAB 3: Secure Accounts & Auto-Login Settings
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
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentTab,
        onDestinationSelected: (idx) => setState(() => _currentTab = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.school_outlined),
            selectedIcon: Icon(Icons.school),
            label: 'vnEdu',
          ),
          NavigationDestination(
            icon: Icon(Icons.build_circle_outlined),
            selectedIcon: Icon(Icons.build_circle),
            label: 'Công cụ DNT',
          ),
          NavigationDestination(
            icon: Icon(Icons.bolt_outlined),
            selectedIcon: Icon(Icons.bolt),
            label: 'Tác vụ nhanh',
          ),
          NavigationDestination(
            icon: Icon(Icons.manage_accounts_outlined),
            selectedIcon: Icon(Icons.manage_accounts),
            label: 'Tài khoản',
          ),
        ],
      ),
    );
  }
}
