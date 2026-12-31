import 'dart:convert';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Dịch vụ gọi API vnEdu v5 thế hệ 2.0 chạy trực tiếp trên phiên WebView đang đăng nhập.
/// - Tất cả lệnh đọc (detectRoles, giám sát, kiểm tra thiếu điểm, xem KHCN, nề nếp, nhật ký) là 100% chỉ-đọc.
/// - Tự lấy `app_nam_hoc`, `my_token`, `Ext.Ajax.defaultHeaders`, `phpviet_user_id`, `phpviet_gv_id` từ phiên hiện hành.
class VnEduV2ApiService {
  VnEduV2ApiService._();

  static const String _helperJs = r'''
function __v2Context() {
  const origin = window.location.origin || '';
  const namHoc = String(
    window.app_nam_hoc ||
    window.__autoNamHoc ||
    (window.Ext && Ext.Ajax && Ext.Ajax.extraParams && Ext.Ajax.extraParams.app_nam_hoc) ||
    new Date().getFullYear()
  );
  const myToken = String(
    window.__autoMyToken ||
    window.my_token ||
    (window.Ext && Ext.Ajax && Ext.Ajax.extraParams && Ext.Ajax.extraParams.my_token) ||
    ''
  );
  const userId = String(window.phpviet_user_id || window.__autoUserId || '');
  const gvId = String(window.phpviet_gv_id || '');
  const truongId = String(window.truong_id || window.phpviet_truong_id || '');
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

async function __v2Call(callName, params, method) {
  const ctx = __v2Context();
  if (!ctx.origin || !ctx.origin.includes('vnedu.vn')) {
    return { ok: false, error: 'Chưa mở trang vnEdu.vn' };
  }
  const q = new URLSearchParams();
  q.set('call', callName);
  if (ctx.namHoc) q.set('app_nam_hoc', ctx.namHoc);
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
    if (ctx.myToken && !bodyParams.has('my_token')) bodyParams.set('my_token', ctx.myToken);
  }
  const url = `${ctx.origin}/v5/?${q.toString()}`;
  const headers = Object.assign(
    { 'X-Requested-With': 'XMLHttpRequest' },
    ctx.defaultHeaders
  );
  if (usePost) {
    headers['Content-Type'] = 'application/x-www-form-urlencoded; charset=UTF-8';
  }
  try {
    const resp = await fetch(url, {
      method: usePost ? 'POST' : 'GET',
      credentials: 'include',
      headers,
      body: usePost ? bodyParams.toString() : undefined,
    });
    const text = await resp.text();
    let parsed = null;
    try {
      parsed = JSON.parse(text);
    } catch (_) {
      parsed = text.slice(0, 600);
    }
    return { ok: resp.ok, status: resp.status, call: callName, data: parsed };
  } catch (err) {
    return { ok: false, call: callName, error: String(err && err.message ? err.message : err) };
  }
}

function __v2ExtractList(resp) {
  if (!resp || !resp.ok || !resp.data) return [];
  const d = resp.data;
  if (Array.isArray(d)) return d;
  if (typeof d === 'object') {
    for (const k of ['data', 'rows', 'items', 'list', 'result', 'records', 'ds']) {
      if (Array.isArray(d[k])) return d[k];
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
        return Map<String, dynamic>.from(
          jsonDecode(jsonEncode(val)) as Map,
        );
      }
      if (val is String && val.trim().startsWith('{')) {
        return Map<String, dynamic>.from(jsonDecode(val) as Map);
      }
      return {'ok': true, 'data': val};
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
  }

  /// 100% chỉ-đọc: Tự động nhận diện 5 vai trò thực trên vnEdu (GVBM, GVCN, TTCM, BGH, Admin trường)
  static Future<Map<String, dynamic>> detectVnEduRoles(
    InAppWebViewController? controller,
  ) {
    return _runJs(controller, r'''
const ctx = __v2Context();
const [
  lopMonRes,
  lopCnRes,
  isCnRes,
  toBmRes,
  bghRes,
  permRes
] = await Promise.all([
  __v2Call('edu.giao_vien.getLopMonDay', { gv_id: ctx.gvId }),
  __v2Call('edu.giao_vien.getLopChuNhiem', { gv_id: ctx.gvId }),
  __v2Call('edu.lop_hoc.isGVChuNhiemByUser', { user_id: ctx.userId }),
  __v2Call('edu.giao_vien.listToBoMonByTruong', {}),
  __v2Call('edu.giao_vien.checkHieuPhoHieuTruong', { gv_id: ctx.gvId }),
  __v2Call('edu.user.getListPermission', { user_id: ctx.userId, nam_hoc: ctx.namHoc }),
]);

const lopMon = __v2ExtractList(lopMonRes);
const lopCn = __v2ExtractList(lopCnRes);
const toBm = __v2ExtractList(toBmRes);
const perms = __v2ExtractList(permRes);

const isGvcn = lopCn.length > 0 || (isCnRes.data === true || isCnRes.data === 1 || (isCnRes.data && isCnRes.data.is_gvcn == 1));
const isBgh = (bghRes.data === true || bghRes.data === 1 || (bghRes.data && (bghRes.data.is_bgh == 1 || bghRes.data.success === true && bghRes.data.data == 1)));
const isTtcm = toBm.some(t => String(t.to_truong_id || t.gv_to_truong_id || '') === ctx.gvId || String(t.to_pho_id || '') === ctx.gvId);
const isGvbm = lopMon.length > 0 || !!ctx.gvId;

const roles = [];
if (isGvbm) roles.push('GVBM');
if (isGvcn) roles.push('GVCN');
if (isTtcm) roles.push('Tổ trưởng/Tổ phó');
if (isBgh) roles.push('BGH');
if (ctx.isAdmin || ctx.isAdminPhanHieu) roles.push('Admin trường');

let recommendedTier = 'free';
if (ctx.isAdmin || isBgh || isTtcm) recommendedTier = 'bgh';
else if (isGvcn) recommendedTier = 'gvcn';
else if (isGvbm) recommendedTier = 'gvbm';

return {
  ok: true,
  namHoc: ctx.namHoc,
  userId: ctx.userId,
  gvId: ctx.gvId,
  truongId: ctx.truongId,
  isAdmin: ctx.isAdmin,
  roles,
  recommendedTier,
  lopMonCount: lopMon.length,
  lopCnCount: lopCn.length,
  lopCn: lopCn.slice(0, 10),
  permissionsCount: perms.length,
};
''');
  }

  /// GVBM: Cảnh báo thiếu điểm & trạng thái khóa sổ điểm (100% chỉ-đọc)
  static Future<Map<String, dynamic>> fetchGvbmGradeAudit(
    InAppWebViewController? controller, {
    int hocKy = 1,
  }) {
    return _runJs(
      controller,
      r'''
const ctx = __v2Context();
const [lopMonRes, thieuHsRes, gsGvRes, lockRes] = await Promise.all([
  __v2Call('edu.giao_vien.getLopMonDay', { gv_id: ctx.gvId, hoc_ky: hocKy }),
  __v2Call('edu.so_diem_report.getGSThieuDiemHocSinh', { gv_id: ctx.gvId, hoc_ky: hocKy }),
  __v2Call('edu.so_diem_report.getGSDiemGV', { gv_id: ctx.gvId, hoc_ky: hocKy }),
  __v2Call('edu.khoa_so_diem.getList', { hoc_ky: hocKy }),
]);
return {
  ok: true,
  hocKy,
  namHoc: ctx.namHoc,
  lopMon: __v2ExtractList(lopMonRes).slice(0, 40),
  thieuDiemHs: __v2ExtractList(thieuHsRes).slice(0, 60),
  gsDiemGv: __v2ExtractList(gsGvRes).slice(0, 40),
  khoaSo: __v2ExtractList(lockRes).slice(0, 20),
};
''',
      args: {'hocKy': hocKy},
    );
  }

  /// GVBM: Lấy danh sách Kế hoạch cá nhân (KHCN - edu.khcn.*)
  static Future<Map<String, dynamic>> fetchKhcnList(
    InAppWebViewController? controller,
  ) {
    return _runJs(controller, r'''
const ctx = __v2Context();
const [roleRes, listRes] = await Promise.all([
  __v2Call('edu.khcn.checkRole', { gv_id: ctx.gvId }),
  __v2Call('edu.khcn.getList', { gv_id: ctx.gvId, start: 0, limit: 50 }),
]);
const items = __v2ExtractList(listRes);
return {
  ok: true,
  role: roleRes.data,
  items: items.slice(0, 50),
  rawOk: listRes.ok,
};
''');
  }

  /// GVBM: Gửi Sổ Liên Lạc đột xuất GVBM (chỉ gọi khi người dùng xác nhận)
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
return {
  ok: res.ok,
  call: callName,
  status: res.status,
  data: res.data,
  error: res.error || '',
};
''',
      args: {
        'mode': mode,
        'lopId': lopId,
        'content': content,
        'hocSinhIds': hocSinhIds,
      },
    );
  }

  /// GVCN: Tải lớp chủ nhiệm, danh sách HS & gom nhận xét GVBM từ học bạ (100% chỉ-đọc)
  static Future<Map<String, dynamic>> fetchGvcnHomeroomData(
    InAppWebViewController? controller, {
    int hocKy = 1,
  }) {
    return _runJs(
      controller,
      r'''
const ctx = __v2Context();
const lopCnRes = await __v2Call('edu.giao_vien.getLopChuNhiem', { gv_id: ctx.gvId });
const lopCnList = __v2ExtractList(lopCnRes);
const firstLop = lopCnList[0] || {};
const lopId = String(firstLop.id || firstLop.lop_id || firstLop.lop_hoc_id || '');
let students = [];
let nxGvbm = [];
let neNep = [];
let khenThuong = [];
let kyLuat = [];
if (lopId) {
  const [hsRes, nxRes, nnRes, ktRes, klRes] = await Promise.all([
    __v2Call('edu.hoc_sinh.getHocSinh', { lop_id: lopId, hoc_ky: hocKy, limit: 80 }),
    __v2Call('edu.so_hoc_ba.getNxGvTbm', { lop_id: lopId, hoc_ky: hocKy }),
    __v2Call('edu.ne_nep.getList', { lop_id: lopId, hoc_ky: hocKy, limit: 50 }),
    __v2Call('edu.khen_thuong.getLopHocTheoQuyen', { lop_id: lopId, hoc_ky: hocKy }),
    __v2Call('edu.ky_luat.getLopHocTheoQuyen', { lop_id: lopId, hoc_ky: hocKy }),
  ]);
  students = __v2ExtractList(hsRes).slice(0, 80);
  nxGvbm = __v2ExtractList(nxRes).slice(0, 80);
  neNep = __v2ExtractList(nnRes).slice(0, 50);
  khenThuong = __v2ExtractList(ktRes).slice(0, 50);
  kyLuat = __v2ExtractList(klRes).slice(0, 50);
}
return {
  ok: true,
  hocKy,
  lopCnList: lopCnList.slice(0, 10),
  activeLopId: lopId,
  activeLopName: String(firstLop.ten || firstLop.ten_lop || firstLop.name || ''),
  students,
  nxGvbm,
  neNep,
  khenThuong,
  kyLuat,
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
  lop_id: lopId,
  hoc_sinh_id: hocSinhId,
  hoc_ky: hocKy,
  hanh_kiem: hanhKiem,
  ren_luyen: hanhKiem,
}, 'POST');
const nxRes = await __v2Call('edu.gvcn_nhan_xet.save', {
  lop_id: lopId,
  hoc_sinh_id: hocSinhId,
  hoc_ky: hocKy,
  nhan_xet: nhanXet,
}, 'POST');
let hbRes = null;
if (ghiHocBa) {
  hbRes = await __v2Call('edu.so_hoc_ba.saveVNEN_GHIHB', {
    lop_id: lopId,
    hoc_sinh_id: hocSinhId,
    hoc_ky: hocKy,
    nhan_xet: nhanXet,
  }, 'POST');
}
return {
  ok: hkRes.ok || nxRes.ok,
  hkOk: hkRes.ok,
  nxOk: nxRes.ok,
  hbOk: hbRes ? hbRes.ok : null,
  hkData: hkRes.data,
  nxData: nxRes.data,
};
''',
      args: {
        'lopId': lopId,
        'hocSinhId': hocSinhId,
        'hocKy': hocKy,
        'hanhKiem': hanhKiem,
        'nhanXet': nhanXet,
        'ghiHocBa': ghiHocBa,
      },
    );
  }

  /// BGH: Dashboard Giám sát toàn trường (100% chỉ-đọc)
  static Future<Map<String, dynamic>> fetchBghSchoolDashboard(
    InAppWebViewController? controller, {
    int hocKy = 1,
  }) {
    return _runJs(
      controller,
      r'''
const [tkDiemRes, gsGvRes, gaHtRes, gaTtRes, scnRes, doiTenRes] = await Promise.all([
  __v2Call('edu.so_diem_report.getTkTinhHinhNhapDiem', { hoc_ky: hocKy }),
  __v2Call('edu.so_diem_report.getGSDiemGV', { hoc_ky: hocKy }),
  __v2Call('edu.gadt.tongquanht', { hoc_ky: hocKy }),
  __v2Call('edu.gadt.tongquantt', { hoc_ky: hocKy }),
  __v2Call('edu.emis.getPheDuyetSochunhiem', { hoc_ky: hocKy }),
  __v2Call('edu.doi_ten_hoc_sinh.getList', { start: 0, limit: 30 }),
]);
return {
  ok: true,
  hocKy,
  tkNhapDiem: __v2ExtractList(tkDiemRes).slice(0, 60),
  gsDiemGv: __v2ExtractList(gsGvRes).slice(0, 60),
  gadtHt: gaHtRes.data,
  gadtTt: gaTtRes.data,
  pheDuyetScn: __v2ExtractList(scnRes).slice(0, 40),
  doiTenHs: __v2ExtractList(doiTenRes).slice(0, 30),
};
''',
      args: {'hocKy': hocKy},
    );
  }

  /// BGH: Phê duyệt nhanh (Sổ chủ nhiệm / Đổi tên HS / Giáo án / KHCN)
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
return {
  ok: res.ok,
  call: callName,
  status: res.status,
  data: res.data,
  error: res.error || '',
};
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
  const today = new Date().toISOString().slice(0, 10);
  payload.ngay = today;
} else if (target === 'hanh_kiem') {
  callName = 'edu.khoa_so_hanh_kiem.saveKhoa';
}
const res = await __v2Call(callName, payload, 'POST');
return {
  ok: res.ok,
  call: callName,
  status: res.status,
  data: res.data,
  error: res.error || '',
};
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
const res = await __v2Call('edu.activity_log.searchResult', {
  keyword,
  start: 0,
  limit: 40,
});
return {
  ok: res.ok,
  logs: __v2ExtractList(res).slice(0, 40),
  error: res.error || '',
};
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
const res = await __v2Call('edu.support.restoreHSDeletedOfSchool', {
  hoc_sinh_id: hocSinhId,
  id: hocSinhId,
}, 'POST');
return {
  ok: res.ok,
  status: res.status,
  data: res.data,
  error: res.error || '',
};
''',
      args: {'hocSinhId': hocSinhId},
    );
  }
}
