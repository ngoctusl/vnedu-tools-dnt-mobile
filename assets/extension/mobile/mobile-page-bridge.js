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

  function extractList(json) {
    if (!json) return [];
    if (Array.isArray(json)) return json;
    if (Array.isArray(json.aRoot)) return json.aRoot;
    if (Array.isArray(json.data)) return json.data;
    if (Array.isArray(json.rows)) return json.rows;
    if (Array.isArray(json.result)) return json.result;
    if (Array.isArray(json.items)) return json.items;
    if (json.data && typeof json.data === 'object') {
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

  async function fetchSdbRowInfo(origin, token, year, capHoc, clsObj, tuan, thuNum, buoi, tiet) {
    const khoiNum = String(clsObj.khoi || clsObj.khoiHoc || (String(clsObj.tenLop || '').match(/^\d+/)?.[0] || ''));
    const sdbUrl = `${origin}/v5/?load=app.sodaubai.serv.so_dau_bai&capHoc=${encodeURIComponent(capHoc)}&lopHoc=${encodeURIComponent(clsObj.id)}&khoiHoc=${encodeURIComponent(khoiNum)}&tuanHoc=${encodeURIComponent(tuan || '1')}&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const resp = await fetch(sdbUrl, { credentials: 'include' });
    if (!resp.ok) return { htmlText: '', row: null, deleteEndpoint: '' };
    const htmlText = await resp.text();
    const epMatch = htmlText.match(/app\.sodaubai\.serv\.so_dau_bai\.(delete|del|xoa|remove)\b/i);
    const deleteEndpoint = epMatch ? `app.sodaubai.serv.so_dau_bai.${epMatch[1]}` : '';

    if (typeof DOMParser === 'undefined') {
      return { htmlText, row: null, deleteEndpoint };
    }
    const doc = new DOMParser().parseFromString(htmlText, 'text/html');
    const tds = Array.from(doc.querySelectorAll('td[chitiet_id]'));
    const tStr = String(tiet || '').replace(/\D/g, '');
    const thuStr = String(thuNum || '');
    const buoiStr = String(buoi || '');

    const pick = tds.find((td) => {
      const ct = (td.getAttribute('chitiet_id') || '').trim();
      if (!ct) return false;
      const tdThu = (td.getAttribute('thu') || '').trim();
      const tdTiet = (td.getAttribute('tiet') || '').replace(/\D/g, '');
      const tdBuoi = (td.getAttribute('buoi') || '').trim();
      return tdThu === thuStr && tdTiet === tStr && (!buoiStr || !tdBuoi || tdBuoi === buoiStr);
    }) || tds.find((td) => {
      const ct = (td.getAttribute('chitiet_id') || '').trim();
      if (!ct) return false;
      return (td.getAttribute('thu') || '').trim() === thuStr &&
             (td.getAttribute('tiet') || '').replace(/\D/g, '') === tStr;
    });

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

  async function getSingleSdbLessonDetail(payload) {
    const origin = getOrigin();
    const { token, year, classes } = await getAuthContext();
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
    const { row } = await fetchSdbRowInfo(origin, token, year, capHoc, clsObj, tuan, thuNum, buoi, tiet);
    if (!row) {
      return { ok: false, error: 'Không tìm thấy chi tiết tiết đã ký trên SĐB.' };
    }
    return { ok: true, detail: row };
  }

  async function deleteSingleSdbLesson(payload) {
    const origin = getOrigin();
    const { token, year, classes } = await getAuthContext();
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
    const fetched = await fetchSdbRowInfo(origin, token, year, capHoc, clsObj, tuan, thuNum, buoi, tiet);
    detectedEndpoint = fetched.deleteEndpoint || '';
    if (!chitietId && fetched.row?.chitietId) {
      chitietId = fetched.row.chitietId;
    }
    if (!chitietId) {
      return { ok: false, error: 'Không tìm thấy mã tiết đã ký trên vnEdu để xóa.' };
    }

    const candidates = [
      detectedEndpoint,
      'app.sodaubai.serv.so_dau_bai.delete',
      'app.sodaubai.serv.so_dau_bai.del',
      'app.sodaubai.serv.so_dau_bai.xoa',
    ].filter((v, idx, arr) => v && arr.indexOf(v) === idx);

    let lastErr = '';
    for (const ep of candidates) {
      const delUrl = `${origin}/v5/?call=${encodeURIComponent(ep)}&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
      const body = new URLSearchParams({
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

  async function searchStudentsOnline(pattern, lopHint) {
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

    // 1. Try vnEdu edu.hoc_sinh.search (supports aRoot / data / rows / result)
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
        limit: '30',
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
              if (
                normVn(fullName).includes(qNorm) ||
                normVn(tenLop).includes(qNorm)
              ) {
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
      rows = found.slice(0, 40);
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
    let smartcaaccount = String(saved.smartcaaccount || '').trim();
    let smartcaseri = String(saved.smartcaseri || '').trim();
    const giaoVienId = String(
      (st.loginInfo && st.loginInfo.giaoVienId) ||
        info.giaoVienId ||
        window.phpviet_gv_id ||
        window.__autoGiaoVienId ||
        uid ||
        ''
    ).trim();

    const pickDeep = (obj, found = { userid: '', seri: '' }) => {
      if (!obj || typeof obj !== 'object') return found;
      if (Array.isArray(obj)) {
        for (const it of obj) pickDeep(it, found);
        return found;
      }
      for (const [k, v] of Object.entries(obj)) {
        if (v && typeof v === 'object') {
          pickDeep(v, found);
        } else if (v !== null && v !== undefined) {
          const s = String(v).trim();
          if (!s || s === String(uid) || s === 'null' || s === 'undefined') continue;
          const kl = k.toLowerCase();
          if (/^0\d{11}$/.test(s) && !/id_truong|school|lop|folder|file/.test(kl)) {
            found.userid = s;
          } else if (
            !found.userid &&
            /^(?:userid|user_id_smartca|smartca_user|smartca_id|smartcaaccount|smartca_account|username_smartca|cccd|cmnd|mst|so_cccd|so_dinh_danh|ma_thue_bao|thue_bao|tai_khoan_smartca|account_smartca)$/.test(kl)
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
            (/^(?:seri|serial|serial_number|serialnumber|cert_serial|certserial|serial_cts|so_seri|credential_id|smartcaseri|smartca_seri)$/.test(kl) ||
              (/^[0-9a-f]{24,64}$/i.test(s) && !/token|hash|sign|session|md5|sha/.test(kl)))
          ) {
            found.seri = s;
          }
        }
      }
      return found;
    };

    // 1) Quét localStorage / sessionStorage của trình duyệt vnEdu
    if (!smartcaaccount || !smartcaseri) {
      const scanStore = (store) => {
        if (!store) return;
        try {
          for (let i = 0; i < store.length; i++) {
            const k = String(store.key(i) || '');
            const v = String(store.getItem(k) || '').trim();
            if (!v) continue;
            if (!smartcaaccount && /smartca.*user|user.*smartca|kyso.*user|smartca.*acc|cccd/i.test(k) && /^[0-9A-Za-z._-]{6,32}$/.test(v) && v !== String(uid)) {
              smartcaaccount = v;
            }
            if (!smartcaseri && /smartca.*seri|seri.*smartca|kyso.*seri|cert.*seri/i.test(k) && /^[0-9a-fA-F]{16,64}$/.test(v)) {
              smartcaseri = v;
            }
            if (v.startsWith('{') && v.endsWith('}')) {
              try {
                const got = pickDeep(JSON.parse(v));
                if (!smartcaaccount && got.userid) smartcaaccount = got.userid;
                if (!smartcaseri && got.seri) smartcaseri = got.seri;
              } catch (_) {}
            }
          }
        } catch (_) {}
      };
      scanStore(window.localStorage);
      scanStore(window.sessionStorage);
    }

    // 2) Thử các biến thể API checkCredentials trên vnEdu
    if ((!smartcaaccount || !smartcaseri) && token) {
      const variants = [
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
            headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest' },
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
          }
        } catch (_) {}
      }
    }

    if (smartcaaccount || smartcaseri) {
      try {
        if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
          chrome.storage.local.set({ dntSmartCaConfig: { smartcaaccount, smartcaseri } });
        }
      } catch (_) {}
    }

    return {
      ok: true,
      smartcaaccount,
      smartcaseri,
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
    let detectedAcc = '';
    let detectedSeri = '';
    for (const it of items) {
      if (!it || typeof it !== 'object') continue;
      const u = String(it.user_kyso || '').trim();
      const e = String(it.email_kyso || '').trim();
      if (!detectedAcc && u && u !== 'null') detectedAcc = u;
      if (!detectedSeri && e && e !== 'null') detectedSeri = e;
      if (detectedAcc && detectedSeri) break;
    }
    if (detectedAcc || detectedSeri) {
      try {
        if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
          chrome.storage.local.set({
            dntSmartCaConfig: {
              smartcaaccount: detectedAcc,
              smartcaseri: detectedSeri,
            },
          });
        }
      } catch (_) {}
    }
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
    const listId = Array.isArray(payload.listId) ? payload.listId : [];
    const body = new URLSearchParams({
      my_token: token,
      my_user_id: String(uid || ''),
      app_nam_hoc: year,
      list_id: JSON.stringify(listId),
      role: String(payload.role ?? '1'),
      object_type: String(payload.objectType || '33'),
    });
    const url = `${origin}/v5/?call=app.kyso.hocba.serv.smartca.getFileKySoSmartCa&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
    const resp = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest' },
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
    const dataKy = Array.isArray(payload.dataKy) ? payload.dataKy : [];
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
    const resp = await fetch(url, {
      method: 'POST',
      credentials: 'include',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest' },
      body: body.toString(),
    });
    const txt = await resp.text();
    let json = null;
    try { json = JSON.parse(txt); } catch (_) {}
    const msgNorm = normVn(json?.message || json?.msg || json?.error || '');
    const stNorm = String(json?.status ?? '').trim().toLowerCase();
    const hasErrKeyword = /(loi|that bai|khong thanh cong|khong tim thay|chua cau hinh|het han|khong hop le|invalid|failed|error)/.test(msgNorm);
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
    const items = Array.isArray(payload.data) ? payload.data : [];
    if (items.length === 0) return { ok: false, error: 'Không có dữ liệu hash để gửi ký số.' };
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
      headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest' },
      body: body.toString(),
    });
    const txt = await resp.text();
    let json = null;
    try { json = JSON.parse(txt); } catch (_) {}
    const ok = resp.ok && json && json.success !== false && json.success !== 0 && json.success !== '0' && !json.error;
    const errMsg = json?.msg || json?.message || json?.error || (!ok ? txt.slice(0, 220) : '');
    return { ok: Boolean(ok), data: json, error: errMsg, rawText: txt.slice(0, 300) };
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
      headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest' },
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
      headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest' },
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

    const qs = new URLSearchParams({
      call: 'app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachKyMonPhu',
      _dc: String(Date.now()),
      my_user_id: String(uid || ''),
      app_nam_hoc: year,
      my_token: token,
      id,
      lop_hoc_id: lopHocId,
      page: '1',
      start: '0',
      limit: '50',
    });
    const resp = await fetch(`${origin}/v5/?${qs.toString()}`, {
      credentials: 'include',
      headers: { 'X-Requested-With': 'XMLHttpRequest' },
    });
    const txt = await resp.text();
    let json = null;
    try { json = JSON.parse(txt); } catch (_) {}
    if (!resp.ok || !json) {
      return { ok: false, error: `Không kiểm tra được GV môn phụ (HTTP ${resp.status}).` };
    }
    const items = extractList(json);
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
        searchStudentsOnline(pattern, lopHint)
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
