import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  bool _exportingWord = false;
  bool _hasGeminiKey = false;
  double _editorFontSize = 15.0;
  double _doubleSheetRatio = 0.707; // mặc định A4/A3 gấp đôi, tự cập nhật từ T1
  String _lastScanMeta = '';
  Timer? _autoSaveTimer;

  static const int _kMaxPages = 6;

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
    final docs = await _docSvc.loadDocs();
    if (!mounted) return;
    setState(() {
      _savedDocs = docs;
    });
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

  String _deriveDefaultTitle(String content) {
    final firstLine = content
        .split('\n')
        .map((e) => e.replaceAll(RegExp(r'^[#\-•*\s]+'), '').trim())
        .firstWhere((e) => e.isNotEmpty, orElse: () => '');
    if (firstLine.isNotEmpty) {
      return firstLine.length > 42
          ? '${firstLine.substring(0, 42)}...'
          : firstLine;
    }
    final now = DateTime.now();
    return 'Văn bản scan ${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}';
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
    setState(() {
      _pagesB64.addAll(newB64);
      _pagesBytes.addAll(newBytes);
    });
    _toast('Đã quét tự động $added trang (đã cắt phẳng & khử bóng)!');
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
                                _pagesB64
                                  ..clear()
                                  ..addAll(newB64);
                                _pagesBytes
                                  ..clear()
                                  ..addAll(newBytes);
                              });
                              Navigator.pop(sheetCtx);
                              _toast(
                                  'Đã nạp $count trang giấy đôi đúng thứ tự T1 → T$count!');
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
      setState(() {
        _pagesB64.add(b64);
        _pagesBytes.add(bytes);
      });
    } catch (_) {
      _toast('Không đọc được ảnh vừa chọn.', isError: true);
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
        final ocrRes = await _bg.runOfflineHandwritingOcr(_pagesB64);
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
    final res = await showDialog<ScanFilterResult>(
      context: context,
      builder: (_) => ScanFilterDialog(
        pageIndex: idx,
        totalPages: _pagesB64.length,
        rawBase64: _pagesB64[idx],
        rawBytes: _pagesBytes[idx],
        bg: _bg,
      ),
    );
    if (res == null || !mounted) return;
    if (!res.applyAll) {
      setState(() {
        _pagesB64[idx] = res.base64;
        _pagesBytes[idx] = res.bytes;
      });
      _toast('Đã áp dụng hiệu ứng cho trang T${idx + 1}.');
      return;
    }

    // Áp dụng cùng hiệu ứng cho tất cả các trang còn lại
    setState(() {
      _pagesB64[idx] = res.base64;
      _pagesBytes[idx] = res.bytes;
    });
    for (int i = 0; i < _pagesB64.length; i++) {
      if (i == idx) continue;
      final out = await _bg.applyScanFilter(
        base64: _pagesB64[i],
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
        });
      }
    }
    _toast('Đã áp dụng hiệu ứng cho cả ${_pagesB64.length} trang!');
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
      _undoStack.clear();
      _lastScanMeta = '';
    });
    _toast('Đã tạo văn bản mới.');
  }

  void _openImagePreview(int idx) {
    if (idx < 0 || idx >= _pagesBytes.length) return;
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
              child: Image.memory(_pagesBytes[idx], fit: BoxFit.contain),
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
    final t = _contentCtrl.text.trim();
    if (t.isEmpty) return 0;
    return t.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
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

    return Container(
      color: bgColor,
      child: Column(
        children: [
          // ── Thanh công cụ trên cùng: Nguồn ảnh + Engine OCR + Văn bản đã lưu ──
          Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(
              color: cardBg,
              border: Border(bottom: BorderSide(color: borderColor)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _scanning ? null : _scanAutoDocuments,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0D9488),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 9),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.document_scanner_rounded,
                            size: 17),
                        label: const Text(
                          'Quét tự động',
                          style: TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed:
                            _scanning ? null : () => _pickImage('gallery'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 9),
                          side: BorderSide(color: borderColor),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.photo_library_rounded, size: 17),
                        label: const Text(
                          'Chọn ảnh',
                          style: TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Chụp camera thường',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: _scanning ? null : () => _pickImage('camera'),
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF1E293B)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: borderColor),
                          ),
                          child: const Icon(Icons.photo_camera_rounded, size: 17),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Văn bản đã lưu (${_savedDocs.length})',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: _openSavedDocsSheet,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 8),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF1E293B)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: borderColor),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.folder_open_rounded,
                                  size: 17, color: Color(0xFF0D9488)),
                              if (_savedDocs.isNotEmpty) ...[
                                const SizedBox(width: 4),
                                Text(
                                  '${_savedDocs.length}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF0D9488),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Tạo văn bản mới',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: _startNewDocument,
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF1E293B)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: borderColor),
                          ),
                          child: const Icon(Icons.note_add_rounded, size: 17),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                // Bộ chọn chế độ OCR (Offline VietOCR / Gemini AI) & Giấy đôi 4T
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _engineChip(
                      label: 'Offline 100%',
                      icon: Icons.offline_bolt_rounded,
                      selected: _engine == 'offline',
                      isDark: isDark,
                      onTap: () => setState(() => _engine = 'offline'),
                    ),
                    _engineChip(
                      label: 'Gemini AI',
                      icon: Icons.auto_awesome_rounded,
                      selected: _engine == 'gemini',
                      isDark: isDark,
                      onTap: () => setState(() => _engine = 'gemini'),
                    ),
                    _engineChip(
                      label: 'Giấy đôi 4T',
                      icon: Icons.menu_book_rounded,
                      selected: false,
                      isDark: isDark,
                      onTap: _openDoubleSheetWizard,
                    ),
                    _engineChip(
                      label: 'PDF',
                      icon: Icons.picture_as_pdf_rounded,
                      selected: _outputMode == 'pdf',
                      isDark: isDark,
                      onTap: () => setState(() => _outputMode = 'pdf'),
                    ),
                    _engineChip(
                      label: 'DOCX',
                      icon: Icons.description_rounded,
                      selected: _outputMode == 'docx',
                      isDark: isDark,
                      onTap: () => setState(() => _outputMode = 'docx'),
                    ),
                    _engineChip(
                      label: 'XLSX',
                      icon: Icons.table_chart_rounded,
                      selected: _outputMode == 'xlsx',
                      isDark: isDark,
                      onTap: () => setState(() => _outputMode = 'xlsx'),
                    ),
                    if (_engine == 'offline')
                      _hwReady
                          ? Text(
                              'VietOCR sẵn sàng${_hwSizeMb > 0 ? ' (${_hwSizeMb.toStringAsFixed(0)}MB)' : ''}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF10B981),
                              ),
                            )
                          : InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: _downloadingModel
                                  ? null
                                  : _downloadOfflineModel,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF59E0B)
                                      .withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  _downloadingModel
                                      ? 'Đang tải (~73MB)...'
                                      : 'Tải AI Offline (~73MB)',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFFF59E0B),
                                  ),
                                ),
                              ),
                            )
                    else
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: _openGeminiKeyDialog,
                        child: Text(
                          _hasGeminiKey ? 'Đổi API Key' : 'Nhập API Key',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: _hasGeminiKey
                                ? const Color(0xFF38BDF8)
                                : const Color(0xFFF59E0B),
                          ),
                        ),
                      ),
                  ],
                ),

                // Dải ảnh đã chọn + nút Quét chữ viết tay
                if (_pagesBytes.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 68,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _pagesBytes.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, i) {
                        return Stack(
                          children: [
                            GestureDetector(
                              onTap: () => _openImagePreview(i),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.memory(
                                  _pagesBytes[i],
                                  width: 58,
                                  height: 68,
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                            Positioned(
                              left: 3,
                              bottom: 3,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 4, vertical: 1),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.68),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  'T${i + 1}',
                                  style: const TextStyle(
                                    fontSize: 9.5,
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              right: 2,
                              bottom: 2,
                              child: GestureDetector(
                                onTap: () => _openFilterDialog(i),
                                child: Container(
                                  width: 20,
                                  height: 20,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0D9488)
                                        .withValues(alpha: 0.92),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.auto_fix_high_rounded,
                                    size: 12,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              right: 2,
                              top: 2,
                              child: GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _pagesBytes.removeAt(i);
                                    _pagesB64.removeAt(i);
                                  });
                                },
                                child: Container(
                                  width: 18,
                                  height: 18,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFEF4444),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.close_rounded,
                                    size: 12,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _outputMode == 'pdf'
                            ? FilledButton.icon(
                                onPressed: _exportingPdf ? null : _sharePdf,
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFFDC2626),
                                  foregroundColor: Colors.white,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 10),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: _exportingPdf
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(Icons.picture_as_pdf_rounded,
                                        size: 18),
                                label: Text(
                                  _exportingPdf
                                      ? 'Đang tạo PDF...'
                                      : 'Xuất & Share PDF (${_pagesBytes.length} trang)',
                                  style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800),
                                ),
                              )
                            : FilledButton.icon(
                                onPressed: _scanning
                                    ? null
                                    : () => _runScan(append: false),
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF2563EB),
                                  foregroundColor: Colors.white,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 10),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: _scanning
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(Icons.document_scanner_rounded,
                                        size: 18),
                                label: Text(
                                  _scanning
                                      ? 'Đang nhận diện ${_pagesBytes.length} trang...'
                                      : (_outputMode == 'xlsx'
                                          ? 'OCR bảng (${_pagesBytes.length} trang) → Excel'
                                          : 'Quét ${_pagesBytes.length} trang vào soạn thảo'),
                                  style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800),
                                ),
                              ),
                      ),
                      if (hasText && !_scanning) ...[
                        const SizedBox(width: 6),
                        OutlinedButton(
                          onPressed: () => _runScan(append: true),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Text(
                            'Nối tiếp',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),

          // ── Vùng soạn thảo & chỉnh sửa tại chỗ ──
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
              child: Container(
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  children: [
                    // Tiêu đề văn bản
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                      child: TextField(
                        controller: _titleCtrl,
                        onChanged: (_) => _scheduleAutoSave(),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Tiêu đề văn bản (tùy chọn)...',
                          hintStyle: TextStyle(
                            color: mutedText,
                            fontWeight: FontWeight.w500,
                          ),
                          border: InputBorder.none,
                          isDense: true,
                        ),
                      ),
                    ),
                    Divider(height: 1, color: borderColor),

                    // Thanh định dạng nhanh
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      child: Row(
                        children: [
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
                          _fmtBtn(
                            label: 'H',
                            tooltip: 'Tiêu đề mục (# )',
                            bold: true,
                            isDark: isDark,
                            onTap: () => _insertLinePrefix('# '),
                          ),
                          _fmtBtn(
                            label: '•',
                            tooltip: 'Gạch đầu dòng (- )',
                            isDark: isDark,
                            onTap: () => _insertLinePrefix('- '),
                          ),
                          const SizedBox(width: 4),
                          _fmtBtn(
                            label: 'Dọn dòng',
                            tooltip: 'Gộp khoảng trắng và dòng trống thừa',
                            isDark: isDark,
                            onTap: _cleanFormattingNow,
                          ),
                          _fmtBtn(
                            label: 'Hoàn tác',
                            tooltip: 'Quay lại bước chỉnh sửa trước',
                            isDark: isDark,
                            onTap: _undoEdit,
                          ),
                          _fmtBtn(
                            label: 'A-',
                            tooltip: 'Thu nhỏ cỡ chữ',
                            isDark: isDark,
                            onTap: () => setState(() {
                              _editorFontSize =
                                  (_editorFontSize - 1.5).clamp(12.0, 24.0);
                            }),
                          ),
                          _fmtBtn(
                            label: 'A+',
                            tooltip: 'Phóng to cỡ chữ',
                            isDark: isDark,
                            onTap: () => setState(() {
                              _editorFontSize =
                                  (_editorFontSize + 1.5).clamp(12.0, 24.0);
                            }),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: borderColor),

                    // Trình soạn thảo chính
                    Expanded(
                      child: TextField(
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
                          contentPadding: const EdgeInsets.all(12),
                          border: InputBorder.none,
                          hintText:
                              'Chụp ảnh hoặc chọn ảnh chữ viết tay rồi bấm "Quét vào soạn thảo", hoặc gõ trực tiếp tại đây...\n\n'
                              'Mẹo định dạng khi xuất Word (.docx):\n'
                              '• # Tiêu đề mục\n'
                              '• - Gạch đầu dòng\n'
                              '• **chữ in đậm**, *chữ in nghiêng*',
                          hintStyle: TextStyle(
                            fontSize: 13,
                            color: mutedText,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ),

                    // Chân trang thống kê từ + trạng thái OCR
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: borderColor)),
                      ),
                      child: Row(
                        children: [
                          Text(
                            '$_wordCount từ • ${_contentCtrl.text.length} ký tự',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: mutedText,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _lastScanMeta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF0D9488),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // ── Thanh xuất & chia sẻ: Sao chép | Chia sẻ chữ | Chia sẻ Word (.docx) ──
          Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
            decoration: BoxDecoration(
              color: cardBg,
              border: Border(top: BorderSide(color: borderColor)),
            ),
            child: Row(
              children: [
                OutlinedButton.icon(
                  onPressed: hasText ? _copyText : null,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text(
                    'Chép',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: hasText ? _shareText : null,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.share_rounded, size: 16),
                    label: const Text(
                      'Chia sẻ chữ',
                      style: TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _outputMode == 'pdf'
                        ? ((_pagesB64.isNotEmpty && !_exportingPdf)
                            ? _sharePdf
                            : null)
                        : _outputMode == 'xlsx'
                            ? ((hasText && !_exportingXlsx)
                                ? _shareExcelXlsx
                                : null)
                            : ((hasText && !_exportingWord)
                                ? _shareWordDocx
                                : null),
                    style: FilledButton.styleFrom(
                      backgroundColor: _outputMode == 'pdf'
                          ? const Color(0xFFDC2626)
                          : (_outputMode == 'xlsx'
                              ? const Color(0xFF15803D)
                              : const Color(0xFF1D4ED8)),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: (_exportingWord || _exportingPdf || _exportingXlsx)
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            _outputMode == 'pdf'
                                ? Icons.picture_as_pdf_rounded
                                : (_outputMode == 'xlsx'
                                    ? Icons.table_chart_rounded
                                    : Icons.description_rounded),
                            size: 16,
                          ),
                    label: Text(
                      _outputMode == 'pdf'
                          ? 'Share PDF'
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
}
