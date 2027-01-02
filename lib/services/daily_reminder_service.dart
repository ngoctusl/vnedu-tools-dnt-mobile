import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'background_permission_service.dart';
import 'auto_activity_log_service.dart';
import 'lesson_alarm_service.dart';
import 'offline_cache_service.dart';

class CustomDailyReminder {
  final String id;
  final String title;
  final String timeHm; // HH:mm
  final List<int> weekdays; // 1=T2..7=CN
  final bool enabled;

  const CustomDailyReminder({
    required this.id,
    required this.title,
    required this.timeHm,
    this.weekdays = const [1, 2, 3, 4, 5, 6],
    this.enabled = true,
  });

  CustomDailyReminder copyWith({
    String? id,
    String? title,
    String? timeHm,
    List<int>? weekdays,
    bool? enabled,
  }) {
    return CustomDailyReminder(
      id: id ?? this.id,
      title: title ?? this.title,
      timeHm: timeHm ?? this.timeHm,
      weekdays: weekdays ?? this.weekdays,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'timeHm': timeHm,
        'weekdays': weekdays,
        'enabled': enabled,
      };

  factory CustomDailyReminder.fromJson(Map<String, dynamic> m) {
    final rawDays = m['weekdays'];
    final days = rawDays is List
        ? rawDays
            .map((e) => int.tryParse('$e') ?? 0)
            .where((d) => d >= 1 && d <= 7)
            .toList()
        : <int>[1, 2, 3, 4, 5, 6];
    return CustomDailyReminder(
      id: (m['id'] ?? '').toString(),
      title: (m['title'] ?? '').toString(),
      timeHm: (m['timeHm'] ?? '07:00').toString(),
      weekdays: days.isEmpty ? const [1, 2, 3, 4, 5, 6] : days,
      enabled: m['enabled'] != false,
    );
  }
}

class DailyReminderSettings {
  static const String storageKey = 'dnt_daily_reminder_settings_v1';

  final bool enabled;
  // 1. Nhắc chuẩn bị đi trường theo TKB
  final bool remindBeforeTeaching;
  final int teachLeadMinutes; // 15, 20, 30, 45, 60
  final bool remindMorningSession;
  final bool remindAfternoonSession;
  final bool remindOnlyFirstPerSession;

  // 2. Nhắc lên chủ nhiệm trông lớp / truy bài
  final bool remindHomeroom;
  final String homeroomClassOverride;
  final bool homeroomMorningEnabled;
  final String homeroomMorningTime; // HH:mm
  final bool homeroomAfternoonEnabled;
  final String homeroomAfternoonTime; // HH:mm
  final List<int> homeroomWeekdays; // 1=T2..7=CN

  // 3. Nhắc đi nhắc lại cho tới khi quá giờ hoặc giáo viên bấm Đã nhận
  final bool repeatUntilAck;
  final int repeatIntervalMinutes; // 1..60 phút (có thể nhập tuỳ ý)
  final int repeatMaxCount; // giữ tương thích ngược
  final int alertsPerMilestone; // số lần nhắc mỗi mốc (1..10)
  final String alertMode; // sound_vibrate, tts_vibrate, vibrate_only
  final int volumePercent; // 0..500

  // 4. Nhắc việc hàng ngày tuỳ chỉnh
  final List<CustomDailyReminder> customReminders;

  const DailyReminderSettings({
    this.enabled = false,
    this.remindBeforeTeaching = true,
    this.teachLeadMinutes = 30,
    this.remindMorningSession = true,
    this.remindAfternoonSession = true,
    this.remindOnlyFirstPerSession = true,
    this.remindHomeroom = true,
    this.homeroomClassOverride = '',
    this.homeroomMorningEnabled = true,
    this.homeroomMorningTime = '06:30',
    this.homeroomAfternoonEnabled = false,
    this.homeroomAfternoonTime = '13:15',
    this.homeroomWeekdays = const [1, 2, 3, 4, 5, 6],
    this.repeatUntilAck = true,
    this.repeatIntervalMinutes = 3,
    this.repeatMaxCount = 10,
    this.alertsPerMilestone = 1,
    this.alertMode = 'sound_vibrate',
    this.volumePercent = 100,
    this.customReminders = const [],
  });

  DailyReminderSettings copyWith({
    bool? enabled,
    bool? remindBeforeTeaching,
    int? teachLeadMinutes,
    bool? remindMorningSession,
    bool? remindAfternoonSession,
    bool? remindOnlyFirstPerSession,
    bool? remindHomeroom,
    String? homeroomClassOverride,
    bool? homeroomMorningEnabled,
    String? homeroomMorningTime,
    bool? homeroomAfternoonEnabled,
    String? homeroomAfternoonTime,
    List<int>? homeroomWeekdays,
    bool? repeatUntilAck,
    int? repeatIntervalMinutes,
    int? repeatMaxCount,
    int? alertsPerMilestone,
    String? alertMode,
    int? volumePercent,
    List<CustomDailyReminder>? customReminders,
  }) {
    return DailyReminderSettings(
      enabled: enabled ?? this.enabled,
      remindBeforeTeaching: remindBeforeTeaching ?? this.remindBeforeTeaching,
      teachLeadMinutes: teachLeadMinutes ?? this.teachLeadMinutes,
      remindMorningSession: remindMorningSession ?? this.remindMorningSession,
      remindAfternoonSession:
          remindAfternoonSession ?? this.remindAfternoonSession,
      remindOnlyFirstPerSession:
          remindOnlyFirstPerSession ?? this.remindOnlyFirstPerSession,
      remindHomeroom: remindHomeroom ?? this.remindHomeroom,
      homeroomClassOverride:
          homeroomClassOverride ?? this.homeroomClassOverride,
      homeroomMorningEnabled:
          homeroomMorningEnabled ?? this.homeroomMorningEnabled,
      homeroomMorningTime: homeroomMorningTime ?? this.homeroomMorningTime,
      homeroomAfternoonEnabled:
          homeroomAfternoonEnabled ?? this.homeroomAfternoonEnabled,
      homeroomAfternoonTime:
          homeroomAfternoonTime ?? this.homeroomAfternoonTime,
      homeroomWeekdays: homeroomWeekdays ?? this.homeroomWeekdays,
      repeatUntilAck: repeatUntilAck ?? this.repeatUntilAck,
      repeatIntervalMinutes:
          (repeatIntervalMinutes ?? this.repeatIntervalMinutes).clamp(1, 60),
      repeatMaxCount: repeatMaxCount ?? this.repeatMaxCount,
      alertsPerMilestone:
          (alertsPerMilestone ?? this.alertsPerMilestone).clamp(1, 10),
      alertMode: alertMode ?? this.alertMode,
      volumePercent: (volumePercent ?? this.volumePercent).clamp(0, 500),
      customReminders: customReminders ?? this.customReminders,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'remindBeforeTeaching': remindBeforeTeaching,
        'teachLeadMinutes': teachLeadMinutes,
        'remindMorningSession': remindMorningSession,
        'remindAfternoonSession': remindAfternoonSession,
        'remindOnlyFirstPerSession': remindOnlyFirstPerSession,
        'remindHomeroom': remindHomeroom,
        'homeroomClassOverride': homeroomClassOverride,
        'homeroomMorningEnabled': homeroomMorningEnabled,
        'homeroomMorningTime': homeroomMorningTime,
        'homeroomAfternoonEnabled': homeroomAfternoonEnabled,
        'homeroomAfternoonTime': homeroomAfternoonTime,
        'homeroomWeekdays': homeroomWeekdays,
        'repeatUntilAck': repeatUntilAck,
        'repeatIntervalMinutes': repeatIntervalMinutes,
        'repeatMaxCount': repeatMaxCount,
        'alertsPerMilestone': alertsPerMilestone,
        'alertMode': alertMode,
        'volumePercent': volumePercent,
        'customReminders': customReminders.map((e) => e.toJson()).toList(),
      };

  factory DailyReminderSettings.fromJson(Map<String, dynamic> m) {
    final rawDays = m['homeroomWeekdays'];
    final days = rawDays is List
        ? rawDays
            .map((e) => int.tryParse('$e') ?? 0)
            .where((d) => d >= 1 && d <= 7)
            .toList()
        : <int>[1, 2, 3, 4, 5, 6];
    final rawCustom = m['customReminders'];
    final customs = rawCustom is List
        ? rawCustom
            .whereType<Map>()
            .map((e) =>
                CustomDailyReminder.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <CustomDailyReminder>[];
    return DailyReminderSettings(
      enabled: m['enabled'] == true,
      remindBeforeTeaching: m['remindBeforeTeaching'] != false,
      teachLeadMinutes:
          ((m['teachLeadMinutes'] as num?)?.toInt() ?? 30).clamp(5, 120),
      remindMorningSession: m['remindMorningSession'] != false,
      remindAfternoonSession: m['remindAfternoonSession'] != false,
      remindOnlyFirstPerSession: m['remindOnlyFirstPerSession'] != false,
      remindHomeroom: m['remindHomeroom'] != false,
      homeroomClassOverride: (m['homeroomClassOverride'] ?? '').toString(),
      homeroomMorningEnabled: m['homeroomMorningEnabled'] != false,
      homeroomMorningTime: (m['homeroomMorningTime'] ?? '06:30').toString(),
      homeroomAfternoonEnabled: m['homeroomAfternoonEnabled'] == true,
      homeroomAfternoonTime: (m['homeroomAfternoonTime'] ?? '13:15').toString(),
      homeroomWeekdays: days.isEmpty ? const [1, 2, 3, 4, 5, 6] : days,
      repeatUntilAck: m['repeatUntilAck'] != false,
      repeatIntervalMinutes:
          ((m['repeatIntervalMinutes'] as num?)?.toInt() ?? 3).clamp(1, 60),
      repeatMaxCount:
          ((m['repeatMaxCount'] as num?)?.toInt() ?? 10).clamp(1, 25),
      alertsPerMilestone:
          ((m['alertsPerMilestone'] as num?)?.toInt() ?? 1).clamp(1, 10),
      alertMode: (m['alertMode'] ?? 'sound_vibrate').toString(),
      volumePercent:
          ((m['volumePercent'] as num?)?.toInt() ?? 100).clamp(0, 500),
      customReminders: customs,
    );
  }
}

class UpcomingDailyReminder {
  final int id;
  final DateTime triggerAt;
  final DateTime? deadlineAt;
  final String category; // teaching, homeroom, custom
  final String title;
  final String body;
  final String voiceText;

  const UpcomingDailyReminder({
    required this.id,
    required this.triggerAt,
    this.deadlineAt,
    required this.category,
    required this.title,
    required this.body,
    required this.voiceText,
  });
}

class DailyReminderService {
  DailyReminderService._();
  static final DailyReminderService instance = DailyReminderService._();

  static const int minAlarmId = 80000;
  static const int maxAlarmId = 89999;

  Future<DailyReminderSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(DailyReminderSettings.storageKey);
    if (raw == null || raw.trim().isEmpty) {
      return const DailyReminderSettings();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return DailyReminderSettings.fromJson(
            Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return const DailyReminderSettings();
  }

  Future<void> saveSettings(DailyReminderSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      DailyReminderSettings.storageKey,
      jsonEncode(settings.toJson()),
    );
  }

  DateTime? _parseNgayFull(String raw) {
    final m = RegExp(r'^(\d{1,2})\/(\d{1,2})\/(\d{4})$').firstMatch(raw.trim());
    if (m == null) return null;
    final d = int.tryParse(m.group(1)!) ?? 0;
    final mo = int.tryParse(m.group(2)!) ?? 0;
    final y = int.tryParse(m.group(3)!) ?? 0;
    if (d < 1 || d > 31 || mo < 1 || mo > 12 || y < 2020) return null;
    return DateTime(y, mo, d);
  }

  int _parseTietNum(String raw) {
    final m = RegExp(r'\d+').firstMatch(raw);
    return int.tryParse(m?.group(0) ?? '') ?? 0;
  }

  bool _isRestOrEmptyLesson(LessonEntry les) {
    final lop = les.lop.trim();
    final mon = les.mon.trim();
    final bai = les.tenBai.trim();
    if (lop.isEmpty && mon.isEmpty) return true;
    final combined = '$mon $bai'.toLowerCase();
    if (RegExp(r'(?:nghỉ\s*(?:lễ|tết|học|dạy|phép|bù)|được\s*nghỉ|tạm\s*nghỉ|ngày\s*nghỉ)').hasMatch(combined)) {
      return true;
    }
    return false;
  }

  String _dateKeyOf(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  List<UpcomingDailyReminder> computeUpcomingReminders({
    required DailyReminderSettings settings,
    required LessonBellSettings bellSettings,
    required OfflineDashboardData data,
    DateTime? now,
    int horizonDays = 7,
  }) {
    final refNow = now ?? DateTime.now();
    final list = <UpcomingDailyReminder>[];
    int nextId = minAlarmId + 10;

    final hrClass = settings.homeroomClassOverride.trim().isNotEmpty
        ? settings.homeroomClassOverride.trim()
        : data.soKetLopName.trim();

    // Xác định các ngày và buổi (Sáng/Chiều) thực sự có lịch dạy trên LBG (bỏ qua ngày/tiết nghỉ)
    final todayStart = DateTime(refNow.year, refNow.month, refNow.day);
    final horizonEnd = todayStart.add(Duration(days: horizonDays + 1));
    final activeLbgDates = <String>{};
    final activeLbgDateSessions = <String>{};
    for (final les in data.lessons) {
      if (_isRestOrEmptyLesson(les)) continue;
      final d = _parseNgayFull(les.ngayFull);
      if (d == null) continue;
      if (d.isBefore(todayStart) || !d.isBefore(horizonEnd)) continue;
      final dKey = _dateKeyOf(d);
      final buoi = les.buoi == '2' ? '2' : '1';
      activeLbgDates.add(dKey);
      activeLbgDateSessions.add('${dKey}_$buoi');
    }

    // 1. Nhắc chuẩn bị đi trường theo TKB/LBG thực tế
    if (settings.remindBeforeTeaching && data.lessons.isNotEmpty) {
      // Group lessons by date (yyyy-mm-dd) and session ('1' = Sáng, '2' = Chiều)
      final byDateSession = <String, List<LessonEntry>>{};

      for (final les in data.lessons) {
        if (_isRestOrEmptyLesson(les)) continue;
        final d = _parseNgayFull(les.ngayFull);
        if (d == null) continue;
        if (d.isBefore(todayStart) || !d.isBefore(horizonEnd)) continue;
        final buoi = les.buoi == '2' ? '2' : '1';
        if (buoi == '1' && !settings.remindMorningSession) continue;
        if (buoi == '2' && !settings.remindAfternoonSession) continue;
        final key = '${_dateKeyOf(d)}_$buoi';
        byDateSession.putIfAbsent(key, () => <LessonEntry>[]).add(les);
      }

      final sortedKeys = byDateSession.keys.toList()..sort();
      for (final key in sortedKeys) {
        final parts = key.split('_');
        if (parts.length < 2) continue;
        final dateParts = parts[0].split('-');
        if (dateParts.length != 3) continue;
        final y = int.tryParse(dateParts[0]);
        final mo = int.tryParse(dateParts[1]);
        final d = int.tryParse(dateParts[2]);
        if (y == null || mo == null || d == null) continue;
        final buoi = parts[1];
        final dayDate = DateTime(y, mo, d);
        final lessons = byDateSession[key]!;
        lessons.sort((a, b) =>
            _parseTietNum(a.tietTkb).compareTo(_parseTietNum(b.tietTkb)));

        final targets = <LessonEntry>[];
        int? prevTiet;
        for (final les in lessons) {
          final t = _parseTietNum(les.tietTkb);
          if (t < 1 || t > 5) continue;
          if (targets.isEmpty) {
            targets.add(les);
          } else if (!settings.remindOnlyFirstPerSession &&
              prevTiet != null &&
              t - prevTiet >= 2) {
            targets.add(les);
          }
          prevTiet = t;
        }

        for (final les in targets) {
          final tiet = _parseTietNum(les.tietTkb);
          final range = bellSettings.computePeriodTime(buoi, tiet);
          final startDt = DateTime(
            dayDate.year,
            dayDate.month,
            dayDate.day,
            range.startMinutes ~/ 60,
            range.startMinutes % 60,
          );
          final triggerAt =
              startDt.subtract(Duration(minutes: settings.teachLeadMinutes));
          if (!triggerAt.isAfter(refNow)) continue;

          final buoiText = buoi == '2' ? 'Chiều' : 'Sáng';
          final title = '🏫 Chuẩn bị đi trường ($buoiText • Tiết $tiet)';
          final body =
              'Còn ${settings.teachLeadMinutes} phút nữa đến Tiết $tiet (${range.startLabel}) lớp ${les.lop} - ${les.mon}.';
          final lopSpoken = LessonBellSettings.formatClassNameForVietnameseTts(les.lop);
          final voice =
              'Nhắc thông báo chuẩn bị đi trường. Còn ${settings.teachLeadMinutes} phút nữa đến tiết $tiet, lúc ${range.startLabel}, lớp $lopSpoken, môn ${les.mon}.';

          list.add(UpcomingDailyReminder(
            id: nextId++,
            triggerAt: triggerAt,
            deadlineAt: startDt,
            category: 'teaching',
            title: title,
            body: body,
            voiceText: voice,
          ));
        }
      }
    }

    // 2. Nhắc lên chủ nhiệm trông lớp / truy bài (chỉ nhắc đúng ngày & buổi có lịch trên LBG)
    if (settings.remindHomeroom) {
      final clsLabel = hrClass.isNotEmpty ? ' lớp $hrClass' : '';
      final clsSpokenLabel = hrClass.isNotEmpty
          ? ' lớp ${LessonBellSettings.formatClassNameForVietnameseTts(hrClass)}'
          : '';
      for (int offset = 0; offset < horizonDays; offset++) {
        final d = DateTime(refNow.year, refNow.month, refNow.day + offset);
        if (!settings.homeroomWeekdays.contains(d.weekday)) continue;
        final dKey = _dateKeyOf(d);
        if (!activeLbgDates.contains(dKey)) continue;

        if (settings.homeroomMorningEnabled &&
            activeLbgDateSessions.contains('${dKey}_1')) {
          final mins = LessonBellSettings.parseHmToMinutes(
              settings.homeroomMorningTime, 6 * 60 + 30);
          final triggerAt =
              DateTime(d.year, d.month, d.day, mins ~/ 60, mins % 60);
          final mStartMin = LessonBellSettings.parseHmToMinutes(
              bellSettings.morningStart, 7 * 60);
          final mStartDt = DateTime(
              d.year, d.month, d.day, mStartMin ~/ 60, mStartMin % 60);
          final deadlineAt = mStartDt.isAfter(triggerAt)
              ? mStartDt
              : triggerAt.add(const Duration(minutes: 30));
          if (triggerAt.isAfter(refNow)) {
            list.add(UpcomingDailyReminder(
              id: nextId++,
              triggerAt: triggerAt,
              deadlineAt: deadlineAt,
              category: 'homeroom',
              title: '👩‍🏫 Lên chủ nhiệm trông lớp$clsLabel (Sáng)',
              body:
                  'Đã đến giờ chuẩn bị lên lớp$clsLabel kiểm tra sĩ số, truy bài đầu giờ sáng.',
              voiceText:
                  'Nhắc thông báo giáo viên chủ nhiệm. Đã đến giờ lên$clsSpokenLabel trông lớp và truy bài đầu giờ sáng.',
            ));
          }
        }

        if (settings.homeroomAfternoonEnabled &&
            activeLbgDateSessions.contains('${dKey}_2')) {
          final mins = LessonBellSettings.parseHmToMinutes(
              settings.homeroomAfternoonTime, 13 * 60 + 15);
          final triggerAt =
              DateTime(d.year, d.month, d.day, mins ~/ 60, mins % 60);
          final aStartMin = LessonBellSettings.parseHmToMinutes(
              bellSettings.afternoonStart, 13 * 60 + 30);
          final aStartDt = DateTime(
              d.year, d.month, d.day, aStartMin ~/ 60, aStartMin % 60);
          final deadlineAt = aStartDt.isAfter(triggerAt)
              ? aStartDt
              : triggerAt.add(const Duration(minutes: 30));
          if (triggerAt.isAfter(refNow)) {
            list.add(UpcomingDailyReminder(
              id: nextId++,
              triggerAt: triggerAt,
              deadlineAt: deadlineAt,
              category: 'homeroom',
              title: '👩‍🏫 Lên chủ nhiệm trông lớp$clsLabel (Chiều)',
              body:
                  'Đã đến giờ chuẩn bị lên lớp$clsLabel ổn định nền nếp đầu giờ chiều.',
              voiceText:
                  'Nhắc thông báo giáo viên chủ nhiệm. Đã đến giờ lên$clsSpokenLabel trông lớp đầu giờ chiều.',
            ));
          }
        }
      }
    }

    // 3. Nhắc việc cá nhân tuỳ chỉnh (bỏ qua ngày/buổi không có lịch trên LBG)
    for (final c in settings.customReminders) {
      if (!c.enabled || c.title.trim().isEmpty) continue;
      final mins = LessonBellSettings.parseHmToMinutes(c.timeHm, 7 * 60);
      for (int offset = 0; offset < horizonDays; offset++) {
        final d = DateTime(refNow.year, refNow.month, refNow.day + offset);
        if (!c.weekdays.contains(d.weekday)) continue;
        final dKey = _dateKeyOf(d);
        if (!activeLbgDates.contains(dKey)) continue;
        if (mins < 12 * 60 && !activeLbgDateSessions.contains('${dKey}_1')) {
          continue;
        }
        if (mins >= 12 * 60 &&
            mins < 18 * 60 &&
            !activeLbgDateSessions.contains('${dKey}_2')) {
          continue;
        }
        final triggerAt =
            DateTime(d.year, d.month, d.day, mins ~/ 60, mins % 60);
        if (!triggerAt.isAfter(refNow)) continue;
        list.add(UpcomingDailyReminder(
          id: nextId++,
          triggerAt: triggerAt,
          deadlineAt: triggerAt.add(const Duration(minutes: 30)),
          category: 'custom',
          title: '📌 ${c.title.trim()}',
          body: 'Nhắc việc hàng ngày lúc ${c.timeHm}.',
          voiceText: 'Nhắc việc hàng ngày: ${c.title.trim()}.',
        ));
      }
    }

    list.sort((a, b) => a.triggerAt.compareTo(b.triggerAt));
    return list;
  }

  Future<int> rescheduleAll({
    required DailyReminderSettings settings,
    required LessonBellSettings bellSettings,
    required OfflineDashboardData data,
  }) async {
    await BackgroundPermissionService.instance.cancelNativeAlarmRange(
      minId: minAlarmId,
      maxId: maxAlarmId,
    );
    if (!settings.enabled) return 0;

    final upcoming = computeUpcomingReminders(
      settings: settings,
      bellSettings: bellSettings,
      data: data,
    );

    final repeatInterval =
        settings.repeatUntilAck ? settings.repeatIntervalMinutes.clamp(1, 60) : 0;
    final alertsPerMilestone = settings.alertsPerMilestone.clamp(1, 10);

    int count = 0;
    for (final item in upcoming) {
      if (item.id > maxAlarmId) break;
      await BackgroundPermissionService.instance.scheduleNativeLessonAlarm(
        id: item.id,
        triggerAt: item.triggerAt,
        title: item.title,
        body: item.body,
        voiceText: item.voiceText,
        alertMode: settings.alertMode,
        volumePercent: settings.volumePercent,
        showNotification: true,
        autoDismiss: false,
        repeatIntervalMinutes: repeatInterval,
        repeatMaxCount: 0,
        deadlineAt: settings.repeatUntilAck ? item.deadlineAt : null,
        alertsPerMilestone: alertsPerMilestone,
        requireAck: true,
      );
      count++;
    }
    if (count > 0) {
      await AutoActivityLogService.log(
        category: 'alarm',
        title: 'Cập nhật lịch nhắc hàng ngày ($count mục)',
        detail: settings.repeatUntilAck
            ? 'Nhắc lặp mỗi ${settings.repeatIntervalMinutes} phút tới khi quá giờ ($alertsPerMilestone lần/mốc).'
            : 'Nhắc $alertsPerMilestone lần theo lịch đã cấu hình.',
      );
    }
    return count;
  }

  Future<void> testReminderNow(DailyReminderSettings settings) async {
    final triggerAt = DateTime.now().add(const Duration(seconds: 5));
    final repeatInterval = settings.repeatIntervalMinutes.clamp(1, 60);
    final alertsPerMilestone = settings.alertsPerMilestone.clamp(1, 10);
    final deadlineAt = triggerAt.add(const Duration(minutes: 15));
    final sampleClass = settings.homeroomClassOverride.trim().isNotEmpty
        ? settings.homeroomClassOverride.trim()
        : '7A1';
    final spokenClass =
        LessonBellSettings.formatClassNameForVietnameseTts(sampleClass);
    await BackgroundPermissionService.instance.scheduleNativeLessonAlarm(
      id: maxAlarmId,
      triggerAt: triggerAt,
      title: '🔔 Thử nhắc thông báo — Lớp $sampleClass',
      body:
          'Thông báo lặp mỗi $repeatInterval phút ($alertsPerMilestone lần/mốc) tới khi quá giờ hoặc bấm "Đã nhận".',
      voiceText:
          'Đây là nhắc thông báo thử nghiệm cho lớp $spokenClass. Vui lòng bấm Đã nhận trên màn hình để tắt nhắc thông báo.',
      alertMode: settings.alertMode,
      volumePercent: settings.volumePercent,
      showNotification: true,
      autoDismiss: false,
      repeatIntervalMinutes: settings.repeatUntilAck ? repeatInterval : 0,
      repeatMaxCount: 0,
      deadlineAt: settings.repeatUntilAck ? deadlineAt : null,
      alertsPerMilestone: alertsPerMilestone,
      requireAck: true,
    );
  }
}
