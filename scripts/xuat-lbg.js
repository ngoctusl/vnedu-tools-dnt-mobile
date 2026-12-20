(function() {
    if (window.__dntXuatLBGWatcher) {
        clearInterval(window.__dntXuatLBGWatcher.timer);
        window.__dntXuatLBGWatcher.observer.disconnect();
    }

    const DEFAULT_LBG_CONFIG = {
        autoEnabled: true,
        chucVuBGH: "Phó Hiệu trưởng",
        tenBGH: "Nguyễn Văn Khang",
        chucVuTCM: "Tổ trưởng chuyên môn",
        tenTCM: "Nguyễn Văn Ngọc",
        checkboxes: {
            "Bỏ các các buổi không có tiết": true,
            "Ẩn cột phân môn": false,
            "Hiển thị phần Giáo viên ký": true,
            "Hiển thị phần TCM ký": true,
            "Hiển thị phần Lãnh đạo ký": true,
            "Hiển thị phần nhận xét của Tổ chuyên môn": true,
            "Hiển thị phần nhận xét của Lãnh đạo": true
        }
    };

    let currentConfig = JSON.parse(JSON.stringify(DEFAULT_LBG_CONFIG));
    let activeFormSignature = null;
    let isProcessing = false;

    function mergeConfig(raw) {
        const cfg = raw || {};
        return {
            autoEnabled: cfg.autoEnabled !== false,
            chucVuBGH: cfg.chucVuBGH !== undefined ? cfg.chucVuBGH : DEFAULT_LBG_CONFIG.chucVuBGH,
            tenBGH: cfg.tenBGH !== undefined ? cfg.tenBGH : DEFAULT_LBG_CONFIG.tenBGH,
            chucVuTCM: cfg.chucVuTCM !== undefined ? cfg.chucVuTCM : DEFAULT_LBG_CONFIG.chucVuTCM,
            tenTCM: cfg.tenTCM !== undefined ? cfg.tenTCM : DEFAULT_LBG_CONFIG.tenTCM,
            checkboxes: {
                ...DEFAULT_LBG_CONFIG.checkboxes,
                ...(cfg.checkboxes || {})
            }
        };
    }

    if (typeof chrome !== 'undefined' && chrome.storage && chrome.storage.local) {
        chrome.storage.local.get(['lbgConfig'], (res) => {
            currentConfig = mergeConfig(res.lbgConfig);
            checkAndTrigger();
        });
        chrome.storage.onChanged.addListener((changes, area) => {
            if (area === 'local' && changes.lbgConfig) {
                const wasDisabled = !currentConfig.autoEnabled;
                currentConfig = mergeConfig(changes.lbgConfig.newValue);
                if (wasDisabled && currentConfig.autoEnabled) {
                    activeFormSignature = null;
                    checkAndTrigger();
                }
            }
        });
    }

    function normalizeText(str) {
        return (str || "").replace(/\s+/g, " ").trim();
    }

    function isVisible(el) {
        if (!el) return false;
        const style = window.getComputedStyle(el);
        if (style.display === "none" || style.visibility === "hidden" || parseFloat(style.opacity) === 0) {
            return false;
        }
        const rect = el.getBoundingClientRect();
        return rect.width > 0 && rect.height > 0;
    }

    // Tìm đúng cửa sổ / panel "Xuất lịch báo giảng" đang hiển thị
    function getVisibleExportForm() {
        const headers = Array.from(document.querySelectorAll(".x-window-header-text, .x-panel-header-text, .x-title-text, div, span"))
            .filter(el => normalizeText(el.textContent) === "Xuất lịch báo giảng" && isVisible(el));

        for (const hdr of headers) {
            const win = hdr.closest(".x-window, .x-panel, .x-border-layout-ct, [role='dialog']") || hdr.parentElement?.parentElement;
            if (win && isVisible(win)) {
                const hasInputs = win.querySelectorAll("input").length >= 5;
                if (hasInputs) return win;
            }
        }
        return null;
    }

    function findRowInForm(formEl, labelText) {
        const candidates = Array.from(formEl.querySelectorAll("label, td, div, span"))
            .filter(el => isVisible(el));

        const matches = candidates.filter(el => {
            const txt = normalizeText(el.textContent);
            return txt.includes(labelText) && txt.length <= labelText.length + 25;
        });

        for (const el of matches) {
            const row = el.closest("tr") || el.closest(".x-form-item") || el.closest(".x-field") || el.parentElement;
            if (row && (row.querySelector("input") || row.querySelector("[role='checkbox']"))) {
                return row;
            }
        }
        return null;
    }

    function setAndVerifyInput(formEl, labelText, expectedValue, report) {
        const row = findRowInForm(formEl, labelText);
        if (!row) {
            report.push({ Trường: labelText, Mong_muốn: expectedValue, Thực_tế: "KHÔNG TÌM THẤY", Khớp: "❌" });
            return;
        }

        const inputs = Array.from(row.querySelectorAll("input[type='text'], input:not([type])"))
            .filter(inp => isVisible(inp));
        const input = inputs[0];

        if (!input) {
            report.push({ Trường: labelText, Mong_muốn: expectedValue, Thực_tế: "KHÔNG CÓ Ô INPUT", Khớp: "❌" });
            return;
        }

        for (let attempt = 0; attempt < 2; attempt++) {
            input.focus();
            input.value = expectedValue;
            input.dispatchEvent(new Event("input", { bubbles: true }));
            input.dispatchEvent(new Event("change", { bubbles: true }));
            input.dispatchEvent(new KeyboardEvent("keyup", { bubbles: true }));
            input.blur();

            if (normalizeText(input.value) === normalizeText(expectedValue)) break;
        }

        const actualValue = normalizeText(input.value);
        report.push({
            Trường: labelText,
            Mong_muốn: expectedValue,
            Thực_tế: actualValue || "(Trống)",
            Khớp: actualValue === normalizeText(expectedValue) ? "✅" : "⚠️ Lệch"
        });
    }

    function isCheckboxChecked(row, cbInput) {
        if (cbInput && typeof cbInput.checked === "boolean" && cbInput.type === "checkbox") {
            return cbInput.checked;
        }
        if (row.querySelectorAll(".x-form-cb-checked, .x-grid-checkcolumn-checked, [aria-checked='true']").length > 0) {
            return true;
        }
        return row.innerHTML.includes("x-form-cb-checked") || row.innerHTML.includes('aria-checked="true"');
    }

    function setAndVerifyCheckbox(formEl, labelText, expectedChecked, report) {
        const row = findRowInForm(formEl, labelText);
        if (!row) {
            report.push({ Trường: labelText, Mong_muốn: expectedChecked ? "Tích [x]" : "Bỏ tích [ ]", Thực_tế: "KHÔNG TÌM THẤY", Khớp: "❌" });
            return;
        }

        const cbInput = row.querySelector("input[type='checkbox'], input[type='button'], input");
        const clickable = row.querySelector(".x-form-checkbox, input[type='checkbox'], input[type='button']") || cbInput;

        let current = isCheckboxChecked(row, cbInput);
        if (current !== expectedChecked && clickable) {
            clickable.click();
            current = isCheckboxChecked(row, cbInput);
            if (current !== expectedChecked && cbInput && cbInput !== clickable) {
                cbInput.click();
                current = isCheckboxChecked(row, cbInput);
            }
        }

        report.push({
            Trường: labelText,
            Mong_muốn: expectedChecked ? "Tích [x]" : "Bỏ tích [ ]",
            Thực_tế: current ? "Đang tích [x]" : "Đang bỏ tích [ ]",
            Khớp: current === expectedChecked ? "✅" : "⚠️ Lệch"
        });
    }

    function fillForm(formEl, cfg = currentConfig) {
        if (isProcessing) return { found: true, skipped: true };
        isProcessing = true;

        try {
            const report = [];

            // Giữ nguyên 3 ô ngày mặc định của vnEdu, chỉ điền 4 trường người ký & 7 checkbox
            setAndVerifyInput(formEl, "Chức vụ BGH ký:", cfg.chucVuBGH, report);
            setAndVerifyInput(formEl, "Tên BGH ký:", cfg.tenBGH, report);
            setAndVerifyInput(formEl, "Chức vụ TCM:", cfg.chucVuTCM, report);
            setAndVerifyInput(formEl, "Tên người ký:", cfg.tenTCM, report);

            for (const [label, wantChecked] of Object.entries(cfg.checkboxes)) {
                setAndVerifyCheckbox(formEl, label, Boolean(wantChecked), report);
            }

            console.log("📋 [vnEdu All-in-One] TỰ ĐỘNG ĐIỀN FORM XUẤT LỊCH BÁO GIẢNG:");
            console.table(report);

            const failed = report.filter(item => item.Khớp !== "✅");
            if (failed.length === 0) {
                console.log("🎉 Đã điền và tích chọn khớp 100%!");
            } else {
                console.warn("⚠️ Có mục cần kiểm tra lại:", failed);
            }

            return {
                found: true,
                total: report.length,
                okCount: report.length - failed.length,
                failedCount: failed.length
            };
        } finally {
            setTimeout(() => { isProcessing = false; }, 300);
        }
    }

    function checkAndTrigger() {
        if (!currentConfig.autoEnabled) return;

        const formEl = getVisibleExportForm();
        if (!formEl) {
            activeFormSignature = null;
            return;
        }

        const rect = formEl.getBoundingClientRect();
        const sig = `${formEl.id || "win"}_${Math.round(rect.left)}_${Math.round(rect.top)}_${formEl.querySelectorAll("input").length}`;

        if (sig !== activeFormSignature) {
            activeFormSignature = sig;
            setTimeout(() => {
                if (currentConfig.autoEnabled && isVisible(formEl)) {
                    fillForm(formEl, currentConfig);
                }
            }, 150);
        }
    }

    // Lắng nghe lệnh điền thủ công từ nút "Điền ngay" trong giao diện
    if (typeof chrome !== 'undefined' && chrome.runtime && chrome.runtime.onMessage) {
        chrome.runtime.onMessage.addListener((request, sender, sendResponse) => {
            if (request && request.action === 'FILL_LBG_NOW') {
                chrome.storage.local.get(['lbgConfig'], (res) => {
                    currentConfig = mergeConfig(res.lbgConfig);
                    const formEl = getVisibleExportForm();
                    if (!formEl) {
                        sendResponse({ found: false });
                        return;
                    }
                    const result = fillForm(formEl, currentConfig);
                    sendResponse(result);
                });
                return true;
            }
        });
    }

    function startWatcher() {
        if (!document.body) return;
        const observer = new MutationObserver(() => checkAndTrigger());
        observer.observe(document.body, {
            childList: true,
            subtree: true,
            attributes: true,
            attributeFilter: ["style", "class"]
        });

        const timer = setInterval(checkAndTrigger, 500);
        window.__dntXuatLBGWatcher = { observer, timer };
        checkAndTrigger();
    }

    if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', startWatcher);
    } else {
        startWatcher();
    }
})();
