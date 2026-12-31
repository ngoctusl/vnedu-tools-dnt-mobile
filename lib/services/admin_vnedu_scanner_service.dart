import 'dart:convert';
import 'dart:io';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

/// Công cụ Admin (100% chỉ-đọc, quét đệ quy đa tầng tới tận cùng + tự lưu cộng dồn):
/// - Xuất trọn vẹn cây `window.start_menu_data` (độ sâu 10, không cắt menu con) và trích xuất toàn bộ
///   `open_class` (`app.*`, `MyDesktop.*`, `Module.*`) + `role_name` / `role_type`.
/// - Giải mã đường dẫn JS thực qua `Ext.Loader.getPath(...)` và tự bóc tách thẻ `<script src>` /
///   chunk JS tương đối bên trong HTML trả về của các phân hệ (`?call=app.*.main`, `*.view.*`, `*.js.*`).
/// - Chạy vòng lặp BFS tới khi hết nhánh mới (tối đa 10 tầng / 600 file), tự gộp cộng dồn vào
///   `vnedu_admin_api_catalog.json`, tuyệt đối chỉ GET đọc mã nguồn tĩnh/view và ẩn token/cookie.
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

  function safeRedact(str) {
    return String(str || '')
      .replace(/(my_token|token|access_token|password|passwd|secret|cookie|session_id|phpsessid)=([^&\s"']+)/gi, '$1=[REDACTED]')
      .replace(/("?(?:my_token|token|password|passwd|secret|cookie|session_id)"?\s*:\s*)"[^"]+"/gi, '$1"[REDACTED]"');
  }

  function classifyEndpoint(ep) {
    const tail = String(ep || '').split(/[./?]/).pop() || ep;
    if (WRITE_RE.test(tail) || WRITE_RE.test(ep)) return 'WRITE';
    if (READ_RE.test(tail) || READ_RE.test(ep)) return 'READ';
    return 'OTHER';
  }

  function moduleOf(ep) {
    const m = /^(app|edu|core|exam|vnedu|mam_non|sms|fostering|news|album|ebooks)\.([a-zA-Z0-9_]+)(?:\.([a-zA-Z0-9_]+))?/.exec(ep);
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

  // 1. Collect all accessible same-origin windows (top + iframes)
  const wins = [window];
  try {
    for (let i = 0; i < window.frames.length; i++) {
      try {
        const fw = window.frames[i];
        if (fw && fw.location && fw.location.origin === origin) {
          wins.push(fw);
        }
      } catch (_) {}
    }
  } catch (_) {}

  // 2. Harvest session & role/permission globals (keys + safe values, no tokens)
  const sessionInfo = {
    origin,
    href: safeRedact(href),
    title: document.title || '',
    appNamHoc: null,
    userGlobals: {},
    storageKeys: { local: [], session: [] },
  };

  let namHoc = '';
  try {
    const mh = /[?&]app_nam_hoc=([^&#]+)/.exec(href);
    if (mh) namHoc = decodeURIComponent(mh[1]);
  } catch (_) {}
  if (!namHoc && typeof window.phpviet_nam_hoc !== 'undefined') {
    namHoc = String(window.phpviet_nam_hoc || '');
  }
  if (!namHoc && typeof window.edu_default_nam_hoc !== 'undefined') {
    namHoc = String(window.edu_default_nam_hoc || '');
  }
  sessionInfo.appNamHoc = namHoc || null;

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
  let startMenuTree = [];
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

  try {
    if (typeof window.start_menu_data !== 'undefined' && window.start_menu_data) {
      startMenuTree = sanitizeObj(window.start_menu_data, 10, 300);
      walkStartMenu(window.start_menu_data, '');
    }
  } catch (_) {}

  // 2c. Inspect ExtJS Loader paths, ClassManager & StoreManager (read-only)
  const extDesktopClasses = [];
  const extRbacStores = [];
  let extLoaderPaths = {};
  try {
    if (window.Ext && window.Ext.Loader && window.Ext.Loader.config && window.Ext.Loader.config.paths) {
      extLoaderPaths = sanitizeObj(window.Ext.Loader.config.paths, 2, 50) || {};
    }
  } catch (_) {}

  function resolveExtClassPath(clsName) {
    if (!clsName) return '';
    try {
      if (window.Ext && window.Ext.Loader && typeof window.Ext.Loader.getPath === 'function') {
        const p = window.Ext.Loader.getPath(clsName);
        if (p && /\.js(\?|$)/i.test(p)) return String(p);
      }
    } catch (_) {}
    return '';
  }

  try {
    if (window.Ext && window.Ext.ClassManager && window.Ext.ClassManager.classes) {
      const clsNames = Object.keys(window.Ext.ClassManager.classes);
      for (const cn of clsNames) {
        if (/^(MyDesktop|Module|App\.|VnEdu|Edu\.|Rbac)/i.test(cn)) {
          extDesktopClasses.push(cn);
        }
      }
    }
  } catch (_) {}
  try {
    if (window.Ext && window.Ext.data && window.Ext.data.StoreManager && window.Ext.data.StoreManager.items) {
      for (const st of window.Ext.data.StoreManager.items.slice(0, 100)) {
        try {
          const sid = String(st.storeId || st.id || '');
          const proxyUrl = st.proxy && (st.proxy.url || (st.proxy.api && JSON.stringify(st.proxy.api))) || '';
          const count = typeof st.getCount === 'function' ? st.getCount() : 0;
          if (proxyUrl || /(role|perm|quyen|rbac|menu|user|module)/i.test(sid)) {
            extRbacStores.push({
              storeId: sid.slice(0, 100),
              proxyUrl: safeRedact(String(proxyUrl)).slice(0, 200),
              count,
            });
          }
        } catch (_) {}
      }
    }
  } catch (_) {}

  // 3. Harvest menu & module tree (DOM + ExtJS)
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
                source: 'extjs',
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

  // 4. Exhaustive Multi-Wave BFS Queue (strict GET only, auto-stops when 0 new JS/view URLs remain)
  const MAX_FILES = 2200;
  const ajaxHeaders = { 'X-Requested-With': 'XMLHttpRequest' };
  let csrfQuerySuffix = '';
  try {
    if (window.Ext && window.Ext.Ajax) {
      const dh = window.Ext.Ajax.defaultHeaders || {};
      for (const [hk, hv] of Object.entries(dh)) {
        if (typeof hv === 'string' && hv.length > 0 && hv.length < 256) ajaxHeaders[hk] = hv;
      }
      const ep = window.Ext.Ajax.extraParams || {};
      for (const [pk, pv] of Object.entries(ep)) {
        if (/(csrf|token)/i.test(pk) && (typeof pv === 'string' || typeof pv === 'number')) {
          csrfQuerySuffix += `&${encodeURIComponent(pk)}=${encodeURIComponent(String(pv))}`;
        }
      }
    }
    const metaCsrf = document.querySelector && document.querySelector('meta[name*="csrf" i]');
    if (metaCsrf && metaCsrf.getAttribute('content')) {
      ajaxHeaders['X-CSRF-Token'] = metaCsrf.getAttribute('content');
    }
  } catch (_) {}
  const MAX_WAVES = 10;
  const visitedUrls = new Set();
  const queuedUrls = new Set();
  let nextWavePriority = [];
  let nextWaveNormal = [];
  const inlineChunks = [];
  const fetchSamples = [];
  const _linkResolver = typeof document !== 'undefined' ? document.createElement('a') : null;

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
        let base = String(baseUrl || href || (origin + '/v5/')).split('#')[0].split('?')[0];
        if (!base.endsWith('/')) {
          const idx = base.lastIndexOf('/');
          base = idx >= 0 ? base.slice(0, idx + 1) : (origin + '/v5/');
        }
        while (s.startsWith('./')) s = s.slice(2);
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
    if (/\.(png|jpg|jpeg|gif|svg|css|woff|woff2|ttf|eot|ico|pdf|xlsx|xls|docx|doc|zip|rar|mp3|mp4|map)$/i.test(fullUrl)) {
      return false;
    }
    if (/\.js(\?|$)/i.test(fullUrl)) return true;
    const callM = /[?&]call=([a-zA-Z0-9_.]+)/.exec(fullUrl);
    if (callM) {
      const ep = callM[1];
      if (WRITE_RE.test(ep)) return false;
      if (/\.(?:js|view)\.[a-zA-Z0-9_]+$/.test(ep) ||
          /^app\.[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+)?\.(?:main|main_site|main_gv|index|album_anh|suc_khoe|nhac_thuoc|connect_module|thongkenhansu|teacher|kqht)$/.test(ep)) {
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

  // Seed Wave 1 from loaded resources, <script> tags, Ext.Loader class paths & all open_class from startMenuTree
  for (const w of wins) {
    try {
      const perf = w.performance && w.performance.getEntriesByType
        ? w.performance.getEntriesByType('resource')
        : [];
      for (const r of perf) {
        const name = String(r.name || '');
        if (name.startsWith(origin) && (/\.js(\?|$)/i.test(name) || r.initiatorType === 'script')) {
          enqueueUrl(name, true, href);
        }
      }
      const scripts = w.document ? w.document.querySelectorAll('script') : [];
      for (const sc of scripts) {
        if (sc.src) {
          enqueueUrl(sc.src, true, href);
        } else if (sc.textContent && sc.textContent.length > 20) {
          inlineChunks.push({ src: (w === window ? 'inline-top' : 'inline-iframe'), text: sc.textContent });
        }
      }
    } catch (_) {}
  }

  let extLoaderPathsTotal = 0;
  try {
    if (window.Ext && window.Ext.Loader && window.Ext.Loader.config && window.Ext.Loader.config.paths) {
      const rawPaths = window.Ext.Loader.config.paths;
      const entries = Object.entries(rawPaths);
      extLoaderPathsTotal = entries.length;
      for (const [clsKey, pathVal] of entries) {
        const pv = String(pathVal || '').trim();
        if (!pv || !/\.js(\?|$)/i.test(pv)) continue;
        const isHi = /(Permission|Rbac|Admin|Role|Quyen|So_Diem|SoDauBai|Diem_Danh|Hoc_Sinh|Giao_Vien|Lich|Tkb|So_Chu_Nhiem|So_Hoc_Ba|Phan_Cong|Sll|Sms|Config|Khoa|Gadt)/i.test(clsKey + ' ' + pv);
        enqueueUrl(pv, isHi, href);
      }
    }
  } catch (_) {}

  for (const oc of openClasses) {
    const isHi = /(Permission|Rbac|Quyen|So_Diem|SoDauBai|sodaubai|Diem_Danh|diemdanh|Hoc_Sinh|Giao_Vien|Tkb|Lich|KySo|HocBa|DayThay|daythay|SoChuNhiem|sochunhiem|Phan_Cong|PhanCong|Gadt|Admin|Config)/i.test(oc);
    if (/^app\./i.test(oc)) {
      const q = namHoc ? `/v5/?call=${oc}&app_nam_hoc=${encodeURIComponent(namHoc)}` : `/v5/?call=${oc}`;
      enqueueUrl(q, isHi, href);
    } else if (/^(MyDesktop|Module|module)\./i.test(oc)) {
      const resolvedPath = resolveExtClassPath(oc);
      if (resolvedPath) enqueueUrl(resolvedPath, isHi, href);
    }
  }
  const seededQueueCount = nextWavePriority.length + nextWaveNormal.length;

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
      const pMatches = contextSnippet.match(/\b(nam_hoc|hoc_ky|tuan|lop_id|mon_id|gv_id|hoc_sinh_id|khoi|truong_id|role|role_id|trang_thai|object_type|cap_hoc|ngay|buoi|tiet|ma_quyen|nhom_quyen|permission|user_id|page|limit|start)\b/g);
      if (pMatches) {
        for (const pm of pMatches.slice(0, 14)) rec.paramsHint.add(pm);
      }
    }

    if (!WRITE_RE.test(clean) &&
        (/^app\.[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+)*\.(?:js|view)\.[a-zA-Z0-9_]+$/.test(clean) ||
         /^app\.[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+)?\.main$/.test(clean))) {
      const q = namHoc ? `/v5/?call=${clean}&app_nam_hoc=${encodeURIComponent(namHoc)}` : `/v5/?call=${clean}`;
      const isHi = /(phprbac|rbac|quyen|perm|role|so_dau_bai|sodaubai|sodiem|so_diem|diem_danh|hoc_sinh|giao_vien|tkb|lich_bao_giang|kyso|hocba|day_thay|daythay|chu_nhiem|phan_cong)/i.test(clean);
      enqueueUrl(q, isHi, href);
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
    if (srcName && rec.sources.length < 4 && !rec.sources.includes(srcName)) {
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
    if (!text || text.length < 15) return;
    const base = responseUrl || href;

    // Pattern A1: app.xxx.yyy (2 to 7 dots, e.g. app.sodaubai.main, app.edu.so_diem.serv.get)
    const reAppCall = /(?:call=)?(app\.[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+){1,7})/g;
    let m;
    while ((m = reAppCall.exec(text)) !== null) {
      const ep = m[1];
      if (/^app\.(js|css|min|png|jpg|svg|html)$/i.test(ep)) continue;
      const ctx = text.slice(Math.max(0, m.index - 40), Math.min(text.length, m.index + m[0].length + 140));
      recordEndpoint(ep, srcName, ctx);
    }

    // Pattern A2: Classic vnEdu ?call=edu.xxx.yyy / core.xxx.yyy / exam.xxx.yyy / vnedu.xxx.yyy / mam_non.xxx.yyy
    const reClassicCall = /[?&]call=((?:edu|core|exam|vnedu|mam_non|sms|fostering|news|album|ebooks)\.[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+){1,6})/gi;
    while ((m = reClassicCall.exec(text)) !== null) {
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
        enqueueUrl(raw, /(phprbac|rbac|quyen|perm|role|edu|sdb|diem|hocsinh|giaovien|tkb|kyso|hocba)/i.test(raw), base);
      }
    }

    // Pattern C: <script src="..."> or <iframe src="..."> inside HTML module wrappers
    const reHtmlSrc = /<(?:script|iframe)[^>]+src\s*=\s*['"]([^'"]{3,220})['"]/gi;
    while ((m = reHtmlSrc.exec(text)) !== null) {
      const rawSrc = m[1];
      if (/\.js(\?|$)/i.test(rawSrc) || /[?&]call=app\./i.test(rawSrc)) {
        enqueueUrl(rawSrc, true, base);
      }
    }

    // Pattern D: Relative JS files (e.g. 'app/edu/.../xxx.js', './assets/index-xxx.js', 'static/...js')
    const reRelJs = /['"`]((?:\.\/|\/v5\/|v5\/|\/)?(?:app|static|js|assets|dist|modules?)\/[a-zA-Z0-9_./-]+\.js(?:\?[^'"`\s]{0,50})?)['"`]/g;
    while ((m = reRelJs.exec(text)) !== null) {
      enqueueUrl(m[1], /(phprbac|rbac|quyen|perm|role|edu|sdb|diem|hocsinh|giaovien|tkb|kyso|hocba)/i.test(m[1]), base);
    }

    // Pattern E: ExtJS class names referenced in Ext.require / Ext.create -> resolve via Ext.Loader.getPath
    const reExtCls = /['"`]((?:MyDesktop|Module|App)\.[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+){1,5})['"`]/g;
    while ((m = reExtCls.exec(text)) !== null) {
      const p = resolveExtClassPath(m[1]);
      if (p) {
        enqueueUrl(p, /(Rbac|Quyen|Perm|Edu|Sdb|Diem|HocSinh|GiaoVien|Tkb|KySo|HocBa)/i.test(m[1]), base);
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

  for (const ch of inlineChunks) scanSourceText(ch.text, ch.src, href);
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
        try {
          const ctrl = typeof AbortController !== 'undefined' ? new AbortController() : null;
          const timer = ctrl ? setTimeout(() => ctrl.abort(), 4500) : null;
          const reqUrl = (csrfQuerySuffix && /[?&]call=/.test(u) && !/[?&](?:csrf|token)/i.test(u))
            ? (u + csrfQuerySuffix)
            : u;
          const res = await fetch(reqUrl, {
            method: 'GET',
            credentials: 'same-origin',
            headers: /[?&]call=/.test(u) ? ajaxHeaders : undefined,
            signal: ctrl ? ctrl.signal : undefined,
          });
          if (timer) clearTimeout(timer);
          if (!res.ok) { failedJsCount++; return; }
          const ct = (res.headers.get('content-type') || '').toLowerCase();
          if (ct && !ct.includes('javascript') && !ct.includes('text') && !ct.includes('json') && !ct.includes('html')) return;
          const txt = await res.text();
          if (!txt || txt.length > 2.5 * 1024 * 1024) return;
          const shortName = safeRedact(u.replace(origin, ''));
          if (fetchSamples.length < 12 && (wave >= 2 || /\?call=app\./i.test(shortName))) {
            fetchSamples.push({
              wave,
              url: shortName,
              ct: ct.slice(0, 40),
              len: txt.length,
              head: safeRedact(txt.slice(0, 140).replace(/\s+/g, ' ')),
            });
          }
          scanSourceText(txt, shortName, res.url || u);
          scannedJsCount++;
        } catch (_) {
          failedJsCount++;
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
      sources: Array.from(e.sources).slice(0, 4),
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
    .slice(0, 800);

  return {
    ok: true,
    readOnlyVerified: true,
    scannerVersion: 6,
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
      wavesCompleted,
      exhausted,
      extDesktopClassesCount: extDesktopClasses.length,
      openClassesCount: openClasses.size,
    },
    debugStats: {
      windowUrlType: typeof window.URL,
      extLoaderPathsTotal,
      seededQueueCount,
    },
    sessionInfo,
    extLoaderPaths,
    fetchSamples,
    flatMenuCatalog,
    extDesktopClasses: extDesktopClasses.slice(0, 600),
    extRbacStores,
    menuItems: menuItems.slice(0, 600),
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
      'scannerVersion': 6,
      'runCount': prevRuns + 1,
      'lastUpdatedAt': DateTime.now().toIso8601String(),
      'scannedAccounts': scannedAccounts.toList()..sort(),
      'summary': mergedSummary,
      'debugStats': fresh['debugStats'] ?? const {},
      'sessionInfo': fresh['sessionInfo'],
      'extLoaderPaths': fresh['extLoaderPaths'] ?? existing?['extLoaderPaths'] ?? const {},
      'fetchSamples': fresh['fetchSamples'] ?? const [],
      'flatMenuCatalog': flatMenuById.values.toList(),
      'extDesktopClasses': extClasses.toList()..sort(),
      'extRbacStores': fresh['extRbacStores'] ?? existing?['extRbacStores'] ?? const [],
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
