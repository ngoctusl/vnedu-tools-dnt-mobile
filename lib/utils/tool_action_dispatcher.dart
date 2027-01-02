import 'dart:async';
import '../services/app_shared_data_store.dart';
import '../services/shared_sync_hub_service.dart';
import 'input_sanitizer.dart';

/// Bộ điều phối hành động dùng chung (ToolActionDispatcher):
/// - Chống bấm đúp / race condition bằng khóa in-flight theo sessionEpoch.
/// - Bọc try/finally + timeout 30s đảm bảo không bao giờ treo khóa vĩnh viễn.
/// - Chuẩn hóa kết quả về [ApiResult], bảo toàn hộp đen lỗi [apiName].
/// - Chỉ gọi clearToolState(namespace) khi kết quả ok == true (lỗi mạng giữ nguyên nháp).
class ToolActionDispatcher {
  ToolActionDispatcher._();
  static final ToolActionDispatcher instance = ToolActionDispatcher._();

  final Set<String> _activeKeys = <String>{};

  bool isBusy(String actionKey) {
    final ep = AppSharedDataStore.instance.sessionEpoch;
    return _activeKeys.contains('ep$ep:$actionKey');
  }

  Future<ApiResult<Map<String, dynamic>>> dispatch({
    required String apiName,
    required Future<Map<String, dynamic>> Function() runner,
    String? namespace,
    String? dedupeKey,
    Duration timeout = const Duration(seconds: 30),
    bool clearDraftOnSuccess = false,
  }) async {
    final int reqEpoch = AppSharedDataStore.instance.sessionEpoch;
    final String lockKey = 'ep$reqEpoch:${dedupeKey ?? apiName}';
    if (_activeKeys.contains(lockKey)) {
      return ApiResult.failure('[$apiName] Thao tác đang được xử lý, vui lòng chờ...');
    }

    _activeKeys.add(lockKey);
    try {
      final raw = await runner().timeout(
        timeout,
        onTimeout: () => <String, dynamic>{
          'ok': false,
          'timeout': true,
          'error': '[$apiName] Quá thời gian phản hồi (${timeout.inSeconds}s).',
        },
      );

      if (AppSharedDataStore.instance.sessionEpoch != reqEpoch) {
        return ApiResult.failure('[$apiName] Phiên dữ liệu đã thay đổi, hủy phản hồi cũ.');
      }

      final map = InputSanitizer.safeMap(raw);
      if (map['sessionExpired'] == true || map['errorCode'] == 'SESSION_EXPIRED') {
        final msg = InputSanitizer.safeString(
          map['error'],
          fallback: '[$apiName] SESSION_EXPIRED: Phiên đăng nhập vnEdu đã hết hạn.',
        );
        return ApiResult.failure(msg);
      }

      final bool ok = map['ok'] == true && map['partialError'] != true;
      if (!ok) {
        final rawErr = InputSanitizer.safeString(
          map['error'] ?? map['msg'],
          fallback: 'Yêu cầu thất bại.',
        );
        final formatted = rawErr.contains('[$apiName]') ? rawErr : '[$apiName] $rawErr';
        return ApiResult.failure(formatted);
      }

      final result = ApiResult.success(map);
      if (clearDraftOnSuccess && namespace != null && namespace.isNotEmpty) {
        SharedSyncHubService.instance.clearToolStateIfOk(namespace, result);
      }
      return result;
    } catch (e) {
      return ApiResult.failure('[$apiName] Lỗi thực thi: $e');
    } finally {
      _activeKeys.remove(lockKey);
    }
  }
}
