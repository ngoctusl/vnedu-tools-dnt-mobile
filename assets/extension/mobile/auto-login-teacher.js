(function () {
  // Auto-login on user.vnedu.vn/sso and auto-navigate to "Giáo viên" on vnedu.vn
  window.__dntRunAutoLoginAndTeacher = function (config) {
    if (!config || typeof config !== 'object') return;
    const {
      username = '',
      password = '',
      autoLogin = true,
      autoOpenTeacher = true,
      customTeacherUrl = ''
    } = config;

    const href = String(location.href || '');
    const host = String(location.hostname || '').toLowerCase();

    function notifyNative(status, detail) {
      try {
        if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
          window.flutter_inappwebview.callHandler('auth_status_update', {
            status: status,
            detail: detail || '',
            url: location.href
          });
        }
      } catch (_) {}
    }

    function setNativeInputValue(el, val) {
      if (!el) return;
      const proto = Object.getPrototypeOf(el);
      const setter =
        Object.getOwnPropertyDescriptor(proto, 'value')?.set ||
        Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set;
      if (setter) setter.call(el, val);
      else el.value = val;
      el.dispatchEvent(new Event('input', { bubbles: true }));
      el.dispatchEvent(new Event('change', { bubbles: true }));
      el.dispatchEvent(new Event('blur', { bubbles: true }));
    }

    function normVn(s) {
      return String(s || '')
        .normalize('NFD')
        .replace(/[\u0300-\u036f]/g, '')
        .replace(/đ/g, 'd')
        .replace(/Đ/g, 'D')
        .replace(/\s+/g, ' ')
        .trim()
        .toLowerCase();
    }

    function isVisible(el) {
      if (!el) return false;
      const st = getComputedStyle(el);
      if (st.display === 'none' || st.visibility === 'hidden' || st.opacity === '0') return false;
      const r = el.getBoundingClientRect();
      return r.width > 4 && r.height > 4;
    }

    // ---- STEP 1: SSO LOGIN PAGE (user.vnedu.vn/sso) ----
    if (host.includes('user.vnedu.vn') || href.includes('/sso')) {
      if (!autoLogin || !username || !password) return;
      if (window.__dntSsoAttemptedForUrl === href) return;

      // Stop if login error message is already visible
      const bodyText = normVn(document.body ? document.body.innerText : '');
      if (
        bodyText.includes('sai ten dang nhap') ||
        bodyText.includes('sai mat khau') ||
        bodyText.includes('tai khoan khong ton tai') ||
        bodyText.includes('khong chinh xac')
      ) {
        notifyNative('login_error', 'Sai tài khoản hoặc mật khẩu. Vui lòng kiểm tra lại trong tab Tài khoản.');
        return;
      }

      const tryFillSso = (attempt = 0) => {
        const passInput = Array.from(document.querySelectorAll('input[type="password"]')).find(isVisible);
        const userInput = Array.from(
          document.querySelectorAll(
            'input[name*="user" i], input[name*="email" i], input[name*="phone" i], input[id*="user" i], input[id*="email" i], input[type="text"], input[type="tel"], input[type="email"]'
          )
        ).find((el) => isVisible(el) && el !== passInput && !/captcha|code|otp/i.test(el.name + ' ' + el.id + ' ' + (el.placeholder || '')));

        if (!userInput || !passInput) {
          if (attempt < 15) setTimeout(() => tryFillSso(attempt + 1), 350);
          return;
        }

        window.__dntSsoAttemptedForUrl = href;
        setNativeInputValue(userInput, username);
        setNativeInputValue(passInput, password);

        // Check if CAPTCHA is required
        const captchaInput = Array.from(
          document.querySelectorAll('input[name*="captcha" i], input[id*="captcha" i], input[placeholder*="mã" i]')
        ).find(isVisible);
        const recaptcha = document.querySelector('.g-recaptcha, iframe[src*="recaptcha"]');

        if (captchaInput || recaptcha) {
          notifyNative('captcha_required', 'Đã điền sẵn tài khoản. Vui lòng nhập mã xác thực và bấm Đăng nhập.');
          return;
        }

        // Auto-click login button
        const submitBtn =
          Array.from(document.querySelectorAll('button[type="submit"], input[type="submit"]')).find(isVisible) ||
          Array.from(document.querySelectorAll('button, a.btn, input[type="button"]')).find((el) => {
            if (!isVisible(el)) return false;
            const t = normVn(el.innerText || el.value || '');
            return t === 'dang nhap' || t.includes('dang nhap');
          });

        if (submitBtn) {
          notifyNative('submitting_login', 'Đang tự động đăng nhập vnEdu...');
          setTimeout(() => submitBtn.click(), 350);
        } else {
          const form = passInput.closest('form');
          if (form) {
            notifyNative('submitting_login', 'Đang gửi biểu mẫu đăng nhập...');
            setTimeout(() => form.submit(), 350);
          }
        }
      };

      tryFillSso(0);
      return;
    }

    // ---- STEP 2: AUTO-ENTER "GIÁO VIÊN" AFTER LOGIN ON vnedu.vn ----
    if (host.includes('vnedu.vn') && autoOpenTeacher) {
      // Already inside teacher portal / v5 workspace?
      if (
        href.includes('/giao-vien') ||
        href.includes('/v5') ||
        href.includes('app.vnedu.vn') ||
        document.querySelector('#vnedu-v5-root, .x-desktop, #x-desktop, .vnedu-desktop')
      ) {
        
        return;
      }

      if (window.__dntTeacherAutoClicked) return;

      const tryClickTeacher = (attempt = 0) => {
        if (window.__dntTeacherAutoClicked) return;

        // Priority 1: Direct custom teacher URL if user configured one
        if (customTeacherUrl && /^https?:\/\//i.test(customTeacherUrl) && href !== customTeacherUrl) {
          // Only redirect once if user is logged in (no "Đăng nhập" button prominently shown)
          const hasLoginOnly = Array.from(document.querySelectorAll('a, button')).some(
            (el) => isVisible(el) && normVn(el.innerText) === 'dang nhap'
          );
          if (!hasLoginOnly) {
            window.__dntTeacherAutoClicked = true;
            
            location.href = customTeacherUrl;
            return;
          }
        }

        // Priority 2: Find visible "Giáo viên" button / link / tile on vnEdu portal
        const candidates = Array.from(
          document.querySelectorAll('a, button, div[role="button"], .item, .card, li')
        ).filter((el) => {
          if (!isVisible(el)) return false;
          const text = normVn(el.innerText || el.getAttribute('title') || '');
          const linkHref = String(el.getAttribute('href') || '').toLowerCase();
          if (linkHref.includes('giao-vien') || linkHref.includes('teacher') || linkHref.includes('/v5')) {
            return true;
          }
          return text === 'giao vien' || text === 'cong giao vien' || text === 'danh cho giao vien';
        });

        // Prefer <a> or <button> or smallest container
        candidates.sort((a, b) => {
          const score = (el) => {
            let s = 0;
            if (el.tagName === 'A' || el.tagName === 'BUTTON') s += 10;
            const h = String(el.getAttribute('href') || '').toLowerCase();
            if (h.includes('giao-vien') || h.includes('/v5')) s += 20;
            if (normVn(el.innerText) === 'giao vien') s += 15;
            return -s;
          };
          return score(a) - score(b);
        });

        if (candidates.length > 0) {
          const target = candidates[0];
          window.__dntTeacherAutoClicked = true;
          
          setTimeout(() => {
            const targetHref = target.getAttribute('href');
            if (target.tagName === 'A' && targetHref && !targetHref.startsWith('#') && !targetHref.startsWith('javascript')) {
              target.removeAttribute('target');
            }
            target.click();
          }, 400);
          return;
        }

        if (attempt < 12) {
          setTimeout(() => tryClickTeacher(attempt + 1), 450);
        }
      };

      tryClickTeacher(0);
    }

    // ---- STEP 3: WATCH FOR vnedu401 SESSION-EXPIRED POPUP ----
    if (!window.__dnt401WatcherInstalled && host.includes('vnedu.vn') && !host.includes('user.vnedu.vn')) {
      window.__dnt401WatcherInstalled = true;
      const checkVnEdu401Dialog = () => {
        try {
          const lastAt = Number(sessionStorage.getItem('__dnt_last_401_ms') || '0');
          if (Date.now() - lastAt < 25000) return;

          const dialogs = Array.from(
            document.querySelectorAll('.x-message-box, .x-window, [role="alertdialog"], [role="dialog"], .modal')
          ).filter((el) => isVisible(el));

          for (const dlg of dialogs) {
            const txt = normVn(dlg.innerText || dlg.textContent || '');
            if (txt.includes('vnedu401') || (txt.includes('phien lam viec het hieu luc') && txt.includes('cookies'))) {
              sessionStorage.setItem('__dnt_last_401_ms', String(Date.now()));
              const okBtn = Array.from(dlg.querySelectorAll('button, a, .x-btn')).find((b) => {
                const bt = normVn(b.innerText || b.textContent || '');
                return isVisible(b) && (bt === 'ok' || bt === 'dong y' || bt === 'dong');
              });
              if (okBtn) {
                try { okBtn.click(); } catch (_) {}
              }
              notifyNative('session_expired_401', 'Phiên vnEdu hết hiệu lực (vnedu401) — đang tự đăng nhập lại...');
              return;
            }
          }
        } catch (_) {}
      };

      let _dnt401Debounce = null;
      const scheduleCheckVnEdu401 = () => {
        if (document.hidden) return;
        if (_dnt401Debounce) clearTimeout(_dnt401Debounce);
        _dnt401Debounce = setTimeout(() => {
          _dnt401Debounce = null;
          if (!document.hidden) checkVnEdu401Dialog();
        }, 350);
      };
      setTimeout(scheduleCheckVnEdu401, 600);
      try {
        const obs = new MutationObserver(scheduleCheckVnEdu401);
        if (document.body) obs.observe(document.body, { childList: true, subtree: true });
        window.addEventListener('beforeunload', () => {
          try { obs.disconnect(); } catch (_) {}
          if (_dnt401Debounce) clearTimeout(_dnt401Debounce);
        }, { once: true });
      } catch (_) {}
    }
  };
})();
