import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../services/background_permission_service.dart';

class DoubleSheetCropResult {
  final String base64;
  final Uint8List bytes;
  final double aspectRatio;

  const DoubleSheetCropResult({
    required this.base64,
    required this.bytes,
    required this.aspectRatio,
  });
}

/// Dialog căn khung cắt đúng tỉ lệ Trang 1 cho bài kiểm tra giấy đôi / A3 gấp đôi.
/// - Không cần gấp ngược tờ giấy: có vạch gáy giữa ở mép phải (T2) hoặc mép trái (T3).
/// - Tự nới lề an toàn 3% để tránh hụt chữ khi máy hơi nghiêng hoặc giấy rách/gấp góc.
class DoubleSheetCropDialog extends StatefulWidget {
  final int pageStep; // 1..4
  final String rawBase64;
  final Uint8List rawBytes;
  final double lockedAspectRatio; // w / h (ví dụ ~0.71 cho A4/A3 gấp đôi)
  final BackgroundPermissionService bg;

  const DoubleSheetCropDialog({
    super.key,
    required this.pageStep,
    required this.rawBase64,
    required this.rawBytes,
    required this.lockedAspectRatio,
    required this.bg,
  });

  @override
  State<DoubleSheetCropDialog> createState() => _DoubleSheetCropDialogState();
}

class _DoubleSheetCropDialogState extends State<DoubleSheetCropDialog> {
  final TransformationController _txCtrl = TransformationController();
  int _imgW = 0;
  int _imgH = 0;
  bool _loadingMeta = true;
  bool _cropping = false;
  bool _safetyMargin3Pct = true;
  bool _lockRatio = true;
  Size _viewportSize = Size.zero;
  Size _fittedImgSize = Size.zero;
  Rect _frameRect = Rect.zero;

  String get _stepTitle {
    switch (widget.pageStep) {
      case 1:
        return 'Trang 1/4 — Bìa (điểm & lời phê)';
      case 2:
        return 'Trang 2/4 — Mở phẳng (nửa trái)';
      case 3:
        return 'Trang 3/4 — Lia sang phải (nửa phải)';
      case 4:
        return 'Trang 4/4 — Lật mặt sau';
      default:
        return 'Căn khung trang giấy đôi';
    }
  }

  String get _stepHint {
    switch (widget.pageStep) {
      case 1:
        return 'Căn gọn trang bìa. Tỉ lệ rộng/cao của T1 sẽ được khóa tự động cho T2–T4.';
      case 2:
        return 'Đặt đường gấp giữa sát vạch GÁY màu cam bên PHẢI. Giấy rách/gấp góc vẫn cắt chuẩn.';
      case 3:
        return 'Đặt đường gấp giữa sát vạch GÁY màu cam bên TRÁI. Kéo/phóng to ảnh cho vừa khung.';
      case 4:
        return 'Lật mặt sau như ban đầu và căn khớp khung theo đúng tỉ lệ T1.';
      default:
        return 'Kéo di chuyển hoặc chụm 2 ngón phóng to ảnh cho vừa khung.';
    }
  }

  @override
  void initState() {
    super.initState();
    _decodeSize();
  }

  @override
  void dispose() {
    _txCtrl.dispose();
    super.dispose();
  }

  Future<void> _decodeSize() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.rawBytes);
      final frame = await codec.getNextFrame();
      final w = frame.image.width;
      final h = frame.image.height;
      frame.image.dispose();
      codec.dispose();
      if (!mounted) return;
      setState(() {
        _imgW = w;
        _imgH = h;
        _loadingMeta = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMeta = false);
    }
  }

  void _computeLayout(Size areaSize) {
    _viewportSize = areaSize;
    if (_imgW <= 0 || _imgH <= 0) return;

    final imgRatio = _imgW / _imgH;
    double drawW = areaSize.width;
    double drawH = drawW / imgRatio;
    if (drawH > areaSize.height) {
      drawH = areaSize.height;
      drawW = drawH * imgRatio;
    }
    _fittedImgSize = Size(drawW, drawH);

    final targetRatio = _lockRatio
        ? widget.lockedAspectRatio.clamp(0.50, 0.92)
        : imgRatio.clamp(0.50, 1.80);

    double fw = areaSize.width * 0.88;
    double fh = fw / targetRatio;
    if (fh > areaSize.height * 0.88) {
      fh = areaSize.height * 0.88;
      fw = fh * targetRatio;
    }
    _frameRect = Rect.fromCenter(
      center: Offset(areaSize.width / 2, areaSize.height / 2),
      width: fw,
      height: fh,
    );
  }

  void _applyPreset(String mode) {
    if (_viewportSize.isEmpty || _fittedImgSize.isEmpty || _frameRect.isEmpty) {
      return;
    }
    final imgLeft0 = (_viewportSize.width - _fittedImgSize.width) / 2;
    final imgTop0 = (_viewportSize.height - _fittedImgSize.height) / 2;

    if (mode == 'center') {
      final scaleX = _frameRect.width / _fittedImgSize.width;
      final scaleY = _frameRect.height / _fittedImgSize.height;
      final s = scaleX > scaleY ? scaleX : scaleY;
      final cx = _viewportSize.width / 2;
      final cy = _viewportSize.height / 2;
      final tx = cx - cx * s;
      final ty = cy - cy * s;
      _txCtrl.value = Matrix4.identity()
        ..setEntry(0, 0, s)
        ..setEntry(1, 1, s)
        ..setEntry(0, 3, tx)
        ..setEntry(1, 3, ty);
      return;
    }

    // Nửa trái / nửa phải khi người dùng chụp toàn cảnh cả tờ giấy đôi mở phẳng
    final halfW = _fittedImgSize.width / 2;
    final s = (_frameRect.height / _fittedImgSize.height)
        .clamp(_frameRect.width / halfW, 4.0);
    final srcX = mode == 'left' ? imgLeft0 : (imgLeft0 + halfW);
    final tx = _frameRect.left - srcX * s +
        (mode == 'right' ? (_frameRect.width - halfW * s) : 0.0);
    final ty = _frameRect.top - imgTop0 * s;
    _txCtrl.value = Matrix4.identity()
      ..setEntry(0, 0, s)
      ..setEntry(1, 1, s)
      ..setEntry(0, 3, tx)
      ..setEntry(1, 3, ty);
  }

  Future<void> _confirmCrop() async {
    if (_cropping || _imgW <= 0 || _imgH <= 0 || _fittedImgSize.isEmpty) {
      return;
    }
    setState(() => _cropping = true);
    try {
      final inv = Matrix4.inverted(_txCtrl.value);
      final tlView = MatrixUtils.transformPoint(inv, _frameRect.topLeft);
      final brView = MatrixUtils.transformPoint(inv, _frameRect.bottomRight);

      final imgLeft0 = (_viewportSize.width - _fittedImgSize.width) / 2;
      final imgTop0 = (_viewportSize.height - _fittedImgSize.height) / 2;

      double nl = (tlView.dx - imgLeft0) / _fittedImgSize.width;
      double nt = (tlView.dy - imgTop0) / _fittedImgSize.height;
      double nr = (brView.dx - imgLeft0) / _fittedImgSize.width;
      double nb = (brView.dy - imgTop0) / _fittedImgSize.height;

      if (_safetyMargin3Pct) {
        final padW = (nr - nl) * 0.03;
        final padH = (nb - nt) * 0.03;
        nl -= padW;
        nr += padW;
        nt -= padH;
        nb += padH;
      }

      nl = nl.clamp(0.0, 0.96);
      nt = nt.clamp(0.0, 0.96);
      nr = nr.clamp(nl + 0.04, 1.0);
      nb = nb.clamp(nt + 0.04, 1.0);

      final nw = nr - nl;
      final nh = nb - nt;

      final res = await widget.bg.cropImageNormalized(
        base64: widget.rawBase64,
        left: nl,
        top: nt,
        width: nw,
        height: nh,
      );
      if (!mounted) return;
      if (res != null &&
          res['ok'] == true &&
          (res['base64'] ?? '').toString().isNotEmpty) {
        final outB64 = res['base64'].toString();
        final outW = (res['width'] as num?)?.toInt() ?? 0;
        final outH = (res['height'] as num?)?.toInt() ?? 0;
        final ratio = (outW > 0 && outH > 0)
            ? (outW / outH)
            : widget.lockedAspectRatio;
        Navigator.pop(
          context,
          DoubleSheetCropResult(
            base64: outB64,
            bytes: base64Decode(outB64),
            aspectRatio: ratio,
          ),
        );
      } else {
        // Fallback giữ nguyên ảnh nếu cắt lỗi
        Navigator.pop(
          context,
          DoubleSheetCropResult(
            base64: widget.rawBase64,
            bytes: widget.rawBytes,
            aspectRatio: _imgW / _imgH,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _cropping = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final showRightSpine = widget.pageStep == 2;
    final showLeftSpine = widget.pageStep == 3;

    return Dialog(
      insetPadding: const EdgeInsets.all(10),
      backgroundColor: const Color(0xFF0B1120),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: double.infinity,
        height: MediaQuery.of(context).size.height * 0.84,
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _stepTitle,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _stepHint,
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                  ),
                ],
              ),
            ),

            // Vùng căn & cắt ảnh
            Expanded(
              child: _loadingMeta
                  ? const Center(child: CircularProgressIndicator())
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final areaSize =
                            Size(constraints.maxWidth, constraints.maxHeight);
                        _computeLayout(areaSize);
                        return ClipRect(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              InteractiveViewer(
                                transformationController: _txCtrl,
                                minScale: 0.5,
                                maxScale: 4.5,
                                boundaryMargin: const EdgeInsets.all(260),
                                child: Center(
                                  child: Image.memory(
                                    widget.rawBytes,
                                    width: _fittedImgSize.width,
                                    height: _fittedImgSize.height,
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              ),
                              // Lớp mờ bên ngoài khung + viền khung tỉ lệ T1 + vạch gáy giữa
                              IgnorePointer(
                                child: CustomPaint(
                                  painter: _CropFramePainter(
                                    frame: _frameRect,
                                    showRightSpine: showRightSpine,
                                    showLeftSpine: showLeftSpine,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),

            // Hàng preset nhanh
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                alignment: WrapAlignment.center,
                children: [
                  _miniChip(
                    label: 'Khóa tỉ lệ T1 (${widget.lockedAspectRatio.toStringAsFixed(2)})',
                    active: _lockRatio,
                    onTap: () => setState(() => _lockRatio = !_lockRatio),
                  ),
                  _miniChip(
                    label: 'Nới lề 3%',
                    active: _safetyMargin3Pct,
                    onTap: () =>
                        setState(() => _safetyMargin3Pct = !_safetyMargin3Pct),
                  ),
                  _miniChip(
                    label: 'Căn giữa',
                    active: false,
                    onTap: () => _applyPreset('center'),
                  ),
                  _miniChip(
                    label: 'Nửa trái',
                    active: false,
                    onTap: () => _applyPreset('left'),
                  ),
                  _miniChip(
                    label: 'Nửa phải',
                    active: false,
                    onTap: () => _applyPreset('right'),
                  ),
                ],
              ),
            ),

            // Nút hành động
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
              child: Row(
                children: [
                  OutlinedButton(
                    onPressed: _cropping
                        ? null
                        : () => Navigator.pop(
                              context,
                              DoubleSheetCropResult(
                                base64: widget.rawBase64,
                                bytes: widget.rawBytes,
                                aspectRatio: _imgW > 0 && _imgH > 0
                                    ? _imgW / _imgH
                                    : widget.lockedAspectRatio,
                              ),
                            ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      side: const BorderSide(color: Color(0xFF334155)),
                    ),
                    child: const Text('Nguyên ảnh'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _cropping ? null : _confirmCrop,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0D9488),
                        foregroundColor: Colors.white,
                      ),
                      icon: _cropping
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.crop_rounded, size: 17),
                      label: Text(
                        _cropping ? 'Đang cắt...' : 'Cắt & Lưu T${widget.pageStep}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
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

  Widget _miniChip({
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF0D9488).withValues(alpha: 0.25)
              : const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active
                ? const Color(0xFF14B8A6)
                : const Color(0xFF334155),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: active ? const Color(0xFF2DD4BF) : Colors.white70,
          ),
        ),
      ),
    );
  }
}

class _CropFramePainter extends CustomPainter {
  final Rect frame;
  final bool showRightSpine;
  final bool showLeftSpine;

  const _CropFramePainter({
    required this.frame,
    required this.showRightSpine,
    required this.showLeftSpine,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (frame.isEmpty) return;

    // Nền mờ bên ngoài vùng cắt
    final mask = Path()
      ..addRect(Offset.zero & size)
      ..addRect(frame)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      mask,
      Paint()..color = Colors.black.withValues(alpha: 0.56),
    );

    // Viền khung chính
    canvas.drawRect(
      frame,
      Paint()
        ..color = const Color(0xFF2DD4BF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // Vạch gáy giữa màu cam (để đặt đường gấp tờ giấy đôi)
    final spinePaint = Paint()
      ..color = const Color(0xFFF59E0B)
      ..strokeWidth = 3.5;
    if (showRightSpine) {
      canvas.drawLine(frame.topRight, frame.bottomRight, spinePaint);
      _drawSpineLabel(canvas, Offset(frame.right - 36, frame.top + 10));
    }
    if (showLeftSpine) {
      canvas.drawLine(frame.topLeft, frame.bottomLeft, spinePaint);
      _drawSpineLabel(canvas, Offset(frame.left + 6, frame.top + 10));
    }
  }

  void _drawSpineLabel(Canvas canvas, Offset pos) {
    final tp = TextPainter(
      text: const TextSpan(
        text: 'GÁY',
        style: TextStyle(
          color: Color(0xFFFBBF24),
          fontSize: 10.5,
          fontWeight: FontWeight.w900,
          backgroundColor: Color(0xAA000000),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(covariant _CropFramePainter oldDelegate) {
    return oldDelegate.frame != frame ||
        oldDelegate.showRightSpine != showRightSpine ||
        oldDelegate.showLeftSpine != showLeftSpine;
  }
}
