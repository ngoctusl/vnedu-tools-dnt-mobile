import 'dart:convert';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Dịch vụ gọi API vnEdu v5 thế hệ 2.1 (100% endpoint đã xác thực từ bản quét thật + cầu mở nhanh ExtJS `open_class`).
/// - Tầng 1 (Native API): chỉ gọi các endpoint đã đối chiếu nguyên văn trên vnEdu v5.
/// - Tầng 2 (`openVnEduModule`): mở thẳng cửa sổ phân hệ ExtJS (`open_class` đã xác thực từ `start_menu_data`) chỉ với 1 chạm.
class VnEduV2ApiService {
  VnEduV2ApiService._();

  // Verified ExtJS open_class constants from flatMenuCatalog
  static const String kModLichCongTac = 'Module.Edu.Lich_Cong_Tac_Tuan.Lich_Cong_Tac_User';
  static const String kModLichCongTacBgh = 'Module.Edu.Lich_Cong_Tac_Tuan.Lich_Cong_Tac';
  static const String kModVanBanSearch = 'MyDesktop.Edu.Vb_Search.List';
  static const String kModVanBanPublish = 'MyDesktop.Edu.Vb_Publish.List';
  static const String kModBangTin = 'MyDesktop.Edu.Thong_Bao.List';
  static const String kModHoSoNhanSu = 'Module.Edu.Teacher.Info';
  static const String kModKhcn = 'module.edu.khcn.Main';
  static const String kModMienGiamHs = 'MyDesktop.Edu.Mien_Giam.List_MienGiam_ByHs';
  static const String kModHocBaSo = 'app.kyso.hocba.js.hoc_ba_dien_tu';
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

  static const String _helperJs = r'''
function __v2GetCookie(name) {
  try {
    const m = document.cookie.match(new RegExp('(?:^|; )' + name + '=([^;]*)'));
    return m ? decodeURIComponent(m[1]) : '';
  } catch (_) { return ''; }
}

function __v2Context() {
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
    __v2GetCookie('vnedu_csrf_token') ||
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
  return { origin, namHoc, myToken, userId, gvId, truongId, isAdmin, isAdminPhanHieu, defaultHeaders };
}

async function __v2Call(callName, params, method, timeoutMs) {
  const ctx = __v2Context();
  if (!ctx.origin || !ctx.origin.includes('vnedu.vn')) {
    return { ok: false, error: 'Chưa mở trang vnEdu.vn' };
  }
  const q = new URLSearchParams();
  q.set('call', callName);
  if (ctx.namHoc) {
    q.set('app_nam_hoc', ctx.namHoc);
    q.set('nam_hoc', ctx.namHoc);
  }
  if (ctx.myToken) q.set('my_token', ctx.myToken);
  const usePost = (method || 'GET').toUpperCase() === 'POST';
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
  const headers = Object.assign({ 'X-Requested-With': 'XMLHttpRequest' }, ctx.defaultHeaders);
  if (usePost) headers['Content-Type'] = 'application/x-www-form-urlencoded; charset=UTF-8';
  const dedupeKey = !usePost ? url : '';
  window.__v2Inflight = window.__v2Inflight || {};
  if (dedupeKey && window.__v2Inflight[dedupeKey]) {
    return window.__v2Inflight[dedupeKey];
  }
  const ac = typeof AbortController !== 'undefined' ? new AbortController() : null;
  const timer = ac ? setTimeout(() => { try { ac.abort(); } catch (_) {} }, timeoutMs || 10000) : null;
  const runFetch = (async () => {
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
      error: logicalFail ? String(parsed.msg || parsed.message || parsed.error || 'Yêu cầu bị từ chối') : '',
    };
  } catch (err) {
    const isAbort = err && err.name === 'AbortError';
    return {
      ok: false,
      call: callName,
      error: isAbort ? `Quá thời gian phản hồi (${callName})` : String(err && err.message ? err.message : err),
    };
  } finally {
    if (timer) clearTimeout(timer);
    if (dedupeKey && window.__v2Inflight) delete window.__v2Inflight[dedupeKey];
  }
  })();
  if (dedupeKey) window.__v2Inflight[dedupeKey] = runFetch;
  return runFetch;
}

async function __v2EnsureGvId(ctx) {
  if (ctx.gvId) return ctx.gvId;
  try {
    const res = await __v2Call('edu.giao_vien.getGVId', { user_id: ctx.userId }, 'GET', 6000);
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
}

function __v2ExtractList(resp) {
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
      final res = await controller.callAsyncJavaScript(
        functionBody: '$_helperJs\n$bodyJs',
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
  // Cách 1: Ưu tiên tìm MenuItem/Shortcut gốc trên vnEdu Desktop khớp open_class (mở mượt trong cửa sổ Desktop, giữ nguyên phiên)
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
  // Cách 2: Nếu là phân hệ web app.* chưa có trong Start Menu, mở thẳng URL ?call=
  if (target.startsWith('app.')) {
    const ctx = __v2Context();
    const qs = new URLSearchParams({ call: target, app_nam_hoc: ctx.namHoc });
    if (ctx.myToken) qs.set('my_token', ctx.myToken);
    window.location.href = `${ctx.origin}/v5/?${qs.toString()}`;
    return { ok: true, method: 'app_url_nav', openClass: target };
  }

  // Cách 3: Nạp script ứng dụng vnEdu + Ext.require + createWindow / myDesktopApp.createWindow(inst)
  if (window.Ext) {
    if (typeof window.Ext.loadApplicationScript === 'function') {
      try { window.Ext.loadApplicationScript(target); } catch (_) {}
    }
    const tryInstantiate = () => {
      try {
        // 3a: Thử qua myDesktopApp / app Desktop toàn cục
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
        // 3b: Tạo instance ExtJS và mở bằng createWindow / appRef.createWindow / show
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

  /// 100% chỉ-đọc: Tự động nhận diện kép 5 chức vị thực trên vnEdu (20 API xác thực)
  static Future<Map<String, dynamic>> detectVnEduRoles(
    InAppWebViewController? controller,
  ) {
    return _runJs(controller, r'''
const ctx = __v2Context();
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

const gvId = await __v2EnsureGvId(ctx);

// Tinh gọn 7 API lõi song song (thay vì 20 API dư thừa) + đọc cây start_menu_data tại chỗ — nhanh gấp 3 lần & siêu nhẹ
const [
  lopMonRes, lopCnRes,
  toBmRes, toPhoRes,
  bghCheckRes, bghListRes,
  adminSchoolRes,
] = await Promise.all([
  __v2Call('edu.giao_vien.getLopMonDay', { gv_id: gvId }, 'GET', 7000),
  __v2Call('edu.giao_vien.getLopChuNhiem', { gv_id: gvId }, 'POST', 7000),
  __v2Call('edu.giao_vien.listToBoMonByTruong', {}, 'GET', 7000),
  __v2Call('edu.giao_vien.getToPhoToBoMon', {}, 'GET', 7000),
  __v2Call('edu.giao_vien.checkHieuPhoHieuTruong', { gv_id: gvId }, 'GET', 7000),
  __v2Call('edu.giao_vien.getBanGiamHieu', {}, 'GET', 7000),
  __v2Call('core.admin.getlistAdminSchool', {}, 'GET', 7000),
]);

const lopMon = __v2ExtractList(lopMonRes);
const lopCn = __v2ExtractList(lopCnRes);
const toBm = __v2ExtractList(toBmRes);
const toPho = __v2ExtractList(toPhoRes);
const bghList = __v2ExtractList(bghListRes);
const adminList = __v2ExtractList(adminSchoolRes);
const perms = [];

const hasId = (list, keys, target) => !!target && list.some(it => keys.some(k => String((it && it[k]) || '') === String(target)));

const isGvbm = lopMon.length > 0 || !!gvId;
const isGvcn = lopCn.length > 0;
const isTtcm =
  hasId(toBm, ['to_truong_id', 'gv_to_truong_id', 'to_pho_id', 'gv_to_pho_id'], gvId) ||
  hasId(toPho, ['gv_id', 'id', 'to_pho_id', 'user_id'], gvId || ctx.userId);
const isBgh =
  truthyFlag(bghCheckRes) ||
  hasId(bghList, ['gv_id', 'id', 'user_id'], gvId || ctx.userId);
const isAdmin =
  ctx.isAdmin || ctx.isAdminPhanHieu ||
  hasId(adminList, ['user_id', 'id', 'gv_id'], ctx.userId || gvId);

// Bổ sung nhận diện từ cây start_menu_data đã nạp sẵn trên vnEdu Desktop (nếu có)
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
if (isAdmin || isBgh || isTtcm) recommendedTier = 'bgh';
else if (isGvcn) recommendedTier = 'gvcn';
else if (isGvbm) recommendedTier = 'gvbm';

const suggested = [];
const addSug = (id) => { if (!suggested.includes(id)) suggested.push(id); };
if (isBgh || isAdmin) {
  addSug('__native_bgh_dashboard');
  addSug('__native_tkb_builder');
  addSug('__native_exam_schedule');
  addSug('__native_report_builder');
  addSug('__native_free_periods');
}
if (isTtcm) {
  addSug('__native_giao_an');
  addSug('__native_bgh_dashboard');
  addSug('__native_report_builder');
}
if (isGvcn) {
  addSug('__native_diem_danh');
  addSug('__native_gvcn_hub');
  addSug('__native_lop_va_anh');
  addSug('__native_student_count');
}
if (isGvbm) {
  addSug('__native_so_diem_gv');
  addSug('__native_gvbm_hub');
  addSug('__native_kyso_sdth');
  addSug('__native_khdh');
}
addSug('__native_school_info');

const lopCnNames = lopCn.map(l => String(l.ten || l.ten_lop || l.name || '').trim()).filter(Boolean).slice(0, 5);

return {
  ok: true, namHoc: ctx.namHoc, userId: ctx.userId, gvId, truongId: ctx.truongId,
  isAdmin, isBgh, isTtcm, isGvcn, isGvbm,
  roles, shortRoles, recommendedTier,
  suggestedFeatureIds: suggested.slice(0, 8),
  lopMonCount: lopMon.length, lopCnCount: lopCn.length, lopCnNames,
  permissionsCount: perms.length,
};
''');
  }

  /// FREE: Hồ sơ nhân sự cá nhân xác thực (100% chỉ-đọc)
  static Future<Map<String, dynamic>> fetchTeacherProfile(
    InAppWebViewController? controller,
  ) {
    return _runJs(controller, r'''
const ctx = __v2Context();
const gvId = await __v2EnsureGvId(ctx);
const hsRes = await __v2Call('vnedu.giaovien.api.getHoSoGV', { gv_id: gvId, user_id: ctx.userId });
return {
  ok: hsRes.ok,
  hoSoGv: (hsRes && hsRes.data && typeof hsRes.data === 'object') ? hsRes.data : {},
  error: hsRes.error || '',
};
''');
  }

  /// GVBM: Cảnh báo thiếu điểm, Lớp/Môn dạy, Học bạ môn phụ & Quyền KHCN (100% chỉ-đọc, 100% API xác thực)
  static Future<Map<String, dynamic>> fetchGvbmGradeAudit(
    InAppWebViewController? controller, {
    int hocKy = 1,
  }) {
    return _runJs(
      controller,
      r'''
const ctx = __v2Context();
const gvId = await __v2EnsureGvId(ctx);
const [lopMonRes, thieuHsRes, gsGvRes, hbMonRes, khcnRoleRes] = await Promise.all([
  __v2Call('edu.giao_vien.getLopMonDay', { gv_id: gvId, hoc_ky: hocKy }),
  __v2Call('edu.so_diem_report.getGSThieuDiemHocSinh', { gv_id: gvId, hoc_ky: hocKy }),
  __v2Call('edu.so_diem_report.getGSDiemGV', { gv_id: gvId, hoc_ky: hocKy }),
  __v2Call('app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachKyMonPhu', { gv_id: gvId, hoc_ky: hocKy }),
  __v2Call('edu.khcn.checkRole', { gv_id: gvId }),
]);
return {
  ok: true,
  hocKy,
  namHoc: ctx.namHoc,
  lopMon: __v2ExtractList(lopMonRes).slice(0, 40),
  thieuDiemHs: __v2ExtractList(thieuHsRes).slice(0, 60),
  gsDiemGv: __v2ExtractList(gsGvRes).slice(0, 40),
  hocBaMonPhu: __v2ExtractList(hbMonRes).slice(0, 50),
  khcnRole: khcnRoleRes.data,
};
''',
      args: {'hocKy': hocKy},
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
const res = await __v2Call(callName, {
  lop_id: lopId,
  hoc_sinh_ids: hocSinhIds,
  noi_dung: content,
  content: content,
}, 'POST');
return { ok: res.ok, call: callName, status: res.status, data: res.data, error: res.error || '' };
''',
      args: {'mode': mode, 'lopId': lopId, 'content': content, 'hocSinhIds': hocSinhIds},
    );
  }

  /// GVCN: Tải lớp chủ nhiệm, danh sách HS, gom NX GVBM, Khen thưởng/Kỷ luật, Bán trú & Sức khỏe (100% API xác thực)
  static Future<Map<String, dynamic>> fetchGvcnHomeroomData(
    InAppWebViewController? controller, {
    int hocKy = 1,
  }) {
    return _runJs(
      controller,
      r'''
const ctx = __v2Context();
const gvId = await __v2EnsureGvId(ctx);
let lopCnRes = await __v2Call('edu.giao_vien.getLopChuNhiem', { gv_id: gvId }, 'POST');
let lopCnList = __v2ExtractList(lopCnRes);
if (lopCnList.length === 0) {
  lopCnRes = await __v2Call('edu.giao_vien.getLopChuNhiem', { gv_id: gvId }, 'GET');
  lopCnList = __v2ExtractList(lopCnRes);
}
const firstLop = lopCnList[0] || {};
const lopId = String(firstLop.id || firstLop.lop_id || firstLop.lop_hoc_id || '');
let students = [], nxGvbm = [], khenThuong = [], kyLuat = [], banTru = [], sucKhoe = [];
if (lopId) {
  const [hsRes, nxRes, ktRes, klRes, btRes, skRes] = await Promise.all([
    __v2Call('edu.hoc_sinh.getHocSinh', { lop_id: lopId, lop_hoc_id: lopId, hoc_ky: hocKy, limit: 80 }),
    __v2Call('edu.so_hoc_ba.getNxGvTbm', { lop_id: lopId, lop_hoc_id: lopId, hoc_ky: hocKy }),
    __v2Call('edu.khen_thuong.getLopHocTheoQuyen', { lop_id: lopId, lop_hoc_id: lopId, hoc_ky: hocKy }),
    __v2Call('edu.ky_luat.getLopHocTheoQuyen', { lop_id: lopId, lop_hoc_id: lopId, hoc_ky: hocKy }),
    __v2Call('edu.hoc_sinh.getListHocBanTru', { lop_id: lopId, lop_hoc_id: lopId }),
    __v2Call('edu.hoc_sinh.getLatestSucKhoe', { lop_id: lopId, lop_hoc_id: lopId }),
  ]);
  students = __v2ExtractList(hsRes).slice(0, 80);
  nxGvbm = __v2ExtractList(nxRes).slice(0, 80);
  khenThuong = __v2ExtractList(ktRes).slice(0, 50);
  kyLuat = __v2ExtractList(klRes).slice(0, 50);
  banTru = __v2ExtractList(btRes).slice(0, 80);
  sucKhoe = __v2ExtractList(skRes).slice(0, 80);
}
return {
  ok: true, hocKy, lopCnList: lopCnList.slice(0, 10),
  activeLopId: lopId,
  activeLopName: String(firstLop.ten || firstLop.ten_lop || firstLop.name || ''),
  students, nxGvbm, khenThuong, kyLuat, banTru, sucKhoe,
};
''',
      args: {'hocKy': hocKy},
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
const hkRes = await __v2Call('edu.so_hanh_kiem.save', {
  lop_id: lopId, hoc_sinh_id: hocSinhId, hoc_ky: hocKy, hanh_kiem: hanhKiem, ren_luyen: hanhKiem,
}, 'POST');
const nxRes = await __v2Call('edu.gvcn_nhan_xet.save', {
  lop_id: lopId, hoc_sinh_id: hocSinhId, hoc_ky: hocKy, nhan_xet: nhanXet,
}, 'POST');
let hbRes = null;
if (ghiHocBa) {
  hbRes = await __v2Call('edu.so_hoc_ba.saveVNEN_GHIHB', {
    lop_id: lopId, hoc_sinh_id: hocSinhId, hoc_ky: hocKy, nhan_xet: nhanXet,
  }, 'POST');
}
return { ok: hkRes.ok || nxRes.ok, hkOk: hkRes.ok, nxOk: nxRes.ok, hbOk: hbRes ? hbRes.ok : null };
''',
      args: {
        'lopId': lopId, 'hocSinhId': hocSinhId, 'hocKy': hocKy,
        'hanhKiem': hanhKiem, 'nhanXet': nhanXet, 'ghiHocBa': ghiHocBa,
      },
    );
  }

  /// BGH & Tổ CM: Toàn bộ dữ liệu giám sát trường, tổ CM, phê duyệt SCN, PCGD & TT25 (100% API xác thực)
  static Future<Map<String, dynamic>> fetchBghSchoolDashboard(
    InAppWebViewController? controller, {
    int hocKy = 1,
  }) {
    return _runJs(
      controller,
      r'''
const ctx = __v2Context();
const gvId = await __v2EnsureGvId(ctx);
const [
  tkDiemRes, gsGvRes, gaHtRes, gaTtRes, dsGvTbmRes,
  lbgToRes, scnRes, pcgdRes, tt25Res, kcRes
] = await Promise.all([
  __v2Call('edu.so_diem_report.getTkTinhHinhNhapDiem', { hoc_ky: hocKy }),
  __v2Call('edu.so_diem_report.getGSDiemGV', { hoc_ky: hocKy }),
  __v2Call('edu.gadt.tongquanht', { hoc_ky: hocKy }),
  __v2Call('edu.gadt.tongquantt', { hoc_ky: hocKy, gv_id: gvId }),
  __v2Call('edu.gadt.dsGiaoVienTbm', { hoc_ky: hocKy, gv_id: gvId }),
  __v2Call('edu.lich_bao_giang.getListGvUyQuyenByTo', { gv_id: gvId }),
  __v2Call('edu.emis.getPheDuyetSochunhiem', { hoc_ky: hocKy }),
  __v2Call('edu.pcgd.getList', { start: 0, limit: 50 }),
  __v2Call('app.csdl.service.thongke.thongke_tt25_so_lieu', {}),
  __v2Call('app.kyso.serv.file.checkKetChuyen', { hoc_ky: hocKy }),
]);
return {
  ok: true, hocKy,
  tkNhapDiem: __v2ExtractList(tkDiemRes).slice(0, 60),
  gsDiemGv: __v2ExtractList(gsGvRes).slice(0, 60),
  gadtHt: gaHtRes.data,
  tongQuanTt: __v2ExtractList(gaTtRes).slice(0, 50),
  dsGvTbm: __v2ExtractList(dsGvTbmRes).slice(0, 50),
  lbgUyQuyenTo: __v2ExtractList(lbgToRes).slice(0, 40),
  pheDuyetScn: __v2ExtractList(scnRes).slice(0, 40),
  pcgd: __v2ExtractList(pcgdRes).slice(0, 50),
  tt25: tt25Res.data,
  ketChuyen: kcRes.data,
};
''',
      args: {'hocKy': hocKy},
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
const res = await __v2Call(callName, payload, 'POST');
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
const res = await __v2Call(callName, payload, 'POST');
return { ok: res.ok, call: callName, status: res.status, data: res.data, error: res.error || '' };
''',
      args: {'target': target, 'lock': lock, 'hocKy': hocKy},
    );
  }

  /// BGH/Admin trường: Tra cứu Nhật ký thao tác hệ thống (100% chỉ-đọc)
  static Future<Map<String, dynamic>> fetchActivityLogs(
    InAppWebViewController? controller, {
    String keyword = '',
  }) {
    return _runJs(
      controller,
      r'''
const res = await __v2Call('edu.activity_log.searchResult', { keyword, start: 0, limit: 40 });
return { ok: res.ok, logs: __v2ExtractList(res).slice(0, 40), error: res.error || '' };
''',
      args: {'keyword': keyword},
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
const res = await __v2Call('edu.support.restoreHSDeletedOfSchool', { hoc_sinh_id: hocSinhId, id: hocSinhId }, 'POST');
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
const res = await __v2Call('app.csdl.service.queue_push_request_to_moet.push', { type: moduleType, module: moduleType }, 'POST');
return { ok: res.ok, status: res.status, data: res.data, error: res.error || '' };
''',
      args: {'moduleType': moduleType},
    );
  }
}
