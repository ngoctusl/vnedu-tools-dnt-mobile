import 'dart:async';
import 'dart:convert';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'app_shared_data_store.dart';
import 'vnedu_api_endpoints.dart';

/// Dịch vụ gọi API vnEdu v5 thế hệ 3.0 (Tối ưu tối đa tốc độ & độ ổn định):
/// - Nạp lõi JS 1 lần duy nhất mỗi phiên trang (`window.__v2CoreVer = 6`), không biên dịch lại.
/// - RAM TTL Cache 60 giây (0 byte ghi ổ đĩa), tự bỏ qua khi `force: true` & tự xóa khi có thao tác ghi.
/// - Chống gọi trùng in-flight (`__v2Inflight`), giới hạn luồng song song tối đa 4 (`__v2Pool`) tránh nghẽn 4G.
/// - Tự động thử lại 1 lần (300ms) cho lỗi mạng/5xx tạm thời ở lệnh đọc GET; phát hiện phiên hết hạn tức thì.
class VnEduV2ApiService {
  VnEduV2ApiService._();

  /// Loại bỏ hoàn toàn thẻ HTML (`<h2>`, `<br>`, `&nbsp;`...) và chuỗi JSON rác trước khi hiển thị lên giao diện Flutter
  static String cleanApiText(dynamic raw, {int maxLen = 240}) {
    if (raw == null) return '';
    String txt;
    if (raw is Map) {
      if (raw['msg'] != null && raw['msg'].toString().trim().isNotEmpty) {
        txt = raw['msg'].toString();
      } else if (raw['message'] != null && raw['message'].toString().trim().isNotEmpty) {
        txt = raw['message'].toString();
      } else {
        final parts = <String>[];
        raw.forEach((k, v) {
          final ks = k.toString();
          if (v == null || v is Map || v is List) return;
          if (ks == 'success' || ks == 'ok' || ks == 'status' || ks == 'code') return;
          final vs = v.toString().trim();
          if (vs.isNotEmpty) parts.add('$ks: $vs');
        });
        txt = parts.join(' • ');
      }
    } else if (raw is List) {
      txt = raw.isEmpty ? '' : '${raw.length} mục dữ liệu';
    } else {
      txt = raw.toString();
    }
    txt = txt
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' • ')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (txt.length > maxLen) {
      return '${txt.substring(0, maxLen)}…';
    }
    return txt;
  }

  // Verified ExtJS open_class constants from flatMenuCatalog
  static const String kModLichCongTac = 'Module.Edu.Lich_Cong_Tac_Tuan.Lich_Cong_Tac_User';
  static const String kModLichCongTacBgh = 'Module.Edu.Lich_Cong_Tac_Tuan.Lich_Cong_Tac';
  static const String kModVanBanSearch = 'MyDesktop.Edu.Vb_Search.List';
  static const String kModVanBanPublish = 'MyDesktop.Edu.Vb_Publish.List';
  static const String kModBangTin = 'MyDesktop.Edu.Thong_Bao.List';
  static const String kModHoSoNhanSu = VnEduApiEndpoints.modHoSoNhanSu;
  static const String kModKhcn = VnEduApiEndpoints.modKhcn;
  static const String kModMienGiamHs = 'MyDesktop.Edu.Mien_Giam.List_MienGiam_ByHs';
  static const String kModHocBaSo = VnEduApiEndpoints.modHocBaSo;
  static const String kModNeNep = 'app.nenep.main';
  static const String kModBaoAnBanTru = 'app.qlbuaan.main';
  static const String kModYTe = 'app.yte.main';
  static const String kModChuyenLop = 'MyDesktop.Edu.Chuyen_Lop.List';
  static const String kModNghiHoc = 'MyDesktop.Edu.Nghi_Hoc.List';
  static const String kModXetTnThcs = 'MyDesktop.Edu.XetTotNghiep.THCS.TsList';
  static const String kModNghiPhepNs = 'app.nghiphepgv.thongkenhansu';
  static const String kModKyThi = 'MyDesktop.Exam.Examinations.List';
  static const String kModThiLai = 'MyDesktop.Edu.Report.Hs_thi_lai';
  static const String kModCauHinhCotDiem = 'MyDesktop.Edu.cau_hinh_cot_diem.Cau_hinh_cot_diem';
  static const String kModCopyLop = 'MyDesktop.Edu.Copy_Lop.List';
  static const String kModUyQuyenSms = 'MyDesktop.Edu.GuiSMS.Uy_Quyen';
  static const String kModSoToChuyenMon = 'app.sotochuyenmon.main';
  static const String kModThongKeAppVnEdu = 'app.thongkeappvnedu.main';
  static const String kModLyDoNghi = 'app.diemdanh.ly_so_nghi';
  static const String kModBaoCaoSll = 'app.solienlac.js.report_thanh_toan_truong';
  static const String kModDashboardHocBa = 'app.kyso.hocba.js.dashboard_sodiemtonghop';
  static const String kModDashboardGcntn = 'app.kyso.hocba.js.dashboard_gcntn';
  static const String kModKetChuyenHocBa = 'app.kyso.hocba.js.ket_chuyen_file';
  static const String kModSoHoaHocBa = 'app.sohoa_hocba.js.main';
  static const String kModBaoLucHocDuong = 'app.baoluchocduong.main';
  static const String kModCoSoVatChat = 'app.cosovatchat.quanlycosovatchat.main';
  static const String kModTaiSanThietBi = 'app.taisanthietbi.main';

  static const String _coreBootstrapJs = r'''
if (window.__v2CoreVer !== 8) {
  window.__v2CoreVer = 8;
  window.__v2Inflight = window.__v2Inflight || {};
  window.__v2RamCache = window.__v2RamCache || new Map();

  window.__v2GetCookie = function (name) {
    try {
      const m = document.cookie.match(new RegExp('(?:^|; )' + name + '=([^;]*)'));
      return m ? decodeURIComponent(m[1]) : '';
    } catch (_) { return ''; }
  };

  window.__v2ClearRamCache = function () {
    try { if (window.__v2RamCache) window.__v2RamCache.clear(); } catch (_) {}
  };

  window.__v2Context = function () {
    const origin = (window.location && window.location.origin && window.location.origin !== 'null')
      ? window.location.origin
      : 'https://vnedu.vn';
    const urlParams = new URLSearchParams((window.location && window.location.search) || '');
    const _nowDt = new Date();
    const _vnDefaultNamHoc = String(_nowDt.getMonth() < 7 ? (_nowDt.getFullYear() - 1) : _nowDt.getFullYear());
    const namHoc = String(
      window.__dntSharedNamHoc ||
      window.app_nam_hoc ||
      window.__autoNamHoc ||
      window.phpviet_nam_hoc ||
      urlParams.get('app_nam_hoc') ||
      (window.Ext && Ext.Ajax && Ext.Ajax.extraParams && Ext.Ajax.extraParams.app_nam_hoc) ||
      _vnDefaultNamHoc
    ).trim();
    const myToken = String(
      window.__autoMyToken ||
      window.my_token ||
      urlParams.get('my_token') ||
      window.__v2GetCookie('vnedu_csrf_token') ||
      (window.Ext && Ext.Ajax && Ext.Ajax.extraParams && Ext.Ajax.extraParams.my_token) ||
      ''
    ).trim();
    const userId = String(
      window.__autoUserId ||
      window.my_user_id ||
      window.phpviet_user_id ||
      urlParams.get('my_user_id') ||
      ''
    ).trim();
    const gvId = String(window.phpviet_gv_id || window.__autoGvId || '').trim();
    const truongId = String(
      window.phpviet_site_id ||
      window.truong_id ||
      window.phpviet_truong_id ||
      ''
    ).trim();
    const isAdmin = Number(window.phpviet_user_is_admin || 0) === 1;
    const isAdminPhanHieu = Number(window.phpviet_user_is_admin_phan_hieu || 0) === 1;
    const defaultHeaders = {};
    try {
      if (window.Ext && Ext.Ajax && Ext.Ajax.defaultHeaders) {
        for (const k of Object.keys(Ext.Ajax.defaultHeaders)) {
          const v = Ext.Ajax.defaultHeaders[k];
          if (typeof v === 'string' && v) defaultHeaders[k] = v;
        }
      }
    } catch (_) {}
    const capHoc = String(
      window.phpviet_cap_hoc ||
      window.app_cap_hoc ||
      window.cap_hoc_id ||
      window.__autoCapHoc ||
      urlParams.get('cap_hoc') ||
      '2'
    ).trim();
    let schoolName = String(
      window.phpviet_site_name ||
      window.ten_truong ||
      window.school_name ||
      window.TEN_TRUONG ||
      ''
    ).trim();
    if (!schoolName) {
      try {
        const selectors = ['.x-toolbar-text', '#ux-taskbar-start', '.school-name', '.ten-truong', '.header-title', 'title'];
        for (const sel of selectors) {
          const els = document.querySelectorAll(sel);
          for (const el of els) {
            const t = String(el.textContent || '').replace(/\s+/g, ' ').trim();
            const m = t.match(/((?:Trường|TRƯỜNG)\s+[^|\-–•\n]{3,80})/);
            if (m && m[1]) {
              schoolName = m[1].trim();
              break;
            }
          }
          if (schoolName) break;
        }
        if (!schoolName && document.title) {
          const dt = String(document.title).replace(/\s*[-–|]\s*vnEdu.*$/i, '').trim();
          if (dt && !/^vnedu/i.test(dt) && dt.length >= 4 && dt.length <= 90) {
            schoolName = dt;
          }
        }
      } catch (_) {}
    }
    const userFullName = String(
      window.phpviet_user_fullname ||
      window.phpviet_full_name ||
      window.full_name ||
      ''
    ).trim();
    return { origin, namHoc, myToken, userId, gvId, truongId, capHoc, schoolName, userFullName, isAdmin, isAdminPhanHieu, defaultHeaders };
  };

  window.__v2Pool = async function (taskFns, concurrency) {
    const limit = Math.max(1, concurrency || 4);
    const results = new Array(taskFns.length);
    let idx = 0;
    const workers = Array.from({ length: Math.min(limit, taskFns.length) }, async () => {
      while (idx < taskFns.length) {
        const cur = idx++;
        try {
          results[cur] = await taskFns[cur]();
        } catch (err) {
          results[cur] = { ok: false, error: String(err && err.message ? err.message : err) };
        }
      }
    });
    await Promise.all(workers);
    return results;
  };
  window.__v2Batch = window.__v2Pool;

  window.__v2Call = async function (callName, params, method, timeoutMs, opts) {
    const ctx = window.__v2Context();
    if (!ctx.origin || !ctx.origin.includes('vnedu.vn')) {
      return { ok: false, error: 'Chưa mở trang vnEdu.vn' };
    }
    const usePost = (method || 'GET').toUpperCase() === 'POST';
    const options = opts || {};
    const force = options.force === true;
    const ttlMs = typeof options.ttlMs === 'number' ? options.ttlMs : (usePost ? 0 : 60000);
    const isMutation = options.mutation === true || (usePost && !options.cacheable);

    if (isMutation) {
      window.__v2ClearRamCache();
    }

    const q = new URLSearchParams();
    q.set('call', callName);
    if (ctx.namHoc) {
      q.set('app_nam_hoc', ctx.namHoc);
      q.set('nam_hoc', ctx.namHoc);
    }
    if (ctx.myToken) q.set('my_token', ctx.myToken);
    const bodyParams = new URLSearchParams();
    if (params && typeof params === 'object') {
      for (const [k, v] of Object.entries(params)) {
        if (v === undefined || v === null) continue;
        if (usePost) bodyParams.set(k, String(v));
        else q.set(k, String(v));
      }
    }
    if (usePost) {
      if (ctx.namHoc && !bodyParams.has('app_nam_hoc')) bodyParams.set('app_nam_hoc', ctx.namHoc);
      if (ctx.namHoc && !bodyParams.has('nam_hoc')) bodyParams.set('nam_hoc', ctx.namHoc);
      if (ctx.myToken && !bodyParams.has('my_token')) bodyParams.set('my_token', ctx.myToken);
    }
    const url = `${ctx.origin}/v5/?${q.toString()}`;
    const cacheKey = (!isMutation && ttlMs > 0)
      ? `${usePost ? 'P' : 'G'}:${url}:${usePost ? bodyParams.toString() : ''}`
      : '';

    if (cacheKey && !force && window.__v2RamCache.has(cacheKey)) {
      const hit = window.__v2RamCache.get(cacheKey);
      if (hit && (Date.now() - hit.ts) < ttlMs) {
        return hit.val;
      }
      window.__v2RamCache.delete(cacheKey);
    }

    const dedupeKey = !isMutation ? (cacheKey || url) : '';
    if (dedupeKey && window.__v2Inflight[dedupeKey]) {
      return window.__v2Inflight[dedupeKey];
    }

    const headers = Object.assign({ 'X-Requested-With': 'XMLHttpRequest' }, ctx.defaultHeaders);
    if (usePost) headers['Content-Type'] = 'application/x-www-form-urlencoded; charset=UTF-8';

    const executeOnce = async () => {
      const ac = typeof AbortController !== 'undefined' ? new AbortController() : null;
      const timer = ac ? setTimeout(() => { try { ac.abort(); } catch (_) {} }, timeoutMs || 9000) : null;
      try {
        const resp = await fetch(url, {
          method: usePost ? 'POST' : 'GET',
          credentials: 'include',
          headers,
          body: usePost ? bodyParams.toString() : undefined,
          signal: ac ? ac.signal : undefined,
        });
        const text = await resp.text();
        const trimmed = text.trim();
        const isAuthFail = resp.status === 401 || resp.status === 403;
        const isLoginHtml = /^<!doctype\s+html|^<html/i.test(trimmed) && /login|dang[\s_-]?nhap|sso\.vnedu/i.test(trimmed.slice(0, 1800));
        if (isAuthFail || isLoginHtml) {
          window.__v2ClearRamCache();
          return {
            ok: false,
            status: resp.status,
            call: callName,
            errorCode: 'SESSION_EXPIRED',
            sessionExpired: true,
            noCache: true,
            error: `[${callName}] SESSION_EXPIRED (HTTP ${resp.status}): Phiên đăng nhập vnEdu đã hết hạn. Hãy mở tab vnEdu để đăng nhập lại.`,
          };
        }
        let parsed = null;
        try { parsed = JSON.parse(trimmed); } catch (_) { parsed = trimmed.slice(0, 600); }
        const logicalFail = parsed && typeof parsed === 'object' && parsed.success === false && !Array.isArray(parsed.data) && !Array.isArray(parsed.aRoot);
        const httpErr = !resp.ok
          ? `[${callName}] HTTP ${resp.status}${typeof parsed === 'string' && parsed ? ': ' + parsed.slice(0, 140) : ''}`
          : '';
        const logicErr = logicalFail
          ? `[${callName}] HTTP ${resp.status}: ${String(parsed.msg || parsed.message || parsed.error || 'Yêu cầu bị từ chối')}`
          : '';
        return {
          ok: resp.ok && !logicalFail,
          status: resp.status,
          call: callName,
          data: parsed,
          transient: resp.status >= 500 || resp.status === 429,
          error: logicErr || httpErr,
        };
      } catch (err) {
        const isAbort = err && err.name === 'AbortError';
        return {
          ok: false,
          call: callName,
          transient: !isAbort,
          error: isAbort ? `[${callName}] Quá thời gian phản hồi` : `[${callName}] ${String(err && err.message ? err.message : err)}`,
        };
      } finally {
        if (timer) clearTimeout(timer);
      }
    };

    const runFetch = (async () => {
      try {
        let out = await executeOnce();
        // Thử lại 1 lần duy nhất cho lỗi mạng/5xx tạm thời ở lệnh đọc không thay đổi dữ liệu
        if (!out.ok && out.transient && !out.sessionExpired && !isMutation && !options.noRetry) {
          await new Promise(r => setTimeout(r, 300));
          out = await executeOnce();
        }
        if (out.ok && cacheKey) {
          if (window.__v2RamCache.size >= 60) {
            const firstKey = window.__v2RamCache.keys().next().value;
            if (firstKey) window.__v2RamCache.delete(firstKey);
          }
          window.__v2RamCache.set(cacheKey, { ts: Date.now(), val: out });
        }
        return out;
      } finally {
        if (dedupeKey && window.__v2Inflight) delete window.__v2Inflight[dedupeKey];
      }
    })();

    if (dedupeKey) window.__v2Inflight[dedupeKey] = runFetch;
    return runFetch;
  };

  window.__v2EnsureGvId = async function (ctx) {
    if (ctx.gvId) return ctx.gvId;
    try {
      const res = await window.__v2Call('edu.giao_vien.getGVId', { user_id: ctx.userId }, 'GET', 2500, { ttlMs: 300000, noRetry: true });
      if (res && res.ok && res.data) {
        const raw = typeof res.data === 'object'
          ? (res.data.gv_id || res.data.id || res.data.data || '')
          : res.data;
        const clean = String(raw || '').trim();
        if (clean && clean !== '0') {
          window.__autoGvId = clean;
          return clean;
        }
      }
    } catch (_) {}
    return '';
  };

  window.__v2ExtractList = function (resp) {
    if (!resp || !resp.ok || resp.data === null || resp.data === undefined || resp.data === '') return [];
    const d = resp.data;
    if (Array.isArray(d)) return d;
    if (typeof d === 'object') {
      const keys = ['aRoot', 'data', 'rows', 'items', 'list', 'result', 'records', 'ds'];
      for (const k of keys) {
        if (Array.isArray(d[k])) return d[k];
      }
      for (const containerKey of ['data', 'result']) {
        const sub = d[containerKey];
        if (sub && typeof sub === 'object' && !Array.isArray(sub)) {
          for (const k of keys) {
            if (Array.isArray(sub[k])) return sub[k];
          }
        }
      }
    }
    return [];
  };
}
''';

  static final Map<String, Future<Map<String, dynamic>>> _dartInflight = {};

  static void clearDartInflight() {
    _dartInflight.clear();
  }

  static bool _isReadOnlyBody(String bodyJs) {
    final upper = bodyJs.toUpperCase();
    return !upper.contains("'POST'") &&
        !upper.contains('"POST"') &&
        !upper.contains('MUTATION: TRUE');
  }

  static Future<Map<String, dynamic>> _runJs(
    InAppWebViewController? controller,
    String bodyJs, {
    Map<String, dynamic> args = const {},
    Duration timeout = const Duration(seconds: 22),
    bool? allowRetry,
    String? dedupeKey,
  }) async {
    if (controller == null) {
      return {
        'ok': false,
        'error': 'WebView vnEdu chưa sẵn sàng. Hãy mở tab vnEdu và đăng nhập trước.',
      };
    }

    final int startEpoch = AppSharedDataStore.instance.sessionEpoch;
    final isRead = _isReadOnlyBody(bodyJs);
    final canRetry = allowRetry ?? isRead;
    final String? effectiveDedupeKey = dedupeKey != null
        ? 'ep$startEpoch:$dedupeKey'
        : (isRead ? 'ep$startEpoch:${bodyJs.hashCode}:${jsonEncode(args)}' : null);

    if (effectiveDedupeKey != null &&
        _dartInflight.containsKey(effectiveDedupeKey)) {
      return _dartInflight[effectiveDedupeKey]!;
    }

    Future<Map<String, dynamic>> runWithRetry() async {
      final maxAttempts = canRetry ? 3 : 1;
      for (int attempt = 1; attempt <= maxAttempts; attempt++) {
        try {
          final url = (await controller
                  .getUrl()
                  .timeout(const Duration(seconds: 5), onTimeout: () => null))
              ?.toString() ??
              '';
          if (!url.toLowerCase().contains('vnedu.vn')) {
            return {
              'ok': false,
              'error': 'Bạn chưa đăng nhập vào hệ thống vnEdu. Hãy mở tab vnEdu trước.',
            };
          }
          // Nạp lõi 1 lần mỗi phiên trang WebView; các lần gọi sau chỉ chạy đoạn bodyJs siêu nhẹ
          final sharedNamHoc = AppSharedDataStore.instance.appNamHocCode;
          final coreReady = await controller
              .evaluateJavascript(
                source:
                    'window.__dntSharedNamHoc = ${jsonEncode(sharedNamHoc)}; window.__v2CoreVer === 8',
              )
              .timeout(const Duration(seconds: 6));
          if (coreReady != true && coreReady?.toString() != 'true') {
            await controller
                .evaluateJavascript(
                  source:
                      'window.__dntSharedNamHoc = ${jsonEncode(sharedNamHoc)};\n$_coreBootstrapJs',
                )
                .timeout(const Duration(seconds: 8));
          }
          final res = await controller
              .callAsyncJavaScript(
                functionBody: bodyJs,
                arguments: args,
              )
              .timeout(timeout);
          if (res == null) {
            if (attempt < maxAttempts) {
              await Future<void>.delayed(Duration(milliseconds: attempt == 1 ? 350 : 800));
              continue;
            }
            return {'ok': false, 'error': 'Không nhận được phản hồi từ trang vnEdu.'};
          }
          if (res.error != null && res.error!.isNotEmpty) {
            return {'ok': false, 'error': res.error};
          }
          final val = res.value;
          Map<String, dynamic> mapped;
          if (val is Map) {
            mapped = Map<String, dynamic>.from(jsonDecode(jsonEncode(val)) as Map);
          } else if (val is String && val.trim().startsWith('{')) {
            mapped = Map<String, dynamic>.from(jsonDecode(val) as Map);
          } else {
            mapped = {'ok': true, 'data': val};
          }
          if (AppSharedDataStore.instance.sessionEpoch != startEpoch) {
            return {
              'ok': false,
              'stale': true,
              'error': 'Phiên dữ liệu đã thay đổi, hủy phản hồi cũ.',
            };
          }
          if (mapped['ok'] == false &&
              mapped['transient'] == true &&
              attempt < maxAttempts) {
            await Future<void>.delayed(Duration(milliseconds: attempt == 1 ? 350 : 800));
            continue;
          }
          return mapped;
        } on TimeoutException {
          if (attempt < maxAttempts) {
            await Future<void>.delayed(Duration(milliseconds: attempt == 1 ? 350 : 800));
            continue;
          }
          return {
            'ok': false,
            'timeout': true,
            'error': 'Kết nối vnEdu quá thời gian chờ (${timeout.inSeconds}s). Vui lòng thử lại.',
          };
        } catch (e) {
          if (attempt < maxAttempts) {
            await Future<void>.delayed(Duration(milliseconds: attempt == 1 ? 350 : 800));
            continue;
          }
          return {'ok': false, 'error': e.toString()};
        }
      }
      return {'ok': false, 'error': 'Không thể kết nối máy chủ vnEdu.'};
    }

    final future = runWithRetry();
    if (effectiveDedupeKey != null) {
      _dartInflight[effectiveDedupeKey] = future;
      future.whenComplete(() {
        if (_dartInflight[effectiveDedupeKey] == future) {
          _dartInflight.remove(effectiveDedupeKey);
        }
      });
    }
    return future;
  }

  /// Xóa bộ nhớ đệm RAM (khi đổi tài khoản hoặc đăng xuất)
  static Future<void> clearRamCache(InAppWebViewController? controller) async {
    _dartInflight.clear();
    try {
      await controller
          ?.evaluateJavascript(
            source: 'window.__v2ClearRamCache && window.__v2ClearRamCache();',
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  /// Tầng 2: Mở thẳng 1 chạm cửa sổ phân hệ vnEdu theo `open_class` đã xác thực từ `start_menu_data`
  static Future<Map<String, dynamic>> openVnEduModule(
    InAppWebViewController? controller, {
    required String openClass,
    String fallbackTitle = '',
  }) {
    return _runJs(
      controller,
      r'''
const target = String(openClass || '').trim();
if (!target) return { ok: false, error: 'Thiếu mã phân hệ vnEdu.' };
const maximizeActive = () => {
  setTimeout(() => {
    try {
      if (window.Ext && window.Ext.WindowManager) {
        const w = window.Ext.WindowManager.getActive();
        if (w) {
          if (typeof w.maximize === 'function') w.maximize();
          if (typeof w.toFront === 'function') w.toFront();
        }
      }
    } catch (_) {}
  }, 350);
};
try {
  if (window.Ext && window.Ext.ComponentQuery && typeof window.Ext.ComponentQuery.query === 'function') {
    try {
      const items = window.Ext.ComponentQuery.query('menuitem') || [];
      for (const it of items) {
        const oc = String(it.open_class || (it.initialConfig && it.initialConfig.open_class) || '').trim();
        if (oc === target) {
          if (typeof it.handler === 'function') {
            it.handler.call(it.scope || it, it);
            maximizeActive();
            return { ok: true, method: 'menuitem.handler', openClass: target };
          }
          if (typeof it.fireEvent === 'function') {
            it.fireEvent('click', it);
            maximizeActive();
            return { ok: true, method: 'menuitem.fireEvent', openClass: target };
          }
        }
      }
    } catch (_) {}
  }
  if (target.startsWith('app.')) {
    const ctx = window.__v2Context();
    const qs = new URLSearchParams({ call: target, app_nam_hoc: ctx.namHoc });
    if (ctx.myToken) qs.set('my_token', ctx.myToken);
    window.location.href = `${ctx.origin}/v5/?${qs.toString()}`;
    return { ok: true, method: 'app_url_nav', openClass: target };
  }

  if (window.Ext) {
    if (typeof window.Ext.loadApplicationScript === 'function') {
      try { window.Ext.loadApplicationScript(target); } catch (_) {}
    }
    const tryInstantiate = () => {
      try {
        const appRef = window.myDesktopApp || (window.MyDesktop && window.MyDesktop.app) || null;
        if (appRef && typeof appRef.getModule === 'function') {
          const mod = appRef.getModule(target);
          if (mod && typeof mod.createWindow === 'function') {
            const w = mod.createWindow();
            if (w && typeof w.show === 'function') w.show();
            maximizeActive();
            return { ok: true, method: 'appRef.getModule', openClass: target };
          }
        }
        const inst = window.Ext.create(target, appRef ? { app: appRef } : {});
        if (inst) {
          if (typeof inst.createWindow === 'function') {
            const w = inst.createWindow({ title: fallbackTitle || target });
            if (w && typeof w.show === 'function') w.show();
            maximizeActive();
            return { ok: true, method: 'Ext.create.createWindow', openClass: target };
          }
          if (appRef && typeof appRef.createWindow === 'function') {
            appRef.createWindow(inst);
            maximizeActive();
            return { ok: true, method: 'appRef.createWindow(inst)', openClass: target };
          }
          if (typeof inst.show === 'function') {
            inst.show();
            maximizeActive();
            return { ok: true, method: 'Ext.create.show', openClass: target };
          }
        }
      } catch (err) {
        return { ok: false, error: `Không mở được "${fallbackTitle || target}": ${err && err.message ? err.message : err}` };
      }
      return { ok: false, error: `Không tìm thấy hàm mở cửa sổ cho "${fallbackTitle || target}".` };
    };

    const existing = window.Ext.ClassManager && window.Ext.ClassManager.get(target);
    if (existing) {
      return tryInstantiate();
    }
    if (typeof window.Ext.require === 'function') {
      return await new Promise((resolve) => {
        let done = false;
        const finish = (r) => { if (!done) { done = true; resolve(r); } };
        const timer = setTimeout(() => finish(tryInstantiate()), 4500);
        try {
          window.Ext.require(target, () => {
            clearTimeout(timer);
            finish(tryInstantiate());
          });
        } catch (e) {
          clearTimeout(timer);
          finish({ ok: false, error: String(e && e.message ? e.message : e) });
        }
      });
    }
    return tryInstantiate();
  }
  return { ok: false, error: `Trang vnEdu Desktop chưa tải xong để mở "${fallbackTitle || target}".` };
} catch (e) {
  return { ok: false, error: String(e && e.message ? e.message : e) };
}
''',
      args: {'openClass': openClass, 'fallbackTitle': fallbackTitle},
    );
  }

  /// 100% chỉ-đọc: Nhận diện 5 chức vị thực trên vnEdu qua 7 API lõi (pool 4 luồng + RAM cache 60s)
  static Future<Map<String, dynamic>> detectVnEduRoles(
    InAppWebViewController? controller, {
    bool force = false,
  }) {
    return _runJs(
      controller,
      r'''
const ctx = window.__v2Context();
function truthyFlag(resp, keys) {
  if (!resp || !resp.ok || resp.data === null || resp.data === undefined) return false;
  const d = resp.data;
  if (d === true || d === 1 || d === '1' || d === 'true') return true;
  if (typeof d === 'object') {
    for (const k of (keys || ['is_gvcn', 'is_bgh', 'is_admin', 'isAdmin', 'data', 'result', 'value', 'status'])) {
      const v = d[k];
      if (v === true || v === 1 || v === '1' || v === 'true') return true;
    }
  }
  return false;
}

// 1) Đọc ngay tín hiệu có sẵn trên trang vnEdu (0ms, không tốn mạng)
let menuHasBgh = false, menuHasAdmin = false, menuHasGvcn = false, menuHasGvbm = false;
try {
  const smTxt = window.start_menu_data ? JSON.stringify(window.start_menu_data) : '';
  if (smTxt) {
    if (smTxt.includes('Lich_Cong_Tac_Tuan.Lich_Cong_Tac"') || smTxt.includes('Vb_Publish.List')) menuHasBgh = true;
    if (smTxt.includes('Copy_Lop.List') || smTxt.includes('Cau_hinh_cot_diem')) menuHasAdmin = true;
    if (smTxt.includes('app.sochunhiem') || smTxt.includes('Chuyen_Lop.List')) menuHasGvcn = true;
    if (smTxt.includes('so_diem') || smTxt.includes('lich_bao_giang')) menuHasGvbm = true;
  }
} catch (_) {}

const gvId = ctx.gvId || await window.__v2EnsureGvId(ctx);
const opts = { force: !!force, ttlMs: 120000, cacheable: true, noRetry: true };

// 2) Chỉ gọi đúng 1 đợt song song tối đa 4 API siêu nhẹ (khóa trần 3.2 giây, không retry gây chậm)
const [lopMonRes, lopCnRes, toBmRes, bghCheckRes] = await Promise.all([
  window.__v2Call('edu.giao_vien.getLopMonDay', { gv_id: gvId }, 'GET', 3200, opts),
  window.__v2Call('edu.giao_vien.getLopChuNhiem', { gv_id: gvId }, 'POST', 3200, opts),
  window.__v2Call('edu.giao_vien.listToBoMonByTruong', {}, 'GET', 3200, opts),
  (ctx.isAdmin || menuHasBgh)
    ? Promise.resolve({ ok: true, data: menuHasBgh })
    : window.__v2Call('edu.giao_vien.checkHieuPhoHieuTruong', { gv_id: gvId }, 'GET', 3200, opts),
]);

const allRes = [lopMonRes, lopCnRes, toBmRes, bghCheckRes];
const expired = allRes.find(r => r && r.sessionExpired);
if (expired) {
  return { ok: false, sessionExpired: true, error: expired.error };
}

const lopMon = window.__v2ExtractList(lopMonRes);
const lopCn = window.__v2ExtractList(lopCnRes);
const toBm = window.__v2ExtractList(toBmRes);

const hasId = (list, keys, target) => !!target && list.some(it => keys.some(k => String((it && it[k]) || '') === String(target)));

const isGvbm = lopMon.length > 0 || !!gvId;
const isGvcn = lopCn.length > 0;
const isTtcm = hasId(toBm, ['to_truong_id', 'gv_to_truong_id', 'to_pho_id', 'gv_to_pho_id'], gvId);
const isBgh = truthyFlag(bghCheckRes);
const isAdmin = ctx.isAdmin || ctx.isAdminPhanHieu;

const finalGvbm = isGvbm || menuHasGvbm;
const finalGvcn = isGvcn || (menuHasGvcn && lopCn.length > 0);
const finalTtcm = isTtcm;
const finalBgh = isBgh || (menuHasBgh && !isAdmin);
const finalAdmin = isAdmin || (menuHasAdmin && (ctx.isAdmin || ctx.isAdminPhanHieu));

const roles = [];
const shortRoles = [];
if (finalGvbm) { roles.push('Giáo viên bộ môn'); shortRoles.push('GVBM'); }
if (finalGvcn) { roles.push('Giáo viên chủ nhiệm'); shortRoles.push('GVCN'); }
if (finalTtcm) { roles.push('Tổ trưởng / Tổ phó chuyên môn'); shortRoles.push('TTCM'); }
if (finalBgh) { roles.push('Ban Giám hiệu'); shortRoles.push('BGH'); }
if (finalAdmin) { roles.push('Admin trường'); shortRoles.push('Admin'); }
if (roles.length === 0 && (ctx.userId || gvId)) {
  roles.push('Giáo viên / Cán bộ');
  shortRoles.push('GV');
}

let recommendedTier = 'free';
if (finalAdmin || finalBgh || finalTtcm) recommendedTier = 'bgh';
else if (finalGvcn) recommendedTier = 'gvcn';
else if (finalGvbm) recommendedTier = 'gvbm';

const suggested = [];
const addSug = (id) => { if (!suggested.includes(id)) suggested.push(id); };
if (finalBgh || finalAdmin) {
  addSug('__native_bgh_dashboard');
  addSug('__native_tkb_builder');
  addSug('__native_exam_schedule');
  addSug('__native_report_builder');
  addSug('__native_free_periods');
}
if (finalTtcm) {
  addSug('__native_giao_an');
  addSug('__native_bgh_dashboard');
  addSug('__native_report_builder');
}
if (finalGvcn) {
  addSug('__native_diem_danh');
  addSug('__native_gvcn_hub');
  addSug('__native_hocba_sll_hub');
  addSug('__native_lop_va_anh');
  addSug('__native_student_count');
}
if (finalGvbm) {
  addSug('__native_so_diem_gv');
  addSug('__native_gvbm_hub');
  addSug('__native_kyso_sdth');
  addSug('__native_khdh');
}
addSug('__native_school_info');

const lopCnNames = lopCn.map(l => String(l.ten || l.ten_lop || l.name || '').trim()).filter(Boolean).slice(0, 5);

let deptName = '';
try {
  for (const tb of toBm) {
    if (!tb || typeof tb !== 'object') continue;
    const isMember = [tb.to_truong_id, tb.gv_to_truong_id, tb.to_pho_id, tb.gv_to_pho_id, tb.gv_id]
      .some(v => v != null && String(v) === String(gvId));
    if (isMember) {
      deptName = String(tb.ten || tb.ten_to || tb.name || '').trim();
      if (deptName) break;
    }
  }
} catch (_) {}
return {
  ok: true, namHoc: ctx.namHoc, userId: ctx.userId, gvId, truongId: ctx.truongId,
  schoolName: ctx.schoolName || '',
  teacherName: ctx.userFullName || '',
  department: deptName,
  lopMon: lopMon.slice(0, 60),
  lopCn: lopCn.slice(0, 15),
  isAdmin: finalAdmin, isBgh: finalBgh, isTtcm: finalTtcm, isGvcn: finalGvcn, isGvbm: finalGvbm,
  roles, shortRoles, recommendedTier,
  suggestedFeatureIds: suggested.slice(0, 8),
  lopMonCount: lopMon.length, lopCnCount: lopCn.length, lopCnNames,
};
''',
      args: {'force': force},
    );
  }

  /// FREE: Hồ sơ nhân sự cá nhân xác thực (100% chỉ-đọc)
  static Future<Map<String, dynamic>> fetchTeacherProfile(
    InAppWebViewController? controller, {
    bool force = false,
  }) {
    return _runJs(
      controller,
      r'''
const ctx = window.__v2Context();
const gvId = await window.__v2EnsureGvId(ctx);
const callOpts = { force: !!force, ttlMs: 120000 };

const extractProfileObj = (res) => {
  const rawD = res && res.data;
  if (!rawD || typeof rawD !== 'object') return {};
  if (Array.isArray(rawD.aRoot) && rawD.aRoot[0] && typeof rawD.aRoot[0] === 'object') return rawD.aRoot[0];
  if (rawD.data && typeof rawD.data === 'object' && !Array.isArray(rawD.data)) return rawD.data;
  if (Array.isArray(rawD.data) && rawD.data[0] && typeof rawD.data[0] === 'object') return rawD.data[0];
  if (Array.isArray(rawD) && rawD[0] && typeof rawD[0] === 'object') return rawD[0];
  return rawD;
};

const hasRealProfileFields = (obj) => {
  if (!obj || typeof obj !== 'object') return false;
  const ignore = new Set(['success', 'status', 'code', 'msg', 'message', 'error', 'total', 'totalCount', 'data', 'rows', 'items']);
  for (const [k, v] of Object.entries(obj)) {
    if (ignore.has(k)) continue;
    if (v != null && typeof v !== 'object' && String(v).trim() !== '' && String(v).trim() !== 'null') {
      return true;
    }
  }
  return false;
};

const matchTeacherInList = (list) => {
  if (!Array.isArray(list) || list.length === 0) return null;
  const norm = (s) => String(s || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/\s+/g, ' ').trim();
  const targetName = norm(ctx.userFullName);
  for (const r of list) {
    if (!r || typeof r !== 'object') continue;
    const ids = [r.gv_id, r.giao_vien_id, r.id, r.user_id, r.nhan_su_id].map(x => String(x || '').trim());
    if ((gvId && ids.includes(String(gvId))) || (ctx.userId && ids.includes(String(ctx.userId)))) {
      return r;
    }
  }
  if (targetName) {
    for (const r of list) {
      if (!r || typeof r !== 'object') continue;
      const rn = norm(r.ho_ten || r.ten_gv || r.full_name || r.ten || r.name || '');
      if (rn && rn === targetName) return r;
    }
  }
  return null;
};

// 1) Thử API hồ sơ cá nhân chuẩn
let hsRes = await window.__v2Call('vnedu.giaovien.api.getHoSoGV', { gv_id: gvId, giao_vien_id: gvId, id: gvId, user_id: ctx.userId }, 'GET', 9000, callOpts);
if (hsRes.sessionExpired) return { ok: false, sessionExpired: true, error: hsRes.error };
let profileObj = extractProfileObj(hsRes);

// 2) Fallback sang danh sách Nhân sự trường (app.edu.giao_vien.service.nhan_su.getDanhSach)
if (!hasRealProfileFields(profileObj)) {
  try {
    const nsRes = await window.__v2Call('app.edu.giao_vien.service.nhan_su.getDanhSach', { truong_id: ctx.truongId, start: 0, limit: 200, page: 1 }, 'GET', 9000, callOpts);
    const matched = matchTeacherInList(window.__v2ExtractList(nsRes));
    if (matched) profileObj = matched;
  } catch (_) {}
}

// 3) Fallback sang danh sách GV Tổ bộ môn (edu.gadt.dsGiaoVienTbm)
if (!hasRealProfileFields(profileObj)) {
  try {
    const tbmRes = await window.__v2Call('edu.gadt.dsGiaoVienTbm', { hoc_ky: Number(hocKy) || 1, cap_hoc: Number(capHoc) || ctx.capHoc || '', gv_id: gvId, start: 0, limit: 500 }, 'GET', 9000, callOpts);
    const matched = matchTeacherInList(window.__v2ExtractList(tbmRes));
    if (matched) profileObj = matched;
  } catch (_) {}
}

// Bổ sung tên trường & họ tên từ ngữ cảnh vnEdu nếu hồ sơ chưa có
if (profileObj && typeof profileObj === 'object') {
  profileObj = Object.assign({}, profileObj);
  if (!profileObj.ten_truong && ctx.schoolName) profileObj.ten_truong = ctx.schoolName;
  if (!profileObj.ho_ten && ctx.userFullName) profileObj.ho_ten = ctx.userFullName;
}

return {
  ok: hsRes.ok || hasRealProfileFields(profileObj),
  hoSoGv: profileObj,
  schoolName: ctx.schoolName || '',
  error: hasRealProfileFields(profileObj) ? '' : (hsRes.error || ''),
};
''',
      args: {'force': force, 'hocKy': AppSharedDataStore.instance.hocKy, 'capHoc': AppSharedDataStore.instance.capHoc},
    );
  }

  /// GVBM: Cảnh báo thiếu điểm, Lớp/Môn dạy, Học bạ môn phụ & Quyền KHCN (pool 4 luồng + RAM cache)
  static Future<Map<String, dynamic>> fetchGvbmGradeAudit(
    InAppWebViewController? controller, {
    int? hocKy,
    int? capHoc,
    bool force = false,
  }) {
    final resolvedHocKy = hocKy ?? AppSharedDataStore.instance.hocKy;
    final resolvedCapHoc = capHoc ?? AppSharedDataStore.instance.capHoc;
    return _runJs(
      controller,
      r'''
const ctx = window.__v2Context();
const gvId = await window.__v2EnsureGvId(ctx);
const opts = { force: !!force, ttlMs: 60000 };
const ch = String(capHoc || ctx.capHoc || '2');
const [lopMonRes, thieuHsRes, gsGvRes, hbMonRes, khcnRoleRes] = await window.__v2Pool([
  () => window.__v2Call('edu.giao_vien.getLopMonDay', { gv_id: gvId, hoc_ky: hocKy, cap_hoc: ch }, 'GET', 7000, opts),
  () => window.__v2Call('edu.so_diem_report.getGSThieuDiemHocSinh', { gv_id: gvId, hoc_ky: hocKy, cap_hoc: ch, start: 0, limit: 500 }, 'GET', 7000, opts),
  () => window.__v2Call('edu.so_diem_report.getGSDiemGV', { gv_id: gvId, hoc_ky: hocKy, cap_hoc: ch, start: 0, limit: 500 }, 'GET', 7000, opts),
  () => window.__v2Call('app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachKyMonPhu', { gv_id: gvId, hoc_ky: hocKy, cap_hoc: ch, start: 0, limit: 500 }, 'GET', 7000, opts),
  () => window.__v2Call('edu.khcn.checkRole', { gv_id: gvId }, 'GET', 5000, opts),
], 4);
const expired = [lopMonRes, thieuHsRes, gsGvRes, hbMonRes, khcnRoleRes].find(r => r && r.sessionExpired);
if (expired) return { ok: false, sessionExpired: true, error: expired.error };
return {
  ok: true,
  hocKy,
  namHoc: ctx.namHoc,
  lopMon: window.__v2ExtractList(lopMonRes).slice(0, 200),
  thieuDiemHs: window.__v2ExtractList(thieuHsRes).slice(0, 500),
  gsDiemGv: window.__v2ExtractList(gsGvRes).slice(0, 250),
  hocBaMonPhu: window.__v2ExtractList(hbMonRes).slice(0, 300),
  khcnRole: khcnRoleRes.data,
};
''',
      args: {'hocKy': resolvedHocKy, 'capHoc': resolvedCapHoc, 'force': force},
    );
  }

  /// GVBM/GVCN: Gửi Sổ Liên Lạc đột xuất (chỉ gọi khi người dùng xác nhận)
  static Future<Map<String, dynamic>> sendQuickSll(
    InAppWebViewController? controller, {
    required String mode, // 'gvbm' | 'gvcn'
    required String lopId,
    required String content,
    String hocSinhIds = '',
  }) {
    return _runJs(
      controller,
      r'''
const callName = mode === 'gvcn'
  ? 'phpviet_truong.sll_gvcn_dot_xuat'
  : 'phpviet_truong.sll_gvbm_dot_xuat';
const res = await window.__v2Call(callName, {
  lop_id: lopId,
  hoc_sinh_ids: hocSinhIds,
  noi_dung: content,
  content: content,
}, 'POST', 10000, { mutation: true });
return { ok: res.ok, call: callName, status: res.status, data: res.data, error: res.error || '' };
''',
      args: {'mode': mode, 'lopId': lopId, 'content': content, 'hocSinhIds': hocSinhIds},
    );
  }

  /// GVCN: Tải lớp chủ nhiệm, danh sách HS, gom NX GVBM, Khen thưởng/Kỷ luật, Bán trú & Sức khỏe
  static Future<Map<String, dynamic>> fetchGvcnHomeroomData(
    InAppWebViewController? controller, {
    int? hocKy,
    String? selectedLopId,
    bool force = false,
  }) {
    final resolvedHocKy = hocKy ?? AppSharedDataStore.instance.hocKy;
    return _runJs(
      controller,
      r'''
const ctx = window.__v2Context();
const gvId = await window.__v2EnsureGvId(ctx);
const opts = { force: !!force, ttlMs: 60000, cacheable: true };
let lopCnRes = await window.__v2Call('edu.giao_vien.getLopChuNhiem', { gv_id: gvId }, 'POST', 8000, opts);
if (lopCnRes && lopCnRes.sessionExpired) return { ok: false, sessionExpired: true, error: lopCnRes.error };
let lopCnList = window.__v2ExtractList(lopCnRes);
if (lopCnList.length === 0) {
  lopCnRes = await window.__v2Call('edu.giao_vien.getLopChuNhiem', { gv_id: gvId }, 'GET', 8000, opts);
  lopCnList = window.__v2ExtractList(lopCnRes);
}
const targetId = String(selectedLopId || '').trim();
const activeLop = (targetId
  ? lopCnList.find(l => String(l.id || l.lop_id || l.lop_hoc_id || '') === targetId)
  : null) || lopCnList[0] || {};
const lopId = String(activeLop.id || activeLop.lop_id || activeLop.lop_hoc_id || '');
let students = [], nxGvbm = [], khenThuong = [], kyLuat = [], banTru = [], sucKhoe = [];
if (lopId) {
  const [hsRes, nxRes, btRes, skRes] = await window.__v2Pool([
    () => window.__v2Call('edu.hoc_sinh.getHocSinh', { lop_id: lopId, lop_hoc_id: lopId, hoc_ky: hocKy, limit: 80 }, 'GET', 9000, opts),
    () => window.__v2Call('edu.so_hoc_ba.getNxGvTbm', { lop_id: lopId, lop_hoc_id: lopId, hoc_ky: hocKy }, 'GET', 9000, opts),
    () => window.__v2Call('edu.hoc_sinh.getListHocBanTru', { lop_id: lopId, lop_hoc_id: lopId }, 'GET', 9000, opts),
    () => window.__v2Call('edu.hoc_sinh.getLatestSucKhoe', { lop_id: lopId, lop_hoc_id: lopId }, 'GET', 9000, opts),
  ], 4);
  const expired = [hsRes, nxRes, btRes, skRes].find(r => r && r.sessionExpired);
  if (expired) return { ok: false, sessionExpired: true, error: expired.error };
  students = window.__v2ExtractList(hsRes).slice(0, 80);
  nxGvbm = window.__v2ExtractList(nxRes).slice(0, 80);
  banTru = window.__v2ExtractList(btRes).slice(0, 80);
  sucKhoe = window.__v2ExtractList(skRes).slice(0, 80);
}
return {
  ok: true, hocKy, lopCnList: lopCnList.slice(0, 10),
  activeLopId: lopId,
  activeLopName: String(activeLop.ten || activeLop.ten_lop || activeLop.name || ''),
  students, nxGvbm, khenThuong, kyLuat, banTru, sucKhoe,
};
''',
      args: {'hocKy': resolvedHocKy, 'selectedLopId': selectedLopId ?? '', 'force': force},
    );
  }

  /// GVCN: Lưu Hạnh kiểm/Rèn luyện & Nhận xét GVCN (tùy chọn ghi thẳng học bạ)
  static Future<Map<String, dynamic>> saveGvcnConductAndRemark(
    InAppWebViewController? controller, {
    required String lopId,
    required String hocSinhId,
    required int hocKy,
    required String hanhKiem,
    required String nhanXet,
    bool ghiHocBa = false,
  }) {
    return _runJs(
      controller,
      r'''
const hkRes = await window.__v2Call('edu.so_hanh_kiem.save', {
  lop_id: lopId, hoc_sinh_id: hocSinhId, hoc_ky: hocKy, hanh_kiem: hanhKiem, ren_luyen: hanhKiem,
}, 'POST', 10000, { mutation: true });
const nxRes = await window.__v2Call('edu.gvcn_nhan_xet.save', {
  lop_id: lopId, hoc_sinh_id: hocSinhId, hoc_ky: hocKy, nhan_xet: nhanXet,
}, 'POST', 10000, { mutation: true });
let hbRes = null;
if (ghiHocBa) {
  hbRes = await window.__v2Call('edu.so_hoc_ba.saveVNEN_GHIHB', {
    lop_id: lopId, hoc_sinh_id: hocSinhId, hoc_ky: hocKy, nhan_xet: nhanXet,
  }, 'POST', 10000, { mutation: true });
}
return { ok: hkRes.ok || nxRes.ok, hkOk: hkRes.ok, nxOk: nxRes.ok, hbOk: hbRes ? hbRes.ok : null };
''',
      args: {
        'lopId': lopId, 'hocSinhId': hocSinhId, 'hocKy': hocKy,
        'hanhKiem': hanhKiem, 'nhanXet': nhanXet, 'ghiHocBa': ghiHocBa,
      },
    );
  }

  /// BGH & Tổ CM: Giám sát trường, tổ CM, phê duyệt SCN, PCGD & TT25 (pool 4 luồng chống nghẽn + RAM cache)
  static Future<Map<String, dynamic>> fetchBghSchoolDashboard(
    InAppWebViewController? controller, {
    int? hocKy,
    int? capHoc,
    int? tuTuan,
    int? denTuan,
    bool force = false,
  }) {
    final resolvedHocKy = hocKy ?? AppSharedDataStore.instance.hocKy;
    final resolvedCapHoc = capHoc ?? AppSharedDataStore.instance.capHoc;
    return _runJs(
      controller,
      r'''
const ctx = window.__v2Context();
const gvId = await window.__v2EnsureGvId(ctx);
const ch = String(capHoc || ctx.capHoc || '2');
const fromW = (tuTuan && tuTuan > 0) ? tuTuan : (hocKy === 2 ? 19 : 1);
const toW = (denTuan && denTuan >= fromW) ? denTuan : (hocKy === 2 ? 35 : 18);
const opts = { force: !!force, ttlMs: 60000 };
const [
  tkDiemRes, gsGvRes, gaHtRes, gaTtRes, dsGvTbmRes,
  lbgToRes, scnRes, pcgdRes, tt25Res, kcRes
] = await window.__v2Pool([
  () => window.__v2Call('edu.so_diem_report.getTkTinhHinhNhapDiem', { hoc_ky: hocKy, cap_hoc: ch, cap_hoc_id: ch, start: 0, limit: 500 }, 'GET', 7000, opts),
  () => window.__v2Call('edu.so_diem_report.getGSDiemGV', { hoc_ky: hocKy, cap_hoc: ch, cap_hoc_id: ch, start: 0, limit: 500 }, 'GET', 7000, opts),
  () => window.__v2Call('edu.gadt.tongquanht', { hoc_ky: hocKy, cap_hoc: ch, cap_hoc_id: ch, tu_tuan: fromW, den_tuan: toW }, 'GET', 7000, opts),
  () => window.__v2Call('edu.gadt.tongquantt', { hoc_ky: hocKy, cap_hoc: ch, cap_hoc_id: ch, tu_tuan: fromW, den_tuan: toW, gv_id: gvId }, 'GET', 7000, opts),
  () => window.__v2Call('edu.gadt.dsGiaoVienTbm', { hoc_ky: hocKy, cap_hoc: ch, gv_id: gvId, start: 0, limit: 500 }, 'GET', 7000, opts),
  () => window.__v2Call('edu.lich_bao_giang.getListGvUyQuyenByTo', { gv_id: gvId, cap_hoc: ch }, 'GET', 7000, opts),
  () => window.__v2Call('edu.emis.getPheDuyetSochunhiem', { hoc_ky: hocKy, cap_hoc: ch, start: 0, limit: 500 }, 'GET', 7000, opts),
  () => window.__v2Call('edu.pcgd.getList', { cap_hoc: ch, start: 0, limit: 500 }, 'GET', 7000, opts),
  () => window.__v2Call('app.csdl.service.thongke.thongke_tt25_so_lieu', { cap_hoc: ch }, 'GET', 7000, opts),
  () => window.__v2Call('app.kyso.serv.file.checkKetChuyen', { hoc_ky: hocKy, cap_hoc: ch }, 'GET', 7000, opts),
], 4);
const expired = [tkDiemRes, gsGvRes, gaHtRes, gaTtRes, dsGvTbmRes, lbgToRes, scnRes, pcgdRes, tt25Res, kcRes].find(r => r && r.sessionExpired);
if (expired) return { ok: false, sessionExpired: true, error: expired.error };
return {
  ok: true, hocKy,
  tkNhapDiem: window.__v2ExtractList(tkDiemRes).slice(0, 300),
  gsDiemGv: window.__v2ExtractList(gsGvRes).slice(0, 300),
  gadtHt: gaHtRes.data,
  tongQuanTt: window.__v2ExtractList(gaTtRes).slice(0, 200),
  dsGvTbm: window.__v2ExtractList(dsGvTbmRes).slice(0, 200),
  lbgUyQuyenTo: window.__v2ExtractList(lbgToRes).slice(0, 200),
  pheDuyetScn: window.__v2ExtractList(scnRes).slice(0, 200),
  pcgd: window.__v2ExtractList(pcgdRes).slice(0, 300),
  tt25: tt25Res.data,
  ketChuyen: kcRes.data,
};
''',
      args: {'hocKy': resolvedHocKy, 'capHoc': resolvedCapHoc, 'tuTuan': tuTuan ?? 0, 'denTuan': denTuan ?? 0, 'force': force},
    );
  }

  /// BGH/Tổ CM: Phê duyệt nhanh (Sổ chủ nhiệm / Đổi tên HS / Giáo án / KHCN)
  static Future<Map<String, dynamic>> approveBghRecord(
    InAppWebViewController? controller, {
    required String type, // 'scn' | 'doi_ten' | 'gadt' | 'khcn'
    required String id,
    String note = 'Đã phê duyệt',
  }) {
    return _runJs(
      controller,
      r'''
let callName = 'edu.emis.saveTrangthaiscn';
const payload = { id, ghi_chu: note, y_kien: note, trang_thai: 1, status: 1 };
if (type === 'doi_ten') callName = 'edu.doi_ten_hoc_sinh.saveTrangthaiDoitenHs';
else if (type === 'gadt') callName = 'edu.gadt.doReview';
else if (type === 'khcn') callName = 'edu.khcn.doReview';
const res = await window.__v2Call(callName, payload, 'POST', 10000, { mutation: true });
return { ok: res.ok, call: callName, status: res.status, data: res.data, error: res.error || '' };
''',
      args: {'type': type, 'id': id, 'note': note},
    );
  }

  /// BGH/Admin trường: Công tắc Khóa / Mở sổ điểm, điểm danh, hạnh kiểm
  static Future<Map<String, dynamic>> toggleSchoolLock(
    InAppWebViewController? controller, {
    required String target, // 'so_diem' | 'diem_danh' | 'hanh_kiem'
    required bool lock,
    int? hocKy,
  }) {
    final resolvedHocKy = hocKy ?? AppSharedDataStore.instance.hocKy;
    return _runJs(
      controller,
      r'''
let callName = lock ? 'edu.khoa_so_diem.lock' : 'edu.khoa_so_diem.unLock';
const payload = { hoc_ky: hocKy, khoa: lock ? 1 : 0, is_lock: lock ? 1 : 0 };
if (target === 'diem_danh') {
  callName = 'edu.so_diem_danh.khoaSoDiemDanhTheoNgay';
  payload.ngay = new Date().toISOString().slice(0, 10);
} else if (target === 'hanh_kiem') {
  callName = 'edu.khoa_so_hanh_kiem.saveKhoa';
}
const res = await window.__v2Call(callName, payload, 'POST', 10000, { mutation: true });
return { ok: res.ok, call: callName, status: res.status, data: res.data, error: res.error || '' };
''',
      args: {'target': target, 'lock': lock, 'hocKy': resolvedHocKy},
    );
  }

  /// BGH/Admin trường: Tra cứu Nhật ký thao tác hệ thống (100% chỉ-đọc)
  static Future<Map<String, dynamic>> fetchActivityLogs(
    InAppWebViewController? controller, {
    String keyword = '',
    bool force = false,
  }) {
    return _runJs(
      controller,
      r'''
const res = await window.__v2Call('edu.activity_log.searchResult', { keyword, start: 0, limit: 40 }, 'GET', 9000, { force: !!force, ttlMs: 30000 });
if (res.sessionExpired) return { ok: false, sessionExpired: true, error: res.error };
return { ok: res.ok, logs: window.__v2ExtractList(res).slice(0, 40), error: res.error || '' };
''',
      args: {'keyword': keyword, 'force': force},
    );
  }

  /// BGH/Admin trường: Khôi phục học sinh lỡ xóa
  static Future<Map<String, dynamic>> restoreDeletedStudent(
    InAppWebViewController? controller, {
    required String hocSinhId,
  }) {
    return _runJs(
      controller,
      r'''
const res = await window.__v2Call('edu.support.restoreHSDeletedOfSchool', { hoc_sinh_id: hocSinhId, id: hocSinhId }, 'POST', 10000, { mutation: true });
return { ok: res.ok, status: res.status, data: res.data, error: res.error || '' };
''',
      args: {'hocSinhId': hocSinhId},
    );
  }

  /// BGH/Admin trường: Đẩy đồng bộ CSDL ngành (MOET)
  static Future<Map<String, dynamic>> pushMoetSync(
    InAppWebViewController? controller, {
    required String moduleType,
  }) {
    return _runJs(
      controller,
      r'''
const res = await window.__v2Call('app.csdl.service.queue_push_request_to_moet.push', { type: moduleType, module: moduleType }, 'POST', 10000, { mutation: true });
return { ok: res.ok, status: res.status, data: res.data, error: res.error || '' };
''',
      args: {'moduleType': moduleType},
    );
  }

  /// Tự nhận diện Điểm trường (hỗ trợ trường nhiều điểm trường lẻ như vùng cao)
  static Future<Map<String, dynamic>> fetchDiemTruong(
    InAppWebViewController? controller, {
    bool force = false,
  }) {
    return _runJs(
      controller,
      r'''
const res = await window.__v2Call('app.diemtruong.service.schoolconfig.getDiemTruongByTruongId', {}, 'GET', 7000, { force: !!force, ttlMs: 300000 });
if (res.sessionExpired) return { ok: false, sessionExpired: true, error: res.error };
return { ok: res.ok, items: window.__v2ExtractList(res), error: res.error || '' };
''',
      args: {'force': force},
    );
  }

  /// Kích hoạt tải file Excel trực tiếp từ phiên vnEdu (Sổ CN, GAĐT, Lý do nghỉ học)
  static Future<Map<String, dynamic>> triggerVnEduExport(
    InAppWebViewController? controller, {
    required String callName,
    Map<String, dynamic> extraParams = const {},
  }) {
    return _runJs(
      controller,
      r'''
const ctx = window.__v2Context();
const q = new URLSearchParams();
q.set('call', callName);
if (ctx.namHoc) q.set('app_nam_hoc', ctx.namHoc);
if (ctx.truongId) q.set('truong_id', ctx.truongId);
if (extraParams && typeof extraParams === 'object') {
  for (const [k, v] of Object.entries(extraParams)) {
    if (v !== null && v !== undefined && String(v).trim() !== '') {
      q.set(k, String(v));
    }
  }
}
const url = `${ctx.origin}/v5/?${q.toString()}`;
const a = document.createElement('a');
a.href = url;
a.target = '_blank';
a.rel = 'noopener';
document.body.appendChild(a);
a.click();
setTimeout(() => { try { a.remove(); } catch (_) {} }, 1500);
return { ok: true, url };
''',
      args: {'callName': callName, 'extraParams': extraParams},
    );
  }

  /// Học bạ số & Kết chuyển: danh sách ký môn phụ + kiểm tra trạng thái kết chuyển
  static Future<Map<String, dynamic>> fetchHocBaSoStatus(
    InAppWebViewController? controller, {
    required int hocKy,
    required int capHoc,
    String lopId = '',
    bool force = false,
  }) {
    return _runJs(
      controller,
      r'''
const baseParams = { hoc_ky: hocKy, cap_hoc: capHoc };
if (lopId) baseParams.lop_id = lopId;
const kcPromise = window.__v2Call('app.kyso.serv.file.checkKetChuyen', baseParams, 'GET', 9000, { force: !!force, ttlMs: 45000 });
const pageLimit = 500;
const allMonPhu = [];
const seenIds = new Set();
let monPhuOk = false;
let partialError = false;
let monPhuErr = '';
try {
  for (let pg = 1; pg <= 6; pg++) {
    const p = Object.assign({}, baseParams, { page: pg, start: (pg - 1) * pageLimit, limit: pageLimit });
    const r = await window.__v2Call('app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachKyMonPhu', p, 'GET', 10000, { force: !!force, ttlMs: 45000 });
    if (r.sessionExpired || r.errorCode === 'SESSION_EXPIRED') {
      return { ok: false, sessionExpired: true, errorCode: 'SESSION_EXPIRED', noCache: true, error: r.error || 'Phiên đăng nhập vnEdu đã hết hạn.' };
    }
    if (!r.ok) {
      if (pg === 1) {
        monPhuErr = r.error || '[danhSachKyMonPhu] Không tải được danh sách ký môn phụ.';
      } else {
        partialError = true;
        monPhuErr = `[app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachKyMonPhu] Lỗi tải trang ${pg}: ${r.error || 'Mất kết nối mạng'}`;
      }
      break;
    }
    monPhuOk = true;
    const rows = window.__v2ExtractList(r);
    if (!rows.length) break;
    for (const row of rows) {
      const rid = row && typeof row === 'object' ? String(row.id || row.file_id || row.hoc_sinh_id || JSON.stringify(row)) : String(row);
      if (!seenIds.has(rid)) {
        seenIds.add(rid);
        allMonPhu.push(row);
      }
    }
    const total = Number((r.data && (r.data.total || r.data.totalCount || r.data.count)) || 0);
    if (rows.length < pageLimit || (total > 0 && allMonPhu.length >= total)) break;
  }
} finally {
  // Đảm bảo vòng lặp phân trang luôn kết thúc sạch
}
const kcRes = await kcPromise;
if (kcRes.sessionExpired || kcRes.errorCode === 'SESSION_EXPIRED') {
  return { ok: false, sessionExpired: true, errorCode: 'SESSION_EXPIRED', noCache: true, error: kcRes.error };
}
return {
  ok: monPhuOk || kcRes.ok,
  monPhu: allMonPhu,
  ketChuyen: kcRes.data || null,
  partialError,
  noCache: partialError,
  error: partialError ? monPhuErr : ((!monPhuOk && !kcRes.ok) ? (monPhuErr || kcRes.error || '') : ''),
};
''',
      args: {'hocKy': hocKy, 'capHoc': capHoc, 'lopId': lopId, 'force': force},
    );
  }

  /// Kiểm tra chứng thư số & bản quyền ký số SmartCA / VNPT trước khi ký hàng loạt
  static Future<Map<String, dynamic>> checkKySoCredentials(
    InAppWebViewController? controller, {
    bool force = false,
  }) {
    return _runJs(
      controller,
      r'''
const [credRes, licRes] = await Promise.all([
  window.__v2Call('app.kyso.serv.base.checkCredentials', {}, 'GET', 8000, { force: !!force, ttlMs: 60000 }),
  window.__v2Call('app.kyso.serv.vnptplugin.getLicense', {}, 'GET', 8000, { force: !!force, ttlMs: 60000 }),
]);
return {
  ok: credRes.ok || licRes.ok,
  credentials: credRes.data || null,
  license: licRes.data || null,
  error: (!credRes.ok && !licRes.ok) ? (credRes.error || licRes.error || '') : '',
};
''',
      args: {'force': force},
    );
  }

  /// Mở trực tiếp trình xem file PDF/Office đã ký trong phiên vnEdu
  static Future<Map<String, dynamic>> openSignedFileViewer(
    InAppWebViewController? controller, {
    required String fileId,
    bool isHocBa = false,
  }) {
    final callName = isHocBa ? 'app.kyso.hocba.js.view_file' : 'app.kyso.js.view_file';
    return triggerVnEduExport(
      controller,
      callName: callName,
      extraParams: {'id': fileId, 'file_id': fileId},
    );
  }

  /// Tổ trưởng CM / BGH: Duyệt nhanh Giáo án (GAĐT) hoặc Kế hoạch cá nhân (KHCN)
  static Future<Map<String, dynamic>> reviewGadtOrKhcn(
    InAppWebViewController? controller, {
    required String kind, // 'gadt' | 'khcn'
    required String id,
    required bool approve,
    String comment = '',
  }) {
    return _runJs(
      controller,
      r'''
const callName = kind === 'khcn' ? 'edu.khcn.doReview' : 'edu.gadt.doReview';
const payload = {
  id: id,
  status: approve ? 1 : 2,
  trang_thai: approve ? 1 : 2,
  nhan_xet: comment || '',
  y_kien: comment || '',
};
const res = await window.__v2Call(callName, payload, 'POST', 10000, { mutation: true });
return { ok: res.ok, call: callName, status: res.status, data: res.data, error: res.error || '' };
''',
      args: {'kind': kind, 'id': id, 'approve': approve, 'comment': comment},
    );
  }

  /// BGH: Ghi nhanh ý kiến nhận xét Lịch báo giảng (LBG)
  static Future<Map<String, dynamic>> saveLbgBghComment(
    InAppWebViewController? controller, {
    required String id,
    required String comment,
  }) {
    return _runJs(
      controller,
      r'''
const res = await window.__v2Call('edu.lich_bao_giang.saveYkienBGH', {
  id: id,
  y_kien: comment,
  nhan_xet: comment,
}, 'POST', 10000, { mutation: true });
return { ok: res.ok, status: res.status, data: res.data, error: res.error || '' };
''',
      args: {'id': id, 'comment': comment},
    );
  }

  /// GVCN: Xem log điểm danh thẻ từ / vân tay
  static Future<Map<String, dynamic>> fetchAttendanceCardLogs(
    InAppWebViewController? controller, {
    String lopId = '',
  }) {
    return _runJs(
      controller,
      r'''
const params = {};
if (lopId) params.lop_id = lopId;
const res = await window.__v2Call('app.edu.diem_danh.diem_danh_van_tay.getDiemDanhThe', params, 'GET', 9000, { force: true });
return { ok: res.ok, items: window.__v2ExtractList(res), error: res.error || '' };
''',
      args: {'lopId': lopId},
    );
  }

  /// GVBM / GVCN: Gửi tin nhắn Sổ liên lạc (SLL) thông minh (cả lớp hoặc theo danh sách HS)
  static Future<Map<String, dynamic>> sendSllQuickSms(
    InAppWebViewController? controller, {
    required String scope, // 'gvcn' | 'gvbm'
    required List<String> studentIds,
    required String content,
    String lopId = '',
  }) {
    return _runJs(
      controller,
      r'''
const callName = scope === 'gvbm' ? 'phpviet_truong.sll_gvbm_dot_xuat' : 'phpviet_truong.sll_gvcn_gui_sms';
const payload = {
  lop_id: lopId || '',
  noi_dung: content,
  message: content,
  hoc_sinh_ids: Array.isArray(studentIds) ? studentIds.join(',') : '',
};
const res = await window.__v2Call(callName, payload, 'POST', 10000, { mutation: true });
return { ok: res.ok, call: callName, status: res.status, data: res.data, error: res.error || '' };
''',
      args: {'scope': scope, 'studentIds': studentIds, 'content': content, 'lopId': lopId},
    );
  }

  /// GVBM: Kiểm tra trạng thái khóa từng cột điểm trong Sổ điểm
  static Future<Map<String, dynamic>> fetchGradebookColumnLocks(
    InAppWebViewController? controller, {
    required int hocKy,
    String lopId = '',
  }) {
    return _runJs(
      controller,
      r'''
const params = { hoc_ky: hocKy };
if (lopId) params.lop_id = lopId;
const res = await window.__v2Call('edu.khoa_so_diem.getKhoaTheoCot', params, 'GET', 8000, { force: true });
return { ok: res.ok, items: window.__v2ExtractList(res), data: res.data || null, error: res.error || '' };
''',
      args: {'hocKy': hocKy, 'lopId': lopId},
    );
  }

  /// GVCN: Ghi nhận nhanh Nề nếp / Khen thưởng / Kỷ luật di động
  static Future<Map<String, dynamic>> saveQuickDisciplineOrAward(
    InAppWebViewController? controller, {
    required String kind, // 'ne_nep' | 'khen_thuong' | 'ky_luat'
    required String lopId,
    required String hocSinhId,
    required String content,
    int? diem,
  }) {
    return _runJs(
      controller,
      r'''
let callName = 'edu.ne_nep.save';
if (kind === 'khen_thuong') callName = 'edu.khen_thuong.save';
else if (kind === 'ky_luat') callName = 'edu.ky_luat.save';
const payload = {
  lop_id: lopId || '',
  hoc_sinh_id: hocSinhId || '',
  noi_dung: content,
  ly_do: content,
  ngay: new Date().toISOString().slice(0, 10),
};
if (diem !== null && diem !== undefined) payload.diem = diem;
const res = await window.__v2Call(callName, payload, 'POST', 10000, { mutation: true });
return { ok: res.ok, call: callName, status: res.status, data: res.data, error: res.error || '' };
''',
      args: {
        'kind': kind,
        'lopId': lopId,
        'hocSinhId': hocSinhId,
        'content': content,
        'diem': diem,
      },
    );
  }

  /// GVCN / BGH: Xuất gói Báo ăn Bán trú (ZIP) từ vnEdu
  static Future<Map<String, dynamic>> exportBanTruPackage(
    InAppWebViewController? controller, {
    String thang = '',
  }) {
    return triggerVnEduExport(
      controller,
      callName: 'app.edu.backup.xuat_bao_an.download',
      extraParams: thang.isNotEmpty ? {'thang': thang} : const {},
    );
  }

  /// BGH: Tải dữ liệu Thống kê giáo dục toàn diện (Học sinh mọi trạng thái, Chế độ, Bán trú, Khu vực, TT25, PCGD)
  static Future<Map<String, dynamic>> fetchBghEducationStatistics(
    InAppWebViewController? controller, {
    int? hocKy,
    int? capHoc,
    bool force = false,
  }) {
    final resolvedHocKy = hocKy ?? AppSharedDataStore.instance.hocKy;
    final resolvedCapHoc = capHoc ?? AppSharedDataStore.instance.capHoc;
    return _runJs(
      controller,
      r'''
const ctx = window.__v2Context();
const ch = capHoc || 2;
const opts = { force: !!force, ttlMs: 120000 };
const [hsRes, btRes, kvRes, tt25Res, tkDiemRes, pcgdRes] = await window.__v2Pool([
  () => window.__v2Call('edu.hoc_sinh.search', { cap_hoc: ch, hoc_ky: hocKy, trang_thai: -1, start: 0, limit: 2000 }, 'GET', 11000, opts),
  () => window.__v2Call('edu.hoc_sinh.getListHocBanTru', { cap_hoc: ch, hoc_ky: hocKy, start: 0, limit: 1500 }, 'GET', 8000, opts),
  () => window.__v2Call('edu.hoc_sinh.getListKhuVuc', {}, 'GET', 6000, opts),
  () => window.__v2Call('app.csdl.service.thongke.thongke_tt25_so_lieu', { cap_hoc: ch, hoc_ky: hocKy }, 'GET', 8000, opts),
  () => window.__v2Call('edu.so_diem_report.getTkTinhHinhNhapDiem', { hoc_ky: hocKy, cap_hoc: ch, start: 0, limit: 200 }, 'GET', 8000, opts),
  () => window.__v2Call('edu.pcgd.getList', { cap_hoc: ch, start: 0, limit: 300 }, 'GET', 8000, opts),
], 3);
const expired = [hsRes, btRes, tt25Res, tkDiemRes, pcgdRes].find(r => r && r.sessionExpired);
if (expired) {
  return { ok: false, sessionExpired: true, error: 'Phiên đăng nhập vnEdu đã hết hạn.' };
}
const students = window.__v2ExtractList(hsRes);
const banTru = window.__v2ExtractList(btRes);
const khuVuc = window.__v2ExtractList(kvRes);
const tkDiem = window.__v2ExtractList(tkDiemRes);
const pcgd = window.__v2ExtractList(pcgdRes);
return {
  ok: true,
  context: ctx,
  students: students.slice(0, 2000),
  banTru: banTru.slice(0, 1500),
  khuVuc: khuVuc.slice(0, 100),
  tt25: tt25Res.data || null,
  tkDiem: tkDiem.slice(0, 200),
  pcgd: pcgd.slice(0, 300),
  totalStudents: students.length,
};
''',
      args: {'hocKy': resolvedHocKy, 'capHoc': resolvedCapHoc, 'force': force},
    );
  }

  /// BGH (Bản B): Tải dữ liệu Kết chuyển & Nhận xét / Ký số toàn trường theo cấp học
  /// Gồm: Danh sách lớp (khối/GVCN), GV LBG + Tuần học + Tổ bộ môn, trạng thái kiểm tra kết chuyển,
  /// danh sách tệp ký số, danh sách ký môn phụ Học bạ số và trạng thái chứng thư SmartCA.
  static Future<Map<String, dynamic>> fetchBghBatchTransferData(
    InAppWebViewController? controller, {
    int? hocKy,
    int? capHoc,
    int? tuan,
    bool force = false,
  }) {
    final resolvedHocKy = hocKy ?? AppSharedDataStore.instance.hocKy;
    final resolvedCapHoc = capHoc ?? AppSharedDataStore.instance.capHoc;
    return _runJs(
      controller,
      r'''
const ctx = window.__v2Context();
const ch = capHoc || 2;
const opts = { force: !!force, ttlMs: 90000 };
const lbgParams = { cap_hoc: ch, hoc_ky: hocKy, start: 0, limit: 300 };
if (tuan && tuan > 0) {
  lbgParams.tuan = tuan;
  lbgParams.tuan_hoc = tuan;
}
const [
  lopRes,
  pcgdRes,
  gvLbgRes,
  tuanRes,
  uyQuyenBghRes,
  toBmRes,
  kcRes,
  fileKySoRes,
  monPhuRes,
  credRes,
] = await window.__v2Pool([
  () => window.__v2Call('edu.lop_hoc.getList', { cap_hoc: ch, start: 0, limit: 250 }, 'GET', 8000, opts),
  () => window.__v2Call('edu.pcgd.getList', { cap_hoc: ch, start: 0, limit: 400 }, 'GET', 8000, opts),
  () => window.__v2Call('edu.lich_bao_giang.getGiaoVien', lbgParams, 'GET', 8000, opts),
  () => window.__v2Call('edu.lich_bao_giang.getTuanHoc', { cap_hoc: ch, hoc_ky: hocKy }, 'GET', 6000, opts),
  () => window.__v2Call('edu.lich_bao_giang.getListGiaoVienUyQuyenBGH', { cap_hoc: ch, start: 0, limit: 300 }, 'GET', 7000, opts),
  () => window.__v2Call('edu.giao_vien.listToBoMonByTruong', { cap_hoc: ch }, 'GET', 6000, opts),
  () => window.__v2Call('app.kyso.serv.file.checkKetChuyen', { hoc_ky: hocKy, cap_hoc: ch }, 'GET', 8000, opts),
  () => window.__v2Call('app.kyso.serv.file.getFileKySo', { hoc_ky: hocKy, cap_hoc: ch, start: 0, limit: 300 }, 'GET', 8000, opts),
  () => window.__v2Call('app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachKyMonPhu', { hoc_ky: hocKy, cap_hoc: ch, start: 0, limit: 300 }, 'GET', 8000, opts),
  () => window.__v2Call('app.kyso.serv.base.checkCredentials', {}, 'GET', 6000, opts),
], 3);
const expired = [lopRes, gvLbgRes, kcRes, fileKySoRes].find(r => r && r.sessionExpired);
if (expired) {
  return { ok: false, sessionExpired: true, error: 'Phiên đăng nhập vnEdu đã hết hạn.' };
}
return {
  ok: true,
  context: ctx,
  capHoc: ch,
  classes: window.__v2ExtractList(lopRes).slice(0, 250),
  pcgd: window.__v2ExtractList(pcgdRes).slice(0, 400),
  lbgTeachers: window.__v2ExtractList(gvLbgRes).slice(0, 300),
  lbgWeeks: window.__v2ExtractList(tuanRes).slice(0, 50),
  lbgUyQuyenBgh: window.__v2ExtractList(uyQuyenBghRes).slice(0, 300),
  toBoMon: window.__v2ExtractList(toBmRes).slice(0, 60),
  ketChuyenRaw: kcRes.data || null,
  ketChuyenList: window.__v2ExtractList(kcRes).slice(0, 250),
  kySoFiles: window.__v2ExtractList(fileKySoRes).slice(0, 300),
  hocBaMonPhu: window.__v2ExtractList(monPhuRes).slice(0, 300),
  credentials: credRes.data || null,
  credentialsOk: !!credRes.ok,
};
''',
      args: {
        'hocKy': resolvedHocKy,
        'capHoc': resolvedCapHoc,
        'tuan': tuan ?? 0,
        'force': force,
      },
    );
  }

  /// BGH (Bản B): Ghi nhận xét & duyệt nhanh Lịch báo giảng (LBG) hàng loạt theo GV và Tuần
  static Future<Map<String, dynamic>> saveBghLbgBatchComment(
    InAppWebViewController? controller, {
    required String gvId,
    String lbgId = '',
    required int tuan,
    required int hocKy,
    required int capHoc,
    required String comment,
  }) {
    return _runJs(
      controller,
      r'''
const payload = {
  id: lbgId || gvId || '',
  gv_id: gvId || '',
  giao_vien_id: gvId || '',
  tuan: tuan || 1,
  tuan_hoc: tuan || 1,
  hoc_ky: hocKy || 1,
  cap_hoc: capHoc || 2,
  y_kien: comment || '',
  nhan_xet: comment || '',
  trang_thai: 1,
};
const res = await window.__v2Call('edu.lich_bao_giang.saveYkienBGH', payload, 'POST', 10000, { mutation: true });
return {
  ok: !!res.ok,
  status: res.status || 0,
  data: res.data || null,
  error: res.error || '',
};
''',
      args: {
        'gvId': gvId,
        'lbgId': lbgId,
        'tuan': tuan,
        'hocKy': hocKy,
        'capHoc': capHoc,
        'comment': comment,
      },
    );
  }

  /// BGH (Bản B): Kiểm tra điều kiện kết chuyển (Dry-run) cho từng lớp (SĐB / Sổ điểm / Học bạ)
  static Future<Map<String, dynamic>> checkClassTransferEligibility(
    InAppWebViewController? controller, {
    required String lopId,
    required int hocKy,
    required int capHoc,
    required String docType, // 'sdb' | 'hoc_ba'
  }) {
    return _runJs(
      controller,
      r'''
const params = {
  lop_id: lopId || '',
  lop_hoc_id: lopId || '',
  hoc_ky: hocKy || 1,
  cap_hoc: capHoc || 2,
  loai_so: docType || 'sdb',
};
const calls = [
  () => window.__v2Call('app.kyso.serv.file.checkKetChuyen', params, 'GET', 9000, { force: true }),
];
if (docType === 'hoc_ba') {
  calls.push(() => window.__v2Call('app.kyso.hocba.serv.ket_chuyen_file.getPcgdByLop', { lop_id: lopId, hoc_ky: hocKy, cap_hoc: capHoc }, 'GET', 9000, { force: true }));
}
const results = await window.__v2Pool(calls, 2);
const kcRes = results[0] || {};
const pcgdRes = results[1] || null;
const raw = kcRes.data || {};
const rawStr = typeof raw === 'string' ? raw : JSON.stringify(raw || {});
const lower = rawStr.toLowerCase();
const hasBlocker =
  !kcRes.ok ||
  raw.success === false ||
  raw.ok === false ||
  raw.status === 0 ||
  lower.includes('chưa đủ') ||
  lower.includes('thiếu') ||
  lower.includes('lỗi') ||
  lower.includes('không hợp lệ') ||
  lower.includes('chưa khóa');
const msg = (raw && typeof raw === 'object')
  ? (raw.message || raw.msg || raw.thong_bao || raw.error || '')
  : (typeof raw === 'string' ? raw : '');
return {
  ok: !!kcRes.ok,
  ready: !!kcRes.ok && !hasBlocker,
  message: String(msg || ''),
  data: raw,
  pcgdCount: pcgdRes ? window.__v2ExtractList(pcgdRes).length : 0,
  error: kcRes.error || '',
};
''',
      args: {
        'lopId': lopId,
        'hocKy': hocKy,
        'capHoc': capHoc,
        'docType': docType,
      },
    );
  }

  /// BGH (Bản B): Ghi nhận xét BGH (nếu có) & Thực thi Kết chuyển hồ sơ cho từng lớp (SĐB / Học bạ)
  static Future<Map<String, dynamic>> executeClassBatchTransfer(
    InAppWebViewController? controller, {
    required String lopId,
    required int hocKy,
    required int capHoc,
    required String docType, // 'sdb' | 'hoc_ba'
    String bghComment = '',
  }) {
    return _runJs(
      controller,
      r'''
let commentOk = true;
let commentError = '';
if (bghComment && bghComment.trim().length > 0 && docType !== 'hoc_ba') {
  const nxRes = await window.__v2Call('edu.sodiem_tonghop_pdf.saveNhanXetBgh', {
    lop_id: lopId || '',
    lop_hoc_id: lopId || '',
    hoc_ky: hocKy || 1,
    cap_hoc: capHoc || 2,
    nhan_xet: bghComment.trim(),
    y_kien: bghComment.trim(),
  }, 'POST', 10000, { mutation: true });
  commentOk = !!nxRes.ok;
  commentError = nxRes.error || '';
}
const payload = {
  lop_id: lopId || '',
  lop_hoc_id: lopId || '',
  hoc_ky: hocKy || 1,
  cap_hoc: capHoc || 2,
  loai_so: docType || 'sdb',
  loai_file: docType === 'hoc_ba' ? 'hoc_ba' : 'so_dau_bai',
  nhan_xet: (bghComment || '').trim(),
  y_kien: (bghComment || '').trim(),
};
const kcRes = await window.__v2Call('app.kyso.serv.file.saveFileKetChuyen', payload, 'POST', 12000, { mutation: true });
return {
  ok: !!kcRes.ok,
  commentOk: commentOk,
  commentError: commentError,
  status: kcRes.status || 0,
  data: kcRes.data || null,
  error: kcRes.error || '',
};
''',
      args: {
        'lopId': lopId,
        'hocKy': hocKy,
        'capHoc': capHoc,
        'docType': docType,
        'bghComment': bghComment,
      },
    );
  }

  /// BGH (Bản C): Tải toàn bộ ma trận Phân công chuyên môn (PCGD), Danh sách lớp,
  /// Danh sách Giáo viên toàn trường & Tổ bộ môn theo cấp học
  static Future<Map<String, dynamic>> fetchBghPcgdMatrix(
    InAppWebViewController? controller, {
    int? hocKy,
    int? capHoc,
    bool force = false,
  }) {
    final resolvedHocKy = hocKy ?? AppSharedDataStore.instance.hocKy;
    final resolvedCapHoc = capHoc ?? AppSharedDataStore.instance.capHoc;
    return _runJs(
      controller,
      r'''
const ctx = window.__v2Context();
const ch = capHoc || 2;
const opts = { force: !!force, ttlMs: 90000 };
const [pcgdRes, lopRes, gvRes, nsRes, toBmRes] = await window.__v2Pool([
  () => window.__v2Call('edu.pcgd.getList', { cap_hoc: ch, hoc_ky: hocKy, start: 0, limit: 1000 }, 'GET', 10000, opts),
  () => window.__v2Call('edu.lop_hoc.getList', { cap_hoc: ch, start: 0, limit: 250 }, 'GET', 8000, opts),
  () => window.__v2Call('edu.giao_vien.getList', { cap_hoc: ch, start: 0, limit: 300 }, 'GET', 8000, opts),
  () => window.__v2Call('app.edu.giao_vien.service.nhan_su.getDanhSach', { truong_id: ctx.truongId || '', start: 0, limit: 300, page: 1 }, 'GET', 8000, opts),
  () => window.__v2Call('edu.giao_vien.listToBoMonByTruong', { cap_hoc: ch }, 'GET', 6000, opts),
], 3);
const expired = [pcgdRes, lopRes, gvRes].find(r => r && r.sessionExpired);
if (expired) {
  return { ok: false, sessionExpired: true, error: 'Phiên đăng nhập vnEdu đã hết hạn.' };
}
const gvPrimary = window.__v2ExtractList(gvRes);
const gvFallback = window.__v2ExtractList(nsRes);
return {
  ok: true,
  context: ctx,
  capHoc: ch,
  pcgd: window.__v2ExtractList(pcgdRes).slice(0, 1000),
  classes: window.__v2ExtractList(lopRes).slice(0, 250),
  teachers: (gvPrimary.length > 0 ? gvPrimary : gvFallback).slice(0, 300),
  teachersExtra: gvPrimary.length > 0 ? gvFallback.slice(0, 300) : [],
  toBoMon: window.__v2ExtractList(toBmRes).slice(0, 80),
};
''',
      args: {'hocKy': resolvedHocKy, 'capHoc': resolvedCapHoc, 'force': force},
    );
  }

  /// BGH (Bản C): Lưu thay đổi phân công chuyên môn cho 1 bản ghi Lớp–Môn (hỗ trợ đổi đơn lẻ & bàn giao hàng loạt)
  static Future<Map<String, dynamic>> savePcgdSingleAssignment(
    InAppWebViewController? controller, {
    required String pcgdId,
    required String lopId,
    required String monId,
    required String newGvId,
    required int hocKy,
    required int capHoc,
    int? soTiet,
  }) {
    return _runJs(
      controller,
      r'''
const payload = {
  id: pcgdId || '',
  pcgd_id: pcgdId || '',
  lop_id: lopId || '',
  lop_hoc_id: lopId || '',
  mon_id: monId || '',
  mon_hoc_id: monId || '',
  gv_id: newGvId || '',
  giao_vien_id: newGvId || '',
  hoc_ky: hocKy || 1,
  cap_hoc: capHoc || 2,
};
if (soTiet && soTiet > 0) {
  payload.so_tiet = soTiet;
  payload.so_tiet_tuan = soTiet;
}
let res = await window.__v2Call('edu.pcgd.save', payload, 'POST', 10000, { mutation: true });
if (!res.ok && (res.status === 404 || res.status === 405)) {
  res = await window.__v2Call('edu.giao_vien.save_pc_giaovien', payload, 'POST', 10000, { mutation: true });
}
return {
  ok: !!res.ok,
  status: res.status || 0,
  data: res.data || null,
  error: res.error || '',
};
''',
      args: {
        'pcgdId': pcgdId,
        'lopId': lopId,
        'monId': monId,
        'newGvId': newGvId,
        'hocKy': hocKy,
        'capHoc': capHoc,
        'soTiet': soTiet ?? 0,
      },
    );
  }

  /// BGH: Đồng bộ đẩy phân công giảng dạy (PCGD) lên vnEdu
  static Future<Map<String, dynamic>> pushPcgdAssignment(
    InAppWebViewController? controller, {
    required Map<String, dynamic> payload,
  }) {
    return _runJs(
      controller,
      r'''
const res = await window.__v2Call('edu.pcgd.save', payload || {}, 'POST', 10000, { mutation: true });
return { ok: res.ok, status: res.status, data: res.data, error: res.error || '' };
''',
      args: {'payload': payload},
    );
  }

  /// Tải dữ liệu sống cho mọi phân hệ vnEdu ngay trong nền (KHÔNG chuyển sang tab WebView):
  /// - Lớp 1: Gọi trực tiếp các API JSON đã xác thực 100% (0ms đụng UI web).
  /// - Lớp 2: Với các phân hệ ExtJS / iframe (Thi lại, Lịch công tác, Công văn, CSVC, Thiết bị, Nghỉ phép...),
  ///   tự động kích hoạt ngầm trên WebView ẩn, đọc trực tiếp ExtJS GridPanel Store hoặc HTML Table
  ///   (kèm đúng tên cột tiếng Việt) trả về giao diện native của app.
  static Future<Map<String, dynamic>> fetchNativeModuleData(
    InAppWebViewController? controller, {
    required String openClass,
    int? hocKy,
    int? capHoc,
    String lopId = '',
    bool force = false,
  }) {
    final resolvedHocKy = hocKy ?? AppSharedDataStore.instance.hocKy;
    final resolvedCapHoc = capHoc ?? AppSharedDataStore.instance.capHoc;
    return _runJs(
      controller,
      r"""
const ctx = window.__v2Context();
const baseP = {
  nam_hoc: ctx.namHoc || '',
  hoc_ky: hocKy || 1,
  cap_hoc: capHoc || 2,
  truong_id: ctx.truongId || '',
  lop_id: lopId || '',
  lop_hoc_id: lopId || '',
  id_lop: lopId || '',
  start: 0,
  limit: 500,
  page: 1,
};

const extractArr = (d) => {
  if (!d) return [];
  if (Array.isArray(d)) return d;
  for (const k of ['data', 'rows', 'items', 'list', 'danh_sach', 'result', 'records']) {
    if (Array.isArray(d[k])) return d[k];
  }
  if (d.data && typeof d.data === 'object') {
    for (const k of ['rows', 'items', 'list', 'records', 'data']) {
      if (Array.isArray(d.data[k])) return d.data[k];
    }
  }
  return [];
};

// Chỉ gọi API JSON đã xác thực 100% — KHÔNG bắt XHR nền/iframe để tránh lẫn dữ liệu danh mục (Khối, Mã bệnh, Cây menu)
const verifiedMap = {
  'app.kyso.hocba.js.hoc_ba_dien_tu': ['app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachKyMonPhu'],
  'app.qlbuaan.main': ['edu.hoc_sinh.getListHocBanTru'],
  'app.yte.main': ['edu.hoc_sinh.getLatestSucKhoe'],
  'app.nenep.main': ['edu.khen_thuong.getLopHocTheoQuyen', 'edu.ky_luat.getLopHocTheoQuyen'],
  'app.sotochuyenmon.main': ['edu.giao_vien.listToBoMonByTruong', 'edu.gadt.dsGiaoVienTbm'],
  'Module.Edu.Teacher.Info': ['vnedu.giaovien.api.getHoSoGV'],
  'module.edu.khcn.Main': ['edu.gadt.tongquanht', 'edu.gadt.tongquantt'],
};

const directCalls = verifiedMap[openClass] || [];
const opts = force ? { force: true } : {};
let anyCallOk = false;

for (const callName of directCalls) {
  try {
    const res = await window.__v2Call(callName, baseP, 'GET', 7000, opts);
    if (res && res.ok) {
      anyCallOk = true;
      if (res.data) {
        const arr = extractArr(res.data);
        if (arr.length > 0) {
          return {
            ok: true,
            items: arr.slice(0, 500),
            summary: { tong: res.data.total || arr.length },
            source: 'API vnEdu trực tiếp',
          };
        }
        if (typeof res.data === 'object' && !Array.isArray(res.data) && callName === 'vnedu.giaovien.api.getHoSoGV') {
          const obj = res.data.data || res.data;
          const rows = Object.entries(obj)
            .filter(([_, v]) => v != null && typeof v !== 'object' && String(v).trim() !== '')
            .map(([k, v]) => ({ ten: k, noi_dung: String(v) }));
          if (rows.length > 0) {
            return { ok: true, items: rows, summary: { tong: rows.length }, source: 'API vnEdu trực tiếp' };
          }
        }
      }
    }
  } catch (_) {}
}

if (anyCallOk) {
  return {
    ok: true,
    items: [],
    summary: { tong: 0 },
    source: 'API vnEdu trực tiếp',
    emptyReason: 'Đã kết nối vnEdu — hiện chưa có bản ghi nào ở lớp/học kỳ này.',
  };
}

return {
  ok: false,
  items: [],
  summary: {},
  source: '',
  error: 'Chưa tải được dữ liệu từ vnEdu. Hãy mở tab vnEdu để kiểm tra đăng nhập rồi thử lại.',
};
""",
      args: {
        'openClass': openClass,
        'hocKy': resolvedHocKy,
        'capHoc': resolvedCapHoc,
        'lopId': lopId,
        'force': force,
      },
    );
  }
}
