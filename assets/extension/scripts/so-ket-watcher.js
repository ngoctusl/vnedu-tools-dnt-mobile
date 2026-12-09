(function() {
    if (window.__dntSoKetWatcher) {
        clearInterval(window.__dntSoKetWatcher.timer);
    }

    const DEFAULT_CFG = {
        autoEnabled: true,
        tuTuan: '1', denTuan: '4', xepLoaiChung: 'Tốt',
        min_di_muon: '0', max_di_muon: '3', min_bo_tiet: '0', max_bo_tiet: '1',
        min_chuan_bi: '0', max_chuan_bi: '2', min_duoi_5: '0', max_duoi_5: '3',
        min_yeu_kem: '0', max_yeu_kem: '1', min_thai_do: '0', max_thai_do: '2',
        min_diem_tot: '3', max_diem_tot: '7', min_viec_tot: '2', max_viec_tot: '6',
        min_khen: '1', max_khen: '5', min_phe_binh: '0', max_phe_binh: '4',
        min_tiet_trong: '0', max_tiet_trong: '2', min_tu_quan: '0', max_tu_quan: '3'
    };

    let currentCfg = { ...DEFAULT_CFG };
    let lastTableSig = null;

    if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
        chrome.storage.local.get(['soKetConfigV2'], (res) => {
            if (res.soKetConfigV2) currentCfg = { ...DEFAULT_CFG, ...res.soKetConfigV2 };
        });
        chrome.storage.onChanged.addListener((changes, area) => {
            if (area === 'local' && changes.soKetConfigV2 && changes.soKetConfigV2.newValue) {
                const wasOff = currentCfg.autoEnabled === false;
                currentCfg = { ...DEFAULT_CFG, ...changes.soKetConfigV2.newValue };
                if (wasOff && currentCfg.autoEnabled !== false) {
                    lastTableSig = null;
                    checkAndAutoFill();
                }
            }
        });
    }

    function getRandomInt(min, max) {
        let mn = parseInt(min, 10) || 0;
        let mx = parseInt(max, 10) || 0;
        if (mn > mx) [mn, mx] = [mx, mn];
        return Math.floor(Math.random() * (mx - mn + 1)) + mn;
    }

    function findVisibleSoKetRows() {
        const rows = Array.from(document.querySelectorAll('tr'));
        const matched = rows.filter(row => {
            if (row.offsetParent === null) return false;
            const text = (row.innerText || '').trim();
            const inputs = row.querySelectorAll('input, [contenteditable="true"]');
            return inputs.length >= 5 && (
                text.includes('Số học sinh đi muộn') ||
                text.includes('Xếp loại cả lớp')
            );
        });
        return matched.length >= 2 ? rows : null;
    }

    function fillSoKetRows(rows, cfg) {
        const tuTuanNum = parseInt(cfg.tuTuan, 10) || 1;
        const denTuanNum = parseInt(cfg.denTuan, 10) || 4;
        const startTuan = Math.min(tuTuanNum, denTuanNum);
        const endTuan = Math.max(tuTuanNum, denTuanNum);
        let countFilled = 0;

        rows.forEach(row => {
            if (row.offsetParent === null) return;
            const text = (row.innerText || '').trim();
            const inputs = row.querySelectorAll('input, [contenteditable="true"]');
            if (inputs.length < 5) return;

            let weeklyValues = [];
            if (text.includes('Số học sinh đi muộn')) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_di_muon, cfg.max_di_muon));
            } else if (text.includes('Số học sinh bỏ tiết')) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_bo_tiet, cfg.max_bo_tiet));
            } else if (text.includes('Số không chuẩn bị bài')) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_chuan_bi, cfg.max_chuan_bi));
            } else if (text.includes('Số bị dưới 5,0 hoặc nhận')) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_duoi_5, cfg.max_duoi_5));
            } else if (text.includes('xét loại: yếu, kém')) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_yeu_kem, cfg.max_yeu_kem));
            } else if (text.includes('Mắc thái độ sai')) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_thai_do, cfg.max_thai_do));
            } else if (text.includes('Số điểm tốt')) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_diem_tot, cfg.max_diem_tot));
            } else if (text.includes('Số việc tốt')) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_viec_tot, cfg.max_viec_tot));
            } else if (text.includes('HS được khen')) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_khen, cfg.max_khen));
            } else if (text.includes('HS bị phê bình')) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_phe_binh, cfg.max_phe_binh));
            } else if (text.includes('Số tiết trống')) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_tiet_trong, cfg.max_tiet_trong));
            } else if (text.includes('Số tiết tự quản tốt')) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_tu_quan, cfg.max_tu_quan));
            } else if (text.includes('Xếp loại cả lớp')) {
                weeklyValues = [cfg.xepLoaiChung, cfg.xepLoaiChung, cfg.xepLoaiChung, cfg.xepLoaiChung, cfg.xepLoaiChung];
            }

            for (let t = startTuan; t <= endTuan; t++) {
                const index = t - 1;
                const input = inputs[index + 1];
                if (input && weeklyValues[index] !== undefined) {
                    const valStr = String(weeklyValues[index]);
                    if (input.tagName === 'INPUT') {
                        input.value = valStr;
                        input.dispatchEvent(new Event('input', { bubbles: true }));
                        input.dispatchEvent(new Event('change', { bubbles: true }));
                    } else {
                        input.innerText = valStr;
                        input.dispatchEvent(new Event('input', { bubbles: true }));
                    }
                    countFilled++;
                }
            }
        });

        if (countFilled > 0) {
            console.log(`✅ [VnEdu Tools - DNT] Tự động điền Sơ kết từ Tuần ${startTuan} → Tuần ${endTuan} (${countFilled} ô).`);
        }
    }

    function checkAndAutoFill() {
        if (currentCfg.autoEnabled === false) return;

        const rows = findVisibleSoKetRows();
        if (!rows) {
            lastTableSig = null;
            return;
        }

        const anchor = rows.find(r => r.offsetParent !== null && (r.innerText || '').includes('Số học sinh đi muộn'));
        if (!anchor) return;
        const table = anchor.closest('table') || anchor.parentElement;
        const rect = table.getBoundingClientRect();
        const sig = `${table.id || 'tbl'}_${Math.round(rect.left)}_${Math.round(rect.top)}_${rows.length}`;

        if (sig !== lastTableSig) {
            lastTableSig = sig;
            setTimeout(() => {
                if (currentCfg.autoEnabled !== false) {
                    const freshRows = findVisibleSoKetRows();
                    if (freshRows) fillSoKetRows(freshRows, currentCfg);
                }
            }, 250);
        }
    }

    const timer = setInterval(checkAndAutoFill, 700);
    window.__dntSoKetWatcher = { timer };
})();
