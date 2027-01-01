import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/account_model.dart';

/// Quản lý tài khoản vnEdu theo chế độ 1 TÀI KHOẢN DUY NHẤT trên mỗi máy (áp dụng mọi phân quyền, kể cả ADMIN).
/// Đồng thời lưu dấu vết `boundUserId` của tài khoản đã đồng bộ để phát hiện ngay khi người dùng đăng nhập tài khoản khác
/// và hỏi rõ giữa giữ tài khoản cũ hoặc xóa toàn bộ dữ liệu cũ để tránh sai lệch dữ liệu.
class AccountVaultService {
  static const _accountsKey = 'dnt_vnedu_accounts_v1';
  static const _settingsKey = 'dnt_vnedu_auth_settings_v1';
  static const _boundUserIdKey = 'dnt_bound_vnedu_user_id_v1';
  static const _boundUserNameKey = 'dnt_bound_vnedu_user_name_v1';
  static const _boundUsernameKey = 'dnt_bound_vnedu_username_v1';

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  /// Chỉ giữ duy nhất 1 tài khoản (ưu tiên tài khoản mặc định nếu nâng cấp từ bản cũ có nhiều tài khoản).
  List<VnEduAccount> _normalizeSingle(List<VnEduAccount> raw) {
    if (raw.isEmpty) return [];
    final picked = raw.firstWhere((a) => a.isDefault, orElse: () => raw.first);
    return [picked.copyWith(isDefault: true)];
  }

  Future<List<VnEduAccount>> loadAccounts() async {
    try {
      final raw = await _secureStorage.read(key: _accountsKey);
      if (raw != null && raw.isNotEmpty) {
        return _normalizeSingle(VnEduAccount.decodeList(raw));
      }
    } catch (_) {
      try {
        await _secureStorage.deleteAll();
      } catch (_) {}
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final fallback = prefs.getString('${_accountsKey}_fallback');
      if (fallback != null && fallback.isNotEmpty) {
        return _normalizeSingle(VnEduAccount.decodeList(fallback));
      }
    } catch (_) {}
    return [];
  }

  Future<void> saveAccounts(List<VnEduAccount> accounts) async {
    final single = _normalizeSingle(accounts);
    final encoded = VnEduAccount.encodeList(single);
    try {
      await _secureStorage.write(key: _accountsKey, value: encoded);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('${_accountsKey}_fallback');
    } catch (_) {
      try {
        await _secureStorage.deleteAll();
        await _secureStorage.write(key: _accountsKey, value: encoded);
      } catch (_) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('${_accountsKey}_fallback', encoded);
      }
    }
  }

  Future<VnEduAccount?> getActiveAccount() async {
    final list = await loadAccounts();
    if (list.isEmpty) return null;
    return list.first;
  }

  /// Luôn ghi đè thành đúng 1 tài khoản duy nhất trên máy.
  Future<List<VnEduAccount>> upsertAccount(VnEduAccount account) async {
    final single = [account.copyWith(isDefault: true)];
    await saveAccounts(single);
    return single;
  }

  Future<List<VnEduAccount>> setDefaultAccount(String id) async {
    final list = await loadAccounts();
    final single = _normalizeSingle(list);
    await saveAccounts(single);
    return single;
  }

  Future<List<VnEduAccount>> deleteAccount(String id) async {
    await saveAccounts(const []);
    return const [];
  }

  // ---------------- Bound vnEdu Account Identity (Chống lẫn dữ liệu 2 tài khoản) ----------------

  Future<Map<String, String>> loadBoundIdentity() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'userId': (prefs.getString(_boundUserIdKey) ?? '').trim(),
      'userName': (prefs.getString(_boundUserNameKey) ?? '').trim(),
      'username': (prefs.getString(_boundUsernameKey) ?? '').trim(),
    };
  }

  Future<void> saveBoundIdentity({
    required String userId,
    String userName = '',
    String username = '',
  }) async {
    final cleanId = userId.trim();
    if (cleanId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_boundUserIdKey, cleanId);
    if (userName.trim().isNotEmpty) {
      await prefs.setString(_boundUserNameKey, userName.trim());
    }
    if (username.trim().isNotEmpty) {
      await prefs.setString(_boundUsernameKey, username.trim());
    }
  }

  Future<void> clearBoundIdentity() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_boundUserIdKey);
    await prefs.remove(_boundUserNameKey);
    await prefs.remove(_boundUsernameKey);
  }

  /// Xóa toàn bộ dữ liệu người dùng & bộ nhớ đệm cũ khi chuyển sang tài khoản vnEdu mới
  /// (giữ lại cài đặt giao diện/cỡ chữ/tự cập nhật của ứng dụng).
  Future<void> wipeAllUserDataForAccountSwitch() async {
    final prefs = await SharedPreferences.getInstance();
    final allKeys = prefs.getKeys().toList();
    const keepExact = <String>{
      _accountsKey,
      '${_accountsKey}_fallback',
      _settingsKey,
      'dnt_theme_mode',
      'dnt_font_scale',
      'dnt_vip_theme',
      'dnt_auto_update_enabled',
    };
    const keepPrefixes = <String>[
      'dnt_theme_',
      'dnt_font_',
      'dnt_update_',
      'dnt_vip_',
    ];

    for (final k in allKeys) {
      if (keepExact.contains(k)) continue;
      if (keepPrefixes.any((p) => k.startsWith(p))) continue;
      await prefs.remove(k);
    }
  }

  Future<AppAuthSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_settingsKey);
    if (raw == null || raw.isEmpty) return const AppAuthSettings();
    try {
      return AppAuthSettings.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return const AppAuthSettings();
    }
  }

  Future<void> saveSettings(AppAuthSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
  }
}
