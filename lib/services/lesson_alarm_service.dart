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
import 'offline_cache_service.dart';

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
    this.alertMode = 'sound_vibrate_tts',
    this.ringtoneStyle = 'alarm',
    this.speakVietnamese = true,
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
      leadMinutes: parseInt(json['leadMinutes'], 5).clamp(0, 30),
      onlyFirstAndGapped: json['onlyFirstAndGapped'] != false,
      alertMode: (json['alertMode'] ?? 'sound_vibrate_tts').toString(),
      ringtoneStyle: (json['ringtoneStyle'] ?? 'alarm').toString(),
      speakVietnamese: json['speakVietnamese'] != false,
    );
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

  String buildVoiceMessage({
    required int tietNum,
    required String lop,
    String mon = '',
  }) {
    final lopClean = lop.trim().isNotEmpty ? lop.trim() : 'lớp học';
    final monClean = mon.trim();
    if (monClean.isNotEmpty) {
      return 'Chuẩn bị vào tiết $tietNum, môn $monClean, tại lớp $lopClean';
    }
    return 'Chuẩn bị vào tiết $tietNum, tại lớp $lopClean';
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
          if (payload.isNotEmpty && _shouldSpeak(_currentSettings)) {
            speakVietnamese(payload);
          }
        },
      );
    } catch (e) {
      debugPrint('Notification plugin init warning: $e');
    }

    try {
      await _tts.setLanguage('vi-VN');
      await _tts.setSpeechRate(0.48);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
    } catch (e) {
      debugPrint('TTS init warning: $e');
    }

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
    if (!s.speakVietnamese) return false;
    return s.alertMode == 'sound_vibrate_tts' || s.alertMode == 'tts_only';
  }

  Future<void> speakVietnamese(String text) async {
    if (text.trim().isEmpty) return;
    await initialize();
    try {
      await _tts.stop();
      await _tts.setLanguage('vi-VN');
      await _tts.setSpeechRate(0.48);
      await _tts.speak(text);
    } catch (e) {
      debugPrint('TTS speak error: $e');
    }
  }

  Future<void> speakSample(LessonBellSettings settings) async {
    final msg = settings.buildVoiceMessage(tietNum: 1, lop: '7A', mon: 'Tin học');
    await speakVietnamese(msg);
  }

  NotificationDetails _buildDetails(LessonBellSettings s) {
    final wantSound = s.alertMode != 'vibrate_only' &&
        s.alertMode != 'tts_only' &&
        s.ringtoneStyle != 'silent';
    final wantVibrate = s.alertMode != 'tts_only';
    final isAlarm = s.ringtoneStyle == 'alarm';

    final channelId =
        'dnt_lesson_${s.alertMode}_${s.ringtoneStyle}';
    final channelName = isAlarm
        ? 'Báo thức tiết dạy (Chuông báo thức)'
        : 'Nhắc tiết dạy vnEdu';

    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: 'Nhắc lịch vào lớp theo Thời khóa biểu vnEdu',
      importance: Importance.max,
      priority: Priority.max,
      playSound: wantSound,
      enableVibration: wantVibrate,
      vibrationPattern: wantVibrate
          ? Int64List.fromList([0, 500, 250, 500, 250, 700])
          : null,
      audioAttributesUsage: isAlarm
          ? AudioAttributesUsage.alarm
          : AudioAttributesUsage.notification,
      category: AndroidNotificationCategory.alarm,
      fullScreenIntent: isAlarm,
    );

    final iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: wantSound,
      interruptionLevel:
          isAlarm ? InterruptionLevel.timeSensitive : InterruptionLevel.active,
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

  Future<int> rescheduleAll(
    List<LessonEntry> lessons,
    LessonBellSettings settings,
  ) async {
    _currentSettings = settings;
    await initialize();
    await _plugin.cancelAll();
    _voiceJobs.clear();

    if (!settings.enabled || lessons.isEmpty) {
      return 0;
    }

    final now = DateTime.now();
    final horizon = now.add(const Duration(days: 14));

    // Group upcoming lessons by date
    final byDate = <String, List<LessonEntry>>{};
    for (final l in lessons) {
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

        try {
          final tzDate = tz.TZDateTime.from(triggerAt, tz.local);
          await _plugin.zonedSchedule(
            notifId++,
            '🔔 Chuẩn bị vào tiết $tietNum • Lớp ${l.lop}',
            '${range.rangeLabel} • ${l.mon} (${l.buoiLabel})',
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
              '🔔 Chuẩn bị vào tiết $tietNum • Lớp ${l.lop}',
              '${range.rangeLabel} • ${l.mon} (${l.buoiLabel})',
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

  Future<void> testAlarmIn5Seconds(LessonBellSettings settings) async {
    _currentSettings = settings;
    await requestPermissions();
    final triggerAt = DateTime.now().add(const Duration(seconds: 5));
    final voiceText = settings.buildVoiceMessage(
      tietNum: 1,
      lop: '7A',
      mon: 'Tin học',
    );

    _voiceJobs.add(_ScheduledVoiceJob(
      key: 'test_${triggerAt.millisecondsSinceEpoch}',
      triggerAt: triggerAt,
      voiceText: voiceText,
    ));

    try {
      final tzDate = tz.TZDateTime.from(triggerAt, tz.local);
      await _plugin.zonedSchedule(
        9999,
        '🔔 Chuẩn bị vào tiết 1 • Lớp 7A',
        'Thử chuông báo thức • VnEdu Tools - DNT',
        tzDate,
        _buildDetails(settings),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload: voiceText,
      );
    } catch (_) {
      await _plugin.show(
        9999,
        '🔔 Chuẩn bị vào tiết 1 • Lớp 7A',
        'Thử chuông báo thức • VnEdu Tools - DNT',
        _buildDetails(settings),
        payload: voiceText,
      );
    }
  }

  void _startForegroundVoiceWatcher() {
    _foregroundTimer?.cancel();
    _foregroundTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_currentSettings.enabled || !_shouldSpeak(_currentSettings)) return;
      final now = DateTime.now();
      for (final job in _voiceJobs) {
        if (_spokenKeys.contains(job.key)) continue;
        final diff = now.difference(job.triggerAt).inSeconds;
        if (diff >= 0 && diff <= 20) {
          _spokenKeys.add(job.key);
          speakVietnamese(job.voiceText);
        }
      }
    });
  }
}
