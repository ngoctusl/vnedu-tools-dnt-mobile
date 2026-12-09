(function() {
    if (window.__vneduUpGaInitialized) return;
    window.__vneduUpGaInitialized = true;

    const SUPPORTED_EXTENSIONS = ['doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'pdf', 'rar', 'zip', 'mp4', 'png', 'jpg'];
    let upGaEnabled = true;
    let globalDragDropInitialized = false;

    if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
        chrome.storage.local.get(['upGaEnabled'], (res) => {
            upGaEnabled = res.upGaEnabled !== false;
            checkAndToggleDropZone();
        });
        chrome.storage.onChanged.addListener((changes, area) => {
            if (area === 'local' && changes.upGaEnabled) {
                upGaEnabled = changes.upGaEnabled.newValue !== false;
                checkAndToggleDropZone();
            }
        });
    }

    function isTargetPage() {
        if (!document.body) return false;
        const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null, false);
        let node;
        while ((node = walker.nextNode())) {
            if (node.nodeValue && node.nodeValue.trim().includes('Quản lý kế hoạch bài dạy: Danh sách giáo án của tôi')) {
                return true;
            }
        }
        return false;
    }

    function checkAndToggleDropZone() {
        const isCorrectPage = upGaEnabled && isTargetPage();
        const existingDropZone = document.getElementById('vnedu-custom-dropzone');

        if (isCorrectPage) {
            if (!existingDropZone) {
                createDropZoneUI();
                initGlobalDragAndDrop();
            }
        } else {
            if (existingDropZone) {
                existingDropZone.remove();
            }
        }
    }

    function handleFileDropOrSelect(file) {
        if (!file) return;

        const fileExtension = file.name.split('.').pop().toLowerCase();

        if (!SUPPORTED_EXTENSIONS.includes(fileExtension)) {
            alert(`Định dạng tệp tin không được hỗ trợ: ${SUPPORTED_EXTENSIONS.join(', ')}.`);
            return;
        }

        const isClicked = clickThemGiaoAnButton();

        if (isClicked) {
            waitForFileInputAndSet(file);
            waitForModalAndFill(file.name, 0);

            if (fileExtension === 'doc' || fileExtension === 'docx') {
                clickConvertToPdfCheckboxExplicitly();
            }
        } else {
            alert('Không tìm thấy nút "Thêm giáo án" trên màn hình hiện tại!');
        }
    }

    function waitForFileInputAndSet(file) {
        let attempts = 0;
        const timer = setInterval(() => {
            attempts++;
            const fileInput = document.querySelector('input[type="file"]');
            if (fileInput || attempts > 25) {
                clearInterval(timer);
                if (fileInput) {
                    const dataTransfer = new DataTransfer();
                    dataTransfer.items.add(file);
                    fileInput.files = dataTransfer.files;
                    fileInput.dispatchEvent(new Event('change', { bubbles: true }));
                    fileInput.dispatchEvent(new Event('input', { bubbles: true }));
                }
            }
        }, 200);
    }

    function waitForModalAndFill(fileName, retryCount) {
        let attempts = 0;
        const timer = setInterval(() => {
            attempts++;
            const nameInput = document.querySelector('input[name="ten_giao_an"]') || document.querySelector('input[name="ten"]');

            if (nameInput || attempts > 25) {
                clearInterval(timer);
                if (nameInput || retryCount < 3) {
                    setTimeout(() => {
                        executeAutoFill(fileName, success => {
                            if (!success && retryCount < 3) {
                                setTimeout(() => waitForModalAndFill(fileName, retryCount + 1), 600);
                            }
                        });
                    }, 100);
                }
            }
        }, 200);
    }

    function isMatch(sub, target) {
        if (!sub || !target) return false;
        sub = sub.toLowerCase().trim();
        target = target.toLowerCase().trim();

        if (sub === target) return true;

        const normSub = sub.normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/đ/g, "d");
        const normTarget = target.normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/đ/g, "d");
        if (normSub === normTarget) return true;

        try {
            const escapedTarget = target.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
            const regex = new RegExp(`\\b${escapedTarget}\\b`, 'i');
            if (regex.test(sub)) return true;
        } catch (e) {}

        if (normSub.includes(normTarget) || normTarget.includes(normSub)) return true;

        const subClean = normSub.replace(/[^a-z0-9]/g, '');
        const targetClean = normTarget.replace(/[^a-z0-9]/g, '');
        if (subClean === targetClean) return true;

        return false;
    }

    // Hàm hỗ trợ tự động tạo chữ viết tắt từ tên môn học/phân môn (VD: Hoạt động trải nghiệm, hướng nghiệp -> HĐTN,HN)
    function generateAbbr(str) {
        if (!str) return "";
        const segments = str.split(',').map(s => s.trim());
        const resultSegments = segments.map(seg => {
            const words = seg.split(/\s+/);
            return words.map(w => {
                const firstChar = w.charAt(0);
                if (firstChar === 'đ' || firstChar === 'Đ') return 'Đ';
                return firstChar.toUpperCase();
            }).join('');
        });
        return resultSegments.join(',');
    }

    function executeAutoFill(fileName, callback) {
        chrome.storage.local.get(['vneduConfig', 'vneduRows'], (data) => {
            const nameWithoutExt = fileName.substring(0, fileName.lastIndexOf('.')) || fileName;

            const tietMatch = nameWithoutExt.match(/tiết\s*([\d\+\-\s]+)/i);
            let startTiet = 1;
            let endTiet = 1;

            if (tietMatch) {
                const tietStr = tietMatch[1].trim();
                if (tietStr.includes('+')) {
                    const parts = tietStr.split('+');
                    startTiet = parseInt(parts[0].trim(), 10) || 1;
                    endTiet = parseInt(parts[1].trim(), 10) || startTiet;
                } else if (tietStr.includes('-')) {
                    const parts = tietStr.split('-');
                    startTiet = parseInt(parts[0].trim(), 10) || 1;
                    endTiet = parseInt(parts[1].trim(), 10) || startTiet;
                } else {
                    startTiet = parseInt(tietStr, 10) || 1;
                    endTiet = startTiet;
                }
            }

            const prefixParts = nameWithoutExt.split(/tiết/i);
            const prefix = prefixParts ? prefixParts[0].trim() : nameWithoutExt;

            const gradeMatch = prefix.match(/\b([6-9]|1[0-2])\b/);
            const khoiNum = gradeMatch ? gradeMatch[1] : "";
            const subjectPart = prefix.replace(khoiNum, "").trim();

            let matchedRow = null;
            let isMatchedByPhanMon = false;
            let matchedByAbbr = false;
            let finalBaseName = "";

            if (data && data.vneduRows && Array.isArray(data.vneduRows)) {
                // 1. Tìm theo tên đầy đủ (Phân môn)
                for (const row of data.vneduRows) {
                    const phanMon = row.phanMon || "";
                    const rowKhoi = (row.khoi || "").trim();
                    const matchKhoi = !khoiNum || rowKhoi === khoiNum;

                    if (matchKhoi && phanMon && isMatch(subjectPart, phanMon)) {
                        matchedRow = row;
                        isMatchedByPhanMon = true;
                        finalBaseName = phanMon;
                        break;
                    }
                }

                // 2. Tìm theo tên đầy đủ (Môn)
                if (!matchedRow) {
                    for (const row of data.vneduRows) {
                        const mon = row.mon || "";
                        const rowKhoi = (row.khoi || "").trim();
                        const matchKhoi = !khoiNum || rowKhoi === khoiNum;

                        if (matchKhoi && mon && isMatch(subjectPart, mon)) {
                            matchedRow = row;
                            isMatchedByPhanMon = false;
                            finalBaseName = mon;
                            break;
                        }
                    }
                }

                // 3. Nếu chưa thấy, thử tìm theo tên viết tắt (Phân môn)
                if (!matchedRow) {
                    for (const row of data.vneduRows) {
                        const phanMon = row.phanMon || "";
                        const rowKhoi = (row.khoi || "").trim();
                        const matchKhoi = !khoiNum || rowKhoi === khoiNum;

                        if (matchKhoi && phanMon) {
                            const abbrPhanMon = generateAbbr(phanMon);
                            if (isMatch(subjectPart, abbrPhanMon) || isMatch(generateAbbr(subjectPart), abbrPhanMon)) {
                                matchedRow = row;
                                isMatchedByPhanMon = true;
                                matchedByAbbr = true;
                                finalBaseName = abbrPhanMon;
                                break;
                            }
                        }
                    }
                }

                // 4. Nếu chưa thấy, thử tìm theo tên viết tắt (Môn)
                if (!matchedRow) {
                    for (const row of data.vneduRows) {
                        const mon = row.mon || "";
                        const rowKhoi = (row.khoi || "").trim();
                        const matchKhoi = !khoiNum || rowKhoi === khoiNum;

                        if (matchKhoi && mon) {
                            const abbrMon = generateAbbr(mon);
                            if (isMatch(subjectPart, abbrMon) || isMatch(generateAbbr(subjectPart), abbrMon)) {
                                matchedRow = row;
                                isMatchedByPhanMon = false;
                                matchedByAbbr = true;
                                finalBaseName = abbrMon;
                                break;
                            }
                        }
                    }
                }

                if (!matchedRow) {
                    matchedRow = data.vneduRows.find(row => (row.phanMon && isMatch(subjectPart, row.phanMon)) || (row.mon && isMatch(subjectPart, row.mon)));
                    if (matchedRow) {
                        isMatchedByPhanMon = Boolean(matchedRow.phanMon && isMatch(subjectPart, matchedRow.phanMon));
                        finalBaseName = isMatchedByPhanMon ? matchedRow.phanMon : matchedRow.mon;
                    }
                }
            }

            const soTietMoiTuan = matchedRow && parseFloat(matchedRow.soTiet) ? parseFloat(matchedRow.soTiet) : 1;
            const doLechTuan = data && data.vneduConfig && data.vneduConfig.doLechTuan ? parseInt(data.vneduConfig.doLechTuan, 10) || 0 : 0;

            const tuTuan = Math.ceil(startTiet / soTietMoiTuan) + doLechTuan;
            const denTuan = Math.ceil(endTiet / soTietMoiTuan) + doLechTuan;

            const config = data && data.vneduConfig ? data.vneduConfig : {};
            const khoiVal = matchedRow && matchedRow.khoi ? matchedRow.khoi : (khoiNum ? khoiNum : '');
            const lopVal = matchedRow && matchedRow.lopDay ? matchedRow.lopDay : '';
            const monVal = matchedRow && matchedRow.mon ? matchedRow.mon : subjectPart;
            const phanMonVal = matchedRow && matchedRow.phanMon ? matchedRow.phanMon : '';

            let baseNameForTitle = finalBaseName || ((isMatchedByPhanMon && phanMonVal) ? phanMonVal : monVal);

            if (!matchedByAbbr && subjectPart && baseNameForTitle && (subjectPart.length < baseNameForTitle.length) && isMatch(subjectPart, baseNameForTitle)) {
                baseNameForTitle = subjectPart;
            }

            const tenGiaoAnFormatted = `${baseNameForTitle.toUpperCase()} ${khoiVal}`.trim();

            const loaiGiaoAnVal = config.loaiGiaoAn ? config.loaiGiaoAn : 'Giáo án điện tử';
            const toChuyenMonVal = config.toChuyenMon ? config.toChuyenMon : '';

            const lopList = lopVal ? lopVal.split(',').map(s => s.trim()).filter(Boolean) : [];

            let step = 0;
            const queue = [
                (cb) => { setExtComponentValue(['ten_giao_an', 'ten'], tenGiaoAnFormatted); cb(); },
                (cb) => { clickComboboxByCoordinates(['loai_giao_an'], loaiGiaoAnVal, cb); },
                (cb) => { clickComboboxByCoordinates(['to_chuyen_mon', 'to_chuyen_mon_id'], toChuyenMonVal, cb); },
                (cb) => { if (khoiVal) { clickComboboxByCoordinates(['khoi_id'], khoiVal, cb); } else { cb(); } },
                (cb) => { selectMultipleClasses(['lop_hoc_id[]', 'lop_hoc_id'], lopList, cb); },
                (cb) => { if (monVal) { clickComboboxByCoordinates(['mon_hoc_id[]', 'mon_hoc_id'], monVal, cb); } else { cb(); } },
                (cb) => { if (phanMonVal) { clickComboboxByCoordinates(['phan_mon_id[]', 'phan_mon_id'], phanMonVal, cb); } else { cb(); } },
                (cb) => { selectWeekCombobox(['tu_tuan_hoc_id', 'tu_tuan', 'tu_tuan_id'], tuTuan, cb); },
                (cb) => { selectWeekCombobox(['den_tuan_hoc_id', 'den_tuan', 'den_tuan_id'], denTuan, cb); },
                (cb) => { setExtComponentValue(['tu_tiet', 'from_time'], startTiet); cb(); },
                (cb) => { setExtComponentValue(['den_tiet', 'to_time'], endTiet); cb(); }
            ];

            function runQueue() {
                if (step < queue.length) {
                    queue[step](() => {
                        step++;
                        setTimeout(runQueue, 50);
                    });
                } else {
                    if (callback) callback(true);
                }
            }
            runQueue();
        });
    }

    function selectWeekCombobox(names, weekNum, onComplete) {
        if (weekNum === undefined || weekNum === null || weekNum === '') {
            if (onComplete) onComplete();
            return;
        }

        const nameList = Array.isArray(names) ? names : [names];
        let inputEl = null;
        let containerEl = null;
        let extComp = null;

        if (typeof window.Ext !== 'undefined' && window.Ext.ComponentQuery) {
            for (const name of nameList) {
                const comps = window.Ext.ComponentQuery.query(`field[name="${name}"]`);
                if (comps && comps.length > 0) {
                    let comp = comps[comps.length - 1];
                    for (const c of comps) {
                        if (c.up('window') && c.up('window').isVisible()) {
                            comp = c;
                            break;
                        }
                    }
                    extComp = comp;
                    if (comp.el && comp.el.dom) {
                        inputEl = comp.el.dom.querySelector('input') || comp.el.dom;
                        containerEl = comp.el.dom;
                    }
                    break;
                }
            }
        }

        if (!inputEl) {
            for (const name of nameList) {
                const escaped = name.replace(/([\[\]])/g, '\\$1');
                const inputs = document.querySelectorAll(`input[name="${escaped}"]`);
                if (inputs.length > 0) {
                    inputEl = inputs[inputs.length - 1];
                    containerEl = inputEl.closest('.x-form-item') || inputEl.closest('.x-form-field-wrap') || inputEl.parentElement;
                    break;
                }
            }
        }

        if (!inputEl) {
            if (onComplete) onComplete();
            return;
        }

        const targetWeekNum = parseInt(weekNum, 10);

        if (extComp && typeof extComp.setValue === 'function') {
            const store = extComp.getStore ? extComp.getStore() : null;
            let matchedRecord = null;

            if (store) {
                store.each(record => {
                    const text = (record.get(extComp.displayField) || '').toString().trim();
                    const digits = text.replace(/\D/g, '');
                    if (digits && parseInt(digits, 10) === targetWeekNum) {
                        matchedRecord = record;
                        return false;
                    }
                });
            }

            if (matchedRecord) {
                extComp.setValue(matchedRecord.get(extComp.valueField));
                if (extComp.fireEvent) {
                    extComp.fireEvent('select', extComp, [matchedRecord]);
                    extComp.fireEvent('change', extComp, extComp.getValue());
                }
                if (onComplete) setTimeout(onComplete, 150);
                return;
            }
        }

        setTimeout(() => {
            const triggerTarget = containerEl ? (containerEl.querySelector('.x-form-trigger') || containerEl.querySelector('input') || inputEl) : inputEl;
            simulateRealClickAtElement(triggerTarget);

            setTimeout(() => {
                let attempts = 0;
                const interval = setInterval(() => {
                    attempts++;
                    const listItems = document.querySelectorAll('.x-boundlist-item');
                    let foundItem = null;

                    for (const item of listItems) {
                        if (item.offsetParent !== null) {
                            const text = (item.textContent || '').trim();
                            const digits = text.replace(/\D/g, '');
                            if (digits && parseInt(digits, 10) === targetWeekNum) {
                                foundItem = item;
                                break;
                            }
                        }
                    }

                    if (foundItem || attempts > 30) {
                        clearInterval(interval);
                        if (foundItem) {
                            simulateRealClickAtElement(foundItem);
                        } else {
                            inputEl.focus();
                            inputEl.value = 'Tuần ' + targetWeekNum;
                            ['input', 'change', 'blur'].forEach(ev => inputEl.dispatchEvent(new Event(ev, { bubbles: true })));
                        }
                        if (onComplete) setTimeout(onComplete, 150);
                    }
                }, 100);
            }, 100);
        }, 100);
    }

    function selectMultipleClasses(names, targetValues, onComplete) {
        let targets = [];
        if (typeof targetValues === 'string') {
            targets = targetValues.split(',').map(s => s.trim()).filter(Boolean);
        } else if (Array.isArray(targetValues)) {
            targetValues.forEach(val => {
                if (typeof val === 'string' && val.includes(',')) {
                    val.split(',').forEach(sub => {
                        const cleaned = sub.trim();
                        if (cleaned) targets.push(cleaned);
                    });
                } else if (val) {
                    targets.push(val.toString().trim());
                }
            });
        }

        if (targets.length === 0) {
            if (onComplete) onComplete();
            return;
        }

        const nameList = Array.isArray(names) ? names : [names];
        let inputEl = null;
        let containerEl = null;
        let extComp = null;

        if (typeof window.Ext !== 'undefined' && window.Ext.ComponentQuery) {
            for (const name of nameList) {
                const comps = window.Ext.ComponentQuery.query(`field[name="${name}"]`);
                if (comps && comps.length > 0) {
                    let comp = comps[comps.length - 1];
                    for (const c of comps) {
                        if (c.up('window') && c.up('window').isVisible()) {
                            comp = c;
                            break;
                        }
                    }
                    extComp = comp;
                    if (comp.el && comp.el.dom) {
                        inputEl = comp.el.dom.querySelector('input') || comp.el.dom;
                        containerEl = comp.el.dom;
                    }
                    break;
                }
            }
        }

        if (!inputEl) {
            for (const name of nameList) {
                const escaped = name.replace(/([\[\]])/g, '\\$1');
                const inputs = document.querySelectorAll(`input[name="${escaped}"]`);
                if (inputs.length > 0) {
                    inputEl = inputs[inputs.length - 1];
                    containerEl = inputEl.closest('.x-form-item') || inputEl.closest('.x-form-field-wrap') || inputEl.parentElement;
                    break;
                }
            }
        }

        if (!inputEl) {
            if (onComplete) onComplete();
            return;
        }

        if (extComp && typeof extComp.expand === 'function') {
            extComp.expand();
        } else {
            const triggerTarget = containerEl ? (containerEl.querySelector('.x-form-trigger') || containerEl.querySelector('input') || inputEl) : inputEl;
            simulateRealClickAtElement(triggerTarget);
        }

        setTimeout(() => {
            let attempts = 0;
            const interval = setInterval(() => {
                attempts++;
                const boundItems = Array.from(document.querySelectorAll('.x-boundlist-item'));

                if (boundItems.length > 0 || attempts > 15) {
                    clearInterval(interval);

                    const itemsToClick = boundItems.filter(item => {
                        const text = (item.textContent || '').trim();
                        const isSelected = item.classList.contains('x-boundlist-selected') || item.getAttribute('aria-selected') === 'true';
                        return targets.some(t => isMatch(text, t)) && !isSelected;
                    });

                    let index = 0;
                    function clickNextClass() {
                        if (index < itemsToClick.length) {
                            simulateRealClickAtElement(itemsToClick[index]);
                            index++;
                            setTimeout(clickNextClass, 50);
                        } else {
                            setTimeout(() => {
                                if (extComp && typeof extComp.collapse === 'function') {
                                    extComp.collapse();
                                } else {
                                    const triggerTarget = containerEl ? (containerEl.querySelector('.x-form-trigger') || containerEl.querySelector('input') || inputEl) : inputEl;
                                    simulateRealClickAtElement(triggerTarget);
                                }
                                if (onComplete) setTimeout(onComplete, 20);
                            }, 30);
                        }
                    }
                    clickNextClass();
                }
            }, 20);
        }, 40);
    }

    function clickComboboxByCoordinates(names, targetValue, onComplete) {
        if (targetValue === undefined || targetValue === null || targetValue === '') {
            if (onComplete) onComplete();
            return;
        }

        const nameList = Array.isArray(names) ? names : [names];
        let inputEl = null;
        let containerEl = null;
        let extComp = null;

        if (typeof window.Ext !== 'undefined' && window.Ext.ComponentQuery) {
            for (const name of nameList) {
                const comps = window.Ext.ComponentQuery.query(`field[name="${name}"]`);
                if (comps && comps.length > 0) {
                    let comp = comps[comps.length - 1];
                    for (const c of comps) {
                        if (c.up('window') && c.up('window').isVisible()) {
                            comp = c;
                            break;
                        }
                    }
                    extComp = comp;
                    if (comp.el && comp.el.dom) {
                        inputEl = comp.el.dom.querySelector('input') || comp.el.dom;
                        containerEl = comp.el.dom;
                    }
                    break;
                }
            }
        }

        if (!inputEl) {
            for (const name of nameList) {
                const escaped = name.replace(/([\[\]])/g, '\\$1');
                const inputs = document.querySelectorAll(`input[name="${escaped}"]`);
                if (inputs.length > 0) {
                    inputEl = inputs[inputs.length - 1];
                    containerEl = inputEl.closest('.x-form-item') || inputEl.closest('.x-form-field-wrap') || inputEl.parentElement;
                    break;
                }
            }
        }

        if (!inputEl) {
            if (onComplete) onComplete();
            return;
        }

        if (extComp && typeof extComp.setValue === 'function') {
            const store = extComp.getStore ? extComp.getStore() : null;
            let matchedRecord = null;
            const targetStr = targetValue.toString().toLowerCase();

            if (store) {
                store.each(record => {
                    const text = (record.get(extComp.displayField) || '').toString().toLowerCase();
                    if (isMatch(text, targetStr)) {
                        matchedRecord = record;
                        return false;
                    }
                });
            }

            if (matchedRecord) {
                extComp.setValue(matchedRecord.get(extComp.valueField));
                if (extComp.fireEvent) {
                    extComp.fireEvent('select', extComp, [matchedRecord]);
                    extComp.fireEvent('change', extComp, extComp.getValue());
                }
                if (onComplete) setTimeout(onComplete, 20);
                return;
            } else {
                extComp.setValue(targetValue);
                if (extComp.fireEvent) {
                    extComp.fireEvent('change', extComp, targetValue);
                }
                if (onComplete) setTimeout(onComplete, 20);
                return;
            }
        }

        const triggerTarget = containerEl ? (containerEl.querySelector('.x-form-trigger') || containerEl.querySelector('input') || inputEl) : inputEl;
        simulateRealClickAtElement(triggerTarget);

        setTimeout(() => {
            let attempts = 0;
            const interval = setInterval(() => {
                attempts++;
                const listItems = document.querySelectorAll('.x-boundlist-item');
                let foundItem = null;
                const targetStr = targetValue.toString();

                for (const item of listItems) {
                    const text = item.textContent || '';
                    if (isMatch(text, targetStr)) {
                        foundItem = item;
                        break;
                    }
                }

                if (foundItem || attempts > 25) {
                    clearInterval(interval);
                    if (foundItem) {
                        simulateRealClickAtElement(foundItem);
                    } else {
                        inputEl.focus();
                        inputEl.value = targetValue;
                        ['input', 'change', 'blur'].forEach(ev => inputEl.dispatchEvent(new Event(ev, { bubbles: true })));
                    }
                    if (onComplete) setTimeout(onComplete, 20);
                }
            }, 100);
        }, 40);
    }

    function setExtComponentValue(names, value) {
        if (value === undefined || value === null || (Array.isArray(value) && value.length === 0)) return false;
        const nameList = Array.isArray(names) ? names : [names];

        if (typeof window.Ext !== 'undefined' && window.Ext.ComponentQuery) {
            for (const name of nameList) {
                const comps = window.Ext.ComponentQuery.query(`field[name="${name}"]`);
                if (comps && comps.length > 0) {
                    let comp = comps[comps.length - 1];
                    for (const c of comps) {
                        if (c.up('window') && c.up('window').isVisible()) {
                            comp = c;
                            break;
                        }
                    }
                    if (comp.setValue) {
                        comp.setValue(value);
                    }
                    if (comp.fireEvent) {
                        try {
                            const val = comp.getValue();
                            if (val !== null && val !== undefined) {
                                comp.fireEvent('change', comp, val);
                            }
                        } catch (err) {}
                    }
                    return true;
                }
            }
        }

        for (const name of nameList) {
            const escaped = name.replace(/([\[\]])/g, '\\$1');
            const inputs = document.querySelectorAll(`input[name="${escaped}"]`);
            const input = inputs[inputs.length - 1];
            if (input) {
                input.focus();
                input.value = Array.isArray(value) ? value.join(', ') : value;
                ['input', 'change', 'blur'].forEach(ev => input.dispatchEvent(new Event(ev, { bubbles: true })));
                return true;
            }
        }
        return false;
    }

    function simulateRealClickAtElement(element) {
        if (!element) return;
        const rect = element.getBoundingClientRect();
        const x = rect.left + rect.width / 2;
        const y = rect.top + rect.height / 2;

        const events = ['mousemove', 'mousedown', 'mouseup', 'click'];
        events.forEach(eventType => {
            const mouseEvt = new MouseEvent(eventType, {
                bubbles: true,
                cancelable: true,
                view: window,
                clientX: x,
                clientY: y,
                button: 0,
                buttons: eventType === 'mousedown' ? 1 : 0
            });
            element.dispatchEvent(mouseEvt);
        });
    }

    function clickConvertToPdfCheckboxExplicitly() {
        let attempts = 0;
        const interval = setInterval(() => {
            attempts++;
            let found = false;

            const allElements = document.querySelectorAll('*');
            for (const el of allElements) {
                if (el.childNodes.length === 1 && el.childNodes[0].nodeType === Node.TEXT_NODE && el.textContent.includes('Chuyển sang PDF')) {
                    const wrap = el.closest('.x-form-cb-wrap') || el.closest('.x-form-item') || el.parentElement;
                    if (wrap) {
                        simulateRealClickAtElement(el);
                        const cb = wrap.querySelector('input[type="checkbox"], input[type="button"]');
                        if (cb) {
                            cb.checked = true;
                            simulateRealClickAtElement(cb);
                            ['mousedown', 'mouseup', 'click', 'change', 'input'].forEach(ev => {
                                cb.dispatchEvent(new Event(ev, { bubbles: true }));
                            });
                        }
                        found = true;
                        break;
                    }
                }
            }

            if (found || attempts >= 40) {
                clearInterval(interval);
            }
        }, 250);
    }

    function initGlobalDragAndDrop() {
        if (globalDragDropInitialized) return;
        globalDragDropInitialized = true;

        window.addEventListener('dragover', (e) => {
            if (!upGaEnabled || !isTargetPage()) return;
            e.preventDefault();
            e.stopPropagation();
        });

        window.addEventListener('drop', (e) => {
            if (!upGaEnabled || !isTargetPage()) return;
            e.preventDefault();
            e.stopPropagation();

            const files = e.dataTransfer.files;
            if (files.length > 0) {
                handleFileDropOrSelect(files[0]);
            }
        });
    }

    function createDropZoneUI() {
        if (document.getElementById('vnedu-custom-dropzone')) return;

        const dropZone = document.createElement('div');
        dropZone.id = 'vnedu-custom-dropzone';
        dropZone.innerHTML = `
            <div style="font-weight: 700; margin-bottom: 4px; color: #1e3a8a; font-size: 13px;">📥 Kéo thả giáo án</div>
            <div style="font-size: 11px; color: #475569; line-height: 1.35;">Thả file bất cứ đâu hoặc bấm vào đây để chọn file</div>
        `;

        Object.assign(dropZone.style, {
            position: 'fixed',
            bottom: '20px',
            right: '20px',
            width: '230px',
            padding: '12px 14px',
            background: 'linear-gradient(135deg, #eff6ff, #ecfdf5)',
            border: '2px dashed #2563eb',
            borderRadius: '10px',
            textAlign: 'center',
            cursor: 'pointer',
            zIndex: '999998',
            boxShadow: '0 8px 20px rgba(37, 99, 235, 0.18)',
            fontFamily: 'system-ui, -apple-system, sans-serif',
            transition: 'transform 0.15s ease, box-shadow 0.15s ease'
        });

        dropZone.addEventListener('mouseenter', () => {
            dropZone.style.transform = 'translateY(-2px)';
            dropZone.style.boxShadow = '0 10px 24px rgba(37, 99, 235, 0.28)';
        });
        dropZone.addEventListener('mouseleave', () => {
            dropZone.style.transform = 'translateY(0)';
            dropZone.style.boxShadow = '0 8px 20px rgba(37, 99, 235, 0.18)';
        });

        dropZone.addEventListener('click', () => {
            const fileInput = document.createElement('input');
            fileInput.type = 'file';
            fileInput.accept = SUPPORTED_EXTENSIONS.map(ext => '.' + ext).join(',');
            fileInput.style.display = 'none';
            document.body.appendChild(fileInput);
            fileInput.onchange = (e) => {
                if (e.target.files.length > 0) handleFileDropOrSelect(e.target.files[0]);
                fileInput.remove();
            };
            fileInput.click();
        });

        document.body.appendChild(dropZone);
    }

    function clickThemGiaoAnButton() {
        const target = Array.from(document.querySelectorAll('span, div, a, button'))
            .find(el => el.textContent && el.textContent.trim() === 'Thêm giáo án' && el.offsetParent !== null);
        if (target) {
            simulateRealClickAtElement(target);
            return true;
        }
        return false;
    }

    setInterval(checkAndToggleDropZone, 1000);
})();
