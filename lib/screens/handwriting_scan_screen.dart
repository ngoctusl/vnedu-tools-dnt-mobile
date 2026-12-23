import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/background_permission_service.dart';
import '../services/handwriting_doc_service.dart';
import '../services/teacher_gradebook_service.dart';
import 'double_sheet_crop_dialog.dart';
import 'scan_filter_dialog.dart';

class HandwritingScanScreen extends StatefulWidget {
  final int openTrigger;

  const HandwritingScanScreen({
    super.key,
    this.openTrigger = 0,
  });

  @override
  State<HandwritingScanScreen> createState() => _HandwritingScanScreenState();
}

class _HandwritingScanScreenState extends State<HandwritingScanScreen> {
  final BackgroundPermissionService _bg = BackgroundPermissionService.instance;
  final HandwritingDocService _docSvc = HandwritingDocService();
  final TeacherGradebookService _gradeSvc = TeacherGradebookService.instance;

  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _contentCtrl = TextEditingController();
  final FocusNode _contentFocus = FocusNode();

  final List<String> _pagesB64 = [];
  final List<Uint8List> _pagesBytes = [];
  final List<String> _rawPagesB64 = [];
  final List<Uint8List> _rawPagesBytes = [];
  final List<int> _pageVersions = [];
  final List<String> _undoStack = [];
  List<HandwritingDocItem> _savedDocs = [];

  String _currentDocId = '';
  String _engine = 'offline'; // 'offline' | 'gemini'
  String _outputMode = 'docx'; // 'pdf' | 'docx' | 'xlsx'
  bool _exportingPdf = false;
  bool _exportingXlsx = false;
  bool _hwReady = false;
  double _hwSizeMb = 0.0;
  bool _downloadingModel = false;
  bool _scanning = false;
  bool _cleaningAll = false;
  bool _exportingWord = false;
  bool _hasGeminiKey = false;
  bool _autoOcr = false;
  bool _lockNormalPage1Size = false;
  bool _autoFilterOnCapture = true;
  bool _xlsxTableView = true;
  double _editorFontSize = 15.0;
  double _doubleSheetRatio = 0.707; // mặc định A4/A3 gấp đôi, tự cập nhật từ T1
  double _normalLockedRatio = 0.707;
  String _lastScanMeta = '';
  Timer? _autoSaveTimer;

  static const int _kMaxPages = 30;
  static const String _prefAutoOcr = 'dnt_scan_auto_ocr_v1';
  static const String _prefPreserveLayout = 'dnt_scan_preserve_layout_v1';
  bool _preserveWordLayout = true;
  bool _importingPdf = false;
  static const String _prefLockPage1 = 'dnt_scan_lock_page1_v1';
  static const String _prefAutoFilter = 'dnt_scan_auto_filter_v1';

  @override
  void initState() {
    super.initState();
    _currentDocId = 'doc_${DateTime.now().millisecondsSinceEpoch}';
    _initScreen();
  }

  @override
  void didUpdateWidget(covariant HandwritingScanScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.openTrigger != widget.openTrigger) {
      _refreshStatus();
    }
  }

  @override
  void dispose() {
    _autoSaveTimer?.cancel();
    _titleCtrl.dispose();
    _contentCtrl.dispose();
    _contentFocus.dispose();
    super.dispose();
  }

  Future<void> _initScreen() async {
    await _refreshStatus();
    final prefs = await SharedPreferences.getInstance();
    final docs = await _docSvc.loadDocs();
    if (!mounted) return;
    setState(() {
      _savedDocs = docs;
      _autoOcr = prefs.getBool(_prefAutoOcr) ?? false;
      _preserveWordLayout = prefs.getBool(_prefPreserveLayout) ?? true;
      _lockNormalPage1Size = prefs.getBool(_prefLockPage1) ?? false;
      _autoFilterOnCapture = prefs.getBool(_prefAutoFilter) ?? true;
    });
  }

  Future<void> _toggleScanPref(String key, bool value, VoidCallback apply) async {
    setState(apply);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
    } catch (_) {}
  }

  Future<void> _appendCapturedPages(
    List<String> rawB64List,
    List<Uint8List> rawBytesList, {
    bool applyPage1Lock = false,
    bool applyAutoFilter = false,
    String? successToast,
  }) async {
    if (rawB64List.isEmpty || !mounted) return;
    final addedRawB64 = <String>[];
    final addedRawBytes = <Uint8List>[];
    final addedDisplayB64 = <String>[];
    final addedDisplayBytes = <Uint8List>[];
    final addedVersions = <int>[];

    for (int i = 0; i < rawB64List.length; i++) {
      if (_pagesB64.length + addedDisplayB64.length >= _kMaxPages) break;
      var curB64 = rawB64List[i];
      var curBytes = rawBytesList[i];

      final isVeryFirstPage = _pagesB64.isEmpty && addedDisplayB64.isEmpty;
      if (isVeryFirstPage) {
        final r = await _decodeAspectRatio(curBytes);
        if (r != null) _normalLockedRatio = r;
      } else if (applyPage1Lock && _lockNormalPage1Size) {
        final cropped = await _bg.autoCropDoubleSheetPage(
          base64: curB64,
          side: 'single',
          aspectRatio: _normalLockedRatio,
        );
        if (cropped != null &&
            cropped['ok'] == true &&
            (cropped['base64'] ?? '').toString().isNotEmpty) {
          curB64 = cropped['base64'].toString();
          curBytes = base64Decode(curB64);
        }
      }

      final rawSaveB64 = curB64;
      final rawSaveBytes = curBytes;
      var dispB64 = curB64;
      var dispBytes = curBytes;

      if (applyAutoFilter && _autoFilterOnCapture) {
        final flt = await _bg.applyScanFilter(base64: curB64, mode: 'auto');
        if (flt != null &&
            flt['ok'] == true &&
            (flt['base64'] ?? '').toString().isNotEmpty) {
          dispB64 = flt['base64'].toString();
          dispBytes = base64Decode(dispB64);
        }
      }

      addedRawB64.add(rawSaveB64);
      addedRawBytes.add(rawSaveBytes);
      addedDisplayB64.add(dispB64);
      addedDisplayBytes.add(dispBytes);
      addedVersions.add(1);
    }

    if (addedDisplayB64.isEmpty || !mounted) return;
    setState(() {
      _rawPagesB64.addAll(addedRawB64);
      _rawPagesBytes.addAll(addedRawBytes);
      _pagesB64.addAll(addedDisplayB64);
      _pagesBytes.addAll(addedDisplayBytes);
      _pageVersions.addAll(addedVersions);
    });
    if (successToast != null && successToast.isNotEmpty) {
      _toast(successToast);
    }
    if (_autoOcr && _outputMode != 'pdf' && !_scanning) {
      await _runScan(append: _contentCtrl.text.trim().isNotEmpty);
    }
  }

  Future<void> _refreshStatus() async {
    try {
      final st = await _bg.getOfflineOcrStatus();
      final key = await _gradeSvc.getGeminiApiKey();
      if (!mounted) return;
      setState(() {
        _hwReady = st['hwReady'] == true;
        _hwSizeMb = (st['hwSizeMb'] as num?)?.toDouble() ?? 0.0;
        _hasGeminiKey = key.trim().isNotEmpty;
      });
    } catch (_) {}
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor:
            isError ? const Color(0xFFDC2626) : const Color(0xFF0F766E),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _scheduleAutoSave() {
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(const Duration(milliseconds: 900), () {
      _persistCurrentDoc(silent: true);
    });
  }

  Future<void> _persistCurrentDoc({bool silent = false}) async {
    final title = _titleCtrl.text.trim();
    final content = _contentCtrl.text.trim();
    if (title.isEmpty && content.isEmpty) return;

    final item = HandwritingDocItem(
      id: _currentDocId,
      title: title.isEmpty ? _deriveDefaultTitle(content) : title,
      content: _contentCtrl.text,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      pageCount: _pagesB64.length,
      engine: _engine,
    );
    await _docSvc.saveDoc(item);
    final docs = await _docSvc.loadDocs();
    if (!mounted) return;
    setState(() {
      _savedDocs = docs;
    });
    if (!silent) {
      _toast('Đã lưu bản thảo văn bản.');
    }
  }

  String _stripLayoutDirectives(String raw) {
    return raw
        .replaceAll(RegExp(r'\[(?:HEADER_2COL|/HEADER_2COL|CENTER|RIGHT|LEFT|PAGE_BREAK)\]'), ' ')
        .replaceAll('||', ' ')
        .replaceAll(r'\\', ' ')
        .replaceAll('**', '')
        .replaceAll('__', '')
        .replaceAll(RegExp(r'^[#\-•*|\s]+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  String _deriveDefaultTitle(String content) {
    final firstLine = content
        .split('\n')
        .map(_stripLayoutDirectives)
        .firstWhere((e) => e.isNotEmpty, orElse: () => '');
    if (firstLine.isNotEmpty) {
      return firstLine.length > 42
          ? '${firstLine.substring(0, 42)}...'
          : firstLine;
    }
    final now = DateTime.now();
    return 'Văn bản scan ${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}';
  }

  void _removePageAt(int idx) {
    if (idx < 0 || idx >= _pagesB64.length) return;
    setState(() {
      _pagesB64.removeAt(idx);
      if (idx < _pagesBytes.length) _pagesBytes.removeAt(idx);
      if (idx < _rawPagesB64.length) _rawPagesB64.removeAt(idx);
      if (idx < _rawPagesBytes.length) _rawPagesBytes.removeAt(idx);
      if (idx < _pageVersions.length) _pageVersions.removeAt(idx);
    });
  }

  void _movePage(int from, int to) {
    if (from < 0 ||
        from >= _pagesB64.length ||
        to < 0 ||
        to >= _pagesB64.length ||
        from == to) {
      return;
    }
    setState(() {
      void swapList<T>(List<T> list) {
        if (from < list.length && to < list.length) {
          final item = list.removeAt(from);
          list.insert(to, item);
        }
      }
      swapList(_pagesB64);
      swapList(_pagesBytes);
      swapList(_rawPagesB64);
      swapList(_rawPagesBytes);
      swapList(_pageVersions);
    });
  }

  void _clearAllPages() {
    if (_pagesB64.isEmpty) return;
    setState(() {
      _pagesB64.clear();
      _pagesBytes.clear();
      _rawPagesB64.clear();
      _rawPagesBytes.clear();
      _pageVersions.clear();
    });
    _toast('Đã xóa toàn bộ danh sách trang ảnh.');
  }

  void _pushUndoSnapshot() {
    final cur = _contentCtrl.text;
    if (_undoStack.isEmpty || _undoStack.last != cur) {
      _undoStack.add(cur);
      if (_undoStack.length > 25) {
        _undoStack.removeAt(0);
      }
    }
  }

  void _undoEdit() {
    if (_undoStack.isEmpty) {
      _toast('Không có thao tác để hoàn tác.');
      return;
    }
    final prev = _undoStack.removeLast();
    setState(() {
      _contentCtrl.value = TextEditingValue(
        text: prev,
        selection: TextSelection.collapsed(offset: prev.length),
      );
    });
    _scheduleAutoSave();
  }

  Future<void> _scanAutoDocuments() async {
    final remaining = _kMaxPages - _pagesB64.length;
    if (remaining <= 0) {
      _toast('Đã đủ tối đa $_kMaxPages trang ảnh mỗi lần quét.');
      return;
    }
    final res = await _bg.scanDocumentPages(
      maxPages: remaining,
      allowGallery: true,
    );
    if (res == null) return;
    if (res['cancelled'] == true) return;
    if (res['fallback'] == true) {
      _toast('Thiết bị chưa hỗ trợ tự nhận diện giấy, chuyển sang camera thường...');
      await _pickImage('camera');
      return;
    }
    if (res['ok'] != true) {
      _toast(
        (res['error'] ?? 'Không quét được tài liệu tự động.').toString(),
        isError: true,
      );
      return;
    }
    final rawPages = res['pages'];
    if (rawPages is! List || rawPages.isEmpty) {
      _toast('Chưa nhận được trang ảnh nào từ bộ quét.', isError: true);
      return;
    }
    int added = 0;
    final newB64 = <String>[];
    final newBytes = <Uint8List>[];
    for (final p in rawPages) {
      if (p is! Map) continue;
      final b64 = (p['base64'] ?? '').toString();
      if (b64.isEmpty) continue;
      try {
        newBytes.add(base64Decode(b64));
        newB64.add(b64);
        added++;
      } catch (_) {}
    }
    if (added == 0 || !mounted) return;
    await _appendCapturedPages(
      newB64,
      newBytes,
      applyPage1Lock: false,
      applyAutoFilter: _autoFilterOnCapture,
      successToast: 'Đã quét tự động $added trang (đã cắt phẳng & tối ưu bộ lọc)!',
    );
  }

  Future<double?> _decodeAspectRatio(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final w = frame.image.width;
      final h = frame.image.height;
      frame.image.dispose();
      codec.dispose();
      if (w > 0 && h > 0) {
        return (w / h).clamp(0.50, 0.90);
      }
    } catch (_) {}
    return null;
  }

  Future<void> _openDoubleSheetWizard() async {
    final slotB64 = List<String?>.filled(4, null);
    final slotBytes = List<Uint8List?>.filled(4, null);
    final rawSlotB64 = List<String?>.filled(4, null);
    final rawSlotBytes = List<Uint8List?>.filled(4, null);
    double lockedRatio = _doubleSheetRatio;
    bool autoRunning = false;
    bool cancelAuto = false;
    bool skipWait = false;
    int flipDelaySec = 2;
    int? activeAutoIdx;
    int countdownLeft = 0;
    String autoStatusText = '';

    const stepLabels = [
      'T1 — Bìa (điểm & lời phê)',
      'T2 — Mở phẳng (nửa trái • gáy phải)',
      'T3 — Lia phải (nửa phải • gáy trái)',
      'T4 — Lật mặt sau như ban đầu',
    ];
    const transitionHints = [
      'Chuẩn bị chụp T1 (Bìa ngoài)...',
      'Mở phẳng tờ giấy đôi, hướng máy vào nửa TRÁI (T2)...',
      'Giữ nguyên tờ giấy, lia máy sang nửa PHẢI (T3)...',
      'Lật mặt sau tờ giấy như ban đầu để chụp T4...',
    ];

    Future<Map<String, dynamic>?> grabPhoto({
      required bool useMlKit,
      required bool fromGallery,
    }) async {
      if (useMlKit) {
        final res = await _bg.scanDocumentPages(maxPages: 1, allowGallery: true);
        if (res != null && res['ok'] == true && res['pages'] is List) {
          final pages = res['pages'] as List;
          if (pages.isNotEmpty && pages.first is Map) {
            final raw = (pages.first['base64'] ?? '').toString();
            if (raw.isNotEmpty) {
              return {'b64': raw, 'bytes': base64Decode(raw), 'fromMlKit': true};
            }
          }
        } else if (res != null && res['fallback'] == true) {
          final cam = await _bg.pickExamImage(source: 'camera');
          if (cam != null && cam['ok'] == true) {
            final raw = (cam['base64'] ?? '').toString();
            if (raw.isNotEmpty) {
              return {'b64': raw, 'bytes': base64Decode(raw), 'fromMlKit': false};
            }
          }
        }
        return null;
      }
      final img = await _bg.pickExamImage(
        source: fromGallery ? 'gallery' : 'camera',
      );
      if (img != null && img['ok'] == true) {
        final raw = (img['base64'] ?? '').toString();
        if (raw.isNotEmpty) {
          return {'b64': raw, 'bytes': base64Decode(raw), 'fromMlKit': false};
        }
      }
      return null;
    }

    Future<void> captureForSlot(
      BuildContext sheetCtx,
      StateSetter setSheetState,
      int idx, {
      required bool useMlKit,
      required bool fromGallery,
    }) async {
      final photo = await grabPhoto(useMlKit: useMlKit, fromGallery: fromGallery);
      if (photo == null || !sheetCtx.mounted) return;
      final b64 = photo['b64'] as String;
      final bytes = photo['bytes'] as Uint8List;

      // Mở dialog căn khung cắt: T1 giúp lấy/khóa tỉ lệ chuẩn, T2–T4 khóa đúng tỉ lệ T1
      final cropped = await showDialog<DoubleSheetCropResult>(
        context: sheetCtx,
        barrierDismissible: false,
        builder: (_) => DoubleSheetCropDialog(
          pageStep: idx + 1,
          rawBase64: b64,
          rawBytes: bytes,
          lockedAspectRatio: lockedRatio,
          bg: _bg,
        ),
      );
      if (cropped == null || !sheetCtx.mounted) return;

      setSheetState(() {
        rawSlotB64[idx] = b64;
        rawSlotBytes[idx] = bytes;
        slotB64[idx] = cropped.base64;
        slotBytes[idx] = cropped.bytes;
        if (idx == 0) {
          lockedRatio = cropped.aspectRatio.clamp(0.50, 0.90);
          _doubleSheetRatio = lockedRatio;
        }
      });
    }

    Future<void> runAutoSequence(
      BuildContext sheetCtx,
      StateSetter setSheetState,
    ) async {
      if (autoRunning) return;
      cancelAuto = false;
      skipWait = false;
      setSheetState(() {
        autoRunning = true;
        autoStatusText = 'Đang khởi chạy quét tự động T1 → T4...';
      });

      bool capturedAny = false;
      for (int idx = 0; idx < 4; idx++) {
        if (cancelAuto || !sheetCtx.mounted) break;
        if (slotB64[idx] != null) continue;

        // Giữa các trang (từ trang thứ 2 đã chụp trở đi): đếm ngược ngắn để kịp mở/lật giấy
        if (capturedAny && flipDelaySec > 0) {
          skipWait = false;
          for (int s = flipDelaySec; s >= 1; s--) {
            if (cancelAuto || skipWait || !sheetCtx.mounted) break;
            setSheetState(() {
              activeAutoIdx = idx;
              countdownLeft = s;
              autoStatusText = '${transitionHints[idx]} (tự mở sau ${s}s)';
            });
            await Future.delayed(const Duration(seconds: 1));
          }
          if (cancelAuto || !sheetCtx.mounted) break;
        }

        setSheetState(() {
          activeAutoIdx = idx;
          countdownLeft = 0;
          autoStatusText = 'Đang quét T${idx + 1}/4...';
        });

        final useMlKit = (idx == 0 || idx == 3);
        final photo = await grabPhoto(useMlKit: useMlKit, fromGallery: false);
        if (photo == null || !sheetCtx.mounted) {
          // Người dùng bấm hủy/Back ở camera -> dừng chuỗi tự động, giữ nguyên các trang đã chụp
          cancelAuto = true;
          break;
        }

        final rawB64 = photo['b64'] as String;
        final rawBytes = photo['bytes'] as Uint8List;
        String finalB64 = rawB64;
        Uint8List finalBytes = rawBytes;

        if (idx == 0) {
          final r = await _decodeAspectRatio(rawBytes);
          if (r != null) {
            lockedRatio = r;
            _doubleSheetRatio = r;
          }
        } else if (idx == 1 || idx == 2) {
          setSheetState(() {
            autoStatusText = 'Đang tự dò mép giấy & gáy giữa cho T${idx + 1}...';
          });
          final autoCrop = await _bg.autoCropDoubleSheetPage(
            base64: rawB64,
            side: idx == 1 ? 'left' : 'right',
            aspectRatio: lockedRatio,
          );
          if (autoCrop != null &&
              autoCrop['ok'] == true &&
              (autoCrop['base64'] ?? '').toString().isNotEmpty) {
            finalB64 = autoCrop['base64'].toString();
            finalBytes = base64Decode(finalB64);
          }
        }

        if (!sheetCtx.mounted) break;
        setSheetState(() {
          rawSlotB64[idx] = rawB64;
          rawSlotBytes[idx] = rawBytes;
          slotB64[idx] = finalB64;
          slotBytes[idx] = finalBytes;
        });
        capturedAny = true;
      }

      if (!sheetCtx.mounted) return;
      final doneCount = slotB64.where((e) => e != null).length;
      setSheetState(() {
        autoRunning = false;
        activeAutoIdx = null;
        countdownLeft = 0;
        autoStatusText = doneCount == 4
            ? 'Đã tự động quét đủ 4 trang T1 → T4! Xem nhanh hoặc bấm Cắt lại nếu cần.'
            : (cancelAuto
                ? 'Đã tạm dừng ở $doneCount/4 trang. Bấm Tiếp tục tự động để quét nốt.'
                : '');
      });
    }

    if (!mounted) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final count = slotB64.where((e) => e != null).length;
          final remaining = 4 - count;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(Icons.menu_book_rounded,
                          color: Color(0xFF0D9488)),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Quét Giấy đôi 4 trang (T1 → T4)',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0D9488).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Tỉ lệ: ${lockedRatio.toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF14B8A6),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Bấm 1 chạm để quét tự động liền mạch T1 → T4 (không cần chọn từng trang hay cắt tay). T1 & T4 tự nhận khung bằng ML Kit; T2 & T3 tự dò mép giấy & gáy giữa theo tỉ lệ T1.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Thanh điều khiển Quét tự động liên tục 1 chạm
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: (autoRunning || remaining == 0)
                              ? null
                              : () => runAutoSequence(sheetCtx, setSheetState),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0F766E),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                          ),
                          icon: Icon(
                            autoRunning
                                ? Icons.autorenew_rounded
                                : Icons.play_circle_filled_rounded,
                            size: 18,
                          ),
                          label: Text(
                            autoRunning
                                ? 'Đang quét tự động...'
                                : (count == 0
                                    ? 'Quét tự động T1 → T4 (1 chạm)'
                                    : (remaining == 0
                                        ? 'Đã đủ 4 trang T1 → T4'
                                        : 'Tiếp tục tự động (còn $remaining trang)')),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: autoRunning
                            ? null
                            : () {
                                setSheetState(() {
                                  flipDelaySec = flipDelaySec == 2 ? 0 : 2;
                                });
                              },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 9),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0D9488)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(0xFF0D9488)
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.timer_outlined,
                                  size: 14, color: Color(0xFF14B8A6)),
                              const SizedBox(width: 4),
                              Text(
                                flipDelaySec > 0 ? 'Chờ ${flipDelaySec}s' : 'Ngay',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF14B8A6),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (autoStatusText.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: (autoRunning
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF0D9488))
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: (autoRunning
                                  ? const Color(0xFFF59E0B)
                                  : const Color(0xFF0D9488))
                              .withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            autoRunning
                                ? Icons.bolt_rounded
                                : Icons.check_circle_outline_rounded,
                            size: 16,
                            color: autoRunning
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF14B8A6),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              autoStatusText,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (autoRunning && countdownLeft > 0) ...[
                            const SizedBox(width: 4),
                            TextButton(
                              onPressed: () {
                                skipWait = true;
                              },
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: const Text(
                                'Chụp ngay',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                          if (autoRunning)
                            TextButton(
                              onPressed: () {
                                cancelAuto = true;
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFFEF4444),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: const Text(
                                'Dừng',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  for (int i = 0; i < 4; i++) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 7),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1E293B)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: activeAutoIdx == i
                              ? const Color(0xFFF59E0B)
                              : (slotB64[i] != null
                                  ? const Color(0xFF0D9488)
                                  : (isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFE2E8F0))),
                          width: activeAutoIdx == i ? 1.8 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          if (slotBytes[i] != null)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(7),
                              child: Image.memory(
                                slotBytes[i]!,
                                width: 38,
                                height: 48,
                                fit: BoxFit.cover,
                              ),
                            )
                          else
                            Container(
                              width: 38,
                              height: 48,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: const Color(0xFF0D9488)
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Text(
                                'T${i + 1}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF14B8A6),
                                ),
                              ),
                            ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  stepLabels[i],
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    _miniWizardBtn(
                                      label: (i == 0 || i == 3)
                                          ? 'ML Kit'
                                          : 'Camera',
                                      icon: (i == 0 || i == 3)
                                          ? Icons.document_scanner_rounded
                                          : Icons.photo_camera_rounded,
                                      onTap: () => captureForSlot(
                                        sheetCtx,
                                        setSheetState,
                                        i,
                                        useMlKit: (i == 0 || i == 3),
                                        fromGallery: false,
                                      ),
                                    ),
                                    _miniWizardBtn(
                                      label: 'Thư viện',
                                      icon: Icons.photo_library_rounded,
                                      onTap: () => captureForSlot(
                                        sheetCtx,
                                        setSheetState,
                                        i,
                                        useMlKit: false,
                                        fromGallery: true,
                                      ),
                                    ),
                                    if (slotB64[i] != null)
                                      _miniWizardBtn(
                                        label: 'Cắt lại',
                                        icon: Icons.crop_rounded,
                                        onTap: () async {
                                          final srcB64 =
                                              rawSlotB64[i] ?? slotB64[i]!;
                                          final srcBytes =
                                              rawSlotBytes[i] ?? slotBytes[i]!;
                                          final re = await showDialog<
                                              DoubleSheetCropResult>(
                                            context: sheetCtx,
                                            barrierDismissible: false,
                                            builder: (_) =>
                                                DoubleSheetCropDialog(
                                              pageStep: i + 1,
                                              rawBase64: srcB64,
                                              rawBytes: srcBytes,
                                              lockedAspectRatio: lockedRatio,
                                              bg: _bg,
                                            ),
                                          );
                                          if (re == null || !sheetCtx.mounted) {
                                            return;
                                          }
                                          setSheetState(() {
                                            slotB64[i] = re.base64;
                                            slotBytes[i] = re.bytes;
                                            if (i == 0) {
                                              lockedRatio = re.aspectRatio
                                                  .clamp(0.50, 0.90);
                                              _doubleSheetRatio = lockedRatio;
                                            }
                                          });
                                        },
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: (count == 0 || autoRunning)
                          ? null
                          : () {
                              final newB64 = <String>[];
                              final newBytes = <Uint8List>[];
                              for (int i = 0; i < 4; i++) {
                                if (slotB64[i] != null &&
                                    slotBytes[i] != null) {
                                  newB64.add(slotB64[i]!);
                                  newBytes.add(slotBytes[i]!);
                                }
                              }
                              setState(() {
                                _pagesB64.clear();
                                _pagesBytes.clear();
                                _rawPagesB64.clear();
                                _rawPagesBytes.clear();
                                _pageVersions.clear();
                              });
                              Navigator.pop(sheetCtx);
                              _appendCapturedPages(
                                newB64,
                                newBytes,
                                applyPage1Lock: false,
                                applyAutoFilter: _autoFilterOnCapture,
                                successToast:
                                    'Đã nạp $count trang giấy đôi đúng thứ tự T1 → T$count!',
                              );
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0D9488),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      icon: const Icon(Icons.check_circle_rounded, size: 18),
                      label: Text(
                        count == 0
                            ? 'Bấm Quét tự động T1 → T4 ở trên để bắt đầu'
                            : 'Đưa $count trang vào danh sách quét',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _miniWizardBtn({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(7),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFF0D9488).withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12.5, color: const Color(0xFF14B8A6)),
            const SizedBox(width: 3),
            Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Color(0xFF14B8A6),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickImage(String source) async {
    if (_pagesB64.length >= _kMaxPages) {
      _toast('Tối đa $_kMaxPages trang ảnh mỗi lần quét.');
      return;
    }
    final img = await _bg.pickExamImage(source: source);
    if (img == null ||
        img['ok'] != true ||
        (img['base64'] ?? '').toString().isEmpty) {
      return;
    }
    final b64 = img['base64'].toString();
    try {
      final bytes = base64Decode(b64);
      if (!mounted) return;
      await _appendCapturedPages(
        [b64],
        [bytes],
        applyPage1Lock: _lockNormalPage1Size,
        applyAutoFilter: _autoFilterOnCapture,
        successToast: _lockNormalPage1Size && _pagesB64.isNotEmpty
            ? 'Đã thêm ảnh (tự căn khổ theo Trang 1)!'
            : null,
      );
    } catch (_) {
      _toast('Không đọc được ảnh vừa chọn.', isError: true);
    }
  }

  /// Chụp liên tiếp nhiều trang bằng camera thường (bấm Hủy/Back trên camera hoặc Xong để kết thúc).
  Future<void> _continuousCameraCapture() async {
    if (_pagesB64.length >= _kMaxPages) {
      _toast('Đã đủ tối đa $_kMaxPages trang ảnh mỗi lần quét.');
      return;
    }
    final batchB64 = <String>[];
    final batchBytes = <Uint8List>[];
    while (mounted && (_pagesB64.length + batchB64.length) < _kMaxPages) {
      final img = await _bg.pickExamImage(source: 'camera');
      if (img == null ||
          img['ok'] != true ||
          (img['base64'] ?? '').toString().isEmpty) {
        break;
      }
      try {
        final b64 = img['base64'].toString();
        final bytes = base64Decode(b64);
        batchB64.add(b64);
        batchBytes.add(bytes);
      } catch (_) {
        break;
      }
      if (!mounted || (_pagesB64.length + batchB64.length) >= _kMaxPages) break;
      final cont = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text('Chụp liên tiếp (đã chụp ${batchB64.length} trang)'),
          content: const Text(
            'Bấm "Chụp tiếp" để chụp trang kế tiếp hoặc "Xong" để hoàn tất danh sách.',
            style: TextStyle(fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Xong'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.photo_camera_rounded, size: 17),
              label: const Text('Chụp tiếp'),
            ),
          ],
        ),
      );
      if (cont != true) break;
    }
    if (batchB64.isEmpty || !mounted) return;
    await _appendCapturedPages(
      batchB64,
      batchBytes,
      applyPage1Lock: _lockNormalPage1Size,
      applyAutoFilter: _autoFilterOnCapture,
      successToast: 'Đã chụp liên tiếp ${batchB64.length} trang!',
    );
  }

  Future<void> _autoCleanAllPages() async {
    if (_cleaningAll || _pagesB64.isEmpty) return;
    setState(() => _cleaningAll = true);
    try {
      int updated = 0;
      for (int i = 0; i < _pagesB64.length; i++) {
        final srcB64 = i < _rawPagesB64.length ? _rawPagesB64[i] : _pagesB64[i];
        final out = await _bg.applyScanFilter(base64: srcB64, mode: 'auto');
        if (!mounted) return;
        if (out != null &&
            out['ok'] == true &&
            (out['base64'] ?? '').toString().isNotEmpty) {
          final b64 = out['base64'].toString();
          final bytes = base64Decode(b64);
          setState(() {
            _pagesB64[i] = b64;
            _pagesBytes[i] = bytes;
            if (i < _pageVersions.length) {
              _pageVersions[i] = _pageVersions[i] + 1;
            }
          });
          updated++;
        }
      }
      _toast('Đã tự chọn bộ lọc & làm sạch $updated/${_pagesB64.length} trang!');
    } finally {
      if (mounted) setState(() => _cleaningAll = false);
    }
  }

  /// Nhập trực tiếp file PDF (hoặc ảnh) từ bộ nhớ máy, tách tối đa 30 trang để OCR giữ định dạng sang Word (.docx).
  Future<void> _importPdfFile() async {
    if (_importingPdf || _scanning) return;
    final remaining = _kMaxPages - _pagesB64.length;
    if (remaining <= 0) {
      _toast('Đã đủ tối đa $_kMaxPages trang ảnh mỗi lần quét.');
      return;
    }
    setState(() => _importingPdf = true);
    try {
      final picked = await _bg.pickRubricFile();
      if (picked == null || picked['ok'] != true) {
        if (picked != null && picked['cancelled'] != true) {
          _toast((picked['error'] ?? 'Không đọc được tệp đã chọn.').toString(),
              isError: true);
        }
        return;
      }
      final name = (picked['name'] ?? 'Tai_lieu_PDF').toString();
      final mime = (picked['mime'] ?? '').toString().toLowerCase();
      final b64 = (picked['base64'] ?? '').toString().trim();
      if (b64.isEmpty) {
        _toast('Tệp rỗng hoặc không đọc được dữ liệu.', isError: true);
        return;
      }

      final isPdf = mime.contains('pdf') || name.toLowerCase().endsWith('.pdf');
      final newPagesB64 = <String>[];
      if (isPdf) {
        final rendered =
            await _bg.renderPdfBase64Pages(b64, maxPages: remaining);
        if (rendered['ok'] != true) {
          _toast(
            (rendered['error'] ?? 'Không tách được trang từ file PDF.').toString(),
            isError: true,
          );
          return;
        }
        final rawPages = rendered['pages'];
        if (rawPages is List) {
          for (final p in rawPages) {
            final s = (p ?? '').toString().trim();
            if (s.isNotEmpty) newPagesB64.add(s);
          }
        }
      } else {
        newPagesB64.add(b64);
      }

      if (newPagesB64.isEmpty) {
        _toast('Không tìm thấy trang nào trong tệp.', isError: true);
        return;
      }

      final decodedBytes = <Uint8List>[];
      final validB64 = <String>[];
      for (final pB64 in newPagesB64) {
        try {
          decodedBytes.add(base64Decode(pB64));
          validB64.add(pB64);
        } catch (_) {}
      }
      if (validB64.isEmpty || !mounted) return;

      if (_titleCtrl.text.trim().isEmpty) {
        setState(() {
          _titleCtrl.text =
              name.replaceAll(RegExp(r'\.(pdf|jpg|jpeg|png)$', caseSensitive: false), '');
        });
      }
      await _appendCapturedPages(
        validB64,
        decodedBytes,
        applyPage1Lock: false,
        applyAutoFilter: !isPdf && _autoFilterOnCapture,
        successToast: isPdf
            ? 'Đã nhập ${validB64.length} trang từ "$name"!'
            : 'Đã nhập ảnh "$name".',
      );
    } catch (e) {
      _toast('Lỗi nhập PDF: $e', isError: true);
    } finally {
      if (mounted) setState(() => _importingPdf = false);
    }
  }

  Future<void> _downloadOfflineModel() async {
    if (_downloadingModel) return;
    setState(() => _downloadingModel = true);
    try {
      final res = await _bg.downloadOfflineOcrModels();
      await _refreshStatus();
      if (!mounted) return;
      if (res['ok'] == true || _hwReady) {
        _toast('Đã tải xong AI nhận diện chữ viết tay Offline!');
      } else {
        _toast(
          (res['error'] ?? 'Chưa tải được mô hình Offline.').toString(),
          isError: true,
        );
      }
    } catch (e) {
      _toast('Lỗi tải mô hình: $e', isError: true);
    } finally {
      if (mounted) setState(() => _downloadingModel = false);
    }
  }

  Future<void> _openGeminiKeyDialog() async {
    final existing = await _gradeSvc.getGeminiApiKey();
    if (!mounted) return;
    final ctrl = TextEditingController(text: existing);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Gemini API Key (tùy chọn)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Dùng chung API Key với chức năng Sổ điểm AI. Nếu không nhập, bạn vẫn có thể quét chữ viết tay 100% Offline bằng VietOCR.',
              style: TextStyle(fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                labelText: 'AIza...',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Lưu Key'),
          ),
        ],
      ),
    );
    if (saved == true) {
      await _gradeSvc.saveGeminiApiKey(ctrl.text.trim());
      await _refreshStatus();
      _toast(
        ctrl.text.trim().isEmpty
            ? 'Đã xóa Gemini API Key.'
            : 'Đã lưu Gemini API Key.',
      );
    }
    ctrl.dispose();
  }

  Future<void> _runScan({bool append = false}) async {
    if (_scanning) return;
    if (_pagesB64.isEmpty) {
      _toast('Hãy chụp ảnh hoặc chọn ít nhất 1 trang chữ viết tay.',
          isError: true);
      return;
    }

    if (_engine == 'offline' && !_hwReady) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Tải bộ AI chữ viết tay Offline'),
          content: const Text(
            'Cần tải 1 lần mô hình VietOCR tiếng Việt (~73 MB) để quét chữ viết tay không cần mạng. Tải ngay bây giờ?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Để sau'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Tải ngay'),
            ),
          ],
        ),
      );
      if (ok == true) {
        await _downloadOfflineModel();
      }
      if (!_hwReady) return;
    }

    if (_engine == 'gemini' && !_hasGeminiKey) {
      await _openGeminiKeyDialog();
      if (!_hasGeminiKey) return;
    }

    setState(() => _scanning = true);
    final sw = Stopwatch()..start();
    try {
      String scannedText = '';
      String meta = '';

      if (_engine == 'offline') {
        final ocrRes = await _bg.runOfflineHandwritingOcr(
          _pagesB64,
          preserveLayout: _outputMode == 'docx' && _preserveWordLayout,
        );
        if (ocrRes['ok'] != true) {
          throw Exception(
            (ocrRes['error'] ?? 'Không nhận diện được chữ viết tay Offline.')
                .toString(),
          );
        }
        scannedText = (ocrRes['fullText'] ?? '').toString();
        final avgConf = (ocrRes['avgConfidence'] as num?)?.toDouble() ?? 0.0;
        final elapsedMs =
            (ocrRes['elapsedMs'] as num?)?.toInt() ?? sw.elapsedMilliseconds;
        final confPct = (avgConf * 100).clamp(0, 100).toStringAsFixed(0);
        meta =
            'Offline VietOCR • ${_pagesB64.length} trang • Độ tin cậy ~$confPct% • ${(elapsedMs / 1000).toStringAsFixed(1)}s';
      } else {
        scannedText = await _docSvc.transcribeWithGemini(
          imagesBase64: _pagesB64,
          tableMode: _outputMode == 'xlsx',
          layoutPreserveMode: _outputMode == 'docx' && _preserveWordLayout,
        );
        meta =
            'Gemini AI • ${_pagesB64.length} trang • ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)}s';
      }

      final cleaned = HandwritingDocService.cleanOcrText(scannedText);
      if (cleaned.isEmpty) {
        _toast('Không phát hiện được dòng chữ nào trong ảnh. Thử chụp rõ nét hơn.',
            isError: true);
        return;
      }

      _pushUndoSnapshot();
      final existing = _contentCtrl.text.trim();
      final nextText = (append && existing.isNotEmpty)
          ? '$existing\n\n$cleaned'
          : cleaned;

      if (!mounted) return;
      setState(() {
        _contentCtrl.value = TextEditingValue(
          text: nextText,
          selection: TextSelection.collapsed(offset: nextText.length),
        );
        if (_titleCtrl.text.trim().isEmpty) {
          _titleCtrl.text = _deriveDefaultTitle(nextText);
        }
        _lastScanMeta = meta;
      });
      await _persistCurrentDoc(silent: true);
      _toast(
        append
            ? 'Đã quét và nối tiếp văn bản vào trình soạn thảo!'
            : 'Đã đưa chữ viết tay vào trình soạn thảo — có thể chỉnh sửa ngay!',
      );
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _wrapSelection(String prefix, String suffix, {String placeholder = 'chữ'}) {
    _pushUndoSnapshot();
    final val = _contentCtrl.value;
    final text = val.text;
    final sel = val.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final selected = start < end ? text.substring(start, end) : placeholder;
    final replaced = '$prefix$selected$suffix';
    final nextText = text.replaceRange(start, end, replaced);
    final cursorStart = start + prefix.length;
    final cursorEnd = cursorStart + selected.length;
    setState(() {
      _contentCtrl.value = TextEditingValue(
        text: nextText,
        selection: TextSelection(baseOffset: cursorStart, extentOffset: cursorEnd),
      );
    });
    _contentFocus.requestFocus();
    _scheduleAutoSave();
  }

  void _insertLinePrefix(String prefix) {
    _pushUndoSnapshot();
    final val = _contentCtrl.value;
    final text = val.text;
    final pos = val.selection.isValid ? val.selection.start : text.length;
    final lineStart = pos == 0 ? 0 : text.lastIndexOf('\n', pos - 1) + 1;
    final nextText = text.replaceRange(lineStart, lineStart, prefix);
    setState(() {
      _contentCtrl.value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: pos + prefix.length),
      );
    });
    _contentFocus.requestFocus();
    _scheduleAutoSave();
  }

  void _cleanFormattingNow() {
    if (_contentCtrl.text.trim().isEmpty) return;
    _pushUndoSnapshot();
    final cleaned = HandwritingDocService.cleanOcrText(_contentCtrl.text);
    setState(() {
      _contentCtrl.value = TextEditingValue(
        text: cleaned,
        selection: TextSelection.collapsed(offset: cleaned.length),
      );
    });
    _scheduleAutoSave();
    _toast('Đã dọn khoảng trắng và dòng trống thừa.');
  }

  Future<void> _copyText() async {
    final body = _contentCtrl.text.trim();
    if (body.isEmpty) {
      _toast('Chưa có nội dung để sao chép.', isError: true);
      return;
    }
    final title = _titleCtrl.text.trim();
    final full = title.isEmpty ? body : '$title\n\n$body';
    await Clipboard.setData(ClipboardData(text: full));
    HapticFeedback.selectionClick();
    _toast('Đã sao chép toàn bộ văn bản!');
  }

  Future<void> _shareText() async {
    final body = _contentCtrl.text.trim();
    if (body.isEmpty) {
      _toast('Chưa có nội dung để chia sẻ.', isError: true);
      return;
    }
    await _persistCurrentDoc(silent: true);
    await _docSvc.sharePlainText(
      title: _titleCtrl.text,
      content: _contentCtrl.text,
    );
  }

  Future<void> _openFilterDialog(int idx) async {
    if (idx < 0 || idx >= _pagesB64.length) return;
    final srcB64 = idx < _rawPagesB64.length ? _rawPagesB64[idx] : _pagesB64[idx];
    final srcBytes = idx < _rawPagesBytes.length ? _rawPagesBytes[idx] : _pagesBytes[idx];
    final res = await showDialog<ScanFilterResult>(
      context: context,
      builder: (_) => ScanFilterDialog(
        pageIndex: idx,
        totalPages: _pagesB64.length,
        rawBase64: srcB64,
        rawBytes: srcBytes,
        initialMode: 'auto',
        bg: _bg,
      ),
    );
    if (res == null || !mounted) return;
    final labelNote = res.appliedLabel.isNotEmpty ? ' (${res.appliedLabel})' : '';
    if (!res.applyAll) {
      setState(() {
        _pagesB64[idx] = res.base64;
        _pagesBytes[idx] = res.bytes;
        if (idx < _pageVersions.length) {
          _pageVersions[idx] = _pageVersions[idx] + 1;
        }
      });
      _toast('Đã làm sạch trang T${idx + 1}$labelNote.');
      return;
    }

    // Áp dụng cùng bộ lọc cho tất cả các trang (từ ảnh gốc từng trang)
    setState(() {
      _pagesB64[idx] = res.base64;
      _pagesBytes[idx] = res.bytes;
      if (idx < _pageVersions.length) {
        _pageVersions[idx] = _pageVersions[idx] + 1;
      }
    });
    for (int i = 0; i < _pagesB64.length; i++) {
      if (i == idx) continue;
      final baseRaw = i < _rawPagesB64.length ? _rawPagesB64[i] : _pagesB64[i];
      final out = await _bg.applyScanFilter(
        base64: baseRaw,
        mode: res.mode,
        brightness: res.brightness,
        contrast: res.contrast,
        rotateDeg: res.rotateDeg,
      );
      if (!mounted) return;
      if (out != null && out['ok'] == true && (out['base64'] ?? '').toString().isNotEmpty) {
        final b64 = out['base64'].toString();
        setState(() {
          _pagesB64[i] = b64;
          _pagesBytes[i] = base64Decode(b64);
          if (i < _pageVersions.length) {
            _pageVersions[i] = _pageVersions[i] + 1;
          }
        });
      }
    }
    _toast('Đã làm sạch & áp dụng bộ lọc cho cả ${_pagesB64.length} trang!');
  }

  Future<void> _sharePdf() async {
    if (_exportingPdf) return;
    if (_pagesB64.isEmpty) {
      _toast('Hãy quét hoặc chọn ít nhất 1 ảnh để xuất PDF.', isError: true);
      return;
    }
    setState(() => _exportingPdf = true);
    try {
      final safeTitle = _titleCtrl.text.trim().isEmpty
          ? 'Scan_Tai_Lieu_${DateTime.now().millisecondsSinceEpoch}'
          : _titleCtrl.text.trim();
      final res = await _bg.exportImagesToPdf(
        imagesBase64: _pagesB64,
        fileName: safeTitle,
      );
      if (res == null || res['ok'] != true || (res['path'] ?? '').toString().isEmpty) {
        throw Exception((res?['error'] ?? 'Không tạo được file PDF.').toString());
      }
      await _docSvc.sharePdfFile(
        path: res['path'].toString(),
        subject: _titleCtrl.text.trim().isEmpty ? 'Tài liệu scan PDF' : _titleCtrl.text.trim(),
      );
    } catch (e) {
      _toast('Lỗi xuất PDF: ${e.toString().replaceFirst('Exception: ', '')}', isError: true);
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  Future<void> _shareExcelXlsx() async {
    if (_exportingXlsx) return;
    final body = _contentCtrl.text.trim();
    if (body.isEmpty) {
      _toast('Chưa có nội dung bảng để xuất Excel (.xlsx).', isError: true);
      return;
    }
    setState(() => _exportingXlsx = true);
    try {
      await _persistCurrentDoc(silent: true);
      await _docSvc.exportXlsxAndShare(
        title: _titleCtrl.text,
        content: _contentCtrl.text,
      );
    } catch (e) {
      _toast('Lỗi tạo file Excel (.xlsx): $e', isError: true);
    } finally {
      if (mounted) setState(() => _exportingXlsx = false);
    }
  }

  Future<void> _shareWordDocx() async {
    if (_exportingWord) return;
    final body = _contentCtrl.text.trim();
    if (body.isEmpty) {
      _toast('Chưa có nội dung để xuất file Word.', isError: true);
      return;
    }
    setState(() => _exportingWord = true);
    try {
      await _persistCurrentDoc(silent: true);
      await _docSvc.exportDocxAndShare(
        title: _titleCtrl.text,
        content: _contentCtrl.text,
      );
    } catch (e) {
      _toast('Lỗi tạo file Word (.docx): $e', isError: true);
    } finally {
      if (mounted) setState(() => _exportingWord = false);
    }
  }

  void _startNewDocument() {
    setState(() {
      _currentDocId = 'doc_${DateTime.now().millisecondsSinceEpoch}';
      _titleCtrl.clear();
      _contentCtrl.clear();
      _pagesB64.clear();
      _pagesBytes.clear();
      _rawPagesB64.clear();
      _rawPagesBytes.clear();
      _pageVersions.clear();
      _undoStack.clear();
      _lastScanMeta = '';
    });
    _toast('Đã tạo văn bản mới.');
  }

  void _openImagePreview(int idx) {
    if (idx < 0 || idx >= _pagesBytes.length) return;
    final ver = idx < _pageVersions.length ? _pageVersions[idx] : 0;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(14),
        child: Stack(
          children: [
            InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.0,
              child: Image.memory(
                _pagesBytes[idx],
                key: ValueKey('preview_${idx}_$ver'),
                gaplessPlayback: true,
                fit: BoxFit.contain,
              ),
            ),
            Positioned(
              top: 8,
              left: 8,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0D9488),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
                onPressed: () {
                  Navigator.pop(ctx);
                  _openFilterDialog(idx);
                },
                icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                label: const Text('Bộ lọc / Làm sạch',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black54,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openSavedDocsSheet() async {
    final docs = await _docSvc.loadDocs();
    if (!mounted) return;
    setState(() => _savedDocs = docs);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.folder_copy_rounded,
                          color: Color(0xFF0D9488)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Văn bản đã lưu (${_savedDocs.length})',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _startNewDocument();
                        },
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Tạo mới'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_savedDocs.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Text(
                        'Chưa có văn bản nào được lưu.',
                        style: TextStyle(color: Colors.grey),
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.of(ctx).size.height * 0.55,
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _savedDocs.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (_, i) {
                          final d = _savedDocs[i];
                          final dt = DateTime.fromMillisecondsSinceEpoch(
                              d.updatedAtMs);
                          final timeStr =
                              '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')} '
                              '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}';
                          final isCurrent = d.id == _currentDocId;
                          return ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                color: isCurrent
                                    ? const Color(0xFF0D9488)
                                    : Colors.grey.withValues(alpha: 0.25),
                              ),
                            ),
                            title: Text(
                              d.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                            subtitle: Text(
                              '$timeStr • ${d.content.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length} từ',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            onTap: () {
                              setState(() {
                                _currentDocId = d.id;
                                _titleCtrl.text = d.title;
                                _contentCtrl.text = d.content;
                                _undoStack.clear();
                                _lastScanMeta = '';
                              });
                              Navigator.pop(ctx);
                            },
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline_rounded,
                                  color: Color(0xFFEF4444), size: 20),
                              onPressed: () async {
                                await _docSvc.deleteDoc(d.id);
                                final fresh = await _docSvc.loadDocs();
                                setState(() => _savedDocs = fresh);
                                setSheetState(() {});
                              },
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  int get _wordCount {
    final cleaned = _contentCtrl.text
        .replaceAll(RegExp(r'\[(?:HEADER_2COL|/HEADER_2COL|CENTER|RIGHT|LEFT|PAGE_BREAK)\]'), ' ')
        .replaceAll('||', ' ')
        .replaceAll(r'\\', ' ')
        .trim();
    if (cleaned.isEmpty) return 0;
    return cleaned.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  }

  void _insertSampleMarkdownTable() {
    _pushUndoSnapshot();
    const snippet = '\n| STT | Nội dung | Ghi chú |\n| --- | --- | --- |\n| 1 |  |  |\n';
    final val = _contentCtrl.value;
    final text = val.text;
    final pos = val.selection.isValid ? val.selection.start : text.length;
    final nextText = text.replaceRange(pos, pos, snippet);
    setState(() {
      _contentCtrl.value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: pos + snippet.length),
      );
    });
    _contentFocus.requestFocus();
    _scheduleAutoSave();
  }

  Future<void> _openScanSettingsSheet() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          void syncParent(VoidCallback fn) {
            setState(fn);
            setSheetState(() {});
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.tune_rounded,
                          color: Color(0xFF0D9488), size: 22),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Cài đặt quét & OCR',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'BỘ MÁY NHẬN DIỆN CHỮ (OCR)',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _engineOptionCard(
                          title: 'Offline VietOCR',
                          subtitle: _hwReady
                              ? 'Sẵn sàng (${_hwSizeMb.toStringAsFixed(0)} MB)'
                              : 'Cần tải 1 lần ~73 MB',
                          icon: Icons.offline_bolt_rounded,
                          selected: _engine == 'offline',
                          isDark: isDark,
                          onTap: () => syncParent(() => _engine = 'offline'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _engineOptionCard(
                          title: 'Gemini AI Vision',
                          subtitle: _hasGeminiKey
                              ? 'Đã có API Key'
                              : 'Chưa nhập API Key',
                          icon: Icons.auto_awesome_rounded,
                          selected: _engine == 'gemini',
                          isDark: isDark,
                          onTap: () => syncParent(() => _engine = 'gemini'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_engine == 'offline' && !_hwReady)
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFD97706),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _downloadingModel
                            ? null
                            : () async {
                                Navigator.pop(ctx);
                                await _downloadOfflineModel();
                              },
                        icon: _downloadingModel
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.download_rounded, size: 18),
                        label: Text(
                          _downloadingModel
                              ? 'Đang tải bộ AI Offline...'
                              : 'Tải bộ AI chữ viết tay Offline (~73 MB)',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    )
                  else if (_engine == 'gemini')
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await _openGeminiKeyDialog();
                        },
                        icon: const Icon(Icons.key_rounded, size: 17),
                        label: Text(
                          _hasGeminiKey
                              ? 'Đổi Gemini API Key'
                              : 'Nhập Gemini API Key (dùng chung Sổ điểm AI)',
                        ),
                      ),
                    ),
                  const SizedBox(height: 14),
                  Text(
                    'TÙY CHỌN XỬ LÝ THÔNG MINH',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 4),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      'Giữ bố cục Word chuẩn (ABBYY)',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Tự tách bảng biểu, Quốc hiệu 2 cột, căn giữa/phải & ngắt trang khi xuất .docx',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    value: _preserveWordLayout,
                    activeTrackColor: const Color(0xFF0D9488),
                    onChanged: (v) async {
                      await _toggleScanPref(
                        _prefPreserveLayout,
                        v,
                        () => _preserveWordLayout = v,
                      );
                      setSheetState(() {});
                    },
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      'Tự làm sạch ảnh sau khi chụp',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Tự động chọn bộ lọc tối ưu (khử bóng, làm trắng nền) như CamScanner',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    value: _autoFilterOnCapture,
                    activeTrackColor: const Color(0xFF0D9488),
                    onChanged: (v) async {
                      await _toggleScanPref(
                        _prefAutoFilter,
                        v,
                        () => _autoFilterOnCapture = v,
                      );
                      setSheetState(() {});
                    },
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      'Tự động OCR ngay sau khi nạp trang',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Tự chạy nhận diện chữ ngay khi chụp/chọn ảnh hoặc nhập PDF (chế độ Word/Excel)',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    value: _autoOcr,
                    activeTrackColor: const Color(0xFF0D9488),
                    onChanged: (v) async {
                      await _toggleScanPref(
                        _prefAutoOcr,
                        v,
                        () => _autoOcr = v,
                      );
                      setSheetState(() {});
                    },
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      'Khóa khổ ảnh theo Trang 1',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Tự căn cắt trang 2 trở đi khớp cùng tỉ lệ khung hình với Trang 1',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    value: _lockNormalPage1Size,
                    activeTrackColor: const Color(0xFF0D9488),
                    onChanged: (v) async {
                      await _toggleScanPref(
                        _prefLockPage1,
                        v,
                        () => _lockNormalPage1Size = v,
                      );
                      setSheetState(() {});
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _engineOptionCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool selected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF0D9488).withValues(alpha: 0.14)
              : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            width: selected ? 1.5 : 1,
            color: selected
                ? const Color(0xFF0D9488)
                : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: selected
                      ? const Color(0xFF0D9488)
                      : (isDark ? Colors.white70 : Colors.black54),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: selected ? const Color(0xFF0D9488) : null,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _outputModeTab({
    required String id,
    required String label,
    required IconData icon,
    required Color activeColor,
    required bool isDark,
  }) {
    final selected = _outputMode == id;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _outputMode = id),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? activeColor : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14.5,
                color: selected
                    ? Colors.white
                    : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: selected
                      ? Colors.white
                      : (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _inputSourcePill({
    required String label,
    required IconData icon,
    required bool isDark,
    required VoidCallback? onTap,
    bool primary = false,
    bool loading = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: primary
                ? const Color(0xFF0D9488)
                : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
            borderRadius: BorderRadius.circular(10),
            border: primary
                ? null
                : Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFCBD5E1),
                  ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (loading)
                SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: primary ? Colors.white : const Color(0xFF0D9488),
                  ),
                )
              else
                Icon(
                  icon,
                  size: 15,
                  color: primary
                      ? Colors.white
                      : (isDark ? const Color(0xFF5EEAD4) : const Color(0xFF0F766E)),
                ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: primary
                      ? Colors.white
                      : (isDark ? Colors.white : const Color(0xFF0F172A)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPdfPageManager(
      bool isDark, Color cardBg, Color borderColor, Color mutedText) {
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 4, 10, 6),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          // Tiêu đề file PDF + thông tin số trang
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 10, 6),
            child: Row(
              children: [
                const Icon(Icons.picture_as_pdf_rounded,
                    size: 18, color: Color(0xFFDC2626)),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _titleCtrl,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Tên file PDF (tùy chọn)...',
                      hintStyle: TextStyle(
                        color: mutedText.withValues(alpha: 0.7),
                        fontWeight: FontWeight.w500,
                      ),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDC2626).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${_pagesBytes.length}/$_kMaxPages trang',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: borderColor),
          Expanded(
            child: _pagesBytes.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.document_scanner_outlined,
                              size: 46,
                              color: mutedText.withValues(alpha: 0.55)),
                          const SizedBox(height: 10),
                          const Text(
                            'Chế độ Scan PDF nhiều trang',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Chụp hoặc chọn ảnh tài liệu, làm sạch nền như CamScanner, sắp xếp thứ tự trang rồi bấm Share PDF.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: mutedText,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF0D9488),
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: _scanAutoDocuments,
                                icon: const Icon(
                                    Icons.document_scanner_rounded,
                                    size: 16),
                                label: const Text('Quét tự động'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _pickImage('gallery'),
                                icon: const Icon(Icons.photo_library_rounded,
                                    size: 16),
                                label: const Text('Chọn ảnh'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _importPdfFile,
                                icon: const Icon(Icons.picture_as_pdf_rounded,
                                    size: 16),
                                label: const Text('Nhập PDF'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(10),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      childAspectRatio: 0.72,
                    ),
                    itemCount: _pagesBytes.length,
                    itemBuilder: (_, idx) {
                      final ver =
                          idx < _pageVersions.length ? _pageVersions[idx] : 0;
                      return Container(
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: borderColor),
                        ),
                        child: Column(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                onTap: () => _openImagePreview(idx),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    ClipRRect(
                                      borderRadius: const BorderRadius.vertical(
                                          top: Radius.circular(11)),
                                      child: Image.memory(
                                        _pagesBytes[idx],
                                        key: ValueKey('pdfgrid_${idx}_$ver'),
                                        gaplessPlayback: true,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                    Positioned(
                                      left: 6,
                                      top: 6,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.black
                                              .withValues(alpha: 0.72),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          'Trang ${idx + 1}',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      right: 6,
                                      top: 6,
                                      child: GestureDetector(
                                        onTap: () => _removePageAt(idx),
                                        child: Container(
                                          width: 24,
                                          height: 24,
                                          decoration: const BoxDecoration(
                                            color: Colors.black54,
                                            shape: BoxShape.circle,
                                          ),
                                          child: const Icon(Icons.close_rounded,
                                              size: 14, color: Colors.white),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 3),
                              decoration: BoxDecoration(
                                border: Border(
                                    top: BorderSide(color: borderColor)),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  IconButton(
                                    tooltip: 'Chuyển lên trước',
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints(
                                        minWidth: 28, minHeight: 28),
                                    padding: EdgeInsets.zero,
                                    onPressed: idx > 0
                                        ? () => _movePage(idx, idx - 1)
                                        : null,
                                    icon: const Icon(
                                        Icons.arrow_back_ios_new_rounded,
                                        size: 13),
                                  ),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6),
                                      minimumSize: const Size(0, 26),
                                    ),
                                    onPressed: () => _openFilterDialog(idx),
                                    icon: const Icon(
                                        Icons.auto_fix_high_rounded,
                                        size: 13.5,
                                        color: Color(0xFF0D9488)),
                                    label: const Text(
                                      'Bộ lọc',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF0D9488),
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Chuyển ra sau',
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints(
                                        minWidth: 28, minHeight: 28),
                                    padding: EdgeInsets.zero,
                                    onPressed: idx < _pagesBytes.length - 1
                                        ? () => _movePage(idx, idx + 1)
                                        : null,
                                    icon: const Icon(
                                        Icons.arrow_forward_ios_rounded,
                                        size: 13),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF0B1120) : const Color(0xFFF1F5F9);
    final cardBg = isDark ? const Color(0xFF111827) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF1F2937) : const Color(0xFFE2E8F0);
    final mutedText =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final hasText = _contentCtrl.text.trim().isNotEmpty;
    final isPdfMode = _outputMode == 'pdf';

    return Container(
      color: bgColor,
      child: Column(
        children: [
          // ── TIER 1 + 2 + 3: Thanh điều khiển gọn gàng, phân lớp rõ ràng ──
          Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 7),
            decoration: BoxDecoration(
              color: cardBg,
              border: Border(bottom: BorderSide(color: borderColor)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Hàng 1: Chọn định dạng xuất (Word | Excel | PDF) + Cài đặt + Đã lưu + Tạo mới
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: borderColor),
                        ),
                        child: Row(
                          children: [
                            _outputModeTab(
                              id: 'docx',
                              label: 'Word',
                              icon: Icons.description_rounded,
                              activeColor: const Color(0xFF1D4ED8),
                              isDark: isDark,
                            ),
                            _outputModeTab(
                              id: 'xlsx',
                              label: 'Excel',
                              icon: Icons.table_chart_rounded,
                              activeColor: const Color(0xFF15803D),
                              isDark: isDark,
                            ),
                            _outputModeTab(
                              id: 'pdf',
                              label: 'PDF',
                              icon: Icons.picture_as_pdf_rounded,
                              activeColor: const Color(0xFFDC2626),
                              isDark: isDark,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filledTonal(
                      tooltip: 'Cài đặt OCR & Bộ lọc',
                      visualDensity: VisualDensity.compact,
                      onPressed: _openScanSettingsSheet,
                      icon: const Icon(Icons.tune_rounded, size: 19),
                    ),
                    const SizedBox(width: 4),
                    IconButton.filledTonal(
                      tooltip: 'Văn bản đã lưu (${_savedDocs.length})',
                      visualDensity: VisualDensity.compact,
                      onPressed: _openSavedDocsSheet,
                      icon: Badge(
                        isLabelVisible: _savedDocs.isNotEmpty,
                        label: Text('${_savedDocs.length}'),
                        child: const Icon(Icons.folder_copy_outlined, size: 18),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton.filledTonal(
                      tooltip: 'Tạo văn bản mới',
                      visualDensity: VisualDensity.compact,
                      onPressed: _startNewDocument,
                      icon: const Icon(Icons.note_add_outlined, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Hàng 2: Thanh nguồn đầu vào 1 dòng cuộn ngang gọn gàng
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _inputSourcePill(
                        label: 'Quét tự động',
                        icon: Icons.document_scanner_rounded,
                        isDark: isDark,
                        primary: true,
                        onTap: _scanning ? null : _scanAutoDocuments,
                      ),
                      _inputSourcePill(
                        label: 'Chụp liên tiếp',
                        icon: Icons.burst_mode_rounded,
                        isDark: isDark,
                        onTap: _scanning ? null : _continuousCameraCapture,
                      ),
                      _inputSourcePill(
                        label: 'Giấy đôi 4T',
                        icon: Icons.menu_book_rounded,
                        isDark: isDark,
                        onTap: _scanning ? null : _openDoubleSheetWizard,
                      ),
                      _inputSourcePill(
                        label: _importingPdf ? 'Đang tách PDF...' : 'Nhập PDF',
                        icon: Icons.picture_as_pdf_rounded,
                        isDark: isDark,
                        loading: _importingPdf,
                        onTap: (_scanning || _importingPdf)
                            ? null
                            : _importPdfFile,
                      ),
                      _inputSourcePill(
                        label: 'Chọn ảnh',
                        icon: Icons.photo_library_rounded,
                        isDark: isDark,
                        onTap: _scanning ? null : () => _pickImage('gallery'),
                      ),
                      _inputSourcePill(
                        label: 'Camera',
                        icon: Icons.photo_camera_rounded,
                        isDark: isDark,
                        onTap: _scanning ? null : () => _pickImage('camera'),
                      ),
                    ],
                  ),
                ),

                // Hàng 3: Dải trạng thái gọn 1 dòng (chỉ hiện Engine khi ở Word/Excel, bấm để mở Cài đặt)
                const SizedBox(height: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: _openScanSettingsSheet,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        if (!isPdfMode) ...[
                          if (_engine == 'offline' && !_hwReady)
                            GestureDetector(
                              onTap: _downloadingModel
                                  ? null
                                  : _downloadOfflineModel,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFD97706)
                                      .withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  _downloadingModel
                                      ? 'Đang tải AI Offline...'
                                      : 'Tải AI Offline (~73 MB)',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFFD97706),
                                  ),
                                ),
                              ),
                            )
                          else if (_engine == 'gemini' && !_hasGeminiKey)
                            GestureDetector(
                              onTap: _openGeminiKeyDialog,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF2563EB)
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  'Chạm để nhập Gemini API Key',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF2563EB),
                                  ),
                                ),
                              ),
                            )
                          else
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _engine == 'offline'
                                      ? Icons.offline_bolt_rounded
                                      : Icons.auto_awesome_rounded,
                                  size: 13.5,
                                  color: const Color(0xFF10B981),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _engine == 'offline'
                                      ? 'Offline VietOCR'
                                      : 'Gemini AI Vision',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF10B981),
                                  ),
                                ),
                              ],
                            ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            [
                              if (!isPdfMode &&
                                  _outputMode == 'docx' &&
                                  _preserveWordLayout)
                                'Giữ bố cục',
                              if (_autoFilterOnCapture) 'Tự làm sạch',
                              if (!isPdfMode && _autoOcr) 'Tự OCR',
                              if (_lockNormalPage1Size) 'Khóa T1',
                            ].join(' • '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: mutedText,
                            ),
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded,
                            size: 15, color: mutedText),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // ── Dải ảnh thumbnail trang (chỉ dùng cho Word / Excel; PDF dùng Grid chuyên dụng) ──
          if (!isPdfMode && _pagesBytes.isNotEmpty)
            Container(
              height: 92,
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
              child: Row(
                children: [
                  Expanded(
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _pagesBytes.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 7),
                      itemBuilder: (_, idx) {
                        final ver =
                            idx < _pageVersions.length ? _pageVersions[idx] : 0;
                        return Stack(
                          children: [
                            GestureDetector(
                              onTap: () => _openImagePreview(idx),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  width: 64,
                                  height: 82,
                                  decoration: BoxDecoration(
                                    border: Border.all(color: borderColor),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Image.memory(
                                    _pagesBytes[idx],
                                    key: ValueKey('thumb_${idx}_$ver'),
                                    gaplessPlayback: true,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 4,
                              bottom: 4,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.7),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'T${idx + 1}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              right: 2,
                              bottom: 2,
                              child: GestureDetector(
                                onTap: () => _openFilterDialog(idx),
                                child: Container(
                                  width: 21,
                                  height: 21,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF0D9488),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.auto_fix_high_rounded,
                                    size: 12.5,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              right: 2,
                              top: 2,
                              child: GestureDetector(
                                onTap: () => _removePageAt(idx),
                                child: Container(
                                  width: 19,
                                  height: 19,
                                  decoration: const BoxDecoration(
                                    color: Colors.black54,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(Icons.close_rounded,
                                      size: 12, color: Colors.white),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: _outputMode == 'xlsx'
                              ? const Color(0xFF15803D)
                              : const Color(0xFF1D4ED8),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 7),
                          minimumSize: const Size(0, 34),
                        ),
                        onPressed:
                            _scanning ? null : () => _runScan(append: false),
                        icon: _scanning
                            ? const SizedBox(
                                width: 13,
                                height: 13,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : Icon(
                                _outputMode == 'xlsx'
                                    ? Icons.table_chart_rounded
                                    : Icons.document_scanner_rounded,
                                size: 15,
                              ),
                        label: Text(
                          _scanning
                              ? 'Đang quét...'
                              : (_outputMode == 'xlsx'
                                  ? 'OCR → Excel'
                                  : 'OCR → Word'),
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: _cleaningAll ? null : _autoCleanAllPages,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 2),
                              child: Text(
                                _cleaningAll ? 'Đang lọc...' : 'Làm sạch',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0D9488),
                                ),
                              ),
                            ),
                          ),
                          if (hasText && !_scanning) ...[
                            Text('•', style: TextStyle(color: mutedText)),
                            InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () => _runScan(append: true),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                    horizontal: 5, vertical: 2),
                                child: Text(
                                  'Nối tiếp',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF2563EB),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),

          // ── Vùng làm việc chính: PDF Grid HOẶC Trình soạn thảo Word / Bảng Excel ──
          Expanded(
            child: isPdfMode
                ? _buildPdfPageManager(isDark, cardBg, borderColor, mutedText)
                : Container(
                    margin: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: borderColor),
                    ),
                    child: Column(
                      children: [
                        // Tiêu đề văn bản
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 10, 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _titleCtrl,
                                  onChanged: (_) => _scheduleAutoSave(),
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: _outputMode == 'xlsx'
                                        ? 'Tên bảng Excel (tùy chọn)...'
                                        : 'Tiêu đề văn bản (tùy chọn)...',
                                    hintStyle: TextStyle(
                                      color: mutedText.withValues(alpha: 0.7),
                                      fontWeight: FontWeight.w500,
                                    ),
                                    border: InputBorder.none,
                                    isDense: true,
                                    contentPadding: EdgeInsets.zero,
                                  ),
                                ),
                              ),
                              Text(
                                '$_wordCount từ',
                                style:
                                    TextStyle(fontSize: 11, color: mutedText),
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: borderColor),

                        // Thanh công cụ ngữ cảnh (Excel Table Controls HOẶC Word Formatting Bar)
                        Container(
                          height: 38,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(
                            border:
                                Border(bottom: BorderSide(color: borderColor)),
                          ),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                if (_outputMode == 'xlsx') ...[
                                  _engineChip(
                                    label: 'Bảng',
                                    icon: Icons.grid_on_rounded,
                                    selected: _xlsxTableView,
                                    isDark: isDark,
                                    onTap: () =>
                                        setState(() => _xlsxTableView = true),
                                  ),
                                  const SizedBox(width: 4),
                                  _engineChip(
                                    label: 'Văn bản',
                                    icon: Icons.notes_rounded,
                                    selected: !_xlsxTableView,
                                    isDark: isDark,
                                    onTap: () =>
                                        setState(() => _xlsxTableView = false),
                                  ),
                                  const SizedBox(width: 6),
                                  if (_xlsxTableView) ...[
                                    _fmtBtn(
                                      label: '+ Hàng',
                                      tooltip: 'Thêm hàng mới',
                                      isDark: isDark,
                                      onTap: _addTableRow,
                                    ),
                                    _fmtBtn(
                                      label: '+ Cột',
                                      tooltip: 'Thêm cột mới',
                                      isDark: isDark,
                                      onTap: _addTableColumn,
                                    ),
                                  ],
                                ],
                                if (_outputMode == 'docx' ||
                                    (_outputMode == 'xlsx' &&
                                        !_xlsxTableView)) ...[
                                  _fmtBtn(
                                    label: 'B',
                                    tooltip: 'In đậm (**...**)',
                                    bold: true,
                                    isDark: isDark,
                                    onTap: () => _wrapSelection('**', '**'),
                                  ),
                                  _fmtBtn(
                                    label: 'I',
                                    tooltip: 'In nghiêng (*...*)',
                                    italic: true,
                                    isDark: isDark,
                                    onTap: () => _wrapSelection('*', '*'),
                                  ),
                                  if (_outputMode == 'docx') ...[
                                    _fmtBtn(
                                      label: 'U',
                                      tooltip: 'Gạch chân (__...__)',
                                      isDark: isDark,
                                      onTap: () => _wrapSelection('__', '__'),
                                    ),
                                    _fmtBtn(
                                      label: 'H',
                                      tooltip: 'Tiêu đề mục (# )',
                                      bold: true,
                                      isDark: isDark,
                                      onTap: () => _insertLinePrefix('# '),
                                    ),
                                    _fmtBtn(
                                      label: 'Giữa',
                                      tooltip: 'Căn giữa ([CENTER] )',
                                      isDark: isDark,
                                      onTap: () =>
                                          _insertLinePrefix('[CENTER] '),
                                    ),
                                    _fmtBtn(
                                      label: '•',
                                      tooltip: 'Gạch đầu dòng',
                                      isDark: isDark,
                                      onTap: () => _insertLinePrefix('- '),
                                    ),
                                    _fmtBtn(
                                      label: 'Bảng',
                                      tooltip: 'Chèn bảng Word 3 cột',
                                      isDark: isDark,
                                      onTap: _insertSampleMarkdownTable,
                                    ),
                                  ],
                                  _fmtBtn(
                                    label: 'Dọn gọn',
                                    tooltip: 'Dọn khoảng trắng & dòng thừa',
                                    isDark: isDark,
                                    onTap: _cleanFormattingNow,
                                  ),
                                ],
                                _fmtBtn(
                                  label: 'A-',
                                  tooltip: 'Thu nhỏ cỡ chữ',
                                  isDark: isDark,
                                  onTap: () => setState(() {
                                    _editorFontSize =
                                        (_editorFontSize - 1).clamp(12, 24);
                                  }),
                                ),
                                _fmtBtn(
                                  label: 'A+',
                                  tooltip: 'Phóng to cỡ chữ',
                                  isDark: isDark,
                                  onTap: () => setState(() {
                                    _editorFontSize =
                                        (_editorFontSize + 1).clamp(12, 24);
                                  }),
                                ),
                                _fmtBtn(
                                  label: 'Hoàn tác',
                                  tooltip: 'Quay lại thao tác trước',
                                  isDark: isDark,
                                  onTap: _undoEdit,
                                ),
                              ],
                            ),
                          ),
                        ),

                        // Meta lần quét gần nhất
                        if (_lastScanMeta.isNotEmpty)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 4),
                            color: const Color(0xFF0D9488)
                                .withValues(alpha: 0.08),
                            child: Text(
                              _lastScanMeta,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF0F766E),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),

                        // Vùng nhập liệu chính: Bảng tương tác Excel hoặc Trình soạn thảo Word
                        Expanded(
                          child: (_outputMode == 'xlsx' && _xlsxTableView)
                              ? _buildXlsxTableEditor(
                                  isDark, borderColor, mutedText)
                              : TextField(
                                  controller: _contentCtrl,
                                  focusNode: _contentFocus,
                                  maxLines: null,
                                  expands: true,
                                  textAlignVertical: TextAlignVertical.top,
                                  keyboardType: TextInputType.multiline,
                                  onChanged: (_) {
                                    setState(() {});
                                    _scheduleAutoSave();
                                  },
                                  style: TextStyle(
                                    fontSize: _editorFontSize,
                                    height: 1.55,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: _outputMode == 'xlsx'
                                        ? 'Mỗi hàng 1 dòng, các cột cách nhau bởi dấu " | ".\nChụp bảng rồi bấm "OCR → Excel" hoặc chuyển sang tab Bảng để sửa từng ô.'
                                        : 'Chụp ảnh, chọn ảnh hoặc nhập PDF ở thanh trên rồi bấm "OCR → Word".\n\nKết quả tự giữ bảng biểu, Quốc hiệu 2 cột, căn giữa/phải — có thể sửa trực tiếp và xuất file Word (.docx) ngay!',
                                    hintStyle: TextStyle(
                                      fontSize: 13,
                                      height: 1.5,
                                      color: mutedText.withValues(alpha: 0.72),
                                    ),
                                    border: InputBorder.none,
                                    contentPadding: const EdgeInsets.all(12),
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
          ),

          // ── Thanh hành động dưới cùng theo đúng chế độ (PDF vs Word/Excel) ──
          Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
            decoration: BoxDecoration(
              color: cardBg,
              border: Border(top: BorderSide(color: borderColor)),
            ),
            child: Row(
              children: [
                if (isPdfMode) ...[
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 9),
                    ),
                    onPressed: (_pagesBytes.isEmpty || _cleaningAll)
                        ? null
                        : _autoCleanAllPages,
                    icon: _cleaningAll
                        ? const SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_fix_high_rounded, size: 16),
                    label: Text(
                      _cleaningAll ? 'Đang lọc...' : 'Làm sạch',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 9),
                    ),
                    onPressed: _pagesBytes.isEmpty ? null : _clearAllPages,
                    icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                    label:
                        const Text('Xóa hết', style: TextStyle(fontSize: 12)),
                  ),
                ] else ...[
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 9),
                    ),
                    onPressed: hasText ? _copyText : null,
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Chép', style: TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 9),
                    ),
                    onPressed: hasText ? _shareText : null,
                    icon: const Icon(Icons.share_outlined, size: 16),
                    label: const Text('Chia sẻ chữ',
                        style: TextStyle(fontSize: 12)),
                  ),
                ],
                const SizedBox(width: 6),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: isPdfMode
                          ? const Color(0xFFDC2626)
                          : (_outputMode == 'xlsx'
                              ? const Color(0xFF15803D)
                              : const Color(0xFF1D4ED8)),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                    ),
                    onPressed: isPdfMode
                        ? ((_pagesBytes.isEmpty || _exportingPdf)
                            ? null
                            : _sharePdf)
                        : (_outputMode == 'xlsx'
                            ? ((!hasText || _exportingXlsx)
                                ? null
                                : _shareExcelXlsx)
                            : ((!hasText || _exportingWord)
                                ? null
                                : _shareWordDocx)),
                    icon: (_exportingWord || _exportingPdf || _exportingXlsx)
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : Icon(
                            isPdfMode
                                ? Icons.picture_as_pdf_rounded
                                : (_outputMode == 'xlsx'
                                    ? Icons.table_chart_rounded
                                    : Icons.description_rounded),
                            size: 17,
                          ),
                    label: Text(
                      isPdfMode
                          ? (_pagesBytes.isEmpty
                              ? 'Share PDF'
                              : 'Share PDF (${_pagesBytes.length}T)')
                          : (_outputMode == 'xlsx'
                              ? 'Share Excel'
                              : 'Share Word'),
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _engineChip({
    required String label,
    required IconData icon,
    required bool selected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF0D9488).withValues(alpha: 0.16)
              : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? const Color(0xFF0D9488)
                : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13.5,
              color: selected
                  ? const Color(0xFF14B8A6)
                  : (isDark ? Colors.white70 : Colors.black54),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected
                    ? const Color(0xFF14B8A6)
                    : (isDark ? Colors.white70 : Colors.black87),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fmtBtn({
    required String label,
    required String tooltip,
    required bool isDark,
    required VoidCallback onTap,
    bool bold = false,
    bool italic = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(7),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                fontStyle: italic ? FontStyle.italic : FontStyle.normal,
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<List<String>> _getNormalizedTableRows() {
    final parsed = HandwritingDocService.parseTableRows(_contentCtrl.text);
    if (parsed.isEmpty) return [];
    int maxCols = 1;
    for (final r in parsed) {
      if (r.length > maxCols) maxCols = r.length;
    }
    return parsed
        .map((r) => [
              ...r,
              for (int k = r.length; k < maxCols; k++) '',
            ])
        .toList();
  }

  void _commitTableRows(List<List<String>> rows) {
    _pushUndoSnapshot();
    final text = rows.map((r) => r.join(' | ')).join('\n');
    setState(() {
      _contentCtrl.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });
    _scheduleAutoSave();
  }

  void _addTableRow() {
    final rows = _getNormalizedTableRows();
    if (rows.isEmpty) {
      _commitTableRows([
        ['Cột 1', 'Cột 2', 'Cột 3'],
        ['', '', ''],
      ]);
      return;
    }
    final colCount = rows.first.length;
    rows.add(List<String>.filled(colCount, ''));
    _commitTableRows(rows);
  }

  void _addTableColumn() {
    final rows = _getNormalizedTableRows();
    if (rows.isEmpty) {
      _commitTableRows([
        ['Cột 1', 'Cột 2'],
        ['', ''],
      ]);
      return;
    }
    for (int r = 0; r < rows.length; r++) {
      rows[r].add(r == 0 ? 'Cột ${rows[r].length + 1}' : '');
    }
    _commitTableRows(rows);
  }

  Future<void> _editTableCell(int rowIdx, int colIdx) async {
    final rows = _getNormalizedTableRows();
    if (rowIdx < 0 || rowIdx >= rows.length) return;
    if (colIdx < 0 || colIdx >= rows[rowIdx].length) return;
    final ctrl = TextEditingController(text: rows[rowIdx][colIdx]);
    final colTitle = rowIdx == 0
        ? 'Tiêu đề cột ${colIdx + 1}'
        : (rows.first[colIdx].trim().isNotEmpty
            ? '${rows.first[colIdx]} (Hàng $rowIdx)'
            : 'Hàng $rowIdx • Cột ${colIdx + 1}');
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(colTitle, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          minLines: 1,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: 'Nhập nội dung ô...',
            isDense: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          if (colIdx + 1 < rows[rowIdx].length || rowIdx + 1 < rows.length)
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, 'next'),
              child: const Text('Lưu & Ô tiếp'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    final newVal = ctrl.text.trim();
    ctrl.dispose();
    if (action == null) return;
    rows[rowIdx][colIdx] = newVal;
    _commitTableRows(rows);
    if (action == 'next' && mounted) {
      if (colIdx + 1 < rows[rowIdx].length) {
        _editTableCell(rowIdx, colIdx + 1);
      } else if (rowIdx + 1 < rows.length) {
        _editTableCell(rowIdx + 1, 0);
      }
    }
  }

  Widget _buildXlsxTableEditor(bool isDark, Color borderColor, Color mutedText) {
    final rows = _getNormalizedTableRows();
    if (rows.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.table_chart_outlined, size: 38, color: mutedText),
              const SizedBox(height: 8),
              Text(
                'Chụp ảnh bảng biểu rồi bấm "OCR bảng → Excel"\nhoặc bấm "+ Hàng" để tạo bảng trực tiếp.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: mutedText, height: 1.45),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _addTableRow,
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Tạo bảng mẫu'),
              ),
            ],
          ),
        ),
      );
    }

    final colCount = rows.first.length;
    final headerBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFE0F2FE);
    final stripeBg = isDark
        ? const Color(0xFF0F172A).withValues(alpha: 0.55)
        : const Color(0xFFF8FAFC);

    return Scrollbar(
      child: SingleChildScrollView(
        scrollDirection: Axis.vertical,
        padding: const EdgeInsets.all(8),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: TableBorder.all(color: borderColor, width: 0.9),
            children: [
              for (int r = 0; r < rows.length; r++)
                TableRow(
                  decoration: BoxDecoration(
                    color: r == 0 ? headerBg : (r.isEven ? stripeBg : null),
                  ),
                  children: [
                    // Cột STT / xóa hàng
                    InkWell(
                      onLongPress: rows.length > 1
                          ? () {
                              rows.removeAt(r);
                              _commitTableRows(rows);
                            }
                          : null,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 8),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              r == 0 ? '#' : '$r',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: mutedText,
                              ),
                            ),
                            if (r > 0) ...[
                              const SizedBox(width: 2),
                              GestureDetector(
                                onTap: () {
                                  rows.removeAt(r);
                                  _commitTableRows(rows);
                                },
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 12,
                                  color: mutedText.withValues(alpha: 0.7),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    for (int c = 0; c < colCount; c++)
                      InkWell(
                        onTap: () => _editTableCell(r, c),
                        child: Container(
                          constraints: const BoxConstraints(
                            minWidth: 74,
                            maxWidth: 200,
                          ),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 8),
                          child: Text(
                            rows[r][c].isEmpty ? (r == 0 ? 'Cột ${c + 1}' : '—') : rows[r][c],
                            style: TextStyle(
                              fontSize: (_editorFontSize - 2).clamp(11.5, 16.0),
                              fontWeight: r == 0 ? FontWeight.w800 : FontWeight.w500,
                              color: rows[r][c].isEmpty ? mutedText.withValues(alpha: 0.5) : null,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
