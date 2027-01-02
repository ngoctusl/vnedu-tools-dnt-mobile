(function () {
  if (window.__dntMobilePageBridgeReady) return;
  window.__dntMobilePageBridgeReady = true;

  const __dntNativeFetch = window.fetch.bind(window);
  const fetch = function (input, init) {
    if (init && init.signal) return __dntNativeFetch(input, init);
    if (typeof AbortController === 'undefined') return __dntNativeFetch(input, init);
    const ac = new AbortController();
    const t = setTimeout(() => { try { ac.abort(); } catch (_) {} }, 15000);
    const opts = Object.assign({}, init || {}, { signal: ac.signal });
    return __dntNativeFetch(input, opts).finally(() => clearTimeout(t));
  };

  function __dntIsSessionExpiredHtml(resp, text) {
    if (resp && (resp.status === 401 || resp.status === 403)) return true;
    const trimmed = String(text || '').trim();
    if (!trimmed) return false;
    return /^<!doctype\s+html|^<html/i.test(trimmed) &&
      /login|dang[\s_-]?nhap|sso\.vnedu/i.test(trimmed.slice(0, 1800));
  }

  function __dntParseJsonStrict(resp, text, apiName) {
    const tag = apiName || 'vnEdu';
    const status = resp ? (resp.status || 0) : 0;
    const trimmed = String(text || '').trim();
    if (__dntIsSessionExpiredHtml(resp, trimmed)) {
      return {
        ok: false,
        sessionExpired: true,
        errorCode: 'SESSION_EXPIRED',
        noCache: true,
        status,
        data: [],
        error: `[${tag}] SESSION_EXPIRED (HTTP ${status}): Phiên đăng nhập vnEdu đã hết hạn.`,
      };
    }
    if (!trimmed) {
      return { ok: !!(resp && resp.ok), status, data: [], error: resp && resp.ok ? '' : `[${tag}] HTTP ${status}: Phản hồi rỗng.` };
    }
    try {
      const parsed = JSON.parse(trimmed);
      if (parsed === null || parsed === '') {
        return { ok: !!(resp && resp.ok), status, data: [], error: '' };
      }
      return { ok: !!(resp && resp.ok), status, data: parsed, error: resp && resp.ok ? '' : `[${tag}] HTTP ${status}` };
    } catch (e) {
      return {
        ok: false,
        errorCode: 'INVALID_JSON',
        noCache: true,
        status,
        data: [],
        error: `[${tag}] HTTP ${status}: Phản hồi không phải JSON hợp lệ (${String(e && e.message ? e.message : e)}).`,
      };
    }
  }
  window.__dntIsSessionExpiredHtml = __dntIsSessionExpiredHtml;
  window.__dntParseJsonStrict = __dntParseJsonStrict;

  function normVn(s) {
    return String(s || '')
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .replace(/đ/g, 'd')
      .replace(/Đ/g, 'D')
      .replace(/\s+/g, ' ')
      .trim()
      .toLowerCase();
  }

  window.__dntCloseActivePopup = function () {
    try {
      if (window.Ext && Ext.WindowManager && typeof Ext.WindowManager.getActive === 'function') {
        const win = Ext.WindowManager.getActive();
        if (win && (!win.isVisible || win.isVisible())) {
          if (typeof win.close === 'function') {
            win.close();
            return true;
          }
          if (typeof win.hide === 'function') {
            win.hide();
            return true;
          }
        }
      }
    } catch (_) {}

    try {
      const wins = Array.from(
        document.querySelectorAll(
          '.x-window, .x-message-box, .modal.show, .swal2-container, [role="dialog"]'
        )
      ).filter((el) => {
        const st = window.getComputedStyle(el);
        return (
          st.display !== 'none' &&
          st.visibility !== 'hidden' &&
          el.offsetWidth > 0 &&
          el.offsetHeight > 0
        );
      });
      if (wins.length > 0) {
        wins.sort(
          (a, b) =>
            (parseInt(window.getComputedStyle(b).zIndex || '0', 10) || 0) -
            (parseInt(window.getComputedStyle(a).zIndex || '0', 10) || 0)
        );
        const top = wins[0];
        const closeBtn = top.querySelector(
          '.x-tool-close, .x-tool-img.x-tool-close, .btn-close, .close, .swal2-close, .swal2-cancel, button[aria-label="Close"]'
        );
        if (closeBtn) {
          closeBtn.click();
          return true;
        }
      }
    } catch (_) {}

    return false;
  };

  function storageGet(keys) {
    return new Promise((resolve) => {
      if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
        chrome.storage.local.get(keys, (res) => resolve(res || {}));
      } else {
        resolve({});
      }
    });
  }

  function getOrigin() {
    return window.location && window.location.origin && window.location.origin !== 'null'
      ? window.location.origin
      : 'https://vnedu.vn';
  }

  function getCookie(name) {
    try {
      const m = document.cookie.match(new RegExp('(?:^|; )' + name + '=([^;]*)'));
      return m ? decodeURIComponent(m[1]) : '';
    } catch (_) {
      return '';
    }
  }

  async function getAuthContext() {
    const st = await storageGet(['loginInfo', 'schoolClassesInfo']);
    const info = st.loginInfo || {};
    const urlParams = new URLSearchParams(window.location.search || '');
    const token =
      window.__autoMyToken ||
      window.my_token ||
      urlParams.get('my_token') ||
      getCookie('vnedu_csrf_token') ||
      info.myToken ||
      '';
    const uid =
      window.__autoUserId ||
      window.my_user_id ||
      window.phpviet_user_id ||
      urlParams.get('my_user_id') ||
      info.myUserId ||
      '';
    const _nowDt = new Date();
    const _vnDefaultYear = String(_nowDt.getMonth() < 7 ? (_nowDt.getFullYear() - 1) : _nowDt.getFullYear());
    const rawYear = String(
      info.namHoc ||
        window.app_nam_hoc ||
        window.__autoNamHoc ||
        window.phpviet_nam_hoc ||
        urlParams.get('app_nam_hoc') ||
        (window.Ext && Ext.Ajax && Ext.Ajax.extraParams && Ext.Ajax.extraParams.app_nam_hoc) ||
        _vnDefaultYear
    ).trim();
    const mYear = rawYear.match(/(\d{4})/);
    const year = mYear ? mYear[1] : _vnDefaultYear;
    const classes =
      st.schoolClassesInfo && Array.isArray(st.schoolClassesInfo.classes)
        ? st.schoolClassesInfo.classes
        : [];
    return { info, token, uid, year, classes };
  }

  function extractList(json) {
    if (!json) return [];
    if (Array.isArray(json)) return json;
    if (Array.isArray(json.aRoot)) return json.aRoot;
    if (Array.isArray(json.data)) return json.data;
    if (Array.isArray(json.rows)) return json.rows;
    if (Array.isArray(json.result)) return json.result;
    if (Array.isArray(json.items)) return json.items;
    if (json.data && typeof json.data === 'object') {
      if (Array.isArray(json.data.data)) return json.data.data;
      if (Array.isArray(json.data.aRoot)) return json.data.aRoot;
      if (Array.isArray(json.data.rows)) return json.data.rows;
      if (Array.isArray(json.data.items)) return json.data.items;
    }
    return [];
  }

  function findClassObj(classes, lopName) {
    const target = normVn(lopName).replace(/\s+/g, '');
    if (!target) return null;
    return (
      classes.find(
        (c) => normVn(c.tenLop || c.name || c.ten_lop || c.lop || '').replace(/\s+/g, '') === target
      ) ||
      classes.find((c) =>
        normVn(c.tenLop || c.name || c.ten_lop || c.lop || '').replace(/\s+/g, '').includes(target)
      ) ||
      null
    );
  }

  async function findSubjectIds(origin, token, year, capHoc, lopId, monName, phanMonName) {
    const qs = new URLSearchParams({
      call: 'app.sodaubai.serv.so_dau_bai.getMonHoc',
      app_nam_hoc: year,
      my_token: token,
      cap_hoc: String(capHoc || '2'),
      lop_hoc_id: String(lopId || '0'),
      _dc: String(Date.now()),
    });
    const url = `${origin}/v5/?${qs.toString()}`;
    const resp = await fetch(url, { credentials: 'include' });
    if (!resp.ok) return null;
    const text = await resp.text();
    let json = null;
    try {
      json = JSON.parse(text);
    } catch (_) {
      return null;
    }
    const rows = Array.isArray(json?.data) ? json.data : Array.isArray(json) ? json : [];
    const mNorm = normVn(monName);
    const pmNorm = normVn(phanMonName);

    const normalized = rows.map((r) => ({
      mon_hoc_id: String(r.mon_hoc_id || r.id || ''),
      phan_mon_id: String(r.phan_mon_id || r.phanmon_id || '0'),
      name: normVn(r.ten_mon_hoc || r.ten_mon || r.name || r.text || ''),
      pmName: normVn(r.ten_phan_mon || r.phan_mon || ''),
    }));

    if (pmNorm) {
      const exactPm = normalized.find(
        (r) => r.name.includes(mNorm) && r.pmName.includes(pmNorm)
      );
      if (exactPm) return exactPm;
    }
    return (
      normalized.find((r) => r.name === mNorm) ||
      normalized.find((r) => r.name.includes(mNorm) || mNorm.includes(r.name)) ||
      null
    );
  }

  async function signSingleSdbLesson(payload) {
    const origin = getOrigin();
    const { token, uid, year, classes } = await getAuthContext();
    if (!token) {
      return {
        ok: false,
        error: 'Chưa có phiên đăng nhập vnEdu. Hãy đăng nhập ở tab "vnEdu" trước.',
      };
    }

    const lop = String(payload.lop || '').trim();
    const mon = String(payload.mon || '').trim();
    const phanMon = String(payload.phanMon || '').trim();
    const tuan = String(payload.tuan || '').replace(/\D/g, '');
    const thuNum = parseInt(payload.thuNum || '0', 10) || 2;
    const tiet = String(payload.tiet || '').replace(/\D/g, '');
    const buoi = String(payload.buoi || '1');
    const ngay = String(payload.ngay || '').trim();
    const ppct = String(payload.ppct || '').trim();
    const tenBai = String(payload.tenBai || '').trim();
    const nhanXet = String(payload.nhanXet || 'Học sinh tích cực, hiểu bài.').trim();
    const diem = String(payload.diem || '').trim();
    const xepLoai = String(payload.xepLoai || '1').trim();
    const kiemTraMieng = String(payload.kiemTraMieng || '').trim();
    const soLuongNghi = String(payload.soLuongNghi || '0').trim();

    const clsObj = findClassObj(classes, lop);
    if (!clsObj || !clsObj.id) {
      return {
        ok: false,
        error: `Không tìm thấy ID của lớp "${lop}". Hãy bấm Đồng bộ ở góc trên.`,
      };
    }

    const capHoc = String(clsObj.cap_hoc || clsObj.capHoc || '2');
    const khoiNum = String(clsObj.khoi || clsObj.khoiHoc || (lop.match(/^\d+/)?.[0] || ''));

    let sub = await findSubjectIds(origin, token, year, capHoc, clsObj.id, mon, phanMon);
    if (!sub || !sub.mon_hoc_id) {
      sub = { mon_hoc_id: '0', phan_mon_id: '0' };
    }

    const uidPartSave = uid ? `&my_user_id=${encodeURIComponent(String(uid))}` : '';
    const saveUrl = `${origin}/v5/?call=app.sodaubai.serv.so_dau_bai.save&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}${uidPartSave}`;
    const body = new URLSearchParams({
      my_token: token,
      app_nam_hoc: year,
      ...(uid ? { my_user_id: String(uid) } : {}),
      mon_hoc_id: sub.mon_hoc_id,
      phan_mon_id: sub.phan_mon_id || '0',
      thu: String(thuNum),
      id: String(payload.chitietId || '').trim(),
      tiet: tiet || '1',
      ngay: ngay,
      tiet_ppct: ppct,
      soluong_nghi: soLuongNghi || '0',
      noi_dung: tenBai,
      dia_diem: '',
      kiem_tra_mieng: kiemTraMieng,
      nhan_xet: nhanXet,
      diem: diem,
      xep_loai: xepLoai,
      dong_bo_diem_danh: '1',
      cap_hoc: capHoc,
      lop_hoc_id: String(clsObj.id),
      tuan_hoc: tuan || '1',
      buoi_hoc: buoi,
    });

    const resp = await fetch(saveUrl, {
      method: 'POST',
      credentials: 'include',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: body.toString(),
    });

    const text = await resp.text();
    let parsed = null;
    try {
      parsed = JSON.parse(text);
    } catch (_) {}

    const sdbUrl = `${origin}/v5/?load=app.sodaubai.serv.so_dau_bai&capHoc=${encodeURIComponent(capHoc)}&lopHoc=${encodeURIComponent(clsObj.id)}&khoiHoc=${encodeURIComponent(khoiNum)}&tuanHoc=${encodeURIComponent(tuan || '1')}&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;

    if (
      resp.ok &&
      parsed &&
      (parsed.success === true || parsed.status === 1 || parsed.code === 1 || parsed.ok === true)
    ) {
      return { ok: true, message: `Đã ký SĐB lớp ${lop} - Tiết ${tiet} (${mon})`, sdbUrl };
    }

    const errMsg =
      parsed?.message ||
      parsed?.msg ||
      parsed?.error ||
      'vnEdu chưa xác nhận lưu tự động (có thể tiết đã ký hoặc thiếu quyền).';
    return { ok: false, error: errMsg, sdbUrl };
  }

  function mapXepLoaiToId(raw) {
    const s = normVn(raw);
    if (!s) return '1';
    if (s === '1' || s.includes('tot')) return '1';
    if (s === '2' || s.includes('kha')) return '2';
    if (s === '3' || s.includes('trung binh') || s === 'tb') return '3';
    if (s === '4' || s.includes('yeu')) return '4';
    return '1';
  }

  function normalizeBuoiNum(raw) {
    const s = normVn(raw);
    if (s === '2' || s.includes('chieu') || s === 'c') return '2';
    if (s === '1' || s.includes('sang') || s === 's') return '1';
    return '';
  }

  async function fetchSdbRowInfo(origin, token, uid, year, capHoc, clsObj, tuan, thuNum, buoi, tiet, monHint = '', ppctHint = '') {
    const khoiNum = String(clsObj.khoi || clsObj.khoiHoc || (String(clsObj.tenLop || '').match(/^\d+/)?.[0] || ''));
    const uidPart = uid ? `&my_user_id=${encodeURIComponent(String(uid))}` : '';
    const sdbUrl = `${origin}/v5/?load=app.sodaubai.serv.so_dau_bai&capHoc=${encodeURIComponent(capHoc)}&lopHoc=${encodeURIComponent(clsObj.id)}&khoiHoc=${encodeURIComponent(khoiNum)}&tuanHoc=${encodeURIComponent(tuan || '1')}&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}${uidPart}`;
    const resp = await fetch(sdbUrl, { credentials: 'include' });
    if (!resp.ok) return { htmlText: '', row: null, deleteEndpoint: '' };
    const htmlText = await resp.text();
    const epMatch = htmlText.match(/app\.sodaubai\.serv\.so_dau_bai\.([a-zA-Z0-9_]*(?:delete|del|xoa|remove)[a-zA-Z0-9_]*)/i);
    const deleteEndpoint = epMatch ? `app.sodaubai.serv.so_dau_bai.${epMatch[1]}` : '';

    if (typeof DOMParser === 'undefined') {
      return { htmlText, row: null, deleteEndpoint };
    }
    const doc = new DOMParser().parseFromString(htmlText, 'text/html');
    const tds = Array.from(doc.querySelectorAll('td[chitiet_id]')).filter((td) => {
      const ct = (td.getAttribute('chitiet_id') || '').trim();
      return ct && ct !== '0';
    });
    const tStr = String(tiet || '').replace(/\D/g, '');
    const tNum = parseInt(tStr, 10) || 0;
    const thuStr = String(thuNum || '');
    const buoiStr = normalizeBuoiNum(buoi);
    const ppctStr = String(ppctHint || '').replace(/\D/g, '');
    const monNorm = normVn(monHint);

    const tietMatches = (tdTietRaw) => {
      const tdT = String(tdTietRaw || '').replace(/\D/g, '');
      if (!tStr) return false;
      if (tdT === tStr) return true;
      const tdNum = parseInt(tdT, 10) || 0;
      if (buoiStr === '2' && tNum > 0) {
        if (tdNum === tNum + 5 || (tNum > 5 && tdNum === tNum - 5)) return true;
      }
      return false;
    };

    const pick =
      tds.find((td) => {
        const tdThu = (td.getAttribute('thu') || '').replace(/\D/g, '');
        const tdBuoi = normalizeBuoiNum(td.getAttribute('buoi') || '');
        return tdThu === thuStr && tietMatches(td.getAttribute('tiet')) && (!buoiStr || !tdBuoi || tdBuoi === buoiStr);
      }) ||
      tds.find((td) => {
        const tdThu = (td.getAttribute('thu') || '').replace(/\D/g, '');
        return tdThu === thuStr && tietMatches(td.getAttribute('tiet'));
      }) ||
      (ppctStr
        ? tds.find((td) => {
            const tdThu = (td.getAttribute('thu') || '').replace(/\D/g, '');
            const tdPpct = (td.getAttribute('tiet_ppct') || '').replace(/\D/g, '');
            return tdThu === thuStr && tdPpct === ppctStr;
          })
        : null) ||
      (monNorm
        ? tds.find((td) => {
            const tdThu = (td.getAttribute('thu') || '').replace(/\D/g, '');
            if (tdThu !== thuStr) return false;
            const tr = td.closest('tr');
            const trText = normVn(tr ? tr.textContent : '');
            return trText.includes(monNorm);
          })
        : null);

    if (!pick) return { htmlText, row: null, deleteEndpoint };

    const tr = pick.closest('tr');
    const cells = tr ? Array.from(tr.children) : [];
    const aIdx = cells.indexOf(pick);
    const cellTxt = (idx) => (idx >= 0 && idx < cells.length ? (cells[idx].textContent || '').replace(/\s+/g, ' ').trim() : '');

    const xepLoaiIdAttr = (pick.getAttribute('xep_loai_id') || '').trim();
    const xepLoaiAttr = (pick.getAttribute('xep_loai') || '').trim();
    const xepLoaiCell = aIdx >= 0 && cells.length > aIdx + 5 ? cellTxt(cells.length - 2) : '';
    const xepLoaiId = (xepLoaiIdAttr && xepLoaiIdAttr !== '0')
      ? xepLoaiIdAttr
      : mapXepLoaiToId(xepLoaiAttr || xepLoaiCell);

    const row = {
      chitietId: (pick.getAttribute('chitiet_id') || '').trim(),
      tenBai: (pick.getAttribute('noi_dung') || '').replace(/\s+/g, ' ').trim(),
      ppct: (pick.getAttribute('tiet_ppct') || (aIdx >= 0 ? cellTxt(aIdx + 3) : '')).trim(),
      nhanXet: (pick.getAttribute('nhan_xet') || '').replace(/\s+/g, ' ').trim(),
      xepLoaiId,
      diem: (pick.getAttribute('diem') || '').trim(),
      kiemTraMieng: (pick.getAttribute('kiem_tra_mieng') || '').replace(/\s+/g, ' ').trim(),
      soLuongNghi: (pick.getAttribute('soluong_nghi') || pick.getAttribute('so_luong_nghi') || '0').trim(),
    };
    return { htmlText, row, deleteEndpoint };
  }

  async function findCachedSdbChitietId(lop, tuan, thuNum, buoi, tiet, monHint, ppctHint) {
    try {
      const st = await new Promise((resolve) => {
        if (typeof chrome !== 'undefined' && chrome.storage?.local) {
          chrome.storage.local.get(['sdbSignedData'], (d) => resolve(d || {}));
        } else {
          resolve({});
        }
      });
      const lessons = Array.isArray(st?.sdbSignedData?.lessons) ? st.sdbSignedData.lessons : [];
      const lopU = String(lop || '').trim().toUpperCase();
      const tStr = String(tiet || '').replace(/\D/g, '');
      const thuStr = String(thuNum || '');
      const buoiN = normalizeBuoiNum(buoi);
      const match = lessons.find((ls) => {
        if (!ls || !ls.chitietId || ls.chitietId === '0') return false;
        if (String(ls.lop || '').trim().toUpperCase() !== lopU) return false;
        const lsW = String(ls.weekKey || ls.weekLabel || '').replace(/\D/g, '');
        if (lsW && lsW !== tuan) return false;
        const lsThu = String(ls.thu || '').replace(/\D/g, '');
        if (lsThu && lsThu !== thuStr) return false;
        const lsTiet = String(ls.tietTkb || '').replace(/\D/g, '');
        const lsBuoi = normalizeBuoiNum(ls.tietTkb || '');
        if (lsTiet === tStr && (!buoiN || !lsBuoi || lsBuoi === buoiN)) return true;
        const ppctStr = String(ppctHint || '').replace(/\D/g, '');
        if (ppctStr && String(ls.ppctRaw || '').replace(/\D/g, '') === ppctStr && normVn(ls.mon || '') === normVn(monHint || '')) return true;
        return false;
      });
      return match ? String(match.chitietId).trim() : '';
    } catch (_) {
      return '';
    }
  }

  async function getSingleSdbLessonDetail(payload) {
    const origin = getOrigin();
    const { token, uid, year, classes } = await getAuthContext();
    if (!token) {
      return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu.' };
    }
    const lop = String(payload.lop || '').trim();
    const tuan = String(payload.tuan || '').replace(/\D/g, '') || '1';
    const thuNum = parseInt(payload.thuNum || '0', 10) || 2;
    const tiet = String(payload.tiet || '').replace(/\D/g, '');
    const buoi = String(payload.buoi || '1');
    const clsObj = findClassObj(classes, lop);
    if (!clsObj || !clsObj.id) {
      return { ok: false, error: `Không tìm thấy lớp "${lop}".` };
    }
    const capHoc = String(clsObj.cap_hoc || clsObj.capHoc || '2');
    const { row } = await fetchSdbRowInfo(
      origin, token, uid, year, capHoc, clsObj, tuan, thuNum, buoi, tiet,
      payload.mon || '', payload.ppct || ''
    );
    if (!row) {
      return { ok: false, error: 'Không tìm thấy chi tiết tiết đã ký trên SĐB.' };
    }
    return { ok: true, detail: row };
  }

  async function deleteSingleSdbLesson(payload) {
    const origin = getOrigin();
    const { token, uid, year, classes } = await getAuthContext();
    if (!token) {
      return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu. Hãy đăng nhập ở tab "vnEdu" trước.' };
    }
    const lop = String(payload.lop || '').trim();
    const tuan = String(payload.tuan || '').replace(/\D/g, '') || '1';
    const thuNum = parseInt(payload.thuNum || '0', 10) || 2;
    const tiet = String(payload.tiet || '').replace(/\D/g, '');
    const buoi = String(payload.buoi || '1');
    const clsObj = findClassObj(classes, lop);
    if (!clsObj || !clsObj.id) {
      return { ok: false, error: `Không tìm thấy ID của lớp "${lop}".` };
    }
    const capHoc = String(clsObj.cap_hoc || clsObj.capHoc || '2');

    let chitietId = String(payload.chitietId || '').trim();
    let detectedEndpoint = '';
    const fetched = await fetchSdbRowInfo(
      origin, token, uid, year, capHoc, clsObj, tuan, thuNum, buoi, tiet,
      payload.mon || '', payload.ppct || ''
    );
    detectedEndpoint = fetched.deleteEndpoint || '';
    if (!chitietId && fetched.row?.chitietId) {
      chitietId = fetched.row.chitietId;
    }
    if (!chitietId) {
      chitietId = await findCachedSdbChitietId(
        lop, tuan, thuNum, buoi, tiet, payload.mon || '', payload.ppct || ''
      );
    }
    if (!chitietId) {
      return { ok: false, error: `Không tìm thấy mã tiết đã ký trên SĐB vnEdu (Lớp ${lop}, Tuần ${tuan}, Thứ ${thuNum}, Tiết ${tiet}). Hãy bấm Làm mới hoặc Mở SĐB lớp.` };
    }

    const candidates = [
      detectedEndpoint,
      'app.sodaubai.serv.so_dau_bai.delete',
      'app.sodaubai.serv.so_dau_bai.deleteChiTiet',
      'app.sodaubai.serv.so_dau_bai.xoaChiTiet',
      'app.sodaubai.serv.so_dau_bai.del',
      'app.sodaubai.serv.so_dau_bai.xoa',
    ].filter((v, idx, arr) => v && arr.indexOf(v) === idx);

    let lastErr = '';
    const uidPart = uid ? `&my_user_id=${encodeURIComponent(String(uid))}` : '';
    for (const ep of candidates) {
      const delUrl = `${origin}/v5/?call=${encodeURIComponent(ep)}&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}${uidPart}`;
      const body = new URLSearchParams({
        my_token: token,
        app_nam_hoc: year,
        ...(uid ? { my_user_id: String(uid) } : {}),
        id: chitietId,
        chitiet_id: chitietId,
        cap_hoc: capHoc,
        lop_hoc_id: String(clsObj.id),
        tuan_hoc: tuan,
        thu: String(thuNum),
        buoi_hoc: buoi,
        tiet: tiet || '1',
      });
      try {
        const resp = await fetch(delUrl, {
          method: 'POST',
          credentials: 'include',
          headers: {
            'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
            'X-Requested-With': 'XMLHttpRequest',
          },
          body: body.toString(),
        });
        const txt = await resp.text();
        let parsed = null;
        try { parsed = JSON.parse(txt); } catch (_) {}
        if (resp.ok && parsed && (parsed.success === true || parsed.status === 1 || parsed.code === 1 || parsed.ok === true)) {
          return { ok: true, message: `Đã xóa tiết SĐB lớp ${lop} - Tiết ${tiet}` };
        }
        if (parsed?.message || parsed?.msg || parsed?.error) {
          lastErr = parsed.message || parsed.msg || parsed.error;
        }
      } catch (_) {}
    }

    return {
      ok: false,
      error: lastErr || 'vnEdu chưa cho phép xóa tự động tiết này, hãy bấm Mở SĐB lớp để xóa trực tiếp.',
    };
  }

  async function searchStudentsOnline(pattern, lopHint, fieldHint) {
    const searchField = String(fieldHint || 'all').trim() || 'all';
    const origin = getOrigin();
    const { info, token, uid, year, classes } = await getAuthContext();
    if (!token) {
      return {
        ok: false,
        error: 'Chưa kết nối phiên đăng nhập vnEdu. Hãy mở tab vnEdu và đăng nhập trước.',
      };
    }
    const q = String(pattern || '').trim();
    if (!q) {
      return { ok: false, error: 'Vui lòng nhập tên học sinh cần tìm.' };
    }

    const siteId = String(info.truongId || window.phpviet_site_id || '').trim();
    let rows = [];

    // 1. Try vnEdu edu.hoc_sinh.search (supports aRoot / data / rows / result) — only for all/name/code
    if (searchField === 'all' || searchField === 'name' || searchField === 'code') {
    try {
      const qs = new URLSearchParams({
        call: 'edu.hoc_sinh.search',
        _dc: String(Date.now()),
        ...(uid ? { my_user_id: String(uid) } : {}),
        ...(siteId ? { site_id: siteId } : {}),
        nam_hoc: year,
        app_nam_hoc: year,
        my_token: token,
        pattern: q,
        query: q,
        page: '1',
        start: '0',
        limit: '200',
      });
      const resp = await fetch(`${origin}/v5/?${qs.toString()}`, {
        credentials: 'include',
        headers: { 'X-Requested-With': 'XMLHttpRequest' },
      });
      if (resp.ok) {
        const text = await resp.text();
        try {
          const json = JSON.parse(text);
          rows = extractList(json);
        } catch (_) {}
      }
    } catch (_) {}
    }

    // 2. Fallback: query edu.hoc_sinh.getHocSinh directly by class (proven working API on vnEdu v5)
    if (rows.length === 0 && classes.length > 0) {
      const qNorm = normVn(q);
      const targetClasses = [];
      if (lopHint) {
        const matchedCls = findClassObj(classes, lopHint);
        if (matchedCls) targetClasses.push(matchedCls);
      }
      if (targetClasses.length === 0) {
        // Also check if q itself matches a class name, otherwise scan classes
        const byCls = findClassObj(classes, q);
        if (byCls) {
          targetClasses.push(byCls);
        } else {
          targetClasses.push(...classes.slice(0, 30));
        }
      }

      let cursor = 0;
      const found = [];
      const workers = Array.from({ length: Math.min(6, targetClasses.length) }, async () => {
        while (cursor < targetClasses.length) {
          const cls = targetClasses[cursor++];
          if (!cls || !cls.id) continue;
          const tenLop = String(cls.tenLop || cls.name || cls.ten_lop || cls.lop || '').trim();
          try {
            const qs2 = new URLSearchParams({
              call: 'edu.hoc_sinh.getHocSinh',
              nam_hoc: year,
              app_nam_hoc: year,
              my_token: token,
              lop_hoc_id: String(cls.id),
              lop_id: String(cls.id),
              page: '1',
              start: '0',
              limit: '200',
              ...(uid ? { my_user_id: String(uid) } : {}),
            });
            const r2 = await fetch(`${origin}/v5/?${qs2.toString()}`, {
              credentials: 'include',
              headers: { 'X-Requested-With': 'XMLHttpRequest' },
            });
            if (!r2.ok) continue;
            const d2 = JSON.parse(await r2.text());
            const list2 = extractList(d2);
            for (const item of list2) {
              if (!item || typeof item !== 'object') continue;
              const fullName = String(
                item.full_name ||
                  item.ho_va_ten ||
                  item.ho_ten ||
                  item.ten_hoc_sinh ||
                  item.name ||
                  `${item.ho_dem || item.ho || ''} ${item.ten || ''}`
              )
                .replace(/\s+/g, ' ')
                .trim();
              const gtRaw = normVn(item.gioi_tinh || item.ten_gioi_tinh || item.sex || item.gender || '');
              const gtText = (gtRaw === '0' || gtRaw === 'nu' || gtRaw === 'female' || gtRaw === 'f')
                ? 'nu'
                : ((gtRaw === '1' || gtRaw === 'nam' || gtRaw === 'male' || gtRaw === 'm') ? 'nam' : gtRaw);
              const btRaw = normVn(item.ban_tru || item.is_ban_tru || item.hs_ban_tru || item.loai_cu_tru_text || '');
              const btText = (btRaw && btRaw !== '0' && btRaw !== 'false' && btRaw !== 'khong' && btRaw !== 'ngoai tru')
                ? `${btRaw} ban tru`
                : btRaw;
              const searchable = normVn([
                fullName,
                tenLop,
                item.ma_hoc_sinh,
                item.ma_hs,
                item.student_code,
                item.ngay_sinh_text,
                item.ngay_sinh,
                item.birthday,
                item.dob,
                gtText,
                item.dan_toc,
                item.ten_dan_toc,
                item.so_dinh_danh_ca_nhan,
                item.so_dinh_danh,
                item.ma_dinh_danh,
                item.citizen_id,
                item.cccd,
                item.so_cmnd,
                item.cmt,
                item.sll_mobile,
                item.so_dien_thoai_lien_lac,
                item.sdt_lien_lac,
                item.dien_thoai_lien_lac,
                item.dien_thoai_gia_dinh,
                item.dien_thoai_phu_huynh,
                item.dien_thoai,
                item.sdt,
                item.so_dien_thoai,
                item.dia_chi,
                item.dia_chi2,
                item.cho_o_hien_nay,
                item.cho_o_hien_tai,
                item.ho_khau,
                item.noi_sinh,
                item.ho_ten_bo,
                item.ho_ten_cha,
                item.ten_bo,
                item.ten_cha,
                item.dien_thoai_bo,
                item.dien_thoai_cha,
                item.sdt_bo,
                item.ho_ten_me,
                item.ten_me,
                item.dien_thoai_me,
                item.sdt_me,
                item.ho_ten_nguoi_giam_ho,
                item.nguoi_giam_ho,
                item.dien_thoai_nguoi_giam_ho,
                btText,
              ].filter(Boolean).join(' '));
              const fName = normVn(fullName);
              const fClass = normVn(tenLop);
              const fAddr = normVn(
                item.dia_chi || item.cho_o_hien_nay || item.cho_o_hien_tai ||
                item.ho_khau || item.dia_chi2 || ''
              );
              const fPhone = normVn([
                item.sll_mobile, item.so_dien_thoai_lien_lac, item.sdt_lien_lac,
                item.dien_thoai_lien_lac, item.dien_thoai_gia_dinh, item.dien_thoai_phu_huynh,
                item.dien_thoai, item.sdt, item.so_dien_thoai,
                item.dien_thoai_bo, item.dien_thoai_cha, item.sdt_bo,
                item.dien_thoai_me, item.sdt_me, item.dien_thoai_nguoi_giam_ho,
              ].filter(Boolean).join(' '));
              const fDob = normVn([
                item.ngay_sinh_text, item.ngay_sinh, item.birthday, item.dob,
              ].filter(Boolean).join(' '));
              const fParents = normVn([
                item.ho_ten_bo, item.ho_ten_cha, item.ten_bo, item.ten_cha,
                item.ho_ten_me, item.ten_me,
                item.ho_ten_nguoi_giam_ho, item.nguoi_giam_ho,
              ].filter(Boolean).join(' '));
              const fCode = normVn([
                item.ma_hoc_sinh, item.ma_hs, item.student_code,
                item.so_dinh_danh_ca_nhan, item.so_dinh_danh, item.ma_dinh_danh,
                item.citizen_id, item.cccd, item.so_cmnd, item.cmt,
              ].filter(Boolean).join(' '));
              const fEthnic = normVn([item.dan_toc, item.ten_dan_toc].filter(Boolean).join(' '));
              const isBoardingFlag = Boolean(btRaw && btRaw !== '0' && btRaw !== 'false' && btRaw !== 'khong' && btRaw !== 'ngoai tru');

              const qTokens = qNorm.split(/\s+/).filter(Boolean);
              let matched = false;
              if (qTokens.length > 0) {
                if (searchField === 'name') matched = qTokens.every((tk) => fName.includes(tk));
                else if (searchField === 'className') matched = qTokens.every((tk) => fClass.includes(tk));
                else if (searchField === 'address') matched = qTokens.every((tk) => fAddr.includes(tk));
                else if (searchField === 'phone') matched = qTokens.every((tk) => fPhone.includes(tk));
                else if (searchField === 'dob') matched = qTokens.every((tk) => fDob.includes(tk));
                else if (searchField === 'parents') matched = qTokens.every((tk) => fParents.includes(tk));
                else if (searchField === 'code') matched = qTokens.every((tk) => fCode.includes(tk));
                else if (searchField === 'ethnic') matched = qTokens.every((tk) => fEthnic.includes(tk));
                else if (searchField === 'gender') matched = qTokens.every((tk) => gtText.includes(tk));
                else if (searchField === 'boarding') {
                  if (qTokens.some((tk) => tk === 'khong' || tk === 'ngoai' || tk === '0')) matched = !isBoardingFlag;
                  else matched = isBoardingFlag;
                } else {
                  matched = qTokens.every((tk) => searchable.includes(tk));
                }
              }
              if (matched) {
                found.push(
                  Object.assign({}, item, {
                    full_name: fullName,
                    ten_lop: item.ten_lop || tenLop,
                    lop_hoc_id: item.lop_hoc_id || String(cls.id),
                    pupil_id: item.pupil_id || item.hoc_sinh_id || item.id || '',
                  })
                );
              }
            }
          } catch (_) {}
        }
      });
      await Promise.all(workers);
      rows = found.slice(0, 60);
    }

    return { ok: true, items: rows };
  }

  async function getStudentDetailOnline(payload) {
    const origin = getOrigin();
    const { info, token, uid, year } = await getAuthContext();
    if (!token) {
      return {
        ok: false,
        error: 'Chưa kết nối phiên đăng nhập vnEdu. Hãy mở tab vnEdu và đăng nhập trước.',
      };
    }
    const pupilId = String(
      payload.pupil_id || payload.id || payload.hoc_sinh_id || ''
    ).trim();
    const siteId = String(
      payload.site_id || info.truongId || window.phpviet_site_id || ''
    ).trim();
    const tinhId = String(payload.tinh_id || info.tinhId || '53').trim();
    if (!pupilId) {
      return { ok: false, error: 'Thiếu mã học sinh (pupil_id) từ vnEdu.' };
    }

    const fetchCall = async (callName) => {
      const qs = new URLSearchParams({
        call: callName,
        _dc: String(Date.now()),
        ...(uid ? { my_user_id: String(uid) } : {}),
        nam_hoc: year,
        app_nam_hoc: year,
        my_token: token,
        pupil_id: pupilId,
        hoc_sinh_id: pupilId,
        ...(siteId ? { site_id: siteId } : {}),
        ...(tinhId ? { tinh_id: tinhId } : {}),
        page: '1',
        start: '0',
        limit: '25',
      });
      try {
        const r = await fetch(`${origin}/v5/?${qs.toString()}`, {
          credentials: 'include',
          headers: { 'X-Requested-With': 'XMLHttpRequest' },
        });
        if (!r.ok) return null;
        return JSON.parse(await r.text());
      } catch (_) {
        return null;
      }
    };

    const [infoRes, htrlRes, ktRes, klRes] = await Promise.all([
      fetchCall('edu.hoc_sinh.getInfoByPupilId'),
      fetchCall('edu.hoc_sinh.getQuatrinhHTRL'),
      fetchCall('edu.hoc_sinh.getThongtinKhenthuong'),
      fetchCall('edu.hoc_sinh.getThongtinKyluat'),
    ]);

    const infoList = extractList(infoRes);
    let rawInfo =
      infoList.length > 0
        ? infoList[0]
        : infoRes?.data && typeof infoRes.data === 'object' && !Array.isArray(infoRes.data)
          ? infoRes.data
          : infoRes && typeof infoRes === 'object'
            ? infoRes
            : {};
    const mergedInfo = Object.assign(
      {},
      payload || {},
      rawInfo && typeof rawInfo === 'object' ? rawInfo : {}
    );

    const resolveStudentPhotoUrl = (obj) => {
      if (!obj || typeof obj !== 'object') return '';
      const priorityKeys = [
        'avatar',
        'anh_dai_dien',
        'anh',
        'anh_hs',
        'hinh_anh',
        'photo',
        'avatar_url',
        'image_url',
        'url_anh',
        'link_anh',
        'path_anh',
        'image',
        'img',
      ];
      let rawVal = '';
      for (const k of priorityKeys) {
        const v = obj[k];
        if (typeof v === 'string' && v.trim() && v.trim() !== 'null') {
          rawVal = v.trim();
          break;
        }
      }
      if (!rawVal) {
        for (const [k, v] of Object.entries(obj)) {
          if (
            typeof v === 'string' &&
            v.trim() &&
            /(avatar|anh|photo|image|img)/i.test(k) &&
            (/\.(jpg|jpeg|png|webp|gif)(\?|$)/i.test(v) ||
              /^https?:\/\//i.test(v) ||
              /^data:image\//i.test(v) ||
              v.includes('<img'))
          ) {
            rawVal = v.trim();
            break;
          }
        }
      }
      if (!rawVal) return '';
      if (rawVal.includes('<img')) {
        const m = rawVal.match(/src=["']([^"']+)["']/i);
        if (m && m[1]) rawVal = m[1].trim();
      }
      if (/^data:image\//i.test(rawVal)) return rawVal;
      if (/^https?:\/\//i.test(rawVal)) return rawVal;
      if (rawVal.startsWith('//')) return `${window.location.protocol}${rawVal}`;
      if (rawVal.startsWith('/')) return `${origin}${rawVal}`;
      return `${origin}/${rawVal.replace(/^\/+/, '')}`;
    };

    const fetchPhotoAsDataUri = async (url) => {
      if (!url) return '';
      if (/^data:image\//i.test(url)) return url;
      try {
        const ctrl = new AbortController();
        const timer = setTimeout(() => ctrl.abort(), 5000);
        const resp = await fetch(url, {
          credentials: 'include',
          signal: ctrl.signal,
        });
        clearTimeout(timer);
        if (!resp.ok) return '';
        const ct = (resp.headers.get('content-type') || '').toLowerCase();
        if (ct && !ct.includes('image') && !ct.includes('octet-stream')) {
          return '';
        }
        const blob = await resp.blob();
        if (!blob || blob.size < 64 || blob.size > 4 * 1024 * 1024) return '';
        return await new Promise((resolve) => {
          const reader = new FileReader();
          reader.onloadend = () =>
            resolve(typeof reader.result === 'string' ? reader.result : '');
          reader.onerror = () => resolve('');
          reader.readAsDataURL(blob);
        });
      } catch (_) {
        return '';
      }
    };

    const photoUrl = resolveStudentPhotoUrl(mergedInfo);
    const photoDataUri = await fetchPhotoAsDataUri(photoUrl);

    return {
      ok: true,
      info: mergedInfo,
      photoUrl,
      photoDataUri,
      htrl: extractList(htrlRes),
      khenThuong: extractList(ktRes),
      kyLuat: extractList(klRes),
    };
  }


  async function getSmartCaInfoMobile() {
    const origin = getOrigin();
    const { info, token, uid, year } = await getAuthContext();
    const st = await storageGet(['dntSmartCaConfig', 'loginInfo']);
    const saved = st.dntSmartCaConfig && typeof st.dntSmartCaConfig === 'object' ? st.dntSmartCaConfig : {};
    const isValidSeri = (val) => {
      const s = String(val || '').trim();
      return s.length >= 16 && !s.includes('@') && /^[0-9a-fA-F-]+$/.test(s);
    };
    const cachedAcc = String(saved.smartcaaccount || '').trim();
    const cachedSeri = isValidSeri(saved.smartcaseri) ? String(saved.smartcaseri).trim() : '';
    let smartcaaccount = '';
    let smartcaseri = '';
    let smartcaid = '';
    let vaiTroId = '';
    let ownerName = '';
    let validRange = '';
    const giaoVienId = String(
      (st.loginInfo && st.loginInfo.giaoVienId) ||
        info.giaoVienId ||
        window.phpviet_gv_id ||
        window.__autoGiaoVienId ||
        uid ||
        ''
    ).trim();

    const pickDeep = (obj, found = { userid: '', seri: '', certId: '', vaiTroId: '', ownerName: '', validRange: '' }) => {
      if (!obj || typeof obj !== 'object') return found;
      if (Array.isArray(obj)) {
        // Ưu tiên chứng thư mặc định (mac_dinh == 1)
        const sorted = [...obj].sort((a, b) => {
          const ma = a && (a.mac_dinh === 1 || a.mac_dinh === '1' || a.mac_dinh === true) ? 0 : 1;
          const mb = b && (b.mac_dinh === 1 || b.mac_dinh === '1' || b.mac_dinh === true) ? 0 : 1;
          return ma - mb;
        });
        for (const it of sorted) pickDeep(it, found);
        return found;
      }
      if (!found.userid && obj.tai_khoan_ks && String(obj.tai_khoan_ks).trim() !== 'null') {
        found.userid = String(obj.tai_khoan_ks).trim();
      }
      if (!found.seri && obj.seri && isValidSeri(obj.seri)) {
        found.seri = String(obj.seri).trim();
      }
      if (!found.certId && (obj.tai_khoan_ks || obj.seri) && obj.id !== undefined && obj.id !== null && String(obj.id).trim() !== '' && String(obj.id).trim() !== '0') {
        found.certId = String(obj.id).trim();
      }
      if (!found.vaiTroId && obj.vai_tro_id !== undefined && obj.vai_tro_id !== null && String(obj.vai_tro_id).trim() !== '') {
        found.vaiTroId = String(obj.vai_tro_id).trim();
      }
      if (!found.ownerName && obj.ten_tai_khoan_ks && String(obj.ten_tai_khoan_ks).trim() !== 'null') {
        found.ownerName = String(obj.ten_tai_khoan_ks).trim();
      }
      if (!found.validRange && obj.ngay_hieu_luc && String(obj.ngay_hieu_luc).trim() !== 'null') {
        found.validRange = String(obj.ngay_hieu_luc).trim();
      }
      for (const [k, v] of Object.entries(obj)) {
        if (v && typeof v === 'object') {
          pickDeep(v, found);
        } else if (v !== null && v !== undefined) {
          const s = String(v).trim();
          if (!s || s === String(uid) || s === 'null' || s === 'undefined') continue;
          const kl = k.toLowerCase();
          if (/^0\d{11}$/.test(s) && !/id_truong|school|lop|folder|file/.test(kl)) {
            if (!found.userid) found.userid = s;
          } else if (
            !found.userid &&
            /^(?:tai_khoan_ks|userid|user_id_smartca|smartca_user|smartca_id|smartcaaccount|smartca_account|username_smartca|cccd|cmnd|mst|so_cccd|so_dinh_danh|ma_thue_bao|thue_bao|tai_khoan_smartca|account_smartca)$/.test(kl)
          ) {
            found.userid = s;
          } else if (
            !found.userid &&
            /^\d{9,12}$/.test(s) &&
            /smartca|kyso|cccd|cmnd|thue_bao|account|tai_khoan/.test(kl)
          ) {
            found.userid = s;
          }
          if (
            !found.seri &&
            isValidSeri(s) &&
            (/^(?:seri|serial|serial_number|serialnumber|cert_serial|certserial|serial_cts|so_seri|credential_id|smartcaseri|smartca_seri)$/.test(kl) ||
              (/^[0-9a-f]{24,64}$/i.test(s) && !/token|hash|sign|session|md5|sha/.test(kl)))
          ) {
            found.seri = s;
          }
        }
      }
      return found;
    };

    // 1) Gọi đúng API checkCredentials&type=0&not_all=1 của vnEdu trước (ưu tiên nguồn chính thức)
    if ((!smartcaaccount || !smartcaseri) && token) {
      const variants = [
        `call=app.kyso.serv.base.checkCredentials&type=0&not_all=1&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`,
        `call=app.kyso.serv.base.checkCredentials&type=smartca&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`,
        `call=app.kyso.serv.base.checkCredentials&type=1&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`,
        `call=app.kyso.serv.base.checkCredentials&type=2&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`,
        `call=app.kyso.serv.base.checkCredentials&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`,
      ];
      for (const q of variants) {
        if (smartcaaccount && smartcaseri) break;
        try {
          const body = new URLSearchParams({ my_token: token, my_user_id: String(uid || ''), app_nam_hoc: year });
          const resp = await fetch(`${origin}/v5/?${q}`, {
            method: 'POST',
            credentials: 'include',
            headers: { 'Accept': 'application/json, text/javascript, */*; q=0.01', 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest' },
            body: body.toString(),
          });
          if (!resp.ok) continue;
          const txt = await resp.text();
          let j = null;
          try { j = JSON.parse(txt); } catch (_) {}
          if (j) {
            const got = pickDeep(j);
            if (!smartcaaccount && got.userid) smartcaaccount = got.userid;
            if (!smartcaseri && got.seri) smartcaseri = got.seri;
            if (!smartcaid && got.certId) smartcaid = got.certId;
            if (!vaiTroId && got.vaiTroId) vaiTroId = got.vaiTroId;
            if (!ownerName && got.ownerName) ownerName = got.ownerName;
            if (!validRange && got.validRange) validRange = got.validRange;
          }
        } catch (_) {}
      }
    }

    // 2) Fallback: Quét localStorage / sessionStorage của trình duyệt vnEdu
    if (!smartcaaccount || !smartcaseri) {
      const scanStore = (store) => {
        if (!store) return;
        try {
          for (let i = 0; i < store.length; i++) {
            const k = String(store.key(i) || '');
            const v = String(store.getItem(k) || '').trim();
            if (!v) continue;
            if (!smartcaaccount && /smartca.*user|user.*smartca|kyso.*user|smartca.*acc|cccd/i.test(k) && /^[0-9A-Za-z._-]{6,32}$/.test(v) && v !== String(uid) && !v.includes('@')) {
              smartcaaccount = v;
            }
            if (!smartcaseri && /smartca.*seri|seri.*smartca|kyso.*seri|cert.*seri/i.test(k) && isValidSeri(v)) {
              smartcaseri = v;
            }
            if (v.startsWith('{') && v.endsWith('}')) {
              try {
                const got = pickDeep(JSON.parse(v));
                if (!smartcaaccount && got.userid) smartcaaccount = got.userid;
                if (!smartcaseri && got.seri) smartcaseri = got.seri;
                if (!ownerName && got.ownerName) ownerName = got.ownerName;
                if (!validRange && got.validRange) validRange = got.validRange;
              } catch (_) {}
            }
          }
        } catch (_) {}
      };
      scanStore(window.localStorage);
      scanStore(window.sessionStorage);
    }

    if (!smartcaaccount && cachedAcc && !cachedAcc.includes('@')) smartcaaccount = cachedAcc;
    if (!smartcaseri && cachedSeri) smartcaseri = cachedSeri;
    if (!smartcaid && saved.smartcaid) smartcaid = String(saved.smartcaid).trim();
    if (!vaiTroId && saved.vaiTroId) vaiTroId = String(saved.vaiTroId).trim();
    if (!ownerName && saved.ownerName) ownerName = String(saved.ownerName).trim();
    if (!validRange && saved.validRange) validRange = String(saved.validRange).trim();

    if (smartcaaccount && smartcaseri) {
      try {
        if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
          chrome.storage.local.set({ dntSmartCaConfig: { smartcaaccount, smartcaseri, smartcaid, vaiTroId, ownerName, validRange } });
        }
      } catch (_) {}
    }

    return {
      ok: true,
      smartcaaccount,
      smartcaseri,
      smartcaid,
      id: smartcaid,
      vaiTroId,
      tai_khoan_ks: smartcaaccount,
      seri: smartcaseri,
      ownerName,
      ten_tai_khoan_ks: ownerName,
      validRange,
      ngay_hieu_luc: validRange,
      giaoVienId,
      myUserId: String(uid || ''),
      namHoc: year,
    };
  }

  async function listSoDiemTongHop(payload) {
    const origin = getOrigin();
    const { info, token, uid, year } = await getAuthContext();
    if (!token) {
      return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu. Hãy đăng nhập ở tab "vnEdu" trước.' };
    }
    const gvId = String(payload.giaoVienId || info.giaoVienId || window.phpviet_gv_id || uid || '').trim();
    const qs = new URLSearchParams({
      call: 'app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachSoDiemTongHop',
      _dc: String(Date.now()),
      my_user_id: String(uid || ''),
      app_nam_hoc: year,
      my_token: token,
      object_type: String(payload.objectType || '33'),
      khoi_hoc_id: String(payload.khoiHocId || '0'),
      lop_id: String(payload.lopId || '0'),
      cap_hoc: String(payload.capHoc || '2'),
      diem_truong_id: String(payload.diemTruongId || '0'),
      hoc_ky: String(payload.hocKy ?? '0'),
      giao_vien_id: gvId,
      trang_thai_ky: String(payload.trangThaiKy ?? '1'),
      role: String(payload.role ?? '1'),
      page: String(payload.page || '1'),
      start: String(payload.start || '0'),
      limit: String(payload.limit || '50'),
    });
    const resp = await fetch(`${origin}/v5/?${qs.toString()}`, {
      credentials: 'include',
      headers: { 'X-Requested-With': 'XMLHttpRequest' },
    });
    const txt = await resp.text();
    let json = null;
    try { json = JSON.parse(txt); } catch (_) {}
    if (!resp.ok || !json) {
      return { ok: false, error: `Không tải được danh sách Sổ điểm tổng hợp (HTTP ${resp.status}).` };
    }
    let items = extractList(json);
    // Không ghi đè dntSmartCaConfig bằng user_kyso/email_kyso của dòng danh sách (email_kyso không phải Serial CTS)
    const detectedAcc = '';
    const detectedSeri = '';
    if (String(payload.role ?? '1') === '2') {
      const myNameNorm = normVn(info.teacherName || info.fullName || info.hoTen || '');
      items = items.filter((it) => {
        if (!it || typeof it !== 'object') return true;
        const g = String(
          it.gvcn_id ?? it.giao_vien_chu_nhiem_id ?? it.chu_nhiem_id ?? it.id_gvcn ?? it.gv_chu_nhiem_id ?? ''
        ).trim();
        if (gvId && g && g !== '0' && g !== gvId && g !== String(uid || '')) return false;
        const gName = normVn(it.gvcn_name || '');
        if (myNameNorm && gName && gName !== myNameNorm) return false;
        return true;
      });
    }
    const total = Number(json.total ?? json.totalCount ?? json.data?.total ?? items.length) || items.length;
    return {
      ok: true,
      items,
      total,
      giaoVienId: gvId,
      namHoc: year,
      smartcaaccount: detectedAcc,
      smartcaseri: detectedSeri,
    };
  }

  async function getFilesKySoSmartCa(payload) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu.' };
    const isCheckMode = payload.check !== undefined && payload.check !== null && String(payload.check).trim() !== '';
    if (!isCheckMode) {
      try {
        const capUrl = `${origin}/v5/?call=app.kyso.serv.file.checkDungLuongHss&my_token=${encodeURIComponent(token)}&my_user_id=${encodeURIComponent(String(uid || ''))}&app_nam_hoc=${encodeURIComponent(year)}`;
        const capResp = await fetch(capUrl, {
          method: 'GET',
          credentials: 'include',
          headers: { 'X-Requested-With': 'XMLHttpRequest' },
        });
        const capTxt = await capResp.text();
        let capJson = null;
        try { capJson = JSON.parse(capTxt); } catch (_) {}
        if (capJson && (capJson.success === false || capJson.success === 0 || capJson.success === '0')) {
          return {
            ok: false,
            error: capJson.msg || capJson.message || 'Dung lượng lưu trữ hồ sơ số không đủ.',
            raw: capJson,
          };
        }
      } catch (_) {}
    }
    const listId = Array.isArray(payload.listId) ? payload.listId : [];
    const params = {
      my_token: token,
      my_user_id: String(uid || ''),
      app_nam_hoc: year,
      list_id: JSON.stringify(listId),
    };
    if (isCheckMode) {
      params.check = String(payload.check).trim();
    }
    params.role = String(payload.role ?? '1');
    params.object_type = String(payload.objectType || '33');
    const smartcaaccount = String(payload.smartcaaccount || '').trim();
    if (isCheckMode && smartcaaccount) {
      params.smartcaaccount = smartcaaccount;
    }
    const body = new URLSearchParams(params);
    const url = `${origin}/v5/?call=app.kyso.hocba.serv.smartca.getFileKySoSmartCa&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const resp = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: { 'Accept': 'application/json, text/javascript, */*; q=0.01', 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest' },
      body: body.toString(),
    });
    const txt = await resp.text();
    let json = null;
    try { json = JSON.parse(txt); } catch (_) {}
    if (!resp.ok || !json) {
      return { ok: false, error: `Lỗi lấy danh sách file ký số (HTTP ${resp.status}).` };
    }
    if (json.success === false || json.success === 0 || json.success === '0') {
      return {
        ok: false,
        error: json.msg || json.message || json.error || 'Không lấy được file ký số SmartCA.',
        raw: json,
      };
    }
    let files = extractList(json);
    if (files.length === 0 && json && typeof json === 'object') {
      const alt = json.list_file || json.dataKy || json.files || json.data?.list_file || json.data?.dataKy || json.data?.files;
      if (Array.isArray(alt)) files = alt;
    }
    return { ok: true, files, raw: json, rawText: txt.slice(0, 300) };
  }

  async function hashFileSmartCa(payload) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu.' };
    const smartcaaccount = String(payload.smartcaaccount || '').trim();
    const smartcaseri = String(payload.smartcaseri || '').trim();
    if (smartcaaccount || smartcaseri) {
      try {
        chrome.storage.local.set({ dntSmartCaConfig: { smartcaaccount, smartcaseri } });
      } catch (_) {}
    }
    const yearNum = Number(year) || new Date().getFullYear();
    const dataKy = (Array.isArray(payload.dataKy) ? payload.dataKy : []).map((item) => {
      if (!item || typeof item !== 'object') return item;
      return {
        id: String(item.id ?? ''),
        version: String(item.version ?? '1'),
        itype: String(item.itype || 'pdf'),
        nam_hoc: Number(item.nam_hoc) || yearNum,
      };
    });
    const body = new URLSearchParams({
      my_token: token,
      my_user_id: String(uid || ''),
      app_nam_hoc: year,
      'data[dataKy]': JSON.stringify(dataKy),
      'data[role]': String(payload.role ?? '1'),
      smartcaaccount,
      smartcaseri,
    });
    const url = `${origin}/v5/?call=app.kyso.hocba.serv.smartca.hashFile&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const ctrl = typeof AbortController !== 'undefined' ? new AbortController() : null;
    const timer = ctrl ? setTimeout(() => { try { ctrl.abort(); } catch (_) {} }, 30000) : null;
    let resp;
    try {
      resp = await fetch(url, {
        method: 'POST',
        credentials: 'include',
        signal: ctrl ? ctrl.signal : undefined,
        headers: { 'Accept': 'application/json, text/javascript, */*; q=0.01', 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest' },
        body: body.toString(),
      });
    } catch (fetchErr) {
      if (timer) clearTimeout(timer);
      const isAbort = fetchErr && (fetchErr.name === 'AbortError' || String(fetchErr).includes('Abort'));
      return { ok: false, error: isAbort ? 'Quá thời gian chờ máy chủ vnEdu tạo mã băm (30s).' : `Lỗi kết nối khi tạo mã băm: ${fetchErr?.message || fetchErr}` };
    }
    if (timer) clearTimeout(timer);
    const txt = await resp.text();
    let json = null;
    try { json = JSON.parse(txt); } catch (_) {}
    const msgNorm = normVn(json?.message || json?.msg || json?.error || '');
    const stNorm = String(json?.status ?? '').trim().toLowerCase();
    const hasErrKeyword = !/khong\s+(co\s+)?loi/.test(msgNorm) && /(loi|that bai|khong thanh cong|khong tim thay|chua cau hinh|het han|khong hop le|invalid|failed|error)/.test(msgNorm);
    const hasErr =
      !json ||
      json.success === false ||
      json.success === 'false' ||
      json.success === 0 ||
      json.success === '0' ||
      json.status === false ||
      json.status === 'false' ||
      json.status === 0 ||
      json.status === '0' ||
      stNorm === 'error' ||
      stNorm === 'fail' ||
      (typeof json.code === 'number' && json.code !== 0 && json.code !== 200) ||
      Boolean(json.error) ||
      (json.data && typeof json.data === 'object' && !Array.isArray(json.data) && (json.data.success === false || json.data.status === false || Boolean(json.data.error))) ||
      hasErrKeyword;
    const ok = resp.ok && !hasErr;
    const errMsg = json?.message || json?.msg || json?.error || (!ok ? txt.slice(0, 220) : '');
    return { ok: Boolean(ok), data: json, error: errMsg, rawText: txt.slice(0, 300) };
  }

  async function signHashSmartCa(payload) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu.' };
    const smartcaaccount = String(payload.smartcaaccount || '').trim();
    const smartcaseri = String(payload.smartcaseri || '').trim();
    const rawItems = Array.isArray(payload.data) ? payload.data : [];
    if (rawItems.length === 0) return { ok: false, error: 'Không có dữ liệu hash để gửi ký số.' };
    const fallbackRole = payload.role !== undefined && payload.role !== null && String(payload.role).trim() !== ''
      ? Number(payload.role)
      : null;
    const items = rawItems.map((it) => {
      if (!it || typeof it !== 'object') return it;
      const copy = { ...it };
      if ((copy.role === undefined || copy.role === null || copy.role === '') && fallbackRole !== null && !Number.isNaN(fallbackRole)) {
        copy.role = fallbackRole;
      }
      return copy;
    });
    const body = new URLSearchParams({
      my_token: token,
      my_user_id: String(uid || ''),
      app_nam_hoc: year,
      data: JSON.stringify(items),
      smartcaaccount,
      smartcaseri,
    });
    const url = `${origin}/v5/?call=app.kyso.hocba.serv.smartca.sign&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const resp = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: { 'Accept': 'application/json, text/javascript, */*; q=0.01', 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest' },
      body: body.toString(),
    });
    const txt = await resp.text();
    let json = null;
    try { json = JSON.parse(txt); } catch (_) {}
    const rawMsg = String(
      json?.msg || json?.message || json?.error ||
      json?.data?.msg || json?.data?.message || json?.data?.error || ''
    ).trim();
    const msgNorm = normVn(rawMsg);
    const stNorm = String(json?.status ?? '').trim().toLowerCase();
    const hasErrKeyword = !/khong\s+(co\s+)?loi/.test(msgNorm) && /(loi|that bai|khong thanh cong|khong tim thay|chua cau hinh|het han|khong hop le|tu choi|sai mat khau|chua dang ky|invalid|failed|error|timeout)/.test(msgNorm);
    const hasErr =
      !json ||
      json.success === false ||
      json.success === 'false' ||
      json.success === 0 ||
      json.success === '0' ||
      json.status === false ||
      json.status === 'false' ||
      json.status === 0 ||
      json.status === '0' ||
      stNorm === 'error' ||
      stNorm === 'fail' ||
      (typeof json.code === 'number' && json.code !== 0 && json.code !== 200) ||
      Boolean(json.error) ||
      (json.data && typeof json.data === 'object' && !Array.isArray(json.data) && (
        json.data.success === false ||
        json.data.success === 0 ||
        json.data.status === false ||
        json.data.status === 0 ||
        Boolean(json.data.error)
      )) ||
      hasErrKeyword;
    const ok = resp.ok && !hasErr;
    const errMsg = rawMsg || (!ok ? (txt.slice(0, 220) || `Lỗi gửi ký số SmartCA (HTTP ${resp.status}).`) : '');
    return { ok: Boolean(ok), data: json, message: rawMsg, error: errMsg, rawText: txt.slice(0, 300) };
  }

  async function checkFileKySoSmartCa(payload) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu.' };
    const body = new URLSearchParams({
      my_token: token,
      my_user_id: String(uid || ''),
      app_nam_hoc: year,
      id: String(payload.id || ''),
    });
    const url = `${origin}/v5/?call=app.kyso.hocba.serv.smartca.checkFileKySo&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const resp = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: { 'Accept': 'application/json, text/javascript, */*; q=0.01', 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest' },
      body: body.toString(),
    });
    const txt = await resp.text();
    let json = null;
    try { json = JSON.parse(txt); } catch (_) {}
    return { ok: resp.ok, data: json, raw: txt };
  }

  async function updateStatusFileKySoSmartCa(payload) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu.' };
    const listId = Array.isArray(payload.listId) ? payload.listId : [];
    const body = new URLSearchParams({
      my_token: token,
      my_user_id: String(uid || ''),
      app_nam_hoc: year,
      list_id: JSON.stringify(listId),
      check: String(payload.check ?? '1'),
      role: String(payload.role ?? '1'),
      smartcaaccount: String(payload.smartcaaccount || '').trim(),
    });
    const url = `${origin}/v5/?call=app.kyso.hocba.serv.smartca.UpdatedStatusFileKySoSmartCa&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const resp = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: { 'Accept': 'application/json, text/javascript, */*; q=0.01', 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest' },
      body: body.toString(),
    });
    const txt = await resp.text();
    let json = null;
    try { json = JSON.parse(txt); } catch (_) {}
    const ok = resp.ok && json && json.success !== false;
    return { ok: Boolean(ok), data: json, error: json?.message || json?.msg || '' };
  }


  async function checkDanhSachKyMonPhu(payload) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu.' };
    const id = String(payload.id || '').trim();
    const lopHocId = String(payload.lopHocId || payload.lop_hoc_id || '0').trim();
    if (!id) return { ok: false, error: 'Thiếu ID hồ sơ.' };

    const items = [];
    const pageLimit = 500;
    for (let pg = 1; pg <= 5; pg++) {
      const qs = new URLSearchParams({
        call: 'app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachKyMonPhu',
        _dc: String(Date.now()),
        my_user_id: String(uid || ''),
        app_nam_hoc: year,
        my_token: token,
        id,
        lop_hoc_id: lopHocId,
        page: String(pg),
        start: String((pg - 1) * pageLimit),
        limit: String(pageLimit),
      });
      const resp = await fetch(`${origin}/v5/?${qs.toString()}`, {
        credentials: 'include',
        headers: { 'X-Requested-With': 'XMLHttpRequest' },
      });
      const txt = await resp.text();
      let json = null;
      try { json = JSON.parse(txt); } catch (_) {}
      if (!resp.ok || !json) {
        if (pg === 1) {
          return { ok: false, error: `Không kiểm tra được GV môn phụ (HTTP ${resp.status}).` };
        }
        break;
      }
      const pageItems = extractList(json);
      if (!pageItems.length) break;
      items.push(...pageItems);
      const total = Number(json?.total ?? json?.totalCount ?? 0);
      if (pageItems.length < pageLimit || (total > 0 && items.length >= total)) break;
    }
    let signedCount = 0;
    const unsignedSubjects = [];
    const unsignedTeachers = [];
    const seenUnsignedTeacherNorm = new Set();
    const stripHtml = (v) => String(v || '').replace(/<[^>]*>/g, ' ').replace(/\s+/g, ' ').trim();
    for (const row of items) {
      if (!row || typeof row !== 'object') continue;
      const rawStatus = row.status;
      const ttk =
        row.trang_thai_ky ??
        row.trang_thai ??
        row.status ??
        row.da_ky ??
        row.tinh_trang ??
        row.trang_thai_text ??
        row.trang_thai_ky_so;
      const ttkStr = normVn(stripHtml(ttk));
      const ngayKy = stripHtml(
        row.ngay_ky || row.thoi_gian_ky || row.signed_at || row.ngay_ky_so || ''
      );
      const chuKy = stripHtml(row.chu_ky || row.nguoi_ky_so || row.file_ky || '');
      const monName = stripHtml(
        row.ten_mon_hoc || row.ten_mon || row.mon || row.subject || row.full_name || row.ten_gv || 'Môn'
      );
      const explicitlyUnsigned =
        rawStatus === 0 ||
        rawStatus === '0' ||
        rawStatus === false ||
        ttkStr.includes('chua ky') ||
        row.da_ky === 0 ||
        row.da_ky === '0' ||
        row.da_ky === false ||
        row.is_signed === false ||
        row.is_signed === 0;
      const isSigned =
        !explicitlyUnsigned &&
        (rawStatus === 1 ||
          rawStatus === '1' ||
          rawStatus === true ||
          ttk === 2 ||
          ttk === '2' ||
          ttk === true ||
          row.da_ky === 1 ||
          row.da_ky === '1' ||
          row.da_ky === true ||
          row.is_signed === true ||
          row.is_signed === 1 ||
          row.ky_so === 1 ||
          row.ky_so === '1' ||
          row.ky_so === true ||
          ttkStr.includes('da ky') ||
          ngayKy.length > 0 ||
          chuKy.length > 0);
      row.__dnt_signed = isSigned;
      if (isSigned) {
        signedCount++;
      } else {
        unsignedSubjects.push(monName);
        const gvName = stripHtml(
          row.full_name || row.ten_gv || row.giao_vien || row.ho_ten || monName
        );
        const gvNorm = normVn(gvName);
        if (gvName && !seenUnsignedTeacherNorm.has(gvNorm)) {
          seenUnsignedTeacherNorm.add(gvNorm);
          unsignedTeachers.push(gvName);
        }
      }
    }
    const total = items.length;
    const unsignedCount = unsignedSubjects.length;
    return {
      ok: true,
      id,
      items,
      total,
      signedCount,
      unsignedCount,
      unsignedSubjects,
      unsignedTeachers,
      readyForGvcn: total > 0 && unsignedCount === 0,
    };
  }


  // =========================================================================
  // SỔ CHỦ NHIỆM - KẾ HOẠCH THÁNG / SƠ KẾT GVCN (API trực tiếp + tính tuần theo LBG)
  // =========================================================================
  const SOKET_DEFAULTS = {
    tuTuan: 1,
    denTuan: 4,
    xepLoaiChung: 'Tốt',
    min_di_muon: 0, max_di_muon: 3,
    min_bo_tiet: 0, max_bo_tiet: 1,
    min_chuan_bi: 0, max_chuan_bi: 2,
    min_duoi_5: 0, max_duoi_5: 3,
    min_yeu_kem: 0, max_yeu_kem: 1,
    min_thai_do: 0, max_thai_do: 2,
    min_diem_tot: 3, max_diem_tot: 7,
    min_viec_tot: 2, max_viec_tot: 6,
    min_khen: 1, max_khen: 5,
    min_phe_binh: 0, max_phe_binh: 4,
    min_tiet_trong: 0, max_tiet_trong: 2,
    min_tu_quan: 0, max_tu_quan: 3,
  };

  function skRandInt(min, max) {
    let mn = parseInt(min, 10);
    let mx = parseInt(max, 10);
    if (isNaN(mn)) mn = 0;
    if (isNaN(mx)) mx = mn;
    if (mn > mx) { const tmp = mn; mn = mx; mx = tmp; }
    return Math.floor(Math.random() * (mx - mn + 1)) + mn;
  }

  function skParseDateMs(raw) {
    if (!raw) return NaN;
    if (typeof raw === 'number' && raw > 1e11) return raw;
    const str = String(raw).trim();
    const mIso = str.match(/^(\d{4})-(\d{1,2})-(\d{1,2})/);
    if (mIso) return Date.UTC(+mIso[1], +mIso[2] - 1, +mIso[3]);
    const mVn = str.match(/(\d{1,2})[\/\-.](\d{1,2})[\/\-.](\d{2,4})/);
    if (mVn) {
      let y = +mVn[3];
      if (y < 100) y += 2000;
      return Date.UTC(y, +mVn[2] - 1, +mVn[1]);
    }
    return NaN;
  }

  function skFmtDdMm(ms) {
    if (!ms || isNaN(ms)) return '';
    const d = new Date(ms);
    const dd = String(d.getUTCDate()).padStart(2, '0');
    const mm = String(d.getUTCMonth() + 1).padStart(2, '0');
    return `${dd}/${mm}`;
  }

  async function resolveSchoolWeeksForSoKet(origin, token, uid, year) {
    const st = await storageGet(['schoolWeeks', 'lbgKhdhData']);
    let weeks = Array.isArray(st.schoolWeeks)
      ? st.schoolWeeks
      : (Array.isArray(st.schoolWeeks?.weeks) ? st.schoolWeeks.weeks : []);

    // Nếu chưa có trong storage, gọi trực tiếp PPCT tuần từ vnEdu
    if ((!weeks || weeks.length === 0) && token) {
      for (const cap of [2, 3, 1]) {
        try {
          const qs = new URLSearchParams({
            call: 'edu.phan_phoi_chuong_trinh_tuan.getList',
            _dc: String(Date.now()),
            my_user_id: String(uid || ''),
            app_nam_hoc: String(year),
            my_token: token,
            nam_hoc: String(year),
            cap: String(cap),
            page: '1',
            start: '0',
            limit: '100',
          });
          const resp = await fetch(`${origin}/v5/?${qs.toString()}`, { credentials: 'include' });
          if (!resp.ok) continue;
          const j = await resp.json();
          const arr = extractList(j);
          if (arr.length > 0) {
            weeks = arr
              .map((w) => {
                const tuan = parseInt(String(w.tuan || w.tuan_hoc || w.ten_tuan || w.id || '').replace(/\D/g, ''), 10);
                const sMs = skParseDateMs(w.tu_ngay || w.ngay_bat_dau || w.start_date || w.tuNgay);
                const eMs = skParseDateMs(w.den_ngay || w.ngay_ket_thuc || w.end_date || w.denNgay);
                if (!tuan || isNaN(sMs)) return null;
                return {
                  tuan,
                  startMs: sMs,
                  endMs: isNaN(eMs) ? sMs + 5 * 86400000 : eMs,
                  tuNgay: skFmtDdMm(sMs),
                  denNgay: skFmtDdMm(isNaN(eMs) ? sMs + 5 * 86400000 : eMs),
                };
              })
              .filter(Boolean);
            if (weeks.length > 0) break;
          }
        } catch (_) {}
      }
    }

    // Fallback: dựng danh sách tuần từ ngày học thực tế trong LBG
    if ((!weeks || weeks.length === 0) && Array.isArray(st.lbgKhdhData?.lessons)) {
      const byW = new Map();
      for (const l of st.lbgKhdhData.lessons) {
        const wn = parseInt(String(l.weekKey || l.tuan || '').replace(/\D/g, ''), 10);
        const dMs = skParseDateMs(l.ngayFull || l.ngay);
        if (!wn || isNaN(dMs)) continue;
        const cur = byW.get(wn) || { tuan: wn, minMs: dMs, maxMs: dMs };
        if (dMs < cur.minMs) cur.minMs = dMs;
        if (dMs > cur.maxMs) cur.maxMs = dMs;
        byW.set(wn, cur);
      }
      weeks = Array.from(byW.values())
        .sort((a, b) => a.tuan - b.tuan)
        .map((x) => {
          const d = new Date(x.minMs);
          const dow = d.getUTCDay(); // 0=CN, 1=T2..6=T7
          const monOffset = dow === 0 ? -6 : 1 - dow;
          const startMs = x.minMs + monOffset * 86400000;
          const endMs = startMs + 5 * 86400000;
          return {
            tuan: x.tuan,
            startMs,
            endMs,
            tuNgay: skFmtDdMm(startMs),
            denNgay: skFmtDdMm(endMs),
          };
        });
    }

    return (weeks || [])
      .map((w) => {
        const tuan = parseInt(String(w.tuan || w.week || w.id || '').replace(/\D/g, ''), 10);
        const startMs = typeof w.startMs === 'number' ? w.startMs : skParseDateMs(w.tuNgay || w.tu_ngay);
        const endMs = typeof w.endMs === 'number' ? w.endMs : (isNaN(startMs) ? NaN : startMs + 5 * 86400000);
        if (!tuan || isNaN(startMs)) return null;
        return {
          tuan,
          startMs,
          endMs: isNaN(endMs) ? startMs + 5 * 86400000 : endMs,
          tuNgay: w.tuNgay || skFmtDdMm(startMs),
          denNgay: w.denNgay || skFmtDdMm(isNaN(endMs) ? startMs + 5 * 86400000 : endMs),
        };
      })
      .filter(Boolean)
      .sort((a, b) => a.tuan - b.tuan);
  }

  function computeLbgMonthWeeks(schoolWeeks, requestedMonth) {
    // Dùng UTC +7h (giờ Việt Nam) để tính ngày hiện tại ổn định
    const nowLocalMs = Date.now() + 7 * 3600 * 1000;
    const nowDate = new Date(nowLocalMs);
    const todayUtcMs = Date.UTC(nowDate.getUTCFullYear(), nowDate.getUTCMonth(), nowDate.getUTCDate());
    const nowHourVn = nowDate.getUTCHours();

    const byMonth = new Map();
    let currentWeekObj = null;
    for (const w of schoolWeeks) {
      // Thứ 5 của tuần (startMs + 3 ngày) quyết định tuần thuộc tháng nào (khớp 100% kế hoạch tháng vnEdu)
      const midMs = w.startMs + 3 * 86400000;
      const m = new Date(midMs).getUTCMonth() + 1;
      if (!byMonth.has(m)) byMonth.set(m, []);
      byMonth.get(m).push({ ...w, month: m });
      if (todayUtcMs >= w.startMs && todayUtcMs <= w.endMs + 86400000) {
        currentWeekObj = { ...w, month: m };
      }
    }

    let thang = parseInt(requestedMonth, 10) || 0;
    if (thang < 1 || thang > 12) {
      thang = currentWeekObj ? currentWeekObj.month : (nowDate.getUTCMonth() + 1);
    }

    let list = byMonth.get(thang) || [];
    // Nếu không có dữ liệu LBG cho tháng này (VD chưa đồng bộ), suy 4 tuần cơ bản
    const fromLbg = list.length > 0;
    if (!fromLbg) {
      const y = nowDate.getUTCFullYear();
      const firstDay = Date.UTC(y, thang - 1, 1);
      const lastDay = Date.UTC(y, thang, 0);
      const tmp = [];
      let cur = firstDay;
      let idx = 1;
      while (cur <= lastDay && idx <= 5) {
        const d = new Date(cur);
        const dow = d.getUTCDay();
        const mon = cur + (dow === 0 ? -6 : 1 - dow) * 86400000;
        const sat = mon + 5 * 86400000;
        const midM = new Date(mon + 3 * 86400000).getUTCMonth() + 1;
        if (midM === thang && !tmp.some((x) => x.startMs === mon)) {
          tmp.push({
            tuan: idx,
            startMs: mon,
            endMs: sat,
            tuNgay: skFmtDdMm(mon),
            denNgay: skFmtDdMm(sat),
            month: thang,
          });
          idx++;
        }
        cur += 7 * 86400000;
      }
      list = tmp;
    }

    const weeks = list.map((w, i) => {
      // Hết tuần: đã qua ngày kết thúc (Chủ nhật / tuần sau) HOẶC đang là ngày Thứ 7 từ 12:00 trưa trở đi
      const isEnded = todayUtcMs > w.endMs || (todayUtcMs === w.endMs && nowHourVn >= 12);
      const isCurrent = todayUtcMs >= w.startMs && todayUtcMs <= w.endMs + 86400000;
      return {
        weekInMonth: i + 1,
        tuanHoc: w.tuan,
        tuNgay: w.tuNgay || skFmtDdMm(w.startMs),
        denNgay: w.denNgay || skFmtDdMm(w.endMs),
        startMs: w.startMs,
        endMs: w.endMs,
        isEnded,
        isCurrent,
      };
    });

    return {
      thang,
      fromLbg,
      totalWeeksInMonth: weeks.length,
      weeks,
      availableMonths: Array.from(byMonth.keys()),
    };
  }

  async function resolveHomeroomClass(origin, token, uid, year, preferredLopId) {
    const { info, classes } = await getAuthContext();
    const extraSt = await storageGet(['schoolClassesInfo', 'savedConfig']);
    const scInfo = extraSt.schoolClassesInfo || {};
    const savedCfg = extraSt.savedConfig || {};
    const homeroomClasses = Array.isArray(scInfo.homeroomClasses) ? scInfo.homeroomClasses : [];
    const allClasses = Array.isArray(scInfo.classes) && scInfo.classes.length > 0 ? scInfo.classes : (classes || []);

    const myName = normVn(
      info.hoTen || savedCfg.tenGiaoVien || info.teacherName || info.fullName || info.userName || ''
    );
    const myUidStr = String(uid || info.myUserId || '').trim();
    const myGvIdStr = String(info.giaoVienId || info.gvId || window.phpviet_gv_id || '').trim();

    if (preferredLopId) {
      const found = allClasses.find((c) => String(c.id || c.lop_hoc_id || '') === String(preferredLopId));
      return {
        isGvcn: true,
        lopHocId: String(preferredLopId),
        lopName: found ? String(found.tenLop || found.ten_lop || found.name || '') : '',
      };
    }

    // 1. Ưu tiên tuyệt đối: schoolClassesInfo.homeroomClasses đã quét chuẩn từ vnEdu
    if (homeroomClasses.length > 0) {
      const firstHr = homeroomClasses[0];
      const lid = String(firstHr.id || firstHr.lop_hoc_id || '').trim();
      const lname = String(firstHr.tenLop || firstHr.ten_lop || firstHr.name || '').trim();
      if (lid) {
        return { isGvcn: true, lopHocId: lid, lopName: lname };
      }
      if (lname) {
        const matched = findClassObj(allClasses, lname);
        if (matched && matched.id) {
          return { isGvcn: true, lopHocId: String(matched.id), lopName: String(matched.tenLop || lname) };
        }
      }
    }

    // 2. Lớp chủ nhiệm cấu hình thủ công trong savedConfig.chuNhiemLop
    const cfgHrRaw = String(savedCfg.chuNhiemLop || '').trim();
    if (cfgHrRaw) {
      const firstToken = cfgHrRaw.split(/[,;\s]+/).map((x) => x.trim()).filter(Boolean)[0] || '';
      if (firstToken) {
        const matched = findClassObj(allClasses, firstToken);
        if (matched && matched.id) {
          return { isGvcn: true, lopHocId: String(matched.id), lopName: String(matched.tenLop || firstToken) };
        }
      }
    }

    const matchTeacher = (c) => {
      if (!c || typeof c !== 'object') return false;
      const ids = [
        c.gvcnId, c.gvcn2Id, c.chu_nhiem_id, c.chu_nhiem2_id,
        c.gv_id, c.gvcn_id, c.giao_vien_cn_id, c.gv_chu_nhiem_id,
        c.giao_vien_id, c.giao_vien_chu_nhiem_id, c.user_id_gvcn,
      ].map((x) => String(x || '').trim()).filter(Boolean);
      if (myGvIdStr && ids.includes(myGvIdStr)) return true;
      if (myUidStr && ids.includes(myUidStr)) return true;
      const gvName = normVn(
        c.tenGvcn || c.ten_gvcn || c.gvcn_name || c.giao_vien_chu_nhiem || c.gvcn || c.ho_ten_gvcn || c.full_name || ''
      );
      if (myName && gvName && (gvName === myName || gvName.includes(myName) || myName.includes(gvName))) return true;
      return false;
    };

    // 3. Quét danh sách lớp đã cache với đúng key (gvcnId, gvcn2Id, tenGvcn)
    const cachedPick = allClasses.find(matchTeacher);
    if (cachedPick && (cachedPick.id || cachedPick.lop_hoc_id)) {
      return {
        isGvcn: true,
        lopHocId: String(cachedPick.id || cachedPick.lop_hoc_id),
        lopName: String(cachedPick.tenLop || cachedPick.ten_lop || cachedPick.name || ''),
      };
    }

    // 4. Gọi trực tiếp edu.lop_hoc.getLop và app.sochunhiem.serv.lop.getLopHocByCondition
    const fetchArr = async (qsObj) => {
      try {
        const resp = await fetch(`${origin}/v5/?${new URLSearchParams(qsObj).toString()}`, { credentials: 'include' });
        if (!resp.ok) return [];
        const txt = (await resp.text()).trim();
        if (!txt || (txt[0] !== '{' && txt[0] !== '[')) return [];
        return extractList(JSON.parse(txt));
      } catch (_) {
        return [];
      }
    };

    const liveLop = await fetchArr({
      call: 'edu.lop_hoc.getLop',
      nam_hoc: String(year),
      _dc: String(Date.now()),
      my_user_id: myUidStr,
      app_nam_hoc: String(year),
      my_token: token,
      page: '1',
      start: '0',
      limit: '10000',
    });
    const pickLive = liveLop.find(matchTeacher);
    if (pickLive && (pickLive.id || pickLive.lop_hoc_id)) {
      return {
        isGvcn: true,
        lopHocId: String(pickLive.id || pickLive.lop_hoc_id),
        lopName: String(pickLive.ten_lop || pickLive.tenLop || pickLive.name || ''),
      };
    }

    const scnList = await fetchArr({
      call: 'app.sochunhiem.serv.lop.getLopHocByCondition',
      caps: '(2,3)',
      mau: 'thcs',
      _dc: String(Date.now()),
      my_user_id: myUidStr,
      app_nam_hoc: String(year),
      my_token: token,
      diem_truong_id: '0',
      khoi_id: '0',
      cuoi_cap: '0',
      page: '1',
      start: '0',
      limit: '500',
    });
    const pickScn = scnList.find(matchTeacher) || (scnList.length === 1 ? scnList[0] : null);
    if (pickScn && (pickScn.id || pickScn.lop_hoc_id)) {
      return {
        isGvcn: true,
        lopHocId: String(pickScn.id || pickScn.lop_hoc_id),
        lopName: String(pickScn.ten_lop || pickScn.tenLop || pickScn.name || pickScn.lop || ''),
      };
    }

    return { isGvcn: false, lopHocId: '', lopName: '' };
  }

  async function fetchSoKetDanhMucThang(origin, token, uid, year, lopHocId) {
    try {
      const qs = new URLSearchParams({
        call: 'app.sochunhiem.serv.lop.getListDanhMucThang',
        type: '1',
        lop_hoc_id: String(lopHocId),
        _dc: String(Date.now()),
        my_user_id: String(uid || ''),
        app_nam_hoc: String(year),
        my_token: token,
        page: '1',
        start: '0',
        limit: '25',
      });
      const resp = await fetch(`${origin}/v5/?${qs.toString()}`, { credentials: 'include' });
      if (!resp.ok) return [];
      const txt = (await resp.text()).trim();
      if (!txt || (txt[0] !== '[' && txt[0] !== '{')) return [];
      const parsed = JSON.parse(txt);
      const arr = Array.isArray(parsed) ? parsed : (parsed?.data || parsed?.rows || []);
      return Array.isArray(arr)
        ? arr
            .map((x) => ({ id: parseInt(x.id, 10), ten: String(x.ten || x.name || `Tháng ${x.id}`) }))
            .filter((x) => !isNaN(x.id))
        : [];
    } catch (_) {
      return [];
    }
  }

  async function loadKeHoachThangData(origin, token, uid, year, lopHocId, thang) {
    const winId = 'dnt_ke_hoach_thang';
    const paramsObj = {
      my_token: token,
      my_user_id: String(uid || ''),
      app_nam_hoc: String(year),
      winid: winId,
      lop_hoc_id: String(lopHocId),
      thang: String(thang),
    };
    const postUrl = `${origin}/v5/?load=app.sochunhiem.serv.keHoachThang&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    let html = '';
    let lastStatus = 0;

    // 1. Thử POST form-urlencoded (chuẩn ExtJS/jQuery khi truyền token trong body)
    try {
      const resp = await fetch(postUrl, {
        method: 'POST',
        credentials: 'include',
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
          'X-Requested-With': 'XMLHttpRequest',
        },
        body: new URLSearchParams(paramsObj).toString(),
      });
      lastStatus = resp.status;
      if (resp.ok) html = await resp.text();
    } catch (_) {}

    // 2. Fallback GET nếu POST trả rỗng hoặc thiếu table.hang_tuan
    if (!html || (html.indexOf('hang_tuan') === -1 && html.indexOf('noi_dung') === -1)) {
      try {
        const getQs = new URLSearchParams({
          load: 'app.sochunhiem.serv.keHoachThang',
          ...paramsObj,
        });
        const resp2 = await fetch(`${origin}/v5/?${getQs.toString()}`, {
          method: 'GET',
          credentials: 'include',
          headers: { 'X-Requested-With': 'XMLHttpRequest' },
        });
        lastStatus = resp2.status;
        if (resp2.ok) {
          const h2 = await resp2.text();
          if (h2 && h2.length > html.length) html = h2;
        }
      } catch (_) {}
    }

    if (!html || html.length < 50) {
      return { ok: false, error: lastStatus ? `HTTP ${lastStatus} khi tải Kế hoạch tháng ${thang}` : 'Phản hồi Kế hoạch tháng rỗng hoặc hết phiên đăng nhập.' };
    }

    const doc = new DOMParser().parseFromString(html, 'text/html');

    // 1. Trích xuất nguyên bản nội dung Kế hoạch tháng (textarea[name='noi_dung']) — tuyệt đối không sửa
    let noiDungHtml = '';
    let foundNoiDungField = false;
    const ndEl =
      doc.querySelector('textarea[name="noi_dung"]') ||
      doc.querySelector('textarea[name="noi_dung:html"]') ||
      doc.querySelector('textarea#noi_dung') ||
      doc.querySelector('textarea[name*="noi_dung"]');
    if (ndEl) {
      foundNoiDungField = true;
      noiDungHtml = ndEl.value != null ? ndEl.value : (ndEl.textContent || '');
    }

    // 2. Trích xuất chuẩn từ <table class="hang_tuan"> (input[name="muc_id"] + input[name="tuan-1..5"])
    const existingRows = {}; // { [mucId]: { muc_id, 'tuan-1': val, ... } }
    const rowLabels = {};
    let maxFormWeek = 0;

    const readInputVal = (el) => {
      if (!el) return '';
      if (el.tagName === 'SELECT') {
        const selOpt = el.querySelector('option[selected]') || el.options[el.selectedIndex];
        return String(selOpt ? selOpt.value : (el.value || '')).trim();
      }
      if (el.tagName === 'TEXTAREA') {
        return String(el.value != null ? el.value : (el.textContent || '')).trim();
      }
      const attrVal = el.getAttribute('value');
      return String(attrVal != null ? attrVal : (el.value || '')).trim();
    };

    const hangTuanRows = doc.querySelectorAll('table.hang_tuan tr');
    hangTuanRows.forEach((tr) => {
      const mucInp = tr.querySelector('input[name="muc_id"]');
      if (!mucInp) return;
      const mucId = parseInt(readInputVal(mucInp), 10);
      if (isNaN(mucId) || mucId < 1) return;
      if (!existingRows[mucId]) existingRows[mucId] = { muc_id: String(mucId) };
      if (!rowLabels[mucId]) {
        const tds = Array.from(tr.querySelectorAll('td, th'));
        for (const td of tds) {
          if (td.querySelector('input[name^="tuan-"], select[name^="tuan-"], textarea[name^="tuan-"]')) continue;
          const txt = (td.textContent || '').replace(/\s+/g, ' ').trim();
          if (txt && !/^\d+[.)]?$/.test(txt) && txt.length >= 3) {
            rowLabels[mucId] = txt;
            break;
          }
        }
      }
      tr.querySelectorAll('input[name^="tuan-"], select[name^="tuan-"], textarea[name^="tuan-"]').forEach((inp) => {
        const nm = inp.getAttribute('name') || '';
        const wm = nm.match(/^tuan-(\d+)$/);
        if (!wm) return;
        const wn = parseInt(wm[1], 10);
        if (wn > maxFormWeek) maxFormWeek = wn;
        existingRows[mucId][nm] = readInputVal(inp);
      });
    });

    // 3. Fallback: nếu bản vnEdu khác dùng name="data[M][col]"
    if (Object.keys(existingRows).length < 10) {
      const fields = doc.querySelectorAll('input[name^="data["], select[name^="data["], textarea[name^="data["]');
      fields.forEach((el) => {
        const nm = el.getAttribute('name') || '';
        const m = nm.match(/^data\[(\d+)\]\[([^\]]+)\]$/);
        if (!m) return;
        const mucId = parseInt(m[1], 10);
        const colKey = m[2];
        if (!existingRows[mucId]) existingRows[mucId] = { muc_id: String(mucId) };
        existingRows[mucId][colKey] = readInputVal(el);
        const wm = colKey.match(/^tuan-(\d+)$/);
        if (wm) {
          const wn = parseInt(wm[1], 10);
          if (wn > maxFormWeek) maxFormWeek = wn;
        }
      });
    }

    const hasTableFields = Object.keys(existingRows).length >= 10;

    return {
      ok: true,
      foundNoiDungField,
      noiDungHtml,
      existingRows,
      rowLabels,
      hasTableFields,
      maxFormWeek: maxFormWeek || 5,
    };
  }

  function isSoKetWeekFilled(existingRows, weekIdx) {
    const colKey = `tuan-${weekIdx}`;
    let filledCount = 0;
    let hasXepLoai = false;
    for (let m = 1; m <= 13; m++) {
      const row = existingRows[m];
      const v = row && row[colKey] != null ? String(row[colKey]).trim() : '';
      if (v !== '') {
        filledCount++;
        if (m === 13) hasXepLoai = true;
      }
    }
    return filledCount >= 7 || (hasXepLoai && filledCount >= 4);
  }

  async function getSoKetGvcnStatus(payload = {}) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) {
      return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu.' };
    }

    const cls = await resolveHomeroomClass(origin, token, uid, year, payload.lopHocId || '');
    if (!cls.isGvcn || !cls.lopHocId) {
      return {
        ok: true,
        isGvcn: false,
        lopHocId: '',
        lopName: '',
        thang: parseInt(payload.thang, 10) || (new Date().getMonth() + 1),
        totalWeeksInMonth: 0,
        weeks: [],
        missingEndedWeeks: [],
        missingEndedWeekNums: [],
        filledWeekNums: [],
      };
    }

    const [schoolWeeks, availableMonths] = await Promise.all([
      resolveSchoolWeeksForSoKet(origin, token, uid, year),
      fetchSoKetDanhMucThang(origin, token, uid, year, cls.lopHocId),
    ]);
    const monthInfo = computeLbgMonthWeeks(schoolWeeks, payload.thang);
    let apiThang = monthInfo.thang;
    if (availableMonths.length > 0 && !availableMonths.some((m) => m.id === apiThang)) {
      if (apiThang === 6 && availableMonths.some((m) => m.id === 15)) {
        apiThang = 15;
      }
    }
    const loaded = await loadKeHoachThangData(origin, token, uid, year, cls.lopHocId, apiThang);
    if (!loaded.ok) {
      return { ok: false, error: loaded.error };
    }

    const weeksWithStatus = monthInfo.weeks.map((w) => {
      const isFilled = isSoKetWeekFilled(loaded.existingRows, w.weekInMonth);
      const isCompletedLbg = Boolean(w.isEnded);
      return { ...w, isFilled, isCompletedLbg };
    });

    const completedWeeks = weeksWithStatus.filter((w) => w.isCompletedLbg);
    const missingEndedWeeks = weeksWithStatus.filter((w) => w.isCompletedLbg && !w.isFilled);
    const filledWeekNums = weeksWithStatus.filter((w) => w.isFilled).map((w) => w.weekInMonth);

    return {
      ok: true,
      isGvcn: true,
      lopHocId: cls.lopHocId,
      lopName: cls.lopName,
      thang: monthInfo.thang,
      fromLbg: monthInfo.fromLbg,
      totalWeeksInMonth: weeksWithStatus.length,
      weeks: weeksWithStatus,
      completedWeekNums: completedWeeks.map((w) => w.weekInMonth),
      missingEndedWeeks,
      missingEndedWeekNums: missingEndedWeeks.map((w) => w.weekInMonth),
      filledWeekNums,
      availableMonths: availableMonths || [],
      apiThang,
      maxFormWeek: loaded.maxFormWeek || 5,
      hasNoiDung: Boolean(loaded.noiDungHtml && loaded.noiDungHtml.trim().length > 0),
      noiDungHtml: loaded.noiDungHtml || '',
      existingRows: loaded.existingRows || {},
      rowLabels: loaded.rowLabels || {},
    };
  }

  async function autoFillSoKetGvcn(payload = {}) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) {
      return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu. Hãy đăng nhập trước.' };
    }

    const st = await storageGet(['soKetConfigV2']);
    const cfg = Object.assign({}, SOKET_DEFAULTS, st.soKetConfigV2 || {}, payload.config || {});

    const cls = await resolveHomeroomClass(origin, token, uid, year, payload.lopHocId || '');
    if (!cls.isGvcn || !cls.lopHocId) {
      return { ok: false, error: 'Không tìm thấy lớp chủ nhiệm của tài khoản hiện tại.' };
    }

    const [schoolWeeks, availableMonths] = await Promise.all([
      resolveSchoolWeeksForSoKet(origin, token, uid, year),
      fetchSoKetDanhMucThang(origin, token, uid, year, cls.lopHocId),
    ]);
    const monthInfo = computeLbgMonthWeeks(schoolWeeks, payload.thang);
    let apiThang = monthInfo.thang;
    if (availableMonths.length > 0 && !availableMonths.some((m) => m.id === apiThang)) {
      if (apiThang === 6 && availableMonths.some((m) => m.id === 15)) {
        apiThang = 15;
      }
    }
    const loaded = await loadKeHoachThangData(origin, token, uid, year, cls.lopHocId, apiThang);
    if (!loaded.ok) {
      return { ok: false, error: loaded.error };
    }
    if (!loaded.hasTableFields || !loaded.foundNoiDungField) {
      return {
        ok: false,
        error: 'Không đọc được đầy đủ biểu mẫu Kế hoạch tháng từ vnEdu (đã hủy lưu để bảo toàn kế hoạch gốc).',
      };
    }

    const totalWeeks = Math.max(1, Math.min(5, monthInfo.totalWeeksInMonth || 4));
    const onlyEmpty = payload.onlyEmpty !== false;

    let targetWeeks = [];
    if (Array.isArray(payload.targetWeeks) && payload.targetWeeks.length > 0) {
      targetWeeks = payload.targetWeeks
        .map((n) => parseInt(n, 10))
        .filter((n) => n >= 1 && n <= totalWeeks);
    } else if (payload.onlyEndedMissing === true) {
      targetWeeks = monthInfo.weeks
        .filter((w) => w.isEnded && (!onlyEmpty || !isSoKetWeekFilled(loaded.existingRows, w.weekInMonth)))
        .map((w) => w.weekInMonth);
    } else {
      const tu = Math.max(1, Math.min(totalWeeks, parseInt(cfg.tuTuan, 10) || 1));
      const den = Math.max(1, Math.min(totalWeeks, parseInt(cfg.denTuan, 10) || totalWeeks));
      const sW = Math.min(tu, den);
      const eW = Math.max(tu, den);
      for (let w = sW; w <= eW; w++) targetWeeks.push(w);
    }

    if (onlyEmpty) {
      targetWeeks = targetWeeks.filter((w) => !isSoKetWeekFilled(loaded.existingRows, w));
    }

    targetWeeks = Array.from(new Set(targetWeeks)).sort((a, b) => a - b);
    if (targetWeeks.length === 0) {
      return {
        ok: true,
        skipped: true,
        thang: monthInfo.thang,
        lopName: cls.lopName,
        totalWeeksInMonth: totalWeeks,
        filledWeeks: [],
        countFilled: 0,
        msg: `Tháng ${monthInfo.thang} (${totalWeeks} tuần theo LBG) không có tuần trống cần điền.`,
      };
    }

    // Clone toàn bộ dữ liệu cũ (giữ nguyên mọi tuần và mọi mục hiện có)
    const nextRows = {};
    Object.keys(loaded.existingRows).forEach((k) => {
      nextRows[k] = Object.assign({}, loaded.existingRows[k]);
    });

    const genForMuc = (mucId) => {
      switch (mucId) {
        case 1: return String(skRandInt(cfg.min_di_muon, cfg.max_di_muon));
        case 2: return String(skRandInt(cfg.min_bo_tiet, cfg.max_bo_tiet));
        case 3: return String(skRandInt(cfg.min_chuan_bi, cfg.max_chuan_bi));
        case 4: return String(skRandInt(cfg.min_duoi_5, cfg.max_duoi_5));
        case 5: return String(skRandInt(cfg.min_yeu_kem, cfg.max_yeu_kem));
        case 6: return String(skRandInt(cfg.min_thai_do, cfg.max_thai_do));
        case 7: return String(skRandInt(cfg.min_diem_tot, cfg.max_diem_tot));
        case 8: return String(skRandInt(cfg.min_viec_tot, cfg.max_viec_tot));
        case 9: return String(skRandInt(cfg.min_khen, cfg.max_khen));
        case 10: return String(skRandInt(cfg.min_phe_binh, cfg.max_phe_binh));
        case 11: return String(skRandInt(cfg.min_tiet_trong, cfg.max_tiet_trong));
        case 12: return String(skRandInt(cfg.min_tu_quan, cfg.max_tu_quan));
        case 13: return String(cfg.xepLoaiChung || 'Tốt');
        default: return '';
      }
    };

    let countFilled = 0;
    for (let m = 1; m <= 13; m++) {
      if (!nextRows[m]) nextRows[m] = { muc_id: String(m) };
      nextRows[m].muc_id = String(m);
      for (const w of targetWeeks) {
        nextRows[m][`tuan-${w}`] = genForMuc(m);
        countFilled++;
      }
    }

    // Dựng payload POST đúng chuẩn app.sochunhiem.serv.keHoach.saveKeHoachThang
    const form = new URLSearchParams();
    form.append('my_token', token);
    form.append('my_user_id', String(uid || ''));
    form.append('app_nam_hoc', String(year));
    form.append('lop_hoc_id', String(cls.lopHocId));
    form.append('thang', String(apiThang));
    // Giữ nguyên 100% nội dung Kế hoạch chung / Sinh hoạt tuần / Biện pháp thực hiện
    form.append('noi_dung:html', loaded.noiDungHtml);

    const mucIds = Object.keys(nextRows)
      .map((x) => parseInt(x, 10))
      .filter((x) => !isNaN(x))
      .sort((a, b) => a - b);

    const maxWeekCol = Math.max(
      4,
      Math.min(5, parseInt(loaded.maxFormWeek, 10) || parseInt(monthInfo.totalWeeksInMonth, 10) || 4)
    );
    const allMucIds = Array.from(new Set([...mucIds, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13])).sort((a, b) => a - b);
    for (const m of allMucIds) {
      const row = nextRows[m] || { muc_id: String(m) };
      form.append(`data[${m}][muc_id]`, String(row.muc_id || m));
      for (let w = 1; w <= maxWeekCol; w++) {
        const ck = `tuan-${w}`;
        const val = row[ck] != null ? String(row[ck]).trim() : '';
        form.append(`data[${m}][${ck}]`, val);
      }
    }

    const saveUrl = `${origin}/v5/?call=app.sochunhiem.serv.keHoach.saveKeHoachThang&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const saveResp = await fetch(saveUrl, {
      method: 'POST',
      credentials: 'include',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: form.toString(),
    });
    const saveTxt = await saveResp.text();
    let saveJson = null;
    try { saveJson = JSON.parse(saveTxt); } catch (_) {}

    const success = saveResp.ok && saveJson && saveJson.success === true;
    if (!success) {
      return {
        ok: false,
        error: saveJson?.msg || saveJson?.message || `Lưu Sơ kết thất bại (HTTP ${saveResp.status})`,
      };
    }

    return {
      ok: true,
      thang: monthInfo.thang,
      lopHocId: cls.lopHocId,
      lopName: cls.lopName,
      totalWeeksInMonth: totalWeeks,
      filledWeeks: targetWeeks,
      countFilled,
      msg: saveJson.msg || 'Thực hiện thành công.',
    };
  }

  async function saveSoKetGvcnFull(payload = {}) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) {
      return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu. Hãy đăng nhập trước.' };
    }
    const cls = await resolveHomeroomClass(origin, token, uid, year, payload.lopHocId || '');
    if (!cls.isGvcn || !cls.lopHocId) {
      return { ok: false, error: 'Không tìm thấy lớp chủ nhiệm của tài khoản hiện tại.' };
    }
    const [schoolWeeks, availableMonths] = await Promise.all([
      resolveSchoolWeeksForSoKet(origin, token, uid, year),
      fetchSoKetDanhMucThang(origin, token, uid, year, cls.lopHocId),
    ]);
    const monthInfo = computeLbgMonthWeeks(schoolWeeks, payload.thang);
    let apiThang = monthInfo.thang;
    if (availableMonths.length > 0 && !availableMonths.some((m) => m.id === apiThang)) {
      if (apiThang === 6 && availableMonths.some((m) => m.id === 15)) apiThang = 15;
    }
    const loaded = await loadKeHoachThangData(origin, token, uid, year, cls.lopHocId, apiThang);
    if (!loaded.ok) {
      return { ok: false, error: loaded.error };
    }

    const finalNoiDungHtml = (typeof payload.noiDungHtml === 'string')
      ? payload.noiDungHtml
      : (loaded.noiDungHtml || '');

    const nextRows = {};
    Object.keys(loaded.existingRows || {}).forEach((k) => {
      nextRows[k] = Object.assign({}, loaded.existingRows[k]);
    });
    if (payload.rows && typeof payload.rows === 'object') {
      for (const [mKey, rowVal] of Object.entries(payload.rows)) {
        const m = parseInt(mKey, 10);
        if (isNaN(m) || m < 1) continue;
        if (!nextRows[m]) nextRows[m] = { muc_id: String(m) };
        nextRows[m].muc_id = String(m);
        if (rowVal && typeof rowVal === 'object') {
          for (const [ck, val] of Object.entries(rowVal)) {
            if (ck === 'muc_id') continue;
            nextRows[m][ck] = val == null ? '' : String(val).trim();
          }
        }
      }
    }

    const form = new URLSearchParams();
    form.append('my_token', token);
    form.append('my_user_id', String(uid || ''));
    form.append('app_nam_hoc', String(year));
    form.append('lop_hoc_id', String(cls.lopHocId));
    form.append('thang', String(apiThang));
    form.append('noi_dung:html', finalNoiDungHtml);

    const mucIds = Object.keys(nextRows)
      .map((x) => parseInt(x, 10))
      .filter((x) => !isNaN(x))
      .sort((a, b) => a - b);

    for (const m of mucIds) {
      const row = nextRows[m];
      const colKeys = Object.keys(row)
        .filter((k) => k !== 'muc_id')
        .sort((a, b) => {
          const na = parseInt(a.replace(/\D/g, ''), 10) || 0;
          const nb = parseInt(b.replace(/\D/g, ''), 10) || 0;
          return na - nb;
        });
      const nonEmptyCols = colKeys.filter((ck) => row[ck] != null && String(row[ck]).trim() !== '');
      if (nonEmptyCols.length === 0) continue;
      form.append(`data[${m}][muc_id]`, String(row.muc_id || m));
      for (const ck of nonEmptyCols) {
        form.append(`data[${m}][${ck}]`, String(row[ck]).trim());
      }
    }

    const saveUrl = `${origin}/v5/?call=app.sochunhiem.serv.keHoach.saveKeHoachThang&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const saveResp = await fetch(saveUrl, {
      method: 'POST',
      credentials: 'include',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: form.toString(),
    });
    const saveTxt = await saveResp.text();
    let saveJson = null;
    try { saveJson = JSON.parse(saveTxt); } catch (_) {}

    const success = saveResp.ok && saveJson && saveJson.success === true;
    if (!success) {
      return {
        ok: false,
        error: saveJson?.msg || saveJson?.message || `Lưu Kế hoạch & Sơ kết thất bại (HTTP ${saveResp.status})`,
      };
    }
    return {
      ok: true,
      thang: monthInfo.thang,
      lopName: cls.lopName,
      msg: saveJson.msg || 'Đã lưu Kế hoạch tháng & Bảng Sơ kết lên vnEdu!',
    };
  }


  // ==================== LỊCH BÁO GIẢNG (KHDH) MOBILE API ====================
  let __lbgCachedCapHoc = null;
  let __lbgCachedSaveCall = null;
  let __lbgCachedMeta = null; // { aPhanCongGD, aPhanMon, aDanhSachCoiThi, winId, fetchedAt }

  async function resolveLbgContext() {
    const origin = getOrigin();
    const { info, token, uid, year, classes } = await getAuthContext();
    if (!token) {
      throw new Error('Chưa có phiên đăng nhập vnEdu. Hãy mở tab vnEdu để đăng nhập.');
    }
    const gvId = String(info.giaoVienId || info.gvId || info.gv_id || '').trim();
    if (!gvId) {
      throw new Error('Chưa lấy được mã Giáo viên (giaoVienId). Hãy bấm Đồng bộ ở tab TKB trước.');
    }
    let capHoc = __lbgCachedCapHoc || String(info.capHoc || info.cap_hoc || '').trim();
    if (!capHoc) {
      try {
        const qs = new URLSearchParams({
          call: 'edu.lich_bao_giang.getCapHoc',
          app_nam_hoc: year,
          my_token: token,
          _dc: String(Date.now()),
        });
        const r = await fetch(`${origin}/v5/?${qs.toString()}`, { credentials: 'include' });
        const j = await r.json().catch(() => null);
        const list = extractList(j);
        if (list.length > 0 && list[0].id) {
          capHoc = String(list[0].id);
        }
      } catch (_) {}
    }
    if (!capHoc) capHoc = '2';
    __lbgCachedCapHoc = capHoc;
    return { origin, info, token, uid, year, gvId, capHoc, classes };
  }

  async function lbgGetWeeks() {
    const ctx = await resolveLbgContext();
    const parseDateUtc = (raw) => {
      if (!raw) return NaN;
      if (typeof raw === 'number' && raw > 1e11) return raw;
      const s = String(raw).trim();
      let m = s.match(/^(\d{4})-(\d{1,2})-(\d{1,2})/);
      if (m) return Date.UTC(+m[1], +m[2] - 1, +m[3]);
      m = s.match(/(\d{1,2})[\/\-.](\d{1,2})[\/\-.](\d{2,4})/);
      if (m) {
        let y = +m[3];
        if (y < 100) y += 2000;
        return Date.UTC(y, +m[2] - 1, +m[1]);
      }
      return NaN;
    };
    const fmtVnDate = (ms) => {
      if (!ms || isNaN(ms)) return '';
      const d = new Date(ms);
      return `${String(d.getUTCDate()).padStart(2, '0')}/${String(d.getUTCMonth() + 1).padStart(2, '0')}/${d.getUTCFullYear()}`;
    };
    const fmtShort = (str, msFallback) => {
      const s = String(str || '').trim();
      const m = s.match(/(\d{1,2})[\/\-.](\d{1,2})/);
      if (m) return `${m[1].padStart(2, '0')}/${m[2].padStart(2, '0')}`;
      const m2 = s.match(/^\d{4}-(\d{1,2})-(\d{1,2})/);
      if (m2) return `${m2[2].padStart(2, '0')}/${m2[1].padStart(2, '0')}`;
      if (msFallback && !isNaN(msFallback)) {
        const d = new Date(msFallback);
        return `${String(d.getUTCDate()).padStart(2, '0')}/${String(d.getUTCMonth() + 1).padStart(2, '0')}`;
      }
      return s;
    };

    // 1. Đọc schoolWeeks & lbgKhdhData đã lưu từ sync
    const stored = await storageGet(['schoolWeeks', 'lbgKhdhData']);
    const swRaw = Array.isArray(stored.schoolWeeks)
      ? stored.schoolWeeks
      : (Array.isArray(stored.schoolWeeks?.weeks) ? stored.schoolWeeks.weeks : []);
    const swByTuan = new Map();
    for (const sw of swRaw) {
      const t = parseInt(String(sw?.tuan || sw?.week || sw?.id || '').replace(/\D/g, ''), 10);
      if (!t || t < 1 || t > 45) continue;
      const sMs = typeof sw?.startMs === 'number' && sw.startMs > 1e11 ? sw.startMs : parseDateUtc(sw?.tuNgay || sw?.tu_ngay);
      const eMs = typeof sw?.endMs === 'number' && sw.endMs > 1e11 ? sw.endMs : parseDateUtc(sw?.denNgay || sw?.den_ngay);
      swByTuan.set(t, {
        tuNgay: String(sw?.tuNgay || sw?.tu_ngay || (isNaN(sMs) ? '' : fmtVnDate(sMs))).trim(),
        denNgay: String(sw?.denNgay || sw?.den_ngay || (isNaN(eMs) ? '' : fmtVnDate(eMs))).trim(),
        startMs: isNaN(sMs) ? 0 : sMs,
        endMs: isNaN(eMs) ? 0 : eMs,
      });
    }

    // 2. Nếu storage chưa có schoolWeeks, gọi trực tiếp edu.phan_phoi_chuong_trinh_tuan.getList
    if (swByTuan.size === 0 && ctx.token) {
      for (const cap of [ctx.capHoc || '2', '2', '0']) {
        try {
          const wkQs = new URLSearchParams({
            call: 'edu.phan_phoi_chuong_trinh_tuan.getList',
            _dc: String(Date.now()),
            my_user_id: String(ctx.uid || ''),
            app_nam_hoc: ctx.year,
            my_token: ctx.token,
            nam_hoc: ctx.year,
            cap: String(cap),
            page: '1',
            start: '0',
            limit: '100',
          });
          const wkR = await fetch(`${ctx.origin}/v5/?${wkQs.toString()}`, { credentials: 'include' });
          if (!wkR.ok) continue;
          const wkJson = JSON.parse(await wkR.text());
          const arr = extractList(wkJson);
          if (arr.length > 0) {
            for (const item of arr) {
              const t = parseInt(String(item.tuan || item.tuan_hoc || item.so_tuan || item.id || '').replace(/\D/g, ''), 10);
              if (!t || t < 1 || t > 45) continue;
              const tuStr = String(item.tu_ngay || item.ngay_bat_dau || item.tuNgay || '').trim();
              const denStr = String(item.den_ngay || item.ngay_ket_thuc || item.denNgay || '').trim();
              const sMs = parseDateUtc(tuStr);
              const eMs = parseDateUtc(denStr);
              if (!isNaN(sMs)) {
                swByTuan.set(t, {
                  tuNgay: tuStr || fmtVnDate(sMs),
                  denNgay: denStr || fmtVnDate(isNaN(eMs) ? sMs + 6 * 86400000 : eMs),
                  startMs: sMs,
                  endMs: isNaN(eMs) ? (sMs + 6 * 86400000) : Math.max(eMs, sMs + 6 * 86400000),
                });
              }
            }
            if (swByTuan.size > 0) break;
          }
        } catch (_) {}
      }
    }

    // 3. Gọi edu.lich_bao_giang.getTuanHoc
    let list = [];
    try {
      const qs = new URLSearchParams({
        call: 'edu.lich_bao_giang.getTuanHoc',
        capHoc: ctx.capHoc,
        app_nam_hoc: ctx.year,
        my_token: ctx.token,
        _dc: String(Date.now()),
      });
      const r = await fetch(`${ctx.origin}/v5/?${qs.toString()}`, { credentials: 'include' });
      const txt = await r.text();
      const json = JSON.parse(txt);
      list = extractList(json);
    } catch (_) {}

    // Nếu getTuanHoc rỗng nhưng swByTuan có dữ liệu, dựng danh sách từ swByTuan
    if (list.length === 0 && swByTuan.size > 0) {
      list = Array.from(swByTuan.entries())
        .sort((a, b) => a[0] - b[0])
        .map(([t, info]) => ({
          tuan: t,
          ten: `Tuần ${t}`,
          tu_ngay: info.tuNgay,
          den_ngay: info.denNgay,
        }));
    }

    // Giờ Việt Nam (UTC+7)
    const vnNow = new Date(Date.now() + 7 * 3600000);
    const todayUtcMs = Date.UTC(vnNow.getUTCFullYear(), vnNow.getUTCMonth(), vnNow.getUTCDate());

    const weeks = list.map((w) => {
      const tuan = parseInt(String(w.tuan || w.id || w.tuan_hoc || '').replace(/\D/g, ''), 10) || 0;
      const sw = swByTuan.get(tuan);
      const ten = String(w.ten || w.ten_tuan || (tuan ? `Tuần ${tuan}` : '')).trim();
      let tuNgay = String(w.tu_ngay || w.ngay_bat_dau || w.tuNgay || (sw ? sw.tuNgay : '')).trim();
      let denNgay = String(w.den_ngay || w.ngay_ket_thuc || w.denNgay || (sw ? sw.denNgay : '')).trim();

      // Tách ngày nếu nằm trong chuỗi tên (vd: "Tuần 17 (21/12/2026 - 27/12/2026)")
      if ((!tuNgay || !denNgay) && ten) {
        const dm = ten.match(/(\d{1,2}[\/\-.]\d{1,2}(?:[\/\-.]\d{2,4})?)\s*[-–]\s*(\d{1,2}[\/\-.]\d{1,2}(?:[\/\-.]\d{2,4})?)/);
        if (dm) {
          if (!tuNgay) tuNgay = dm[1];
          if (!denNgay) denNgay = dm[2];
        }
      }

      let sMs = (sw && sw.startMs > 1e11) ? sw.startMs : parseDateUtc(tuNgay);
      let eMs = (sw && sw.endMs > 1e11) ? sw.endMs : parseDateUtc(denNgay);
      if (!isNaN(sMs) && (isNaN(eMs) || eMs < sMs)) {
        eMs = sMs + 6 * 86400000;
      } else if (!isNaN(sMs) && !isNaN(eMs)) {
        eMs = Math.max(eMs, sMs + 6 * 86400000);
      }

      const isCurrent = !isNaN(sMs) && !isNaN(eMs) && todayUtcMs >= sMs && todayUtcMs <= eMs;
      const label = (tuNgay && denNgay)
        ? `Tuần ${tuan} (${fmtShort(tuNgay, sMs)} - ${fmtShort(denNgay, eMs)})`
        : (ten || `Tuần ${tuan}`);
      return {
        tuan,
        ten,
        label,
        tu_ngay: tuNgay,
        den_ngay: denNgay,
        startMs: isNaN(sMs) ? 0 : sMs,
        endMs: isNaN(eMs) ? 0 : eMs,
        isCurrent,
      };
    }).filter((w) => w.tuan > 0);

    // Fallback 1: Nếu rơi vào khoảng nghỉ giữa 2 tuần, chọn tuần gần nhất đã bắt đầu
    if (weeks.length > 0 && !weeks.some((w) => w.isCurrent)) {
      const started = weeks
        .filter((w) => w.startMs > 1e11 && w.startMs <= todayUtcMs)
        .sort((a, b) => a.startMs - b.startMs);
      if (started.length > 0) {
        started[started.length - 1].isCurrent = true;
      }
    }

    // Fallback 2: Suy ra tuần hiện tại từ ngày học trong lbgKhdhData.lessons
    if (weeks.length > 0 && !weeks.some((w) => w.isCurrent)) {
      const lessons = Array.isArray(stored.lbgKhdhData?.lessons) ? stored.lbgKhdhData.lessons : [];
      const byW = new Map();
      for (const l of lessons) {
        const wk = parseInt(String(l.weekKey || l.tuan || '').replace(/\D/g, ''), 10);
        const dMs = parseDateUtc(l.ngayFull || l.ngay);
        if (!wk || wk < 1 || wk > 45 || isNaN(dMs)) continue;
        const d = new Date(dMs);
        const dow = d.getUTCDay();
        const mon = dMs + (dow === 0 ? -6 : 1 - dow) * 86400000;
        const sun = mon + 6 * 86400000;
        if (!byW.has(wk)) byW.set(wk, { tuan: wk, startMs: mon, endMs: sun });
      }
      const arrL = Array.from(byW.values()).sort((a, b) => a.startMs - b.startMs);
      const curL = arrL.find((x) => todayUtcMs >= x.startMs && todayUtcMs <= x.endMs)
        || arrL.filter((x) => x.startMs <= todayUtcMs).pop();
      if (curL) {
        const matchW = weeks.find((w) => w.tuan === curL.tuan);
        if (matchW) matchW.isCurrent = true;
      }
    }

    return { ok: true, weeks, capHoc: ctx.capHoc, gvId: ctx.gvId };
  }

  async function lbgCheckWeekExists(payload) {
    const ctx = await resolveLbgContext();
    const tuan = String(payload?.tuan || '').replace(/\D/g, '');
    if (!tuan) return { ok: false, exists: null, error: 'Thiếu số tuần cần kiểm tra.' };

    const url = `${ctx.origin}/v5/?load=edu.lich_bao_giang.lich_bao_giang&app_nam_hoc=${encodeURIComponent(ctx.year)}&my_token=${encodeURIComponent(ctx.token)}`;
    const body = new URLSearchParams({
      my_token: ctx.token,
      my_user_id: String(ctx.uid || ''),
      app_nam_hoc: ctx.year,
      winId: 'dnt_lbg_chk',
      namHoc: ctx.year,
      capHoc: ctx.capHoc,
      giaoVienId: ctx.gvId,
      tuanHoc: tuan,
      iNgayTacDung: '',
      diemTruongKHDH: '0',
      isEdit: '0',
    });
    const r = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: body.toString(),
    });
    if (!r.ok) return { ok: false, exists: null, error: `HTTP ${r.status}` };
    const html = await r.text();
    if (!html || /dang_nhap|login/i.test(html.slice(0, 600))) {
      return { ok: false, exists: null, error: 'Phiên vnEdu chưa sẵn sàng.' };
    }
    const cleanHtml = html
      .replace(/<script[\s\S]*?<\/script>/gi, ' ')
      .replace(/<style[\s\S]*?<\/style>/gi, ' ');
    let lessonRowCount = 0;
    try {
      const doc = new DOMParser().parseFromString(cleanHtml, 'text/html');
      const rows = Array.from(doc.querySelectorAll('table tr'));
      for (const tr of rows) {
        const cells = Array.from(tr.querySelectorAll('td')).map(td => (td.textContent || '').replace(/\s+/g, ' ').trim());
        if (cells.length < 4) continue;
        const rowTxt = cells.join(' ');
        // Có tên lớp (vd: 6A1, 7A5, 9B) hoặc có nội dung tên bài/môn thực tế
        const hasClass = /\b\d{1,2}[A-Za-z]\d*\b/.test(rowTxt);
        const nonEmptyLong = cells.filter(c => c.length >= 4 && !/^(thứ|sáng|chiều|tuần|tiết|ngày|lớp|môn|tên bài)/i.test(c));
        if (hasClass && nonEmptyLong.length >= 2) {
          lessonRowCount++;
        }
      }
      if (lessonRowCount === 0) {
        const filledFields = Array.from(doc.querySelectorAll('textarea, input[type="text"]')).filter(el => {
          const v = String(el.value || el.getAttribute('value') || el.textContent || '').trim();
          return v.length >= 3 && !/^(chưa|trống|0)$/i.test(v);
        });
        if (filledFields.length > 0) lessonRowCount = filledFields.length;
      }
    } catch (_) {
      return { ok: false, exists: null, error: 'Không phân tích được HTML LBG.' };
    }
    return { ok: true, exists: lessonRowCount > 0, lessonCount: lessonRowCount, tuan };
  }

  async function lbgGenWeek(payload) {
    const ctx = await resolveLbgContext();
    const tuan = String(payload?.tuan || '').replace(/\D/g, '');
    if (!tuan) return { ok: false, error: 'Thiếu số tuần cần tạo.' };
    let tuNgay = String(payload?.tu_ngay || '').trim();
    let denNgay = String(payload?.den_ngay || '').trim();

    if (!tuNgay || !denNgay) {
      const wRes = await lbgGetWeeks();
      const found = (wRes.weeks || []).find((w) => String(w.tuan) === tuan);
      if (found) {
        tuNgay = tuNgay || found.tu_ngay;
        denNgay = denNgay || found.den_ngay;
      }
    }

    const url = `${ctx.origin}/v5/?call=edu.lich_bao_giang.genLichBaoGiangTuan&app_nam_hoc=${encodeURIComponent(ctx.year)}&my_token=${encodeURIComponent(ctx.token)}`;
    const body = new URLSearchParams({
      my_token: ctx.token,
      my_user_id: String(ctx.uid || ''),
      app_nam_hoc: ctx.year,
      nam_hoc: ctx.year,
      cap_hoc: ctx.capHoc,
      gv_id: ctx.gvId,
      tuan,
      tu_ngay: tuNgay,
      den_ngay: denNgay,
    });
    const r = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: body.toString(),
    });
    const txt = await r.text();
    let json = null;
    try { json = JSON.parse(txt); } catch (_) {}
    if (json && json.success === true) {
      return { ok: true, msg: json.msg || `Đã tạo LBG Tuần ${tuan} thành công.` };
    }
    return {
      ok: false,
      error: (json && (json.msg || json.error)) || 'Không tạo được LBG tuần trên vnEdu.',
    };
  }

  async function lbgDeleteWeek(payload) {
    const ctx = await resolveLbgContext();
    const tuan = String(payload?.tuan || '').replace(/\D/g, '');
    if (!tuan) return { ok: false, error: 'Thiếu số tuần cần xóa.' };
    const url = `${ctx.origin}/v5/?call=edu.lich_bao_giang.xoaLichBaoGiangGVHienTai&app_nam_hoc=${encodeURIComponent(ctx.year)}&my_token=${encodeURIComponent(ctx.token)}`;
    const body = new URLSearchParams({
      my_token: ctx.token,
      my_user_id: String(ctx.uid || ''),
      app_nam_hoc: ctx.year,
      nam_hoc: ctx.year,
      cap_hoc: ctx.capHoc,
      gv_id: ctx.gvId,
      tuan,
    });
    const r = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: body.toString(),
    });
    const txt = await r.text();
    let json = null;
    try { json = JSON.parse(txt); } catch (_) {}
    if (json && json.success === true) {
      return { ok: true, msg: json.msg || `Đã xóa LBG Tuần ${tuan}.` };
    }
    return {
      ok: false,
      error: (json && (json.msg || json.error)) || 'Không xóa được LBG tuần trên vnEdu.',
    };
  }

  async function lbgGetLog(payload) {
    const ctx = await resolveLbgContext();
    const tuan = String(payload?.tuan || '0').replace(/\D/g, '') || '0';
    const qs = new URLSearchParams({
      call: 'edu.lich_bao_giang.getLichBaoGiangLog',
      capHoc: ctx.capHoc,
      gv_id: ctx.gvId,
      tuan,
      page: '1',
      start: '0',
      limit: '200',
      app_nam_hoc: ctx.year,
      my_token: ctx.token,
      _dc: String(Date.now()),
    });
    const r = await fetch(`${ctx.origin}/v5/?${qs.toString()}`, { credentials: 'include' });
    const txt = await r.text();
    let json = null;
    try { json = JSON.parse(txt); } catch (_) {}
    const items = extractList(json);
    const total = Number(json?.iCount || items.length || 0);
    return { ok: true, items, total };
  }

  async function lbgRestoreLog(payload) {
    const ctx = await resolveLbgContext();
    const items = Array.isArray(payload?.items) ? payload.items : [];
    if (items.length === 0) return { ok: false, error: 'Chưa chọn tiết nào để khôi phục.' };
    const url = `${ctx.origin}/v5/?call=edu.lich_bao_giang.khoiPhuc&app_nam_hoc=${encodeURIComponent(ctx.year)}&my_token=${encodeURIComponent(ctx.token)}`;
    const body = new URLSearchParams({
      my_token: ctx.token,
      my_user_id: String(ctx.uid || ''),
      app_nam_hoc: ctx.year,
    });
    const fields = [
      'lop_hoc_id', 'cap_hoc', 'ten_lop', 'site_id', 'gv_id', 'full_name',
      'tiet_tkb2', 'tiet_ppct', 'mon_hoc_id', 'ten_mon', 'ten_bai_day',
      'ghi_chu', 'ngay', 'buoi', 'thu', 'tuan', 'ten_tuan', 'phan_mon_id',
      'delete_user_id', 'delete_date_str', 'delete_date', 'trang_thai',
      'tiet', 'delete_user_name',
    ];
    items.forEach((it, idx) => {
      for (const f of fields) {
        const val = it && it[f] !== undefined && it[f] !== null ? String(it[f]) : '';
        body.append(`data[${idx}][${f}]`, val);
      }
    });
    const r = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: body.toString(),
    });
    const txt = await r.text();
    let json = null;
    try { json = JSON.parse(txt); } catch (_) {}
    if (json && json.success === true) {
      return { ok: true, msg: json.msg || 'Đã khôi phục thành công.' };
    }
    return {
      ok: false,
      error: (json && (json.msg || json.error)) || 'Không khôi phục được lịch sử LBG.',
    };
  }

  function extractJsJsonVar(html, varName) {
    const re = new RegExp(`var\\s+${varName}\\s*=\\s*([\\{\\[][\\s\\S]*?[\\}\\]])\\s*;`);
    const m = html.match(re);
    if (!m) return null;
    try {
      return JSON.parse(m[1]);
    } catch (_) {
      return null;
    }
  }

  async function fetchLbgWeekFormHtml(ctx, tuanHoc) {
    const url = `${ctx.origin}/v5/?load=edu.lich_bao_giang.lich_bao_giang&app_nam_hoc=${encodeURIComponent(ctx.year)}&my_token=${encodeURIComponent(ctx.token)}`;
    const body = new URLSearchParams({
      my_token: ctx.token,
      my_user_id: String(ctx.uid || ''),
      app_nam_hoc: ctx.year,
      winId: 'dnt_lbg_win',
      namHoc: ctx.year,
      capHoc: ctx.capHoc,
      giaoVienId: ctx.gvId,
      tuanHoc: String(tuanHoc),
      iNgayTacDung: '',
      diemTruongKHDH: '0',
      isEdit: '1',
    });
    const r = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: body.toString(),
    });
    if (!r.ok) throw new Error(`Lỗi tải form LBG (HTTP ${r.status})`);
    const html = await r.text();
    const aPhanCongGD = extractJsJsonVar(html, 'aPhanCongGD');
    const aPhanMon = extractJsJsonVar(html, 'aPhanMon');
    if (aPhanCongGD || aPhanMon) {
      __lbgCachedMeta = {
        aPhanCongGD: aPhanCongGD || (__lbgCachedMeta?.aPhanCongGD || null),
        aPhanMon: aPhanMon || (__lbgCachedMeta?.aPhanMon || null),
        fetchedAt: Date.now(),
      };
    }
    return { html, aPhanCongGD, aPhanMon };
  }

  function resolveIdsFromPhanCong(meta, classes, lopName, monName, phanMonName, khoiHint) {
    const targetLop = normVn(lopName).replace(/\s+/g, '');
    const targetMon = normVn(monName);
    const targetPm = normVn(phanMonName);
    let lopId = '';
    let monId = '';
    let phanMonId = '0';
    let khoiHoc = String(khoiHint || '').replace(/\D/g, '');

    const clsObj = findClassObj(classes, lopName);
    if (clsObj) {
      lopId = String(clsObj.id || clsObj.lop_hoc_id || '');
      if (!khoiHoc) {
        khoiHoc = String(clsObj.khoi || clsObj.khoiHoc || clsObj.khoi_hoc || '').replace(/\D/g, '');
      }
    }
    if (!khoiHoc) {
      const km = String(lopName || '').match(/^(\d+)/);
      if (km) khoiHoc = km[1];
    }

    const pc = meta && meta.aPhanCongGD;
    if (pc && typeof pc === 'object') {
      const entries = Array.isArray(pc) ? pc : Object.values(pc);
      for (const item of entries) {
        if (!item || typeof item !== 'object') continue;
        const itemLop = normVn(item.ten_lop || item.tenLop || item.lop || '').replace(/\s+/g, '');
        const itemLopId = String(item.lop_hoc_id || item.lopId || '');
        if ((lopId && itemLopId === lopId) || (targetLop && itemLop === targetLop)) {
          if (!lopId && itemLopId) lopId = itemLopId;
          if (!khoiHoc && (item.khoi_hoc || item.khoi)) {
            khoiHoc = String(item.khoi_hoc || item.khoi).replace(/\D/g, '');
          }
          const mons = item.mon || item.mon_hoc || item.ds_mon || null;
          if (mons && typeof mons === 'object') {
            const monList = Array.isArray(mons) ? mons : Object.values(mons);
            for (const m of monList) {
              if (!m || typeof m !== 'object') continue;
              const mName = normVn(m.ten_mon || m.ten || m.name || '');
              if (targetMon && (mName === targetMon || mName.includes(targetMon) || targetMon.includes(mName))) {
                monId = String(m.mon_hoc_id || m.id || '');
                break;
              }
            }
          } else if (item.mon_hoc_id) {
            const mName = normVn(item.ten_mon || item.mon || '');
            if (targetMon && (mName === targetMon || mName.includes(targetMon) || targetMon.includes(mName))) {
              monId = String(item.mon_hoc_id);
            }
          }
        }
      }
    }

    const pmMap = meta && meta.aPhanMon;
    if (pmMap && typeof pmMap === 'object' && monId && targetPm) {
      const list = Array.isArray(pmMap[monId])
        ? pmMap[monId]
        : (pmMap[monId] && typeof pmMap[monId] === 'object' ? Object.values(pmMap[monId]) : []);
      for (const pm of list) {
        if (!pm || typeof pm !== 'object') continue;
        const pmName = normVn(pm.ten_phan_mon || pm.ten || pm.name || '');
        if (pmName === targetPm || pmName.includes(targetPm) || targetPm.includes(pmName)) {
          phanMonId = String(pm.phan_mon_id || pm.id || '0');
          break;
        }
      }
    }

    return { lopId, monId, phanMonId, khoiHoc };
  }

  async function lbgLookupPpctSingle(ctx, item) {
    const tiet = String(item?.tiet || item?.ppctRaw || '').replace(/\D/g, '');
    if (!tiet) return { ok: false, error: 'Chưa nhập số tiết PPCT.' };

    if (!__lbgCachedMeta && item?.tuan) {
      try { await fetchLbgWeekFormHtml(ctx, item.tuan); } catch (_) {}
    }
    let { lopId, monId, phanMonId, khoiHoc } = resolveIdsFromPhanCong(
      __lbgCachedMeta,
      ctx.classes,
      item?.lop || '',
      item?.mon || '',
      item?.phanMon || '',
      item?.khoi || ''
    );
    if (!monId && lopId && item?.mon) {
      try {
        const sub = await findSubjectIds(ctx.origin, ctx.token, ctx.year, ctx.capHoc, lopId, item.mon, item.phanMon || '');
        if (sub && sub.monHocId) {
          monId = String(sub.monHocId);
          if (sub.phanMonId && String(sub.phanMonId) !== '0') phanMonId = String(sub.phanMonId);
        }
      } catch (_) {}
    }
    if (!lopId || !monId) {
      return { ok: false, error: `Chưa khớp được mã lớp/môn cho ${item?.lop || ''} - ${item?.mon || ''}.` };
    }

    const url = `${ctx.origin}/v5/?call=edu.phan_phoi_chuong_trinh.getByTiet&app_nam_hoc=${encodeURIComponent(ctx.year)}&my_token=${encodeURIComponent(ctx.token)}`;
    const body = new URLSearchParams({
      my_token: ctx.token,
      my_user_id: String(ctx.uid || ''),
      app_nam_hoc: ctx.year,
      khoi_hoc: khoiHoc || (String(item?.lop || '').trim().match(/^(\d{1,2})/) || [])[1] || (() => { const cls = (Array.isArray(ctx.classes) ? ctx.classes : []).find(c => String(c?.id || c?.lop_hoc_id || '') === String(lopId)); const m = String(cls?.ten || cls?.name || cls?.khoi || '').trim().match(/^(\d{1,2})/); return m ? m[1] : ''; })(),
      lop_hoc_id: lopId,
      mon_hoc_id: monId,
      phan_mon_id: phanMonId || '0',
      nam_hoc: ctx.year,
      tiet,
    });
    const r = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: body.toString(),
    });
    const txt = await r.text();
    let json = null;
    try { json = JSON.parse(txt); } catch (_) {}
    let tenBai = '';
    if (json) {
      const rec = Array.isArray(json)
        ? json[0]
        : (json.data && Array.isArray(json.data) ? json.data[0] : (json.data || json));
      if (rec && typeof rec === 'object') {
        tenBai = String(
          rec.ten_bai_day || rec.ten_bai || rec.tenBaiDay || rec.tenBai || rec.noi_dung || rec.name || ''
        ).trim();
      }
    }
    return { ok: true, tenBai, raw: json };
  }

  async function lbgLookupPpct(payload) {
    const ctx = await resolveLbgContext();
    return lbgLookupPpctSingle(ctx, payload || {});
  }

  async function lbgLookupPpctBatch(payload) {
    const ctx = await resolveLbgContext();
    const items = Array.isArray(payload?.items) ? payload.items : [];
    if (items.length === 0) return { ok: true, results: {} };
    if (!__lbgCachedMeta && payload?.tuan) {
      try { await fetchLbgWeekFormHtml(ctx, payload.tuan); } catch (_) {}
    }
    const results = {};
    const chunkSize = 4;
    for (let i = 0; i < items.length; i += chunkSize) {
      const chunk = items.slice(i, i + chunkSize);
      await Promise.all(
        chunk.map(async (it) => {
          try {
            const res = await lbgLookupPpctSingle(ctx, it);
            if (res.ok && res.tenBai) {
              results[String(it.key || '')] = res.tenBai;
            }
          } catch (_) {}
        })
      );
    }
    return { ok: true, results, foundCount: Object.keys(results).length };
  }

  async function discoverLbgSaveCall(ctx) {
    if (__lbgCachedSaveCall) return __lbgCachedSaveCall;
    try {
      const r = await fetch(`${ctx.origin}/v5/module/edu/lich_bao_giang/lich_bao_giang.js`, {
        credentials: 'include',
      });
      if (r.ok) {
        const js = await r.text();
        // Tìm call lưu trong lich_bao_giang.js (vd: edu.lich_bao_giang.saveLichBaoGiang / luuLichBaoGiang / update...)
        const matches = Array.from(
          js.matchAll(/call=(edu\.lich_bao_giang\.[a-zA-Z0-9_]+)/g)
        ).map((m) => m[1]);
        const saveCandidate = matches.find((c) => /luu|save|update|ghi|capNhat/i.test(c));
        if (saveCandidate) {
          __lbgCachedSaveCall = saveCandidate;
          return __lbgCachedSaveCall;
        }
      }
    } catch (_) {}
    return null;
  }

  async function lbgSaveWeek(payload) {
    const ctx = await resolveLbgContext();
    const tuan = String(payload?.tuan || '').replace(/\D/g, '');
    const lessons = Array.isArray(payload?.lessons) ? payload.lessons : [];
    if (!tuan) return { ok: false, error: 'Thiếu số tuần cần lưu.' };

    const saveCall = await discoverLbgSaveCall(ctx);
    if (!saveCall) {
      return {
        ok: false,
        needWebSave: true,
        error: 'Chưa xác định được API lưu trực tiếp của máy chủ vnEdu. Bản chỉnh sửa đã được lưu an toàn trên app.',
      };
    }

    const { html } = await fetchLbgWeekFormHtml(ctx, tuan);
    const parser = new DOMParser();
    const doc = parser.parseFromString(html, 'text/html');
    const form = doc.querySelector('form[id$="_frm"]') || doc.querySelector('form');
    if (!form) {
      return {
        ok: false,
        needWebSave: true,
        error: 'Không đọc được biểu mẫu Lịch báo giảng từ vnEdu.',
      };
    }

    // Cập nhật các dòng khớp (thu_buoi_tiet) trong form DOM
    let matchedCount = 0;
    for (const ls of lessons) {
      const thuNum = Number(ls.thuNum || 0);
      const buoi = String(ls.buoi || '1');
      const tietNum = String(ls.tietTkb || '').replace(/\D/g, '');
      if (!thuNum || !tietNum) continue;
      const stt = `${thuNum}_${buoi}_${tietNum}`;
      const row = form.querySelector(`[data_stt="${stt}"]`) || form.querySelector(`tr[id*="${stt}"]`);
      const setVal = (prefix, val) => {
        const el =
          (row && row.querySelector(`[name*="${prefix}"], [id*="${prefix}"]`)) ||
          form.querySelector(`[name="${prefix}${stt}"], [id$="${prefix}${stt}"]`);
        if (el) {
          if (el.tagName === 'SELECT') {
            const opts = Array.from(el.options || []);
            const found = opts.find((o) => o.value === String(val) || normVn(o.textContent) === normVn(val));
            if (found) el.value = found.value;
          } else {
            el.value = String(val ?? '');
          }
          return true;
        }
        return false;
      };
      const okPpct = setVal('txtTietPPCT_', ls.ppctRaw ?? '');
      const okTen = setVal('txtTenBai_', ls.tenBai ?? '');
      setVal('txtGhiChu_', ls.ghiChu ?? '');
      if (ls.trangThai !== undefined && ls.trangThai !== null) {
        setVal('cboTrangThai_', String(ls.trangThai));
      }
      if (okPpct || okTen) matchedCount++;
    }

    const params = new URLSearchParams();
    params.set('my_token', ctx.token);
    params.set('my_user_id', String(ctx.uid || ''));
    params.set('app_nam_hoc', ctx.year);
    params.set('namHoc', ctx.year);
    params.set('nam_hoc', ctx.year);
    params.set('capHoc', ctx.capHoc);
    params.set('cap_hoc', ctx.capHoc);
    params.set('giaoVienId', ctx.gvId);
    params.set('gv_id', ctx.gvId);
    params.set('tuanHoc', tuan);
    params.set('tuan', tuan);

    const els = Array.from(form.querySelectorAll('input, select, textarea'));
    for (const el of els) {
      if (!el.name || el.disabled) continue;
      if ((el.type === 'checkbox' || el.type === 'radio') && !el.checked) continue;
      params.append(el.name, el.value ?? '');
    }

    const url = `${ctx.origin}/v5/?call=${encodeURIComponent(saveCall)}&app_nam_hoc=${encodeURIComponent(ctx.year)}&my_token=${encodeURIComponent(ctx.token)}`;
    const r = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: params.toString(),
    });
    const txt = await r.text();
    let json = null;
    try { json = JSON.parse(txt); } catch (_) {}
    if (json && (json.success === true || json.ok === true || json.status === 1)) {
      return {
        ok: true,
        matchedCount,
        msg: json.msg || `Đã lưu Lịch báo giảng Tuần ${tuan} lên vnEdu thành công!`,
      };
    }
    return {
      ok: false,
      needWebSave: true,
      error: (json && (json.msg || json.error)) || 'Máy chủ vnEdu không xác nhận lưu trực tiếp. Đã lưu bản nháp an toàn trên máy.',
    };
  }


  // =========================================================================
  // QUẢN LÝ GIÁO ÁN ĐIỆN TỬ (edu.gadt.*) — v1.5.45
  // =========================================================================
  let gadtSessionWarmed = false;
  let gadtDiscoveredMineCalls = [];

  function parseGadtCallsFromHtml(html) {
    if (!html || typeof html !== 'string') return [];
    const found = [];
    const seen = new Set();
    const re = /call=(edu\.gadt\.[A-Za-z0-9_]+)([^"'\s\)\};]*)/g;
    let m;
    while ((m = re.exec(html)) !== null) {
      const callName = m[1];
      const extraQs = (m[2] || '').replace(/&amp;/g, '&');
      const low = callName.toLowerCase();
      if (!low.includes('ds') && !low.includes('list') && !low.includes('giaoan') && !low.includes('kehoach')) {
        continue;
      }
      if (low.includes('mon') || low.includes('khoi') || low.includes('lop') || low.includes('tuan') || low.includes('role') || low.includes('giaovien') || low.includes('save') || low.includes('delete') || low.includes('check')) {
        continue;
      }
      const key = `${callName}|${extraQs}`;
      if (!seen.has(key)) {
        seen.add(key);
        const extraParams = {};
        if (extraQs) {
          const sp = new URLSearchParams(extraQs.replace(/^&/, ''));
          for (const [k, v] of sp.entries()) {
            if (!['my_token', 'my_user_id', 'app_nam_hoc', 'nam_hoc', '_dc'].includes(k) && v && !v.includes('{') && !v.includes('+')) {
              extraParams[k] = v;
            }
          }
        }
        found.push({ callName, extraParams });
      }
    }
    return found;
  }

  async function warmGadtSession(force = false) {
    if (gadtSessionWarmed && !force) return;
    gadtSessionWarmed = true;
    try {
      const origin = getOrigin();
      const { token, uid, year } = await getAuthContext();
      if (!token) return;
      const baseQs = `app_nam_hoc=${encodeURIComponent(year)}&nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}&my_user_id=${encodeURIComponent(uid)}`;
      const [r1] = await Promise.all([
        fetch(`${origin}/v5/?load=edu.gadt.giao_an&${baseQs}`, {
          credentials: 'include',
          headers: { 'X-Requested-With': 'XMLHttpRequest' },
        }).then((r) => r.text()).catch(() => ''),
        fetch(`${origin}/v5/?load=edu.gadt.quan_ly_giao_an&${baseQs}`, {
          credentials: 'include',
          headers: { 'X-Requested-With': 'XMLHttpRequest' },
        }).catch(() => null),
      ]);
      const discovered = parseGadtCallsFromHtml(r1);
      if (discovered.length > 0) {
        gadtDiscoveredMineCalls = discovered;
      }
    } catch (_) {}
  }

  async function gadtJsonFetch(url, options = {}) {
    const mergedHeaders = {
      'X-Requested-With': 'XMLHttpRequest',
      ...(options.headers || {}),
    };
    const res = await fetch(url, {
      credentials: 'include',
      ...options,
      headers: mergedHeaders,
    });
    const txt = (await res.text()).trim();
    try {
      return JSON.parse(txt);
    } catch (_) {
      return { raw: txt, _parseError: true, _httpStatus: res.status };
    }
  }

  async function gadtPostForm(callName, formFields = {}, extraQs = '') {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    const qs = `?call=${encodeURIComponent(callName)}&app_nam_hoc=${encodeURIComponent(year)}&nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}&my_user_id=${encodeURIComponent(uid)}${extraQs ? '&' + extraQs : ''}`;
    const body = new URLSearchParams();
    body.append('my_token', token);
    body.append('my_user_id', uid);
    body.append('app_nam_hoc', year);
    body.append('nam_hoc', year);
    for (const [k, v] of Object.entries(formFields || {})) {
      if (Array.isArray(v)) {
        for (const item of v) body.append(k, String(item));
      } else if (v !== undefined && v !== null) {
        body.append(k, String(v));
      }
    }
    return gadtJsonFetch(`${origin}/v5/${qs}`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: body.toString(),
    });
  }

  async function gadtGet(callName, params = {}) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    const sp = new URLSearchParams();
    sp.set('call', callName);
    sp.set('app_nam_hoc', year);
    sp.set('nam_hoc', year);
    sp.set('my_token', token);
    sp.set('my_user_id', uid);
    sp.set('_dc', String(Date.now()));
    for (const [k, v] of Object.entries(params || {})) {
      if (v !== undefined && v !== null && v !== '') sp.set(k, String(v));
    }
    return gadtJsonFetch(`${origin}/v5/?${sp.toString()}`);
  }

  function gadtNormalizeList(raw) {
    if (!raw) return [];
    if (Array.isArray(raw)) return raw;
    const keys = ['data', 'root', 'aRoot', 'aData', 'rows', 'items', 'list', 'result', 'records', 'giao_an', 'dsGiaoAn'];
    for (const k of keys) {
      if (Array.isArray(raw[k])) return raw[k];
    }
    if (raw.data && typeof raw.data === 'object') {
      for (const k of keys) {
        if (Array.isArray(raw.data[k])) return raw.data[k];
      }
      for (const v of Object.values(raw.data)) {
        if (Array.isArray(v) && v.length > 0 && typeof v[0] === 'object') return v;
      }
    }
    for (const v of Object.values(raw)) {
      if (Array.isArray(v) && v.length > 0 && typeof v[0] === 'object') return v;
    }
    return [];
  }

  async function gadtInit() {
    const auth = await getAuthContext();
    if (!auth.token) {
      return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu. Hãy mở tab vnEdu trước.' };
    }
    await warmGadtSession(false);
    const [
      shireRes,
      roleRes,
      tbmRes,
      tbmReviewRes,
      monRes,
      khoiRes,
      lopRes,
      loaiRes,
      spaceRes,
      pcgdRes,
      gvHasGaRes,
      smartCaRes,
    ] = await Promise.all([
      gadtGet('edu.gadt.shire', { json: 1 }).catch(() => null),
      gadtGet('edu.gadt.listRoleGv').catch(() => null),
      gadtGet('edu.gadt.dsToBoMonGv', { page: 1, start: 0, limit: 999 }).catch(() => null),
      gadtGet('edu.gadt.dsToBoMonQuyenKiemTra', { page: 1, start: 0, limit: 999 }).catch(() => null),
      gadtGet('edu.gadt.dsMonHoc', { page: 1, start: 0, limit: 999 }).catch(() => null),
      gadtGet('edu.gadt.dsKhoiHoc', { page: 1, start: 0, limit: 999 }).catch(() => null),
      gadtGet('edu.gadt.dsLopHoc', { menu_type: 1, page: 1, start: 0, limit: 999 }).catch(() => null),
      gadtGet('edu.gadt.dmLoaiGiaoAn', { page: 1, start: 0, limit: 999 }).catch(() => null),
      gadtGet('edu.gadt.checkOutOfSpace').catch(() => null),
      gadtPostForm('edu.gadt.getPhanCongGiangDay', { id: 0 }).catch(() => null),
      gadtGet('edu.gadt.dsGiaovienHasGa', { tt: 1, page: 1, start: 0, limit: 999 }).catch(() => null),
      getSmartCaInfoMobile().catch(() => null),
    ]);

    const khois = gadtNormalizeList(khoiRes);
    const firstKhoiId = khois.length > 0 ? String(khois[khois.length - 1].id || '9') : '9';
    const capHoc = String((auth.classes && auth.classes[0] && (auth.classes[0].cap_hoc || auth.classes[0].capHoc)) || '2');
    const tuanRes = await gadtGet('edu.gadt.getTuanHoc', {
      cap: capHoc,
      khoi_id: firstKhoiId,
      page: 1,
      start: 0,
      limit: 999,
    }).catch(() => []);

    const shire = (shireRes && shireRes.data) ? shireRes.data : {};
    const roleData = (roleRes && roleRes.data) ? roleRes.data : {};
    const tbmList = gadtNormalizeList(tbmRes).filter((x) => x && x.ten && String(x.ten) !== '0');
    const tbmReviewList = gadtNormalizeList(tbmReviewRes).filter((x) => x && x.ten && String(x.ten) !== '0');
    const canReview = tbmReviewList.length > 0 || (Array.isArray(roleData.roles) && roleData.roles.some((r) => String(r) === '2' || String(r) === '3' || String(r) === '4' || String(r) === '10'));

    const smartCaSafe = smartCaRes && smartCaRes.ok
      ? {
          ready: true,
          ownerName: smartCaRes.ownerName || smartCaRes.ten_tai_khoan_ks || '',
          validRange: smartCaRes.validRange || smartCaRes.ngay_hieu_luc || '',
          hasAccount: !!(smartCaRes.smartcaaccount || smartCaRes.tai_khoan_ks),
        }
      : { ready: false, ownerName: '', validRange: '', hasAccount: false };

    return {
      ok: true,
      capHoc,
      shire,
      roles: Array.isArray(roleData.roles) ? roleData.roles.map(String) : [],
      gvId: String((roleData.details && roleData.details.gv_id) || ''),
      canReview,
      toBoMons: tbmList,
      toBoMonReviews: tbmReviewList,
      monHocs: gadtNormalizeList(monRes),
      khoiHocs: khois,
      lopHocs: gadtNormalizeList(lopRes),
      loaiGiaoAns: gadtNormalizeList(loaiRes),
      tuanHocs: gadtNormalizeList(tuanRes),
      outOfSpace: (() => {
        if (!spaceRes || spaceRes.success !== false) return false;
        const m = String(spaceRes.msg || '').toLowerCase();
        if (m.includes('không có quyền') || m.includes('truy cập api') || m.includes('đăng nhập')) {
          return false;
        }
        return true;
      })(),
      outOfSpaceMsg: (() => {
        if (!spaceRes || spaceRes.success !== false) return '';
        const m = String(spaceRes.msg || '').trim();
        const low = m.toLowerCase();
        if (low.includes('không có quyền') || low.includes('truy cập api') || low.includes('đăng nhập')) {
          return '';
        }
        return m;
      })(),
      sessionExpired: (() => {
        const checkMsg = (r) => {
          const m = String((r && (r.msg || r.message || r.error)) || '').toLowerCase();
          return m.includes('không có quyền truy cập api') || m.includes('chưa đăng nhập') || m.includes('hết phiên');
        };
        return checkMsg(spaceRes) || checkMsg(roleRes) || checkMsg(monRes);
      })(),
      phanCong: (pcgdRes && pcgdRes.data) ? pcgdRes.data : {},
      teachersWithGa: gadtNormalizeList(gvHasGaRes),
      smartCa: smartCaSafe,
    };
  }

  async function gadtList(payload = {}) {
    const auth = await getAuthContext();
    if (!auth.token) {
      return {
        ok: false,
        error: 'Chưa có phiên đăng nhập vnEdu. Hãy mở tab vnEdu đăng nhập trước.',
        count: 0,
        items: [],
      };
    }

    const mode = String(payload.mode || 'mine');
    const cleanBase = {
      status: payload.status ?? 0,
      roleSignStt: payload.roleSignStt ?? 0,
      mon: payload.mon ?? 0,
      khoi: payload.khoi ?? 0,
      lop: payload.lop ?? 0,
      from_tuan: payload.from_tuan ?? 0,
      to_tuan: payload.to_tuan ?? 0,
      loai_giao_an: payload.loai_giao_an ?? 0,
      cap: payload.cap ?? 2,
      diem_truong_id: 0,
      page: payload.page ?? 1,
      start: ((Number(payload.page || 1) - 1) * Number(payload.limit || 100)),
      limit: payload.limit ?? 100,
    };

    const normName = (s) => String(s || '')
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .replace(/đ/g, 'd')
      .replace(/Đ/g, 'D')
      .replace(/\s+/g, ' ')
      .trim()
      .toLowerCase();

    const myNameNorm = normName(
      payload.teacher_name ||
      (auth.info && (auth.info.teacherName || auth.info.fullName || auth.info.tenGiaoVien || auth.info.name || auth.info.hoTen)) || ''
    );
    const myUidStr = String(auth.uid || '').trim();
    let myGvId = String(
      payload.gv_id ||
      (auth.info && (auth.info.giaoVienId || auth.info.gvId || auth.info.gv_id)) || ''
    ).trim();

    if (!myGvId && myNameNorm && Array.isArray(payload.teachers_with_ga)) {
      const matchedT = payload.teachers_with_ga.find((t) => {
        if (!t || typeof t !== 'object') return false;
        const tn = normName(t.ho_ten || t.ten || t.full_name || t.name || t.ten_gv || '');
        return tn && tn === myNameNorm;
      });
      if (matchedT && (matchedT.gv_id || matchedT.id)) {
        myGvId = String(matchedT.gv_id || matchedT.id).trim();
      }
    }

    // Lọc nghiêm ngặt: chỉ giữ lại giáo án của đúng giáo viên đang đăng nhập
    const filterStrictlyMine = (list, requireExplicitOwner = false) => {
      if (!Array.isArray(list) || list.length === 0) return [];
      const hasIdentity = Boolean(myGvId || myNameNorm || myUidStr);
      if (!hasIdentity) return requireExplicitOwner ? [] : list;
      return list.filter((it) => {
        if (!it || typeof it !== 'object') return false;
        const itemGvId = String(it.gv_id || it.giao_vien_id || it.teacher_id || '').trim();
        const itemUid = String(it.user_id || it.nguoi_tao_id || it.created_by || it.gv_user_id || '').trim();
        const itemName = normName(it.ho_ten || it.ten_gv || it.gv_name || it.nguoi_tao || it.full_name || '');

        // Nếu mục có tên GV và biết tên của tôi -> PHẢI khớp chính xác
        if (myNameNorm && itemName) {
          if (itemName !== myNameNorm) return false;
          return true;
        }
        // Nếu mục có gv_id và biết gv_id của tôi -> PHẢI khớp chính xác
        if (myGvId && itemGvId && itemGvId !== '0') {
          return itemGvId === myGvId;
        }
        // Nếu mục có user_id / nguoi_tao_id và biết uid của tôi -> PHẢI khớp chính xác
        if (myUidStr && itemUid && itemUid !== '0') {
          return itemUid === myUidStr;
        }
        // Không có trường định danh chủ sở hữu -> chỉ giữ nếu từ endpoint cá nhân thuần
        return !requireExplicitOwner;
      });
    };

    const baseParams = { ...cleanBase };
    if (mode === 'review') {
      baseParams.to_chuyen_mon = payload.to_chuyen_mon ?? 0;
      baseParams.tt = 0;
      baseParams.qtt = 1;
      baseParams.filter_gv = payload.filter_gv ?? 0;
      baseParams.filter_by = payload.filter_by ?? 2;
    } else {
      baseParams.share = 0;
      if (payload.to_chuyen_mon) baseParams.to_chuyen_mon = payload.to_chuyen_mon;
    }

    let res = await gadtGet('edu.gadt.dsGiaoAn', baseParams);
    let items = gadtNormalizeList(res);
    if (mode === 'mine') {
      items = filterStrictlyMine(items, false);
    }

    // Nếu API trả lỗi phiên/chưa khởi tạo module edu.gadt -> warm-up rồi gọi lại 1 lần
    if (res && (res._parseError || res.success === false)) {
      await warmGadtSession(true);
      res = await gadtGet('edu.gadt.dsGiaoAn', baseParams);
      items = gadtNormalizeList(res);
      if (mode === 'mine') {
        items = filterStrictlyMine(items, false);
      }
    }

    // Fallback đa tầng cho mode='mine' khi trả 0 giáo án
    if (mode === 'mine' && items.length === 0) {
      const limitVal = payload.limit ?? 150;
      const tbmIds = Array.isArray(payload.to_chuyen_mon_ids) ? payload.to_chuyen_mon_ids.map(String).filter(Boolean) : [];
      const revTbmIds = Array.isArray(payload.review_tbm_ids) ? payload.review_tbm_ids.map(String).filter(Boolean) : [];
      const allTbmIds = Array.from(new Set([...tbmIds, ...revTbmIds]));
      const firstTbmId = allTbmIds[0] || '';

      const attempts = [];

      // 0. Tự động gọi endpoint & tham số đọc trực tiếp từ module edu.gadt.giao_an của chính server vnEdu
      if (gadtDiscoveredMineCalls.length === 0) {
        await warmGadtSession(true);
      }
      for (const disc of gadtDiscoveredMineCalls) {
        attempts.push({ requireOwner: false, run: () => gadtGet(disc.callName, { ...cleanBase, ...disc.extraParams }) });
        attempts.push({ requireOwner: false, run: () => gadtGet(disc.callName, { page: 1, start: 0, limit: limitVal, ...disc.extraParams }) });
      }

      // 1. Tham số kèm so_ke_hoach=0
      attempts.push({ requireOwner: false, run: () => gadtGet('edu.gadt.dsGiaoAn', { ...cleanBase, so_ke_hoach: 0, share: 0 }) });
      // 2. KHÔNG gửi share, filter_by=1 (cá nhân) & filter_by=0
      attempts.push({ requireOwner: false, run: () => gadtGet('edu.gadt.dsGiaoAn', { ...cleanBase, to_chuyen_mon: 0, tt: 0, qtt: 0, filter_gv: myGvId || 0, filter_by: 1 }) });
      attempts.push({ requireOwner: true, run: () => gadtGet('edu.gadt.dsGiaoAn', { ...cleanBase, to_chuyen_mon: 0, tt: 0, qtt: 0, filter_gv: myGvId || 0, filter_by: 0 }) });
      // 3. tt=1
      attempts.push({ requireOwner: true, run: () => gadtGet('edu.gadt.dsGiaoAn', { ...cleanBase, to_chuyen_mon: 0, tt: 1, qtt: 0, filter_gv: myGvId || 0, filter_by: 0 }) });
      // 4. Kèm to_chuyen_mon & gv_id
      if (firstTbmId || myGvId) {
        attempts.push({
          requireOwner: true,
          run: () => gadtGet('edu.gadt.dsGiaoAn', {
            ...cleanBase, to_chuyen_mon: firstTbmId || 0, tt: 0, qtt: 0, filter_gv: myGvId || 0, filter_by: 1,
          }),
        });
      }
      // 5. Minimal GET / POST
      attempts.push({ requireOwner: true, run: () => gadtGet('edu.gadt.dsGiaoAn', { ...cleanBase, cap: 0 }) });
      attempts.push({ requireOwner: true, run: () => gadtGet('edu.gadt.dsGiaoAn', { page: 1, start: 0, limit: limitVal }) });
      attempts.push({ requireOwner: true, run: () => gadtPostForm('edu.gadt.dsGiaoAn', { ...cleanBase, to_chuyen_mon: 0, tt: 0, qtt: 0, so_ke_hoach: 0 }) });

      // 6. Fallback từ endpoint tổ chuyên môn (qtt=1, filter_by=2, KHÔNG có share=0) + LỌC NGHIÊM NGẶT đúng giáo viên đang đăng nhập
      const tbmSearchList = allTbmIds.length > 0 ? [...allTbmIds, '0'] : ['0'];
      attempts.push({
        requireOwner: true,
        run: async () => {
          const merged = [];
          const seenIds = new Set();
          for (const tid of tbmSearchList) {
            const rRev = await gadtGet('edu.gadt.dsGiaoAn', {
              ...cleanBase,
              to_chuyen_mon: tid,
              tt: 0,
              qtt: 1,
              filter_gv: myGvId || 0,
              filter_by: 2,
              status: 0,
            });
            const allRev = gadtNormalizeList(rRev);
            const mine = filterStrictlyMine(allRev, true);
            for (const it of mine) {
              const k = String(it.id || Math.random());
              if (!seenIds.has(k)) {
                seenIds.add(k);
                merged.push(it);
              }
            }
          }
          return merged.length > 0 ? { data: merged, count: merged.length } : null;
        },
      });

      for (const attempt of attempts) {
        try {
          const rTry = await attempt.run();
          const rawTry = gadtNormalizeList(rTry);
          const itTry = filterStrictlyMine(rawTry, attempt.requireOwner);
          if (itTry.length > 0) {
            res = rTry;
            items = itTry;
            break;
          }
        } catch (_) {}
      }
    }

    if (res && (res._parseError || res.success === false) && items.length === 0) {
      const rawMsg = String((res && (res.msg || res.message || res.error)) || '')
        .replace(/<[^>]+>/g, ' ')
        .replace(/\s+/g, ' ')
        .trim();
      const errText = rawMsg || (res._parseError
        ? 'vnEdu trả về trang HTML thay vì dữ liệu giáo án (có thể phiên đăng nhập hết hạn hoặc chưa mở module Giáo án).'
        : 'Không tải được danh sách giáo án từ vnEdu.');
      const lowErr = errText.toLowerCase();
      const sessionExpired = lowErr.includes('không có quyền truy cập api') || lowErr.includes('hết hạn') || lowErr.includes('chưa đăng nhập') || !!(res && res._parseError);
      return { ok: false, error: errText, sessionExpired, count: 0, items: [] };
    }

    const count = items.length;
    let respSummary = 'trống';
    if (Array.isArray(res)) {
      respSummary = `mảng(${res.length})`;
    } else if (res && typeof res === 'object') {
      const ks = Object.keys(res).slice(0, 6).join(', ');
      respSummary = ks || 'rỗng';
    } else if (res !== null && res !== undefined) {
      respSummary = String(res).slice(0, 40);
    }
    const discInfo = gadtDiscoveredMineCalls.length > 0
      ? ` • API: ${gadtDiscoveredMineCalls.map((d) => d.callName).slice(0, 2).join(',')}`
      : '';
    const debugHint = items.length === 0
      ? `Năm học ${auth.year || '?'} • Cấp ${payload.cap ?? 2}${discInfo} • Phản hồi: ${respSummary}`
      : '';
    return { ok: true, count, items, debugHint };
  }

  async function gadtSubmit(payload = {}) {
    const ids = Array.isArray(payload.ids) ? payload.ids.join(',') : String(payload.ids || '');
    if (!ids) return { ok: false, error: 'Chưa chọn giáo án để gửi duyệt.' };
    const res = await gadtGet('edu.gadt.submitForReview', { ids });
    return { ok: res && res.success !== false, msg: (res && res.msg) || 'Đã gửi duyệt giáo án.', data: res };
  }

  async function gadtCancelSubmit(payload = {}) {
    const id = String(payload.id || '');
    if (!id) return { ok: false, error: 'Thiếu ID giáo án.' };
    const res = await gadtGet('edu.gadt.huyGuiDuyet', { id });
    return { ok: res && res.success !== false, msg: (res && res.msg) || 'Đã hủy gửi duyệt.', data: res };
  }

  async function gadtDelete(payload = {}) {
    const ids = Array.isArray(payload.ids) ? payload.ids.join(',') : String(payload.ids || '');
    if (!ids) return { ok: false, error: 'Chưa chọn giáo án để xóa.' };
    const res = await gadtGet('edu.gadt.delete', { ids });
    return { ok: res && res.success !== false, msg: (res && res.msg) || 'Đã xóa giáo án.', data: res };
  }

  async function gadtReview(payload = {}) {
    const ids = Array.isArray(payload.ids) ? payload.ids.join(',') : String(payload.ids || '');
    const status = String(payload.status ?? '1');
    const comment = String(payload.comment || '');
    if (!ids) return { ok: false, error: 'Chưa chọn giáo án để xét duyệt.' };
    const res = await gadtPostForm('edu.gadt.doReview', {
      admin_right: '0',
      ids,
      status,
      comment,
      file_name: '',
      file_id: '',
      file_mimetype: '',
    });
    const cleanMsg = String((res && res.msg) || '').replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim();
    return { ok: res && res.success !== false, msg: cleanMsg || 'Đã cập nhật kết quả duyệt.', data: res };
  }

  async function gadtSignSmartCa(payload = {}) {
    const rawIds = Array.isArray(payload.ids) ? payload.ids : String(payload.ids || '').split(',').filter(Boolean);
    if (!rawIds.length) return { ok: false, error: 'Chưa chọn giáo án để ký số.' };
    const isTt = payload.tt ? 1 : 0;
    const skipOversize = payload.skipOversize !== false;

    const ca = await getSmartCaInfoMobile();
    const smartcaaccount = (ca && (ca.smartcaaccount || ca.tai_khoan_ks)) || '';
    const smartcaseri = (ca && (ca.smartcaseri || ca.seri)) || '';
    const smartcaid = String((ca && (ca.smartcaid || ca.id)) || localStorage.getItem('gadt_smartcaid') || '0').trim() || '0';
    const vaiTroId = String((ca && ca.vaiTroId) || localStorage.getItem('gadt_roleUserKs') || '').trim();
    if (!smartcaaccount || !smartcaseri) {
      return { ok: false, error: 'Không lấy được thông tin chứng thư số VNPT SmartCA. Hãy kiểm tra cấu hình ký số trên vnEdu.' };
    }

    // Đồng bộ localStorage đúng chuẩn Main.js của vnEdu trước khi mở khung ký số PDF
    try {
      localStorage.setItem('gadt_use_kyso', '1');
      localStorage.setItem('gadt_typeKyso', '2');
      localStorage.setItem('gadt_smartcaaccount', smartcaaccount);
      localStorage.setItem('gadt_smartcaseri', smartcaseri);
      localStorage.setItem('gadt_smartcaid', smartcaid);
      if (vaiTroId) localStorage.setItem('gadt_roleUserKs', vaiTroId);
    } catch (_) {}

    const listIdParam = JSON.stringify(rawIds.map((x) => Number(x) || String(x)));
    const getParams = {
      list_id: listIdParam,
      smartcaaccount,
      smartcaseri,
    };
    if (isTt) getParams.tt = 1;
    if (skipOversize) getParams.bo_qua_qua_dung_luong = 1;

    const fileRes = await gadtGet('edu.gadt.getFileKySoSmartCA', getParams);
    if (!fileRes || fileRes.success === false) {
      return { ok: false, error: (fileRes && fileRes.msg) || 'Không lấy được danh sách tệp ký số SmartCA.' };
    }
    const rawList = (fileRes.data && Array.isArray(fileRes.data.data))
      ? fileRes.data.data
      : (Array.isArray(fileRes.data) ? fileRes.data : []);
    if (!rawList.length) {
      return { ok: false, error: 'Không có tệp PDF hợp lệ để ký số SmartCA.' };
    }

    let checkTypeSmartCa = false;
    const dataGet = rawList.map((v) => {
      const isValidFileSize = typeof v.valid_file_size === 'undefined' ? true : !!v.valid_file_size;
      if (String(v.itype || '').toLowerCase() === 'pdf' && isValidFileSize) {
        checkTypeSmartCa = true;
      }
      return {
        ga_id: v.ga_id,
        file_id: v.file_id,
        version: v.version,
        itype: v.itype,
        valid_file_size: isValidFileSize,
      };
    });

    // Theo đúng Ds_giao_an.js & Giao_an_thanh_vien_to_bo_mon.js của vnEdu:
    // Tệp PDF BẮT BUỘC mở khung Module.Edu.Gadt.kyso.sign_smartca để chèn/duyệt vị trí chữ ký
    // (gọi trực tiếp SmartCAHashFile không có tọa độ chữ ký sẽ bị server báo "Bạn chưa thêm chữ ký!").
    if (checkTypeSmartCa) {
      if (!window.Ext || typeof window.Ext.create !== 'function') {
        return {
          ok: false,
          needVnEduDesktop: true,
          error: 'Giáo án PDF cần mở khung chèn chữ ký trên trang vnEdu. Hãy mở tab vnEdu đã đăng nhập rồi bấm Ký số lại.',
        };
      }
      try {
        if (typeof window.Ext.loadApplicationScript === 'function') {
          try { window.Ext.loadApplicationScript('app.kyso.lib.vnpt-plugin'); } catch (_) {}
          try { window.Ext.loadApplicationScript('app.kyso.lib.base64'); } catch (_) {}
          try { window.Ext.loadApplicationScript('module.edu.gadt.helpers'); } catch (_) {}
        }
        const winSuffix = String(Date.now());
        const parentWinId = 'dnt_gadt_parent_' + winSuffix;
        const winArgs = {
          parent: parentWinId,
          title: 'Ký số SmartCA',
          name: 'gadt_ky_so_smartca_' + winSuffix,
          data: dataGet,
          share: 0,
          store: {
            load: function () {},
            reload: function () {},
            removeAll: function () {},
          },
        };
        if (isTt) winArgs.tt = 1;

        await new Promise((resolve, reject) => {
          let settled = false;
          const finish = (err) => {
            if (settled) return;
            settled = true;
            if (err) reject(err);
            else resolve();
          };
          const openDlg = () => {
            try {
              const dlg = window.Ext.create('Module.Edu.Gadt.kyso.sign_smartca');
              if (!dlg || typeof dlg.createWindow !== 'function') {
                finish(new Error('Không khởi tạo được hộp thoại Module.Edu.Gadt.kyso.sign_smartca.'));
                return;
              }
              dlg.createWindow(winArgs);
              // Tối ưu hiển thị toàn màn hình trên điện thoại
              setTimeout(() => {
                try {
                  if (window.Ext.WindowManager) {
                    const activeWin = window.Ext.WindowManager.getActive();
                    if (activeWin) {
                      if (typeof activeWin.maximize === 'function') activeWin.maximize();
                      if (typeof activeWin.toFront === 'function') activeWin.toFront();
                    }
                  }
                } catch (_) {}
              }, 350);
              finish();
            } catch (e) {
              finish(e);
            }
          };

          const cls = window.Ext.ClassManager && window.Ext.ClassManager.get('Module.Edu.Gadt.kyso.sign_smartca');
          if (cls) {
            openDlg();
          } else if (typeof window.Ext.require === 'function') {
            const timer = setTimeout(() => openDlg(), 4500);
            window.Ext.require('Module.Edu.Gadt.kyso.sign_smartca', () => {
              clearTimeout(timer);
              openDlg();
            });
          } else {
            openDlg();
          }
        });

        return {
          ok: true,
          openedPlacementDialog: true,
          fileCount: dataGet.length,
          smartcaaccount,
          smartcaseri,
          smartcaid,
          msg: `Đã mở khung chèn chữ ký SmartCA (${dataGet.length} giáo án PDF) trên tab vnEdu. Kiểm tra vị trí chữ ký rồi bấm Ký số!`,
        };
      } catch (e) {
        return {
          ok: false,
          needVnEduDesktop: true,
          error: `Không mở được khung chèn chữ ký SmartCA trên vnEdu: ${(e && e.message) || e}`,
        };
      }
    }

    const hashForm = {
      'data[dataKy]': JSON.stringify(dataGet),
      smartcaaccount,
      smartcaseri,
      smartcaid,
    };
    if (isTt) hashForm.tt = 1;

    const hashRes = await gadtPostForm('edu.gadt.SmartCAHashFile', hashForm);
    if (!hashRes || hashRes.success === false) {
      return { ok: false, error: (hashRes && hashRes.msg) || 'Lỗi tạo mã băm SmartCA.' };
    }

    const signForm = {
      data: JSON.stringify(hashRes.data),
      smartcaaccount,
      smartcaseri,
      smartcaid,
    };
    if (isTt) signForm.tt = 1;

    const signRes = await gadtPostForm('edu.gadt.signSmartCA', signForm);
    if (!signRes || signRes.success === false) {
      return { ok: false, error: (signRes && signRes.msg) || 'Ký số SmartCA chưa thành công hoặc đã hết thời gian xác nhận.' };
    }
    return {
      ok: true,
      signedCount: dataGet.length,
      msg: (signRes && signRes.msg) || `Đã ký số SmartCA thành công ${dataGet.length} giáo án.`,
      data: signRes.data || null,
    };
  }

  async function gadtGetPpct(payload = {}) {
    const res = await gadtPostForm('edu.gadt.getPPCT', {
      khoi_hoc_id: String(payload.khoi_id || ''),
      'mon_hoc_id[]': Array.isArray(payload.mon_hoc_ids) ? payload.mon_hoc_ids : [String(payload.mon_hoc_id || '')],
      'lop_hoc_id[]': Array.isArray(payload.lop_hoc_ids) ? payload.lop_hoc_ids : String(payload.lop_hoc_id || '').split(',').filter(Boolean),
      'phan_mon_id[]': [String(payload.phan_mon_id || '0')],
      tiet1: String(payload.from_time || ''),
      tiet2: String(payload.to_time || payload.from_time || ''),
    });
    return { ok: res && res.success !== false, lectureContent: String((res && res.data) || '') };
  }

  async function gadtSaveMeta(payload = {}) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    const fd = new FormData();
    fd.append('id', String(payload.id || ''));
    fd.append('ten', String(payload.ten || ''));
    fd.append('loai_giao_an', String(payload.loai_giao_an || ''));
    fd.append('to_chuyen_mon', String(payload.to_chuyen_mon || ''));
    fd.append('khoi_id', String(payload.khoi_id || ''));
    const lopIds = Array.isArray(payload.lop_hoc_ids)
      ? payload.lop_hoc_ids
      : String(payload.lop_hoc_id || '').split(',').filter(Boolean);
    for (const lid of lopIds) fd.append('lop_hoc_id[]', String(lid));
    const monIds = Array.isArray(payload.mon_hoc_ids)
      ? payload.mon_hoc_ids
      : String(payload.mon_hoc_id || '').split(',').filter(Boolean);
    for (const mid of monIds) fd.append('mon_hoc_id[]', String(mid));
    fd.append('phan_mon_id[]', String(payload.phan_mon_id || '0'));
    fd.append('tu_tuan_hoc_id', String(payload.tu_tuan_hoc_id || '1'));
    fd.append('den_tuan_hoc_id', String(payload.den_tuan_hoc_id || payload.tu_tuan_hoc_id || '1'));
    fd.append('from_time', String(payload.from_time || ''));
    fd.append('to_time', String(payload.to_time || payload.from_time || ''));
    fd.append('chuong_trinh', String(payload.chuong_trinh || 'Cơ bản'));
    fd.append('lecture_content', String(payload.lecture_content || ''));
    fd.append('file_url', String(payload.file_url || ''));
    fd.append('file_name', String(payload.file_name || ''));
    fd.append('description', String(payload.description || ''));

    const url = `${origin}/v5/?call=edu.gadt.saveGiaoAn&my_token=${encodeURIComponent(token)}&app_nam_hoc=${encodeURIComponent(year)}&so_ke_hoach=0&my_user_id=${encodeURIComponent(uid)}`;
    const res = await gadtJsonFetch(url, { method: 'POST', body: fd });
    return {
      ok: res && res.success !== false,
      msg: (res && res.msg) || 'Đã lưu giáo án.',
      data: res && res.data ? res.data : null,
    };
  }

  async function gadtUploadFile(payload = {}) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    const b64 = String(payload.file_base64 || '').trim();
    const fileName = String(payload.file_name || 'giao_an.pdf').trim() || 'giao_an.pdf';
    if (!b64) return { ok: false, error: 'Thiếu dữ liệu tệp giáo án.' };

    const binStr = atob(b64);
    const bytes = new Uint8Array(binStr.length);
    for (let i = 0; i < binStr.length; i++) bytes[i] = binStr.charCodeAt(i);
    const ext = (fileName.split('.').pop() || '').toLowerCase();
    const fallbackMime = ext === 'pdf'
      ? 'application/pdf'
      : (ext === 'docx'
        ? 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
        : (ext === 'doc' ? 'application/msword' : 'application/octet-stream'));
    const mime = String(payload.file_mime || fallbackMime);
    const blob = new Blob([bytes], { type: mime });

    const fd = new FormData();
    fd.append('id', String(payload.id || ''));
    fd.append('ten', String(payload.ten || fileName.replace(/\.[^.]+$/, '')));
    fd.append('loai_giao_an', String(payload.loai_giao_an || ''));
    fd.append('to_chuyen_mon', String(payload.to_chuyen_mon || ''));
    fd.append('khoi_id', String(payload.khoi_id || ''));
    const lopIds = Array.isArray(payload.lop_hoc_ids)
      ? payload.lop_hoc_ids
      : String(payload.lop_hoc_id || '').split(',').filter(Boolean);
    for (const lid of lopIds) fd.append('lop_hoc_id[]', String(lid));
    const monIds = Array.isArray(payload.mon_hoc_ids)
      ? payload.mon_hoc_ids
      : String(payload.mon_hoc_id || '').split(',').filter(Boolean);
    for (const mid of monIds) fd.append('mon_hoc_id[]', String(mid));
    fd.append('phan_mon_id[]', String(payload.phan_mon_id || '0'));
    fd.append('tu_tuan_hoc_id', String(payload.tu_tuan_hoc_id || '1'));
    fd.append('den_tuan_hoc_id', String(payload.den_tuan_hoc_id || payload.tu_tuan_hoc_id || '1'));
    fd.append('from_time', String(payload.from_time || '1'));
    fd.append('to_time', String(payload.to_time || payload.from_time || '1'));
    fd.append('chuong_trinh', String(payload.chuong_trinh || 'Cơ bản'));
    fd.append('lecture_content', String(payload.lecture_content || ''));
    fd.append('file_url', '');
    fd.append('file_name', '');
    fd.append('toPdf', payload.to_pdf === false ? 'false' : 'true');
    fd.append('nenPdf', payload.nen_pdf === false ? 'false' : 'true');
    fd.append('description', String(payload.description || ''));
    fd.append('file', blob, fileName);

    const url = `${origin}/v5/?call=edu.gadt.saveGiaoAn&my_token=${encodeURIComponent(token)}&app_nam_hoc=${encodeURIComponent(year)}&so_ke_hoach=0&my_user_id=${encodeURIComponent(uid)}`;
    const res = await gadtJsonFetch(url, { method: 'POST', body: fd });
    const createdId = res && res.data && res.data.id ? String(res.data.id) : '';
    return {
      ok: res && res.success !== false,
      id: createdId,
      msg: (res && res.msg) || 'Đã tải lên giáo án.',
      data: res && res.data ? res.data : null,
    };
  }

  async function gadtViewUrl(payload = {}) {
    const origin = getOrigin();
    const params = {
      id: String(payload.id || ''),
      share: payload.share ?? 0,
    };
    if (payload.tt) params.tt = 1;
    const res = await gadtGet('edu.gadt.checkGaForView', params);
    if (!res || res.success === false || !res.data || !res.data.url) {
      return { ok: false, error: (res && res.msg) || 'Không mở được tệp giáo án.' };
    }
    const rel = String(res.data.url);
    const fullUrl = rel.startsWith('http') ? rel : `${origin}/v5/${rel.replace(/^\//, '')}`;
    return { ok: true, url: fullUrl, fileType: String(res.data.file_type || 'pdf') };
  }

  async function gadtGetComments(payload = {}) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    const thang = Number(payload.thang || (new Date().getMonth() + 1));
    const tbm = String(payload.to_chuyen_mon || '0');
    const body = new URLSearchParams();
    body.append('my_token', token);
    body.append('my_user_id', uid);
    body.append('app_nam_hoc', year);
    body.append('winid', 'dnt_mobile_nx_' + Date.now());
    body.append('nam_hoc', year);
    body.append('iThang', String(thang));
    body.append('to_chuyen_mon', tbm);
    const res = await fetch(`${origin}/v5/?load=edu.gadt.nhan_xet_tt_bgh&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`, {
      method: 'POST',
      credentials: 'include',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8' },
      body: body.toString(),
    });
    const html = await res.text();
    const doc = new DOMParser().parseFromString(html, 'text/html');
    const blocks = [];
    if (doc.querySelectorAll('textarea').length > 0) {
      doc.querySelectorAll('textarea').forEach((ta, i) => {
        const prev = ta.previousElementSibling;
        const label = (prev && prev.textContent ? prev.textContent.trim() : '') || `Nhận xét #${i + 1}`;
        const content = (ta.value || ta.textContent || '').trim();
        blocks.push({ label, content });
      });
    } else {
      const plain = (doc.body ? doc.body.innerText : '').trim();
      if (plain) blocks.push({ label: 'Nhận xét tháng ' + thang, content: plain });
    }
    return { ok: true, thang, blocks };
  }

  async function gadtQuickSummary() {
    const auth = await getAuthContext();
    if (!auth.token) return { ok: false, error: 'Chưa đăng nhập vnEdu.' };
    const [mineRes, tbmReviewRes] = await Promise.all([
      gadtList({ mode: 'mine', limit: 500 }).catch((e) => ({ ok: false, items: [], error: String(e?.message || e) })),
      gadtGet('edu.gadt.dsToBoMonQuyenKiemTra', { page: 1, start: 0, limit: 200 }).catch((e) => ({ ok: false, error: String(e?.message || e) })),
    ]);
    const mine = (mineRes && mineRes.items) || [];
    let draftCount = 0;
    let waitingTcmCount = 0;
    let waitingBghCount = 0;
    let approvedBghCount = 0;
    let rejectedTcmCount = 0;
    let rejectedBghCount = 0;
    let unsignedGvCount = 0;
    const unsignedGvNames = [];
    const statusItems = [];
    for (const it of mine) {
      const st = String(it.status || '');
      if (st === '4') draftCount++;
      else if (st === '3') waitingTcmCount++;
      else if (st === '5') waitingBghCount++;
      else if (st === '1' || st === '10') approvedBghCount++;
      else if (st === '6') rejectedTcmCount++;
      else if (st === '2') rejectedBghCount++;
      if (String(it.ks_status_gv || '0') !== '2' && st !== '0') {
        unsignedGvCount++;
        if (unsignedGvNames.length < 6) {
          const label = [it.ten || 'Giáo án', it.lop_hoc || it.mon_hoc || ''].filter(Boolean).join(' • ');
          if (label) unsignedGvNames.push(label);
        }
      }
      if (it.id !== undefined && it.id !== null && statusItems.length < 150) {
        statusItems.push({
          id: String(it.id),
          status: st,
          ten: String(it.ten || 'Giáo án'),
          mon_hoc: String(it.mon_hoc || ''),
          lop_hoc: String(it.lop_hoc || ''),
          tuan: String(it.tuan_display || it.tuan || ''),
        });
      }
    }
    const rejectedCount = rejectedTcmCount + rejectedBghCount;
    let pendingReviewCount = 0;
    const pendingReviewNames = [];
    const seenReviewIds = new Set();
    const reviewTbms = gadtNormalizeList(tbmReviewRes).filter((x) => x && x.id && String(x.id) !== '0' && String(x.ten) !== '0');
    const collectReviewItems = (items) => {
      for (const rv of items || []) {
        const rid = String(rv?.id || '');
        if (rid && seenReviewIds.has(rid)) continue;
        if (rid) seenReviewIds.add(rid);
        pendingReviewCount++;
        if (pendingReviewNames.length < 6) {
          const lbl = [rv?.ten || 'Giáo án', rv?.giao_vien || rv?.ten_gv || rv?.mon_hoc || ''].filter(Boolean).join(' • ');
          if (lbl) pendingReviewNames.push(lbl);
        }
      }
    };
    if (reviewTbms.length > 0) {
      const revList = await Promise.all(
        reviewTbms.slice(0, 6).map((tbm) =>
          gadtList({
            mode: 'review',
            to_chuyen_mon: tbm.id,
            status: 3,
            limit: 500,
          }).catch((e) => ({ ok: false, items: [], error: String(e?.message || e) }))
        )
      );
      for (const r of revList) collectReviewItems(r && r.items);
    } else {
      const revRes = await gadtList({
        mode: 'review',
        status: 3,
        limit: 500,
      }).catch((e) => ({ ok: false, items: [], error: String(e?.message || e) }));
      collectReviewItems(revRes && revRes.items);
    }
    return {
      ok: mineRes && mineRes.ok !== false,
      error: (mineRes && mineRes.error) || '',
      totalMine: mine.length,
      draftCount,
      waitingTcmCount,
      waitingBghCount,
      approvedBghCount,
      rejectedTcmCount,
      rejectedBghCount,
      rejectedCount,
      unsignedGvCount,
      unsignedGvNames,
      pendingReviewCount,
      pendingReviewNames,
      statusItems,
    };
  }


  // =========================================================================
  // SỔ ĐIỂM DANH HỌC SINH (GVCN & GV ĐƯỢC PHÂN QUYỀN)
  // =========================================================================
  async function diemDanhFetchLops(origin, token, uid, year, khoi) {
    const url = `${origin}/v5/?call=edu.so_diem_danh.getLopTheoQuyen&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const tryParams = [
      { diemTruongId: '0' },
      { diemTruongId: '' },
    ];
    for (const extra of tryParams) {
      const body = new URLSearchParams({
        my_token: token,
        my_user_id: String(uid || ''),
        app_nam_hoc: String(year),
        nam_hoc: String(year),
        khoi: String(khoi || ''),
        ...extra,
      });
      try {
        const resp = await fetch(url, {
          method: 'POST',
          credentials: 'include',
          headers: {
            'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
            'X-Requested-With': 'XMLHttpRequest',
          },
          body: body.toString(),
        });
        const txt = await resp.text();
        let json = null;
        try { json = JSON.parse(txt); } catch (_) {}
        const arr = extractList(json);
        const mapped = arr
          .filter((x) => x && (x.id || x.lop_hoc_id))
          .map((x) => ({
            id: String(x.id || x.lop_hoc_id || ''),
            khoi: String(x.khoi || khoi || ''),
            ten: String(x.ten || x.ten_lop || '').trim(),
            is2Buoi: String(x.lop_2buoi_ngay ?? x.is_2buoi ?? '0') === '1',
            gvcn: String(x.full_name || x.ten_gvcn || '').trim(),
          }));
        if (mapped.length > 0) return mapped;
      } catch (_) {}
    }
    return [];
  }

  async function diemDanhFetchMonths(origin, token, uid, year, khoi) {
    const qs = new URLSearchParams({
      call: 'app.edu.diem_danh.mam_non.diem_danh_mam_non.getThangPPCTForDiemDanh',
      _dc: String(Date.now()),
      my_user_id: String(uid || ''),
      app_nam_hoc: String(year),
      my_token: token,
      khoi: String(khoi || ''),
      page: '1',
      start: '0',
      limit: '25',
    });
    const resp = await fetch(`${origin}/v5/?${qs.toString()}`, {
      credentials: 'include',
      headers: { 'X-Requested-With': 'XMLHttpRequest' },
    });
    const txt = await resp.text();
    let json = null;
    try { json = JSON.parse(txt); } catch (_) {}
    const arr = extractList(json);
    return arr
      .filter((x) => x && x.id)
      .map((x) => ({
        id: String(x.id).trim(),
        label: String(x.value || x.ten || x.id).trim(),
      }));
  }

  async function diemDanhInit() {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) {
      return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu. Hãy mở tab vnEdu trước.' };
    }

    // 1. Lấy lớp chủ nhiệm của GV
    let homeroom = null;
    try {
      const hrBody = new URLSearchParams({
        my_token: token,
        my_user_id: String(uid || ''),
        app_nam_hoc: String(year),
        nam_hoc: String(year),
      });
      const hrResp = await fetch(
        `${origin}/v5/?call=edu.giao_vien.getLopChuNhiem&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`,
        {
          method: 'POST',
          credentials: 'include',
          headers: {
            'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
            'X-Requested-With': 'XMLHttpRequest',
          },
          body: hrBody.toString(),
        }
      );
      const hrJson = await hrResp.json();
      const d = hrJson && hrJson.data && typeof hrJson.data === 'object' ? hrJson.data : null;
      if (d && (d.lop_hoc_id || d.id)) {
        homeroom = {
          khoi: String(d.khoi || '').trim(),
          lopId: String(d.lop_hoc_id || d.id || '').trim(),
          ten: String(d.ten_lop || d.ten || '').trim(),
          is2Buoi: String(d.lop_2buoi_ngay ?? '0') === '1',
        };
      }
    } catch (_) {}

    // 2. Lấy danh sách khối học
    let khois = [];
    try {
      const kQs = new URLSearchParams({
        call: 'edu.khoi_hoc.getKhoiHoc',
        _dc: String(Date.now()),
        my_user_id: String(uid || ''),
        app_nam_hoc: String(year),
        my_token: token,
        page: '1',
        start: '0',
        limit: '25',
      });
      const kResp = await fetch(`${origin}/v5/?${kQs.toString()}`, {
        credentials: 'include',
        headers: { 'X-Requested-With': 'XMLHttpRequest' },
      });
      const kJson = await kResp.json();
      khois = extractList(kJson)
        .filter((x) => x && x.id)
        .map((x) => ({
          id: String(x.id).trim(),
          ten: String(x.ten || `Khối ${x.id}`).trim(),
        }));
    } catch (_) {}

    let selectedKhoi = (homeroom && homeroom.khoi) || (khois[0] && khois[0].id) || '';
    let lops = [];
    if (selectedKhoi) {
      try {
        lops = await diemDanhFetchLops(origin, token, uid, year, selectedKhoi);
      } catch (_) {}
    }
    if (lops.length === 0 && khois.length > 0) {
      for (const k of khois) {
        if (k.id === selectedKhoi) continue;
        try {
          const tryLops = await diemDanhFetchLops(origin, token, uid, year, k.id);
          if (tryLops.length > 0) {
            selectedKhoi = k.id;
            lops = tryLops;
            break;
          }
        } catch (_) {}
      }
    }

    if (lops.length === 0) {
      try {
        const allAuthLops = await diemDanhFetchLops(origin, token, uid, year, '');
        if (allAuthLops.length > 0) {
          lops = allAuthLops;
          if (!selectedKhoi && allAuthLops[0].khoi) {
            selectedKhoi = allAuthLops[0].khoi;
          }
        }
      } catch (_) {}
    }
    if (lops.length === 0 && homeroom && homeroom.lopId) {
      lops = [{
        id: homeroom.lopId,
        khoi: homeroom.khoi || selectedKhoi || '',
        ten: homeroom.ten || 'Lớp chủ nhiệm',
        is2Buoi: homeroom.is2Buoi === true,
        gvcn: '',
      }];
      if (!selectedKhoi && homeroom.khoi) selectedKhoi = homeroom.khoi;
      if (khois.length === 0 && selectedKhoi) {
        khois = [{ id: selectedKhoi, ten: `Khối ${selectedKhoi}` }];
      }
    }
    if (lops.length === 0) {
      return {
        ok: false,
        error: 'Chưa tải được danh sách lớp điểm danh (hãy kiểm tra phiên đăng nhập vnEdu hoặc quyền sổ điểm danh).',
      };
    }

    let selectedLop = null;
    if (homeroom && homeroom.lopId) {
      selectedLop = lops.find((l) => l.id === homeroom.lopId) || null;
    }
    if (!selectedLop && lops.length > 0) {
      selectedLop = lops[0];
    }

    let months = [];
    if (selectedKhoi) {
      try {
        months = await diemDanhFetchMonths(origin, token, uid, year, selectedKhoi);
      } catch (_) {}
    }

    // Chọn tháng hiện tại theo giờ VN (+7)
    const nowVn = new Date(Date.now() + 7 * 3600 * 1000);
    const curM = nowVn.getUTCMonth() + 1;
    const curY = nowVn.getUTCFullYear();
    const curMonthId = `${curM}-${curY}`;
    let defaultMonth =
      months.find((m) => m.id === curMonthId) ||
      months.find((m) => m.id.startsWith(`${curM}-`)) ||
      (months.length > 0 ? months[months.length - 1] : { id: curMonthId, label: `Tháng ${curM} - ${curY}` });

    return {
      ok: true,
      year: String(year),
      homeroom,
      khois,
      selectedKhoi,
      lops,
      selectedLop,
      months,
      defaultMonth,
    };
  }

  async function diemDanhGetLops(payload) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu.' };
    const khoi = String(payload?.khoi || '').trim();
    if (!khoi) return { ok: false, error: 'Thiếu mã khối.' };
    const [lops, months] = await Promise.all([
      diemDanhFetchLops(origin, token, uid, year, khoi),
      diemDanhFetchMonths(origin, token, uid, year, khoi),
    ]);
    return { ok: true, khoi, lops, months };
  }

  async function diemDanhLoad(payload) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) {
      return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu.' };
    }
    const khoi = String(payload?.khoi || '').trim();
    const lopId = String(payload?.lopId || payload?.lop || '').trim();
    const thang = String(payload?.thang || '').trim();
    const tenThang = String(payload?.tenThang || payload?.ten_thang || thang).trim();
    if (!lopId || !thang) {
      return { ok: false, error: 'Thiếu thông tin lớp hoặc tháng điểm danh.' };
    }

    const winid =
      'dnt' +
      Math.random().toString(16).slice(2) +
      Date.now().toString(16);

    const body = new URLSearchParams({
      my_token: token,
      my_user_id: String(uid || ''),
      app_nam_hoc: String(year),
      winid,
      nam_hoc: String(year),
      lop: lopId,
      thang,
      ten_thang: tenThang,
      khoi,
    });

    const url = `${origin}/v5/?load=edu.so_diem_danh.nhap&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const resp = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: body.toString(),
    });
    const html = await resp.text();
    if (!resp.ok || !html || html.trim().length < 50) {
      return { ok: false, error: `Không tải được sổ điểm danh (HTTP ${resp.status}).` };
    }

    const doc = new DOMParser().parseFromString(html, 'text/html');
    const form = doc.querySelector('form');
    const getHidden = (name) => {
      const el = (form || doc).querySelector(`input[name="${name}"]`);
      return el ? String(el.getAttribute('value') || el.value || '').trim() : '';
    };
    const hiddenFields = {
      iNamHoc: getHidden('iNamHoc') || String(year),
      iLopId: getHidden('iLopId') || lopId,
      iThang: getHidden('iThang') || (thang.split('-')[0] || ''),
      iNam: getHidden('iNam') || (thang.split('-')[1] || String(year)),
    };

    const rawTextHeader = (doc.body?.textContent || '').replace(/\s+/g, ' ');
    let gvcnName = '';
    const mGvcn = rawTextHeader.match(/Giáo viên chủ nhiệm:\s*([^Q]+?)(?:Quyền hạn:|$)/i);
    if (mGvcn) gvcnName = mGvcn[1].trim();
    let quyenHan = '';
    const mQuyen = rawTextHeader.match(/Quyền hạn:\s*([^\n]+?)(?:STT|Mã học sinh|$)/i);
    if (mQuyen) quyenHan = mQuyen[1].trim();

    const table = doc.querySelector('table.table') || doc.querySelector('table[id*="dvDiemDanh"]');
    if (!table) {
      return {
        ok: false,
        error: 'Không tìm thấy bảng điểm danh trong phản hồi từ vnEdu.',
      };
    }

    // Parse header rows (days 1..31 & weekdays T2..CN)
    const headRow = table.querySelector('tr.head');
    const head1Row = table.querySelector('tr.head1');
    const dayNumbers = [];
    if (headRow) {
      const tds = Array.from(headRow.querySelectorAll('td, th'));
      for (const td of tds) {
        const txt = (td.textContent || '').trim();
        if (/^\d{1,2}$/.test(txt)) {
          const n = parseInt(txt, 10);
          if (n >= 1 && n <= 31) dayNumbers.push(n);
        }
      }
    }
    const weekdayMeta = [];
    if (head1Row) {
      const tds = Array.from(head1Row.querySelectorAll('td, th'));
      for (const td of tds) {
        const cb = td.querySelector('input.khoa-diem-danh-theo-ngay, input[type="checkbox"]');
        const txt = (td.textContent || '').replace(/\s+/g, ' ').trim();
        if (/^(T[2-7]|CN)$/i.test(txt)) {
          weekdayMeta.push({
            weekday: txt.toUpperCase(),
            locked: cb ? Boolean(cb.checked || cb.hasAttribute('checked')) : false,
            lockName: cb ? String(cb.getAttribute('name') || '') : '',
          });
        }
      }
    }

    const daysMap = new Map();
    dayNumbers.forEach((dNum, idx) => {
      const wm = weekdayMeta[idx] || {};
      const wd = wm.weekday || '';
      daysMap.set(dNum, {
        day: dNum,
        weekday: wd,
        editable: false,
        locked: Boolean(wm.locked),
        isToday: false,
        isSat: wd === 'T7',
        isSun: wd === 'CN',
      });
    });

    // Parse student rows
    const allRows = Array.from(table.querySelectorAll('tr'));
    const students = [];
    let anyEditableInput = false;

    for (const tr of allRows) {
      if (tr.classList.contains('head') || tr.classList.contains('head1')) continue;
      const tds = Array.from(tr.children).filter((el) => el.tagName === 'TD');
      if (tds.length < 5 + dayNumbers.length) continue;

      const sttText = (tds[0].textContent || '').trim();
      if (!/^\d+$/.test(sttText)) continue;

      const stt = parseInt(sttText, 10);
      const maHs = (tds[1].textContent || tr.getAttribute('id') || '').trim();
      const hoDem = (tds[2].textContent || '').trim();
      const ten = (tds[3].textContent || '').trim();
      const hoTen = `${hoDem} ${ten}`.replace(/\s+/g, ' ').trim();
      const ngaySinh = (tds[4].textContent || '').trim();

      const cells = {};
      let attId = '';

      for (let i = 0; i < dayNumbers.length; i++) {
        const dNum = dayNumbers[i];
        const td = tds[5 + i];
        if (!td) continue;
        const title = String(td.getAttribute('title') || '').replace(/\s+/g, ' ').trim();
        const styleStr = String(td.getAttribute('style') || '').toUpperCase();
        const inp = td.querySelector('input.input_diem, input[name^="txt_"]');
        const dayObj = daysMap.get(dNum);

        if (dayObj) {
          if (title.toLowerCase().includes('hôm nay') || styleStr.includes('#B0F7B4')) {
            dayObj.isToday = true;
          }
          if (styleStr.includes('#F0FAAD')) dayObj.isSat = true;
          if (styleStr.includes('#FAADB2')) dayObj.isSun = true;
        }

        if (inp) {
          const fName = String(inp.getAttribute('name') || inp.getAttribute('id') || '').trim();
          const aAttr = String(inp.getAttribute('a') || '').trim();
          if (aAttr && !attId) attId = aAttr;
          const val = String(inp.getAttribute('value') ?? inp.value ?? '').trim().toUpperCase();
          const editable = !inp.disabled && !inp.readOnly;
          if (editable) {
            anyEditableInput = true;
            if (dayObj) dayObj.editable = true;
          }
          cells[String(dNum)] = {
            name: fName,
            value: val,
            editable,
            title,
          };
        } else {
          const rawVal = (td.textContent || '').replace(/\u00a0/g, '').trim().toUpperCase();
          cells[String(dNum)] = {
            name: '',
            value: rawVal,
            editable: false,
            title,
          };
        }
      }

      const tailIdx = 5 + dayNumbers.length;
      const parseNumCell = (idx) => {
        if (idx >= tds.length) return 0;
        const raw = (tds[idx].textContent || '').replace(/[^\d.]/g, '');
        return raw ? Number(raw) : 0;
      };

      students.push({
        stt,
        maHs,
        hoTen,
        ngaySinh,
        attId,
        cells,
        totalTs: parseNumCell(tailIdx),
        totalP: parseNumCell(tailIdx + 1),
        totalK: parseNumCell(tailIdx + 2),
        totalBoTiet: parseNumCell(tailIdx + 3),
      });
    }

    const days = Array.from(daysMap.values()).sort((a, b) => a.day - b.day);
    const canEdit =
      anyEditableInput ||
      normVn(quyenHan).includes('co quyen nhap');

    return {
      ok: true,
      gvcnName,
      quyenHan,
      canEdit,
      hiddenFields,
      days,
      students,
    };
  }


  // =========================================================================
  // SỔ ĐIỂM GIÁO VIÊN — ĐỌC & ĐẨY ĐIỂM / NHẬN XÉT TRÊN TRANG NHẬP ĐIỂM VNEDU
  // =========================================================================
  function sdgvNormName(str) {
    return String(str || '')
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .replace(/đ/g, 'd')
      .replace(/Đ/g, 'D')
      .toLowerCase()
      .replace(/\s+/g, ' ')
      .trim();
  }

  function sdgvCollectDocs() {
    const docs = [];
    const visited = new Set();
    function walk(win) {
      try {
        if (!win || !win.document || visited.has(win.document)) return;
        visited.add(win.document);
        docs.push(win.document);
        const frames = win.frames || [];
        for (let i = 0; i < frames.length; i++) {
          try { walk(frames[i]); } catch (_) {}
        }
      } catch (_) {}
    }
    walk(window);
    return docs;
  }

  function sdgvFindGradebookRows() {
    const docs = sdgvCollectDocs();
    let best = null;
    for (const doc of docs) {
      const tables = Array.from(doc.querySelectorAll('table'));
      for (const tbl of tables) {
        const rows = Array.from(tbl.querySelectorAll('tr'));
        if (rows.length < 3) continue;
        const parsedRows = [];
        for (const tr of rows) {
          const inputs = Array.from(tr.querySelectorAll('input:not([type="hidden"]):not([type="checkbox"]):not([type="radio"]), textarea, select'));
          if (inputs.length < 2) continue;
          const cells = Array.from(tr.querySelectorAll('td'));
          let hoTen = '';
          let ngaySinh = '';
          for (const td of cells) {
            if (td.querySelector('input, textarea, select')) continue;
            const txt = (td.innerText || td.textContent || '').replace(/\s+/g, ' ').trim();
            if (!hoTen && txt.length >= 5 && txt.includes(' ') && !/^\d+([.,/-]\d+)*$/.test(txt)) {
              hoTen = txt;
              continue;
            }
            if (!ngaySinh && (/^\d{1,2}[/.-]\d{1,2}[/.-]\d{4}$/.test(txt) || /^\d{4}[/-]\d{1,2}[/-]\d{1,2}$/.test(txt))) {
              ngaySinh = txt;
            }
          }
          if (!hoTen) continue;
          parsedRows.push({ tr, hoTen, ngaySinh, normName: sdgvNormName(hoTen), inputs });
        }
        if (parsedRows.length >= 2 && (!best || parsedRows.length > best.rows.length)) {
          best = { doc, tbl, rows: parsedRows };
        }
      }
    }
    return best;
  }

  function sdgvClassifyInputs(inputs) {
    const tx = [];
    let gk = null;
    let ck = null;
    let thiLai = null;
    let nx = null;
    const unknown = [];
    for (const el of inputs) {
      if (el.disabled || el.readOnly) continue;
      const tag = (el.tagName || '').toLowerCase();
      const meta = (
        (el.name || '') + ' ' +
        (el.id || '') + ' ' +
        (el.className || '') + ' ' +
        (el.getAttribute('data-col') || '') + ' ' +
        (el.getAttribute('placeholder') || '') + ' ' +
        (el.getAttribute('title') || '')
      ).toLowerCase();
      if (tag === 'textarea' || /nhan.?xet|nx\b|comment|ghi.?chu|ghichu|dg\b/.test(meta)) {
        if (!nx) nx = el;
      } else if (/thi.?lai|thilai|retest/.test(meta)) {
        if (!thiLai) thiLai = el;
      } else if (/cuoi.?ky|ck\b|diem_ck|ddgck|thi\b/.test(meta)) {
        if (!ck) ck = el;
      } else if (/giua.?ky|gk\b|diem_gk|ddggk/.test(meta)) {
        if (!gk) gk = el;
      } else if (/thuong.?xuyen|tx\b|mieng|15p|diem_tx|ddgtx|hs1/.test(meta)) {
        tx.push(el);
      } else {
        unknown.push(el);
      }
    }
    // Heuristic fallback when vnEdu grid uses positional columns without semantic names
    if (tx.length === 0 && !gk && !ck && unknown.length >= 2) {
      const last = unknown[unknown.length - 1];
      if (!nx && last && ((last.maxLength && last.maxLength > 20) || (last.offsetWidth && last.offsetWidth > 120))) {
        nx = unknown.pop();
      }
      if (unknown.length >= 3) {
        ck = unknown.pop();
        gk = unknown.pop();
        while (unknown.length > 0 && tx.length < 6) tx.push(unknown.shift());
      } else {
        while (unknown.length > 0 && tx.length < 6) tx.push(unknown.shift());
      }
    }
    return { tx: tx.slice(0, 6), gk, ck, thiLai, nx };
  }

  function sdgvSetInputValue(el, val) {
    if (!el || val === undefined || val === null) return false;
    const strVal = String(val).trim();
    if (!strVal) return false;
    const prev = String(el.value || '').trim();
    if (prev === strVal) return false;
    const proto = el.tagName.toLowerCase() === 'textarea'
      ? HTMLTextAreaElement.prototype
      : HTMLInputElement.prototype;
    const desc = Object.getOwnPropertyDescriptor(proto, 'value');
    if (desc && desc.set) desc.set.call(el, strVal);
    else el.value = strVal;
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
    el.dispatchEvent(new Event('blur', { bubbles: true }));
    return true;
  }

  async function soDiemGvFetch(payload) {
    const found = sdgvFindGradebookRows();
    if (!found || !found.rows.length) {
      return {
        ok: false,
        needOpenPage: true,
        error: 'Chưa phát hiện bảng Nhập điểm đang mở trên tab vnEdu. Thầy/cô hãy mở đúng lớp & môn trong mục Quản lý học tập -> Nhập điểm trên tab vnEdu rồi quay lại bấm Tải điểm.',
      };
    }
    const students = [];
    for (const r of found.rows) {
      const cols = sdgvClassifyInputs(r.inputs);
      const txVals = cols.tx.map((el) => String(el.value || '').trim());
      while (txVals.length < 4) txVals.push('');
      students.push({
        hoTen: r.hoTen,
        ngaySinh: r.ngaySinh || '',
        tx: txVals,
        gk: cols.gk ? String(cols.gk.value || '').trim() : '',
        ck: cols.ck ? String(cols.ck.value || '').trim() : '',
        diemThiLai: cols.thiLai ? String(cols.thiLai.value || '').trim() : '',
        nhanXet: cols.nx ? String(cols.nx.value || '').trim() : '',
      });
    }
    return {
      ok: true,
      count: students.length,
      students,
    };
  }

  async function soDiemGvUpload(payload) {
    const found = sdgvFindGradebookRows();
    if (!found || !found.rows.length) {
      return {
        ok: false,
        needOpenPage: true,
        error: 'Chưa phát hiện bảng Nhập điểm đang mở trên tab vnEdu. Hãy mở đúng bảng điểm lớp & môn trên tab vnEdu trước khi đẩy điểm.',
      };
    }
    const items = Array.isArray(payload?.students) ? payload.students : [];
    const normDob = (raw) => {
      const s = String(raw || '').trim();
      if (!s) return '';
      const iso = s.match(/^(\d{4})[/-](\d{1,2})[/-](\d{1,2})/);
      if (iso) return `${iso[3].padStart(2, '0')}/${iso[2].padStart(2, '0')}/${iso[1]}`;
      const dmy = s.match(/^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})$/);
      if (dmy) return `${dmy[1].padStart(2, '0')}/${dmy[2].padStart(2, '0')}/${dmy[3]}`;
      return s;
    };
    const byNameQueue = new Map();
    const itemEntries = [];
    for (const it of items) {
      const key = sdgvNormName(it?.hoTen || '');
      if (!key) continue;
      const entry = { item: it, key, dob: normDob(it?.ngaySinh || ''), used: false };
      itemEntries.push(entry);
      if (!byNameQueue.has(key)) byNameQueue.set(key, []);
      byNameQueue.get(key).push(entry);
    }
    let matchedCount = 0;
    let updatedCells = 0;
    const unmatchedNames = [];

    for (const r of found.rows) {
      const candidates = byNameQueue.get(r.normName);
      if (!candidates || !candidates.length) continue;
      const rowDob = normDob(r.ngaySinh || '');
      let picked = null;
      if (rowDob) {
        picked = candidates.find((c) => !c.used && c.dob && c.dob === rowDob) || null;
      }
      if (!picked) {
        picked = candidates.find((c) => !c.used) || null;
      }
      if (!picked) continue;
      picked.used = true;
      const item = picked.item;
      matchedCount++;
      const cols = sdgvClassifyInputs(r.inputs);
      const txArr = Array.isArray(item.tx) ? item.tx : [];
      for (let i = 0; i < cols.tx.length && i < txArr.length; i++) {
        if (sdgvSetInputValue(cols.tx[i], txArr[i])) updatedCells++;
      }
      if (cols.gk && item.gk !== undefined && sdgvSetInputValue(cols.gk, item.gk)) {
        updatedCells++;
      }
      if (cols.ck && item.ck !== undefined && sdgvSetInputValue(cols.ck, item.ck)) {
        updatedCells++;
      }
      if (cols.thiLai && item.diemThiLai !== undefined && sdgvSetInputValue(cols.thiLai, item.diemThiLai)) {
        updatedCells++;
      }
      if (cols.nx && item.nhanXet !== undefined && sdgvSetInputValue(cols.nx, item.nhanXet)) {
        updatedCells++;
      }
    }

    for (const entry of itemEntries) {
      if (!entry.used) unmatchedNames.push(entry.item.hoTen);
    }

    let savedClicked = false;
    if (payload?.autoSave && matchedCount > 0) {
      const btns = Array.from(found.doc.querySelectorAll('button, input[type="button"], input[type="submit"], a.x-btn'));
      const saveBtn = btns.find((b) => {
        const t = (b.innerText || b.value || b.textContent || '').trim().toLowerCase();
        return t === 'lưu' || t === 'lưu lại' || t === 'cập nhật' || t.startsWith('lưu điểm');
      });
      if (saveBtn) {
        saveBtn.click();
        savedClicked = true;
      }
    }

    return {
      ok: true,
      matchedCount,
      updatedCells,
      unmatchedNames: unmatchedNames.slice(0, 15),
      savedClicked,
    };
  }


  async function teachersFetchPhotos(payload) {
    const origin = getOrigin();
    const { token, year, uid, classes } = await getAuthContext();
    if (!token) {
      return { ok: false, error: 'Chưa đăng nhập vnEdu hoặc hết phiên làm việc.' };
    }
    const capHoc = String((classes && classes[0] && (classes[0].cap_hoc || classes[0].capHoc)) || '2');

    const fetchArr = async (url) => {
      try {
        const ctrl = new AbortController();
        const tm = setTimeout(() => ctrl.abort(), 8000);
        const resp = await fetch(url, {
          credentials: 'include',
          headers: { 'X-Requested-With': 'XMLHttpRequest' },
          signal: ctrl.signal,
        });
        clearTimeout(tm);
        if (!resp.ok) return [];
        const txt = await resp.text();
        let data;
        try { data = JSON.parse(txt); } catch (_) { return []; }
        if (Array.isArray(data)) return data;
        for (const k of ['data', 'rows', 'items', 'list', 'result', 'records']) {
          if (Array.isArray(data?.[k])) return data[k];
          if (Array.isArray(data?.data?.[k])) return data.data[k];
        }
        return [];
      } catch (_) {
        return [];
      }
    };

    const resolveTeacherPhoto = (obj) => {
      if (!obj || typeof obj !== 'object') return '';
      const imgId = _hsCleanStr(obj.image_id || obj.avatar_id || obj.file_id || obj.anh_id);
      if (imgId && imgId !== '0' && imgId !== '106512') {
        return `${origin}/v5/file/download/${encodeURIComponent(imgId)}.html`;
      }
      const keys = ['avatar', 'anh_dai_dien', 'anh', 'anh_gv', 'anh_cb', 'hinh_anh', 'photo', 'avatar_url', 'image_url', 'url_anh', 'link_anh', 'path_anh', 'image', 'img'];
      for (const k of keys) {
        const raw = _hsCleanStr(obj[k]);
        if (!raw || raw === 'null' || raw.includes('106512') || raw.includes('no-avatar') || raw.includes('default')) continue;
        let url = raw;
        if (url.includes('<img')) {
          const m = url.match(/src=["']([^"']+)["']/i);
          if (m && m[1]) url = m[1].trim();
        }
        if (/^data:image\//i.test(url) || /^https?:\/\//i.test(url)) return url;
        if (url.startsWith('//')) return `${window.location.protocol}${url}`;
        if (url.startsWith('/')) return `${origin}${url}`;
        return `${origin}/v5/${url.replace(/^\/+/, '')}`;
      }
      return '';
    };

    const teacherMap = new Map();
    const mergeTeacher = (item) => {
      if (!item || typeof item !== 'object') return;
      const id = _hsCleanStr(item.id ?? item.giao_vien_id ?? item.gv_id ?? item.can_bo_id ?? item.giaoVienId);
      const name = _hsCleanStr(item.ho_ten ?? item.hoten ?? item.full_name ?? item.ten_giao_vien ?? item.ten_gv ?? item.ten_can_bo ?? item.name ?? item.ten);
      if (!name || name.length < 2) return;
      const key = id && id !== '0' ? `id:${id}` : `name:${name.toLowerCase()}`;
      const photoUrl = resolveTeacherPhoto(item);
      const toCm = _hsCleanStr(item.ten_to ?? item.to_chuyen_mon ?? item.ten_to_chuyen_mon ?? item.bo_mon ?? item.mon_day);
      const cur = teacherMap.get(key);
      if (!cur) {
        teacherMap.set(key, { id, hoTen: name, toChuyenMon: toCm, photoUrl, raw: item });
      } else {
        if (!cur.photoUrl && photoUrl) cur.photoUrl = photoUrl;
        if (!cur.toChuyenMon && toCm) cur.toChuyenMon = toCm;
        if (!cur.id && id) cur.id = id;
      }
    };

    const endpoints = [
      { call: 'edu.giao_vien.getList', nam_hoc: year, cap_hoc: capHoc, page: '1', start: '0', limit: '1000' },
      { call: 'edu.giao_vien.getGiaoVien', nam_hoc: year, cap_hoc: capHoc, page: '1', start: '0', limit: '1000' },
      { call: 'edu.can_bo.getList', nam_hoc: year, cap_hoc: capHoc, page: '1', start: '0', limit: '1000' },
      { call: 'edu.ho_so_can_bo.getList', nam_hoc: year, cap_hoc: capHoc, page: '1', start: '0', limit: '1000' },
      { call: 'edu.lich_bao_giang.getGiaoVien', namHoc: year, capHoc, toChuyenMon: '0', diemTruongKHDH: '0', page: '1', start: '0', limit: '1000' },
      { call: 'edu.gadt.listGiaoVien', nam_hoc: year, to_chuyen_mon_id: '0', page: '1', start: '0', limit: '1000' },
      { call: 'app.sodaubai.serv.so_dau_bai.getGiaoVien', cap_hoc: capHoc, page: '1', start: '0', limit: '1000' },
    ];
    for (const ep of endpoints) {
      const qs = new URLSearchParams({
        ...ep,
        _dc: String(Date.now()),
        my_user_id: String(uid || ''),
        app_nam_hoc: year,
        my_token: token,
      });
      const arr = await fetchArr(`${origin}/v5/?${qs.toString()}`);
      for (const it of arr) mergeTeacher(it);
      let hasAnyPhoto = false;
      for (const v of teacherMap.values()) { if (v.photoUrl) { hasAnyPhoto = true; break; } }
      if (teacherMap.size >= 5 && hasAnyPhoto) break;
    }

    const list = Array.from(teacherMap.values());
    if (list.length === 0) {
      return { ok: true, teachers: [], totalTeachers: 0, withPhoto: 0 };
    }

    const missingPhoto = list.filter((t) => !t.photoUrl && t.id && t.id !== '0');
    if (missingPhoto.length > 0 && missingPhoto.length === list.length) {
      const detailCalls = [
        (tid) => ({ call: 'edu.giao_vien.getInfo', id: tid, giao_vien_id: tid }),
        (tid) => ({ call: 'edu.giao_vien.getInfoById', id: tid, giao_vien_id: tid }),
        (tid) => ({ call: 'edu.can_bo.getInfo', id: tid, can_bo_id: tid }),
      ];
      let workingDetailFn = null;
      const sample = missingPhoto[0];
      for (const fn of detailCalls) {
        const qs = new URLSearchParams({
          ...fn(sample.id),
          _dc: String(Date.now()),
          my_user_id: String(uid || ''),
          app_nam_hoc: year,
          my_token: token,
        });
        try {
          const resp = await fetch(`${origin}/v5/?${qs.toString()}`, {
            credentials: 'include',
            headers: { 'X-Requested-With': 'XMLHttpRequest' },
          });
          if (!resp.ok) continue;
          const j = JSON.parse(await resp.text());
          const obj = Array.isArray(j?.data) ? j.data[0] : (j?.data && typeof j.data === 'object' ? j.data : j);
          const pUrl = resolveTeacherPhoto(obj);
          if (pUrl) {
            sample.photoUrl = pUrl;
            workingDetailFn = fn;
            break;
          }
        } catch (_) {}
      }
      if (workingDetailFn) {
        let idx = 1;
        const workers = Array.from({ length: 4 }, async () => {
          while (idx < missingPhoto.length) {
            const cur = missingPhoto[idx++];
            try {
              const qs = new URLSearchParams({
                ...workingDetailFn(cur.id),
                _dc: String(Date.now()),
                my_user_id: String(uid || ''),
                app_nam_hoc: year,
                my_token: token,
              });
              const resp = await fetch(`${origin}/v5/?${qs.toString()}`, {
                credentials: 'include',
                headers: { 'X-Requested-With': 'XMLHttpRequest' },
              });
              if (!resp.ok) continue;
              const j = JSON.parse(await resp.text());
              const obj = Array.isArray(j?.data) ? j.data[0] : (j?.data && typeof j.data === 'object' ? j.data : j);
              const pUrl = resolveTeacherPhoto(obj);
              if (pUrl) cur.photoUrl = pUrl;
            } catch (_) {}
          }
        });
        await Promise.all(workers);
      }
    }

    const withUrl = list.filter((t) => !!t.photoUrl);
    let dIdx = 0;
    const dlWorkers = Array.from({ length: 4 }, async () => {
      while (dIdx < withUrl.length) {
        const cur = withUrl[dIdx++];
        let dataUri = await _hsFetchImageAsDataUrl(cur.photoUrl);
        if (!dataUri && cur.raw && cur.raw.image_id) {
          const thumb = _hsBuildThumbUrl(origin, cur.raw);
          if (thumb && thumb !== cur.photoUrl) {
            dataUri = await _hsFetchImageAsDataUrl(thumb);
          }
        }
        cur.photoDataUri = dataUri || '';
      }
    });
    await Promise.all(dlWorkers);

    const out = list.map((t) => ({
      id: t.id,
      hoTen: t.hoTen,
      toChuyenMon: t.toChuyenMon || '',
      photoUrl: t.photoUrl || '',
      photoDataUri: t.photoDataUri || '',
    }));
    const withPhoto = out.filter((t) => !!t.photoDataUri).length;
    return {
      ok: true,
      teachers: out,
      totalTeachers: out.length,
      withPhoto,
    };
  }

  async function diemDanhSave(payload) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu.' };

    const hidden = (payload && payload.hiddenFields) || {};
    const changes = (payload && payload.changes) || {};
    const changeKeys = Object.keys(changes);
    if (changeKeys.length === 0) {
      return { ok: true, savedCount: 0, msg: 'Không có thay đổi nào cần lưu.' };
    }

    const body = new URLSearchParams({
      my_token: token,
      my_user_id: String(uid || ''),
      app_nam_hoc: String(year),
      iNamHoc: String(hidden.iNamHoc || year),
      iLopId: String(hidden.iLopId || ''),
      iThang: String(hidden.iThang || ''),
      iNam: String(hidden.iNam || year),
    });

    for (const k of changeKeys) {
      if (!k || !k.startsWith('txt_')) continue;
      const val = String(changes[k] ?? '').trim().toUpperCase();
      body.set(k, val);
    }

    const url = `${origin}/v5/?call=edu.so_diem_danh.save&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const resp = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: body.toString(),
    });
    const txt = (await resp.text()).trim();
    if (!resp.ok) {
      return { ok: false, error: `Lưu điểm danh thất bại (HTTP ${resp.status}).` };
    }
    if (!txt) {
      return { ok: true, savedCount: changeKeys.length, msg: 'Đã lưu điểm danh lên vnEdu!' };
    }
    try {
      const json = JSON.parse(txt);
      if (json && (json.success === false || json.status === false || json.error)) {
        return {
          ok: false,
          error: String(json.msg || json.message || json.error || 'vnEdu từ chối lưu điểm danh.'),
        };
      }
      return {
        ok: true,
        savedCount: changeKeys.length,
        msg: String(json?.msg || json?.message || 'Đã lưu điểm danh lên vnEdu!'),
      };
    } catch (_) {
      const lower = normVn(txt);
      if (lower.includes('loi') || lower.includes('error') || lower.includes('khong co quyen')) {
        return { ok: false, error: txt.slice(0, 200) };
      }
      return { ok: true, savedCount: changeKeys.length, msg: 'Đã lưu điểm danh lên vnEdu!' };
    }
  }


  // =========================================================================
  // LỚP & ẢNH HỌC SINH (GVCN — Xem/Sửa hồ sơ & Tải ảnh thẻ nhanh)
  // =========================================================================
  let _hsCatalogCache = null;

  function _hsCleanStr(v) {
    if (v === null || v === undefined) return '';
    return String(v).trim();
  }

  function _hsFormatDateDdMmYyyy(val) {
    const s = _hsCleanStr(val);
    if (!s) return '';
    if (/^\d{2}\/\d{2}\/\d{4}$/.test(s)) return s;
    const mIso = s.match(/^(\d{4})-(\d{2})-(\d{2})/);
    if (mIso) return `${mIso[3]}/${mIso[2]}/${mIso[1]}`;
    const mDash = s.match(/^(\d{2})-(\d{2})-(\d{4})/);
    if (mDash) return `${mDash[1]}/${mDash[2]}/${mDash[3]}`;
    return s;
  }

  function _hsHasRealPhoto(st) {
    const imgId = _hsCleanStr(st?.image_id);
    const imgUrl = _hsCleanStr(st?.image_url);
    if (imgId && imgId !== '0' && imgId !== '106512') return true;
    if (imgUrl && !imgUrl.includes('106512') && !imgUrl.includes('no-avatar') && !imgUrl.includes('default')) {
      return true;
    }
    return false;
  }

  function _hsBuildThumbUrl(origin, st) {
    const imgId = _hsCleanStr(st?.image_id);
    const imgUrl = _hsCleanStr(st?.image_url);
    if (imgId && imgId !== '0' && imgId !== '106512') {
      return `${origin}/v5/file/thumb/100/${encodeURIComponent(imgId)}.jpg`;
    }
    if (imgUrl && !imgUrl.includes('106512')) {
      if (imgUrl.startsWith('http://') || imgUrl.startsWith('https://')) return imgUrl;
      if (imgUrl.startsWith('/')) return `${origin}${imgUrl}`;
      return `${origin}/v5/${imgUrl}`;
    }
    return '';
  }

  function _hsBuildFullPhotoUrl(origin, st) {
    const imgId = _hsCleanStr(st?.image_id);
    if (imgId && imgId !== '0' && imgId !== '106512') {
      return `${origin}/v5/file/download/${encodeURIComponent(imgId)}.html`;
    }
    return _hsBuildThumbUrl(origin, st);
  }

  async function _hsFetchImageAsDataUrl(url) {
    if (!url) return '';
    try {
      const resp = await fetch(url, { credentials: 'include' });
      if (!resp.ok) return '';
      const blob = await resp.blob();
      if (!blob || blob.size < 100) return '';
      return await new Promise((resolve) => {
        const reader = new FileReader();
        reader.onloadend = () => resolve(typeof reader.result === 'string' ? reader.result : '');
        reader.onerror = () => resolve('');
        reader.readAsDataURL(blob);
      });
    } catch (_) {
      return '';
    }
  }

  async function hsGetClasses() {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu.' };

    const url = `${origin}/v5/?call=edu.lop_hoc.getLopAndMonChuyen&app_status_lop_hoc=*&nam_hoc=${encodeURIComponent(year)}&_dc=${Date.now()}&my_user_id=${encodeURIComponent(uid || '')}&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const resp = await fetch(url, { credentials: 'include', headers: { 'X-Requested-With': 'XMLHttpRequest' } });
    if (!resp.ok) return { ok: false, error: `Không tải được danh sách lớp (HTTP ${resp.status}).` };
    const data = await resp.json();
    const rows = Array.isArray(data?.aRoot) ? data.aRoot : (Array.isArray(data) ? data : []);

    const classes = rows.map((r) => ({
      id: _hsCleanStr(r.id),
      ten: _hsCleanStr(r.ten),
      khoi: _hsCleanStr(r.khoi),
      sy_so: parseInt(r.sy_so || '0', 10) || 0,
      hotengv: _hsCleanStr(r.hotengv),
      is_chunhiem: _hsCleanStr(r.is_chunhiem) === '1',
      gvcn_sua: _hsCleanStr(r.gvcn_sua) === '1',
    })).filter((c) => c.id && c.ten);

    const cnClass = classes.find((c) => c.is_chunhiem) || classes.find((c) => c.gvcn_sua) || classes[0] || null;
    return {
      ok: true,
      year: String(year),
      classes,
      defaultLopId: cnClass ? cnClass.id : '',
    };
  }

  async function hsGetStudents(payload) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu.' };

    const lopId = _hsCleanStr(payload?.lopId);
    if (!lopId) return { ok: false, error: 'Thiếu mã lớp học.' };

    const url = `${origin}/v5/?call=edu.hoc_sinh.getHocSinh&lop_id=${encodeURIComponent(lopId)}&nam_hoc=${encodeURIComponent(year)}&check=1&limit=200&_dc=${Date.now()}&my_user_id=${encodeURIComponent(uid || '')}&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const resp = await fetch(url, { credentials: 'include', headers: { 'X-Requested-With': 'XMLHttpRequest' } });
    if (!resp.ok) return { ok: false, error: `Không tải được danh sách học sinh (HTTP ${resp.status}).` };
    const data = await resp.json();
    const rows = Array.isArray(data?.aRoot) ? data.aRoot : (Array.isArray(data) ? data : []);

    const students = rows.map((st, idx) => {
      const hasPhoto = _hsHasRealPhoto(st);
      return {
        id: _hsCleanStr(st.id || st.hoc_sinh_id),
        stt: parseInt(st.stt || String(idx + 1), 10) || (idx + 1),
        ma_hs: _hsCleanStr(st.ma_hoc_sinh || st.ma_hs),
        moet_id: _hsCleanStr(st.moet_id),
        ho_ten: _hsCleanStr(st.ho_ten || st.full_name),
        ngay_sinh: _hsFormatDateDdMmYyyy(st.ngay_sinh_text || st.ngay_sinh),
        gioi_tinh: _hsCleanStr(st.gioi_tinh),
        dan_toc: _hsCleanStr(st.dan_toc),
        ma_dinh_danh: _hsCleanStr(st.ma_dinh_danh || st.citizen_id || st.cmt),
        sll_mobile: _hsCleanStr(st.sll_mobile),
        dia_chi: _hsCleanStr(st.dia_chi),
        dia_chi2: _hsCleanStr(st.dia_chi2),
        loai_cu_tru: _hsCleanStr(st.loai_cu_tru),
        loai_cu_tru_text: _hsCleanStr(st.loai_cu_tru_text),
        image_id: _hsCleanStr(st.image_id),
        hasPhoto,
        thumbUrl: hasPhoto ? _hsBuildThumbUrl(origin, st) : '',
        fullPhotoUrl: hasPhoto ? _hsBuildFullPhotoUrl(origin, st) : '',
        raw: st,
      };
    });

    return {
      ok: true,
      lopId,
      year: String(year),
      total: students.length,
      students,
    };
  }

  async function hsFetchThumbs(payload) {
    const items = Array.isArray(payload?.items) ? payload.items.slice(0, 20) : [];
    const results = {};
    const concurrency = 4;
    let cursor = 0;

    async function worker() {
      while (cursor < items.length) {
        const cur = items[cursor++];
        if (!cur || !cur.id || !cur.url) continue;
        const dataUrl = await _hsFetchImageAsDataUrl(cur.url);
        if (dataUrl) results[String(cur.id)] = dataUrl;
      }
    }
    await Promise.all(Array.from({ length: Math.min(concurrency, items.length) }, () => worker()));
    return { ok: true, thumbs: results };
  }

  async function hsGetStudentExtra(payload) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu.' };

    const hsId = _hsCleanStr(payload?.hsId);
    const photoUrl = _hsCleanStr(payload?.fullPhotoUrl || payload?.thumbUrl);

    let health = {};
    if (hsId) {
      try {
        const body = new URLSearchParams({
          my_token: token,
          my_user_id: String(uid || ''),
          app_nam_hoc: String(year),
          hoc_sinh_id: hsId,
          nam_hoc: String(year),
        });
        const resp = await fetch(
          `${origin}/v5/?call=edu.hoc_sinh.getLatestSucKhoe&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`,
          {
            method: 'POST',
            credentials: 'include',
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
              'X-Requested-With': 'XMLHttpRequest',
            },
            body: body.toString(),
          }
        );
        if (resp.ok) {
          const j = await resp.json();
          if (j && typeof j === 'object') health = j;
        }
      } catch (_) {}
    }

    if (!_hsCatalogCache) {
      const fetchCat = async (callName) => {
        try {
          const u = `${origin}/v5/?call=${encodeURIComponent(callName)}&_dc=${Date.now()}&my_user_id=${encodeURIComponent(uid || '')}&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
          const r = await fetch(u, { credentials: 'include' });
          if (!r.ok) return [];
          const arr = await r.json();
          return Array.isArray(arr) ? arr : [];
        } catch (_) {
          return [];
        }
      };
      const [dienChinhSach, khuyetTat, dienUuTien, dienUuDai, khuVuc, banTru] = await Promise.all([
        fetchCat('edu.dien_uu_tien_tn.getDMDienChinhSach'),
        fetchCat('edu.dien_uu_tien_tn.getDMKhuyetTat'),
        fetchCat('edu.dien_uu_tien_tn.getDMDienUuTien'),
        fetchCat('edu.dien_uu_tien_tn.getDMDienUuDai'),
        fetchCat('edu.hoc_sinh.getListKhuVuc'),
        fetchCat('edu.hoc_sinh.getListHocBanTru'),
      ]);
      _hsCatalogCache = { dienChinhSach, khuyetTat, dienUuTien, dienUuDai, khuVuc, banTru };
    }

    let photoDataUrl = '';
    if (photoUrl) {
      photoDataUrl = await _hsFetchImageAsDataUrl(photoUrl);
    }

    return {
      ok: true,
      health,
      catalogs: _hsCatalogCache,
      photoDataUrl,
    };
  }

  async function hsUploadPhoto(payload) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu.' };

    const hsId = _hsCleanStr(payload?.hsId);
    let b64 = _hsCleanStr(payload?.base64);
    if (!b64) return { ok: false, error: 'Không có dữ liệu ảnh để tải lên.' };
    if (b64.includes(',')) b64 = b64.split(',').pop();

    const body = new URLSearchParams({
      my_token: token,
      my_user_id: String(uid || ''),
      app_nam_hoc: String(year),
      dataBase64: b64,
      hs_id: hsId || '0',
    });

    const url = `${origin}/v5/?call=app.edu.hocsinh.hoc_sinh.uploadAnh&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const resp = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: body.toString(),
    });
    const txt = (await resp.text()).trim();
    if (!resp.ok) return { ok: false, error: `Tải ảnh lên thất bại (HTTP ${resp.status}).` };
    try {
      const json = JSON.parse(txt);
      if (!json || json.success === false || !json.file_id) {
        return { ok: false, error: _hsCleanStr(json?.msg || json?.message || 'vnEdu từ chối tải ảnh lên.') };
      }
      return {
        ok: true,
        file_id: String(json.file_id),
        image_url: `/v5/file/download/${json.file_id}.html`,
        msg: _hsCleanStr(json.msg || 'Tải ảnh thành công'),
      };
    } catch (_) {
      return { ok: false, error: `Phản hồi không hợp lệ khi tải ảnh: ${txt.slice(0, 140)}` };
    }
  }

  function _hsBuildSaveFormData(raw, health, edits, year, newImageId, clearPhoto = false) {
    const r = Object.assign({}, raw || {});
    const h = Object.assign({}, health || {});
    const e = Object.assign({}, edits || {});

    const pick = (key, fallback = '') => {
      if (e[key] !== undefined && e[key] !== null) return String(e[key]);
      if (r[key] !== undefined && r[key] !== null) return String(r[key]);
      return String(fallback);
    };
    const pickH = (key, fallback = '') => {
      if (e[key] !== undefined && e[key] !== null) return String(e[key]);
      if (h[key] !== undefined && h[key] !== null) return String(h[key]);
      if (r[key] !== undefined && r[key] !== null) return String(r[key]);
      return String(fallback);
    };

    const imgId = clearPhoto ? '0' : (newImageId ? String(newImageId) : pick('image_id', '0'));
    const imgUrl = clearPhoto
      ? ''
      : (newImageId
          ? `/v5/file/download/${newImageId}.html`
          : (imgId && imgId !== '0' ? `/v5/file/download/${imgId}.html` : pick('image_url', '')));

    const hsId = pick('id', pick('hoc_sinh_id', ''));
    const ngaySinh = _hsFormatDateDdMmYyyy(e.ngay_sinh !== undefined ? e.ngay_sinh : (r.ngay_sinh_text || r.ngay_sinh));
    const ngayVaoTruong = _hsFormatDateDdMmYyyy(e.ngay_vao_truong !== undefined ? e.ngay_vao_truong : (r.ngay_vao_truong_text || r.ngay_vao_truong));

    const fd = new FormData();
    const fields = [
      ['xac_nhan_xoa_diem_danh', '0'],
      ['image_id', imgId],
      ['id', hsId],
      ['check_so_danh_bo', ''],
      ['lop_hoc_id', pick('lop_hoc_id', '')],
      ['ma_hoc_sinh', pick('ma_hoc_sinh', pick('ma_hs', ''))],
      ['moet_id', pick('moet_id', '')],
      ['so_danh_bo', pick('so_danh_bo', '')],
      ['ngay_vao_truong', ngayVaoTruong],
      ['ho_ten', pick('ho_ten', pick('full_name', ''))],
      ['ngay_sinh', ngaySinh],
      ['sll_phone', pick('sll_phone', '')],
      ['dia_chi_tinh_id', pick('dia_chi_tinh_id', '0')],
      ['dia_chi_xa_id', pick('dia_chi_xa_id', '0')],
      ['dia_chi', pick('dia_chi', '')],
      ['khu_dan_cu_hn', pick('khu_dan_cu_hn', '0')],
      ['ho_khau_tinh_id', pick('ho_khau_tinh_id', '0')],
      ['ho_khau_xa_id', pick('ho_khau_xa_id', '0')],
      ['ho_khau', pick('ho_khau', '')],
      ['khu_dan_cu_hk', pick('khu_dan_cu_hk', '0')],
      ['que_quan_tinh_id', pick('que_quan_tinh_id', '0')],
      ['que_quan_xa_id', pick('que_quan_xa_id', '0')],
      ['que_quan', pick('que_quan', '')],
      ['noi_sinh_tinh_id', pick('noi_sinh_tinh_id', '0')],
      ['noi_sinh_xa_id', pick('noi_sinh_xa_id', '0')],
      ['noi_sinh', pick('noi_sinh', '')],
      ['noi_khai_sinh_tinh_id', pick('noi_khai_sinh_tinh_id', '0')],
      ['noi_khai_sinh_xa_id', pick('noi_khai_sinh_xa_id', '0')],
      ['ma_dinh_danh', pick('ma_dinh_danh', pick('citizen_id', pick('cmt', '')))],
      ['noi_cap_cmt', pick('noi_cap_cmt', '')],
      ['loai_cu_tru', pick('loai_cu_tru', '0')],
      ['gioi_tinh', pick('gioi_tinh', '1')],
      ['ten_goi_khac', pick('ten_goi_khac', '')],
      ['dan_toc_tren_giay_ks', pick('dan_toc_tren_giay_ks', pick('dan_toc', ''))],
      ['quoc_tich', pick('quoc_tich', 'Việt Nam')],
      ['dan_toc', pick('dan_toc', '')],
      ['ton_giao', pick('ton_giao', 'Không')],
      ['sll_email', pick('sll_email', '')],
      ['sll_mobile', pick('sll_mobile', '')],
      ['dien_chinh_sach_id', pick('dien_chinh_sach_id', '0')],
      ['khuyet_tat_id', pick('khuyet_tat_id', '0')],
      ['dien_uu_tien_id', pick('dien_uu_tien_id', '0')],
      ['dien_uu_dai_id', pick('dien_uu_dai_id', '0')],
      ['ten_cha', pick('ten_cha', '')],
      ['nam_sinh_cha', pick('nam_sinh_cha', '')],
      ['nghe_nghiep_cha', pick('nghe_nghiep_cha', '')],
      ['dvct_cha', pick('dvct_cha', '')],
      ['ten_me', pick('ten_me', '')],
      ['nam_sinh_me', pick('nam_sinh_me', '')],
      ['nghe_nghiep_me', pick('nghe_nghiep_me', '')],
      ['dvct_me', pick('dvct_me', '')],
      ['dt_bo', pick('dt_bo', '')],
      ['dt_me', pick('dt_me', '')],
      ['cccd_bo', pick('cccd_bo', '')],
      ['cccd_me', pick('cccd_me', '')],
      ['ten_nguoi_do_dau', pick('ten_nguoi_do_dau', '')],
      ['nam_sinh_nguoi_do_dau', pick('nam_sinh_nguoi_do_dau', '0')],
      ['nghe_nghiep_nguoi_do_dau', pick('nghe_nghiep_nguoi_do_dau', '')],
      ['cccd_nguoi_do_dau', pick('cccd_nguoi_do_dau', '')],
      ['vemis_id', pick('vemis_id', '')],
      ['image_url', imgUrl],
      ['ghi_chu', pick('ghi_chu', '')],
      ['sk_id', pickH('sk_id', '')],
      ['hoc_sinh_id', hsId],
      ['nam_hoc', String(year)],
      ['hoc_ky_id', pickH('hoc_ky_id', '1')],
      ['thi_luc_id', pickH('thi_luc_id', '1')],
      ['chieu_cao', pickH('chieu_cao', '')],
      ['can_nang', pickH('can_nang', '')],
      ['tang_truong_can_nang', pickH('tang_truong_can_nang', '0')],
      ['so_bhxh', pick('so_bhxh', '')],
      ['noi_kham_chua_benh_bhxh', pick('noi_kham_chua_benh_bhxh', '')],
      ['so_bhtt', pick('so_bhtt', '')],
      ['sk_ghi_chu', pickH('sk_ghi_chu', pickH('ghi_chu', ''))],
      ['nang_luc_dac_biet', pick('nang_luc_dac_biet', '')],
      ['benh_mat', pick('benh_mat', '0')],
      ['hoc_sinh_lop_ban_tru', pick('hoc_sinh_lop_ban_tru', '')],
      ['nhom_mau_id', pick('nhom_mau_id', '0')],
      ['dang_vien', pick('dang_vien', '0')],
      ['doan_vien', pick('doan_vien', '0')],
      ['doi_vien', pick('doi_vien', '0')],
      ['can_ngheo', pick('can_ngheo', '0')],
      ['khu_vuc', pick('khu_vuc', '0')],
      ['co_me_dan_toc', pick('co_me_dan_toc', '0')],
      ['co_cha_dan_toc', pick('co_cha_dan_toc', '0')],
      ['hoc_sinh_biet_boi', pick('hoc_sinh_biet_boi', '0')],
      ['huong_cddt_ban_tru', pick('huong_cddt_ban_tru', '0')],
      ['chat_doc_da_cam', pick('chat_doc_da_cam', '0')],
      ['phu_huynh_co_smart_phone', pick('phu_huynh_co_smart_phone', '0')],
      ['may_tinh_ket_noi_internet', pick('may_tinh_ket_noi_internet', '0')],
      ['huong_noi_tru', pick('huong_noi_tru', '0')],
      ['mien_hoc_phi', pick('mien_hoc_phi', '0')],
      ['giam_hoc_phi', pick('giam_hoc_phi', '0')],
      ['ho_tro_chi_phi_hoc_tap', pick('ho_tro_chi_phi_hoc_tap', '0')],
      ['ho_tro_nha_o', pick('ho_tro_nha_o', '0')],
      ['cap_tien_hang_thang', pick('cap_tien_hang_thang', '0')],
      ['cap_gao', pick('cap_gao', '0')],
      ['hoc_ctgd_cua_bo', pick('hoc_ctgd_cua_bo', '0')],
      ['hoc_song_ngu', pick('hoc_song_ngu', '0')],
      ['luu_ban_nam_truoc', pick('luu_ban_nam_truoc', '0')],
      ['benh_ve_mat', pick('benh_ve_mat', '0')],
      ['ky_nang_song', pick('ky_nang_song', '0')],
      ['hoc_tieng_dan_toc', pick('hoc_tieng_dan_toc', '0')],
      ['hoc_sinh_ptdt_ban_tru', pick('hoc_sinh_ptdt_ban_tru', '0')],
      ['huong_nghiep_day_nghe', pick('huong_nghiep_day_nghe', '0')],
    ];
    for (const [k, v] of fields) {
      fd.append(k, v === undefined || v === null ? '' : String(v));
    }
    return fd;
  }

  async function hsSaveStudent(payload) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
    if (!token) return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu.' };

    const raw = payload?.raw || {};
    const health = payload?.health || {};
    const edits = payload?.edits || {};
    const newImageId = _hsCleanStr(payload?.newImageId);
    const clearPhoto = payload?.clearPhoto === true;

    const fd = _hsBuildSaveFormData(raw, health, edits, year, newImageId, clearPhoto);
    const url = `${origin}/v5/?call=edu.hoc_sinh.save&my_user_id=${encodeURIComponent(uid || '')}&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const resp = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: { 'X-Requested-With': 'XMLHttpRequest' },
      body: fd,
    });
    const txt = (await resp.text()).trim();
    if (!resp.ok) return { ok: false, error: `Lưu thông tin học sinh thất bại (HTTP ${resp.status}).` };
    try {
      const json = JSON.parse(txt);
      if (!json || json.success === false) {
        return { ok: false, error: _hsCleanStr(json?.msg || json?.message || 'vnEdu từ chối lưu học sinh.') };
      }
      return {
        ok: true,
        hoc_sinh_id: String(json.hoc_sinh_id || raw.id || ''),
        image_id: newImageId || _hsCleanStr(raw.image_id),
        msg: _hsCleanStr(json.msg || 'Đã lưu thông tin học sinh thành công!'),
      };
    } catch (_) {
      return { ok: false, error: `Phản hồi không hợp lệ: ${txt.slice(0, 140)}` };
    }
  }

  async function hsQuickUpdatePhoto(payload) {
    const raw = payload?.raw || {};
    const hsId = _hsCleanStr(payload?.hsId || raw.id || raw.hoc_sinh_id);
    const base64 = _hsCleanStr(payload?.base64);
    if (!hsId || !base64) return { ok: false, error: 'Thiếu mã học sinh hoặc dữ liệu ảnh.' };

    const up = await hsUploadPhoto({ hsId, base64 });
    if (!up.ok) return up;

    const extra = await hsGetStudentExtra({ hsId });
    const saveRes = await hsSaveStudent({
      raw,
      health: extra?.health || {},
      edits: {},
      newImageId: up.file_id,
    });
    if (!saveRes.ok) return saveRes;

    return {
      ok: true,
      file_id: up.file_id,
      image_url: up.image_url,
      msg: 'Đã cập nhật ảnh thẻ học sinh lên vnEdu!',
    };
  }

  async function hsDeletePhoto(payload) {
    const raw = payload?.raw || {};
    const hsId = _hsCleanStr(payload?.hsId || raw.id || raw.hoc_sinh_id);
    if (!hsId) return { ok: false, error: 'Thiếu mã học sinh để xoá ảnh.' };

    const extra = await hsGetStudentExtra({ hsId });
    const saveRes = await hsSaveStudent({
      raw,
      health: extra?.health || {},
      edits: {},
      newImageId: '',
      clearPhoto: true,
    });
    if (!saveRes.ok) return saveRes;

    return {
      ok: true,
      msg: 'Đã xoá ảnh học sinh trên vnEdu!',
    };
  }



  // ═══════════════════════════════════════════════════════════════════════════
  // TÌM TIẾT TRỐNG TOÀN TRƯỜNG (từ SĐB / LBG từng lớp - sáng & chiều)
  // ═══════════════════════════════════════════════════════════════════════════
  async function freePeriodsScan(payload = {}) {
    const origin = getOrigin();
    const { token, uid, year, info, classes } = await getAuthContext();
    if (!token) {
      return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu. Hãy đăng nhập ở tab "vnEdu" trước.' };
    }

    // 1. Lấy danh sách toàn bộ lớp của trường
    let allClasses = Array.isArray(classes) ? classes.slice() : [];
    if (allClasses.length === 0) {
      try {
        const st = await storageGet(['schoolClassesInfo']);
        if (st.schoolClassesInfo && Array.isArray(st.schoolClassesInfo.classes)) {
          allClasses = st.schoolClassesInfo.classes.slice();
        }
      } catch (_) {}
    }

    let capHoc = String(
      (payload.capHoc || '') ||
      __lbgCachedCapHoc ||
      (info && (info.capHoc || info.cap_hoc)) ||
      (allClasses[0] && (allClasses[0].cap_hoc || allClasses[0].capHoc)) ||
      '2'
    ).trim() || '2';

    const fetchArrFromUrl = async (url) => {
      try {
        const r = await fetch(url, {
          credentials: 'include',
          headers: { 'X-Requested-With': 'XMLHttpRequest' },
        });
        if (!r.ok) return [];
        const txt = (await r.text()).trim();
        if (!txt || (txt[0] !== '{' && txt[0] !== '[')) return [];
        const j = JSON.parse(txt);
        const list = extractList(j);
        if (list.length > 0) return list;
        if (Array.isArray(j?.root)) return j.root;
        return [];
      } catch (_) {
        return [];
      }
    };

    // Nguồn 1 (ưu tiên nhất, không cần quyền admin): edu.lop_hoc.getLop
    if (allClasses.length === 0) {
      const qsLop = new URLSearchParams({
        call: 'edu.lop_hoc.getLop',
        nam_hoc: year,
        _dc: String(Date.now()),
        my_user_id: String(uid || ''),
        app_nam_hoc: year,
        my_token: token,
        page: '1',
        start: '0',
        limit: '10000',
      });
      allClasses = await fetchArrFromUrl(`${origin}/v5/?${qsLop.toString()}`);
    }

    // Nguồn 2: app.sochunhiem.serv.lop.getLopHocByCondition (khối 0 -> 6..9)
    if (allClasses.length === 0) {
      const queryKhoi = async (kh) => {
        const qsK = new URLSearchParams({
          call: 'app.sochunhiem.serv.lop.getLopHocByCondition',
          caps: '(2,3)',
          mau: 'thcs',
          _dc: String(Date.now()),
          my_user_id: String(uid || ''),
          app_nam_hoc: year,
          my_token: token,
          diem_truong_id: '0',
          khoi_id: String(kh),
          cuoi_cap: '0',
          page: '1',
          start: '0',
          limit: '200',
        });
        return fetchArrFromUrl(`${origin}/v5/?${qsK.toString()}`);
      };
      allClasses = await queryKhoi('0');
      if (allClasses.length === 0) {
        const resArr = await Promise.all(['6', '7', '8', '9'].map((kh) => queryKhoi(kh)));
        allClasses = resArr.flat();
      }
    }

    // Nguồn 3: app.sodaubai.serv.so_dau_bai.getDanhSachLopByCap
    if (allClasses.length === 0) {
      const qsSdb = new URLSearchParams({
        call: 'app.sodaubai.serv.so_dau_bai.getDanhSachLopByCap',
        ma_quyen: 'view_detail,export,ket_chuyen,van_thu',
        cap_hoc: capHoc,
        capHoc: capHoc,
        tuan_hoc: '1',
        diem_truong_id: '0',
        my_user_id: String(uid || ''),
        my_token: token,
        app_nam_hoc: year,
        page: '1',
        start: '0',
        limit: '200',
      });
      allClasses = await fetchArrFromUrl(`${origin}/v5/?${qsSdb.toString()}`);
    }

    // Nguồn 4: edu.gadt.dsLopHoc
    if (allClasses.length === 0) {
      try {
        const gRes = await gadtGet('edu.gadt.dsLopHoc', { menu_type: 1, page: 1, start: 0, limit: 999 });
        const list = extractList(gRes);
        if (list.length > 0) allClasses = list;
      } catch (_) {}
    }

    // Chuẩn hóa & loại trùng lớp (hỗ trợ cả tenLop từ schoolClassesInfo lẫn ten_lop/name từ API)
    const normMap = new Map();
    for (const c of allClasses) {
      if (!c) continue;
      const id = String(c.id ?? c.lop_hoc_id ?? c.lop_id ?? c.lopId ?? '').trim();
      const name = String(c.tenLop ?? c.ten_lop ?? c.name ?? c.ten ?? c.lop_hoc ?? c.lop ?? c.ma_lop ?? '').trim();
      if (!id || !name) continue;
      const khoiRaw = String(c.khoi ?? c.khoiHoc ?? c.khoi_hoc_id ?? c.khoi_id ?? '').trim();
      const khoiMatch = khoiRaw.match(/\d+/) || name.match(/^\d+/);
      const khoi = khoiMatch ? khoiMatch[0] : khoiRaw;
      const ch = String(c.cap_hoc ?? c.capHoc ?? capHoc ?? '2').trim() || '2';
      if (!normMap.has(id)) {
        normMap.set(id, { id, name, khoi, capHoc: ch });
      }
    }
    let targetClasses = Array.from(normMap.values());
    if (targetClasses.length === 0) {
      return { ok: false, error: 'Chưa lấy được danh sách lớp của trường. Hãy mở Sổ đầu bài hoặc đồng bộ dữ liệu trên tab vnEdu trước.' };
    }

    // Sắp xếp lớp tự nhiên (6A1 -> 6A2 -> ... -> 9A5)
    targetClasses.sort((a, b) => {
      const ka = parseInt(a.khoi, 10) || 0;
      const kb = parseInt(b.khoi, 10) || 0;
      if (ka !== kb) return ka - kb;
      return a.name.localeCompare(b.name, 'vi', { numeric: true });
    });

    // Lọc theo khối nếu người dùng yêu cầu
    const filterGrade = String(payload.grade || '').trim();
    if (filterGrade && filterGrade !== 'all') {
      const filtered = targetClasses.filter((c) => c.khoi === filterGrade);
      if (filtered.length > 0) targetClasses = filtered;
    }

    // 2. Xác định tuần cần quét
    let tuan = parseInt(String(payload.tuan || '').replace(/\D/g, ''), 10) || 0;
    let weekLabel = tuan > 0 ? `Tuần ${tuan}` : '';
    let weeksList = [];
    try {
      const wRes = await lbgGetWeeks();
      if (wRes && wRes.ok && Array.isArray(wRes.weeks) && wRes.weeks.length > 0) {
        weeksList = wRes.weeks;
        if (!tuan) {
          const cur = wRes.weeks.find((w) => w.isCurrent || w.current) || wRes.weeks[0];
          tuan = parseInt(cur.tuan || cur.value || cur.id || '1', 10) || 1;
        }
        const matchedW = wRes.weeks.find((w) => String(w.tuan || w.value || w.id) === String(tuan));
        if (matchedW) {
          weekLabel = String(matchedW.label || matchedW.name || matchedW.ten_tuan || `Tuần ${tuan}`);
        }
      }
    } catch (_) {}
    if (!tuan) tuan = 1;
    if (!weekLabel) weekLabel = `Tuần ${tuan}`;

    // Helper phát hiện trạng thái nghỉ trên LBG (không nhầm với cột HS nghỉ tiết)
    const isNghiStatus = (monText, noiDungText, cellText) => {
      const combined = `${monText} ${noiDungText} ${cellText}`
        .replace(/\s+/g, ' ')
        .trim()
        .toLowerCase();
      if (!combined) return false;
      // Loại bỏ cụm chỉ học sinh nghỉ
      const stripped = combined
        .replace(/(tên\s+)?(hs|học\s*sinh)\s*(nghỉ|vắng)[^,;.]*/gi, '')
        .trim();
      if (!stripped) return false;
      if (/(gv\s*nghỉ|giáo\s*viên\s*nghỉ|báo\s*nghỉ|tạm\s*nghỉ|nghỉ\s*dạy|nghỉ\s*phép|nghỉ\s*lễ|nghỉ\s*bù|nghỉ\s*tiết|được\s*nghỉ|lớp\s*nghỉ|không\s*dạy|tạm\s*ngừng|ngừng\s*dạy|hoãn\s*dạy|bỏ\s*tiết|trống\s*tiết|chưa\s*có\s*gv)/i.test(stripped)) {
        return true;
      }
      // Nội dung chỉ ghi đúng từ "nghỉ" hoặc bắt đầu bằng "nghỉ:" / "nghỉ -"
      if (/^(nghỉ|nghi|off|leave)(\s*[:\-–].*)?$/i.test(noiDungText.trim())) {
        return true;
      }
      if (/^(nghỉ|nghi)(\s*[:\-–].*)?$/i.test(monText.trim())) {
        return true;
      }
      return false;
    };

    const parseSdbHtmlForClass = (htmlText) => {
      const parser = new DOMParser();
      const doc = parser.parseFromString(htmlText, 'text/html');
      const dayDates = {};
      for (let d = 2; d <= 7; d++) {
        const el = doc.querySelector(`.thu${d}`);
        if (el) {
          const dt = String(el.textContent || '').trim();
          if (dt) dayDates[String(d)] = dt;
        }
      }
      if (Object.keys(dayDates).length < 6) {
        doc.querySelectorAll('tr').forEach((tr) => {
          const txt = tr.textContent || '';
          const dm = txt.match(/(\d{2}\/\d{2}\/\d{4})/);
          const td = tr.querySelector('td[thu]');
          if (dm && td) {
            const th = String(td.getAttribute('thu') || '').trim();
            if (th && !dayDates[th]) dayDates[th] = dm[1];
          }
        });
      }

      const morningFree = [];
      const afternoonFree = [];
      const morningOccupied = {};
      const afternoonOccupied = {};
      const slotSeen = new Set();
      let maxMorningTiet = 5;
      let maxAfternoonTiet = 5;
      let hasAnySlot = false;

      const tds = doc.querySelectorAll('td[buoi][tiet][thu]');
      tds.forEach((td) => {
        const buoi = parseInt(td.getAttribute('buoi') || '', 10);
        const tiet = parseInt(td.getAttribute('tiet') || '', 10);
        const thu = parseInt(td.getAttribute('thu') || '', 10);
        if ((buoi !== 1 && buoi !== 2) || !tiet || tiet < 1 || tiet > 7 || !thu || thu < 2 || thu > 7) {
          return;
        }
        hasAnySlot = true;
        if (buoi === 1 && tiet > maxMorningTiet) maxMorningTiet = tiet;
        if (buoi === 2 && tiet > maxAfternoonTiet) maxAfternoonTiet = tiet;

        const key = `${thu}_${buoi}_${tiet}`;
        if (slotSeen.has(key)) return;
        slotSeen.add(key);

        const chitietId = String(td.getAttribute('chitiet_id') || '').trim();
        const monHocId = String(td.getAttribute('mon_hoc_id') || '').trim();
        const noiDungAttr = String(td.getAttribute('noi_dung') || '').trim();
        const tr = td.closest('tr');
        let monText = '';
        let cellText = '';
        if (tr) {
          const cells = Array.from(tr.querySelectorAll('td'));
          const idx = cells.indexOf(td);
          // Cấu trúc chuẩn SĐB vnEdu: td(actions), td(tiết), td(môn), td(ppct), ...
          if (idx >= 0 && cells[idx + 2]) {
            monText = String(cells[idx + 2].textContent || '').replace(/\s+/g, ' ').trim();
          }
          // Thu thập text của ô tên bài / nhận xét (tránh ô tên HS nghỉ tiết)
          if (idx >= 0 && cells[idx + 6]) {
            cellText = String(cells[idx + 6].textContent || '').replace(/\s+/g, ' ').trim();
          }
        }

        const hasLbgData = !!(chitietId || monHocId || noiDungAttr || monText);
        if (!hasLbgData) {
          const entry = { thu, tiet, status: 'no_lbg', mon: '', reason: 'Chưa có GV lên LBG' };
          if (buoi === 1) morningFree.push(entry);
          else afternoonFree.push(entry);
        } else if (isNghiStatus(monText, noiDungAttr, cellText)) {
          const reason = noiDungAttr || cellText || 'LBG ở trạng thái nghỉ';
          const entry = { thu, tiet, status: 'nghi', mon: monText, reason: reason.slice(0, 120) };
          if (buoi === 1) morningFree.push(entry);
          else afternoonFree.push(entry);
        } else {
          const occ = { gv: '', mon: monText };
          if (buoi === 1) morningOccupied[`${thu}-${tiet}`] = occ;
          else afternoonOccupied[`${thu}-${tiet}`] = occ;
        }
      });

      const sortSlots = (arr) => arr.sort((a, b) => (a.thu !== b.thu ? a.thu - b.thu : a.tiet - b.tiet));
      sortSlots(morningFree);
      sortSlots(afternoonFree);

      return {
        hasAnySlot,
        dayDates,
        maxMorningTiet,
        maxAfternoonTiet,
        morningFree,
        afternoonFree,
        morningOccupied,
        afternoonOccupied,
      };
    };

    // 3. Quét TRỰC TIẾP Lịch báo giảng (LBG) toàn trường của toàn bộ giáo viên
    const uidPart = uid ? `&my_user_id=${encodeURIComponent(uid)}` : '';
    const dayDates = {};
    const normClassKey = (s) => String(s || '').trim().toUpperCase().replace(/^LỚP\s+/i, '').replace(/\s+/g, '');
    const normVnSimple = (s) => String(s || '')
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .replace(/đ/g, 'd')
      .replace(/Đ/g, 'D')
      .toLowerCase()
      .replace(/\s+/g, ' ')
      .trim();

    const expandTableMatrix = (table) => {
      const matrix = [];
      const rows = Array.from(table.querySelectorAll('tr'));
      for (let r = 0; r < rows.length; r++) {
        if (!matrix[r]) matrix[r] = [];
        const cells = Array.from(rows[r].children).filter((el) => el.tagName === 'TD' || el.tagName === 'TH');
        let cIdx = 0;
        for (const cell of cells) {
          while (matrix[r][cIdx] !== undefined) cIdx++;
          const rs = Math.max(1, parseInt(cell.getAttribute('rowspan') || '1', 10) || 1);
          const cs = Math.max(1, parseInt(cell.getAttribute('colspan') || '1', 10) || 1);
          const val = String(cell.textContent || '').replace(/\u00a0/g, ' ').replace(/\s+/g, ' ').trim();
          for (let dr = 0; dr < rs; dr++) {
            if (!matrix[r + dr]) matrix[r + dr] = [];
            for (let dc = 0; dc < cs; dc++) {
              matrix[r + dr][cIdx + dc] = val;
            }
          }
          cIdx += cs;
        }
      }
      return matrix;
    };

    const parseThuVal = (raw) => {
      const s = normVnSimple(raw);
      if (!s) return 0;
      if (/chu\s*nhat|\bcn\b/.test(s)) return 8;
      const m = s.match(/(?:thu|t)\s*([2-7])\b/) || s.match(/^([2-7])$/);
      return m ? parseInt(m[1], 10) : 0;
    };

    const parseTeacherLbgHtml = (html, gvName) => {
      const out = [];
      try {
        const doc = new DOMParser().parseFromString(String(html || ''), 'text/html');
        doc.querySelectorAll('script, style').forEach((el) => el.remove());
        const tables = Array.from(doc.querySelectorAll('table'));
        let bestTable = null;
        let bestScore = -1;
        for (const tbl of tables) {
          const txt = normVnSimple(tbl.textContent || '');
          let score = 0;
          if (/\bthu\b/.test(txt)) score += 3;
          if (/\btiet\b/.test(txt)) score += 3;
          if (/\blop\b/.test(txt)) score += 2;
          if (/\bmon\b/.test(txt)) score += 2;
          if (/ten\s*bai|noi\s*dung|ppct/.test(txt)) score += 2;
          const trCount = tbl.querySelectorAll('tr').length;
          if (trCount >= 6) score += 2;
          if (score > bestScore || (score === bestScore && bestTable && trCount > bestTable.querySelectorAll('tr').length)) {
            bestScore = score;
            bestTable = tbl;
          }
        }
        if (!bestTable || bestScore < 4) return out;
        const grid = expandTableMatrix(bestTable);
        if (grid.length < 2) return out;

        let headerRowIdx = -1;
        let colThu = -1, colNgay = -1, colBuoi = -1, colTiet = -1, colLop = -1, colMon = -1, colTenBai = -1, colGhiChu = -1;
        for (let r = 0; r < Math.min(6, grid.length); r++) {
          const row = grid[r] || [];
          let fThu = -1, fNgay = -1, fBuoi = -1, fTiet = -1, fLop = -1, fMon = -1, fTen = -1, fGc = -1;
          for (let c = 0; c < row.length; c++) {
            const h = normVnSimple(row[c] || '');
            if (!h) continue;
            if (fThu < 0 && /(^|\b)thu(\b|\/|\s*ngay)/.test(h)) fThu = c;
            if (fNgay < 0 && /\bngay\b/.test(h) && !/thu/.test(h)) fNgay = c;
            if (fBuoi < 0 && /\bbuoi\b/.test(h)) fBuoi = c;
            if (fTiet < 0 && /\btiet\b/.test(h) && !/ppct|ct|tuan|tong/.test(h)) fTiet = c;
            if (fLop < 0 && /\blop\b/.test(h)) fLop = c;
            if (fMon < 0 && /\bmon\b/.test(h)) fMon = c;
            if (fTen < 0 && /ten\s*bai|noi\s*dung|bai\s*day/.test(h)) fTen = c;
            if (fGc < 0 && /ghi\s*chu|trang\s*thai|dieu\s*chinh/.test(h)) fGc = c;
          }
          if (fTiet >= 0 && (fLop >= 0 || fMon >= 0 || fThu >= 0)) {
            headerRowIdx = r;
            colThu = fThu; colNgay = fNgay; colBuoi = fBuoi; colTiet = fTiet;
            colLop = fLop; colMon = fMon; colTenBai = fTen; colGhiChu = fGc;
            break;
          }
        }
        if (headerRowIdx < 0) return out;

        const cleanVal = (v) => {
          const s = String(v || '').replace(/\u00a0/g, ' ').replace(/\s+/g, ' ').trim();
          return (!s || /^[\-–—._]+$/.test(s)) ? '' : s;
        };
        let lastThu = 0;
        let lastBuoi = 1;
        let prevTiet = 0;

        for (let r = headerRowIdx + 1; r < grid.length; r++) {
          const row = grid[r] || [];
          const rowJoined = normVnSimple(row.join(' '));
          if (/duyet\s*cua\s*(bgh|tcm)|tong\s*so\s*tiet|ky\s*ten/.test(rowJoined)) continue;

          const thuCell = colThu >= 0 ? cleanVal(row[colThu]) : '';
          const ngayCell = colNgay >= 0 ? cleanVal(row[colNgay]) : '';
          const buoiCell = colBuoi >= 0 ? cleanVal(row[colBuoi]) : '';
          const tietCell = colTiet >= 0 ? cleanVal(row[colTiet]) : '';
          const lop = colLop >= 0 ? cleanVal(row[colLop]) : '';
          const mon = colMon >= 0 ? cleanVal(row[colMon]) : '';
          const tenBai = colTenBai >= 0 ? cleanVal(row[colTenBai]) : '';
          const ghiChu = colGhiChu >= 0 ? cleanVal(row[colGhiChu]) : '';

          let thu = parseThuVal(thuCell) || parseThuVal(ngayCell);
          if (thu >= 2 && thu <= 7) {
            if (thu !== lastThu) {
              lastThu = thu;
              lastBuoi = 1;
              prevTiet = 0;
            }
          } else {
            thu = lastThu;
          }
          if (thu < 2 || thu > 7) continue;

          const dm = (ngayCell || thuCell).match(/(\d{1,2}\/\d{1,2}\/\d{4})/);
          if (dm && !dayDates[String(thu)]) dayDates[String(thu)] = dm[1];

          let buoi = lastBuoi;
          const bNorm = normVnSimple(buoiCell);
          if (/chieu|^c\d*/.test(bNorm) || /^c\s*\d/i.test(tietCell)) buoi = 2;
          else if (/sang|^s\d*/.test(bNorm) || /^s\s*\d/i.test(tietCell)) buoi = 1;

          const tietMatch = tietCell.match(/(\d+)/);
          let tiet = tietMatch ? parseInt(tietMatch[1], 10) : 0;
          if (!tiet || tiet < 1 || tiet > 10) continue;
          if (tiet > 5) {
            buoi = 2;
            tiet = tiet - 5;
          } else if (colBuoi < 0 && !/^[sc]/i.test(tietCell) && tiet <= prevTiet && prevTiet >= 4) {
            buoi = 2;
          }
          lastBuoi = buoi;
          prevTiet = tiet;

          if (!lop && !mon && !tenBai) continue;
          out.push({
            thu,
            buoi,
            tiet,
            lop,
            mon,
            tenBai,
            ghiChu,
            gvName,
          });
        }
      } catch (_) {}
      return out;
    };

    // Bước 3a: Lấy danh sách toàn bộ giáo viên của trường
    const teacherMap = new Map();
    const addTeacher = (t) => {
      if (!t) return;
      const id = String(t.id ?? t.giao_vien_id ?? t.gv_id ?? t.giaoVienId ?? '').trim();
      const name = String(t.ho_ten ?? t.ten_gv ?? t.name ?? t.ten ?? t.hoTen ?? '').trim();
      if (!id || id === '0') return;
      if (!teacherMap.has(id)) teacherMap.set(id, { id, name: name || `GV ${id}` });
    };

    try {
      const stMeta = await storageGet(['dayThayMeta']);
      if (stMeta.dayThayMeta && Array.isArray(stMeta.dayThayMeta.teachers)) {
        for (const t of stMeta.dayThayMeta.teachers) addTeacher(t);
      }
    } catch (_) {}

    if (teacherMap.size < 3) {
      const teacherEndpoints = [
        { call: 'edu.lich_bao_giang.getGiaoVien', namHoc: year, capHoc, toChuyenMon: '0', diemTruongKHDH: '0', page: '1', start: '0', limit: '1000' },
        { call: 'edu.lich_bao_giang.getGiaoVien', nam_hoc: year, cap_hoc: capHoc, page: '1', start: '0', limit: '1000' },
        { call: 'edu.giao_vien.getList', nam_hoc: year, page: '1', start: '0', limit: '1000' },
        { call: 'edu.giao_vien.getGiaoVien', nam_hoc: year, cap_hoc: capHoc, page: '1', start: '0', limit: '1000' },
        { call: 'edu.gadt.listGiaoVien', nam_hoc: year, to_chuyen_mon_id: '0', page: '1', start: '0', limit: '1000' },
        { call: 'app.sodaubai.serv.so_dau_bai.getGiaoVien', cap_hoc: capHoc, page: '1', start: '0', limit: '1000' },
      ];
      for (const ep of teacherEndpoints) {
        const qsT = new URLSearchParams({
          ...ep,
          _dc: String(Date.now()),
          my_user_id: String(uid || ''),
          app_nam_hoc: year,
          my_token: token,
        });
        const arr = await fetchArrFromUrl(`${origin}/v5/?${qsT.toString()}`);
        if (arr.length > 0) {
          for (const t of arr) addTeacher(t);
          if (teacherMap.size >= 3) break;
        }
      }
    }

    const teachers = Array.from(teacherMap.values());
    const lbgByClassSlot = new Map(); // normClass -> Map(`${thu}_${buoi}_${tiet}`, entry)
    let lbgTeachersScanned = 0;
    let lbgLessonsFound = 0;
    let hasAnyAfternoonLbg = false;

    const recordLbgLesson = (item) => {
      const clsKey = normClassKey(item.lop);
      if (!clsKey) return;
      if (!lbgByClassSlot.has(clsKey)) lbgByClassSlot.set(clsKey, new Map());
      const slotMap = lbgByClassSlot.get(clsKey);
      const key = `${item.thu}_${item.buoi}_${item.tiet}`;
      const nghi = isNghiStatus(item.mon || '', item.tenBai || '', item.ghiChu || '');
      if (item.buoi === 2) hasAnyAfternoonLbg = true;
      const existing = slotMap.get(key);
      if (!existing || (!nghi && existing.nghi)) {
        slotMap.set(key, {
          mon: item.mon || '',
          gv: item.gvName || '',
          tenBai: item.tenBai || '',
          ghiChu: item.ghiChu || '',
          nghi,
          reason: nghi ? (item.tenBai || item.ghiChu || `GV ${item.gvName} báo nghỉ`) : '',
        });
      }
      lbgLessonsFound++;
    };

    // Bước 3b: Quét song song LBG tuần của toàn bộ giáo viên (concurrency = 10)
    if (teachers.length > 0) {
      const lbgUrl = `${origin}/v5/?load=edu.lich_bao_giang.lich_bao_giang&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
      let tCursor = 0;
      const tWorker = async () => {
        while (tCursor < teachers.length) {
          const gv = teachers[tCursor++];
          try {
            const body = new URLSearchParams({
              my_token: token,
              my_user_id: String(uid || ''),
              app_nam_hoc: year,
              winId: '1',
              namHoc: year,
              capHoc: String(capHoc || '2'),
              giaoVienId: String(gv.id),
              tuanHoc: String(tuan),
              iNgayTacDung: '',
              diemTruongKHDH: '0',
              isEdit: '0',
            });
            const resp = await fetch(lbgUrl, {
              method: 'POST',
              credentials: 'include',
              headers: {
                'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                'X-Requested-With': 'XMLHttpRequest',
              },
              body: body.toString(),
            });
            if (resp.ok) {
              const html = await resp.text();
              if (html && html.length > 150) {
                const parsedLessons = parseTeacherLbgHtml(html, gv.name);
                for (const l of parsedLessons) recordLbgLesson(l);
                lbgTeachersScanned++;
              }
            }
          } catch (_) {}
        }
      };
      const tWorkers = [];
      for (let i = 0; i < Math.min(10, teachers.length); i++) tWorkers.push(tWorker());
      await Promise.all(tWorkers);
    }

    // Bước 3c: Dựng kết quả theo từng lớp (ưu tiên LBG toàn trường; fallback SĐB nếu không lấy được LBG)
    const classResults = [];
    let scannedCount = 0;
    let failedCount = 0;

    if (lbgLessonsFound > 0) {
      // Suy ra ngày của Thứ 2..7 từ weeksList nếu HTML LBG chưa điền đủ
      const matchedW = weeksList.find((w) => String(w.tuan || w.value || w.id) === String(tuan));
      if (matchedW && matchedW.startMs > 1e11) {
        for (let d = 2; d <= 7; d++) {
          if (!dayDates[String(d)]) {
            const dt = new Date(matchedW.startMs + (d - 2) * 86400000);
            dayDates[String(d)] = `${String(dt.getUTCDate()).padStart(2, '0')}/${String(dt.getUTCMonth() + 1).padStart(2, '0')}/${dt.getUTCFullYear()}`;
          }
        }
      }

      for (const cls of targetClasses) {
        const khoiNum = String(cls.khoi || (cls.name.match(/^\d+/) || [''])[0] || '6');
        const clsKey = normClassKey(cls.name);
        const slotMap = lbgByClassSlot.get(clsKey) || new Map();

        let maxMorningTiet = 5;
        let maxAfternoonTiet = hasAnyAfternoonLbg ? 4 : 0;
        let clsHasAfternoon = false;
        for (const k of slotMap.keys()) {
          const [_, bStr, tStr] = k.split('_');
          const b = parseInt(bStr, 10);
          const t = parseInt(tStr, 10);
          if (b === 1 && t > maxMorningTiet) maxMorningTiet = t;
          if (b === 2) {
            clsHasAfternoon = true;
            if (t > maxAfternoonTiet) maxAfternoonTiet = t;
          }
        }
        if (clsHasAfternoon && maxAfternoonTiet < 4) maxAfternoonTiet = 4;

        const morningFree = [];
        const afternoonFree = [];
        const morningOccupied = {};
        const afternoonOccupied = {};
        for (let thu = 2; thu <= 7; thu++) {
          for (let tiet = 1; tiet <= maxMorningTiet; tiet++) {
            const infoSlot = slotMap.get(`${thu}_1_${tiet}`);
            if (!infoSlot) {
              morningFree.push({
                thu,
                tiet,
                status: 'no_lbg',
                mon: '',
                reason: 'Chưa có GV lên LBG',
              });
            } else if (infoSlot.nghi) {
              morningFree.push({
                thu,
                tiet,
                status: 'nghi',
                mon: infoSlot.mon || infoSlot.gv,
                gv: infoSlot.gv || '',
                reason: String(infoSlot.reason || 'GV báo nghỉ').slice(0, 120),
              });
            } else {
              morningOccupied[`${thu}-${tiet}`] = {
                gv: infoSlot.gv || '',
                mon: infoSlot.mon || '',
              };
            }
          }
          if (clsHasAfternoon) {
            for (let tiet = 1; tiet <= maxAfternoonTiet; tiet++) {
              const infoSlot = slotMap.get(`${thu}_2_${tiet}`);
              if (!infoSlot) {
                afternoonFree.push({
                  thu,
                  tiet,
                  status: 'no_lbg',
                  mon: '',
                  reason: 'Chưa có GV lên LBG',
                });
              } else if (infoSlot.nghi) {
                afternoonFree.push({
                  thu,
                  tiet,
                  status: 'nghi',
                  mon: infoSlot.mon || infoSlot.gv,
                  gv: infoSlot.gv || '',
                  reason: String(infoSlot.reason || 'GV báo nghỉ').slice(0, 120),
                });
              } else {
                afternoonOccupied[`${thu}-${tiet}`] = {
                  gv: infoSlot.gv || '',
                  mon: infoSlot.mon || '',
                };
              }
            }
          }
        }

        const allFree = [...morningFree, ...afternoonFree];
        const noLbgCount = allFree.filter((x) => x.status === 'no_lbg').length;
        const nghiCount = allFree.filter((x) => x.status === 'nghi').length;
        classResults.push({
          id: cls.id,
          name: cls.name,
          khoi: khoiNum,
          freeCount: allFree.length,
          noLbgCount,
          nghiCount,
          maxMorningTiet,
          maxAfternoonTiet: clsHasAfternoon ? maxAfternoonTiet : 0,
          morningFree,
          afternoonFree,
          morningOccupied,
          afternoonOccupied,
        });
        scannedCount++;
      }
    } else {
      // Fallback: Quét SĐB từng lớp nếu tài khoản không có quyền xem LBG giáo viên toàn trường
      const concurrency = 6;
      let cursor = 0;
      const worker = async () => {
        while (cursor < targetClasses.length) {
          const idx = cursor++;
          const cls = targetClasses[idx];
          const khoiNum = String(cls.khoi || (cls.name.match(/^\d+/) || [''])[0] || '6');
          const url = `${origin}/v5/?load=app.sodaubai.serv.so_dau_bai&capHoc=${encodeURIComponent(cls.capHoc || capHoc)}&lopHoc=${encodeURIComponent(cls.id)}&khoiHoc=${encodeURIComponent(khoiNum)}&tuanHoc=${encodeURIComponent(String(tuan))}&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}${uidPart}`;
          try {
            const r = await fetch(url, { credentials: 'include' });
            if (!r.ok) {
              failedCount++;
              continue;
            }
            const htmlText = await r.text();
            if (!htmlText || htmlText.length < 200) {
              failedCount++;
              continue;
            }
            const parsed = parseSdbHtmlForClass(htmlText);
            if (!parsed.hasAnySlot) {
              failedCount++;
              continue;
            }
            for (const [k, v] of Object.entries(parsed.dayDates)) {
              if (!dayDates[k] && v) dayDates[k] = v;
            }
            const allFree = [...parsed.morningFree, ...parsed.afternoonFree];
            const noLbgCount = allFree.filter((x) => x.status === 'no_lbg').length;
            const nghiCount = allFree.filter((x) => x.status === 'nghi').length;
            classResults.push({
              id: cls.id,
              name: cls.name,
              khoi: khoiNum,
              freeCount: allFree.length,
              noLbgCount,
              nghiCount,
              maxMorningTiet: parsed.maxMorningTiet,
              maxAfternoonTiet: parsed.maxAfternoonTiet,
              morningFree: parsed.morningFree,
              afternoonFree: parsed.afternoonFree,
              morningOccupied: parsed.morningOccupied || {},
              afternoonOccupied: parsed.afternoonOccupied || {},
            });
            scannedCount++;
          } catch (_) {
            failedCount++;
          }
        }
      };

      const workers = [];
      for (let i = 0; i < Math.min(concurrency, targetClasses.length); i++) {
        workers.push(worker());
      }
      await Promise.all(workers);
    }

    // Giữ đúng thứ tự lớp
    classResults.sort((a, b) => {
      const ka = parseInt(a.khoi, 10) || 0;
      const kb = parseInt(b.khoi, 10) || 0;
      if (ka !== kb) return ka - kb;
      return a.name.localeCompare(b.name, 'vi', { numeric: true });
    });

    return {
      ok: true,
      tuan,
      weekLabel,
      totalClasses: targetClasses.length,
      scannedClasses: scannedCount,
      failedClasses: failedCount,
      lbgTeachersScanned,
      lbgLessonsFound,
      source: lbgLessonsFound > 0 ? 'lbg' : 'sdb',
      dayDates,
      classes: classResults,
      weeks: weeksList.slice(0, 45),
      scannedAt: new Date().toISOString(),
    };
  }

  if (typeof chrome !== 'undefined' && chrome.runtime && chrome.runtime.onMessage) {
    chrome.runtime.onMessage.addListener((request, sender, sendResponse) => {
      if (!request || !request.action) return;

      if (request.action === 'MOBILE_GET_SINGLE_SDB_DETAIL') {
        getSingleSdbLessonDetail(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_DELETE_SINGLE_SDB') {
        deleteSingleSdbLesson(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_SIGN_SINGLE_SDB') {
        signSingleSdbLesson(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_SEARCH_STUDENT_ONLINE') {
        const pattern =
          (request.payload && request.payload.pattern) || request.pattern || '';
        const lopHint =
          (request.payload && request.payload.lop) || request.lop || '';
        const fieldHint =
          (request.payload && request.payload.field) || request.field || 'all';
        searchStudentsOnline(pattern, lopHint, fieldHint)
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_GET_STUDENT_DETAIL') {
        getStudentDetailOnline(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_SDTH_GET_SMARTCA_INFO') {
        getSmartCaInfoMobile()
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_SDTH_LIST') {
        listSoDiemTongHop(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_SDTH_CHECK_MON_PHU') {
        checkDanhSachKyMonPhu(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_SDTH_GET_FILES') {
        getFilesKySoSmartCa(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_SDTH_HASH_FILE') {
        hashFileSmartCa(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_SDTH_SIGN_HASH') {
        signHashSmartCa(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_SDTH_CHECK_FILE') {
        checkFileKySoSmartCa(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_SDTH_UPDATE_STATUS') {
        updateStatusFileKySoSmartCa(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_SOKET_GET_STATUS') {
        getSoKetGvcnStatus(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_SOKET_AUTO_FILL') {
        autoFillSoKetGvcn(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_SOKET_SAVE_FULL') {
        saveSoKetGvcnFull(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }


      if (request.action === 'MOBILE_LBG_GET_WEEKS') {
        lbgGetWeeks()
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_LBG_CHECK_WEEK_EXISTS') {
        lbgCheckWeekExists(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, exists: null, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_LBG_GEN_WEEK') {
        lbgGenWeek(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_LBG_DELETE_WEEK') {
        lbgDeleteWeek(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_LBG_GET_LOG') {
        lbgGetLog(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_LBG_RESTORE_LOG') {
        lbgRestoreLog(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_LBG_LOOKUP_PPCT') {
        lbgLookupPpct(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_LBG_LOOKUP_PPCT_BATCH') {
        lbgLookupPpctBatch(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_LBG_SAVE_WEEK') {
        lbgSaveWeek(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }


      if (request.action === 'MOBILE_GADT_INIT') {
        gadtInit()
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_GADT_LIST') {
        gadtList(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_GADT_SUBMIT') {
        gadtSubmit(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_GADT_CANCEL_SUBMIT') {
        gadtCancelSubmit(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_GADT_DELETE') {
        gadtDelete(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_GADT_REVIEW') {
        gadtReview(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_GADT_SIGN_SMARTCA') {
        gadtSignSmartCa(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_GADT_GET_PPCT') {
        gadtGetPpct(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_GADT_SAVE_META') {
        gadtSaveMeta(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_GADT_UPLOAD_FILE') {
        gadtUploadFile(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_GADT_VIEW_URL') {
        gadtViewUrl(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_GADT_GET_COMMENTS') {
        gadtGetComments(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_GADT_QUICK_SUMMARY') {
        gadtQuickSummary()
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }


      if (request.action === 'MOBILE_DIEM_DANH_INIT') {
        diemDanhInit()
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_DIEM_DANH_GET_LOPS') {
        diemDanhGetLops(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_DIEM_DANH_LOAD') {
        diemDanhLoad(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_HS_GET_CLASSES') {
        hsGetClasses()
          .then((res) => sendResponse(res))
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_HS_LIST') {
        hsGetStudents(request.payload || {})
          .then((res) => sendResponse(res))
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_HS_FETCH_THUMBS') {
        hsFetchThumbs(request.payload || {})
          .then((res) => sendResponse(res))
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_HS_GET_EXTRA') {
        hsGetStudentExtra(request.payload || {})
          .then((res) => sendResponse(res))
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_HS_UPLOAD_PHOTO') {
        hsUploadPhoto(request.payload || {})
          .then((res) => sendResponse(res))
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_HS_SAVE_STUDENT') {
        hsSaveStudent(request.payload || {})
          .then((res) => sendResponse(res))
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_HS_QUICK_UPDATE_PHOTO') {
        hsQuickUpdatePhoto(request.payload || {})
          .then((res) => sendResponse(res))
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_HS_DELETE_PHOTO') {
        hsDeletePhoto(request.payload || {})
          .then((res) => sendResponse(res))
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_SODIEM_GV_FETCH') {
        soDiemGvFetch(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_SODIEM_GV_UPLOAD') {
        soDiemGvUpload(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_FREE_PERIODS_SCAN') {
        freePeriodsScan(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_TEACHERS_FETCH_PHOTOS') {
        teachersFetchPhotos(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_DIEM_DANH_SAVE') {
        diemDanhSave(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_GET_URLS') {
        (async () => {
          const origin = getOrigin();
          const { token, year, classes } = await getAuthContext();
          const p = request.payload || {};
          const lbgUrl = `${origin}/v5/?load=edu.lich_bao_giang.lich_bao_giang&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
          let sdbUrl = `${origin}/v5/?load=app.sodaubai.serv.so_dau_bai&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
          if (p.lop) {
            const clsObj = findClassObj(classes, p.lop);
            if (clsObj && clsObj.id) {
              const capHoc = String(clsObj.cap_hoc || clsObj.capHoc || '2');
              const khoiNum = String(
                clsObj.khoi || clsObj.khoiHoc || (String(p.lop).match(/^\d+/)?.[0] || '')
              );
              const tuan = String(p.tuan || '1').replace(/\D/g, '') || '1';
              sdbUrl = `${origin}/v5/?load=app.sodaubai.serv.so_dau_bai&capHoc=${encodeURIComponent(capHoc)}&lopHoc=${encodeURIComponent(clsObj.id)}&khoiHoc=${encodeURIComponent(khoiNum)}&tuanHoc=${encodeURIComponent(tuan)}&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
            }
          }
          sendResponse({ ok: true, lbgUrl, sdbUrl });
        })();
        return true;
      }
    });
  }
})();
