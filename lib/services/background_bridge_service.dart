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
  int _reqCounter = 0;
  final Map<String, Completer<dynamic>> _pendingReplies = {};

  static const Map<String, dynamic> _baseSalaryFallback = {
    'value': 2530000,
    'decree': '161/2026/NĐ-CP',
    'effectiveFrom': '01/07/2026',
    'source': 'Mặc định theo NĐ 161/2026/NĐ-CP',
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
      final url = (map?['url'] ?? '').toString().trim();
      return await _fetchPdfBase64(url);
    }

    if (action == 'RENDER_PDF_PAGES') {
      final b64 = (map?['base64'] ?? '').toString().trim();
      final maxPages = (map?['maxPages'] as num?)?.toInt() ?? 15;
      return await BackgroundPermissionService.instance
          .renderPdfBase64Pages(b64, maxPages: maxPages);
    }

    // 2. Native CORS-free base salary lookup
    if (action == 'FETCH_BASE_SALARY_ONLINE') {
      return await _fetchBaseSalaryOnline(force: map?['force'] == true);
    }

    // 2b. Native notification after silent auto-sign SDB completes
    if (action == 'NOTIFY_AUTO_SIGN_SDB_DONE') {
      await LessonAlarmService.instance.showAutoSignSdbCompletedNotification(
        weekLabel: (map?['week'] ?? '').toString(),
        summary: (map?['summary'] ?? '').toString(),
      );
      return {'ok': true};
    }

    // 3. On-demand script injection into vnEdu page (opens/runs directly on vnEdu tab)
    if (action == 'START_AUTO') {
      final res = await injectAssetScriptIntoPage('assets/extension/scripts/auto-sign.js');
      if (res['success'] == true) {
        onSwitchToVnEduTab?.call();
      }
      return res;
    }

    if (action == 'RUN_SO_KET') {
      final res = await injectAssetScriptIntoPage('assets/extension/scripts/so-ket-gvcn.js');
      if (res['success'] == true) {
        onSwitchToVnEduTab?.call();
      }
      return res;
    }

    // 4. Relay panel -> vnEdu page (matching background.js wrapper format)
    if (source == 'panel') {
      if (pageController == null) {
        return {'success': false, 'error': 'Chưa mở trang vnEdu. Hãy đăng nhập trước.'};
      }
      final resp = await dispatchToController(
        pageController,
        message,
        timeout: action == 'MOBILE_SDTH_SIGN_HASH'
            ? const Duration(seconds: 360)
            : const Duration(seconds: 90),
      );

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
        'MOBILE_LBG_GET_WEEKS',
        'MOBILE_LBG_GEN_WEEK',
        'MOBILE_LBG_DELETE_WEEK',
        'MOBILE_LBG_GET_LOG',
        'MOBILE_LBG_RESTORE_LOG',
        'MOBILE_LBG_LOOKUP_PPCT',
        'MOBILE_LBG_LOOKUP_PPCT_BATCH',
        'MOBILE_LBG_SAVE_WEEK',
      };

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
        'SIGN_KYSO_FOLDER_FILE',
        'PREVIEW_KYSO_FOLDER_FILE',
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
    if (url.isEmpty || !url.startsWith('http')) {
      return {'ok': false, 'error': 'URL PDF không hợp lệ'};
    }
    try {
      final resp = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 25));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return {'ok': false, 'error': 'HTTP ${resp.statusCode}'};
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
