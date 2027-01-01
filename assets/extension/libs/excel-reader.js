/**
 * Lightweight offline multi-sheet Excel (.xls BIFF8, .xlsx OOXML) + CSV/JSON reader
 * Designed for reading vnEdu student lists (Lớp học, Họ và tên) in Chrome Extensions (MV3).
 */
(function(global) {
    'use strict';

    function normalizeHeader(str) {
        return String(str || '')
            .toLowerCase()
            .normalize('NFD')
            .replace(/[\u0300-\u036f]/g, '')
            .replace(/đ/g, 'd')
            .replace(/\s+/g, ' ')
            .trim();
    }

    // ==================== BIFF8 (.XLS) MULTI-SHEET PARSER ====================
    function extractWorkbookStreamFromOLE2(u8) {
        const dv = new DataView(u8.buffer, u8.byteOffset, u8.byteLength);
        if (u8.length < 512 || dv.getUint32(0, false) !== 0xD0CF11E0 || dv.getUint32(4, false) !== 0xA1B11AE1) {
            return null;
        }

        const sectorShift = dv.getUint16(30, true);
        const sectorSize = 1 << sectorShift;
        const dirFirstSector = dv.getUint32(48, true);
        const difatFirstSector = dv.getUint32(68, true);
        const difatCount = dv.getUint32(72, true);

        const sectorOffset = (sec) => (sec + 1) * sectorSize;
        const maxSector = Math.floor((u8.length - sectorSize) / sectorSize);

        const fatSectors = [];
        for (let i = 0; i < 109; i++) {
            const s = dv.getUint32(76 + i * 4, true);
            if (s < 0xFFFFFFFC && s <= maxSector) fatSectors.push(s);
        }
        let difSec = difatFirstSector;
        const seenDif = new Set();
        for (let d = 0; d < difatCount && difSec < 0xFFFFFFFC && difSec <= maxSector && !seenDif.has(difSec); d++) {
            seenDif.add(difSec);
            const off = sectorOffset(difSec);
            const entriesPerSec = (sectorSize / 4) - 1;
            for (let i = 0; i < entriesPerSec; i++) {
                const s = dv.getUint32(off + i * 4, true);
                if (s < 0xFFFFFFFC && s <= maxSector) fatSectors.push(s);
            }
            difSec = dv.getUint32(off + entriesPerSec * 4, true);
        }

        const fat = [];
        for (const fs of fatSectors) {
            const off = sectorOffset(fs);
            if (off + sectorSize > u8.length) continue;
            for (let i = 0; i < sectorSize / 4; i++) {
                fat.push(dv.getUint32(off + i * 4, true));
            }
        }

        function readChain(startSec, expectedSize) {
            const chunks = [];
            const seen = new Set();
            let cur = startSec;
            let total = 0;
            while (cur < 0xFFFFFFFC && cur <= maxSector && !seen.has(cur)) {
                seen.add(cur);
                const off = sectorOffset(cur);
                if (off + sectorSize > u8.length) break;
                chunks.push(u8.subarray(off, off + sectorSize));
                total += sectorSize;
                if (expectedSize && total >= expectedSize) break;
                cur = (cur < fat.length) ? fat[cur] : 0xFFFFFFFE;
            }
            const outLen = expectedSize ? Math.min(expectedSize, total) : total;
            const out = new Uint8Array(outLen);
            let pos = 0;
            for (const c of chunks) {
                const take = Math.min(c.length, outLen - pos);
                if (take <= 0) break;
                out.set(c.subarray(0, take), pos);
                pos += take;
            }
            return out;
        }

        const dirData = readChain(dirFirstSector, 0);
        const dirDv = new DataView(dirData.buffer, dirData.byteOffset, dirData.byteLength);
        for (let off = 0; off + 128 <= dirData.length; off += 128) {
            const nameLen = dirDv.getUint16(off + 64, true);
            if (nameLen < 2 || nameLen > 64) continue;
            let name = '';
            for (let i = 0; i < nameLen - 2; i += 2) {
                name += String.fromCharCode(dirDv.getUint16(off + i, true));
            }
            const lower = name.toLowerCase();
            if (lower === 'workbook' || lower === 'book') {
                const startSec = dirDv.getUint32(off + 116, true);
                const size = dirDv.getUint32(off + 120, true);
                return readChain(startSec, size);
            }
        }
        return null;
    }

    function decodeRK(rk) {
        const isDiv100 = (rk & 0x01) !== 0;
        const isInt = (rk & 0x02) !== 0;
        let val;
        if (isInt) {
            val = rk >> 2;
        } else {
            const buf = new ArrayBuffer(8);
            const v = new DataView(buf);
            v.setUint32(0, 0, true);
            v.setUint32(4, rk & 0xFFFFFFFC, true);
            val = v.getFloat64(0, true);
        }
        if (isDiv100) val /= 100;
        return Number.isInteger(val) ? val : Number(val.toFixed(2));
    }

    function parseBIFF8AllSheets(wbBytes) {
        const dv = new DataView(wbBytes.buffer, wbBytes.byteOffset, wbBytes.byteLength);
        const len = wbBytes.length;

        const records = [];
        let pos = 0;
        while (pos + 4 <= len) {
            const id = dv.getUint16(pos, true);
            const rlen = dv.getUint16(pos + 2, true);
            pos += 4;
            if (pos + rlen > len) break;
            records.push({ id, offset: pos, length: rlen });
            pos += rlen;
        }

        // Collect BOUNDSHEET (0x0085) sheet names
        const sheetNames = [];
        for (const rec of records) {
            if (rec.id === 0x0085 && rec.length >= 8) {
                const cch = wbBytes[rec.offset + 6];
                const flg = wbBytes[rec.offset + 7];
                let p = rec.offset + 8;
                let sname = '';
                if (flg & 1) {
                    for (let i = 0; i < cch && p + 1 < rec.offset + rec.length; i++, p += 2) {
                        sname += String.fromCharCode(dv.getUint16(p, true));
                    }
                } else {
                    for (let i = 0; i < cch && p < rec.offset + rec.length; i++, p++) {
                        sname += String.fromCharCode(wbBytes[p]);
                    }
                }
                sheetNames.push(sname.trim());
            }
        }

        // Parse Shared String Table (SST 0x00FC + CONTINUE 0x003C)
        const sst = [];
        for (let rIdx = 0; rIdx < records.length; rIdx++) {
            if (records[rIdx].id !== 0x00FC) continue;
            const segs = [records[rIdx]];
            let next = rIdx + 1;
            while (next < records.length && records[next].id === 0x003C) {
                segs.push(records[next]);
                next++;
            }

            let segIdx = 0;
            let curOff = segs[0].offset + 8;
            let curEnd = segs[0].offset + segs[0].length;
            const totalUnique = dv.getUint32(segs[0].offset + 4, true);

            const ensureSeg = () => {
                while (curOff >= curEnd && segIdx + 1 < segs.length) {
                    segIdx++;
                    curOff = segs[segIdx].offset;
                    curEnd = segs[segIdx].offset + segs[segIdx].length;
                }
                return curOff < curEnd;
            };
            const readU8 = () => (ensureSeg() ? wbBytes[curOff++] : 0);
            const readU16 = () => { const b0 = readU8(); const b1 = readU8(); return b0 | (b1 << 8); };
            const readU32 = () => { const w0 = readU16(); const w1 = readU16(); return (w0 | (w1 << 16)) >>> 0; };
            const skipBytes = (n) => {
                let rem = n;
                while (rem > 0 && ensureSeg()) {
                    const take = Math.min(curEnd - curOff, rem);
                    curOff += take;
                    rem -= take;
                }
            };

            for (let s = 0; s < totalUnique; s++) {
                if (!ensureSeg()) break;
                const charCount = readU16();
                const flags = readU8();
                let isUnicode = (flags & 0x01) !== 0;
                const hasExt = (flags & 0x04) !== 0;
                const hasRich = (flags & 0x08) !== 0;

                const rtRuns = hasRich ? readU16() : 0;
                const extSize = hasExt ? readU32() : 0;

                let str = '';
                let charsLeft = charCount;
                while (charsLeft > 0) {
                    if (curOff >= curEnd) {
                        if (segIdx + 1 >= segs.length) break;
                        segIdx++;
                        curOff = segs[segIdx].offset;
                        curEnd = segs[segIdx].offset + segs[segIdx].length;
                        const contFlag = wbBytes[curOff++];
                        isUnicode = (contFlag & 0x01) !== 0;
                    }
                    const bytesPerChar = isUnicode ? 2 : 1;
                    const take = Math.min(charsLeft, Math.floor((curEnd - curOff) / bytesPerChar));
                    if (take <= 0) break;
                    if (isUnicode) {
                        for (let i = 0; i < take; i++) {
                            str += String.fromCharCode(dv.getUint16(curOff, true));
                            curOff += 2;
                        }
                    } else {
                        for (let i = 0; i < take; i++) {
                            str += String.fromCharCode(wbBytes[curOff++]);
                        }
                    }
                    charsLeft -= take;
                }

                if (rtRuns > 0) skipBytes(rtRuns * 4);
                if (extSize > 0) skipBytes(extSize);
                sst.push(str);
            }
            break;
        }

        // Parse ALL worksheets (each BOF with substream type 0x0010)
        const sheets = [];
        let inSheet = false;
        let sheetIdx = 0;
        let rowsMap = new Map();

        const flushSheet = () => {
            if (!inSheet) return;
            const maxRow = rowsMap.size > 0 ? Math.max(...rowsMap.keys()) : -1;
            const rows = [];
            for (let r = 0; r <= maxRow; r++) {
                rows.push(rowsMap.get(r) || []);
            }
            sheets.push({ name: sheetNames[sheetIdx] || `Sheet${sheetIdx + 1}`, rows });
            sheetIdx++;
            rowsMap = new Map();
            inSheet = false;
        };

        const setCell = (r, c, val) => {
            if (!rowsMap.has(r)) rowsMap.set(r, []);
            rowsMap.get(r)[c] = val;
        };

        for (const rec of records) {
            if (rec.id === 0x0809 && rec.length >= 4) { // BOF
                const dt = dv.getUint16(rec.offset + 2, true);
                if (dt === 0x0010) {
                    if (inSheet) flushSheet();
                    inSheet = true;
                    rowsMap = new Map();
                }
                continue;
            }
            if (rec.id === 0x000A && inSheet) { // EOF
                flushSheet();
                continue;
            }
            if (!inSheet) continue;

            if (rec.id === 0x00FD && rec.length >= 10) { // LABELSST
                const r = dv.getUint16(rec.offset, true);
                const c = dv.getUint16(rec.offset + 2, true);
                const sstIdx = dv.getUint32(rec.offset + 6, true);
                if (sstIdx < sst.length) setCell(r, c, sst[sstIdx]);
            } else if (rec.id === 0x0204 && rec.length >= 9) { // LABEL
                const r = dv.getUint16(rec.offset, true);
                const c = dv.getUint16(rec.offset + 2, true);
                const cch = dv.getUint16(rec.offset + 6, true);
                const flg = wbBytes[rec.offset + 8];
                let p = rec.offset + 9;
                let str = '';
                if (flg & 1) {
                    for (let i = 0; i < cch && p + 1 < rec.offset + rec.length; i++, p += 2) {
                        str += String.fromCharCode(dv.getUint16(p, true));
                    }
                } else {
                    for (let i = 0; i < cch && p < rec.offset + rec.length; i++, p++) {
                        str += String.fromCharCode(wbBytes[p]);
                    }
                }
                setCell(r, c, str);
            } else if (rec.id === 0x027E && rec.length >= 10) { // RK
                const r = dv.getUint16(rec.offset, true);
                const c = dv.getUint16(rec.offset + 2, true);
                setCell(r, c, String(decodeRK(dv.getUint32(rec.offset + 6, true))));
            } else if (rec.id === 0x00BD && rec.length >= 6) { // MULRK
                const r = dv.getUint16(rec.offset, true);
                const cFirst = dv.getUint16(rec.offset + 2, true);
                const count = Math.floor((rec.length - 6) / 6);
                for (let k = 0; k < count; k++) {
                    const rkVal = dv.getUint32(rec.offset + 4 + k * 6 + 2, true);
                    setCell(r, cFirst + k, String(decodeRK(rkVal)));
                }
            } else if (rec.id === 0x0203 && rec.length >= 14) { // NUMBER
                const r = dv.getUint16(rec.offset, true);
                const c = dv.getUint16(rec.offset + 2, true);
                const num = dv.getFloat64(rec.offset + 6, true);
                setCell(r, c, String(Number.isInteger(num) ? num : Number(num.toFixed(2))));
            }
        }
        if (inSheet) flushSheet();
        return sheets;
    }

    // ==================== OOXML (.XLSX) MULTI-SHEET PARSER ====================
    async function inflateRaw(compressed) {
        if (typeof DecompressionStream === 'undefined') {
            throw new Error('Trình duyệt không hỗ trợ giải nén XLSX.');
        }
        const ds = new DecompressionStream('deflate-raw');
        const writer = ds.writable.getWriter();
        writer.write(compressed);
        writer.close();
        const chunks = [];
        const reader = ds.readable.getReader();
        while (true) {
            const { value, done } = await reader.read();
            if (done) break;
            chunks.push(value);
        }
        const total = chunks.reduce((s, c) => s + c.length, 0);
        const out = new Uint8Array(total);
        let pos = 0;
        for (const c of chunks) {
            out.set(c, pos);
            pos += c.length;
        }
        return out;
    }

    async function unzipAllSheetEntries(u8) {
        const dv = new DataView(u8.buffer, u8.byteOffset, u8.byteLength);
        let eocd = -1;
        for (let i = u8.length - 22; i >= Math.max(0, u8.length - 65558); i--) {
            if (dv.getUint32(i, true) === 0x06054B50) {
                eocd = i;
                break;
            }
        }
        if (eocd < 0) return null;

        const cdCount = dv.getUint16(eocd + 10, true);
        let cdOff = dv.getUint32(eocd + 16, true);
        const decoder = new TextDecoder('utf-8');
        const entries = {};

        for (let i = 0; i < cdCount && cdOff + 46 <= u8.length; i++) {
            if (dv.getUint32(cdOff, true) !== 0x02014B50) break;
            const method = dv.getUint16(cdOff + 10, true);
            const compSize = dv.getUint32(cdOff + 20, true);
            const nameLen = dv.getUint16(cdOff + 28, true);
            const extraLen = dv.getUint16(cdOff + 30, true);
            const commentLen = dv.getUint16(cdOff + 32, true);
            const localOff = dv.getUint32(cdOff + 42, true);
            const name = decoder.decode(u8.subarray(cdOff + 46, cdOff + 46 + nameLen));
            cdOff += 46 + nameLen + extraLen + commentLen;

            if (name === 'xl/sharedStrings.xml' || name === 'xl/workbook.xml' || /^xl\/worksheets\/sheet\d+\.xml$/i.test(name)) {
                const lNameLen = dv.getUint16(localOff + 26, true);
                const lExtraLen = dv.getUint16(localOff + 28, true);
                const dataStart = localOff + 30 + lNameLen + lExtraLen;
                const raw = u8.subarray(dataStart, dataStart + compSize);
                const bytes = method === 8 ? await inflateRaw(raw) : raw;
                entries[name] = decoder.decode(bytes);
            }
        }
        return entries;
    }

    function colLettersToIndex(letters) {
        let idx = 0;
        for (let i = 0; i < letters.length; i++) {
            idx = idx * 26 + (letters.charCodeAt(i) - 64);
        }
        return idx - 1;
    }

    function decodeXml(s) {
        return s
            .replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>')
            .replace(/&quot;/g, '"').replace(/&apos;/g, "'");
    }

    function parseXlsxXmlStrings(xmlText) {
        const list = [];
        const siRegex = /<si\b[^>]*>([\s\S]*?)<\/si>/g;
        const tRegex = /<t\b[^>]*>([\s\S]*?)<\/t>/g;
        let m;
        while ((m = siRegex.exec(xmlText)) !== null) {
            let text = '';
            let tm;
            tRegex.lastIndex = 0;
            while ((tm = tRegex.exec(m[1])) !== null) {
                text += decodeXml(tm[1]);
            }
            list.push(text);
        }
        return list;
    }

    function parseXlsxSheetNames(wbXml) {
        const names = [];
        const re = /<sheet\b[^>]*name="([^"]+)"/g;
        let m;
        while ((m = re.exec(wbXml)) !== null) {
            names.push(decodeXml(m[1]).trim());
        }
        return names;
    }

    function parseXlsxSheetXml(sheetXml, sharedStrings) {
        const rows = [];
        const rowRegex = /<row\b[^>]*>([\s\S]*?)<\/row>/g;
        const cellRegex = /<c\b([^>]*)>([\s\S]*?)<\/c>/g;
        let rm;
        while ((rm = rowRegex.exec(sheetXml)) !== null) {
            const rowArr = [];
            let cm;
            cellRegex.lastIndex = 0;
            while ((cm = cellRegex.exec(rm[1])) !== null) {
                const attrs = cm[1];
                const body = cm[2];
                const refMatch = attrs.match(/r="([A-Z]+)\d+"/);
                if (!refMatch) continue;
                const colIdx = colLettersToIndex(refMatch[1]);
                const typeMatch = attrs.match(/t="([^"]+)"/);
                const cellType = typeMatch ? typeMatch[1] : '';

                let val = '';
                if (cellType === 's') {
                    const vm = body.match(/<v>(\d+)<\/v>/);
                    if (vm) val = sharedStrings[parseInt(vm[1], 10)] || '';
                } else if (cellType === 'inlineStr') {
                    const tm = body.match(/<t\b[^>]*>([\s\S]*?)<\/t>/);
                    if (tm) val = decodeXml(tm[1]);
                } else {
                    const vm = body.match(/<v>([\s\S]*?)<\/v>/);
                    if (vm) val = decodeXml(vm[1]);
                }
                rowArr[colIdx] = val;
            }
            rows.push(rowArr);
        }
        return rows;
    }

    // ==================== MULTI-SHEET -> CLASS MAP ====================
    function extractStudentsAndStatsFromSheets(sheets, opts = {}) {
        const map = {};
        const stats = {}; // lop -> { total, female, boarding, boardingFemale }
        const boardingStudents = new Set(); // "LOP||TEN_NORM" fallback nếu có sheet n.tru riêng
        const disabledStudents = new Set(); // "LOP||TEN_NORM" fallback nếu có sheet khuyet tat riêng

        // Quét trước sheet bán trú/nội trú/khuyết tật nếu file MOET tách riêng sheet
        for (const sheet of sheets) {
            const normSheet = normalizeHeader(sheet.name);
            const isBtSheet = /^(n\.tru|noi tru|ban tru)/.test(normSheet);
            const isKtSheet = /^(khuyet tat)/.test(normSheet);
            if (isBtSheet || isKtSheet) {
                const rows = sheet.rows || [];
                let hIdx = -1, cTen = -1, cLop = -1;
                for (let r = 0; r < Math.min(rows.length, 20); r++) {
                    const row = rows[r] || [];
                    for (let c = 0; c < row.length; c++) {
                        const h = normalizeHeader(row[c]);
                        if (cTen < 0 && (h === 'ho va ten' || h === 'ho ten' || h.includes('ho va ten'))) cTen = c;
                        if (cLop < 0 && (h === 'lop' || h === 'lop hoc' || h.includes('ten lop'))) cLop = c;
                    }
                    if (cTen >= 0) { hIdx = r; break; }
                }
                if (cTen >= 0) {
                    const targetSet = isBtSheet ? boardingStudents : disabledStudents;
                    for (let r = hIdx + 1; r < rows.length; r++) {
                        const row = rows[r] || [];
                        const t = normalizeHeader(row[cTen]);
                        const l = String(cLop >= 0 ? row[cLop] : '').trim().toUpperCase();
                        if (t && l) targetSet.add(`${l}||${t}`);
                    }
                }
            }
        }

        for (const sheet of sheets) {
            const normSheet = normalizeHeader(sheet.name);
            if (/^(huong dan|danh muc|khuyet tat|dien chinh sach|n\.tru|noi tru|ban tru)/.test(normSheet)) continue;
            const rows = sheet.rows || [];
            if (!rows.length) continue;

            let headerRowIdx = -1;
            let colLop = -1, colTen = -1, colNu = -1, colGioiTinh = -1, colBanTru = -1, colKt = -1, colNgheo = -1, colCanNgheo = -1;

            for (let r = 0; r < Math.min(rows.length, 25); r++) {
                const row = rows[r] || [];
                let foundLop = -1, foundTen = -1, foundNu = -1, foundGt = -1, foundBt = -1, foundKt = -1, foundNgheo = -1, foundCanNgheo = -1;
                for (let c = 0; c < row.length; c++) {
                    const h = normalizeHeader(row[c]);
                    if (!h) continue;
                    if (foundTen < 0 && (h === 'ho va ten' || h === 'ho ten' || h.includes('ho va ten') || h.includes('ten hoc sinh'))) {
                        foundTen = c;
                    }
                    if (foundLop < 0 && (h === 'lop hoc' || h === 'lop' || h.includes('ten lop'))) {
                        foundLop = c;
                    }
                    if (foundGt < 0 && (h.includes('gioi tinh') || h === 'gioi' || h === 'nam/nu')) {
                        foundGt = c;
                    }
                    if (foundNu < 0 && (h === 'nu' || h.includes('hs nu') || h.includes('hoc sinh nu') || h.startsWith('nu ('))) {
                        foundNu = c;
                    }
                    if (foundBt < 0 && (h === 'bt' || h === 'hs bt' || h === 'o bt' || h.includes('ban tru') || h.includes('noi tru'))) {
                        foundBt = c;
                    }
                    if (foundKt < 0 && (h === 'kt' || h === 'hs kt' || h.includes('khuyet tat'))) {
                        foundKt = c;
                    }
                    if (foundCanNgheo < 0 && h.includes('can ngheo')) {
                        foundCanNgheo = c;
                    }
                    if (foundNgheo < 0 && !h.includes('can ngheo') && (h === 'ngheo' || h.includes('ho ngheo') || h.includes('dien ngheo'))) {
                        foundNgheo = c;
                    }
                }
                if (foundTen >= 0) {
                    // Hỗ trợ header gộp 2-3 dòng (r-1, r, r+1) trong file exportAllMau3
                    for (const rr of [r - 1, r + 1]) {
                        if (rr < 0 || rr >= rows.length) continue;
                        const adj = rows[rr] || [];
                        for (let c = 0; c < adj.length; c++) {
                            const h = normalizeHeader(adj[c]);
                            if (!h) continue;
                            if (foundLop < 0 && (h === 'lop hoc' || h === 'lop' || h.includes('ten lop'))) foundLop = c;
                            if (foundGt < 0 && (h.includes('gioi tinh') || h === 'gioi' || h === 'nam/nu')) foundGt = c;
                            if (foundNu < 0 && (h === 'nu' || h.includes('hs nu') || h.includes('hoc sinh nu') || h.startsWith('nu ('))) foundNu = c;
                            if (foundBt < 0 && (h === 'bt' || h === 'hs bt' || h === 'o bt' || h.includes('ban tru') || h.includes('noi tru'))) foundBt = c;
                            if (foundKt < 0 && (h === 'kt' || h === 'hs kt' || h.includes('khuyet tat'))) foundKt = c;
                            if (foundCanNgheo < 0 && h.includes('can ngheo')) foundCanNgheo = c;
                            if (foundNgheo < 0 && !h.includes('can ngheo') && (h === 'ngheo' || h.includes('ho ngheo') || h.includes('dien ngheo'))) foundNgheo = c;
                        }
                    }
                    // Quét thêm toàn bộ vùng header 0..25 nếu cột bán trú nằm ở dòng tiêu đề riêng
                    if (foundBt < 0) {
                        for (let rr = 0; rr < Math.min(rows.length, 25); rr++) {
                            const adj = rows[rr] || [];
                            for (let c = 0; c < adj.length; c++) {
                                const h = normalizeHeader(adj[c]);
                                if (h && (h === 'bt' || h === 'hs bt' || h === 'o bt' || h.includes('ban tru') || h.includes('noi tru'))) {
                                    foundBt = c;
                                    break;
                                }
                            }
                            if (foundBt >= 0) break;
                        }
                    }
                    if (foundBt < 0 && opts && opts.preferColBA) {
                        const maxCols = Math.max(
                            (rows[r] || []).length,
                            (rows[r + 1] || []).length,
                            (rows[r + 2] || []).length
                        );
                        if (maxCols > 52) foundBt = 52; // Cột BA (0-based = 52) trong exportAllMau3
                    }
                    headerRowIdx = r;
                    colTen = foundTen;
                    colLop = foundLop;
                    colNu = foundNu;
                    colGioiTinh = foundGt;
                    colBanTru = foundBt;
                    colKt = foundKt;
                    colNgheo = foundNgheo;
                    colCanNgheo = foundCanNgheo;
                    break;
                }
            }

            if (colTen < 0) continue;

            const fallbackClass = String(sheet.name || '').trim().toUpperCase();
            for (let r = headerRowIdx + 1; r < rows.length; r++) {
                const row = rows[r] || [];
                const ten = String(row[colTen] || '').replace(/\s+/g, ' ').trim();
                const lopRaw = colLop >= 0 ? String(row[colLop] || '').trim() : fallbackClass;
                const lop = (lopRaw || fallbackClass).toUpperCase();
                if (!ten || ten.length <= 1 || !lop) continue;
                if (/^(tổng|cộng|stt|họ và tên|\d+)(\s|:|$)/i.test(ten.toLowerCase())) continue;

                if (!map[lop]) map[lop] = [];
                map[lop].push(ten);

                if (!stats[lop]) stats[lop] = { total: 0, female: 0, boarding: 0, boardingFemale: 0, disabled: 0, poor: 0, nearPoor: 0 };
                stats[lop].total++;

                let isFemale = false;
                if (colGioiTinh >= 0) {
                    const gt = normalizeHeader(row[colGioiTinh]);
                    if (gt === 'nu' || gt === 'n' || gt === 'female' || gt === '0') isFemale = true;
                }
                if (!isFemale && colNu >= 0) {
                    const nuVal = normalizeHeader(row[colNu]);
                    if (nuVal === 'x' || nuVal === '1' || nuVal === 'co' || nuVal === 'nu') isFemale = true;
                }

                let isBoarding = false;
                if (colBanTru >= 0) {
                    const btVal = normalizeHeader(row[colBanTru]);
                    if (btVal && btVal !== '0' && btVal !== 'khong' && btVal !== 'khong ban tru' && btVal !== 'k' && btVal !== 'no' && btVal !== '-') {
                        isBoarding = true;
                    }
                }
                if (!isBoarding && boardingStudents.has(`${lop}||${normalizeHeader(ten)}`)) {
                    isBoarding = true;
                }

                if (isFemale) stats[lop].female++;
                if (isBoarding) {
                    stats[lop].boarding++;
                    if (isFemale) stats[lop].boardingFemale++;
                }

                const isTruthyAttr = (v) => Boolean(v && v !== '0' && v !== 'khong' && v !== 'khong co' && v !== 'binh thuong' && v !== 'k' && v !== 'no' && v !== '-');
                let isDisabled = false;
                if (colKt >= 0 && isTruthyAttr(normalizeHeader(row[colKt]))) isDisabled = true;
                if (!isDisabled && disabledStudents.has(`${lop}||${normalizeHeader(ten)}`)) isDisabled = true;
                if (isDisabled) stats[lop].disabled++;

                let isNearPoor = false;
                let isPoor = false;
                if (colCanNgheo >= 0) {
                    const cnVal = normalizeHeader(row[colCanNgheo]);
                    if (isTruthyAttr(cnVal)) isNearPoor = true;
                }
                if (colNgheo >= 0) {
                    const nVal = normalizeHeader(row[colNgheo]);
                    if (nVal.includes('can ngheo')) isNearPoor = true;
                    else if (isTruthyAttr(nVal)) isPoor = true;
                }
                if (isPoor) stats[lop].poor++;
                if (isNearPoor) stats[lop].nearPoor++;
            }
        }
        return { map, stats };
    }

    async function parseStudentDetailsFromArrayBuffer(arrayBuffer, opts = {}) {
        const u8 = new Uint8Array(arrayBuffer);

        if (u8.length >= 4 && u8[0] === 0x50 && u8[1] === 0x4B && u8[2] === 0x03 && u8[3] === 0x04) {
            const entries = await unzipAllSheetEntries(u8);
            if (!entries) throw new Error('Không giải nén được file .xlsx');
            const sst = entries['xl/sharedStrings.xml'] ? parseXlsxXmlStrings(entries['xl/sharedStrings.xml']) : [];
            const sheetNames = entries['xl/workbook.xml'] ? parseXlsxSheetNames(entries['xl/workbook.xml']) : [];
            const sheetPaths = Object.keys(entries)
                .filter(k => /^xl\/worksheets\/sheet\d+\.xml$/i.test(k))
                .sort((a, b) => parseInt(a.match(/\d+/)[0], 10) - parseInt(b.match(/\d+/)[0], 10));
            const sheets = sheetPaths.map((p, idx) => ({
                name: sheetNames[idx] || `Sheet${idx + 1}`,
                rows: parseXlsxSheetXml(entries[p], sst)
            }));
            return extractStudentsAndStatsFromSheets(sheets, opts);
        }

        const wbStream = extractWorkbookStreamFromOLE2(u8);
        if (wbStream) {
            const sheets = parseBIFF8AllSheets(wbStream);
            return extractStudentsAndStatsFromSheets(sheets, opts);
        }

        const headText = new TextDecoder().decode(u8.subarray(0, Math.min(600, u8.length))).trim();
        if (/<table[\s>]/i.test(headText) || /<html/i.test(headText) || /<tr[\s>]/i.test(headText)) {
            const fullHtml = new TextDecoder().decode(u8);
            const rows = parseHtmlTableToRows(fullHtml);
            return extractStudentsAndStatsFromSheets([{ name: 'Sheet1', rows }], opts);
        }

        throw new Error('Dữ liệu trả về không phải file Excel (.xls / .xlsx).');
    }

    async function parseStudentArrayBuffer(arrayBuffer) {
        const res = await parseStudentDetailsFromArrayBuffer(arrayBuffer);
        return res.map;
    }


    // ==================== LỊCH BÁO GIẢNG -> BẢNG PHÂN CÔNG GIẢNG DẠY ====================
    function parseHtmlTableToRows(htmlText) {
        const grid = [];
        const placeInGrid = (rowIdx, cellsMeta) => {
            if (!grid[rowIdx]) grid[rowIdx] = [];
            let colIdx = 0;
            for (const cell of cellsMeta) {
                while (grid[rowIdx][colIdx] !== undefined) colIdx++;
                const rs = Math.max(1, parseInt(cell.rowspan, 10) || 1);
                const cs = Math.max(1, parseInt(cell.colspan, 10) || 1);
                for (let dr = 0; dr < rs; dr++) {
                    if (!grid[rowIdx + dr]) grid[rowIdx + dr] = [];
                    for (let dc = 0; dc < cs; dc++) {
                        grid[rowIdx + dr][colIdx + dc] = cell.text;
                    }
                }
                colIdx += cs;
            }
        };

        if (typeof DOMParser !== 'undefined') {
            const doc = new DOMParser().parseFromString(htmlText, 'text/html');
            let rIdx = 0;
            doc.querySelectorAll('tr').forEach(tr => {
                const tds = Array.from(tr.children).filter(el => el.tagName === 'TD' || el.tagName === 'TH');
                if (tds.length === 0) return;
                const cellsMeta = tds.map(td => ({
                    text: td.textContent.replace(/\s+/g, ' ').trim(),
                    rowspan: td.getAttribute('rowspan') || 1,
                    colspan: td.getAttribute('colspan') || 1
                }));
                placeInGrid(rIdx++, cellsMeta);
            });
            return grid.filter(r => Array.isArray(r) && r.some(Boolean));
        }

        // Regex fallback with rowspan/colspan support (for Node.js testing)
        const trRe = /<tr\b[^>]*>([\s\S]*?)<\/tr>/gi;
        const tdRe = /<t[dh]\b([^>]*)>([\s\S]*?)<\/t[dh]>/gi;
        let m, rIdx = 0;
        while ((m = trRe.exec(htmlText)) !== null) {
            const cellsMeta = [];
            let cm;
            tdRe.lastIndex = 0;
            while ((cm = tdRe.exec(m[1])) !== null) {
                const attrs = cm[1] || '';
                const rsM = attrs.match(/rowspan\s*=\s*['"]?(\d+)/i);
                const csM = attrs.match(/colspan\s*=\s*['"]?(\d+)/i);
                const txt = decodeXml(cm[2].replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim());
                cellsMeta.push({ text: txt, rowspan: rsM ? rsM[1] : 1, colspan: csM ? csM[1] : 1 });
            }
            if (cellsMeta.length > 0) placeInGrid(rIdx++, cellsMeta);
        }
        return grid.filter(r => Array.isArray(r) && r.some(Boolean));
    }

    function detectLbgHeaderRow(row) {
        let fLop = -1, fMon = -1, fPhanMon = -1, fTuan = -1, fNgay = -1, fThu = -1;
        let fTietTkb = -1, fBuoi = -1, fPpct = -1, fTenBai = -1, fTrangThai = -1, fGhiChu = -1;
        const genericTietCols = [];

        for (let c = 0; c < row.length; c++) {
            const h = normalizeHeader(row[c]);
            if (!h) continue;
            const hc = h.replace(/\s*\/\s*/g, '/');

            if (fLop < 0 && (hc === 'lop' || hc === 'lop hoc' || hc === 'ten lop' || hc === 'lop day' || hc === 'lop/nhom' || hc.startsWith('lop '))) {
                fLop = c;
            }
            if (fPhanMon < 0 && (hc === 'phan mon' || hc === 'ten phan mon' || (hc.includes('phan mon') && !hc.includes('mon/')))) {
                fPhanMon = c;
            } else if (fMon < 0 && (hc === 'mon' || hc === 'mon hoc' || hc === 'ten mon' || hc === 'ten mon hoc' || hc === 'mon day' || hc === 'mon giang day' || hc === 'bo mon' || hc === 'mon/phan mon' || hc.startsWith('mon ('))) {
                fMon = c;
            }
            if (fTuan < 0 && (hc === 'tuan' || hc === 'tuan hoc' || hc === 'so tuan' || hc === 'tuan thu' || hc === 'tuan day' || hc === 'tuan cm')) {
                fTuan = c;
            }
            if (fNgay < 0 && (hc === 'ngay' || hc === 'ngay day' || hc === 'ngay thang' || hc === 'ngay/thang' || hc === 'thu/ngay' || hc === 'thu ngay' || hc === 'thu, ngay')) {
                fNgay = c;
            }
            if (fThu < 0 && (hc === 'thu' || hc === 'thu trong tuan' || hc === 'thu/ngay' || hc === 'thu ngay' || hc === 'thu, ngay')) {
                fThu = c;
            }
            if (fPpct < 0 && (hc.includes('ppct') || hc === 'tiet ct' || hc === 'tiet chuong trinh' || hc === 'stt tiet' || hc === 'tiet bai' || hc === 'tiet bai day' || hc === 'tiet thu')) {
                fPpct = c;
            } else if (hc === 'buoi' || hc === 'buoi hoc' || hc === 'buoi day' || hc === 'ca') {
                if (fBuoi < 0) fBuoi = c;
            } else if (hc === 'tiet' || hc === 'tiet tkb' || hc === 'tiet day' || hc === 'tiet hoc' || hc === 'buoi/tiet') {
                genericTietCols.push(c);
            }
            if (fTenBai < 0 && (hc.includes('ten bai') || hc.includes('noi dung') || hc === 'bai day' || hc === 'bai hoc')) {
                fTenBai = c;
            }
            if (fTrangThai < 0 && (hc.includes('trang thai') || hc.includes('loai tiet') || hc.includes('hinh thuc') || hc === 'tinh trang')) {
                fTrangThai = c;
            } else if (fGhiChu < 0 && hc.includes('ghi chu')) {
                fGhiChu = c;
            }
        }

        if (genericTietCols.length > 0) {
            fTietTkb = genericTietCols[0];
            if (fPpct < 0 && genericTietCols.length > 1) {
                fPpct = genericTietCols[1];
            }
        }

        if (fLop >= 0 && fMon >= 0) {
            return {
                colLop: fLop, colMon: fMon, colPhanMon: fPhanMon,
                colTuan: fTuan, colNgay: fNgay, colThu: fThu,
                colTietTkb: fTietTkb, colBuoi: fBuoi, colPpct: fPpct, colTenBai: fTenBai, colTrangThai: fTrangThai, colGhiChu: fGhiChu
            };
        }
        return null;
    }

    function parseDateToUtcMs(val) {
        if (val === null || val === undefined) return NaN;
        if (typeof val === 'number') {
            if (val >= 40000 && val <= 60000) return Date.UTC(1899, 11, 30) + Math.floor(val) * 86400000;
            if (val > 1e11) return val; // ms timestamp
            if (val > 1e8) return val * 1000; // sec timestamp
            return NaN;
        }
        const s = String(val).trim();
        if (!s) return NaN;
        if (/^\d{5}(?:\.\d+)?$/.test(s)) {
            const serial = parseFloat(s);
            if (serial >= 40000 && serial <= 60000) return Date.UTC(1899, 11, 30) + Math.floor(serial) * 86400000;
        }
        const dmy = s.match(/\b(\d{1,2})[\/\-.](\d{1,2})[\/\-.](20\d{2})\b/);
        if (dmy) return Date.UTC(parseInt(dmy[3], 10), parseInt(dmy[2], 10) - 1, parseInt(dmy[1], 10));
        const ymd = s.match(/\b(20\d{2})[\/\-.](\d{1,2})[\/\-.](\d{1,2})\b/);
        if (ymd) return Date.UTC(parseInt(ymd[1], 10), parseInt(ymd[2], 10) - 1, parseInt(ymd[3], 10));
        return NaN;
    }

    function normalizeSchoolWeeks(rawItems) {
        if (!Array.isArray(rawItems)) return [];
        const weeks = [];
        for (let i = 0; i < rawItems.length; i++) {
            const it = rawItems[i];
            if (!it || typeof it !== 'object') continue;
            const rawName = String(it.ten_tuan ?? it.ten ?? it.name ?? it.tuan_ten ?? it.title ?? '').trim();
            const rawNum = it.tuan ?? it.tuan_thu ?? it.so_tuan ?? it.stt ?? (rawName.match(/\d{1,2}/)?.[0] || '');
            const tuanNum = parseInt(String(rawNum), 10);
            const label = rawName
                ? (/^\d+$/.test(rawName) ? `Tuần ${rawName}` : rawName)
                : (!isNaN(tuanNum) ? `Tuần ${tuanNum}` : `Tuần ${i + 1}`);

            let startMs = parseDateToUtcMs(it.tu_ngay ?? it.ngay_bat_dau ?? it.ngay_bd ?? it.start_date ?? it.from_date ?? it.bat_dau ?? it.ngay_dau_tuan);
            let endMs = parseDateToUtcMs(it.den_ngay ?? it.ngay_ket_thuc ?? it.ngay_kt ?? it.end_date ?? it.to_date ?? it.ket_thuc ?? it.ngay_cuoi_tuan);

            // Fallback: quét các giá trị chuỗi trong object để tìm 2 mốc ngày (từ ngày - đến ngày)
            if (isNaN(startMs) || isNaN(endMs)) {
                const foundDates = [];
                for (const [k, v] of Object.entries(it)) {
                    if (/created|updated/i.test(k)) continue;
                    const str = String(v ?? '');
                    const re = /\b(?:\d{1,2}[\/\-.]\d{1,2}[\/\-.]20\d{2}|20\d{2}[\/\-.]\d{1,2}[\/\-.]\d{1,2})\b/g;
                    let m;
                    while ((m = re.exec(str)) !== null) {
                        const ms = parseDateToUtcMs(m[0]);
                        if (!isNaN(ms)) foundDates.push(ms);
                    }
                }
                if (foundDates.length >= 2) {
                    foundDates.sort((a, b) => a - b);
                    if (isNaN(startMs)) startMs = foundDates[0];
                    if (isNaN(endMs)) endMs = foundDates[foundDates.length - 1];
                } else if (foundDates.length === 1 && isNaN(startMs)) {
                    startMs = foundDates[0];
                    endMs = startMs + 6 * 86400000;
                }
            }

            if (!isNaN(startMs) && isNaN(endMs)) endMs = startMs + 6 * 86400000;
            if (isNaN(startMs) || isNaN(endMs)) continue;
            if (endMs < startMs) { const tmp = startMs; startMs = endMs; endMs = tmp; }

            // Rút gọn nhãn nếu tên tuần quá dài kèm ngày, ưu tiên giữ "Tuần X" sạch gọn
            const shortLabel = label.match(/tuần\s*(?:thứ\s*)?\d{1,2}/i)
                ? label.replace(/\s*\([^)]*\)\s*$/, '').trim()
                : label;

            weeks.push({
                tuan: !isNaN(tuanNum) ? tuanNum : (i + 1),
                label: shortLabel || `Tuần ${!isNaN(tuanNum) ? tuanNum : (i + 1)}`,
                fullLabel: label,
                startMs,
                endMs
            });
        }
        weeks.sort((a, b) => a.startMs - b.startMs);
        return weeks;
    }

    function findSchoolWeekByDateMs(dateMs, schoolWeeks) {
        if (isNaN(dateMs) || !Array.isArray(schoolWeeks) || schoolWeeks.length === 0) return null;
        for (const w of schoolWeeks) {
            if (dateMs >= w.startMs && dateMs <= w.endMs) return w;
        }
        return null;
    }

    function dateToWeekKey(dateObj) {
        if (!dateObj || isNaN(dateObj.getTime())) return '';
        const d = new Date(Date.UTC(dateObj.getUTCFullYear(), dateObj.getUTCMonth(), dateObj.getUTCDate()));
        const day = d.getUTCDay() || 7;
        d.setUTCDate(d.getUTCDate() - (day - 1));
        return `W:${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}-${String(d.getUTCDate()).padStart(2, '0')}`;
    }

    function formatDateShort(val) {
        if (val === null || val === undefined) return '';
        const s = String(val).trim();
        if (!s) return '';
        if (/^\d{5}(?:\.\d+)?$/.test(s)) {
            const serial = parseFloat(s);
            if (serial >= 40000 && serial <= 60000) {
                const dt = new Date(Date.UTC(1899, 11, 30) + Math.floor(serial) * 86400000);
                return `${String(dt.getUTCDate()).padStart(2, '0')}/${String(dt.getUTCMonth() + 1).padStart(2, '0')}/${dt.getUTCFullYear()}`;
            }
        }
        return s;
    }

    function parseWeekKeyFromCell(val) {
        if (val === null || val === undefined) return '';
        const s = String(val).trim();
        if (!s) return '';
        if (/^\d{5}(?:\.\d+)?$/.test(s)) {
            const serial = parseFloat(s);
            if (serial >= 40000 && serial <= 60000) {
                const dt = new Date(Date.UTC(1899, 11, 30) + Math.floor(serial) * 86400000);
                return dateToWeekKey(dt);
            }
        }
        const dmy = s.match(/\b(\d{1,2})[\/\-.](\d{1,2})[\/\-.](20\d{2})\b/);
        if (dmy) {
            const dt = new Date(Date.UTC(parseInt(dmy[3], 10), parseInt(dmy[2], 10) - 1, parseInt(dmy[1], 10)));
            return dateToWeekKey(dt);
        }
        const ymd = s.match(/\b(20\d{2})[\/\-.](\d{1,2})[\/\-.](\d{1,2})\b/);
        if (ymd) {
            const dt = new Date(Date.UTC(parseInt(ymd[1], 10), parseInt(ymd[2], 10) - 1, parseInt(ymd[3], 10)));
            return dateToWeekKey(dt);
        }
        return '';
    }

    function parseDayOfWeekNum(val) {
        const s = normalizeHeader(val);
        if (!s) return 0;
        const m = s.match(/\b(?:thu\s*)?([2-7])\b/);
        if (m) return parseInt(m[1], 10);
        if (s.includes('chu nhat') || s === 'cn') return 8;
        return 0;
    }

    function parsePpctNumbers(rawCell, tenBaiFallback = '') {
        const parseStr = (txt) => {
            const out = [];
            const cleaned = String(txt || '').trim();
            if (!cleaned) return out;
            // Tách theo dấu phẩy, +, ;, &, khoảng trắng
            const parts = cleaned.split(/[,+;&\s]+/).filter(Boolean);
            for (const part of parts) {
                const rangeM = part.match(/^(\d{1,3})-(\d{1,3})$/);
                if (rangeM) {
                    const a = parseInt(rangeM[1], 10);
                    const b = parseInt(rangeM[2], 10);
                    if (a >= 1 && b >= a && b - a <= 5 && b <= 250) {
                        for (let x = a; x <= b; x++) out.push(x);
                        continue;
                    }
                }
                const singleM = part.match(/^(?:tiết|tiet|t)?\s*(\d{1,3})$/i);
                if (singleM) {
                    const n = parseInt(singleM[1], 10);
                    if (n >= 1 && n <= 250) out.push(n);
                }
            }
            return out;
        };

        const direct = parseStr(rawCell);
        if (direct.length > 0) return direct;

        // Fallback: tìm "Tiết 12" hoặc "Tiết 12,13" trong Tên bài dạy
        const tb = String(tenBaiFallback || '');
        const m = tb.match(/\btiết\s*(?:ppct\s*)?(\d{1,3}(?:\s*[,+\-&]\s*\d{1,3})?)/i);
        if (m) return parseStr(m[1]);
        return [];
    }

    function formatMissingRange(a, b) {
        return a === b ? `${a}` : `${a}–${b}`;
    }

    function computeMaxConsecutiveWeeks(weekKeys) {
        const uniq = Array.from(new Set(weekKeys.filter(Boolean)));
        if (uniq.length <= 1) return uniq.length;

        // Dạng T:N
        const tNums = uniq.map(k => (k.startsWith('T:') ? parseInt(k.slice(2), 10) : NaN)).filter(n => !isNaN(n)).sort((a, b) => a - b);
        if (tNums.length >= 2) {
            let best = 1, cur = 1;
            for (let i = 1; i < tNums.length; i++) {
                if (tNums[i] === tNums[i - 1] + 1) { cur++; if (cur > best) best = cur; }
                else if (tNums[i] > tNums[i - 1] + 1) cur = 1;
            }
            return best;
        }

        // Dạng W:YYYY-MM-DD (Thứ Hai đầu tuần cách nhau 7 ngày)
        const wDays = uniq.map(k => {
            if (!k.startsWith('W:')) return NaN;
            const t = Date.parse(k.slice(2) + 'T00:00:00Z');
            return isNaN(t) ? NaN : Math.round(t / 86400000);
        }).filter(n => !isNaN(n)).sort((a, b) => a - b);
        if (wDays.length >= 2) {
            let best = 1, cur = 1;
            for (let i = 1; i < wDays.length; i++) {
                const diff = wDays[i] - wDays[i - 1];
                if (diff >= 5 && diff <= 9) { cur++; if (cur > best) best = cur; }
                else if (diff > 9) cur = 1;
            }
            return best;
        }

        // Dạng B:block:thu
        return uniq.length;
    }

    function analyzeLbgLessons(lessons, hocKy = 'ALL', minConsecutiveWeeks = 2, schoolRefLessons = null, signedRefLessons = null) {
        const minWeeks = Math.max(1, parseInt(minConsecutiveWeeks, 10) || 2);
        const makeGroupKey = (ls) => `${normalizeHeader(ls.mon)}||${normalizeHeader(ls.phanMon)}||${(ls.lop || '').toUpperCase()}`;
        const makeLooseKey = (ls) => `${normalizeHeader(ls.mon)}||${(ls.lop || '').toUpperCase()}`;

        const byKey = new Map();
        (lessons || []).forEach((ls, idx) => {
            const key = makeGroupKey(ls);
            if (!byKey.has(key)) {
                byKey.set(key, {
                    key,
                    looseKey: makeLooseKey(ls),
                    mon: ls.mon,
                    phanMon: ls.phanMon || '',
                    lop: (ls.lop || '').toUpperCase(),
                    khoi: ls.khoi || '',
                    items: []
                });
            }
            byKey.get(key).items.push({ ...ls, _idx: idx });
        });

        // Lập chỉ mục SĐB / LBG toàn trường theo (môn, phân môn, lớp) để đối chiếu môn dạy thay & tiết GV khác dạy thay
        const schoolExactMap = new Map();
        const schoolLooseMap = new Map();
        if (Array.isArray(schoolRefLessons) && schoolRefLessons.length > 0) {
            schoolRefLessons.forEach(ls => {
                if (!ls) return;
                const ek = makeGroupKey(ls);
                const lk = makeLooseKey(ls);
                if (!schoolExactMap.has(ek)) schoolExactMap.set(ek, []);
                schoolExactMap.get(ek).push(ls);
                if (!schoolLooseMap.has(lk)) schoolLooseMap.set(lk, []);
                schoolLooseMap.get(lk).push(ls);
            });
        }

        const compressRanges = (nums) => {
            if (!nums || nums.length === 0) return [];
            const sorted = Array.from(new Set(nums)).sort((a, b) => a - b);
            const ranges = [];
            let rStart = sorted[0], rPrev = sorted[0];
            for (let i = 1; i < sorted.length; i++) {
                if (sorted[i] === rPrev + 1) rPrev = sorted[i];
                else { ranges.push([rStart, rPrev]); rStart = rPrev = sorted[i]; }
            }
            ranges.push([rStart, rPrev]);
            return ranges;
        };

        const extractPpctNums = (ls) => {
            if (Array.isArray(ls?.ppctNums) && ls.ppctNums.length > 0) return ls.ppctNums.filter(n => Number.isFinite(n) && n > 0);
            const raw = String(ls?.ppctRaw || ls?.tiet_ppct || '').trim();
            const ms = raw.match(/\d+/g);
            return ms ? ms.map(x => parseInt(x, 10)).filter(n => n > 0) : [];
        };

        let maxTeacherWeeks = 0;
        for (const grp of byKey.values()) {
            const dw = new Set(grp.items.map(it => it.weekKey).filter(Boolean)).size;
            if (dw > maxTeacherWeeks) maxTeacherWeeks = dw;
        }

        const analyzed = [];
        const skipped = [];
        let totalIssues = 0;
        const lessonIssuesMap = {}; // lessonIndex -> [issueText]

        // Xây dựng chỉ mục các tiết đã ký SĐB (từ SĐB cá nhân + SĐB toàn trường nếu có)
        const sdbRefAll = [];
        if (Array.isArray(signedRefLessons)) sdbRefAll.push(...signedRefLessons);
        if (Array.isArray(schoolRefLessons)) sdbRefAll.push(...schoolRefLessons);
        const hasSdbRef = sdbRefAll.length > 0;
        const signedByDateSlot = new Set();
        const signedByWeekSlot = new Set();
        const signedByPpct = new Set();
        const normSlotDate = (raw) => {
            const m = String(raw || '').match(/(\d{1,2})\/(\d{1,2})/);
            if (!m) return '';
            return `${String(parseInt(m[1], 10)).padStart(2, '0')}/${String(parseInt(m[2], 10)).padStart(2, '0')}`;
        };
        const normSlotBuoi = (b) => {
            const s = String(b || '').trim().toLowerCase();
            if (s === '2' || s.includes('chi')) return '2';
            if (s === '1' || s.includes('san') || s.includes('sán')) return '1';
            return '';
        };
        const normSlotTiet = (t) => {
            const m = String(t || '').match(/\d+/);
            return m ? String(parseInt(m[0], 10)) : '';
        };
        const normSlotWeek = (w) => {
            const m = String(w || '').match(/\d+/);
            return m ? String(parseInt(m[0], 10)) : '';
        };
        if (hasSdbRef) {
            for (const sr of sdbRefAll) {
                const sLop = String(sr?.lop || '').trim().toUpperCase();
                if (!sLop) continue;
                const sDate = normSlotDate(sr.ngayFull || sr.ngay);
                const sBuoi = normSlotBuoi(sr.buoi);
                const sTiet = normSlotTiet(sr.tietTkb || sr.tiet);
                const sWeek = normSlotWeek(sr.weekKey || sr.weekLabel || sr.tuan);
                const sThu = sr.thuNum ? String(sr.thuNum) : (String(sr.thu || '').match(/\d/)?.[0] || '');
                if (sDate && sTiet) {
                    signedByDateSlot.add(`${sLop}||${sDate}||${sBuoi}||${sTiet}`);
                    signedByDateSlot.add(`${sLop}||${sDate}||||${sTiet}`);
                }
                if (sWeek && sThu && sTiet) {
                    signedByWeekSlot.add(`${sLop}||${sWeek}||${sThu}||${sBuoi}||${sTiet}`);
                    signedByWeekSlot.add(`${sLop}||${sWeek}||${sThu}||||${sTiet}`);
                }
                const sMonNorm = normalizeHeader(sr.mon || '');
                const sPpcts = Array.isArray(sr.ppctNums) && sr.ppctNums.length > 0
                    ? sr.ppctNums
                    : (parseInt(sr.ppctRaw, 10) > 0 ? [parseInt(sr.ppctRaw, 10)] : []);
                for (const pn of sPpcts) {
                    if (sWeek && sMonNorm) signedByPpct.add(`${sLop}||${sMonNorm}||${sWeek}||${pn}`);
                    if (sDate && sMonNorm) signedByPpct.add(`${sLop}||${sMonNorm}||${sDate}||${pn}`);
                }
            }
        }
        const checkLessonSignedSdb = (it) => {
            if (!hasSdbRef || !it) return null;
            const lop = String(it.lop || '').trim().toUpperCase();
            if (!lop) return false;
            const dStr = normSlotDate(it.ngayFull || it.ngay);
            const buoi = normSlotBuoi(it.buoi);
            const tiet = normSlotTiet(it.tietTkb || it.tiet);
            const wk = normSlotWeek(it.weekKey || it.weekLabel || it.tuan);
            const thu = it.thuNum ? String(it.thuNum) : (String(it.thu || '').match(/\d/)?.[0] || '');
            if (dStr && tiet) {
                if (buoi && signedByDateSlot.has(`${lop}||${dStr}||${buoi}||${tiet}`)) return true;
                if (!buoi && signedByDateSlot.has(`${lop}||${dStr}||||${tiet}`)) return true;
            }
            if (wk && thu && tiet) {
                if (buoi && signedByWeekSlot.has(`${lop}||${wk}||${thu}||${buoi}||${tiet}`)) return true;
                if (!buoi && signedByWeekSlot.has(`${lop}||${wk}||${thu}||||${tiet}`)) return true;
            }
            const monNorm = normalizeHeader(it.mon || '');
            const ppcts = Array.isArray(it.ppctNums) && it.ppctNums.length > 0
                ? it.ppctNums
                : (parseInt(it.ppctRaw, 10) > 0 ? [parseInt(it.ppctRaw, 10)] : []);
            for (const pn of ppcts) {
                if (wk && monNorm && signedByPpct.has(`${lop}||${monNorm}||${wk}||${pn}`)) return true;
                if (dStr && monNorm && signedByPpct.has(`${lop}||${monNorm}||${dStr}||${pn}`)) return true;
            }
            return false;
        };
        const getSdbStatusTag = (it) => {
            const st = checkLessonSignedSdb(it);
            if (st === true) return ' [✅ Đã ký SĐB]';
            if (st === false) return ' [⏳ Chưa ký SĐB]';
            return '';
        };

        for (const grp of byKey.values()) {
            const weekKeys = grp.items.map(it => it.weekKey);
            const distinctWeeks = new Set(weekKeys.filter(Boolean)).size;
            const maxConsecutiveWeeks = computeMaxConsecutiveWeeks(weekKeys);
            const label = grp.phanMon ? `${grp.mon} (${grp.phanMon})` : grp.mon;

            const schoolItems = schoolExactMap.get(grp.key) || schoolLooseMap.get(grp.looseKey) || [];
            const myCount = grp.items.length;
            const schoolCount = schoolItems.length;

            // Tính khoảng PPCT của bản thân
            const myPpctList = [];
            grp.items.forEach(it => extractPpctNums(it).forEach(n => myPpctList.push(n)));
            const myMinPpct = myPpctList.length > 0 ? Math.min(...myPpctList) : null;
            const myMaxPpct = myPpctList.length > 0 ? Math.max(...myPpctList) : null;

            // Nhận diện môn dạy thay / dạy tạm vài tiết:
            // 1) Dưới minWeeks tuần liên tục
            // 2) So với SĐB toàn trường lớp đó: mình chỉ dạy phần nhỏ (<= 4 tiết, < 45% tổng tiết lớp, hoặc GV khác dạy >= 3 tiết)
            // 3) Khi chưa có SĐB toàn trường: chỉ dạy <= 4 tiết trong <= 3 tuần trong khi lịch dạy chính >= 5 tuần
            const isMinorityVsSchool = schoolCount > myCount && (
                myCount <= 4 ||
                (myCount / schoolCount) < 0.45 ||
                (schoolCount - myCount) >= 3
            );
            const isFewTempLessons = maxTeacherWeeks >= 5 && myCount <= 4 && distinctWeeks <= 3;
            const isTempSub = (distinctWeeks < minWeeks || maxConsecutiveWeeks < minWeeks) || isMinorityVsSchool || isFewTempLessons;

            if (isTempSub) {
                let wholeClassOk = null;
                let reason = '';
                if (schoolCount > 0) {
                    const wholeCountByPpct = new Map();
                    const seenSlot = new Set();
                    const feedWhole = (arr) => {
                        arr.forEach(it => {
                            const sKey = `${it.weekKey || ''}|${it.thuNum || it.thu || ''}|${it.buoi || ''}|${it.tietTkb || ''}|${extractPpctNums(it).join(',')}`;
                            if (seenSlot.has(sKey)) return;
                            seenSlot.add(sKey);
                            extractPpctNums(it).forEach(n => {
                                wholeCountByPpct.set(n, (wholeCountByPpct.get(n) || 0) + 1);
                            });
                        });
                    };
                    feedWhole(schoolItems);
                    feedWhole(grp.items);

                    const wholeNums = Array.from(wholeCountByPpct.keys()).sort((a, b) => a - b);
                    if (wholeNums.length > 0) {
                        const wMin = wholeNums[0];
                        const wMax = wholeNums[wholeNums.length - 1];
                        const wStart = String(hocKy) === '1' ? 1 : wMin;
                        const wMiss = [];
                        for (let n = wStart; n <= wMax; n++) {
                            if (!wholeCountByPpct.has(n)) wMiss.push(n);
                        }
                        const wDups = wholeNums.filter(n => (wholeCountByPpct.get(n) || 0) > 1);
                        const parts = [];
                        if (wMiss.length > 0) {
                            parts.push('thiếu PPCT ' + compressRanges(wMiss).map(([a, b]) => formatMissingRange(a, b)).join(', '));
                        }
                        if (wDups.length > 0) {
                            parts.push('trùng PPCT ' + wDups.join(', '));
                        }
                        if (parts.length === 0) {
                            wholeClassOk = true;
                            reason = `Ghi chú dạy thay (${myCount} tiết / ${distinctWeeks} tuần): SĐB toàn trường lớp ${grp.lop} đã đủ & đúng PPCT (${wMin}→${wMax}).`;
                        } else {
                            wholeClassOk = false;
                            reason = `Ghi chú dạy thay (${myCount} tiết / ${distinctWeeks} tuần): Kiểm tra SĐB toàn trường lớp ${grp.lop} (${wMin}→${wMax}) thấy ${parts.join('; ')}.`;
                        }
                    }
                }
                if (!reason) {
                    reason = `Ghi chú dạy thay / dạy tạm (${myCount} tiết / ${distinctWeeks} tuần) — không tính lỗi cá nhân (đồng bộ SĐB toàn trường để kiểm tra đủ PPCT cả lớp).`;
                }

                skipped.push({
                    mon: grp.mon,
                    phanMon: grp.phanMon,
                    label,
                    lop: grp.lop,
                    khoi: grp.khoi,
                    lessonCount: myCount,
                    distinctWeeks,
                    maxConsecutiveWeeks,
                    firstPpct: myMinPpct,
                    lastPpct: myMaxPpct,
                    isTempSub: true,
                    wholeClassOk,
                    reason
                });
                continue;
            }

            const schoolPpctSet = new Set();
            schoolItems.forEach(it => extractPpctNums(it).forEach(n => schoolPpctSet.add(n)));

            const issues = [];
            const notes = [];
            const seq = []; // { ppct, item }
            let missingPpctCount = 0;

            for (const it of grp.items) {
                const nums = Array.isArray(it.ppctNums) ? it.ppctNums : [];
                if (nums.length === 0) {
                    missingPpctCount++;
                    const sdbTag = getSdbStatusTag(it);
                    const msg = `Thiếu số tiết PPCT (${it.weekLabel || it.ngay || '—'})${sdbTag}`;
                    issues.push({ type: 'missing_ppct', text: msg, weekLabel: it.weekLabel, ngay: it.ngay, lessonIdx: it._idx, sdbSigned: checkLessonSignedSdb(it) });
                    if (!lessonIssuesMap[it._idx]) lessonIssuesMap[it._idx] = [];
                    lessonIssuesMap[it._idx].push(`Thiếu PPCT${sdbTag}`);
                } else {
                    for (const n of nums) seq.push({ ppct: n, item: it });
                }
            }

            let firstPpct = null, lastPpct = null;
            if (seq.length > 0) {
                const countByPpct = new Map(); // ppct -> [item, ...]
                let minPpct = Infinity;
                let maxPpct = -Infinity;
                for (const entry of seq) {
                    const n = entry.ppct;
                    if (n < minPpct) minPpct = n;
                    if (n > maxPpct) maxPpct = n;
                    if (!countByPpct.has(n)) countByPpct.set(n, []);
                    countByPpct.get(n).push(entry.item);
                }

                // 1. Kiểm tra các tiết PPCT bị thiếu hoàn toàn trong cả kỳ (đối chiếu SĐB toàn trường để loại trừ tiết có GV khác dạy thay)
                const rangeStart = String(hocKy) === '1' ? 1 : minPpct;
                const missingNums = [];
                const coveredByOther = [];
                for (let n = rangeStart; n <= maxPpct; n++) {
                    if (!countByPpct.has(n)) {
                        if (schoolPpctSet.has(n)) coveredByOther.push(n);
                        else missingNums.push(n);
                    }
                }

                if (coveredByOther.length > 0) {
                    const covTxt = compressRanges(coveredByOther).map(([a, b]) => formatMissingRange(a, b)).join(', ');
                    notes.push(`Ghi chú: Tiết PPCT ${covTxt} đã có GV khác dạy thay trên SĐB toàn trường (lớp vẫn đủ PPCT).`);
                }

                if (missingNums.length > 0) {
                    const ranges = compressRanges(missingNums);
                    for (const [a, b] of ranges) {
                        const missTxt = formatMissingRange(a, b);
                        const nextExisting = countByPpct.get(b + 1)?.[0];
                        const sdbTag = nextExisting ? getSdbStatusTag(nextExisting) : '';
                        const loc = nextExisting ? [nextExisting.weekLabel, nextExisting.ngay].filter(Boolean).join(' • ') : '';
                        const msg = `Thiếu tiết PPCT ${missTxt}${loc ? ` (trước tiết ${b + 1} — ${loc}${sdbTag})` : sdbTag}`;
                        issues.push({
                            type: 'missing',
                            text: msg,
                            weekLabel: nextExisting?.weekLabel || '',
                            ngay: nextExisting?.ngay || '',
                            lessonIdx: nextExisting ? nextExisting._idx : -1,
                            sdbSigned: nextExisting ? checkLessonSignedSdb(nextExisting) : null
                        });
                        if (nextExisting) {
                            if (!lessonIssuesMap[nextExisting._idx]) lessonIssuesMap[nextExisting._idx] = [];
                            lessonIssuesMap[nextExisting._idx].push(`Thiếu PPCT ${missTxt}${sdbTag}`);
                        }
                    }
                }

                // 2. Kiểm tra các tiết PPCT bị trùng lặp (xuất hiện >= 2 lần trong cả kỳ)
                const sortedPpcts = Array.from(countByPpct.keys()).sort((a, b) => a - b);
                for (const n of sortedPpcts) {
                    const list = countByPpct.get(n);
                    if (list.length > 1) {
                        const locs = list.map(it => {
                            const baseLoc = [it.weekLabel, it.ngay ? it.ngay.slice(0, 5) : ''].filter(Boolean).join(' ');
                            return baseLoc ? `${baseLoc}${getSdbStatusTag(it)}` : '';
                        }).filter(Boolean);
                        const msg = `Trùng tiết PPCT ${n} (${list.length} lần${locs.length ? ': ' + locs.join(', ') : ''})`;
                        issues.push({
                            type: 'dup',
                            text: msg,
                            weekLabel: list[1]?.weekLabel || '',
                            ngay: list[1]?.ngay || '',
                            lessonIdx: list[1]?._idx ?? -1,
                            sdbSigned: checkLessonSignedSdb(list[1])
                        });
                        for (const it of list) {
                            if (!lessonIssuesMap[it._idx]) lessonIssuesMap[it._idx] = [];
                            lessonIssuesMap[it._idx].push(`Trùng PPCT ${n} (${list.length} lần)${getSdbStatusTag(it)}`);
                        }
                    }
                }

                firstPpct = minPpct;
                lastPpct = maxPpct;
            }

            totalIssues += issues.length;
            analyzed.push({
                mon: grp.mon,
                phanMon: grp.phanMon,
                label,
                lop: grp.lop,
                khoi: grp.khoi,
                lessonCount: myCount,
                distinctWeeks,
                maxConsecutiveWeeks,
                firstPpct,
                lastPpct,
                missingPpctCount,
                issues,
                notes
            });
        }

        analyzed.sort((a, b) => {
            if ((b.issues.length > 0) !== (a.issues.length > 0)) return b.issues.length - a.issues.length;
            if (b.issues.length !== a.issues.length) return b.issues.length - a.issues.length;
            return a.lop.localeCompare(b.lop, undefined, { numeric: true }) || a.label.localeCompare(b.label, 'vi');
        });
        skipped.sort((a, b) => a.lop.localeCompare(b.lop, undefined, { numeric: true }) || a.label.localeCompare(b.label, 'vi'));

        return { analyzed, skipped, totalIssues, totalLessons: (lessons || []).length, lessonIssuesMap };
    }

    function isRestLesson(trangThai, ghiChu, tenBai) {
        const tt = String(trangThai || '').replace(/\s+/g, ' ').trim().toLowerCase();
        const gc = String(ghiChu || '').replace(/\s+/g, ' ').trim().toLowerCase();
        const tb = String(tenBai || '').replace(/\s+/g, ' ').trim().toLowerCase();

        if (tt) {
            if (/\bnghỉ\b/i.test(tt) || /\b(báo nghỉ|không dạy|ngừng dạy|tạm nghỉ)\b/i.test(tt)) return true;
            const ttNorm = normalizeHeader(tt);
            if (ttNorm === 'nghi' || /^(nghi (le|day|hoc|phep|om|bu|tet|co phep|khong phep)|bao nghi|khong day)\b/.test(ttNorm)) return true;
        }
        if (gc) {
            if (/^nghỉ$/i.test(gc) || /\b(nghỉ lễ|nghỉ dạy|nghỉ học|nghỉ phép|nghỉ ốm|nghỉ bù|nghỉ tết|báo nghỉ|không dạy)\b/i.test(gc)) return true;
        }
        if (tb) {
            if (/^(nghỉ(\s+(lễ|dạy|học|phép|ốm|bù|tết|có phép|không phép|hè|giữa kỳ))?|báo nghỉ)(\s|:|-|$)/i.test(tb)) return true;
        }
        return false;
    }

    function extractTeachingAssignmentsFromLbgRows(allRows, sheetBreaks = null, schoolWeeks = null, options = null) {
        const includeRestLessons = Boolean(options && options.includeRestLessons);
        let toChuyenMon = '';
        for (let r = 0; r < Math.min(allRows.length, 20); r++) {
            const line = Array.from(new Set((allRows[r] || []).filter(Boolean))).join(' ').replace(/\s+/g, ' ').trim();
            const m = line.match(/Tổ(?:\s+chuyên\s+môn)?\s*:\s*([^|,;]+)/i);
            if (m && m[1].trim().length >= 2) {
                toChuyenMon = m[1].trim();
                break;
            }
        }

        const groupMap = new Map();
        const lessons = [];
        let activeCols = null;
        let currentBannerWeek = '';
        let currentBannerLabel = '';
        let currentDateWeek = '';
        let currentDateStr = '';
        let currentDateMs = NaN;
        let currentThuStr = '';
        let tableBlockIdx = 0;
        let thuWrapWeekIdx = 1;
        let lastThuNum = 0;

        for (let r = 0; r < allRows.length; r++) {
            if (sheetBreaks && sheetBreaks.has(r)) {
                tableBlockIdx++;
                currentDateWeek = '';
                currentDateStr = '';
                currentDateMs = NaN;
                currentThuStr = '';
                lastThuNum = 0;
                const shName = sheetBreaks.get(r) || '';
                const sm = shName.match(/tuần\s*(\d{1,2})|tuan\s*(\d{1,2})|^t(\d{1,2})$/i);
                if (sm) {
                    const wn = sm[1] || sm[2] || sm[3];
                    currentBannerWeek = `T:${wn}`;
                    currentBannerLabel = `Tuần ${wn}`;
                }
            }

            const row = allRows[r] || [];
            const nonEmpty = Array.from(new Set(row.filter(Boolean)));
            if (nonEmpty.length === 0) continue;

            const rowText = nonEmpty.join(' ').trim();

            const hdr = detectLbgHeaderRow(row);
            if (hdr) {
                activeCols = hdr;
                tableBlockIdx++;
                currentDateWeek = '';
                currentDateStr = '';
                currentDateMs = NaN;
                currentThuStr = '';
                lastThuNum = 0;
                continue;
            }

            const weekBanner = rowText.match(/\btuần\s*(?:thứ\s*)?(\d{1,2})\b/i);
            if (weekBanner && !/\b(?:[1-9]|1[0-2])[A-ZĐ][A-Z0-9]*\b/i.test(rowText)) {
                currentBannerWeek = `T:${weekBanner[1]}`;
                currentBannerLabel = `Tuần ${weekBanner[1]}`;
                currentDateWeek = '';
                currentDateStr = '';
                currentDateMs = NaN;
                currentThuStr = '';
                lastThuNum = 0;
                continue;
            }

            if (!activeCols) continue;

            const { colLop, colMon, colPhanMon, colTuan, colNgay, colThu, colTietTkb, colBuoi, colPpct, colTenBai, colTrangThai, colGhiChu } = activeCols;

            let rowWeekKey = '';
            let rowWeekLabel = '';
            if (colTuan >= 0 && row[colTuan]) {
                const wm = String(row[colTuan]).match(/\d{1,2}/);
                if (wm) {
                    currentBannerWeek = `T:${wm[0]}`;
                    currentBannerLabel = `Tuần ${wm[0]}`;
                    rowWeekKey = currentBannerWeek;
                    rowWeekLabel = currentBannerLabel;
                }
            }

            if (colNgay >= 0 && row[colNgay]) {
                const wk = parseWeekKeyFromCell(row[colNgay]);
                if (wk) {
                    currentDateWeek = wk;
                    currentDateStr = formatDateShort(row[colNgay]);
                    currentDateMs = parseDateToUtcMs(row[colNgay]);
                }
            }
            if (colNgay < 0) {
                for (let c = 0; c < Math.min(row.length, 4); c++) {
                    if (c === colLop || c === colMon || c === colPhanMon) continue;
                    const wk = parseWeekKeyFromCell(row[c]);
                    if (wk) {
                        currentDateWeek = wk;
                        currentDateStr = formatDateShort(row[c]);
                        currentDateMs = parseDateToUtcMs(row[c]);
                        break;
                    }
                }
            }

            if (colThu >= 0 && row[colThu]) {
                const rawThu = String(row[colThu]).replace(/\s+/g, ' ').trim();
                if (rawThu) currentThuStr = rawThu;
                const tn = parseDayOfWeekNum(rawThu);
                if (tn > 0) {
                    if (!currentBannerWeek && !currentDateWeek && lastThuNum > 0 && tn < lastThuNum) {
                        thuWrapWeekIdx++;
                    }
                    lastThuNum = tn;
                }
            }

            // Ưu tiên ánh xạ chính xác tên tuần học theo ngày từ API phan_phoi_chuong_trinh_tuan
            if (!isNaN(currentDateMs) && Array.isArray(schoolWeeks) && schoolWeeks.length > 0) {
                const matchedWk = findSchoolWeekByDateMs(currentDateMs, schoolWeeks);
                if (matchedWk) {
                    rowWeekKey = `T:${matchedWk.tuan}`;
                    rowWeekLabel = matchedWk.label;
                }
            }
            if (!rowWeekKey && currentDateWeek) {
                rowWeekKey = currentDateWeek;
                rowWeekLabel = currentBannerLabel || currentDateStr || currentDateWeek.slice(2);
            }
            if (!rowWeekKey && currentBannerWeek) {
                rowWeekKey = currentBannerWeek;
                rowWeekLabel = currentBannerLabel;
            }
            if (!rowWeekKey) {
                rowWeekKey = `B:${tableBlockIdx}:${thuWrapWeekIdx}`;
                rowWeekLabel = `Tuần #${thuWrapWeekIdx}`;
            }

            const rawLopCell = String(row[colLop] || '').trim().toUpperCase();
            let rawMon = String(row[colMon] || '').replace(/\s+/g, ' ').trim();
            let rawPhanMon = colPhanMon >= 0 ? String(row[colPhanMon] || '').replace(/\s+/g, ' ').trim() : '';

            if (!rawLopCell || !rawMon) continue;
            const normMon = normalizeHeader(rawMon);
            if (normMon === 'mon' || normMon === 'mon hoc' || normMon === 'ten mon') continue;

            if (!rawPhanMon) {
                const parenMatch = rawMon.match(/^(.+?)\s*\(([^)]+)\)$/);
                if (parenMatch) {
                    rawMon = parenMatch[1].trim();
                    rawPhanMon = parenMatch[2].trim();
                }
            }

            const lopMatches = rawLopCell.match(/\b(?:[1-9]|1[0-2])[A-ZĐ][A-Z0-9]*\b/gi);
            if (!lopMatches || lopMatches.length === 0) continue;

            const tietTkb = colTietTkb >= 0 ? String(row[colTietTkb] ?? '').trim() : '';
            const ppctRaw = colPpct >= 0 ? String(row[colPpct] ?? '').trim() : '';
            const tenBai = colTenBai >= 0 ? String(row[colTenBai] ?? '').replace(/\s+/g, ' ').trim() : '';
            const trangThai = colTrangThai >= 0 ? String(row[colTrangThai] ?? '').replace(/\s+/g, ' ').trim() : '';
            const ghiChuRaw = colGhiChu >= 0 ? String(row[colGhiChu] ?? '').replace(/\s+/g, ' ').trim() : '';
            // Bỏ qua các tiết có trạng thái nghỉ (Nghỉ, Nghỉ lễ, Nghỉ dạy, Báo nghỉ...)
            if (!includeRestLessons && isRestLesson(trangThai, ghiChuRaw, tenBai)) continue;
            const ghiChu = [trangThai, ghiChuRaw].filter(Boolean).join(' • ');
            const ppctNums = parsePpctNumbers(ppctRaw, tenBai);

            const uniqueRowLops = Array.from(new Set(lopMatches.map(s => s.toUpperCase())));
            for (const lop of uniqueRowLops) {
                const khoiMatch = lop.match(/^(\d{1,2})/);
                const khoi = khoiMatch ? khoiMatch[1] : '';
                const key = `${normalizeHeader(rawMon)}||${normalizeHeader(rawPhanMon)}||${khoi}`;

                if (!groupMap.has(key)) {
                    groupMap.set(key, {
                        mon: rawMon,
                        phanMon: rawPhanMon,
                        khoi,
                        classes: new Set(),
                        weekClassCounts: new Map()
                    });
                }
                const entry = groupMap.get(key);
                entry.classes.add(lop);
                const wcKey = `${rowWeekKey}||${lop}`;
                entry.weekClassCounts.set(wcKey, (entry.weekClassCounts.get(wcKey) || 0) + 1);

                let ngayFull = '';
                let thuNum = parseDayOfWeekNum(currentThuStr);
                if (!isNaN(currentDateMs)) {
                    const ddObj = new Date(currentDateMs);
                    const dd = String(ddObj.getUTCDate()).padStart(2, '0');
                    const mm = String(ddObj.getUTCMonth() + 1).padStart(2, '0');
                    const yy = ddObj.getUTCFullYear();
                    ngayFull = `${dd}/${mm}/${yy}`;
                    if (!thuNum) {
                        const wd = ddObj.getUTCDay();
                        thuNum = wd === 0 ? 8 : wd + 1;
                    }
                }
                let buoiVal = '';
                const buoiRaw = colBuoi >= 0 ? normalizeHeader(row[colBuoi]) : '';
                const tietNorm = normalizeHeader(tietTkb);
                if (buoiRaw.includes('chieu') || buoiRaw === 'c' || buoiRaw === '2' || /^c\s*\d/.test(tietNorm) || tietNorm.includes('chieu')) {
                    buoiVal = '2';
                } else if (buoiRaw.includes('sang') || buoiRaw === 's' || buoiRaw === '1' || /^s\s*\d/.test(tietNorm) || tietNorm.includes('sang')) {
                    buoiVal = '1';
                }
                lessons.push({
                    weekKey: rowWeekKey,
                    weekLabel: rowWeekLabel,
                    thu: currentThuStr,
                    thuNum: thuNum || 0,
                    ngay: currentDateStr,
                    ngayFull,
                    buoi: buoiVal,
                    tietTkb,
                    lop,
                    mon: rawMon,
                    phanMon: rawPhanMon,
                    khoi,
                    ppctRaw: ppctRaw || (ppctNums.length ? ppctNums.join(',') : ''),
                    ppctNums,
                    tenBai,
                    ghiChu
                });
            }
        }

        const vneduRows = [];
        for (const entry of groupMap.values()) {
            const sortedClasses = Array.from(entry.classes).sort((a, b) =>
                a.localeCompare(b, undefined, { numeric: true, sensitivity: 'base' })
            );
            const freq = new Map();
            for (const cnt of entry.weekClassCounts.values()) {
                freq.set(cnt, (freq.get(cnt) || 0) + 1);
            }
            let bestSoTiet = 1;
            let bestFreq = -1;
            for (const [cnt, f] of freq.entries()) {
                if (f > bestFreq || (f === bestFreq && cnt > bestSoTiet)) {
                    bestFreq = f;
                    bestSoTiet = cnt;
                }
            }
            vneduRows.push({
                mon: entry.mon,
                phanMon: entry.phanMon,
                khoi: entry.khoi,
                lopDay: sortedClasses.join(','),
                soTiet: String(bestSoTiet)
            });
        }

        vneduRows.sort((a, b) => {
            const ka = parseInt(a.khoi, 10) || 99;
            const kb = parseInt(b.khoi, 10) || 99;
            if (ka !== kb) return ka - kb;
            const mCmp = a.mon.localeCompare(b.mon, 'vi');
            if (mCmp !== 0) return mCmp;
            return a.phanMon.localeCompare(b.phanMon, 'vi');
        });

        const rawPreview = allRows.slice(0, 40).map(r => (r || []).map(v => String(v ?? '').trim()));
        return { vneduRows, toChuyenMon, totalLbgRows: allRows.length, detectedHeader: !!activeCols, rawPreview, lessons };
    }

    async function parseLbgArrayBuffer(arrayBuffer, schoolWeeks = null, options = null) {
        const u8 = new Uint8Array(arrayBuffer);
        const headText = new TextDecoder().decode(u8.subarray(0, Math.min(600, u8.length))).trim();

        if (/<table[\s>]/i.test(headText) || /<html/i.test(headText) || /<tr[\s>]/i.test(headText)) {
            const fullHtml = new TextDecoder().decode(u8);
            const rows = parseHtmlTableToRows(fullHtml);
            return { ...extractTeachingAssignmentsFromLbgRows(rows, null, schoolWeeks, options), format: 'HTML' };
        }

        let sheets = [];
        let fmt = 'XLS';
        if (u8.length >= 4 && u8[0] === 0x50 && u8[1] === 0x4B && u8[2] === 0x03 && u8[3] === 0x04) {
            fmt = 'XLSX';
            const entries = await unzipAllSheetEntries(u8);
            if (!entries) throw new Error('Không giải nén được file .xlsx LBG');
            const sst = entries['xl/sharedStrings.xml'] ? parseXlsxXmlStrings(entries['xl/sharedStrings.xml']) : [];
            const sheetNames = entries['xl/workbook.xml'] ? parseXlsxSheetNames(entries['xl/workbook.xml']) : [];
            const sheetPaths = Object.keys(entries)
                .filter(k => /^xl\/worksheets\/sheet\d+\.xml$/i.test(k))
                .sort((a, b) => parseInt(a.match(/\d+/)[0], 10) - parseInt(b.match(/\d+/)[0], 10));
            sheets = sheetPaths.map((p, idx) => ({
                name: sheetNames[idx] || `Sheet${idx + 1}`,
                rows: parseXlsxSheetXml(entries[p], sst)
            }));
        } else {
            const wbStream = extractWorkbookStreamFromOLE2(u8);
            if (!wbStream) throw new Error('Dữ liệu Lịch báo giảng không phải HTML hoặc Excel.');
            sheets = parseBIFF8AllSheets(wbStream);
        }

        const allRows = [];
        const sheetBreaks = new Map();
        for (const s of sheets) {
            sheetBreaks.set(allRows.length, s.name || '');
            (s.rows || []).forEach(r => allRows.push(r));
        }
        return { ...extractTeachingAssignmentsFromLbgRows(allRows, sheetBreaks, schoolWeeks, options), format: fmt };
    }


    // ==================== SỔ ĐẦU BÀI (exportSoDauBaiFile) PARSER ====================
    function detectSdbHeaderRow(row) {
        let fTuan = -1, fThu = -1, fNgay = -1, fTietTkb = -1, fMon = -1, fPhanMon = -1;
        let fPpct = -1, fTenBai = -1, fXepLoai = -1, fGiaoVien = -1;
        const genericTietCols = [];

        for (let c = 0; c < row.length; c++) {
            const h = normalizeHeader(row[c]);
            if (!h) continue;
            const hc = h.replace(/\s*\/\s*/g, '/');

            if (fTuan < 0 && (hc === 'tuan' || hc === 'tuan hoc' || hc === 'tuan thu')) fTuan = c;
            if (fNgay < 0 && (hc === 'ngay' || hc === 'ngay day' || hc === 'ngay thang' || hc === 'thu/ngay' || hc === 'thu, ngay' || hc === 'thu ngay')) fNgay = c;
            if (fThu < 0 && (hc === 'thu' || hc === 'thu/ngay' || hc === 'thu, ngay' || hc === 'thu ngay')) fThu = c;
            if (fPhanMon < 0 && (hc === 'phan mon' || hc === 'ten phan mon')) {
                fPhanMon = c;
            } else if (fMon < 0 && (hc === 'mon' || hc === 'mon hoc' || hc === 'ten mon' || hc === 'ten mon hoc' || hc === 'mon/phan mon' || hc === 'mon day')) {
                fMon = c;
            }
            if (fPpct < 0 && (hc.includes('ppct') || hc === 'tiet/ppct' || hc === 'tiet ct' || hc === 'tiet thu' || hc === 'stt tiet' || hc === 'tiet bai')) {
                fPpct = c;
            } else if (hc === 'tiet' || hc === 'tiet tkb' || hc === 'tiet hoc' || hc === 'tiet day' || hc === 'buoi/tiet') {
                genericTietCols.push(c);
            }
            if (fTenBai < 0 && (hc.includes('ten bai') || hc.includes('noi dung') || hc === 'bai day' || hc === 'ten dau bai' || hc === 'dau bai')) fTenBai = c;
            if (fXepLoai < 0 && (hc.includes('xep loai') || hc === 'xl' || hc === 'loai' || hc === 'danh gia' || hc === 'diem/xep loai')) fXepLoai = c;
            if (fGiaoVien < 0 && (hc.includes('giao vien') || hc.includes('gv ky') || hc.includes('ky ten') || hc === 'gv' || hc === 'nguoi ky' || hc.includes('gv giang day'))) fGiaoVien = c;
        }

        if (genericTietCols.length > 0) {
            fTietTkb = genericTietCols[0];
            if (fPpct < 0 && genericTietCols.length > 1) fPpct = genericTietCols[1];
        }

        if (fMon >= 0 && (fPpct >= 0 || fXepLoai >= 0 || fGiaoVien >= 0 || fTenBai >= 0)) {
            return {
                colTuan: fTuan, colThu: fThu, colNgay: fNgay, colTietTkb: fTietTkb,
                colMon: fMon, colPhanMon: fPhanMon, colPpct: fPpct,
                colTenBai: fTenBai, colXepLoai: fXepLoai, colGiaoVien: fGiaoVien
            };
        }
        return null;
    }

    function isValidXepLoai(val) {
        const s = String(val ?? '').replace(/\s+/g, ' ').trim();
        if (!s) return false;
        const norm = normalizeHeader(s);
        if (!norm || norm === '-' || norm === '--' || norm === '0' || norm === 'khong' || norm === 'chua xep loai' || norm === 'chua danh gia' || norm === 'xep loai') {
            return false;
        }
        return true;
    }

    function extractSdbLessonsFromRows(allRows, opts = {}) {
        const tenLop = String(opts.tenLop || '').trim().toUpperCase();
        const khoi = String(opts.khoi || (tenLop.match(/^\d+/)?.[0] || '')).trim();
        const teacherNameNorm = normalizeHeader(opts.teacherName || '');
        const schoolWeeks = opts.schoolWeeks || null;
        const sheetBreaks = opts.sheetBreaks || null;

        const lessons = [];
        let activeCols = null;
        let currentBannerWeek = '';
        let currentBannerLabel = '';
        let currentDateWeek = '';
        let currentDateStr = '';
        let currentDateMs = NaN;
        let currentThuStr = '';
        let tableBlockIdx = 0;

        for (let r = 0; r < allRows.length; r++) {
            if (sheetBreaks && sheetBreaks.has(r)) {
                tableBlockIdx++;
                currentDateWeek = '';
                currentDateStr = '';
                currentDateMs = NaN;
                currentThuStr = '';
                const shName = sheetBreaks.get(r) || '';
                const sm = shName.match(/tuần\s*(\d{1,2})|tuan\s*(\d{1,2})|^t(\d{1,2})$/i);
                if (sm) {
                    const wn = sm[1] || sm[2] || sm[3];
                    currentBannerWeek = `T:${wn}`;
                    currentBannerLabel = `Tuần ${wn}`;
                }
            }

            const row = allRows[r] || [];
            const nonEmpty = Array.from(new Set(row.filter(Boolean)));
            if (nonEmpty.length === 0) continue;

            const rowText = nonEmpty.join(' ').trim();

            const hdr = detectSdbHeaderRow(row);
            if (hdr) {
                activeCols = hdr;
                tableBlockIdx++;
                currentDateWeek = '';
                currentDateStr = '';
                currentDateMs = NaN;
                currentThuStr = '';
                continue;
            }

            const weekBanner = rowText.match(/\btuần\s*(?:thứ\s*)?(\d{1,2})\b/i);
            if (weekBanner && nonEmpty.length <= 6) {
                currentBannerWeek = `T:${weekBanner[1]}`;
                currentBannerLabel = `Tuần ${weekBanner[1]}`;
                continue;
            }

            if (!activeCols) continue;

            const { colTuan, colThu, colNgay, colTietTkb, colMon, colPhanMon, colPpct, colTenBai, colXepLoai, colGiaoVien } = activeCols;

            let rowWeekKey = '';
            let rowWeekLabel = '';
            if (colTuan >= 0 && row[colTuan]) {
                const wm = String(row[colTuan]).match(/\d{1,2}/);
                if (wm) {
                    currentBannerWeek = `T:${wm[0]}`;
                    currentBannerLabel = `Tuần ${wm[0]}`;
                    rowWeekKey = currentBannerWeek;
                    rowWeekLabel = currentBannerLabel;
                }
            }

            if (colNgay >= 0 && row[colNgay]) {
                const wk = parseWeekKeyFromCell(row[colNgay]);
                if (wk) {
                    currentDateWeek = wk;
                    currentDateStr = formatDateShort(row[colNgay]);
                    currentDateMs = parseDateToUtcMs(row[colNgay]);
                }
            }
            if (colNgay < 0) {
                for (let c = 0; c < Math.min(row.length, 4); c++) {
                    if (c === colMon || c === colPpct) continue;
                    const wk = parseWeekKeyFromCell(row[c]);
                    if (wk) {
                        currentDateWeek = wk;
                        currentDateStr = formatDateShort(row[c]);
                        currentDateMs = parseDateToUtcMs(row[c]);
                        break;
                    }
                }
            }

            if (colThu >= 0 && row[colThu]) {
                const rawThu = String(row[colThu]).replace(/\s+/g, ' ').trim();
                if (rawThu) currentThuStr = rawThu;
            }

            if (!isNaN(currentDateMs) && Array.isArray(schoolWeeks) && schoolWeeks.length > 0) {
                const matchedWk = findSchoolWeekByDateMs(currentDateMs, schoolWeeks);
                if (matchedWk) {
                    rowWeekKey = `T:${matchedWk.tuan}`;
                    rowWeekLabel = matchedWk.label;
                }
            }
            if (!rowWeekKey && currentBannerWeek) {
                rowWeekKey = currentBannerWeek;
                rowWeekLabel = currentBannerLabel;
            }
            if (!rowWeekKey && currentDateWeek) {
                rowWeekKey = currentDateWeek;
                rowWeekLabel = currentDateStr || currentDateWeek.slice(2);
            }
            if (!rowWeekKey) {
                rowWeekKey = `B:${tableBlockIdx}`;
                rowWeekLabel = `Tuần #${tableBlockIdx}`;
            }

            let rawMon = String(row[colMon] ?? '').replace(/\s+/g, ' ').trim();
            let rawPhanMon = colPhanMon >= 0 ? String(row[colPhanMon] ?? '').replace(/\s+/g, ' ').trim() : '';
            if (!rawMon) continue;
            const normMon = normalizeHeader(rawMon);
            if (normMon === 'mon' || normMon === 'mon hoc' || normMon === 'ten mon') continue;

            if (!rawPhanMon) {
                const pm = rawMon.match(/^(.+?)\s*\(([^)]+)\)$/);
                if (pm) { rawMon = pm[1].trim(); rawPhanMon = pm[2].trim(); }
            }

            const ppctRaw = colPpct >= 0 ? String(row[colPpct] ?? '').trim() : '';
            const tenBai = colTenBai >= 0 ? String(row[colTenBai] ?? '').replace(/\s+/g, ' ').trim() : '';
            const xepLoai = colXepLoai >= 0 ? String(row[colXepLoai] ?? '').replace(/\s+/g, ' ').trim() : '';
            const giaoVien = colGiaoVien >= 0 ? String(row[colGiaoVien] ?? '').replace(/\s+/g, ' ').trim() : '';
            const tietTkb = colTietTkb >= 0 ? String(row[colTietTkb] ?? '').trim() : '';

            // 1. Lọc đúng giáo viên (nếu có tên giáo viên và có cột giáo viên)
            if (teacherNameNorm) {
                if (colGiaoVien >= 0) {
                    const gvNorm = normalizeHeader(giaoVien);
                    if (!gvNorm || (!gvNorm.includes(teacherNameNorm) && !teacherNameNorm.includes(gvNorm))) continue;
                } else {
                    const lineNorm = normalizeHeader(rowText);
                    if (!lineNorm.includes(teacherNameNorm)) continue;
                }
            }

            // 2. Chỉ lấy các tiết có Tiết/PPCT khác 0
            const ppctNums = parsePpctNumbers(ppctRaw, '');
            if (ppctNums.length === 0 || ppctNums.every(n => n <= 0)) continue;

            // 3. Phải được xếp loại
            if (!isValidXepLoai(xepLoai)) continue;

            lessons.push({
                weekKey: rowWeekKey,
                weekLabel: rowWeekLabel,
                thu: currentThuStr,
                ngay: currentDateStr,
                tietTkb,
                lop: tenLop,
                mon: rawMon,
                phanMon: rawPhanMon,
                khoi,
                ppctRaw: ppctRaw || ppctNums.join(','),
                ppctNums,
                xepLoai,
                giaoVien,
                tenBai,
                ghiChu: ''
            });
        }

        return { lessons, totalRawRows: allRows.length, detectedHeader: !!activeCols };
    }

    async function parseSdbArrayBuffer(arrayBuffer, opts = {}) {
        const u8 = new Uint8Array(arrayBuffer);
        const headText = new TextDecoder().decode(u8.subarray(0, Math.min(600, u8.length))).trim();

        if (/<table[\s>]/i.test(headText) || /<html/i.test(headText) || /<tr[\s>]/i.test(headText)) {
            const fullHtml = new TextDecoder().decode(u8);
            const rows = parseHtmlTableToRows(fullHtml);
            return { ...extractSdbLessonsFromRows(rows, opts), format: 'HTML' };
        }

        let sheets = [];
        let fmt = 'XLS';
        if (u8.length >= 4 && u8[0] === 0x50 && u8[1] === 0x4B && u8[2] === 0x03 && u8[3] === 0x04) {
            fmt = 'XLSX';
            const entries = await unzipAllSheetEntries(u8);
            if (!entries) throw new Error('Không giải nén được file .xlsx SĐB');
            const sst = entries['xl/sharedStrings.xml'] ? parseXlsxXmlStrings(entries['xl/sharedStrings.xml']) : [];
            const sheetNames = entries['xl/workbook.xml'] ? parseXlsxSheetNames(entries['xl/workbook.xml']) : [];
            const sheetPaths = Object.keys(entries)
                .filter(k => /^xl\/worksheets\/sheet\d+\.xml$/i.test(k))
                .sort((a, b) => parseInt(a.match(/\d+/)[0], 10) - parseInt(b.match(/\d+/)[0], 10));
            sheets = sheetPaths.map((p, idx) => ({
                name: sheetNames[idx] || `Sheet${idx + 1}`,
                rows: parseXlsxSheetXml(entries[p], sst)
            }));
        } else {
            const wbStream = extractWorkbookStreamFromOLE2(u8);
            if (!wbStream) throw new Error('Dữ liệu SĐB không phải HTML hoặc Excel.');
            sheets = parseBIFF8AllSheets(wbStream);
        }

        const allRows = [];
        const sheetBreaks = new Map();
        for (const s of sheets) {
            sheetBreaks.set(allRows.length, s.name || '');
            (s.rows || []).forEach(r => allRows.push(r));
        }
        return { ...extractSdbLessonsFromRows(allRows, { ...opts, sheetBreaks }), format: fmt };
    }

    
    // ==================== SỔ ĐẦU BÀI SIÊU TỐC (?load=app.sodaubai.serv.so_dau_bai) ====================
    function parseSdbFastHtml(htmlText, opts = {}) {
        const tenLop = String(opts.tenLop || '').trim().toUpperCase();
        const khoi = String(opts.khoi || (tenLop.match(/^\d+/)?.[0] || '')).trim();
        const tuanNum = parseInt(opts.tuanHoc, 10) || 1;
        const teacherNameNorm = normalizeHeader(opts.teacherName || '');
        const lessons = [];

        if (!htmlText || typeof htmlText !== 'string' || htmlText.trim().startsWith('{')) {
            return { lessons };
        }

        const xepLoaiIdMap = { '1': 'Tốt', '2': 'Khá', '3': 'TB', '4': 'Yếu' };

        if (typeof DOMParser !== 'undefined') {
            const doc = new DOMParser().parseFromString(htmlText, 'text/html');
            const dateByThu = {};
            for (let t = 2; t <= 8; t++) {
                const el = doc.querySelector(`.thu${t}`);
                if (el) dateByThu[String(t)] = el.textContent.replace(/\s+/g, ' ').trim();
            }

            const actionTds = doc.querySelectorAll('td[chitiet_id][tiet_ppct]');
            actionTds.forEach(td => {
                if (!td.getAttribute('chitiet_id')) return;
                const tr = td.closest('tr');
                if (!tr) return;
                const cells = Array.from(tr.children).filter(el => el.tagName === 'TD' || el.tagName === 'TH');
                const aIdx = cells.indexOf(td);
                if (aIdx < 0) return;

                const thu = String(td.getAttribute('thu') || '').trim();
                const buoi = String(td.getAttribute('buoi') || '').trim();
                const tietTkb = String(td.getAttribute('tiet') || cells[aIdx + 1]?.textContent || '').trim();
                const rawMonCell = String(cells[aIdx + 2]?.textContent || '').replace(/\s+/g, ' ').trim();
                const ppctAttr = String(td.getAttribute('tiet_ppct') || cells[aIdx + 3]?.textContent || '').trim();
                const noiDungAttr = String(td.getAttribute('noi_dung') || '').replace(/\s+/g, ' ').trim();
                const xepLoaiId = String(td.getAttribute('xep_loai_id') || '').trim();
                const xepLoaiAttr = String(td.getAttribute('xep_loai') || '').trim();
                const diemAttr = String(td.getAttribute('diem') || '').trim();
                const gvKyThay = String(td.getAttribute('gv_ky_thay') || '').replace(/\s+/g, ' ').trim();

                const lastCell = cells.length > aIdx + 4 ? cells[cells.length - 1] : null;
                const lastCellText = lastCell ? lastCell.textContent.replace(/\s+/g, ' ').trim() : '';
                const lastCellTitle = lastCell ? String(lastCell.getAttribute('title') || '').replace(/\s+/g, ' ').trim() : '';
                const lastInnerAttrs = lastCell
                    ? Array.from(lastCell.querySelectorAll('img,span,div,a'))
                        .map(el => [el.getAttribute('title'), el.getAttribute('alt'), el.getAttribute('data-original-title')].filter(Boolean).join(' '))
                        .filter(Boolean).join(' ')
                    : '';
                const prevLastCellText = cells.length > aIdx + 5 ? cells[cells.length - 2].textContent.replace(/\s+/g, ' ').trim() : '';

                // 1. Khớp tên giáo viên ký tên (text ô cuối, thuộc tính title ô cuối, alt/title ảnh chữ ký, hoặc gv_ky_thay)
                const gvAllCandidates = [lastCellText, lastCellTitle, lastInnerAttrs, gvKyThay].filter(Boolean);
                const giaoVien = lastCellText || lastCellTitle || gvKyThay || lastInnerAttrs;
                if (teacherNameNorm) {
                    const matched = gvAllCandidates.some(cand => {
                        const cNorm = normalizeHeader(cand);
                        return cNorm && (cNorm.includes(teacherNameNorm) || teacherNameNorm.includes(cNorm));
                    });
                    if (!matched) return;
                }

                // 2. Chỉ lấy các tiết có Tiết/PPCT khác 0
                const ppctNums = parsePpctNumbers(ppctAttr, '');
                if (ppctNums.length === 0 || ppctNums.every(n => n <= 0)) return;

                // 3. Phải được xếp loại (xep_loai_id khác 0/rỗng, hoặc xep_loai/cột Xếp loại hợp lệ)
                const hasValidXlId = xepLoaiId && xepLoaiId !== '0';
                const hasValidXlAttr = isValidXepLoai(xepLoaiAttr);
                const hasValidXlCell = isValidXepLoai(prevLastCellText);
                if (!hasValidXlId && !hasValidXlAttr && !hasValidXlCell) return;

                let xepLoai = prevLastCellText;
                if (!isValidXepLoai(xepLoai)) {
                    const xlName = xepLoaiAttr || xepLoaiIdMap[xepLoaiId] || '';
                    xepLoai = [diemAttr, xlName].filter(Boolean).join(' - ') || xlName || diemAttr;
                }

                let rawMon = rawMonCell;
                let rawPhanMon = '';
                const pm = rawMon.match(/^(.+?)\s*\(([^)]+)\)$/);
                if (pm) { rawMon = pm[1].trim(); rawPhanMon = pm[2].trim(); }
                if (!rawMon) return;

                const buoiPrefix = buoi === '2' ? 'C' : (buoi === '1' ? 'S' : '');
                lessons.push({
                    chitietId: String(td.getAttribute('chitiet_id') || '').trim(),
                    weekKey: `T:${tuanNum}`,
                    weekLabel: `Tuần ${tuanNum}`,
                    thu: thu ? `Thứ ${thu}` : '',
                    ngay: dateByThu[thu] || '',
                    tietTkb: buoiPrefix ? `${buoiPrefix}${tietTkb}` : tietTkb,
                    lop: tenLop,
                    mon: rawMon,
                    phanMon: rawPhanMon,
                    khoi,
                    ppctRaw: ppctAttr || ppctNums.join(','),
                    ppctNums,
                    xepLoai,
                    giaoVien,
                    tenBai: noiDungAttr,
                    ghiChu: ''
                });
            });
            return { lessons };
        }

        // Regex fallback cho môi trường Node.js test
        const dateByThu = {};
        const thuRe = /class=["']thu(\d)["'][^>]*>([^<]+)</gi;
        let tm;
        while ((tm = thuRe.exec(htmlText)) !== null) dateByThu[tm[1]] = tm[2].trim();

        const trRe = /<tr\b[^>]*>([\s\S]*?)<\/tr>/gi;
        let rm;
        while ((rm = trRe.exec(htmlText)) !== null) {
            const trHtml = rm[1];
            const tdM = trHtml.match(/<td\b([^>]*\bchitiet_id=["'][^"']+["'][^>]*)>/i);
            if (!tdM) continue;
            const attrs = tdM[1];
            const getAttr = (k) => {
                const m = attrs.match(new RegExp(`\\b${k}=["']([^"']*)["']`, 'i'));
                return m ? decodeXml(m[1]).trim() : '';
            };
            const cells = [];
            const cellRe = /<td\b[^>]*>([\s\S]*?)<\/td>/gi;
            let cm;
            while ((cm = cellRe.exec(trHtml)) !== null) {
                cells.push(decodeXml(cm[1].replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim()));
            }
            const aIdx = trHtml.slice(0, tdM.index).match(/<td\b/gi)?.length || 0;
            const thu = getAttr('thu');
            const buoi = getAttr('buoi');
            const tietTkb = getAttr('tiet') || cells[aIdx + 1] || '';
            let rawMon = cells[aIdx + 2] || '';
            let rawPhanMon = '';
            const pm = rawMon.match(/^(.+?)\s*\(([^)]+)\)$/);
            if (pm) { rawMon = pm[1].trim(); rawPhanMon = pm[2].trim(); }
            const ppctAttr = getAttr('tiet_ppct') || cells[aIdx + 3] || '';
            const noiDungAttr = getAttr('noi_dung');
            const xepLoaiId = getAttr('xep_loai_id');
            const xepLoaiAttr = getAttr('xep_loai');
            const diemAttr = getAttr('diem');
            const gvKyThay = getAttr('gv_ky_thay');
            const lastCellText = cells[cells.length - 1] || '';
            const prevLastCellText = cells[cells.length - 2] || '';
            const giaoVien = lastCellText || gvKyThay;

            if (teacherNameNorm) {
                const gvNorm = normalizeHeader(giaoVien);
                if (!gvNorm || (!gvNorm.includes(teacherNameNorm) && !teacherNameNorm.includes(gvNorm))) continue;
            }
            const ppctNums = parsePpctNumbers(ppctAttr, '');
            if (ppctNums.length === 0 || ppctNums.every(n => n <= 0)) continue;
            const hasValidXlId = xepLoaiId && xepLoaiId !== '0';
            if (!hasValidXlId && !isValidXepLoai(xepLoaiAttr) && !isValidXepLoai(prevLastCellText)) continue;
            if (!rawMon) continue;

            const xlName = xepLoaiAttr || xepLoaiIdMap[xepLoaiId] || '';
            const xepLoai = isValidXepLoai(prevLastCellText) ? prevLastCellText : ([diemAttr, xlName].filter(Boolean).join(' - ') || xlName);
            const buoiPrefix = buoi === '2' ? 'C' : (buoi === '1' ? 'S' : '');
            lessons.push({
                chitietId: getAttr('chitiet_id'),
                weekKey: `T:${tuanNum}`, weekLabel: `Tuần ${tuanNum}`,
                thu: thu ? `Thứ ${thu}` : '', ngay: dateByThu[thu] || '',
                tietTkb: buoiPrefix ? `${buoiPrefix}${tietTkb}` : tietTkb,
                lop: tenLop, mon: rawMon, phanMon: rawPhanMon, khoi,
                ppctRaw: ppctAttr || ppctNums.join(','), ppctNums,
                xepLoai, giaoVien, tenBai: noiDungAttr, ghiChu: ''
            });
        }
        return { lessons };
    }


    // ==================== NATIVE .XLSX WORKBOOK WRITER (ZERO WARNINGS) ====================
    function crc32Bytes(u8) {
        let crc = 0xFFFFFFFF;
        for (let i = 0; i < u8.length; i++) {
            crc ^= u8[i];
            for (let j = 0; j < 8; j++) {
                crc = (crc >>> 1) ^ (crc & 1 ? 0xEDB88320 : 0);
            }
        }
        return (crc ^ 0xFFFFFFFF) >>> 0;
    }

    function colIndexToLetters(idx) {
        let s = '';
        let n = idx + 1;
        while (n > 0) {
            const rem = (n - 1) % 26;
            s = String.fromCharCode(65 + rem) + s;
            n = Math.floor((n - 1) / 26);
        }
        return s;
    }

    function escXmlText(s) {
        return String(s ?? '')
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;');
    }

    async function deflateRawBytes(u8) {
        if (typeof CompressionStream !== 'undefined') {
            try {
                const cs = new CompressionStream('deflate-raw');
                const w = cs.writable.getWriter();
                w.write(u8);
                w.close();
                const chunks = [];
                const r = cs.readable.getReader();
                while (true) {
                    const { value, done } = await r.read();
                    if (done) break;
                    chunks.push(value);
                }
                const total = chunks.reduce((s, c) => s + c.length, 0);
                const out = new Uint8Array(total);
                let pos = 0;
                for (const c of chunks) { out.set(c, pos); pos += c.length; }
                return { bytes: out, method: 8 };
            } catch (_) {}
        }
        return { bytes: u8, method: 0 };
    }

    async function createZipBytes(filesMap) {
        const enc = new TextEncoder();
        const localParts = [];
        const centralParts = [];
        let offset = 0;

        for (const [name, content] of Object.entries(filesMap)) {
            const nameBytes = enc.encode(name);
            const rawBytes = typeof content === 'string' ? enc.encode(content) : content;
            const crc = crc32Bytes(rawBytes);
            const { bytes: compBytes, method } = await deflateRawBytes(rawBytes);

            const lfh = new Uint8Array(30 + nameBytes.length);
            const lv = new DataView(lfh.buffer);
            lv.setUint32(0, 0x04034B50, true);
            lv.setUint16(4, 20, true);
            lv.setUint16(6, 0x0800, true); // UTF-8
            lv.setUint16(8, method, true);
            lv.setUint16(10, 0, true);
            lv.setUint16(12, 0, true);
            lv.setUint32(14, crc, true);
            lv.setUint32(18, compBytes.length, true);
            lv.setUint32(22, rawBytes.length, true);
            lv.setUint16(26, nameBytes.length, true);
            lv.setUint16(28, 0, true);
            lfh.set(nameBytes, 30);

            localParts.push(lfh, compBytes);

            const cdh = new Uint8Array(46 + nameBytes.length);
            const cv = new DataView(cdh.buffer);
            cv.setUint32(0, 0x02014B50, true);
            cv.setUint16(4, 20, true);
            cv.setUint16(6, 20, true);
            cv.setUint16(8, 0x0800, true);
            cv.setUint16(10, method, true);
            cv.setUint16(12, 0, true);
            cv.setUint16(14, 0, true);
            cv.setUint32(16, crc, true);
            cv.setUint32(20, compBytes.length, true);
            cv.setUint32(24, rawBytes.length, true);
            cv.setUint16(28, nameBytes.length, true);
            cv.setUint16(30, 0, true);
            cv.setUint16(32, 0, true);
            cv.setUint16(34, 0, true);
            cv.setUint16(36, 0, true);
            cv.setUint32(38, 0, true);
            cv.setUint32(42, offset, true);
            cdh.set(nameBytes, 46);
            centralParts.push(cdh);

            offset += lfh.length + compBytes.length;
        }

        const cdSize = centralParts.reduce((s, c) => s + c.length, 0);
        const eocd = new Uint8Array(22);
        const ev = new DataView(eocd.buffer);
        ev.setUint32(0, 0x06054B50, true);
        ev.setUint16(4, 0, true);
        ev.setUint16(6, 0, true);
        ev.setUint16(8, centralParts.length, true);
        ev.setUint16(10, centralParts.length, true);
        ev.setUint32(12, cdSize, true);
        ev.setUint32(16, offset, true);
        ev.setUint16(20, 0, true);

        const total = offset + cdSize + eocd.length;
        const out = new Uint8Array(total);
        let pos = 0;
        for (const p of localParts) { out.set(p, pos); pos += p.length; }
        for (const p of centralParts) { out.set(p, pos); pos += p.length; }
        out.set(eocd, pos);
        return out;
    }

    async function buildOvertimeXlsxBytes(rep) {
        if (!rep) return null;
        // Style IDs (cellXfs):
        // 0: default
        // 1: hdrBeige (bold, black, fill E8E4D8, center/middle, wrap, thin border)
        // 2: hdrBeigeRed (bold, red DC2626, fill E8E4D8, center/middle, wrap, thin border)
        // 3: hdrBlue (bold, black, fill CFE2F3, center/middle, wrap, thin border)
        // 4: dataCenter (normal, black, fill white, center/middle, wrap, thin border)
        // 5: dataBoldSlate (bold, black, fill F8FAFC, center/middle, thin border)
        // 6: dataBoldRedPink (bold, red DC2626, fill FEF2F2, center/middle, thin border)
        // 7: cnCell (bold, dark red B91C1C, fill E8E4D8, center/middle, thin border)
        // 8: knCell (bold, dark red B91C1C, fill white, center/middle, thin border)
        // 9: totalBeige (bold, black, fill E8E4D8, center/middle, thin border)
        // 10: monthlyActualGray (bold, black, fill E2E8F0, center/middle, thin border)
        // 11: monthlyActualLabel (bold, black, fill E2E8F0, left/middle, thin border)
        // 12: monthlyOtLabel (bold, red DC2626, fill white, left/middle, thin border)
        // 13: monthlyOtVal (bold, red DC2626, fill white, center/middle, thin border)

        const stylesXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <fonts count="4">
    <font><sz val="12"/><name val="Times New Roman"/></font>
    <font><b/><sz val="12"/><color rgb="FF000000"/><name val="Times New Roman"/></font>
    <font><b/><sz val="12"/><color rgb="FFDC2626"/><name val="Times New Roman"/></font>
    <font><b/><sz val="12"/><color rgb="FFB91C1C"/><name val="Times New Roman"/></font>
  </fonts>
  <fills count="7">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFE8E4D8"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFCFE2F3"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFF8FAFC"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFEF2F2"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFE2E8F0"/></patternFill></fill>
  </fills>
  <borders count="2">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border>
      <left style="thin"><color rgb="FF000000"/></left>
      <right style="thin"><color rgb="FF000000"/></right>
      <top style="thin"><color rgb="FF000000"/></top>
      <bottom style="thin"><color rgb="FF000000"/></bottom>
      <diagonal/>
    </border>
  </borders>
  <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
  <cellXfs count="14">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="2" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="1" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="1" fillId="4" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="2" fillId="5" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="3" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="3" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="1" fillId="6" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="1" fillId="6" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>
    <xf numFmtId="0" fontId="2" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>
    <xf numFmtId="0" fontId="2" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
  </cellXfs>
</styleSheet>`;

        const W = rep.weekNums.length;
        const cWeekStart = 3; // col D
        const cTotActual = 3 + W;
        const cTotQuota = 4 + W;
        const cTotPay = 5 + W;
        const cGap = 6 + W;
        const cRLabel = 7 + W;
        const cRMStart = 8 + W;
        const M = rep.monthlySummary.length;
        const cRTot = cRMStart + M;
        const cRName = cRTot + 1;

        const grid = new Map(); // "r,c" (0-based) -> { v, s, num }
        const merges = [];
        const setCell = (r, c, v, s, num = false) => {
            grid.set(`${r},${c}`, { v, s, num });
        };
        const fillMerge = (r1, c1, r2, c2, v, s, num = false) => {
            for (let r = r1; r <= r2; r++) {
                for (let c = c1; c <= c2; c++) {
                    setCell(r, c, (r === r1 && c === c1) ? v : '', s, (r === r1 && c === c1) && num);
                }
            }
            if (r1 !== r2 || c1 !== c2) {
                merges.push(`${colIndexToLetters(c1)}${r1 + 1}:${colIndexToLetters(c2)}${r2 + 1}`);
            }
        };

        // Headers (rows 0..2)
        fillMerge(0, 0, 2, 0, 'HỌ VÀ TÊN GIÁO VIÊN', 1);
        fillMerge(0, 1, 2, 1, 'MÔN DẠY', 1);
        fillMerge(0, 2, 2, 2, 'LỚP', 1);
        fillMerge(0, cWeekStart, 0, cWeekStart + W - 1, 'SỐ TIẾT THỰC DẠY THEO TUẦN', 1);
        fillMerge(0, cTotActual, 2, cTotActual, 'TỔNG SỐ\nTIẾT THỰC\nDẠY', 1);
        fillMerge(0, cTotQuota, 2, cTotQuota, 'TỔNG SỐ\nTIẾT ĐỊNH\nMỨC', 1);
        fillMerge(0, cTotPay, 2, cTotPay, 'SỐ TIẾT\nĐỀ NGHỊ\nTHANH TOÁN', 2);

        let wc = cWeekStart;
        rep.monthGroups.forEach((mg, idx) => {
            const label = (idx === 0 && mg.weeks.length === 1) ? `T${mg.month}` : `Tháng ${mg.month}`;
            fillMerge(1, wc, 1, wc + mg.weeks.length - 1, label, 1);
            wc += mg.weeks.length;
        });
        rep.weekNums.forEach((wn, i) => setCell(2, cWeekStart + i, wn, 1, true));

        // Right header (rows 0..2)
        fillMerge(0, cRLabel, 0, cRName, 'TỔNG HỢP THEO THÁNG', 3);
        setCell(1, cRLabel, 'Tháng', 3);
        rep.monthlySummary.forEach((m, i) => setCell(1, cRMStart + i, `T${m.month}`, 3));
        setCell(1, cRTot, 'Tổng', 3);
        fillMerge(1, cRName, 2, cRName, 'Họ và\ntên', 3);
        setCell(2, cRLabel, 'Số tiết dạy định mức', 3);
        rep.monthlySummary.forEach((m, i) => setCell(2, cRMStart + i, m.quota, 3, true));
        setCell(2, cRTot, rep.totalQuota, 3, true);

        // Body rows (starting at row 3)
        const rStart = 3;
        const totalTeacherRows = rep.rows.length + 2;
        fillMerge(rStart, 0, rStart + totalTeacherRows - 1, 0, rep.teacherName, 4);
        fillMerge(rStart, cTotActual, rStart + totalTeacherRows - 1, cTotActual, rep.totalTeachingAndExtra, 5, true);
        fillMerge(rStart, cTotQuota, rStart + totalTeacherRows - 1, cTotQuota, rep.totalQuota, 5, true);
        fillMerge(rStart, cTotPay, rStart + totalTeacherRows - 1, cTotPay, rep.totalOvertime, 6, true);

        let i = 0;
        while (i < rep.rows.length) {
            let sp = 1;
            while (i + sp < rep.rows.length && rep.rows[i + sp].mon === rep.rows[i].mon) sp++;
            fillMerge(rStart + i, 1, rStart + i + sp - 1, 1, rep.rows[i].mon, 4);
            i += sp;
        }

        rep.rows.forEach((rowObj, idx) => {
            const rr = rStart + idx;
            setCell(rr, 2, rowObj.lop, 4);
            rep.weekNums.forEach((wn, wi) => {
                const cnt = rowObj.weekCounts.get(wn) || 0;
                if (cnt > 0) setCell(rr, cWeekStart + wi, cnt, 4, true);
                else setCell(rr, cWeekStart + wi, '', 4);
            });
        });

        // Chủ nhiệm & Kiêm nhiệm rows
        const rCn = rStart + rep.rows.length;
        const rKn = rCn + 1;
        setCell(rCn, 1, 'Chủ nhiệm', 7);
        setCell(rCn, 2, rep.homeroomLop || '—', 7);
        rep.weekNums.forEach((_, wi) => setCell(rCn, cWeekStart + wi, rep.cnPerWeek, 7, true));

        fillMerge(rKn, 1, rKn, 2, 'Kiêm nhiệm', 8);
        rep.weekNums.forEach((_, wi) => setCell(rKn, cWeekStart + wi, rep.knPerWeek, 8, true));

        // Bottom 2 rows: Left = TỔNG (merged 2 rows), Right = Số tiết thực dạy + Số tiết thừa
        const rBot1 = rKn + 1;
        const rBot2 = rBot1 + 1;
        fillMerge(rBot1, 0, rBot2, 2, 'TỔNG', 9);
        rep.weekNums.forEach((wn, wi) => fillMerge(rBot1, cWeekStart + wi, rBot2, cWeekStart + wi, rep.weekTotals.get(wn) || 0, 9, true));
        fillMerge(rBot1, cTotActual, rBot2, cTotActual, '', 9);
        fillMerge(rBot1, cTotQuota, rBot2, cTotQuota, '', 9);
        fillMerge(rBot1, cTotPay, rBot2, cTotPay, '', 9);

        setCell(rBot1, cRLabel, 'Số tiết thực dạy', 11);
        rep.monthlySummary.forEach((m, mi) => setCell(rBot1, cRMStart + mi, m.actual, 10, true));
        setCell(rBot1, cRTot, rep.totalTeachingAndExtra, 10, true);
        fillMerge(rBot1, cRName, rBot2, cRName, rep.teacherName, 4);

        setCell(rBot2, cRLabel, 'Số tiết thừa', 12);
        rep.monthlySummary.forEach((m, mi) => setCell(rBot2, cRMStart + mi, m.overtime, 13, true));
        setCell(rBot2, cRTot, rep.totalOvertime, 13, true);

        // Tính độ rộng từng cột tự động (auto-fit) theo nội dung dài nhất ở cỡ chữ 12pt
        const maxMonLen = rep.rows.reduce((m, r) => Math.max(m, String(r.mon || '').length), 12);
        const maxLopLen = rep.rows.reduce((m, r) => Math.max(m, String(r.lop || '').length), String(rep.homeroomLop || '').length, 4);
        const nameW = Math.max(20, Math.ceil(String(rep.teacherName || '').length * 1.3) + 4);
        const monW = Math.min(48, Math.max(18, Math.ceil(maxMonLen * 1.18) + 3));
        const lopW = Math.max(7.5, maxLopLen + 3.5);
        const maxWeekValLen = Math.max(2, ...rep.weekNums.map(wn => String(rep.weekTotals.get(wn) || 0).length));
        const weekW = Math.max(5.2, maxWeekValLen * 1.4 + 2.5);
        const totValLen = Math.max(
            String(rep.totalTeachingAndExtra || 0).length,
            String(rep.totalQuota || 0).length,
            String(rep.totalOvertime || 0).length
        );
        const totColW = Math.max(15, totValLen * 1.4 + 4);
        const mValMaxLen = Math.max(
            3,
            String(rep.totalTeachingAndExtra || 0).length,
            ...rep.monthlySummary.map(m => Math.max(String(m.quota).length, String(m.actual).length, String(m.overtime).length))
        );
        const mColW = Math.max(7.2, mValMaxLen * 1.35 + 3);

        const colsXmlParts = [
            `<col min="1" max="1" width="${nameW}" bestFit="1" customWidth="1"/>`,
            `<col min="2" max="2" width="${monW}" bestFit="1" customWidth="1"/>`,
            `<col min="3" max="3" width="${lopW}" bestFit="1" customWidth="1"/>`,
            `<col min="${cWeekStart + 1}" max="${cWeekStart + W}" width="${weekW}" bestFit="1" customWidth="1"/>`,
            `<col min="${cTotActual + 1}" max="${cTotPay + 1}" width="${totColW}" bestFit="1" customWidth="1"/>`,
            `<col min="${cGap + 1}" max="${cGap + 1}" width="3.5" customWidth="1"/>`,
            `<col min="${cRLabel + 1}" max="${cRLabel + 1}" width="25" bestFit="1" customWidth="1"/>`,
            `<col min="${cRMStart + 1}" max="${cRTot + 1}" width="${mColW}" bestFit="1" customWidth="1"/>`,
            `<col min="${cRName + 1}" max="${cRName + 1}" width="${nameW}" bestFit="1" customWidth="1"/>`
        ];

        // Build <sheetData> (không khóa customHeight để Excel tự động auto-fit chiều cao từng hàng)
        const totalRows = rBot2 + 1;
        const rowsXml = [];
        for (let r = 0; r < totalRows; r++) {
            const cellsXml = [];
            for (let c = 0; c <= cRName; c++) {
                const cell = grid.get(`${r},${c}`);
                if (!cell) continue;
                const ref = `${colIndexToLetters(c)}${r + 1}`;
                if (cell.num && cell.v !== '' && !isNaN(Number(cell.v))) {
                    cellsXml.push(`<c r="${ref}" s="${cell.s}"><v>${Number(cell.v)}</v></c>`);
                } else if (cell.v !== '') {
                    cellsXml.push(`<c r="${ref}" t="inlineStr" s="${cell.s}"><is><t xml:space="preserve">${escXmlText(cell.v)}</t></is></c>`);
                } else {
                    cellsXml.push(`<c r="${ref}" s="${cell.s}"/>`);
                }
            }
            rowsXml.push(`<row r="${r + 1}">${cellsXml.join('')}</row>`);
        }

        const mergeXml = merges.length
            ? `<mergeCells count="${merges.length}">${merges.map(m => `<mergeCell ref="${m}"/>`).join('')}</mergeCells>`
            : '';

        const sheetXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetViews><sheetView workbookViewId="0" showGridLines="1"/></sheetViews>
  <cols>${colsXmlParts.join('')}</cols>
  <sheetData>${rowsXml.join('')}</sheetData>
  ${mergeXml}
  <pageSetup orientation="landscape" paperSize="9"/>
</worksheet>`;

        const contentTypesXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
</Types>`;

        const relsXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>`;

        const wbXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets><sheet name="ThongKeThuaGio" sheetId="1" r:id="rId1"/></sheets>
</workbook>`;

        const wbRelsXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>`;

        return createZipBytes({
            '[Content_Types].xml': contentTypesXml,
            '_rels/.rels': relsXml,
            'xl/workbook.xml': wbXml,
            'xl/_rels/workbook.xml.rels': wbRelsXml,
            'xl/styles.xml': stylesXml,
            'xl/worksheets/sheet1.xml': sheetXml
        });
    }

    async function buildSchoolOvertimeXlsxBytes(schoolRep) {
        if (!schoolRep || !Array.isArray(schoolRep.teachers) || schoolRep.teachers.length === 0) return null;

        // Style IDs (cellXfs):
        // 0: default
        // 1: hdrBeige (bold, black, fill E8E4D8, center/middle, wrap, thin border)
        // 2: hdrBeigeRed (bold, red DC2626, fill E8E4D8, center/middle, wrap, thin border)
        // 3: hdrBlue (bold, black, fill CFE2F3, center/middle, wrap, thin border)
        // 4: dataCenter (normal, black, fill white, center/middle, wrap, thin border)
        // 5: dataBoldSlate (bold, black, fill F8FAFC, center/middle, thin border)
        // 6: dataBoldRedPink (bold, red DC2626, fill FEF2F2, center/middle, thin border)
        // 7: cnCell (bold, dark red B91C1C, fill E8E4D8, center/middle, thin border)
        // 8: knCell (bold, dark red B91C1C, fill white, center/middle, thin border)
        // 9: totalBeige (bold, black, fill E8E4D8, center/middle, thin border)
        // 10: monthlyActualGray (bold, black, fill E2E8F0, center/middle, thin border)
        // 11: monthlyActualLabel (bold, black, fill E2E8F0, left/middle, thin border)
        // 12: monthlyOtLabel (bold, red DC2626, fill white, left/middle, thin border)
        // 13: monthlyOtVal (bold, red DC2626, fill white, center/middle, thin border)
        // 14: dataLeft (normal, black, fill white, left/middle, wrap, thin border)
        // 15: dataLeftBold (bold, black, fill white, left/middle, wrap, thin border)
        // 16: moneyRight (normal, black, fill white, right/middle, thin border, #,##0)
        // 17: moneyRightBold (bold, dark green 047857, fill ECFDF5, right/middle, thin border, #,##0)
        // 18: titleBanner (bold 14pt, black, no border, left/middle)
        // 19: subBanner (italic 11pt, dark slate, no border, left/middle)
        // 20: totalMoneyBeige (bold, red DC2626, fill E8E4D8, right/middle, thin border, #,##0)
        // 21: numDec2 (normal, black, fill white, center/middle, thin border, 0.00)
        // 22: dataBoldGreen (bold, green 047857, fill ECFDF5, center/middle, thin border)

        const stylesXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <numFmts count="2">
    <numFmt numFmtId="164" formatCode="#,##0"/>
    <numFmt numFmtId="165" formatCode="0.00"/>
  </numFmts>
  <fonts count="7">
    <font><sz val="11"/><name val="Times New Roman"/></font>
    <font><b/><sz val="11"/><color rgb="FF000000"/><name val="Times New Roman"/></font>
    <font><b/><sz val="11"/><color rgb="FFDC2626"/><name val="Times New Roman"/></font>
    <font><b/><sz val="11"/><color rgb="FFB91C1C"/><name val="Times New Roman"/></font>
    <font><b/><sz val="11"/><color rgb="FF047857"/><name val="Times New Roman"/></font>
    <font><b/><sz val="14"/><color rgb="FF0F172A"/><name val="Times New Roman"/></font>
    <font><i/><sz val="11"/><color rgb="FF334155"/><name val="Times New Roman"/></font>
  </fonts>
  <fills count="8">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFE8E4D8"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFCFE2F3"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFF8FAFC"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFEF2F2"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFE2E8F0"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFECFDF5"/></patternFill></fill>
  </fills>
  <borders count="2">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border>
      <left style="thin"><color rgb="FF000000"/></left>
      <right style="thin"><color rgb="FF000000"/></right>
      <top style="thin"><color rgb="FF000000"/></top>
      <bottom style="thin"><color rgb="FF000000"/></bottom>
      <diagonal/>
    </border>
  </borders>
  <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
  <cellXfs count="23">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="2" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="1" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="1" fillId="4" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="2" fillId="5" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="3" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="3" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="1" fillId="6" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="1" fillId="6" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>
    <xf numFmtId="0" fontId="2" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>
    <xf numFmtId="0" fontId="2" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="1" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
    <xf numFmtId="164" fontId="4" fillId="7" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
    <xf numFmtId="0" fontId="5" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>
    <xf numFmtId="0" fontId="6" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>
    <xf numFmtId="164" fontId="2" fillId="2" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
    <xf numFmtId="165" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="4" fillId="7" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
  </cellXfs>
</styleSheet>`;

        const weekNums = schoolRep.weekNums || [1];
        const monthGroups = schoolRep.monthGroups || [];
        const monthlyHeader = schoolRep.monthlyHeader || [];
        const W = weekNums.length;
        const cWeekStart = 3;
        const cTotActual = 3 + W;
        const cTotQuota = 4 + W;
        const cTotPay = 5 + W;
        const cGap = 6 + W;
        const cRLabel = 7 + W;
        const cRMStart = 8 + W;
        const M = monthlyHeader.length;
        const cRTot = cRMStart + M;
        const cRName = cRTot + 1;
        const maxCol = Math.max(cRName, 19); // Bottom summary table has 20 cols (0..19)

        const grid = new Map();
        const merges = [];
        const setCell = (r, c, v, s, num = false) => {
            grid.set(`${r},${c}`, { v, s, num });
        };
        const fillMerge = (r1, c1, r2, c2, v, s, num = false) => {
            for (let r = r1; r <= r2; r++) {
                for (let c = c1; c <= c2; c++) {
                    setCell(r, c, (r === r1 && c === c1) ? v : '', s, (r === r1 && c === c1) && num);
                }
            }
            if (r1 !== r2 || c1 !== c2) {
                merges.push(`${colIndexToLetters(c1)}${r1 + 1}:${colIndexToLetters(c2)}${r2 + 1}`);
            }
        };

        // Title rows
        setCell(0, 0, 'BẢNG THỐNG KÊ TIẾT THỪA GIỜ TOÀN TRƯỜNG THEO TUẦN & THÁNG', 18);
        setCell(1, 0, schoolRep.subtitle || '', 19);

        // Header rows (rows 2..4)
        const rHdr = 2;
        fillMerge(rHdr, 0, rHdr + 2, 0, 'HỌ VÀ TÊN GIÁO VIÊN', 1);
        fillMerge(rHdr, 1, rHdr + 2, 1, 'MÔN DẠY', 1);
        fillMerge(rHdr, 2, rHdr + 2, 2, 'LỚP', 1);
        fillMerge(rHdr, cWeekStart, rHdr, cWeekStart + W - 1, 'SỐ TIẾT THỰC DẠY THEO TUẦN', 1);
        fillMerge(rHdr, cTotActual, rHdr + 2, cTotActual, 'TỔNG SỐ\nTIẾT THỰC\nDẠY', 1);
        fillMerge(rHdr, cTotQuota, rHdr + 2, cTotQuota, 'TỔNG SỐ\nTIẾT ĐỊNH\nMỨC', 1);
        fillMerge(rHdr, cTotPay, rHdr + 2, cTotPay, 'SỐ TIẾT\nĐỀ NGHỊ\nTHANH TOÁN', 2);

        let wc = cWeekStart;
        monthGroups.forEach((mg, idx) => {
            const label = (idx === 0 && mg.weeks.length === 1) ? `T${mg.month}` : `Tháng ${mg.month}`;
            fillMerge(rHdr + 1, wc, rHdr + 1, wc + mg.weeks.length - 1, label, 1);
            wc += mg.weeks.length;
        });
        weekNums.forEach((wn, i) => setCell(rHdr + 2, cWeekStart + i, wn, 1, true));

        // Right header
        fillMerge(rHdr, cRLabel, rHdr, cRName, 'TỔNG HỢP THEO THÁNG', 3);
        setCell(rHdr + 1, cRLabel, 'Tháng', 3);
        monthlyHeader.forEach((m, i) => setCell(rHdr + 1, cRMStart + i, `T${m.month}`, 3));
        setCell(rHdr + 1, cRTot, 'Tổng', 3);
        fillMerge(rHdr + 1, cRName, rHdr + 2, cRName, 'Họ và\ntên', 3);
        setCell(rHdr + 2, cRLabel, 'Định mức chuẩn (theo tuần)', 3);
        monthlyHeader.forEach((m, i) => setCell(rHdr + 2, cRMStart + i, `${m.weekCount}t`, 3));
        setCell(rHdr + 2, cRTot, `${W}t`, 3);

        let curRow = rHdr + 3;

        // Per-teacher blocks separated by 1 blank row
        schoolRep.teachers.forEach((rep, tIdx) => {
            if (tIdx > 0) {
                curRow += 1; // 1 blank row between each teacher
            }
            const tRows = (rep.rows && rep.rows.length > 0) ? rep.rows : [{ mon: '—', lop: '—', weekCounts: new Map() }];
            const totalTeacherRows = tRows.length + 2; // subjects + CN + KN

            fillMerge(curRow, 0, curRow + totalTeacherRows - 1, 0, rep.teacherName, 15);
            fillMerge(curRow, cTotActual, curRow + totalTeacherRows - 1, cTotActual, rep.totalTeachingAndExtra, 5, true);
            fillMerge(curRow, cTotQuota, curRow + totalTeacherRows - 1, cTotQuota, rep.totalQuota, 5, true);
            fillMerge(curRow, cTotPay, curRow + totalTeacherRows - 1, cTotPay, rep.totalOvertime, rep.totalOvertime > 0 ? 22 : (rep.totalOvertime < 0 ? 6 : 5), true);

            let i = 0;
            while (i < tRows.length) {
                let sp = 1;
                while (i + sp < tRows.length && tRows[i + sp].mon === tRows[i].mon) sp++;
                fillMerge(curRow + i, 1, curRow + i + sp - 1, 1, tRows[i].mon, 14);
                i += sp;
            }

            tRows.forEach((rowObj, idx) => {
                const rr = curRow + idx;
                setCell(rr, 2, rowObj.lop, 4);
                weekNums.forEach((wn, wi) => {
                    const cnt = (rowObj.weekCounts instanceof Map) ? (rowObj.weekCounts.get(wn) || 0) : 0;
                    if (cnt > 0) setCell(rr, cWeekStart + wi, cnt, 4, true);
                    else setCell(rr, cWeekStart + wi, '', 4);
                });
            });

            const rCn = curRow + tRows.length;
            const rKn = rCn + 1;
            setCell(rCn, 1, 'Chủ nhiệm', 7);
            setCell(rCn, 2, rep.homeroomLop || '—', 7);
            weekNums.forEach((_, wi) => setCell(rCn, cWeekStart + wi, rep.cnPerWeek, 7, true));

            fillMerge(rKn, 1, rKn, 2, 'Kiêm nhiệm', 8);
            weekNums.forEach((_, wi) => setCell(rKn, cWeekStart + wi, rep.knPerWeek, 8, true));

            const rBot1 = rKn + 1;
            const rBot2 = rBot1 + 1;
            fillMerge(rBot1, 0, rBot2, 2, 'TỔNG', 9);
            weekNums.forEach((wn, wi) => {
                const wVal = (rep.weekTotals instanceof Map) ? (rep.weekTotals.get(wn) || 0) : 0;
                fillMerge(rBot1, cWeekStart + wi, rBot2, cWeekStart + wi, wVal, 9, true);
            });
            fillMerge(rBot1, cTotActual, rBot2, cTotActual, '', 9);
            fillMerge(rBot1, cTotQuota, rBot2, cTotQuota, '', 9);
            fillMerge(rBot1, cTotPay, rBot2, cTotPay, '', 9);

            setCell(rBot1, cRLabel, `Thực dạy (ĐM ${rep.dinhMucTuan}/t)`, 11);
            (rep.monthlySummary || []).forEach((m, mi) => setCell(rBot1, cRMStart + mi, m.actual, 10, true));
            setCell(rBot1, cRTot, rep.totalTeachingAndExtra, 10, true);
            fillMerge(rBot1, cRName, rBot2, cRName, rep.teacherName, 15);

            setCell(rBot2, cRLabel, 'Số tiết thừa/thiếu', 12);
            (rep.monthlySummary || []).forEach((m, mi) => setCell(rBot2, cRMStart + mi, m.overtime, 13, true));
            setCell(rBot2, cRTot, rep.totalOvertime, 13, true);

            curRow = rBot2 + 1;
        });

        // Bottom Summary Table (2 blank rows after detail matrix)
        curRow += 2;
        setCell(curRow, 0, 'BẢNG TỔNG HỢP TIẾT KIÊM NHIỆM, THỰC DẠY, THỪA GIỜ & TIỀN THỪA GIỜ TOÀN TRƯỜNG (TT 21/2025/TT-BGDĐT)', 18);
        curRow += 1;
        setCell(curRow, 0, schoolRep.salaryMeta || '', 19);
        curRow += 1;

        const sumHeaders = [
            'STT', 'Họ và tên giáo viên', 'Chức vụ / Ghi chú', 'ĐM/tuần',
            'Tiết CN', 'Tiết KN', 'Tổng CN+KN', 'Thực dạy SĐB',
            'Tổng thực dạy', 'Tổng định mức', 'Thừa/Thiếu', 'Tiết thanh toán',
            'HSL', 'PC TN (%)', 'PC VK (%)', 'PC CV', 'PC riêng',
            'Tổng HS tháng', '1 tiết TG (đ)', 'Tổng tiền thừa giờ (đ)'
        ];
        sumHeaders.forEach((h, ci) => setCell(curRow, ci, h, ci === 19 || ci === 11 ? 2 : 3));
        curRow += 1;

        const summaryRows = schoolRep.summaryRows || [];
        let tCn = 0, tKn = 0, tExtra = 0, tSdb = 0, tAll = 0, tQuota = 0, tOt = 0, tPay = 0, tMoney = 0;

        summaryRows.forEach((s, idx) => {
            tCn += s.cnTotal || 0;
            tKn += s.knTotal || 0;
            tExtra += s.extraTotal || 0;
            tSdb += s.taught || 0;
            tAll += s.totalWithExtra || 0;
            tQuota += s.totalQuota || 0;
            tOt += s.overtime || 0;
            tPay += s.payableOt || 0;
            tMoney += Math.round(s.totalMoney || 0);

            setCell(curRow, 0, idx + 1, 4, true);
            setCell(curRow, 1, s.name, 15);
            setCell(curRow, 2, s.note || '', 14);
            setCell(curRow, 3, s.quotaPerWeek, 4, true);
            setCell(curRow, 4, s.cnTotal, 4, true);
            setCell(curRow, 5, s.knTotal, 4, true);
            setCell(curRow, 6, s.extraTotal, 5, true);
            setCell(curRow, 7, s.taught, 4, true);
            setCell(curRow, 8, s.totalWithExtra, 5, true);
            setCell(curRow, 9, s.totalQuota, 4, true);
            setCell(curRow, 10, s.overtime, s.overtime > 0 ? 22 : (s.overtime < 0 ? 6 : 4), true);
            setCell(curRow, 11, s.payableOt, s.payableOt > 0 ? 22 : 4, true);
            setCell(curRow, 12, s.hsl, 21, true);
            setCell(curRow, 13, s.pcTn, 4, true);
            setCell(curRow, 14, s.pcVk, 4, true);
            setCell(curRow, 15, s.pcCv, 21, true);
            setCell(curRow, 16, s.pcKhac, 21, true);
            setCell(curRow, 17, Math.round((s.tongHeSoThang || 0) * 1000) / 1000, 21, true);
            setCell(curRow, 18, Math.round(s.tien1TietThem || 0), 16, true);
            setCell(curRow, 19, Math.round(s.totalMoney || 0), s.totalMoney > 0 ? 17 : 16, true);
            curRow += 1;
        });

        // School Total row
        fillMerge(curRow, 0, curRow, 3, `TỔNG CỘNG TOÀN TRƯỜNG (${summaryRows.length} GV)`, 9);
        setCell(curRow, 4, tCn, 9, true);
        setCell(curRow, 5, tKn, 9, true);
        setCell(curRow, 6, tExtra, 9, true);
        setCell(curRow, 7, tSdb, 9, true);
        setCell(curRow, 8, tAll, 9, true);
        setCell(curRow, 9, tQuota, 9, true);
        setCell(curRow, 10, tOt, 9, true);
        setCell(curRow, 11, tPay, 2, true);
        fillMerge(curRow, 12, curRow, 18, 'TỔNG KINH PHÍ THỪA GIỜ TOÀN TRƯỜNG:', 9);
        setCell(curRow, 19, Math.round(tMoney), 20, true);
        curRow += 1;

        if (schoolRep.staffingLine) {
            curRow += 1;
            setCell(curRow, 0, schoolRep.staffingLine, 19);
            curRow += 1;
        }

        // Column widths
        const colsXmlParts = [
            `<col min="1" max="1" width="24" customWidth="1"/>`,
            `<col min="2" max="2" width="24" customWidth="1"/>`,
            `<col min="3" max="3" width="18" customWidth="1"/>`
        ];
        for (let c = 3; c <= maxCol; c++) {
            let w = 10;
            if (c >= cWeekStart && c < cWeekStart + W) w = 6.5;
            else if (c === cTotActual || c === cTotQuota || c === cTotPay) w = 13;
            else if (c === cGap) w = 3.5;
            else if (c === cRLabel) w = 22;
            else if (c === cRName) w = 22;
            if (c === 18) w = Math.max(w, 15);
            if (c === 19) w = Math.max(w, 18);
            colsXmlParts.push(`<col min="${c + 1}" max="${c + 1}" width="${w}" customWidth="1"/>`);
        }

        const totalRows = curRow;
        const rowsXml = [];
        for (let r = 0; r < totalRows; r++) {
            const cellsXml = [];
            for (let c = 0; c <= maxCol; c++) {
                const cell = grid.get(`${r},${c}`);
                if (!cell) continue;
                const ref = `${colIndexToLetters(c)}${r + 1}`;
                if (cell.num && cell.v !== '' && !isNaN(Number(cell.v))) {
                    cellsXml.push(`<c r="${ref}" s="${cell.s}"><v>${Number(cell.v)}</v></c>`);
                } else if (cell.v !== '') {
                    cellsXml.push(`<c r="${ref}" t="inlineStr" s="${cell.s}"><is><t xml:space="preserve">${escXmlText(cell.v)}</t></is></c>`);
                } else {
                    cellsXml.push(`<c r="${ref}" s="${cell.s}"/>`);
                }
            }
            if (cellsXml.length > 0) rowsXml.push(`<row r="${r + 1}">${cellsXml.join('')}</row>`);
            else rowsXml.push(`<row r="${r + 1}"/>`);
        }

        const mergeXml = merges.length
            ? `<mergeCells count="${merges.length}">${merges.map(m => `<mergeCell ref="${m}"/>`).join('')}</mergeCells>`
            : '';

        const sheetXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetViews><sheetView workbookViewId="0" showGridLines="1"/></sheetViews>
  <cols>${colsXmlParts.join('')}</cols>
  <sheetData>${rowsXml.join('')}</sheetData>
  ${mergeXml}
  <pageSetup orientation="landscape" paperSize="9"/>
</worksheet>`;

        const contentTypesXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
</Types>`;

        const relsXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>`;

        const wbXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets><sheet name="ThuaGioToanTruong" sheetId="1" r:id="rId1"/></sheets>
</workbook>`;

        const wbRelsXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>`;

        return createZipBytes({
            '[Content_Types].xml': contentTypesXml,
            '_rels/.rels': relsXml,
            'xl/workbook.xml': wbXml,
            'xl/_rels/workbook.xml.rels': wbRelsXml,
            'xl/styles.xml': stylesXml,
            'xl/worksheets/sheet1.xml': sheetXml
        });
    }

        async function renderDomTableToPngBlob(tableEl) {
        if (!tableEl || typeof document === 'undefined') return null;
        const tRect = tableEl.getBoundingClientRect();
        if (!tRect || tRect.width < 10 || tRect.height < 10) return null;
        const pad = 10;
        const wTotal = Math.ceil(tRect.width + pad * 2);
        const hTotal = Math.ceil(tRect.height + pad * 2);
        const maxDim = Math.max(wTotal, hTotal);
        let dpr = 2;
        if (maxDim * dpr > 11000) dpr = Math.max(0.5, 11000 / maxDim);
        if (wTotal * hTotal * dpr * dpr > 32000000) {
            dpr = Math.min(dpr, Math.max(0.45, Math.sqrt(32000000 / (wTotal * hTotal))));
        }
        const doc = tableEl.ownerDocument || document;
        const win = doc.defaultView || window;
        const cv = doc.createElement('canvas');
        cv.width = Math.max(1, Math.round(wTotal * dpr));
        cv.height = Math.max(1, Math.round(hTotal * dpr));
        const ctx = cv.getContext('2d');
        ctx.scale(dpr, dpr);
        ctx.fillStyle = '#ffffff';
        ctx.fillRect(0, 0, wTotal, hTotal);

        const titles = tableEl.querySelectorAll('.school-ot-section-title');
        titles.forEach(el => {
            const r = el.getBoundingClientRect();
            if (r.width <= 0 || r.height <= 0) return;
            const x = r.left - tRect.left + pad;
            const y = r.top - tRect.top + pad;
            const text = (el.innerText || '').trim();
            if (!text) return;
            ctx.font = 'bold 14px "Segoe UI", Arial, sans-serif';
            ctx.fillStyle = '#0f172a';
            ctx.textAlign = 'left';
            ctx.textBaseline = 'middle';
            ctx.fillText(text, x, y + r.height / 2, Math.max(20, wTotal - pad * 2));
        });

        const cells = tableEl.querySelectorAll('th, td');
        cells.forEach(cell => {
            const r = cell.getBoundingClientRect();
            if (r.width <= 0 || r.height <= 0) return;
            const x = r.left - tRect.left + pad;
            const y = r.top - tRect.top + pad;
            const w = r.width;
            const h = r.height;
            const cs = win.getComputedStyle(cell);

            if (cs.backgroundColor && cs.backgroundColor !== 'rgba(0, 0, 0, 0)' && cs.backgroundColor !== 'transparent') {
                ctx.fillStyle = cs.backgroundColor;
                ctx.fillRect(x, y, w, h);
            }

            const drawEdge = (bw, bc, x1, y1, x2, y2) => {
                const lw = parseFloat(bw);
                if (!lw || lw <= 0 || !bc || bc === 'rgba(0, 0, 0, 0)' || bc === 'transparent') return;
                ctx.strokeStyle = bc;
                ctx.lineWidth = lw;
                ctx.beginPath();
                ctx.moveTo(x1, y1);
                ctx.lineTo(x2, y2);
                ctx.stroke();
            };
            drawEdge(cs.borderTopWidth, cs.borderTopColor, x, y + 0.5, x + w, y + 0.5);
            drawEdge(cs.borderBottomWidth, cs.borderBottomColor, x, y + h - 0.5, x + w, y + h - 0.5);
            drawEdge(cs.borderLeftWidth, cs.borderLeftColor, x + 0.5, y, x + 0.5, y + h);
            drawEdge(cs.borderRightWidth, cs.borderRightColor, x + w - 0.5, y, x + w - 0.5, y + h);

            const text = (cell.innerText || '').trim();
            if (!text) return;
            const rawParas = text.split(/\r?\n/).map(s => s.trim()).filter(Boolean);
            if (!rawParas.length) return;

            const fontSize = Math.max(10, Math.min(16, parseFloat(cs.fontSize) || 12));
            const isBold = cs.fontWeight === 'bold' || parseInt(cs.fontWeight, 10) >= 600;
            ctx.font = `${isBold ? 'bold ' : ''}${fontSize}px "Segoe UI", Arial, sans-serif`;
            ctx.fillStyle = cs.color || '#0f172a';
            ctx.textBaseline = 'middle';
            const align = cs.textAlign === 'left' || cs.textAlign === 'start' ? 'left'
                : (cs.textAlign === 'right' || cs.textAlign === 'end' ? 'right' : 'center');
            ctx.textAlign = align;
            const padX = 6;
            const maxW = Math.max(12, w - padX * 2);
            const tx = align === 'left' ? x + padX : (align === 'right' ? x + w - padX : x + w / 2);

            // Word-wrap từng đoạn theo bề rộng thật của ô để không bao giờ bị ép chữ thành 1 dòng
            const wrappedLines = [];
            const noWrap = cs.whiteSpace === 'nowrap';
            rawParas.forEach(para => {
                if (noWrap || ctx.measureText(para).width <= maxW) {
                    wrappedLines.push(para);
                    return;
                }
                const words = para.split(/\s+/);
                let curLine = '';
                for (let wi = 0; wi < words.length; wi++) {
                    const word = words[wi];
                    const testLine = curLine ? `${curLine} ${word}` : word;
                    if (ctx.measureText(testLine).width <= maxW) {
                        curLine = testLine;
                    } else {
                        if (curLine) wrappedLines.push(curLine);
                        curLine = word;
                    }
                }
                if (curLine) wrappedLines.push(curLine);
            });

            const lineH = fontSize * 1.32;
            const blockH = wrappedLines.length * lineH;
            let startY = y + Math.max(lineH / 2 + 2, (h - blockH) / 2 + lineH / 2);
            ctx.save();
            ctx.beginPath();
            ctx.rect(x + 1, y + 1, Math.max(1, w - 2), Math.max(1, h - 2));
            ctx.clip();
            wrappedLines.forEach(line => {
                if (ctx.measureText(line).width > maxW) {
                    ctx.fillText(line, tx, startY, maxW);
                } else {
                    ctx.fillText(line, tx, startY);
                }
                startY += lineH;
            });
            ctx.restore();
        });

        return await new Promise(resolve => cv.toBlob(resolve, 'image/png'));
    }

    /// Đóng gói danh sách trang ảnh JPEG thành file PDF 1.4 chuẩn (khổ A4 ngang, nhiều trang sắc nét).
    function buildPdfFromJpegPages(pages) {
        if (!Array.isArray(pages) || pages.length === 0) return null;
        const enc = new TextEncoder();
        const chunks = [];
        let byteLen = 0;
        const pushStr = (s) => {
            const b = enc.encode(s);
            chunks.push(b);
            byteLen += b.length;
        };
        const pushBytes = (b) => {
            chunks.push(b);
            byteLen += b.length;
        };

        pushStr('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n');
        // Obj 1: Catalog, Obj 2: Pages
        // Với mỗi trang i (0..N-1):
        //   pageObjId    = 3 + i * 3
        //   contentObjId = 4 + i * 3
        //   imageObjId   = 5 + i * 3
        const totalObjs = 2 + pages.length * 3;
        const offsets = new Array(totalObjs + 1).fill(0);

        const startObj = (id) => {
            offsets[id] = byteLen;
            pushStr(`${id} 0 obj\n`);
        };
        const endObj = () => pushStr('endobj\n');

        startObj(1);
        pushStr('<< /Type /Catalog /Pages 2 0 R >>\n');
        endObj();

        const kids = pages.map((_, i) => `${3 + i * 3} 0 R`).join(' ');
        startObj(2);
        pushStr(`<< /Type /Pages /Kids [${kids}] /Count ${pages.length} >>\n`);
        endObj();

        for (let i = 0; i < pages.length; i++) {
            const pg = pages[i];
            const pageId = 3 + i * 3;
            const contentId = 4 + i * 3;
            const imgId = 5 + i * 3;
            const pw = pg.pageW.toFixed(2);
            const ph = pg.pageH.toFixed(2);
            const dw = pg.drawW.toFixed(2);
            const dh = pg.drawH.toFixed(2);
            const dx = pg.drawX.toFixed(2);
            const dy = pg.drawY.toFixed(2);

            startObj(pageId);
            pushStr(
                `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${pw} ${ph}] ` +
                `/Resources << /XObject << /Im0 ${imgId} 0 R >> >> /Contents ${contentId} 0 R >>\n`
            );
            endObj();

            const contentStr = `q\n${dw} 0 0 ${dh} ${dx} ${dy} cm\n/Im0 Do\nQ\n`;
            const contentBytes = enc.encode(contentStr);
            startObj(contentId);
            pushStr(`<< /Length ${contentBytes.length} >>\nstream\n`);
            pushBytes(contentBytes);
            pushStr('endstream\n');
            endObj();

            startObj(imgId);
            pushStr(
                `<< /Type /XObject /Subtype /Image /Width ${pg.pxW} /Height ${pg.pxH} ` +
                `/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${pg.jpegBytes.length} >>\nstream\n`
            );
            pushBytes(pg.jpegBytes);
            pushStr('\nendstream\n');
            endObj();
        }

        const xrefPos = byteLen;
        pushStr(`xref\n0 ${totalObjs + 1}\n`);
        pushStr('0000000000 65535 f \n');
        for (let id = 1; id <= totalObjs; id++) {
            pushStr(`${String(offsets[id]).padStart(10, '0')} 00000 n \n`);
        }
        pushStr(
            `trailer\n<< /Size ${totalObjs + 1} /Root 1 0 R >>\nstartxref\n${xrefPos}\n%%EOF\n`
        );

        const out = new Uint8Array(byteLen);
        let pos = 0;
        for (const c of chunks) {
            out.set(c, pos);
            pos += c.length;
        }
        return out;
    }

    /// Kết xuất bảng DOM Thống kê thừa giờ toàn trường thành file PDF đa trang khổ A4 ngang sắc nét
    /// (tự ngắt trang theo ranh giới dòng/khối GV, không cắt ngang chữ).
    async function renderDomTableToPdfBytes(tableEl) {
        if (!tableEl || typeof document === 'undefined') return null;
        const tRect = tableEl.getBoundingClientRect();
        if (!tRect || tRect.width < 10 || tRect.height < 10) return null;

        const doc = tableEl.ownerDocument || document;
        const win = doc.defaultView || window;
        const pad = 12;
        const wTotal = Math.ceil(tRect.width + pad * 2);
        const hTotal = Math.ceil(tRect.height + pad * 2);

        // Khổ A4 ngang (points): 841.89 x 595.28, lề 18pt, chừa 14pt chân trang
        const PAGE_W = 841.89;
        const PAGE_H = 595.28;
        const MARGIN = 18;
        const FOOTER_H = 14;
        const PRINT_W = PAGE_W - MARGIN * 2;
        const PRINT_H = PAGE_H - MARGIN * 2 - FOOTER_H;

        const scaleToPt = PRINT_W / wTotal;
        const maxSliceDomH = Math.max(240, Math.floor(PRINT_H / scaleToPt));

        // Thu thập tất cả thành phần hiển thị (tiêu đề mục + ô bảng + ghi chú) kèm tọa độ tương đối
        const titleItems = [];
        tableEl.querySelectorAll('.school-ot-section-title').forEach(el => {
            const r = el.getBoundingClientRect();
            const text = (el.innerText || '').trim();
            if (r.width <= 0 || r.height <= 0 || !text) return;
            titleItems.push({
                x: r.left - tRect.left + pad,
                y: r.top - tRect.top + pad,
                w: r.width,
                h: r.height,
                text
            });
        });

        const cellItems = [];
        tableEl.querySelectorAll('th, td').forEach(cell => {
            const r = cell.getBoundingClientRect();
            if (r.width <= 0 || r.height <= 0) return;
            const cs = win.getComputedStyle(cell);
            cellItems.push({
                x: r.left - tRect.left + pad,
                y: r.top - tRect.top + pad,
                w: r.width,
                h: r.height,
                bg: cs.backgroundColor,
                btW: cs.borderTopWidth, btC: cs.borderTopColor,
                bbW: cs.borderBottomWidth, bbC: cs.borderBottomColor,
                blW: cs.borderLeftWidth, blC: cs.borderLeftColor,
                brW: cs.borderRightWidth, brC: cs.borderRightColor,
                fontSize: Math.max(10, Math.min(16, parseFloat(cs.fontSize) || 12)),
                isBold: cs.fontWeight === 'bold' || parseInt(cs.fontWeight, 10) >= 600,
                color: cs.color || '#0f172a',
                textAlign: cs.textAlign,
                whiteSpace: cs.whiteSpace,
                text: (cell.innerText || '').trim()
            });
        });

        // Tìm các điểm cắt an toàn (ranh giới không đi xuyên qua ô có rowspan)
        const candidateBreaks = new Set([0, hTotal]);
        tableEl.querySelectorAll('tr').forEach(tr => {
            const r = tr.getBoundingClientRect();
            if (r.height > 0) {
                candidateBreaks.add(Math.round(r.top - tRect.top + pad));
                candidateBreaks.add(Math.round(r.bottom - tRect.top + pad));
            }
        });
        titleItems.forEach(t => {
            candidateBreaks.add(Math.max(0, Math.round(t.y - 6)));
        });
        const sortedBreaks = Array.from(candidateBreaks).sort((a, b) => a - b);
        const isSafeBreak = (yPos) => {
            for (let i = 0; i < cellItems.length; i++) {
                const c = cellItems[i];
                if (c.y + 3 < yPos && c.y + c.h - 3 > yPos) return false;
            }
            return true;
        };
        const safeBreaks = sortedBreaks.filter(y => y === 0 || y === hTotal || isSafeBreak(y));

        const slices = [];
        let curY = 0;
        while (curY < hTotal - 2) {
            const targetEnd = curY + maxSliceDomH;
            if (targetEnd >= hTotal) {
                slices.push({ y0: curY, y1: hTotal });
                break;
            }
            let bestBreak = -1;
            for (let i = safeBreaks.length - 1; i >= 0; i--) {
                const b = safeBreaks[i];
                if (b > curY + 80 && b <= targetEnd) {
                    bestBreak = b;
                    break;
                }
            }
            if (bestBreak <= curY) {
                // Fallback nếu 1 khối quá cao hơn 1 trang
                bestBreak = Math.min(hTotal, targetEnd);
            }
            slices.push({ y0: curY, y1: bestBreak });
            curY = bestBreak;
        }

        // Độ phân giải canvas sắc nét (khoảng 1800-2200px chiều ngang mỗi trang A4 ngang)
        const targetPxW = Math.min(2200, Math.max(1500, Math.round(wTotal * 1.85)));
        const dpr = targetPxW / wTotal;

        const pdfPages = [];
        for (let pi = 0; pi < slices.length; pi++) {
            const sl = slices[pi];
            const sliceH = Math.max(40, sl.y1 - sl.y0);
            const footerDomH = Math.ceil(FOOTER_H / scaleToPt);
            const canvasDomH = sliceH + footerDomH;

            const cv = doc.createElement('canvas');
            cv.width = Math.max(1, Math.round(wTotal * dpr));
            cv.height = Math.max(1, Math.round(canvasDomH * dpr));
            const ctx = cv.getContext('2d');
            ctx.scale(dpr, dpr);
            ctx.fillStyle = '#ffffff';
            ctx.fillRect(0, 0, wTotal, canvasDomH);

            ctx.save();
            ctx.beginPath();
            ctx.rect(0, 0, wTotal, sliceH);
            ctx.clip();
            ctx.translate(0, -sl.y0);

            // Vẽ tiêu đề mục thuộc trang này
            for (let ti = 0; ti < titleItems.length; ti++) {
                const t = titleItems[ti];
                if (t.y + t.h < sl.y0 || t.y > sl.y1) continue;
                ctx.font = 'bold 14px "Segoe UI", Arial, sans-serif';
                ctx.fillStyle = '#0f172a';
                ctx.textAlign = 'left';
                ctx.textBaseline = 'middle';
                ctx.fillText(t.text, t.x, t.y + t.h / 2, Math.max(20, wTotal - pad * 2));
            }

            // Vẽ các ô bảng thuộc trang này
            const drawEdge = (bw, bc, x1, y1, x2, y2) => {
                const lw = parseFloat(bw);
                if (!lw || lw <= 0 || !bc || bc === 'rgba(0, 0, 0, 0)' || bc === 'transparent') return;
                ctx.strokeStyle = bc;
                ctx.lineWidth = lw;
                ctx.beginPath();
                ctx.moveTo(x1, y1);
                ctx.lineTo(x2, y2);
                ctx.stroke();
            };

            for (let ci = 0; ci < cellItems.length; ci++) {
                const c = cellItems[ci];
                if (c.y + c.h < sl.y0 || c.y > sl.y1) continue;
                if (c.bg && c.bg !== 'rgba(0, 0, 0, 0)' && c.bg !== 'transparent') {
                    ctx.fillStyle = c.bg;
                    ctx.fillRect(c.x, c.y, c.w, c.h);
                }
                drawEdge(c.btW, c.btC, c.x, c.y + 0.5, c.x + c.w, c.y + 0.5);
                drawEdge(c.bbW, c.bbC, c.x, c.y + c.h - 0.5, c.x + c.w, c.y + c.h - 0.5);
                drawEdge(c.blW, c.blC, c.x + 0.5, c.y, c.x + 0.5, c.y + c.h);
                drawEdge(c.brW, c.brC, c.x + c.w - 0.5, c.y, c.x + c.w - 0.5, c.y + c.h);

                if (!c.text) continue;
                const rawParas = c.text.split(/\r?\n/).map(s => s.trim()).filter(Boolean);
                if (!rawParas.length) continue;

                ctx.font = `${c.isBold ? 'bold ' : ''}${c.fontSize}px "Segoe UI", Arial, sans-serif`;
                ctx.fillStyle = c.color;
                ctx.textBaseline = 'middle';
                const align = c.textAlign === 'left' || c.textAlign === 'start' ? 'left'
                    : (c.textAlign === 'right' || c.textAlign === 'end' ? 'right' : 'center');
                ctx.textAlign = align;
                const padX = 6;
                const maxW = Math.max(12, c.w - padX * 2);
                const tx = align === 'left' ? c.x + padX : (align === 'right' ? c.x + c.w - padX : c.x + c.w / 2);

                const wrappedLines = [];
                const noWrap = c.whiteSpace === 'nowrap';
                rawParas.forEach(para => {
                    if (noWrap || ctx.measureText(para).width <= maxW) {
                        wrappedLines.push(para);
                        return;
                    }
                    const words = para.split(/\s+/);
                    let curLine = '';
                    for (let wi = 0; wi < words.length; wi++) {
                        const word = words[wi];
                        const testLine = curLine ? `${curLine} ${word}` : word;
                        if (ctx.measureText(testLine).width <= maxW) {
                            curLine = testLine;
                        } else {
                            if (curLine) wrappedLines.push(curLine);
                            curLine = word;
                        }
                    }
                    if (curLine) wrappedLines.push(curLine);
                });

                const lineH = c.fontSize * 1.32;
                const blockH = wrappedLines.length * lineH;
                let startY = c.y + Math.max(lineH / 2 + 2, (c.h - blockH) / 2 + lineH / 2);
                ctx.save();
                ctx.beginPath();
                ctx.rect(c.x + 1, c.y + 1, Math.max(1, c.w - 2), Math.max(1, c.h - 2));
                ctx.clip();
                wrappedLines.forEach(line => {
                    if (ctx.measureText(line).width > maxW) {
                        ctx.fillText(line, tx, startY, maxW);
                    } else {
                        ctx.fillText(line, tx, startY);
                    }
                    startY += lineH;
                });
                ctx.restore();
            }
            ctx.restore();

            // Chân trang: số trang
            ctx.font = '11px "Segoe UI", Arial, sans-serif';
            ctx.fillStyle = '#64748b';
            ctx.textAlign = 'right';
            ctx.textBaseline = 'middle';
            ctx.fillText(`Trang ${pi + 1} / ${slices.length}`, wTotal - pad, sliceH + footerDomH / 2);

            const dataUrl = cv.toDataURL('image/jpeg', 0.92);
            const b64 = dataUrl.split(',')[1] || '';
            const bin = atob(b64);
            const jpegBytes = new Uint8Array(bin.length);
            for (let bi = 0; bi < bin.length; bi++) jpegBytes[bi] = bin.charCodeAt(bi);

            const drawW = PRINT_W;
            const drawH = Math.min(PAGE_H - MARGIN * 2, canvasDomH * scaleToPt);
            const drawX = MARGIN;
            const drawY = PAGE_H - MARGIN - drawH;

            pdfPages.push({
                pageW: PAGE_W,
                pageH: PAGE_H,
                drawX,
                drawY,
                drawW,
                drawH,
                pxW: cv.width,
                pxH: cv.height,
                jpegBytes
            });
        }

        return buildPdfFromJpegPages(pdfPages);
    }


    async function buildDayThayXlsxBytes(data, options = {}) {
        if (!data || !Array.isArray(data.lessons)) return null;
        const onlySameSubj = Boolean(options.onlySameSubj);
        const xmlEsc = (v) => String(v ?? '')
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;');
        const colLetter = (idx) => {
            let n = idx + 1, s = '';
            while (n > 0) { const m = (n - 1) % 26; s = String.fromCharCode(65 + m) + s; n = Math.floor((n - 1) / 26); }
            return s;
        };

        const stylesXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <fonts count="3">
    <font><sz val="12"/><name val="Times New Roman"/></font>
    <font><b/><sz val="13"/><color rgb="FF0F172A"/><name val="Times New Roman"/></font>
    <font><b/><sz val="12"/><color rgb="FF000000"/><name val="Times New Roman"/></font>
  </fonts>
  <fills count="4">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFCFE2F3"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFF8FAFC"/></patternFill></fill>
  </fills>
  <borders count="2">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border>
      <left style="thin"><color rgb="FF000000"/></left>
      <right style="thin"><color rgb="FF000000"/></right>
      <top style="thin"><color rgb="FF000000"/></top>
      <bottom style="thin"><color rgb="FF000000"/></bottom>
      <diagonal/>
    </border>
  </borders>
  <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
  <cellXfs count="7">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="2" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="0" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="2" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>
  </cellXfs>
</styleSheet>`;

        const cleanDispName = (raw) => String(raw || '').replace(/\s*[-–]\s*[a-z0-9._%+-]{3,}$/i, '').trim() || raw;
        const title = `LỊCH DẠY THAY - GV NGHỈ: ${cleanDispName(data.absentGv?.name || '')} - TUẦN ${data.tuanHoc || ''} (THỨ ${data.fromThu || 2} ĐẾN THỨ ${data.toThu || 7})`;
        const subTitle = `Phạm vi: ${data.groupName || 'Toàn trường'}${onlySameSubj ? ' (Chỉ giáo viên cùng môn)' : ''}`;
        const headers = ['STT', 'Thứ / Ngày', 'Buổi', 'Tiết', 'Lớp', 'Môn', 'PPCT', 'Tên bài dạy', 'Giáo viên có thể dạy thay'];
        const colWidths = [6, 16, 8, 7, 8, 15, 11, 28, 42];

        const rowsXml = [];
        const makeStrCell = (r, c, val, styleId) => `<c r="${colLetter(c)}${r}" t="inlineStr" s="${styleId}"><is><t xml:space="preserve">${xmlEsc(val)}</t></is></c>`;
        const makeNumCell = (r, c, val, styleId) => `<c r="${colLetter(c)}${r}" s="${styleId}"><v>${Number(val) || 0}</v></c>`;

        rowsXml.push(`<row r="1" ht="26" customHeight="1">${makeStrCell(1, 0, title, 1)}</row>`);
        rowsXml.push(`<row r="2" ht="20" customHeight="1">${makeStrCell(2, 0, subTitle, 1)}</row>`);
        rowsXml.push(`<row r="3" ht="24" customHeight="1">${headers.map((h, i) => makeStrCell(3, i, h, 2)).join('')}</row>`);

        data.lessons.forEach((les, idx) => {
            const r = idx + 4;
            const subsAll = Array.isArray(les.substitutes) ? les.substitutes : [];
            const subs = onlySameSubj ? subsAll.filter(s => s.sameSubject) : subsAll;
            const subNames = subs.map(s => {
                const nm = cleanDispName(s.name);
                return s.sameSubject ? `★ ${nm}` : nm;
            }).join(', ') || 'Không có GV nào không có tiết dạy';
            const thuCell = les.ngay ? `${les.thuLabel} (${les.ngay})` : (les.thuLabel || '');
            const ppctRaw = String(les.ppct || '').trim();
            const ppctLabel = ppctRaw ? (/^ti[eế]t/i.test(ppctRaw) ? ppctRaw : `Tiết ${ppctRaw}`) : '';
            const cells = [
                makeNumCell(r, 0, idx + 1, 3),
                makeStrCell(r, 1, thuCell, 3),
                makeStrCell(r, 2, les.buoi || '', 3),
                makeNumCell(r, 3, les.tiet, 3),
                makeStrCell(r, 4, les.lop || '', 3),
                makeStrCell(r, 5, les.mon || '', 3),
                makeStrCell(r, 6, ppctLabel, 3),
                makeStrCell(r, 7, les.tenBai || '', 6),
                makeStrCell(r, 8, subNames, 5)
            ];
            rowsXml.push(`<row r="${r}">${cells.join('')}</row>`);
        });

        const colsXml = colWidths.map((w, i) => `<col min="${i + 1}" max="${i + 1}" width="${w}" customWidth="1"/>`).join('');
        const sheetXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetViews><sheetView workbookViewId="0" showGridLines="1"/></sheetViews>
  <cols>${colsXml}</cols>
  <sheetData>${rowsXml.join('')}</sheetData>
  <mergeCells count="2"><mergeCell ref="A1:I1"/><mergeCell ref="A2:I2"/></mergeCells>
  <pageSetup orientation="landscape" paperSize="9"/>
</worksheet>`;

        const contentTypesXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
</Types>`;
        const relsXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>`;
        const wbXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets><sheet name="LichDayThay" sheetId="1" r:id="rId1"/></sheets>
</workbook>`;
        const wbRelsXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>`;

        return createZipBytes({
            '[Content_Types].xml': contentTypesXml,
            '_rels/.rels': relsXml,
            'xl/workbook.xml': wbXml,
            'xl/_rels/workbook.xml.rels': wbRelsXml,
            'xl/styles.xml': stylesXml,
            'xl/worksheets/sheet1.xml': sheetXml
        });
    }

    global.VnEduExcelReader = { parseStudentArrayBuffer, parseStudentDetailsFromArrayBuffer, parseLbgArrayBuffer, analyzeLbgLessons, normalizeSchoolWeeks, parseSdbArrayBuffer, parseSdbFastHtml, buildOvertimeXlsxBytes, buildSchoolOvertimeXlsxBytes, buildDayThayXlsxBytes, renderDomTableToPngBlob, renderDomTableToPdfBytes };

})(typeof window !== 'undefined' ? window : globalThis);
