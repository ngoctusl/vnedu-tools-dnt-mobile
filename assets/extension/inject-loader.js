(function() {
    if (window.__vneduFloatingLoaderInitialized) return;
    window.__vneduFloatingLoaderInitialized = true;

    let manuallyClosedWhileModuleOpen = false;
    let lastModuleOpenState = false;

    const DEFAULT_WIDTH = 540;
    const DEFAULT_HEIGHT = 630;
    const MIN_WIDTH = 380;
    const MIN_HEIGHT = 420;


    try {
        if (window.location?.origin && /vnedu\.vn$/i.test(window.location.hostname) && typeof chrome !== 'undefined' && chrome.storage?.local) {
            chrome.storage.local.set({ lastVnEduUrl: window.location.origin + '/v5/' });
        }
    } catch (_) {}

    function isExtContextAlive() {
        try { return Boolean(typeof chrome !== 'undefined' && chrome.runtime && chrome.runtime.id); } catch (_) { return false; }
    }
    function safeStorageGet(keys, cb) {
        if (!isExtContextAlive() || !chrome.storage || !chrome.storage.local) {
            if (typeof cb === 'function') cb({});
            return;
        }
        try {
            chrome.storage.local.get(keys, (res) => {
                try { void chrome.runtime?.lastError; } catch (_) {}
                if (typeof cb === 'function') cb(res || {});
            });
        } catch (_) {
            if (typeof cb === 'function') cb({});
        }
    }
    function safeStorageSet(obj, cb) {
        if (!isExtContextAlive() || !chrome.storage || !chrome.storage.local) {
            if (typeof cb === 'function') cb();
            return;
        }
        try {
            chrome.storage.local.set(obj, () => {
                try { void chrome.runtime?.lastError; } catch (_) {}
                if (typeof cb === 'function') cb();
            });
        } catch (_) {
            if (typeof cb === 'function') cb();
        }
    }

    let latestLoginInfoFromPage = null;
    let isFetchingStudents = false;
    let hasAutoFetchedStudentsThisLoad = false;

    async function fetchStudentsFromVnEdu(token, namHoc, forceRefresh = false, userId = '') {
        if (isFetchingStudents) return { ok: false, error: 'Đang tải danh sách học sinh...' };
        if (!token) return { ok: false, error: 'Chưa có token đăng nhập vnEdu.' };
        if (!window.VnEduExcelReader || typeof window.VnEduExcelReader.parseStudentArrayBuffer !== 'function') {
            return { ok: false, error: 'Thiếu bộ đọc Excel.' };
        }

        const year = String(namHoc || new Date().getFullYear()).trim();

        // Nếu không phải tải lại thủ công và đã có cache đúng năm học thì dùng luôn
        if (!forceRefresh && typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
            const existing = await new Promise(resolve => safeStorageGet(['savedStudentsByClass', 'studentClassStats', 'studentsMeta'], resolve));
            if (
                existing.savedStudentsByClass &&
                Object.keys(existing.savedStudentsByClass).length > 0 &&
                existing.studentClassStats &&
                Object.keys(existing.studentClassStats).length > 0 &&
                existing.studentsMeta &&
                existing.studentsMeta.namHoc === year
            ) {
                return {
                    ok: true,
                    cached: true,
                    totalHs: existing.studentsMeta.totalHs || 0,
                    classCount: existing.studentsMeta.classCount || Object.keys(existing.savedStudentsByClass).length
                };
            }
        }

        isFetchingStudents = true;
        const t0 = performance.now();
        try {
            if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                safeStorageSet({ studentsLoading: true });
            }
            const origin = (window.location && window.location.origin && window.location.origin !== 'null')
                ? window.location.origin
                : 'https://vnedu.vn';

            async function downloadAndParse(qsParams) {
                const apiUrl = `${origin}/v5/?${new URLSearchParams(qsParams).toString()}`;
                const resp = await fetch(apiUrl, { credentials: 'include' });
                const buf = await resp.arrayBuffer();
                if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
                const headText = new TextDecoder().decode(buf.slice(0, 300)).trim();
                if (headText.startsWith('{') || (headText.startsWith('<') && !/<table[\s>]|<html|<tr[\s>]/i.test(headText))) {
                    throw new Error(`API không trả file Excel: ${headText.substring(0, 120)}`);
                }
                return (typeof window.VnEduExcelReader.parseStudentDetailsFromArrayBuffer === 'function')
                    ? await window.VnEduExcelReader.parseStudentDetailsFromArrayBuffer(buf)
                    : { map: await window.VnEduExcelReader.parseStudentArrayBuffer(buf), stats: {} };
            }

            async function fetchViaGetHocSinhByClass() {
                const stCtx = await new Promise(resolve => safeStorageGet(['loginInfo', 'schoolClassesInfo'], resolve));
                const uid = String(userId || latestLoginInfoFromPage?.myUserId || stCtx.loginInfo?.myUserId || '').trim();
                let allSchoolClasses = stCtx.schoolClassesInfo?.classes || [];
                if (allSchoolClasses.length === 0) {
                    const clsRes = await fetchAllClassesFromVnEdu({
                        ...(stCtx.loginInfo || {}),
                        ...(latestLoginInfoFromPage || {}),
                        myToken: token,
                        myUserId: uid,
                        namHoc: year
                    });
                    allSchoolClasses = clsRes?.classes || [];
                }
                if (allSchoolClasses.length === 0) throw new Error('Chưa có danh sách lớp từ edu.lop_hoc.getLop');

                const map = {};
                const stats = {};
                const profiles = {};
                const normVal = (v) => String(v ?? '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd').trim();
                const cleanField = (v) => {
                    const s = String(v ?? '').replace(/\s+/g, ' ').trim();
                    return (!s || s.toLowerCase() === 'null' || s.toLowerCase() === 'undefined' || s === '-') ? '' : s;
                };
                const formatDob = (v) => {
                    let s = cleanField(v);
                    if (!s) return '';
                    s = s.replace(/[T\s]+\d{1,2}:\d{2}(:\d{2})?.*$/, '').trim();
                    const iso = s.match(/^(\d{4})[-/](\d{1,2})[-/](\d{1,2})$/);
                    if (iso) return `${iso[3].padStart(2, '0')}/${iso[2].padStart(2, '0')}/${iso[1]}`;
                    const dmy = s.match(/^(\d{1,2})[-/](\d{1,2})[-/](\d{4})$/);
                    if (dmy) return `${dmy[1].padStart(2, '0')}/${dmy[2].padStart(2, '0')}/${dmy[3]}`;
                    return s;
                };
                const joinUnique = (vals, sep = ' | ') => {
                    const out = [];
                    const seenV = new Set();
                    for (const raw of vals) {
                        const s = cleanField(raw);
                        if (!s) continue;
                        const k = normVal(s);
                        if (!k || seenV.has(k)) continue;
                        seenV.add(k);
                        out.push(s);
                    }
                    return out.join(sep);
                };
                const isTruthy = (v) => {
                    if (v === true || v === 1) return true;
                    const n = normVal(v);
                    return Boolean(n && n !== '0' && n !== 'false' && n !== 'khong' && n !== 'khong co' && n !== 'no' && n !== 'null' && n !== '-');
                };

                let cursor = 0;
                const CONCURRENCY = Math.min(8, allSchoolClasses.length);
                const workers = Array.from({ length: CONCURRENCY }, async () => {
                    while (cursor < allSchoolClasses.length) {
                        const cls = allSchoolClasses[cursor++];
                        if (!cls || !cls.id || !cls.tenLop) continue;
                        const lopUp = String(cls.tenLop).trim().toUpperCase();
                        try {
                            const qsObj = {
                                call: 'edu.hoc_sinh.getHocSinh',
                                nam_hoc: year,
                                app_nam_hoc: year,
                                my_token: token,
                                lop_hoc_id: String(cls.id),
                                lop_id: String(cls.id),
                                page: '1',
                                start: '0',
                                limit: '200'
                            };
                            if (uid) qsObj.my_user_id = uid;
                            const resp = await fetch(`${origin}/v5/?${new URLSearchParams(qsObj).toString()}`, { credentials: 'include' });
                            if (!resp.ok) continue;
                            const data = await resp.json();
                            const list = Array.isArray(data) ? data : (data?.aRoot || data?.data || data?.rows || data?.result || []);
                            if (!Array.isArray(list) || list.length === 0) continue;

                            const names = [];
                            const clsProfiles = [];
                            const st = { total: 0, female: 0, boarding: 0, boardingFemale: 0, disabled: 0, poor: 0, nearPoor: 0 };
                            const seen = new Set();

                            for (const item of list) {
                                if (!item || typeof item !== 'object') continue;
                                let ten = String(item.full_name ?? item.ho_va_ten ?? item.ho_ten ?? item.ten_hoc_sinh ?? item.ten_hs ?? item.name ?? '').replace(/\s+/g, ' ').trim();
                                if (!ten) {
                                    const ho = String(item.ho_dem ?? item.ho ?? item.last_name ?? '').trim();
                                    const t = String(item.ten ?? item.first_name ?? '').trim();
                                    ten = `${ho} ${t}`.replace(/\s+/g, ' ').trim();
                                }
                                if (!ten) continue;
                                const hsKey = String(item.id ?? item.hoc_sinh_id ?? ten);
                                if (seen.has(hsKey)) continue;
                                seen.add(hsKey);

                                names.push(ten);
                                st.total++;

                                const gtRaw = item.gioi_tinh ?? item.gioi_tinh_id ?? item.sex ?? item.gender ?? '';
                                const gtNorm = normVal(gtRaw);
                                const isFemale = (gtNorm === 'nu' || gtNorm === 'female' || gtNorm === '0' || gtNorm === 'f' || isTruthy(item.nu) || isTruthy(item.is_nu));
                                const isBoarding = isTruthy(item.ban_tru ?? item.is_ban_tru ?? item.hs_ban_tru ?? item.noi_tru ?? item.is_noi_tru);
                                const isDisabled = isTruthy(item.khuyet_tat ?? item.is_khuyet_tat ?? item.loai_khuyet_tat);
                                const ngheoNorm = normVal(item.ho_ngheo ?? item.dien_ngheo ?? item.ngheo ?? item.dien_chinh_sach ?? item.dien_uu_tien ?? '');
                                const isNearPoor = isTruthy(item.can_ngheo ?? item.is_can_ngheo ?? item.ho_can_ngheo) || ngheoNorm.includes('can ngheo');
                                const isPoor = !isNearPoor && (isTruthy(item.ho_ngheo ?? item.is_ho_ngheo ?? item.ngheo) || ngheoNorm.includes('ho ngheo') || ngheoNorm === 'ngheo');

                                if (isFemale) st.female++;
                                if (isBoarding) {
                                    st.boarding++;
                                    if (isFemale) st.boardingFemale++;
                                }
                                if (isDisabled) st.disabled++;
                                if (isPoor) st.poor++;
                                if (isNearPoor) st.nearPoor++;

                                const isMale = !isFemale && (gtNorm === 'nam' || gtNorm === 'male' || gtNorm === '1' || gtNorm === 'm');
                                const prof = { n: ten };
                                const ns = formatDob(item.ngay_sinh_text ?? item.ngay_sinh ?? item.birthday ?? item.dob);
                                if (ns) prof.ns = ns;
                                if (isFemale) prof.gt = 'Nữ';
                                else if (isMale) prof.gt = 'Nam';
                                const dt = cleanField(item.dan_toc ?? item.ten_dan_toc);
                                if (dt) prof.dt = dt;
                                const dc = cleanField(item.dia_chi) ||
                                    cleanField(item.cho_o_hien_nay) ||
                                    cleanField(item.cho_o_hien_tai) ||
                                    cleanField(item.ho_khau) ||
                                    cleanField(item.dia_chi2);
                                if (dc) prof.dc = dc;
                                const ma = cleanField(item.ma_hoc_sinh ?? item.ma_hs ?? item.student_code);
                                if (ma) prof.ma = ma;
                                const cccd = cleanField(item.so_dinh_danh_ca_nhan ?? item.so_dinh_danh ?? item.ma_dinh_danh ?? item.citizen_id ?? item.cccd ?? item.so_cmnd ?? item.cmt);
                                if (cccd) prof.cccd = cccd;
                                const sdt = joinUnique([
                                    item.sll_mobile,
                                    item.so_dien_thoai_lien_lac,
                                    item.sdt_lien_lac,
                                    item.dien_thoai_lien_lac,
                                    item.dien_thoai_gia_dinh,
                                    item.dien_thoai_phu_huynh,
                                    item.dien_thoai,
                                    item.sdt,
                                    item.so_dien_thoai,
                                    item.dien_thoai_bo,
                                    item.dien_thoai_cha,
                                    item.sdt_bo,
                                    item.dien_thoai_me,
                                    item.sdt_me,
                                    item.dien_thoai_nguoi_giam_ho
                                ], ' / ');
                                if (sdt) prof.sdt = sdt;
                                const bo = cleanField(item.ho_ten_bo ?? item.ho_ten_cha ?? item.ten_bo ?? item.ten_cha ?? item.hoten_bo ?? item.hoten_cha);
                                if (bo) prof.bo = bo;
                                const me = cleanField(item.ho_ten_me ?? item.ten_me ?? item.hoten_me);
                                if (me) prof.me = me;
                                const gh = cleanField(item.ho_ten_nguoi_giam_ho ?? item.nguoi_giam_ho ?? item.ten_nguoi_giam_ho);
                                if (gh) prof.gh = gh;
                                if (isBoarding) prof.bt = 1;
                                clsProfiles.push(prof);
                            }
                            if (names.length > 0) {
                                map[lopUp] = names;
                                stats[lopUp] = st;
                                profiles[lopUp] = clsProfiles;
                            }
                        } catch (_) {}
                    }
                });
                await Promise.all(workers);
                return { map, stats, profiles };
            }

            let sourceUsed = 'edu.hoc_sinh.getHocSinh';
            let parsedDetails = null;
            try {
                parsedDetails = await fetchViaGetHocSinhByClass();
                if (!parsedDetails || Object.keys(parsedDetails.map || {}).length === 0) {
                    throw new Error('edu.hoc_sinh.getHocSinh trống');
                }
            } catch (eGetHs) {
                console.warn('⚠️ [VnEdu Tools - DNT] edu.hoc_sinh.getHocSinh lỗi, thử fallback MOET:', eGetHs);
                sourceUsed = 'export_all_by_lop_moet';
                parsedDetails = await downloadAndParse({
                    call: 'app.csdl.service.thongke.export_all_by_lop_moet',
                    nam_hoc: year,
                    my_token: token,
                    app_nam_hoc: year
                });
            }
            const parsedMap = parsedDetails.map;
            const studentClassStats = parsedDetails.stats || {};
            const savedStudentProfilesByClass = parsedDetails.profiles || null;
            const classCount = Object.keys(parsedMap).length;
            const totalHs = Object.values(parsedMap).reduce((s, arr) => s + arr.length, 0);
            if (classCount === 0 || totalHs === 0) {
                throw new Error('File Excel trả về không có dữ liệu học sinh.');
            }

            const meta = {
                namHoc: year,
                source: sourceUsed,
                totalHs,
                classCount,
                updatedAt: new Date().toLocaleTimeString('vi-VN', { hour12: false }),
                elapsedMs: Math.round(performance.now() - t0)
            };

            if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                await new Promise(resolve => safeStorageSet({
                    savedStudentsByClass: parsedMap,
                    ...(savedStudentProfilesByClass ? { savedStudentProfilesByClass } : {}),
                    studentClassStats,
                    studentsMeta: meta,
                    studentsLoading: false
                }, resolve));
            }
            console.log(`✅ [VnEdu Tools - DNT] Đã tải tự động ${totalHs} HS (${classCount} lớp) trong ${meta.elapsedMs}ms`);
            return { ok: true, totalHs, classCount, elapsedMs: meta.elapsedMs };
        } catch (err) {
            if (!isExtContextAlive() || /Extension context invalidated/i.test(String(err?.message || ''))) return { ok: false, error: 'Tiện ích vừa được tải lại — hãy F5 trang vnEdu.' };
            console.warn('⚠️ [VnEdu Tools - DNT] Lỗi tải DS học sinh từ API:', err);
            if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                safeStorageSet({ studentsLoading: false });
            }
            return { ok: false, error: err.message || 'Không tải được DS học sinh' };
        } finally {
            isFetchingStudents = false;
        }
    }



    let isFetchingMau3 = false;
    async function fetchBoardingFromMau3(token, namHoc) {
        if (isFetchingMau3) return { ok: false, error: 'Đang tải file Mẫu 3...' };
        if (!token) return { ok: false, error: 'Chưa có token đăng nhập vnEdu.' };
        if (!window.VnEduExcelReader || typeof window.VnEduExcelReader.parseStudentDetailsFromArrayBuffer !== 'function') {
            return { ok: false, error: 'Thiếu bộ đọc Excel.' };
        }
        isFetchingMau3 = true;
        const t0 = performance.now();
        try {
            const year = String(namHoc || new Date().getFullYear()).trim();
            const origin = (window.location && window.location.origin && window.location.origin !== 'null')
                ? window.location.origin
                : 'https://vnedu.vn';
            const qs = new URLSearchParams({
                call: 'edu.hoc_sinh.exportAllMau3',
                khoiId: '0',
                exportByLop: '0',
                nam_hoc: year,
                name: 'học sinh toàn trường',
                my_token: token,
                app_nam_hoc: year
            }).toString();
            const resp = await fetch(`${origin}/v5/?${qs}`, { credentials: 'include' });
            const buf = await resp.arrayBuffer();
            if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
            const headText = new TextDecoder().decode(buf.slice(0, 300)).trim();
            if (headText.startsWith('{') || (headText.startsWith('<') && !/<table[\s>]|<html|<tr[\s>]/i.test(headText))) {
                throw new Error(`API Mẫu 3 không trả file Excel: ${headText.substring(0, 120)}`);
            }
            const parsedDetails = await window.VnEduExcelReader.parseStudentDetailsFromArrayBuffer(buf, { preferColBA: true });
            const stats = parsedDetails?.stats || {};
            const classCount = Object.keys(stats).length;
            if (classCount === 0) throw new Error('Không đọc được dữ liệu lớp từ file Mẫu 3.');
            const totalBt = Object.values(stats).reduce((s, x) => s + (x.boarding || 0), 0);
            const totalBtNu = Object.values(stats).reduce((s, x) => s + (x.boardingFemale || 0), 0);
            const totalKt = Object.values(stats).reduce((s, x) => s + (x.disabled || 0), 0);
            const totalNgheo = Object.values(stats).reduce((s, x) => s + (x.poor || 0), 0);
            const totalCanNgheo = Object.values(stats).reduce((s, x) => s + (x.nearPoor || 0), 0);
            const elapsedMs = Math.round(performance.now() - t0);
            if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                await new Promise(resolve => safeStorageSet({
                    studentClassStats: stats,
                    ...(parsedDetails.map && Object.keys(parsedDetails.map).length > 0 ? { savedStudentsByClass: parsedDetails.map } : {})
                }, resolve));
            }
            console.log(`✅ [VnEdu Tools - DNT] Đã tải Mẫu 3 (${classCount} lớp, BT=${totalBt}, KT=${totalKt}, Nghèo=${totalNgheo}, C.Nghèo=${totalCanNgheo}) trong ${elapsedMs}ms`);
            return { ok: true, classCount, totalBt, totalBtNu, totalKt, totalNgheo, totalCanNgheo, elapsedMs };
        } catch (err) {
            console.warn('⚠️ [VnEdu Tools - DNT] Lỗi tải exportAllMau3:', err);
            return { ok: false, error: err.message || 'Không tải được file Mẫu 3' };
        } finally {
            isFetchingMau3 = false;
        }
    }

    let isFetchingToChuyenMon = false;
    let hasAutoFetchedTcmThisLoad = false;
    let hasAutoEnrichedContactThisLoad = false;

    async function enrichLoginContactFromTeacherApi(info) {
        try {
            if (!info || !info.myToken) return;
            if (info.email && info.sdt) return;
            const origin = window.location.origin || 'https://vnedu.vn';
            const uid = String(info.myUserId || '').trim();
            const gvId = String(info.giaoVienId || '').trim();
            const year = String(info.namHoc || new Date().getFullYear()).trim();
            const normName = (s) => String(s || '')
                .normalize('NFD').replace(/[\u0300-\u036f]/g, '')
                .replace(/đ/g, 'd').replace(/Đ/g, 'D')
                .toLowerCase().replace(/\s+/g, ' ').trim();
            const myNormName = normName(info.hoTen);
            const isValidEmail = (s) => /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/i.test(String(s || '').trim());
            const normPhone = (s) => {
                const c = String(s || '').replace(/[^\d+]/g, '');
                return /^(0|\+?84)\d{8,10}$/.test(c) ? c : '';
            };

            const calls = [
                { call: 'edu.giao_vien.getList', nam_hoc: year, page: '1', start: '0', limit: '1000' },
                { call: 'edu.giao_vien.getGiaoVien', nam_hoc: year, page: '1', start: '0', limit: '1000' }
            ];
            let foundEmail = info.email || '';
            let foundSdt = info.sdt || '';

            for (const c of calls) {
                if (foundEmail && foundSdt) break;
                try {
                    const qs = new URLSearchParams({
                        ...c,
                        _dc: String(Date.now()),
                        my_user_id: uid,
                        app_nam_hoc: year,
                        my_token: info.myToken
                    });
                    const resp = await fetch(`${origin}/v5/?${qs.toString()}`, {
                        method: 'GET',
                        credentials: 'include',
                        headers: { 'X-Requested-With': 'XMLHttpRequest' }
                    });
                    if (!resp.ok) continue;
                    const j = await resp.json().catch(() => null);
                    const rows = Array.isArray(j) ? j : (Array.isArray(j?.data) ? j.data : (Array.isArray(j?.aRoot) ? j.aRoot : (Array.isArray(j?.rows) ? j.rows : [])));
                    for (const row of rows) {
                        if (!row || typeof row !== 'object') continue;
                        const rIds = [row.giao_vien_id, row.gv_id, row.id, row.can_bo_id, row.user_id]
                            .map(x => String(x ?? '').trim()).filter(Boolean);
                        const rName = normName(row.ho_ten ?? row.hoten ?? row.full_name ?? row.ten_giao_vien ?? row.ten_gv ?? row.name ?? '');
                        const idMatch = (gvId && rIds.includes(gvId)) || (uid && rIds.includes(uid));
                        const nameMatch = myNormName && rName && rName === myNormName;
                        if (!idMatch && !nameMatch) continue;

                        if (!foundEmail) {
                            const emCand = row.email ?? row.mail ?? row.gmail ?? row.user_email ?? row.thu_dien_tu ?? '';
                            if (isValidEmail(emCand)) foundEmail = String(emCand).trim();
                        }
                        if (!foundSdt) {
                            const phCand = row.dien_thoai ?? row.so_dien_thoai ?? row.sdt ?? row.mobile ?? row.phone ?? row.tel ?? row.so_dt ?? row.dt_di_dong ?? row.dien_thoai_di_dong ?? '';
                            const ph = normPhone(phCand);
                            if (ph) foundSdt = ph;
                        }
                        if (foundEmail && foundSdt) break;
                    }
                } catch (_) {}
            }

            if ((foundEmail && foundEmail !== info.email) || (foundSdt && foundSdt !== info.sdt)) {
                safeStorageGet(['loginInfo'], (st) => {
                    const cur = st.loginInfo || {};
                    const updated = {
                        ...cur,
                        ...(foundEmail ? { email: foundEmail } : {}),
                        ...(foundSdt ? { sdt: foundSdt } : {})
                    };
                    latestLoginInfoFromPage = updated;
                    safeStorageSet({ loginInfo: updated });
                });
            }
        } catch (_) {}
    }

    async function fetchToChuyenMonFromVnEdu(info) {
        if (isFetchingToChuyenMon) return null;
        const token = info?.myToken || '';
        const uid = info?.myUserId || '';
        const year = String(info?.namHoc || new Date().getFullYear()).trim();
        if (!token || !uid) return null;

        isFetchingToChuyenMon = true;
        try {
            const origin = (window.location && window.location.origin && window.location.origin !== 'null') ? window.location.origin : 'https://vnedu.vn';
            const tryGvIds = ['0'];
            if (info?.giaoVienId && info.giaoVienId !== '0') tryGvIds.push(String(info.giaoVienId));

            let picked = null;
            for (const gId of tryGvIds) {
                const qs = new URLSearchParams({
                    call: 'edu.gadt.listToChuyenMonGv',
                    _dc: String(Date.now()),
                    my_user_id: String(uid),
                    app_nam_hoc: year,
                    my_token: token,
                    gv_id: gId,
                    page: '1',
                    start: '0',
                    limit: '25'
                }).toString();
                const resp = await fetch(`${origin}/v5/?${qs}`, { credentials: 'include' });
                if (!resp.ok) continue;
                const data = await resp.json().catch(() => null);
                const rawList = Array.isArray(data) ? data : (data?.data || data?.rows || data?.items || data?.list || []);
                if (!Array.isArray(rawList)) continue;
                for (const item of rawList) {
                    if (!item || typeof item !== 'object') continue;
                    const ten = String(item.ten ?? item.ten_to ?? item.ten_to_chuyen_mon ?? item.name ?? item.text ?? '').replace(/\s+/g, ' ').trim();
                    const id = String(item.to_chuyen_mon ?? item.to_chuyen_mon_id ?? item.id ?? item.ma_to ?? '').trim();
                    if (ten.length >= 4) {
                        picked = { toChuyenMonTen: ten, toChuyenMonId: id };
                        break;
                    }
                }
                if (picked) break;
            }

            if (picked) {
                latestLoginInfoFromPage = { ...(latestLoginInfoFromPage || {}), ...picked };
                safeStorageGet(['loginInfo', 'vneduConfig'], (st) => {
                    const nextLogin = { ...(st.loginInfo || {}), ...picked };
                    const updates = { loginInfo: nextLogin };
                    if (st.vneduConfig && !st.vneduConfig.toChuyenMon) {
                        updates.vneduConfig = { ...st.vneduConfig, toChuyenMon: picked.toChuyenMonTen };
                    }
                    safeStorageSet(updates);
                });
                console.log(`✅ [VnEdu Tools - DNT] Tổ chuyên môn: ${picked.toChuyenMonTen} (ID: ${picked.toChuyenMonId})`);
            }
            return picked;
        } catch (err) {
            console.warn('⚠️ [VnEdu Tools - DNT] Lỗi tải Tổ chuyên môn:', err);
            return null;
        } finally {
            isFetchingToChuyenMon = false;
        }
    }

    let isFetchingClassesInfo = false;
    let hasAutoFetchedClassesThisLoad = false;
                hasAutoFetchedTcmThisLoad = false;

    function findFirstObjectArray(obj, depth = 0) {
        if (!obj || typeof obj !== 'object' || depth > 4) return null;
        if (Array.isArray(obj) && obj.length && typeof obj[0] === 'object') return obj;
        for (const v of Object.values(obj)) {
            const found = findFirstObjectArray(v, depth + 1);
            if (found) return found;
        }
        return null;
    }

    function normVnStr(s) {
        return String(s || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd').replace(/\s+/g, ' ').trim();
    }

    async function fetchAllClassesFromVnEdu(info) {
        if (isFetchingClassesInfo) return null;
        const token = info?.myToken || '';
        const uid = info?.myUserId || '';
        const gvId = info?.giaoVienId || '';
        const hoTenNorm = normVnStr(info?.hoTen || '');
        const year = String(info?.namHoc || new Date().getFullYear()).trim();

        if (!token || !uid) return null;

        isFetchingClassesInfo = true;
        try {
            const origin = (window.location && window.location.origin && window.location.origin !== 'null')
                ? window.location.origin
                : 'https://vnedu.vn';

            const safeFetchJsonArr = async (url) => {
                try {
                    const res = await fetch(url, { credentials: 'include' });
                    if (!res.ok) return [];
                    const txt = await res.text();
                    const trimmed = txt.trim();
                    if (!trimmed || (trimmed[0] !== '{' && trimmed[0] !== '[')) return [];
                    const data = JSON.parse(trimmed);
                    return findFirstObjectArray(data) || [];
                } catch (_) {
                    return [];
                }
            };

            const queryKhoi = async (khoiId) => {
                const qs = new URLSearchParams({
                    call: 'app.sochunhiem.serv.lop.getLopHocByCondition',
                    caps: '(2,3)',
                    mau: 'thcs',
                    _dc: String(Date.now()),
                    my_user_id: uid,
                    app_nam_hoc: year,
                    my_token: token,
                    diem_truong_id: '0',
                    khoi_id: String(khoiId),
                    cuoi_cap: '0',
                    page: '1',
                    start: '0',
                    limit: '500'
                }).toString();
                return safeFetchJsonArr(`${origin}/v5/?${qs}`);
            };

            // Ưu tiên lấy toàn bộ lớp & GVCN qua edu.lop_hoc.getLop (không cần quyền quản trị)
            const getLopQs = new URLSearchParams({
                call: 'edu.lop_hoc.getLop',
                nam_hoc: year,
                _dc: String(Date.now()),
                my_user_id: uid,
                app_nam_hoc: year,
                my_token: token,
                page: '1',
                start: '0',
                limit: '10000'
            }).toString();
            let rawList = await safeFetchJsonArr(`${origin}/v5/?${getLopQs}`);
            if (!rawList || rawList.length === 0) {
                rawList = await queryKhoi(0);
            }
            if (!rawList || rawList.length === 0) {
                const results = await Promise.all([6, 7, 8, 9].map(k => queryKhoi(k)));
                rawList = results.flat();
            }
            if (!rawList || rawList.length === 0) {
                const sdbQs = new URLSearchParams({
                    call: 'app.sodaubai.serv.so_dau_bai.getDanhSachLopByCap',
                    ma_quyen: 'view_detail,export,ket_chuyen,van_thu',
                    _dc: String(Date.now()),
                    my_user_id: uid,
                    app_nam_hoc: year,
                    my_token: token,
                    cap_hoc: String(window.__dntSharedCapHoc || info?.capHoc || latestLoginInfoFromPage?.capHoc || '2'),
                    tuan_hoc: '1',
                    diem_truong_id: '0',
                    page: '1',
                    start: '0',
                    limit: '500'
                }).toString();
                rawList = await safeFetchJsonArr(`${origin}/v5/?${sdbQs}`);
            }

            const seenIds = new Set();
            const classes = [];
            const homeroomClasses = [];

            for (const item of rawList) {
                if (!item || typeof item !== 'object') continue;
                const id = String(item.id ?? item.lop_hoc_id ?? item.lopId ?? '').trim();
                const tenLop = String(item.ten_lop ?? item.tenLop ?? item.ten ?? item.name ?? item.ma_lop ?? '').trim();
                if (!tenLop) continue;
                const dedupKey = id || tenLop.toUpperCase();
                if (seenIds.has(dedupKey)) continue;
                seenIds.add(dedupKey);

                const gvcnId = String(item.chu_nhiem_id ?? item.gv_id ?? item.gvcn_id ?? item.giao_vien_cn_id ?? item.gv_chu_nhiem_id ?? item.giao_vien_id ?? '').trim();
                const gvcn2Id = String(item.chu_nhiem2_id ?? '').trim();
                const tenGvcn = String(item.hotengv ?? item.full_name ?? item.ten_gvcn ?? item.ho_ten_gvcn ?? item.gvcn_ten ?? item.gvcn_name ?? item.ten_chu_nhiem ?? item.chu_nhiem_name ?? item.ten_giao_vien ?? item.gvcn ?? '').trim();
                const khoi = String(item.khoi ?? item.khoi_id ?? (tenLop.match(/^\d+/)?.[0] || '')).trim();
                const siSo = item.sy_so ?? item.si_so ?? item.si_so_hien_tai ?? item.siso ?? '';

                classes.push({ id, tenLop, khoi, gvcnId, gvcn2Id, tenGvcn, siSo });

                // Kiểm tra khớp lớp chủ nhiệm theo chu_nhiem_id / chu_nhiem2_id (khớp phpviet_gv_id) hoặc full_name (khớp họ tên)
                let isHomeroom = false;
                if (gvId && ((gvcnId && gvcnId === gvId) || (gvcn2Id && gvcn2Id === gvId))) isHomeroom = true;
                else if (uid && ((gvcnId && gvcnId === uid) || (gvcn2Id && gvcn2Id === uid))) isHomeroom = true;
                else if (hoTenNorm && tenGvcn && (normVnStr(tenGvcn) === hoTenNorm || normVnStr(tenGvcn).includes(hoTenNorm))) isHomeroom = true;

                if (isHomeroom) {
                    homeroomClasses.push({ id, tenLop });
                }
            }

            classes.sort((a, b) => a.tenLop.localeCompare(b.tenLop, undefined, { numeric: true, sensitivity: 'base' }));
            homeroomClasses.sort((a, b) => a.tenLop.localeCompare(b.tenLop, undefined, { numeric: true, sensitivity: 'base' }));

            const payload = {
                classes,
                homeroomClasses,
                updatedAt: new Date().toLocaleTimeString('vi-VN', { hour12: false })
            };

            if (classes.length > 0 && typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                safeStorageSet({ schoolClassesInfo: payload });
            }
            console.log(`✅ [VnEdu Tools - DNT] Đã lấy ${classes.length} lớp | Lớp CN:`, homeroomClasses);
            return payload;
        } catch (err) {
            console.warn('⚠️ [VnEdu Tools - DNT] Lỗi lấy danh sách lớp & lớp CN:', err);
            return null;
        } finally {
            isFetchingClassesInfo = false;
        }
    }

    let cachedSchoolWeeks = [];
    let isFetchingSchoolWeeks = false;

    async function fetchSchoolWeeksFromVnEdu(info, forceRefresh = false) {
        if (!forceRefresh && cachedSchoolWeeks.length > 0) return cachedSchoolWeeks;
        if (isFetchingSchoolWeeks) return cachedSchoolWeeks;

        const token = info?.myToken || '';
        const uid = info?.myUserId || '';
        const year = String(info?.namHoc || new Date().getFullYear()).trim();
        if (!token || !uid) return cachedSchoolWeeks;

        isFetchingSchoolWeeks = true;
        try {
            const origin = (window.location && window.location.origin && window.location.origin !== 'null')
                ? window.location.origin
                : 'https://vnedu.vn';

            // 1. Lấy danh sách cấp học của trường (edu.lich_bao_giang.getCapHoc2)
            let capsToTry = [];
            try {
                const capQs = new URLSearchParams({
                    call: 'edu.lich_bao_giang.getCapHoc2',
                    _dc: String(Date.now()),
                    my_user_id: uid,
                    app_nam_hoc: year,
                    my_token: token,
                    page: '1',
                    start: '0',
                    limit: '25'
                }).toString();
                const capRes = await fetch(`${origin}/v5/?${capQs}`, { credentials: 'include' });
                if (capRes.ok) {
                    const capData = await capRes.json();
                    const capArr = findFirstObjectArray(capData) || [];
                    for (const c of capArr) {
                        const v = String(c.cap ?? c.id ?? c.cap_id ?? c.value ?? '').trim();
                        if (v && !capsToTry.includes(v)) capsToTry.push(v);
                    }
                }
            } catch (_) {}

            // Luôn thêm fallback cap=2 (THCS) và cap=0 (chung)
            for (const fb of ['2', '0']) {
                if (!capsToTry.includes(fb)) capsToTry.push(fb);
            }

            // 2. Lấy danh sách tuần học (edu.phan_phoi_chuong_trinh_tuan.getList)
            let rawWeeks = [];
            for (const cap of capsToTry) {
                try {
                    const wkQs = new URLSearchParams({
                        call: 'edu.phan_phoi_chuong_trinh_tuan.getList',
                        _dc: String(Date.now()),
                        my_user_id: uid,
                        app_nam_hoc: year,
                        my_token: token,
                        nam_hoc: year,
                        cap: String(cap),
                        page: '1',
                        start: '0',
                        limit: '100'
                    }).toString();
                    const wkRes = await fetch(`${origin}/v5/?${wkQs}`, { credentials: 'include' });
                    if (!wkRes.ok) continue;
                    const wkData = await wkRes.json();
                    const arr = findFirstObjectArray(wkData) || [];
                    if (arr.length > 0) {
                        rawWeeks = arr;
                        break;
                    }
                } catch (_) {}
            }

            if (rawWeeks.length > 0 && window.VnEduExcelReader && typeof window.VnEduExcelReader.normalizeSchoolWeeks === 'function') {
                const normalized = window.VnEduExcelReader.normalizeSchoolWeeks(rawWeeks);
                if (normalized.length > 0) {
                    cachedSchoolWeeks = normalized;
                    if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                        safeStorageSet({ schoolWeeks: normalized });
                    }
                    console.log(`✅ [VnEdu Tools - DNT] Đã tải ${normalized.length} tuần học chính thức từ PPCT tuần.`);
                }
            }
            return cachedSchoolWeeks;
        } catch (err) {
            console.warn('⚠️ [VnEdu Tools - DNT] Lỗi tải danh sách tuần học:', err);
            return cachedSchoolWeeks;
        } finally {
            isFetchingSchoolWeeks = false;
        }
    }

    let isFetchingLbgUpGa = false;
    let hasAutoSyncedLbgThisLoad = false;

    async function fetchLbgAssignmentsFromVnEdu(info, hocKy = 'ALL', forceOverwrite = false) {
        if (isFetchingLbgUpGa) return { ok: false, error: 'Đang đồng bộ Lịch báo giảng...' };
        const storedCtx = (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local)
            ? await new Promise(resolve => safeStorageGet(['loginInfo', 'schoolClassesInfo'], resolve))
            : {};
        const mergedInfo = { ...(storedCtx.loginInfo || {}), ...(latestLoginInfoFromPage || {}) };
        if (info && typeof info === 'object') {
            for (const [k, v] of Object.entries(info)) {
                if (v !== undefined && v !== null && String(v).trim() !== '') mergedInfo[k] = v;
            }
        }
        const token = mergedInfo.myToken || '';
        let gvId = mergedInfo.giaoVienId || '';
        // Nếu trang hiện tại chưa lộ phpviet_gv_id, tự dò từ danh sách lớp chủ nhiệm (chu_nhiem_id khớp họ tên)
        const classesForLookup = storedCtx.schoolClassesInfo?.classes || [];
        const hoTenNorm = normVnStr(mergedInfo.hoTen || '');
        let gvIdFromClasses = '';
        if (hoTenNorm && classesForLookup.length > 0) {
            const matchedCls = classesForLookup.find(c => c.gvcnId && c.tenGvcn && (normVnStr(c.tenGvcn) === hoTenNorm || normVnStr(c.tenGvcn).includes(hoTenNorm)));
            if (matchedCls) gvIdFromClasses = String(matchedCls.gvcnId).trim();
        }
        if (!gvId && gvIdFromClasses) {
            gvId = gvIdFromClasses;
            if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                safeStorageSet({ loginInfo: { ...mergedInfo, giaoVienId: gvId } });
            }
        }
        if (!gvId) gvId = mergedInfo.myUserId || '';
        const year = String(mergedInfo.namHoc || new Date().getFullYear()).trim();

        const saveMeta = (meta) => {
            if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                safeStorageSet({ lbgSyncMeta: meta });
            }
        };

        if (!token) {
            const msg = 'Chưa có token đăng nhập vnEdu.';
            saveMeta({ status: 'error', hocKy: String(hocKy), gvId, year, message: msg, updatedAt: new Date().toLocaleTimeString('vi-VN', { hour12: false }) });
            return { ok: false, error: msg };
        }
        if (!gvId) {
            const msg = 'Chưa tìm thấy ID giáo viên (phpviet_gv_id).';
            saveMeta({ status: 'error', hocKy: String(hocKy), gvId, year, message: msg, updatedAt: new Date().toLocaleTimeString('vi-VN', { hour12: false }) });
            return { ok: false, error: msg };
        }
        if (!window.VnEduExcelReader || typeof window.VnEduExcelReader.parseLbgArrayBuffer !== 'function') {
            return { ok: false, error: 'Thiếu bộ đọc Excel LBG.' };
        }

        const rawHk = String(hocKy == null ? 'ALL' : hocKy).trim().toUpperCase();
        const normalizedHocKy = (!rawHk || rawHk === '0' || rawHk === 'ALL') ? 'ALL' : rawHk;
        const hkLabel = normalizedHocKy === 'ALL' ? 'Cả năm (HK1 + HK2)' : `HK${normalizedHocKy}`;
        isFetchingLbgUpGa = true;
        saveMeta({ status: 'loading', hocKy: normalizedHocKy, gvId, year, message: `Đang tải LBG ${hkLabel}...`, updatedAt: new Date().toLocaleTimeString('vi-VN', { hour12: false }) });

        try {
            const origin = (window.location && window.location.origin && window.location.origin !== 'null')
                ? window.location.origin
                : 'https://vnedu.vn';
            const hkList = normalizedHocKy === 'ALL' ? ['1', '2'] : [normalizedHocKy];
            const mergedMap = new Map();
            let detectedToChuyenMon = '';
            let totalRawRows = 0;
            let totalBytes = 0;
            let lastStatus = 0;
            let lastFormat = '';
            let rawPreview = [];
            let allLessons = [];
            let jsonNotice = '';

            const schoolWeeks = await fetchSchoolWeeksFromVnEdu(mergedInfo, forceOverwrite);

            for (const hk of hkList) {
                const qs = new URLSearchParams({
                    call: 'edu.lich_bao_giang.exportLbgGvByHocKy',
                    nam_hoc: year,
                    giao_vien_id: gvId,
                    hoc_ky: hk,
                    my_token: token,
                    app_nam_hoc: year
                }).toString();
                const apiUrl = `${origin}/v5/?${qs}`;
                const resp = await fetch(apiUrl, { credentials: 'include' });
                lastStatus = resp.status;
                const buf = await resp.arrayBuffer();
                totalBytes += buf.byteLength;
                if (!resp.ok) continue;

                const headText = new TextDecoder().decode(buf.slice(0, 300)).trim();
                if (headText.startsWith('{') || headText.startsWith('[')) {
                    if (!lastFormat) lastFormat = 'JSON';
                    jsonNotice = new TextDecoder().decode(buf).slice(0, 200);
                    continue;
                }

                let one = await window.VnEduExcelReader.parseLbgArrayBuffer(buf, schoolWeeks);
                if ((!one.vneduRows || one.vneduRows.length === 0) && gvIdFromClasses && gvIdFromClasses !== gvId) {
                    const qsAlt = new URLSearchParams({
                        call: 'edu.lich_bao_giang.exportLbgGvByHocKy',
                        nam_hoc: year,
                        giao_vien_id: gvIdFromClasses,
                        hoc_ky: hk,
                        my_token: token,
                        app_nam_hoc: year
                    }).toString();
                    const respAlt = await fetch(`${origin}/v5/?${qsAlt}`, { credentials: 'include' });
                    if (respAlt.ok) {
                        const bufAlt = await respAlt.arrayBuffer();
                        const headAlt = new TextDecoder().decode(bufAlt.slice(0, 300)).trim();
                        if (!headAlt.startsWith('{') && !headAlt.startsWith('[')) {
                            const oneAlt = await window.VnEduExcelReader.parseLbgArrayBuffer(bufAlt, schoolWeeks);
                            if (oneAlt.vneduRows && oneAlt.vneduRows.length > 0) {
                                one = oneAlt;
                                gvId = gvIdFromClasses;
                                totalBytes = bufAlt.byteLength;
                            }
                        }
                    }
                }
                lastFormat = one.format || lastFormat;
                totalRawRows += (one.totalLbgRows || 0);
                if (rawPreview.length === 0 && Array.isArray(one.rawPreview)) {
                    rawPreview = one.rawPreview;
                }
                if (Array.isArray(one.lessons)) {
                    const seenKeys = new Set(allLessons.map(l => `${l.weekKey || ''}|${l.thuNum || ''}|${l.buoi || ''}|${l.tietTkb || ''}|${l.lop || ''}|${l.mon || ''}|${l.ppctRaw || ''}|${l.tenBai || ''}`));
                    for (const l of one.lessons) {
                        const lk = `${l.weekKey || ''}|${l.thuNum || ''}|${l.buoi || ''}|${l.tietTkb || ''}|${l.lop || ''}|${l.mon || ''}|${l.ppctRaw || ''}|${l.tenBai || ''}`;
                        if (!seenKeys.has(lk)) {
                            seenKeys.add(lk);
                            allLessons.push(l);
                        }
                    }
                }
                if (one.toChuyenMon && !detectedToChuyenMon) detectedToChuyenMon = one.toChuyenMon;
                (one.vneduRows || []).forEach(r => {
                    const key = `${r.mon.toLowerCase()}||${(r.phanMon || '').toLowerCase()}||${r.khoi}`;
                    if (!mergedMap.has(key)) {
                        mergedMap.set(key, {
                            mon: r.mon,
                            phanMon: r.phanMon || '',
                            khoi: r.khoi || '',
                            classes: new Set((r.lopDay || '').split(',').map(s => s.trim()).filter(Boolean)),
                            soTiet: parseInt(r.soTiet, 10) || 1
                        });
                    } else {
                        const prev = mergedMap.get(key);
                        (r.lopDay || '').split(',').map(s => s.trim()).filter(Boolean).forEach(c => prev.classes.add(c));
                        prev.soTiet = Math.max(prev.soTiet, parseInt(r.soTiet, 10) || 1);
                    }
                });
            }

            const parsed = {
                toChuyenMon: detectedToChuyenMon,
                vneduRows: Array.from(mergedMap.values()).map(x => ({
                    mon: x.mon,
                    phanMon: x.phanMon,
                    khoi: x.khoi,
                    lopDay: Array.from(x.classes).sort((a, b) => a.localeCompare(b, undefined, { numeric: true })).join(','),
                    soTiet: String(x.soTiet)
                })).sort((a, b) => (parseInt(a.khoi, 10) || 99) - (parseInt(b.khoi, 10) || 99) || a.mon.localeCompare(b.mon, 'vi'))
            };

            const nowStr = new Date().toLocaleTimeString('vi-VN', { hour12: false });

            if (!parsed.vneduRows || parsed.vneduRows.length === 0) {
                const detail = jsonNotice
                    ? `API trả về JSON: ${jsonNotice}`
                    : `Đọc ${totalRawRows} dòng (${lastFormat || 'rỗng'}, ${totalBytes}B, HTTP ${lastStatus}) nhưng chưa thấy cột Môn/Lớp.`;
                saveMeta({
                    status: 'empty',
                    hocKy: String(hocKy),
                    gvId,
                    year,
                    httpStatus: lastStatus,
                    bytes: totalBytes,
                    format: lastFormat,
                    totalRawRows,
                    assignmentCount: 0,
                    assignments: [],
                    rawPreview,
                    message: detail,
                    updatedAt: nowStr
                });
                throw new Error(detail);
            }

            let addedCount = 0;
            let modeUsed = 'overwrite';
            if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                const cur = await new Promise(resolve => safeStorageGet(['vneduConfig', 'vneduRows', 'khdhMinWeeks', 'sdbSchoolData', 'sdbSignedData'], resolve));
                const nextConfig = { ...(cur.vneduConfig || {}) };
                if (parsed.toChuyenMon && !nextConfig.toChuyenMon) {
                    nextConfig.toChuyenMon = parsed.toChuyenMon;
                }

                let finalRows = parsed.vneduRows;
                const existingRows = Array.isArray(cur.vneduRows) ? cur.vneduRows.filter(r => (r.mon || '').trim() || (r.lopDay || '').trim()) : [];
                if (!forceOverwrite && existingRows.length > 0) {
                    // Chế độ tự động: giữ các dòng đã có và tự bổ sung các môn/khối mới từ LBG
                    modeUsed = 'merge';
                    const existingKeys = new Set(existingRows.map(r => `${(r.mon || '').trim().toLowerCase()}||${(r.phanMon || '').trim().toLowerCase()}||${(r.khoi || '').trim()}`));
                    finalRows = [...existingRows];
                    for (const r of parsed.vneduRows) {
                        const k = `${(r.mon || '').trim().toLowerCase()}||${(r.phanMon || '').trim().toLowerCase()}||${(r.khoi || '').trim()}`;
                        if (!existingKeys.has(k)) {
                            finalRows.push(r);
                            existingKeys.add(k);
                            addedCount++;
                        }
                    }
                } else {
                    addedCount = parsed.vneduRows.length;
                }

                const schoolRefForLbg = Array.isArray(cur.sdbSchoolData?.lessons) ? cur.sdbSchoolData.lessons : null;
                const signedRefForLbg = Array.isArray(cur.sdbSignedData?.lessons) ? cur.sdbSignedData.lessons : null;
                const khdhAnalysis = (window.VnEduExcelReader && typeof window.VnEduExcelReader.analyzeLbgLessons === 'function')
                    ? window.VnEduExcelReader.analyzeLbgLessons(allLessons, normalizedHocKy, Math.max(1, parseInt(cur.khdhMinWeeks, 10) || 2), schoolRefForLbg, signedRefForLbg)
                    : { analyzed: [], skipped: [], totalIssues: 0, totalLessons: allLessons.length, lessonIssuesMap: {} };

                await new Promise(resolve => safeStorageSet({
                    lbgKhdhData: {
                        hocKy: normalizedHocKy,
                        updatedAt: nowStr,
                        format: lastFormat,
                        totalRawRows,
                        lessons: allLessons,
                        analysis: khdhAnalysis
                    },
                    vneduRows: finalRows,
                    vneduConfig: nextConfig,
                    lbgSyncMeta: {
                        status: 'ok',
                        hocKy: normalizedHocKy,
                        gvId,
                        year,
                        httpStatus: lastStatus,
                        bytes: totalBytes,
                        format: lastFormat,
                        totalRawRows,
                        assignmentCount: parsed.vneduRows.length,
                        addedCount,
                        modeUsed,
                        assignments: parsed.vneduRows,
                        rawPreview,
                        message: `Đã tải LBG ${hkLabel} (${lastFormat}, ${totalRawRows} dòng gốc → ${parsed.vneduRows.length} dòng phân công)`,
                        updatedAt: nowStr
                    }
                }, resolve));
            }
            console.log(`✅ [VnEdu Tools - DNT] LBG ${hkLabel}: ${totalRawRows} dòng gốc -> ${parsed.vneduRows.length} phân công (mode=${modeUsed}, +${addedCount})`);
            return { ok: true, count: parsed.vneduRows.length, lessonCount: allLessons.length, totalRawRows, format: lastFormat, hocKy: normalizedHocKy, toChuyenMon: parsed.toChuyenMon };
        } catch (err) {
            if (!isExtContextAlive() || /Extension context invalidated/i.test(String(err?.message || ''))) return { ok: false, error: 'Tiện ích vừa được tải lại — hãy F5 trang vnEdu.' };
            console.warn('⚠️ [VnEdu Tools - DNT] Lỗi đồng bộ LBG -> Giáo án:', err);
            return { ok: false, error: err.message || 'Không tải được Lịch báo giảng' };
        } finally {
            isFetchingLbgUpGa = false;
        }
    }

    let isFetchingSdbSigned = false;
    let activeSdbFetchPromise = null;
    let sdbAbortController = null;
    let hasAutoFetchedSdbThisLoad = false;

    async function fetchCurrentWeekFromVnEdu(origin, token, year, schoolWeeks = [], lbgLessons = []) {
        // Tính ngày hôm nay theo giờ Việt Nam (UTC+7) để tránh lệch sáng Thứ 2 hoặc Chủ nhật
        const vnNow = new Date(Date.now() + 7 * 3600000);
        const todayUtcMs = Date.UTC(vnNow.getUTCFullYear(), vnNow.getUTCMonth(), vnNow.getUTCDate());
        const parseDateUtc = (raw) => {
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
        };

        // 1. Ưu tiên tìm tuần chứa ngày hôm nay (cả Chủ nhật) trong danh sách schoolWeeks chính thức
        const swList = Array.isArray(schoolWeeks) ? schoolWeeks : (Array.isArray(schoolWeeks?.weeks) ? schoolWeeks.weeks : []);
        if (swList.length > 0) {
            const normSw = swList
                .map(w => {
                    const t = parseInt(String(w?.tuan || w?.week || w?.id || '').replace(/\D/g, ''), 10);
                    const sMs = typeof w?.startMs === 'number' ? w.startMs : parseDateUtc(w?.tuNgay || w?.tu_ngay);
                    const rawEnd = typeof w?.endMs === 'number' ? w.endMs : parseDateUtc(w?.denNgay || w?.den_ngay);
                    if (!t || t < 1 || t > 40 || isNaN(sMs)) return null;
                    const eMs = isNaN(rawEnd) ? (sMs + 6 * 86400000) : Math.max(rawEnd, sMs + 6 * 86400000);
                    return { tuan: t, startMs: sMs, endMs: eMs };
                })
                .filter(Boolean)
                .sort((a, b) => a.startMs - b.startMs);

            const cur = normSw.find(w => todayUtcMs >= w.startMs && todayUtcMs <= w.endMs);
            if (cur) return cur.tuan;

            // Nếu đang rơi vào ngày nghỉ giữa 2 tuần, lấy tuần gần nhất đã bắt đầu (không nhảy tới tuần cuối năm)
            const started = normSw.filter(w => w.startMs <= todayUtcMs);
            if (started.length > 0) return started[started.length - 1].tuan;
        }

        // 2. Dự phòng theo ngày học thực tế trong LBG
        if (Array.isArray(lbgLessons) && lbgLessons.length > 0) {
            const byW = new Map();
            for (const l of lbgLessons) {
                const wk = parseInt(String(l.weekKey || l.tuan || '').replace(/\D/g, ''), 10);
                const dMs = parseDateUtc(l.ngayFull || l.ngay);
                if (!wk || wk < 1 || wk > 40 || isNaN(dMs)) continue;
                const d = new Date(dMs);
                const dow = d.getUTCDay();
                const mon = dMs + (dow === 0 ? -6 : 1 - dow) * 86400000;
                const sun = mon + 6 * 86400000;
                if (!byW.has(wk)) byW.set(wk, { tuan: wk, startMs: mon, endMs: sun });
            }
            const lbgWeeks = Array.from(byW.values()).sort((a, b) => a.startMs - b.startMs);
            const curLbg = lbgWeeks.find(w => todayUtcMs >= w.startMs && todayUtcMs <= w.endMs);
            if (curLbg) return curLbg.tuan;
            const startedLbg = lbgWeeks.filter(w => w.startMs <= todayUtcMs);
            if (startedLbg.length > 0) return startedLbg[startedLbg.length - 1].tuan;
        }

        // 3. Gọi API getTuanHienTai
        try {
            const qs = new URLSearchParams({
                call: 'edu.phan_phoi_chuong_trinh_tuan.getTuanHienTai',
                app_nam_hoc: year,
                my_token: token
            }).toString();
            const r = await fetch(`${origin}/v5/?${qs}`, { credentials: 'include' });
            if (r.ok) {
                const txt = await r.text();
                const m = txt.match(/"(?:tuan_hien_tai|tuan_hoc|tuan_thu|so_tuan|tuan)"\s*:\s*"?(\d{1,2})"?/i)
                    || txt.match(/^\s*"?(\d{1,2})"?\s*$/);
                if (m) {
                    const n = parseInt(m[1], 10);
                    if (n >= 1 && n <= 40) return n;
                }
            }
        } catch (_) {}

        // 4. Dự phòng cuối cùng: tuần lớn nhất đã có trong LBG
        let maxLbgWk = 0;
        (lbgLessons || []).forEach(l => {
            const wk = parseInt(String(l.weekKey || '').replace(/\D/g, ''), 10);
            if (wk > maxLbgWk && wk <= 40) maxLbgWk = wk;
        });
        return maxLbgWk >= 1 ? maxLbgWk : 1;
    }


    // ==================== TẢI THƯ MỤC KÝ SỐ & KẾT CHUYỂN LỊCH BÁO GIẢNG (API) ====================
    async function fetchKySoFoldersFromVnEdu(nodeId = '0') {
        const st = await new Promise(r => safeStorageGet(['loginInfo'], r));
        const info = { ...(st.loginInfo || {}), ...(latestLoginInfoFromPage || {}) };
        const token = info?.myToken || '';
        const uid = info?.myUserId || '';
        const year = String(info?.namHoc || new Date().getFullYear()).trim();
        if (!token || !uid) return { ok: false, error: 'Chưa có token đăng nhập vnEdu. Hãy F5 trang vnEdu.' };

        const origin = (window.location && window.location.origin && window.location.origin !== 'null')
            ? window.location.origin
            : 'https://vnedu.vn';

        const extractNodes = (data) => {
            if (!data) return [];
            if (Array.isArray(data)) return data;
            if (Array.isArray(data.data)) return data.data;
            if (Array.isArray(data.children)) return data.children;
            if (Array.isArray(data.aRoot)) return data.aRoot;
            if (Array.isArray(data.root)) return data.root;
            if (data.data && Array.isArray(data.data.children)) return data.data.children;
            return [];
        };

        const mapNode = (n) => {
            const id = String(n.id ?? n.folder_id ?? n.thumuc_id ?? '').trim();
            const name = String(n.text ?? n.ten ?? n.name ?? n.title ?? '').replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim();
            const parentId = String(n.parent_id ?? n.parentId ?? n.pid ?? '').trim();
            const rawChildren = Array.isArray(n.children) ? n.children : null;
            const children = rawChildren ? rawChildren.filter(c => c && typeof c === 'object').map(mapNode).filter(c => c.id && c.name) : null;
            const leaf = n.leaf === true || n.leaf === 'true' || n.is_leaf === 1 || (children !== null && children.length === 0);
            return { id, name, parentId, leaf, children };
        };

        try {
            const qs = new URLSearchParams({
                call: 'app.kyso.serv.thumuc.getList3',
                _dc: String(Date.now()),
                my_user_id: String(uid),
                app_nam_hoc: year,
                my_token: token,
                node: String(nodeId || '0'),
                itype: '2'
            });
            const resp = await fetch(`${origin}/v5/?${qs.toString()}`, {
                method: 'GET',
                credentials: 'include',
                headers: { 'X-Requested-With': 'XMLHttpRequest' }
            });
            if (!resp.ok) return { ok: false, error: `Lỗi HTTP ${resp.status} khi tải thư mục.` };
            const txt = await resp.text();
            let rawList = [];
            try {
                rawList = extractNodes(JSON.parse(txt));
            } catch (_) {
                return { ok: false, error: 'Phản hồi thư mục ký số không hợp lệ.' };
            }
            const nodes = rawList
                .filter(n => n && typeof n === 'object')
                .map(mapNode)
                .filter(n => n.id && n.name);

            return { ok: true, nodeId: String(nodeId || '0'), nodes };
        } catch (err) {
            return { ok: false, error: err?.message || 'Lỗi tải cây thư mục ký số.' };
        }
    }


    // ==================== TÌM GIÁO VIÊN DẠY THAY (LBG TOÀN TRƯỜNG / THEO TỔ) ====================
    const dayThayExcelCache = new Map(); // key: `${year}_${gvId}_${hk}` -> parsed lessons array

    // ==================== TỰ ĐỘNG CÂN ĐỐI TỐC ĐỘ TẢI THEO TỐC ĐỘ WI-FI / MẠNG ====================
    function getAdaptiveNetworkProfile({ cap = 12, background = false } = {}) {
        const conn = (typeof navigator !== 'undefined')
            ? (navigator.connection || navigator.mozConnection || navigator.webkitConnection || null)
            : null;
        const downlink = Number(conn?.downlink) || 0; // Mbps
        const rtt = Number(conn?.rtt) || 0; // ms
        const eff = String(conn?.effectiveType || '').toLowerCase();
        const saveData = conn?.saveData === true;

        let initial = background ? 2 : 6;
        let maxW = background ? 3 : Math.min(cap, 10);
        let minW = 1;
        let label = 'Wi-Fi trung bình';

        if (saveData || eff === 'slow-2g' || eff === '2g' || (downlink > 0 && downlink < 1.5) || rtt > 450) {
            initial = background ? 1 : 2;
            maxW = background ? 2 : Math.min(cap, 3);
            label = 'Mạng chậm';
        } else if (eff === '3g' || (downlink > 0 && downlink < 5) || rtt > 220) {
            initial = background ? 2 : 4;
            maxW = background ? 2 : Math.min(cap, 6);
            label = 'Mạng vừa';
        } else if (downlink >= 10 && (rtt === 0 || rtt <= 100)) {
            initial = background ? 3 : Math.min(cap, 8);
            maxW = background ? 4 : Math.min(cap, 12);
            label = 'Wi-Fi nhanh';
        } else if (downlink >= 5) {
            initial = background ? 2 : Math.min(cap, 6);
            maxW = background ? 3 : Math.min(cap, 10);
            label = 'Wi-Fi ổn định';
        }

        initial = Math.max(minW, Math.min(maxW, initial));
        return { initial, min: minW, max: Math.max(minW, maxW), label };
    }

    async function runWithConcurrency(items, maxWorkers, workerFn) {
        const list = Array.isArray(items) ? items : [];
        if (list.length === 0) return [];
        const results = new Array(list.length);
        let nextIdx = 0;
        const prof = getAdaptiveNetworkProfile({ cap: Math.max(2, maxWorkers || 12), background: false });
        const workerCount = Math.min(prof.initial, list.length);
        const workers = Array.from({ length: workerCount }, async () => {
            while (nextIdx < list.length) {
                const cur = nextIdx++;
                results[cur] = await workerFn(list[cur], cur);
            }
        });
        await Promise.all(workers);
        return results;
    }

    function parseThuFromText(txt) {
        const s = normVnStr(txt || '');
        if (!s) return 0;
        const mNum = s.match(/(?:thu|t)\s*([2-8])/i);
        if (mNum) return parseInt(mNum[1], 10);
        if (/\b(?:chu\s*nhat|cn)\b/i.test(s)) return 8;
        if (/\bthu\s*hai\b/i.test(s)) return 2;
        if (/\bthu\s*ba\b/i.test(s)) return 3;
        if (/\bthu\s*tu\b/i.test(s)) return 4;
        if (/\bthu\s*nam\b/i.test(s)) return 5;
        if (/\bthu\s*sau\b/i.test(s)) return 6;
        if (/\bthu\s*bay\b/i.test(s)) return 7;
        const mDate = String(txt || '').match(/(\d{1,2})[\/\-](\d{1,2})[\/\-](\d{4})/);
        if (mDate) {
            const d = new Date(parseInt(mDate[3], 10), parseInt(mDate[2], 10) - 1, parseInt(mDate[1], 10));
            if (!isNaN(d.getTime())) {
                const dow = d.getDay();
                return dow === 0 ? 8 : dow + 1;
            }
        }
        return 0;
    }

    function extractCellTextWithInputs(cell) {
        if (!cell) return '';
        const parts = [];
        const clone = cell.cloneNode(true);
        clone.querySelectorAll('script, style').forEach(el => el.remove());
        clone.querySelectorAll('input, textarea, select').forEach(inp => {
            let val = '';
            if (inp.tagName === 'SELECT') {
                const opt = inp.options && inp.selectedIndex >= 0 ? inp.options[inp.selectedIndex] : null;
                val = opt ? (opt.textContent || opt.value || '') : (inp.value || '');
            } else if (inp.type !== 'hidden' && inp.type !== 'checkbox' && inp.type !== 'radio') {
                val = inp.value || inp.getAttribute('value') || inp.textContent || '';
            }
            const span = document.createElement('span');
            span.textContent = val ? ` ${val} ` : '';
            inp.replaceWith(span);
        });
        const txt = (clone.textContent || '').replace(/\u00a0/g, ' ').replace(/\s+/g, ' ').trim();
        if (txt) parts.push(txt);
        return parts.join(' ').trim();
    }

    function expandHtmlTableToMatrix(tableEl) {
        const rows = Array.from(tableEl.querySelectorAll('tr'));
        const grid = [];
        for (let r = 0; r < rows.length; r++) {
            if (!grid[r]) grid[r] = [];
            const cells = Array.from(rows[r].children).filter(el => el.tagName === 'TD' || el.tagName === 'TH');
            let cIdx = 0;
            for (const cell of cells) {
                while (grid[r][cIdx] !== undefined) cIdx++;
                const rs = Math.max(1, parseInt(cell.getAttribute('rowspan') || '1', 10) || 1);
                const cs = Math.max(1, parseInt(cell.getAttribute('colspan') || '1', 10) || 1);
                const rawTxt = extractCellTextWithInputs(cell);
                for (let dr = 0; dr < rs; dr++) {
                    if (!grid[r + dr]) grid[r + dr] = [];
                    for (let dc = 0; dc < cs; dc++) {
                        grid[r + dr][cIdx + dc] = rawTxt;
                    }
                }
                cIdx += cs;
            }
        }
        return grid;
    }

    function parseLbgWeekHtml(html) {
        const lessons = [];
        const busySlots = new Set();
        const subjectsSet = new Set();
        const dayCountMap = {};

        try {
            const doc = new DOMParser().parseFromString(String(html || ''), 'text/html');
            doc.querySelectorAll('script, style').forEach(el => el.remove());
            const tables = Array.from(doc.querySelectorAll('table'));
            if (tables.length === 0) return { lessons, busySlots, subjects: [], dayCountMap };

            let bestTable = null;
            let bestScore = -1;
            for (const tbl of tables) {
                const txt = normVnStr(tbl.textContent || '');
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
            if (!bestTable || bestScore < 4) return { lessons, busySlots, subjects: [], dayCountMap };

            const grid = expandHtmlTableToMatrix(bestTable);
            if (grid.length < 2) return { lessons, busySlots, subjects: [], dayCountMap };

            let headerRowIdx = -1;
            let colThu = -1, colNgay = -1, colBuoi = -1, colTiet = -1, colLop = -1, colMon = -1, colPpct = -1, colTenBai = -1;
            for (let r = 0; r < Math.min(6, grid.length); r++) {
                const row = grid[r] || [];
                let foundThu = -1, foundNgay = -1, foundBuoi = -1, foundTiet = -1, foundLop = -1, foundMon = -1, foundPpct = -1, foundTenBai = -1;
                for (let c = 0; c < row.length; c++) {
                    const h = normVnStr(row[c] || '');
                    if (!h) continue;
                    if (foundThu < 0 && /(^|\b)thu(\b|\/|\s*ngay)/.test(h)) foundThu = c;
                    if (foundNgay < 0 && /\bngay\b/.test(h) && !/thu/.test(h)) foundNgay = c;
                    if (foundBuoi < 0 && /\bbuoi\b/.test(h)) foundBuoi = c;
                    if (foundTiet < 0 && /\btiet\b/.test(h) && !/ppct|ct|tuan|tong/.test(h)) foundTiet = c;
                    if (foundLop < 0 && /\blop\b/.test(h)) foundLop = c;
                    if (foundMon < 0 && /\bmon\b/.test(h)) foundMon = c;
                    if (foundPpct < 0 && /ppct|tiet\s*ct/.test(h)) foundPpct = c;
                    if (foundTenBai < 0 && /ten\s*bai|noi\s*dung|bai\s*day/.test(h)) foundTenBai = c;
                }
                if (foundTiet >= 0 && (foundLop >= 0 || foundMon >= 0 || foundThu >= 0)) {
                    headerRowIdx = r;
                    colThu = foundThu;
                    colNgay = foundNgay;
                    colBuoi = foundBuoi;
                    colTiet = foundTiet;
                    colLop = foundLop;
                    colMon = foundMon;
                    colPpct = foundPpct;
                    colTenBai = foundTenBai;
                    break;
                }
            }
            if (headerRowIdx < 0) return { lessons, busySlots, subjects: [], dayCountMap };

            const cleanVal = (v) => {
                const s = String(v || '').replace(/\u00a0/g, ' ').replace(/\s+/g, ' ').trim();
                if (!s || /^[\-–—._]+$/.test(s)) return '';
                return s;
            };

            let lastThuNum = 0;
            let lastNgay = '';
            let lastBuoi = 'Sáng';

            for (let r = headerRowIdx + 1; r < grid.length; r++) {
                const row = grid[r] || [];
                const rowJoined = normVnStr(row.join(' '));
                if (/duyet\s*cua\s*(bgh|tcm)|tong\s*so\s*tiet|ky\s*ten/.test(rowJoined)) continue;

                // Nếu cả hàng chỉ là banner ngày/thứ (row header)
                const uniqRowVals = Array.from(new Set(row.map(cleanVal).filter(Boolean)));
                if (uniqRowVals.length === 1) {
                    const bannerThu = parseThuFromText(uniqRowVals[0]);
                    if (bannerThu >= 2 && bannerThu <= 8) {
                        lastThuNum = bannerThu;
                        const mD = uniqRowVals[0].match(/\d{1,2}[\/\-]\d{1,2}(?:[\/\-]\d{2,4})?/);
                        if (mD) lastNgay = mD[0];
                        continue;
                    }
                }

                const thuCell = colThu >= 0 ? cleanVal(row[colThu]) : '';
                const ngayCell = colNgay >= 0 ? cleanVal(row[colNgay]) : '';
                const buoiCell = colBuoi >= 0 ? cleanVal(row[colBuoi]) : '';
                const tietCell = colTiet >= 0 ? cleanVal(row[colTiet]) : '';
                const lop = colLop >= 0 ? cleanVal(row[colLop]) : '';
                const mon = colMon >= 0 ? cleanVal(row[colMon]) : '';
                const ppct = colPpct >= 0 ? cleanVal(row[colPpct]) : '';
                const tenBai = colTenBai >= 0 ? cleanVal(row[colTenBai]) : '';

                let thuNum = parseThuFromText(thuCell);
                if (!thuNum && ngayCell) thuNum = parseThuFromText(ngayCell);
                if (thuNum >= 2 && thuNum <= 8) lastThuNum = thuNum;
                else thuNum = lastThuNum;

                let ngay = '';
                const mDate1 = (ngayCell || thuCell).match(/\d{1,2}[\/\-]\d{1,2}(?:[\/\-]\d{2,4})?/);
                if (mDate1) {
                    ngay = mDate1[0];
                    lastNgay = ngay;
                } else {
                    ngay = lastNgay;
                }

                let buoi = lastBuoi;
                const bNorm = normVnStr(buoiCell || tietCell);
                if (bNorm.includes('chieu') || bNorm === 'c' || /^c\s*\d/.test(bNorm)) buoi = 'Chiều';
                else if (bNorm.includes('sang') || bNorm === 's' || /^s\s*\d/.test(bNorm)) buoi = 'Sáng';
                lastBuoi = buoi;

                const mTiet = tietCell.match(/\d+/);
                if (!mTiet) continue;
                let tiet = parseInt(mTiet[0], 10);
                if (!tiet || tiet < 1 || tiet > 12) continue;
                if (colBuoi < 0 && tiet >= 6 && tiet <= 10) {
                    buoi = 'Chiều';
                    tiet = tiet - 5;
                }
                if (!thuNum || thuNum < 2 || thuNum > 8) continue;

                // KHÔNG bỏ qua tiết nghỉ / chào cờ / SHL: hễ có Lớp, Môn hoặc Tên bài là tính có tiết
                const hasAnyLessonContent = Boolean(lop || mon || tenBai);
                if (!hasAnyLessonContent) continue;

                const buoiKey = buoi === 'Chiều' ? 'chieu' : 'sang';
                const slotKey = `${thuNum}_${buoiKey}_${tiet}`;
                busySlots.add(slotKey);
                dayCountMap[thuNum] = (dayCountMap[thuNum] || 0) + 1;
                if (mon) subjectsSet.add(mon);

                lessons.push({
                    thuNum,
                    thuLabel: thuNum === 8 ? 'CN' : `Thứ ${thuNum}`,
                    ngay,
                    buoi,
                    buoiKey,
                    tiet,
                    slotKey,
                    lop,
                    mon,
                    ppct,
                    tenBai
                });
            }
        } catch (err) {
            console.warn('⚠️ [VnEdu Tools - DNT] Lỗi parseLbgWeekHtml:', err);
        }

        return {
            lessons,
            busySlots,
            subjects: Array.from(subjectsSet),
            dayCountMap
        };
    }

    function buildWeekLbgFromExcelLessons(excelLessons, tuanHoc, schoolWeeks) {
        const lessons = [];
        const busySlots = new Set();
        const subjectsSet = new Set();
        const dayCountMap = {};

        // Tìm khoảng ngày của tuần tuanHoc nếu có trong schoolWeeks
        let wkStartMs = NaN, wkEndMs = NaN;
        if (Array.isArray(schoolWeeks)) {
            const matchedW = schoolWeeks.find(w => Number(w?.tuan || w?.week || w?.id) === Number(tuanHoc));
            if (matchedW) {
                if (typeof matchedW.startMs === 'number') wkStartMs = matchedW.startMs;
                if (typeof matchedW.endMs === 'number') wkEndMs = matchedW.endMs;
            }
        }

        const parseDateMs = (dStr) => {
            const m = String(dStr || '').match(/(\d{1,2})[\/\-](\d{1,2})[\/\-](\d{2,4})/);
            if (!m) return NaN;
            const y = m[3].length === 2 ? 2000 + parseInt(m[3], 10) : parseInt(m[3], 10);
            return Date.UTC(y, parseInt(m[2], 10) - 1, parseInt(m[1], 10));
        };

        for (const it of (excelLessons || [])) {
            // Kiểm tra có thuộc tuần tuanHoc không
            const wkNumFromKey = parseInt(String(it.weekKey || '').replace(/\D/g, ''), 10) || 0;
            const wkNumFromLabel = parseInt(String(it.weekLabel || '').replace(/\D/g, ''), 10) || 0;
            let isTargetWeek = (wkNumFromKey === Number(tuanHoc)) || (wkNumFromLabel === Number(tuanHoc));
            if (!isTargetWeek && !isNaN(wkStartMs) && !isNaN(wkEndMs)) {
                const dMs = parseDateMs(it.ngayFull || it.ngay);
                if (!isNaN(dMs) && dMs >= wkStartMs && dMs <= wkEndMs) isTargetWeek = true;
            }
            if (!isTargetWeek) continue;

            let thuNum = Number(it.thuNum) || parseThuFromText(it.thu || it.ngayFull || it.ngay);
            if (!thuNum || thuNum < 2 || thuNum > 8) continue;

            const tietStr = String(it.tietTkb || '').trim();
            const mTiet = tietStr.match(/\d+/);
            if (!mTiet) continue;
            let tiet = parseInt(mTiet[0], 10);
            if (!tiet || tiet < 1 || tiet > 12) continue;

            let buoi = 'Sáng';
            if (String(it.buoi) === '2' || /chieu|^c\s*\d/i.test(normVnStr(tietStr))) {
                buoi = 'Chiều';
            } else if (tiet >= 6 && tiet <= 10 && String(it.buoi) !== '1') {
                buoi = 'Chiều';
                tiet = tiet - 5;
            }

            const lop = String(it.lop || '').trim();
            const mon = (it.mon && it.phanMon && !normVnStr(it.mon).includes(normVnStr(it.phanMon))) ? `${String(it.mon).trim()} (${String(it.phanMon).trim()})` : String(it.mon || it.phanMon || '').trim();
            const tenBai = String(it.tenBai || '').trim();
            const ghiChu = String(it.ghiChu || '').trim();
            const displayBai = tenBai || ghiChu;
            if (!lop && !mon && !displayBai) continue;

            const buoiKey = buoi === 'Chiều' ? 'chieu' : 'sang';
            const slotKey = `${thuNum}_${buoiKey}_${tiet}`;
            busySlots.add(slotKey);
            dayCountMap[thuNum] = (dayCountMap[thuNum] || 0) + 1;
            if (mon) subjectsSet.add(mon);

            lessons.push({
                thuNum,
                thuLabel: thuNum === 8 ? 'CN' : `Thứ ${thuNum}`,
                ngay: String(it.ngayFull || it.ngay || '').trim(),
                buoi,
                buoiKey,
                tiet,
                slotKey,
                lop,
                mon,
                ppct: String(it.ppctRaw || '').trim(),
                tenBai: displayBai
            });
        }

        return {
            lessons,
            busySlots,
            subjects: Array.from(subjectsSet),
            dayCountMap
        };
    }

    async function fetchTeacherLbgViaExcel(origin, token, year, gvId, tuanHoc, schoolWeeks) {
        if (!window.VnEduExcelReader || typeof window.VnEduExcelReader.parseLbgArrayBuffer !== 'function') {
            return { ok: false, lessons: [], busySlots: new Set(), subjects: [], dayCountMap: {} };
        }
        const primaryHk = Number(tuanHoc) <= 18 ? '1' : '2';
        const hkOrder = [primaryHk, primaryHk === '1' ? '2' : '1'];

        for (const hk of hkOrder) {
            const cacheKey = `${year}_${gvId}_${hk}`;
            let cachedEntry = dayThayExcelCache.get(cacheKey);
            if (!cachedEntry) {
                const qs = new URLSearchParams({
                    call: 'edu.lich_bao_giang.exportLbgGvByHocKy',
                    nam_hoc: year,
                    giao_vien_id: String(gvId),
                    hoc_ky: hk,
                    my_token: token,
                    app_nam_hoc: year
                }).toString();
                try {
                    const resp = await fetch(`${origin}/v5/?${qs}`, { credentials: 'include' });
                    if (!resp.ok) continue;
                    const buf = await resp.arrayBuffer();
                    if (!buf || buf.byteLength < 64) continue;
                    const headText = new TextDecoder().decode(buf.slice(0, 200)).trim();
                    if (headText.startsWith('{') || headText.startsWith('[')) continue;
                    const parsed = await window.VnEduExcelReader.parseLbgArrayBuffer(buf, schoolWeeks, { includeRestLessons: true });
                    cachedEntry = {
                        lessons: Array.isArray(parsed?.lessons) ? parsed.lessons : [],
                        toChuyenMon: String(parsed?.toChuyenMon || '').replace(/\s+/g, ' ').trim()
                    };
                    dayThayExcelCache.set(cacheKey, cachedEntry);
                } catch (_) {
                    continue;
                }
            }
            const allLessons = Array.isArray(cachedEntry?.lessons) ? cachedEntry.lessons : [];
            const toChuyenMon = cachedEntry?.toChuyenMon || '';
            if (allLessons.length > 0 || toChuyenMon) {
                const wkData = buildWeekLbgFromExcelLessons(allLessons, tuanHoc, schoolWeeks);
                if (wkData.lessons.length > 0 || hk === hkOrder[0]) {
                    return { ok: true, ...wkData, toChuyenMon, source: 'excel' };
                }
            }
        }
        return { ok: true, lessons: [], busySlots: new Set(), subjects: [], dayCountMap: {}, toChuyenMon: '', source: 'excel' };
    }

    async function fetchSingleTeacherLbgHtml(origin, token, uid, year, capHoc, gvId, tuanHoc) {
        const url = `${origin}/v5/?load=edu.lich_bao_giang.lich_bao_giang&app_nam_hoc=${year}&my_token=${encodeURIComponent(token)}`;
        const body = new URLSearchParams({
            my_token: token,
            my_user_id: String(uid),
            app_nam_hoc: year,
            winId: '1',
            namHoc: year,
            capHoc: String(capHoc || '2'),
            giaoVienId: String(gvId),
            tuanHoc: String(tuanHoc),
            iNgayTacDung: '',
            diemTruongKHDH: '0',
            isEdit: '0'
        });
        const resp = await fetch(url, {
            method: 'POST',
            credentials: 'include',
            headers: {
                'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                'X-Requested-With': 'XMLHttpRequest'
            },
            body: body.toString()
        });
        if (!resp.ok) return { ok: false, html: '' };
        const html = await resp.text();
        return { ok: true, html };
    }

    async function fetchTeacherWeekLbgSmart(origin, token, uid, year, capHoc, gv, tuanHoc, schoolWeeks, preferExcel = false) {
        const tryIds = [String(gv.id || '').trim()];
        if (gv.altId && String(gv.altId).trim() && String(gv.altId).trim() !== tryIds[0]) {
            tryIds.push(String(gv.altId).trim());
        }

        if (preferExcel) {
            for (const tid of tryIds) {
                const exRes = await fetchTeacherLbgViaExcel(origin, token, year, tid, tuanHoc, schoolWeeks);
                if (exRes.ok && exRes.lessons.length > 0) return exRes;
            }
            return { ok: true, lessons: [], busySlots: new Set(), subjects: [], dayCountMap: {}, source: 'excel' };
        }

        // Thử HTML trước
        for (const tid of tryIds) {
            const htmlRes = await fetchSingleTeacherLbgHtml(origin, token, uid, year, capHoc, tid, tuanHoc);
            if (htmlRes.ok) {
                const parsed = parseLbgWeekHtml(htmlRes.html);
                if (parsed.lessons.length > 0) {
                    return { ok: true, ...parsed, source: 'html' };
                }
            }
        }

        // Fallback tự động sang Excel (exportLbgGvByHocKy)
        for (const tid of tryIds) {
            const exRes = await fetchTeacherLbgViaExcel(origin, token, year, tid, tuanHoc, schoolWeeks);
            if (exRes.ok && exRes.lessons.length > 0) return exRes;
        }
        return { ok: true, lessons: [], busySlots: new Set(), subjects: [], dayCountMap: {}, source: 'none' };
    }

    async function fetchDayThayInitFromVnEdu(options = {}) {
        try {
            window.postMessage({ type: 'VNEDU_REFRESH_LOGIN_INFO' }, '*');
            await new Promise(r => setTimeout(r, 350));
        } catch (_) {}
        const st = await new Promise(resolve => safeStorageGet(['loginInfo', 'schoolClassesInfo', 'lbgKhdhData', 'dayThayMeta'], resolve));
        const info = { ...(st.loginInfo || {}), ...(latestLoginInfoFromPage || {}) };
        const token = info?.myToken || '';
        const uid = info?.myUserId || '';
        const year = String(info?.namHoc || new Date().getFullYear()).trim();
        if (!token || !uid) {
            return { ok: false, error: 'Chưa có thông tin đăng nhập vnEdu. Hãy mở trang vnEdu và F5 lại.' };
        }

        const origin = (window.location && window.location.origin && window.location.origin !== 'null')
            ? window.location.origin
            : 'https://vnedu.vn';

        const allCls = st.schoolClassesInfo?.classes || [];
        const firstKhoi = parseInt(String(allCls[0]?.khoi || '6'), 10) || 6;
        let capHoc = firstKhoi >= 10 ? '3' : (firstKhoi <= 5 ? '1' : '2');

        const safeFetchArr = async (qsObj) => {
            try {
                const qs = new URLSearchParams({
                    _dc: String(Date.now()),
                    my_user_id: String(uid),
                    app_nam_hoc: year,
                    my_token: token,
                    ...qsObj
                }).toString();
                const resp = await fetch(`${origin}/v5/?${qs}`, { credentials: 'include' });
                if (!resp.ok) return [];
                const txt = (await resp.text()).trim();
                if (!txt || (txt[0] !== '{' && txt[0] !== '[')) return [];
                const data = JSON.parse(txt);
                const arr = Array.isArray(data)
                    ? data
                    : (data?.data || data?.rows || data?.items || data?.list || findFirstObjectArray(data) || []);
                return Array.isArray(arr) ? arr : [];
            } catch (_) {
                return [];
            }
        };

        try {
            const capArr = await safeFetchArr({ call: 'edu.lich_bao_giang.getCapHoc2', namHoc: year });
            if (capArr.length > 0) {
                const cid = String(capArr[0]?.id ?? capArr[0]?.cap_hoc ?? capArr[0]?.value ?? '').trim();
                if (/^[1-4]$/.test(cid)) capHoc = cid;
            }
        } catch (_) {}

        const schoolWeeks = await fetchSchoolWeeksFromVnEdu(info, Boolean(options.forceRefresh));
        const currentWeek = await fetchCurrentWeekFromVnEdu(origin, token, year, schoolWeeks, st.lbgKhdhData?.lessons || []);

        const groupMap = new Map(); // key = normVnStr(name) để chống trùng tên tổ giữa nhiều nguồn
        const groupIdToNorm = new Map();
        const addGroup = (idRaw, nameRaw) => {
            const name = String(nameRaw || '').replace(/\s+/g, ' ').trim();
            if (!name || name.length < 4) return null;
            const nNorm = normVnStr(name);
            if (/^(tat\s*ca|chon\s*to|--|khong|none)$/.test(nNorm)) return null;
            const idClean = String(idRaw || '').trim();
            const validId = (idClean && idClean !== '0' && idClean !== '-1') ? idClean : `name:${nNorm}`;
            if (groupMap.has(nNorm)) {
                const existing = groupMap.get(nNorm);
                if (existing.id.startsWith('name:') && !validId.startsWith('name:')) {
                    existing.id = validId;
                }
                if (!validId.startsWith('name:')) groupIdToNorm.set(validId, nNorm);
                return existing;
            }
            const gObj = { id: validId, name, normName: nNorm };
            groupMap.set(nNorm, gObj);
            if (!validId.startsWith('name:')) groupIdToNorm.set(validId, nNorm);
            return gObj;
        };

        const parseGroupEntry = (item) => {
            if (Array.isArray(item)) {
                // Hỗ trợ định dạng mảng ExtJS: [id, "Tên tổ", ...]
                const id = item[0] ?? '';
                const name = item.find((v, idx) => idx > 0 && typeof v === 'string' && v.trim().length >= 2) ?? item[1] ?? '';
                return { id, name };
            }
            if (item && typeof item === 'object') {
                const id = item.id ?? item.to_bo_mon_id ?? item.to_chuyen_mon_id ?? item.to_chuyen_mon ?? item.id_to_chuyen_mon ?? item.id_to_bo_mon ?? item.to_id ?? item.ma_to ?? item.value ?? '';
                const name = item.ten_to ?? item.ten ?? item.ten_to_bo_mon ?? item.ten_to_chuyen_mon ?? item.name ?? item.text ?? item.label ?? '';
                return { id, name };
            }
            return { id: '', name: '' };
        };

        const teacherMap = new Map();
        const cleanTeacherDisplayName = (raw) => {
            const s = String(raw || '').replace(/\s+/g, ' ').trim();
            const stripped = s.replace(/\s*[-–]\s*[a-z0-9._%+-]{3,}$/i, '').trim();
            return stripped.length >= 2 ? stripped : s;
        };

        const isPrincipalRoleText = (txt) => {
            const n = normVnStr(txt || '');
            if (!n) return false;
            if (n.includes('pho')) return false;
            return /\bhieu\s*truong\b/.test(n) || n === 'ht';
        };

        const extractToFieldsFromObj = (item) => {
            let toId = '';
            let toName = '';
            if (!item || typeof item !== 'object' || Array.isArray(item)) return { toId, toName };
            const directId = item.to_chuyen_mon_id ?? item.id_to_chuyen_mon ?? item.to_cm_id ?? item.to_bo_mon_id ?? item.id_to_bo_mon ?? item.tobm_id ?? item.to_id ?? item.id_to ?? item.nhom_id ?? '';
            if (directId !== '' && directId !== null && directId !== undefined && String(directId) !== '0') {
                toId = String(directId).trim();
            }
            const directName = item.ten_to_chuyen_mon ?? item.ten_to ?? item.to_chuyen_mon_ten ?? item.ten_to_bo_mon ?? item.ten_tobm ?? item.to_bo_mon ?? '';
            if (directName && !/^\d+$/.test(String(directName).trim())) {
                toName = String(directName).replace(/\s+/g, ' ').trim();
            }
            if (!toId && item.to_chuyen_mon !== undefined && /^\d+$/.test(String(item.to_chuyen_mon).trim()) && String(item.to_chuyen_mon).trim() !== '0') {
                toId = String(item.to_chuyen_mon).trim();
            }
            if (!toName && typeof item.to_chuyen_mon === 'string' && !/^\d+$/.test(item.to_chuyen_mon.trim())) {
                toName = item.to_chuyen_mon.replace(/\s+/g, ' ').trim();
            }
            // Dò động thêm các key lạ chứa to_ / tobm / bo_mon / chuyen_mon
            if (!toId || !toName) {
                for (const [k, v] of Object.entries(item)) {
                    if (v === null || v === undefined || v === '') continue;
                    const kl = k.toLowerCase();
                    if (!/(to_?bo_?mon|to_?chuyen_?mon|tobm|ten_?to|id_?to|\bto_?id\b)/.test(kl)) continue;
                    const vs = String(v).trim();
                    if (!vs || vs === '0' || vs === '-1') continue;
                    if (/^\d+$/.test(vs)) {
                        if (!toId) toId = vs;
                    } else if (vs.length >= 2 && !toName) {
                        toName = vs.replace(/\s+/g, ' ');
                    }
                }
            }
            return { toId, toName };
        };

        const addTeacher = (item, fallbackToId = '', fallbackToName = '') => {
            if (!item || typeof item !== 'object') return;
            let gvIdPrimary = '';
            let altId = '';
            let name = '';
            let toId = String(fallbackToId || '').trim();
            let toName = String(fallbackToName || '').replace(/\s+/g, ' ').trim();
            let mon = '';
            let isPrincipalFromSelf = false;

            if (Array.isArray(item)) {
                // Hỗ trợ định dạng mảng ExtJS từ getArrayGVx_ListTobm: [id, "Họ tên", ...]
                gvIdPrimary = String(item[0] ?? '').trim();
                const nameCandidate = item.find((v, idx) => idx > 0 && typeof v === 'string' && v.trim().length >= 2) ?? item[1] ?? '';
                name = cleanTeacherDisplayName(nameCandidate);
            } else {
                gvIdPrimary = String(item.giao_vien_id ?? item.gv_id ?? item.id ?? item.can_bo_id ?? item.value ?? '').trim();
                const altIdRaw = String(item.id ?? item.user_id ?? item.can_bo_id ?? '').trim();
                altId = (altIdRaw && altIdRaw !== gvIdPrimary && altIdRaw !== '0') ? altIdRaw : '';

                name = String(item.ho_ten ?? item.hoten ?? item.full_name ?? item.ten_giao_vien ?? item.ten_gv ?? item.ten_can_bo ?? item.name ?? item.text ?? '').replace(/\s+/g, ' ').trim();
                if (!name && (item.ho_dem || item.ho || item.ten)) {
                    name = `${item.ho_dem || item.ho || ''} ${item.ten || ''}`.replace(/\s+/g, ' ').trim();
                }
                name = cleanTeacherDisplayName(name);

                const extractedTo = extractToFieldsFromObj(item);
                if (extractedTo.toId) toId = extractedTo.toId;
                if (extractedTo.toName) toName = extractedTo.toName;
                mon = String(item.ten_mon ?? item.mon_day ?? item.chuyen_mon ?? '').replace(/\s+/g, ' ').trim();

                const roleText = [item.chuc_vu, item.ten_chuc_vu, item.chuc_danh, item.vai_tro].filter(Boolean).join(' ');
                if (isPrincipalRoleText(roleText)) isPrincipalFromSelf = true;
            }

            if (!gvIdPrimary || gvIdPrimary === '0' || gvIdPrimary === '-1' || !name || name.length < 2) return;
            const nNorm = normVnStr(name);
            if (/^(tat\s*ca|chon\s*giao\s*vien|--)/.test(nNorm)) return;

            // Tìm theo ID, altId hoặc tên chuẩn hóa để gộp thông tin tổ chính xác
            let existing = teacherMap.get(gvIdPrimary);
            if (!existing) {
                for (const t of teacherMap.values()) {
                    if ((altId && (t.id === altId || t.altId === altId)) || t.altId === gvIdPrimary || normVnStr(t.name) === nNorm) {
                        existing = t;
                        break;
                    }
                }
            }

            if (existing) {
                if (!existing.altId && altId && altId !== existing.id) existing.altId = altId;
                if (gvIdPrimary !== existing.id && !existing.altId) existing.altId = gvIdPrimary;
                if (!existing.toId && toId && toId !== '0') existing.toId = toId;
                if (!existing.toName && toName) existing.toName = toName;
                if (!existing.mon && mon) existing.mon = mon;
                if (isPrincipalFromSelf) existing.isPrincipal = true;
            } else {
                teacherMap.set(gvIdPrimary, {
                    id: gvIdPrimary,
                    altId,
                    name,
                    toId: (toId && toId !== '0') ? toId : '',
                    toName,
                    mon,
                    isPrincipal: isPrincipalFromSelf
                });
            }
            if (toName) addGroup(toId, toName);
        };

        // BƯỚC 1: Quét toàn bộ danh sách giáo viên (ưu tiên edu.lich_bao_giang.getGiaoVien)
        let matchedTeacherEp = null;
        const teacherEndpoints = [
            { call: 'edu.lich_bao_giang.getGiaoVien', namHoc: year, capHoc, toChuyenMon: '0', diemTruongKHDH: '0', page: '1', start: '0', limit: '1000' },
            { call: 'edu.lich_bao_giang.getGiaoVien', nam_hoc: year, cap_hoc: capHoc, page: '1', start: '0', limit: '1000' },
            { call: 'edu.giao_vien.getList', nam_hoc: year, page: '1', start: '0', limit: '1000' },
            { call: 'edu.giao_vien.getGiaoVien', nam_hoc: year, cap_hoc: capHoc, page: '1', start: '0', limit: '1000' },
            { call: 'edu.gadt.listGiaoVien', nam_hoc: year, to_chuyen_mon_id: '0', page: '1', start: '0', limit: '1000' },
            { call: 'app.sodaubai.serv.so_dau_bai.getGiaoVien', cap_hoc: capHoc, page: '1', start: '0', limit: '1000' }
        ];
        for (const ep of teacherEndpoints) {
            const arr = await safeFetchArr(ep);
            if (arr.length > 0) {
                for (const item of arr) addTeacher(item);
                if (teacherMap.size > 0) {
                    matchedTeacherEp = ep.call;
                    break;
                }
            }
        }

        // Nếu BƯỚC 1 trả rỗng (hết phiên tạm thời hoặc tài khoản bị giới hạn API DS GV toàn trường):
        // Kiểm tra xem có cache dayThayMeta đầy đủ trước đó không; nếu không mới fallback sang GVCN TRƯỚC bước quét Tổ chuyên môn
        let fallbackNote = '';
        if (teacherMap.size === 0) {
            const prevMeta = st.dayThayMeta;
            const prevHealthy = prevMeta && prevMeta.ok && !prevMeta.fallbackNote &&
                Array.isArray(prevMeta.teachers) && prevMeta.teachers.length > 0 &&
                Array.isArray(prevMeta.groups) && prevMeta.groups.length > 1;
            if (prevHealthy && !options.forceRefresh) {
                for (const t of prevMeta.teachers) {
                    addTeacher({
                        id: t.id,
                        ho_ten: t.name,
                        to_chuyen_mon_id: t.toId || '',
                        ten_to: t.toName || '',
                        ten_mon: t.mon || ''
                    });
                    const mapped = teacherMap.get(String(t.id));
                    if (mapped) {
                        if (t.altId) mapped.altId = t.altId;
                        if (Array.isArray(t.toIds)) mapped.toIds = t.toIds;
                        if (Array.isArray(t.toNames)) mapped.toNames = t.toNames;
                        if (t.isPrincipal) mapped.isPrincipal = true;
                        if (t.isSchoolAccount) mapped.isSchoolAccount = true;
                    }
                }
                for (const g of prevMeta.groups) {
                    addGroup(g.id || '', g.name || '');
                }
            } else {
                for (const cls of allCls) {
                    if (cls.gvcnId && cls.tenGvcn) {
                        addTeacher({ id: cls.gvcnId, ho_ten: cls.tenGvcn });
                    }
                }
                if (info?.giaoVienId && info?.hoTen) {
                    addTeacher({ id: info.giaoVienId, ho_ten: info.hoTen, to_chuyen_mon_id: info.toChuyenMonId || '', ten_to: info.toChuyenMonTen || '' });
                }
                if (teacherMap.size > 0) {
                    fallbackNote = 'Chỉ lấy được danh sách GV chủ nhiệm (tài khoản bị giới hạn API DS giáo viên toàn trường).';
                }
            }
        }

        // BƯỚC 2: Lấy danh sách tên các Tổ bộ môn của trường (listToBoMonByTruong)
        const groupById = new Map();
        const registerGroupIdName = (idRaw, nameRaw) => {
            const id = String(idRaw || '').trim();
            const name = String(nameRaw || '').replace(/\s+/g, ' ').trim();
            if (!id || id === '0' || id === '-1') return null;
            if (name && name.length >= 4 && !/^(tat\s*ca|chon\s*to|--|khong|none)$/.test(normVnStr(name))) {
                const gObj = addGroup(id, name);
                if (gObj) groupById.set(id, gObj);
                return gObj;
            }
            return groupById.get(id) || null;
        };

        const primaryGroupArr = await safeFetchArr({
            call: 'edu.giao_vien.listToBoMonByTruong',
            nam_hoc: year,
            page: '1',
            start: '0',
            limit: '1000'
        });
        for (const item of primaryGroupArr) {
            const { id, name } = parseGroupEntry(item);
            registerGroupIdName(id, name);
        }

        // BƯỚC 3: Quét song song edu.gadt.listToChuyenMonGv&gv_id=<id> cho TỪNG giáo viên -> gán chính xác toIds[] & toNames[]
        const allTeachersForTo = Array.from(teacherMap.values());
        if (allTeachersForTo.length > 0) {
            await runWithConcurrency(allTeachersForTo, 24, async (gv) => {
                const arr = await safeFetchArr({
                    call: 'edu.gadt.listToChuyenMonGv',
                    gv_id: String(gv.id),
                    page: '1',
                    start: '0',
                    limit: '25'
                });
                const tIds = [];
                const tNames = [];
                for (const item of arr) {
                    if (!item || typeof item !== 'object') continue;
                    const { id, name } = parseGroupEntry(item);
                    const idStr = String(id || '').trim();
                    if (!idStr || idStr === '0' || idStr === '-1') continue;
                    const cleanItemName = String(name || '').replace(/\s+/g, ' ').trim();
                    if (cleanItemName && cleanItemName.length < 4) continue;
                    const gObj = registerGroupIdName(idStr, cleanItemName) || groupById.get(idStr);
                    if (!gObj || !gObj.name || gObj.name.length < 4) continue;
                    const finalName = gObj.name;
                    if (!tIds.includes(idStr)) tIds.push(idStr);
                    if (!tNames.includes(finalName)) tNames.push(finalName);
                }
                if (tIds.length > 0) {
                    gv.toIds = tIds;
                    gv.toNames = tNames;
                    gv.toId = tIds[0];
                    gv.toName = tNames.join(', ');
                }
            });
        }

        // BƯỚC 4: Lấy Ban Giám Hiệu (edu.giao_vien.getBanGiamHieu) để nhận diện & loại Hiệu trưởng (+ tài khoản trường) khỏi DS dạy thay
        const principalIds = new Set();
        const principalNames = new Set();
        try {
            const bghArr = await safeFetchArr({
                call: 'edu.giao_vien.getBanGiamHieu',
                nam_hoc: year,
                page: '1',
                start: '0',
                limit: '100'
            });
            for (const item of bghArr) {
                if (!item || typeof item !== 'object') continue;
                let roleStr = '';
                let rawName = '';
                let pIds = [];
                if (Array.isArray(item)) {
                    roleStr = item.filter(v => typeof v === 'string').join(' ');
                    pIds = [String(item[0] || '').trim()].filter(v => v && v !== '0');
                    rawName = item.find((v, idx) => idx > 0 && typeof v === 'string' && v.trim().length >= 2) || '';
                } else {
                    roleStr = [
                        item.chuc_vu, item.ten_chuc_vu, item.chuc_danh, item.ten_chuc_danh,
                        item.loai_chuc_vu, item.vai_tro, item.ho_ten, item.full_name, item.name, item.text
                    ].filter(Boolean).join(' ');
                    pIds = [item.giao_vien_id, item.gv_id, item.id, item.can_bo_id, item.user_id]
                        .map(v => String(v || '').trim()).filter(v => v && v !== '0');
                    rawName = item.ho_ten ?? item.hoten ?? item.full_name ?? item.ten_giao_vien ?? item.ten_gv ?? item.name ?? item.text ?? '';
                }
                if (!isPrincipalRoleText(roleStr)) continue;
                pIds.forEach(pid => principalIds.add(pid));
                const cleanPName = cleanTeacherDisplayName(rawName)
                    .replace(/\s*\([^)]*hiệu\s*trưởng[^)]*\)\s*/gi, '')
                    .replace(/\s*[-–]\s*hiệu\s*trưởng.*$/i, '')
                    .trim();
                if (cleanPName) principalNames.add(normVnStr(cleanPName));
            }
        } catch (_) {}

        const detectedPrincipals = [];
        for (const t of teacherMap.values()) {
            const nameNorm = normVnStr(t.name);
            const isSchoolAccount = /^truong\s+(th|thcs|thpt|mn|ptdt|tieu\s*hoc|trung\s*hoc)/i.test(nameNorm);
            if (isSchoolAccount) t.isSchoolAccount = true;
            const matchById = principalIds.has(String(t.id)) || (t.altId && principalIds.has(String(t.altId)));
            const matchByName = principalNames.has(nameNorm);
            if (t.isPrincipal || matchById || matchByName) {
                t.isPrincipal = true;
                if (!detectedPrincipals.includes(t.name)) detectedPrincipals.push(t.name);
            }
        }

        // Bổ sung altId từ danh sách lớp chủ nhiệm (chu_nhiem_id chính là giao_vien_id chuẩn) nếu khớp tên
        for (const cls of allCls) {
            if (!cls.gvcnId || !cls.tenGvcn) continue;
            const cnNorm = normVnStr(cleanTeacherDisplayName(cls.tenGvcn));
            for (const t of teacherMap.values()) {
                if (normVnStr(t.name) === cnNorm && String(t.id) !== String(cls.gvcnId)) {
                    t.altId = String(t.id);
                    t.id = String(cls.gvcnId);
                    break;
                }
            }
        }
        // Đồng bộ lại selfGvId từ loginInfo.giaoVienId nếu khớp tên
        if (info?.giaoVienId && info?.hoTen) {
            const selfNorm = normVnStr(cleanTeacherDisplayName(info.hoTen));
            for (const t of teacherMap.values()) {
                if (normVnStr(t.name) === selfNorm && String(t.id) !== String(info.giaoVienId)) {
                    t.altId = String(t.id);
                    t.id = String(info.giaoVienId);
                    break;
                }
            }
        }

        for (const t of teacherMap.values()) {
            if (t.toId && !t.toName && groupIdToNorm.has(t.toId)) {
                t.toName = groupMap.get(groupIdToNorm.get(t.toId))?.name || '';
            }
            if (t.toName && (!t.toId || t.toId === '0')) {
                const gObj = addGroup('', t.toName);
                if (gObj) t.toId = gObj.id;
            }
        }

        // Nếu chưa quét đủ tổ (<= 1 tổ) hoặc < 30% GV có thông tin tổ -> tự đọc dòng "Tổ chuyên môn:" từ LBG Excel (cache luôn cho lần tìm dạy thay!)
        const allGvListNow = Array.from(teacherMap.values());
        const mappedGvCount = allGvListNow.filter(t => t.toName).length;
        if (allGvListNow.length > 0 && (groupMap.size <= 1 || mappedGvCount < Math.ceil(allGvListNow.length * 0.3))) {
            const sendInitProgress = (done, total, text) => {
                try {
                    chrome.runtime.sendMessage({ action: 'DAY_THAY_PROGRESS', done, total, text }, () => { void chrome.runtime.lastError; });
                } catch (_) {}
            };
            let done = 0;
            await runWithConcurrency(allGvListNow, 20, async (gv) => {
                if (!gv.toName) {
                    const tryIds = [gv.id];
                    if (gv.altId && gv.altId !== gv.id) tryIds.push(gv.altId);
                    for (const tid of tryIds) {
                        const exRes = await fetchTeacherLbgViaExcel(origin, token, year, tid, currentWeek || 1, schoolWeeks);
                        if (exRes && exRes.toChuyenMon) {
                            const gObj = addGroup('', exRes.toChuyenMon);
                            if (gObj) {
                                gv.toId = gObj.id;
                                gv.toName = gObj.name;
                            }
                            break;
                        }
                    }
                }
                done++;
                sendInitProgress(done, allGvListNow.length, `Đang quét tổ chuyên môn & LBG: ${done}/${allGvListNow.length} GV...`);
            });
        }



        const teachers = Array.from(teacherMap.values()).sort((a, b) => {
            const lastA = a.name.split(/\s+/).pop() || a.name;
            const lastB = b.name.split(/\s+/).pop() || b.name;
            const cmp = lastA.localeCompare(lastB, 'vi', { sensitivity: 'base' });
            return cmp !== 0 ? cmp : a.name.localeCompare(b.name, 'vi', { sensitivity: 'base' });
        });
        const groups = Array.from(groupMap.values()).sort((a, b) => a.name.localeCompare(b.name, 'vi', { sensitivity: 'base' }));

        const payload = {
            ok: true,
            capHoc,
            currentWeek: currentWeek || 1,
            weeks: Array.isArray(schoolWeeks) ? schoolWeeks : [],
            groups,
            teachers,
            selfGvId: String(info?.giaoVienId || ''),
            matchedTeacherEp,
            detectedPrincipals,
            fallbackNote,
            updatedAt: new Date().toLocaleTimeString('vi-VN', { hour12: false })
        };
        // Không ghi đè cache đầy đủ bằng dữ liệu fallback bị thiếu tổ/GV
        const existingGood = st.dayThayMeta && st.dayThayMeta.ok && !st.dayThayMeta.fallbackNote &&
            Array.isArray(st.dayThayMeta.teachers) && st.dayThayMeta.teachers.length > teachers.length;
        if (!fallbackNote || !existingGood) {
            safeStorageSet({ dayThayMeta: payload });
        }
        return payload;
    }

    async function findSubstituteTeachersFromVnEdu(options = {}) {
        const st = await new Promise(resolve => safeStorageGet(['loginInfo', 'dayThayMeta', 'schoolClassesInfo'], resolve));
        const info = { ...(st.loginInfo || {}), ...(latestLoginInfoFromPage || {}) };
        const token = info?.myToken || '';
        const uid = info?.myUserId || '';
        const year = String(info?.namHoc || new Date().getFullYear()).trim();
        if (!token || !uid) {
            return { ok: false, error: 'Chưa có thông tin đăng nhập vnEdu. Hãy mở trang vnEdu và F5 lại.' };
        }

        const origin = (window.location && window.location.origin && window.location.origin !== 'null')
            ? window.location.origin
            : 'https://vnedu.vn';

        const absentGvId = String(options.absentGvId || '').trim();
        const tuanHoc = parseInt(options.tuanHoc, 10) || 1;
        let fromThu = parseInt(options.fromThu, 10) || 2;
        let toThu = parseInt(options.toThu, 10) || 7;
        if (fromThu > toThu) [fromThu, toThu] = [toThu, fromThu];
        const groupId = String(options.groupId || 'ALL').trim();

        const meta = st.dayThayMeta || {};
        const allTeachers = Array.isArray(options.teachers) && options.teachers.length > 0
            ? options.teachers
            : (Array.isArray(meta.teachers) ? meta.teachers : []);
        const capHoc = String(options.capHoc || meta.capHoc || '2').trim();
        const schoolWeeks = Array.isArray(meta.weeks) && meta.weeks.length > 0
            ? meta.weeks
            : await fetchSchoolWeeksFromVnEdu(info, false);

        if (!absentGvId) return { ok: false, error: 'Vui lòng chọn giáo viên nghỉ.' };
        const absentGv = allTeachers.find(t => String(t.id) === absentGvId) || { id: absentGvId, name: options.absentGvName || `GV #${absentGvId}`, toId: '', toName: '' };

        const sendProgress = (done, total, text) => {
            try {
                chrome.runtime.sendMessage({
                    action: 'DAY_THAY_PROGRESS',
                    done,
                    total,
                    text
                }, () => { void chrome.runtime.lastError; });
            } catch (_) {}
        };

        sendProgress(0, 1, `Đang tải LBG tuần ${tuanHoc} của ${absentGv.name}...`);

        // 1. Lấy LBG tuần của GV nghỉ (tự động thử HTML rồi fallback sang Excel exportLbgGvByHocKy)
        const absentParsed = await fetchTeacherWeekLbgSmart(origin, token, uid, year, capHoc, absentGv, tuanHoc, schoolWeeks, false);
        const preferExcelForBatch = absentParsed.source === 'excel';

        const targetLessons = (absentParsed.lessons || [])
            .filter(l => l.thuNum >= fromThu && l.thuNum <= toThu)
            .sort((a, b) => (a.thuNum - b.thuNum) || ((a.buoiKey === 'chieu' ? 1 : 0) - (b.buoiKey === 'chieu' ? 1 : 0)) || (a.tiet - b.tiet));

        if (targetLessons.length === 0) {
            return {
                ok: true,
                absentGv,
                tuanHoc,
                fromThu,
                toThu,
                groupId,
                groupName: options.groupName || (groupId === 'ALL' ? 'Toàn trường' : ''),
                totalCandidates: 0,
                scannedCount: 0,
                failedCount: 0,
                lessons: []
            };
        }

        // 2. Lọc danh sách GV ứng viên theo tổ hoặc toàn trường
        const targetGroupNorm = normVnStr(options.groupName || (groupId.startsWith('name:') ? groupId.slice(5) : ''));
        const candidates = allTeachers.filter(t => {
            if (String(t.id) === absentGvId) return false;
            if (t.isPrincipal || t.isSchoolAccount) return false;
            if (groupId === 'ALL' || !groupId) return true;
            if (Array.isArray(t.toIds) && t.toIds.map(String).includes(groupId)) return true;
            if (t.toId && String(t.toId) === groupId) return true;
            if (Array.isArray(t.toNames) && targetGroupNorm && t.toNames.some(n => normVnStr(n) === targetGroupNorm)) return true;
            if (t.toName && targetGroupNorm && normVnStr(t.toName) === targetGroupNorm) return true;
            return false;
        });

        // 3. Quét LBG tuần của tất cả ứng viên bằng worker pool trượt tối đa 20 luồng đồng thời (+ tự retry 1 lần nếu nghẽn mạng)
        const scannedCandidates = [];
        let failedCount = 0;
        let doneCount = 0;

        await runWithConcurrency(candidates, 20, async (gv) => {
            let parsed = null;
            for (let attempt = 0; attempt < 2; attempt++) {
                try {
                    const res = await fetchTeacherWeekLbgSmart(origin, token, uid, year, capHoc, gv, tuanHoc, schoolWeeks, preferExcelForBatch);
                    if (res && res.ok) {
                        parsed = res;
                        break;
                    }
                } catch (_) {}
            }
            doneCount++;
            if (parsed) {
                scannedCandidates.push({
                    id: gv.id,
                    name: gv.name,
                    toId: gv.toId || '',
                    toIds: Array.isArray(gv.toIds) ? gv.toIds : (gv.toId ? [gv.toId] : []),
                    toName: gv.toName || '',
                    mon: gv.mon || '',
                    busySlots: parsed.busySlots || new Set(),
                    // Chỉ tính môn dạy thực tế theo LBG tuần đó của giáo viên (không lấy theo PPCM gv.mon)
                    subjectsNorm: new Set(
                        (parsed.subjects || []).map(s => normVnStr(s)).filter(Boolean)
                    ),
                    dayCountMap: parsed.dayCountMap || {}
                });
            } else {
                failedCount++;
            }
            sendProgress(doneCount, candidates.length, `Đang quét LBG: ${doneCount}/${candidates.length} giáo viên...`);
        });

        // 4. Đối chiếu từng tiết của GV nghỉ với các ứng viên không có tiết nào (kể cả tiết nghỉ) ở khung giờ đó
        const lessonsWithSubs = targetLessons.map(les => {
            const lesMonNorm = normVnStr(les.mon || '');
            const subs = [];
            for (const c of scannedCandidates) {
                if (c.busySlots.has(les.slotKey)) continue;
                let sameSubject = false;
                if (lesMonNorm) {
                    for (const sNorm of c.subjectsNorm) {
                        if (sNorm === lesMonNorm || sNorm.includes(lesMonNorm) || lesMonNorm.includes(sNorm)) {
                            sameSubject = true;
                            break;
                        }
                    }
                }
                const sameGroup = Boolean((Array.isArray(absentGv.toIds) && Array.isArray(c.toIds) && absentGv.toIds.some(id => c.toIds.includes(id))) || (absentGv.toId && c.toId && String(absentGv.toId) === String(c.toId)));
                subs.push({
                    id: c.id,
                    name: c.name,
                    toName: c.toName,
                    sameSubject,
                    sameGroup,
                    dayLessonsCount: c.dayCountMap[les.thuNum] || 0
                });
            }
            subs.sort((a, b) => {
                if (a.sameSubject !== b.sameSubject) return a.sameSubject ? -1 : 1;
                if (a.sameGroup !== b.sameGroup) return a.sameGroup ? -1 : 1;
                if (a.dayLessonsCount !== b.dayLessonsCount) return a.dayLessonsCount - b.dayLessonsCount;
                const la = a.name.split(/\s+/).pop() || a.name;
                const lb = b.name.split(/\s+/).pop() || b.name;
                return la.localeCompare(lb, 'vi', { sensitivity: 'base' });
            });
            return { ...les, substitutes: subs };
        });

        return {
            ok: true,
            absentGv,
            tuanHoc,
            fromThu,
            toThu,
            groupId,
            groupName: options.groupName || (groupId === 'ALL' ? 'Toàn trường' : ''),
            totalCandidates: candidates.length,
            scannedCount: scannedCandidates.length,
            failedCount,
            lessons: lessonsWithSubs
        };
    }

    async function checkLbgApprovalStatusFromVnEdu(options = {}) {
        const st = await new Promise(r => safeStorageGet(['loginInfo', 'schoolClassesInfo', 'schoolWeeks', 'lbgKhdhData', 'lbgConfig'], r));
        const info = { ...(st.loginInfo || {}), ...(latestLoginInfoFromPage || {}) };
        const token = info?.myToken || '';
        const uid = info?.myUserId || '';
        const year = String(info?.namHoc || new Date().getFullYear()).trim();
        if (!token || !uid) return { ok: false, error: 'Chưa có token đăng nhập vnEdu. Hãy F5 trang vnEdu.' };

        let gvId = String(info?.giaoVienId || '').trim();
        if (!gvId) {
            const hr = st.schoolClassesInfo?.homeroomClasses || [];
            if (hr[0]?.gvId) gvId = String(hr[0].gvId).trim();
        }
        if (!gvId) return { ok: false, error: 'Chưa có mã giáo viên (giaoVienId).' };

        const allCls = st.schoolClassesInfo?.classes || [];
        const firstKhoi = parseInt(String(allCls[0]?.khoi || '6'), 10) || 6;
        const capHoc = firstKhoi >= 10 ? '3' : (firstKhoi <= 5 ? '1' : '2');

        const origin = (window.location && window.location.origin && window.location.origin !== 'null')
            ? window.location.origin
            : 'https://vnedu.vn';

        // Quét ngược từ (tuần hiện tại + 1) lùi về Tuần 1 — gặp tuần đầu tiên BGH đã duyệt là DỪNG NGAY!
        let maxWeek = parseInt(options.maxWeek, 10) || 0;
        if (!maxWeek) {
            const sw = await fetchSchoolWeeksFromVnEdu(info, false);
            const curWk = await fetchCurrentWeekFromVnEdu(origin, token, year, sw, st.lbgKhdhData?.lessons || []);
            maxWeek = Math.min(38, Math.max(curWk + 1, 1));
        }

        const url = `${origin}/v5/?load=edu.lich_bao_giang.lich_bao_giang&app_nam_hoc=${year}&my_token=${encodeURIComponent(token)}`;
        const weekStatusMap = {};

        const parseApprovalFromHtml = (html) => {
            const raw = String(html || '');
            // Loại bỏ hoàn toàn comment, <script>, <style>, <noscript> và mọi inline event handler (onclick=...) trước khi phân tích
            const noScriptHtml = raw
                .replace(/<!--[\s\S]*?-->/g, ' ')
                .replace(/<script[\s\S]*?<\/script>/gi, ' ')
                .replace(/<style[\s\S]*?<\/style>/gi, ' ')
                .replace(/<noscript[\s\S]*?<\/noscript>/gi, ' ')
                .replace(/\son[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, '');

            const STOP_LABEL_RE = /(?:(?:Duyệt|Nhận\s*xét|Ý\s*kiến)\s*của\s*(?:BGH|TCM|TTCM|Lãnh\s*đạo|Ban\s*giám\s*hiệu|Tổ\s*chuyên\s*môn|Tổ\s*trưởng)\s*:|Giáo\s*viên\s*(?:lập|bộ\s*môn|dạy)?\s*:|Hiệu\s*trưởng|Phó\s*hiệu\s*trưởng|Tổ\s*trưởng|Người\s*lập|Ký\s*,?\s*ghi\s*rõ\s*họ\s*tên|[^,.;:\n]{0,40},?\s*ngày\s*[.\s\d]*tháng)/i;
            const NEGATIVE_PHRASE_RE = /\b(?:chưa\s*(?:được\s*)?(?:duyệt|phê\s*duyệt|ký|ký\s*duyệt|gửi\s*duyệt|xác\s*nhận|nhận\s*xét|có\s*nhận\s*xét|có\s*ý\s*kiến)|không\s*(?:duyệt|đồng\s*ý|có\s*nhận\s*xét|có\s*ý\s*kiến)|từ\s*chối|trả\s*lại|chờ\s*(?:bgh\s*|tcm\s*|lãnh\s*đạo\s*)?duyệt|đang\s*chờ|yêu\s*cầu\s*sửa|đang\s*soạn)\b/i;
            const BOILERPLATE_ONLY_RE = /^(?:chưa\s*duyệt|chưa\s*có|chưa\s*ký|không\s*có|không\s*duyệt|từ\s*chối|chờ\s*duyệt|đang\s*soạn|trống|null|undefined|lưu|đóng|hủy|huỷ|duyệt|in|xuất|xuất\s*excel|xuất\s*pdf|ký\s*tên|ký\s*duyệt|ký\s*số|ký\s*ghi\s*rõ\s*họ\s*tên|hiệu\s*trưởng|phó\s*hiệu\s*trưởng|ban\s*giám\s*hiệu|tổ\s*trưởng|tổ\s*chuyên\s*môn|giáo\s*viên|người\s*lập|nhận\s*xét|nhận\s*xét\s*của\s*(?:bgh|tcm|lãnh\s*đạo)|ý\s*kiến|ghi\s*chú|trạng\s*thái|ngày\s*duyệt|người\s*duyệt|xác\s*nhận|bgh|tcm|ttcm|nhập\s*nhận\s*xét|nội\s*dung\s*nhận\s*xét)$/i;

            const cleanApprovalVal = (val) => {
                return String(val || '')
                    .split(STOP_LABEL_RE)[0]
                    .replace(/^[.:\-–—…\s()]+|[.:\-–—…\s()]+$/g, '')
                    .replace(/\s+/g, ' ')
                    .trim();
            };

            const isRealApprovalText = (txt) => {
                const t = String(txt || '').replace(/[._\-–—…,:;\s()]+/g, ' ').trim();
                if (t.length < 2) return false;
                if (BOILERPLATE_ONLY_RE.test(t)) return false;
                if (NEGATIVE_PHRASE_RE.test(t)) return false;
                if (/^ngày\s+tháng\s+năm/i.test(t)) return false;
                return true;
            };

            let bghComment = '';
            let tcmComment = '';
            let bghCheckedInput = false;
            let tcmCheckedInput = false;

            try {
                const doc = new DOMParser().parseFromString(noScriptHtml, 'text/html');
                doc.querySelectorAll('button, script, style, noscript').forEach(el => el.remove());

                const extractAfterLabel = (labelRe, otherLabelRe, chkKeyRe) => {
                    const allEls = Array.from(doc.querySelectorAll('td, div, p, span, b, strong, label'));
                    // Ưu tiên phần tử trong cùng nhất (leaf) để không quét nhầm khối cha chứa cả TCM lẫn BGH hoặc chân trang
                    const matching = allEls.filter(el => {
                        const ownTxt = (el.textContent || '').replace(/\s+/g, ' ').trim();
                        if (!labelRe.test(ownTxt) || ownTxt.length > 260) return false;
                        const hasMatchingChild = Array.from(el.children || []).some(ch => labelRe.test((ch.textContent || '').replace(/\s+/g, ' ').trim()));
                        return !hasMatchingChild;
                    });

                    for (const el of matching) {
                        const ownTxt = (el.textContent || '').replace(/\s+/g, ' ').trim();
                        // Không leo lên <tr> vì <tr> có thể chứa cả cột TCM và cột BGH
                        const box = el.closest('td, p, div') || el.parentElement || el;
                        const boxTxtRaw = (box.textContent || '').replace(/\s+/g, ' ').trim();
                        const boxHasOther = otherLabelRe ? otherLabelRe.test(boxTxtRaw) : false;

                        // 1) Kiểm tra input/textarea thực bên trong cùng ô (chỉ khi ô không trộn chung với mục duyệt khác)
                        if (!boxHasOther) {
                            const field = box.querySelector('textarea, input[type="text"]');
                            if (field) {
                                const fVal = cleanApprovalVal(field.value || field.getAttribute('value') || field.textContent || '');
                                if (isRealApprovalText(fVal)) return { text: fVal, checked: false };
                            }
                            const chk = box.querySelector('input[type="checkbox"]');
                            if (chk && (chk.checked || chk.hasAttribute('checked'))) {
                                const meta = `${chk.id || ''} ${chk.name || ''} ${chk.className || ''}`;
                                if (!chkKeyRe || chkKeyRe.test(meta)) {
                                    return { text: '', checked: true };
                                }
                            }
                        }

                        // 2) Đọc văn bản nằm NGAY sau nhãn trong cùng một ô/khối
                        const m = boxTxtRaw.match(new RegExp(labelRe.source + '\\s*(.*)$', 'i'));
                        if (m && m[1]) {
                            const val = cleanApprovalVal(m[1]);
                            if (isRealApprovalText(val)) return { text: val, checked: false };
                        }

                        // 3) Đọc phần tử anh em liền kề chỉ khi hợp lệ (inline label -> next sibling, hoặc <td> chỉ chứa nhãn -> <td> giá trị kế tiếp)
                        const nextEl = el.nextElementSibling;
                        if (nextEl && !/^(BUTTON|A|INPUT|SELECT|SCRIPT|STYLE)$/i.test(nextEl.tagName)) {
                            const isInlineLabel = /^(B|STRONG|SPAN|LABEL)$/i.test(el.tagName);
                            const isLabelOnlyTd = /^TD$/i.test(el.tagName) && /^TD$/i.test(nextEl.tagName) && cleanApprovalVal(ownTxt.replace(labelRe, '')) === '';
                            if (isInlineLabel || isLabelOnlyTd) {
                                const nextRaw = (nextEl.textContent || '').replace(/\s+/g, ' ').trim();
                                if (!STOP_LABEL_RE.test(nextRaw) && (!otherLabelRe || !otherLabelRe.test(nextRaw))) {
                                    const nextVal = cleanApprovalVal(nextRaw);
                                    if (isRealApprovalText(nextVal)) return { text: nextVal, checked: false };
                                }
                            }
                        }
                    }
                    return { text: '', checked: false };
                };

                const BGH_LABEL_RE = /(?:Duyệt|Nhận\s*xét)\s*của\s*(?:BGH|Lãnh\s*đạo|Ban\s*giám\s*hiệu)\s*:/i;
                const TCM_LABEL_RE = /(?:Duyệt|Nhận\s*xét)\s*của\s*(?:TCM|TTCM|Tổ\s*chuyên\s*môn|Tổ\s*trưởng)\s*:/i;
                const bghRes = extractAfterLabel(BGH_LABEL_RE, TCM_LABEL_RE, /bgh|ld|lanh|duyet/i);
                const tcmRes = extractAfterLabel(TCM_LABEL_RE, BGH_LABEL_RE, /tcm|ttcm|duyet/i);
                bghComment = bghRes.text;
                bghCheckedInput = bghRes.checked;
                tcmComment = tcmRes.text;
                tcmCheckedInput = tcmRes.checked;
            } catch (_) {}

            const plain = noScriptHtml
                .replace(/<button[\s\S]*?<\/button>/gi, ' ')
                .replace(/<[^>]+>/g, ' ')
                .replace(/&nbsp;/gi, ' ')
                .replace(/\s+/g, ' ')
                .trim();

            // Fallback cuối trang (giữ neo $ như bản gốc để không bắt nhầm nội dung giữa trang)
            if (!bghComment) {
                const mBgh = plain.match(/Duyệt\s*của\s*(?:BGH|Lãnh\s*đạo|Ban\s*giám\s*hiệu)\s*:([\s\S]{1,220})$/i);
                if (mBgh) {
                    const cand = cleanApprovalVal(mBgh[1]);
                    if (isRealApprovalText(cand)) bghComment = cand;
                }
            }
            if (!tcmComment) {
                const mTcm = plain.match(/Duyệt\s*của\s*(?:TCM|TTCM|Tổ\s*chuyên\s*môn|Tổ\s*trưởng)\s*:([\s\S]{1,220})$/i);
                if (mTcm) {
                    const cand = cleanApprovalVal(mTcm[1]);
                    if (isRealApprovalText(cand)) tcmComment = cand;
                }
            }

            // Chỉ nhận cờ trạng thái khi nằm trong thuộc tính data-* hoặc input hidden/value thực (đã xóa <script> & on*=)
            const hasBghFlag = bghCheckedInput
                || /\bdata-(?:is[-_]?bgh[-_]?duyet|bgh[-_]?duyet|duyet[-_]?bgh|trang[-_]?thai[-_]?bgh)\s*=\s*["'](?:1|true)["']/i.test(noScriptHtml)
                || /<input\b[^>]*\bname\s*=\s*["'](?:is_?bgh_?duyet|bgh_?duyet|duyet_?bgh|trang_?thai_?bgh|ld_?duyet|duyet_?ld)["'][^>]*\bvalue\s*=\s*["'](?:1|true)["']/i.test(noScriptHtml);
            const hasTcmFlag = tcmCheckedInput
                || /\bdata-(?:is[-_]?tcm[-_]?duyet|tcm[-_]?duyet|ttcm[-_]?duyet|duyet[-_]?tcm|trang[-_]?thai[-_]?tcm)\s*=\s*["'](?:1|true)["']/i.test(noScriptHtml)
                || /<input\b[^>]*\bname\s*=\s*["'](?:is_?tcm_?duyet|tcm_?duyet|ttcm_?duyet|duyet_?tcm|trang_?thai_?tcm)["'][^>]*\bvalue\s*=\s*["'](?:1|true)["']/i.test(noScriptHtml);

            const bghApproved = hasBghFlag || isRealApprovalText(bghComment);
            const tcmApproved = hasTcmFlag || isRealApprovalText(tcmComment);

            let statusText = 'Chưa duyệt';
            if (bghApproved) statusText = 'BGH đã duyệt';
            else if (tcmApproved) statusText = 'TCM đã duyệt';
            return { bghApproved, tcmApproved, statusText, bghComment: bghComment.slice(0, 120), tcmComment: tcmComment.slice(0, 120) };
        };

        let maxBghWeek = 0;
        let maxTcmWeek = 0;

        // Quét ngược từng tuần từ maxWeek -> 1, gặp tuần BGH đã duyệt đầu tiên thì suy ra toàn bộ tuần trước đã duyệt & dừng ngay!
        for (let w = maxWeek; w >= 1; w--) {
            const body = new URLSearchParams({
                my_token: token,
                my_user_id: String(uid),
                app_nam_hoc: year,
                winId: '1',
                namHoc: year,
                capHoc,
                giaoVienId: gvId,
                tuanHoc: String(w),
                iNgayTacDung: '',
                diemTruongKHDH: '0',
                isEdit: '0'
            });
            try {
                const resp = await fetch(url, {
                    method: 'POST',
                    credentials: 'include',
                    headers: {
                        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                        'X-Requested-With': 'XMLHttpRequest'
                    },
                    body: body.toString()
                });
                if (!resp.ok) continue;
                const html = await resp.text();
                const parsed = parseApprovalFromHtml(html);
                weekStatusMap[w] = parsed;
                if (parsed.tcmApproved && w > maxTcmWeek) maxTcmWeek = w;
                if (parsed.bghApproved) {
                    maxBghWeek = w;
                    if (w > maxTcmWeek) maxTcmWeek = w;
                    // Tự hiểu tất cả các tuần trước đó (1 -> w-1) đều đã được BGH duyệt -> dừng quét ngay!
                    for (let prev = 1; prev < w; prev++) {
                        weekStatusMap[prev] = { bghApproved: true, tcmApproved: true, statusText: 'BGH đã duyệt', inferred: true };
                    }
                    break;
                }
            } catch (_) {}
        }

        // Kiểm tra thêm thư mục kết chuyển đã chọn để nhắc nếu chưa kết chuyển đủ tới tuần BGH đã duyệt
        const folderId = String(options.folderId || st.lbgConfig?.ketChuyenFolderId || '').trim();
        let maxTransferredWeek = 0;
        let transferredWeeksChecked = false;
        let missingTransferWeeks = [];
        if (folderId && maxBghWeek > 0) {
            try {
                const fRows = [];
                const pageLimit = 500;
                let fRespOk = false;
                for (let pg = 1; pg <= 6; pg++) {
                    const fQs = new URLSearchParams({
                        call: 'app.kyso.serv.file.getList',
                        _dc: String(Date.now()),
                        my_user_id: String(uid),
                        app_nam_hoc: year,
                        my_token: token,
                        folder_id: folderId,
                        page: String(pg),
                        start: String((pg - 1) * pageLimit),
                        limit: String(pageLimit)
                    });
                    const fResp = await fetch(`${origin}/v5/?${fQs.toString()}`, {
                        method: 'GET',
                        credentials: 'include',
                        headers: { 'X-Requested-With': 'XMLHttpRequest' }
                    });
                    if (!fResp.ok) break;
                    fRespOk = true;
                    const fj = await fResp.json();
                    const pageRows = Array.isArray(fj) ? fj : (Array.isArray(fj?.data) ? fj.data : (Array.isArray(fj?.aRoot) ? fj.aRoot : []));
                    if (!pageRows.length) break;
                    fRows.push(...pageRows);
                    const fTotal = Number(fj?.total ?? fj?.totalCount ?? 0);
                    if (pageRows.length < pageLimit || (fTotal > 0 && fRows.length >= fTotal)) break;
                }
                if (fRespOk) {
                    const foundWeeks = new Set();
                    for (const r of fRows) {
                        const nm = String(r?.ten_file || r?.file_name || r?.name || r?.ten || r?.title || '');
                        const mW = nm.match(/tuần\s*(\d{1,2})\b/i);
                        if (mW) {
                            const wn = parseInt(mW[1], 10);
                            if (wn >= 1 && wn <= 40) {
                                foundWeeks.add(wn);
                                if (wn > maxTransferredWeek) maxTransferredWeek = wn;
                            }
                        }
                    }
                    transferredWeeksChecked = true;
                    for (let wk = 1; wk <= maxBghWeek; wk++) {
                        if (!foundWeeks.has(wk)) missingTransferWeeks.push(wk);
                    }
                }
            } catch (_) {}
        }

        const result = {
            ok: true,
            parserVersion: 2,
            maxCheckedWeek: maxWeek,
            maxBghWeek,
            maxTcmWeek,
            folderId,
            transferredWeeksChecked,
            maxTransferredWeek,
            missingTransferWeeks,
            weekStatusMap,
            checkedAt: Date.now()
        };
        await new Promise(r => safeStorageSet({ lbgApprovalStatus: result }, r));
        return result;
    }

    function safeCreateObjectURL(blob) {
        const u = (window.URL && typeof window.URL.createObjectURL === 'function')
            ? window.URL
            : ((window.webkitURL && typeof window.webkitURL.createObjectURL === 'function') ? window.webkitURL : null);
        if (u) return u.createObjectURL(blob);
        return '';
    }
    function safeRevokeObjectURL(url) {
        if (!url) return;
        const u = (window.URL && typeof window.URL.revokeObjectURL === 'function')
            ? window.URL
            : ((window.webkitURL && typeof window.webkitURL.revokeObjectURL === 'function') ? window.webkitURL : null);
        if (u) { try { u.revokeObjectURL(url); } catch (_) {} }
    }

    async function openKySoFolderFilesFromVnEdu(options = {}) {
        const st = await new Promise(r => safeStorageGet(['loginInfo', 'savedConfig', 'kySoSmartCaConfig'], r));
        const info = { ...(st.loginInfo || {}), ...(latestLoginInfoFromPage || {}) };
        const token = info?.myToken || '';
        const uid = info?.myUserId || '';
        const year = String(info?.namHoc || new Date().getFullYear()).trim();
        const myFullName = String(info?.hoTen || st.savedConfig?.tenGiaoVien || '').trim();
        const myNameNorm = normVnStr(myFullName);
        if (!token || !uid) return { ok: false, error: 'Chưa có token đăng nhập vnEdu. Hãy F5 trang vnEdu.' };

        const folderId = String(options.folderId || '').trim();
        const folderPath = String(options.folderPath || ('ID ' + folderId)).trim();
        if (!folderId) return { ok: false, error: 'Chưa chọn thư mục để mở.' };

        const origin = (window.location && window.location.origin && window.location.origin !== 'null')
            ? window.location.origin
            : 'https://vnedu.vn';

        const extractRows = (j) => {
            if (Array.isArray(j)) return j;
            if (Array.isArray(j?.data)) return j.data;
            if (Array.isArray(j?.aRoot)) return j.aRoot;
            if (Array.isArray(j?.rows)) return j.rows;
            if (Array.isArray(j?.items)) return j.items;
            return [];
        };

        const fetchList = async () => {
            const allRows = [];
            const pageLimit = 500;
            let total = 0;
            for (let pg = 1; pg <= 6; pg++) {
                const qs = new URLSearchParams({
                    call: 'app.kyso.serv.file.getList',
                    _dc: String(Date.now()),
                    my_user_id: String(uid),
                    app_nam_hoc: year,
                    my_token: token,
                    folder_id: folderId,
                    page: String(pg),
                    start: String((pg - 1) * pageLimit),
                    limit: String(pageLimit)
                });
                const resp = await fetch(`${origin}/v5/?${qs.toString()}`, {
                    method: 'GET',
                    credentials: 'include',
                    headers: { 'X-Requested-With': 'XMLHttpRequest' }
                });
                if (!resp.ok) {
                    if (pg === 1) throw new Error(`Lỗi HTTP ${resp.status} khi tải danh sách hồ sơ.`);
                    break;
                }
                const j = await resp.json();
                const pageRows = extractRows(j);
                if (!pageRows.length) break;
                allRows.push(...pageRows);
                total = Number(j?.total ?? j?.totalCount ?? 0) || allRows.length;
                if (pageRows.length < pageLimit || allRows.length >= total) break;
            }
            return { rows: allRows, total: total || allRows.length };
        };

        const fetchFileHistory = async (fileId) => {
            const qs = new URLSearchParams({
                call: 'app.kyso.serv.file.getHistory',
                file_id: String(fileId),
                _dc: String(Date.now()),
                my_user_id: String(uid),
                app_nam_hoc: year,
                my_token: token,
                page: '1',
                start: '0',
                limit: '999999'
            });
            const resp = await fetch(`${origin}/v5/?${qs.toString()}`, {
                method: 'GET',
                credentials: 'include',
                headers: { 'X-Requested-With': 'XMLHttpRequest' }
            });
            if (!resp.ok) return [];
            const j = await resp.json();
            return extractRows(j);
        };

        const callSignFileKySo = async (fileId) => {
            const url = `${origin}/v5/?call=app.kyso.serv.file.getFileKySo&app_nam_hoc=${year}&my_token=${encodeURIComponent(token)}`;
            const numId = /^\d+$/.test(String(fileId)) ? Number(fileId) : String(fileId);
            const body = new URLSearchParams({
                my_token: token,
                my_user_id: String(uid),
                app_nam_hoc: year,
                list_id: JSON.stringify([numId]),
                roleUserKs: '1'
            });
            const resp = await fetch(url, {
                method: 'POST',
                credentials: 'include',
                headers: {
                    'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                    'X-Requested-With': 'XMLHttpRequest'
                },
                body: body.toString()
            });
            const txt = await resp.text();
            let parsed = null;
            try { parsed = JSON.parse(txt); } catch (_) {}
            return { ok: resp.ok, status: resp.status, parsed, raw: txt };
        };

        const detectSmartCaFromBrowser = () => {
            let userid = '';
            let seri = '';
            const scanStore = (store) => {
                if (!store) return;
                try {
                    for (let i = 0; i < store.length; i++) {
                        const k = String(store.key(i) || '');
                        const v = String(store.getItem(k) || '').trim();
                        if (!v) continue;
                        if (!userid && /smartca.*user|user.*smartca|kyso.*user|cccd/i.test(k) && /^[0-9A-Za-z._-]{6,32}$/.test(v)) {
                            userid = v;
                        }
                        if (!seri && /smartca.*seri|seri.*smartca|kyso.*seri|cert.*seri/i.test(k) && /^[0-9a-fA-F]{16,64}$/.test(v)) {
                            seri = v;
                        }
                        if (v.startsWith('{') && v.endsWith('}')) {
                            try {
                                const obj = JSON.parse(v);
                                if (!userid && obj?.userid) userid = String(obj.userid).trim();
                                if (!seri && (obj?.seri || obj?.serial || obj?.serialNumber)) {
                                    seri = String(obj.seri || obj.serial || obj.serialNumber).trim();
                                }
                            } catch (_) {}
                        }
                    }
                } catch (_) {}
            };
            scanStore(window.localStorage);
            scanStore(window.sessionStorage);
            return { userid, seri };
        };

        const fetchSmartCaCredentialsFromVnEdu = async () => {
            const pickDeep = (obj, found = { userid: '', seri: '' }) => {
                if (!obj || typeof obj !== 'object') return found;
                if (Array.isArray(obj)) {
                    for (const item of obj) pickDeep(item, found);
                    return found;
                }
                for (const [k, v] of Object.entries(obj)) {
                    if (v && typeof v === 'object') {
                        pickDeep(v, found);
                    } else if (v !== null && v !== undefined) {
                        const s = String(v).trim();
                        if (!s) continue;
                        const kl = k.toLowerCase();
                        // TUYỆT ĐỐI không nhận nhầm my_user_id của vnEdu làm Tài khoản SmartCA (CCCD 12 số)!
                        const isVnEduInternalUid = (s === String(uid));
                        if (!isVnEduInternalUid) {
                            if (/^0\d{11}$/.test(s) && !/id_truong|school|lop|folder|file/.test(kl)) {
                                found.userid = s;
                            } else if (!found.userid && /^(?:userid|user_id_smartca|smartca_user|smartca_id|cccd|cmnd|mst|so_cccd|so_dinh_danh|ma_thue_bao|thue_bao|username_smartca)$/.test(kl)) {
                                found.userid = s;
                            }
                        }
                        if (!found.seri && (
                            /^(?:seri|serial|serial_number|serialnumber|cert_serial|serial_cts|so_seri|credential_id|tai_khoan_ky_so)$/.test(kl)
                            || (/^[0-9a-f]{24,64}$/i.test(s) && !/token|hash|sign|session/.test(kl))
                        )) {
                            found.seri = s;
                        }
                    }
                }
                return found;
            };

            const variants = [
                `call=app.kyso.serv.base.checkCredentials&type=smartca&app_nam_hoc=${year}&my_token=${encodeURIComponent(token)}`,
                `call=app.kyso.serv.base.checkCredentials&type=1&app_nam_hoc=${year}&my_token=${encodeURIComponent(token)}`,
                `call=app.kyso.serv.base.checkCredentials&type=2&app_nam_hoc=${year}&my_token=${encodeURIComponent(token)}`,
                `call=app.kyso.serv.base.checkCredentials&app_nam_hoc=${year}&my_token=${encodeURIComponent(token)}`
            ];
            for (const q of variants) {
                try {
                    const postBody = new URLSearchParams({
                        my_token: token,
                        my_user_id: String(uid),
                        app_nam_hoc: year
                    });
                    const resp = await fetch(`${origin}/v5/?${q}`, {
                        method: 'POST',
                        credentials: 'include',
                        headers: {
                            'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                            'X-Requested-With': 'XMLHttpRequest'
                        },
                        body: postBody.toString()
                    });
                    if (!resp.ok) continue;
                    const txt = await resp.text();
                    let j = null;
                    try { j = JSON.parse(txt); } catch (_) {}
                    if (j) {
                        console.log('[VnEdu Tools - DNT] checkCredentials:', q, j);
                        const got = pickDeep(j);
                        if (got.userid || got.seri) return got;
                    }
                } catch (_) {}
            }
            return { userid: '', seri: '' };
        };

        const openTemplateKySoSmartCA = (fileMeta, smartCaCfg, onCloseCallback = null, silentBackground = false) => {
            const fid = String(fileMeta.id || '');
            const pdfSameOriginUrl = String(fileMeta.url_file || '').trim();
            const pdfObjUrl = String(fileMeta.url_obj || '').trim();
            const listFilePayload = JSON.stringify([{
                id: fid,
                version: String(fileMeta.version ?? '0'),
                itype: String(fileMeta.itype || 'pdf')
            }]);

            document.getElementById('vnedu-dnt-smartca-modal')?.remove();
            const iframeName = 'vnedu_dnt_smartca_frame_' + Date.now();

            const scOverlay = document.createElement('div');
            scOverlay.id = 'vnedu-dnt-smartca-modal';
            scOverlay.style.cssText = silentBackground
                ? 'position:fixed;left:-10000px;top:0;width:1100px;height:900px;opacity:0;pointer-events:none;z-index:-1;display:flex;align-items:center;justify-content:center;'
                : 'position:fixed;inset:0;background:rgba(15,23,42,0.72);z-index:2147483647;display:flex;align-items:center;justify-content:center;padding:14px;font-family:"Segoe UI",Arial,sans-serif;';

            const scCard = document.createElement('div');
            scCard.style.cssText = 'background:#ffffff;border-radius:10px;width:97vw;height:94vh;display:flex;flex-direction:column;box-shadow:0 24px 60px rgba(0,0,0,0.48);overflow:hidden;border:2px solid #2563eb;';

            const scEsc = (s) => String(s ?? '').replace(/[&<>"']/g, m => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[m]));
            scCard.innerHTML = `
                <div style="display:flex;align-items:center;justify-content:space-between;padding:8px 14px;background:linear-gradient(135deg,#1d4ed8,#2563eb);color:#fff;gap:10px;flex-shrink:0;">
                    <div style="min-width:0;font-size:13.5px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">✍️ Ký số SmartCA — ${scEsc(fileMeta.name || ('Tệp ID ' + fid))}</div>
                    <div style="display:flex;align-items:center;gap:8px;flex-shrink:0;">
                        <span id="vnedu-dnt-smartca-status" style="font-size:12px;color:#e0f2fe;font-weight:600;"></span>
                        <button type="button" id="vnedu-dnt-smartca-autoplace" style="background:#059669;color:#fff;border:none;padding:5px 11px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12.5px;" title="Tự tìm tên của bạn trên PDF và đặt chữ ký ngay phía trên">🎯 Tự đặt chữ ký</button>
                        <button type="button" id="vnedu-dnt-smartca-close" style="background:#dc2626;color:#fff;border:none;padding:5px 12px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12.5px;">✕ Đóng &amp; Cập nhật</button>
                    </div>
                </div>
                <iframe name="${iframeName}" id="${iframeName}" style="flex:1;width:100%;height:100%;border:none;background:#f8fafc;"></iframe>
            `;
            scOverlay.appendChild(scCard);
            document.body.appendChild(scOverlay);

            const iframeEl = scCard.querySelector(`#${iframeName}`);
            const statusEl = scCard.querySelector('#vnedu-dnt-smartca-status');
            const autoPlaceBtn = scCard.querySelector('#vnedu-dnt-smartca-autoplace');

            const relayLbgSignStatus = (txt, done = false, isError = false) => {
                try {
                    if (typeof chrome !== 'undefined' && chrome.runtime && chrome.runtime.sendMessage) {
                        chrome.runtime.sendMessage({
                            action: 'KYSO_LBG_SIGN_STATUS',
                            fileId: fid,
                            folderId,
                            status: String(txt || ''),
                            done: done === true,
                            isError: isError === true
                        }, () => {});
                    }
                } catch (_) {}
            };
            const setScStatus = (txt) => {
                if (statusEl) statusEl.textContent = txt;
                if (silentBackground) relayLbgSignStatus(txt, false, false);
            };

            const injectHelperIntoSmartCaFrame = () => {
                return new Promise((resolve) => {
                    try {
                        const iDoc = iframeEl?.contentDocument;
                        const iWin = iframeEl?.contentWindow;
                        if (!iDoc || !iWin) return resolve(false);
                        const href = String(iWin.location?.href || '');
                        if (!href || href === 'about:blank') return resolve(false);
                        if (iDoc.getElementById('vnedu-dnt-smartca-helper-script')) return resolve(true);
                        const sc = iDoc.createElement('script');
                        sc.id = 'vnedu-dnt-smartca-helper-script';
                        sc.src = chrome.runtime.getURL('scripts/smartca-autoplace.js');
                        sc.onload = () => resolve(true);
                        sc.onerror = () => resolve(false);
                        (iDoc.head || iDoc.documentElement).appendChild(sc);
                    } catch (_) {
                        resolve(false);
                    }
                });
            };

            const showSmartCaConfirmModal = (destroyArgs = []) => {
                document.getElementById('vnedu-dnt-smartca-confirm')?.remove();
                const cfOverlay = document.createElement('div');
                cfOverlay.id = 'vnedu-dnt-smartca-confirm';
                cfOverlay.style.cssText = 'position:fixed;inset:0;background:rgba(15,23,42,0.62);z-index:2147483647;display:flex;align-items:center;justify-content:center;padding:20px;font-family:"Segoe UI",Arial,sans-serif;';

                const cfBox = document.createElement('div');
                cfBox.style.cssText = 'background:#ffffff;border-radius:10px;width:420px;max-width:92vw;box-shadow:0 20px 50px rgba(0,0,0,0.42);overflow:hidden;border:2px solid #2563eb;';
                cfBox.innerHTML = `
                    <div style="padding:10px 14px;background:linear-gradient(135deg,#1d4ed8,#2563eb);color:#fff;font-weight:700;font-size:14px;display:flex;align-items:center;justify-content:space-between;gap:8px;">
                        <span>📱 Chờ xác nhận trên SmartCA</span>
                        <button type="button" id="vnedu-dnt-cf-x" title="Đóng" style="background:rgba(255,255,255,0.18);color:#fff;border:none;width:24px;height:24px;border-radius:50%;cursor:pointer;font-weight:700;font-size:13px;line-height:1;">✕</button>
                    </div>
                    <div style="padding:18px 18px 20px 18px;text-align:center;font-size:13.5px;color:#1e293b;line-height:1.55;">
                        <div>Vui lòng mở ứng dụng <b>VNPT SmartCA</b> trên điện thoại để xác nhận ký số.</div>
                        <div id="vnedu-dnt-cf-status" style="margin-top:10px;font-size:12.5px;font-weight:600;color:#1d4ed8;">🔄 Đang mở VNPT SmartCA &amp; chờ xác nhận...</div>
                        <button type="button" id="vnedu-dnt-cf-open-smartca" style="margin-top:12px;background:#2563eb;color:#fff;border:none;padding:8px 16px;border-radius:8px;cursor:pointer;font-weight:700;font-size:13px;">📱 Mở VNPT SmartCA</button>
                    </div>
                `;
                cfOverlay.appendChild(cfBox);
                if (!silentBackground) {
                    document.body.appendChild(cfOverlay);
                } else {
                    relayLbgSignStatus('📱 Đang mở VNPT SmartCA & chờ xác nhận...', false, false);
                }

                const closeXBtn = cfBox.querySelector('#vnedu-dnt-cf-x');
                const cfStatus = cfBox.querySelector('#vnedu-dnt-cf-status');
                const openSmartCaBtn = cfBox.querySelector('#vnedu-dnt-cf-open-smartca');
                const triggerOpenSmartCaApp = () => {
                    try {
                        if (typeof chrome !== 'undefined' && chrome.runtime && chrome.runtime.sendMessage) {
                            chrome.runtime.sendMessage({ action: 'MOBILE_OPEN_SMARTCA_APP' }, () => {});
                        }
                    } catch (_) {}
                };
                if (openSmartCaBtn) openSmartCaBtn.addEventListener('click', triggerOpenSmartCaApp);
                setTimeout(triggerOpenSmartCaApp, 350);

                let pollTimer = null;
                let isClosed = false;
                let isChecking = false;
                let pollCount = 0;
                const MAX_POLLS = 45; // ~90 giây (mỗi 2 giây)
                let initialSignedCount = -1;

                const countRealSigned = (hRows) => {
                    if (!Array.isArray(hRows)) return 0;
                    return hRows.filter(h => {
                        const verRaw = h.version ?? h.phien_ban ?? h.ver ?? '';
                        const verNum = verRaw !== '' && /^\d+$/.test(String(verRaw).trim()) ? parseInt(String(verRaw).trim(), 10) : -1;
                        const sNote = String(h.ghi_chu || h.note || h.hanh_dong || '').trim();
                        const sSeri = String(h.tai_khoan_ky_so || h.seri || h.serial || '').trim();
                        const sSys = String(h.he_thong_ky_so || '').trim();
                        const isDef = (verNum === 0) || /phiên\s*bản\s*mặc\s*định/i.test(sNote);
                        const isDel = /đã\s*xóa|xóa\s*phiên\s*bản|hủy/i.test(sNote);
                        return !isDef && !isDel && (verNum > 0 || Boolean(sSeri) || Boolean(sSys) || /ký\s*số\s*thành\s*công/i.test(sNote));
                    }).length;
                };

                const stopPolling = () => {
                    if (pollTimer) { clearTimeout(pollTimer); pollTimer = null; }
                };

                const closeAndRefresh = () => {
                    isClosed = true;
                    stopPolling();
                    cfOverlay.remove();
                    if (typeof onCloseCallback === 'function') onCloseCallback();
                };

                closeXBtn.addEventListener('click', closeAndRefresh);

                const runCheckOnce = async () => {
                    if (isClosed || isChecking) return;
                    isChecking = true;
                    stopPolling();
                    try {
                        if (initialSignedCount < 0) {
                            try {
                                const initHist = await fetchFileHistory(fid);
                                initialSignedCount = countRealSigned(initHist);
                            } catch (_) { initialSignedCount = 0; }
                        }

                        const checkUrl = `${origin}/v5/?call=app.kyso.serv.file.checkFileKySo&app_nam_hoc=${year}&my_token=${encodeURIComponent(token)}`;
                        const checkParams = new URLSearchParams({
                            my_token: token,
                            my_user_id: String(uid),
                            app_nam_hoc: year,
                            id: String(fid)
                        });
                        const resp = await fetch(checkUrl, {
                            method: 'POST',
                            credentials: 'include',
                            headers: {
                                'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                                'X-Requested-With': 'XMLHttpRequest'
                            },
                            body: checkParams.toString()
                        });
                        const txt = await resp.text();
                        let j = null;
                        try { j = JSON.parse(txt); } catch (_) {}

                        let getRes = null;
                        try { getRes = await callSignFileKySo(fid); } catch (_) {}
                        const fArr = Array.isArray(getRes?.parsed?.data?.data) ? getRes.parsed.data.data : [];
                        const waitConfirm = String(fArr[0]?.wait_confirm ?? '0');

                        let curSignedCount = initialSignedCount;
                        try {
                            const hNow = await fetchFileHistory(fid);
                            curSignedCount = countRealSigned(hNow);
                        } catch (_) {}

                        const checkOk = resp.ok && !(j && (j.success === false || j.ok === false));
                        if (checkOk && waitConfirm !== '1' && curSignedCount > initialSignedCount) {
                            cfStatus.style.color = '#047857';
                            cfStatus.textContent = '✅ Đã xác nhận trên SmartCA & tải file ký số thành công!';
                            if (silentBackground) relayLbgSignStatus('✅ Đã ký số SmartCA thành công!', true, false);
                            try {
                                if (typeof chrome !== 'undefined' && chrome.runtime && chrome.runtime.sendMessage) {
                                    chrome.runtime.sendMessage({ action: 'MOBILE_BRING_APP_TO_FOREGROUND' }, () => {});
                                }
                            } catch (_) {}
                            setTimeout(closeAndRefresh, 650);
                            return;
                        }

                        pollCount++;
                        if (pollCount < MAX_POLLS && !isClosed) {
                            const remSec = Math.max(0, (MAX_POLLS - pollCount) * 2);
                            cfStatus.style.color = '#1d4ed8';
                            cfStatus.textContent = `🔄 Đang chờ xác nhận trên SmartCA... (còn ${remSec}s)`;
                            if (silentBackground) relayLbgSignStatus(`🔄 Đang chờ xác nhận trên SmartCA... (còn ${remSec}s)`, false, false);
                            pollTimer = setTimeout(() => runCheckOnce(), 2000);
                        } else if (!isClosed) {
                            cfStatus.style.color = '#b45309';
                            cfStatus.textContent = '⏱️ Đã hết 90 giây chờ xác nhận trên SmartCA.';
                            if (silentBackground) relayLbgSignStatus('⏱️ Đã hết 90 giây chờ xác nhận trên SmartCA.', true, true);
                        }
                    } catch (err) {
                        if (!isClosed) {
                            cfStatus.style.color = '#dc2626';
                            cfStatus.textContent = '❌ Lỗi kiểm tra: ' + (err?.message || 'Không kết nối được');
                            if (pollCount < MAX_POLLS) {
                                pollCount++;
                                pollTimer = setTimeout(() => runCheckOnce(), 2000);
                            }
                        }
                    } finally {
                        isChecking = false;
                    }
                };

                pollTimer = setTimeout(() => runCheckOnce(), 2000);
            };

            const onSmartCaMsg = (e) => {
                if (!e.data) return;
                if (e.data.type === 'VNEDU_DNT_AUTOPLACE_RESULT') {
                    if (e.data.msg) setScStatus(e.data.msg);
                } else if (e.data.type === 'VNEDU_DNT_KYSO_FINISHED') {
                    setScStatus('📱 Đã gửi lệnh ký về App SmartCA — hãy xác nhận trên điện thoại...');
                    window.removeEventListener('message', onSmartCaMsg);
                    scOverlay.remove();
                    showSmartCaConfirmModal(e.data.args || []);
                }
            };
            window.addEventListener('message', onSmartCaMsg);

            let cachedPdfBase64 = '';
            const fetchPdfBase64ViaBg = async () => {
                if (cachedPdfBase64) return cachedPdfBase64;
                if (!pdfObjUrl || typeof chrome === 'undefined' || !chrome.runtime?.sendMessage) return '';
                return await new Promise((resolve) => {
                    chrome.runtime.sendMessage({ action: 'FETCH_PDF_BASE64', url: pdfObjUrl }, (res) => {
                        if (!chrome.runtime.lastError && res?.ok && res.base64) {
                            cachedPdfBase64 = res.base64;
                            resolve(res.base64);
                        } else {
                            resolve('');
                        }
                    });
                });
            };

            const autoPlaceSignatureByName = async (clickFinishAfter = false) => {
                if (!myFullName) {
                    setScStatus('⚠️ Không rõ họ tên giáo viên để tìm vị trí ký.');
                    return false;
                }
                const ready = await injectHelperIntoSmartCaFrame();
                if (!ready || !iframeEl?.contentWindow) {
                    setScStatus('⏳ Khung ký số đang tải, vui lòng đợi thêm 1 giây rồi bấm lại.');
                    return false;
                }
                setScStatus('📥 Đang nạp dữ liệu PDF để dò vị trí ký...');
                const pdfBase64 = await fetchPdfBase64ViaBg();
                iframeEl.contentWindow.postMessage({
                    type: 'VNEDU_DNT_AUTOPLACE_SIG',
                    teacherName: myFullName,
                    pdfUrl: pdfSameOriginUrl,
                    pdfObjUrl: pdfObjUrl,
                    pdfBase64,
                    clickFinish: clickFinishAfter === true
                }, '*');
                return true;
            };

            autoPlaceBtn.addEventListener('click', () => autoPlaceSignatureByName(false));

            let hasTriggeredInitialAutoPlace = false;
            iframeEl.addEventListener('load', () => {
                try {
                    const href = String(iframeEl.contentWindow?.location?.href || '');
                    if (!href || href === 'about:blank') return;
                } catch (_) {}
                if (hasTriggeredInitialAutoPlace) return;
                hasTriggeredInitialAutoPlace = true;
                setScStatus('⏳ Đang tải trang PDF ký số...');
                setTimeout(() => { autoPlaceSignatureByName(silentBackground); }, 800);
            });

            const closeModal = () => {
                window.removeEventListener('message', onSmartCaMsg);
                scOverlay.remove();
                if (typeof onCloseCallback === 'function') onCloseCallback();
            };
            scCard.querySelector('#vnedu-dnt-smartca-close').addEventListener('click', closeModal);

            const form = document.createElement('form');
            form.method = 'POST';
            form.action = `${origin}/v5/?call=app.kyso.serv.file.templateKySoSmartCA`;
            form.target = iframeName;
            form.style.display = 'none';
            const fields = {
                my_token: token,
                id: fid,
                list_file: listFilePayload,
                src: '',
                nam_hoc: year,
                userid: String(smartCaCfg?.userid || '').trim(),
                seri: String(smartCaCfg?.seri || '').trim(),
                roleUserKs: '1'
            };
            Object.entries(fields).forEach(([k, v]) => {
                const inp = document.createElement('input');
                inp.type = 'hidden';
                inp.name = k;
                inp.value = v;
                form.appendChild(inp);
            });
            document.body.appendChild(form);
            form.submit();
            setTimeout(() => form.remove(), 1500);
        };

        const mode = String(options.mode || 'modal').trim();

        const summarizeHistory = (histRows, autoLearnSeriCb = null) => {
            if (!Array.isArray(histRows) || histRows.length === 0) {
                return { userSigned: false, signers: [], hasAnySigned: false, tip: '' };
            }
            const signers = [];
            const seen = new Set();
            let userSigned = false;
            const tipLines = [];
            for (const h of histRows) {
                const verRaw = h.version ?? h.phien_ban ?? h.ver ?? '';
                const verNum = verRaw !== '' && /^\d+$/.test(String(verRaw).trim()) ? parseInt(String(verRaw).trim(), 10) : -1;
                const sName = String(
                    h.ten_nguoi_ky || h.nguoi_ky || h.full_name || h.fullname || h.ho_ten ||
                    h.ten_giao_vien || h.giao_vien || h.user_name || h.ten_gv || h.ten_nguoi_thuc_hien || h.created_by_name || h.nguoi_tao || ''
                ).replace(/<[^>]+>/g, '').trim();
                const sNote = String(h.ghi_chu || h.note || h.hanh_dong || h.action || h.noi_dung || h.mo_ta || h.trang_thai || '').replace(/<[^>]+>/g, '').trim();
                const sSeri = String(h.tai_khoan_ky_so || h.seri || h.serial || h.serial_number || h.cert_serial || '').trim();
                const sSys = String(h.he_thong_ky_so || h.system || h.provider || '').trim();
                const sTime = String(h.thoi_gian_ky || h.ngay_ky || h.thoi_gian || h.created_at || h.ngay_tao || h.date || '').trim();
                const sUid = String(h.user_id ?? h.nguoi_ky_id ?? h.created_by ?? '').trim();
                const isDefaultVer = (verNum === 0) || /phiên\s*bản\s*mặc\s*định/i.test(sNote);
                const isDeleted = /đã\s*xóa|xóa\s*phiên\s*bản|hủy/i.test(sNote);
                const isRealSigned = !isDefaultVer && !isDeleted && (
                    verNum > 0 || Boolean(sSeri) || Boolean(sSys) || /ký\s*số\s*thành\s*công|đã\s*ký/i.test(sNote)
                );
                if (sName || sNote) {
                    const verLbl = verNum >= 0 ? `v${verNum}` : '';
                    tipLines.push([verLbl, sName, sSys, sTime, sNote].filter(Boolean).join(' • '));
                }
                if (isRealSigned) {
                    const isMe = (sUid && sUid === String(uid)) || (myNameNorm && sName && normVnStr(sName).includes(myNameNorm));
                    if (isMe) {
                        userSigned = true;
                        if (sSeri && typeof autoLearnSeriCb === 'function') autoLearnSeriCb(sSeri);
                    }
                    if (sName && !seen.has(sName)) {
                        seen.add(sName);
                        signers.push(sName);
                    }
                }
            }
            return {
                userSigned,
                signers,
                hasAnySigned: userSigned || signers.length > 0,
                tip: tipLines.join('\n')
            };
        };

        if (mode === 'delete') {
            const fid = String(options.fileId || '').trim();
            if (!fid) return { ok: false, error: 'Thiếu ID tệp cần xoá.' };
            try {
                const numId = /^\d+$/.test(fid) ? Number(fid) : fid;
                const delUrl = `${origin}/v5/?call=app.kyso.serv.file.delete&app_nam_hoc=${year}&my_token=${encodeURIComponent(token)}`;
                const delBody = new URLSearchParams({
                    my_token: token,
                    my_user_id: String(uid),
                    app_nam_hoc: year,
                    list_id: JSON.stringify([numId]),
                    folder_id: folderId
                });
                const dResp = await fetch(delUrl, {
                    method: 'POST',
                    credentials: 'include',
                    headers: {
                        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                        'X-Requested-With': 'XMLHttpRequest'
                    },
                    body: delBody.toString()
                });
                const dTxt = await dResp.text();
                let dJson = null;
                try { dJson = JSON.parse(dTxt); } catch (_) {}
                if (dResp.ok && !(dJson && (dJson.success === false || dJson.ok === false || dJson.error))) {
                    return { ok: true, fileId: fid, msg: dJson?.msg || 'Đã xoá tệp thành công.' };
                }
                return { ok: false, error: dJson?.msg || dJson?.message || dJson?.error || `Xoá thất bại (HTTP ${dResp.status})` };
            } catch (err) {
                return { ok: false, error: err?.message || 'Lỗi xoá tệp.' };
            }
        }

        if (mode === 'list') {
            try {
                const data = await fetchList();
                const detectedSc = detectSmartCaFromBrowser();
                const savedSc = st.kySoSmartCaConfig || {};
                let scUid = (savedSc.userid && String(savedSc.userid).trim() !== String(uid)) ? String(savedSc.userid).trim() : '';
                if (!scUid && detectedSc.userid && String(detectedSc.userid).trim() !== String(uid)) scUid = String(detectedSc.userid).trim();
                let scSeri = String(savedSc.seri || detectedSc.seri || '').trim();
                if (!scUid || !scSeri) {
                    const fromApi = await fetchSmartCaCredentialsFromVnEdu();
                    if (!scUid && fromApi.userid) scUid = fromApi.userid;
                    if (!scSeri && fromApi.seri) scSeri = fromApi.seri;
                }

                const items = (data.rows || []).map((r) => {
                    const fileId = String(r?.id ?? r?.file_id ?? r?.ho_so_id ?? '').trim();
                    const name = String(r.ten_file || r.file_name || r.ten_ho_so || r.ten || r.name || r.title || '(Không tên)').trim();
                    const rawUrl = String(r.url || r.file_url || r.link || r.path_file || '').trim();
                    const safeUrl = rawUrl && /^https?:\/\//i.test(rawUrl) ? rawUrl : (rawUrl && rawUrl.startsWith('/') ? `${origin}${rawUrl}` : '');
                    return { id: fileId, name, safeUrl, userSigned: false, signers: [], hasAnySigned: false, tip: '' };
                });

                let cursor = 0;
                const worker = async () => {
                    while (cursor < items.length) {
                        const it = items[cursor++];
                        if (!it.id) continue;
                        try {
                            const hRows = await fetchFileHistory(it.id);
                            const sum = summarizeHistory(hRows, (learnedSeri) => {
                                if (!scSeri && learnedSeri) scSeri = learnedSeri;
                            });
                            it.userSigned = sum.userSigned;
                            it.signers = sum.signers;
                            it.hasAnySigned = sum.hasAnySigned;
                            it.tip = sum.tip;
                        } catch (_) {}
                    }
                };
                await Promise.all(Array.from({ length: Math.min(6, items.length) }, worker));

                if (scUid || scSeri) {
                    safeStorageSet({ kySoSmartCaConfig: { userid: scUid, seri: scSeri } });
                }

                return {
                    ok: true,
                    folderId,
                    folderPath,
                    count: items.length,
                    total: data.total,
                    smartCa: { userid: scUid, seri: scSeri },
                    files: items
                };
            } catch (err) {
                return { ok: false, error: err?.message || 'Lỗi tải danh sách hồ sơ trong thư mục.' };
            }
        }

        if (mode === 'sign') {
            const fid = String(options.fileId || '').trim();
            if (!fid) return { ok: false, error: 'Thiếu ID tệp cần ký.' };
            try {
                const res = await callSignFileKySo(fid);
                const fileList = Array.isArray(res.parsed?.data?.data)
                    ? res.parsed.data.data
                    : (Array.isArray(res.parsed?.data) ? res.parsed.data : []);
                const fileMeta = fileList[0] || { id: fid, version: '0', itype: 'pdf' };
                if (!(res.ok && res.parsed?.success !== false)) {
                    return { ok: false, error: res.parsed?.msg || res.parsed?.message || res.parsed?.error || `Lỗi tải thông tin ký số (HTTP ${res.status})` };
                }
                const savedSc = st.kySoSmartCaConfig || {};
                const detSc = detectSmartCaFromBrowser();
                let scUid = String(options.userid || savedSc.userid || detSc.userid || '').trim();
                if (scUid === String(uid)) scUid = '';
                let scSeri = String(options.seri || savedSc.seri || detSc.seri || '').trim();
                if (!scUid || !scSeri) {
                    const fromApi = await fetchSmartCaCredentialsFromVnEdu();
                    if (!scUid && fromApi.userid) scUid = fromApi.userid;
                    if (!scSeri && fromApi.seri) scSeri = fromApi.seri;
                }
                if (!scUid || !scSeri) {
                    return { ok: false, needSmartCa: true, error: 'Thiếu Tài khoản SmartCA (CCCD) hoặc Serial CTS — hãy nhập ở mục SmartCA rồi bấm Ký số lại.' };
                }
                safeStorageSet({ kySoSmartCaConfig: { userid: scUid, seri: scSeri } });
                openTemplateKySoSmartCA(fileMeta, { userid: scUid, seri: scSeri }, () => {
                    try {
                        if (typeof chrome !== 'undefined' && chrome.runtime && chrome.runtime.sendMessage) {
                            chrome.runtime.sendMessage({ action: 'KYSO_FOLDER_FILE_SIGNED', fileId: fid, folderId }, () => {});
                        }
                    } catch (_) {}
                }, true);
                return { ok: true, fileId: fid, name: fileMeta.name || ('ID ' + fid) };
            } catch (err) {
                return { ok: false, error: err?.message || 'Lỗi mở giao diện ký số SmartCA.' };
            }
        }

        if (mode === 'preview') {
            const fid = String(options.fileId || '').trim();
            if (!fid) return { ok: false, error: 'Thiếu ID tệp để xem nhanh.' };
            const fname = String(options.fileName || ('ID ' + fid));
            const furl = String(options.fallbackUrl || '');
            if (options.resolveOnly) {
                try {
                    const res = await callSignFileKySo(fid);
                    const fileList = Array.isArray(res.parsed?.data?.data) ? res.parsed.data.data : (Array.isArray(res.parsed?.data) ? res.parsed.data : []);
                    const fm = fileList[0] || {};
                    const objUrl = String(fm.url_obj || '').trim();
                    const fileUrl = String(fm.url_file || furl || '').trim();
                    const fetchTargetUrl = objUrl || fileUrl;
                    return {
                        ok: !!fetchTargetUrl,
                        fileId: fid,
                        name: String(fm.name || fname),
                        objUrl,
                        fileUrl,
                        fetchTargetUrl,
                        error: fetchTargetUrl ? '' : 'Không tìm thấy đường dẫn PDF của hồ sơ này.'
                    };
                } catch (err) {
                    if (furl) {
                        return { ok: true, fileId: fid, name: fname, objUrl: '', fileUrl: furl, fetchTargetUrl: furl };
                    }
                    return { ok: false, error: err?.message || 'Lỗi lấy đường dẫn PDF.' };
                }
            }
            const doc = document;
            const esc = (x) => String(x ?? '').replace(/[&<>"']/g, m => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[m]));
            doc.getElementById('vnedu-dnt-pdf-preview-modal')?.remove();
            const pvOverlay = doc.createElement('div');
            pvOverlay.id = 'vnedu-dnt-pdf-preview-modal';
            pvOverlay.style.cssText = 'position:fixed;inset:0;background:rgba(15,23,42,0.72);z-index:2147483647;display:flex;align-items:center;justify-content:center;padding:12px;font-family:"Segoe UI",Arial,sans-serif;';
            const pvCard = doc.createElement('div');
            pvCard.style.cssText = 'background:#ffffff;border-radius:10px;width:96vw;height:92vh;display:flex;flex-direction:column;box-shadow:0 24px 60px rgba(0,0,0,0.48);overflow:hidden;border:2px solid #0284c7;';
            pvCard.innerHTML = `
                <div style="display:flex;align-items:center;justify-content:space-between;padding:8px 12px;background:linear-gradient(135deg,#0369a1,#0284c7);color:#fff;gap:8px;flex-shrink:0;">
                    <div style="min-width:0;flex:1;font-size:13px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">📄 ${esc(fname)}</div>
                    <button type="button" id="vnedu-dnt-pv-share" style="display:none;background:#10b981;color:#fff;border:none;padding:5px 10px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12px;flex-shrink:0;">📤 Tải / Chia sẻ</button>
                    <button type="button" id="vnedu-dnt-pv-close" style="background:#dc2626;color:#fff;border:none;padding:5px 11px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12px;flex-shrink:0;">✕ Đóng</button>
                </div>
                <div id="vnedu-dnt-pv-loading" style="padding:18px;text-align:center;font-size:13px;color:#475569;font-weight:600;">⏳ Đang tải file PDF...</div>
                <div id="vnedu-dnt-pv-pages" style="display:none;flex:1;overflow:auto;-webkit-overflow-scrolling:touch;background:#334155;padding:10px;text-align:center;"></div>
                <iframe id="vnedu-dnt-pv-iframe" style="display:none;flex:1;width:100%;height:100%;border:none;background:#525659;"></iframe>
            `;
            pvOverlay.appendChild(pvCard);
            doc.body.appendChild(pvOverlay);
            let blobUrlToRevoke = '';
            let loadedPdfBytes = null;
            const closePv = () => {
                safeRevokeObjectURL(blobUrlToRevoke);
                pvOverlay.remove();
            };
            pvOverlay.addEventListener('click', (ev) => { if (ev.target === pvOverlay) closePv(); });
            pvCard.querySelector('#vnedu-dnt-pv-close').addEventListener('click', closePv);
            const shareBtn = pvCard.querySelector('#vnedu-dnt-pv-share');
            if (shareBtn) {
                shareBtn.addEventListener('click', async () => {
                    if (!loadedPdfBytes) return;
                    const safeName = (fname && fname.toLowerCase().endsWith('.pdf')) ? fname : ((fname || 'HoSo_LBG') + '.pdf');
                    if (typeof window.__dntShareFile === 'function') {
                        await window.__dntShareFile(loadedPdfBytes, safeName, 'application/pdf');
                    }
                });
            }
            const loadEl = pvCard.querySelector('#vnedu-dnt-pv-loading');
            const pagesEl = pvCard.querySelector('#vnedu-dnt-pv-pages');
            const ifrEl = pvCard.querySelector('#vnedu-dnt-pv-iframe');
            (async () => {
                try {
                    const res = await callSignFileKySo(fid);
                    const fileList = Array.isArray(res.parsed?.data?.data) ? res.parsed.data.data : (Array.isArray(res.parsed?.data) ? res.parsed.data : []);
                    const fm = fileList[0] || {};
                    const objUrl = String(fm.url_obj || '').trim();
                    const fileUrl = String(fm.url_file || furl || '').trim();
                    const fetchTargetUrl = objUrl || fileUrl;
                    let shown = false;
                    if (fetchTargetUrl && typeof chrome !== 'undefined' && chrome.runtime?.sendMessage) {
                        const b64Res = await new Promise((resolve) => {
                            chrome.runtime.sendMessage({ action: 'FETCH_PDF_BASE64', url: fetchTargetUrl }, (r) => {
                                resolve(!chrome.runtime.lastError && r?.ok && r.base64 ? r.base64 : '');
                            });
                        });
                        if (b64Res) {
                            const bin = atob(b64Res);
                            const u8 = new Uint8Array(bin.length);
                            for (let i = 0; i < bin.length; i++) u8[i] = bin.charCodeAt(i);
                            loadedPdfBytes = u8;
                            if (shareBtn && typeof window.__dntShareFile === 'function') {
                                shareBtn.style.display = 'inline-block';
                            }
                            // Ưu tiên render trang PDF trực tiếp bằng Android PdfRenderer (hiển thị sắc nét ngay trên điện thoại)
                            const renderRes = await new Promise((resolve) => {
                                chrome.runtime.sendMessage({ action: 'RENDER_PDF_PAGES', base64: b64Res, maxPages: 15 }, (r) => {
                                    resolve(!chrome.runtime.lastError && r?.ok && Array.isArray(r.pages) && r.pages.length > 0 ? r : null);
                                });
                            });
                            if (renderRes && pagesEl) {
                                pagesEl.innerHTML = renderRes.pages.map((src, idx) =>
                                    `<div style="margin-bottom:10px;"><div style="font-size:11px;color:#cbd5e1;margin-bottom:4px;">Trang ${idx + 1}/${renderRes.pageCount || renderRes.pages.length}</div><img src="${src}" style="width:100%;max-width:100%;height:auto;border-radius:6px;box-shadow:0 3px 12px rgba(0,0,0,0.3);background:#fff;display:block;margin:0 auto;"></div>`
                                ).join('');
                                pagesEl.style.display = 'block';
                                loadEl.style.display = 'none';
                                shown = true;
                            } else {
                                blobUrlToRevoke = safeCreateObjectURL(new Blob([u8], { type: 'application/pdf' }));
                                if (blobUrlToRevoke) {
                                    ifrEl.src = blobUrlToRevoke;
                                    ifrEl.style.display = 'block';
                                    loadEl.style.display = 'none';
                                    shown = true;
                                }
                            }
                        }
                    }
                    if (!shown && fileUrl) {
                        ifrEl.src = fileUrl;
                        ifrEl.style.display = 'block';
                        loadEl.style.display = 'none';
                        shown = true;
                    }
                    if (!shown) {
                        loadEl.style.color = '#dc2626';
                        loadEl.textContent = '❌ Không tìm thấy đường dẫn file PDF.';
                    }
                } catch (err) {
                    loadEl.style.color = '#dc2626';
                    loadEl.textContent = '❌ Lỗi tải PDF: ' + (err?.message || 'Không xác định');
                }
            })();
            return { ok: true, fileId: fid };
        }

        try {
            const data = await fetchList();
            const doc = document;
            doc.getElementById('vnedu-dnt-kyso-files-modal')?.remove();

            const esc = (s) => String(s ?? '').replace(/[&<>"']/g, m => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[m]));

            const overlay = doc.createElement('div');
            overlay.id = 'vnedu-dnt-kyso-files-modal';
            overlay.style.cssText = 'position:fixed;inset:0;background:rgba(15,23,42,0.58);z-index:2147483647;display:flex;align-items:center;justify-content:center;padding:24px;font-family:"Segoe UI",Arial,sans-serif;';

            const card = doc.createElement('div');
            card.style.cssText = 'background:#ffffff;border-radius:10px;width:95vw;max-width:1180px;max-height:88vh;display:flex;flex-direction:column;box-shadow:0 20px 50px rgba(0,0,0,0.38);overflow:hidden;border:2px solid #6d28d9;';

            const getRowId = (r) => String(r?.id ?? r?.file_id ?? r?.ho_so_id ?? '').trim();

            const renderHistoryCellHtml = (histRows) => {
                if (!Array.isArray(histRows) || histRows.length === 0) {
                    return '<span style="display:inline-block;padding:2px 8px;border-radius:999px;font-size:11.5px;font-weight:700;background:#fef3c7;color:#b45309;border:1px solid #fde68a;">⏳ Chưa ký</span>';
                }
                const signers = [];
                const seen = new Set();
                let userSigned = false;
                const tooltipLines = [];
                for (const h of histRows) {
                    const verRaw = h.version ?? h.phien_ban ?? h.ver ?? '';
                    const verNum = verRaw !== '' && /^\d+$/.test(String(verRaw).trim()) ? parseInt(String(verRaw).trim(), 10) : -1;
                    const sName = String(
                        h.ten_nguoi_ky || h.nguoi_ky || h.full_name || h.fullname || h.ho_ten ||
                        h.ten_giao_vien || h.giao_vien || h.user_name || h.ten_gv || h.ten_nguoi_thuc_hien || h.created_by_name || h.nguoi_tao || ''
                    ).replace(/<[^>]+>/g, '').trim();
                    const sNote = String(h.ghi_chu || h.note || h.hanh_dong || h.action || h.noi_dung || h.mo_ta || h.trang_thai || '').replace(/<[^>]+>/g, '').trim();
                    const sSeri = String(h.tai_khoan_ky_so || h.seri || h.serial || h.serial_number || h.cert_serial || '').trim();
                    const sSys = String(h.he_thong_ky_so || h.system || h.provider || '').trim();
                    const sTime = String(h.thoi_gian_ky || h.ngay_ky || h.thoi_gian || h.created_at || h.ngay_tao || h.date || '').trim();
                    const sUid = String(h.user_id ?? h.nguoi_ky_id ?? h.created_by ?? '').trim();

                    // Phiên bản 0 / "Phiên bản mặc định" là bản gốc mới tải lên -> CHƯA KÝ!
                    const isDefaultVer = (verNum === 0) || /phiên\s*bản\s*mặc\s*định/i.test(sNote);
                    const isDeleted = /đã\s*xóa|xóa\s*phiên\s*bản|hủy/i.test(sNote);
                    const isRealSigned = !isDefaultVer && !isDeleted && (
                        verNum > 0 || Boolean(sSeri) || Boolean(sSys) || /ký\s*số\s*thành\s*công|đã\s*ký/i.test(sNote)
                    );

                    if (sName || sNote) {
                        const verLbl = verNum >= 0 ? `v${verNum}` : '';
                        tooltipLines.push([verLbl, sName, sSys, sTime, sNote].filter(Boolean).join(' • '));
                    }

                    if (isRealSigned) {
                        const isMe = (sUid && sUid === String(uid)) || (myNameNorm && sName && normVnStr(sName).includes(myNameNorm));
                        if (isMe) {
                            userSigned = true;
                            // Tự học Serial CTS từ chính lịch sử đã ký của người dùng nếu ô seri đang trống!
                            if (sSeri && smartCaSeriInput && !smartCaSeriInput.value.trim()) {
                                smartCaSeriInput.value = sSeri;
                                persistSmartCa();
                            }
                        }
                        if (sName && !seen.has(sName)) {
                            seen.add(sName);
                            signers.push(sName);
                        }
                    }
                }
                const tipAttr = esc(tooltipLines.join('\n'));
                if (signers.length === 0 && !userSigned) {
                    return `<div title="${tipAttr}" style="cursor:help;"><span style="display:inline-block;padding:2px 7px;border-radius:999px;font-size:11px;font-weight:700;background:#fef3c7;color:#b45309;border:1px solid #fde68a;">⏳ Chưa ai ký</span></div>`;
                }
                const userBadge = userSigned
                    ? '<span style="display:inline-block;padding:2px 7px;border-radius:999px;font-size:11px;font-weight:700;background:#dcfce7;color:#15803d;border:1px solid #86efac;">✅ Bạn đã ký</span>'
                    : '<span style="display:inline-block;padding:2px 7px;border-radius:999px;font-size:11px;font-weight:700;background:#fee2e2;color:#b91c1c;border:1px solid #fca5a5;">⏳ Bạn chưa ký</span>';
                const namesHtml = signers.length > 0
                    ? `<div style="font-size:11.5px;color:#047857;font-weight:600;margin-top:2px;">🔑 ${esc(signers.join(', '))}</div>`
                    : '';
                return `<div title="${tipAttr}" style="cursor:help;">${userBadge}${namesHtml}</div>`;
            };

            const renderRowsHtml = (rows) => {
                if (!rows || rows.length === 0) {
                    return '<tr><td colspan="6" style="text-align:center;color:#64748b;padding:20px;">Thư mục này chưa có tệp hồ sơ nào.</td></tr>';
                }
                return rows.map((r, idx) => {
                    const fileId = getRowId(r);
                    const name = r.ten_file || r.file_name || r.ten_ho_so || r.ten || r.name || r.title || '(Không tên)';
                    const ngay = r.ngay_upload || r.upload_date || r.date_create || r.create_time || r.created_date || r.ngay_tao || r.created_at || r.ngay_gui || r.ngay_cap_nhat || r.thoi_gian || r.date || '—';
                    const nguoi = r.fullname || r.full_name || r.ten_nguoi_upload || r.nguoi_upload || r.user_create || r.created_by_name || r.ten_nguoi_tao || r.nguoi_tao || r.ho_ten || r.ten_gv || r.created_by || '—';
                    const rawUrl = r.url || r.file_url || r.link || r.path_file || '';
                    const safeUrl = rawUrl && /^https?:\/\//i.test(rawUrl) ? rawUrl : (rawUrl && rawUrl.startsWith('/') ? `${origin}${rawUrl}` : '');
                    const nameCell = `<a href="#" class="vnedu-kyso-preview-link" data-preview-id="${esc(fileId)}" data-preview-name="${esc(name)}" data-preview-url="${esc(safeUrl)}" style="color:#1d4ed8;font-weight:600;text-decoration:none;cursor:pointer;" title="Bấm để xem nhanh file PDF trong khung">📄 ${esc(name)}</a>`;
                    return `<tr style="border-bottom:1px solid #e2e8f0;" data-file-id="${esc(fileId)}">` +
                        `<td style="padding:7px 8px;text-align:center;color:#64748b;">${idx + 1}</td>` +
                        `<td style="padding:7px 8px;">${nameCell}</td>` +
                        `<td style="padding:7px 8px;text-align:center;white-space:nowrap;">` +
                            `<button type="button" class="vnedu-kyso-sign-btn" data-sign-id="${esc(fileId)}" style="background:#eff6ff;color:#1d4ed8;border:1.5px solid #93c5fd;min-width:108px;justify-content:center;padding:6px 14px;white-space:nowrap;border-radius:7px;cursor:pointer;font-weight:700;font-size:13.5px;display:inline-flex;align-items:center;gap:7px;box-shadow:0 1px 2px rgba(37,99,235,0.12);" title="Mở ký số SmartCA cho tệp này"><svg width="22" height="22" viewBox="0 0 32 32" fill="none" style="flex-shrink:0;vertical-align:middle;"><g transform="rotate(-14 15 17)"><rect x="5" y="9" width="14" height="17" rx="1.6" fill="#527aa0" stroke="#355573" stroke-width="1.2"/></g><g transform="rotate(-8 16 16)"><rect x="8.5" y="6.5" width="15" height="19" rx="1.5" fill="#ffffff" stroke="#94a3b8" stroke-width="1.2"/><path d="M11.5 11H18.5M11.5 14.5H17M11.5 18H16" stroke="#cbd5e1" stroke-width="1.3" stroke-linecap="round"/></g><path d="M23.2 5.2L26.2 6.8L19.6 19.4L16.6 17.8L23.2 5.2Z" fill="#527fa8" stroke="#2c4c6b" stroke-width="1.1" stroke-linejoin="round"/><path d="M24.2 3.3L27.2 4.9L26.2 6.8L23.2 5.2L24.2 3.3Z" fill="#c75c63" stroke="#8f363d" stroke-width="1"/><path d="M16.6 17.8L19.6 19.4L16.3 22.3L16.6 17.8Z" fill="#e8cfa8" stroke="#9a7b4f" stroke-width="0.9" stroke-linejoin="round"/><path d="M16.4 21.1L17.4 21.6L16.3 22.3L16.4 21.1Z" fill="#334155"/></svg><span>Ký số</span></button>` +
                        `</td>` +
                        `<td class="vnedu-kyso-hist-cell" data-hist-id="${esc(fileId)}" style="padding:7px 8px;">` +
                            `<span style="font-size:11.5px;color:#64748b;">⏳ Đang kiểm tra...</span>` +
                        `</td>` +
                        `<td style="padding:7px 8px;text-align:center;white-space:nowrap;">` +
                            `<button type="button" class="vnedu-kyso-del-btn" data-del-id="${esc(fileId)}" data-del-name="${esc(name)}" style="background:#fee2e2;color:#b91c1c;border:1px solid #fca5a5;padding:2px 7px;border-radius:4px;cursor:pointer;font-weight:600;font-size:11px;" title="Xoá tệp này khỏi thư mục ký số">Xoá</button>` +
                        `</td>` +
                        `</tr>`;
                }).join('');
            };

            const loadAllHistories = async (rows) => {
                const ids = (rows || []).map(getRowId).filter(Boolean);
                let cursor = 0;
                const worker = async () => {
                    while (cursor < ids.length) {
                        const fid = ids[cursor++];
                        try {
                            const hRows = await fetchFileHistory(fid);
                            const cell = card.querySelector(`.vnedu-kyso-hist-cell[data-hist-id="${CSS.escape(fid)}"]`);
                            if (cell) cell.innerHTML = renderHistoryCellHtml(hRows);
                        } catch (_) {
                            const cell = card.querySelector(`.vnedu-kyso-hist-cell[data-hist-id="${CSS.escape(fid)}"]`);
                            if (cell) cell.innerHTML = '<span style="font-size:11.5px;color:#94a3b8;">—</span>';
                        }
                    }
                };
                await Promise.all(Array.from({ length: Math.min(6, ids.length) }, worker));
            };

            card.innerHTML = `
                <div style="display:flex;align-items:center;justify-content:space-between;padding:11px 16px;background:linear-gradient(135deg,#6d28d9,#4f46e5);color:#fff;gap:10px;">
                    <div style="min-width:0;">
                        <div style="font-size:15px;font-weight:700;">📂 Hồ sơ trong thư mục ký số</div>
                        <div style="font-size:12px;opacity:0.92;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;" title="${esc(folderPath)}">${esc(folderPath)}</div>
                    </div>
                    <div style="display:flex;align-items:center;gap:8px;flex-shrink:0;">
                        <button type="button" id="vnedu-kyso-refresh" style="background:#059669;color:#fff;border:none;padding:6px 11px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12.5px;">🔄 Làm mới</button>
                        <button type="button" id="vnedu-kyso-close" style="background:#dc2626;color:#fff;border:none;padding:6px 11px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12.5px;">✕ Đóng</button>
                    </div>
                </div>
                <div id="vnedu-kyso-meta" style="padding:7px 16px;background:#f8fafc;border-bottom:1px solid #e2e8f0;font-size:12.5px;font-weight:600;color:#334155;">Tổng cộng: ${data.rows.length} / ${data.total} tệp (ID thư mục: ${esc(folderId)})</div>
                <div style="padding:6px 16px;background:#f5f3ff;border-bottom:1px solid #ddd6fe;display:flex;align-items:center;gap:8px;flex-wrap:wrap;font-size:12px;">
                    <span style="font-weight:700;color:#6d28d9;white-space:nowrap;">🔑 SmartCA:</span>
                    <input type="text" id="vnedu-smartca-userid" placeholder="Tài khoản SmartCA (CCCD)" style="width:165px;padding:3px 7px;border:1px solid #c4b5fd;border-radius:5px;font-size:12px;background:#fff;">
                    <input type="text" id="vnedu-smartca-seri" placeholder="Serial CTS (tự nhớ sau khi nhập)" style="flex:1;min-width:210px;padding:3px 7px;border:1px solid #c4b5fd;border-radius:5px;font-size:12px;background:#fff;">
                    <span style="color:#64748b;font-size:11.5px;">(Tự động lưu cho các lần ký sau)</span>
                </div>
                <div style="flex:1;overflow:auto;padding:12px 16px;background:#fff;">
                    <table style="width:100%;border-collapse:collapse;font-size:13px;">
                        <thead>
                            <tr style="background:#f1f5f9;border-bottom:2px solid #cbd5e1;text-align:left;">
                                <th style="padding:8px;width:42px;text-align:center;">STT</th>
                                <th style="padding:8px;">Tên tệp / Hồ sơ</th>
                                <th style="padding:8px;width:128px;text-align:center;">Ký số</th>
                                <th style="padding:8px;width:260px;">Lịch sử ký</th>
                                <th style="padding:8px;width:60px;text-align:center;">Xoá</th>
                            </tr>
                        </thead>
                        <tbody id="vnedu-kyso-tbody">${renderRowsHtml(data.rows)}</tbody>
                    </table>
                </div>`;

            overlay.appendChild(card);
            doc.body.appendChild(overlay);

            loadAllHistories(data.rows);

            overlay.addEventListener('click', (e) => { if (e.target === overlay) overlay.remove(); });
            card.querySelector('#vnedu-kyso-close').addEventListener('click', () => overlay.remove());

            const tbodyEl = card.querySelector('#vnedu-kyso-tbody');
            const metaEl = card.querySelector('#vnedu-kyso-meta');
            const smartCaUserInput = card.querySelector('#vnedu-smartca-userid');
            const smartCaSeriInput = card.querySelector('#vnedu-smartca-seri');

            const detectedSc = detectSmartCaFromBrowser();
            const savedSc = st.kySoSmartCaConfig || {};
            const cleanSavedUid = (savedSc.userid && String(savedSc.userid).trim() !== String(uid)) ? String(savedSc.userid).trim() : '';
            const cleanDetUid = (detectedSc.userid && String(detectedSc.userid).trim() !== String(uid)) ? String(detectedSc.userid).trim() : '';
            if (smartCaUserInput) smartCaUserInput.value = cleanSavedUid || cleanDetUid || '';
            if (smartCaSeriInput) smartCaSeriInput.value = savedSc.seri || detectedSc.seri || '';
            const persistSmartCa = () => {
                safeStorageSet({
                    kySoSmartCaConfig: {
                        userid: (smartCaUserInput?.value || '').trim(),
                        seri: (smartCaSeriInput?.value || '').trim()
                    }
                });
            };
            if (smartCaUserInput) smartCaUserInput.addEventListener('input', persistSmartCa);
            if (smartCaSeriInput) smartCaSeriInput.addEventListener('input', persistSmartCa);

            const ensureSmartCaCredentials = async () => {
                let u = (smartCaUserInput?.value || '').trim();
                let s = (smartCaSeriInput?.value || '').trim();
                if (!u || !s) {
                    const fromApi = await fetchSmartCaCredentialsFromVnEdu();
                    if (!u && fromApi.userid) { u = fromApi.userid; if (smartCaUserInput) smartCaUserInput.value = u; }
                    if (!s && fromApi.seri) { s = fromApi.seri; if (smartCaSeriInput) smartCaSeriInput.value = s; }
                    if (u || s) persistSmartCa();
                }
                return { userid: u, seri: s };
            };
            // Tự động tải thông tin thuê bao SmartCA từ vnEdu ngay khi mở cửa sổ
            ensureSmartCaCredentials();

            const openQuickPdfPreviewModal = async (fid, fileName, fallbackUrl = '') => {
                doc.getElementById('vnedu-dnt-pdf-preview-modal')?.remove();
                const pvOverlay = doc.createElement('div');
                pvOverlay.id = 'vnedu-dnt-pdf-preview-modal';
                pvOverlay.style.cssText = 'position:fixed;inset:0;background:rgba(15,23,42,0.72);z-index:2147483647;display:flex;align-items:center;justify-content:center;padding:16px;font-family:"Segoe UI",Arial,sans-serif;';

                const pvCard = doc.createElement('div');
                pvCard.style.cssText = 'background:#ffffff;border-radius:10px;width:95vw;height:92vh;display:flex;flex-direction:column;box-shadow:0 24px 60px rgba(0,0,0,0.48);overflow:hidden;border:2px solid #0284c7;';
                pvCard.innerHTML = `
                    <div style="display:flex;align-items:center;justify-content:space-between;padding:8px 14px;background:linear-gradient(135deg,#0369a1,#0284c7);color:#fff;gap:10px;flex-shrink:0;">
                        <div style="min-width:0;font-size:13.5px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">📄 Xem nhanh PDF — ${esc(fileName || ('ID ' + fid))}</div>
                        <button type="button" id="vnedu-dnt-pv-close" style="background:#dc2626;color:#fff;border:none;padding:5px 12px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12.5px;flex-shrink:0;">✕ Đóng</button>
                    </div>
                    <div id="vnedu-dnt-pv-loading" style="padding:18px;text-align:center;font-size:13px;color:#475569;font-weight:600;">⏳ Đang tải file PDF để xem nhanh...</div>
                    <iframe id="vnedu-dnt-pv-iframe" style="display:none;flex:1;width:100%;height:100%;border:none;background:#525659;"></iframe>
                `;
                pvOverlay.appendChild(pvCard);
                doc.body.appendChild(pvOverlay);

                let blobUrlToRevoke = '';
                const closePv = () => {
                    if (blobUrlToRevoke) { try { safeRevokeObjectURL(blobUrlToRevoke); } catch (_) {} }
                    pvOverlay.remove();
                };
                pvOverlay.addEventListener('click', (ev) => { if (ev.target === pvOverlay) closePv(); });
                pvCard.querySelector('#vnedu-dnt-pv-close').addEventListener('click', closePv);

                const loadEl = pvCard.querySelector('#vnedu-dnt-pv-loading');
                const ifrEl = pvCard.querySelector('#vnedu-dnt-pv-iframe');

                try {
                    // Đồng bộ trạng thái ký số SmartCA nếu tệp vừa được duyệt trên điện thoại
                    try {
                        await fetch(`${origin}/v5/?call=app.kyso.serv.file.checkFileKySo&app_nam_hoc=${year}&my_token=${encodeURIComponent(token)}`, {
                            method: 'POST',
                            credentials: 'include',
                            headers: {
                                'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                                'X-Requested-With': 'XMLHttpRequest'
                            },
                            body: new URLSearchParams({ my_token: token, my_user_id: String(uid), app_nam_hoc: year, id: String(fid) }).toString()
                        });
                    } catch (_) {}
                    const res = await callSignFileKySo(fid);
                    const fileList = Array.isArray(res.parsed?.data?.data)
                        ? res.parsed.data.data
                        : (Array.isArray(res.parsed?.data) ? res.parsed.data : []);
                    const fm = fileList[0] || {};
                    const objUrl = String(fm.url_obj || '').trim();
                    const fileUrl = String(fm.url_file || fallbackUrl || '').trim();

                    let shown = false;
                    if (objUrl && typeof chrome !== 'undefined' && chrome.runtime?.sendMessage) {
                        const b64Res = await new Promise((resolve) => {
                            chrome.runtime.sendMessage({ action: 'FETCH_PDF_BASE64', url: objUrl }, (r) => {
                                resolve(!chrome.runtime.lastError && r?.ok && r.base64 ? r.base64 : '');
                            });
                        });
                        if (b64Res) {
                            const bin = atob(b64Res);
                            const u8 = new Uint8Array(bin.length);
                            for (let i = 0; i < bin.length; i++) u8[i] = bin.charCodeAt(i);
                            const blob = new Blob([u8], { type: 'application/pdf' });
                            blobUrlToRevoke = safeCreateObjectURL(blob);
                            ifrEl.src = blobUrlToRevoke;
                            ifrEl.style.display = 'block';
                            loadEl.style.display = 'none';
                            shown = true;
                        }
                    }
                    if (!shown && fileUrl) {
                        ifrEl.src = fileUrl;
                        ifrEl.style.display = 'block';
                        loadEl.style.display = 'none';
                        shown = true;
                    }
                    if (!shown) {
                        loadEl.style.color = '#dc2626';
                        loadEl.textContent = '❌ Không tìm thấy đường dẫn file PDF để xem nhanh.';
                    }
                } catch (err) {
                    loadEl.style.color = '#dc2626';
                    loadEl.textContent = '❌ Lỗi tải PDF: ' + (err?.message || 'Không xác định');
                }
            };

            tbodyEl.addEventListener('click', async (e) => {
                const pvLink = e.target.closest('.vnedu-kyso-preview-link');
                if (pvLink) {
                    e.preventDefault();
                    const fid = pvLink.getAttribute('data-preview-id');
                    const fname = pvLink.getAttribute('data-preview-name') || '';
                    const furl = pvLink.getAttribute('data-preview-url') || '';
                    if (fid) openQuickPdfPreviewModal(fid, fname, furl);
                    return;
                }
                const delBtn = e.target.closest('.vnedu-kyso-del-btn');
                if (delBtn && !delBtn.disabled) {
                    const fid = delBtn.getAttribute('data-del-id');
                    const fname = delBtn.getAttribute('data-del-name') || ('ID ' + fid);
                    if (!fid) return;
                    if (!window.confirm(`Bạn có chắc muốn xoá tệp "${fname}" khỏi thư mục ký số không?`)) return;
                    delBtn.disabled = true;
                    delBtn.textContent = '⏳...';
                    try {
                        const numId = /^\d+$/.test(fid) ? Number(fid) : fid;
                        const delUrl = `${origin}/v5/?call=app.kyso.serv.file.delete&app_nam_hoc=${year}&my_token=${encodeURIComponent(token)}`;
                        const delBody = new URLSearchParams({
                            my_token: token,
                            my_user_id: String(uid),
                            app_nam_hoc: year,
                            list_id: JSON.stringify([numId]),
                            folder_id: folderId
                        });
                        const dResp = await fetch(delUrl, {
                            method: 'POST',
                            credentials: 'include',
                            headers: {
                                'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                                'X-Requested-With': 'XMLHttpRequest'
                            },
                            body: delBody.toString()
                        });
                        const dTxt = await dResp.text();
                        let dJson = null;
                        try { dJson = JSON.parse(dTxt); } catch (_) {}
                        if (dResp.ok && !(dJson && (dJson.success === false || dJson.ok === false || dJson.error))) {
                            const rowEl = delBtn.closest('tr');
                            if (rowEl) rowEl.remove();
                            const remain = tbodyEl.querySelectorAll('tr[data-file-id]').length;
                            metaEl.textContent = `✅ Đã xoá "${fname}" • Còn lại: ${remain} tệp (ID thư mục: ${folderId})`;
                        } else {
                            const errMsg = dJson?.msg || dJson?.message || dJson?.error || `Xoá thất bại (HTTP ${dResp.status})`;
                            metaEl.textContent = `❌ ${errMsg}`;
                            delBtn.disabled = false;
                            delBtn.textContent = 'Xoá';
                        }
                    } catch (err) {
                        metaEl.textContent = `❌ Lỗi xoá tệp: ${err?.message || 'Không xác định'}`;
                        delBtn.disabled = false;
                        delBtn.textContent = 'Xoá';
                    }
                    return;
                }
                const btn = e.target.closest('.vnedu-kyso-sign-btn');
                if (!btn || btn.disabled) return;
                const fid = btn.getAttribute('data-sign-id');
                if (!fid) return;
                btn.disabled = true;
                btn.textContent = '⏳...';
                try {
                    const res = await callSignFileKySo(fid);
                    const fileList = Array.isArray(res.parsed?.data?.data)
                        ? res.parsed.data.data
                        : (Array.isArray(res.parsed?.data) ? res.parsed.data : []);
                    const fileMeta = fileList[0] || { id: fid, version: '0', itype: 'pdf' };
                    if (res.ok && res.parsed?.success !== false) {
                        const scCfg = await ensureSmartCaCredentials();
                        if (!scCfg.userid || !scCfg.seri) {
                            btn.textContent = '⚠️ Thiếu SmartCA';
                            btn.style.background = '#d97706'; btn.style.color = '#fff';
                            metaEl.textContent = '⚠️ Thiếu Tài khoản SmartCA (CCCD) hoặc Serial CTS — hãy điền vào 2 ô màu tím phía trên rồi bấm Ký lại.';
                            if (!scCfg.userid && smartCaUserInput) smartCaUserInput.focus();
                            else if (!scCfg.seri && smartCaSeriInput) smartCaSeriInput.focus();
                        } else {
                            persistSmartCa();
                            openTemplateKySoSmartCA(fileMeta, scCfg, async () => {
                                try {
                                    const hRows = await fetchFileHistory(fid);
                                    const cell = card.querySelector(`.vnedu-kyso-hist-cell[data-hist-id="${CSS.escape(fid)}"]`);
                                    if (cell) cell.innerHTML = renderHistoryCellHtml(hRows);
                                } catch (_) {}
                            });
                            btn.textContent = '✅ Đã mở ký';
                            btn.style.background = '#059669'; btn.style.color = '#fff';
                            metaEl.textContent = `✍️ Đã mở giao diện ký số SmartCA cho "${fileMeta.name || ('ID ' + fid)}". Sau khi ký xong bấm "✕ Đóng & Cập nhật".`;
                        }
                    } else {
                        const errMsg = res.parsed?.msg || res.parsed?.message || res.parsed?.error || `Lỗi tải thông tin ký số (HTTP ${res.status})`;
                        btn.textContent = '❌ Lỗi';
                        btn.style.background = '#dc2626'; btn.style.color = '#fff';
                        metaEl.textContent = `❌ ${errMsg}`;
                    }
                } catch (err) {
                    btn.textContent = '❌ Lỗi';
                    btn.style.background = '#dc2626'; btn.style.color = '#fff';
                    metaEl.textContent = `❌ ${err?.message || 'Lỗi kết nối ký số.'}`;
                }
                setTimeout(() => {
                    btn.disabled = false;
                    btn.innerHTML = '<svg width="22" height="22" viewBox="0 0 32 32" fill="none" style="flex-shrink:0;vertical-align:middle;"><g transform="rotate(-14 15 17)"><rect x="5" y="9" width="14" height="17" rx="1.6" fill="#527aa0" stroke="#355573" stroke-width="1.2"/></g><g transform="rotate(-8 16 16)"><rect x="8.5" y="6.5" width="15" height="19" rx="1.5" fill="#ffffff" stroke="#94a3b8" stroke-width="1.2"/><path d="M11.5 11H18.5M11.5 14.5H17M11.5 18H16" stroke="#cbd5e1" stroke-width="1.3" stroke-linecap="round"/></g><path d="M23.2 5.2L26.2 6.8L19.6 19.4L16.6 17.8L23.2 5.2Z" fill="#527fa8" stroke="#2c4c6b" stroke-width="1.1" stroke-linejoin="round"/><path d="M24.2 3.3L27.2 4.9L26.2 6.8L23.2 5.2L24.2 3.3Z" fill="#c75c63" stroke="#8f363d" stroke-width="1"/><path d="M16.6 17.8L19.6 19.4L16.3 22.3L16.6 17.8Z" fill="#e8cfa8" stroke="#9a7b4f" stroke-width="0.9" stroke-linejoin="round"/><path d="M16.4 21.1L17.4 21.6L16.3 22.3L16.4 21.1Z" fill="#334155"/></svg><span>Ký số</span>';
                    btn.style.background = '#eff6ff';
                    btn.style.color = '#1d4ed8';
                }, 2000);
            });

            const refreshBtn = card.querySelector('#vnedu-kyso-refresh');
            refreshBtn.addEventListener('click', async () => {
                refreshBtn.disabled = true;
                refreshBtn.textContent = '⏳ Đang tải...';
                try {
                    const fresh = await fetchList();
                    tbodyEl.innerHTML = renderRowsHtml(fresh.rows);
                    metaEl.textContent = `Tổng cộng: ${fresh.rows.length} / ${fresh.total} tệp (ID thư mục: ${folderId}) • Cập nhật lúc ${new Date().toLocaleTimeString('vi-VN', { hour12: false })}`;
                    loadAllHistories(fresh.rows);
                } catch (_) {}
                refreshBtn.disabled = false;
                refreshBtn.textContent = '🔄 Làm mới';
            });

            return { ok: true, count: data.rows.length, total: data.total };
        } catch (err) {
            return { ok: false, error: err?.message || 'Lỗi mở danh sách tệp trong thư mục.' };
        }
    }

    async function ketChuyenLbgToKySo(options = {}) {
        const st = await new Promise(r => safeStorageGet(['loginInfo', 'schoolClassesInfo', 'schoolWeeks', 'lbgKhdhData', 'lbgConfig'], r));
        const info = { ...(st.loginInfo || {}), ...(latestLoginInfoFromPage || {}) };
        const token = info?.myToken || '';
        const uid = info?.myUserId || '';
        const year = String(info?.namHoc || new Date().getFullYear()).trim();
        if (!token || !uid) return { ok: false, error: 'Chưa có token đăng nhập vnEdu. Hãy F5 trang vnEdu.' };

        const folderId = String(options.folderId || '').trim();
        const tuanHoc = parseInt(options.tuanHoc, 10) || 0;
        if (!folderId) return { ok: false, error: 'Vui lòng chọn thư mục kết chuyển trước.' };
        if (!tuanHoc || tuanHoc < 1) return { ok: false, error: 'Vui lòng chọn tuần Lịch báo giảng hợp lệ.' };

        let gvId = String(info?.giaoVienId || '').trim();
        if (!gvId) {
            const hr = st.schoolClassesInfo?.homeroomClasses || [];
            if (hr[0]?.gvId) gvId = String(hr[0].gvId).trim();
        }
        if (!gvId) return { ok: false, error: 'Chưa có mã giáo viên (giaoVienId). Hãy vào tab Info bấm "Quét lại thông tin".' };

        const allCls = st.schoolClassesInfo?.classes || [];
        const firstKhoi = parseInt(String(allCls[0]?.khoi || '6'), 10) || 6;
        const capHoc = firstKhoi >= 10 ? '3' : (firstKhoi <= 5 ? '1' : '2');

        // Xác định ngày ký/xuất (ưu tiên người dùng nhập -> Thứ 2 của tuần từ schoolWeeks/LBG -> hôm nay)
        const fmtDate = (d) => `${String(d.getDate()).padStart(2, '0')}/${String(d.getMonth() + 1).padStart(2, '0')}/${d.getFullYear()}`;
        let ngayKy = String(options.ngayKy || '').trim();
        if (!/^\d{2}\/\d{2}\/\d{4}$/.test(ngayKy)) {
            const swList = Array.isArray(st.schoolWeeks) ? st.schoolWeeks : (st.schoolWeeks?.weeks || []);
            const swMatch = swList.find(w => Number(w?.tuan || w?.week || w?.id) === tuanHoc);
            if (swMatch?.tuNgay && /^\d{2}\/\d{2}\/\d{4}$/.test(String(swMatch.tuNgay).trim())) {
                ngayKy = String(swMatch.tuNgay).trim();
            } else if (swMatch?.startMs) {
                const d = new Date(swMatch.startMs);
                ngayKy = `${String(d.getUTCDate()).padStart(2, '0')}/${String(d.getUTCMonth() + 1).padStart(2, '0')}/${d.getUTCFullYear()}`;
            } else {
                const lbgMatch = (st.lbgKhdhData?.lessons || []).find(l => parseInt(String(l.weekKey || '').replace(/\D/g, ''), 10) === tuanHoc && l.ngayFull);
                ngayKy = lbgMatch?.ngayFull || fmtDate(new Date());
            }
        }

        const cfg = options.lbgConfig || st.lbgConfig || {};
        const cb = cfg.checkboxes || {};
        const flag = (label, defVal) => (cb[label] !== undefined ? (cb[label] ? '1' : '0') : (defVal ? '1' : '0'));

        const origin = (window.location && window.location.origin && window.location.origin !== 'null')
            ? window.location.origin
            : 'https://vnedu.vn';

        const baseQsParams = {
            namHoc: year,
            capHoc,
            giaoVienId: gvId,
            tuanHoc: String(tuanHoc),
            kieu: '2',
            size: '0',
            buoi: '0',
            orientation: '0',
            ngay_bgh: ngayKy,
            ngay_xuat: ngayKy,
            chuc_vu: cfg.chucVuBGH || 'Phó Hiệu trưởng',
            chuc_vu_cm: cfg.chucVuTCM || 'Tổ trưởng chuyên môn',
            ngay_ttcm: ngayKy,
            ho_ten_ky: cfg.tenBGH || '',
            ho_ten_ky_cm: cfg.tenTCM || '',
            isAllKhoi: 'true',
            isBoCacBuoiKhongCoTiet: flag('Bỏ các các buổi không có tiết', true),
            isAnCotPhanMon: flag('Ẩn cột phân môn', false),
            isHienThiNhanXetLD: flag('Hiển thị phần nhận xét của Lãnh đạo', true),
            isHienThiNhanXetTCM: flag('Hiển thị phần nhận xét của Tổ chuyên môn', true),
            isHienThiGVKy: flag('Hiển thị phần Giáo viên ký', true),
            isHienThiTCMKy: flag('Hiển thị phần TCM ký', true),
            isHienThiLDKy: flag('Hiển thị phần Lãnh đạo ký', true),
            my_user_id: String(uid),
            app_nam_hoc: year,
            my_token: token
        };

        const postBody = new URLSearchParams({
            my_token: token,
            my_user_id: String(uid),
            app_nam_hoc: year,
            folder_id: folderId,
            ket_chuyen: '1'
        });

        const invokeExportCall = async (callName) => {
            const qs = new URLSearchParams({ call: callName, ...baseQsParams });
            const resp = await fetch(`${origin}/v5/?${qs.toString()}`, {
                method: 'POST',
                credentials: 'include',
                headers: {
                    'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                    'X-Requested-With': 'XMLHttpRequest'
                },
                body: postBody.toString()
            });
            const rawTxt = await resp.text();
            if (!resp.ok) {
                return { ok: false, status: resp.status, error: `Máy chủ vnEdu trả lỗi HTTP ${resp.status}.` };
            }
            let parsed = null;
            try { parsed = JSON.parse(rawTxt); } catch (_) {}
            if (parsed && (parsed.success === false || parsed.ok === false || parsed.error)) {
                return { ok: false, error: parsed.msg || parsed.message || parsed.error || 'Kết chuyển thất bại.' };
            }
            if (!parsed && /"success"\s*:\s*false|lỗi|error|không có quyền/i.test(rawTxt.slice(0, 240))) {
                return { ok: false, error: rawTxt.replace(/<[^>]+>/g, '').trim().slice(0, 200) || 'Kết chuyển thất bại.' };
            }
            const msg = parsed?.msg || parsed?.message || `Đã kết chuyển LBG Tuần ${tuanHoc} (${ngayKy}) thành công!`;
            return { ok: true, message: msg, tuanHoc, ngayKy, folderId };
        };

        try {
            let res = await invokeExportCall('edu.lich_bao_giang.exportPDF');
            if (res.ok) return res;

            // Nếu vnEdu báo không có quyền API: khởi tạo lại phiên module LBG rồi thử lại + dò tên API mới trong lich_bao_giang.js
            if (/không có quyền|permission|403/i.test(String(res.error || '')) || res.status === 403) {
                try {
                    const warmUrl = `${origin}/v5/?load=edu.lich_bao_giang.lich_bao_giang&app_nam_hoc=${encodeURIComponent(year)}&my_token=${encodeURIComponent(token)}`;
                    const warmBody = new URLSearchParams({
                        my_token: token,
                        my_user_id: String(uid),
                        app_nam_hoc: year,
                        winId: '1',
                        namHoc: year,
                        capHoc: String(capHoc || '2'),
                        giaoVienId: String(gvId),
                        tuanHoc: String(tuanHoc),
                        iNgayTacDung: '',
                        diemTruongKHDH: '0',
                        isEdit: '0'
                    });
                    await fetch(warmUrl, {
                        method: 'POST',
                        credentials: 'include',
                        headers: {
                            'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                            'X-Requested-With': 'XMLHttpRequest'
                        },
                        body: warmBody.toString()
                    });
                } catch (_) {}

                res = await invokeExportCall('edu.lich_bao_giang.exportPDF');
                if (res.ok) return res;

                // Dò động trong lich_bao_giang.js xem vnEdu có đổi tên API exportPDF / ketChuyen hay không
                try {
                    const jsResp = await fetch(`${origin}/v5/module/edu/lich_bao_giang/lich_bao_giang.js`, { credentials: 'include' });
                    if (jsResp.ok) {
                        const jsText = await jsResp.text();
                        const matches = jsText.match(/edu\.lich_bao_giang\.[a-zA-Z0-9_]*(?:export|pdf|ketChuyen|ket_chuyen)[a-zA-Z0-9_]*/gi) || [];
                        const candidates = Array.from(new Set(matches)).filter(
                            c => c !== 'edu.lich_bao_giang.exportPDF' && !/exportLbgGvByHocKy|exportExcel/i.test(c)
                        );
                        for (const cand of candidates.slice(0, 3)) {
                            const altRes = await invokeExportCall(cand);
                            if (altRes.ok) return altRes;
                        }
                    }
                } catch (_) {}

                return {
                    ok: false,
                    error: `${res.error} (vnEdu chặn quyền API này — hãy kiểm tra phân quyền Xuất/Kết chuyển LBG của tài khoản hoặc mở trực tiếp mục Lịch báo giảng ở tab vnEdu rồi thử lại)`
                };
            }

            return res;
        } catch (err) {
            return { ok: false, error: err?.message || 'Lỗi kết nối khi kết chuyển Lịch báo giảng.' };
        }
    }

    async function fetchSignedSdbFromVnEdu(options = {}) {
        if (isFetchingSdbSigned && activeSdbFetchPromise && !options.forceFullRescan) {
            return await activeSdbFetchPromise;
        }
        if (isFetchingSdbSigned) return { ok: false, error: 'Đang tải Sổ đầu bài...' };
        const info = latestLoginInfoFromPage || (await new Promise(r => safeStorageGet(['loginInfo'], d => r(d.loginInfo || null))));
        const token = info?.myToken || '';
        const year = String(info?.namHoc || new Date().getFullYear()).trim();
        if (!token) return { ok: false, error: 'Chưa có token đăng nhập vnEdu. Hãy F5 trang vnEdu.' };

        const st = await new Promise(r => safeStorageGet(['schoolClassesInfo', 'lbgKhdhData', 'vneduRows', 'savedConfig', 'sdbWeekCache', 'sdbSalaryConfig', 'sdbSignedData', 'sdbSchoolData'], r));
        let allClasses = st.schoolClassesInfo?.classes || [];
        if (allClasses.length === 0 && info?.myUserId) {
            const fetched = await fetchAllClassesFromVnEdu(info);
            allClasses = fetched?.classes || [];
        }
        if (allClasses.length === 0) {
            return { ok: false, error: 'Chưa có danh sách lớp & ID lớp. Hãy vào tab Info bấm "Quét lại thông tin".' };
        }

        const isSchoolMode = options.mode === 'school';
        const teacherName = (options.teacherName || info?.hoTen || st.savedConfig?.tenGiaoVien || '').trim();
        const teacherNameNormFilter = normVnStr(teacherName);
        const filterLessonsForTeacher = (arr) => {
            if (!Array.isArray(arr) || arr.length === 0) return [];
            if (!teacherNameNormFilter) return arr.slice();
            return arr.filter(ls => {
                const gNorm = normVnStr(ls.giaoVien || '');
                return gNorm && (gNorm.includes(teacherNameNormFilter) || teacherNameNormFilter.includes(gNorm));
            });
        };
        const getSharedSchoolLessons = (clsId, w) => {
            const entry = weekCache[`school|${year}|${clsId}|${w}`];
            if (entry && Array.isArray(entry.lessons)) return entry.lessons;
            return null;
        };
        const scanAllSchool = isSchoolMode || options.scanAllSchool === true;
        const forceFullRescan = options.forceFullRescan === true;
        const rangeMode = options.rangeMode || 'all';
        const weekCache = (!forceFullRescan && st.sdbWeekCache && typeof st.sdbWeekCache === 'object') ? { ...st.sdbWeekCache } : {};

        isFetchingSdbSigned = true;
        sdbAbortController = new AbortController();
        const abortSignal = sdbAbortController.signal;
        const tStart = performance.now();
        const startedAtEpoch = Date.now();
        const runFetch = (async () => {
        try {
            const origin = (window.location && window.location.origin && window.location.origin !== 'null')
                ? window.location.origin
                : 'https://vnedu.vn';

            let tuTuan = parseInt(options.tuTuan, 10) || 1;
            let denTuan = parseInt(options.denTuan, 10) || 18;
            const sw = await fetchSchoolWeeksFromVnEdu(info, false);
            if (rangeMode !== 'range') {
                tuTuan = 1;
                denTuan = await fetchCurrentWeekFromVnEdu(origin, token, year, sw, st.lbgKhdhData?.lessons || []);
            }
            if (denTuan < tuTuan) { const tmp = tuTuan; tuTuan = denTuan; denTuan = tmp; }

            // Helper phân tích ngày dd/mm/yyyy hoặc dd/mm sang mốc 00:00 địa phương để so khớp ngày ký cuối cùng
            const schoolYearStart = parseInt(String(year || '').match(/\d{4}/)?.[0] || '', 10) || new Date().getFullYear();
            const nowLocal = new Date();
            const todayStartMs = new Date(nowLocal.getFullYear(), nowLocal.getMonth(), nowLocal.getDate()).getTime();
            const parseVnDateDayMs = (raw) => {
                const s = String(raw || '').trim();
                if (!s) return 0;
                const mFull = s.match(/(\d{1,2})[\/\-.](\d{1,2})[\/\-.](\d{2,4})/);
                if (mFull) {
                    const dd = parseInt(mFull[1], 10);
                    const mm = parseInt(mFull[2], 10);
                    let yy = parseInt(mFull[3], 10);
                    if (yy < 100) yy += 2000;
                    if (mm >= 1 && mm <= 12 && dd >= 1 && dd <= 31) {
                        return new Date(yy, mm - 1, dd).getTime();
                    }
                }
                const mIso = s.match(/(\d{4})-(\d{1,2})-(\d{1,2})/);
                if (mIso) {
                    return new Date(parseInt(mIso[1], 10), parseInt(mIso[2], 10) - 1, parseInt(mIso[3], 10)).getTime();
                }
                const mShort = s.match(/(\d{1,2})[\/\-.](\d{1,2})/);
                if (mShort) {
                    const dd = parseInt(mShort[1], 10);
                    const mm = parseInt(mShort[2], 10);
                    if (mm >= 1 && mm <= 12 && dd >= 1 && dd <= 31) {
                        const yy = mm >= 8 ? schoolYearStart : (schoolYearStart + 1);
                        return new Date(yy, mm - 1, dd).getTime();
                    }
                }
                return 0;
            };
            const parseThuNumLocal = (raw) => {
                const s = String(raw || '').toLowerCase();
                if (/chủ\s*nhật|chu\s*nhat|\bcn\b/.test(s)) return 8;
                const m = s.match(/\b([2-8])\b/);
                return m ? parseInt(m[1], 10) : 0;
            };

            // Tối ưu 1: Lập danh sách (Lớp, Tuần) & ngày cuối LBG từng tuần để kiểm tra tuần cũ đã tải đủ chưa
            const lbgPairs = new Set();
            const lbgClassSet = new Set();
            const lbgMaxDateByWeek = {};
            const lbgMaxThuByWeek = {};
            const lbgCountByWeek = {};
            (st.lbgKhdhData?.lessons || []).forEach(l => {
                const lop = String(l.lop || '').trim().toUpperCase();
                const wk = parseInt(String(l.weekKey || '').replace(/\D/g, ''), 10);
                if (lop) {
                    lbgClassSet.add(lop);
                    if (wk >= 1 && wk <= 40) {
                        lbgPairs.add(`${lop}||${wk}`);
                        lbgCountByWeek[wk] = (lbgCountByWeek[wk] || 0) + 1;
                        const dMs = parseVnDateDayMs(l.ngayFull || l.ngay);
                        if (dMs > (lbgMaxDateByWeek[wk] || 0)) lbgMaxDateByWeek[wk] = dMs;
                        const tNum = parseInt(l.thuNum, 10) || parseThuNumLocal(l.thu);
                        if (tNum > (lbgMaxThuByWeek[wk] || 0)) lbgMaxThuByWeek[wk] = tNum;
                    }
                }
            });
            const swEndMsByWeek = {};
            (sw?.weeks || []).forEach(wObj => {
                const wn = parseInt(wObj.tuan || wObj.week || wObj.id, 10);
                const endMs = parseVnDateDayMs(wObj.denNgay || wObj.endDate || wObj.to || '');
                if (wn >= 1 && endMs > 0) swEndMsByWeek[wn] = endMs;
            });
            const homeroomSet = new Set((st.schoolClassesInfo?.homeroomClasses || []).map(h => String(h.tenLop || '').toUpperCase()));
            const extraConfigClasses = new Set();
            (st.vneduRows || []).forEach(r => {
                String(r.lopDay || '').split(',').map(s => s.trim().toUpperCase()).filter(Boolean).forEach(c => extraConfigClasses.add(c));
            });

            let targetClasses = allClasses;
            if (!scanAllSchool) {
                const myClassSet = new Set([...lbgClassSet, ...homeroomSet, ...extraConfigClasses]);
                if (myClassSet.size > 0) {
                    const filtered = allClasses.filter(c => myClassSet.has(String(c.tenLop || '').toUpperCase()));
                    if (filtered.length > 0) targetClasses = filtered;
                }
            }

            // Tối ưu 2 (Ra-đa MAU_2): Quét song song thongke.exportExcel (mau=2, ~130ms/tuần) để biết chính xác
            // các cặp (Lớp x Tuần) thực sự có tiết của giáo viên -> bỏ qua toàn bộ lớp/tuần trống!
            const radarPairs = new Set();       // "LOP||TUAN"
            const radarVerifiedWeeks = new Set();
            const uidForRadar = String(info?.myUserId || '').trim();
            const teacherNormForRadar = normVnStr(teacherName);

            // Xác định các tuần cần tải tươi:
            // - Luôn tải tuần hiện tại (denTuan)
            // - Với các tuần trước (< denTuan): kiểm tra cache đã đủ lớp chưa & ngày ký cuối cùng đã khớp
            //   ngày cuối LBG của tuần đó (hoặc ngày hiện tại) chưa. Nếu khớp rồi -> dùng cache, không tải lại!
            const isBgAuto = options.isBgAuto === true;
            const weekNeedsRefresh = new Set();
            const weeksToRadar = [];
            for (let w = tuTuan; w <= denTuan; w++) {
                // Thủ công: luôn tải tươi tuần hiện tại (denTuan). Tự tải nền (isBgAuto): kiểm tra cả tuần hiện tại!
                let needWeek = forceFullRescan || (!isBgAuto && w >= denTuan);
                if (!needWeek) {
                    let missingCache = false;
                    let maxSignedDateMs = 0;
                    let maxSignedThu = 0;
                    let cachedCount = 0;
                    for (const cls of targetClasses) {
                        const schoolArr = getSharedSchoolLessons(cls.id, w);
                        const ck = `v2|${year}|${cls.id}|${w}|${teacherName.toLowerCase()}`;
                        if (isSchoolMode) {
                            if (!Array.isArray(schoolArr)) { missingCache = true; break; }
                            continue;
                        }
                        const personalArr = Array.isArray(schoolArr) ? filterLessonsForTeacher(schoolArr) : weekCache[ck];
                        if (!Array.isArray(personalArr)) { missingCache = true; break; }
                        for (const item of personalArr) {
                            cachedCount++;
                            const dMs = parseVnDateDayMs(item.ngayFull || item.ngay);
                            if (dMs > maxSignedDateMs) maxSignedDateMs = dMs;
                            const tNum = parseThuNumLocal(item.thu);
                            if (tNum > maxSignedThu) maxSignedThu = tNum;
                        }
                    }
                    if (missingCache) {
                        needWeek = true;
                    } else {
                        const lbgCnt = lbgCountByWeek[w] || 0;
                        if (lbgCnt > 0) {
                            const lbgMaxDate = lbgMaxDateByWeek[w] || 0;
                            const lbgMaxThu = lbgMaxThuByWeek[w] || 0;
                            if (lbgMaxDate > 0) {
                                const targetDateMs = Math.min(lbgMaxDate, todayStartMs);
                                if (maxSignedDateMs < targetDateMs) needWeek = true;
                            } else if (lbgMaxThu > 0) {
                                if (maxSignedThu < lbgMaxThu || cachedCount < lbgCnt) needWeek = true;
                            }
                        } else if (w >= denTuan) {
                            // Tự tải nền tuần hiện tại khi chưa có LBG: chỉ bỏ qua nếu ngày ký cuối >= hôm nay
                            if (maxSignedDateMs < todayStartMs) needWeek = true;
                        } else if (w === denTuan - 1) {
                            // Không có LBG cho tuần trước: kiểm tra xem tuần trước đã được tải sau khi hết tuần (hoặc khớp hôm nay) chưa
                            const metaKey = `__meta|${year}|${w}|${teacherName.toLowerCase()}`;
                            const metaFetchedAt = Number(weekCache[metaKey]?.fetchedAtMs || 0);
                            const wkEndMs = swEndMsByWeek[w] || 0;
                            if (maxSignedDateMs < todayStartMs) {
                                if (!metaFetchedAt || (wkEndMs > 0 && metaFetchedAt < wkEndMs + 86400000)) {
                                    needWeek = true;
                                }
                            }
                        }
                    }
                }
                if (needWeek) {
                    weekNeedsRefresh.add(w);
                    weeksToRadar.push(w);
                }
            }

            // Tự tải nền: nếu tất cả các tuần (kể cả tuần hiện tại) đều đã khớp ngày cuối LBG hoặc bằng hôm nay -> bỏ qua luôn!
            if (isBgAuto && !forceFullRescan && weekNeedsRefresh.size === 0) {
                console.log('⏭️ [VnEdu Tools - DNT] Tự tải nền SĐB: bỏ qua vì ngày ký cuối cùng đã khớp ngày cuối LBG tuần hiện tại hoặc hôm nay.');
                return { ok: true, skippedBgAuto: true, reason: 'up_to_date' };
            }

            if (!isSchoolMode && teacherNormForRadar && uidForRadar && weeksToRadar.length > 0 && !abortSignal.aborted) {
                safeStorageSet({
                    sdbSignedProgress: {
                        msg: `📡 Đang dò tiết dạy toàn trường (${weeksToRadar.length} tuần)...`,
                        done: 0, total: weeksToRadar.length, pct: 5,
                        startedAtEpoch, updatedAtEpoch: Date.now(), elapsedMs: 0, estRemainingMs: 0
                    }
                });
                const tkUrl = `${origin}/v5/?call=app.sodaubai.serv.thongke.exportExcel&app_nam_hoc=${year}&my_token=${encodeURIComponent(token)}`;
                let rCur = 0;
                const radarWorkers = Array.from({ length: Math.min(8, weeksToRadar.length) }, async () => {
                    while (rCur < weeksToRadar.length && !abortSignal.aborted) {
                        const w = weeksToRadar[rCur++];
                        try {
                            const rBody = new URLSearchParams({
                                my_token: token,
                                my_user_id: uidForRadar,
                                app_nam_hoc: year,
                                winId: '1',
                                type: 'html',
                                mau: '2',
                                orient: 'true',
                                cap_hoc: String(window.__dntSharedCapHoc || latestLoginInfoFromPage?.capHoc || '2'),
                                diem_truong_id: '0',
                                khoi: '0',
                                lop_id: '0',
                                tuan_hoc: String(w)
                            });
                            const resp = await fetch(tkUrl, {
                                method: 'POST',
                                credentials: 'include',
                                signal: abortSignal,
                                headers: {
                                    'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                                    'X-Requested-With': 'XMLHttpRequest'
                                },
                                body: rBody.toString()
                            });
                            if (!resp.ok) continue;
                            const htmlTxt = await resp.text();
                            const doc = new DOMParser().parseFromString(htmlTxt, 'text/html');
                            let parsedRows = 0;
                            doc.querySelectorAll('table tr').forEach(tr => {
                                const cells = Array.from(tr.cells).map(c => (c.innerText || '').replace(/\s+/g, ' ').trim());
                                if (cells.length < 5 || !/^\d+$/.test(cells[0])) return;
                                parsedRows++;
                                const gvName = normVnStr(cells[1] || '');
                                const totTiet = parseInt(cells[4], 10) || 0;
                                if (totTiet > 0 && gvName.includes(teacherNormForRadar)) {
                                    String(cells[3] || '').split(/[,;/]+/).map(s => s.trim().toUpperCase()).filter(Boolean).forEach(lopUp => {
                                        radarPairs.add(`${lopUp}||${w}`);
                                    });
                                }
                            });
                            if (parsedRows > 0) radarVerifiedWeeks.add(w);
                        } catch (_) {}
                    }
                });
                await Promise.all(radarWorkers);
            }

            // Nếu ra-đa phát hiện giáo viên có ký dạy thay ở lớp ngoài LBG, tự động thêm lớp đó vào targetClasses
            if (!scanAllSchool && radarPairs.size > 0) {
                const extraRadarLops = new Set();
                radarPairs.forEach(p => extraRadarLops.add(p.split('||')[0]));
                const curIds = new Set(targetClasses.map(c => c.id));
                allClasses.forEach(c => {
                    if (!curIds.has(c.id) && extraRadarLops.has(String(c.tenLop || '').toUpperCase())) {
                        targetClasses = [...targetClasses, c];
                        curIds.add(c.id);
                    }
                });
            }

            const tasks = [];
            const allLessons = [];
            let cacheHits = 0;
            let radarSkipped = 0;

            for (const cls of targetClasses) {
                const tenLopUp = String(cls.tenLop || '').toUpperCase();
                const khoiNum = String(cls.khoi || (tenLopUp.match(/^\d+/)?.[0] || '6')).trim();
                const capHoc = parseInt(khoiNum, 10) >= 10 ? '3' : (parseInt(khoiNum, 10) <= 5 ? '1' : '2');
                const useLbgPruning = !scanAllSchool && lbgPairs.size > 0 && lbgClassSet.has(tenLopUp) && !homeroomSet.has(tenLopUp);

                for (let w = tuTuan; w <= denTuan; w++) {
                    const schoolKey = `school|${year}|${cls.id}|${w}`;
                    const cacheKey = `v2|${year}|${cls.id}|${w}|${teacherName.toLowerCase()}`;
                    const sharedArr = getSharedSchoolLessons(cls.id, w);
                    if (isSchoolMode) {
                        if (!forceFullRescan && w < denTuan && Array.isArray(sharedArr)) {
                            allLessons.push(...sharedArr);
                            cacheHits++;
                            continue;
                        }
                        tasks.push({ cls, khoiNum, capHoc, tuan: w, cacheKey, schoolKey });
                        continue;
                    }
                    // Nếu ra-đa MAU_2 đã xác minh tuần w nhưng giáo viên KHÔNG có tiết ở lớp này -> bỏ qua & lưu cache rỗng
                    if (radarVerifiedWeeks.has(w) && !radarPairs.has(`${tenLopUp}||${w}`)) {
                        weekCache[cacheKey] = [];
                        radarSkipped++;
                        continue;
                    }
                    // Dự phòng nếu ra-đa chưa xác minh tuần w: dùng LBG pruning
                    if (!radarVerifiedWeeks.has(w) && useLbgPruning && !weekNeedsRefresh.has(w) && !lbgPairs.has(`${tenLopUp}||${w}`)) {
                        continue;
                    }
                    // Dùng cache dùng chung (ưu tiên bản mới nhất từ schoolKey, fallback sang personal cacheKey)
                    if (!forceFullRescan && !weekNeedsRefresh.has(w)) {
                        if (Array.isArray(sharedArr)) {
                            allLessons.push(...filterLessonsForTeacher(sharedArr));
                            cacheHits++;
                            continue;
                        }
                        if (Array.isArray(weekCache[cacheKey])) {
                            allLessons.push(...weekCache[cacheKey]);
                            cacheHits++;
                            continue;
                        }
                    }
                    tasks.push({ cls, khoiNum, capHoc, tuan: w, cacheKey, schoolKey });
                }
            }

            let doneCount = 0;
            let cursor = 0;
            const totalTasks = tasks.length;

            let smoothedTotalMs = 0;
            const setProgress = (msg, done = 0, total = 0) => {
                if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                    const pct = total > 0 ? Math.min(100, Math.round((done / total) * 100)) : 0;
                    const elapsedMs = performance.now() - tStart;
                    let estRemainingMs = 0;
                    if (done >= 1 && total > done) {
                        // Tổng thời gian dự kiến = (thời gian đã tải / số lượt đã xong) * tổng số lượt, làm mượt bằng EMA
                        const rawTotalMs = (elapsedMs / done) * total;
                        smoothedTotalMs = smoothedTotalMs > 0
                            ? (smoothedTotalMs * 0.65 + rawTotalMs * 0.35)
                            : rawTotalMs;
                        estRemainingMs = Math.max(1000, smoothedTotalMs - elapsedMs);
                    }
                    safeStorageSet({
                        sdbSignedProgress: {
                            msg,
                            done,
                            total,
                            pct,
                            startedAtEpoch,
                            updatedAtEpoch: Date.now(),
                            elapsedMs: Math.round(elapsedMs),
                            estRemainingMs: Math.round(estRemainingMs)
                        }
                    });
                }
            };

            if (totalTasks > 0) {
                const isBgSync = options.backgroundMode === true;
                const netProf = getAdaptiveNetworkProfile({ cap: isBgSync ? 4 : 12, background: isBgSync });
                let targetConcurrency = netProf.initial;
                let activeWorkers = 0;
                let yieldMs = isBgSync ? 80 : 0;
                let emaLatencyMs = 0;
                let recentErrors = 0;
                let sampleCount = 0;
                let lastProgMs = 0;
                setProgress(`⚡ Đang tải ${totalTasks} trang có tiết (tự cân đối ${targetConcurrency} luồng • ${netProf.label}${radarSkipped ? `, bỏ ${radarSkipped} trống` : ''}${cacheHits ? `, đệm ${cacheHits}` : ''})...`, 0, totalTasks);
                const worker = async (workerIdx) => {
                    while (cursor < totalTasks && !abortSignal.aborted) {
                        while (workerIdx >= targetConcurrency && cursor < totalTasks && !abortSignal.aborted) {
                            await new Promise(r => setTimeout(r, 120));
                        }
                        if (cursor >= totalTasks || abortSignal.aborted) break;
                        const job = tasks[cursor++];
                        activeWorkers++;
                        const qs = new URLSearchParams({
                            load: 'app.sodaubai.serv.so_dau_bai',
                            capHoc: job.capHoc,
                            lopHoc: String(job.cls.id),
                            khoiHoc: job.khoiNum,
                            tuanHoc: String(job.tuan),
                            diem_truong_id: '0',
                            app_nam_hoc: year,
                            my_token: token
                        }).toString();
                        const reqStart = performance.now();
                        let reqOk = false;
                        try {
                            const res = await fetch(`${origin}/v5/?${qs}`, { credentials: 'include', signal: abortSignal });
                            if (res.ok) {
                                reqOk = true;
                                const htmlTxt = await res.text();
                                let allClassLessons = [];
                                if (htmlTxt && htmlTxt.includes('chitiet_id=')) {
                                    const parsedAll = window.VnEduExcelReader.parseSdbFastHtml(htmlTxt, {
                                        tenLop: job.cls.tenLop,
                                        khoi: job.khoiNum,
                                        tuanHoc: job.tuan,
                                        teacherName: ''
                                    });
                                    allClassLessons = parsedAll.lessons || [];
                                }
                                const nowMs = Date.now();
                                weekCache[job.schoolKey] = { fetchedAtMs: nowMs, lessons: allClassLessons };
                                const personalFound = filterLessonsForTeacher(allClassLessons);
                                weekCache[job.cacheKey] = personalFound;
                                if (isSchoolMode) {
                                    if (allClassLessons.length > 0) allLessons.push(...allClassLessons);
                                } else {
                                    if (personalFound.length > 0) allLessons.push(...personalFound);
                                }
                            }
                        } catch (_) {} finally {
                            activeWorkers = Math.max(0, activeWorkers - 1);
                        }
                        const reqMs = performance.now() - reqStart;
                        emaLatencyMs = emaLatencyMs === 0 ? reqMs : (emaLatencyMs * 0.7 + reqMs * 0.3);
                        if (!reqOk && !abortSignal.aborted) recentErrors++;
                        sampleCount++;
                        if (sampleCount >= 4) {
                            if (recentErrors > 0 || emaLatencyMs > 1200) {
                                targetConcurrency = Math.max(netProf.min, Math.floor(targetConcurrency * 0.7));
                                yieldMs = isBgSync ? 180 : 100;
                            } else if (emaLatencyMs > 700) {
                                targetConcurrency = Math.max(netProf.min, targetConcurrency - 1);
                                yieldMs = isBgSync ? 120 : 40;
                            } else if (emaLatencyMs < 350 && recentErrors === 0) {
                                targetConcurrency = Math.min(netProf.max, targetConcurrency + 1);
                                yieldMs = isBgSync ? 60 : 0;
                            }
                            recentErrors = 0;
                            sampleCount = 0;
                        }
                        doneCount++;
                        if (!abortSignal.aborted && yieldMs > 0) await new Promise(r => setTimeout(r, yieldMs));
                        const nowProgMs = performance.now();
                        if (nowProgMs - lastProgMs >= 250 || doneCount === totalTasks) {
                            lastProgMs = nowProgMs;
                            setProgress(`⚡ Đang tải SĐB: ${doneCount}/${totalTasks} trang • ${allLessons.length} tiết (${targetConcurrency} luồng tự động)`, doneCount, totalTasks);
                        }
                        if (!isSchoolMode && doneCount % 24 === 0 && doneCount < totalTasks && allLessons.length > 0 && typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                            const snapLessons = allLessons.slice();
                            safeStorageSet({
                                sdbSignedData: {
                                    teacherName, rangeMode, tuTuan, denTuan, scanAllSchool,
                                    scannedClassesCount: targetClasses.length,
                                    distinctWeeksCount: new Set(snapLessons.map(l => l.weekKey).filter(Boolean)).size,
                                    elapsedSec: ((performance.now() - tStart) / 1000).toFixed(1),
                                    updatedAt: 'Đang tải...',
                                    lessons: snapLessons,
                                    analysis: { analyzed: [], skipped: [], totalIssues: 0, totalLessons: snapLessons.length, lessonIssuesMap: {} }
                                }
                            });
                        }
                    }
                };
                const poolSize = Math.min(netProf.max, totalTasks);
                await Promise.all(Array.from({ length: poolSize }, (_, idx) => worker(idx)));
            }

            allLessons.sort((a, b) => {
                const wa = parseInt(String(a.weekKey || '').replace(/\D/g, ''), 10) || 0;
                const wb = parseInt(String(b.weekKey || '').replace(/\D/g, ''), 10) || 0;
                if (wa !== wb) return wa - wb;
                const ta = parseInt(String(a.thu || '').replace(/\D/g, ''), 10) || 0;
                const tb = parseInt(String(b.thu || '').replace(/\D/g, ''), 10) || 0;
                if (ta !== tb) return ta - tb;
                return String(a.tietTkb || '').localeCompare(String(b.tietTkb || ''), undefined, { numeric: true })
                    || String(a.lop || '').localeCompare(String(b.lop || ''), undefined, { numeric: true });
            });

            const hocKyForAnalysis = (tuTuan > 18) ? '2' : '1';
            const minConsecutiveWeeks = Math.max(1, parseInt(options.minConsecutiveWeeks ?? st.sdbSalaryConfig?.minConsecutiveWeeks, 10) || 2);
            const analysis = (window.VnEduExcelReader && typeof window.VnEduExcelReader.analyzeLbgLessons === 'function')
                ? window.VnEduExcelReader.analyzeLbgLessons(allLessons, hocKyForAnalysis, minConsecutiveWeeks)
                : { analyzed: [], skipped: [], totalIssues: 0, totalLessons: allLessons.length, lessonIssuesMap: {} };

            // Thống kê chi tiết số tiết tải được theo từng lớp & khối
            const countByClass = {};
            allLessons.forEach(l => {
                const k = String(l.lop || '').toUpperCase();
                countByClass[k] = (countByClass[k] || 0) + 1;
            });
            const classBreakdown = targetClasses.map(c => ({
                tenLop: String(c.tenLop || '').toUpperCase(),
                khoi: String(c.khoi || (String(c.tenLop || '').match(/^\d+/)?.[0] || '')),
                id: String(c.id || ''),
                count: countByClass[String(c.tenLop || '').toUpperCase()] || 0
            })).sort((a, b) => a.tenLop.localeCompare(b.tenLop, undefined, { numeric: true }));

            const finishedAtMs = Date.now();
            const updatedAtStr = new Date(finishedAtMs).toLocaleTimeString('vi-VN', { hour12: false });
            const elapsedSec = ((performance.now() - tStart) / 1000).toFixed(1);

            const sortLessonsStd = (arr) => arr.sort((a, b) => {
                const wa = parseInt(String(a.weekKey || '').replace(/\D/g, ''), 10) || 0;
                const wb = parseInt(String(b.weekKey || '').replace(/\D/g, ''), 10) || 0;
                if (wa !== wb) return wa - wb;
                const ta = parseInt(String(a.thu || '').replace(/\D/g, ''), 10) || 0;
                const tb = parseInt(String(b.thu || '').replace(/\D/g, ''), 10) || 0;
                if (ta !== tb) return ta - tb;
                return String(a.tietTkb || '').localeCompare(String(b.tietTkb || ''), undefined, { numeric: true })
                    || String(a.lop || '').localeCompare(String(b.lop || ''), undefined, { numeric: true });
            });

            const buildPersonalPayloadFromLessons = (pLessons, extraMeta = {}, schoolRefOverride = null) => {
                sortLessonsStd(pLessons);
                const schoolRef = Array.isArray(schoolRefOverride) ? schoolRefOverride : (Array.isArray(st.sdbSchoolData?.lessons) ? st.sdbSchoolData.lessons : null);
                const pAnalysis = (window.VnEduExcelReader && typeof window.VnEduExcelReader.analyzeLbgLessons === 'function')
                    ? window.VnEduExcelReader.analyzeLbgLessons(pLessons, hocKyForAnalysis, minConsecutiveWeeks, schoolRef)
                    : { analyzed: [], skipped: [], totalIssues: 0, totalLessons: pLessons.length, lessonIssuesMap: {} };
                const pCountByClass = {};
                pLessons.forEach(l => {
                    const k = String(l.lop || '').toUpperCase();
                    pCountByClass[k] = (pCountByClass[k] || 0) + 1;
                });
                const pBreakdown = targetClasses.map(c => ({
                    tenLop: String(c.tenLop || '').toUpperCase(),
                    khoi: String(c.khoi || (String(c.tenLop || '').match(/^\d+/)?.[0] || '')),
                    id: String(c.id || ''),
                    count: pCountByClass[String(c.tenLop || '').toUpperCase()] || 0
                })).sort((a, b) => a.tenLop.localeCompare(b.tenLop, undefined, { numeric: true }));
                const pWeeks = new Set(pLessons.map(l => l.weekKey).filter(Boolean));
                return {
                    teacherName,
                    rangeMode,
                    tuTuan,
                    denTuan,
                    scanAllSchool,
                    scannedClassesCount: targetClasses.length,
                    distinctWeeksCount: pWeeks.size,
                    elapsedSec,
                    cacheHits,
                    fetchedRequests: totalTasks,
                    classBreakdown: pBreakdown,
                    updatedAt: updatedAtStr,
                    updatedAtMs: finishedAtMs,
                    lessons: pLessons,
                    analysis: pAnalysis,
                    ...extraMeta
                };
            };

            const buildSchoolPayloadFromCache = (schoolLessons, tStartW, tEndW, extraMeta = {}) => {
                sortLessonsStd(schoolLessons);
                const sWeeks = new Set(schoolLessons.map(l => l.weekKey).filter(Boolean));
                const sTeachers = new Set(schoolLessons.map(l => normVnStr(l.giaoVien || '')).filter(Boolean));
                return {
                    year,
                    rangeMode,
                    tuTuan: tStartW,
                    denTuan: tEndW,
                    scannedClassesCount: allClasses.length,
                    distinctWeeksCount: sWeeks.size,
                    teachersCount: sTeachers.size,
                    elapsedSec,
                    cacheHits,
                    fetchedRequests: totalTasks,
                    updatedAt: updatedAtStr,
                    updatedAtMs: finishedAtMs,
                    lessons: schoolLessons,
                    ...extraMeta
                };
            };

            weekNeedsRefresh.forEach(w => {
                weekCache[`__meta|${year}|${w}|${teacherName.toLowerCase()}`] = { fetchedAtMs: finishedAtMs };
            });

            const toSave = {
                sdbWeekCache: weekCache,
                sdbSignedProgress: null
            };
            let returnPayload = null;

            if (isSchoolMode) {
                const schoolPayload = buildSchoolPayloadFromCache(allLessons, tuTuan, denTuan, { source: 'school' });
                toSave.sdbSchoolData = schoolPayload;
                // Tự động cập nhật SĐB cá nhân nếu bản toàn trường này mới hơn
                const prevPersonalMs = Number(st.sdbSignedData?.updatedAtMs || 0);
                if (finishedAtMs >= prevPersonalMs) {
                    const personalLessons = filterLessonsForTeacher(allLessons);
                    toSave.sdbSignedData = buildPersonalPayloadFromLessons(personalLessons, { source: 'school_sync' }, allLessons);
                }
                returnPayload = {
                    ok: true,
                    mode: 'school',
                    count: schoolPayload.lessons.length,
                    teachersCount: schoolPayload.teachersCount,
                    scannedClasses: allClasses.length,
                    distinctWeeks: schoolPayload.distinctWeeksCount,
                    elapsedSec
                };
            } else {
                const personalPayload = buildPersonalPayloadFromLessons(allLessons, { source: 'personal' });
                toSave.sdbSignedData = personalPayload;
                // Tự động gộp các lớp/tuần mới nhất vào dữ liệu toàn trường dùng chung nếu đã có hoặc đã lưu cache school|
                const existingSchool = st.sdbSchoolData;
                const sTu = existingSchool ? Math.min(existingSchool.tuTuan || tuTuan, tuTuan) : tuTuan;
                const sDen = existingSchool ? Math.max(existingSchool.denTuan || denTuan, denTuan) : denTuan;
                const mergedSchoolLessons = [];
                let hasSchoolCacheEntries = false;
                for (const cls of allClasses) {
                    for (let w = sTu; w <= sDen; w++) {
                        const entry = weekCache[`school|${year}|${cls.id}|${w}`];
                        if (entry && Array.isArray(entry.lessons)) {
                            hasSchoolCacheEntries = true;
                            if (entry.lessons.length > 0) mergedSchoolLessons.push(...entry.lessons);
                        }
                    }
                }
                if (hasSchoolCacheEntries && (existingSchool || mergedSchoolLessons.length > 0)) {
                    toSave.sdbSchoolData = buildSchoolPayloadFromCache(mergedSchoolLessons, sTu, sDen, { source: 'personal_sync' });
                }
                returnPayload = {
                    ok: true,
                    mode: 'personal',
                    count: personalPayload.lessons.length,
                    scannedClasses: targetClasses.length,
                    distinctWeeks: personalPayload.distinctWeeksCount,
                    elapsedSec,
                    totalIssues: personalPayload.analysis.totalIssues
                };
            }

            const freshSchoolLessons = toSave.sdbSchoolData?.lessons || st.sdbSchoolData?.lessons || null;
            const freshPersonalLessons = toSave.sdbSignedData?.lessons || st.sdbSignedData?.lessons || null;
            const hasAnyFreshSdb = (Array.isArray(freshSchoolLessons) && freshSchoolLessons.length > 0) || (Array.isArray(freshPersonalLessons) && freshPersonalLessons.length > 0);
            if (hasAnyFreshSdb && st.lbgKhdhData && Array.isArray(st.lbgKhdhData.lessons) && st.lbgKhdhData.lessons.length > 0 && window.VnEduExcelReader && typeof window.VnEduExcelReader.analyzeLbgLessons === 'function') {
                const lbgMinW = Math.max(1, parseInt(st.khdhMinWeeks, 10) || 2);
                const updatedLbgAnalysis = window.VnEduExcelReader.analyzeLbgLessons(
                    st.lbgKhdhData.lessons,
                    st.lbgKhdhData.hocKy || hocKyForAnalysis,
                    lbgMinW,
                    freshSchoolLessons,
                    freshPersonalLessons
                );
                toSave.lbgKhdhData = { ...st.lbgKhdhData, analysis: updatedLbgAnalysis };
            }
            if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                await new Promise(resolve => safeStorageSet(toSave, resolve));
            }
            console.log(`✅ [VnEdu Tools - DNT] SĐB (${isSchoolMode ? 'toàn trường' : 'cá nhân'}): ${allLessons.length} tiết (${totalTasks} lượt mới, ${cacheHits} lượt đệm) trong ${elapsedSec}s.`);
            return returnPayload;
        } catch (err) {
            if (!isExtContextAlive() || /Extension context invalidated/i.test(String(err?.message || ''))) return { ok: false, error: 'Tiện ích vừa được tải lại — hãy F5 trang vnEdu.' };
            console.warn('⚠️ [VnEdu Tools - DNT] Lỗi tải SĐB đã ký:', err);
            if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                safeStorageSet({ sdbSignedProgress: null });
            }
            return { ok: false, error: err.message || 'Lỗi tải Sổ đầu bài' };
        } finally {
            isFetchingSdbSigned = false;
            activeSdbFetchPromise = null;
            sdbAbortController = null;
        }
        })();
        activeSdbFetchPromise = runFetch;
        return await runFetch;
    }


    // ==================== KÝ SỔ ĐẦU BÀI TRỰC TIẾP QUA API (SIÊU TỐC) ====================
    let isRunningApiSign = false;

    const DEFAULT_SUBJECT_ID_MAP = [
        { mon: 'tin hoc', phanMon: '', mon_hoc_id: '11', phan_mon_id: '0' },
        { mon: 'gdcd', phanMon: '', mon_hoc_id: '9', phan_mon_id: '0' },
        { mon: 'giao duc cong dan', phanMon: '', mon_hoc_id: '9', phan_mon_id: '0' },
        { mon: 'cong nghe', phanMon: '', mon_hoc_id: '10', phan_mon_id: '0' },
        { mon: 'ngu van', phanMon: '', mon_hoc_id: '2', phan_mon_id: '0' },
        { mon: 'ngoai ngu', phanMon: '', mon_hoc_id: '8', phan_mon_id: '0' },
        { mon: 'tieng anh', phanMon: '', mon_hoc_id: '8', phan_mon_id: '0' },
        { mon: 'giao duc the chat', phanMon: '', mon_hoc_id: '97', phan_mon_id: '0' },
        { mon: 'hoat dong trai nghiem', phanMon: '', mon_hoc_id: '102', phan_mon_id: '0' },
        { mon: 'noi dung giao duc cua dia phuong', phanMon: '', mon_hoc_id: '104', phan_mon_id: '0' },
        { mon: 'giao duc dia phuong', phanMon: '', mon_hoc_id: '104', phan_mon_id: '0' },
        { mon: 'nghe thuat', phanMon: 'am nhac', mon_hoc_id: '64', phan_mon_id: '641' },
        { mon: 'nghe thuat', phanMon: 'mi thuat', mon_hoc_id: '64', phan_mon_id: '642' },
        { mon: 'nghe thuat', phanMon: 'my thuat', mon_hoc_id: '64', phan_mon_id: '642' },
        { mon: 'toan', phanMon: 'dai so', mon_hoc_id: '1', phan_mon_id: '2' },
        { mon: 'toan', phanMon: 'hinh hoc', mon_hoc_id: '1', phan_mon_id: '5' },
        { mon: 'toan', phanMon: '', mon_hoc_id: '1', phan_mon_id: '2' },
        { mon: 'lich su va dia li', phanMon: 'lich su', mon_hoc_id: '53', phan_mon_id: '16' },
        { mon: 'lich su va dia li', phanMon: 'dia l', mon_hoc_id: '53', phan_mon_id: '17' },
        { mon: 'khoa hoc tu nhien', phanMon: 'vat l', mon_hoc_id: '81', phan_mon_id: '483309560' },
        { mon: 'khoa hoc tu nhien', phanMon: 'hoa hoc', mon_hoc_id: '81', phan_mon_id: '483309624' },
        { mon: 'khoa hoc tu nhien', phanMon: 'sinh hoc', mon_hoc_id: '81', phan_mon_id: '483309674' }
    ];

    function showCornerAutoSignToast(message) {
        try {
            const doc = document;
            const old = doc.getElementById('vnedu-dnt-corner-toast');
            if (old) old.remove();
            const box = doc.createElement('div');
            box.id = 'vnedu-dnt-corner-toast';
            box.style.cssText = 'position:fixed;top:16px;right:18px;z-index:2147483647;background:linear-gradient(135deg,#047857,#059669);color:#fff;padding:10px 14px;border-radius:9px;box-shadow:0 10px 28px rgba(0,0,0,0.28);font-family:"Segoe UI",Arial,sans-serif;font-size:13px;font-weight:600;display:flex;align-items:center;gap:10px;max-width:360px;border:1px solid #34d399;transition:opacity 0.25s ease;';
            box.innerHTML = `<span style="line-height:1.35;">${String(message).replace(/[<>&]/g, c => ({'<':'&lt;','>':'&gt;','&':'&amp;'}[c]))}</span><button type="button" style="background:rgba(255,255,255,0.2);color:#fff;border:none;border-radius:5px;padding:2px 7px;cursor:pointer;font-weight:700;font-size:12px;">✕</button>`;
            box.querySelector('button').onclick = () => box.remove();
            doc.body.appendChild(box);
        } catch (_) {}
    }

    function createApiSignLiveModal(titleText, rowsMeta) {
        const doc = document;
        const old = doc.getElementById('vnedu-dnt-apisign-modal');
        if (old) old.remove();

        const esc = (s) => String(s ?? '').replace(/[&<>"']/g, m => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[m]));
        const overlay = doc.createElement('div');
        overlay.id = 'vnedu-dnt-apisign-modal';
        overlay.style.cssText = 'position:fixed;inset:0;background:rgba(15,23,42,0.52);z-index:2147483646;display:flex;align-items:center;justify-content:center;padding:18px;font-family:"Segoe UI",Arial,sans-serif;';

        const card = doc.createElement('div');
        card.style.cssText = 'background:#fff;border-radius:10px;width:94vw;max-width:1180px;max-height:88vh;display:flex;flex-direction:column;box-shadow:0 20px 50px rgba(0,0,0,0.35);overflow:hidden;border:2px solid #059669;';

        const thS = 'border:1px solid #cbd5e1;padding:6px 7px;background:#f1f5f9;font-weight:700;text-align:center;white-space:nowrap;';
        const tdC = 'border:1px solid #e2e8f0;padding:5px 7px;text-align:center;vertical-align:middle;white-space:nowrap;';
        const tdL = 'border:1px solid #e2e8f0;padding:5px 7px;text-align:left;vertical-align:middle;';

        const rowsHtml = rowsMeta.map((r, i) => `
            <tr id="vnedu-apisign-row-${i}" data-future="${r.isFuture ? '1' : '0'}" style="${i % 2 ? 'background:#f8fafc;' : ''}${r.isFuture ? 'display:none;' : ''}">
                <td style="${tdC}color:#64748b;font-weight:700;">${i + 1}</td>
                <td style="${tdC}font-weight:600;">${esc(r.ngay || '—')}</td>
                <td style="${tdC}">${esc(r.thuLabel || '—')}</td>
                <td style="${tdC}" class="col-buoi">${esc(r.buoiLabel || '—')}</td>
                <td style="${tdC}font-weight:600;">${esc(r.tiet || '—')}</td>
                <td style="${tdC}font-weight:700;color:#1d4ed8;">${esc(r.lop || '')}</td>
                <td style="${tdL}font-weight:600;">${esc(r.mon || '')}</td>
                <td style="${tdC}font-weight:700;">${esc(r.ppct || '')}</td>
                <td style="${tdL}max-width:280px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;" title="${esc(r.tenBai || '')}">${esc(r.tenBai || '')}</td>
                <td style="${tdL}white-space:normal;word-break:break-word;min-width:110px;max-width:180px;font-weight:600;color:#64748b;" class="col-status">⏳ Chờ kiểm tra</td>
            </tr>
        `).join('');

        card.innerHTML = `
            <div style="display:flex;align-items:center;justify-content:space-between;padding:10px 16px;background:linear-gradient(135deg,#059669,#10b981);color:#fff;gap:10px;">
                <strong id="vnedu-apisign-title" style="font-size:14.5px;">⚡ ${esc(titleText)}</strong>
                <div style="display:flex;align-items:center;gap:8px;">
                    <label style="display:inline-flex;align-items:center;gap:4px;font-size:12px;font-weight:600;background:rgba(255,255,255,0.18);padding:4px 9px;border-radius:6px;cursor:pointer;margin:0;user-select:none;">
                        <input type="checkbox" id="vnedu-apisign-only-today" checked style="margin:0;cursor:pointer;"> Chỉ hiển thị tới hôm nay
                    </label>
                    <button type="button" id="vnedu-apisign-stop" style="background:#f59e0b;color:#fff;border:none;padding:5px 11px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12.5px;">🛑 Dừng</button>
                    <button type="button" id="vnedu-apisign-min" style="background:#0284c7;color:#fff;border:none;padding:5px 11px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12.5px;" title="Thu gọn bảng (bấm vào thanh tiến trình để mở lại)">➖ Thu gọn</button>
                    <button type="button" id="vnedu-apisign-close" style="background:#dc2626;color:#fff;border:none;padding:5px 11px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12.5px;">✕ Đóng</button>
                </div>
            </div>
            <div style="padding:8px 16px;background:#f8fafc;border-bottom:1px solid #e2e8f0;">
                <div style="display:flex;justify-content:space-between;align-items:center;font-size:12.5px;font-weight:600;color:#334155;margin-bottom:5px;">
                    <span id="vnedu-apisign-status">Đang khởi tạo...</span>
                    <span id="vnedu-apisign-pct" style="color:#059669;font-weight:700;">0%</span>
                </div>
                <div style="height:9px;background:#e2e8f0;border-radius:999px;overflow:hidden;">
                    <div id="vnedu-apisign-bar" style="height:100%;width:0%;background:linear-gradient(90deg,#059669,#10b981);transition:width 0.18s ease;"></div>
                </div>
                <div id="vnedu-apisign-missing-box" style="display:none;margin-top:8px;padding:8px 10px;background:#fff7ed;border:1px solid #fb923c;border-radius:8px;font-size:12px;color:#9a3412;"></div>
            </div>
            <div style="flex:1;overflow:auto;padding:10px 14px;">
                <table style="width:100%;border-collapse:collapse;font-size:12px;color:#0f172a;">
                    <thead>
                        <tr>
                            <th style="${thS}width:34px;">#</th>
                            <th style="${thS}">Ngày</th>
                            <th style="${thS}">Thứ</th>
                            <th style="${thS}">Buổi</th>
                            <th style="${thS}">Tiết</th>
                            <th style="${thS}">Lớp</th>
                            <th style="${thS}">Môn học</th>
                            <th style="${thS}">PPCT</th>
                            <th style="${thS}">Tên bài dạy</th>
                            <th style="${thS}">Trạng thái</th>
                        </tr>
                    </thead>
                    <tbody>${rowsHtml}</tbody>
                </table>
            </div>
        `;
        overlay.appendChild(card);
        doc.body.appendChild(overlay);

        const applyOnlyTodayFilter = () => {
            const onlyToday = card.querySelector('#vnedu-apisign-only-today')?.checked === true;
            card.querySelectorAll('tbody tr[data-future="1"]').forEach(tr => {
                tr.style.display = onlyToday ? 'none' : '';
            });
        };
        const onlyTodayChk = card.querySelector('#vnedu-apisign-only-today');
        if (onlyTodayChk) onlyTodayChk.addEventListener('change', applyOnlyTodayFilter);

        const minimize = () => { overlay.style.display = 'none'; };
        card.querySelector('#vnedu-apisign-min').onclick = minimize;
        card.querySelector('#vnedu-apisign-close').onclick = minimize;
        overlay.addEventListener('click', (e) => { if (e.target === overlay) minimize(); });
        card.querySelector('#vnedu-apisign-stop').onclick = () => {
            safeStorageSet({ stopAuto: true });
            const stEl = card.querySelector('#vnedu-apisign-status');
            if (stEl) stEl.textContent = '🛑 Đang dừng theo yêu cầu...';
        };

        return {
            setProgress(pct, text) {
                const p = Math.max(0, Math.min(100, Math.round(pct)));
                const bar = card.querySelector('#vnedu-apisign-bar');
                const pctEl = card.querySelector('#vnedu-apisign-pct');
                const stEl = card.querySelector('#vnedu-apisign-status');
                if (bar) bar.style.width = `${p}%`;
                if (pctEl) pctEl.textContent = `${p}%`;
                if (stEl && text) stEl.textContent = text;
            },
            setTitle(text) {
                const tEl = card.querySelector('#vnedu-apisign-title');
                if (tEl) tEl.textContent = text;
            },
            showMissingBanner(items, onOpenStats) {
                const box = card.querySelector('#vnedu-apisign-missing-box');
                if (!box) return;
                if (!Array.isArray(items) || items.length === 0) {
                    box.style.display = 'none';
                    box.innerHTML = '';
                    return;
                }
                const listHtml = items.map(it => {
                    const reason = it._missReason ? ` <span style="color:#b45309;">(${esc(it._missReason)})</span>` : '';
                    return `<div style="margin-top:3px;">• <b>${esc(it.lop || '')}</b> — ${esc(it.mon || '')} (${esc(it.thuLabel || '')} ${esc(it.ngay || '')}, ${esc(it.buoi || '')}${it.tiet && it.tiet !== '—' ? `, Tiết ${esc(it.tiet)}` : ''}: thiếu <b>${it.soTiet || 1}</b> tiết)${reason}</div>`;
                }).join('');
                box.innerHTML = `
                    <div style="display:flex;align-items:center;justify-content:space-between;gap:8px;flex-wrap:wrap;">
                        <strong>⚠️ Chi tiết các tiết còn sót:</strong>
                        ${typeof onOpenStats === 'function' ? '<button type="button" id="vnedu-apisign-open-stats" style="background:#ea580c;color:#fff;border:none;padding:4px 10px;border-radius:6px;cursor:pointer;font-weight:700;font-size:11.5px;">📊 Xem bảng Thống kê</button>' : ''}
                    </div>
                    ${listHtml}
                `;
                box.style.display = 'block';
                const btn = box.querySelector('#vnedu-apisign-open-stats');
                if (btn && typeof onOpenStats === 'function') {
                    btn.onclick = () => onOpenStats();
                }
            },
            updateRow(idx, statusText, color, bg, buoiLabel, isFutureFlag) {
                const tr = card.querySelector(`#vnedu-apisign-row-${idx}`);
                if (!tr) return;
                if (isFutureFlag === true) {
                    tr.dataset.future = '1';
                    applyOnlyTodayFilter();
                }
                if (bg) tr.style.background = bg;
                if (buoiLabel) {
                    const bTd = tr.querySelector('.col-buoi');
                    if (bTd) bTd.textContent = buoiLabel;
                }
                const sTd = tr.querySelector('.col-status');
                if (sTd) {
                    sTd.textContent = statusText;
                    sTd.style.color = color || '#334155';
                }
            },
            appendExtraRow(ngayTxt, thuTxt, lopTxt, monTxt, tenBaiTxt, statusTxt, color, bg) {
                const tbody = card.querySelector('tbody');
                if (!tbody) return;
                const tr = doc.createElement('tr');
                tr.style.background = bg || '#f0fdf4';
                tr.innerHTML = `
                    <td style="${tdC}font-weight:700;color:#b45309;">👑</td>
                    <td style="${tdC}font-weight:600;">${esc(ngayTxt)}</td>
                    <td style="${tdC}font-weight:700;color:#b45309;">${esc(thuTxt)}</td>
                    <td style="${tdC}">—</td>
                    <td style="${tdC}">—</td>
                    <td style="${tdC}font-weight:700;color:#1d4ed8;">${esc(lopTxt)}</td>
                    <td style="${tdL}font-weight:700;color:#b45309;">${esc(monTxt)}</td>
                    <td style="${tdC}">—</td>
                    <td style="${tdL}max-width:280px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;" title="${esc(tenBaiTxt)}">${esc(tenBaiTxt)}</td>
                    <td style="${tdL}white-space:nowrap;font-weight:700;color:${color || '#047857'};">${esc(statusTxt)}</td>
                `;
                tbody.appendChild(tr);
            },
            hideStopBtn() {
                const sb = card.querySelector('#vnedu-apisign-stop');
                if (sb) sb.style.display = 'none';
            },
            show() { overlay.style.display = 'flex'; },
            close() { overlay.remove(); }
        };
    }

    async function runApiSignSdb(options = {}) {
        if (isRunningApiSign) return { ok: false, error: 'Đang chạy Ký SĐB bằng API...' };
        isRunningApiSign = true;

        const appendLog = (text) => new Promise(resolve => {
            safeStorageGet(['autoLogs'], (res) => {
                let logs = Array.isArray(res.autoLogs) ? res.autoLogs : [];
                const tStr = new Date().toLocaleTimeString('vi-VN', { hour12: false });
                logs.push(`[${tStr}] ${text}`);
                if (logs.length > 150) logs = logs.slice(-150);
                safeStorageSet({ autoLogs: logs, currentStatus: text }, resolve);
            });
        });
        const setProg = (current, total, label, pctOverride = null) => new Promise(resolve => {
            const percent = pctOverride !== null ? pctOverride : (total > 0 ? Math.min(100, Math.round((current / total) * 100)) : 0);
            safeStorageSet({ progressData: { current, total, percent, label } }, resolve);
        });
        const isStopped = () => new Promise(resolve => safeStorageGet(['stopAuto'], r => resolve(r.stopAuto === true)));

        try {
            await new Promise(resolve => safeStorageSet({ isRunning: true, stopAuto: false }, resolve));
            await setProg(0, 0, '⚡ Khởi tạo Ký SĐB qua API...', 3);
            await appendLog('⚡ Bắt đầu Ký SĐB trực tiếp qua API (tự đồng bộ điểm danh)...');

            const st = await new Promise(resolve => safeStorageGet([
                'loginInfo', 'schoolClassesInfo', 'lbgKhdhData', 'schoolWeeks',
                'savedConfig', 'savedTasks', 'signAllKHDH', 'savedStudentsByClass'
            ], resolve));

            const info = { ...(st.loginInfo || {}), ...(latestLoginInfoFromPage || {}) };
            const token = info.myToken || '';
            const uid = info.myUserId || '';
            const year = String(info.namHoc || new Date().getFullYear()).trim();
            if (!token || !uid) throw new Error('Thiếu myToken hoặc myUserId. Hãy F5 trang vnEdu!');

            let allClasses = st.schoolClassesInfo?.classes || [];
            if (allClasses.length === 0) {
                const fetchedCls = await fetchAllClassesFromVnEdu(info);
                allClasses = fetchedCls?.classes || [];
            }
            if (allClasses.length === 0) throw new Error('Chưa có danh sách lớp & ID lớp.');

            let khdhData = st.lbgKhdhData;
            if (!khdhData || !Array.isArray(khdhData.lessons) || khdhData.lessons.length === 0 || !khdhData.lessons.some(l => l.ngayFull)) {
                await appendLog('🔄 Đang tải Lịch báo giảng (KHDH) để lấy đủ ngày/tiết/tên bài...');
                const syncRes = await fetchLbgAssignmentsFromVnEdu(info, 'ALL', false);
                if (!syncRes || !syncRes.ok) throw new Error(syncRes?.error || 'Không tải được Lịch báo giảng.');
                const st2 = await new Promise(resolve => safeStorageGet(['lbgKhdhData'], resolve));
                khdhData = st2.lbgKhdhData;
            }

            const lessonsAll = Array.isArray(khdhData?.lessons) ? khdhData.lessons : [];
            if (lessonsAll.length === 0) throw new Error('Lịch báo giảng chưa có tiết nào.');

            const origin = (window.location && window.location.origin && window.location.origin !== 'null') ? window.location.origin : 'https://vnedu.vn';
            const cfg = st.savedConfig || {};
            const signAllKHDH = true;
            const tasks = Array.isArray(st.savedTasks) ? st.savedTasks : [];
            const studentsByClass = st.savedStudentsByClass || {};

            // Xác định tuần cần ký
            let targetWeek = String(options.weekFilter || 'CURRENT').trim();
            if (targetWeek === 'CURRENT') {
                const detectedCur = await fetchCurrentWeekFromVnEdu(origin, token, year, st.schoolWeeks || [], lessonsAll);
                targetWeek = String(detectedCur || '');
            }
            await appendLog(`📅 Phạm vi tuần cần ký: ${targetWeek === 'ALL' ? 'Tất cả tuần' : `Tuần ${targetWeek}`}`);

            const isRestText = (txt) => /^(nghi|nghi le|nghi tet|nghi day|tam nghi|khong day)\b/i.test(normVnStr(txt));
            const taskFilterSet = new Set();
            tasks.forEach(t => {
                const l = String(t.lop || '').trim().toUpperCase();
                const m = normVnStr(t.mon || '');
                if (l && m) taskFilterSet.add(`${l}||${m}`);
            });

            const candidates = lessonsAll.filter(ls => {
                const wMatch = String(ls.weekKey || ls.weekLabel || '').match(/\d+/);
                const wNum = wMatch ? wMatch[0] : '';
                if (targetWeek && targetWeek !== 'ALL' && wNum !== targetWeek) return false;
                if (isRestText(ls.tenBai) || isRestText(ls.trangThai) || isRestText(ls.ghiChu)) return false;
                const ppct = Array.isArray(ls.ppctNums) && ls.ppctNums.length > 0 ? ls.ppctNums[0] : parseInt(ls.ppctRaw, 10);
                if (!ppct || ppct <= 0) return false;
                if (signAllKHDH || taskFilterSet.size === 0) return true;
                const lopUp = String(ls.lop || '').trim().toUpperCase();
                const fullMonNorm = normVnStr(ls.phanMon ? `${ls.mon} (${ls.phanMon})` : ls.mon);
                const monNorm = normVnStr(ls.mon);
                for (const key of taskFilterSet) {
                    const [tLop, tMon] = key.split('||');
                    if (tLop === lopUp && (fullMonNorm.includes(tMon) || monNorm.includes(tMon) || tMon.includes(monNorm))) {
                        return true;
                    }
                }
                return false;
            });

            if (candidates.length === 0) {
                await setProg(1, 1, 'Không có tiết nào cần ký theo tuần/bộ lọc hiện tại', 100);
                await appendLog('ℹ️ Không tìm thấy tiết nào trong KHDH khớp tuần & danh sách lớp-môn.');
                return { ok: true, signed: 0, skipped: 0, errors: 0 };
            }

            const classByName = new Map();
            allClasses.forEach(c => classByName.set(String(c.tenLop || '').trim().toUpperCase(), c));

            // Gán chỉ số dòng cho từng tiết và mở ngay bảng trực quan tiến độ Ký SĐB qua API
            const _nowInit = new Date();
            const _todayEndInit = new Date(_nowInit.getFullYear(), _nowInit.getMonth(), _nowInit.getDate(), 23, 59, 59, 999).getTime();
            const rowsMeta = candidates.map((ls, idx) => {
                ls.__rowIdx = idx;
                const ppct = Array.isArray(ls.ppctNums) && ls.ppctNums.length > 0 ? String(ls.ppctNums[0]) : String(parseInt(ls.ppctRaw, 10) || '');
                const tietM = String(ls.tietTkb || '').match(/\d+/);
                const thuNum = ls.thuNum || parseInt(String(ls.thu || '').match(/\d/)?.[0] || '0', 10);
                let isFuture = false;
                const dm = String(ls.ngayFull || '').match(/^(\d{1,2})\/(\d{1,2})\/(\d{4})$/);
                if (dm) {
                    const dMs = new Date(parseInt(dm[3], 10), parseInt(dm[2], 10) - 1, parseInt(dm[1], 10), 12, 0, 0).getTime();
                    if (!isNaN(dMs) && dMs > _todayEndInit) isFuture = true;
                }
                return {
                    ngay: ls.ngayFull || ls.ngay || '—',
                    thuLabel: thuNum ? `Thứ ${thuNum}` : (ls.thu || '—'),
                    buoiLabel: ls.buoi === '2' ? 'Chiều' : (ls.buoi === '1' ? 'Sáng' : '—'),
                    tiet: tietM ? `Tiết ${tietM[0]}` : (ls.tietTkb || '—'),
                    lop: String(ls.lop || '').toUpperCase(),
                    mon: ls.phanMon ? `${ls.mon} (${ls.phanMon})` : (ls.mon || ''),
                    ppct,
                    tenBai: ls.tenBai || '',
                    isFuture
                };
            });
            const isSilentAuto = options.silentAuto === true;
            const allowOverwriteSdb = cfg.ghiDeSdb === true && !isSilentAuto;
            const currentTeacherNorm = normVnStr(info?.hoTen || cfg.tenGiaoVien || '');
            if (allowOverwriteSdb) {
                await appendLog('♻️ Chế độ Ghi đè SĐB đang BẬT: sẽ ký đè các tiết đã ký của bạn theo cấu hình mới.');
            }
            const liveModal = isSilentAuto
                ? { setProgress() {}, setTitle() {}, updateRow() {}, appendExtraRow() {}, hideStopBtn() {}, showMissingBanner() {}, show() {}, close() {} }
                : createApiSignLiveModal(
                    `Ký SĐB trực tiếp qua API — ${targetWeek === 'ALL' ? 'Tất cả tuần' : `Tuần ${targetWeek}`} (${candidates.length} tiết theo LBG)`,
                    rowsMeta
                );

            const bellStWrap = await new Promise(resolve => safeStorageGet(['mobileBellSettings'], resolve));
            const activeBellCfg = bellStWrap.mobileBellSettings || null;
            // Ký tự động: TUYỆT ĐỐI chỉ ký các tiết đã hoàn thành theo giờ trống (không bao giờ ký trước hàng loạt)
            const effectiveCandidates = isSilentAuto
                ? candidates.filter(ls => isLessonFinishedByBell(ls.ngayFull || ls.ngay, ls.buoi, ls.tietTkb, activeBellCfg))
                : candidates;
            if (isSilentAuto && effectiveCandidates.length === 0) {
                await setProg(1, 1, 'Chưa có tiết nào hoàn thành để tự động ký', 100);
                await appendLog('⏳ Ký tự động: chưa có tiết nào hoàn thành theo giờ dạy → bỏ qua, không ký trước.');
                return { ok: true, signed: 0, skipped: 0, errors: 0 };
            }

            // Nhóm theo (lop||tuan) để mỗi lớp-tuần chỉ tải HTML SĐB 1 lần
            const groupByLopWeek = new Map();
            effectiveCandidates.forEach(ls => {
                const lopUp = String(ls.lop || '').trim().toUpperCase();
                const wMatch = String(ls.weekKey || ls.weekLabel || '').match(/\d+/);
                const wNum = wMatch ? wMatch[0] : targetWeek;
                const gKey = `${lopUp}||${wNum}`;
                if (!groupByLopWeek.has(gKey)) groupByLopWeek.set(gKey, { lop: lopUp, tuan: wNum, lessons: [] });
                groupByLopWeek.get(gKey).lessons.push(ls);
            });

            // Helper random KT miệng giống auto-sign.js
            const getRandInt = (a, b) => {
                const mn = Math.min(a, b), mx = Math.max(a, b);
                return Math.floor(Math.random() * (mx - mn + 1)) + mn;
            };
            const pickUserKtVal = () => {
                const raw = cfg.kiemTraMieng !== undefined && cfg.kiemTraMieng !== 'RANDOM'
                    ? String(cfg.kiemTraMieng).trim()
                    : 'Không';
                if (!raw) return '';
                const parts = raw.split(';').map(s => s.trim()).filter(Boolean);
                return parts.length ? parts[Math.floor(Math.random() * parts.length)] : '';
            };
            const genKtMieng = (tenLop) => {
                const fallbackVal = pickUserKtVal();
                if (!cfg.randomKTMieng) return fallbackVal;
                const xsNhapDiem = cfg.ktXacSuatNhapDiem !== undefined && cfg.ktXacSuatNhapDiem !== ''
                    ? Math.min(100, Math.max(0, parseFloat(cfg.ktXacSuatNhapDiem) || 0))
                    : (cfg.ktTyLeKhong !== undefined ? Math.min(100, Math.max(0, 100 - (parseFloat(cfg.ktTyLeKhong) || 0))) : 50);
                if (xsNhapDiem <= 0 || Math.random() * 100 >= xsNhapDiem) return fallbackVal;
                const list = studentsByClass[String(tenLop || '').toUpperCase()];
                if (!Array.isArray(list) || list.length === 0) return fallbackVal;
                const cnt = getRandInt(Number(cfg.ktMinHs) || 1, Number(cfg.ktMaxHs) || 2);
                if (cnt <= 0) return fallbackVal;
                const pool = list.slice();
                for (let i = pool.length - 1; i > 0; i--) {
                    const j = Math.floor(Math.random() * (i + 1));
                    [pool[i], pool[j]] = [pool[j], pool[i]];
                }
                const picked = pool.slice(0, Math.min(cnt, pool.length));
                const useFull = cfg.ktKieuTen === 'hoten';
                const minD = Number(cfg.ktMinDiem) || 7, maxD = Number(cfg.ktMaxDiem) || 9;
                return picked.map(full => {
                    const parts = full.trim().split(/\s+/);
                    const disp = useFull ? full.trim() : (parts[parts.length - 1] || full.trim());
                    return `${disp} ${getRandInt(minD, maxD)}đ`;
                }).join(', ');
            };
            const pickComment = (raw, fb = 'Lớp chú ý') => {
                const lines = String(raw || fb).split(/\r?\n/).map(s => s.trim()).filter(Boolean);
                return lines.length ? lines[Math.floor(Math.random() * lines.length)] : fb;
            };
            const normVnKeepTone = (s) => String(s || '').normalize('NFC').toLowerCase().replace(/\s+/g, ' ').trim();
            const isTestLessonTitle = (tenBai) => {
                const rawTitle = String(tenBai || '').trim();
                if (!rawTitle) return false;
                const rawKeys = String(
                    cfg.dauHieuNhanBiet !== undefined && cfg.dauHieuNhanBiet !== null && String(cfg.dauHieuNhanBiet).trim() !== ''
                        ? cfg.dauHieuNhanBiet
                        : 'Kiểm tra'
                );
                const ignoreAccents = cfg.dauHieuKhongDau !== false;
                const normFn = ignoreAccents ? normVnStr : normVnKeepTone;
                const normTitle = normFn(rawTitle);
                if (!normTitle) return false;
                const keywords = rawKeys.split(/[,;|\r\n]+/).map(k => normFn(k)).filter(Boolean);
                return keywords.some(k => normTitle.includes(k));
            };
            const pickLessonComment = (tenBai) => {
                return isTestLessonTitle(tenBai)
                    ? pickComment(cfg.nhanXetKiemTra, 'Lớp nghiêm túc')
                    : pickComment(cfg.nhanXet, 'Lớp chú ý');
            };
            const mapXepLoaiId = (xl) => {
                const n = normVnStr(xl || 'tot');
                if (n.includes('kha')) return '2';
                if (n.includes('trung binh') || n === 'tb') return '3';
                if (n.includes('yeu')) return '4';
                return '1';
            };

            const learnedSubjectMap = [];
            const resolveSubjectIds = (monRaw, phanMonRaw) => {
                const mNorm = normVnStr(monRaw);
                const pmNorm = normVnStr(phanMonRaw);
                const searchList = [...learnedSubjectMap, ...DEFAULT_SUBJECT_ID_MAP];
                if (pmNorm) {
                    const exact = searchList.find(x => (x.mon === mNorm || mNorm.includes(x.mon) || x.mon.includes(mNorm)) && x.phanMon && (x.phanMon === pmNorm || pmNorm.includes(x.phanMon) || x.phanMon.includes(pmNorm)));
                    if (exact) return exact;
                }
                const byMon = searchList.find(x => (x.mon === mNorm || mNorm.includes(x.mon) || x.mon.includes(mNorm)) && (!pmNorm || !x.phanMon));
                if (byMon) return byMon;
                return searchList.find(x => mNorm.includes(x.mon) || x.mon.includes(mNorm)) || null;
            };

            let signed = 0, overwritten = 0, skipped = 0, skippedFuture = 0, errors = 0, processed = 0;
            const ppctAnomalies = [];
            const totalLessons = candidates.length;
            const saveUrl = `${origin}/v5/?call=app.sodaubai.serv.so_dau_bai.save&app_nam_hoc=${year}&my_token=${encodeURIComponent(token)}`;
            const tRunStart = performance.now();

            // Ngày hiện tại (00:00:00 local) để lọc sớm các tiết chưa đến ngày dạy (tránh gửi POST bị vnEdu từ chối)
            const nowDate = new Date();
            const todayEndMs = new Date(nowDate.getFullYear(), nowDate.getMonth(), nowDate.getDate(), 23, 59, 59, 999).getTime();
            const parseVnDateMs = (dStr) => {
                const m = String(dStr || '').match(/^(\d{1,2})\/(\d{1,2})\/(\d{4})$/);
                if (!m) return NaN;
                return new Date(parseInt(m[3], 10), parseInt(m[2], 10) - 1, parseInt(m[1], 10), 12, 0, 0).getTime();
            };

            // Bộ đệm log giúp không phải await chrome.storage cho từng dòng bỏ qua
            let pendingLogs = [];
            let flushTimer = null;
            const flushLogsNow = () => new Promise(resolve => {
                if (flushTimer) { clearTimeout(flushTimer); flushTimer = null; }
                if (pendingLogs.length === 0) return resolve();
                const batch = pendingLogs;
                pendingLogs = [];
                safeStorageGet(['autoLogs'], (res) => {
                    let logs = Array.isArray(res.autoLogs) ? res.autoLogs : [];
                    logs.push(...batch);
                    if (logs.length > 150) logs = logs.slice(-150);
                    safeStorageSet({ autoLogs: logs, currentStatus: batch[batch.length - 1] }, resolve);
                });
            });
            const pushLogFast = (text) => {
                const tStr = new Date().toLocaleTimeString('vi-VN', { hour12: false });
                pendingLogs.push(`[${tStr}] ${text}`);
                if (!flushTimer) flushTimer = setTimeout(() => { flushLogsNow(); }, 180);
            };

            // Lọc trước các lớp-tuần có ít nhất 1 tiết <= hôm nay; các tiết tương lai bỏ qua ngay không cần tải SĐB
            const activeGroups = [];
            for (const grp of groupByLopWeek.values()) {
                const eligible = [];
                for (const ls of grp.lessons) {
                    const dMs = parseVnDateMs(ls.ngayFull);
                    if (!isNaN(dMs) && dMs > todayEndMs) {
                        skippedFuture++;
                        processed++;
                        liveModal.updateRow(ls.__rowIdx, '📅 Chưa đến ngày', '#64748b', '#f8fafc', undefined, true);
                        pushLogFast(`📅 [${grp.lop} T${grp.tuan}] ${ls.mon} (${ls.ngayFull}) chưa đến ngày dạy → bỏ qua.`);
                    } else {
                        eligible.push(ls);
                    }
                }
                if (eligible.length > 0) {
                    activeGroups.push({ ...grp, lessons: eligible });
                }
            }

            // Chạy song song 6 luồng theo từng lớp-tuần để tốc độ nhanh gấp 5–6 lần
            const API_SIGN_CONCURRENCY = Math.min(getAdaptiveNetworkProfile({ cap: 6, background: false }).initial, Math.max(1, activeGroups.length));
            let grpCursor = 0;
            let lastProgUpdate = 0;
            const updateProgThrottled = (force = false) => {
                const nowMs = performance.now();
                if (!force && nowMs - lastProgUpdate < 180) return;
                lastProgUpdate = nowMs;
                const pctNow = totalLessons > 0 ? Math.round((processed / totalLessons) * 100) : 0;
                const progText = `⚡ Ký API (${API_SIGN_CONCURRENCY} luồng): ${processed}/${totalLessons} tiết (Ký ${signed}${overwritten ? ` • Đè ${overwritten}` : ''} | Đã ký sẵn ${skipped}${skippedFuture ? ` | Chưa đến ngày ${skippedFuture}` : ''})`;
                setProg(processed, totalLessons, progText);
                liveModal.setProgress(pctNow, progText);
            };
            updateProgThrottled(true);

            const processGroup = async (grp) => {
                if (await isStopped()) return;
                const clsObj = classByName.get(grp.lop);
                if (!clsObj || !clsObj.id) {
                    pushLogFast(`⚠️ Bỏ qua lớp ${grp.lop}: không tìm thấy ID lớp.`);
                    errors += grp.lessons.length;
                    processed += grp.lessons.length;
                    updateProgThrottled();
                    return;
                }
                const khoiNum = String(clsObj.khoi || (grp.lop.match(/^\d+/)?.[0] || '6')).trim();
                const capHoc = parseInt(khoiNum, 10) >= 10 ? '3' : (parseInt(khoiNum, 10) <= 5 ? '1' : '2');

                const occupiedSlots = new Set();
                const occupiedSlotMap = new Map();
                const signedMonPpct = new Set();
                const signedMonPpctMap = new Map();
                let countSang = 0, countChieu = 0;
                const dateByThu = new Map();
                try {
                    const sdbUrl = `${origin}/v5/?load=app.sodaubai.serv.so_dau_bai&capHoc=${capHoc}&lopHoc=${clsObj.id}&khoiHoc=${khoiNum}&tuanHoc=${grp.tuan}&my_token=${encodeURIComponent(token)}&app_nam_hoc=${year}`;
                    const rHtml = await fetch(sdbUrl, { credentials: 'include' });
                    if (rHtml.ok) {
                        const docHtml = new DOMParser().parseFromString(await rHtml.text(), 'text/html');
                        docHtml.querySelectorAll('tr').forEach(tr => {
                            const txt = tr.textContent || tr.innerText || '';
                            const dm = txt.match(/(\d{2}\/\d{2}\/\d{4})/);
                            const td = tr.querySelector('td[chitiet_id]');
                            if (dm && td && td.getAttribute('thu')) {
                                dateByThu.set(String(td.getAttribute('thu')).trim(), dm[1]);
                            }
                        });
                        docHtml.querySelectorAll('td[chitiet_id]').forEach(td => {
                            const ctId = (td.getAttribute('chitiet_id') || '').trim();
                            const diem = (td.getAttribute('diem') || '').trim();
                            const mId = (td.getAttribute('mon_hoc_id') || '').trim();
                            const pmId = (td.getAttribute('phan_mon_id') || '0').trim();
                            const thu = (td.getAttribute('thu') || '').trim();
                            const buoi = (td.getAttribute('buoi') || '').trim();
                            const tiet = (td.getAttribute('tiet') || '').trim();
                            const ppct = (td.getAttribute('tiet_ppct') || '').trim();
                            const gvKyThay = (td.getAttribute('gv_ky_thay') || '').trim();
                            if (ctId && (diem || mId)) {
                                const tr = td.closest('tr');
                                const cells = tr ? Array.from(tr.children) : [];
                                const lastCell = cells.length > 0 ? cells[cells.length - 1] : null;
                                const gvText = [
                                    lastCell?.textContent || lastCell?.innerText || '',
                                    lastCell?.getAttribute?.('title') || '',
                                    gvKyThay
                                ].filter(Boolean).join(' ');
                                const gvNorm = normVnStr(gvText);
                                const slotMeta = { ctId, mId, pmId, ppct, thu, buoi, tiet, gvNorm };
                                occupiedSlots.add(`${thu}|${buoi}|${tiet}`);
                                occupiedSlotMap.set(`${thu}|${buoi}|${tiet}`, slotMeta);
                                if (buoi === '1') countSang++;
                                else if (buoi === '2') countChieu++;
                                if (mId && ppct) {
                                    signedMonPpct.add(`${mId}|${pmId}|${ppct}`);
                                    signedMonPpctMap.set(`${mId}|${pmId}|${ppct}`, slotMeta);
                                }
                                if (mId) {
                                    const monTxt = (cells[cells.indexOf(td) + 2]?.textContent || cells[cells.indexOf(td) + 2]?.innerText || '').replace(/\s+/g, ' ').trim();
                                    if (monTxt) {
                                        const pmM = monTxt.match(/^(.+?)\s*\(([^)]+)\)$/);
                                        const mName = normVnStr(pmM ? pmM[1] : monTxt);
                                        const pmName = normVnStr(pmM ? pmM[2] : '');
                                        if (!learnedSubjectMap.some(x => x.mon_hoc_id === mId && x.phan_mon_id === pmId)) {
                                            learnedSubjectMap.push({ mon: mName, phanMon: pmName, mon_hoc_id: mId, phan_mon_id: pmId });
                                        }
                                    }
                                }
                            }
                        });
                    }
                } catch (_) {}

                const defaultBuoi = countChieu > countSang ? '2' : '1';
                let clsSkipped = 0;

                // Rà soát nhanh nhảy/trùng PPCT trong tuần của từng môn-lớp để cảnh báo (tuyệt đối không chặn ký)
                const ppctByMonInGrp = new Map();
                grp.lessons.forEach(lsItem => {
                    const mKey = normVnStr(lsItem.phanMon ? `${lsItem.mon}|${lsItem.phanMon}` : lsItem.mon);
                    const pNum = Array.isArray(lsItem.ppctNums) && lsItem.ppctNums.length > 0
                        ? Number(lsItem.ppctNums[0])
                        : parseInt(lsItem.ppctRaw, 10);
                    if (!mKey || !pNum || pNum <= 0) return;
                    if (!ppctByMonInGrp.has(mKey)) ppctByMonInGrp.set(mKey, { mon: lsItem.mon, nums: [] });
                    ppctByMonInGrp.get(mKey).nums.push(pNum);
                });
                ppctByMonInGrp.forEach(entry => {
                    const arr = entry.nums;
                    for (let k = 1; k < arr.length; k++) {
                        const prev = arr[k - 1], cur = arr[k];
                        if (cur === prev) {
                            const w = `${grp.lop} • ${entry.mon}: Trùng tiết PPCT ${cur}`;
                            if (!ppctAnomalies.includes(w)) ppctAnomalies.push(w);
                        } else if (cur - prev > 1) {
                            const w = `${grp.lop} • ${entry.mon}: Nhảy tiết PPCT (${prev} → ${cur})`;
                            if (!ppctAnomalies.includes(w)) ppctAnomalies.push(w);
                        }
                    }
                });

                for (const ls of grp.lessons) {
                    if (await isStopped()) break;
                    processed++;
                    const sub = resolveSubjectIds(ls.mon, ls.phanMon);
                    if (!sub) {
                        errors++;
                        pushLogFast(`⚠️ [${grp.lop}] Không rõ mã môn "${ls.mon}${ls.phanMon ? ' (' + ls.phanMon + ')' : ''}", bỏ qua.`);
                        updateProgThrottled();
                        continue;
                    }
                    const ppct = Array.isArray(ls.ppctNums) && ls.ppctNums.length > 0 ? String(ls.ppctNums[0]) : String(parseInt(ls.ppctRaw, 10) || '');
                    const tietNumMatch = String(ls.tietTkb || '').match(/\d+/);
                    const tiet = tietNumMatch ? tietNumMatch[0] : '1';
                    const thu = String(ls.thuNum || (String(ls.thu || '').match(/\d/)?.[0]) || '2');
                    const ngay = ls.ngayFull || dateByThu.get(thu) || '';
                    if (!ngay) {
                        errors++;
                        pushLogFast(`⚠️ [${grp.lop}] Thiếu ngày dạy cho ${ls.mon} PPCT ${ppct}, bỏ qua.`);
                        updateProgThrottled();
                        continue;
                    }
                    const dMs = parseVnDateMs(ngay);
                    if (!isNaN(dMs) && dMs > todayEndMs) {
                        skippedFuture++;
                        pushLogFast(`📅 [${grp.lop} T${grp.tuan}] ${ls.mon} (${ngay}) chưa đến ngày dạy → bỏ qua.`);
                        updateProgThrottled();
                        continue;
                    }

                    let recordId = '0';
                    let isOverwriteAction = false;
                    let thuToSave = thu;
                    let tietToSave = tiet;
                    let buoi = (() => {
                        const nb = normVnStr(ls.buoi || '');
                        if (nb === '2' || nb.includes('chieu')) return '2';
                        if (nb === '1' || nb.includes('sang')) return '1';
                        return '';
                    })();

                    const isOwnExisting = (ex) => {
                        if (!ex) return false;
                        if (ex.mId && ex.mId === sub.mon_hoc_id) return true;
                        if (currentTeacherNorm && ex.gvNorm && (ex.gvNorm.includes(currentTeacherNorm) || currentTeacherNorm.includes(ex.gvNorm))) return true;
                        return false;
                    };

                    if (!buoi) {
                        const altBuoi = defaultBuoi === '1' ? '2' : '1';
                        if (!occupiedSlots.has(`${thuToSave}|${defaultBuoi}|${tietToSave}`)) buoi = defaultBuoi;
                        else if (!occupiedSlots.has(`${thuToSave}|${altBuoi}|${tietToSave}`)) buoi = altBuoi;
                        else buoi = defaultBuoi;
                    }

                    let ppctWarnLabel = '';
                    if (ls.ppctIssueMessage) {
                        ppctWarnLabel = String(ls.ppctIssueMessage).trim();
                        const warnLine = `${grp.lop} • ${ls.mon} (PPCT ${ppct}): ${ppctWarnLabel}`;
                        if (!ppctAnomalies.includes(warnLine)) ppctAnomalies.push(warnLine);
                    }

                    const ppctKey = `${sub.mon_hoc_id}|${sub.phan_mon_id}|${ppct}`;
                    if (signedMonPpct.has(ppctKey)) {
                        const ex = signedMonPpctMap.get(ppctKey);
                        const isSameSlot = ex &&
                            String(ex.thu || '') === String(thuToSave) &&
                            (!buoi || String(ex.buoi || '') === String(buoi)) &&
                            String(ex.tiet || '') === String(tietToSave);
                        if (isSameSlot) {
                            if (!allowOverwriteSdb || !ex || !ex.ctId) {
                                skipped++;
                                clsSkipped++;
                                liveModal.updateRow(ls.__rowIdx, '✅ Đã ký từ trước', '#15803d', '#f0fdf4', buoi === '2' ? 'Chiều' : 'Sáng');
                                updateProgThrottled();
                                continue;
                            }
                            if (!isOwnExisting(ex)) {
                                skipped++;
                                clsSkipped++;
                                liveModal.updateRow(ls.__rowIdx, '⚠️ Tiết của GV khác', '#b45309', '#fef3c7', ex.buoi === '2' ? 'Chiều' : 'Sáng');
                                updateProgThrottled();
                                continue;
                            }
                            recordId = ex.ctId;
                            isOverwriteAction = true;
                        } else {
                            // Trùng số PPCT ở 2 tiết khác nhau -> CHỈ CẢNH BÁO, VẪN TIẾN HÀNH KÝ TIẾT NÀY!
                            ppctWarnLabel = `Trùng PPCT ${ppct} với Thứ ${ex?.thu || '?'} T${ex?.tiet || '?'}`;
                            const dupLine = `${grp.lop} • ${ls.mon} (Thứ ${thuToSave} T${tietToSave}): ${ppctWarnLabel}`;
                            if (!ppctAnomalies.includes(dupLine)) ppctAnomalies.push(dupLine);
                            pushLogFast(`⚠️ [Cảnh báo PPCT] ${dupLine} → vẫn tiến hành ký.`);
                        }
                    }

                    if (!isOverwriteAction && occupiedSlots.has(`${thuToSave}|${buoi}|${tietToSave}`)) {
                        const exSlot = occupiedSlotMap.get(`${thuToSave}|${buoi}|${tietToSave}`);
                        if (!allowOverwriteSdb || !exSlot || !exSlot.ctId) {
                            skipped++;
                            clsSkipped++;
                            liveModal.updateRow(ls.__rowIdx, '✅ Đã ký từ trước', '#15803d', '#f0fdf4', buoi === '2' ? 'Chiều' : 'Sáng');
                            updateProgThrottled();
                            continue;
                        }
                        if (!isOwnExisting(exSlot)) {
                            skipped++;
                            clsSkipped++;
                            liveModal.updateRow(ls.__rowIdx, '⚠️ Tiết của GV khác', '#b45309', '#fef3c7', buoi === '2' ? 'Chiều' : 'Sáng');
                            updateProgThrottled();
                            continue;
                        }
                        recordId = exSlot.ctId;
                        isOverwriteAction = true;
                    }

                    const ktVal = genKtMieng(grp.lop);
                    const nxVal = pickLessonComment(ls.tenBai);
                    const diemVal = String(cfg.diem || '9').trim();
                    const xlId = mapXepLoaiId(cfg.xepLoai || 'Tốt');

                    const body = new URLSearchParams({
                        my_token: token,
                        my_user_id: String(uid),
                        app_nam_hoc: year,
                        mon_hoc_id: sub.mon_hoc_id,
                        phan_mon_id: sub.phan_mon_id,
                        thu: thuToSave,
                        id: recordId,
                        tiet: tietToSave,
                        ngay,
                        tiet_ppct: ppct,
                        soluong_nghi: '0',
                        noi_dung: ls.tenBai || '',
                        dia_diem: '',
                        kiem_tra_mieng: ktVal,
                        nhan_xet: nxVal,
                        diem: diemVal,
                        xep_loai: xlId,
                        dong_bo_diem_danh: '1',
                        cap_hoc: capHoc,
                        lop_hoc_id: String(clsObj.id),
                        tuan_hoc: String(grp.tuan),
                        buoi_hoc: buoi
                    });

                    try {
                        const resp = await fetch(saveUrl, {
                            method: 'POST',
                            credentials: 'include',
                            headers: {
                                'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                                'X-Requested-With': 'XMLHttpRequest'
                            },
                            body: body.toString()
                        });
                        const respText = await resp.text();
                        let okResp = false;
                        if (resp.ok) {
                            try {
                                const j = JSON.parse(respText);
                                okResp = j && (j.success === true || j.success === 1 || j.success === 'true');
                            } catch (_) {
                                okResp = respText.trim().length > 0 && !/error|false|lỗi|thất bại|không thành công|chưa đến/i.test(respText.slice(0, 200));
                            }
                        }
                        if (okResp) {
                            signed++;
                            if (isOverwriteAction) overwritten++;
                            occupiedSlots.add(`${thuToSave}|${buoi}|${tietToSave}`);
                            signedMonPpct.add(ppctKey);
                            if (isOverwriteAction) {
                                liveModal.updateRow(ls.__rowIdx, `♻️ Đã ký đè (${ktVal || 'trống'})`, '#1d4ed8', '#dbeafe', buoi === '2' ? 'Chiều' : 'Sáng');
                                pushLogFast(`♻️ [${grp.lop} T${grp.tuan}] Ký đè ${ls.mon} (PPCT ${ppct}, T${thuToSave} ${buoi === '2' ? 'C' : 'S'}${tietToSave}) • KT: ${ktVal}`);
                            } else {
                                liveModal.updateRow(ls.__rowIdx, `✅ Đã ký (${ktVal || 'trống'})`, '#047857', '#dcfce7', buoi === '2' ? 'Chiều' : 'Sáng');
                                pushLogFast(`✅ [${grp.lop} T${grp.tuan}] ${ls.mon} (PPCT ${ppct}, T${thuToSave} ${buoi === '2' ? 'C' : 'S'}${tietToSave}) • KT: ${ktVal}`);
                            }
                        } else {
                            errors++;
                            liveModal.updateRow(ls.__rowIdx, `❌ Lỗi: ${respText.replace(/<[^>]+>/g, '').slice(0, 42)}`, '#dc2626', '#fef2f2', buoi === '2' ? 'Chiều' : 'Sáng');
                            pushLogFast(`❌ [${grp.lop} T${grp.tuan}] Lỗi ký ${ls.mon} PPCT ${ppct}: ${respText.slice(0, 110)}`);
                        }
                    } catch (ePost) {
                        errors++;
                        pushLogFast(`❌ [${grp.lop} T${grp.tuan}] Lỗi mạng khi ký ${ls.mon}: ${ePost.message}`);
                    }
                    updateProgThrottled();
                }

                if (clsSkipped > 0) {
                    pushLogFast(`⏭️ [${grp.lop} T${grp.tuan}] Đã bỏ qua ${clsSkipped} tiết đã ký sẵn.`);
                }
            };

            const workers = Array.from({ length: API_SIGN_CONCURRENCY }, async () => {
                while (grpCursor < activeGroups.length) {
                    if (await isStopped()) break;
                    const idx = grpCursor++;
                    await processGroup(activeGroups[idx]);
                }
            });
            await Promise.all(workers);

            // Tự động điền nhận xét GVCN qua API (app.sodaubai.serv.so_dau_bai.saveYkienGVCN)
            let gvcnSigned = 0;
            if (!(await isStopped())) {
                const rawHrStr = String(cfg.chuNhiemLop || '').trim();
                const hrLops = rawHrStr
                    ? rawHrStr.split(/[,;\s]+/).map(s => s.trim().toUpperCase()).filter(Boolean)
                    : (st.schoolClassesInfo?.homeroomClasses || []).map(x => String(x.tenLop || '').trim().toUpperCase()).filter(Boolean);
                const gvcnTextRaw = String(cfg.yKienNhanXet || cfg.noiDungGVCN || 'Lớp ngoan, tích cực học tập. Duy trì tốt nề nếp.').trim();
                // Khi chạy ký tự động ngầm (isSilentAuto), KHÔNG BAO GIỜ ghi đè nhận xét GVCN đã có để tránh báo lặp liên tục
                const ghiDeGVCN = !isSilentAuto && cfg.ghiDeGVCN === true;

                if (hrLops.length > 0 && gvcnTextRaw) {
                    const gvcnWeeks = (targetWeek && targetWeek !== 'ALL')
                        ? [targetWeek]
                        : Array.from(new Set(Array.from(groupByLopWeek.values()).map(g => g.tuan))).filter(Boolean);
                    const saveGvcnUrl = `${origin}/v5/?call=app.sodaubai.serv.so_dau_bai.saveYkienGVCN&app_nam_hoc=${year}&my_token=${encodeURIComponent(token)}`;

                    for (const hrLop of hrLops) {
                        const clsObj = classByName.get(hrLop);
                        if (!clsObj || !clsObj.id) continue;
                        const khoiNum = String(clsObj.khoi || (hrLop.match(/^\d+/)?.[0] || '6')).trim();
                        const capHoc = parseInt(khoiNum, 10) >= 10 ? '3' : (parseInt(khoiNum, 10) <= 5 ? '1' : '2');

                        for (const wNum of gvcnWeeks) {
                            if (await isStopped()) break;
                            let alreadyHasYkien = false;
                            if (!ghiDeGVCN) {
                                try {
                                    const sdbUrl = `${origin}/v5/?load=app.sodaubai.serv.so_dau_bai&capHoc=${capHoc}&lopHoc=${clsObj.id}&khoiHoc=${khoiNum}&tuanHoc=${wNum}&my_token=${encodeURIComponent(token)}&app_nam_hoc=${year}`;
                                    const rHtml = await fetch(sdbUrl, { credentials: 'include' });
                                    if (rHtml.ok) {
                                        const rawHtml = await rHtml.text();
                                        const dHtml = new DOMParser().parseFromString(rawHtml, 'text/html');
                                        // PHẢI dùng textContent (không dùng innerText trên DOMParser detached document vì innerText luôn trả về rỗng!)
                                        const ykNodes = dHtml.querySelectorAll('p.ykien_gvcn, .ykien_gvcn, textarea[name*="ykien"], input[name*="ykien"], #ykien_gvcn, [id*="ykien_gvcn"]');
                                        for (const ykEl of ykNodes) {
                                            const rawVal = (ykEl.tagName === 'TEXTAREA' || ykEl.tagName === 'INPUT')
                                                ? (ykEl.value || ykEl.getAttribute('value') || ykEl.textContent || '')
                                                : (ykEl.textContent || '');
                                            const ykTxt = String(rawVal)
                                                .replace(/ý kiến (nhận xét )?(của )?(giáo viên chủ nhiệm|gvcn)\s*:?/gi, '')
                                                .replace(/nhận xét (của )?(giáo viên chủ nhiệm|gvcn)\s*:?/gi, '')
                                                .replace(/[._\-…\s]+/g, '').trim();
                                            if (ykTxt.length > 2) {
                                                alreadyHasYkien = true;
                                                break;
                                            }
                                        }
                                    }
                                } catch (_) {}
                            }

                            if (alreadyHasYkien && !ghiDeGVCN) {
                                pushLogFast(`👑 [${hrLop} T${wNum}] Đã có nhận xét GVCN → bỏ qua.`);
                                if (liveModal && typeof liveModal.appendExtraRow === 'function') {
                                    liveModal.appendExtraRow(`Tuần ${wNum}`, 'GVCN', hrLop, 'Nhận xét GVCN', '(Đã có nhận xét)', '✅ Đã có từ trước', '#15803d', '#f0fdf4');
                                }
                                continue;
                            }

                            const ykienContent = pickComment(gvcnTextRaw, gvcnTextRaw);
                            const gBody = new URLSearchParams({
                                my_token: token,
                                my_user_id: String(uid),
                                app_nam_hoc: year,
                                cap_hoc: capHoc,
                                lop_hoc: String(clsObj.id),
                                tuan_hoc: String(wNum),
                                ykien_gvcn: ykienContent
                            });
                            try {
                                const gResp = await fetch(saveGvcnUrl, {
                                    method: 'POST',
                                    credentials: 'include',
                                    headers: {
                                        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                                        'X-Requested-With': 'XMLHttpRequest'
                                    },
                                    body: gBody.toString()
                                });
                                const gTxt = await gResp.text();
                                let gOk = false;
                                if (gResp.ok) {
                                    try {
                                        const gj = JSON.parse(gTxt);
                                        gOk = gj && (gj.success === true || gj.success === 1 || gj.success === 'true');
                                    } catch (_) {
                                        gOk = gTxt.trim().length > 0 && !/error|false|lỗi|thất bại|không thành công/i.test(gTxt.slice(0, 200));
                                    }
                                }
                                if (gOk) {
                                    gvcnSigned++;
                                    pushLogFast(`👑 [${hrLop} T${wNum}] Đã lưu nhận xét GVCN qua API: "${ykienContent.slice(0, 45)}${ykienContent.length > 45 ? '...' : ''}"`);
                                    if (liveModal && typeof liveModal.appendExtraRow === 'function') {
                                        liveModal.appendExtraRow(`Tuần ${wNum}`, 'GVCN', hrLop, 'Nhận xét GVCN', ykienContent, '✅ Đã lưu nhận xét GVCN', '#047857', '#dcfce7');
                                    }
                                } else {
                                    errors++;
                                    pushLogFast(`❌ [${hrLop} T${wNum}] Lỗi lưu nhận xét GVCN: ${gTxt.slice(0, 100)}`);
                                }
                            } catch (eG) {
                                errors++;
                                pushLogFast(`❌ [${hrLop} T${wNum}] Lỗi mạng khi lưu GVCN: ${eG.message}`);
                            }
                        }
                    }
                }
            }

            await flushLogsNow();
            const elapsedSec = ((performance.now() - tRunStart) / 1000).toFixed(1);

            // Xoá cache tuần vừa ký trong sdbWeekCache để Tab SĐB tự cập nhật tươi khi tải lại
            if (signed > 0 && isExtContextAlive()) {
                await new Promise(resolve => safeStorageGet(['sdbWeekCache'], (cRes) => {
                    const wc = cRes.sdbWeekCache;
                    if (wc && typeof wc === 'object') {
                        const nextWc = { ...wc };
                        for (const grp of groupByLopWeek.values()) {
                            const clsObj = classByName.get(grp.lop);
                            if (!clsObj || !clsObj.id) continue;
                            const prefix = `v2|${year}|${clsObj.id}|${grp.tuan}|`;
                            const schoolKey = `school|${year}|${clsObj.id}|${grp.tuan}`;
                            delete nextWc[schoolKey];
                            Object.keys(nextWc).forEach(k => { if (k.startsWith(prefix)) delete nextWc[k]; });
                        }
                        safeStorageSet({ sdbWeekCache: nextWc }, resolve);
                    } else {
                        resolve();
                    }
                }));
            }
            const summary = `⚡ Xong lượt ký chính trong ${elapsedSec}s: Đã ký ${signed} tiết${gvcnSigned ? ` | GVCN ${gvcnSigned}` : ''} | Đã ký sẵn ${skipped}${skippedFuture ? ` | Chưa đến ngày ${skippedFuture}` : ''}${errors ? ` | Lỗi ${errors}` : ''}`;
            await appendLog(summary);
            liveModal.setProgress(95, '📊 Đang kiểm tra thống kê SĐB để rà soát tiết bỏ sót...');

            let finalStatsRes = null;
            if (!(await isStopped())) {
                finalStatsRes = await runApiStatsSdb({ weekFilter: targetWeek, autoOpenModal: false, manualOpen: false });

                // Nếu thống kê phát hiện còn tiết bỏ sót (<= hôm nay), tự động ký lại tối đa 3 lần
                for (let retryRound = 1; retryRound <= 3; retryRound++) {
                    if (await isStopped()) break;
                    const rawMissingList = Array.isArray(finalStatsRes?.myItems) ? finalStatsRes.myItems : [];
                    const missingList = isSilentAuto
                        ? rawMissingList.filter(m => isLessonFinishedByBell(m.ngay, m.buoi, m.tiet, activeBellCfg, true))
                        : rawMissingList;
                    if (missingList.length === 0) break;

                    const missTotal = missingList.reduce((s, x) => s + (Number(x.soTiet) || 1), 0);
                    liveModal.setProgress(96, `🔄 Phát hiện còn sót ${missTotal} tiết — Tự động ký lại (Lần ${retryRound}/3)...`);
                    await appendLog(`🔄 [Ký lại lần ${retryRound}/3] Phát hiện còn sót ${missTotal} tiết đến hôm nay, đang chủ động ký lại...`);

                    let retrySignedThisRound = 0;
                    const retrySdbDocCache = new Map();
                    const fetchRetrySdbDoc = async (lopUp, clsObj, tuanVal) => {
                        const cKey = `${lopUp}||${tuanVal}`;
                        if (retrySdbDocCache.has(cKey)) return retrySdbDocCache.get(cKey);
                        const khoiNum = String(clsObj.khoi || (lopUp.match(/^\d+/)?.[0] || '6')).trim();
                        const capHoc = parseInt(khoiNum, 10) >= 10 ? '3' : (parseInt(khoiNum, 10) <= 5 ? '1' : '2');
                        const sdbUrl = `${origin}/v5/?load=app.sodaubai.serv.so_dau_bai&capHoc=${capHoc}&lopHoc=${clsObj.id}&khoiHoc=${khoiNum}&tuanHoc=${tuanVal}&my_token=${encodeURIComponent(token)}&app_nam_hoc=${year}`;
                        try {
                            const rH = await fetch(sdbUrl, { credentials: 'include' });
                            if (!rH.ok) { retrySdbDocCache.set(cKey, null); return null; }
                            const docH = new DOMParser().parseFromString(await rH.text(), 'text/html');
                            retrySdbDocCache.set(cKey, docH);
                            return docH;
                        } catch (_) {
                            retrySdbDocCache.set(cKey, null);
                            return null;
                        }
                    };

                    for (const miss of missingList) {
                        if (await isStopped()) break;
                        const missLops = String(miss.lop || '').split(/[,;]/).map(s => s.trim().toUpperCase()).filter(Boolean);
                        const missMonNorm = normVnStr(miss.mon || '');
                        const missBuoiCode = miss.buoi === 'Chiều' ? '2' : '1';
                        const tuanVal = String(finalStatsRes.tuan || targetWeek);

                        const matchLessonPool = (pool) => {
                            let arr = pool.filter(ls => {
                                const lLop = String(ls.lop || '').toUpperCase();
                                if (missLops.length > 0 && !missLops.includes(lLop)) return false;
                                const lm = normVnStr(ls.mon || '');
                                const lpm = normVnStr(ls.phanMon || '');
                                const lFull = normVnStr(ls.phanMon ? `${ls.mon} ${ls.phanMon}` : (ls.mon || ''));
                                const mClean = missMonNorm.replace(/[()]/g, ' ').replace(/\s+/g, ' ').trim();
                                const monOk = (lm && (lm === missMonNorm || lm.includes(missMonNorm) || missMonNorm.includes(lm)))
                                    || (lpm && (lpm === missMonNorm || lpm.includes(missMonNorm) || missMonNorm.includes(lpm)))
                                    || (lFull && (lFull === mClean || lFull.includes(mClean) || mClean.includes(lFull)));
                                if (!monOk) return false;
                                const lThu = ls.thuNum || parseInt(String(ls.thu || '').match(/\d/)?.[0] || '0', 10);
                                if (lThu !== miss.thuNum) return false;
                                if (isSilentAuto && !isLessonFinishedByBell(ls.ngayFull || ls.ngay || miss.ngay, ls.buoi || ls.buoiCode || missBuoiCode, ls.tietTkb, activeBellCfg, false)) {
                                    return false;
                                }
                                return true;
                            });
                            const sameB = arr.filter(ls => {
                                const b = normVnStr(ls.buoi || ls.buoiCode || '');
                                if (!b) return false;
                                return missBuoiCode === '2' ? (b === '2' || b.includes('chieu')) : (b === '1' || b.includes('sang'));
                            });
                            return sameB.length > 0 ? sameB : arr;
                        };

                        let matchedCandidates = matchLessonPool(candidates);
                        // Nếu bộ lọc lớp-môn (taskFilterSet) bỏ sót lớp này nhưng chính Thống kê vnEdu báo bạn còn thiếu -> tìm lại trong toàn bộ LBG của tuần!
                        if (matchedCandidates.length === 0) {
                            const weekAllLessons = lessonsAll.filter(ls => {
                                const wM = String(ls.weekKey || ls.weekLabel || '').match(/\d+/);
                                return wM && wM[0] === tuanVal;
                            });
                            matchedCandidates = matchLessonPool(weekAllLessons);
                        }

                        // Nếu LBG thiếu dòng này hoặc vòng 2+ vẫn còn sót:
                        // Đọc trực tiếp hàng chữ đỏ chưa ký (hoặc ô trống khớp tiết) từ HTML SĐB của lớp để ký bù!
                        if (matchedCandidates.length === 0 || retryRound >= 2) {
                            let signedFromSdbHtml = 0;
                            const missTietNums = new Set((String(miss.tiet || '').match(/\d+/g) || []).map(x => String(parseInt(x, 10))));
                            for (const lopUp of missLops) {
                                if (await isStopped()) break;
                                const clsObj = classByName.get(lopUp);
                                if (!clsObj || !clsObj.id) continue;
                                const docH = await fetchRetrySdbDoc(lopUp, clsObj, tuanVal);
                                if (!docH) continue;
                                const khoiNum = String(clsObj.khoi || (lopUp.match(/^\d+/)?.[0] || '6')).trim();
                                const capHoc = parseInt(khoiNum, 10) >= 10 ? '3' : (parseInt(khoiNum, 10) <= 5 ? '1' : '2');

                                const unsignedRows = [];
                                const nodeText = (el) => (el ? (el.textContent || el.innerText || '') : '').replace(/\s+/g, ' ').trim();
                                docH.querySelectorAll('td[chitiet_id], td[thu][tiet]').forEach(td => {
                                    const ctId = (td.getAttribute('chitiet_id') || '').trim();
                                    if (ctId && ctId !== '0') return; // đã ký rồi
                                    const tdThu = (td.getAttribute('thu') || '').trim();
                                    const tdBuoiRaw = normVnStr(td.getAttribute('buoi') || '');
                                    const tdBuoi = (tdBuoiRaw === '2' || tdBuoiRaw.includes('chieu')) ? '2' : ((tdBuoiRaw === '1' || tdBuoiRaw.includes('sang')) ? '1' : '');
                                    if (tdThu !== String(miss.thuNum)) return;
                                    if (tdBuoi && tdBuoi !== missBuoiCode) return;

                                    const tr = td.closest('tr');
                                    const cells = tr ? Array.from(tr.children) : [];
                                    const aIdx = cells.indexOf(td);
                                    const tietTxt = (td.getAttribute('tiet') || (aIdx >= 0 ? nodeText(cells[aIdx + 1]) : '') || '').replace(/\D+/g, '').trim();
                                    const monTxt = aIdx >= 0 ? nodeText(cells[aIdx + 2]) : '';
                                    const ppctTxt = (td.getAttribute('tiet_ppct') || (aIdx >= 0 ? nodeText(cells[aIdx + 3]) : '') || '').replace(/\D+/g, '').trim();
                                    const baiTxt = aIdx >= 0 ? nodeText(cells[aIdx + 5]) : '';
                                    const monCellNorm = normVnStr(monTxt);

                                    const isMonMatch = monCellNorm && (monCellNorm === missMonNorm || monCellNorm.includes(missMonNorm) || missMonNorm.includes(monCellNorm));
                                    const isBlankTietMatch = !monCellNorm && tietTxt && missTietNums.has(String(parseInt(tietTxt, 10)));
                                    if (!isMonMatch && !isBlankTietMatch) return;

                                    const effMonTxt = monTxt || miss.mon || '';
                                    const attrMonId = (td.getAttribute('mon_hoc_id') || '').trim();
                                    const attrPmId = (td.getAttribute('phan_mon_id') || '').trim();
                                    const pmM = effMonTxt.match(/^(.+?)\s*\(([^)]+)\)$/);
                                    const sub = resolveSubjectIds(pmM ? pmM[1] : effMonTxt, pmM ? pmM[2] : '');
                                    const monHocId = attrMonId || sub?.mon_hoc_id || '';
                                    const phanMonId = attrPmId || sub?.phan_mon_id || '0';
                                    if (!monHocId || !tietTxt) return;

                                    if (unsignedRows.some(r => r.tiet === tietTxt && r.monHocId === monHocId)) return;
                                    unsignedRows.push({
                                        tiet: tietTxt,
                                        ppct: ppctTxt,
                                        tenBai: baiTxt,
                                        monTxt: effMonTxt,
                                        monHocId,
                                        phanMonId
                                    });
                                });

                                for (const uRow of unsignedRows) {
                                    if (await isStopped()) break;
                                    const ngay = miss.ngay || '';
                                    if (!ngay) continue;
                                    if (isSilentAuto && !isLessonFinishedByBell(ngay, missBuoiCode, uRow.tiet, activeBellCfg, false)) continue;
                                    const ktVal = genKtMieng(lopUp);
                                    const nxVal = pickLessonComment(uRow.tenBai);
                                    const body = new URLSearchParams({
                                        my_token: token,
                                        my_user_id: String(uid),
                                        app_nam_hoc: year,
                                        mon_hoc_id: uRow.monHocId,
                                        phan_mon_id: uRow.phanMonId,
                                        thu: String(miss.thuNum),
                                        id: '0',
                                        tiet: uRow.tiet,
                                        ngay,
                                        tiet_ppct: uRow.ppct,
                                        soluong_nghi: '0',
                                        noi_dung: uRow.tenBai,
                                        dia_diem: '',
                                        kiem_tra_mieng: ktVal,
                                        nhan_xet: nxVal,
                                        diem: String(cfg.diem || '9').trim(),
                                        xep_loai: mapXepLoaiId(cfg.xepLoai || 'Tốt'),
                                        dong_bo_diem_danh: '1',
                                        cap_hoc: capHoc,
                                        lop_hoc_id: String(clsObj.id),
                                        tuan_hoc: tuanVal,
                                        buoi_hoc: missBuoiCode
                                    });
                                    try {
                                        const rRetry = await fetch(saveUrl, {
                                            method: 'POST',
                                            credentials: 'include',
                                            headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest' },
                                            body: body.toString()
                                        });
                                        const rTxt = await rRetry.text();
                                        if (rRetry.ok && !/error|false|lỗi/i.test(rTxt.slice(0, 120))) {
                                            signed++;
                                            retrySignedThisRound++;
                                            signedFromSdbHtml++;
                                            liveModal.appendExtraRow(ngay, miss.thuLabel, lopUp, uRow.monTxt, uRow.tenBai || `PPCT ${uRow.ppct}`, `✅ Đã ký bù từ SĐB (lần ${retryRound})`, '#047857', '#dcfce7');
                                            await appendLog(`✅ [Ký bù SĐB ${retryRound}/3] ${lopUp} • ${uRow.monTxt} (${ngay}, ${miss.buoi} T${uRow.tiet}, PPCT ${uRow.ppct})`);
                                        } else {
                                            await appendLog(`⚠️ [Ký bù SĐB ${retryRound}/3] ${lopUp} • ${uRow.monTxt}: ${rTxt.slice(0, 90)}`);
                                        }
                                    } catch (eR) {
                                        await appendLog(`⚠️ [Ký bù SĐB ${retryRound}/3] Lỗi mạng: ${eR.message}`);
                                    }
                                }
                            }
                            if (signedFromSdbHtml > 0) continue;
                            if (matchedCandidates.length === 0) {
                                miss._missReason = 'Không thấy dòng chưa ký khớp trên SĐB / LBG';
                                await appendLog(`⚠️ [Ký lại ${retryRound}/3] Không tìm thấy dòng chưa ký: ${miss.lop} • ${miss.mon} (${miss.thuLabel} ${miss.buoi})`);
                                continue;
                            }
                        }

                        for (const ls of matchedCandidates) {
                            if (await isStopped()) break;
                            const lopUp = String(ls.lop || '').toUpperCase();
                            const clsObj = classByName.get(lopUp);
                            const sub = resolveSubjectIds(ls.mon, ls.phanMon);
                            if (!clsObj || !clsObj.id || !sub) continue;

                            const khoiNum = String(clsObj.khoi || (lopUp.match(/^\d+/)?.[0] || '6')).trim();
                            const capHoc = parseInt(khoiNum, 10) >= 10 ? '3' : (parseInt(khoiNum, 10) <= 5 ? '1' : '2');
                            const ppct = Array.isArray(ls.ppctNums) && ls.ppctNums.length > 0 ? String(ls.ppctNums[0]) : String(parseInt(ls.ppctRaw, 10) || '');
                            const tietM = String(ls.tietTkb || '').match(/\d+/);
                            const tiet = tietM ? tietM[0] : '1';
                            const ngay = ls.ngayFull || miss.ngay || '';
                            if (!ngay) continue;
                            if (isSilentAuto && !isLessonFinishedByBell(ngay, ls.buoi || ls.buoiCode || missBuoiCode, tiet, activeBellCfg, false)) continue;

                            if (ls.__rowIdx !== undefined) liveModal.updateRow(ls.__rowIdx, `🔄 Đang ký lại (${retryRound}/3)...`, '#b45309', '#fef3c7', miss.buoi);
                            const ktVal = genKtMieng(lopUp);
                            const nxVal = pickLessonComment(ls.tenBai);
                            const body = new URLSearchParams({
                                my_token: token,
                                my_user_id: String(uid),
                                app_nam_hoc: year,
                                mon_hoc_id: sub.mon_hoc_id,
                                phan_mon_id: sub.phan_mon_id,
                                thu: String(miss.thuNum),
                                id: '0',
                                tiet,
                                ngay,
                                tiet_ppct: ppct,
                                soluong_nghi: '0',
                                noi_dung: ls.tenBai || '',
                                dia_diem: '',
                                kiem_tra_mieng: ktVal,
                                nhan_xet: nxVal,
                                diem: String(cfg.diem || '9').trim(),
                                xep_loai: mapXepLoaiId(cfg.xepLoai || 'Tốt'),
                                dong_bo_diem_danh: '1',
                                cap_hoc: capHoc,
                                lop_hoc_id: String(clsObj.id),
                                tuan_hoc: String(finalStatsRes.tuan || targetWeek),
                                buoi_hoc: missBuoiCode
                            });
                            try {
                                const rRetry = await fetch(saveUrl, {
                                    method: 'POST',
                                    credentials: 'include',
                                    headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest' },
                                    body: body.toString()
                                });
                                const rTxt = await rRetry.text();
                                if (rRetry.ok && !/error|false|lỗi/i.test(rTxt.slice(0, 120))) {
                                    signed++;
                                    retrySignedThisRound++;
                                    if (ls.__rowIdx !== undefined) liveModal.updateRow(ls.__rowIdx, `✅ Đã ký lại (lần ${retryRound})`, '#047857', '#dcfce7', miss.buoi); else liveModal.appendExtraRow(ngay, miss.thuLabel, lopUp, ls.mon, ls.tenBai || `PPCT ${ppct}`, `✅ Đã ký lại (lần ${retryRound})`, '#047857', '#dcfce7');
                                    await appendLog(`✅ [Ký lại ${retryRound}/3] ${lopUp} • ${ls.mon} (${ngay}, ${miss.buoi} T${tiet})`);
                                } else {
                                    if (ls.__rowIdx !== undefined) liveModal.updateRow(ls.__rowIdx, `❌ Thử lại ${retryRound}/3 lỗi`, '#dc2626', '#fef2f2', miss.buoi);
                                    await appendLog(`⚠️ [Ký lại ${retryRound}/3] ${lopUp} • ${ls.mon}: ${rTxt.slice(0, 90)}`);
                                }
                            } catch (eR) {
                                await appendLog(`⚠️ [Ký lại ${retryRound}/3] Lỗi mạng: ${eR.message}`);
                            }
                        }
                    }

                    // Kiểm tra thống kê lại sau mỗi vòng ký lại
                    finalStatsRes = await runApiStatsSdb({ weekFilter: targetWeek, autoOpenModal: false, manualOpen: false });
                    if (retrySignedThisRound === 0 && retryRound >= 3) break;
                }

                liveModal.hideStopBtn();
                const remCount = finalStatsRes?.myCount || 0;
                if (ppctAnomalies.length > 0) {
                    const warnSummary = `⚠️ Phát hiện ${ppctAnomalies.length} cảnh báo nhảy/trùng PPCT (đã vẫn tiến hành ký): ${ppctAnomalies.slice(0, 4).join('; ')}${ppctAnomalies.length > 4 ? '...' : ''}`;
                    await appendLog(warnSummary);
                }
                if (remCount === 0) {
                    const doneMsg = ppctAnomalies.length > 0
                        ? `✅ Đã ký đủ 100% tới hôm nay (${finalStatsRes?.reportObj?.todayStr || ''}) — Có ${ppctAnomalies.length} cảnh báo nhảy/trùng PPCT bên dưới.`
                        : `🎉 Hoàn thành 100%! Đã ký đủ toàn bộ tiết đến ngày hôm nay (${finalStatsRes?.reportObj?.todayStr || ''}).`;
                    liveModal.setTitle(ppctAnomalies.length > 0 ? `✅ Ký xong 100% (⚠️ ${ppctAnomalies.length} cảnh báo PPCT)` : '🎉 Hoàn thành Ký SĐB qua API (100%)');
                    liveModal.setProgress(100, doneMsg);
                    if (ppctAnomalies.length > 0) {
                        liveModal.showMissingBanner(
                            ppctAnomalies.map(msg => ({ lop: 'Cảnh báo PPCT', mon: msg, thuLabel: '', ngay: '', buoi: 'Vẫn đã ký', tiet: '—', soTiet: 1 })),
                            null
                        );
                    }
                    await appendLog(doneMsg);
                } else {
                    const remItems = Array.isArray(finalStatsRes?.myItems) ? finalStatsRes.myItems : [];
                    remItems.forEach(it => {
                        if (!it._missReason) {
                            const missLops = String(it.lop || '').split(/[,;]/).map(s => s.trim().toUpperCase()).filter(Boolean);
                            const missMonNorm = normVnStr(it.mon || '');
                            const hasInLbg = candidates.some(ls => {
                                const lLop = String(ls.lop || '').toUpperCase();
                                if (missLops.length > 0 && !missLops.includes(lLop)) return false;
                                const lm = normVnStr(ls.mon || '');
                                if (!(lm === missMonNorm || lm.includes(missMonNorm) || missMonNorm.includes(lm))) return false;
                                const lThu = ls.thuNum || parseInt(String(ls.thu || '').match(/\d/)?.[0] || '0', 10);
                                return lThu === it.thuNum;
                            });
                            it._missReason = hasInLbg ? 'Có thể lệch tiết/buổi trên TKB vnEdu' : 'Chưa có trong Lịch báo giảng hoặc lệch thứ';
                        }
                    });
                    const warnMsg = `⚠️ Đã thử ký lại 3 lần nhưng vẫn còn ${remCount} tiết bỏ sót — xem chi tiết ngay bên dưới.`;
                    liveModal.setTitle(`⚠️ Ký SĐB xong — Còn sót ${remCount} tiết`);
                    liveModal.setProgress(100, warnMsg);
                    liveModal.showMissingBanner(
                        remItems,
                        finalStatsRes?.reportObj ? () => showApiStatsModal({ ...finalStatsRes.reportObj, manualOpen: true }) : null
                    );
                    await appendLog(warnMsg);
                }
                // Tự động cập nhật lại bảng "Các tiết chưa ký" (tuần trước & tuần hiện tại) sau khi ký xong
                fetchUnsignedAlertsForRecentWeeks().catch(() => {});
                if (isSilentAuto) {
                    if (signed > 0 || gvcnSigned > 0) {
                        const parts = [];
                        if (signed > 0) parts.push(`${signed} tiết SĐB`);
                        if (gvcnSigned > 0) parts.push(`${gvcnSigned} nhận xét GVCN`);
                        const summaryText = parts.join(' & ');
                        showCornerAutoSignToast(`✅ Ký tự động (Tuần ${targetWeek}): đã ký ${summaryText}!`);
                        try {
                            chrome.runtime.sendMessage({
                                action: 'NOTIFY_AUTO_SIGN_SDB_DONE',
                                week: String(targetWeek || ''),
                                summary: summaryText
                            }, () => { void chrome.runtime.lastError; });
                        } catch (_) {}
                    }
                } else if (cfg.autoCheckThongKe === true && finalStatsRes?.reportObj) {
                    // Chỉ hiện bảng kiểm tra thống kê khi ký thủ công và người dùng tích "Auto thống kê"
                    showApiStatsModal({ ...finalStatsRes.reportObj, manualOpen: false });
                }
            } else {
                liveModal.hideStopBtn();
                liveModal.setProgress(100, '🛑 Đã dừng theo yêu cầu.');
                await setProg(totalLessons, totalLessons, summary, 100);
            }
            return { ok: true, signed, skipped, errors };
        } catch (err) {
            const msg = err.message || 'Lỗi Ký SĐB bằng API';
            await appendLog('❌ ' + msg);
            return { ok: false, error: msg };
        } finally {
            isRunningApiSign = false;
            safeStorageSet({ isRunning: false });
        }
    }


    function showApiStatsModal(report) {
        const doc = document;
        const old = doc.getElementById('vnedu-dnt-stats-modal');
        if (old) old.remove();

        const esc = (s) => String(s ?? '').replace(/[&<>"']/g, m => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[m]));
        const overlay = doc.createElement('div');
        overlay.id = 'vnedu-dnt-stats-modal';
        overlay.style.cssText = 'position:fixed;inset:0;background:rgba(15,23,42,0.55);z-index:2147483647;display:flex;align-items:center;justify-content:center;padding:20px;font-family:"Segoe UI",Arial,sans-serif;';

        const card = doc.createElement('div');
        card.style.cssText = 'background:#fff;border-radius:10px;width:92vw;max-width:1080px;max-height:88vh;display:flex;flex-direction:column;box-shadow:0 20px 50px rgba(0,0,0,0.35);overflow:hidden;border:2px solid #0f766e;';

        const myAllWeek = Array.isArray(report.myItemsAllWeek) ? report.myItemsAllWeek : (Array.isArray(report.myItems) ? report.myItems : []);
        const allAllWeek = Array.isArray(report.allItemsAllWeek) ? report.allItemsAllWeek : (Array.isArray(report.allItems) ? report.allItems : []);
        let showAll = false;
        let onlyToday = true;

        const renderTable = () => {
            const myFiltered = onlyToday ? myAllWeek.filter(x => !x.isFuture) : myAllWeek;
            const allFiltered = onlyToday ? allAllWeek.filter(x => !x.isFuture) : allAllWeek;
            const myTotal = myFiltered.reduce((s, x) => s + (Number(x.soTiet) || 0), 0);
            const allTotal = allFiltered.reduce((s, x) => s + (Number(x.soTiet) || 0), 0);
            const list = showAll ? allFiltered : myFiltered;

            const thStyle = 'border:1px solid #cbd5e1;padding:6px 8px;background:#f1f5f9;font-weight:700;text-align:center;white-space:nowrap;';
            const tdC = 'border:1px solid #e2e8f0;padding:6px 8px;text-align:center;vertical-align:middle;white-space:nowrap;';
            const tdL = 'border:1px solid #e2e8f0;padding:6px 8px;text-align:left;vertical-align:middle;';
            const headersHtml = `
                <th style="${thStyle}width:36px;">#</th>
                <th style="${thStyle}">Ngày</th>
                <th style="${thStyle}">Thứ</th>
                <th style="${thStyle}">Buổi</th>
                <th style="${thStyle}">Tiết</th>
                <th style="${thStyle}">Lớp</th>
                <th style="${thStyle}">Môn học</th>
                <th style="${thStyle}">Số tiết</th>
                ${showAll ? `<th style="${thStyle}">Giáo viên</th>` : ''}
            `;
            const colCount = showAll ? 9 : 8;
            const bodyHtml = list.length > 0
                ? list.map((it, idx) => `
                    <tr style="${it.isFuture ? 'background:#f8fafc;color:#64748b;' : (idx % 2 ? 'background:#f8fafc;' : '')}">
                        <td style="${tdC}font-weight:700;color:#64748b;">${idx + 1}</td>
                        <td style="${tdC}font-weight:600;">${esc(it.ngay || '—')}${it.isFuture ? ' <span style="font-size:10px;color:#64748b;">(chưa tới)</span>' : ''}</td>
                        <td style="${tdC}">${esc(it.thuLabel || '—')}</td>
                        <td style="${tdC}color:${it.buoi === 'Sáng' ? '#0369a1' : '#b45309'};font-weight:600;">${esc(it.buoi || '—')}</td>
                        <td style="${tdC}font-weight:600;">${esc(it.tiet || '—')}</td>
                        <td style="${tdC}font-weight:700;color:#1d4ed8;">${esc(it.lop || '—')}</td>
                        <td style="${tdL}font-weight:600;">${esc(it.mon || '—')}</td>
                        <td style="${tdC}font-weight:700;color:${it.isFuture ? '#64748b' : '#dc2626'};">${esc(it.soTiet)}</td>
                        ${showAll ? `<td style="${tdL}">${esc(it.giaoVien || '—')}</td>` : ''}
                    </tr>
                `).join('')
                : `<tr><td colspan="${colCount}" style="padding:22px;text-align:center;color:#059669;font-weight:700;font-size:14px;">🎉 Không còn tiết nào chưa ký hoặc bỏ sót ${onlyToday ? `đến ngày hôm nay (${esc(report.todayStr)})` : 'trong tuần này'}!</td></tr>`;

            const wrap = card.querySelector('#vnedu-stats-table-wrap');
            if (wrap) {
                wrap.innerHTML = `<table style="width:100%;border-collapse:collapse;font-size:12.5px;color:#0f172a;">
                    <thead><tr>${headersHtml}</tr></thead>
                    <tbody>${bodyHtml}</tbody>
                </table>`;
            }
            const summaryEl = card.querySelector('#vnedu-stats-summary');
            if (summaryEl) {
                summaryEl.innerHTML = `
                    <b>GV:</b> ${esc(report.teacherName || '---')} •
                    <span style="color:${myTotal > 0 ? '#dc2626' : '#059669'};font-weight:700;">Còn thiếu: ${myTotal} tiết (${myFiltered.length} mục)</span> •
                    Toàn trường: <b>${allTotal} tiết</b>
                    ${onlyToday && report.skippedFuture > 0 ? `• <span style="color:#64748b;">Đang ẩn ${report.skippedFuture} tiết chưa đến ngày dạy</span>` : ''}
                `;
            }
            const btnMine = card.querySelector('#vnedu-stats-tab-mine');
            const btnAll = card.querySelector('#vnedu-stats-tab-all');
            if (btnMine) {
                btnMine.textContent = `👤 Của tôi (${myTotal} tiết)`;
                btnMine.style.background = !showAll ? '#0f766e' : '#e2e8f0';
                btnMine.style.color = !showAll ? '#fff' : '#334155';
            }
            if (btnAll) {
                btnAll.textContent = `🏫 Toàn trường (${allTotal} tiết)`;
                btnAll.style.background = showAll ? '#0f766e' : '#e2e8f0';
                btnAll.style.color = showAll ? '#fff' : '#334155';
            }
        };

        card.innerHTML = `
            <div style="display:flex;align-items:center;justify-content:space-between;padding:10px 16px;background:linear-gradient(135deg,#0f766e,#0d9488);color:#fff;gap:10px;">
                <strong style="font-size:14.5px;">📊 Thống kê SĐB chưa ký / bỏ sót — Tuần ${esc(report.tuan)} (hôm nay ${esc(report.todayStr)})</strong>
                <div style="display:flex;align-items:center;gap:8px;">
                    <label style="display:inline-flex;align-items:center;gap:4px;font-size:12px;font-weight:600;background:rgba(255,255,255,0.18);padding:4px 9px;border-radius:6px;cursor:pointer;margin:0;user-select:none;">
                        <input type="checkbox" id="vnedu-stats-only-today" checked style="margin:0;cursor:pointer;"> Chỉ hiển thị tới hôm nay
                    </label>
                    <button type="button" id="vnedu-stats-close" style="background:#dc2626;color:#fff;border:none;padding:5px 11px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12.5px;">✕ Đóng</button>
                </div>
            </div>
            <div style="display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:8px;padding:8px 16px;background:#f8fafc;border-bottom:1px solid #e2e8f0;font-size:12px;color:#334155;">
                <div id="vnedu-stats-summary"></div>
                <div style="display:flex;gap:6px;">
                    <button type="button" id="vnedu-stats-tab-mine" style="border:none;padding:4px 10px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12px;"></button>
                    <button type="button" id="vnedu-stats-tab-all" style="border:none;padding:4px 10px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12px;"></button>
                </div>
            </div>
            <div id="vnedu-stats-table-wrap" style="flex:1;overflow:auto;padding:12px 16px;"></div>
        `;
        overlay.appendChild(card);
        doc.body.appendChild(overlay);

        const close = () => overlay.remove();
        card.querySelector('#vnedu-stats-close').onclick = close;
        overlay.addEventListener('click', (e) => { if (e.target === overlay) close(); });
        card.querySelector('#vnedu-stats-tab-mine').onclick = () => { showAll = false; renderTable(); };
        card.querySelector('#vnedu-stats-tab-all').onclick = () => { showAll = true; renderTable(); };
        card.querySelector('#vnedu-stats-only-today').onchange = (e) => { onlyToday = e.target.checked === true; renderTable(); };
        renderTable();
    }

    let isFetchingUnsignedAlerts = false;
    let hasAutoFetchedUnsignedThisLoad = false;

    // Đọc động cấu trúc cột (Buổi Sáng/Chiều + Thứ 2..CN) từ chính hàng tiêu đề HTML bảng Thống kê SĐB (Mẫu 1)
    // Tránh lệch cột/sai thứ/sai buổi khi mẫu thống kê có thêm cột (Tổng, Tổ, CN, hoặc xếp nhóm theo Thứ)
    function parseThongKeMau1ColumnMap(doc) {
        const tables = Array.from(doc.querySelectorAll('table'));
        let bestTable = null;
        let maxDataRows = -1;
        for (const tbl of tables) {
            let cnt = 0;
            tbl.querySelectorAll('tr').forEach(tr => {
                const c0 = (tr.cells[0]?.innerText || tr.cells[0]?.textContent || '').trim();
                if (/^\d+$/.test(c0) && tr.cells.length >= 10) cnt++;
            });
            if (cnt > maxDataRows) {
                maxDataRows = cnt;
                bestTable = tbl;
            }
        }
        if (!bestTable) return { table: null, slots: [], gvCol: 1, monCol: 2, lopCol: 4 };

        const allRows = Array.from(bestTable.querySelectorAll('tr'));
        const headerRows = [];
        for (const tr of allRows) {
            const c0 = (tr.cells[0]?.innerText || tr.cells[0]?.textContent || '').trim();
            if (/^\d+$/.test(c0) && tr.cells.length >= 10) break;
            if (tr.cells.length > 0) headerRows.push(tr);
        }

        const grid = [];
        headerRows.forEach((tr, rIdx) => {
            if (!grid[rIdx]) grid[rIdx] = [];
            let cIdx = 0;
            Array.from(tr.cells).forEach(cell => {
                while (grid[rIdx][cIdx] !== undefined) cIdx++;
                const txt = (cell.innerText || cell.textContent || '').replace(/\s+/g, ' ').trim();
                const cs = Math.max(1, parseInt(cell.getAttribute('colspan') || '1', 10) || 1);
                const rs = Math.max(1, parseInt(cell.getAttribute('rowspan') || '1', 10) || 1);
                for (let dr = 0; dr < rs; dr++) {
                    if (!grid[rIdx + dr]) grid[rIdx + dr] = [];
                    for (let dc = 0; dc < cs; dc++) {
                        grid[rIdx + dr][cIdx + dc] = txt;
                    }
                }
                cIdx += cs;
            });
        });

        const numCols = grid.reduce((m, row) => Math.max(m, (row || []).length), 0);
        const colLabels = [];
        for (let c = 0; c < numCols; c++) {
            const parts = [];
            for (let r = 0; r < grid.length; r++) {
                const v = (grid[r] && grid[r][c]) ? grid[r][c] : '';
                if (v && parts[parts.length - 1] !== v) parts.push(v);
            }
            colLabels.push(parts.join(' | '));
        }

        const detectThu = (s) => {
            const n = normVnStr(s);
            if (/\b(?:chu\s*nhat|cn)\b/.test(n)) return 8;
            const m = n.match(/(?:thu\s*|t\s*)([2-7])\b/);
            if (m) return parseInt(m[1], 10);
            const leaf = normVnStr((s.split('|').pop() || '').trim());
            if (/^[2-7]$/.test(leaf)) return parseInt(leaf, 10);
            return 0;
        };
        const detectBuoi = (s) => {
            const n = normVnStr(s);
            const hasSang = /\bsang\b/.test(n);
            const hasChieu = /\bchieu\b/.test(n);
            if (hasChieu && !hasSang) return 'Chiều';
            if (hasSang && !hasChieu) return 'Sáng';
            const leaf = normVnStr((s.split('|').pop() || '').trim());
            if (leaf === 'c') return 'Chiều';
            if (leaf === 's') return 'Sáng';
            return '';
        };

        const slots = [];
        let gvCol = 1, monCol = 2, lopCol = 4;
        colLabels.forEach((lbl, colIdx) => {
            const norm = normVnStr(lbl);
            if (norm.includes('giao vien') || norm.includes('ho ten') || norm.includes('ho va ten')) gvCol = colIdx;
            else if (!norm.includes('chuyen mon') && (norm.includes('mon hoc') || norm === 'mon')) monCol = colIdx;
            else if (norm === 'lop' || norm.includes('ten lop') || norm.includes('lop day') || norm.includes('cac lop')) lopCol = colIdx;

            if (norm.includes('tong') || norm.includes('cong')) return;
            const thuNum = detectThu(lbl);
            const buoi = detectBuoi(lbl);
            if (thuNum >= 2 && thuNum <= 8 && buoi) {
                slots.push({ colIdx, thuNum, buoi });
            }
        });

        if (slots.length === 0) {
            const dayCols = [];
            colLabels.forEach((lbl, colIdx) => {
                const norm = normVnStr(lbl);
                if (norm.includes('tong') || norm.includes('cong')) return;
                const thuNum = detectThu(lbl);
                if (thuNum >= 2 && thuNum <= 8) dayCols.push({ colIdx, thuNum });
            });
            if (dayCols.length >= 6) {
                const seenThu = new Set();
                let inAfternoon = false;
                dayCols.forEach(dc => {
                    if (seenThu.has(dc.thuNum)) inAfternoon = true;
                    seenThu.add(dc.thuNum);
                    slots.push({ colIdx: dc.colIdx, thuNum: dc.thuNum, buoi: inAfternoon ? 'Chiều' : 'Sáng' });
                });
            } else {
                for (let s = 0; s < 12; s++) {
                    slots.push({ colIdx: 6 + s, thuNum: (s % 6) + 2, buoi: s < 6 ? 'Sáng' : 'Chiều' });
                }
            }
        }

        return { table: bestTable, slots, gvCol, monCol, lopCol };
    }

    async function fetchUnsignedAlertsForRecentWeeks() {
        if (isFetchingUnsignedAlerts) return { ok: false, error: 'Đang kiểm tra các tiết chưa ký...' };
        isFetchingUnsignedAlerts = true;
        try {
            const st = await new Promise(resolve => safeStorageGet(['loginInfo', 'schoolWeeks', 'lbgKhdhData', 'savedConfig'], resolve));
            const info = { ...(st.loginInfo || {}), ...(latestLoginInfoFromPage || {}) };
            const token = info.myToken || '';
            const uid = info.myUserId || '';
            const year = String(info.namHoc || new Date().getFullYear()).trim();
            if (!token || !uid) return { ok: false, error: 'Chưa có thông tin đăng nhập vnEdu.' };

            const origin = (window.location && window.location.origin && window.location.origin !== 'null') ? window.location.origin : 'https://vnedu.vn';
            const schoolWeeks = Array.isArray(st.schoolWeeks) && st.schoolWeeks.length > 0
                ? st.schoolWeeks
                : await fetchSchoolWeeksFromVnEdu(info, false);
            const lbgLessons = Array.isArray(st.lbgKhdhData?.lessons) ? st.lbgKhdhData.lessons : [];

            const curWeekNum = parseInt(await fetchCurrentWeekFromVnEdu(origin, token, year, schoolWeeks, lbgLessons), 10) || 1;
            const targetWeeks = curWeekNum > 1 ? [curWeekNum - 1, curWeekNum] : [curWeekNum];

            const now = new Date();
            const todayEndMs = new Date(now.getFullYear(), now.getMonth(), now.getDate(), 23, 59, 59, 999).getTime();
            const todayStr = `${String(now.getDate()).padStart(2, '0')}/${String(now.getMonth() + 1).padStart(2, '0')}/${now.getFullYear()}`;
            const teacherName = (info.hoTen || st.savedConfig?.tenGiaoVien || '').trim();
            const teacherNorm = normVnStr(teacherName);
            const url = `${origin}/v5/?call=app.sodaubai.serv.thongke.exportExcel&app_nam_hoc=${year}&my_token=${encodeURIComponent(token)}`;

            const scanOneWeek = async (wNum) => {
                const wStr = String(wNum);
                let mondayStartMs = NaN;
                const wkObj = (schoolWeeks || []).find(w => String(w.tuan) === wStr);
                if (wkObj && wkObj.startMs) {
                    mondayStartMs = Number(wkObj.startMs);
                } else {
                    const sampleLs = lbgLessons.find(l => String(l.weekKey || '').replace(/\D/g, '') === wStr && l.ngayFull);
                    if (sampleLs) {
                        const m = sampleLs.ngayFull.match(/^(\d{1,2})\/(\d{1,2})\/(\d{4})$/);
                        if (m) {
                            const d = new Date(parseInt(m[3], 10), parseInt(m[2], 10) - 1, parseInt(m[1], 10), 12, 0, 0);
                            const wd = d.getDay();
                            mondayStartMs = d.getTime() - (wd === 0 ? 6 : wd - 1) * 86400000;
                        }
                    }
                }
                const weekLbg = lbgLessons.filter(l => String(l.weekKey || '').replace(/\D/g, '') === wStr);
                const lookupTiet = (lopStr, monStr, thuNum, buoiStr) => {
                    const lops = String(lopStr || '').split(/[,;]/).map(s => s.trim().toUpperCase()).filter(Boolean);
                    const mNorm = normVnStr(monStr);
                    const wantChieu = normVnStr(buoiStr || '').includes('chieu');
                    const wantSang = normVnStr(buoiStr || '').includes('sang');
                    const matched = weekLbg.filter(l => {
                        const lLop = String(l.lop || '').toUpperCase();
                        if (lops.length > 0 && !lops.includes(lLop)) return false;
                        const lm = normVnStr(l.mon);
                        const lpm = normVnStr(l.phanMon || '');
                        const lFull = normVnStr(l.phanMon ? `${l.mon} ${l.phanMon}` : l.mon);
                        const mClean = mNorm.replace(/[()]/g, ' ').replace(/\s+/g, ' ').trim();
                        const monOk = (lm && (lm === mNorm || lm.includes(mNorm) || mNorm.includes(lm)))
                            || (lpm && (lpm === mNorm || lpm.includes(mNorm) || mNorm.includes(lpm)))
                            || (lFull && (lFull === mClean || lFull.includes(mClean) || mClean.includes(lFull)));
                        if (!monOk) return false;
                        const lThu = l.thuNum || parseInt(String(l.thu || '').match(/\d/)?.[0] || '0', 10);
                        if (lThu !== thuNum) return false;
                        if (wantChieu || wantSang) {
                            const lb = normVnStr(l.buoi || '');
                            if (lb) {
                                const isC = lb.includes('chieu') || lb === '2';
                                const isS = lb.includes('sang') || lb === '1';
                                if (wantChieu && isS && !isC) return false;
                                if (wantSang && isC && !isS) return false;
                            }
                        }
                        return true;
                    });
                    if (!matched.length) return '—';
                    return matched.map(l => {
                        const t = String(l.tietTkb || '').replace(/[^\d]/g, '');
                        return lops.length > 1 ? `${l.lop}:T${t || '?'}` : (t ? `T${t}` : '');
                    }).filter(Boolean).join(', ') || '—';
                };

                const body = new URLSearchParams({
                    my_token: token, my_user_id: String(uid), app_nam_hoc: year,
                    winId: '1', type: 'html', mau: '1', orient: 'true',
                    cap_hoc: String(window.__dntSharedCapHoc || latestLoginInfoFromPage?.capHoc || '2'), diem_truong_id: '0', khoi: '0', lop_id: '0', tuan_hoc: wStr
                });
                const resp = await fetch(url, {
                    method: 'POST', credentials: 'include',
                    headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest' },
                    body: body.toString()
                });
                if (!resp.ok) return [];
                const doc = new DOMParser().parseFromString(await resp.text(), 'text/html');
                const colMap = parseThongKeMau1ColumnMap(doc);
                const found = [];
                const targetRows = colMap.table ? colMap.table.querySelectorAll('tr') : doc.querySelectorAll('table tr');
                targetRows.forEach(tr => {
                    const cells = Array.from(tr.cells).map(c => (c.innerText || c.textContent || '').replace(/\s+/g, ' ').trim());
                    if (cells.length < 10 || !/^\d+$/.test(cells[0])) return;
                    const gv = cells[colMap.gvCol] || '';
                    if (!teacherNorm || !normVnStr(gv).includes(teacherNorm)) return;
                    const mon = cells[colMap.monCol] || '';
                    const lop = cells[colMap.lopCol] || '';
                    for (const sl of colMap.slots) {
                        if (sl.colIdx >= cells.length) continue;
                        const cnt = parseInt(cells[sl.colIdx], 10) || 0;
                        if (cnt <= 0) continue;
                        const buoi = sl.buoi;
                        const thuNum = sl.thuNum;
                        let ngay = '', dMs = NaN;
                        if (!isNaN(mondayStartMs)) {
                            const d = new Date(mondayStartMs + (thuNum - 2) * 86400000);
                            ngay = `${String(d.getDate()).padStart(2, '0')}/${String(d.getMonth() + 1).padStart(2, '0')}`;
                            dMs = d.getTime();
                        }
                        if (!isNaN(dMs) && dMs > todayEndMs) continue;
                        found.push({
                            tuan: wNum,
                            ngay,
                            thuNum,
                            thuBuoi: `${thuNum === 8 ? 'CN' : 'T' + thuNum} • ${buoi}`,
                            buoi,
                            tiet: lookupTiet(lop, mon, thuNum, buoi),
                            lop,
                            mon,
                            soTiet: cnt
                        });
                    }
                });
                return found;
            };

            const results = await Promise.all(targetWeeks.map(scanOneWeek));
            const items = results.flat().sort((a, b) => (a.tuan - b.tuan) || (a.thuNum - b.thuNum) || (a.buoi === b.buoi ? 0 : (a.buoi === 'Sáng' ? -1 : 1)));
            const totalTiet = items.reduce((s, x) => s + (x.soTiet || 0), 0);
            const payload = {
                curWeek: curWeekNum,
                prevWeek: curWeekNum > 1 ? curWeekNum - 1 : 0,
                todayStr,
                teacherName,
                items,
                totalTiet,
                updatedAt: new Date().toLocaleTimeString('vi-VN', { hour12: false })
            };
            await new Promise(resolve => safeStorageSet({ unsignedAlertsData: payload }, resolve));
            return { ok: true, ...payload };
        } catch (err) {
            return { ok: false, error: err.message || 'Lỗi quét tiết chưa ký' };
        } finally {
            isFetchingUnsignedAlerts = false;
        }
    }

    async function runApiStatsSdb(options = {}) {
        const appendLog = (text) => new Promise(resolve => {
            safeStorageGet(['autoLogs'], (res) => {
                let logs = Array.isArray(res.autoLogs) ? res.autoLogs : [];
                const tStr = new Date().toLocaleTimeString('vi-VN', { hour12: false });
                logs.push(`[${tStr}] ${text}`);
                if (logs.length > 150) logs = logs.slice(-150);
                safeStorageSet({ autoLogs: logs, currentStatus: text }, resolve);
            });
        });
        const setProg = (current, total, label, pctOverride = null) => new Promise(resolve => {
            const percent = pctOverride !== null ? pctOverride : (total > 0 ? Math.min(100, Math.round((current / total) * 100)) : 0);
            safeStorageSet({ progressData: { current, total, percent, label } }, resolve);
        });

        try {
            const t0 = performance.now();
            await setProg(0, 1, '📊 Đang tải Thống kê SĐB qua API...', 25);

            const st = await new Promise(resolve => safeStorageGet(['loginInfo', 'schoolWeeks', 'lbgKhdhData', 'savedConfig'], resolve));
            const info = { ...(st.loginInfo || {}), ...(latestLoginInfoFromPage || {}) };
            const token = info.myToken || '';
            const uid = info.myUserId || '';
            const year = String(info.namHoc || new Date().getFullYear()).trim();
            if (!token || !uid) throw new Error('Thiếu myToken hoặc myUserId. Hãy F5 trang vnEdu!');

            const origin = (window.location && window.location.origin && window.location.origin !== 'null') ? window.location.origin : 'https://vnedu.vn';
            const schoolWeeks = Array.isArray(st.schoolWeeks) && st.schoolWeeks.length > 0
                ? st.schoolWeeks
                : await fetchSchoolWeeksFromVnEdu(info, false);
            const lbgLessons = Array.isArray(st.lbgKhdhData?.lessons) ? st.lbgKhdhData.lessons : [];

            let targetWeek = String(options.weekFilter || 'CURRENT').trim();
            if (!targetWeek || targetWeek === 'CURRENT' || targetWeek === 'ALL') {
                const detectedCur = await fetchCurrentWeekFromVnEdu(origin, token, year, schoolWeeks, lbgLessons);
                targetWeek = String(detectedCur || '1');
            }

            // Tính ngày Thứ 2 đầu tuần của targetWeek từ schoolWeeks (để suy chính xác ngày của từng Thứ 2..Thứ 7)
            let mondayStartMs = NaN;
            const wkObj = (schoolWeeks || []).find(w => String(w.tuan) === targetWeek);
            if (wkObj && wkObj.startMs) {
                mondayStartMs = Number(wkObj.startMs);
            } else {
                // Fallback từ ngày bất kỳ trong lbgLessons của targetWeek
                const sampleLs = lbgLessons.find(l => String(l.weekKey || '').replace(/\D/g, '') === targetWeek && l.ngayFull);
                if (sampleLs) {
                    const m = sampleLs.ngayFull.match(/^(\d{1,2})\/(\d{1,2})\/(\d{4})$/);
                    if (m) {
                        const d = new Date(parseInt(m[3], 10), parseInt(m[2], 10) - 1, parseInt(m[1], 10), 12, 0, 0);
                        const wd = d.getDay(); // 0=CN,1=T2..6=T7
                        const offsetMon = wd === 0 ? 6 : wd - 1;
                        mondayStartMs = d.getTime() - offsetMon * 86400000;
                    }
                }
            }

            const now = new Date();
            const todayEndMs = new Date(now.getFullYear(), now.getMonth(), now.getDate(), 23, 59, 59, 999).getTime();
            const todayStr = `${String(now.getDate()).padStart(2, '0')}/${String(now.getMonth() + 1).padStart(2, '0')}/${now.getFullYear()}`;

            const formatDateFromThu = (thuNum) => {
                if (isNaN(mondayStartMs)) return { ngay: '', dMs: NaN };
                const d = new Date(mondayStartMs + (thuNum - 2) * 86400000);
                const ngay = `${String(d.getDate()).padStart(2, '0')}/${String(d.getMonth() + 1).padStart(2, '0')}/${d.getFullYear()}`;
                return { ngay, dMs: d.getTime() };
            };

            // Lập bảng tra cứu nhanh Tiết mấy từ lbgLessons của tuần targetWeek
            const weekLbg = lbgLessons.filter(l => String(l.weekKey || '').replace(/\D/g, '') === targetWeek);
            const lookupTietFromLbg = (lopStr, monStr, thuNum, buoiStr) => {
                const lops = String(lopStr || '').split(/[,;]/).map(s => s.trim().toUpperCase()).filter(Boolean);
                const mNorm = normVnStr(monStr);
                const wantChieu = normVnStr(buoiStr || '').includes('chieu');
                const wantSang = normVnStr(buoiStr || '').includes('sang');
                const matched = weekLbg.filter(l => {
                    const lLop = String(l.lop || '').toUpperCase();
                    if (lops.length > 0 && !lops.includes(lLop)) return false;
                    const lm = normVnStr(l.mon);
                    if (!(lm === mNorm || lm.includes(mNorm) || mNorm.includes(lm))) return false;
                    const lThu = l.thuNum || parseInt(String(l.thu || '').match(/\d/)?.[0] || '0', 10);
                    if (lThu !== thuNum) return false;
                    if (wantChieu || wantSang) {
                        const lb = normVnStr(l.buoi || '');
                        if (lb) {
                            const isC = lb.includes('chieu') || lb === '2';
                            const isS = lb.includes('sang') || lb === '1';
                            if (wantChieu && isS && !isC) return false;
                            if (wantSang && isC && !isS) return false;
                        }
                    }
                    return true;
                });
                if (!matched.length) return '';
                return matched.map(l => {
                    const t = String(l.tietTkb || '').replace(/[^\d]/g, '');
                    return lops.length > 1 ? `${l.lop}: T${t || '?'}` : (t ? `Tiết ${t}` : '');
                }).filter(Boolean).join(', ');
            };

            const teacherName = (info.hoTen || st.savedConfig?.tenGiaoVien || '').trim();
            const teacherNorm = normVnStr(teacherName);
            await appendLog(`📊 Đang kiểm tra Thống kê SĐB Tuần ${targetWeek} (đến ngày ${todayStr}) qua API...`);

            const url = `${origin}/v5/?call=app.sodaubai.serv.thongke.exportExcel&app_nam_hoc=${year}&my_token=${encodeURIComponent(token)}`;
            const body = new URLSearchParams({
                my_token: token,
                my_user_id: String(uid),
                app_nam_hoc: year,
                winId: '1',
                type: 'html',
                mau: '1',
                orient: 'true',
                cap_hoc: String(window.__dntSharedCapHoc || latestLoginInfoFromPage?.capHoc || '2'),
                diem_truong_id: '0',
                khoi: '0',
                lop_id: '0',
                tuan_hoc: targetWeek
            });

            const resp = await fetch(url, {
                method: 'POST',
                credentials: 'include',
                headers: {
                    'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                    'X-Requested-With': 'XMLHttpRequest'
                },
                body: body.toString()
            });
            if (!resp.ok) throw new Error(`HTTP ${resp.status} khi tải thống kê SĐB`);
            const htmlTxt = await resp.text();
            const doc = new DOMParser().parseFromString(htmlTxt, 'text/html');

            const allItems = [];
            const myItems = [];
            const allItemsAllWeek = [];
            const myItemsAllWeek = [];
            let skippedFuture = 0;

            const colMap = parseThongKeMau1ColumnMap(doc);
            const targetRows = colMap.table ? colMap.table.querySelectorAll('tr') : doc.querySelectorAll('table tr');
            targetRows.forEach(tr => {
                const cells = Array.from(tr.cells).map(c => (c.innerText || c.textContent || '').replace(/\s+/g, ' ').trim());
                if (cells.length < 10) return;
                const stt = cells[0];
                if (!/^\d+$/.test(stt)) return;

                const gv = cells[colMap.gvCol] || '';
                const mon = cells[colMap.monCol] || '';
                const lop = cells[colMap.lopCol] || '';
                const isMine = Boolean(teacherNorm && normVnStr(gv).includes(teacherNorm));

                for (const sl of colMap.slots) {
                    if (sl.colIdx >= cells.length) continue;
                    const cnt = parseInt(cells[sl.colIdx], 10) || 0;
                    if (cnt <= 0) continue;
                    const buoi = sl.buoi;
                    const thuNum = sl.thuNum;
                    const thuLabel = thuNum === 8 ? 'Chủ nhật' : `Thứ ${thuNum}`;
                    const { ngay, dMs } = formatDateFromThu(thuNum);
                    const isFuture = !isNaN(dMs) && dMs > todayEndMs;

                    const tietTxt = isMine ? lookupTietFromLbg(lop, mon, thuNum, buoi) : '';
                    const item = {
                        ngay,
                        thuNum,
                        thuLabel,
                        buoi,
                        tiet: tietTxt || '—',
                        lop,
                        mon,
                        soTiet: cnt,
                        giaoVien: gv,
                        isFuture
                    };
                    allItemsAllWeek.push(item);
                    if (isMine) myItemsAllWeek.push(item);
                    if (isFuture) {
                        if (isMine) skippedFuture += cnt;
                    } else {
                        allItems.push(item);
                        if (isMine) myItems.push(item);
                    }
                }
            });

            const sortFn = (a, b) => (a.thuNum - b.thuNum) || (a.buoi === b.buoi ? 0 : (a.buoi === 'Sáng' ? -1 : 1)) || a.lop.localeCompare(b.lop, undefined, { numeric: true });
            myItems.sort(sortFn);
            allItems.sort(sortFn);
            myItemsAllWeek.sort(sortFn);
            allItemsAllWeek.sort(sortFn);

            const myTotalTiet = myItems.reduce((s, x) => s + x.soTiet, 0);
            const allTotalTiet = allItems.reduce((s, x) => s + x.soTiet, 0);
            const elapsed = ((performance.now() - t0) / 1000).toFixed(2);
            const reportObj = {
                tuan: targetWeek,
                todayStr,
                teacherName,
                myItems,
                allItems,
                myItemsAllWeek,
                allItemsAllWeek,
                skippedFuture,
                elapsed,
                manualOpen: options.manualOpen === true
            };

            if (myItems.length > 0) {
                const batchLines = [
                    `⚠️ Thống kê Tuần ${targetWeek} (đến ${todayStr}): Còn thiếu ${myTotalTiet} tiết của "${teacherName}"${skippedFuture ? ` (bỏ qua ${skippedFuture} tiết chưa đến ngày)` : ''}:`
                ];
                myItems.slice(0, 25).forEach((it, idx) => {
                    batchLines.push(`   ${idx + 1}. ${it.ngay || ''} (${it.thuLabel} - ${it.buoi}${it.tiet && it.tiet !== '—' ? ', ' + it.tiet : ''}) • ${it.lop} • ${it.mon} (${it.soTiet} tiết)`);
                });
                await new Promise(resolve => safeStorageGet(['autoLogs'], (res) => {
                    let logs = Array.isArray(res.autoLogs) ? res.autoLogs : [];
                    const tStr = new Date().toLocaleTimeString('vi-VN', { hour12: false });
                    batchLines.forEach(l => logs.push(`[${tStr}] ${l}`));
                    if (logs.length > 150) logs = logs.slice(-150);
                    safeStorageSet({ autoLogs: logs, currentStatus: batchLines[0] }, resolve);
                }));
            } else {
                await appendLog(`🎉 Thống kê Tuần ${targetWeek} (đến ${todayStr}): Bạn đã ký đủ 100%, không còn tiết nào bỏ sót!${skippedFuture ? ` (đã bỏ qua ${skippedFuture} tiết chưa đến ngày)` : ''}`);
            }

            if (!window.__dntMobileChromeBridgeReady && (options.manualOpen === true || (options.autoOpenModal === true && myItems.length > 0))) {
                showApiStatsModal(reportObj);
            }

            await setProg(1, 1, `📊 Thống kê Tuần ${targetWeek} (đến ${todayStr}): Thiếu ${myTotalTiet} tiết / Toàn trường ${allTotalTiet} tiết`, 100);
            return { ok: true, tuan: targetWeek, myCount: myTotalTiet, totalRows: allTotalTiet, skippedFuture, elapsed, myItems, reportObj };
        } catch (err) {
            const msg = err.message || 'Lỗi tải Thống kê SĐB';
            await appendLog('❌ ' + msg);
            return { ok: false, error: msg };
        }
    }

    function isAfterAutoSignTime(savedConfig) {
        const raw = String(savedConfig?.autoSignAfterTime || '17:00').trim();
        const m = /^(\d{1,2}):(\d{2})$/.exec(raw);
        if (!m) return true;
        const h = parseInt(m[1], 10);
        const min = parseInt(m[2], 10);
        if (isNaN(h) || isNaN(min) || h < 0 || h > 23 || min < 0 || min > 59) return true;
        const now = new Date();
        return (now.getHours() * 60 + now.getMinutes()) >= (h * 60 + min);
    }

    function parseHmToMins(hm, fallbackMin) {
        const m = /^(\d{1,2}):(\d{2})$/.exec(String(hm || '').trim());
        if (!m) return fallbackMin;
        const h = parseInt(m[1], 10), min = parseInt(m[2], 10);
        if (isNaN(h) || isNaN(min) || h < 0 || h > 23 || min < 0 || min > 59) return fallbackMin;
        return h * 60 + min;
    }

    function computePeriodEndMinutes(buoi, tietNum, bellCfg) {
        const cfg = bellCfg || {};
        const bStr = String(buoi || '').trim().toLowerCase();
        const isAfternoon = bStr === '2' || bStr === 'c' || bStr.startsWith('c') || bStr.includes('chi');
        const periodMin = Number(cfg.periodMinutes) || 45;
        const shortBreak = cfg.shortBreakMinutes !== undefined ? Number(cfg.shortBreakMinutes) : 5;
        const longBreakAfter = Number(cfg.longBreakAfterPeriod) || 2;
        const longBreak = cfg.longBreakMinutes !== undefined ? Number(cfg.longBreakMinutes) : 15;
        let start = isAfternoon
            ? parseHmToMins(cfg.afternoonStart, 13 * 60 + 30)
            : parseHmToMins(cfg.morningStart, 7 * 60);
        const safeTiet = Math.max(1, Math.min(5, Number(tietNum) || 1));
        for (let k = 1; k < safeTiet; k++) {
            start += periodMin + (k === longBreakAfter ? longBreak : shortBreak);
        }
        return start + periodMin;
    }

    function extractPeriodNums(tietStr) {
        const s = String(tietStr || '').trim();
        if (!s || s === '—' || s === '-') return [];
        // Ưu tiên bắt đúng số tiết sau T / Tiết / S / C (tránh bắt nhầm số trong tên lớp như "7A5:T1")
        const tagged = [];
        const re = /(?:ti[eế]t\s*|\b[TSC])([1-5])\b/gi;
        let m;
        while ((m = re.exec(s)) !== null) {
            tagged.push(parseInt(m[1], 10));
        }
        if (tagged.length > 0) return tagged;
        // Nếu chuỗi không có tên lớp (vd: "1", "2, 3"), lấy số 1..5
        const cleaned = s.replace(/[0-9]{1,2}[A-Za-zÀ-ỹ]+[0-9]*\s*:/g, '');
        return (cleaned.match(/\b[1-5]\b/g) || []).map(v => parseInt(v, 10));
    }

    function isLessonFinishedByBell(ngayStr, buoi, tietStr, bellCfg, anyPeriod = false) {
        const now = new Date();
        const today = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
        const dm = /(\d{1,2})\/(\d{1,2})(?:\/(\d{4}))?/.exec(String(ngayStr || '').trim());
        // Không xác định được ngày dạy -> tuyệt đối không coi là đã hoàn thành để tránh ký trước
        if (!dm) return false;
        const d = parseInt(dm[1], 10);
        const mo = parseInt(dm[2], 10);
        let y = dm[3] ? parseInt(dm[3], 10) : now.getFullYear();
        if (!dm[3]) {
            if (now.getMonth() === 0 && mo === 12) y -= 1;
            else if (now.getMonth() === 11 && mo === 1) y += 1;
        }
        const lessonDay = new Date(y, mo - 1, d).getTime();
        if (isNaN(lessonDay)) return false;
        if (lessonDay < today) return true;
        if (lessonDay > today) return false;

        // Cùng ngày hôm nay: chỉ coi là hoàn thành khi thời gian hiện tại >= giờ kết thúc tiết dạy
        const nums = extractPeriodNums(tietStr);
        const rawTietUpper = String(tietStr || '').trim().toUpperCase();
        const buoiNorm = String(buoi || '').trim()
            ? buoi
            : (rawTietUpper.startsWith('C') ? '2' : '1');
        // Với dòng tổng hợp nhiều tiết (anyPeriod=true): chỉ cần tiết sớm nhất đã hết giờ (hoặc nếu không rõ số tiết thì tiết 1 của buổi đã hết giờ) để chạy runApiSignSdb lọc chính xác từng tiết LBG
        const targetTiet = nums.length
            ? (anyPeriod ? Math.min(...nums) : Math.max(...nums))
            : (anyPeriod ? 1 : 5);
        const endMins = computePeriodEndMinutes(buoiNorm, targetTiet, bellCfg);
        const nowMins = now.getHours() * 60 + now.getMinutes();
        return nowMins >= endMins;
    }

    async function checkAndRunSilentAutoSign(options = {}) {
        if (!isExtContextAlive() || isRunningApiSign) return { ok: false, signed: 0, busy: true };
        const forceAfterLesson = options && options.forceAfterLesson === true;
        const refreshStats = options && options.refreshStats === true;
        const cfgSt = await new Promise(resolve => safeStorageGet(['savedConfig', 'mobileBellSettings'], resolve));
        const bellCfg = cfgSt.mobileBellSettings || null;
        const autoOnLoadEnabled = Boolean(cfgSt.savedConfig && cfgSt.savedConfig.autoSignOnLoad === true);
        const isAfterLessonMode = !cfgSt.savedConfig || cfgSt.savedConfig.autoSignAfterLesson !== false;
        if (!autoOnLoadEnabled || isRunningApiSign) {
            if (refreshStats && isExtContextAlive()) {
                await fetchSignedSdbFromVnEdu({ backgroundAuto: true }).catch(() => {});
            }
            return { ok: true, signed: 0, skipped: 'disabled' };
        }
        if (!isAfterLessonMode && !isAfterAutoSignTime(cfgSt.savedConfig)) {
            if (refreshStats && isExtContextAlive()) {
                await fetchSignedSdbFromVnEdu({ backgroundAuto: true }).catch(() => {});
            }
            return { ok: true, signed: 0, skipped: 'before_time' };
        }

        const uRes = await fetchUnsignedAlertsForRecentWeeks().catch(() => null);
        if (!uRes || !uRes.ok || uRes.totalTiet <= 0 || isRunningApiSign) {
            if (refreshStats && isExtContextAlive()) {
                await fetchSignedSdbFromVnEdu({ backgroundAuto: true }).catch(() => {});
            }
            return { ok: true, signed: 0, refreshedStats: refreshStats };
        }

        // Luôn lọc chỉ lấy các tuần có ít nhất 1 tiết đã hoàn thành theo giờ dạy (runApiSignSdb sẽ tiếp tục lọc chính xác từng tiết LBG)
        const finishedItems = (uRes.items || []).filter(it =>
            isLessonFinishedByBell(it.ngay, it.buoi, it.tiet, bellCfg, true)
        );
        if (finishedItems.length === 0) {
            console.log('[VnEdu Tools] Tạm hoãn Ký tự động: chưa có tiết nào hoàn thành.');
            if (refreshStats && isExtContextAlive()) {
                await fetchSignedSdbFromVnEdu({ backgroundAuto: true }).catch(() => {});
            }
            return { ok: true, signed: 0, skipped: 'not_finished', refreshedStats: refreshStats };
        }
        // Chỉ ký các tuần thực sự có tiết đã hoàn thành theo giờ trống (ký ngay sau khi hết tiết, không chờ 17:00 và không ký trước)
        const weeksToSign = Array.from(new Set(finishedItems.map(it => String(it.tuan)).filter(Boolean)));
        let totalSigned = 0;
        for (const wk of weeksToSign) {
            if (!isExtContextAlive() || isRunningApiSign) break;
            const r = await runApiSignSdb({ weekFilter: wk, silentAuto: true }).catch(() => null);
            if (r && r.signed > 0) totalSigned += r.signed;
        }
        if (totalSigned > 0) {
            await fetchUnsignedAlertsForRecentWeeks().catch(() => {});
            await fetchSignedSdbFromVnEdu({ backgroundAuto: true }).catch(() => {});
            const lastWk = weeksToSign[weeksToSign.length - 1] || 'CURRENT';
            await runApiStatsSdb({ weekFilter: lastWk, manualOpen: false, autoOpenModal: false, silent: true }).catch(() => {});
        } else if (refreshStats && isExtContextAlive()) {
            await fetchSignedSdbFromVnEdu({ backgroundAuto: true }).catch(() => {});
        }
        return { ok: true, signed: totalSigned, refreshedStats: totalSigned > 0 || refreshStats };
    }

    // Định kỳ mỗi 5 phút: nếu bật "Ký tự động" thì kiểm tra tiết chưa ký và tự động ký
    setInterval(() => {
        if (!isExtContextAlive() || !latestLoginInfoFromPage?.myToken || isRunningApiSign) return;
        safeStorageGet(['savedConfig'], (cfgSt) => {
            if (cfgSt.savedConfig && cfgSt.savedConfig.autoSignOnLoad === true && !isRunningApiSign) {
                checkAndRunSilentAutoSign().catch(() => {});
            }
        });
    }, 5 * 60 * 1000);

    // Kiểm tra mỗi phút: nếu qua ngày mới thì tự động làm mới ngày hiện tại, tuần hiện tại & bảng tiết chưa ký
    let lastPageDateKey = new Date().toDateString();
    setInterval(() => {
        if (!isExtContextAlive()) return;
        const nowKey = new Date().toDateString();
        if (nowKey !== lastPageDateKey) {
            lastPageDateKey = nowKey;
            const info = latestLoginInfoFromPage;
            if (info && info.myToken) {
                fetchSchoolWeeksFromVnEdu(info, true)
                    .then(() => fetchLbgAssignmentsFromVnEdu(info, 'ALL', false).catch(() => {}))
                    .then(() => checkAndRunSilentAutoSign().catch(() => {}));
            }
        }
    }, 60 * 1000);

    // Cầu nối nhận thông tin đăng nhập từ MAIN world (scripts/login-info-main.js)
    window.addEventListener('message', (event) => {
        if (event.source !== window || !event.data) return;
        if (event.data.type === 'VNEDU_LOGIN_INFO_RESULT' && event.data.info) {
            const incoming = event.data.info;
            const prev = latestLoginInfoFromPage || {};
            const sameAccount = !prev.myUserId || !incoming.myUserId || prev.myUserId === incoming.myUserId;
            const merged = sameAccount ? { ...prev } : {};
            for (const [k, v] of Object.entries(incoming)) {
                if (v !== undefined && v !== null && String(v).trim() !== '') merged[k] = v;
            }
            latestLoginInfoFromPage = merged;
            if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                safeStorageGet(['loginInfo'], (st) => {
                    const oldSaved = st.loginInfo || {};
                    const sameSaved = !oldSaved.myUserId || !merged.myUserId || oldSaved.myUserId === merged.myUserId;
                    const finalInfo = sameSaved ? { ...oldSaved } : {};
                    for (const [k, v] of Object.entries(merged)) {
                        if (v !== undefined && v !== null && String(v).trim() !== '') finalInfo[k] = v;
                    }
                    latestLoginInfoFromPage = finalInfo;
                    safeStorageSet({ loginInfo: finalInfo });
                });
            }
            // Tự động cập nhật DS học sinh toàn trường khi khởi động nếu người dùng bật tùy chọn "Tự tải HS"
            if (!hasAutoFetchedStudentsThisLoad && event.data.info.myToken) {
                hasAutoFetchedStudentsThisLoad = true;
                const _tok = event.data.info.myToken, _yr = event.data.info.namHoc, _uid = event.data.info.myUserId;
                safeStorageGet(['savedConfig'], (cfgRes) => {
                    const autoHs = cfgRes?.savedConfig?.autoLoadStudents !== false;
                    if (autoHs) {
                        fetchStudentsFromVnEdu(_tok, _yr, true, _uid);
                    }
                });
            }
            const lbgPromise = (!hasAutoSyncedLbgThisLoad && event.data.info.myToken && (event.data.info.giaoVienId || event.data.info.myUserId))
                ? (hasAutoSyncedLbgThisLoad = true, fetchLbgAssignmentsFromVnEdu(event.data.info, 'ALL', false))
                : Promise.resolve();
            const clsPromise = (!hasAutoFetchedClassesThisLoad && event.data.info.myToken && event.data.info.myUserId)
                ? (hasAutoFetchedClassesThisLoad = true, fetchAllClassesFromVnEdu(event.data.info))
                : Promise.resolve();
            if (!hasAutoFetchedTcmThisLoad && event.data.info.myToken && event.data.info.myUserId) {
                hasAutoFetchedTcmThisLoad = true;
                fetchToChuyenMonFromVnEdu(event.data.info);
            }
            if (!hasAutoEnrichedContactThisLoad && event.data.info.myToken && (!event.data.info.email || !event.data.info.sdt)) {
                hasAutoEnrichedContactThisLoad = true;
                enrichLoginContactFromTeacherApi(latestLoginInfoFromPage || event.data.info);
            }
            if (!hasAutoFetchedUnsignedThisLoad && event.data.info.myToken && event.data.info.myUserId) {
                hasAutoFetchedUnsignedThisLoad = true;
                lbgPromise.then(async () => {
                    await checkAndRunSilentAutoSign();
                });
            }
            if (!hasAutoFetchedSdbThisLoad && event.data.info.myToken) {
                hasAutoFetchedSdbThisLoad = true;
                Promise.all([lbgPromise, clsPromise]).then(() => {
                    if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                        safeStorageGet(['sdbSalaryConfig'], (st) => {
                            const cfg = st.sdbSalaryConfig || {};
                            if (cfg.autoLoadBg === true) {
                                fetchSignedSdbFromVnEdu({
                                    rangeMode: cfg.rangeMode || 'all',
                                    tuTuan: cfg.tuTuan || '1',
                                    denTuan: cfg.denTuan || '18',
                                    scanAllSchool: cfg.scanAllSchool === true,
                                    backgroundMode: true,
                                    minConsecutiveWeeks: cfg.minConsecutiveWeeks || '2',
                                    forceFullRescan: false,
                                    isBgAuto: true
                                });
                            }
                        });
                    }
                }).catch(() => {});
            }

        }
    });

    function openFullPageOvertimeModal(payload = {}) {
        const doc = document;
        doc.getElementById('vnedu-dnt-ot-modal')?.remove();

        const isMobileModal = Boolean(window.flutter_inappwebview) || window.innerWidth < 800 || /Android|iPhone|iPad|Mobile/i.test(navigator.userAgent || '');

        const overlay = doc.createElement('div');
        overlay.id = 'vnedu-dnt-ot-modal';
        overlay.style.cssText = isMobileModal
            ? 'position:fixed;inset:0;background:rgba(15,23,42,0.72);z-index:2147483647;display:flex;align-items:stretch;justify-content:stretch;padding:6px;box-sizing:border-box;font-family:"Segoe UI",Arial,sans-serif;'
            : 'position:fixed;inset:0;background:rgba(15,23,42,0.58);z-index:2147483647;display:flex;align-items:center;justify-content:center;padding:24px;box-sizing:border-box;font-family:"Segoe UI",Arial,sans-serif;';

        const card = doc.createElement('div');
        card.style.cssText = isMobileModal
            ? 'background:#ffffff;border-radius:10px;width:100%;height:100%;max-width:100%;max-height:100%;display:flex;flex-direction:column;box-shadow:0 12px 32px rgba(0,0,0,0.4);overflow:hidden;border:1.5px solid #1d4ed8;'
            : 'background:#ffffff;border-radius:10px;width:96vw;max-width:1440px;max-height:92vh;display:flex;flex-direction:column;box-shadow:0 20px 50px rgba(0,0,0,0.38);overflow:hidden;border:2px solid #1d4ed8;';

        const esc = (s) => String(s ?? '').replace(/[&<>"']/g, m => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[m]));
        const metaText = payload.metaText || '';
        const previewHtml = payload.previewHtml || '';
        const excelHtml = payload.excelHtml || previewHtml;
        const filename = (payload.filename || 'Thong_ke_thua_gio.xlsx').replace(/\.xls$/i, '.xlsx');
        const copyControlHtml = isMobileModal
            ? '<button type="button" id="vnedu-ot-copy-mobile" style="background:#ffffff;color:#1d4ed8;border:none;padding:6px 10px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12px;white-space:nowrap;">📤 Chia sẻ</button>'
            : `<iframe id="vnedu-ot-copy-frame" src="${chrome.runtime.getURL('copy-btn.html')}" allow="clipboard-write; clipboard-read" style="width:168px;height:30px;border:none;border-radius:6px;overflow:hidden;vertical-align:middle;background:#f8fafc;"></iframe>`;

        card.innerHTML = `
            <div style="display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;padding:${isMobileModal ? '10px 12px' : '11px 16px'};background:linear-gradient(135deg,#1d4ed8,#2563eb);color:#fff;gap:8px;box-sizing:border-box;">
                <strong style="font-size:${isMobileModal ? '14px' : '15px'};line-height:1.3;">📊 Thống kê thừa giờ (Theo tuần &amp; tháng)</strong>
                <div style="display:flex;flex-wrap:wrap;align-items:center;gap:6px;${isMobileModal ? 'width:100%;justify-content:flex-end;' : ''}">
                    ${copyControlHtml}
                    <button type="button" id="vnedu-ot-export" style="background:#059669;color:#fff;border:none;padding:6px 10px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12px;white-space:nowrap;">📥 Xuất Excel (.xlsx)</button>
                    <button type="button" id="vnedu-ot-close" style="background:#dc2626;color:#fff;border:none;padding:6px 10px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12px;white-space:nowrap;">✕ Đóng</button>
                </div>
            </div>
            <div style="padding:8px 12px;background:#f8fafc;border-bottom:1px solid #e2e8f0;font-size:12px;font-weight:600;color:#334155;line-height:1.4;">${esc(metaText)}</div>
            <div style="flex:1;overflow:auto;-webkit-overflow-scrolling:touch;padding:${isMobileModal ? '10px 10px 24px 10px' : '16px 20px 26px 16px'};background:#fff;">
                <style>
                    #vnedu-dnt-ot-modal .ot-preview-flex { display:flex; align-items:flex-start; gap:18px; min-width:max-content; }
                    #vnedu-dnt-ot-modal .ot-table { border-collapse:collapse; font-size:12.5px; font-family:"Times New Roman",Arial,sans-serif; color:#111827; }
                    #vnedu-dnt-ot-modal .ot-table th, #vnedu-dnt-ot-modal .ot-table td { border:1px solid #334155 !important; padding:4px 8px !important; white-space:nowrap; }
                    #vnedu-dnt-ot-modal .ot-table .ot-spacer { border-top:none !important; border-bottom:none !important; background:transparent !important; }
                    #vnedu-dnt-ot-modal .ot-table .ot-ghost { border:1px solid #e2e8f0 !important; background:#ffffff !important; }
                    #vnedu-dnt-ot-modal .ot-table td.ot-bottom-top { border-top:1.5px solid #334155 !important; }
                    #vnedu-dnt-ot-modal .ot-hdr-beige { background:#e8e4d8; font-weight:700; text-align:center; }
                    #vnedu-dnt-ot-modal .ot-hdr-blue { background:#cfe2f3; font-weight:700; text-align:center; }
                    #vnedu-dnt-ot-modal .ot-red { color:#dc2626; font-weight:700; }
                    #vnedu-dnt-ot-modal .ot-cn-row td { background:#e8e4d8; color:#b91c1c; font-weight:600; }
                    #vnedu-dnt-ot-modal .ot-kn-row td { color:#b91c1c; font-weight:600; }
                    #vnedu-dnt-ot-modal .ot-total-row td { background:#e8e4d8; font-weight:700; }
                </style>
                ${previewHtml}
            </div>
        `;
        overlay.appendChild(card);
        doc.body.appendChild(overlay);

        const closeModal = () => overlay.remove();
        doc.getElementById('vnedu-ot-close').onclick = closeModal;
        overlay.addEventListener('click', (e) => { if (e.target === overlay) closeModal(); });

        let cachedOtPngDataUrl = '';
        const pushOtPayloadToCopyFrame = () => {
            const copyFrame = doc.getElementById('vnedu-ot-copy-frame');
            if (copyFrame && copyFrame.contentWindow) {
                copyFrame.contentWindow.postMessage({
                    type: 'SET_OT_COPY_PAYLOAD',
                    excelHtml,
                    pngDataUrl: cachedOtPngDataUrl
                }, '*');
            }
        };
        const onOtCopyFrameMsg = (ev) => {
            if (ev.data && ev.data.type === 'OT_COPY_BTN_READY') {
                pushOtPayloadToCopyFrame();
            }
        };
        window.addEventListener('message', onOtCopyFrameMsg);
        const origCloseModal = closeModal;
        const wrappedCloseModal = () => {
            window.removeEventListener('message', onOtCopyFrameMsg);
            origCloseModal();
        };
        doc.getElementById('vnedu-ot-close').onclick = wrappedCloseModal;
        overlay.addEventListener('click', (e) => { if (e.target === overlay) wrappedCloseModal(); });

        requestAnimationFrame(() => {
            setTimeout(async () => {
                try {
                    const tableEl = card.querySelector('table.ot-table') || card.querySelector('table');
                    if (tableEl && window.VnEduExcelReader?.renderDomTableToPngBlob) {
                        const pngBlob = await window.VnEduExcelReader.renderDomTableToPngBlob(tableEl);
                        if (pngBlob) {
                            cachedOtPngDataUrl = await new Promise((resolve) => {
                                const fr = new FileReader();
                                fr.onload = () => resolve(String(fr.result || ''));
                                fr.onerror = () => resolve('');
                                fr.readAsDataURL(pngBlob);
                            });
                            pushOtPayloadToCopyFrame();
                        }
                    }
                } catch (err) {
                    console.warn('⚠️ [VnEdu Tools - DNT] Pre-render OT PNG lỗi:', err);
                }
            }, 50);
        });

        const mobileCopyBtn = doc.getElementById('vnedu-ot-copy-mobile');
        if (mobileCopyBtn) {
            mobileCopyBtn.onclick = async () => {
                try {
                    let dataUrl = cachedOtPngDataUrl;
                    if (!dataUrl) {
                        const tableEl = card.querySelector('table.ot-table') || card.querySelector('table');
                        if (tableEl && window.VnEduExcelReader?.renderDomTableToPngBlob) {
                            const pngBlob = await window.VnEduExcelReader.renderDomTableToPngBlob(tableEl);
                            if (pngBlob) {
                                dataUrl = await new Promise((resolve) => {
                                    const fr = new FileReader();
                                    fr.onload = () => resolve(String(fr.result || ''));
                                    fr.onerror = () => resolve('');
                                    fr.readAsDataURL(pngBlob);
                                });
                                cachedOtPngDataUrl = dataUrl;
                            }
                        }
                    }
                    if (dataUrl) {
                        const pngName = filename.replace(/\.xlsx$/i, '.png');
                        if (typeof window.__dntShareFile === 'function') {
                            await window.__dntShareFile(dataUrl, pngName, 'image/png');
                        } else {
                            const a = doc.createElement('a');
                            a.href = dataUrl;
                            a.download = pngName;
                            doc.body.appendChild(a);
                            a.click();
                            a.remove();
                        }
                        mobileCopyBtn.textContent = '✅ Đã mở chia sẻ';
                        setTimeout(() => { mobileCopyBtn.textContent = '📤 Chia sẻ'; }, 2000);
                    }
                } catch (_) {}
            };
        }

        doc.getElementById('vnedu-ot-export').onclick = async () => {
            const rd = payload.reportData;
            if (!rd || !window.VnEduExcelReader?.buildOvertimeXlsxBytes) return;
            const rep = {
                ...rd,
                rows: (rd.rows || []).map(r => ({ mon: r.mon, lop: r.lop, weekCounts: new Map(r.weekEntries || []) })),
                weekTotals: new Map(rd.weekTotalsEntries || [])
            };
            const bytes = await window.VnEduExcelReader.buildOvertimeXlsxBytes(rep);
            const mime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
            if (typeof window.__dntShareFile === 'function') {
                await window.__dntShareFile(bytes, filename, mime);
                return;
            }
            const blob = new Blob([bytes], { type: mime });
            const url = safeCreateObjectURL(blob);
            const a = doc.createElement('a');
            a.href = url;
            a.download = filename;
            doc.body.appendChild(a);
            a.click();
            a.remove();
            setTimeout(() => safeRevokeObjectURL(url), 1500);
        };
    }



    // =========================================================================
    // HỒ SƠ NHÂN SỰ CHI TIẾT (LƯƠNG, HẠNG, BẬC, PHỤ CẤP, CHỨC VỤ, MÔN DẠY)
    // Sử dụng API chuẩn vnEdu v5:
    // - app.edu.giao_vien.service.nhan_su.getDanhSach
    // - vnedu.giaovien.api.getHoSoGV&id=<gv_id>
    // - edu.giao_vien.listToBoMonByTruong
    // - vnedu.pmis_common.getDMMonPhu
    // =========================================================================
    async function fetchSchoolStaffHoSoFromVnEdu(options = {}) {
        const st = await new Promise(resolve =>
            safeStorageGet(['loginInfo', 'schoolStaffProfiles', 'schoolClassesInfo', 'schoolOvertimeConfig'], resolve)
        );
        const info = { ...(st.loginInfo || {}), ...(latestLoginInfoFromPage || {}) };
        const token = String(info?.myToken || info?.token || '').trim();
        const uid = String(info?.myUserId || info?.userId || info?.id || '').trim();
        const year = String(info?.namHoc || (new Date().getMonth() >= 7 ? new Date().getFullYear() : new Date().getFullYear() - 1)).trim();

        const cached = st.schoolStaffProfiles;
        if (!options.force && cached && cached.ok && Array.isArray(cached.staff) && cached.staff.length > 0) {
            const ageMs = Date.now() - (Number(cached.fetchedAt) || 0);
            if (ageMs < 30 * 60 * 1000) {
                return cached;
            }
        }

        if (!token || !uid) {
            if (cached && cached.ok && Array.isArray(cached.staff) && cached.staff.length > 0) {
                return cached;
            }
            return { ok: false, error: 'Chưa có thông tin đăng nhập vnEdu. Hãy mở trang vnEdu và tải lại.' };
        }

        const origin = (window.location && window.location.origin && window.location.origin !== 'null')
            ? window.location.origin
            : 'https://vnedu.vn';

        const fetchJson = async (qsObj) => {
            try {
                const qs = new URLSearchParams({
                    _dc: String(Date.now()),
                    my_user_id: uid,
                    app_nam_hoc: year,
                    my_token: token,
                    ...qsObj
                }).toString();
                const resp = await fetch(`${origin}/v5/?${qs}`, { credentials: 'include' });
                if (!resp.ok) return null;
                const txt = (await resp.text()).trim();
                if (!txt || (txt[0] !== '{' && txt[0] !== '[')) return null;
                return JSON.parse(txt);
            } catch (_) {
                return null;
            }
        };

        const extractArr = (data) => {
            if (!data) return [];
            if (Array.isArray(data)) return data;
            const arr = data.aRoot || data.data || data.rows || data.items || data.list || findFirstObjectArray(data) || [];
            return Array.isArray(arr) ? arr : [];
        };

        const parseNum = (v) => {
            if (v === null || v === undefined || v === '') return null;
            const s = String(v).replace(',', '.').replace(/[^0-9.-]/g, '');
            const n = parseFloat(s);
            return Number.isFinite(n) ? n : null;
        };

        const cleanName = (raw) => {
            let s = String(raw || '').replace(/\s+/g, ' ').trim();
            s = s.replace(/\s*\([^)]*(hiệu\s*trưởng|hiệu\s*phó|tổ\s*trưởng|tổ\s*phó|cbql|bgh)[^)]*\)\s*/gi, ' ');
            s = s.replace(/\s*[-–—]\s*[a-zA-Z0-9._%+-]+(?:@|_gmail\.com|_yahoo|_outlook|_vnedu)[a-zA-Z0-9._-]*\s*$/i, '');
            s = s.replace(/\s*[-–—]\s*[a-z0-9_.-]{4,}\s*$/i, '');
            return s.replace(/\s+/g, ' ').trim();
        };

        // Bước 1: Gọi song song DS nhân sự + DS Tổ bộ môn + Danh mục môn phụ
        const [nsData, toData, monPhuData, gvListData] = await Promise.all([
            fetchJson({ call: 'app.edu.giao_vien.service.nhan_su.getDanhSach', page: '1', start: '0', limit: '1000' }),
            fetchJson({ call: 'edu.giao_vien.listToBoMonByTruong', nam_hoc: year, page: '1', start: '0', limit: '500' }),
            fetchJson({ call: 'vnedu.pmis_common.getDMMonPhu', page: '1', start: '0', limit: '500' }),
            fetchJson({ call: 'edu.giao_vien.getList', nam_hoc: year, page: '1', start: '0', limit: '1000' })
        ]);

        const deptById = new Map();
        const roleByGvId = new Map(); // gv_id -> { role, groupName }
        const ROLE_PRIO = { HT: 5, PHT: 4, TPT: 3, TT: 2, TP: 1 };
        const setRoleId = (id, role, groupName = '') => {
            const k = String(id || '').trim();
            if (!k || k === '0' || k === '-1') return;
            const prev = roleByGvId.get(k);
            if (!prev || (ROLE_PRIO[role] || 0) > (ROLE_PRIO[prev.role] || 0)) {
                roleByGvId.set(k, { role, groupName: String(groupName || '').trim() });
            } else if (prev && !prev.groupName && groupName) {
                prev.groupName = String(groupName).trim();
            }
        };

        const departments = [];
        for (const t of extractArr(toData)) {
            if (!t || typeof t !== 'object') continue;
            const id = String(t.id ?? t.to_bo_mon_id ?? t.to_chuyen_mon_id ?? '').trim();
            const ten = String(t.ten ?? t.ten_to ?? t.ten_to_bo_mon ?? '').replace(/\s+/g, ' ').trim();
            if (!id || !ten) continue;
            const rec = {
                id,
                ten,
                toTruongId: String(t.to_truong_id ?? '').trim(),
                toTruongTen: cleanName(t.to_truong_ten ?? t.ho_ten ?? ''),
                toPhoId: String(t.to_pho_id ?? '').trim(),
                toPhoTen: cleanName(t.to_pho_ten ?? ''),
                toPho2Id: String(t.to_pho2_id ?? '').trim(),
                bghId: String(t.ban_giam_hieu_id ?? '').trim()
            };
            deptById.set(id, rec);
            departments.push(rec);
            if (rec.toTruongId && rec.toTruongId !== '0') setRoleId(rec.toTruongId, 'TT', ten);
            if (rec.toPhoId && rec.toPhoId !== '0') setRoleId(rec.toPhoId, 'TP', ten);
            if (rec.toPho2Id && rec.toPho2Id !== '0') setRoleId(rec.toPho2Id, 'TP', ten);
            if (rec.bghId && rec.bghId !== '0') setRoleId(rec.bghId, 'PHT', ten);
        }

        const subjectById = new Map();
        for (const m of extractArr(monPhuData)) {
            if (!m || typeof m !== 'object') continue;
            const id = String(m.id ?? '').trim();
            const ten = String(m.ten1 ?? m.ten2 ?? m.ten ?? m.name ?? '').trim();
            if (id && ten) subjectById.set(id, ten);
        }

        // Gom danh sách gv_id cần lấy hồ sơ
        const baseByGvId = new Map();
        const addBase = (item) => {
            if (!item || typeof item !== 'object') return;
            if (String(item.deleted ?? '0') === '1') return;
            const gvId = String(item.gv_id ?? item.giao_vien_id ?? item.id ?? '').trim();
            const hoTen = cleanName(item.ho_ten ?? item.full_name ?? item.hoten ?? item.ten_giao_vien ?? item.name ?? '');
            if (!gvId || gvId === '0' || gvId === '-1' || !hoTen || hoTen.length < 2) return;
            if (!baseByGvId.has(gvId)) {
                baseByGvId.set(gvId, {
                    gvId,
                    userId: String(item.user_id ?? '').trim(),
                    fullName: hoTen,
                    gender: String(item.gioi_tinh ?? '').trim(),
                    dob: String(item.ngay_sinh ?? '').trim(),
                    phone: String(item.dien_thoai ?? item.dien_thoai_dd ?? '').trim(),
                    status: String(item.trang_thai ?? '').trim(),
                    chucVuBase: String(item.chuc_vu ?? '').trim()
                });
            }
        };

        extractArr(nsData).forEach(addBase);
        extractArr(gvListData).forEach(addBase);

        // Nếu tài khoản GV chỉ thấy 1 người nhưng có giaoVienId của bản thân -> vẫn đảm bảo có mặt
        if (info.giaoVienId && !baseByGvId.has(String(info.giaoVienId))) {
            addBase({
                gv_id: String(info.giaoVienId),
                user_id: uid,
                ho_ten: info.hoTen || info.fullName || ''
            });
        }

        const gvIds = Array.from(baseByGvId.keys());
        const hoSoByGvId = new Map();

        // Bước 2: Lấy chi tiết getHoSoGV song song (tối đa 6 luồng đồng thời để nhẹ máy chủ)
        const CONCURRENCY = 6;
        let cursor = 0;
        const worker = async () => {
            while (cursor < gvIds.length) {
                const idx = cursor++;
                const gvId = gvIds[idx];
                const raw = await fetchJson({
                    call: 'vnedu.giaovien.api.getHoSoGV',
                    id: gvId,
                    page: '1',
                    start: '0',
                    limit: '25'
                });
                if (!raw) continue;
                let rec = null;
                if (Array.isArray(raw)) {
                    rec = raw[0] || null;
                } else if (raw && typeof raw === 'object') {
                    if (raw.gv_id || raw.full_name || raw.hs_luong || raw.ngach_id || raw.hang_gv_id) {
                        rec = raw;
                    } else {
                        const arr = extractArr(raw);
                        if (arr.length > 0 && typeof arr[0] === 'object') rec = arr[0];
                        else if (raw.data && typeof raw.data === 'object' && !Array.isArray(raw.data)) rec = raw.data;
                    }
                }
                if (rec) hoSoByGvId.set(gvId, rec);
            }
        };
        await Promise.all(Array.from({ length: Math.min(CONCURRENCY, Math.max(1, gvIds.length)) }, () => worker()));

        const classifyPos = (txt) => {
            const n = normVnStr(txt || '');
            if (!n) return '';
            if (/pho\s*hieu\s*truong|\bpht\b|hieu\s*pho/.test(n)) return 'PHT';
            if (/\bhieu\s*truong\b|\bht\b/.test(n) && !n.includes('pho')) return 'HT';
            if (/tong\s*phu\s*trach|\btpt\s*doi\b|phu\s*trach\s*doi/.test(n)) return 'TPT';
            if (/to\s*truong|truong\s*to|\bttcm\b/.test(n) && !n.includes('pho')) return 'TT';
            if (/to\s*pho|pho\s*to|\btpcm\b/.test(n)) return 'TP';
            return '';
        };

        const extractHoSoDuties = (txt) => {
            const n = normVnStr(txt || '');
            if (!n) return [];
            const out = [];
            if (/bi\s*thu\s*(chi\s*bo|dang\s*bo|dang\s*uy)/.test(n)) out.push('BT_CB');
            if (/chu\s*tich\s*cong\s*doan|\bctcd\b/.test(n)) out.push('CT_CD');
            if (/bi\s*thu\s*doan|tro\s*ly\s*thanh\s*nien/.test(n)) out.push('BT_DOAN');
            if (/phong\s*tin\s*hoc|chuyen\s*doi\s*so|cong\s*nghe\s*thong\s*tin|\bcntt\b|quan\s*tri\s*(mang|he\s*thong)/.test(n)) out.push('CNTT');
            if (/thiet\s*bi|thi\s*nghiem|phong\s*(hoc\s*)?bo\s*mon/.test(n)) out.push('THIET_BI');
            if (/thu\s*vien/.test(n)) out.push('THU_VIEN');
            if (/tu\s*van\s*hoc\s*sinh|tu\s*van\s*tam\s*ly/.test(n)) out.push('TU_VAN');
            if (/tap\s*su|thu\s*viec/.test(n)) out.push('TAP_SU');
            return out;
        };

        const myNormName = normVnStr(info.hoTen || info.fullName || '');
        const staff = [];

        for (const [gvId, base] of baseByGvId.entries()) {
            const h = hoSoByGvId.get(gvId) || {};
            const fullName = cleanName(h.full_name ?? h.ho_ten ?? base.fullName);
            const normName = normVnStr(fullName);
            const userId = String(h.user_id ?? base.userId ?? '').trim();

            const deptId = String(h.to_chuyen_mon ?? '').trim();
            const deptRec = deptById.get(deptId) || null;
            const roleFromDept = roleByGvId.get(gvId) || null;
            const departmentName = deptRec?.ten || roleFromDept?.groupName || '';

            const highestPosition = String(h.chucvu_caonhat ?? base.chucVuBase ?? '').trim();
            const isTptFlag = String(h.IS_TONG_PHU_TRACH_DOI ?? '0') === '1' || /tong\s*phu\s*trach|phu\s*trach\s*doi/.test(normVnStr(highestPosition));

            let roleCode = classifyPos(highestPosition);
            if (isTptFlag && (!roleCode || (ROLE_PRIO.TPT > (ROLE_PRIO[roleCode] || 0)))) {
                roleCode = 'TPT';
            }
            if (roleFromDept && (!roleCode || (ROLE_PRIO[roleFromDept.role] || 0) > (ROLE_PRIO[roleCode] || 0))) {
                roleCode = roleFromDept.role;
            }

            const duties = extractHoSoDuties(highestPosition);
            const mainSubjectId = String(h.nhiemvu_monday_id ?? '').trim();
            const mainSubject = subjectById.get(mainSubjectId) || '';

            const crossSet = new Set();
            const rawMonPhu = String(h.mon_phu ?? '').trim();
            if (rawMonPhu) {
                rawMonPhu.split(/[,;|]+/).map(x => x.trim()).filter(Boolean).forEach(tok => {
                    const mapped = subjectById.get(tok) || (!/^\d+$/.test(tok) ? tok : '');
                    if (mapped && mapped !== mainSubject) crossSet.add(mapped);
                });
            }
            const rawNangKhieu = String(h.nang_khieu ?? '').trim();
            if (rawNangKhieu) {
                const nkNorm = normVnStr(rawNangKhieu);
                if (/the\s*duc|the\s*thao|gdtc/.test(nkNorm) && mainSubject !== 'GDTC') crossSet.add('GDTC');
                if (/am\s*nhac|ca\s*hat|dan/.test(nkNorm) && mainSubject !== 'Âm nhạc') crossSet.add('Âm nhạc');
                if (/my\s*thuat|ve|hoi\s*hoa/.test(nkNorm) && mainSubject !== 'Mỹ thuật') crossSet.add('Mỹ thuật');
                if (/tin\s*hoc|may\s*tinh|cntt/.test(nkNorm) && mainSubject !== 'Tin học') crossSet.add('Tin học');
            }

            const teachingClasses = String(h.day_cac_lop ?? '')
                .split(/[,;|]+/)
                .map(x => x.trim())
                .filter(Boolean);

            const hsl = parseNum(h.hs_luong);
            const pcThamNien = parseNum(h.phu_cap_tn_nghe_nghiep ?? h.MUC_PHU_CAP_THAM_NIEN);
            const pcUuDai = parseNum(h.phu_cap_uu_dai);
            const pcVuotKhung = parseNum(h.phu_cap_tnvk);
            const pcThuHut = parseNum(h.phu_cap_thu_hut);
            const pcDacBiet = parseNum(h.phu_cap_dac_biet);
            const pcDacThu = parseNum(h.phu_cap_dac_thu);
            const pcKiemNhiem = parseNum(h.phu_cap_kiem_nhiem);
            const pcCongVu = parseNum(h.phu_cap_cong_vu);
            const pcChucVu = parseNum(h.hs_phucap_cv);
            const pcKhuVuc = parseNum(h.hs_pc_khu_vuc);
            const pcTrachNhiem = parseNum(h.hs_pc_trach_nhiem);
            const pcDocHai = parseNum(h.hs_pc_doc_hai);
            const pcKhac = parseNum(h.hs_phu_cap_khac);
            const chenhLechBaoLuu = parseNum(h.chenh_lech_bao_luu);

            const isMe = (userId && userId === uid)
                || (info.giaoVienId && gvId === String(info.giaoVienId))
                || (myNormName && normName === myNormName);

            staff.push({
                gvId,
                userId,
                fullName,
                normName,
                gender: String(h.gioi_tinh ?? base.gender ?? '').trim(),
                dob: String(h.ngay_sinh ?? base.dob ?? '').trim(),
                phone: String(h.dien_thoai_dd ?? base.phone ?? '').trim(),
                email: String(h.email ?? '').trim(),
                status: String(base.status || 'Đang làm việc'),
                departmentId: deptId,
                departmentName,
                highestPosition,
                isTpt: isTptFlag,
                roleCode,
                duties,
                actualTeachPeriods: parseNum(h.SO_TIET_THUC_DAY_TREN_TUAN) || 0,
                actualDutyPeriods: parseNum(h.SO_TIET_THUC_KIEM_NHIEM_TREN_TUAN) || 0,
                mainSubjectId,
                mainSubject,
                crossSubjects: Array.from(crossSet),
                teachingClasses,
                ngachCode: String(h.ngach_id ?? h.hang_gv_id ?? '').trim(),
                hangTen: String(h.hang_gv_ten ?? '').trim(),
                bac: parseInt(String(h.bac ?? '0'), 10) || 0,
                hsl: hsl || 0,
                ngayHuongNgach: String(h.ngay_huong_ngach ?? '').trim(),
                mocTinhLuongSau: String(h.moc_tinh_luong_sau ?? '').trim(),
                ngayTuyenDung: String(h.ngay_tuyen_dung ?? '').trim(),
                ngayVaoNganh: String(h.ngay_vaonganh_gd ?? '').trim(),
                ngayBhxh: String(h.ngay_bhxh ?? '').trim(),
                ngayHuongTtn: String(h.ngay_huong_ttn ?? '').trim(),
                pcUuDai: pcUuDai || 0,
                pcThamNien: pcThamNien || 0,
                pcVuotKhung: pcVuotKhung || 0,
                pcThuHut: pcThuHut || 0,
                pcDacBiet: pcDacBiet || 0,
                pcDacThu: pcDacThu || 0,
                pcKiemNhiem: pcKiemNhiem || 0,
                pcCongVu: pcCongVu || 0,
                pcChucVu: pcChucVu || 0,
                pcKhuVuc: pcKhuVuc || 0,
                pcTrachNhiem: pcTrachNhiem || 0,
                pcDocHai: pcDocHai || 0,
                pcKhac: pcKhac || 0,
                chenhLechBaoLuu: chenhLechBaoLuu || 0,
                hasHoSo: hoSoByGvId.has(gvId),
                isMe
            });
        }

        // Tính phụ cấp phổ biến toàn trường (mode) cho Ưu đãi nghề, Khu vực, Thu hút
        const pickMode = (vals) => {
            const freq = new Map();
            for (const v of vals) {
                if (!v || v <= 0) continue;
                const k = String(v);
                freq.set(k, (freq.get(k) || 0) + 1);
            }
            let bestV = 0;
            let bestC = 0;
            for (const [k, c] of freq.entries()) {
                if (c > bestC) { bestC = c; bestV = parseFloat(k); }
            }
            return bestV;
        };

        const commonAllowances = {
            pcUd: pickMode(staff.map(s => s.pcUuDai)),
            pcKv: pickMode(staff.map(s => s.pcKhuVuc)),
            pcTh: pickMode(staff.map(s => s.pcThuHut))
        };

        const baseSalary = Number(st.schoolOvertimeConfig?.baseSalary) > 0
            ? Number(st.schoolOvertimeConfig.baseSalary)
            : 2530000;

        const payload = {
            ok: true,
            year,
            fetchedAt: Date.now(),
            schoolName: String(info?.tenTruong || info?.schoolName || info?.truong || document.title || '').trim(),
            currentUserId: uid,
            currentTeacherName: String(info?.hoTen || info?.fullName || '').trim(),
            baseSalary,
            staffCount: staff.length,
            hoSoCount: staff.filter(s => s.hasHoSo).length,
            commonAllowances,
            departments,
            staff
        };

        try {
            chrome.storage.local.set({ schoolStaffProfiles: payload }, () => { void chrome.runtime.lastError; });
        } catch (_) {}

        return payload;
    }

    async function fetchSchoolLeadershipRolesFromVnEdu(options = {}) {
        const st = await new Promise(resolve => safeStorageGet(['loginInfo', 'schoolClassesInfo', 'schoolLeadershipRoles'], resolve));
        const info = { ...(st.loginInfo || {}), ...(latestLoginInfoFromPage || {}) };
        const token = info?.myToken || '';
        const uid = info?.myUserId || '';
        const year = String(info?.namHoc || new Date().getFullYear()).trim();
        if (!token || !uid) {
            return { ok: false, error: 'Chưa có thông tin đăng nhập vnEdu. Hãy mở trang vnEdu và tải lại.' };
        }

        const origin = (window.location && window.location.origin && window.location.origin !== 'null')
            ? window.location.origin
            : 'https://vnedu.vn';

        const allCls = st.schoolClassesInfo?.classes || [];
        const firstKhoi = parseInt(String(allCls[0]?.khoi || '6'), 10) || 6;
        let capHoc = firstKhoi >= 10 ? '3' : (firstKhoi <= 5 ? '1' : '2');

        const safeFetchArr = async (qsObj) => {
            try {
                const qs = new URLSearchParams({
                    _dc: String(Date.now()),
                    my_user_id: String(uid),
                    app_nam_hoc: year,
                    my_token: token,
                    ...qsObj
                }).toString();
                const resp = await fetch(`${origin}/v5/?${qs}`, { credentials: 'include' });
                if (!resp.ok) return [];
                const txt = (await resp.text()).trim();
                if (!txt || (txt[0] !== '{' && txt[0] !== '[')) return [];
                const data = JSON.parse(txt);
                const arr = Array.isArray(data)
                    ? data
                    : (data?.data || data?.rows || data?.items || data?.list || findFirstObjectArray(data) || []);
                return Array.isArray(arr) ? arr : [];
            } catch (_) {
                return [];
            }
        };

        const cleanName = (raw) => {
            let s = String(raw || '').replace(/\s+/g, ' ').trim();
            s = s.replace(/\s*\([^)]*(hiệu\s*trưởng|hiệu\s*phó|tổ\s*trưởng|tổ\s*phó|cbql|bgh)[^)]*\)\s*/gi, ' ');
            s = s.replace(/\s*[-–]\s*(hiệu\s*trưởng|phó\s*hiệu\s*trưởng|hiệu\s*phó|tổ\s*trưởng|tổ\s*phó).*$/i, '');
            s = s.replace(/\s*[-–]\s*[a-z0-9._%+-]{3,}$/i, '');
            return s.replace(/\s+/g, ' ').trim();
        };

        const classifyRoleText = (txt) => {
            const n = normVnStr(txt || '');
            if (!n) return '';
            if (/pho\s*hieu\s*truong|\bpht\b|pho\s*ht|hieu\s*pho/.test(n)) return 'PHT';
            if (/\bhieu\s*truong\b|\bht\b/.test(n) && !n.includes('pho')) return 'HT';
            if (/tong\s*phu\s*trach|\btpt\s*doi\b|phu\s*trach\s*doi/.test(n)) return 'TPT';
            if (/to\s*truong|truong\s*to|\bttcm\b/.test(n) && !n.includes('pho')) return 'TT';
            if (/to\s*pho|pho\s*to|\btpcm\b/.test(n)) return 'TP';
            return '';
        };

        const extractExtraDuties = (txt) => {
            const n = normVnStr(txt || '');
            if (!n) return [];
            const duties = [];
            if (/bi\s*thu\s*(chi\s*bo|dang\s*bo|dang\s*uy)/.test(n)) duties.push('BT_CB');
            if (/chu\s*tich\s*cong\s*doan|\bctcd\b/.test(n)) duties.push('CT_CD');
            if (/bi\s*thu\s*doan|tro\s*ly\s*thanh\s*nien/.test(n)) duties.push('BT_DOAN');
            if (/phong\s*tin\s*hoc|chuyen\s*doi\s*so|cong\s*nghe\s*thong\s*tin|\bcntt\b|quan\s*tri\s*(mang|he\s*thong)/.test(n)) duties.push('CNTT');
            if (/thiet\s*bi|thi\s*nghiem|phong\s*(hoc\s*)?bo\s*mon/.test(n)) duties.push('THIET_BI');
            if (/thu\s*vien/.test(n)) duties.push('THU_VIEN');
            if (/tu\s*van\s*hoc\s*sinh|tu\s*van\s*tam\s*ly/.test(n)) duties.push('TU_VAN');
            if (/tap\s*su|thu\s*viec/.test(n)) duties.push('TAP_SU');
            return duties;
        };

        const ROLE_PRIORITY = { HT: 5, PHT: 4, TPT: 3, TT: 2, TP: 1 };
        const ROLE_LABEL = {
            HT: 'Hiệu trưởng',
            PHT: 'Phó Hiệu trưởng',
            TPT: 'Tổng phụ trách Đội',
            TT: 'Tổ trưởng chuyên môn',
            TP: 'Tổ phó chuyên môn'
        };

        const roleMap = new Map(); // normName -> { name, normName, role, roleLabel, groupName }
        const profileMap = new Map(); // normName -> { name, duties: [], hsl, pcTn, pcVk, pcCv, pcKhac, startYear }

        const parseNum = (v) => {
            if (v === null || v === undefined || v === '') return null;
            const s = String(v).replace(',', '.').replace(/[^0-9.-]/g, '');
            const n = parseFloat(s);
            return Number.isFinite(n) ? n : null;
        };
        const parseStartYear = (v) => {
            if (!v) return null;
            const m = String(v).match(/(19[7-9]\d|20[0-3]\d)/);
            return m ? parseInt(m[1], 10) : null;
        };
        const upsertProfile = (rawName, patch = {}) => {
            const name = cleanName(rawName);
            if (!name || name.length < 2 || /^\d+$/.test(name)) return;
            const nKey = normVnStr(name);
            if (!nKey || /^truong\s+(th|thcs|thpt|mn|ptdt)/i.test(nKey)) return;
            const cur = profileMap.get(nKey) || { name, normName: nKey, duties: [] };
            if (Array.isArray(patch.duties)) {
                patch.duties.forEach(d => { if (d && !cur.duties.includes(d)) cur.duties.push(d); });
            }
            if (patch.hsl !== null && patch.hsl !== undefined && patch.hsl > 1 && patch.hsl <= 12 && !cur.hsl) cur.hsl = patch.hsl;
            if (patch.pcTn !== null && patch.pcTn !== undefined && patch.pcTn >= 0 && patch.pcTn <= 100 && cur.pcTn === undefined) cur.pcTn = patch.pcTn;
            if (patch.pcVk !== null && patch.pcVk !== undefined && patch.pcVk >= 0 && patch.pcVk <= 100 && cur.pcVk === undefined) cur.pcVk = patch.pcVk;
            if (patch.pcCv !== null && patch.pcCv !== undefined && patch.pcCv >= 0 && patch.pcCv <= 3 && cur.pcCv === undefined) cur.pcCv = patch.pcCv;
            if (patch.pcKhac !== null && patch.pcKhac !== undefined && patch.pcKhac >= 0 && patch.pcKhac <= 5 && cur.pcKhac === undefined) cur.pcKhac = patch.pcKhac;
            if (patch.startYear && !cur.startYear) cur.startYear = patch.startYear;
            profileMap.set(nKey, cur);
        };

        const registerRole = (rawName, role, groupName = '') => {
            if (!role || !ROLE_PRIORITY[role]) return;
            const name = cleanName(rawName);
            if (!name || name.length < 2 || /^\d+$/.test(name)) return;
            const nKey = normVnStr(name);
            if (!nKey || /^truong\s+(th|thcs|thpt|mn|ptdt)/i.test(nKey)) return;
            const prev = roleMap.get(nKey);
            if (!prev || ROLE_PRIORITY[role] > ROLE_PRIORITY[prev.role]) {
                roleMap.set(nKey, {
                    name,
                    normName: nKey,
                    role,
                    roleLabel: ROLE_LABEL[role],
                    groupName: String(groupName || '').replace(/\s+/g, ' ').trim()
                });
            } else if (prev && !prev.groupName && groupName) {
                prev.groupName = String(groupName || '').replace(/\s+/g, ' ').trim();
            }
        };

        const idToName = new Map();
        const rememberTeacherId = (ids, name) => {
            const cName = cleanName(name);
            if (!cName || cName.length < 2 || /^\d+$/.test(cName)) return;
            ids.forEach(id => {
                const s = String(id || '').trim();
                if (s && s !== '0' && s !== '-1' && !idToName.has(s)) {
                    idToName.set(s, cName);
                }
            });
        };

        const resolveTeacherToken = (val) => {
            if (val === null || val === undefined) return [];
            if (Array.isArray(val)) return val.flatMap(resolveTeacherToken);
            if (typeof val === 'object') {
                const nm = val.ho_ten ?? val.hoten ?? val.full_name ?? val.ten_giao_vien ?? val.ten_gv ?? val.name ?? val.text ?? '';
                if (nm) return [String(nm)];
                const id = val.giao_vien_id ?? val.gv_id ?? val.id ?? val.can_bo_id ?? '';
                return id && idToName.has(String(id).trim()) ? [idToName.get(String(id).trim())] : [];
            }
            const str = String(val).trim();
            if (!str || str === '0' || str === '-1') return [];
            const parts = str.split(/[,;|]+/).map(x => x.trim()).filter(Boolean);
            const out = [];
            for (const p of parts) {
                if (/^\d+$/.test(p)) {
                    if (idToName.has(p)) out.push(idToName.get(p));
                } else {
                    out.push(p);
                }
            }
            return out;
        };

        // BƯỚC 1: Tải danh sách giáo viên để ánh xạ ID -> Tên + kiểm tra trực tiếp trường chức vụ
        const gvEndpoints = [
            { call: 'edu.giao_vien.getList', nam_hoc: year, page: '1', start: '0', limit: '1000' },
            { call: 'edu.ho_so_can_bo.getList', nam_hoc: year, cap_hoc: capHoc, page: '1', start: '0', limit: '1000' },
            { call: 'edu.giao_vien.getGiaoVien', nam_hoc: year, cap_hoc: capHoc, page: '1', start: '0', limit: '1000' },
            { call: 'edu.lich_bao_giang.getGiaoVien', namHoc: year, capHoc, toChuyenMon: '0', diemTruongKHDH: '0', page: '1', start: '0', limit: '1000' },
            { call: 'edu.gadt.listGiaoVien', nam_hoc: year, to_chuyen_mon_id: '0', page: '1', start: '0', limit: '1000' }
        ];
        const gvResults = await Promise.all(gvEndpoints.map(ep => safeFetchArr(ep)));
        for (const arr of gvResults) {
            for (const item of arr) {
                if (!item || typeof item !== 'object') continue;
                let rawName = '';
                let ids = [];
                let roleText = '';
                let groupName = '';
                if (Array.isArray(item)) {
                    ids = [item[0]];
                    rawName = item.find((v, idx) => idx > 0 && typeof v === 'string' && v.trim().length >= 2) || '';
                    roleText = item.filter(v => typeof v === 'string').join(' ');
                } else {
                    ids = [item.giao_vien_id, item.gv_id, item.id, item.can_bo_id, item.user_id, item.value];
                    rawName = item.ho_ten ?? item.hoten ?? item.full_name ?? item.ten_giao_vien ?? item.ten_gv ?? item.ten_can_bo ?? item.name ?? item.text ?? '';
                    groupName = item.ten_to_chuyen_mon ?? item.ten_to ?? item.ten_to_bo_mon ?? item.to_chuyen_mon_ten ?? '';
                    roleText = [
                        item.chuc_vu, item.ten_chuc_vu, item.chuc_danh, item.ten_chuc_danh,
                        item.vai_tro, item.ten_vai_tro, item.nhiem_vu, item.kiem_nhiem,
                        item.chuc_vu_to, item.vai_tro_to, item.chuc_vu_chuyen_mon, item.loai_can_bo,
                        rawName
                    ].filter(Boolean).join(' ');

                    // Cờ boolean / số nếu có
                    const isTrue = (v) => v === true || v === 1 || v === '1' || String(v || '').toLowerCase() === 'true';
                    if (isTrue(item.is_hieu_truong) || isTrue(item.la_hieu_truong)) registerRole(rawName, 'HT');
                    if (isTrue(item.is_pho_hieu_truong) || isTrue(item.la_pho_hieu_truong) || isTrue(item.is_hieu_pho)) registerRole(rawName, 'PHT');
                    if (isTrue(item.is_to_truong) || isTrue(item.la_to_truong)) registerRole(rawName, 'TT', groupName);
                    if (isTrue(item.is_to_pho) || isTrue(item.la_to_pho)) registerRole(rawName, 'TP', groupName);
                }
                rememberTeacherId(ids, rawName);
                const rCode = classifyRoleText(roleText);
                if (rCode) registerRole(rawName, rCode, groupName);
                const extraDuties = extractExtraDuties(roleText);
                if (!Array.isArray(item) && rawName) {
                    const hslVal = parseNum(item.he_so_luong ?? item.hsl ?? item.he_so ?? item.he_so_luong_hien_huong);
                    const pcTnDirect = parseNum(item.phu_cap_tham_nien ?? item.pc_tham_nien ?? item.tham_nien_nghe ?? item.pc_tn);
                    const startYr = parseStartYear(item.ngay_vao_nganh ?? item.nam_vao_nganh ?? item.ngay_tuyen_dung ?? item.ngay_bien_che ?? item.ngay_bd_cong_tac);
                    const curYr = new Date().getFullYear();
                    let computedTn = pcTnDirect;
                    if (computedTn === null && startYr && startYr >= 1975 && startYr <= curYr) {
                        const yrs = curYr - startYr;
                        if (yrs >= 5) computedTn = Math.min(45, yrs);
                    }
                    const pcVkVal = parseNum(item.phu_cap_vuot_khung ?? item.pc_vuot_khung ?? item.vuot_khung ?? item.pc_vk);
                    const pcCvVal = parseNum(item.phu_cap_chuc_vu ?? item.pc_chuc_vu ?? item.he_so_pc_cv ?? item.pc_cv);
                    const pcKhacVal = parseNum(item.phu_cap_khu_vuc ?? item.pc_khu_vuc ?? item.phu_cap_khac ?? item.pc_khac);
                    if (extraDuties.length > 0 || hslVal !== null || computedTn !== null || pcVkVal !== null || pcCvVal !== null || pcKhacVal !== null || startYr) {
                        upsertProfile(rawName, {
                            duties: extraDuties,
                            hsl: hslVal,
                            pcTn: computedTn,
                            pcVk: pcVkVal,
                            pcCv: pcCvVal,
                            pcKhac: pcKhacVal,
                            startYear: startYr
                        });
                    }
                } else if (extraDuties.length > 0 && rawName) {
                    upsertProfile(rawName, { duties: extraDuties });
                }
            }
        }

        // BƯỚC 2: Ban Giám Hiệu (edu.giao_vien.getBanGiamHieu)
        let bghArr = await safeFetchArr({ call: 'edu.giao_vien.getBanGiamHieu', nam_hoc: year, page: '1', start: '0', limit: '100' });
        if (bghArr.length === 0) {
            bghArr = await safeFetchArr({ call: 'edu.giao_vien.getBanGiamHieu', namHoc: year, page: '1', start: '0', limit: '100' });
        }
        for (const item of bghArr) {
            if (!item || typeof item !== 'object') continue;
            let rawName = '';
            let roleStr = '';
            let pIds = [];
            if (Array.isArray(item)) {
                pIds = [item[0]];
                roleStr = item.filter(v => typeof v === 'string').join(' ');
                rawName = item.find((v, idx) => idx > 0 && typeof v === 'string' && v.trim().length >= 2) || '';
            } else {
                pIds = [item.giao_vien_id, item.gv_id, item.id, item.can_bo_id, item.user_id];
                rawName = item.ho_ten ?? item.hoten ?? item.full_name ?? item.ten_giao_vien ?? item.ten_gv ?? item.name ?? item.text ?? '';
                roleStr = [
                    item.chuc_vu, item.ten_chuc_vu, item.chuc_danh, item.ten_chuc_danh,
                    item.loai_chuc_vu, item.vai_tro, item.mo_ta, rawName
                ].filter(Boolean).join(' ');
            }
            if (!rawName || /^\d+$/.test(String(rawName).trim())) {
                for (const pid of pIds) {
                    const s = String(pid || '').trim();
                    if (s && idToName.has(s)) { rawName = idToName.get(s); break; }
                }
            }
            const rCode = classifyRoleText(roleStr);
            if (rCode === 'HT' || rCode === 'PHT') {
                registerRole(rawName, rCode);
            }
        }

        // BƯỚC 3: Danh sách Tổ chuyên môn / Tổ bộ môn (lấy Tổ trưởng, Tổ phó)
        const groupEndpoints = [
            { call: 'edu.giao_vien.listToBoMonByTruong', nam_hoc: year, page: '1', start: '0', limit: '1000' },
            { call: 'edu.gadt.listToChuyenMon', nam_hoc: year, page: '1', start: '0', limit: '1000' },
            { call: 'edu.to_bo_mon.getList', nam_hoc: year, page: '1', start: '0', limit: '1000' }
        ];
        const groupResults = await Promise.all(groupEndpoints.map(ep => safeFetchArr(ep)));
        const discoveredGroupIds = new Map(); // id -> name

        for (const arr of groupResults) {
            for (const item of arr) {
                if (!item || typeof item !== 'object' || Array.isArray(item)) continue;
                const gId = String(item.id ?? item.to_bo_mon_id ?? item.to_chuyen_mon_id ?? item.ma_to ?? '').trim();
                const gName = String(item.ten_to ?? item.ten ?? item.ten_to_bo_mon ?? item.ten_to_chuyen_mon ?? item.name ?? item.text ?? '').replace(/\s+/g, ' ').trim();
                if (gId && gId !== '0' && gId !== '-1' && !discoveredGroupIds.has(gId)) {
                    discoveredGroupIds.set(gId, gName);
                }

                // Kiểm tra tất cả các key có thể chứa Tổ trưởng / Tổ phó
                const ttCandidates = [
                    item.ten_to_truong, item.ho_ten_to_truong, item.to_truong_name, item.to_truong_ten,
                    item.giao_vien_to_truong, item.truong_to_ten, item.to_truong, item.truong_to,
                    item.to_truong_id, item.id_to_truong, item.truong_to_id, item.gv_to_truong_id,
                    item.giao_vien_id_to_truong, item.ds_to_truong, item.list_to_truong
                ];
                const tpCandidates = [
                    item.ten_to_pho, item.ho_ten_to_pho, item.to_pho_name, item.to_pho_ten,
                    item.giao_vien_to_pho, item.pho_to_ten, item.to_pho, item.pho_to,
                    item.to_pho_id, item.id_to_pho, item.pho_to_id, item.gv_to_pho_id,
                    item.giao_vien_id_to_pho, item.ds_to_pho, item.list_to_pho
                ];

                // Dò động thêm các key lạ chứa to_truong / truong_to / to_pho / pho_to
                for (const [k, v] of Object.entries(item)) {
                    if (v === null || v === undefined || v === '') continue;
                    const kl = k.toLowerCase();
                    if ((kl.includes('to_truong') || kl.includes('truong_to')) && !ttCandidates.includes(v)) {
                        ttCandidates.push(v);
                    } else if ((kl.includes('to_pho') || kl.includes('pho_to')) && !tpCandidates.includes(v)) {
                        tpCandidates.push(v);
                    }
                }

                for (const cand of ttCandidates) {
                    for (const nm of resolveTeacherToken(cand)) {
                        registerRole(nm, 'TT', gName);
                    }
                }
                for (const cand of tpCandidates) {
                    for (const nm of resolveTeacherToken(cand)) {
                        registerRole(nm, 'TP', gName);
                    }
                }
                if (item.ban_giam_hieu_id && String(item.ban_giam_hieu_id) !== '0') {
                    for (const nm of resolveTeacherToken(item.ban_giam_hieu_id)) {
                        registerRole(nm, 'PHT', gName);
                    }
                }
            }
        }

        // BƯỚC 4: Nếu đã có danh sách tổ mà chưa tìm thấy TT/TP -> thử gọi danh sách GV từng tổ
        const hasTtOrTp = Array.from(roleMap.values()).some(r => r.role === 'TT' || r.role === 'TP');
        if (!hasTtOrTp && discoveredGroupIds.size > 0) {
            const gEntries = Array.from(discoveredGroupIds.entries()).slice(0, 20);
            await Promise.all(gEntries.map(async ([gId, gName]) => {
                let members = await safeFetchArr({ call: 'edu.giao_vien.getGiaoVienByToBoMon', to_bo_mon_id: gId, nam_hoc: year, page: '1', start: '0', limit: '200' });
                if (members.length === 0) {
                    members = await safeFetchArr({ call: 'edu.giao_vien.listGiaoVienToBoMon', to_bo_mon_id: gId, nam_hoc: year, page: '1', start: '0', limit: '200' });
                }
                for (const m of members) {
                    if (!m || typeof m !== 'object' || Array.isArray(m)) continue;
                    const rawName = m.ho_ten ?? m.hoten ?? m.full_name ?? m.ten_giao_vien ?? m.ten_gv ?? m.name ?? '';
                    const isTrue = (v) => v === true || v === 1 || v === '1' || String(v || '').toLowerCase() === 'true';
                    if (isTrue(m.is_to_truong) || isTrue(m.la_to_truong) || isTrue(m.to_truong)) registerRole(rawName, 'TT', gName);
                    if (isTrue(m.is_to_pho) || isTrue(m.la_to_pho) || isTrue(m.to_pho)) registerRole(rawName, 'TP', gName);
                    const rText = [m.chuc_vu, m.ten_chuc_vu, m.vai_tro, m.chuc_vu_to, m.nhiem_vu, rawName].filter(Boolean).join(' ');
                    const rCode = classifyRoleText(rText);
                    if (rCode === 'TT' || rCode === 'TP') registerRole(rawName, rCode, gName);
                }
            }));
        }

        // BƯỚC 5: Bổ sung hồ sơ nhân sự chi tiết (getHoSoGV: chức vụ, TPT, HSL, thâm niên, vượt khung, phụ cấp chức vụ & khác)
        let commonAllowances = { pcUd: 0, pcKv: 0, pcTh: 0 };
        try {
            const staffRes = await fetchSchoolStaffHoSoFromVnEdu({ force: !!options.force });
            if (staffRes && staffRes.ok && Array.isArray(staffRes.staff)) {
                if (staffRes.commonAllowances) commonAllowances = staffRes.commonAllowances;
                for (const s of staffRes.staff) {
                    if (!s || !s.fullName) continue;
                    if (s.roleCode) {
                        registerRole(s.fullName, s.roleCode, s.departmentName || '');
                    } else if (s.isTpt) {
                        registerRole(s.fullName, 'TPT', s.departmentName || '');
                    }
                    const startYr = parseStartYear(s.ngayVaoNganh || s.ngayTuyenDung || s.ngayBhxh);
                    const extraPcSum = Number(((s.pcTrachNhiem || 0) + (s.pcDocHai || 0) + (s.pcKhac || 0) + (s.chenhLechBaoLuu || 0)).toFixed(3));
                    // Ưu tiên ghi đè trực tiếp dữ liệu chuẩn từ getHoSoGV lên profileMap
                    const nameC = cleanName(s.fullName);
                    const nKey = normVnStr(nameC);
                    if (nKey) {
                        const cur = profileMap.get(nKey) || { name: nameC, normName: nKey, duties: [] };
                        if (Array.isArray(s.duties)) {
                            s.duties.forEach(d => { if (d && !cur.duties.includes(d)) cur.duties.push(d); });
                        }
                        if (s.hsl > 1 && s.hsl <= 12) cur.hsl = s.hsl;
                        if (s.pcThamNien >= 0 && s.pcThamNien <= 100 && s.hasHoSo) cur.pcTn = s.pcThamNien;
                        if (s.pcVuotKhung >= 0 && s.pcVuotKhung <= 100 && s.hasHoSo) cur.pcVk = s.pcVuotKhung;
                        if (s.pcChucVu > 0 && s.pcChucVu <= 3) cur.pcCv = s.pcChucVu;
                        if (extraPcSum > 0) cur.pcKhac = extraPcSum;
                        if (startYr) cur.startYear = startYr;
                        cur.gvId = s.gvId || cur.gvId || '';
                        cur.hangTen = s.hangTen || cur.hangTen || '';
                        cur.ngachCode = s.ngachCode || cur.ngachCode || '';
                        cur.bac = s.bac || cur.bac || 0;
                        cur.ngayHuongNgach = s.ngayHuongNgach || cur.ngayHuongNgach || '';
                        cur.mocTinhLuongSau = s.mocTinhLuongSau || cur.mocTinhLuongSau || '';
                        cur.ngayVaoNganh = s.ngayVaoNganh || cur.ngayVaoNganh || '';
                        cur.ngayTuyenDung = s.ngayTuyenDung || cur.ngayTuyenDung || '';
                        cur.ngayBhxh = s.ngayBhxh || cur.ngayBhxh || '';
                        cur.ngayHuongTtn = s.ngayHuongTtn || cur.ngayHuongTtn || '';
                        profileMap.set(nKey, cur);
                    }
                }
            }
        } catch (_) {}

        const roles = Array.from(roleMap.values());
        const profiles = Array.from(profileMap.values());
        const counts = {
            ht: roles.filter(r => r.role === 'HT').length,
            pht: roles.filter(r => r.role === 'PHT').length,
            tpt: roles.filter(r => r.role === 'TPT').length,
            tt: roles.filter(r => r.role === 'TT').length,
            tp: roles.filter(r => r.role === 'TP').length,
            duties: profiles.filter(p => Array.isArray(p.duties) && p.duties.length > 0).length
        };
        const rawSchoolName = String(info?.tenTruong || info?.schoolName || info?.truong || document.title || '').trim();
        const normSch = normVnStr(rawSchoolName);
        let detectedSchoolType = capHoc === '1' ? 'th_2b' : (capHoc === '3' ? 'thpt' : 'thcs');
        if (/dtbt|ban\s*tru|dtnt|noi\s*tru/.test(normSch)) {
            detectedSchoolType = capHoc === '3' ? 'thpt_dtnt' : 'thcs_dtbt';
        } else if (/tieu\s*hoc/.test(normSch) && !/thcs|trung\s*hoc/.test(normSch)) {
            detectedSchoolType = 'th_2b';
        } else if (/thpt|trung\s*hoc\s*pho\s*thong/.test(normSch)) {
            detectedSchoolType = 'thpt';
        }
        let totalStudents = 0;
        allCls.forEach(c => {
            const ss = parseInt(String(c.siSo ?? c.soHocSinh ?? c.si_so ?? '').replace(/\D/g, ''), 10);
            if (ss > 0 && ss < 200) totalStudents += ss;
        });
        const schoolMeta = {
            schoolName: rawSchoolName,
            capHoc,
            detectedSchoolType,
            classCount: allCls.length,
            totalStudents
        };
        const payload = { ok: true, year, fetchedAt: Date.now(), roles, profiles, counts, schoolMeta, commonAllowances };
        try {
            chrome.storage.local.set({ schoolLeadershipRoles: payload }, () => { void chrome.runtime.lastError; });
        } catch (_) {}
        return payload;
    }

    if (typeof chrome !== 'undefined' && chrome.runtime && chrome.runtime.onMessage) {

    // =========================================================================
    // TẠO TKB THÔNG MINH: LẤY DS LỚP, GV, MÔN HỌC, PCCM TỪ VNEDU
    // =========================================================================
    async function fetchTkbVnEduData() {
        try {
            try {
                window.postMessage({ type: 'VNEDU_REFRESH_LOGIN_INFO' }, '*');
                await new Promise(r => setTimeout(r, 300));
            } catch (_) {}

            const st = await new Promise(resolve =>
                safeStorageGet([
                    'loginInfo',
                    'schoolClassesInfo',
                    'lbgKhdhData',
                    'dayThayMeta',
                    'schoolLeadershipRoles',
                    'schoolOvertimeConfig',
                    'lbgConfig'
                ], resolve)
            );
            const info = { ...(st.loginInfo || {}), ...(latestLoginInfoFromPage || {}) };
            const uid = String(info.myUserId || info.userId || info.id || '').trim();
            const token = String(info.myToken || info.token || '').trim();
            const year = String(info.namHoc || (new Date().getMonth() >= 7 ? new Date().getFullYear() : new Date().getFullYear() - 1)).trim();
            const origin = (window.location && window.location.origin && window.location.origin !== 'null')
                ? window.location.origin
                : 'https://vnedu.vn';

            const safeFetchArr = async (params) => {
                if (!uid || !token) return [];
                try {
                    const qs = new URLSearchParams({
                        _dc: String(Date.now()),
                        my_user_id: uid,
                        app_nam_hoc: year,
                        my_token: token,
                        ...params
                    }).toString();
                    const res = await fetch(`${origin}/v5/?${qs}`, { credentials: 'include' });
                    if (!res.ok) return [];
                    const txt = (await res.text()).trim();
                    if (!txt || (txt[0] !== '{' && txt[0] !== '[')) return [];
                    const data = JSON.parse(txt);
                    const arr = Array.isArray(data)
                        ? data
                        : (data?.data || data?.rows || data?.items || data?.list || findFirstObjectArray(data) || []);
                    return Array.isArray(arr) ? arr : [];
                } catch (_) {
                    return [];
                }
            };

            // 1. Danh sách lớp & GVCN
            let rawClasses = (st.schoolClassesInfo && Array.isArray(st.schoolClassesInfo.classes))
                ? st.schoolClassesInfo.classes
                : [];
            // Nếu cache schoolClassesInfo trống HOẶC thiếu thông tin GVCN -> gọi trực tiếp edu.lop_hoc.getLop (chuẩn giống Lớp & Ảnh / Điểm danh)
            const hasAnyGvcnInCache = rawClasses.some(c =>
                String(c.gvcnId || c.chu_nhiem_id || c.gvcn_id || c.tenGvcn || c.hotengv || c.ten_gvcn || c.gvcn || '').trim() !== ''
            );
            if ((rawClasses.length === 0 || !hasAnyGvcnInCache) && uid && token) {
                const lopArr = await safeFetchArr({ call: 'edu.lop_hoc.getLop', nam_hoc: year, page: '1', start: '0', limit: '300' });
                if (lopArr.length > 0) {
                    rawClasses = lopArr.map(c => ({
                        id: String(c.id ?? c.lop_id ?? c.lop_hoc_id ?? '').trim(),
                        tenLop: String(c.ten ?? c.ten_lop ?? c.name ?? '').trim(),
                        khoi: String(c.khoi ?? c.khoi_id ?? '').trim(),
                        gvcnId: String(c.chu_nhiem_id ?? c.gv_id ?? c.gvcn_id ?? c.giao_vien_cn_id ?? c.gv_chu_nhiem_id ?? c.giao_vien_id ?? '').trim(),
                        tenGvcn: String(c.hotengv ?? c.full_name ?? c.ten_gvcn ?? c.ho_ten_gvcn ?? c.gvcn_ten ?? c.gvcn_name ?? c.ten_chu_nhiem ?? c.gvcn ?? '').replace(/\s*[-–]\s*[a-z0-9._%+-]{3,}$/i, '').trim(),
                        diemTruong: String(c.ten_diem_truong ?? c.diem_truong ?? '').trim()
                    })).filter(c => c.id && c.tenLop);
                }
            }

            const classes = rawClasses.map(c => {
                const name = String(c.tenLop || c.ten || c.name || '').trim();
                const mGrade = name.match(/\d+/);
                const grade = String(c.khoi || c.grade || (mGrade ? mGrade[0] : '') || '').trim();
                return {
                    id: String(c.id || c.lop_id || name),
                    name,
                    grade,
                    homeroomTeacherId: String(c.gvcnId || c.chu_nhiem_id || c.gvcn_id || c.gv_id || c.homeroomTeacherId || '').trim(),
                    homeroomTeacherName: String(c.tenGvcn || c.hotengv || c.full_name || c.gvcnName || c.ten_gvcn || c.gvcn || c.homeroomTeacherName || '').replace(/\s*[-–]\s*[a-z0-9._%+-]{3,}$/i, '').trim(),
                    campus: String(c.diemTruong || c.ten_diem_truong || c.campus || '').trim()
                };
            }).filter(c => c.id && c.name);

            // Xác định cấp học (ưu tiên API getCapHoc2, fallback từ khối lớp)
            const firstKhoi = parseInt(String(classes[0]?.grade || '6'), 10) || 6;
            let capHoc = firstKhoi >= 10 ? '3' : (firstKhoi <= 5 ? '1' : '2');
            try {
                const capArr = await safeFetchArr({ call: 'edu.lich_bao_giang.getCapHoc2', namHoc: year });
                if (capArr.length > 0) {
                    const cid = String(capArr[0]?.id ?? capArr[0]?.cap_hoc ?? capArr[0]?.value ?? '').trim();
                    if (/^[1-4]$/.test(cid)) capHoc = cid;
                }
            } catch (_) {}

            // 2. Danh sách giáo viên (dùng đầy đủ 6 endpoint chuẩn giống Dạy thay + parse cả dạng array & object)
            const teacherMap = new Map();
            const detectRoleFromObj = (item) => {
                if (!item || typeof item !== 'object') return '';
                if (item.is_hieu_truong === 1 || item.is_hieu_truong === true) return 'principal';
                if (item.is_pho_hieu_truong === 1 || item.is_pho_hieu_truong === true) return 'vice_principal';
                if (item.is_to_truong === 1 || item.is_to_truong === true) return 'dept_head';
                if (item.is_to_pho === 1 || item.is_to_pho === true) return 'dept_deputy';
                const rawRole = [
                    item.ten_chuc_vu, item.chuc_vu, item.chuc_vu_chinh, item.chuc_danh,
                    item.chuc_vu_to, item.nhiem_vu, item.vai_tro, item.ten_nhom_quyen,
                    item.ten_vai_tro, item.position, item.role
                ].filter(Boolean).join(' ').toLowerCase();
                if (!rawRole) {
                    if (item.is_bgh === 1 || item.is_bgh === true) return 'vice_principal';
                    return '';
                }
                if (/phó\s*hiệu\s*trưởng|\bpht\b|p\.\s*hiệu\s*trưởng/.test(rawRole)) return 'vice_principal';
                if (/hiệu\s*trưởng|\bht\b/.test(rawRole)) return 'principal';
                if (/tổ\s*trưởng|\bttcm\b/.test(rawRole)) return 'dept_head';
                if (/tổ\s*phó|\btpcm\b/.test(rawRole)) return 'dept_deputy';
                if (/ban\s*giám\s*hiệu|\bbgh\b/.test(rawRole)) return 'vice_principal';
                return '';
            };
            const addTeacherItem = (item) => {
                if (!item) return;
                let id = '';
                let name = '';
                let dept = '';
                let role = '';
                if (Array.isArray(item)) {
                    id = String(item[0] ?? '').trim();
                    name = String(item.find((v, idx) => idx > 0 && typeof v === 'string' && v.trim().length >= 2) || '').trim();
                } else if (typeof item === 'object') {
                    id = String(item.giao_vien_id ?? item.gv_id ?? item.id ?? item.can_bo_id ?? item.user_id ?? item.value ?? '').trim();
                    name = String(item.ho_ten ?? item.hoten ?? item.full_name ?? item.ten_giao_vien ?? item.ten_gv ?? item.ten_can_bo ?? item.ten ?? item.name ?? item.text ?? '').replace(/\s*[-–—]\s*[a-zA-Z0-9._%+-]+(?:@|_gmail\.com|_yahoo|_outlook|_vnedu)[a-zA-Z0-9._-]*\s*$/i, '').replace(/\s*[-–—]\s*[a-z0-9_.-]{4,}\s*$/i, '').replace(/\s+/g, ' ').trim();
                    dept = String(item.ten_to_chuyen_mon ?? item.ten_to_bo_mon ?? item.ten_to ?? item.to_bo_mon ?? item.to_chuyen_mon_ten ?? item.toName ?? '').trim();
                    role = detectRoleFromObj(item);
                }
                if (!id || id === '0' || id === '-1' || !name || name.length < 2) return;
                const lower = name.toLowerCase();
                if (lower.includes('tất cả') || lower.includes('chọn giáo viên') || lower.includes('admin') || lower.includes('nhà trường') || lower.startsWith('trường th')) return;
                if (!teacherMap.has(id)) {
                    teacherMap.set(id, { id, name, department: dept, schoolRole: role });
                } else {
                    const cur = teacherMap.get(id);
                    if (dept && !cur.department) cur.department = dept;
                    if (role && !cur.schoolRole) cur.schoolRole = role;
                }
            };

            const teacherEndpoints = [
                { call: 'edu.giao_vien.getList', nam_hoc: year, page: '1', start: '0', limit: '1000' },
                { call: 'edu.giao_vien.getGiaoVien', nam_hoc: year, cap_hoc: capHoc, page: '1', start: '0', limit: '1000' },
                { call: 'edu.lich_bao_giang.getGiaoVien', namHoc: year, capHoc, toChuyenMon: '0', diemTruongKHDH: '0', page: '1', start: '0', limit: '1000' },
                { call: 'edu.lich_bao_giang.getGiaoVien', nam_hoc: year, cap_hoc: capHoc, page: '1', start: '0', limit: '1000' },
                { call: 'edu.gadt.listGiaoVien', nam_hoc: year, to_chuyen_mon_id: '0', page: '1', start: '0', limit: '1000' },
                { call: 'app.sodaubai.serv.so_dau_bai.getGiaoVien', cap_hoc: capHoc, page: '1', start: '0', limit: '1000' }
            ];
            for (const ep of teacherEndpoints) {
                const arr = await safeFetchArr(ep);
                if (arr.length > 0) {
                    for (const item of arr) addTeacherItem(item);
                    const hasRoleOrDept = Array.from(teacherMap.values()).some(t => t.schoolRole || t.department);
                    if (teacherMap.size > 0 && hasRoleOrDept) break;
                }
            }

            // Fallback từ cache dayThayMeta (nếu đã từng tải DS GV toàn trường)
            if (teacherMap.size === 0 && st.dayThayMeta && Array.isArray(st.dayThayMeta.teachers)) {
                for (const t of st.dayThayMeta.teachers) {
                    addTeacherItem({ id: t.id, ho_ten: t.name, ten_to: t.toName || '' });
                }
            }

            // Bổ sung GVCN từ DS lớp và GV đang đăng nhập nếu chưa có
            for (const c of classes) {
                if (c.homeroomTeacherId && c.homeroomTeacherName && !teacherMap.has(c.homeroomTeacherId)) {
                    teacherMap.set(c.homeroomTeacherId, {
                        id: c.homeroomTeacherId,
                        name: c.homeroomTeacherName,
                        department: ''
                    });
                }
            }
            if (info.giaoVienId && info.hoTen && !teacherMap.has(String(info.giaoVienId))) {
                teacherMap.set(String(info.giaoVienId), {
                    id: String(info.giaoVienId),
                    name: String(info.hoTen).trim(),
                    department: String(info.toChuyenMonTen || '').trim()
                });
            }
            // 2B. Lấy chức danh BGH (HT, PHT), Tổ trưởng, Tổ phó, Tổng phụ trách & kiêm nhiệm từ các API chuyên dụng của vnEdu
            // (edu.giao_vien.getBanGiamHieu, listToBoMonByTruong, getGiaoVienByToBoMon, edu.ho_so_can_bo.getList...)
            try {
                const roleRes = await fetchSchoolLeadershipRolesFromVnEdu();
                if (roleRes && roleRes.ok) {
                    const roleCodeToApp = {
                        HT: 'principal',
                        PHT: 'vice_principal',
                        TPT: 'tpt',
                        TT: 'dept_head',
                        TP: 'dept_deputy'
                    };
                    const appRolePrio = {
                        '': 0,
                        dept_deputy: 1,
                        dept_head: 2,
                        tpt: 3,
                        vice_principal: 4,
                        principal: 5
                    };
                    const teacherByNormName = new Map();
                    for (const t of teacherMap.values()) {
                        const nk = normVnStr(t.name || '');
                        if (nk && !teacherByNormName.has(nk)) {
                            teacherByNormName.set(nk, t);
                        }
                    }
                    const findTeacherByRoleName = (rawName, normName) => {
                        const nk = normName || normVnStr(rawName || '');
                        if (!nk) return null;
                        if (teacherByNormName.has(nk)) return teacherByNormName.get(nk);
                        // Fallback khớp tương đối khi tên có kèm ký tự phụ
                        for (const [k, t] of teacherByNormName.entries()) {
                            if (k.length >= 6 && (k.includes(nk) || nk.includes(k))) return t;
                        }
                        return null;
                    };

                    if (Array.isArray(roleRes.roles)) {
                        for (const r of roleRes.roles) {
                            if (!r || !r.role) continue;
                            const target = findTeacherByRoleName(r.name, r.normName);
                            if (!target) continue;
                            if (r.groupName && !target.department) {
                                target.department = String(r.groupName).trim();
                            }
                            const mappedRole = roleCodeToApp[r.role] || '';
                            if (mappedRole) {
                                const curPrio = appRolePrio[target.schoolRole || ''] || 0;
                                const newPrio = appRolePrio[mappedRole] || 0;
                                if (newPrio > curPrio) {
                                    target.schoolRole = mappedRole;
                                }
                            } else if (r.role === 'TPT') {
                                // Tổng phụ trách Đội: tự động ghi nhận tiết giảm kiêm nhiệm nếu chưa có
                                target.extraReductionPeriods = Math.max(target.extraReductionPeriods || 0, 3);
                            }
                        }
                    }

                    if (Array.isArray(roleRes.profiles)) {
                        for (const p of roleRes.profiles) {
                            if (!p || !Array.isArray(p.duties) || p.duties.length === 0) continue;
                            const target = findTeacherByRoleName(p.name, p.normName);
                            if (!target) continue;
                            let extraRed = 0;
                            for (const d of p.duties) {
                                if (d === 'BT_CB' || d === 'CT_CD' || d === 'CNTT' || d === 'THIET_BI' || d === 'THU_VIEN' || d === 'TU_VAN') {
                                    extraRed += 3;
                                } else if (d === 'BT_DOAN' || d === 'TAP_SU') {
                                    extraRed += 2;
                                }
                            }
                            if (extraRed > 0) {
                                target.extraReductionPeriods = Math.max(target.extraReductionPeriods || 0, Math.min(extraRed, 6));
                            }
                        }
                    }
                }
            } catch (_) {}

            // 2C. Tổng hợp bổ sung từ TẤT CẢ các tiện ích cũ đã lưu (Thừa giờ toàn trường, Dạy thay, Xuất LBG) + Đồng bộ ID GVCN theo tên
            try {
                const roleCodeToApp2 = { HT: 'principal', PHT: 'vice_principal', TPT: 'tpt', TT: 'dept_head', TP: 'dept_deputy' };
                const appRolePrio2 = { '': 0, dept_deputy: 1, dept_head: 2, tpt: 3, vice_principal: 4, principal: 5 };
                const teacherByNorm2 = new Map();
                for (const t of teacherMap.values()) {
                    const nk = normVnStr(t.name || '');
                    if (nk && !teacherByNorm2.has(nk)) teacherByNorm2.set(nk, t);
                }
                const matchTeacherByName = (rawName, normName) => {
                    const nk = normName || normVnStr(rawName || '');
                    if (!nk || nk.length < 3) return null;
                    if (teacherByNorm2.has(nk)) return teacherByNorm2.get(nk);
                    for (const [k, t] of teacherByNorm2.entries()) {
                        if (k.length >= 6 && (k.includes(nk) || nk.includes(k))) return t;
                    }
                    return null;
                };
                const applyRole = (target, mappedRole, deptName = '') => {
                    if (!target) return;
                    if (deptName && !target.department) target.department = String(deptName).trim();
                    if (!mappedRole) return;
                    const curP = appRolePrio2[target.schoolRole || ''] || 0;
                    const newP = appRolePrio2[mappedRole] || 0;
                    if (newP > curP) target.schoolRole = mappedRole;
                };
                const classifyRoleStr = (txt) => {
                    const n = normVnStr(txt || '');
                    if (!n) return '';
                    if (/pho\s*hieu\s*truong|\bpht\b|pho\s*ht|hieu\s*pho/.test(n)) return 'vice_principal';
                    if (/\bhieu\s*truong\b|\bht\b/.test(n) && !n.includes('pho')) return 'principal';
                    if (/to\s*truong|truong\s*to|\bttcm\b/.test(n) && !n.includes('pho')) return 'dept_head';
                    if (/to\s*pho|pho\s*to|\btpcm\b/.test(n)) return 'dept_deputy';
                    return '';
                };

                // Nguồn A: Cache schoolLeadershipRoles (từ tab Thừa giờ toàn trường)
                const cachedRoles = st.schoolLeadershipRoles && Array.isArray(st.schoolLeadershipRoles.roles)
                    ? st.schoolLeadershipRoles.roles
                    : [];
                for (const r of cachedRoles) {
                    if (!r || !r.role) continue;
                    const target = matchTeacherByName(r.name, r.normName);
                    if (!target) continue;
                    const mapped = roleCodeToApp2[String(r.role).toUpperCase()] || '';
                    if (mapped) applyRole(target, mapped, r.groupName || '');
                    else if (String(r.role).toUpperCase() === 'TPT') {
                        target.extraReductionPeriods = Math.max(target.extraReductionPeriods || 0, 3);
                    }
                }

                // Nguồn B: Cấu hình GV đã lưu trong tab Thừa giờ toàn trường (schoolOvertimeConfig.teachers)
                const otTeachers = st.schoolOvertimeConfig && st.schoolOvertimeConfig.teachers && typeof st.schoolOvertimeConfig.teachers === 'object'
                    ? st.schoolOvertimeConfig.teachers
                    : {};
                for (const [kNorm, cfg] of Object.entries(otTeachers)) {
                    if (!cfg || typeof cfg !== 'object') continue;
                    const target = matchTeacherByName(cfg.name || '', kNorm);
                    if (!target) continue;
                    const noteRole = classifyRoleStr(cfg.note || '');
                    if (noteRole) {
                        applyRole(target, noteRole);
                    } else if (cfg.manualQuota) {
                        const q = Number(cfg.quota);
                        if (q === 2) applyRole(target, 'principal');
                        else if (q === 4) applyRole(target, 'vice_principal');
                    }
                    // Nếu note có Tổng phụ trách Đội hoặc có khai báo tiết kiêm nhiệm (kn)
                    const noteNorm = normVnStr(cfg.note || '');
                    const knVal = Math.round(Number(cfg.kn) || 0);
                    if (knVal > 0 && !target.schoolRole) {
                        // Chỉ lấy làm extraReductionPeriods nếu chưa tính vào TT/TP
                        target.extraReductionPeriods = Math.max(target.extraReductionPeriods || 0, Math.min(knVal, 10));
                    } else if (/tong\s*phu\s*trach|tpt\s*doi/.test(noteNorm)) {
                        target.extraReductionPeriods = Math.max(target.extraReductionPeriods || 0, 3);
                    }
                }

                // Nguồn C: Cache Dạy thay (dayThayMeta.teachers -> isPrincipal & toNames tổ chuyên môn)
                const dtTeachers = st.dayThayMeta && Array.isArray(st.dayThayMeta.teachers)
                    ? st.dayThayMeta.teachers
                    : [];
                for (const dt of dtTeachers) {
                    if (!dt) continue;
                    const target = teacherMap.get(String(dt.id || '')) || matchTeacherByName(dt.name || '', '');
                    if (!target) continue;
                    const deptFromDt = (Array.isArray(dt.toNames) && dt.toNames.length > 0 ? dt.toNames[0] : (dt.toName || ''));
                    if (deptFromDt && !target.department) target.department = String(deptFromDt).trim();
                    if (dt.isPrincipal) applyRole(target, 'principal');
                }

                // Nguồn D: Cấu hình Xuất LBG (lbgConfig -> tenBGH, chucVuBGH, tenTCM, chucVuTCM)
                const lbgCfg = st.lbgConfig && typeof st.lbgConfig === 'object' ? st.lbgConfig : null;
                if (lbgCfg) {
                    if (lbgCfg.tenBGH) {
                        const tBgh = matchTeacherByName(lbgCfg.tenBGH, '');
                        const rBgh = classifyRoleStr(lbgCfg.chucVuBGH || 'Phó Hiệu trưởng') || 'vice_principal';
                        if (tBgh) applyRole(tBgh, rBgh);
                    }
                    if (lbgCfg.tenTCM) {
                        const tTcm = matchTeacherByName(lbgCfg.tenTCM, '');
                        const rTcm = classifyRoleStr(lbgCfg.chucVuTCM || 'Tổ trưởng') || 'dept_head';
                        if (tTcm) applyRole(tTcm, rTcm);
                    }
                }

                // Nguồn D2: Hồ sơ nhân sự chi tiết (getHoSoGV + getDMMonPhu + listToBoMonByTruong)
                // Bổ sung môn dạy chính, môn kiêm dạy (mon_phu / nang_khieu), tổ chuyên môn, TPT & số tiết kiêm nhiệm
                try {
                    const staffRes = await fetchSchoolStaffHoSoFromVnEdu({ force: false });
                    if (staffRes && staffRes.ok && Array.isArray(staffRes.staff)) {
                        for (const s of staffRes.staff) {
                            if (!s || !s.fullName) continue;
                            const target = teacherMap.get(String(s.gvId || ''))
                                || teacherMap.get(String(s.userId || ''))
                                || matchTeacherByName(s.fullName, s.normName);
                            if (!target) continue;
                            if (s.departmentName && !target.department) {
                                target.department = s.departmentName;
                            }
                            if (s.roleCode) {
                                const mapped = roleCodeToApp2[s.roleCode] || '';
                                if (mapped) applyRole(target, mapped, s.departmentName || '');
                            }
                            if (s.isTpt || s.roleCode === 'TPT') {
                                applyRole(target, 'tpt', s.departmentName || '');
                            }
                            if (s.actualDutyPeriods > 0 && !target.schoolRole) {
                                target.extraReductionPeriods = Math.max(target.extraReductionPeriods || 0, Math.min(Math.round(s.actualDutyPeriods), 10));
                            }
                            if (s.mainSubject && !target.mainSubject) {
                                target.mainSubject = s.mainSubject;
                            }
                            if (Array.isArray(s.crossSubjects) && s.crossSubjects.length > 0) {
                                const curCross = Array.isArray(target.crossSubjects) ? target.crossSubjects : [];
                                const merged = Array.from(new Set([...curCross, ...s.crossSubjects]));
                                target.crossSubjects = merged;
                            }
                        }
                    }
                } catch (_) {}

                // Nguồn E: Đồng nhất ID GVCN trên danh sách lớp với ID giáo viên trong teacherMap (tránh lệch chu_nhiem_id vs user_id)
                for (const c of classes) {
                    if (c.homeroomTeacherId && teacherMap.has(c.homeroomTeacherId)) {
                        if (!c.homeroomTeacherName) {
                            c.homeroomTeacherName = teacherMap.get(c.homeroomTeacherId).name;
                        }
                        continue;
                    }
                    if (c.homeroomTeacherName) {
                        const matched = matchTeacherByName(c.homeroomTeacherName, '');
                        if (matched) {
                            c.homeroomTeacherId = matched.id;
                            c.homeroomTeacherName = matched.name;
                        }
                    }
                }
            } catch (_) {}

            const teachers = Array.from(teacherMap.values());

            // 3. Danh sách môn học (nếu lấy được)
            const subjectSet = new Set();
            const monArr = await safeFetchArr({ call: 'edu.mon_hoc.getList', nam_hoc: year, cap_hoc: capHoc, page: '1', start: '0', limit: '200' });
            for (const m of monArr) {
                const sName = String(m.ten || m.ten_mon || m.ten_mon_hoc || m.name || '').trim();
                if (sName) subjectSet.add(sName);
            }

            // 4. Phân công chuyên môn (PCCM) từ API vnEdu (nếu tài khoản có quyền)
            const assignments = [];
            let pcArr = await safeFetchArr({ call: 'edu.phan_cong_giang_day.getList', nam_hoc: year, page: '1', start: '0', limit: '2000' });
            if (pcArr.length === 0) {
                pcArr = await safeFetchArr({ call: 'edu.pcgd.getList', nam_hoc: year, page: '1', start: '0', limit: '2000' });
            }
            if (pcArr.length > 0) {
                const classById = new Map(classes.map(c => [c.id, c]));
                const teacherById = new Map(teachers.map(t => [t.id, t]));
                const grouped = new Map();
                for (const row of pcArr) {
                    const tId = String(row.giao_vien_id || row.gv_id || row.teacher_id || '').trim();
                    const tName = String(row.ten_giao_vien || row.ho_ten || (teacherById.get(tId)?.name) || '').trim();
                    const sub = String(row.ten_mon || row.ten_mon_hoc || row.mon_hoc || '').trim();
                    const cId = String(row.lop_id || row.lop_hoc_id || '').trim();
                    const cls = classById.get(cId);
                    const grade = String(row.khoi || cls?.grade || '').trim();
                    const periods = parseInt(row.so_tiet || row.so_tiet_tuan || row.tiet_tuan || '0', 10) || 2;
                    if (!tName || !sub) continue;
                    subjectSet.add(sub);
                    const gKey = `${tId || tName}|${sub}|${grade}|${periods}`;
                    if (!grouped.has(gKey)) {
                        grouped.set(gKey, {
                            teacherId: tId,
                            teacherName: tName,
                            subject: sub,
                            grade,
                            classIds: [],
                            periodsPerWeek: periods
                        });
                    }
                    if (cId && !grouped.get(gKey).classIds.includes(cId)) {
                        grouped.get(gKey).classIds.push(cId);
                    }
                }
                for (const item of grouped.values()) {
                    assignments.push(item);
                }
            }

            if (classes.length === 0 && teachers.length === 0 && (!uid || !token)) {
                return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu. Hãy mở tab vnEdu và tải lại trang trước khi đồng bộ.' };
            }

            return {
                ok: true,
                classes,
                teachers,
                subjects: Array.from(subjectSet),
                assignments
            };
        } catch (err) {
            return { ok: false, error: err && err.message ? err.message : String(err) };
        }
    }


    // =========================================================================
    // TỰ TẠO PCCM TỪ LBG NHIỀU TUẦN (ĐỐI CHIẾU ĐỒNG THUẬN QUA NHIỀU TUẦN)
    // =========================================================================
    async function autoBuildPccmFromMultiWeekLbg(options = {}) {
        try {
            try {
                window.postMessage({ type: 'VNEDU_REFRESH_LOGIN_INFO' }, '*');
                await new Promise(r => setTimeout(r, 300));
            } catch (_) {}

            const st = await new Promise(resolve =>
                safeStorageGet(['loginInfo', 'schoolClassesInfo', 'lbgKhdhData', 'dayThayMeta', 'schoolWeeks'], resolve)
            );
            const info = { ...(st.loginInfo || {}), ...(latestLoginInfoFromPage || {}) };
            const uid = String(info.myUserId || info.userId || info.id || '').trim();
            const token = String(info.myToken || info.token || '').trim();
            const year = String(info.namHoc || (new Date().getMonth() >= 7 ? new Date().getFullYear() : new Date().getFullYear() - 1)).trim();
            if (!uid || !token) {
                return { ok: false, error: 'Chưa có phiên đăng nhập vnEdu. Hãy mở tab vnEdu và tải lại trang trước.' };
            }
            const origin = (window.location && window.location.origin && window.location.origin !== 'null')
                ? window.location.origin
                : 'https://vnedu.vn';

            const weekCount = Math.max(2, Math.min(8, parseInt(options.weekCount || '5', 10) || 5));
            const minConsistent = Math.max(1, Math.min(weekCount, parseInt(options.minConsistentWeeks || '2', 10) || 2));
            const scope = String(options.scope || 'recent').trim(); // 'recent' | 'hk1' | 'hk2'

            // Lấy danh sách lớp & giáo viên (dùng lại fetchTkbVnEduData)
            const baseData = await fetchTkbVnEduData();
            const classes = (Array.isArray(options.classes) && options.classes.length > 0)
                ? options.classes
                : (baseData.classes || []);
            const teachers = (Array.isArray(options.teachers) && options.teachers.length > 0)
                ? options.teachers
                : (baseData.teachers || []);

            if (teachers.length === 0) {
                return { ok: false, error: 'Không tìm thấy danh sách giáo viên trên vnEdu để quét LBG.' };
            }

            const firstKhoi = parseInt(String(classes[0]?.grade || '6'), 10) || 6;
            let capHoc = firstKhoi >= 10 ? '3' : (firstKhoi <= 5 ? '1' : '2');
            try {
                const qsCap = new URLSearchParams({
                    call: 'edu.lich_bao_giang.getCapHoc2',
                    namHoc: year,
                    _dc: String(Date.now()),
                    my_user_id: uid,
                    app_nam_hoc: year,
                    my_token: token
                }).toString();
                const rc = await fetch(`${origin}/v5/?${qsCap}`, { credentials: 'include' });
                if (rc.ok) {
                    const dc = JSON.parse((await rc.text()).trim());
                    const arrC = Array.isArray(dc) ? dc : (dc?.data || findFirstObjectArray(dc) || []);
                    if (arrC.length > 0) {
                        const cid = String(arrC[0]?.id ?? arrC[0]?.cap_hoc ?? arrC[0]?.value ?? '').trim();
                        if (/^[1-4]$/.test(cid)) capHoc = cid;
                    }
                }
            } catch (_) {}

            // Xác định danh sách tuần học & chọn các tuần đại diện
            let schoolWeeks = [];
            try {
                schoolWeeks = await fetchSchoolWeeksFromVnEdu(info, false);
            } catch (_) {}
            let currentWeek = 10;
            try {
                currentWeek = await fetchCurrentWeekFromVnEdu(origin, token, year, schoolWeeks, st.lbgKhdhData?.lessons || []);
            } catch (_) {}
            if (!currentWeek || currentWeek < 2) currentWeek = 10;

            const allWeekNums = (Array.isArray(schoolWeeks) && schoolWeeks.length > 0)
                ? schoolWeeks.map(w => parseInt(String(w.tuan || w.week || w.id || '0'), 10)).filter(n => n >= 1 && n <= 37)
                : Array.from({ length: 35 }, (_, idx) => idx + 1);
            const uniqueWeeks = Array.from(new Set(allWeekNums)).sort((a, b) => a - b);

            let candidateWeeks = [];
            if (scope === 'hk1') {
                // Ưu tiên các tuần ổn định HK1 (tránh tuần 1 & tuần thi 18)
                const hk1 = uniqueWeeks.filter(w => w >= 2 && w <= 17 && w <= Math.max(currentWeek, 6));
                const pool = hk1.length >= 2 ? hk1 : uniqueWeeks.filter(w => w >= 1 && w <= 18);
                candidateWeeks = pool.slice(-weekCount);
            } else if (scope === 'hk2') {
                const hk2 = uniqueWeeks.filter(w => w >= 20 && w <= 34 && w <= Math.max(currentWeek, 24));
                const pool = hk2.length >= 2 ? hk2 : uniqueWeeks.filter(w => w >= 19 && w <= 35);
                candidateWeeks = pool.slice(-weekCount);
            } else {
                // Các tuần gần nhất tính tới tuần hiện tại (lùi lại weekCount tuần)
                const upto = uniqueWeeks.filter(w => w <= currentWeek);
                candidateWeeks = (upto.length >= 2 ? upto : uniqueWeeks).slice(-weekCount);
            }
            if (candidateWeeks.length === 0) candidateWeeks = [2, 3, 4, 5, 6].slice(0, weekCount);

            // Map lớp theo tên chuẩn hóa -> class object
            const classByNorm = new Map();
            const classesByGrade = new Map();
            for (const c of classes) {
                const cName = String(c.name || c.tenLop || '').trim();
                const cId = String(c.id || cName).trim();
                const cGrade = String(c.grade || '').trim();
                if (!cName) continue;
                const norm = cName.toUpperCase().replace(/\s+/g, '');
                classByNorm.set(norm, { id: cId, name: cName, grade: cGrade });
                if (cGrade) {
                    if (!classesByGrade.has(cGrade)) classesByGrade.set(cGrade, new Set());
                    classesByGrade.get(cGrade).add(cId);
                }
            }

            // Chuẩn hóa môn + tách phân môn tích hợp
            const normalizeSubjectAndSub = (rawMon) => {
                const m = String(rawMon || '').replace(/\s+/g, ' ').trim();
                if (!m) return null;
                const low = m.toLowerCase();
                if (low.includes('chào cờ') || low.includes('dưới cờ') || low === 'shl' || low.includes('sinh hoạt lớp') || low.includes('sinh hoạt tập thể')) {
                    return null; // Tiết cố định GVCN
                }
                if (low === 'vật lí' || low === 'vật lý' || low.includes('khtn (lí)') || low.includes('khtn - lí') || low.includes('khtn(lí)') || low.includes('khtn-lí') || low.includes('khtn (vật')) {
                    return { subject: 'Khoa học tự nhiên', subSubject: 'Vật lí' };
                }
                if (low === 'hóa học' || low === 'hoá học' || low.includes('khtn (hóa)') || low.includes('khtn - hóa') || low.includes('khtn(hóa)') || low.includes('khtn (hoá)')) {
                    return { subject: 'Khoa học tự nhiên', subSubject: 'Hóa học' };
                }
                if (low === 'sinh học' || low.includes('khtn (sinh)') || low.includes('khtn - sinh') || low.includes('khtn(sinh)')) {
                    return { subject: 'Khoa học tự nhiên', subSubject: 'Sinh học' };
                }
                if (low === 'lịch sử' || low.includes('ls&đl (sử)') || low.includes('sử - địa (sử)')) {
                    return { subject: 'Lịch sử và Địa lí', subSubject: 'Lịch sử' };
                }
                if (low === 'địa lí' || low === 'địa lý' || low.includes('ls&đl (địa)') || low.includes('sử - địa (địa)')) {
                    return { subject: 'Lịch sử và Địa lí', subSubject: 'Địa lí' };
                }
                if (low === 'âm nhạc' || low.includes('nghệ thuật (âm nhạc)')) {
                    return { subject: 'Nghệ thuật', subSubject: 'Âm nhạc' };
                }
                if (low === 'mĩ thuật' || low === 'mỹ thuật' || low.includes('nghệ thuật (mĩ thuật)') || low.includes('nghệ thuật (mỹ thuật)')) {
                    return { subject: 'Nghệ thuật', subSubject: 'Mĩ thuật' };
                }
                if (low.includes('toán')) return { subject: 'Toán', subSubject: '' };
                if (low.includes('ngữ văn') || low === 'văn') return { subject: 'Ngữ văn', subSubject: '' };
                if (low.includes('tiếng anh') || low === 'anh' || low.includes('ngoại ngữ')) return { subject: 'Tiếng Anh', subSubject: '' };
                if (low.includes('khoa học tự nhiên') || low === 'khtn') return { subject: 'Khoa học tự nhiên', subSubject: '' };
                if ((low.includes('lịch sử') && low.includes('địa')) || low === 'ls&đl' || low === 'ls-đl') return { subject: 'Lịch sử và Địa lí', subSubject: '' };
                if (low === 'gdcd' || low.includes('giáo dục công dân')) return { subject: 'GDCD', subSubject: '' };
                if (low.includes('tin học') || low === 'tin') return { subject: 'Tin học', subSubject: '' };
                if (low.includes('công nghệ')) return { subject: 'Công nghệ', subSubject: '' };
                if (low.includes('thể dục') || low.includes('giáo dục thể chất') || low === 'gdtc') return { subject: 'Giáo dục thể chất', subSubject: '' };
                if (low.includes('địa phương') || low === 'gdđp') return { subject: 'Nội dung GD địa phương', subSubject: '' };
                if (low.includes('trải nghiệm') || low.startsWith('hđtn')) return { subject: 'Hoạt động trải nghiệm', subSubject: 'Chủ đề' };
                return { subject: m, subSubject: '' };
            };

            // Thăm dò 1 GV ở tuần đầu để chọn HTML hay Excel nhanh nhất
            let preferExcel = false;
            try {
                const probe = await fetchTeacherWeekLbgSmart(origin, token, uid, year, capHoc, teachers[0], candidateWeeks[candidateWeeks.length - 1], schoolWeeks, false);
                if (probe && probe.source === 'excel') preferExcel = true;
            } catch (_) {}

            // Tạo danh sách task (teacher, week) và chạy song song với worker pool 15 luồng
            const tasks = [];
            for (const gv of teachers) {
                for (const w of candidateWeeks) {
                    tasks.push({ gv, w });
                }
            }

            // statsMap: key = `${gvId}|${subject}|${subSubject}|${classId}` -> { gv, subject, subSubject, cls, weekCounts: Map<week, count>, weekDoubles: Map<week, pairs>, morning: 0, afternoon: 0 }
            const statsMap = new Map();
            const activeWeeksFound = new Set();
            const activeTeachersFound = new Set();

            await runWithConcurrency(tasks, 15, async ({ gv, w }) => {
                let parsed = null;
                try {
                    parsed = await fetchTeacherWeekLbgSmart(origin, token, uid, year, capHoc, gv, w, schoolWeeks, preferExcel);
                } catch (_) {}
                if (!parsed || !Array.isArray(parsed.lessons) || parsed.lessons.length === 0) return;

                activeWeeksFound.add(w);
                activeTeachersFound.add(String(gv.id));

                // Gom tiết trong tuần w của GV này theo (subject, subSubject, classId)
                const weekBuckets = new Map();
                for (const les of parsed.lessons) {
                    const tenBaiLow = String(les.tenBai || '').toLowerCase();
                    if (tenBaiLow.includes('nghỉ lễ') || tenBaiLow.includes('nghỉ tết') || tenBaiLow.includes('dạy thay')) continue;

                    const normSub = normalizeSubjectAndSub(les.mon);
                    if (!normSub) continue;

                    const lopRaw = String(les.lop || '').trim();
                    if (!lopRaw) continue;
                    const lopNorm = lopRaw.toUpperCase().replace(/\s+/g, '');
                    let clsObj = classByNorm.get(lopNorm);
                    if (!clsObj) {
                        const mg = lopRaw.match(/\d+/);
                        clsObj = { id: lopNorm, name: lopRaw, grade: mg ? mg[0] : '' };
                    }

                    const k = `${gv.id}|${normSub.subject}|${normSub.subSubject}|${clsObj.id}`;
                    if (!weekBuckets.has(k)) {
                        weekBuckets.set(k, {
                            gv,
                            subject: normSub.subject,
                            subSubject: normSub.subSubject,
                            cls: clsObj,
                            slots: [],
                            morning: 0,
                            afternoon: 0
                        });
                    }
                    const b = weekBuckets.get(k);
                    b.slots.push({ thu: les.thuNum || 2, buoi: les.buoiKey || 'sang', tiet: les.tiet || 1 });
                    if (les.buoiKey === 'chieu') b.afternoon++;
                    else b.morning++;
                }

                for (const [k, b] of weekBuckets.entries()) {
                    if (!statsMap.has(k)) {
                        statsMap.set(k, {
                            gv: b.gv,
                            subject: b.subject,
                            subSubject: b.subSubject,
                            cls: b.cls,
                            weekCounts: new Map(),
                            weekDoubles: new Map(),
                            morning: 0,
                            afternoon: 0
                        });
                    }
                    const stItem = statsMap.get(k);
                    stItem.weekCounts.set(w, b.slots.length);
                    stItem.morning += b.morning;
                    stItem.afternoon += b.afternoon;

                    // Đếm số cặp tiết liền nhau (tiết đôi) trong cùng ngày & cùng buổi
                    const byDaySess = new Map();
                    for (const sl of b.slots) {
                        const dsk = `${sl.thu}_${sl.buoi}`;
                        if (!byDaySess.has(dsk)) byDaySess.set(dsk, []);
                        byDaySess.get(dsk).push(sl.tiet);
                    }
                    let dPairs = 0;
                    for (const arrT of byDaySess.values()) {
                        const sortedT = Array.from(new Set(arrT)).sort((a, b2) => a - b2);
                        let i2 = 0;
                        while (i2 + 1 < sortedT.length) {
                            if (sortedT[i2 + 1] === sortedT[i2] + 1) {
                                dPairs++;
                                i2 += 2;
                            } else {
                                i2++;
                            }
                        }
                    }
                    stItem.weekDoubles.set(w, dPairs);
                }
            });

            if (statsMap.size === 0) {
                return {
                    ok: false,
                    error: `Không đọc được dữ liệu LBG nào ở các tuần ${candidateWeeks.join(', ')}. Hãy kiểm tra các GV đã nộp LBG trên vnEdu chưa.`
                };
            }

            // Nếu thực tế chỉ có 1 tuần có dữ liệu thì nới minConsistent xuống 1
            const effectiveMinWeeks = activeWeeksFound.size < minConsistent ? 1 : minConsistent;

            // Tính đồng thuận (mode) số tiết/tuần và số cặp tiết đôi qua nhiều tuần
            const confirmedPerClass = [];
            let droppedLowConfidence = 0;
            for (const item of statsMap.values()) {
                const counts = Array.from(item.weekCounts.values());
                if (counts.length < effectiveMinWeeks) {
                    droppedLowConfidence++;
                    continue;
                }
                // Tìm số tiết xuất hiện ở nhiều tuần nhất (mode); nếu hòa ưu tiên số tiết cao hơn (do tuần nghỉ lễ làm giảm tiết)
                const freq = new Map();
                for (const c of counts) freq.set(c, (freq.get(c) || 0) + 1);
                let bestCount = counts[0];
                let bestFreq = 0;
                for (const [cnt, f] of freq.entries()) {
                    if (f > bestFreq || (f === bestFreq && cnt > bestCount)) {
                        bestFreq = f;
                        bestCount = cnt;
                    }
                }
                // Đảm bảo có ít nhất effectiveMinWeeks tuần trùng khớp (hoặc nếu chỉ có 2 tuần khác nhau nhẹ thì vẫn lấy mode khi counts.length >= effectiveMinWeeks)
                if (bestFreq < effectiveMinWeeks && activeWeeksFound.size >= effectiveMinWeeks + 1) {
                    // Kiểm tra xem phần lớn tuần có >= 1 tiết không (chấp nhận nếu xuất hiện >= effectiveMinWeeks + 1 tuần)
                    if (counts.length < effectiveMinWeeks + 1) {
                        droppedLowConfidence++;
                        continue;
                    }
                }

                // Tính số cặp tiết đôi đồng thuận
                const dCounts = Array.from(item.weekDoubles.values());
                const dPositiveWeeks = dCounts.filter(x => x > 0).length;
                let doublePeriodCount = 0;
                if (dPositiveWeeks >= effectiveMinWeeks) {
                    const dfreq = new Map();
                    for (const dc of dCounts.filter(x => x > 0)) dfreq.set(dc, (dfreq.get(dc) || 0) + 1);
                    let bestD = 0, bestDF = 0;
                    for (const [dc, f] of dfreq.entries()) {
                        if (f > bestDF || (f === bestDF && dc > bestD)) {
                            bestDF = f;
                            bestD = dc;
                        }
                    }
                    doublePeriodCount = Math.min(bestD, Math.floor(bestCount / 2));
                }

                let preferredSession = 'any';
                if (item.morning > 0 && item.afternoon === 0 && counts.length >= 2) preferredSession = 'morning';
                else if (item.afternoon > 0 && item.morning === 0 && counts.length >= 2) preferredSession = 'afternoon';

                confirmedPerClass.push({
                    teacherId: String(item.gv.id),
                    teacherName: String(item.gv.name),
                    subject: item.subject,
                    subSubject: item.subSubject,
                    grade: item.cls.grade || '',
                    classId: item.cls.id,
                    periodsPerWeek: Math.max(1, Math.min(10, bestCount)),
                    doublePeriodCount,
                    preferredSession,
                    consistentWeeks: bestFreq,
                    appearedWeeks: counts.length
                });
            }

            // Gom các lớp cùng (teacher, subject, subSubject, grade, periodsPerWeek, doublePeriodCount) thành 1 mục PCCM gọn gàng
            const grouped = new Map();
            for (const r of confirmedPerClass) {
                const gk = `${r.teacherId}|${r.subject}|${r.subSubject}|${r.grade}|${r.periodsPerWeek}|${r.doublePeriodCount}`;
                if (!grouped.has(gk)) {
                    grouped.set(gk, {
                        teacherId: r.teacherId,
                        teacherName: r.teacherName,
                        subject: r.subject,
                        subSubject: r.subSubject,
                        grade: r.grade,
                        classIds: [],
                        periodsPerWeek: r.periodsPerWeek,
                        doublePeriodCount: r.doublePeriodCount,
                        preferredSession: r.preferredSession
                    });
                }
                const g = grouped.get(gk);
                if (!g.classIds.includes(r.classId)) g.classIds.push(r.classId);
                if (g.preferredSession !== r.preferredSession) g.preferredSession = 'any';
            }

            // Nếu 1 mục phủ đủ 100% lớp của khối đó -> để classIds = [] (áp dụng cả khối!)
            const assignments = [];
            for (const g of grouped.values()) {
                if (g.grade && classesByGrade.has(g.grade)) {
                    const allInGrade = classesByGrade.get(g.grade);
                    if (allInGrade.size >= 2 && g.classIds.length === allInGrade.size && g.classIds.every(id => allInGrade.has(id))) {
                        g.classIds = [];
                    }
                }
                assignments.push(g);
            }

            assignments.sort((a, b) =>
                a.teacherName.localeCompare(b.teacherName, 'vi') ||
                a.subject.localeCompare(b.subject, 'vi') ||
                a.grade.localeCompare(b.grade)
            );

            return {
                ok: true,
                assignments,
                scannedTeachers: activeTeachersFound.size,
                totalTeachers: teachers.length,
                scannedWeeks: Array.from(activeWeeksFound).sort((a, b) => a - b),
                requestedWeeks: candidateWeeks,
                droppedLowConfidence
            };
        } catch (err) {
            return { ok: false, error: err && err.message ? err.message : String(err) };
        }
    }

        chrome.runtime.onMessage.addListener((request, sender, sendResponse) => {
            if (request && request.action === 'REFRESH_LOGIN_INFO') {
                hasAutoFetchedClassesThisLoad = false;
                hasAutoFetchedTcmThisLoad = false;
                hasAutoEnrichedContactThisLoad = false;
                window.postMessage({ type: 'VNEDU_REFRESH_LOGIN_INFO' }, '*');
                sendResponse({ ok: true });
                return true;
            }
            if (request && request.action === 'FETCH_KYSO_FOLDERS') {
                fetchKySoFoldersFromVnEdu(request.nodeId || '0').then(sendResponse);
                return true;
            }
            if (request && request.action === 'FETCH_DAY_THAY_INIT') {
                fetchDayThayInitFromVnEdu(request.options || {}).then(sendResponse);
                return true;
            }
            if (request && request.action === 'FETCH_SCHOOL_LEADERSHIP_ROLES') {
                fetchSchoolLeadershipRolesFromVnEdu(request.options || {}).then(sendResponse);
                return true;
            }
            if (request && request.action === 'FIND_SUBSTITUTE_TEACHERS') {
                findSubstituteTeachersFromVnEdu(request.options || {}).then(sendResponse);
                return true;
            }
            if (request && request.action === 'MOBILE_TKB_AUTO_PCCM_FROM_LBG') {
                autoBuildPccmFromMultiWeekLbg(request.options || {}).then(sendResponse);
                return true;
            }
            if (request && request.action === 'MOBILE_TKB_FETCH_VNEDU_DATA') {
                fetchTkbVnEduData().then(sendResponse);
                return true;
            }
            if (request && request.action === 'MOBILE_FETCH_STAFF_PROFILES') {
                fetchSchoolStaffHoSoFromVnEdu(request.options || {}).then(sendResponse);
                return true;
            }
            if (request && request.action === 'MOBILE_SAVE_SALARY_OVERRIDES') {
                const overrides = (request.options && typeof request.options === 'object') ? request.options : {};
                try {
                    chrome.storage.local.set({ salaryAllowanceOverrides: overrides }, () => {
                        void chrome.runtime.lastError;
                        sendResponse({ ok: true });
                    });
                } catch (e) {
                    sendResponse({ ok: false, error: String(e) });
                }
                return true;
            }
            if (request && request.action === 'CHECK_LBG_APPROVAL_STATUS') {
                checkLbgApprovalStatusFromVnEdu(request.options || {}).then(sendResponse);
                return true;
            }
            if (request && request.action === 'OPEN_KYSO_FOLDER_FILES') {
                openKySoFolderFilesFromVnEdu(request.options || {}).then(sendResponse);
                return true;
            }
            if (request && request.action === 'LIST_KYSO_FOLDER_FILES') {
                openKySoFolderFilesFromVnEdu({ ...(request.options || {}), mode: 'list' }).then(sendResponse);
                return true;
            }
            if (request && request.action === 'DELETE_KYSO_FOLDER_FILE') {
                openKySoFolderFilesFromVnEdu({ ...(request.options || {}), mode: 'delete' }).then(sendResponse);
                return true;
            }
            if (request && request.action === 'SIGN_KYSO_FOLDER_FILE') {
                openKySoFolderFilesFromVnEdu({ ...(request.options || {}), mode: 'sign' }).then(sendResponse);
                return true;
            }
            if (request && request.action === 'PREVIEW_KYSO_FOLDER_FILE') {
                openKySoFolderFilesFromVnEdu({ ...(request.options || {}), mode: 'preview' }).then(sendResponse);
                return true;
            }
            if (request && request.action === 'OPEN_KE_HOACH_THANG') {
                (async () => {
                    const fireClick = (el) => {
                        if (!el) return;
                        ['mousedown', 'mouseup', 'click'].forEach(t =>
                            el.dispatchEvent(new MouseEvent(t, { bubbles: true, cancelable: true }))
                        );
                    };
                    const hasKhtLoaded = () => Array.from(document.querySelectorAll('tr')).some(row => {
                        const txt = (row.innerText || '').trim();
                        return (txt.includes('Số học sinh đi muộn') || txt.includes('Xếp loại cả lớp'))
                            && row.querySelectorAll('input, [contenteditable="true"]').length >= 5;
                    });
                    const findKht = () => Array.from(document.querySelectorAll('.x-tree-node-text, .x-grid-cell-inner, span, div, td, a'))
                        .find(el => {
                            if (!el.offsetParent) return false;
                            const txt = (el.textContent || '').replace(/\s+/g, ' ').trim();
                            return /kế\s*hoạch\s*tháng/i.test(txt) && txt.length < 60 && el.children.length <= 2;
                        });
                    const openScnIcon = () => {
                        const icon = Array.from(document.querySelectorAll('.ux-desktop-shortcut, [class*="shortcut"], img, div, span'))
                            .find(el => {
                                const txt = (el.textContent || el.title || el.alt || '').trim();
                                return /sổ\s*chủ\s*nhiệm/i.test(txt) && txt.length < 40 && el.offsetParent !== null;
                            });
                        if (icon) {
                            const target = icon.closest('.ux-desktop-shortcut, [class*="shortcut"], a') || icon;
                            fireClick(target);
                            target.dispatchEvent(new MouseEvent('dblclick', { bubbles: true, cancelable: true }));
                            return true;
                        }
                        return false;
                    };

                    if (hasKhtLoaded()) return { ok: true, alreadyOpen: true };

                    for (let attempt = 1; attempt <= 3; attempt++) {
                        if (!findKht()) {
                            openScnIcon();
                            for (let i = 0; i < 20; i++) {
                                if (hasKhtLoaded() || findKht()) break;
                                await new Promise(r => setTimeout(r, 250));
                            }
                        }
                        if (hasKhtLoaded()) return { ok: true };
                        await new Promise(r => setTimeout(r, 350));
                        const khtEl = findKht();
                        if (khtEl) {
                            const row = khtEl.closest('tr, .x-grid-row, .x-tree-node') || khtEl;
                            fireClick(khtEl);
                            fireClick(row);
                            row.dispatchEvent(new MouseEvent('dblclick', { bubbles: true, cancelable: true }));
                            for (let w = 0; w < 14; w++) {
                                if (hasKhtLoaded()) return { ok: true };
                                await new Promise(r => setTimeout(r, 250));
                            }
                        }
                    }
                    return { ok: false, error: 'Đã thử 3 lần nhưng Kế hoạch tháng chưa tải xong (kiểm tra mạng vnEdu).' };
                })().then(sendResponse);
                return true;
            }
            if (request && request.action === 'KET_CHUYEN_LBG') {
                ketChuyenLbgToKySo(request.options || {}).then(sendResponse);
                return true;
            }
            if (request && request.action === 'FETCH_SDB_SIGNED') {
                fetchSignedSdbFromVnEdu(request.options || {}).then(sendResponse);
                return true;
            }
            if (request && request.action === 'OPEN_OVERTIME_MODAL') {
                openFullPageOvertimeModal(request.payload || {});
                sendResponse({ ok: true });
                return true;
            }
            if (request && request.action === 'STOP_FETCH_SDB') {
                if (sdbAbortController) sdbAbortController.abort();
                if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                    safeStorageSet({ sdbSignedProgress: null });
                }
                sendResponse({ ok: true });
                return true;
            }
            if (request && request.action === 'TRIGGER_SILENT_AUTO_SIGN') {
                (async () => {
                    const res = await checkAndRunSilentAutoSign({
                        forceAfterLesson: request.forceAfterLesson === true,
                        refreshStats: request.refreshStats === true
                    }).catch(() => ({ ok: false, signed: 0 }));
                    sendResponse(res || { ok: true, signed: 0 });
                })();
                return true;
            }
            if (request && request.action === 'REFRESH_UNSIGNED_ALERTS') {
                (async () => {
                    const res = await fetchUnsignedAlertsForRecentWeeks();
                    sendResponse(res);
                })();
                return true;
            }
            if (request && request.action === 'TOGGLE_API_SIGN_MODAL') {
                const modal = document.getElementById('vnedu-dnt-apisign-modal');
                if (modal) {
                    const isHidden = modal.style.display === 'none';
                    modal.style.display = isHidden ? 'flex' : 'none';
                    sendResponse({ ok: true, found: true, visible: isHidden });
                } else {
                    sendResponse({ ok: false, found: false, error: 'Chưa có bảng tiến độ Ký API — hãy bấm ⚡ Ký API trước.' });
                }
                return true;
            }
            if (request && request.action === 'RUN_API_STATS') {
                (async () => {
                    const isSilent = request.silent === true || request.autoOpenModal === false;
                    const result = await runApiStatsSdb({
                        weekFilter: request.weekFilter || 'CURRENT',
                        manualOpen: !isSilent,
                        autoOpenModal: !isSilent,
                        silent: isSilent
                    });
                    sendResponse(result);
                })();
                return true;
            }
            if (request && request.action === 'RUN_API_SIGN') {
                if (isRunningApiSign) {
                    sendResponse({ ok: false, error: 'Đang chạy Ký SĐB bằng API...' });
                    return true;
                }
                sendResponse({ ok: true, started: true });
                runApiSignSdb({ weekFilter: request.weekFilter || 'CURRENT' }).catch(() => {});
                return true;
            }
            if (request && request.action === 'SYNC_UPGA_FROM_LBG') {
                (async () => {
                    const result = await fetchLbgAssignmentsFromVnEdu(latestLoginInfoFromPage, request.hocKy || 'ALL', true);
                    sendResponse(result);
                })();
                return true;
            }
            if (request && request.action === 'FETCH_BOARDING_MAU3') {
                (async () => {
                    let info = latestLoginInfoFromPage;
                    if (!info || !info.myToken) {
                        const stored = await new Promise(resolve => safeStorageGet(['loginInfo'], resolve));
                        info = stored.loginInfo;
                    }
                    const result = await fetchBoardingFromMau3(info?.myToken, info?.namHoc);
                    sendResponse(result);
                })();
                return true;
            }
            if (request && request.action === 'REFRESH_STUDENTS') {
                (async () => {
                    let info = latestLoginInfoFromPage;
                    if (!info || !info.myToken) {
                        const stored = await new Promise(resolve => safeStorageGet(['loginInfo'], resolve));
                        info = stored.loginInfo;
                    }
                    const result = await fetchStudentsFromVnEdu(info?.myToken, info?.namHoc, true, info?.myUserId);
                    sendResponse(result);
                })();
                return true;
            }
        });
    }

    function getNormalizedOpacity(val) {
        const num = Number(val);
        if (isNaN(num)) return 0.92;
        return Math.min(100, Math.max(20, num)) / 100;
    }

    function clampSize(w, h) {
        const maxW = Math.max(MIN_WIDTH, Math.min(960, window.innerWidth - 16));
        const maxH = Math.max(MIN_HEIGHT, window.innerHeight - 24);
        return {
            width: Math.round(Math.min(maxW, Math.max(MIN_WIDTH, Number(w) || DEFAULT_WIDTH))),
            height: Math.round(Math.min(maxH, Math.max(MIN_HEIGHT, Number(h) || DEFAULT_HEIGHT)))
        };
    }

    function detectActiveVnEduModule() {
        const candidates = document.querySelectorAll('.x-window-header-text, .x-panel-header-text, .x-tab-inner, .x-title-text, span, div');
        for (let i = 0; i < candidates.length; i++) {
            const el = candidates[i];
            if (el.offsetParent === null) continue;
            const text = el.textContent ? el.textContent.trim() : '';
            if (
                text === 'Quản lý sổ đầu bài' ||
                text === 'Chi tiết sổ đầu bài' ||
                text === 'Thống kê sổ đầu bài' ||
                (el.classList.contains('x-window-header-text') && text.toLowerCase().includes('sổ đầu bài'))
            ) {
                return 'autosign';
            }
            if (text === 'Xuất lịch báo giảng') {
                return 'lbg';
            }
            if (text.includes('Quản lý kế hoạch bài dạy: Danh sách giáo án của tôi')) {
                return 'upga';
            }
            if (text.includes('Số học sinh đi muộn') || text.includes('Xếp loại cả lớp')) {
                return 'soket';
            }
        }
        return null;
    }

    function createPanel(startAsBubble = true) {
        let existing = document.getElementById('vnedu-floating-panel-container');
        if (existing) {
            existing.style.display = 'block';
            if (typeof window.__vneduSetBubbleMode === 'function') {
                window.__vneduSetBubbleMode(startAsBubble);
            }
            return existing;
        }

        let panelSize = clampSize(DEFAULT_WIDTH, DEFAULT_HEIGHT);
        let savedPanelPos = null;

        const container = document.createElement('div');
        container.id = 'vnedu-floating-panel-container';

        container.style.cssText = `
            position: fixed;
            top: 18px;
            right: 18px;
            z-index: 999999;
            width: ${panelSize.width}px;
            height: ${panelSize.height}px;
            box-shadow: 0 14px 34px rgba(15, 23, 42, 0.30);
            border-radius: 14px;
            overflow: hidden;
            border: 1px solid rgba(148, 163, 184, 0.55);
            background: rgba(248, 250, 252, 0.98);
            backdrop-filter: blur(10px);
            opacity: 0.92;
            transition: opacity 0.2s ease, border-radius 0.25s ease;
            user-select: none;
        `;

        const dragBar = document.createElement('div');
        dragBar.title = 'Giữ và kéo để di chuyển bảng • Nháy đúp để thu gọn';
        dragBar.addEventListener('dblclick', (e) => {
            e.preventDefault();
            e.stopPropagation();
            if (typeof setBubbleMode === 'function') setBubbleMode(true);
        });
        dragBar.style.cssText = `
            position: absolute;
            top: 0;
            left: 0;
            right: 68px;
            height: 42px;
            z-index: 1000000;
            cursor: grab;
            touch-action: none;
            background: transparent;
        `;

        const iframe = document.createElement('iframe');
        iframe.src = chrome.runtime.getURL('panel.html');
        iframe.allow = 'clipboard-write; clipboard-read';
        iframe.style.cssText = `
            width: 100%;
            height: 100%;
            border: none;
            background: transparent;
            display: block;
        `;

        // Resize handles: 4 cạnh + 4 góc chéo (n, s, e, w, ne, nw, se, sw)
        const createHandle = (mode, css, title, innerHTML = '') => {
            const el = document.createElement('div');
            el.dataset.resizeMode = mode;
            el.title = title;
            el.style.cssText = css;
            if (innerHTML) el.innerHTML = innerHTML;
            return el;
        };

        const gripSE = `<svg width="11" height="11" viewBox="0 0 11 11" style="pointer-events:none;opacity:0.55;"><path d="M9.5 1.5L1.5 9.5M9.5 5.2L5.2 9.5M9.5 8.6L8.6 9.5" stroke="#475569" stroke-width="1.4" stroke-linecap="round"/></svg>`;
        const gripSW = `<svg width="11" height="11" viewBox="0 0 11 11" style="pointer-events:none;opacity:0.55;"><path d="M1.5 1.5L9.5 9.5M1.5 5.2L5.8 9.5M1.5 8.6L2.4 9.5" stroke="#475569" stroke-width="1.4" stroke-linecap="round"/></svg>`;

        const resizeTop = createHandle('n',
            'position:absolute;top:0;left:12px;right:70px;height:5px;z-index:1000002;cursor:ns-resize;touch-action:none;',
            'Kéo cạnh trên để chỉnh chiều cao');
        const resizeBottom = createHandle('s',
            'position:absolute;left:18px;right:18px;bottom:0;height:6px;z-index:1000002;cursor:ns-resize;touch-action:none;',
            'Kéo cạnh dưới để chỉnh chiều cao');
        const resizeRight = createHandle('e',
            'position:absolute;top:14px;right:0;bottom:18px;width:6px;z-index:1000002;cursor:ew-resize;touch-action:none;',
            'Kéo cạnh phải để chỉnh chiều rộng');
        const resizeLeft = createHandle('w',
            'position:absolute;top:14px;left:0;bottom:18px;width:6px;z-index:1000002;cursor:ew-resize;touch-action:none;',
            'Kéo cạnh trái để chỉnh chiều rộng');

        const resizeNW = createHandle('nw',
            'position:absolute;top:0;left:0;width:12px;height:12px;z-index:1000003;cursor:nwse-resize;touch-action:none;',
            'Kéo góc trên trái để chỉnh kích cỡ');
        const resizeNE = createHandle('ne',
            'position:absolute;top:0;right:0;width:10px;height:10px;z-index:1000003;cursor:nesw-resize;touch-action:none;',
            'Kéo góc trên phải để chỉnh kích cỡ');
        const resizeSW = createHandle('sw',
            'position:absolute;left:0;bottom:0;width:18px;height:18px;z-index:1000003;cursor:nesw-resize;touch-action:none;display:flex;align-items:flex-end;justify-content:flex-start;padding:2px;',
            'Kéo góc chéo dưới trái để chỉnh kích cỡ • Nhấp đúp để đặt lại mặc định', gripSW);
        const resizeSE = createHandle('se',
            'position:absolute;right:0;bottom:0;width:18px;height:18px;z-index:1000003;cursor:nwse-resize;touch-action:none;display:flex;align-items:flex-end;justify-content:flex-end;padding:2px;',
            'Kéo góc chéo dưới phải để chỉnh kích cỡ • Nhấp đúp để đặt lại mặc định', gripSE);

        const resizeHandles = [resizeTop, resizeBottom, resizeLeft, resizeRight, resizeNW, resizeNE, resizeSW, resizeSE];

        const bubbleView = document.createElement('div');
        bubbleView.id = 'vnedu-floating-bubble';
        bubbleView.title = 'Chạm để mở bảng điều khiển VnEdu Tools - DNT • Giữ kéo để di chuyển';
        bubbleView.style.cssText = `
            display: none;
            width: 56px;
            height: 56px;
            border-radius: 50%;
            background: linear-gradient(135deg, #1d4ed8, #0d9488);
            color: white;
            align-items: center;
            justify-content: center;
            flex-direction: column;
            cursor: pointer;
            position: relative;
            touch-action: none;
            box-shadow: 0 6px 18px rgba(29, 78, 216, 0.45);
        `;

        const radius = 24;
        const circumference = 2 * Math.PI * radius;
        bubbleView.innerHTML = `
            <svg width="56" height="56" style="position:absolute;top:0;left:0;transform:rotate(-90deg);pointer-events:none;">
                <circle cx="28" cy="28" r="${radius}" stroke="rgba(255,255,255,0.24)" stroke-width="4" fill="none" />
                <circle id="vnedu-bubble-ring" cx="28" cy="28" r="${radius}" stroke="#facc15" stroke-width="4" fill="none"
                    stroke-dasharray="${circumference}" stroke-dashoffset="${circumference}" stroke-linecap="round"
                    style="transition: stroke-dashoffset 0.3s ease;" />
            </svg>
            <span id="vnedu-bubble-icon" style="font-size:13px;line-height:1;margin-bottom:1px;pointer-events:none;">⚡</span>
            <span id="vnedu-bubble-text" style="font-size:10.5px;font-weight:800;line-height:1;font-family:system-ui,sans-serif;pointer-events:none;">DNT</span>
        `;

        let isMinimized = false;

        const minBtn = document.createElement('button');
        minBtn.innerHTML = '−';
        minBtn.title = 'Thu gọn thành Bong bóng nổi';
        minBtn.style.cssText = `
            position: absolute;
            top: 9px;
            right: 38px;
            z-index: 1000001;
            background: rgba(255, 255, 255, 0.22);
            color: white;
            border: 1px solid rgba(255, 255, 255, 0.35);
            width: 24px;
            height: 24px;
            border-radius: 50%;
            font-size: 14px;
            font-weight: bold;
            cursor: pointer;
            display: flex;
            align-items: center;
            justify-content: center;
            line-height: 1;
        `;

        const closeBtn = document.createElement('button');
        closeBtn.innerHTML = '✕';
        closeBtn.title = 'Ẩn bảng nổi';
        closeBtn.style.cssText = `
            position: absolute;
            top: 9px;
            right: 10px;
            z-index: 1000001;
            background: rgba(239, 68, 68, 0.9);
            color: white;
            border: 1px solid rgba(255, 255, 255, 0.25);
            width: 24px;
            height: 24px;
            border-radius: 50%;
            font-size: 11px;
            font-weight: bold;
            cursor: pointer;
            display: flex;
            align-items: center;
            justify-content: center;
            line-height: 1;
        `;
        closeBtn.onclick = (e) => {
            e.stopPropagation();
            manuallyClosedWhileModuleOpen = true;
            container.style.display = 'none';
        };

        function clampPosition(left, top, width, height) {
            const maxLeft = Math.max(6, window.innerWidth - width - 6);
            const maxTop = Math.max(6, window.innerHeight - height - 6);
            return {
                left: Math.min(maxLeft, Math.max(6, left)),
                top: Math.min(maxTop, Math.max(6, top))
            };
        }

        function applyPanelDimensions(w, h, persist = false) {
            panelSize = clampSize(w, h);
            if (!isMinimized) {
                container.style.width = `${panelSize.width}px`;
                container.style.height = `${panelSize.height}px`;
            }
            if (persist && typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                safeStorageSet({ panelSize });
            }
        }

        function savePanelPosition(left, top) {
            savedPanelPos = { left: Math.round(left), top: Math.round(top) };
            if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                safeStorageSet({ panelPos: savedPanelPos });
            }
        }

        function setBubbleMode(minimize) {
            isMinimized = minimize;
            const rect = container.getBoundingClientRect();

            if (isMinimized) {
                iframe.style.display = 'none';
                dragBar.style.display = 'none';
                minBtn.style.display = 'none';
                closeBtn.style.display = 'none';
                resizeHandles.forEach(h => h.style.display = 'none');
                bubbleView.style.display = 'flex';

                container.style.width = '56px';
                container.style.height = '56px';
                container.style.borderRadius = '50%';
                container.style.background = 'transparent';
                container.style.border = 'none';
                container.style.boxShadow = 'none';

                const targetLeft = rect.width > 100 ? (rect.right - 56) : (rect.left || window.innerWidth - 76);
                const targetTop = rect.top > 0 ? rect.top : 18;
                const pos = clampPosition(targetLeft, targetTop, 56, 56);
                container.style.right = 'auto';
                container.style.left = `${pos.left}px`;
                container.style.top = `${pos.top}px`;
            } else {
                bubbleView.style.display = 'none';
                iframe.style.display = 'block';
                dragBar.style.display = 'block';
                minBtn.style.display = 'flex';
                closeBtn.style.display = 'flex';
                resizeHandles.forEach(h => h.style.display = (h === resizeSE || h === resizeSW) ? 'flex' : 'block');

                panelSize = clampSize(panelSize.width, panelSize.height);
                container.style.width = `${panelSize.width}px`;
                container.style.height = `${panelSize.height}px`;
                container.style.borderRadius = '14px';
                container.style.background = 'rgba(248, 250, 252, 0.98)';
                container.style.border = '1px solid rgba(148, 163, 184, 0.55)';
                container.style.boxShadow = '0 14px 34px rgba(15, 23, 42, 0.30)';

                let baseLeft, baseTop;
                if (savedPanelPos && typeof savedPanelPos.left === 'number' && typeof savedPanelPos.top === 'number') {
                    baseLeft = savedPanelPos.left;
                    baseTop = savedPanelPos.top;
                } else {
                    baseLeft = rect.width <= 60 ? (rect.left - panelSize.width + 56) : rect.left;
                    baseTop = rect.top || 18;
                }
                const pos = clampPosition(baseLeft, baseTop, panelSize.width, panelSize.height);
                container.style.right = 'auto';
                container.style.left = `${pos.left}px`;
                container.style.top = `${pos.top}px`;
            }
        }

        window.__vneduSetBubbleMode = setBubbleMode;
        window.__vneduIsBubbleMode = () => isMinimized;

        minBtn.onclick = (e) => {
            e.stopPropagation();
            setBubbleMode(true);
        };

        // Resize behavior for left / right / bottom / corner handles
        function attachResizeBehavior(handleEl, mode) {
            function startResize(clientX, clientY, isTouch) {
                const rect = container.getBoundingClientRect();
                const startX = clientX;
                const startY = clientY;
                const startW = rect.width;
                const startH = rect.height;
                const startLeft = rect.left;
                const startTop = rect.top;

                container.style.right = 'auto';
                container.style.left = `${startLeft}px`;
                container.style.top = `${startTop}px`;
                container.style.transition = 'none';
                iframe.style.pointerEvents = 'none';

                function onMove(cx, cy) {
                    const dx = cx - startX;
                    const dy = cy - startY;
                    let nextW = startW;
                    let nextH = startH;
                    let nextLeft = startLeft;
                    let nextTop = startTop;

                    const hasE = mode.includes('e');
                    const hasW = mode.includes('w');
                    const hasS = mode.includes('s');
                    const hasN = mode.includes('n');

                    if (hasE) nextW = startW + dx;
                    if (hasW) nextW = startW - dx;
                    if (hasS) nextH = startH + dy;
                    if (hasN) nextH = startH - dy;

                    const clamped = clampSize(nextW, nextH);
                    if (hasW) {
                        const actualDeltaW = clamped.width - startW;
                        nextLeft = Math.max(6, startLeft - actualDeltaW);
                    }
                    if (hasN) {
                        const actualDeltaH = clamped.height - startH;
                        nextTop = Math.max(6, startTop - actualDeltaH);
                    }

                    const pos = clampPosition(nextLeft, nextTop, clamped.width, clamped.height);
                    container.style.left = `${pos.left}px`;
                    container.style.top = `${pos.top}px`;
                    applyPanelDimensions(clamped.width, clamped.height, false);
                }

                function onEnd() {
                    iframe.style.pointerEvents = 'auto';
                    container.style.transition = 'opacity 0.2s ease, border-radius 0.25s ease';
                    applyPanelDimensions(panelSize.width, panelSize.height, true);
                    const rEnd = container.getBoundingClientRect();
                    savePanelPosition(rEnd.left, rEnd.top);
                }

                if (isTouch) {
                    const moveL = (ev) => {
                        if (ev.touches.length !== 1) return;
                        ev.preventDefault();
                        onMove(ev.touches[0].clientX, ev.touches[0].clientY);
                    };
                    const endL = () => {
                        window.removeEventListener('touchmove', moveL);
                        window.removeEventListener('touchend', endL);
                        onEnd();
                    };
                    window.addEventListener('touchmove', moveL, { passive: false });
                    window.addEventListener('touchend', endL);
                } else {
                    const moveL = (ev) => onMove(ev.clientX, ev.clientY);
                    const upL = () => {
                        window.removeEventListener('mousemove', moveL);
                        window.removeEventListener('mouseup', upL);
                        onEnd();
                    };
                    window.addEventListener('mousemove', moveL);
                    window.addEventListener('mouseup', upL);
                }
            }

            handleEl.addEventListener('mousedown', (e) => {
                if (e.button !== 0) return;
                e.preventDefault();
                e.stopPropagation();
                startResize(e.clientX, e.clientY, false);
            });

            handleEl.addEventListener('touchstart', (e) => {
                if (e.touches.length !== 1) return;
                e.stopPropagation();
                startResize(e.touches[0].clientX, e.touches[0].clientY, true);
            }, { passive: true });
        }

        resizeHandles.forEach(h => attachResizeBehavior(h, h.dataset.resizeMode));

        const resetPanelSize = (e) => {
            e.stopPropagation();
            const def = clampSize(DEFAULT_WIDTH, DEFAULT_HEIGHT);
            applyPanelDimensions(def.width, def.height, true);
            const rect = container.getBoundingClientRect();
            const pos = clampPosition(rect.left, rect.top, def.width, def.height);
            container.style.left = `${pos.left}px`;
            container.style.top = `${pos.top}px`;
        };
        resizeSE.addEventListener('dblclick', resetPanelSize);
        resizeSW.addEventListener('dblclick', resetPanelSize);

        function attachDragBehavior(handleEl, onTapCallback = null) {
            let dragging = false;
            let startX = 0;
            let startY = 0;
            let initialLeft = 0;
            let initialTop = 0;
            let movedDistance = 0;

            function onPointerDown(clientX, clientY) {
                dragging = true;
                movedDistance = 0;
                startX = clientX;
                startY = clientY;
                const rect = container.getBoundingClientRect();
                initialLeft = rect.left;
                initialTop = rect.top;
                container.style.right = 'auto';
                container.style.left = `${initialLeft}px`;
                container.style.top = `${initialTop}px`;
                container.style.transition = 'none';
                iframe.style.pointerEvents = 'none';
                if (handleEl === dragBar) dragBar.style.cursor = 'grabbing';
            }

            function onPointerMove(clientX, clientY) {
                if (!dragging) return;
                const dx = clientX - startX;
                const dy = clientY - startY;
                movedDistance = Math.hypot(dx, dy);

                const rect = container.getBoundingClientRect();
                const pos = clampPosition(initialLeft + dx, initialTop + dy, rect.width, rect.height);
                container.style.left = `${pos.left}px`;
                container.style.top = `${pos.top}px`;
            }

            function onPointerUp() {
                if (!dragging) return;
                dragging = false;
                iframe.style.pointerEvents = 'auto';
                container.style.transition = 'opacity 0.2s ease, border-radius 0.25s ease';
                if (handleEl === dragBar) dragBar.style.cursor = 'grab';
                if (movedDistance >= 6 && handleEl === dragBar) {
                    const rDrop = container.getBoundingClientRect();
                    savePanelPosition(rDrop.left, rDrop.top);
                }
                if (movedDistance < 6 && typeof onTapCallback === 'function') {
                    onTapCallback();
                }
            }

            handleEl.addEventListener('mousedown', (e) => {
                if (e.button !== 0) return;
                e.preventDefault();
                onPointerDown(e.clientX, e.clientY);

                const moveListener = (ev) => onPointerMove(ev.clientX, ev.clientY);
                const upListener = () => {
                    window.removeEventListener('mousemove', moveListener);
                    window.removeEventListener('mouseup', upListener);
                    onPointerUp();
                };
                window.addEventListener('mousemove', moveListener);
                window.addEventListener('mouseup', upListener);
            });

            handleEl.addEventListener('touchstart', (e) => {
                if (e.touches.length !== 1) return;
                const touch = e.touches[0];
                onPointerDown(touch.clientX, touch.clientY);

                const moveListener = (ev) => {
                    if (ev.touches.length !== 1) return;
                    ev.preventDefault();
                    onPointerMove(ev.touches[0].clientX, ev.touches[0].clientY);
                };
                const endListener = () => {
                    window.removeEventListener('touchmove', moveListener);
                    window.removeEventListener('touchend', endListener);
                    onPointerUp();
                };
                window.addEventListener('touchmove', moveListener, { passive: false });
                window.addEventListener('touchend', endListener);
            }, { passive: true });
        }

        attachDragBehavior(dragBar, null);
        attachDragBehavior(bubbleView, () => setBubbleMode(false));

        function updateBubbleProgress(pData, isRunning) {
            const ringEl = container.querySelector('#vnedu-bubble-ring');
            const textEl = container.querySelector('#vnedu-bubble-text');
            const iconEl = container.querySelector('#vnedu-bubble-icon');
            if (!ringEl || !textEl) return;

            const pct = Math.min(100, Math.max(0, Number(pData?.percent) || 0));
            const offset = circumference - (pct / 100) * circumference;
            ringEl.style.strokeDashoffset = `${offset}`;

            if (isRunning || pct > 0) {
                textEl.textContent = `${pct}%`;
                if (iconEl) iconEl.textContent = pct >= 100 ? '✅' : '🔄';
            } else {
                textEl.textContent = 'DNT';
                if (iconEl) iconEl.textContent = '⚡';
            }
        }

        function applySavedOpacity(savedConfig) {
            const op = getNormalizedOpacity(savedConfig?.doMoGiaoDien ?? 92);
            container.style.opacity = String(op);
        }

        window.addEventListener('message', (event) => {
            if (event.data && event.data.type === 'VNEDU_SET_OPACITY') {
                container.style.opacity = String(getNormalizedOpacity(event.data.value));
            }
        });

        window.addEventListener('resize', () => {
            if (!container || container.style.display === 'none') return;
            if (!isMinimized) {
                applyPanelDimensions(panelSize.width, panelSize.height, false);
                const rect = container.getBoundingClientRect();
                const pos = clampPosition(rect.left, rect.top, panelSize.width, panelSize.height);
                container.style.left = `${pos.left}px`;
                container.style.top = `${pos.top}px`;
            }
        });

        if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
            safeStorageGet(['progressData', 'isRunning', 'savedConfig', 'panelSize', 'panelPos'], (res) => {
                updateBubbleProgress(res.progressData, res.isRunning === true);
                applySavedOpacity(res.savedConfig);
                if (res.panelSize && res.panelSize.width && res.panelSize.height) {
                    applyPanelDimensions(res.panelSize.width, res.panelSize.height, false);
                }
                if (res.panelPos && typeof res.panelPos.left === 'number' && typeof res.panelPos.top === 'number') {
                    savedPanelPos = res.panelPos;
                    if (!isMinimized) {
                        const pos = clampPosition(savedPanelPos.left, savedPanelPos.top, panelSize.width, panelSize.height);
                        container.style.right = 'auto';
                        container.style.left = `${pos.left}px`;
                        container.style.top = `${pos.top}px`;
                    }
                }
            });
            chrome.storage.onChanged.addListener((changes, area) => {
                if (area === 'local') {
                    if (changes.progressData || changes.isRunning) {
                        safeStorageGet(['progressData', 'isRunning'], (res) => {
                            updateBubbleProgress(res.progressData, res.isRunning === true);
                        });
                    }
                    if (changes.savedConfig && changes.savedConfig.newValue) {
                        applySavedOpacity(changes.savedConfig.newValue);
                    }
                    if (changes.panelSize && changes.panelSize.newValue) {
                        applyPanelDimensions(changes.panelSize.newValue.width, changes.panelSize.newValue.height, false);
                    }
                }
            });
        }

        container.appendChild(dragBar);
        container.appendChild(minBtn);
        container.appendChild(closeBtn);
        resizeHandles.forEach(h => container.appendChild(h));
        container.appendChild(bubbleView);
        container.appendChild(iframe);
        document.body.appendChild(container);

        setBubbleMode(startAsBubble);
        return container;
    }

    window.__vneduCreateOrShowPanel = createPanel;

    function checkAndAutoShowBubble() {
        const activeMod = detectActiveVnEduModule();
        const moduleOpen = Boolean(activeMod);

        if (!moduleOpen && lastModuleOpenState) {
            manuallyClosedWhileModuleOpen = false;
        }
        lastModuleOpenState = moduleOpen;

        if (moduleOpen && !manuallyClosedWhileModuleOpen) {
            const existing = document.getElementById('vnedu-floating-panel-container');
            if (!existing) {
                createPanel(true);
            } else if (existing.style.display === 'none') {
                existing.style.display = 'block';
                if (typeof window.__vneduSetBubbleMode === 'function') {
                    window.__vneduSetBubbleMode(true);
                }
            }
        }
    }

    function startModuleWatcher() {
        checkAndAutoShowBubble();
        setInterval(checkAndAutoShowBubble, 1200);
    }

    if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', startModuleWatcher);
    } else {
        startModuleWatcher();
    }
})();
