import 'dart:convert';
import 'dart:io';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

/// Công cụ Admin (100% chỉ-đọc, quét sâu 2 tầng) quét toàn bộ:
/// 1) Cây `window.start_menu_data` + ExtJS menu/tree đầy đủ cấu trúc
/// 2) Hệ thống phân quyền RBAC (`app.core.phprbac.*`, `phpviet_user_is_*`, khóa quyền trong JS)
/// 3) Tầng 1: Toàn bộ file JS đã nạp trên trang Desktop (`/v5/static/.../desktop*.js`, v.v.)
/// 4) Tầng 2 (Deep Scan chỉ-đọc): Tự động GET các file JS/view của từng phân hệ
///    (`?call=app.*.js.*`, `?call=app.*.view.*`, `/v5/app/.../*.js`) để thu đủ API thật
///    (`app.*.serv.*`, `/v5/...`, `/api/...`) mà KHÔNG bấm mở cửa sổ, KHÔNG ghi sửa dữ liệu.
class AdminVnEduScannerService {
  AdminVnEduScannerService._();

  static const String _scannerJs = r'''
return (async function () {
  const startedAt = new Date().toISOString();
  const origin = window.location.origin || '';
  const href = window.location.href || '';

  const VENDOR_SKIP = /(jquery|ext-all|ext-base|bootstrap|moment|lodash|underscore|chart\.min|xlsx|pdf\.min|pdf\.worker|tinymce|ckeditor|codemirror|select2|sweetalert|fontawesome|popper|vue\.min|react\.production|angular\.min|d3\.min|highcharts|amcharts|polyfill|core-js)/i;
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
    const m = /^app\.([a-zA-Z0-9_]+)(?:\.([a-zA-Z0-9_]+))?/.exec(ep);
    if (m) return m[2] ? `app.${m[1]}.${m[2]}` : `app.${m[1]}`;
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
      return val.slice(0, maxItems || 120).map((it) => sanitizeObj(it, depth - 1, maxItems));
    }
    if (t === 'object') {
      const out = {};
      const keys = Object.keys(val).slice(0, 45);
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
    const u = new URL(href);
    namHoc = u.searchParams.get('app_nam_hoc') || '';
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
        if (k === 'start_menu_data') continue; // dumped separately in full
        try {
          const val = w[k];
          if (val === null || val === undefined || typeof val === 'function') continue;
          sessionInfo.userGlobals[k] = sanitizeObj(val, 2, 25);
        } catch (_) {}
      }
    } catch (_) {}
  }

  // 2b. Dump window.start_menu_data in full (depth 5) — goldmine of vnEdu menu/module/permission mapping
  let startMenuTree = [];
  const startMenuStrs = [];
  try {
    if (typeof window.start_menu_data !== 'undefined' && window.start_menu_data) {
      startMenuTree = sanitizeObj(window.start_menu_data, 5, 200);
      try {
        startMenuStrs.push(JSON.stringify(startMenuTree));
      } catch (_) {}
    }
  } catch (_) {}

  // 2c. Inspect ExtJS ClassManager & StoreManager (read-only in-memory)
  const extDesktopClasses = [];
  const extRbacStores = [];
  try {
    if (window.Ext && window.Ext.ClassManager && window.Ext.ClassManager.classes) {
      const clsNames = Object.keys(window.Ext.ClassManager.classes);
      for (const cn of clsNames) {
        if (/^(MyDesktop|App\.|VnEdu|Edu\.|Rbac)/i.test(cn)) {
          extDesktopClasses.push(cn);
        }
      }
    }
  } catch (_) {}
  try {
    if (window.Ext && window.Ext.data && window.Ext.data.StoreManager && window.Ext.data.StoreManager.items) {
      for (const st of window.Ext.data.StoreManager.items.slice(0, 80)) {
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

  // 4. Collect Hop-1 loaded JS URLs & inline scripts
  const hop1JsSet = new Set();
  const inlineChunks = [];
  for (const w of wins) {
    try {
      const perf = w.performance && w.performance.getEntriesByType
        ? w.performance.getEntriesByType('resource')
        : [];
      for (const r of perf) {
        const name = String(r.name || '');
        if (name.startsWith(origin) && (/\.js(\?|$)/i.test(name) || r.initiatorType === 'script')) {
          if (!VENDOR_SKIP.test(name)) hop1JsSet.add(name);
        }
      }
      const scripts = w.document ? w.document.querySelectorAll('script') : [];
      for (const sc of scripts) {
        if (sc.src) {
          if (sc.src.startsWith(origin) && !VENDOR_SKIP.test(sc.src)) {
            hop1JsSet.add(sc.src);
          }
        } else if (sc.textContent && sc.textContent.length > 20) {
          inlineChunks.push({ src: (w === window ? 'inline-top' : 'inline-iframe'), text: sc.textContent });
        }
      }
    } catch (_) {}
  }

  const endpointMap = new Map();
  const permKeyMap = new Map();
  const hop2UrlSet = new Set();
  const hop2Priority = [];

  function queueHop2Url(rawUrl, isHighPriority) {
    let full = '';
    if (!rawUrl) return;
    if (rawUrl.startsWith('http://') || rawUrl.startsWith('https://')) {
      if (!rawUrl.startsWith(origin)) return;
      full = rawUrl;
    } else if (rawUrl.startsWith('/')) {
      full = origin + rawUrl;
    } else if (rawUrl.startsWith('?call=')) {
      full = `${origin}/v5/${rawUrl}`;
    } else {
      return;
    }
    if (VENDOR_SKIP.test(full) || hop1JsSet.has(full) || hop2UrlSet.has(full)) return;
    if (/\.(png|jpg|jpeg|gif|svg|css|woff|ttf|ico|pdf|xlsx|docx|zip)$/i.test(full)) return;
    hop2UrlSet.add(full);
    if (isHighPriority) hop2Priority.push(full);
  }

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

    // If this endpoint is a frontend JS/view loader (e.g. app.core.phprbac.js.list_roles_of_site,
    // app.edu.xxx.js.yyy, app.edu.xxx.view.yyy, app.kyso.xxx.js.yyy), queue it for Hop-2 read-only GET!
    if (/^app\.[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+)*\.(?:js|view)\.[a-zA-Z0-9_]+$/.test(clean) ||
        /^app\.[a-zA-Z0-9_]+\.[a-zA-Z0-9_]+\.main$/.test(clean)) {
      const q = namHoc ? `?call=${clean}&app_nam_hoc=${encodeURIComponent(namHoc)}` : `?call=${clean}`;
      const isHi = /(phprbac|rbac|quyen|perm|role|so_dau_bai|sodiem|so_diem|diem_danh|hoc_sinh|giao_vien|tkb|lich_bao_giang|kyso|hocba|day_thay|chu_nhiem|phan_cong)/i.test(clean);
      queueHop2Url(q, isHi);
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

  function scanSourceText(text, srcName, allowQueueHop2) {
    if (!text || text.length < 15) return;

    // Pattern A: app.xxx.yyy.zzz (with or without call=)
    const reCall = /(?:call=)?(app\.[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+){2,7})/g;
    let m;
    while ((m = reCall.exec(text)) !== null) {
      const ctx = text.slice(Math.max(0, m.index - 40), Math.min(text.length, m.index + m[0].length + 140));
      recordEndpoint(m[1], srcName, ctx);
    }

    // Pattern B: /v5/... or /api/... or /app/... paths
    const rePath = /['"`](\/(?:v5|api|ajax|service|module|app)\/[a-zA-Z0-9_/?=&.-]{3,140})['"`]/g;
    while ((m = rePath.exec(text)) !== null) {
      const raw = safeRedact(m[1]);
      if (/\.(png|jpg|jpeg|gif|svg|css|woff|ttf|ico)$/i.test(raw)) continue;
      recordEndpoint(raw, srcName, '');
      if (allowQueueHop2 && /\.js(\?|$)/i.test(raw)) {
        const isHi = /(phprbac|rbac|quyen|perm|role|edu|sdb|diem|hocsinh|giaovien|tkb|kyso|hocba)/i.test(raw);
        queueHop2Url(raw, isHi);
      }
    }

    // Pattern C: Relative JS files referenced in Ext.Loader / script loaders (e.g. 'app/edu/.../xxx.js')
    if (allowQueueHop2) {
      const reRelJs = /['"`]((?:\/v5\/|v5\/)?(?:app|static|js)\/[a-zA-Z0-9_/-]+\.js(?:\?[^'"`\s]{0,40})?)['"`]/g;
      while ((m = reRelJs.exec(text)) !== null) {
        let p = m[1];
        if (!p.startsWith('/')) p = p.startsWith('v5/') ? '/' + p : '/v5/' + p;
        const isHi = /(phprbac|rbac|quyen|perm|role|edu|sdb|diem|hocsinh|giaovien|tkb|kyso|hocba)/i.test(p);
        queueHop2Url(p, isHi);
      }
    }

    // Pattern D: Expanded RBAC & Permission checks (vnEdu uses phprbac, phpviet_user_is_*, check_quyen, role_id, etc.)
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

  // Scan inline scripts & start_menu_data strings first
  for (const ch of inlineChunks) {
    scanSourceText(ch.text, ch.src, true);
  }
  for (const s of startMenuStrs) {
    scanSourceText(s, 'window.start_menu_data', true);
  }
  for (const st of extRbacStores) {
    if (st.proxyUrl) scanSourceText(st.proxyUrl, `ExtStore:${st.storeId}`, true);
  }

  // Hop 1: Fetch & scan already-loaded same-origin JS files (strict GET only, up to 80 files)
  const hop1Urls = Array.from(hop1JsSet).slice(0, 80);
  let scannedHop1 = 0;
  let scannedHop2 = 0;
  let failedJsCount = 0;

  async function fetchAndScanBatch(urls, allowQueueNext, isHop2) {
    const CONCURRENCY = 8;
    for (let i = 0; i < urls.length; i += CONCURRENCY) {
      const batch = urls.slice(i, i + CONCURRENCY);
      await Promise.all(batch.map(async (u) => {
        try {
          const ctrl = typeof AbortController !== 'undefined' ? new AbortController() : null;
          const timer = ctrl ? setTimeout(() => ctrl.abort(), 7000) : null;
          const res = await fetch(u, {
            method: 'GET',
            credentials: 'same-origin',
            signal: ctrl ? ctrl.signal : undefined,
          });
          if (timer) clearTimeout(timer);
          if (!res.ok) { failedJsCount++; return; }
          const ct = (res.headers.get('content-type') || '').toLowerCase();
          if (ct && !ct.includes('javascript') && !ct.includes('text') && !ct.includes('json') && !ct.includes('html')) return;
          const txt = await res.text();
          if (!txt || txt.length > 2.5 * 1024 * 1024) return;
          const shortName = safeRedact(u.replace(origin, ''));
          scanSourceText(txt, shortName, allowQueueNext);
          if (isHop2) scannedHop2++;
          else scannedHop1++;
        } catch (_) {
          failedJsCount++;
        }
      }));
    }
  }

  await fetchAndScanBatch(hop1Urls, true, false);

  // Hop 2: Prioritize high-value modules (RBAC + core school modules), then remaining discovered JS/view loaders (cap 140)
  const hop2Rest = Array.from(hop2UrlSet).filter((u) => !hop2Priority.includes(u));
  const hop2Final = [...hop2Priority, ...hop2Rest].slice(0, 140);
  await fetchAndScanBatch(hop2Final, false, true);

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
    .slice(0, 400);

  return {
    ok: true,
    readOnlyVerified: true,
    scannerVersion: 2,
    startedAt,
    finishedAt: new Date().toISOString(),
    summary: {
      modulesCount: Object.keys(byModule).length,
      totalEndpoints: endpoints.length,
      readEndpoints: endpoints.filter((e) => e.kind === 'READ').length,
      writeEndpoints: endpoints.filter((e) => e.kind === 'WRITE').length,
      otherEndpoints: endpoints.filter((e) => e.kind === 'OTHER').length,
      menuItemsCount: menuItems.length,
      permissionKeysCount: permissions.length,
      scannedJsFiles: scannedHop1 + scannedHop2,
      scannedHop1Files: scannedHop1,
      scannedHop2Files: scannedHop2,
      discoveredHop2Candidates: hop2UrlSet.size,
      failedJsFiles: failedJsCount,
      extDesktopClassesCount: extDesktopClasses.length,
    },
    sessionInfo,
    startMenuTree,
    extDesktopClasses: extDesktopClasses.slice(0, 400),
    extRbacStores,
    menuItems: menuItems.slice(0, 500),
    permissions,
    byModule,
  };
})();
''';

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

    final map = Map<String, dynamic>.from(raw);
    if (accountLabel.trim().isNotEmpty) {
      map['scannedAccount'] = accountLabel.trim();
    }

    final dir = await getTemporaryDirectory();
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    final fileName = 'vnedu_api_permissions_$stamp.json';
    final file = File('${dir.path}/$fileName');
    const encoder = JsonEncoder.withIndent('  ');
    await file.writeAsString(encoder.convert(map), flush: true);

    return {
      'ok': true,
      'filePath': file.path,
      'fileName': fileName,
      'summary': map['summary'] is Map
          ? Map<String, dynamic>.from(map['summary'] as Map)
          : const <String, dynamic>{},
    };
  }
}
