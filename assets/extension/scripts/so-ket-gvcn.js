(async function() {
    const res = await new Promise(resolve => {
        chrome.storage.local.get(['soKetConfigV2'], resolve);
    });

    const cfg = res.soKetConfigV2 || {
        tuTuan: 1, denTuan: 4, xepLoaiChung: 'Tốt',
        min_di_muon: 0, max_di_muon: 3, min_bo_tiet: 0, max_bo_tiet: 1,
        min_chuan_bi: 0, max_chuan_bi: 2, min_duoi_5: 0, max_duoi_5: 3,
        min_yeu_kem: 0, max_yeu_kem: 1, min_thai_do: 0, max_thai_do: 2,
        min_diem_tot: 3, max_diem_tot: 7, min_viec_tot: 2, max_viec_tot: 6,
        min_khen: 1, max_khen: 5, min_phe_binh: 0, max_phe_binh: 4,
        min_tiet_trong: 0, max_tiet_trong: 2, min_tu_quan: 0, max_tu_quan: 3
    };

    const tuTuanNum = parseInt(cfg.tuTuan, 10) || 1;
    const denTuanNum = parseInt(cfg.denTuan, 10) || 4;
    const startTuan = Math.min(tuTuanNum, denTuanNum);
    const endTuan = Math.max(tuTuanNum, denTuanNum);

    // Hàm lấy số ngẫu nhiên trong khoảng [min, max]
    const getRandomInt = (min, max) => {
        let mn = parseInt(min, 10) || 0;
        let mx = parseInt(max, 10) || 0;
        if (mn > mx) [mn, mx] = [mx, mn];
        return Math.floor(Math.random() * (mx - mn + 1)) + mn;
    };

    const fireClick = (el) => {
        if (!el) return;
        ['mousedown', 'mouseup', 'click'].forEach(t =>
            el.dispatchEvent(new MouseEvent(t, { bubbles: true, cancelable: true }))
        );
    };

    const hasSoKetTable = () => Array.from(document.querySelectorAll('tr')).some(row => {
        const txt = (row.innerText || '').trim();
        return (txt.includes('Số học sinh đi muộn') || txt.includes('Xếp loại cả lớp'))
            && row.querySelectorAll('input, [contenteditable="true"]').length >= 5;
    });

    const findKeHoachThangNode = () => Array.from(document.querySelectorAll('.x-tree-node-text, .x-grid-cell-inner, span, div, td, a'))
        .find(el => {
            if (!el.offsetParent) return false;
            const txt = (el.textContent || '').replace(/\s+/g, ' ').trim();
            return /kế\s*hoạch\s*tháng/i.test(txt) && txt.length < 60 && el.children.length <= 2;
        });

    let autoOpened = false;
    if (!hasSoKetTable()) {
        autoOpened = true;
        const clickSoChuNhiemIcon = () => {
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

        // Tự thử tối đa 3 vòng (kiểm tra thực tế bảng Kế hoạch tháng đã mở chưa; nếu mạng chậm hoặc click bị trôi thì tự bấm lại)
        for (let attempt = 1; attempt <= 3 && !hasSoKetTable(); attempt++) {
            if (!findKeHoachThangNode()) {
                clickSoChuNhiemIcon();
                for (let i = 0; i < 20; i++) {
                    if (hasSoKetTable() || findKeHoachThangNode()) break;
                    await new Promise(r => setTimeout(r, 250));
                }
            }
            if (hasSoKetTable()) break;

            // Đợi 350ms để menu cây vnEdu nạp ổn định sau getLopHocByCondition rồi mới bấm
            await new Promise(r => setTimeout(r, 350));
            const khtEl = findKeHoachThangNode();
            if (khtEl) {
                const row = khtEl.closest('tr, .x-grid-row, .x-tree-node') || khtEl;
                fireClick(khtEl);
                fireClick(row);
                row.dispatchEvent(new MouseEvent('dblclick', { bubbles: true, cancelable: true }));
                // Chờ tối đa 3.5 giây xem bảng Kế hoạch tháng đã nạp xong chưa
                for (let w = 0; w < 14; w++) {
                    if (hasSoKetTable()) break;
                    await new Promise(r => setTimeout(r, 250));
                }
            } else {
                await new Promise(r => setTimeout(r, 400));
            }
        }
        if (hasSoKetTable()) await new Promise(r => setTimeout(r, 200));
    }

    let countFilled = 0;
    const rows = document.querySelectorAll('tr');

    rows.forEach(row => {
        const text = (row.innerText || '').trim();
        const inputs = row.querySelectorAll('input, [contenteditable="true"]');

        if (inputs.length >= 5) {
            let weeklyValues = [];

            // Ánh xạ từng dòng với khoảng min/max tương ứng từ cấu hình
            if (text.includes("Số học sinh đi muộn")) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_di_muon, cfg.max_di_muon));
            } else if (text.includes("Số học sinh bỏ tiết")) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_bo_tiet, cfg.max_bo_tiet));
            } else if (text.includes("Số không chuẩn bị bài")) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_chuan_bi, cfg.max_chuan_bi));
            } else if (text.includes("Số bị dưới 5,0 hoặc nhận")) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_duoi_5, cfg.max_duoi_5));
            } else if (text.includes("xét loại: yếu, kém")) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_yeu_kem, cfg.max_yeu_kem));
            } else if (text.includes("Mắc thái độ sai")) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_thai_do, cfg.max_thai_do));
            } else if (text.includes("Số điểm tốt")) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_diem_tot, cfg.max_diem_tot));
            } else if (text.includes("Số việc tốt")) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_viec_tot, cfg.max_viec_tot));
            } else if (text.includes("HS được khen")) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_khen, cfg.max_khen));
            } else if (text.includes("HS bị phê bình")) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_phe_binh, cfg.max_phe_binh));
            } else if (text.includes("Số tiết trống")) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_tiet_trong, cfg.max_tiet_trong));
            } else if (text.includes("Số tiết tự quản tốt")) {
                weeklyValues = Array.from({ length: 5 }, () => getRandomInt(cfg.min_tu_quan, cfg.max_tu_quan));
            } else if (text.includes("Xếp loại cả lớp")) {
                weeklyValues = [cfg.xepLoaiChung, cfg.xepLoaiChung, cfg.xepLoaiChung, cfg.xepLoaiChung, cfg.xepLoaiChung];
            }

            // Điền vào các cột từ "Từ tuần" đến "Đến tuần"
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
        }
    });

    console.log(`✅ Đã điền xong Sơ kết từ Tuần ${startTuan} đến Tuần ${endTuan}! Cập nhật ${countFilled} ô.`);
    return { countFilled, tuTuan: startTuan, denTuan: endTuan, autoOpened };
})();
