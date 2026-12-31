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

    // 1. Live config summary line under #configSection summary (Họ tên, Lớp CN, Điểm, Xếp loại, KT — không hiện So khớp không dấu)
    function updateSummary() {
      const el = $('sdbConfigSummary');
      if (!el) return;
      const gv = ($('tenGiaoVien')?.value || '').trim();
      const cn = ($('chuNhiemLop')?.value || '').trim();
      const diem = ($('diem')?.value || '9').trim();
      const xl = ($('xepLoai')?.value || 'Tốt').trim();
      const kt = ($('nhanXetKiemTra')?.value || 'Lớp nghiêm túc').trim();
      const parts = [];
      if (gv) parts.push(`👤 ${gv}`);
      if (cn) parts.push(`CN: ${cn}`);
      parts.push(`Điểm ${diem}`);
      parts.push(xl);
      parts.push(`KT: ${kt.split(';')[0].trim().slice(0, 22)}`);
      el.textContent = parts.join(' • ');
    }

    // 2. Sync master auto-sign toggle (#sdbMasterAutoToggle) + mode dropdown (#sdbAutoModeSelect) + time input (#autoSignAfterTimeInput)
    const masterToggle = $('sdbMasterAutoToggle');
    const masterSub = $('sdbMasterAutoSub');
    const autoLoadChk = $('autoSignOnLoadChk');
    const afterLessonChk = $('autoSignAfterLessonChk');
    const modeSelect = $('sdbAutoModeSelect');
    const timeInput = $('autoSignAfterTimeInput');
    const modeRow = $('sdbAutoModeRow');

    function syncAutoControlsFromHidden() {
      const isAutoOn = Boolean(autoLoadChk?.checked);
      const isAfterLesson = afterLessonChk ? afterLessonChk.checked : true;
      const afterTime = (timeInput?.value || '17:00').trim();

      if (masterToggle && masterToggle.checked !== isAutoOn) {
        masterToggle.checked = isAutoOn;
      }
      if (modeSelect) {
        const expectedMode = isAfterLesson ? 'after_lesson' : 'by_time';
        if (modeSelect.value !== expectedMode) {
          modeSelect.value = expectedMode;
        }
      }
      if (timeInput) {
        timeInput.style.display = isAfterLesson ? 'none' : 'inline-flex';
      }
      const manualRow = tab.querySelector('.sdb-action-inline-row');
      const pvBox = $('sdbPreviewBox');
      if (modeRow) {
        modeRow.style.display = isAutoOn ? 'flex' : 'none';
        modeRow.classList.remove('is-dimmed');
      }
      if (manualRow) {
        manualRow.style.display = isAutoOn ? 'none' : 'flex';
      }
      if (isAutoOn && pvBox) {
        pvBox.style.display = 'none';
      }
      const signBtnNow = $('runApiSignBtn');
      if (signBtnNow && !isAutoOn && !signBtnNow.textContent.includes('Đang ký')) {
        signBtnNow.disabled = false;
        signBtnNow.style.opacity = '1';
      }
      if (masterSub) {
        if (!isAutoOn) {
          masterSub.textContent = 'Đang tắt • Chỉ ký thủ công';
        } else if (isAfterLesson) {
          masterSub.textContent = 'Đang bật • Ký ngay sau tiết dạy';
        } else {
          masterSub.textContent = `Đang bật • Tự ký nốt sau ${afterTime}`;
        }
      }
    }

    if (masterToggle && autoLoadChk) {
      masterToggle.addEventListener('change', () => {
        autoLoadChk.checked = masterToggle.checked;
        autoLoadChk.dispatchEvent(new Event('change', { bubbles: true }));
        syncAutoControlsFromHidden();
      });
    }

    if (modeSelect && afterLessonChk) {
      modeSelect.addEventListener('change', () => {
        const isAfterLesson = modeSelect.value === 'after_lesson';
        afterLessonChk.checked = isAfterLesson;
        afterLessonChk.dispatchEvent(new Event('change', { bubbles: true }));
        syncAutoControlsFromHidden();
      });
    }

    if (timeInput) {
      timeInput.addEventListener('change', syncAutoControlsFromHidden);
      timeInput.addEventListener('input', syncAutoControlsFromHidden);
    }

    // 3. Sync "Hiển thị cả tuần" toggle switch <-> hidden #inlineStatsOnlyToday (inverted)
    const fullWeekToggle = $('sdbShowFullWeekToggle');
    const onlyTodayChk = $('inlineStatsOnlyToday');
    if (fullWeekToggle && onlyTodayChk) {
      fullWeekToggle.checked = !onlyTodayChk.checked;
      fullWeekToggle.addEventListener('change', () => {
        onlyTodayChk.checked = !fullWeekToggle.checked;
        onlyTodayChk.dispatchEvent(new Event('change', { bubbles: true }));
      });
    }

    // 4. Refresh stats icon button
    const refreshStatsBtn = $('sdbRefreshStatsBtn');
    if (refreshStatsBtn) {
      refreshStatsBtn.addEventListener('click', () => {
        if (typeof window.dntAutoLoadSdbStats === 'function') {
          window.dntAutoLoadSdbStats(true);
        } else {
          $('statsBtn')?.click();
        }
      });
    }

    [
      'tenGiaoVien', 'chuNhiemLop', 'diem', 'xepLoai',
      'nhanXet', 'nhanXetKiemTra', 'dauHieuNhanBiet',
      'autoSignAfterTimeInput', 'autoSignAfterLessonChk', 'autoSignOnLoadChk',
    ].forEach((id) => {
      const node = $(id);
      if (node) {
        node.addEventListener('input', () => {
          updateSummary();
          syncAutoControlsFromHidden();
        });
        node.addEventListener('change', () => {
          updateSummary();
          syncAutoControlsFromHidden();
        });
      }
    });

    // Re-sync after panel.js finishes async storage load
    updateSummary();
    syncAutoControlsFromHidden();
    [250, 750, 1600].forEach((ms) => {
      setTimeout(() => {
        updateSummary();
        syncAutoControlsFromHidden();
      }, ms);
    });

    // 5. Quick remark chips (1-tap fill / toggle)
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

    // 6. Dry-run preview (#sdbPreviewBtn -> #sdbPreviewBox)
    const previewBtn = $('sdbPreviewBtn');
    const previewBox = $('sdbPreviewBox');
    if (previewBtn && previewBox) {
      previewBtn.addEventListener('click', () => {
        const isOpen = previewBox.style.display === 'block';
        if (isOpen) {
          previewBox.style.display = 'none';
          return;
        }
        const nxThuong = ($('nhanXet')?.value || 'Lớp học chú ý').split(';')[0].trim();
        const nxKT = ($('nhanXetKiemTra')?.value || 'Lớp nghiêm túc').split(';')[0].trim();
        const kw = $('dauHieuNhanBiet')?.value || 'Kiểm tra';
        const noAccent = Boolean($('dauHieuKhongDau')?.checked);
        const diem = ($('diem')?.value || '9').trim();
        const xl = ($('xepLoai')?.value || 'Tốt').trim();

        // Ưu tiên lấy từ báo cáo Thống kê SĐB hiện có, dự phòng từ bảng ẩn #unsignedAlertsTbody
        let items = [];
        const rep = window.__dntInlineStatsReport;
        if (rep && Array.isArray(rep.myItems) && rep.myItems.length > 0) {
          items = rep.myItems.map((it) => ({
            lop: it.lop || '—',
            tiet: it.tiet || '—',
            mon: it.mon || '—',
          }));
        } else {
          const rows = Array.from(document.querySelectorAll('#unsignedAlertsTbody tr'));
          items = rows
            .filter((tr) => tr.querySelectorAll('td').length >= 6)
            .map((tr) => {
              const tds = Array.from(tr.querySelectorAll('td'));
              return {
                lop: (tds[4]?.textContent || '').trim(),
                tiet: (tds[3]?.textContent || '').trim(),
                mon: (tds[5]?.textContent || '').trim(),
              };
            });
        }

        if (!items.length) {
          previewBox.innerHTML = '<div class="sdb-preview-empty">✅ Hiện không có tiết nào chưa ký để xem trước.</div>';
          previewBox.style.display = 'block';
          return;
        }

        const htmlRows = items.slice(0, 12).map((it) => {
          const isKt = matchTestLesson(it.mon, kw, noAccent);
          const nx = isKt ? nxKT : nxThuong;
          const badge = isKt
            ? '<span class="sdb-pv-badge is-kt">Kiểm tra</span>'
            : '<span class="sdb-pv-badge">Thường</span>';
          return `<div class="sdb-pv-item">
            <div class="sdb-pv-head"><strong>${it.lop} • Tiết ${it.tiet}</strong> ${badge}</div>
            <div class="sdb-pv-sub">${it.mon || '—'}</div>
            <div class="sdb-pv-nx">→ “${nx}” • Điểm ${diem} • ${xl}</div>
          </div>`;
        }).join('');

        const more = items.length > 12
          ? `<div class="sdb-preview-more">… và ${items.length - 12} tiết khác</div>`
          : '';
        previewBox.innerHTML = `<div class="sdb-preview-head">
            <span>👁 Xem trước nhận xét sắp ký (${items.length} tiết)</span>
            <button type="button" class="sdb-pv-close" id="sdbPvCloseBtn">✕</button>
          </div>
          <div class="sdb-pv-list">${htmlRows}</div>${more}`;
        previewBox.style.display = 'block';
        const closeBtn = $('sdbPvCloseBtn');
        if (closeBtn) closeBtn.onclick = () => { previewBox.style.display = 'none'; };
      });
    }

    // 7. Show #stopBtn ONLY while actively running
    const stopBtn = $('stopBtn');
    const progLabel = $('progressLabel');
    const dot = $('runningDot');
    function syncStopVisibility() {
      if (!stopBtn) return;
      const lbl = (progLabel?.textContent || '').toLowerCase();
      const runningByDot = Boolean(dot && (dot.classList.contains('active') || dot.classList.contains('running') || dot.style.display === 'inline-block'));
      const runningByText = /đang|quét|ký\s*\d|xử lý|tiến hành/.test(lbl) && !/sẵn sàng|hoàn tất|xong|đã dừng|lỗi/.test(lbl);
      const isRunning = runningByDot || runningByText;
      stopBtn.classList.toggle('sdb-hidden', !isRunning);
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
