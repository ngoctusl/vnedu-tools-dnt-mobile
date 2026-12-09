(() => {
    const btn = document.getElementById('copyBtn');
    let excelHtml = '';
    let pngBlob = null;

    function dataUrlToBlob(dataUrl) {
        if (!dataUrl || !dataUrl.startsWith('data:')) return null;
        const parts = dataUrl.split(',');
        const mime = (parts[0].match(/:(.*?);/) || [])[1] || 'image/png';
        const bin = atob(parts[1] || '');
        const u8 = new Uint8Array(bin.length);
        for (let i = 0; i < bin.length; i++) u8[i] = bin.charCodeAt(i);
        return new Blob([u8], { type: mime });
    }

    window.addEventListener('message', (ev) => {
        if (ev.data && ev.data.type === 'SET_OT_COPY_PAYLOAD') {
            excelHtml = ev.data.excelHtml || '';
            pngBlob = ev.data.pngDataUrl ? dataUrlToBlob(ev.data.pngDataUrl) : null;
        }
    });

    if (window.parent && window.parent !== window) {
        window.parent.postMessage({ type: 'OT_COPY_BTN_READY' }, '*');
    }

    btn.addEventListener('click', async () => {
        if (!excelHtml) {
            btn.textContent = '⏳ Đang chuẩn bị...';
            setTimeout(() => { btn.textContent = '📋 Copy vào Excel'; }, 1200);
            return;
        }
        let copied = false;
        let copiedDual = false;
        try {
            if (navigator.clipboard && typeof navigator.clipboard.write === 'function' && typeof ClipboardItem !== 'undefined') {
                const itemData = {
                    'text/html': new Blob([excelHtml], { type: 'text/html' })
                };
                if (pngBlob) {
                    itemData['image/png'] = pngBlob;
                    copiedDual = true;
                }
                await navigator.clipboard.write([new ClipboardItem(itemData)]);
                copied = true;
            }
        } catch (err) {
            console.warn('⚠️ [VnEdu Tools - DNT] copy-btn ClipboardItem lỗi:', err);
            copied = false;
            copiedDual = false;
        }

        if (!copied) {
            try {
                const host = document.createElement('div');
                host.style.cssText = 'position:fixed;left:-99999px;top:0;opacity:0;background:#fff;';
                host.innerHTML = excelHtml;
                document.body.appendChild(host);
                const range = document.createRange();
                range.selectNodeContents(host);
                const sel = window.getSelection();
                sel.removeAllRanges();
                sel.addRange(range);
                copied = document.execCommand('copy');
                sel.removeAllRanges();
                host.remove();
            } catch (_) {}
        }

        if (copied) {
            btn.textContent = copiedDual ? '✅ Đã copy (Excel & Ảnh)!' : '✅ Đã copy!';
            setTimeout(() => { btn.textContent = '📋 Copy vào Excel'; }, 2000);
        } else {
            btn.textContent = '❌ Lỗi copy!';
            setTimeout(() => { btn.textContent = '📋 Copy vào Excel'; }, 1800);
        }
    });
})();
