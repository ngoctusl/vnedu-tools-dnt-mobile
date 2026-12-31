import 'dart:convert';
import 'dart:io';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

/// Công cụ Admin (100% chỉ-đọc) quét toàn bộ cấu trúc menu, file JS tải lên,
/// danh sách API endpoint (?call=app.* / /v5/ / /api/) và khóa phân quyền của vnEdu
/// từ phiên WebView đã đăng nhập, rồi xuất ra file JSON an toàn (đã ẩn token/cookie).
class AdminVnEduScannerService {
  AdminVnEduScannerService._();

  static const String _scannerJs = r'''
return (async function () {
  const startedAt = new Date().toISOString();
  const origin = window.location.origin || '';
  const href = window.location.href || '';

  const VENDOR_SKIP = /(jquery|ext-all|ext-base|bootstrap|moment|lodash|underscore|chart\.min|xlsx|pdf\.min|pdf\.worker|tinymce|ckeditor|codemirror|select2|sweetalert|fontawesome|popper|vue\.min|react\.production|angular\.min|d3\.min|highcharts|amcharts|polyfill|core-js)/i;
  const WRITE_RE = /(save|add|create|insert|edit|update|delete|del_|remove|rm_|approve|reject|sign|ky_so|send|submit|import|upload|reset|copy|move|lock|unlock|transfer|ket_chuyen|sync|post_|set_|write|put_|patch_)/i;
  const READ_RE = /(get|list|load|fetch|search|find|view|tree|info|detail|report|thong_ke|thongke|stat|check|export|print|download|preview|read|count|menu|role|perm|quyen|auth|config|init)/i;

  function safeRedact(str) {
    return String(str || '')
      .replace(/(my_token|token|access_token|password|passwd|secret|cookie|session_id|phpsessid)=([^&\s"']+)/gi, '$1=[REDACTED]')
      .replace(/("?(?:my_token|token|password|passwd|secret|cookie)"?\s*:\s*)"[^"]+"/gi, '$1"[REDACTED]"');
  }

  function classifyEndpoint(ep) {
    const tail = String(ep || '').split(/[./?]/).pop() || ep;
    if (WRITE_RE.test(tail) || WRITE_RE.test(ep)) return 'WRITE';
    if (READ_RE.test(tail) || READ_RE.test(ep)) return 'READ';
    return 'OTHER';
  }

  function moduleOf(ep) {
    const m = /^app\.([a-zA-Z0-9_]+)/.exec(ep);
    if (m) return 'app.' + m[1];
    const m2 = /^\/([a-zA-Z0-9_-]+\/[a-zA-Z0-9_-]+)/.exec(ep);
    if (m2) return m2[1];
    return 'other';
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

  try {
    const u = new URL(href);
    sessionInfo.appNamHoc = u.searchParams.get('app_nam_hoc') || null;
  } catch (_) {}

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

  const GLOBAL_HINT = /(user|role|perm|quyen|auth|school|truong|menu|module|app_?config|vnedu|teacher|giao_?vien|gvcn|bgh|nam_?hoc)/i;
  for (const w of wins) {
    try {
      const keys = Object.keys(w).filter((k) => GLOBAL_HINT.test(k) && !/token|pass|cookie|secret/i.test(k));
      for (const k of keys.slice(0, 60)) {
        try {
          const val = w[k];
          if (val === null || val === undefined) continue;
          const t = typeof val;
          if (t === 'string' || t === 'number' || t === 'boolean') {
            sessionInfo.userGlobals[k] = safeRedact(String(val)).slice(0, 180);
          } else if (t === 'object') {
            const subKeys = Object.keys(val).slice(0, 30);
            const sample = {};
            for (const sk of subKeys) {
              if (/token|pass|cookie|secret/i.test(sk)) continue;
              const sv = val[sk];
              if (typeof sv === 'string' || typeof sv === 'number' || typeof sv === 'boolean') {
                sample[sk] = safeRedact(String(sv)).slice(0, 100);
              } else if (Array.isArray(sv)) {
                sample[sk] = `[Array(${sv.length})]`;
              } else if (sv && typeof sv === 'object') {
                sample[sk] = `{Object(${Object.keys(sv).length})}`;
              }
            }
            sessionInfo.userGlobals[k] = sample;
          }
        } catch (_) {}
      }
    } catch (_) {}
  }

  // 3. Harvest menu & module tree (DOM + ExtJS if present)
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
      // DOM menu elements
      const nodes = doc.querySelectorAll(
        'a[href], [data-url], [data-app], [data-module], [data-call], [onclick], .x-menu-item, .x-tree-node-text, .nav-link, .menu-item, li[id]'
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

      // ExtJS component tree (vnEdu v5 heavily uses ExtJS)
      if (w.Ext && w.Ext.ComponentQuery && typeof w.Ext.ComponentQuery.query === 'function') {
        try {
          const comps = w.Ext.ComponentQuery.query('menuitem, treepanel, button');
          for (const c of comps.slice(0, 400)) {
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
            if (c.xtype === 'treepanel' && c.getRootNode) {
              try {
                const walk = (node, grp) => {
                  if (!node) return;
                  const d = node.data || {};
                  const t = d.text || d.title || d.name || '';
                  const u = d.url || d.app || d.call || d.href || d.module || d.ma_quyen || d.id || '';
                  if (t) {
                    pushMenu({
                      source: 'extjs-tree',
                      group: grp,
                      title: String(t),
                      target: String(u),
                      id: String(d.id || ''),
                      disabled: Boolean(d.disabled),
                    });
                  }
                  const kids = node.childNodes || [];
                  for (const ch of kids) walk(ch, t || grp);
                };
                walk(c.getRootNode(), c.title || 'tree');
              } catch (_) {}
            }
          }
        } catch (_) {}
      }
    } catch (_) {}
  }

  // 4. Collect all loaded JS URLs & inline scripts
  const jsUrlSet = new Set();
  const inlineChunks = [];
  for (const w of wins) {
    try {
      const perf = w.performance && w.performance.getEntriesByType
        ? w.performance.getEntriesByType('resource')
        : [];
      for (const r of perf) {
        const name = String(r.name || '');
        if (name.startsWith(origin) && (/\.js(\?|$)/i.test(name) || r.initiatorType === 'script')) {
          if (!VENDOR_SKIP.test(name)) jsUrlSet.add(name);
        }
      }
      const scripts = w.document ? w.document.querySelectorAll('script') : [];
      for (const sc of scripts) {
        if (sc.src) {
          if (sc.src.startsWith(origin) && !VENDOR_SKIP.test(sc.src)) {
            jsUrlSet.add(sc.src);
          }
        } else if (sc.textContent && sc.textContent.length > 20) {
          inlineChunks.push({ src: (w === window ? 'inline-top' : 'inline-iframe'), text: sc.textContent });
        }
      }
    } catch (_) {}
  }

  const endpointMap = new Map(); // endpoint -> { endpoint, module, kind, sources: Set, paramsHint: Set }
  const permKeyMap = new Map();  // key -> { key, samples: [] }

  function recordEndpoint(ep, srcName, contextSnippet) {
    const clean = String(ep || '').trim().replace(/[)'"`,;\s]+$/, '');
    if (!clean || clean.length < 5 || clean.length > 180) return;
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
      const pMatches = contextSnippet.match(/\b(nam_hoc|hoc_ky|tuan|lop_id|mon_id|gv_id|hoc_sinh_id|khoi|truong_id|role|trang_thai|object_type|cap_hoc|ngay|buoi|tiet|ma_quyen|nhom_quyen|page|limit|start)\b/g);
      if (pMatches) {
        for (const pm of pMatches.slice(0, 12)) rec.paramsHint.add(pm);
      }
    }
  }

  function recordPerm(key, sample) {
    const k = String(key || '').trim();
    if (!k || k.length < 2 || k.length > 90) return;
    if (!permKeyMap.has(k)) {
      permKeyMap.set(k, { key: k, samples: [] });
    }
    const rec = permKeyMap.get(k);
    if (rec.samples.length < 3) {
      const cleanSample = safeRedact(String(sample || '').replace(/\s+/g, ' ').trim()).slice(0, 120);
      if (cleanSample && !rec.samples.includes(cleanSample)) {
        rec.samples.push(cleanSample);
      }
    }
  }

  function scanSourceText(text, srcName) {
    if (!text || text.length < 15) return;
    // Pattern A: call=app.xxx.serv.yyy.zzz or 'app.xxx.serv.yyy.zzz'
    const reCall = /(?:call=)?(app\.[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+){2,6})/g;
    let m;
    while ((m = reCall.exec(text)) !== null) {
      const ctx = text.slice(Math.max(0, m.index - 40), Math.min(text.length, m.index + m[0].length + 120));
      recordEndpoint(m[1], srcName, ctx);
    }

    // Pattern B: /v5/?call=... or /api/...
    const rePath = /['"`](\/(?:v5|api|ajax|service|module)\/[a-zA-Z0-9_/?=&.-]{3,120})['"`]/g;
    while ((m = rePath.exec(text)) !== null) {
      const raw = safeRedact(m[1]);
      if (/\.(png|jpg|jpeg|gif|svg|css|woff|ttf|ico)$/i.test(raw)) continue;
      recordEndpoint(raw, srcName, '');
    }

    // Pattern C: Permission & role checks
    const rePerm = /(?:checkPermission|hasPermission|checkQuyen|isRole|hasRole|ma_quyen|nhom_quyen|role_id|permission_code|is_gvcn|is_gvbm|is_bgh|is_admin|la_gvcn|la_bgh|phan_quyen)\s*(?:\(\s*['"`]([^'"`]{2,70})['"`]|[:=]{1,3}\s*['"`]?([a-zA-Z0-9_.-]{1,60})['"`]?)/gi;
    while ((m = rePerm.exec(text)) !== null) {
      const key = m[1] || m[2] || m[0].slice(0, 40);
      const ctx = text.slice(Math.max(0, m.index - 20), Math.min(text.length, m.index + m[0].length + 60));
      recordPerm(key, ctx);
    }
  }

  // Scan inline scripts first
  for (const ch of inlineChunks) {
    scanSourceText(ch.text, ch.src);
  }

  // Fetch & scan same-origin JS files (strict GET only, capped at 70 files)
  const jsUrls = Array.from(jsUrlSet).slice(0, 70);
  let scannedJsCount = 0;
  let failedJsCount = 0;

  const CONCURRENCY = 6;
  for (let i = 0; i < jsUrls.length; i += CONCURRENCY) {
    const batch = jsUrls.slice(i, i + CONCURRENCY);
    await Promise.all(batch.map(async (u) => {
      try {
        const res = await fetch(u, { method: 'GET', credentials: 'same-origin' });
        if (!res.ok) { failedJsCount++; return; }
        const ct = (res.headers.get('content-type') || '').toLowerCase();
        if (ct && !ct.includes('javascript') && !ct.includes('text') && !ct.includes('json')) return;
        const txt = await res.text();
        if (txt.length > 2.5 * 1024 * 1024) return; // skip giant bundles > 2.5MB
        const shortName = u.replace(origin, '').split('?')[0];
        scanSourceText(txt, shortName);
        scannedJsCount++;
      } catch (_) {
        failedJsCount++;
      }
    }));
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
    .slice(0, 300);

  return {
    ok: true,
    readOnlyVerified: true,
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
      scannedJsFiles: scannedJsCount,
      failedJsFiles: failedJsCount,
    },
    sessionInfo,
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
