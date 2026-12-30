import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'background_permission_service.dart';
import 'offline_cache_service.dart';
import 'hidden_reminders_service.dart';

class PeriodTimeRange {
  final int startMinutes; // minutes from 00:00
  final int endMinutes;

  const PeriodTimeRange({
    required this.startMinutes,
    required this.endMinutes,
  });

  static String formatMinutes(int totalMin) {
    final safe = ((totalMin % 1440) + 1440) % 1440;
    final h = (safe ~/ 60).toString().padLeft(2, '0');
    final m = (safe % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  String get startLabel => formatMinutes(startMinutes);
  String get endLabel => formatMinutes(endMinutes);
  String get rangeLabel => '$startLabel – $endLabel';
}

class LessonBellSettings {
  static const String storageKey = 'dnt_lesson_bell_settings_v1';

  final bool enabled;
  final String morningStart; // HH:mm
  final String afternoonStart; // HH:mm
  final int periodMinutes; // e.g., 45
  final int shortBreakMinutes; // e.g., 5
  final int longBreakAfterPeriod; // e.g., 2 (ra chơi sau tiết 2)
  final int longBreakMinutes; // e.g., 15
  final int leadMinutes; // báo trước 0, 5, 10, 15 phút
  final bool onlyFirstAndGapped; // chỉ báo tiết đầu buổi & tiết giãn cách
  final String alertMode; // sound_vibrate_tts, sound_vibrate, vibrate_only, tts_only
  final String ringtoneStyle; // alarm, notification, silent
  final bool speakVietnamese; // đọc giọng tiếng Việt
  final int alarmVolumePercent; // mức âm lượng 0..500% (>100% tự Boost)
  final bool showPhoneNotification; // hiển thị banner thông báo trên điện thoại
  final bool lockScreenTodoPinned; // ghim tóm tắt việc cần làm ngoài màn hình khóa
  final bool lockScreenLiveLessonPinned; // ghim tiết đang/sắp dạy (tương thích ngược)
  final String liveLessonDisplayMode; // off, shade_only, shade_and_lockscreen
  final bool endOfDayUnsignedReminderEnabled; // nhắc tiết chưa ký SĐB cuối ngày
  final bool autoSignAfterLessonEnabled; // tự ký SĐB & cập nhật thống kê ngầm ngay sau khi hết tiết
  final bool autoSignSdbNotificationEnabled; // thông báo sau khi ký SĐB tự động
  final String endOfDayUnsignedReminderTime; // mặc định 20:00
  final bool lbgNextWeekReminderEnabled; // nhắc tạo LBG tuần sau
  final int lbgNextWeekReminderWeekday; // 1=T2..6=T7 (mặc định), 7=CN
  final String lbgNextWeekReminderTime; // mặc định 08:00
  final bool autoDismissLessonAlarm; // tự tắt thông báo báo thức vào tiết
  final bool autoDismissAutoSignSdb; // tự tắt thông báo sau khi ký SĐB tự động
  final bool autoDismissUnsignedEod; // tự tắt thông báo tiết chưa ký cuối ngày
  final bool autoDismissLbgNextWeek; // tự tắt thông báo nhắc tạo LBG tuần sau
  final bool autoSyncKySoSdbEnabled; // tự động tải dữ liệu Ký số SĐB khi đồng bộ
  final bool kySoSdbReminderEnabled; // nhắc nhở trong Thông báo khi có file SĐB cần ký số
  final bool soKetGvcnReminderEnabled; // nhắc nhở khi hết tuần mà chưa điền Sơ kết GVCN
  final List<String> primaryAlertSubjects; // các môn dạy chính để cảnh báo SĐB & LBG (rỗng = tất cả)

  const LessonBellSettings({
    this.enabled = false,
    this.morningStart = '07:00',
    this.afternoonStart = '13:30',
    this.periodMinutes = 45,
    this.shortBreakMinutes = 5,
    this.longBreakAfterPeriod = 2,
    this.longBreakMinutes = 15,
    this.leadMinutes = 5,
    this.onlyFirstAndGapped = true,
    this.alertMode = 'sound_vibrate',
    this.ringtoneStyle = 'alarm',
    this.speakVietnamese = false,
    this.alarmVolumePercent = 100,
    this.showPhoneNotification = true,
    this.lockScreenTodoPinned = true,
    this.lockScreenLiveLessonPinned = true,
    this.liveLessonDisplayMode = 'shade_and_lockscreen',
    this.endOfDayUnsignedReminderEnabled = true,
    this.autoSignAfterLessonEnabled = true,
    this.autoSignSdbNotificationEnabled = true,
    this.endOfDayUnsignedReminderTime = '20:00',
    this.lbgNextWeekReminderEnabled = true,
    this.lbgNextWeekReminderWeekday = DateTime.saturday,
    this.lbgNextWeekReminderTime = '08:00',
    this.autoDismissLessonAlarm = true,
    this.autoDismissAutoSignSdb = false,
    this.autoDismissUnsignedEod = false,
    this.autoDismissLbgNextWeek = false,
    this.autoSyncKySoSdbEnabled = true,
    this.kySoSdbReminderEnabled = true,
    this.soKetGvcnReminderEnabled = true,
    this.primaryAlertSubjects = const [],
  });

  LessonBellSettings copyWith({
    bool? enabled,
    String? morningStart,
    String? afternoonStart,
    int? periodMinutes,
    int? shortBreakMinutes,
    int? longBreakAfterPeriod,
    int? longBreakMinutes,
    int? leadMinutes,
    bool? onlyFirstAndGapped,
    String? alertMode,
    String? ringtoneStyle,
    bool? speakVietnamese,
    int? alarmVolumePercent,
    bool? showPhoneNotification,
    bool? lockScreenTodoPinned,
    bool? lockScreenLiveLessonPinned,
    String? liveLessonDisplayMode,
    bool? endOfDayUnsignedReminderEnabled,
    bool? autoSignAfterLessonEnabled,
    bool? autoSignSdbNotificationEnabled,
    String? endOfDayUnsignedReminderTime,
    bool? lbgNextWeekReminderEnabled,
    int? lbgNextWeekReminderWeekday,
    String? lbgNextWeekReminderTime,
    bool? autoDismissLessonAlarm,
    bool? autoDismissAutoSignSdb,
    bool? autoDismissUnsignedEod,
    bool? autoDismissLbgNextWeek,
    bool? autoSyncKySoSdbEnabled,
    bool? kySoSdbReminderEnabled,
    bool? soKetGvcnReminderEnabled,
    List<String>? primaryAlertSubjects,
  }) {
    return LessonBellSettings(
      enabled: enabled ?? this.enabled,
      morningStart: morningStart ?? this.morningStart,
      afternoonStart: afternoonStart ?? this.afternoonStart,
      periodMinutes: periodMinutes ?? this.periodMinutes,
      shortBreakMinutes: shortBreakMinutes ?? this.shortBreakMinutes,
      longBreakAfterPeriod: longBreakAfterPeriod ?? this.longBreakAfterPeriod,
      longBreakMinutes: longBreakMinutes ?? this.longBreakMinutes,
      leadMinutes: leadMinutes ?? this.leadMinutes,
      onlyFirstAndGapped: onlyFirstAndGapped ?? this.onlyFirstAndGapped,
      alertMode: alertMode ?? this.alertMode,
      ringtoneStyle: ringtoneStyle ?? this.ringtoneStyle,
      speakVietnamese: speakVietnamese ?? this.speakVietnamese,
      alarmVolumePercent: (alarmVolumePercent ?? this.alarmVolumePercent).clamp(0, 500),
      showPhoneNotification: showPhoneNotification ?? this.showPhoneNotification,
      lockScreenTodoPinned: lockScreenTodoPinned ?? this.lockScreenTodoPinned,
      lockScreenLiveLessonPinned: liveLessonDisplayMode != null
          ? liveLessonDisplayMode != 'off'
          : (lockScreenLiveLessonPinned ?? this.lockScreenLiveLessonPinned),
      liveLessonDisplayMode: liveLessonDisplayMode ??
          (lockScreenLiveLessonPinned != null
              ? (lockScreenLiveLessonPinned ? 'shade_and_lockscreen' : 'off')
              : this.liveLessonDisplayMode),
      endOfDayUnsignedReminderEnabled: endOfDayUnsignedReminderEnabled ??
          this.endOfDayUnsignedReminderEnabled,
      autoSignAfterLessonEnabled: autoSignAfterLessonEnabled ??
          this.autoSignAfterLessonEnabled,
      autoSignSdbNotificationEnabled: autoSignSdbNotificationEnabled ??
          this.autoSignSdbNotificationEnabled,
      endOfDayUnsignedReminderTime:
          endOfDayUnsignedReminderTime ?? this.endOfDayUnsignedReminderTime,
      lbgNextWeekReminderEnabled:
          lbgNextWeekReminderEnabled ?? this.lbgNextWeekReminderEnabled,
      lbgNextWeekReminderWeekday:
          lbgNextWeekReminderWeekday ?? this.lbgNextWeekReminderWeekday,
      lbgNextWeekReminderTime:
          lbgNextWeekReminderTime ?? this.lbgNextWeekReminderTime,
      autoDismissLessonAlarm:
          autoDismissLessonAlarm ?? this.autoDismissLessonAlarm,
      autoDismissAutoSignSdb:
          autoDismissAutoSignSdb ?? this.autoDismissAutoSignSdb,
      autoDismissUnsignedEod:
          autoDismissUnsignedEod ?? this.autoDismissUnsignedEod,
      autoDismissLbgNextWeek:
          autoDismissLbgNextWeek ?? this.autoDismissLbgNextWeek,
      autoSyncKySoSdbEnabled:
          autoSyncKySoSdbEnabled ?? this.autoSyncKySoSdbEnabled,
      kySoSdbReminderEnabled:
          kySoSdbReminderEnabled ?? this.kySoSdbReminderEnabled,
      soKetGvcnReminderEnabled:
          soKetGvcnReminderEnabled ?? this.soKetGvcnReminderEnabled,
      primaryAlertSubjects:
          primaryAlertSubjects ?? this.primaryAlertSubjects,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'morningStart': morningStart,
        'afternoonStart': afternoonStart,
        'periodMinutes': periodMinutes,
        'shortBreakMinutes': shortBreakMinutes,
        'longBreakAfterPeriod': longBreakAfterPeriod,
        'longBreakMinutes': longBreakMinutes,
        'leadMinutes': leadMinutes,
        'onlyFirstAndGapped': onlyFirstAndGapped,
        'alertMode': alertMode,
        'ringtoneStyle': ringtoneStyle,
        'speakVietnamese': speakVietnamese,
        'alarmVolumePercent': alarmVolumePercent,
        'showPhoneNotification': showPhoneNotification,
        'lockScreenTodoPinned': lockScreenTodoPinned,
        'lockScreenLiveLessonPinned': liveLessonDisplayMode != 'off',
        'liveLessonDisplayMode': liveLessonDisplayMode,
        'endOfDayUnsignedReminderEnabled': endOfDayUnsignedReminderEnabled,
        'autoSignAfterLessonEnabled': autoSignAfterLessonEnabled,
        'autoSignSdbNotificationEnabled': autoSignSdbNotificationEnabled,
        'endOfDayUnsignedReminderTime': endOfDayUnsignedReminderTime,
        'lbgNextWeekReminderEnabled': lbgNextWeekReminderEnabled,
        'lbgNextWeekReminderWeekday': lbgNextWeekReminderWeekday,
        'lbgNextWeekReminderTime': lbgNextWeekReminderTime,
        'autoDismissLessonAlarm': autoDismissLessonAlarm,
        'autoDismissAutoSignSdb': autoDismissAutoSignSdb,
        'autoDismissUnsignedEod': autoDismissUnsignedEod,
        'autoDismissLbgNextWeek': autoDismissLbgNextWeek,
        'autoSyncKySoSdbEnabled': autoSyncKySoSdbEnabled,
        'kySoSdbReminderEnabled': kySoSdbReminderEnabled,
        'soKetGvcnReminderEnabled': soKetGvcnReminderEnabled,
        'primaryAlertSubjects': primaryAlertSubjects,
      };

  factory LessonBellSettings.fromJson(Map<String, dynamic> json) {
    int parseInt(dynamic v, int def) =>
        v is int ? v : (int.tryParse(v?.toString() ?? '') ?? def);
    return LessonBellSettings(
      enabled: json['enabled'] == true,
      morningStart: (json['morningStart'] ?? '07:00').toString(),
      afternoonStart: (json['afternoonStart'] ?? '13:30').toString(),
      periodMinutes: parseInt(json['periodMinutes'], 45).clamp(25, 60),
      shortBreakMinutes: parseInt(json['shortBreakMinutes'], 5).clamp(0, 30),
      longBreakAfterPeriod:
          parseInt(json['longBreakAfterPeriod'], 2).clamp(1, 4),
      longBreakMinutes: parseInt(json['longBreakMinutes'], 15).clamp(0, 45),
      leadMinutes: parseInt(json['leadMinutes'], 5).clamp(0, 60),
      onlyFirstAndGapped: json['onlyFirstAndGapped'] != false,
      alertMode: () {
        final rawMode = (json['alertMode'] ?? 'sound_vibrate').toString();
        if (rawMode == 'tts_only' || rawMode == 'tts_vibrate') return 'tts_vibrate';
        if (rawMode == 'vibrate_only') return 'vibrate_only';
        return 'sound_vibrate';
      }(),
      ringtoneStyle: 'alarm',
      speakVietnamese: () {
        final rawMode = (json['alertMode'] ?? 'sound_vibrate').toString();
        return rawMode == 'tts_only' || rawMode == 'tts_vibrate';
      }(),
      alarmVolumePercent:
          parseInt(json['alarmVolumePercent'], 100).clamp(0, 500),
      showPhoneNotification: json['showPhoneNotification'] != false,
      lockScreenTodoPinned: json['lockScreenTodoPinned'] != false,
      lockScreenLiveLessonPinned: () {
        final rawMode = (json['liveLessonDisplayMode'] ?? '').toString();
        if (rawMode == 'off') return false;
        if (rawMode == 'shade_only' || rawMode == 'shade_and_lockscreen') {
          return true;
        }
        return json['lockScreenLiveLessonPinned'] != false;
      }(),
      liveLessonDisplayMode: () {
        final rawMode = (json['liveLessonDisplayMode'] ?? '').toString();
        if (rawMode == 'off' ||
            rawMode == 'shade_only' ||
            rawMode == 'shade_and_lockscreen') {
          return rawMode;
        }
        return json['lockScreenLiveLessonPinned'] == false
            ? 'off'
            : 'shade_and_lockscreen';
      }(),
      endOfDayUnsignedReminderEnabled:
          json['endOfDayUnsignedReminderEnabled'] != false,
      autoSignAfterLessonEnabled:
          json['autoSignAfterLessonEnabled'] != false,
      autoSignSdbNotificationEnabled:
          json['autoSignSdbNotificationEnabled'] != false,
      endOfDayUnsignedReminderTime:
          (json['endOfDayUnsignedReminderTime'] ?? '20:00').toString(),
      lbgNextWeekReminderEnabled: json['lbgNextWeekReminderEnabled'] != false,
      lbgNextWeekReminderWeekday:
          parseInt(json['lbgNextWeekReminderWeekday'], DateTime.saturday)
              .clamp(DateTime.monday, DateTime.sunday),
      lbgNextWeekReminderTime:
          (json['lbgNextWeekReminderTime'] ?? '08:00').toString(),
      autoDismissLessonAlarm: json['autoDismissLessonAlarm'] != false,
      autoDismissAutoSignSdb: json['autoDismissAutoSignSdb'] == true,
      autoDismissUnsignedEod: json['autoDismissUnsignedEod'] == true,
      autoDismissLbgNextWeek: json['autoDismissLbgNextWeek'] == true,
      autoSyncKySoSdbEnabled: json['autoSyncKySoSdbEnabled'] != false,
      kySoSdbReminderEnabled: json['kySoSdbReminderEnabled'] != false,
      soKetGvcnReminderEnabled: json['soKetGvcnReminderEnabled'] != false,
      primaryAlertSubjects: (json['primaryAlertSubjects'] is List)
          ? (json['primaryAlertSubjects'] as List)
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList()
          : const [],
    );
  }


  static String normalizeSubjectKey(String raw) {
    return raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Trả về true nếu môn học được phép cảnh báo SĐB & LBG.
  /// Nếu chưa tích chọn môn dạy chính nào (danh sách rỗng), mặc định cảnh báo tất cả môn.
  bool isSubjectAllowedForAlerts(String subjectName) {
    if (primaryAlertSubjects.isEmpty) return true;
    final norm = normalizeSubjectKey(subjectName);
    if (norm.isEmpty) return true;
    return primaryAlertSubjects.any((s) => normalizeSubjectKey(s) == norm);
  }

  List<LessonEntry> filterLessonsForAlerts(List<LessonEntry> lessons) {
    if (primaryAlertSubjects.isEmpty) return lessons;
    return lessons.where((l) => isSubjectAllowedForAlerts(l.mon)).toList();
  }

  static int parseHmToMinutes(String hm, int fallbackMin) {
    final parts = hm.split(':');
    if (parts.length != 2) return fallbackMin;
    final h = int.tryParse(parts[0].trim());
    final m = int.tryParse(parts[1].trim());
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return fallbackMin;
    }
    return h * 60 + m;
  }

  static TimeOfDay parseTimeOfDay(String hm, TimeOfDay fallback) {
    final total = parseHmToMinutes(hm, fallback.hour * 60 + fallback.minute);
    return TimeOfDay(hour: total ~/ 60, minute: total % 60);
  }

  /// Auto-calculate start & end time for a given session (1=Sáng, 2=Chiều) and period (1..5).
  PeriodTimeRange computePeriodTime(String buoi, int tietNum) {
    final safeTiet = tietNum < 1 ? 1 : tietNum;
    final isAfternoon = buoi == '2';
    int start = isAfternoon
        ? parseHmToMinutes(afternoonStart, 13 * 60 + 30)
        : parseHmToMinutes(morningStart, 7 * 60);

    for (int k = 1; k < safeTiet; k++) {
      start += periodMinutes;
      start += (k == longBreakAfterPeriod)
          ? longBreakMinutes
          : shortBreakMinutes;
    }
    return PeriodTimeRange(
      startMinutes: start,
      endMinutes: start + periodMinutes,
    );
  }

  /// Chuyển tên lớp dạng 7A1, 8B2, 9C... sang cách đọc thuần Việt
  /// để bộ đọc tiếng Việt không đọc chữ A thành "ây".
  static String formatClassNameForVietnameseTts(String lop) {
    final raw = lop.trim();
    if (raw.isEmpty) return 'lớp học';
    final m = RegExp(r'^(\d{1,2})\s*([A-Za-zĐđ])\s*(\d*)$').firstMatch(raw);
    if (m == null) return raw;
    final grade = m.group(1)!;
    final letter = m.group(2)!.toUpperCase();
    final suffix = m.group(3) ?? '';
    const vnLetters = <String, String>{
      'A': 'a',
      'B': 'bê',
      'C': 'xê',
      'D': 'dê',
      'Đ': 'đê',
      'E': 'e',
      'G': 'gờ',
      'H': 'hát',
      'I': 'i',
      'K': 'ca',
      'L': 'lờ',
      'M': 'mờ',
      'N': 'nờ',
      'O': 'o',
      'P': 'pê',
      'Q': 'quy',
      'R': 'rờ',
      'S': 'ét',
      'T': 'tê',
      'U': 'u',
      'V': 'vê',
      'X': 'ích',
      'Y': 'y',
    };
    final spokenLetter = vnLetters[letter] ?? letter.toLowerCase();
    if (suffix.isNotEmpty) {
      return '$grade $spokenLetter $suffix';
    }
    return '$grade $spokenLetter';
  }

  String buildNotificationTitle({
    required int tietNum,
    required String lop,
  }) {
    final lopClean = lop.trim().isNotEmpty ? lop.trim() : 'lớp học';
    if (leadMinutes <= 0) {
      return '🔔 Đã vào lớp! Tiết $tietNum • Lớp $lopClean';
    }
    return '🔔 Còn $leadMinutes phút vào Tiết $tietNum • Lớp $lopClean';
  }

  String buildNotificationBody({
    required PeriodTimeRange range,
    required String mon,
    required String buoiLabel,
  }) {
    final monPart = mon.trim().isNotEmpty ? ' • ${mon.trim()}' : '';
    final buoiPart = buoiLabel.trim().isNotEmpty ? ' (${buoiLabel.trim()})' : '';
    if (leadMinutes <= 0) {
      return 'Đã đến giờ vào lớp (${range.rangeLabel})$monPart$buoiPart';
    }
    return 'Vào lớp lúc ${range.startLabel} (${range.rangeLabel})$monPart$buoiPart';
  }

  String buildVoiceMessage({
    required int tietNum,
    required String lop,
    String mon = '',
  }) {
    final lopSpoken = formatClassNameForVietnameseTts(lop);
    final monClean = mon.trim();
    final prefix = leadMinutes <= 0
        ? 'Đã đến giờ vào lớp. Tiết $tietNum'
        : 'Còn $leadMinutes phút nữa vào tiết $tietNum';
    if (monClean.isNotEmpty) {
      return '$prefix, môn $monClean, tại lớp $lopSpoken';
    }
    return '$prefix, tại lớp $lopSpoken';
  }
}

class _ScheduledVoiceJob {
  final String key;
  final DateTime triggerAt;
  final String voiceText;

  const _ScheduledVoiceJob({
    required this.key,
    required this.triggerAt,
    required this.voiceText,
  });
}

class LessonAlarmService {
  LessonAlarmService._();
  static final LessonAlarmService instance = LessonAlarmService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final FlutterTts _tts = FlutterTts();

  bool _initialized = false;
  Timer? _foregroundTimer;
  final List<_ScheduledVoiceJob> _voiceJobs = [];
  final Set<String> _spokenKeys = {};
  LessonBellSettings _currentSettings = const LessonBellSettings();
  String _alarmSoundUri = 'content://settings/system/alarm_alert';
  VoidCallback? onOpenUnsignedAlerts;

  Future<LessonBellSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(LessonBellSettings.storageKey);
    if (raw == null || raw.trim().isEmpty) {
      _currentSettings = const LessonBellSettings();
      return _currentSettings;
    }
    try {
      final map = jsonDecode(raw);
      if (map is Map) {
        _currentSettings =
            LessonBellSettings.fromJson(Map<String, dynamic>.from(map));
        return _currentSettings;
      }
    } catch (_) {}
    _currentSettings = const LessonBellSettings();
    return _currentSettings;
  }

  Future<void> saveSettings(LessonBellSettings settings) async {
    _currentSettings = settings;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      LessonBellSettings.storageKey,
      jsonEncode(settings.toJson()),
    );
  }

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      tz_data.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Asia/Ho_Chi_Minh'));
    } catch (e) {
      debugPrint('Timezone init warning: $e');
    }

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    const initSettings = InitializationSettings(
      android: androidInit,
      iOS: iosInit,
    );

    try {
      await _plugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (resp) {
          final payload = resp.payload?.trim() ?? '';
          if (payload == 'OPEN_UNSIGNED_ALERTS') {
            onOpenUnsignedAlerts?.call();
            return;
          }
          if (payload.isNotEmpty && _shouldSpeak(_currentSettings)) {
            speakVietnamese(payload);
          }
        },
      );
    } catch (e) {
      debugPrint('Notification plugin init warning: $e');
    }

    try {
      _alarmSoundUri =
          await BackgroundPermissionService.instance.getDefaultAlarmSoundUri();
    } catch (_) {}

    try {
      await _tts.setLanguage('vi-VN');
      await _tts.setSpeechRate(0.48);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
    } catch (e) {
      debugPrint('TTS init warning: $e');
    }

    BackgroundPermissionService.instance.ensureBackgroundWorkerScheduled();
    _startForegroundVoiceWatcher();
    _initialized = true;
  }

  Future<void> requestPermissions() async {
    await initialize();
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
      await android?.requestExactAlarmsPermission();
    } catch (e) {
      debugPrint('Android permission request warning: $e');
    }
    try {
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      await ios?.requestPermissions(alert: true, badge: true, sound: true);
    } catch (_) {}
  }

  bool _shouldSpeak(LessonBellSettings s) {
    return s.alertMode == 'tts_vibrate' || s.alertMode == 'tts_only';
  }

  Future<void> speakVietnamese(String text) async {
    if (text.trim().isEmpty) return;
    if (_currentSettings.alarmVolumePercent <= 0) return;
    if (BackgroundPermissionService.instance.isAndroid &&
        _currentSettings.alarmVolumePercent > 100) {
      final ok = await BackgroundPermissionService.instance.speakBoostedVietnamese(
        text: text,
        percent: _currentSettings.alarmVolumePercent,
      );
      if (ok) return;
    }
    await initialize();
    try {
      await BackgroundPermissionService.instance.setMaxAlarmVolume(
        percent: _currentSettings.alarmVolumePercent,
      );
      await _tts.stop();
      await _tts.setLanguage('vi-VN');
      await _tts.setSpeechRate(0.48);
      await _tts.setVolume(1.0);
      await _tts.awaitSpeakCompletion(true);
      await _tts.speak(text).timeout(
            const Duration(seconds: 12),
            onTimeout: () => null,
          );
    } catch (e) {
      debugPrint('TTS speak error: $e');
    } finally {
      await BackgroundPermissionService.instance.restoreAlarmVolume();
    }
  }

  Future<void> speakSample(LessonBellSettings settings) async {
    _currentSettings = settings;
    final msg = settings.buildVoiceMessage(tietNum: 1, lop: '7A1', mon: 'Tin học');
    await speakVietnamese(msg);
  }

  NotificationDetails _buildDetails(LessonBellSettings s) {
    final wantSound = s.alertMode == 'sound_vibrate';
    const wantVibrate = true;
    final useAlarmStream = wantSound;

    final channelId = 'dnt_lesson_alarm_v3_${s.alertMode}';
    final channelName = useAlarmStream
        ? 'Báo thức tiết dạy (Chuông báo thức + Rung)'
        : 'Nhắc tiết dạy vnEdu (Rung / Giọng nói)';

    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: 'Nhắc lịch vào lớp bằng âm báo thức âm lượng tối đa',
      importance: Importance.max,
      priority: Priority.max,
      playSound: wantSound,
      sound: useAlarmStream ? UriAndroidNotificationSound(_alarmSoundUri) : null,
      enableVibration: wantVibrate,
      vibrationPattern: wantVibrate
          ? Int64List.fromList([0, 500, 250, 500, 250, 700])
          : null,
      audioAttributesUsage: useAlarmStream
          ? AudioAttributesUsage.alarm
          : AudioAttributesUsage.notification,
      category: AndroidNotificationCategory.alarm,
      fullScreenIntent: useAlarmStream,
      visibility: NotificationVisibility.public,
      autoCancel: true,
      timeoutAfter: s.autoDismissLessonAlarm ? (wantSound ? 20000 : 12000) : null,
    );

    final iosDetails = DarwinNotificationDetails(
      presentAlert: s.showPhoneNotification,
      presentBadge: true,
      presentSound: wantSound,
      interruptionLevel:
          useAlarmStream ? InterruptionLevel.timeSensitive : InterruptionLevel.active,
    );

    return NotificationDetails(android: androidDetails, iOS: iosDetails);
  }

  /// Determines which lessons in a single day should trigger an alarm.
  /// Returns a Set of `lesson.uniqueKey` that qualify.
  static Set<String> getAlarmLessonKeys(
    List<LessonEntry> dayLessons,
    LessonBellSettings settings,
  ) {
    if (!settings.enabled || dayLessons.isEmpty) return {};
    if (!settings.onlyFirstAndGapped) {
      return dayLessons.map((e) => e.uniqueKey).toSet();
    }

    final result = <String>{};
    for (final buoi in ['1', '2']) {
      final session = dayLessons
          .where((l) => (buoi == '2' ? l.buoi == '2' : l.buoi != '2'))
          .toList()
        ..sort((a, b) => _parseTietNum(a.tietTkb)
            .compareTo(_parseTietNum(b.tietTkb)));

      int? prevTiet;
      for (final l in session) {
        final t = _parseTietNum(l.tietTkb);
        // First lesson of the session OR there is a gap from previous taught period
        if (prevTiet == null || t > prevTiet + 1) {
          result.add(l.uniqueKey);
        }
        prevTiet = t;
      }
    }
    return result;
  }

  static int _parseTietNum(String raw) {
    return int.tryParse(raw.replaceAll(RegExp(r'\D'), '')) ?? 1;
  }

  static DateTime? _parseDate(String dStr) {
    final m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(dStr.trim());
    if (m == null) return null;
    return DateTime(
      int.parse(m.group(3)!),
      int.parse(m.group(2)!),
      int.parse(m.group(1)!),
    );
  }

  /// Kiểm tra một tiết chưa ký SĐB đã kết thúc giờ dạy hay chưa
  /// dựa theo khung giờ tiết học đang cài đặt.
  static bool isUnsignedAlertFinished(
    UnsignedAlertEntry alert,
    LessonBellSettings settings, {
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    final today = DateTime(refNow.year, refNow.month, refNow.day);

    DateTime? lessonDay;
    final m = RegExp(r'^(\d{1,2})/(\d{1,2})(?:/(\d{4}))?$')
        .firstMatch(alert.ngay.trim());
    if (m != null) {
      final d = int.parse(m.group(1)!);
      final mo = int.parse(m.group(2)!);
      int y;
      if (m.group(3) != null) {
        y = int.parse(m.group(3)!);
      } else {
        y = refNow.year;
        if (refNow.month == 1 && mo == 12) {
          y = refNow.year - 1;
        } else if (refNow.month == 12 && mo == 1) {
          y = refNow.year + 1;
        }
      }
      lessonDay = DateTime(y, mo, d);
    }

    if (lessonDay != null) {
      if (lessonDay.isBefore(today)) return true;
      if (lessonDay.isAfter(today)) return false;
    } else if (alert.thuNum >= 2 && alert.thuNum <= 7) {
      final todayThu = refNow.weekday + 1; // Mon=2..Sun=8
      if (alert.thuNum < todayThu) return true;
      if (alert.thuNum > todayThu) return false;
    } else {
      return true;
    }

    // Tiết dạy trong ngày hôm nay: chỉ hiển thị sau khi hết tiết dạy
    final buoiLower = alert.buoi.trim().toLowerCase();
    final buoiCode =
        (buoiLower == '2' || buoiLower.contains('chi')) ? '2' : '1';
    final nums = RegExp(r'\d+')
        .allMatches(alert.tiet)
        .map((match) => int.tryParse(match.group(0) ?? '') ?? 0)
        .where((v) => v >= 1 && v <= 5)
        .toList();
    final endTiet = nums.isNotEmpty
        ? nums.reduce((a, b) => a > b ? a : b)
        : 5;
    final range = settings.computePeriodTime(buoiCode, endTiet);
    final nowMinutes = refNow.hour * 60 + refNow.minute;
    return nowMinutes >= range.endMinutes;
  }

  static List<UnsignedAlertEntry> filterFinishedUnsignedAlerts(
    List<UnsignedAlertEntry> alerts,
    LessonBellSettings settings, {
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    return alerts
        .where((a) =>
            settings.isSubjectAllowedForAlerts(a.mon) &&
            isUnsignedAlertFinished(a, settings, now: refNow))
        .toList();
  }

  String _buildUnsignedSummaryBody(List<UnsignedAlertEntry> alerts) {
    if (alerts.isEmpty) {
      return 'Hiện không có tiết nào chưa ký Sổ đầu bài.';
    }
    final lines = <String>[];
    final maxShow = alerts.length > 8 ? 8 : alerts.length;
    for (int i = 0; i < maxShow; i++) {
      final a = alerts[i];
      final tietStr = a.tiet.trim().isNotEmpty ? 'Tiết ${a.tiet}' : '${a.soTiet} tiết';
      final dayPart = a.ngay.trim().isNotEmpty ? ' (${a.ngay})' : '';
      lines.add('• Lớp ${a.lop} - ${a.mon}: $tietStr$dayPart');
    }
    if (alerts.length > maxShow) {
      lines.add('... và ${alerts.length - maxShow} mục chưa ký khác');
    }
    return lines.join('\n');
  }

  NotificationDetails _buildUnsignedReminderDetails(
    String title,
    String bigBody, {
    bool autoDismiss = false,
  }) {
    final androidDetails = AndroidNotificationDetails(
      'dnt_unsigned_sdb_eod',
      'Nhắc tiết chưa ký Sổ đầu bài cuối ngày',
      channelDescription: 'Hiển thị danh sách tiết chưa ký Sổ đầu bài vào cuối ngày',
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.public,
      autoCancel: true,
      timeoutAfter: autoDismiss ? 20000 : null,
      styleInformation: BigTextStyleInformation(
        bigBody,
        contentTitle: title,
        summaryText: 'Chạm để mở danh sách tiết chưa ký',
      ),
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );
    return NotificationDetails(android: androidDetails, iOS: iosDetails);
  }

  Future<int> _scheduleEndOfDayUnsignedReminders(
    List<UnsignedAlertEntry> unsignedAlerts,
    LessonBellSettings settings,
  ) async {
    if (!settings.endOfDayUnsignedReminderEnabled || unsignedAlerts.isEmpty) {
      return 0;
    }
    await HiddenRemindersService.instance.load();
    final visibleAlerts = unsignedAlerts
        .where((a) => !HiddenRemindersService.instance.isHidden(
              HiddenRemindersService.unsignedSdbKey(a.tuan, a.ngay, a.tiet, a.lop),
            ))
        .toList();
    if (visibleAlerts.isEmpty) {
      return 0;
    }
    unsignedAlerts = visibleAlerts;
    final totalMin = LessonBellSettings.parseHmToMinutes(
      settings.endOfDayUnsignedReminderTime,
      20 * 60,
    );
    final hour = totalMin ~/ 60;
    final minute = totalMin % 60;
    final now = DateTime.now();

    int scheduled = 0;
    for (int offset = 0; offset < 7; offset++) {
      final targetDate = DateTime(now.year, now.month, now.day + offset, hour, minute);
      if (!targetDate.isAfter(now)) continue;
      final finishedByTarget = filterFinishedUnsignedAlerts(
        unsignedAlerts,
        settings,
        now: targetDate,
      );
      if (finishedByTarget.isEmpty) continue;
      final totalTiet = finishedByTarget.fold<int>(
          0, (sum, a) => sum + (a.soTiet > 0 ? a.soTiet : 1));
      final title = '📝 Còn $totalTiet tiết chưa ký Sổ đầu bài';
      final bigBody = _buildUnsignedSummaryBody(finishedByTarget);
      final details = _buildUnsignedReminderDetails(title, bigBody, autoDismiss: settings.autoDismissUnsignedEod);
      final notifId = 5000 + offset;
      try {
        final tzDate = tz.TZDateTime.from(targetDate, tz.local);
        await _plugin.zonedSchedule(
          notifId,
          title,
          bigBody,
          tzDate,
          details,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          payload: 'OPEN_UNSIGNED_ALERTS',
        );
        scheduled++;
      } catch (_) {
        try {
          final tzDate = tz.TZDateTime.from(targetDate, tz.local);
          await _plugin.zonedSchedule(
            notifId,
            title,
            bigBody,
            tzDate,
            details,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            uiLocalNotificationDateInterpretation:
                UILocalNotificationDateInterpretation.absoluteTime,
            payload: 'OPEN_UNSIGNED_ALERTS',
          );
          scheduled++;
        } catch (e2) {
          debugPrint('Schedule EOD unsigned reminder failed: $e2');
        }
      }
    }
    return scheduled;
  }

  Future<void> testEndOfDayUnsignedReminder(
    LessonBellSettings settings,
    List<UnsignedAlertEntry> unsignedAlerts,
  ) async {
    _currentSettings = settings;
    await requestPermissions();
    final finishedNow =
        filterFinishedUnsignedAlerts(unsignedAlerts, settings);
    final hasReal = finishedNow.isNotEmpty;
    final totalTiet = hasReal
        ? finishedNow.fold<int>(
            0, (sum, a) => sum + (a.soTiet > 0 ? a.soTiet : 1))
        : 2;
    final title = '📝 Còn $totalTiet tiết chưa ký Sổ đầu bài';
    final bigBody = hasReal
        ? _buildUnsignedSummaryBody(finishedNow)
        : '• Lớp 7A - Tin học: Tiết 2 (Hôm nay)\n• Lớp 8B - Tin học: Tiết 4 (Hôm nay)\n(Hiện dữ liệu của bạn không có tiết chưa ký nào)';
    try {
      await _plugin.show(
        9998,
        title,
        bigBody,
        _buildUnsignedReminderDetails(title, bigBody, autoDismiss: settings.autoDismissUnsignedEod),
        payload: 'OPEN_UNSIGNED_ALERTS',
      );
    } catch (e) {
      debugPrint('Test EOD reminder warning: $e');
    }
  }

  static String weekdayLabel(int weekday) {
    switch (weekday) {
      case DateTime.monday:
        return 'Thứ 2';
      case DateTime.tuesday:
        return 'Thứ 3';
      case DateTime.wednesday:
        return 'Thứ 4';
      case DateTime.thursday:
        return 'Thứ 5';
      case DateTime.friday:
        return 'Thứ 6';
      case DateTime.saturday:
        return 'Thứ 7';
      case DateTime.sunday:
        return 'Chủ nhật';
      default:
        return 'Thứ 7';
    }
  }

  /// Kiểm tra đến ngày nhắc trong tuần (mặc định Thứ 7) mà LBG tuần sau vẫn chưa có tiết nào.
  static int countFilteredPpctIssues(
    List<LessonEntry> lessons,
    int fallbackTotal,
    LessonBellSettings settings,
  ) {
    if (settings.primaryAlertSubjects.isEmpty) return fallbackTotal;
    return lessons
        .where((l) =>
            (l.ppctIssueMessage != null && l.ppctIssueMessage!.isNotEmpty) &&
            settings.isSubjectAllowedForAlerts(l.mon))
        .length;
  }

  static bool shouldShowNextWeekLbgReminder(
    List<LessonEntry> lessons,
    LessonBellSettings settings, {
    DateTime? now,
  }) {
    if (!settings.lbgNextWeekReminderEnabled || lessons.isEmpty) return false;
    final filteredLessons = settings.filterLessonsForAlerts(lessons);
    if (filteredLessons.isEmpty) return false;
    final refNow = now ?? DateTime.now();
    if (refNow.weekday < settings.lbgNextWeekReminderWeekday) return false;
    return isNextWeekLbgMissing(filteredLessons, now: refNow);
  }

  static bool isNextWeekLbgMissing(
    List<LessonEntry> lessons, {
    DateTime? now,
  }) {
    if (lessons.isEmpty) return false;
    final refNow = now ?? DateTime.now();
    final today = DateTime(refNow.year, refNow.month, refNow.day);
    final curMonday = today.subtract(Duration(days: today.weekday - 1));
    final nextMonday = curMonday.add(const Duration(days: 7));
    final nextSunday = nextMonday.add(const Duration(days: 6));

    for (final l in lessons) {
      final d = _parseDate(l.ngayFull);
      if (d == null) continue;
      if (!d.isBefore(nextMonday) && !d.isAfter(nextSunday)) {
        return false; // Đã có tiết LBG cho tuần sau
      }
    }
    return true;
  }

  static String nextWeekRangeLabel({DateTime? now}) {
    final refNow = now ?? DateTime.now();
    final today = DateTime(refNow.year, refNow.month, refNow.day);
    final curMonday = today.subtract(Duration(days: today.weekday - 1));
    final nextMonday = curMonday.add(const Duration(days: 7));
    final nextSunday = nextMonday.add(const Duration(days: 6));
    String fmt(DateTime d) =>
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
    return '${fmt(nextMonday)} – ${fmt(nextSunday)}';
  }

  Future<void> showKySoSdbPendingNotification({
    required int gvbmCount,
    required int gvcnReadyCount,
    int bghCount = 0,
    required List<String> sampleNames,
    required LessonBellSettings settings,
  }) async {
    if (!settings.kySoSdbReminderEnabled) return;
    if (await HiddenRemindersService.instance.isHiddenAsync(HiddenRemindersService.kKySoSdb)) return;
    final total = gvbmCount + gvcnReadyCount + bghCount;
    if (total <= 0) return;
    if (!_initialized) {
      await initialize();
    }
    final parts = <String>[];
    if (gvbmCount > 0) parts.add('$gvbmCount tệp GVBM');
    if (gvcnReadyCount > 0) parts.add('$gvcnReadyCount tệp GVCN đã đủ môn phụ');
    if (bghCount > 0) parts.add('$bghCount tệp BGH');
    final preview = sampleNames.take(3).join(', ');
    final body =
        '${parts.join(' • ')}${preview.isNotEmpty ? ' ($preview${sampleNames.length > 3 ? '...' : ''})' : ''}. Chạm để mở Ký số SĐB.';
    const androidDetails = AndroidNotificationDetails(
      'dnt_kyso_sdb_reminder',
      'Nhắc ký số SĐB điện tử',
      channelDescription: 'Thông báo khi có tệp SĐB điện tử chờ ký số SmartCA',
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.public,
      autoCancel: true,
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );
    try {
      await _plugin.show(
        8810,
        '✍️ Có $total tệp SĐB cần ký số',
        body,
        const NotificationDetails(android: androidDetails, iOS: iosDetails),
        payload: 'kyso_sdb',
      );
    } catch (e) {
      debugPrint('showKySoSdbPendingNotification warning: $e');
    }
  }


  Future<void> showGiaoAnPendingNotification({
    required int rejectedCount,
    required int draftCount,
    required int pendingReviewCount,
    required int unsignedGvCount,
  }) async {
    await HiddenRemindersService.instance.load();
    if (HiddenRemindersService.instance.isHidden(HiddenRemindersService.kGiaoAnRejected)) {
      rejectedCount = 0;
    }
    if (HiddenRemindersService.instance.isHidden(HiddenRemindersService.kGiaoAnPendingReview)) {
      pendingReviewCount = 0;
    }
    if (HiddenRemindersService.instance.isHidden(HiddenRemindersService.kGiaoAnUnsigned)) {
      unsignedGvCount = 0;
    }
    final total = rejectedCount + draftCount + pendingReviewCount;
    if (total <= 0 && unsignedGvCount <= 0) return;
    if (!_initialized) {
      await initialize();
    }
    final parts = <String>[];
    if (rejectedCount > 0) parts.add('$rejectedCount bị từ chối');
    if (pendingReviewCount > 0) parts.add('$pendingReviewCount giáo án tổ chờ duyệt');
    if (unsignedGvCount > 0) parts.add('$unsignedGvCount giáo án của tôi chưa ký số');
    if (draftCount > 0) parts.add('$draftCount đang soạn chưa gửi');
    final title = rejectedCount > 0
        ? '📚 Có $rejectedCount giáo án bị từ chối cần sửa'
        : (pendingReviewCount > 0
            ? '📚 Có $pendingReviewCount giáo án Tổ BM chờ duyệt'
            : (unsignedGvCount > 0
                ? '📚 Có $unsignedGvCount giáo án của tôi chưa ký số'
                : '📚 Nhắc nhở Quản lý Giáo án'));
    final body = '${parts.join(' • ')}. Chạm để mở Quản lý Giáo án.';
    const androidDetails = AndroidNotificationDetails(
      'dnt_giao_an_reminder',
      'Nhắc nhở Quản lý Giáo án',
      channelDescription: 'Thông báo giáo án chưa gửi, bị từ chối hoặc chờ duyệt tổ bộ môn',
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.public,
      autoCancel: true,
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );
    try {
      await _plugin.show(
        8812,
        title,
        body,
        const NotificationDetails(android: androidDetails, iOS: iosDetails),
        payload: 'giao_an',
      );
    } catch (e) {
      debugPrint('showGiaoAnPendingNotification warning: $e');
    }
  }

  Future<void> showGiaoAnApprovalUpdateNotification({
    required List<String> bghApprovedNames,
    required List<String> tcmApprovedNames,
    required List<String> rejectedNames,
  }) async {
    await HiddenRemindersService.instance.load();
    if (HiddenRemindersService.instance.isHidden(HiddenRemindersService.kGiaoAnRejected)) {
      rejectedNames = const <String>[];
    }
    final total = bghApprovedNames.length + tcmApprovedNames.length + rejectedNames.length;
    if (total <= 0) return;
    if (!_initialized) {
      await initialize();
    }
    final parts = <String>[];
    if (bghApprovedNames.isNotEmpty) {
      final preview = bghApprovedNames.take(2).join(', ');
      parts.add('BGH đã duyệt ${bghApprovedNames.length} bài ($preview${bghApprovedNames.length > 2 ? '...' : ''})');
    }
    if (tcmApprovedNames.isNotEmpty) {
      final preview = tcmApprovedNames.take(2).join(', ');
      parts.add('Tổ đã duyệt ${tcmApprovedNames.length} bài ($preview${tcmApprovedNames.length > 2 ? '...' : ''}) — đang chờ BGH');
    }
    if (rejectedNames.isNotEmpty) {
      final preview = rejectedNames.take(2).join(', ');
      parts.add('Bị từ chối ${rejectedNames.length} bài ($preview${rejectedNames.length > 2 ? '...' : ''})');
    }
    final title = rejectedNames.isNotEmpty
        ? '❌ Cập nhật duyệt Giáo án: Có bài bị từ chối'
        : (bghApprovedNames.isNotEmpty
            ? '🎉 BGH đã duyệt ${bghApprovedNames.length} giáo án của bạn'
            : '✅ Tổ CM đã duyệt ${tcmApprovedNames.length} giáo án của bạn');
    final body = '${parts.join(' • ')}. Chạm để xem trong Quản lý Giáo án.';
    const androidDetails = AndroidNotificationDetails(
      'dnt_giao_an_approval_update',
      'Cập nhật duyệt Giáo án (Tổ / BGH)',
      channelDescription: 'Thông báo ngay khi Tổ chuyên môn hoặc Ban Giám hiệu duyệt/từ chối giáo án bạn đã tải lên',
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.public,
      autoCancel: true,
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );
    try {
      await _plugin.show(
        8813,
        title,
        body,
        const NotificationDetails(android: androidDetails, iOS: iosDetails),
        payload: 'giao_an',
      );
    } catch (e) {
      debugPrint('showGiaoAnApprovalUpdateNotification warning: $e');
    }
  }

  Future<void> showDiemDanhAutoSubmittedNotification({
    required int submittedCount,
    required String summary,
  }) async {
    if (submittedCount <= 0) return;
    if (!_initialized) {
      await initialize();
    }
    const androidDetails = AndroidNotificationDetails(
      'dnt_diem_danh_auto_submit',
      'Tự động nhập điểm danh lớp',
      channelDescription:
          'Thông báo khi ứng dụng tự động nhập các mục điểm danh đã hẹn trước lên vnEdu',
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.public,
      autoCancel: true,
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );
    try {
      await _plugin.show(
        8814,
        '✅ Đã tự nhập điểm danh ($submittedCount HS)',
        summary.isNotEmpty
            ? summary
            : 'Đã tự động đồng bộ điểm danh hẹn trước lên vnEdu.',
        const NotificationDetails(android: androidDetails, iOS: iosDetails),
        payload: 'diem_danh',
      );
    } catch (e) {
      debugPrint('showDiemDanhAutoSubmittedNotification warning: $e');
    }
  }

  Future<void> showSoKetGvcnPendingNotification({
    required int thang,
    required String lopName,
    required List<String> missingWeekLabels,
    required LessonBellSettings settings,
  }) async {
    if (!settings.soKetGvcnReminderEnabled) return;
    if (await HiddenRemindersService.instance.isHiddenAsync(HiddenRemindersService.kSoKetGvcn)) return;
    if (missingWeekLabels.isEmpty) return;
    if (!_initialized) {
      await initialize();
    }
    final lopPrefix = lopName.trim().isNotEmpty ? 'Lớp ${lopName.trim()} • ' : '';
    final body =
        '$lopPrefix${missingWeekLabels.join(', ')} đã hết tuần nhưng chưa điền Sơ kết. Mở tab Thông báo để tự điền 1 chạm.';
    const androidDetails = AndroidNotificationDetails(
      'dnt_soket_gvcn_reminder',
      'Nhắc điền Sơ kết GVCN cuối tuần',
      channelDescription: 'Thông báo khi hết tuần học mà chưa điền bảng Sơ kết GVCN',
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.public,
      autoCancel: true,
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );
    try {
      await _plugin.show(
        8811,
        '📋 Chưa điền Sơ kết GVCN Tháng $thang',
        body,
        const NotificationDetails(android: androidDetails, iOS: iosDetails),
        payload: 'soket_gvcn',
      );
    } catch (e) {
      debugPrint('showSoKetGvcnPendingNotification warning: $e');
    }
  }

  Future<void> _scheduleNextWeekLbgReminder(
    List<LessonEntry> lessons,
    LessonBellSettings settings,
  ) async {
    if (!settings.lbgNextWeekReminderEnabled || lessons.isEmpty) return;
    if (await HiddenRemindersService.instance.isHiddenAsync(HiddenRemindersService.kNextWeekLbg)) return;
    final now = DateTime.now();
    final totalMin = LessonBellSettings.parseHmToMinutes(
      settings.lbgNextWeekReminderTime,
      8 * 60,
    );
    final hour = totalMin ~/ 60;
    final minute = totalMin % 60;

    // Tìm ngày nhắc gần nhất trong tuần hiện tại hoặc tuần tới
    final today = DateTime(now.year, now.month, now.day);
    int deltaDays = settings.lbgNextWeekReminderWeekday - today.weekday;
    if (deltaDays < 0) deltaDays += 7;
    var targetDate = DateTime(
      today.year,
      today.month,
      today.day + deltaDays,
      hour,
      minute,
    );
    if (!targetDate.isAfter(now)) {
      targetDate = targetDate.add(const Duration(days: 7));
    }

    if (!isNextWeekLbgMissing(lessons, now: targetDate)) return;

    final rangeStr = nextWeekRangeLabel(now: targetDate);
    const title = '📅 Nhắc tạo Lịch báo giảng tuần sau';
    final body =
        'Tuần tới ($rangeStr) chưa có Lịch báo giảng. Chạm để kiểm tra và tạo LBG.';
    final androidDetails = AndroidNotificationDetails(
      'dnt_lbg_next_week_reminder',
      'Nhắc tạo Lịch báo giảng tuần sau',
      channelDescription: 'Nhắc tạo Lịch báo giảng khi tuần tới chưa có dữ liệu',
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.public,
      autoCancel: true,
      timeoutAfter: settings.autoDismissLbgNextWeek ? 20000 : null,
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );
    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    try {
      final tzDate = tz.TZDateTime.from(targetDate, tz.local);
      await _plugin.zonedSchedule(
        6000,
        title,
        body,
        tzDate,
        details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload: 'OPEN_UNSIGNED_ALERTS',
      );
    } catch (_) {
      try {
        final tzDate = tz.TZDateTime.from(targetDate, tz.local);
        await _plugin.zonedSchedule(
          6000,
          title,
          body,
          tzDate,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          payload: 'OPEN_UNSIGNED_ALERTS',
        );
      } catch (e2) {
        debugPrint('Schedule LBG reminder failed: $e2');
      }
    }
  }

  Future<int> rescheduleAll(
    List<LessonEntry> lessons,
    LessonBellSettings settings, {
    List<UnsignedAlertEntry> unsignedAlerts = const [],
  }) async {
    _currentSettings = settings;
    try {
      await initialize();
    } catch (e) {
      debugPrint('Alarm initialize warning: $e');
    }
    try {
      await _plugin.cancelAll();
    } catch (e) {
      debugPrint('Alarm cancelAll warning: $e');
    }
    await BackgroundPermissionService.instance.cancelNativeLessonAlarms();
    _voiceJobs.clear();

    // Always schedule end-of-day unsigned SĐB reminder independently of lesson bells
    await _scheduleEndOfDayUnsignedReminders(unsignedAlerts, settings);
    final alertLessons = settings.filterLessonsForAlerts(lessons);
    await _scheduleNextWeekLbgReminder(alertLessons, settings);

    if (!settings.enabled || lessons.isEmpty) {
      return 0;
    }

    final now = DateTime.now();
    final horizon = now.add(const Duration(days: 14));

    // Group upcoming lessons by date (bỏ qua tiết nghỉ lễ/nghỉ học trên LBG)
    final byDate = <String, List<LessonEntry>>{};
    for (final l in lessons) {
      if (l.lop.trim().isEmpty && l.mon.trim().isEmpty) continue;
      final restCheck = '${l.mon} ${l.tenBai}'.toLowerCase();
      if (RegExp(r'(?:nghỉ\s*(?:lễ|tết|học|dạy|phép|bù)|được\s*nghỉ|tạm\s*nghỉ|ngày\s*nghỉ)').hasMatch(restCheck)) {
        continue;
      }
      final d = _parseDate(l.ngayFull);
      if (d == null) continue;
      if (d.isBefore(DateTime(now.year, now.month, now.day))) continue;
      if (d.isAfter(horizon)) continue;
      byDate.putIfAbsent(l.ngayFull, () => []).add(l);
    }

    int scheduledCount = 0;
    int notifId = 1000;
    final details = _buildDetails(settings);

    for (final entry in byDate.entries) {
      final date = _parseDate(entry.key);
      if (date == null) continue;
      final dayLessons = entry.value;
      final alarmKeys = getAlarmLessonKeys(dayLessons, settings);

      for (final l in dayLessons) {
        if (!alarmKeys.contains(l.uniqueKey)) continue;
        final tietNum = _parseTietNum(l.tietTkb);
        final range = settings.computePeriodTime(l.buoi, tietNum);
        final lessonStart = DateTime(
          date.year,
          date.month,
          date.day,
          range.startMinutes ~/ 60,
          range.startMinutes % 60,
        );
        final triggerAt =
            lessonStart.subtract(Duration(minutes: settings.leadMinutes));
        if (!triggerAt.isAfter(now)) continue;

        final voiceText = settings.buildVoiceMessage(
          tietNum: tietNum,
          lop: l.lop,
          mon: l.mon,
        );

        _voiceJobs.add(_ScheduledVoiceJob(
          key: '${l.uniqueKey}_${triggerAt.millisecondsSinceEpoch}',
          triggerAt: triggerAt,
          voiceText: voiceText,
        ));

        final notifTitle = settings.buildNotificationTitle(
          tietNum: tietNum,
          lop: l.lop,
        );
        final notifBody = settings.buildNotificationBody(
          range: range,
          mon: l.mon,
          buoiLabel: l.buoiLabel,
        );

        if (BackgroundPermissionService.instance.isAndroid) {
          await BackgroundPermissionService.instance.scheduleNativeLessonAlarm(
            id: notifId++,
            triggerAt: triggerAt,
            title: notifTitle,
            body: notifBody,
            voiceText: voiceText,
            alertMode: settings.alertMode,
            volumePercent: settings.alarmVolumePercent,
            showNotification: settings.showPhoneNotification,
            autoDismiss: settings.autoDismissLessonAlarm,
          );
          scheduledCount++;
          continue;
        }
        try {
          final tzDate = tz.TZDateTime.from(triggerAt, tz.local);
          await _plugin.zonedSchedule(
            notifId++,
            notifTitle,
            notifBody,
            tzDate,
            details,
            androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
            uiLocalNotificationDateInterpretation:
                UILocalNotificationDateInterpretation.absoluteTime,
            payload: voiceText,
          );
          scheduledCount++;
        } catch (e) {
          // Fallback to inexact if exact alarm permission is denied
          try {
            final tzDate = tz.TZDateTime.from(triggerAt, tz.local);
            await _plugin.zonedSchedule(
              notifId++,
              notifTitle,
              notifBody,
              tzDate,
              details,
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
              uiLocalNotificationDateInterpretation:
                  UILocalNotificationDateInterpretation.absoluteTime,
              payload: voiceText,
            );
            scheduledCount++;
          } catch (e2) {
            debugPrint('Schedule alarm failed: $e2');
          }
        }
      }
    }
    return scheduledCount;
  }

  Future<void> showAutoSignSdbCompletedNotification({
    required String weekLabel,
    required String summary,
  }) async {
    final settings = await loadSettings();
    if (!settings.autoSignSdbNotificationEnabled) return;
    if (!_initialized) {
      await initialize();
    }
    final weekSuffix = weekLabel.trim().isNotEmpty ? ' (Tuần ${weekLabel.trim()})' : '';
    final title = '✅ Đã ký Sổ đầu bài tự động$weekSuffix';
    final body = summary.trim().isNotEmpty
        ? 'Đã ký ${summary.trim()}'
        : 'Đã hoàn tất ký Sổ đầu bài tự động.';
    final androidDetails = AndroidNotificationDetails(
      'dnt_auto_sign_sdb_done',
      'Thông báo sau khi ký SĐB tự động',
      channelDescription: 'Hiển thị thông báo ngay sau khi ứng dụng tự động ký xong Sổ đầu bài',
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.public,
      autoCancel: true,
      timeoutAfter: settings.autoDismissAutoSignSdb ? 20000 : null,
      styleInformation: BigTextStyleInformation(
        body,
        contentTitle: title,
        summaryText: 'VnEdu Tools - DNT',
      ),
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );
    try {
      await _plugin.show(
        7000,
        title,
        body,
        NotificationDetails(android: androidDetails, iOS: iosDetails),
        payload: 'OPEN_UNSIGNED_ALERTS',
      );
    } catch (e) {
      debugPrint('Auto-sign SDB notification failed: $e');
    }
  }

  static const int liveLessonNotificationId = 8900;

  /// Đồng bộ thông báo tiết đang dạy / sắp tới trên thanh thông báo & màn hình khóa
  /// (hỗ trợ kéo/ấn mũi tên để xổ ra TKB cả ngày và tự cập nhật theo giờ tiết ở nền).
  Future<void> syncLiveLessonNotification({
    required List<LessonEntry> lessons,
    required LessonBellSettings settings,
    List<UnsignedAlertEntry> unsignedAlerts = const [],
  }) async {
    if (!_initialized) {
      await initialize();
    }
    final mode = settings.liveLessonDisplayMode;
    if (mode == 'off' || !settings.lockScreenLiveLessonPinned || lessons.isEmpty) {
      if (BackgroundPermissionService.instance.isAndroid) {
        await BackgroundPermissionService.instance.syncLiveLessonNotification(
          enabled: false,
          scheduleJson: '[]',
          displayMode: 'off',
        );
      } else {
        try {
          await _plugin.cancel(liveLessonNotificationId);
        } catch (_) {}
      }
      return;
    }

    final now = DateTime.now();
    final minDate = DateTime(now.year, now.month, now.day)
        .subtract(const Duration(days: 1));
    final maxDate =
        DateTime(now.year, now.month, now.day).add(const Duration(days: 14));

    DateTime? parseVnDate(String raw) {
      final m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(raw.trim());
      if (m == null) return null;
      return DateTime(
        int.parse(m.group(3)!),
        int.parse(m.group(2)!),
        int.parse(m.group(1)!),
      );
    }

    final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59);
    bool isUnsignedLesson(LessonEntry l) {
      final wNum = int.tryParse(l.weekKey.replaceAll(RegExp(r'\D'), '')) ?? -1;
      final lLop = l.lop.trim().toUpperCase();
      final lMon = OfflineCacheService.normalizeVn(l.mon);
      for (final a in unsignedAlerts) {
        if (wNum > 0 && a.tuan != wNum) continue;
        if (a.thuNum > 0 && l.thuNum > 0 && a.thuNum != l.thuNum) continue;
        final aLops = a.lop
            .split(RegExp(r'[,;]'))
            .map((e) => e.trim().toUpperCase())
            .where((e) => e.isNotEmpty)
            .toList();
        if (aLops.isNotEmpty && !aLops.contains(lLop)) continue;
        final aMon = OfflineCacheService.normalizeVn(a.mon);
        if (lMon == aMon || lMon.contains(aMon) || aMon.contains(lMon)) {
          return true;
        }
      }
      return false;
    }

    final payloadItems = <Map<String, dynamic>>[];
    for (final l in lessons) {
      final dStr = l.ngayFull.trim();
      final d = dStr.isNotEmpty ? parseVnDate(dStr) : null;
      if (d != null && (d.isBefore(minDate) || d.isAfter(maxDate))) {
        continue;
      }
      final tietNum =
          int.tryParse(l.tietTkb.replaceAll(RegExp(r'\D'), '')) ?? 1;
      final range = settings.computePeriodTime(l.buoi, tietNum);
      final isHoliday = l.trangThai == 1 || l.trangThai == 2 || l.trangThai == 3;
      final isFutureDay = d != null && d.isAfter(todayEnd);
      final daKy = !isHoliday && !isFutureDay && !isUnsignedLesson(l);
      payloadItems.add({
        'date': dStr,
        'thuNum': l.thuNum,
        'thuLabel': l.thu.trim(),
        'buoi': l.buoi,
        'tiet': tietNum,
        'startMin': range.startMinutes,
        'endMin': range.endMinutes,
        'startLabel': range.startLabel,
        'endLabel': range.endLabel,
        'lop': l.lop.trim(),
        'mon': l.mon.trim(),
        'ppct': l.ppctRaw.trim(),
        'tenBai': l.tenBai.trim(),
        'ghiChu': l.ghiChu.trim(),
        'daKy': daKy,
      });
    }

    if (BackgroundPermissionService.instance.isAndroid) {
      await BackgroundPermissionService.instance.syncLiveLessonNotification(
        enabled: true,
        scheduleJson: jsonEncode(payloadItems),
        displayMode: mode,
      );
    }
  }

  static const int lockScreenTodoNotificationId = 8899;

  /// Ghim hoặc gỡ thông báo tóm tắt "Việc cần làm" trên màn hình khóa (im lặng, không rung/chuông).
  Future<void> syncLockScreenTodoNotification({
    required OfflineDashboardData data,
    required LessonBellSettings settings,
    required bool hasAccount,
  }) async {
    if (!_initialized) {
      await initialize();
    }
    if (!settings.lockScreenTodoPinned) {
      try {
        await _plugin.cancel(lockScreenTodoNotificationId);
      } catch (_) {}
      return;
    }

    await HiddenRemindersService.instance.load();
    final hidden = HiddenRemindersService.instance;
    final finishedUnsigned = filterFinishedUnsignedAlerts(
      data.unsignedAlerts,
      settings,
    )
        .where((a) => !hidden.isHidden(
              HiddenRemindersService.unsignedSdbKey(a.tuan, a.ngay, a.tiet, a.lop),
            ))
        .toList();
    final needNextWeekLbg = shouldShowNextWeekLbgReminder(
          data.lessons,
          settings,
        ) &&
        !hidden.isHidden(HiddenRemindersService.kNextWeekLbg);
    final kySoTotal = data.kySoGvbmPendingCount +
        data.kySoGvcnReadyCount +
        data.kySoBghPendingCount;
    final showKySo = settings.kySoSdbReminderEnabled &&
        kySoTotal > 0 &&
        !hidden.isHidden(HiddenRemindersService.kKySoSdb);
    final showSoKet = settings.soKetGvcnReminderEnabled &&
        data.soKetMissingWeekLabels.isNotEmpty &&
        !hidden.isHidden(HiddenRemindersService.kSoKetGvcn);
    final rawPpct = countFilteredPpctIssues(
      data.lessons,
      data.ppctIssueCount,
      settings,
    );
    final ppctIssues = hidden.isHidden(HiddenRemindersService.kPpctIssues)
        ? 0
        : (rawPpct > 0 ? rawPpct : data.ppctIssueCount);
    final showNoAccount = !hasAccount && !hidden.isHidden(HiddenRemindersService.kNoAccount);
    final showLbgTransfer = data.lbgMissingTransferWeeks.isNotEmpty &&
        !hidden.isHidden(HiddenRemindersService.kLbgTransfer);
    final showGiaoAnUnsigned = data.giaoAnUnsignedGvCount > 0 &&
        !hidden.isHidden(HiddenRemindersService.kGiaoAnUnsigned);
    final showGiaoAnPendingReview = data.giaoAnPendingReviewCount > 0 &&
        !hidden.isHidden(HiddenRemindersService.kGiaoAnPendingReview);
    final showGiaoAnRejected = data.giaoAnRejectedCount > 0 &&
        !hidden.isHidden(HiddenRemindersService.kGiaoAnRejected);

    final lines = <String>[];
    if (showNoAccount) {
      lines.add('• Chưa đăng nhập tài khoản vnEdu');
    }
    if (finishedUnsigned.isNotEmpty) {
      final sample = finishedUnsigned
          .take(2)
          .map((e) => '${e.lop} T${e.tiet}')
          .join(', ');
      lines.add(
        '• ${finishedUnsigned.length} tiết chưa ký SĐB${sample.isNotEmpty ? ' ($sample${finishedUnsigned.length > 2 ? '...' : ''})' : ''}',
      );
    }
    if (showLbgTransfer) {
      final wks = data.lbgMissingTransferWeeks;
      final wksTxt = wks.length > 4
          ? 'Tuần ${wks.first}–${wks.last} (${wks.length} tuần)'
          : 'Tuần ${wks.join(', ')}';
      lines.add('• Chưa kết chuyển LBG đã duyệt: $wksTxt');
    }
    if (showKySo) {
      lines.add('• $kySoTotal tệp SĐB điện tử chờ ký số SmartCA');
    }
    if (showGiaoAnUnsigned) {
      lines.add('• ${data.giaoAnUnsignedGvCount} giáo án của tôi chưa ký số');
    }
    if (showGiaoAnPendingReview) {
      lines.add('• ${data.giaoAnPendingReviewCount} giáo án Tổ BM chờ duyệt');
    }
    if (showGiaoAnRejected) {
      lines.add('• ${data.giaoAnRejectedCount} giáo án bị từ chối cần sửa');
    }
    if (showSoKet) {
      lines.add(
        '• Chưa điền Sơ kết GVCN Tháng ${data.soKetMonth} (${data.soKetMissingWeekLabels.join(', ')})',
      );
    }
    if (needNextWeekLbg) {
      lines.add('• Tuần tới chưa có Lịch báo giảng');
    }
    if (ppctIssues > 0) {
      lines.add('• $ppctIssues lỗi PPCT trong Lịch báo giảng');
    }

    if (lines.isEmpty) {
      try {
        await _plugin.cancel(lockScreenTodoNotificationId);
      } catch (_) {}
      return;
    }

    final totalCount = (showNoAccount ? 1 : 0) +
        (showKySo ? 1 : 0) +
        (showGiaoAnUnsigned ? 1 : 0) +
        (showGiaoAnPendingReview ? 1 : 0) +
        (showGiaoAnRejected ? 1 : 0) +
        (showSoKet ? 1 : 0) +
        (needNextWeekLbg ? 1 : 0) +
        (ppctIssues > 0 ? 1 : 0) +
        (showLbgTransfer ? 1 : 0) +
        finishedUnsigned.length;
    final title = '📌 VnEdu: $totalCount việc cần làm';
    final body = lines.join('\n');

    final androidDetails = AndroidNotificationDetails(
      'dnt_lockscreen_todo_v1',
      'Việc cần làm trên màn hình khóa',
      channelDescription: 'Hiển thị tóm tắt các việc cần làm từ tab Thông báo ngay trên màn hình khóa',
      importance: Importance.high,
      priority: Priority.high,
      playSound: false,
      enableVibration: false,
      onlyAlertOnce: true,
      ongoing: false,
      autoCancel: false,
      visibility: NotificationVisibility.public,
      styleInformation: InboxStyleInformation(
        lines,
        contentTitle: title,
        summaryText: 'Chạm để mở tab Thông báo',
      ),
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: false,
      presentBadge: true,
      presentSound: false,
    );
    try {
      await _plugin.show(
        lockScreenTodoNotificationId,
        title,
        body,
        NotificationDetails(android: androidDetails, iOS: iosDetails),
        payload: 'OPEN_UNSIGNED_ALERTS',
      );
    } catch (e) {
      debugPrint('syncLockScreenTodoNotification warning: $e');
    }
  }

  Future<void> testAlarmIn5Seconds(LessonBellSettings settings) async {
    _currentSettings = settings;
    await requestPermissions();
    final triggerAt = DateTime.now().add(const Duration(seconds: 5));
    final sampleRange = settings.computePeriodTime('1', 1);
    final testTitle = settings.buildNotificationTitle(tietNum: 1, lop: '7A1');
    final testBody = settings.buildNotificationBody(
      range: sampleRange,
      mon: 'Tin học',
      buoiLabel: 'Sáng',
    );
    final voiceText = settings.buildVoiceMessage(
      tietNum: 1,
      lop: '7A1',
      mon: 'Tin học',
    );

    _voiceJobs.add(_ScheduledVoiceJob(
      key: 'test_${triggerAt.millisecondsSinceEpoch}',
      triggerAt: triggerAt,
      voiceText: voiceText,
    ));

    if (BackgroundPermissionService.instance.isAndroid) {
      await BackgroundPermissionService.instance.scheduleNativeLessonAlarm(
        id: 9999,
        triggerAt: triggerAt,
        title: testTitle,
        body: testBody,
        voiceText: voiceText,
        alertMode: settings.alertMode,
        volumePercent: settings.alarmVolumePercent,
        showNotification: settings.showPhoneNotification,
        autoDismiss: settings.autoDismissLessonAlarm,
      );
      return;
    }
    try {
      final tzDate = tz.TZDateTime.from(triggerAt, tz.local);
      await _plugin.zonedSchedule(
        9999,
        testTitle,
        testBody,
        tzDate,
        _buildDetails(settings),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload: voiceText,
      );
    } catch (_) {
      try {
        await _plugin.show(
          9999,
          '🔔 Chuẩn bị vào tiết 1 • Lớp 7A',
          'Thử chuông báo thức • VnEdu Tools - DNT',
          _buildDetails(settings),
          payload: voiceText,
        );
      } catch (e) {
        debugPrint('Test notification fallback warning: $e');
      }
    }
    Future.delayed(const Duration(seconds: 5), () {
      BackgroundPermissionService.instance.vibrateAlarm();
      if (_shouldSpeak(settings) &&
          !_spokenKeys.contains('test_${triggerAt.millisecondsSinceEpoch}')) {
        _spokenKeys.add('test_${triggerAt.millisecondsSinceEpoch}');
        speakVietnamese(voiceText);
      }
    });
    if (settings.autoDismissLessonAlarm) {
      Future.delayed(const Duration(seconds: 25), () {
        _plugin.cancel(9999).catchError((_) {});
      });
    }
  }

  void _startForegroundVoiceWatcher() {
    _foregroundTimer?.cancel();
    _foregroundTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_currentSettings.enabled || BackgroundPermissionService.instance.isAndroid) return;
      final now = DateTime.now();
      for (final job in _voiceJobs) {
        if (_spokenKeys.contains(job.key)) continue;
        final diff = now.difference(job.triggerAt).inSeconds;
        if (diff >= 0 && diff <= 20) {
          _spokenKeys.add(job.key);
          BackgroundPermissionService.instance.vibrateAlarm();
          if (_shouldSpeak(_currentSettings)) {
            speakVietnamese(job.voiceText);
          }
        }
      }
    });
  }
}
