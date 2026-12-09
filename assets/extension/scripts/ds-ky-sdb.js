(function() {
    const CONFIG = {
        khoi: "Tất cả",
        lop: "Tất cả",
        tuan: "Tất cả",
        vaiTroKy: "GVBM",
        maxWaitMs: 8000
    };

    if (window.__dntSDBClickOnly) {
        if (window.__dntSDBClickOnly.onClick) {
            document.removeEventListener("click", window.__dntSDBClickOnly.onClick, true);
        }
        if (window.__dntSDBClickOnly.timer) {
            clearInterval(window.__dntSDBClickOnly.timer);
        }
    }

    let featureEnabled = true;
    let speedFactor = 1.0;
    let isApplying = false;
    let lastClickTime = 0;

    function syncFromConfig(cfg) {
        if (!cfg) return;
        featureEnabled = cfg.autoFilterDsSdb !== false;
        const sf = parseFloat(cfg.tocDoChay);
        speedFactor = (!isNaN(sf) && sf > 0) ? sf : 1.0;
    }

    if (typeof chrome !== "undefined" && chrome.storage && chrome.storage.local) {
        chrome.storage.local.get(["savedConfig"], (res) => syncFromConfig(res.savedConfig));
        chrome.storage.onChanged.addListener((changes, area) => {
            if (area === "local" && changes.savedConfig && changes.savedConfig.newValue) {
                syncFromConfig(changes.savedConfig.newValue);
            }
        });
    }

    const sleep = (ms) => new Promise(r => setTimeout(r, Math.round(ms * speedFactor)));
    const rawSleep = (ms) => new Promise(r => setTimeout(r, ms));

    function norm(str) {
        return (str || "").replace(/\s+/g, " ").trim().toLowerCase();
    }

    function isVisible(el) {
        if (!el || el.offsetParent === null) return false;
        const r = el.getBoundingClientRect();
        return r.width > 0 && r.height > 0;
    }

    function isDirectClickOnDanhSachSoDauBai(target) {
        if (!target) return false;
        const candidates = [
            target,
            target.closest(".x-tree-node-text, .x-tab-inner, .x-menu-item-text, a, button, span, div, li, td, tr")
        ].filter(Boolean);

        for (const el of candidates) {
            const txt = norm(el.textContent);
            if (!txt || txt.length > 45) continue;
            if (txt === "danh sách sổ đầu bài" || txt.includes("danh sách sổ đầu bài")) {
                return true;
            }
        }
        return false;
    }

    // Chỉ coi là đang load khi có hộp thông báo tải thực sự đang hiển thị (tránh nhầm lớp phủ nền)
    function isLoadingMaskActive() {
        const msgMasks = document.querySelectorAll(".x-mask-msg, .ext-el-mask-msg");
        for (const m of msgMasks) {
            if (isVisible(m)) return true;
        }
        const loadingTexts = document.querySelectorAll(".x-mask-msg-text, .x-mask div, .x-mask span");
        for (const el of loadingTexts) {
            if (!isVisible(el)) continue;
            const txt = norm(el.textContent);
            if (txt.includes("đang tải") || txt.includes("đang xử lý") || txt.includes("loading") || txt.includes("vui lòng đợi")) {
                return true;
            }
        }
        return false;
    }

    async function waitMaskClear(timeoutMs = 2500) {
        const start = Date.now();
        while (Date.now() - start < timeoutMs) {
            if (!isLoadingMaskActive()) return;
            await rawSleep(60);
        }
    }

    function findComboRow(labelNames) {
        const labelEls = Array.from(document.querySelectorAll("label, .x-form-item-label, td, span"))
            .filter(el => el.offsetParent !== null && el.children.length === 0);

        for (const name of labelNames) {
            const targetNorm = norm(name);
            const matched = labelEls.filter(el => norm(el.textContent).replace(/:$/, "") === targetNorm);

            for (const lbl of matched) {
                const directContainer = lbl.closest("tr, .x-form-item, .x-field");
                if (directContainer && directContainer.querySelector("input")) {
                    return directContainer;
                }

                // Hỗ trợ cả combobox ExtJS có readOnly = true
                const lblRect = lbl.getBoundingClientRect();
                const allInputs = Array.from(document.querySelectorAll("input[type='text'], input:not([type])"))
                    .filter(inp => isVisible(inp) && !inp.disabled);

                const sameRowInputs = allInputs
                    .map(inp => {
                        const r = inp.getBoundingClientRect();
                        const dy = Math.abs((r.top + r.height / 2) - (lblRect.top + lblRect.height / 2));
                        const dx = r.left - lblRect.right;
                        return { inp, dy, dx };
                    })
                    .filter(item => item.dy <= 28 && item.dx >= -15 && item.dx <= 260)
                    .sort((a, b) => (a.dx < 0 ? 9999 : a.dx) - (b.dx < 0 ? 9999 : b.dx));

                if (sameRowInputs.length > 0) {
                    return sameRowInputs[0].inp.closest(".x-form-item, .x-field, td, div") || sameRowInputs[0].inp.parentElement;
                }
            }
        }
        return null;
    }

    // Chờ nhanh màn hình Danh sách sổ đầu bài hiện combobox & hết loading
    async function waitForSoDauBaiReady() {
        const start = Date.now();
        while (Date.now() - start < CONFIG.maxWaitMs) {
            if (!isLoadingMaskActive()) {
                const khoi = findComboRow(["Khối", "Chọn khối"]);
                const lop = findComboRow(["Lớp", "Chọn lớp"]);
                const tuan = findComboRow(["Tuần", "Chọn tuần"]);
                const vaiTro = findComboRow(["Vai trò ký", "Vai trò", "Người ký"]);
                const foundCount = [khoi, lop, tuan, vaiTro].filter(Boolean).length;

                if (foundCount >= 3) {
                    await sleep(120);
                    return { khoiRow: khoi, lopRow: lop, tuanRow: tuan, vaiTroRow: vaiTro };
                }
                if (foundCount >= 2 && Date.now() - start > 600) {
                    await sleep(100);
                    return { khoiRow: khoi, lopRow: lop, tuanRow: tuan, vaiTroRow: vaiTro };
                }
            }
            await rawSleep(100);
        }

        return {
            khoiRow: findComboRow(["Khối", "Chọn khối"]),
            lopRow: findComboRow(["Lớp", "Chọn lớp"]),
            tuanRow: findComboRow(["Tuần", "Chọn tuần"]),
            vaiTroRow: findComboRow(["Vai trò ký", "Vai trò", "Người ký"])
        };
    }

    function getDropdownItems() {
        const selectors = [
            ".x-boundlist:not([style*='display: none']) .x-boundlist-item",
            ".x-boundlist-item",
            ".x-combo-list-item",
            ".x-menu-item-text",
            ".x-menu-item",
            "li[role='option']"
        ];
        return Array.from(document.querySelectorAll(selectors.join(","))).filter(el => isVisible(el));
    }

    function closeOpenDropdowns() {
        document.body.dispatchEvent(new MouseEvent("mousedown", { bubbles: true }));
    }

    async function selectCombo(row, expectedText) {
        if (!row) return { ok: false, actual: "Không tìm thấy ô" };

        const input = Array.from(row.querySelectorAll("input[type='text'], input:not([type])")).find(i => isVisible(i));
        const trigger = row.querySelector(".x-form-trigger, .x-form-arrow-trigger, .x-form-trigger-wrap [class*='trigger'], [class*='arrow']") || input;

        if (!input && !trigger) return { ok: false, actual: "Không có ô chọn" };

        // Nếu đã đúng giá trị rồi thì bỏ qua ngay lập tức
        if (input && norm(input.value) === norm(expectedText)) {
            return { ok: true, actual: input.value };
        }

        if (trigger) {
            trigger.dispatchEvent(new MouseEvent("mousedown", { bubbles: true }));
            trigger.click();
        } else if (input) {
            input.focus();
            input.click();
        }

        return new Promise(resolve => {
            let attempts = 0;
            const poll = setInterval(() => {
                attempts++;
                const items = getDropdownItems();
                const matched = items.find(it => {
                    const txt = norm(it.textContent);
                    return txt === norm(expectedText) || txt.includes(norm(expectedText));
                });

                if (matched) {
                    clearInterval(poll);
                    matched.scrollIntoView({ block: "nearest" });
                    matched.dispatchEvent(new MouseEvent("mousedown", { bubbles: true }));
                    matched.click();

                    setTimeout(() => {
                        if (input) {
                            input.dispatchEvent(new Event("change", { bubbles: true }));
                            input.blur();
                        }
                        const actualVal = input ? input.value : matched.textContent.trim();
                        resolve({
                            ok: norm(actualVal) === norm(expectedText) || norm(actualVal).includes(norm(expectedText)),
                            actual: actualVal || "(Trống)"
                        });
                    }, Math.round(90 * speedFactor));
                } else if (attempts >= 12) {
                    clearInterval(poll);
                    closeOpenDropdowns();

                    const sel = row.querySelector("select");
                    if (sel) {
                        const opt = Array.from(sel.options).find(o => norm(o.textContent).includes(norm(expectedText)));
                        if (opt) {
                            sel.value = opt.value;
                            sel.dispatchEvent(new Event("change", { bubbles: true }));
                        }
                    } else if (input) {
                        input.focus();
                        input.value = expectedText;
                        input.dispatchEvent(new Event("input", { bubbles: true }));
                        input.dispatchEvent(new Event("change", { bubbles: true }));
                        input.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", keyCode: 13, bubbles: true }));
                        input.blur();
                    }

                    setTimeout(() => {
                        const actualVal = sel
                            ? sel.options[sel.selectedIndex]?.textContent?.trim()
                            : (input ? input.value : "");
                        resolve({
                            ok: norm(actualVal).includes(norm(expectedText)),
                            actual: actualVal || "(Trống)"
                        });
                    }, Math.round(90 * speedFactor));
                }
            }, 50);
        });
    }

    async function runOnceOnClick() {
        if (!featureEnabled) return;
        const now = Date.now();
        if (isApplying || (now - lastClickTime < 1200)) return;
        isApplying = true;
        lastClickTime = now;

        try {
            const t0 = performance.now();
            const { khoiRow, lopRow, tuanRow, vaiTroRow } = await waitForSoDauBaiReady();

            const resKhoi = await selectCombo(khoiRow, CONFIG.khoi);
            await sleep(120);
            await waitMaskClear(1500);

            const resLop = await selectCombo(lopRow || findComboRow(["Lớp", "Chọn lớp"]), CONFIG.lop);
            await sleep(120);
            await waitMaskClear(1500);

            const resTuan = await selectCombo(tuanRow || findComboRow(["Tuần", "Chọn tuần"]), CONFIG.tuan);
            await sleep(100);
            await waitMaskClear(1200);

            const resVaiTro = await selectCombo(vaiTroRow || findComboRow(["Vai trò ký", "Vai trò", "Người ký"]), CONFIG.vaiTroKy);

            const elapsed = Math.round(performance.now() - t0);
            console.log(`📘 [VnEdu Tools - DNT] Chọn xong DS SĐB trong ${elapsed}ms:`);
            console.table([
                { Trường: "Khối", Mong_muốn: CONFIG.khoi, Thực_tế: resKhoi.actual, Khớp: resKhoi.ok ? "✅" : "⚠️ Kiểm tra" },
                { Trường: "Lớp", Mong_muốn: CONFIG.lop, Thực_tế: resLop.actual, Khớp: resLop.ok ? "✅" : "⚠️ Kiểm tra" },
                { Trường: "Tuần", Mong_muốn: CONFIG.tuan, Thực_tế: resTuan.actual, Khớp: resTuan.ok ? "✅" : "⚠️ Kiểm tra" },
                { Trường: "Vai trò ký", Mong_muốn: CONFIG.vaiTroKy, Thực_tế: resVaiTro.actual, Khớp: resVaiTro.ok ? "✅" : "⚠️ Kiểm tra" }
            ]);
        } finally {
            isApplying = false;
        }
    }

    function onClick(e) {
        if (!featureEnabled) return;
        if (isDirectClickOnDanhSachSoDauBai(e.target)) {
            runOnceOnClick();
        }
    }

    document.addEventListener("click", onClick, true);
    window.__dntSDBClickOnly = { onClick };
})();
