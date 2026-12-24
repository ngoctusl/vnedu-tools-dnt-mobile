import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'lesson_alarm_service.dart';

class BackgroundPermissionStatus {
  final bool notificationsGranted;
  final bool lockScreenNotifAllowed;
  final bool ignoringBatteryOptimizations;
  final bool canScheduleExactAlarms;
  final bool canUseFullScreenIntent;
  final bool canDrawOverlays;
  final bool storageGranted;
  final String manufacturer;

  const BackgroundPermissionStatus({
    this.notificationsGranted = true,
    this.lockScreenNotifAllowed = true,
    this.ignoringBatteryOptimizations = true,
    this.canScheduleExactAlarms = true,
    this.canUseFullScreenIntent = true,
    this.canDrawOverlays = true,
    this.storageGranted = true,
    this.manufacturer = '',
  });

  int get totalCount => 6;

  int get grantedCount =>
      (notificationsGranted ? 1 : 0) +
      (lockScreenNotifAllowed ? 1 : 0) +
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

  void Function(String tab)? _onOpenTab;
  bool _handlerRegistered = false;
  final StreamController<Map<String, dynamic>> _speechEventController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get speechEvents => _speechEventController.stream;

  void _ensureChannelHandler() {
    if (_handlerRegistered) return;
    _handlerRegistered = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onOpenTab') {
        final tab = (call.arguments ?? '').toString().trim();
        if (tab.isNotEmpty) {
          _onOpenTab?.call(tab);
        }
      } else if (call.method == 'onSpeechEvent') {
        if (call.arguments is Map) {
          final map = <String, dynamic>{};
          (call.arguments as Map).forEach((k, v) {
            map[k.toString()] = v;
          });
          if (!_speechEventController.isClosed) {
            _speechEventController.add(map);
          }
        }
      }
    });
  }

  void setOnOpenTabListener(void Function(String tab)? listener) {
    _onOpenTab = listener;
    _ensureChannelHandler();
  }

  Future<String?> consumePendingOpenTab() async {
    if (!Platform.isAndroid) return null;
    try {
      final res = await _channel.invokeMethod<String>('consumePendingOpenTab');
      final tab = res?.trim();
      return (tab != null && tab.isNotEmpty) ? tab : null;
    } catch (_) {
      return null;
    }
  }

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
        lockScreenNotifAllowed: res['lockScreenNotifAllowed'] != false,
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

  Future<Map<String, bool>> checkLiveLessonLockScreenPermission() async {
    if (!Platform.isAndroid) {
      return const {
        'appNotifEnabled': true,
        'channelEnabled': true,
        'channelLockVisible': true,
        'lockScreenSystemEnabled': true,
        'isXiaomi': false,
      };
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'checkLiveLessonLockScreenPermission',
      );
      if (res != null) {
        return {
          'appNotifEnabled': res['appNotifEnabled'] != false,
          'channelEnabled': res['channelEnabled'] != false,
          'channelLockVisible': res['channelLockVisible'] != false,
          'lockScreenSystemEnabled': res['lockScreenSystemEnabled'] != false,
          'isXiaomi': res['isXiaomi'] == true,
        };
      }
    } catch (_) {}
    return const {
      'appNotifEnabled': true,
      'channelEnabled': true,
      'channelLockVisible': true,
      'lockScreenSystemEnabled': true,
      'isXiaomi': false,
    };
  }

  Future<void> openLiveLessonChannelSettings({
    bool openChannelDirectly = false,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('openLiveLessonChannelSettings', {
        'openChannelDirectly': openChannelDirectly,
      });
    } catch (_) {
      await openAppNotificationSettings();
    }
  }

  Future<bool> scheduleTestLiveLessonLockScreen() async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod('testLiveLessonLockScreen');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  /// Tự động xin quyền thông báo + hướng dẫn bật đúng mục Thông báo trên Màn hình khóa khi bị tắt.
  Future<void> ensureLiveLessonLockScreenPermission(
    BuildContext context, {
    bool forceIfXiaomiUnconfirmed = false,
  }) async {
    if (!Platform.isAndroid) return;
    await LessonAlarmService.instance.requestPermissions();
    final st = await checkLiveLessonLockScreenPermission();
    final appOk = st['appNotifEnabled'] != false;
    final chOk = st['channelEnabled'] != false;
    final lockOk = st['channelLockVisible'] != false;
    final sysLockOk = st['lockScreenSystemEnabled'] != false;

    final missingHard = !appOk || !chOk || !lockOk || !sysLockOk;
    if (!missingHard && !forceIfXiaomiUnconfirmed) {
      return;
    }
    if (!missingHard && forceIfXiaomiUnconfirmed) {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('dnt_live_lesson_lock_perm_confirmed_v5') == true) {
        return;
      }
      await prefs.setBool('dnt_live_lesson_lock_perm_confirmed_v5', true);
    }
    if (!context.mounted) return;

    const desc =
        'Để thông báo tiết dạy hiển thị ngoài màn hình khóa:\n\n'
        '1. Bấm "Mở Cài đặt thông báo" bên dưới.\n'
        '2. Bật mục "Thông báo trên Màn hình khóa" ở trang chính.\n'
        '3. Kéo xuống chọn kênh "Tiết dạy đang/sắp tới (Màn hình khóa)" → bật "Thông báo trên Màn hình khóa".';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.screen_lock_portrait_rounded, size: 22),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Bật Thông báo Màn hình khóa',
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: const Text(desc, style: TextStyle(fontSize: 13.5, height: 1.45)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Để sau'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Mở Cài đặt thông báo'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await openLiveLessonChannelSettings();
    }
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
    DateTime? deadlineAt,
    int alertsPerMilestone = 1,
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
        'deadlineAtMs': deadlineAt?.millisecondsSinceEpoch ?? 0,
        'alertsPerMilestone': alertsPerMilestone.clamp(1, 10),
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

  Future<bool> syncLiveLessonNotification({
    required bool enabled,
    required String scheduleJson,
    String displayMode = 'shade_and_lockscreen',
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final res =
          await _channel.invokeMethod<bool>('syncLiveLessonNotification', {
        'enabled': enabled,
        'scheduleJson': scheduleJson,
        'displayMode': displayMode,
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> showUpdateReadyNotification({
    required String version,
    required String apkPath,
  }) async {
    if (!Platform.isAndroid || apkPath.trim().isEmpty) return false;
    try {
      final res = await _channel.invokeMethod<bool>(
        'showUpdateReadyNotification',
        {'version': version.trim(), 'path': apkPath.trim()},
      );
      return res == true;
    } catch (_) {
      return false;
    }
  }

  /// Kiểm tra toàn vẹn tệp APK ở tầng native Android: đúng dung lượng, đúng SHA-256 (nếu có),
  /// mở được cấu trúc ZIP chứa AndroidManifest.xml và đọc được gói qua PackageManager.
  Future<bool> verifyApkIntegrity({
    required String filePath,
    int expectedSize = 0,
    String expectedSha256 = '',
  }) async {
    if (!Platform.isAndroid || filePath.trim().isEmpty) return true;
    try {
      final res = await _channel.invokeMethod<bool>('verifyApkIntegrity', {
        'path': filePath.trim(),
        'expectedSize': expectedSize,
        'expectedSha256': expectedSha256.trim().toLowerCase(),
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<String> installApk(String filePath) async {
    if (!Platform.isAndroid || filePath.trim().isEmpty) return 'error';
    try {
      final res = await _channel.invokeMethod<String>('installApk', {
        'path': filePath.trim(),
      });
      return (res ?? 'error').trim();
    } catch (_) {
      return 'error';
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

  /// Xác thực khóa màn hình NGHIÊM NGẶT (vân tay / khuôn mặt / PIN / mẫu hình).
  /// Trả về:
  /// - {'ok': true} nếu xác thực thành công
  /// - {'ok': false, 'noLockScreen': true} nếu máy CHƯA cài khóa màn hình
  /// - {'ok': false, 'cancelled': true} nếu người dùng hủy hoặc sai mật khẩu
  Future<Map<String, dynamic>> authenticateDeviceStrict({
    String title = 'Xác thực khóa màn hình',
    String reason = 'Xác minh danh tính để đồng bộ điểm vnEdu',
  }) async {
    if (!Platform.isAndroid) return {'ok': true};
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'authenticateDeviceStrict',
        {'title': title, 'reason': reason},
      );
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return {'ok': false, 'cancelled': true};
  }

  Future<bool> openSecuritySettings() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('openSecuritySettings');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  /// Quét tài liệu tự động bằng Google ML Kit Document Scanner:
  /// Tự nhận diện 4 góc giấy, tự chụp (auto-capture), cắt phẳng, khử bóng tay và chụp liên tiếp nhiều trang.
  Future<Map<String, dynamic>?> scanDocumentPages({
    int maxPages = 6,
    bool allowGallery = true,
  }) async {
    if (!Platform.isAndroid) {
      return {'ok': false, 'fallback': true, 'error': 'Chỉ hỗ trợ trên Android'};
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'scanDocumentPages',
        {'maxPages': maxPages, 'allowGallery': allowGallery},
      );
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'fallback': true, 'error': e.toString()};
    }
    return null;
  }

  /// Chỉnh hiệu ứng ảnh kiểu CamScanner (Gốc, Tự động, Trắng sáng/Magic, Xám, Đen trắng, Sắc nét) + độ sáng/tương phản/xoay 90°.
  Future<Map<String, dynamic>?> applyScanFilter({
    required String base64,
    String mode = 'magic',
    double brightness = 0.0,
    double contrast = 1.0,
    int rotateDeg = 0,
  }) async {
    if (!Platform.isAndroid || base64.isEmpty) return null;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'applyScanFilter',
        {
          'base64': base64,
          'mode': mode,
          'brightness': brightness,
          'contrast': contrast,
          'rotateDeg': rotateDeg,
        },
      );
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return null;
  }

  /// Ghép danh sách ảnh (base64) thành tệp PDF khổ A4 nhiều trang (không cần OCR).
  Future<Map<String, dynamic>?> exportImagesToPdf({
    required List<String> imagesBase64,
    String fileName = 'Scan_Tai_Lieu',
  }) async {
    if (!Platform.isAndroid || imagesBase64.isEmpty) return null;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'exportImagesToPdf',
        {
          'imagesBase64': imagesBase64,
          'fileName': fileName,
        },
      );
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return null;
  }

  /// Xuất một hoặc nhiều bảng dữ liệu (ví dụ Sổ điểm nhiều lớp/môn) thành file PDF chuẩn tiếng Việt bằng PdfDocument gốc Android.
  Future<Map<String, dynamic>?> exportTablesToPdf({
    required List<Map<String, dynamic>> sections,
    String fileName = 'BangDiem',
    bool landscape = false,
  }) async {
    if (!Platform.isAndroid || sections.isEmpty) return null;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'exportTablesToPdf',
        {
          'sections': sections,
          'fileName': fileName,
          'landscape': landscape,
        },
      );
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return null;
  }

  /// Cắt ảnh theo tọa độ chuẩn hóa (0..1) bằng Bitmap gốc Android cho chế độ quét giấy đôi 4 trang.
  Future<Map<String, dynamic>?> cropImageNormalized({
    required String base64,
    required double left,
    required double top,
    required double width,
    required double height,
  }) async {
    if (!Platform.isAndroid || base64.isEmpty) return null;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'cropImageNormalized',
        {
          'base64': base64,
          'left': left,
          'top': top,
          'width': width,
          'height': height,
        },
      );
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return null;
  }

  /// Tự động dò mép giấy + đường gáy giữa theo tỉ lệ khóa từ Trang 1 để cắt T2/T3 không cần kéo tay.
  Future<Map<String, dynamic>?> autoCropDoubleSheetPage({
    required String base64,
    required String side, // 'left' (T2) | 'right' (T3)
    double aspectRatio = 0.707,
  }) async {
    if (!Platform.isAndroid || base64.isEmpty) return null;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'autoCropDoubleSheetPage',
        {
          'base64': base64,
          'side': side,
          'aspectRatio': aspectRatio,
        },
      );
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return null;
  }

  /// Chụp ảnh hoặc chọn ảnh bài làm học sinh (JPEG nén <= 1600px, base64).
  Future<Map<String, dynamic>?> pickExamImage({
    String source = 'gallery', // 'camera' | 'gallery'
  }) async {
    if (!Platform.isAndroid) return null;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'pickExamImage',
        {'source': source},
      );
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return null;
  }

  /// Chọn tệp đáp án & biểu điểm (.txt, .md, .csv, .pdf, hoặc ảnh).
  /// Tự động kiểm tra và tải ngầm 3 mô hình AI lõi (ArcFace Cơ bản, OCR Det, YOLO đếm người)
  /// từ GitHub Release plugin-Vnedu-Tools vào bộ nhớ vĩnh viễn của ứng dụng.
  Future<Map<String, dynamic>> ensureCoreAiModelsDownloaded() async {
    if (!Platform.isAndroid) {
      return {'ok': true, 'ready': const <String>[], 'missing': const <String>[]};
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'ensureCoreAiModelsDownloaded',
      );
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return {'ok': false};
  }

  /// Kiểm tra trạng thái bộ AI nhận diện chữ viết tay tiếng Việt Offline (PP-OCRv5 Det + VietOCR Vi).
  Future<Map<String, dynamic>> getOfflineOcrStatus() async {
    if (!Platform.isAndroid) {
      return {'detReady': false, 'hwReady': false, 'hwSizeMb': 0.0};
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'getOfflineOcrStatus',
      );
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'detReady': false, 'hwReady': false, 'error': e.toString()};
    }
    return {'detReady': false, 'hwReady': false, 'hwSizeMb': 0.0};
  }

  /// Tải 1 lần mô hình VietOCR chữ viết tay tiếng Việt (encoder + decoder fp16, ~73 MB) để chạy 100% offline.
  Future<Map<String, dynamic>> downloadOfflineOcrModels() async {
    if (!Platform.isAndroid) {
      return {'ok': false, 'error': 'Chỉ hỗ trợ trên Android'};
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'downloadOfflineOcrModels',
      );
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return {'ok': false, 'error': 'Không tải được mô hình Offline.'};
  }

  Future<bool> deleteOfflineOcrModels() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'deleteOfflineOcrModels',
      );
      return res?['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Chạy OCR chữ viết tay tiếng Việt 100% Offline trên 1-6 trang ảnh bài làm (base64).
  Future<Map<String, dynamic>> runOfflineHandwritingOcr(
    List<String> imagesBase64, {
    bool preserveLayout = true,
  }) async {
    if (!Platform.isAndroid || imagesBase64.isEmpty) {
      return {'ok': false, 'error': 'Chưa có ảnh bài làm.'};
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'runOfflineHandwritingOcr',
        {
          'imagesBase64': imagesBase64,
          'preserveLayout': preserveLayout,
        },
      );
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return {'ok': false, 'error': 'Lỗi nhận diện chữ viết tay Offline.'};
  }

  /// Quét phiếu tô trắc nghiệm 20 hoặc 40 câu 100% Offline (< 0.2s, không cần mạng).
  Future<Map<String, dynamic>> runOfflineOmrScan({
    required String imageBase64,
    int numQuestions = 20,
  }) async {
    if (!Platform.isAndroid || imageBase64.trim().isEmpty) {
      return {'ok': false, 'error': 'Chưa có ảnh phiếu trắc nghiệm.'};
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'runOfflineOmrScan',
        {'imageBase64': imageBase64, 'numQuestions': numQuestions},
      );
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return {'ok': false, 'error': 'Lỗi quét phiếu OMR Offline.'};
  }

  Future<Map<String, dynamic>?> pickRubricFile() async {
    if (!Platform.isAndroid) return null;
    try {
      final res =
          await _channel.invokeMapMethod<String, dynamic>('pickRubricFile');
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return null;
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
    bool attendanceMode = false,
    String attendanceClassName = '',
    int attendanceRosterCount = 0,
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
          'attendanceMode': attendanceMode,
          'attendanceClassName': attendanceClassName,
          'attendanceRosterCount': attendanceRosterCount,
        },
      );
      if (res == null) return null;
      final attJson = (res['attendanceResultJson'] ?? '').toString().trim();
      if (attJson.isNotEmpty) return res;
      if ((res['hoTen'] ?? '').toString().trim().isEmpty) {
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

  Future<Map<String, dynamic>> startLiveSpeechVi() async {
    if (!Platform.isAndroid) {
      return {'ok': false, 'error': 'Chỉ hỗ trợ nhập giọng nói trên Android.'};
    }
    _ensureChannelHandler();
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'startLiveSpeechVi',
      );
      if (res == null) {
        return {'ok': false, 'error': 'Không khởi động được nhận diện giọng nói.'};
      }
      return Map<String, dynamic>.from(res);
    } catch (e) {
      return {
        'ok': false,
        'error': 'Không mở được micro nhận diện giọng nói: $e',
      };
    }
  }

  Future<void> stopLiveSpeechVi({bool cancel = false}) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('stopLiveSpeechVi', {'cancel': cancel});
    } catch (_) {}
  }

  Future<Map<String, dynamic>> recognizeSpeechVi({
    String prompt = 'Đọc tên/họ tên và điểm (VD: An 8 phẩy 5)',
  }) async {
    if (!Platform.isAndroid) {
      return {'ok': false, 'error': 'Chỉ hỗ trợ nhập giọng nói trên Android.'};
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'recognizeSpeechVi',
        {'prompt': prompt},
      );
      if (res == null) {
        return {'ok': false, 'cancelled': true};
      }
      return Map<String, dynamic>.from(res);
    } catch (e) {
      return {
        'ok': false,
        'error': 'Không mở được nhận diện giọng nói: $e',
      };
    }
  }
}
