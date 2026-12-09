import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/account_model.dart';

class AccountVaultService {
  static const _accountsKey = 'dnt_vnedu_accounts_v1';
  static const _settingsKey = 'dnt_vnedu_auth_settings_v1';

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  Future<List<VnEduAccount>> loadAccounts() async {
    try {
      final raw = await _secureStorage.read(key: _accountsKey);
      if (raw != null && raw.isNotEmpty) {
        return VnEduAccount.decodeList(raw);
      }
    } catch (_) {
      // Recover if Android Keystore was invalidated after OS/ROM update
      try {
        await _secureStorage.deleteAll();
      } catch (_) {}
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final fallback = prefs.getString('${_accountsKey}_fallback');
      if (fallback != null && fallback.isNotEmpty) {
        return VnEduAccount.decodeList(fallback);
      }
    } catch (_) {}
    return [];
  }

  Future<void> saveAccounts(List<VnEduAccount> accounts) async {
    final encoded = VnEduAccount.encodeList(accounts);
    try {
      await _secureStorage.write(key: _accountsKey, value: encoded);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('${_accountsKey}_fallback');
    } catch (_) {
      try {
        await _secureStorage.deleteAll();
        await _secureStorage.write(key: _accountsKey, value: encoded);
      } catch (_) {
        // Safe fallback on devices with broken Keystore so user is never blocked
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('${_accountsKey}_fallback', encoded);
      }
    }
  }

  Future<VnEduAccount?> getActiveAccount() async {
    final list = await loadAccounts();
    if (list.isEmpty) return null;
    for (final acc in list) {
      if (acc.isDefault) return acc;
    }
    return list.first;
  }

  Future<List<VnEduAccount>> upsertAccount(VnEduAccount account) async {
    final list = await loadAccounts();
    final idx = list.indexWhere((a) => a.id == account.id);
    List<VnEduAccount> updated = List.of(list);

    final shouldBeDefault = account.isDefault || updated.isEmpty;
    if (shouldBeDefault) {
      updated = updated.map((a) => a.copyWith(isDefault: false)).toList();
    }

    final finalAcc = account.copyWith(isDefault: shouldBeDefault);
    if (idx >= 0) {
      updated[idx] = finalAcc;
    } else {
      updated.add(finalAcc);
    }

    await saveAccounts(updated);
    return updated;
  }

  Future<List<VnEduAccount>> setDefaultAccount(String id) async {
    final list = await loadAccounts();
    final updated = list.map((a) => a.copyWith(isDefault: a.id == id)).toList();
    await saveAccounts(updated);
    return updated;
  }

  Future<List<VnEduAccount>> deleteAccount(String id) async {
    final list = await loadAccounts();
    final updated = list.where((a) => a.id != id).toList();
    if (updated.isNotEmpty && !updated.any((a) => a.isDefault)) {
      updated[0] = updated[0].copyWith(isDefault: true);
    }
    await saveAccounts(updated);
    return updated;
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
