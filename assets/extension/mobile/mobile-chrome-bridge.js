(function () {
  if (window.__dntMobileChromeBridgeReady) return;
  window.__dntMobileChromeBridgeReady = true;

  const LOCAL_BASE = 'http://127.0.0.1:8765/';
  const storageListeners = new Set();
  const messageListeners = new Set();

  function hasFlutterBridge() {
    return !!(
      window.flutter_inappwebview &&
      typeof window.flutter_inappwebview.callHandler === 'function'
    );
  }

  async function callNative(name, ...args) {
    if (!hasFlutterBridge()) {
      throw new Error('Flutter bridge chưa sẵn sàng');
    }
    return await window.flutter_inappwebview.callHandler(name, ...args);
  }

  function safeInvokeCallback(cb, value) {
    if (typeof cb === 'function') {
      try {
        cb(value);
      } catch (err) {
        console.error('[DNT Bridge] Callback error:', err);
      }
    }
  }

  // ---- chrome.storage.local ----
  const storageLocal = {
    get: function (keys, callback) {
      let actualKeys = keys;
      let cb = callback;
      if (typeof keys === 'function') {
        cb = keys;
        actualKeys = null;
      }
      const p = (async () => {
        try {
          const res = await callNative('chrome_storage_get', actualKeys);
          const data = res && typeof res === 'object' ? res : {};
          window.chrome.runtime.lastError = null;
          safeInvokeCallback(cb, data);
          return data;
        } catch (err) {
          window.chrome.runtime.lastError = { message: String(err?.message || err) };
          safeInvokeCallback(cb, {});
          return {};
        }
      })();
      return p;
    },

    set: function (items, callback) {
      const p = (async () => {
        try {
          await callNative('chrome_storage_set', items || {});
          window.chrome.runtime.lastError = null;
          safeInvokeCallback(callback);
        } catch (err) {
          window.chrome.runtime.lastError = { message: String(err?.message || err) };
          safeInvokeCallback(callback);
        }
      })();
      return p;
    },

    remove: function (keys, callback) {
      const list = Array.isArray(keys) ? keys : [keys];
      const p = (async () => {
        try {
          await callNative('chrome_storage_remove', list);
          window.chrome.runtime.lastError = null;
          safeInvokeCallback(callback);
        } catch (err) {
          window.chrome.runtime.lastError = { message: String(err?.message || err) };
          safeInvokeCallback(callback);
        }
      })();
      return p;
    },

    clear: function (callback) {
      const p = (async () => {
        try {
          await callNative('chrome_storage_clear');
          window.chrome.runtime.lastError = null;
          safeInvokeCallback(callback);
        } catch (err) {
          window.chrome.runtime.lastError = { message: String(err?.message || err) };
          safeInvokeCallback(callback);
        }
      })();
      return p;
    }
  };

  // ---- chrome.runtime ----
  const runtimeApi = {
    id: 'vnedu-tools-dnt-mobile',
    lastError: null,
    getManifest: function () {
      return {
        manifest_version: 3,
        name: 'VnEdu Tools - DNT Mobile',
        version: '2.8.8',
        version_name: '2.88'
      };
    },
    getURL: function (path) {
      const clean = String(path || '').replace(/^\/+/, '');
      return LOCAL_BASE + clean;
    },
    onMessage: {
      addListener: function (fn) {
        if (typeof fn === 'function') messageListeners.add(fn);
      },
      removeListener: function (fn) {
        messageListeners.delete(fn);
      },
      hasListener: function (fn) {
        return messageListeners.has(fn);
      }
    },
    sendMessage: function (message, optionsOrCb, maybeCb) {
      let cb = null;
      if (typeof optionsOrCb === 'function') cb = optionsOrCb;
      else if (typeof maybeCb === 'function') cb = maybeCb;

      const role = window.__dntBridgeRole || (location.hostname === '127.0.0.1' ? 'panel' : 'page');
      const p = (async () => {
        try {
          const resp = await callNative('chrome_send_message', {
            source: role,
            message: message
          });
          runtimeApi.lastError = null;
          safeInvokeCallback(cb, resp);
          return resp;
        } catch (err) {
          runtimeApi.lastError = { message: String(err?.message || err) };
          safeInvokeCallback(cb, undefined);
          return undefined;
        }
      })();
      return p;
    }
  };

  window.chrome = window.chrome || {};
  window.chrome.runtime = runtimeApi;
  window.chrome.storage = {
    local: storageLocal,
    sync: storageLocal,
    onChanged: {
      addListener: function (fn) {
        if (typeof fn === 'function') storageListeners.add(fn);
      },
      removeListener: function (fn) {
        storageListeners.delete(fn);
      },
      hasListener: function (fn) {
        return storageListeners.has(fn);
      }
    }
  };

  // Called by Flutter when storage changes in either WebView
  window.__dntOnStorageChanged = function (changes) {
    if (!changes || typeof changes !== 'object') return;
    storageListeners.forEach((fn) => {
      try {
        fn(changes, 'local');
      } catch (err) {
        console.error('[DNT Bridge] storage.onChanged listener error:', err);
      }
    });
  };

  // Called by Flutter to dispatch a runtime message into this WebView
  window.__dntDispatchMessage = function (requestId, message) {
    let responded = false;
    let asyncPending = false;

    const replyOnce = (payload, errorMsg) => {
      if (responded) return;
      responded = true;
      if (hasFlutterBridge()) {
        window.flutter_inappwebview
          .callHandler('chrome_message_reply', {
            requestId: requestId,
            response: payload === undefined ? null : payload,
            error: errorMsg || null
          })
          .catch(() => {});
      }
    };

    const sender = {
      id: runtimeApi.id,
      tab: { id: 1, url: location.href, active: true }
    };

    for (const listener of Array.from(messageListeners)) {
      try {
        const ret = listener(message, sender, (resp) => replyOnce(resp, null));
        if (ret === true) {
          asyncPending = true;
        } else if (ret && typeof ret.then === 'function') {
          asyncPending = true;
          ret.then((val) => replyOnce(val, null)).catch((e) => replyOnce(null, String(e?.message || e)));
        }
      } catch (err) {
        console.error('[DNT Bridge] onMessage listener error:', err);
      }
    }

    if (!responded && !asyncPending) {
      replyOnce(null, null);
    }
  };

  // ---- Native Clipboard Polyfill ----
  try {
    const origClipboard = navigator.clipboard;
    const customWriteText = async (text) => {
      try {
        if (hasFlutterBridge()) {
          await callNative('native_copy_text', String(text ?? ''));
          return;
        }
      } catch (_) {}
      if (origClipboard && typeof origClipboard.writeText === 'function') {
        return origClipboard.writeText(text);
      }
    };
    if (!navigator.clipboard) {
      Object.defineProperty(navigator, 'clipboard', {
        value: { writeText: customWriteText },
        configurable: true
      });
    } else {
      try {
        navigator.clipboard.writeText = customWriteText;
      } catch (_) {}
    }
  } catch (_) {}

  // ---- Intercept Blob Downloads (Excel / PDF export) -> Native Share/Save ----
  document.addEventListener(
    'click',
    (e) => {
      const a = e.target && e.target.closest ? e.target.closest('a[download]') : null;
      if (!a || !a.href || !a.href.startsWith('blob:')) return;
      if (!hasFlutterBridge()) return;
      e.preventDefault();
      e.stopPropagation();
      const filename = a.getAttribute('download') || 'vnedu_export.xlsx';
      fetch(a.href)
        .then((r) => r.blob())
        .then((blob) => {
          const reader = new FileReader();
          reader.onloadend = () => {
            callNative('native_save_file', {
              filename: filename,
              dataUrl: String(reader.result || '')
            }).catch(() => {});
          };
          reader.readAsDataURL(blob);
        })
        .catch(() => {});
    },
    true
  );

  // ---- Hide desktop floating panel on mobile vnEdu page (since mobile has dedicated Công cụ tab) ----
  if (location.hostname !== '127.0.0.1' && location.hostname !== 'localhost') {
    const style = document.createElement('style');
    style.id = 'dnt-mobile-hide-floating-panel';
    style.textContent = `
      #vnedu-floating-panel-container {
        display: none !important;
      }
    `;
    (document.head || document.documentElement).appendChild(style);
  }
})();
