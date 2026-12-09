(function () {
    if (window.__vneduDntSmartCaHelperLoaded) return;
    window.__vneduDntSmartCaHelperLoaded = true;

    const normVn = (s) => String(s || '')
        .normalize('NFD')
        .replace(/[\u0300-\u036f]/g, '')
        .replace(/đ/g, 'd')
        .replace(/Đ/g, 'D')
        .replace(/\s+/g, ' ')
        .trim()
        .toLowerCase();

    const postStatus = (msg, done = false, ok = false) => {
        try {
            window.parent.postMessage({ type: 'VNEDU_DNT_AUTOPLACE_RESULT', msg, done, ok }, '*');
        } catch (_) {}
    };

    const getVisiblePdfCanvases = () => {
        return Array.from(document.querySelectorAll('canvas')).filter(c => {
            const r = c.getBoundingClientRect();
            return r.width > 200 && r.height > 200;
        });
    };

    const getExpectedPageCount = () => {
        const bodyTxt = (document.body?.innerText || '').slice(0, 600);
        const m = bodyTxt.match(/\/\s*(\d{1,3})\b/);
        return m ? parseInt(m[1], 10) : 0;
    };

    const waitForPdfReady = async (maxWaitMs = 15000) => {
        const start = Date.now();
        let lastCount = 0;
        let stableTicks = 0;
        while (Date.now() - start < maxWaitMs) {
            const canvases = getVisiblePdfCanvases();
            const expected = getExpectedPageCount();
            if (canvases.length > 0) {
                if (expected > 0 && canvases.length >= expected) {
                    await new Promise(r => setTimeout(r, 350));
                    return canvases;
                }
                if (canvases.length === lastCount) {
                    stableTicks++;
                    if (stableTicks >= 4) return canvases;
                } else {
                    lastCount = canvases.length;
                    stableTicks = 0;
                }
            }
            await new Promise(r => setTimeout(r, 250));
        }
        return getVisiblePdfCanvases();
    };

    const findLoadedPdfDocOnWindow = () => {
        // Quét biến toàn cục của pdfsignature.js (pdfDoc, __PDF_DOC, _PDF_DOC, v.v.)
        const candidates = ['pdfDoc', '__PDF_DOC', '_PDF_DOC', 'currentPdfDoc', 'myPdfDoc', 'pdfDocument'];
        for (const k of candidates) {
            try {
                const v = window[k];
                if (v && typeof v.getPage === 'function' && v.numPages >= 1) return v;
            } catch (_) {}
        }
        try {
            for (const k of Object.keys(window)) {
                if (/webkit|moz|chrome|performance|location|document|frames|parent|top|self|window/i.test(k)) continue;
                try {
                    const v = window[k];
                    if (v && typeof v === 'object') {
                        if (typeof v.getPage === 'function' && v.numPages >= 1) return v;
                        if (v.pdfDoc && typeof v.pdfDoc.getPage === 'function' && v.pdfDoc.numPages >= 1) return v.pdfDoc;
                        if (v.pdfDocument && typeof v.pdfDocument.getPage === 'function' && v.pdfDocument.numPages >= 1) return v.pdfDocument;
                    }
                } catch (_) {}
            }
        } catch (_) {}
        return null;
    };

    const getPdfDocument = async (pdfUrl, pdfObjUrl, pdfBase64) => {
        const existing = findLoadedPdfDocOnWindow();
        if (existing) {
            console.log('[VnEdu Tools - DNT] Reused loaded pdfDoc from window, pages:', existing.numPages);
            return existing;
        }

        const pdfLib = window.pdfjsLib || window.PDFJS;
        if (!pdfLib || typeof pdfLib.getDocument !== 'function') {
            console.warn('[VnEdu Tools - DNT] pdfjsLib/PDFJS not found on window');
            return null;
        }

        if (pdfBase64) {
            try {
                const bin = atob(pdfBase64);
                const u8 = new Uint8Array(bin.length);
                for (let i = 0; i < bin.length; i++) u8[i] = bin.charCodeAt(i);
                const task = pdfLib.getDocument({ data: u8 });
                const doc = await (task.promise || task);
                if (doc && typeof doc.getPage === 'function') return doc;
            } catch (eB64) {
                console.warn('[VnEdu Tools - DNT] pdfBase64 getDocument failed:', eB64);
            }
        }

        const urlsToTry = [pdfUrl, pdfObjUrl].filter(Boolean);
        for (const u of urlsToTry) {
            try {
                const isSameOrigin = u.startsWith(window.location.origin) || u.startsWith('/');
                if (isSameOrigin) {
                    const resp = await fetch(u, { credentials: 'include' });
                    if (resp.ok) {
                        const buf = await resp.arrayBuffer();
                        const u8 = new Uint8Array(buf);
                        // Kiểm tra header %PDF
                        if (u8.length > 100 && u8[0] === 0x25 && u8[1] === 0x50 && u8[2] === 0x44 && u8[3] === 0x46) {
                            const task = pdfLib.getDocument({ data: u8 });
                            const doc = await (task.promise || task);
                            if (doc && typeof doc.getPage === 'function') return doc;
                        }
                    }
                }
                const task2 = pdfLib.getDocument(u);
                const doc2 = await (task2.promise || task2);
                if (doc2 && typeof doc2.getPage === 'function') return doc2;
            } catch (e) {
                console.warn('[VnEdu Tools - DNT] getDocument attempt failed for', u, e);
            }
        }
        return null;
    };

    const findSignatureCoords = async (teacherName, pdfUrl, pdfObjUrl, pdfBase64) => {
        const targetNorm = normVn(teacherName);
        const targetCompact = targetNorm.replace(/\s+/g, '');
        const targetWords = targetNorm.split(' ').filter(Boolean);
        const lastTwoWords = targetWords.length >= 2 ? targetWords.slice(-2).join(' ') : targetNorm;

        const pdfDoc = await getPdfDocument(pdfUrl, pdfObjUrl, pdfBase64);
        if (!pdfDoc) return null;

        const numPages = pdfDoc.numPages || 1;
        let fallbackGvCol = null;

        for (let pNum = numPages; pNum >= 1; pNum--) {
            try {
                const page = await pdfDoc.getPage(pNum);
                let vp = null;
                try { vp = page.getViewport({ scale: 1 }); } catch (_) {
                    try { vp = page.getViewport(1); } catch (__) {}
                }
                const pageW = vp?.width || 595;
                const pageH = vp?.height || 842;

                const tc = await page.getTextContent();
                const items = (tc?.items || []).filter(it => it && String(it.str || '').trim());

                const lines = [];
                for (const it of items) {
                    const tr = it.transform || [1, 0, 0, 1, 0, 0];
                    const x = Number(tr[4]) || 0;
                    const y = Number(tr[5]) || 0;
                    const w = Number(it.width) || (String(it.str).length * 5);
                    let line = lines.find(ln => Math.abs(ln.y - y) <= 6);
                    if (!line) {
                        line = { y, parts: [] };
                        lines.push(line);
                    }
                    const fontPt = Math.hypot(Number(tr[2]) || 0, Number(tr[3]) || 0) || Math.abs(Number(tr[0]) || 12); line.parts.push({ x, w, fontPt, str: String(it.str) });
                }

                // Duyệt từ dưới lên trên (phần ký tên nằm dưới)
                lines.sort((a, b) => a.y - b.y);
                const debugClusters = [];

                for (const ln of lines) {
                    ln.parts.sort((a, b) => a.x - b.x);
                    const clusters = [];
                    for (const pt of ln.parts) {
                        const last = clusters[clusters.length - 1];
                        if (last && (pt.x - last.endX) <= 50) {
                            last.text += (pt.x - last.endX > 1.5 ? ' ' : '') + pt.str;
                            last.endX = Math.max(last.endX, pt.x + pt.w);
                        } else {
                            clusters.push({ startX: pt.x, endX: pt.x + pt.w, fontPt: pt.fontPt, text: pt.str });
                        }
                    }

                    for (const cl of clusters) {
                        const clNorm = normVn(cl.text);
                        const clCompact = clNorm.replace(/\s+/g, '');
                        if (debugClusters.length < 30) debugClusters.push({ y: Math.round(ln.y), x: Math.round(cl.startX), txt: cl.text });

                        // Ưu tiên 1: Khớp họ tên giáo viên (đầy đủ hoặc 2 chữ cuối)
                        const isNameHit = (targetNorm && (clNorm.includes(targetNorm) || clCompact.includes(targetCompact)))
                            || (lastTwoWords.length >= 5 && clNorm.includes(lastTwoWords) && cl.startX < pageW * 0.45);
                        if (isNameHit) {
                            const centerX = (cl.startX + cl.endX) / 2;
                            const nameWidthPt = Math.max(40, cl.endX - cl.startX);
                            const nameFontPt = Math.max(8, Math.min(20, cl.fontPt || 12));
                            // Đo khoảng trống thực giữa dòng trên gần nhất (thường là "(Ký, ghi rõ họ tên)") và tên GV
                            let nearestAboveY = 0;
                            for (const lnUp of lines) {
                                if (lnUp.y <= ln.y + nameFontPt * 1.2) continue;
                                const sameCol = lnUp.parts.some(p => Math.abs((p.x + p.w / 2) - centerX) <= Math.max(95, nameWidthPt));
                                if (sameCol) {
                                    nearestAboveY = lnUp.y;
                                    break;
                                }
                            }
                            const rawGapPt = nearestAboveY > ln.y ? (nearestAboveY - ln.y - nameFontPt * 1.15) : (nameFontPt * 5.0);
                            const gapPt = Math.max(24, Math.min(140, rawGapPt));
                            const midGapPdfY = ln.y + nameFontPt * 0.82 + gapPt * 0.48;
                            const topY = pageH - midGapPdfY;
                            return {
                                pageIdx: pNum - 1,
                                numPages,
                                pageW,
                                pageH,
                                gapPt,
                                nameWidthPt,
                                nameFontPt,
                                normX: Math.max(0.05, Math.min(0.95, centerX / pageW)),
                                normY: Math.max(0.05, Math.min(0.95, topY / pageH)),
                                matchedText: cl.text,
                                matchType: 'name'
                            };
                        }

                        // Ưu tiên 2 (dự phòng): Khớp nhãn "Giáo viên" ở cột trái (X < 42% trang)
                        if (!fallbackGvCol && /^giao\s*vien$/.test(clNorm) && cl.startX < pageW * 0.42) {
                            const centerX = (cl.startX + cl.endX) / 2;
                            const fontPt = Math.max(8, Math.min(20, cl.fontPt || 12));
                            const gapPt = fontPt * 4.5;
                            const topY = pageH - (ln.y - fontPt * 2.2 - gapPt / 2);
                            fallbackGvCol = {
                                pageIdx: pNum - 1,
                                numPages,
                                pageW,
                                pageH,
                                gapPt,
                                nameWidthPt: Math.max(70, (cl.endX - cl.startX) * 1.6),
                                nameFontPt: fontPt,
                                normX: Math.max(0.05, Math.min(0.95, centerX / pageW)),
                                normY: Math.max(0.05, Math.min(0.95, topY / pageH)),
                                matchedText: cl.text,
                                matchType: 'gv_label'
                            };
                        }
                    }
                }
                if (pNum === numPages) {
                    console.log('[VnEdu Tools - DNT] Last page text clusters (bottom-up):', debugClusters);
                }
            } catch (ePage) {
                console.warn('[VnEdu Tools - DNT] page text parse err:', pNum, ePage);
            }
        }

        return fallbackGvCol;
    };

    const runAutoPlace = async (teacherName, pdfUrl, pdfObjUrl, pdfBase64, clickFinish) => {
        postStatus('⏳ Đang chờ PDF tải hoàn tất...');
        const canvases = await waitForPdfReady(15000);
        if (!canvases.length) {
            postStatus('⚠️ PDF chưa hiển thị xong — hãy bấm "🎯 Tự đặt chữ ký" lại.', true, false);
            return;
        }

        postStatus(`🔍 Đang quét tìm "${teacherName}" trên ${canvases.length} trang PDF...`);
        const hit = await findSignatureCoords(teacherName, pdfUrl, pdfObjUrl, pdfBase64);
        if (!hit) {
            postStatus(`⚠️ Không đọc được chữ trên PDF — hãy Shift+Click tay (xem Console F12 để biết chi tiết).`, true, false);
            return;
        }

        let targetCanvas = canvases[hit.pageIdx];
        if (!targetCanvas && canvases.length === 1 && hit.pageIdx > 0) {
            const nextBtn = document.querySelector('#next, .next-page, button[title*="sau"], a[title*="sau"], img[src*="icon_next"]');
            for (let step = 0; step < hit.pageIdx; step++) {
                if (nextBtn) (nextBtn.closest('button, a') || nextBtn).click();
                await new Promise(r => setTimeout(r, 400));
            }
            targetCanvas = getVisiblePdfCanvases()[0];
        }
        if (!targetCanvas) targetCanvas = canvases[canvases.length - 1];

        targetCanvas.scrollIntoView({ behavior: 'smooth', block: 'center' });
        await new Promise(r => setTimeout(r, 500));

        const rect = targetCanvas.getBoundingClientRect();
        const cx = rect.left + rect.width * hit.normX;
        const cy = rect.top + rect.height * hit.normY;
        const px = cx + (window.scrollX || 0);
        const py = cy + (window.scrollY || 0);

        // Tính toán kích thước ô ký thực tế theo khoảng trống đo được (gapPt) và cỡ chữ/độ rộng tên tìm thấy
        const scaleX = rect.width / (hit.pageW || 595);
        const scaleY = rect.height / (hit.pageH || 842);
        const availGapPx = Math.max(41, Math.round((hit.gapPt || 58) * scaleY * 0.90));
        // Cân giữa hoàn hảo giữa v2.56 và v2.57 (nhỏ hơn v2.57 một chút và nằm thoáng trên dòng tên)
        const desiredPct = Math.max(45, Math.min(85, Math.round((availGapPx / 112) * 100)));

        // Tự chọn nấc % gần nhất trên dropdown "Kích cỡ chữ ký" theo khoảng trống thực tế
        try {
            const selects = Array.from(document.querySelectorAll('select'));
            for (const sel of selects) {
                const opts = Array.from(sel.options || []);
                const parsedOpts = opts.map(o => {
                    const m = (o.textContent || o.value || '').match(/(\d{2,3})\s*%/);
                    return m ? { opt: o, pct: parseInt(m[1], 10) } : null;
                }).filter(Boolean);
                if (parsedOpts.length < 3 || !parsedOpts.some(x => x.pct === 100)) continue;
                let best = parsedOpts[0];
                let bestDiff = Math.abs(best.pct - desiredPct);
                for (const item of parsedOpts) {
                    const d = Math.abs(item.pct - desiredPct);
                    if (d < bestDiff) { best = item; bestDiff = d; }
                }
                if (best && sel.value !== best.opt.value) {
                    sel.value = best.opt.value;
                    sel.dispatchEvent(new Event('change', { bubbles: true }));
                    if (window.jQuery) window.jQuery(sel).trigger('change');
                    await new Promise(r => setTimeout(r, 150));
                }
                break;
            }
        } catch (_) {}

        const getSigEls = () => Array.from(document.querySelectorAll('.ui-draggable, .signature, .sig-box, [id*="signature"], .box-sign, .drag-sign'))
            .filter(el => {
                const r = el.getBoundingClientRect();
                return r.width > 30 && r.height > 20;
            });
        const beforeSigs = new Set(getSigEls());
        const beforeCount = beforeSigs.size;

        const targetEl = document.elementFromPoint(cx, cy) || targetCanvas;

        const baseOpts = {
            bubbles: true, cancelable: true, view: window,
            clientX: cx, clientY: cy, pageX: px, pageY: py,
            shiftKey: true, button: 0, buttons: 1
        };
        targetEl.dispatchEvent(new MouseEvent('mousedown', baseOpts));
        targetEl.dispatchEvent(new MouseEvent('mouseup', baseOpts));
        targetEl.dispatchEvent(new MouseEvent('click', baseOpts));
        await new Promise(r => setTimeout(r, 300));

        if (getSigEls().length <= beforeCount) {
            const dblOpts = { ...baseOpts, shiftKey: false, detail: 2 };
            targetEl.dispatchEvent(new MouseEvent('dblclick', dblOpts));
            await new Promise(r => setTimeout(r, 300));
        }

        if (getSigEls().length <= beforeCount && window.jQuery) {
            try {
                const jqEvt = window.jQuery.Event('dblclick', {
                    clientX: cx, clientY: cy, pageX: px, pageY: py, which: 1
                });
                window.jQuery(targetEl).trigger(jqEvt);
                await new Promise(r => setTimeout(r, 300));
            } catch (_) {}
        }

        const matchedLabel = hit.matchType === 'name' ? `"${teacherName}"` : 'cột "Giáo viên"';
        postStatus(`✅ Đã cuộn & đặt chữ ký tại ${matchedLabel} (Trang ${hit.pageIdx + 1}/${hit.numPages})!`, !clickFinish, true);

        if (clickFinish) {
            await new Promise(r => setTimeout(r, 400));
            const finishBtn = Array.from(document.querySelectorAll('button, a, input[type="button"]'))
                .find(b => /hoàn\s*thành\s*&?\s*ký\s*số/i.test((b.textContent || b.value || '').trim()));
            if (finishBtn && !finishBtn.disabled) {
                postStatus('🚀 Đang gửi lệnh Hoàn thành & Ký số...', true, true);
                finishBtn.click();
            } else {
                postStatus('✅ Đã đặt chữ ký — bấm "Hoàn thành & Ký số" ở góc dưới phải.', true, true);
            }
        }
    };

    window.addEventListener('message', (e) => {
        if (!e.data || e.data.type !== 'VNEDU_DNT_AUTOPLACE_SIG') return;
        runAutoPlace(e.data.teacherName || '', e.data.pdfUrl || '', e.data.pdfObjUrl || '', e.data.pdfBase64 || '', e.data.clickFinish === true);
    });
})();
