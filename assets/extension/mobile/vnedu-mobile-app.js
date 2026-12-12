(function () {
  if (window.__dntVneduAppUiInstalled) return;
  window.__dntVneduAppUiInstalled = true;

  var isSso = /user\.vnedu\.vn/i.test(window.location.href || '');
  document.documentElement.classList.toggle('dnt-vnedu-sso', isSso);
  document.documentElement.classList.toggle('dnt-vnedu-workspace', !isSso);

  // Viewport 920px: vừa đủ rộng cho toàn bộ cột bảng SĐB/ExtJS, đồng thời phóng to rõ hơn 980px trên điện thoại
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
    var targetW = 920;
    var initScale = Math.max(0.32, Math.min(1.0, sw / targetW)).toFixed(3);
    meta.setAttribute('content', 'width=' + targetW + ', initial-scale=' + initScale + ', minimum-scale=0.25, maximum-scale=4.0, user-scalable=yes');
  }

  if (isSso) return;

  var STORAGE_KEY = 'dnt_vnedu_hidden_shortcuts_v1';
  var editMode = false;
  var searchQuery = '';
  var currentZoom = 1.0;
  var forceLauncherOpen = false;
  var userDismissedLauncher = false;
  var discoveredItems = [];
  var lastDiscoverySig = '';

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

  function extractBgUrl(el) {
    try {
      var bg = window.getComputedStyle(el).backgroundImage || '';
      var m = bg.match(/url\(["']?([^"')]+)["']?\)/i);
      if (m && m[1] && !/s\.gif/i.test(m[1])) return m[1];
    } catch (_) {}
    return '';
  }

  function extractIconSrc(el) {
    var imgs = el.querySelectorAll('img');
    for (var i = 0; i < imgs.length; i++) {
      var s = imgs[i].getAttribute('src') || '';
      if (s && !/s\.gif$/i.test(s)) return imgs[i].src || s;
      var bg = extractBgUrl(imgs[i]);
      if (bg) return bg;
    }
    var bgSelf = extractBgUrl(el);
    if (bgSelf) return bgSelf;
    var kids = el.querySelectorAll('div, span, a');
    for (var j = 0; j < kids.length; j++) {
      var bgK = extractBgUrl(kids[j]);
      if (bgK) return bgK;
    }
    return '';
  }

  function discoverShortcuts() {
    var candidates = [];
    var seenEl = new Set();
    var addCandidate = function (el) {
      if (!el || seenEl.has(el)) return;
      if (el.closest('#dnt-app-launcher, #dnt-win-helper, .x-window, .x-menu, .x-toolbar, #ux-taskbar, #x-taskbar')) return;
      var txt = (el.textContent || '').replace(/\s+/g, ' ').trim();
      if (!txt || txt.length < 2 || txt.length > 80) return;
      seenEl.add(el);
      candidates.push(el);
    };

    var primary = document.querySelectorAll(
      '#x-shortcuts dt, .ux-desktop-shortcut, .ux-shortcut, [class*="desktop-shortcut"], [class*="ux-shortcut"], .x-dataview-item'
    );
    for (var i = 0; i < primary.length; i++) addCandidate(primary[i]);

    // Fallback: tìm trực tiếp các biểu tượng (có <img> hoặc icon nền + chữ ngắn) nằm trên màn hình desktop vnEdu
    if (candidates.length === 0) {
      var allImgs = document.querySelectorAll('img');
      for (var j = 0; j < allImgs.length; j++) {
        var img = allImgs[j];
        if (img.closest('#dnt-app-launcher, #dnt-win-helper, .x-window, .x-menu, .x-toolbar, #ux-taskbar, #x-taskbar')) continue;
        var host = img.closest('dt, a, li, div');
        if (!host) continue;
        var r = host.getBoundingClientRect();
        if (r.width >= 30 && r.width <= 180 && r.height >= 30 && r.height <= 180) {
          addCandidate(host);
        }
      }
    }

    var items = [];
    var seenKey = new Set();
    for (var k = 0; k < candidates.length; k++) {
      var el = candidates[k];
      var label = (el.textContent || '').replace(/\s+/g, ' ').trim();
      var key = (el.id && el.id.trim()) ? ('id:' + el.id.trim()) : ('lbl:' + normVn(label));
      if (seenKey.has(key)) continue;
      seenKey.add(key);
      items.push({
        key: key,
        label: label,
        normLabel: normVn(label),
        imgSrc: extractIconSrc(el),
        origEl: el
      });
    }
    return items;
  }

  function triggerShortcutOpen(item) {
    if (!item || !item.origEl) return;
    var beforeCount = getVisibleWindows().length;
    forceLauncherOpen = false;
    userDismissedLauncher = false;
    document.documentElement.classList.remove('dnt-launcher-open');

    var target = item.origEl.querySelector('a, img') || item.origEl;
    try {
      target.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true, view: window }));
      target.dispatchEvent(new MouseEvent('mouseup', { bubbles: true, cancelable: true, view: window }));
      target.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, view: window }));
    } catch (_) {
      try { target.click(); } catch (__) {}
    }

    // ExtJS Desktop một số mục mở bằng dblclick -> chỉ gửi dblclick nếu sau 220ms chưa mở cửa sổ mới
    setTimeout(function () {
      if (getVisibleWindows().length <= beforeCount) {
        try {
          target.dispatchEvent(new MouseEvent('dblclick', { bubbles: true, cancelable: true, view: window }));
        } catch (_) {}
      }
      setTimeout(fitFloatingElements, 180);
    }, 220);
  }

  function ensureLauncherDom() {
    if (!document.body || document.getElementById('dnt-app-launcher')) return;
    var wrap = document.createElement('div');
    wrap.id = 'dnt-app-launcher';
    wrap.innerHTML =
      '<div class="dnt-al-header">' +
        '<div class="dnt-al-row">' +
          '<input type="search" id="dnt-al-search" placeholder="🔍 Tìm nhanh mục vnEdu..." autocomplete="off" />' +
          '<button type="button" class="dnt-al-btn" id="dnt-al-edit">⚙️ Ẩn/Hiện</button>' +
        '</div>' +
        '<div class="dnt-al-sub">' +
          '<span id="dnt-al-count">Tất cả mục vnEdu</span>' +
          '<div style="display:flex;align-items:center;gap:14px;">' +
            '<button type="button" class="dnt-al-link" id="dnt-al-showall" style="display:none;">Hiện tất cả</button>' +
            '<button type="button" class="dnt-al-link" id="dnt-al-web">🌐 Web gốc</button>' +
          '</div>' +
        '</div>' +
      '</div>' +
      '<div id="dnt-al-grid"></div>';
    document.body.appendChild(wrap);

    document.getElementById('dnt-al-search').addEventListener('input', function (ev) {
      searchQuery = normVn(ev.target.value || '');
      renderLauncherGrid();
    });
    document.getElementById('dnt-al-edit').addEventListener('click', function (ev) {
      editMode = !editMode;
      ev.currentTarget.classList.toggle('is-active', editMode);
      ev.currentTarget.textContent = editMode ? '✅ Xong' : '⚙️ Ẩn/Hiện';
      renderLauncherGrid();
    });
    document.getElementById('dnt-al-showall').addEventListener('click', function () {
      hiddenSet.clear();
      saveHiddenSet(hiddenSet);
      renderLauncherGrid();
    });
    document.getElementById('dnt-al-web').addEventListener('click', function () {
      forceLauncherOpen = false;
      userDismissedLauncher = true;
      document.documentElement.classList.remove('dnt-launcher-open');
    });
  }

  function renderLauncherGrid() {
    ensureLauncherDom();
    var grid = document.getElementById('dnt-al-grid');
    if (!grid) return;

    var total = discoveredItems.length;
    var hiddenCount = 0;
    var visibleCount = 0;
    grid.innerHTML = '';

    for (var i = 0; i < discoveredItems.length; i++) {
      (function (item) {
        var isHidden = hiddenSet.has(item.key);
        if (isHidden) hiddenCount++;
        else visibleCount++;

        var matchSearch = !searchQuery || item.normLabel.indexOf(searchQuery) !== -1;
        if (!matchSearch) return;
        if (isHidden && !editMode && !searchQuery) return;

        var card = document.createElement('div');
        card.className = 'dnt-al-card' + (isHidden ? ' is-hidden-card' : '');

        var iconWrap = document.createElement('div');
        iconWrap.className = 'dnt-al-icon-wrap';
        if (item.imgSrc) {
          var img = document.createElement('img');
          img.src = item.imgSrc;
          img.alt = item.label;
          img.onerror = function () {
            iconWrap.innerHTML = '<span class="dnt-al-icon-fallback">📁</span>';
          };
          iconWrap.appendChild(img);
        } else {
          iconWrap.innerHTML = '<span class="dnt-al-icon-fallback">📁</span>';
        }
        card.appendChild(iconWrap);

        var title = document.createElement('div');
        title.className = 'dnt-al-title';
        title.textContent = item.label;
        card.appendChild(title);

        if (editMode) {
          var badge = document.createElement('span');
          badge.className = 'dnt-al-badge ' + (isHidden ? 'is-hidden' : 'is-shown');
          badge.textContent = isHidden ? '🙈 Đã ẩn' : '👁️ Hiện';
          card.appendChild(badge);
        }

        card.addEventListener('click', function () {
          if (editMode) {
            if (hiddenSet.has(item.key)) hiddenSet.delete(item.key);
            else hiddenSet.add(item.key);
            saveHiddenSet(hiddenSet);
            renderLauncherGrid();
          } else {
            triggerShortcutOpen(item);
          }
        });

        grid.appendChild(card);
      })(discoveredItems[i]);
    }

    var cntEl = document.getElementById('dnt-al-count');
    if (cntEl) {
      if (editMode) {
        cntEl.textContent = 'Chạm vào mục để ẩn/hiện (' + visibleCount + '/' + total + ' đang hiện)';
      } else if (hiddenCount > 0) {
        cntEl.textContent = 'Đang hiện ' + visibleCount + '/' + total + ' mục (đã ẩn ' + hiddenCount + ')';
      } else {
        cntEl.textContent = 'Tất cả ' + total + ' mục vnEdu';
      }
    }
    var showAllBtn = document.getElementById('dnt-al-showall');
    if (showAllBtn) showAllBtn.style.display = hiddenCount > 0 ? 'inline-block' : 'none';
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
      '<button type="button" id="dnt-wh-home" title="Mở lưới tất cả mục">🏠 Mục</button>' +
      '<button type="button" id="dnt-wh-zout" title="Thu nhỏ">A−</button>' +
      '<button type="button" id="dnt-wh-zin" title="Phóng to">A+</button>' +
      '<button type="button" id="dnt-wh-fit" title="Phóng toàn màn hình">⛶</button>';
    document.body.appendChild(pill);

    document.getElementById('dnt-wh-home').addEventListener('click', function () {
      discoveredItems = discoverShortcuts();
      renderLauncherGrid();
      if (discoveredItems.length > 0) {
        forceLauncherOpen = true;
        userDismissedLauncher = false;
        document.documentElement.classList.add('dnt-launcher-open');
      } else {
        // Fallback: thu gọn cửa sổ về desktop gốc
        var wins = getVisibleWindows();
        for (var i = 0; i < wins.length; i++) {
          var minBtn = wins[i].querySelector('.x-tool-minimize');
          if (minBtn) minBtn.click();
        }
      }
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
      var wins = getVisibleWindows();
      for (var i = 0; i < wins.length; i++) {
        var maxBtn = wins[i].querySelector('.x-tool-maximize');
        if (maxBtn && maxBtn.offsetParent !== null) maxBtn.click();
      }
      setTimeout(fitFloatingElements, 120);
    });
  }

  var clampTimer = null;
  function fitFloatingElements() {
    try {
      ensureWindowHelper();

      var items = discoverShortcuts();
      var sig = items.map(function (x) { return x.key; }).join('|');
      if (items.length > 0 && sig !== lastDiscoverySig) {
        discoveredItems = items;
        lastDiscoverySig = sig;
        renderLauncherGrid();
      }

      var wins = getVisibleWindows();
      document.documentElement.classList.toggle('dnt-has-active-win', wins.length > 0);

      // Tự mở App Launcher khi chưa có cửa sổ nào mở (và người dùng chưa bấm "Web gốc")
      if (forceLauncherOpen) {
        document.documentElement.classList.add('dnt-launcher-open');
      } else if (wins.length === 0 && discoveredItems.length > 0 && !userDismissedLauncher) {
        document.documentElement.classList.add('dnt-launcher-open');
      } else if (wins.length > 0) {
        document.documentElement.classList.remove('dnt-launcher-open');
      }

      var vw = window.innerWidth || document.documentElement.clientWidth || 920;
      var vh = window.innerHeight || document.documentElement.clientHeight || 1600;
      var safeH = Math.max(360, vh - 46);

      for (var i = 0; i < wins.length; i++) {
        var el = wins[i];

        // Tự động bấm nút Phóng toàn màn hình (.x-tool-maximize) 1 lần cho cửa sổ chính (SĐB, Nhập điểm, ...)
        // để ExtJS tự căn đều 100% chiều rộng & chiều cao màn hình, không còn khoảng xanh thừa bên phải/dưới!
        if (!el.__dntAutoMaxed && !el.classList.contains('x-message-box')) {
          var maxBtn = el.querySelector('.x-tool-maximize');
          if (maxBtn && maxBtn.offsetParent !== null) {
            el.__dntAutoMaxed = true;
            maxBtn.click();
            continue;
          }
        }

        var r = el.getBoundingClientRect();
        if (r.width <= 0 || r.height <= 0) continue;

        if (r.width > vw - 8) {
          el.style.left = '4px';
        } else {
          var curLeft = parseFloat(el.style.left);
          if (!isNaN(curLeft)) {
            var maxLeft = Math.max(4, vw - r.width - 4);
            if (curLeft < 4) el.style.left = '4px';
            else if (curLeft > maxLeft) el.style.left = maxLeft + 'px';
          }
        }

        if (r.height > safeH) {
          el.style.top = '4px';
          var bodyEl = el.querySelector('.x-window-body');
          if (bodyEl) {
            bodyEl.style.maxHeight = Math.max(240, safeH - 86) + 'px';
            bodyEl.style.overflow = 'auto';
          }
        } else {
          var curTop = parseFloat(el.style.top);
          if (!isNaN(curTop)) {
            var maxTop = Math.max(4, safeH - r.height);
            if (curTop < 4) el.style.top = '4px';
            else if (curTop > maxTop) el.style.top = maxTop + 'px';
          }
        }
      }
    } catch (_) {}
  }

  function scheduleFit() {
    if (clampTimer) return;
    clampTimer = setTimeout(function () {
      clampTimer = null;
      fitFloatingElements();
    }, 120);
  }

  if (document.body) {
    var obs = new MutationObserver(scheduleFit);
    obs.observe(document.body, {
      childList: true,
      subtree: false,
      attributes: true,
      attributeFilter: ['style', 'class']
    });
  }
  window.addEventListener('resize', scheduleFit);
  scheduleFit();
  setTimeout(scheduleFit, 600);
  setTimeout(scheduleFit, 1600);
  setTimeout(scheduleFit, 3200);
})();
