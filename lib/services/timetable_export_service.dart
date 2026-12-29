import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/timetable_builder_models.dart';
import 'gradebook_export_service.dart';

class TimetableExportService {
  static const String _docxMime =
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

  /// Tạo danh sách các bảng xuất (TKB theo Lớp, TKB theo Giáo viên, Bảng PCCM).
  static List<GradeExportSection> buildExportSections({
    required String batchName,
    required List<TkbClassItem> classes,
    required List<TkbTeacherItem> teachers,
    required List<TkbAssignment> assignments,
    required TkbSlotConfig slotConfig,
    required List<TkbSlotEntry> entries,
    String activeTerm = 'hk1',
    bool includeByClass = true,
    bool includeByTeacher = true,
    bool includePccm = true,
    bool singleSheetFullMatrix = false,
  }) {
    final sections = <GradeExportSection>[];
    final termText = tkbTermLabel(activeTerm);

    // Thu thập các khung (Thứ, Buổi, Tiết) thực tế có dùng
    final activeSlotKeys = <({int day, String session, int period})>[];
    for (int day = 2; day <= 7; day++) {
      final spec = slotConfig.daySpec(day);
      int maxM = spec.morningPeriods;
      for (final v in spec.gradeMorningOverrides.values) {
        if (v > maxM) maxM = v;
      }
      for (int p = 1; p <= maxM; p++) {
        activeSlotKeys.add((day: day, session: 'morning', period: p));
      }
      int maxA = spec.afternoonPeriods;
      for (final v in spec.gradeAfternoonOverrides.values) {
        if (v > maxA) maxA = v;
      }
      for (int p = 1; p <= maxA; p++) {
        activeSlotKeys.add((day: day, session: 'afternoon', period: p));
      }
    }

    // 1. TKB theo Lớp (chia nhóm tối đa 8 lớp / bảng để in PDF & Word sắc nét, không bị bóp chữ)
    if (includeByClass && classes.isNotEmpty) {
      final byClassSlot = <String, TkbSlotEntry>{
        for (final e in entries) '${e.classId}|${e.timeKey}': e,
      };
      final chunkSize = singleSheetFullMatrix ? classes.length : 8;
      for (int start = 0; start < classes.length; start += chunkSize) {
        final chunk = classes.sublist(
          start,
          (start + chunkSize).clamp(0, classes.length).toInt(),
        );
        final headers = <String>[
          'Thứ',
          'Buổi',
          'Tiết',
          ...chunk.map((c) => c.name),
        ];
        final colWeights = <double>[
          0.9,
          0.9,
          0.6,
          ...List<double>.filled(chunk.length, 1.8),
        ];
        final rows = <List<String>>[];
        for (final sl in activeSlotKeys) {
          final tk = '${sl.day}|${sl.session}|${sl.period}';
          final row = <String>[
            tkbDayShort(sl.day),
            sl.session == 'morning' ? 'Sáng' : 'Chiều',
            'T${sl.period}',
          ];
          bool anyCell = false;
          for (final c in chunk) {
            final e = byClassSlot['${c.id}|$tk'];
            if (e != null) {
              anyCell = true;
              final gvShort = tkbTeacherDisplayName(e.teacherId, e.teacherName, teachers);
              row.add(gvShort.isNotEmpty
                  ? '${e.gridSubjectLabel} ($gvShort)'
                  : e.gridSubjectLabel);
            } else {
              row.add('');
            }
          }
          if (anyCell) rows.add(row);
        }
        final partIdx = (start ~/ chunkSize) + 1;
        final suffix = classes.length > chunkSize ? ' (P$partIdx)' : '';
        sections.add(GradeExportSection(
          sheetTabName: singleSheetFullMatrix
              ? 'TKB_Lop_ToanTruong'
              : 'TKB_Lop$partIdx',
          title: singleSheetFullMatrix
              ? 'THỜI KHÓA BIỂU LỚP TOÀN TRƯỜNG'
              : 'THỜI KHÓA BIỂU THEO LỚP$suffix',
          subtitle: '$batchName • $termText • Tổng ${chunk.length} lớp',
          headers: headers,
          colWeights: colWeights,
          numericCols: const {0, 1, 2},
          rows: rows,
          footer: 'Xuất tự động từ VnEdu Tools - DNT',
          mergeVerticalCols: const [0, 1],
        ));
      }
    }

    // 2. TKB theo Giáo viên (nhóm 8 GV / bảng)
    if (includeByTeacher && teachers.isNotEmpty) {
      final usedTeacherIds = entries
          .map((e) => e.teacherId)
          .where((id) => id.isNotEmpty)
          .toSet();
      final activeTeachers = teachers
          .where((t) => usedTeacherIds.contains(t.id))
          .toList();
      final listT = activeTeachers.isNotEmpty ? activeTeachers : teachers;
      final byTeacherSlot = <String, TkbSlotEntry>{
        for (final e in entries)
          if (e.teacherId.isNotEmpty) '${e.teacherId}|${e.timeKey}': e,
      };
      final chunkSize = singleSheetFullMatrix ? listT.length : 8;
      for (int start = 0; start < listT.length; start += chunkSize) {
        final chunk = listT.sublist(
          start,
          (start + chunkSize).clamp(0, listT.length).toInt(),
        );
        final headers = <String>[
          'Thứ',
          'Buổi',
          'Tiết',
          ...chunk.map((t) => tkbTeacherDisplayName(t.id, t.name, teachers)),
        ];
        final colWeights = <double>[
          0.9,
          0.9,
          0.6,
          ...List<double>.filled(chunk.length, 1.8),
        ];
        final rows = <List<String>>[];
        for (final sl in activeSlotKeys) {
          final tk = '${sl.day}|${sl.session}|${sl.period}';
          final row = <String>[
            tkbDayShort(sl.day),
            sl.session == 'morning' ? 'Sáng' : 'Chiều',
            'T${sl.period}',
          ];
          bool anyCell = false;
          for (final t in chunk) {
            final e = byTeacherSlot['${t.id}|$tk'];
            if (e != null) {
              anyCell = true;
              row.add('${e.className} - ${e.gridSubjectLabel}');
            } else {
              row.add('');
            }
          }
          if (anyCell) rows.add(row);
        }
        final partIdx = (start ~/ chunkSize) + 1;
        final suffix = listT.length > chunkSize ? ' (P$partIdx)' : '';
        sections.add(GradeExportSection(
          sheetTabName: singleSheetFullMatrix
              ? 'TKB_GV_ToanTruong'
              : 'TKB_GV$partIdx',
          title: singleSheetFullMatrix
              ? 'THỜI KHÓA BIỂU GIÁO VIÊN TOÀN TRƯỜNG'
              : 'THỜI KHÓA BIỂU THEO GIÁO VIÊN$suffix',
          subtitle: '$batchName • $termText • Tổng ${chunk.length} giáo viên',
          headers: headers,
          colWeights: colWeights,
          numericCols: const {0, 1, 2},
          rows: rows,
          footer: 'Xuất tự động từ VnEdu Tools - DNT',
          mergeVerticalCols: const [0, 1],
        ));
      }
    }

    // 3. Bảng Phân công chuyên môn (PCCM)
    if (includePccm && assignments.isNotEmpty) {
      final sortedAssignments = List<TkbAssignment>.from(assignments)
        ..sort((a, b) {
          final cmpT = tkbCleanTeacherName(a.teacherName)
              .toLowerCase()
              .compareTo(tkbCleanTeacherName(b.teacherName).toLowerCase());
          if (cmpT != 0) return cmpT;
          return a.displaySubject
              .toLowerCase()
              .compareTo(b.displaySubject.toLowerCase());
        });
      final teacherById = <String, TkbTeacherItem>{
        for (final t in teachers) t.id: t,
      };
      final teacherTotals = <String, int>{};
      for (final a in sortedAssignments) {
        final resolved = a.resolveClasses(classes);
        final pTerm = a.effectivePeriodsForTerm(activeTerm);
        final add = pTerm * (resolved.isNotEmpty ? resolved.length : 1);
        teacherTotals[a.teacherId] = (teacherTotals[a.teacherId] ?? 0) + add;
      }
      final rows = <List<String>>[];
      int stt = 1;
      for (final a in sortedAssignments) {
        final resolved = a.resolveClasses(classes);
        final classNames = resolved.isNotEmpty
            ? resolved.map((c) => c.name).join(', ')
            : (a.grade.isNotEmpty ? 'Cả khối ${a.grade}' : 'Toàn trường');
        final pTerm = a.effectivePeriodsForTerm(activeTerm);
        final totalPeriods = pTerm *
            (resolved.isNotEmpty ? resolved.length : 1);
        final extra = <String>[];
        final tObj = teacherById[a.teacherId];
        if (tObj != null) {
          if (tObj.isPlaceholder) {
            extra.add('Chờ GV / Thỉnh giảng');
          } else {
            final tSum = teacherTotals[a.teacherId] ?? 0;
            final norm = tkbComputeTeacherNorm(
              teacher: tObj,
              classes: classes,
              assignments: sortedAssignments,
              activeTerm: activeTerm,
            );
            final std = norm.standardPeriods;
            if (norm.isMultiLevel) {
              extra.add('Liên cấp (${norm.multiLevelDetail})');
            }
            if (tSum > norm.legalMaxPeriods) {
              extra.add('Vượt trần +50% TT05 ($tSum/${std}t)');
            } else if (tSum > std) {
              extra.add('Tăng giờ +${tSum - std}t ($tSum/${std}t ${tkbSchoolLevelShort(norm.effectiveLevel)})');
            }
          }
        }
        if (a.termSummaryLabel.isNotEmpty) extra.add(a.termSummaryLabel);
        if (a.doublePeriodCount > 0) extra.add('${a.doublePeriodCount} cặp tiết đôi');
        if (a.roomGroup.isNotEmpty) extra.add(a.roomGroup);
        if (a.campus.isNotEmpty) extra.add(a.campus);
        rows.add([
          '${stt++}',
          tkbCleanTeacherName(a.teacherName),
          a.displaySubject,
          classNames,
          '$pTerm',
          '$totalPeriods',
          extra.join(' • '),
        ]);
      }
      sections.add(GradeExportSection(
        sheetTabName: 'PCCM',
        title: 'BẢNG PHÂN CÔNG CHUYÊN MÔN (PCCM)',
        subtitle: '$batchName • $termText • ${assignments.length} mục phân công',
        headers: const [
          'STT',
          'Giáo viên',
          'Môn học',
          'Lớp dạy',
          'Tiết/lớp',
          'Tổng tiết',
          'Ghi chú / Ràng buộc',
        ],
        colWeights: const [0.6, 2.3, 1.8, 2.4, 0.9, 1.0, 2.2],
        numericCols: const {0, 4, 5},
        rows: rows,
        footer: 'Xuất tự động từ VnEdu Tools - DNT',
        mergeVerticalCols: const [1],
      ));
    }

    return sections;
  }

  static String _shortTeacherName(String full) {
    final parts = full.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (parts.length <= 2) return full.trim();
    return '${parts[parts.length - 2]} ${parts.last}';
  }

  static Future<String> exportExcel({
    required String batchName,
    required List<GradeExportSection> sections,
  }) async {
    return GradebookExportService.exportXlsxAndShare(
      sections: sections,
      baseFileName: _safeFileName('TKB_$batchName'),
      shareSubject: 'Thời khóa biểu Excel - $batchName',
    );
  }

  static Future<String> exportPdf({
    required String batchName,
    required List<GradeExportSection> sections,
  }) async {
    return GradebookExportService.exportPdfAndShare(
      sections: sections,
      baseFileName: _safeFileName('TKB_$batchName'),
      shareSubject: 'Thời khóa biểu PDF - $batchName',
    );
  }

  /// Xuất file Microsoft Word (.docx) khổ ngang A4 thuần Dart gồm đầy đủ các bảng TKB & PCCM.
  static Future<String> exportWord({
    required String batchName,
    required List<GradeExportSection> sections,
  }) async {
    final bytes = _buildLandscapeDocxBytes(
      docTitle: 'THỜI KHÓA BIỂU — $batchName',
      sections: sections,
    );
    final dir = await getTemporaryDirectory();
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    final file = File('${dir.path}/${_safeFileName('TKB_$batchName')}_$stamp.docx');
    await file.writeAsBytes(bytes, flush: true);

    await Share.shareXFiles(
      [XFile(file.path, mimeType: _docxMime)],
      text: 'Thời khóa biểu Word - $batchName',
    );
    return file.path;
  }

  static String _safeFileName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    return cleaned.isEmpty ? 'ThoiKhoaBieu' : cleaned;
  }

  static String _xmlEscape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static Uint8List _buildLandscapeDocxBytes({
    required String docTitle,
    required List<GradeExportSection> sections,
  }) {
    final body = StringBuffer();
    body.writeln(
      '<w:p><w:pPr><w:jc w:val="center"/><w:spacing w:after="120"/></w:pPr>'
      '<w:r><w:rPr><w:b/><w:sz w:val="28"/><w:color w:val="0F172A"/></w:rPr>'
      '<w:t>${_xmlEscape(docTitle)}</w:t></w:r></w:p>',
    );

    for (int sIdx = 0; sIdx < sections.length; sIdx++) {
      final sec = sections[sIdx];
      if (sIdx > 0) {
        body.writeln('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
      }
      body.writeln(
        '<w:p><w:pPr><w:spacing w:before="80" w:after="40"/></w:pPr>'
        '<w:r><w:rPr><w:b/><w:sz w:val="22"/><w:color w:val="0369A1"/></w:rPr>'
        '<w:t>${_xmlEscape(sec.title)}</w:t></w:r></w:p>',
      );
      if (sec.subtitle.isNotEmpty) {
        body.writeln(
          '<w:p><w:pPr><w:spacing w:after="80"/></w:pPr>'
          '<w:r><w:rPr><w:i/><w:sz w:val="18"/><w:color w:val="475569"/></w:rPr>'
          '<w:t>${_xmlEscape(sec.subtitle)}</w:t></w:r></w:p>',
        );
      }

      body.writeln(
        '<w:tbl><w:tblPr>'
        '<w:tblW w:w="15200" w:type="dxa"/>'
        '<w:tblBorders>'
        '<w:top w:val="single" w:sz="4" w:space="0" w:color="94A3B8"/>'
        '<w:left w:val="single" w:sz="4" w:space="0" w:color="94A3B8"/>'
        '<w:bottom w:val="single" w:sz="4" w:space="0" w:color="94A3B8"/>'
        '<w:right w:val="single" w:sz="4" w:space="0" w:color="94A3B8"/>'
        '<w:insideH w:val="single" w:sz="4" w:space="0" w:color="CBD5E1"/>'
        '<w:insideV w:val="single" w:sz="4" w:space="0" w:color="CBD5E1"/>'
        '</w:tblBorders>'
        '</w:tblPr>',
      );

      final colCount = sec.headers.length;
      final weights = List<double>.generate(
        colCount,
        (i) => (i < sec.colWeights.length && sec.colWeights[i] > 0)
            ? sec.colWeights[i]
            : 1.0,
      );
      final sumW = weights.fold<double>(0.0, (a, b) => a + b);
      final colTwips = weights
          .map((w) => (15200.0 * w / (sumW > 0 ? sumW : 1.0)).round().clamp(520, 6000).toInt())
          .toList();

      final mergeCols = sec.mergeVerticalCols
          .where((c) => c >= 0 && c < colCount)
          .toList();
      final mergeColOrder = <int, int>{
        for (int k = 0; k < mergeCols.length; k++) mergeCols[k]: k,
      };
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

      // Header row
      body.write('<w:tr><w:trPr><w:tblHeader/></w:trPr>');
      for (int cIdx = 0; cIdx < colCount; cIdx++) {
        final h = sec.headers[cIdx];
        final cw = colTwips[cIdx];
        body.write(
          '<w:tc><w:tcPr><w:tcW w:w="$cw" w:type="dxa"/>'
          '<w:vAlign w:val="center"/>'
          '<w:shd w:val="clear" w:color="auto" w:fill="E0F2FE"/>'
          '<w:tcMar><w:top w:w="60" w:type="dxa"/><w:bottom w:w="60" w:type="dxa"/>'
          '<w:left w:w="70" w:type="dxa"/><w:right w:w="70" w:type="dxa"/></w:tcMar></w:tcPr>'
          '<w:p><w:pPr><w:jc w:val="center"/></w:pPr>'
          '<w:r><w:rPr><w:b/><w:sz w:val="18"/><w:color w:val="0F172A"/></w:rPr>'
          '<w:t>${_xmlEscape(h)}</w:t></w:r></w:p></w:tc>',
        );
      }
      body.writeln('</w:tr>');

      // Data rows (có hỗ trợ gộp ô theo chiều dọc <w:vMerge>)
      for (int rIdx = 0; rIdx < sec.rows.length; rIdx++) {
        final row = sec.rows[rIdx];
        final rowFill = rIdx.isOdd ? 'F8FAFC' : 'FFFFFF';
        body.write('<w:tr>');
        for (int cIdx = 0; cIdx < colCount; cIdx++) {
          final val = cIdx < row.length ? row[cIdx].trim() : '';
          final jc = sec.numericCols.contains(cIdx) ? 'center' : 'left';
          final cw = colTwips[cIdx];
          final mergeOrder = mergeColOrder[cIdx];
          String vMergeXml = '';
          bool isContinuation = false;
          bool isMergedCol = mergeOrder != null;
          if (isMergedCol && val.isNotEmpty) {
            final continuesPrev = rIdx > 0 && sameHierarchy(rIdx - 1, rIdx, mergeOrder);
            final continuesNext = rIdx + 1 < sec.rows.length && sameHierarchy(rIdx, rIdx + 1, mergeOrder);
            if (continuesPrev) {
              vMergeXml = '<w:vMerge/>';
              isContinuation = true;
            } else if (continuesNext) {
              vMergeXml = '<w:vMerge w:val="restart"/>';
            }
          }
          final fill = isMergedCol
              ? (mergeOrder == 0 && mergeCols.length > 1 ? 'EFF6FF' : 'F1F5F9')
              : rowFill;
          final rPr = isMergedCol
              ? '<w:rPr><w:b/><w:sz w:val="17"/><w:color w:val="0F172A"/></w:rPr>'
              : '<w:rPr><w:sz w:val="17"/></w:rPr>';
          final cellParagraph = isContinuation
              ? '<w:p/>'
              : '<w:p><w:pPr><w:jc w:val="$jc"/></w:pPr><w:r>$rPr<w:t>${_xmlEscape(val)}</w:t></w:r></w:p>';
          body.write(
            '<w:tc><w:tcPr><w:tcW w:w="$cw" w:type="dxa"/>'
            '$vMergeXml<w:vAlign w:val="center"/>'
            '<w:shd w:val="clear" w:color="auto" w:fill="$fill"/>'
            '<w:tcMar><w:top w:w="45" w:type="dxa"/><w:bottom w:w="45" w:type="dxa"/>'
            '<w:left w:w="70" w:type="dxa"/><w:right w:w="70" w:type="dxa"/></w:tcMar></w:tcPr>'
            '$cellParagraph</w:tc>',
          );
        }
        body.writeln('</w:tr>');
      }
      body.writeln('</w:tbl>');
    }

    // A4 Landscape sectPr (16838 x 11906 twips)
    body.writeln(
      '<w:sectPr>'
      '<w:pgSz w:w="16838" w:h="11906" w:orient="landscape"/>'
      '<w:pgMar w:top="720" w:right="720" w:bottom="720" w:left="720"/>'
      '</w:sectPr>',
    );

    final documentXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:body>${body.toString()}</w:body></w:document>';

    const contentTypesXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
        '</Types>';

    const relsXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
        '</Relationships>';

    return _buildZipBytes({
      '[Content_Types].xml': utf8.encode(contentTypesXml),
      '_rels/.rels': utf8.encode(relsXml),
      'word/document.xml': utf8.encode(documentXml),
    });
  }

  /// Tạo file ZIP chuẩn (store method + CRC32) thuần Dart cho .docx.
  static Uint8List _buildZipBytes(Map<String, List<int>> files) {
    final out = BytesBuilder();
    final central = BytesBuilder();
    int offset = 0;

    for (final entry in files.entries) {
      final nameBytes = utf8.encode(entry.key);
      final data = Uint8List.fromList(entry.value);
      final crc = _crc32(data);

      final lh = ByteData(30);
      lh.setUint32(0, 0x04034b50, Endian.little);
      lh.setUint16(4, 20, Endian.little);
      lh.setUint16(6, 0x0800, Endian.little); // UTF-8
      lh.setUint16(8, 0, Endian.little); // Store
      lh.setUint16(10, 0, Endian.little);
      lh.setUint16(12, 0, Endian.little);
      lh.setUint32(14, crc, Endian.little);
      lh.setUint32(18, data.length, Endian.little);
      lh.setUint32(22, data.length, Endian.little);
      lh.setUint16(26, nameBytes.length, Endian.little);
      lh.setUint16(28, 0, Endian.little);

      out.add(lh.buffer.asUint8List());
      out.add(nameBytes);
      out.add(data);

      final ch = ByteData(46);
      ch.setUint32(0, 0x02014b50, Endian.little);
      ch.setUint16(4, 20, Endian.little);
      ch.setUint16(6, 20, Endian.little);
      ch.setUint16(8, 0x0800, Endian.little);
      ch.setUint16(10, 0, Endian.little);
      ch.setUint16(12, 0, Endian.little);
      ch.setUint16(14, 0, Endian.little);
      ch.setUint32(16, crc, Endian.little);
      ch.setUint32(20, data.length, Endian.little);
      ch.setUint32(24, data.length, Endian.little);
      ch.setUint16(28, nameBytes.length, Endian.little);
      ch.setUint16(30, 0, Endian.little);
      ch.setUint16(32, 0, Endian.little);
      ch.setUint16(34, 0, Endian.little);
      ch.setUint16(36, 0, Endian.little);
      ch.setUint32(38, 0, Endian.little);
      ch.setUint32(42, offset, Endian.little);

      central.add(ch.buffer.asUint8List());
      central.add(nameBytes);

      offset += 30 + nameBytes.length + data.length;
    }

    final centralBytes = central.toBytes();
    out.add(centralBytes);

    final eocd = ByteData(22);
    eocd.setUint32(0, 0x06054b50, Endian.little);
    eocd.setUint16(4, 0, Endian.little);
    eocd.setUint16(6, 0, Endian.little);
    eocd.setUint16(8, files.length, Endian.little);
    eocd.setUint16(10, files.length, Endian.little);
    eocd.setUint32(12, centralBytes.length, Endian.little);
    eocd.setUint32(16, offset, Endian.little);
    eocd.setUint16(20, 0, Endian.little);
    out.add(eocd.buffer.asUint8List());

    return out.toBytes();
  }

  static int _crc32(Uint8List bytes) {
    int crc = 0xFFFFFFFF;
    for (final b in bytes) {
      crc ^= b;
      for (int i = 0; i < 8; i++) {
        if ((crc & 1) != 0) {
          crc = (crc >>> 1) ^ 0xEDB88320;
        } else {
          crc = crc >>> 1;
        }
      }
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  /// Tạo văn bản TKB theo Lớp gọn đẹp để dán gửi nhóm Zalo lớp / phụ huynh.
  static String formatZaloScheduleForClass({
    required String batchName,
    required TkbClassItem cls,
    required List<TkbTeacherItem> teachers,
    required List<TkbSlotEntry> entries,
    String activeTerm = 'hk1',
  }) {
    final classEntries = entries.where((e) => e.classId == cls.id).toList();
    final sb = StringBuffer();
    sb.writeln('📅 THỜI KHÓA BIỂU LỚP ${cls.name.toUpperCase()}');
    sb.writeln('📌 $batchName • ${tkbTermLabel(activeTerm)}');
    if (cls.homeroomTeacherName.isNotEmpty) {
      sb.writeln('👩‍🏫 GVCN: ${tkbCleanTeacherName(cls.homeroomTeacherName)}');
    }
    sb.writeln('');
    for (int d = 2; d <= 7; d++) {
      final morning = classEntries
          .where((e) => e.day == d && e.session == 'morning')
          .toList()
        ..sort((a, b) => a.period.compareTo(b.period));
      final afternoon = classEntries
          .where((e) => e.day == d && e.session == 'afternoon')
          .toList()
        ..sort((a, b) => a.period.compareTo(b.period));
      if (morning.isEmpty && afternoon.isEmpty) continue;
      sb.writeln('▸ ${tkbDayLabel(d)}:');
      if (morning.isNotEmpty) {
        final items = morning.map((e) {
          final gv = tkbTeacherDisplayName(e.teacherId, e.teacherName, teachers);
          return gv.isNotEmpty
              ? 'T${e.period}: ${e.gridSubjectLabel} ($gv)'
              : 'T${e.period}: ${e.gridSubjectLabel}';
        }).join(' | ');
        sb.writeln('  ☀️ Sáng: $items');
      }
      if (afternoon.isNotEmpty) {
        final items = afternoon.map((e) {
          final gv = tkbTeacherDisplayName(e.teacherId, e.teacherName, teachers);
          return gv.isNotEmpty
              ? 'T${e.period}: ${e.gridSubjectLabel} ($gv)'
              : 'T${e.period}: ${e.gridSubjectLabel}';
        }).join(' | ');
        sb.writeln('  🌤️ Chiều: $items');
      }
    }
    return sb.toString().trim();
  }

  /// Tạo văn bản TKB theo Giáo viên gọn đẹp để gửi Zalo cá nhân.
  static String formatZaloScheduleForTeacher({
    required String batchName,
    required TkbTeacherItem teacher,
    required List<TkbSlotEntry> entries,
    String activeTerm = 'hk1',
  }) {
    final tEntries = entries.where((e) => e.teacherId == teacher.id).toList();
    final sb = StringBuffer();
    sb.writeln('📅 THỜI KHÓA BIỂU GV: ${tkbCleanTeacherName(teacher.name).toUpperCase()}');
    sb.writeln('📌 $batchName • ${tkbTermLabel(activeTerm)} • Tổng ${tEntries.length} tiết/tuần');
    sb.writeln('');
    for (int d = 2; d <= 7; d++) {
      final morning = tEntries
          .where((e) => e.day == d && e.session == 'morning')
          .toList()
        ..sort((a, b) => a.period.compareTo(b.period));
      final afternoon = tEntries
          .where((e) => e.day == d && e.session == 'afternoon')
          .toList()
        ..sort((a, b) => a.period.compareTo(b.period));
      if (morning.isEmpty && afternoon.isEmpty) continue;
      sb.writeln('▸ ${tkbDayLabel(d)}:');
      if (morning.isNotEmpty) {
        final items = morning
            .map((e) => 'T${e.period}: ${e.className} (${e.gridSubjectLabel})')
            .join(' | ');
        sb.writeln('  ☀️ Sáng: $items');
      }
      if (afternoon.isNotEmpty) {
        final items = afternoon
            .map((e) => 'T${e.period}: ${e.className} (${e.gridSubjectLabel})')
            .join(' | ');
        sb.writeln('  🌤️ Chiều: $items');
      }
    }
    return sb.toString().trim();
  }
}
