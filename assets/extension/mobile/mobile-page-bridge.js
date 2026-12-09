(function () {
  if (window.__dntMobilePageBridgeReady) return;
  window.__dntMobilePageBridgeReady = true;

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
      info.myToken ||
      window.__autoMyToken ||
      window.my_token ||
      urlParams.get('my_token') ||
      getCookie('vnedu_csrf_token') ||
      '';
    const uid =
      info.myUserId ||
      window.__autoUserId ||
      window.my_user_id ||
      window.phpviet_user_id ||
      urlParams.get('my_user_id') ||
      '';
    const year = String(
      info.namHoc ||
        window.app_nam_hoc ||
        urlParams.get('app_nam_hoc') ||
        new Date().getFullYear()
    ).trim();
    const classes =
      st.schoolClassesInfo && Array.isArray(st.schoolClassesInfo.classes)
        ? st.schoolClassesInfo.classes
        : [];
    return { info, token, uid, year, classes };
  }

  function findClassObj(classes, lopName) {
    const target = normVn(lopName).replace(/\s+/g, '');
    if (!target) return null;
    return (
      classes.find(
        (c) => normVn(c.name || c.ten_lop || c.lop || '').replace(/\s+/g, '') === target
      ) ||
      classes.find((c) =>
        normVn(c.name || c.ten_lop || c.lop || '').replace(/\s+/g, '').includes(target)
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
    const { token, year, classes } = await getAuthContext();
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

    const saveUrl = `${origin}/v5/?call=app.sodaubai.serv.so_dau_bai.save&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const body = new URLSearchParams({
      mon_hoc_id: sub.mon_hoc_id,
      phan_mon_id: sub.phan_mon_id || '0',
      thu: String(thuNum),
      id: '',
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

  async function searchStudentsOnline(pattern) {
    const origin = getOrigin();
    const { token, uid, year } = await getAuthContext();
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
    const qs = new URLSearchParams({
      call: 'edu.hoc_sinh.search',
      _dc: String(Date.now()),
      ...(uid ? { my_user_id: String(uid) } : {}),
      app_nam_hoc: year,
      my_token: token,
      pattern: q,
      page: '1',
      start: '0',
      limit: '30',
    });
    const resp = await fetch(`${origin}/v5/?${qs.toString()}`, {
      credentials: 'include',
      headers: { 'X-Requested-With': 'XMLHttpRequest' },
    });
    if (!resp.ok) return { ok: false, error: `Lỗi kết nối vnEdu (HTTP ${resp.status})` };
    const text = await resp.text();
    let json = null;
    try {
      json = JSON.parse(text);
    } catch (_) {
      return { ok: false, error: 'Phiên vnEdu đã hết hạn hoặc cần đăng nhập lại.' };
    }
    const rows = Array.isArray(json?.data)
      ? json.data
      : Array.isArray(json?.rows)
        ? json.rows
        : Array.isArray(json)
          ? json
          : [];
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
        app_nam_hoc: year,
        my_token: token,
        pupil_id: pupilId,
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

    let rawInfo = infoRes?.data ?? infoRes ?? {};
    if (Array.isArray(rawInfo)) {
      rawInfo = rawInfo[0] || {};
    }
    const mergedInfo = Object.assign({}, payload || {}, (rawInfo && typeof rawInfo === 'object') ? rawInfo : {});
    return {
      ok: true,
      info: mergedInfo,
      htrl: Array.isArray(htrlRes?.data)
        ? htrlRes.data
        : Array.isArray(htrlRes?.rows)
          ? htrlRes.rows
          : [],
      khenThuong: Array.isArray(ktRes?.data)
        ? ktRes.data
        : Array.isArray(ktRes?.rows)
          ? ktRes.rows
          : [],
      kyLuat: Array.isArray(klRes?.data)
        ? klRes.data
        : Array.isArray(klRes?.rows)
          ? klRes.rows
          : [],
    };
  }

  if (typeof chrome !== 'undefined' && chrome.runtime && chrome.runtime.onMessage) {
    chrome.runtime.onMessage.addListener((request, sender, sendResponse) => {
      if (!request || !request.action) return;

      if (request.action === 'MOBILE_SIGN_SINGLE_SDB') {
        signSingleSdbLesson(request.payload || {})
          .then(sendResponse)
          .catch((e) => sendResponse({ ok: false, error: String(e?.message || e) }));
        return true;
      }

      if (request.action === 'MOBILE_SEARCH_STUDENT_ONLINE') {
        const pattern =
          (request.payload && request.payload.pattern) || request.pattern || '';
        searchStudentsOnline(pattern)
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
