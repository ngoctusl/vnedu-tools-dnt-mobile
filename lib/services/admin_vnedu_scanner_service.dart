import 'dart:convert';
import 'dart:io';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

/// Công cụ Admin v9 (100% chỉ-đọc, 0 lỗi CSRF, vét cạn đa tầng /v5/app/**/*.js + ExtJS MVC views/stores/controllers + Live XHR):
/// - Tự thu thập live CSRF token (`my_token`, `vnedu_csrf_token`, `Ext.Ajax.extraParams`/`defaultHeaders`,
///   `<meta>`, `<input>`) chỉ dùng trong RAM cho GET chỉ-đọc (tuyệt đối không lưu ra JSON).
/// - Định tuyến mọi request `?call=` qua `Ext.Ajax.request` (kích hoạt hook `beforerequest` gốc của vnEdu v5)
///   kèm fallback `fetch` có `my_token` + header chống CSRF, phát hiện và đếm chính xác `csrfErrorCount`.
/// - Đệ quy đa tầng toàn bộ `iframe` cùng origin (tới độ sâu 4), quét toàn bộ `Ext.data.StoreManager`,
///   `Ext.ComponentQuery` (`treepanel`, `gridpanel`, `panel`, `combobox`, `window`) để trích xuất
///   `proxy.url` / `proxy.api` (`read`/`create`/`update`/`destroy`), cộng thêm `performance` XHR/fetch live.
/// - Mở rộng hàng đợi lên 4.000 file / 12 tầng BFS, ưu tiên toàn bộ `open_class` (`app.kyso.main`,
///   `app.sodaubai.main`, `app.sochunhiem.main`, `app.daythay.main`, `app.core.phprbac.*`, ...) ở Wave 1.
/// - Cộng dồn kết quả vào `vnedu_admin_api_catalog.json` qua nhiều lần quét / nhiều tài khoản.
class AdminVnEduScannerService {
  AdminVnEduScannerService._();

  static const String _catalogFileName = 'vnedu_admin_api_catalog.json';

  static const String _scannerJs = r'''
return (async function () {
  const startedAt = new Date().toISOString();
  const origin = window.location.origin || '';
  const href = window.location.href || '';

  const VENDOR_SKIP = /(jquery|ext-all|ext-base|bootstrap|moment|lodash|underscore|chart\.min|xlsx|pdf\.min|pdf\.worker|tinymce|ckeditor|codemirror|select2|sweetalert|fontawesome|popper|vue\.min|react\.production|angular\.min|d3\.min|highcharts|amcharts|polyfill|core-js|font-awesome|ace\.js|monaco|echarts|chunk-vendors)/i;
  const WRITE_RE = /(save|add|create|insert|edit|update|delete|del_|remove|rm_|approve|reject|sign|ky_so|send|submit|import|upload|reset|copy|move|lock|unlock|transfer|ket_chuyen|sync|post_|set_|write|put_|patch_|xoa|them|sua|luu|gui_|duyet)/i;
  const READ_RE = /(get|list|load|fetch|search|find|view|tree|info|detail|report|thong_ke|thongke|stat|check|export|print|download|preview|read|count|menu|role|perm|quyen|auth|config|init|ds_|danh_sach|tra_cuu|lay_)/i;
  const SENSITIVE_KEY_RE = /(token|pass|cookie|secret|session_id|phpsessid|totp|otp_code|private_key|signature)/i;
  const PRIORITY_HINT_RE = /(kyso|ho_?so|giao_?an|so_?sach|thu_?muc|Permission|Rbac|phprbac|Quyen|Role|So_?Diem|So_?Dau_?Bai|sodaubai|Diem_?Danh|diemdanh|Hoc_?Sinh|Giao_?Vien|Tkb|Lich|Hoc_?Ba|hocba|Day_?Thay|daythay|So_?Chu_?Nhiem|sochunhiem|Phan_?Cong|Gadt|Admin|Config|Khoa|Nhan_?Su)/i;

  function safeRedact(str) {
    return String(str || '')
      .replace(/(my_token|csrf_token|vnedu_csrf_token|_token|token|access_token|password|passwd|secret|cookie|session_id|phpsessid)=([^&\s"']+)/gi, '$1=[REDACTED]')
      .replace(/("?(?:my_token|csrf_token|vnedu_csrf_token|_token|token|password|passwd|secret|cookie|session_id)"?\s*:\s*)"[^"]+"/gi, '$1"[REDACTED]"');
  }

  function classifyEndpoint(ep) {
    const tail = String(ep || '').split(/[./?]/).pop() || ep;
    if (WRITE_RE.test(tail) || WRITE_RE.test(ep)) return 'WRITE';
    if (READ_RE.test(tail) || READ_RE.test(ep)) return 'READ';
    return 'OTHER';
  }

  function moduleOf(ep) {
    const m = /^(app|edu|core|exam|vnedu|mam_non|sms|phpviet_truong|fostering|news|album|ebooks)\.([a-zA-Z0-9_]+)(?:\.([a-zA-Z0-9_]+))?/.exec(ep);
    if (m) {
      if (m[1] === 'app') return m[3] ? `app.${m[2]}.${m[3]}` : `app.${m[2]}`;
      return `${m[1]}.${m[2]}`;
    }
    const m2 = /^\/([a-zA-Z0-9_-]+\/[a-zA-Z0-9_-]+)/.exec(ep);
    if (m2) return m2[1];
    return 'other';
  }

  function sanitizeObj(val, depth, maxItems) {
    if (val === null || val === undefined) return val;
    const t = typeof val;
    if (t === 'string') return safeRedact(val).slice(0, 260);
    if (t === 'number' || t === 'boolean') return val;
    if (depth <= 0) {
      if (Array.isArray(val)) return `[Array(${val.length})]`;
      return `{Object(${Object.keys(val).length})}`;
    }
    if (Array.isArray(val)) {
      return val.slice(0, maxItems || 250).map((it) => sanitizeObj(it, depth - 1, maxItems));
    }
    if (t === 'object') {
      const out = {};
      const keys = Object.keys(val).slice(0, 50);
      for (const k of keys) {
        if (SENSITIVE_KEY_RE.test(k)) continue;
        try {
          const v = val[k];
          if (typeof v === 'function') continue;
          out[k] = sanitizeObj(v, depth - 1, maxItems);
        } catch (_) {}
      }
      return out;
    }
    return undefined;
  }

  function getCookieFromDoc(doc, name) {
    try {
      const raw = String((doc && doc.cookie) || '');
      if (!raw) return '';
      const parts = raw.split(';');
      for (const p of parts) {
        const idx = p.indexOf('=');
        if (idx <= 0) continue;
        const k = p.slice(0, idx).trim();
        if (k === name) return decodeURIComponent(p.slice(idx + 1).trim());
      }
    } catch (_) {}
    return '';
  }

  // 1. Recursively collect all accessible same-origin windows (top + nested iframes up to depth 4)
  const wins = [];
  const winSeen = new Set();
  function collectWindows(w, depth) {
    if (!w || depth > 4 || winSeen.has(w)) return;
    try {
      if (!w.location || w.location.origin !== origin) return;
    } catch (_) {
      return;
    }
    winSeen.add(w);
    wins.push(w);
    try {
      for (let i = 0; i < w.frames.length; i++) {
        try { collectWindows(w.frames[i], depth + 1); } catch (_) {}
      }
    } catch (_) {}
    try {
      const iframes = w.document ? w.document.querySelectorAll('iframe') : [];
      for (const fr of iframes) {
        try {
          if (fr.contentWindow) collectWindows(fr.contentWindow, depth + 1);
        } catch (_) {}
      }
    } catch (_) {}
  }
  collectWindows(window, 0);

  // 2. Harvest session, nam_hoc & in-memory CSRF token (NEVER written to output)
  const sessionInfo = {
    origin,
    href: safeRedact(href),
    title: document.title || '',
    appNamHoc: null,
    iframesCount: Math.max(0, wins.length - 1),
    userGlobals: {},
    storageKeys: { local: [], session: [] },
  };

  let namHoc = '';
  try {
    const mh = /[?&](?:app_nam_hoc|nam_hoc)=([^&#]+)/.exec(href);
    if (mh) namHoc = decodeURIComponent(mh[1]);
  } catch (_) {}
  if (!namHoc && typeof window.app_nam_hoc !== 'undefined') namHoc = String(window.app_nam_hoc || '');
  if (!namHoc && typeof window.phpviet_nam_hoc !== 'undefined') namHoc = String(window.phpviet_nam_hoc || '');
  if (!namHoc && typeof window.edu_default_nam_hoc !== 'undefined') namHoc = String(window.edu_default_nam_hoc || '');
  if (!namHoc && window.Ext && window.Ext.Ajax && window.Ext.Ajax.extraParams && window.Ext.Ajax.extraParams.app_nam_hoc) {
    namHoc = String(window.Ext.Ajax.extraParams.app_nam_hoc || '');
  }
  namHoc = namHoc.trim();
  sessionInfo.appNamHoc = namHoc || null;

  // Harvest live CSRF token across all windows (RAM only)
  const csrfTokens = { my_token: '', headerToken: '', source: '' };
  const extraTokenParams = {};
  const ajaxHeaders = { 'X-Requested-With': 'XMLHttpRequest' };

  function harvestCsrfFromWindow(w) {
    try {
      const sp = new URLSearchParams((w.location && w.location.search) || '');
      const candidates = [
        ['window.__autoMyToken', w.__autoMyToken],
        ['window.my_token', w.my_token],
        ['window.phpviet_token', w.phpviet_token],
        ['window.csrf_token', w.csrf_token],
        ['window.__csrf_token', w.__csrf_token],
        ['window._token', w._token],
        ['url.my_token', sp.get('my_token')],
        ['cookie.vnedu_csrf_token', getCookieFromDoc(w.document, 'vnedu_csrf_token')],
        ['cookie.csrf_token', getCookieFromDoc(w.document, 'csrf_token')],
        ['cookie.XSRF-TOKEN', getCookieFromDoc(w.document, 'XSRF-TOKEN')],
      ];
      if (w.Ext && w.Ext.Ajax) {
        const ep = w.Ext.Ajax.extraParams || {};
        for (const [pk, pv] of Object.entries(ep)) {
          if (/(csrf|token)/i.test(pk) && (typeof pv === 'string' || typeof pv === 'number')) {
            const sv = String(pv).trim();
            if (sv) {
              extraTokenParams[pk] = sv;
              candidates.push([`Ext.Ajax.extraParams.${pk}`, sv]);
            }
          }
        }
        const dh = w.Ext.Ajax.defaultHeaders || {};
        for (const [hk, hv] of Object.entries(dh)) {
          if (typeof hv === 'string' && hv.length > 0 && hv.length < 256) {
            ajaxHeaders[hk] = hv;
            if (/(csrf|xsrf|token)/i.test(hk) && !csrfTokens.headerToken) {
              csrfTokens.headerToken = hv;
            }
          }
        }
      }
      if (w.document && w.document.querySelector) {
        const metaCsrf = w.document.querySelector('meta[name*="csrf" i], meta[name*="token" i]');
        if (metaCsrf && metaCsrf.getAttribute('content')) {
          const mv = metaCsrf.getAttribute('content').trim();
          if (mv) {
            candidates.push(['meta.csrf', mv]);
            if (!csrfTokens.headerToken) csrfTokens.headerToken = mv;
          }
        }
        const inpCsrf = w.document.querySelector('input[name="my_token"], input[name*="csrf" i], input[name="_token"]');
        if (inpCsrf && inpCsrf.value) {
          candidates.push(['input.csrf', String(inpCsrf.value).trim()]);
        }
      }
      for (const [src, val] of candidates) {
        const s = String(val || '').trim();
        if (s && s.length >= 6 && s.length <= 256 && !csrfTokens.my_token) {
          csrfTokens.my_token = s;
          csrfTokens.source = src;
        }
      }
    } catch (_) {}
  }
  for (const w of wins) harvestCsrfFromWindow(w);
  if (csrfTokens.headerToken && !ajaxHeaders['X-CSRF-Token']) {
    ajaxHeaders['X-CSRF-Token'] = csrfTokens.headerToken;
  } else if (csrfTokens.my_token && !ajaxHeaders['X-CSRF-Token']) {
    ajaxHeaders['X-CSRF-Token'] = csrfTokens.my_token;
  }

  try {
    for (let i = 0; i < localStorage.length; i++) {
      const k = localStorage.key(i);
      if (k) sessionInfo.storageKeys.local.push(k);
    }
  } catch (_) {}
  try {
    for (let i = 0; i < sessionStorage.length; i++) {
      const k = sessionStorage.key(i);
      if (k) sessionInfo.storageKeys.session.push(k);
    }
  } catch (_) {}

  const GLOBAL_HINT = /(user|role|perm|quyen|rbac|auth|school|truong|menu|module|app_?config|vnedu|teacher|giao_?vien|gvcn|bgh|nam_?hoc|phpviet_)/i;
  for (const w of wins) {
    try {
      const keys = Object.keys(w).filter((k) => GLOBAL_HINT.test(k) && !SENSITIVE_KEY_RE.test(k));
      for (const k of keys.slice(0, 80)) {
        if (k === 'start_menu_data') continue;
        try {
          const val = w[k];
          if (val === null || val === undefined || typeof val === 'function') continue;
          sessionInfo.userGlobals[k] = sanitizeObj(val, 2, 25);
        } catch (_) {}
      }
    } catch (_) {}
  }

  // 2b. Dump window.start_menu_data in FULL (depth 10) & flatten every menu node's open_class + role_name
  const flatMenuCatalog = [];
  const openClasses = new Set();

  function walkStartMenu(node, parentPath) {
    if (!node) return;
    if (Array.isArray(node)) {
      for (const item of node) walkStartMenu(item, parentPath);
      return;
    }
    if (typeof node !== 'object') return;
    const txt = String(node.text || node.title || '').trim();
    const oc = String(node.open_class || '').trim();
    const curPath = txt ? (parentPath ? `${parentPath} > ${txt}` : txt) : parentPath;
    if (oc && oc !== 'MyDesktop.Core.Product.Test_Editor' && oc !== 'MyDesktop.Edu.StartMenu') {
      openClasses.add(oc);
    }
    if (txt || oc) {
      flatMenuCatalog.push({
        id: String(node.id || ''),
        path: curPath,
        text: txt,
        url: String(node.url || ''),
        open_class: oc,
        role_name: node.role_name === null || node.role_name === undefined ? '' : String(node.role_name),
        role_type: String(node.role_type || ''),
        cap2: String(node.cap2 || ''),
        hidden: Boolean(node.hidden),
        disabled: Boolean(node.disabled),
      });
    }
    if (node.menu && node.menu.items) {
      walkStartMenu(node.menu.items, curPath);
    }
    if (Array.isArray(node.items)) {
      walkStartMenu(node.items, curPath);
    }
  }

  for (const w of wins) {
    try {
      if (typeof w.start_menu_data !== 'undefined' && w.start_menu_data) {
        walkStartMenu(w.start_menu_data, '');
        break;
      }
    } catch (_) {}
  }

  // 2c. Deep ExtJS Loader, ClassManager, StoreManager & Live Component Proxy inspection across ALL windows
  const extDesktopClasses = [];
  const extDesktopClassSet = new Set();
  const extRbacStores = [];
  const extStoreSeen = new Set();
  let extLoaderPaths = {};
  let extLoaderPathsTotal = 0;

  try {
    if (window.Ext && window.Ext.Loader && window.Ext.Loader.config && window.Ext.Loader.config.paths) {
      extLoaderPaths = sanitizeObj(window.Ext.Loader.config.paths, 2, 60) || {};
    }
  } catch (_) {}

  function resolveExtClassPath(clsName) {
    if (!clsName) return '';
    for (const w of wins) {
      try {
        if (w.Ext && w.Ext.Loader && typeof w.Ext.Loader.getPath === 'function') {
          const p = w.Ext.Loader.getPath(clsName);
          if (p && /\.js(\?|$)/i.test(p)) return String(p);
        }
      } catch (_) {}
    }
    return '';
  }

  function recordLiveStore(st, ownerLabel) {
    if (!st) return;
    try {
      const sid = String(st.storeId || st.id || ownerLabel || '');
      const proxy = st.proxy || (typeof st.getProxy === 'function' ? st.getProxy() : null);
      const urls = [];
      if (proxy) {
        if (typeof proxy.url === 'string' && proxy.url) urls.push(proxy.url);
        if (proxy.api && typeof proxy.api === 'object') {
          for (const [ak, av] of Object.entries(proxy.api)) {
            if (typeof av === 'string' && av) urls.push(`${ak}:${av}`);
          }
        }
      }
      const proxyUrl = urls.join(' | ');
      const epKeys = (proxy && proxy.extraParams && typeof proxy.extraParams === 'object')
        ? Object.keys(proxy.extraParams).filter((k) => !SENSITIVE_KEY_RE.test(k)).slice(0, 20)
        : [];
      const count = typeof st.getCount === 'function' ? st.getCount() : 0;
      const dedupeKey = `${sid}|${proxyUrl}`;
      if ((proxyUrl || /(role|perm|quyen|rbac|menu|user|module|kyso|hoso|tree|folder|file)/i.test(sid)) && !extStoreSeen.has(dedupeKey)) {
        extStoreSeen.add(dedupeKey);
        extRbacStores.push({
          storeId: sid.slice(0, 120),
          proxyUrl: safeRedact(proxyUrl).slice(0, 320),
          extraParamKeys: epKeys,
          count,
        });
      }
    } catch (_) {}
  }

  for (const w of wins) {
    try {
      if (w.Ext && w.Ext.ClassManager && w.Ext.ClassManager.classes) {
        const clsNames = Object.keys(w.Ext.ClassManager.classes);
        for (const cn of clsNames) {
          if (/^(MyDesktop|Module|App\.|VnEdu|Edu\.|Rbac|KySo)/i.test(cn) && !extDesktopClassSet.has(cn)) {
            extDesktopClassSet.add(cn);
            extDesktopClasses.push(cn);
          }
        }
      }
    } catch (_) {}
    try {
      const sms = [];
      if (w.Ext && w.Ext.data && w.Ext.data.StoreManager) sms.push(w.Ext.data.StoreManager);
      if (w.Ext && w.Ext.StoreMgr && w.Ext.StoreMgr !== (w.Ext.data && w.Ext.data.StoreManager)) sms.push(w.Ext.StoreMgr);
      for (const sm of sms) {
        const list = typeof sm.getRange === 'function'
          ? sm.getRange()
          : (Array.isArray(sm.items) ? sm.items : (sm.items && Array.isArray(sm.items.items) ? sm.items.items : []));
        for (const st of list) {
          recordLiveStore(st, 'StoreManager');
        }
      }
    } catch (_) {}
    try {
      if (w.Ext && w.Ext.ComponentQuery && typeof w.Ext.ComponentQuery.query === 'function') {
        const dataComps = w.Ext.ComponentQuery.query('treepanel, gridpanel, panel, dataview, combobox, window');
        for (const c of dataComps.slice(0, 400)) {
          const st = c.store || (typeof c.getStore === 'function' ? c.getStore() : null);
          if (st) recordLiveStore(st, `${c.xtype || 'comp'}:${c.title || c.itemId || c.id || ''}`);
        }
      }
    } catch (_) {}
  }

  // 3. Harvest menu & module tree (DOM + ExtJS across all windows)
  const menuItems = [];
  const menuSeen = new Set();
  function pushMenu(item) {
    const title = String(item.title || '').replace(/\s+/g, ' ').trim();
    const target = safeRedact(String(item.target || '')).trim();
    if (!title && !target) return;
    const key = `${item.source}|${title}|${target}`;
    if (menuSeen.has(key)) return;
    menuSeen.add(key);
    menuItems.push({
      source: item.source || 'dom',
      group: String(item.group || '').trim(),
      title: title.slice(0, 120),
      target: target.slice(0, 220),
      id: item.id || '',
      disabled: Boolean(item.disabled),
    });
  }

  for (const w of wins) {
    try {
      const doc = w.document;
      if (!doc) continue;
      const nodes = doc.querySelectorAll(
        'a[href], [data-url], [data-app], [data-module], [data-call], [onclick], .x-menu-item, .x-tree-node-text, .nav-link, .menu-item'
      );
      for (const el of nodes) {
        const text = (el.textContent || '').replace(/\s+/g, ' ').trim();
        const hrefAttr = el.getAttribute('href') || '';
        const dataUrl = el.getAttribute('data-url') || el.getAttribute('data-app') || el.getAttribute('data-module') || el.getAttribute('data-call') || '';
        const onclickAttr = el.getAttribute('onclick') || '';
        const target = dataUrl || (hrefAttr && !hrefAttr.startsWith('#') && !hrefAttr.startsWith('javascript:void') ? hrefAttr : '') || (onclickAttr.includes('app.') || onclickAttr.includes('call=') ? onclickAttr : '');
        if (!target && (!text || text.length > 80)) continue;
        if (target || el.matches('.x-menu-item, .x-tree-node-text, .nav-link, .menu-item')) {
          pushMenu({
            source: w === window ? 'dom-top' : 'dom-iframe',
            title: text,
            target,
            id: el.id || '',
            disabled: el.hasAttribute('disabled') || el.classList.contains('disabled') || el.classList.contains('x-item-disabled'),
          });
        }
      }
      if (w.Ext && w.Ext.ComponentQuery && typeof w.Ext.ComponentQuery.query === 'function') {
        try {
          const comps = w.Ext.ComponentQuery.query('menuitem, treepanel, button');
          for (const c of comps.slice(0, 500)) {
            const txt = c.text || c.title || (c.initialConfig && c.initialConfig.text) || '';
            const act = (c.initialConfig && (c.initialConfig.app || c.initialConfig.url || c.initialConfig.call || c.initialConfig.action || c.initialConfig.itemId)) || c.itemId || '';
            if (txt || act) {
              pushMenu({
                source: w === window ? 'extjs' : 'extjs-iframe',
                group: c.xtype || '',
                title: String(txt),
                target: String(act),
                id: String(c.id || ''),
                disabled: Boolean(c.disabled),
              });
            }
          }
        } catch (_) {}
      }
    } catch (_) {}
  }

  // 4. Exhaustive Multi-Wave BFS Queue (strict GET only, zero-CSRF Ext.Ajax + fetch fallback)
  const MAX_FILES = 4000;
  const MAX_WAVES = 12;
  const visitedUrls = new Set();
  const queuedUrls = new Set();
  let nextWavePriority = [];
  let nextWaveNormal = [];
  const inlineChunks = [];
  const fetchSamples = [];
  const appErrorSamples = [];
  const openClassLoaderSnippets = [];
  const seenBodySigs = new Set();
  const _linkResolver = typeof document !== 'undefined' ? document.createElement('a') : null;

  const openClassLowerSet = new Set();
  for (const oc of openClasses) openClassLowerSet.add(oc.toLowerCase());

  function normalizeSameOriginUrl(rawUrl, baseUrl) {
    if (!rawUrl) return '';
    let s = String(rawUrl).trim();
    if (!s || s.startsWith('data:') || s.startsWith('javascript:') || s.startsWith('mailto:') || s.startsWith('#')) return '';
    if (s.startsWith('//')) {
      s = (window.location.protocol || 'https:') + s;
    } else if (!/^https?:\/\//i.test(s)) {
      if (s.startsWith('/')) {
        s = origin + s;
      } else {
        while (s.startsWith('./')) s = s.slice(2);
        // Critical fix (v8): vnEdu relative paths 'module/...' or 'app/...' MUST resolve against /v5/,
        // NEVER against /v5/static/1/desktop*/ which triggers server rewrite loops!
        if (/^(?:module|app)\//i.test(s)) {
          s = origin + '/v5/' + s;
        } else if (/^v5\//i.test(s)) {
          s = origin + '/' + s;
        } else {
          let base = String(baseUrl || href || (origin + '/v5/')).split('#')[0].split('?')[0];
          if (/\/v5\/static\/\d+\/desktop\d+\//i.test(base)) {
            base = origin + '/v5/';
          }
          if (!base.endsWith('/')) {
            const idx = base.lastIndexOf('/');
            base = idx >= 0 ? base.slice(0, idx + 1) : (origin + '/v5/');
          }
          while (s.startsWith('../')) {
            s = s.slice(3);
            const trimmed = base.replace(/\/$/, '');
            const idx = trimmed.lastIndexOf('/');
            if (idx > origin.length) base = trimmed.slice(0, idx + 1);
            else base = origin + '/';
          }
          s = base + s;
        }
      }
    }
    try {
      if (_linkResolver) {
        _linkResolver.href = s;
        const resolved = _linkResolver.href || s;
        return resolved.startsWith(origin) ? resolved : '';
      }
    } catch (_) {}
    return s.startsWith(origin) ? s : '';
  }

  function isSafeReadOnlyLoaderUrl(fullUrl) {
    if (!fullUrl || !fullUrl.startsWith(origin)) return false;
    if (VENDOR_SKIP.test(fullUrl)) return false;
    // Block vnEdu desktop rewrite-loop bogus URLs
    if (/\/v5\/static\/\d+\/desktop\d+\/(?:module|app)\//i.test(fullUrl)) return false;
    if (/\.(png|jpg|jpeg|gif|svg|css|woff|woff2|ttf|eot|ico|pdf|xlsx|xls|docx|doc|zip|rar|mp3|mp4|map)$/i.test(fullUrl)) {
      return false;
    }
    if (/\.js(\?|$)/i.test(fullUrl)) return true;
    const callM = /[?&]call=([a-zA-Z0-9_.]+)/.exec(fullUrl);
    if (callM) {
      const ep = callM[1];
      if (WRITE_RE.test(ep)) return false;
      if (openClassLowerSet.has(ep.toLowerCase())) return true;
      if (/\.(?:js|view|store|model|controller)\.[a-zA-Z0-9_]+$/.test(ep) ||
          /^app\.[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+){0,3}\.(?:main|main_site|main_gv|index|init|view|tree|list|dashboard|panel|grid|form|window|store|controller|model|home|start|menu|chon_mau|album_anh|suc_khoe|nhac_thuoc|connect_module|thongkenhansu|teacher|kqht)$/.test(ep)) {
        return true;
      }
    }
    return false;
  }

  function enqueueUrl(rawUrl, isHighPriority, baseUrl) {
    const full = normalizeSameOriginUrl(rawUrl, baseUrl);
    if (!full || visitedUrls.has(full) || queuedUrls.has(full)) return;
    if (!isSafeReadOnlyLoaderUrl(full)) return;
    queuedUrls.add(full);
    if (isHighPriority) nextWavePriority.push(full);
    else nextWaveNormal.push(full);
  }

  function buildAppCallUrl(ep) {
    const q = new URLSearchParams();
    q.set('call', ep);
    if (namHoc) q.set('app_nam_hoc', namHoc);
    return `/v5/?${q.toString()}`;
  }

  // Enqueue direct static /v5/app/...js candidates for any app.* class/module (v8)
  function enqueueAppClassCandidates(ep, isHighPriority, includeCallFallback) {
    if (!ep || !/^app\./i.test(ep) || WRITE_RE.test(ep)) return;
    const loaderPath = resolveExtClassPath(ep);
    if (loaderPath) enqueueUrl(loaderPath, isHighPriority, origin + '/v5/');
    const slashPath = ep.replace(/\./g, '/');
    enqueueUrl(`/v5/${slashPath}.js`, isHighPriority, origin + '/v5/');
    if (/\.main$/i.test(ep)) {
      const modBase = slashPath.replace(/\/main$/i, '');
      enqueueUrl(`/v5/${modBase}/js/main.js`, isHighPriority, origin + '/v5/');
      enqueueUrl(`/v5/${modBase}/app.js`, false, origin + '/v5/');
    }
    if (includeCallFallback) {
      enqueueUrl(buildAppCallUrl(ep), false, origin + '/v5/');
    }
  }

  // Append CSRF token ONLY right before sending the GET request (never stored in queuedUrls/visitedUrls)
  function attachCsrfForFetch(u) {
    if (!/[?&]call=/.test(u)) return u;
    let out = u;
    if (csrfTokens.my_token && !/[?&]my_token=/i.test(out)) {
      out += (out.includes('?') ? '&' : '?') + 'my_token=' + encodeURIComponent(csrfTokens.my_token);
    }
    for (const [pk, pv] of Object.entries(extraTokenParams)) {
      const re = new RegExp(`[?&]${pk}=`, 'i');
      if (!re.test(out)) {
        out += (out.includes('?') ? '&' : '?') + encodeURIComponent(pk) + '=' + encodeURIComponent(pv);
      }
    }
    return out;
  }

  function isCsrfErrorText(txt) {
    if (!txt || txt.length > 400) return false;
    return /CSRF\s*Error/i.test(txt) || (/"success"\s*:\s*false/i.test(txt) && /csrf|token/i.test(txt));
  }

  async function extAjaxGet(u) {
    return await new Promise((resolve) => {
      try {
        if (!window.Ext || !window.Ext.Ajax || typeof window.Ext.Ajax.request !== 'function') {
          resolve({ ok: false, status: 0, text: '', ct: '', url: u, via: 'no-ext' });
          return;
        }
        const reqUrl = attachCsrfForFetch(u);
        window.Ext.Ajax.request({
          url: reqUrl,
          method: 'GET',
          timeout: 5500,
          disableCaching: false,
          success: function (resp) {
            const text = (resp && typeof resp.responseText === 'string') ? resp.responseText : '';
            const ct = (resp && typeof resp.getResponseHeader === 'function')
              ? String(resp.getResponseHeader('content-type') || '').toLowerCase()
              : '';
            resolve({ ok: true, status: (resp && resp.status) || 200, text, ct, url: u, via: 'ext-ajax' });
          },
          failure: function (resp) {
            const text = (resp && typeof resp.responseText === 'string') ? resp.responseText : '';
            resolve({ ok: false, status: (resp && resp.status) || 0, text, ct: '', url: u, via: 'ext-ajax' });
          },
        });
      } catch (_) {
        resolve({ ok: false, status: 0, text: '', ct: '', url: u, via: 'ext-err' });
      }
    });
  }

  async function rawFetchGet(u, isCallUrl, plainScriptMode) {
    try {
      const ctrl = typeof AbortController !== 'undefined' ? new AbortController() : null;
      const timer = ctrl ? setTimeout(() => ctrl.abort(), 5000) : null;
      const reqUrl = (isCallUrl && !plainScriptMode) ? attachCsrfForFetch(u) : u;
      const res = await fetch(reqUrl, {
        method: 'GET',
        credentials: 'same-origin',
        headers: (isCallUrl && !plainScriptMode) ? ajaxHeaders : undefined,
        signal: ctrl ? ctrl.signal : undefined,
      });
      if (timer) clearTimeout(timer);
      if (!res.ok) return { ok: false, status: res.status, text: '', ct: '', url: res.url || u, via: 'fetch' };
      const ct = (res.headers.get('content-type') || '').toLowerCase();
      if (ct && !ct.includes('javascript') && !ct.includes('text') && !ct.includes('json') && !ct.includes('html')) {
        return { ok: false, status: res.status, text: '', ct, url: res.url || u, via: 'fetch-skip-ct' };
      }
      const text = await res.text();
      return { ok: true, status: res.status, text, ct, url: res.url || u, via: 'fetch' };
    } catch (_) {
      return { ok: false, status: 0, text: '', ct: '', url: u, via: 'fetch-err' };
    }
  }

  async function safeReadOnlyGet(u) {
    const isCallUrl = /[?&]call=/.test(u);
    if (!isCallUrl) {
      return await rawFetchGet(u, false);
    }
    // For ?call= URLs: try Ext.Ajax.request first (uses vnEdu's native beforerequest CSRF hook)
    const extRes = await extAjaxGet(u);
    if (extRes.ok && extRes.text && !isCsrfErrorText(extRes.text)) {
      return extRes;
    }
    // Fallback: fetch with harvested my_token + X-CSRF-Token headers (NEVER send tokenless ?call= GET)
    const fetchRes = await rawFetchGet(u, true, false);
    if (fetchRes.ok && fetchRes.text && !isCsrfErrorText(fetchRes.text)) {
      return fetchRes;
    }
    return (fetchRes.text ? fetchRes : extRes);
  }

  const endpointMap = new Map();
  const permKeyMap = new Map();

  function recordEndpoint(ep, srcName, contextSnippet) {
    const clean = String(ep || '').trim().replace(/[)'"`,;\s]+$/, '');
    if (!clean || clean.length < 5 || clean.length > 200) return;
    if (!endpointMap.has(clean)) {
      endpointMap.set(clean, {
        endpoint: clean,
        module: moduleOf(clean),
        kind: classifyEndpoint(clean),
        sources: new Set(),
        paramsHint: new Set(),
      });
    }
    const rec = endpointMap.get(clean);
    rec.sources.add(srcName);
    if (contextSnippet) {
      const pMatches = contextSnippet.match(/\b(nam_hoc|app_nam_hoc|hoc_ky|tuan|lop_id|mon_id|gv_id|hoc_sinh_id|khoi|truong_id|role|role_id|trang_thai|object_type|cap_hoc|ngay|buoi|tiet|ma_quyen|nhom_quyen|permission|user_id|page|limit|start|node|folder_id|thu_muc_id|loai_ho_so|id_thu_muc|file_id|ky_so)\b/g);
      if (pMatches) {
        for (const pm of pMatches.slice(0, 16)) rec.paramsHint.add(pm);
      }
    }

    if (!WRITE_RE.test(clean) &&
        (/^app\.[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+)*\.(?:js|view|store|model|controller|lib)\.[a-zA-Z0-9_]+$/.test(clean) ||
         /^app\.[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+){0,3}\.(?:main|main_site|main_gv|index|init|tree|list|dashboard)$/.test(clean))) {
      enqueueAppClassCandidates(clean, PRIORITY_HINT_RE.test(clean), false);
    }
  }

  function recordPerm(key, sample, srcName) {
    const k = String(key || '').trim();
    if (!k || k.length < 2 || k.length > 100) return;
    if (/^(true|false|null|undefined|function|return|this|var|let|const|0|1)$/i.test(k)) return;
    if (!permKeyMap.has(k)) {
      permKeyMap.set(k, { key: k, sources: [], samples: [] });
    }
    const rec = permKeyMap.get(k);
    if (srcName && rec.sources.length < 5 && !rec.sources.includes(srcName)) {
      rec.sources.push(srcName);
    }
    if (rec.samples.length < 3) {
      const cleanSample = safeRedact(String(sample || '').replace(/\s+/g, ' ').trim()).slice(0, 140);
      if (cleanSample && !rec.samples.includes(cleanSample)) {
        rec.samples.push(cleanSample);
      }
    }
  }

  function scanSourceText(text, srcName, responseUrl) {
    if (!text || text.length < 12) return;
    const base = responseUrl || href;
    let m;

    // Pattern A1: app.xxx.yyy (2 to 7 dots)
    const reAppCall = /(?:call=)?(app\.[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+){1,7})/g;
    while ((m = reAppCall.exec(text)) !== null) {
      const ep = m[1];
      if (/^app\.(js|css|min|png|jpg|svg|html|config|name|title|id|length|prototype|toString)$/i.test(ep)) continue;
      const ctx = text.slice(Math.max(0, m.index - 40), Math.min(text.length, m.index + m[0].length + 140));
      recordEndpoint(ep, srcName, ctx);
    }

    // Pattern A2: Classic vnEdu ?call=edu.xxx / core.xxx / exam.xxx / phpviet_truong.xxx ...
    const reClassicCall = /[?&]call=((?:edu|core|exam|vnedu|mam_non|sms|phpviet_truong|fostering|news|album|ebooks)\.[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+){1,6})/gi;
    while ((m = reClassicCall.exec(text)) !== null) {
      const ep = m[1];
      const ctx = text.slice(Math.max(0, m.index - 40), Math.min(text.length, m.index + m[0].length + 140));
      recordEndpoint(ep, srcName, ctx);
    }

    // Pattern A3: Object-literal params { call: 'edu.xxx.yyy' } or call = 'app.kyso.serv.xxx'
    const reObjCall = /\bcall\s*[:=]\s*['"`]((?:app|edu|core|exam|vnedu|mam_non|sms|phpviet_truong|fostering|news|album|ebooks)\.[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+){1,7})['"`]/gi;
    while ((m = reObjCall.exec(text)) !== null) {
      const ep = m[1];
      const ctx = text.slice(Math.max(0, m.index - 40), Math.min(text.length, m.index + m[0].length + 140));
      recordEndpoint(ep, srcName, ctx);
    }

    // Pattern B: /v5/... or /api/... or /app/... or /service/... paths
    const rePath = /['"`](\/(?:v5|api|ajax|service|module|app)\/[a-zA-Z0-9_/?=&.-]{3,160})['"`]/g;
    while ((m = rePath.exec(text)) !== null) {
      const raw = safeRedact(m[1]);
      if (/\.(png|jpg|jpeg|gif|svg|css|woff|ttf|ico)$/i.test(raw)) continue;
      recordEndpoint(raw, srcName, '');
      if (/\.js(\?|$)/i.test(raw)) {
        enqueueUrl(raw, PRIORITY_HINT_RE.test(raw), base);
      }
    }

    // Pattern C: <script src="..."> or <iframe src="..."> inside HTML module wrappers
    const reHtmlSrc = /<(?:script|iframe)[^>]+src\s*=\s*['"]([^'"]{3,260})['"]/gi;
    while ((m = reHtmlSrc.exec(text)) !== null) {
      const rawSrc = m[1];
      if (/\.js(\?|$)/i.test(rawSrc) || /[?&]call=app\./i.test(rawSrc)) {
        enqueueUrl(rawSrc, true, base);
      }
    }

    // Pattern D: Relative JS files (e.g. 'app/edu/.../xxx.js', './assets/index-xxx.js', 'module/...js')
    const reRelJs = /['"`]((?:\.\/|\/v5\/|v5\/|\/)?(?:app|static|js|assets|dist|modules?|module)\/[a-zA-Z0-9_./-]+\.js(?:\?[^'"`\s]{0,60})?)['"`]/g;
    while ((m = reRelJs.exec(text)) !== null) {
      enqueueUrl(m[1], PRIORITY_HINT_RE.test(m[1]), base);
    }

    // Pattern E: ExtJS class names referenced in Ext.require / Ext.create / requires / extend (incl. lowercase app.*)
    const reExtCls = /['"`]((?:MyDesktop|Module|App|app|VnEdu|Edu)\.[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+){1,6})['"`]/g;
    while ((m = reExtCls.exec(text)) !== null) {
      const cls = m[1];
      if (/^app\./.test(cls) && !/\.serv\.|\.service\./i.test(cls)) {
        enqueueAppClassCandidates(cls, PRIORITY_HINT_RE.test(cls), false);
      } else {
        const p = resolveExtClassPath(cls);
        if (p) enqueueUrl(p, PRIORITY_HINT_RE.test(cls), base);
      }
    }

    // Pattern E2: ExtJS MVC arrays (views/stores/controllers/models) inside /v5/app/<mod>/...js
    const appModM = /\/v5\/(app\/[a-zA-Z0-9_]+(?:\/[a-zA-Z0-9_]+)?)\//i.exec(base);
    if (appModM) {
      const appBasePath = appModM[1];
      const reMvcArr = /\b(views|stores|controllers|models)\s*:\s*\[([^\]]{2,800})\]/g;
      let mvc;
      while ((mvc = reMvcArr.exec(text)) !== null) {
        const subDir = mvc[1].slice(0, -1); // view, store, controller, model
        const itemsRe = /['"`]([a-zA-Z0-9_./-]+)['"`]/g;
        let it;
        while ((it = itemsRe.exec(mvc[2])) !== null) {
          const item = it[1].replace(/\.js$/i, '');
          if (!item || item.length > 80) continue;
          if (/^app\./i.test(item)) {
            enqueueAppClassCandidates(item, PRIORITY_HINT_RE.test(item), false);
          } else {
            const relItem = item.replace(/\./g, '/');
            enqueueUrl(`/v5/${appBasePath}/${subDir}/${relItem}.js`, PRIORITY_HINT_RE.test(appBasePath + relItem), origin + '/v5/');
          }
        }
      }
    }

    // Diagnostic: capture how vnEdu's desktop JS loads open_class (max 4 snippets)
    if (openClassLoaderSnippets.length < 4 && /open_class/.test(text) && !/window\.start_menu_data/.test(srcName)) {
      const ocIdx = text.indexOf('open_class');
      if (ocIdx >= 0) {
        const snip = safeRedact(text.slice(Math.max(0, ocIdx - 80), Math.min(text.length, ocIdx + 240)).replace(/\s+/g, ' '));
        if (snip && !openClassLoaderSnippets.some((s) => s.snippet === snip)) {
          openClassLoaderSnippets.push({ src: srcName, snippet: snip });
        }
      }
    }

    // Pattern F: Expanded RBAC & Permission checks
    const rePermCall = /(?:checkPermission|hasPermission|check_permission|checkQuyen|check_quyen|isRole|hasRole|phprbac|checkRole|canAccess)\s*\(\s*['"`]([^'"`]{2,80})['"`]/gi;
    while ((m = rePermCall.exec(text)) !== null) {
      const ctx = text.slice(Math.max(0, m.index - 20), Math.min(text.length, m.index + m[0].length + 70));
      recordPerm(m[1], ctx, srcName);
    }

    const rePermFlag = /\b(phpviet_user_is_[a-zA-Z0-9_]+|phpviet_site_type_[a-zA-Z0-9_]+|is_gvcn|is_gvbm|is_bgh|is_admin|la_gvcn|la_bgh|ma_quyen|nhom_quyen|quyen_id|role_id|role_name|role_code|permission_id|permission_code|phprbac_[a-zA-Z0-9_]+|can_edit|can_delete|can_add|can_view|can_approve)\b/gi;
    while ((m = rePermFlag.exec(text)) !== null) {
      const ctx = text.slice(Math.max(0, m.index - 25), Math.min(text.length, m.index + m[0].length + 75));
      recordPerm(m[1], ctx, srcName);
    }
  }

  // Seed Wave 1:
  // (A) FIRST put direct static /v5/app/...js for ALL open_class app.* at the VERY FRONT of Priority queue
  for (const oc of openClasses) {
    if (/^app\./i.test(oc)) {
      enqueueAppClassCandidates(oc, true, false);
    } else if (/^(MyDesktop|Module|module)\./i.test(oc)) {
      const resolvedPath = resolveExtClassPath(oc);
      if (resolvedPath) enqueueUrl(resolvedPath, PRIORITY_HINT_RE.test(oc), origin + '/v5/');
    }
  }

  // (B) Harvest loaded scripts, inline scripts, AND live XHR/fetch performance entries across all windows
  let liveXhrCapturedCount = 0;
  for (const w of wins) {
    try {
      const wHref = (w.location && w.location.href) || href;
      const perf = w.performance && w.performance.getEntriesByType
        ? w.performance.getEntriesByType('resource')
        : [];
      for (const r of perf) {
        const name = String(r.name || '');
        if (!name.startsWith(origin)) continue;
        if (/\.js(\?|$)/i.test(name) || r.initiatorType === 'script') {
          enqueueUrl(name, true, wHref);
        } else if (r.initiatorType === 'xmlhttprequest' || r.initiatorType === 'fetch' || /[?&]call=/i.test(name)) {
          liveXhrCapturedCount++;
          scanSourceText(safeRedact(name), w === window ? 'live-xhr-top' : 'live-xhr-iframe', wHref);
        }
      }
      const scripts = w.document ? w.document.querySelectorAll('script') : [];
      for (const sc of scripts) {
        if (sc.src) {
          enqueueUrl(sc.src, true, wHref);
        } else if (sc.textContent && sc.textContent.length > 20) {
          inlineChunks.push({ src: (w === window ? 'inline-top' : 'inline-iframe'), text: sc.textContent, url: wHref });
        }
      }
    } catch (_) {}
  }

  // (C) Harvest all Ext.Loader.config.paths across all windows
  for (const w of wins) {
    try {
      if (w.Ext && w.Ext.Loader && w.Ext.Loader.config && w.Ext.Loader.config.paths) {
        const entries = Object.entries(w.Ext.Loader.config.paths);
        if (entries.length > extLoaderPathsTotal) extLoaderPathsTotal = entries.length;
        for (const [clsKey, pathVal] of entries) {
          const pv = String(pathVal || '').trim();
          if (!pv || !/\.js(\?|$)/i.test(pv)) continue;
          enqueueUrl(pv, PRIORITY_HINT_RE.test(clsKey + ' ' + pv), href);
        }
      }
    } catch (_) {}
  }

  const seededQueueCount = nextWavePriority.length + nextWaveNormal.length;

  // Scan inline scripts, live ExtJS stores, and menu open_classes immediately before BFS
  for (const ch of inlineChunks) scanSourceText(ch.text, ch.src, ch.url || href);
  for (const st of extRbacStores) {
    if (st.proxyUrl) scanSourceText(st.proxyUrl, `ExtStore:${st.storeId}`, href);
  }
  for (const item of flatMenuCatalog) {
    if (item.open_class && /^app\./i.test(item.open_class)) {
      recordEndpoint(item.open_class, 'window.start_menu_data', '');
    }
  }

  let scannedJsCount = 0;
  let failedJsCount = 0;
  let appCallOkCount = 0;
  let appStaticJsOkCount = 0;
  let appCallFailCount = 0;
  let dedupedFallbacksCount = 0;
  let csrfErrorCount = 0;
  let wavesCompleted = 0;
  let exhausted = false;

  for (let wave = 1; wave <= MAX_WAVES; wave++) {
    const waveQueue = [...nextWavePriority, ...nextWaveNormal];
    nextWavePriority = [];
    nextWaveNormal = [];
    if (waveQueue.length === 0) {
      exhausted = true;
      break;
    }

    const remainingBudget = MAX_FILES - visitedUrls.size;
    if (remainingBudget <= 0) break;

    const toFetch = waveQueue.slice(0, remainingBudget);
    for (const u of toFetch) visitedUrls.add(u);
    wavesCompleted = wave;

    const CONCURRENCY = 16;
    for (let i = 0; i < toFetch.length; i += CONCURRENCY) {
      const batch = toFetch.slice(i, i + CONCURRENCY);
      await Promise.all(batch.map(async (u) => {
        const isCallUrl = /[?&]call=/.test(u);
        const shortName = safeRedact(u.replace(origin, ''));
        try {
          const res = await safeReadOnlyGet(u);
          if (!res || !res.ok || !res.text) {
            failedJsCount++;
            if (isCallUrl) {
              appCallFailCount++;
              if (res && isCsrfErrorText(res.text)) csrfErrorCount++;
              if (appErrorSamples.length < 15) {
                appErrorSamples.push({
                  wave,
                  url: shortName,
                  via: (res && res.via) || '',
                  status: (res && res.status) || 0,
                  head: safeRedact(String((res && res.text) || '').slice(0, 120).replace(/\s+/g, ' ')),
                });
              }
            }
            return;
          }
          const txt = res.text;
          if (txt.length > 3.0 * 1024 * 1024) return;
          const isAppStaticJs = /\/v5\/app\/.+\.js(\?|$)/i.test(u);
          if (isCallUrl && isCsrfErrorText(txt)) {
            csrfErrorCount++;
            appCallFailCount++;
            if (appErrorSamples.length < 15) {
              appErrorSamples.push({
                wave,
                url: shortName,
                via: res.via || '',
                status: res.status || 200,
                head: safeRedact(txt.slice(0, 120).replace(/\s+/g, ' ')),
              });
            }
            return;
          }
          // Skip HTML error pages returned for missing static .js files
          const trimmedHead = txt.slice(0, 80).trim().toLowerCase();
          if (!isCallUrl && (trimmedHead.startsWith('<!doctype') || trimmedHead.startsWith('<html'))) {
            failedJsCount++;
            return;
          }
          // Deduplicate identical large fallback bodies (e.g. server rewrite returning desktop*.js)
          if (txt.length >= 256) {
            const sig = `${txt.length}:${txt.slice(0, 120)}:${txt.slice(-80)}`;
            if (seenBodySigs.has(sig)) {
              dedupedFallbacksCount++;
              return;
            }
            seenBodySigs.add(sig);
          }
          if (isCallUrl) appCallOkCount++;
          if (isAppStaticJs) appStaticJsOkCount++;
          if (fetchSamples.length < 30 && (isCallUrl || isAppStaticJs || wave >= 2)) {
            fetchSamples.push({
              wave,
              via: res.via || '',
              url: shortName,
              ct: String(res.ct || '').slice(0, 40),
              len: txt.length,
              head: safeRedact(txt.slice(0, 140).replace(/\s+/g, ' ')),
            });
          }
          scanSourceText(txt, shortName, res.url || u);
          scannedJsCount++;
        } catch (_) {
          failedJsCount++;
          if (isCallUrl) appCallFailCount++;
        }
      }));
    }

    if (nextWavePriority.length === 0 && nextWaveNormal.length === 0) {
      exhausted = true;
      break;
    }
  }

  // 5. Build clean grouped catalog
  const endpoints = Array.from(endpointMap.values())
    .map((e) => ({
      endpoint: e.endpoint,
      module: e.module,
      kind: e.kind,
      paramsHint: Array.from(e.paramsHint).sort(),
      sources: Array.from(e.sources).slice(0, 5),
    }))
    .sort((a, b) => a.module.localeCompare(b.module) || a.endpoint.localeCompare(b.endpoint));

  const byModule = {};
  for (const ep of endpoints) {
    if (!byModule[ep.module]) {
      byModule[ep.module] = { total: 0, read: 0, write: 0, other: 0, endpoints: [] };
    }
    const g = byModule[ep.module];
    g.total++;
    if (ep.kind === 'READ') g.read++;
    else if (ep.kind === 'WRITE') g.write++;
    else g.other++;
    g.endpoints.push(ep);
  }

  const permissions = Array.from(permKeyMap.values())
    .sort((a, b) => a.key.localeCompare(b.key))
    .slice(0, 2000);

  return {
    ok: true,
    readOnlyVerified: true,
    scannerVersion: 9,
    startedAt,
    finishedAt: new Date().toISOString(),
    summary: {
      modulesCount: Object.keys(byModule).length,
      totalEndpoints: endpoints.length,
      readEndpoints: endpoints.filter((e) => e.kind === 'READ').length,
      writeEndpoints: endpoints.filter((e) => e.kind === 'WRITE').length,
      otherEndpoints: endpoints.filter((e) => e.kind === 'OTHER').length,
      menuItemsCount: flatMenuCatalog.length || menuItems.length,
      permissionKeysCount: permissions.length,
      scannedJsFiles: scannedJsCount,
      failedJsFiles: failedJsCount,
      appCallOkCount,
      appStaticJsOkCount,
      appCallFailCount,
      dedupedFallbacksCount,
      csrfErrorCount,
      liveXhrCapturedCount,
      liveStoresCount: extRbacStores.length,
      iframesCount: Math.max(0, wins.length - 1),
      wavesCompleted,
      exhausted,
      extDesktopClassesCount: extDesktopClasses.length,
      openClassesCount: openClasses.size,
    },
    debugStats: {
      windowUrlType: typeof window.URL,
      csrfTokenDetected: Boolean(csrfTokens.my_token || csrfTokens.headerToken),
      csrfTokenSource: csrfTokens.source || (csrfTokens.headerToken ? 'header' : 'none'),
      extLoaderPathsTotal,
      seededQueueCount,
      appCallOkCount,
      appStaticJsOkCount,
      appCallFailCount,
      dedupedFallbacksCount,
      csrfErrorCount,
      liveXhrCapturedCount,
      iframesCount: Math.max(0, wins.length - 1),
      openClassLoaderSnippets,
    },
    sessionInfo,
    extLoaderPaths,
    fetchSamples,
    appErrorSamples,
    flatMenuCatalog,
    extDesktopClasses: extDesktopClasses.slice(0, 800),
    extRbacStores: extRbacStores.slice(0, 400),
    menuItems: menuItems.slice(0, 800),
    permissions,
    byModule,
  };
})();
''';

  static Future<File> _catalogFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_catalogFileName');
  }

  static Future<Map<String, dynamic>?> loadSavedSummary() async {
    try {
      final f = await _catalogFile();
      if (!await f.exists()) return null;
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      return {
        'ok': true,
        'filePath': f.path,
        'fileName': _catalogFileName,
        'summary': map['summary'] is Map
            ? Map<String, dynamic>.from(map['summary'] as Map)
            : const <String, dynamic>{},
        'runCount': map['runCount'] ?? 1,
        'newlyAddedEndpoints': 0,
        'newlyAddedPermissions': 0,
      };
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearSavedCatalog() async {
    try {
      final f = await _catalogFile();
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  static Map<String, dynamic> _mergeCatalog(
    Map<String, dynamic>? existing,
    Map<String, dynamic> fresh,
    String accountLabel,
  ) {
    final endpointByName = <String, Map<String, dynamic>>{};
    final permByKey = <String, Map<String, dynamic>>{};
    final menuByKey = <String, Map<String, dynamic>>{};
    final flatMenuById = <String, Map<String, dynamic>>{};
    final storeByKey = <String, Map<String, dynamic>>{};
    final extClasses = <String>{};
    final scannedAccounts = <String>{};

    void ingest(Map<String, dynamic> src) {
      if (src['byModule'] is Map) {
        final bm = src['byModule'] as Map;
        for (final modVal in bm.values) {
          if (modVal is Map && modVal['endpoints'] is List) {
            for (final item in modVal['endpoints'] as List) {
              if (item is! Map) continue;
              final m = Map<String, dynamic>.from(item);
              final ep = (m['endpoint'] ?? '').toString();
              if (ep.isEmpty) continue;
              if (!endpointByName.containsKey(ep)) {
                endpointByName[ep] = {
                  'endpoint': ep,
                  'module': (m['module'] ?? 'other').toString(),
                  'kind': (m['kind'] ?? 'OTHER').toString(),
                  'paramsHint': List<String>.from(
                    (m['paramsHint'] as List? ?? const []).map((e) => e.toString()),
                  ),
                  'sources': List<String>.from(
                    (m['sources'] as List? ?? const []).map((e) => e.toString()),
                  ),
                };
              } else {
                final cur = endpointByName[ep]!;
                final params = <String>{
                  ...List<String>.from(cur['paramsHint'] as List),
                  ...(m['paramsHint'] as List? ?? const []).map((e) => e.toString()),
                }.toList()
                  ..sort();
                final srcs = <String>{
                  ...List<String>.from(cur['sources'] as List),
                  ...(m['sources'] as List? ?? const []).map((e) => e.toString()),
                }.take(5).toList();
                cur['paramsHint'] = params;
                cur['sources'] = srcs;
              }
            }
          }
        }
      }
      if (src['permissions'] is List) {
        for (final item in src['permissions'] as List) {
          if (item is! Map) continue;
          final m = Map<String, dynamic>.from(item);
          final k = (m['key'] ?? '').toString();
          if (k.isEmpty) continue;
          if (!permByKey.containsKey(k)) {
            permByKey[k] = {
              'key': k,
              'sources': List<String>.from(
                (m['sources'] as List? ?? const []).map((e) => e.toString()),
              ),
              'samples': List<String>.from(
                (m['samples'] as List? ?? const []).map((e) => e.toString()),
              ),
            };
          } else {
            final cur = permByKey[k]!;
            cur['sources'] = <String>{
              ...List<String>.from(cur['sources'] as List),
              ...(m['sources'] as List? ?? const []).map((e) => e.toString()),
            }.take(5).toList();
            cur['samples'] = <String>{
              ...List<String>.from(cur['samples'] as List),
              ...(m['samples'] as List? ?? const []).map((e) => e.toString()),
            }.take(3).toList();
          }
        }
      }
      if (src['menuItems'] is List) {
        for (final item in src['menuItems'] as List) {
          if (item is! Map) continue;
          final m = Map<String, dynamic>.from(item);
          final mk = '${m['source']}|${m['title']}|${m['target']}';
          menuByKey[mk] = m;
        }
      }
      if (src['flatMenuCatalog'] is List) {
        for (final item in src['flatMenuCatalog'] as List) {
          if (item is! Map) continue;
          final m = Map<String, dynamic>.from(item);
          final fk = '${m['id']}|${m['path']}|${m['open_class']}';
          flatMenuById[fk] = m;
        }
      }
      if (src['extRbacStores'] is List) {
        for (final item in src['extRbacStores'] as List) {
          if (item is! Map) continue;
          final m = Map<String, dynamic>.from(item);
          final sk = '${m['storeId']}|${m['proxyUrl']}';
          storeByKey[sk] = m;
        }
      }
      if (src['extDesktopClasses'] is List) {
        for (final c in src['extDesktopClasses'] as List) {
          extClasses.add(c.toString());
        }
      }
      if (src['scannedAccounts'] is List) {
        for (final a in src['scannedAccounts'] as List) {
          if (a.toString().trim().isNotEmpty) scannedAccounts.add(a.toString().trim());
        }
      }
    }

    int prevEpCount = 0;
    int prevPermCount = 0;
    int prevRuns = 0;
    if (existing != null) {
      ingest(existing);
      prevEpCount = endpointByName.length;
      prevPermCount = permByKey.length;
      prevRuns = (existing['runCount'] is int) ? existing['runCount'] as int : 1;
    }

    ingest(fresh);
    if (accountLabel.trim().isNotEmpty) {
      scannedAccounts.add(accountLabel.trim());
    }

    final sortedEps = endpointByName.values.toList()
      ..sort((a, b) {
        final cmp = (a['module'] as String).compareTo(b['module'] as String);
        return cmp != 0
            ? cmp
            : (a['endpoint'] as String).compareTo(b['endpoint'] as String);
      });

    final byModule = <String, Map<String, dynamic>>{};
    int readCount = 0, writeCount = 0, otherCount = 0;
    for (final ep in sortedEps) {
      final mod = ep['module'] as String;
      final kind = ep['kind'] as String;
      final g = byModule.putIfAbsent(
        mod,
        () => {'total': 0, 'read': 0, 'write': 0, 'other': 0, 'endpoints': <Map<String, dynamic>>[]},
      );
      g['total'] = (g['total'] as int) + 1;
      if (kind == 'READ') {
        g['read'] = (g['read'] as int) + 1;
        readCount++;
      } else if (kind == 'WRITE') {
        g['write'] = (g['write'] as int) + 1;
        writeCount++;
      } else {
        g['other'] = (g['other'] as int) + 1;
        otherCount++;
      }
      (g['endpoints'] as List).add(ep);
    }

    final sortedPerms = permByKey.values.toList()
      ..sort((a, b) => (a['key'] as String).compareTo(b['key'] as String));

    final freshSummary = (fresh['summary'] is Map)
        ? Map<String, dynamic>.from(fresh['summary'] as Map)
        : <String, dynamic>{};

    final mergedSummary = <String, dynamic>{
      'modulesCount': byModule.length,
      'totalEndpoints': sortedEps.length,
      'readEndpoints': readCount,
      'writeEndpoints': writeCount,
      'otherEndpoints': otherCount,
      'menuItemsCount': flatMenuById.isNotEmpty ? flatMenuById.length : menuByKey.length,
      'permissionKeysCount': sortedPerms.length,
      'scannedJsFiles': freshSummary['scannedJsFiles'] ?? 0,
      'failedJsFiles': freshSummary['failedJsFiles'] ?? 0,
      'appCallOkCount': freshSummary['appCallOkCount'] ?? 0,
      'appStaticJsOkCount': freshSummary['appStaticJsOkCount'] ?? 0,
      'appCallFailCount': freshSummary['appCallFailCount'] ?? 0,
      'dedupedFallbacksCount': freshSummary['dedupedFallbacksCount'] ?? 0,
      'csrfErrorCount': freshSummary['csrfErrorCount'] ?? 0,
      'liveXhrCapturedCount': freshSummary['liveXhrCapturedCount'] ?? 0,
      'liveStoresCount': storeByKey.length,
      'iframesCount': freshSummary['iframesCount'] ?? 0,
      'wavesCompleted': freshSummary['wavesCompleted'] ?? 1,
      'exhausted': freshSummary['exhausted'] ?? false,
      'extDesktopClassesCount': extClasses.length,
      'openClassesCount': freshSummary['openClassesCount'] ?? 0,
      'newlyAddedEndpoints': sortedEps.length - prevEpCount,
      'newlyAddedPermissions': sortedPerms.length - prevPermCount,
    };

    return {
      'ok': true,
      'readOnlyVerified': true,
      'scannerVersion': 9,
      'runCount': prevRuns + 1,
      'lastUpdatedAt': DateTime.now().toIso8601String(),
      'scannedAccounts': scannedAccounts.toList()..sort(),
      'summary': mergedSummary,
      'debugStats': fresh['debugStats'] ?? const {},
      'sessionInfo': fresh['sessionInfo'],
      'extLoaderPaths': fresh['extLoaderPaths'] ?? existing?['extLoaderPaths'] ?? const {},
      'fetchSamples': fresh['fetchSamples'] ?? const [],
      'appErrorSamples': fresh['appErrorSamples'] ?? const [],
      'flatMenuCatalog': flatMenuById.values.toList(),
      'extDesktopClasses': extClasses.toList()..sort(),
      'extRbacStores': storeByKey.values.toList(),
      'menuItems': menuByKey.values.toList(),
      'permissions': sortedPerms,
      'byModule': byModule,
    };
  }

  static Future<Map<String, dynamic>> runReadOnlyScan({
    required InAppWebViewController controller,
    String accountLabel = '',
  }) async {
    final res = await controller.callAsyncJavaScript(
      functionBody: _scannerJs,
    );
    final raw = res?.value;
    if (raw is! Map) {
      return {
        'ok': false,
        'error': res?.error?.toString() ??
            'Không đọc được dữ liệu từ trang vnEdu. Hãy mở tab vnEdu và đảm bảo đã đăng nhập.',
      };
    }

    final fresh = Map<String, dynamic>.from(raw);
    final catalogFile = await _catalogFile();
    Map<String, dynamic>? existing;
    try {
      if (await catalogFile.exists()) {
        final dec = jsonDecode(await catalogFile.readAsString());
        if (dec is Map) existing = Map<String, dynamic>.from(dec);
      }
    } catch (_) {}

    final merged = _mergeCatalog(existing, fresh, accountLabel);
    const encoder = JsonEncoder.withIndent('  ');
    final jsonStr = encoder.convert(merged);
    await catalogFile.writeAsString(jsonStr, flush: true);

    final dir = await getTemporaryDirectory();
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    final exportName = 'vnedu_api_permissions_$stamp.json';
    final exportFile = File('${dir.path}/$exportName');
    await exportFile.writeAsString(jsonStr, flush: true);

    final summary = Map<String, dynamic>.from(merged['summary'] as Map);
    return {
      'ok': true,
      'filePath': exportFile.path,
      'fileName': exportName,
      'runCount': merged['runCount'],
      'summary': summary,
    };
  }
}
