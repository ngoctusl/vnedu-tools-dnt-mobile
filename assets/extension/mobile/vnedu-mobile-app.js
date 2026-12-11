(function () {
  if (window.__dntVneduAppUiInstalled) return;
  window.__dntVneduAppUiInstalled = true;

  var isSso = /user\.vnedu\.vn/i.test(window.location.href || '');
  document.documentElement.classList.toggle('dnt-vnedu-sso', isSso);
  document.documentElement.classList.toggle('dnt-vnedu-workspace', !isSso);

  // 1. Mobile-optimized viewport (1.6x larger & clearer than desktop 1080px while preserving ExtJS layouts)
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

  // 2. Smart auto-fit observer for ExtJS windows, dialogs & menus so zero buttons are ever lost or off-screen
  var clampTimer = null;
  function fitFloatingElements() {
    try {
      var vw = window.innerWidth || document.documentElement.clientWidth || 680;
      var vh = window.innerHeight || document.documentElement.clientHeight || 1200;
      var safeH = Math.max(300, vh - 62); // leave room for bottom taskbar

      var wins = document.querySelectorAll('.x-window, .x-message-box');
      for (var i = 0; i < wins.length; i++) {
        var el = wins[i];
        if (!el || el.style.display === 'none' || el.style.visibility === 'hidden') continue;
        var r = el.getBoundingClientRect();
        if (r.width <= 0 || r.height <= 0) continue;

        if (r.width > vw - 10) {
          el.style.width = (vw - 10) + 'px';
          el.style.left = '5px';
        } else {
          var curLeft = parseFloat(el.style.left);
          if (!isNaN(curLeft)) {
            var maxLeft = Math.max(5, vw - r.width - 5);
            if (curLeft < 5) el.style.left = '5px';
            else if (curLeft > maxLeft) el.style.left = maxLeft + 'px';
          }
        }

        if (r.height > safeH) {
          el.style.top = '4px';
          var bodyEl = el.querySelector('.x-window-body');
          if (bodyEl) {
            bodyEl.style.maxHeight = Math.max(220, safeH - 86) + 'px';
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

      var menus = document.querySelectorAll('.x-menu');
      for (var j = 0; j < menus.length; j++) {
        var m = menus[j];
        if (!m || m.style.display === 'none' || m.style.visibility === 'hidden') continue;
        var mr = m.getBoundingClientRect();
        if (mr.width <= 0 || mr.height <= 0) continue;
        var mLeft = parseFloat(m.style.left);
        if (!isNaN(mLeft)) {
          var mMaxLeft = Math.max(4, vw - Math.min(mr.width, vw - 8) - 4);
          if (mLeft < 4) m.style.left = '4px';
          else if (mLeft > mMaxLeft) m.style.left = mMaxLeft + 'px';
        }
        var mTop = parseFloat(m.style.top);
        if (!isNaN(mTop)) {
          var mMaxTop = Math.max(4, safeH - Math.min(mr.height, safeH - 8));
          if (mTop < 4) m.style.top = '4px';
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
})();
