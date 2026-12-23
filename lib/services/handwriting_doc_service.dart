import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'teacher_gradebook_service.dart';

class HandwritingDocItem {
  final String id;
  String title;
  String content;
  int updatedAtMs;
  int pageCount;
  String engine; // 'offline' | 'gemini'

  HandwritingDocItem({
    required this.id,
    required this.title,
    required this.content,
    required this.updatedAtMs,
    this.pageCount = 0,
    this.engine = 'offline',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'content': content,
        'updatedAtMs': updatedAtMs,
        'pageCount': pageCount,
        'engine': engine,
      };

  factory HandwritingDocItem.fromJson(Map<String, dynamic> j) {
    return HandwritingDocItem(
      id: (j['id'] ?? '').toString(),
      title: (j['title'] ?? 'Văn bản quét tay').toString(),
      content: (j['content'] ?? '').toString(),
      updatedAtMs: (j['updatedAtMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      pageCount: (j['pageCount'] as num?)?.toInt() ?? 0,
      engine: (j['engine'] ?? 'offline').toString(),
    );
  }
}

class HandwritingDocService {
  static const String _kDocsKey = 'dnt_handwriting_docs_v1';
  static const int _kMaxSavedDocs = 40;

  Future<List<HandwritingDocItem>> loadDocs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kDocsKey);
      if (raw == null || raw.trim().isEmpty) return [];
      final list = jsonDecode(raw);
      if (list is! List) return [];
      final items = <HandwritingDocItem>[];
      for (final e in list) {
        if (e is Map) {
          items.add(
            HandwritingDocItem.fromJson(Map<String, dynamic>.from(e)),
          );
        }
      }
      items.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
      return items;
    } catch (_) {
      return [];
    }
  }

  Future<void> saveDoc(HandwritingDocItem item) async {
    final docs = await loadDocs();
    docs.removeWhere((d) => d.id == item.id);
    docs.insert(0, item);
    if (docs.length > _kMaxSavedDocs) {
      docs.removeRange(_kMaxSavedDocs, docs.length);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kDocsKey,
      jsonEncode(docs.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> deleteDoc(String id) async {
    final docs = await loadDocs();
    docs.removeWhere((d) => d.id == id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kDocsKey,
      jsonEncode(docs.map((e) => e.toJson()).toList()),
    );
  }

  /// Dọn gọn văn bản sau OCR: gộp khoảng trắng thừa, chuẩn hóa ngắt dòng.
  static String cleanOcrText(String raw) {
    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    final out = <String>[];
    int emptyRun = 0;
    for (final line in lines) {
      final trimmed = line.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
      if (trimmed.isEmpty) {
        emptyRun++;
        if (emptyRun <= 1 && out.isNotEmpty) {
          out.add('');
        }
      } else {
        emptyRun = 0;
        out.add(trimmed);
      }
    }
    while (out.isNotEmpty && out.last.isEmpty) {
      out.removeLast();
    }
    return out.join('\n');
  }

  /// Chuyển ảnh chữ viết tay sang văn bản tiếng Việt bằng Gemini Vision API (tùy chọn khi có API key).
  Future<String> transcribeWithGemini({
    required List<String> imagesBase64,
    String? apiKeyOverride,
    bool tableMode = false,
    bool layoutPreserveMode = true,
  }) async {
    if (imagesBase64.isEmpty) {
      throw Exception('Chưa có ảnh nào để nhận diện.');
    }
    final gradeSvc = TeacherGradebookService.instance;
    final apiKey = (apiKeyOverride ?? await gradeSvc.getGeminiApiKey()).trim();
    if (apiKey.isEmpty) {
      throw Exception(
        'Chưa nhập Gemini API Key. Bạn có thể dùng chế độ Offline 100% hoặc nhập API Key.',
      );
    }

    final promptText = tableMode
        ? 'Hãy đọc chính xác toàn bộ bảng biểu / danh sách trong các ảnh đính kèm '
            'theo đúng thứ tự từng dòng từ trên xuống dưới.\n'
            'Yêu cầu:\n'
            '- Chỉ trả về dữ liệu bảng, KHÔNG thêm lời mở đầu hay giải thích.\n'
            '- Mỗi hàng là 1 dòng, các cột ngăn cách bằng ký tự " | ".\n'
            '- Dòng đầu tiên là tiêu đề cột. Ô trống để trống giữa hai dấu "|".\n'
            '- PHÁT HIỆN VÀ BỎ QUA CHỮ/SỐ BỊ GẠCH XÓA: Nếu có từ, số điểm hoặc cả dòng bị gạch ngang, gạch chéo, tô đè hoặc khoanh gạch bỏ, TUYỆT ĐỐI KHÔNG chép vào kết quả (chỉ lấy phần sửa đúng viết bên cạnh/bên trên nếu có).\n'
            '- Giữ nguyên dấu tiếng Việt, số điểm và chữ số chính xác.'
        : (layoutPreserveMode
            ? 'Bạn là hệ thống OCR chuyển đổi Ảnh/PDF tiếng Việt sang Word (.docx) chuẩn giữ nguyên định dạng như ABBYY FineReader.\n'
                'Hãy đọc chính xác toàn bộ nội dung trong các ảnh theo đúng thứ tự trang và giữ nguyên cấu trúc bố cục bằng các thẻ sau:\n'
                '- KHÔNG thêm lời mở đầu, giải thích hay dấu ``` markdown bao ngoài.\n'
                '- PHÁT HIỆN VÀ BỎ QUA CHỮ BỊ GẠCH XÓA: Mọi từ, số hoặc dòng bị gạch ngang, gạch chéo, tô đè đều bỏ qua hoàn toàn (chỉ lấy phần sửa đúng bên cạnh/bên trên nếu có).\n'
                '- Nếu đầu trang có phần Quốc hiệu - Tiêu ngữ 2 cột (trái là tên cơ quan/trường + số công văn, phải là CỘNG HÒA XÃ HỘI CHỦ NGHĨA VIỆT NAM / Độc lập - Tự do - Hạnh phúc / ngày tháng), trình bày đúng dạng:\n'
                '  [HEADER_2COL] Dòng trái 1 \\ Dòng trái 2 || Dòng phải 1 \\ Dòng phải 2 [/HEADER_2COL]\n'
                '- Dòng căn giữa (tên văn bản, tiêu đề lớn, KÍNH GỬI...): thêm [CENTER] ở đầu dòng.\n'
                '- Dòng căn phải (địa danh ngày tháng, chữ ký người lập): thêm [RIGHT] ở đầu dòng.\n'
                '- Tiêu đề mục lớn/nhỏ: dùng "# ", "## ", "### ".\n'
                '- Giữ định dạng chữ: **in đậm**, *in nghiêng*, __gạch chân__.\n'
                '- Bảng biểu: trình bày bằng bảng Markdown (| Cột 1 | Cột 2 | ... | kèm dòng | --- | --- |). Nếu ô có gộp cột đặt [cs=N] đầu ô, nếu ô gộp dọc đặt [rs=N] đầu ô (ô bị gộp phía dưới để trống với [vmerge]).\n'
                '- Danh sách: dùng "- " hoặc số thứ tự "1. ", "a) " như bản gốc.\n'
                '- Giữa các trang khác nhau: chèn riêng 1 dòng [PAGE_BREAK].\n'
                '- Giữ chính xác tuyệt đối dấu tiếng Việt, số liệu và chính tả.'
            : 'Hãy đọc chính xác toàn bộ nội dung chữ viết tay tiếng Việt '
                'trong các ảnh đính kèm theo đúng thứ tự từ trên xuống dưới.\n'
                'Yêu cầu:\n'
                '- Chỉ trả về nội dung văn bản đã nhận diện, KHÔNG thêm lời mở đầu hay giải thích.\n'
                '- PHÁT HIỆN VÀ BỎ QUA CHỮ BỊ GẠCH XÓA: Nếu có từ, cụm từ, con số hoặc cả đoạn/dòng bị gạch ngang, gạch chéo, tô đè hoặc khoanh gạch bỏ, TUYỆT ĐỐI KHÔNG đưa vào văn bản kết quả (chỉ lấy phần viết lại hợp lệ bên cạnh/bên trên nếu có).\n'
                '- Giữ đúng dấu tiếng Việt, xuống dòng hợp lý theo đoạn văn.\n'
                '- Nếu có tiêu đề mục lớn, đặt ký tự "# " ở đầu dòng tiêu đề.\n'
                '- Nếu có gạch đầu dòng hoặc danh sách, dùng "- " ở đầu dòng.\n'
                '- Nếu có nhiều trang, ngăn cách giữa các trang bằng một dòng trống.');
    final parts = <Map<String, dynamic>>[
      {'text': promptText},
    ];
    for (final b64 in imagesBase64) {
      parts.add({
        'inlineData': {
          'mimeType': 'image/jpeg',
          'data': b64,
        },
      });
    }

    const models = ['gemini-2.5-flash', 'gemini-2.0-flash'];
    String? lastError;
    for (final model in models) {
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
        );
        final resp = await http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'contents': [
                  {'parts': parts},
                ],
                'generationConfig': {
                  'temperature': 0.1,
                },
              }),
            )
            .timeout(const Duration(seconds: 75));

        if (resp.statusCode == 200) {
          final data = jsonDecode(resp.body);
          final candidates = data['candidates'] as List?;
          if (candidates != null && candidates.isNotEmpty) {
            final content = candidates[0]['content'];
            final resParts = content?['parts'] as List?;
            if (resParts != null && resParts.isNotEmpty) {
              final buf = StringBuffer();
              for (final p in resParts) {
                final t = (p['text'] ?? '').toString();
                if (t.isNotEmpty) buf.write(t);
              }
              final result = buf.toString().trim();
              if (result.isNotEmpty) return result;
            }
          }
          lastError = 'Gemini không trả về văn bản nào.';
        } else {
          lastError = 'Gemini HTTP ${resp.statusCode}';
          try {
            final errJson = jsonDecode(resp.body);
            final msg = errJson['error']?['message']?.toString();
            if (msg != null && msg.isNotEmpty) {
              lastError = 'Gemini: $msg';
            }
          } catch (_) {}
        }
      } catch (e) {
        lastError = e.toString();
      }
    }
    throw Exception(lastError ?? 'Không gọi được Gemini Vision API.');
  }

  /// Chia sẻ file PDF đã được native Android tạo sẵn.
  Future<void> sharePdfFile({
    required String path,
    String subject = 'Tài liệu scan PDF',
  }) async {
    await Share.shareXFiles(
      [XFile(path, mimeType: 'application/pdf')],
      subject: subject,
    );
  }

  /// Tách nội dung dạng bảng (ngăn bởi Tab, |, ; hoặc ,) thành danh sách hàng/cột để xuất Excel (.xlsx).
  static List<List<String>> parseTableRows(String content) {
    final lines = content
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (lines.isEmpty) return [];

    // Tự phát hiện dấu ngăn cột phổ biến nhất
    int countChar(String sep) =>
        lines.fold<int>(0, (acc, l) => acc + sep.allMatches(l).length);
    String delim = '\t';
    if (countChar('\t') > 0) {
      delim = '\t';
    } else if (countChar('|') >= lines.length) {
      delim = '|';
    } else if (countChar(';') >= lines.length) {
      delim = ';';
    } else if (countChar(',') >= lines.length) {
      delim = ',';
    } else {
      return lines.map((l) => [l]).toList();
    }

    final rows = <List<String>>[];
    for (final line in lines) {
      var trimmed = line;
      if (delim == '|') {
        if (trimmed.startsWith('|')) trimmed = trimmed.substring(1);
        if (trimmed.endsWith('|')) {
          trimmed = trimmed.substring(0, trimmed.length - 1);
        }
        // Bỏ dòng kẻ markdown |---|---|
        if (RegExp(r'^[\s\-:|]+$').hasMatch(trimmed)) continue;
      }
      rows.add(trimmed.split(delim).map((c) => c.trim()).toList());
    }
    return rows;
  }

  /// Xuất file Excel (.xlsx) chuẩn OOXML thuần Dart và mở hộp thoại chia sẻ.
  Future<String> exportXlsxAndShare({
    required String title,
    required String content,
  }) async {
    final cleanTitle =
        title.trim().isEmpty ? 'Bang_scan_tay' : title.trim();
    final rows = parseTableRows(content);
    final xlsxBytes = buildXlsxBytes(rows: rows);

    final dir = await getTemporaryDirectory();
    final safeName = _sanitizeFileName(cleanTitle);
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    final file = File('${dir.path}/${safeName}_$stamp.xlsx');
    await file.writeAsBytes(xlsxBytes, flush: true);

    await Share.shareXFiles(
      [
        XFile(
          file.path,
          mimeType:
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        ),
      ],
      subject: cleanTitle,
    );
    return file.path;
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

  static Uint8List buildXlsxBytes({required List<List<String>> rows}) {
    const contentTypesXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '</Types>';

    const rootRelsXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>';

    const workbookXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="DuLieuScan" sheetId="1" r:id="rId1"/></sheets>'
        '</workbook>';

    const workbookRelsXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '</Relationships>';

    const stylesXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<fonts count="2">'
        '<font><sz val="11"/><name val="Times New Roman"/></font>'
        '<font><b/><sz val="11"/><name val="Times New Roman"/></font>'
        '</fonts>'
        '<fills count="3">'
        '<fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill>'
        '<fill><patternFill patternType="solid"><fgColor rgb="FFE2E8F0"/></patternFill></fill>'
        '</fills>'
        '<borders count="2">'
        '<border><left/><right/><top/><bottom/><diagonal/></border>'
        '<border>'
        '<left style="thin"><color rgb="FFCBD5E1"/></left>'
        '<right style="thin"><color rgb="FFCBD5E1"/></right>'
        '<top style="thin"><color rgb="FFCBD5E1"/></top>'
        '<bottom style="thin"><color rgb="FFCBD5E1"/></bottom>'
        '<diagonal/>'
        '</border>'
        '</borders>'
        '<cellXfs count="2">'
        '<xf numFmtId="0" fontId="0" fillId="0" borderId="1" applyFont="1" applyBorder="1"/>'
        '<xf numFmtId="0" fontId="1" fillId="2" borderId="1" applyFont="1" applyFill="1" applyBorder="1"/>'
        '</cellXfs>'
        '</styleSheet>';

    int maxCols = 1;
    for (final r in rows) {
      if (r.length > maxCols) maxCols = r.length;
    }

    final colWidths = List<double>.filled(maxCols, 12.0);
    for (final r in rows) {
      for (int c = 0; c < r.length; c++) {
        final w = (r[c].length + 4).toDouble().clamp(10.0, 48.0);
        if (w > colWidths[c]) colWidths[c] = w;
      }
    }

    final colsBuf = StringBuffer('<cols>');
    for (int c = 0; c < maxCols; c++) {
      colsBuf.write('<col min="${c + 1}" max="${c + 1}" width="${colWidths[c].toStringAsFixed(1)}" customWidth="1"/>');
    }
    colsBuf.write('</cols>');

    final dataBuf = StringBuffer('<sheetData>');
    for (int r = 0; r < rows.length; r++) {
      final row = rows[r];
      dataBuf.write('<row r="${r + 1}">');
      final styleId = r == 0 ? 1 : 0;
      for (int c = 0; c < row.length; c++) {
        final ref = '${_excelColName(c)}${r + 1}';
        final rawVal = row[c];
        final numVal = (r > 0) ? double.tryParse(rawVal.replaceAll(',', '.')) : null;
        final isLeadingZeroCode = rawVal.length > 1 &&
            rawVal.startsWith('0') &&
            !rawVal.startsWith('0.') &&
            !rawVal.startsWith('0,');
        if (numVal != null && rawVal.isNotEmpty && !isLeadingZeroCode) {
          dataBuf.write('<c r="$ref" s="$styleId"><v>$numVal</v></c>');
        } else {
          dataBuf.write('<c r="$ref" s="$styleId" t="inlineStr"><is><t xml:space="preserve">${_xmlEscape(rawVal)}</t></is></c>');
        }
      }
      dataBuf.write('</row>');
    }
    dataBuf.write('</sheetData>');

    final sheetXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '$colsBuf$dataBuf'
        '</worksheet>';

    return _buildZipArchive({
      '[Content_Types].xml': utf8.encode(contentTypesXml),
      '_rels/.rels': utf8.encode(rootRelsXml),
      'xl/workbook.xml': utf8.encode(workbookXml),
      'xl/_rels/workbook.xml.rels': utf8.encode(workbookRelsXml),
      'xl/styles.xml': utf8.encode(stylesXml),
      'xl/worksheets/sheet1.xml': utf8.encode(sheetXml),
    });
  }

  /// Chia sẻ trực tiếp dạng văn bản thuần (Zalo, Messenger, Email, Ghi chú...).
  Future<void> sharePlainText({
    required String title,
    required String content,
  }) async {
    final cleanTitle = title.trim();
    final cleanBody = content.trim();
    final text = cleanTitle.isEmpty
        ? cleanBody
        : (cleanBody.isEmpty ? cleanTitle : '$cleanTitle\n\n$cleanBody');
    await Share.share(
      text,
      subject: cleanTitle.isEmpty ? 'Văn bản scan chữ viết tay' : cleanTitle,
    );
  }

  /// Tạo file Microsoft Word (.docx) chuẩn OOXML và mở hộp thoại chia sẻ.
  Future<String> exportDocxAndShare({
    required String title,
    required String content,
  }) async {
    final cleanTitle =
        title.trim().isEmpty ? 'Van_ban_scan_tay' : title.trim();
    final docxBytes = buildDocxBytes(
      title: title.trim(),
      content: content,
    );

    final dir = await getTemporaryDirectory();
    final safeName = _sanitizeFileName(cleanTitle);
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    final file = File('${dir.path}/${safeName}_$stamp.docx');
    await file.writeAsBytes(docxBytes, flush: true);

    await Share.shareXFiles(
      [
        XFile(
          file.path,
          mimeType:
              'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        ),
      ],
      subject: title.trim().isEmpty ? 'Văn bản scan chữ viết tay' : title.trim(),
    );
    return file.path;
  }

  static String _sanitizeFileName(String raw) {
    final ascii = TeacherGradebookService.stripVietnameseAccents(raw)
        .replaceAll(RegExp(r'[^a-zA-Z0-9\-_ ]+'), ' ')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    if (ascii.isEmpty) return 'Van_ban_scan_tay';
    return ascii.length > 48 ? ascii.substring(0, 48) : ascii;
  }

  // =========================================================================
  // TẠO FILE MICROSOFT WORD (.DOCX) CHUẨN OOXML THUẦN DART (KHÔNG CẦN PACKAGE)
  // =========================================================================

  static Uint8List buildDocxBytes({
    required String title,
    required String content,
  }) {
    final contentTypesXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
</Types>''';

    final rootRelsXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''';

    final docRelsXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''';

    final stylesXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:docDefaults>
    <w:rPrDefault>
      <w:rPr>
        <w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:cs="Times New Roman" w:eastAsia="Times New Roman"/>
        <w:sz w:val="26"/>
        <w:szCs w:val="26"/>
        <w:lang w:val="vi-VN"/>
      </w:rPr>
    </w:rPrDefault>
    <w:pPrDefault>
      <w:pPr>
        <w:spacing w:after="100" w:line="276" w:lineRule="auto"/>
      </w:pPr>
    </w:pPrDefault>
  </w:docDefaults>
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal">
    <w:name w:val="Normal"/>
  </w:style>
</w:styles>''';

    final bodyBuf = StringBuffer();
    final hasExplicitHeader = content.contains('[HEADER_2COL]') ||
        content.trimLeft().startsWith('[CENTER]');
    if (title.trim().isNotEmpty && !hasExplicitHeader) {
      bodyBuf.writeln(
        '<w:p>'
        '<w:pPr><w:jc w:val="center"/><w:spacing w:before="0" w:after="180"/></w:pPr>'
        '<w:r><w:rPr><w:b/><w:sz w:val="30"/><w:szCs w:val="30"/></w:rPr>'
        '<w:t xml:space="preserve">${_xmlEscape(title.trim())}</w:t></w:r>'
        '</w:p>',
      );
    }

    final lines =
        content.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');

    bool isTableLine(String s) {
      final t = s.trim();
      if (t.isEmpty) return false;
      return (t.startsWith('|') && t.endsWith('|') && '|'.allMatches(t).length >= 2) ||
          ('|'.allMatches(t).length >= 2 && !t.contains('[HEADER_2COL]'));
    }

    bool isTableSeparatorLine(String s) {
      var t = s.trim();
      if (t.startsWith('|')) t = t.substring(1);
      if (t.endsWith('|')) t = t.substring(0, t.length - 1);
      return t.isNotEmpty && RegExp(r'^[\s\-:|]+$').hasMatch(t);
    }

    int i = 0;
    while (i < lines.length) {
      final rawLine = lines[i].trimRight();
      final trimmed = rawLine.trim();

      if (trimmed.isEmpty) {
        bodyBuf.writeln('<w:p><w:pPr><w:spacing w:after="60"/></w:pPr></w:p>');
        i++;
        continue;
      }

      // 1. Page break
      if (trimmed == '[PAGE_BREAK]' ||
          RegExp(r'^---\s*Trang\s+\d+\s*---$', caseSensitive: false)
              .hasMatch(trimmed)) {
        bodyBuf.writeln('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
        i++;
        continue;
      }

      // 2. Quốc hiệu - Tiêu ngữ 2 cột ([HEADER_2COL] ... [/HEADER_2COL])
      if (trimmed.startsWith('[HEADER_2COL]')) {
        final sb = StringBuffer(trimmed);
        while (!sb.toString().contains('[/HEADER_2COL]') &&
            i + 1 < lines.length) {
          i++;
          sb.write(' ');
          sb.write(lines[i].trim());
        }
        var inner = sb
            .toString()
            .replaceFirst('[HEADER_2COL]', '')
            .replaceFirst('[/HEADER_2COL]', '')
            .trim();
        final parts = inner.split('||');
        final leftLines = (parts.isNotEmpty ? parts[0] : '')
            .split(r'\\')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        final rightLines = (parts.length > 1 ? parts[1] : '')
            .split(r'\\')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        bodyBuf.writeln(_buildTwoColHeaderTableXml(leftLines, rightLines));
        i++;
        continue;
      }

      // 3. Bảng Markdown / cấu trúc (hỗ trợ [cs=N] colspan và [rs=N]/[vmerge] rowspan)
      if (isTableLine(trimmed)) {
        final tableLines = <String>[];
        while (i < lines.length && isTableLine(lines[i])) {
          if (!isTableSeparatorLine(lines[i])) {
            tableLines.add(lines[i].trim());
          }
          i++;
        }
        if (tableLines.isNotEmpty) {
          bodyBuf.writeln(_buildWordTableXml(tableLines));
        }
        continue;
      }

      // 4. Căn lề tường minh [CENTER], [RIGHT], [LEFT]
      String? explicitAlign;
      String lineBody = trimmed;
      if (lineBody.startsWith('[CENTER]')) {
        explicitAlign = 'center';
        lineBody = lineBody.substring(8).trim();
      } else if (lineBody.startsWith('[RIGHT]')) {
        explicitAlign = 'right';
        lineBody = lineBody.substring(7).trim();
      } else if (lineBody.startsWith('[LEFT]')) {
        explicitAlign = 'left';
        lineBody = lineBody.substring(6).trim();
      }

      // 5. Heading (#, ##, ###)
      final hMatch = RegExp(r'^(#{1,3})\s+(.+)$').firstMatch(lineBody);
      if (hMatch != null) {
        final level = hMatch.group(1)!.length;
        final headingText = hMatch.group(2)!.trim();
        final sz = level == 1 ? 28 : 26;
        final jcXml =
            explicitAlign != null ? '<w:jc w:val="$explicitAlign"/>' : '';
        bodyBuf.writeln(
          '<w:p>'
          '<w:pPr>$jcXml<w:keepNext/><w:spacing w:before="140" w:after="80"/></w:pPr>'
          '<w:r><w:rPr><w:b/><w:sz w:val="$sz"/><w:szCs w:val="$sz"/></w:rPr>'
          '<w:t xml:space="preserve">${_xmlEscape(headingText.replaceAll('**', ''))}</w:t></w:r>'
          '</w:p>',
        );
        i++;
        continue;
      }

      // 6. Bullet (-, •, +)
      final bMatch = RegExp(r'^[-•+]\s+(.+)$').firstMatch(lineBody);
      if (bMatch != null && explicitAlign == null) {
        final itemText = bMatch.group(1)!.trim();
        bodyBuf.writeln(
          '<w:p>'
          '<w:pPr><w:jc w:val="both"/><w:ind w:left="567" w:hanging="220"/><w:spacing w:after="70" w:line="276" w:lineRule="auto"/></w:pPr>'
          '<w:r><w:t xml:space="preserve">- </w:t></w:r>'
          '${_buildInlineRuns(itemText)}'
          '</w:p>',
        );
        i++;
        continue;
      }

      // 7. Danh sách đánh số (1., 1.1., a), I.)
      final numMatch =
          RegExp(r'^((?:\d+(?:\.\d+)*|[a-zA-Z]|[IVX]+)[.)])\s+(.+)$')
              .firstMatch(lineBody);
      if (numMatch != null && explicitAlign == null) {
        final marker = numMatch.group(1)!;
        final itemText = numMatch.group(2)!.trim();
        bodyBuf.writeln(
          '<w:p>'
          '<w:pPr><w:jc w:val="both"/><w:ind w:left="567" w:hanging="280"/><w:spacing w:after="80" w:line="276" w:lineRule="auto"/></w:pPr>'
          '<w:r><w:rPr><w:b/></w:rPr><w:t xml:space="preserve">${_xmlEscape(marker)} </w:t></w:r>'
          '${_buildInlineRuns(itemText)}'
          '</w:p>',
        );
        i++;
        continue;
      }

      // 8. Đoạn văn thường (có căn lề & thụt đầu dòng chuẩn Nghị định 30/2020/NĐ-CP)
      final alignVal = explicitAlign ?? 'both';
      final indXml =
          explicitAlign == null ? '<w:ind w:firstLine="567"/>' : '';
      bodyBuf.writeln(
        '<w:p>'
        '<w:pPr><w:jc w:val="$alignVal"/>$indXml<w:spacing w:after="100" w:line="276" w:lineRule="auto"/></w:pPr>'
        '${_buildInlineRuns(lineBody)}'
        '</w:p>',
      );
      i++;
    }

    // Khổ giấy A4 (11906 x 16838 twips), lề chuẩn hành chính VN (NĐ 30/2020: trái 3cm, phải 1.8cm, trên/dưới 2cm)
    final documentXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
$bodyBuf    <w:sectPr>
      <w:pgSz w:w="11906" w:h="16838"/>
      <w:pgMar w:top="1134" w:right="1020" w:bottom="1134" w:left="1701" w:header="708" w:footer="708" w:gutter="0"/>
    </w:sectPr>
  </w:body>
</w:document>''';

    return _buildZipArchive({
      '[Content_Types].xml': utf8.encode(contentTypesXml),
      '_rels/.rels': utf8.encode(rootRelsXml),
      'word/_rels/document.xml.rels': utf8.encode(docRelsXml),
      'word/styles.xml': utf8.encode(stylesXml),
      'word/document.xml': utf8.encode(documentXml),
    });
  }

  static String _buildTwoColHeaderTableXml(
    List<String> leftLines,
    List<String> rightLines,
  ) {
    String buildColParas(List<String> colLines, {required bool isRight}) {
      if (colLines.isEmpty) return '<w:p/>';
      final b = StringBuffer();
      for (int idx = 0; idx < colLines.length; idx++) {
        final txt = colLines[idx];
        final isMotto = isRight && idx == 1 && txt.toLowerCase().contains('độc lập');
        final isDateLine = isRight && idx >= 2 && txt.toLowerCase().contains('ngày');
        final bold = (!isDateLine && (idx <= 1)) ? '<w:b/>' : '';
        final italic = isDateLine ? '<w:i/>' : '';
        final underline = isMotto ? '<w:u w:val="single"/>' : '';
        final sz = (isRight && idx == 0) ? '24' : '26';
        b.write(
          '<w:p><w:pPr><w:jc w:val="center"/><w:spacing w:before="0" w:after="40" w:line="240" w:lineRule="auto"/></w:pPr>'
          '<w:r><w:rPr>$bold$italic$underline<w:sz w:val="$sz"/><w:szCs w:val="$sz"/></w:rPr>'
          '<w:t xml:space="preserve">${_xmlEscape(txt.replaceAll('**', '').replaceAll('*', '').replaceAll('__', ''))}</w:t></w:r>'
          '</w:p>',
        );
      }
      return b.toString();
    }

    return '<w:tbl>'
        '<w:tblPr>'
        '<w:tblW w:w="9185" w:type="dxa"/>'
        '<w:tblBorders>'
        '<w:top w:val="none"/><w:left w:val="none"/><w:bottom w:val="none"/>'
        '<w:right w:val="none"/><w:insideH w:val="none"/><w:insideV w:val="none"/>'
        '</w:tblBorders>'
        '</w:tblPr>'
        '<w:tblGrid><w:gridCol w:w="3850"/><w:gridCol w:w="5335"/></w:tblGrid>'
        '<w:tr>'
        '<w:tc><w:tcPr><w:tcW w:w="3850" w:type="dxa"/></w:tcPr>${buildColParas(leftLines, isRight: false)}</w:tc>'
        '<w:tc><w:tcPr><w:tcW w:w="5335" w:type="dxa"/></w:tcPr>${buildColParas(rightLines, isRight: true)}</w:tc>'
        '</w:tr>'
        '</w:tbl>'
        '<w:p><w:pPr><w:spacing w:after="80"/></w:pPr></w:p>';
  }

  static String _buildWordTableXml(List<String> tableLines) {
    final parsedRows = <List<String>>[];
    int maxCols = 0;
    for (final raw in tableLines) {
      var s = raw.trim();
      if (s.startsWith('|')) s = s.substring(1);
      if (s.endsWith('|')) s = s.substring(0, s.length - 1);
      final cells = s.split('|').map((c) => c.trim()).toList();
      if (cells.length > maxCols) maxCols = cells.length;
      parsedRows.add(cells);
    }
    if (parsedRows.isEmpty || maxCols == 0) return '';

    const totalW = 9185;
    final colWeights = List<double>.filled(maxCols, 1.0);
    for (int c = 0; c < maxCols; c++) {
      int maxLen = 4;
      for (final r in parsedRows) {
        if (c < r.length) {
          final clean = r[c]
              .replaceAll(RegExp(r'\[(?:cs=\d+|rs=\d+|vmerge)\]'), '')
              .trim();
          if (clean.length > maxLen) maxLen = clean.length;
        }
      }
      colWeights[c] = maxLen.clamp(4, 32).toDouble();
    }
    final weightSum = colWeights.fold<double>(0, (a, b) => a + b);
    final colWidths = colWeights
        .map((w) => (totalW * w / weightSum).round().clamp(520, totalW))
        .toList();

    final gridBuf = StringBuffer('<w:tblGrid>');
    for (final cw in colWidths) {
      gridBuf.write('<w:gridCol w:w="$cw"/>');
    }
    gridBuf.write('</w:tblGrid>');

    final rowsBuf = StringBuffer();
    for (int rIdx = 0; rIdx < parsedRows.length; rIdx++) {
      final row = parsedRows[rIdx];
      final isHeader = rIdx == 0;
      rowsBuf.write('<w:tr><w:trPr><w:cantSplit/>${isHeader ? '<w:tblHeader/>' : ''}</w:trPr>');
      int colCursor = 0;
      for (int cIdx = 0; cIdx < row.length && colCursor < maxCols; cIdx++) {
        var cellText = row[cIdx];
        int colSpan = 1;
        bool vMergeStart = false;
        bool vMergeContinue = false;

        final csMatch = RegExp(r'\[cs=(\d+)\]').firstMatch(cellText);
        if (csMatch != null) {
          colSpan = (int.tryParse(csMatch.group(1) ?? '1') ?? 1)
              .clamp(1, maxCols - colCursor);
          cellText = cellText.replaceAll(csMatch.group(0)!, '').trim();
        }
        final rsMatch = RegExp(r'\[rs=(\d+)\]').firstMatch(cellText);
        if (rsMatch != null) {
          vMergeStart = true;
          cellText = cellText.replaceAll(rsMatch.group(0)!, '').trim();
        }
        if (cellText.contains('[vmerge]')) {
          vMergeContinue = true;
          cellText = cellText.replaceAll('[vmerge]', '').trim();
        }

        int cellW = 0;
        for (int k = 0; k < colSpan && colCursor + k < colWidths.length; k++) {
          cellW += colWidths[colCursor + k];
        }
        colCursor += colSpan;

        final tcPr = StringBuffer('<w:tcPr>');
        tcPr.write('<w:tcW w:w="$cellW" w:type="dxa"/>');
        if (colSpan > 1) tcPr.write('<w:gridSpan w:val="$colSpan"/>');
        if (vMergeStart) {
          tcPr.write('<w:vMerge w:val="restart"/>');
        } else if (vMergeContinue) {
          tcPr.write('<w:vMerge/>');
        }
        if (isHeader) {
          tcPr.write('<w:shd w:val="clear" w:color="auto" w:fill="E2E8F0"/>');
        }
        tcPr.write('<w:vAlign w:val="center"/>');
        tcPr.write('</w:tcPr>');

        final isShortNumeric = !isHeader &&
            cellText.length <= 8 &&
            RegExp(r'^[\d.,/%+-]+$').hasMatch(cellText);
        final jc = (isHeader || isShortNumeric) ? 'center' : 'left';
        final runs = isHeader
            ? '<w:r><w:rPr><w:b/><w:sz w:val="24"/><w:szCs w:val="24"/></w:rPr>'
                '<w:t xml:space="preserve">${_xmlEscape(cellText.replaceAll('**', ''))}</w:t></w:r>'
            : _buildInlineRuns(cellText, defaultSizeHalfPt: 24);

        rowsBuf.write(
          '<w:tc>$tcPr'
          '<w:p><w:pPr><w:jc w:val="$jc"/><w:spacing w:before="30" w:after="30" w:line="240" w:lineRule="auto"/></w:pPr>'
          '$runs</w:p></w:tc>',
        );
      }
      while (colCursor < maxCols) {
        final cw = colWidths[colCursor];
        rowsBuf.write(
          '<w:tc><w:tcPr><w:tcW w:w="$cw" w:type="dxa"/></w:tcPr><w:p/></w:tc>',
        );
        colCursor++;
      }
      rowsBuf.write('</w:tr>');
    }

    return '<w:tbl>'
        '<w:tblPr>'
        '<w:tblW w:w="$totalW" w:type="dxa"/>'
        '<w:tblBorders>'
        '<w:top w:val="single" w:sz="4" w:space="0" w:color="475569"/>'
        '<w:left w:val="single" w:sz="4" w:space="0" w:color="475569"/>'
        '<w:bottom w:val="single" w:sz="4" w:space="0" w:color="475569"/>'
        '<w:right w:val="single" w:sz="4" w:space="0" w:color="475569"/>'
        '<w:insideH w:val="single" w:sz="4" w:space="0" w:color="475569"/>'
        '<w:insideV w:val="single" w:sz="4" w:space="0" w:color="475569"/>'
        '</w:tblBorders>'
        '<w:tblCellMar>'
        '<w:top w:w="60" w:type="dxa"/><w:bottom w:w="60" w:type="dxa"/>'
        '<w:left w:w="90" w:type="dxa"/><w:right w:w="90" w:type="dxa"/>'
        '</w:tblCellMar>'
        '</w:tblPr>'
        '${gridBuf.toString()}'
        '${rowsBuf.toString()}'
        '</w:tbl>'
        '<w:p><w:pPr><w:spacing w:after="80"/></w:pPr></w:p>';
  }

  static String _buildInlineRuns(String text, {int? defaultSizeHalfPt}) {
    final buf = StringBuffer();
    final pattern = RegExp(
      r'(\*{3}[^*]+\*{3}|\*{2}[^*]+\*{2}|__[^_]+__|\*[^*]+\*)',
    );
    final szXml = defaultSizeHalfPt != null
        ? '<w:sz w:val="$defaultSizeHalfPt"/><w:szCs w:val="$defaultSizeHalfPt"/>'
        : '';
    int cursor = 0;
    for (final m in pattern.allMatches(text)) {
      if (m.start > cursor) {
        final plain = text.substring(cursor, m.start);
        buf.write(
          '<w:r>${szXml.isNotEmpty ? '<w:rPr>$szXml</w:rPr>' : ''}'
          '<w:t xml:space="preserve">${_xmlEscape(plain)}</w:t></w:r>',
        );
      }
      final tok = m.group(0)!;
      if (tok.startsWith('***') && tok.endsWith('***') && tok.length > 6) {
        final inner = tok.substring(3, tok.length - 3);
        buf.write(
          '<w:r><w:rPr><w:b/><w:i/>$szXml</w:rPr>'
          '<w:t xml:space="preserve">${_xmlEscape(inner)}</w:t></w:r>',
        );
      } else if (tok.startsWith('**') && tok.endsWith('**') && tok.length > 4) {
        final inner = tok.substring(2, tok.length - 2);
        buf.write(
          '<w:r><w:rPr><w:b/>$szXml</w:rPr>'
          '<w:t xml:space="preserve">${_xmlEscape(inner)}</w:t></w:r>',
        );
      } else if (tok.startsWith('__') && tok.endsWith('__') && tok.length > 4) {
        final inner = tok.substring(2, tok.length - 2);
        buf.write(
          '<w:r><w:rPr><w:u w:val="single"/>$szXml</w:rPr>'
          '<w:t xml:space="preserve">${_xmlEscape(inner)}</w:t></w:r>',
        );
      } else if (tok.startsWith('*') && tok.endsWith('*') && tok.length > 2) {
        final inner = tok.substring(1, tok.length - 1);
        buf.write(
          '<w:r><w:rPr><w:i/>$szXml</w:rPr>'
          '<w:t xml:space="preserve">${_xmlEscape(inner)}</w:t></w:r>',
        );
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      final tail = text.substring(cursor);
      buf.write(
        '<w:r>${szXml.isNotEmpty ? '<w:rPr>$szXml</w:rPr>' : ''}'
        '<w:t xml:space="preserve">${_xmlEscape(tail)}</w:t></w:r>',
      );
    }
    return buf.toString();
  }

  static String _xmlEscape(String s) {
    return s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static Uint8List _buildZipArchive(Map<String, List<int>> files) {
    final out = BytesBuilder(copy: false);
    final central = BytesBuilder(copy: false);
    final deflate = ZLibCodec(raw: true, level: 6);
    int entryCount = 0;

    for (final entry in files.entries) {
      final nameBytes = utf8.encode(entry.key);
      final rawBytes = entry.value;
      final compressedBytes = deflate.encode(rawBytes);
      final crc = _crc32(rawBytes);
      final localHeaderOffset = out.length;

      // Local File Header (30 bytes + name)
      out.add(_u32(0x04034b50)); // signature
      out.add(_u16(20)); // version needed (2.0)
      out.add(_u16(0x0800)); // UTF-8 flag
      out.add(_u16(8)); // DEFLATE
      out.add(_u16(0)); // mod time
      out.add(_u16(0)); // mod date
      out.add(_u32(crc));
      out.add(_u32(compressedBytes.length));
      out.add(_u32(rawBytes.length));
      out.add(_u16(nameBytes.length));
      out.add(_u16(0)); // extra len
      out.add(nameBytes);
      out.add(compressedBytes);

      // Central Directory File Header (46 bytes + name)
      central.add(_u32(0x02014b50)); // signature
      central.add(_u16(20)); // version made by
      central.add(_u16(20)); // version needed
      central.add(_u16(0x0800)); // UTF-8 flag
      central.add(_u16(8)); // DEFLATE
      central.add(_u16(0)); // mod time
      central.add(_u16(0)); // mod date
      central.add(_u32(crc));
      central.add(_u32(compressedBytes.length));
      central.add(_u32(rawBytes.length));
      central.add(_u16(nameBytes.length));
      central.add(_u16(0)); // extra len
      central.add(_u16(0)); // comment len
      central.add(_u16(0)); // disk number
      central.add(_u16(0)); // internal attrs
      central.add(_u32(0)); // external attrs
      central.add(_u32(localHeaderOffset));
      central.add(nameBytes);

      entryCount++;
    }

    final centralOffset = out.length;
    final centralBytes = central.toBytes();
    out.add(centralBytes);

    // End of Central Directory Record (22 bytes)
    out.add(_u32(0x06054b50));
    out.add(_u16(0)); // disk number
    out.add(_u16(0)); // start disk
    out.add(_u16(entryCount));
    out.add(_u16(entryCount));
    out.add(_u32(centralBytes.length));
    out.add(_u32(centralOffset));
    out.add(_u16(0)); // comment len

    return out.toBytes();
  }

  static List<int> _u16(int v) => [v & 0xFF, (v >> 8) & 0xFF];

  static List<int> _u32(int v) => [
        v & 0xFF,
        (v >> 8) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 24) & 0xFF,
      ];

  static int _crc32(List<int> data) {
    int crc = 0xFFFFFFFF;
    for (final byte in data) {
      crc ^= byte;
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
}
