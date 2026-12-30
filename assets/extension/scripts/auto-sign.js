(async function() {
    const rawSleep = ms => new Promise(resolve => setTimeout(resolve, ms));

    async function sendLog(text) {
        console.log(text);
        if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
            return new Promise(resolve => {
                chrome.storage.local.get(['autoLogs'], (res) => {
                    let logs = res.autoLogs || [];
                    const timeStr = new Date().toLocaleTimeString('vi-VN', { hour12: false });
                    logs.push(`[${timeStr}] ${text}`);
                    if (logs.length > 150) logs = logs.slice(-150);
                    chrome.storage.local.set({
                        autoLogs: logs,
                        currentStatus: text
                    }, resolve);
                });
            });
        }
    }

    async function updateProgress(current, total, label = '', customPercent = null) {
        const percent = customPercent !== null
            ? Math.min(100, Math.max(0, Math.round(customPercent)))
            : (total > 0 ? Math.min(100, Math.round((current / total) * 100)) : 0);

        if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
            return new Promise(resolve => {
                chrome.storage.local.set({
                    progressData: {
                        current,
                        total,
                        percent,
                        label: label || (total > 0 ? `Đang xử lý ${current}/${total} lớp - ${percent}%` : `${percent}%`)
                    }
                }, resolve);
            });
        }
    }

    // Phát âm báo nhẹ nhàng bằng Web Audio API khi hoàn tất 100%
    function playCompletionChime(isWarning = false) {
        try {
            const AudioCtx = window.AudioContext || window.webkitAudioContext;
            if (!AudioCtx) return;
            const ctx = new AudioCtx();
            const notes = isWarning ? [440, 392, 349.23] : [523.25, 659.25, 783.99, 1046.5];
            notes.forEach((freq, idx) => {
                const osc = ctx.createOscillator();
                const gain = ctx.createGain();
                osc.type = 'sine';
                osc.frequency.setValueAtTime(freq, ctx.currentTime + idx * 0.13);

                gain.gain.setValueAtTime(0.001, ctx.currentTime + idx * 0.13);
                gain.gain.exponentialRampToValueAtTime(0.18, ctx.currentTime + idx * 0.13 + 0.03);
                gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + idx * 0.13 + 0.32);

                osc.connect(gain);
                gain.connect(ctx.destination);
                osc.start(ctx.currentTime + idx * 0.13);
                osc.stop(ctx.currentTime + idx * 0.13 + 0.35);
            });
            setTimeout(() => {
                try { ctx.close(); } catch (e) {}
            }, 1200);
        } catch (e) {
            console.warn("Không thể phát âm báo:", e);
        }
    }

    async function checkStop() {
        return new Promise(resolve => {
            if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
                chrome.storage.local.get(['stopAuto'], (result) => {
                    resolve(result.stopAuto === true);
                });
            } else {
                resolve(false);
            }
        });
    }

    const storageData = await new Promise(resolve => {
        if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
            chrome.storage.local.get(['savedConfig', 'savedTasks', 'signAllKHDH', 'runMode', 'savedStudentsByClass'], resolve);
        } else {
            resolve({});
        }
    });

    if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
        await new Promise(resolve => chrome.storage.local.set({
            isRunning: true,
            stopAuto: false,
            progressData: { current: 0, total: 0, percent: 2, label: 'Đang khởi tạo... (2%)' }
        }, resolve));
    }

    const stats = {
        classesVisited: 0,
        lessonsSigned: 0,
        gvcnSigned: 0,
        missingLessonsInStats: 0
    };

    try {
        // --- BẮT ĐẦU: KHÓA ZOOM VÀ CHỐNG DOUBLE-CLICK TRÊN MOBILE ---
        if (!document.querySelector('meta[name="viewport"]')) {
            const meta = document.createElement('meta');
            meta.name = 'viewport';
            meta.content = 'width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no';
            document.head.appendChild(meta);
        } else {
            const meta = document.querySelector('meta[name="viewport"]');
            meta.content = 'width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no';
        }

        if (!document.getElementById('prevent-mobile-zoom-style')) {
            const style = document.createElement('style');
            style.id = 'prevent-mobile-zoom-style';
            style.innerHTML = `
                *, a, button, input, textarea, .x-btn, .x-form-trigger, .x-boundlist-item { 
                    touch-action: manipulation !important; 
                }
            `;
            document.head.appendChild(style);
        }
        // --- KẾT THÚC KHÓA ZOOM ---

        const options = storageData.savedConfig || {};
        const signAllKHDH = storageData.signAllKHDH === true;
        const runMode = storageData.runMode || 'FULL';

        const speedFactor = parseFloat(options.tocDoChay) || 1.0;
        const sleep = ms => rawSleep(Math.round(ms * speedFactor));

        const config = {
            nhanXet: options.nhanXet || 'Lớp học chú ý',
            nhanXetKiemTra: options.nhanXetKiemTra || 'Hoàn thành bài kiểm tra',
            dauHieuNhanBiet: options.dauHieuNhanBiet || 'Kiểm tra',
            dauHieuKhongDau: options.dauHieuKhongDau !== false,
            diem: options.diem || '9',
            xepLoai: options.xepLoai || 'Tốt',
            kiemTraMieng: (options.kiemTraMieng !== undefined && options.kiemTraMieng !== 'RANDOM') ? String(options.kiemTraMieng) : 'Không',
            chuNhiemLop: (options.chuNhiemLop || '').trim(),
            yKienNhanXet: (options.yKienNhanXet || '').trim() || 'Nhất trí với ý kiến nhận xét, đánh giá của GVBM.',
            ghiDeGVCN: options.ghiDeGVCN === true,
            autoCheckThongKe: options.autoCheckThongKe !== false,
            amBaoHoanTat: options.amBaoHoanTat !== false,
            tenGiaoVien: (options.tenGiaoVien || 'Dương Ngọc Tú').trim(),
            randomKTMieng: options.randomKTMieng === true,
            ktMinHs: options.ktMinHs !== undefined ? parseInt(options.ktMinHs, 10) : 1,
            ktMaxHs: options.ktMaxHs !== undefined ? parseInt(options.ktMaxHs, 10) : 3,
            ktMinDiem: options.ktMinDiem !== undefined ? parseInt(options.ktMinDiem, 10) : 5,
            ktMaxDiem: options.ktMaxDiem !== undefined ? parseInt(options.ktMaxDiem, 10) : 9,
            ktXacSuatNhapDiem: options.ktXacSuatNhapDiem !== undefined && options.ktXacSuatNhapDiem !== ''
                ? Math.min(100, Math.max(0, parseFloat(options.ktXacSuatNhapDiem) || 0))
                : (options.ktTyLeKhong !== undefined && options.ktTyLeKhong !== '' ? Math.min(100, Math.max(0, 100 - (parseFloat(options.ktTyLeKhong) || 0))) : 50),
            ktKieuTen: options.ktKieuTen || 'ten'
        };

        const studentsByClass = (storageData.savedStudentsByClass && typeof storageData.savedStudentsByClass === 'object')
            ? storageData.savedStudentsByClass
            : null;
        if (config.randomKTMieng && (!studentsByClass || Object.keys(studentsByClass).length === 0)) {
            await sendLog("⚠️ Chưa nạp file Excel danh sách học sinh — tạm dùng giá trị mặc định trong ô 'Điểm kiểm tra'.");
        }

        function getRandomIntInclusive(min, max) {
            let mn = isNaN(min) ? 0 : min;
            let mx = isNaN(max) ? mn : max;
            if (mn > mx) [mn, mx] = [mx, mn];
            return Math.floor(Math.random() * (mx - mn + 1)) + mn;
        }

        function formatStudentName(fullName, useFullName, duplicateFirstNames) {
            const cleaned = (fullName || '').trim().replace(/\s+/g, ' ');
            if (!cleaned) return '';
            if (useFullName) return cleaned;
            const parts = cleaned.split(' ');
            const lastName = parts[parts.length - 1];
            if (duplicateFirstNames.has(lastName.toLowerCase()) && parts.length >= 2) {
                return parts.slice(-2).join(' ');
            }
            return lastName;
        }

        function pickUserKtVal() {
            const raw = config.kiemTraMieng !== undefined ? String(config.kiemTraMieng).trim() : 'Không';
            if (!raw) return '';
            const parts = raw.split(';').map(s => s.trim()).filter(Boolean);
            return parts.length ? parts[Math.floor(Math.random() * parts.length)] : '';
        }

        function generateKTMiengValue(tenLop) {
            const fallbackVal = pickUserKtVal();
            if (!config.randomKTMieng) return fallbackVal;
            if (config.ktXacSuatNhapDiem <= 0 || Math.random() * 100 >= config.ktXacSuatNhapDiem) {
                return fallbackVal;
            }
            if (!studentsByClass) return fallbackVal;

            const classKey = (tenLop || '').trim().toUpperCase();
            const list = studentsByClass[classKey];
            if (!Array.isArray(list) || list.length === 0) {
                return fallbackVal;
            }

            const count = getRandomIntInclusive(config.ktMinHs, config.ktMaxHs);
            if (count <= 0) return fallbackVal;

            const pool = list.slice();
            for (let idx = pool.length - 1; idx > 0; idx--) {
                const j = Math.floor(Math.random() * (idx + 1));
                [pool[idx], pool[j]] = [pool[j], pool[idx]];
            }
            const picked = pool.slice(0, Math.min(count, pool.length));

            // Phát hiện trùng tên trong nhóm vừa bốc để tự ghép thêm tên đệm tránh lặp
            const nameCounts = {};
            picked.forEach(full => {
                const parts = full.trim().split(/\s+/);
                const last = (parts[parts.length - 1] || '').toLowerCase();
                nameCounts[last] = (nameCounts[last] || 0) + 1;
            });
            const duplicateFirstNames = new Set(
                Object.keys(nameCounts).filter(k => nameCounts[k] > 1)
            );

            const useFull = config.ktKieuTen === 'hoten';
            const entries = picked.map(full => {
                const displayName = formatStudentName(full, useFull, duplicateFirstNames);
                const score = getRandomIntInclusive(config.ktMinDiem, config.ktMaxDiem);
                return `${displayName} ${score}đ`;
            });
            return entries.join(', ');
        }

        function pickRandomComment(rawText, fallback = '') {
            const source = (rawText || fallback || '').trim();
            if (!source) return fallback;
            const parts = source.split(/[;|]/).map(s => s.trim()).filter(Boolean);
            if (parts.length === 0) return source;
            return parts[Math.floor(Math.random() * parts.length)];
        }

        const danhSachLopChuNhiem = config.chuNhiemLop
            .split(/[,;]+/)
            .map(s => s.trim().toUpperCase())
            .filter(Boolean);

        function isHomeroomClass(tenLop) {
            if (!tenLop || danhSachLopChuNhiem.length === 0) return false;
            return danhSachLopChuNhiem.includes(tenLop.trim().toUpperCase());
        }

        function getElementByXPath(xpath, parent = document) {
            return document.evaluate(xpath, parent, null, XPathResult.FIRST_ORDERED_NODE_TYPE, null).singleNodeValue;
        }

        function simulateMouseClick(element) {
            if (!element) return;

            const rect = element.getBoundingClientRect();
            const clientX = rect.left + rect.width / 2;
            const clientY = rect.top + rect.height / 2;
            const commonEventsOptions = {
                bubbles: true,
                cancelable: true,
                view: window,
                clientX: clientX,
                clientY: clientY,
                screenX: clientX + window.screenX,
                screenY: clientY + window.screenY,
                button: 0
            };
            ['mouseover', 'touchstart', 'mousedown', 'mouseup', 'click'].forEach(evt => {
                element.dispatchEvent(new MouseEvent(evt, commonEventsOptions));
            });
        }

        async function setExtValue(el, val) {
            if (!el) return false;
            for (let attempt = 1; attempt <= 3; attempt++) {
                el.value = val;
                el.dispatchEvent(new Event('input', { bubbles: true }));
                el.dispatchEvent(new Event('change', { bubbles: true }));
                el.blur();

                await rawSleep(50);
                if (el.value === val || el.value.trim() === val.trim()) {
                    return true;
                }
            }
            el.value = val;
            return true;
        }

        function isRedText(element) {
            if (!element) return false;
            const computedStyle = window.getComputedStyle(element);
            const color = computedStyle.color;

            if (color.includes('red')) return true;
            const match = color.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)/);
            if (match) {
                const r = parseInt(match[1]);
                const g = parseInt(match[2]);
                const b = parseInt(match[3]);
                if (r > 120 && g < 80 && b < 80) return true;
            }

            const inlineStyle = element.getAttribute('style') || '';
            if (inlineStyle.includes('color:red') || inlineStyle.includes('color: red')) return true;

            return false;
        }

        async function waitForFormToOpen(timeout = 8000) {
            await sleep(250);
            const startTime = Date.now();
            while (Date.now() - startTime < timeout) {
                if (await checkStop()) return false;
                await rawSleep(100);

                const isBusy = Array.from(document.querySelectorAll('div, span, p, td, b')).some(el => {
                    const text = el.textContent || el.innerText || '';
                    return text.includes('Đang xử lý') && el.offsetParent !== null;
                });
                if (isBusy) continue;

                const inputNhanXet = Array.from(document.querySelectorAll('textarea, input')).find(
                    el => (el.name === 'nhan_xet' || el.id?.includes('nhan_xet')) && el.offsetParent !== null
                );

                if (inputNhanXet && document.body.innerText.toLowerCase().includes("giáo viên chủ nhiệm")) {
                    await sleep(250);
                    return true;
                }
            }
            return false;
        }

        async function waitForLoadingToFinish(timeout = 15000) {
            await sleep(200);
            const startTime = Date.now();
            let hasSeenLoading = false;

            while (Date.now() - startTime < timeout) {
                if (await checkStop()) return false;

                const loadingElements = Array.from(document.querySelectorAll('div, span, p, td, b')).filter(el => {
                    const text = el.textContent || el.innerText || '';
                    return text.includes('Đang xử lý') && el.offsetParent !== null;
                });

                if (loadingElements.length > 0) {
                    hasSeenLoading = true;
                }

                if (loadingElements.length === 0) {
                    if (hasSeenLoading || (Date.now() - startTime > 800)) {
                        await sleep(200);
                        return true;
                    }
                }
                await rawSleep(100);
            }
            return false;
        }

        async function clickOkAlert(timeout = 5000) {
            const startTime = Date.now();
            while (Date.now() - startTime < timeout) {
                if (await checkStop()) return false;

                const okNode = Array.from(document.querySelectorAll('.x-btn, button, a, span, div')).find(el => {
                    if (el.offsetParent === null) return false;
                    const text = el.textContent ? el.textContent.trim() : '';
                    return text === 'OK';
                });

                if (okNode) {
                    const okButton = okNode.closest('.x-btn') || okNode.closest('button') || okNode;
                    ['mousedown', 'mouseup', 'click'].forEach(evt => {
                        okButton.dispatchEvent(new MouseEvent(evt, { bubbles: true, cancelable: true, view: window }));
                    });
                    return true;
                }
                await rawSleep(50);
            }
            return false;
        }

        function sapXepDanhSachLop(danhSach) {
            return danhSach.sort((a, b) => a.localeCompare(b, undefined, { numeric: true, sensitivity: 'base' }));
        }

        async function ensureSoDauBaiOpened(needChiTiet = true) {
            await sendLog("🔍 Kiểm tra cửa sổ 'Quản lý sổ đầu bài'...");
            await updateProgress(0, 0, "Đang mở Sổ đầu bài... (5%)", 5);

            let windowOpen = Array.from(document.querySelectorAll('*')).some(el => {
                if (el.offsetParent === null) return false;
                const text = el.textContent || '';
                return text.includes('Quản lý sổ đầu bài');
            });

            if (!windowOpen) {
                await sendLog("📂 Cửa sổ chưa mở, đang tìm biểu tượng 'Sổ đầu bài' ngoài desktop...");
                let shortcut = document.querySelector('.ux-desktop-shortcut-icon.sodaubai') ||
                    Array.from(document.querySelectorAll('div, span, img')).find(el => {
                        const title = el.getAttribute('title') || '';
                        return title === 'Sổ đầu bài' || el.classList.contains('sodaubai');
                    });
                if (shortcut) {
                    simulateMouseClick(shortcut);
                    await sleep(1500);
                } else {
                    await sendLog("⚠️ Không tìm thấy biểu tượng 'Sổ đầu bài' ngoài màn hình.");
                }
            }

            if (!needChiTiet) {
                return true;
            }

            await sendLog("📁 Đang tìm và mở mục 'Chi tiết sổ đầu bài' theo chữ...");
            let chiTietNode = null;
            for (let attempt = 0; attempt < 40; attempt++) {
                if (await checkStop()) return false;

                chiTietNode = Array.from(document.querySelectorAll('*')).find(el => {
                    if (el.offsetParent === null) return false;
                    const text = el.textContent ? el.textContent.trim() : '';
                    return text === 'Chi tiết sổ đầu bài';
                });

                if (chiTietNode) break;
                await rawSleep(50);
            }

            if (chiTietNode) {
                simulateMouseClick(chiTietNode);
                await waitForLoadingToFinish();
                await sendLog("✅ Đã mở và tải xong 'Chi tiết sổ đầu bài'!");
                return true;
            } else {
                await sendLog("⚠️ Không tìm thấy mục 'Chi tiết sổ đầu bài' theo chữ, tiếp tục quy trình...");
                return false;
            }
        }

        function getLopTriggerElement() {
            return getElementByXPath("//td[normalize-space(.)='Lớp:']/following-sibling::td//div[contains(@class,'x-form-trigger')]") ||
                getElementByXPath("//label[normalize-space(.)='Lớp']/following-sibling::div//div[contains(@class,'x-form-trigger')]") ||
                Array.from(document.querySelectorAll('.x-form-trigger')).filter(el => el.offsetParent !== null).pop();
        }

        async function layDanhSachTatCaCacLop() {
            let lopTrigger = getLopTriggerElement();

            if (lopTrigger) {
                const inputNacDanh = lopTrigger.closest('td, .x-form-item')?.querySelector('input');
                if (inputNacDanh) inputNacDanh.readOnly = true;

                simulateMouseClick(lopTrigger);
                await rawSleep(100);
                if (document.activeElement && document.activeElement.tagName === 'INPUT') {
                    document.activeElement.blur();
                }
                await sleep(300);

                const lopOptions = Array.from(document.querySelectorAll('.x-boundlist-item')).filter(el => el.offsetParent !== null);
                const danhSachTenLop = lopOptions.map(el => el.textContent.trim()).filter(Boolean);

                simulateMouseClick(lopTrigger);
                if (inputNacDanh) inputNacDanh.readOnly = false;
                await sleep(150);

                return sapXepDanhSachLop(Array.from(new Set(danhSachTenLop)));
            }
            return [];
        }

        async function chonLop(tenLop) {
            if (await checkStop()) return false;
            await sendLog(`🏫 Đang chuyển sang lớp: [${tenLop}]...`);
            let lopTrigger = getLopTriggerElement();

            if (lopTrigger) {
                const inputNacDanh = lopTrigger.closest('td, .x-form-item')?.querySelector('input');
                if (inputNacDanh) inputNacDanh.readOnly = true;

                simulateMouseClick(lopTrigger);
                await rawSleep(100);
                if (document.activeElement && document.activeElement.tagName === 'INPUT') {
                    document.activeElement.blur();
                }
                await sleep(700);

                const lopOptions = Array.from(document.querySelectorAll('.x-boundlist-item')).filter(el => el.offsetParent !== null);
                const targetUpper = tenLop.trim().toUpperCase();
                const lopOption = lopOptions.find(el => el.textContent.trim().toUpperCase() === targetUpper);

                if (lopOption) {
                    simulateMouseClick(lopOption);
                    if (inputNacDanh) inputNacDanh.readOnly = false;
                    await waitForLoadingToFinish();
                    await sleep(300);
                    await sendLog(`✅ Đã chọn và tải xong lớp [${tenLop}]`);
                    return true;
                } else {
                    simulateMouseClick(lopTrigger);
                    if (inputNacDanh) inputNacDanh.readOnly = false;
                    await sleep(150);
                }
            }
            return false;
        }

        function isGvcnPlaceholderText(rawText) {
            if (!rawText) return true;
            let cleaned = rawText
                .replace(/ý kiến (nhận xét )?(của )?(giáo viên chủ nhiệm|gvcn)\s*:?/gi, '')
                .replace(/nhận xét (của )?(giáo viên chủ nhiệm|gvcn)\s*:?/gi, '')
                .replace(/click vào đây để nhập.*/gi, '')
                .replace(/nhấp vào đây để nhập.*/gi, '')
                .replace(/chưa có nhận xét.*/gi, '')
                .replace(/[\s\u00a0\r\n\t._…\-–—:]+/g, '')
                .trim();
            return cleaned.length === 0;
        }

        async function xuLyYkienGVCN(tenLop) {
            if (!isHomeroomClass(tenLop)) {
                return;
            }

            const lopTrigger = getLopTriggerElement();
            const lopInput = lopTrigger?.closest('td, .x-form-item')?.querySelector('input');
            const currentSelectedLop = lopInput?.value ? lopInput.value.trim() : '';
            const pageTextUpper = (document.body.innerText || '').toUpperCase();
            const targetUpper = tenLop.trim().toUpperCase();

            if (currentSelectedLop && currentSelectedLop.toUpperCase() !== targetUpper && !pageTextUpper.includes(targetUpper)) {
                await sendLog(`⚠️ Cảnh báo: Giao diện hiện tại [${currentSelectedLop}] không khớp với lớp chủ nhiệm [${tenLop}], bỏ qua để tránh ghi nhầm!`);
                return;
            }

            await sendLog(`👑 [Lớp chủ nhiệm] Kiểm tra ô ý kiến GVCN (.ykien_gvcn) cho lớp [${tenLop}]...`);
            await sleep(350);

            const visibleYkienList = Array.from(document.querySelectorAll('p.ykien_gvcn, .ykien_gvcn')).filter(el => el.offsetParent !== null);
            const ykienP = visibleYkienList.length > 0 ? visibleYkienList[visibleYkienList.length - 1] : document.querySelector('p.ykien_gvcn, .ykien_gvcn');
            const ykienText = ykienP ? ykienP.textContent.trim() : '';

            const isPlaceholder = isGvcnPlaceholderText(ykienText);

            if (!isPlaceholder && !config.ghiDeGVCN) {
                await sendLog(`    ℹ️ Ô .ykien_gvcn đã có nội dung ("${ykienText.substring(0, 35)}..."), bỏ qua.`);
                return;
            }

            await sendLog(`    ⚠️ Ô .ykien_gvcn đang trống/chờ, tiến hành nhập ý kiến GVCN...`);

            let editBtn = null;
            for (let attempt = 0; attempt < 20; attempt++) {
                if (await checkStop()) return;
                const candidates = Array.from(document.querySelectorAll(
                    '[onclick*="themYKienGiaovienChunhiem"], [onclick*="themYKienGiaoVienChuNhiem"], [onclick*="YKienGiaovienChunhiem"], [onclick*="ykien_gvcn"]'
                )).filter(el => el.offsetParent !== null);

                if (candidates.length > 0) {
                    editBtn = candidates[candidates.length - 1];
                    break;
                }
                await rawSleep(100);
            }

            if (!editBtn && ykienP && ykienP.offsetParent !== null) {
                editBtn = ykienP.closest('[onclick], a, button') || ykienP.querySelector('[onclick], a, button') || ykienP;
            }

            if (editBtn) {
                simulateMouseClick(editBtn);

                let input = null;
                for (let attempt = 0; attempt < 60; attempt++) {
                    if (await checkStop()) return;
                    const visibleInputs = Array.from(document.querySelectorAll(
                        '[name="ykien_gvcn"], textarea[name*="ykien" i], input[name*="ykien" i]'
                    )).filter(el => el.offsetParent !== null);

                    if (visibleInputs.length > 0) {
                        input = visibleInputs[visibleInputs.length - 1];
                        break;
                    }
                    await rawSleep(100);
                }

                if (input) {
                    const inputContent = pickRandomComment(
                        config.yKienNhanXet,
                        "Nhất trí với ý kiến nhận xét, đánh giá của GVBM."
                    );
                    await setExtValue(input, inputContent);
                    await sendLog(`    ✅ Đã điền nội dung ý kiến GVCN: "${inputContent}"`);

                    await sleep(300);

                    const modalScope = input.closest('.x-window') || document;
                    const saveNodes = Array.from(modalScope.querySelectorAll('button, a, .x-btn, span')).filter(el => {
                        if (el.offsetParent === null) return false;
                        const text = el.textContent ? el.textContent.trim() : '';
                        return text === 'Lưu' || text.endsWith('Lưu') || text === 'Đồng ý' || text === 'Cập nhật';
                    });
                    const saveNode = saveNodes[saveNodes.length - 1];

                    if (saveNode) {
                        const saveBtn = saveNode.closest('.x-btn') || saveNode.closest('button') || saveNode;
                        simulateMouseClick(saveBtn);
                        await clickOkAlert();
                        await waitForLoadingToFinish();
                        stats.gvcnSigned++;
                        await sendLog("    💾 Đã lưu ý kiến GVCN thành công!");
                    } else {
                        await sendLog("    ⚠️ Không tìm thấy nút Lưu cho ý kiến GVCN.");
                    }
                } else {
                    await sendLog("    ❌ Không tìm thấy ô [name='ykien_gvcn'] đang hiển thị. Hủy lưu để tránh ghi đè dữ liệu lỗi.");
                    const closeBtns = Array.from(document.querySelectorAll('.x-tool-close, .x-window-close')).filter(el => el.offsetParent !== null);
                    if (closeBtns.length > 0) simulateMouseClick(closeBtns[closeBtns.length - 1]);
                }
            } else {
                await sendLog("    ⚠️ Không tìm thấy nút mở khung nhập ý kiến GVCN.");
            }
        }

        async function selectXepLoai(tenXepLoai) {
            const inputXepLoai = Array.from(document.querySelectorAll('input')).find(
                el => (el.name === 'xep_loai_id' || el.id?.includes('xep_loai')) && el.offsetParent !== null
            ) || Array.from(document.querySelectorAll('input')).find(
                el => el.name === 'xep_loai_id' || el.id?.includes('xep_loai')
            );
            const trigger = getElementByXPath("//div[contains(@class,'x-form-item')][.//label[normalize-space(.)='Xếp loại']]//div[contains(@class,'x-trigger-index-0') and contains(@class,'x-form-arrow-trigger')]") ||
                (inputXepLoai?.parentElement ? inputXepLoai.parentElement.querySelector('.x-form-arrow-trigger') : null);

            if (trigger) {
                for (let attempt = 1; attempt <= 3; attempt++) {
                    const inputNacDanh = trigger.closest('.x-form-item')?.querySelector('input');
                    if (inputNacDanh) inputNacDanh.readOnly = true;

                    simulateMouseClick(trigger);
                    await rawSleep(100);
                    if (document.activeElement && document.activeElement.tagName === 'INPUT') {
                        document.activeElement.blur();
                    }
                    await sleep(200);

                    const optionItem = getElementByXPath(`//div[contains(@class,'list-ct' ) or contains(@class,'x-boundlist')]//li[@role='option' and contains(@class,'x-boundlist-item') and normalize-space(.)='${tenXepLoai}']`) ||
                        Array.from(document.querySelectorAll('.x-boundlist-item')).find(el => el.offsetParent !== null && el.textContent?.trim() === tenXepLoai);
                    if (optionItem) {
                        simulateMouseClick(optionItem);
                        if (inputNacDanh) inputNacDanh.readOnly = false;
                        await sleep(150);

                        const displayField = trigger.closest('.x-form-item')?.querySelector('input');
                        const displayText = displayField ? displayField.value : '';
                        const currentVal = inputXepLoai ? inputXepLoai.value : '';

                        if (displayText.includes(tenXepLoai) || currentVal.includes(tenXepLoai) || !document.querySelector('.x-boundlist:not([style*="display: none"])')) {
                            break;
                        }
                    } else {
                        if (inputNacDanh) inputNacDanh.readOnly = false;
                    }
                }
            }
        }

        async function fillAllFields(currentLop = '', fixedKTMiengVal = null) {
            const ktVal = fixedKTMiengVal !== null ? fixedKTMiengVal : generateKTMiengValue(currentLop);
            const inputKTMieng = Array.from(document.querySelectorAll('input, textarea')).filter(
                el => (el.name === 'kiem_tra_mieng' || el.id?.includes('kiem_tra_mieng') || el.name?.includes('diem_kt')) && el.offsetParent !== null
            ).pop();
            if (inputKTMieng) {
                await setExtValue(inputKTMieng, ktVal);
                if (config.randomKTMieng && fixedKTMiengVal === null) {
                    await sendLog(`    🎯 Điểm KT miệng [${currentLop}]: "${ktVal}"`);
                }
            }

            let noiDungNhanXetCanDien = pickRandomComment(config.nhanXet, 'Lớp học chú ý');

            const noiDungInputs = Array.from(document.querySelectorAll('[name="noi_dung"], textarea[name="noi_dung"], input[name="noi_dung"]'))
                .filter(el => el.offsetParent !== null);
            const noiDungInput = noiDungInputs[noiDungInputs.length - 1] || document.querySelector('[name="noi_dung"], textarea[name="noi_dung"], input[name="noi_dung"]');

            if (noiDungInput) {
                const textNoiDung = (noiDungInput.value || noiDungInput.textContent || '').trim();

                const normalizeForMatch = (str) => {
                    const base = String(str || '').normalize('NFC').toLowerCase().replace(/\s+/g, ' ').trim();
                    if (!config.dauHieuKhongDau) return base;
                    return base.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd');
                };
                const normNoiDung = normalizeForMatch(textNoiDung);
                const danhSachDauHieu = String(config.dauHieuNhanBiet || 'Kiểm tra')
                    .split(/[,;|\r\n]+/)
                    .map(s => normalizeForMatch(s))
                    .filter(Boolean);

                const coDauHieu = Boolean(normNoiDung) && danhSachDauHieu.some(dh => normNoiDung.includes(dh));

                if (coDauHieu) {
                    noiDungNhanXetCanDien = pickRandomComment(config.nhanXetKiemTra, 'Hoàn thành bài kiểm tra');
                    await sendLog(`    🔍 Ô noi_dung có từ khóa kiểm tra ("${textNoiDung.substring(0, 30)}...") -> Dùng 'Nhận xét kiểm tra': "${noiDungNhanXetCanDien}"`);
                } else {
                    await sendLog(`    ℹ️ Ô noi_dung không có dấu hiệu kiểm tra -> Dùng 'Nhận xét thường': "${noiDungNhanXetCanDien}"`);
                }
            }

            const inputNhanXet = Array.from(document.querySelectorAll('textarea, input')).filter(
                el => (el.name === 'nhan_xet' || el.id?.includes('nhan_xet')) && el.offsetParent !== null
            ).pop();
            if (inputNhanXet) await setExtValue(inputNhanXet, noiDungNhanXetCanDien);

            const inputDiem = Array.from(document.querySelectorAll('input')).filter(
                el => (el.name === 'diem' || el.id?.includes('diem')) && el.offsetParent !== null
            ).pop();
            if (inputDiem) await setExtValue(inputDiem, config.diem);

            await selectXepLoai(config.xepLoai);
        }

        function isDataComplete() {
            const elKTMieng = Array.from(document.querySelectorAll('input, textarea')).filter(
                el => (el.name === 'kiem_tra_mieng' || el.id?.includes('kiem_tra_mieng') || el.name?.includes('diem_kt')) && el.offsetParent !== null
            ).pop();
            const elNhanXet = Array.from(document.querySelectorAll('textarea, input')).filter(
                el => (el.name === 'nhan_xet' || el.id?.includes('nhan_xet')) && el.offsetParent !== null
            ).pop();
            const elDiem = Array.from(document.querySelectorAll('input')).filter(
                el => (el.name === 'diem' || el.id?.includes('diem')) && el.offsetParent !== null
            ).pop();
            return !!(elKTMieng?.value?.trim() && elNhanXet?.value?.trim() && elDiem?.value?.trim());
        }

        await sendLog(`🚀 Bắt đầu quá trình tự động hóa (${runMode === 'STATS_ONLY' ? 'Chế độ: Kiểm tra Thống kê' : 'Chế độ: Ký sổ & GVCN'})...`);

        await ensureSoDauBaiOpened(runMode !== 'STATS_ONLY');
        await sleep(500);

        if (runMode !== 'STATS_ONLY') {
            let allSystemClasses = [];
            if (studentsByClass && Object.keys(studentsByClass).length > 0) {
                allSystemClasses = sapXepDanhSachLop(Object.keys(studentsByClass));
                await sendLog(`⚡ Lấy nhanh ${allSystemClasses.length} lớp từ dữ liệu đã tải (không cần quét combobox).`);
            } else {
                allSystemClasses = await layDanhSachTatCaCacLop();
            }
            let danhSachLopCanChay = [];
            let groupedByClass = {};

            if (signAllKHDH) {
                await sendLog("🌐 Chế độ 'Ký toàn bộ môn theo gợi ý KHDH' đang bật: Sẽ quét toàn bộ tiết chữ đỏ trên tất cả các lớp.");
                if (allSystemClasses.length === 0) {
                    await sendLog("⚠️ Không tìm thấy danh sách lớp nào trên hệ thống.");
                    return;
                }
                danhSachLopCanChay = allSystemClasses;
            } else {
                const rawTasks = storageData.savedTasks || [];
                const danhSachYeuCau = rawTasks.filter(t => t.lop && t.lop.trim() && t.mon && t.mon.trim());

                let expandedTasks = [];
                for (const item of danhSachYeuCau) {
                    if (await checkStop()) return;
                    const queryLop = item.lop.trim().toUpperCase();
                    if (allSystemClasses.length > 0 && queryLop.endsWith('A') && queryLop.length <= 3) {
                        const matchedClasses = allSystemClasses.filter(c => c.toUpperCase().startsWith(queryLop));
                        if (matchedClasses.length > 0) {
                            matchedClasses.forEach(cls => expandedTasks.push({ lop: cls, mon: item.mon.trim() }));
                        } else {
                            expandedTasks.push({ lop: item.lop.trim(), mon: item.mon.trim() });
                        }
                    } else {
                        const exactSys = allSystemClasses.find(c => c.toUpperCase() === queryLop);
                        expandedTasks.push({ lop: exactSys || item.lop.trim(), mon: item.mon.trim() });
                    }
                }

                const danhSachLopTho = Array.from(new Set(expandedTasks.map(t => t.lop)));
                danhSachLopTho.forEach(lop => {
                    groupedByClass[lop] = expandedTasks.filter(t => t.lop === lop).map(t => t.mon);
                });

                for (const cnLop of danhSachLopChuNhiem) {
                    const matchedSysClass = allSystemClasses.find(c => c.toUpperCase() === cnLop) || cnLop;
                    const alreadyInList = danhSachLopTho.some(l => l.toUpperCase() === matchedSysClass.toUpperCase());
                    if (!alreadyInList) {
                        danhSachLopTho.push(matchedSysClass);
                        groupedByClass[matchedSysClass] = [];
                        await sendLog(`📌 Tự động thêm lớp chủ nhiệm [${matchedSysClass}] vào danh sách kiểm tra.`);
                    }
                }

                if (danhSachLopTho.length === 0) {
                    await sendLog("⚠️ Không tìm thấy danh sách yêu cầu cần chạy.");
                    return;
                }

                danhSachLopCanChay = sapXepDanhSachLop(danhSachLopTho);
            }

            const radioGoiY = getElementByXPath("//label[normalize-space(.)='Gợi ý theo KHDH']/preceding-sibling::input");
            if (radioGoiY && !radioGoiY.checked) {
                await sendLog("🔘 Đang chọn radio 'Gợi ý theo KHDH'...");
                for (let attempt = 1; attempt <= 3; attempt++) {
                    simulateMouseClick(radioGoiY);
                    await sleep(150);
                    if (radioGoiY.checked) break;
                }
                await waitForLoadingToFinish();
            }

            const totalClasses = danhSachLopCanChay.length;

            for (let i = 0; i < totalClasses; i++) {
                if (await checkStop()) {
                    await sendLog("🛑 Đã dừng theo yêu cầu người dùng.");
                    break;
                }
                const tenLop = danhSachLopCanChay[i];
                const danhSachMonCuaLop = groupedByClass[tenLop] || [];

                // Tính % tiến độ (dành khoảng 8%->90% cho vòng lặp lớp, 90%->100% cho thống kê)
                const maxClassPct = config.autoCheckThongKe ? 90 : 98;
                const currentPct = Math.round(8 + ((i) / Math.max(1, totalClasses)) * (maxClassPct - 8));
                await updateProgress(i + 1, totalClasses, `Đang xử lý ${i + 1}/${totalClasses} lớp (${tenLop}) - ${currentPct}%`, currentPct);

                const successLop = await chonLop(tenLop);
                if (!successLop) continue;
                stats.classesVisited++;

                if (signAllKHDH || danhSachMonCuaLop.length > 0) {
                    let hasMoreWork = true;
                    let safetyCounter = 0;
                    const rowAttemptCount = new Map();

                    while (hasMoreWork && safetyCounter < 30) {
                        if (await checkStop()) {
                            await sendLog("🛑 Đã dừng theo yêu cầu người dùng.");
                            break;
                        }
                        safetyCounter++;
                        hasMoreWork = false;

                        const allRows = Array.from(document.querySelectorAll('tr'));
                        let targetBtnAdd = null;
                        let matchedSubjectName = '';
                        let currentRowSig = '';

                        for (let rIdx = 0; rIdx < allRows.length; rIdx++) {
                            const row = allRows[rIdx];
                            const cells = row.querySelectorAll('td');
                            if (cells.length === 0) continue;

                            const rowSig = `${rIdx}_${(row.textContent || '').trim().replace(/\s+/g, ' ').substring(0, 50)}`;
                            if ((rowAttemptCount.get(rowSig) || 0) >= 2) continue;

                            const childEls = row.querySelectorAll('*');
                            const isRed = isRedText(row) || Array.from(childEls).some(el => isRedText(el));

                            if (isRed) {
                                const btnAdd = row.querySelector("a[title='Thêm mới'], .x-action-col-icon[title='Thêm mới'], img[src*='add'], span.x-action-col-icon");
                                if (btnAdd && btnAdd.offsetParent !== null) {
                                    if (signAllKHDH) {
                                        targetBtnAdd = btnAdd;
                                        matchedSubjectName = cells[1] ? cells[1].textContent.trim() : (cells[0] ? cells[0].textContent.trim() : 'Tiết chữ đỏ');
                                        currentRowSig = rowSig;
                                        break;
                                    } else {
                                        let targetCell = null;
                                        const foundSubject = danhSachMonCuaLop.find(tenMon => {
                                            const keyword = tenMon.toLowerCase().trim();
                                            return Array.from(cells).some(cell => {
                                                const cellText = (cell.textContent || "").toLowerCase().trim();
                                                if (cellText.includes(keyword)) {
                                                    targetCell = cell;
                                                    return true;
                                                }
                                                return false;
                                            });
                                        });

                                        if (foundSubject && targetCell) {
                                            targetBtnAdd = btnAdd;
                                            matchedSubjectName = foundSubject;
                                            currentRowSig = rowSig;
                                            break;
                                        }
                                    }
                                }
                            }
                        }

                        if (!targetBtnAdd) {
                            await sendLog(`    ℹ️ Không còn môn chữ đỏ nào cần ký cho lớp [${tenLop}].`);
                            break;
                        }

                        hasMoreWork = true;
                        rowAttemptCount.set(currentRowSig, (rowAttemptCount.get(currentRowSig) || 0) + 1);
                        await sendLog(`    ✨ Phát hiện môn chữ đỏ cần nhập: [${matchedSubjectName}]`);
                        simulateMouseClick(targetBtnAdd);

                        const formOpened = await waitForFormToOpen();
                        if (await checkStop()) break;

                        if (!formOpened) {
                            await sendLog(`    ⚠️ Biểu mẫu tiết [${matchedSubjectName}] chưa kịp mở, thử lại...`);
                            continue;
                        }

                        const lessonKTVal = generateKTMiengValue(tenLop);
                        await fillAllFields(tenLop, lessonKTVal);
                        if (config.randomKTMieng) {
                            await sendLog(`    🎯 Điểm KT miệng [${tenLop}]: "${lessonKTVal}"`);
                        }
                        await sleep(150);

                        if (!isDataComplete()) {
                            await fillAllFields(tenLop, lessonKTVal);
                            await sleep(150);
                        }

                        const btnLuuNodes = Array.from(document.querySelectorAll('.x-btn, button, a')).filter(el => {
                            if (el.offsetParent === null) return false;
                            const text = el.textContent ? el.textContent.trim() : '';
                            return text === 'Lưu' || text.endsWith('Lưu');
                        });
                        const btnLuu = btnLuuNodes[btnLuuNodes.length - 1];

                        if (btnLuu) {
                            simulateMouseClick(btnLuu);
                            await clickOkAlert();
                            await waitForLoadingToFinish();
                            stats.lessonsSigned++;
                        } else {
                            const closeBtn = document.querySelector('.x-tool-close');
                            if (closeBtn) simulateMouseClick(closeBtn);
                            continue;
                        }
                    }
                }

                if (!(await checkStop())) {
                    await xuLyYkienGVCN(tenLop);
                }

                const doneClassPct = Math.round(8 + ((i + 1) / Math.max(1, totalClasses)) * (maxClassPct - 8));
                await updateProgress(i + 1, totalClasses, `Đã xong ${i + 1}/${totalClasses} lớp (${tenLop}) - ${doneClassPct}%`, doneClassPct);
            }
        }

        async function moThongKeSoDauBai() {
            await updateProgress(0, 0, "Đang mở Thống kê sổ đầu bài... (92%)", 92);
            await sendLog("📊 Đang tiến hành mở mục 'Thống kê sổ đầu bài'...");

            let thongKeNode = null;
            for (let attempt = 0; attempt < 40; attempt++) {
                if (await checkStop()) return false;
                thongKeNode = Array.from(document.querySelectorAll('*')).find(el => {
                    if (el.offsetParent === null) return false;
                    const text = el.textContent ? el.textContent.trim() : '';
                    return text === 'Thống kê sổ đầu bài';
                });
                if (thongKeNode) break;
                await rawSleep(50);
            }

            if (thongKeNode) {
                simulateMouseClick(thongKeNode);
                await waitForLoadingToFinish();
                await sendLog("✅ Đã mở xong giao diện 'Thống kê sổ đầu bài'!");
            } else {
                await sendLog("⚠️ Không tìm thấy mục 'Thống kê sổ đầu bài'.");
                return false;
            }

            await sleep(500);

            await sendLog("☑️ Đang tích chọn ô 'GV chưa nhập lịch'...");

            const allInputs = Array.from(document.querySelectorAll('input'));
            const chk = allInputs.find(input => {
                const row = input.closest('tr, div.x-form-item, td, span');
                return row && (row.textContent || '').includes('chưa nhập lịch');
            });

            if (chk) {
                if (chk.type === 'checkbox' && !chk.checked) {
                    simulateMouseClick(chk);
                    if (!chk.checked) {
                        chk.checked = true;
                        chk.dispatchEvent(new Event('change', { bubbles: true }));
                    }
                } else if (chk.type !== 'checkbox') {
                    simulateMouseClick(chk);
                }

                await waitForLoadingToFinish();
                await sendLog("✅ Đã tích chọn và tải xong dữ liệu theo checkbox!");
            } else {
                await sendLog("❌ Không tìm thấy ô GV chưa nhập lịch.");
            }

            await sleep(300);
            const freshTDs = Array.from(document.querySelectorAll('td, div, span, label'));

            // 2. CHỌN KHỐI HỌC
            await updateProgress(0, 0, "Đang lọc Khối & Lớp... (96%)", 96);
            await sendLog("📂 Đang mở [Khối học]...");
            let khoiTrigger = null;
            const khoiLabel = freshTDs.find(el => {
                const text = el.textContent ? el.textContent.trim() : '';
                return text === 'Khối học:' && el.children.length === 0;
            });

            if (khoiLabel) {
                let targetCell = khoiLabel.closest('td')?.nextElementSibling || khoiLabel.parentElement;
                if (targetCell) {
                    khoiTrigger = targetCell.querySelector('.x-form-trigger, .x-form-arrow-trigger');
                }
            }

            if (!khoiTrigger) {
                const allTriggers = Array.from(document.querySelectorAll('.x-form-trigger, .x-form-arrow-trigger')).filter(el => el.offsetParent !== null);
                if (allTriggers.length > 0) khoiTrigger = allTriggers[0];
            }

            if (khoiTrigger) {
                const inputNacDanh = khoiTrigger.closest('td, .x-form-item')?.querySelector('input');
                if (inputNacDanh) inputNacDanh.readOnly = true;

                simulateMouseClick(khoiTrigger);
                await rawSleep(100);
                if (document.activeElement && document.activeElement.tagName === 'INPUT') {
                    document.activeElement.blur();
                }
                await sleep(350);

                const boundItemsKhoi = Array.from(document.querySelectorAll('.x-boundlist-item, .x-combo-list-item')).filter(el => el.offsetParent !== null);
                const tatCaKhoi = boundItemsKhoi.find(el => el.textContent.trim().includes('Tất cả'));

                if (tatCaKhoi) {
                    simulateMouseClick(tatCaKhoi);
                    if (inputNacDanh) inputNacDanh.readOnly = false;
                    await waitForLoadingToFinish();
                    await sendLog("✅ Đã chọn Khối học: --- Tất cả ---");
                } else {
                    simulateMouseClick(khoiTrigger);
                    if (inputNacDanh) inputNacDanh.readOnly = false;
                }
            }
            await sleep(300);

            // 3. CHỌN LỚP
            await sendLog("📂 Đang mở [Lớp]...");
            let lopTrigger = null;
            const lopLabel = freshTDs.find(el => {
                const text = el.textContent ? el.textContent.trim() : '';
                return text === 'Lớp:' && el.children.length === 0;
            });

            if (lopLabel) {
                let targetCell = lopLabel.closest('td')?.nextElementSibling || lopLabel.parentElement;
                if (targetCell) {
                    lopTrigger = targetCell.querySelector('.x-form-trigger, .x-form-arrow-trigger');
                }
            }

            if (!lopTrigger) {
                const refreshedTriggers = Array.from(document.querySelectorAll('.x-form-trigger, .x-form-arrow-trigger')).filter(el => el.offsetParent !== null);
                if (refreshedTriggers.length >= 2) {
                    lopTrigger = refreshedTriggers[1];
                }
            }

            if (lopTrigger) {
                const inputNacDanh = lopTrigger.closest('td, .x-form-item')?.querySelector('input');
                if (inputNacDanh) inputNacDanh.readOnly = true;

                simulateMouseClick(lopTrigger);
                await rawSleep(100);
                if (document.activeElement && document.activeElement.tagName === 'INPUT') {
                    document.activeElement.blur();
                }
                await sleep(350);

                const boundItemsLop = Array.from(document.querySelectorAll('.x-boundlist-item, .x-combo-list-item')).filter(el => el.offsetParent !== null);
                const tatCaLop = boundItemsLop.find(el => el.textContent.trim().includes('Tất cả'));

                if (tatCaLop) {
                    simulateMouseClick(tatCaLop);
                    if (inputNacDanh) inputNacDanh.readOnly = false;
                    await waitForLoadingToFinish();
                    await sendLog("✅ Đã chọn Lớp: --- Tất cả ---");
                } else {
                    simulateMouseClick(lopTrigger);
                    if (inputNacDanh) inputNacDanh.readOnly = false;
                }
            }
            await sleep(400);
            return true;
        }

        async function timKiemGiaoVienTrongBang() {
            const tenGiaoVien = config.tenGiaoVien || "Dương Ngọc Tú";
            await sendLog(`🔍 Đang dò tất cả các dòng của '${tenGiaoVien}' trong bảng thống kê...`);

            const rows = Array.from(document.querySelectorAll('tr')).filter(r => r.offsetParent !== null);
            const matchedRows = [];
            const detailList = [];

            for (const row of rows) {
                const cells = Array.from(row.querySelectorAll('td'));
                if (cells.length === 0) continue;

                let hasTeacher = false;
                for (let i = 0; i < cells.length; i++) {
                    const text = cells[i].textContent.trim();
                    if (text.toLowerCase().includes(tenGiaoVien.toLowerCase())) {
                        hasTeacher = true;
                        break;
                    }
                }

                if (hasTeacher) {
                    matchedRows.push(row);
                    const cellTexts = cells.map(c => c.textContent.trim()).filter(Boolean);
                    detailList.push(cellTexts.join(' | '));
                }
            }

            stats.missingLessonsInStats = matchedRows.length;

            if (matchedRows.length > 0) {
                matchedRows.forEach((row, idx) => {
                    row.style.backgroundColor = '#fef08a';
                    row.style.outline = '2px solid #f59e0b';
                    row.style.transition = 'background-color 0.5s';
                    if (idx === 0) {
                        row.scrollIntoView({ behavior: 'instant', block: 'center' });
                    }
                });

                await sendLog(`⚠️ Phát hiện ${matchedRows.length} dòng chưa ký của '${tenGiaoVien}':`);
                for (let idx = 0; idx < detailList.length; idx++) {
                    await sendLog(`   📌 [${idx + 1}] ${detailList[idx]}`);
                }
                return { found: true, count: matchedRows.length, teacher: tenGiaoVien };
            } else {
                await sendLog(`✅ Không tìm thấy tên '${tenGiaoVien}' trong danh sách nợ ký - Hoàn tất 100%!`);
                return { found: false, count: 0, teacher: tenGiaoVien };
            }
        }

        let statsResult = null;
        if (runMode === 'STATS_ONLY' || (config.autoCheckThongKe && !(await checkStop()))) {
            const openedThongKe = await moThongKeSoDauBai();
            if (openedThongKe && !(await checkStop())) {
                statsResult = await timKiemGiaoVienTrongBang();
            }
        }

        const wasStopped = await checkStop();
        if (!wasStopped) {
            await updateProgress(
                stats.classesVisited,
                stats.classesVisited,
                `Hoàn tất 100%! (${stats.classesVisited} lớp | ${stats.lessonsSigned} tiết | ${stats.gvcnSigned} GVCN)`,
                100
            );

            if (runMode === 'STATS_ONLY') {
                await sendLog(`🎉 Hoàn thành kiểm tra Thống kê! (Số dòng chưa ký: ${stats.missingLessonsInStats})`);
            } else {
                await sendLog(`🎉 Hoàn thành! (Đã duyệt ${stats.classesVisited} lớp | Ký ${stats.lessonsSigned} tiết | Ký GVCN ${stats.gvcnSigned} lớp)`);
            }

            if (config.amBaoHoanTat) {
                playCompletionChime(statsResult?.found === true);
            }
        }

        if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
            await new Promise(resolve => chrome.storage.local.set({ isRunning: false }, resolve));
        }

        if (statsResult && !wasStopped) {
            setTimeout(() => {
                if (statsResult.found) {
                    alert(`⚠️ Phát hiện thầy/cô '${statsResult.teacher}' còn ${statsResult.count} dòng chưa ký!\n(Tất cả các dòng đã được bôi vàng và liệt kê chi tiết trong Nhật ký).`);
                } else {
                    alert(`✅ Không tìm thấy tên '${statsResult.teacher}' - Ký sổ hoàn tất 100%!`);
                }
            }, 150);
        }
    } catch (err) {
        console.error("Lỗi thực thi:", err);
        await sendLog(`❌ Đã xảy ra lỗi: ${err.message}`);
    } finally {
        if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
            chrome.storage.local.set({ isRunning: false });
        }
    }
})();
