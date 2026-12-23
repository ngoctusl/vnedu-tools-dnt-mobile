import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../services/background_permission_service.dart';

class ScanFilterResult {
  final String base64;
  final Uint8List bytes;
  final String mode;
  final String appliedLabel;
  final double brightness;
  final double contrast;
  final int rotateDeg;
  final bool applyAll;

  const ScanFilterResult({
    required this.base64,
    required this.bytes,
    required this.mode,
    this.appliedLabel = '',
    required this.brightness,
    required this.contrast,
    required this.rotateDeg,
    required this.applyAll,
  });
}

/// Dialog chỉnh hiệu ứng ảnh chuẩn CamScanner đầy đủ:
/// Tự động (chọn bộ lọc tối ưu theo ảnh) | Trắng sáng (Magic) | Khử bóng | Làm sáng |
/// Nâng cao | Xám | Đen trắng | Đen trắng 2 | Tiết kiệm mực | Sắc nét | Gốc
class ScanFilterDialog extends StatefulWidget {
  final int pageIndex;
  final int totalPages;
  final String rawBase64;
  final Uint8List rawBytes;
  final String initialMode;
  final BackgroundPermissionService bg;

  const ScanFilterDialog({
    super.key,
    required this.pageIndex,
    required this.totalPages,
    required this.rawBase64,
    required this.rawBytes,
    this.initialMode = 'auto',
    required this.bg,
  });

  @override
  State<ScanFilterDialog> createState() => _ScanFilterDialogState();
}

class _ScanFilterDialogState extends State<ScanFilterDialog> {
  late String _mode;
  double _brightness = 0.0;
  double _contrast = 1.0;
  int _rotateDeg = 0;
  bool _processing = false;
  bool _pendingRefresh = false;
  int _previewVersion = 0;
  String _appliedLabel = '';
  String _errorMsg = '';
  late String _previewB64;
  late Uint8List _previewBytes;

  static const List<Map<String, String>> _presets = [
    {'id': 'auto', 'label': 'Tự động'},
    {'id': 'magic', 'label': 'Trắng sáng'},
    {'id': 'no_shadow', 'label': 'Khử bóng'},
    {'id': 'lighten', 'label': 'Làm sáng'},
    {'id': 'enhance', 'label': 'Nâng cao'},
    {'id': 'grayscale', 'label': 'Xám'},
    {'id': 'bw', 'label': 'Đen trắng'},
    {'id': 'bw2', 'label': 'Đen trắng 2'},
    {'id': 'eco', 'label': 'Tiết kiệm mực'},
    {'id': 'sharp', 'label': 'Sắc nét'},
    {'id': 'original', 'label': 'Gốc'},
  ];

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _previewB64 = widget.rawBase64;
    _previewBytes = widget.rawBytes;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refreshPreview();
    });
  }

  Future<void> _refreshPreview() async {
    if (_processing) {
      _pendingRefresh = true;
      return;
    }
    if (_mode == 'original' &&
        _brightness == 0.0 &&
        _contrast == 1.0 &&
        _rotateDeg == 0) {
      if (mounted) {
        setState(() {
          _previewB64 = widget.rawBase64;
          _previewBytes = widget.rawBytes;
          _appliedLabel = 'Gốc';
          _errorMsg = '';
          _previewVersion++;
        });
      }
      return;
    }
    setState(() {
      _processing = true;
      _errorMsg = '';
    });
    final reqMode = _mode;
    final reqBrightness = _brightness;
    final reqContrast = _contrast;
    final reqRotate = _rotateDeg;
    try {
      final res = await widget.bg.applyScanFilter(
        base64: widget.rawBase64,
        mode: reqMode,
        brightness: reqBrightness,
        contrast: reqContrast,
        rotateDeg: reqRotate,
      );
      if (!mounted) return;
      if (res != null &&
          res['ok'] == true &&
          (res['base64'] ?? '').toString().isNotEmpty) {
        final b64 = res['base64'].toString();
        final decoded = base64Decode(b64);
        setState(() {
          _previewB64 = b64;
          _previewBytes = decoded;
          _appliedLabel = (res['appliedLabel'] ?? '').toString();
          _previewVersion++;
        });
      } else {
        setState(() {
          _errorMsg = (res?['error'] ?? 'Không áp dụng được bộ lọc.').toString();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMsg = 'Lỗi xử lý ảnh: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _processing = false);
        if (_pendingRefresh) {
          _pendingRefresh = false;
          _refreshPreview();
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(10),
      backgroundColor: const Color(0xFF0B1120),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: double.infinity,
        height: MediaQuery.of(context).size.height * 0.86,
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
              child: Row(
                children: [
                  const Icon(Icons.auto_fix_high_rounded,
                      color: Color(0xFF2DD4BF), size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Bộ lọc trang T${widget.pageIndex + 1}/${widget.totalPages}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (_appliedLabel.isNotEmpty)
                          Text(
                            _appliedLabel,
                            style: const TextStyle(
                              color: Color(0xFF2DD4BF),
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Xoay 90°',
                    onPressed: () {
                      setState(() => _rotateDeg = (_rotateDeg + 90) % 360);
                      _refreshPreview();
                    },
                    icon: const Icon(Icons.rotate_right_rounded,
                        color: Colors.white),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon:
                        const Icon(Icons.close_rounded, color: Colors.white70),
                  ),
                ],
              ),
            ),

            // Xem trước ảnh
            Expanded(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: InteractiveViewer(
                        minScale: 0.8,
                        maxScale: 4.0,
                        child: Image.memory(
                          _previewBytes,
                          key: ValueKey('filter_prev_$_previewVersion'),
                          gaplessPlayback: true,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                  if (_processing)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFF2DD4BF),
                            ),
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Đang xử lý ảnh...',
                            style: TextStyle(color: Colors.white, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  if (_errorMsg.isNotEmpty && !_processing)
                    Positioned(
                      bottom: 10,
                      left: 18,
                      right: 18,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDC2626).withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _errorMsg,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 11.5),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                ],
              ),
            ),

            const SizedBox(height: 8),

            // Dải preset đầy đủ chuẩn CamScanner
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: _presets.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, i) {
                  final p = _presets[i];
                  final selected = _mode == p['id'];
                  return ChoiceChip(
                    label: Text(
                      p['label']!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            selected ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                    selected: selected,
                    selectedColor: const Color(0xFF0D9488),
                    backgroundColor: const Color(0xFF1E293B),
                    labelStyle: TextStyle(
                      color: selected ? Colors.white : Colors.white70,
                    ),
                    onSelected: (_) {
                      setState(() => _mode = p['id']!);
                      _refreshPreview();
                    },
                  );
                },
              ),
            ),

            // Thanh trượt Độ sáng & Tương phản
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
              child: Column(
                children: [
                  Row(
                    children: [
                      const SizedBox(
                        width: 72,
                        child: Text(
                          'Độ sáng',
                          style:
                              TextStyle(color: Colors.white70, fontSize: 11.5),
                        ),
                      ),
                      Expanded(
                        child: Slider(
                          value: _brightness,
                          min: -50,
                          max: 50,
                          divisions: 20,
                          activeColor: const Color(0xFF14B8A6),
                          onChanged: (v) => setState(() => _brightness = v),
                          onChangeEnd: (_) => _refreshPreview(),
                        ),
                      ),
                      SizedBox(
                        width: 34,
                        child: Text(
                          _brightness.round().toString(),
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      const SizedBox(
                        width: 72,
                        child: Text(
                          'Tương phản',
                          style:
                              TextStyle(color: Colors.white70, fontSize: 11.5),
                        ),
                      ),
                      Expanded(
                        child: Slider(
                          value: _contrast,
                          min: 0.6,
                          max: 2.0,
                          divisions: 14,
                          activeColor: const Color(0xFF14B8A6),
                          onChanged: (v) => setState(() => _contrast = v),
                          onChangeEnd: (_) => _refreshPreview(),
                        ),
                      ),
                      SizedBox(
                        width: 34,
                        child: Text(
                          _contrast.toStringAsFixed(1),
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Nút áp dụng
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: Row(
                children: [
                  if (widget.totalPages > 1) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _processing
                            ? null
                            : () => Navigator.pop(
                                  context,
                                  ScanFilterResult(
                                    base64: _previewB64,
                                    bytes: _previewBytes,
                                    mode: _mode,
                                    appliedLabel: _appliedLabel,
                                    brightness: _brightness,
                                    contrast: _contrast,
                                    rotateDeg: _rotateDeg,
                                    applyAll: true,
                                  ),
                                ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF2DD4BF),
                          side: const BorderSide(color: Color(0xFF0D9488)),
                        ),
                        child: const Text(
                          'Áp dụng tất cả',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _processing
                          ? null
                          : () => Navigator.pop(
                                context,
                                ScanFilterResult(
                                  base64: _previewB64,
                                  bytes: _previewBytes,
                                  mode: _mode,
                                  appliedLabel: _appliedLabel,
                                  brightness: _brightness,
                                  contrast: _contrast,
                                  rotateDeg: _rotateDeg,
                                  applyAll: false,
                                ),
                              ),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0D9488),
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.check_rounded, size: 17),
                      label: const Text(
                        'Áp dụng',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
