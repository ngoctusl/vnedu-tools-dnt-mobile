import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'lesson_alarm_service.dart';

class BackgroundPermissionStatus {
  final bool notificationsGranted;
  final bool ignoringBatteryOptimizations;
  final bool canScheduleExactAlarms;
  final bool canUseFullScreenIntent;
  final bool canDrawOverlays;
  final bool storageGranted;
  final String manufacturer;

  const BackgroundPermissionStatus({
    this.notificationsGranted = true,
    this.ignoringBatteryOptimizations = true,
    this.canScheduleExactAlarms = true,
    this.canUseFullScreenIntent = true,
    this.canDrawOverlays = true,
    this.storageGranted = true,
    this.manufacturer = '',
  });

  int get totalCount => 5;

  int get grantedCount =>
      (notificationsGranted ? 1 : 0) +
      (ignoringBatteryOptimizations ? 1 : 0) +
      (canScheduleExactAlarms ? 1 : 0) +
      (canUseFullScreenIntent ? 1 : 0) +
      (storageGranted ? 1 : 0);

  int get missingCount => totalCount - grantedCount;

  bool get allGranted => missingCount == 0;
}

class BackgroundPermissionService {
  BackgroundPermissionService._();
  static final BackgroundPermissionService instance =
      BackgroundPermissionService._();

  static const MethodChannel _channel =
      MethodChannel('vnedu_tools_dnt/permissions');

  bool get isAndroid => Platform.isAndroid;

  Future<BackgroundPermissionStatus> checkStatus() async {
    if (!Platform.isAndroid) {
      return const BackgroundPermissionStatus();
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'checkPermissions',
      );
      if (res == null) return const BackgroundPermissionStatus();
      return BackgroundPermissionStatus(
        notificationsGranted: res['notificationsGranted'] == true,
        ignoringBatteryOptimizations:
            res['ignoringBatteryOptimizations'] == true,
        canScheduleExactAlarms: res['canScheduleExactAlarms'] == true,
        canUseFullScreenIntent: res['canUseFullScreenIntent'] != false,
        canDrawOverlays: res['canDrawOverlays'] != false,
        storageGranted: res['storageGranted'] != false,
        manufacturer: (res['manufacturer'] ?? '').toString(),
      );
    } catch (_) {
      return const BackgroundPermissionStatus();
    }
  }

  Future<void> requestIgnoreBatteryOptimizations() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('requestIgnoreBatteryOptimizations');
    } catch (_) {}
  }

  Future<void> requestExactAlarmPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('requestExactAlarmPermission');
    } catch (_) {}
  }

  Future<void> requestFullScreenIntentPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('requestFullScreenIntentPermission');
    } catch (_) {}
  }

  Future<void> requestOverlayPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('requestOverlayPermission');
    } catch (_) {}
  }

  Future<void> openAppDetailsSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('openAppDetailsSettings');
    } catch (_) {}
  }

  Future<void> ackAllActiveReminders() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('ackAllActiveReminders');
    } catch (_) {}
  }

  Future<void> requestStoragePermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('requestStoragePermission');
    } catch (_) {}
  }

  Future<void> openAppNotificationSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('openAppNotificationSettings');
    } catch (_) {}
  }

  Future<void> ensureBackgroundWorkerScheduled() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('ensureBackgroundWorkerScheduled');
    } catch (_) {}
  }

  Future<void> scheduleNativeLessonAlarm({
    required int id,
    required DateTime triggerAt,
    required String title,
    required String body,
    required String voiceText,
    required String alertMode,
    int volumePercent = 100,
    bool showNotification = true,
    bool autoDismiss = true,
    int repeatIntervalMinutes = 0,
    int repeatMaxCount = 0,
    bool requireAck = false,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('scheduleNativeLessonAlarm', {
        'id': id,
        'triggerAtMs': triggerAt.millisecondsSinceEpoch,
        'title': title,
        'body': body,
        'voiceText': voiceText,
        'alertMode': alertMode,
        'volumePercent': volumePercent.clamp(0, 500),
        'showNotification': showNotification,
        'autoDismiss': autoDismiss,
        'repeatIntervalMinutes': repeatIntervalMinutes.clamp(0, 60),
        'repeatMaxCount': repeatMaxCount.clamp(0, 30),
        'requireAck': requireAck,
      });
    } catch (_) {}
  }

  Future<void> cancelNativeLessonAlarms() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('cancelNativeLessonAlarms');
    } catch (_) {}
  }

  Future<void> cancelNativeAlarmRange({
    required int minId,
    required int maxId,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('cancelNativeAlarmRange', {
        'minId': minId,
        'maxId': maxId,
      });
    } catch (_) {}
  }

  Future<void> vibrateAlarm() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('vibrateAlarm');
    } catch (_) {}
  }

  Future<void> setMaxAlarmVolume({int percent = 100}) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('setMaxAlarmVolume', {
        'percent': percent.clamp(0, 500),
      });
    } catch (_) {}
  }

  Future<void> restoreAlarmVolume() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('restoreAlarmVolume');
    } catch (_) {}
  }

  Future<bool> speakBoostedVietnamese({
    required String text,
    required int percent,
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('speakBoostedVietnamese', {
        'text': text,
        'percent': percent.clamp(0, 500),
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<String> getDefaultAlarmSoundUri() async {
    if (!Platform.isAndroid) return 'content://settings/system/alarm_alert';
    try {
      final res = await _channel.invokeMethod<String>('getDefaultAlarmSoundUri');
      if (res != null && res.trim().isNotEmpty) return res.trim();
    } catch (_) {}
    return 'content://settings/system/alarm_alert';
  }

  Future<Map<String, dynamic>> renderPdfBase64Pages(
    String base64Pdf, {
    int maxPages = 15,
  }) async {
    if (!Platform.isAndroid || base64Pdf.trim().isEmpty) {
      return {'ok': false, 'error': 'Không hỗ trợ hiển thị PDF nội bộ.'};
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'renderPdfBase64Pages',
        {'base64': base64Pdf, 'maxPages': maxPages},
      );
      if (res != null) {
        return Map<String, dynamic>.from(res);
      }
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return {'ok': false, 'error': 'Không đọc được tệp PDF.'};
  }

  Future<Map<String, dynamic>?> pickGiaoAnFolder() async {
    if (!Platform.isAndroid) return null;
    try {
      final res =
          await _channel.invokeMapMethod<String, dynamic>('pickGiaoAnFolder');
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return null;
  }

  Future<Map<String, dynamic>> scanGiaoAnFolder(String treeUri) async {
    if (!Platform.isAndroid || treeUri.trim().isEmpty) {
      return {'ok': false, 'error': 'Chưa chọn thư mục giáo án.'};
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'scanGiaoAnFolder',
        {'treeUri': treeUri},
      );
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return {'ok': false, 'error': 'Không đọc được thư mục.'};
  }

  Future<Map<String, dynamic>> readDocumentUriBase64(String uri) async {
    if (!Platform.isAndroid || uri.trim().isEmpty) {
      return {'ok': false, 'error': 'Thiếu đường dẫn tệp.'};
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'readDocumentUriBase64',
        {'uri': uri},
      );
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return {'ok': false, 'error': 'Không đọc được nội dung tệp.'};
  }

  Future<Map<String, dynamic>?> pickGiaoAnFiles() async {
    if (!Platform.isAndroid) return null;
    try {
      final res =
          await _channel.invokeMapMethod<String, dynamic>('pickGiaoAnFiles');
      if (res != null) {
        return Map<String, dynamic>.from(res);
      }
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return null;
  }

  Future<Map<String, dynamic>?> pickBackupJsonFile() async {
    if (!Platform.isAndroid) return null;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('pickJsonFile');
      if (res != null) {
        return Map<String, dynamic>.from(res);
      }
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return null;
  }

  Future<bool> copyRichClipboard({
    required String text,
    String html = '',
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('copyRichClipboard', {
        'text': text,
        'html': html,
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticateDevice({
    String title = 'Xác minh mở khóa điện thoại',
    String reason = 'Xác minh danh tính để xem lại mật khẩu vnEdu',
  }) async {
    if (!Platform.isAndroid) return true;
    try {
      final res = await _channel.invokeMethod<bool>('authenticateDevice', {
        'title': title,
        'reason': reason,
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<List<double>?> extractFaceEmbedding(Uint8List imageBytes) async {
    if (!Platform.isAndroid || imageBytes.length < 100) return null;
    try {
      final res = await _channel.invokeListMethod<dynamic>(
        'extractFaceEmbedding',
        {'imageBytes': imageBytes},
      );
      if (res == null || res.length < 32) return null;
      return res
          .map((e) => (e is num) ? e.toDouble() : double.tryParse('$e') ?? 0.0)
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, List<double>>?> extractFaceEmbeddingsMulti(
    Uint8List imageBytes,
    List<Map<String, String>> models,
  ) async {
    if (!Platform.isAndroid || imageBytes.length < 100) return null;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'extractFaceEmbeddingsMulti',
        {
          'imageBytes': imageBytes,
          'models': models,
        },
      );
      if (res == null || res.isEmpty) return null;
      final out = <String, List<double>>{};
      for (final e in res.entries) {
        if (e.value is List && (e.value as List).length >= 32) {
          out[e.key] = (e.value as List)
              .map((v) =>
                  (v is num) ? v.toDouble() : double.tryParse('$v') ?? 0.0)
              .toList();
        }
      }
      return out.isEmpty ? null : out;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> openLiveFaceScanner({
    required String studentsFilePath,
    String classFilter = '',
    String startMode = 'camera',
    String modelsJson = '',
    bool ensembleMode = true,
  }) async {
    if (!Platform.isAndroid) return null;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'openLiveFaceScanner',
        {
          'studentsFilePath': studentsFilePath,
          'classFilter': classFilter,
          'startMode': startMode,
          'modelsJson': modelsJson,
          'ensembleMode': ensembleMode,
        },
      );
      if (res == null || (res['hoTen'] ?? '').toString().trim().isEmpty) {
        return null;
      }
      return res;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> openPersonCounter({
    required String className,
    required int rosterCount,
    String startMode = 'camera',
  }) async {
    if (!Platform.isAndroid) return null;
    try {
      final res = await _channel.invokeMethod<dynamic>('openPersonCounter', {
        'className': className,
        'rosterCount': rosterCount,
        'startMode': startMode,
      });
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> openIdPhotoStudio({
    required String studentName,
    String className = '',
    String startMode = 'camera',
  }) async {
    if (!Platform.isAndroid) return null;
    try {
      final res = await _channel.invokeMethod<dynamic>('openIdPhotoStudio', {
        'studentName': studentName,
        'className': className,
        'startMode': startMode,
      });
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<String> getNetworkType() async {
    if (!Platform.isAndroid) return 'wifi';
    try {
      final res = await _channel.invokeMethod<String>('getNetworkType');
      final t = (res ?? '').trim().toLowerCase();
      if (t == 'wifi' || t == 'mobile' || t == 'none') return t;
      return 'wifi';
    } catch (_) {
      return 'wifi';
    }
  }

  Future<void> openAppBatterySettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('openAppBatterySettings');
    } catch (_) {}
  }

  Future<bool> openSmartCaApp() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('openSmartCaApp');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> bringAppToForeground() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('bringAppToForeground');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  /// Cấp nhanh toàn bộ quyền cần thiết ngay từ đầu:
  /// Thông báo -> Tệp/Bộ nhớ (Android <= 12) -> Không tiết kiệm pin -> Báo thức đúng giờ -> Báo thức khóa màn hình (Android 14+).
  Future<BackgroundPermissionStatus> requestAllPermissions() async {
    await LessonAlarmService.instance.requestPermissions();
    if (!Platform.isAndroid) {
      return const BackgroundPermissionStatus();
    }
    var status = await checkStatus();
    if (!status.storageGranted) {
      await requestStoragePermission();
      await Future.delayed(const Duration(milliseconds: 350));
      status = await checkStatus();
    }
    if (!status.ignoringBatteryOptimizations) {
      await requestIgnoreBatteryOptimizations();
      await Future.delayed(const Duration(milliseconds: 350));
      status = await checkStatus();
    }
    if (!status.canScheduleExactAlarms) {
      await requestExactAlarmPermission();
      await Future.delayed(const Duration(milliseconds: 350));
      status = await checkStatus();
    }
    if (!status.canUseFullScreenIntent) {
      await requestFullScreenIntentPermission();
      await Future.delayed(const Duration(milliseconds: 350));
      status = await checkStatus();
    }
    if (!status.notificationsGranted) {
      await openAppNotificationSettings();
    }
    return checkStatus();
  }
}
