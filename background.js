chrome.action.onClicked.addListener(async (tab) => {
    if (tab && tab.url && tab.url.includes("vnedu.vn")) {
        try {
            await chrome.scripting.executeScript({
                target: { tabId: tab.id },
                func: toggleVnEduPanel
            });
        } catch (err) {
            console.error("Lỗi bật/tắt bảng nổi:", err);
        }
        return;
    }

    // Không ở tab vnEdu: tìm tab vnEdu đang mở để chuyển thẳng sang và bật bảng nổi
    try {
        const vneduTabs = await chrome.tabs.query({ url: ["https://*.vnedu.vn/*", "http://*.vnedu.vn/*"] });
        if (vneduTabs && vneduTabs.length > 0) {
            const targetTab = vneduTabs.find(t => t.active) || vneduTabs[0];
            if (targetTab.windowId) {
                await chrome.windows.update(targetTab.windowId, { focused: true });
            }
            await chrome.tabs.update(targetTab.id, { active: true });
            try {
                await chrome.scripting.executeScript({
                    target: { tabId: targetTab.id },
                    func: () => {
                        const container = document.getElementById("vnedu-floating-panel-container");
                        if (container) {
                            container.style.display = "block";
                            if (typeof window.__vneduSetBubbleMode === "function") window.__vneduSetBubbleMode(false);
                        } else if (typeof window.__vneduCreateOrShowPanel === "function") {
                            window.__vneduCreateOrShowPanel(false);
                        }
                    }
                });
            } catch (_) {}
            return;
        }
    } catch (_) {}

    // Chưa có tab vnEdu nào đang mở -> tự động mở trang vnEdu
    const saved = await new Promise(r => chrome.storage.local.get(['lastVnEduUrl'], r));
    const targetUrl = (saved?.lastVnEduUrl && /^https?:\/\/[^/]*vnedu\.vn/i.test(saved.lastVnEduUrl))
        ? saved.lastVnEduUrl
        : "https://vnedu.vn/";
    chrome.tabs.create({ url: targetUrl });
});

function resolveTargetTabId(sender, callback) {
    if (sender?.tab?.id && sender.tab.url && sender.tab.url.includes("vnedu.vn")) {
        callback(sender.tab.id);
        return;
    }
    chrome.tabs.query({ active: true, currentWindow: true }, (tabs) => {
        if (tabs[0] && tabs[0].url && tabs[0].url.includes("vnedu.vn")) {
            callback(tabs[0].id);
            return;
        }
        chrome.tabs.query({ currentWindow: true }, (allTabs) => {
            const vneduTab = allTabs.find(t => t.url && t.url.includes("vnedu.vn"));
            callback(vneduTab ? vneduTab.id : null);
        });
    });
}


const BASE_SALARY_FALLBACK = {
    value: 2530000,
    decree: '161/2026/NĐ-CP',
    effectiveFrom: '01/07/2026',
    source: 'Mặc định theo NĐ 161/2026/NĐ-CP'
};

function parseBaseSalaryFromPlainText(rawText) {
    const clean = String(rawText || '')
        .replace(/<script[\s\S]*?<\/script>/gi, ' ')
        .replace(/<style[\s\S]*?<\/style>/gi, ' ')
        .replace(/<[^>]+>/g, ' ')
        .replace(/&nbsp;/gi, ' ')
        .replace(/\s+/g, ' ');
    const sentences = clean.split(/[\n;!?]+|\.\s+/);
    let bestVal = 0;
    let bestDecree = '';
    const proposalRe = /đề\s*xuất|dự\s*kiến|dự\s*thảo|kiến\s*nghị|ước\s*tính|bình\s*quân|tối\s*thiểu\s*vùng|lương\s*hưu/i;
    const decreeRe = /Nghị\s*định\s*(?:số\s*)?(\d+\/20\d{2}\/NĐ-CP)/i;

    for (const s of sentences) {
        if (!/lương\s*cơ\s*sở/i.test(s)) continue;
        if (proposalRe.test(s)) continue;

        const dMatch = s.match(decreeRe);
        const foundHere = [];

        // Dạng 2.530.000 đồng / 2,530,000 VNĐ
        const reFull = /(\d[.,]\d{3}[.,]\d{3})\s*(?:đồng|vnđ|vnd|đ\b)/gi;
        let m;
        while ((m = reFull.exec(s)) !== null) {
            const num = parseInt(m[1].replace(/[.,]/g, ''), 10);
            if (num >= BASE_SALARY_FALLBACK.value && num <= 15000000 && num % 10000 === 0) {
                foundHere.push(num);
            }
        }
        // Dạng 2,53 triệu đồng / 2.53 triệu
        const reMil = /(\d[.,]\d{1,2})\s*triệu(?:\s*(?:đồng|vnđ|vnd))?/gi;
        while ((m = reMil.exec(s)) !== null) {
            const num = Math.round(parseFloat(m[1].replace(',', '.')) * 1000000 / 10000) * 10000;
            if (num >= BASE_SALARY_FALLBACK.value && num <= 15000000 && num % 10000 === 0) {
                foundHere.push(num);
            }
        }

        for (const v of foundHere) {
            if (v > bestVal) {
                bestVal = v;
                bestDecree = dMatch ? dMatch[1] : bestDecree;
            } else if (v === bestVal && dMatch && !bestDecree) {
                bestDecree = dMatch[1];
            }
        }
    }
    if (!bestDecree) {
        const dmAll = clean.match(decreeRe);
        if (dmAll) bestDecree = dmAll[1];
    }
    return bestVal > 0 ? { value: bestVal, decree: bestDecree } : null;
}

async function fetchBaseSalaryOnline(force = false) {
    const CACHE_TTL_MS = 24 * 60 * 60 * 1000;
    if (!force) {
        const cached = await new Promise(r => chrome.storage.local.get(['baseSalaryOnlineCache'], d => r(d.baseSalaryOnlineCache || null)));
        if (cached && cached.value >= BASE_SALARY_FALLBACK.value && (Date.now() - (cached.fetchedAt || 0)) < CACHE_TTL_MS) {
            return { ok: true, fromCache: true, ...cached };
        }
    }

    const sources = [
        {
            name: 'Wikipedia VI',
            url: 'https://vi.wikipedia.org/w/api.php?action=query&prop=extracts&explaintext=1&titles=L%C6%B0%C6%A1ng_c%C6%A1_s%E1%BB%9F&format=json&origin=*',
            isWikiJson: true
        },
        {
            name: 'Cổng TT Chính phủ',
            url: 'https://xaydungchinhsach.chinhphu.vn/tim-kiem.htm?keywords=m%E1%BB%A9c+l%C6%B0%C6%A1ng+c%C6%A1+s%E1%BB%9F'
        },
        {
            name: 'Thư Viện Pháp Luật',
            url: 'https://thuvienphapluat.vn/page/tim-van-ban.aspx?keyword=m%E1%BB%A9c+l%C6%B0%C6%A1ng+c%C6%A1+s%E1%BB%9F&match=True&area=0'
        },
        {
            name: 'LuatVietnam',
            url: 'https://luatvietnam.vn/tim-van-ban.html?keywords=m%E1%BB%A9c+l%C6%B0%C6%A1ng+c%C6%A1+s%E1%BB%9F&SearchOptions=1'
        }
    ];

    let bestResult = null;
    for (const src of sources) {
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 6000);
        try {
            const resp = await fetch(src.url, { signal: controller.signal, cache: 'no-store' });
            clearTimeout(timer);
            if (!resp.ok) continue;
            let text = '';
            if (src.isWikiJson) {
                const j = await resp.json();
                const pages = j?.query?.pages || {};
                text = Object.values(pages).map(p => p?.extract || '').join('\n');
            } else {
                text = await resp.text();
            }
            const parsed = parseBaseSalaryFromPlainText(text);
            if (parsed && parsed.value >= BASE_SALARY_FALLBACK.value) {
                if (!bestResult || parsed.value > bestResult.value) {
                    bestResult = {
                        value: parsed.value,
                        decree: parsed.decree || (parsed.value === BASE_SALARY_FALLBACK.value ? BASE_SALARY_FALLBACK.decree : ''),
                        source: src.name,
                        fetchedAt: Date.now()
                    };
                }
                // Nếu nguồn Chính phủ hoặc Wikipedia đã khớp mức mới nhất, không cần quét thêm quá nhiều
                if (src.name === 'Cổng TT Chính phủ') break;
            }
        } catch (_) {
            clearTimeout(timer);
        }
    }

    const finalData = bestResult || {
        value: BASE_SALARY_FALLBACK.value,
        decree: BASE_SALARY_FALLBACK.decree,
        source: BASE_SALARY_FALLBACK.source,
        fetchedAt: Date.now(),
        fallback: true
    };
    await new Promise(r => chrome.storage.local.set({ baseSalaryOnlineCache: finalData }, r));
    return { ok: true, fromCache: false, ...finalData };
}

chrome.runtime.onMessage.addListener((request, sender, sendResponse) => {
    if (request && request.action === "FETCH_PDF_BASE64") {
        (async () => {
            const url = String(request.url || '').trim();
            if (!url || !/^https?:\/\//i.test(url)) return sendResponse({ ok: false, error: 'URL PDF không hợp lệ' });
            try {
                const resp = await fetch(url, { cache: 'no-store' });
                if (!resp.ok) return sendResponse({ ok: false, error: `HTTP ${resp.status}` });
                const buf = await resp.arrayBuffer();
                const u8 = new Uint8Array(buf);
                let bin = '';
                const CHUNK = 0x8000;
                for (let i = 0; i < u8.length; i += CHUNK) {
                    bin += String.fromCharCode.apply(null, u8.subarray(i, i + CHUNK));
                }
                sendResponse({ ok: true, base64: btoa(bin), size: u8.length });
            } catch (err) {
                sendResponse({ ok: false, error: err?.message || 'Lỗi tải PDF' });
            }
        })();
        return true;
    }

    if (request && request.action === "FETCH_BASE_SALARY_ONLINE") {
        fetchBaseSalaryOnline(request.force === true)
            .then(res => sendResponse(res))
            .catch(err => sendResponse({ ok: false, error: err?.message || 'Lỗi tra cứu lương cơ sở' }));
        return true;
    }

    if (request.action === "START_AUTO") {
        resolveTargetTabId(sender, async (tabId) => {
            if (!tabId) {
                sendResponse({ success: false, error: "Không tìm thấy tab vnEdu đang mở." });
                return;
            }
            try {
                await chrome.scripting.executeScript({
                    target: { tabId },
                    files: ["scripts/auto-sign.js"]
                });
                sendResponse({ success: true });
            } catch (err) {
                console.error("Lỗi tiêm script auto-sign:", err);
                sendResponse({ success: false, error: err.message });
            }
        });
        return true;
    }

    if (request.action === "OPEN_KE_HOACH_THANG") {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) {
                sendResponse({ success: false, error: "Không tìm thấy tab vnEdu đang mở." });
                return;
            }
            chrome.tabs.sendMessage(tabId, { action: "OPEN_KE_HOACH_THANG" }, (res) => {
                if (chrome.runtime.lastError) {
                    sendResponse({ success: false, error: "Hãy tải lại (F5) trang vnEdu sau khi cập nhật tiện ích." });
                } else {
                    sendResponse({ success: true, result: res });
                }
            });
        });
        return true;
    }

    if (request.action === "RUN_SO_KET") {
        resolveTargetTabId(sender, async (tabId) => {
            if (!tabId) {
                sendResponse({ success: false, error: "Không tìm thấy tab vnEdu đang mở." });
                return;
            }
            try {
                const results = await chrome.scripting.executeScript({
                    target: { tabId },
                    files: ["scripts/so-ket-gvcn.js"]
                });
                const res = results && results[0] ? results[0].result : null;
                sendResponse({ success: true, result: res });
            } catch (err) {
                console.error("Lỗi tiêm script so-ket-gvcn:", err);
                sendResponse({ success: false, error: err.message });
            }
        });
        return true;
    }

    if (request && request.action === 'OPEN_OVERTIME_MODAL') {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) return sendResponse({ success: false });
            chrome.tabs.sendMessage(tabId, { action: 'OPEN_OVERTIME_MODAL', payload: request.payload || {} }, (resp) => {
                if (chrome.runtime.lastError) return sendResponse({ success: false });
                sendResponse({ success: !!(resp && resp.ok) });
            });
        });
        return true;
    }

    if (request && request.action === 'STOP_FETCH_SDB') {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) return sendResponse({ success: false });
            chrome.tabs.sendMessage(tabId, { action: 'STOP_FETCH_SDB' }, () => sendResponse({ success: true }));
        });
        return true;
    }

    if (request && request.action === 'FETCH_SDB_SIGNED') {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) {
                sendResponse({ success: false, error: 'Không tìm thấy tab vnEdu đang mở.' });
                return;
            }
            chrome.tabs.sendMessage(tabId, { action: 'FETCH_SDB_SIGNED', options: request.options || {} }, (resp) => {
                if (chrome.runtime.lastError) {
                    sendResponse({ success: false, error: 'Hãy tải lại (F5) trang vnEdu sau khi cập nhật tiện ích.' });
                } else {
                    sendResponse({ success: true, result: resp });
                }
            });
        });
        return true;
    }

    if (request.action === "TRIGGER_SILENT_AUTO_SIGN") {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) { sendResponse({ success: false }); return; }
            chrome.tabs.sendMessage(tabId, { action: "TRIGGER_SILENT_AUTO_SIGN" }, (res) => {
                if (chrome.runtime.lastError) sendResponse({ success: false });
                else sendResponse({ success: true, result: res });
            });
        });
        return true;
    }

    if (request.action === "REFRESH_UNSIGNED_ALERTS") {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) { sendResponse({ success: false, error: "Không tìm thấy tab vnEdu đang mở." }); return; }
            chrome.tabs.sendMessage(tabId, { action: "REFRESH_UNSIGNED_ALERTS" }, (res) => {
                if (chrome.runtime.lastError) sendResponse({ success: false, error: "Hãy F5 lại trang vnEdu." });
                else sendResponse({ success: true, result: res });
            });
        });
        return true;
    }

    if (request.action === "TOGGLE_API_SIGN_MODAL") {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) { sendResponse({ success: false }); return; }
            chrome.tabs.sendMessage(tabId, { action: "TOGGLE_API_SIGN_MODAL" }, (res) => {
                if (chrome.runtime.lastError) sendResponse({ success: false });
                else sendResponse({ success: true, result: res });
            });
        });
        return true;
    }

    if (request.action === "RUN_API_STATS") {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) {
                sendResponse({ success: false, error: "Không tìm thấy tab vnEdu đang mở." });
                return;
            }
            chrome.tabs.sendMessage(tabId, { action: "RUN_API_STATS", weekFilter: request.weekFilter || "CURRENT" }, (res) => {
                if (chrome.runtime.lastError) {
                    sendResponse({ success: false, error: "Hãy tải lại (F5) trang vnEdu sau khi cập nhật tiện ích." });
                } else {
                    sendResponse({ success: true, result: res });
                }
            });
        });
        return true;
    }

    if (request.action === "RUN_API_SIGN") {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) {
                sendResponse({ success: false, error: "Không tìm thấy tab vnEdu đang mở." });
                return;
            }
            chrome.tabs.sendMessage(tabId, { action: "RUN_API_SIGN", weekFilter: request.weekFilter || "CURRENT" }, (res) => {
                if (chrome.runtime.lastError) {
                    sendResponse({ success: false, error: "Hãy tải lại (F5) trang vnEdu sau khi cập nhật tiện ích." });
                } else {
                    sendResponse({ success: true, result: res });
                }
            });
        });
        return true;
    }

    if (request.action === "SYNC_UPGA_FROM_LBG") {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) {
                sendResponse({ success: false, error: "Không tìm thấy tab vnEdu đang mở." });
                return;
            }
            chrome.tabs.sendMessage(tabId, { action: "SYNC_UPGA_FROM_LBG", hocKy: request.hocKy || "1" }, (res) => {
                if (chrome.runtime.lastError) {
                    sendResponse({ success: false, error: "Hãy tải lại (F5) trang vnEdu sau khi cập nhật tiện ích." });
                } else {
                    sendResponse({ success: true, result: res });
                }
            });
        });
        return true;
    }

    if (request.action === "FETCH_BOARDING_MAU3") {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) {
                sendResponse({ success: false, error: "Không tìm thấy tab vnEdu đang mở." });
                return;
            }
            chrome.tabs.sendMessage(tabId, { action: "FETCH_BOARDING_MAU3" }, (res) => {
                if (chrome.runtime.lastError) {
                    sendResponse({ success: false, error: "Hãy tải lại (F5) trang vnEdu sau khi cập nhật tiện ích." });
                } else {
                    sendResponse({ success: true, result: res });
                }
            });
        });
        return true;
    }

    if (request.action === "REFRESH_STUDENTS") {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) {
                sendResponse({ success: false, error: "Không tìm thấy tab vnEdu đang mở." });
                return;
            }
            chrome.tabs.sendMessage(tabId, { action: "REFRESH_STUDENTS" }, (res) => {
                if (chrome.runtime.lastError) {
                    sendResponse({ success: false, error: "Hãy tải lại (F5) trang vnEdu sau khi cập nhật tiện ích." });
                } else {
                    sendResponse({ success: true, result: res });
                }
            });
        });
        return true;
    }

    if (request.action === "REFRESH_LOGIN_INFO") {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) {
                sendResponse({ success: false, error: "Không tìm thấy tab vnEdu đang mở." });
                return;
            }
            chrome.tabs.sendMessage(tabId, { action: "REFRESH_LOGIN_INFO" }, (res) => {
                if (chrome.runtime.lastError) {
                    sendResponse({ success: false, error: "Hãy tải lại (F5) trang vnEdu sau khi cập nhật tiện ích." });
                } else {
                    sendResponse({ success: true, result: res });
                }
            });
        });
        return true;
    }

    if (request.action === "FETCH_KYSO_FOLDERS") {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) {
                sendResponse({ success: false, error: "Không tìm thấy tab vnEdu đang mở." });
                return;
            }
            chrome.tabs.sendMessage(tabId, { action: "FETCH_KYSO_FOLDERS", nodeId: request.nodeId || "0" }, (res) => {
                if (chrome.runtime.lastError) {
                    sendResponse({ success: false, error: "Hãy tải lại (F5) trang vnEdu sau khi cập nhật tiện ích." });
                } else {
                    sendResponse({ success: true, result: res });
                }
            });
        });
        return true;
    }

    if (request.action === "CHECK_LBG_APPROVAL_STATUS") {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) {
                sendResponse({ success: false, error: "Không tìm thấy tab vnEdu đang mở." });
                return;
            }
            chrome.tabs.sendMessage(tabId, { action: "CHECK_LBG_APPROVAL_STATUS", options: request.options || {} }, (res) => {
                if (chrome.runtime.lastError) {
                    sendResponse({ success: false, error: "Hãy tải lại (F5) trang vnEdu sau khi cập nhật tiện ích." });
                } else {
                    sendResponse({ success: true, result: res });
                }
            });
        });
        return true;
    }

    if (request.action === "OPEN_KYSO_FOLDER_FILES") {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) {
                sendResponse({ success: false, error: "Không tìm thấy tab vnEdu đang mở." });
                return;
            }
            chrome.tabs.sendMessage(tabId, { action: "OPEN_KYSO_FOLDER_FILES", options: request.options || {} }, (res) => {
                if (chrome.runtime.lastError) {
                    sendResponse({ success: false, error: "Hãy tải lại (F5) trang vnEdu sau khi cập nhật tiện ích." });
                } else {
                    sendResponse({ success: true, result: res });
                }
            });
        });
        return true;
    }

    if (request.action === "KET_CHUYEN_LBG") {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) {
                sendResponse({ success: false, error: "Không tìm thấy tab vnEdu đang mở." });
                return;
            }
            chrome.tabs.sendMessage(tabId, { action: "KET_CHUYEN_LBG", options: request.options || {} }, (res) => {
                if (chrome.runtime.lastError) {
                    sendResponse({ success: false, error: "Hãy tải lại (F5) trang vnEdu sau khi cập nhật tiện ích." });
                } else {
                    sendResponse({ success: true, result: res });
                }
            });
        });
        return true;
    }

    if (request.action === "FILL_LBG_NOW") {
        resolveTargetTabId(sender, (tabId) => {
            if (!tabId) {
                sendResponse({ success: false, error: "Không tìm thấy tab vnEdu đang mở." });
                return;
            }
            chrome.tabs.sendMessage(tabId, { action: "FILL_LBG_NOW" }, (res) => {
                if (chrome.runtime.lastError) {
                    sendResponse({ success: false, error: "Hãy tải lại (F5) trang vnEdu sau khi cập nhật tiện ích." });
                } else {
                    sendResponse({ success: true, result: res });
                }
            });
        });
        return true;
    }
});

function toggleVnEduPanel() {
    const container = document.getElementById("vnedu-floating-panel-container");
    if (container) {
        if (container.style.display === "none") {
            container.style.display = "block";
            if (typeof window.__vneduSetBubbleMode === "function") {
                window.__vneduSetBubbleMode(false);
            }
        } else if (typeof window.__vneduIsBubbleMode === "function" && window.__vneduIsBubbleMode()) {
            window.__vneduSetBubbleMode(false);
        } else {
            container.style.display = "none";
        }
        return;
    }

    if (typeof window.__vneduCreateOrShowPanel === "function") {
        window.__vneduCreateOrShowPanel(false);
    }
}
