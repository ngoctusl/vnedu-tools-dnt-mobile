import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../services/background_permission_service.dart';

class ScanFilterResult {
  final String base64;
  final Uint8List bytes;
  final String mode;
  final double brightness;
  final double contrast;
  final int rotateDeg;
  final bool applyAll;

  const ScanFilterResult({
    required this.base64,
    required this.bytes,
    required this.mode,
    required this.brightness,
    required this.contrast,
    required this.rotateDeg,
    required this.applyAll,
  });
}

/// Dialog chỉnh hiệu ứng ảnh kiểu CamScanner:
/// Gốc | Tự động | Trắng sáng (Magic) | Xám | Đen trắng (B&W) | Sắc nét
/// + chỉnh Độ sáng / Tương phản / Xoay 90° + tùy chọn Áp dụng cho tất cả trang.
class ScanFilterDialog extends StatefulWidget {
  final int pageIndex;
  final int totalPages;
  final String rawBase64;
  final Uint8List rawBytes;
  final BackgroundPermissionService bg;

  const ScanFilterDialog({
    super.key,
    required this.pageIndex,
    required this.totalPages,
    required this.rawBase64,
    required this.rawBytes,
    required this.bg,
  });

  @override
  State<ScanFilterDialog> createState() => _ScanFilterDialogState();
}

class _ScanFilterDialogState extends State<ScanFilterDialog> {
  String _mode = 'magic';
  double _brightness = 0.0;
  double _contrast = 1.0;
  int _rotateDeg = 0;
  bool _processing = false;
  late String _previewB64;
  late Uint8List _previewBytes;

  static const List<Map<String, String>> _presets = [
    {'id': 'original', 'label': 'Gốc'},
    {'id': 'auto', 'label': 'Tự động'},
    {'id': 'magic', 'label': 'Trắng sáng'},
    {'id': 'grayscale', 'label': 'Xám'},
    {'id': 'bw', 'label': 'Đen trắng'},
    {'id': 'sharp', 'label': 'Sắc nét'},
  ];

  @override
  void initState() {
    super.initState();
    _previewB64 = widget.rawBase64;
    _previewBytes = widget.rawBytes;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refreshPreview();
    });
  }

  Future<void> _refreshPreview() async {
    if (_processing) return;
    if (_mode == 'original' &&
        _brightness == 0.0 &&
        _contrast == 1.0 &&
        _rotateDeg == 0) {
      if (mounted) {
        setState(() {
          _previewB64 = widget.rawBase64;
          _previewBytes = widget.rawBytes;
        });
      }
      return;
    }
    setState(() => _processing = true);
    try {
      final res = await widget.bg.applyScanFilter(
        base64: widget.rawBase64,
        mode: _mode,
        brightness: _brightness,
        contrast: _contrast,
        rotateDeg: _rotateDeg,
      );
      if (!mounted) return;
      if (res != null &&
          res['ok'] == true &&
          (res['base64'] ?? '').toString().isNotEmpty) {
        final b64 = res['base64'].toString();
        setState(() {
          _previewB64 = b64;
          _previewBytes = base64Decode(b64);
        });
      }
    } finally {
      if (mounted) setState(() => _processing = false);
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
        height: MediaQuery.of(context).size.height * 0.85,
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
                    child: Text(
                      'Hiệu ứng trang T${widget.pageIndex + 1}/${widget.totalPages}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Xoay 90°',
                    onPressed: _processing
                        ? null
                        : () {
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
                ],
              ),
            ),

            const SizedBox(height: 8),

            // Dải preset kiểu CamScanner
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
                          style: TextStyle(color: Colors.white70, fontSize: 11.5),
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
                          style: TextStyle(color: Colors.white70, fontSize: 11.5),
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
