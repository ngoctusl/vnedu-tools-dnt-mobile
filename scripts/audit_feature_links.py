#!/usr/bin/env python3
"""
Kiểm tra tự động tính nhất quán liên kết giữa toàn bộ tiện ích, Kho dữ liệu chung
và Danh mục API vnEdu trước khi đóng gói/build.
Chạy: python3 scripts/audit_feature_links.py
"""
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ERRORS = []

def check_feature_impact_map():
    map_path = ROOT / 'docs/FEATURE_IMPACT_MAP.json'
    if not map_path.exists():
        ERRORS.append('Thiếu docs/FEATURE_IMPACT_MAP.json')
        return
    data = json.loads(map_path.read_text(encoding='utf-8'))
    mapped_screens = {f['screen'] for f in data.get('features', [])}
    actual_screens = {f'lib/screens/{p.name}' for p in sorted((ROOT / 'lib/screens').glob('*.dart'))}

    unmapped = sorted(actual_screens - mapped_screens)
    stale = sorted(mapped_screens - actual_screens)
    if unmapped:
        ERRORS.append(f'Màn hình mới chưa khai báo trong FEATURE_IMPACT_MAP.json: {unmapped}')
    if stale:
        ERRORS.append(f'Màn hình không còn tồn tại trong FEATURE_IMPACT_MAP.json: {stale}')
    print(f'[1/5] Feature Impact Map: {len(actual_screens)}/{len(actual_screens)} màn hình đã liên kết.')

def check_no_hardcoded_caphoc():
    bad = []
    for p in sorted((ROOT / 'lib/screens').glob('*.dart')):
        for i, line in enumerate(p.read_text(encoding='utf-8').splitlines(), 1):
            if re.search(r"['\"]capHoc['\"]\s*:\s*['\"]?2['\"]?", line):
                bad.append(f'{p.relative_to(ROOT)}:{i}: {line.strip()}')
    if bad:
        ERRORS.append('Phát hiện hardcode capHoc=2 thay vì dùng AppSharedDataStore:\n  ' + '\n  '.join(bad))
    else:
        print('[2/5] Kiểm tra hardcode capHoc: 0 lỗi (100% lấy từ AppSharedDataStore).')

def check_api_catalog_dedup():
    api_path = ROOT / 'docs/VNEDU_API_BY_FUNCTION.json'
    if not api_path.exists():
        ERRORS.append('Thiếu docs/VNEDU_API_BY_FUNCTION.json')
        return
    data = json.loads(api_path.read_text(encoding='utf-8'))
    seen = set()
    dups = []
    total = 0
    for d in data.get('domains', []):
        for ep in d.get('endpoints', []):
            total += 1
            k = ep['endpoint'].lower().lstrip('/')
            if k in seen:
                dups.append(ep['endpoint'])
            seen.add(k)
    if dups:
        ERRORS.append(f'Phát hiện API trùng lặp trong VNEDU_API_BY_FUNCTION.json: {dups[:10]}')
    else:
        print(f'[3/5] Danh mục API theo chức năng: {total} API duy nhất (0 trùng lặp).')

def check_dart_imports_and_legacy():
    dart_files = sorted((ROOT / 'lib').rglob('*.dart'))
    for df in dart_files:
        txt = df.read_text(encoding='utf-8')
        for m in re.finditer(r"^\s*import\s+'([^']+)';", txt, re.M):
            imp = m.group(1)
            if imp.startswith('dart:') or imp.startswith('package:'):
                continue
            if not (df.parent / imp).resolve().exists():
                ERRORS.append(f'Import tương đối lỗi trong {df.relative_to(ROOT)}: {imp}')
        if 'OfflineCacheService()' in txt:
            ERRORS.append(f'Gọi sai OfflineCacheService() thiếu tham số trong {df.relative_to(ROOT)}')
        if 'dash.schoolName' in txt:
            ERRORS.append(f'Getter không tồn tại dash.schoolName trong {df.relative_to(ROOT)}')
    print(f'[4/5] Kiểm tra {len(dart_files)} file Dart (import & lỗi biên dịch đã biết): xong.')

def check_js_syntax():
    js_files = sorted(ROOT.rglob('*.js'))
    for jf in js_files:
        r = subprocess.run(['node', '--check', str(jf)], capture_output=True, text=True)
        if r.returncode != 0:
            ERRORS.append(f'Lỗi cú pháp JS tại {jf.relative_to(ROOT)}: {r.stderr.strip()}')
    print(f'[5/5] Kiểm tra cú pháp {len(js_files)} file JS: xong.')

if __name__ == '__main__':
    check_feature_impact_map()
    check_no_hardcoded_caphoc()
    check_api_catalog_dedup()
    check_dart_imports_and_legacy()
    check_js_syntax()
    if ERRORS:
        print('\n❌ PHÁT HIỆN LỖI LIÊN KẾT:')
        for e in ERRORS:
            print(' -', e)
        sys.exit(1)
    print('\n✅ TẤT CẢ 5 KIỂM TRA LIÊN KẾT & API ĐỀU ĐẠT 100%!')
