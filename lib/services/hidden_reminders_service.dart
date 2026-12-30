import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lưu danh sách các nhắc nhở người dùng chủ động ẩn (ấn giữ trong tab Thông báo).
/// Các mục đã ẩn sẽ chuyển sang tab "Đã ẩn" khi chưa hoàn thành và không nhảy thông báo điện thoại.
class HiddenRemindersService {
  HiddenRemindersService._();
  static final HiddenRemindersService instance = HiddenRemindersService._();

  static const String _prefsKey = 'dnt_hidden_reminders_v1';

  static const String kLawUpdate = 'law_update';
  static const String kNoAccount = 'no_account';
  static const String kKySoSdb = 'kyso_sdb';
  static const String kGiaoAnUnsigned = 'giaoan_unsigned';
  static const String kGiaoAnPendingReview = 'giaoan_pending_review';
  static const String kGiaoAnRejected = 'giaoan_rejected';
  static const String kGiaoAnMissing = 'giaoan_missing';
  static const String kSoKetGvcn = 'soket_gvcn';
  static const String kNextWeekLbg = 'next_week_lbg';
  static const String kLbgTransfer = 'lbg_transfer';
  static const String kPpctIssues = 'ppct_issues';
  static const String kSystemErrors = 'system_errors';

  static String unsignedSdbKey(
    int tuan,
    String ngay,
    String tiet,
    String lop,
  ) {
    return 'sdb|$tuan|${ngay.trim()}|${tiet.trim()}|${lop.trim()}';
  }

  final ValueNotifier<Set<String>> hiddenKeysNotifier =
      ValueNotifier<Set<String>>(<String>{});

  bool _loaded = false;

  Set<String> get hiddenKeys => hiddenKeysNotifier.value;

  Future<Set<String>> load() async {
    if (_loaded) return hiddenKeysNotifier.value;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_prefsKey) ?? const <String>[];
      final set = list.where((e) => e.trim().isNotEmpty).toSet();
      _loaded = true;
      hiddenKeysNotifier.value = set;
      return set;
    } catch (_) {
      _loaded = true;
      return hiddenKeysNotifier.value;
    }
  }

  bool isHidden(String key) => hiddenKeysNotifier.value.contains(key);

  Future<bool> isHiddenAsync(String key) async {
    if (!_loaded) await load();
    return hiddenKeysNotifier.value.contains(key);
  }

  Future<void> hide(String key) async {
    if (!_loaded) await load();
    if (hiddenKeysNotifier.value.contains(key)) return;
    final next = <String>{...hiddenKeysNotifier.value, key};
    hiddenKeysNotifier.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_prefsKey, next.toList());
    } catch (_) {}
  }

  Future<void> unhide(String key) async {
    if (!_loaded) await load();
    if (!hiddenKeysNotifier.value.contains(key)) return;
    final next = <String>{...hiddenKeysNotifier.value}..remove(key);
    hiddenKeysNotifier.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_prefsKey, next.toList());
    } catch (_) {}
  }
}
