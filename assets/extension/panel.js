document.addEventListener('DOMContentLoaded', () => {

    // ==================== ĐIỀU CHỈNH KÍCH THƯỚC CHỮ TOÀN GIAO DIỆN ====================
    (function initUiFontScaleControl() {
        const decBtn = document.getElementById('fontDecBtn');
        const incBtn = document.getElementById('fontIncBtn');
        const valEl = document.getElementById('fontScaleVal');
        const pickerEl = decBtn?.closest('.font-size-picker');
        if (!decBtn || !incBtn || !valEl) return;

        let currentPct = 100;
        const MIN_PCT = 85;
        const MAX_PCT = 125;
        const STEP = 5;

        const applyPct = (pct, save = false) => {
            currentPct = Math.max(MIN_PCT, Math.min(MAX_PCT, Math.round(Number(pct) || 100)));
            document.documentElement.style.setProperty('--ui-zoom', String(currentPct / 100));
            valEl.textContent = `${currentPct}%`;
            if (save && typeof chrome !== 'undefined' && chrome.storage?.local) {
                chrome.storage.local.set({ uiFontScale: currentPct });
            }
        };

        if (pickerEl) {
            pickerEl.addEventListener('mousedown', (e) => e.stopPropagation());
        }
        decBtn.addEventListener('click', (e) => {
            e.stopPropagation();
            applyPct(currentPct - STEP, true);
        });
        incBtn.addEventListener('click', (e) => {
            e.stopPropagation();
            applyPct(currentPct + STEP, true);
        });
        valEl.addEventListener('click', (e) => {
            e.stopPropagation();
            applyPct(100, true);
        });

        if (typeof chrome !== 'undefined' && chrome.storage?.local) {
            chrome.storage.local.get(['uiFontScale'], (res) => {
                if (res && res.uiFontScale) applyPct(res.uiFontScale, false);
            });
        }
    })();

    const hasChromeStorage = typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local;
    const hasChromeRuntime = typeof chrome !== 'undefined' && chrome.runtime;

    const storageGet = (keys) => new Promise((resolve) => {
        if (hasChromeStorage) {
            chrome.storage.local.get(keys, resolve);
        } else {
            resolve({});
        }
    });

    const storageSet = (obj) => new Promise((resolve) => {
        if (hasChromeStorage) {
            chrome.storage.local.set(obj, resolve);
        } else {
            resolve();
        }
    });

    // Version badge
    if (hasChromeRuntime && chrome.runtime.getManifest) {
        const manifest = chrome.runtime.getManifest();
        const verEl = document.getElementById('versionBadge');
        if (verEl) verEl.textContent = `v${manifest.version}`;
        document.title = `VnEdu Tools - DNT v${manifest.version}`;
    }

    // ==================== GLOBAL TOAST & TABS ====================
    const globalToast = document.getElementById('globalToast');
    let toastTimer = null;
    function showToast(msg, isError = false) {
        if (!globalToast) return;
        globalToast.textContent = msg;
        globalToast.style.color = isError ? '#dc2626' : '#047857';
        clearTimeout(toastTimer);
        toastTimer = setTimeout(() => {
            globalToast.textContent = '';
        }, 3000);
    }

    const tabBtns = document.querySelectorAll('.tab-btn');
    const tabPanels = document.querySelectorAll('.tab-panel');

    function switchTab(tabName, save = true) {
        tabBtns.forEach(btn => {
            const active = btn.dataset.tab === tabName;
            btn.classList.toggle('active', active);
            btn.setAttribute('aria-selected', active ? 'true' : 'false');
        });
        tabPanels.forEach(panel => {
            panel.classList.toggle('active', panel.id === `tab-${tabName}`);
        });
        if (save) storageSet({ activeTab: tabName });
        if (tabName === 'lbg' && typeof window.__dntRefreshLbgTabData === 'function') {
            window.__dntRefreshLbgTabData();
        }
    }
    window.dntSwitchTab = switchTab;

    // Collapsible cards (VD: các mục trong Xuất lịch báo giảng trừ Kết chuyển LBG)
    (function initCollapsibleCards() {
        const cards = document.querySelectorAll('.dnt-collapsible-card');
        cards.forEach(card => {
            const key = card.getAttribute('data-collapse-key') || '';
            const defaultCollapsed = card.getAttribute('data-default-collapsed') === '1';
            let collapsed = defaultCollapsed;
            try {
                if (key) {
                    const saved = localStorage.getItem('dnt_collapse_' + key);
                    if (saved === '1') collapsed = true;
                    else if (saved === '0') collapsed = false;
                }
            } catch (e) {}
            card.classList.toggle('is-collapsed', collapsed);
            const toggle = card.querySelector('.dnt-collapse-toggle');
            if (toggle) {
                toggle.addEventListener('click', (e) => {
                    if (e.target.closest('button, input, select, textarea, a, label')) return;
                    const next = !card.classList.contains('is-collapsed');
                    card.classList.toggle('is-collapsed', next);
                    try {
                        if (key) localStorage.setItem('dnt_collapse_' + key, next ? '1' : '0');
                    } catch (err) {}
                });
            }
        });
    })();

    tabBtns.forEach(btn => {
        btn.addEventListener('click', () => switchTab(btn.dataset.tab, true));
    });

    // ==================== OPACITY CONTROL ====================
    const doMoGiaoDienInput = document.getElementById('doMoGiaoDien');
    const doMoValueText = document.getElementById('doMoValueText');

    function applyOpacityPreview(val) {
        const clamped = Math.min(100, Math.max(20, Number(val) || 92));
        if (doMoValueText) doMoValueText.textContent = `${clamped}%`;
        try {
            window.parent.postMessage({ type: 'VNEDU_SET_OPACITY', value: clamped }, '*');
        } catch (e) {}
    }

    function escapeAttr(str) {
        return String(str || '').replace(/"/g, '&quot;');
    }

    function normalizeSearchText(str) {
        return String(str || '')
            .toLowerCase()
            .normalize('NFD')
            .replace(/[\u0300-\u036f]/g, '')
            .replace(/đ/g, 'd')
            .trim();
    }

    // ==================== MODULE 1: KÝ SỔ ĐẦU BÀI ====================
    const taskBody = null;
    const autoSignOnLoadChk = document.getElementById('autoSignOnLoadChk');
    const autoSignAfterTimeInput = document.getElementById('autoSignAfterTimeInput');
    const autoSignAfterLessonChk = document.getElementById('autoSignAfterLessonChk');
    const autoSignStartTimeRow = document.getElementById('autoSignStartTimeRow');
    const runApiSignBtn = document.getElementById('runApiSignBtn');
    const runBtn = null;
    const statsBtn = document.getElementById('statsBtn');
    const stopBtn = document.getElementById('stopBtn');
    const autoSignKhdhWeekSelect = document.getElementById('autoSignKhdhWeekSelect');
    const syncTasksFromKhdhBtn = null;
    const addRowBtn = null;
    const clearLogBtn = document.getElementById('clearLogBtn');
    const statusEl = document.getElementById('status');
    const logBox = document.getElementById('logBox');
    const autoSignProgressCard = document.getElementById('autoSignProgressCard');
    if (autoSignProgressCard) {
        autoSignProgressCard.addEventListener('click', () => {
            if (!hasChromeRuntime) return;
            chrome.runtime.sendMessage({ action: 'TOGGLE_API_SIGN_MODAL' }, (resp) => {
                if (chrome.runtime.lastError || !resp?.success || !resp?.result?.found) {
                    showToast('ℹ️ Bấm ⚡ Ký SĐB để mở bảng tiến độ chi tiết', false);
                }
            });
        });
    }
    const progressLabel = document.getElementById('progressLabel');
    const progressPercent = document.getElementById('progressPercent');
    const progressFill = document.getElementById('progressFill');
    const runningDot = document.getElementById('runningDot');

    const configSection = document.getElementById('configSection');
    const taskListSection = null;

    const nhanXetInput = document.getElementById('nhanXet');
    const nhanXetKiemTraInput = document.getElementById('nhanXetKiemTra');
    const dauHieuNhanBietInput = document.getElementById('dauHieuNhanBiet');
    const dauHieuKhongDauChk = document.getElementById('dauHieuKhongDau');
    const diemInput = document.getElementById('diem');
    const xepLoaiInput = document.getElementById('xepLoai');
    const kiemTraMiengInput = document.getElementById('kiemTraMieng');
    const randomKTMiengChk = document.getElementById('randomKTMiengChk');
    const chuNhiemLopInput = document.getElementById('chuNhiemLop');
    const yKienNhanXetInput = document.getElementById('yKienNhanXet');
    const tenGiaoVienInput = document.getElementById('tenGiaoVien');
    const tocDoChayInput = null;
    const ghiDeSdbInput = document.getElementById('ghiDeSdb');
    const ghiDeGVCNInput = document.getElementById('ghiDeGVCN');
    const autoCheckThongKeInput = document.getElementById('autoCheckThongKe');
    const amBaoHoanTatInput = document.getElementById('amBaoHoanTat');
    const autoFilterDsSdbInput = document.getElementById('autoFilterDsSdb');
    const autoLoadStudentsChk = document.getElementById('autoLoadStudentsChk');
    const signAllKHDHInput = null;
    const taskListContainer = null;

    // Random KT miệng & Student viewer controls
    const ktRandomBox = document.getElementById('ktRandomBox');
    const ktMinHsInput = document.getElementById('ktMinHs');
    const ktMaxHsInput = document.getElementById('ktMaxHs');
    const ktMinDiemInput = document.getElementById('ktMinDiem');
    const ktMaxDiemInput = document.getElementById('ktMaxDiem');
    const ktXacSuatNhapDiemInput = document.getElementById('ktXacSuatNhapDiem');
    const ktKieuTenInput = document.getElementById('ktKieuTen');
    const studentDataSummary = document.getElementById('studentDataSummary');
    const reloadStudentsBtn = document.getElementById('reloadStudentsBtn');
    const modalCopyTsvBtn = document.getElementById('modalCopyTsvBtn');
    const modalCopyJsonBtn = document.getElementById('modalCopyJsonBtn');

    const studentModalBackdrop = document.getElementById('studentModalBackdrop');
    const studentModalClose = document.getElementById('studentModalClose');
    const studentModalTitle = document.getElementById('studentModalTitle');
    const studentModalClassFilter = document.getElementById('studentModalClassFilter');
    const studentModalSearch = document.getElementById('studentModalSearch');
    const studentModalTbody = document.getElementById('studentModalTbody');
    const studentModalFooterCount = document.getElementById('studentModalFooterCount');

    const DEFAULT_GVCN_COMMENT = 'Nhất trí với ý kiến nhận xét, đánh giá của GVBM.';
    const defaultAutoSignTasks = [
        { lop: '7A1', mon: 'Hoạt động trải nghiệm, hướng nghiệp' },
        { lop: '7A3', mon: 'Hoạt động trải nghiệm, hướng nghiệp' },
        { lop: '7A', mon: 'Nghệ thuật' },
        { lop: '7A', mon: 'Tin học' },
        { lop: '9A', mon: 'Tin học' }
    ];

    let cachedStudentsCount = 0;
    let cachedStudentsMap = null;

    function updateKtRandomUI(isRandomMode) {
        if (ktRandomBox) {
            ktRandomBox.classList.toggle('hidden', !isRandomMode);
        }
    }

    function updateStudentSummary(dataObj) {
        if (!studentDataSummary) return;
        if (!dataObj || typeof dataObj !== 'object' || Object.keys(dataObj).length === 0) {
            cachedStudentsCount = 0;
            cachedStudentsMap = null;
            studentDataSummary.textContent = 'Chưa có DS';
            studentDataSummary.style.background = '#fee2e2';
            studentDataSummary.style.color = '#b91c1c';
            studentDataSummary.style.borderColor = '#fecaca';
            return;
        }
        cachedStudentsMap = dataObj;
        const classCount = Object.keys(dataObj).length;
        const totalHs = Object.values(dataObj).reduce((acc, arr) => acc + (Array.isArray(arr) ? arr.length : 0), 0);
        cachedStudentsCount = totalHs;
        studentDataSummary.textContent = `👁️ ${totalHs} HS • ${classCount} lớp`;
        studentDataSummary.style.background = '#ccfbf1';
        studentDataSummary.style.color = '#0f766e';
        studentDataSummary.style.borderColor = '#99f6e4';
    }

    function renderStudentModalRows() {
        if (!cachedStudentsMap || !studentModalTbody) return;
        const selectedClass = studentModalClassFilter ? studentModalClassFilter.value : '';
        const query = normalizeSearchText(studentModalSearch ? studentModalSearch.value : '');
        const classes = selectedClass
            ? [selectedClass]
            : Object.keys(cachedStudentsMap).sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));

        const frag = document.createDocumentFragment();
        let stt = 0;
        classes.forEach(cls => {
            const list = cachedStudentsMap[cls] || [];
            list.forEach(name => {
                if (query && !normalizeSearchText(name).includes(query) && !normalizeSearchText(cls).includes(query)) return;
                stt++;
                const tr = document.createElement('tr');
                tr.innerHTML = `<td style="color:#64748b;">${stt}</td><td style="font-weight:700;color:#1d4ed8;">${escapeAttr(cls)}</td><td class="name-col">${escapeAttr(name)}</td>`;
                frag.appendChild(tr);
            });
        });

        studentModalTbody.innerHTML = '';
        if (stt === 0) {
            const tr = document.createElement('tr');
            tr.innerHTML = '<td colspan="3" style="padding:18px;color:#64748b;">Không tìm thấy học sinh phù hợp.</td>';
            studentModalTbody.appendChild(tr);
        } else {
            studentModalTbody.appendChild(frag);
        }
        if (studentModalFooterCount) {
            studentModalFooterCount.textContent = `Đang hiển thị ${stt} / ${cachedStudentsCount} học sinh`;
        }
    }

    function openStudentModal() {
        if (!cachedStudentsMap || cachedStudentsCount === 0) {
            showToast('Chưa có danh sách — Hãy bấm "🔄 Tải lại DS" trên trang vnEdu!', true);
            return;
        }
        const classes = Object.keys(cachedStudentsMap).sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
        if (studentModalTitle) {
            studentModalTitle.textContent = `📋 Danh sách học sinh (${cachedStudentsCount} HS • ${classes.length} lớp)`;
        }
        if (studentModalClassFilter) {
            studentModalClassFilter.innerHTML = `<option value="">Tất cả (${classes.length} lớp)</option>` +
                classes.map(c => `<option value="${escapeAttr(c)}">Lớp ${escapeAttr(c)} (${cachedStudentsMap[c].length})</option>`).join('');
        }
        if (studentModalSearch) studentModalSearch.value = '';
        renderStudentModalRows();
        if (studentModalBackdrop) studentModalBackdrop.classList.add('open');
    }

    function closeStudentModal() {
        if (studentModalBackdrop) studentModalBackdrop.classList.remove('open');
    }

    function renderProgress(pData) {
        if (!pData) return;
        const pct = Math.min(100, Math.max(0, Number(pData.percent) || 0));
        if (progressFill) progressFill.style.width = `${pct}%`;
        if (progressPercent) progressPercent.textContent = `${pct}%`;
        if (progressLabel) progressLabel.textContent = pData.label || `Tiến độ: ${pct}%`;
    }

    function createTaskRow(lopVal = '', monVal = '', index = 0) {
        const tr = document.createElement('tr');
        const placeholderLop = index >= 5 ? `VD: 7A${(index % 5) + 1}` : '';
        const placeholderMon = index >= 5 ? 'Nhập tên môn học...' : '';

        tr.innerHTML = `
            <td><input type="text" class="lop-input" value="${escapeAttr(lopVal)}" placeholder="${placeholderLop}"></td>
            <td><input type="text" class="mon-input" value="${escapeAttr(monVal)}" placeholder="${placeholderMon}"></td>
            <td><button type="button" class="del-row-btn" title="Xóa dòng này">✕</button></td>
        `;

        tr.querySelector('.del-row-btn').addEventListener('click', () => {
            if (taskBody && taskBody.querySelectorAll('tr').length > 1) {
                tr.remove();
            } else {
                tr.querySelector('.lop-input').value = '';
                tr.querySelector('.mon-input').value = '';
            }
            saveAutoSignData();
        });
        return tr;
    }

    function renderTaskRows(tasksArray) {
        const rowCount = Math.max(tasksArray.length, 20);
        if (!taskBody) return;
        taskBody.innerHTML = '';
        for (let i = 0; i < rowCount; i++) {
            const data = tasksArray[i] || { lop: '', mon: '' };
            taskBody.appendChild(createTaskRow(data.lop || '', data.mon || '', i));
        }
    }

    function updateTaskListVisibility(isChecked) {
        if (!taskListContainer) return;
        taskListContainer.style.opacity = isChecked ? '0.35' : '1';
        taskListContainer.style.pointerEvents = isChecked ? 'none' : 'auto';
        taskListContainer.style.filter = isChecked ? 'blur(0.4px)' : 'none';
    }

    function updateAutoSignUIState(isRunning) {
        const autoSignOn = Boolean(autoSignOnLoadChk && autoSignOnLoadChk.checked);
        if (runApiSignBtn) { runApiSignBtn.disabled = Boolean(isRunning); runApiSignBtn.style.opacity = Boolean(isRunning) ? '0.55' : '1'; runApiSignBtn.textContent = isRunning ? '⏳ Đang ký...' : '⚡ Ký SĐB'; }
        if (runningDot) runningDot.classList.toggle('visible', isRunning);
        [runBtn, statsBtn].forEach(btn => {
            if (btn) btn.disabled = isRunning;
        });
        if (stopBtn) stopBtn.disabled = !isRunning;
    }

    function applyAutoSignConfig(config) {
        nhanXetInput.value = config.nhanXet || 'Lớp học chú ý';
        nhanXetKiemTraInput.value = config.nhanXetKiemTra || 'Lớp nghiêm túc';
        dauHieuNhanBietInput.value = config.dauHieuNhanBiet || 'Kiểm tra';
        if (dauHieuKhongDauChk) dauHieuKhongDauChk.checked = config.dauHieuKhongDau !== false;
        diemInput.value = config.diem || '9';
        xepLoaiInput.value = config.xepLoai || 'Tốt';

        const isRand = config.randomKTMieng === true || config.kiemTraMieng === 'RANDOM' || config.kiemTraMiengMode === 'RANDOM';
        let ktVal = 'Không';
        if (config.kiemTraMiengMode === 'EMPTY') {
            ktVal = '';
        } else if (config.kiemTraMiengMode === 'CUSTOM' && config.kiemTraMiengCustom !== undefined) {
            ktVal = String(config.kiemTraMiengCustom);
        } else if (config.kiemTraMieng !== undefined && config.kiemTraMieng !== 'RANDOM') {
            ktVal = String(config.kiemTraMieng);
        }
        kiemTraMiengInput.value = ktVal;
        if (randomKTMiengChk) randomKTMiengChk.checked = isRand;
        updateKtRandomUI(isRand);

        if (ktMinHsInput) ktMinHsInput.value = config.ktMinHs !== undefined ? String(config.ktMinHs) : '1';
        if (ktMaxHsInput) ktMaxHsInput.value = config.ktMaxHs !== undefined ? String(config.ktMaxHs) : '3';
        if (ktMinDiemInput) ktMinDiemInput.value = config.ktMinDiem !== undefined ? String(config.ktMinDiem) : '5';
        if (ktMaxDiemInput) ktMaxDiemInput.value = config.ktMaxDiem !== undefined ? String(config.ktMaxDiem) : '9';
        if (ktXacSuatNhapDiemInput) {
            const xsVal = config.ktXacSuatNhapDiem !== undefined
                ? String(config.ktXacSuatNhapDiem)
                : (config.ktTyLeKhong !== undefined ? String(Math.max(0, Math.min(100, 100 - (parseFloat(config.ktTyLeKhong) || 0)))) : '50');
            ktXacSuatNhapDiemInput.value = xsVal;
        }
        if (ktKieuTenInput) ktKieuTenInput.value = config.ktKieuTen || 'ten';

        chuNhiemLopInput.value = config.chuNhiemLop || '';
        yKienNhanXetInput.value = (config.yKienNhanXet || '').trim() || DEFAULT_GVCN_COMMENT;
        tenGiaoVienInput.value = config.tenGiaoVien || 'Dương Ngọc Tú';
        if (tocDoChayInput) tocDoChayInput.value = config.tocDoChay || '1.0';
        const doMoVal = Math.min(100, Math.max(20, Number(config.doMoGiaoDien) || 92));
        doMoGiaoDienInput.value = String(doMoVal);
        applyOpacityPreview(doMoVal);
        if (ghiDeSdbInput) ghiDeSdbInput.checked = config.ghiDeSdb === true;
        ghiDeGVCNInput.checked = config.ghiDeGVCN === true;
        autoCheckThongKeInput.checked = config.autoCheckThongKe !== false;
        if (autoSignOnLoadChk) { autoSignOnLoadChk.checked = config.autoSignOnLoad === true; if (runApiSignBtn && !runApiSignBtn.textContent.includes('Đang ký')) { runApiSignBtn.disabled = false; runApiSignBtn.style.opacity = '1'; } }
        if (autoSignAfterLessonChk) {
            autoSignAfterLessonChk.addEventListener('change', async () => {
                const afterLesson = autoSignAfterLessonChk.checked;
                if (autoSignStartTimeRow) {
                    autoSignStartTimeRow.style.display = afterLesson ? 'none' : 'flex';
                }
                await saveAutoSignData();
                if (autoSignOnLoadChk && autoSignOnLoadChk.checked && hasChromeRuntime) {
                    chrome.runtime.sendMessage({ action: 'TRIGGER_SILENT_AUTO_SIGN' }, () => { void chrome.runtime.lastError; });
                }
                showToast(afterLesson ? '⏱️ Đã chọn: Ký SĐB tự động ngay sau khi hết tiết dạy' : '⏰ Đã chuyển về: Ký SĐB tự động theo mốc giờ trong ngày');
            });
        }
        if (autoSignAfterTimeInput) { const rawT = String(config.autoSignAfterTime || '17:00').trim(); autoSignAfterTimeInput.value = /^\d{2}:\d{2}$/.test(rawT) ? rawT : '17:00'; }
        const afterLesson = config.autoSignAfterLesson !== false;
        if (autoSignAfterLessonChk) autoSignAfterLessonChk.checked = afterLesson;
        if (autoSignStartTimeRow) autoSignStartTimeRow.style.display = afterLesson ? 'none' : 'flex';
        amBaoHoanTatInput.checked = config.amBaoHoanTat !== false;
        if (autoFilterDsSdbInput) autoFilterDsSdbInput.checked = config.autoFilterDsSdb !== false;
        if (autoLoadStudentsChk) autoLoadStudentsChk.checked = config.autoLoadStudents !== false;
    }

    function collectAutoSignState() {
        const doMoVal = Math.min(100, Math.max(20, Number(doMoGiaoDienInput.value) || 92));
        const isRand = randomKTMiengChk ? randomKTMiengChk.checked : false;
        const ktRawVal = kiemTraMiengInput ? kiemTraMiengInput.value : 'Không';
        const savedConfig = {
            nhanXet: nhanXetInput.value,
            nhanXetKiemTra: nhanXetKiemTraInput.value || 'Lớp nghiêm túc',
            dauHieuNhanBiet: dauHieuNhanBietInput.value || 'Kiểm tra',
            dauHieuKhongDau: dauHieuKhongDauChk ? dauHieuKhongDauChk.checked : true,
            diem: diemInput.value,
            xepLoai: xepLoaiInput.value,
            kiemTraMieng: ktRawVal,
            randomKTMieng: isRand,
            ktMinHs: ktMinHsInput ? ktMinHsInput.value.trim() : '1',
            ktMaxHs: ktMaxHsInput ? ktMaxHsInput.value.trim() : '3',
            ktMinDiem: ktMinDiemInput ? ktMinDiemInput.value.trim() : '5',
            ktMaxDiem: ktMaxDiemInput ? ktMaxDiemInput.value.trim() : '9',
            ktXacSuatNhapDiem: ktXacSuatNhapDiemInput ? ktXacSuatNhapDiemInput.value.trim() : '50',
            ktKieuTen: ktKieuTenInput ? ktKieuTenInput.value : 'ten',
            chuNhiemLop: chuNhiemLopInput.value.trim(),
            yKienNhanXet: yKienNhanXetInput.value.trim() || DEFAULT_GVCN_COMMENT,
            tocDoChay: tocDoChayInput ? (tocDoChayInput.value || '1.0') : '1.0',
            doMoGiaoDien: doMoVal,
            ghiDeSdb: ghiDeSdbInput ? ghiDeSdbInput.checked : false,
            ghiDeGVCN: ghiDeGVCNInput.checked,
            autoCheckThongKe: autoCheckThongKeInput.checked,
            autoSignOnLoad: autoSignOnLoadChk ? autoSignOnLoadChk.checked : false,
            autoSignAfterTime: (autoSignAfterTimeInput && /^\d{2}:\d{2}$/.test(autoSignAfterTimeInput.value)) ? autoSignAfterTimeInput.value : '17:00',
            autoSignAfterLesson: autoSignAfterLessonChk ? autoSignAfterLessonChk.checked : false,
            amBaoHoanTat: amBaoHoanTatInput.checked,
            autoFilterDsSdb: autoFilterDsSdbInput ? autoFilterDsSdbInput.checked : true,
            autoLoadStudents: autoLoadStudentsChk ? autoLoadStudentsChk.checked : true,
            tenGiaoVien: tenGiaoVienInput.value.trim() || 'Dương Ngọc Tú'
        };

        const savedTasks = taskBody ? Array.from(taskBody.querySelectorAll('tr')).map(row => ({
            lop: row.querySelector('.lop-input').value,
            mon: row.querySelector('.mon-input').value
        })) : [];

        return {
            savedConfig,
            savedTasks,
            signAllKHDH: signAllKHDHInput ? signAllKHDHInput.checked : true,
            configOpen: configSection.open,
            taskListOpen: taskListSection ? taskListSection.open : false
        };
    }

    function saveAutoSignData() {
        return storageSet(collectAutoSignState());
    }

    async function startAutoSign(mode = 'FULL') {
        await saveAutoSignData();

        const signAll = signAllKHDHInput ? signAllKHDHInput.checked : true;
        const chuNhiemVal = chuNhiemLopInput.value.trim();

        if (mode === 'FULL' && !signAll) {
            const danhSachMon = Array.from(taskBody.querySelectorAll('tr'))
                .map(r => ({
                    lop: r.querySelector('.lop-input').value.trim(),
                    mon: r.querySelector('.mon-input').value.trim()
                }))
                .filter(x => x.lop && x.mon);

            if (danhSachMon.length === 0 && !chuNhiemVal) {
                statusEl.style.color = '#dc2626';
                statusEl.textContent = '⚠️ Vui lòng nhập ít nhất 1 dòng Lớp & Môn, Lớp chủ nhiệm, hoặc tích Ký toàn bộ KHDH!';
                return;
            }
        }

        const initialLogs = [mode === 'STATS_ONLY' ? '📊 Đang gửi lệnh kiểm tra Thống kê...' : '🚀 Đang gửi lệnh bắt đầu...'];
        logBox.textContent = initialLogs.join('\n');
        statusEl.style.color = '#1d4ed8';
        statusEl.textContent = '🔄 Đang hoạt động...';
        renderProgress({ current: 0, total: 0, percent: 2, label: 'Đang khởi tạo... (2%)' });
        updateAutoSignUIState(true);

        await storageSet({
            stopAuto: false,
            isRunning: true,
            runMode: mode,
            autoLogs: initialLogs,
            currentStatus: '🔄 Đang hoạt động...',
            progressData: { current: 0, total: 0, percent: 2, label: 'Đang khởi tạo... (2%)' }
        });

        if (hasChromeRuntime) {
            chrome.runtime.sendMessage({ action: 'START_AUTO' }, (response) => {
                if (chrome.runtime.lastError || (response && !response.success)) {
                    statusEl.style.color = '#dc2626';
                    statusEl.textContent = '❌ Lỗi: ' + (chrome.runtime.lastError?.message || response?.error || 'Không thể chạy script');
                    updateAutoSignUIState(false);
                    storageSet({ isRunning: false });
                }
            });
        }
    }

    if (runApiSignBtn) {
        runApiSignBtn.addEventListener('click', async () => {
            await saveAutoSignData();
            const weekFilter = autoSignKhdhWeekSelect ? autoSignKhdhWeekSelect.value : 'CURRENT';
            updateAutoSignUIState(true);
            if (hasChromeRuntime) {
                chrome.runtime.sendMessage({ action: 'RUN_API_SIGN', weekFilter }, (resp) => {
                    const r = resp?.result;
                    if (chrome.runtime.lastError || !resp?.success || !r?.ok) {
                        updateAutoSignUIState(false);
                        showToast('❌ ' + (chrome.runtime.lastError?.message || resp?.error || r?.error || 'Lỗi Ký API'), true);
                    } else {
                        showToast('⚡ Đã bắt đầu Ký SĐB qua API — theo dõi tiến độ bên dưới!');
                    }
                });
            } else {
                updateAutoSignUIState(false);
            }
        });
    }
    if (runBtn) runBtn.addEventListener('click', () => startAutoSign('FULL'));
    let inlineStatsReport = null;
    let inlineStatsShowAll = false;
    let inlineStatsFilterMode = 'mine'; // 'mine' | 'all' | 'future'
    let inlineStatsOnlyTodayVal = true;

    let inlineStatsSearchQuery = '';

    function renderInlineApiStats(report) {
        const card = document.getElementById('inlineApiStatsCard');
        const titleEl = document.getElementById('inlineStatsTitle');
        const summaryEl = document.getElementById('inlineStatsSummary');
        const wrapEl = document.getElementById('inlineStatsTableWrap');
        const btnMine = document.getElementById('inlineStatsTabMine');
        const btnAll = document.getElementById('inlineStatsTabAll');
        const chkToday = document.getElementById('inlineStatsOnlyToday');
        const fullWeekToggle = document.getElementById('sdbShowFullWeekToggle');
        if (!card || !report) return;

        inlineStatsReport = report;
        window.__dntInlineStatsReport = report;
        card.style.display = 'block';
        if (chkToday) chkToday.checked = inlineStatsOnlyTodayVal;
        if (fullWeekToggle) fullWeekToggle.checked = !inlineStatsOnlyTodayVal;

        const escHtml = (s) => String(s ?? '').replace(/[&<>"']/g, m => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[m]));
        const myAllWeek = Array.isArray(report.myItemsAllWeek) ? report.myItemsAllWeek : (Array.isArray(report.myItems) ? report.myItems : []);
        const allAllWeek = Array.isArray(report.allItemsAllWeek) ? report.allItemsAllWeek : (Array.isArray(report.allItems) ? report.allItems : []);

        const myFiltered = inlineStatsOnlyTodayVal ? myAllWeek.filter(x => !x.isFuture) : myAllWeek;
        const allFiltered = inlineStatsOnlyTodayVal ? allAllWeek.filter(x => !x.isFuture) : allAllWeek;
        const myFutureList = myAllWeek.filter(x => !!x.isFuture);
        const futureList = myFutureList.length > 0 ? myFutureList : allAllWeek.filter(x => !!x.isFuture);
        const myTotal = myFiltered.reduce((s, x) => s + (Number(x.soTiet) || 0), 0);
        const allTotal = allFiltered.reduce((s, x) => s + (Number(x.soTiet) || 0), 0);
        const futureTotal = report.skippedFuture !== undefined
            ? (Number(report.skippedFuture) || 0)
            : futureList.reduce((s, x) => s + (Number(x.soTiet) || 0), 0);

        const q = inlineStatsSearchQuery.trim().toLowerCase();
        const baseList = inlineStatsFilterMode === 'all'
            ? allFiltered
            : (inlineStatsFilterMode === 'future' ? futureList : myFiltered);
        const list = q
            ? baseList.filter((it) => {
                const hay = `${it.giaoVien || ''} ${it.lop || ''} ${it.mon || ''} ${it.ngay || ''} ${it.thuLabel || ''}`.toLowerCase();
                return hay.includes(q);
            })
            : baseList;

        if (titleEl) {
            titleEl.textContent = `📊 Thống kê SĐB — Tuần ${report.tuan || '?'} (${report.todayStr || ''})`;
        }
        if (summaryEl) {
            summaryEl.innerHTML = `
                <div class="sdb-kpi-grid">
                    <button type="button" class="sdb-kpi-box is-clickable ${myTotal > 0 ? 'is-warn' : 'is-ok'} ${inlineStatsFilterMode === 'mine' ? 'is-selected' : ''}" data-filter="mine">
                        <div class="sdb-kpi-num">${myTotal}</div>
                        <div class="sdb-kpi-lbl">Của tôi thiếu</div>
                    </button>
                    <button type="button" class="sdb-kpi-box is-clickable is-info ${inlineStatsFilterMode === 'all' ? 'is-selected' : ''}" data-filter="all">
                        <div class="sdb-kpi-num">${allTotal}</div>
                        <div class="sdb-kpi-lbl">Toàn trường thiếu</div>
                    </button>
                    <button type="button" class="sdb-kpi-box is-clickable is-neutral ${inlineStatsFilterMode === 'future' ? 'is-selected' : ''}" data-filter="future">
                        <div class="sdb-kpi-num">${futureTotal}</div>
                        <div class="sdb-kpi-lbl">Tiết chưa tới</div>
                    </button>
                </div>
            `;
            summaryEl.querySelectorAll('.sdb-kpi-box[data-filter]').forEach((box) => {
                box.addEventListener('click', () => {
                    const mode = box.getAttribute('data-filter') || 'mine';
                    inlineStatsFilterMode = mode;
                    inlineStatsShowAll = (mode === 'all');
                    renderInlineApiStats(inlineStatsReport);
                });
            });
        }
        if (btnMine) {
            btnMine.textContent = `👤 Của tôi (${myTotal})`;
            btnMine.classList.toggle('active', inlineStatsFilterMode === 'mine');
        }
        if (btnAll) {
            btnAll.textContent = `🏫 Toàn trường (${allTotal})`;
            btnAll.classList.toggle('active', inlineStatsFilterMode === 'all');
        }
        if (wrapEl) {
            const searchBarHtml = (baseList.length > 3 || q)
                ? `<div class="sdb-stats-search-row">
                    <input type="text" id="inlineStatsSearchInput" class="sdb-stats-search" value="${escHtml(inlineStatsSearchQuery)}" placeholder="🔍 Lọc nhanh theo tên GV, lớp, môn...">
                </div>`
                : '';

            const showGvLine = inlineStatsFilterMode === 'all' || (inlineStatsFilterMode === 'future' && myFutureList.length === 0);
            const emptyMsg = q
                ? '🔍 Không tìm thấy mục nào khớp từ khoá.'
                : (inlineStatsFilterMode === 'future'
                    ? '✅ Không có tiết nào chưa tới trong tuần này.'
                    : `🎉 Không còn tiết nào chưa ký ${inlineStatsOnlyTodayVal ? `đến hôm nay (${escHtml(report.todayStr || '')})` : 'trong tuần này'}!`);

            const cardsHtml = list.length > 0
                ? `<div class="sdb-stats-cards">` + list.map((it) => {
                    const cnt = Number(it.soTiet) || 1;
                    const isFut = !!it.isFuture;
                    const statusBadge = isFut
                        ? `<span class="sdb-card-badge is-future">🕒 Chưa tới</span>`
                        : `<span class="sdb-card-badge is-missing">⚠️ Thiếu ${cnt} tiết</span>`;
                    const gvLine = showGvLine && it.giaoVien
                        ? `<div class="sdb-card-gv">👤 ${escHtml(it.giaoVien)}</div>`
                        : '';
                    return `
                        <div class="sdb-stat-item ${isFut ? 'is-future' : ''}">
                            <div class="sdb-stat-left">
                                <div class="sdb-stat-lop">${escHtml(it.lop || '—')}</div>
                                <div class="sdb-stat-tiet">Tiết ${escHtml(it.tiet || '—')}</div>
                            </div>
                            <div class="sdb-stat-mid">
                                <div class="sdb-stat-mon">${escHtml(it.mon || '—')}</div>
                                <div class="sdb-stat-sub">${escHtml(it.thuLabel || '')} • ${escHtml(it.buoi || '')} • ${escHtml(it.ngay || '—')}</div>
                                ${gvLine}
                            </div>
                            <div class="sdb-stat-right">${statusBadge}</div>
                        </div>`;
                }).join('') + `</div>`
                : `<div class="sdb-stats-empty">${emptyMsg}</div>`;

            wrapEl.innerHTML = searchBarHtml + cardsHtml;
            const searchInp = document.getElementById('inlineStatsSearchInput');
            if (searchInp) {
                searchInp.addEventListener('input', (ev) => {
                    inlineStatsSearchQuery = ev.target.value || '';
                    renderInlineApiStats(inlineStatsReport);
                    const again = document.getElementById('inlineStatsSearchInput');
                    if (again) {
                        again.focus();
                        again.setSelectionRange(again.value.length, again.value.length);
                    }
                });
            }
        }
    }

    const inlineStatsCloseBtn = document.getElementById('inlineStatsCloseBtn');
    const inlineStatsTabMine = document.getElementById('inlineStatsTabMine');
    const inlineStatsTabAll = document.getElementById('inlineStatsTabAll');
    const inlineStatsOnlyToday = document.getElementById('inlineStatsOnlyToday');
    if (inlineStatsCloseBtn) {
        inlineStatsCloseBtn.addEventListener('click', () => {
            const card = document.getElementById('inlineApiStatsCard');
            if (card) card.style.display = 'none';
        });
    }
    if (inlineStatsTabMine) {
        inlineStatsTabMine.addEventListener('click', () => {
            inlineStatsShowAll = false;
            if (inlineStatsReport) renderInlineApiStats(inlineStatsReport);
        });
    }
    if (inlineStatsTabAll) {
        inlineStatsTabAll.addEventListener('click', () => {
            inlineStatsShowAll = true;
            if (inlineStatsReport) renderInlineApiStats(inlineStatsReport);
        });
    }
    if (inlineStatsOnlyToday) {
        inlineStatsOnlyToday.addEventListener('change', (e) => {
            inlineStatsOnlyTodayVal = e.target.checked === true;
            if (inlineStatsReport) renderInlineApiStats(inlineStatsReport);
        });
    }

    statsBtn.addEventListener('click', () => {
        const weekFilter = autoSignKhdhWeekSelect ? autoSignKhdhWeekSelect.value : 'CURRENT';
        statsBtn.disabled = true;
        statsBtn.textContent = '⏳ TK...';
        if (hasChromeRuntime) {
            chrome.runtime.sendMessage({ action: 'RUN_API_STATS', weekFilter }, (resp) => {
                statsBtn.disabled = false;
                statsBtn.textContent = '📊 Thống kê';
                const r = resp?.result;
                if (chrome.runtime.lastError || !resp?.success || !r?.ok) {
                    showToast('❌ ' + (chrome.runtime.lastError?.message || resp?.error || r?.error || 'Lỗi tải Thống kê'), true);
                } else {
                    if (r.reportObj) {
                        inlineStatsShowAll = false;
                        inlineStatsOnlyTodayVal = true;
                        renderInlineApiStats(r.reportObj);
                        const card = document.getElementById('inlineApiStatsCard');
                        if (card && card.scrollIntoView) {
                            card.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
                        }
                    }
                    showToast(`📊 Tuần ${r.tuan}: Thiếu ${r.myCount} tiết của bạn / ${r.totalRows} toàn trường (${r.elapsed}s)`);
                }
            });
        } else {
            statsBtn.disabled = false;
            statsBtn.textContent = '📊 Thống kê';
        }
    });
    let _lastAutoStatsLoadTs = 0;
    window.dntAutoLoadSdbStats = function (force) {
        if (!statsBtn || statsBtn.disabled) return;
        const now = Date.now();
        if (!force && now - _lastAutoStatsLoadTs < 4000) return;
        _lastAutoStatsLoadTs = now;
        const wrapEl = document.getElementById('inlineStatsTableWrap');
        if (wrapEl && !inlineStatsReport) {
            wrapEl.innerHTML = '<div class="sdb-stats-empty">⏳ Đang tải thống kê SĐB...</div>';
        }
        statsBtn.click();
    };
    setTimeout(() => {
        const autoTab = document.getElementById('tab-autosign');
        if (autoTab && autoTab.classList.contains('active') && !inlineStatsReport) {
            window.dntAutoLoadSdbStats(false);
        }
    }, 900);
    stopBtn.addEventListener('click', async () => {
        await storageSet({
            stopAuto: true,
            isRunning: false,
            currentStatus: '🛑 Đã dừng theo yêu cầu!'
        });
        statusEl.style.color = '#dc2626';
        statusEl.textContent = '🛑 Đã dừng lại!';
        updateAutoSignUIState(false);
    });

    clearLogBtn.addEventListener('click', (e) => {
        e.preventDefault(); e.stopPropagation();
        logBox.textContent = 'Nhật ký đã được xóa.';
        statusEl.textContent = 'Trạng thái: Sẵn sàng';
        statusEl.style.color = '#1d4ed8';
        renderProgress({ current: 0, total: 0, percent: 0, label: 'Tiến độ: Sẵn sàng' });
        storageSet({
            autoLogs: [],
            currentStatus: 'Trạng thái: Sẵn sàng',
            progressData: { current: 0, total: 0, percent: 0, label: 'Tiến độ: Sẵn sàng' }
        });
    });

    if (addRowBtn) addRowBtn.addEventListener('click', () => {
        const idx = taskBody.querySelectorAll('tr').length;
        const newRow = createTaskRow('', '', idx);
        taskBody.appendChild(newRow);
        newRow.querySelector('.lop-input')?.focus();
        saveAutoSignData();
    });

    // ==================== MODULE 2: SƠ KẾT GVCN ====================
    const soKetBtn = document.getElementById('soKetBtn');
    const soKetResetBtn = document.getElementById('soKetResetBtn');
    const soKetOpenKhtBtn = document.getElementById('soKetOpenKhtBtn');
    const soKetStatus = document.getElementById('soKetStatus');
    const soKetAutoEnabled = document.getElementById('soKetAutoEnabled');

    const soKetFields = [
        'tuTuan', 'denTuan', 'xepLoaiChung',
        'min_di_muon', 'max_di_muon', 'min_bo_tiet', 'max_bo_tiet',
        'min_chuan_bi', 'max_chuan_bi', 'min_duoi_5', 'max_duoi_5',
        'min_yeu_kem', 'max_yeu_kem', 'min_thai_do', 'max_thai_do',
        'min_diem_tot', 'max_diem_tot', 'min_viec_tot', 'max_viec_tot',
        'min_khen', 'max_khen', 'min_phe_binh', 'max_phe_binh',
        'min_tiet_trong', 'max_tiet_trong', 'min_tu_quan', 'max_tu_quan'
    ];

    const soKetDefaults = {
        autoEnabled: false,
        tuTuan: '1', denTuan: '4', xepLoaiChung: 'Tốt',
        min_di_muon: '0', max_di_muon: '3', min_bo_tiet: '0', max_bo_tiet: '1',
        min_chuan_bi: '0', max_chuan_bi: '2', min_duoi_5: '0', max_duoi_5: '3',
        min_yeu_kem: '0', max_yeu_kem: '1', min_thai_do: '0', max_thai_do: '2',
        min_diem_tot: '3', max_diem_tot: '7', min_viec_tot: '2', max_viec_tot: '6',
        min_khen: '1', max_khen: '5', min_phe_binh: '0', max_phe_binh: '4',
        min_tiet_trong: '0', max_tiet_trong: '2', min_tu_quan: '0', max_tu_quan: '3'
    };

    function applySoKetConfig(cfg) {
        if (soKetAutoEnabled) {
            soKetAutoEnabled.checked = !(cfg && cfg.autoEnabled === false);
        }
        soKetFields.forEach(id => {
            const el = document.getElementById(id);
            if (el) {
                el.value = cfg && cfg[id] !== undefined ? cfg[id] : soKetDefaults[id];
            }
        });
    }

    function collectSoKetConfig() {
        const cfg = { autoEnabled: false };
        soKetFields.forEach(id => {
            const el = document.getElementById(id);
            if (el) cfg[id] = el.value;
        });
        return cfg;
    }

    function saveSoKetConfig() {
        return storageSet({ soKetConfigV2: collectSoKetConfig() });
    }

    soKetFields.forEach(id => {
        const el = document.getElementById(id);
        if (el) {
            el.addEventListener('input', saveSoKetConfig);
            el.addEventListener('change', saveSoKetConfig);
        }
    });

    if (soKetAutoEnabled) {
        soKetAutoEnabled.addEventListener('change', async () => {
            await saveSoKetConfig();
            const isOn = soKetAutoEnabled.checked;
            soKetStatus.textContent = isOn
                ? '✅ Đang BẬT tự động điền khi mở bảng Sơ kết hàng tuần.'
                : '⏸️ Đã TẮT tự động điền. Bạn vẫn có thể bấm nút điền bên trên.';
            showToast(isOn ? 'Đã bật tự động Sơ kết' : 'Đã tắt tự động Sơ kết');
        });
    }

    if (soKetOpenKhtBtn) {
        soKetOpenKhtBtn.addEventListener('click', () => {
            if (!hasChromeRuntime) return;
            soKetOpenKhtBtn.disabled = true;
            const prevTxt = soKetOpenKhtBtn.textContent;
            soKetOpenKhtBtn.textContent = '⏳ Đang mở...';
            if (soKetStatus) soKetStatus.textContent = '🔄 Đang mở Sổ chủ nhiệm → Kế hoạch tháng...';
            chrome.runtime.sendMessage({ action: 'OPEN_KE_HOACH_THANG' }, (response) => {
                soKetOpenKhtBtn.disabled = false;
                soKetOpenKhtBtn.textContent = prevTxt;
                if (chrome.runtime.lastError || !response?.success || !response?.result?.ok) {
                    const err = chrome.runtime.lastError?.message || response?.error || response?.result?.error || 'Không mở được Kế hoạch tháng.';
                    if (soKetStatus) soKetStatus.textContent = '❌ ' + err;
                    return;
                }
                if (soKetStatus) soKetStatus.textContent = '✅ Đã mở Kế hoạch tháng (Sơ kết hàng tuần).';
                showToast('Đã mở Kế hoạch tháng');
            });
        });
    }

    if (soKetResetBtn) soKetResetBtn.addEventListener('click', async () => {
        applySoKetConfig(soKetDefaults);
        await saveSoKetConfig();
        soKetStatus.textContent = '↺ Đã khôi phục cấu hình Sơ kết mặc định.';
        showToast('Đã đặt lại mặc định');
    });

    const soKetThangEl = document.getElementById('soKetThang');
    const soKetCheckBtn = document.getElementById('soKetCheckBtn');
    const soKetLbgInfo = document.getElementById('soKetLbgInfo');
    const soKetOnlyEmptyEl = document.getElementById('soKetOnlyEmpty');
    let soKetLastStatus = null;

    function syncSoKetWeekSelectors(totalWeeks, missingEndedWeekNums = []) {
        const maxW = Math.max(1, Math.min(5, parseInt(totalWeeks, 10) || 4));
        const tuEl = document.getElementById('tuTuan');
        const denEl = document.getElementById('denTuan');
        if (!tuEl || !denEl) return;
        const buildOpts = (sel, val) => {
            sel.innerHTML = '';
            for (let i = 1; i <= maxW; i++) {
                const o = document.createElement('option');
                o.value = String(i);
                o.textContent = String(i);
                sel.appendChild(o);
            }
            sel.value = String(Math.max(1, Math.min(maxW, val)));
        };
        if (Array.isArray(missingEndedWeekNums) && missingEndedWeekNums.length > 0) {
            buildOpts(tuEl, missingEndedWeekNums[0]);
            buildOpts(denEl, missingEndedWeekNums[missingEndedWeekNums.length - 1]);
        } else {
            const curTu = parseInt(tuEl.value, 10) || 1;
            buildOpts(tuEl, Math.min(curTu, maxW));
            buildOpts(denEl, maxW);
        }
    }

    function refreshSoKetStatusFromApi(silent = false) {
        if (!hasChromeRuntime) return;
        const thangVal = parseInt(soKetThangEl?.value || '0', 10) || 0;
        if (!silent && soKetLbgInfo) {
            soKetLbgInfo.textContent = '🔄 Đang đọc số tuần từ LBG & kiểm tra Sơ kết trên vnEdu...';
        }
        chrome.runtime.sendMessage({
            action: 'MOBILE_SOKET_GET_STATUS',
            payload: { thang: thangVal }
        }, (response) => {
            const r = response?.result || response;
            if (chrome.runtime.lastError || !r || !r.ok) {
                if (!silent && soKetLbgInfo) {
                    soKetLbgInfo.textContent = '⚠️ ' + (chrome.runtime.lastError?.message || r?.error || 'Chưa tải được trạng thái Sơ kết (hãy đăng nhập vnEdu trước).');
                }
                return;
            }
            soKetLastStatus = r;
            if (!r.isGvcn) {
                if (soKetLbgInfo) {
                    soKetLbgInfo.textContent = 'ℹ️ Tài khoản hiện tại không thấy lớp chủ nhiệm trên Sổ chủ nhiệm.';
                }
                return;
            }
            if (soKetThangEl && thangVal === 0 && r.thang) {
                soKetThangEl.value = String(r.thang);
            }
            syncSoKetMonthPills(r.thang || parseInt(soKetThangEl?.value || '0', 10));
            syncSoKetWeekSelectors(r.totalWeeksInMonth, r.missingEndedWeekNums || []);
            if (soKetLbgInfo) {
                const weekBadges = (r.weeks || []).map(w => {
                    const stIcon = w.isFilled ? '✅' : (w.isEnded ? '❗' : '⬜');
                    return `${stIcon} T${w.weekInMonth} (Tuần học ${w.tuanHoc}: ${w.tuNgay}–${w.denNgay})`;
                }).join(' • ');
                const lopTxt = r.lopName ? `Lớp ${r.lopName} • ` : '';
                const missCount = (r.missingEndedWeeks || []).length;
                const missHint = missCount > 0 ? ` — <b>Còn ${missCount} tuần đã hết chưa điền!</b>` : '';
                soKetLbgInfo.innerHTML = `📅 <b>${lopTxt}Tháng ${r.thang} (${r.totalWeeksInMonth} tuần theo LBG)</b>${missHint}<br>${weekBadges}`;
            }
            renderSoKetLiveWorkspace(r);
        });
    }

    const SOKET_DEFAULT_LABELS = {
        1: 'Số HS đi muộn',
        2: 'Số HS bỏ tiết',
        3: 'Không chuẩn bị bài',
        4: 'Dưới 5.0 / Nhận xét',
        5: 'Yếu, kém',
        6: 'Mắc thái độ sai',
        7: 'Số điểm tốt',
        8: 'Số việc tốt',
        9: 'HS được khen',
        10: 'HS bị phê bình',
        11: 'Số tiết trống',
        12: 'Tiết tự quản tốt',
        13: 'Xếp loại cả lớp',
    };

    const soKetNoiDungEditor = document.getElementById('soKetNoiDungEditor');
    const soKetLiveTableWrap = document.getElementById('soKetLiveTableWrap');
    const soKetSaveFullBtn = document.getElementById('soKetSaveFullBtn');
    const soKetFillTableLocalBtn = document.getElementById('soKetFillTableLocalBtn');
    const soKetInsertTplBtn = document.getElementById('soKetInsertTplBtn');

    function updateSoKetRowTotal(tr) {
        if (!tr) return;
        const mucId = parseInt(tr.getAttribute('data-muc-id') || '0', 10);
        const totalTd = tr.querySelector('.sk-total-cell');
        if (!totalTd) return;
        if (mucId === 13) {
            const vals = Array.from(tr.querySelectorAll('select.sk-cell-input')).map(el => (el.value || '').trim()).filter(Boolean);
            totalTd.textContent = vals.length > 0 ? vals[vals.length - 1] : '—';
            return;
        }
        let sum = 0;
        let hasAny = false;
        tr.querySelectorAll('input.sk-cell-input').forEach((inp) => {
            const v = (inp.value || '').trim();
            if (v !== '' && !isNaN(Number(v))) {
                sum += Number(v);
                hasAny = true;
            }
        });
        totalTd.textContent = hasAny ? String(sum) : '—';
    }

    function renderSoKetLiveWorkspace(r) {
        if (!r || !r.isGvcn) return;
        if (soKetNoiDungEditor) {
            soKetNoiDungEditor.innerHTML = r.noiDungHtml || '';
        }
        if (!soKetLiveTableWrap) return;
        const totalWeeks = Math.max(1, Math.min(5, parseInt(r.totalWeeksInMonth, 10) || 4));
        const rowsData = r.existingRows || {};
        const labels = r.rowLabels || {};
        const weeksMeta = Array.isArray(r.weeks) ? r.weeks : [];
        const esc = (s) => String(s ?? '').replace(/[&<>"']/g, m => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[m]));

        const headerCols = [];
        for (let w = 1; w <= totalWeeks; w++) {
            const wm = weeksMeta.find(x => x.weekInMonth === w);
            const stTag = wm
                ? (wm.isCompletedLbg || wm.isEnded
                    ? (wm.isFilled ? '<span class="sk-st-done" title="Đã xong LBG & đã điền">✓</span>' : '<span class="sk-st-miss" title="Đã xong LBG, chưa điền">!</span>')
                    : (wm.isCurrent ? '<span class="sk-st-cur" title="Đang học">⏳</span>' : ''))
                : '';
            const sub = wm ? `<div class="sk-th-sub">T.${wm.tuanHoc} ${stTag}</div>` : '';
            headerCols.push(`<th>Tuần ${w}${sub}</th>`);
        }

        const bodyRows = [];
        for (let m = 1; m <= 13; m++) {
            const rowObj = rowsData[m] || rowsData[String(m)] || {};
            const lbl = labels[m] || labels[String(m)] || SOKET_DEFAULT_LABELS[m] || `Mục ${m}`;
            const cells = [];
            for (let w = 1; w <= totalWeeks; w++) {
                const val = rowObj[`tuan-${w}`] != null ? String(rowObj[`tuan-${w}`]).trim() : '';
                if (m === 13) {
                    const opts = ['', 'Tốt', 'Khá', 'Đạt', 'Chưa đạt'];
                    if (val && !opts.includes(val)) opts.push(val);
                    cells.push(`<td><select class="sk-cell-input sk-select" data-muc="${m}" data-week="${w}">${opts.map(o => `<option value="${esc(o)}"${o === val ? ' selected' : ''}>${o ? esc(o) : '—'}</option>`).join('')}</select></td>`);
                } else {
                    cells.push(`<td><input type="text" inputmode="numeric" class="sk-cell-input" data-muc="${m}" data-week="${w}" value="${esc(val)}" placeholder="—"></td>`);
                }
            }
            const isPos = [7, 8, 9, 12, 13].includes(m);
            bodyRows.push(`<tr data-muc-id="${m}" class="${isPos ? 'sk-row-pos' : ''}">
                <td class="sk-lbl-cell">${esc(lbl)}</td>
                ${cells.join('')}
                <td class="sk-total-cell">—</td>
            </tr>`);
        }

        soKetLiveTableWrap.innerHTML = `<table class="soket-live-table">
            <thead>
                <tr>
                    <th class="sk-lbl-th">Chỉ tiêu</th>
                    ${headerCols.join('')}
                    <th>Tháng</th>
                </tr>
            </thead>
            <tbody>${bodyRows.join('')}</tbody>
        </table>`;

        soKetLiveTableWrap.querySelectorAll('tbody tr').forEach((tr) => {
            updateSoKetRowTotal(tr);
            tr.querySelectorAll('.sk-cell-input').forEach((el) => {
                el.addEventListener('input', () => updateSoKetRowTotal(tr));
                el.addEventListener('change', () => updateSoKetRowTotal(tr));
            });
        });
        renderSoKetClearWeekChips(totalWeeks, weeksMeta);
    }

    function collectSoKetTableRows() {
        const rows = {};
        if (!soKetLiveTableWrap) return rows;
        soKetLiveTableWrap.querySelectorAll('.sk-cell-input').forEach((el) => {
            const m = parseInt(el.getAttribute('data-muc') || '0', 10);
            const w = parseInt(el.getAttribute('data-week') || '0', 10);
            if (!m || !w) return;
            if (!rows[m]) rows[m] = { muc_id: String(m) };
            rows[m][`tuan-${w}`] = (el.value || '').trim();
        });
        return rows;
    }

    document.querySelectorAll('.soket-tool-btn[data-cmd]').forEach((btn) => {
        btn.addEventListener('click', () => {
            const cmd = btn.getAttribute('data-cmd');
            if (soKetNoiDungEditor && cmd) {
                soKetNoiDungEditor.focus();
                try { document.execCommand(cmd, false, null); } catch (_) {}
            }
        });
    });

    if (soKetInsertTplBtn && soKetNoiDungEditor) {
        soKetInsertTplBtn.addEventListener('click', () => {
            const thang = soKetLastStatus?.thang || parseInt(soKetThangEl?.value || '0', 10) || (new Date().getMonth() + 1);
            const totalW = Math.max(1, Math.min(5, soKetLastStatus?.totalWeeksInMonth || 4));
            const weeksList = Array.from({ length: totalW }, (_, i) => {
                const wm = (soKetLastStatus?.weeks || []).find(x => x.weekInMonth === i + 1);
                const dateInfo = wm ? ` (${wm.tuNgay} – ${wm.denNgay})` : '';
                return `<li><b>Tuần ${i + 1}${dateInfo}:</b> Ổn định nền nếp, kiểm tra bài cũ, theo dõi chuyên cần và sinh hoạt lớp cuối tuần.</li>`;
            }).join('');
            const tpl = `<p><b>I. KẾ HOẠCH CHUNG THÁNG ${thang}:</b></p><ul><li>Duy trì sĩ số, đi học đúng giờ, thực hiện tốt nội quy trường lớp.</li><li>Nâng cao chất lượng học tập, tăng cường truy bài đầu giờ và đôi bạn cùng tiến.</li></ul><p><b>II. KẾ HOẠCH CỤ THỂ TỪNG TUẦN:</b></p><ul>${weeksList}</ul><p><b>III. BIỆN PHÁP THỰC HIỆN:</b></p><ul><li>Phối hợp chặt chẽ với GVBM và phụ huynh học sinh trong quản lý nề nếp, học tập.</li></ul>`;
            if (soKetNoiDungEditor.innerText.trim().length > 0) {
                soKetNoiDungEditor.innerHTML += tpl;
            } else {
                soKetNoiDungEditor.innerHTML = tpl;
            }
            showToast(`Đã chèn khung Kế hoạch Tháng ${thang}`);
        });
    }

    if (soKetFillTableLocalBtn) {
        soKetFillTableLocalBtn.addEventListener('click', () => {
            if (!soKetLiveTableWrap) return;
            const cfg = collectSoKetConfig();
            const totalW = Math.max(1, Math.min(5, soKetLastStatus?.totalWeeksInMonth || 4));
            const tu = Math.max(1, Math.min(totalW, parseInt(cfg.tuTuan, 10) || 1));
            const den = Math.max(1, Math.min(totalW, parseInt(cfg.denTuan, 10) || totalW));
            const sW = Math.min(tu, den);
            const eW = Math.max(tu, den);
            const onlyEmpty = soKetOnlyEmptyEl ? soKetOnlyEmptyEl.checked : true;
            const rand = (a, b) => {
                const mn = Math.min(parseInt(a, 10) || 0, parseInt(b, 10) || 0);
                const mx = Math.max(parseInt(a, 10) || 0, parseInt(b, 10) || 0);
                return Math.floor(Math.random() * (mx - mn + 1)) + mn;
            };
            const genVal = (m) => {
                switch (m) {
                    case 1: return String(rand(cfg.min_di_muon, cfg.max_di_muon));
                    case 2: return String(rand(cfg.min_bo_tiet, cfg.max_bo_tiet));
                    case 3: return String(rand(cfg.min_chuan_bi, cfg.max_chuan_bi));
                    case 4: return String(rand(cfg.min_duoi_5, cfg.max_duoi_5));
                    case 5: return String(rand(cfg.min_yeu_kem, cfg.max_yeu_kem));
                    case 6: return String(rand(cfg.min_thai_do, cfg.max_thai_do));
                    case 7: return String(rand(cfg.min_diem_tot, cfg.max_diem_tot));
                    case 8: return String(rand(cfg.min_viec_tot, cfg.max_viec_tot));
                    case 9: return String(rand(cfg.min_khen, cfg.max_khen));
                    case 10: return String(rand(cfg.min_phe_binh, cfg.max_phe_binh));
                    case 11: return String(rand(cfg.min_tiet_trong, cfg.max_tiet_trong));
                    case 12: return String(rand(cfg.min_tu_quan, cfg.max_tu_quan));
                    case 13: return String(cfg.xepLoaiChung || 'Tốt');
                    default: return '';
                }
            };
            let filledCols = 0;
            for (let w = sW; w <= eW; w++) {
                if (onlyEmpty) {
                    const colInputs = Array.from(soKetLiveTableWrap.querySelectorAll(`.sk-cell-input[data-week="${w}"]`));
                    const nonEmpty = colInputs.filter(el => (el.value || '').trim() !== '').length;
                    if (nonEmpty >= 4) continue;
                }
                for (let m = 1; m <= 13; m++) {
                    const el = soKetLiveTableWrap.querySelector(`.sk-cell-input[data-muc="${m}"][data-week="${w}"]`);
                    if (el) el.value = genVal(m);
                }
                filledCols++;
            }
            soKetLiveTableWrap.querySelectorAll('tbody tr').forEach(updateSoKetRowTotal);
            if (filledCols === 0) {
                soKetStatus.textContent = 'ℹ️ Các tuần chọn đã có số liệu (bỏ tick "Chỉ điền tuần chưa có số liệu" nếu muốn điền đè).';
            } else {
                soKetStatus.textContent = `🎲 Đã điền thử ${filledCols} tuần vào bảng — xem lại rồi bấm "💾 Lưu Kế hoạch & Sơ kết".`;
                showToast(`Đã điền thử ${filledCols} tuần`);
            }
        });
    }

    if (soKetSaveFullBtn) {
        soKetSaveFullBtn.addEventListener('click', () => {
            if (!hasChromeRuntime) return;
            const thangVal = parseInt(soKetThangEl?.value || '0', 10) || (soKetLastStatus?.thang || 0);
            const rows = collectSoKetTableRows();
            const noiDungHtml = soKetNoiDungEditor ? soKetNoiDungEditor.innerHTML : '';
            soKetSaveFullBtn.disabled = true;
            soKetStatus.textContent = '💾 Đang lưu Kế hoạch tháng/tuần & Bảng Sơ kết lên vnEdu...';
            chrome.runtime.sendMessage({
                action: 'MOBILE_SOKET_SAVE_FULL',
                payload: { thang: thangVal, noiDungHtml, rows }
            }, (response) => {
                soKetSaveFullBtn.disabled = false;
                const r = response?.result || response;
                if (chrome.runtime.lastError || !r || !r.ok) {
                    const err = chrome.runtime.lastError?.message || r?.error || 'Lưu thất bại.';
                    soKetStatus.textContent = '❌ ' + err;
                    return;
                }
                soKetStatus.textContent = `✅ Đã lưu Kế hoạch & Bảng Sơ kết Tháng ${r.thang}${r.lopName ? ' • Lớp ' + r.lopName : ''} lên vnEdu!`;
                showToast(`Đã lưu Tháng ${r.thang}`);
                refreshSoKetStatusFromApi(true);
            });
        });
    }

    const SOKET_MONTH_ORDER = [8, 9, 10, 11, 12, 1, 2, 3, 4, 5, 6];
    const soKetPrevMonthBtn = document.getElementById('soKetPrevMonthBtn');
    const soKetNextMonthBtn = document.getElementById('soKetNextMonthBtn');
    const soKetMonthPills = document.getElementById('soKetMonthPills');
    const soKetAutoCompletedBtn = document.getElementById('soKetAutoCompletedBtn');
    const soKetToggleClearBtn = document.getElementById('soKetToggleClearBtn');
    const soKetClearBar = document.getElementById('soKetClearBar');
    const soKetClearWeekChips = document.getElementById('soKetClearWeekChips');
    const soKetClearPickPendingBtn = document.getElementById('soKetClearPickPendingBtn');
    const soKetClearPickAllBtn = document.getElementById('soKetClearPickAllBtn');
    const soKetClearLocalBtn = document.getElementById('soKetClearLocalBtn');
    const soKetClearSaveBtn = document.getElementById('soKetClearSaveBtn');

    function syncSoKetMonthPills(activeMonth) {
        const m = parseInt(activeMonth, 10) || 0;
        if (!soKetMonthPills) return;
        soKetMonthPills.querySelectorAll('.soket-month-pill').forEach((btn) => {
            const bm = parseInt(btn.getAttribute('data-month') || '0', 10);
            btn.classList.toggle('is-active', bm === m);
        });
    }

    function selectSoKetMonth(m) {
        const monthNum = parseInt(m, 10) || 0;
        if (!monthNum) return;
        if (soKetThangEl) soKetThangEl.value = String(monthNum);
        syncSoKetMonthPills(monthNum);
        refreshSoKetStatusFromApi(false);
    }

    if (soKetMonthPills) {
        soKetMonthPills.querySelectorAll('.soket-month-pill').forEach((btn) => {
            btn.addEventListener('click', () => {
                const m = parseInt(btn.getAttribute('data-month') || '0', 10);
                if (m) selectSoKetMonth(m);
            });
        });
    }

    const stepSoKetMonth = (delta) => {
        const cur = parseInt(soKetThangEl?.value || '0', 10) || (soKetLastStatus?.thang || (new Date().getMonth() + 1));
        const idx = SOKET_MONTH_ORDER.indexOf(cur);
        const baseIdx = idx >= 0 ? idx : 0;
        const nextIdx = (baseIdx + delta + SOKET_MONTH_ORDER.length) % SOKET_MONTH_ORDER.length;
        selectSoKetMonth(SOKET_MONTH_ORDER[nextIdx]);
    };
    if (soKetPrevMonthBtn) soKetPrevMonthBtn.addEventListener('click', () => stepSoKetMonth(-1));
    if (soKetNextMonthBtn) soKetNextMonthBtn.addEventListener('click', () => stepSoKetMonth(1));

    function renderSoKetClearWeekChips(totalWeeks, weeksMeta = []) {
        if (!soKetClearWeekChips) return;
        const maxW = Math.max(1, Math.min(5, parseInt(totalWeeks, 10) || 4));
        const chips = [];
        for (let w = 1; w <= maxW; w++) {
            const wm = (weeksMeta || []).find(x => x.weekInMonth === w);
            const pending = wm && !(wm.isCompletedLbg || wm.isEnded);
            const tag = wm ? ` (T.${wm.tuanHoc}${pending ? ' • chưa xong' : ''})` : '';
            chips.push(`<button type="button" class="soket-clear-chip${pending ? ' is-selected' : ''}" data-clear-week="${w}" data-pending="${pending ? '1' : '0'}">Tuần ${w}${tag}</button>`);
        }
        soKetClearWeekChips.innerHTML = chips.join('');
        soKetClearWeekChips.querySelectorAll('.soket-clear-chip').forEach((chip) => {
            chip.addEventListener('click', () => chip.classList.toggle('is-selected'));
        });
    }

    function getSelectedClearWeeks() {
        if (!soKetClearWeekChips) return [];
        return Array.from(soKetClearWeekChips.querySelectorAll('.soket-clear-chip.is-selected'))
            .map(el => parseInt(el.getAttribute('data-clear-week') || '0', 10))
            .filter(n => n >= 1 && n <= 5);
    }

    function clearSelectedWeeksInTable(weeksToClear) {
        if (!soKetLiveTableWrap || !weeksToClear.length) return 0;
        let clearedCells = 0;
        weeksToClear.forEach((w) => {
            soKetLiveTableWrap.querySelectorAll(`.sk-cell-input[data-week="${w}"]`).forEach((el) => {
                if ((el.value || '').trim() !== '') clearedCells++;
                el.value = '';
            });
        });
        soKetLiveTableWrap.querySelectorAll('tbody tr').forEach(updateSoKetRowTotal);
        return clearedCells;
    }

    if (soKetToggleClearBtn && soKetClearBar) {
        soKetToggleClearBtn.addEventListener('click', () => {
            const willShow = soKetClearBar.style.display === 'none' || !soKetClearBar.style.display;
            soKetClearBar.style.display = willShow ? 'block' : 'none';
            if (willShow && soKetClearWeekChips && !soKetClearWeekChips.children.length) {
                renderSoKetClearWeekChips(soKetLastStatus?.totalWeeksInMonth || 4, soKetLastStatus?.weeks || []);
            }
        });
    }

    if (soKetClearPickAllBtn && soKetClearWeekChips) {
        soKetClearPickAllBtn.addEventListener('click', () => {
            const all = Array.from(soKetClearWeekChips.querySelectorAll('.soket-clear-chip'));
            const allSel = all.every(el => el.classList.contains('is-selected'));
            all.forEach(el => el.classList.toggle('is-selected', !allSel));
        });
    }

    if (soKetClearPickPendingBtn && soKetClearWeekChips) {
        soKetClearPickPendingBtn.addEventListener('click', () => {
            soKetClearWeekChips.querySelectorAll('.soket-clear-chip').forEach((el) => {
                el.classList.toggle('is-selected', el.getAttribute('data-pending') === '1');
            });
        });
    }

    if (soKetClearLocalBtn) {
        soKetClearLocalBtn.addEventListener('click', () => {
            const wks = getSelectedClearWeeks();
            if (!wks.length) {
                showToast('Hãy chọn ít nhất 1 tuần để xoá!', true);
                return;
            }
            const cnt = clearSelectedWeeksInTable(wks);
            const label = wks.map(w => `Tuần ${w}`).join(', ');
            soKetStatus.textContent = `🧹 Đã xoá ${label} trên bảng (${cnt} ô). Bấm "💾 Lưu Kế hoạch & Sơ kết" để cập nhật lên vnEdu.`;
            showToast(`Đã xoá ${label} trên bảng`);
        });
    }

    if (soKetClearSaveBtn) {
        soKetClearSaveBtn.addEventListener('click', () => {
            if (!hasChromeRuntime) return;
            const wks = getSelectedClearWeeks();
            if (!wks.length) {
                showToast('Hãy chọn ít nhất 1 tuần để xoá!', true);
                return;
            }
            const label = wks.map(w => `Tuần ${w}`).join(', ');
            const thangVal = parseInt(soKetThangEl?.value || '0', 10) || (soKetLastStatus?.thang || 0);
            if (!confirm(`Xoá sạch dữ liệu bảng Sơ kết ${label} của Tháng ${thangVal} trên vnEdu?\n(Nội dung Kế hoạch tháng/tuần vẫn được giữ nguyên)`)) {
                return;
            }
            clearSelectedWeeksInTable(wks);
            const rows = collectSoKetTableRows();
            const noiDungHtml = soKetNoiDungEditor ? soKetNoiDungEditor.innerHTML : '';
            soKetClearSaveBtn.disabled = true;
            soKetStatus.textContent = `🗑️ Đang xoá dữ liệu ${label} (Tháng ${thangVal}) trên vnEdu...`;
            chrome.runtime.sendMessage({
                action: 'MOBILE_SOKET_SAVE_FULL',
                payload: { thang: thangVal, noiDungHtml, rows }
            }, (response) => {
                soKetClearSaveBtn.disabled = false;
                const r = response?.result || response;
                if (chrome.runtime.lastError || !r || !r.ok) {
                    const err = chrome.runtime.lastError?.message || r?.error || 'Xoá dữ liệu tuần thất bại.';
                    soKetStatus.textContent = '❌ ' + err;
                    return;
                }
                if (soKetClearBar) soKetClearBar.style.display = 'none';
                soKetStatus.textContent = `✅ Đã xoá dữ liệu ${label} (Tháng ${r.thang}${r.lopName ? ' • Lớp ' + r.lopName : ''}) lên vnEdu!`;
                showToast(`Đã xoá ${label} (Tháng ${r.thang})`);
                refreshSoKetStatusFromApi(true);
            });
        });
    }

    if (soKetAutoCompletedBtn) {
        soKetAutoCompletedBtn.addEventListener('click', async () => {
            if (!hasChromeRuntime) return;
            await saveSoKetConfig();
            const cfgNow = collectSoKetConfig();
            const thangVal = parseInt(soKetThangEl?.value || '0', 10) || (soKetLastStatus?.thang || 0);
            const onlyEmpty = soKetOnlyEmptyEl ? soKetOnlyEmptyEl.checked : true;
            soKetAutoCompletedBtn.disabled = true;
            soKetStatus.textContent = `⚡ Đang kiểm tra các tuần đã hoàn thiện (xong các môn theo LBG) của Tháng ${thangVal || 'hiện tại'}...`;
            chrome.runtime.sendMessage({
                action: 'MOBILE_SOKET_AUTO_FILL',
                payload: {
                    thang: thangVal,
                    onlyEndedMissing: true,
                    onlyEmpty,
                    config: cfgNow
                }
            }, (response) => {
                soKetAutoCompletedBtn.disabled = false;
                const r = response?.result || response;
                if (chrome.runtime.lastError || !r || !r.ok) {
                    const errMsg = chrome.runtime.lastError?.message || r?.error || 'Không thể tự điền tuần đã hoàn thiện.';
                    soKetStatus.textContent = '❌ ' + errMsg;
                    return;
                }
                if (r.skipped) {
                    soKetStatus.textContent = `ℹ️ Tháng ${r.thang}: Không có tuần đã hoàn thiện (xong LBG) nào cần điền thêm.`;
                    showToast(`Không có tuần đã xong cần điền (Tháng ${r.thang})`);
                    return;
                }
                const wks = (r.filledWeeks || []).map(w => `Tuần ${w}`).join(', ');
                soKetStatus.textContent = `✅ Đã tự điền & lưu ${wks} (tuần đã hoàn thiện theo LBG • Tháng ${r.thang}${r.lopName ? ' • ' + r.lopName : ''})!`;
                showToast(`Đã điền tuần xong LBG: ${wks}`);
                refreshSoKetStatusFromApi(true);
            });
        });
    }

    if (soKetCheckBtn) {
        soKetCheckBtn.addEventListener('click', () => refreshSoKetStatusFromApi(false));
    }
    if (soKetThangEl) {
        soKetThangEl.addEventListener('change', () => {
            syncSoKetMonthPills(soKetThangEl.value);
            refreshSoKetStatusFromApi(false);
        });
    }
    // Tự kiểm tra trạng thái khi mở panel
    setTimeout(() => refreshSoKetStatusFromApi(true), 900);

    soKetBtn.addEventListener('click', async () => {
        await saveSoKetConfig();
        const cfgNow = collectSoKetConfig();
        const thangVal = parseInt(soKetThangEl?.value || '0', 10) || (soKetLastStatus?.thang || 0);
        const onlyEmpty = soKetOnlyEmptyEl ? soKetOnlyEmptyEl.checked : true;
        soKetBtn.disabled = true;
        soKetStatus.textContent = '🔄 Đang đọc Kế hoạch tháng & tự điền bảng Sơ kết (giữ nguyên nội dung khác)...';
        if (hasChromeRuntime) {
            chrome.runtime.sendMessage({
                action: 'MOBILE_SOKET_AUTO_FILL',
                payload: {
                    thang: thangVal,
                    onlyEmpty,
                    config: cfgNow
                }
            }, (response) => {
                soKetBtn.disabled = false;
                const r = response?.result || response;
                if (chrome.runtime.lastError || !r || !r.ok) {
                    const errMsg = chrome.runtime.lastError?.message || r?.error || 'Không thể lưu Sơ kết qua API.';
                    soKetStatus.textContent = '❌ ' + errMsg;
                    return;
                }
                if (r.skipped) {
                    soKetStatus.textContent = 'ℹ️ ' + (r.msg || 'Các tuần được chọn đều đã có dữ liệu (bỏ tick "Chỉ điền tuần trống" nếu muốn ghi đè).');
                    return;
                }
                const wks = (r.filledWeeks || []).map(w => `Tuần ${w}`).join(', ');
                soKetStatus.textContent = `✅ Đã điền & lưu ${r.countFilled} ô (${wks} - Tháng ${r.thang}/${r.totalWeeksInMonth} tuần LBG${r.lopName ? ' • ' + r.lopName : ''})! Đã giữ nguyên toàn bộ Kế hoạch chung.`;
                showToast(`Đã lưu Sơ kết ${wks} (Tháng ${r.thang})`);
                refreshSoKetStatusFromApi(true);
            });
        } else {
            soKetBtn.disabled = false;
        }
    });

    // ==================== MODULE 3: UP GIÁO ÁN ====================
    const upGaEnabledToggle = document.getElementById('upGaEnabledToggle');
    const loaiGiaoAnInput = document.getElementById('loaiGiaoAn');
    const toChuyenMonInput = document.getElementById('toChuyenMon');
    const doLechTuanInput = document.getElementById('doLechTuan');
    const upgaTableBody = document.getElementById('upga-table-body');
    const upGaAddRowBtn = document.getElementById('upGaAddRowBtn');
    const upGaSyncHocKy = document.getElementById('upGaSyncHocKy');
    const syncUpGaFromLbgBtn = document.getElementById('syncUpGaFromLbgBtn');
    const upGaSaveBtn = document.getElementById('upGaSaveBtn');
    const upGaStatus = document.getElementById('upGaStatus');

    function renumberUpGaRows() {
        Array.from(upgaTableBody.rows).forEach((tr, idx) => {
            const sttCell = tr.querySelector('.stt-cell');
            if (sttCell) sttCell.textContent = String(idx + 1);
        });
    }

    function createUpGaRow(rowData = {}, index = 0) {
        const tr = document.createElement('tr');
        tr.innerHTML = `
            <td class="stt-cell" style="color:#64748b;font-weight:600;">${index + 1}</td>
            <td><input type="text" class="mon" value="${escapeAttr(rowData.mon)}" placeholder="Tin học"></td>
            <td><input type="text" class="phan-mon" value="${escapeAttr(rowData.phanMon)}" placeholder=""></td>
            <td><input type="text" class="khoi" value="${escapeAttr(rowData.khoi)}" placeholder="7"></td>
            <td><input type="text" class="lop-day" value="${escapeAttr(rowData.lopDay)}" placeholder="7A1,7A2"></td>
            <td><input type="text" class="so-tiet" value="${escapeAttr(rowData.soTiet)}" placeholder="2"></td>
            <td><button type="button" class="del-row-btn" title="Xóa dòng này">✕</button></td>
        `;

        tr.querySelector('.del-row-btn').addEventListener('click', () => {
            if (upgaTableBody.rows.length > 1) {
                tr.remove();
                renumberUpGaRows();
            } else {
                tr.querySelectorAll('input').forEach(inp => inp.value = '');
            }
            saveUpGaData(false);
        });
        return tr;
    }

    function renderUpGaRows(rowsArray) {
        const count = Math.max(Array.isArray(rowsArray) ? rowsArray.length : 0, 20);
        upgaTableBody.innerHTML = '';
        for (let i = 0; i < count; i++) {
            upgaTableBody.appendChild(createUpGaRow(rowsArray?.[i] || {}, i));
        }
    }

    function collectUpGaState() {
        const vneduConfig = {
            loaiGiaoAn: loaiGiaoAnInput.value,
            toChuyenMon: toChuyenMonInput.value,
            doLechTuan: doLechTuanInput.value
        };

        const vneduRows = Array.from(upgaTableBody.rows).map(row => ({
            mon: row.querySelector('.mon').value,
            phanMon: row.querySelector('.phan-mon').value,
            khoi: row.querySelector('.khoi').value,
            lopDay: row.querySelector('.lop-day').value,
            soTiet: row.querySelector('.so-tiet').value
        }));

        return {
            vneduConfig,
            vneduRows,
            upGaEnabled: upGaEnabledToggle.checked
        };
    }

    async function saveUpGaData(showBanner = false) {
        await storageSet(collectUpGaState());
        if (showBanner) {
            upGaStatus.textContent = '✅ Đã lưu thông tin Giáo án thành công!';
            showToast('Đã lưu cấu hình Giáo án');
            setTimeout(() => {
                upGaStatus.textContent = 'Sẵn sàng — Dữ liệu tự động lưu khi bạn chỉnh sửa.';
            }, 2500);
        }
    }

    const lbgSyncSummary = document.getElementById('lbgSyncSummary');
    const lbgViewerModal = document.getElementById('lbgViewerModal');
    const closeLbgModalBtn = document.getElementById('closeLbgModalBtn');
    const lbgModalTitle = document.getElementById('lbgModalTitle');
    const lbgModalMeta = document.getElementById('lbgModalMeta');
    const lbgModalParsedBody = document.getElementById('lbgModalParsedBody');
    const lbgModalRawBody = document.getElementById('lbgModalRawBody');
    const lbgModalApplyBtn = document.getElementById('lbgModalApplyBtn');
    const lbgModalCopyJsonBtn = document.getElementById('lbgModalCopyJsonBtn');
    let cachedLbgSyncMeta = null;

    function escHtmlLbg(s) {
        return String(s ?? '').replace(/[&<>"']/g, m => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[m]));
    }

    function renderLbgSyncBadge(meta) {
        cachedLbgSyncMeta = meta || null;
        if (!lbgSyncSummary) return;
        lbgSyncSummary.classList.remove('ok', 'warn', 'err');
        if (!meta) {
            lbgSyncSummary.textContent = '📅 LBG: Chưa tải — Bấm "Lấy từ LBG" hoặc F5 trang vnEdu';
            return;
        }
        if (meta.status === 'loading') {
            lbgSyncSummary.textContent = `⏳ ${meta.message || 'Đang tải Lịch báo giảng...'}`;
            return;
        }
        if (meta.status === 'ok') {
            lbgSyncSummary.classList.add('ok');
            const _hkDisp1 = String(meta.hocKy || 'ALL').toUpperCase() === 'ALL' ? 'Cả năm' : `HK${meta.hocKy}`; lbgSyncSummary.textContent = `✅ LBG ${_hkDisp1}: ${meta.assignmentCount || 0} môn/khối (${meta.totalRawRows || 0} dòng gốc, ${meta.format || ''}) — Bấm xem`;
            return;
        }
        if (meta.status === 'empty') {
            lbgSyncSummary.classList.add('warn');
            const _hkDisp2 = String(meta.hocKy || 'ALL').toUpperCase() === 'ALL' ? 'Cả năm' : `HK${meta.hocKy}`; lbgSyncSummary.textContent = `⚠️ LBG ${_hkDisp2}: 0 phân công (${meta.totalRawRows || 0} dòng gốc) — Bấm xem chi tiết`;
            return;
        }
        lbgSyncSummary.classList.add('err');
        lbgSyncSummary.textContent = `❌ Lỗi LBG: ${meta.message || 'Không tải được'} — Bấm xem`;
    }

    function openLbgViewerModal() {
        if (!lbgViewerModal) return;
        const m = cachedLbgSyncMeta;
        if (!m) {
            lbgModalTitle.textContent = '📅 Chi tiết Lịch báo giảng';
            lbgModalMeta.innerHTML = 'Chưa có dữ liệu Lịch báo giảng nào được tải. Hãy bấm nút <b>🔄 Lấy từ LBG</b> hoặc tải lại trang vnEdu (F5).';
            lbgModalParsedBody.innerHTML = '<tr><td colspan="5" style="text-align:center;color:#94a3b8;">Trống</td></tr>';
            lbgModalRawBody.innerHTML = '<tr><td style="text-align:center;color:#94a3b8;">Trống</td></tr>';
        } else {
            const _hkDisp3 = String(m.hocKy || 'ALL').toUpperCase() === 'ALL' ? 'Cả năm' : `HK${m.hocKy}`; lbgModalTitle.textContent = `📅 Chi tiết Lịch báo giảng ${_hkDisp3} (${m.updatedAt || ''})`;
            lbgModalMeta.innerHTML =
                `<b>Trạng thái:</b> ${escHtmlLbg(m.message || m.status)}<br>` +
                `<b>ID GV:</b> <code>${escHtmlLbg(m.gvId || '—')}</code> | <b>Năm học:</b> ${escHtmlLbg(m.year || '—')} | ` +
                `<b>HTTP:</b> ${escHtmlLbg(m.httpStatus || '—')} | <b>Định dạng:</b> ${escHtmlLbg(m.format || '—')} | <b>Dung lượng:</b> ${escHtmlLbg(m.bytes || 0)} bytes`;

            const rows = Array.isArray(m.assignments) ? m.assignments : [];
            if (rows.length > 0) {
                lbgModalParsedBody.innerHTML = rows.map(r =>
                    `<tr><td><b>${escHtmlLbg(r.mon)}</b></td><td>${escHtmlLbg(r.phanMon)}</td><td style="text-align:center;">${escHtmlLbg(r.khoi)}</td><td>${escHtmlLbg(r.lopDay)}</td><td style="text-align:center;">${escHtmlLbg(r.soTiet)}</td></tr>`
                ).join('');
            } else {
                lbgModalParsedBody.innerHTML = '<tr><td colspan="5" style="text-align:center;color:#b45309;">Chưa trích được dòng phân công nào (xem dữ liệu gốc bên dưới)</td></tr>';
            }

            const raw = Array.isArray(m.rawPreview) ? m.rawPreview : [];
            if (raw.length > 0) {
                lbgModalRawBody.innerHTML = raw.map((r, i) =>
                    `<tr><td style="background:#f8fafc;color:#64748b;">${i + 1}</td>${r.slice(0, 12).map(c => `<td>${escHtmlLbg(c)}</td>`).join('')}</tr>`
                ).join('');
            } else {
                lbgModalRawBody.innerHTML = '<tr><td style="text-align:center;color:#94a3b8;">Không có dòng dữ liệu gốc</td></tr>';
            }
        }
        lbgViewerModal.style.display = 'flex';
    }

    if (lbgSyncSummary) lbgSyncSummary.addEventListener('click', openLbgViewerModal);
    if (closeLbgModalBtn) closeLbgModalBtn.addEventListener('click', () => { lbgViewerModal.style.display = 'none'; });
    if (lbgViewerModal) lbgViewerModal.addEventListener('click', (e) => { if (e.target === lbgViewerModal) lbgViewerModal.style.display = 'none'; });

    if (lbgModalApplyBtn) {
        lbgModalApplyBtn.addEventListener('click', async () => {
            const rows = cachedLbgSyncMeta?.assignments || [];
            if (!rows.length) {
                showToast('⚠️ Chưa có dữ liệu phân công từ LBG để áp dụng', true);
                return;
            }
            renderUpGaRows(rows);
            await saveUpGaData(false);
            upGaStatus.textContent = `✅ Đã áp dụng ${rows.length} dòng phân công từ LBG vào bảng Giáo án!`;
            showToast(`✅ Đã áp dụng ${rows.length} dòng từ LBG`);
            lbgViewerModal.style.display = 'none';
        });
    }

    if (lbgModalCopyJsonBtn) {
        lbgModalCopyJsonBtn.addEventListener('click', () => {
            const txt = JSON.stringify(cachedLbgSyncMeta || {}, null, 2);
            navigator.clipboard?.writeText(txt).then(() => showToast('📋 Đã copy JSON chi tiết LBG!'));
        });
    }

    if (syncUpGaFromLbgBtn) {
        syncUpGaFromLbgBtn.addEventListener('click', () => {
            const hk = upGaSyncHocKy ? upGaSyncHocKy.value : '1';
            syncUpGaFromLbgBtn.disabled = true;
            syncUpGaFromLbgBtn.textContent = '⏳ Đang lấy...';
            upGaStatus.textContent = `🔄 Đang tải Lịch báo giảng HK${hk} từ vnEdu...`;
            if (hasChromeRuntime) {
                chrome.runtime.sendMessage({ action: 'SYNC_UPGA_FROM_LBG', hocKy: hk }, (response) => {
                    syncUpGaFromLbgBtn.disabled = false;
                    syncUpGaFromLbgBtn.textContent = '🔄 Lấy từ LBG';
                    if (chrome.runtime.lastError || !response || !response.success) {
                        const msg = chrome.runtime.lastError?.message || response?.error || 'Không thể kết nối tab vnEdu';
                        upGaStatus.textContent = '❌ ' + msg;
                        showToast('❌ ' + msg, true);
                        return;
                    }
                    const r = response.result;
                    if (r && r.ok) {
                        upGaStatus.textContent = `✅ Đã đồng bộ ${r.count} dòng phân công từ Lịch báo giảng HK${r.hocKy}!`;
                        showToast(`✅ Đã lấy ${r.count} dòng từ LBG HK${r.hocKy}`);
                    } else {
                        const err = r?.error || 'Không lấy được dữ liệu Lịch báo giảng';
                        upGaStatus.textContent = '⚠️ ' + err;
                        showToast('⚠️ ' + err, true);
                    }
                });
            } else {
                syncUpGaFromLbgBtn.disabled = false;
                syncUpGaFromLbgBtn.textContent = '🔄 Lấy từ LBG';
            }
        });
    }

    upGaAddRowBtn.addEventListener('click', () => {
        const newRow = createUpGaRow({}, upgaTableBody.rows.length);
        upgaTableBody.appendChild(newRow);
        newRow.querySelector('.mon')?.focus();
        saveUpGaData(false);
    });

    upGaSaveBtn.addEventListener('click', () => saveUpGaData(true));
    [loaiGiaoAnInput, toChuyenMonInput, doLechTuanInput].forEach(el => {
        el.addEventListener('input', () => saveUpGaData(false));
    });
    upgaTableBody.addEventListener('input', () => saveUpGaData(false));
    upGaEnabledToggle.addEventListener('change', () => {
        saveUpGaData(false);
        showToast(upGaEnabledToggle.checked ? 'Đã bật kéo thả Giáo án' : 'Đã tắt kéo thả Giáo án');
    });

    // ==================== MODULE 4: XUẤT LỊCH BÁO GIẢNG ====================
    const lbgAutoEnabled = document.getElementById('lbgAutoEnabled');
    const lbgChucVuBGH = document.getElementById('lbgChucVuBGH');
    const lbgTenBGH = document.getElementById('lbgTenBGH');
    const lbgChucVuTCM = document.getElementById('lbgChucVuTCM');
    const lbgTenTCM = document.getElementById('lbgTenTCM');
    const lbgFillNowBtn = document.getElementById('lbgFillNowBtn');
    const lbgResetBtn = document.getElementById('lbgResetBtn');
    const lbgStatus = document.getElementById('lbgStatus');
    const lbgKetChuyenTuan = document.getElementById('lbgKetChuyenTuan');
    const lbgKetChuyenNgay = document.getElementById('lbgKetChuyenNgay');
    const lbgFolderTree = document.getElementById('lbgFolderTree');
    const lbgSelectedFolderBar = document.getElementById('lbgSelectedFolderBar');
    const lbgFolderSearch = document.getElementById('lbgFolderSearch');
    const lbgFolderPickerBody = document.getElementById('lbgFolderPickerBody');
    const lbgFolderTreeLabel = document.getElementById('lbgFolderTreeLabel');
    const lbgOpenFolderBtn = document.getElementById('lbgOpenFolderBtn');
    const lbgLoadFoldersBtn = document.getElementById('lbgLoadFoldersBtn');
    const lbgKetChuyenBtn = document.getElementById('lbgKetChuyenBtn');
    const lbgCheckApprovalBtn = document.getElementById('lbgCheckApprovalBtn');
    const lbgApprovalBanner = document.getElementById('lbgApprovalBanner');

    const LBG_CHECKBOX_MAP = [
        { id: 'lbg_cb_bo_buoi', label: 'Bỏ các các buổi không có tiết', defaultVal: true },
        { id: 'lbg_cb_an_phan_mon', label: 'Ẩn cột phân môn', defaultVal: false },
        { id: 'lbg_cb_gv_ky', label: 'Hiển thị phần Giáo viên ký', defaultVal: true },
        { id: 'lbg_cb_tcm_ky', label: 'Hiển thị phần TCM ký', defaultVal: true },
        { id: 'lbg_cb_ld_ky', label: 'Hiển thị phần Lãnh đạo ký', defaultVal: true },
        { id: 'lbg_cb_nx_tcm', label: 'Hiển thị phần nhận xét của Tổ chuyên môn', defaultVal: true },
        { id: 'lbg_cb_nx_ld', label: 'Hiển thị phần nhận xét của Lãnh đạo', defaultVal: true }
    ];

    const lbgDefaults = {
        autoEnabled: true,
        chucVuBGH: 'Phó Hiệu trưởng',
        tenBGH: 'Nguyễn Văn Khang',
        chucVuTCM: 'Tổ trưởng chuyên môn',
        tenTCM: 'Nguyễn Văn Ngọc',
        checkboxes: Object.fromEntries(LBG_CHECKBOX_MAP.map(item => [item.label, item.defaultVal]))
    };

    function applyLbgConfig(cfg) {
        const merged = cfg || lbgDefaults;
        lbgAutoEnabled.checked = merged.autoEnabled !== false;
        lbgChucVuBGH.value = merged.chucVuBGH !== undefined ? merged.chucVuBGH : lbgDefaults.chucVuBGH;
        lbgTenBGH.value = merged.tenBGH !== undefined ? merged.tenBGH : lbgDefaults.tenBGH;
        lbgChucVuTCM.value = merged.chucVuTCM !== undefined ? merged.chucVuTCM : lbgDefaults.chucVuTCM;
        lbgTenTCM.value = merged.tenTCM !== undefined ? merged.tenTCM : lbgDefaults.tenTCM;

        const cbs = merged.checkboxes || {};
        LBG_CHECKBOX_MAP.forEach(item => {
            const el = document.getElementById(item.id);
            if (el) {
                el.checked = cbs[item.label] !== undefined ? Boolean(cbs[item.label]) : item.defaultVal;
            }
        });
        if (lbgKetChuyenTuan && merged.ketChuyenTuan) {
            lbgKetChuyenTuan.value = String(merged.ketChuyenTuan);
            syncLbgKetChuyenDateForWeek(merged.ketChuyenTuan);
        }
        if (merged.ketChuyenFolderId) {
            selectedKySoFolderId = String(merged.ketChuyenFolderId);
            selectedKySoFolderPath = String(merged.ketChuyenFolderPath || '');
            updateSelectedKySoFolderBar();
        }
        if (typeof setKySoTreeCollapsed === 'function') {
            setKySoTreeCollapsed(merged.ketChuyenTreeCollapsed === true, false);
        }
    }

    function collectLbgConfig() {
        const checkboxes = {};
        LBG_CHECKBOX_MAP.forEach(item => {
            const el = document.getElementById(item.id);
            checkboxes[item.label] = el ? el.checked : item.defaultVal;
        });

        return {
            autoEnabled: lbgAutoEnabled.checked,
            chucVuBGH: lbgChucVuBGH.value.trim(),
            tenBGH: lbgTenBGH.value.trim(),
            chucVuTCM: lbgChucVuTCM.value.trim(),
            tenTCM: lbgTenTCM.value.trim(),
            ketChuyenTuan: lbgKetChuyenTuan ? lbgKetChuyenTuan.value : '',
            ketChuyenFolderId: selectedKySoFolderId || '',
            ketChuyenFolderPath: selectedKySoFolderPath || '',
            ketChuyenTreeCollapsed: isKySoTreeCollapsed === true,
            checkboxes
        };
    }

    function saveLbgConfig() {
        return storageSet({ lbgConfig: collectLbgConfig() });
    }

    lbgAutoEnabled.addEventListener('change', async () => {
        await saveLbgConfig();
        const isOn = lbgAutoEnabled.checked;
        lbgStatus.textContent = isOn
            ? '✅ Đang BẬT tự động điền khi mở cửa sổ "Xuất lịch báo giảng".'
            : '⏸️ Đã TẮT tự động điền. Bạn vẫn có thể bấm nút "Điền ngay" bên trên.';
        showToast(isOn ? 'Đã bật tự động Lịch BG' : 'Đã tắt tự động Lịch BG');
    });

    [lbgChucVuBGH, lbgTenBGH, lbgChucVuTCM, lbgTenTCM].forEach(el => {
        el.addEventListener('input', saveLbgConfig);
    });

    LBG_CHECKBOX_MAP.forEach(item => {
        const el = document.getElementById(item.id);
        if (el) el.addEventListener('change', saveLbgConfig);
    });


    // --- Kết chuyển Lịch báo giảng (Cây thư mục + / - tự tải theo cấp) ---
    let cachedSchoolWeeksForLbg = [];
    let selectedKySoFolderId = '';
    let selectedKySoFolderPath = '';
    let kySoRootIds = [];
    const kySoNodeMap = new Map(); // id -> { id, name, path, leaf, loaded, expanded, loading, childIds: [] }
    let hasAutoLoadedKySoRoot = false;
    let isKySoTreeCollapsed = false;

    function setKySoTreeCollapsed(collapsed, save = false) {
        isKySoTreeCollapsed = collapsed === true;
        if (lbgFolderPickerBody) {
            lbgFolderPickerBody.style.display = isKySoTreeCollapsed ? 'none' : '';
        }
        if (lbgFolderTreeLabel) {
            lbgFolderTreeLabel.innerHTML = isKySoTreeCollapsed
                ? 'Cây thư mục kết chuyển <span style="font-weight:600;color:#2563eb;">(đang thu gọn — bấm để mở)</span>'
                : 'Cây thư mục kết chuyển <span style="font-weight:500;color:#64748b;">(bấm để thu gọn)</span>';
        }
        if (save) saveLbgConfig();
    }

    let cachedLbgApprovalStatus = null;
    let hasAutoCheckedLbgApproval = false;

    function renderLbgKetChuyenWeekOptions(preferredWeek = '') {
        if (!lbgKetChuyenTuan) return;
        const curVal = String(preferredWeek || lbgKetChuyenTuan.value || '');
        const statusMap = cachedLbgApprovalStatus?.weekStatusMap || {};
        lbgKetChuyenTuan.innerHTML = Array.from({ length: 40 }, (_, i) => {
            const w = i + 1;
            const st = statusMap[w];
            let suffix = '';
            if (st?.bghApproved) suffix = ' — ✅ BGH đã duyệt';
            else if (st?.tcmApproved) suffix = ' — 🟡 TCM đã duyệt';
            else if (st) suffix = ' — ⏳ Chưa duyệt';
            return `<option value="${w}">Tuần ${w}${suffix}</option>`;
        }).join('');
        if (curVal && Array.from(lbgKetChuyenTuan.options).some(o => o.value === curVal)) {
            lbgKetChuyenTuan.value = curVal;
        }
    }

    function applyLbgApprovalStatusUI(res, autoSelectApproved = false) {
        cachedLbgApprovalStatus = res || null;
        renderLbgKetChuyenWeekOptions();
        if (!lbgApprovalBanner) return;
        if (!res || !res.ok) {
            lbgApprovalBanner.textContent = '⏳ Chưa có thông tin duyệt LBG từ BGH (tự động kiểm tra khi mở).';
            lbgApprovalBanner.style.color = '#475569';
            lbgApprovalBanner.style.background = '#f8fafc';
            lbgApprovalBanner.style.borderColor = '#e2e8f0';
            return;
        }
        if (res.maxBghWeek > 0) {
            const bghNote = String(res.weekStatusMap?.[res.maxBghWeek]?.bghComment || '').trim();
            const noteHint = bghNote ? ` ("${bghNote.slice(0, 36)}${bghNote.length > 36 ? '…' : ''}")` : '';
            const baseTxt = `✅ BGH đã duyệt tới: Tuần ${res.maxBghWeek}${noteHint}${res.maxTcmWeek > res.maxBghWeek ? ` (TCM: Tuần ${res.maxTcmWeek})` : ''}`;
            const hasFolderCheck = res.transferredWeeksChecked === true;
            const maxTr = Number(res.maxTransferredWeek) || 0;
            const missingList = Array.isArray(res.missingTransferWeeks) ? res.missingTransferWeeks : [];
            if (hasFolderCheck && maxTr < res.maxBghWeek) {
                const missHint = missingList.length > 0 && missingList.length <= 4
                    ? `thiếu Tuần ${missingList.join(', ')}`
                    : `mới kết chuyển tới Tuần ${maxTr}`;
                lbgApprovalBanner.textContent = `${baseTxt} • ⚠️ Chưa kết chuyển đủ (${missHint}!)`;
                lbgApprovalBanner.style.color = '#b45309';
                lbgApprovalBanner.style.background = '#fffbeb';
                lbgApprovalBanner.style.borderColor = '#f59e0b';
                if (autoSelectApproved && lbgKetChuyenTuan) {
                    const nextMissing = missingList.length > 0 ? missingList[missingList.length - 1] : res.maxBghWeek;
                    lbgKetChuyenTuan.value = String(nextMissing);
                    syncLbgKetChuyenDateForWeek(nextMissing);
                }
            } else if (hasFolderCheck && maxTr >= res.maxBghWeek) {
                lbgApprovalBanner.textContent = `${baseTxt} • 📁 Đã kết chuyển đủ (tới Tuần ${maxTr})`;
                lbgApprovalBanner.style.color = '#047857';
                lbgApprovalBanner.style.background = '#ecfdf5';
                lbgApprovalBanner.style.borderColor = '#a7f3d0';
                if (autoSelectApproved && lbgKetChuyenTuan) {
                    lbgKetChuyenTuan.value = String(res.maxBghWeek);
                    syncLbgKetChuyenDateForWeek(res.maxBghWeek);
                }
            } else {
                lbgApprovalBanner.textContent = baseTxt;
                lbgApprovalBanner.style.color = '#047857';
                lbgApprovalBanner.style.background = '#ecfdf5';
                lbgApprovalBanner.style.borderColor = '#a7f3d0';
                if (autoSelectApproved && lbgKetChuyenTuan) {
                    lbgKetChuyenTuan.value = String(res.maxBghWeek);
                    syncLbgKetChuyenDateForWeek(res.maxBghWeek);
                }
            }
        } else if (res.maxTcmWeek > 0) {
            lbgApprovalBanner.textContent = `🟡 TCM đã duyệt tới Tuần ${res.maxTcmWeek} — BGH chưa duyệt tuần nào (đã kiểm tra 1→${res.maxCheckedWeek})`;
            lbgApprovalBanner.style.color = '#b45309';
            lbgApprovalBanner.style.background = '#fffbeb';
            lbgApprovalBanner.style.borderColor = '#fde68a';
        } else {
            lbgApprovalBanner.textContent = `⏳ Chưa ghi nhận tuần nào BGH đã duyệt (đã kiểm tra Tuần 1→${res.maxCheckedWeek})`;
            lbgApprovalBanner.style.color = '#475569';
            lbgApprovalBanner.style.background = '#f8fafc';
            lbgApprovalBanner.style.borderColor = '#cbd5e1';
        }
    }

    let isCheckingLbgApproval = false;
    let isLoadingKySoRoot = false;
    let isLoadingLbgFolderFiles = false;

    function checkLbgApprovalStatus(isManual = false) {
        if (!hasChromeRuntime || isCheckingLbgApproval) return;
        isCheckingLbgApproval = true;
        hasAutoCheckedLbgApproval = true;
        if (lbgCheckApprovalBtn) {
            lbgCheckApprovalBtn.disabled = true;
            lbgCheckApprovalBtn.textContent = '⏳ Đang kiểm...';
        }
        if (lbgApprovalBanner) {
            lbgApprovalBanner.textContent = '⏳ Đang kiểm tra trạng thái BGH duyệt từng tuần LBG...';
        }
        chrome.runtime.sendMessage({ action: 'CHECK_LBG_APPROVAL_STATUS', options: { folderId: selectedKySoFolderId || '' } }, (response) => {
            isCheckingLbgApproval = false;
            if (lbgCheckApprovalBtn) {
                lbgCheckApprovalBtn.disabled = false;
                lbgCheckApprovalBtn.textContent = '✅ Kiểm tra duyệt';
            }
            if (chrome.runtime.lastError || !response?.success || !response?.result?.ok) {
                const err = chrome.runtime.lastError?.message || response?.error || response?.result?.error || 'Không kiểm tra được trạng thái duyệt.';
                if (lbgApprovalBanner) {
                    lbgApprovalBanner.textContent = '⚠️ ' + err;
                    lbgApprovalBanner.style.color = '#b45309';
                }
                return;
            }
            applyLbgApprovalStatusUI(response.result, isManual);
            if (isManual && response.result.maxBghWeek > 0) {
                showToast(`BGH đã duyệt tới Tuần ${response.result.maxBghWeek}`);
            }
        });
    }

    renderLbgKetChuyenWeekOptions();

    function updateSelectedKySoFolderBar() {
        if (!lbgSelectedFolderBar) return;
        if (selectedKySoFolderId) {
            lbgSelectedFolderBar.textContent = `📁 Đã chọn: ${selectedKySoFolderPath || ('ID ' + selectedKySoFolderId)}`;
            lbgSelectedFolderBar.style.color = '#1e40af';
            lbgSelectedFolderBar.style.background = '#eff6ff';
            lbgSelectedFolderBar.style.borderColor = '#93c5fd';
        } else {
            lbgSelectedFolderBar.textContent = '📁 Chưa chọn thư mục — bấm vào tên thư mục bên dưới để chọn';
            lbgSelectedFolderBar.style.color = '#475569';
            lbgSelectedFolderBar.style.background = '#f8fafc';
            lbgSelectedFolderBar.style.borderColor = '#cbd5e1';
        }
    }

    function syncLbgKetChuyenDateForWeek(weekNum) {
        if (!lbgKetChuyenNgay) return;
        const w = parseInt(weekNum, 10) || 0;
        const sw = cachedSchoolWeeksForLbg.find(x => Number(x?.tuan || x?.week || x?.id) === w);
        if (sw?.tuNgay && /^\d{2}\/\d{2}\/\d{4}$/.test(String(sw.tuNgay).trim())) {
            lbgKetChuyenNgay.value = String(sw.tuNgay).trim();
            return;
        }
        if (sw?.startMs) {
            const d = new Date(sw.startMs);
            lbgKetChuyenNgay.value = `${String(d.getUTCDate()).padStart(2, '0')}/${String(d.getUTCMonth() + 1).padStart(2, '0')}/${d.getUTCFullYear()}`;
            return;
        }
        const ls = (cachedKhdhData?.lessons || []).find(l => parseInt(String(l.weekKey || '').replace(/\D/g, ''), 10) === w && l.ngayFull);
        if (ls?.ngayFull) {
            lbgKetChuyenNgay.value = ls.ngayFull;
        }
    }

    function normSearchVn(str) {
        return String(str || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd').replace(/Đ/g, 'D').toLowerCase().trim();
    }

    function registerKySoNodesRecursive(items, parentPath, targetChildIds) {
        for (const item of items) {
            const fullPath = parentPath ? `${parentPath} / ${item.name}` : item.name;
            const existing = kySoNodeMap.get(item.id);
            const hasInlineChildren = Array.isArray(item.children) && item.children.length > 0;
            const nodeObj = {
                id: item.id,
                name: item.name,
                path: fullPath,
                leaf: item.leaf === true && !hasInlineChildren,
                loaded: hasInlineChildren ? true : (existing ? existing.loaded : false),
                expanded: existing ? existing.expanded : false,
                loading: false,
                childIds: existing && !hasInlineChildren ? existing.childIds : []
            };
            kySoNodeMap.set(item.id, nodeObj);
            targetChildIds.push(item.id);
            if (hasInlineChildren) {
                registerKySoNodesRecursive(item.children, fullPath, nodeObj.childIds);
            }
        }
    }

    function renderKySoFolderTree() {
        if (!lbgFolderTree) return;
        if (kySoRootIds.length === 0) {
            lbgFolderTree.innerHTML = '<div class="lbg-tree-empty">⏳ Đang chờ tải cây thư mục ký số từ vnEdu...</div>';
            return;
        }
        const qNorm = normSearchVn(lbgFolderSearch ? lbgFolderSearch.value : '');
        const rowsHtml = [];

        const branchHasMatch = (id) => {
            if (!qNorm) return true;
            const n = kySoNodeMap.get(id);
            if (!n) return false;
            if (normSearchVn(n.name).includes(qNorm) || normSearchVn(n.path).includes(qNorm)) return true;
            return n.childIds.some(cid => branchHasMatch(cid));
        };

        const renderBranch = (ids, depth) => {
            for (const id of ids) {
                const node = kySoNodeMap.get(id);
                if (!node) continue;
                if (qNorm && !branchHasMatch(id)) continue;
                const isSel = String(node.id) === String(selectedKySoFolderId);
                const padLeft = 4 + depth * 18;
                let toggleHtml = '';
                if (node.loading) {
                    toggleHtml = `<button type="button" class="lbg-tree-toggle" data-toggle-id="${escKhdh(node.id)}" disabled>…</button>`;
                } else if (node.leaf) {
                    toggleHtml = `<span class="lbg-tree-toggle is-leaf">▷</span>`;
                } else {
                    const isOpen = node.expanded || (qNorm && node.childIds.some(cid => branchHasMatch(cid)));
                    const sym = isOpen ? '◢' : '▷';
                    toggleHtml = `<button type="button" class="lbg-tree-toggle" data-toggle-id="${escKhdh(node.id)}" title="${isOpen ? 'Thu gọn' : 'Mở thư mục con'}">${sym}</button>`;
                }
                const icon = node.leaf ? '📄' : (node.expanded ? '📂' : '📁');
                rowsHtml.push(
                    `<div class="lbg-tree-row${isSel ? ' selected' : ''}" data-folder-id="${escKhdh(node.id)}" style="padding-left:${padLeft}px;" title="${escKhdh(node.path)}">` +
                    `${toggleHtml}<span>${icon}</span><span class="lbg-tree-name">${escKhdh(node.name)}</span>` +
                    `</div>`
                );
                const shouldShowChildren = node.childIds.length > 0 && (node.expanded || (qNorm && node.childIds.some(cid => branchHasMatch(cid))));
                if (shouldShowChildren) {
                    renderBranch(node.childIds, depth + 1);
                }
            }
        };
        renderBranch(kySoRootIds, 0);
        lbgFolderTree.innerHTML = rowsHtml.length > 0
            ? rowsHtml.join('')
            : '<div class="lbg-tree-empty">Không tìm thấy thư mục khớp từ khoá (hãy mở nhánh cha trước để tìm sâu hơn).</div>';
    }

    function loadKySoFolderNode(nodeId = '0', isManualRefresh = false) {
        if (!hasChromeRuntime || !lbgFolderTree) return;
        const targetId = String(nodeId || '0');
        const isRoot = targetId === '0';

        if (isRoot) {
            if (isLoadingKySoRoot) return;
            isLoadingKySoRoot = true;
            if (isManualRefresh) {
                kySoRootIds = [];
                kySoNodeMap.clear();
            }
            if (lbgLoadFoldersBtn) {
                lbgLoadFoldersBtn.disabled = true;
                lbgLoadFoldersBtn.textContent = '⏳ Đang tải...';
            }
            if (kySoRootIds.length === 0) {
                lbgFolderTree.innerHTML = '<div class="lbg-tree-empty">⏳ Đang tải cây thư mục ký số từ vnEdu...</div>';
            }
        } else {
            const parentNode = kySoNodeMap.get(targetId);
            if (parentNode) {
                parentNode.loading = true;
                renderKySoFolderTree();
            }
        }

        chrome.runtime.sendMessage({ action: 'FETCH_KYSO_FOLDERS', nodeId: targetId }, (response) => {
            if (isRoot) isLoadingKySoRoot = false;
            if (isRoot && lbgLoadFoldersBtn) {
                lbgLoadFoldersBtn.disabled = false;
                lbgLoadFoldersBtn.textContent = '🔄 Tải thư mục';
            }
            if (chrome.runtime.lastError || !response?.success || !response?.result?.ok) {
                const errMsg = chrome.runtime.lastError?.message || response?.error || response?.result?.error || 'Không tải được thư mục ký số.';
                if (isRoot) {
                    lbgFolderTree.innerHTML = `<div class="lbg-tree-empty" style="color:#b91c1c;">❌ ${escKhdh(errMsg)}</div>`;
                    if (isManualRefresh) lbgStatus.textContent = '❌ ' + errMsg;
                } else {
                    const p = kySoNodeMap.get(targetId);
                    if (p) { p.loading = false; renderKySoFolderTree(); }
                }
                return;
            }

            const list = Array.isArray(response.result.nodes) ? response.result.nodes : [];
            if (isRoot) {
                kySoRootIds = [];
                // Kiểm tra trường hợp server trả về danh sách phẳng có parentId
                const idSet = new Set(list.map(x => x.id));
                const hasFlatParents = list.some(x => x.parentId && x.parentId !== '0' && idSet.has(x.parentId));
                if (hasFlatParents) {
                    const byParent = new Map();
                    for (const item of list) {
                        const pid = (item.parentId && idSet.has(item.parentId)) ? item.parentId : '0';
                        if (!byParent.has(pid)) byParent.set(pid, []);
                        byParent.get(pid).push(item);
                    }
                    const attachFlat = (pid, parentPath, targetIds) => {
                        for (const item of (byParent.get(pid) || [])) {
                            const fullPath = parentPath ? `${parentPath} / ${item.name}` : item.name;
                            const kids = byParent.get(item.id) || [];
                            const existing = kySoNodeMap.get(item.id);
                            const nodeObj = {
                                id: item.id,
                                name: item.name,
                                path: fullPath,
                                leaf: item.leaf === true && kids.length === 0,
                                loaded: kids.length > 0,
                                expanded: existing ? existing.expanded : false,
                                loading: false,
                                childIds: []
                            };
                            kySoNodeMap.set(item.id, nodeObj);
                            targetIds.push(item.id);
                            if (kids.length > 0) attachFlat(item.id, fullPath, nodeObj.childIds);
                        }
                    };
                    attachFlat('0', '', kySoRootIds);
                } else {
                    registerKySoNodesRecursive(list, '', kySoRootIds);
                }
                hasAutoLoadedKySoRoot = true;
                renderKySoFolderTree();
                if (isManualRefresh) {
                    lbgStatus.textContent = `✅ Đã tải ${kySoRootIds.length} thư mục gốc — bấm ▷ hoặc nháy đúp để mở thư mục con.`;
                    showToast(`Đã tải ${kySoRootIds.length} thư mục gốc`);
                }
            } else {
                const parentNode = kySoNodeMap.get(targetId);
                if (parentNode) {
                    parentNode.loading = false;
                    parentNode.loaded = true;
                    parentNode.childIds = [];
                    if (list.length === 0) {
                        parentNode.leaf = true;
                        parentNode.expanded = false;
                    } else {
                        parentNode.expanded = true;
                        registerKySoNodesRecursive(list, parentNode.path, parentNode.childIds);
                    }
                    renderKySoFolderTree();
                }
            }
        });
    }

    if (lbgFolderTree) {
        lbgFolderTree.addEventListener('click', (e) => {
            const toggleBtn = e.target.closest('[data-toggle-id]');
            if (toggleBtn) {
                e.stopPropagation();
                const id = toggleBtn.getAttribute('data-toggle-id');
                const node = kySoNodeMap.get(id);
                if (!node || node.leaf || node.loading) return;
                if (node.expanded) {
                    node.expanded = false;
                    renderKySoFolderTree();
                } else if (node.loaded) {
                    node.expanded = true;
                    renderKySoFolderTree();
                } else {
                    loadKySoFolderNode(id, false);
                }
                return;
            }
            const row = e.target.closest('.lbg-tree-row[data-folder-id]');
            if (row) {
                const id = row.getAttribute('data-folder-id');
                const node = kySoNodeMap.get(id);
                if (!node) return;
                selectedKySoFolderId = node.id;
                selectedKySoFolderPath = node.path;
                updateSelectedKySoFolderBar();
                renderKySoFolderTree();
                saveLbgConfig();
                loadLbgFolderFilesInline(false);
            }
        });
        lbgFolderTree.addEventListener('dblclick', (e) => {
            const row = e.target.closest('.lbg-tree-row[data-folder-id]');
            if (!row) return;
            const id = row.getAttribute('data-folder-id');
            const node = kySoNodeMap.get(id);
            if (!node || node.leaf || node.loading) return;
            if (node.expanded) {
                node.expanded = false;
                renderKySoFolderTree();
            } else if (node.loaded) {
                node.expanded = true;
                renderKySoFolderTree();
            } else {
                loadKySoFolderNode(id, false);
            }
        });
    }
    if (lbgFolderSearch) {
        lbgFolderSearch.addEventListener('input', renderKySoFolderTree);
    }
    [lbgSelectedFolderBar, lbgFolderTreeLabel].forEach(el => {
        if (el) {
            el.addEventListener('click', (e) => {
                e.preventDefault();
                setKySoTreeCollapsed(!isKySoTreeCollapsed, true);
                loadKySoFolderNode('0', false);
            });
        }
    });
    const lbgFolderFilesCard = document.getElementById('lbgFolderFilesCard');
    const lbgFolderFilesCount = document.getElementById('lbgFolderFilesCount');
    const lbgFolderFilesMeta = document.getElementById('lbgFolderFilesMeta');
    const lbgFolderFilesList = document.getElementById('lbgFolderFilesList');
    const lbgRefreshFilesBtn = document.getElementById('lbgRefreshFilesBtn');
    const lbgToggleSmartCaBtn = document.getElementById('lbgToggleSmartCaBtn');
    const lbgInlineSmartCaBox = document.getElementById('lbgInlineSmartCaBox');
    const lbgInlineSmartCaUser = document.getElementById('lbgInlineSmartCaUser');
    const lbgInlineSmartCaSeri = document.getElementById('lbgInlineSmartCaSeri');

    function updateInlineSmartCaKeyStyle() {
        if (!lbgToggleSmartCaBtn) return;
        const hasBoth = Boolean((lbgInlineSmartCaUser?.value || '').trim() && (lbgInlineSmartCaSeri?.value || '').trim());
        lbgToggleSmartCaBtn.classList.toggle('has-smartca', hasBoth);
    }

    function persistInlineSmartCa() {
        updateInlineSmartCaKeyStyle();
        storageSet({
            kySoSmartCaConfig: {
                userid: (lbgInlineSmartCaUser?.value || '').trim(),
                seri: (lbgInlineSmartCaSeri?.value || '').trim()
            }
        });
    }

    if (lbgToggleSmartCaBtn && lbgInlineSmartCaBox) {
        lbgToggleSmartCaBtn.addEventListener('click', () => {
            const isHidden = lbgInlineSmartCaBox.style.display === 'none';
            lbgInlineSmartCaBox.style.display = isHidden ? 'block' : 'none';
        });
    }
    if (lbgInlineSmartCaUser) lbgInlineSmartCaUser.addEventListener('input', persistInlineSmartCa);
    if (lbgInlineSmartCaSeri) lbgInlineSmartCaSeri.addEventListener('input', persistInlineSmartCa);


    function renderInlineKySoFolderFiles(files) {
        if (!lbgFolderFilesList) return;
        if (!Array.isArray(files) || files.length === 0) {
            lbgFolderFilesList.innerHTML = '<div class="dnt-empty-state">Thư mục này chưa có tệp hồ sơ nào.</div>';
            return;
        }
        lbgFolderFilesList.innerHTML = files.map((f, idx) => {
            const badgeHtml = !f.hasAnySigned
                ? '<span class="lbg-kyso-badge is-none">⏳ Chưa ai ký</span>'
                : (f.userSigned
                    ? '<span class="lbg-kyso-badge is-signed">✅ Bạn đã ký</span>'
                    : '<span class="lbg-kyso-badge is-pending">⏳ Bạn chưa ký</span>');
            const signersHtml = (Array.isArray(f.signers) && f.signers.length > 0)
                ? `<span class="lbg-kyso-signers">🔑 ${escHtmlLbg(f.signers.join(', '))}</span>`
                : '';
            return `
                <div class="lbg-kyso-file-item" data-file-id="${escHtmlLbg(f.id)}">
                    <div class="lbg-kyso-file-top">
                        <a href="#" class="lbg-kyso-preview-link" data-file-id="${escHtmlLbg(f.id)}" data-file-name="${escHtmlLbg(f.name)}" data-file-url="${escHtmlLbg(f.safeUrl || '')}">
                            <span class="lbg-kyso-idx">#${idx + 1}</span> 📄 ${escHtmlLbg(f.name)}
                        </a>
                        <div class="lbg-kyso-actions">
                            <button type="button" class="lbg-kyso-sign-btn" data-file-id="${escHtmlLbg(f.id)}">✍️ Ký số</button>
                            <button type="button" class="lbg-kyso-del-btn" data-file-id="${escHtmlLbg(f.id)}" data-file-name="${escHtmlLbg(f.name)}" title="Xoá tệp này">🗑</button>
                        </div>
                    </div>
                    <div class="lbg-kyso-file-meta">
                        ${badgeHtml}
                        ${signersHtml}
                    </div>
                </div>
            `;
        }).join('');
    }

    function loadLbgFolderFilesInline(scrollToCard = false) {
        if (!selectedKySoFolderId || !hasChromeRuntime || isLoadingLbgFolderFiles) return;
        isLoadingLbgFolderFiles = true;
        const fPath = selectedKySoFolderPath || (`ID ${selectedKySoFolderId}`);
        if (lbgRefreshFilesBtn) {
            lbgRefreshFilesBtn.disabled = true;
            lbgRefreshFilesBtn.textContent = '⏳...';
        }
        if (lbgFolderFilesMeta) lbgFolderFilesMeta.textContent = `⏳ Đang tải hồ sơ trong "${fPath}"...`;
        chrome.runtime.sendMessage({
            action: 'LIST_KYSO_FOLDER_FILES',
            options: { folderId: selectedKySoFolderId, folderPath: fPath }
        }, (response) => {
            isLoadingLbgFolderFiles = false;
            if (lbgRefreshFilesBtn) {
                lbgRefreshFilesBtn.disabled = false;
                lbgRefreshFilesBtn.textContent = '🔄 Làm mới';
            }
            const r = response?.result || response;
            if (chrome.runtime.lastError || !r || !r.ok) {
                const err = chrome.runtime.lastError?.message || response?.error || r?.error || 'Không tải được danh sách hồ sơ.';
                if (lbgFolderFilesMeta) lbgFolderFilesMeta.textContent = '❌ ' + err;
                return;
            }
            if (r.smartCa) {
                if (lbgInlineSmartCaUser && !lbgInlineSmartCaUser.value.trim() && r.smartCa.userid) {
                    lbgInlineSmartCaUser.value = r.smartCa.userid;
                }
                if (lbgInlineSmartCaSeri && !lbgInlineSmartCaSeri.value.trim() && r.smartCa.seri) {
                    lbgInlineSmartCaSeri.value = r.smartCa.seri;
                }
                updateInlineSmartCaKeyStyle();
            }
            if (lbgFolderFilesCount) lbgFolderFilesCount.textContent = String(r.count ?? (r.files?.length || 0));
            if (lbgFolderFilesMeta) lbgFolderFilesMeta.textContent = `📁 ${fPath} • Cập nhật lúc ${new Date().toLocaleTimeString('vi-VN', { hour12: false })}`;
            renderInlineKySoFolderFiles(r.files || []);
            if (scrollToCard && lbgFolderFilesCard) {
                lbgFolderFilesCard.scrollIntoView({ behavior: 'smooth', block: 'start' });
            }
        });
    }

    if (lbgRefreshFilesBtn) {
        lbgRefreshFilesBtn.addEventListener('click', () => loadLbgFolderFilesInline(false));
    }

    function openInlineKySoPdfPreview(fid, fname, furl) {
        const doc = document;
        doc.getElementById('vnedu-dnt-panel-pdf-preview-modal')?.remove();
        const pvOverlay = doc.createElement('div');
        pvOverlay.id = 'vnedu-dnt-panel-pdf-preview-modal';
        pvOverlay.style.cssText = 'position:fixed;inset:0;background:rgba(15,23,42,0.78);z-index:2147483647;display:flex;align-items:center;justify-content:center;padding:8px;font-family:"Segoe UI",Arial,sans-serif;';
        const pvCard = doc.createElement('div');
        pvCard.style.cssText = 'background:#ffffff;border-radius:12px;width:98vw;max-width:980px;height:94vh;display:flex;flex-direction:column;box-shadow:0 24px 60px rgba(0,0,0,0.48);overflow:hidden;border:2px solid #0284c7;';
        pvCard.innerHTML = `
            <div style="display:flex;align-items:center;justify-content:space-between;padding:8px 10px;background:linear-gradient(135deg,#0369a1,#0284c7);color:#fff;gap:6px;flex-shrink:0;">
                <div style="min-width:0;flex:1;font-size:13px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">📄 ${escHtmlLbg(fname)}</div>
                <button type="button" id="vnedu-dnt-panel-pv-share" style="display:none;background:#10b981;color:#fff;border:none;padding:5px 10px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12px;flex-shrink:0;">📤 Tải / Chia sẻ</button>
                <button type="button" id="vnedu-dnt-panel-pv-close" style="background:#dc2626;color:#fff;border:none;padding:5px 10px;border-radius:6px;cursor:pointer;font-weight:700;font-size:12px;flex-shrink:0;">✕ Đóng</button>
            </div>
            <div id="vnedu-dnt-panel-pv-loading" style="padding:24px 16px;text-align:center;font-size:13px;color:#475569;font-weight:600;">⏳ Đang tải file PDF đã ký...</div>
            <div id="vnedu-dnt-panel-pv-pages" style="display:none;flex:1;overflow:auto;-webkit-overflow-scrolling:touch;background:#334155;padding:10px;text-align:center;"></div>
            <iframe id="vnedu-dnt-panel-pv-iframe" style="display:none;flex:1;width:100%;height:100%;border:none;background:#525659;"></iframe>
        `;
        pvOverlay.appendChild(pvCard);
        doc.body.appendChild(pvOverlay);

        let blobUrlToRevoke = '';
        let loadedPdfBytes = null;
        const closePv = () => {
            if (blobUrlToRevoke) {
                try { URL.revokeObjectURL(blobUrlToRevoke); } catch (_) {}
                blobUrlToRevoke = '';
            }
            pvOverlay.remove();
            doc.removeEventListener('keydown', onEsc);
        };
        const onEsc = (ev) => { if (ev.key === 'Escape') closePv(); };
        doc.addEventListener('keydown', onEsc);
        pvOverlay.addEventListener('click', (ev) => { if (ev.target === pvOverlay) closePv(); });
        pvCard.querySelector('#vnedu-dnt-panel-pv-close').addEventListener('click', closePv);

        const shareBtn = pvCard.querySelector('#vnedu-dnt-panel-pv-share');
        if (shareBtn) {
            shareBtn.addEventListener('click', async () => {
                if (!loadedPdfBytes) return;
                const safeName = (fname && fname.toLowerCase().endsWith('.pdf')) ? fname : ((fname || 'HoSo_LBG') + '.pdf');
                if (typeof window.__dntShareFile === 'function') {
                    await window.__dntShareFile(loadedPdfBytes, safeName, 'application/pdf');
                } else {
                    const url = URL.createObjectURL(new Blob([loadedPdfBytes], { type: 'application/pdf' }));
                    const a = doc.createElement('a');
                    a.href = url;
                    a.download = safeName;
                    doc.body.appendChild(a);
                    a.click();
                    a.remove();
                    setTimeout(() => { try { URL.revokeObjectURL(url); } catch (_) {} }, 3000);
                }
            });
        }

        const loadEl = pvCard.querySelector('#vnedu-dnt-panel-pv-loading');
        const pagesEl = pvCard.querySelector('#vnedu-dnt-panel-pv-pages');
        const ifrEl = pvCard.querySelector('#vnedu-dnt-panel-pv-iframe');

        (async () => {
            try {
                const resolveResp = await new Promise((resolve) => {
                    chrome.runtime.sendMessage({
                        action: 'PREVIEW_KYSO_FOLDER_FILE',
                        options: {
                            folderId: selectedKySoFolderId,
                            fileId: fid,
                            fileName: fname,
                            fallbackUrl: furl,
                            resolveOnly: true
                        }
                    }, (r) => resolve(r?.result || r || null));
                });
                const fetchTargetUrl = String(resolveResp?.fetchTargetUrl || resolveResp?.objUrl || resolveResp?.fileUrl || furl || '').trim();
                const fileUrl = String(resolveResp?.fileUrl || furl || '').trim();
                let shown = false;

                if (fetchTargetUrl) {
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
                        if (shareBtn) shareBtn.style.display = 'inline-block';

                        const renderRes = await new Promise((resolve) => {
                            chrome.runtime.sendMessage({ action: 'RENDER_PDF_PAGES', base64: b64Res, maxPages: 20 }, (r) => {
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
                            try {
                                blobUrlToRevoke = URL.createObjectURL(new Blob([u8], { type: 'application/pdf' }));
                                ifrEl.src = blobUrlToRevoke;
                                ifrEl.style.display = 'block';
                                loadEl.style.display = 'none';
                                shown = true;
                            } catch (_) {}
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
                    loadEl.textContent = '❌ ' + (resolveResp?.error || 'Không tải được nội dung PDF. Hãy kiểm tra phiên đăng nhập vnEdu rồi thử lại.');
                    loadEl.style.color = '#dc2626';
                }
            } catch (err) {
                loadEl.textContent = '❌ Lỗi xem PDF: ' + (err?.message || 'Không xác định');
                loadEl.style.color = '#dc2626';
            }
        })();
    }

    if (lbgFolderFilesList) {
        lbgFolderFilesList.addEventListener('click', (e) => {
            const pvLink = e.target.closest('.lbg-kyso-preview-link');
            if (pvLink) {
                e.preventDefault();
                const fid = pvLink.getAttribute('data-file-id');
                const fname = pvLink.getAttribute('data-file-name') || ('ID ' + fid);
                const furl = pvLink.getAttribute('data-file-url') || '';
                if (fid && hasChromeRuntime) {
                    openInlineKySoPdfPreview(fid, fname, furl);
                }
                return;
            }

            const delBtn = e.target.closest('.lbg-kyso-del-btn');
            if (delBtn && !delBtn.disabled) {
                const fid = delBtn.getAttribute('data-file-id');
                const fname = delBtn.getAttribute('data-file-name') || ('ID ' + fid);
                if (!fid || !window.confirm(`Bạn có chắc muốn xoá tệp "${fname}" khỏi thư mục ký số không?`)) return;
                delBtn.disabled = true;
                delBtn.textContent = '⏳';
                chrome.runtime.sendMessage({
                    action: 'DELETE_KYSO_FOLDER_FILE',
                    options: { folderId: selectedKySoFolderId, fileId: fid }
                }, (response) => {
                    const r = response?.result || response;
                    if (!chrome.runtime.lastError && r && r.ok) {
                        const row = delBtn.closest('.lbg-kyso-file-item');
                        if (row) row.remove();
                        const remain = lbgFolderFilesList.querySelectorAll('.lbg-kyso-file-item').length;
                        if (lbgFolderFilesCount) lbgFolderFilesCount.textContent = String(remain);
                        lbgStatus.textContent = `✅ Đã xoá "${fname}" khỏi thư mục ký số.`;
                        showToast('Đã xoá tệp');
                    } else {
                        delBtn.disabled = false;
                        delBtn.textContent = '🗑';
                        lbgStatus.textContent = '❌ ' + (r?.error || 'Xoá tệp thất bại.');
                    }
                });
                return;
            }

            const signBtn = e.target.closest('.lbg-kyso-sign-btn');
            if (signBtn && !signBtn.disabled) {
                const fid = signBtn.getAttribute('data-file-id');
                if (!fid || !hasChromeRuntime) return;
                signBtn.disabled = true;
                const prev = signBtn.textContent;
                signBtn.textContent = '⏳...';
                chrome.runtime.sendMessage({
                    action: 'SIGN_KYSO_FOLDER_FILE',
                    options: {
                        folderId: selectedKySoFolderId,
                        fileId: fid,
                        userid: (lbgInlineSmartCaUser?.value || '').trim(),
                        seri: (lbgInlineSmartCaSeri?.value || '').trim()
                    }
                }, (response) => {
                    signBtn.disabled = false;
                    signBtn.textContent = prev;
                    const r = response?.result || response;
                    if (chrome.runtime.lastError || !r || !r.ok) {
                        if (r?.needSmartCa && lbgInlineSmartCaBox) {
                            lbgInlineSmartCaBox.style.display = 'block';
                        }
                        lbgStatus.textContent = '❌ ' + (chrome.runtime.lastError?.message || response?.error || r?.error || 'Không mở được ký số SmartCA.');
                        return;
                    }
                    lbgStatus.textContent = `✍️ Đang ký số SmartCA cho "${r.name || ('ID ' + fid)}"...`;
                });
            }
        });
    }

    if (lbgOpenFolderBtn) {
        lbgOpenFolderBtn.addEventListener('click', () => {
            if (!selectedKySoFolderId) {
                lbgStatus.textContent = '⚠️ Vui lòng chọn một thư mục trước khi bấm Xem hồ sơ.';
                showToast('Chưa chọn thư mục');
                return;
            }
            loadLbgFolderFilesInline(true);
        });
    }

    if (lbgKetChuyenTuan) {
        lbgKetChuyenTuan.addEventListener('change', () => {
            syncLbgKetChuyenDateForWeek(lbgKetChuyenTuan.value);
            saveLbgConfig();
        });
    }

    if (lbgLoadFoldersBtn) {
        lbgLoadFoldersBtn.addEventListener('click', () => loadKySoFolderNode('0', true));
    }

    if (lbgCheckApprovalBtn) {
        lbgCheckApprovalBtn.addEventListener('click', () => checkLbgApprovalStatus(true));
    }

    // Tự động tải thư mục, kiểm tra duyệt BGH & tải Hồ sơ ký số LBG mỗi khi mở Xuất LBG
    function refreshLbgTabData() {
        loadKySoFolderNode('0', false);
        checkLbgApprovalStatus(false);
        if (selectedKySoFolderId) {
            loadLbgFolderFilesInline(false);
        }
    }
    window.__dntRefreshLbgTabData = refreshLbgTabData;

    if (lbgKetChuyenBtn) {
        lbgKetChuyenBtn.addEventListener('click', async () => {
            await saveLbgConfig();
            const tuanHoc = lbgKetChuyenTuan ? lbgKetChuyenTuan.value : '';
            const folderId = selectedKySoFolderId || '';
            const folderPath = selectedKySoFolderPath || (`ID ${folderId}`);
            const ngayKy = lbgKetChuyenNgay ? lbgKetChuyenNgay.value.trim() : '';

            if (!folderId) {
                lbgStatus.textContent = '⚠️ Vui lòng chọn một thư mục trong cây thư mục trước khi kết chuyển.';
                showToast('Chưa chọn thư mục kết chuyển');
                return;
            }
            if (!tuanHoc) {
                lbgStatus.textContent = '⚠️ Vui lòng chọn tuần Lịch báo giảng.';
                return;
            }

            lbgKetChuyenBtn.disabled = true;
            const prevTxt = lbgKetChuyenBtn.textContent;
            lbgKetChuyenBtn.textContent = `⏳ Đang kết chuyển Tuần ${tuanHoc}...`;
            lbgStatus.textContent = `📤 Đang xuất PDF & kết chuyển LBG Tuần ${tuanHoc} vào "${folderPath}"...`;

            if (hasChromeRuntime) {
                chrome.runtime.sendMessage({
                    action: 'KET_CHUYEN_LBG',
                    options: {
                        tuanHoc,
                        folderId,
                        folderPath,
                        ngayKy,
                        lbgConfig: collectLbgConfig()
                    }
                }, (response) => {
                    lbgKetChuyenBtn.disabled = false;
                    lbgKetChuyenBtn.textContent = prevTxt;
                    if (chrome.runtime.lastError || !response?.success) {
                        lbgStatus.textContent = '❌ ' + (chrome.runtime.lastError?.message || response?.error || 'Không kết nối được tab vnEdu.');
                        return;
                    }
                    const res = response.result;
                    if (!res || !res.ok) {
                        lbgStatus.textContent = '❌ ' + (res?.error || 'Kết chuyển Lịch báo giảng thất bại.');
                        return;
                    }
                    lbgStatus.textContent = `✅ Đã kết chuyển LBG Tuần ${res.tuanHoc} (${res.ngayKy}) vào "${folderPath}"!`;
                    showToast(`Kết chuyển Tuần ${res.tuanHoc} thành công!`);
                    if (lbgFolderFilesCard) {
                        lbgFolderFilesCard.classList.remove('is-collapsed');
                        try { localStorage.setItem('dnt_collapse_lbg-files', '0'); } catch (e) {}
                    }
                    setTimeout(() => {
                        checkLbgApprovalStatus(false);
                        isLoadingLbgFolderFiles = false;
                        loadLbgFolderFilesInline(false);
                    }, 500);
                });
            }
        });
    }

    if (lbgResetBtn) lbgResetBtn.addEventListener('click', async () => {
        applyLbgConfig(lbgDefaults);
        await saveLbgConfig();
        lbgStatus.textContent = '↺ Đã khôi phục cấu hình Xuất lịch báo giảng mặc định.';
        showToast('Đã đặt lại mặc định');
    });

    if (lbgFillNowBtn) lbgFillNowBtn.addEventListener('click', async () => {
        await saveLbgConfig();
        lbgStatus.textContent = '🔄 Đang tìm và điền form Xuất lịch báo giảng...';
        if (hasChromeRuntime) {
            chrome.runtime.sendMessage({ action: 'FILL_LBG_NOW' }, (response) => {
                if (chrome.runtime.lastError || (response && !response.success)) {
                    lbgStatus.textContent = '❌ Lỗi: ' + (chrome.runtime.lastError?.message || response?.error || 'Không thể kết nối tab vnEdu');
                    return;
                }
                const r = response?.result;
                if (!r || !r.found) {
                    lbgStatus.textContent = '⚠️ Không thấy cửa sổ "Xuất lịch báo giảng" đang mở trên vnEdu!';
                } else if (r.failedCount === 0) {
                    lbgStatus.textContent = `✅ Đã điền khớp 100% (${r.okCount}/${r.total} mục)!`;
                    showToast('Đã điền xong Lịch báo giảng');
                } else {
                    lbgStatus.textContent = `⚠️ Đã điền ${r.okCount}/${r.total} mục (${r.failedCount} mục cần kiểm tra lại).`;
                }
            });
        }
    });


    // ==================== MODULE 5: INFO ĐĂNG NHẬP ====================
    const infoUpdatedAt = document.getElementById('infoUpdatedAt');
    const infoHoTen = document.getElementById('infoHoTen');
    const infoEmail = document.getElementById('infoEmail');
    const infoSdt = document.getElementById('infoSdt');
    const infoNamHoc = document.getElementById('infoNamHoc');
    const infoTruongId = document.getElementById('infoTruongId');
    const infoUserId = document.getElementById('infoUserId');
    const infoGiaoVienId = document.getElementById('infoGiaoVienId');
    const infoLopCN = document.getElementById('infoLopCN');
    const infoLopCNId = document.getElementById('infoLopCNId');
    const infoToChuyenMon = document.getElementById('infoToChuyenMon');
    const infoToChuyenMonId = document.getElementById('infoToChuyenMonId');
    const infoClassesTitle = document.getElementById('infoClassesTitle');
    const infoClassesTbody = document.getElementById('infoClassesTbody');
    const copyClassesListBtn = document.getElementById('copyClassesListBtn');
    const infoMyToken = document.getElementById('infoMyToken');
    const toggleTokenVisBtn = document.getElementById('toggleTokenVisBtn');
    const quickRefreshLoginInfoBtn = document.getElementById('quickRefreshLoginInfoBtn');
    const refreshLoginInfoBtn = document.getElementById('refreshLoginInfoBtn');
    const copyLoginInfoJsonBtn = document.getElementById('copyLoginInfoJsonBtn');
    const syncNameToAutoSignBtn = document.getElementById('syncNameToAutoSignBtn');
    const infoStatus = document.getElementById('infoStatus');

    let latestLoginInfo = null;

    let latestSchoolClassesInfo = null;
    let cachedStudentClassStats = {};

    function renderSchoolClassesInfo(scInfo) {
        latestSchoolClassesInfo = scInfo || null;
        const classes = Array.isArray(scInfo?.classes) ? scInfo.classes : [];
        const hrList = Array.isArray(scInfo?.homeroomClasses) ? scInfo.homeroomClasses : [];

        if (infoLopCN) infoLopCN.value = hrList.map(x => x.tenLop).join(', ');
        if (infoLopCNId) infoLopCNId.value = hrList.map(x => x.id).join(', ');
        if (infoClassesTitle) infoClassesTitle.textContent = `🏫 Toàn bộ Lớp & ID (${classes.length} lớp)`;

        if (!infoClassesTbody) return;
        infoClassesTbody.innerHTML = '';
        if (classes.length === 0) {
            infoClassesTbody.innerHTML = '<tr><td colspan="12" style="padding:12px;color:#64748b;">Chưa có danh sách lớp — Hãy mở vnEdu hoặc bấm Quét lại.</td></tr>';
            return;
        }
        const hrIdSet = new Set(hrList.map(x => x.id || x.tenLop));
        const frag = document.createDocumentFragment();
        let sumTotal = 0, sumFemale = 0, sumBoarding = 0, sumBoardingFemale = 0, sumDisabled = 0, sumPoor = 0, sumNearPoor = 0;

        classes.forEach((cls, idx) => {
            const tr = document.createElement('tr');
            if (hrIdSet.has(cls.id) || hrIdSet.has(cls.tenLop)) tr.classList.add('homeroom-row');
            const clsKey = String(cls.tenLop || '').toUpperCase();
            const st = cachedStudentClassStats[clsKey] || null;
            const mapCount = (typeof cachedStudentsMap !== 'undefined' && cachedStudentsMap && Array.isArray(cachedStudentsMap[clsKey]))
                ? cachedStudentsMap[clsKey].length
                : null;
            const ts = st ? st.total : (mapCount !== null ? mapCount : (cls.siSo !== '' && cls.siSo !== null && cls.siSo !== undefined ? Number(cls.siSo) : null));
            const nu = st ? (st.female ?? 0) : null;
            const bt = st ? (st.boarding ?? 0) : null;
            const btn = st ? (st.boardingFemale ?? 0) : null;
            const kt = st ? (st.disabled ?? 0) : null;
            const ngheo = st ? (st.poor ?? 0) : null;
            const cNgheo = st ? (st.nearPoor ?? 0) : null;
            if (ts !== null && !isNaN(ts)) sumTotal += ts;
            if (nu !== null) sumFemale += nu;
            if (bt !== null) sumBoarding += bt;
            if (btn !== null) sumBoardingFemale += btn;
            if (kt !== null) sumDisabled += kt;
            if (ngheo !== null) sumPoor += ngheo;
            if (cNgheo !== null) sumNearPoor += cNgheo;

            tr.innerHTML = `
                <td style="color:#64748b;">${idx + 1}</td>
                <td style="font-weight:700;color:#1d4ed8;">${escapeAttr(cls.tenLop)}</td>
                <td style="font-family:ui-monospace,monospace;">${escapeAttr(cls.id)}</td>
                <td style="text-align:left;padding-left:6px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:100px;" title="${escapeAttr(cls.tenGvcn)}">${escapeAttr(cls.tenGvcn || '---')}</td>
                <td style="font-weight:600;">${ts !== null && !isNaN(ts) ? ts : '—'}</td>
                <td>${nu !== null ? nu : '—'}</td>
                <td>${bt !== null ? bt : '—'}</td>
                <td>${btn !== null ? btn : '—'}</td>
                <td>${kt !== null ? kt : '—'}</td>
                <td>${ngheo !== null ? ngheo : '—'}</td>
                <td>${cNgheo !== null ? cNgheo : '—'}</td>
                <td><button type="button" class="kt-mini-btn copy-cls-id-btn" data-id="${escapeAttr(cls.id)}" title="Copy ID lớp ${escapeAttr(cls.tenLop)}">📋</button></td>
            `;
            frag.appendChild(tr);
        });

        if (Object.keys(cachedStudentClassStats || {}).length > 0) {
            const trSum = document.createElement('tr');
            trSum.style.cssText = 'background:#eff6ff;font-weight:700;color:#1e3a8a;';
            trSum.innerHTML = `<td colspan="4" style="text-align:center;">TỔNG TOÀN TRƯỜNG</td><td>${sumTotal}</td><td>${sumFemale}</td><td>${sumBoarding}</td><td>${sumBoardingFemale}</td><td>${sumDisabled}</td><td>${sumPoor}</td><td>${sumNearPoor}</td><td></td>`;
            frag.appendChild(trSum);
        }
        infoClassesTbody.appendChild(frag);
    }

    if (infoClassesTbody) {
        infoClassesTbody.addEventListener('click', async (e) => {
            const btn = e.target.closest('.copy-cls-id-btn');
            if (!btn) return;
            const idVal = btn.dataset.id || '';
            if (!idVal) return;
            try {
                await navigator.clipboard.writeText(idVal);
                showToast(`📋 Đã copy ID lớp: ${idVal}`);
            } catch (err) {}
        });
    }

    if (copyClassesListBtn) {
        copyClassesListBtn.addEventListener('click', async () => {
            const classes = latestSchoolClassesInfo?.classes || [];
            if (!classes.length) {
                showToast('Chưa có danh sách lớp!', true);
                return;
            }
            const hrList = Array.isArray(latestSchoolClassesInfo?.homeroomClasses) ? latestSchoolClassesInfo.homeroomClasses : [];
            const hrIdSet = new Set(hrList.map(x => x.id || x.tenLop));

            let sumTotal = 0, sumFemale = 0, sumBoarding = 0, sumBoardingFemale = 0, sumDisabled = 0, sumPoor = 0, sumNearPoor = 0;
            const hasStats = Object.keys(cachedStudentClassStats || {}).length > 0;
            const rowsHtml = classes.map((c, idx) => {
                const clsKey = String(c.tenLop || '').toUpperCase();
                const st = cachedStudentClassStats[clsKey] || null;
                const mapCount = (typeof cachedStudentsMap !== 'undefined' && cachedStudentsMap && Array.isArray(cachedStudentsMap[clsKey]))
                    ? cachedStudentsMap[clsKey].length : null;
                const ts = st ? st.total : (mapCount !== null ? mapCount : (c.siSo !== '' && c.siSo !== null && c.siSo !== undefined ? Number(c.siSo) : ''));
                const nu = st ? (st.female ?? 0) : '';
                const bt = st ? (st.boarding ?? 0) : '';
                const btn = st ? (st.boardingFemale ?? 0) : '';
                const kt = st ? (st.disabled ?? 0) : '';
                const ngheo = st ? (st.poor ?? 0) : '';
                const cNgheo = st ? (st.nearPoor ?? 0) : '';
                if (ts !== '' && !isNaN(Number(ts))) sumTotal += Number(ts);
                if (nu !== '') sumFemale += Number(nu);
                if (bt !== '') sumBoarding += Number(bt);
                if (btn !== '') sumBoardingFemale += Number(btn);
                if (kt !== '') sumDisabled += Number(kt);
                if (ngheo !== '') sumPoor += Number(ngheo);
                if (cNgheo !== '') sumNearPoor += Number(cNgheo);
                const isHr = hrIdSet.has(c.id) || hrIdSet.has(c.tenLop);
                const bg = isHr ? 'background:#fef9c3;font-weight:bold;' : '';
                const tdS = `border:1px solid #334155;padding:4px 6px;${bg}`;
                return `<tr>
                    <td style="${tdS}text-align:center;">${idx + 1}</td>
                    <td style="${tdS}text-align:center;font-weight:bold;color:#1d4ed8;">${escapeAttr(c.tenLop)}</td>
                    <td style="${tdS}text-align:center;mso-number-format:'\\@';">${escapeAttr(c.id)}</td>
                    <td style="${tdS}text-align:left;">${escapeAttr(c.tenGvcn || '')}</td>
                    <td style="${tdS}text-align:center;">${ts}</td>
                    <td style="${tdS}text-align:center;">${nu}</td>
                    <td style="${tdS}text-align:center;">${bt}</td>
                    <td style="${tdS}text-align:center;">${btn}</td>
                    <td style="${tdS}text-align:center;">${kt}</td>
                    <td style="${tdS}text-align:center;">${ngheo}</td>
                    <td style="${tdS}text-align:center;">${cNgheo}</td>
                </tr>`;
            }).join('');

            const sumHtml = hasStats ? `<tr>
                <td colspan="4" style="border:1px solid #334155;padding:4px 6px;background:#eff6ff;font-weight:bold;color:#1e3a8a;text-align:center;">TỔNG TOÀN TRƯỜNG</td>
                <td style="border:1px solid #334155;padding:4px 6px;background:#eff6ff;font-weight:bold;color:#1e3a8a;text-align:center;">${sumTotal}</td>
                <td style="border:1px solid #334155;padding:4px 6px;background:#eff6ff;font-weight:bold;color:#1e3a8a;text-align:center;">${sumFemale}</td>
                <td style="border:1px solid #334155;padding:4px 6px;background:#eff6ff;font-weight:bold;color:#1e3a8a;text-align:center;">${sumBoarding}</td>
                <td style="border:1px solid #334155;padding:4px 6px;background:#eff6ff;font-weight:bold;color:#1e3a8a;text-align:center;">${sumBoardingFemale}</td>
                <td style="border:1px solid #334155;padding:4px 6px;background:#eff6ff;font-weight:bold;color:#1e3a8a;text-align:center;">${sumDisabled}</td>
                <td style="border:1px solid #334155;padding:4px 6px;background:#eff6ff;font-weight:bold;color:#1e3a8a;text-align:center;">${sumPoor}</td>
                <td style="border:1px solid #334155;padding:4px 6px;background:#eff6ff;font-weight:bold;color:#1e3a8a;text-align:center;">${sumNearPoor}</td>
            </tr>` : '';

            const thS = 'border:1px solid #334155;padding:4px 6px;background:#dbeafe;font-weight:bold;text-align:center;';
            const htmlTable = `<table style="border-collapse:collapse;font-family:'Times New Roman',serif;font-size:12pt;">
                <thead><tr>
                    <th style="${thS}">#</th><th style="${thS}">Lớp</th><th style="${thS}">ID lớp</th><th style="${thS}">GVCN</th>
                    <th style="${thS}">TS</th><th style="${thS}">Nữ</th><th style="${thS}">BT</th><th style="${thS}">BT Nữ</th>
                    <th style="${thS}">KT</th><th style="${thS}">Nghèo</th><th style="${thS}">C.Nghèo</th>
                </tr></thead>
                <tbody>${rowsHtml}${sumHtml}</tbody>
            </table>`;

            const headerTsv = '#\tLớp\tID lớp\tGVCN\tTS\tNữ\tBT\tBT Nữ\tKT\tNghèo\tC.Nghèo';
            const canvasRows = [];
            const rowsTsv = classes.map((c, idx) => {
                const clsKey = String(c.tenLop || '').toUpperCase();
                const st = cachedStudentClassStats[clsKey] || null;
                const mapCount = (typeof cachedStudentsMap !== 'undefined' && cachedStudentsMap && Array.isArray(cachedStudentsMap[clsKey]))
                    ? cachedStudentsMap[clsKey].length : null;
                const ts = st ? st.total : (mapCount !== null ? mapCount : (c.siSo !== '' && c.siSo !== null && c.siSo !== undefined ? Number(c.siSo) : ''));
                const nu = st ? (st.female ?? 0) : '';
                const bt = st ? (st.boarding ?? 0) : '';
                const btn = st ? (st.boardingFemale ?? 0) : '';
                const kt = st ? (st.disabled ?? 0) : '';
                const ngheo = st ? (st.poor ?? 0) : '';
                const cNgheo = st ? (st.nearPoor ?? 0) : '';
                const isHr = hrIdSet.has(c.id) || hrIdSet.has(c.tenLop);
                canvasRows.push({
                    cells: [String(idx + 1), String(c.tenLop || ''), String(c.id || ''), String(c.tenGvcn || ''), String(ts), String(nu), String(bt), String(btn), String(kt), String(ngheo), String(cNgheo)],
                    isHr
                });
                return `${idx + 1}\t${c.tenLop}\t${c.id}\t${c.tenGvcn || ''}\t${ts}\t${nu}\t${bt}\t${btn}\t${kt}\t${ngheo}\t${cNgheo}`;
            });
            if (hasStats) {
                rowsTsv.push(`\t\t\tTỔNG TOÀN TRƯỜNG\t${sumTotal}\t${sumFemale}\t${sumBoarding}\t${sumBoardingFemale}\t${sumDisabled}\t${sumPoor}\t${sumNearPoor}`);
            }
            const tsv = [headerTsv, ...rowsTsv].join('\n');

            // Vẽ bảng PNG sắc nét (2x HiDPI) để dán vào Zalo thành ảnh, đồng thời giữ text/html + text/plain cho Excel
            async function buildTablePngBlob() {
                const headers = ['#', 'Lớp', 'ID lớp', 'GVCN', 'TS', 'Nữ', 'BT', 'BT Nữ', 'KT', 'Nghèo', 'C.Nghèo'];
                const widths = [34, 56, 112, 175, 44, 44, 44, 58, 42, 56, 68];
                const rowH = 26;
                const headH = 30;
                const pad = 12;
                const totalW = widths.reduce((a, b) => a + b, 0) + pad * 2;
                const totalRows = canvasRows.length + (hasStats ? 1 : 0);
                const totalH = headH + totalRows * rowH + pad * 2;
                const dpr = 2;
                const cv = document.createElement('canvas');
                cv.width = totalW * dpr;
                cv.height = totalH * dpr;
                const ctx = cv.getContext('2d');
                ctx.scale(dpr, dpr);
                ctx.fillStyle = '#ffffff';
                ctx.fillRect(0, 0, totalW, totalH);
                ctx.textBaseline = 'middle';

                const drawRow = (y, h, cells, opts = {}) => {
                    let x = pad;
                    cells.forEach((txt, ci) => {
                        const w = widths[ci];
                        if (opts.bg) {
                            ctx.fillStyle = opts.bg;
                            ctx.fillRect(x, y, w, h);
                        }
                        ctx.strokeStyle = '#334155';
                        ctx.lineWidth = 1;
                        ctx.strokeRect(x + 0.5, y + 0.5, w, h);
                        ctx.font = (opts.bold || ci === 1) ? 'bold 12px "Segoe UI", Arial, sans-serif' : '12px "Segoe UI", Arial, sans-serif';
                        ctx.fillStyle = opts.color || (ci === 1 && !opts.isHeader ? '#1d4ed8' : '#0f172a');
                        const alignLeft = !opts.isHeader && ci === 3;
                        ctx.textAlign = alignLeft ? 'left' : 'center';
                        const tx = alignLeft ? x + 6 : x + w / 2;
                        ctx.fillText(String(txt ?? ''), tx, y + h / 2, w - 10);
                        x += w;
                    });
                };

                drawRow(pad, headH, headers, { bg: '#dbeafe', bold: true, isHeader: true, color: '#0f172a' });
                let curY = pad + headH;
                canvasRows.forEach(r => {
                    drawRow(curY, rowH, r.cells, { bg: r.isHr ? '#fef9c3' : '#ffffff', bold: r.isHr });
                    curY += rowH;
                });
                if (hasStats) {
                    const sumW = widths[0] + widths[1] + widths[2] + widths[3];
                    ctx.fillStyle = '#eff6ff';
                    ctx.fillRect(pad, curY, sumW, rowH);
                    ctx.strokeStyle = '#334155';
                    ctx.strokeRect(pad + 0.5, curY + 0.5, sumW, rowH);
                    ctx.font = 'bold 12px "Segoe UI", Arial, sans-serif';
                    ctx.fillStyle = '#1e3a8a';
                    ctx.textAlign = 'center';
                    ctx.fillText('TỔNG TOÀN TRƯỜNG', pad + sumW / 2, curY + rowH / 2);
                    let sx = pad + sumW;
                    [sumTotal, sumFemale, sumBoarding, sumBoardingFemale, sumDisabled, sumPoor, sumNearPoor].forEach((val, i) => {
                        const w = widths[4 + i];
                        ctx.fillStyle = '#eff6ff';
                        ctx.fillRect(sx, curY, w, rowH);
                        ctx.strokeStyle = '#334155';
                        ctx.strokeRect(sx + 0.5, curY + 0.5, w, rowH);
                        ctx.fillStyle = '#1e3a8a';
                        ctx.fillText(String(val), sx + w / 2, curY + rowH / 2);
                        sx += w;
                    });
                }
                return await new Promise(resolve => cv.toBlob(resolve, 'image/png'));
            }

            if (typeof window.__dntShareFile === 'function') {
                try {
                    const pngBlob = await buildTablePngBlob();
                    if (pngBlob) {
                        const ok = await window.__dntShareFile(pngBlob, 'Danh_sach_lop.png', 'image/png');
                        if (ok) {
                            showToast(`📤 Đã mở chia sẻ ảnh bảng ${classes.length} lớp!`);
                            return;
                        }
                    }
                } catch (e) {
                    console.warn('⚠️ [VnEdu Tools - DNT] Chia sẻ ảnh DS Lớp lỗi:', e);
                }
            }

            let copiedDual = false;
            let copiedHtmlOnly = false;
            try {
                if (navigator.clipboard && typeof navigator.clipboard.write === 'function' && typeof ClipboardItem !== 'undefined') {
                    const pngPromise = buildTablePngBlob().then(b => {
                        if (!b) throw new Error('PNG null');
                        copiedDual = true;
                        return b;
                    });
                    await navigator.clipboard.write([new ClipboardItem({
                        'text/html': new Blob([htmlTable], { type: 'text/html' }),
                        'image/png': pngPromise
                    })]);
                    copiedHtmlOnly = true;
                }
            } catch (e) {
                console.warn('⚠️ [VnEdu Tools - DNT] Copy DS Lớp ClipboardItem lỗi:', e);
                copiedDual = false;
                copiedHtmlOnly = false;
            }

            if (!copiedHtmlOnly) {
                const holder = document.createElement('div');
                holder.style.cssText = 'position:fixed;left:-99999px;top:0;opacity:0;';
                holder.innerHTML = htmlTable;
                document.body.appendChild(holder);
                try {
                    const sel = window.getSelection();
                    const range = document.createRange();
                    range.selectNodeContents(holder);
                    sel.removeAllRanges();
                    sel.addRange(range);
                    copiedHtmlOnly = document.execCommand('copy');
                    sel.removeAllRanges();
                } catch (e) {
                    copiedHtmlOnly = false;
                } finally {
                    holder.remove();
                }
            }

            if (copiedDual) {
                showToast(`📋 Đã copy bảng ${classes.length} lớp (dán Excel thành bảng, Zalo thành ảnh)!`);
            } else if (copiedHtmlOnly) {
                showToast(`📋 Đã copy bảng ${classes.length} lớp (dán Ctrl+V vào Excel)!`);
            } else {
                showToast('❌ Trình duyệt chặn copy — thử lại hoặc chọn bảng thủ công!', true);
            }
        });
    }


    function renderLoginInfo(info) {
        latestLoginInfo = info || null;
        if (!info) {
            if (infoUpdatedAt) infoUpdatedAt.textContent = 'Chưa quét';
            if (infoHoTen) infoHoTen.value = '';
            if (infoEmail) infoEmail.value = '';
            if (infoSdt) infoSdt.value = '';
            if (infoNamHoc) infoNamHoc.value = '';
            if (infoTruongId) infoTruongId.value = '';
            if (infoUserId) infoUserId.value = '';
            if (infoGiaoVienId) infoGiaoVienId.value = '';
            if (infoMyToken) infoMyToken.value = '';
            if (infoToChuyenMon) infoToChuyenMon.value = '';
            if (infoToChuyenMonId) infoToChuyenMonId.value = '';
            return;
        }
        if (infoUpdatedAt) infoUpdatedAt.textContent = info.updatedAt ? `Lúc ${info.updatedAt}` : 'Đã cập nhật';
        if (infoHoTen) infoHoTen.value = info.hoTen || '';
        if (infoEmail) infoEmail.value = info.email || '';
        if (infoSdt) infoSdt.value = info.sdt || '';
        if (infoNamHoc) infoNamHoc.value = info.namHoc || '';
        if (infoTruongId) infoTruongId.value = info.truongId || '';
        if (infoUserId) infoUserId.value = info.myUserId || '';
        if (infoGiaoVienId) infoGiaoVienId.value = info.giaoVienId || '';
        if (infoMyToken) infoMyToken.value = info.myToken || '';
        if (infoToChuyenMon) infoToChuyenMon.value = info.toChuyenMonTen || '';
        if (infoToChuyenMonId) infoToChuyenMonId.value = info.toChuyenMonId || '';
        if (infoStatus) {
            const hasToken = Boolean(info.myToken);
            infoStatus.textContent = hasToken
                ? `✅ Đã nhận diện phiên đăng nhập${info.hoTen ? ` (${info.hoTen})` : ''}.`
                : 'ℹ️ Đã quét trang — nếu chưa thấy Token, hãy mở 1 chức năng bất kỳ trên vnEdu rồi bấm Quét lại.';
        }
    }

    document.querySelectorAll('.info-copy-btn').forEach(btn => {
        btn.addEventListener('click', async () => {
            const target = document.getElementById(btn.dataset.copy);
            const val = target ? target.value.trim() : '';
            if (!val) {
                showToast('Trường này đang trống!', true);
                return;
            }
            try {
                await navigator.clipboard.writeText(val);
                showToast('📋 Đã sao chép!');
            } catch (e) {
                if (target) {
                    const prevType = target.type;
                    target.type = 'text';
                    target.select();
                    document.execCommand('copy');
                    target.type = prevType;
                    showToast('📋 Đã sao chép!');
                }
            }
        });
    });

    if (toggleTokenVisBtn && infoMyToken) {
        toggleTokenVisBtn.addEventListener('click', () => {
            const isHidden = infoMyToken.type === 'password';
            infoMyToken.type = isHidden ? 'text' : 'password';
            toggleTokenVisBtn.textContent = isHidden ? '🙈' : '👁️';
        });
    }

    if (copyLoginInfoJsonBtn) {
        copyLoginInfoJsonBtn.addEventListener('click', async () => {
            const data = latestLoginInfo || {
                hoTen: infoHoTen?.value || '',
                email: infoEmail?.value || '',
                sdt: infoSdt?.value || '',
                namHoc: infoNamHoc?.value || '',
                truongId: infoTruongId?.value || '',
                myUserId: infoUserId?.value || '',
                giaoVienId: infoGiaoVienId?.value || '',
                myToken: infoMyToken?.value || ''
            };
            const text = JSON.stringify({
                hoTen: data.hoTen || '',
                email: data.email || '',
                sdt: data.sdt || '',
                namHoc: data.namHoc || '',
                truongId: data.truongId || '',
                myUserId: data.myUserId || '',
                giaoVienId: data.giaoVienId || '',
                myToken: data.myToken || ''
            }, null, 2);
            try {
                await navigator.clipboard.writeText(text);
                showToast('📋 Đã sao chép JSON thông tin!');
            } catch (e) {
                showToast('❌ Không thể sao chép vào clipboard', true);
            }
        });
    }

    if (syncNameToAutoSignBtn) {
        syncNameToAutoSignBtn.addEventListener('click', async () => {
            const name = infoHoTen ? infoHoTen.value.trim() : '';
            if (!name) {
                showToast('Chưa có Họ và tên để đồng bộ!', true);
                return;
            }
            if (tenGiaoVienInput) {
                tenGiaoVienInput.value = name;
            }
            const lopCN = infoLopCN ? infoLopCN.value.trim() : '';
            if (lopCN && chuNhiemLopInput) {
                chuNhiemLopInput.value = lopCN;
            }
            await saveAutoSignData();
            const msg = lopCN ? `✅ Đã đồng bộ "${name}" & lớp CN "${lopCN}" sang Ký SĐB.` : `✅ Đã đồng bộ "${name}" sang tab Ký SĐB.`;
            showToast(msg);
            if (infoStatus) infoStatus.textContent = msg;
        });
    }

    const infoSessionDetails = document.getElementById('infoSessionDetails');
    if (infoSessionDetails) {
        storageGet(['infoSessionOpen']).then(st => {
            if (st.infoSessionOpen === true) infoSessionDetails.open = true;
        });
        infoSessionDetails.addEventListener('toggle', () => {
            storageSet({ infoSessionOpen: infoSessionDetails.open });
        });
    }

    if (quickRefreshLoginInfoBtn) {
        quickRefreshLoginInfoBtn.addEventListener('click', (e) => {
            e.preventDefault();
            e.stopPropagation();
            if (!hasChromeRuntime) return;
            if (infoStatus) infoStatus.textContent = '🔄 Đang quét nhanh lại thông tin đăng nhập trên trang vnEdu...';
            chrome.runtime.sendMessage({ action: 'REFRESH_LOGIN_INFO' }, (response) => {
                if (chrome.runtime.lastError || (response && !response.success)) {
                    if (infoStatus) infoStatus.textContent = '❌ ' + (chrome.runtime.lastError?.message || response?.error || 'Không kết nối được tab vnEdu');
                } else {
                    showToast('🔄 Đã quét lại thông tin phiên đăng nhập');
                }
            });
            if (!cachedStudentClassStats || Object.keys(cachedStudentClassStats).length === 0) {
                chrome.runtime.sendMessage({ action: 'REFRESH_STUDENTS' }, () => { void chrome.runtime.lastError; });
            }
        });
    }

    if (refreshLoginInfoBtn) {
        refreshLoginInfoBtn.addEventListener('click', () => {
            if (!hasChromeRuntime) return;
            const origText = refreshLoginInfoBtn.textContent;
            refreshLoginInfoBtn.disabled = true;
            refreshLoginInfoBtn.textContent = '⏳ Đang quét & tải...';
            if (infoStatus) infoStatus.textContent = '🔄 Đang quét lại thông tin & tải dữ liệu học sinh Mẫu 3...';

            chrome.runtime.sendMessage({ action: 'REFRESH_LOGIN_INFO' }, (response) => {
                if (chrome.runtime.lastError || (response && !response.success)) {
                    if (infoStatus) infoStatus.textContent = '❌ ' + (chrome.runtime.lastError?.message || response?.error || 'Không kết nối được tab vnEdu');
                }
            });

            chrome.runtime.sendMessage({ action: 'FETCH_BOARDING_MAU3' }, (resp) => {
                refreshLoginInfoBtn.disabled = false;
                refreshLoginInfoBtn.textContent = origText;
                const res = resp?.result || resp;
                if (chrome.runtime.lastError || !resp?.success || !res || !res.ok) {
                    const errMsg = chrome.runtime.lastError?.message || resp?.error || res?.error || 'Không tải được Mẫu 3';
                    if (infoStatus) infoStatus.textContent = '⚠️ Đã quét thông tin nhưng tải Mẫu 3 lỗi: ' + errMsg;
                    showToast('⚠️ ' + errMsg, true);
                    return;
                }
                const msg = `✅ Đã quét & tải: BT ${res.totalBt} (${res.totalBtNu} nữ) • KT ${res.totalKt ?? 0} • Nghèo ${res.totalNgheo ?? 0} • C.Nghèo ${res.totalCanNgheo ?? 0}`;
                if (infoStatus) infoStatus.textContent = msg;
                showToast(msg);
            });
        });
    }

    // ==================== UNIFIED EXPORT / IMPORT JSON ====================
    const exportConfigBtn = document.getElementById('exportConfigBtn');
    const importConfigBtn = document.getElementById('importConfigBtn');
    const importFileInput = document.getElementById('importFileInput');

    exportConfigBtn.addEventListener('click', () => {
        const autoState = collectAutoSignState();
        const soKetCfg = collectSoKetConfig();
        const upGaState = collectUpGaState();
        const lbgCfg = collectLbgConfig();
        const version = (hasChromeRuntime && chrome.runtime.getManifest) ? chrome.runtime.getManifest().version : '1.4';

        const exportData = {
            format: 'vnEdu_DNT',
            version,
            exportedAt: new Date().toISOString(),
            savedConfig: autoState.savedConfig,
            savedTasks: autoState.savedTasks.filter(t => t.lop.trim() || t.mon.trim()),
            signAllKHDH: autoState.signAllKHDH,
            soKetConfigV2: soKetCfg,
            vneduConfig: upGaState.vneduConfig,
            vneduRows: upGaState.vneduRows.filter(r => r.mon.trim() || r.phanMon.trim() || r.lopDay.trim()),
            upGaEnabled: upGaState.upGaEnabled,
            lbgConfig: lbgCfg,
            savedStudentsByClass: cachedStudentsMap || null
        };

        const blob = new Blob([JSON.stringify(exportData, null, 2)], { type: 'application/json' });
        const url = URL.createObjectURL(blob);
        const a = document.createElement('a');
        a.href = url;
        a.download = `vnEdu_Tools_DNT_${(autoState.savedConfig.tenGiaoVien || 'DNT').replace(/\s+/g, '_')}.json`;
        a.click();
        URL.revokeObjectURL(url);
        showToast('💾 Đã xuất file cấu hình tổng hợp!');
    });

    importConfigBtn.addEventListener('click', () => importFileInput.click());
    importFileInput.addEventListener('change', (e) => {
        const file = e.target.files?.[0];
        if (!file) return;
        const reader = new FileReader();
        reader.onload = async (ev) => {
            try {
                const parsed = JSON.parse(ev.target.result);
                if (parsed.savedConfig) applyAutoSignConfig(parsed.savedConfig);
                if (Array.isArray(parsed.savedTasks)) renderTaskRows(parsed.savedTasks);
                if (typeof parsed.signAllKHDH === 'boolean' && signAllKHDHInput) {
                    signAllKHDHInput.checked = parsed.signAllKHDH;
                    updateTaskListVisibility(parsed.signAllKHDH);
                }
                if (parsed.soKetConfigV2) applySoKetConfig(parsed.soKetConfigV2);
                if (parsed.vneduConfig) {
                    loaiGiaoAnInput.value = parsed.vneduConfig.loaiGiaoAn || '';
                    toChuyenMonInput.value = parsed.vneduConfig.toChuyenMon || '';
                    doLechTuanInput.value = parsed.vneduConfig.doLechTuan || '';
                }
                if (Array.isArray(parsed.vneduRows)) renderUpGaRows(parsed.vneduRows);
                if (typeof parsed.upGaEnabled === 'boolean') {
                    upGaEnabledToggle.checked = parsed.upGaEnabled;
                }
                if (parsed.lbgConfig) applyLbgConfig(parsed.lbgConfig);
                if (parsed.savedStudentsByClass && typeof parsed.savedStudentsByClass === 'object') {
                    await storageSet({ savedStudentsByClass: parsed.savedStudentsByClass });
                    updateStudentSummary(parsed.savedStudentsByClass);
                }

                await Promise.all([saveAutoSignData(), saveSoKetConfig(), saveUpGaData(false), saveLbgConfig()]);
                showToast('📂 Đã nạp cấu hình thành công!');
            } catch (err) {
                showToast('❌ File cấu hình không hợp lệ!', true);
            }
            importFileInput.value = '';
        };
        reader.readAsText(file);
    });

    // ==================== AUTO-SAVE & STUDENT LISTENERS (MODULE 1) ====================
    function detectCurrentSchoolWeekVn(schoolWeeksList, lbgLessons = []) {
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

        const swArr = Array.isArray(schoolWeeksList) ? schoolWeeksList : (Array.isArray(schoolWeeksList?.weeks) ? schoolWeeksList.weeks : []);
        if (swArr.length > 0) {
            const normSw = swArr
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

            const exact = normSw.find(w => todayUtcMs >= w.startMs && todayUtcMs <= w.endMs);
            if (exact) return exact.tuan;
            const started = normSw.filter(w => w.startMs <= todayUtcMs);
            if (started.length > 0) return started[started.length - 1].tuan;
        }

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
            const exactLbg = lbgWeeks.find(w => todayUtcMs >= w.startMs && todayUtcMs <= w.endMs);
            if (exactLbg) return exactLbg.tuan;
            const startedLbg = lbgWeeks.filter(w => w.startMs <= todayUtcMs);
            if (startedLbg.length > 0) return startedLbg[startedLbg.length - 1].tuan;
        }

        return 0;
    }

    function populateAutoSignKhdhWeeks(khdhData, schoolWeeksList) {
        if (!autoSignKhdhWeekSelect) return;
        const prev = autoSignKhdhWeekSelect.value || 'CURRENT';
        const wkSet = new Set();
        (khdhData?.lessons || []).forEach(l => {
            const wn = parseInt(String(l.weekKey || '').replace(/\D/g, ''), 10);
            if (wn >= 1 && wn <= 40) wkSet.add(wn);
        });
        (schoolWeeksList || []).forEach(w => {
            if (w && w.tuan >= 1 && w.tuan <= 40) wkSet.add(Number(w.tuan));
        });
        const sorted = Array.from(wkSet).sort((a, b) => a - b);

        let curWk = detectCurrentSchoolWeekVn(schoolWeeksList, khdhData?.lessons || []);
        if (!curWk && sorted.length > 0) curWk = sorted[sorted.length - 1];

        let optsHtml = `<option value="CURRENT">Tuần hiện tại${curWk ? ' (Tuần ' + curWk + ')' : ''}</option>`;
        optsHtml += '<option value="ALL">Tất cả tuần</option>';
        sorted.forEach(w => {
            optsHtml += `<option value="${w}">Tuần ${w}</option>`;
        });
        autoSignKhdhWeekSelect.innerHTML = optsHtml;
        if (prev === 'CURRENT' || prev === 'ALL' || sorted.includes(Number(prev))) {
            autoSignKhdhWeekSelect.value = prev;
        }
    }

    function applyKhdhToSignTasks(khdhData, schoolWeeksList) {
        const lessons = khdhData?.lessons || [];
        if (!lessons.length) return 0;

        let targetWeek = autoSignKhdhWeekSelect ? autoSignKhdhWeekSelect.value : 'CURRENT';
        if (targetWeek === 'CURRENT') {
            const curWk = detectCurrentSchoolWeekVn(schoolWeeksList, lessons);
            if (curWk > 0) {
                targetWeek = String(curWk);
            } else {
                let maxW = 0;
                lessons.forEach(l => {
                    const wn = parseInt(String(l.weekKey || '').replace(/\D/g, ''), 10);
                    if (wn > maxW) maxW = wn;
                });
                targetWeek = maxW > 0 ? String(maxW) : 'ALL';
            }
        }

        const filtered = targetWeek === 'ALL'
            ? lessons
            : lessons.filter(l => {
                const wn = parseInt(String(l.weekKey || '').replace(/\D/g, ''), 10);
                return String(wn) === String(targetWeek);
            });

        const pairSet = new Map();
        filtered.forEach(l => {
            const lop = String(l.lop || '').trim().toUpperCase();
            const mon = String(l.mon || '').trim();
            if (!lop || !mon) return;
            const key = `${lop}||${mon.toLowerCase()}`;
            if (!pairSet.has(key)) pairSet.set(key, { lop, mon });
        });

        const tasks = Array.from(pairSet.values()).sort((a, b) =>
            a.lop.localeCompare(b.lop, undefined, { numeric: true }) || a.mon.localeCompare(b.mon, 'vi')
        );
        if (tasks.length === 0) return 0;

        renderTaskRows(tasks);
        if (signAllKHDHInput && signAllKHDHInput.checked) {
            signAllKHDHInput.checked = false;
            updateTaskListVisibility(false);
        }
        saveAutoSignData();
        return { count: tasks.length, weekLabel: targetWeek === 'ALL' ? 'Tất cả tuần' : `Tuần ${targetWeek}` };
    }

    if (syncTasksFromKhdhBtn) {
        syncTasksFromKhdhBtn.addEventListener('click', () => {
            const resSync = applyKhdhToSignTasks(cachedKhdhData, cachedSchoolWeeksForOt);
            if (resSync && resSync.count > 0) {
                showToast(`✅ Đã cập nhật ${resSync.count} lớp-môn từ KHDH (${resSync.weekLabel})!`);
                return;
            }
            if (!cachedKhdhData || !cachedKhdhData.lessons || cachedKhdhData.lessons.length === 0) {
                syncTasksFromKhdhBtn.disabled = true;
                syncTasksFromKhdhBtn.textContent = '⏳ Đang tải...';
                if (hasChromeRuntime) {
                    chrome.runtime.sendMessage({ action: 'SYNC_UPGA_FROM_LBG', hocKy: 'ALL' }, () => {
                        syncTasksFromKhdhBtn.disabled = false;
                        syncTasksFromKhdhBtn.textContent = '🔄 Theo KHDH';
                        storageGet(['lbgKhdhData', 'schoolWeeks']).then(st => {
                            if (st.schoolWeeks) cachedSchoolWeeksForOt = st.schoolWeeks;
                            if (st.lbgKhdhData) {
                                cachedKhdhData = st.lbgKhdhData;
                                populateAutoSignKhdhWeeks(cachedKhdhData, cachedSchoolWeeksForOt);
                                const r2 = applyKhdhToSignTasks(cachedKhdhData, cachedSchoolWeeksForOt);
                                if (r2 && r2.count > 0) {
                                    showToast(`✅ Đã cập nhật ${r2.count} lớp-môn từ KHDH (${r2.weekLabel})!`);
                                    return;
                                }
                            }
                            showToast('⚠️ Chưa có tiết nào trong KHDH cho tuần đã chọn!', true);
                        });
                    });
                } else {
                    syncTasksFromKhdhBtn.disabled = false;
                    syncTasksFromKhdhBtn.textContent = '🔄 Theo KHDH';
                }
            } else {
                showToast('⚠️ Tuần đã chọn không có tiết nào trong KHDH!', true);
            }
        });
    }

    function setupAutoSignListeners() {
        [
            nhanXetInput, nhanXetKiemTraInput, dauHieuNhanBietInput, diemInput,
            chuNhiemLopInput, yKienNhanXetInput, tenGiaoVienInput,
            kiemTraMiengInput, ktMinHsInput, ktMaxHsInput, ktMinDiemInput, ktMaxDiemInput, ktXacSuatNhapDiemInput
        ].forEach(el => {
            if (el) el.addEventListener('input', () => saveAutoSignData());
        });
        if (dauHieuKhongDauChk) dauHieuKhongDauChk.addEventListener('change', () => saveAutoSignData());

        doMoGiaoDienInput.addEventListener('input', () => {
            applyOpacityPreview(doMoGiaoDienInput.value);
            saveAutoSignData();
        });

        if (autoSignOnLoadChk) {
        autoSignOnLoadChk.addEventListener('change', async () => {
            const isAuto = autoSignOnLoadChk.checked;
            if (runApiSignBtn && !runApiSignBtn.textContent.includes('Đang ký')) {
                runApiSignBtn.disabled = false;
                runApiSignBtn.style.opacity = '1';
            }
            await saveAutoSignData();
            if (isAuto && hasChromeRuntime) {
                chrome.runtime.sendMessage({ action: 'TRIGGER_SILENT_AUTO_SIGN' }, () => { void chrome.runtime.lastError; });
            }
            const isAfterLesson = Boolean(autoSignAfterLessonChk && autoSignAfterLessonChk.checked);
            const afterT = (autoSignAfterTimeInput && /^\d{2}:\d{2}$/.test(autoSignAfterTimeInput.value)) ? autoSignAfterTimeInput.value : '17:00';
            showToast(isAuto ? (isAfterLesson ? '🤖 Đã BẬT Ký tự động SĐB (ngay sau tiết dạy)!' : `🤖 Đã BẬT Ký tự động SĐB (từ sau ${afterT})!`) : '✋ Đã TẮT Ký tự động SĐB');
        });
    }
        if (autoSignAfterTimeInput) {
            autoSignAfterTimeInput.addEventListener('change', async () => {
                const rawT = String(autoSignAfterTimeInput.value || '17:00').trim();
                const validT = /^\d{2}:\d{2}$/.test(rawT) ? rawT : '17:00';
                autoSignAfterTimeInput.value = validT;
                await saveAutoSignData();
                if (autoSignOnLoadChk && autoSignOnLoadChk.checked && hasChromeRuntime) {
                    chrome.runtime.sendMessage({ action: 'TRIGGER_SILENT_AUTO_SIGN' }, () => { void chrome.runtime.lastError; });
                }
                showToast(`⏰ Ký SĐB tự động sẽ chạy từ sau ${validT} hằng ngày`);
            });
        }
    [xepLoaiInput, tocDoChayInput, ghiDeSdbInput, ghiDeGVCNInput, autoCheckThongKeInput, amBaoHoanTatInput, autoFilterDsSdbInput, autoLoadStudentsChk, ktKieuTenInput].forEach(el => {
            if (el) el.addEventListener('change', () => saveAutoSignData());
        });

        if (randomKTMiengChk) {
            randomKTMiengChk.addEventListener('change', () => {
                const isRand = randomKTMiengChk.checked;
                updateKtRandomUI(isRand);
                saveAutoSignData();
                if (isRand && cachedStudentsCount === 0) {
                    showToast('Đang chờ tải DS học sinh từ vnEdu (hoặc bấm "🔄 Tải lại DS")!', true);
                }
            });
        }

        if (reloadStudentsBtn) {
            reloadStudentsBtn.addEventListener('click', () => {
                reloadStudentsBtn.disabled = true;
                reloadStudentsBtn.textContent = '⏳ Đang tải...';
                if (hasChromeRuntime) {
                    chrome.runtime.sendMessage({ action: 'REFRESH_STUDENTS' }, (response) => {
                        reloadStudentsBtn.disabled = false;
                        reloadStudentsBtn.textContent = '🔄 Tải lại DS';
                        if (chrome.runtime.lastError || !response || !response.success) {
                            showToast('❌ ' + (chrome.runtime.lastError?.message || response?.error || 'Không tải được DS'), true);
                            return;
                        }
                        const r = response.result;
                        if (r && r.ok) {
                            showToast(`✅ Đã tải ${r.totalHs} HS (${r.classCount} lớp)!`);
                        } else {
                            showToast('❌ ' + (r?.error || 'Không tải được DS học sinh'), true);
                        }
                    });
                } else {
                    reloadStudentsBtn.disabled = false;
                    reloadStudentsBtn.textContent = '🔄 Tải lại DS';
                }
            });
        }
        if (modalCopyTsvBtn) {
            modalCopyTsvBtn.addEventListener('click', async () => {
                if (!cachedStudentsMap) return;
                const lines = [];
                Object.keys(cachedStudentsMap).sort((a, b) => a.localeCompare(b, undefined, { numeric: true })).forEach(cls => {
                    (cachedStudentsMap[cls] || []).forEach(name => lines.push(`${name}\t${cls}`));
                });
                try {
                    await navigator.clipboard.writeText(lines.join('\n'));
                    showToast('📋 Đã copy Họ tên + Lớp (Excel)!');
                } catch (e) {}
            });
        }
        if (modalCopyJsonBtn) {
            modalCopyJsonBtn.addEventListener('click', async () => {
                if (!cachedStudentsMap) return;
                const arr = [];
                Object.keys(cachedStudentsMap).sort((a, b) => a.localeCompare(b, undefined, { numeric: true })).forEach(cls => {
                    (cachedStudentsMap[cls] || []).forEach(name => arr.push({ ho_ten: name, lop: cls }));
                });
                try {
                    await navigator.clipboard.writeText(JSON.stringify(arr));
                    showToast('📋 Đã copy JSON danh sách HS!');
                } catch (e) {}
            });
        }

        if (studentDataSummary) {
            studentDataSummary.addEventListener('click', openStudentModal);
        }
        if (studentModalClose) {
            studentModalClose.addEventListener('click', closeStudentModal);
        }
        if (studentModalBackdrop) {
            studentModalBackdrop.addEventListener('click', (e) => {
                if (e.target === studentModalBackdrop) closeStudentModal();
            });
        }
        if (studentModalClassFilter) {
            studentModalClassFilter.addEventListener('change', renderStudentModalRows);
        }
        if (studentModalSearch) {
            studentModalSearch.addEventListener('input', renderStudentModalRows);
        }

        if (signAllKHDHInput) signAllKHDHInput.addEventListener('change', () => {
            if (signAllKHDHInput) updateTaskListVisibility(signAllKHDHInput.checked);
            saveAutoSignData();
        });

        if (taskBody) taskBody.addEventListener('input', () => saveAutoSignData());
        configSection.addEventListener('toggle', () => saveAutoSignData());
        if (taskListSection) taskListSection.addEventListener('toggle', () => saveAutoSignData());
    }

    // ==================== MODULE 5: KHĐH (LỊCH BÁO GIẢNG & CẢNH BÁO NHẢY TIẾT) ====================
    const khdhSummaryPill = document.getElementById('khdhSummaryPill');
    const khdhHocKy = document.getElementById('khdhHocKy');
    const khdhReloadBtn = document.getElementById('khdhReloadBtn');
    const khdhCopyReportBtn = document.getElementById('khdhCopyReportBtn');
    const khdhMinConsecutiveWeeks = document.getElementById('khdhMinConsecutiveWeeks');
    const khdhAnalysisList = document.getElementById('khdhAnalysisList');
    const khdhSkippedDetails = document.getElementById('khdhSkippedDetails');
    const khdhSkippedSummary = document.getElementById('khdhSkippedSummary');
    const khdhSkippedList = document.getElementById('khdhSkippedList');
    const khdhTableTitle = document.getElementById('khdhTableTitle');
    const khdhOnlyErrorChk = document.getElementById('khdhOnlyErrorChk');
    const khdhFilterMon = document.getElementById('khdhFilterMon');
    const khdhFilterLop = document.getElementById('khdhFilterLop');
    const khdhFilterTuan = document.getElementById('khdhFilterTuan');
    const khdhSearchInput = document.getElementById('khdhSearchInput');
    const khdhLessonsTbody = document.getElementById('khdhLessonsTbody');

    let cachedKhdhData = null;

    function escKhdh(s) {
        return String(s ?? '').replace(/[&<>"']/g, m => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[m]));
    }

    function parseLessonDateMsForSort(ls) {
        const raw = String(ls?.ngayFull || ls?.ngay || '').trim();
        if (raw) {
            const mFull = raw.match(/(\d{1,2})[\/\-.](\d{1,2})[\/\-.](\d{2,4})/);
            if (mFull) {
                const dd = parseInt(mFull[1], 10);
                const mm = parseInt(mFull[2], 10);
                let yy = parseInt(mFull[3], 10);
                if (yy < 100) yy += 2000;
                if (mm >= 1 && mm <= 12 && dd >= 1 && dd <= 31) {
                    return new Date(yy, mm - 1, dd).getTime();
                }
            }
            const mIso = raw.match(/(\d{4})-(\d{1,2})-(\d{1,2})/);
            if (mIso) {
                return new Date(parseInt(mIso[1], 10), parseInt(mIso[2], 10) - 1, parseInt(mIso[3], 10)).getTime();
            }
            const mShort = raw.match(/(\d{1,2})[\/\-.](\d{1,2})/);
            if (mShort) {
                const dd = parseInt(mShort[1], 10);
                const mm = parseInt(mShort[2], 10);
                if (mm >= 1 && mm <= 12 && dd >= 1 && dd <= 31) {
                    const now = new Date();
                    const syStart = (now.getMonth() + 1) >= 8 ? now.getFullYear() : (now.getFullYear() - 1);
                    const yy = mm >= 8 ? syStart : (syStart + 1);
                    return new Date(yy, mm - 1, dd).getTime();
                }
            }
        }
        return 0;
    }

    function compareLessonsRecentDateThenClass(a, b) {
        const la = a.ls || a;
        const lb = b.ls || b;
        const da = parseLessonDateMsForSort(la);
        const db = parseLessonDateMsForSort(lb);
        if (da !== db) return db - da;

        const wa = parseInt(String(la.weekKey || la.weekLabel || '').replace(/\D/g, ''), 10) || 0;
        const wb = parseInt(String(lb.weekKey || lb.weekLabel || '').replace(/\D/g, ''), 10) || 0;
        if (wa !== wb) return wb - wa;

        const parseThu = (x) => {
            if (x.thuNum) return parseInt(x.thuNum, 10) || 0;
            const s = String(x.thu || '').toLowerCase();
            if (/chủ\s*nhật|chu\s*nhat|\bcn\b/.test(s)) return 8;
            const m = s.match(/\b([2-8])\b/);
            return m ? parseInt(m[1], 10) : 0;
        };
        const ta = parseThu(la);
        const tb = parseThu(lb);
        if (ta !== tb) return tb - ta;

        const lopCmp = String(la.lop || '').localeCompare(String(lb.lop || ''), 'vi', { numeric: true, sensitivity: 'base' });
        if (lopCmp !== 0) return lopCmp;

        return String(la.tietTkb || '').localeCompare(String(lb.tietTkb || ''), 'vi', { numeric: true, sensitivity: 'base' });
    }

    function renderKhdhLessonsTable() {
        if (!khdhLessonsTbody) return;
        const lessons = cachedKhdhData?.lessons || [];
        const issueMap = cachedKhdhData?.analysis?.lessonIssuesMap || {};

        if (!lessons.length) {
            khdhTableTitle.textContent = '📋 Chi tiết Lịch báo giảng (0 tiết)';
            khdhLessonsTbody.innerHTML = '<tr><td colspan="7" style="text-align:center;color:#94a3b8;padding:10px;">Chưa có dữ liệu Lịch báo giảng</td></tr>';
            return;
        }

        const fMon = khdhFilterMon ? khdhFilterMon.value : '';
        const fLop = khdhFilterLop ? khdhFilterLop.value : '';
        const fTuan = khdhFilterTuan ? khdhFilterTuan.value : '';
        const q = (khdhSearchInput ? khdhSearchInput.value : '').trim().toLowerCase();
        const onlyErr = khdhOnlyErrorChk ? khdhOnlyErrorChk.checked : false;

        const filtered = [];
        for (let i = 0; i < lessons.length; i++) {
            const ls = lessons[i];
            const label = ls.phanMon ? `${ls.mon} (${ls.phanMon})` : ls.mon;
            const errs = issueMap[i] || [];
            if (fMon && label !== fMon) continue;
            if (fLop && ls.lop !== fLop) continue;
            if (fTuan && (ls.weekLabel || '') !== fTuan) continue;
            if (onlyErr && errs.length === 0) continue;
            if (q) {
                const hay = `${ls.tenBai || ''} ${ls.ghiChu || ''} ${label} ${ls.lop || ''} ${ls.ppctRaw || ''}`.toLowerCase();
                if (!hay.includes(q)) continue;
            }
            filtered.push({ ls, label, errs });
        }

        filtered.sort(compareLessonsRecentDateThenClass);
        khdhTableTitle.textContent = `📋 Chi tiết Lịch báo giảng (${filtered.length}/${lessons.length} tiết)`;
        if (!filtered.length) {
            khdhLessonsTbody.innerHTML = '<tr><td colspan="7" style="text-align:center;color:#94a3b8;padding:10px;">Không có dòng nào khớp bộ lọc</td></tr>';
            return;
        }

        khdhLessonsTbody.innerHTML = filtered.slice(0, 500).map(({ ls, label, errs }) => {
            const hasErr = errs.length > 0;
            const dayCell = [ls.thu, ls.ngay ? ls.ngay.slice(0, 5) : ''].filter(Boolean).join(' ');
            const errHtml = hasErr ? errs.map(e => `<span class="khdh-row-err-tag">⚠️ ${escKhdh(e)}</span>`).join('') : '';
            const noteHtml = ls.ghiChu ? ` <span style="color:#64748b;">[${escKhdh(ls.ghiChu)}]</span>` : '';
            return `<tr class="${hasErr ? 'khdh-row-err' : ''}">` +
                `<td style="white-space:nowrap;">${escKhdh(ls.weekLabel || '')}</td>` +
                `<td style="white-space:nowrap;">${escKhdh(dayCell)}</td>` +
                `<td style="text-align:center;">${escKhdh(ls.tietTkb || '')}</td>` +
                `<td style="font-weight:700;color:#1d4ed8;">${escKhdh(ls.lop || '')}</td>` +
                `<td>${escKhdh(label)}</td>` +
                `<td style="text-align:center;font-weight:700;">${escKhdh(ls.ppctRaw || '—')}</td>` +
                `<td>${escKhdh(ls.tenBai || '')}${noteHtml}${errHtml}</td>` +
                `</tr>`;
        }).join('');
    }

    function renderKhdhData(data) {
        cachedKhdhData = data || null;
        if (!khdhSummaryPill || !khdhAnalysisList) return;

        khdhSummaryPill.classList.remove('ok', 'warn');
        if (!data || !Array.isArray(data.lessons) || data.lessons.length === 0) {
            khdhSummaryPill.textContent = '⏳ Chưa có dữ liệu LBG — Bấm "Tải LBG"';
            khdhAnalysisList.innerHTML = '<div class="khdh-empty">Bấm <b>🔄 Tải LBG</b> hoặc tải lại trang vnEdu để phân tích nhảy tiết PPCT.</div>';
            if (khdhSkippedDetails) khdhSkippedDetails.style.display = 'none';
            renderKhdhLessonsTable();
            return;
        }

        if (khdhHocKy && data.hocKy) khdhHocKy.value = data.hocKy;
        const an = data.analysis || { analyzed: [], skipped: [], totalIssues: 0, totalLessons: data.lessons.length };
        const errGroups = (an.analyzed || []).filter(g => g.issues && g.issues.length > 0).length;

        if (an.totalIssues > 0) {
            khdhSummaryPill.classList.add('warn');
            khdhSummaryPill.textContent = `⚠️ ${an.totalIssues} lỗi (${errGroups}/${an.analyzed.length} môn-lớp) • ${data.lessons.length} tiết`;
        } else {
            khdhSummaryPill.classList.add('ok');
            khdhSummaryPill.textContent = `✅ Chuẩn 0 lỗi (${an.analyzed.length} môn-lớp • ${data.lessons.length} tiết)`;
        }

        if (!an.analyzed || an.analyzed.length === 0) {
            khdhAnalysisList.innerHTML = '<div class="khdh-empty">Không có môn/lớp nào đủ từ 2 tuần liên tục trở lên.</div>';
        } else {
            khdhAnalysisList.innerHTML = an.analyzed.map(g => {
                const hasErr = g.issues && g.issues.length > 0;
                const rangeTxt = (g.firstPpct !== null && g.lastPpct !== null) ? `PPCT ${g.firstPpct}→${g.lastPpct}` : 'Chưa rõ PPCT';
                const badge = hasErr
                    ? `<span class="khdh-badge-err">⚠️ ${g.issues.length} lỗi</span>`
                    : `<span class="khdh-badge-ok">✅ Chuẩn</span>`;
                const errListHtml = hasErr
                    ? `<ul class="khdh-err-lines">${g.issues.map(it => `<li>${escKhdh(it.text)}</li>`).join('')}</ul>`
                    : '';
                return `<div class="khdh-grp-item ${hasErr ? 'has-err' : ''}" data-mon="${escKhdh(g.label)}" data-lop="${escKhdh(g.lop)}" title="Bấm để lọc bảng LBG bên dưới theo môn và lớp này">` +
                    `<div class="khdh-grp-head">` +
                    `<div><span class="khdh-grp-title">${escKhdh(g.lop)} — ${escKhdh(g.label)}</span> <span class="khdh-grp-meta">(${g.lessonCount} tiết • ${g.distinctWeeks} tuần • ${rangeTxt})</span></div>` +
                    `${badge}</div>${errListHtml}</div>`;
            }).join('');
        }

        if (khdhSkippedDetails && an.skipped && an.skipped.length > 0) {
            khdhSkippedDetails.style.display = '';
            const minW = Math.max(1, parseInt(khdhMinConsecutiveWeeks?.value, 10) || 2);
            khdhSkippedSummary.textContent = `⏭️ Đã bỏ qua ${an.skipped.length} môn-lớp dưới ${minW} tuần liên tục (có khả năng dạy thay)`;
            khdhSkippedList.innerHTML = an.skipped.map(s =>
                `• <b>${escKhdh(s.lop)} — ${escKhdh(s.label)}</b>: ${escKhdh(s.reason)}`
            ).join('<br>');
        } else if (khdhSkippedDetails) {
            khdhSkippedDetails.style.display = 'none';
        }

        if (sdbFetchDetailBox && Array.isArray(data.classBreakdown) && data.classBreakdown.length > 0) {
            const byKhoi = new Map();
            let classesWithData = 0;
            data.classBreakdown.forEach(c => {
                if (c.count > 0) classesWithData++;
                const k = c.khoi || 'Khác';
                if (!byKhoi.has(k)) byKhoi.set(k, []);
                byKhoi.get(k).push(c);
            });
            sdbFetchDetailBox.style.display = '';
            sdbFetchDetailSummary.textContent = `📊 Chi tiết tải: ${classesWithData}/${data.classBreakdown.length} lớp có tiết • Tuần ${data.tuTuan || 1}–${data.denTuan || '?'} (${data.fetchedRequests || 0} mới, ${data.cacheHits || 0} đệm • ${data.elapsedSec || '?'}s)`;
            const khoiLines = Array.from(byKhoi.entries())
                .sort((a, b) => (parseInt(a[0], 10) || 99) - (parseInt(b[0], 10) || 99))
                .map(([k, list]) => {
                    const tot = list.reduce((s, x) => s + x.count, 0);
                    const chips = list.map(x => x.count > 0
                        ? `<b style="color:#047857;">${escKhdh(x.tenLop)} (${x.count})</b>`
                        : `<span style="color:#94a3b8;">${escKhdh(x.tenLop)} (0)</span>`
                    ).join(', ');
                    return `<b>Khối ${escKhdh(k)}</b> [${tot} tiết]: ${chips}`;
                });
            sdbFetchDetailBody.innerHTML = `<div><b>GV lọc:</b> ${escKhdh(data.teacherName || '—')} | <b>Cập nhật:</b> ${escKhdh(data.updatedAt || '')}</div>` + khoiLines.join('<br>');
        } else if (sdbFetchDetailBox) {
            sdbFetchDetailBox.style.display = 'none';
        }

                const mons = Array.from(new Set(data.lessons.map(l => l.phanMon ? `${l.mon} (${l.phanMon})` : l.mon))).sort((a, b) => a.localeCompare(b, 'vi'));
        const lops = Array.from(new Set(data.lessons.map(l => l.lop))).sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
        const tuans = Array.from(new Set(data.lessons.map(l => l.weekLabel).filter(Boolean))).sort((a, b) => a.localeCompare(b, 'vi', { numeric: true }));

        const prevMon = khdhFilterMon.value, prevLop = khdhFilterLop.value, prevTuan = khdhFilterTuan.value;
        khdhFilterMon.innerHTML = '<option value="">Tất cả môn</option>' + mons.map(m => `<option value="${escKhdh(m)}">${escKhdh(m)}</option>`).join('');
        khdhFilterLop.innerHTML = '<option value="">Tất cả lớp</option>' + lops.map(l => `<option value="${escKhdh(l)}">${escKhdh(l)}</option>`).join('');
        khdhFilterTuan.innerHTML = '<option value="">Tất cả tuần</option>' + tuans.map(t => `<option value="${escKhdh(t)}">${escKhdh(t)}</option>`).join('');
        if (mons.includes(prevMon)) khdhFilterMon.value = prevMon;
        if (lops.includes(prevLop)) khdhFilterLop.value = prevLop;
        if (tuans.includes(prevTuan)) khdhFilterTuan.value = prevTuan;

        renderKhdhLessonsTable();
    }

    function reanalyzeKhdhLocally() {
        const minW = Math.max(1, parseInt(khdhMinConsecutiveWeeks?.value, 10) || 2);
        storageSet({ khdhMinWeeks: String(minW) });
        if (!cachedKhdhData || !Array.isArray(cachedKhdhData.lessons) || cachedKhdhData.lessons.length === 0) return;
        if (window.VnEduExcelReader && typeof window.VnEduExcelReader.analyzeLbgLessons === 'function') {
            const newAnalysis = window.VnEduExcelReader.analyzeLbgLessons(cachedKhdhData.lessons, cachedKhdhData.hocKy || '1', minW, cachedSdbSchoolData?.lessons || null, cachedSdbData?.lessons || null);
            const updated = { ...cachedKhdhData, analysis: newAnalysis };
            renderKhdhData(updated);
            storageSet({ lbgKhdhData: updated });
        }
    }
    if (khdhMinConsecutiveWeeks) {
        khdhMinConsecutiveWeeks.addEventListener('input', reanalyzeKhdhLocally);
        khdhMinConsecutiveWeeks.addEventListener('change', reanalyzeKhdhLocally);
    }

    if (khdhAnalysisList) {
        khdhAnalysisList.addEventListener('click', (e) => {
            const card = e.target.closest('.khdh-grp-item');
            if (!card) return;
            const mon = card.dataset.mon || '';
            const lop = card.dataset.lop || '';
            if (khdhFilterMon) khdhFilterMon.value = mon;
            if (khdhFilterLop) khdhFilterLop.value = lop;
            if (khdhFilterTuan) khdhFilterTuan.value = '';
            renderKhdhLessonsTable();
        });
    }

    [khdhFilterMon, khdhFilterLop, khdhFilterTuan, khdhOnlyErrorChk].forEach(el => {
        if (el) el.addEventListener('change', renderKhdhLessonsTable);
    });
    if (khdhSearchInput) khdhSearchInput.addEventListener('input', renderKhdhLessonsTable);

    if (khdhReloadBtn) {
        khdhReloadBtn.addEventListener('click', () => {
            const hk = khdhHocKy ? khdhHocKy.value : '1';
            khdhReloadBtn.disabled = true;
            khdhReloadBtn.textContent = '⏳ Đang tải...';
            if (hasChromeRuntime) {
                chrome.runtime.sendMessage({ action: 'SYNC_UPGA_FROM_LBG', hocKy: hk }, (response) => {
                    khdhReloadBtn.disabled = false;
                    khdhReloadBtn.textContent = '🔄 Tải LBG';
                    if (chrome.runtime.lastError || !response || !response.success || !response.result?.ok) {
                        const msg = chrome.runtime.lastError?.message || response?.result?.error || response?.error || 'Không tải được LBG';
                        showToast('⚠️ ' + msg, true);
                    } else {
                        showToast(`✅ Đã cập nhật LBG HK${hk} (${response.result.lessonCount || response.result.totalRawRows || 0} tiết • ${response.result.count || 0} môn/khối)`);
                    }
                });
            } else {
                khdhReloadBtn.disabled = false;
                khdhReloadBtn.textContent = '🔄 Tải LBG';
            }
        });
    }

    if (khdhCopyReportBtn) {
        khdhCopyReportBtn.addEventListener('click', () => {
            const an = cachedKhdhData?.analysis;
            if (!an || !an.analyzed) {
                showToast('⚠️ Chưa có dữ liệu phân tích LBG', true);
                return;
            }
            const errGroups = an.analyzed.filter(g => g.issues && g.issues.length > 0);
            if (!errGroups.length) {
                showToast('✅ Không có lỗi nhảy tiết nào để copy!');
                return;
            }
            const _hkDisp4 = String(cachedKhdhData.hocKy || 'ALL').toUpperCase() === 'ALL' ? 'Cả năm' : `HK${cachedKhdhData.hocKy}`; const lines = [`BÁO CÁO KIỂM TRA NHẢY TIẾT LBG (${_hkDisp4})`];
            errGroups.forEach(g => {
                lines.push(`\n• ${g.lop} - ${g.label} (${g.issues.length} lỗi):`);
                g.issues.forEach(it => lines.push(`  - ${it.text}`));
            });
            navigator.clipboard?.writeText(lines.join('\n')).then(() => showToast('📋 Đã copy báo cáo lỗi nhảy tiết!'));
        });
    }

    // ==================== MODULE 6: SĐB (TIẾT ĐÃ KÝ & TÍNH THỪA GIỜ) ====================
    const sdbSummaryPill = document.getElementById('sdbSummaryPill');
    const sdbProgressWrap = document.getElementById('sdbProgressWrap');
    const sdbProgressFill = document.getElementById('sdbProgressFill');
    const sdbProgressMeta = document.getElementById('sdbProgressMeta');
    const sdbErrorSummaryPill = document.getElementById('sdbErrorSummaryPill');
    const sdbReloadBtn = document.getElementById('sdbReloadBtn');
    const sdbForceReloadBtn = document.getElementById('sdbForceReloadBtn');
    const sdbStopBtn = document.getElementById('sdbStopBtn');
    const sdbOvertimeStatBtn = document.getElementById('sdbOvertimeStatBtn');
    const sdbCopyReportBtn = document.getElementById('sdbCopyReportBtn');
    const sdbOvertimeModal = document.getElementById('sdbOvertimeModal');
    const closeSdbOtModalBtn = document.getElementById('closeSdbOtModalBtn');
    const sdbOtModalMeta = document.getElementById('sdbOtModalMeta');
    const sdbOtPreviewWrap = document.getElementById('sdbOtPreviewWrap');
    const sdbOtCopyBtn = document.getElementById('sdbOtCopyBtn');
    const sdbOtExportExcelBtn = document.getElementById('sdbOtExportExcelBtn');
    const sdbRangeMode = document.getElementById('sdbRangeMode');
    const sdbWeekRangeBox = document.getElementById('sdbWeekRangeBox');
    const sdbTuTuan = document.getElementById('sdbTuTuan');
    const sdbDenTuan = document.getElementById('sdbDenTuan');
    const sdbConcurrency = document.getElementById('sdbConcurrency');
    const sdbAutoLoadBg = document.getElementById('sdbAutoLoadBg');
    const sdbScanAllSchool = null;
    const sdbFetchDetailBox = document.getElementById('sdbFetchDetailBox');
    const sdbFetchDetailSummary = document.getElementById('sdbFetchDetailSummary');
    const sdbFetchDetailBody = document.getElementById('sdbFetchDetailBody');

    const sdbDinhMuc = document.getElementById('sdbDinhMuc');
    const sdbKiemNhiem = document.getElementById('sdbKiemNhiem');
    const sdbSoTuanTinh = document.getElementById('sdbSoTuanTinh');
    const sdbHangGv = document.getElementById('sdbHangGv');
    const sdbBacLuong = document.getElementById('sdbBacLuong');
    const sdbLuongCoSo = document.getElementById('sdbLuongCoSo');
    const sdbPcThamNien = document.getElementById('sdbPcThamNien');
    const sdbPcChucVu = document.getElementById('sdbPcChucVu');
    const sdbPcKhuVuc = document.getElementById('sdbPcKhuVuc');
    const sdbPcVuotKhung = document.getElementById('sdbPcVuotKhung');
    const sdbPcUuDai = document.getElementById('sdbPcUuDai');
    const sdbPcThuHut = document.getElementById('sdbPcThuHut');
    const sdbPcKhac = document.getElementById('sdbPcKhac');
    const sdbCap200Chk = document.getElementById('sdbCap200Chk');
    const sdbSyncFromSchoolOtBtn = document.getElementById('sdbSyncFromSchoolOtBtn');
    const sdbTyLeThuaGio = document.getElementById('sdbTyLeThuaGio');
    const sdbResOtPctLbl = document.getElementById('sdbResOtPctLbl');
    const sdbHeSoDisplay = document.getElementById('sdbHeSoDisplay');

    const sdbResSigned = document.getElementById('sdbResSigned');
    const sdbResQuota = document.getElementById('sdbResQuota');
    const sdbResOvertime = document.getElementById('sdbResOvertime');
    const sdbResUnitStd = document.getElementById('sdbResUnitStd');
    const sdbResUnitOt = document.getElementById('sdbResUnitOt');
    const sdbResTotalMoney = document.getElementById('sdbResTotalMoney');
    const sdbResCapWarn = document.getElementById('sdbResCapWarn');

    const sdbSalaryDetails = document.getElementById('sdbSalaryDetails');
    const sdbAnalysisDetails = document.getElementById('sdbAnalysisDetails');
    const sdbMinConsecutiveWeeks = document.getElementById('sdbMinConsecutiveWeeks');
    const sdbAnalysisList = document.getElementById('sdbAnalysisList');
    const sdbSkippedDetails = document.getElementById('sdbSkippedDetails');
    const sdbSkippedSummary = document.getElementById('sdbSkippedSummary');
    const sdbSkippedList = document.getElementById('sdbSkippedList');
    const sdbTableTitle = document.getElementById('sdbTableTitle');
    const sdbOnlyErrorChk = document.getElementById('sdbOnlyErrorChk');
    const sdbFilterMon = document.getElementById('sdbFilterMon');
    const sdbFilterLop = document.getElementById('sdbFilterLop');
    const sdbFilterTuan = document.getElementById('sdbFilterTuan');
    const sdbSearchInput = document.getElementById('sdbSearchInput');
    const sdbLessonsTbody = document.getElementById('sdbLessonsTbody');
    const sdbAssumeFullCurrentWeek = document.getElementById('sdbAssumeFullCurrentWeek');

    function compareVietnameseTeacherName(nameA, nameB) {
        const a = String(nameA || '').trim().replace(/\s+/g, ' ');
        const b = String(nameB || '').trim().replace(/\s+/g, ' ');
        const pa = a ? a.split(' ') : [''];
        const pb = b ? b.split(' ') : [''];
        const ga = pa[pa.length - 1] || '';
        const gb = pb[pb.length - 1] || '';
        const cmpGiven = ga.localeCompare(gb, 'vi', { sensitivity: 'base' });
        if (cmpGiven !== 0) return cmpGiven;
        const fa = pa.slice(0, -1).join(' ');
        const fb = pb.slice(0, -1).join(' ');
        const cmpFam = fa.localeCompare(fb, 'vi', { sensitivity: 'base' });
        if (cmpFam !== 0) return cmpFam;
        return a.localeCompare(b, 'vi', { sensitivity: 'base' });
    }

    function detectCurrentSchoolWeek(schoolWeeks, fallbackWeekNums = []) {
        const now = Date.now();
        const weeks = Array.isArray(schoolWeeks) ? schoolWeeks : [];
        for (const w of weeks) {
            const wn = parseInt(w?.tuan || w?.week || w?.id, 10) || 0;
            const st = Number(w?.startMs || 0);
            const en = Number(w?.endMs || (st > 0 ? st + 7 * 86400000 : 0));
            if (wn >= 1 && st > 0 && now >= st && now <= en) return wn;
        }
        let latestStarted = 0;
        for (const w of weeks) {
            const wn = parseInt(w?.tuan || w?.week || w?.id, 10) || 0;
            const st = Number(w?.startMs || 0);
            if (wn >= 1 && st > 0 && st <= now && wn > latestStarted) latestStarted = wn;
        }
        if (latestStarted > 0) return latestStarted;
        if (Array.isArray(fallbackWeekNums) && fallbackWeekNums.length > 0) {
            return Math.max(...fallbackWeekNums.map(n => Number(n) || 0));
        }
        return 0;
    }

    function projectFullCurrentWeekLessons(lessons, currentWeek, rangeTu = 0, rangeDen = 0) {
        const list = Array.isArray(lessons) ? lessons : [];
        if (!currentWeek || currentWeek < 2) return { lessons: list, addedCount: 0, currentWeek: currentWeek || 0, refWeek: 0 };
        if (rangeTu > 0 && rangeDen > 0 && (currentWeek < rangeTu || currentWeek > rangeDen)) {
            return { lessons: list, addedCount: 0, currentWeek, refWeek: 0 };
        }
        let refWeek = 0;
        list.forEach(l => {
            const wn = parseInt(String(l.weekKey || l.weekLabel || '').replace(/\D/g, ''), 10) || 0;
            if (wn >= 1 && wn < currentWeek && wn > refWeek) refWeek = wn;
        });
        if (!refWeek) return { lessons: list, addedCount: 0, currentWeek, refWeek: 0 };

        const refMap = new Map(); // pairKey -> { sample, count }
        const curMap = new Map(); // pairKey -> count
        list.forEach(l => {
            const wn = parseInt(String(l.weekKey || l.weekLabel || '').replace(/\D/g, ''), 10) || 0;
            const key = `${l.mon || ''}||${l.phanMon || ''}||${String(l.lop || '').toUpperCase()}`;
            if (wn === refWeek) {
                if (!refMap.has(key)) refMap.set(key, { sample: l, count: 0 });
                refMap.get(key).count++;
            } else if (wn === currentWeek) {
                curMap.set(key, (curMap.get(key) || 0) + 1);
            }
        });

        const added = [];
        refMap.forEach((info, key) => {
            const have = curMap.get(key) || 0;
            const missing = info.count - have;
            for (let i = 0; i < missing; i++) {
                added.push({
                    ...info.sample,
                    weekKey: `Tuần ${currentWeek}`,
                    weekLabel: `Tuần ${currentWeek}`,
                    ngay: '',
                    tenBai: '(Dự kiến đủ tuần hiện tại)',
                    _projected: true
                });
            }
        });
        return {
            lessons: added.length > 0 ? list.concat(added) : list,
            addedCount: added.length,
            currentWeek,
            refWeek
        };
    }

    let activeOvertimeModalState = { type: 'personal', schoolRep: null, singleRep: null, filename: '' };

    const GV_SALARY_SCALES = {
        III: [2.34, 2.67, 3.00, 3.33, 3.66, 3.99, 4.32, 4.65, 4.98],
        II:  [4.00, 4.34, 4.68, 5.02, 5.36, 5.70, 6.04, 6.38],
        I:   [4.40, 4.74, 5.08, 5.42, 5.76, 6.10, 6.44, 6.78]
    };

    let cachedSdbData = null;

    function fmtVnd(n) {
        return Math.round(n || 0).toLocaleString('vi-VN') + ' đ';
    }

    function populateBacLuongOptions(hang, selectedBac = 1) {
        if (!sdbBacLuong) return;
        const arr = GV_SALARY_SCALES[hang] || GV_SALARY_SCALES.III;
        const bacIdx = Math.min(Math.max(1, parseInt(selectedBac, 10) || 1), arr.length);
        sdbBacLuong.innerHTML = arr.map((hs, i) =>
            `<option value="${i + 1}">Bậc ${i + 1} (${hs.toFixed(2)})</option>`
        ).join('');
        sdbBacLuong.value = String(bacIdx);
    }

    function getCurrentSalaryHeSo() {
        const hang = sdbHangGv ? sdbHangGv.value : 'III';
        const arr = GV_SALARY_SCALES[hang] || GV_SALARY_SCALES.III;
        const bac = parseInt(sdbBacLuong ? sdbBacLuong.value : '1', 10) || 1;
        return arr[Math.min(Math.max(0, bac - 1), arr.length - 1)] || 2.34;
    }

    function getSdbSelectedRange() {
        const isRange = sdbRangeMode?.value === 'range';
        if (!isRange) return { isRange: false, tu: 0, den: 0 };
        let tu = parseInt(sdbTuTuan?.value, 10) || 1;
        let den = parseInt(sdbDenTuan?.value, 10) || tu;
        if (den < tu) { const tmp = tu; tu = den; den = tmp; }
        return { isRange: true, tu, den };
    }

    function getActiveSdbScope() {
        const allLessons = Array.isArray(cachedSdbData?.lessons) ? cachedSdbData.lessons : [];
        const rng = getSdbSelectedRange();
        const assumeFull = sdbAssumeFullCurrentWeek?.checked === true;
        const applyProjection = (baseLessons, tu, den) => {
            if (!assumeFull || !baseLessons.length) {
                return { effectiveLessons: baseLessons, projectedAddedCount: 0, projectedWeek: 0 };
            }
            const fallbackWeeks = [];
            baseLessons.forEach(l => {
                const wn = parseInt(String(l.weekKey || l.weekLabel || '').replace(/\D/g, ''), 10) || 0;
                if (wn >= 1) fallbackWeeks.push(wn);
            });
            if (den > 0) fallbackWeeks.push(den);
            const curW = detectCurrentSchoolWeek(cachedSchoolWeeksForOt, fallbackWeeks);
            const proj = projectFullCurrentWeekLessons(baseLessons, curW, tu, den);
            return { effectiveLessons: proj.lessons, projectedAddedCount: proj.addedCount, projectedWeek: proj.currentWeek };
        };
        if (!rng.isRange) {
            const tu = parseInt(cachedSdbData?.tuTuan, 10) || 1;
            const den = parseInt(cachedSdbData?.denTuan, 10) || tu;
            const pRes = applyProjection(allLessons, tu, den);
            return {
                isRange: false,
                tuTuan: tu,
                denTuan: den,
                lessons: allLessons,
                effectiveLessons: pRes.effectiveLessons,
                projectedAddedCount: pRes.projectedAddedCount,
                projectedWeek: pRes.projectedWeek,
                analysis: cachedSdbData?.analysis || { analyzed: [], skipped: [], totalIssues: 0, totalLessons: allLessons.length, lessonIssuesMap: {} }
            };
        }
        const scopedLessons = allLessons.filter(l => {
            const wn = parseInt(String(l.weekKey || l.weekLabel || '').replace(/\D/g, ''), 10) || 0;
            return wn >= rng.tu && wn <= rng.den;
        });
        const hk = rng.tu > 18 ? '2' : '1';
        const minW = Math.max(1, parseInt(sdbMinConsecutiveWeeks?.value, 10) || 2);
        const analysis = (window.VnEduExcelReader && typeof window.VnEduExcelReader.analyzeLbgLessons === 'function')
            ? window.VnEduExcelReader.analyzeLbgLessons(scopedLessons, hk, minW, cachedSdbSchoolData?.lessons || null, cachedSdbData?.lessons || null)
            : { analyzed: [], skipped: [], totalIssues: 0, totalLessons: scopedLessons.length, lessonIssuesMap: {} };
        const pRes = applyProjection(scopedLessons, rng.tu, rng.den);
        return {
            isRange: true,
            tuTuan: rng.tu,
            denTuan: rng.den,
            lessons: scopedLessons,
            effectiveLessons: pRes.effectiveLessons,
            projectedAddedCount: pRes.projectedAddedCount,
            projectedWeek: pRes.projectedWeek,
            analysis
        };
    }

    function recalculateSdbOvertime() {
        if (!sdbResSigned) return;
        const scope = getActiveSdbScope();
        const effLessons = scope.effectiveLessons || scope.lessons;
        const signedCount = effLessons.length;
        const dinhMuc = Math.max(1, parseFloat(sdbDinhMuc?.value) || 20);
        const kiemNhiem = Math.max(0, parseFloat(sdbKiemNhiem?.value) || 0);
        const soTuan = Math.max(1, parseFloat(sdbSoTuanTinh?.value) || 1);
        const heSo = getCurrentSalaryHeSo();
        const luongCoSo = Math.max(0, parseFloat(sdbLuongCoSo?.value) || 2530000);
        const pcTnPct = Math.max(0, parseFloat(sdbPcThamNien?.value) || 0);
        const pcVkPct = Math.max(0, parseFloat(sdbPcVuotKhung?.value) || 0);
        const pcCv = Math.max(0, parseFloat(sdbPcChucVu?.value) || 0);
        const pcKv = Math.max(0, parseFloat(sdbPcKhuVuc?.value) || 0);
        const pcUdPct = Math.max(0, parseFloat(sdbPcUuDai?.value) || 0);
        const pcThPct = Math.max(0, parseFloat(sdbPcThuHut?.value) || 0);
        const pcKhac = Math.max(0, parseFloat(sdbPcKhac?.value) || 0);
        const tyLeThuaPct = Math.max(1, parseFloat(sdbTyLeThuaGio?.value) || 150);
        const tyLeThuaMul = tyLeThuaPct / 100;
        const cap200 = sdbCap200Chk ? sdbCap200Chk.checked : true;

        if (sdbHeSoDisplay) sdbHeSoDisplay.textContent = `HS: ${heSo.toFixed(2)}`;
        if (sdbResOtPctLbl) sdbResOtPctLbl.textContent = String(tyLeThuaPct);

        // Chuẩn hóa 100% theo Điều 5 TT 21/2025/TT-BGDĐT (đồng nhất với tab Thừa giờ toàn trường):
        // Tổng HS tháng = (HSL + PC CV + HSL * VK%) * (1 + TN% + PC ưu đãi% + PC thu hút%) + PC khu vực + PC khác
        const baseHsForPct = heSo + pcCv + heSo * (pcVkPct / 100);
        const tongHeSoThang = baseHsForPct * (1 + (pcTnPct + pcUdPct + pcThPct) / 100) + pcKv + pcKhac;
        const tongLuong12Thang = tongHeSoThang * luongCoSo * 12;
        const tien1TietChuan = tongLuong12Thang / (dinhMuc * 52);
        const tien1TietThem = tien1TietChuan * tyLeThuaMul;

        const extraTotal = kiemNhiem * soTuan;
        const totalWithExtra = signedCount + extraTotal;
        const dinhMucGoc = dinhMuc * soTuan;
        const dinhMucThuc = Math.max(0, dinhMucGoc - extraTotal);
        const chenhLech = totalWithExtra - dinhMucGoc;
        const soTietThua = Math.max(0, chenhLech);
        const maxCapSdb = Math.max(1, parseInt(window.__dntActiveMaxCapPeriods, 10) || 200);
        const soTietThanhToan = cap200 ? Math.min(soTietThua, maxCapSdb) : soTietThua;
        const tongTien = soTietThanhToan * tien1TietThem;

        const signedBaseStr = scope.projectedAddedCount > 0 ? `${signedCount} (+${scope.projectedAddedCount} T${scope.projectedWeek})` : String(signedCount);
        sdbResSigned.textContent = extraTotal > 0 ? `${signedBaseStr} + ${Number.isInteger(extraTotal) ? extraTotal : extraTotal.toFixed(1)} CN/KN` : signedBaseStr;
        sdbResQuota.textContent = Number.isInteger(dinhMucGoc) ? String(dinhMucGoc) : dinhMucGoc.toFixed(1);
        if (chenhLech > 0) {
            sdbResOvertime.textContent = `+${Number.isInteger(chenhLech) ? chenhLech : chenhLech.toFixed(1)}`;
            sdbResOvertime.style.color = '#047857';
        } else if (chenhLech < 0) {
            sdbResOvertime.textContent = `${Number.isInteger(chenhLech) ? chenhLech : chenhLech.toFixed(1)} (thiếu)`;
            sdbResOvertime.style.color = '#b91c1c';
        } else {
            sdbResOvertime.textContent = '0';
            sdbResOvertime.style.color = '#334155';
        }
        sdbResUnitStd.textContent = fmtVnd(tien1TietChuan);
        sdbResUnitOt.textContent = fmtVnd(tien1TietThem);
        sdbResTotalMoney.textContent = fmtVnd(tongTien);

        const hsFormulaStr = `(${heSo.toFixed(2)} + ${pcCv.toFixed(2)} + ${heSo.toFixed(2)}×${pcVkPct}%) × (1 + ${pcTnPct}% + ${pcUdPct}% + ${pcThPct}%) + ${pcKv.toFixed(2)} + ${pcKhac.toFixed(2)} = ${tongHeSoThang.toFixed(4)}`;
        const luong12Str = `${tongHeSoThang.toFixed(4)} × ${fmtVnd(luongCoSo)} × 12 = ${fmtVnd(tongLuong12Thang)}`;
        const stdTip =
            `Công thức 1 tiết chuẩn (TT 21/2025/TT-BGDĐT):
` +
            `• Tổng HS tháng = (HS + PC CV) × (1 + Thâm niên%) + PC khác
` +
            `  = ${hsFormulaStr}
` +
            `• Tổng lương 12 tháng = ${luong12Str}
` +
            `• 1 tiết chuẩn = Tổng lương 12 tháng ÷ (${dinhMuc} tiết × 52 tuần)
` +
            `  = ${fmtVnd(tongLuong12Thang)} ÷ ${dinhMuc * 52} = ${fmtVnd(tien1TietChuan)}`;
        const otTip =
            `Công thức 1 tiết dạy thêm (TT 21/2025/TT-BGDĐT):
` +
            `• 1 tiết thêm = 1 tiết chuẩn × ${tyLeThuaPct}%
` +
            `  = ${fmtVnd(tien1TietChuan)} × ${tyLeThuaMul.toFixed(2)} = ${fmtVnd(tien1TietThem)}`;
        const dinhMucThucStr = Number.isInteger(dinhMucThuc) ? String(dinhMucThuc) : dinhMucThuc.toFixed(1);
        const tietTtStr = Number.isInteger(soTietThanhToan) ? String(soTietThanhToan) : soTietThanhToan.toFixed(1);
        const totalTip =
            `Công thức tổng tiền thừa giờ (TT 21/2025/TT-BGDĐT):
` +
            `• Định mức thực = (${dinhMuc} - ${kiemNhiem}) × ${soTuan} tuần = ${dinhMucThucStr} tiết
` +
            `• Số tiết thừa = max(0, ${signedCount} - ${dinhMucThucStr}) = ${Number.isInteger(soTietThua) ? soTietThua : soTietThua.toFixed(1)} tiết${soTietThua > 200 ? ' (áp trần 200 tiết/năm)' : ''}
` +
            `• Tổng HS tháng = ${hsFormulaStr}
` +
            `• 1 tiết thêm = [${fmtVnd(tongLuong12Thang)} ÷ (${dinhMuc} × 52)] × ${tyLeThuaPct}% = ${fmtVnd(tien1TietThem)}
` +
            `• Thành tiền = ${tietTtStr} tiết × ${fmtVnd(tien1TietThem)} = ${fmtVnd(tongTien)}`;

        const applyTip = (el, tip) => {
            if (!el) return;
            el.title = tip;
            el.style.cursor = 'help';
            el.style.textDecoration = 'underline dotted';
            el.style.textUnderlineOffset = '2px';
            if (el.parentElement) el.parentElement.title = tip;
        };
        applyTip(sdbResUnitStd, stdTip);
        applyTip(sdbResUnitOt, otTip);
        applyTip(sdbResTotalMoney, totalTip);

        if (sdbResCapWarn) {
            if (cap200 && soTietThua > maxCapSdb) {
                sdbResCapWarn.style.display = 'inline';
                sdbResCapWarn.textContent = '(Trần 200 tiết/năm theo TT 21/2025)';
            } else {
                sdbResCapWarn.style.display = 'none';
            }
        }
    }

    const sdbRefreshBaseSalaryBtn = document.getElementById('sdbRefreshBaseSalaryBtn');

    function syncSdbOvertimeFromSchoolConfig(silent = false) {
        if (!hasChromeStorage) return;
        chrome.storage.local.get(['schoolOvertimeConfig'], (st) => {
            const sc = st?.schoolOvertimeConfig;
            if (!sc || typeof sc !== 'object') {
                if (!silent) showToast('⚠️ Chưa có cấu hình bên tab Thừa giờ toàn trường.', true);
                return;
            }
            if (sdbLuongCoSo && Number(sc.baseSalary) > 0) sdbLuongCoSo.value = String(sc.baseSalary);
            if (sdbDinhMuc && Number(sc.defaultQuota) > 0) sdbDinhMuc.value = String(sc.defaultQuota);
            if (sdbTyLeThuaGio && Number(sc.ratePct) > 0) sdbTyLeThuaGio.value = String(sc.ratePct);
            if (sdbPcKhuVuc && sc.commonPcKv !== undefined) sdbPcKhuVuc.value = String(sc.commonPcKv);
            if (sdbPcUuDai && sc.commonPcUd !== undefined) sdbPcUuDai.value = String(sc.commonPcUd);
            if (sdbPcThuHut && sc.commonPcTh !== undefined) sdbPcThuHut.value = String(sc.commonPcTh);
            if (sdbCap200Chk && sc.cap200 !== undefined) sdbCap200Chk.checked = sc.cap200 !== false;

            // Khớp luôn hồ sơ cá nhân của GV đang đăng nhập từ danh sách giáo viên toàn trường
            const myName = (cachedSdbData?.teacherName || tenGiaoVienInput?.value || '').trim().toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd');
            if (myName && sc.teachers && typeof sc.teachers === 'object') {
                const matchEntry = Object.values(sc.teachers).find(t => {
                    const tn = String(t?.name || '').trim().toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd');
                    return tn && (tn === myName || tn.includes(myName) || myName.includes(tn));
                });
                if (matchEntry) {
                    if (sdbDinhMuc && Number(matchEntry.quota) > 0) sdbDinhMuc.value = String(matchEntry.quota);
                    if (sdbKiemNhiem && (matchEntry.cn !== undefined || matchEntry.kn !== undefined)) {
                        sdbKiemNhiem.value = String((Number(matchEntry.cn) || 0) + (Number(matchEntry.kn) || 0));
                    }
                    if (sdbPcThamNien && matchEntry.pcTn !== undefined) sdbPcThamNien.value = String(matchEntry.pcTn);
                    if (sdbPcVuotKhung && matchEntry.pcVk !== undefined) sdbPcVuotKhung.value = String(matchEntry.pcVk);
                    if (sdbPcChucVu && matchEntry.pcCv !== undefined) sdbPcChucVu.value = String(matchEntry.pcCv);
                    if (sdbPcKhac && matchEntry.pcKhac !== undefined) sdbPcKhac.value = String(matchEntry.pcKhac);
                }
            }
            recalculateSdbOvertime();
            if (!silent) showToast('✅ Đã đồng bộ phụ cấp & định mức từ Thừa giờ toàn trường!');
        });
    }

    [sdbPcVuotKhung, sdbPcThuHut, sdbCap200Chk].forEach(el => {
        if (el) el.addEventListener('change', recalculateSdbOvertime);
        if (el && el.type === 'number') el.addEventListener('input', recalculateSdbOvertime);
    });
    if (sdbSyncFromSchoolOtBtn) {
        sdbSyncFromSchoolOtBtn.addEventListener('click', () => syncSdbOvertimeFromSchoolConfig(false));
    }
    setTimeout(() => syncSdbOvertimeFromSchoolConfig(true), 800);

    function syncBaseSalaryOnline(force = false) {
        if (!sdbLuongCoSo || typeof chrome === 'undefined' || !chrome.runtime?.sendMessage) return;
        if (force && sdbRefreshBaseSalaryBtn) {
            sdbRefreshBaseSalaryBtn.disabled = true;
            sdbRefreshBaseSalaryBtn.textContent = '⏳';
        }
        chrome.runtime.sendMessage({ action: 'FETCH_OVERTIME_LAW_ONLINE', force, silent: !force }, (res) => {
            if (force && sdbRefreshBaseSalaryBtn) {
                sdbRefreshBaseSalaryBtn.disabled = false;
                sdbRefreshBaseSalaryBtn.textContent = '🔄';
            }
            const valFound = res?.baseSalary || res?.value;
            if (chrome.runtime.lastError || !res || !res.ok || !valFound) return;
            if (res.maxCapPeriods) window.__dntActiveMaxCapPeriods = parseInt(res.maxCapPeriods, 10) || 200;
            const curVal = parseInt(sdbLuongCoSo.value, 10) || 0;
            const newVal = parseInt(valFound, 10) || 2530000;
            const decLabel = res.salaryDecree || (res.decree ? `NĐ ${res.decree}` : '');
            const note = `Lương cơ sở ${newVal.toLocaleString('vi-VN')} đ${decLabel ? ` (${decLabel})` : ''}${res.overtimeLaw ? ` • ${res.overtimeLaw}` : ''}${res.source ? ` • ${res.source}` : ''}`;
            sdbLuongCoSo.title = note;
            if (sdbRefreshBaseSalaryBtn) sdbRefreshBaseSalaryBtn.title = `${note} — Bấm để kiểm tra lại online`;
            if (force || curVal === 0 || curVal === 2340000 || newVal > curVal) {
                if (curVal !== newVal) {
                    sdbLuongCoSo.value = String(newVal);
                    saveSdbSalaryConfig();
                    if (typeof renderSdbData === 'function' && cachedSdbData) renderSdbData(cachedSdbData, false);
                }
            }
            if (force && sdbRefreshBaseSalaryBtn) {
                sdbRefreshBaseSalaryBtn.textContent = '✅';
                setTimeout(() => { sdbRefreshBaseSalaryBtn.textContent = '🔄'; }, 1600);
            }
        });
    }

    if (sdbRefreshBaseSalaryBtn) {
        sdbRefreshBaseSalaryBtn.addEventListener('click', () => syncBaseSalaryOnline(true));
    }
    setTimeout(() => syncBaseSalaryOnline(false), 1200);

    function saveSdbSalaryConfig() {
        const cfg = {
            rangeMode: sdbRangeMode?.value || 'all',
            tuTuan: sdbTuTuan?.value || '1',
            denTuan: sdbDenTuan?.value || '18',
            concurrency: 'auto',
            autoLoadBg: sdbAutoLoadBg?.checked === true,
            assumeFullCurrentWeek: sdbAssumeFullCurrentWeek?.checked === true,
            scanAllSchool: sdbScanAllSchool?.checked === true,
            dinhMuc: sdbDinhMuc?.value || '20',
            kiemNhiem: sdbKiemNhiem?.value || '4',
            soTuanTinh: sdbSoTuanTinh?.value || '14',
            hangGv: sdbHangGv?.value || 'III',
            bacLuong: sdbBacLuong?.value || '1',
            luongCoSo: sdbLuongCoSo?.value || '2530000',
            pcThamNien: sdbPcThamNien?.value || '0',
            pcChucVu: sdbPcChucVu?.value || '0',
            pcKhuVuc: sdbPcKhuVuc?.value || '0',
            pcUuDai: sdbPcUuDai?.value || '0',
            pcKhac: sdbPcKhac?.value || '0',
            tyLeThuaGio: sdbTyLeThuaGio?.value || '150',
            minConsecutiveWeeks: sdbMinConsecutiveWeeks?.value || '2',
            salaryOpen: sdbSalaryDetails ? sdbSalaryDetails.open : true,
            analysisOpen: sdbAnalysisDetails ? sdbAnalysisDetails.open : true
        };
        storageSet({ sdbSalaryConfig: cfg });
        recalculateSdbOvertime();
    }

    function applySdbSalaryConfig(cfg) {
        const c = cfg || {};
        if (sdbRangeMode) sdbRangeMode.value = c.rangeMode || 'all';
        if (sdbWeekRangeBox) sdbWeekRangeBox.style.display = (sdbRangeMode?.value === 'range') ? 'flex' : 'none';
        if (sdbTuTuan && c.tuTuan) sdbTuTuan.value = c.tuTuan;
        if (sdbDenTuan && c.denTuan) sdbDenTuan.value = c.denTuan;
        // Concurrency tự cân đối theo tốc độ mạng
        if (sdbAutoLoadBg) sdbAutoLoadBg.checked = c.autoLoadBg === true;
        if (sdbAssumeFullCurrentWeek) sdbAssumeFullCurrentWeek.checked = c.assumeFullCurrentWeek === true;
        if (sdbScanAllSchool) sdbScanAllSchool.checked = c.scanAllSchool === true;
        if (sdbDinhMuc && c.dinhMuc !== undefined) sdbDinhMuc.value = c.dinhMuc;
        if (sdbKiemNhiem && c.kiemNhiem !== undefined) sdbKiemNhiem.value = c.kiemNhiem;
        if (sdbSoTuanTinh && c.soTuanTinh !== undefined) sdbSoTuanTinh.value = c.soTuanTinh;
        if (sdbRangeMode?.value === 'range') syncSoTuanFromSelectedRange();
        const hang = c.hangGv || 'III';
        if (sdbHangGv) sdbHangGv.value = hang;
        populateBacLuongOptions(hang, c.bacLuong || 1);
        if (sdbLuongCoSo && c.luongCoSo && String(c.luongCoSo) !== '2340000') sdbLuongCoSo.value = c.luongCoSo;
        if (sdbPcThamNien && c.pcThamNien !== undefined) sdbPcThamNien.value = c.pcThamNien;
        if (sdbPcChucVu && c.pcChucVu !== undefined) sdbPcChucVu.value = c.pcChucVu;
        if (sdbPcKhuVuc && c.pcKhuVuc !== undefined) sdbPcKhuVuc.value = c.pcKhuVuc;
        if (sdbPcUuDai && c.pcUuDai !== undefined) sdbPcUuDai.value = c.pcUuDai;
        if (sdbPcKhac && c.pcKhac !== undefined) sdbPcKhac.value = c.pcKhac;
        if (sdbTyLeThuaGio && c.tyLeThuaGio !== undefined) sdbTyLeThuaGio.value = c.tyLeThuaGio;
        if (sdbMinConsecutiveWeeks && c.minConsecutiveWeeks !== undefined) sdbMinConsecutiveWeeks.value = c.minConsecutiveWeeks;
        if (sdbSalaryDetails && c.salaryOpen !== undefined) sdbSalaryDetails.open = c.salaryOpen !== false;
        if (sdbAnalysisDetails && c.analysisOpen !== undefined) sdbAnalysisDetails.open = c.analysisOpen !== false;
        recalculateSdbOvertime();
    }

    function formatDurationShort(secVal) {
        const sec = parseFloat(secVal);
        if (isNaN(sec) || sec <= 0) return '';
        if (sec < 60) return `${sec.toFixed(1).replace(/\.0$/, '')}s`;
        const total = Math.round(sec);
        if (total < 3600) {
            const m = Math.floor(total / 60);
            const s = total % 60;
            return s > 0 ? `${m}p ${s}s` : `${m} phút`;
        }
        const h = Math.floor(total / 3600);
        const m = Math.floor((total % 3600) / 60);
        return m > 0 ? `${h}g ${m}p` : `${h} giờ`;
    }

    let sdbProgressTimerId = null;
    let sdbLatestProg = null;

    function formatEtaVi(secInput) {
        const sec = Math.max(0, Math.round(secInput));
        if (sec < 60) return `Còn ~${sec} giây`;
        if (sec < 3600) {
            const m = Math.floor(sec / 60);
            const s = sec % 60;
            return s > 0 ? `Còn ~${m} phút ${s} giây` : `Còn ~${m} phút`;
        }
        const h = Math.floor(sec / 3600);
        const m = Math.floor((sec % 3600) / 60);
        return m > 0 ? `Còn ~${h} giờ ${m} phút` : `Còn ~${h} giờ`;
    }

    function updateSdbProgressTick() {
        const prog = sdbLatestProg;
        if (!prog || typeof prog !== 'object') return;
        const pct = Math.max(0, Math.min(100, Number(prog.pct) || 0));
        if (sdbProgressFill) sdbProgressFill.style.width = `${pct}%`;

        let etaText = prog.etaText || '';
        if (prog.estRemainingMs > 0 && prog.updatedAtEpoch) {
            const sinceUpdateMs = Math.max(0, Date.now() - prog.updatedAtEpoch);
            // Tự cân đối và đếm lùi từng giây 1
            const remainSec = Math.max(1, Math.round((prog.estRemainingMs - sinceUpdateMs) / 1000));
            etaText = formatEtaVi(remainSec);
        } else if (prog.done > 0 && prog.total > prog.done && prog.startedAtEpoch) {
            const elapsedMs = Math.max(500, Date.now() - prog.startedAtEpoch);
            const totalEstMs = (elapsedMs / prog.done) * prog.total;
            const remainSec = Math.max(1, Math.round((totalEstMs - elapsedMs) / 1000));
            etaText = formatEtaVi(remainSec);
        }
        if (sdbProgressMeta) {
            sdbProgressMeta.textContent = etaText ? `${pct}% • ${etaText}` : `${pct}%`;
        }
    }

    function stopSdbProgressTimer() {
        if (sdbProgressTimerId) {
            clearInterval(sdbProgressTimerId);
            sdbProgressTimerId = null;
        }
        sdbLatestProg = null;
    }

    function renderSdbProgressState(prog) {
        if (!prog || typeof prog !== 'object') {
            stopSdbProgressTimer();
            if (sdbProgressWrap) sdbProgressWrap.style.display = 'none';
            return;
        }
        sdbLatestProg = prog;
        if (sdbSummaryPill) {
            sdbSummaryPill.classList.remove('ok', 'warn');
            sdbSummaryPill.textContent = prog.msg || '⏳ Đang tải SĐB...';
        }
        if (sdbProgressWrap) sdbProgressWrap.style.display = 'flex';
        updateSdbProgressTick();
        if (!sdbProgressTimerId) {
            sdbProgressTimerId = setInterval(updateSdbProgressTick, 1000);
        }
    }

    function renderSdbLessonsTable() {
        if (!sdbLessonsTbody) return;
        const scope = getActiveSdbScope();
        const lessons = scope.lessons;
        const issueMap = scope.analysis?.lessonIssuesMap || {};

        if (!lessons.length) {
            sdbTableTitle.textContent = '📖 Danh sách tiết đã ký SĐB (0 tiết)';
            sdbLessonsTbody.innerHTML = '<tr><td colspan="9" style="text-align:center;color:#94a3b8;padding:10px;">Chưa có dữ liệu tiết đã ký SĐB</td></tr>';
            return;
        }

        const fMon = sdbFilterMon ? sdbFilterMon.value : '';
        const fLop = sdbFilterLop ? sdbFilterLop.value : '';
        const fTuan = sdbFilterTuan ? sdbFilterTuan.value : '';
        const q = (sdbSearchInput ? sdbSearchInput.value : '').trim().toLowerCase();
        const onlyErr = sdbOnlyErrorChk ? sdbOnlyErrorChk.checked : false;

        const filtered = [];
        for (let i = 0; i < lessons.length; i++) {
            const ls = lessons[i];
            const label = ls.phanMon ? `${ls.mon} (${ls.phanMon})` : ls.mon;
            const errs = issueMap[i] || [];
            if (fMon && label !== fMon) continue;
            if (fLop && ls.lop !== fLop) continue;
            if (fTuan && (ls.weekLabel || '') !== fTuan) continue;
            if (onlyErr && errs.length === 0) continue;
            if (q) {
                const hay = `${ls.tenBai || ''} ${ls.xepLoai || ''} ${label} ${ls.lop || ''} ${ls.ppctRaw || ''}`.toLowerCase();
                if (!hay.includes(q)) continue;
            }
            filtered.push({ ls, label, errs });
        }

        filtered.sort(compareLessonsRecentDateThenClass);
        sdbTableTitle.textContent = `📖 Danh sách tiết đã ký SĐB (${filtered.length}/${lessons.length} tiết)`;
        if (!filtered.length) {
            sdbLessonsTbody.innerHTML = '<tr><td colspan="9" style="text-align:center;color:#94a3b8;padding:10px;">Không có dòng nào khớp bộ lọc</td></tr>';
            return;
        }

        sdbLessonsTbody.innerHTML = filtered.slice(0, 500).map(({ ls, label, errs }, rowIdx) => {
            const hasErr = errs.length > 0;
            const errHtml = hasErr ? errs.map(e => `<span class="khdh-row-err-tag">⚠️ ${escKhdh(e)}</span>`).join('') : '';
            return `<tr class="${hasErr ? 'khdh-row-err' : ''}">` +
                `<td style="text-align:center;color:#64748b;font-weight:600;">${rowIdx + 1}</td>` +
                `<td style="white-space:nowrap;">${escKhdh(ls.weekLabel || '')}</td>` +
                `<td style="white-space:nowrap;">${escKhdh(ls.ngay ? ls.ngay.slice(0, 5) : ls.thu || '')}</td>` +
                `<td style="text-align:center;">${escKhdh(ls.tietTkb || '')}</td>` +
                `<td style="font-weight:700;color:#1d4ed8;">${escKhdh(ls.lop || '')}</td>` +
                `<td>${escKhdh(label)}</td>` +
                `<td style="text-align:center;font-weight:700;">${escKhdh(ls.ppctRaw || '—')}</td>` +
                `<td>${escKhdh(ls.tenBai || '')}${errHtml}</td>` +
                `<td style="text-align:center;font-weight:600;color:#047857;white-space:nowrap;">${escKhdh(ls.xepLoai || '')}</td>` +
                `</tr>`;
        }).join('');
    }

    function renderSdbData(data, autoUpdateWeeks = false) {
        cachedSdbData = data || null;
        if (!sdbSummaryPill || !sdbAnalysisList) return;

        sdbSummaryPill.classList.remove('ok', 'warn');
        if (!data || !Array.isArray(data.lessons) || data.lessons.length === 0) {
            sdbSummaryPill.textContent = '⏳ Chưa có tiết SĐB nào — Bấm "Tải SĐB"';
            if (sdbErrorSummaryPill) sdbErrorSummaryPill.style.display = 'none';
            if (sdbProgressWrap) sdbProgressWrap.style.display = 'none';
            sdbAnalysisList.innerHTML = '<div class="khdh-empty">Bấm <b>🔄 Tải SĐB</b> để quét các tiết đã ký (PPCT ≠ 0 &amp; đã xếp loại).</div>';
            if (sdbSkippedDetails) sdbSkippedDetails.style.display = 'none';
            if (sdbFetchDetailBox && data && Array.isArray(data.classBreakdown)) {
                sdbFetchDetailBox.style.display = '';
                sdbFetchDetailBox.open = true;
                sdbFetchDetailSummary.textContent = `📊 Đã quét ${data.scannedClassesCount || 0} lớp (Tuần ${data.tuTuan || 1}–${data.denTuan || '?'}) — 0 tiết khớp GV "${data.teacherName || 'trống'}"`;
                sdbFetchDetailBody.innerHTML = `<b>GV lọc:</b> ${escKhdh(data.teacherName || '(chưa có tên GV)')} | <b>Lượt mới:</b> ${data.fetchedRequests || 0}, <b>Đệm:</b> ${data.cacheHits || 0} (${data.elapsedSec || '?'}s)<br>` +
                    data.classBreakdown.map(c => `${escKhdh(c.tenLop)} (${c.count})`).join(', ');
            } else if (sdbFetchDetailBox) {
                sdbFetchDetailBox.style.display = 'none';
            }
            renderSdbLessonsTable();
            recalculateSdbOvertime();
            return;
        }

        const scope = getActiveSdbScope();
        const scopedLessons = scope.lessons;

        if (autoUpdateWeeks && sdbSoTuanTinh) {
            const spanWeeks = (scope.tuTuan && scope.denTuan && scope.denTuan >= scope.tuTuan)
                ? (scope.denTuan - scope.tuTuan + 1)
                : (data.distinctWeeksCount || 0);
            if (spanWeeks > 0) {
                sdbSoTuanTinh.value = String(spanWeeks);
            }
        }

        const an = scope.analysis || { analyzed: [], skipped: [], totalIssues: 0 };
        const errGroups = (an.analyzed || []).filter(g => g.issues && g.issues.length > 0).length;

        // Top pill: hiển thị đúng phạm vi khoảng tuần đang chọn (hoặc toàn bộ)
        const isInProgress = data.updatedAt === 'Đang tải...';
        if (isInProgress) {
            sdbSummaryPill.textContent = `⏳ Đang tải SĐB... (${scopedLessons.length} tiết)`;
        } else {
            sdbSummaryPill.classList.add('ok');
            const wkSpan = (scope.tuTuan && scope.denTuan) ? `Tuần ${scope.tuTuan}–${scope.denTuan}` : `${data.distinctWeeksCount || 0} tuần`;
            sdbSummaryPill.textContent = `✅ Đã tải xong ${scopedLessons.length} tiết (${data.scannedClassesCount || 0} lớp • ${wkSpan}${data.elapsedSec ? ' • ' + formatDurationShort(data.elapsedSec) : ''})`;
            stopSdbProgressTimer();
            if (sdbProgressWrap) sdbProgressWrap.style.display = 'none';
        }

        // Error pill: chuyển xuống ngay trên phần Cảnh báo ký thiếu / ký thừa
        if (sdbErrorSummaryPill) {
            sdbErrorSummaryPill.style.display = '';
            sdbErrorSummaryPill.classList.remove('warn');
            if (an.totalIssues > 0) {
                sdbErrorSummaryPill.classList.add('warn');
                sdbErrorSummaryPill.textContent = `⚠️ Phát hiện ${an.totalIssues} lỗi ký thiếu/thừa ở ${errGroups}/${an.analyzed.length} môn-lớp`;
            } else {
                sdbErrorSummaryPill.textContent = `✅ Đã ký đủ 0 lỗi trên ${an.analyzed.length} môn-lớp`;
            }
        }

        if (!an.analyzed || an.analyzed.length === 0) {
            sdbAnalysisList.innerHTML = '<div class="khdh-empty">Không có môn/lớp nào đủ từ 2 tuần liên tục trở lên.</div>';
        } else {
            sdbAnalysisList.innerHTML = an.analyzed.map(g => {
                const hasErr = g.issues && g.issues.length > 0;
                const rangeTxt = (g.firstPpct !== null && g.lastPpct !== null) ? `PPCT ${g.firstPpct}→${g.lastPpct}` : '';
                const badge = hasErr
                    ? `<span class="khdh-badge-err">⚠️ ${g.issues.length} lỗi</span>`
                    : `<span class="khdh-badge-ok">✅ Đủ</span>`;
                const errListHtml = hasErr
                    ? `<ul class="khdh-err-lines">${g.issues.map(it => `<li>${escKhdh(it.text)}</li>`).join('')}</ul>`
                    : '';
                return `<div class="khdh-grp-item ${hasErr ? 'has-err' : ''}" data-mon="${escKhdh(g.label)}" data-lop="${escKhdh(g.lop)}">` +
                    `<div class="khdh-grp-head">` +
                    `<div><span class="khdh-grp-title">${escKhdh(g.lop)} — ${escKhdh(g.label)}</span> <span class="khdh-grp-meta">(${g.lessonCount} tiết • ${g.distinctWeeks} tuần${rangeTxt ? ' • ' + rangeTxt : ''})</span></div>` +
                    `${badge}</div>${errListHtml}</div>`;
            }).join('');
        }

        if (sdbSkippedDetails && an.skipped && an.skipped.length > 0) {
            sdbSkippedDetails.style.display = '';
            const minW = Math.max(1, parseInt(sdbMinConsecutiveWeeks?.value, 10) || 2);
            sdbSkippedSummary.textContent = `⏭️ Đã bỏ qua ${an.skipped.length} môn-lớp dưới ${minW} tuần liên tục (dạy thay)`;
            sdbSkippedList.innerHTML = an.skipped.map(s => `• <b>${escKhdh(s.lop)} — ${escKhdh(s.label)}</b>: ${escKhdh(s.reason)}`).join('<br>');
        } else if (sdbSkippedDetails) {
            sdbSkippedDetails.style.display = 'none';
        }

        const mons = Array.from(new Set(scopedLessons.map(l => l.phanMon ? `${l.mon} (${l.phanMon})` : l.mon))).sort((a, b) => a.localeCompare(b, 'vi'));
        const lops = Array.from(new Set(scopedLessons.map(l => l.lop))).sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
        const tuans = Array.from(new Set(scopedLessons.map(l => l.weekLabel).filter(Boolean))).sort((a, b) => a.localeCompare(b, 'vi', { numeric: true }));

        const prevMon = sdbFilterMon.value, prevLop = sdbFilterLop.value, prevTuan = sdbFilterTuan.value;
        sdbFilterMon.innerHTML = '<option value="">Tất cả môn</option>' + mons.map(m => `<option value="${escKhdh(m)}">${escKhdh(m)}</option>`).join('');
        sdbFilterLop.innerHTML = '<option value="">Tất cả lớp</option>' + lops.map(l => `<option value="${escKhdh(l)}">${escKhdh(l)}</option>`).join('');
        sdbFilterTuan.innerHTML = '<option value="">Tất cả tuần</option>' + tuans.map(t => `<option value="${escKhdh(t)}">${escKhdh(t)}</option>`).join('');
        if (mons.includes(prevMon)) sdbFilterMon.value = prevMon;
        if (lops.includes(prevLop)) sdbFilterLop.value = prevLop;
        if (tuans.includes(prevTuan)) sdbFilterTuan.value = prevTuan;

        renderSdbLessonsTable();
        recalculateSdbOvertime();
    }

    function syncSoTuanFromSelectedRange() {
        if (!sdbSoTuanTinh) return;
        if (sdbRangeMode?.value === 'range') {
            const tu = parseInt(sdbTuTuan?.value, 10) || 1;
            const den = parseInt(sdbDenTuan?.value, 10) || tu;
            sdbSoTuanTinh.value = String(Math.max(1, Math.abs(den - tu) + 1));
        } else if (cachedSdbData && cachedSdbData.tuTuan && cachedSdbData.denTuan && cachedSdbData.denTuan >= cachedSdbData.tuTuan) {
            sdbSoTuanTinh.value = String(cachedSdbData.denTuan - cachedSdbData.tuTuan + 1);
        }
    }

    const onSdbRangeChanged = () => {
        if (sdbWeekRangeBox) sdbWeekRangeBox.style.display = sdbRangeMode?.value === 'range' ? 'flex' : 'none';
        syncSoTuanFromSelectedRange();
        saveSdbSalaryConfig();
        if (cachedSdbData) renderSdbData(cachedSdbData, false);
    };
    if (sdbRangeMode) {
        sdbRangeMode.addEventListener('change', onSdbRangeChanged);
    }
    [sdbTuTuan, sdbDenTuan].forEach(el => {
        if (el) {
            el.addEventListener('input', onSdbRangeChanged);
            el.addEventListener('change', onSdbRangeChanged);
        }
    });
    if (sdbHangGv) {
        sdbHangGv.addEventListener('change', () => {
            populateBacLuongOptions(sdbHangGv.value, sdbBacLuong?.value || 1);
            saveSdbSalaryConfig();
        });
    }
    [sdbConcurrency, sdbAutoLoadBg, sdbAssumeFullCurrentWeek, sdbScanAllSchool, sdbDinhMuc, sdbKiemNhiem, sdbSoTuanTinh, sdbBacLuong, sdbLuongCoSo, sdbPcThamNien, sdbPcChucVu, sdbPcKhuVuc, sdbPcUuDai, sdbPcKhac, sdbTyLeThuaGio].forEach(el => {
        if (el) {
            el.addEventListener('input', saveSdbSalaryConfig);
            el.addEventListener('change', saveSdbSalaryConfig);
        }
    });

    if (sdbAnalysisList) {
        sdbAnalysisList.addEventListener('click', (e) => {
            const card = e.target.closest('.khdh-grp-item');
            if (!card) return;
            if (sdbFilterMon) sdbFilterMon.value = card.dataset.mon || '';
            if (sdbFilterLop) sdbFilterLop.value = card.dataset.lop || '';
            if (sdbFilterTuan) sdbFilterTuan.value = '';
            renderSdbLessonsTable();
        });
    }
    [sdbFilterMon, sdbFilterLop, sdbFilterTuan, sdbOnlyErrorChk].forEach(el => {
        if (el) el.addEventListener('change', renderSdbLessonsTable);
    });
    if (sdbSearchInput) sdbSearchInput.addEventListener('input', renderSdbLessonsTable);

    function reanalyzeSdbLocally() {
        saveSdbSalaryConfig();
        if (!cachedSdbData || !Array.isArray(cachedSdbData.lessons) || cachedSdbData.lessons.length === 0) return;
        if (window.VnEduExcelReader && typeof window.VnEduExcelReader.analyzeLbgLessons === 'function') {
            const minW = Math.max(1, parseInt(sdbMinConsecutiveWeeks?.value, 10) || 2);
            const hk = (cachedSdbData.tuTuan && cachedSdbData.tuTuan > 18) ? '2' : '1';
            const newAnalysis = window.VnEduExcelReader.analyzeLbgLessons(cachedSdbData.lessons, hk, minW, cachedSdbSchoolData?.lessons || null);
            const updated = { ...cachedSdbData, analysis: newAnalysis };
            renderSdbData(updated, false);
            storageSet({ sdbSignedData: updated });
        }
    }
    [sdbSalaryDetails, sdbAnalysisDetails].forEach(det => {
        if (det) det.addEventListener('toggle', saveSdbSalaryConfig);
    });
    if (sdbMinConsecutiveWeeks) {
        sdbMinConsecutiveWeeks.addEventListener('click', (e) => e.stopPropagation());
    }
    if (sdbMinConsecutiveWeeks) {
        sdbMinConsecutiveWeeks.addEventListener('input', reanalyzeSdbLocally);
        sdbMinConsecutiveWeeks.addEventListener('change', reanalyzeSdbLocally);
    }

    // ==================== THỐNG KÊ THỪA GIỜ THEO TUẦN & THÁNG (MẪU EXCEL) ====================
    let cachedSchoolWeeksForOt = [];
    let cachedHomeroomForOt = '';

    function buildOvertimeMatrixReport() {
        const scope = getActiveSdbScope();
        const lessons = scope.effectiveLessons || scope.lessons;
        if (!lessons.length && !scope.isRange) return null;
        if (!cachedSdbData?.lessons?.length) return null;

        const teacherName = cachedSdbData?.teacherName || tenGiaoVienInput?.value?.trim() || 'Giáo viên';
        const homeroomLop = cachedHomeroomForOt || chuNhiemLopInput?.value?.trim() || '';
        const dinhMucTuan = Math.max(1, parseFloat(sdbDinhMuc?.value) || 19);
        const totalKiemNhiem = Math.max(0, parseFloat(sdbKiemNhiem?.value) || 0);
        const cnPerWeek = homeroomLop ? Math.min(4, totalKiemNhiem) : 0;
        const knPerWeek = Math.max(0, totalKiemNhiem - cnPerWeek);

        // Xác định danh sách tuần đúng theo phạm vi khoảng tuần đang chọn
        const tu = scope.tuTuan || 1;
        const den = scope.denTuan || tu;
        const weekSet = new Set();
        for (let w = tu; w <= den; w++) weekSet.add(w);
        if (!scope.isRange) {
            lessons.forEach(l => {
                const wn = parseInt(String(l.weekKey || '').replace(/\D/g, ''), 10);
                if (wn >= 1 && wn <= 40) weekSet.add(wn);
            });
        }
        const weekNums = Array.from(weekSet).sort((a, b) => a - b);

        // Xác định tháng của từng tuần từ schoolWeeks hoặc ngày học thực tế trong tuần
        const monthByWeek = new Map();
        const swMap = new Map();
        (cachedSchoolWeeksForOt || []).forEach(w => {
            if (w && w.tuan) swMap.set(Number(w.tuan), w);
        });
        for (const wn of weekNums) {
            let mNum = 0;
            const sw = swMap.get(wn);
            if (sw && sw.startMs) {
                const midMs = sw.startMs + 3 * 86400000; // Thứ 5 trong tuần để xác định chính xác tháng
                mNum = new Date(midMs).getUTCMonth() + 1;
            }
            if (!mNum) {
                const sample = lessons.find(l => parseInt(String(l.weekKey || '').replace(/\D/g, ''), 10) === wn && l.ngay);
                if (sample) {
                    const dm = String(sample.ngay).match(/\d{1,2}[\/\-.](\d{1,2})/);
                    if (dm) mNum = parseInt(dm[1], 10);
                }
            }
            if (!mNum) mNum = 8 + Math.floor((wn - 1) / 4);
            if (mNum > 12) mNum -= 12;
            monthByWeek.set(wn, mNum);
        }

        // Nhóm các cột tuần liên tiếp theo tháng để merge header tháng
        const monthGroups = [];
        for (const wn of weekNums) {
            const m = monthByWeek.get(wn);
            const last = monthGroups[monthGroups.length - 1];
            if (last && last.month === m) {
                last.weeks.push(wn);
            } else {
                monthGroups.push({ month: m, weeks: [wn] });
            }
        }

        // Gom theo (Môn dạy, Lớp)
        const pairMap = new Map();
        lessons.forEach(l => {
            const monLabel = l.phanMon ? `${l.mon} (${l.phanMon})` : l.mon;
            const lop = String(l.lop || '').toUpperCase();
            const wn = parseInt(String(l.weekKey || '').replace(/\D/g, ''), 10);
            const key = `${monLabel}||${lop}`;
            if (!pairMap.has(key)) {
                pairMap.set(key, { mon: monLabel, lop, weekCounts: new Map(), total: 0 });
            }
            const g = pairMap.get(key);
            g.weekCounts.set(wn, (g.weekCounts.get(wn) || 0) + 1);
            g.total++;
        });

        const rows = Array.from(pairMap.values()).sort((a, b) =>
            a.mon.localeCompare(b.mon, 'vi') || a.lop.localeCompare(b.lop, undefined, { numeric: true })
        );

        // Tính tổng hợp từng tuần (gồm dạy thực + Chủ nhiệm + Kiêm nhiệm)
        const weekTotals = new Map();
        for (const wn of weekNums) {
            let sum = cnPerWeek + knPerWeek;
            rows.forEach(r => { sum += (r.weekCounts.get(wn) || 0); });
            weekTotals.set(wn, sum);
        }

        const totalTeachingAndExtra = Array.from(weekTotals.values()).reduce((s, v) => s + v, 0);
        const totalQuota = dinhMucTuan * weekNums.length;
        const totalOvertime = totalTeachingAndExtra - totalQuota;

        // Tổng hợp theo tháng (bên phải)
        const monthlyMap = new Map();
        for (const wn of weekNums) {
            const m = monthByWeek.get(wn);
            if (!monthlyMap.has(m)) monthlyMap.set(m, { month: m, weekCount: 0, actual: 0, quota: 0, overtime: 0 });
            const mm = monthlyMap.get(m);
            mm.weekCount++;
            mm.quota += dinhMucTuan;
            mm.actual += (weekTotals.get(wn) || 0);
            mm.overtime = mm.actual - mm.quota;
        }
        const monthlySummary = Array.from(monthlyMap.values());

        return {
            teacherName,
            homeroomLop,
            dinhMucTuan,
            cnPerWeek,
            knPerWeek,
            weekNums,
            monthGroups,
            rows,
            weekTotals,
            totalTeachingAndExtra,
            totalQuota,
            totalOvertime,
            monthlySummary
        };
    }

    function buildOvertimeHtmlTables(rep, forExcel = false) {
        if (!rep) return '';
        const br = forExcel ? '<br style="mso-data-placement:same-cell;">' : '<br>';
        const bdr = forExcel ? 'border:.5pt solid #000000;' : 'border:1px solid #334155;';
        const tdStyle = forExcel
            ? `${bdr}padding:4px 6px;font-family:"Times New Roman",serif;font-size:11pt;vertical-align:middle;`
            : `${bdr}padding:3px 6px;vertical-align:middle;`;
        const spacerStyle = forExcel
            ? 'border-top:none !important;border-bottom:none !important;width:24px;background:#ffffff;'
            : 'border-top:none !important;border-bottom:none !important;width:16px;background:transparent;';
        const emptyRightStyle = forExcel
            ? 'border:.5pt solid #d9d9d9;background:#ffffff;'
            : 'border:1px solid #e2e8f0;background:#ffffff;';
        const hdrBeige = forExcel ? `${tdStyle}background:#e8e4d8;font-weight:bold;text-align:center;` : 'class="ot-hdr-beige"';
        const hdrBlue = forExcel ? `${tdStyle}background:#cfe2f3;font-weight:bold;text-align:center;` : 'class="ot-hdr-blue"';

        const totalTeacherRowspan = rep.rows.length + 2;
        const rightColCount = rep.monthlySummary.length + 3;

        const monSpans = [];
        for (let i = 0; i < rep.rows.length; i++) {
            if (i > 0 && rep.rows[i].mon === rep.rows[i - 1].mon) {
                monSpans.push(0);
            } else {
                let sp = 1;
                while (i + sp < rep.rows.length && rep.rows[i + sp].mon === rep.rows[i].mon) sp++;
                monSpans.push(sp);
            }
        }

        const monthHdrCells = rep.monthGroups.map((mg, idx) => {
            const label = (idx === 0 && mg.weeks.length === 1) ? `T${mg.month}` : `Tháng ${mg.month}`;
            return `<th colspan="${mg.weeks.length}" ${forExcel ? `style="${hdrBeige}"` : hdrBeige}>${label}</th>`;
        }).join('');

        const weekHdrCells = rep.weekNums.map(wn =>
            `<th ${forExcel ? `style="${hdrBeige}"` : hdrBeige}>${wn}</th>`
        ).join('');

        const mCols = rep.monthlySummary.map(m => `<th ${forExcel ? `style="${hdrBlue}"` : hdrBlue}>T${m.month}</th>`).join('');
        const mQuotaCells = rep.monthlySummary.map(m => `<th ${forExcel ? `style="${hdrBlue}"` : hdrBlue}>${m.quota}</th>`).join('');

        const headerHtml =
            `<tr>` +
            `<th rowspan="3" ${forExcel ? `style="${hdrBeige}"` : hdrBeige}>HỌ VÀ TÊN GIÁO VIÊN</th>` +
            `<th rowspan="3" ${forExcel ? `style="${hdrBeige}"` : hdrBeige}>MÔN DẠY</th>` +
            `<th rowspan="3" ${forExcel ? `style="${hdrBeige}"` : hdrBeige}>LỚP</th>` +
            `<th colspan="${rep.weekNums.length}" ${forExcel ? `style="${hdrBeige}"` : hdrBeige}>SỐ TIẾT THỰC DẠY THEO TUẦN</th>` +
            `<th rowspan="3" ${forExcel ? `style="${hdrBeige}"` : hdrBeige}>TỔNG SỐ${br}TIẾT THỰC${br}DẠY</th>` +
            `<th rowspan="3" ${forExcel ? `style="${hdrBeige}"` : hdrBeige}>TỔNG SỐ${br}TIẾT ĐỊNH${br}MỨC</th>` +
            `<th rowspan="3" ${forExcel ? `style="${hdrBeige}color:#dc2626;"` : 'class="ot-hdr-beige ot-red"'}>SỐ TIẾT${br}ĐỀ NGHỊ${br}THANH TOÁN</th>` +
            `<th rowspan="3" class="ot-spacer" style="${spacerStyle}"></th>` +
            `<th colspan="${rightColCount}" ${forExcel ? `style="${hdrBlue}"` : hdrBlue}>TỔNG HỢP THEO THÁNG</th>` +
            `</tr>` +
            `<tr>${monthHdrCells}<th ${forExcel ? `style="${hdrBlue}"` : hdrBlue}>Tháng</th>${mCols}<th ${forExcel ? `style="${hdrBlue}"` : hdrBlue}>Tổng</th><th rowspan="2" ${forExcel ? `style="${hdrBlue}"` : hdrBlue}>Họ và${br}tên</th></tr>` +
            `<tr>${weekHdrCells}<th ${forExcel ? `style="${hdrBlue}"` : hdrBlue}>Số tiết dạy định mức</th>${mQuotaCells}<th ${forExcel ? `style="${hdrBlue}"` : hdrBlue}>${rep.totalQuota}</th></tr>`;

        const blankRightCells = Array.from({ length: rightColCount }, () => `<td class="ot-ghost" style="${emptyRightStyle}"></td>`).join('');

        const bodyRowsHtml = rep.rows.map((r, idx) => {
            const gvCell = idx === 0
                ? `<td rowspan="${totalTeacherRowspan}" style="text-align:center;font-weight:600;background:#ffffff;${tdStyle}">${escKhdh(rep.teacherName)}</td>`
                : '';
            const monCell = monSpans[idx] > 0
                ? `<td rowspan="${monSpans[idx]}" style="text-align:center;background:#ffffff;${tdStyle}">${escKhdh(r.mon)}</td>`
                : '';
            const weekCells = rep.weekNums.map(wn => {
                const cnt = r.weekCounts.get(wn) || 0;
                return `<td style="text-align:center;background:#ffffff;${tdStyle}">${cnt > 0 ? cnt : ''}</td>`;
            }).join('');

            const summaryTailCells = idx === 0
                ? `<td rowspan="${totalTeacherRowspan}" style="text-align:center;font-weight:700;background:#f8fafc;${tdStyle}">${rep.totalTeachingAndExtra}</td>` +
                  `<td rowspan="${totalTeacherRowspan}" style="text-align:center;font-weight:700;background:#f8fafc;${tdStyle}">${rep.totalQuota}</td>` +
                  `<td rowspan="${totalTeacherRowspan}" style="text-align:center;font-weight:700;color:#dc2626;background:#fef2f2;${tdStyle}">${rep.totalOvertime}</td>`
                : '';

            return `<tr>${gvCell}${monCell}<td style="text-align:center;background:#ffffff;${tdStyle}">${escKhdh(r.lop)}</td>${weekCells}${summaryTailCells}<td class="ot-spacer" style="${spacerStyle}"></td>${blankRightCells}</tr>`;
        }).join('');

        const cnWeekCells = rep.weekNums.map(() => `<td style="text-align:center;color:#b91c1c;background:#e8e4d8;font-weight:600;${tdStyle}">${rep.cnPerWeek}</td>`).join('');
        const knWeekCells = rep.weekNums.map(() => `<td style="text-align:center;color:#b91c1c;background:#ffffff;font-weight:600;${tdStyle}">${rep.knPerWeek}</td>`).join('');
        const cnRow = `<tr class="ot-cn-row"><td style="text-align:center;color:#b91c1c;background:#e8e4d8;font-weight:600;${tdStyle}">Chủ nhiệm</td><td style="text-align:center;color:#b91c1c;background:#e8e4d8;${tdStyle}">${escKhdh(rep.homeroomLop || '—')}</td>${cnWeekCells}<td class="ot-spacer" style="${spacerStyle}"></td>${blankRightCells}</tr>`;
        const knRow = `<tr class="ot-kn-row"><td colspan="2" style="text-align:center;color:#b91c1c;background:#ffffff;font-weight:600;${tdStyle}">Kiêm nhiệm</td>${knWeekCells}<td class="ot-spacer" style="${spacerStyle}"></td>${blankRightCells}</tr>`;

        const totalWeekCells = rep.weekNums.map(wn =>
            `<td rowspan="2" style="text-align:center;font-weight:700;background:#e8e4d8;${tdStyle}">${rep.weekTotals.get(wn) || 0}</td>`
        ).join('');
        const mActualCells = rep.monthlySummary.map(m => `<td style="text-align:center;font-weight:700;background:#e2e8f0;${tdStyle}">${m.actual}</td>`).join('');
        const mOtCells = rep.monthlySummary.map(m => `<td style="text-align:center;color:#dc2626;background:#ffffff;font-weight:700;${tdStyle}">${m.overtime}</td>`).join('');

        const bottomRow1 =
            `<tr class="ot-total-row">` +
            `<td colspan="3" rowspan="2" style="text-align:center;font-weight:700;background:#e8e4d8;${tdStyle}">TỔNG</td>` +
            `${totalWeekCells}` +
            `<td rowspan="2" style="background:#e8e4d8;${tdStyle}">&nbsp;</td>` +
            `<td rowspan="2" style="background:#e8e4d8;${tdStyle}">&nbsp;</td>` +
            `<td rowspan="2" style="background:#e8e4d8;${tdStyle}">&nbsp;</td>` +
            `<td rowspan="2" class="ot-spacer" style="${spacerStyle}"></td>` +
            `<td style="font-weight:700;background:#e2e8f0;${tdStyle}">Số tiết thực dạy</td>${mActualCells}` +
            `<td style="text-align:center;font-weight:700;background:#e2e8f0;${tdStyle}">${rep.totalTeachingAndExtra}</td>` +
            `<td rowspan="2" style="text-align:center;font-weight:600;background:#ffffff;${tdStyle}">${escKhdh(rep.teacherName)}</td>` +
            `</tr>`;

        const bottomRow2 =
            `<tr>` +
            `<td style="font-weight:700;color:#dc2626;background:#ffffff;${tdStyle}">Số tiết thừa</td>${mOtCells}` +
            `<td style="text-align:center;font-weight:700;color:#dc2626;background:#ffffff;${tdStyle}">${rep.totalOvertime}</td>` +
            `</tr>`;

        return `<table class="ot-table" ${forExcel ? 'cellspacing="0" cellpadding="4" style="border-collapse:collapse;mso-table-lspace:0pt;mso-table-rspace:0pt;"' : ''}>` +
            `<thead>${headerHtml}</thead>` +
            `<tbody>${bodyRowsHtml}${cnRow}${knRow}${bottomRow1}${bottomRow2}</tbody>` +
            `</table>`;
    }

    // --- Bộ điều khiển thu phóng (Zoom) cho Modal Thống kê thừa giờ (dùng chung SĐB & Toàn trường) ---
    let sdbOtCurrentZoom = 1.0;
    const sdbOtZoomOutBtn = document.getElementById('sdbOtZoomOutBtn');
    const sdbOtZoomPctBtn = document.getElementById('sdbOtZoomPctBtn');
    const sdbOtZoomInBtn = document.getElementById('sdbOtZoomInBtn');
    const sdbOtZoomFitBtn = document.getElementById('sdbOtZoomFitBtn');

    function setOvertimeModalZoom(nextScale, anchorClientX = null, anchorClientY = null) {
        if (!sdbOtPreviewWrap) return;
        const stage = sdbOtPreviewWrap.querySelector('.ot-zoom-stage');
        if (!stage) return;
        const clamped = Math.max(0.30, Math.min(2.20, Math.round(nextScale * 100) / 100));
        const prev = sdbOtCurrentZoom || 1.0;
        if (anchorClientX != null && anchorClientY != null && prev > 0) {
            const rect = sdbOtPreviewWrap.getBoundingClientRect();
            const relX = anchorClientX - rect.left;
            const relY = anchorClientY - rect.top;
            const contentX = (sdbOtPreviewWrap.scrollLeft + relX) / prev;
            const contentY = (sdbOtPreviewWrap.scrollTop + relY) / prev;
            sdbOtCurrentZoom = clamped;
            stage.style.zoom = String(clamped);
            sdbOtPreviewWrap.scrollLeft = Math.max(0, contentX * clamped - relX);
            sdbOtPreviewWrap.scrollTop = Math.max(0, contentY * clamped - relY);
        } else {
            sdbOtCurrentZoom = clamped;
            stage.style.zoom = String(clamped);
        }
        if (sdbOtZoomPctBtn) sdbOtZoomPctBtn.textContent = `${Math.round(clamped * 100)}%`;
    }

    function fitOvertimeModalToWidth() {
        if (!sdbOtPreviewWrap) return;
        const stage = sdbOtPreviewWrap.querySelector('.ot-zoom-stage');
        if (!stage) return;
        const prev = sdbOtCurrentZoom || 1.0;
        stage.style.zoom = '1';
        const naturalW = stage.scrollWidth || stage.getBoundingClientRect().width || 0;
        const availW = Math.max(200, sdbOtPreviewWrap.clientWidth - 14);
        stage.style.zoom = String(prev);
        if (naturalW > 0) {
            const fit = Math.max(0.35, Math.min(1.0, availW / naturalW));
            setOvertimeModalZoom(fit);
            sdbOtPreviewWrap.scrollLeft = 0;
        }
    }

    function renderOvertimeModalPreview(innerHtml) {
        if (!sdbOtPreviewWrap) return;
        sdbOtPreviewWrap.innerHTML = `<div class="ot-zoom-stage" style="display:inline-block;transform-origin:top left;">${innerHtml}</div>`;
        sdbOtPreviewWrap.scrollLeft = 0;
        sdbOtPreviewWrap.scrollTop = 0;
        const defaultZoom = (window.innerWidth <= 540 || typeof window.__dntShareFile === 'function') ? 0.68 : 1.0;
        sdbOtCurrentZoom = 1.0;
        setOvertimeModalZoom(defaultZoom);
    }

    if (sdbOtZoomOutBtn) sdbOtZoomOutBtn.addEventListener('click', () => setOvertimeModalZoom(sdbOtCurrentZoom - 0.12));
    if (sdbOtZoomInBtn) sdbOtZoomInBtn.addEventListener('click', () => setOvertimeModalZoom(sdbOtCurrentZoom + 0.12));
    if (sdbOtZoomPctBtn) sdbOtZoomPctBtn.addEventListener('click', () => setOvertimeModalZoom(Math.abs(sdbOtCurrentZoom - 1.0) < 0.05 ? 0.68 : 1.0));
    if (sdbOtZoomFitBtn) sdbOtZoomFitBtn.addEventListener('click', fitOvertimeModalToWidth);

    if (sdbOtPreviewWrap) {
        let otPinchDist0 = 0;
        let otPinchScale0 = 1.0;
        let otLastTapMs = 0;
        const getTouchDist = (t1, t2) => Math.hypot(t2.clientX - t1.clientX, t2.clientY - t1.clientY);
        sdbOtPreviewWrap.addEventListener('touchstart', (e) => {
            if (e.touches.length === 2) {
                otPinchDist0 = getTouchDist(e.touches[0], e.touches[1]);
                otPinchScale0 = sdbOtCurrentZoom || 1.0;
            } else if (e.touches.length === 1) {
                const now = Date.now();
                if (now - otLastTapMs < 280) {
                    const t = e.touches[0];
                    setOvertimeModalZoom(sdbOtCurrentZoom > 0.92 ? 0.65 : 1.15, t.clientX, t.clientY);
                    otLastTapMs = 0;
                } else {
                    otLastTapMs = now;
                }
            }
        }, { passive: true });
        sdbOtPreviewWrap.addEventListener('touchmove', (e) => {
            if (e.touches.length === 2 && otPinchDist0 > 10) {
                e.preventDefault();
                const d = getTouchDist(e.touches[0], e.touches[1]);
                const midX = (e.touches[0].clientX + e.touches[1].clientX) / 2;
                const midY = (e.touches[0].clientY + e.touches[1].clientY) / 2;
                setOvertimeModalZoom(otPinchScale0 * (d / otPinchDist0), midX, midY);
            }
        }, { passive: false });
        sdbOtPreviewWrap.addEventListener('touchend', (e) => {
            if (e.touches.length < 2) otPinchDist0 = 0;
        }, { passive: true });
    }

    function openSdbOvertimeModal() {
        const rep = buildOvertimeMatrixReport();
        if (!rep) {
            showToast('⚠️ Chưa có dữ liệu tiết đã ký SĐB. Hãy bấm Tải SĐB trước!', true);
            return;
        }
        const filename = `Thong_ke_thua_gio_${rep.teacherName.replace(/\s+/g, '_')}.xlsx`;
        activeOvertimeModalState = { type: 'personal', schoolRep: null, singleRep: rep, filename };
        const titleEl = document.getElementById('sdbOtModalTitle');
        if (titleEl) titleEl.textContent = '📊 Thống kê thừa giờ (SĐB cá nhân)';
        if (sdbOtCopyBtn) { sdbOtCopyBtn.textContent = '📤 Chia sẻ'; sdbOtCopyBtn.title = 'Chia sẻ hình ảnh bảng Thống kê thừa giờ'; }
        const moneyText = (typeof sdbResTotalMoney !== 'undefined' && sdbResTotalMoney ? sdbResTotalMoney.textContent : '')?.trim() || '';
        const moneyPart = moneyText && moneyText !== '—' ? ` • Tiền TG: ${moneyText}` : '';
        const metaText = `GV: ${rep.teacherName} • ${rep.weekNums.length} tuần • Thực dạy (gồm CN/KN): ${rep.totalTeachingAndExtra} • Định mức: ${rep.totalQuota} • Thừa giờ: ${rep.totalOvertime}${moneyPart}`;
        const previewHtml = buildOvertimeHtmlTables(rep, false);
        const excelCopyCss = `<style>table{border-collapse:collapse;}th,td{border:.5pt solid #000000;font-family:"Times New Roman",serif;font-size:12pt;vertical-align:middle;padding:4px 6px;}td.ot-spacer,th.ot-spacer{border-top:none !important;border-bottom:none !important;background:#ffffff !important;}td.ot-ghost{border:.5pt solid #d9d9d9 !important;background:#ffffff !important;}</style>`;
        const excelHtml = excelCopyCss + buildOvertimeHtmlTables(rep, true);
        const isMobileApp = typeof window.__dntShareFile === 'function';

        if (hasChromeRuntime && !isMobileApp) {
            chrome.runtime.sendMessage({
                action: 'OPEN_OVERTIME_MODAL',
                payload: { metaText, previewHtml, excelHtml, filename, reportData: { teacherName: rep.teacherName, homeroomLop: rep.homeroomLop, cnPerWeek: rep.cnPerWeek, knPerWeek: rep.knPerWeek, weekNums: rep.weekNums, monthGroups: rep.monthGroups, rows: rep.rows.map(r => ({ mon: r.mon, lop: r.lop, weekEntries: Array.from(r.weekCounts.entries()) })), weekTotalsEntries: Array.from(rep.weekTotals.entries()), totalTeachingAndExtra: rep.totalTeachingAndExtra, totalQuota: rep.totalQuota, totalOvertime: rep.totalOvertime, monthlySummary: rep.monthlySummary } }
            }, (resp) => {
                if (!chrome.runtime.lastError && resp && resp.success) return;
                if (sdbOtModalMeta) sdbOtModalMeta.textContent = metaText;
                renderOvertimeModalPreview(previewHtml);
                if (sdbOvertimeModal) {
                    sdbOvertimeModal.classList.remove('hidden');
                    sdbOvertimeModal.style.display = 'flex';
                }
            });
        } else {
            if (sdbOtModalMeta) sdbOtModalMeta.textContent = metaText;
            renderOvertimeModalPreview(previewHtml);
            if (sdbOvertimeModal) {
                sdbOvertimeModal.classList.remove('hidden');
                sdbOvertimeModal.style.display = 'flex';
            }
        }
    }

    if (sdbOvertimeStatBtn) sdbOvertimeStatBtn.addEventListener('click', openSdbOvertimeModal);
    if (closeSdbOtModalBtn) closeSdbOtModalBtn.addEventListener('click', () => { sdbOvertimeModal.style.display = 'none'; });
    if (sdbOvertimeModal) sdbOvertimeModal.addEventListener('click', (e) => { if (e.target === sdbOvertimeModal) sdbOvertimeModal.style.display = 'none'; });

    if (sdbOtCopyBtn) {
        sdbOtCopyBtn.addEventListener('click', async () => {
            const mode = activeOvertimeModalState?.type || 'personal';
            const rep = mode === 'school_single'
                ? activeOvertimeModalState.singleRep
                : (mode === 'personal' ? buildOvertimeMatrixReport() : null);
            const targetEl = sdbOtPreviewWrap
                ? (sdbOtPreviewWrap.querySelector('.school-ot-export-root') || sdbOtPreviewWrap.querySelector('table'))
                : null;
            if (!targetEl) return;
            // Riêng Thống kê thừa giờ TOÀN TRƯỜNG: xuất và chia sẻ file PDF (khổ A4 ngang đa trang sắc nét) thay vì gửi 1 ảnh dài
            if (mode === 'school_full' && window.VnEduExcelReader?.renderDomTableToPdfBytes) {
                const pdfName = (activeOvertimeModalState?.filename || 'Thong_ke_thua_gio_toan_truong.xlsx').replace(/\.xlsx?$/i, '.pdf');
                try {
                    showToast('⏳ Đang tạo file PDF Thống kê thừa giờ toàn trường...');
                    const zoomStageEl = sdbOtPreviewWrap?.querySelector('.ot-zoom-stage');
                    const prevZoomStr = zoomStageEl ? zoomStageEl.style.zoom : '';
                    if (zoomStageEl) zoomStageEl.style.zoom = '1';
                    let pdfBytes = null;
                    try {
                        pdfBytes = await window.VnEduExcelReader.renderDomTableToPdfBytes(targetEl);
                    } finally {
                        if (zoomStageEl) zoomStageEl.style.zoom = prevZoomStr;
                    }
                    if (pdfBytes && pdfBytes.length > 0) {
                        if (typeof window.__dntShareFile === 'function') {
                            const ok = await window.__dntShareFile(pdfBytes, pdfName, 'application/pdf');
                            if (ok) {
                                showToast('📄 Đã mở chia sẻ file PDF Thống kê thừa giờ toàn trường!');
                                return;
                            }
                        } else {
                            const blob = new Blob([pdfBytes], { type: 'application/pdf' });
                            const url = URL.createObjectURL(blob);
                            const a = document.createElement('a');
                            a.href = url;
                            a.download = pdfName;
                            document.body.appendChild(a);
                            a.click();
                            a.remove();
                            setTimeout(() => URL.revokeObjectURL(url), 1500);
                            showToast('📄 Đã xuất file PDF Thống kê thừa giờ toàn trường!');
                            return;
                        }
                    }
                } catch (e) {
                    console.warn('⚠️ [VnEdu Tools - DNT] Xuất/chia sẻ PDF Thừa giờ toàn trường lỗi:', e);
                    showToast('⚠️ Lỗi tạo file PDF Thừa giờ toàn trường!', true);
                    return;
                }
            }
            const pngName = (activeOvertimeModalState?.filename || (rep ? `Thong_ke_thua_gio_${(rep.teacherName || 'GiaoVien').replace(/\s+/g, '_')}.xlsx` : 'Thong_ke_thua_gio.xlsx')).replace(/\.xlsx?$/i, '.png');
            if (typeof window.__dntShareFile === 'function' && window.VnEduExcelReader?.renderDomTableToPngBlob) {
                try {
                    const zoomStageEl = sdbOtPreviewWrap?.querySelector('.ot-zoom-stage');
                    const prevZoomStr = zoomStageEl ? zoomStageEl.style.zoom : '';
                    if (zoomStageEl) zoomStageEl.style.zoom = '1';
                    let pngBlob = null;
                    try {
                        pngBlob = await window.VnEduExcelReader.renderDomTableToPngBlob(targetEl);
                    } finally {
                        if (zoomStageEl) zoomStageEl.style.zoom = prevZoomStr;
                    }
                    if (pngBlob) {
                        const ok = await window.__dntShareFile(pngBlob, pngName, 'image/png');
                        if (ok) {
                            showToast('📤 Đã mở chia sẻ ảnh Thống kê thừa giờ!');
                            return;
                        }
                    }
                } catch (e) {
                    console.warn('⚠️ [VnEdu Tools - DNT] Chia sẻ ảnh Thừa giờ lỗi:', e);
                }
            }
            const tableEl = sdbOtPreviewWrap ? sdbOtPreviewWrap.querySelector('table') : null;
            const htmlStr = `<style>table{border-collapse:collapse;}th,td{border:.5pt solid #000000;font-family:"Times New Roman",serif;font-size:12pt;vertical-align:middle;padding:4px 6px;}td.ot-spacer,th.ot-spacer{border-top:none !important;border-bottom:none !important;background:#ffffff !important;}td.ot-ghost{border:.5pt solid #d9d9d9 !important;background:#ffffff !important;}</style>` + (rep ? buildOvertimeHtmlTables(rep, true) : (sdbOtPreviewWrap?.innerHTML || ''));
            const tsv = tableEl
                ? Array.from(tableEl.rows).map(tr => Array.from(tr.cells).map(c => (c.innerText || '').replace(/\s+/g, ' ').trim()).join('\t')).join('\n')
                : '';
            let copiedDual = false;
            let copied = false;
            try {
                if (navigator.clipboard && typeof navigator.clipboard.write === 'function' && window.ClipboardItem) {
                    const itemData = {
                        'text/html': new Blob([htmlStr], { type: 'text/html' })
                    };
                    if (tableEl && window.VnEduExcelReader?.renderDomTableToPngBlob) {
                        itemData['image/png'] = window.VnEduExcelReader.renderDomTableToPngBlob(tableEl).then(b => {
                            if (!b) throw new Error('PNG null');
                            copiedDual = true;
                            return b;
                        });
                    }
                    await navigator.clipboard.write([new ClipboardItem(itemData)]);
                    copied = true;
                }
            } catch (e) {
                console.warn('⚠️ [VnEdu Tools - DNT] Copy Thừa giờ ClipboardItem lỗi:', e);
                copiedDual = false;
                copied = false;
            }
            if (!copied) {
                const host = document.createElement('div');
                host.style.cssText = 'position:fixed;left:-99999px;top:0;opacity:0;';
                host.innerHTML = htmlStr;
                document.body.appendChild(host);
                try {
                    const sel = window.getSelection();
                    const range = document.createRange();
                    range.selectNodeContents(host);
                    sel.removeAllRanges();
                    sel.addRange(range);
                    copied = document.execCommand('copy');
                    sel.removeAllRanges();
                } catch (_) {
                    copied = false;
                } finally {
                    host.remove();
                }
            }
            if (copiedDual) {
                showToast('📋 Đã copy bảng Thống kê thừa giờ (dán Excel thành bảng, Zalo thành ảnh)!');
            } else if (copied) {
                showToast('📋 Đã copy bảng Thống kê thừa giờ — dán trực tiếp vào Excel (Ctrl+V)!');
            } else {
                showToast('⚠️ Trình duyệt chặn copy HTML, hãy dùng nút Xuất file Excel (.xlsx)!', true);
            }
        });
    }

    async function downloadOvertimeExcelFile() {
        const mode = activeOvertimeModalState?.type || 'personal';
        let bytes = null;
        let filename = activeOvertimeModalState?.filename || 'Thong_ke_thua_gio.xlsx';
        try {
            if (mode === 'school_full' && activeOvertimeModalState?.schoolRep) {
                bytes = await window.VnEduExcelReader.buildSchoolOvertimeXlsxBytes(activeOvertimeModalState.schoolRep);
                filename = activeOvertimeModalState.filename || 'Thong_ke_thua_gio_toan_truong.xlsx';
            } else {
                const rep = mode === 'school_single' ? activeOvertimeModalState?.singleRep : buildOvertimeMatrixReport();
                if (!rep) {
                    showToast('⚠️ Chưa có dữ liệu tiết đã ký SĐB. Hãy bấm Tải SĐB trước!', true);
                    return;
                }
                bytes = await window.VnEduExcelReader.buildOvertimeXlsxBytes(rep);
                filename = `Thong_ke_thua_gio_${(rep.teacherName || 'GiaoVien').replace(/\s+/g, '_')}.xlsx`;
            }
            if (!bytes) {
                showToast('⚠️ Không tạo được file Excel!', true);
                return;
            }
            const mime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
            if (typeof window.__dntShareFile === 'function') {
                const ok = await window.__dntShareFile(bytes, filename, mime);
                if (ok) {
                    showToast('📤 Đã mở chia sẻ file Excel (.xlsx)!');
                    return;
                }
            }
            const blob = new Blob([bytes], { type: mime });
            const url = URL.createObjectURL(blob);
            const a = document.createElement('a');
            a.href = url;
            a.download = filename;
            document.body.appendChild(a);
            a.click();
            a.remove();
            setTimeout(() => URL.revokeObjectURL(url), 1500);
            showToast('📥 Đã tải xuống file Excel (.xlsx) chuẩn!');
        } catch (e) {
            showToast('❌ Lỗi xuất file Excel: ' + (e?.message || e), true);
        }
    }

    if (sdbOtExportExcelBtn) sdbOtExportExcelBtn.addEventListener('click', downloadOvertimeExcelFile);

    function setSdbFetchingUi(isBusy) {
        if (sdbReloadBtn) {
            sdbReloadBtn.disabled = isBusy;
            sdbReloadBtn.textContent = isBusy ? '⏳ Đang tải...' : '🔄 Tải SĐB';
        }
        if (sdbForceReloadBtn) sdbForceReloadBtn.disabled = isBusy;
        if (sdbStopBtn) sdbStopBtn.style.display = isBusy ? '' : 'none';
    }

    if (sdbStopBtn) {
        sdbStopBtn.addEventListener('click', () => {
            if (hasChromeRuntime) {
                chrome.runtime.sendMessage({ action: 'STOP_FETCH_SDB' }, () => {
                    stopSdbProgressTimer();
                    if (sdbProgressWrap) sdbProgressWrap.style.display = 'none';
                    setSdbFetchingUi(false);
                    if (sdbSummaryPill) sdbSummaryPill.textContent = '⏹️ Đã dừng tải SĐB — bạn có thể dùng vnEdu bình thường';
                    showToast('⏹️ Đã dừng tải SĐB');
                });
            }
        });
    }

    function triggerFetchSdb(forceFullRescan = false) {
        setSdbFetchingUi(true);
        renderSdbProgressState({ msg: forceFullRescan ? '♻️ Đang quét mới toàn bộ SĐB...' : '⏳ Đang tải SĐB...', pct: 2, etaText: 'Đang ước tính...' });
        const opts = {
            rangeMode: sdbRangeMode?.value || 'all',
            tuTuan: sdbTuTuan?.value || '1',
            denTuan: sdbDenTuan?.value || '18',
            concurrency: 'auto',
            autoLoadBg: sdbAutoLoadBg?.checked === true,
            scanAllSchool: sdbScanAllSchool?.checked === true,
            concurrency: 'auto',
            minConsecutiveWeeks: Math.max(1, parseInt(sdbMinConsecutiveWeeks?.value, 10) || 2),
            forceFullRescan
        };
        if (hasChromeRuntime) {
            chrome.runtime.sendMessage({ action: 'FETCH_SDB_SIGNED', options: opts }, (response) => {
                setSdbFetchingUi(false);
                if (chrome.runtime.lastError || !response || !response.success || !response.result?.ok) {
                    const msg = chrome.runtime.lastError?.message || response?.result?.error || response?.error || 'Không tải được SĐB';
                    if (sdbSummaryPill) sdbSummaryPill.textContent = '⚠️ ' + msg;
                    showToast('⚠️ ' + msg, true);
                } else {
                    const r = response.result;
                    showToast(`✅ Đã tải ${r.count} tiết SĐB trong ${r.elapsedSec || '?'}s`);
                }
            });
        } else {
            if (sdbReloadBtn) { sdbReloadBtn.disabled = false; sdbReloadBtn.textContent = '🔄 Tải SĐB'; }
            if (sdbForceReloadBtn) sdbForceReloadBtn.disabled = false;
        }
    }
    if (sdbReloadBtn) sdbReloadBtn.addEventListener('click', () => triggerFetchSdb(false));
    if (sdbForceReloadBtn) {
        sdbForceReloadBtn.addEventListener('click', async () => {
            if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                await new Promise(resolve => chrome.storage.local.remove(['sdbSignedData', 'sdbSchoolData', 'sdbWeekCache', 'sdbSignedProgress'], resolve));
            }
            cachedSdbData = null;
            renderSdbProgressState(null);
            renderSdbData(null, false);
            showToast('🗑️ Đã xoá dữ liệu & bộ nhớ đệm SĐB!');
        });
    }

    if (sdbCopyReportBtn) {
        sdbCopyReportBtn.addEventListener('click', () => {
            const an = cachedSdbData?.analysis;
            if (!an || !an.analyzed) return showToast('⚠️ Chưa có dữ liệu SĐB', true);
            const errGroups = an.analyzed.filter(g => g.issues && g.issues.length > 0);
            if (!errGroups.length) return showToast('✅ Không có lỗi ký thiếu/thừa nào!');
            const lines = ['BÁO CÁO KIỂM TRA KÝ SỔ ĐẦU BÀI (THIẾU / THỪA TIẾT PPCT)'];
            errGroups.forEach(g => {
                lines.push(`\n• ${g.lop} - ${g.label} (${g.issues.length} lỗi):`);
                g.issues.forEach(it => lines.push(`  - ${it.text}`));
            });
            navigator.clipboard?.writeText(lines.join('\n')).then(() => showToast('📋 Đã copy báo cáo lỗi SĐB!'));
        });
    }


    // ==================== CÁC TIẾT CHƯA KÝ (TUẦN TRƯỚC & TUẦN HIỆN TẠI) ====================
    const unsignedAlertsTitle = document.getElementById('unsignedAlertsTitle');
    const unsignedAlertsTbody = document.getElementById('unsignedAlertsTbody');
    const refreshUnsignedAlertsBtn = document.getElementById('refreshUnsignedAlertsBtn');

    function renderUnsignedAlerts(data) {
        if (!unsignedAlertsTbody || !unsignedAlertsTitle) return;
        if (!data) {
            unsignedAlertsTitle.textContent = '🔔 Các tiết chưa ký (đến hôm nay)';
            unsignedAlertsTitle.style.color = '#334155';
            unsignedAlertsTbody.innerHTML = '<tr><td colspan="7" style="text-align:center;color:#64748b;padding:12px;">⏳ Đang chờ tự động kiểm tra tuần trước &amp; tuần hiện tại...</td></tr>';
            return;
        }
        const items = Array.isArray(data.items) ? data.items : [];
        const total = Number(data.totalTiet) || 0;
        const wkLabel = data.prevWeek ? `T${data.prevWeek} &amp; T${data.curWeek}` : `T${data.curWeek || '?'}`;
        if (total === 0) {
            unsignedAlertsTitle.innerHTML = `✅ Đã ký đủ đến hôm nay (${wkLabel})`;
            unsignedAlertsTitle.style.color = '#047857';
            unsignedAlertsTbody.innerHTML = `<tr><td colspan="7" style="text-align:center;color:#059669;font-weight:700;padding:14px;">🎉 Không có tiết nào chưa ký trong Tuần ${data.prevWeek ? `${data.prevWeek} &amp; ` : ''}${data.curWeek || ''} tính đến ${data.todayStr || 'hôm nay'}!</td></tr>`;
            return;
        }
        unsignedAlertsTitle.innerHTML = `🔔 Các tiết chưa ký (${total} tiết • ${wkLabel})`;
        unsignedAlertsTitle.style.color = '#dc2626';
        unsignedAlertsTbody.innerHTML = items.map(it => `
            <tr style="background:#fef2f2;">
                <td style="font-weight:700;color:#b91c1c;text-align:center;">T${it.tuan}</td>
                <td style="font-weight:600;text-align:center;">${escapeAttr(it.ngay || '—')}</td>
                <td style="text-align:center;white-space:nowrap;">${escapeAttr(it.thuBuoi || '—')}</td>
                <td style="text-align:center;font-weight:600;">${escapeAttr(it.tiet || '—')}</td>
                <td style="text-align:center;font-weight:700;color:#1d4ed8;">${escapeAttr(it.lop || '—')}</td>
                <td style="font-weight:600;">${escapeAttr(it.mon || '—')}</td>
                <td style="text-align:center;font-weight:700;color:#dc2626;">${it.soTiet}</td>
            </tr>
        `).join('');
    }

    if (refreshUnsignedAlertsBtn) {
        refreshUnsignedAlertsBtn.addEventListener('click', () => {
            if (!hasChromeRuntime) return;
            refreshUnsignedAlertsBtn.disabled = true;
            refreshUnsignedAlertsBtn.textContent = '⏳ Đang quét...';
            chrome.runtime.sendMessage({ action: 'REFRESH_UNSIGNED_ALERTS' }, (resp) => {
                refreshUnsignedAlertsBtn.disabled = false;
                refreshUnsignedAlertsBtn.textContent = '🔄 Quét lại';
                const r = resp?.result;
                if (chrome.runtime.lastError || !resp?.success || !r?.ok) {
                    showToast('⚠️ ' + (chrome.runtime.lastError?.message || resp?.error || r?.error || 'Không quét được tiết chưa ký'), true);
                } else {
                    renderUnsignedAlerts(r);
                    showToast(r.totalTiet > 0 ? `🔔 Còn ${r.totalTiet} tiết chưa ký đến hôm nay` : '✅ Đã ký đủ 100% đến hôm nay!');
                }
            });
        });
    }


    // Tự động làm mới tuần hiện tại & giao diện nếu để mở qua ngày mới
    let lastPanelDateKey = new Date().toDateString();
    setInterval(() => {
        const curKey = new Date().toDateString();
        if (curKey !== lastPanelDateKey) {
            lastPanelDateKey = curKey;
            populateAutoSignKhdhWeeks(cachedKhdhData, cachedSchoolWeeksForOt);
            if (hasChromeRuntime) {
                chrome.runtime.sendMessage({ action: 'REFRESH_UNSIGNED_ALERTS' }, () => { void chrome.runtime.lastError; });
            }
        }
    }, 60 * 1000);

    // ==================== INITIAL LOAD ====================
    storageGet([
        'activeTab',
        'savedConfig', 'savedTasks', 'signAllKHDH', 'configOpen', 'taskListOpen',
        'autoLogs', 'currentStatus', 'isRunning', 'progressData',
        'soKetConfigV2',
        'vneduConfig', 'vneduRows', 'upGaEnabled', 'lbgSyncMeta', 'lbgKhdhData', 'khdhMinWeeks', 'sdbSignedData', 'sdbSalaryConfig', 'schoolWeeks',
        'lbgConfig',
        'lbgKySoFolders',
        'lbgApprovalStatus',
        'schoolWeeks',
        'savedStudentsByClass', 'studentClassStats', 'unsignedAlertsData',
        'loginInfo',
        'schoolClassesInfo'
    ]).then((res) => {
        if (res.activeTab && ['autosign', 'soket', 'upga', 'lbg', 'khdh', 'sdb', 'daythay', 'info'].includes(res.activeTab)) {
            switchTab(res.activeTab, false);
        }

        // Load Module 1
        const defaultCfg = {
            nhanXet: 'Lớp học chú ý',
            nhanXetKiemTra: 'Lớp nghiêm túc',
            dauHieuNhanBiet: 'Kiểm tra',
            dauHieuKhongDau: true,
            diem: '9',
            xepLoai: 'Tốt',
            kiemTraMieng: 'Không',
            randomKTMieng: false,
            ktMinHs: '1',
            ktMaxHs: '3',
            ktMinDiem: '5',
            ktMaxDiem: '9',
            ktXacSuatNhapDiem: '50',
            ktKieuTen: 'ten',
            chuNhiemLop: '7A1',
            yKienNhanXet: DEFAULT_GVCN_COMMENT,
            tocDoChay: '1.0',
            doMoGiaoDien: 92,
            ghiDeSdb: false,
            ghiDeGVCN: false,
            autoCheckThongKe: true,
            amBaoHoanTat: true,
            autoFilterDsSdb: true,
            tenGiaoVien: 'Dương Ngọc Tú'
        };
        applyAutoSignConfig(res.savedConfig || defaultCfg);

        if (signAllKHDHInput) signAllKHDHInput.checked = res.signAllKHDH === true;
        if (signAllKHDHInput) updateTaskListVisibility(signAllKHDHInput.checked);

        if (res.configOpen !== undefined) configSection.open = res.configOpen;
        if (taskListSection && res.taskListOpen !== undefined) taskListSection.open = res.taskListOpen;

        if (Array.isArray(res.autoLogs) && res.autoLogs.length > 0) {
            logBox.textContent = res.autoLogs.join('\n');
            logBox.scrollTop = logBox.scrollHeight;
        }
        if (res.currentStatus) statusEl.textContent = res.currentStatus;
        if (res.progressData) renderProgress(res.progressData);
        updateAutoSignUIState(res.isRunning === true);

        const tasks = Array.isArray(res.savedTasks) && res.savedTasks.length > 0
            ? res.savedTasks
            : defaultAutoSignTasks;
        renderTaskRows(tasks);
        setupAutoSignListeners();

        // Load Module 2
        applySoKetConfig(res.soKetConfigV2 || soKetDefaults);

        // Load Module 3
        upGaEnabledToggle.checked = res.upGaEnabled !== false;
        if (res.vneduConfig) {
            loaiGiaoAnInput.value = res.vneduConfig.loaiGiaoAn || '';
            toChuyenMonInput.value = res.vneduConfig.toChuyenMon || '';
            doLechTuanInput.value = res.vneduConfig.doLechTuan || '';
        }
        renderUpGaRows(res.vneduRows || []);
        renderLbgSyncBadge(res.lbgSyncMeta || null);
        if (khdhMinConsecutiveWeeks && res.khdhMinWeeks !== undefined) khdhMinConsecutiveWeeks.value = String(res.khdhMinWeeks);
        populateAutoSignKhdhWeeks(res.lbgKhdhData || null, res.schoolWeeks || []);
        renderKhdhData(res.lbgKhdhData || null);
        applySdbSalaryConfig(res.sdbSalaryConfig || null);
        if (Array.isArray(res.schoolWeeks)) cachedSchoolWeeksForOt = res.schoolWeeks;
        if (res.schoolClassesInfo?.homeroomClasses?.[0]?.tenLop) cachedHomeroomForOt = res.schoolClassesInfo.homeroomClasses[0].tenLop;
        renderSdbData(res.sdbSignedData || null, false);
        renderUnsignedAlerts(res.unsignedAlertsData || null);

        // Load Module 4
        cachedSchoolWeeksForLbg = Array.isArray(res.schoolWeeks) ? res.schoolWeeks : (res.schoolWeeks?.weeks || []);
        if (res.lbgApprovalStatus && Number(res.lbgApprovalStatus.parserVersion || 0) >= 2) {
            applyLbgApprovalStatusUI(res.lbgApprovalStatus, false);
        }
        applyLbgConfig(res.lbgConfig || lbgDefaults);
        setTimeout(() => {
            refreshLbgTabData();
        }, 900);
        if (lbgKetChuyenTuan) {
            const curWkLbg = detectCurrentSchoolWeekVn(cachedSchoolWeeksForLbg, res.lbgKhdhData?.lessons || []);
            if (curWkLbg > 0) {
                lbgKetChuyenTuan.value = String(curWkLbg);
                syncLbgKetChuyenDateForWeek(curWkLbg);
            } else if (lbgKetChuyenNgay && !lbgKetChuyenNgay.value) {
                syncLbgKetChuyenDateForWeek(lbgKetChuyenTuan.value);
            }
        }

        // Load saved student list summary
        updateStudentSummary(res.savedStudentsByClass || null);

        // Load Module 5 (Info)
        renderLoginInfo(res.loginInfo || null);
        if (res.studentClassStats) cachedStudentClassStats = res.studentClassStats;
        renderSchoolClassesInfo(res.schoolClassesInfo || null);
    });

    // ==================== REALTIME STORAGE SYNC ====================
    if (hasChromeStorage && chrome.storage.onChanged) {
        chrome.storage.onChanged.addListener((changes, area) => {
            if (area !== 'local') return;
            if (changes.currentStatus) {
                const text = changes.currentStatus.newValue || '';
                statusEl.textContent = text;
                if (text.includes('Hoàn thành') || text.includes('Hoàn tất')) {
                    statusEl.style.color = '#047857';
                    updateAutoSignUIState(false);
                } else if (text.includes('Dừng')) {
                    statusEl.style.color = '#dc2626';
                    updateAutoSignUIState(false);
                } else {
                    statusEl.style.color = '#1d4ed8';
                }
            }
            if (changes.autoLogs) {
                const logs = changes.autoLogs.newValue || [];
                logBox.textContent = logs.join('\n');
                logBox.scrollTop = logBox.scrollHeight;
            }
            if (changes.progressData && changes.progressData.newValue) {
                renderProgress(changes.progressData.newValue);
            }
            if (changes.isRunning) {
                updateAutoSignUIState(changes.isRunning.newValue === true);
            }
            if (changes.loginInfo) {
                renderLoginInfo(changes.loginInfo.newValue || null);
            }
            if (changes.schoolClassesInfo) {
                if (changes.schoolClassesInfo.newValue?.homeroomClasses?.[0]?.tenLop) cachedHomeroomForOt = changes.schoolClassesInfo.newValue.homeroomClasses[0].tenLop;
                renderSchoolClassesInfo(changes.schoolClassesInfo.newValue || null);
            }
            if (changes.schoolWeeks && Array.isArray(changes.schoolWeeks.newValue)) {
                cachedSchoolWeeksForOt = changes.schoolWeeks.newValue;
                cachedSchoolWeeksForLbg = changes.schoolWeeks.newValue;
                populateAutoSignKhdhWeeks(cachedKhdhData || null, changes.schoolWeeks.newValue);
                if (lbgKetChuyenTuan) {
                    const curWkLive = detectCurrentSchoolWeekVn(changes.schoolWeeks.newValue, cachedKhdhData?.lessons || []);
                    if (curWkLive > 0) {
                        lbgKetChuyenTuan.value = String(curWkLive);
                        syncLbgKetChuyenDateForWeek(curWkLive);
                    }
                }
                populateAutoSignKhdhWeeks(cachedKhdhData, cachedSchoolWeeksForOt);
            }
            if (changes.savedStudentsByClass) {
                updateStudentSummary(changes.savedStudentsByClass.newValue || null);
            }
            if (changes.studentClassStats) {
                cachedStudentClassStats = changes.studentClassStats.newValue || {};
                renderSchoolClassesInfo(latestSchoolClassesInfo);
            }
            if (changes.vneduRows && Array.isArray(changes.vneduRows.newValue)) {
                renderUpGaRows(changes.vneduRows.newValue);
            }
            if (changes.lbgSyncMeta) {
                renderLbgSyncBadge(changes.lbgSyncMeta.newValue || null);
            }
            if (changes.lbgKhdhData) {
                populateAutoSignKhdhWeeks(changes.lbgKhdhData.newValue || null, cachedSchoolWeeksForOt);
                renderKhdhData(changes.lbgKhdhData.newValue || null);
            }
            if (changes.unsignedAlertsData) {
                renderUnsignedAlerts(changes.unsignedAlertsData.newValue || null);
            }
            if (changes.sdbSignedData) {
                renderSdbData(changes.sdbSignedData.newValue || null, true);
            }
            if (changes.sdbSignedProgress) {
                renderSdbProgressState(changes.sdbSignedProgress.newValue || null);
            }
            if (changes.vneduConfig && changes.vneduConfig.newValue) {
                const vc = changes.vneduConfig.newValue;
                if (vc.loaiGiaoAn !== undefined) loaiGiaoAnInput.value = vc.loaiGiaoAn;
                if (vc.toChuyenMon !== undefined) toChuyenMonInput.value = vc.toChuyenMon;
                if (vc.doLechTuan !== undefined) doLechTuanInput.value = vc.doLechTuan;
            }
            if (changes.studentsLoading && studentDataSummary) {
                if (changes.studentsLoading.newValue === true && cachedStudentsCount === 0) {
                    studentDataSummary.textContent = '⏳ Đang tải DS...';
                }
            }
        });
    }

    // ==================== TAB DẠY THAY ====================
    const dtReloadMetaBtn = document.getElementById('dtReloadMetaBtn');
    const dtAbsentGvSelect = document.getElementById('dtAbsentGv');
    const dtGvSearchInput = document.getElementById('dtGvSearch');
    const dtWeekSelect = document.getElementById('dtWeekSelect');
    const dtFromThuSelect = document.getElementById('dtFromThu');
    const dtToThuSelect = document.getElementById('dtToThu');
    const dtGroupSelect = document.getElementById('dtGroupSelect');
    const dtSearchBtn = document.getElementById('dtSearchBtn');
    const dtCopyBtn = document.getElementById('dtCopyBtn');
    const dtExportExcelBtn = document.getElementById('dtExportExcelBtn');
    const dtOnlySameSubjChk = document.getElementById('dtOnlySameSubjChk');
    const dtProgressWrap = document.getElementById('dtProgressWrap');
    const dtProgressFill = document.getElementById('dtProgressFill');
    const dtProgressText = document.getElementById('dtProgressText');
    const dtStatusBar = document.getElementById('dtStatusBar');
    const dtResultBody = document.getElementById('dtResultBody');

    let dtMetaCache = null;
    let dtLastResult = null;
    let dtInitLoaded = false;

    function dtNorm(s) {
        return String(s || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd').replace(/\s+/g, ' ').trim();
    }

    function dtEscapeHtml(s) {
        return String(s || '')
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;');
    }

    function populateDayThayTeacherSelect(filterText = '') {
        if (!dtAbsentGvSelect) return;
        const prevVal = dtAbsentGvSelect.value;
        const teachers = (Array.isArray(dtMetaCache?.teachers) ? dtMetaCache.teachers : []).filter(t => !t.isSchoolAccount);
        const q = dtNorm(filterText);
        const filtered = q ? teachers.filter(t => dtNorm(`${t.name} ${t.toName || ''} ${t.mon || ''}`).includes(q)) : teachers;

        dtAbsentGvSelect.innerHTML = '';
        if (filtered.length === 0) {
            const opt = document.createElement('option');
            opt.value = '';
            opt.textContent = teachers.length === 0 ? '-- Chưa có danh sách GV --' : '-- Không tìm thấy GV phù hợp --';
            dtAbsentGvSelect.appendChild(opt);
            return;
        }
        filtered.forEach(t => {
            const opt = document.createElement('option');
            opt.value = String(t.id);
            const extra = [t.toName, t.mon].filter(Boolean).join(' • ');
            opt.textContent = extra ? `${t.name} (${extra})` : t.name;
            dtAbsentGvSelect.appendChild(opt);
        });
        if (prevVal && filtered.some(t => String(t.id) === prevVal)) {
            dtAbsentGvSelect.value = prevVal;
        } else if (dtMetaCache?.selfGvId && filtered.some(t => String(t.id) === String(dtMetaCache.selfGvId))) {
            dtAbsentGvSelect.value = String(dtMetaCache.selfGvId);
        }
    }

    function applyDayThayMeta(meta) {
        if (!meta || !meta.ok) return;
        dtMetaCache = meta;

        populateDayThayTeacherSelect(dtGvSearchInput ? dtGvSearchInput.value : '');

        if (dtWeekSelect) {
            const prevW = dtWeekSelect.value;
            dtWeekSelect.innerHTML = '';
            const weeks = Array.isArray(meta.weeks) && meta.weeks.length > 0 ? meta.weeks : [];
            if (weeks.length > 0) {
                weeks.forEach(w => {
                    const num = Number(w.tuan || w.week || w.id || 0);
                    if (!num) return;
                    const opt = document.createElement('option');
                    opt.value = String(num);
                    const range = (w.tuNgay && w.denNgay) ? ` (${w.tuNgay} - ${w.denNgay})` : ((w.startDate && w.endDate) ? ` (${w.startDate} - ${w.endDate})` : '');
                    opt.textContent = `Tuần ${num}${range}`;
                    dtWeekSelect.appendChild(opt);
                });
            } else {
                for (let w = 1; w <= 38; w++) {
                    const opt = document.createElement('option');
                    opt.value = String(w);
                    opt.textContent = `Tuần ${w}`;
                    dtWeekSelect.appendChild(opt);
                }
            }
            const curWStr = String(meta.currentWeek || 1);
            const targetW = (prevW && Number(prevW) >= Number(curWStr) && Array.from(dtWeekSelect.options).some(o => o.value === prevW))
                ? prevW
                : curWStr;
            if (Array.from(dtWeekSelect.options).some(o => o.value === targetW)) {
                dtWeekSelect.value = targetW;
            }
        }

        if (dtGroupSelect) {
            const prevG = dtGroupSelect.value || 'ALL';
            dtGroupSelect.innerHTML = '';
            const optAll = document.createElement('option');
            optAll.value = 'ALL';
            const eligibleAllCnt = (meta.teachers || []).filter(t => !t.isPrincipal && !t.isSchoolAccount).length;
            optAll.textContent = `Tất cả (Toàn trường - ${eligibleAllCnt} GV)`;
            dtGroupSelect.appendChild(optAll);

            (meta.groups || []).forEach(g => {
                const gNorm = dtNorm(g.name);
                const cnt = (meta.teachers || []).filter(t => !t.isPrincipal && !t.isSchoolAccount && ((Array.isArray(t.toIds) && t.toIds.map(String).includes(String(g.id))) || (t.toId && String(t.toId) === String(g.id)) || (Array.isArray(t.toNames) && t.toNames.some(n => dtNorm(n) === gNorm)) || (t.toName && dtNorm(t.toName) === gNorm))).length;
                const opt = document.createElement('option');
                opt.value = String(g.id);
                opt.textContent = cnt > 0 ? `${g.name} (${cnt} GV)` : g.name;
                dtGroupSelect.appendChild(opt);
            });
            if (Array.from(dtGroupSelect.options).some(o => o.value === prevG)) {
                dtGroupSelect.value = prevG;
            }
        }

        if (dtStatusBar) {
            const gvCount = (meta.teachers || []).length;
            const grpCount = (meta.groups || []).length;
            const principals = Array.isArray(meta.detectedPrincipals) ? meta.detectedPrincipals : [];
            const principalNote = principals.length > 0 ? ` • Đã loại Hiệu trưởng (${dtEscapeHtml(principals.join(', '))}) khỏi DS dạy thay` : '';
            const note = meta.fallbackNote ? ` <span style="color:#b45309;">(${dtEscapeHtml(meta.fallbackNote)})</span>` : '';
            dtStatusBar.innerHTML = `✅ Đã nạp <b>${gvCount} giáo viên</b>, <b>${grpCount} tổ chuyên môn</b> (Tuần hiện tại: <b>Tuần ${meta.currentWeek || 1}</b>)${principalNote}.${note}`;
        }
    }

    function loadDayThayInit(forceRefresh = false) {
        if (!hasChromeRuntime) return;
        if (dtReloadMetaBtn) {
            dtReloadMetaBtn.disabled = true;
            dtReloadMetaBtn.textContent = '⏳ Đang tải...';
        }
        if (dtStatusBar) dtStatusBar.textContent = '⏳ Đang tải danh sách giáo viên, tổ chuyên môn và tuần học từ vnEdu...';

        chrome.runtime.sendMessage({ action: 'FETCH_DAY_THAY_INIT', options: { forceRefresh } }, (resp) => {
            if (dtReloadMetaBtn) {
                dtReloadMetaBtn.disabled = false;
                dtReloadMetaBtn.textContent = '🔄 Tải DS GV';
            }
            if (dtProgressWrap) dtProgressWrap.classList.add('hidden');
            if (chrome.runtime.lastError || !resp || !resp.success || !resp.result || !resp.result.ok) {
                const err = resp?.result?.error || resp?.error || 'Không tải được danh sách giáo viên từ vnEdu.';
                if (dtStatusBar) dtStatusBar.innerHTML = `<span style="color:#dc2626;">⚠️ ${dtEscapeHtml(err)}</span>`;
                return;
            }
            dtInitLoaded = true;
            applyDayThayMeta(resp.result);
        });
    }

    function renderDayThayTable(data) {
        if (!dtResultBody) return;
        dtLastResult = data;
        const onlySameSubj = dtOnlySameSubjChk ? dtOnlySameSubjChk.checked : false;

        if (!data || !Array.isArray(data.lessons) || data.lessons.length === 0) {
            dtResultBody.innerHTML = `<tr><td colspan="7" class="dt-empty-cell">Giáo viên <b>${dtEscapeHtml(data?.absentGv?.name || '')}</b> không có tiết dạy nào trong khoảng Thứ ${data?.fromThu || 2} – Thứ ${data?.toThu || 7} (Tuần ${data?.tuanHoc || ''}).</td></tr>`;
            if (dtCopyBtn) dtCopyBtn.disabled = true;
            if (dtExportExcelBtn) dtExportExcelBtn.disabled = true;
            return;
        }

        if (dtCopyBtn) dtCopyBtn.disabled = false;
        if (dtExportExcelBtn) dtExportExcelBtn.disabled = false;
        let lastThu = null;
        let altFlag = false;

        const rowsHtml = data.lessons.map(les => {
            if (lastThu !== null && les.thuNum !== lastThu) altFlag = !altFlag;
            lastThu = les.thuNum;

            const subsAll = Array.isArray(les.substitutes) ? les.substitutes : [];
            const subs = onlySameSubj ? subsAll.filter(s => s.sameSubject) : subsAll;

            let subsHtml = '';
            if (subs.length === 0) {
                subsHtml = `<span style="color:#dc2626;font-style:italic;">${onlySameSubj && subsAll.length > 0 ? 'Không có GV cùng môn không có tiết dạy (tắt lọc để xem ' + subsAll.length + ' GV khác)' : 'Không có GV nào không có tiết dạy tiết này'}</span>`;
            } else {
                const sameSubjCnt = subs.filter(s => s.sameSubject).length;
                const countHint = sameSubjCnt > 0
                    ? `<div class="dt-sub-count">${subs.length} GV không có tiết dạy (${sameSubjCnt} ★ cùng môn)</div>`
                    : `<div class="dt-sub-count">${subs.length} GV không có tiết dạy</div>`;
                const cleanDispName = (raw) => String(raw || '').replace(/\s*[-–]\s*[a-z0-9._%+-]{3,}$/i, '').trim() || raw;
                const chips = subs.map(s => {
                    const cls = s.sameSubject ? 'dt-sub-chip same-subj' : (s.sameGroup ? 'dt-sub-chip same-grp' : 'dt-sub-chip');
                    const tip = [
                        s.toName ? `Tổ: ${s.toName}` : '',
                        s.sameSubject ? 'Cùng môn (theo LBG tuần này)' : '',
                        `Số tiết ngày này: ${s.dayLessonsCount || 0}`
                    ].filter(Boolean).join(' • ');
                    return `<span class="${cls}" title="${dtEscapeHtml(tip)}">${s.sameSubject ? '★ ' : ''}${dtEscapeHtml(cleanDispName(s.name))}</span>`;
                }).join('');
                subsHtml = `${countHint}<div class="dt-subs-list">${chips}</div>`;
            }

            const shortDate = les.ngay ? String(les.ngay).replace(/\/20\d{2}$/, '') : '';
            const isChieu = les.buoiKey === 'chieu' || dtNorm(les.buoi).includes('chieu');
            const buoiBadge = `<span class="dt-buoi-badge ${isChieu ? 'chieu' : 'sang'}">${isChieu ? 'Chiều' : 'Sáng'}</span>`;
            const timeHtml = `<div><b>${dtEscapeHtml(les.thuLabel)}</b></div>${shortDate ? `<div style="font-size:11px;color:var(--muted);">${dtEscapeHtml(shortDate)}</div>` : ''}<div>${buoiBadge}</div>`;
            const ppctRaw = String(les.ppct || '').trim();
            const ppctLabel = ppctRaw ? (/^ti[eế]t/i.test(ppctRaw) ? ppctRaw : `Tiết ${ppctRaw}`) : '';

            return `<tr class="${altFlag ? 'dt-day-alt' : ''}">
                <td class="dt-time-cell">${timeHtml}</td>
                <td style="text-align:center;font-weight:700;">${les.tiet}</td>
                <td class="dt-lop-cell" style="text-align:center;font-weight:700;color:#1d4ed8;">${dtEscapeHtml(les.lop)}</td>
                <td class="dt-lesson-cell" style="text-align:center;">${dtEscapeHtml(les.mon)}</td>
                <td style="text-align:center;color:var(--muted);font-weight:600;white-space:nowrap;">${dtEscapeHtml(ppctLabel)}</td>
                <td class="dt-lesson-cell" style="font-size:11.5px;font-weight:700;">${dtEscapeHtml(les.tenBai)}</td>
                <td>${subsHtml}</td>
            </tr>`;
        }).join('');

        dtResultBody.innerHTML = rowsHtml;
    }

    const dtFilterDetails = document.getElementById('dtFilterDetails');
    const dtSummaryHint = document.getElementById('dtSummaryHint');
    if (dtFilterDetails && dtSummaryHint) {
        dtFilterDetails.addEventListener('toggle', () => {
            if (dtFilterDetails.open) {
                dtSummaryHint.textContent = '(Bấm để thu gọn)';
            } else if (dtLastResult && dtLastResult.absentGv?.name) {
                const nm = String(dtLastResult.absentGv.name).replace(/\s*[-–]\s*[a-z0-9._%+-]{3,}$/i, '').trim() || dtLastResult.absentGv.name;
                dtSummaryHint.textContent = `• ${nm} • Tuần ${dtLastResult.tuanHoc} (T${dtLastResult.fromThu}–T${dtLastResult.toThu})`;
            } else {
                dtSummaryHint.textContent = '(Bấm để mở bộ lọc)';
            }
        });
    }
    if (dtReloadMetaBtn) {
        dtReloadMetaBtn.addEventListener('click', (e) => {
            e.preventDefault();
            e.stopPropagation();
            loadDayThayInit(true);
        });
    }
    if (dtGvSearchInput) {
        dtGvSearchInput.addEventListener('input', () => populateDayThayTeacherSelect(dtGvSearchInput.value));
    }
    function syncDayThayThuRange() {
        if (!dtFromThuSelect || !dtToThuSelect) return;
        const fromVal = parseInt(dtFromThuSelect.value, 10) || 2;
        let toVal = parseInt(dtToThuSelect.value, 10) || 7;
        if (toVal < fromVal) toVal = fromVal;
        dtToThuSelect.innerHTML = '';
        for (let d = fromVal; d <= 7; d++) {
            const opt = document.createElement('option');
            opt.value = String(d);
            opt.textContent = `Thứ ${d}`;
            if (d === toVal) opt.selected = true;
            dtToThuSelect.appendChild(opt);
        }
    }
    if (dtFromThuSelect) dtFromThuSelect.addEventListener('change', () => syncDayThayThuRange('from'));
    if (dtToThuSelect) dtToThuSelect.addEventListener('change', () => syncDayThayThuRange('to'));
    syncDayThayThuRange('from');

    if (dtOnlySameSubjChk) {
        dtOnlySameSubjChk.addEventListener('change', () => {
            if (dtLastResult) renderDayThayTable(dtLastResult);
        });
    }

    if (dtSearchBtn) {
        dtSearchBtn.addEventListener('click', () => {
            if (!hasChromeRuntime) return;
            const absentGvId = dtAbsentGvSelect ? dtAbsentGvSelect.value : '';
            if (!absentGvId) {
                showToast('Vui lòng chọn giáo viên nghỉ (hoặc bấm "🔄 Tải DS GV")!', true);
                return;
            }
            const absentGvObj = (dtMetaCache?.teachers || []).find(t => String(t.id) === absentGvId);
            const tuanHoc = parseInt(dtWeekSelect?.value || '1', 10) || 1;
            const fromThu = parseInt(dtFromThuSelect?.value || '2', 10) || 2;
            const toThu = parseInt(dtToThuSelect?.value || '7', 10) || 7;
            const groupId = dtGroupSelect ? dtGroupSelect.value : 'ALL';
            const groupObj = (dtMetaCache?.groups || []).find(g => String(g.id) === groupId);

            dtSearchBtn.disabled = true;
            dtSearchBtn.textContent = '⏳ Đang quét LBG...';
            if (dtProgressWrap) dtProgressWrap.classList.remove('hidden');
            if (dtProgressFill) dtProgressFill.style.width = '5%';
            if (dtProgressText) dtProgressText.textContent = 'Đang tải Lịch báo giảng giáo viên nghỉ...';

            chrome.runtime.sendMessage({
                action: 'FIND_SUBSTITUTE_TEACHERS',
                options: {
                    absentGvId,
                    absentGvName: absentGvObj?.name || '',
                    tuanHoc,
                    fromThu,
                    toThu,
                    groupId,
                    groupName: groupId === 'ALL' ? 'Toàn trường' : (groupObj?.name || ''),
                    capHoc: dtMetaCache?.capHoc || '2'
                }
            }, (resp) => {
                dtSearchBtn.disabled = false;
                dtSearchBtn.textContent = '🔍 Tìm giáo viên dạy thay';
                if (dtProgressWrap) dtProgressWrap.classList.add('hidden');

                if (chrome.runtime.lastError || !resp || !resp.success || !resp.result || !resp.result.ok) {
                    const err = resp?.result?.error || resp?.error || 'Lỗi khi tìm giáo viên dạy thay.';
                    if (dtStatusBar) dtStatusBar.innerHTML = `<span style="color:#dc2626;">⚠️ ${dtEscapeHtml(err)}</span>`;
                    return;
                }
                const r = resp.result;
                renderDayThayTable(r);
                const cleanGvTitle = String(r.absentGv?.name || '').replace(/\s*[-–]\s*[a-z0-9._%+-]{3,}$/i, '').trim() || (r.absentGv?.name || '');
                if (dtFilterDetails && dtSummaryHint) {
                    if (Array.isArray(r.lessons) && r.lessons.length > 0) {
                        dtFilterDetails.open = false;
                        dtSummaryHint.textContent = `• ${cleanGvTitle} • Tuần ${r.tuanHoc} (T${r.fromThu}–T${r.toThu})`;
                    } else {
                        dtFilterDetails.open = true;
                        dtSummaryHint.textContent = '(Bấm để thu gọn)';
                    }
                }
                if (dtStatusBar) {
                    const failTxt = r.failedCount > 0 ? ` (${r.failedCount} GV lỗi mạng)` : '';
                    dtStatusBar.innerHTML = `✅ <b>${dtEscapeHtml(cleanGvTitle)}</b> (Tuần ${r.tuanHoc}, Thứ ${r.fromThu}–${r.toThu}): có <b>${r.lessons.length} tiết</b> cần dạy thay • Đã quét LBG <b>${r.scannedCount}/${r.totalCandidates} GV</b> (${dtEscapeHtml(r.groupName || 'Toàn trường')})${failTxt}.`;
                }
            });
        });
    }

    function buildDayThayExportHtml(data, onlySameSubj) {
        const title = `LỊCH DẠY THAY - GV NGHỈ: ${data.absentGv?.name || ''} - TUẦN ${data.tuanHoc} (THỨ ${data.fromThu} ĐẾN THỨ ${data.toThu})`;
        const subTitle = `Phạm vi: ${data.groupName || 'Toàn trường'}${onlySameSubj ? ' • Chỉ giáo viên cùng môn' : ''}`;
        const cleanDispName = (raw) => String(raw || '').replace(/\s*[-–]\s*[a-z0-9._%+-]{3,}$/i, '').trim() || raw;
        const htmlRows = data.lessons.map((les, idx) => {
            const subsAll = Array.isArray(les.substitutes) ? les.substitutes : [];
            const subs = onlySameSubj ? subsAll.filter(s => s.sameSubject) : subsAll;
            const subNames = subs.map(s => {
                const nm = cleanDispName(s.name);
                return s.sameSubject ? `★ ${nm}` : nm;
            }).join(', ') || 'Không có GV nào không có tiết dạy';
            const thuCell = les.ngay ? `${les.thuLabel} (${les.ngay})` : les.thuLabel;
            const ppctRaw = String(les.ppct || '').trim();
            const ppctLabel = ppctRaw ? (/^ti[eế]t/i.test(ppctRaw) ? ppctRaw : `Tiết ${ppctRaw}`) : '';
            const rowCls = idx % 2 === 1 ? ' class="dnt-exp-alt"' : '';
            return `<tr${rowCls}>
                <td style="text-align:center;">${idx + 1}</td>
                <td style="text-align:center;">${dtEscapeHtml(thuCell)}</td>
                <td style="text-align:center;">${dtEscapeHtml(les.buoi)}</td>
                <td style="text-align:center;font-weight:700;">${les.tiet}</td>
                <td style="text-align:center;font-weight:700;">${dtEscapeHtml(les.lop)}</td>
                <td style="text-align:left;">${dtEscapeHtml(les.mon)}</td>
                <td style="text-align:center;">${dtEscapeHtml(ppctLabel)}</td>
                <td style="text-align:left;font-weight:600;">${dtEscapeHtml(les.tenBai || '')}</td>
                <td class="dnt-exp-sub-col" style="text-align:left;">${dtEscapeHtml(subNames)}</td>
            </tr>`;
        }).join('');

        return `<table style="width:1180px;border-collapse:collapse;background:#ffffff;table-layout:fixed;">
            <tr class="dnt-exp-title-row"><th colspan="9" style="background:#eff6ff;color:#1e3a8a;font-size:15px;text-align:center;padding:10px 12px;">${dtEscapeHtml(title)}<br>${dtEscapeHtml(subTitle)}</th></tr>
            <tr class="dnt-exp-head-row" style="background:#1d4ed8;color:#ffffff;">
                <th style="width:42px;">STT</th>
                <th style="width:128px;">Thứ / Ngày</th>
                <th style="width:58px;">Buổi</th>
                <th style="width:46px;">Tiết</th>
                <th style="width:56px;">Lớp</th>
                <th style="width:118px;">Môn</th>
                <th style="width:70px;">PPCT</th>
                <th style="width:232px;">Tên bài dạy</th>
                <th style="width:430px;">Giáo viên có thể dạy thay</th>
            </tr>
            ${htmlRows}
        </table>`;
    }

    if (dtCopyBtn) {
        dtCopyBtn.addEventListener('click', async () => {
            if (!dtLastResult || !Array.isArray(dtLastResult.lessons) || dtLastResult.lessons.length === 0) return;
            const onlySameSubj = dtOnlySameSubjChk ? dtOnlySameSubjChk.checked : false;
            const htmlStr = buildDayThayExportHtml(dtLastResult, onlySameSubj);

            // Tạo bảng ẩn nền trắng chuẩn tách biệt Dark Mode để render ảnh PNG sắc nét
            const offscreen = document.createElement('div');
            offscreen.className = 'dnt-export-light-sheet';
            offscreen.style.cssText = 'position:fixed;left:-99999px;top:0;width:1200px;background:#ffffff;padding:10px;z-index:-1;';
            offscreen.innerHTML = htmlStr;
            document.body.appendChild(offscreen);
            const exportTbl = offscreen.querySelector('table');

            if (typeof window.__dntShareFile === 'function' && exportTbl && window.VnEduExcelReader?.renderDomTableToPngBlob) {
                try {
                    const pngBlob = await window.VnEduExcelReader.renderDomTableToPngBlob(exportTbl);
                    offscreen.remove();
                    if (pngBlob) {
                        const safeName = (dtLastResult.absentGv?.name || 'GiaoVien').replace(/\s+/g, '_').replace(/[^\wÀ-ỹ_-]/g, '');
                        const ok = await window.__dntShareFile(pngBlob, `Lich_day_thay_${safeName}_Tuan_${dtLastResult.tuanHoc || ''}.png`, 'image/png');
                        if (ok) {
                            showToast('📤 Đã mở chia sẻ ảnh bảng dạy thay!');
                            return;
                        }
                    }
                } catch (e) {
                    offscreen.remove();
                    console.warn('⚠️ [VnEdu Tools - DNT] Chia sẻ ảnh Dạy thay lỗi:', e);
                }
            }

            let copiedDual = false;
            let copied = false;
            try {
                if (navigator.clipboard && typeof navigator.clipboard.write === 'function' && window.ClipboardItem) {
                    const itemData = {
                        'text/html': new Blob([htmlStr], { type: 'text/html' })
                    };
                    if (exportTbl && window.VnEduExcelReader?.renderDomTableToPngBlob) {
                        const pngBlob = await window.VnEduExcelReader.renderDomTableToPngBlob(exportTbl);
                        if (pngBlob) {
                            itemData['image/png'] = pngBlob;
                            copiedDual = true;
                        }
                    }
                    await navigator.clipboard.write([new ClipboardItem(itemData)]);
                    copied = true;
                }
            } catch (e) {
                console.warn('⚠️ [VnEdu Tools - DNT] Copy Dạy thay ClipboardItem lỗi:', e);
                copiedDual = false;
                copied = false;
            }

            if (!copied) {
                try {
                    const sel = window.getSelection();
                    const range = document.createRange();
                    range.selectNodeContents(offscreen);
                    sel.removeAllRanges();
                    sel.addRange(range);
                    copied = document.execCommand('copy');
                    sel.removeAllRanges();
                } catch (_) {
                    copied = false;
                }
            }
            offscreen.remove();

            if (copiedDual) {
                showToast('📋 Đã copy bảng Dạy thay (dán Excel thành bảng, Zalo thành ảnh PNG)!');
            } else if (copied) {
                showToast('📋 Đã copy bảng Dạy thay — dán trực tiếp vào Excel/Word (Ctrl+V)!');
            } else {
                showToast('⚠️ Trình duyệt chặn copy, hãy dùng nút 📥 Xuất Excel (.xlsx)!', true);
            }
        });
    }

    if (dtExportExcelBtn) {
        dtExportExcelBtn.addEventListener('click', async () => {
            if (!dtLastResult || !Array.isArray(dtLastResult.lessons) || dtLastResult.lessons.length === 0) {
                showToast('⚠️ Chưa có dữ liệu bảng dạy thay để xuất!', true);
                return;
            }
            if (!window.VnEduExcelReader?.buildDayThayXlsxBytes) {
                showToast('⚠️ Thiếu bộ xuất Excel (.xlsx).', true);
                return;
            }
            try {
                const onlySameSubj = dtOnlySameSubjChk ? dtOnlySameSubjChk.checked : false;
                const bytes = await window.VnEduExcelReader.buildDayThayXlsxBytes(dtLastResult, { onlySameSubj });
                if (!bytes) return;
                const safeName = (dtLastResult.absentGv?.name || 'GiaoVien').replace(/\s+/g, '_').replace(/[^\wÀ-ỹ_-]/g, '');
                const filename = `Lich_day_thay_${safeName}_Tuan_${dtLastResult.tuanHoc || ''}.xlsx`;
                const mime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
                if (typeof window.__dntShareFile === 'function') {
                    const ok = await window.__dntShareFile(bytes, filename, mime);
                    if (ok) {
                        showToast('📤 Đã mở chia sẻ file Excel (.xlsx) lịch dạy thay!');
                        return;
                    }
                }
                const blob = new Blob([bytes], { type: mime });
                const url = URL.createObjectURL(blob);
                const a = document.createElement('a');
                a.href = url;
                a.download = filename;
                document.body.appendChild(a);
                a.click();
                a.remove();
                setTimeout(() => URL.revokeObjectURL(url), 1500);
                showToast('📥 Đã tải xuống file Excel (.xlsx) lịch dạy thay!');
            } catch (e) {
                showToast('❌ Lỗi xuất file Excel: ' + (e?.message || e), true);
            }
        });
    }

    // Tự động nạp cache / danh sách GV khi bấm vào tab Dạy thay
    document.querySelectorAll('.tab-btn[data-tab="daythay"]').forEach(btn => {
        btn.addEventListener('click', () => {
            if (!dtInitLoaded && hasChromeStorage) {
                chrome.storage.local.get(['dayThayMeta'], (st) => {
                    const cached = st.dayThayMeta;
                    const isDegraded = !cached || !cached.ok || Boolean(cached.fallbackNote) || !Array.isArray(cached.groups) || cached.groups.length <= 1;
                    if (cached && cached.ok && Array.isArray(cached.teachers) && cached.teachers.length > 0) {
                        applyDayThayMeta(cached);
                        if (!isDegraded) {
                            dtInitLoaded = true;
                            return;
                        }
                    }
                    loadDayThayInit(true);
                });
            }
        });
    });

    if (hasChromeRuntime) {
        chrome.runtime.onMessage.addListener((msg) => {
            if (msg && msg.action === 'KYSO_LBG_SIGN_STATUS') {
                if (lbgStatus && msg.status) lbgStatus.textContent = String(msg.status);
                if (msg.done && !msg.isError) {
                    loadLbgFolderFilesInline(false);
                    checkLbgApprovalStatus(false);
                }
                return;
            }
            if (msg && msg.action === 'KYSO_FOLDER_FILE_SIGNED') {
                if (lbgStatus) lbgStatus.textContent = '✅ Đã ký số SmartCA thành công! Đang cập nhật danh sách...';
                loadLbgFolderFilesInline(false);
                checkLbgApprovalStatus(false);
                return;
            }
            if (msg && msg.action === 'DAY_THAY_PROGRESS') {
                const total = Math.max(1, Number(msg.total) || 1);
                const done = Math.min(total, Number(msg.done) || 0);
                const pct = Math.max(5, Math.round((done / total) * 100));
                if (dtProgressWrap) dtProgressWrap.classList.remove('hidden');
                if (dtProgressFill) dtProgressFill.style.width = `${pct}%`;
                if (dtProgressText) dtProgressText.textContent = msg.text || `Đang quét LBG: ${done}/${total} giáo viên...`;
            }
        });
    }


    // ==================== TAB: THỪA GIỜ TOÀN TRƯỜNG (TT 21/2025 & TT 20/2023) ====================
    (function initSchoolOvertimeTab() {
        const summaryPill = document.getElementById('schoolOtSummaryPill');
        const reloadBtn = document.getElementById('schoolOtReloadBtn');
        const forceReloadBtn = document.getElementById('schoolOtForceReloadBtn');
        const stopBtn = document.getElementById('schoolOtStopBtn');
        const updateLawBtn = document.getElementById('schoolOtUpdateLawBtn');
        const sharedHintEl = document.getElementById('schoolOtSharedHint');
        const fullStatBtn = document.getElementById('schoolOtFullStatBtn');
        const exportBtn = document.getElementById('schoolOtExportExcelBtn');
        const progressWrap = document.getElementById('schoolOtProgressWrap');
        const progressFill = document.getElementById('schoolOtProgressFill');
        const progressMeta = document.getElementById('schoolOtProgressMeta');
        const rangeModeSel = document.getElementById('schoolOtRangeMode');
        const weekRangeBox = document.getElementById('schoolOtWeekRangeBox');
        const tuTuanInput = document.getElementById('schoolOtTuTuan');
        const denTuanInput = document.getElementById('schoolOtDenTuan');
        const assumeFullWeekChk = document.getElementById('schoolOtAssumeFullCurrentWeek');
        const defaultQuotaInput = document.getElementById('schoolOtDefaultQuota');
        const weeksCountInput = document.getElementById('schoolOtWeeksCount');
        const baseSalaryInput = document.getElementById('schoolOtBaseSalary');
        const refreshBaseSalaryBtn = document.getElementById('schoolOtRefreshBaseSalaryBtn');
        const ratePctInput = document.getElementById('schoolOtRatePct');
        try {
            chrome.storage.local.get(['salaryAllowanceOverrides'], (resOv) => {
                if (resOv && resOv.salaryAllowanceOverrides) {
                    window.__dntSalaryOverrides = resOv.salaryAllowanceOverrides;
                }
            });
            chrome.storage.onChanged.addListener((changes, area) => {
                if (area === 'local' && changes.salaryAllowanceOverrides) {
                    window.__dntSalaryOverrides = changes.salaryAllowanceOverrides.newValue || {};
                }
            });
        } catch (_) {}
        const commonPcKvInput = document.getElementById('schoolOtCommonPcKv');
        const commonPcUdInput = document.getElementById('schoolOtCommonPcUd');
        const commonPcThInput = document.getElementById('schoolOtCommonPcTh');
        const cap200Chk = document.getElementById('schoolOtCap200');
        const autoUpdateLawChk = document.getElementById('schoolOtAutoUpdateLaw');

        // Staffing (Biên chế TT 20/2023)
        const schoolTypeSel = document.getElementById('schoolOtSchoolType');
        const regionSel = document.getElementById('schoolOtRegion');
        const classCountInput = document.getElementById('schoolOtClassCount');
        const studentCountInput = document.getElementById('schoolOtStudentCount');
        const actualTeachersInput = document.getElementById('schoolOtActualTeachers');
        const actualManagersInput = document.getElementById('schoolOtActualManagers');
        const staffingBadge = document.getElementById('schoolOtStaffingBadge');
        const staffingResultEl = document.getElementById('schoolOtStaffingResult');

        const autoGvcnBtn = document.getElementById('schoolOtAutoGvcnBtn');
        const teacherCountBadge = document.getElementById('schoolOtTeacherCountBadge');
        const configSearchInput = document.getElementById('schoolOtConfigSearch');
        const configTbody = document.getElementById('schoolOtConfigTbody');
        const resultSearchInput = document.getElementById('schoolOtResultSearch');
        const resultFilterSel = document.getElementById('schoolOtResultFilter');
        const resultSortSel = document.getElementById('schoolOtResultSort');
        const resultTbody = document.getElementById('schoolOtResultTbody');
        const kpiTeachers = document.getElementById('schoolOtKpiTeachers');
        const kpiTaught = document.getElementById('schoolOtKpiTaught');
        const kpiOvertime = document.getElementById('schoolOtKpiOvertime');
        const kpiShortage = document.getElementById('schoolOtKpiShortage');
        const kpiMoney = document.getElementById('schoolOtKpiMoney');
        const resultScopeEl = document.getElementById('schoolOtResultScope');
        const kpiTeachersSub = document.getElementById('schoolOtKpiTeachersSub');
        const kpiTaughtSub = document.getElementById('schoolOtKpiTaughtSub');
        const kpiOvertimeSub = document.getElementById('schoolOtKpiOvertimeSub');
        const kpiShortageSub = document.getElementById('schoolOtKpiShortageSub');
        const kpiMoneySub = document.getElementById('schoolOtKpiMoneySub');

        if (!summaryPill || !resultTbody) return;

        let latestSchoolData = null;
        let latestClassesInfo = null;
        let latestSchoolWeeks = [];
        let latestPersonalSalaryCfg = null;
        let latestLeadershipRoles = null;
        let schoolConfig = {
            defaultQuota: 20,
            rangeMode: 'all',
            tuTuan: 1,
            denTuan: 18,
            assumeFullCurrentWeek: false,
            concurrency: 'auto',
            weeksCountManual: 0,
            baseSalary: 2530000,
            ratePct: 150,
            commonPcKv: 0,
            commonPcUd: 0,
            commonPcTh: 0,
            cap200: true,
            autoUpdateLaw: true,
            lawMeta: {
                salaryDecree: 'NĐ 161/2026/NĐ-CP',
                overtimeLaw: 'TT 21/2025/TT-BGDĐT',
                quotaLaw: 'TT 99/2026/TT-BGDĐT',
                staffingLaw: 'TT 20/2023/TT-BGDĐT',
                positionAllowanceLaw: 'TT 33/2005/TT-BGD&ĐT',
                maxCapPeriods: 200,
                quotas: { th: 24, thcs: 20, thpt: 18 },
                fetchedAt: 0,
                source: ''
            },
            staffing: {
                schoolType: 'thcs',
                region: '1',
                classCount: 0,
                studentCount: 0,
                actualTeachers: 0,
                actualManagers: 2,
                manualClasses: false,
                manualTeachers: false
            },
            teachers: {} // normName -> { name, quota, manualQuota, cn, kn, hsl, pcTn, pcVk, pcCv, pcKhac, note, manualCn }
        };
        let isSchoolBusy = false;
        let latestComputedStats = [];
        let latestWeekNums = [];
        let latestProjectedInfo = { addedCount: 0, currentWeek: 0 };
        let latestStaffingSummaryLine = '';

        function normKey(s) {
            return String(s || '')
                .normalize('NFD').replace(/[\u0300-\u036f]/g, '')
                .replace(/đ/g, 'd').replace(/Đ/g, 'D')
                .toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
        }

        function fmtNum(v) {
            const n = Number(v) || 0;
            return Number.isInteger(n) ? String(n) : String(Math.round(n * 10) / 10);
        }

        function fmtMoneyShort(v) {
            return Math.round(Number(v) || 0).toLocaleString('vi-VN') + ' đ';
        }

        function saveSchoolConfig() {
            storageSet({ schoolOvertimeConfig: schoolConfig });
        }

        function setSchoolBusyUi(busy) {
            isSchoolBusy = busy;
            if (reloadBtn) {
                reloadBtn.disabled = busy;
                reloadBtn.textContent = busy ? '⏳ Đang tải...' : '🔄 Tải toàn trường';
            }
            if (forceReloadBtn) forceReloadBtn.disabled = busy;
            if (stopBtn) stopBtn.style.display = busy ? 'inline-flex' : 'none';
            if (progressWrap) progressWrap.style.display = busy ? 'flex' : 'none';
        }

        function renderSchoolProgress(prog) {
            if (!prog) {
                if (isSchoolBusy) return;
                if (progressWrap) progressWrap.style.display = 'none';
                return;
            }
            if (progressWrap) progressWrap.style.display = 'flex';
            const pct = Math.max(0, Math.min(100, Number(prog.pct) || 0));
            if (progressFill) progressFill.style.width = `${pct}%`;
            if (progressMeta) {
                const etaSec = prog.estRemainingMs > 0 ? Math.ceil(prog.estRemainingMs / 1000) : 0;
                progressMeta.textContent = etaSec > 0 ? `${pct}% (~${etaSec}s)` : `${pct}%`;
            }
        }

        function buildHomeroomMap() {
            const map = new Map();
            const classes = latestClassesInfo?.classes || [];
            classes.forEach(c => {
                const gvcn = String(c.gvcn || c.tenGvcn || c.chuNhiem || '').trim();
                const lop = String(c.tenLop || '').trim().toUpperCase();
                if (!gvcn || !lop) return;
                const k = normKey(gvcn);
                if (!k) return;
                if (!map.has(k)) {
                    map.set(k, { lops: [lop], rawName: gvcn });
                } else if (!map.get(k).lops.includes(lop)) {
                    map.get(k).lops.push(lop);
                }
            });
            return map;
        }

        function buildLeadershipMap() {
            const map = new Map();
            const roles = Array.isArray(latestLeadershipRoles?.roles) ? latestLeadershipRoles.roles : [];
            roles.forEach(r => {
                const nm = String(r?.name || '').trim();
                const code = String(r?.role || '').trim().toUpperCase();
                const k = normKey(nm || r?.normName || '');
                if (!k || !code) return;
                map.set(k, {
                    name: nm,
                    role: code, // 'HT' | 'PHT' | 'TT' | 'TP'
                    roleLabel: String(r?.roleLabel || code).trim(),
                    groupName: String(r?.groupName || '').trim()
                });
            });
            return map;
        }

        // Quy chuẩn pháp lý hiện hành:
        // - TT 99/2026/TT-BGDĐT (hiệu lực 30/11/2026, thay TT 05/2025): Tiểu học 24, THCS 20, THPT 18; HT 2, PHT 3-4, TPT Đội 6-8; GVCN -4, TT -3, TP -1, CNTT/Thiết bị/Thư viện -3, Tập sự -2; tối đa 2 nhiệm vụ kiêm nhiệm (cộng cả 2).
        // - NĐ 161/2026/NĐ-CP (từ 01/7/2026): Lương cơ sở 2.530.000 đ/tháng.
        // - TT 33/2005/TT-BGD&ĐT: PC chức vụ HT (0.50-0.70), PHT (0.35-0.55), TT (0.20/0.25), TP (0.15).
        function getLegalDefaultQuotaBySchoolType(schoolType) {
            const st = String(schoolType || 'thcs');
            const q = schoolConfig.lawMeta?.quotas || {};
            if (st === 'th_2b' || st === 'th_1b') return Number(q.th) || 24;
            if (st === 'thpt' || st === 'thpt_dtnt') return Number(q.thpt) || 18;
            return Number(q.thcs) || 20;
        }

        function renderLawHintBanner() {
            if (!sharedHintEl) return;
            const lm = schoolConfig.lawMeta || {};
            const lcsVal = Math.max(0, parseFloat(baseSalaryInput?.value) || schoolConfig.baseSalary || 2530000);
            const lcsShort = (lcsVal / 1000000).toFixed(2).replace(/\.00$/, '').replace('.', ',');
            const qLaw = lm.quotaLaw || 'TT 99/2026/TT-BGDĐT';
            const sDec = lm.salaryDecree || 'NĐ 161/2026/NĐ-CP';
            const otLaw = lm.overtimeLaw || 'TT 21/2025/TT-BGDĐT';
            const stLaw = lm.staffingLaw || 'TT 20/2023/TT-BGDĐT';
            let timeStr = '';
            if (lm.fetchedAt && lm.fetchedAt > 0) {
                try {
                    const d = new Date(lm.fetchedAt);
                    const hh = String(d.getHours()).padStart(2, '0');
                    const mm = String(d.getMinutes()).padStart(2, '0');
                    const dd = String(d.getDate()).padStart(2, '0');
                    const mo = String(d.getMonth() + 1).padStart(2, '0');
                    timeStr = ` <span style="color:#0369a1;font-weight:600;">• Đã kiểm tra luật: ${hh}:${mm} ${dd}/${mo}</span>`;
                } catch (_) {}
            }
            sharedHintEl.innerHTML =
                `⚖️ Tự động áp dụng chuẩn <b>${escKhdh(qLaw)}</b>, <b>${escKhdh(sDec)}</b> (LCS ${lcsShort}tr), <b>${escKhdh(otLaw)}</b> (tính đủ PC khu vực, ưu đãi, thu hút) &amp; <b>${escKhdh(stLaw)}</b>.${timeStr}`;
        }

        function syncCommonAllowancesToPersonalSdb(forceSync = false) {
            const kv = Math.max(0, parseFloat(schoolConfig.commonPcKv) || 0);
            const udTotal = Math.max(0, (parseFloat(schoolConfig.commonPcUd) || 0) + (parseFloat(schoolConfig.commonPcTh) || 0));
            let sdbChanged = false;
            if (sdbPcKhuVuc && (forceSync || ((parseFloat(sdbPcKhuVuc.value) || 0) === 0 && kv > 0))) {
                if (parseFloat(sdbPcKhuVuc.value) !== kv) {
                    sdbPcKhuVuc.value = String(kv);
                    sdbChanged = true;
                }
            }
            if (sdbPcUuDai && (forceSync || ((parseFloat(sdbPcUuDai.value) || 0) === 0 && udTotal > 0))) {
                if (parseFloat(sdbPcUuDai.value) !== udTotal) {
                    sdbPcUuDai.value = String(udTotal);
                    sdbChanged = true;
                }
            }
            if (sdbChanged && typeof saveSdbSalaryConfig === 'function') {
                saveSdbSalaryConfig();
            }
        }

        function syncOvertimeLawOnline(force = false, silent = false) {
            if (typeof chrome === 'undefined' || !chrome.runtime?.sendMessage) return;
            if (force && updateLawBtn) {
                updateLawBtn.disabled = true;
                updateLawBtn.textContent = '⏳ Đang kiểm tra luật...';
            }
            chrome.runtime.sendMessage({ action: 'FETCH_OVERTIME_LAW_ONLINE', force, silent }, (res) => {
                if (force && updateLawBtn) {
                    updateLawBtn.disabled = false;
                    updateLawBtn.textContent = '⚖️ Cập nhật luật mới';
                }
                if (chrome.runtime.lastError || !res || !res.ok) {
                    if (force) showToast('⚠️ Không thể kiểm tra luật online lúc này.', true);
                    return;
                }
                const newBase = parseInt(res.baseSalary, 10) || 2530000;
                const newRate = parseInt(res.ratePct, 10) || 150;
                const newCap = parseInt(res.maxCapPeriods, 10) || 200;
                schoolConfig.lawMeta = {
                    salaryDecree: res.salaryDecree || 'NĐ 161/2026/NĐ-CP',
                    overtimeLaw: res.overtimeLaw || 'TT 21/2025/TT-BGDĐT',
                    quotaLaw: res.quotaLaw || 'TT 99/2026/TT-BGDĐT',
                    staffingLaw: res.staffingLaw || 'TT 20/2023/TT-BGDĐT',
                    positionAllowanceLaw: res.positionAllowanceLaw || 'TT 33/2005/TT-BGD&ĐT',
                    maxCapPeriods: newCap,
                    quotas: res.quotas || { th: 24, thcs: 20, thpt: 18 },
                    fetchedAt: res.fetchedAt || Date.now(),
                    source: res.source || ''
                };

                let updatedFields = [];
                const curBase = parseInt(baseSalaryInput?.value || schoolConfig.baseSalary, 10) || 0;
                if (force || curBase === 0 || curBase === 2340000 || newBase > curBase) {
                    if (curBase !== newBase) {
                        schoolConfig.baseSalary = newBase;
                        if (baseSalaryInput) baseSalaryInput.value = String(newBase);
                        updatedFields.push(`LCS ${newBase.toLocaleString('vi-VN')} đ`);
                    }
                    if (sdbLuongCoSo && (parseInt(sdbLuongCoSo.value, 10) || 0) !== newBase) {
                        sdbLuongCoSo.value = String(newBase);
                        if (typeof saveSdbSalaryConfig === 'function') saveSdbSalaryConfig();
                    }
                }
                if (force && ratePctInput && parseInt(ratePctInput.value, 10) !== newRate) {
                    schoolConfig.ratePct = newRate;
                    ratePctInput.value = String(newRate);
                    updatedFields.push(`Tỷ lệ ${newRate}%`);
                }
                window.__dntActiveMaxCapPeriods = newCap;
                const legalQ = getLegalDefaultQuotaBySchoolType(schoolTypeSel?.value || schoolConfig.staffing?.schoolType || 'thcs');
                if (defaultQuotaInput && [17, 18, 19, 20, 23, 24].includes(parseFloat(defaultQuotaInput.value)) && parseFloat(defaultQuotaInput.value) !== legalQ) {
                    defaultQuotaInput.value = String(legalQ);
                    schoolConfig.defaultQuota = legalQ;
                    updatedFields.push(`ĐM ${legalQ}t/tuần`);
                }
                if (sdbDinhMuc && [17, 18, 19, 20, 23, 24].includes(parseFloat(sdbDinhMuc.value)) && parseFloat(sdbDinhMuc.value) !== legalQ) {
                    sdbDinhMuc.value = String(legalQ);
                    if (typeof saveSdbSalaryConfig === 'function') saveSdbSalaryConfig();
                }

                saveSchoolConfig();
                renderLawHintBanner();
                computeSchoolOvertimeStats();
                renderConfigTable();
                renderResultsTable();

                if (force || res.changed || updatedFields.length > 0) {
                    const summaryTxt = updatedFields.length > 0
                        ? `Đã cập nhật: ${updatedFields.join(', ')} (${schoolConfig.lawMeta.salaryDecree} • ${schoolConfig.lawMeta.overtimeLaw})`
                        : `Luật đã ở bản mới nhất: ${schoolConfig.lawMeta.salaryDecree}, ${schoolConfig.lawMeta.overtimeLaw}, ${schoolConfig.lawMeta.quotaLaw}`;
                    showToast(`⚖️ ${summaryTxt}`);
                }
            });
        }

        function getLegalPcCv(roleCode, schoolType, isLargeSchool) {
            const c = String(roleCode || '').toUpperCase();
            const isThpt = schoolType === 'thpt' || schoolType === 'thpt_dtnt';
            if (c === 'HT') return isThpt ? (isLargeSchool ? 0.70 : 0.60) : (isLargeSchool ? 0.60 : 0.50);
            if (c === 'PHT') return isThpt ? (isLargeSchool ? 0.55 : 0.45) : (isLargeSchool ? 0.45 : 0.35);
            if (c === 'TT') return isThpt ? 0.25 : 0.20;
            if (c === 'TP') return 0.15;
            return 0;
        }

        const DUTY_LABELS = {
            BT_CB: 'Bí thư Chi bộ',
            CT_CD: 'Chủ tịch CĐ',
            BT_DOAN: 'Bí thư Đoàn',
            CNTT: 'Phụ trách CNTT',
            THIET_BI: 'Phụ trách Thiết bị',
            THU_VIEN: 'Kiêm Thư viện',
            TU_VAN: 'Tư vấn HS',
            TAP_SU: 'Tập sự'
        };

        function getLegalDutyKn(dutyCode, isLargeSchool) {
            switch (dutyCode) {
                case 'TT': return 3;
                case 'TP': return 1;
                case 'BT_CB': return isLargeSchool ? 4 : 3;
                case 'CT_CD': return 3;
                case 'BT_DOAN': return 3;
                case 'CNTT': return 3;
                case 'THIET_BI': return 3;
                case 'THU_VIEN': return 3;
                case 'TU_VAN': return 2;
                case 'TAP_SU': return 2;
                default: return 0;
            }
        }

        function buildProfileMap() {
            const map = new Map();
            const profiles = Array.isArray(latestLeadershipRoles?.profiles) ? latestLeadershipRoles.profiles : [];
            profiles.forEach(p => {
                const k = normKey(p?.name || p?.normName || '');
                if (k) map.set(k, p);
            });
            return map;
        }

        function buildRoleBadgeHtml(roleCode) {
            if (!roleCode) return '';
            const c = String(roleCode).toUpperCase();
            if (c === 'HT') return ' <span class="school-ot-role-tag is-ht" title="Hiệu trưởng (ĐM 2 tiết/tuần • TT 99/2026)">HT</span>';
            if (c === 'PHT') return ' <span class="school-ot-role-tag is-pht" title="Phó Hiệu trưởng (ĐM 3–4 tiết/tuần • TT 99/2026)">PHT</span>';
            if (c === 'TPT') return ' <span class="school-ot-role-tag is-pht" title="Tổng phụ trách Đội (ĐM 6–8 tiết/tuần • TT 99/2026)">TPT</span>';
            if (c === 'TT') return ' <span class="school-ot-role-tag is-tt" title="Tổ trưởng chuyên môn (giảm 3t • PC 0,20–0,25)">TT</span>';
            if (c === 'TP') return ' <span class="school-ot-role-tag is-tp" title="Phó tổ trưởng chuyên môn (giảm 1t • PC 0,15)">TP</span>';
            return '';
        }

        function fetchSchoolLeadershipRolesFromApi(silent = false) {
            return new Promise((resolve) => {
                if (!hasChromeRuntime) {
                    resolve({ ok: false, error: 'Không kết nối được phiên vnEdu.' });
                    return;
                }
                chrome.runtime.sendMessage({ action: 'FETCH_SCHOOL_LEADERSHIP_ROLES', options: {} }, (resp) => {
                    const data = (resp && resp.result && typeof resp.result === 'object') ? resp.result : resp;
                    if (chrome.runtime.lastError || !data || !data.ok) {
                        if (!silent) {
                            showToast('⚠️ ' + (data?.error || chrome.runtime.lastError?.message || 'Chưa lấy được chức vụ từ API vnEdu.'), true);
                        }
                        resolve({ ok: false, error: data?.error || 'error' });
                        return;
                    }
                    latestLeadershipRoles = data;
                    resolve(data);
                });
            });
        }

        function getPersonalSalaryDefaultsFor(normTeacherKey) {
            const selfName = cachedSdbData?.teacherName || tenGiaoVienInput?.value?.trim() || '';
            if (!selfName || normKey(selfName) !== normTeacherKey || !latestPersonalSalaryCfg) return null;
            const c = latestPersonalSalaryCfg;
            const hang = c.hangGv || 'III';
            const arr = GV_SALARY_SCALES[hang] || GV_SALARY_SCALES.III;
            const bac = parseInt(c.bacLuong || '1', 10) || 1;
            const hsl = arr[Math.min(Math.max(0, bac - 1), arr.length - 1)] || 2.34;
            return {
                hsl,
                pcTn: parseFloat(c.pcThamNien) || 0,
                pcCv: parseFloat(c.pcChucVu) || 0,
                pcKhac: parseFloat(c.pcKhac) || 0
            };
        }

        function buildAutoRoleNote(roleInfo, hrInfo, duties = []) {
            const parts = [];
            if (roleInfo) {
                if (roleInfo.role === 'HT') parts.push('Hiệu trưởng');
                else if (roleInfo.role === 'PHT') parts.push('Phó Hiệu trưởng');
                else if (roleInfo.role === 'TPT') parts.push('Tổng phụ trách Đội');
                else if (roleInfo.role === 'TT') parts.push(roleInfo.groupName ? `Tổ trưởng ${roleInfo.groupName}` : 'Tổ trưởng CM');
                else if (roleInfo.role === 'TP') parts.push(roleInfo.groupName ? `Tổ phó ${roleInfo.groupName}` : 'Tổ phó CM');
            }
            const isBghOrTpt = roleInfo && (roleInfo.role === 'HT' || roleInfo.role === 'PHT' || roleInfo.role === 'TPT');
            if (!isBghOrTpt && Array.isArray(duties)) {
                duties.forEach(d => {
                    const lbl = DUTY_LABELS[d];
                    if (lbl && !parts.includes(lbl)) parts.push(lbl);
                });
            }
            if (hrInfo && !isBghOrTpt) {
                parts.push(`GVCN ${hrInfo.lops.join(', ')}`);
            }
            return parts.join(' • ');
        }

        function syncTeachersRegistry(autoApplyAll = false) {
            const homeroomMap = buildHomeroomMap();
            const leadershipMap = buildLeadershipMap();
            const profileMap = buildProfileMap();
            const discovered = new Map();
            (latestSchoolData?.lessons || []).forEach(ls => {
                const raw = String(ls.giaoVien || '').trim();
                const k = normKey(raw);
                if (k && !discovered.has(k)) discovered.set(k, raw);
            });
            homeroomMap.forEach((v, k) => {
                if (!discovered.has(k)) discovered.set(k, v.rawName);
            });
            leadershipMap.forEach((v, k) => {
                if (!discovered.has(k) && v.name) discovered.set(k, v.name);
            });
            Object.entries(schoolConfig.teachers || {}).forEach(([k, v]) => {
                if (k && !discovered.has(k)) discovered.set(k, v?.name || k);
            });

            let changed = false;
            const schMeta = latestLeadershipRoles?.schoolMeta || null;
            schoolConfig.staffing = schoolConfig.staffing || {};

            if (schMeta?.detectedSchoolType && (autoApplyAll || !schoolConfig.staffing.manualSchoolType)) {
                if (schoolConfig.staffing.schoolType !== schMeta.detectedSchoolType) {
                    schoolConfig.staffing.schoolType = schMeta.detectedSchoolType;
                    if (schoolTypeSel) schoolTypeSel.value = schMeta.detectedSchoolType;
                    changed = true;
                }
            }
            const rawSchoolTitle = normKey(schMeta?.schoolName || latestClassesInfo?.schoolName || '');
            const isMountainOrDtbt = (schoolConfig.staffing.schoolType === 'thcs_dtbt' || schoolConfig.staffing.schoolType === 'thpt_dtnt' || /ptdtbt|ptdtnt|ban tru|noi tru|son la|muong|dien bien|lai chau|ha giang|lao cai|cao bang|bac kan|yen bai/.test(rawSchoolTitle));
            if (isMountainOrDtbt && (autoApplyAll || !schoolConfig.staffing.manualRegion)) {
                if (schoolConfig.staffing.region !== '1') {
                    schoolConfig.staffing.region = '1';
                    if (regionSel) regionSel.value = '1';
                    changed = true;
                }
            }
            const classesArr = latestClassesInfo?.classes || [];
            let autoStudents = schMeta?.totalStudents || 0;
            if (!autoStudents && classesArr.length > 0) {
                classesArr.forEach(c => {
                    const ss = parseInt(String(c.siSo ?? c.soHocSinh ?? c.si_so ?? '').replace(/\D/g, ''), 10);
                    if (ss > 0 && ss < 200) autoStudents += ss;
                });
            }
            if (autoStudents > 0 && (autoApplyAll || !schoolConfig.staffing.studentCount)) {
                schoolConfig.staffing.studentCount = autoStudents;
                if (studentCountInput) studentCountInput.value = String(autoStudents);
                changed = true;
            }
            const autoClasses = classesArr.length || schMeta?.classCount || 0;
            if (autoClasses > 0 && (autoApplyAll || !schoolConfig.staffing.manualClasses)) {
                schoolConfig.staffing.classCount = autoClasses;
                if (classCountInput) classCountInput.value = String(autoClasses);
                changed = true;
            }

            const activeSchoolType = schoolTypeSel?.value || schoolConfig.staffing.schoolType || 'thcs';
            const legalDefQuota = getLegalDefaultQuotaBySchoolType(activeSchoolType);
            if (autoApplyAll) {
                if (schoolConfig.defaultQuota !== legalDefQuota) {
                    schoolConfig.defaultQuota = legalDefQuota;
                    if (defaultQuotaInput) defaultQuotaInput.value = String(legalDefQuota);
                    changed = true;
                }
                if (!schoolConfig.baseSalary || schoolConfig.baseSalary === 2340000) {
                    schoolConfig.baseSalary = 2530000;
                    if (baseSalaryInput) baseSalaryInput.value = '2530000';
                    changed = true;
                }
                if (!schoolConfig.ratePct) {
                    schoolConfig.ratePct = 150;
                    if (ratePctInput) ratePctInput.value = '150';
                    changed = true;
                }
            }
            const cAllow = latestLeadershipRoles?.commonAllowances || null;
            if (cAllow && typeof cAllow === 'object') {
                if (Number(cAllow.pcUd) > 0 && (autoApplyAll || !Number(schoolConfig.commonPcUd))) {
                    schoolConfig.commonPcUd = Number(cAllow.pcUd);
                    if (commonPcUdInput) commonPcUdInput.value = String(cAllow.pcUd);
                    changed = true;
                }
                if (Number(cAllow.pcKv) > 0 && (autoApplyAll || !Number(schoolConfig.commonPcKv))) {
                    schoolConfig.commonPcKv = Number(cAllow.pcKv);
                    if (commonPcKvInput) commonPcKvInput.value = String(cAllow.pcKv);
                    changed = true;
                }
                if (Number(cAllow.pcTh) > 0 && (autoApplyAll || !Number(schoolConfig.commonPcTh))) {
                    schoolConfig.commonPcTh = Number(cAllow.pcTh);
                    if (commonPcThInput) commonPcThInput.value = String(cAllow.pcTh);
                    changed = true;
                }
            }

            const defQuota = Math.max(1, parseFloat(schoolConfig.defaultQuota) || legalDefQuota);
            const numClasses = Math.max(1, parseInt(classCountInput?.value, 10) || autoClasses || 12);
            const region = String(regionSel?.value || schoolConfig.staffing.region || '1');
            const isLargeSchool = (region === '1') ? (numClasses >= 19) : (numClasses >= 28);

            let cbqlDetected = 0;
            let pcCvFilledCount = 0;
            let profileFilledCount = 0;
            let extraDutyCount = 0;

            discovered.forEach((dispName, k) => {
                const hr = homeroomMap.get(k);
                const roleInfo = leadershipMap.get(k);
                const prof = profileMap.get(k) || null;
                if (roleInfo && (roleInfo.role === 'HT' || roleInfo.role === 'PHT')) cbqlDetected++;
                const cur = schoolConfig.teachers[k];
                const selfDef = getPersonalSalaryDefaultsFor(k);
                const duties = Array.isArray(prof?.duties) ? prof.duties : [];
                const autoNote = buildAutoRoleNote(roleInfo, hr, duties);

                const isBgh = roleInfo && (roleInfo.role === 'HT' || roleInfo.role === 'PHT');
                const isTpt = roleInfo && roleInfo.role === 'TPT';
                const roleQuota = roleInfo?.role === 'HT'
                    ? 2
                    : (roleInfo?.role === 'PHT'
                        ? 4
                        : (isTpt ? (numClasses >= 28 ? 6 : 8) : null));

                let calcKn = 0;
                if (!isBgh && !isTpt) {
                    const knItems = [];
                    if (roleInfo?.role === 'TT') knItems.push(3);
                    else if (roleInfo?.role === 'TP') knItems.push(1);
                    duties.forEach(d => {
                        const v = getLegalDutyKn(d, isLargeSchool);
                        if (v > 0) knItems.push(v);
                    });
                    if (duties.length > 0) extraDutyCount++;
                    knItems.sort((a, b) => b - a);
                    const maxKnSlots = hr ? 1 : 2;
                    calcKn = knItems.slice(0, maxKnSlots).reduce((s, x) => s + x, 0);
                }

                const legalPcCv = roleInfo ? getLegalPcCv(roleInfo.role, activeSchoolType, isLargeSchool) : 0;
                const autoPcCv = (prof?.pcCv !== undefined && prof.pcCv > 0) ? prof.pcCv : legalPcCv;
                if (autoPcCv > 0) pcCvFilledCount++;
                if (prof && (prof.hsl || prof.pcTn || prof.pcVk || prof.pcKhac)) profileFilledCount++;

                const initHsl = prof?.hsl || selfDef?.hsl || 2.34;
                const initPcTn = prof?.pcTn ?? selfDef?.pcTn ?? 0;
                const initPcVk = prof?.pcVk ?? 0;
                const initPcCv = autoPcCv || selfDef?.pcCv || 0;
                const initPcKhac = prof?.pcKhac ?? selfDef?.pcKhac ?? 0;

                if (!cur) {
                    schoolConfig.teachers[k] = {
                        name: dispName,
                        quota: roleQuota !== null ? roleQuota : defQuota,
                        manualQuota: roleQuota !== null,
                        cn: (!isBgh && !isTpt && hr) ? 4 : 0,
                        kn: calcKn,
                        hsl: initHsl,
                        pcTn: initPcTn,
                        pcVk: initPcVk,
                        pcCv: initPcCv,
                        pcKhac: initPcKhac,
                        roleCode: roleInfo ? roleInfo.role : '',
                        note: autoNote,
                        manualCn: false,
                        manualKn: false
                    };
                    changed = true;
                } else {
                    if (!cur.name && dispName) { cur.name = dispName; changed = true; }
                    if (cur.hsl === undefined || !cur.hsl || (prof?.hsl > 0 && (cur.hsl === 2.34 || autoApplyAll))) {
                        if (cur.hsl !== initHsl) { cur.hsl = initHsl; changed = true; }
                    }
                    if (cur.pcTn === undefined || (prof?.pcTn > 0 && (!cur.pcTn || autoApplyAll))) {
                        if (cur.pcTn !== initPcTn) { cur.pcTn = initPcTn; changed = true; }
                    }
                    if (cur.pcVk === undefined || (prof?.pcVk > 0 && (!cur.pcVk || autoApplyAll))) {
                        if (cur.pcVk !== initPcVk) { cur.pcVk = initPcVk; changed = true; }
                    }
                    if (cur.pcKhac === undefined || (prof?.pcKhac > 0 && (!cur.pcKhac || autoApplyAll))) {
                        if (cur.pcKhac !== initPcKhac) { cur.pcKhac = initPcKhac; changed = true; }
                    }
                    if (autoPcCv > 0 && (autoApplyAll || !cur.pcCv)) {
                        if (cur.pcCv !== autoPcCv) { cur.pcCv = autoPcCv; changed = true; }
                    } else if (cur.pcCv === undefined) {
                        cur.pcCv = initPcCv; changed = true;
                    }
                    if (roleInfo && cur.roleCode !== roleInfo.role) {
                        cur.roleCode = roleInfo.role;
                        changed = true;
                    }

                    if (isBgh || isTpt) {
                        if (autoApplyAll || !cur.manualQuota || cur.quota === defQuota || cur.quota === 19) {
                            cur.quota = roleQuota;
                            cur.manualQuota = true;
                            cur.cn = 0;
                            cur.kn = 0;
                            changed = true;
                        }
                        if (autoApplyAll || !cur.note) {
                            cur.note = autoNote;
                            changed = true;
                        }
                    } else {
                        if (autoApplyAll && (!cur.manualQuota || cur.quota === 19 || cur.quota === 23 || cur.quota === 17)) {
                            if (cur.quota !== defQuota) {
                                cur.quota = defQuota;
                                cur.manualQuota = false;
                                changed = true;
                            }
                        }
                        if (calcKn > 0) {
                            if (autoApplyAll || (!cur.manualKn && (cur.kn === 0 || cur.kn === undefined))) {
                                cur.kn = calcKn;
                                cur.manualKn = false;
                                changed = true;
                            }
                        }
                        if (hr) {
                            if (autoApplyAll) {
                                cur.cn = 4;
                                cur.manualCn = false;
                                changed = true;
                            } else if (!cur.manualCn && (cur.cn === 0 || cur.cn === undefined)) {
                                cur.cn = 4;
                                changed = true;
                            }
                        }
                        if (autoNote && (autoApplyAll || !cur.note || (roleInfo && !cur.note.toLowerCase().includes('tổ')))) {
                            cur.note = autoNote;
                            changed = true;
                        }
                    }
                }
            });

            if (cbqlDetected > 0 && (autoApplyAll || !schoolConfig.staffing?.manualManagers)) {
                schoolConfig.staffing.actualManagers = cbqlDetected;
                if (actualManagersInput) actualManagersInput.value = String(cbqlDetected);
                changed = true;
            }
            const gvCountWithoutBgh = Math.max(0, discovered.size - cbqlDetected);
            if (gvCountWithoutBgh > 0 && (autoApplyAll || !schoolConfig.staffing?.manualTeachers)) {
                schoolConfig.staffing.actualTeachers = gvCountWithoutBgh;
                if (actualTeachersInput) actualTeachersInput.value = String(gvCountWithoutBgh);
                changed = true;
            }

            if (changed) saveSchoolConfig();
            return {
                discovered, homeroomMap, leadershipMap, profileMap,
                meta: { defQuota, pcCvFilledCount, profileFilledCount, extraDutyCount, autoClasses, autoStudents, cbqlDetected }
            };
        }

        function computeSchoolOvertimeStats() {
            const rawLessons = Array.isArray(latestSchoolData?.lessons) ? latestSchoolData.lessons : [];
            const { discovered, homeroomMap, leadershipMap, profileMap } = syncTeachersRegistry(false);

            const isRange = rangeModeSel?.value === 'range';
            let rTu = parseInt(tuTuanInput?.value, 10) || 1;
            let rDen = parseInt(denTuanInput?.value, 10) || rTu;
            if (rDen < rTu) { const tmp = rTu; rTu = rDen; rDen = tmp; }

            const scopedLessons = isRange
                ? rawLessons.filter(ls => {
                    const wn = parseInt(String(ls.weekKey || ls.weekLabel || '').replace(/\D/g, ''), 10) || 0;
                    return wn >= rTu && wn <= rDen;
                })
                : rawLessons;

            const weekSet = new Set();
            const byTeacher = new Map();
            scopedLessons.forEach(ls => {
                const wn = parseInt(String(ls.weekKey || ls.weekLabel || '').replace(/\D/g, ''), 10);
                if (wn >= 1 && wn <= 45) weekSet.add(wn);
                const k = normKey(ls.giaoVien || '');
                if (!k) return;
                if (!byTeacher.has(k)) byTeacher.set(k, []);
                byTeacher.get(k).push(ls);
            });
            if (isRange) {
                for (let w = rTu; w <= rDen; w++) weekSet.add(w);
            }

            const weekNums = Array.from(weekSet).sort((a, b) => a - b);
            latestWeekNums = weekNums;
            const autoWeeks = weekNums.length > 0 ? weekNums.length : 1;
            if (weeksCountInput && (!schoolConfig.weeksCountManual || schoolConfig.weeksCountManual <= 0) && weekNums.length > 0) {
                weeksCountInput.value = String(weekNums.length);
            }
            const soTuan = Math.max(1, parseInt(weeksCountInput?.value, 10) || autoWeeks);

            const assumeFull = assumeFullWeekChk?.checked === true;
            const curWeek = detectCurrentSchoolWeek(latestSchoolWeeks, weekNums);
            let totalProjectedAdded = 0;

            const defQuota = Math.max(1, parseFloat(defaultQuotaInput?.value) || schoolConfig.defaultQuota || 20);
            const baseSalary = Math.max(0, parseFloat(baseSalaryInput?.value) || schoolConfig.baseSalary || 2530000);
            const ratePct = Math.max(1, parseFloat(ratePctInput?.value) || schoolConfig.ratePct || 150);
            const commonPcKv = Math.max(0, parseFloat(commonPcKvInput?.value ?? schoolConfig.commonPcKv) || 0);
            const commonPcUd = Math.max(0, parseFloat(commonPcUdInput?.value ?? schoolConfig.commonPcUd) || 0);
            const commonPcTh = Math.max(0, parseFloat(commonPcThInput?.value ?? schoolConfig.commonPcTh) || 0);
            const maxCapPeriods = Math.max(1, parseInt(schoolConfig.lawMeta?.maxCapPeriods, 10) || 200);
            const cap200 = cap200Chk ? cap200Chk.checked : (schoolConfig.cap200 !== false);

            const stats = [];

            discovered.forEach((dispName, k) => {
                const cfg = schoolConfig.teachers[k] || { name: dispName, quota: defQuota, cn: 0, kn: 0, hsl: 2.34, pcTn: 0, pcVk: 0, pcCv: 0, pcKhac: 0, note: '' };
                const baseLessons = byTeacher.get(k) || [];
                let tLessons = baseLessons;
                let projectedAdded = 0;
                if (assumeFull && baseLessons.length > 0 && curWeek >= 2) {
                    const pRes = projectFullCurrentWeekLessons(baseLessons, curWeek, isRange ? rTu : 0, isRange ? rDen : 0);
                    tLessons = pRes.lessons;
                    projectedAdded = pRes.addedCount;
                    totalProjectedAdded += projectedAdded;
                }

                const hr = homeroomMap.get(k);
                const quotaPerWeek = Math.max(0, Number(cfg.quota ?? defQuota));
                const cnPerWeek = Math.max(0, Number(cfg.cn) || 0);
                const knPerWeek = Math.max(0, Number(cfg.kn) || 0);
                const hsl = Math.max(0, Number(cfg.hsl ?? 2.34));
                const pcTn = Math.max(0, Number(cfg.pcTn) || 0);
                const pcVk = Math.max(0, Number(cfg.pcVk) || 0);
                const pcCv = Math.max(0, Number(cfg.pcCv) || 0);
                const pcKhac = Math.max(0, Number(cfg.pcKhac) || 0);

                const taught = tLessons.length;
                const cnTotal = cnPerWeek * soTuan;
                const knTotal = knPerWeek * soTuan;
                const extraTotal = cnTotal + knTotal;
                const totalWithExtra = taught + extraTotal;
                const totalQuota = quotaPerWeek * soTuan;
                const overtime = totalWithExtra - totalQuota;
                const rawPositiveOt = Math.max(0, overtime);
                const payableOt = cap200 ? Math.min(rawPositiveOt, maxCapPeriods) : rawPositiveOt;

                // Điều 5 TT 21/2025/TT-BGDĐT: tính Tổng tiền lương 12 tháng trong năm học (T9 -> T8) theo từng tháng
                // Có xét mốc nâng bậc lương (kể cả nâng trước hạn / chậm lương), tăng % thâm niên & đổi lương cơ sở giữa năm
                const baseQuotaForUnit = (quotaPerWeek > 0 && quotaPerWeek < defQuota) ? defQuota : (quotaPerWeek || defQuota);
                const baseHsForPct = hsl + pcCv + hsl * (pcVk / 100);
                const tongHeSoThang = baseHsForPct * (1 + (pcTn + commonPcUd + commonPcTh) / 100) + commonPcKv + pcKhac;

                const profFor12m = profileMap?.get(k) || null;
                const ovMap = window.__dntSalaryOverrides || {};
                const ov = (profFor12m?.gvId && ovMap[profFor12m.gvId]) || ovMap[k] || null;
                const compute12mSalary = () => {
                    const parseDt = (raw) => {
                        const s = String(raw || '').trim();
                        if (!s) return null;
                        let m = s.match(/^(\d{4})-(\d{1,2})-(\d{1,2})/);
                        if (m) return new Date(+m[1], +m[2] - 1, +m[3]);
                        m = s.match(/^(\d{1,2})[\/\-](\d{1,2})[\/\-](\d{4})/);
                        if (m) return new Date(+m[3], +m[2] - 1, +m[1]);
                        return null;
                    };
                    const addM = (dt, mons) => new Date(dt.getFullYear(), dt.getMonth() + mons, Math.min(dt.getDate(), 28));
                    const nowD = new Date();
                    const syStartYear = (nowD.getMonth() + 1 >= 9) ? nowD.getFullYear() : (nowD.getFullYear() - 1);
                    const hangLow = String(profFor12m?.hangTen || '').toLowerCase();
                    const ngachUp = String(profFor12m?.ngachCode || '').toUpperCase();
                    const isH3 = hangLow.includes('iii') || ngachUp.endsWith('.12') || ngachUp.endsWith('.32') || ngachUp.endsWith('.29');
                    const maxBac = isH3 ? 9 : 8;
                    const stepDelta = isH3 ? 0.33 : 0.34;
                    const cycleM = (ngachUp.startsWith('01.004') || ngachUp.startsWith('01.005')) ? 24 : 36;
                    const curBac = Number(profFor12m?.bac) || 0;
                    const isMaxBac = curBac >= maxBac && curBac > 0;
                    const ngayHuong = parseDt(profFor12m?.ngayHuongNgach);
                    const shiftMonths = Number(ov?.raiseShiftMonths) || 0; // âm = nâng trước hạn, dương = chậm lương
                    let nextRaiseDt = parseDt(ov?.customRaiseDate) || parseDt(profFor12m?.mocTinhLuongSau);
                    if (!nextRaiseDt && ngayHuong) {
                        nextRaiseDt = addM(ngayHuong, (isMaxBac && pcVk >= 5 ? 12 : cycleM) + shiftMonths);
                    } else if (nextRaiseDt && !ov?.customRaiseDate && shiftMonths !== 0) {
                        nextRaiseDt = addM(nextRaiseDt, shiftMonths);
                    }
                    const nextHslOverride = Number(ov?.customNextHsl) > 1 ? Number(ov.customNextHsl) : null;
                    const senStart = parseDt(ov?.customSeniorityStartDate)
                        || parseDt(profFor12m?.ngayVaoNganh)
                        || parseDt(profFor12m?.ngayHuongTtn)
                        || parseDt(profFor12m?.ngayTuyenDung)
                        || parseDt(profFor12m?.ngayBhxh);
                    const senPauseM = Number(ov?.seniorityPauseMonths) || 0;
                    const effSenStart = senStart ? addM(senStart, senPauseM) : null;

                    if (!ngayHuong && !nextRaiseDt && !effSenStart) {
                        return tongHeSoThang * baseSalary * 12;
                    }
                    let sum12 = 0;
                    for (let idx = 0; idx < 12; idx++) {
                        const mDate = new Date(syStartYear, 8 + idx, 15); // T9 -> T8
                        let mHsl = hsl;
                        let mVk = pcVk;
                        // Nếu vừa nâng bậc trong năm học này -> các tháng trước ngày hưởng dùng HSL bậc trước
                        if (ngayHuong && mDate < new Date(ngayHuong.getFullYear(), ngayHuong.getMonth(), 1)) {
                            if (mVk > 5) mVk = Math.max(0, mVk - 1);
                            else if (mVk === 5) mVk = 0;
                            else if (mHsl > 2.34) mHsl = Math.max(1.86, Number((mHsl - stepDelta).toFixed(2)));
                        } else if (nextRaiseDt && mDate >= new Date(nextRaiseDt.getFullYear(), nextRaiseDt.getMonth(), 1)) {
                            if (nextHslOverride) {
                                mHsl = nextHslOverride;
                            } else if (isMaxBac) {
                                mVk = mVk >= 5 ? (mVk + 1) : 5;
                            } else {
                                mHsl = Number((mHsl + stepDelta).toFixed(2));
                            }
                        }
                        let mTn = pcTn;
                        if (effSenStart) {
                            let yrs = mDate.getFullYear() - effSenStart.getFullYear();
                            if (mDate.getMonth() < effSenStart.getMonth()) yrs--;
                            const legalM = yrs >= 5 ? Math.min(45, yrs) : 0;
                            // Điều chỉnh tương đối theo tháng tăng thâm niên trong năm học
                            let yrsNow = nowD.getFullYear() - effSenStart.getFullYear();
                            if (nowD.getMonth() < effSenStart.getMonth()) yrsNow--;
                            const legalNow = yrsNow >= 5 ? Math.min(45, yrsNow) : 0;
                            const diff = legalM - legalNow;
                            if (diff !== 0) mTn = Math.max(0, Math.min(45, pcTn + diff));
                        }
                        const mBase = mHsl + pcCv + mHsl * (mVk / 100);
                        const mTotalHs = mBase * (1 + (mTn + commonPcUd + commonPcTh) / 100) + commonPcKv + pcKhac;
                        sum12 += mTotalHs * baseSalary;
                    }
                    return sum12;
                };
                let tongLuong12Thang = tongHeSoThang * baseSalary * 12;
                try {
                    const v12 = compute12mSalary();
                    if (Number.isFinite(v12) && v12 > 0) tongLuong12Thang = v12;
                } catch (_) {}
                const tien1TietChuan = baseQuotaForUnit > 0 ? (tongLuong12Thang / (baseQuotaForUnit * 52)) : 0;
                const tien1TietThem = tien1TietChuan * (ratePct / 100);
                const totalMoney = payableOt * tien1TietThem;

                const roleInfo = leadershipMap?.get(k);
                stats.push({
                    key: k,
                    name: cfg.name || dispName,
                    roleCode: roleInfo ? roleInfo.role : (cfg.roleCode || ''),
                    homeroomLop: hr ? hr.lops.join(', ') : '',
                    note: cfg.note || (hr ? `GVCN ${hr.lops.join(', ')}` : ''),
                    quotaPerWeek,
                    cnPerWeek,
                    knPerWeek,
                    cnTotal,
                    knTotal,
                    soTuan,
                    taught,
                    projectedAdded,
                    extraTotal,
                    totalWithExtra,
                    totalQuota,
                    overtime,
                    payableOt,
                    hsl,
                    pcTn,
                    pcVk,
                    pcCv,
                    pcKhac,
                    tongHeSoThang,
                    tien1TietChuan,
                    tien1TietThem,
                    totalMoney,
                    lessons: tLessons
                });
            });

            latestProjectedInfo = { addedCount: totalProjectedAdded, currentWeek: curWeek };
            latestComputedStats = stats;
            renderStaffingCalculation();
            return { stats, weekNums };
        }

        function renderStaffingCalculation() {
            if (!staffingResultEl) return;
            const stf = schoolConfig.staffing || {};
            const schoolType = schoolTypeSel?.value || stf.schoolType || 'thcs';
            const region = String(regionSel?.value || stf.region || '1');
            const autoClasses = latestClassesInfo?.classes?.length || 0;
            if (classCountInput && !stf.manualClasses && autoClasses > 0) {
                classCountInput.value = String(autoClasses);
                stf.classCount = autoClasses;
            }
            const autoTeachers = latestComputedStats.length || 0;
            if (actualTeachersInput && !stf.manualTeachers && autoTeachers > 0) {
                actualTeachersInput.value = String(autoTeachers);
                stf.actualTeachers = autoTeachers;
            }

            const numClasses = Math.max(1, parseInt(classCountInput?.value, 10) || autoClasses || 1);
            const numStudents = Math.max(0, parseInt(studentCountInput?.value, 10) || 0);
            const actualTeachers = Math.max(0, parseInt(actualTeachersInput?.value, 10) || 0);
            const actualManagers = Math.max(0, parseInt(actualManagersInput?.value, 10) || 0);

            // Định mức theo Thông tư 20/2023/TT-BGDĐT
            const TYPE_META = {
                thcs:      { label: 'Trường THCS', ratio: 1.90, tpt: 1, level: 'thcs' },
                thcs_dtbt: { label: 'PTDTBT / PTDTNT THCS', ratio: 2.20, tpt: 1, level: 'thcs' },
                th_2b:     { label: 'Tiểu học (2 buổi/ngày)', ratio: 1.50, tpt: 1, level: 'th' },
                th_1b:     { label: 'Tiểu học (1 buổi/ngày)', ratio: 1.20, tpt: 1, level: 'th' },
                thpt:      { label: 'Trường THPT', ratio: 2.25, tpt: 0, level: 'thpt' },
                thpt_dtnt: { label: 'PTDTNT THPT', ratio: 2.40, tpt: 0, level: 'thpt' }
            };
            const meta = TYPE_META[schoolType] || TYPE_META.thcs;

            // Bình quân HS/lớp & số HS dư để cộng thêm 1 GV (Điều 3, 7, 12, 17 TT 20/2023)
            const stdPerClass = meta.level === 'th'
                ? (region === '1' ? 25 : (region === '2' ? 30 : 35))
                : (region === '1' ? 35 : (region === '2' ? 40 : 45));
            const surplusStep = meta.level === 'th'
                ? (region === '1' ? 12 : (region === '2' ? 15 : 17))
                : (region === '1' ? 17 : (region === '2' ? 20 : 22));

            let extraGvFromStudents = 0;
            let surplusStudents = 0;
            if (numStudents > numClasses * stdPerClass) {
                surplusStudents = numStudents - numClasses * stdPerClass;
                extraGvFromStudents = Math.floor(surplusStudents / surplusStep);
            }

            const rawGvQuota = numClasses * meta.ratio + extraGvFromStudents;
            const gvQuotaRounded = Math.round(rawGvQuota * 100) / 100;
            const totalGvQuotaMax = Math.floor(rawGvQuota + 0.0001) + meta.tpt; // GV giảng dạy tối đa + TPT Đội

            // CBQL theo Điều 11 TT 20/2023 & NĐ 120/2020/NĐ-CP: 1 HT + PHT (tối đa 2 PHT khi trường đạt quy mô lớn >= 19 lớp Vùng 1-2 / >= 28 lớp Vùng 3)
            const largeThreshold = (region === '3') ? 28 : 19;
            const isLargeSchool = numClasses >= largeThreshold;
            const maxPht = (isLargeSchool || schoolType === 'thcs_dtbt' || schoolType === 'thpt_dtnt') ? 2 : 1;
            const maxManagers = 1 + maxPht;

            // Nhân viên chuyên môn & dùng chung (Điều 12 & 13 TT 20/2023)
            const libAdminStaff = isLargeSchool ? 2 : 1;
            const officeStaff = (schoolType === 'thpt_dtnt') ? 3 : 2;
            const specialistStaff = meta.level === 'th' ? 2 : 3; // Thiết bị (THCS/THPT) + Giáo vụ + Tư vấn HS
            const totalStaffQuota = libAdminStaff + officeStaff + specialistStaff;
            const totalSchoolQuota = maxManagers + totalGvQuotaMax + totalStaffQuota;

            const gvDiff = actualTeachers - totalGvQuotaMax;
            const gvStatusHtml = gvDiff < 0
                ? `<b style="color:#dc2626;">Thiếu ${Math.abs(gvDiff)} GV</b>`
                : (gvDiff > 0 ? `<b style="color:#d97706;">Dư ${gvDiff} GV</b>` : `<b style="color:#059669;">Đủ định mức</b>`);

            // Kiểm tra trần tổng tiết dạy thêm toàn trường theo Điều 3.4 & Điều 4.1 TT 21/2025/TT-BGDĐT
            let sumPosOt = 0, sumNetAll = 0, sumNetQuota = 0;
            latestComputedStats.forEach(s => {
                if (s.overtime > 0) sumPosOt += s.overtime;
                sumNetAll += s.totalWithExtra;
                sumNetQuota += s.totalQuota;
            });
            const schoolMaxOtCeiling = Math.max(0, sumNetAll - sumNetQuota);
            const otCeilingNote = (latestComputedStats.length > 0 && sumPosOt > schoolMaxOtCeiling)
                ? `<div style="margin-top:6px;padding:6px 8px;border-radius:8px;background:rgba(245,158,11,0.14);color:#b45309;font-size:11.5px;">⚠️ <b>Lưu ý Điều 3.4 TT 21/2025:</b> Tổng tiết thừa cộng dồn các GV (${fmtNum(sumPosOt)} tiết) đang cao hơn chênh lệch thực dạy toàn trường (${fmtNum(schoolMaxOtCeiling)} tiết) do có GV chưa dạy đủ định mức. Nếu thiếu GV cục bộ theo môn, Hiệu trưởng cần báo cáo cơ quan quản lý.</div>`
                : '';

            if (staffingBadge) {
                staffingBadge.textContent = `${numClasses} lớp • ĐM ${totalGvQuotaMax} GV (${gvDiff < 0 ? 'Thiếu ' + Math.abs(gvDiff) : (gvDiff > 0 ? 'Dư ' + gvDiff : 'Đủ')})`;
            }

            latestStaffingSummaryLine = `Biên chế theo TT 20/2023/TT-BGDĐT (${meta.label}, Vùng ${region}, ${numClasses} lớp): Định mức GV tối đa = ${gvQuotaRounded} GV${meta.tpt ? ' + 1 TPT Đội' : ''} = ${totalGvQuotaMax} GV (Hiện có: ${actualTeachers} GV → ${gvDiff < 0 ? 'Thiếu ' + Math.abs(gvDiff) + ' GV' : (gvDiff > 0 ? 'Dư ' + gvDiff + ' GV' : 'Đủ')}) | CBQL: tối đa ${maxManagers} (1 HT + ${maxPht} PHT, hiện có ${actualManagers}) | Nhân viên: ~${totalStaffQuota} | Tổng biên chế tối đa: ${totalSchoolQuota} người.`;

            staffingResultEl.innerHTML = `
                <div class="school-ot-staffing-row">
                    <span>Định mức GV giảng dạy (${numClasses} lớp × ${meta.ratio}${extraGvFromStudents > 0 ? ` + ${extraGvFromStudents} GV HS dư` : ''})</span>
                    <b>${gvQuotaRounded} GV${meta.tpt ? ' + 1 TPT Đội' : ''} = ${totalGvQuotaMax} GV</b>
                </div>
                <div class="school-ot-staffing-row">
                    <span>So sánh biên chế GV hiện có (${actualTeachers} GV)</span>
                    <span>${gvStatusHtml}</span>
                </div>
                <div class="school-ot-staffing-row">
                    <span>Ban Giám hiệu (TT 20/2023 &amp; NĐ 120/2020)</span>
                    <b>Tối đa ${maxManagers} (1 HT + ${maxPht} PHT) • Hiện có: ${actualManagers}</b>
                </div>
                <div class="school-ot-staffing-row">
                    <span>Nhân viên chuyên môn &amp; dùng chung (ước tối đa)</span>
                    <b>${totalStaffQuota} người</b>
                </div>
                <div class="school-ot-staffing-row">
                    <span>Tổng biên chế toàn trường tối đa</span>
                    <b style="color:#0369a1;">${totalSchoolQuota} người</b>
                </div>
                <div class="school-ot-staffing-row">
                    <span>Trần tổng tiết thừa toàn trường (Điều 4.1 TT 21/2025)</span>
                    <b>${fmtNum(schoolMaxOtCeiling)} tiết</b>
                </div>
                ${otCeilingNote}
            `;
        }

        function renderConfigTable() {
            if (!configTbody) return;
            const q = normKey(configSearchInput?.value || '');
            const list = latestComputedStats
                .slice()
                .sort((a, b) => compareVietnameseTeacherName(a.name, b.name))
                .filter(item => !q || normKey(item.name).includes(q) || normKey(item.note).includes(q));

            if (teacherCountBadge) teacherCountBadge.textContent = String(latestComputedStats.length);

            if (list.length === 0) {
                configTbody.innerHTML = '<tr><td colspan="11" class="dnt-empty-state">Chưa có danh sách giáo viên — bấm <b>🔄 Tải toàn trường</b>.</td></tr>';
                return;
            }

            configTbody.innerHTML = list.map((item, idx) => {
                const roleTag = buildRoleBadgeHtml(item.roleCode);
                const hrTag = item.homeroomLop ? ` <span class="school-ot-hr-tag">CN ${escKhdh(item.homeroomLop)}</span>` : '';
                return `
                    <tr data-gv-key="${escKhdh(item.key)}">
                        <td style="text-align:center;">${idx + 1}</td>
                        <td class="school-ot-gv-cell" style="text-align:left;"><b>${escKhdh(item.name)}</b>${roleTag}${hrTag}</td>
                        <td><input type="number" class="school-ot-inp" data-field="quota" step="0.5" min="0" max="40" value="${item.quotaPerWeek}"></td>
                        <td><input type="number" class="school-ot-inp" data-field="cn" step="0.5" min="0" max="20" value="${item.cnPerWeek}"></td>
                        <td><input type="number" class="school-ot-inp" data-field="kn" step="0.5" min="0" max="20" value="${item.knPerWeek}"></td>
                        <td><input type="number" class="school-ot-inp" data-field="hsl" step="0.01" min="0" max="12" value="${Number(item.hsl || 0).toFixed(2)}"></td>
                        <td><input type="number" class="school-ot-inp" data-field="pcTn" step="1" min="0" max="100" value="${item.pcTn}"></td>
                        <td><input type="number" class="school-ot-inp" data-field="pcVk" step="1" min="0" max="100" value="${item.pcVk}"></td>
                        <td><input type="number" class="school-ot-inp" data-field="pcCv" step="0.05" min="0" max="3" value="${item.pcCv}"></td>
                        <td><input type="number" class="school-ot-inp" data-field="pcKhac" step="0.05" min="0" max="5" value="${item.pcKhac}"></td>
                        <td><input type="text" class="school-ot-note-inp" data-field="note" placeholder="Chức vụ..." value="${escKhdh(item.note || '')}"></td>
                    </tr>
                `;
            }).join('');
        }

        function renderResultsTable() {
            if (!resultTbody) return;
            const q = normKey(resultSearchInput?.value || '');
            const filterMode = resultFilterSel?.value || 'all';
            const sortMode = resultSortSel?.value || 'name_asc';

            let totalSdbOnly = 0;
            let totalExtraOnly = 0;
            let totalTaught = 0;
            let totalOver = 0;
            let totalPayableOver = 0;
            let totalShort = 0;
            let overCount = 0;
            let shortCount = 0;
            let totalMoneyAll = 0;
            latestComputedStats.forEach(s => {
                totalSdbOnly += s.taught;
                totalExtraOnly += s.extraTotal;
                totalTaught += s.totalWithExtra;
                if (s.overtime > 0) {
                    totalOver += s.overtime;
                    totalPayableOver += (s.payableOt ?? s.overtime);
                    overCount++;
                } else if (s.overtime < 0) {
                    totalShort += Math.abs(s.overtime);
                    shortCount++;
                }
                totalMoneyAll += Math.round(s.totalMoney || 0);
            });

            const soTuanNow = latestComputedStats[0]?.soTuan || (parseInt(weeksCountInput?.value, 10) || 1);
            if (resultScopeEl) {
                resultScopeEl.textContent = `${soTuanNow} tuần • ĐM chuẩn ${fmtNum(parseFloat(schoolConfig.defaultQuota) || 20)} tiết/tuần`;
            }
            if (kpiTeachers) kpiTeachers.textContent = `${latestComputedStats.length} GV`;
            if (kpiTeachersSub) kpiTeachersSub.textContent = `${overCount} GV thừa • ${shortCount} GV thiếu`;
            if (kpiTaught) kpiTaught.textContent = `${fmtNum(totalTaught)} tiết`;
            if (kpiTaughtSub) kpiTaughtSub.textContent = `SĐB: ${fmtNum(totalSdbOnly)} + CN/KN: ${fmtNum(totalExtraOnly)}`;
            if (kpiOvertime) kpiOvertime.textContent = `+${fmtNum(totalOver)} tiết`;
            if (kpiOvertimeSub) {
                kpiOvertimeSub.textContent = (cap200Chk?.checked !== false && totalPayableOver < totalOver)
                    ? `Tính trả (trần 200t): ${fmtNum(totalPayableOver)} tiết`
                    : `${overCount} GV vượt định mức`;
            }
            if (kpiShortage) kpiShortage.textContent = totalShort > 0 ? `-${fmtNum(totalShort)} tiết` : '0 tiết';
            if (kpiShortageSub) kpiShortageSub.textContent = `${shortCount} GV chưa đủ định mức`;
            if (kpiMoney) kpiMoney.textContent = fmtMoneyShort(totalMoneyAll);
            if (kpiMoneySub) {
                const pcParts = [];
                const kv = parseFloat(commonPcKvInput?.value || schoolConfig.commonPcKv) || 0;
                const ud = parseFloat(commonPcUdInput?.value || schoolConfig.commonPcUd) || 0;
                const th = parseFloat(commonPcThInput?.value || schoolConfig.commonPcTh) || 0;
                if (kv > 0) pcParts.push(`PC KV ${kv}`);
                if (ud > 0) pcParts.push(`PC ưu đãi ${ud}%`);
                if (th > 0) pcParts.push(`PC thu hút ${th}%`);
                const pcStr = pcParts.length > 0 ? ` • ${pcParts.join(' + ')}` : '';
                kpiMoneySub.textContent = `Tỷ lệ ${ratePctInput?.value || 150}% • LCS ${fmtMoneyShort(parseInt(baseSalaryInput?.value, 10) || 2530000)}${pcStr}`;
            }

            let filtered = latestComputedStats.filter(s => {
                if (q && !normKey(s.name).includes(q) && !normKey(s.note).includes(q)) return false;
                if (filterMode === 'over') return s.overtime > 0;
                if (filterMode === 'short') return s.overtime < 0;
                return true;
            });

            filtered.sort((a, b) => {
                if (sortMode === 'name_asc') return compareVietnameseTeacherName(a.name, b.name);
                if (sortMode === 'money_desc') return (b.totalMoney - a.totalMoney) || compareVietnameseTeacherName(a.name, b.name);
                if (sortMode === 'taught_desc') return (b.totalWithExtra - a.totalWithExtra) || compareVietnameseTeacherName(a.name, b.name);
                return (b.overtime - a.overtime) || compareVietnameseTeacherName(a.name, b.name);
            });

            if (filtered.length === 0) {
                resultTbody.innerHTML = '<tr><td colspan="9" class="dnt-empty-state">Không có giáo viên phù hợp.</td></tr>';
                return;
            }

            const normNameMe = (v) => String(v || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/gi, 'd').replace(/\s+/g, ' ').trim().toLowerCase();
            const myTeacherNameRaw = (document.getElementById('tenGiaoVien')?.value || latestSchoolData?.teacherName || '').trim();
            const myTeacherKey = normNameMe(myTeacherNameRaw);

            let sumSdb = 0, sumExtra = 0, sumAll = 0, sumQuota = 0, sumOt = 0, sumMoney = 0;
            const rowsHtml = filtered.map((s, idx) => {
                const isMe = !!(myTeacherKey && normNameMe(s.name) === myTeacherKey);
                sumSdb += s.taught;
                sumExtra += s.extraTotal;
                sumAll += s.totalWithExtra;
                sumQuota += s.totalQuota;
                sumOt += s.overtime;
                sumMoney += Math.round(s.totalMoney || 0);
                const otCls = s.overtime > 0 ? 'is-over' : (s.overtime < 0 ? 'is-short' : 'is-zero');
                const otLabel = s.overtime > 0 ? `+${fmtNum(s.overtime)}` : fmtNum(s.overtime);
                const subParts = [];
                if (s.note) subParts.push(s.note);
                subParts.push(`HSL ${s.hsl.toFixed(2)}${s.pcTn > 0 ? ' • TN ' + s.pcTn + '%' : ''}`);
                if (s.projectedAdded > 0) subParts.push(`+${s.projectedAdded} dự kiến T${latestProjectedInfo.currentWeek}`);
                const subNote = `<div class="school-ot-subnote">${escKhdh(subParts.join(' • '))}</div>`;
                const meBadge = isMe ? '<span class="school-ot-me-badge">⭐ Bạn</span>' : '';
                return `
                    <tr class="${isMe ? 'school-ot-me-row' : ''}">
                        <td style="text-align:center;">${idx + 1}</td>
                        <td class="school-ot-gv-cell" style="text-align:left;"><b class="${isMe ? 'school-ot-me-name' : ''}">${escKhdh(s.name)}</b>${meBadge}${buildRoleBadgeHtml(s.roleCode)}${subNote}</td>
                        <td style="text-align:center;">${fmtNum(s.taught)}</td>
                        <td style="text-align:center;">${fmtNum(s.extraTotal)}</td>
                        <td style="text-align:center;font-weight:700;">${fmtNum(s.totalWithExtra)}</td>
                        <td style="text-align:center;">${fmtNum(s.totalQuota)}</td>
                        <td style="text-align:center;"><span class="school-ot-diff ${otCls}">${otLabel}</span></td>
                        <td style="text-align:right;font-weight:700;color:${s.totalMoney > 0 ? '#047857' : '#64748b'};cursor:help;" title="${escKhdh(`Tổng HS tháng: ${s.tongHeSoThang.toFixed(4)} • 1 tiết chuẩn: ${fmtMoneyShort(s.tien1TietChuan)} • 1 tiết thêm: ${fmtMoneyShort(s.tien1TietThem)} • Tiết thanh toán: ${fmtNum(s.payableOt)} × ${fmtMoneyShort(s.tien1TietThem)} = ${fmtMoneyShort(s.totalMoney)}`)}">${fmtMoneyShort(s.totalMoney)}</td>
                        <td style="text-align:center;">
                            <button type="button" class="small-btn school-ot-view-btn" data-gv-key="${escKhdh(s.key)}" title="Xem chi tiết theo tuần &amp; tháng">👁️</button>
                        </td>
                    </tr>
                `;
            }).join('');

            const sumOtCls = sumOt > 0 ? 'is-over' : (sumOt < 0 ? 'is-short' : 'is-zero');
            const sumOtLbl = sumOt > 0 ? `+${fmtNum(sumOt)}` : fmtNum(sumOt);
            const totalRowHtml = `
                <tr class="school-ot-total-row">
                    <td colspan="2" style="text-align:left;padding-left:8px;font-weight:700;">TỔNG (${filtered.length} GV)</td>
                    <td style="text-align:center;font-weight:700;">${fmtNum(sumSdb)}</td>
                    <td style="text-align:center;font-weight:700;">${fmtNum(sumExtra)}</td>
                    <td style="text-align:center;font-weight:700;">${fmtNum(sumAll)}</td>
                    <td style="text-align:center;font-weight:700;">${fmtNum(sumQuota)}</td>
                    <td style="text-align:center;"><span class="school-ot-diff ${sumOtCls}">${sumOtLbl}</span></td>
                    <td style="text-align:right;font-weight:800;color:#dc2626;">${fmtMoneyShort(sumMoney)}</td>
                    <td></td>
                </tr>
            `;
            resultTbody.innerHTML = rowsHtml + totalRowHtml;
        }

        function renderAllSchoolOt(data) {
            latestSchoolData = data || null;
            computeSchoolOvertimeStats();
            if (!latestSchoolData || !Array.isArray(latestSchoolData.lessons) || latestSchoolData.lessons.length === 0) {
                summaryPill.className = 'khdh-summary-pill';
                summaryPill.textContent = '⏳ Chưa tải SĐB toàn trường';
            } else {
                const srcLbl = latestSchoolData.source === 'personal_sync' ? ' • đồng bộ từ SĐB cá nhân' : '';
                const projLbl = latestProjectedInfo.addedCount > 0 ? ` • +${latestProjectedInfo.addedCount} tiết dự kiến T${latestProjectedInfo.currentWeek}` : '';
                summaryPill.className = 'khdh-summary-pill ok';
                summaryPill.textContent = `✅ ${latestComputedStats.length} GV • ${latestSchoolData.lessons.length} tiết • ${latestWeekNums.length || latestSchoolData.distinctWeeksCount || 0} tuần${projLbl} (${latestSchoolData.updatedAt || ''}${srcLbl})`;
            }
            renderConfigTable();
            renderResultsTable();
        }

        function buildTeacherMatrixForPreview(stat) {
            const lessons = stat.lessons || [];
            const weekNums = latestWeekNums.length > 0 ? latestWeekNums : [1];
            const swMap = new Map();
            (latestSchoolWeeks || []).forEach(w => {
                const wn = parseInt(w.tuan || w.week || w.id, 10);
                if (wn >= 1) swMap.set(wn, w);
            });

            const monthByWeek = new Map();
            for (const wn of weekNums) {
                let mNum = 0;
                const sw = swMap.get(wn);
                if (sw && sw.startMs) mNum = new Date(sw.startMs + 3 * 86400000).getUTCMonth() + 1;
                if (!mNum) {
                    const sample = lessons.find(l => parseInt(String(l.weekKey || '').replace(/\D/g, ''), 10) === wn && l.ngay);
                    if (sample) {
                        const dm = String(sample.ngay).match(/\d{1,2}[\/\-.](\d{1,2})/);
                        if (dm) mNum = parseInt(dm[1], 10);
                    }
                }
                if (!mNum) mNum = 8 + Math.floor((wn - 1) / 4);
                if (mNum > 12) mNum -= 12;
                monthByWeek.set(wn, mNum);
            }

            const monthGroups = [];
            for (const wn of weekNums) {
                const m = monthByWeek.get(wn);
                const last = monthGroups[monthGroups.length - 1];
                if (last && last.month === m) last.weeks.push(wn);
                else monthGroups.push({ month: m, weeks: [wn] });
            }

            const pairMap = new Map();
            lessons.forEach(l => {
                const monLabel = l.phanMon ? `${l.mon} (${l.phanMon})` : (l.mon || 'Khác');
                const lop = String(l.lop || '').toUpperCase();
                const wn = parseInt(String(l.weekKey || '').replace(/\D/g, ''), 10);
                const key = `${monLabel}||${lop}`;
                if (!pairMap.has(key)) pairMap.set(key, { mon: monLabel, lop, weekCounts: new Map(), total: 0 });
                const g = pairMap.get(key);
                g.weekCounts.set(wn, (g.weekCounts.get(wn) || 0) + 1);
                g.total++;
            });
            const rows = Array.from(pairMap.values()).sort((a, b) =>
                a.mon.localeCompare(b.mon, 'vi') || a.lop.localeCompare(b.lop, undefined, { numeric: true })
            );

            const weekTotals = new Map();
            for (const wn of weekNums) {
                let sum = stat.cnPerWeek + stat.knPerWeek;
                rows.forEach(r => { sum += (r.weekCounts.get(wn) || 0); });
                weekTotals.set(wn, sum);
            }
            const totalTeachingAndExtra = Array.from(weekTotals.values()).reduce((a, b) => a + b, 0);
            const totalQuota = stat.quotaPerWeek * weekNums.length;
            const totalOvertime = totalTeachingAndExtra - totalQuota;

            const monthlyMap = new Map();
            for (const wn of weekNums) {
                const m = monthByWeek.get(wn);
                if (!monthlyMap.has(m)) monthlyMap.set(m, { month: m, weekCount: 0, actual: 0, quota: 0, overtime: 0 });
                const mm = monthlyMap.get(m);
                mm.weekCount++;
                mm.quota += stat.quotaPerWeek;
                mm.actual += (weekTotals.get(wn) || 0);
                mm.overtime = mm.actual - mm.quota;
            }

            return {
                teacherName: stat.name,
                homeroomLop: stat.homeroomLop,
                dinhMucTuan: stat.quotaPerWeek,
                cnPerWeek: stat.cnPerWeek,
                knPerWeek: stat.knPerWeek,
                weekNums,
                monthGroups,
                rows,
                weekTotals,
                totalTeachingAndExtra,
                totalQuota,
                totalOvertime,
                monthlySummary: Array.from(monthlyMap.values())
            };
        }

        function buildFullSchoolOvertimeReport() {
            if (!latestComputedStats || latestComputedStats.length === 0) return null;
            const sortedStats = latestComputedStats.slice().sort((a, b) => compareVietnameseTeacherName(a.name, b.name));
            const teachers = sortedStats.map(st => buildTeacherMatrixForPreview(st));
            const first = teachers[0];
            const weekNums = first.weekNums;
            const monthGroups = first.monthGroups;
            const monthlyHeader = first.monthlySummary.map(m => ({ month: m.month, weekCount: m.weekCount }));
            const baseSalary = Math.max(0, parseFloat(baseSalaryInput?.value) || schoolConfig.baseSalary || 2530000);
            const ratePct = Math.max(1, parseFloat(ratePctInput?.value) || schoolConfig.ratePct || 150);
            const cap200 = cap200Chk ? cap200Chk.checked : (schoolConfig.cap200 !== false);
            const weekRangeStr = weekNums.length > 0 ? `Tuần ${weekNums[0]} → Tuần ${weekNums[weekNums.length - 1]} (${weekNums.length} tuần)` : '1 tuần';
            const projNote = latestProjectedInfo.addedCount > 0 ? ` • Đã tính đủ SĐB Tuần ${latestProjectedInfo.currentWeek} (+${latestProjectedInfo.addedCount} tiết)` : '';
            const subtitle = `Phạm vi: ${weekRangeStr} • Tổng số GV: ${sortedStats.length} (Sắp xếp ABC theo tên)${projNote}`;
            const cKv = Math.max(0, parseFloat(commonPcKvInput?.value ?? schoolConfig.commonPcKv) || 0);
            const cUd = Math.max(0, parseFloat(commonPcUdInput?.value ?? schoolConfig.commonPcUd) || 0);
            const cTh = Math.max(0, parseFloat(commonPcThInput?.value ?? schoolConfig.commonPcTh) || 0);
            const commonPcList = [];
            if (cKv > 0) commonPcList.push(`PC khu vực: ${cKv}`);
            if (cUd > 0) commonPcList.push(`PC ưu đãi: ${cUd}%`);
            if (cTh > 0) commonPcList.push(`PC thu hút/ĐB: ${cTh}%`);
            const commonPcMeta = commonPcList.length > 0 ? ` • Phụ cấp chung: ${commonPcList.join(', ')}` : '';
            const otLawRef = schoolConfig.lawMeta?.overtimeLaw || 'TT 21/2025';
            const capNum = parseInt(schoolConfig.lawMeta?.maxCapPeriods, 10) || 200;
            const salaryMeta = `Lương cơ sở: ${baseSalary.toLocaleString('vi-VN')} đ • Tỷ lệ TG: ${ratePct}%${commonPcMeta} • ${cap200 ? `Áp trần ${capNum} tiết/năm (${otLawRef})` : `Không áp trần ${capNum} tiết`}`;
            return {
                weekNums,
                monthGroups,
                monthlyHeader,
                teachers,
                summaryRows: sortedStats,
                subtitle,
                salaryMeta,
                staffingLine: latestStaffingSummaryLine
            };
        }

        function buildFullSchoolOvertimeHtml(schoolRep) {
            if (!schoolRep || !schoolRep.teachers.length) return '';
            const bdr = 'border:1px solid #334155;';
            const tdStyle = `${bdr}padding:3px 6px;vertical-align:middle;font-size:11.5px;`;
            const spacerStyle = 'border-top:none !important;border-bottom:none !important;width:16px;background:transparent;';
            const emptyRightStyle = 'border:1px solid #e2e8f0;background:#ffffff;';
            const rightColCount = schoolRep.monthlyHeader.length + 3;
            const totalLeftCols = 3 + schoolRep.weekNums.length + 3;
            const totalCols = totalLeftCols + 1 + rightColCount;

            const monthHdrCells = schoolRep.monthGroups.map((mg, idx) => {
                const label = (idx === 0 && mg.weeks.length === 1) ? `T${mg.month}` : `Tháng ${mg.month}`;
                return `<th colspan="${mg.weeks.length}" class="ot-hdr-beige">${label}</th>`;
            }).join('');
            const weekHdrCells = schoolRep.weekNums.map(wn => `<th class="ot-hdr-beige">${wn}</th>`).join('');
            const mCols = schoolRep.monthlyHeader.map(m => `<th class="ot-hdr-blue">T${m.month}</th>`).join('');
            const mWCells = schoolRep.monthlyHeader.map(m => `<th class="ot-hdr-blue">${m.weekCount}t</th>`).join('');

            const headerHtml =
                `<tr>` +
                `<th rowspan="3" class="ot-hdr-beige">HỌ VÀ TÊN GIÁO VIÊN</th>` +
                `<th rowspan="3" class="ot-hdr-beige">MÔN DẠY</th>` +
                `<th rowspan="3" class="ot-hdr-beige">LỚP</th>` +
                `<th colspan="${schoolRep.weekNums.length}" class="ot-hdr-beige">SỐ TIẾT THỰC DẠY THEO TUẦN</th>` +
                `<th rowspan="3" class="ot-hdr-beige">TỔNG SỐ<br>TIẾT THỰC<br>DẠY</th>` +
                `<th rowspan="3" class="ot-hdr-beige">TỔNG SỐ<br>TIẾT ĐỊNH<br>MỨC</th>` +
                `<th rowspan="3" class="ot-hdr-beige ot-red">SỐ TIẾT<br>ĐỀ NGHỊ<br>THANH TOÁN</th>` +
                `<th rowspan="3" class="ot-spacer" style="${spacerStyle}"></th>` +
                `<th colspan="${rightColCount}" class="ot-hdr-blue">TỔNG HỢP THEO THÁNG</th>` +
                `</tr>` +
                `<tr>${monthHdrCells}<th class="ot-hdr-blue">Tháng</th>${mCols}<th class="ot-hdr-blue">Tổng</th><th rowspan="2" class="ot-hdr-blue">Họ và<br>tên</th></tr>` +
                `<tr>${weekHdrCells}<th class="ot-hdr-blue">Số tuần</th>${mWCells}<th class="ot-hdr-blue">${schoolRep.weekNums.length}t</th></tr>`;

            const blankRightCells = Array.from({ length: rightColCount }, () => `<td class="ot-ghost" style="${emptyRightStyle}"></td>`).join('');

            const teacherBlocksHtml = schoolRep.teachers.map((rep, tIdx) => {
                const gapRow = tIdx > 0 ? `<tr><td colspan="${totalCols}" style="height:12px;border:none;background:#f8fafc;">&nbsp;</td></tr>` : '';
                const tRows = (rep.rows && rep.rows.length > 0) ? rep.rows : [{ mon: '—', lop: '—', weekCounts: new Map() }];
                const totalTeacherRowspan = tRows.length + 2;

                const monSpans = [];
                for (let i = 0; i < tRows.length; i++) {
                    if (i > 0 && tRows[i].mon === tRows[i - 1].mon) monSpans.push(0);
                    else {
                        let sp = 1;
                        while (i + sp < tRows.length && tRows[i + sp].mon === tRows[i].mon) sp++;
                        monSpans.push(sp);
                    }
                }

                const bodyRowsHtml = tRows.map((r, idx) => {
                    const gvCell = idx === 0
                        ? `<td rowspan="${totalTeacherRowspan}" style="text-align:left;font-weight:700;background:#ffffff;${tdStyle}">${escKhdh(rep.teacherName)}</td>`
                        : '';
                    const monCell = monSpans[idx] > 0
                        ? `<td rowspan="${monSpans[idx]}" style="text-align:left;background:#ffffff;${tdStyle}">${escKhdh(r.mon)}</td>`
                        : '';
                    const weekCells = schoolRep.weekNums.map(wn => {
                        const cnt = (r.weekCounts instanceof Map) ? (r.weekCounts.get(wn) || 0) : 0;
                        return `<td style="text-align:center;background:#ffffff;${tdStyle}">${cnt > 0 ? cnt : ''}</td>`;
                    }).join('');
                    const otColStyle = rep.totalOvertime > 0
                        ? `color:#047857;background:#ecfdf5;`
                        : (rep.totalOvertime < 0 ? `color:#dc2626;background:#fef2f2;` : `color:#334155;background:#f8fafc;`);
                    const summaryTailCells = idx === 0
                        ? `<td rowspan="${totalTeacherRowspan}" style="text-align:center;font-weight:700;background:#f8fafc;${tdStyle}">${fmtNum(rep.totalTeachingAndExtra)}</td>` +
                          `<td rowspan="${totalTeacherRowspan}" style="text-align:center;font-weight:700;background:#f8fafc;${tdStyle}">${fmtNum(rep.totalQuota)}</td>` +
                          `<td rowspan="${totalTeacherRowspan}" style="text-align:center;font-weight:700;${otColStyle}${tdStyle}">${rep.totalOvertime > 0 ? '+' : ''}${fmtNum(rep.totalOvertime)}</td>`
                        : '';
                    return `<tr>${gvCell}${monCell}<td style="text-align:center;background:#ffffff;${tdStyle}">${escKhdh(r.lop)}</td>${weekCells}${summaryTailCells}<td class="ot-spacer" style="${spacerStyle}"></td>${blankRightCells}</tr>`;
                }).join('');

                const cnWeekCells = schoolRep.weekNums.map(() => `<td style="text-align:center;color:#b91c1c;background:#e8e4d8;font-weight:600;${tdStyle}">${fmtNum(rep.cnPerWeek)}</td>`).join('');
                const knWeekCells = schoolRep.weekNums.map(() => `<td style="text-align:center;color:#b91c1c;background:#ffffff;font-weight:600;${tdStyle}">${fmtNum(rep.knPerWeek)}</td>`).join('');
                const cnRow = `<tr class="ot-cn-row"><td style="text-align:left;color:#b91c1c;background:#e8e4d8;font-weight:600;${tdStyle}">Chủ nhiệm</td><td style="text-align:center;color:#b91c1c;background:#e8e4d8;font-weight:600;${tdStyle}">${escKhdh(rep.homeroomLop || '—')}</td>${cnWeekCells}<td class="ot-spacer" style="${spacerStyle}"></td>${blankRightCells}</tr>`;
                const knRow = `<tr class="ot-kn-row"><td colspan="2" style="text-align:left;color:#b91c1c;background:#ffffff;font-weight:600;${tdStyle}">Kiêm nhiệm</td>${knWeekCells}<td class="ot-spacer" style="${spacerStyle}"></td>${blankRightCells}</tr>`;

                const totalWeekCells = schoolRep.weekNums.map(wn =>
                    `<td rowspan="2" style="text-align:center;font-weight:700;background:#e8e4d8;${tdStyle}">${fmtNum(rep.weekTotals.get(wn) || 0)}</td>`
                ).join('');
                const mActualCells = rep.monthlySummary.map(m => `<td style="text-align:center;font-weight:700;background:#e2e8f0;${tdStyle}">${fmtNum(m.actual)}</td>`).join('');
                const mOtCells = rep.monthlySummary.map(m => `<td style="text-align:center;color:#dc2626;background:#ffffff;font-weight:700;${tdStyle}">${fmtNum(m.overtime)}</td>`).join('');

                const bottomRow1 =
                    `<tr class="ot-total-row">` +
                    `<td colspan="3" rowspan="2" style="text-align:center;font-weight:700;background:#e8e4d8;${tdStyle}">TỔNG</td>` +
                    `${totalWeekCells}` +
                    `<td rowspan="2" style="background:#e8e4d8;${tdStyle}">&nbsp;</td>` +
                    `<td rowspan="2" style="background:#e8e4d8;${tdStyle}">&nbsp;</td>` +
                    `<td rowspan="2" style="background:#e8e4d8;${tdStyle}">&nbsp;</td>` +
                    `<td rowspan="2" class="ot-spacer" style="${spacerStyle}"></td>` +
                    `<td style="font-weight:700;background:#e2e8f0;${tdStyle}">Thực dạy (ĐM ${fmtNum(rep.dinhMucTuan)}/t)</td>${mActualCells}` +
                    `<td style="text-align:center;font-weight:700;background:#e2e8f0;${tdStyle}">${fmtNum(rep.totalTeachingAndExtra)}</td>` +
                    `<td rowspan="2" style="text-align:left;font-weight:700;background:#ffffff;${tdStyle}">${escKhdh(rep.teacherName)}</td>` +
                    `</tr>`;
                const bottomRow2 =
                    `<tr>` +
                    `<td style="font-weight:700;color:#dc2626;background:#ffffff;${tdStyle}">Số tiết thừa/thiếu</td>${mOtCells}` +
                    `<td style="text-align:center;font-weight:700;color:#dc2626;background:#ffffff;${tdStyle}">${fmtNum(rep.totalOvertime)}</td>` +
                    `</tr>`;

                return gapRow + bodyRowsHtml + cnRow + knRow + bottomRow1 + bottomRow2;
            }).join('');

            // Bottom summary table
            let tCn = 0, tKn = 0, tExtra = 0, tSdb = 0, tAll = 0, tQuota = 0, tOt = 0, tPay = 0, tMoney = 0;
            const summaryBodyHtml = schoolRep.summaryRows.map((s, idx) => {
                tCn += s.cnTotal; tKn += s.knTotal; tExtra += s.extraTotal;
                tSdb += s.taught; tAll += s.totalWithExtra; tQuota += s.totalQuota;
                tOt += s.overtime; tPay += s.payableOt; tMoney += Math.round(s.totalMoney || 0);
                const otColor = s.overtime > 0 ? 'color:#047857;background:#ecfdf5;font-weight:700;' : (s.overtime < 0 ? 'color:#dc2626;background:#fef2f2;font-weight:700;' : '');
                return `<tr>
                    <td style="text-align:center;${tdStyle}">${idx + 1}</td>
                    <td style="text-align:left;font-weight:700;${tdStyle}">${escKhdh(s.name)}</td>
                    <td style="text-align:left;${tdStyle}">${escKhdh(s.note || '')}</td>
                    <td style="text-align:center;${tdStyle}">${fmtNum(s.quotaPerWeek)}</td>
                    <td style="text-align:center;${tdStyle}">${fmtNum(s.cnTotal)}</td>
                    <td style="text-align:center;${tdStyle}">${fmtNum(s.knTotal)}</td>
                    <td style="text-align:center;font-weight:700;${tdStyle}">${fmtNum(s.extraTotal)}</td>
                    <td style="text-align:center;${tdStyle}">${fmtNum(s.taught)}</td>
                    <td style="text-align:center;font-weight:700;${tdStyle}">${fmtNum(s.totalWithExtra)}</td>
                    <td style="text-align:center;${tdStyle}">${fmtNum(s.totalQuota)}</td>
                    <td style="text-align:center;${otColor}${tdStyle}">${s.overtime > 0 ? '+' : ''}${fmtNum(s.overtime)}</td>
                    <td style="text-align:center;font-weight:700;${tdStyle}">${fmtNum(s.payableOt)}</td>
                    <td style="text-align:center;${tdStyle}">${s.hsl.toFixed(2)}</td>
                    <td style="text-align:center;${tdStyle}">${s.pcTn}%</td>
                    <td style="text-align:center;${tdStyle}">${s.pcVk}%</td>
                    <td style="text-align:center;${tdStyle}">${s.pcCv.toFixed(2)}</td>
                    <td style="text-align:center;${tdStyle}">${s.pcKhac.toFixed(2)}</td>
                    <td style="text-align:center;font-weight:700;${tdStyle}">${s.tongHeSoThang.toFixed(3)}</td>
                    <td style="text-align:right;${tdStyle}">${Math.round(s.tien1TietThem).toLocaleString('vi-VN')}</td>
                    <td style="text-align:right;font-weight:700;color:${s.totalMoney > 0 ? '#047857' : '#334155'};background:${s.totalMoney > 0 ? '#ecfdf5' : '#ffffff'};${tdStyle}">${Math.round(s.totalMoney).toLocaleString('vi-VN')}</td>
                </tr>`;
            }).join('');

            const summaryTotalRow = `<tr style="background:#e8e4d8;font-weight:700;">
                <td colspan="4" style="text-align:left;font-weight:700;background:#e8e4d8;${tdStyle}">TỔNG CỘNG TOÀN TRƯỜNG (${schoolRep.summaryRows.length} GV)</td>
                <td style="text-align:center;font-weight:700;background:#e8e4d8;${tdStyle}">${fmtNum(tCn)}</td>
                <td style="text-align:center;font-weight:700;background:#e8e4d8;${tdStyle}">${fmtNum(tKn)}</td>
                <td style="text-align:center;font-weight:700;background:#e8e4d8;${tdStyle}">${fmtNum(tExtra)}</td>
                <td style="text-align:center;font-weight:700;background:#e8e4d8;${tdStyle}">${fmtNum(tSdb)}</td>
                <td style="text-align:center;font-weight:700;background:#e8e4d8;${tdStyle}">${fmtNum(tAll)}</td>
                <td style="text-align:center;font-weight:700;background:#e8e4d8;${tdStyle}">${fmtNum(tQuota)}</td>
                <td style="text-align:center;font-weight:700;background:#e8e4d8;${tdStyle}">${tOt > 0 ? '+' : ''}${fmtNum(tOt)}</td>
                <td style="text-align:center;font-weight:700;color:#dc2626;background:#e8e4d8;${tdStyle}">${fmtNum(tPay)}</td>
                <td colspan="7" style="text-align:right;font-weight:700;background:#e8e4d8;${tdStyle}">TỔNG TIỀN THỪA GIỜ TOÀN TRƯỜNG:</td>
                <td style="text-align:right;font-weight:800;color:#dc2626;background:#e8e4d8;${tdStyle}">${Math.round(tMoney).toLocaleString('vi-VN')} đ</td>
            </tr>`;

            return `<div class="school-ot-export-root" style="display:inline-block;background:#ffffff;padding:6px;">
                <div class="school-ot-section-title">1. CHI TIẾT TIẾT THỰC DẠY THEO TUẦN &amp; THÁNG TOÀN TRƯỜNG (${schoolRep.teachers.length} GV — Sắp xếp ABC)</div>
                <table class="ot-table">
                    <thead>${headerHtml}</thead>
                    <tbody>${teacherBlocksHtml}</tbody>
                </table>
                <div class="school-ot-section-title" style="margin-top:18px;">2. BẢNG TỔNG HỢP TIẾT KIÊM NHIỆM, THỰC DẠY, THỪA GIỜ &amp; TIỀN THỪA GIỜ TOÀN TRƯỜNG (TT 21/2025/TT-BGDĐT)</div>
                <div style="font-size:11.5px;color:#475569;margin-bottom:6px;">${escKhdh(schoolRep.salaryMeta || '')}</div>
                <table class="school-ot-summary-table">
                    <thead>
                        <tr>
                            <th class="ot-hdr-blue">STT</th>
                            <th class="ot-hdr-blue" style="text-align:left;">Họ và tên giáo viên</th>
                            <th class="ot-hdr-blue" style="text-align:left;">Chức vụ / Ghi chú</th>
                            <th class="ot-hdr-blue">ĐM/tuần</th>
                            <th class="ot-hdr-blue">Tiết CN</th>
                            <th class="ot-hdr-blue">Tiết KN</th>
                            <th class="ot-hdr-blue">Tổng CN+KN</th>
                            <th class="ot-hdr-blue">Thực dạy SĐB</th>
                            <th class="ot-hdr-blue">Tổng thực dạy</th>
                            <th class="ot-hdr-blue">Tổng ĐM</th>
                            <th class="ot-hdr-blue">Thừa/Thiếu</th>
                            <th class="ot-hdr-beige ot-red">Tiết TT</th>
                            <th class="ot-hdr-blue">HSL</th>
                            <th class="ot-hdr-blue">TN (%)</th>
                            <th class="ot-hdr-blue">VK (%)</th>
                            <th class="ot-hdr-blue">PC CV</th>
                            <th class="ot-hdr-blue">PC riêng</th>
                            <th class="ot-hdr-blue">Tổng HS</th>
                            <th class="ot-hdr-blue">1 tiết TG (đ)</th>
                            <th class="ot-hdr-beige ot-red">Tổng tiền TG (đ)</th>
                        </tr>
                    </thead>
                    <tbody>${summaryBodyHtml}${summaryTotalRow}</tbody>
                </table>
                ${schoolRep.staffingLine ? `<div style="margin-top:8px;font-size:11.5px;color:#1e293b;font-weight:600;">🏛️ ${escKhdh(schoolRep.staffingLine)}</div>` : ''}
            </div>`;
        }

        function openSchoolFullOvertimeModal() {
            const schoolRep = buildFullSchoolOvertimeReport();
            if (!schoolRep) {
                showToast('⚠️ Chưa có dữ liệu SĐB toàn trường. Hãy bấm Tải toàn trường trước!', true);
                return;
            }
            const filename = 'Thong_ke_thua_gio_toan_truong.xlsx';
            activeOvertimeModalState = { type: 'school_full', schoolRep, singleRep: null, filename };
            const titleEl = document.getElementById('sdbOtModalTitle');
            const metaEl = document.getElementById('sdbOtModalMeta');
            const wrapEl = document.getElementById('sdbOtPreviewWrap');
            const modalEl = document.getElementById('sdbOvertimeModal');
            const totalMoney = schoolRep.summaryRows.reduce((s, r) => s + Math.round(r.totalMoney || 0), 0);
            if (titleEl) titleEl.textContent = '📊 Thống kê thừa giờ toàn trường';
            if (sdbOtCopyBtn) { sdbOtCopyBtn.textContent = '📄 Chia sẻ PDF'; sdbOtCopyBtn.title = 'Xuất và chia sẻ file PDF Thống kê thừa giờ toàn trường'; }
            if (metaEl) metaEl.textContent = `${schoolRep.subtitle} • Tổng tiền TG: ${fmtMoneyShort(totalMoney)}`;
            renderOvertimeModalPreview(buildFullSchoolOvertimeHtml(schoolRep));
            if (modalEl) {
                modalEl.classList.remove('hidden');
                modalEl.style.display = 'flex';
            }
        }

        async function exportSchoolOvertimeExcel() {
            const schoolRep = buildFullSchoolOvertimeReport();
            if (!schoolRep) {
                showToast('⚠️ Chưa có dữ liệu SĐB toàn trường để xuất!', true);
                return;
            }
            try {
                const bytes = await window.VnEduExcelReader.buildSchoolOvertimeXlsxBytes(schoolRep);
                if (!bytes) {
                    showToast('⚠️ Không tạo được file Excel toàn trường!', true);
                    return;
                }
                const filename = 'Thong_ke_thua_gio_toan_truong.xlsx';
                const mime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
                if (typeof window.__dntShareFile === 'function') {
                    const ok = await window.__dntShareFile(bytes, filename, mime);
                    if (ok) { showToast('📤 Đã mở chia sẻ file Excel (.xlsx) toàn trường!'); return; }
                }
                const blob = new Blob([bytes], { type: mime });
                const url = URL.createObjectURL(blob);
                const a = document.createElement('a');
                a.href = url;
                a.download = filename;
                document.body.appendChild(a);
                a.click();
                a.remove();
                setTimeout(() => URL.revokeObjectURL(url), 1500);
                showToast('📥 Đã xuất file Excel (.xlsx) thừa giờ toàn trường!');
            } catch (e) {
                showToast('❌ Lỗi xuất Excel: ' + (e?.message || e), true);
            }
        }

        function triggerSchoolFetch(forceFullRescan = false) {
            if (!hasChromeRuntime) return;
            setSchoolBusyUi(true);
            const opts = {
                mode: 'school',
                scanAllSchool: true,
                rangeMode: rangeModeSel?.value || 'all',
                tuTuan: parseInt(tuTuanInput?.value, 10) || 1,
                denTuan: parseInt(denTuanInput?.value, 10) || 18,
                concurrency: 'auto',
                forceFullRescan
            };
            chrome.runtime.sendMessage({ action: 'FETCH_SDB_SIGNED', options: opts }, (resp) => {
                setSchoolBusyUi(false);
                if (chrome.runtime.lastError || !resp || !resp.ok) {
                    showToast('⚠️ ' + (resp?.error || chrome.runtime.lastError?.message || 'Không thể tải SĐB toàn trường.'), true);
                    return;
                }
                showToast(`✅ Đã tải SĐB toàn trường: ${resp.teachersCount || 0} GV • ${resp.count || 0} tiết (${resp.elapsedSec || 0}s)`);
            });
        }

        if (rangeModeSel) {
            rangeModeSel.addEventListener('change', () => {
                if (weekRangeBox) weekRangeBox.style.display = rangeModeSel.value === 'range' ? 'inline-flex' : 'none';
                schoolConfig.rangeMode = rangeModeSel.value;
                schoolConfig.weeksCountManual = 0;
                saveSchoolConfig();
                renderAllSchoolOt(latestSchoolData);
            });
        }
        [tuTuanInput, denTuanInput].forEach(el => {
            if (!el) return;
            el.addEventListener('change', () => {
                schoolConfig.tuTuan = parseInt(tuTuanInput?.value, 10) || 1;
                schoolConfig.denTuan = parseInt(denTuanInput?.value, 10) || 18;
                schoolConfig.weeksCountManual = 0;
                saveSchoolConfig();
                renderAllSchoolOt(latestSchoolData);
            });
        });

        // Sửa lỗi: khi sửa Định mức mặc định, tự động cập nhật cho toàn bộ GV chưa sửa tay!
        const onDefaultQuotaChanged = (showNotice) => {
            const prevDefault = Number(schoolConfig.defaultQuota) || 19;
            const newQuota = Math.max(1, parseFloat(defaultQuotaInput?.value) || 19);
            schoolConfig.defaultQuota = newQuota;
            let updatedCnt = 0;
            Object.values(schoolConfig.teachers || {}).forEach(t => {
                if (!t) return;
                if (!t.manualQuota || Number(t.quota) === prevDefault) {
                    t.quota = newQuota;
                    t.manualQuota = false;
                    updatedCnt++;
                }
            });
            saveSchoolConfig();
            computeSchoolOvertimeStats();
            renderConfigTable();
            renderResultsTable();
            if (showNotice && updatedCnt > 0) {
                showToast(`✅ Đã cập nhật định mức ${newQuota} tiết/tuần cho ${updatedCnt} giáo viên!`);
            }
        };
        if (defaultQuotaInput) {
            defaultQuotaInput.addEventListener('input', () => onDefaultQuotaChanged(false));
            defaultQuotaInput.addEventListener('change', () => onDefaultQuotaChanged(true));
        }

        if (assumeFullWeekChk) {
            assumeFullWeekChk.addEventListener('change', () => {
                schoolConfig.assumeFullCurrentWeek = assumeFullWeekChk.checked === true;
                saveSchoolConfig();
                renderAllSchoolOt(latestSchoolData);
            });
        }

        [baseSalaryInput, ratePctInput, commonPcKvInput, commonPcUdInput, commonPcThInput, cap200Chk, autoUpdateLawChk].forEach(el => {
            if (!el) return;
            const handler = () => {
                schoolConfig.baseSalary = Math.max(0, parseFloat(baseSalaryInput?.value) || 2530000);
                schoolConfig.ratePct = Math.max(1, parseFloat(ratePctInput?.value) || 150);
                schoolConfig.commonPcKv = Math.max(0, parseFloat(commonPcKvInput?.value) || 0);
                schoolConfig.commonPcUd = Math.max(0, parseFloat(commonPcUdInput?.value) || 0);
                schoolConfig.commonPcTh = Math.max(0, parseFloat(commonPcThInput?.value) || 0);
                schoolConfig.cap200 = cap200Chk ? cap200Chk.checked : true;
                schoolConfig.autoUpdateLaw = autoUpdateLawChk ? autoUpdateLawChk.checked : true;
                saveSchoolConfig();
                renderLawHintBanner();
                computeSchoolOvertimeStats();
                renderResultsTable();
                if (el === commonPcKvInput || el === commonPcUdInput || el === commonPcThInput) {
                    syncCommonAllowancesToPersonalSdb(true);
                }
            };
            el.addEventListener('input', handler);
            el.addEventListener('change', handler);
        });

        if (updateLawBtn) {
            updateLawBtn.addEventListener('click', () => syncOvertimeLawOnline(true, false));
        }

        document.querySelectorAll('.school-ot-pc-preset-btn').forEach(btn => {
            btn.addEventListener('click', () => {
                const kv = parseFloat(btn.getAttribute('data-kv')) || 0;
                const ud = parseFloat(btn.getAttribute('data-ud')) || 0;
                const th = parseFloat(btn.getAttribute('data-th')) || 0;
                const lbl = btn.getAttribute('data-label') || 'Đã áp mức phụ cấp chung';
                schoolConfig.commonPcKv = kv;
                schoolConfig.commonPcUd = ud;
                schoolConfig.commonPcTh = th;
                if (commonPcKvInput) commonPcKvInput.value = String(kv);
                if (commonPcUdInput) commonPcUdInput.value = String(ud);
                if (commonPcThInput) commonPcThInput.value = String(th);
                saveSchoolConfig();
                syncCommonAllowancesToPersonalSdb(true);
                computeSchoolOvertimeStats();
                renderResultsTable();
                showToast(`🏫 Đã áp dụng: ${lbl}`);
            });
        });

        if (refreshBaseSalaryBtn) {
            refreshBaseSalaryBtn.addEventListener('click', () => syncOvertimeLawOnline(true, false));
        }

        [schoolTypeSel, regionSel, classCountInput, studentCountInput, actualTeachersInput, actualManagersInput].forEach(el => {
            if (!el) return;
            const handler = () => {
                if (!schoolConfig.staffing) schoolConfig.staffing = {};
                schoolConfig.staffing.schoolType = schoolTypeSel?.value || 'thcs';
                schoolConfig.staffing.region = regionSel?.value || '1';
                schoolConfig.staffing.classCount = Math.max(1, parseInt(classCountInput?.value, 10) || 1);
                schoolConfig.staffing.studentCount = Math.max(0, parseInt(studentCountInput?.value, 10) || 0);
                schoolConfig.staffing.actualTeachers = Math.max(0, parseInt(actualTeachersInput?.value, 10) || 0);
                schoolConfig.staffing.actualManagers = Math.max(0, parseInt(actualManagersInput?.value, 10) || 0);
                if (el === schoolTypeSel) {
                    schoolConfig.staffing.manualSchoolType = true;
                    const newLegalQuota = getLegalDefaultQuotaBySchoolType(schoolConfig.staffing.schoolType);
                    if (defaultQuotaInput && [17, 18, 19, 20, 23, 24].includes(parseFloat(defaultQuotaInput.value))) {
                        defaultQuotaInput.value = String(newLegalQuota);
                        schoolConfig.defaultQuota = newLegalQuota;
                    }
                }
                if (el === regionSel) schoolConfig.staffing.manualRegion = true;
                if (el === classCountInput) schoolConfig.staffing.manualClasses = true;
                if (el === actualTeachersInput) schoolConfig.staffing.manualTeachers = true;
                if (el === actualManagersInput) schoolConfig.staffing.manualManagers = true;
                saveSchoolConfig();
                computeSchoolOvertimeStats();
                renderConfigTable();
                renderResultsTable();
            };
            el.addEventListener('input', handler);
            el.addEventListener('change', handler);
        });

        if (weeksCountInput) {
            weeksCountInput.addEventListener('change', () => {
                schoolConfig.weeksCountManual = Math.max(1, parseInt(weeksCountInput.value, 10) || 1);
                saveSchoolConfig();
                computeSchoolOvertimeStats();
                renderResultsTable();
            });
        }
        if (autoGvcnBtn) {
            autoGvcnBtn.addEventListener('click', async (e) => {
                e.preventDefault();
                e.stopPropagation();
                const origTxt = autoGvcnBtn.textContent;
                autoGvcnBtn.disabled = true;
                autoGvcnBtn.textContent = '⏳ Đang cập nhật theo luật...';
                try {
                    const roleRes = await fetchSchoolLeadershipRolesFromApi(true);
                    const { homeroomMap, leadershipMap, meta } = syncTeachersRegistry(true);
                    computeSchoolOvertimeStats();
                    renderConfigTable();
                    renderResultsTable();
                    renderStaffingCalculation();
                    const c = roleRes?.counts || {
                        ht: Array.from(leadershipMap.values()).filter(r => r.role === 'HT').length,
                        pht: Array.from(leadershipMap.values()).filter(r => r.role === 'PHT').length,
                        tpt: Array.from(leadershipMap.values()).filter(r => r.role === 'TPT').length,
                        tt: Array.from(leadershipMap.values()).filter(r => r.role === 'TT').length,
                        tp: Array.from(leadershipMap.values()).filter(r => r.role === 'TP').length
                    };
                    const parts = [`ĐM ${meta.defQuota}t/tuần (TT 99/2026)`];
                    if (c.ht) parts.push(`${c.ht} HT`);
                    if (c.pht) parts.push(`${c.pht} PHT`);
                    if (c.tpt) parts.push(`${c.tpt} TPT Đội`);
                    if (c.tt) parts.push(`${c.tt} Tổ trưởng`);
                    if (c.tp) parts.push(`${c.tp} Tổ phó`);
                    if (homeroomMap.size) parts.push(`${homeroomMap.size} GVCN`);
                    if (meta.extraDutyCount) parts.push(`${meta.extraDutyCount} kiêm nhiệm khác`);
                    if (meta.pcCvFilledCount) parts.push(`PC CV (${meta.pcCvFilledCount} người)`);
                    if (meta.profileFilledCount) parts.push(`HSL/TN từ API (${meta.profileFilledCount})`);
                    if (meta.autoStudents > 0) parts.push(`${meta.autoClasses} lớp / ${meta.autoStudents} HS`);
                    showToast(`✨ Đã tự điền theo luật: ${parts.join(', ')}!`);
                } finally {
                    autoGvcnBtn.disabled = false;
                    autoGvcnBtn.textContent = origTxt;
                }
            });
        }
        if (configSearchInput) configSearchInput.addEventListener('input', renderConfigTable);
        if (resultSearchInput) resultSearchInput.addEventListener('input', renderResultsTable);
        if (resultFilterSel) resultFilterSel.addEventListener('change', renderResultsTable);
        if (resultSortSel) resultSortSel.addEventListener('change', renderResultsTable);

        if (configTbody) {
            configTbody.addEventListener('input', (e) => {
                const inp = e.target;
                const tr = inp.closest('tr[data-gv-key]');
                if (!tr) return;
                const key = tr.getAttribute('data-gv-key');
                const field = inp.getAttribute('data-field');
                if (!key || !field || !schoolConfig.teachers[key]) return;
                if (field === 'note') {
                    schoolConfig.teachers[key].note = inp.value;
                } else {
                    const val = Math.max(0, parseFloat(inp.value) || 0);
                    schoolConfig.teachers[key][field] = val;
                    if (field === 'cn') schoolConfig.teachers[key].manualCn = true;
                    if (field === 'kn') schoolConfig.teachers[key].manualKn = true;
                    if (field === 'quota') schoolConfig.teachers[key].manualQuota = true;
                }
                saveSchoolConfig();
                computeSchoolOvertimeStats();
                renderResultsTable();
            });
        }

        if (resultTbody) {
            resultTbody.addEventListener('click', (e) => {
                const btn = e.target.closest('.school-ot-view-btn');
                if (!btn) return;
                const key = btn.getAttribute('data-gv-key');
                const stat = latestComputedStats.find(s => s.key === key);
                if (!stat) return;
                const rep = buildTeacherMatrixForPreview(stat);
                const filename = `Thong_ke_thua_gio_${(rep.teacherName || 'GiaoVien').replace(/\s+/g, '_')}.xlsx`;
                activeOvertimeModalState = { type: 'school_single', schoolRep: null, singleRep: rep, filename };
                const titleEl = document.getElementById('sdbOtModalTitle');
                const metaEl = document.getElementById('sdbOtModalMeta');
                const wrapEl = document.getElementById('sdbOtPreviewWrap');
                const modalEl = document.getElementById('sdbOvertimeModal');
                if (titleEl) titleEl.textContent = `📊 Thống kê thừa giờ — ${rep.teacherName}`;
            if (sdbOtCopyBtn) { sdbOtCopyBtn.textContent = '📤 Chia sẻ'; sdbOtCopyBtn.title = 'Chia sẻ hình ảnh bảng Thống kê thừa giờ'; }
                if (metaEl) metaEl.textContent = `GV: ${rep.teacherName} • ${rep.weekNums.length} tuần • Thực dạy (gồm CN/KN): ${fmtNum(rep.totalTeachingAndExtra)} • Định mức: ${fmtNum(rep.totalQuota)} • Thừa/Thiếu: ${rep.totalOvertime > 0 ? '+' : ''}${fmtNum(rep.totalOvertime)} tiết • Tiền TG: ${fmtMoneyShort(stat.totalMoney)}`;
                renderOvertimeModalPreview(buildOvertimeHtmlTables(rep, false));
                if (modalEl) {
                    modalEl.classList.remove('hidden');
                    modalEl.style.display = 'flex';
                }
            });
        }

        if (reloadBtn) reloadBtn.addEventListener('click', () => triggerSchoolFetch(false));
        if (forceReloadBtn) {
            forceReloadBtn.addEventListener('click', async () => {
                if (hasChromeStorage) {
                    await new Promise(resolve => chrome.storage.local.remove(['sdbSignedData', 'sdbSchoolData', 'sdbWeekCache', 'sdbSignedProgress'], resolve));
                }
                renderAllSchoolOt(null);
                showToast('🗑️ Đã xoá SĐB đã tải!');
            });
        }
        if (stopBtn) {
            stopBtn.addEventListener('click', () => {
                if (hasChromeRuntime) chrome.runtime.sendMessage({ action: 'STOP_FETCH_SDB' }, () => {});
                setSchoolBusyUi(false);
                showToast('⏹️ Đã dừng tải SĐB.');
            });
        }
        if (fullStatBtn) fullStatBtn.addEventListener('click', openSchoolFullOvertimeModal);
        if (exportBtn) exportBtn.addEventListener('click', exportSchoolOvertimeExcel);

        if (hasChromeStorage) {
            chrome.storage.local.get(['sdbSchoolData', 'schoolOvertimeConfig', 'sdbSalaryConfig', 'schoolClassesInfo', 'schoolWeeks', 'sdbSignedProgress', 'schoolLeadershipRoles'], (st) => {
                latestPersonalSalaryCfg = st.sdbSalaryConfig || null;
                if (st.schoolOvertimeConfig && typeof st.schoolOvertimeConfig === 'object') {
                    schoolConfig = {
                        ...schoolConfig,
                        ...st.schoolOvertimeConfig,
                        lawMeta: { ...schoolConfig.lawMeta, ...(st.schoolOvertimeConfig.lawMeta || {}) },
                        staffing: { ...schoolConfig.staffing, ...(st.schoolOvertimeConfig.staffing || {}) },
                        teachers: { ...(st.schoolOvertimeConfig.teachers || {}) }
                    };
                }
                if (rangeModeSel) rangeModeSel.value = schoolConfig.rangeMode || 'all';
                if (weekRangeBox) weekRangeBox.style.display = (schoolConfig.rangeMode === 'range') ? 'inline-flex' : 'none';
                if (tuTuanInput) tuTuanInput.value = String(schoolConfig.tuTuan || 1);
                if (denTuanInput) denTuanInput.value = String(schoolConfig.denTuan || 18);
                if (assumeFullWeekChk) assumeFullWeekChk.checked = schoolConfig.assumeFullCurrentWeek === true;
                if (defaultQuotaInput) defaultQuotaInput.value = String(schoolConfig.defaultQuota || 20);
                if (weeksCountInput && schoolConfig.weeksCountManual > 0) weeksCountInput.value = String(schoolConfig.weeksCountManual);
                const syncedBase = schoolConfig.baseSalary || parseInt(st.sdbSalaryConfig?.luongCoSo, 10) || 2530000;
                if (baseSalaryInput) baseSalaryInput.value = String(syncedBase);
                if (ratePctInput) ratePctInput.value = String(schoolConfig.ratePct || 150);
                if (commonPcKvInput) commonPcKvInput.value = String(schoolConfig.commonPcKv || 0);
                if (commonPcUdInput) commonPcUdInput.value = String(schoolConfig.commonPcUd || 0);
                if (commonPcThInput) commonPcThInput.value = String(schoolConfig.commonPcTh || 0);
                if (cap200Chk) cap200Chk.checked = schoolConfig.cap200 !== false;
                if (autoUpdateLawChk) autoUpdateLawChk.checked = schoolConfig.autoUpdateLaw !== false;
                renderLawHintBanner();

                if (schoolTypeSel) schoolTypeSel.value = schoolConfig.staffing?.schoolType || 'thcs';
                if (regionSel) regionSel.value = schoolConfig.staffing?.region || '1';
                if (classCountInput && schoolConfig.staffing?.classCount > 0) classCountInput.value = String(schoolConfig.staffing.classCount);
                if (studentCountInput) studentCountInput.value = String(schoolConfig.staffing?.studentCount || 0);
                if (actualTeachersInput && schoolConfig.staffing?.actualTeachers > 0) actualTeachersInput.value = String(schoolConfig.staffing.actualTeachers);
                if (actualManagersInput) actualManagersInput.value = String(schoolConfig.staffing?.actualManagers ?? 2);

                latestClassesInfo = st.schoolClassesInfo || null;
                latestSchoolWeeks = st.schoolWeeks?.weeks || [];
                latestLeadershipRoles = st.schoolLeadershipRoles || null;
                renderAllSchoolOt(st.sdbSchoolData || null);
                if (!latestLeadershipRoles || !Array.isArray(latestLeadershipRoles.roles) || latestLeadershipRoles.roles.length === 0) {
                    fetchSchoolLeadershipRolesFromApi(true).then((r) => {
                        if (r && r.ok && Array.isArray(r.roles) && r.roles.length > 0) {
                            renderAllSchoolOt(latestSchoolData);
                        }
                    });
                }
                if (st.sdbSignedProgress) renderSchoolProgress(st.sdbSignedProgress);
                syncCommonAllowancesToPersonalSdb();
                if (schoolConfig.autoUpdateLaw !== false) {
                    syncOvertimeLawOnline(false, true);
                }
            });

            chrome.storage.onChanged.addListener((changes, area) => {
                if (area !== 'local') return;
                if (changes.schoolLeadershipRoles) {
                    latestLeadershipRoles = changes.schoolLeadershipRoles.newValue || null;
                    renderAllSchoolOt(latestSchoolData);
                }
                if (changes.sdbSalaryConfig) {
                    latestPersonalSalaryCfg = changes.sdbSalaryConfig.newValue || null;
                }
                if (changes.schoolClassesInfo) {
                    latestClassesInfo = changes.schoolClassesInfo.newValue || null;
                    renderAllSchoolOt(latestSchoolData);
                }
                if (changes.schoolWeeks) {
                    latestSchoolWeeks = changes.schoolWeeks.newValue?.weeks || [];
                    if (schoolConfig.assumeFullCurrentWeek) renderAllSchoolOt(latestSchoolData);
                }
                if (changes.sdbSchoolData) {
                    renderAllSchoolOt(changes.sdbSchoolData.newValue || null);
                }
                if (changes.sdbSignedProgress) {
                    renderSchoolProgress(changes.sdbSignedProgress.newValue || null);
                }
            });
        }
    })();


    // =====================================================================
    // Tự động phát hiện & xử lý các nút/ô điều khiển bị tràn khỏi viền panel
    // =====================================================================
    (function setupAutoPanelOverflowGuard() {
        let timer = null;
        const PANEL_SELECTOR = '.card, .section, details.section, .panel-section, .section-box, .khdh-toolbar-card, .khdh-table-card, .dt-card, .dt-table-card, .info-session-card, .info-classes-card, .lbg-card, .lbg-check-card, .kt-random-box, .tab-panel';
        const CONTROL_SELECTOR = 'button, .btn, .small-btn, a.btn, label.btn, select, input[type="text"], input[type="number"], input[type="search"], input[type="time"]';

        function fixOverflowingControls() {
            try {
                const panels = document.querySelectorAll(PANEL_SELECTOR);
                for (let i = 0; i < panels.length; i++) {
                    const panel = panels[i];
                    if (!panel || panel.offsetParent === null) continue;
                    const pRect = panel.getBoundingClientRect();
                    if (pRect.width < 80) continue;

                    const controls = panel.querySelectorAll(CONTROL_SELECTOR);
                    for (let j = 0; j < controls.length; j++) {
                        const el = controls[j];
                        if (!el || el.offsetParent === null) continue;
                        // Bỏ qua các nút nằm bên trong bảng cuộn ngang có chủ đích
                        if (el.closest('table, .table-wrap, .dt-table-wrap, .khdh-table-wrap, .sdb-table-wrap, .ot-table-wrap')) continue;
                        const r = el.getBoundingClientRect();
                        if (r.width <= 0 || r.height <= 0) continue;

                        if (r.right > pRect.right - 2 || r.left < pRect.left + 2) {
                            const parent = el.parentElement;
                            if (parent && parent !== panel && !parent.classList.contains('dnt-overflow-row-fixed')) {
                                parent.classList.add('dnt-overflow-row-fixed');
                            }
                            el.classList.add('dnt-overflow-btn-fixed');
                            // Xóa inline min-width/width cứng gây tràn nếu có
                            if (el.style.minWidth) el.style.minWidth = '0px';
                            if (r.width > pRect.width - 20) {
                                el.style.width = '100%';
                            }
                        }
                    }
                }
            } catch (_) {}
        }

        function scheduleFix() {
            if (timer) clearTimeout(timer);
            timer = setTimeout(fixOverflowingControls, 120);
        }

        window.addEventListener('resize', scheduleFix);
        document.addEventListener('click', scheduleFix, true);
        if (document.body) {
            new MutationObserver(scheduleFix).observe(document.body, {
                childList: true,
                subtree: true
            });
        }
        scheduleFix();
        setTimeout(scheduleFix, 500);
        setTimeout(scheduleFix, 1500);
    })();

});


/* === VnEdu Tools v2.0.002: Hiển thị vai trò đầy đủ trong Thông tin hệ thống === */
window.dntUpdateDetectedRoles = function (payload) {
  try {
    const el = document.getElementById('infoVnEduRoles');
    const hint = document.getElementById('infoRoleTierHint');
    if (!el) return;
    if (!payload || payload.ok === false) {
      el.value = 'Chưa nhận diện được (hãy đăng nhập vnEdu)';
      return;
    }
    const roles = Array.isArray(payload.roles) ? payload.roles : [];
    const lopCn = Array.isArray(payload.lopCnNames) && payload.lopCnNames.length > 0
      ? ' • CN: ' + payload.lopCnNames.join(', ')
      : '';
    el.value = (roles.length > 0 ? roles.join(' • ') : 'Chưa xác định') + lopCn;
    if (hint && payload.recommendedTier) {
      hint.textContent = 'Gói gợi ý: ' + String(payload.recommendedTier).toUpperCase();
    }
  } catch (_) {}
};
try {
  if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
    chrome.storage.local.get(['detectedVnEduRoles'], function (res) {
      if (res && res.detectedVnEduRoles) {
        window.dntUpdateDetectedRoles(res.detectedVnEduRoles);
      }
    });
  }
} catch (_) {}
