(function () {
  'use strict';

  function stripVn(str) {
    return String(str || '')
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .replace(/đ/g, 'd')
      .replace(/Đ/g, 'D')
      .toLowerCase()
      .trim();
  }

  function matchTestLesson(text, rawKw, accentInsensitive) {
    const kws = String(rawKw || '')
      .split(/[,;|\r\n]+/)
      .map((s) => s.trim())
      .filter(Boolean);
    if (!kws.length) return false;
    const hay = accentInsensitive ? stripVn(text) : String(text || '').toLowerCase();
    return kws.some((kw) => {
      const needle = accentInsensitive ? stripVn(kw) : kw.toLowerCase();
      return needle && hay.includes(needle);
    });
  }

  function init() {
    const tab = document.getElementById('tab-autosign');
    if (!tab) return;

    const $ = (id) => document.getElementById(id);

    // 1. Live config summary line under #configSection summary
    function updateSummary() {
      const el = $('sdbConfigSummary');
      if (!el) return;
      const diem = ($('diem')?.value || '9').trim();
      const xl = ($('xepLoai')?.value || 'Tốt').trim();
      const kt = ($('nhanXetKiemTra')?.value || 'Lớp nghiêm túc').trim();
      const afterTime = ($('autoSignAfterTimeInput')?.value || '17:00').trim();
      const autoOn = $('autoSignOnLoadChk')?.checked || $('autoSignAfterLessonChk')?.checked;
      const noAccent = $('dauHieuKhongDau')?.checked;
      const parts = [
        `Điểm ${diem}`,
        xl,
        `KT: ${kt.split(';')[0].trim().slice(0, 20)}`,
        noAccent ? 'So khớp không dấu' : 'So khớp có dấu',
        autoOn ? `Tự ký sau ${afterTime}` : 'Ký thủ công',
      ];
      el.textContent = parts.join(' • ');
    }

    [
      'diem', 'xepLoai', 'nhanXet', 'nhanXetKiemTra',
      'dauHieuNhanBiet', 'dauHieuKhongDau',
      'autoSignAfterTimeInput', 'autoSignAfterLessonChk', 'autoSignOnLoadChk',
    ].forEach((id) => {
      const node = $(id);
      if (node) {
        node.addEventListener('input', updateSummary);
        node.addEventListener('change', updateSummary);
      }
    });
    updateSummary();

    // 2. Quick remark chips (1-tap fill / toggle)
    document.querySelectorAll('.sdb-chip-btn[data-target]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const targetId = btn.getAttribute('data-target');
        const phrase = btn.getAttribute('data-phrase') || '';
        const input = $(targetId);
        if (!input || !phrase) return;
        const cur = input.value.trim();
        if (!cur) {
          input.value = phrase;
        } else {
          const items = cur.split(';').map((s) => s.trim()).filter(Boolean);
          if (!items.some((x) => x.toLowerCase() === phrase.toLowerCase())) {
            items.push(phrase);
            input.value = items.join('; ');
          } else {
            input.value = items.length > 1
              ? items.filter((x) => x.toLowerCase() !== phrase.toLowerCase()).join('; ')
              : phrase;
          }
        }
        input.dispatchEvent(new Event('input', { bubbles: true }));
        input.dispatchEvent(new Event('change', { bubbles: true }));
        updateSummary();
      });
    });

    // 3. Quick week selector pills synced to #autoSignKhdhWeekSelect
    const weekSelect = $('autoSignKhdhWeekSelect');
    const pillBar = $('sdbWeekPills');
    if (weekSelect && pillBar) {
      const syncPills = () => {
        const val = weekSelect.value;
        pillBar.querySelectorAll('.sdb-week-pill').forEach((p) => {
          p.classList.toggle('is-active', p.getAttribute('data-week') === val);
        });
      };
      pillBar.querySelectorAll('.sdb-week-pill').forEach((p) => {
        p.addEventListener('click', () => {
          const val = p.getAttribute('data-week');
          if (!val) return;
          weekSelect.value = val;
          weekSelect.dispatchEvent(new Event('change', { bubbles: true }));
          syncPills();
        });
      });
      weekSelect.addEventListener('change', syncPills);
      syncPills();
    }

    // 4. Dry-run preview (#sdbPreviewBtn -> #sdbPreviewBox)
    const previewBtn = $('sdbPreviewBtn');
    const previewBox = $('sdbPreviewBox');
    if (previewBtn && previewBox) {
      previewBtn.addEventListener('click', () => {
        const isOpen = previewBox.style.display === 'block';
        if (isOpen) {
          previewBox.style.display = 'none';
          return;
        }
        const rows = Array.from(document.querySelectorAll('#unsignedAlertsTbody tr'));
        const validRows = rows.filter((tr) => tr.querySelectorAll('td').length >= 6);
        const nxThuong = ($('nhanXet')?.value || 'Lớp học chú ý').split(';')[0].trim();
        const nxKT = ($('nhanXetKiemTra')?.value || 'Lớp nghiêm túc').split(';')[0].trim();
        const kw = $('dauHieuNhanBiet')?.value || 'Kiểm tra';
        const noAccent = Boolean($('dauHieuKhongDau')?.checked);
        const diem = ($('diem')?.value || '9').trim();
        const xl = ($('xepLoai')?.value || 'Tốt').trim();

        if (!validRows.length) {
          previewBox.innerHTML = '<div class="sdb-preview-empty">✅ Hiện không có tiết nào chưa ký trong danh sách để xem trước.</div>';
          previewBox.style.display = 'block';
          return;
        }

        const htmlRows = validRows.slice(0, 12).map((tr) => {
          const tds = Array.from(tr.querySelectorAll('td'));
          const lop = (tds[4]?.textContent || '').trim();
          const mon = (tds[5]?.textContent || '').trim();
          const tiet = (tds[3]?.textContent || '').trim();
          const isKt = matchTestLesson(mon, kw, noAccent);
          const nx = isKt ? nxKT : nxThuong;
          const badge = isKt
            ? '<span class="sdb-pv-badge is-kt">Kiểm tra</span>'
            : '<span class="sdb-pv-badge">Thường</span>';
          return `<div class="sdb-pv-item">
            <div class="sdb-pv-head"><strong>${lop} • Tiết ${tiet}</strong> ${badge}</div>
            <div class="sdb-pv-sub">${mon || '—'}</div>
            <div class="sdb-pv-nx">→ “${nx}” • Điểm ${diem} • ${xl}</div>
          </div>`;
        }).join('');

        const more = validRows.length > 12
          ? `<div class="sdb-preview-more">… và ${validRows.length - 12} tiết khác</div>`
          : '';
        previewBox.innerHTML = `<div class="sdb-preview-head">
            <span>👁 Xem trước nhận xét sắp ký (${validRows.length} tiết)</span>
            <button type="button" class="sdb-pv-close" id="sdbPvCloseBtn">✕</button>
          </div>
          <div class="sdb-pv-list">${htmlRows}</div>${more}`;
        previewBox.style.display = 'block';
        const closeBtn = $('sdbPvCloseBtn');
        if (closeBtn) closeBtn.onclick = () => { previewBox.style.display = 'none'; };
      });
    }

    // 5. Show #stopBtn ONLY while actively running
    const stopBtn = $('stopBtn');
    const progLabel = $('progressLabel');
    const dot = $('runningDot');
    const subRow = stopBtn?.closest('.sdb-action-subrow');
    function syncStopVisibility() {
      if (!stopBtn) return;
      const lbl = (progLabel?.textContent || '').toLowerCase();
      const runningByDot = Boolean(dot && (dot.classList.contains('active') || dot.classList.contains('running') || dot.style.display === 'inline-block'));
      const runningByText = /đang|quét|ký\s*\d|xử lý|tiến hành/.test(lbl) && !/sẵn sàng|hoàn tất|xong|đã dừng|lỗi/.test(lbl);
      const isRunning = runningByDot || runningByText;
      stopBtn.classList.toggle('sdb-hidden', !isRunning);
      if (subRow) subRow.classList.toggle('is-running', isRunning);
    }
    syncStopVisibility();
    if (progLabel) {
      new MutationObserver(syncStopVisibility).observe(progLabel, { childList: true, characterData: true, subtree: true });
    }
    if (dot) {
      new MutationObserver(syncStopVisibility).observe(dot, { attributes: true, attributeFilter: ['class', 'style'] });
    }
    const signBtn = $('runApiSignBtn');
    if (signBtn) {
      signBtn.addEventListener('click', () => setTimeout(syncStopVisibility, 120));
    }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
