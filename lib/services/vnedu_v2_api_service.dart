import 'dart:convert';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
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
if (window.__v2CoreVer !== 6) {
  window.__v2CoreVer = 6;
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
    const namHoc = String(
      window.app_nam_hoc ||
      window.__autoNamHoc ||
      urlParams.get('app_nam_hoc') ||
      (window.Ext && Ext.Ajax && Ext.Ajax.extraParams && Ext.Ajax.extraParams.app_nam_hoc) ||
      new Date().getFullYear()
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
    return { origin, namHoc, myToken, userId, gvId, truongId, capHoc, isAdmin, isAdminPhanHieu, defaultHeaders };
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
        if (/^<!doctype\s+html|^<html/i.test(trimmed) && /login|dang[\s_-]?nhap/i.test(trimmed.slice(0, 1500))) {
          window.__v2ClearRamCache();
          return { ok: false, status: resp.status, call: callName, sessionExpired: true, error: 'Phiên đăng nhập vnEdu đã hết hạn. Hãy mở tab vnEdu để đăng nhập lại.' };
        }
        let parsed = null;
        try { parsed = JSON.parse(trimmed); } catch (_) { parsed = trimmed.slice(0, 600); }
        const logicalFail = parsed && typeof parsed === 'object' && parsed.success === false && !Array.isArray(parsed.data) && !Array.isArray(parsed.aRoot);
        return {
          ok: resp.ok && !logicalFail,
          status: resp.status,
          call: callName,
          data: parsed,
          transient: resp.status >= 500 || resp.status === 429,
          error: logicalFail ? String(parsed.msg || parsed.message || parsed.error || 'Yêu cầu bị từ chối') : '',
        };
      } catch (err) {
        const isAbort = err && err.name === 'AbortError';
        return {
          ok: false,
          call: callName,
          transient: !isAbort,
          error: isAbort ? `Quá thời gian phản hồi (${callName})` : String(err && err.message ? err.message : err),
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
    if (!resp || !resp.ok || !resp.data) return [];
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

  static Future<Map<String, dynamic>> _runJs(
    InAppWebViewController? controller,
    String bodyJs, {
    Map<String, dynamic> args = const {},
  }) async {
    if (controller == null) {
      return {
        'ok': false,
        'error': 'WebView vnEdu chưa sẵn sàng. Hãy mở tab vnEdu và đăng nhập trước.',
      };
    }
    try {
      final url = (await controller.getUrl())?.toString() ?? '';
      if (!url.toLowerCase().contains('vnedu.vn')) {
        return {
          'ok': false,
          'error': 'Bạn chưa đăng nhập vào hệ thống vnEdu. Hãy mở tab vnEdu trước.',
        };
      }
      // Nạp lõi 1 lần mỗi phiên trang WebView; các lần gọi sau chỉ chạy đoạn bodyJs siêu nhẹ
      final coreReady = await controller.evaluateJavascript(
        source: 'window.__v2CoreVer === 6',
      );
      if (coreReady != true && coreReady?.toString() != 'true') {
        await controller.evaluateJavascript(source: _coreBootstrapJs);
      }
      final res = await controller.callAsyncJavaScript(
        functionBody: bodyJs,
        arguments: args,
      );
      if (res == null) {
        return {'ok': false, 'error': 'Không nhận được phản hồi từ trang vnEdu.'};
      }
      if (res.error != null && res.error!.isNotEmpty) {
        return {'ok': false, 'error': res.error};
      }
      final val = res.value;
      if (val is Map) {
        return Map<String, dynamic>.from(jsonDecode(jsonEncode(val)) as Map);
      }
      if (val is String && val.trim().startsWith('{')) {
        return Map<String, dynamic>.from(jsonDecode(val) as Map);
      }
      return {'ok': true, 'data': val};
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
  }

  /// Xóa bộ nhớ đệm RAM (khi đổi tài khoản hoặc đăng xuất)
  static Future<void> clearRamCache(InAppWebViewController? controller) async {
    try {
      await controller?.evaluateJavascript(
        source: 'window.__v2ClearRamCache && window.__v2ClearRamCache();',
      );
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

return {
  ok: true, namHoc: ctx.namHoc, userId: ctx.userId, gvId, truongId: ctx.truongId,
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
const hsRes = await window.__v2Call('vnedu.giaovien.api.getHoSoGV', { gv_id: gvId, user_id: ctx.userId }, 'GET', 9000, { force: !!force, ttlMs: 120000 });
if (hsRes.sessionExpired) return { ok: false, sessionExpired: true, error: hsRes.error };
let profileObj = {};
const rawD = hsRes && hsRes.data;
if (rawD && typeof rawD === 'object') {
  if (Array.isArray(rawD.aRoot) && rawD.aRoot[0] && typeof rawD.aRoot[0] === 'object') {
    profileObj = rawD.aRoot[0];
  } else if (rawD.data && typeof rawD.data === 'object' && !Array.isArray(rawD.data)) {
    profileObj = rawD.data;
  } else if (Array.isArray(rawD.data) && rawD.data[0] && typeof rawD.data[0] === 'object') {
    profileObj = rawD.data[0];
  } else if (Array.isArray(rawD) && rawD[0] && typeof rawD[0] === 'object') {
    profileObj = rawD[0];
  } else {
    profileObj = rawD;
  }
}
return {
  ok: hsRes.ok,
  hoSoGv: profileObj,
  error: hsRes.error || '',
};
''',
      args: {'force': force},
    );
  }

  /// GVBM: Cảnh báo thiếu điểm, Lớp/Môn dạy, Học bạ môn phụ & Quyền KHCN (pool 4 luồng + RAM cache)
  static Future<Map<String, dynamic>> fetchGvbmGradeAudit(
    InAppWebViewController? controller, {
    int hocKy = 1,
    int? capHoc,
    bool force = false,
  }) {
    return _runJs(
      controller,
      r'''
const ctx = window.__v2Context();
const gvId = await window.__v2EnsureGvId(ctx);
const opts = { force: !!force, ttlMs: 60000 };
const ch = String(capHoc || ctx.capHoc || '2');
const [lopMonRes, thieuHsRes, gsGvRes, hbMonRes, khcnRoleRes] = await window.__v2Pool([
  () => window.__v2Call('edu.giao_vien.getLopMonDay', { gv_id: gvId, hoc_ky: hocKy, cap_hoc: ch }, 'GET', 7000, opts),
  () => window.__v2Call('edu.so_diem_report.getGSThieuDiemHocSinh', { gv_id: gvId, hoc_ky: hocKy, cap_hoc: ch, start: 0, limit: 100 }, 'GET', 7000, opts),
  () => window.__v2Call('edu.so_diem_report.getGSDiemGV', { gv_id: gvId, hoc_ky: hocKy, cap_hoc: ch, start: 0, limit: 100 }, 'GET', 7000, opts),
  () => window.__v2Call('app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachKyMonPhu', { gv_id: gvId, hoc_ky: hocKy, cap_hoc: ch, start: 0, limit: 100 }, 'GET', 7000, opts),
  () => window.__v2Call('edu.khcn.checkRole', { gv_id: gvId }, 'GET', 5000, opts),
], 4);
const expired = [lopMonRes, thieuHsRes, gsGvRes, hbMonRes, khcnRoleRes].find(r => r && r.sessionExpired);
if (expired) return { ok: false, sessionExpired: true, error: expired.error };
return {
  ok: true,
  hocKy,
  namHoc: ctx.namHoc,
  lopMon: window.__v2ExtractList(lopMonRes).slice(0, 40),
  thieuDiemHs: window.__v2ExtractList(thieuHsRes).slice(0, 60),
  gsDiemGv: window.__v2ExtractList(gsGvRes).slice(0, 40),
  hocBaMonPhu: window.__v2ExtractList(hbMonRes).slice(0, 50),
  khcnRole: khcnRoleRes.data,
};
''',
      args: {'hocKy': hocKy, 'capHoc': capHoc ?? 0, 'force': force},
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
    int hocKy = 1,
    String? selectedLopId,
    bool force = false,
  }) {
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
  const [hsRes, nxRes, ktRes, klRes, btRes, skRes] = await window.__v2Pool([
    () => window.__v2Call('edu.hoc_sinh.getHocSinh', { lop_id: lopId, lop_hoc_id: lopId, hoc_ky: hocKy, limit: 80 }, 'GET', 9000, opts),
    () => window.__v2Call('edu.so_hoc_ba.getNxGvTbm', { lop_id: lopId, lop_hoc_id: lopId, hoc_ky: hocKy }, 'GET', 9000, opts),
    () => window.__v2Call('edu.khen_thuong.getLopHocTheoQuyen', { lop_id: lopId, lop_hoc_id: lopId, hoc_ky: hocKy }, 'GET', 9000, opts),
    () => window.__v2Call('edu.ky_luat.getLopHocTheoQuyen', { lop_id: lopId, lop_hoc_id: lopId, hoc_ky: hocKy }, 'GET', 9000, opts),
    () => window.__v2Call('edu.hoc_sinh.getListHocBanTru', { lop_id: lopId, lop_hoc_id: lopId }, 'GET', 9000, opts),
    () => window.__v2Call('edu.hoc_sinh.getLatestSucKhoe', { lop_id: lopId, lop_hoc_id: lopId }, 'GET', 9000, opts),
  ], 4);
  const expired = [hsRes, nxRes, ktRes, klRes, btRes, skRes].find(r => r && r.sessionExpired);
  if (expired) return { ok: false, sessionExpired: true, error: expired.error };
  students = window.__v2ExtractList(hsRes).slice(0, 80);
  nxGvbm = window.__v2ExtractList(nxRes).slice(0, 80);
  khenThuong = window.__v2ExtractList(ktRes).slice(0, 50);
  kyLuat = window.__v2ExtractList(klRes).slice(0, 50);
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
      args: {'hocKy': hocKy, 'selectedLopId': selectedLopId ?? '', 'force': force},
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
    int hocKy = 1,
    int capHoc = 2,
    int? tuTuan,
    int? denTuan,
    bool force = false,
  }) {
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
  () => window.__v2Call('edu.so_diem_report.getTkTinhHinhNhapDiem', { hoc_ky: hocKy, cap_hoc: ch, cap_hoc_id: ch, start: 0, limit: 100 }, 'GET', 7000, opts),
  () => window.__v2Call('edu.so_diem_report.getGSDiemGV', { hoc_ky: hocKy, cap_hoc: ch, cap_hoc_id: ch, start: 0, limit: 100 }, 'GET', 7000, opts),
  () => window.__v2Call('edu.gadt.tongquanht', { hoc_ky: hocKy, cap_hoc: ch, cap_hoc_id: ch, tu_tuan: fromW, den_tuan: toW }, 'GET', 7000, opts),
  () => window.__v2Call('edu.gadt.tongquantt', { hoc_ky: hocKy, cap_hoc: ch, cap_hoc_id: ch, tu_tuan: fromW, den_tuan: toW, gv_id: gvId }, 'GET', 7000, opts),
  () => window.__v2Call('edu.gadt.dsGiaoVienTbm', { hoc_ky: hocKy, cap_hoc: ch, gv_id: gvId, start: 0, limit: 100 }, 'GET', 7000, opts),
  () => window.__v2Call('edu.lich_bao_giang.getListGvUyQuyenByTo', { gv_id: gvId, cap_hoc: ch }, 'GET', 7000, opts),
  () => window.__v2Call('edu.emis.getPheDuyetSochunhiem', { hoc_ky: hocKy, cap_hoc: ch, start: 0, limit: 60 }, 'GET', 7000, opts),
  () => window.__v2Call('edu.pcgd.getList', { cap_hoc: ch, start: 0, limit: 60 }, 'GET', 7000, opts),
  () => window.__v2Call('app.csdl.service.thongke.thongke_tt25_so_lieu', { cap_hoc: ch }, 'GET', 7000, opts),
  () => window.__v2Call('app.kyso.serv.file.checkKetChuyen', { hoc_ky: hocKy, cap_hoc: ch }, 'GET', 7000, opts),
], 4);
const expired = [tkDiemRes, gsGvRes, gaHtRes, gaTtRes, dsGvTbmRes, lbgToRes, scnRes, pcgdRes, tt25Res, kcRes].find(r => r && r.sessionExpired);
if (expired) return { ok: false, sessionExpired: true, error: expired.error };
return {
  ok: true, hocKy,
  tkNhapDiem: window.__v2ExtractList(tkDiemRes).slice(0, 60),
  gsDiemGv: window.__v2ExtractList(gsGvRes).slice(0, 60),
  gadtHt: gaHtRes.data,
  tongQuanTt: window.__v2ExtractList(gaTtRes).slice(0, 50),
  dsGvTbm: window.__v2ExtractList(dsGvTbmRes).slice(0, 50),
  lbgUyQuyenTo: window.__v2ExtractList(lbgToRes).slice(0, 40),
  pheDuyetScn: window.__v2ExtractList(scnRes).slice(0, 40),
  pcgd: window.__v2ExtractList(pcgdRes).slice(0, 50),
  tt25: tt25Res.data,
  ketChuyen: kcRes.data,
};
''',
      args: {'hocKy': hocKy, 'capHoc': capHoc, 'tuTuan': tuTuan ?? 0, 'denTuan': denTuan ?? 0, 'force': force},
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
    int hocKy = 1,
  }) {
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
      args: {'target': target, 'lock': lock, 'hocKy': hocKy},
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
const params = { hoc_ky: hocKy, cap_hoc: capHoc };
if (lopId) params.lop_id = lopId;
const [monPhuRes, kcRes] = await Promise.all([
  window.__v2Call('app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachKyMonPhu', params, 'GET', 9000, { force: !!force, ttlMs: 45000 }),
  window.__v2Call('app.kyso.serv.file.checkKetChuyen', params, 'GET', 9000, { force: !!force, ttlMs: 45000 }),
]);
if (monPhuRes.sessionExpired || kcRes.sessionExpired) {
  return { ok: false, sessionExpired: true, error: monPhuRes.error || kcRes.error };
}
return {
  ok: monPhuRes.ok || kcRes.ok,
  monPhu: window.__v2ExtractList(monPhuRes),
  ketChuyen: kcRes.data || null,
  error: (!monPhuRes.ok && !kcRes.ok) ? (monPhuRes.error || kcRes.error || '') : '',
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
    int hocKy = 1,
    int capHoc = 2,
    String lopId = '',
    bool force = false,
  }) {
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
  id_lop: lopId || '',
  start: 0,
  limit: 100,
  page: 1,
};

const stripHtml = (s) => String(s == null ? '' : s)
  .replace(/<br\s*\/?>/gi, ' ')
  .replace(/<[^>]+>/g, ' ')
  .replace(/&nbsp;/gi, ' ')
  .replace(/\s+/g, ' ')
  .trim();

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

// ── LỚP 1: API JSON ĐÃ XÁC THỰC 100% ──
const verifiedMap = {
  'app.kyso.hocba.js.hoc_ba_dien_tu': ['app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachKyMonPhu'],
  'app.kyso.hocba.js.dashboard_sodiemtonghop': ['app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachKyMonPhu'],
  'app.kyso.hocba.js.ket_chuyen_hoc_ba': ['app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachKyMonPhu'],
  'app.kyso.hocba.js.so_hoa_hoc_ba': ['app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachKyMonPhu'],
  'app.kyso.hocba.js.dashboard_gcntn': ['app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachKyMonPhu'],
  'app.qlbuaan.main': ['edu.hoc_sinh.getListHocBanTru'],
  'app.yte.main': ['edu.hoc_sinh.getLatestSucKhoe'],
  'app.nenep.main': ['edu.khen_thuong.getLopHocTheoQuyen', 'edu.ky_luat.getLopHocTheoQuyen'],
  'app.sotochuyenmon.main': ['edu.giao_vien.listToBoMonByTruong', 'edu.gadt.dsGiaoVienTbm'],
  'MyDesktop.Edu.cau_hinh_cot_diem.Cau_hinh_cot_diem': ['edu.khoa_so_diem.getKhoaTheoCot'],
  'Module.Edu.Teacher.Info': ['vnedu.giaovien.api.getHoSoGV'],
  'module.edu.khcn.Main': ['edu.gadt.tongquanht', 'edu.gadt.tongquantt'],
  'MyDesktop.Edu.Copy_Lop.Copy_Lop': ['edu.pcgd.getList'],
};

const directCalls = verifiedMap[openClass] || [];
const opts = force ? { force: true } : {};

for (const callName of directCalls) {
  try {
    const res = await window.__v2Call(callName, baseP, 'GET', 7000, opts);
    if (res && res.ok && res.data) {
      const arr = extractArr(res.data);
      if (arr.length > 0) {
        return {
          ok: true,
          items: arr.slice(0, 120),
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
  } catch (_) {}
}

// ── LỚP 2: BẮT XHR/FETCH + KÍCH HOẠT NGẦM EXTJS (menuitem / Ext.require) + HIDDEN IFRAME CHO app.* ──
const readGridFromContainer = (rootWin, extRef) => {
  const allRows = [];
  let foundGrid = false;
  let anyLoading = false;

  const extractFromExtGrids = (grids) => {
    for (const g of (grids || [])) {
      if (!g) continue;
      foundGrid = true;
      const store = g.getStore ? g.getStore() : g.store;
      if (store && typeof store.isLoading === 'function' && store.isLoading()) {
        anyLoading = true;
      }
      const cols = [];
      const rawCols = (g.columnManager && g.columnManager.getColumns)
        ? g.columnManager.getColumns()
        : (g.columns || []);
      for (const c of rawCols) {
        if (!c || c.hidden) continue;
        const di = String(c.dataIndex || '').trim();
        const tx = stripHtml(c.text || c.header || di);
        if (di && tx) cols.push({ di, tx });
      }
      const recs = (store && typeof store.getRange === 'function')
        ? store.getRange(0, 119)
        : [];
      for (const r of recs) {
        const raw = r && r.data ? r.data : {};
        const item = {};
        if (cols.length > 0) {
          for (const c of cols) {
            const val = raw[c.di];
            if (val != null && typeof val !== 'object') {
              const sv = stripHtml(val);
              if (sv) item[c.tx] = sv;
            }
          }
        }
        if (Object.keys(item).length === 0) {
          for (const [k, v] of Object.entries(raw)) {
            if (v != null && typeof v !== 'object' && !k.endsWith('_id')) {
              const sv = stripHtml(v);
              if (sv) item[k] = sv;
            }
          }
        }
        if (Object.keys(item).length > 0) allRows.push(item);
      }
    }
  };

  const extractFromDocTables = (doc) => {
    if (!doc) return;
    const tables = doc.querySelectorAll('table');
    for (const tb of tables) {
      const ths = Array.from(tb.querySelectorAll('thead th, tr:first-child th')).map(th => stripHtml(th.textContent));
      const trs = Array.from(tb.querySelectorAll('tbody tr, tr')).filter(tr => tr.querySelectorAll('td').length >= 2);
      for (const tr of trs.slice(0, 120)) {
        const tds = Array.from(tr.querySelectorAll('td')).map(td => stripHtml(td.textContent));
        if (tds.length === 0 || tds.every(x => !x)) continue;
        const obj = {};
        for (let j = 0; j < tds.length; j++) {
          const key = (ths[j] && ths[j].length > 0) ? ths[j] : ('Cột ' + (j + 1));
          if (tds[j]) obj[key] = tds[j];
        }
        if (Object.keys(obj).length > 0) allRows.push(obj);
      }
      if (allRows.length > 0) { foundGrid = true; break; }
    }
  };

  try {
    if (rootWin && typeof rootWin.query === 'function') {
      extractFromExtGrids(rootWin.query('gridpanel'));
    } else if (extRef && extRef.ComponentQuery && typeof extRef.ComponentQuery.query === 'function') {
      extractFromExtGrids(extRef.ComponentQuery.query('gridpanel'));
    }
    if (allRows.length === 0 && rootWin && rootWin.el && rootWin.el.dom) {
      const iframes = rootWin.el.dom.querySelectorAll('iframe');
      for (const ifr of iframes) {
        try {
          const iWin = ifr.contentWindow;
          const iDoc = ifr.contentDocument || (iWin && iWin.document);
          if (iWin && iWin.Ext && iWin.Ext.ComponentQuery) {
            extractFromExtGrids(iWin.Ext.ComponentQuery.query('gridpanel'));
          }
          if (allRows.length === 0 && iDoc) {
            extractFromDocTables(iDoc);
          }
        } catch (_) {}
      }
    }
  } catch (_) {}
  return { foundGrid, anyLoading, rows: allRows };
};

// Bộ nghe XHR/Fetch tạm thời để bắt dữ liệu JSON thật do chính phân hệ vnEdu tự gọi
const capturedRows = [];
const installSniffer = (targetWin) => {
  if (!targetWin || targetWin.__dntSniffInstalled) return () => {};
  targetWin.__dntSniffInstalled = true;
  const origOpen = targetWin.XMLHttpRequest && targetWin.XMLHttpRequest.prototype.open;
  const origSend = targetWin.XMLHttpRequest && targetWin.XMLHttpRequest.prototype.send;
  const origFetch = targetWin.fetch;
  const ingestText = (txt) => {
    try {
      if (!txt || txt.length < 4) return;
      const t = txt.trim();
      if (t[0] !== '{' && t[0] !== '[') return;
      const j = JSON.parse(t);
      const arr = extractArr(j);
      if (arr.length > 0 && typeof arr[0] === 'object' && arr[0] !== null) {
        // Loại bỏ triệt để node cây menu ExtJS (leaf/expanded/class_name/children) để không hiện dữ liệu rác
        const first = arr[0];
        const keys = Object.keys(first);
        const isTreeMenuNode = ('leaf' in first) || ('expanded' in first) || ('class_name' in first) || ('cls' in first && 'text' in first);
        if (!isTreeMenuNode && keys.length >= 2) {
          capturedRows.push(...arr.slice(0, 120));
        }
      }
    } catch (_) {}
  };
  if (origOpen && origSend) {
    targetWin.XMLHttpRequest.prototype.open = function(...a) {
      return origOpen.apply(this, a);
    };
    targetWin.XMLHttpRequest.prototype.send = function(...a) {
      try {
        this.addEventListener('load', () => {
          try { ingestText(this.responseText); } catch (_) {}
        });
      } catch (_) {}
      return origSend.apply(this, a);
    };
  }
  if (typeof origFetch === 'function') {
    targetWin.fetch = async function(...a) {
      const resp = await origFetch.apply(this, a);
      try {
        const clone = resp.clone();
        clone.text().then(ingestText).catch(() => {});
      } catch (_) {}
      return resp;
    };
  }
  return () => {
    try {
      if (origOpen && origSend) {
        targetWin.XMLHttpRequest.prototype.open = origOpen;
        targetWin.XMLHttpRequest.prototype.send = origSend;
      }
      if (origFetch) targetWin.fetch = origFetch;
      delete targetWin.__dntSniffInstalled;
    } catch (_) {}
  };
};

let cleanupMainSniffer = () => {};
let cleanupIframeSniffer = () => {};
let hiddenIframe = null;
let openedExtWin = null;

try {
  cleanupMainSniffer = installSniffer(window);

  // Ghi nhận các gridpanel đã có sẵn trước khi mở để phân biệt grid mới
  const prevWinIds = new Set();
  if (window.Ext && window.Ext.WindowManager && typeof window.Ext.WindowManager.each === 'function') {
    window.Ext.WindowManager.each((w) => { if (w && w.id) prevWinIds.add(w.id); });
  }

  let triggered = false;
  // Cách 2A: Tìm menuitem trong ExtJS
  if (window.Ext && window.Ext.ComponentQuery && typeof window.Ext.ComponentQuery.query === 'function') {
    const items = window.Ext.ComponentQuery.query('menuitem') || [];
    for (const it of items) {
      const oc = String(it.open_class || (it.initialConfig && it.initialConfig.open_class) || '').trim();
      if (oc === openClass) {
        if (typeof it.handler === 'function') {
          it.handler.call(it.scope || it, it);
          triggered = true;
          break;
        }
        if (typeof it.fireEvent === 'function') {
          it.fireEvent('click', it);
          triggered = true;
          break;
        }
      }
    }
  }

  // Cách 2B: Nếu chưa có menuitem, dùng Ext.require / myDesktopApp.getModule / Ext.create (giống openVnEduModule)
  if (!triggered && window.Ext && !openClass.startsWith('app.')) {
    const tryInst = () => {
      try {
        const appRef = window.myDesktopApp || (window.MyDesktop && window.MyDesktop.app) || null;
        if (appRef && typeof appRef.getModule === 'function') {
          const mod = appRef.getModule(openClass);
          if (mod && typeof mod.createWindow === 'function') {
            const w = mod.createWindow();
            if (w && typeof w.show === 'function') w.show();
            openedExtWin = w;
            return true;
          }
        }
        const inst = window.Ext.create(openClass, appRef ? { app: appRef } : {});
        if (inst) {
          if (typeof inst.createWindow === 'function') {
            const w = inst.createWindow();
            if (w && typeof w.show === 'function') w.show();
            openedExtWin = w;
            return true;
          }
          if (typeof inst.show === 'function') {
            inst.show();
            openedExtWin = inst;
            return true;
          }
        }
      } catch (_) {}
      return false;
    };
    if (window.Ext.ClassManager && window.Ext.ClassManager.get(openClass)) {
      triggered = tryInst();
    } else if (typeof window.Ext.require === 'function') {
      triggered = await new Promise((resolve) => {
        let done = false;
        const fin = (v) => { if (!done) { done = true; resolve(v); } };
        const tm = setTimeout(() => fin(tryInst()), 2800);
        try {
          window.Ext.require(openClass, () => { clearTimeout(tm); fin(tryInst()); });
        } catch (_) { clearTimeout(tm); fin(false); }
      });
    }
  }

  // Cách 2C: Với phân hệ app.* chưa mở qua menuitem, tải ngầm qua hidden off-screen iframe (KHÔNG đổi URL trang chính)
  if (!triggered && openClass.startsWith('app.')) {
    const qs = new URLSearchParams({ call: openClass, app_nam_hoc: ctx.namHoc || '' });
    if (ctx.myToken) qs.set('my_token', ctx.myToken);
    hiddenIframe = document.createElement('iframe');
    hiddenIframe.style.cssText = 'position:fixed;left:-9999px;top:-9999px;width:1024px;height:768px;opacity:0;pointer-events:none;border:0;';
    hiddenIframe.src = `${ctx.origin}/v5/?${qs.toString()}`;
    document.body.appendChild(hiddenIframe);
    triggered = true;
    await new Promise((resolve) => {
      let done = false;
      const fin = () => { if (!done) { done = true; resolve(); } };
      hiddenIframe.onload = () => {
        try {
          if (hiddenIframe.contentWindow) {
            cleanupIframeSniffer = installSniffer(hiddenIframe.contentWindow);
          }
        } catch (_) {}
        fin();
      };
      setTimeout(fin, 2600);
    });
  }

  if (triggered) {
    let lastGridSeen = false;
    for (let attempt = 0; attempt < 11; attempt++) {
      await new Promise(r => setTimeout(r, 380));

      // Ưu tiên 1: Dữ liệu JSON thật bắt được từ XHR/Fetch của chính phân hệ
      if (capturedRows.length > 0) {
        return {
          ok: true,
          items: capturedRows.slice(0, 120),
          summary: { tong: capturedRows.length },
          source: 'vnEdu trực tiếp (API nền)',
        };
      }

      // Ưu tiên 2: Đọc từ hidden iframe (nếu là phân hệ app.*)
      if (hiddenIframe) {
        try {
          const iWin = hiddenIframe.contentWindow;
          const iDoc = hiddenIframe.contentDocument || (iWin && iWin.document);
          const parsed = readGridFromContainer(null, iWin && iWin.Ext);
          if (parsed && parsed.foundGrid) lastGridSeen = true;
          if (parsed && parsed.rows.length > 0) {
            return {
              ok: true,
              items: parsed.rows.slice(0, 120),
              summary: { tong: parsed.rows.length },
              source: 'vnEdu trực tiếp (app)',
            };
          }
          if (iDoc) {
            const tables = iDoc.querySelectorAll('table');
            const tblRows = [];
            for (const tb of tables) {
              const ths = Array.from(tb.querySelectorAll('thead th, tr:first-child th')).map(th => stripHtml(th.textContent));
              const trs = Array.from(tb.querySelectorAll('tbody tr, tr')).filter(tr => tr.querySelectorAll('td').length >= 2);
              for (const tr of trs.slice(0, 100)) {
                const tds = Array.from(tr.querySelectorAll('td')).map(td => stripHtml(td.textContent));
                if (tds.length === 0 || tds.every(x => !x)) continue;
                const obj = {};
                for (let j = 0; j < tds.length; j++) {
                  const key = (ths[j] && ths[j].length > 0) ? ths[j] : ('Cột ' + (j + 1));
                  if (tds[j]) obj[key] = tds[j];
                }
                if (Object.keys(obj).length > 0) tblRows.push(obj);
              }
              if (tblRows.length > 0) break;
            }
            if (tblRows.length > 0) {
              return {
                ok: true,
                items: tblRows.slice(0, 120),
                summary: { tong: tblRows.length },
                source: 'vnEdu trực tiếp (bảng)',
              };
            }
          }
        } catch (_) {}
      }

      // Ưu tiên 3: Đọc từ cửa sổ ExtJS vừa mở trên desktop nền
      if (window.Ext && window.Ext.WindowManager) {
        const activeWin = openedExtWin || window.Ext.WindowManager.getActive();
        const parsed = readGridFromContainer(activeWin, window.Ext);
        if (parsed) {
          if (parsed.foundGrid) lastGridSeen = true;
          if (parsed.rows.length > 0) {
            return {
              ok: true,
              items: parsed.rows.slice(0, 120),
              summary: { tong: parsed.rows.length },
              source: 'vnEdu trực tiếp (ExtJS)',
            };
          }
          if (parsed.foundGrid && !parsed.anyLoading && attempt >= 5) {
            return {
              ok: true,
              items: [],
              summary: { tong: 0 },
              source: 'vnEdu trực tiếp (ExtJS)',
              emptyReason: 'Đã kết nối trực tiếp phân hệ trên vnEdu — hiện có 0 bản ghi trong kỳ này.',
            };
          }
        }
      }
    }
    if (lastGridSeen) {
      return {
        ok: true,
        items: [],
        summary: { tong: 0 },
        source: 'vnEdu trực tiếp',
        emptyReason: 'Đã kết nối trực tiếp phân hệ — hiện chưa có bản ghi nào hiển thị (có thể cần chọn thêm bộ lọc trên biểu mẫu gốc).',
      };
    }
  }
} catch (_) {} finally {
  cleanupIframeSniffer();
  cleanupMainSniffer();
  try { if (hiddenIframe && hiddenIframe.parentNode) hiddenIframe.parentNode.removeChild(hiddenIframe); } catch (_) {}
}

return {
  ok: false,
  items: [],
  summary: {},
  source: '',
  error: 'Phân hệ này cần chọn bộ lọc/tham số trực tiếp trước khi hiển thị dữ liệu. Chạm nút "Mở bản đầy đủ vnEdu" bên dưới để thao tác ngay.',
};
""",
      args: {
        'openClass': openClass,
        'hocKy': hocKy,
        'capHoc': capHoc,
        'lopId': lopId,
        'force': force,
      },
    );
  }
}
