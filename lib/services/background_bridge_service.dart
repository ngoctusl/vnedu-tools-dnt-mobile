import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'background_permission_service.dart';
import 'extension_storage_service.dart';
import 'lesson_alarm_service.dart';
import 'auto_activity_log_service.dart';

/// Acts as the Chrome Extension background service worker inside Flutter:
/// - Synchronizes chrome.storage.local between vnEdu WebView and Panel WebView
/// - Routes chrome.runtime.sendMessage requests between Panel <-> vnEdu page
/// - Handles native CORS-free HTTP requests (FETCH_PDF_BASE64, FETCH_BASE_SALARY_ONLINE)
/// - Injects on-demand automation scripts (auto-sign.js, so-ket-gvcn.js)
/// - Handles native clipboard copy and Excel/PDF file export & share
class BackgroundBridgeService {
  final ExtensionStorageService storage = ExtensionStorageService();

  InAppWebViewController? pageController;
  InAppWebViewController? panelController;

  void Function()? onStorageUpdated;
  void Function()? onSwitchToVnEduTab;
  void Function(String week, String summary)? onAutoSignSdbDone;
  Future<bool> Function({bool forceReload})? onEnsureVnEduReady;
  int _reqCounter = 0;
  final Map<String, Completer<dynamic>> _pendingReplies = {};

  static const Map<String, dynamic> _baseSalaryFallback = {
    'value': 2530000,
    'decree': '161/2026/NĐ-CP',
    'effectiveFrom': '01/07/2026',
    'source': 'Mặc định theo NĐ 161/2026/NĐ-CP',
  };

  static const Map<String, dynamic> _overtimeLawFallback = {
    'baseSalary': 2530000,
    'salaryDecree': 'NĐ 161/2026/NĐ-CP',
    'salaryEffectiveFrom': '01/07/2026',
    'overtimeLaw': 'TT 21/2025/TT-BGDĐT',
    'overtimeEffectiveFrom': '23/09/2025',
    'quotaLaw': 'TT 99/2026/TT-BGDĐT',
    'quotaEffectiveFrom': '30/11/2026',
    'staffingLaw': 'TT 20/2023/TT-BGDĐT',
    'positionAllowanceLaw': 'TT 33/2005/TT-BGD&ĐT',
    'ratePct': 150,
    'maxCapPeriods': 200,
    'quotas': {'th': 24, 'thcs': 20, 'thpt': 18},
    'allowancesNote':
        'Tính đủ PC khu vực, PC ưu đãi nghề, PC thu hút, PC thâm niên, PC chức vụ... (TT 21/2025 & Bộ GD&ĐT 02/2026)',
    'source': 'Chuẩn pháp lý hiện hành (TT 21/2025, TT 99/2026, NĐ 161/2026)',
  };

  void attachHandlers(
    InAppWebViewController controller, {
    required bool isPanel,
    void Function(String msg)? onToast,
    void Function(Map<String, dynamic> authEvent)? onAuthStatus,
  }) {
    if (isPanel) {
      panelController = controller;
    } else {
      pageController = controller;
    }

    controller.addJavaScriptHandler(
      handlerName: 'chrome_storage_get',
      callback: (args) async {
        final keys = args.isNotEmpty ? args.first : null;
        return await storage.getItems(keys);
      },
    );

    controller.addJavaScriptHandler(
      handlerName: 'chrome_storage_set',
      callback: (args) async {
        final raw = args.isNotEmpty && args.first is Map
            ? Map<String, dynamic>.from(args.first as Map)
            : <String, dynamic>{};
        final changes = await storage.setItems(raw);
        if (changes.isNotEmpty) {
          await _broadcastStorageChanges(changes);
          onStorageUpdated?.call();
        }
        return true;
      },
    );

    controller.addJavaScriptHandler(
      handlerName: 'chrome_storage_remove',
      callback: (args) async {
        final list = args.isNotEmpty && args.first is List
            ? (args.first as List).map((e) => e.toString()).toList()
            : <String>[];
        final changes = await storage.removeItems(list);
        if (changes.isNotEmpty) {
          await _broadcastStorageChanges(changes);
          onStorageUpdated?.call();
        }
        return true;
      },
    );

    controller.addJavaScriptHandler(
      handlerName: 'chrome_storage_clear',
      callback: (args) async {
        await storage.clearAll();
        return true;
      },
    );

    controller.addJavaScriptHandler(
      handlerName: 'chrome_message_reply',
      callback: (args) {
        if (args.isEmpty || args.first is! Map) return null;
        final data = Map<String, dynamic>.from(args.first as Map);
        final reqId = data['requestId']?.toString() ?? '';
        final completer = _pendingReplies.remove(reqId);
        if (completer != null && !completer.isCompleted) {
          completer.complete(data['response']);
        }
        return null;
      },
    );

    controller.addJavaScriptHandler(
      handlerName: 'chrome_send_message',
      callback: (args) async {
        if (args.isEmpty || args.first is! Map) return null;
        final payload = Map<String, dynamic>.from(args.first as Map);
        final source = payload['source']?.toString() ?? (isPanel ? 'panel' : 'page');
        final message = payload['message'];
        return await handleRuntimeMessage(
          source: source,
          message: message,
          onToast: onToast,
        );
      },
    );

    controller.addJavaScriptHandler(
      handlerName: 'native_copy_text',
      callback: (args) async {
        final text = args.isNotEmpty ? args.first.toString() : '';
        await Clipboard.setData(ClipboardData(text: text));
        return true;
      },
    );

    controller.addJavaScriptHandler(
      handlerName: 'native_copy_rich',
      callback: (args) async {
        if (args.isEmpty) return false;
        String text = '';
        String html = '';
        if (args.first is Map) {
          final map = Map<String, dynamic>.from(args.first as Map);
          text = (map['text'] ?? '').toString();
          html = (map['html'] ?? '').toString();
        } else {
          text = args.first.toString();
        }
        if (BackgroundPermissionService.instance.isAndroid) {
          final ok = await BackgroundPermissionService.instance.copyRichClipboard(
            text: text,
            html: html,
          );
          if (ok) return true;
        }
        await Clipboard.setData(ClipboardData(text: text));
        return true;
      },
    );

    controller.addJavaScriptHandler(
      handlerName: 'native_save_file',
      callback: (args) async {
        if (args.isEmpty || args.first is! Map) return false;
        final map = Map<String, dynamic>.from(args.first as Map);
        final filename = (map['filename'] ?? 'vnedu_export.xlsx').toString();
        final dataUrl = (map['dataUrl'] ?? '').toString();
        return await _saveAndShareDataUrl(filename, dataUrl, onToast);
      },
    );

    if (!isPanel && onAuthStatus != null) {
      controller.addJavaScriptHandler(
        handlerName: 'auth_status_update',
        callback: (args) {
          if (args.isNotEmpty && args.first is Map) {
            onAuthStatus(Map<String, dynamic>.from(args.first as Map));
          }
          return true;
        },
      );
    }
  }

  Future<void> _broadcastStorageChanges(
    Map<String, Map<String, dynamic>> changes,
  ) async {
    final encoded = jsonEncode(changes);
    final js = 'window.__dntOnStorageChanged && window.__dntOnStorageChanged($encoded);';
    for (final ctrl in [pageController, panelController]) {
      if (ctrl != null) {
        try {
          await ctrl.evaluateJavascript(source: js);
        } catch (_) {}
      }
    }
  }

  Future<dynamic> dispatchToController(
    InAppWebViewController? controller,
    dynamic message, {
    Duration timeout = const Duration(seconds: 90),
  }) async {
    if (controller == null) {
      return {'success': false, 'error': 'Trang vnEdu chưa sẵn sàng.'};
    }
    final reqId = 'req_${++_reqCounter}_${DateTime.now().millisecondsSinceEpoch}';
    final completer = Completer<dynamic>();
    _pendingReplies[reqId] = completer;

    final js =
        'window.__dntDispatchMessage && window.__dntDispatchMessage(${jsonEncode(reqId)}, ${jsonEncode(message)});';
    try {
      await controller.evaluateJavascript(source: js);
    } catch (e) {
      _pendingReplies.remove(reqId);
      return {'success': false, 'error': e.toString()};
    }

    try {
      return await completer.future.timeout(timeout);
    } on TimeoutException {
      _pendingReplies.remove(reqId);
      return {'success': false, 'error': 'Quá thời gian phản hồi từ trang vnEdu.'};
    }
  }

  Future<dynamic> handleRuntimeMessage({
    required String source,
    required dynamic message,
    void Function(String msg)? onToast,
  }) async {
    final map = message is Map ? Map<String, dynamic>.from(message) : null;
    final action = map?['action']?.toString() ?? '';

    // 0. Native SmartCA app switching (Xuất Lịch báo giảng & Ký số)
    if (action == 'MOBILE_OPEN_SMARTCA_APP') {
      final ok = await BackgroundPermissionService.instance.openSmartCaApp();
      return {'ok': ok};
    }

    if (action == 'MOBILE_BRING_APP_TO_FOREGROUND') {
      final ok = await BackgroundPermissionService.instance.bringAppToForeground();
      return {'ok': ok};
    }

    // 1. Native CORS-free PDF fetch
    if (action == 'FETCH_PDF_BASE64') {
      final payload = map?['payload'] is Map
          ? Map<String, dynamic>.from(map!['payload'] as Map)
          : null;
      final url = (map?['url'] ?? payload?['url'] ?? '').toString().trim();
      return await _fetchPdfBase64(url);
    }

    if (action == 'RENDER_PDF_PAGES') {
      final payload = map?['payload'] is Map
          ? Map<String, dynamic>.from(map!['payload'] as Map)
          : null;
      final b64 = (map?['base64'] ?? payload?['base64'] ?? '').toString().trim();
      final maxPages =
          ((map?['maxPages'] ?? payload?['maxPages']) as num?)?.toInt() ?? 15;
      return await BackgroundPermissionService.instance
          .renderPdfBase64Pages(b64, maxPages: maxPages);
    }

    // 2. Native CORS-free base salary & overtime law lookup
    if (action == 'FETCH_BASE_SALARY_ONLINE') {
      return await _fetchBaseSalaryOnline(force: map?['force'] == true);
    }
    if (action == 'FETCH_OVERTIME_LAW_ONLINE') {
      return await _fetchOvertimeLawOnline(
        force: map?['force'] == true,
        silent: map?['silent'] == true,
      );
    }

    // 2b. Native notification after silent auto-sign SDB completes
    if (action == 'NOTIFY_AUTO_SIGN_SDB_DONE') {
      final wk = (map?['week'] ?? '').toString();
      final sm = (map?['summary'] ?? '').toString();
      await LessonAlarmService.instance.showAutoSignSdbCompletedNotification(
        weekLabel: wk,
        summary: sm,
      );
      await AutoActivityLogService.log(
        category: 'sdb',
        title: wk.isNotEmpty ? 'Tự động ký Sổ đầu bài ($wk)' : 'Tự động ký Sổ đầu bài',
        detail: sm,
      );
      onAutoSignSdbDone?.call(wk, sm);
      return {'ok': true};
    }

    // 3. On-demand script injection into vnEdu page (opens/runs directly on vnEdu tab)
    if (action == 'START_AUTO') {
      if (onEnsureVnEduReady != null) {
        final ready = await onEnsureVnEduReady!(forceReload: false);
        if (!ready) {
          return {
            'success': false,
            'offline': true,
            'error': 'Không kết nối được máy chủ vnEdu. Vui lòng kiểm tra mạng.',
          };
        }
      }
      final res = await injectAssetScriptIntoPage('assets/extension/scripts/auto-sign.js');
      if (res['success'] == true) {
        onSwitchToVnEduTab?.call();
      }
      return res;
    }

    if (action == 'RUN_SO_KET') {
      if (onEnsureVnEduReady != null) {
        final ready = await onEnsureVnEduReady!(forceReload: false);
        if (!ready) {
          return {
            'success': false,
            'offline': true,
            'error': 'Không kết nối được máy chủ vnEdu. Vui lòng kiểm tra mạng.',
          };
        }
      }
      final res = await injectAssetScriptIntoPage('assets/extension/scripts/so-ket-gvcn.js');
      if (res['success'] == true) {
        onSwitchToVnEduTab?.call();
      }
      return res;
    }

    // 4. Relay panel -> vnEdu page (matching background.js wrapper format)
    if (source == 'panel') {
      if (action == 'STOP_FETCH_SDB') {
        return {'success': true};
      }
      if (pageController == null) {
        return {'success': false, 'error': 'Chưa mở trang vnEdu. Hãy đăng nhập trước.'};
      }

      // Match background.js wrapped response format for known actions
      const wrappedActions = {
        'OPEN_KE_HOACH_THANG',
        'FETCH_SDB_SIGNED',
        'TRIGGER_SILENT_AUTO_SIGN',
        'REFRESH_UNSIGNED_ALERTS',
        'TOGGLE_API_SIGN_MODAL',
        'RUN_API_STATS',
        'RUN_API_SIGN',
        'SYNC_UPGA_FROM_LBG',
        'FETCH_BOARDING_MAU3',
        'REFRESH_STUDENTS',
        'REFRESH_LOGIN_INFO',
        'FETCH_KYSO_FOLDERS',
        'CHECK_LBG_APPROVAL_STATUS',
        'MOBILE_TKB_FETCH_VNEDU_DATA',
        'MOBILE_TKB_AUTO_PCCM_FROM_LBG',
        'OPEN_KYSO_FOLDER_FILES',
        'LIST_KYSO_FOLDER_FILES',
        'DELETE_KYSO_FOLDER_FILE',
        'SIGN_KYSO_FOLDER_FILE',
        'PREVIEW_KYSO_FOLDER_FILE',
        'FETCH_DAY_THAY_INIT',
        'FIND_SUBSTITUTE_TEACHERS',
        'KET_CHUYEN_LBG',
        'FILL_LBG_NOW',
        'MOBILE_SIGN_SINGLE_SDB',
        'MOBILE_GET_SINGLE_SDB_DETAIL',
        'MOBILE_DELETE_SINGLE_SDB',
        'MOBILE_GET_URLS',
        'MOBILE_SEARCH_STUDENT_ONLINE',
        'MOBILE_GET_STUDENT_DETAIL',
        'MOBILE_SDTH_GET_SMARTCA_INFO',
        'MOBILE_SDTH_LIST',
        'MOBILE_SDTH_CHECK_MON_PHU',
        'MOBILE_SDTH_GET_FILES',
        'MOBILE_SDTH_HASH_FILE',
        'MOBILE_SDTH_SIGN_HASH',
        'MOBILE_SDTH_CHECK_FILE',
        'MOBILE_SDTH_UPDATE_STATUS',
        'MOBILE_SOKET_GET_STATUS',
        'MOBILE_SOKET_AUTO_FILL',
        'MOBILE_SOKET_SAVE_FULL',
        'MOBILE_LBG_GET_WEEKS',
        'MOBILE_LBG_CHECK_WEEK_EXISTS',
        'MOBILE_LBG_GEN_WEEK',
        'MOBILE_LBG_DELETE_WEEK',
        'MOBILE_LBG_GET_LOG',
        'MOBILE_LBG_RESTORE_LOG',
        'MOBILE_LBG_LOOKUP_PPCT',
        'MOBILE_LBG_LOOKUP_PPCT_BATCH',
        'MOBILE_LBG_SAVE_WEEK',
        'MOBILE_FREE_PERIODS_SCAN',
        'MOBILE_TEACHERS_FETCH_PHOTOS',
      };

      if (onEnsureVnEduReady != null) {
        final ready = await onEnsureVnEduReady!(forceReload: false);
        if (!ready) {
          const offlineErr =
              'Không kết nối được máy chủ vnEdu. Vui lòng kiểm tra mạng.';
          if (wrappedActions.contains(action)) {
            return {
              'success': false,
              'offline': true,
              'error': offlineErr,
              'result': {'ok': false, 'offline': true, 'error': offlineErr},
            };
          }
          return {
            'success': false,
            'ok': false,
            'offline': true,
            'error': offlineErr,
          };
        }
      }

      final reqTimeout = (action == 'MOBILE_SDTH_SIGN_HASH' ||
              action == 'MOBILE_GADT_SIGN_SMARTCA' ||
              action == 'MOBILE_FREE_PERIODS_SCAN' ||
              action == 'MOBILE_TKB_AUTO_PCCM_FROM_LBG')
          ? const Duration(seconds: 360)
          : const Duration(seconds: 90);

      var resp = await dispatchToController(
        pageController,
        message,
        timeout: reqTimeout,
      );

      // Tự động tải lại & đăng nhập lại vnEdu 1 lần nếu tải ẩn/nền gặp lỗi hết phiên (vnedu401/401/403)
      if (_isSessionOrAuthError(resp) && onEnsureVnEduReady != null) {
        final relogged = await onEnsureVnEduReady!(forceReload: true);
        if (relogged && pageController != null) {
          resp = await dispatchToController(
            pageController,
            message,
            timeout: reqTimeout,
          );
        }
      }

      if (action == 'OPEN_OVERTIME_MODAL') {
        final ok = resp is Map && resp['ok'] == true;
        if (ok) {
          onSwitchToVnEduTab?.call();
        }
        return {'success': ok};
      }
      if (action == 'STOP_FETCH_SDB') {
        return {'success': true};
      }
      const switchToVnEduActions = {
        'OPEN_KE_HOACH_THANG',
        'RUN_API_SIGN',
        'FILL_LBG_NOW',
      };
      if (switchToVnEduActions.contains(action) &&
          resp is Map &&
          resp['ok'] != false &&
          resp['success'] != false) {
        onSwitchToVnEduTab?.call();
      } else if (action == 'TOGGLE_API_SIGN_MODAL' &&
          resp is Map &&
          resp['ok'] == true &&
          resp['visible'] != false) {
        onSwitchToVnEduTab?.call();
      }
      if (wrappedActions.contains(action)) {
        return {'success': true, 'result': resp};
      }
      return resp;
    }

    // 5. Relay vnEdu page -> panel (e.g., DAY_THAY_PROGRESS, status updates)
    if (panelController != null) {
      return await dispatchToController(
        panelController,
        message,
        timeout: const Duration(seconds: 15),
      );
    }
    return null;
  }

  bool _isSessionOrAuthError(dynamic resp) {
    if (resp is! Map) return false;
    if (resp['ok'] == true || resp['success'] == true) return false;
    if (resp['offline'] == true) return false;
    final err = (resp['error'] ?? resp['message'] ?? '').toString().toLowerCase();
    if (err.isEmpty) return false;
    return err.contains('vnedu401') ||
        err.contains('phiên') ||
        err.contains('hết hiệu lực') ||
        err.contains('hết hạn') ||
        err.contains('chưa đăng nhập') ||
        err.contains('đăng nhập') ||
        err.contains('login') ||
        err.contains('unauthorized') ||
        err.contains('401') ||
        err.contains('403') ||
        err.contains('trang vnedu chưa sẵn sàng');
  }

  Future<Map<String, dynamic>> injectAssetScriptIntoPage(String assetPath) async {
    if (pageController == null) {
      return {'success': false, 'error': 'Trang vnEdu chưa sẵn sàng.'};
    }
    try {
      final code = await rootBundle.loadString(assetPath);
      await pageController!.evaluateJavascript(source: code);
      return {'success': true};
    } catch (e) {
      return {'success': false, 'error': 'Lỗi chạy script: $e'};
    }
  }

  Future<Map<String, dynamic>> _fetchPdfBase64(String url) async {
    var resolvedUrl = url.trim();
    if (resolvedUrl.startsWith('//')) {
      resolvedUrl = 'https:$resolvedUrl';
    } else if (resolvedUrl.startsWith('/')) {
      try {
        final cur = await pageController?.getUrl();
        if (cur != null && cur.scheme.startsWith('http') && cur.host.isNotEmpty) {
          resolvedUrl = '${cur.scheme}://${cur.host}$resolvedUrl';
        }
      } catch (_) {}
    }
    if (resolvedUrl.isEmpty || !resolvedUrl.startsWith('http')) {
      return {'ok': false, 'error': 'URL PDF không hợp lệ'};
    }
    if (resolvedUrl.toLowerCase().contains('vnedu.vn') && onEnsureVnEduReady != null) {
      final ready = await onEnsureVnEduReady!(forceReload: false);
      if (!ready) {
        return {
          'ok': false,
          'offline': true,
          'error': 'Không kết nối được máy chủ vnEdu.',
        };
      }
    }
    try {
      final headers = <String, String>{
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
        'Accept': 'application/pdf,application/octet-stream,*/*;q=0.8',
      };
      try {
        final cookies = await CookieManager.instance().getCookies(
          url: WebUri(resolvedUrl),
        );
        if (cookies.isNotEmpty) {
          headers['Cookie'] =
              cookies.map((c) => '${c.name}=${c.value}').join('; ');
        }
        final pageUrl = (await pageController?.getUrl())?.toString() ?? '';
        if (pageUrl.startsWith('http')) {
          headers['Referer'] = pageUrl;
        }
      } catch (_) {}

      final resp = await http
          .get(Uri.parse(resolvedUrl), headers: headers)
          .timeout(const Duration(seconds: 30));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return {'ok': false, 'error': 'Lỗi tải PDF (HTTP ${resp.statusCode})'};
      }
      if (resp.bodyBytes.isEmpty) {
        return {'ok': false, 'error': 'Tệp PDF trống.'};
      }
      return {
        'ok': true,
        'base64': base64Encode(resp.bodyBytes),
        'size': resp.bodyBytes.length,
      };
    } catch (e) {
      return {'ok': false, 'error': 'Lỗi tải PDF: $e'};
    }
  }

  Future<Map<String, dynamic>> _fetchBaseSalaryOnline({bool force = false}) async {
    const cacheTtlMs = 24 * 60 * 60 * 1000;
    if (!force) {
      final cachedMap = await storage.getItems(['baseSalaryOnlineCache']);
      final cached = cachedMap['baseSalaryOnlineCache'];
      if (cached is Map) {
        final val = (cached['value'] as num?)?.toInt() ?? 0;
        final fetchedAt = (cached['fetchedAt'] as num?)?.toInt() ?? 0;
        if (val >= 2530000 &&
            DateTime.now().millisecondsSinceEpoch - fetchedAt < cacheTtlMs) {
          return {'ok': true, 'fromCache': true, ...Map<String, dynamic>.from(cached)};
        }
      }
    }

    final fallback = {
      ..._baseSalaryFallback,
      'fetchedAt': DateTime.now().millisecondsSinceEpoch,
      'fallback': true,
    };

    try {
      final wikiUrl = Uri.parse(
        'https://vi.wikipedia.org/w/api.php?action=query&prop=extracts&explaintext=1&titles=L%C6%B0%C6%A1ng_c%C6%A1_s%E1%BB%9F&format=json&origin=*',
      );
      final resp = await http.get(wikiUrl).timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        final pages = (data['query']?['pages'] as Map?) ?? {};
        final text = pages.values.map((p) => (p?['extract'] ?? '').toString()).join('\n');
        final reFull = RegExp(r'(\d[.,]\d{3}[.,]\d{3})\s*(?:đồng|vnđ|vnd)', caseSensitive: false);
        int best = 0;
        for (final m in reFull.allMatches(text)) {
          final numVal = int.tryParse((m.group(1) ?? '').replaceAll(RegExp(r'[.,]'), '')) ?? 0;
          if (numVal >= 2530000 && numVal <= 15000000 && numVal % 10000 == 0 && numVal > best) {
            best = numVal;
          }
        }
        if (best >= 2530000) {
          final found = {
            'value': best,
            'decree': _baseSalaryFallback['decree'],
            'source': 'Wikipedia VI',
            'fetchedAt': DateTime.now().millisecondsSinceEpoch,
          };
          await storage.setItems({'baseSalaryOnlineCache': found});
          return {'ok': true, 'fromCache': false, ...found};
        }
      }
    } catch (_) {}

    await storage.setItems({'baseSalaryOnlineCache': fallback});
    return {'ok': true, 'fromCache': false, ...fallback};
  }

  Future<Map<String, dynamic>> _fetchOvertimeLawOnline({
    bool force = false,
    bool silent = false,
  }) async {
    const cacheTtlMs = 24 * 60 * 60 * 1000;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final cachedMap = await storage.getItems(['overtimeLawOnlineCache']);
    final prevCached = cachedMap['overtimeLawOnlineCache'];

    if (!force && prevCached is Map) {
      final fetchedAt = (prevCached['fetchedAt'] as num?)?.toInt() ?? 0;
      final baseSalary = (prevCached['baseSalary'] as num?)?.toInt() ?? 0;
      if (baseSalary >= 2530000 && nowMs - fetchedAt < cacheTtlMs) {
        return {
          'ok': true,
          'fromCache': true,
          'changed': false,
          ...Map<String, dynamic>.from(prevCached),
        };
      }
    }

    final result = Map<String, dynamic>.from(_overtimeLawFallback);
    result['quotas'] = Map<String, dynamic>.from(
      _overtimeLawFallback['quotas'] as Map,
    );
    result['fetchedAt'] = nowMs;
    final sources = <String>[];

    // 1. Check latest base salary & decree via Wikipedia VI (CORS-free)
    try {
      final wikiUrl = Uri.parse(
        'https://vi.wikipedia.org/w/api.php?action=query&prop=extracts&explaintext=1&titles=L%C6%B0%C6%A1ng_c%C6%A1_s%E1%BB%9F&format=json&origin=*',
      );
      final resp = await http.get(wikiUrl).timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        final pages = (data['query']?['pages'] as Map?) ?? {};
        final text =
            pages.values.map((p) => (p?['extract'] ?? '').toString()).join('\n');
        final reFull = RegExp(
          r'(\d[.,]\d{3}[.,]\d{3})\s*(?:đồng|vnđ|vnd)',
          caseSensitive: false,
        );
        int best = (result['baseSalary'] as num?)?.toInt() ?? 2530000;
        for (final m in reFull.allMatches(text)) {
          final numVal =
              int.tryParse((m.group(1) ?? '').replaceAll(RegExp(r'[.,]'), '')) ??
                  0;
          if (numVal >= 2530000 &&
              numVal <= 15000000 &&
              numVal % 10000 == 0 &&
              numVal > best) {
            best = numVal;
          }
        }
        result['baseSalary'] = best;
        // Look for any newer Nghị định (2026+)
        final reDecree = RegExp(
          r'(\d{1,3}/20(?:2[6-9]|3\d)/NĐ-CP)',
          caseSensitive: false,
        );
        final decMatches = reDecree.allMatches(text).toList();
        if (decMatches.isNotEmpty) {
          result['salaryDecree'] = 'NĐ ${decMatches.last.group(1)}';
        }
        sources.add('Wikipedia VI');
      }
    } catch (_) {}

    // 2. Check Bao Chinh Phu RSS/search for newer teacher overtime or quota circulars
    try {
      final rssUrl = Uri.parse(
        'https://baochinhphu.vn/rss/chinh-sach-va-cuoc-song.rss',
      );
      final resp = await http.get(rssUrl).timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200 && resp.body.isNotEmpty) {
        final body = resp.body;
        final lower = body.toLowerCase();
        // Detect any newer TT-BGDĐT (2026+) mentioning dạy thêm giờ
        if (lower.contains('dạy thêm giờ') || lower.contains('thừa giờ')) {
          final reOtLaw = RegExp(
            r'(\d{1,3}/20(?:2[6-9]|3\d)/TT-BGDĐT)',
            caseSensitive: false,
          );
          final m = reOtLaw.firstMatch(body);
          if (m != null) {
            result['overtimeLaw'] = 'TT ${m.group(1)}';
          }
        }
        sources.add('Báo Chính phủ');
      }
    } catch (_) {}

    if (sources.isNotEmpty) {
      result['source'] = 'Đã đối chiếu online (${sources.join(' • ')})';
    }

    final prevSalary =
        (prevCached is Map ? (prevCached['baseSalary'] as num?)?.toInt() : null) ??
            0;
    final prevOtLaw =
        (prevCached is Map ? (prevCached['overtimeLaw'] ?? '').toString() : '');
    final prevDecree =
        (prevCached is Map ? (prevCached['salaryDecree'] ?? '').toString() : '');
    final changed = prevCached is Map &&
        (prevSalary != result['baseSalary'] ||
            prevOtLaw != result['overtimeLaw'] ||
            prevDecree != result['salaryDecree']);

    await storage.setItems({
      'overtimeLawOnlineCache': result,
      'baseSalaryOnlineCache': {
        'value': result['baseSalary'],
        'decree': result['salaryDecree'].toString().replaceFirst('NĐ ', ''),
        'source': result['source'],
        'fetchedAt': nowMs,
      },
    });

    if (force || changed || !silent) {
      final rawLcs = (result['baseSalary'] as num?)?.toInt() ?? 2530000;
      final lcsFormatted = rawLcs.toString().replaceAllMapped(
            RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
            (m) => '${m[1]}.',
          );
      await AutoActivityLogService.log(
        category: 'sync',
        title: changed
            ? 'Cập nhật luật thừa giờ & lương mới'
            : 'Kiểm tra cập nhật luật thừa giờ',
        detail:
            'LCS: $lcsFormatted đ (${result['salaryDecree']}) • ${result['overtimeLaw']} (${result['ratePct']}%, trần ${result['maxCapPeriods']}t) • ${result['quotaLaw']}',
      );
    }

    return {
      'ok': true,
      'fromCache': false,
      'changed': changed,
      ...result,
    };
  }

  String _inferMimeType(String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.xlsx')) {
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    }
    if (lower.endsWith('.xls')) return 'application/vnd.ms-excel';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.csv')) return 'text/csv';
    return 'application/octet-stream';
  }

  Future<bool> _saveAndShareDataUrl(
    String filename,
    String dataUrl,
    void Function(String msg)? onToast,
  ) async {
    try {
      final commaIdx = dataUrl.indexOf(',');
      if (commaIdx < 0) return false;
      final b64 = dataUrl.substring(commaIdx + 1);
      final bytes = base64Decode(b64);
      final dir = await getTemporaryDirectory();
      final safeName = filename.replaceAll(RegExp(r'[^\w.\-\u00C0-\u1EF9 ]+'), '_');
      final file = File('${dir.path}/$safeName');
      await file.writeAsBytes(bytes, flush: true);
      final mimeType = _inferMimeType(safeName);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: mimeType, name: safeName)],
        text: safeName,
      );
      return true;
    } catch (e) {
      onToast?.call('Lỗi chia sẻ tệp: $e');
      return false;
    }
  }
}
