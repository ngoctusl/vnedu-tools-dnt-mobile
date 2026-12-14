import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'auto_activity_log_service.dart';
import 'lesson_alarm_service.dart';

class AttendanceScheduleSettings {
  static const String storageKey = 'dnt_diem_danh_schedule_settings_v1';

  final bool autoSubmitEnabled;
  final int submitHour;
  final int submitMinute;

  const AttendanceScheduleSettings({
    this.autoSubmitEnabled = true,
    this.submitHour = 7,
    this.submitMinute = 30,
  });

  String get timeLabel =>
      '${submitHour.toString().padLeft(2, '0')}:${submitMinute.toString().padLeft(2, '0')}';

  AttendanceScheduleSettings copyWith({
    bool? autoSubmitEnabled,
    int? submitHour,
    int? submitMinute,
  }) {
    return AttendanceScheduleSettings(
      autoSubmitEnabled: autoSubmitEnabled ?? this.autoSubmitEnabled,
      submitHour: submitHour ?? this.submitHour,
      submitMinute: submitMinute ?? this.submitMinute,
    );
  }

  Map<String, dynamic> toJson() => {
        'autoSubmitEnabled': autoSubmitEnabled,
        'submitHour': submitHour,
        'submitMinute': submitMinute,
      };

  factory AttendanceScheduleSettings.fromJson(Map<String, dynamic> json) {
    return AttendanceScheduleSettings(
      autoSubmitEnabled: json['autoSubmitEnabled'] != false,
      submitHour: ((json['submitHour'] as num?)?.toInt() ?? 7).clamp(0, 23),
      submitMinute:
          ((json['submitMinute'] as num?)?.toInt() ?? 30).clamp(0, 59),
    );
  }
}

class ScheduledAttendanceEntry {
  final String id;
  final String khoi;
  final String lopId;
  final String lopName;
  final int year;
  final int month;
  final int day;
  final String thangId;
  final String tenThang;
  final String maHs;
  final String attId;
  final String hoTen;
  final String code;
  final int submitHour;
  final int submitMinute;
  final String createdAtIso;

  const ScheduledAttendanceEntry({
    required this.id,
    required this.khoi,
    required this.lopId,
    required this.lopName,
    required this.year,
    required this.month,
    required this.day,
    required this.thangId,
    required this.tenThang,
    required this.maHs,
    required this.attId,
    required this.hoTen,
    required this.code,
    required this.submitHour,
    required this.submitMinute,
    required this.createdAtIso,
  });

  static String makeId({
    required String lopId,
    required int year,
    required int month,
    required int day,
    required String maHs,
  }) =>
      '${lopId}_${year}_${month}_${day}_$maHs';

  DateTime get targetDateTime =>
      DateTime(year, month, day, submitHour, submitMinute);

  String get timeLabel =>
      '${submitHour.toString().padLeft(2, '0')}:${submitMinute.toString().padLeft(2, '0')}';

  String get dateLabel =>
      '${day.toString().padLeft(2, '0')}/${month.toString().padLeft(2, '0')}/$year';

  bool isDue(DateTime now) => !now.isBefore(targetDateTime);

  ScheduledAttendanceEntry copyWith({
    String? code,
    int? submitHour,
    int? submitMinute,
  }) {
    return ScheduledAttendanceEntry(
      id: id,
      khoi: khoi,
      lopId: lopId,
      lopName: lopName,
      year: year,
      month: month,
      day: day,
      thangId: thangId,
      tenThang: tenThang,
      maHs: maHs,
      attId: attId,
      hoTen: hoTen,
      code: code ?? this.code,
      submitHour: submitHour ?? this.submitHour,
      submitMinute: submitMinute ?? this.submitMinute,
      createdAtIso: createdAtIso,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'khoi': khoi,
        'lopId': lopId,
        'lopName': lopName,
        'year': year,
        'month': month,
        'day': day,
        'thangId': thangId,
        'tenThang': tenThang,
        'maHs': maHs,
        'attId': attId,
        'hoTen': hoTen,
        'code': code,
        'submitHour': submitHour,
        'submitMinute': submitMinute,
        'createdAtIso': createdAtIso,
      };

  factory ScheduledAttendanceEntry.fromJson(Map<String, dynamic> json) {
    return ScheduledAttendanceEntry(
      id: (json['id'] ?? '').toString(),
      khoi: (json['khoi'] ?? '').toString(),
      lopId: (json['lopId'] ?? '').toString(),
      lopName: (json['lopName'] ?? '').toString(),
      year: (json['year'] as num?)?.toInt() ?? DateTime.now().year,
      month: (json['month'] as num?)?.toInt() ?? DateTime.now().month,
      day: (json['day'] as num?)?.toInt() ?? DateTime.now().day,
      thangId: (json['thangId'] ?? '').toString(),
      tenThang: (json['tenThang'] ?? '').toString(),
      maHs: (json['maHs'] ?? '').toString(),
      attId: (json['attId'] ?? '').toString(),
      hoTen: (json['hoTen'] ?? '').toString(),
      code: (json['code'] ?? '').toString().trim().toUpperCase(),
      submitHour: ((json['submitHour'] as num?)?.toInt() ?? 7).clamp(0, 23),
      submitMinute:
          ((json['submitMinute'] as num?)?.toInt() ?? 30).clamp(0, 59),
      createdAtIso: (json['createdAtIso'] ?? '').toString(),
    );
  }
}

class AttendanceScheduleService {
  static const String _entriesKey = 'dnt_diem_danh_scheduled_entries_v1';
  static bool _isProcessing = false;

  static Future<AttendanceScheduleSettings> loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(AttendanceScheduleSettings.storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          return AttendanceScheduleSettings.fromJson(decoded);
        }
      }
    } catch (_) {}
    return const AttendanceScheduleSettings();
  }

  static Future<void> saveSettings(AttendanceScheduleSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      AttendanceScheduleSettings.storageKey,
      jsonEncode(settings.toJson()),
    );
  }

  static Future<List<ScheduledAttendanceEntry>> loadEntries() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_entriesKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final list = decoded
              .whereType<Map>()
              .map((m) => ScheduledAttendanceEntry.fromJson(
                  Map<String, dynamic>.from(m)))
              .where((e) => e.id.isNotEmpty && e.lopId.isNotEmpty)
              .toList();
          list.sort((a, b) => a.targetDateTime.compareTo(b.targetDateTime));
          return list;
        }
      }
    } catch (_) {}
    return [];
  }

  static Future<void> _saveEntries(
      List<ScheduledAttendanceEntry> entries) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _entriesKey,
      jsonEncode(entries.map((e) => e.toJson()).toList()),
    );
  }

  static Future<List<ScheduledAttendanceEntry>> upsertEntry(
      ScheduledAttendanceEntry entry) async {
    final list = await loadEntries();
    list.removeWhere((e) => e.id == entry.id);
    list.add(entry);
    list.sort((a, b) => a.targetDateTime.compareTo(b.targetDateTime));
    await _saveEntries(list);
    return list;
  }

  static Future<List<ScheduledAttendanceEntry>> removeEntry(String id) async {
    final list = await loadEntries();
    list.removeWhere((e) => e.id == id);
    await _saveEntries(list);
    return list;
  }

  static Future<List<ScheduledAttendanceEntry>> updateAllPendingTime({
    required int hour,
    required int minute,
  }) async {
    final list = await loadEntries();
    final updated = list
        .map((e) => e.copyWith(submitHour: hour, submitMinute: minute))
        .toList();
    await _saveEntries(updated);
    return updated;
  }

  static Future<bool> hasDueEntries() async {
    final settings = await loadSettings();
    if (!settings.autoSubmitEnabled) return false;
    final list = await loadEntries();
    final now = DateTime.now();
    return list.any((e) => e.isDue(now));
  }

  /// Tự động đẩy các mục điểm danh đã đến ngày & giờ lên vnEdu.
  static Future<Map<String, dynamic>> processDueEntries({
    required Future<Map<String, dynamic>> Function(
      String action,
      Map<String, dynamic> payload,
    ) onBridgeCall,
    bool forceRun = false,
  }) async {
    if (_isProcessing) {
      return {'ok': true, 'submittedCount': 0, 'skipped': true};
    }
    _isProcessing = true;
    try {
      final settings = await loadSettings();
      if (!forceRun && !settings.autoSubmitEnabled) {
        return {'ok': true, 'submittedCount': 0};
      }
      final allEntries = await loadEntries();
      if (allEntries.isEmpty) {
        return {'ok': true, 'submittedCount': 0};
      }

      final now = DateTime.now();
      final dueEntries = allEntries.where((e) => e.isDue(now)).toList();
      if (dueEntries.isEmpty) {
        return {'ok': true, 'submittedCount': 0};
      }

      // Nhóm theo lớp + tháng để chỉ gọi load & save 1 lần cho mỗi nhóm
      final Map<String, List<ScheduledAttendanceEntry>> groups = {};
      for (final e in dueEntries) {
        final gk = '${e.khoi}|${e.lopId}|${e.thangId}';
        groups.putIfAbsent(gk, () => []).add(e);
      }

      final Set<String> doneIds = {};
      int totalSubmitted = 0;
      final List<String> summaryLines = [];

      for (final group in groups.values) {
        final first = group[0];
        final loadRes = await onBridgeCall('MOBILE_DIEM_DANH_LOAD', {
          'khoi': first.khoi,
          'lopId': first.lopId,
          'thang': first.thangId,
          'tenThang': first.tenThang,
        });
        if (loadRes['ok'] != true) continue;

        final hiddenRaw = loadRes['hiddenFields'] is Map
            ? Map<String, dynamic>.from(loadRes['hiddenFields'] as Map)
            : <String, dynamic>{};
        final studentsRaw = (loadRes['students'] is List)
            ? (loadRes['students'] as List)
            : const [];

        final Map<String, Map<String, dynamic>> byMaHs = {};
        final Map<String, Map<String, dynamic>> byAttId = {};
        for (final s in studentsRaw) {
          if (s is! Map) continue;
          final sm = Map<String, dynamic>.from(s);
          final ma = (sm['maHs'] ?? '').toString().trim();
          final att = (sm['attId'] ?? '').toString().trim();
          if (ma.isNotEmpty) byMaHs[ma] = sm;
          if (att.isNotEmpty) byAttId[att] = sm;
        }

        final Map<String, String> changes = {};
        final List<ScheduledAttendanceEntry> matched = [];
        for (final entry in group) {
          final sm = byMaHs[entry.maHs] ?? byAttId[entry.attId];
          if (sm == null) continue;
          final cells = sm['cells'];
          if (cells is! Map) continue;
          final cell = cells['${entry.day}'];
          if (cell is! Map) continue;
          final editable = cell['editable'] == true;
          final fieldName = (cell['name'] ?? '').toString().trim();
          if (!editable || fieldName.isEmpty) continue;
          changes[fieldName] = entry.code.trim().toUpperCase();
          matched.add(entry);
        }

        if (changes.isEmpty) continue;

        final saveRes = await onBridgeCall('MOBILE_DIEM_DANH_SAVE', {
          'hiddenFields': hiddenRaw,
          'changes': changes,
        });
        if (saveRes['ok'] == true) {
          for (final m in matched) {
            doneIds.add(m.id);
          }
          totalSubmitted += matched.length;
          final dates = matched.map((e) => e.dateLabel).toSet().join(', ');
          final names = matched
              .map((e) => '${e.hoTen} (${e.code.isEmpty ? "Có mặt" : e.code})')
              .join(', ');
          summaryLines.add('Lớp ${first.lopName} ($dates): ${matched.length} HS');
          await AutoActivityLogService.log(
            category: 'diemdanh',
            title:
                'Tự động nhập điểm danh lớp ${first.lopName} (${matched.length} HS)',
            detail: 'Ngày $dates • $names',
          );
        }
      }

      if (doneIds.isNotEmpty) {
        final remaining =
            allEntries.where((e) => !doneIds.contains(e.id)).toList();
        await _saveEntries(remaining);
        await LessonAlarmService.instance.showDiemDanhAutoSubmittedNotification(
          submittedCount: totalSubmitted,
          summary: summaryLines.join(' • '),
        );
      }

      return {
        'ok': true,
        'submittedCount': totalSubmitted,
        'summary': summaryLines.join(' • '),
      };
    } catch (e) {
      return {'ok': false, 'error': e.toString(), 'submittedCount': 0};
    } finally {
      _isProcessing = false;
    }
  }
}
