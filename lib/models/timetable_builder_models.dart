import '../services/law_update_service.dart';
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
  'GDĐP',
  'Vật lí',
  'Hóa học',
  'Sinh học',
  'Lịch sử',
  'Địa lí',
  'Tiếng Việt',
  'Đạo đức',
  'Tự nhiên và Xã hội',
  'Khoa học',
  'Tin học và Công nghệ',
  'Nghệ thuật',
  'Giáo dục kinh tế và pháp luật',
  'Giáo dục quốc phòng và an ninh',
  'Chuyên đề học tập',
];

/// Xác định cấp học từ khối ('1'..'5' -> 'th', '6'..'9' -> 'thcs', '10'..'12' -> 'thpt').
String tkbLevelForGrade(String grade) {
  final g = int.tryParse(grade.trim()) ?? 0;
  if (g >= 1 && g <= 5) return 'th';
  if (g >= 6 && g <= 9) return 'thcs';
  if (g >= 10 && g <= 12) return 'thpt';
  return 'thcs';
}

/// Định mức chuẩn tiết dạy/tuần của GV theo Thông tư 99/2026/TT-BGDĐT (hiệu lực 30/11/2026)
/// (Tiểu học: 24t, THCS: 20t, THPT: 18t).
int tkbDefaultStandardPeriodsForGrade(String grade) {
  return LawUpdateService.quotaForLevel(tkbLevelForGrade(grade));
}

/// Danh sách Học kì / Giai đoạn áp dụng cho TKB.
const List<Map<String, String>> kTkbTerms = [
  {'key': 'hk1', 'label': 'Học kì 1', 'short': 'HK1'},
  {'key': 'hk2', 'label': 'Học kì 2', 'short': 'HK2'},
  {'key': 'hk1_p1', 'label': 'HK1 - Đợt 1', 'short': 'HK1 Đ1'},
  {'key': 'hk1_p2', 'label': 'HK1 - Đợt 2', 'short': 'HK1 Đ2'},
  {'key': 'hk2_p1', 'label': 'HK2 - Đợt 1', 'short': 'HK2 Đ1'},
  {'key': 'hk2_p2', 'label': 'HK2 - Đợt 2', 'short': 'HK2 Đ2'},
  {'key': 'all', 'label': 'Cả năm', 'short': 'Cả năm'},
];

String tkbTermLabel(String key) {
  for (final t in kTkbTerms) {
    if (t['key'] == key) return t['label']!;
  }
  return 'Học kì 1';
}

String tkbTermShortLabel(String key) {
  for (final t in kTkbTerms) {
    if (t['key'] == key) return t['short']!;
  }
  return 'HK1';
}

/// Phân môn mặc định của các môn tích hợp (GDPT 2018).
const Map<String, List<String>> kIntegratedSubSubjects = {
  'Khoa học tự nhiên': ['Vật lí', 'Hóa học', 'Sinh học'],
  'Lịch sử và Địa lí': ['Lịch sử', 'Địa lí'],
  'Nghệ thuật': ['Âm nhạc', 'Mĩ thuật'],
  'Hoạt động trải nghiệm': ['Sinh hoạt dưới cờ', 'Sinh hoạt lớp'],
  'Hoạt động trải nghiệm, hướng nghiệp': [
    'Sinh hoạt dưới cờ',
    'Sinh hoạt lớp',
  ],
};

List<String> tkbSubSubjectsFor(String subject) {
  final lower = subject.trim().toLowerCase();
  for (final entry in kIntegratedSubSubjects.entries) {
    if (entry.key.toLowerCase() == lower) return entry.value;
  }
  if (lower.contains('khoa học tự nhiên') || lower == 'khtn') {
    return kIntegratedSubSubjects['Khoa học tự nhiên']!;
  }
  if (lower.contains('lịch sử') && lower.contains('địa')) {
    return kIntegratedSubSubjects['Lịch sử và Địa lí']!;
  }
  if (lower == 'nghệ thuật') {
    return kIntegratedSubSubjects['Nghệ thuật']!;
  }
  if (lower.contains('trải nghiệm')) {
    return kIntegratedSubSubjects['Hoạt động trải nghiệm']!;
  }
  return const [];
}

/// Nhãn môn học gọn trên ô lưới TKB:
/// - Nếu có phân môn -> chỉ hiện tên phân môn (VD: Vật lí, Âm nhạc, Chủ đề).
/// - Nếu không có phân môn -> rút gọn tên môn quá dài (LS&ĐL, KHTN, GDĐP, GDTC, HĐTN).
String tkbGridSubjectLabel(String subject, [String subSubject = '']) {
  final sub = subSubject.trim();
  final subLow = sub.toLowerCase();
  if (sub.isNotEmpty && subLow != 'chủ đề') return sub;
  final s = subject.trim();
  final low = s.toLowerCase();
  if (low.contains('lịch sử') && low.contains('địa')) return 'LS&ĐL';
  if (low.contains('khoa học tự nhiên')) return 'KHTN';
  if (low.contains('địa phương') || low == 'gdđp' || low == 'gddp') return 'GDĐP';
  if (low.contains('giáo dục thể chất')) return 'GDTC';
  if (low.contains('hoạt động trải nghiệm') || low.startsWith('hđtn')) {
    return 'HĐTN, HN';
  }
  return s;
}

String tkbFormatSubjectDisplay(String subject, String subSubject) {
  final s = subject.trim();
  final sub = subSubject.trim();
  final lower = s.toLowerCase();
  if (lower.contains('hoạt động trải nghiệm') || lower.startsWith('hđtn')) {
    if (sub.isEmpty || sub.toLowerCase() == 'chủ đề') return 'HĐTN, HN';
  }
  if (lower.contains('địa phương') || lower == 'gdđp' || lower == 'gddp') {
    return sub.isEmpty ? 'GDĐP' : 'GDĐP ($sub)';
  }
  if (sub.isEmpty) return s;
  String shortParent = s;
  if (lower.contains('khoa học tự nhiên') || lower == 'khtn') {
    shortParent = 'KHTN';
  } else if (lower.contains('lịch sử') && lower.contains('địa')) {
    shortParent = 'LS&ĐL';
  } else if (lower.contains('hoạt động trải nghiệm') || lower.startsWith('hđtn')) {
    shortParent = 'HĐTN, HN';
  } else if (lower == 'nghệ thuật') {
    shortParent = 'NT';
  }
  String shortSub = sub;
  if (sub == 'Vật lí') shortSub = 'Lí';
  if (sub == 'Hóa học') shortSub = 'Hóa';
  if (sub == 'Sinh học') shortSub = 'Sinh';
  if (sub == 'Lịch sử') shortSub = 'Sử';
  if (sub == 'Địa lí') shortSub = 'Địa';
  if (sub == 'Sinh hoạt dưới cờ') shortSub = 'Chào cờ';
  if (sub == 'Sinh hoạt lớp') shortSub = 'SHL';
  return '$shortParent ($shortSub)';
}

/// Khung số tiết tham khảo GDPT 2018 (THCS) theo HK1 & HK2.
const List<Map<String, dynamic>> kGdpt2018ThcsTermPresets = [
  {'subject': 'Toán', 'subSubject': '', 'hk1': 4, 'hk2': 4},
  {'subject': 'Ngữ văn', 'subSubject': '', 'hk1': 4, 'hk2': 4},
  {'subject': 'Tiếng Anh', 'subSubject': '', 'hk1': 3, 'hk2': 3},
  {'subject': 'Khoa học tự nhiên', 'subSubject': 'Vật lí', 'hk1': 2, 'hk2': 1},
  {'subject': 'Khoa học tự nhiên', 'subSubject': 'Hóa học', 'hk1': 1, 'hk2': 2},
  {'subject': 'Khoa học tự nhiên', 'subSubject': 'Sinh học', 'hk1': 1, 'hk2': 1},
  {'subject': 'Lịch sử và Địa lí', 'subSubject': 'Lịch sử', 'hk1': 2, 'hk2': 1},
  {'subject': 'Lịch sử và Địa lí', 'subSubject': 'Địa lí', 'hk1': 1, 'hk2': 2},
  {'subject': 'GDCD', 'subSubject': '', 'hk1': 1, 'hk2': 1},
  {'subject': 'Tin học', 'subSubject': '', 'hk1': 1, 'hk2': 1},
  {'subject': 'Công nghệ', 'subSubject': '', 'hk1': 1, 'hk2': 1},
  {'subject': 'Giáo dục thể chất', 'subSubject': '', 'hk1': 2, 'hk2': 2},
  {'subject': 'Nghệ thuật', 'subSubject': 'Âm nhạc', 'hk1': 1, 'hk2': 1},
  {'subject': 'Nghệ thuật', 'subSubject': 'Mĩ thuật', 'hk1': 1, 'hk2': 1},
  {'subject': 'GDĐP', 'subSubject': '', 'hk1': 1, 'hk2': 1},
  {'subject': 'Hoạt động trải nghiệm', 'subSubject': '', 'hk1': 1, 'hk2': 1},
];

/// Loại bỏ đuôi tên tài khoản vnEdu (VD: " - muonghai8589_gmail.com") khỏi họ tên GV.
String tkbCleanTeacherName(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return '';
  s = s.replaceAll(
    RegExp(r'\s*[-–—]\s*[a-zA-Z0-9._%+-]+(?:@|_gmail\.com|_yahoo|_outlook|_vnedu)[a-zA-Z0-9._-]*\s*$',
        caseSensitive: false),
    '',
  );
  s = s.replaceAll(RegExp(r'\s*[-–—]\s*[a-z0-9_.-]{4,}\s*$'), '');
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Tên hiển thị ngắn của GV trên lưới TKB lớp (ưu tiên tên tùy chỉnh;
/// nếu chưa đặt và có >= 2 GV trùng tên chính -> tự ghép thêm tên đệm để phân biệt).
String tkbTeacherDisplayName(
  String teacherId,
  String fallbackFullName,
  List<TkbTeacherItem> teachers,
) {
  TkbTeacherItem? found;
  if (teacherId.isNotEmpty) {
    for (final t in teachers) {
      if (t.id == teacherId) {
        found = t;
        break;
      }
    }
  }
  final full = tkbCleanTeacherName(found?.name ?? fallbackFullName);
  if (found != null && found.displayName.trim().isNotEmpty) {
    return found.displayName.trim();
  }
  if (found != null && found.isPlaceholder) {
    return found.name.trim();
  }
  if (full.isEmpty) return '';
  final parts = full.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (parts.length <= 1) return full;
  final last = parts.last;
  // Kiểm tra có GV khác trùng tên chính không
  int sameLastCount = 0;
  for (final t in teachers) {
    final p = tkbCleanTeacherName(t.name).split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (p.isNotEmpty && p.last.toLowerCase() == last.toLowerCase()) {
      sameLastCount++;
    }
  }
  if (sameLastCount >= 2 && parts.length >= 2) {
    return '${parts[parts.length - 2]} $last';
  }
  return last;
}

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

const List<String> kCommonCrossSubjects = [
  'GDĐP',
  'Hoạt động trải nghiệm',
  'GDCD',
  'Tin học',
  'Công nghệ',
  'Nghệ thuật',
  'Lịch sử và Địa lí',
  'Khoa học tự nhiên',
  'Giáo dục thể chất',
];

class TkbTeacherItem {
  final String id;
  final String name;
  final String displayName; // Tên hiển thị ngắn trên TKB lớp (tránh trùng tên)
  final String department;
  final int standardPeriodsPerWeek; // 0 = tự động theo cấp học TT 99/2026 (TH:24, THCS:20, THPT:18); >0 = định mức riêng (GVCN/BGH/kiêm nhiệm)
  final int maxPeriodsPerWeek; // Trần tối đa (tăng giờ), 0 = tự tính (chuẩn + 4, không quá +50% TT 99/2026)
  final String appointedLevel; // '' (Tự động) | 'th' (Tiểu học 23t) | 'thcs' (THCS 19t) | 'thpt' (THPT 17t)
  final String schoolRole; // '' (GV) | 'principal' (Hiệu trưởng 2t) | 'vice_principal' (Phó HT 4t) | 'dept_head' (Tổ trưởng -3t) | 'dept_deputy' (Tổ phó -1t)
  final int extraReductionPeriods; // Tiết giảm kiêm nhiệm khác (Công đoàn, Đoàn Đội, thiết bị, tập sự, con nhỏ...)
  final int maxPeriodsPerDay; // 0 = theo mặc định chung
  final int maxConsecutivePeriods; // 0 = theo mặc định chung
  final String homeroomClassId;
  final String mainSubject; // Môn dạy chính (VD: Toán, Khoa học tự nhiên...)
  final String mainSubSubject; // Phân môn chính nếu dạy môn tích hợp (VD: Vật lí, Lịch sử...)
  final List<String> preferredGrades; // Khối ưu tiên (VD: ['6', '7']), rỗng = mọi khối
  final List<String> crossSubjects; // Các môn có thể dạy kiêm nhiệm / dạy chéo
  final bool isPlaceholder; // true = GV giữ chỗ [Chờ GV - Tên môn]

  const TkbTeacherItem({
    required this.id,
    required this.name,
    this.displayName = '',
    this.department = '',
    this.standardPeriodsPerWeek = 0,
    this.maxPeriodsPerWeek = 0,
    this.appointedLevel = '',
    this.schoolRole = '',
    this.extraReductionPeriods = 0,
    this.maxPeriodsPerDay = 0,
    this.maxConsecutivePeriods = 0,
    this.homeroomClassId = '',
    this.mainSubject = '',
    this.mainSubSubject = '',
    this.preferredGrades = const [],
    this.crossSubjects = const [],
    this.isPlaceholder = false,
  });

  String get mainSubjectDisplay => mainSubject.trim().isEmpty
      ? ''
      : (mainSubSubject.trim().isNotEmpty
          ? '${tkbGridSubjectLabel(mainSubject)} - ${mainSubSubject.trim()}'
          : mainSubject.trim());

  bool get isBghRole =>
      schoolRole == 'principal' ||
      schoolRole == 'vice_principal' ||
      schoolRole == 'vice_principal_branch';

  int get effectiveStandardPeriods {
    final bool legacyHardcoded = (standardPeriodsPerWeek == 19 ||
            standardPeriodsPerWeek == 23 ||
            standardPeriodsPerWeek == 17) &&
        appointedLevel.isEmpty;
    if (standardPeriodsPerWeek > 0 && !legacyHardcoded) {
      return standardPeriodsPerWeek;
    }
    if (schoolRole == 'principal') return 2;
    if (schoolRole == 'vice_principal_branch') return 3;
    if (schoolRole == 'vice_principal') return 4;
    if (schoolRole == 'tpt') return 8;
    int base = 20;
    if (appointedLevel.isNotEmpty) {
      base = tkbStandardPeriodsForLevel(appointedLevel);
    } else if (preferredGrades.isNotEmpty) {
      base = tkbStandardPeriodsForLevel(
          tkbSchoolLevelFromGrade(preferredGrades.first));
    }
    if (schoolRole == 'dept_head') base -= 3;
    if (schoolRole == 'dept_deputy') base -= 1;
    if (homeroomClassId.isNotEmpty) base -= 4;
    if (extraReductionPeriods > 0) base -= extraReductionPeriods;
    return base.clamp(2, 30).toInt();
  }

  /// Trần tăng giờ tối đa theo Khoản 2 Điều 3 TT 99/2026/TT-BGDĐT (không quá +50%/tuần).
  int get legalMaxPeriodsPerWeek => (effectiveStandardPeriods * 1.5).floor();

  int get effectiveOvertimeCap => maxPeriodsPerWeek > 0
      ? maxPeriodsPerWeek
      : (effectiveStandardPeriods + 4)
          .clamp(effectiveStandardPeriods, legalMaxPeriodsPerWeek)
          .toInt();

  TkbTeacherItem copyWith({
    String? id,
    String? name,
    String? displayName,
    String? department,
    int? standardPeriodsPerWeek,
    int? maxPeriodsPerWeek,
    String? appointedLevel,
    String? schoolRole,
    int? extraReductionPeriods,
    int? maxPeriodsPerDay,
    int? maxConsecutivePeriods,
    String? homeroomClassId,
    String? mainSubject,
    String? mainSubSubject,
    List<String>? preferredGrades,
    List<String>? crossSubjects,
    bool? isPlaceholder,
  }) {
    return TkbTeacherItem(
      id: id ?? this.id,
      name: name ?? this.name,
      displayName: displayName ?? this.displayName,
      department: department ?? this.department,
      standardPeriodsPerWeek:
          standardPeriodsPerWeek ?? this.standardPeriodsPerWeek,
      maxPeriodsPerWeek: maxPeriodsPerWeek ?? this.maxPeriodsPerWeek,
      appointedLevel: appointedLevel ?? this.appointedLevel,
      schoolRole: schoolRole ?? this.schoolRole,
      extraReductionPeriods: extraReductionPeriods ?? this.extraReductionPeriods,
      maxPeriodsPerDay: maxPeriodsPerDay ?? this.maxPeriodsPerDay,
      maxConsecutivePeriods: maxConsecutivePeriods ?? this.maxConsecutivePeriods,
      homeroomClassId: homeroomClassId ?? this.homeroomClassId,
      mainSubject: mainSubject ?? this.mainSubject,
      mainSubSubject: mainSubSubject ?? this.mainSubSubject,
      preferredGrades: preferredGrades ?? this.preferredGrades,
      crossSubjects: crossSubjects ?? this.crossSubjects,
      isPlaceholder: isPlaceholder ?? this.isPlaceholder,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'displayName': displayName,
        'department': department,
        'standardPeriodsPerWeek': standardPeriodsPerWeek,
        'maxPeriodsPerWeek': maxPeriodsPerWeek,
        'appointedLevel': appointedLevel,
        'schoolRole': schoolRole,
        'extraReductionPeriods': extraReductionPeriods,
        'maxPeriodsPerDay': maxPeriodsPerDay,
        'maxConsecutivePeriods': maxConsecutivePeriods,
        'homeroomClassId': homeroomClassId,
        'mainSubject': mainSubject,
        'mainSubSubject': mainSubSubject,
        'preferredGrades': preferredGrades,
        'crossSubjects': crossSubjects,
        'isPlaceholder': isPlaceholder,
      };

  factory TkbTeacherItem.fromJson(Map<String, dynamic> j) => TkbTeacherItem(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        displayName: (j['displayName'] ?? '').toString(),
        department: (j['department'] ?? '').toString(),
        standardPeriodsPerWeek:
            (j['standardPeriodsPerWeek'] as num?)?.toInt() ?? 0,
        maxPeriodsPerWeek: (j['maxPeriodsPerWeek'] as num?)?.toInt() ?? 0,
        appointedLevel: (j['appointedLevel'] ?? '').toString(),
        schoolRole: (j['schoolRole'] ?? '').toString(),
        extraReductionPeriods: (j['extraReductionPeriods'] as num?)?.toInt() ?? 0,
        maxPeriodsPerDay: (j['maxPeriodsPerDay'] as num?)?.toInt() ?? 0,
        maxConsecutivePeriods: (j['maxConsecutivePeriods'] as num?)?.toInt() ?? 0,
        homeroomClassId: (j['homeroomClassId'] ?? '').toString(),
        mainSubject: (j['mainSubject'] ?? '').toString(),
        mainSubSubject: (j['mainSubSubject'] ?? '').toString(),
        preferredGrades: (j['preferredGrades'] as List?)
                ?.map((e) => e.toString())
                .where((e) => e.trim().isNotEmpty)
                .toList() ??
            const [],
        crossSubjects: (j['crossSubjects'] as List?)
                ?.map((e) => e.toString())
                .where((e) => e.trim().isNotEmpty)
                .toList() ??
            const [],
        isPlaceholder: j['isPlaceholder'] == true,
      );
}

class TkbAssignment {
  final String id;
  final String teacherId;
  final String teacherName;
  final String subject;
  final String subSubject; // Phân môn (VD: Vật lí / Hóa học / Sinh học; rỗng = cả môn)
  final String grade; // Khối dạy (vd '6', '7', '8', '9'); rỗng = mọi khối
  final List<String> classIds; // Rỗng = áp dụng cả khối!
  final int periodsPerWeek; // Số tiết mặc định / tuần / lớp
  final Map<String, int> periodsByTerm; // Số tiết riêng theo kì/đợt (VD: {'hk1': 2, 'hk2': 1})
  final int doublePeriodCount; // Số cặp tiết đôi (KT 2 tiết / thực hành / Văn-Toán)
  final String roomGroup; // Phòng bộ môn / sân tập (rỗng nếu phòng lớp thường)
  final String preferredSession; // 'any' | 'morning' | 'afternoon'
  final String campus; // Điểm trường (rỗng = theo lớp)

  const TkbAssignment({
    required this.id,
    required this.teacherId,
    required this.teacherName,
    required this.subject,
    this.subSubject = '',
    this.grade = '',
    this.classIds = const [],
    this.periodsPerWeek = 2,
    this.periodsByTerm = const {},
    this.doublePeriodCount = 0,
    this.roomGroup = '',
    this.preferredSession = 'any',
    this.campus = '',
  });

  String get displaySubject => tkbFormatSubjectDisplay(subject, subSubject);
  /// Trên ô TKB chỉ hiển thị tên phân môn nếu có.
  String get gridSubjectLabel => tkbGridSubjectLabel(subject, subSubject);

  /// Số tiết/tuần/lớp áp dụng cho kì/đợt đang chọn (hỗ trợ 0 = nghỉ kì/đợt đó).
  int effectivePeriodsForTerm(String termKey) {
    if (termKey != 'all') {
      if (periodsByTerm.containsKey(termKey)) {
        return periodsByTerm[termKey]!.clamp(0, 12).toInt();
      }
      if (termKey.startsWith('hk1_') && periodsByTerm.containsKey('hk1')) {
        return periodsByTerm['hk1']!.clamp(0, 12).toInt();
      }
      if (termKey.startsWith('hk2_') && periodsByTerm.containsKey('hk2')) {
        return periodsByTerm['hk2']!.clamp(0, 12).toInt();
      }
    }
    return periodsPerWeek.clamp(0, 12).toInt();
  }

  /// Nhãn tóm tắt số tiết theo HK1/HK2 nếu có tách riêng.
  String get termSummaryLabel {
    if (periodsByTerm.isEmpty) return '';
    final parts = <String>[];
    for (final t in kTkbTerms) {
      final k = t['key']!;
      if (k == 'all') continue;
      if (periodsByTerm.containsKey(k)) {
        parts.add('${t['short']}: ${periodsByTerm[k]}t');
      }
    }
    return parts.join(' • ');
  }

  TkbAssignment copyWith({
    String? id,
    String? teacherId,
    String? teacherName,
    String? subject,
    String? subSubject,
    String? grade,
    List<String>? classIds,
    int? periodsPerWeek,
    Map<String, int>? periodsByTerm,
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
      subSubject: subSubject ?? this.subSubject,
      grade: grade ?? this.grade,
      classIds: classIds ?? this.classIds,
      periodsPerWeek: periodsPerWeek ?? this.periodsPerWeek,
      periodsByTerm: periodsByTerm ?? this.periodsByTerm,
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
        'subSubject': subSubject,
        'grade': grade,
        'classIds': classIds,
        'periodsPerWeek': periodsPerWeek,
        'periodsByTerm': periodsByTerm,
        'doublePeriodCount': doublePeriodCount,
        'roomGroup': roomGroup,
        'preferredSession': preferredSession,
        'campus': campus,
      };

  factory TkbAssignment.fromJson(Map<String, dynamic> j) {
    final pbt = <String, int>{};
    if (j['periodsByTerm'] is Map) {
      (j['periodsByTerm'] as Map).forEach((k, v) {
        final iv = (v as num?)?.toInt();
        if (iv != null) pbt[k.toString()] = iv;
      });
    }
    return TkbAssignment(
      id: (j['id'] ?? '').toString(),
      teacherId: (j['teacherId'] ?? '').toString(),
      teacherName: (j['teacherName'] ?? '').toString(),
      subject: (j['subject'] ?? '').toString(),
      subSubject: (j['subSubject'] ?? '').toString(),
      grade: (j['grade'] ?? '').toString(),
      classIds: (j['classIds'] is List)
          ? (j['classIds'] as List).map((e) => e.toString()).toList()
          : const [],
      periodsPerWeek: (j['periodsPerWeek'] as num?)?.toInt() ?? 2,
      periodsByTerm: pbt,
      doublePeriodCount: (j['doublePeriodCount'] as num?)?.toInt() ?? 0,
      roomGroup: (j['roomGroup'] ?? '').toString(),
      preferredSession: (j['preferredSession'] ?? 'any').toString(),
      campus: (j['campus'] ?? '').toString(),
    );
  }
}

class TkbDaySessionSpec {
  final int day; // 2..7
  final int morningPeriods; // 0..5
  final int afternoonPeriods; // 0..5
  final Map<String, int> gradeMorningOverrides; // e.g. {'6': 2, '7': 2, '8': 3, '9': 3}
  final Map<String, int> gradeAfternoonOverrides;
  final bool lockMorning; // Khóa cứng buổi Sáng (toàn trường học kín cùng nhau)
  final bool lockAfternoon; // Khóa cứng buổi Chiều (toàn trường học kín cùng nhau)

  const TkbDaySessionSpec({
    required this.day,
    this.morningPeriods = 5,
    this.afternoonPeriods = 0,
    this.gradeMorningOverrides = const {},
    this.gradeAfternoonOverrides = const {},
    this.lockMorning = false,
    this.lockAfternoon = false,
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

  bool get hasMorningActive =>
      morningPeriods > 0 || gradeMorningOverrides.values.any((v) => v > 0);

  bool get hasAfternoonActive =>
      afternoonPeriods > 0 || gradeAfternoonOverrides.values.any((v) => v > 0);

  bool isLocked(String session) =>
      session == 'morning' ? lockMorning : lockAfternoon;

  TkbDaySessionSpec copyWith({
    int? day,
    int? morningPeriods,
    int? afternoonPeriods,
    Map<String, int>? gradeMorningOverrides,
    Map<String, int>? gradeAfternoonOverrides,
    bool? lockMorning,
    bool? lockAfternoon,
  }) {
    return TkbDaySessionSpec(
      day: day ?? this.day,
      morningPeriods: morningPeriods ?? this.morningPeriods,
      afternoonPeriods: afternoonPeriods ?? this.afternoonPeriods,
      gradeMorningOverrides: gradeMorningOverrides ?? this.gradeMorningOverrides,
      gradeAfternoonOverrides: gradeAfternoonOverrides ?? this.gradeAfternoonOverrides,
      lockMorning: lockMorning ?? this.lockMorning,
      lockAfternoon: lockAfternoon ?? this.lockAfternoon,
    );
  }

  Map<String, dynamic> toJson() => {
        'day': day,
        'morningPeriods': morningPeriods,
        'afternoonPeriods': afternoonPeriods,
        'gradeMorningOverrides': gradeMorningOverrides,
        'gradeAfternoonOverrides': gradeAfternoonOverrides,
        'lockMorning': lockMorning,
        'lockAfternoon': lockAfternoon,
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
        lockMorning: j['lockMorning'] == true,
        lockAfternoon: j['lockAfternoon'] == true,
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

  /// Preset 1: Mẫu trường lệch tiết T7 (Chiều T2: 5t, Chiều T3: 2t [mở], Sáng T3–T6: 5t, Sáng T7: 2–3t)
  factory TkbSlotConfig.presetSchoolCustomSat() => const TkbSlotConfig(
        presetId: 'truong_lech_t7',
        days: [
          TkbDaySessionSpec(day: 2, morningPeriods: 0, afternoonPeriods: 5, lockAfternoon: true),
          TkbDaySessionSpec(day: 3, morningPeriods: 5, afternoonPeriods: 2, lockMorning: true, lockAfternoon: false),
          TkbDaySessionSpec(day: 4, morningPeriods: 5, afternoonPeriods: 0, lockMorning: true),
          TkbDaySessionSpec(day: 5, morningPeriods: 5, afternoonPeriods: 0, lockMorning: true),
          TkbDaySessionSpec(day: 6, morningPeriods: 5, afternoonPeriods: 0, lockMorning: true),
          TkbDaySessionSpec(
            day: 7,
            morningPeriods: 3,
            afternoonPeriods: 0,
            gradeMorningOverrides: {'6': 2, '7': 2, '8': 3, '9': 3},
            lockMorning: true,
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

  /// Preset 2: Chuẩn 1 buổi Sáng T2–T7 (mỗi buổi 5 tiết, T7 4 tiết [mở])
  factory TkbSlotConfig.presetMorningMonSat() => const TkbSlotConfig(
        presetId: 'sang_t2_t7',
        days: [
          TkbDaySessionSpec(day: 2, morningPeriods: 5, afternoonPeriods: 0, lockMorning: true),
          TkbDaySessionSpec(day: 3, morningPeriods: 5, afternoonPeriods: 0, lockMorning: true),
          TkbDaySessionSpec(day: 4, morningPeriods: 5, afternoonPeriods: 0, lockMorning: true),
          TkbDaySessionSpec(day: 5, morningPeriods: 5, afternoonPeriods: 0, lockMorning: true),
          TkbDaySessionSpec(day: 6, morningPeriods: 5, afternoonPeriods: 0, lockMorning: true),
          TkbDaySessionSpec(day: 7, morningPeriods: 4, afternoonPeriods: 0, lockMorning: false),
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

  /// Preset 3: 2 buổi T2–T6 (Sáng 4 tiết, Chiều 3 tiết, Chiều T6 2t [mở], nghỉ Thứ 7)
  factory TkbSlotConfig.presetTwoSessionsMonFri() => const TkbSlotConfig(
        presetId: 'hai_buoi_t2_t6',
        days: [
          TkbDaySessionSpec(day: 2, morningPeriods: 4, afternoonPeriods: 3, lockMorning: true, lockAfternoon: true),
          TkbDaySessionSpec(day: 3, morningPeriods: 4, afternoonPeriods: 3, lockMorning: true, lockAfternoon: true),
          TkbDaySessionSpec(day: 4, morningPeriods: 4, afternoonPeriods: 3, lockMorning: true, lockAfternoon: true),
          TkbDaySessionSpec(day: 5, morningPeriods: 4, afternoonPeriods: 3, lockMorning: true, lockAfternoon: true),
          TkbDaySessionSpec(day: 6, morningPeriods: 4, afternoonPeriods: 2, lockMorning: true, lockAfternoon: false),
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

  bool isSessionActive(int day, String session) {
    final spec = daySpec(day);
    return session == 'morning' ? spec.hasMorningActive : spec.hasAfternoonActive;
  }

  bool isSessionLocked(int day, String session) {
    if (!isSessionActive(day, session)) return false;
    return daySpec(day).isLocked(session);
  }

  int get activeSessionCount {
    int c = 0;
    for (int d = 2; d <= 7; d++) {
      if (isSessionActive(d, 'morning')) c++;
      if (isSessionActive(d, 'afternoon')) c++;
    }
    return c;
  }

  int get lockedSessionCount {
    int c = 0;
    for (int d = 2; d <= 7; d++) {
      if (isSessionLocked(d, 'morning')) c++;
      if (isSessionLocked(d, 'afternoon')) c++;
    }
    return c;
  }

  int get unlockedActiveSessionCount => activeSessionCount - lockedSessionCount;

  /// Phải để mở ít nhất 1 buổi có tiết để các lớp linh hoạt (chỉ lệch tối đa 1 buổi).
  bool canLockSession(int day, String session) {
    if (!isSessionActive(day, session)) return false;
    if (isSessionLocked(day, session)) return true;
    return unlockedActiveSessionCount > 1;
  }

  List<String> get unlockedActiveLabels {
    final out = <String>[];
    for (int d = 2; d <= 7; d++) {
      if (isSessionActive(d, 'morning') && !isSessionLocked(d, 'morning')) {
        out.add('S.T$d');
      }
      if (isSessionActive(d, 'afternoon') && !isSessionLocked(d, 'afternoon')) {
        out.add('C.T$d');
      }
    }
    return out;
  }

  int totalPeriodsForGrade(String grade) {
    int sum = 0;
    for (int d = 2; d <= 7; d++) {
      final spec = daySpec(d);
      sum += spec.morningForGrade(grade) + spec.afternoonForGrade(grade);
    }
    return sum;
  }

  /// Tự động làm sạch khóa ở buổi 0 tiết & đảm bảo luôn còn ít nhất 1 buổi có tiết được mở.
  TkbSlotConfig ensureValidLocks() {
    var nextDays = days.map((d) {
      return d.copyWith(
        lockMorning: d.hasMorningActive ? d.lockMorning : false,
        lockAfternoon: d.hasAfternoonActive ? d.lockAfternoon : false,
      );
    }).toList();

    var candidate = copyWith(days: nextDays);
    if (candidate.activeSessionCount > 0 &&
        candidate.unlockedActiveSessionCount == 0) {
      // Tự động mở 1 buổi có ít tiết nhất (ưu tiên buổi chiều hoặc cuối tuần)
      int? pickDay;
      String? pickSes;
      int minP = 999;
      for (int d = 2; d <= 7; d++) {
        final spec = candidate.daySpec(d);
        if (spec.hasMorningActive) {
          final p = spec.morningPeriods > 0 ? spec.morningPeriods : 1;
          if (p <= minP) {
            minP = p;
            pickDay = d;
            pickSes = 'morning';
          }
        }
        if (spec.hasAfternoonActive) {
          final p = spec.afternoonPeriods > 0 ? spec.afternoonPeriods : 1;
          if (p <= minP) {
            minP = p;
            pickDay = d;
            pickSes = 'afternoon';
          }
        }
      }
      if (pickDay != null && pickSes != null) {
        nextDays = nextDays.map((d) {
          if (d.day != pickDay) return d;
          return pickSes == 'morning'
              ? d.copyWith(lockMorning: false)
              : d.copyWith(lockAfternoon: false);
        }).toList();
        candidate = candidate.copyWith(days: nextDays);
      }
    }
    return candidate;
  }

  /// Khóa cứng nhanh tất cả buổi có tiết trừ 1 buổi ngắn nhất (để cả trường lệch tối đa 1 buổi).
  TkbSlotConfig lockAllExceptShortest() {
    final lockedAll = days.map((d) {
      return d.copyWith(
        lockMorning: d.hasMorningActive,
        lockAfternoon: d.hasAfternoonActive,
      );
    }).toList();
    return copyWith(days: lockedAll).ensureValidLocks();
  }

  TkbSlotConfig unlockAllSessions() {
    final unlockedAll = days.map((d) {
      return d.copyWith(lockMorning: false, lockAfternoon: false);
    }).toList();
    return copyWith(days: unlockedAll);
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

  TkbTeacherRule copyWith({
    String? id,
    String? teacherId,
    String? teacherName,
    String? mode,
    int? day,
    String? session,
    List<int>? periods,
    String? reason,
  }) {
    return TkbTeacherRule(
      id: id ?? this.id,
      teacherId: teacherId ?? this.teacherId,
      teacherName: teacherName ?? this.teacherName,
      mode: mode ?? this.mode,
      day: day ?? this.day,
      session: session ?? this.session,
      periods: periods ?? this.periods,
      reason: reason ?? this.reason,
    );
  }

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
        maxConcurrent: ((j['maxConcurrent'] as num?)?.toInt() ?? 1).clamp(1, 20).toInt(),
      );
}


/// Chuẩn hóa tên môn học về khóa chuẩn (môn mẹ) để khớp chính xác định mức khối
/// bất kể tên viết tắt, khác biệt i/y hay phân môn con từ vnEdu (VD: KHTN/Lí-Hóa-Sinh,
/// LS&ĐL/Lịch sử-Địa lí, Nghệ thuật/Âm nhạc-Mĩ thuật, GDĐP, HĐTN...).
String tkbCanonicalSubjectKey(String raw) {
  var s = raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll('ý', 'í')
      .replaceAll('ỳ', 'ì')
      .replaceAll('ỷ', 'ỉ')
      .replaceAll('ỹ', 'ĩ')
      .replaceAll('ỵ', 'ị');
  if (s.isEmpty) return '';
  if (s == 'toán' || s == 'toán học') return 'toan';
  if (s == 'ngữ văn' || s == 'văn' || s == 'văn học') return 'nguvan';
  if (s == 'tiếng anh' ||
      s == 'anh văn' ||
      s == 'anh' ||
      s == 'ngoại ngữ' ||
      s == 'ngoại ngữ 1') {
    return 'tienganh';
  }
  if (s == 'khtn' ||
      s.contains('khoa học tự nhiên') ||
      s == 'vật lí' ||
      s == 'hóa học' ||
      s == 'hoá học' ||
      s == 'sinh học') {
    return 'khtn';
  }
  if (s == 'ls&đl' ||
      s == 'ls-đl' ||
      s == 'lsdl' ||
      (s.contains('lịch sử') && s.contains('địa lí')) ||
      s == 'lịch sử' ||
      s == 'địa lí') {
    return 'lsdl';
  }
  if (s == 'gdcd' || s.contains('giáo dục công dân')) return 'gdcd';
  if (s == 'tin học' || s == 'tin') return 'tinhoc';
  if (s == 'công nghệ') return 'congnghe';
  if (s == 'gdtc' ||
      s.contains('giáo dục thể chất') ||
      s == 'thể dục') {
    return 'gdtc';
  }
  if (s == 'nghệ thuật' ||
      s == 'âm nhạc' ||
      s == 'mĩ thuật' ||
      s == 'mỹ thuật') {
    return 'nghethuat';
  }
  if (s == 'gdđp' ||
      s == 'gddp' ||
      s.contains('địa phương')) {
    return 'gddp';
  }
  if (s == 'hđtn' ||
      s == 'hdtn' ||
      s.startsWith('hđtn') ||
      s.startsWith('hdtn') ||
      s.contains('trải nghiệm')) {
    return 'hdtn';
  }
  if (s == 'tiếng việt') return 'tiengviet';
  if (s == 'đạo đức') return 'daoduc';
  if (s.contains('tự nhiên và xã hội') || s == 'tnxh' || s == 'tn&xh') {
    return 'tnxh';
  }
  if (s == 'khoa học') return 'khoahoc';
  if (s.contains('tin học và công nghệ')) return 'tinhoccongnghe';
  if (s.contains('kinh tế và pháp luật') || s == 'gdktpl' || s == 'ktpl') {
    return 'gdktpl';
  }
  if (s.contains('quốc phòng') || s == 'gdqpan' || s == 'qpan') {
    return 'gdqpan';
  }
  if (s.contains('chuyên đề')) return 'chuyende';
  return s;
}

/// Môn vận động thể chất / quốc phòng (áp dụng quy tắc y tế học đường: tránh tiết 5 sáng, tiết 1 chiều, tối đa 1t/ngày).
bool tkbIsPhysicalSubject(String subject) {
  final k = tkbCanonicalSubjectKey(subject);
  return k == 'gdtc' || k == 'gdqpan';
}

/// Môn tư duy nặng (ưu tiên xếp tiết 1–3 buổi sáng, hạn chế xếp quá 3 tiết nặng liên tiếp).
bool tkbIsHeavySubject(String subject, [String subSubject = '']) {
  final k = tkbCanonicalSubjectKey(subject);
  if (k == 'toan' ||
      k == 'nguvan' ||
      k == 'tiengviet' ||
      k == 'tienganh' ||
      k == 'khtn' ||
      k == 'tinhoc' ||
      k == 'chuyende') {
    return true;
  }
  final sub = subSubject.trim().toLowerCase();
  if (sub.contains('vật lí') ||
      sub.contains('hóa học') ||
      sub.contains('hoá học') ||
      sub.contains('sinh học') ||
      sub.contains('tin học')) {
    return true;
  }
  return false;
}

/// Môn nhẹ / năng khiếu / giáo dục phẩm chất (phù hợp cuối buổi sáng hoặc buổi chiều).
bool tkbIsLightSubject(String subject, [String subSubject = '']) {
  final k = tkbCanonicalSubjectKey(subject);
  return k == 'nghethuat' ||
      k == 'daoduc' ||
      k == 'gdcd' ||
      k == 'gdktpl' ||
      k == 'gddp' ||
      k == 'hdtn' ||
      k == 'congnghe' ||
      k == 'tnxh';
}

/// Môn mặc định cần ít nhất 1 cặp 2 tiết liên tục/tuần để tổ chức kiểm tra > 45 phút (60–90p theo TT 22/2021).
const List<String> kDefaultAutoDoubleSubjects = [
  'Toán',
  'Ngữ văn',
];

/// Danh sách môn gợi ý chọn nhanh cho quy tắc tự động ghép 1 cặp tiết đôi (KT > 45 phút / Thực hành).
const List<String> kCandidateAutoDoubleSubjects = [
  'Toán',
  'Ngữ văn',
  'Tiếng Việt',
  'Tiếng Anh',
  'Khoa học tự nhiên',
  'Vật lí',
  'Hóa học',
  'Sinh học',
  'Lịch sử và Địa lí',
  'Lịch sử',
  'Địa lí',
  'Tin học',
  'Công nghệ',
];

/// Kiểm tra một môn / phân môn có thuộc danh sách tự động cần cặp 2 tiết liền (KT > 45 phút) không.
bool tkbMatchesDoubleExamSubject(
  String subject,
  String subSubject,
  List<String> configured,
) {
  if (configured.isEmpty) return false;
  final itemKey = tkbCurriculumItemKey(subject, subSubject);
  final parentKey = tkbCanonicalSubjectKey(subject);
  final subLow = subSubject.trim().toLowerCase();
  for (final raw in configured) {
    final c = raw.trim();
    if (c.isEmpty) continue;
    final cSubKey = tkbCanonicalSubSubjectKey(c);
    if (cSubKey.isNotEmpty) {
      if (itemKey == cSubKey) return true;
      final cLow = c.toLowerCase();
      if (subLow.isNotEmpty && subLow == cLow) return true;
      continue;
    }
    final cParent = tkbCanonicalSubjectKey(c);
    if (cParent == parentKey) return true;
  }
  return false;
}

/// Danh sách phân môn chuẩn để chọn riêng trong Định mức Khối.
const List<String> kGradeCurriculumSubSubjects = [
  'KHTN - Vật lí',
  'KHTN - Hóa học',
  'KHTN - Sinh học',
  'LS&ĐL - Lịch sử',
  'LS&ĐL - Địa lí',
  'Nghệ thuật - Âm nhạc',
  'Nghệ thuật - Mĩ thuật',
  'Tin học và Công nghệ - Tin học',
  'Tin học và Công nghệ - Công nghệ',
  'HĐTN, HN',
];

/// Chuẩn hóa tên phân môn (nếu là phân môn cụ thể) về khóa dạng 'parent::sub', ngược lại rỗng.
String tkbCanonicalSubSubjectKey(String raw) {
  var s = raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll('ý', 'í')
      .replaceAll('ỳ', 'ì')
      .replaceAll('ỷ', 'ỉ')
      .replaceAll('ỹ', 'ĩ')
      .replaceAll('ỵ', 'ị');
  if (s.isEmpty) return '';
  if (s == 'vật lí' || s.endsWith('- vật lí') || s.contains('vật lí')) {
    return 'khtn::vatli';
  }
  if (s == 'hóa học' ||
      s == 'hoá học' ||
      s.endsWith('- hóa học') ||
      s.endsWith('- hoá học') ||
      s.contains('hóa học') ||
      s.contains('hoá học')) {
    return 'khtn::hoahoc';
  }
  if (s == 'sinh học' || s.endsWith('- sinh học') || s.contains('sinh học')) {
    return 'khtn::sinhhoc';
  }
  if (s == 'lịch sử' || s.endsWith('- lịch sử')) {
    return 'lsdl::lichsu';
  }
  if (s == 'địa lí' || s.endsWith('- địa lí')) {
    return 'lsdl::diali';
  }
  if (s == 'âm nhạc' || s.endsWith('- âm nhạc') || s.contains('âm nhạc')) {
    return 'nghethuat::amnhac';
  }
  if (s == 'mĩ thuật' ||
      s == 'mỹ thuật' ||
      s.endsWith('- mĩ thuật') ||
      s.endsWith('- mỹ thuật') ||
      s.contains('mĩ thuật') ||
      s.contains('mỹ thuật')) {
    return 'nghethuat::mithuat';
  }
  if (s == 'chủ đề' || s.endsWith('- chủ đề') || s.contains('chủ đề')) {
    return 'hdtn::chude';
  }
  if (s == 'chào cờ' || s.endsWith('- chào cờ') || s.contains('chào cờ')) {
    return 'hdtn::chaoco';
  }
  if (s == 'shl' ||
      s == 'sinh hoạt lớp' ||
      s.endsWith('- shl') ||
      s.contains('sinh hoạt lớp')) {
    return 'hdtn::shl';
  }
  if (s.contains('tin học và công nghệ') && s.endsWith('- tin học')) {
    return 'tinhoccongnghe::tinhoc';
  }
  if (s.contains('tin học và công nghệ') && s.endsWith('- công nghệ')) {
    return 'tinhoccongnghe::congnghe';
  }
  return '';
}

/// Khóa định mức ưu tiên phân môn cụ thể ('khtn::vatli'), nếu không có thì trả về khóa môn mẹ ('khtn').
String tkbCurriculumItemKey(String subject, [String subSubject = '']) {
  if (subSubject.trim().isNotEmpty) {
    final sk = tkbCanonicalSubSubjectKey(subSubject);
    if (sk.isNotEmpty) return sk;
    return '${tkbCanonicalSubjectKey(subject)}::${subSubject.trim().toLowerCase()}';
  }
  final fromSub = tkbCanonicalSubSubjectKey(subject);
  if (fromSub.isNotEmpty) return fromSub;
  return tkbCanonicalSubjectKey(subject);
}

/// Tách nhãn định mức (VD: 'KHTN - Vật lí') thành (subject: 'Khoa học tự nhiên', subSubject: 'Vật lí').
({String subject, String subSubject}) tkbSplitCurriculumLabel(String label) {
  final sk = tkbCanonicalSubSubjectKey(label);
  switch (sk) {
    case 'khtn::vatli':
      return (subject: 'Khoa học tự nhiên', subSubject: 'Vật lí');
    case 'khtn::hoahoc':
      return (subject: 'Khoa học tự nhiên', subSubject: 'Hóa học');
    case 'khtn::sinhhoc':
      return (subject: 'Khoa học tự nhiên', subSubject: 'Sinh học');
    case 'lsdl::lichsu':
      return (subject: 'Lịch sử và Địa lí', subSubject: 'Lịch sử');
    case 'lsdl::diali':
      return (subject: 'Lịch sử và Địa lí', subSubject: 'Địa lí');
    case 'nghethuat::amnhac':
      return (subject: 'Nghệ thuật', subSubject: 'Âm nhạc');
    case 'nghethuat::mithuat':
      return (subject: 'Nghệ thuật', subSubject: 'Mĩ thuật');
    case 'hdtn::chude':
      return (subject: 'Hoạt động trải nghiệm', subSubject: '');
    case 'hdtn::chaoco':
      return (subject: 'Hoạt động trải nghiệm', subSubject: 'Chào cờ');
    case 'hdtn::shl':
      return (subject: 'Hoạt động trải nghiệm', subSubject: 'SHL');
    case 'tinhoccongnghe::tinhoc':
      return (subject: 'Tin học và Công nghệ', subSubject: 'Tin học');
    case 'tinhoccongnghe::congnghe':
      return (subject: 'Tin học và Công nghệ', subSubject: 'Công nghệ');
    default:
      return (subject: label.trim(), subSubject: '');
  }
}

/// Định mức số tiết môn học & tổng số tiết/tuần theo từng Khối học (VD: Khối 6, 7, 8, 9).
class TkbGradeCurriculumRule {
  final String grade; // VD: '6', '7', '8', '9'
  final int maxTotalPeriodsPerWeek; // 0 = không giới hạn (đã gồm Chào cờ + SHL)
  final Map<String, int> subjectPeriods; // Môn học (môn mẹ) -> số tiết mặc định/tuần
  final Map<String, Map<String, int>> subjectPeriodsByTerm; // termKey -> {môn -> tiết}

  const TkbGradeCurriculumRule({
    required this.grade,
    this.maxTotalPeriodsPerWeek = 29,
    this.subjectPeriods = const {},
    this.subjectPeriodsByTerm = const {},
  });

  /// Trả về khóa quy định (phân môn cụ thể nếu có trong rule, hoặc môn mẹ) và số tiết quy định.
  ({String matchedKey, int periods})? matchRuleEntry(
    String subject,
    String termKey, {
    String subSubject = '',
  }) {
    final target = subject.trim().toLowerCase();
    final itemKey = tkbCurriculumItemKey(subject, subSubject);
    final parentKey = tkbCanonicalSubjectKey(subject);
    if (target.isEmpty && subSubject.trim().isEmpty) return null;

    ({String matchedKey, int periods})? findInMap(Map<String, int>? mp) {
      if (mp == null || mp.isEmpty) return null;
      // 1. Khớp chính xác phân môn (VD: khtn::vatli)
      if (itemKey.contains('::')) {
        for (final e in mp.entries) {
          if (tkbCurriculumItemKey(e.key) == itemKey) {
            return (matchedKey: itemKey, periods: e.value);
          }
        }
      }
      // 2. Khớp chính xác chuỗi gốc
      for (final e in mp.entries) {
        if (e.key.trim().toLowerCase() == target &&
            !tkbCurriculumItemKey(e.key).contains('::')) {
          return (matchedKey: parentKey, periods: e.value);
        }
      }
      // 3. Khớp môn mẹ (khi rule không tách phân môn)
      for (final e in mp.entries) {
        if (tkbCurriculumItemKey(e.key) == parentKey) {
          return (matchedKey: parentKey, periods: e.value);
        }
      }
      return null;
    }

    if (termKey != 'all') {
      final direct = findInMap(subjectPeriodsByTerm[termKey]);
      if (direct != null) return direct;
      if (termKey.startsWith('hk1_')) {
        final h1 = findInMap(subjectPeriodsByTerm['hk1']);
        if (h1 != null) return h1;
      }
      if (termKey.startsWith('hk2_')) {
        final h2 = findInMap(subjectPeriodsByTerm['hk2']);
        if (h2 != null) return h2;
      }
    }
    return findInMap(subjectPeriods);
  }

  /// Trả về số tiết quy định của môn / phân môn theo kì đang chọn, hoặc null nếu không ràng buộc.
  int? expectedPeriodsForSubject(
    String subject,
    String termKey, {
    String subSubject = '',
  }) {
    final m = matchRuleEntry(subject, termKey, subSubject: subSubject);
    return m?.periods;
  }

  /// Internal helper kept for backward compat
  int? _legacyUnused(String subject, String termKey) {
    final target = subject.trim().toLowerCase();
    if (target.isEmpty) return null;
    int? findInMap(Map<String, int>? mp) => null;

    if (termKey != 'all') {
      final direct = findInMap(subjectPeriodsByTerm[termKey]);
      if (direct != null) return direct;
      if (termKey.startsWith('hk1_')) {
        final h1 = findInMap(subjectPeriodsByTerm['hk1']);
        if (h1 != null) return h1;
      }
      if (termKey.startsWith('hk2_')) {
        final h2 = findInMap(subjectPeriodsByTerm['hk2']);
        if (h2 != null) return h2;
      }
    }
    return findInMap(subjectPeriods);
  }

  /// Tổng số tiết các môn đã quy định cho kì đang chọn (chưa gồm Chào cờ/SHL cố định).
  int sumConfiguredSubjects(String termKey) {
    final keys = <String>{...subjectPeriods.keys};
    if (termKey != 'all') {
      keys.addAll(subjectPeriodsByTerm[termKey]?.keys ?? const []);
      if (termKey.startsWith('hk1_')) {
        keys.addAll(subjectPeriodsByTerm['hk1']?.keys ?? const []);
      }
      if (termKey.startsWith('hk2_')) {
        keys.addAll(subjectPeriodsByTerm['hk2']?.keys ?? const []);
      }
    }
    int sum = 0;
    for (final k in keys) {
      sum += expectedPeriodsForSubject(k, termKey) ?? 0;
    }
    return sum;
  }

  TkbGradeCurriculumRule copyWith({
    String? grade,
    int? maxTotalPeriodsPerWeek,
    Map<String, int>? subjectPeriods,
    Map<String, Map<String, int>>? subjectPeriodsByTerm,
  }) {
    return TkbGradeCurriculumRule(
      grade: grade ?? this.grade,
      maxTotalPeriodsPerWeek:
          maxTotalPeriodsPerWeek ?? this.maxTotalPeriodsPerWeek,
      subjectPeriods: subjectPeriods ?? this.subjectPeriods,
      subjectPeriodsByTerm: subjectPeriodsByTerm ?? this.subjectPeriodsByTerm,
    );
  }

  /// Mẫu chuẩn GDPT 2018 đầy đủ Liên cấp 1–2–3 (TT 32/2018 & TT 13/2022/TT-BGDĐT):
  /// - Tiểu học (Khối 1-5): tách riêng Nghệ thuật (Âm nhạc/Mĩ thuật), LS&ĐL (K4-5), Tin học & Công nghệ (K3-5)
  /// - THCS (Khối 6-9): tách riêng phân môn KHTN, LS&ĐL, Nghệ thuật, HĐTN (kèm HK1/HK2)
  /// - THPT (Khối 10-12): 8 môn bắt buộc + 4 môn lựa chọn + Chuyên đề học tập (kèm HK1/HK2 Lịch sử 2/1)
  factory TkbGradeCurriculumRule.presetGdpt2018(String grade) {
    final g = grade.trim();
    final gNum = int.tryParse(g) ?? 6;

    // 1. CẤP TIỂU HỌC (KHỐI 1 - 5)
    if (gNum >= 1 && gNum <= 2) {
      return TkbGradeCurriculumRule(
        grade: g,
        maxTotalPeriodsPerWeek: 25,
        subjectPeriods: {
          'Tiếng Việt': gNum == 1 ? 12 : 10,
          'Toán': gNum == 1 ? 3 : 5,
          'Đạo đức': 1,
          'Tự nhiên và Xã hội': 2,
          'Giáo dục thể chất': 2,
          'Nghệ thuật - Âm nhạc': 1,
          'Nghệ thuật - Mĩ thuật': 1,
          'HĐTN, HN': 1,
        },
      );
    }
    if (gNum == 3) {
      return TkbGradeCurriculumRule(
        grade: g,
        maxTotalPeriodsPerWeek: 28,
        subjectPeriods: const {
          'Tiếng Việt': 7,
          'Toán': 5,
          'Tiếng Anh': 4,
          'Đạo đức': 1,
          'Tự nhiên và Xã hội': 2,
          'Tin học và Công nghệ - Tin học': 1,
          'Tin học và Công nghệ - Công nghệ': 1,
          'Giáo dục thể chất': 2,
          'Nghệ thuật - Âm nhạc': 1,
          'Nghệ thuật - Mĩ thuật': 1,
          'HĐTN, HN': 1,
        },
      );
    }
    if (gNum >= 4 && gNum <= 5) {
      return TkbGradeCurriculumRule(
        grade: g,
        maxTotalPeriodsPerWeek: 30,
        subjectPeriods: const {
          'Tiếng Việt': 7,
          'Toán': 5,
          'Tiếng Anh': 4,
          'Đạo đức': 1,
          'LS&ĐL - Lịch sử': 1,
          'LS&ĐL - Địa lí': 1,
          'Khoa học': 2,
          'Tin học và Công nghệ - Tin học': 1,
          'Tin học và Công nghệ - Công nghệ': 1,
          'Giáo dục thể chất': 2,
          'Nghệ thuật - Âm nhạc': 1,
          'Nghệ thuật - Mĩ thuật': 1,
          'HĐTN, HN': 1,
        },
      );
    }

    // 2. CẤP THPT (KHỐI 10 - 12, Thông tư 13/2022/TT-BGDĐT)
    if (gNum >= 10 && gNum <= 12) {
      final base = <String, int>{
        'Ngữ văn': 3,
        'Toán': 3,
        'Tiếng Anh': 3,
        'Lịch sử': 2, // 52 tiết/năm: HK1 2t, HK2 1t
        'Giáo dục thể chất': 2,
        'Giáo dục quốc phòng và an ninh': 1,
        'GDĐP': 1,
        'HĐTN, HN': 1,
        // 4 môn lựa chọn mặc định (2t/môn - tùy chỉnh theo tổ hợp lớp)
        'Vật lí': 2,
        'Hóa học': 2,
        'Sinh học': 2,
        'Địa lí': 2,
        // Chuyên đề học tập (3 cụm × 1t)
        'Chuyên đề học tập': 3,
      };
      final hk2 = Map<String, int>.from(base)..['Lịch sử'] = 1;
      return TkbGradeCurriculumRule(
        grade: g,
        maxTotalPeriodsPerWeek: 30,
        subjectPeriods: base,
        subjectPeriodsByTerm: {'hk2': hk2},
      );
    }

    // 3. CẤP THCS (KHỐI 6 - 9, Thông tư 32/2018/TT-BGDĐT)
    final isGrade9 = gNum == 9;
    final base = <String, int>{
      'Toán': 4,
      'Ngữ văn': 4,
      'Tiếng Anh': 3,
      'KHTN - Vật lí': 2,
      'KHTN - Hóa học': 1,
      'KHTN - Sinh học': 1,
      'LS&ĐL - Lịch sử': 2,
      'LS&ĐL - Địa lí': 1,
      'GDCD': 1,
      'Tin học': 1,
      'Công nghệ': 1,
      'Giáo dục thể chất': 2,
      'Nghệ thuật - Âm nhạc': 1,
      'Nghệ thuật - Mĩ thuật': 1,
      'GDĐP': 1,
      'HĐTN, HN': 1,
    };
    final hk2 = Map<String, int>.from(base)
      ..['KHTN - Vật lí'] = 1
      ..['KHTN - Sinh học'] = 2
      ..['LS&ĐL - Lịch sử'] = 1
      ..['LS&ĐL - Địa lí'] = 2;
    return TkbGradeCurriculumRule(
      grade: g,
      maxTotalPeriodsPerWeek: isGrade9 ? 30 : 29,
      subjectPeriods: base,
      subjectPeriodsByTerm: {'hk2': hk2},
    );
  }

  Map<String, dynamic> toJson() => {
        'grade': grade,
        'maxTotalPeriodsPerWeek': maxTotalPeriodsPerWeek,
        'subjectPeriods': subjectPeriods,
        'subjectPeriodsByTerm': subjectPeriodsByTerm,
      };

  factory TkbGradeCurriculumRule.fromJson(Map<String, dynamic> j) {
    final sp = <String, int>{};
    if (j['subjectPeriods'] is Map) {
      (j['subjectPeriods'] as Map).forEach((k, v) {
        final iv = (v as num?)?.toInt();
        if (iv != null) sp[k.toString()] = iv;
      });
    }
    final sbt = <String, Map<String, int>>{};
    if (j['subjectPeriodsByTerm'] is Map) {
      (j['subjectPeriodsByTerm'] as Map).forEach((tk, tv) {
        if (tv is Map) {
          final inner = <String, int>{};
          tv.forEach((sk, sv) {
            final iv = (sv as num?)?.toInt();
            if (iv != null) inner[sk.toString()] = iv;
          });
          sbt[tk.toString()] = inner;
        }
      });
    }
    return TkbGradeCurriculumRule(
      grade: (j['grade'] ?? '').toString(),
      maxTotalPeriodsPerWeek:
          ((j['maxTotalPeriodsPerWeek'] as num?)?.toInt() ?? 29).clamp(0, 45).toInt(),
      subjectPeriods: sp,
      subjectPeriodsByTerm: sbt,
    );
  }
}

/// Lịch Sinh hoạt chuyên môn (SHCM) theo Tổ: cả tổ cùng trống 1 buổi hoặc khung tiết cố định.
class TkbDeptMeetingRule {
  final String id;
  final String name;
  final List<String> teacherIds;
  final int day; // 2..7
  final String session; // 'morning' | 'afternoon'
  final List<int> periods; // rỗng = cả buổi

  const TkbDeptMeetingRule({
    required this.id,
    required this.name,
    required this.teacherIds,
    required this.day,
    required this.session,
    this.periods = const [],
  });

  bool matchesSlot(int d, String ses, int p) {
    if (d != day) return false;
    if (ses != session) return false;
    if (periods.isNotEmpty && !periods.contains(p)) return false;
    return true;
  }

  String describe() {
    final pTxt = periods.isEmpty
        ? 'cả buổi'
        : 'tiết ${periods.join(', ')}';
    return '${tkbDayLabel(day)} • ${tkbSessionLabel(session)} ($pTxt) • ${teacherIds.length} GV';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'teacherIds': teacherIds,
        'day': day,
        'session': session,
        'periods': periods,
      };

  factory TkbDeptMeetingRule.fromJson(Map<String, dynamic> j) =>
      TkbDeptMeetingRule(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        teacherIds: (j['teacherIds'] is List)
            ? (j['teacherIds'] as List).map((e) => e.toString()).toList()
            : const [],
        day: (j['day'] as num?)?.toInt() ?? 4,
        session: (j['session'] ?? 'afternoon').toString(),
        periods: (j['periods'] is List)
            ? (j['periods'] as List).map((e) => (e as num).toInt()).toList()
            : const [],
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
  final bool enforceGradeCurriculumCap; // Chặn vượt định mức môn & tổng tiết khối

  // --- NHÓM 6A: RÀNG BUỘC BẮT BUỘC (CỨNG — SƯ PHẠM & Y TẾ HỌC ĐƯỜNG) ---
  final bool peAvoidHotPeriods; // Cấm GDTC / GDQP&AN ở tiết 5 Sáng & tiết 1 Chiều
  final bool peNoSameDay; // Cấm xếp 2 tiết GDTC / GDQP&AN trong cùng 1 ngày cho 1 lớp
  final int longBreakAfterPeriod; // Giờ ra chơi lớn sau tiết mấy (0 = tắt, 2 = sau T2, 3 = sau T3) -> cấm tiết đôi vắt ngang
  final bool noSplitSameSubjectInSession; // Cấm tách rời 2 tiết cùng môn/phân môn trong cùng 1 buổi
  final bool hardCapSameSubjectPerDay; // Chặn cứng vượt tối đa tiết cùng môn/ngày/lớp
  final bool noSameSubjectBothSessions; // Cấm lặp cùng 1 môn/phân môn cả Sáng & Chiều cùng ngày (học 2 buổi)
  final List<String> autoDoubleSubjects; // Môn kiểm tra > 45 phút tự động cần >= 1 cặp 2 tiết liên tục/tuần
  final bool noClassSessionGaps; // Lớp học tuyệt đối không trống tiết giữa buổi (dồn tiết trống về cuối buổi)
  final bool singleCampusPerTeacherSession; // 2 điểm trường xa: 1 GV chỉ dạy duy nhất 1 điểm trường trong cùng 1 buổi
  final List<TkbDeptMeetingRule> deptMeetingRules; // Lịch SHCM theo Tổ chuyên môn (cả tổ trống giờ chung)
  final bool preferTeacherDayOff; // Ưu tiên bố trí ít nhất 1 ngày nghỉ trọn vẹn/tuần cho GV
  final List<String> priorityDayOffTeacherIds; // Danh sách GV ưu tiên cao có ngày nghỉ trọn vẹn/tuần
  final List<String> priorityCareTeacherIds; // GV thai sản / nuôi con nhỏ < 12 tháng (tránh Tiết 1 Sáng & Tiết cuối Chiều)

  // --- NHÓM 6B: RÀNG BUỘC ƯU TIÊN (MỀM — TỐI ƯU CHẤT LƯỢNG TKB) ---
  final bool preferMorningForHeavySubjects; // Ưu tiên tiết 1–3 & buổi Sáng cho môn tư duy nặng
  final bool avoidHeavyConsecutiveForClass; // Hạn chế xếp quá 3 tiết môn nặng liên tiếp trong 1 buổi
  final bool balanceClassDailyLoad; // Cân bằng độ nặng giữa các ngày trong tuần của lớp
  final bool compactTeacherSessions; // Ưu tiên gom buổi dạy cho GV (giảm số buổi lên trường)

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
    this.enforceGradeCurriculumCap = true,
    this.peAvoidHotPeriods = true,
    this.peNoSameDay = true,
    this.longBreakAfterPeriod = 2,
    this.noSplitSameSubjectInSession = true,
    this.hardCapSameSubjectPerDay = true,
    this.noSameSubjectBothSessions = true,
    this.autoDoubleSubjects = kDefaultAutoDoubleSubjects,
    this.noClassSessionGaps = true,
    this.singleCampusPerTeacherSession = false,
    this.deptMeetingRules = const [],
    this.preferTeacherDayOff = true,
    this.priorityDayOffTeacherIds = const [],
    this.priorityCareTeacherIds = const [],
    this.preferMorningForHeavySubjects = true,
    this.avoidHeavyConsecutiveForClass = true,
    this.balanceClassDailyLoad = true,
    this.compactTeacherSessions = true,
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
    bool? enforceGradeCurriculumCap,
    bool? peAvoidHotPeriods,
    bool? peNoSameDay,
    int? longBreakAfterPeriod,
    bool? noSplitSameSubjectInSession,
    bool? hardCapSameSubjectPerDay,
    bool? noSameSubjectBothSessions,
    List<String>? autoDoubleSubjects,
    bool? noClassSessionGaps,
    bool? singleCampusPerTeacherSession,
    List<TkbDeptMeetingRule>? deptMeetingRules,
    bool? preferTeacherDayOff,
    List<String>? priorityDayOffTeacherIds,
    List<String>? priorityCareTeacherIds,
    bool? preferMorningForHeavySubjects,
    bool? avoidHeavyConsecutiveForClass,
    bool? balanceClassDailyLoad,
    bool? compactTeacherSessions,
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
      defaultMaxConsecutive:
          defaultMaxConsecutive ?? this.defaultMaxConsecutive,
      enforceGradeCurriculumCap:
          enforceGradeCurriculumCap ?? this.enforceGradeCurriculumCap,
      peAvoidHotPeriods: peAvoidHotPeriods ?? this.peAvoidHotPeriods,
      peNoSameDay: peNoSameDay ?? this.peNoSameDay,
      longBreakAfterPeriod: longBreakAfterPeriod ?? this.longBreakAfterPeriod,
      noSplitSameSubjectInSession:
          noSplitSameSubjectInSession ?? this.noSplitSameSubjectInSession,
      hardCapSameSubjectPerDay:
          hardCapSameSubjectPerDay ?? this.hardCapSameSubjectPerDay,
      noSameSubjectBothSessions:
          noSameSubjectBothSessions ?? this.noSameSubjectBothSessions,
      autoDoubleSubjects: autoDoubleSubjects ?? this.autoDoubleSubjects,
      noClassSessionGaps: noClassSessionGaps ?? this.noClassSessionGaps,
      singleCampusPerTeacherSession:
          singleCampusPerTeacherSession ?? this.singleCampusPerTeacherSession,
      deptMeetingRules: deptMeetingRules ?? this.deptMeetingRules,
      preferTeacherDayOff: preferTeacherDayOff ?? this.preferTeacherDayOff,
      priorityDayOffTeacherIds:
          priorityDayOffTeacherIds ?? this.priorityDayOffTeacherIds,
      priorityCareTeacherIds:
          priorityCareTeacherIds ?? this.priorityCareTeacherIds,
      preferMorningForHeavySubjects:
          preferMorningForHeavySubjects ?? this.preferMorningForHeavySubjects,
      avoidHeavyConsecutiveForClass:
          avoidHeavyConsecutiveForClass ?? this.avoidHeavyConsecutiveForClass,
      balanceClassDailyLoad:
          balanceClassDailyLoad ?? this.balanceClassDailyLoad,
      compactTeacherSessions:
          compactTeacherSessions ?? this.compactTeacherSessions,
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
        'enforceGradeCurriculumCap': enforceGradeCurriculumCap,
        'peAvoidHotPeriods': peAvoidHotPeriods,
        'peNoSameDay': peNoSameDay,
        'longBreakAfterPeriod': longBreakAfterPeriod,
        'noSplitSameSubjectInSession': noSplitSameSubjectInSession,
        'hardCapSameSubjectPerDay': hardCapSameSubjectPerDay,
        'noSameSubjectBothSessions': noSameSubjectBothSessions,
        'autoDoubleSubjects': autoDoubleSubjects,
        'noClassSessionGaps': noClassSessionGaps,
        'singleCampusPerTeacherSession': singleCampusPerTeacherSession,
        'deptMeetingRules': deptMeetingRules.map((e) => e.toJson()).toList(),
        'preferTeacherDayOff': preferTeacherDayOff,
        'priorityDayOffTeacherIds': priorityDayOffTeacherIds,
        'priorityCareTeacherIds': priorityCareTeacherIds,
        'preferMorningForHeavySubjects': preferMorningForHeavySubjects,
        'avoidHeavyConsecutiveForClass': avoidHeavyConsecutiveForClass,
        'balanceClassDailyLoad': balanceClassDailyLoad,
        'compactTeacherSessions': compactTeacherSessions,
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
        enforceGradeCurriculumCap: j['enforceGradeCurriculumCap'] != false,
        peAvoidHotPeriods: j['peAvoidHotPeriods'] != false,
        peNoSameDay: j['peNoSameDay'] != false,
        longBreakAfterPeriod:
            (j['longBreakAfterPeriod'] as num?)?.toInt() ?? 2,
        noSplitSameSubjectInSession: j['noSplitSameSubjectInSession'] != false,
        hardCapSameSubjectPerDay: j['hardCapSameSubjectPerDay'] != false,
        noSameSubjectBothSessions: j['noSameSubjectBothSessions'] != false,
        autoDoubleSubjects: j.containsKey('autoDoubleSubjects')
            ? (j['autoDoubleSubjects'] is List
                ? (j['autoDoubleSubjects'] as List)
                    .map((e) => e.toString())
                    .toList()
                : const <String>[])
            : kDefaultAutoDoubleSubjects,
        noClassSessionGaps: j['noClassSessionGaps'] != false,
        singleCampusPerTeacherSession:
            j['singleCampusPerTeacherSession'] == true,
        deptMeetingRules: (j['deptMeetingRules'] is List)
            ? (j['deptMeetingRules'] as List)
                .whereType<Map>()
                .map((e) => TkbDeptMeetingRule.fromJson(
                    Map<String, dynamic>.from(e)))
                .toList()
            : const [],
        preferTeacherDayOff: j['preferTeacherDayOff'] != false,
        priorityDayOffTeacherIds: (j['priorityDayOffTeacherIds'] is List)
            ? (j['priorityDayOffTeacherIds'] as List)
                .map((e) => e.toString())
                .toList()
            : const [],
        priorityCareTeacherIds: (j['priorityCareTeacherIds'] is List)
            ? (j['priorityCareTeacherIds'] as List)
                .map((e) => e.toString())
                .toList()
            : const [],
        preferMorningForHeavySubjects:
            j['preferMorningForHeavySubjects'] != false,
        avoidHeavyConsecutiveForClass:
            j['avoidHeavyConsecutiveForClass'] != false,
        balanceClassDailyLoad: j['balanceClassDailyLoad'] != false,
        compactTeacherSessions: j['compactTeacherSessions'] != false,
      );
}

class TkbSlotEntry {
  final int day; // 2..7
  final String session; // 'morning' | 'afternoon'
  final int period; // 1..5
  final String classId;
  final String className;
  final String subject;
  final String subSubject;
  final String teacherId;
  final String teacherName;
  final bool isFixed;
  final bool isLocked;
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
    this.subSubject = '',
    required this.teacherId,
    required this.teacherName,
    this.isFixed = false,
    this.isLocked = false,
    this.isDoublePart = false,
    this.roomGroup = '',
    this.campus = 'Điểm chính',
  });

  String get timeKey => '$day|$session|$period';
  String get displaySubject => tkbFormatSubjectDisplay(subject, subSubject);
  /// Trên ô TKB chỉ hiển thị tên phân môn nếu có.
  String get gridSubjectLabel => tkbGridSubjectLabel(subject, subSubject);

  TkbSlotEntry copyWith({
    int? day,
    String? session,
    int? period,
    String? classId,
    String? className,
    String? subject,
    String? subSubject,
    String? teacherId,
    String? teacherName,
    bool? isFixed,
    bool? isLocked,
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
      subSubject: subSubject ?? this.subSubject,
      teacherId: teacherId ?? this.teacherId,
      teacherName: teacherName ?? this.teacherName,
      isFixed: isFixed ?? this.isFixed,
      isLocked: isLocked ?? this.isLocked,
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
        'subSubject': subSubject,
        'teacherId': teacherId,
        'teacherName': teacherName,
        'isFixed': isFixed,
        'isLocked': isLocked,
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
        subSubject: (j['subSubject'] ?? '').toString(),
        teacherId: (j['teacherId'] ?? '').toString(),
        teacherName: (j['teacherName'] ?? '').toString(),
        isFixed: j['isFixed'] == true,
        isLocked: j['isLocked'] == true,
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
  final String activeTerm;
  final List<TkbClassItem> classes;
  final List<TkbTeacherItem> teachers;
  final List<TkbAssignment> assignments;
  final TkbSlotConfig slotConfig;
  final TkbConstraintConfig constraints;
  final List<TkbTeacherRule> teacherRules;
  final List<TkbSharedResourceRule> resourceRules;
  final List<TkbGradeCurriculumRule> gradeCurricula;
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
    this.activeTerm = 'hk1',
    this.classes = const [],
    this.teachers = const [],
    this.assignments = const [],
    required this.slotConfig,
    this.constraints = const TkbConstraintConfig(),
    this.teacherRules = const [],
    this.resourceRules = const [],
    this.gradeCurricula = const [],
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
    String? activeTerm,
    List<TkbClassItem>? classes,
    List<TkbTeacherItem>? teachers,
    List<TkbAssignment>? assignments,
    TkbSlotConfig? slotConfig,
    TkbConstraintConfig? constraints,
    List<TkbTeacherRule>? teacherRules,
    List<TkbSharedResourceRule>? resourceRules,
    List<TkbGradeCurriculumRule>? gradeCurricula,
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
      activeTerm: activeTerm ?? this.activeTerm,
      classes: classes ?? this.classes,
      teachers: teachers ?? this.teachers,
      assignments: assignments ?? this.assignments,
      slotConfig: slotConfig ?? this.slotConfig,
      constraints: constraints ?? this.constraints,
      teacherRules: teacherRules ?? this.teacherRules,
      resourceRules: resourceRules ?? this.resourceRules,
      gradeCurricula: gradeCurricula ?? this.gradeCurricula,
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
        'activeTerm': activeTerm,
        'classes': classes.map((e) => e.toJson()).toList(),
        'teachers': teachers.map((e) => e.toJson()).toList(),
        'assignments': assignments.map((e) => e.toJson()).toList(),
        'slotConfig': slotConfig.toJson(),
        'constraints': constraints.toJson(),
        'teacherRules': teacherRules.map((e) => e.toJson()).toList(),
        'resourceRules': resourceRules.map((e) => e.toJson()).toList(),
        'gradeCurricula': gradeCurricula.map((e) => e.toJson()).toList(),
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
        activeTerm: (j['activeTerm'] ?? 'hk1').toString(),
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

// =========================================================================
// ĐỊNH MỨC TIẾT DẠY THEO THÔNG TƯ 05/2025/TT-BGDĐT (ĐƠN CẤP & LIÊN CẤP)
// =========================================================================

/// Xác định cấp học từ tên khối ('1'..'5' -> 'th', '6'..'9' -> 'thcs', '10'..'12' -> 'thpt').
String tkbSchoolLevelFromGrade(String grade) {
  final g = int.tryParse(grade.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
  if (g >= 1 && g <= 5) return 'th';
  if (g >= 6 && g <= 9) return 'thcs';
  if (g >= 10 && g <= 12) return 'thpt';
  return 'thcs';
}

String tkbSchoolLevelLabel(String level) {
  switch (level) {
    case 'th':
      return 'Tiểu học';
    case 'thcs':
      return 'THCS';
    case 'thpt':
      return 'THPT';
    default:
      return 'Tự động';
  }
}

String tkbSchoolLevelShort(String level) {
  switch (level) {
    case 'th':
      return 'TH';
    case 'thcs':
      return 'THCS';
    case 'thpt':
      return 'THPT';
    default:
      return 'Tự động';
  }
}

/// Định mức tiết dạy chuẩn / tuần theo Điều 7 Thông tư 99/2026/TT-BGDĐT (hiệu lực 30/11/2026).
int tkbStandardPeriodsForLevel(String level) {
  return LawUpdateService.quotaForLevel(level);
}

class TkbTeacherNormInfo {
  final String effectiveLevel; // 'th' | 'thcs' | 'thpt'
  final bool isExplicitLevel;
  final bool isCustomStandard;
  final bool isMultiLevel;
  final int baseLevelPeriods; // Định mức gốc theo cấp học (TH 24 / THCS 20 / THPT 18)
  final int totalReductionPeriods; // Tổng tiết giảm kiêm nhiệm (GVCN + Tổ trưởng/phó + khác)
  final int standardPeriods; // Định mức đứng lớp sau khi trừ kiêm nhiệm
  final int softOvertimeCap; // Mục tiêu phân công tối đa thông thường
  final int legalMaxPeriods; // Trần tối đa +50% theo Khoản 2 Điều 3 TT 99/2026
  final Map<String, int> periodsByLevel; // {'th': 6, 'thcs': 12}

  const TkbTeacherNormInfo({
    required this.effectiveLevel,
    required this.isExplicitLevel,
    required this.isCustomStandard,
    required this.isMultiLevel,
    this.baseLevelPeriods = 20,
    this.totalReductionPeriods = 0,
    required this.standardPeriods,
    required this.softOvertimeCap,
    required this.legalMaxPeriods,
    required this.periodsByLevel,
  });

  int get totalAssignedPeriods =>
      periodsByLevel.values.fold(0, (a, b) => a + b);

  String get multiLevelDetail {
    if (!isMultiLevel) return '';
    final order = ['th', 'thcs', 'thpt'];
    final parts = <String>[];
    for (final lv in order) {
      final p = periodsByLevel[lv] ?? 0;
      if (p > 0) parts.add('${tkbSchoolLevelShort(lv)}: ${p}t');
    }
    return parts.join(' + ');
  }

  String get shortTag {
    final lv = tkbSchoolLevelShort(effectiveLevel);
    if (isMultiLevel) {
      return 'Liên cấp ($multiLevelDetail) • Chuẩn ${standardPeriods}t ($lv)';
    }
    return '$lv • Chuẩn ${standardPeriods}t';
  }
}

/// Tính định mức tiết chuẩn hợp lý cho 1 GV theo Thông tư 99/2026/TT-BGDĐT:
/// - Khoản 3 Điều 7: Tiểu học 24t, THCS 20t, THPT 18t.
/// - Khoản 4 Điều 3 (Trường nhiều cấp học): GV bổ nhiệm ở cấp nào áp dụng định mức cấp đó;
///   mỗi tiết dạy ở cấp học khác được tính bằng 01 tiết định mức (quy đổi 1:1).
/// - Khoản 2 Điều 3: Tổng số tiết dạy vượt trong 1 tuần không quá 50% định mức.
TkbTeacherNormInfo tkbComputeTeacherNorm({
  required TkbTeacherItem teacher,
  required List<TkbClassItem> classes,
  required List<TkbAssignment> assignments,
  String activeTerm = 'hk1',
  Map<String, int>? overridePeriodsByLevel,
}) {
  final periodsByLevel = <String, int>{};
  if (overridePeriodsByLevel != null) {
    periodsByLevel.addAll(overridePeriodsByLevel);
  } else {
    for (final a in assignments) {
      if (a.teacherId != teacher.id) continue;
      final p = a.effectivePeriodsForTerm(activeTerm);
      if (p <= 0) continue;
      final resolved = a.resolveClasses(classes);
      for (final c in resolved) {
        final lv = tkbSchoolLevelFromGrade(c.grade);
        periodsByLevel[lv] = (periodsByLevel[lv] ?? 0) + p;
      }
    }
  }

  final activeLevels = periodsByLevel.entries
      .where((e) => e.value > 0)
      .map((e) => e.key)
      .toList();
  final isMultiLevel = activeLevels.length >= 2;

  String effectiveLevel = teacher.appointedLevel;
  final isExplicitLevel =
      effectiveLevel == 'th' || effectiveLevel == 'thcs' || effectiveLevel == 'thpt';

  if (!isExplicitLevel) {
    // 1. Ưu tiên cấp của lớp chủ nhiệm
    if (teacher.homeroomClassId.isNotEmpty) {
      final hr = classes.where((c) => c.id == teacher.homeroomClassId).toList();
      if (hr.isNotEmpty) {
        effectiveLevel = tkbSchoolLevelFromGrade(hr.first.grade);
      }
    }
    // 2. Nếu chưa xác định, chọn cấp có số tiết giảng dạy nhiều nhất
    if (effectiveLevel.isEmpty && activeLevels.isNotEmpty) {
      activeLevels.sort((a, b) {
        final cmp = (periodsByLevel[b] ?? 0).compareTo(periodsByLevel[a] ?? 0);
        if (cmp != 0) return cmp;
        // Hòa tiết: ưu tiên cấp chức danh cao hơn (THPT > THCS > TH)
        const rank = {'thpt': 3, 'thcs': 2, 'th': 1};
        return (rank[b] ?? 0).compareTo(rank[a] ?? 0);
      });
      effectiveLevel = activeLevels.first;
    }
    // 3. Nếu chưa có phân công, lấy theo preferredGrades
    if (effectiveLevel.isEmpty && teacher.preferredGrades.isNotEmpty) {
      effectiveLevel = tkbSchoolLevelFromGrade(teacher.preferredGrades.first);
    }
    // 4. Cuối cùng lấy cấp phổ biến nhất của trường
    if (effectiveLevel.isEmpty && classes.isNotEmpty) {
      final cnt = <String, int>{};
      for (final c in classes) {
        final lv = tkbSchoolLevelFromGrade(c.grade);
        cnt[lv] = (cnt[lv] ?? 0) + 1;
      }
      final sorted = cnt.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      effectiveLevel = sorted.first.key;
    }
    if (effectiveLevel.isEmpty) effectiveLevel = 'thcs';
  }

  final int baseLevelStd = tkbStandardPeriodsForLevel(effectiveLevel);
  int levelStd = baseLevelStd;
  int totalReduction = 0;
  if (teacher.schoolRole == 'principal') {
    levelStd = 2; // TT 99/2026: Hiệu trưởng 2 tiết/tuần
    totalReduction = (baseLevelStd - 2).clamp(0, 30).toInt();
  } else if (teacher.schoolRole == 'vice_principal_branch') {
    levelStd = 3; // TT 99/2026: Phó HT trường có phân hiệu / phụ trách điểm trường 3 tiết/tuần
    totalReduction = (baseLevelStd - 3).clamp(0, 30).toInt();
  } else if (teacher.schoolRole == 'vice_principal') {
    levelStd = 4; // TT 99/2026: Phó Hiệu trưởng 4 tiết/tuần
    totalReduction = (baseLevelStd - 4).clamp(0, 30).toInt();
  } else if (teacher.schoolRole == 'tpt') {
    final int tptStd = classes.length >= 28 ? 6 : 8; // TT 99/2026: TPT Đội 6t (>=28 lớp) / 8t (<=27 lớp)
    levelStd = tptStd;
    totalReduction = (baseLevelStd - tptStd).clamp(0, 30).toInt();
  } else {
    if (teacher.schoolRole == 'dept_head') {
      levelStd -= 3; // Khoản 3 Điều 9: Tổ trưởng -3t
      totalReduction += 3;
    }
    if (teacher.schoolRole == 'dept_deputy') {
      levelStd -= 1; // Khoản 3 Điều 9: Tổ phó -1t
      totalReduction += 1;
    }
    if (teacher.homeroomClassId.isNotEmpty) {
      levelStd -= 4; // Khoản 1 Điều 9: GVCN -4t
      totalReduction += 4;
    }
    if (teacher.extraReductionPeriods > 0) {
      levelStd -= teacher.extraReductionPeriods;
      totalReduction += teacher.extraReductionPeriods;
    }
    if (levelStd < 2) levelStd = 2;
  }
  final bool legacyHardcoded19 = (teacher.standardPeriodsPerWeek == 19 ||
          teacher.standardPeriodsPerWeek == 23 ||
          teacher.standardPeriodsPerWeek == 17) &&
      !isExplicitLevel &&
      !isMultiLevel;
  final bool isCustomStandard =
      teacher.standardPeriodsPerWeek > 0 && !legacyHardcoded19;
  final int standardPeriods =
      isCustomStandard ? teacher.standardPeriodsPerWeek : levelStd;
  final int legalMaxPeriods = teacher.isBghRole
      ? (standardPeriods + 6)
      : (standardPeriods * 1.5).floor();
  final int softOvertimeCap = teacher.maxPeriodsPerWeek > 0
      ? teacher.maxPeriodsPerWeek
      : (teacher.isBghRole
          ? standardPeriods
          : (standardPeriods + 4)
              .clamp(standardPeriods, legalMaxPeriods)
              .toInt());

  return TkbTeacherNormInfo(
    effectiveLevel: effectiveLevel,
    isExplicitLevel: isExplicitLevel,
    isCustomStandard: isCustomStandard,
    isMultiLevel: isMultiLevel,
    baseLevelPeriods: baseLevelStd,
    totalReductionPeriods: totalReduction,
    standardPeriods: standardPeriods,
    softOvertimeCap: softOvertimeCap,
    legalMaxPeriods: legalMaxPeriods,
    periodsByLevel: periodsByLevel,
  );
}

String tkbSchoolRoleLabel(String role) {
  switch (role) {
    case 'principal':
      return 'Hiệu trưởng';
    case 'vice_principal':
      return 'Phó HT';
    case 'vice_principal_branch':
      return 'Phó HT (phân hiệu)';
    case 'tpt':
      return 'TPT Đội';
    case 'dept_head':
      return 'Tổ trưởng';
    case 'dept_deputy':
      return 'Tổ phó';
    default:
      return '';
  }
}

/// Nhóm tổ chuyên môn gần nhau để ưu tiên chia môn thiếu khi trường thiếu GV.
Set<String> tkbSubjectDeptGroups(String subject) {
  final k = tkbCanonicalSubjectKey(subject);
  if (k.isEmpty) return const {};
  final groups = <String>{};
  const khtn = {
    'toan',
    'khtn',
    'vatli',
    'hoahoc',
    'sinhhoc',
    'tinhoc',
    'congnghe',
    'khoahoc',
  };
  const khxh = {
    'nguvan',
    'tiengviet',
    'lsdl',
    'lichsu',
    'diali',
    'gdcd',
    'ktpl',
    'daoduc',
    'gddp',
    'hdtn',
    'tnxh',
  };
  const nttc = {
    'amnhac',
    'mithuat',
    'nghethuat',
    'gdtc',
    'gdqpan',
    'hdtn',
  };
  const nn = {
    'tienganh',
    'nguvan',
    'hdtn',
  };
  if (khtn.contains(k)) groups.add('khtn');
  if (khxh.contains(k)) groups.add('khxh');
  if (nttc.contains(k)) groups.add('nttc');
  if (nn.contains(k)) groups.add('nn');
  return groups;
}

/// Kiểm tra môn cần chia có cùng tổ / gần chuyên môn chính của GV hay không.
bool tkbAreSameDeptAffinity(String teacherMainSubject, String targetSubject) {
  if (teacherMainSubject.trim().isEmpty || targetSubject.trim().isEmpty) {
    return false;
  }
  final g1 = tkbSubjectDeptGroups(teacherMainSubject);
  final g2 = tkbSubjectDeptGroups(targetSubject);
  if (g1.isEmpty || g2.isEmpty) return false;
  return g1.any(g2.contains);
}
