import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/report_builder_models.dart';

/// Xuất văn bản hành chính định dạng Microsoft Word (.docx) đúng 100% thể thức
/// Nghị định 30/2020/NĐ-CP (Khổ A4 dọc 210x297mm; Lề Trên 20mm, Dưới 20mm,
/// Trái 30mm, Phải 20mm; Phông Times New Roman Unicode; đánh số trang từ trang 2
/// canh giữa lề trên).
class ReportDocxExportService {
  static const String _docxMime =
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

  /// Xuất file Word (.docx) chuẩn Nghị định 30/2020/NĐ-CP và mở chia sẻ
  static Future<String> exportReportDocx(SavedReportDraft draft) async {
    final bytes = buildDecree30DocxBytes(draft);
    final dir = await getTemporaryDirectory();
    final safe = _safeFileName(
      draft.header.extractTitle.isNotEmpty
          ? '${draft.header.titleType}_${draft.header.extractTitle}'
          : draft.name,
    );
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final path = '${dir.path}/${safe}_$stamp.docx';
    final file = File(path);
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: _docxMime)],
      subject: '${draft.header.titleType} - ${draft.header.extractTitle}',
    );
    return path;
  }

  /// Định dạng văn bản thuần sạch đẹp để sao chép dán nhanh vào Zalo / Email
  static String formatPlainText(SavedReportDraft draft) {
    final h = draft.header;
    final sb = StringBuffer();
    if (h.governingOrg.trim().isNotEmpty) {
      sb.writeln(h.governingOrg.trim().toUpperCase());
    }
    sb.writeln(h.issuingOrg.trim().toUpperCase());
    if (h.formattedNumberLine.trim().isNotEmpty) {
      sb.writeln(h.formattedNumberLine);
    }
    sb.writeln('CỘNG HÒA XÃ HỘI CHỦ NGHĨA VIỆT NAM');
    sb.writeln('Độc lập - Tự do - Hạnh phúc');
    sb.writeln(h.formattedDateLine);
    sb.writeln('');
    sb.writeln(h.titleType.trim().toUpperCase());
    if (h.extractTitle.trim().isNotEmpty) {
      sb.writeln(h.extractTitle.trim());
    }
    sb.writeln('');
    final kg = h.kinhGui.where((e) => e.trim().isNotEmpty).toList();
    if (kg.length == 1) {
      sb.writeln('Kính gửi: ${kg.first.trim()}.');
    } else if (kg.length > 1) {
      sb.writeln('Kính gửi:');
      for (int i = 0; i < kg.length; i++) {
        final punct = i == kg.length - 1 ? '.' : ';';
        sb.writeln('  - ${kg[i].trim()}$punct');
      }
    }
    sb.writeln('');
    if (draft.openingParagraph.trim().isNotEmpty) {
      sb.writeln(draft.openingParagraph.trim());
      sb.writeln('');
    }
    for (final sec in draft.sections) {
      if (!sec.included) continue;
      sb.writeln(sec.heading.trim());
      if (sec.body.trim().isNotEmpty) {
        sb.writeln(sec.body.trim());
      }
      for (final tbl in sec.tables) {
        if (tbl.title.trim().isNotEmpty) {
          sb.writeln('[${tbl.title.trim()}]');
        }
        sb.writeln(tbl.headers.join(' | '));
        for (final row in tbl.rows) {
          sb.writeln(row.join(' | '));
        }
        if (tbl.footnote.trim().isNotEmpty) {
          sb.writeln('(${tbl.footnote.trim()})');
        }
      }
      sb.writeln('');
    }
    if (draft.closingParagraph.trim().isNotEmpty) {
      sb.writeln(draft.closingParagraph.trim());
      sb.writeln('');
    }
    sb.writeln('${h.signerAuthority.toUpperCase()}');
    if (h.signerName.trim().isNotEmpty) {
      sb.writeln('(Đã ký) ${h.signerName.trim()}');
    }
    return sb.toString().trim();
  }

  /// Tạo byte mảng file .docx chuẩn OOXML + Nghị định 30/2020/NĐ-CP
  static Uint8List buildDecree30DocxBytes(SavedReportDraft draft) {
    final h = draft.header;
    // Khổ A4 dọc: 210mm x 297mm = 11906 x 16838 twips
    // Lề chuẩn NĐ 30/2020: Trái 30mm (1701), Phải 20mm (1134), Trên 20mm (1134), Dưới 20mm (1134)
    // Vùng nội dung ngang: 11906 - 1701 - 1134 = 9071 twips
    const int contentWidth = 9071;
    const int leftHeaderW = 4080; // ~45% (đủ rộng cho Tên trường + Tên tổ gọn đúng 2 dòng)
    const int rightHeaderW = contentWidth - leftHeaderW; // ~55% (đủ rộng cho Quốc hiệu 12pt 1 dòng)

    final body = StringBuffer();

    // === 1. BẢNG TIÊU ĐỀ HÀNH CHÍNH (2 CỘT KHÔNG VIỀN) ===
    body.writeln('<w:tbl>');
    body.writeln('<w:tblPr>');
    body.writeln('<w:tblW w:w="$contentWidth" w:type="dxa"/>');
    body.writeln('<w:tblBorders>'
        '<w:top w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:left w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:bottom w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:right w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:insideH w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:insideV w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '</w:tblBorders>');
    body.writeln('<w:tblCellMar>'
        '<w:top w:w="0" w:type="dxa"/><w:bottom w:w="0" w:type="dxa"/>'
        '<w:left w:w="40" w:type="dxa"/><w:right w:w="40" w:type="dxa"/>'
        '</w:tblCellMar>');
    body.writeln('</w:tblPr>');
    body.writeln('<w:tblGrid><w:gridCol w:w="$leftHeaderW"/><w:gridCol w:w="$rightHeaderW"/></w:tblGrid>');

    // Hàng 1: Cơ quan chủ quản + Cơ quan ban hành | Quốc hiệu + Tiêu ngữ
    body.writeln('<w:tr>');
    body.writeln('<w:tc><w:tcPr><w:tcW w:w="$leftHeaderW" w:type="dxa"/></w:tcPr>');
    if (h.governingOrg.trim().isNotEmpty) {
      body.writeln(_p(
        h.governingOrg.trim().toUpperCase(),
        sizeHalfPt: 24, // 12pt
        align: 'center',
        spaceAfter: 20,
      ));
    }
    body.writeln(_p(
      h.issuingOrg.trim().toUpperCase(),
      sizeHalfPt: 24, // 12pt đậm
      bold: true,
      align: 'center',
      spaceAfter: 20,
    ));
    // Đường kẻ ngang 1/3 - 1/2 dưới tên cơ quan ban hành
    body.writeln(_p(
      '──────────',
      sizeHalfPt: 20,
      align: 'center',
      spaceBefore: 0,
      spaceAfter: 80,
    ));
    if (h.formattedNumberLine.trim().isNotEmpty) {
      body.writeln(_p(
        h.formattedNumberLine,
        sizeHalfPt: 26, // 13pt
        align: 'center',
        spaceAfter: 40,
      ));
    }
    body.writeln('</w:tc>');

    body.writeln('<w:tc><w:tcPr><w:tcW w:w="$rightHeaderW" w:type="dxa"/></w:tcPr>');
    body.writeln(_p(
      'CỘNG HÒA XÃ HỘI CHỦ NGHĨA VIỆT NAM',
      sizeHalfPt: 24, // 12pt đậm — khớp đúng 1 dòng ngang hàng với Tên trường bên trái
      bold: true,
      align: 'center',
      spaceAfter: 20,
    ));
    body.writeln(_p(
      'Độc lập - Tự do - Hạnh phúc',
      sizeHalfPt: 26, // 13pt đậm — khớp đúng dòng 2 ngang hàng với Tên tổ bên trái
      bold: true,
      align: 'center',
      spaceAfter: 20,
    ));
    body.writeln(_p(
      '────────────────────',
      sizeHalfPt: 20,
      align: 'center',
      spaceBefore: 0,
      spaceAfter: 80,
    ));
    body.writeln(_p(
      h.formattedDateLine,
      sizeHalfPt: 26, // 13pt nghiêng
      italic: true,
      align: 'center',
      spaceAfter: 40,
    ));
    body.writeln('</w:tc>');
    body.writeln('</w:tr>');
    body.writeln('</w:tbl>');

    // === 2. TÊN LOẠI VÀ TRÍCH YẾU NỘI DUNG (Ô 5a) ===
    body.writeln(_p(
      h.titleType.trim().toUpperCase(),
      sizeHalfPt: 28, // 14pt đậm
      bold: true,
      align: 'center',
      spaceBefore: 240,
      spaceAfter: 60,
    ));
    if (h.extractTitle.trim().isNotEmpty) {
      body.writeln(_p(
        h.extractTitle.trim(),
        sizeHalfPt: 28, // 14pt đậm
        bold: true,
        align: 'center',
        spaceBefore: 0,
        spaceAfter: 40,
      ));
    }
    body.writeln(_p(
      '──────────────',
      sizeHalfPt: 20,
      align: 'center',
      spaceBefore: 0,
      spaceAfter: 180,
    ));

    // === 3. KÍNH GỬI (Ô 9a) ===
    final kgList = h.kinhGui.where((e) => e.trim().isNotEmpty).toList();
    if (kgList.length == 1) {
      body.writeln(_p(
        'Kính gửi: ${kgList.first.trim()}.',
        sizeHalfPt: 28,
        align: 'center',
        spaceAfter: 160,
      ));
    } else if (kgList.length > 1) {
      body.writeln(_p(
        'Kính gửi:',
        sizeHalfPt: 28,
        align: 'left',
        leftIndent: 1440,
        spaceAfter: 40,
      ));
      for (int i = 0; i < kgList.length; i++) {
        final punct = i == kgList.length - 1 ? '.' : ';';
        body.writeln(_p(
          '- ${kgList[i].trim()}$punct',
          sizeHalfPt: 28,
          align: 'left',
          leftIndent: 2160,
          spaceAfter: i == kgList.length - 1 ? 160 : 40,
        ));
      }
    }

    // === 4. ĐOẠN MỞ ĐẦU ===
    if (draft.openingParagraph.trim().isNotEmpty) {
      for (final para in draft.openingParagraph.trim().split('\n')) {
        final t = para.trim();
        if (t.isEmpty) continue;
        body.writeln(_p(
          t,
          sizeHalfPt: 28,
          align: 'both',
          firstLineIndent: 720, // 1.27cm chuẩn NĐ 30
          spaceAfter: 100,
          lineSpacing: 300,
        ));
      }
    }

    // === 5. CÁC MỤC NỘI DUNG & BẢNG SỐ LIỆU ===
    for (final sec in draft.sections) {
      if (!sec.included) continue;
      if (sec.heading.trim().isNotEmpty) {
        body.writeln(_p(
          sec.heading.trim(),
          sizeHalfPt: 28,
          bold: true,
          align: 'left',
          firstLineIndent: 720,
          spaceBefore: 140,
          spaceAfter: 80,
          keepNext: true,
        ));
      }
      if (sec.body.trim().isNotEmpty) {
        for (final line in sec.body.split('\n')) {
          final t = line.trim();
          if (t.isEmpty) continue;
          final isSubHeading = RegExp(r'^\d+\.\s+\S').hasMatch(t) && t.length < 110;
          body.writeln(_p(
            t,
            sizeHalfPt: 28,
            bold: isSubHeading,
            align: 'both',
            firstLineIndent: 720,
            spaceBefore: isSubHeading ? 80 : 0,
            spaceAfter: 80,
            lineSpacing: 300,
          ));
        }
      }
      for (final tbl in sec.tables) {
        body.writeln(_buildWordTable(tbl, contentWidth));
      }
    }

    // === 6. ĐOẠN KẾT ===
    if (draft.closingParagraph.trim().isNotEmpty) {
      for (final line in draft.closingParagraph.trim().split('\n')) {
        final t = line.trim();
        if (t.isEmpty) continue;
        body.writeln(_p(
          t,
          sizeHalfPt: 28,
          align: 'both',
          firstLineIndent: 720,
          spaceBefore: 100,
          spaceAfter: 180,
          lineSpacing: 300,
        ));
      }
    }

    // === 7. BẢNG NƠI NHẬN & QUYỀN HẠN / CHỮ KÝ (2 CỘT KHÔNG VIỀN) ===
    const int leftSignW = 4535;
    const int rightSignW = contentWidth - leftSignW;
    body.writeln('<w:tbl>');
    body.writeln('<w:tblPr>');
    body.writeln('<w:tblW w:w="$contentWidth" w:type="dxa"/>');
    body.writeln('<w:tblBorders>'
        '<w:top w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:left w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:bottom w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:right w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:insideH w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:insideV w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '</w:tblBorders>');
    body.writeln('</w:tblPr>');
    body.writeln('<w:tblGrid><w:gridCol w:w="$leftSignW"/><w:gridCol w:w="$rightSignW"/></w:tblGrid>');
    body.writeln('<w:tr><w:trPr><w:cantSplit/></w:trPr>');

    // Cột trái: Nơi nhận (12pt đậm nghiêng; mục 11pt đứng)
    body.writeln('<w:tc><w:tcPr><w:tcW w:w="$leftSignW" w:type="dxa"/></w:tcPr>');
    body.writeln(_p(
      'Nơi nhận:',
      sizeHalfPt: 24, // 12pt
      bold: true,
      italic: true,
      align: 'left',
      spaceAfter: 40,
    ));
    final nnList = h.noiNhan.where((e) => e.trim().isNotEmpty).toList();
    if (nnList.isEmpty) {
      nnList.add('Lưu: VT');
    }
    for (int i = 0; i < nnList.length; i++) {
      var item = nnList[i].trim();
      if (item.startsWith('-')) item = item.substring(1).trim();
      if (item.endsWith(';') || item.endsWith('.')) {
        item = item.substring(0, item.length - 1).trim();
      }
      final punct = i == nnList.length - 1 ? '.' : ';';
      body.writeln(_p(
        '- $item$punct',
        sizeHalfPt: 22, // 11pt
        align: 'left',
        spaceAfter: 20,
      ));
    }
    body.writeln('</w:tc>');

    // Cột phải: Chức vụ (14pt đậm) + khoảng trống ký + Họ tên (14pt đậm)
    body.writeln('<w:tc><w:tcPr><w:tcW w:w="$rightSignW" w:type="dxa"/></w:tcPr>');
    final authLines = h.signerAuthority.trim().isEmpty
        ? ['HIỆU TRƯỞNG']
        : h.signerAuthority.trim().split('\n');
    for (final al in authLines) {
      body.writeln(_p(
        al.trim().toUpperCase(),
        sizeHalfPt: 28, // 14pt đậm
        bold: true,
        align: 'center',
        spaceAfter: 20,
      ));
    }
    // Khoảng trống ký tên & đóng dấu (~4 dòng)
    body.writeln(_p('', sizeHalfPt: 28, align: 'center', spaceBefore: 640, spaceAfter: 60));
    body.writeln(_p(
      h.signerName.trim().isEmpty ? '..........................' : h.signerName.trim(),
      sizeHalfPt: 28, // 14pt đậm
      bold: true,
      align: 'center',
      spaceAfter: 40,
    ));
    body.writeln('</w:tc>');
    body.writeln('</w:tr>');
    body.writeln('</w:tbl>');

    // === 8. CẤU HÌNH TRANG A4 DỌC & SỐ TRANG TỪ TRANG 2 ===
    body.writeln('<w:sectPr>');
    body.writeln('<w:headerReference w:type="first" r:id="rId1"/>');
    body.writeln('<w:headerReference w:type="default" r:id="rId2"/>');
    body.writeln('<w:pgSz w:w="11906" w:h="16838"/>');
    body.writeln('<w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1701" w:header="567" w:footer="567" w:gutter="0"/>');
    body.writeln('<w:titlePg/>'); // Không hiển thị số trang ở trang 1 theo NĐ 30/2020
    body.writeln('</w:sectPr>');

    final documentXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<w:body>$body</w:body></w:document>';

    // Header trang 1 (rỗng)
    const header1Xml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:p/></w:hdr>';

    // Header trang 2 trở đi: số trang canh giữa lề trên, cỡ 13pt (26 half-pt), Times New Roman
    const header2Xml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:p><w:pPr><w:jc w:val="center"/></w:pPr>'
        '<w:r><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:cs="Times New Roman"/>'
        '<w:sz w:val="26"/><w:szCs w:val="26"/></w:rPr><w:fldChar w:fldCharType="begin"/></w:r>'
        '<w:r><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:cs="Times New Roman"/>'
        '<w:sz w:val="26"/><w:szCs w:val="26"/></w:rPr><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r>'
        '<w:r><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:cs="Times New Roman"/>'
        '<w:sz w:val="26"/><w:szCs w:val="26"/></w:rPr><w:fldChar w:fldCharType="end"/></w:r>'
        '</w:p></w:hdr>';

    const contentTypesXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
        '<Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>'
        '<Override PartName="/word/header2.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>'
        '</Types>';

    const rootRelsXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
        '</Relationships>';

    const docRelsXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header" Target="header1.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header" Target="header2.xml"/>'
        '</Relationships>';

    return _buildZipBytes({
      '[Content_Types].xml': utf8.encode(contentTypesXml),
      '_rels/.rels': utf8.encode(rootRelsXml),
      'word/document.xml': utf8.encode(documentXml),
      'word/header1.xml': utf8.encode(header1Xml),
      'word/header2.xml': utf8.encode(header2Xml),
      'word/_rels/document.xml.rels': utf8.encode(docRelsXml),
    });
  }

  static String _buildWordTable(ReportTableData tbl, int totalWidth) {
    final sb = StringBuffer();
    if (tbl.title.trim().isNotEmpty) {
      sb.writeln(_p(
        tbl.title.trim(),
        sizeHalfPt: 26, // 13pt đậm nghiêng
        bold: true,
        italic: true,
        align: 'center',
        spaceBefore: 100,
        spaceAfter: 60,
        keepNext: true,
      ));
    }
    final colCount = tbl.headers.length;
    if (colCount == 0) return sb.toString();

    final weights = tbl.colWeights.length == colCount
        ? tbl.colWeights
        : List<int>.filled(colCount, 10);
    final sumW = weights.fold<int>(0, (a, b) => a + (b <= 0 ? 1 : b));
    final colWidths = [
      for (final w in weights) (totalWidth * (w <= 0 ? 1 : w) / sumW).round(),
    ];

    sb.writeln('<w:tbl>');
    sb.writeln('<w:tblPr>');
    sb.writeln('<w:tblW w:w="$totalWidth" w:type="dxa"/>');
    sb.writeln('<w:tblBorders>'
        '<w:top w:val="single" w:sz="4" w:space="0" w:color="000000"/>'
        '<w:left w:val="single" w:sz="4" w:space="0" w:color="000000"/>'
        '<w:bottom w:val="single" w:sz="4" w:space="0" w:color="000000"/>'
        '<w:right w:val="single" w:sz="4" w:space="0" w:color="000000"/>'
        '<w:insideH w:val="single" w:sz="4" w:space="0" w:color="000000"/>'
        '<w:insideV w:val="single" w:sz="4" w:space="0" w:color="000000"/>'
        '</w:tblBorders>');
    sb.writeln('<w:tblCellMar>'
        '<w:top w:w="60" w:type="dxa"/><w:bottom w:w="60" w:type="dxa"/>'
        '<w:left w:w="80" w:type="dxa"/><w:right w:w="80" w:type="dxa"/>'
        '</w:tblCellMar>');
    sb.writeln('</w:tblPr>');
    sb.writeln('<w:tblGrid>');
    for (final w in colWidths) {
      sb.writeln('<w:gridCol w:w="$w"/>');
    }
    sb.writeln('</w:tblGrid>');

    // Header row (lặp lại khi sang trang)
    sb.writeln('<w:tr><w:trPr><w:tblHeader/><w:cantSplit/></w:trPr>');
    for (int c = 0; c < colCount; c++) {
      sb.writeln('<w:tc><w:tcPr><w:tcW w:w="${colWidths[c]}" w:type="dxa"/>'
          '<w:shd w:val="clear" w:color="auto" w:fill="EFEFEF"/>'
          '<w:vAlign w:val="center"/></w:tcPr>');
      sb.writeln(_p(
        tbl.headers[c],
        sizeHalfPt: 24, // 12pt đậm
        bold: true,
        align: 'center',
        spaceAfter: 0,
      ));
      sb.writeln('</w:tc>');
    }
    sb.writeln('</w:tr>');

    // Data rows
    for (int r = 0; r < tbl.rows.length; r++) {
      final row = tbl.rows[r];
      final isTotalRow = row.length > 1 &&
          row[1].toUpperCase().startsWith('TỔNG');
      sb.writeln('<w:tr><w:trPr><w:cantSplit/></w:trPr>');
      for (int c = 0; c < colCount; c++) {
        final val = c < row.length ? row[c] : '';
        final align = tbl.numericCols.contains(c) ? 'center' : 'left';
        sb.writeln('<w:tc><w:tcPr><w:tcW w:w="${colWidths[c]}" w:type="dxa"/>'
            '${isTotalRow ? '<w:shd w:val="clear" w:color="auto" w:fill="F8F9FA"/>' : ''}'
            '<w:vAlign w:val="center"/></w:tcPr>');
        sb.writeln(_p(
          val,
          sizeHalfPt: 24, // 12pt
          bold: isTotalRow,
          align: align,
          spaceAfter: 0,
        ));
        sb.writeln('</w:tc>');
      }
      sb.writeln('</w:tr>');
    }
    sb.writeln('</w:tbl>');

    if (tbl.footnote.trim().isNotEmpty) {
      sb.writeln(_p(
        tbl.footnote.trim(),
        sizeHalfPt: 22, // 11pt nghiêng
        italic: true,
        align: 'left',
        spaceBefore: 40,
        spaceAfter: 120,
      ));
    } else {
      sb.writeln(_p('', sizeHalfPt: 16, spaceAfter: 80));
    }
    return sb.toString();
  }

  static String _p(
    String text, {
    int sizeHalfPt = 28,
    bool bold = false,
    bool italic = false,
    String align = 'left',
    int firstLineIndent = 0,
    int leftIndent = 0,
    int spaceBefore = 0,
    int spaceAfter = 60,
    int lineSpacing = 276, // 1.15x
    bool keepNext = false,
  }) {
    final pPr = StringBuffer('<w:pPr>');
    pPr.write('<w:jc w:val="$align"/>');
    pPr.write('<w:spacing w:before="$spaceBefore" w:after="$spaceAfter" w:line="$lineSpacing" w:lineRule="auto"/>');
    if (firstLineIndent > 0 || leftIndent > 0) {
      pPr.write('<w:ind');
      if (leftIndent > 0) pPr.write(' w:left="$leftIndent"');
      if (firstLineIndent > 0) pPr.write(' w:firstLine="$firstLineIndent"');
      pPr.write('/>');
    }
    if (keepNext) pPr.write('<w:keepNext/>');
    pPr.write('</w:pPr>');

    final rPr = StringBuffer('<w:rPr>');
    rPr.write('<w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:cs="Times New Roman"/>');
    if (bold) rPr.write('<w:b/><w:bCs/>');
    if (italic) rPr.write('<w:i/><w:iCs/>');
    rPr.write('<w:color w:val="000000"/>');
    rPr.write('<w:sz w:val="$sizeHalfPt"/><w:szCs w:val="$sizeHalfPt"/>');
    rPr.write('</w:rPr>');

    return '<w:p>$pPr<w:r>$rPr<w:t xml:space="preserve">${_xmlEsc(text)}</w:t></w:r></w:p>';
  }

  static String _xmlEsc(String s) {
    return s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static String _safeFileName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[^\w\s\u00C0-\u1EF9-]'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .trim();
    if (cleaned.isEmpty) return 'Bao_cao_hanh_chinh';
    return cleaned.length > 60 ? cleaned.substring(0, 60) : cleaned;
  }

  static Uint8List _buildZipBytes(Map<String, List<int>> files) {
    final out = BytesBuilder();
    final centralDir = BytesBuilder();
    int offset = 0;
    int count = 0;

    for (final entry in files.entries) {
      final nameBytes = utf8.encode(entry.key);
      final data = Uint8List.fromList(entry.value);
      final crc = _crc32(data);
      final len = data.length;

      final local = ByteData(30);
      local.setUint32(0, 0x04034b50, Endian.little);
      local.setUint16(4, 20, Endian.little);
      local.setUint16(6, 0x0800, Endian.little); // UTF-8
      local.setUint16(8, 0, Endian.little); // Store
      local.setUint16(10, 0, Endian.little);
      local.setUint16(12, 0, Endian.little);
      local.setUint32(14, crc, Endian.little);
      local.setUint32(18, len, Endian.little);
      local.setUint32(22, len, Endian.little);
      local.setUint16(26, nameBytes.length, Endian.little);
      local.setUint16(28, 0, Endian.little);

      out.add(local.buffer.asUint8List());
      out.add(nameBytes);
      out.add(data);

      final cd = ByteData(46);
      cd.setUint32(0, 0x02014b50, Endian.little);
      cd.setUint16(4, 20, Endian.little);
      cd.setUint16(6, 20, Endian.little);
      cd.setUint16(8, 0x0800, Endian.little);
      cd.setUint16(10, 0, Endian.little);
      cd.setUint16(12, 0, Endian.little);
      cd.setUint16(14, 0, Endian.little);
      cd.setUint32(16, crc, Endian.little);
      cd.setUint32(20, len, Endian.little);
      cd.setUint32(24, len, Endian.little);
      cd.setUint16(28, nameBytes.length, Endian.little);
      cd.setUint16(30, 0, Endian.little);
      cd.setUint16(32, 0, Endian.little);
      cd.setUint16(34, 0, Endian.little);
      cd.setUint16(36, 0, Endian.little);
      cd.setUint32(38, 0, Endian.little);
      cd.setUint32(42, offset, Endian.little);

      centralDir.add(cd.buffer.asUint8List());
      centralDir.add(nameBytes);

      offset += 30 + nameBytes.length + len;
      count++;
    }

    final cdBytes = centralDir.toBytes();
    final eocd = ByteData(22);
    eocd.setUint32(0, 0x06054b50, Endian.little);
    eocd.setUint16(4, 0, Endian.little);
    eocd.setUint16(6, 0, Endian.little);
    eocd.setUint16(8, count, Endian.little);
    eocd.setUint16(10, count, Endian.little);
    eocd.setUint32(12, cdBytes.length, Endian.little);
    eocd.setUint32(16, offset, Endian.little);
    eocd.setUint16(20, 0, Endian.little);

    out.add(cdBytes);
    out.add(eocd.buffer.asUint8List());
    return out.toBytes();
  }

  static int _crc32(Uint8List bytes) {
    int crc = 0xFFFFFFFF;
    for (int i = 0; i < bytes.length; i++) {
      crc ^= bytes[i];
      for (int j = 0; j < 8; j++) {
        if ((crc & 1) != 0) {
          crc = (crc >>> 1) ^ 0xEDB88320;
        } else {
          crc = crc >>> 1;
        }
      }
    }
    return (~crc) & 0xFFFFFFFF;
  }
}
