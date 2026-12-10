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

  // ---- Native Clipboard Polyfill (Text + Rich HTML Table + execCommand fallback) ----
  try {
    const origClipboard = navigator.clipboard;
    const origWriteText = origClipboard && typeof origClipboard.writeText === 'function'
      ? origClipboard.writeText.bind(origClipboard) : null;
    const origWrite = origClipboard && typeof origClipboard.write === 'function'
      ? origClipboard.write.bind(origClipboard) : null;

    const htmlToPlainTable = (htmlStr) => {
      try {
        const tmp = document.createElement('div');
        tmp.innerHTML = String(htmlStr || '');
        const rows = tmp.querySelectorAll('tr');
        if (rows.length > 0) {
          const lines = [];
          rows.forEach((tr) => {
            const cells = Array.from(tr.querySelectorAll('th, td')).map((td) =>
              String(td.textContent || '').replace(/\s+/g, ' ').trim()
            );
            if (cells.some(Boolean)) lines.push(cells.join('\t'));
          });
          if (lines.length > 0) return lines.join('\n');
        }
        return String(tmp.innerText || tmp.textContent || '').trim();
      } catch (_) {
        return String(htmlStr || '').replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim();
      }
    };

    const customWriteText = async (text) => {
      const str = String(text ?? '');
      if (hasFlutterBridge()) {
        await callNative('native_copy_text', str);
        return;
      }
      if (origWriteText) return origWriteText(str);
    };

    const customWrite = async (items) => {
      if (hasFlutterBridge() && Array.isArray(items) && items.length > 0) {
        let plainText = '';
        let htmlText = '';
        for (const item of items) {
          if (!item || typeof item.getType !== 'function') continue;
          const types = Array.isArray(item.types) ? item.types : [];
          if (types.includes('text/plain')) {
            try {
              const b = await item.getType('text/plain');
              if (b) plainText = await b.text();
            } catch (_) {}
          }
          if (types.includes('text/html')) {
            try {
              const b = await item.getType('text/html');
              if (b) htmlText = await b.text();
            } catch (_) {}
          }
        }
        if (!plainText && htmlText) {
          plainText = htmlToPlainTable(htmlText);
        }
        if (plainText || htmlText) {
          await callNative('native_copy_rich', { text: plainText, html: htmlText });
          return;
        }
      }
      if (origWrite) return origWrite(items);
    };

    const customClipboardObj = {
      writeText: customWriteText,
      write: customWrite,
      readText: origClipboard && typeof origClipboard.readText === 'function'
        ? origClipboard.readText.bind(origClipboard)
        : async () => ''
    };

    try {
      Object.defineProperty(navigator, 'clipboard', {
        get: () => customClipboardObj,
        configurable: true
      });
    } catch (_) {}

    try {
      if (typeof Clipboard !== 'undefined' && Clipboard.prototype) {
        Object.defineProperty(Clipboard.prototype, 'writeText', {
          value: customWriteText,
          configurable: true,
          writable: true
        });
        Object.defineProperty(Clipboard.prototype, 'write', {
          value: customWrite,
          configurable: true,
          writable: true
        });
      }
    } catch (_) {}

    // Intercept document.execCommand('copy') fallback for Android WebView
    try {
      const origExecCommand = document.execCommand ? document.execCommand.bind(document) : null;
      document.execCommand = function (cmd, showUI, value) {
        if (String(cmd || '').toLowerCase() === 'copy' && hasFlutterBridge()) {
          try {
            let txt = '';
            let html = '';
            const ae = document.activeElement;
            if (ae && (ae.tagName === 'TEXTAREA' || ae.tagName === 'INPUT') && typeof ae.value === 'string') {
              const s = ae.selectionStart;
              const e = ae.selectionEnd;
              txt = (typeof s === 'number' && typeof e === 'number' && e > s)
                ? ae.value.substring(s, e)
                : ae.value;
            }
            if (!txt) {
              const sel = window.getSelection ? window.getSelection() : null;
              if (sel && sel.rangeCount > 0) {
                const container = document.createElement('div');
                container.appendChild(sel.getRangeAt(0).cloneContents());
                html = container.innerHTML || '';
                txt = htmlToPlainTable(html) || sel.toString() || '';
              }
            }
            if (txt || html) {
              if (html) {
                callNative('native_copy_rich', { text: txt, html: html }).catch(() => {});
              } else {
                callNative('native_copy_text', txt).catch(() => {});
              }
              return true;
            }
          } catch (_) {}
        }
        return origExecCommand ? origExecCommand(cmd, showUI, value) : false;
      };
    } catch (_) {}
  } catch (_) {}

  // ---- Native Share File Helper & Blob/Data URL Download Interceptor ----
  const __dntBlobCache = new Map();
  try {
    if (typeof URL !== 'undefined' && typeof URL.createObjectURL === 'function') {
      const origCreateObjUrl = URL.createObjectURL.bind(URL);
      URL.createObjectURL = function (obj) {
        const u = origCreateObjUrl(obj);
        if (u && obj instanceof Blob) {
          __dntBlobCache.set(u, obj);
        }
        return u;
      };
    }
    if (typeof URL !== 'undefined' && typeof URL.revokeObjectURL === 'function') {
      const origRevokeObjUrl = URL.revokeObjectURL.bind(URL);
      URL.revokeObjectURL = function (u) {
        setTimeout(() => {
          __dntBlobCache.delete(u);
          try { origRevokeObjUrl(u); } catch (_) {}
        }, 5000);
      };
    }
  } catch (_) {}

  function blobToDataUrl(blob) {
    return new Promise((resolve, reject) => {
      try {
        const reader = new FileReader();
        reader.onloadend = () => resolve(String(reader.result || ''));
        reader.onerror = (err) => reject(err);
        reader.readAsDataURL(blob);
      } catch (e) {
        reject(e);
      }
    });
  }

  window.__dntShareFile = async function (input, filename, mimeType) {
    if (!hasFlutterBridge()) return false;
    const safeFile = String(filename || 'vnedu_export.xlsx');
    let dataUrl = '';
    if (typeof input === 'string' && input.startsWith('data:')) {
      dataUrl = input;
    } else if (input instanceof Blob) {
      dataUrl = await blobToDataUrl(input);
    } else if (input instanceof Uint8Array || input instanceof ArrayBuffer) {
      const blob = new Blob([input], { type: mimeType || 'application/octet-stream' });
      dataUrl = await blobToDataUrl(blob);
    } else {
      return false;
    }
    if (!dataUrl || !dataUrl.includes(',')) return false;
    return await callNative('native_save_file', {
      filename: safeFile,
      dataUrl: dataUrl
    });
  };

  document.addEventListener(
    'click',
    (e) => {
      const a = e.target && e.target.closest ? e.target.closest('a[download]') : null;
      if (!a || !a.href || (!a.href.startsWith('blob:') && !a.href.startsWith('data:'))) return;
      if (!hasFlutterBridge()) return;
      e.preventDefault();
      e.stopPropagation();
      const filename = a.getAttribute('download') || 'vnedu_export.xlsx';
      if (a.href.startsWith('data:')) {
        window.__dntShareFile(a.href, filename).catch(() => {});
        return;
      }
      const cachedBlob = __dntBlobCache.get(a.href);
      if (cachedBlob) {
        window.__dntShareFile(cachedBlob, filename).catch(() => {});
        return;
      }
      fetch(a.href)
        .then((r) => r.blob())
        .then((blob) => window.__dntShareFile(blob, filename))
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
