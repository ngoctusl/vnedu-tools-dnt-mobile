import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/app_shared_data_store.dart';
import '../services/handwriting_doc_service.dart';
import '../services/teacher_gradebook_service.dart';
import '../utils/ppct_lookup_controller.dart';

/// Trợ lý Soạn Giáo án AI chuẩn Công văn 5512 ngay trong Quản lý Giáo án
/// Hỗ trợ 2 chế độ song song:
/// 1. Dùng tài khoản Gemini sẵn có (Không cần API Key): tự tạo Prompt chuẩn 5512 -> chép & mở
///    gemini.google.com qua Chrome Custom Tabs (dùng tài khoản Google đã đăng nhập trên máy) ->
///    dán kết quả về để tự đóng gói .docx chuẩn NĐ 30/2020 & đẩy vào luồng nộp vnEdu.
/// 2. Tự động 1 chạm qua Gemini API Key (dùng chung Key với mục Quét chữ viết tay): gọi trực tiếp
///    gemini-2.5-flash / gemini-2.5-pro -> xem trước, chỉnh sửa, mở rộng & xuất .docx ngay.
class GiaoAnAiGeneratorTab extends StatefulWidget {
  final List<Map<String, dynamic>> monHocs;
  final List<Map<String, dynamic>> khoiHocs;
  final Future<String> Function({
    required String mon,
    required String khoi,
    required String tiet,
  })? onLookupPpct;
  final void Function({
    required String title,
    required String monName,
    required String khoi,
    required String savedDocxPath,
  })? onCreateVnEduWithFile;

  const GiaoAnAiGeneratorTab({
    super.key,
    this.monHocs = const [],
    this.khoiHocs = const [],
    this.onLookupPpct,
    this.onCreateVnEduWithFile,
  });

  @override
  State<GiaoAnAiGeneratorTab> createState() => _GiaoAnAiGeneratorTabState();
}

class _AiLessonHistory {
  final String id;
  final String title;
  final String mon;
  final String khoi;
  final String tiet;
  final String content;
  final String updatedAt;

  const _AiLessonHistory({
    required this.id,
    required this.title,
    required this.mon,
    required this.khoi,
    required this.tiet,
    required this.content,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'mon': mon,
        'khoi': khoi,
        'tiet': tiet,
        'content': content,
        'updatedAt': updatedAt,
      };

  static _AiLessonHistory fromJson(Map<String, dynamic> m) => _AiLessonHistory(
        id: (m['id'] ?? '').toString(),
        title: (m['title'] ?? '').toString(),
        mon: (m['mon'] ?? '').toString(),
        khoi: (m['khoi'] ?? '').toString(),
        tiet: (m['tiet'] ?? '').toString(),
        content: (m['content'] ?? '').toString(),
        updatedAt: (m['updatedAt'] ?? '').toString(),
      );
}

class _GiaoAnAiGeneratorTabState extends State<GiaoAnAiGeneratorTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  static const String _kHistoryPref = 'dnt_giao_an_ai_history_v1';

  // 0: Dùng tài khoản Gemini sẵn có (Không cần Key) | 1: Tự động 1 chạm (Gemini API Key)
  int _aiMode = 0;
  String _selectedModel = 'gemini-2.5-flash';
  String _selectedBook = 'Kết nối tri thức với cuộc sống';

  final TextEditingController _monCtrl = TextEditingController();
  final TextEditingController _khoiCtrl = TextEditingController(text: '7');
  final TextEditingController _tietPpctCtrl = TextEditingController(text: '1');
  final TextEditingController _soTietCtrl = TextEditingController(text: '1');
  final TextEditingController _tenBaiCtrl = TextEditingController();
  final TextEditingController _yeuCauRiengCtrl = TextEditingController();
  final TextEditingController _apiKeyCtrl = TextEditingController();
  final TextEditingController _resultCtrl = TextEditingController();

  bool _includeWorksheet = true;
  bool _includeQuiz = true;
  bool _includeDigitalSkill = false;
  bool _forRuralStudents = false;
  bool _includeAdminHeader = false;

  bool _hasSavedKey = false;
  bool _showKeyText = false;
  bool _generating = false;
  bool _exporting = false;
  final PpctLookupController _ppctCtrl = PpctLookupController();
  String? _statusMsg;
  String? _errorMsg;
  String? _lastDocxPath;

  List<_AiLessonHistory> _history = [];

  static const List<String> _bookSeries = [
    'Kết nối tri thức với cuộc sống',
    'Chân trời sáng tạo',
    'Cánh Diều',
    'Chương trình GDPT 2018 khác',
  ];

  @override
  void initState() {
    super.initState();
    _initDefaults();
  }

  Future<void> _initDefaults() async {
    if (widget.monHocs.isNotEmpty) {
      final firstMon = (widget.monHocs.first['ten'] ??
              widget.monHocs.first['name'] ??
              widget.monHocs.first['mon_hoc'] ??
              '')
          .toString()
          .trim();
      if (firstMon.isNotEmpty && _monCtrl.text.isEmpty) {
        _monCtrl.text = firstMon;
      }
    }
    if (widget.khoiHocs.isNotEmpty) {
      final firstKhoi = (widget.khoiHocs.first['id'] ??
              widget.khoiHocs.first['khoi'] ??
              '')
          .toString()
          .trim();
      if (firstKhoi.isNotEmpty) {
        _khoiCtrl.text = firstKhoi;
      }
    }

    final key = (await TeacherGradebookService.instance.getGeminiApiKey()).trim();
    final prefs = await SharedPreferences.getInstance();
    final rawHist = prefs.getString(_kHistoryPref);
    final loadedHist = <_AiLessonHistory>[];
    if (rawHist != null && rawHist.isNotEmpty) {
      try {
        final list = jsonDecode(rawHist);
        if (list is List) {
          for (final it in list) {
            if (it is Map) {
              loadedHist.add(_AiLessonHistory.fromJson(Map<String, dynamic>.from(it)));
            }
          }
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _hasSavedKey = key.isNotEmpty;
      _apiKeyCtrl.text = key;
      if (_hasSavedKey) _aiMode = 1;
      _history = loadedHist;
    });
  }

  @override
  void dispose() {
    _ppctCtrl.dispose();
    _monCtrl.dispose();
    _khoiCtrl.dispose();
    _tietPpctCtrl.dispose();
    _soTietCtrl.dispose();
    _tenBaiCtrl.dispose();
    _yeuCauRiengCtrl.dispose();
    _apiKeyCtrl.dispose();
    _resultCtrl.dispose();
    super.dispose();
  }

  Future<PpctLookupOutcome> _fetchAiPpct() async {
    final mon = _monCtrl.text.trim();
    final khoi = _khoiCtrl.text.trim();
    final tiet = _tietPpctCtrl.text.trim();
    final tb = (await widget.onLookupPpct!(mon: mon, khoi: khoi, tiet: tiet)).trim();
    return PpctLookupOutcome(
      ok: true,
      title: tb,
      apiName: 'MOBILE_GADT_GET_PPCT',
    );
  }

  void _schedulePpctLookup() {
    if (widget.onLookupPpct == null) return;
    if (_tietPpctCtrl.text.trim().isEmpty || _monCtrl.text.trim().isEmpty) {
      _ppctCtrl.cancel();
      if (mounted) setState(() {});
      return;
    }
    _ppctCtrl.schedule(
      delay: const Duration(milliseconds: 500),
      fetcher: _fetchAiPpct,
      onApplyTitle: (tb) => _tenBaiCtrl.text = tb,
      onStateChanged: () {
        if (mounted) setState(() {});
      },
    );
  }

  Future<void> _runPpctLookup({bool forceOverwrite = false}) async {
    if (widget.onLookupPpct == null) return;
    final mon = _monCtrl.text.trim();
    final tiet = _tietPpctCtrl.text.trim();
    if (mon.isEmpty || tiet.isEmpty) return;
    await _ppctCtrl.runNow(
      fetcher: _fetchAiPpct,
      onApplyTitle: (tb) => _tenBaiCtrl.text = tb,
      onStateChanged: () {
        if (mounted) setState(() {});
      },
      forceOverwrite: forceOverwrite,
    );
  }

  String _buildLessonPrompt({String extraInstruction = ''}) {
    final mon = _monCtrl.text.trim().isEmpty ? 'Tin học' : _monCtrl.text.trim();
    final khoi = _khoiCtrl.text.trim().isEmpty ? '7' : _khoiCtrl.text.trim();
    final tiet = _tietPpctCtrl.text.trim();
    final soTiet = _soTietCtrl.text.trim().isEmpty ? '1' : _soTietCtrl.text.trim();
    final tenBai = _tenBaiCtrl.text.trim();
    final yeuCau = _yeuCauRiengCtrl.text.trim();
    final st = AppSharedDataStore.instance;

    final buf = StringBuffer();
    buf.writeln('Hãy soạn Kế hoạch bài dạy (Giáo án) hoàn chỉnh, chi tiết, đúng chuẩn Công văn 5512/BGDĐT-GDTrH:');
    buf.writeln('- Môn học: $mon — Lớp/Khối: $khoi');
    buf.writeln('- Bộ sách: $_selectedBook');
    if (tenBai.isNotEmpty) buf.writeln('- Tên bài dạy / Chủ đề: $tenBai');
    if (tiet.isNotEmpty) buf.writeln('- Tiết theo PPCT: $tiet');
    buf.writeln('- Thời lượng: $soTiet tiết');
    if (_includeAdminHeader) {
      if (st.effectiveSchoolName.isNotEmpty) buf.writeln('- Trường: ${st.effectiveSchoolName}');
      if (st.effectiveDepartment.isNotEmpty) buf.writeln('- Tổ chuyên môn: ${st.effectiveDepartment}');
      if (st.effectiveTeacherName.isNotEmpty) buf.writeln('- Giáo viên soạn: ${st.effectiveTeacherName}');
    }

    buf.writeln('\nYêu cầu cấu trúc và trình bày bắt buộc:');
    if (!_includeAdminHeader) {
      buf.writeln('1. Bắt đầu trực tiếp ngay từ Tiêu đề Bài học/Chủ đề. KHÔNG tạo bảng khung hành chính đầu trang (Trường/Tổ/Họ tên GV) và KHÔNG tạo khối ký duyệt cuối trang.');
    } else {
      buf.writeln('1. Có tiêu đề hành chính đầu trang gọn gàng và khối ký duyệt cuối trang.');
    }
    buf.writeln('2. Phần I. MỤC TIÊU: trình bày rõ 1. Về kiến thức, 2. Về năng lực (năng lực chung & năng lực đặc thù), 3. Về phẩm chất — mỗi ý tách thành 1 gạch đầu dòng (-) ngắn gọn, cụ thể, đo lường được.');
    buf.writeln('3. Phần II. THIẾT BỊ DẠY HỌC VÀ HỌC LIỆU (Giáo viên & Học sinh).');
    buf.writeln('4. Phần III. TIẾN TRÌNH DẠY HỌC gồm đủ 4 hoạt động: Hoạt động 1: Mở đầu (Xác định vấn đề); Hoạt động 2: Hình thành kiến thức mới; Hoạt động 3: Luyện tập; Hoạt động 4: Vận dụng.');
    buf.writeln('   Mỗi hoạt động trình bày đủ 4 mục: a) Mục tiêu; b) Nội dung; c) Sản phẩm; d) Tổ chức thực hiện (gồm 4 bước: Chuyển giao nhiệm vụ, Thực hiện nhiệm vụ, Báo cáo thảo luận, Kết luận nhận định).');
    buf.writeln('   Trong các hoạt động chính, dùng bảng Markdown 2 cột rõ ràng: | Hoạt động của GV và HS | Dự kiến sản phẩm |.');
    buf.writeln('5. KHÔNG dùng đường kẻ ngang trang trí (---) dưới các tiêu đề mục I, II, III, IV.');
    if (_includeWorksheet) {
      buf.writeln('6. Bổ sung mục PHỤ LỤC: Phiếu học tập thiết kế sẵn câu hỏi/bài tập ngắn gọn, học sinh có thể điền trực tiếp.');
    }
    if (_includeQuiz) {
      buf.writeln('7. Bổ sung 5–8 câu hỏi trắc nghiệm khách quan (4 phương án A, B, C, D) kèm bảng đáp án cuối bài.');
    }
    if (_includeDigitalSkill) {
      buf.writeln('- Tích hợp phát triển Năng lực số (theo Khung năng lực số học sinh phổ thông) vào mục tiêu và hoạt động thực hành.');
    }
    if (_forRuralStudents) {
      buf.writeln('- Ngôn ngữ gần gũi, ví dụ thực tế phù hợp học sinh vùng sâu/vùng khó khăn, phân hóa câu hỏi từ dễ đến khá.');
    }
    if (yeuCau.isNotEmpty) {
      buf.writeln('- Yêu cầu bổ sung của giáo viên: $yeuCau');
    }
    if (extraInstruction.isNotEmpty) {
      buf.writeln('- Yêu cầu điều chỉnh thêm: $extraInstruction');
    }
    buf.writeln('\nChỉ trả về đúng nội dung Kế hoạch bài dạy bằng tiếng Việt, không kèm lời chào hay giải thích thừa.');
    return buf.toString().trim();
  }

  Future<void> _openExternalBrowser(String url) async {
    try {
      final browser = ChromeSafariBrowser();
      await browser.open(url: WebUri(url));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không mở được trình duyệt tự động ($e). Link đã sẵn để mở trên Chrome.')),
      );
    }
  }

  Future<void> _copyPromptAndOpenGemini() async {
    if (_tenBaiCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng nhập Tên bài dạy trước khi gửi sang Gemini.')),
      );
      return;
    }
    final prompt = _buildLessonPrompt();
    await Clipboard.setData(ClipboardData(text: prompt));
    if (!mounted) return;
    setState(() {
      _statusMsg = 'Đã chép Prompt chuẩn 5512 vào bộ nhớ tạm. Dán vào ô chat Gemini, chờ soạn xong rồi sao chép câu trả lời và bấm "Dán kết quả từ Clipboard".';
      _errorMsg = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã chép Prompt chuẩn 5512 — đang mở Gemini...')),
    );
    await _openExternalBrowser('https://gemini.google.com/app');
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final txt = (data?.text ?? '').trim();
    if (!mounted) return;
    if (txt.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Clipboard đang trống. Hãy sao chép giáo án từ Gemini trước.')),
      );
      return;
    }
    setState(() {
      _resultCtrl.text = txt;
      _statusMsg = 'Đã dán giáo án (${txt.length} ký tự). Bạn có thể chỉnh sửa rồi bấm "Xuất .docx".';
      _errorMsg = null;
    });
    await _saveToHistory();
  }

  Future<void> _saveApiKey() async {
    final k = _apiKeyCtrl.text.trim();
    await TeacherGradebookService.instance.saveGeminiApiKey(k);
    if (!mounted) return;
    setState(() {
      _hasSavedKey = k.isNotEmpty;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          k.isNotEmpty
              ? 'Đã lưu Gemini API Key (dùng chung toàn app).'
              : 'Đã xóa Gemini API Key.',
        ),
      ),
    );
  }

  Future<void> _generateWithGeminiApi({String refineInstruction = ''}) async {
    if (_generating) return;
    final apiKey = _apiKeyCtrl.text.trim();
    if (apiKey.isEmpty) {
      setState(() => _errorMsg = 'Chưa có Gemini API Key. Hãy nhập Key hoặc chuyển sang chế độ "Dùng tài khoản Gemini sẵn có".');
      return;
    }
    if (_tenBaiCtrl.text.trim().isEmpty && refineInstruction.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng nhập Tên bài dạy trước khi soạn.')),
      );
      return;
    }

    setState(() {
      _generating = true;
      _errorMsg = null;
      _statusMsg = 'Đang gọi $_selectedModel soạn giáo án chuẩn Công văn 5512...';
    });

    final prompt = refineInstruction.isNotEmpty && _resultCtrl.text.trim().isNotEmpty
        ? 'Dưới đây là bản Kế hoạch bài dạy hiện có:\n\n${_resultCtrl.text.trim()}\n\n'
            'Hãy chỉnh sửa/bổ sung theo yêu cầu sau và trả về toàn bộ bản giáo án hoàn chỉnh chuẩn Công văn 5512 (không thêm lời giải thích thừa): $refineInstruction'
        : _buildLessonPrompt();

    final models = <String>[
      _selectedModel,
      if (_selectedModel != 'gemini-2.5-flash') 'gemini-2.5-flash',
      'gemini-2.0-flash',
    ];

    String? generated;
    String? lastErr;

    for (final model in models) {
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
        );
        final body = jsonEncode({
          'contents': [
            {
              'parts': [
                {'text': prompt}
              ]
            }
          ],
          'generationConfig': {
            'temperature': 0.55,
            'maxOutputTokens': 8192,
          },
        });
        final resp = await http
            .post(uri, headers: {'Content-Type': 'application/json'}, body: body)
            .timeout(const Duration(seconds: 75));

        if (resp.statusCode == 200) {
          final parsed = jsonDecode(resp.body);
          final candidates = parsed['candidates'];
          if (candidates is List && candidates.isNotEmpty) {
            final parts = candidates[0]['content']?['parts'];
            if (parts is List) {
              final text = parts
                  .map((p) => (p is Map ? (p['text'] ?? '') : '').toString())
                  .join('\n')
                  .trim();
              if (text.isNotEmpty) {
                generated = text;
                break;
              }
            }
          }
          lastErr = 'Gemini ($model) trả về nội dung trống.';
        } else {
          String msg = 'HTTP ${resp.statusCode}';
          try {
            final errJson = jsonDecode(resp.body);
            final m = errJson['error']?['message']?.toString();
            if (m != null && m.isNotEmpty) msg = m;
          } catch (_) {}
          lastErr = 'Gemini ($model): $msg';
        }
      } catch (e) {
        lastErr = 'Lỗi kết nối ($model): $e';
      }
    }

    if (!mounted) return;
    if (generated != null && generated.isNotEmpty) {
      setState(() {
        _generating = false;
        _resultCtrl.text = generated!;
        _statusMsg = 'Đã soạn xong giáo án chuẩn Công văn 5512 (${generated.length} ký tự).';
        _errorMsg = null;
      });
      await _saveToHistory();
    } else {
      setState(() {
        _generating = false;
        _errorMsg = lastErr ?? 'Không gọi được Gemini API. Bạn có thể chuyển sang chế độ Dùng tài khoản Gemini sẵn có.';
        _statusMsg = null;
      });
    }
  }

  Future<void> _saveToHistory() async {
    final content = _resultCtrl.text.trim();
    if (content.isEmpty) return;
    final now = DateTime.now();
    final ts = '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final item = _AiLessonHistory(
      id: '${now.millisecondsSinceEpoch}',
      title: _tenBaiCtrl.text.trim().isNotEmpty ? _tenBaiCtrl.text.trim() : 'Giáo án AI',
      mon: _monCtrl.text.trim(),
      khoi: _khoiCtrl.text.trim(),
      tiet: _tietPpctCtrl.text.trim(),
      content: content,
      updatedAt: ts,
    );
    final next = [item, ..._history.where((e) => e.title != item.title || e.tiet != item.tiet)].take(10).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kHistoryPref, jsonEncode(next.map((e) => e.toJson()).toList()));
    if (!mounted) return;
    setState(() => _history = next);
  }

  String _sanitizeFilename(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.isEmpty ? 'Giao_an_5512' : cleaned;
  }

  String _buildSuggestedDocxFilename() {
    final mon = _monCtrl.text.trim();
    final khoi = _khoiCtrl.text.trim();
    final tiet = _tietPpctCtrl.text.trim();
    final ten = _tenBaiCtrl.text.trim();
    final parts = <String>[
      if (mon.isNotEmpty) mon,
      if (khoi.isNotEmpty) khoi,
      if (tiet.isNotEmpty) 'Tiet $tiet',
      if (mon.isEmpty && ten.isNotEmpty) ten,
    ];
    final base = _sanitizeFilename(parts.join(' '));
    return '$base.docx';
  }

  Future<File?> _writeDocxFile() async {
    final content = _resultCtrl.text.trim();
    if (content.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chưa có nội dung giáo án để xuất file Word.')),
      );
      return null;
    }
    final title = _tenBaiCtrl.text.trim();
    final bytes = HandwritingDocService.buildDocxBytes(
      title: title,
      content: content,
    );
    final dir = await getApplicationDocumentsDirectory();
    final outDir = Directory('${dir.path}/giao_an_ai');
    if (!await outDir.exists()) {
      await outDir.create(recursive: true);
    }
    final fileName = _buildSuggestedDocxFilename();
    final file = File('${outDir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    if (mounted) {
      setState(() => _lastDocxPath = file.path);
    }
    return file;
  }

  Future<void> _exportAndShareDocx() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final file = await _writeDocxFile();
      if (file == null || !mounted) return;
      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'Giáo án chuẩn 5512: ${_tenBaiCtrl.text.trim()}',
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportAndOpenVnEduSubmit() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final file = await _writeDocxFile();
      if (file == null || !mounted) return;
      widget.onCreateVnEduWithFile?.call(
        title: _tenBaiCtrl.text.trim().isNotEmpty
            ? _tenBaiCtrl.text.trim()
            : _buildSuggestedDocxFilename().replaceAll('.docx', ''),
        monName: _monCtrl.text.trim(),
        khoi: _khoiCtrl.text.trim(),
        savedDocxPath: file.path,
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cs = Theme.of(context).colorScheme;
    final accent = cs.primary;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Card 1: Chọn chế độ kết nối Gemini (2 chế độ song song)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded, color: accent, size: 20),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'Soạn Giáo án AI bằng Gemini (Chuẩn 5512)',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      avatar: const Icon(Icons.account_circle_outlined, size: 17),
                      label: const Text('Tài khoản Gemini sẵn có (Không Key)', style: TextStyle(fontSize: 12)),
                      selected: _aiMode == 0,
                      onSelected: (_) => setState(() => _aiMode = 0),
                    ),
                    ChoiceChip(
                      avatar: const Icon(Icons.bolt_rounded, size: 17),
                      label: Text(
                        _hasSavedKey ? 'Tự động 1 chạm (Đã có Key)' : 'Tự động 1 chạm (API Key)',
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: _aiMode == 1,
                      onSelected: (_) => setState(() => _aiMode = 1),
                    ),
                  ],
                ),
                if (_aiMode == 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Không cần API Key: app tự ghép Prompt chuẩn 5512 và mở thẳng Gemini trên Chrome (dùng tài khoản Google bạn đã đăng nhập sẵn). Soạn xong chỉ cần sao chép về đây để xuất file Word .docx.',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant, height: 1.35),
                  ),
                ] else ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _apiKeyCtrl,
                          obscureText: !_showKeyText,
                          decoration: InputDecoration(
                            labelText: 'Gemini API Key (dùng chung toàn app)',
                            border: const OutlineInputBorder(),
                            isDense: true,
                            suffixIcon: IconButton(
                              icon: Icon(_showKeyText ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18),
                              onPressed: () => setState(() => _showKeyText = !_showKeyText),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      FilledButton.tonal(
                        onPressed: _saveApiKey,
                        child: const Text('Lưu Key', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      DropdownButton<String>(
                        value: _selectedModel,
                        isDense: true,
                        items: const [
                          DropdownMenuItem(value: 'gemini-2.5-flash', child: Text('gemini-2.5-flash (Nhanh)', style: TextStyle(fontSize: 12))),
                          DropdownMenuItem(value: 'gemini-2.5-pro', child: Text('gemini-2.5-pro (Chuyên sâu)', style: TextStyle(fontSize: 12))),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _selectedModel = v);
                        },
                      ),
                      TextButton.icon(
                        onPressed: () => _openExternalBrowser('https://aistudio.google.com/apikey'),
                        icon: const Icon(Icons.key_rounded, size: 16),
                        label: const Text('Lấy Key miễn phí (AI Studio)', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Card 2: Thông tin bài dạy
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Thông tin bài dạy', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _monCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Môn học',
                          hintText: 'VD: Tin học, Toán...',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (_) => _schedulePpctLookup(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _khoiCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Khối/Lớp',
                          hintText: 'VD: 7',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (_) => _schedulePpctLookup(),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _tietPpctCtrl,
                        decoration: InputDecoration(
                          labelText: 'Tiết PPCT',
                          hintText: 'VD: 15 hoặc 15-16',
                          border: const OutlineInputBorder(),
                          isDense: true,
                          suffixIcon: widget.onLookupPpct == null
                              ? null
                              : (_ppctCtrl.isLoading
                                  ? const Padding(
                                      padding: EdgeInsets.all(10),
                                      child: SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      ),
                                    )
                                  : IconButton(
                                      tooltip: 'Tra tên bài PPCT',
                                      icon: const Icon(Icons.auto_fix_high_rounded, size: 17),
                                      onPressed: () => _runPpctLookup(forceOverwrite: true),
                                    )),
                        ),
                        onChanged: (_) => _schedulePpctLookup(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _soTietCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Số tiết',
                          hintText: '1',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: _selectedBook,
                  isDense: true,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Bộ sách giáo khoa',
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  ),
                  items: _bookSeries
                      .map((b) => DropdownMenuItem(value: b, child: Text(b, style: const TextStyle(fontSize: 12.5))))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedBook = v);
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _tenBaiCtrl,
                  onChanged: (v) => _ppctCtrl.markManualTitle(v),
                  decoration: InputDecoration(
                    labelText: _ppctCtrl.isLoading
                        ? 'Tên bài dạy / Chủ đề * (Đang tra PPCT...)'
                        : 'Tên bài dạy / Chủ đề *',
                    hintText: 'VD: Bài 8: Công cụ hỗ trợ tính toán',
                    helperText: _ppctCtrl.statusMessage.isNotEmpty
                        ? _ppctCtrl.statusMessage
                        : null,
                    helperStyle: TextStyle(
                      fontSize: 11.5,
                      color: _ppctCtrl.isError ? Colors.redAccent : Colors.orange,
                    ),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _yeuCauRiengCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Yêu cầu bổ sung (tùy chọn)',
                    hintText: 'VD: Nhấn mạnh thực hành trên máy tính, kèm rubrics đánh giá...',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    FilterChip(
                      label: const Text('Phiếu học tập', style: TextStyle(fontSize: 11.5)),
                      selected: _includeWorksheet,
                      onSelected: (v) => setState(() => _includeWorksheet = v),
                    ),
                    FilterChip(
                      label: const Text('Câu hỏi trắc nghiệm', style: TextStyle(fontSize: 11.5)),
                      selected: _includeQuiz,
                      onSelected: (v) => setState(() => _includeQuiz = v),
                    ),
                    FilterChip(
                      label: const Text('Tích hợp Năng lực số', style: TextStyle(fontSize: 11.5)),
                      selected: _includeDigitalSkill,
                      onSelected: (v) => setState(() => _includeDigitalSkill = v),
                    ),
                    FilterChip(
                      label: const Text('HS vùng khó', style: TextStyle(fontSize: 11.5)),
                      selected: _forRuralStudents,
                      onSelected: (v) => setState(() => _forRuralStudents = v),
                    ),
                    FilterChip(
                      label: const Text('Khung hành chính đầu/cuối', style: TextStyle(fontSize: 11.5)),
                      selected: _includeAdminHeader,
                      onSelected: (v) => setState(() => _includeAdminHeader = v),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_aiMode == 0)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _copyPromptAndOpenGemini,
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        icon: const Icon(Icons.open_in_new_rounded, size: 17),
                        label: const Text('Chép Prompt & Mở Gemini'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _pasteFromClipboard,
                        icon: const Icon(Icons.content_paste_go_rounded, size: 17),
                        label: const Text('Dán kết quả từ Clipboard'),
                      ),
                    ],
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _generating ? null : () => _generateWithGeminiApi(),
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        icon: _generating
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.auto_awesome_rounded, size: 17),
                        label: Text(_generating ? 'Đang soạn...' : 'Tự động soạn bằng Gemini'),
                      ),
                      if (_resultCtrl.text.trim().isNotEmpty && !_generating)
                        OutlinedButton.icon(
                          onPressed: () => _generateWithGeminiApi(
                            refineInstruction: 'Viết chi tiết hơn các câu hỏi gợi mở và dự kiến sản phẩm học sinh trong bảng 2 cột.',
                          ),
                          icon: const Icon(Icons.tune_rounded, size: 16),
                          label: const Text('Viết sâu hơn'),
                        ),
                    ],
                  ),
                if (_statusMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(_statusMsg!, style: TextStyle(fontSize: 12, color: Colors.green.shade700, fontWeight: FontWeight.w600)),
                ],
                if (_errorMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(_errorMsg!, style: TextStyle(fontSize: 12, color: cs.error, fontWeight: FontWeight.w600)),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Card 3: Xem trước, Chỉnh sửa & Xuất .docx / Nộp vnEdu
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Bản thảo Giáo án (có thể sửa trực tiếp)',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                      ),
                    ),
                    if (_resultCtrl.text.trim().isNotEmpty)
                      IconButton(
                        tooltip: 'Sao chép nội dung',
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: _resultCtrl.text.trim()));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Đã sao chép toàn bộ giáo án.')),
                          );
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _resultCtrl,
                  maxLines: 14,
                  minLines: 8,
                  style: const TextStyle(fontSize: 12.6, height: 1.4),
                  decoration: const InputDecoration(
                    hintText: 'Nội dung giáo án chuẩn Công văn 5512 sẽ hiện ở đây (hoặc dán từ Gemini vào)...',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: (_exporting || _resultCtrl.text.trim().isEmpty) ? null : _exportAndShareDocx,
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF059669)),
                      icon: const Icon(Icons.description_rounded, size: 17),
                      label: Text(_exporting ? 'Đang tạo .docx...' : 'Xuất & Chia sẻ .docx'),
                    ),
                    if (widget.onCreateVnEduWithFile != null)
                      FilledButton.tonalIcon(
                        onPressed: (_exporting || _resultCtrl.text.trim().isEmpty) ? null : _exportAndOpenVnEduSubmit,
                        icon: const Icon(Icons.cloud_upload_rounded, size: 17),
                        label: const Text('Lưu .docx & Mở nộp vnEdu'),
                      ),
                  ],
                ),
                if (_lastDocxPath != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Tệp Word vừa tạo: ${_lastDocxPath!.split('/').last} (A4, Times New Roman 13pt, lề NĐ 30/2020)',
                    style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
        ),

        // Card 4: Lịch sử giáo án AI gần đây
        if (_history.isNotEmpty) ...[
          const SizedBox(height: 10),
          const Text('Giáo án AI đã soạn gần đây', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
          const SizedBox(height: 6),
          ..._history.map((h) => Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.history_edu_rounded, color: accent),
                  title: Text(h.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  subtitle: Text(
                    '${h.mon.isNotEmpty ? h.mon : 'Môn'} • Khối ${h.khoi}${h.tiet.isNotEmpty ? ' • Tiết ${h.tiet}' : ''} • ${h.updatedAt}',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    setState(() {
                      _tenBaiCtrl.text = h.title;
                      if (h.mon.isNotEmpty) _monCtrl.text = h.mon;
                      if (h.khoi.isNotEmpty) _khoiCtrl.text = h.khoi;
                      if (h.tiet.isNotEmpty) _tietPpctCtrl.text = h.tiet;
                      _resultCtrl.text = h.content;
                      _statusMsg = 'Đã mở lại giáo án "${h.title}" từ lịch sử.';
                    });
                  },
                ),
              )),
        ],
      ],
    );
  }
}
