import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'background_permission_service.dart';
import 'teacher_gradebook_service.dart';

class GradeExportSection {
  final String sheetTabName;
  final String title;
  final String subtitle;
  final List<String> headers;
  final List<double> colWeights;
  final Set<int> numericCols;
  final List<List<String>> rows;
  final String footer;
  /// Danh sách chỉ số cột (0-based, theo thứ tự cha -> con) cần gộp ô theo chiều dọc
  /// khi các dòng liên tiếp có cùng giá trị (VD: [0, 1] cho Thứ -> Buổi, hoặc [1] cho Giáo viên).
  final List<int> mergeVerticalCols;

  const GradeExportSection({
    required this.sheetTabName,
    required this.title,
    required this.subtitle,
    required this.headers,
    required this.colWeights,
    required this.numericCols,
    required this.rows,
    required this.footer,
    this.mergeVerticalCols = const [],
  });

  Map<String, dynamic> toPdfJson() => {
        'title': title,
        'subtitle': subtitle,
        'headers': headers,
        'colWeights': colWeights,
        'centerCols': numericCols.toList(),
        'rows': rows,
        'footer': footer,
        if (mergeVerticalCols.isNotEmpty) 'mergeVerticalCols': mergeVerticalCols,
      };
}

class GradebookExportService {
  static const String _xlsxMime =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  /// Xây dựng 1 section bảng điểm (dùng chung cho cả XLSX và PDF) từ 1 GradebookSheet.
  /// - [selectedColumns]: danh sách mã cột cần xuất (nếu rỗng hoặc [allColumns] == true thì xuất toàn bộ).
  ///   - HK1 / HK2: 'tx1'..'tx6', 'gk', 'ck', 'dtb', 'nx'
  ///   - CN (Cả năm): 'hk1', 'hk2', 'cn', 'thilai', 'nx'
  static GradeExportSection buildSection({
    required GradebookSheet sheet,
    GradebookSheet? hk1Sheet,
    GradebookSheet? hk2Sheet,
    required int txCount,
    bool allColumns = true,
    Set<String> selectedColumns = const {},
    bool includeDob = true,
    bool includeRating = true,
  }) {
    final isCn = sheet.semester.toUpperCase() == 'CN';
    final isComment = sheet.isCommentOnly;
    final safeTx = txCount.clamp(1, GradeStudentRow.maxTxCols);

    final headers = <String>['STT', 'Họ và tên'];
    final colWeights = <double>[0.65, 3.1];
    final numericCols = <int>{0};
    final activeCols = <String>[];

    if (includeDob) {
      headers.add('Ngày sinh');
      colWeights.add(1.45);
      numericCols.add(headers.length - 1);
    }

    if (isCn) {
      final wantHk1 = allColumns || selectedColumns.contains('hk1');
      final wantHk2 = allColumns || selectedColumns.contains('hk2');
      final wantCn = allColumns || selectedColumns.contains('cn');
      final wantThiLai = allColumns || selectedColumns.contains('thilai');
      final wantNx = allColumns || selectedColumns.contains('nx');

      if (wantHk1) {
        activeCols.add('hk1');
        headers.add(isComment ? 'KQ HK1' : 'ĐTB HK1');
        colWeights.add(1.1);
        numericCols.add(headers.length - 1);
      }
      if (wantHk2) {
        activeCols.add('hk2');
        headers.add(isComment ? 'KQ HK2' : 'ĐTB HK2');
        colWeights.add(1.1);
        numericCols.add(headers.length - 1);
      }
      if (wantCn) {
        activeCols.add('cn');
        headers.add(isComment ? 'KQ CN' : 'ĐTB CN');
        colWeights.add(1.15);
        numericCols.add(headers.length - 1);
        if (includeRating && !isComment) {
          activeCols.add('xl');
          headers.add('Xếp loại');
          colWeights.add(1.2);
          numericCols.add(headers.length - 1);
        }
      }
      if (wantThiLai && !isComment) {
        activeCols.add('thilai');
        headers.add('Thi lại');
        colWeights.add(1.0);
        numericCols.add(headers.length - 1);
      }
      if (wantNx) {
        activeCols.add('nx');
        headers.add('Nhận xét');
        colWeights.add(2.8);
      }
    } else {
      for (int t = 1; t <= safeTx; t++) {
        final code = 'tx$t';
        if (allColumns || selectedColumns.contains(code)) {
          activeCols.add(code);
          headers.add('TX$t');
          colWeights.add(0.9);
          numericCols.add(headers.length - 1);
        }
      }
      if (allColumns || selectedColumns.contains('gk')) {
        activeCols.add('gk');
        headers.add('GK');
        colWeights.add(0.95);
        numericCols.add(headers.length - 1);
      }
      if (allColumns || selectedColumns.contains('ck')) {
        activeCols.add('ck');
        headers.add('CK');
        colWeights.add(0.95);
        numericCols.add(headers.length - 1);
      }
      if (allColumns || selectedColumns.contains('dtb')) {
        activeCols.add('dtb');
        headers.add(isComment ? 'KQ' : 'ĐTB');
        colWeights.add(1.05);
        numericCols.add(headers.length - 1);
        if (includeRating && !isComment) {
          activeCols.add('xl');
          headers.add('Xếp loại');
          colWeights.add(1.2);
          numericCols.add(headers.length - 1);
        }
      }
      if (allColumns || selectedColumns.contains('nx')) {
        activeCols.add('nx');
        headers.add('Nhận xét');
        colWeights.add(2.8);
      }
    }

    // Thống kê nhanh xếp loại của bảng điểm này
    int countTot = 0;
    int countKha = 0;
    int countDat = 0;
    int countChuaDat = 0;
    int countRated = 0;

    String ratingFromDtb(double? dtb) {
      if (dtb == null) return '';
      if (dtb >= 8.0) return 'Tốt';
      if (dtb >= 6.5) return 'Khá';
      if (dtb >= 5.0) return 'Đạt';
      return 'Chưa đạt';
    }

    final occByNorm = <String, int>{};
    final tableRows = <List<String>>[];
    for (int i = 0; i < sheet.rows.length; i++) {
      final r = sheet.rows[i];
      final normName = r.hoTen.trim().toLowerCase();
      final occ = occByNorm[normName] ?? 0;
      occByNorm[normName] = occ + 1;
      final outRow = <String>['${i + 1}', r.hoTen];
      if (includeDob) outRow.add(r.ngaySinh);

      if (isCn) {
        final r1 = TeacherGradebookService.findMatchingRow(hk1Sheet, r, occurrenceIndex: occ);
        final r2 = TeacherGradebookService.findMatchingRow(hk2Sheet, r, occurrenceIndex: occ);
        final d1 = r1?.computeDtb();
        final d2 = r2?.computeDtb();
        final dCn = GradeStudentRow.computeYearlyDtb(d1, d2);
        final c1 = r1?.computeCommentRating() ?? '';
        final c2 = r2?.computeCommentRating() ?? '';
        final cCn = GradeStudentRow.computeYearlyCommentRating(c2);

        if (isComment) {
          if (cCn == 'Đ') {
            countDat++;
            countRated++;
          } else if (cCn == 'CĐ') {
            countChuaDat++;
            countRated++;
          }
        } else if (dCn != null) {
          countRated++;
          if (dCn >= 8.0) {
            countTot++;
          } else if (dCn >= 6.5) {
            countKha++;
          } else if (dCn >= 5.0) {
            countDat++;
          } else {
            countChuaDat++;
          }
        }

        for (final col in activeCols) {
          switch (col) {
            case 'hk1':
              outRow.add(isComment ? c1 : (d1?.toStringAsFixed(1) ?? ''));
              break;
            case 'hk2':
              outRow.add(isComment ? c2 : (d2?.toStringAsFixed(1) ?? ''));
              break;
            case 'cn':
              outRow.add(isComment ? cCn : (dCn?.toStringAsFixed(1) ?? ''));
              break;
            case 'xl':
              outRow.add(ratingFromDtb(dCn));
              break;
            case 'thilai':
              outRow.add(r.diemThiLai);
              break;
            case 'nx':
              outRow.add(r.nhanXet.isNotEmpty ? r.nhanXet : (r2?.nhanXet ?? ''));
              break;
          }
        }
      } else {
        final dtb = r.computeDtb();
        final cRating = r.computeCommentRating();
        if (isComment) {
          if (cRating == 'Đ') {
            countDat++;
            countRated++;
          } else if (cRating == 'CĐ') {
            countChuaDat++;
            countRated++;
          }
        } else if (dtb != null) {
          countRated++;
          if (dtb >= 8.0) {
            countTot++;
          } else if (dtb >= 6.5) {
            countKha++;
          } else if (dtb >= 5.0) {
            countDat++;
          } else {
            countChuaDat++;
          }
        }

        for (final col in activeCols) {
          if (col.startsWith('tx')) {
            final idx = (int.tryParse(col.substring(2)) ?? 1) - 1;
            outRow.add(idx >= 0 && idx < r.tx.length ? r.tx[idx] : '');
          } else if (col == 'gk') {
            outRow.add(r.gk);
          } else if (col == 'ck') {
            outRow.add(r.ck);
          } else if (col == 'dtb') {
            outRow.add(isComment ? cRating : (dtb?.toStringAsFixed(1) ?? ''));
          } else if (col == 'xl') {
            outRow.add(ratingFromDtb(dtb));
          } else if (col == 'nx') {
            outRow.add(r.nhanXet);
          }
        }
      }
      tableRows.add(outRow);
    }

    String pct(int n) =>
        countRated == 0 ? '0%' : '${(n * 100.0 / countRated).toStringAsFixed(1)}%';

    final footer = countRated == 0
        ? 'Sĩ số: ${sheet.rows.length} HS • Chưa đủ dữ liệu xếp loại'
        : isComment
            ? 'Thống kê ($countRated/${sheet.rows.length} HS): Đạt $countDat (${pct(countDat)}) • Chưa đạt $countChuaDat (${pct(countChuaDat)})'
            : 'Thống kê ($countRated/${sheet.rows.length} HS): Tốt $countTot (${pct(countTot)}) • Khá $countKha (${pct(countKha)}) • Đạt $countDat (${pct(countDat)}) • Chưa đạt $countChuaDat (${pct(countChuaDat)})';

    final now = DateTime.now();
    final stamp =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} '
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
    final semLabel = isCn ? 'Cả năm' : sheet.semester;
    final colDesc = allColumns
        ? 'Toàn bộ điểm'
        : headers
            .skip(includeDob ? 3 : 2)
            .where((h) => h != 'Xếp loại')
            .join(', ');

    final tabRaw = '${sheet.className}_${sheet.subjectName}';
    return GradeExportSection(
      sheetTabName: tabRaw,
      title:
          'BẢNG ĐIỂM MÔN ${sheet.subjectName.toUpperCase()} — LỚP ${sheet.className.toUpperCase()} ($semLabel)',
      subtitle: 'Cột: $colDesc • Sĩ số: ${sheet.rows.length} HS • Xuất lúc $stamp',
      headers: headers,
      colWeights: colWeights,
      numericCols: numericCols,
      rows: tableRows,
      footer: footer,
    );
  }

  /// Xuất file Excel thật (.xlsx, hỗ trợ nhiều sheet) và mở hộp thoại chia sẻ.
  static Future<String> exportXlsxAndShare({
    required List<GradeExportSection> sections,
    required String baseFileName,
    required String shareSubject,
  }) async {
    if (sections.isEmpty) {
      throw Exception('Không có dữ liệu bảng điểm để xuất Excel.');
    }
    final bytes = buildMultiSheetXlsxBytes(sections: sections);
    final dir = await getTemporaryDirectory();
    final safeName = _sanitizeFileName(baseFileName);
    final now = DateTime.now();
    final stamp =
        '${now.day.toString().padLeft(2, '0')}${now.month.toString().padLeft(2, '0')}${now.year}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    final file = File('${dir.path}/${safeName}_$stamp.xlsx');
    await file.writeAsBytes(bytes, flush: true);

    await Share.shareXFiles(
      [XFile(file.path, mimeType: _xlsxMime)],
      subject: shareSubject,
    );
    return file.path;
  }

  /// Xuất file PDF (.pdf, hỗ trợ tiếng Việt Unicode, nhiều lớp/môn) qua native Android PdfDocument và chia sẻ.
  static Future<String> exportPdfAndShare({
    required List<GradeExportSection> sections,
    required String baseFileName,
    required String shareSubject,
  }) async {
    if (sections.isEmpty) {
      throw Exception('Không có dữ liệu bảng điểm để xuất PDF.');
    }
    final safeName = _sanitizeFileName(baseFileName);
    final now = DateTime.now();
    final stamp =
        '${now.day.toString().padLeft(2, '0')}${now.month.toString().padLeft(2, '0')}${now.year}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';

    // Tự động chọn khổ ngang nếu bảng có nhiều hơn 6 cột
    final maxCols = sections.fold<int>(
        0, (m, s) => s.headers.length > m ? s.headers.length : m);
    final landscape = maxCols > 6;

    final res = await BackgroundPermissionService.instance.exportTablesToPdf(
      fileName: '${safeName}_$stamp',
      landscape: landscape,
      sections: sections.map((s) => s.toPdfJson()).toList(),
    );
    if (res == null || res['ok'] != true) {
      throw Exception((res?['error'] ?? 'Không tạo được file PDF trên thiết bị.').toString());
    }
    final path = (res['path'] ?? '').toString();
    if (path.isEmpty) {
      throw Exception('Không tìm thấy đường dẫn file PDF đã tạo.');
    }
    await Share.shareXFiles(
      [XFile(path, mimeType: 'application/pdf')],
      subject: shareSubject,
    );
    return path;
  }

  // ===========================================================================
  // PURE-DART MULTI-SHEET OOXML (.XLSX) BUILDER (ZERO EXTERNAL DEPENDENCIES)
  // ===========================================================================
  static Uint8List buildMultiSheetXlsxBytes({
    required List<GradeExportSection> sections,
  }) {
    final usedNames = <String>{};
    final sheetNames = <String>[];
    for (int idx = 0; idx < sections.length; idx++) {
      var clean = sections[idx]
          .sheetTabName
          .replaceAll(RegExp(r'[\[\]\*\?/\\:]'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (clean.isEmpty) clean = 'BangDiem_${idx + 1}';
      if (clean.length > 28) clean = clean.substring(0, 28).trim();
      var candidate = clean;
      int dup = 2;
      while (usedNames.contains(candidate.toLowerCase())) {
        final suffix = ' ($dup)';
        final maxLen = 31 - suffix.length;
        candidate =
            '${clean.length > maxLen ? clean.substring(0, maxLen) : clean}$suffix';
        dup++;
      }
      usedNames.add(candidate.toLowerCase());
      sheetNames.add(candidate);
    }

    final overridesBuf = StringBuffer();
    final wbSheetsBuf = StringBuffer();
    final wbRelsBuf = StringBuffer();

    for (int i = 0; i < sections.length; i++) {
      final n = i + 1;
      overridesBuf.write(
        '<Override PartName="/xl/worksheets/sheet$n.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
      );
      wbSheetsBuf.write(
        '<sheet name="${_xmlEsc(sheetNames[i])}" sheetId="$n" r:id="rId$n"/>',
      );
      wbRelsBuf.write(
        '<Relationship Id="rId$n" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
        'Target="worksheets/sheet$n.xml"/>',
      );
    }

    final styleRelId = sections.length + 1;
    final contentTypesXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '${overridesBuf.toString()}'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '</Types>';

    const rootRelsXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>';

    final workbookXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets>${wbSheetsBuf.toString()}</sheets>'
        '</workbook>';

    final workbookRelsXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '${wbRelsBuf.toString()}'
        '<Relationship Id="rId$styleRelId" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '</Relationships>';

    // Style index:
    // 0: normal
    // 1: title (bold 13pt)
    // 2: subtitle (italic 10pt gray)
    // 3: header (bold 11pt centered, light blue fill #DBEAFE, thin border)
    // 4: text cell (11pt left, thin border)
    // 5: centered/numeric cell (11pt center, thin border)
    // 6: footer summary (bold 10.5pt, light gray fill #F1F5F9, thin border)
    const stylesXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<fonts count="5">'
        '<font><sz val="11"/><name val="Times New Roman"/></font>'
        '<font><b/><sz val="13"/><color rgb="FF0F172A"/><name val="Times New Roman"/></font>'
        '<font><i/><sz val="10"/><color rgb="FF475569"/><name val="Times New Roman"/></font>'
        '<font><b/><sz val="11"/><color rgb="FF0F172A"/><name val="Times New Roman"/></font>'
        '<font><b/><sz val="10.5"/><color rgb="FF0F172A"/><name val="Times New Roman"/></font>'
        '</fonts>'
        '<fills count="4">'
        '<fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill>'
        '<fill><patternFill patternType="solid"><fgColor rgb="FFDBEAFE"/></patternFill></fill>'
        '<fill><patternFill patternType="solid"><fgColor rgb="FFF1F5F9"/></patternFill></fill>'
        '</fills>'
        '<borders count="2">'
        '<border><left/><right/><top/><bottom/><diagonal/></border>'
        '<border>'
        '<left style="thin"><color rgb="FF94A3B8"/></left>'
        '<right style="thin"><color rgb="FF94A3B8"/></right>'
        '<top style="thin"><color rgb="FF94A3B8"/></top>'
        '<bottom style="thin"><color rgb="FF94A3B8"/></bottom>'
        '<diagonal/>'
        '</border>'
        '</borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="9">'
        '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
        '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
        '<xf numFmtId="0" fontId="3" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>'
        '<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>'
        '<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>'
        '<xf numFmtId="0" fontId="4" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>'
        '<xf numFmtId="0" fontId="3" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>'
        '<xf numFmtId="0" fontId="3" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>'
        '</cellXfs>'
        '</styleSheet>';

    final entries = <String, List<int>>{
      '[Content_Types].xml': utf8.encode(contentTypesXml),
      '_rels/.rels': utf8.encode(rootRelsXml),
      'xl/workbook.xml': utf8.encode(workbookXml),
      'xl/_rels/workbook.xml.rels': utf8.encode(workbookRelsXml),
      'xl/styles.xml': utf8.encode(stylesXml),
    };

    for (int i = 0; i < sections.length; i++) {
      final xml = _buildWorksheetXml(sections[i]);
      entries['xl/worksheets/sheet${i + 1}.xml'] = utf8.encode(xml);
    }

    return _buildZipStore(entries);
  }

  static String _buildWorksheetXml(GradeExportSection sec) {
    final colCount = sec.headers.isEmpty ? 1 : sec.headers.length;
    final lastColRef = _excelColName(colCount - 1);

    // Tính độ rộng cột tự động
    final hasVerticalMerge = sec.mergeVerticalCols.isNotEmpty;
    final widths = List<double>.generate(colCount, (c) {
      int maxLen = sec.headers[c].length;
      for (final row in sec.rows) {
        if (c < row.length && row[c].length > maxLen) {
          maxLen = row[c].length;
        }
      }
      if (hasVerticalMerge) {
        return (maxLen + 4).clamp(7.5, 30).toDouble();
      }
      if (c == 0) return 6.5;
      if (c == 1) return (maxLen + 5).clamp(22, 34).toDouble();
      return (maxLen + 4).clamp(9, 32).toDouble();
    });

    final colsBuf = StringBuffer('<cols>');
    for (int c = 0; c < colCount; c++) {
      colsBuf.write(
        '<col min="${c + 1}" max="${c + 1}" width="${widths[c].toStringAsFixed(1)}" customWidth="1"/>',
      );
    }
    colsBuf.write('</cols>');

    final rowsBuf = StringBuffer();
    // Row 1: Title
    rowsBuf.write(
      '<row r="1" ht="24" customHeight="1">'
      '<c r="A1" t="inlineStr" s="1"><is><t>${_xmlEsc(sec.title)}</t></is></c>'
      '</row>',
    );
    // Row 2: Subtitle
    rowsBuf.write(
      '<row r="2" ht="19" customHeight="1">'
      '<c r="A2" t="inlineStr" s="2"><is><t>${_xmlEsc(sec.subtitle)}</t></is></c>'
      '</row>',
    );

    // Row 4: Table Headers
    rowsBuf.write('<row r="4" ht="24" customHeight="1">');
    for (int c = 0; c < colCount; c++) {
      final ref = '${_excelColName(c)}4';
      rowsBuf.write(
        '<c r="$ref" t="inlineStr" s="3"><is><t>${_xmlEsc(sec.headers[c])}</t></is></c>',
      );
    }
    rowsBuf.write('</row>');

    // Tiền xử lý gộp ô theo chiều dọc (phân cấp cha -> con, VD: Thứ -> Buổi)
    final mergeCols = sec.mergeVerticalCols
        .where((c) => c >= 0 && c < colCount)
        .toList();
    final mergeColSet = mergeCols.toSet();
    final verticalMergeRefs = <String>[];
    final continuationCells = <String>{}; // '$rIdx:$c'

    if (mergeCols.isNotEmpty && sec.rows.isNotEmpty) {
      String cellAt(int r, int c) =>
          (r >= 0 && r < sec.rows.length && c < sec.rows[r].length)
              ? sec.rows[r][c].trim()
              : '';
      bool sameHierarchy(int r1, int r2, int uptoIdx) {
        for (int k = 0; k <= uptoIdx; k++) {
          final col = mergeCols[k];
          final v1 = cellAt(r1, col);
          final v2 = cellAt(r2, col);
          if (v1.isEmpty || v1 != v2) return false;
        }
        return true;
      }

      for (int k = 0; k < mergeCols.length; k++) {
        final col = mergeCols[k];
        final colName = _excelColName(col);
        int r = 0;
        while (r < sec.rows.length) {
          final startVal = cellAt(r, col);
          if (startVal.isEmpty) {
            r++;
            continue;
          }
          int end = r;
          while (end + 1 < sec.rows.length && sameHierarchy(r, end + 1, k)) {
            end++;
          }
          if (end > r) {
            final startRowNum = 5 + r;
            final endRowNum = 5 + end;
            verticalMergeRefs.add('$colName$startRowNum:$colName$endRowNum');
            for (int rr = r + 1; rr <= end; rr++) {
              continuationCells.add('$rr:$col');
            }
          }
          r = end + 1;
        }
      }
    }

    // Data rows starting at Row 5
    int rowNum = 5;
    for (int rIdx = 0; rIdx < sec.rows.length; rIdx++) {
      final row = sec.rows[rIdx];
      rowsBuf.write('<row r="$rowNum" ht="20" customHeight="1">');
      for (int c = 0; c < colCount; c++) {
        final val = c < row.length ? row[c].trim() : '';
        final ref = '${_excelColName(c)}$rowNum';
        final isCentered = sec.numericCols.contains(c);
        final isMergedCol = mergeColSet.contains(c);
        final styleIdx = isMergedCol
            ? (isCentered ? 7 : 8)
            : (isCentered ? 5 : 4);
        if (continuationCells.contains('$rIdx:$c')) {
          rowsBuf.write('<c r="$ref" s="$styleIdx"/>');
          continue;
        }
        final normalizedNum = val.replaceAll(',', '.');
        final parsedNum =
            (isCentered && c > 0 && !val.contains('/'))
                ? double.tryParse(normalizedNum)
                : (c == 0 ? double.tryParse(val) : null);
        if (parsedNum != null && !parsedNum.isNaN && !parsedNum.isInfinite) {
          rowsBuf.write('<c r="$ref" s="$styleIdx"><v>$parsedNum</v></c>');
        } else {
          rowsBuf.write(
            '<c r="$ref" t="inlineStr" s="$styleIdx"><is><t>${_xmlEsc(val)}</t></is></c>',
          );
        }
      }
      rowsBuf.write('</row>');
      rowNum++;
    }

    // Footer summary row
    final footerRow = rowNum + 1;
    rowsBuf.write(
      '<row r="$footerRow" ht="22" customHeight="1">'
      '<c r="A$footerRow" t="inlineStr" s="6"><is><t>${_xmlEsc(sec.footer)}</t></is></c>'
      '</row>',
    );

    final allMergeRefs = <String>[
      if (colCount > 1) 'A1:${lastColRef}1',
      if (colCount > 1) 'A2:${lastColRef}2',
      if (colCount > 1) 'A$footerRow:$lastColRef$footerRow',
      ...verticalMergeRefs,
    ];
    final merges = allMergeRefs.isNotEmpty
        ? '<mergeCells count="${allMergeRefs.length}">'
            '${allMergeRefs.map((m) => '<mergeCell ref="$m"/>').join()}'
            '</mergeCells>'
        : '';

    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '${colsBuf.toString()}'
        '<sheetData>${rowsBuf.toString()}</sheetData>'
        '$merges'
        '</worksheet>';
  }

  static String _excelColName(int colIndexZeroBased) {
    int n = colIndexZeroBased + 1;
    final buf = StringBuffer();
    while (n > 0) {
      final rem = (n - 1) % 26;
      buf.writeCharCode(65 + rem);
      n = (n - 1) ~/ 26;
    }
    return buf.toString().split('').reversed.join();
  }

  static String _xmlEsc(String s) {
    return s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static String _sanitizeFileName(String raw) {
    const src =
        'àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ'
        'ÀÁẢÃẠĂẰẮẲẴẶÂẦẤẨẪẬÈÉẺẼẸÊỀẾỂỄỆÌÍỈĨỊÒÓỎÕỌÔỒỐỔỖỘƠỜỚỞỠỢÙÚỦŨỤƯỪỨỬỮỰỲÝỶỸỴĐ';
    const dst =
        'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd'
        'AAAAAAAAAAAAAAAAAEEEEEEEEEEEIIIIIOOOOOOOOOOOOOOOOOUUUUUUUUUUUYYYYYD';
    final buf = StringBuffer();
    for (int i = 0; i < raw.length; i++) {
      final idx = src.indexOf(raw[i]);
      buf.write(idx >= 0 ? dst[idx] : raw[i]);
    }
    final cleaned = buf
        .toString()
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    return cleaned.isEmpty ? 'BangDiem' : cleaned;
  }

  static Uint8List _buildZipStore(Map<String, List<int>> files) {
    final out = BytesBuilder(copy: false);
    final centralDir = BytesBuilder(copy: false);
    int offset = 0;

    for (final entry in files.entries) {
      final nameBytes = utf8.encode(entry.key);
      final data = Uint8List.fromList(entry.value);
      final crc = _crc32(data);

      final localHeader = ByteData(30);
      localHeader.setUint32(0, 0x04034b50, Endian.little);
      localHeader.setUint16(4, 20, Endian.little);
      localHeader.setUint16(6, 0x0800, Endian.little); // UTF-8 flag
      localHeader.setUint16(8, 0, Endian.little); // Store (no compression)
      localHeader.setUint16(10, 0, Endian.little);
      localHeader.setUint16(12, 0, Endian.little);
      localHeader.setUint32(14, crc, Endian.little);
      localHeader.setUint32(18, data.length, Endian.little);
      localHeader.setUint32(22, data.length, Endian.little);
      localHeader.setUint16(26, nameBytes.length, Endian.little);
      localHeader.setUint16(28, 0, Endian.little);

      out.add(localHeader.buffer.asUint8List());
      out.add(nameBytes);
      out.add(data);

      final cdHeader = ByteData(46);
      cdHeader.setUint32(0, 0x02014b50, Endian.little);
      cdHeader.setUint16(4, 20, Endian.little);
      cdHeader.setUint16(6, 20, Endian.little);
      cdHeader.setUint16(8, 0x0800, Endian.little);
      cdHeader.setUint16(10, 0, Endian.little);
      cdHeader.setUint16(12, 0, Endian.little);
      cdHeader.setUint16(14, 0, Endian.little);
      cdHeader.setUint32(16, crc, Endian.little);
      cdHeader.setUint32(20, data.length, Endian.little);
      cdHeader.setUint32(24, data.length, Endian.little);
      cdHeader.setUint16(28, nameBytes.length, Endian.little);
      cdHeader.setUint16(30, 0, Endian.little);
      cdHeader.setUint16(32, 0, Endian.little);
      cdHeader.setUint16(34, 0, Endian.little);
      cdHeader.setUint16(36, 0, Endian.little);
      cdHeader.setUint32(38, 0, Endian.little);
      cdHeader.setUint32(42, offset, Endian.little);

      centralDir.add(cdHeader.buffer.asUint8List());
      centralDir.add(nameBytes);

      offset += 30 + nameBytes.length + data.length;
    }

    final cdBytes = centralDir.toBytes();
    final eocd = ByteData(22);
    eocd.setUint32(0, 0x06054b50, Endian.little);
    eocd.setUint16(4, 0, Endian.little);
    eocd.setUint16(6, 0, Endian.little);
    eocd.setUint16(8, files.length, Endian.little);
    eocd.setUint16(10, files.length, Endian.little);
    eocd.setUint32(12, cdBytes.length, Endian.little);
    eocd.setUint32(16, offset, Endian.little);
    eocd.setUint16(20, 0, Endian.little);

    out.add(cdBytes);
    out.add(eocd.buffer.asUint8List());
    return out.toBytes();
  }

  static int _crc32(Uint8List bytes) {
    int crc = 0xFFFFFFFF;
    for (final b in bytes) {
      crc ^= b;
      for (int k = 0; k < 8; k++) {
        if ((crc & 1) != 0) {
          crc = (crc >>> 1) ^ 0xEDB88320;
        } else {
          crc = crc >>> 1;
        }
      }
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }
}
