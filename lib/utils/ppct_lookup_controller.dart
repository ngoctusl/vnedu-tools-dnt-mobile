import 'dart:async';
import 'package:flutter/foundation.dart';

/// Kết quả chuẩn hóa cho 1 lần tra cứu tên bài PPCT.
class PpctLookupOutcome {
  final bool ok;
  final String title;
  final String error;
  final String apiName;

  const PpctLookupOutcome({
    required this.ok,
    this.title = '',
    this.error = '',
    this.apiName = 'MOBILE_LBG_LOOKUP_PPCT',
  });

  factory PpctLookupOutcome.fromBridge(
    Map<String, dynamic> res, {
    String apiName = 'MOBILE_LBG_LOOKUP_PPCT',
    List<String> titleKeys = const ['tenBai', 'lectureContent', 'content'],
  }) {
    String title = '';
    for (final k in titleKeys) {
      final v = (res[k] ?? '').toString().trim();
      if (v.isNotEmpty) {
        title = v;
        break;
      }
    }
    final ok = res['ok'] == true;
    final err = (res['error'] ?? res['msg'] ?? '').toString().trim();
    return PpctLookupOutcome(
      ok: ok,
      title: title,
      error: ok ? '' : (err.isNotEmpty ? '[$apiName] $err' : '[$apiName] Không nhận được dữ liệu PPCT.'),
      apiName: apiName,
    );
  }
}

/// Bộ điều khiển tra PPCT dùng chung cho toàn app:
/// - Gắn [_ppctRequestSeq] bỏ qua mọi phản hồi cũ (anti-stale response).
/// - Tự hủy [Timer] khi [dispose] hoặc khi có thao tác mới.
/// - Bảo vệ nội dung giáo viên tự gõ bằng cờ [_isManualTitle].
/// - Hiển thị rõ trạng thái (Đang tra PPCT... / Không có dữ liệu PPCT / lỗi API tường minh).
class PpctLookupController {
  Timer? _debounce;
  int _ppctRequestSeq = 0;
  bool _disposed = false;

  bool _isManualTitle = false;
  bool get isManualTitle => _isManualTitle;

  bool isLoading = false;
  String statusMessage = '';
  bool isError = false;

  /// Gọi khi giáo viên tự gõ/sửa ô Tên bài. Nếu xóa trắng ô, mở lại quyền tự điền PPCT.
  void markManualTitle(String currentText) {
    _isManualTitle = currentText.trim().isNotEmpty;
  }

  /// Đặt trực tiếp cờ bảo vệ tiêu đề thủ công (ví dụ khi mở form sửa bài đã có sẵn tên).
  void setManualTitle(bool value) {
    _isManualTitle = value;
  }

  void cancel() {
    _debounce?.cancel();
    _debounce = null;
    _ppctRequestSeq++;
    isLoading = false;
  }

  void schedule({
    Duration delay = const Duration(milliseconds: 450),
    required Future<PpctLookupOutcome> Function() fetcher,
    required void Function(String title) onApplyTitle,
    required VoidCallback onStateChanged,
    bool forceOverwrite = false,
  }) {
    if (_disposed) return;
    _debounce?.cancel();
    _debounce = Timer(delay, () {
      runNow(
        fetcher: fetcher,
        onApplyTitle: onApplyTitle,
        onStateChanged: onStateChanged,
        forceOverwrite: forceOverwrite,
      );
    });
  }

  Future<void> runNow({
    required Future<PpctLookupOutcome> Function() fetcher,
    required void Function(String title) onApplyTitle,
    required VoidCallback onStateChanged,
    bool forceOverwrite = false,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (_disposed) return;
    _debounce?.cancel();
    _debounce = null;
    if (forceOverwrite) {
      _isManualTitle = false;
    }
    final int seq = ++_ppctRequestSeq;
    isLoading = true;
    isError = false;
    statusMessage = 'Đang tra PPCT...';
    onStateChanged();

    try {
      final outcome = await fetcher().timeout(
        timeout,
        onTimeout: () => const PpctLookupOutcome(
          ok: false,
          error: '[PPCT] Quá thời gian phản hồi khi tra PPCT.',
        ),
      );
      if (_disposed || seq != _ppctRequestSeq) return;
      isLoading = false;
      if (outcome.ok && outcome.title.isNotEmpty) {
        if (forceOverwrite || !_isManualTitle) {
          onApplyTitle(outcome.title);
          statusMessage = '';
          isError = false;
        } else {
          statusMessage = 'Đã giữ tên bài tự nhập (bấm Tra lại để ghi đè)';
          isError = false;
        }
      } else if (outcome.ok) {
        statusMessage = 'Không có dữ liệu PPCT';
        isError = false;
      } else {
        statusMessage = outcome.error.isNotEmpty
            ? outcome.error
            : 'Không có dữ liệu PPCT';
        isError = true;
      }
      onStateChanged();
    } catch (e) {
      if (_disposed || seq != _ppctRequestSeq) return;
      isLoading = false;
      isError = true;
      statusMessage = '[PPCT] Lỗi tra cứu: $e';
      onStateChanged();
    }
  }

  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    _debounce = null;
    _ppctRequestSeq++;
  }
}
