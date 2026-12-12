(function () {
  if (window.__dntVneduAppUiInstalled) return;
  window.__dntVneduAppUiInstalled = true;

  var isSso = /user\.vnedu\.vn/i.test(window.location.href || '');
  document.documentElement.classList.toggle('dnt-vnedu-sso', isSso);
  document.documentElement.classList.toggle('dnt-vnedu-workspace', !isSso);

  // 1. Viewport 980px giúp toàn bộ cửa sổ ExtJS hiển thị đầy đủ cột/nút không bị vỡ;
  // còn màn hình chính App (#x-shortcuts + home bar) được phóng kích thước tương ứng để to rõ như app native.
  var meta = document.querySelector('meta[name="viewport"]');
  if (!meta) {
    meta = document.createElement('meta');
    meta.name = 'viewport';
    (document.head || document.documentElement).appendChild(meta);
  }
  if (isSso) {
    meta.setAttribute('content', 'width=device-width, initial-scale=1.0, minimum-scale=0.8, maximum-scale=3.0, user-scalable=yes');
  } else {
    var sw = Math.min(window.screen.width || 390, window.screen.height || 844);
    var targetW = 980;
    var initScale = Math.max(0.32, Math.min(1.0, sw / targetW)).toFixed(3);
    meta.setAttribute('content', 'width=' + targetW + ', initial-scale=' + initScale + ', minimum-scale=0.25, maximum-scale=4.0, user-scalable=yes');
  }

  if (isSso) return;

  var STORAGE_KEY = 'dnt_vnedu_hidden_shortcuts_v1';
  var editMode = false;
  var searchQuery = '';
  var currentZoom = 1.0;

  function normVn(s) {
    return String(s || '')
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .replace(/đ/g, 'd')
      .replace(/Đ/g, 'D')
      .toLowerCase()
      .replace(/\s+/g, ' ')
      .trim();
  }

  function loadHiddenSet() {
    try {
      var raw = localStorage.getItem(STORAGE_KEY);
      if (!raw) return new Set();
      var arr = JSON.parse(raw);
      return new Set(Array.isArray(arr) ? arr.map(String) : []);
    } catch (_) {
      return new Set();
    }
  }

  function saveHiddenSet(set) {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify(Array.from(set)));
    } catch (_) {}
  }

  var hiddenSet = loadHiddenSet();

  function getShortcutKey(dt) {
    var id = (dt.id || '').trim();
    var label = (dt.textContent || '').replace(/\s+/g, ' ').trim();
    return id ? ('id:' + id) : ('lbl:' + normVn(label));
  }

  function getShortcutLabel(dt) {
    var clone = dt.cloneNode(true);
    var b = clone.querySelector('.dnt-sc-badge');
    if (b) b.remove();
    return (clone.textContent || '').replace(/\s+/g, ' ').trim();
  }

  function ensureHomeBar() {
    if (!document.body || document.getElementById('dnt-vnedu-home-bar')) return;
    if (!document.getElementById('x-shortcuts')) return;

    var bar = document.createElement('div');
    bar.id = 'dnt-vnedu-home-bar';
    bar.innerHTML =
      '<div class="dnt-hb-row">' +
        '<input type="search" id="dnt-vnedu-search-input" placeholder="🔍 Tìm nhanh mục vnEdu..." autocomplete="off" />' +
        '<button type="button" class="dnt-hb-btn" id="dnt-vnedu-edit-btn">⚙️ Ẩn/Hiện</button>' +
      '</div>' +
      '<div class="dnt-hb-sub">' +
        '<span id="dnt-vnedu-count-txt">Đang hiển thị tất cả mục</span>' +
        '<div style="display:flex;align-items:center;gap:12px;">' +
          '<button type="button" class="dnt-hb-link" id="dnt-vnedu-showall-btn" style="display:none;">Hiện tất cả</button>' +
          '<button type="button" class="dnt-hb-link" id="dnt-vnedu-start-btn">📂 Menu gốc</button>' +
        '</div>' +
      '</div>';
    document.body.appendChild(bar);

    var searchEl = document.getElementById('dnt-vnedu-search-input');
    var editBtn = document.getElementById('dnt-vnedu-edit-btn');
    var showAllBtn = document.getElementById('dnt-vnedu-showall-btn');
    var startBtn = document.getElementById('dnt-vnedu-start-btn');

    if (searchEl) {
      searchEl.addEventListener('input', function () {
        searchQuery = normVn(searchEl.value || '');
        syncShortcutsUi();
      });
    }
    if (editBtn) {
      editBtn.addEventListener('click', function () {
        editMode = !editMode;
        document.documentElement.classList.toggle('dnt-edit-shortcuts', editMode);
        editBtn.classList.toggle('is-active', editMode);
        editBtn.textContent = editMode ? '✅ Xong' : '⚙️ Ẩn/Hiện';
        syncShortcutsUi();
      });
    }
    if (showAllBtn) {
      showAllBtn.addEventListener('click', function () {
        hiddenSet.clear();
        saveHiddenSet(hiddenSet);
        syncShortcutsUi();
      });
    }
    if (startBtn) {
      startBtn.addEventListener('click', function () {
        var btn = document.querySelector('#ux-taskbar-start button, #ux-taskbar-start .x-btn');
        if (btn) btn.click();
      });
    }
  }

  function syncShortcutsUi() {
    var container = document.getElementById('x-shortcuts');
    if (!container) return;
    ensureHomeBar();

    var items = container.querySelectorAll('dt');
    var total = items.length;
    var visibleCount = 0;
    var hiddenCount = 0;

    for (var i = 0; i < items.length; i++) {
      var dt = items[i];
      var key = getShortcutKey(dt);
      var lbl = getShortcutLabel(dt);
      var isHidden = hiddenSet.has(key);
      if (isHidden) hiddenCount++;
      else visibleCount++;

      // Gắn badge Ẩn/Hiện nếu chưa có
      var badge = dt.querySelector('.dnt-sc-badge');
      if (!badge) {
        badge = document.createElement('span');
        badge.className = 'dnt-sc-badge';
        dt.appendChild(badge);
      }
      badge.textContent = isHidden ? '🙈 Đã ẩn' : '👁️ Hiện';
      badge.classList.toggle('is-hidden', isHidden);
      badge.classList.toggle('is-shown', !isHidden);

      // Chặn mở cửa sổ khi đang bật chế độ Ẩn/Hiện mục
      if (!dt.__dntBoundToggle) {
        dt.__dntBoundToggle = true;
        dt.addEventListener('click', function (ev) {
          if (!editMode) return;
          ev.preventDefault();
          ev.stopPropagation();
          var k = getShortcutKey(this);
          if (hiddenSet.has(k)) hiddenSet.delete(k);
          else hiddenSet.add(k);
          saveHiddenSet(hiddenSet);
          syncShortcutsUi();
        }, true);
      }

      var matchSearch = !searchQuery || normVn(lbl).indexOf(searchQuery) !== -1;
      dt.classList.toggle('dnt-sc-hidden', isHidden && !searchQuery);
      dt.classList.toggle('dnt-sc-search-miss', !matchSearch);
    }

    var cntEl = document.getElementById('dnt-vnedu-count-txt');
    if (cntEl) {
      if (editMode) {
        cntEl.textContent = 'Chạm vào mục để ẩn/hiện (' + visibleCount + '/' + total + ' đang hiện)';
      } else if (hiddenCount > 0) {
        cntEl.textContent = 'Đang hiện ' + visibleCount + '/' + total + ' mục (đã ẩn ' + hiddenCount + ')';
      } else {
        cntEl.textContent = 'Tất cả ' + total + ' mục vnEdu';
      }
    }
    var showAllBtn = document.getElementById('dnt-vnedu-showall-btn');
    if (showAllBtn) {
      showAllBtn.style.display = hiddenCount > 0 ? 'inline-block' : 'none';
    }
  }

  function getVisibleWindows() {
    var wins = document.querySelectorAll('.x-window, .x-message-box');
    var out = [];
    for (var i = 0; i < wins.length; i++) {
      var el = wins[i];
      if (!el || el.style.display === 'none' || el.style.visibility === 'hidden') continue;
      var r = el.getBoundingClientRect();
      if (r.width > 40 && r.height > 40) out.push(el);
    }
    return out;
  }

  function applyWindowZoom() {
    var wins = getVisibleWindows();
    for (var i = 0; i < wins.length; i++) {
      wins[i].style.zoom = currentZoom === 1.0 ? '' : String(currentZoom);
    }
  }

  function ensureWindowHelper() {
    if (!document.body || document.getElementById('dnt-win-helper')) return;
    var pill = document.createElement('div');
    pill.id = 'dnt-win-helper';
    pill.innerHTML =
      '<button type="button" id="dnt-wh-home" title="Về màn hình các mục">🏠 Mục</button>' +
      '<button type="button" id="dnt-wh-zout" title="Thu nhỏ">A−</button>' +
      '<button type="button" id="dnt-wh-zin" title="Phóng to">A+</button>' +
      '<button type="button" id="dnt-wh-fit" title="Căn vừa màn hình">⛶</button>';
    document.body.appendChild(pill);

    document.getElementById('dnt-wh-home').addEventListener('click', function () {
      var wins = getVisibleWindows();
      for (var i = 0; i < wins.length; i++) {
        var minBtn = wins[i].querySelector('.x-tool-minimize');
        if (minBtn) minBtn.click();
        else {
          var closeBtn = wins[i].querySelector('.x-tool-close');
          if (closeBtn) closeBtn.click();
        }
      }
      setTimeout(fitFloatingElements, 120);
    });
    document.getElementById('dnt-wh-zout').addEventListener('click', function () {
      currentZoom = Math.max(0.85, Math.round((currentZoom - 0.1) * 100) / 100);
      applyWindowZoom();
      fitFloatingElements();
    });
    document.getElementById('dnt-wh-zin').addEventListener('click', function () {
      currentZoom = Math.min(1.45, Math.round((currentZoom + 0.1) * 100) / 100);
      applyWindowZoom();
      fitFloatingElements();
    });
    document.getElementById('dnt-wh-fit').addEventListener('click', function () {
      currentZoom = 1.0;
      applyWindowZoom();
      fitFloatingElements();
    });
  }

  // 2. Smart auto-fit observer for ExtJS windows, dialogs & menus so zero buttons are ever lost or off-screen
  var clampTimer = null;
  function fitFloatingElements() {
    try {
      syncShortcutsUi();
      ensureWindowHelper();

      var vw = window.innerWidth || document.documentElement.clientWidth || 980;
      var vh = window.innerHeight || document.documentElement.clientHeight || 1600;
      var safeH = Math.max(360, vh - 92); // chừa chỗ cho taskbar 82px

      var wins = getVisibleWindows();
      document.documentElement.classList.toggle('dnt-has-active-win', wins.length > 0);

      for (var i = 0; i < wins.length; i++) {
        var el = wins[i];
        var r = el.getBoundingClientRect();
        if (r.width <= 0 || r.height <= 0) continue;

        if (r.width > vw - 12) {
          el.style.left = '6px';
        } else {
          var curLeft = parseFloat(el.style.left);
          if (!isNaN(curLeft)) {
            var maxLeft = Math.max(6, vw - r.width - 6);
            if (curLeft < 6) el.style.left = '6px';
            else if (curLeft > maxLeft) el.style.left = maxLeft + 'px';
          }
        }

        if (r.height > safeH) {
          el.style.top = '6px';
          var bodyEl = el.querySelector('.x-window-body');
          if (bodyEl) {
            bodyEl.style.maxHeight = Math.max(240, safeH - 96) + 'px';
            bodyEl.style.overflow = 'auto';
          }
        } else {
          var curTop = parseFloat(el.style.top);
          if (!isNaN(curTop)) {
            var maxTop = Math.max(6, safeH - r.height);
            if (curTop < 6) el.style.top = '6px';
            else if (curTop > maxTop) el.style.top = maxTop + 'px';
          }
        }
      }

      var menus = document.querySelectorAll('.x-menu');
      for (var j = 0; j < menus.length; j++) {
        var m = menus[j];
        if (!m || m.style.display === 'none' || m.style.visibility === 'hidden') continue;
        var mr = m.getBoundingClientRect();
        if (mr.width <= 0 || mr.height <= 0) continue;
        var mLeft = parseFloat(m.style.left);
        if (!isNaN(mLeft)) {
          var mMaxLeft = Math.max(6, vw - Math.min(mr.width, vw - 12) - 6);
          if (mLeft < 6) m.style.left = '6px';
          else if (mLeft > mMaxLeft) m.style.left = mMaxLeft + 'px';
        }
        var mTop = parseFloat(m.style.top);
        if (!isNaN(mTop)) {
          var mMaxTop = Math.max(6, safeH - Math.min(mr.height, safeH - 12));
          if (mTop < 6) m.style.top = '6px';
          else if (mTop > mMaxTop) m.style.top = mMaxTop + 'px';
        }
      }
    } catch (_) {}
  }

  function scheduleFit() {
    if (clampTimer) return;
    clampTimer = setTimeout(function () {
      clampTimer = null;
      fitFloatingElements();
    }, 100);
  }

  var shortcutsObsBound = false;
  function bindShortcutsObserver() {
    if (shortcutsObsBound) return;
    var sc = document.getElementById('x-shortcuts');
    if (sc) {
      shortcutsObsBound = true;
      new MutationObserver(scheduleFit).observe(sc, { childList: true });
    }
  }
  if (document.body) {
    var obs = new MutationObserver(function () {
      bindShortcutsObserver();
      scheduleFit();
    });
    obs.observe(document.body, {
      childList: true,
      subtree: false,
      attributes: true,
      attributeFilter: ['style', 'class']
    });
  }
  bindShortcutsObserver();
  window.addEventListener('resize', scheduleFit);
  scheduleFit();
  setTimeout(scheduleFit, 600);
  setTimeout(scheduleFit, 1500);
})();
