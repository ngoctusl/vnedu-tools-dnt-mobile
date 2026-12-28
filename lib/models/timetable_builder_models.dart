import 'dart:convert';

/// Danh mục môn học chuẩn GDPT 2018 (dùng làm gợi ý mặc định + gộp với môn từ vnEdu).
const List<String> kDefaultVnEduSubjects = [
  'Toán',
  'Ngữ văn',
  'Tiếng Anh',
  'Khoa học tự nhiên',
  'Lịch sử và Địa lí',
  'GDCD',
  'Tin học',
  'Công nghệ',
  'Giáo dục thể chất',
  'Nghệ thuật (Âm nhạc)',
  'Nghệ thuật (Mĩ thuật)',
  'Hoạt động trải nghiệm',
  'Nội dung GD địa phương',
  'Vật lí',
  'Hóa học',
  'Sinh học',
  'Lịch sử',
  'Địa lí',
  'Tiếng Việt',
  'Đạo đức',
  'Tự nhiên và Xã hội',
  'Khoa học',
];

const List<String> kDefaultCampuses = [
  'Điểm chính',
  'Điểm trường 2',
  'Điểm trường 3',
];

const List<String> kDefaultRoomGroups = [
  'Phòng Tin học',
  'Sân Thể dục',
  'Phòng Thực hành KHTN',
  'Phòng Âm nhạc / Mĩ thuật',
  'Phòng Ngoại ngữ',
];

String tkbDayLabel(int day) {
  switch (day) {
    case 2:
      return 'Thứ 2';
    case 3:
      return 'Thứ 3';
    case 4:
      return 'Thứ 4';
    case 5:
      return 'Thứ 5';
    case 6:
      return 'Thứ 6';
    case 7:
      return 'Thứ 7';
    default:
      return 'Mọi ngày';
  }
}

String tkbDayShort(int day) => day >= 2 && day <= 7 ? 'T$day' : 'Mọi ngày';

String tkbSessionLabel(String session) {
  switch (session) {
    case 'morning':
      return 'Sáng';
    case 'afternoon':
      return 'Chiều';
    default:
      return 'Cả 2 buổi';
  }
}

class TkbClassItem {
  final String id;
  final String name;
  final String grade; // e.g. '6', '7', '8', '9'
  final String homeroomTeacherId;
  final String homeroomTeacherName;
  final String campus;

  const TkbClassItem({
    required this.id,
    required this.name,
    required this.grade,
    this.homeroomTeacherId = '',
    this.homeroomTeacherName = '',
    this.campus = 'Điểm chính',
  });

  TkbClassItem copyWith({
    String? id,
    String? name,
    String? grade,
    String? homeroomTeacherId,
    String? homeroomTeacherName,
    String? campus,
  }) {
    return TkbClassItem(
      id: id ?? this.id,
      name: name ?? this.name,
      grade: grade ?? this.grade,
      homeroomTeacherId: homeroomTeacherId ?? this.homeroomTeacherId,
      homeroomTeacherName: homeroomTeacherName ?? this.homeroomTeacherName,
      campus: campus ?? this.campus,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'grade': grade,
        'homeroomTeacherId': homeroomTeacherId,
        'homeroomTeacherName': homeroomTeacherName,
        'campus': campus,
      };

  factory TkbClassItem.fromJson(Map<String, dynamic> j) => TkbClassItem(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        grade: (j['grade'] ?? inferGradeFromClassName((j['name'] ?? '').toString())).toString(),
        homeroomTeacherId: (j['homeroomTeacherId'] ?? '').toString(),
        homeroomTeacherName: (j['homeroomTeacherName'] ?? '').toString(),
        campus: (j['campus'] ?? 'Điểm chính').toString().isEmpty
            ? 'Điểm chính'
            : (j['campus'] ?? 'Điểm chính').toString(),
      );

  static String inferGradeFromClassName(String name) {
    final m = RegExp(r'(\d{1,2})').firstMatch(name.trim());
    return m?.group(1) ?? '';
  }
}

class TkbTeacherItem {
  final String id;
  final String name;
  final String department;
  final int maxPeriodsPerWeek; // 0 = không giới hạn
  final int maxPeriodsPerDay; // 0 = theo mặc định chung
  final int maxConsecutivePeriods; // 0 = theo mặc định chung
  final String homeroomClassId;

  const TkbTeacherItem({
    required this.id,
    required this.name,
    this.department = '',
    this.maxPeriodsPerWeek = 0,
    this.maxPeriodsPerDay = 0,
    this.maxConsecutivePeriods = 0,
    this.homeroomClassId = '',
  });

  TkbTeacherItem copyWith({
    String? id,
    String? name,
    String? department,
    int? maxPeriodsPerWeek,
    int? maxPeriodsPerDay,
    int? maxConsecutivePeriods,
    String? homeroomClassId,
  }) {
    return TkbTeacherItem(
      id: id ?? this.id,
      name: name ?? this.name,
      department: department ?? this.department,
      maxPeriodsPerWeek: maxPeriodsPerWeek ?? this.maxPeriodsPerWeek,
      maxPeriodsPerDay: maxPeriodsPerDay ?? this.maxPeriodsPerDay,
      maxConsecutivePeriods: maxConsecutivePeriods ?? this.maxConsecutivePeriods,
      homeroomClassId: homeroomClassId ?? this.homeroomClassId,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'department': department,
        'maxPeriodsPerWeek': maxPeriodsPerWeek,
        'maxPeriodsPerDay': maxPeriodsPerDay,
        'maxConsecutivePeriods': maxConsecutivePeriods,
        'homeroomClassId': homeroomClassId,
      };

  factory TkbTeacherItem.fromJson(Map<String, dynamic> j) => TkbTeacherItem(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        department: (j['department'] ?? '').toString(),
        maxPeriodsPerWeek: (j['maxPeriodsPerWeek'] as num?)?.toInt() ?? 0,
        maxPeriodsPerDay: (j['maxPeriodsPerDay'] as num?)?.toInt() ?? 0,
        maxConsecutivePeriods: (j['maxConsecutivePeriods'] as num?)?.toInt() ?? 0,
        homeroomClassId: (j['homeroomClassId'] ?? '').toString(),
      );
}

class TkbAssignment {
  final String id;
  final String teacherId;
  final String teacherName;
  final String subject;
  final String grade; // Khối dạy (vd '6', '7', '8', '9'); rỗng = mọi khối
  final List<String> classIds; // Rỗng = áp dụng cả khối!
  final int periodsPerWeek; // Số tiết / tuần / lớp
  final int doublePeriodCount; // Số cặp tiết đôi (KT 2 tiết / thực hành / Văn-Toán)
  final String roomGroup; // Phòng bộ môn / sân tập (rỗng nếu phòng lớp thường)
  final String preferredSession; // 'any' | 'morning' | 'afternoon'
  final String campus; // Điểm trường (rỗng = theo lớp)

  const TkbAssignment({
    required this.id,
    required this.teacherId,
    required this.teacherName,
    required this.subject,
    this.grade = '',
    this.classIds = const [],
    this.periodsPerWeek = 2,
    this.doublePeriodCount = 0,
    this.roomGroup = '',
    this.preferredSession = 'any',
    this.campus = '',
  });

  TkbAssignment copyWith({
    String? id,
    String? teacherId,
    String? teacherName,
    String? subject,
    String? grade,
    List<String>? classIds,
    int? periodsPerWeek,
    int? doublePeriodCount,
    String? roomGroup,
    String? preferredSession,
    String? campus,
  }) {
    return TkbAssignment(
      id: id ?? this.id,
      teacherId: teacherId ?? this.teacherId,
      teacherName: teacherName ?? this.teacherName,
      subject: subject ?? this.subject,
      grade: grade ?? this.grade,
      classIds: classIds ?? this.classIds,
      periodsPerWeek: periodsPerWeek ?? this.periodsPerWeek,
      doublePeriodCount: doublePeriodCount ?? this.doublePeriodCount,
      roomGroup: roomGroup ?? this.roomGroup,
      preferredSession: preferredSession ?? this.preferredSession,
      campus: campus ?? this.campus,
    );
  }

  /// Trả về danh sách lớp thực tế áp dụng (nếu classIds rỗng -> lấy toàn bộ lớp thuộc khối).
  List<TkbClassItem> resolveClasses(List<TkbClassItem> allClasses) {
    if (classIds.isNotEmpty) {
      final set = classIds.toSet();
      return allClasses.where((c) => set.contains(c.id)).toList();
    }
    if (grade.trim().isNotEmpty) {
      return allClasses.where((c) => c.grade == grade.trim()).toList();
    }
    return List<TkbClassItem>.from(allClasses);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'teacherId': teacherId,
        'teacherName': teacherName,
        'subject': subject,
        'grade': grade,
        'classIds': classIds,
        'periodsPerWeek': periodsPerWeek,
        'doublePeriodCount': doublePeriodCount,
        'roomGroup': roomGroup,
        'preferredSession': preferredSession,
        'campus': campus,
      };

  factory TkbAssignment.fromJson(Map<String, dynamic> j) => TkbAssignment(
        id: (j['id'] ?? '').toString(),
        teacherId: (j['teacherId'] ?? '').toString(),
        teacherName: (j['teacherName'] ?? '').toString(),
        subject: (j['subject'] ?? '').toString(),
        grade: (j['grade'] ?? '').toString(),
        classIds: (j['classIds'] is List)
            ? (j['classIds'] as List).map((e) => e.toString()).toList()
            : const [],
        periodsPerWeek: (j['periodsPerWeek'] as num?)?.toInt() ?? 2,
        doublePeriodCount: (j['doublePeriodCount'] as num?)?.toInt() ?? 0,
        roomGroup: (j['roomGroup'] ?? '').toString(),
        preferredSession: (j['preferredSession'] ?? 'any').toString(),
        campus: (j['campus'] ?? '').toString(),
      );
}

class TkbDaySessionSpec {
  final int day; // 2..7
  final int morningPeriods; // 0..5
  final int afternoonPeriods; // 0..5
  final Map<String, int> gradeMorningOverrides; // e.g. {'6': 2, '7': 2, '8': 3, '9': 3}
  final Map<String, int> gradeAfternoonOverrides;

  const TkbDaySessionSpec({
    required this.day,
    this.morningPeriods = 5,
    this.afternoonPeriods = 0,
    this.gradeMorningOverrides = const {},
    this.gradeAfternoonOverrides = const {},
  });

  int morningForGrade(String grade) {
    if (grade.isNotEmpty && gradeMorningOverrides.containsKey(grade)) {
      return gradeMorningOverrides[grade]!;
    }
    return morningPeriods;
  }

  int afternoonForGrade(String grade) {
    if (grade.isNotEmpty && gradeAfternoonOverrides.containsKey(grade)) {
      return gradeAfternoonOverrides[grade]!;
    }
    return afternoonPeriods;
  }

  TkbDaySessionSpec copyWith({
    int? day,
    int? morningPeriods,
    int? afternoonPeriods,
    Map<String, int>? gradeMorningOverrides,
    Map<String, int>? gradeAfternoonOverrides,
  }) {
    return TkbDaySessionSpec(
      day: day ?? this.day,
      morningPeriods: morningPeriods ?? this.morningPeriods,
      afternoonPeriods: afternoonPeriods ?? this.afternoonPeriods,
      gradeMorningOverrides: gradeMorningOverrides ?? this.gradeMorningOverrides,
      gradeAfternoonOverrides: gradeAfternoonOverrides ?? this.gradeAfternoonOverrides,
    );
  }

  Map<String, dynamic> toJson() => {
        'day': day,
        'morningPeriods': morningPeriods,
        'afternoonPeriods': afternoonPeriods,
        'gradeMorningOverrides': gradeMorningOverrides,
        'gradeAfternoonOverrides': gradeAfternoonOverrides,
      };

  factory TkbDaySessionSpec.fromJson(Map<String, dynamic> j) => TkbDaySessionSpec(
        day: (j['day'] as num?)?.toInt() ?? 2,
        morningPeriods: (j['morningPeriods'] as num?)?.toInt() ?? 0,
        afternoonPeriods: (j['afternoonPeriods'] as num?)?.toInt() ?? 0,
        gradeMorningOverrides: (j['gradeMorningOverrides'] is Map)
            ? (j['gradeMorningOverrides'] as Map).map(
                (k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0),
              )
            : const {},
        gradeAfternoonOverrides: (j['gradeAfternoonOverrides'] is Map)
            ? (j['gradeAfternoonOverrides'] as Map).map(
                (k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0),
              )
            : const {},
      );
}

class TkbSlotConfig {
  final String presetId;
  final List<TkbDaySessionSpec> days; // 6 items: day 2..7
  final bool enableChaoCo;
  final int chaoCoDay;
  final String chaoCoSession; // 'morning' | 'afternoon'
  final int chaoCoPeriod; // 1..5
  final bool enableShl;
  final int shlDay;
  final String shlSession;
  final int shlPeriod;

  const TkbSlotConfig({
    this.presetId = 'truong_lech_t7',
    required this.days,
    this.enableChaoCo = true,
    this.chaoCoDay = 2,
    this.chaoCoSession = 'afternoon',
    this.chaoCoPeriod = 1,
    this.enableShl = true,
    this.shlDay = 7,
    this.shlSession = 'morning',
    this.shlPeriod = 2,
  });

  /// Preset 1: Mẫu trường lệch tiết T7 (Chiều T2: 5t, Chiều T3: 2t, Sáng T3–T6: 5t, Sáng T7: 2–3t)
  factory TkbSlotConfig.presetSchoolCustomSat() => const TkbSlotConfig(
        presetId: 'truong_lech_t7',
        days: [
          TkbDaySessionSpec(day: 2, morningPeriods: 0, afternoonPeriods: 5),
          TkbDaySessionSpec(day: 3, morningPeriods: 5, afternoonPeriods: 2),
          TkbDaySessionSpec(day: 4, morningPeriods: 5, afternoonPeriods: 0),
          TkbDaySessionSpec(day: 5, morningPeriods: 5, afternoonPeriods: 0),
          TkbDaySessionSpec(day: 6, morningPeriods: 5, afternoonPeriods: 0),
          TkbDaySessionSpec(
            day: 7,
            morningPeriods: 3,
            afternoonPeriods: 0,
            gradeMorningOverrides: {'6': 2, '7': 2, '8': 3, '9': 3},
          ),
        ],
        enableChaoCo: true,
        chaoCoDay: 2,
        chaoCoSession: 'afternoon',
        chaoCoPeriod: 1,
        enableShl: true,
        shlDay: 7,
        shlSession: 'morning',
        shlPeriod: 2,
      );

  /// Preset 2: Chuẩn 1 buổi Sáng T2–T7 (mỗi buổi 5 tiết, T7 4 tiết)
  factory TkbSlotConfig.presetMorningMonSat() => const TkbSlotConfig(
        presetId: 'sang_t2_t7',
        days: [
          TkbDaySessionSpec(day: 2, morningPeriods: 5, afternoonPeriods: 0),
          TkbDaySessionSpec(day: 3, morningPeriods: 5, afternoonPeriods: 0),
          TkbDaySessionSpec(day: 4, morningPeriods: 5, afternoonPeriods: 0),
          TkbDaySessionSpec(day: 5, morningPeriods: 5, afternoonPeriods: 0),
          TkbDaySessionSpec(day: 6, morningPeriods: 5, afternoonPeriods: 0),
          TkbDaySessionSpec(day: 7, morningPeriods: 4, afternoonPeriods: 0),
        ],
        enableChaoCo: true,
        chaoCoDay: 2,
        chaoCoSession: 'morning',
        chaoCoPeriod: 1,
        enableShl: true,
        shlDay: 7,
        shlSession: 'morning',
        shlPeriod: 4,
      );

  /// Preset 3: 2 buổi T2–T6 (Sáng 4 tiết, Chiều 3 tiết, nghỉ Thứ 7)
  factory TkbSlotConfig.presetTwoSessionsMonFri() => const TkbSlotConfig(
        presetId: 'hai_buoi_t2_t6',
        days: [
          TkbDaySessionSpec(day: 2, morningPeriods: 4, afternoonPeriods: 3),
          TkbDaySessionSpec(day: 3, morningPeriods: 4, afternoonPeriods: 3),
          TkbDaySessionSpec(day: 4, morningPeriods: 4, afternoonPeriods: 3),
          TkbDaySessionSpec(day: 5, morningPeriods: 4, afternoonPeriods: 3),
          TkbDaySessionSpec(day: 6, morningPeriods: 4, afternoonPeriods: 2),
          TkbDaySessionSpec(day: 7, morningPeriods: 0, afternoonPeriods: 0),
        ],
        enableChaoCo: true,
        chaoCoDay: 2,
        chaoCoSession: 'morning',
        chaoCoPeriod: 1,
        enableShl: true,
        shlDay: 6,
        shlSession: 'afternoon',
        shlPeriod: 2,
      );

  TkbDaySessionSpec daySpec(int day) {
    for (final d in days) {
      if (d.day == day) return d;
    }
    return TkbDaySessionSpec(day: day, morningPeriods: 0, afternoonPeriods: 0);
  }

  TkbSlotConfig copyWith({
    String? presetId,
    List<TkbDaySessionSpec>? days,
    bool? enableChaoCo,
    int? chaoCoDay,
    String? chaoCoSession,
    int? chaoCoPeriod,
    bool? enableShl,
    int? shlDay,
    String? shlSession,
    int? shlPeriod,
  }) {
    return TkbSlotConfig(
      presetId: presetId ?? this.presetId,
      days: days ?? this.days,
      enableChaoCo: enableChaoCo ?? this.enableChaoCo,
      chaoCoDay: chaoCoDay ?? this.chaoCoDay,
      chaoCoSession: chaoCoSession ?? this.chaoCoSession,
      chaoCoPeriod: chaoCoPeriod ?? this.chaoCoPeriod,
      enableShl: enableShl ?? this.enableShl,
      shlDay: shlDay ?? this.shlDay,
      shlSession: shlSession ?? this.shlSession,
      shlPeriod: shlPeriod ?? this.shlPeriod,
    );
  }

  Map<String, dynamic> toJson() => {
        'presetId': presetId,
        'days': days.map((d) => d.toJson()).toList(),
        'enableChaoCo': enableChaoCo,
        'chaoCoDay': chaoCoDay,
        'chaoCoSession': chaoCoSession,
        'chaoCoPeriod': chaoCoPeriod,
        'enableShl': enableShl,
        'shlDay': shlDay,
        'shlSession': shlSession,
        'shlPeriod': shlPeriod,
      };

  factory TkbSlotConfig.fromJson(Map<String, dynamic> j) {
    final rawDays = (j['days'] is List)
        ? (j['days'] as List)
            .whereType<Map>()
            .map((e) => TkbDaySessionSpec.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : TkbSlotConfig.presetSchoolCustomSat().days;
    return TkbSlotConfig(
      presetId: (j['presetId'] ?? 'custom').toString(),
      days: rawDays,
      enableChaoCo: j['enableChaoCo'] != false,
      chaoCoDay: (j['chaoCoDay'] as num?)?.toInt() ?? 2,
      chaoCoSession: (j['chaoCoSession'] ?? 'afternoon').toString(),
      chaoCoPeriod: (j['chaoCoPeriod'] as num?)?.toInt() ?? 1,
      enableShl: j['enableShl'] != false,
      shlDay: (j['shlDay'] as num?)?.toInt() ?? 7,
      shlSession: (j['shlSession'] ?? 'morning').toString(),
      shlPeriod: (j['shlPeriod'] as num?)?.toInt() ?? 2,
    );
  }
}

class TkbTeacherRule {
  final String id;
  final String teacherId;
  final String teacherName;
  final String mode; // 'avoid' (Không dạy vào) | 'only' (Chỉ dạy vào)
  final int day; // 0 = mọi ngày, 2..7 = Thứ 2..7
  final String session; // 'both' | 'morning' | 'afternoon'
  final List<int> periods; // Rỗng = cả buổi
  final String reason;

  const TkbTeacherRule({
    required this.id,
    required this.teacherId,
    required this.teacherName,
    this.mode = 'avoid',
    this.day = 0,
    this.session = 'both',
    this.periods = const [],
    this.reason = '',
  });

  bool matchesSlot(int slotDay, String slotSession, int slotPeriod) {
    if (day != 0 && day != slotDay) return false;
    if (session != 'both' && session != slotSession) return false;
    if (periods.isNotEmpty && !periods.contains(slotPeriod)) return false;
    return true;
  }

  String describe() {
    final prefix = mode == 'only' ? 'Chỉ dạy' : 'Không dạy';
    final pText = periods.isEmpty ? 'cả buổi' : 'Tiết ${periods.join(', ')}';
    final rText = reason.trim().isNotEmpty ? ' (${reason.trim()})' : '';
    return '$prefix • ${tkbDayLabel(day)} • ${tkbSessionLabel(session)} • $pText$rText';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'teacherId': teacherId,
        'teacherName': teacherName,
        'mode': mode,
        'day': day,
        'session': session,
        'periods': periods,
        'reason': reason,
      };

  factory TkbTeacherRule.fromJson(Map<String, dynamic> j) => TkbTeacherRule(
        id: (j['id'] ?? '').toString(),
        teacherId: (j['teacherId'] ?? '').toString(),
        teacherName: (j['teacherName'] ?? '').toString(),
        mode: (j['mode'] ?? 'avoid').toString(),
        day: (j['day'] as num?)?.toInt() ?? 0,
        session: (j['session'] ?? 'both').toString(),
        periods: (j['periods'] is List)
            ? (j['periods'] as List).map((e) => (e as num).toInt()).toList()
            : const [],
        reason: (j['reason'] ?? '').toString(),
      );
}

class TkbSharedResourceRule {
  final String id;
  final String name; // Vd: Phòng Tin học, Sân Thể dục, Nhóm GV trực
  final String type; // 'subject' | 'teacher_group'
  final List<String> subjects;
  final List<String> teacherIds;
  final int maxConcurrent; // Tối đa số lớp / GV dạy cùng 1 tiết (1 = không trùng)

  const TkbSharedResourceRule({
    required this.id,
    required this.name,
    this.type = 'subject',
    this.subjects = const [],
    this.teacherIds = const [],
    this.maxConcurrent = 1,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type,
        'subjects': subjects,
        'teacherIds': teacherIds,
        'maxConcurrent': maxConcurrent,
      };

  factory TkbSharedResourceRule.fromJson(Map<String, dynamic> j) =>
      TkbSharedResourceRule(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        type: (j['type'] ?? 'subject').toString(),
        subjects: (j['subjects'] is List)
            ? (j['subjects'] as List).map((e) => e.toString()).toList()
            : const [],
        teacherIds: (j['teacherIds'] is List)
            ? (j['teacherIds'] as List).map((e) => e.toString()).toList()
            : const [],
        maxConcurrent: ((j['maxConcurrent'] as num?)?.toInt() ?? 1).clamp(1, 20),
      );
}

class TkbConstraintConfig {
  final bool twoCampusTravelGap; // 2 điểm trường: không xếp GV dạy 2 điểm liền tiết nhau trong 1 buổi
  final bool preferDoublePeriods; // Ưu tiên ghép tiết đôi (KT 2 tiết / thực hành / Văn-Toán)
  final int maxSameSubjectPerDay; // 1..3 (nếu có tiết đôi thì cho phép 2)
  final bool avoidFirstLastForManagers; // Hạn chế tiết 1 / tiết cuối cho BGH
  final List<String> managerTeacherIds;
  final bool minimizeTeacherGaps; // Giảm tiết trống (lõng chõng) giữa buổi của GV
  final bool spreadSubjectAcrossWeek; // Rải đều môn trong tuần
  final bool putExtraGradePeriodsOnSaturday; // Dồn tiết lệch khối vào sáng T7
  final bool homeroomTeachesShl; // Tự gán GVCN dạy tiết Sinh hoạt lớp
  final int defaultMaxPeriodsPerDay; // 0 = không giới hạn, mặc định 5
  final int defaultMaxConsecutive; // 0 = không giới hạn, mặc định 4

  const TkbConstraintConfig({
    this.twoCampusTravelGap = true,
    this.preferDoublePeriods = true,
    this.maxSameSubjectPerDay = 2,
    this.avoidFirstLastForManagers = false,
    this.managerTeacherIds = const [],
    this.minimizeTeacherGaps = true,
    this.spreadSubjectAcrossWeek = true,
    this.putExtraGradePeriodsOnSaturday = true,
    this.homeroomTeachesShl = true,
    this.defaultMaxPeriodsPerDay = 5,
    this.defaultMaxConsecutive = 4,
  });

  TkbConstraintConfig copyWith({
    bool? twoCampusTravelGap,
    bool? preferDoublePeriods,
    int? maxSameSubjectPerDay,
    bool? avoidFirstLastForManagers,
    List<String>? managerTeacherIds,
    bool? minimizeTeacherGaps,
    bool? spreadSubjectAcrossWeek,
    bool? putExtraGradePeriodsOnSaturday,
    bool? homeroomTeachesShl,
    int? defaultMaxPeriodsPerDay,
    int? defaultMaxConsecutive,
  }) {
    return TkbConstraintConfig(
      twoCampusTravelGap: twoCampusTravelGap ?? this.twoCampusTravelGap,
      preferDoublePeriods: preferDoublePeriods ?? this.preferDoublePeriods,
      maxSameSubjectPerDay: maxSameSubjectPerDay ?? this.maxSameSubjectPerDay,
      avoidFirstLastForManagers:
          avoidFirstLastForManagers ?? this.avoidFirstLastForManagers,
      managerTeacherIds: managerTeacherIds ?? this.managerTeacherIds,
      minimizeTeacherGaps: minimizeTeacherGaps ?? this.minimizeTeacherGaps,
      spreadSubjectAcrossWeek:
          spreadSubjectAcrossWeek ?? this.spreadSubjectAcrossWeek,
      putExtraGradePeriodsOnSaturday:
          putExtraGradePeriodsOnSaturday ?? this.putExtraGradePeriodsOnSaturday,
      homeroomTeachesShl: homeroomTeachesShl ?? this.homeroomTeachesShl,
      defaultMaxPeriodsPerDay:
          defaultMaxPeriodsPerDay ?? this.defaultMaxPeriodsPerDay,
      defaultMaxConsecutive: defaultMaxConsecutive ?? this.defaultMaxConsecutive,
    );
  }

  Map<String, dynamic> toJson() => {
        'twoCampusTravelGap': twoCampusTravelGap,
        'preferDoublePeriods': preferDoublePeriods,
        'maxSameSubjectPerDay': maxSameSubjectPerDay,
        'avoidFirstLastForManagers': avoidFirstLastForManagers,
        'managerTeacherIds': managerTeacherIds,
        'minimizeTeacherGaps': minimizeTeacherGaps,
        'spreadSubjectAcrossWeek': spreadSubjectAcrossWeek,
        'putExtraGradePeriodsOnSaturday': putExtraGradePeriodsOnSaturday,
        'homeroomTeachesShl': homeroomTeachesShl,
        'defaultMaxPeriodsPerDay': defaultMaxPeriodsPerDay,
        'defaultMaxConsecutive': defaultMaxConsecutive,
      };

  factory TkbConstraintConfig.fromJson(Map<String, dynamic> j) =>
      TkbConstraintConfig(
        twoCampusTravelGap: j['twoCampusTravelGap'] != false,
        preferDoublePeriods: j['preferDoublePeriods'] != false,
        maxSameSubjectPerDay: (j['maxSameSubjectPerDay'] as num?)?.toInt() ?? 2,
        avoidFirstLastForManagers: j['avoidFirstLastForManagers'] == true,
        managerTeacherIds: (j['managerTeacherIds'] is List)
            ? (j['managerTeacherIds'] as List).map((e) => e.toString()).toList()
            : const [],
        minimizeTeacherGaps: j['minimizeTeacherGaps'] != false,
        spreadSubjectAcrossWeek: j['spreadSubjectAcrossWeek'] != false,
        putExtraGradePeriodsOnSaturday:
            j['putExtraGradePeriodsOnSaturday'] != false,
        homeroomTeachesShl: j['homeroomTeachesShl'] != false,
        defaultMaxPeriodsPerDay:
            (j['defaultMaxPeriodsPerDay'] as num?)?.toInt() ?? 5,
        defaultMaxConsecutive:
            (j['defaultMaxConsecutive'] as num?)?.toInt() ?? 4,
      );
}

class TkbSlotEntry {
  final int day; // 2..7
  final String session; // 'morning' | 'afternoon'
  final int period; // 1..5
  final String classId;
  final String className;
  final String subject;
  final String teacherId;
  final String teacherName;
  final bool isFixed;
  final bool isDoublePart;
  final String roomGroup;
  final String campus;

  const TkbSlotEntry({
    required this.day,
    required this.session,
    required this.period,
    required this.classId,
    required this.className,
    required this.subject,
    required this.teacherId,
    required this.teacherName,
    this.isFixed = false,
    this.isDoublePart = false,
    this.roomGroup = '',
    this.campus = 'Điểm chính',
  });

  String get timeKey => '$day|$session|$period';

  TkbSlotEntry copyWith({
    int? day,
    String? session,
    int? period,
    String? classId,
    String? className,
    String? subject,
    String? teacherId,
    String? teacherName,
    bool? isFixed,
    bool? isDoublePart,
    String? roomGroup,
    String? campus,
  }) {
    return TkbSlotEntry(
      day: day ?? this.day,
      session: session ?? this.session,
      period: period ?? this.period,
      classId: classId ?? this.classId,
      className: className ?? this.className,
      subject: subject ?? this.subject,
      teacherId: teacherId ?? this.teacherId,
      teacherName: teacherName ?? this.teacherName,
      isFixed: isFixed ?? this.isFixed,
      isDoublePart: isDoublePart ?? this.isDoublePart,
      roomGroup: roomGroup ?? this.roomGroup,
      campus: campus ?? this.campus,
    );
  }

  Map<String, dynamic> toJson() => {
        'day': day,
        'session': session,
        'period': period,
        'classId': classId,
        'className': className,
        'subject': subject,
        'teacherId': teacherId,
        'teacherName': teacherName,
        'isFixed': isFixed,
        'isDoublePart': isDoublePart,
        'roomGroup': roomGroup,
        'campus': campus,
      };

  factory TkbSlotEntry.fromJson(Map<String, dynamic> j) => TkbSlotEntry(
        day: (j['day'] as num?)?.toInt() ?? 2,
        session: (j['session'] ?? 'morning').toString(),
        period: (j['period'] as num?)?.toInt() ?? 1,
        classId: (j['classId'] ?? '').toString(),
        className: (j['className'] ?? '').toString(),
        subject: (j['subject'] ?? '').toString(),
        teacherId: (j['teacherId'] ?? '').toString(),
        teacherName: (j['teacherName'] ?? '').toString(),
        isFixed: j['isFixed'] == true,
        isDoublePart: j['isDoublePart'] == true,
        roomGroup: (j['roomGroup'] ?? '').toString(),
        campus: (j['campus'] ?? 'Điểm chính').toString(),
      );
}

class SavedTimetableBatch {
  final String id;
  final String name;
  final String createdAt;
  final String appliedAt;
  final bool isApplied;
  final String note;
  final List<TkbClassItem> classes;
  final List<TkbTeacherItem> teachers;
  final List<TkbAssignment> assignments;
  final TkbSlotConfig slotConfig;
  final TkbConstraintConfig constraints;
  final List<TkbTeacherRule> teacherRules;
  final List<TkbSharedResourceRule> resourceRules;
  final List<TkbSlotEntry> entries;
  final int score;
  final List<String> warnings;

  const SavedTimetableBatch({
    required this.id,
    required this.name,
    required this.createdAt,
    this.appliedAt = '',
    this.isApplied = false,
    this.note = '',
    this.classes = const [],
    this.teachers = const [],
    this.assignments = const [],
    required this.slotConfig,
    this.constraints = const TkbConstraintConfig(),
    this.teacherRules = const [],
    this.resourceRules = const [],
    this.entries = const [],
    this.score = 0,
    this.warnings = const [],
  });

  SavedTimetableBatch copyWith({
    String? id,
    String? name,
    String? createdAt,
    String? appliedAt,
    bool? isApplied,
    String? note,
    List<TkbClassItem>? classes,
    List<TkbTeacherItem>? teachers,
    List<TkbAssignment>? assignments,
    TkbSlotConfig? slotConfig,
    TkbConstraintConfig? constraints,
    List<TkbTeacherRule>? teacherRules,
    List<TkbSharedResourceRule>? resourceRules,
    List<TkbSlotEntry>? entries,
    int? score,
    List<String>? warnings,
  }) {
    return SavedTimetableBatch(
      id: id ?? this.id,
      name: name ?? this.name,
      createdAt: createdAt ?? this.createdAt,
      appliedAt: appliedAt ?? this.appliedAt,
      isApplied: isApplied ?? this.isApplied,
      note: note ?? this.note,
      classes: classes ?? this.classes,
      teachers: teachers ?? this.teachers,
      assignments: assignments ?? this.assignments,
      slotConfig: slotConfig ?? this.slotConfig,
      constraints: constraints ?? this.constraints,
      teacherRules: teacherRules ?? this.teacherRules,
      resourceRules: resourceRules ?? this.resourceRules,
      entries: entries ?? this.entries,
      score: score ?? this.score,
      warnings: warnings ?? this.warnings,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAt': createdAt,
        'appliedAt': appliedAt,
        'isApplied': isApplied,
        'note': note,
        'classes': classes.map((e) => e.toJson()).toList(),
        'teachers': teachers.map((e) => e.toJson()).toList(),
        'assignments': assignments.map((e) => e.toJson()).toList(),
        'slotConfig': slotConfig.toJson(),
        'constraints': constraints.toJson(),
        'teacherRules': teacherRules.map((e) => e.toJson()).toList(),
        'resourceRules': resourceRules.map((e) => e.toJson()).toList(),
        'entries': entries.map((e) => e.toJson()).toList(),
        'score': score,
        'warnings': warnings,
      };

  factory SavedTimetableBatch.fromJson(Map<String, dynamic> j) =>
      SavedTimetableBatch(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? 'Đợt TKB').toString(),
        createdAt: (j['createdAt'] ?? '').toString(),
        appliedAt: (j['appliedAt'] ?? '').toString(),
        isApplied: j['isApplied'] == true,
        note: (j['note'] ?? '').toString(),
        classes: (j['classes'] is List)
            ? (j['classes'] as List)
                .whereType<Map>()
                .map((e) => TkbClassItem.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : const [],
        teachers: (j['teachers'] is List)
            ? (j['teachers'] as List)
                .whereType<Map>()
                .map((e) => TkbTeacherItem.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : const [],
        assignments: (j['assignments'] is List)
            ? (j['assignments'] as List)
                .whereType<Map>()
                .map((e) => TkbAssignment.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : const [],
        slotConfig: j['slotConfig'] is Map
            ? TkbSlotConfig.fromJson(Map<String, dynamic>.from(j['slotConfig'] as Map))
            : TkbSlotConfig.presetSchoolCustomSat(),
        constraints: j['constraints'] is Map
            ? TkbConstraintConfig.fromJson(
                Map<String, dynamic>.from(j['constraints'] as Map))
            : const TkbConstraintConfig(),
        teacherRules: (j['teacherRules'] is List)
            ? (j['teacherRules'] as List)
                .whereType<Map>()
                .map((e) => TkbTeacherRule.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : const [],
        resourceRules: (j['resourceRules'] is List)
            ? (j['resourceRules'] as List)
                .whereType<Map>()
                .map((e) =>
                    TkbSharedResourceRule.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : const [],
        entries: (j['entries'] is List)
            ? (j['entries'] as List)
                .whereType<Map>()
                .map((e) => TkbSlotEntry.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : const [],
        score: (j['score'] as num?)?.toInt() ?? 0,
        warnings: (j['warnings'] is List)
            ? (j['warnings'] as List).map((e) => e.toString()).toList()
            : const [],
      );

  static String encodeList(List<SavedTimetableBatch> list) =>
      jsonEncode(list.map((e) => e.toJson()).toList());

  static List<SavedTimetableBatch> decodeList(String raw) {
    if (raw.trim().isEmpty) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    return decoded
        .whereType<Map>()
        .map((e) => SavedTimetableBatch.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }
}
