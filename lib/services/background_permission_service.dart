import 'dart:io';
import 'package:flutter/services.dart';
import 'lesson_alarm_service.dart';

class BackgroundPermissionStatus {
  final bool notificationsGranted;
  final bool ignoringBatteryOptimizations;
  final bool canScheduleExactAlarms;
  final bool canUseFullScreenIntent;
  final bool storageGranted;
  final String manufacturer;

  const BackgroundPermissionStatus({
    this.notificationsGranted = true,
    this.ignoringBatteryOptimizations = true,
    this.canScheduleExactAlarms = true,
    this.canUseFullScreenIntent = true,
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

  Future<void> openAppBatterySettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('openAppBatterySettings');
    } catch (_) {}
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
