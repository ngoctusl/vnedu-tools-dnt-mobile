(function() {
    if (window.__vneduLoginInfoScannerInitialized) return;
    window.__vneduLoginInfoScannerInitialized = true;

    async function layThongTinDangNhap() {
        const info = {
            myToken: window.__autoMyToken || '',
            myUserId: window.__autoUserId || '',
            giaoVienId: (window.phpviet_gv_id ? String(window.phpviet_gv_id).trim() : '') || window.__autoGiaoVienId || '',
            namHoc: '',
            truongId: window.__autoTruongId || '',
            hoTen: (window.phpviet_user && window.phpviet_user.full_name ? String(window.phpviet_user.full_name).trim() : ''),
            email: '',
            sdt: '',
            username: ''
        };

        const isValidEmail = (s) => /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/i.test(String(s || '').trim());
        const normalizePhone = (s) => {
            const cleaned = String(s || '').replace(/[^\d+]/g, '');
            if (/^(0|\+?84)\d{8,10}$/.test(cleaned)) return cleaned;
            return '';
        };

        const nameCandidates = [];
        const seenNames = new Set();

        const addName = (name) => {
            if (!name || typeof name !== 'string') return;
            const clean = name.replace(/\s+/g, ' ').trim();
            if (!clean || clean.length < 3 || clean.length > 50) return;
            if (/trường|thcs|mường bám|sơn la|quản lý|danh sách|học sinh|lớp|nhân sự|giáo viên|sổ điểm|trang|hiển thị|refresh|start|go/i.test(clean)) return;
            const words = clean.split(/\s+/);
            if (words.length < 2 || words.length > 6) return;
            const key = clean.toLowerCase();
            if (!seenNames.has(key)) {
                seenNames.add(key);
                nameCandidates.push(clean);
            }
        };

        const scanText = (txt) => {
            if (!txt || typeof txt !== 'string') return;
            if (!info.myToken) {
                const m = txt.match(/my_?token\s*[:=]\s*['"]?([a-f0-9]{16,64})['"]?/i);
                if (m) info.myToken = m[1];
            }
            if (!info.myUserId) {
                const m = txt.match(/my_?user_?id\s*[:=]\s*['"]?(\d{5,15})['"]?/i);
                if (m) info.myUserId = m[1];
            }
            if (!info.giaoVienId) {
                const m = txt.match(/(?:phpviet_?gv_?id|giao_?vien_?id|id_?giao_?vien|gv_?id)\s*[:=]\s*['"]?(\d{5,15})['"]?/i);
                if (m) info.giaoVienId = m[1];
            }
            if (!info.truongId) {
                const m = txt.match(/(?:truong_?id|id_?truong)\s*[:=]\s*['"]?(\d{5,15})['"]?/i);
                if (m) info.truongId = m[1];
            }
            if (!info.namHoc) {
                const m = txt.match(/(?:app_?nam_?hoc|nam_?hoc)\s*[:=]\s*['"]?(20\d{2})['"]?/i);
                if (m) info.namHoc = m[1];
            }
        };

        const scanObj = (obj, depth = 0) => {
            if (!obj || typeof obj !== 'object' || depth > 5) return;
            if (obj instanceof Element || obj instanceof Document || obj instanceof Window) return;

            const entries = Array.isArray(obj) ? obj.map((v, i) => [i, v]) : Object.entries(obj);
            for (const [k, v] of entries) {
                const key = String(k).toLowerCase();
                if (typeof v === 'string' || typeof v === 'number') {
                    const val = String(v).trim();
                    if (!val) continue;

                    if (!info.myToken && /^(my_?token|token|access_?token)$/.test(key) && val.length >= 16) info.myToken = val;
                    if (!info.myUserId && /^(my_?user_?id|user_?id|userid|uid)$/.test(key) && /^\d{5,15}$/.test(val)) info.myUserId = val;
                    if (!info.giaoVienId && /^(phpviet_?gv_?id|giao_?vien_?id|id_?giao_?vien|gv_?id|teacher_?id)$/.test(key) && /^\d{5,15}$/.test(val)) info.giaoVienId = val;
                    if (!info.truongId && /^(truong_?id|id_?truong|school_?id|don_?vi_?id)$/.test(key) && /^\d{5,15}$/.test(val)) info.truongId = val;
                    if (!info.namHoc && /^(app_?nam_?hoc|nam_?hoc|school_?year)$/.test(key) && /^20\d{2}$/.test(val)) info.namHoc = val;

                    if (typeof v === 'string' && /(ho_ten|hoten|full_?name|fullname|user_?name|ten_nguoi_dung|tennguoidung|ten_hien_thi|display_?name|can_bo_ten|giao_vien_ten|ten_gv)/i.test(key)) {
                        addName(v);
                    }
                    if (!info.email && /^(email|mail|user_?email|gv_?email|gmail|thu_?dien_?tu)$/i.test(key) && isValidEmail(val)) {
                        info.email = val;
                    }
                    if (!info.sdt && /^(sdt|so_?dien_?thoai|dien_?thoai|dien_?thoai_?di_?dong|phone|mobile|tel|phone_?number|so_?dt|dt_?di_?dong)$/i.test(key)) {
                        const ph = normalizePhone(val);
                        if (ph) info.sdt = ph;
                    }
                    if (!info.username && /^(username|user_?name|login_?name|ten_?dang_?nhap)$/i.test(key) && !/\s/.test(val) && val.length >= 3 && val.length <= 64) {
                        info.username = val;
                    }
                } else if (v && typeof v === 'object') {
                    const ho = v.ho_dem ?? v.hoDem ?? v.ho ?? '';
                    const ten = v.ten ?? v.ten_nguoi_dung ?? v.first_name ?? '';
                    if (typeof ho === 'string' && typeof ten === 'string' && ho && ten) {
                        addName(`${ho} ${ten}`);
                    }
                    scanObj(v, depth + 1);
                }
            }
        };

        // 1. Gom đệ quy toàn bộ window và iframe nhiều cấp
        const wins = [];
        const seenWins = new Set();
        const collectWindows = (w) => {
            if (!w || seenWins.has(w)) return;
            seenWins.add(w);
            wins.push(w);
            try {
                w.document.querySelectorAll('iframe').forEach((ifr) => {
                    try { if (ifr.contentWindow) collectWindows(ifr.contentWindow); } catch (e) {}
                });
            } catch (e) {}
        };
        collectWindows(window);

        // 2. Quét toàn bộ nguồn trên từng frame
        for (const w of wins) {
            try {
                if (!info.giaoVienId && w.phpviet_gv_id) info.giaoVienId = String(w.phpviet_gv_id).trim();
                if (w.phpviet_user && typeof w.phpviet_user === 'object') {
                    const pu = w.phpviet_user;
                    if (!info.hoTen && pu.full_name) info.hoTen = String(pu.full_name).trim();
                    if (!info.myUserId && pu.id) info.myUserId = String(pu.id).trim();
                    if (!info.email) {
                        const em = pu.email || pu.mail || pu.user_email || pu.gmail || '';
                        if (isValidEmail(em)) info.email = String(em).trim();
                    }
                    if (!info.sdt) {
                        const ph = normalizePhone(pu.phone || pu.mobile || pu.sdt || pu.dien_thoai || pu.so_dien_thoai || pu.tel || pu.phone_number || '');
                        if (ph) info.sdt = ph;
                    }
                    if (!info.username) {
                        const un = String(pu.username || pu.user_name || pu.account || pu.login_name || '').trim();
                        if (un && !/\s/.test(un)) info.username = un;
                    }
                }
            } catch (e) {}
            try {
                if (w.Ext?.Ajax?.extraParams) scanObj(w.Ext.Ajax.extraParams, 0);
                if (w.Ext?.Ajax?.defaultParams) scanObj(w.Ext.Ajax.defaultParams, 0);
            } catch (e) {}

            try { scanText(w.location.href); } catch (e) {}
            try { scanText(w.document.cookie); } catch (e) {}

            try {
                const entries = w.performance.getEntriesByType('resource');
                for (let i = entries.length - 1; i >= 0; i--) {
                    const url = entries[i].name;
                    if (!/(my_token|my_user_id|truong_id|nam_hoc|giao_vien_id)=/i.test(url)) continue;
                    const params = new URL(url).searchParams;
                    if (!info.myToken) info.myToken = params.get('my_token') || '';
                    if (!info.myUserId) info.myUserId = params.get('my_user_id') || '';
                    if (!info.giaoVienId) info.giaoVienId = params.get('giao_vien_id') || params.get('id_giao_vien') || params.get('gv_id') || '';
                    if (!info.truongId) info.truongId = params.get('truong_id') || params.get('id_truong') || params.get('don_vi_id') || '';
                    if (!info.namHoc) info.namHoc = params.get('app_nam_hoc') || params.get('nam_hoc') || '';
                }
            } catch (e) {}

            try {
                w.document.querySelectorAll('script:not([src])').forEach((sc) => {
                    if (!info.myToken || !info.myUserId) scanText(sc.textContent);
                });
            } catch (e) {}

            ['localStorage', 'sessionStorage'].forEach((stName) => {
                try {
                    const st = w[stName];
                    if (!st) return;
                    for (let i = 0; i < st.length; i++) {
                        const key = st.key(i);
                        const val = st.getItem(key);
                        if (!val) continue;
                        if (val.trim().startsWith('{') || val.trim().startsWith('[')) {
                            try { scanObj(JSON.parse(val), 0); } catch (e) {}
                        } else {
                            scanObj({ [key]: val }, 0);
                            scanText(val);
                        }
                    }
                } catch (e) {}
            });

            try {
                Object.keys(w).forEach((k) => {
                    if (/^(chrome|webkit|__)/i.test(k)) return;
                    let val;
                    try { val = w[k]; } catch (e) { return; }
                    if (typeof val === 'string' || typeof val === 'number') {
                        scanObj({ [k]: val }, 0);
                    } else if (val && typeof val === 'object') {
                        scanObj(val, 1);
                    }
                });
            } catch (e) {}

            try {
                w.document.querySelectorAll('a, span, div, button, label').forEach((el) => {
                    if (el.closest('table') || el.children.length > 2) return;
                    const txt = (el.innerText || el.getAttribute('title') || '').trim();
                    if (!txt || txt.length > 35) return;
                    if (/(xin chào|chào|user|tài khoản|gv|giáo viên)/i.test(`${el.className} ${el.id} ${txt}`)) {
                        addName(txt.replace(/^(xin chào|chào|gv\.?|giáo viên)\s*/i, '').trim());
                    }
                });
            } catch (e) {}
        }

        if (!info.namHoc) info.namHoc = String(new Date().getFullYear());
        if (!info.hoTen) info.hoTen = nameCandidates[0] || '';

        window.__autoMyToken = info.myToken;
        window.__autoUserId = info.myUserId;
        window.__autoGiaoVienId = info.giaoVienId;
        window.__autoTruongId = info.truongId;
        window.__hoTenNguoiDangNhap = info.hoTen;
        window.__thongTinDangNhap = info;

        const payload = {
            ...info,
            updatedAt: new Date().toLocaleTimeString('vi-VN', { hour12: false }),
            pageUrl: window.location.hostname
        };

        window.postMessage({ type: 'VNEDU_LOGIN_INFO_RESULT', info: payload }, '*');
        console.log('%c✅ [VnEdu Tools - DNT] THÔNG TIN ĐĂNG NHẬP:', 'color:#16a34a;font-weight:bold;font-size:13px;', payload);
        return payload;
    }

    // Quét ngay khi mở web + quét bổ sung khi ExtJS/AJAX tải xong
    async function runInitialScans() {
        const r1 = await layThongTinDangNhap();
        if (!r1.myToken || !r1.myUserId || !r1.truongId || !r1.hoTen) {
            setTimeout(async () => {
                const r2 = await layThongTinDangNhap();
                if (!r2.myToken || !r2.myUserId || !r2.truongId || !r2.hoTen) {
                    setTimeout(() => layThongTinDangNhap(), 2500);
                }
            }, 1500);
        }
    }

    window.addEventListener('message', (event) => {
        if (event.data && event.data.type === 'VNEDU_REFRESH_LOGIN_INFO') {
            layThongTinDangNhap();
        }
    });

    if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', runInitialScans);
    } else {
        runInitialScans();
    }
})();

// Bridge cho cửa sổ ký số SmartCA khi mở từ tiện ích (tránh lỗi parent.destroyPanelKyso is not a function)
(function () {
    const origDestroy = typeof window.destroyPanelKyso === 'function' ? window.destroyPanelKyso : null;
    window.destroyPanelKyso = function (...args) {
        try {
            let safeArgs = [];
            try { safeArgs = JSON.parse(JSON.stringify(args)); } catch (_) {
                safeArgs = args.map(a => (a && typeof a === 'object') ? Object.fromEntries(Object.entries(a).filter(([, v]) => typeof v !== 'function')) : a);
            }
            console.log('[VnEdu Tools - DNT] destroyPanelKyso called with:', safeArgs);
            window.postMessage({ type: 'VNEDU_DNT_KYSO_FINISHED', args: safeArgs }, '*');
        } catch (_) {}
        if (origDestroy) {
            try { return origDestroy.apply(this, args); } catch (_) {}
        }
    };
})();
