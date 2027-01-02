import 'dart:async';
import 'dart:convert';
import 'app_shared_data_store.dart';
import '../utils/input_sanitizer.dart';

class _HubCacheEntry {
  final Map<String, dynamic> data;
  final DateTime savedAt;
  final Duration ttl;
  final String action;

  _HubCacheEntry({
    required this.data,
    required this.savedAt,
    required this.ttl,
    required this.action,
  });

  bool get isFresh => DateTime.now().difference(savedAt) < ttl;
}

/// Trung tâm đồng bộ & bộ nhớ đệm dùng chung cho mọi tiện ích vnEdu:
/// - Gộp các lệnh tải trùng đang chạy (In-flight Request Deduplication).
/// - Cache phân tầng theo độ biến động (Tuần học/Lớp/PPCT: 20–30 phút; LBG/SĐB/HS: 2–5 phút; Tiết trống: 90 giây).
/// - Tự động hủy cache đúng miền dữ liệu (Delta Invalidation) ngay khi có thao tác ghi/ký/xóa.
class SharedSyncHubService {
  SharedSyncHubService._() {
    _lastSessionEpoch = AppSharedDataStore.instance.sessionEpoch;
    AppSharedDataStore.instance.onSessionEpochBumped = () {
      _lastSessionEpoch = AppSharedDataStore.instance.sessionEpoch;
      clearAllToolStates();
      clearAll();
    };
    AppSharedDataStore.instance.addListener(_onStoreChanged);
  }
  static final SharedSyncHubService instance = SharedSyncHubService._();

  int _lastSessionEpoch = 0;
  void _onStoreChanged() {
    final ep = AppSharedDataStore.instance.sessionEpoch;
    if (ep != _lastSessionEpoch) {
      _lastSessionEpoch = ep;
      clearAll();
    }
  }

  final Map<String, _HubCacheEntry> _cache = {};
  final Map<String, Future<Map<String, dynamic>>> _inFlight = {};
  final Map<String, Future<dynamic>> _rawInFlight = {};
  final Map<String, DateTime> _rawFreshUntil = {};
  final Map<String, Map<String, dynamic>> _toolNamespaces = {};

  /// Lưu trạng thái tạm cô lập theo namespace riêng của từng tiện ích.
  void setToolState(String namespace, String key, dynamic value) {
    final ns = _toolNamespaces.putIfAbsent(namespace, () => <String, dynamic>{});
    ns[key] = value;
  }

  T? getToolState<T>(String namespace, String key) {
    final val = _toolNamespaces[namespace]?[key];
    return val is T ? val : null;
  }

  /// Reset sạch trạng thái tạm của 1 tiện ích khi chuyển tab/ngữ cảnh.
  void clearToolState(String namespace) {
    _toolNamespaces.remove(namespace);
  }

  /// Xóa sạch toàn bộ state tạm của mọi namespace khi bumpSessionEpoch().
  void clearAllToolStates() {
    _toolNamespaces.clear();
  }

  /// Chỉ xóa state tạm (nháp form) khi thao tác ghi thành công (ApiResult.ok == true);
  /// khi mạng lỗi phải giữ nguyên nháp cho người dùng thử lại.
  void clearToolStateIfOk(String namespace, ApiResult<dynamic> result) {
    if (result.ok) {
      clearToolState(namespace);
    }
  }

  /// Phiên bản dùng với Map phản hồi từ bridge/API: chỉ xóa nháp khi ok == true.
  void clearToolStateIfMapOk(String namespace, Map<String, dynamic> res) {
    if (res['ok'] == true && res['partialError'] != true) {
      clearToolState(namespace);
    }
  }

  /// Kiểm tra một action đọc/ghi đang chạy trong đúng sessionEpoch hiện tại (chống chặn nhầm phiên mới).
  bool isActionInFlight(String action, Map<String, dynamic> payload) {
    final key = _buildKey(action, payload);
    return _inFlight.containsKey(key) || _rawInFlight.containsKey(key);
  }

  /// Quy định TTL theo từng action đọc dữ liệu dùng chung.
  /// Action không nằm trong bảng này sẽ luôn gọi trực tiếp lên vnEdu.
  static const Map<String, Duration> _readActionTtl = {
    // Nhóm 1: Cấu trúc trường, tuần học, lớp, PPCT, khởi tạo phiên (ít thay đổi)
    'MOBILE_LBG_GET_WEEKS': Duration(minutes: 30),
    'MOBILE_HS_GET_CLASSES': Duration(minutes: 20),
    'MOBILE_DIEM_DANH_GET_LOPS': Duration(minutes: 20),
    'MOBILE_DIEM_DANH_INIT': Duration(minutes: 20),
    'MOBILE_GADT_INIT': Duration(minutes: 20),
    'MOBILE_SDTH_GET_SMARTCA_INFO': Duration(minutes: 20),
    'MOBILE_LBG_LOOKUP_PPCT': Duration(minutes: 30),
    'MOBILE_LBG_LOOKUP_PPCT_BATCH': Duration(minutes: 30),
    'MOBILE_GADT_GET_PPCT': Duration(minutes: 30),

    // Nhóm 2: Dữ liệu vận hành bán động (LBG, SĐB, HS, Giáo án, phiên đăng nhập)
    'REFRESH_LOGIN_INFO': Duration(minutes: 3),
    'SYNC_UPGA_FROM_LBG': Duration(minutes: 3),
    'FETCH_SDB_SIGNED': Duration(minutes: 2),
    'REFRESH_UNSIGNED_ALERTS': Duration(minutes: 2),
    'MOBILE_HS_LIST': Duration(minutes: 5),
    'REFRESH_STUDENTS': Duration(minutes: 5),
    'MOBILE_GADT_QUICK_SUMMARY': Duration(minutes: 3),

    // Nhóm 3: Quét nặng ngắn hạn
    'MOBILE_FREE_PERIODS_SCAN': Duration(seconds: 90),
  };

  /// Ánh xạ thao tác ghi/sửa/xóa -> các action đọc cần tự động làm mới (Delta Invalidation).
  static const Map<String, List<String>> _mutationInvalidations = {
    // SĐB
    'MOBILE_SIGN_SINGLE_SDB': [
      'FETCH_SDB_SIGNED',
      'REFRESH_UNSIGNED_ALERTS',
      'MOBILE_SDTH_LIST',
    ],
    'MOBILE_DELETE_SINGLE_SDB': [
      'FETCH_SDB_SIGNED',
      'REFRESH_UNSIGNED_ALERTS',
      'MOBILE_SDTH_LIST',
    ],
    'TRIGGER_SILENT_AUTO_SIGN': [
      'FETCH_SDB_SIGNED',
      'REFRESH_UNSIGNED_ALERTS',
    ],

    // LBG & Tuần học & Tiết trống
    'MOBILE_LBG_SAVE_WEEK': [
      'MOBILE_LBG_GET_WEEKS',
      'SYNC_UPGA_FROM_LBG',
      'MOBILE_FREE_PERIODS_SCAN',
      'REFRESH_UNSIGNED_ALERTS',
    ],
    'MOBILE_LBG_GEN_WEEK': [
      'MOBILE_LBG_GET_WEEKS',
      'SYNC_UPGA_FROM_LBG',
      'MOBILE_FREE_PERIODS_SCAN',
    ],
    'MOBILE_LBG_DELETE_WEEK': [
      'MOBILE_LBG_GET_WEEKS',
      'SYNC_UPGA_FROM_LBG',
      'MOBILE_FREE_PERIODS_SCAN',
    ],
    'MOBILE_LBG_RESTORE_LOG': [
      'MOBILE_LBG_GET_WEEKS',
      'SYNC_UPGA_FROM_LBG',
      'MOBILE_FREE_PERIODS_SCAN',
    ],

    // Học sinh & Lớp & Ảnh
    'MOBILE_HS_SAVE_STUDENT': [
      'MOBILE_HS_LIST',
      'MOBILE_HS_GET_CLASSES',
      'REFRESH_STUDENTS',
    ],
    'MOBILE_HS_UPLOAD_PHOTO': ['MOBILE_HS_LIST', 'REFRESH_STUDENTS'],
    'MOBILE_HS_DELETE_PHOTO': ['MOBILE_HS_LIST', 'REFRESH_STUDENTS'],
    'MOBILE_HS_QUICK_UPDATE_PHOTO': ['MOBILE_HS_LIST', 'REFRESH_STUDENTS'],

    // Điểm danh
    'MOBILE_DIEM_DANH_SAVE': ['MOBILE_DIEM_DANH_LOAD'],

    // Giáo án điện tử
    'MOBILE_GADT_SAVE_META': ['MOBILE_GADT_LIST', 'MOBILE_GADT_QUICK_SUMMARY'],
    'MOBILE_GADT_UPLOAD_FILE': [
      'MOBILE_GADT_LIST',
      'MOBILE_GADT_QUICK_SUMMARY',
    ],
    'MOBILE_GADT_SUBMIT': ['MOBILE_GADT_LIST', 'MOBILE_GADT_QUICK_SUMMARY'],
    'MOBILE_GADT_CANCEL_SUBMIT': [
      'MOBILE_GADT_LIST',
      'MOBILE_GADT_QUICK_SUMMARY',
    ],
    'MOBILE_GADT_DELETE': ['MOBILE_GADT_LIST', 'MOBILE_GADT_QUICK_SUMMARY'],
    'MOBILE_GADT_REVIEW': ['MOBILE_GADT_LIST', 'MOBILE_GADT_QUICK_SUMMARY'],
    'MOBILE_GADT_SIGN_SMARTCA': [
      'MOBILE_GADT_LIST',
      'MOBILE_GADT_QUICK_SUMMARY',
    ],

    // Ký số SmartCA SĐB
    'MOBILE_SDTH_SIGN_HASH': ['MOBILE_SDTH_LIST', 'REFRESH_UNSIGNED_ALERTS'],
    'MOBILE_SDTH_UPDATE_STATUS': [
      'MOBILE_SDTH_LIST',
      'REFRESH_UNSIGNED_ALERTS',
    ],

    // Sổ điểm giáo viên
    'MOBILE_SODIEM_GV_UPLOAD': ['MOBILE_SODIEM_GV_FETCH'],
  };

  static String _contextPrefix() {
    final st = AppSharedDataStore.instance;
    return '${st.sessionEpoch}|${st.namHoc}|${st.hocKy}|${st.capHoc}';
  }

  static String _buildKey(String action, Map<String, dynamic> payload) {
    final st = AppSharedDataStore.instance;
    final isFullYearLbg = action == 'SYNC_UPGA_FROM_LBG' ||
        (payload['hocKy']?.toString().toUpperCase() == 'ALL');
    final ctx = isFullYearLbg
        ? '${st.sessionEpoch}|${st.namHoc}|ALL|${st.capHoc}'
        : _contextPrefix();
    final suffix = isFullYearLbg ? '::ALL' : '';
    if (payload.isEmpty) return '$action@@$ctx$suffix';
    final clean = Map<String, dynamic>.from(payload)
      ..remove('forceRefresh')
      ..remove('forceFullRescan');
    if (clean.isEmpty) return '$action@@$ctx$suffix';
    try {
      final sortedKeys = clean.keys.toList()..sort();
      final ordered = <String, dynamic>{
        for (final k in sortedKeys) k: clean[k],
      };
      return '$action@@$ctx::${jsonEncode(ordered)}$suffix';
    } catch (_) {
      return '$action@@$ctx::${clean.toString()}$suffix';
    }
  }

  static Map<String, dynamic> _cloneMap(Map<String, dynamic> src) {
    try {
      final decoded = jsonDecode(jsonEncode(src));
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return Map<String, dynamic>.from(src);
  }

  bool _shouldCacheResponse(String action, Map<String, dynamic> res) {
    if (res['sessionExpired'] == true ||
        res['errorCode'] == 'SESSION_EXPIRED' ||
        res['partialError'] == true ||
        res['noCache'] == true) {
      return false;
    }
    if (res['ok'] != true && res['success'] != true) return false;
    switch (action) {
      case 'MOBILE_DIEM_DANH_INIT':
      case 'MOBILE_DIEM_DANH_GET_LOPS':
        return res['lops'] is List && (res['lops'] as List).isNotEmpty;
      case 'MOBILE_HS_GET_CLASSES':
        return res['classes'] is List && (res['classes'] as List).isNotEmpty;
      case 'MOBILE_LBG_GET_WEEKS':
        return res['weeks'] is List && (res['weeks'] as List).isNotEmpty;
      default:
        return true;
    }
  }

  /// Thực thi lệnh đọc có cache TTL + gộp yêu cầu trùng đang chạy (In-flight Deduplication).
  Future<Map<String, dynamic>> runOrDedupe({
    required String action,
    required Map<String, dynamic> payload,
    required Future<Map<String, dynamic>> Function() fetcher,
    bool forceRefresh = false,
  }) async {
    final ttl = _readActionTtl[action];
    if (ttl == null) {
      return await fetcher();
    }

    final bypass = forceRefresh ||
        payload['forceRefresh'] == true ||
        payload['forceFullRescan'] == true;
    final key = _buildKey(action, payload);

    if (!bypass) {
      final cached = _cache[key];
      if (cached != null && cached.isFresh) {
        return _cloneMap(cached.data);
      }
      final inflight = _inFlight[key];
      if (inflight != null) {
        final res = await inflight;
        return _cloneMap(res);
      }
    }

    final future = fetcher().timeout(
      const Duration(seconds: 30),
      onTimeout: () => <String, dynamic>{
        'ok': false,
        'timeout': true,
        'error': '[$action] Quá thời gian phản hồi (30s).',
      },
    );
    _inFlight[key] = future;
    try {
      final res = await future;
      if (_shouldCacheResponse(action, res)) {
        _cache[key] = _HubCacheEntry(
          data: _cloneMap(res),
          savedAt: DateTime.now(),
          ttl: ttl,
          action: action,
        );
      }
      return res;
    } finally {
      if (identical(_inFlight[key], future)) {
        _inFlight.remove(key);
      }
    }
  }

  /// Dành cho các lệnh đồng bộ nền dạng fire-and-update-storage trong HomeShellScreen
  /// (vd: REFRESH_LOGIN_INFO, SYNC_UPGA_FROM_LBG, FETCH_SDB_SIGNED, REFRESH_UNSIGNED_ALERTS).
  Future<dynamic> runRawOrDedupe({
    required String action,
    required Map<String, dynamic> message,
    required Future<dynamic> Function() fetcher,
    bool forceRefresh = false,
  }) async {
    final ttl = _readActionTtl[action];
    final opts = message['options'];
    final forceFull = forceRefresh ||
        (opts is Map && opts['forceFullRescan'] == true) ||
        message['forceRefresh'] == true;

    final key = _buildKey(action, message);
    if (ttl != null && !forceFull) {
      final until = _rawFreshUntil[key];
      if (until != null && DateTime.now().isBefore(until)) {
        return {'ok': true, 'cached': true};
      }
      final inflight = _rawInFlight[key];
      if (inflight != null) {
        return await inflight;
      }
    }

    final future = fetcher().timeout(
      const Duration(seconds: 30),
      onTimeout: () => <String, dynamic>{
        'ok': false,
        'timeout': true,
        'error': '[$action] Quá thời gian phản hồi (30s).',
      },
    );
    _rawInFlight[key] = future;
    try {
      final res = await future;
      if (ttl != null && res != null) {
        _rawFreshUntil[key] = DateTime.now().add(ttl);
      }
      return res;
    } finally {
      if (identical(_rawInFlight[key], future)) {
        _rawInFlight.remove(key);
      }
    }
  }

  /// Tự động hủy cache đúng các action liên quan sau thao tác ghi/ký/xóa.
  void notifyMutation(String action) {
    final targets = _mutationInvalidations[action];
    if (targets == null || targets.isEmpty) return;
    invalidateActions(targets);
  }

  void invalidateActions(Iterable<String> actions) {
    final set = actions.toSet();
    _cache.removeWhere((_, entry) => set.contains(entry.action));
    _rawFreshUntil.removeWhere(
      (k, _) => set.any((a) => k == a || k.startsWith('$a::') || k.startsWith('$a@@')),
    );
  }

  /// Xóa toàn bộ cache RAM khi đổi tài khoản vnEdu hoặc đăng xuất.
  void clearAll() {
    _cache.clear();
    _inFlight.clear();
    _rawInFlight.clear();
    _rawFreshUntil.clear();
    _toolNamespaces.clear();
  }
}
