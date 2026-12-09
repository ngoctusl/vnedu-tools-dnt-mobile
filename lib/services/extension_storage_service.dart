import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists chrome.storage.local data natively and tracks diffs for onChanged broadcasts.
class ExtensionStorageService {
  static const String _prefix = 'dnt_ext_store__';

  Future<Map<String, dynamic>> getItems(dynamic keys) async {
    final prefs = await SharedPreferences.getInstance();
    final result = <String, dynamic>{};

    if (keys == null) {
      for (final fullKey in prefs.getKeys()) {
        if (!fullKey.startsWith(_prefix)) continue;
        final k = fullKey.substring(_prefix.length);
        final raw = prefs.getString(fullKey);
        if (raw != null) {
          result[k] = _decodeValue(raw);
        }
      }
      return result;
    }

    if (keys is String) {
      final raw = prefs.getString('$_prefix$keys');
      if (raw != null) result[keys] = _decodeValue(raw);
      return result;
    }

    if (keys is List) {
      for (final item in keys) {
        final k = item.toString();
        final raw = prefs.getString('$_prefix$k');
        if (raw != null) result[k] = _decodeValue(raw);
      }
      return result;
    }

    if (keys is Map) {
      for (final entry in keys.entries) {
        final k = entry.key.toString();
        final raw = prefs.getString('$_prefix$k');
        result[k] = raw != null ? _decodeValue(raw) : entry.value;
      }
      return result;
    }

    return result;
  }

  Future<Map<String, Map<String, dynamic>>> setItems(
    Map<String, dynamic> items,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final changes = <String, Map<String, dynamic>>{};

    for (final entry in items.entries) {
      final k = entry.key;
      final fullKey = '$_prefix$k';
      final oldRaw = prefs.getString(fullKey);
      final oldVal = oldRaw != null ? _decodeValue(oldRaw) : null;
      final newVal = entry.value;

      await prefs.setString(fullKey, jsonEncode(newVal));
      changes[k] = {
        'oldValue': oldVal,
        'newValue': newVal,
      };
    }

    return changes;
  }

  Future<Map<String, Map<String, dynamic>>> removeItems(
    List<String> keys,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final changes = <String, Map<String, dynamic>>{};

    for (final k in keys) {
      final fullKey = '$_prefix$k';
      if (prefs.containsKey(fullKey)) {
        final oldRaw = prefs.getString(fullKey);
        final oldVal = oldRaw != null ? _decodeValue(oldRaw) : null;
        await prefs.remove(fullKey);
        changes[k] = {
          'oldValue': oldVal,
          'newValue': null,
        };
      }
    }

    return changes;
  }

  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    final keysToRemove =
        prefs.getKeys().where((k) => k.startsWith(_prefix)).toList();
    for (final k in keysToRemove) {
      await prefs.remove(k);
    }
  }

  dynamic _decodeValue(String raw) {
    try {
      return jsonDecode(raw);
    } catch (_) {
      return raw;
    }
  }
}
